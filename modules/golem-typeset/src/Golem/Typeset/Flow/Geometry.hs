-- | The checks of the type area and of the page geometry (root ADR 0497).
module Golem.Typeset.Flow.Geometry
  ( styleLayoutDiagnostics,
    fitImageRect,
    naturalSize,
    sidenoteIndentDiagnostics,
    captionIndentWarnings,
    pageColumnSet,
    indexColumnSet,
    indexColumnSetAny,
    namedColumnSet,
    columnSetRects,
    checkedGeometry,
    kentenGlyphDiagnostics,
    layoutLines,
    kernAdvanceDiagnostics,
    dashInkNotices,
    punctuationInkNotices,
  )
where

import Data.ByteString qualified as BS
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.Paginate
import Golem.LayoutSpec (PageGeometry (..), Rect (..), pageGeometry, typeAreaFor)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Pdf qualified as P
import Golem.Project.Style.Local (LocalStyles (..), withLocalStyles)
import Golem.Project.Style.Types (ColumnLayout (..), ColumnSetStyle (..), Dim (..), FitAnchor, FrameFit (..), Grid (..), IndexStyle (..), Page (..), ParaStyleDef (..), Style (..), columnLayout, dimToSp, fitAnchorFractions, hasBox, paraStyle)
import Golem.Syntax
import Golem.Typeset.Flow.Built
import Golem.Typeset.Flow.Input
import Golem.Typeset.Flow.Types
import Golem.Typeset.Fonts

{- | What style.toml alone decides before the layout (golem-driver ADR
0016): the page geometry (G07001, G07155 to G07159) and the indent of each paragraph style
(G07025), at the top of @fid@. The driver reports them for golem check too.
-}
styleLayoutDiagnostics :: FileId -> Bool -> Style -> [LocalStyles] -> [Diagnostic]
styleLayoutDiagnostics fid marks style locals = either id (\geom -> indentDiagnostics fid style locals geom <> indexDiagnostics fid style geom <> columnSetDiagnostics fid style geom <> codeMeasureDiagnostics fid style locals geom) (pageGeometry fid marks style)

{- | Whether indents leave no character of the size @z@ on a line of a
part of the inner width @w@ (docs/adr/0389): @w@ holds one, and the
narrowest line, @w@ less the indent, a positive first-line indent and the
end indent, does not. A negative first-line indent only widens the first
line.
-}
leavesNoCharacter :: Sp -> Indent -> Sp -> Bool
leavesNoCharacter w Indent {inStart = s, inFirst = f, inEnd = e} z = w >= z && w - s - max 0 f - e < z

{- | G07128 (docs/adr/0389): the indents of the paragraph style sidenote
leave no character on a line of the sidenote column, in style.toml or in
the style of a file; at most once, at the top of @fid@. Neither a page
without [sidenotes] nor a vertical page is checked (G07034, G07032). It
does not stop the layout: neither 'checkedGeometry' nor the driver holds
the PDF back before the layout for it.
-}
sidenoteIndentDiagnostics :: FileId -> Bool -> Style -> [LocalStyles] -> [Diagnostic]
sidenoteIndentDiagnostics fid marks style locals = case pageGeometry fid marks style of
  Right geom
    | not (pgVertical geom),
      Just (area, _) <- pgSidenotes geom ->
        take
          1
          [ diagnostic "G07128" Warning (mkSpan fid 0 0) "傍注の字下げが傍注の領域の幅を使い切ります。字下げを小さくするか、[sidenotes] の width を広げてください"
          | st <- style : map (withLocalStyles style) locals,
            let (lk, ind) = paraLook st geom (Just "sidenote"),
            leavesNoCharacter (rectW area) ind (lkSize lk)
          ]
  _ -> []

