-- | Running heads, titles, folios, the table of contents, the index and the bibliography (root ADR 0497).
module Golem.Typeset.Flow.Heads
  ( headingPages,
    runningHeadLinesWith,
    runningHeadInlines,
    insideInline,
    inlinesInside,
    bookNumberedTitle,
    numberedParagraphs,
    numberedTitleWith,
    bookSections,
    layoutLabels,
    pageInBook,
    pagesOf,
    pageFiles,
    pageFilesOf,
    pageStarts,
    pageMasters,
    pageMasterNames,
    masterNamesOf,
    pageMasterSites,
    pageMasterSitesOf,
    masterBlockSites,
    pageBodyFrames,
    bodyFrameOf,
    usesMasterFrames,
    masterFrameLines,
    runningHeads,
    runningHeadsIn,
    runningHeadNotices,
    masterLook,
    drawsFolio,
    pagesWithFolio,
    coveredByFigure,
    folioInlines,
    MasterLine (..),
    masterLine,
    naturalLine,
    hiddenFolios,
    TocGeometry (..),
    tocPage,
    columnMeasure,
    pageNumberLine,
    entryGeometry,
    tocLineErrors,
    tocReserveWidth,
    tocMetrics,
    IndexLine (..),
    indexLines,
    indexRangeDiagnostics,
    channelLines,
    bibliographyLinesWithLabels,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (join, mfilter)
import Data.Bifunctor (bimap)
import Data.Foldable (find, toList)
import Data.IntMap.Strict qualified as IntMap
import Data.List (groupBy, intercalate, mapAccumL, sortOn, zip4)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Void (absurd)
import Golem.Assemble
import Golem.Assemble.FrameMarkup (FrameSlot (..), hasSlot, markupOn)
import Golem.Assemble.Plain (inlineText)
import Golem.Bibliography (EntryPart (..))
import Golem.Doc.IR
import Golem.Doc.Url (checkUrl)
import Golem.Doc.Validate (inlineSpan)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.PageLabel
import Golem.Layout.Paginate
import Golem.LayoutSpec (HiddenFolioGeometry (..), MasterGeometry (..), PageGeometry (..), Rect (..), Side (..), gutterSide, pgBindingRight, typeAreaFor)
import Golem.Length (Sp (..))
import Golem.Numerals.Format (Unwritable, formatNumberIn, formatNumberWith)
import Golem.Numerals.Numbering (TitlePiece, formatSeparator, formatTitle, titleSeparator)
import Golem.Project
import Golem.Project.Style.Types (FrameDef (..), FrameShape (..), HeadForm (..), HeadPick (..), HeadingStyle (..), MasterDef (..), RunningContent (..), RunningPart (..), RunningRef (..), Style (..), dimToSp, frameShape, tocStyleName)
import Golem.Syntax
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId)
import Golem.Typeset.Fonts
import Golem.Typeset.SheetScope (SheetScope (..))

{- | The page of each heading (golem-driver ADR 0009): the page where the
first line of its block is placed, keyed by the span of the block.
-}
headingPages :: Map Int SrcSpan -> [PageOutAt Sp] -> Map SrcSpan Integer
headingPages spans ps =
  Map.fromList [(hs, toInteger (poNumber p)) | p <- ps, (_, SHeading lid _) <- poSlots p, Just hs <- [Map.lookup lid spans]]

{- | The headings that start on each page (golem-driver ADR 0014), in the
order they are placed, looked up by the first line of their block.
-}
headingsOnPages :: (Int -> Maybe HeadingInfo) -> [PageOutAt Sp] -> Map Int [HeadingInfo]
headingsOnPages infoOf ps =
  -- the columns of a page in their order (docs/adr ADR 0018)
  Map.fromListWith (flip (<>)) [(poNumber p, [h | (_, SHeading lid _) <- poSlots p, Just h <- [infoOf lid]]) | p <- ps]

{- | The headings in effect after a heading: it is the one of its level,
and the levels below it have none.
-}
activeAfter :: Map Int (Maybe HeadingInfo) -> HeadingInfo -> Map Int (Maybe HeadingInfo)
activeAfter m h = Map.insert (hiLevel h) (Just h) (Map.mapWithKey (\l v -> if l > hiLevel h then Nothing else v) m)

{- | The lines of a running head drawn on a page (golem-driver ADR 0014,
0022), from the text of the metadata, the variables of [vars] by their
paths (docs/adr/0185), the variables of the page's file, the content, the headings in effect at the start of the page by level,
and the headings that start on the page. A line with a slot without @?@
and without a value is left out; a slot with @?@ and without a value is
empty; a line is trimmed of spaces (U+0020, U+3000) and left out when
nothing is left. A title keeps its inlines as 'runningHeadInlines' copies
them, and what is empty and what is trimmed is told by their text (root
ADR 0791). The first argument gives the separator (Golem ADR 0372)
and the title format (root ADR 0463) of the level and the file of each
heading. Before it is whether the lines are vertical, as in a vertical frame
(root ADR 0809).
-}
runningHeadLinesWith :: Bool -> (HeadingInfo -> (Maybe Text, Maybe [TitlePiece])) -> Map Text Text -> Map [Text] Text -> Map [Text] Text -> RunningContent -> Map Int (Maybe HeadingInfo) -> [HeadingInfo] -> [[Inline]]
runningHeadLinesWith vertical titleStyle meta projectVars vars content start started = case content of
  RunningNone -> []
  RunningLines ls -> mapMaybe line (toList ls)
  where
    line parts = mfilter shown (trimInlines . concat <$> traverse piece parts)
    shown = not . T.null . foldMap inlineText
    piece = \case
      PartText t -> Just (text t)
      PartRef r optional -> mfilter shown (value r) <|> (if optional then Just [] else Nothing)
    -- a text that is not of the manuscript
    text t = [Text (mkSpan (FileId 0) 0 0) t]
    value = \case
      RefMeta k -> text <$> Map.lookup k meta
      RefVar n -> text <$> Map.lookup n vars
      RefProjectVar n -> text <$> Map.lookup n projectVars
      RefHeading l form pick ->
        let here = [h | h <- started, hiLevel h == l]
            atEnd = foldl' activeAfter start started
            chosen = case pick of
              PickFirst -> listToMaybe here <|> join (Map.lookup l start)
              PickLast -> listToMaybe (reverse here) <|> join (Map.lookup l atEnd)
            short h = runningHeadInlines vertical (hiTitle h)
            render h = case form of
              HeadShort -> Just (short h)
              -- the separator of the language of the book (golem-html ADR 0002)
              HeadNumbered -> Just (formattedTitle (titleStyle h) (Map.findWithDefault "" "language" meta) (mkSpan (hiFile h) 0 0) (hiNumberText h) (short h))
              HeadNumber -> text <$> hiNumberText h
         in chosen >>= render

