-- | The numbers, the environments and the lines of footnotes and sidenotes (root ADR 0497).
module Golem.Typeset.Flow.Notes
  ( chapterPageNoteWarnings,
    renumberPageNotes,
    citationNoteNumberDiagnostics,
    pageNoteNumbers,
    adjustLimit,
    gridLine,
    softHyphenNotices,
    sidenoteMetrics,
    sidenoteDiagnostics,
    labelSpans,
    noteNumberDiagnostics,
    pageNoteNumberDiagnostics,
    placePageSidenotes,
    locatorMarks,
    noteLabelSpans,
    noteCounts,
    noteEnv,
    noteBodyLook,
    noteBodySource,
    notesTitleLook,
    Attached (..),
    NoteBodies (..),
    attachedTo,
    attachedNotes,
    attachedSidenotes,
    attachedMarks,
    unitAttached,
    sidenoteEnv,
    sidenotePrefix,
    anchoredByLine,
    lineIndexOfItems,
  )
where

import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrdOn)
import Data.List (mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble
import Golem.Doc.Citation (citationCount)
import Golem.Doc.IR
import Golem.Layout.FreeGeometry (faceOffset)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.Paginate
import Golem.Layout.Sidenotes (SidenoteError (..), placeSidenotes)
import Golem.LayoutSpec (PageGeometry (..), Rect (..), baselineRatio, sidenoteAreaFor)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Numerals.Format (renderMarkFormat)
import Golem.Numerals.Notation (arabic, notationNamed, ordinalEnNotation, writeNumber)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Project
import Golem.Project.Style.Resolve (paraSizeSource)
import Golem.Project.Style.Types (Composition (..), LineBreaks (..), NotesPlacement (..), ParaStyleDef (..), Style (..), dimToSp, noteStyleFor, paraStyle)
import Golem.Syntax
import Golem.Typeset.Flow.Types
import Golem.Typeset.Fonts
import Golem.Typeset.Pages (sourceAt)

-- | Warn once per chapter when its collected notes repeat a page-local number (root ADR 0402).
chapterPageNoteWarnings :: PdfInput -> Map (NoteChannel, Int) Int -> [Diagnostic]
chapterPageNoteWarnings inp numbers = mapMaybe chapter (bookChapters (piBook inp))
  where
    chapter docs = case reverse docs of
      Document fid _ : _
        | let style = docStyle inp fid,
          stNotesNumbering style == NumberPerPage,
          stNotesPlacement style == PlaceChapterEnd ->
            repeated Set.empty (concatMap documentNotes docs)
      _ -> Nothing
    repeated _ [] = Nothing
    repeated seen ((sp, n, _) : rest) = case Map.lookup (ChannelNote, n) numbers of
      Nothing -> repeated seen rest
      Just k
        | Set.member k seen -> Just (diagnostic "G07132" Warning sp "ページごとの注番号のため、章末の注の一覧に同じ番号が重なります。[notes] の numbering を \"chapter\" か \"book\" にすると、一覧の番号を区別できます")
        | otherwise -> repeated (Set.insert k seen) rest

{- | The marks of notes numbered per page with their numbers (docs/adr/0383),
on the settled pages: each page numbers the notes and the sidenotes it
calls apart, from 1 in the order of the book, which is that of their
numbers before the pages were known; the mark at the start of the body
takes the number of its mark in the text. A mark keeps the width it
reserved, so no line and no page changes: nothing is laid out again. A
layout of another numbering has no such marks and is as it is.
-}
renumberPageNotes :: [PageOutAt Sp] -> Built -> Built
renumberPageNotes pages built
  | isNothing (feMarkReserve fe) = built
  | otherwise =
      built
        { bLines = Map.map setLine (bLines built),
          bTableLines = Map.map (map (fmap setLine)) (bTableLines built),
          bFigures = Map.map (\pf -> pf {pfCaption = map partLine (pfCaption pf)}) (bFigures built),
          bCodes = Map.map (\ci -> ci {ciCaption = map partLine (ciCaption ci), ciCaptionSidenotes = [(row, sp, map partLine ls) | (row, sp, ls) <- ciCaptionSidenotes ci], ciContinued = line <$> ciContinued ci}) (bCodes built),
          bTableCaptions = Map.map caption (bTableCaptions built)
        }
  where
    fe = bFlowEnv built
    caption cc@CodeCaptionSidenotes {} = cc {ccLines = map partLine (ccLines cc), ccSidenotes = [(row, sp, map partLine ls) | (row, sp, ls) <- ccSidenotes cc]}
    caption cc = cc {ccLines = map partLine (ccLines cc)}
    numbers = pageNoteNumbers pages built
    numberOf ch n = Map.findWithDefault n (ch, n) numbers
    env = feBodyEnv fe
    line l = l {lineItems = map item (lineItems l)}
    item = \case
      Box w c -> Box w (renumberMark env numberOf c)
      other -> other
    partLine pl = pl {ptLine = line (ptLine pl)}
    setLine sl = sl {slLine = line (slLine sl), slNotes = [(k, map line ls) | (k, ls) <- slNotes sl], slSidenotes = [(sp, map partLine ls) | (sp, ls) <- slSidenotes sl]}

{- | Check only composed deferred marks after the actual page numbers settle.
An out-of-range S1 number may become representable on its final page.
A number the notation cannot write is G03171 (root ADR 0547).
-}
citationNoteNumberDiagnostics :: FileId -> Built -> [Diagnostic]
citationNoteNumberDiagnostics styleFile built =
  nubOrdOn
    (\diagnosis -> (diagSpan diagnosis, diagMessage diagnosis))
    [ diagnostic "G03171" Error (mkSpan styleFile 0 0) ("差し込み {first-note} の数を " <> name <> " で表せません: " <> T.pack (show number))
    | line <- lines',
      Box _ box <- lineItems line,
      Just mark <- [bcMark box],
      Just (CiteNoteMarkNumber _ number _ _ (Just name)) <- [mbNumber mark],
      Just notation <- [if name == "ordinal-en" then Just ordinalEnNotation else notationNamed name],
      null (writeNumber notation (toInteger number))
    ]
  where
    lines' =
      concatMap setLines (Map.elems (bLines built))
        <> concatMap (concatMap (setLines . snd)) (Map.elems (bTableLines built))
        <> concatMap (map ptLine . pfCaption) (Map.elems (bFigures built))
        <> concatMap (map ptLine . ciCaption) (Map.elems (bCodes built))
        <> concatMap (map ptLine . ccLines) (Map.elems (bTableCaptions built))
    setLines set = slLine set : concatMap snd (slNotes set) <> concatMap (map ptLine . snd) (slSidenotes set)

{- | The number each note and sidenote takes on its page (docs/adr/0383),
by its channel and its number in the book: its place among the marks of
its channel on the page where its mark is first set (a header row of a
table is set again on later pages), in the order of the book. The marks are
those of the lines of the text, the headings, the tables and their
captions, the captions of figures and code blocks, and those of the lines
of the bodies of the footnotes and the sidenotes on the page (root ADR
0875).
-}
pageNoteNumbers :: [PageOutAt Sp] -> Built -> Map (NoteChannel, Int) Int
pageNoteNumbers pages built =
  Map.fromList
    [ ((ch, n), k)
    | (_, calls) <- Map.toAscList byPage,
      (ch, ns) <- Map.toList (Map.fromListWith (<>) [(ch, [n]) | (ch, n) <- calls]),
      (k, n) <- zip [1 ..] (Set.toAscList (Set.fromList ns))
    ]
  where
    -- the first page of each call, then the calls of each page
    firstPages = Map.fromListWith min [(call, poNumber p) | p <- pages, l <- columnLines p <> footnoteLinesOn p, call <- callsIn l]
    byPage = Map.fromListWith (<>) [(pg, [call]) | (call, pg) <- Map.toList firstPages]
    callsIn l = [(mnChannel mn, mnNumber mn) | Box _ c <- lineItems l, Just mb <- [bcMark c], Just mn <- [mbNumber mb], mnCall mn]
    bodies = Map.fromList (concatMap slNotes (Map.elems (bLines built)))
    footnoteLinesOn p = concat [take count (drop from (Map.findWithDefault [] key bodies)) | (key, from, count) <- poFootnotes p]
    -- a line and the sidenotes set beside it
    linesAt lid = maybe [] (\sl -> slLine sl : concatMap (map ptLine . snd) (slSidenotes sl)) (Map.lookup lid (bLines built))
    captionBodies notes = [ptLine pl | (_, _, ls) <- notes, pl <- ls]
    columnLines p =
      concat
        [ case s of
            SLine lid ->
              linesAt lid
                <> map (slLine . snd) (Map.findWithDefault [] lid (bTableLines built))
                <> maybe [] (\cc -> map ptLine (ccLines cc) <> captionBodies (captionSidenotes cc)) (Map.lookup lid (bTableCaptions built))
            SHeading lid m -> concatMap linesAt [lid .. lid + m - 1]
            SCode lid k _ ->
              concatMap linesAt [lid .. lid + k - 1]
                <> concat [map ptLine (ciCaption ci) <> captionBodies (ciCaptionSidenotes ci) | Just ci <- [Map.lookup lid (bCodes built)], lid == ciFirst ci]
            SFigure fid -> figureCaption fid
            SWrapped fid -> figureCaption fid
            SPageFigure fid -> figureCaption fid
        | (_, s) <- sortOn fst (poSlots p)
        ]
    figureCaption fid = maybe [] (map ptLine . pfCaption) (Map.lookup fid (bFigures built))

{- | The most grid lines a column may have with @page-lines (docs/adr ADR
0030): the grid goes on past the type area in the direction of the
lines, as long as the face of a line stays inside the trimmed page.
-}
adjustLimit :: PageGeometry -> Int
adjustLimit geom =
  let n = length (pgLineGrid geom)
      fs = pgFontSize geom
      at = gridLine geom
      areas = [pgTypeArea geom, pgTypeAreaEven geom]
      inside k
        | pgVertical geom = all (\r -> rectX r + rectW r - at k - Sp (unSp fs `div` 2) >= 0) areas
        | otherwise = all (\r -> rectY r + rectH r - at k - (fs - L.zwToSp fs baselineRatio) >= 0) areas
   in n + length (takeWhile inside [n .. n + 999])

{- | The position of grid line @k@ from the type area, past its last line
too (docs/adr ADR 0030).
-}
gridLine :: PageGeometry -> Int -> Sp
gridLine geom k = case (drop k grid, grid) of
  (g : _, _) -> g
  (_, g0 : _) -> g0 + fromIntegral k * pgLinePitch geom
  _ -> fromIntegral k * pgLinePitch geom
  where
    grid = pgLineGrid geom

{- | G07123 and G07124 (docs/adr ADR 0272): a notice for each soft hyphen
of the book that is not a break, at the soft hyphen ([shy] where it is
written so), in the order of the documents and their blocks. A soft
hyphen without a letter of its element on either side is G07123, one in
text that does not break, or next to it with a letter on either side,
G07124 (docs/adr ADR 0297); one before the first letter of its
element is neither. The lines Golem makes are not read: what they show is
written in the source, and reported there.
-}
softHyphenNotices :: PdfInput -> [Diagnostic]
softHyphenNotices inp =
  [ notice code (siteSpan sp off) msg
  | Document fid bs <- bookDocs (piBook inp),
    let env = (defaultComposeEnv 0) {ceRestyle = restyle (docStyle inp fid), ceSourceAt = sourceAt sources},
    b <- bs,
    is <- blockInlineLists b,
    (sp, off, note) <- softHyphenSites env is,
    let (code, msg) = case note of
          ShyNotBetweenLetters -> ("G07123", "ソフトハイフンの前か後ろが語の字でないので、分割の候補にしません")
          ShyInUnbreakable -> ("G07124", "改行しない文字（コード、URL、リンク、改行しない範囲）の中か隣のソフトハイフンなので、分割の候補にしません")
  ]
  where
    sources = Map.map (TE.encodeUtf8 . sfText) (projectSources (piProject inp))
    -- the soft hyphen in the source: U+00AD, or [shy]
    siteSpan sp off
      | off < 0 = sp
      | otherwise =
          let len = case Map.lookup (spanFile sp) sources of
                Just src | "[shy]" `BS.isPrefixOf` BS.drop off src -> 5
                _ -> 2
           in mkSpan (spanFile sp) off (off + len)

{- | The role, size and line pitch of sidenotes: the role and size of the
paragraph style sidenote (golem-driver ADR 0011), the body pitch scaled
to the size.
-}
sidenoteMetrics :: Style -> PageGeometry -> (Text, Sp, Sp)
sidenoteMetrics style geom =
  let (role, size) = paraFace style geom "sidenote"
   in (role, size, Sp (unSp (pgLinePitch geom) * unSp size `div` unSp (pgFontSize geom)))

{- | Sidenotes the PDF cannot place (golem-driver ADR 0006): in vertical
writing (G07032), without a sidenote column (G07034), or in a footnote or
a caption (G07035).
-}
sidenoteDiagnostics :: PageGeometry -> Book -> [Diagnostic]
sidenoteDiagnostics geom book
  | pgVertical geom = concatMap (verticalSidenotes (defaultComposeEnv 0) {ceVertical = True}) inlineLists
  | otherwise = case pgSidenotes geom of
      Nothing -> [diagnostic "G07034" Error sp "傍注の領域（style.toml の [sidenotes]）のない版面では傍注を使えません" | (sp, _) <- sites]
      Just _ -> [diagnostic "G07035" Error sp "PDF では、脚注の本文と図版のキャプションの中に傍注を置けません" | (sp, False) <- sites]
  where
    blocks = concat [bs | Document _ bs <- bookDocs book]
    -- every list of inlines of the book, captions included
    inlineLists = concatMap blockNoteInlineLists blocks
    -- each sidenote, and whether it is in the text flow
    sites = concatMap siteBlock blocks
    siteBlock b@(Block _ _ _ body) = case body of
      FigureBlock fig -> [(sp, False) | is <- concatMap blockNoteInlineLists (figCaption fig), (sp, _) <- concatMap (inlineSites True) is]
      _ -> [x | is <- blockNoteInlineLists b, x <- concatMap (inlineSites True) is]
    inlineSites flow = \case
      Sidenote sp _ _ nb -> (sp, flow) : concatMap (inlineSites flow) (concat (noteParagraphs nb))
      Note _ _ _ nb -> concatMap (inlineSites False) (concat (noteParagraphs nb))
      Endnote _ _ _ nb -> concatMap (inlineSites False) (concat (noteParagraphs nb))
      Kenten _ _ xs -> concatMap (inlineSites flow) xs
      Color _ _ xs -> concatMap (inlineSites flow) xs
      CharStyle _ _ xs -> concatMap (inlineSites flow) xs
      OpenTypeFeatures _ _ _ xs -> concatMap (inlineSites flow) xs
      FontAxes _ _ _ xs -> concatMap (inlineSites flow) xs
      FontFallback _ _ xs -> concatMap (inlineSites flow) xs
      Outlined _ xs -> concatMap (inlineSites flow) xs
      Resolved _ _ _ xs -> concatMap (inlineSites flow) xs
      Distribute _ _ xs -> concatMap (inlineSites flow) xs
      Boxed _ _ xs -> concatMap (inlineSites flow) xs
      _ -> []

-- | The block of each label, where G07021 points (golem-driver ADR 0016).
labelSpans :: Book -> Map Text SrcSpan
labelSpans book = Map.fromListWith (\_ old -> old) (concatMap site (concat [bs | Document _ bs <- bookDocs book]))
  where
    site (Block sp l _ body) =
      [(name, sp) | Just name <- [l]] <> case body of
        BulletList items -> concatMap (concatMap site . itemBlocks) items
        OrderedList items -> concatMap (concatMap site . itemBlocks) items
        DefList gs -> concatMap (concatMap (concatMap site) . dgDefs) gs
        FigureBlock fig -> concatMap site (figCaption fig)
        TocBlock _ held -> concatMap site held
        _ -> []

{- | Numbers of notes that the notation of [notes] mark-format cannot
write (docs/adr/0177): G07102 at the note, whatever the target. Numbered
per page, the numbers of the book are those of HTML, EPUB and plain text
alone, and the PDF checks the numbers of its pages once it knows them
(docs/adr/0383): the first argument says whether the targets are the PDF
alone, whose book numbers are then not checked.
-}
noteNumberDiagnostics :: Bool -> Style -> Book -> [Diagnostic]
noteNumberDiagnostics pdfOnly style book =
  [ diagnostic "G07102" Error sp ("注の番号 " <> T.pack (show n) <> " は、[notes] の mark-format " <> renderMarkFormat fmt <> " で表せません")
  | -- numbered per page, the numbers of the pages are checked once they are known (docs/adr/0383)
    not pdfOnly || stNotesNumbering style /= NumberPerPage,
    d <- bookDocs book,
    (sp, n, _) <- documentNotes d,
    -- a number that is not known is set as it is in every notation (root ADR 0872)
    n > 0,
    null (writeNumber (mfNotation fmt) (toInteger n))
  ]
  where
    fmt = stNotesMarkFormat style

{- | G07102 for notes numbered per page (docs/adr/0383): a number of a page
that the notation of [notes] mark-format cannot write, at the note.
-}
pageNoteNumberDiagnostics :: Style -> Book -> Map (NoteChannel, Int) Int -> [Diagnostic]
pageNoteNumberDiagnostics style book numbers =
  [ diagnostic "G07102" Error sp ("注の番号 " <> T.pack (show k) <> " は、[notes] の mark-format " <> renderMarkFormat fmt <> " で表せません")
  | stNotesNumbering style == NumberPerPage,
    d <- bookDocs book,
    (sp, n, _) <- documentNotes d,
    Just k <- [Map.lookup (ChannelNote, n) numbers],
    null (writeNumber (mfNotation fmt) (toInteger k))
  ]
  where
    fmt = stNotesMarkFormat style

{- | Places the sidenotes of a page in its sidenote column (golem-driver
ADR 0006): each wants the top of the line of its marker; they keep their
order, half a body pitch apart. Takes the sidenote pitch and size of a
sidenote by its span (docs/adr ADR 0014).
-}
placePageSidenotes :: PageGeometry -> Bool -> (SrcSpan -> (Sp, Sp)) -> Map Int SetLine -> Map Int CodeCaption -> Map Int CodeInfo -> PageOutAt Sp -> Either [Diagnostic] [PlacedSidenote]
placePageSidenotes geom free metricsOf lineMap tableCaptions codes p =
  let bodyPitch = pgLinePitch geom
      lineIds = \case
        SLine lid -> [lid]
        SHeading lid m -> [lid .. lid + m - 1]
        _ -> []
      captionNotes slot = \case
        SLine lid | Just cap <- Map.lookup lid tableCaptions -> atCaption slot (ccPitch cap) (captionSidenotes cap)
        SCode lid _ _ | Just ci <- Map.lookup lid codes, lid == ciFirst ci -> atCaption slot (ciCaptionPitch ci) (ciCaptionSidenotes ci)
        _ -> []
      atCaption slot pitch entries = [(sp, slot + (if free then faceOffset bodyPitch (pgFontSize geom) else 0) + fromIntegral row * pitch, ls) | (row, sp, ls) <- entries]
      notes = sortOn (\(_, top, _) -> top) (ordinaryNotes <> concat [captionNotes slot item | (slot, item) <- poSlots p])
      ordinaryNotes =
        [ (sp, slot, ls)
        | (slot, s) <- sortOn fst (poSlots p),
          lid <- lineIds s,
          Just sl <- [Map.lookup lid lineMap],
          (sp, ls) <- slSidenotes sl
        ]
      height sp ls = let (pitch, size) = metricsOf sp in fromIntegral (max 1 (partRows ls) - 1) * pitch + size
      columnH = maybe 0 rectH (sidenoteAreaFor geom (poNumber p))
      at i = case drop i notes of
        ((sp, _, _) : _) -> sp
        [] -> mkSpan (FileId 0) 0 0
   in if null notes
        then Right []
        else case placeSidenotes columnH (Sp (unSp bodyPitch `div` 2)) [(want, height sp ls) | (sp, want, ls) <- notes] of
          Right tops -> Right [PlacedSidenote sp t ls | ((sp, _, ls), t) <- zip notes tops]
          Left (TooTall i) -> Left [diagnostic "G07033" Error (at i) "傍注が傍注の領域より高く、収まりません"]
          Left (DoesNotFit i) -> Left [diagnostic "G07033" Error (at i) "このページの傍注が傍注の領域に収まりません"]

-- | The marks of a locator of the index: a mark, or the two ends of a range (docs/adr/0265).
locatorMarks :: IndexLocator -> [(FileId, SrcSpan)]
locatorMarks = \case
  AtMark m -> [m]
  Between a b -> [a, b]

-- | The label of each note that has one, by the span of the note (root ADR 0422).
noteLabelSpans :: Book -> Map SrcSpan Text
noteLabelSpans book = Map.fromList [(ltSpan t, l) | (l, t@LabelTarget {ltNote = Just _}) <- Map.toList (bookLabels book)]

{- | How many notes and how many sidenotes the book has (docs/adr/0383):
numbered per page, the book numbers them in its order before the pages
are known, so the largest number of each is how many there are.
-}
noteCounts :: Book -> (Int, Int)
noteCounts book =
  let found = bookNoteSites book
   in (maximum (0 : [n | (ChannelNote, n, _) <- found]), maximum (0 : [n | (ChannelSidenote, n, _) <- found]))

{- | The composition of the notes of a unit: the paragraph style of
[notes] body-style in its document's style, or the body size of its
document's style without one (docs/adr/0366).
-}
noteEnv :: FlowEnv -> Style -> ComposeEnv
noteEnv fe st0 = let st = noteStyleFor PlaceFoot st0 in (withDocStyle st (lookEnv fe (noteBodyLook st (feGeom fe)))) {ceAkiSet = akiSetOf st (stNotesBodyStyle st), ceKinsokuSet = kinsokuSetOf st (stNotesBodyStyle st), ceSizeSource = noteBodySource st}

{- | The look of the bodies of footnotes and of notes at the end of a
chapter (docs/adr/0366): the role, the size and the keys of the paragraph
style of [notes] body-style; the body role at the size of the grid without
one. The marks in the text do not take it.
-}
noteBodyLook :: Style -> PageGeometry -> Look
noteBodyLook st geom = case stNotesBodyStyle st of
  Nothing -> bodyLook st (pgFontSize geom)
  Just n -> uncurry (styleLook st (Just n)) (paraFace st geom n)

-- | The definition that decides the size of the bodies of notes (docs/adr/0366).
noteBodySource :: Style -> SizeSource
noteBodySource st = maybe SourceGrid (paraSizeSource st . Just) (stNotesBodyStyle st)

{- | The look of the title of the list of notes at the end of a chapter
and the definition of its size (docs/adr/0366): the role, the size and the
keys of the paragraph style of [notes] heading-style; those of the
headings of level 2 without one.
-}
notesTitleLook :: Text -> Style -> PageGeometry -> (Look, SizeSource)
notesTitleLook lang st geom = case stNotesHeadingStyle st of
  Nothing -> (uncurry (styleLook st Nothing) (headingFace lang st geom 2), SourceHeading 2)
  Just n -> (uncurry (styleLook st (Just n)) (paraFace st geom n), paraSizeSource st (Just n))

-- | What a mark in the text brings with it: the body of a footnote, the body of a sidenote, or an index mark.
data Attached
  = AttachedNote !NoteId [Line]
  | AttachedSidenote !SrcSpan [PartLine]
  | AttachedMark !SrcSpan

-- | How the bodies of notes are set.
data NoteBodies = NoteBodies
  { -- | the lines of a footnote, by its key, its number and its paragraphs; Nothing when the notes are at the end of the chapter (golem-driver ADR 0026)
    nbFootnote :: Maybe (NoteId -> Int -> [[Inline]] -> [Line]),
    -- | the lines of a sidenote, by its span, its number and its paragraphs
    nbSidenote :: SrcSpan -> Int -> [[Inline]] -> [PartLine],
    -- | the marks in the paragraphs of a body
    nbAnchors :: [[Inline]] -> [Golem.Layout.Japanese.Anchor]
  }

{- | What the marks of composed inlines bring, each with the item index of
its mark. The body of a note is followed by what its own marks bring, to
any depth and in the order of the marks, all at the index of the mark in
the text, before what the next mark in the text brings (root ADR 0875). The
key of a footnote is its span, told apart through the whole book with the
notes in notes (root ADR 0810), and its place among the footnotes of that
span in its own inlines (golem-driver ADR 0018).
-}
attachedTo :: NoteBodies -> [Golem.Layout.Japanese.Anchor] -> [(Int, Attached)]
attachedTo bodies = concat . snd . mapAccumL attach Map.empty
  where
    attach :: Map SrcSpan Int -> Golem.Layout.Japanese.Anchor -> (Map SrcSpan Int, [(Int, Attached)])
    attach seen = \case
      AnchorNote i n sp body ->
        let k = Map.findWithDefault 0 sp seen
            key = NoteId sp k
         in (Map.insert sp (k + 1) seen, concat [(i, AttachedNote key (footnote key n body)) : inside i body | Just footnote <- [nbFootnote bodies]])
      AnchorSidenote i n sp body -> (seen, (i, AttachedSidenote sp (nbSidenote bodies sp n body)) : inside i body)
      AnchorIndex i sp -> (seen, [(i, AttachedMark sp)])
      _ -> (seen, [])
    inside i body = [(i, a) | (_, a) <- attachedTo bodies (nbAnchors bodies body)]

-- | The footnotes among what the marks bring.
attachedNotes :: [(Int, Attached)] -> [(Int, NoteId, [Line])]
attachedNotes as = [(i, key, ls) | (i, AttachedNote key ls) <- as]

-- | The sidenotes among what the marks bring.
attachedSidenotes :: [(Int, Attached)] -> [(Int, SrcSpan, [PartLine])]
attachedSidenotes as = [(i, sp, ls) | (i, AttachedSidenote sp ls) <- as]

-- | The index marks among what the marks bring.
attachedMarks :: [(Int, Attached)] -> [(Int, SrcSpan)]
attachedMarks as = [(i, sp) | (i, AttachedMark sp) <- as]

-- | What the marks of a unit bring, by the item indices of its anchors.
unitAttached :: FlowEnv -> Unit -> [Golem.Layout.Japanese.Anchor] -> [(Int, Attached)]
unitAttached fe u =
  attachedTo
    NoteBodies
      { nbFootnote = if feNotesAtEnd fe then Nothing else Just (\key -> footnoteLines feHere (withFileExceptions fe (spanFile (noteIdSpan key)) env) st key),
        nbSidenote = \sp n body -> sidenoteLines feHere st sp n (concat body),
        nbAnchors = snd . composeInlines env . concat
      }
  where
    st = uStyle u
    env = noteEnv fe st
    feHere = fe {feDocumentIndex = uDocumentIndex u}

{- | The lines of the body of a footnote (docs/adr/0263): its paragraphs
broken one after another at the measure, the mark of its number at the
start of the first (golem-driver ADR 0018), the others from the start of
the line without a mark, no indent and no space between them.
-}
footnoteLines :: FlowEnv -> ComposeEnv -> Style -> NoteId -> Int -> [[Inline]] -> [Line]
footnoteLines fe env st0 k n ps =
  let st = noteStyleFor PlaceFoot st0
   in concat
        [ map flattenLine (brLines (breakParagraph (adjustedParams st (stNotesBodyStyle st) (feParams fe)) (const (feMeasure fe)) (labelled (fst (composeInlines env' is)))))
        | (j, offset, para) <- zip3 [0 :: Int ..] (scanl (\count paragraph -> count + citationCount paragraph) 0 ps) ps,
          let (env', is) =
                if j == 0
                  then (noteCitationEnv fe (NoteCitationContext (noteIdSpan k) FootnoteChannel n offset) env {ceSite = noteSite k, ceLabelInlines = noteMarkCount st (ceVertical env) (noteIdSpan k) n, ceLabelLink = Just (LinkTo (DestNoteMark k))}, withNoteMark st (ceVertical env) (noteIdSpan k) n para)
                  else (noteCitationEnv fe (NoteCitationContext (noteIdSpan k) FootnoteChannel n offset) env {ceSite = noteParagraphSite k j, ceLabelInlines = 0}, para),
          -- numbered per page, the mark at the start is one box of the reserved width (docs/adr/0383); set flat, one box too (docs/adr/0381)
          let labelled = if j == 0 && noteMarkBoxed st (ceVertical env) n then markLabelBox env' ChannelNote n else id
        ]

{- | The lines of a sidenote body: their size, the column width, the marker
first (golem-driver ADR 0006), in the role and size of the paragraph style
sidenote of the document (docs/adr ADR 0014), set as a paragraph of
sidenote (docs/adr/0367).
-}
sidenoteLines :: FlowEnv -> Style -> SrcSpan -> Int -> [Inline] -> [PartLine]
sidenoteLines fe st sp n snBody =
  let geom = feGeom fe
      (_, snSize', _) = sidenoteMetrics st geom
      prefix = sidenotePrefix fe sp n
      snEnv = (withFileExceptions fe (spanFile sp) (sidenoteEnv fe st)) {ceSite = sidenoteSite sp n, ceLabelInlines = length prefix}
      snParts = if (paraStyle st (Just "sidenote") >>= psLineBreaks) == Just KeepLines then splitAtLineBreaks (prefix <> snBody) else [prefix <> snBody]
      offsets = Map.fromList (zip [0 :: Int ..] (scanl (\count part -> count + citationCount part) 0 snParts))
      atOccurrence j = noteCitationEnv fe (NoteCitationContext sp SidenoteChannel n (Map.findWithDefault 0 j offsets))
      snParams = (adjustedParams st (Just "sidenote") (feParams fe)) {pEmergencyStretch = dimToSp snSize' (compEmergencyStretch (stComposition (piStyle (feInput fe))))}
      snMeasure = maybe 0 (rectW . fst) (pgSidenotes geom)
      -- numbered per page, the number at the start is one box of the reserved width (docs/adr/0383)
      labelled j = case ceSidenoteMarker (feBodyEnv fe) of
        MarkerNumber | j == 0, isJust (feMarkReserve fe) -> markLabelBox snEnv ChannelSidenote n
        _ -> id
   in -- the paragraph of the body, the number first, in the indents of sidenote (docs/adr/0367)
      partLines st geom "sidenote" snMeasure (\j width is -> map flattenLine (brLines (breakParagraph snParams width (labelled j (fst (composeInlines (atOccurrence j (if j == 0 then snEnv else snEnv {ceLabelInlines = 0})) is)))))) [prefix <> snBody]

-- | The composition of sidenotes: the role and size of the paragraph style sidenote of the document (docs/adr ADR 0014).
sidenoteEnv :: FlowEnv -> Style -> ComposeEnv
sidenoteEnv fe st =
  let (snRole, snSize', _) = sidenoteMetrics st (feGeom fe)
   in (withDocStyle st (lookEnv fe (styleLook st (Just "sidenote") snRole snSize'))) {ceAkiSet = akiSetOf st (Just "sidenote"), ceKinsokuSet = kinsokuSetOf st (Just "sidenote"), ceSizeSource = paraSizeSource st (Just "sidenote")}

-- | The number of a sidenote before its body; it is at the sidenote (golem-cli ADR 0008).
sidenotePrefix :: FlowEnv -> SrcSpan -> Int -> [Inline]
sidenotePrefix fe sp n = case ceSidenoteMarker (feBodyEnv fe) of
  -- numbered per page, the number is an inline of its own, the label (docs/adr/0383)
  MarkerNumber | isJust (feMarkReserve fe) -> [Text sp number, Text sp " "]
  MarkerNumber -> [Text sp (number <> " ")]
  MarkerSymbol -> [Text sp "※ "]
  MarkerNone -> []
  where
    number = markPartsText (noteMarkParts False False "" arabic n "")

{- | The notes, sidenotes and index marks of composed inlines in the body
size of a document's style, by the line that holds them.
-}
anchoredByLine :: FlowEnv -> Style -> [Item] -> [Golem.Layout.Japanese.Anchor] -> [Line] -> (Map Int [(NoteId, [Line])], Map Int [(SrcSpan, [PartLine])], Map Int [SrcSpan])
anchoredByLine fe st items anchors ls =
  let lineOf = lineIndexOfItems items ls
      env = withDocStyle st (feBodyEnv fe)
      attached =
        attachedTo
          NoteBodies
            { nbFootnote = if feNotesAtEnd fe then Nothing else Just (\key -> footnoteLines fe (withFileExceptions fe (spanFile (noteIdSpan key)) env) (piStyle (feInput fe)) key),
              nbSidenote = \sp n body -> sidenoteLines fe st sp n (concat body),
              nbAnchors = snd . composeInlines env . concat
            }
          anchors
      byLine xs = Map.fromListWith (flip (<>)) [(lineOf i, [x]) | (i, x) <- xs]
   in ( byLine [(i, (key, note)) | (i, key, note) <- attachedNotes attached],
        byLine [(i, (sp, note)) | (i, sp, note) <- attachedSidenotes attached],
        byLine (attachedMarks attached)
      )

-- | Which line (0-based) contains the item at an index.
lineIndexOfItems :: [Item] -> [Line] -> Int -> Int
lineIndexOfItems _ ls i =
  -- the boxes of a [distribute] count as the one box they were (root ADR 0491)
  let counts = scanl1 (+) (map (length . filter (not . isOpened) . lineItems) ls)
   in length (takeWhile (<= i) counts) `min` max 0 (length ls - 1)