{- | G07127 (docs/adr/0389): a caption of a unit with a line or more, set
over the inner width @w@, whose indents of caption in the style of its
file leave no character; at the block of the unit.
-}
captionIndentWarnings :: SetEnv -> Unit -> Sp -> [PartLine] -> [Diagnostic]
captionIndentWarnings se u w ls =
  [ diagnostic "G07127" Warning (uSpan u) "キャプションの字下げが行の幅を使い切ります。段落スタイル caption の字下げを小さくしてください"
  | not (null ls),
    let (lk, ind) = paraLook (uStyle u) (biGeom (seBook se)) (Just "caption"),
    leavesNoCharacter w ind (lkSize lk)
  ]

{- | G07043 (golem-driver ADR 0017): the measure of a column less the padding
on both sides leaves 8 characters of code, in style.toml and in the style
of each file; at the top of @fid@.
-}
codeMeasureDiagnostics :: FileId -> Style -> [LocalStyles] -> PageGeometry -> [Diagnostic]
codeMeasureDiagnostics fid style locals geom =
  nub
    [ diagnostic "G07043" Error (mkSpan fid 0 0) "コードブロックの行長が足りません"
    | st <- style : map (withLocalStyles style) locals,
      let lk = codeLook st geom
          size = lkSize lk,
      columnMeasure geom - 2 * codePadding st size < 8 * size
    ]

{- | The columns of the page as a set (docs/adr ADR 0025): their number,
measure and gap, from line 0.
-}
pageColumnSet :: Style -> PageGeometry -> ColumnSet
pageColumnSet style geom = ColumnSet (length (pgColumns geom)) (columnMeasure geom) (pageColumnGap style geom) 0

-- | The column-gap of [page.grid] in sp; 0 without one.
pageColumnGap :: Style -> PageGeometry -> Sp
pageColumnGap style geom = maybe 0 (dimToSp (pgFontSize geom)) (stPage style >>= pageGrid >>= gridColumnGap)

{- | The columns of the index (docs/adr ADR 0025), when [index] columns
differs from the columns of the page: the width of the type area (its
columns and their gaps, without the sidenote column) cut into that many
columns @column-gap@ apart, rounded down to sp.
-}
indexColumnSet :: Style -> PageGeometry -> Maybe ColumnSet
indexColumnSet style geom = do
  set <- indexColumnSetAny style geom
  if csColumns set == length (pgColumns geom) then Nothing else Just set

{- | The columns of the index of [index] columns (docs/adr ADR 0025),
whatever the columns of the page: the index compares them with those of
the set it is in (root ADR 0717).
-}
indexColumnSetAny :: Style -> PageGeometry -> Maybe ColumnSet
indexColumnSetAny style geom = do
  ix <- stIndex style
  -- at most the largest Int (Golem.Project.Style.Types)
  n <- fromIntegral <$> ixColumns ix
  let w = typeAreaWidth geom
      gap = maybe (pageColumnGap style geom) (dimToSp (pgFontSize geom)) (ixColumnGap ix)
  Just (ColumnSet n (Sp (unSp (w - fromIntegral (n - 1) * gap) `div` toInteger n)) gap 0)

-- | W: the width of the type area along the lines, its columns and their gaps without the sidenote column.
typeAreaWidth :: PageGeometry -> Sp
typeAreaWidth geom = let ta = pgTypeArea geom in if pgVertical geom then rectH ta else rectW ta

{- | The columns of a set of [column-sets] (root ADR 0717), from line 0:
a whole number of characters of the grid in each column, the gap widened
so that the columns reach both edges of the type area ('columnLayout').
-}
columnSetOf :: Style -> PageGeometry -> ColumnSetStyle -> ColumnSet
columnSetOf style geom cs =
  let fs = pgFontSize geom
      advance = maybe fs (dimToSp fs) (stPage style >>= pageGrid >>= gridCharacterAdvance)
      gap = maybe (pageColumnGap style geom) (dimToSp fs) (cssColumnGap cs)
      ColumnLayout _ m g = columnLayout (typeAreaWidth geom) fs advance (toInteger (cssColumns cs)) gap
   in ColumnSet (fromIntegral (cssColumns cs)) m g 0