{- | The inlines of a heading as its running head takes them (root ADR
0791). A running head is horizontal, has no room for a reading, and stands
on many pages: what turns characters upright and the notation of a number
is the text alone, a ruby is its base, a link and a reference are what
they hold, and what stands for its own place (a note, an index mark, a
citation, a page number, an item of a channel, a line break, a comment) is
left out. Everything else stays, at any depth. A vertical running head,
which the markup of a frame has (root ADR 0809), keeps what turns characters
upright and the notation of a number.
-}
runningHeadInlines :: Bool -> [Inline] -> [Inline]
runningHeadInlines vertical = concatMap $ \case
  i@(Upright sp _) | not vertical -> [Text sp (inlineText i)]
  i@(Tcy sp _) | not vertical -> [Text sp (inlineText i)]
  i@(Number sp _ _) | not vertical -> [Text sp (inlineText i)]
  i@(Fill sp) -> [Text sp (inlineText i)]
  Boxed _ InlineBox {ibKind = BoxTcy} xs | not vertical -> copied xs
  Ruby _ _ a -> copied (map (fmap absurd) (raBase a))
  Link _ _ xs -> copied xs
  Resolved _ _ _ xs -> copied xs
  Note {} -> []
  Sidenote {} -> []
  Endnote {} -> []
  IndexMark {} -> []
  Cite {} -> []
  Ref {} -> []
  ChannelItem {} -> []
  LineBreak {} -> []
  ProofComment {} -> []
  i -> [insideInline copied i]
  where
    copied = runningHeadInlines vertical

-- | An inline with the inlines it is set around changed; one that holds none as it is.
insideInline :: ([Inline] -> [Inline]) -> Inline -> Inline
insideInline f i = maybe i (\(xs, around) -> around (f xs)) (setAround i)

-- | The inlines an inline is set around; none for one that holds none.
inlinesInside :: Inline -> Maybe [Inline]
inlinesInside = fmap fst . setAround

-- | The inlines an inline is set around, and the inline around others.
setAround :: Inline -> Maybe ([Inline], [Inline] -> Inline)
setAround = \case
  Kenten sp s xs -> Just (xs, Kenten sp s)
  Color sp c xs -> Just (xs, Color sp c)
  CharStyle sp c xs -> Just (xs, CharStyle sp c)
  OpenTypeFeatures sp fs fallback xs -> Just (xs, OpenTypeFeatures sp fs fallback)
  FontAxes sp name axes xs -> Just (xs, FontAxes sp name axes)
  FontFallback sp roles xs -> Just (xs, FontFallback sp roles)
  Outlined sp xs -> Just (xs, Outlined sp)
  Lang sp l xs -> Just (xs, Lang sp l)
  Distribute sp w xs -> Just (xs, Distribute sp w)
  Boxed sp b xs -> Just (xs, Boxed sp b)
  _ -> Nothing

-- | The inlines of a running head without the spaces (U+0020, U+3000) at both ends of their text, at any depth (root ADR 0791).
trimInlines :: [Inline] -> [Inline]
trimInlines = trimmed reverse T.dropWhileEnd . trimmed id T.dropWhile
  where
    -- the end to trim is the first of the inlines in the order given
    trimmed :: ([Inline] -> [Inline]) -> ((Char -> Bool) -> Text -> Text) -> [Inline] -> [Inline]
    trimmed order dropSpaces = order . go . order
      where
        go = \case
          [] -> []
          i : rest
            | T.null t -> i : go rest
            | T.all isSpace t -> go rest
            | Text sp _ <- i -> Text sp (dropSpaces isSpace t) : rest
            | otherwise -> insideInline (trimmed order dropSpaces) i : rest
            where
              t = inlineText i
    isSpace c = c `elem` [' ', '\x3000']

{- | 'numberedTitleWith' with the separator the style of the file of the span
gives for the level of a heading, or for a caption with no level (Golem
ADR 0372).
-}
bookNumberedTitle :: Book -> Maybe Int -> Text -> SrcSpan -> Maybe Text -> [Inline] -> [Inline]
bookNumberedTitle book level lang sp = formattedTitle (Map.lookup key (bookTitleSeparators book), Map.lookup key (bookTitleFormats book)) lang sp
  where
    key = (spanFile sp, level)

{- | A title with its number, by the separator and the title format of its
file and level: the format, with the inlines of the title at {title} (root
ADR 0463), or the number, the separator and the title.
-}
formattedTitle :: (Maybe Text, Maybe [TitlePiece]) -> Text -> SrcSpan -> Maybe Text -> [Inline] -> [Inline]
formattedTitle (separator, titleFormat) lang sp num is = case (num, titleFormat) of
  (Just n, Just format) -> formatTitle (\t -> [Text sp t]) [Text sp n] is (formatSeparator lang separator) format
  _ -> numberedTitleWith separator lang sp num is is

{- | Paragraphs that join at their ends: text put after paragraphs is put at
the end of the last, before them at the start of the first.
-}
type Diff a = [a] -> [a]

data Paragraphs
  = PEmpty
  | POne (Diff Inline)
  | PMany (Diff Inline) (Diff [Inline]) (Diff Inline)

instance Semigroup Paragraphs where
  PEmpty <> b = b
  a <> PEmpty = a
  POne p1 <> POne p2 = POne (p1 . p2)
  POne p1 <> PMany h m t = PMany (p1 . h) m t
  PMany h m t <> POne p2 = PMany h m (t . p2)
  PMany h1 m1 t1 <> PMany h2 m2 t2 = PMany h1 (m1 . ((t1 . h2) [] :) . m2) t2

instance Monoid Paragraphs where
  mempty = PEmpty

toParagraphs :: [[Inline]] -> Paragraphs
toParagraphs = \case
  [] -> PEmpty
  [p] -> POne (p <>)
  p : rest -> case reverse rest of
    [] -> POne (p <>)
    lastP : revMid -> PMany (p <>) (reverse revMid <>) (lastP <>)

fromParagraphs :: Paragraphs -> [[Inline]]
fromParagraphs = \case
  PEmpty -> []
  POne p -> [p []]
  PMany h m t -> h [] : m [t []]

{- | The paragraphs of a caption with its number (docs/adr/0367): the number
and the separator before the first paragraph, or the format of the caption
with the paragraphs at {title} (root ADR 0463); one paragraph at the least.
The number and the separator are in the character style of number-style,
or the number alone at {number} of a format; each paragraph of the caption
is in that of title-style (root ADR 0509).
-}
numberedParagraphs :: Book -> Text -> SrcSpan -> (Maybe Text, Maybe Text) -> Maybe Text -> [[Inline]] -> [[Inline]]
numberedParagraphs book lang sp (numberStyle, titleStyle) num paras = case (num, Map.lookup (spanFile sp, Nothing) (bookTitleFormats book)) of
  (Just n, Just format) ->
    let ps = fromParagraphs (formatTitle (\t -> toParagraphs [[Text sp t]]) (toParagraphs [inStyle numberStyle [Text sp n]]) (toParagraphs titles) (formatSeparator lang (Map.lookup (spanFile sp, Nothing) (bookTitleSeparators book))) format)
     in if null ps then [[]] else ps
  _ ->
    let prefix = inStyle numberStyle (numberPrefix book Nothing lang sp num (concat paras))
     in case titles of
          [] -> [prefix]
          p : ps -> (prefix <> p) : ps
  where
    titles = map (inStyle titleStyle) paras
    inStyle style xs = case style of
      Just name | not (null xs) -> [CharStyle sp name xs]
      _ -> xs

