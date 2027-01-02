-- | Frames and the wrapping of text around them (root ADR 0497).
module Golem.Typeset.Flow.Frames
  ( layoutFrames,
    continuationPages,
    layoutPaths,
    placedPage,
    aroundCuts,
    hasAroundFrames,
    assumedMasters,
    avoidAcross,
    avoidLines,
    besideRows,
    besideTake,
    besideParagraphs,
    besideControlFlow,
    paperOf,
    imageRectAt,
    frameShapeOf,
    masterFrameRect,
    bodyAreaGeometry,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (join)
import Data.Bifunctor (first, second)
import Data.Containers.ListUtils (nubOrdOn)
import Data.Either (fromRight, lefts)
import Data.Foldable (toList)
import Data.List (mapAccumL, sortOn, zip4)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe)
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Assemble.FrameMarkup (FrameSlot (..), MarkupInlines (..), markupOn)
import Golem.Doc.IR
import Golem.Doc.Validate (inlineSpan)
import Golem.Geometry (Path (..), Segment (..), SubPath (..), rectPath)
import Golem.Geometry.Polygon (flattenPath)
import Golem.Layout.BoxModel (BoxOverflow (..), BoxParagraph (..), LineSlot (..), Writing (..), alignedOffsets, flowInBoxAsFar, textBox)
import Golem.Layout.FreeGeometry (faceOffset)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.PageLabel (PageLabel)
import Golem.Layout.Paginate
import Golem.Layout.Wrap (Exclusion (..), lineTake)
import Golem.LayoutSpec (MasterGeometry (..), PageGeometry (..), Rect (..), Shape (..), ShapeContent (..), Side (..), baselineRatio, gutterSideFor, pathShape, pgBindingRight, spreadPartner)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Pdf qualified as P
import Golem.Project
import Golem.Project.Style.Resolve (paraSizeSource)
import Golem.Project.Style.Types (FrameDef (..), FrameLink (..), FramePositionAnchor (..), FrameShape (..), FrameWrap (..), FrameXFrom (..), GradientDef, Grid (..), GridAlignment (..), MasterDef (..), Page (..), ParaAlign (..), ParaStyleDef (..), PathDef (..), Style (..), dimToSp, frameBaselineTop, frameShape, paraStyle, resolvedParagraphPitch)
import Golem.Syntax
import Golem.Typeset.Flow.Built
import Golem.Typeset.Flow.FrameMarkup (fillMarkup)
import Golem.Typeset.Flow.Geometry
import Golem.Typeset.Flow.Heads
import Golem.Typeset.Flow.Input
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId, unitAfter, unitsBetween)
import Golem.Typeset.Flow.Units
import Golem.Typeset.Fonts
import Golem.Unicode.Grapheme (graphemeClusters)

{- | A frame asked for on a page (root ADR 0438): its name, where it was
asked for, whether a master page asks, the style of its paragraphs and
what it holds.
-}
data FrameAsk = FrameAsk
  { faName :: !Text,
    faSpan :: !SrcSpan,
    faMaster :: !Bool,
    faStyle :: !Style,
    faContent :: !FrameContent
  }

{- | What a frame holds: paragraphs, or an image by its file and page (root
ADR 0527); or the paragraphs of the markup of a master page with the values
of the page (root ADR 0809).
-}
data FrameContent = FrameText ![[Inline]] | FrameImageOf !(Text, Int) | FrameMarkedUp ![[Inline]]