{- | The set of columns of @@columns NAME@ (root ADR 0717), or of the page
without a name; Nothing for a name [column-sets] does not have.
-}
namedColumnSet :: Style -> PageGeometry -> Maybe T.Text -> Maybe ColumnSet
namedColumnSet style geom = \case
  Nothing -> Just (pageColumnSet style geom)
  Just name -> columnSetOf style geom <$> Map.lookup name (stColumnSets style)

{- | G07172: a set of two or more columns of [column-sets] whose measure
is shorter than 8 characters of the type area's size, and G07001: such a
set in a book with a sidenote column (root ADR 0717), each at the value
of its columns.
-}
columnSetDiagnostics :: FileId -> Style -> PageGeometry -> [Diagnostic]
columnSetDiagnostics fid style geom =
  concat
    [ [ diagnostic "G07001" Error (mkSpan fid at at) ("段組みの版面には傍注の領域を設けられません: [column-sets." <> name <> "]")
      | isJust (stSidenotes style)
      ]
        <> [ diagnostic "G07172" Error (mkSpan fid at at) ("段組み " <> name <> " の段の行長が足りません。columns を減らすか column-gap を狭めてください")
           | csMeasure set < 8 * pgFontSize geom
           ]
    | (name, cs) <- Map.toList (stColumnSets style),
      cssColumns cs >= 2,
      let set = columnSetOf style geom cs
          at = cssColumnsAt cs
    ]

{- | G07044: the columns of the index leave 8 characters of the type
area's size (docs/adr ADR 0025), at the value of [index] columns.
-}
indexDiagnostics :: FileId -> Style -> PageGeometry -> [Diagnostic]
indexDiagnostics fid style geom =
  [ diagnostic "G07044" Error (mkSpan fid at at) "索引の段の行長が足りません。columns を減らすか column-gap を狭めてください"
  | Just set <- [indexColumnSet style geom],
    csMeasure set < 8 * pgFontSize geom,
    let at = maybe 0 ixColumnsAt (stIndex style)
  ]

{- | The rectangles of the columns of a set on page @n@ (docs/adr ADR
0025): in the type area, left to right in horizontal writing and top to
bottom in vertical writing.
-}
columnSetRects :: PageGeometry -> Int -> ColumnSetAt position -> [Rect]
columnSetRects geom n set =
  let Rect x y w h = typeAreaFor geom n
      m = csMeasure set
      g = csGap set
   in [ if pgVertical geom then Rect x (y + h - fromInteger (i + 1) * m - fromInteger i * g) w m else Rect (x + fromInteger i * (m + g)) y m h
      | i <- [0 .. toInteger (csColumns set) - 1]
      ]

{- | G07025: every paragraph style leaves 8 characters of its own size on a
line of a column (docs/adr ADR 0006, golem-driver ADR 0005 and 0016), in
style.toml and in the style of each file (docs/adr ADR 0014). caption and
sidenote are set over the inner widths of their parts, not the column
(docs/adr/0367), and G07043 checks code (golem-driver ADR 0043).
-}
indentDiagnostics :: FileId -> Style -> [LocalStyles] -> PageGeometry -> [Diagnostic]
indentDiagnostics fid style locals geom =
  nub
    [ diagnostic "G07025" Error (mkSpan fid 0 0) ("段落スタイルの字下げが大きすぎます。行長を段落の文字の大きさの 8 字分以上残してください: " <> name)
    | st <- style : map (withLocalStyles style) locals,
      name <- Map.keys (stParaStyles st),
      name `notElem` ["caption", "sidenote", "code", "display-math"],
      -- the entries of the table of contents are checked by G07117, with the reserve of the page number (docs/adr/0264)
      not ("toc-" `T.isPrefixOf` name),
      let (lk, Indent {inStart = s, inFirst = f, inEnd = e}) = paraLook st geom (Just name),
      let size = lkSize lk,
      -- the padding on both sides of a box counts (docs/adr/0271)
      let pad = case paraStyle st (Just name) of
            Just d | hasBox d -> 2 * dimToSp size (fromMaybe (Zw (1 % 2)) (psPadding d))
            _ -> 0,
      -- the end indent counts (docs/adr/0189)
      columnMeasure geom - s - max 0 f - e - pad < 8 * size
    ]