{- | The number and the separator alone; the separator is left out when the
title (the last argument, only its text is read) is empty (Golem ADR 0372).
-}
numberPrefix :: Book -> Maybe Int -> Text -> SrcSpan -> Maybe Text -> [Inline] -> [Inline]
numberPrefix book level lang sp num title = numberedTitleWith (Map.lookup (spanFile sp, level) (bookTitleSeparators book)) lang sp num title []

{- | The inlines of a numbered title (golem-html ADR 0002): the number, the
separator (of the language of the book without one given) and the inlines
(the last argument); the inlines alone without a number. The separator is
chosen by the text of the title (the fifth argument).
-}
numberedTitleWith :: Maybe Text -> Text -> SrcSpan -> Maybe Text -> [Inline] -> [Inline] -> [Inline]
numberedTitleWith separator lang sp num title is = maybe [] (\n -> [Text sp (n <> titleSeparator lang separator n (foldMap inlineText title))]) num <> is

{- | The sections of the book (docs/adr/0260): the page-numbering of each
chapter file, by its place among the chapter files. Of a sheet laid out
alone, those of the documents laid out, the first of which starts at the
number of its page in the book (root ADR 0830).
-}
bookSections :: PdfInput -> Map Int Section
bookSections inp = case piScope inp of
  Just scope | Just (first, _) <- Set.minView (scDocuments scope) -> Map.insert first (Section (Just (plNumber (scFirstPage scope))) (plNotation (scFirstPage scope))) (Map.restrictKeys declared (scDocuments scope))
  _ -> declared
  where
    declared =
      Map.fromList
        [ (i, Section (pnStart n) (pnNotation n))
        | (i, Just n) <- zip [0 ..] (chapterNumberings (manifestChapters (projectManifest (piProject inp))))
        ]

{- | A label of a page of a layout with its place in the book: the label
itself, or for a sheet laid out alone (root ADR 0830) moved by the pages
before the first one. A page that facing pages leave empty before the first
is not one of the book.
-}
pageInBook :: PdfInput -> [PageOutAt position] -> PageLabel -> PageLabel
pageInBook inp pages = case piScope inp of
  Nothing -> id
  Just scope ->
    let start = maybe 1 poNumber (find (not . null . poSections) pages)
        moved = (plIndex (scFirstPage scope) - start +)
     in \l -> l {plIndex = moved (plIndex l), plSectionFirst = if plSectionFirst l <= start then plSectionFirst (scFirstPage scope) else moved (plSectionFirst l)}

-- | The label of each page of a layout, by its number (docs/adr/0260).
layoutLabels :: PdfInput -> PdfLayout -> Map Int PageLabel
layoutLabels inp layout = Map.map (pageInBook inp (plPages layout)) (pageLabels (bookSections inp) (plPages layout))

-- | The columns of each page, in order (docs/adr ADR 0018).
pagesOf :: [PageOutAt Sp] -> [[PageOutAt Sp]]
pagesOf = groupBy (\a b -> poNumber a == poNumber b)

{- | The file of each page, in order (golem-driver ADR 0014): the file of
the unit of its first line; a page without lines has the file of the page
before it, and the first chapter's file when it is the first page.
-}
pageFiles :: PdfInput -> PdfLayout -> [FileId]
pageFiles inp layout = pageFilesOf inp (plLineFiles layout) (plPages layout)

-- | 'pageFiles' of pages, from the file of the unit of each first line.
pageFilesOf :: PdfInput -> Map Int FileId -> [PageOutAt Sp] -> [FileId]
pageFilesOf inp lineFiles pages = drop 1 (scanl next firstFile (pagesOf pages))
  where
    firstFile = maybe (FileId 0) fst ((piScope inp >>= scFileBefore) <|> fmap (,Nothing) (fst <$> listToMaybe (projectChapters (piProject inp))))
    -- through the columns of the page in order (docs/adr ADR 0018)
    firstLine ps = listToMaybe [lid | p <- ps, (_, s) <- poSlots p, lid <- case s of SLine l -> [l]; SHeading l _ -> [l]; SCode l _ _ -> [l]; _ -> []]
    next prev p = fromMaybe prev (firstLine p >>= \lid -> snd <$> Map.lookupLE lid lineFiles)

{- | Where each page starts in the source, in order (docs/adr ADR 0195):
the first character of its first line (through the columns of the page
in order, as 'pageFiles'), as a file and a byte offset. Characters the
source does not have (the number of a heading, a list marker) are
skipped; without a character of the source inside the block of the line
(a table of contents entry, the cells of a table read from a file), the
start of the block. A page that starts with the first part of a code
block starts at the block; one that starts with a later part, at the
first character of its first row (docs/adr/0218). A page without lines
has none.
-}
pageStarts :: PdfLayout -> [Maybe (FileId, Int)]
pageStarts layout = map start (pagesOf (plPages layout))
  where
    start ps = listToMaybe [lid | p <- ps, (_, s) <- poSlots p, lid <- case s of { SLine l -> [l]; SHeading l _ -> [l]; SCode l _ _ -> [l]; _ -> [] }] >>= lineStart
    -- the first part of a code block: the caption and the file name come before its lines (docs/adr/0218)
    firstCodePart lid = maybe False ((== lid) . ciFirst) (Map.lookup lid (plCodes layout))
    lineStart lid =
      let block = snd <$> Map.lookupLE lid (plLineSpans layout)
          sets = maybe (maybe [] pure (Map.lookup lid (plLines layout))) (map snd) (Map.lookup lid (plTableLines layout))
          -- a block of no length (a heading) holds whatever of its file its line shows
          inside b c = spanFile (snd (bcSource c)) == spanFile b && bcAt c >= 0 && (spanLength b == 0 || (spanStart b <= bcAt c && bcAt c <= spanEnd b))
       in case block of
            Just b | firstCodePart lid -> Just (spanFile b, spanStart b)
            Just b -> case [bcAt c | sl <- sets, Box _ c <- lineItems (slLine sl), inside b c] of
              off : _ -> Just (spanFile b, off)
              [] -> Just (spanFile b, spanStart b)
            Nothing -> Nothing