{- | The text frames of the settled pages (root ADR 0438), by page number,
and their errors. A master page puts its frames on each of its pages,
each holding the text of its [frames.<name>]. A @frame puts its frame on
the page of the last line of the nearest block before it in its file that
has lines; without one, on the page of the first line of the nearest
block after it; without either, on the first page of its file. A page
holds the frames of its master page first, then those of the @frame in
the order of the book.

A name a page already holds is G07140, and the frame is not put again. A
@frame of a frame of wrap = "around" is G07137, and one of the next frame of
a link of [frame-links] G03393 (root ADR 0674). The text of a frame goes on
in the frames of its links ('placeFrame'); text left past the last is the
warning G07139 with what is known of it ('overflowWarning'), once for each
frame of a master page with the pages it is over on, and the lines that
fit stay. A line beside a drop cap no longer than 0 is G07150 (root ADR
0510), and the frame is left empty; those of a master page are reported
once for each frame. The result is the errors, the warnings and the
frames by page.

The markup of a frame has the folio and the running head of its page (root ADR
0809). A markup with either sets nothing on a blank page. The pages that the
links add after the last ('continuationPages') have the markup of their master
page too, as they have a folio beside the type area.
-}
layoutFrames :: Sp -> PdfInput -> PageGeometry -> Map (Text, Int) (P.FigureContent, (Rational, Rational)) -> PdfLayout -> ([Diagnostic], [Diagnostic], Map Int [PlacedFrame])
layoutFrames origin inp geom images layout =
  let style = piStyle inp
      defs = stFrames style
      firsts = [p | (p : _) <- pagesOf (plPages layout)]
      numbers = map poNumber firsts
      lastPage = maximum (0 : numbers)
      tableSpan name = fromMaybe (mkSpan (piStyleFile inp) 0 0) (manifestValueSpan (piStyleFile inp) (piStyleText inp) ["frames", name])
      markups = bookFrameMarkup (piBook inp)
      -- the image of a frame of style.toml, its markup (root ADR 0809) or its text (root ADR 0527)
      masterContent values p m name sp = case Map.lookup name defs >>= frImage of
        Just path -> FrameImageOf (path, 1)
        Nothing | Just markup <- Map.lookup name markups -> FrameMarkedUp (pageMarkup values p m name sp (markupOn (poNumber p) markup))
        Nothing -> FrameText [[Text sp t] | Just f <- [Map.lookup name defs], Just t <- [frText f], not (T.null t)]
      pageMarkup values p m name sp markup
        | poBlank p && not (Map.null (miSlots markup)) = []
        | otherwise = fillMarkup sp (slotValue values (maybe (pgVertical geom) (frameVertical geom) (Map.lookup name defs)) p m sp) markup
      asksOn pagesLayout =
        [ (poNumber p, FrameAsk name sp True style (masterContent values p m name sp))
        | (p : _, Just (master, m)) <- zip (pagesOf (plPages pagesLayout)) (pageMasterNames inp geom pagesLayout),
          Just md <- [Map.lookup master (stMasters style)],
          name <- mdFrames md,
          let sp = tableSpan name
        ]
        where
          values = pageValues inp geom pagesLayout
      masterAsks = asksOn layout
      blocks = [(fid, sp, name, bs) | Document fid docBlocks <- bookDocs (piBook inp), Block sp _ _ (FrameBlock name bs) <- frameBlocksIn docBlocks]
      pageOf = placedPage inp layout
      -- a @frame of a figure holds its image (root ADR 0527)
      blockContent = \case
        [Block _ _ _ (FigureBlock f)] -> FrameImageOf (fromMaybe "" (figureFileSource (figSource f)), maybe 1 fromIntegral (figPage f))
        bs -> FrameText [is | Block _ _ _ (Paragraph _ is) <- bs]
      blockAsks = [(n, FrameAsk name sp False (docStyle inp fid) (blockContent bs)) | (fid, sp, name, bs) <- blocks, Just n <- [pageOf fid sp]]
      aroundErrors =
        [ diagnostic "G07137" Error sp ("@frame のフレームには wrap = \"around\" を使えません: " <> name)
        | (_, sp, name, _) <- blocks,
          Just f <- [Map.lookup name defs],
          frWrap f == FrameWrapAround
        ]
      -- the next frames of the links take the text of their links only (root ADR 0674)
      linkedFrom = Map.fromList [(flNext l, n) | (n, l) <- Map.toList (stFrameLinks style)]
      linkErrors =
        [ diagnostic "G03393" Error sp ("フレーム " <> name <> " は frame-links." <> from <> " の続きなので、@frame で単独に置けません")
        | (_, sp, name, _) <- blocks,
          Just from <- [Map.lookup name linkedFrom]
        ]
      asked = Map.fromListWith (flip (<>)) [(n, [a]) | (n, a) <- masterAsks <> blockAsks]
      -- the frames of a page, a name once
      onPage n as =
        let go _ [] = ([], [])
            go seen (a : rest)
              | faName a `elem` seen = first (diagnostic "G07140" Error (faSpan a) ("一つのページに同じ名前のフレームが二つ置かれます: " <> faName a) :) (go seen rest)
              | otherwise = second (a :) (go (faName a : seen) rest)
            (dups, kept) = go [] as
         in (dups, [(n, a, placeFrame geom (plFlowEnv layout) images lastPage n a) | a <- kept])
      results = [onPage n as | (n, as) <- Map.toList asked]
      linkedPages = plPages layout <> continuationPages (plPages layout) (framesByPage (concatMap snd results))
      -- the markup on the pages the links add (root ADR 0809)
      addedAsks = [(n, a) | not (Map.null markups), length linkedPages > length (plPages layout), (n, a@FrameAsk {faContent = FrameMarkedUp _}) <- asksOn layout {plPages = linkedPages}, n > lastPage]
      placedAll = [(n, a, placeFrame geom (plFlowEnv layout) images lastPage n a) | (n, a) <- addedAsks] <> concatMap snd results
      misfitOf a = \case
        BoxOverflow -> diagnostic "G07139" Error (faSpan a) ("フレームの中身がフレームの形に収まりません: " <> faName a)
        BoxNoRoom -> diagnostic "G07150" Error (faSpan a) ("フレームのドロップキャップの脇の行の長さが 0 以下になります: " <> faName a)
      misfits = nubOrdOn diagMessage [misfitOf a m | (_, a, Left m) <- placedAll, faMaster a] <> [misfitOf a m | (_, a, Left m) <- placedAll, not (faMaster a)]
      over = [(n, a, o) | (n, a, Right (_, Just o)) <- placedAll]
      -- the frames of master pages over on their pages, once for each frame
      masterOver = Map.fromListWith (flip (<>)) [(faName a, [(n, a, o)]) | (n, a, o) <- over, faMaster a]
      warnings =
        [ w {diagFacts = diagFacts w <> [("occurrences", FactInts [toInteger m | (m, _, _) <- occurrences])]}
        | occurrences@((_, a, o) : _) <- Map.elems masterOver,
          let w = overflowWarning origin a o
        ]
          <> [overflowWarning origin a o | (_, a, o) <- over, not (faMaster a)]
      framesByPage placed = Map.fromListWith (flip (<>)) [(m, [pf]) | (_, _, Right (pfs, _)) <- placed, (m, pf) <- pfs]
      byPage = framesByPage placedAll
      -- a next frame of a link on a page that has its name already
      linkDups =
        [ diagnostic "G07140" Error (pfrSpan pf) ("一つのページに同じ名前のフレームが二つ置かれます: " <> pfrName pf)
        | pfs <- Map.elems byPage,
          (i, pf) <- zip [0 :: Int ..] pfs,
          pfrName pf `elem` map pfrName (take i pfs)
        ]
   in ( linkErrors <> aroundErrors <> concatMap fst results <> linkDups <> misfits,
        warnings,
        byPage
      )

{- | What the pages give the slots of the markup of frames (root ADR 0809):
their labels, and their running heads in horizontal and in vertical lines.
-}
data PageValues = PageValues
  { pvLabels :: Map Int PageLabel,
    pvHeads :: Map Int [[Inline]],
    pvVerticalHeads :: Map Int [[Inline]]
  }

pageValues :: PdfInput -> PageGeometry -> PdfLayout -> PageValues
pageValues inp geom layout = PageValues (layoutLabels inp layout) (runningHeadsIn False inp geom layout) (runningHeadsIn True inp geom layout)

{- | The lines of the value of a slot on a page of a master page, each in the
character style of the folio or the running head; the first argument after
the values is whether the frame is vertical. A number its format cannot write
is G07106 or G07110 of the page.
-}
slotValue :: PageValues -> Bool -> PageOutAt Sp -> MasterGeometry -> SrcSpan -> FrameSlot -> [[Inline]]
slotValue values vertical p m sp = \case
  SlotFolio -> [inStyle (mgFolioStyle m) (fromRight [] (folioInlines vertical sp (pvLabels values) m (poNumber p)))]
  SlotRunningHead -> map (inStyle (mgHeadStyle m)) (Map.findWithDefault [] (poNumber p) (if vertical then pvVerticalHeads values else pvHeads values))
  where
    inStyle name is = maybe is (\n -> [CharStyle sp n is]) name

-- | Whether the lines of a frame are vertical: its writing-mode, or that of the book.
frameVertical :: PageGeometry -> FrameDef -> Bool
frameVertical geom f = maybe (pgVertical geom) (== "vertical") (frWritingMode f)