-- | The page geometry, when style.toml passes 'styleLayoutDiagnostics'.
checkedGeometry :: PdfInput -> Either [Diagnostic] PageGeometry
checkedGeometry inp = do
  geom <- pageGeometry (piStyleFile inp) (isJust (piMarks inp)) (piStyle inp)
  case indentDiagnostics (piStyleFile inp) (piStyle inp) (Map.elems (piLocalStyles inp)) geom <> indexDiagnostics (piStyleFile inp) (piStyle inp) geom <> columnSetDiagnostics (piStyleFile inp) (piStyle inp) geom <> codeMeasureDiagnostics (piStyleFile inp) (piStyle inp) (Map.elems (piLocalStyles inp)) geom of
    [] -> Right geom
    ds -> Left ds

{- | G08009 (golem-driver ADR 0019): a role whose Japanese face has no glyph
for a kenten shape used in it, once for each role and shape, at the top
of @fid@.
-}
kentenGlyphDiagnostics :: FileId -> Bool -> LoadedFonts -> PdfLayout -> [Diagnostic]
kentenGlyphDiagnostics fid vertical fonts layout =
  [ diagnostic "G08009" Error (mkSpan fid 0 0) ("役割 " <> role <> " の和文の書体に圏点の形 " <> kentenShapeName shape <> " の字（" <> codePointText (kentenChar shape) <> "）がありません")
  | (role, shape) <-
      Set.toAscList
        ( Set.fromList
            ( concat
                [ let look = bcLook c
                      opts = lkRubyOptions look
                   in [(lkFace look, shape) | boxKind c == KindKenten, Just shape <- [lkKenten look]]
                        <> [(lkFace (readingLook look), shape) | boxKind c `elem` [KindRuby, KindGroupRuby], Just name <- roReadingKenten opts <> roOtherKenten opts, Just shape <- [kentenShapeFromName name]]
                | l <- layoutLines layout,
                  Box _ c <- lineItems l
                ]
            )
        ),
    let gs = kentenShaped fonts vertical role shape,
    null gs || any ((== 0) . shGlyph) gs
  ]

{- | Check the advance at a manual boundary in the placed line, including
the ordinary spacing and expansion actually used there (root ADR 0551).
-}
kernAdvanceDiagnostics :: Bool -> LoadedFonts -> PdfLayout -> [Diagnostic]
kernAdvanceDiagnostics vertical fonts layout =
  [ diagnostic "G07152" Error sp "kern を適用すると次の文字への送りが負になります"
  | sp <- Set.toAscList (Set.fromList (concatMap (badIn vertical) (layoutLines layout) <> frameSources))
  ]
  where
    frameSources = concat [badIn (pfrVertical placedFrame) (slLine line) | frames <- Map.elems (plFrames layout), placedFrame <- frames, (_, line) <- pfrLines placedFrame]
    badIn v l
      | any marker (lineItems expanded) = walk (placeLine expanded)
      | otherwise = []
      where
        expanded = flattenLine l
        marker (Box _ c) = boxKind c == KindKern
        marker _ = False
        walk ((Box _ left, start) : (Box _ kern, _) : rest)
          | not (T.null (bcText left)),
            boxKind kern == KindKern,
            next : _ <- [at | (Box _ right, at) <- rest, not (T.null (bcText right))] =
              [snd (bcSource kern) | next < start + trailingClusterStart v left] <> walk rest
        walk (_ : rest) = walk rest
        walk [] = []
    trailingClusterStart v c
      | boxKind c == KindDashes = lkSize lk * fromIntegral (max 0 (T.length t - 1))
      | bcExpandable c,
        Just (first, _) <- T.uncons t =
          let vv = v && boxKind c /= KindRotated
              glyphs = lfShape fonts (shapingForFonts fonts vv lk first) t
              starts = Set.toAscList (Set.fromList (0 : map shCluster glyphs))
              lastStart = last starts
              raw = sum [L.zwToSp (lkSize lk) (shAdvance g) | g <- glyphs, shCluster g < lastStart]
              tracking = sum [L.zwToSp (lkSize lk) (toRational (lkTracking lk * n) / 1000) | n <- zipWith (-) (drop 1 starts) starts]
           in raw + tracking
      | otherwise = 0
      where
        lk = bcLook c
        t = bcText c