{- | The master page of each page, in order: the one the nearest @master
before its first line in its file names (root ADR 0530), otherwise the
one its file names in the manifest, otherwise @body@, otherwise the
first by name.
-}
pageMasters :: PdfInput -> PageGeometry -> PdfLayout -> [Maybe MasterGeometry]
pageMasters inp geom layout = map (fmap snd) (pageMasterNames inp geom layout)

-- | 'pageMasters' with the name of each master page (docs/adr/0213).
pageMasterNames :: PdfInput -> PageGeometry -> PdfLayout -> [Maybe (Text, MasterGeometry)]
pageMasterNames inp geom layout = masterNamesOf inp geom (pageMasterSites inp layout)

{- | The file of each page and the master page the nearest @master before
its first line in the file selects, if any (root ADR 0530), in order: a
page without lines has those of the page before it, as 'pageFiles'.
-}
pageMasterSites :: PdfInput -> PdfLayout -> [(FileId, Maybe Text)]
pageMasterSites inp layout = pageMasterSitesOf inp (plLineFiles layout) (plLineSpans layout) (plPages layout)

-- | 'pageMasterSites' of pages, from the file and the block of each first line.
pageMasterSitesOf :: PdfInput -> Map Int FileId -> Map Int SrcSpan -> [PageOutAt Sp] -> [(FileId, Maybe Text)]
pageMasterSitesOf inp lineFiles lineSpans pages = drop 1 (scanl next before (pagesOf pages))
  where
    before = fromMaybe (maybe (FileId 0) fst (listToMaybe (projectChapters (piProject inp))), Nothing) (piScope inp >>= scFileBefore)
    sites = masterBlockSites inp
    firstLine ps = listToMaybe [lid | p <- ps, (_, s) <- poSlots p, lid <- case s of SLine l -> [l]; SHeading l _ -> [l]; SCode l _ _ -> [l]; _ -> []]
    next prev p = fromMaybe prev $ do
      lid <- firstLine p
      fid <- snd <$> Map.lookupLE lid lineFiles
      let at = maybe maxBound (\(_, b) -> if spanFile b == fid then spanStart b else maxBound) (Map.lookupLE lid lineSpans)
      pure (fid, fmap snd (lastMaybe [(o, n) | (o, n) <- Map.findWithDefault [] fid sites, o < at]))
    lastMaybe xs = if null xs then Nothing else Just (last xs)

-- | The MasterBlocks of the book, by file: where each starts and its name, in order (root ADR 0530).
masterBlockSites :: PdfInput -> Map FileId [(Int, Text)]
masterBlockSites inp = Map.fromListWith (flip (<>)) [(fid, [(spanStart sp, name)]) | Document fid bs <- bookDocs (piBook inp), Block sp _ _ (MasterBlock name) <- mastersIn bs]
  where
    mastersIn = concatMap $ \b -> case blockBody b of
      MasterBlock {} -> [b]
      BulletList items -> mastersIn (concatMap itemBlocks items)
      OrderedList items -> mastersIn (concatMap itemBlocks items)
      DefList gs -> mastersIn (concat (concatMap dgDefs gs))
      TocBlock _ held -> mastersIn (toList held)
      _ -> []

-- | 'pageMasterNames' of the files of the pages and the master pages @master selects.
masterNamesOf :: PdfInput -> PageGeometry -> [(FileId, Maybe Text)] -> [Maybe (Text, MasterGeometry)]
masterNamesOf inp geom = map masterOf
  where
    ms = pgMasters geom
    named n = (n,) <$> Map.lookup n ms
    masterOf (fid, selected) =
      (selected >>= named)
        <|> (Map.lookup fid (piMasters inp) >>= named)
        <|> named "body"
        <|> Map.lookupMin ms

{- | The master frame of a page by its file and the master page @master
selects (root ADR 0530): the body-frame of that master page; without
@master, the body-frame of its chapter of the manifest, otherwise that of
the master page of the manifest. None is the type area.
-}
bodyFrameOf :: PdfInput -> (FileId, Maybe Text) -> Maybe Text
bodyFrameOf inp (fid, selected) = case selected of
  Just m -> Map.lookup m masters >>= mdBodyFrame
  Nothing -> Map.lookup fid (projectBodyFrames (piProject inp)) <|> (fileMaster >>= mdBodyFrame)
  where
    masters = stMasters (piStyle inp)
    fileMaster = (Map.lookup fid (piMasters inp) >>= (`Map.lookup` masters)) <|> Map.lookup "body" masters <|> fmap snd (Map.lookupMin masters)

-- | The master frame of each page, in order (root ADR 0530).
pageBodyFrames :: PdfInput -> PdfLayout -> [Maybe Text]
pageBodyFrames inp layout = map (bodyFrameOf inp) (pageMasterSites inp layout)

-- | Whether a page of the book may have a master frame (root ADR 0530): a master page or a chapter of the manifest names one.
usesMasterFrames :: PdfInput -> Bool
usesMasterFrames inp = any (isJust . mdBodyFrame) (stMasters (piStyle inp)) || not (Map.null (projectBodyFrames (piProject inp)))

{- | The grid lines of each column of a master frame (root ADR 0530): of
its extent across the lines E, floor ((E - F) / P) + 1, the most L whose
(L - 1) × P + F is no more than E; the lines of the type area without
one. Its lengths are in the size of its paragraph style, as it is drawn.
-}
masterFrameLines :: PdfInput -> PageGeometry -> Maybe Text -> Int
masterFrameLines inp geom bodyFrame = fromMaybe (length (pgLineGrid geom)) $ do
  name <- bodyFrame
  f <- Map.lookup name (stFrames style)
  FrameRect _ _ w h <- frameShape f
  let size = snd (paraFace style geom (fromMaybe "body" (frParagraphStyle f)))
      across = dimToSp size (if pgVertical geom then w else h)
      Sp e = across
      Sp face = pgFontSize geom
      Sp pitch = pgLinePitch geom
  pure (fromInteger (max 1 ((e - face) `div` pitch + 1)))
  where
    style = piStyle inp

{- | The lines of the running head drawn on each page, by page number
(golem-driver ADR 0014, 0022). None on blank pages, on pages where a
recto heading starts, and on pages whose master page has no running head.
-}
runningHeads :: PdfInput -> PageGeometry -> PdfLayout -> Map Int [[Inline]]
runningHeads = runningHeadsIn False