{- | The page a block that takes no room in the flow is put on (root ADR
0438, root ADR 0525): the page of the last line of the nearest block
before it in its file that has lines; without one, that of the first line
of the nearest block after it; without either, the first page of its
file, and the first page of the book without that.
-}
placedPage :: PdfInput -> PdfLayout -> FileId -> SrcSpan -> Maybe Int
placedPage inp layout fid sp =
  let numbers = [poNumber p | (p : _) <- pagesOf (plPages layout)]
      files = pageFiles inp layout
      -- the lines of the pages: each line on the page it is first drawn on, with the block of its unit
      linePages = Map.fromListWith min [(lid, poNumber p) | p <- plPages layout, (_, s) <- poSlots p, lid <- linesOf s]
      inFile = [(lid, n, b) | (lid, n) <- Map.toList linePages, Just (_, b) <- [Map.lookupLE lid (plLineSpans layout)], spanFile b == fid]
      before = [(lid, n) | (lid, n, b) <- inFile, spanStart b < spanStart sp]
      after = [(lid, n) | (lid, n, b) <- inFile, spanStart b > spanStart sp]
   in fmap snd (listToMaybe (sortOn (Down . fst) before))
        <|> fmap snd (listToMaybe (sortOn fst after))
        <|> listToMaybe [n | (n, f) <- zip numbers files, f == fid]
        <|> listToMaybe numbers
  where
    linesOf = \case
      SLine l -> [l]
      SHeading l c -> take c [l ..]
      SCode l c _ -> take c [l ..]
      _ -> []

{- | The paths of the manuscript by page (root ADR 0525): the shape of
each path block in the order of the book, from the row of the table of
the shapes of its file, its line style looked up in [line-styles], and
its resolved fill (root ADR 0576); put on its page as a @frame is
('placedPage').
-}
layoutPaths :: PdfInput -> PdfLayout -> Map Int [(Shape, Maybe GradientDef)]
layoutPaths inp layout =
  Map.fromListWith
    (flip (<>))
    [ (n, [(shape, pdGradient pd)])
    | Document fid docBlocks <- bookDocs (piBook inp),
      Block sp _ _ (PathBlock (PathNumber k)) <- frameBlocksIn docBlocks,
      Just pd <- [Map.lookup fid (piPaths inp) >>= Map.lookup k],
      Just shape <- [pathShape (piStyle inp) pd],
      Just n <- [placedPage inp layout fid sp]
    ]

-- | The text frames and the paths among blocks, at any depth, in order (root ADR 0438, root ADR 0525).
frameBlocksIn :: [Block] -> [Block]
frameBlocksIn = concatMap $ \b -> case blockBody b of
  FrameBlock {} -> [b]
  PathBlock {} -> [b]
  BulletList items -> frameBlocksIn (concatMap itemBlocks items)
  OrderedList items -> frameBlocksIn (concatMap itemBlocks items)
  DefList gs -> frameBlocksIn (concat (concatMap dgDefs gs))
  TocBlock _ held -> frameBlocksIn (toList held)
  _ -> []

{- | The frames the text of a frame goes through (root ADR 0674): the
frame, then the next of its link of [frame-links], and so on, each with
its page offset from the page of the frame. The thread of a master page
stops before a link to the next page, as such a link starts from a
manuscript; a name already passed (G03391) or a page offset other than 0
and 1 (G03394) stops it too.
-}
frameThread :: Style -> Bool -> Text -> [(Text, Int)]
frameThread st master = go [] 0
  where
    go seen off name =
      (name, off) : case Map.lookup name (stFrameLinks st) of
        Just l
          | flNext l `notElem` (name : seen),
            flPageOffset l `elem` [0, 1],
            not master || flPageOffset l == 0 ->
              go (name : seen) (off + fromInteger (flPageOffset l)) (flNext l)
        _ -> []

{- | The text left past the last frame of a thread (root ADR 0674): the
name, the page and the bounding rectangle of each frame passed, and the
paragraphs left.
-}
data Overflow = Overflow ![(Text, Int, Rect)] ![BoxParagraph]

{- | G07139 for the text left past the last frame of the thread of a frame
(root ADR 0674), a warning that prod makes an error
('profileDependentCodes'), with its facts: the frame (origin), the frames
passed (frames), their pages (pages) and bounding rectangles (rects, each
left, bottom, right and top in sp from the bottom left of the trimmed
page), the extended grapheme clusters left (remaining), and the byte
ranges of the first and the last character left (first, last) when they
have places in the file of the frame; text of a master page has none.
-}
overflowWarning :: Sp -> FrameAsk -> Overflow -> Diagnostic
overflowWarning origin a (Overflow visited left) =
  (diagnostic "G07139" Warning (faSpan a) ("フレームの中身がフレームの形に収まりません: " <> faName a))
    { diagFacts =
        [ ("origin", FactText (faName a)),
          ("frames", FactTexts [name | (name, _, _) <- visited]),
          ("pages", FactInts [toInteger m | (_, m, _) <- visited]),
          ("rects", FactInts (concat [map (toInteger . unSp) [x + origin, y + origin, x + origin + w, y + origin + h] | (_, _, Rect x y w h) <- visited])),
          ("remaining", FactInt (toInteger (length (graphemeClusters (T.concat (map bcText boxes))))))
        ]
          <> [("first", range sp) | sp <- take 1 placed]
          <> [("last", range sp) | sp <- take 1 (reverse placed)]
    }
  where
    boxes = [c | BoxParagraph its _ _ _ _ <- left, Box _ c <- its]
    -- the characters left with a place in the file of the frame (root ADR 0663)
    placed = [sp | not (faMaster a), c <- boxes, Just sp <- sourceCharacters (snd (bcSource c)) (bcText c), spanFile sp == spanFile (faSpan a)]
    range sp = FactInts [toInteger (spanStart sp), toInteger (spanEnd sp)]

{- | The pages added after the last for the text of linked frames (root ADR
0674): for each number up to the last page a frame is on, a page with the
columns of the last page and nothing in them.
-}
continuationPages :: [PageOutAt Sp] -> Map Int [PlacedFrame] -> [PageOutAt Sp]
continuationPages pages frames =
  let lastPage = maximum (0 : map poNumber pages)
      columns = [p | p <- pages, poNumber p == lastPage]
   in [ p {poNumber = k, poBlank = False, poSlots = [], poFootnotes = [], poLabels = [], poMarks = [], poTables = [], poRules = [], poUnmet = [], poSections = [], poBoxes = []}
      | k <- [lastPage + 1 .. maybe lastPage fst (Map.lookupMax frames)],
        p <- columns
      ]