{- | G07101 (docs/adr ADR 0172): a run of dashes with a dash whose glyph has
no ink, once for each run, at its first dash. Such a glyph is drawn
unscaled.
-}
dashInkNotices :: Bool -> LoadedFonts -> PdfLayout -> [Diagnostic]
dashInkNotices vertical fonts layout =
  [ notice "G07101" (snd (bcSource c)) ("ダッシュの字形に線がないので、二倍ダッシュの線をつながずに描きます: " <> codePointText ch <> "（" <> T.pack (fst (lfFaceFile fonts (shFace g))) <> "）")
  | l <- layoutLines layout,
    Box _ c <- lineItems l,
    boxKind c == KindDashes,
    (ch, g) <- take 1 [(ch, g) | ch <- T.unpack (bcText c), g <- dashShaped fonts vertical (bcLook c) ch, isNothing (dashInk fonts vertical g)]
  ]

{- | G07126 (docs/adr/0302): the ink of a glyph of JLReq's punctuation
reaches a box next to it on its line. The ink is out of the box of the
punctuation, tracking aside, by more than the space between the two
boxes; an overlap that the tracking alone makes is not reported, nor ink
out at the end of a line. Once for each font file and character, at the
first such character of the source.
-}
punctuationInkNotices :: Bool -> LoadedFonts -> PdfLayout -> [Diagnostic]
punctuationInkNotices vertical fonts layout =
  [ notice "G07126" sp ("約物の字面が隣の字にかかります: " <> codePointText ch <> "（" <> T.pack path <> "）")
  | (_, (sp, ch, path)) <- Map.toAscList (Map.fromListWith min [((path, ch), (sp, ch, path)) | (sp, ch, path) <- overlaps])
  ]
  where
    overlaps = [o | l <- layoutLines layout, o <- lineOverlaps (placeLine l)]
    lineOverlaps placed =
      [ (charSpan c ch, ch, fst (lfFaceFile fonts (shFace g)))
      | (i, (Box _ c, s)) <- zip [0 :: Int ..] placed,
        boxKind c == KindPunctuation,
        [ch] <- [T.unpack (bcText c)],
        let look = bcLook c
            size = lkSize look
            gs = lfShape fonts (shapingForFonts fonts vertical look ch) (T.singleton ch),
        g : _ <- [gs],
        Just (lo, hi) <- [inkAlong g],
        let x = s - punctuationPre fonts vertical look ch
            inkStart = x + L.zwToSp size lo
            inkEnd = x + L.zwToSp size hi
            t = trackingOf look
            boxesBefore = [(s' + w', bcLook c') | (Box w' c', s') <- reverse (take i placed)]
            boxesAfter = [s' | (Box _ _, s') <- drop (i + 1) placed],
        or [inkEnd > next + max 0 (negate t) | next : _ <- [boxesAfter]]
          || or [inkStart < prevEnd - max 0 (trackingOf prevLook) | (prevEnd, prevLook) : _ <- [boxesBefore]]
      ]
    -- the ink along the line, in em from the origin of the glyph
    inkAlong g = do
      (x0, y0, x1, y1) <- lfInkBox fonts (shFace g) (shGlyph g)
      let top = lfEmBoxCentral fonts (shFace g) + 1 / 2
          (a, b) = if vertical && not (shTurned g) then (top - y1, top - y0) else (x0 + fst (shOffset g), x1 + fst (shOffset g))
      if b > a then Just (a, b) else Nothing
    trackingOf lk = L.Sp (round (toInteger (lkTracking lk) * L.unSp (lkSize lk) % 1000))
    -- the character itself where the source has it (docs/adr ADR 0195), else the span of the box
    charSpan c ch
      | bcAt c >= 0 = mkSpan (spanFile (snd (bcSource c))) (bcAt c) (bcAt c + BS.length (TE.encodeUtf8 (T.singleton ch)))
      | otherwise = snd (bcSource c)