-- | 'runningHeads' of horizontal lines, or of vertical ones as in a vertical frame (root ADR 0809).
runningHeadsIn :: Bool -> PdfInput -> PageGeometry -> PdfLayout -> Map Int [[Inline]]
runningHeadsIn vertical inp geom layout =
  let pages = [p | (p : _) <- pagesOf (plPages layout)]
      infoOf lid = Map.lookup lid (plHeadingSpans layout) >>= (`Map.lookup` bookHeadings (piBook inp))
      started = headingsOnPages infoOf (plPages layout)
      startedOn p = Map.findWithDefault [] (poNumber p) started
      starts = scanl (foldl' activeAfter) (foldl' activeAfter Map.empty (maybe [] scHeadingsBefore (piScope inp))) (map startedOn pages)
      meta = runningMetadata (manifestMetadata (projectManifest (piProject inp)))
      projectVars = piProjectVars inp
      recto h = maybe False hsRectoBreak (Map.lookup (hiLevel h) (stHeadings (piStyle inp)))
      one p st m fid
        | poBlank p || any recto (startedOn p) = []
        | otherwise = case m >>= mgRunningHead of
            Nothing -> []
            Just (co, ce, _) ->
              runningHeadLinesWith vertical (\h -> let key = (hiFile h, Just (hiLevel h)) in (Map.lookup key (bookTitleSeparators (piBook inp)), Map.lookup key (bookTitleFormats (piBook inp)))) meta projectVars (Map.findWithDefault Map.empty fid (piRunningVars inp)) (if odd (poNumber p) then co else ce) st (startedOn p)
   in Map.fromList [(poNumber p, one p st m fid) | (p, st, m, fid) <- zip4 pages starts (pageMasters inp geom layout) (pageFiles inp layout)]

{- | G07051 (golem-driver ADR 0022): a line of a running head wider than the
type area of its page, once for each text, at the top of style.toml. The
line is drawn as it is, out into the margin. A running head in the markup of
a frame breaks at the end of the frame (root ADR 0809).
-}
runningHeadNotices :: PdfInput -> PageGeometry -> LoadedFonts -> PdfLayout -> [Diagnostic]
runningHeadNotices inp geom fonts layout =
  [ diagnostic "G07051" Warning (mkSpan (piStyleFile inp) 0 0) ("柱の行が版面の幅を超えています（" <> T.pack (show n) <> " ページ）: " <> t)
  | (n, t) <- sortOn id [(n, t) | (t, n) <- Map.toList (Map.fromListWith min wide)]
  ]
  where
    masters = Map.fromList [(poNumber p, m) | (p : _, Just m) <- zip (pagesOf (plPages layout)) (pageMasters inp geom layout)]
    wide =
      [ (t, n)
      | (n, ls) <- Map.toList (runningHeads inp geom layout),
        let look = masterLook (piStyle inp) (pgFontSize geom) (Map.lookup n masters >>= mgHeadStyle),
        Just (_, _, Just _) <- [Map.lookup n masters >>= mgRunningHead],
        l <- ls,
        snd (masterLine inp geom fonts look l) > rectW (typeAreaFor geom n),
        let t = foldMap inlineText l
      ]

{- | The look of a running head or a folio (docs/adr/0364): the character
style the component of the master names applied over the body role at the
size of the grid, as 'restyle' applies one inside a paragraph; the body
role at that size without one. A size in zw is measured against the size
of the grid.
-}
masterLook :: Style -> Sp -> Maybe Text -> Look
masterLook style grid name =
  let base = plainLook (bodyRole style) grid
   in maybe base (\n -> restyle style base (CharStyle (mkSpan (FileId 0) 0 0) n [])) name

{- | A running head or a folio as it is drawn: text cut into runs, each with
where it is drawn from the start of the text (root ADR 0651), or, when it
has more than text, the items of a horizontal line at their natural widths
and how far before the start of the line of text they start (root ADR
0791).
-}
data MasterLine
  = MasterText !Text ![(Sp, Text)]
  | MasterItems ![Item] !Sp
  deriving stock (Eq, Show)

{- | A running head or a folio set with the aki set of the paragraph style
body, and its width. Text alone is set as root ADR 0651 has it; a language
span does not change it.
-}
masterLine :: PdfInput -> PageGeometry -> LoadedFonts -> Look -> [Inline] -> (MasterLine, Sp)
masterLine inp geom fonts look is = case T.concat <$> traverse plain is of
  Just txt ->
    let (runs, width) = masterRuns fonts look txt (compose [Text (mkSpan (FileId 0) 0 0) txt])
     in (MasterText txt runs, width)
  Nothing -> masterItems fonts (compose is)
  where
    style = piStyle inp
    plain = \case
      Text _ t -> Just t
      Lang _ _ xs -> T.concat <$> traverse plain xs
      _ -> Nothing
    -- from the first box to the last
    compose = dropWhile (not . isBox) . reverse . dropWhile (not . isBox) . reverse . fst . composeInlines env
    isBox = \case
      Box {} -> True
      _ -> False
    env =
      withMath
        (piBook inp)
        fonts
        IntMap.empty
        (composeEnv (bookLanguage inp) style geom {pgVertical = False} fonts emptyAssumed look)
          { ceAkiSet = akiSetOf style (Just "body"),
            ceVertical = False,
            -- a style in a heading is of the file of the heading, as in the body
            ceRestyle = \lk i -> restyle (styleAt i) lk i,
            ceSizeSourceOf = \src i -> restyleSource (styleAt i) src i
          }
    styleAt = docStyle inp . spanFile . inlineSpan

{- | The items of a running head that has more than text (root ADR 0791),
and its width. The padding of code before and after the text does not move
it (docs/adr/0410), and a punctuation mark at an end keeps the blank of its
glyph, as in a text alone (root ADR 0651).
-}
masterItems :: LoadedFonts -> [Item] -> (MasterLine, Sp)
masterItems fonts composed = (MasterItems items before, natural - before - after)
  where
    items = lineItems (flattenLine (naturalLine composed))
    natural = lineTarget (naturalLine items)
    before = sum [bcPadStart c - fst (blanks w c) | Box w c <- take 1 items]
    after = sum [bcPadEnd c - snd (blanks w c) | Box w c <- take 1 (reverse items)]
    -- the blank of the glyph of a punctuation mark before and after its box
    blanks w c = case T.unpack (bcText c) of
      [ch]
        | boxKind c == KindPunctuation ->
            let pre = punctuationPre fonts False (bcLook c) ch
             in (pre, lookWidth fonts (bcLook c) (bcText c) - pre - w)
      _ -> (0, 0)

-- | Items set at their natural widths.
naturalLine :: [Item] -> Line
naturalLine items = Line items 0 (sum (map natural items)) 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
  where
    natural = \case
      Box w _ -> w
      Glue {itemWidth = w} -> w
      -- a penalty has a width only where a line breaks
      Penalty {} -> 0