{- | A text frame on page n (root ADR 0438) and the frames of its thread
('frameThread', root ADR 0674) on their pages, with the text left past
the last, or why its content is not set (G07150). Its shape is the rectangle or the path of its
[frames.<name>], the origin at the top of the trimmed page and y going
down; x-from inside and outside mirror it on the pages whose spine is on
the right and on the left. Its paragraphs are set in its paragraph style
(body without one) and writing mode, measured as in a book of that
writing mode (root ADR 0490), from the edge its lines start from,
a line pitch of the paragraph style apart ('flowInBoxAsFar'). A frame without
a shape (an error of style.toml) holds nothing.

A paragraph of a paragraph style of drop-lines = n (and no
fit-characters) that starts with text takes a drop cap as in the body
(root ADR 0510): its initial at indent from the innermost start of its
first n lines (root ADR 0512), each of those lines starting after the
initial and drop-gap, its later lines shorter by indent, and empty lines
up to n.
-}
placeFrame :: PageGeometry -> FlowEnv -> Map (Text, Int) (P.FigureContent, (Rational, Rational)) -> Int -> Int -> FrameAsk -> Either BoxOverflow ([(Int, PlacedFrame)], Maybe Overflow)
placeFrame geom fe images lastPage n a = case Map.lookup (faName a) (stFrames (faStyle a)) >>= \f -> (f,) <$> frameShape f of
  Nothing -> Right ([(n, empty)], Nothing)
  -- an image fitted to the bounds of the frame, clipped to its outline (root ADR 0527)
  Just (f, shape) | FrameImageOf key <- faContent a -> case Map.lookup key images of
    Nothing -> Right ([(n, empty)], Nothing)
    Just (content, size) ->
      let st = faStyle a
          bounds = frameBounds geom st f shape n
       in Right ([(n, empty {pfrImage = Just (FrameImage key content (fitImageRect (frFit f) (frFitAnchor f) bounds size) (frameOutline geom st n f shape))})], Nothing)
  Just (f, _) ->
    let st = faStyle a
        para = frParagraphStyle f
        (role, size) = paraFace st geom (fromMaybe "body" para)
        vertical = frameVertical geom f
        pitch = fromMaybe (pgLinePitch geom) (paraStyle st para >>= resolvedParagraphPitch st)
        -- the composition of a book of the frame's writing mode: its advances, word advances and pair kerning shaped in it too (root ADR 0490)
        env = ownStyles (withDocStyle st (lookEnv (feSet fe) {seBook = (seBook (feSet fe)) {biGeom = (feGeom fe) {pgVertical = vertical}}} (styleLook st para role size))) {ceAkiSet = akiSetOf st para, ceKinsokuSet = kinsokuSetOf st para, ceSizeSource = paraSizeSource st para}
        -- a style in a heading is of the file of the heading, as in the running head beside the type area (root ADR 0809)
        ownStyles e
          | markedUp = e {ceRestyle = \lk i -> restyle (styleAt i) lk i, ceSizeSourceOf = \src i -> restyleSource (styleAt i) src i}
          | otherwise = e
        styleAt = docStyle (feInput fe) . spanFile . inlineSpan
        markedUp = case faContent a of
          FrameMarkedUp _ -> True
          _ -> False
        {- a box of a markup is of style.toml, not of the heading it is a copy
        of, and is in no leaf of the structure tree -}
        ofStyle = \case
          Box w c | markedUp -> Box w c {bcSource = (fst (bcSource c), faSpan a), bcAt = -1, bcLeaf = noLeaf}
          item -> item
        params = adjustedParams st para (seParams (feSet fe))
        -- the drop cap of the paragraph style, and its indent (root ADR 0510)
        dropLines = paraStyle st para >>= \d -> if isJust (psFitCharacters d) then Nothing else psDropLines d
        Indent {inStart = indent, inAlign = align} = snd (paraLook st geom (Just (fromMaybe "body" para)))
        -- a paragraph of a drop cap left-justified, any other by the align of the paragraph style (root ADR 0624)
        paragraph is = case dropLines >>= \lines' -> (lines',) <$> initialItems (feFonts fe) vertical pitch env st para (faSpan a) lines' is of
          Just (lines', (cut, items, _)) -> BoxParagraph (map ofStyle items) (\k -> indent + (if k < lines' then cut else 0)) lines' lines' (breakAlignedIn env (paraLayoutAlign ParaLeftJustified))
          Nothing -> BoxParagraph (map ofStyle (fst (composeInlines env is))) (const 0) 0 0 (breakAlignedIn env (paraLayoutAlign align))
        paragraphs = map paragraph (textOf (faContent a))
        -- the frames of the thread, each a box of the writing mode of this frame on its page (root ADR 0674)
        thread = [(n + off, name, def, sh) | (name, off) <- frameThread st (faMaster a) (faName a), Just def <- [Map.lookup name (stFrames st)], Just sh <- [frameShape def]]
        boxOn m def sh = textBox (if vertical then Vertical else Horizontal) (frameOutline geom st m def sh)
        go [] ps = Right ([], ps)
        go ((m, name, def, sh) : rest) ps = do
          let b = boxOn m def sh
          (pieces, left) <- flowInBoxAsFar params b size pitch ps
          (later, final) <- go rest left
          pure ((m, name, def, sh, b, pieces) : later, final)
        shiftsOf m = maybe (map (const 0)) (frameLineShifts (pgBindingRight geom) m vertical)
        linesOf m b pieces =
          [ (slotRect slot, SetLine l size (offset + bpInset p k + shift) [] [] Nothing 0)
          | (p, ls) <- pieces,
            let pa = if bpLeast p > 0 then Nothing else Just align,
            (k, (slot, l), offset, shift) <- zip4 [0 ..] ls (alignedOffsets b (bpAligned p) (map fst ls)) (shiftsOf m pa (map snd ls))
          ]
        hasText (BoxParagraph its _ _ _ _) = any (\case Box {} -> True; _ -> False) its
     in do
          (placed, left) <- go thread paragraphs
          let frames =
                [ (m, empty {pfrName = name, pfrVertical = vertical, pfrLines = linesOf m b pieces})
                | (m, name, _, _, b, pieces) <- placed,
                  -- an empty next frame adds no page
                  m <= lastPage || not (all (null . snd) pieces)
                ]
              visited = [(name, m, frameBounds geom st def sh m) | (m, name, def, sh, _, _) <- placed]
          pure (frames, if any hasText left then Just (Overflow visited left) else Nothing)
  where
    empty = PlacedFrame (faName a) (faSpan a) (pgVertical geom) (faMaster a) [] Nothing

