{-# LANGUAGE MultiWayIf #-}

-- | Figures, tables, code blocks and the loading of images (root ADR 0497).
module Golem.Typeset.Flow.Figures
  ( listsOuter,
    figureBlocks,
    captionEnv,
    tableEnv,
    tableCellSize,
    tableFrame,
    placeFigure,
    keepsOffPages,
    composeBeside,
    besideCut,
    forceComposed,
    composeTable,
    maxTableCells,
    forceTable,
    tableCaptionOf,
    codeBlockOfUnit,
    deepListErrors,
    fitFigure,
    fitAcross,
    CaptionGeometry (..),
    captionGeometry,
    captionRoom,
    splitRanges,
    figureParts,
    pageFigureRects,
    pageFigureSize,
    loadFigures,
    loadFigureSources,
    loadScreenFigures,
    loadResolutions,
    frameImageFiles,
    figureDiagnostics,
    unplatedNotices,
    halftoneSourceDiagnostics,
    halftonePlacements,
    figureRectAt,
    imageRect,
    turnedFrame,
    pdfXPeople,
    loadIntent,
  )
where

import Control.Applicative ((<|>))
import Control.Exception (evaluate)
import Control.Monad (join)
import Data.Bifunctor (first, second)
import Data.ByteString qualified as BS
import Data.Char (isSpace)
import Data.Either (fromRight, lefts)
import Data.Foldable (toList)
import Data.List (nub, sortOn, zipWith4)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble
import Golem.Doc.Drawing qualified as D
import Golem.Doc.FigureWidth (FigureWidth (..), figureWidthSp, parseCaptionGap, parseFigureWidth)
import Golem.Doc.IR
import Golem.Highlight (Token (..), kindName, languageOf, tokenize)
import Golem.Layout.Align qualified as A
import Golem.Layout.Code
import Golem.Layout.FreeGeometry (faceOffset, intersects, rowExtent)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look hiding (Kerning (..))
import Golem.Layout.Paginate
import Golem.Layout.Table (SetCell (..), SetTable (..), TableError (..), layoutTable)
import Golem.Layout.Wrap (Exclusion (..), PlacedOutline (..), exclusion, lineTake, outlinedExclusion, placeOutline)
import Golem.LayoutSpec (PageGeometry (..), Rect (..))
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Numerals (circled)
import Golem.Pdf qualified as P
import Golem.Project
import Golem.Project.Files (Files (..))
import Golem.Project.PathData (outlineScale)
import Golem.Project.Paths (PathError (..), normalizeRelative, pathErrorMessage)
import Golem.Project.Style.Resolve (TableRules (..), paraSizeSource, tableRulesOf)
import Golem.Project.Style.Types (CodeStyle (..), Composition (..), Dim (..), FrameDef (..), Grid (..), GridAlignment (..), KeepParts (..), Page (..), PageLayout (..), ParaStyleDef (..), RuleStyle (..), Style (..), borderStyleAt, dimToSp, outlinePath, paraStyle, resolvedParagraphPitch)
import Golem.Svg qualified as S
import Golem.Syntax
import Golem.Syntax.Span (verbatimOrigins, withOrigins)
import Golem.Typeset.FigureColor (Cmyk, FigureTint (..), RasterAnalysis (..), analyzeRaster, forceImportedPage, guardColorConversion, safeAnalyzeRaster, safeRecolorRasterBytes, seeThrough)
import Golem.Typeset.Flow.Built
import Golem.Typeset.Flow.Frames
import Golem.Typeset.Flow.Heads
import Golem.Typeset.Flow.Input
import Golem.Typeset.Flow.Notes
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId)
import Golem.Typeset.Flow.Units
import Golem.Typeset.Fonts
import Golem.Typeset.Halftone (halftoneError, halftoneImage, halftonePixelLimit, moireNotice)
import Golem.Typeset.PdfColor (PlatedPage (..), plateImportedPage, recolorImportedPage)
import Golem.Typeset.RuleShape (pdfSwatch)
import Golem.Typeset.Svg (drawingImportedPage, figureColor, figureTint, layoutDrawing, recolorFigure, svgDrawing, svgProblemMessages)
import Golem.Typeset.TextArt (textArtMinScale)
import Golem.Typeset.Tikz (isTikzSource)
import Golem.Unicode.CharClass (isLatinClass)
import Golem.Unicode.FontMatch (isEmojiCluster)
import Golem.Unicode.Grapheme (graphemeClusters)
import System.FilePath (takeBaseName)

-- | O: the widths of the lists around a unit (golem-driver ADR 0013).
listsOuter :: Map Int Sp -> Unit -> Sp
listsOuter widths u = sum [Map.findWithDefault 0 lid widths | lid <- uLists u]

{- | The composition of the caption of a figure or a code block: the role
and size of the paragraph style caption (golem-driver ADR 0010), at the
place of the caption (docs/adr ADR 0183).
-}
captionEnv :: SetEnv -> Unit -> ComposeEnv
captionEnv se u =
  let (captionRole, cs) = paraFace (uStyle u) (biGeom (seBook se)) "caption"
   in (withFileExceptions se (spanFile (uSpan u)) (withDocStyle (uStyle u) (lookEnv se ((styleLook (uStyle u) (Just "caption") captionRole cs) {lkLang = lkLang (uLook u)})))) {ceAkiSet = akiSetOf (uStyle u) (Just "caption"), ceKinsokuSet = kinsokuSetOf (uStyle u) (Just "caption"), ceSizeSource = paraSizeSource (uStyle u) (Just "caption"), ceSite = captionSite (uIndex u)}

{- | The composition of the cells of a table: the role, the size, the aki
set and the keys of the paragraph style of its cells, table when it has
none (docs/adr/0262), no hanging punctuation (golem-driver ADR 0008), in
the language of the table (docs/adr ADR 0187).
-}
tableEnv :: SetEnv -> Style -> Maybe Text -> Table -> ComposeEnv
tableEnv se st lang t =
  let name = tableCellStyle t
      (role, ts) = paraFace st (biGeom (seBook se)) name
   in (withDocStyle st (lookEnv se ((styleLook st (Just name) role ts) {lkLang = lang}))) {ceHanging = False, ceAkiSet = akiSetOf st (Just name), ceKinsokuSet = kinsokuSetOf st (Just name), ceSizeSource = paraSizeSource st (Just name)}

-- | The paragraph style of the cells of a table (docs/adr/0262).
tableCellStyle :: Table -> Text
tableCellStyle = fromMaybe "table" . styleRefNameOf . tableStyle

-- | The size of the cells of a table (docs/adr/0262).
tableCellSize :: SetEnv -> Style -> Table -> Sp
tableCellSize se st t = snd (paraFace st (biGeom (seBook se)) (tableCellStyle t))

{- | The rules of a table by its table style (root ADR 0526), and how far
its first column starts from the start of the line: half the gap between
columns when it has the rule frame-start, else 0. The columns share the
line less half the gap for each of frame-start and frame-end.
-}
tableFrame :: SetEnv -> Style -> Table -> (TableRules, Sp, Sp)
tableFrame se st t =
  let rules = tableRulesOf st (tableStyleName t)
      half = Sp (unSp (tableCellSize se st t) `div` 2)
      edges = length (filter isJust [trFrameStart rules, trFrameEnd rules])
   in (rules, if isJust (trFrameStart rules) then half else 0, seMeasure se - half * fromIntegral edges)

{- | The frame of a figure turned onto a page of its own (golem-driver ADR
0034): the type area turned, its length along the lines, and the lines
along its height in horizontal text and its width in vertical text.
-}
figurePageFrame :: PageGeometry -> (Sp, Int)
figurePageFrame geom = (frameAlong, fromInteger (unSp (max 0 (frameAcross - pgFontSize geom)) `div` unSp (pgLinePitch geom)) + 1)
  where
    typeArea = pgTypeArea geom
    (frameAlong, frameAcross) = if pgVertical geom then (rectW typeArea, rectH typeArea) else (rectH typeArea, rectW typeArea)

{- | A figure placed: the image, its size, its caption and its exclusion
(golem-driver ADR 0005), with its errors, its notices and the index marks
of its caption.
-}
placeFigure :: UnitInput -> Maybe (PlacedFigure, [Diagnostic], [Diagnostic], [SrcSpan])
placeFigure input = case uKind u of
  UFigure fig -> placeFigureIn (unitSetEnv input) u fig <$> uoImage (uiOwn input)
  _ -> Nothing
  where
    u = uoUnit (uiOwn input)