{- | The text of a running head or a folio cut into runs where the aki set
puts space between two characters or a punctuation mark is narrowed (root
ADR 0651), each run with where it is drawn from the start of the text, and
the width of the whole, from the items of the text composed.

The space between two runs is what 'composeInlines' puts between the same
characters in a line of body, at its optimum, in the size of the look;
nothing stretches or shrinks. A run is drawn in the glyphs of its
characters as before the ADR. A punctuation mark is a run of its own,
drawn where a line of body draws it, and the first and the last run keep
the blank of their glyphs at the ends of the text. A text with no such
place is one run, drawn and measured as before the ADR; so is a text
whose boxes cannot be found in it in order.
-}
masterRuns :: LoadedFonts -> Look -> Text -> [Item] -> ([(Sp, Text)], Sp)
masterRuns fonts look txt items = case aligned 0 boxes of
  Just placed@(_ : _) ->
    let laid = layOut 0 (segments placed)
        left = minimum [o | (o, _, _) <- laid]
        right = maximum [o + w | (o, w, _) <- laid]
     in ([(o - left, t) | (o, _, t) <- laid], right - left)
  _ -> ([(0, txt)], lookWidth fonts look txt)
  where
    {- each box with the space before it from the box before, and whether
    the aki set puts any of it, from the first box -}
    boxes = gaps 0 False items
    gaps gap aki = \case
      Box w c : rest -> (gap, aki, w, c) : gaps 0 False rest
      Glue {itemWidth = w, itemKind = k} : rest -> gaps (gap + w) (aki || (k `elem` akiKinds && w /= 0)) rest
      _ : rest -> gaps gap aki rest
      [] -> []
    akiKinds = [MiddleDotGlue, BracketsGlue, CommaGlue, FullStopGlue, JapaneseWesternGlue, BetweenCharactersGlue]
    -- each box with where its characters are in the text, looked for from the offset given
    aligned at = \case
      [] -> Just []
      (gap, aki, w, c) : rest -> case T.breakOn (bcText c) (T.drop at txt) of
        (skipped, found)
          | not (T.null found),
            not (T.null (bcText c)) ->
              let start = at + T.length skipped
                  end = start + T.length (bcText c)
               in ((gap, aki, w, c, (start, end)) :) <$> aligned end rest
        _ -> Nothing
    punct (_, _, _, c, _) = boxKind c == KindPunctuation
    spaced (_, aki, _, _, _) = aki
    -- the runs: a new one after a space of the set, at a punctuation mark and after one
    segments = \case
      [] -> []
      p : ps ->
        let (same, more) = span (\q -> not (spaced q) && not (punct q) && not (punct p)) ps
         in (p : same) : segments more
    layOut _ [] = []
    layOut x (seg : rest) = case seg of
      [] -> layOut x rest
      first@(gap, _, w, c, (start, _)) : _ ->
        let end = maybe start (\(_, _, _, _, (_, e)) -> e) (listToMaybe (reverse seg))
            t = T.take (end - start) (T.drop start txt)
            at = x + gap
            pre = case T.unpack (bcText c) of
              [ch] | punct first -> punctuationPre fonts False look ch
              _ -> 0
            advance = if punct first then w else lookWidth fonts look t
         in (at - pre, lookWidth fonts look t, t) : layOut (at + advance) rest

{- | Whether a page gets its folio beside the type area (golem-driver ADR
0021): not a blank page, and its master page has a folio that is not left to
the markup of its frames (root ADR 0809).
-}
drawsFolio :: Bool -> Maybe MasterGeometry -> Bool
drawsFolio blank master = not blank && isJust (master >>= mgFolio >>= snd)

{- | The pages with a folio: beside the type area ('drawsFolio'), or in the
markup of a frame of the master page on the side of the page, where the
frames are drawn (root ADR 0809).
-}
pagesWithFolio :: PdfInput -> PageGeometry -> PdfLayout -> Set Int
pagesWithFolio inp geom layout =
  Set.fromList
    [ n
    | (ps@(p : _), Just (name, m)) <- zip (pagesOf (plPages layout)) (pageMasterNames inp geom layout),
      let n = poNumber p,
      drawsFolio (poBlank p) (Just m) || (inMarkup name m n && not (poBlank p) && not (coveredByFigure (plFigures layout) ps))
    ]
  where
    inMarkup name m n = case mgFolio m of
      Just (_, Nothing) -> or [hasSlot SlotFolio (markupOn n markup) | Just md <- [Map.lookup name (stMasters (piStyle inp))], f <- mdFrames md, Just markup <- [Map.lookup f (bookFrameMarkup (piBook inp))]]
      _ -> False

-- | Whether a figure covers a page, given by its columns: it has no running head, folio or frames of its master page (root ADR 0509).
coveredByFigure :: Map Int PlacedFigure -> [PageOutAt Sp] -> Bool
coveredByFigure figures ps = or [isJust (pfPageFigure pf) | p <- ps, (_, SPageFigure fid) <- poSlots p, Just pf <- [Map.lookup fid figures]]

{- | The folio of a page of a master page with a folio (docs/adr/0213,
docs/adr/0260): its format filled with the number of the page label, @{n}@
without a notation in the notation of the section of the page. In vertical
lines a number of neither is one of the notation of [numbers], as in the
table of contents (root ADR 0809).
-}
folioInlines :: Bool -> SrcSpan -> Map Int PageLabel -> MasterGeometry -> Int -> Either Unwritable [Inline]
folioInlines vertical sp labels m n = case mgFolio m of
  Nothing -> Right []
  Just (fmt, _) ->
    let l = Map.findWithDefault (plainLabel n) n labels
     in if vertical
          then formatNumberWith (\t -> [Text sp t]) (\k -> [Number sp (fromInteger k) Nothing]) (plNotation l) fmt [plNumber l] Nothing
          else (\t -> [Text sp t]) <$> formatNumberIn (plNotation l) fmt [plNumber l] Nothing

{- | The hidden folios of each page by its number (golem-driver ADR 0021):
each digit of the page number and the centre of its advance box, in the
trimmed page. Only with crop marks and when enabled; on the pages without
a folio ('pagesWithFolio'), or on every page. The digits run from top to bottom one size
apart, on the line @gutter@ from the trim line of the gutter, and the
column is centred on the height of the page.
-}
hiddenFolios :: PdfInput -> PageGeometry -> PdfLayout -> Map Int [(Char, (Sp, Sp))]
hiddenFolios inp geom layout = case (piMarks inp, pgHiddenFolio geom) of
  (Just _, Just hg) ->
    Map.fromList
      [ (n, column hg n)
      | (p : _) <- pagesOf (plPages layout),
        let n = poNumber p,
        hgAll hg || Set.notMember n numbered
      ]
  _ -> Map.empty
  where
    numbered = pagesWithFolio inp geom layout
    (pw, ph) = pgPageSize geom
    column hg n =
      let size = hgSize hg
          digits = show n
          k = length digits
          x = case gutterSide (pgBindingRight geom) n of
            SideLeft -> hgGutter hg
            SideRight -> pw - hgGutter hg
       in [(c, (x, Sp (unSp ph `div` 2 + (fromIntegral (k - 1 - 2 * i) * unSp size) `div` 2))) | (i, c) <- zip [0 ..] digits]