{- | The cuts of the lines of the body under the frames of wrap = "around"
(root ADR 0438), by the unit and the line of the unit: how much of the
start and of the end of the line the frame takes; and the errors. On
each page, each frame of wrap around of its master page shortens, in
each column its bounding rectangle (widened by its wrap-gap, root ADR
0625) overlaps, the lines whose em box crosses the rectangle across the
lines, by the overlap of the rectangle and the column along the lines (the part over the margin does not
count): the lines of paragraphs, of headings and beside a wrapped
figure, but not those of tables, which go past the frames (root ADR
0456). The overlap holds the start or the end edge of the column, or it
is G07136 at the frame; a line left shorter than 8 characters of the
size of the grid is G07138 at its block, beside a wrapped figure at its
paragraph once the exclusion of the figure is taken on its side too
(root ADR 0456).
-}
aroundCuts :: PdfInput -> PageGeometry -> Built -> [PageOutAt Sp] -> (Map UnitId (Map Int (Sp, Sp)), [Diagnostic])
aroundCuts inp geom built pages =
  let framesOf = aroundFramesByPage inp geom built pages
      tableSpan name = fromMaybe (mkSpan (piStyleFile inp) 0 0) (manifestValueSpan (piStyleFile inp) (piStyleText inp) ["frames", name])
      vertical = pgVertical geom
      free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle inp) >>= pageGrid)
      firstOf = Map.fromList [(lid, i) | (i, lid) <- Map.toList (bUnitFirsts built)]
      -- the lines of tables go past the frames (root ADR 0456)
      tableLines = Set.fromList (concat [map lbId (h <> concat rs <> c) | FTable {ftHeader = h, ftRows = rs, ftCaption = c} <- bFlow built])
      beside = besideLines built
      -- the em box of a line across the column, from its start edge, by its baseline
      emBox base size = if vertical then (base - Sp (unSp size `div` 2), base + Sp (unSp size `div` 2)) else (base - L.zwToSp size baselineRatio, base + size - L.zwToSp size baselineRatio)
      toBaseline size = if vertical then Sp (unSp size `div` 2) else L.zwToSp size baselineRatio
      across lid pos sl =
        let size = slSize sl
            pitch = Map.findWithDefault (pgLinePitch geom) lid (bLinePitches built)
            base
              | free = pos + faceOffset pitch size + toBaseline size
              | otherwise = pos + sum (take 1 (pgLineGrid geom))
         in emBox base size
      -- the lines of a heading block, each at its place in the block (golem-driver ADR 0003)
      headingAcross lid j pos sl =
        let size = slSize sl
            hb = Map.lookup lid (bHeadings built)
            top = pos + (if free then faceOffset (pgLinePitch geom) (pgFontSize geom) else 0) + maybe 0 hbOffset hb + fromIntegral j * maybe 0 hbPitch hb
         in emBox (top + toBaseline size) size
      slotLines pos = \case
        SLine lid | Set.notMember lid tableLines -> [(lid, across lid pos sl) | Just sl <- [Map.lookup lid (bLines built)]]
        SHeading lid count -> [(lid + j, headingAcross lid j pos sl) | j <- [0 .. count - 1], Just sl <- [Map.lookup (lid + j) (bLines built)]]
        _ -> []
      results =
        [ case cutOf col bounds of
            Nothing -> Left (diagnostic "G07136" Error (tableSpan name) ("回り込むフレームが段の始まりの辺にも終わりの辺にも接していません: " <> name))
            Just cut -> Right [((ui, lid - firstId), lid, cut, col) | (lid, (c0, c1)) <- lineSpans, c0 < bx1 && c1 > bx0, Just (firstId, ui) <- [Map.lookupLE lid firstOf]]
        | p <- pages,
          let n = poNumber p,
          (name, boundsOn) <- Map.findWithDefault [] n framesOf,
          let bounds = boundsOn n,
          col <- take 1 (drop (poColumn p) (columnSetRects geom n (poColumnSet p))),
          rectsOverlap col bounds,
          let (bx0, bx1) = acrossColumn geom col bounds
              lineSpans = concat [slotLines pos s | (pos, s) <- poSlots p]
        ]
      cuts = Map.fromListWith (Map.unionWith (\(a, b) (c, d) -> (max a c, max b d))) [(ui, Map.singleton k cut) | Right xs <- results, ((ui, k), _, cut, _) <- xs]
      measureOf col = if vertical then rectH col else rectW col
      -- what the line loses: beside a wrapped figure, the exclusion on its side too
      takes lid (s, e) = case Map.lookup lid beside of
        Just (_, Just (WrapStart, w)) -> (max s w, e)
        Just (_, Just (WrapEnd, w)) -> (s, max e w)
        _ -> (s, e)
      siteOf ui lid = case Map.lookup lid beside of
        Just (sp, _) -> Just sp
        Nothing -> Map.lookup ui (bUnitFirsts built) >>= (`Map.lookup` bLineSpans built)
      short =
        nubOrdOn
          diagSpan
          [ diagnostic "G07138" Error sp "回り込むフレームで短くした本文の行が、本文の文字の大きさの 8 字に満たなくなります"
          | Right xs <- results,
            ((ui, _), lid, cut, col) <- xs,
            let (s, e) = takes lid cut,
            measureOf col - s - e < 8 * pgFontSize geom,
            Just sp <- [siteOf ui lid]
          ]
   in (cuts, nubOrdOn diagSpan (lefts results) <> short)
  where
    -- along the lines, from the start of the column: what the frame takes at the start or at the end
    cutOf (Rect cx cy cw ch) (Rect bx by bw bh) =
      let (measure, a0, a1)
            | pgVertical geom = (ch, cy + ch - min (by + bh) (cy + ch), cy + ch - max by cy)
            | otherwise = (cw, max bx cx - cx, min (bx + bw) (cx + cw) - cx)
       in if a0 <= 0
            then Just (a1, 0)
            else if a1 >= measure then Just (0, measure - a0) else Nothing

-- | Whether a bounding rectangle and a column overlap in an area.
rectsOverlap :: Rect -> Rect -> Bool
rectsOverlap (Rect cx cy cw ch) (Rect bx by bw bh) = bx < cx + cw && bx + bw > cx && by < cy + ch && by + bh > cy

{- | A bounding rectangle across the lines, from the start edge of the
column: from its top in horizontal writing, from its right in vertical
writing.
-}
acrossColumn :: PageGeometry -> Rect -> Rect -> (Sp, Sp)
acrossColumn geom (Rect cx cy cw ch) (Rect bx by bw bh)
  | pgVertical geom = (cx + cw - (bx + bw), cx + cw - bx)
  | otherwise = (cy + ch - (by + bh), cy + ch - by)