placeFigureIn :: SetEnv -> Unit -> Figure -> P.FigureContent -> (PlacedFigure, [Diagnostic], [Diagnostic], [SrcSpan])
placeFigureIn se u fig content =
  let geom = biGeom (seBook se)
      style = biStyle (seBook se)
      fs = pgFontSize geom
      pitch = pgLinePitch geom
      capacity = length (pgLineGrid geom)
      free = maybe False ((== AlignFree) . gridAlignment) (stPage style >>= pageGrid)
      height = fromIntegral (max 0 (capacity - 1)) * pitch + fs
      measure = seMeasure se
      (frameAlong, frameLines) = figurePageFrame geom
      -- a figure turned onto a page of its own is set in its frame (golem-driver ADR 0034)
      turned = figRotate fig && isNothing (figWrap fig)
      -- the measure of the column, or of the frame (golem-driver ADR 0034)
      lineLen = if turned then frameAlong else measure
      -- the width along the lines as written, or the measure (docs/adr/0190); the evaluation has checked it (G02133)
      written = case figureFileSource (figSource fig) >>= (`Map.lookup` brDrawings (seRefs se)) of
        Just drawing
          | not (D.isFigureDrawingSource (fromMaybe "" (figureFileSource (figSource fig)))) -> let (w', h') = D.drawingSize drawing in Just (L.toSp L.Pt (if pgVertical geom then h' else w'))
        _ -> figureWidthSp fs lineLen <$> (figWidth fig >>= parseFigureWidth)
      -- along0: for a wrapped figure its width, for any other the width or the measure
      alongSp = fromMaybe lineLen written
      -- the pixels of an image, the crop box of a PDF figure after its rotation (golem-pdf ADR 0008)
      (w, h) = figureProportions content
      -- across the lines for each sp along them
      ratio = if pgVertical geom then w / h else h / w
      number = Map.lookup (uSpan u) (brFigures (seRefs se))
      -- the paragraphs of the caption, the number before the first (docs/adr/0367);
      -- the separator only when some paragraph has text (Golem ADR 0372)
      paras = [is | Block _ _ _ (Paragraph _ is) <- figCaption fig]
      captionParas = numberedParagraphs (biTitles (seBook se)) (biLanguage (seBook se)) (uSpan u) (stFigureNumberStyle style, stFigureTitleStyle style) number paras
      captionInlines = concat captionParas
      -- the caption in the role and size of the paragraph style caption (golem-driver ADR 0010)
      (_, cs) = paraFace (uStyle u) geom "caption"
      captionParams = (adjustedParams style (Just "caption") (seParams se)) {pEmergencyStretch = dimToSp cs (compEmergencyStretch (stComposition style))}
      captionAnchors = snd (composeInlines (captionEnv se u) captionInlines)
      -- the arguments of root ADR 0509, or those of [figures]
      placement = figPlacement fig
      -- not written, by the place the caption is written at, side for a figure of a page of its own below (root ADR 0645)
      captionAlign = fromMaybe (defaultFigureCaptionAlign written0) (fpCaptionAlign placement <|> styleCaptionAlign style)
      captionGap = maybe (dimToSp fs (stFigureCaptionGap style)) (figureGapSp fs) (fpCaptionGap placement >>= parseCaptionGap)
      -- the caption as paragraphs of caption over the inner width (docs/adr/0367)
      -- in the style of the file of the caption (docs/adr/0389), each line aligned as caption-align asks (root ADR 0509)
      captionAt len = alignCaption captionAlign (partLines (uStyle u) geom "caption" len (\_ width is -> captionLines captionAlign captionParams width (fst (composeInlines (captionEnv se u) is))) captionParas)
      -- the grid lines a caption of k lines takes: the fewest that hold it, its pitch in the body's ratio of pitch to size
      captionSpanOf k = if k == 0 then (pitch, 0) else let cb' = headingBlock fs pitch cs k 1 in (hbPitch cb', hbSpan cb')
      -- a caption beside the image (root ADR 0509): the image as without a caption, the caption over what it leaves
      sideImage = let (a, _, _) = fitOf (min alongSp lineLen) gridLines 0 in a
      sideMeasure = lineLen - sideImage - captionGap
      hasCaption = partRows (captionAt lineLen) > 0
      -- a figure on a page of its own (root ADR 0509): across a spread, or on one page in a book of single pages (G07149)
      pageFigure = case (fpExtent placement, fpSpread placement) of
        (Nothing, False) -> Nothing
        (e, s) -> Just (PageFigure (fromMaybe ExtentTrim e) (s && pgLayout geom /= SinglePage) 0)
      singleSpread = fpSpread placement && pgLayout geom == SinglePage
      -- the measure of the type area, which the caption of a figure of a page of its own takes
      typeMeasure = let ta = pgTypeArea geom in if pgVertical geom then rectH ta else rectW ta
      -- [figures] caption-position side is below for a figure of a page of its own (root ADR 0509)
      written0 = case fromMaybe (styleCaptionPosition style) (fpCaptionPosition placement) of
        FigCaptionSide | isJust pageFigure -> FigCaptionBelow
        p -> p
      sideTooShort = written0 == FigCaptionSide && hasCaption && sideMeasure < 4 * cs
      captionPos = if sideTooShort then FigCaptionBelow else written0
      sideWarnings = [diagnostic "G07148" Warning (uSpan u) ("キャプションを横に置く行の長さが 4 字に満たないので、画像の下に置きました（" <> L.ptText sideMeasure <> "pt）") | sideTooShort]
      -- the caption in the measure before fitting (golem-driver ADR 0034)
      caption
        | isJust pageFigure = captionAt typeMeasure
        | captionPos == FigCaptionSide = captionAt sideMeasure
        | otherwise = captionAt (if isJust (figWrap fig) then alongSp else lineLen)
      captionMarks = [sp | AnchorIndex _ sp <- captionAnchors]
      -- the rows of the caption, those of space-between included (docs/adr/0367)
      n = partRows caption
      (cp, span') = captionSpanOf n
      -- the length of the caption across the lines
      captionExtent = if n > 0 then fromIntegral (n - 1) * cp + cs else 0
      -- the grid lines of the column, or of the frame
      gridLines
        | turned = frameLines
        | free = fromInteger (unSp height `div` unSp pitch)
        | otherwise = capacity
      fitOf len k s = fitFigure ratio len k pitch fs (if s == 0 then Nothing else Just s)
      -- the most the image may take across the lines with its caption (golem-driver ADR 0034, root ADR 0509)
      captionedRoom = captionRoom captionPos pitch fs captionGap gridLines (captionExtent, span')
      -- split, the image once so that each part fits a column (root ADR 0509)
      parts = maybe 1 fromIntegral (fpSplit placement) :: Int
      acrossRoom
        | parts > 1 && captionedRoom > 0 = fromIntegral parts * min captionedRoom (fromIntegral (gridLines - 1) * pitch + fs)
        | otherwise = captionedRoom
      -- step 1 of golem-driver ADR 0034 as docs/adr/0190 has it: along1 is along0 within the measure; fitted when the last along is shorter than along0
      (alongFit, across, fitted) = case figWrap fig of
        Nothing -> let (a, c) = fitAcross ratio (min alongSp lineLen) acrossRoom in (a, c, a < alongSp)
        Just _ -> (alongSp, Sp (floor (fromInteger (unSp alongSp) * ratio)), False)
      m = fromInteger (unSp (across + pitch - 1) `div` unSp pitch)
      geometry = captionGeometry captionPos pitch captionGap across (captionExtent, span')
      -- the size the figure would take turned, to tell the writer (golem-driver ADR 0034)
      turnedArea =
        let s = snd (captionSpanOf (partRows (captionAt frameAlong)))
            (a, c, _) = fitOf frameAlong frameLines s
         in if s >= frameLines then 0 else a * c
      hint = if not turned && turnedArea > alongFit * across then "。rotate=true で回して一ページに置くと、より大きく置けます" else ""
      place' = if turned then "ページ" else "段"
      tooDeep = isNothing (figWrap fig) && n > 0 && acrossRoom <= 0
      captionLinesTaken = if captionPos == FigCaptionAbove then cgImageLine geometry else span'
      -- a picture drawn with characters (root ADR 0602): shrunk silently, but below its least scale
      textArtScale = figureFileSource (figSource fig) >>= textArtMinScale
      notices =
        [ notice "G07039" (uSpan u) ("図版を" <> place' <> "に収めるため " <> T.pack (show (unSp alongFit * 100 `div` max 1 (unSp alongSp))) <> "% に縮めました" <> hint)
        | fitted,
          not tooDeep,
          isNothing textArtScale
        ]
          <> [ diagnostic "G07167" Warning (uSpan u) ("文字で描いた絵を置く場所に収めるため、min-scale より小さい " <> T.pack (show (unSp alongFit * 100 `div` max 1 (unSp alongSp))) <> "% に縮めました")
             | not tooDeep,
               Just q <- [textArtScale],
               toInteger (unSp alongFit) % max 1 (toInteger (unSp alongSp)) < q
             ]
          <> sideWarnings
      pageNotices = [diagnostic "G07149" Warning (uSpan u) "単ページの本の見開きの図版を、一ページの図版として置きました" | singleSpread]
      depth = cgDepth geometry
      gap = dimToSp fs (stWrapGap style)
      -- the outline of the figure (root ADR 0464): of style.toml, read and closed; otherwise its rectangle
      outlined = figOutline fig >>= (`Map.lookup` stOutlines style) >>= outlinePath
      -- a point of the outline as stored into the coordinates of the image: for an SVG through its viewBox
      toImage (x, y) =
        let (ix, iy) = (x / fromInteger outlineScale, y / fromInteger outlineScale)
         in case content of
              P.SvgFigure d | [a, b, c, d', e, f] <- P.drViewBox d -> (a * ix + c * iy + e, b * ix + d' * iy + f)
              _ -> (ix, iy)
      spR (Sp v) = fromInteger v :: Rational
      imageOffset = spR (cgImageOffset geometry)
      area side = case outlined of
        Nothing -> exclusion side pitch gap alongSp depth
        Just o ->
          outlinedExclusion side pitch gap alongSp depth $
            PlacedOutline
              -- the image after a caption above it (root ADR 0509)
              [[(a, c + imageOffset) | (a, c) <- poly] | poly <- placeOutline (pgVertical geom) side toImage (w, h) (alongSp, across) o]
              (spR alongSp, imageOffset + spR across)
              (if n > 0 then Just (spR (cgCaptionOffset geometry), spR (cgCaptionOffset geometry) + spR captionExtent) else Nothing)
      ex = area <$> figWrap fig
      -- the shortest line beside the figure (root ADR 0464): the most a line of the body on the grid loses
      widest e = maximum [lineTake e (fromIntegral g * pitch + (if free then faceOffset pitch fs else 0)) fs | g <- [0 .. max 1 (exLines e) - 1]]
      -- the length across the lines before fitting (root ADR 0440)
      across0 = case figWrap fig of
        Nothing -> Sp (floor (fromInteger (unSp (min alongSp lineLen)) * ratio))
        Just _ -> Sp (floor (fromInteger (unSp alongSp) * ratio))
      noLine = isNothing (figWrap fig) && free && gridLines == 0
      -- a figure of no length across the lines draws nothing, so it is not placed (root ADR 0440)
      zeroErrs = [zeroAcrossError (uSpan u) | across0 == 0, not tooDeep, not noLine]
      errs = (<> zeroErrs) $ case (figWrap fig, ex) of
        (Nothing, _) | noLine -> [diagnostic "G07131" Error (uSpan u) "図版の一行分の領域が段に収まりません"]
        -- no wrapping on a page of columns (docs/adr ADR 0018), nor in a set of columns (root ADR 0717)
        (Just _, _)
          | length (pgColumns geom) > 1 || maybe False ((> 1) . csColumns) (uColumnSet u) -> [diagnostic "G07026" Error (uSpan u) "段組みの版面では図版を回り込ませられません。wrap を外すか、columns を 1 にしてください"]
        (Just _, Just e)
          | isNothing written || measure - widest e < 8 * fs ->
              [diagnostic "G07022" Error (uSpan u) ("回り込む図版の幅が不正です。行の残りを本文の 8 字分以上にしてください: " <> fromMaybe "" (figWidth fig))]
          | (if free then depth + gap > height else exLines e > capacity) ->
              [diagnostic "G07023" Error (uSpan u) (if free then "回り込む図版の除外領域（長さ " <> L.ptText (depth + gap) <> "pt）が段の長さ " <> L.ptText height <> "pt を超えます" else "回り込む図版の除外領域が一ページの行数を超えます（" <> T.pack (show (exLines e)) <> " 行）")]
        -- a caption that leaves no line for the image (golem-driver ADR 0034)
        _
          | tooDeep -> [diagnostic "G07038" Error (uSpan u) ("図版のキャプションが" <> place' <> "の行数に達します（" <> T.pack (show captionLinesTaken) <> " 行。" <> place' <> "は " <> T.pack (show gridLines) <> " 行）")]
          | otherwise -> []
      turn
        | not turned = Nothing
        | pgVertical geom = Just P.TurnedRight
        | otherwise = Just P.TurnedLeft
      captionStart = if captionPos == FigCaptionSide then alongFit + captionGap else 0
      -- a figure of a page of its own: its caption over the image at the start or the end of the type area (root ADR 0509)
      pageCaptionOffset = if captionPos == FigCaptionAbove then 0 else fromIntegral (max 0 (capacity - span')) * pitch
      figImageAlign =
        if captionPos == FigCaptionSide || isJust (figWrap fig)
          then Nothing
          else
            fpAlign placement
              <|> ( case stFigureAlign style of
                      "center" -> Just FigCaptionCenter
                      "end" -> Just FigCaptionEnd
                      _ -> Nothing
                  )
      placed = (PlacedFigure content (min alongSp lineLen) across0 Nothing 0 caption cs cp span' Nothing 0 (fromMaybe "" (figureFileSource (figSource fig))) (snd (figureKey fig)) (uSpan u) typeMeasure Nothing (uIndex u) captionPos 0 pageCaptionOffset 0 0 0 1 Nothing pageFigure Nothing, [], pageNotices, captionMarks)
   in if isJust pageFigure then placed else (PlacedFigure content alongFit across (figWrap fig) m caption cs cp span' ex (depth + gap) (fromMaybe "" (figureFileSource (figSource fig))) (snd (figureKey fig)) (uSpan u) (if isJust (figWrap fig) then alongSp else lineLen) turn (uIndex u) captionPos (cgImageOffset geometry) (cgCaptionOffset geometry) captionStart (cgLines geometry) captionGap parts Nothing Nothing figImageAlign, errs, notices, captionMarks)

{- | Where the image of a figure of a page of its own goes on a page
(root ADR 0509), in the coordinates of the page: the rectangle the image
fills, and the rectangle it is clipped to. The area is the trimmed page,
or the page with its bleed, and across a spread the two pages side by
side; the image covers it, keeping its proportions, centred. A half of a
spread shows the area of its page, cut at the gutter: the left page from
its outer edge to the gutter, the right page from the gutter to its outer
edge. Exact, in rationals: the page size, the bleed, the extent, whether
across a spread, whether this page is the left page, and the size of
the image.
-}
pageFigureRects :: (Rational, Rational) -> Rational -> FigureExtent -> Bool -> Bool -> (Rational, Rational) -> ((Rational, Rational, Rational, Rational), (Rational, Rational, Rational, Rational))
pageFigureRects (pw, ph) bleed extent spread isLeft (iw, ih) =
  let b = if extent == ExtentBleed then bleed else 0
      -- the area in the coordinates of this page: across a spread, the right page starts at the gutter
      areaW = (if spread then 2 * pw else pw) + 2 * b
      areaH = ph + 2 * b
      areaX = (if spread && not isLeft then negate pw else 0) - b
      areaY = negate b
      s = max (areaW / iw) (areaH / ih)
      (w, h) = (iw * s, ih * s)
      image = (areaX + (areaW - w) / 2, areaY + (areaH - h) / 2, w, h)
      clip
        | not spread = (areaX, areaY, areaW, areaH)
        | isLeft = (negate b, negate b, pw + b, areaH)
        | otherwise = (0, negate b, pw + b, areaH)
   in (image, clip)

{- | The parts of a figure split into n (root ADR 0509): equal parts of
the image across the lines, in sp, the first from the start.
-}
splitRanges :: Int -> Sp -> [(Sp, Sp)]
splitRanges n (Sp a) = [(Sp (i * a `div` k), Sp ((i + 1) * a `div` k)) | i <- [0 .. k - 1]]
  where
    k = toInteger (max 1 n)

{- | A figure split into its parts (root ADR 0509), each a figure of its
part of the image: the caption with the first part when it is above,
with the last otherwise; the other parts without it.
-}
figureParts :: Sp -> PlacedFigure -> [PlacedFigure]
figureParts p pf =
  [ pf
      { pfAcross = e - s,
        pfImageLines = linesFor (e - s),
        pfCaption = if captioned i then pfCaption pf else [],
        pfCaptionSpan = if captioned i then pfCaptionSpan pf else 0,
        pfImageOffset = cgImageOffset g,
        pfCaptionOffset = cgCaptionOffset g,
        pfLines = cgLines g,
        pfPart = Just (FigurePart i n s (pfAcross pf) 0)
      }
  | (i, (s, e)) <- zip [0 ..] (splitRanges n (pfAcross pf)),
    let g = if captioned i then captionGeometry (pfCaptionAt pf) p (pfCaptionGap pf) (e - s) (extent, pfCaptionSpan pf) else captionGeometry FigCaptionBelow p 0 (e - s) (0, 0)
  ]
  where
    n = pfSplit pf
    captioned i = if pfCaptionAt pf == FigCaptionAbove then i == 0 else i == n - 1
    extent = if null (pfCaption pf) then 0 else fromIntegral (partRows (pfCaption pf) - 1) * pfCaptionPitch pf + pfCaptionSize pf
    linesFor x = fromInteger ((unSp x + unSp p - 1) `div` unSp p)

{- | Where the image and the caption of a figure are across the lines
(root ADR 0509), from the first grid line of the figure: the image, the
caption, the grid line the image starts at, the grid lines the figure
takes and its depth to the end of what is last.
-}
data CaptionGeometry = CaptionGeometry
  { cgImageOffset :: !Sp,
    cgCaptionOffset :: !Sp,
    cgImageLine :: !Int,
    cgLines :: !Int,
    cgDepth :: !Sp
  }
  deriving stock (Eq, Show)

{- | The places of the image and the caption of a figure (root ADR 0509)
of the position, the pitch @p@ of the grid, the gap, the length of the
image across the lines, and the length and the grid lines of the caption
(0 and 0 without one). The first line of a caption below starts at the
first grid line at least the gap after the image; an image below a caption
above starts at the first grid line at least the gap after the caption;
a caption beside the image starts with it.
-}
captionGeometry :: FigureCaptionPosition -> Sp -> Sp -> Sp -> (Sp, Int) -> CaptionGeometry
captionGeometry pos p gap across (extent, s)
  | s == 0 = CaptionGeometry 0 0 0 m across
  | otherwise = case pos of
      FigCaptionBelow -> let k = linesFor (across + gap) in CaptionGeometry 0 (fromIntegral k * p) 0 (k + s) (fromIntegral k * p + extent)
      FigCaptionAbove -> let k = linesFor (extent + gap) in CaptionGeometry (fromIntegral k * p) 0 k (k + m) (fromIntegral k * p + across)
      FigCaptionSide -> CaptionGeometry 0 0 0 (max m s) (max across extent)
  where
    linesFor x = fromInteger ((unSp x + unSp p - 1) `div` unSp p)
    m = linesFor across

{- | The most an image may take across the lines in a column of @l@ grid
lines (golem-driver ADR 0034, root ADR 0509): without a caption, or with
one beside it, the column; with one below, the grid lines the caption
leaves less the gap; with one above, the grid lines left after the
caption and the gap. Not positive when the caption leaves the image no
line, or a caption beside the image is deeper than the column.
-}
captionRoom :: FigureCaptionPosition -> Sp -> Sp -> Sp -> Int -> (Sp, Int) -> Sp
captionRoom pos p fs gap l (extent, s)
  | s == 0 = column
  | otherwise = case pos of
      FigCaptionSide -> if s > l then 0 else column
      FigCaptionBelow -> fromIntegral (l - s) * p - gap
      FigCaptionAbove -> fromIntegral (l - cgImageLine (captionGeometry pos p gap 0 (extent, s))) * p
  where
    column = fromIntegral (l - 1) * p + fs

{- | The size of an image fitted across the lines (golem-driver ADR 0034):
along the lines as written, unless it is then longer across than the
room, when it is that long, keeping its proportions (@ratio@ across for
each along).
-}
fitAcross :: Rational -> Sp -> Sp -> (Sp, Sp)
fitAcross ratio along0 room =
  let across0 = Sp (floor (fromInteger (unSp along0) * ratio))
      acrossMax = max 0 room
   in if across0 <= acrossMax then (along0, across0) else (Sp (floor (fromInteger (unSp acrossMax) / ratio)), acrossMax)

-- | The gap of a figure as written, for the body size (root ADR 0509).
figureGapSp :: Sp -> FigureWidth -> Sp
figureGapSp fs = \case
  WidthLength x -> x
  WidthZw r -> L.zwToSp fs r
  WidthPercent _ -> 0

-- | [figures] caption-position (root ADR 0509).
styleCaptionPosition :: Style -> FigureCaptionPosition
styleCaptionPosition st = fromMaybe FigCaptionBelow (lookup (stFigureCaptionPosition st) figureCaptionPositionNames)

-- | [figures] caption-align (root ADR 0509), if it is written (root ADR 0645).
styleCaptionAlign :: Style -> Maybe FigureCaptionAlign
styleCaptionAlign st = stFigureCaptionAlign st >>= (`lookup` figureCaptionAlignNames)

{- | The lines of a paragraph of a caption (root ADR 0509): justified for
start, as before; ragged for the centre and the end.
-}
captionLines :: FigureCaptionAlign -> Params -> (Int -> Sp) -> [Item] -> [Line]
captionLines a ps width items = case a of
  FigCaptionStart -> map flattenLine (brLines (breakParagraph ps width items))
  FigCaptionCenter -> brLines (A.breakAligned (A.Ragged A.LineCenter) ps width items)
  FigCaptionEnd -> brLines (A.breakAligned (A.Ragged A.LineEnd) ps width items)

-- | Each line of a caption moved within its length as caption-align asks (root ADR 0509).
alignCaption :: FigureCaptionAlign -> [PartLine] -> [PartLine]
alignCaption a = map $ \pl -> case a of
  FigCaptionStart -> pl
  FigCaptionCenter -> pl {ptIndent = ptIndent pl + A.lineShift (A.Ragged A.LineCenter) True (ptLine pl)}
  FigCaptionEnd -> pl {ptIndent = ptIndent pl + A.lineShift (A.Ragged A.LineEnd) True (ptLine pl)}

-- | The error of a figure whose length across the lines before fitting is 0 sp (root ADR 0440).
zeroAcrossError :: SrcSpan -> Diagnostic
zeroAcrossError sp = diagnostic "G07135" Error sp "図版の行の方向の長さと画像の縦横の比から求めた、行の送りの方向の長さが 0 になります"

{- | Whether the errors of a figure keep it off the pages: G07135, of a
figure that draws nothing (root ADR 0440).
-}
keepsOffPages :: [Diagnostic] -> Bool
keepsOffPages = any ((== DiagnosticCode "G07135") . diagCode)

{- | The paragraphs right after a wrapped figure, in order, composed beside
its exclusion: each by its index, with the line of the exclusion it starts
at. A paragraph with rules is not set beside a figure (golem-driver ADR
0027).
-}
composeBeside :: UnitInput -> PlacedFigure -> [UnitInput] -> IO [(UnitId, (Composed, Int))]
composeBeside figure pf following = go following 0 0
  where
    book = uiBook figure
    figureUnit = uoUnit (uiOwn figure)
    itemPath u = case [take (n + 1) (uFrames u) | (n, Frame _ FItem _) <- zip [0 ..] (uFrames u)] of
      [] -> []
      contexts -> fromMaybe [] (listToMaybe (reverse contexts))
    sameItem u = compKeepParts (stComposition (biStyle book)) == KeepColumn || itemPath u == itemPath figureUnit
    ex = fromMaybe (error "composeBeside: figure without exclusion") (pfExclusion pf)
    pagePitch = pgLinePitch (biGeom book)
    pageFace = pgFontSize (biGeom book)
    free = maybe False ((== AlignFree) . gridAlignment) (stPage (biStyle book) >>= pageGrid)
    outside = (0, pfExclusionLength pf)
    unitPitch u = fromMaybe pagePitch (unitParaStyle u >>= resolvedParagraphPitch (uStyle u))
    narrowed u distance k =
      if free
        then intersects (rowExtent (distance + fromIntegral k * unitPitch u) (unitPitch u) (lkSize (uLook u))) outside
        else distance + fromIntegral k * pagePitch < fromIntegral (exLines ex) * pagePitch
    go [] _ _ = pure []
    go (input : after) offset distance
      | not free && offset >= exLines ex = pure []
      | Unit {uKind = UPara _, uRules = (Nothing, Nothing), uBox = Nothing} <- u,
        sameItem u = do
          -- the exclusion and the frames of wrap around, the larger on each side (root ADR 0456)
          let lineCuts =
                [ let (s, e) = besideCut se (uIndex figureUnit) (uIndex u) offset k
                      narrow = if narrowed u distance k then besideTake se ex u offset distance k else 0
                   in if exSide ex == WrapStart then (max narrow s, e) else (s, max narrow e)
                | k <- [0 ..]
                ]
              -- each line's width once: the line breaking asks for it again and again (root ADR 0464)
              lineWidths = [columnMeasure (biGeom book) - uncurry (+) (lineCuts !! k) - unitLineIndent pageFace (uKind u) k - unitEndIndent (uKind u) | k <- [0 ..]]
          c <- forceComposed (composeUnitIn se (lineWidths !!) (fst . (lineCuts !!)) u)
          ((uIndex u, (c, offset)) :) <$> go after (offset + length (cLines c)) (distance + fromIntegral (length (cLines c)) * unitPitch u)
      | free, Just controls <- besideControlFlow u = go after offset (distance + sum [gap | FSpace gap <- controls])
      | otherwise = pure []
      where
        u = uoUnit (uiOwn input)
        -- on the grid, the lines beside the figure are cut as those after it
        own = unitSetEnv input
        se = own {seRefs = (seRefs own) {brCuts = Map.union (brCuts (seRefs own)) (brCuts (uoRefs (uiOwn figure)))}}

{- | The cuts of the frames of wrap around of line k of the paragraph j
set beside the wrapped figure of the unit i, from line @offset@ of its
side lines (root ADR 0456): by the unit of the paragraph in free
placement, by the unit of the figure on the grid, whose lines follow it.
-}
besideCut :: SetEnv -> UnitId -> UnitId -> Int -> Int -> (Sp, Sp)
besideCut se i j offset k =
  let free = maybe False ((== AlignFree) . gridAlignment) (stPage (biStyle (seBook se)) >>= pageGrid)
      (unit, line) = if free then (j, k) else (i, offset + k + 1)
   in fromMaybe (0, 0) (Map.lookup unit (brCuts (seRefs se)) >>= Map.lookup line)

-- | A composed unit evaluated, so that the work is done where it is run.
forceComposed :: Composed -> IO Composed
forceComposed c = evaluate (length (show (map lineRatio (cLines c))) + length (cNotes c) + length (show [map (lineRatio . ptLine) ls | (_, _, ls) <- cSidenotes c]) + length (cAnchors c) + length (cItems c)) >> pure c

{- | A table: every cell at the body size, no hanging punctuation
(golem-driver ADR 0008), with the notes, sidenotes and index marks of each
line of each row, the header row first.
-}
composeTable :: UnitInput -> Maybe (Either TableRefusal (SetTable, [[[([(NoteId, [Line])], [(SrcSpan, [PartLine])], [SrcSpan])]]]))
composeTable input = case uKind u of
  UTable t
    -- counted before any cell is composed (docs/adr/0224)
    | cells > maxTableCells -> Just (Left (TooManyCells cells))
    | otherwise -> Just (first LayoutRefused (composeTableCells (unitSetEnv input) (uIndex u) (spanFile (uSpan u)) (uStyle u) (lkLang (uLook u)) t))
    where
      -- a header row of empty cells too, which is composed
      cells = length (tableHeader t) + sum (map length (tableRows t))
  _ -> Nothing
  where
    u = uoUnit (uiOwn input)

{- | The most cells of a table set in PDF, the header row's included
(docs/adr/0224, G07108).
-}
maxTableCells :: Int
maxTableCells = 100000

{- | A composed table evaluated, so that the work is done where it is run
(docs/adr ADR 0299), without turning it into a string: the refusal, or the
widths of the columns, the heights in grid lines, and every line of every
cell with the alignments of its lines, each to weak head normal form, as
'forceComposed' evaluates the lines of a paragraph. A line's fields are
strict, so its line breaking is done.
-}
forceTable :: Either TableRefusal (SetTable, a) -> IO (Either TableRefusal (SetTable, a))
forceTable r = evaluate (either refusal (table . fst) r) >> pure r
  where
    refusal = \case
      TooManyCells n -> n `seq` ()
      LayoutRefused es -> spine es
    table st = spine (stWidths st) `seq` stHeaderLines st `seq` spine (stRowLines st) `seq` foldr cell () (stHeader st <> concat (stRows st))
    cell c rest = spine (scLines c) `seq` spine (scShifts c) `seq` rest
    -- every element to weak head normal form
    spine :: [b] -> ()
    spine = foldr seq ()

composeTableCells :: SetEnv -> UnitId -> FileId -> Style -> Maybe Text -> Table -> Either [TableError] (SetTable, [[[([(NoteId, [Line])], [(SrcSpan, [PartLine])], [SrcSpan])]]])
composeTableCells se i fid st lang t =
  let env = withFileExceptions se fid (tableEnv se st lang t)
      h = tableHeader t
      rows = tableRows t
      -- no break between the last two Japanese characters of a cell (golem-driver ADR 0037); each cell its place (docs/adr ADR 0183)
      cellOf r c is = first keepLastTwo (composeInlines env {ceSite = cellSite i r c} is)
      hCells = zipWith (cellOf 0) [0 ..] h
      rCells = [zipWith (cellOf r) [0 ..] row | (r, row) <- zip [1 ..] rows]
      -- the notes, sidenotes and index marks of each line of each cell (root ADR 0636: a cell may run into the rows below)
      rowAttached cells setCells =
        [ [(Map.findWithDefault [] k ns, Map.findWithDefault [] k sn, Map.findWithDefault [] k ms) | k <- [0 .. length (scLines sc) - 1]]
        | ((items, anchors), sc) <- zip cells setCells,
          let (ns, sn, ms) = anchoredByLine se st items anchors (scLines sc)
        ]
      {- a header row of empty cells: a table without a header row
      (golem-driver ADR 0031) -}
      blank = \case
        Box _ c -> T.all isSpace (bcText c)
        _ -> True
      header = if all (all blank . fst) hCells then [] else hCells
      -- the spans of the joined cells, the header row first when it is set (root ADR 0636)
      spans = case tableSpans h rows of
        Right (hs, bs) | any (any (/= CellOrigin 1 1)) (hs : bs) -> [hs | not (null header)] <> bs
        _ -> []
      -- the line less half a gap at each edge with a rule, the columns from half a gap after frame-start (root ADR 0526)
      (_, shift, measure) = tableFrame se st t
      shifted c = c {scOffset = scOffset c + shift}
   in -- the gap between columns: one character of the cells (docs/adr/0262)
      case layoutTable (adjustedParams st (Just (tableCellStyle t)) (seParams se)) measure (tableCellSize se st t) (tableWidths t) (tableAligns t) spans (map fst header) (map (map fst) rCells) of
        Left e -> Left e
        Right set0 ->
          let set = set0 {stHeader = map shifted (stHeader set0), stRows = map (map shifted) (stRows set0)}
           in Right (set, rowAttached header (stHeader set) : zipWith rowAttached rCells (stRows set))

{- | The caption of a table (docs/adr/0262): the table number, the
separator of the language of the book (golem-driver ADR 0042) and the
caption, set as the caption of a code block over the measure.
-}
tableCaptionOf :: SetEnv -> Unit -> Table -> CodeCaption
tableCaptionOf se u t = captionLinesOf se u 0 (Map.lookup (uSpan u) (brTables (seRefs se))) (tableCaption t)

{- | The caption of a code block: the listing number, the separator of the
language of the book (golem-driver ADR 0042) and the caption, set as the
caption of a figure over the width of the block (golem-driver ADR 0023).
-}
codeCaptionOf :: SetEnv -> Unit -> Sp -> Code -> CodeCaption
codeCaptionOf se u lead code = captionLinesOf se u lead (Map.lookup (uSpan u) (brListings (seRefs se))) (codeCaption code)

-- | A caption of a code block or a table: its number, if any, and its inlines, over the measure less the lead.
captionLinesOf :: SetEnv -> Unit -> Sp -> Maybe Text -> Maybe [Inline] -> CodeCaption
captionLinesOf se u lead number = \case
  Nothing -> CodeCaption [] fs pitch 0 []
  Just is ->
    let style = biStyle (seBook se)
        captionInlines = bookNumberedTitle (biTitles (seBook se)) Nothing (biLanguage (seBook se)) (uSpan u) number is
        (_, cs) = paraFace (uStyle u) (biGeom (seBook se)) "caption"
        captionParams = (adjustedParams style (Just "caption") (seParams se)) {pEmergencyStretch = dimToSp cs (compEmergencyStretch (stComposition style))}
        captionAnchors = snd (composeInlines (captionEnv se u) captionInlines)
        -- a paragraph of caption over the measure less the lead (docs/adr/0367)
        -- in the style of the file of the caption (docs/adr/0389)
        ls = partLines (uStyle u) (biGeom (seBook se)) "caption" (seMeasure (forUnit se u) - lead) (\_ width xs -> map flattenLine (brLines (breakParagraph captionParams width (fst (composeInlines (captionEnv se u) xs))))) [captionInlines]
        cb = headingBlock fs pitch cs (partRows ls) 1
        attached = unitAttached se u captionAnchors
        notes = [(key, body) | (_, key, body) <- attachedNotes attached]
        lineOf = lineIndexOfItems [] (map ptLine ls)
        sidenotes = [(ptRow row, sp, body) | (i, sp, body) <- attachedSidenotes attached, Just row <- [listToMaybe (drop (lineOf i) ls)]]
        spanRows = if null ls then 0 else hbSpan cb
        marks = map snd (attachedMarks attached)
     in if not (null sidenotes)
          then CodeCaptionSidenotes ls cs (hbPitch cb) spanRows marks notes sidenotes
          else if null notes then CodeCaption ls cs (hbPitch cb) spanRows marks else CodeCaptionNotes ls cs (hbPitch cb) spanRows marks notes
  where
    fs = pgFontSize (biGeom (seBook se))
    pitch = pgLinePitch (biGeom (seBook se))

-- | The code block of a unit, set line by line (golem-driver ADR 0017): how far it starts from the line start, and its code.
codeBlockOfUnit :: UnitInput -> Maybe SetCode
codeBlockOfUnit input = case uKind u of
  UCode lead code -> Just (codeBlockOf (seSourceAt se) geom (biFonts (seBook se)) (seMeasure se) (length (pgLineGrid geom)) u lead code (codeCaptionOf se u lead code))
  _ -> Nothing
  where
    u = uoUnit (uiOwn input)
    se = unitSetEnv input
    geom = biGeom (seBook se)

-- | G07027: the text of a list item leaves 8 characters of the type area (golem-driver ADR 0013).
listTooDeep :: SrcSpan -> Diagnostic
listTooDeep sp = diagnostic "G07027" Error sp "リストの入れ子が深く、項目の本文の行長が足りません。行長を本文の文字の大きさの 8 字分以上残してください"

-- | G07027 for each paragraph and term in lists too deep for the measure.
deepListErrors :: SetEnv -> Map Int Sp -> [(UnitId, Unit)] -> [Diagnostic]
deepListErrors se widths units =
  nub
    [ listTooDeep (uSpan u)
    | (_, u) <- units,
      not (null (uLists u)),
      case uKind u of
        UPara _ -> True
        UTerm _ -> True
        _ -> False,
      seMeasure (forUnit se u) - listsOuter widths u < 8 * pgFontSize (biGeom (seBook se))
    ]

{- | Sets a code block of a unit that starts @lead@ from the line start in
a column of @measure@ and @capacity@ grid lines (golem-driver ADR 0017):
each line as 'layoutCodeLine' wraps it, from the clusters of shaping in
the role of the paragraph style code, spaces of its Latin face.

Inside the padding, the columns of the line numbers and of the diff marks
come before the code; the file name is a row of its own; the callouts
are lined up after the longest line that has one when they fit; the wrap
mark ends the rows that continue; the tokens of [code.colors] are in
their swatches (golem-driver ADR 0023).
-}
codeBlockOf :: (SrcSpan -> Text -> Int -> Int) -> PageGeometry -> LoadedFonts -> Sp -> Int -> Unit -> Sp -> Code -> CodeCaption -> SetCode
codeBlockOf atSource geom fonts measure capacity u lead code caption =
  let lk = uLook u
      size = lkSize lk
      vertical = pgVertical geom
      st = uStyle u
      cs = stCode st
      toSp = L.zwToSp size
      -- the shaping of each side: Latin, or Japanese ('漢')
      side latin = shapingForFonts fonts vertical lk (if latin then 'a' else '\x6F22')
      shape latin r =
        let gs = lfShape fonts (side latin) r
            starts = Set.toAscList (Set.fromList (map shCluster gs))
            ends = drop 1 starts <> [T.length r]
         in [(T.take (e - c) (T.drop c r), sum [toSp (shAdvance x) | x <- gs, shCluster x == c]) | (c, e) <- zip starts ends]
      s = toSp (lfAdvance fonts (side True) ' ')
      pad = codePadding st size
      -- Keep a selected grapheme in one code atom when the usual script
      -- runs would divide it. Selected emoji are upright in vertical code.
      atomsForTokens
        | Just matches <- unicodeFontMatcher fonts =
            let singleAtom t = case codeAtoms shape t of
                  [AGlyph token _ _ _] -> token == t
                  _ -> False
                keepWhole t = matches lk t && (isEmojiCluster t || (T.length t > 1 && not (singleAtom t)))
                atom color t
                  | [_] <- graphemeClusters t,
                    keepWhole t,
                    Just (c, _) <- T.uncons t =
                      let ordinary = shapingForFonts fonts vertical lk c
                          emoji = isEmojiCluster t
                          shaping = if emoji then ordinary {shVertical = vertical} else ordinary
                       in [AGlyph t (toSp (lfWordAdvance fonts shaping t)) (not emoji && isLatinClass (lookClass lk c)) color]
                  | otherwise = codeAtomsColored shape [(color, t)]
             in concatMap (\(color, t) -> concatMap (atom color) (unicodeFontUnits keepWhole (: []) t))
        | otherwise = codeAtomsColored shape
      -- a text on one row, from 0, and its width
      oneRow t = concatMap crPieces (take 1 (layoutCodeLine s (10 ^ (12 :: Int)) (atomsForTokens [(Nothing, t)])))
      endOf ps = case reverse ps of
        (p : _) -> cpOffset p + cpWidth p
        [] -> 0
      widthOf = endOf . oneRow
      ls = case codeLines code of
        [] -> [CodeLine "" (Just 1) Nothing False [] Nothing]
        xs -> xs
      numbered = fromMaybe (cdLineNumbers cs) (codeNumbers code)
      numberWidth = maximum (0 : [widthOf (T.pack (show n)) | numbered, Just n <- map clNumber ls])
      numberColumn = if numbered then numberWidth + 2 * s else 0
      diffColumn = if codeDiff code then 2 * s else 0
      codeStart = numberColumn + diffColumn
      -- the code column, and the measure the lines wrap at: less the wrap mark
      full = measure - lead - 2 * pad - codeStart
      wrapMark = cdWrapMark cs
      avail = full - (if T.null wrapMark then 0 else widthOf wrapMark)
      swatchOf name = do
        pdfSwatch st name
      -- the tokens of each line in their swatches; the colour of the text without [code.colors]
      tokens = case codeLang code >>= languageOf of
        Just language
          | not (Map.null (cdColors cs)),
            tls <- tokenize language (T.intercalate "\n" (map clText ls)),
            length tls == length ls ->
              [[(kind >>= (`Map.lookup` cdColors cs) . kindName, t) | Token kind t <- tl] | tl <- tls]
        _ -> [[(Nothing, clText l)] | l <- ls]
      atomsOf = map atomsForTokens tokens
      laid = map (layoutCodeLine s avail) atomsOf
      marksOf ns = oneRow (T.intercalate " " (map circled ns))
      -- the callouts: at one column when every line fits them, else after each line
      withMarks = [(rows, ns) | (rows, l) <- zip laid ls, let ns = clCallouts l, not (null ns)]
      lastEnd rows = maybe 0 (endOf . crPieces) (listToMaybe (reverse rows))
      markColumn = maximum (0 : [lastEnd rows | (rows, _) <- withMarks]) + 2 * s
      aligned = all (\(_, ns) -> markColumn + endOf (marksOf ns) <= full) withMarks
      placed atoms rows ns
        | null ns = [(r, Nothing) | r <- rows]
        | aligned = [(r, Nothing) | r <- init rows] <> [(last rows, Just markColumn)]
        | lastEnd rows + 2 * s + endOf (marksOf ns) <= full = [(r, Nothing) | r <- init rows] <> [(last rows, Just (lastEnd rows + 2 * s))]
        | otherwise = [(r, Nothing) | r <- rows] <> [(CodeRow [], Just (codeContinuation s avail atoms))]
      perLine = [placed atoms rows (clCallouts l) | (atoms, rows, l) <- zip3 atomsOf laid ls]
      wrapped = length (filter ((> 1) . length) perLine)
      tagOf latin = fromEnum (if vertical && latin then KindRotated else KindText)
      lookOf col = lk {lkColor = col}
      -- the size of the paragraph style code, at the code block (golem-cli ADR 0008)
      source = (uSource u, uSpan u)
      blockStart = spanStart (snd source)
      emptyBox off w = Box w (BoxContent "" False 0 0 (fromEnum KindText) lk 0 0 [] 0 0 source Nothing noLeaf off Nothing Nothing Nothing)
      {- pieces at offsets from the padding: (offset, text, width, Latin,
      swatch, leaf); line numbers and wrap marks are of no leaf: artifacts
      (docs/adr ADR 0183); every box of a row is at the source of its row
      (docs/adr/0218) -}
      lineOf off = lineOfSourced off . map (\(o, t, w, latin, col, leaf) -> (o, t, w, latin, col, leaf, source))
      -- each piece at the place of its characters in the source (root ADR 0663)
      lineOfSourced off pieces =
        let go _ [] = []
            go x ((o, t, w, latin, col, leaf, src) : rest) =
              [emptyBox off (o - x) | o > x]
                <> [Box w (BoxContent t False 0 0 (tagOf latin) (lookOf col) 0 0 [] 0 0 src Nothing leaf off Nothing Nothing Nothing)]
                <> go (o + w) rest
         in Line (go 0 (sortOn (\(o, _, _, _, _, _, _) -> o) pieces)) 0 (measure - lead - 2 * pad) 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
      at leaf o col t = [(o + cpOffset p, cpText p, cpWidth p, cpLatin p, col, leaf) | p <- oneRow t]
      {- the table of the origins of the text of a line written as it is
      in the source, and the indexes in the text of its glyph characters
      in order, of which the pieces of its rows are made (root ADR 0663) -}
      lineOrigins l atoms = case clSpan l of
        Just lsp | isJust (spanOrigins (verbatimOrigins lsp (clText l))) -> Just (verbatimOrigins lsp (clText l), glyphIndexes atoms)
        _ -> Nothing
      glyphIndexes = go 0
        where
          go _ [] = []
          go i (a : rest) = case a of
            AGlyph t _ _ _ -> [i .. i + T.length t - 1] <> go (i + T.length t) rest
            _ -> go (i + 1) rest
      pieceSource l origins from t = case origins of
        Just (verbatim, indexes) ->
          let mine = take (T.length t) (drop from indexes)
           in second (withOrigins (concat [fromMaybe [] (spanOrigins (sliceOrigins verbatim (clText l) k (k + 1))) | k <- mine])) source
        Nothing -> source
      rowLeaf j = Leaf (codeRowSite (uIndex u) j) 0
      lineNumberColor = cdLineNumberColor cs
      rowLine j l origins n off (i, (row, markAt), from) =
        lineOfSourced
          off
          ( map
              (\(o, t, w, latin, col, leaf) -> (o, t, w, latin, col, leaf, source))
              ( concat [at noLeaf (numberWidth - widthOf num) lineNumberColor num | i == 0, numbered, Just k <- [clNumber l], let num = T.pack (show k)]
                  <> concat [at (rowLeaf j) numberColumn Nothing m | i == 0, Just m <- [diffMark (clDiff l)]]
                  <> concat [at noLeaf (codeStart + avail) lineNumberColor wrapMark | i < n - 1, not (T.null wrapMark)]
                  <> [(codeStart + o + cpOffset p, cpText p, cpWidth p, cpLatin p, Nothing, rowLeaf j) | Just o <- [markAt], p <- marksOf (clCallouts l)]
              )
              <> [(codeStart + cpOffset p, cpText p, cpWidth p, cpLatin p, cpColor p, rowLeaf j, pieceSource l origins k (cpText p)) | (p, k) <- zip (crPieces row) (scanl (+) from (map (T.length . cpText) (crPieces row)))]
          )
      diffMark = \case
        Just DiffAdded -> Just "+"
        Just DiffRemoved -> Just "-"
        _ -> Nothing
      fileRows = [lineOf blockStart (at (Leaf (codeFileSite (uIndex u)) 0) codeStart Nothing f) | Just f <- [codeFile code]]
      codeRows = concat [zipWith4 (\i a r from -> rowLine j l (lineOrigins l atoms) (length rs) a (i, r, from)) [0 :: Int ..] (rowSources l atoms rs) rs (scanl (+) 0 [sum (map (T.length . cpText) (crPieces r)) | (r, _) <- rs]) | (j, (l, atoms, rs)) <- zip [0 ..] (zip3 ls atomsOf perLine)]
      {- where each row of a line starts in the source (docs/adr/0218): the
      first character of its text, the start of the line when it is empty,
      the block when the line is not in the source (@listing, Emet) -}
      rowSources l atoms rs = case clSpan l of
        Nothing -> map (const blockStart) rs
        Just lsp
          | T.null (clText l) -> map (const (spanStart lsp)) rs
          | otherwise ->
              let t = clText l
                  find = atSource lsp t
                  lastAt = find (T.length t - 1) + BS.length (TE.encodeUtf8 (T.takeEnd 1 t))
                  offAt i = if i < T.length t then find i else lastAt
                  ok o = if o < 0 then blockStart else o
               in map (ok . offAt) (codeRowStarts atoms [r | (r, _) <- rs])
      -- the bands of the highlight (K 15% by default) and of the diff
      bandOf l
        | clHighlight l = Just (fromMaybe (P.Swatch 0 0 0 15) (cdHighlight cs >>= swatchOf))
        | clDiff l == Just DiffAdded = cdAdded cs >>= swatchOf
        | clDiff l == Just DiffRemoved = cdRemoved cs >>= swatchOf
        | otherwise = Nothing
      firsts = scanl (+) (length fileRows) (map length perLine)
      bands = [(r0, length rs, sw) | (l, rs, r0) <- zip3 ls perLine firsts, Just sw <- [bandOf l]]
      continued = cdContinued cs
      continuedLine = if T.null continued then Nothing else Just (lineOf blockStart (at noLeaf (codeStart + full - widthOf continued) Nothing continued))
      g = codeGeometry (pgFontSize geom) (pgLinePitch geom) size pad
      codeStyle = paraStyle st (Just "code")
      background = join (codeStyle >>= psBackground) >>= swatchOf
      borderWidth = dimToSp size (fromMaybe (Abs 16384) (codeStyle >>= psBorderWidth))
      border = do
        sw <- join (codeStyle >>= psBorder) >>= swatchOf
        pure (sw, borderWidth)
      errs =
        [diagnostic "G07043" Error (uSpan u) "コードブロックの行長が足りません" | avail < 8 * size]
          <> [diagnostic "G07162" Error (uSpan u) "コードブロックの一行が一ページに収まりません" | codeSpan g (if isJust continuedLine then 2 else 1) > capacity]
      blockRows = fileRows <> codeRows
   in SetCode
        { cbRows = blockRows,
          cbSize = size,
          cbIndent = lead + pad,
          cbInfo =
            CodeInfo
              { ciGeometry = g,
                ciStart = lead,
                ciBackground = background,
                ciFirst = 0,
                ciRows = length blockRows,
                ciCaption = ccLines caption,
                ciCaptionSize = ccSize caption,
                ciCaptionPitch = ccPitch caption,
                ciCaptionSpan = ccSpan caption,
                ciCaptionSidenotes = captionSidenotes caption,
                ciContinued = continuedLine,
                ciBands = bands,
                ciBorder = border,
                ciBorderStyle = borderStyleAt borderWidth (fromMaybe RuleSolid (codeStyle >>= psBorderStyle)),
                ciBorderSides = fromMaybe [minBound .. maxBound] (codeStyle >>= psBorderSides),
                ciRadius = maybe 0 (dimToSp size) (codeStyle >>= psBorderRadius),
                ciIndent = lead + pad,
                ciSize = size
              },
          cbFirstRows = length fileRows + 1,
          cbMarks = ccMarks caption,
          cbNotes = captionFootnotes caption,
          cbErrors = take 1 errs,
          cbNotices = [notice "G07030" (uSpan u) ("コードの行を折り返しました（" <> T.pack (show wrapped) <> " 行）") | wrapped > 0]
        }

{- | The index in the text of a line of code of the first character of
each of its rows (docs/adr/0218): a row after the first starts at the
glyph after those of the rows before it, since 'layoutCodeLine' starts a
row at a glyph only; a row without glyphs after them (the callouts on a
row of their own) at the end of the text.
-}
codeRowStarts :: [CodeAtom] -> [CodeRow] -> [Int]
codeRowStarts atoms rows = zipWith startOf [0 :: Int ..] (scanl (+) 0 (map glyphs rows))
  where
    glyphs = sum . map (T.length . cpText) . crPieces
    total = sum [atomLength a | a <- atoms]
    atomLength = \case
      AGlyph t _ _ _ -> T.length t
      _ -> 1
    -- the index of each glyph atom and the glyph characters before it
    glyphAt = go 0 0 atoms
      where
        go _ _ [] = []
        go i g (a : rest) = case a of
          AGlyph t _ _ _ -> (g, i) : go (i + T.length t) (g + T.length t) rest
          _ -> go (i + 1) g rest
    startOf 0 _ = 0
    startOf _ g = maybe total snd (listToMaybe [x | x@(g', _) <- glyphAt, g' == g])

{- | The width and the height of a figure, by which its size is worked out:
the pixels of an image, the crop box of a PDF figure after its rotation
(golem-pdf ADR 0008). Never zero.
-}
figureProportions :: P.FigureContent -> (Rational, Rational)
figureProportions = \case
  P.RasterFigure img -> (fromIntegral (max 1 (P.imgWidth img)), fromIntegral (max 1 (P.imgHeight img)))
  P.VectorFigure ip -> let (w, h) = P.ipSize ip in (max (1 / 65536) w, max (1 / 65536) h)
  P.SvgFigure d -> let (w, h) = P.drSize d in (max (1 / 65536) w, max (1 / 65536) h)

-- | The width and the height of the image of a figure, by which it covers a page (root ADR 0509).
pageFigureSize :: P.FigureContent -> (Rational, Rational)
pageFigureSize = figureProportions

{- | The size of a figure that does not wrap (golem-driver ADR 0034): along
and across the lines and whether it was fitted. It takes the measure
@along0@ unless it is then deeper than the grid lines of the column, @l@
lines of pitch @p@ for the body size @fs@, leave it: those the caption
takes, or the depth of the column without one. A deeper figure is made
that deep, keeping its proportions (@ratio@ across for each along).
-}
fitFigure :: Rational -> Sp -> Int -> Sp -> Sp -> Maybe Int -> (Sp, Sp, Bool)
fitFigure ratio along0 l p fs captionSpan =
  let room = case captionSpan of
        Just s -> fromIntegral (l - s) * p
        Nothing -> fromIntegral (l - 1) * p + fs
      (along, across) = fitAcross ratio along0 room
   in (along, across, along /= along0)

{- | The items of a cell without a break between its last two boxes when
both are one Japanese character (golem-driver ADR 0037): a penalty
between them becomes infinite, and a glue gets an infinite penalty
before it, as the line start rule does (golem-layout ADR 0002).
-}
keepLastTwo :: [Item] -> [Item]
keepLastTwo items = case reverse boxes of
  (lastIx : prevIx : _)
    | lastIx `elem` jaBoxes && prevIx `elem` jaBoxes ->
        let (before, rest) = splitAt (prevIx + 1) items
            (between, after) = splitAt (lastIx - prevIx - 1) rest
         in before <> concatMap hold between <> after
  _ -> items
  where
    boxes = [i | (i, Box {}) <- zip [0 :: Int ..] items]
    jaBoxes = [i | (i, Box _ c) <- zip [0 :: Int ..] items, japanese c]
    japanese c = case T.unpack (bcText c) of
      [ch] -> boxKind c `elem` [KindText, KindPunctuation, KindKenten] && not (isLatinClass (lookClass (bcLook c) ch))
      _ -> False
    hold = \case
      Penalty w p h | p < infPenalty -> [Penalty w infPenalty h]
      g@Glue {} -> [Penalty 0 infPenalty NoHyphen, g]
      x -> [x]

{- | The figures, read once by file and page; why one cannot be placed
(golem-pdf ADR 0008). The format follows the extension, as golem-eval
checked it: a PDF page, an SVG drawing (golem-pdf ADR 0009), or a PNG or
JPEG image. For print, [figures] color of a swatch of plates paints the
figures of one colour on its plates; those that kept their colours are the
second result (root ADR 0837).
-}
loadFigures :: Bool -> PdfInput -> IO (Map (Text, Int) (Either Unplaced P.FigureContent), Set.Set (Text, Int))
loadFigures printed inp = do
  loaded <- mapM loadOne (figureKeys inp)
  pure (Map.fromList [(k, fst <$> content) | (k, content) <- loaded], Set.fromList [k | (k, Right (_, True)) <- loaded])
  where
    -- each figure with whether it kept its colours under a tint of plates
    tint = if printed then figureTint (piStyle inp) else Process <$> figureColor (piStyle inp)
    kept = (,False)
    loadOne k@(s, page)
      | isTikzSource s = pure (k, Right (kept (P.SvgFigure (P.Drawing (1, 1) [] []))))
      | otherwise = case Map.lookup s (bookDrawings (piBook inp)) of
          Just drawing -> pure (k, Right (kept (P.SvgFigure (layoutDrawing drawing))))
          Nothing -> do
            bytes <- figureBytes inp s
            (k,) <$> decode s page bytes

    decode s page bytes =
      if
        | ".pdf" `T.isSuffixOf` T.toLower s -> case P.importPage page bytes of
            Left P.Encrypted -> pure (Left EncryptedPdf)
            Left (P.NoSuchPage requested count) -> pure (Left (MissingPdfPage requested count))
            Left (P.ContentTooLarge _) -> pure (Left ContentTooLarge)
            Left (P.StreamNumberTooLarge k) -> pure (Left (StreamNumberTooLarge k))
            Left e
              | unsupportedPdf e -> pure (Left (UnsupportedPdf (P.importErrorText e)))
              | otherwise -> pure (Left (Unplaced (P.importErrorText e)))
            Right ip -> recolorPdf (P.VectorFigure ip) ip
        | ".svg" `T.isSuffixOf` T.toLower s -> case S.readSvg bytes of
            -- a figure Golem cannot read is G08010, G08137 or G08011 with a colour too;
            -- G08113 is only for one it reads and cannot recolour (root ADR 0547)
            Left (S.SvgMalformed why) -> pure (Left (Unplaced why))
            Left (S.SvgBadSize why) -> pure (Left (UnsizedSvg why))
            Left (S.SvgUnsupported us) -> pure (Left (UnsupportedSvg us))
            Right svg ->
              let drawing = svgDrawing svg
               in recolorPdf (P.SvgFigure drawing) (drawingImportedPage drawing)
        | otherwise -> case P.readImage bytes of
            Left why -> pure (Left (Unplaced (T.pack why)))
            Right image -> case tint of
              Nothing -> pure (Right (kept (P.RasterFigure image)))
              Just wanted -> do
                analysis <- safeAnalyzeRaster wanted image
                pure $ case (analysis, wanted) of
                  (Left why, _) -> Left (ColorConversion why)
                  (Right RasterAnalysis {raImage = Nothing}, Plates _) -> Right (P.RasterFigure image, True)
                  -- an image without a transparent pixel needs no soft mask, which plates cannot have (root ADR 0837)
                  (Right RasterAnalysis {raImage = Just plated}, Plates inks)
                    | seeThrough image -> Left (Unplated (plateNames inks) "画素の不透明度")
                    | otherwise -> Right (kept (P.RasterFigure plated {P.imgAlpha = Nothing}))
                  (Right result, _) -> Right (kept (P.RasterFigure (fromMaybe image (raImage result))))

    plateNames inks = [name | (name, _, _) <- D.piPlates inks]

    -- the features of a PDF Golem does not import (G08123, root ADR 0547)
    unsupportedPdf = \case
      P.UnsupportedFilter _ -> True
      P.FontNotEmbedded _ -> True
      P.SpotColor -> True
      P.RgbInlineImage -> True
      P.OptionalContent -> True
      P.UnsupportedUserUnit -> True
      _ -> False

    recolorPdf original page = case tint of
      Just (Process swatch) -> fmap (kept . maybe original P.VectorFigure) <$> recolorPageIn swatch page
      Just (Plates inks) -> do
        changed <- guardColorConversion (\case PlatesUnused -> (); PlatesUnfit why -> T.length why `seq` (); OnPlates plated -> forceImportedPage plated) (plateImportedPage inks page)
        pure $ case changed of
          Left why -> Left (ColorConversion why)
          Right PlatesUnused -> Right (original, True)
          Right (PlatesUnfit why) -> Left (Unplated (plateNames inks) why)
          Right (OnPlates plated) -> Right (kept (P.VectorFigure plated {P.ipBeforePlates = Just (page, inksSwatch inks)}))
      _ -> pure (Right (kept original))

-- | The plates of a figure as a swatch; a colour space of plates is all it names.
inksSwatch :: D.PrintInks -> P.Swatch
inksSwatch (D.PrintInks plates stroke fill mode) = P.PrintSwatch (0, 0, 0, 0) [(P.SpotInk name alternate, amount) | (name, alternate, amount) <- plates] (P.Overprint stroke fill mode)

-- | A page in the process colour of a swatch; nothing when its colours do not change.
recolorPageIn :: Cmyk -> P.ImportedPage -> IO (Either Unplaced (Maybe P.ImportedPage))
recolorPageIn swatch page = first ColorConversion <$> guardColorConversion (maybe () forceImportedPage) (recolorImportedPage swatch (analyzeRaster swatch) page)

-- | Read each original file once, even when more than one of its pages is used.
loadFigureSources :: PdfInput -> IO (Map Text BS.ByteString)
loadFigureSources inp = Map.fromList <$> mapM (\source -> (source,) <$> figureBytes inp source) files
  where
    files = filter (\s -> Map.notMember s (bookDrawings (piBook inp)) && not (isTikzSource s)) (nub (map fst (figureKeys inp)))

figureBytes :: PdfInput -> Text -> IO BS.ByteString
figureBytes inp source =
  let path = T.unpack source
   in maybe (filesRead (piFiles inp) (fromRight path (normalizeRelative path))) pure (Map.lookup source (bookImages (piBook inp)))

{- | The figures of the PDF for the screen whose colours [figures] color
changes as HTML changes them (root ADR 0445), by file and page: an SVG
figure recoloured in sRGB as the SVG of HTML, a PNG or JPEG figure as the
pixels of the PNG of HTML, its alpha with them. PDF figures, and a figure
whose colours do not change or cannot be read, are not here: the PDF for
the screen keeps those of the PDF for print. With a swatch of plates the PDF
figures are here too, in its process colour (root ADR 0837).
-}
loadScreenFigures :: PdfInput -> IO (Map (Text, Int) P.FigureContent)
loadScreenFigures inp = do
  recolored <- case figureColor (piStyle inp) of
    Nothing -> pure []
    Just swatch -> catMaybes <$> mapM (\k -> fmap (k,) <$> loadOne swatch k) files
  pure (Map.fromList (native <> recolored))
  where
    drawings = bookDrawings (piBook inp)
    native = [((s, page), P.SvgFigure (P.screenDrawing (layoutDrawing drawing))) | (s, page) <- figureKeys inp, Just drawing <- [Map.lookup s drawings]]
    files = filter (\k -> Map.notMember (fst k) drawings && not (isTikzSource (fst k))) (figureKeys inp)
    loadOne swatch (s, page) = do
      let path = T.unpack s
          lower = T.toLower s
      bytes <- maybe (filesRead (piFiles inp) (fromRight path (normalizeRelative path))) pure (Map.lookup s (bookImages (piBook inp)))
      if
        | ".pdf" `T.isSuffixOf` lower -> case (figureTint (piStyle inp), P.importPage page bytes) of
            (Just (Plates _), Right ip) -> either (const Nothing) (Just . maybe (P.VectorFigure ip) P.VectorFigure) <$> recolorPageIn swatch ip
            _ -> pure Nothing
        | ".svg" `T.isSuffixOf` lower -> pure $ case S.readSvg bytes of
            Right svg -> Just (recolorFigure swatch (P.SvgFigure (svgDrawing svg)))
            Left _ -> Nothing
        | otherwise -> do
            recolored <- safeRecolorRasterBytes swatch bytes
            pure $ case recolored of
              Right (Just (_, png)) -> either (const Nothing) (Just . P.RasterFigure) (P.readImage png)
              _ -> Nothing

{- | The files and pages of the figures of a book and of the images of the
frames of style.toml (root ADR 0527), each once: the image of a frame of
style.toml is its file at page 1.
-}
figureKeys :: PdfInput -> [(Text, Int)]
figureKeys inp = nub ([figureKey f | (_, f) <- figureBlocks (piBook inp)] <> [(path, 1) | (_, path) <- frameImageFiles inp])

{- | The image files of the frames of style.toml (root ADR 0527), each with
the span of its value of image, in the order of the names of the frames.
-}
frameImageFiles :: PdfInput -> [(SrcSpan, Text)]
frameImageFiles inp =
  [ (fromMaybe (mkSpan (piStyleFile inp) 0 0) (manifestValueSpan (piStyleFile inp) (piStyleText inp) ["frames", name, "image"]), path)
  | (name, f) <- Map.toList (stFrames (piStyle inp)),
    Just path <- [frImage f]
  ]

{- | The resolutions of the PNG and JPEG images of the frames (root ADR
0527), in pixels per inch across and down, by file: of the figures of the
@frame and of the images of the frames of style.toml, those that have
one ('P.imageResolution').
-}
loadResolutions :: PdfInput -> IO (Map Text (Rational, Rational))
loadResolutions inp = do
  let raster s = Map.notMember s (bookDrawings (piBook inp)) && not (isTikzSource s) && not (any (`T.isSuffixOf` T.toLower s) [".pdf", ".svg"])
      sources = nub (filter raster ([src | (_, f) <- figureBlocks (piBook inp), f `elem` framed, Just src <- [figureFileSource (figSource f)]] <> map snd (frameImageFiles inp)))
  pairs <- mapM (\s -> (s,) . P.imageResolution <$> maybe (filesRead (piFiles inp) (fromRight (T.unpack s) (normalizeRelative (T.unpack s)))) pure (Map.lookup s (bookImages (piBook inp)))) sources
  pure (Map.fromList [(s, r) | (s, Just r) <- pairs])
  where
    framed = [f | Document _ bs <- bookDocs (piBook inp), Block _ _ _ (FrameBlock _ held) <- frameBlocksOf bs, Block _ _ _ (FigureBlock f) <- held]
    frameBlocksOf = concatMap $ \b -> case blockBody b of
      FrameBlock {} -> [b]
      BulletList items -> frameBlocksOf (concatMap itemBlocks items)
      OrderedList items -> frameBlocksOf (concatMap itemBlocks items)
      DefList gs -> frameBlocksOf (concat (concatMap dgDefs gs))
      TocBlock _ held -> frameBlocksOf (toList held)
      _ -> []

-- | The @figure blocks of a book, and those of its frames (root ADR 0527), with their spans.
figureBlocks :: Book -> [(SrcSpan, Figure)]
figureBlocks = map (\(_, sp, f) -> (sp, f)) . figuresWithContext

figuresWithContext :: Book -> [(Bool, SrcSpan, Figure)]
figuresWithContext book = concat [concatMap (collect False) bs | Document _ bs <- bookDocs book]
  where
    collect underFigureFrame (Block sp _ _ body) = case body of
      FigureBlock figure -> [(underFigureFrame, sp, figure)]
      FrameBlock _ bs -> concatMap (collect True) bs
      BulletList items -> concatMap (concatMap (collect underFigureFrame) . itemBlocks) items
      OrderedList items -> concatMap (concatMap (collect underFigureFrame) . itemBlocks) items
      DefList groups -> concatMap (concatMap (concatMap (collect underFigureFrame)) . dgDefs) groups
      TocBlock _ held -> concatMap (collect underFigureFrame) held
      _ -> []

-- | Check the source bound from its header, before loadFigures inflates PNG samples.
halftoneSourceDiagnostics :: PdfInput -> Map Text BS.ByteString -> [Diagnostic]
halftoneSourceDiagnostics inp sources =
  [ halftoneError sp reason
  | (framed, sp, figure) <- figuresWithContext (piBook inp),
    isJust (fpHalftone (figPlacement figure)),
    Just source <- [figureFileSource (figSource figure)],
    Left reason <- [check framed source]
  ]
  where
    check framed source
      | framed = Left "フレームで切り抜く図版は網点に変換できません"
      | isJust (stFigureColor (piStyle inp)) = Left "スウォッチによる図版の色の置き換えとハーフトーンは一緒に指定できません"
      | otherwise = do
          bytes <- maybe (Left "元画像を読み込めません") Right (Map.lookup source sources)
          (w, h) <- first T.pack (P.imageDimensions bytes)
          if w > 0 && h > 0 && toInteger w * toInteger h <= halftonePixelLimit
            then Right ()
            else Left "元画像は 2^24 画素以下の正の寸法で指定します"

{- | Each print image is screened at its settled physical size. The original
pixels still belong to the layout and feed the resolution checks.
-}
halftonePlacements :: PageGeometry -> Style -> Maybe P.PdfX -> PdfLayout -> IO (Either [Diagnostic] (Map Int P.ImageData, [Diagnostic]))
halftonePlacements geom style intent layout = do
  results <- traverse convert requested
  case lefts results of
    [] -> pure (Right (Map.fromList [(i, img) | Right (i, img, _) <- results], concat [ds | Right (_, _, ds) <- results]))
    errors -> pure (Left (nub errors))
  where
    presets = Map.fromList [(i, (sp, name)) | (i, Unit {uKind = UFigure f, uSpan = sp}) <- plUnits layout, Just name <- [fpHalftone (figPlacement f)]]
    requested = [(i, pf, sp, n) | (i, pf) <- Map.toAscList (plFigures layout), Just (sp, n) <- [Map.lookup (pfUnit pf) presets]]
    convert (i, pf, sp, name) = case (dimensions pf, Map.lookup name (stHalftones style), pfContent pf) of
      (Left why, _, _) -> pure (Left (halftoneError sp why))
      (_, Nothing, _) -> pure (Left (halftoneError sp ("設定がありません: " <> name)))
      (Right size, Just preset, P.RasterFigure image) -> do
        result <- halftoneImage (P.pxProfile <$> intent) preset size image
        pure (first (halftoneError sp) ((\(img, moire) -> (i, img, [moireNotice sp name m | Just m <- [moire]])) <$> result))
      _ -> pure (Left (halftoneError sp "灰色の PNG、灰色の JPEG、CMYK の JPEG が使えます"))
    dimensions pf
      | isJust (pfTurn pf) || pfSplit pf /= 1 = Left unsupported
      | Just p <- pfPageFigure pf =
          let (pw, ph) = pgPageSize geom
              bleed = maybe 0 pageBleed (stPage style)
              (image, clip) = pageFigureRects (q pw, q ph) (q bleed) (pgfExtent p) (pgfSpread p) True (pageFigureSize (pfContent pf))
              (_, _, w, h) = image
           in if not (pgfSpread p) && image == clip then Right (Sp (ceiling w), Sp (ceiling h)) else Left unsupported
      | pgVertical geom = Right (pfAcross pf, pfAlong pf)
      | otherwise = Right (pfAlong pf, pfAcross pf)
    q = fromInteger . unSp
    unsupported = "回転せず切り抜かない一ページ内の図版だけを網点に変換できます"

{- | G08010: a figure that cannot be placed in the PDF; G08011: an SVG figure
with things outside the subset, G08016: with markers in a cycle, G08017: with
markers nested too deep, G08101: with markers that draw too many segments,
each that applies in this order; G08015: a PDF figure whose page content
joined is over 256 MiB; G08020: a PDF figure whose page names twice a
stream numbered over 2^31 - 1; one of each per @figure (golem-pdf ADR 0008,
0009, docs/adr ADR 0051, 0054, 0084, 0259).
-}
figureDiagnostics :: PdfInput -> Map (Text, Int) (Either Unplaced P.FigureContent) -> [Diagnostic]
figureDiagnostics inp loaded =
  [ d
  | (sp, source, key) <- figurePlaces inp,
    Just (Left why) <- [Map.lookup key loaded],
    d <- case why of
      Unplaced reason -> [diagnostic "G08010" Error sp ("図版を PDF に置けません: " <> source <> "（" <> reason <> "）")]
      UnsupportedPdf reason -> [diagnostic "G08123" Error sp ("図版を PDF に置けません: " <> source <> "（" <> reason <> "）")]
      UnsizedSvg reason -> [diagnostic "G08137" Error sp ("図版を PDF に置けません: " <> source <> "（" <> reason <> "）")]
      Unplated plates reason -> [diagnostic "G08160" Error sp ("版で表せない塗りです: " <> source <> "（版 " <> T.intercalate "、" plates <> "、" <> reason <> "）。gold!50 のように、スウォッチの濃度で書きます")]
      ColorConversion reason -> [diagnostic "G08113" Error sp ("図版の色を変換できません: " <> source <> "（" <> reason <> "）")]
      EncryptedPdf -> [diagnostic "G08105" Error sp ("暗号化された PDF の図版は使えません: " <> source)]
      MissingPdfPage requested count -> [diagnostic "G08106" Error sp ("図版の PDF に " <> T.pack (show requested) <> " ページ目がありません（全 " <> T.pack (show count) <> " ページ）: " <> source)]
      UnsupportedSvg ps -> [diagnostic code Error sp message | (code, message) <- svgProblemMessages source ps]
      ContentTooLarge -> [diagnostic "G08015" Error sp ("図版の PDF のページの内容をつなぐと 256 MiB を超えます: " <> source)]
      StreamNumberTooLarge k -> [diagnostic "G08020" Error sp ("図版の PDF のページが二度以上名指すストリームのオブジェクトの番号が 2147483647 を超えます: " <> source <> "（" <> T.pack (show k) <> "）")]
  ]

{- | G08161: a figure that kept its colours though [figures] color is a swatch
of plates, one for each @figure (root ADR 0837).
-}
unplatedNotices :: PdfInput -> Set.Set (Text, Int) -> [Diagnostic]
unplatedNotices inp unchanged =
  [ diagnostic "G08161" Warning sp ("図版を [figures] の color の版で塗りませんでした。元の色のまま置きます: " <> source)
  | (sp, source, key) <- figurePlaces inp,
    Set.member key unchanged
  ]

-- | The files of the @figure blocks and of the images of the frames, with where they are written.
figurePlaces :: PdfInput -> [(SrcSpan, Text, (Text, Int))]
figurePlaces inp = [(sp, src, figureKey f) | (sp, f) <- figureBlocks (piBook inp), Just src <- [figureFileSource (figSource f)]] <> [(sp, path, (path, 1)) | (sp, path) <- frameImageFiles inp]

{- | The rectangle of a figure's image on page @page@, @slot@ below the
top of the column @ta@ (golem-driver ADR 0005, 0034). A figure turned onto a
page of its own is in the type area @ta@ turned, and its rectangle is
where it lands on the page.
-}
figureRectAt :: PageGeometry -> Int -> Rect -> Sp -> PlacedFigure -> Rect
figureRectAt geom _ ta slot pf = case pfTurn pf of
  Nothing -> imageRectAt geom (paperOf geom) ta slot pf
  Just t ->
    let (paper, area) = turnedFrame geom t ta pf
     in P.turnRect t ta (imageRectAt geom paper area slot pf)

{- | The rectangle of a figure's image from grid line @slot@ of an area
(golem-driver ADR 0005, 0034): its top (in vertical writing its right)
edge at the top of the line at that grid line; at the line start, or at
the line end for @wrap=end@. A fitted figure goes to the end of the line
whose edge is nearer the edge of the @paper@, to the start when they are
as near.
-}
imageRect :: PageGeometry -> Rect -> Rect -> Int -> PlacedFigure -> Rect
imageRect geom paper ta slot = imageRectAt geom paper ta (fromIntegral slot * pgLinePitch geom)

{- | The frame of a figure turned onto the type area @ta@ (golem-driver ADR
0034), in its own coordinates: the paper, and the area the figure and its
caption are set in. The frame is as wide as the type area is high; the
lines of the frame start at its start across the lines, or at its end
when that is nearer the edge of the paper and the figure leaves room.
-}
turnedFrame :: PageGeometry -> P.Turn -> Rect -> PlacedFigure -> (Rect, Rect)
turnedFrame geom t ta pf =
  let vertical = pgVertical geom
      turned = Rect 0 0 (rectH ta) (rectW ta)
      paper = unturnRect t ta (paperOf geom)
      depth
        | null (pfCaption pf) = pfAcross pf
        | otherwise = max (pfImageOffset pf + pfAcross pf) (pfCaptionOffset pf + fromIntegral (partRows (pfCaption pf) - 1) * pfCaptionPitch pf + pfCaptionSize pf)
      spare = max 0 ((if vertical then rectW turned else rectH turned) - depth)
      -- the end across the lines: the left of the frame in vertical text, its bottom in horizontal text
      endNearer
        | vertical = rectX turned - rectX paper < (rectX paper + rectW paper) - (rectX turned + rectW turned)
        | otherwise = rectY turned - rectY paper < (rectY paper + rectH paper) - (rectY turned + rectH turned)
      shift = if spare > 0 && endNearer then spare else 0
      area
        | vertical = turned {rectW = rectW turned - shift}
        | otherwise = turned {rectH = rectH turned - shift}
   in (paper, area)

-- | Where a rectangle of the page is in the frame of 'P.Turned': the inverse of 'P.turnRect'.
unturnRect :: P.Turn -> Rect -> Rect -> Rect
unturnRect t (Rect x y w h) (Rect px py a b) = case t of
  P.TurnedRight -> Rect (y + h - py - b) (px - x) b a
  P.TurnedLeft -> Rect (py - y) (x + w - px - a) b a

{- | The names XMP takes as dc:creator and dc:contributor: without the
printer and the binder, without roles (docs/adr ADR 0033).
-}
pdfXPeople :: Metadata -> ([Text], [Text])
pdfXPeople md = (names (mdCreators md), names (mdContributors md))
  where
    names cs = [crName c | c <- cs, inMetadata (crRole c)]

-- | The output intent; a missing profile is G08006 (golem-project ADR 0004), one outside the project G03279 (docs/adr/0421).
loadIntent :: PdfInput -> IO (Either [Diagnostic] (Maybe P.PdfX))
loadIntent inp = case stIntent (piStyle inp) of
  Nothing -> pure (Right Nothing)
  Just path -> do
    r <- filesResolve (piFiles inp) path
    case r of
      -- a path outside the project is its own cause (docs/adr/0421)
      Left e -> pure (Left [diagnostic (if e == Missing then "G08006" else "G03279") Error (mkSpan (styleFileId (piProject inp)) 0 0) (T.pack (intentMessage e <> ": " <> path))])
      Right rel -> do
        bytes <- filesRead (piFiles inp) rel
        let md = manifestMetadata (projectManifest (piProject inp))
            condition = if "JapanColor2001Coated" `T.isInfixOf` T.pack path then "JC200103" else T.pack (takeBaseName path)
            -- PDF/A on top of PDF/X-4 (docs/adr ADR 0183)
            pdfA = case tgPdfA (manifestTargets (projectManifest (piProject inp))) of
              Just PdfA2a -> Just P.PdfA2a
              Nothing -> Nothing
        pure (Right (Just (uncurry (P.PdfX bytes condition) (pdfXPeople md) pdfA)))
  where
    intentMessage = \case
      Missing -> "出力インテントの ICC プロファイルがありません"
      e -> pathErrorMessage e