-- | How the last line of a table of contents entry ends (golem-driver ADR 0009).
data TocGeometry = TocGeometry
  { -- | the measure of the column
    tgMeasure :: !Sp,
    -- | W: the width of the page number 999
    tgReserve :: !Sp,
    -- | g: the space on either side of the leader
    tgGap :: !Sp,
    -- | u: the advance of one leader character
    tgLeaderUnit :: !Sp,
    -- | [toc] leader is "dots"
    tgLeaders :: !Bool,
    -- | the look the leader is set in
    tgLook :: !Look
  }
  deriving stock (Show)

{- | Places the leader and the page number on the last line of an entry
whose title ends at @e@ from the line start (indent included). The page
number ends at the measure; the leader ends a gap before the reserve (or
before a wider number) so that leaders line up; integer sp only.
-}
tocPage :: TocGeometry -> Sp -> Line -> TocPage
tocPage tg e number =
  let w = sum [bw | Box bw _ <- lineItems number]
      g = tgGap tg
      u = tgLeaderUnit tg
      ns0 = tgMeasure tg - w
      le = tgMeasure tg - max (tgReserve tg) w - g
      k0 = if tgLeaders tg && u > 0 then max 0 (unSp (le - (e + g)) `div` unSp u) else 0
      (ns, k) = if ns0 < e + g then (e + g, 0) else (ns0, k0)
      leader = Line [Box u (BoxContent "…" False 0 0 (fromEnum KindText) (tgLook tg) 0 0 [] 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing) | _ <- [1 .. k]] 0 (fromInteger k * u) 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
   in TocPage (le - fromInteger k * u) leader ns number

-- | The measure of a column of the page.
columnMeasure :: PageGeometry -> Sp
columnMeasure geom = case pgColumns geom of
  (c : _) -> if pgVertical geom then rectH c else rectW c
  [] -> 0

{- | A page number of the table of contents (golem-driver ADR 0009): the
page label as 'pageLabelInlines' writes it (docs/adr/0260) in the
character style toc-page-number (docs/adr/0264), its boxes as a line.
-}
pageNumberLine :: ComposeEnv -> PageLabel -> Line
pageNumberLine env l =
  let sp0 = mkSpan (FileId 0) 0 0
      boxes = [b | b@Box {} <- fst (composeInlines env [CharStyle sp0 "toc-page-number" (pageLabelInlines sp0 l)])]
      w = sum (map itemWidth boxes)
   in Line boxes 0 w 0 (0, 0) 0 (0, 0) Nothing AdjustUniform

{- | How the last line of an entry of the table of contents ends
(docs/adr/0264): the reserve W of every level, the gap, and the leader in
the look of the paragraph style of the entry.
-}
entryGeometry :: Sp -> FlowEnv -> Style -> Unit -> TocGeometry
entryGeometry fs fe style u =
  let env = unitEnv fe u
      reserve = case uKind u of
        UTocEntry _ _ _ r -> r - 2 * fs
        _ -> 0
      sp0 = mkSpan (FileId 0) 0 0
      leaderUnit = sum [w | Box w _ <- fst (composeInlines env [Text sp0 "…"])]
   in TocGeometry (feMeasure (forUnit fe u)) reserve (Sp (unSp fs `div` 2)) leaderUnit (stTocLeader style == "dots") (ceLook env)

{- | G07117 (docs/adr/0264): for each level of the entries of the table of
contents, once, when the length of a line of its entries (the measure
less the larger indent of a line, the end indent and R) is less than a
character of its style; at the table of toc-<l> in style.toml when it is
written there, at the @toc otherwise.
-}
tocLineErrors :: FlowEnv -> [(UnitId, Unit)] -> [Diagnostic]
tocLineErrors fe units =
  [ diagnostic "G07117" Error (fromMaybe (uSpan u) (written l)) ("目次の階層 " <> T.pack (show l) <> " の項目の行の長さが、段落スタイル " <> tocStyleName l <> " の一字に足りません。indent、first-line-indent、end-indent を狭めてください")
  | (l, u) <- Map.toList (Map.fromListWith (\_ first' -> first') [(l, u) | (_, u) <- units, UTocEntry l _ _ _ <- [uKind u]]),
    UTocEntry _ _ Indent {inStart = st, inFirst = f, inEnd = e} r <- [uKind u],
    feMeasure (forUnit fe u) - max (st + f) st - e - r < lkSize (uLook u)
  ]
  where
    inp = feInput fe
    written l = manifestValueSpan (piStyleFile inp) (piStyleText inp) ["paragraph-styles", tocStyleName l]

{- | W (docs/adr/0264): the width of the page number 999 in the look of the
entries of each level from 1 to the depth, with toc-page-number on it, the
widest; in the style of the document of the table of contents.
-}
tocReserveWidth :: FlowEnv -> Style -> Int -> Sp
tocReserveWidth fe style depth =
  let sp0 = mkSpan (FileId 0) 0 0
      widthAt l =
        let (lk, _) = paraLook style (feGeom fe) (Just (tocStyleName l))
            env = (withDocStyle style (lookEnv fe lk)) {ceAkiSet = akiSetOf style (Just (tocStyleName l)), ceKinsokuSet = kinsokuSetOf style (Just (tocStyleName l))}
         in sum [w | Box w _ <- fst (composeInlines env [CharStyle sp0 "toc-page-number" [Number sp0 999 Nothing]])]
   in maximum (0 : map widthAt [1 .. max 1 (min 6 depth)])

-- | W and u, measured once in the body role at the type size.
tocMetrics :: ComposeEnv -> (Sp, Sp)
tocMetrics env =
  let width is = sum [w | Box w _ <- fst (composeInlines env is)]
      sp0 = mkSpan (FileId 0) 0 0
   in (width [Number sp0 999 Nothing], width [Text sp0 "…"])

{- | A line of the index (docs/adr/0265): the heading of a section, or an
entry.
-}
data IndexLine = IndexHeadingLine ![Inline] | IndexEntryLine ![Inline]
  deriving stock (Eq, Show)