{- | The lines set beside a wrapped figure (root ADR 0456): by their ids,
the block of their paragraph and, for the lines beside the exclusion,
its side and its width.
-}
besideLines :: Built -> Map Int (SrcSpan, Maybe (Wrap, Sp))
besideLines built =
  let cu = bComposed built
      units = cuUnits cu
      free = maybe False ((== AlignFree) . gridAlignment) (stPage (piStyle (feInput (bFlowEnv built))) >>= pageGrid)
      narrow = Map.fromList [(lbId l, fid) | FWrapped {fwId = fid, fwBeside = ls} <- bFlow built, l <- ls]
      -- what line k of a paragraph loses to the exclusion of the figure (root ADR 0464)
      exclusionOf u off distance k fid = Map.lookup fid (bFigures built) >>= fmap (\ex -> (exSide ex, besideTake (feSet (bFlowEnv built)) ex u off distance k)) . pfExclusion
      -- the lines of the paragraphs beside each figure, from the line after it (in free placement, by their own units)
      paragraphs =
        [ (u, firstLine, length (cLines c), off, distance)
        | (i, _) <- Map.toList (cuFigures cu),
          Just figureFirst <- [Map.lookup i (bUnitFirsts built)],
          (j, c, off, distance, _) <- besideRows (feSet (bFlowEnv built)) cu i,
          let firstLine = if free then Map.findWithDefault (figureFirst + 1 + off) j (bUnitFirsts built) else figureFirst + 1 + off,
          Just u <- [Map.lookup j units]
        ]
   in Map.fromList [(lid, (uSpan u, Map.lookup lid narrow >>= exclusionOf u off distance k)) | (u, firstLine, count, off, distance) <- paragraphs, (k, lid) <- zip [0 ..] (take count [firstLine ..])]

{- | The frames of wrap around of the master page of each page (root ADR
0438), and those of the master page of the other page of its spread moved
onto it (root ADR 0492): by page number, each by its name and its bounding
rectangle on a page.
-}
aroundFramesByPage :: PdfInput -> PageGeometry -> Built -> [PageOutAt Sp] -> Map Int [(Text, Int -> Rect)]
aroundFramesByPage inp geom built pages =
  let masters = pageMastersOf inp geom built pages
   in Map.mapWithKey (\n m -> maybe [] (aroundFramesOf inp geom) m <> [(name, const r) | (name, r) <- partnerAroundFrames inp geom masters n]) masters

{- | The frames of wrap around of the master page of the other page of the
spread of page n (root ADR 0492), each by its name and its bounding
rectangle moved onto page n by the width of the page: from the master
pages of the pages of the book by number, which give the number of its
pages too.
-}
partnerAroundFrames :: PdfInput -> PageGeometry -> Map Int (Maybe Text) -> Int -> [(Text, Rect)]
partnerAroundFrames inp geom masters n =
  [ (name, r {rectX = rectX r + dx})
  | Just (total, _) <- [Map.lookupMax masters],
    Just m <- [spreadPartner (pgLayout geom) total n],
    Just side <- [gutterSideFor (pgLayout geom) m],
    let pw = fst (pgPageSize geom)
        dx = if side == SideRight then negate pw else pw,
    Just (Just pm) <- [Map.lookup m masters],
    (name, boundsOn) <- aroundFramesOf inp geom pm,
    let r = boundsOn m
  ]

{- | The frames of wrap around of a master page, each by its name and its
bounding rectangle on a page (root ADR 0438), widened on its four sides by
its wrap-gap, a zw the size of the grid (root ADR 0625): every judgement
of the wrapping is made with the widened rectangle.
-}
aroundFramesOf :: PdfInput -> PageGeometry -> Text -> [(Text, Int -> Rect)]
aroundFramesOf inp geom m =
  let style = piStyle inp
      widen f (Rect x y w h) = let g = dimToSp (pgFontSize geom) (frWrapGap f) in Rect (x - g) (y - g) (w + 2 * g) (h + 2 * g)
   in [ (name, widen f . frameBounds geom style f shape)
      | Just md <- [Map.lookup m (stMasters style)],
        -- with the frames their text goes on in on the page (root ADR 0674)
        name <- [linked | framed <- mdFrames md, (linked, _) <- frameThread style True framed],
        -- a master frame takes the body, and does not shorten its lines (root ADR 0530)
        Just name /= mdBodyFrame md,
        name `notElem` Map.elems (projectBodyFrames (piProject inp)),
        Just f <- [Map.lookup name (stFrames style)],
        frWrap f == FrameWrapAround,
        Just shape <- [frameShape f]
      ]

-- | The name of the master page of each page by its number, from the files of its first lines.
pageMastersOf :: PdfInput -> PageGeometry -> Built -> [PageOutAt Sp] -> Map Int (Maybe Text)
pageMastersOf inp geom built pages =
  let firstPages = [p | (p : _) <- pagesOf pages]
   in Map.fromList (zip (map poNumber firstPages) (map (fmap fst) (masterNamesOf inp geom (pageMasterSitesOf inp (bLineFiles built) (bLineSpans built) pages))))

{- | The master pages of the pages a round of S2 assumes (root ADR 0456):
none when no master page has a frame of wrap around, so that the rounds
of a book without them are those before.
-}
assumedMasters :: PdfInput -> PageGeometry -> Built -> [PageOutAt Sp] -> Map Int (Maybe Text)
assumedMasters inp geom built pages
  | hasAroundFrames inp geom = pageMastersOf inp geom built pages
  | otherwise = Map.empty

-- | Whether a master page of the style has a frame of wrap around (root ADR 0456).
hasAroundFrames :: PdfInput -> PageGeometry -> Bool
hasAroundFrames inp geom = not (all (null . aroundFramesOf inp geom) (Map.keys (stMasters (piStyle inp))))