-- | Every line of a layout: of the text, notes, sidenotes, tables, captions and the table of contents.
layoutLines :: PdfLayout -> [Line]
layoutLines layout =
  concat
    [ concat [slLine sl : concatMap snd (slNotes sl) <> map ptLine (concatMap snd (slSidenotes sl)) | sl <- Map.elems (plLines layout)],
      [slLine sl | sls <- Map.elems (plTableLines layout), (_, sl) <- sls],
      map ptLine (concatMap pfCaption (Map.elems (plFigures layout))),
      map ptLine (concatMap psLines (concat (Map.elems (plSidenotes layout)))),
      concat [[tpLeader tp, tpNumber tp] | tp <- Map.elems (plTocPages layout)]
    ]

{- | The rectangle the image of a frame is drawn in (root ADR 0527): from the
bounding rectangle of the frame on the page and the size of the image at
100%, in sp, by the fitting of InDesign. none and center keep 100%; fill
proportionally takes the least scale that covers the bounds, fit
proportionally the largest that fits in them, and fit content the bounds
themselves. The reference point of the image is put on that of the bounds:
the centre for center, whatever the anchor, and the anchor for the others
(including none, root ADR 0729). The scale and the place are rationals, and
each edge is rounded to sp, half to even. The y of the rectangle goes up.
-}
fitImageRect :: FrameFit -> FitAnchor -> Rect -> (Rational, Rational) -> Rect
fitImageRect fit anchor (Rect (Sp bx) (Sp by) (Sp bw) (Sp bh)) (iw, ih) =
  let (bx', by', bw', bh') = (fromInteger bx, fromInteger by, fromInteger bw, fromInteger bh)
      scaled k = (iw * k, ih * k)
      (w, h) = case fit of
        FitNone -> (iw, ih)
        FitCenter -> (iw, ih)
        FitFillProportionally -> scaled (max (bw' / iw) (bh' / ih))
        FitProportionally -> scaled (min (bw' / iw) (bh' / ih))
        FitContent -> (bw', bh')
      (ax, ay) = case fit of
        FitCenter -> (1 / 2, 1 / 2)
        _ -> fitAnchorFractions anchor
      x0 = bx' + ax * (bw' - w)
      -- ay is from the top, and y goes up
      y0 = by' + (1 - ay) * (bh' - h)
      edge :: Rational -> Integer
      edge = round
   in Rect (Sp (edge x0)) (Sp (edge y0)) (Sp (edge (x0 + w) - edge x0)) (Sp (edge (y0 + h) - edge y0))

{- | The size of an image at 100% in sp (root ADR 0527): a PNG or a JPEG its
pixels at its resolution in pixels per inch, 72 without one; a PDF figure
the crop box of its page after its rotation, and an SVG figure its size,
as figures take them (golem-pdf ADR 0008, 0009). Never zero.
-}
naturalSize :: Maybe (Rational, Rational) -> P.FigureContent -> (Rational, Rational)
naturalSize resolution content =
  let (w, h) = case content of
        P.RasterFigure img ->
          let (rx, ry) = fromMaybe (72, 72) resolution
           in (fromIntegral (P.imgWidth img) * 72 / rx, fromIntegral (P.imgHeight img) * 72 / ry)
        P.VectorFigure ip -> P.ipSize ip
        P.SvgFigure d -> P.drSize d
      -- a point in sp
      perPt = 1 / L.fromSp L.Pt (Sp 1)
   in (max 1 (w * perPt), max 1 (h * perPt))