{- | The lines of the index (golem-driver ADR 0007, docs/adr/0265): with
headings, the heading of each section in the built-in character style
strong before its entries; a main entry and its pages, sub-entries
indented by a full-width space below their main entry (which is shown
once, without pages when it has no mark of its own); the references of an
entry after its pages. Pages are page labels written by 'pageLabelInlines'
(docs/adr/0260), as 'indexPageRuns' puts them; a mark without a page is
left out. The sections come sorted from S1.
-}
indexLines :: Bool -> Bool -> (SrcSpan -> Maybe PageLabel) -> [IndexSection] -> [IndexLine]
indexLines vertical headings pageOf = go Nothing
  where
    sp0 = mkSpan (FileId 0) 0 0
    txt = Text sp0
    go _ [] = []
    go prevMain (s : ss) =
      let (prevMain', entries) = mapAccumL entryLines prevMain (isGroups s)
       in [IndexHeadingLine [CharStyle sp0 "strong" [txt (isHeading s)]] | headings] <> concat entries <> go prevMain' ss
    entryLines prevMain g = case (igTerms g, igReadings g) of
      ([t], [r]) -> (Just (itText t, r), [IndexEntryLine (entry [] t g)])
      ([t, sub], [r, _]) -> (Just (itText t, r), [IndexEntryLine (itInlines t) | prevMain /= Just (itText t, r)] <> [IndexEntryLine (entry [txt "　"] sub g)])
      _ -> (prevMain, [])
    entry prefix term g =
      let runs = indexPageRuns (mapMaybe ends (igLocators g))
          refs = indexReferences (not (null (igLocators g))) (igSee g)
          -- the marks of the entry with their pages, in the order of its locators; the ends of ranges marked
          marks = concat [[(l, m, isEnd) | Just l <- [pageOf m]] | (m, isEnd) <- concatMap markEnds (igLocators g)]
          firstOn p onlyEnds = listToMaybe [m | (l, m, isEnd) <- marks, plIndex l == plIndex p, isEnd || not onlyEnds]
          -- a page number a link to the first mark of the entry on its page; the end of a range to an end mark there (docs/adr/0267)
          linked target l = case target of
            Just m -> [Resolved m RefPage "" (pageLabelInlines sp0 l)]
            Nothing -> pageLabelInlines sp0 l
          run (a, b)
            | plIndex a == plIndex b = linked (firstOn a False) a
            | otherwise = linked (firstOn a False) a <> [txt (if vertical then "〜" else "\x2013")] <> linked (firstOn b True <|> firstOn b False) b
       in prefix
            <> itInlines term
            <> (if null runs then [] else txt "　" : intercalate [txt (if vertical then "、" else ", ")] (map run runs))
            <> refs
    markEnds = \case
      AtMark (_, m) -> [(m, False)]
      Between (_, a) (_, b) -> [(a, False), (b, True)]
    ends = \case
      AtMark (_, m) -> (\l -> (l, l)) <$> pageOf m
      Between (_, a) (_, b) -> case (pageOf a, pageOf b) of
        (Just la, Just lb) -> Just (la, lb)
        (Just la, Nothing) -> Just (la, la)
        (Nothing, Just lb) -> Just (lb, lb)
        (Nothing, Nothing) -> Nothing

{- | The pages of the locators of an entry (docs/adr/0265), each a page or
the pages from its first to its last: the pages they cover cut into the
longest runs of pages next to each other, a page after the first page of a
section in a run of its own, by their places in the book. A run of two
pages or more is a range; one of one page is that page. A range whose end
is before its begin, or in another section (G07118, G07119), is its two
pages.
-}
indexPageRuns :: [(PageLabel, PageLabel)] -> [(PageLabel, PageLabel)]
indexPageRuns locs = merge (sortOn (bimap plIndex plIndex) (concatMap split locs))
  where
    split (a, b)
      | plIndex b < plIndex a || plSectionFirst a /= plSectionFirst b = [(a, a), (b, b)]
      | otherwise = [(a, b)]
    merge = \case
      (a, b) : (c, d) : rest
        | plIndex c <= plIndex b || (plIndex c == plIndex b + 1 && plSectionFirst c == plSectionFirst b) ->
            merge ((a, if plIndex d > plIndex b then d else b) : rest)
      x : rest -> x : merge rest
      [] -> []

{- | G07118 and G07119 of the ranges of the index on the settled pages
(docs/adr/0265), at their begin marks: the end on a page before the
begin, and the two ends in two sections.
-}
indexRangeDiagnostics :: Book -> (SrcSpan -> Maybe PageLabel) -> [Diagnostic]
indexRangeDiagnostics book pageOf =
  concat
    [ range (T.intercalate "/" (map itText (igTerms g))) a b
    | (_, sections) <- bookIndexes book,
      g <- concatMap isGroups sections,
      Between (_, a) (_, b) <- igLocators g
    ]
  where
    range name a b = case (pageOf a, pageOf b) of
      (Just la, Just lb)
        | plIndex lb < plIndex la -> [diagnostic "G07118" Error a ("索引の範囲の終わりのページが、始めのページより前にあります: " <> name)]
        | plSectionFirst la /= plSectionFirst lb -> [diagnostic "G07119" Error a ("索引の範囲の始めと終わりが、ノンブルの別のセクションにあります: " <> name)]
      _ -> []

{- | Page labels in the order of the pages, each page once (docs/adr/0260):
by their places, not their numbers, for iii and 3 have one number.
-}
labelsInOrder :: [PageLabel] -> [PageLabel]
labelsInOrder ls = Map.elems (Map.fromList [(plIndex l, l) | l <- ls])

{- | The lines of the list of a channel of a plugin (golem-doc ADR 0007):
the body of each entry, and with locators an ideographic space and its
pages as in the index.
-}
channelLines :: Bool -> (SrcSpan -> Maybe PageLabel) -> Bool -> [ChannelEntry] -> [[Inline]]
channelLines vertical pageOf locators = map line
  where
    sp0 = mkSpan (FileId 0) 0 0
    line e =
      let ps = labelsInOrder [l | (_, sp) <- ceLocations e, Just l <- [pageOf sp]]
       in ceBody e <> (if not locators || null ps then [] else Text sp0 "　" : intercalate [Text sp0 (if vertical then "、" else ", ")] (map (pageLabelInlines sp0) ps))

{- | The lines of the bibliography: the label of the entry (by its key and
number, such as @[n] @) and the entry, or the key when it has none; a URL is in the character style url (golem-doc ADR 0005),
and a link when it passes the checks of [link] (docs/adr ADR 0182).
-}
bibliographyLinesWithLabels :: (Text -> Int -> Text) -> Map Text [EntryPart Inline] -> [(Text, Int)] -> [[Inline]]
bibliographyLinesWithLabels labelFor bib cites =
  -- the number its own inline: the label of the entry (docs/adr ADR 0183)
  [ [Text sp0 label | let { label = labelFor k n }, not (T.null label)] <> merged (fromMaybe [EntryText k] (Map.lookup k bib))
  | (k, n) <- cites
  ]
  where
    sp0 = mkSpan (FileId 0) 0 0
    merged = \case
      EntryText a : EntryText b : rest -> merged (EntryText (a <> b) : rest)
      EntryText a : rest -> Text sp0 a : merged rest
      EntryMarkup _ is : rest -> is <> merged rest
      EntryStyled name parts : rest -> CharStyle sp0 name (merged parts) : merged rest
      EntryUrl u : rest
        | Nothing <- checkUrl u -> Link sp0 u [CharStyle sp0 "url" [Text sp0 u]] : merged rest
        | otherwise -> CharStyle sp0 "url" [Text sp0 u] : merged rest
      [] -> []