{- | The areas of the frames of wrap around that a block that cannot be
shortened is not placed over (root ADR 0456), in sp from the start edge of
the column: on page n, in column c of the set, those of the master page
the page had in the round before, or of the master page of the file of
the block when the round before has none; for each frame whose bounding
rectangle overlaps the column and the block along the lines, its
rectangle across the lines. Along the lines, a table and a code block
take the measure of the column; a figure takes its image, and the
measure of the column with a caption, but for a wrapped figure, whose
caption is as wide as its image.
-}
avoidAcross :: PdfInput -> PageGeometry -> Built -> AvoidAt Sp
avoidAcross inp geom built n c set ident
  | not (hasAroundFrames inp geom) = []
  | otherwise =
      let file = maybe (FileId 0) snd (Map.lookupLE ident (bLineFiles built))
          master = case Map.lookup n (asMasters (feAssumed (bFlowEnv built))) of
            Just m -> m
            Nothing -> fst <$> join (listToMaybe (masterNamesOf inp geom [(file, Nothing)]))
          alongOf col = case Map.lookup ident (bFigures built) of
            Just pf
              | isJust (pfWrap pf) || null (pfCaption pf) -> imageRectAt geom (paperOf geom) col 0 pf
            _ -> col
          along (Rect cx cy cw ch) (Rect bx by bw bh)
            | pgVertical geom = by < cy + ch && by + bh > cy
            | otherwise = bx < cx + cw && bx + bw > cx
          -- those of the other page of the spread too, from the round before (root ADR 0492)
          frames = [boundsOn n | Just m <- [master], (_, boundsOn) <- aroundFramesOf inp geom m] <> map snd (partnerAroundFrames inp geom (asMasters (feAssumed (bFlowEnv built))) n)
       in [ acrossColumn geom col bounds
          | bounds <- frames,
            col <- take 1 (drop c (columnSetRects geom n set)),
            rectsOverlap col bounds,
            along (alongOf col) bounds
          ]

{- | 'avoidAcross' in grid lines (root ADR 0456): for each area, the grid
lines whose em box of the size of the grid crosses it.
-}
avoidLines :: PdfInput -> PageGeometry -> Built -> AvoidAt Int
avoidLines inp geom built n c set ident =
  let Sp pitch = pgLinePitch geom
      face = pgFontSize geom
      Sp top0 = sum (take 1 (pgLineGrid geom)) - (if pgVertical geom then Sp (unSp face `div` 2) else L.zwToSp face baselineRatio)
   in [ (lo, hi)
      | (Sp x0, Sp x1) <- avoidAcross inp geom built n c (fmap (\k -> fromIntegral k * Sp pitch) set) ident,
        let lo = max 0 (fromInteger ((x0 - top0 - unSp face) `div` pitch) + 1)
            hi = fromInteger (negate ((top0 - x1) `div` pitch)),
        lo < hi
      ]

{- | The outline of a text frame on page n (root ADR 0438): the rectangle
or the path of its [frames.<name>], the origin at the top of the trimmed
page and y going down, its lengths in the size of its paragraph style;
x-from inside and outside mirror it on the pages whose spine is on the
right and on the left.
-}
frameOutline :: PageGeometry -> Style -> Int -> FrameDef -> FrameShape -> Path
frameOutline geom st n f =
  frameOutlineMirrored geom st f origin $ case (xFrom, gutterSideFor (pgLayout geom) n) of
    (FromInside, Just SideRight) -> True
    (FromOutside, Just SideLeft) -> True
    _ -> False
  where
    (origin, xFrom) = frameOrigin st f

-- | The local origin and its horizontal reference, before the page mirrors it (root ADR 0571).
frameOrigin :: Style -> FrameDef -> ((Sp, Sp), FrameXFrom)
frameOrigin st f = fromMaybe ((0, 0), frXFrom f) $ do
  FramePositionAnchor path point <- frPositionAnchor f
  def <- Map.lookup path (stPaths st)
  origin <- Map.lookup point (pdAnchors def)
  pure (origin, pdXFrom def)

-- | 'frameOutline', mirrored or not.
frameOutlineMirrored :: PageGeometry -> Style -> FrameDef -> (Sp, Sp) -> Bool -> FrameShape -> Path
frameOutlineMirrored geom st f (originX, originY) mirrored shape =
  let size = snd (paraFace st geom (fromMaybe "body" (frParagraphStyle f)))
      (pw, ph) = pgPageSize geom
      resolve = dimToSp size
   in case shape of
        FrameRect x y w h ->
          let (x', y', w', h') = (originX + resolve x, maybe (originY + resolve y) (frameBaselineTop size) (frYBaseline f), resolve w, resolve h)
           in rectPath (Rect (if mirrored then pw - x' - w' else x') (ph - y' - h') w' h')
        FramePath p -> mapPathPoints (\(px, py) -> (if mirrored then pw - px else px, ph - py)) p

{- | The shape of a text frame (root ADR 0525): its outline as written, y
going down from the top of the trimmed page (a rectangle the closed path
of 'rectPath'), its x-from, the line style of its border, holding text;
none without a shape (an error of style.toml).
-}
frameShapeOf :: PageGeometry -> Style -> FrameDef -> Maybe Shape
frameShapeOf geom st f = do
  shape <- frameShape f
  let ph = snd (pgPageSize geom)
      (origin, xFrom) = frameOrigin st f
  pure (Shape (mapPathPoints (second (ph -)) (frameOutlineMirrored geom st f origin False shape)) xFrom (frLineStyle f >>= (`Map.lookup` stLineStyles st)) TextContent)

{- | The rectangle of a master frame on page n (root ADR 0530), as a frame
is placed there; none for a frame that is not a rectangle (G03320).
-}
masterFrameRect :: PdfInput -> PageGeometry -> Int -> Text -> Maybe Rect
masterFrameRect inp geom n name = do
  f <- Map.lookup name (stFrames (piStyle inp))
  shape <- frameShape f
  case shape of
    FrameRect {} -> Just (frameBounds geom (piStyle inp) f shape n)
    FramePath _ -> Nothing

{- | The geometry of page n with its body in a master frame (root ADR
0530): the frame is the type area, and its columns are those of the type
area moved into it, as long across the lines as the frame. The frame is
as long along the lines as the type area (G03321).
-}
bodyAreaGeometry :: PageGeometry -> Int -> Rect -> PageGeometry
bodyAreaGeometry geom n area@(Rect fx fy fw fh) =
  let Rect tx ty _ _ = if odd n then pgTypeArea geom else pgTypeAreaEven geom
      columns = if odd n then pgColumns geom else pgColumnsEven geom
      moved
        | pgVertical geom = [Rect fx (y - ty + fy) fw h | Rect _ y _ h <- columns]
        | otherwise = [Rect (x - tx + fx) fy w fh | Rect x _ w _ <- columns]
   in geom {pgTypeArea = area, pgTypeAreaEven = area, pgColumns = moved, pgColumnsEven = moved}

{- | The bounding rectangle of a frame on each page: of its outline made a
polygon, rounded out to sp.
-}
frameBounds :: PageGeometry -> Style -> FrameDef -> FrameShape -> Int -> Rect
frameBounds geom st f shape n =
  let pts = concat (flattenPath (frameOutline geom st n f shape))
      xs = map fst pts
      ys = map snd pts
   in case pts of
        [] -> Rect 0 0 0 0
        _ ->
          let x0 = floor (minimum xs)
              y0 = floor (minimum ys)
           in Rect (Sp x0) (Sp y0) (Sp (ceiling (maximum xs) - x0)) (Sp (ceiling (maximum ys) - y0))

-- | A path with each of its points moved.
mapPathPoints :: ((Sp, Sp) -> (Sp, Sp)) -> Path -> Path
mapPathPoints f (Path subs) = Path [SubPath (f s) (map seg segs) c | SubPath s segs c <- subs]
  where
    seg = \case
      LineTo p -> LineTo (f p)
      CurveTo p q r -> CurveTo (f p) (f q) (f r)

{- | The paragraphs beside the wrapped figure of the unit i, in order: each
by its index, its composition, the line of the exclusion it starts at, its
distance from the top of the exclusion (in free placement, the gaps
between them counted) and the gap before it.
-}
besideRows :: SetEnv -> ComposedUnits -> UnitId -> [(UnitId, Composed, Int, Sp, Sp)]
besideRows se cu i = snd (mapAccumL step (i, 0) paras)
  where
    besides = cuBesides cu
    unitAt = cuUnits cu
    pagePitch = pgLinePitch (biGeom (seBook se))
    unitPitch j = fromMaybe pagePitch (unitParaStyle (unitAt Map.! j) >>= resolvedParagraphPitch (uStyle (unitAt Map.! j)))
    paras = [(j, c, off) | j <- besideParagraphs unitAt besides i, let (c, off) = besides Map.! j]
    gapBetween prior j = sum [gap | Unit {uKind = UGap gap} <- unitsBetween unitAt prior j]
    step (prior, distance) (j, c, off) =
      let gap = gapBetween prior j
          start = distance + gap
       in ((j, start + fromIntegral (length (cLines c)) * unitPitch j), (j, c, off, start, gap))

{- | What line k of the paragraph of the unit u beside a wrapped figure
loses to its exclusion (root ADR 0464): the band of the line is its em
box, from the start of grid line @offset + k@ of the exclusion on the
grid, and in free placement from @distance@ and k of its pitches, the face
in the middle of its row.
-}
besideTake :: SetEnv -> Exclusion -> Unit -> Int -> Sp -> Int -> Sp
besideTake se ex u offset distance k = lineTake ex start size
  where
    geom = biGeom (seBook se)
    free = maybe False ((== AlignFree) . gridAlignment) (stPage (biStyle (seBook se)) >>= pageGrid)
    size = lkSize (uLook u)
    pitch = fromMaybe (pgLinePitch geom) (unitParaStyle u >>= resolvedParagraphPitch (uStyle u))
    start
      | free = distance + fromIntegral k * pitch + faceOffset pitch size
      | otherwise = fromIntegral (offset + k) * pgLinePitch geom

-- | Paragraphs in one figure's side job; physical paragraph gaps may lie between them.
besideParagraphs :: Map UnitId Unit -> Map UnitId (Composed, Int) -> UnitId -> [UnitId]
besideParagraphs units beside = after
  where
    after = maybe [] go . unitAfter units
    go j
      | Map.member j beside = j : after j
      | Just u <- Map.lookup j units, isJust (besideControlFlow u) = after j
      | otherwise = []

{- | Controls with no shaped content preserve an active exclusion. Hard
layout blocks such as rules, boxes, tables and column changes end it.
-}
besideControlFlow :: Unit -> Maybe [FlowAt Sp]
besideControlFlow u = case uKind u of
  UGap n -> Just [FSpace n]
  UBreak kind -> Just [FBreak kind]
  UPageControl (ColumnSwitch _) -> Nothing
  UPageControl control ->
    Just
      [ case control of
          NoBreak -> FNoBreak (uSpan u)
          NoBreakLines n -> FNoBreakLines (uSpan u) (fromInteger (min (toInteger n) (toInteger (maxBound :: Int))))
          NeedLines n -> FNeedLines (uSpan u) n
          AdjustLines n -> FAdjustLines (uSpan u) n
      ]
  UBlank n -> Just [FBlank (uSpan u) (fromIntegral n)]
  UKeepNext n -> Just [FKeepNext (uSpan u) n]
  UHeldNeedLines {} -> Just []
  UMaster k -> Just [FMaster k]
  _ -> Nothing

-- | The trimmed page.
paperOf :: PageGeometry -> Rect
paperOf geom = let (pw, ph) = pgPageSize geom in Rect 0 0 pw ph

imageRectAt :: PageGeometry -> Rect -> Rect -> Sp -> PlacedFigure -> Rect
imageRectAt geom paper ta d pf =
  let along = pfAlong pf
      across = pfAcross pf
      atEnd = case pfWrap pf of
        Just WrapEnd -> True
        Just WrapStart -> False
        -- an image with its caption beside it is at the start (root ADR 0509)
        Nothing -> along < pfFullAlong pf && pfCaptionAt pf /= FigCaptionSide && nearerEnd (pgVertical geom) paper ta
      -- the image after a caption above it (root ADR 0509)
      d' = d + pfImageOffset pf
      measure = if pgVertical geom then rectH ta else rectW ta
      offset = case pfImageAlign pf of
        Just FigCaptionStart -> 0
        Just FigCaptionCenter -> Sp (unSp (max 0 (measure - along)) `div` 2)
        Just FigCaptionEnd -> max 0 (measure - along)
        Nothing -> if atEnd then max 0 (measure - along) else 0
   in if pgVertical geom
        then
          let right = rectX ta + rectW ta - d'
           in Rect (right - across) (rectY ta + rectH ta - along - offset) across along
        else
          let top = rectY ta + rectH ta - d'
           in Rect (rectX ta + offset) (top - across) along across

{- | Whether the end of the lines of an area is nearer the edge of the
paper than their start (golem-driver ADR 0034): the bottom against the
top in vertical text, the right against the left in horizontal text.
-}
nearerEnd :: Bool -> Rect -> Rect -> Bool
nearerEnd vertical paper ta
  | vertical = rectY ta - rectY paper < (rectY paper + rectH paper) - (rectY ta + rectH ta)
  | otherwise = (rectX paper + rectW paper) - (rectX ta + rectW ta) < rectX ta - rectX paper

-- | The paragraphs a frame holds; none for an image (root ADR 0527).
textOf :: FrameContent -> [[Inline]]
textOf = \case
  FrameText ps -> ps
  FrameMarkedUp ps -> ps
  FrameImageOf _ -> []
