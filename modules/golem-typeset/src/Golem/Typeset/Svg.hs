{- | SVG figures for the PDF (golem-pdf ADR 0009): the drawing of
golem-svg as the drawing of golem-pdf, and the wording of G08011.
golem-pdf does not depend on golem-svg; this module joins them.
-}
module Golem.Typeset.Svg
  ( svgDrawing,
    recolorFigure,
    drawingImportedPage,
    drawingSvg,
    standaloneDrawingSvg,
    layoutDrawing,
    paintSwatch,
    Matrix6 (..),
    transformMatrix,
    standalonePath,
    figureColor,
    figureTint,
    unsupportedMessage,
    markerMessage,
    markerSegmentsMessage,
    svgProblemMessages,
  )
where

import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..), nonEmpty)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Color qualified as Color
import Golem.Doc.Drawing qualified as D
import Golem.Geometry qualified as G
import Golem.LayoutSpec (Rect (..), pathShape)
import Golem.Length qualified as L
import Golem.Length.Decimal (showRationalDigits)
import Golem.Pdf qualified as P
import Golem.Pdf.Object qualified as O
import Golem.Project.Style.Types (FrameXFrom (..), GradientDef (..), LineStyleDef (..), PathDef (..), RuleStyle (..), Style (..), Swatch (..))
import Golem.Svg qualified as S
import Golem.Svg.Number (cosSinDeg)
import Golem.Syntax.SameKey (SameKey)
import Golem.Typeset.FigureColor (Cmyk, FigureTint (..), rgbTone)
import Golem.Typeset.RuleShape (ShapeDrawn (..), printInks, shapeMarks)

-- | The drawing of an SVG in the terms of golem-pdf.
svgDrawing :: S.Svg -> P.Drawing
svgDrawing s = P.Drawing (S.svgSize s) (concatMap items (S.svgDrawing s)) (let S.Matrix a b c d e f = S.svgViewBox s in [a, b, c, d, e, f])
  where
    items = \case
      S.DPath p segs ->
        let segments = map seg segs
            painted = paint p
            outline = [P.DrawPath painted segments]
            gradient geometry stops = P.DrawGradient (S.paFillRule p) geometry stops segments : [P.DrawPath painted {P.ppFill = Nothing} segments | Just _ <- [S.paStroke p]]
         in case S.paGradient p of
              Nothing -> outline
              Just (S.LinearGradient a b stops) -> gradient (P.Axial a b) stops
              Just (S.RadialGradient center radius stops) -> gradient (P.Concentric center radius) stops
      S.DGroup (S.Matrix a b c d e f) clip ops -> [P.DrawGroup [a, b, c, d, e, f] ((\(S.ClipRect x y w h) -> (x, y, w, h)) <$> clip) (concatMap items ops)]
    paint p =
      P.PathPaint
        { P.ppFill = S.paFill p,
          P.ppFillRule = S.paFillRule p,
          P.ppStroke = stroke <$> S.paStroke p
        }
    stroke st =
      P.PathStroke
        { P.psColor = S.stColor st,
          P.psWidth = S.stWidth st,
          P.psCap = S.stCap st,
          P.psJoin = S.stJoin st,
          P.psMiterLimit = S.stMiterLimit st,
          P.psDash = S.stDash st,
          P.psDashOffset = S.stDashOffset st
        }
    seg = \case
      S.MoveTo p -> P.SegMove p
      S.LineTo p -> P.SegLine p
      S.CurveTo a b c -> P.SegCurve a b c
      S.ClosePath -> P.SegClose

{- | G08011: the first thing outside the subset, with where it is, and how
many more (golem-pdf ADR 0009).
-}
unsupportedMessage :: Text -> NonEmpty S.Unsupported -> Text
unsupportedMessage path (u :| rest) =
  "SVG の図版に扱えないものがあります: "
    <> path
    <> ":"
    <> tshow (S.unLine u)
    <> ":"
    <> tshow (S.unColumn u)
    <> "（"
    <> S.unName u
    <> (if S.unText u then ": 文字は輪郭にして書き出してください" else "")
    <> "）"
    <> (if null rest then "" else "ほか " <> tshow (length rest) <> " 件")
  where
    tshow :: Int -> Text
    tshow = T.pack . show

{- | G08016 and G08017 (docs/adr ADR 0054): the first reference to a marker,
with where the shape that holds it is and the id it places, and how many
more.
-}
markerMessage :: Text -> Text -> NonEmpty S.MarkerRef -> Text
markerMessage lead path (r :| rest) =
  lead
    <> path
    <> ":"
    <> tshow (S.mrLine r)
    <> ":"
    <> tshow (S.mrColumn r)
    <> "（"
    <> S.mrId r
    <> "）"
    <> (if null rest then "" else "ほか " <> tshow (length rest) <> " 件")
  where
    tshow :: Int -> Text
    tshow = T.pack . show

{- | G08101 (docs/adr ADR 0084): the path of the figure and the segments its
markers draw; no line and column, since the count is of the whole drawing.
-}
markerSegmentsMessage :: Text -> Integer -> Text
markerSegmentsMessage path n = "SVG の図版の marker が描くパスの区間が 1000000 を超えます: " <> path <> "（" <> T.pack (show n) <> "）"

{- | The codes and the messages of an SVG figure outside the subset, in
this order: G08011, G08016, G08017 and G08101, each that applies (golem-pdf
ADR 0009, docs/adr ADR 0054, 0084). The PDF and, with a figure colour,
HTML and EPUB report them alike (root ADR 0547).
-}
svgProblemMessages :: Text -> S.SvgProblems -> [(Text, Text)]
svgProblemMessages path ps =
  [("G08011", unsupportedMessage path us) | Just us <- [nonEmpty (S.spUnsupported ps)]]
    <> [("G08016", markerMessage "SVG の図版の marker が循環しています: " path rs) | Just rs <- [nonEmpty (S.spMarkerCycles ps)]]
    <> [("G08017", markerMessage "SVG の図版の marker の入れ子が 9 段を超えます: " path rs) | Just rs <- [nonEmpty (S.spMarkerDepth ps)]]
    <> [("G08101", markerSegmentsMessage path n) | Just n <- [S.spMarkerSegments ps]]

-- | Reuse the PDF colour traversal without changing the ordinary SVG writer.
drawingImportedPage :: P.Drawing -> P.ImportedPage
drawingImportedPage drawing =
  let (width, height) = P.drSize drawing
      content = P.drawingContentForRecoloring drawing
      srgb = O.OArr [O.OName "ICCBased", O.ORef 0]
      shadings = P.gradientResources srgb [] (P.drawingGradients drawing)
      resourceIdentity = if null shadings then "" else "\n" <> TE.encodeUtf8 (T.pack (show shadings))
   in P.ImportedPage
        (P.sha256 ("Golem SVG figure\n" <> content <> resourceIdentity))
        1
        (0, 0, width, height)
        0
        (width, height)
        (O.ODict (("ColorSpace", O.ODict [("GolemSRGB", srgb)]) : shadings))
        Nothing
        content
        [(0, O.OStream [("N", O.OInt 3)] P.srgbProfile)]
        [P.UseIcc 3 P.srgbProfile]
        0
        Nothing

-- | Grayscale has priority over a single chromatic colour (root ADR 0403).
recolorFigure :: Cmyk -> P.FigureContent -> P.FigureContent
recolorFigure swatch figure@(P.SvgFigure drawing)
  | Set.null used = figure
  | all gray (Set.toList used) = paint (\c -> let (r, _, _) = Color.rgb8Components c in toRgb8 (rgbTone swatch (Color.sampleRatio (fromIntegral r) 255)))
  | Set.size used == 1 = paint (const (toRgb8 (rgbTone swatch 0)))
  | otherwise = figure
  where
    used = Set.fromList (concatMap colors (P.drItems drawing))
    gray c = let (r, g, b) = Color.rgb8Components c in r == g && g == b
    toRgb8 (r, g, b) = Color.rgb8Clamped r g b
    colors (P.DrawPath p _) = maybe [] pure (P.ppFill p) <> maybe [] (pure . P.psColor) (P.ppStroke p)
    colors (P.DrawGradient _ _ stops _) = map snd stops
    colors (P.DrawGroup _ _ items) = concatMap colors items
    colors P.DrawProcessPath {} = []
    colors P.DrawProcessGradient {} = []
    colors (P.DrawPdfOps ops) = concatMap opColors ops
    opColors (P.PdfFillRgbColor c) = [c]
    opColors (P.PdfStrokeRgbColor c) = [c]
    opColors (P.PdfRgbShading _ stops) = map snd stops
    opColors _ = []
    paint convert = P.SvgFigure drawing {P.drItems = map (replace convert) (P.drItems drawing)}
    replace convert (P.DrawPath p segments) = P.DrawPath p {P.ppFill = convert <$> P.ppFill p, P.ppStroke = (\stroke -> stroke {P.psColor = convert (P.psColor stroke)}) <$> P.ppStroke p} segments
    replace convert (P.DrawGradient rule geometry stops segments) = P.DrawGradient rule geometry [(at, convert c) | (at, c) <- stops] segments
    replace convert (P.DrawGroup matrix clip items) = P.DrawGroup matrix clip (map (replace convert) items)
    replace _ x@P.DrawProcessPath {} = x
    replace _ x@P.DrawProcessGradient {} = x
    replace convert (P.DrawPdfOps ops) = P.DrawPdfOps (map (replaceOp convert) ops)
    replaceOp convert = \case
      P.PdfFillRgbColor c -> P.PdfFillRgbColor (convert c)
      P.PdfStrokeRgbColor c -> P.PdfStrokeRgbColor (convert c)
      P.PdfRgbShading geometry stops -> P.PdfRgbShading geometry [(at, convert c) | (at, c) <- stops]
      op -> op
recolorFigure _ figure = figure

-- | The resolved layout IR becomes a vector form without a file parser, without the labels.
layoutDrawing :: D.ResolvedDrawing -> P.Drawing
layoutDrawing (D.PdfProgram w h _ ops) = P.Drawing (w, h) [P.DrawPdfOps (map pdfOp ops)] []
  where
    pdfOp = \case
      D.PdfMove x y -> P.PdfMove (x, y)
      D.PdfLine x y -> P.PdfLine (x, y)
      D.PdfCurve x1 y1 x2 y2 x3 y3 -> P.PdfCurve (x1, y1) (x2, y2) (x3, y3)
      D.PdfClose -> P.PdfClose
      D.PdfRect x y w' h' -> P.PdfRect x y w' h'
      D.PdfStroke -> P.PdfStroke
      D.PdfFill -> P.PdfFill
      D.PdfFillEvenOdd -> P.PdfFillEvenOdd
      D.PdfFillStroke -> P.PdfFillStroke
      D.PdfFillStrokeEvenOdd -> P.PdfFillStrokeEvenOdd
      D.PdfEndPath -> P.PdfEndPath
      D.PdfClip -> P.PdfClip
      D.PdfClipEvenOdd -> P.PdfClipEvenOdd
      D.PdfSaveState -> P.PdfSaveState
      D.PdfRestoreState -> P.PdfRestoreState
      D.PdfConcatMatrix a b c d e f -> P.PdfConcatMatrix [a, b, c, d, e, f]
      D.PdfLineWidth lw -> P.PdfLineWidth lw
      D.PdfLineCap c -> P.PdfLineCap c
      D.PdfLineJoin j -> P.PdfLineJoin j
      D.PdfMiterLimit m -> P.PdfMiterLimit m
      D.PdfDash ds off -> P.PdfDash ds off
      D.PdfFillColorSpace cs -> P.PdfFillColorSpace cs
      D.PdfFillColor c -> P.PdfFillProcessColor (paintSwatch c)
      D.PdfStrokeColorSpace cs -> P.PdfStrokeColorSpace cs
      D.PdfStrokeColor c -> P.PdfStrokeProcessColor (paintSwatch c)
      D.PdfShading g -> case g of
        D.Axial a b stops -> P.PdfProcessShading (P.Axial a b) (stopColors stops)
        D.Concentric center radius stops -> P.PdfProcessShading (P.Concentric center radius) (stopColors stops)
layoutDrawing (D.Drawing w h _ items) = P.Drawing (w, h) (concatMap item items) []
  where
    item = \case
      D.Group t children -> let Matrix6 a b c d e f = transformMatrix t in [P.DrawGroup [a, b, c, d, e, f] Nothing (concatMap item children)]
      -- the type of a label is not of the form ('Golem.Typeset.DrawingLabel')
      D.Label {} -> []
      D.Path fill stroke segments ->
        let segs = map segment segments
            line = (\(D.Stroke c width) -> (paintSwatch c, width)) <$> stroke
         in case fill of
              Nothing -> [P.DrawProcessPath Nothing line segs]
              Just (D.SolidFill c) -> [P.DrawProcessPath (Just (paintSwatch c)) line segs]
              Just (D.GradientFill g) ->
                let shade = case g of
                      D.Axial a b stops -> P.DrawProcessGradient (P.Axial a b) (stopColors stops) segs
                      D.Concentric center radius stops -> P.DrawProcessGradient (P.Concentric center radius) (stopColors stops) segs
                 in shade : [P.DrawProcessPath Nothing line segs | isJust line]
    segment = \case
      D.MoveTo p -> P.SegMove p
      D.LineTo p -> P.SegLine p
      D.CurveTo a b c -> P.SegCurve a b c
      D.ClosePath -> P.SegClose

-- | A matrix [a b c d e f]: a point goes to (ax + cy + e, bx + dy + f).
data Matrix6 = Matrix6 !Rational !Rational !Rational !Rational !Rational !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The matrix of a transform of a group.
transformMatrix :: D.Transform -> Matrix6
transformMatrix = \case
  D.Matrix a b c d e f -> Matrix6 a b c d e f
  D.Translate x y -> Matrix6 1 0 0 1 x y
  D.Rotate angle x y ->
    let (c, s) = cosSinDeg angle
     in Matrix6 c s (negate s) c (x - c * x + s * y) (y - s * x - c * y)

-- | The swatch of the PDF of a resolved swatch of a drawing (root ADR 0792).
paintSwatch :: D.Paint -> P.Swatch
paintSwatch (D.Paint cmyk@(c, m, y, k) ink) = case ink of
  Nothing -> P.Swatch c m y k
  Just (D.PrintInks plates stroke fill mode) ->
    P.PrintSwatch cmyk [(P.SpotInk name alternate, tint) | (name, alternate, tint) <- plates] (P.Overprint stroke fill mode)

-- | The stops of a gradient of a drawing on their plates (root ADR 0793).
stopColors :: [(Rational, D.Paint)] -> P.GradientColors
stopColors stops = P.swatchGradient [(at, paintSwatch c) | (at, c) <- stops]

-- | A self-contained SVG of the supported drawing subset, preserving geometry.
drawingSvg :: P.Drawing -> Text
drawingSvg (P.Drawing size items _) =
  drawingSvgWith "" (showRationalDigits 12) size items []

{- | Draw a manuscript path in canvas coordinates. Rule geometry comes from
the same line-style implementation as the PDF.
-}
standalonePath :: Style -> (L.Sp, L.Sp) -> PathDef -> Either Text P.Drawing
standalonePath styles size@(_, height) def = do
  if pdXFrom def == FromLeft then pure () else Left "単体のパスの x-from は left を使います"
  path <- maybe (Left "パスの座標がありません") Right (pdPath def)
  let name = pdLineStyle def
  line <- traverse (\n -> maybe (Left ("線スタイルがありません: " <> n)) Right (Map.lookup n (stLineStyles styles))) name
  color <- case line >>= lsdColor of
    Nothing -> pure (0, 0, 0, 100)
    Just swatch -> swatchColor swatch
  let effective = case (line, pdGradient def) of
        (Nothing, Nothing) -> Just (LineStyleDef (L.toSp L.Pt 1) Nothing RuleSolid)
        _ -> line
      key = "_standalone"
      custom = styles {stLineStyles = maybe Map.empty (Map.singleton key) effective}
      shape = pathShape custom (def {pdLineStyle = Just key})
      (r, g, b) = Color.cmykPercentToRgb8 color
      rgb = Color.rgb8Clamped r g b
      outline = maybe [] (concatMap (mark rgb) . sdMarks) (shape >>= shapeMarks size False Nothing)
  fill <- maybe (Right []) (gradient path) (pdGradient def)
  pure (P.Drawing (point size) (fill <> outline) [1, 0, 0, 1, 0, 0])
  where
    pt = L.fromSp L.Pt
    point (x, y) = (pt x, pt y)
    down (x, y) = point (x, height - y)
    swatchColor name = case Map.lookup name (stSwatches styles) of
      Just (Swatch cmyk) -> Right cmyk
      Nothing -> Left ("スウォッチがありません: " <> name)
    gradient path = \case
      LinearGradient (a, b) stops -> go path (P.Axial (point a) (point b)) stops
      RadialGradient center radius stops -> go path (P.Concentric (point center) (pt radius)) stops
    go path geometry stops = do
      colors <- traverse (\(at, name) -> (at,) <$> swatchColor name) (toList stops)
      pure [P.DrawProcessGradient geometry (P.CmykGradient colors) (segments point path)]
    segments convert (G.Path subs) = concatMap sub subs
      where
        sub (G.SubPath start rest closed) =
          P.SegMove (convert start) : map segment rest <> [P.SegClose | closed]
        segment = \case
          G.LineTo end -> P.SegLine (convert end)
          G.CurveTo a b end -> P.SegCurve (convert a) (convert b) (convert end)
    mark rgb = \case
      P.StrokedPath (P.LineStroke (G.Stroke width cap join) dash phase) path ->
        [P.DrawPath (P.PathPaint Nothing P.NonZero (Just (P.PathStroke rgb (pt width) cap join 4 (map pt dash) (pt phase)))) (segments down path)]
      P.Rule (Rect x y w h) ->
        filled rgb P.NonZero [P.SegMove (down (x, y)), P.SegLine (down (x + w, y)), P.SegLine (down (x + w, y + h)), P.SegLine (down (x, y + h)), P.SegClose]
      P.Disc x y radius ->
        let (cx, cy) = down (x, y)
            rad = pt radius
            k = rad * (5522847498 / 10000000000)
         in filled
              rgb
              P.NonZero
              [ P.SegMove (cx + rad, cy),
                P.SegCurve (cx + rad, cy + k) (cx + k, cy + rad) (cx, cy + rad),
                P.SegCurve (cx - k, cy + rad) (cx - rad, cy + k) (cx - rad, cy),
                P.SegCurve (cx - rad, cy - k) (cx - k, cy - rad) (cx, cy - rad),
                P.SegCurve (cx + k, cy - rad) (cx + rad, cy - k) (cx + rad, cy),
                P.SegClose
              ]
      P.FilledPath rule path -> filled rgb rule (segments down path)
      P.Saved marks -> concatMap (mark rgb) marks
      _ -> []
    filled rgb rule path = [P.DrawPath (P.PathPaint (Just rgb) rule Nothing) path]

-- | The SVG canvas and its ordered drawings (root ADR 0584).
standaloneDrawingSvg :: (Rational, Rational) -> [(Maybe Text, P.Drawing)] -> Text
standaloneDrawingSvg size drawings =
  drawingSvgWith "pt" standaloneNumber size [] [(alt, P.drItems (P.screenDrawing drawing)) | (alt, drawing) <- drawings]

-- Use ordinary decimals for page-sized coordinates. For nonzero values
-- that would round to zero, move the decimal point before rounding.
standaloneNumber :: Rational -> Text
standaloneNumber x
  | x < 0 = "-" <> standaloneNumber (negate x)
  | rounded /= "0" || x == 0 = rounded
  | otherwise =
      let (value, places) = shift x (0 :: Int)
       in if places <= 32 then showRationalDigits (places + 18) x else showRationalDigits 18 value <> "e-" <> T.pack (show places)
  where
    rounded = showRationalDigits 18 x
    shift y n | y >= 1 = (y, n)
    shift y n = shift (10 * y) (n + 1)

drawingSvgWith :: Text -> (Rational -> Text) -> (Rational, Rational) -> [P.DrawItem] -> [(Maybe Text, [P.DrawItem])] -> Text
drawingSvgWith unit number (width, height) initial parts =
  "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\""
    <> number width
    <> unit
    <> "\" height=\""
    <> number height
    <> unit
    <> "\" viewBox=\"0 0 "
    <> number width
    <> " "
    <> number height
    <> "\">"
    <> children "g" initial
    <> T.concat [part i alt items | (i, (alt, items)) <- zip [0 :: Int ..] parts]
    <> "</svg>"
  where
    part i alt items = case alt of
      Just description | not (T.null description) -> "<g><desc>" <> T.concatMap escape description <> "</desc>" <> children (prefix i) items <> "</g>"
      _ -> children (prefix i) items
    prefix i = "g-" <> T.pack (show i)
    escape '<' = "&lt;"
    escape '>' = "&gt;"
    escape '&' = "&amp;"
    escape x
      | x == '\t' || x == '\n' || x == '\r' || x >= '\x20' && x <= '\xfffd' && (x < '\xd800' || x > '\xdfff') || x >= '\x10000' = T.singleton x
      | otherwise = "\xfffd"
    point (x, y) = number x <> " " <> number y
    attribute key value = " " <> key <> "=\"" <> value <> "\""
    rgb c = let (r, g, b) = Color.rgb8Components c in "rgb(" <> T.intercalate "," (map (T.pack . show) [r, g, b]) <> ")"
    children parentId xs = T.concat [item (parentId <> "-" <> T.pack (show i)) x | (i, x) <- zip [0 :: Int ..] xs]
    item ident = \case
      P.DrawProcessPath {} -> ""
      P.DrawProcessGradient {} -> ""
      P.DrawPdfOps {} -> ""
      P.DrawGroup matrix clip xs ->
        "<g"
          <> attribute "transform" ("matrix(" <> T.intercalate " " (map number matrix) <> ")")
          <> ">"
          <> maybe "" (\(x, y, w, h) -> "<defs><clipPath" <> attribute "id" ident <> "><rect" <> attribute "x" (number x) <> attribute "y" (number y) <> attribute "width" (number w) <> attribute "height" (number h) <> "/></clipPath></defs><g" <> attribute "clip-path" ("url(#" <> ident <> ")") <> ">") clip
          <> children ident xs
          <> maybe "" (const "</g>") clip
          <> "</g>"
      P.DrawPath paint segments ->
        "<path"
          <> attribute "d" (T.intercalate " " (map segment segments))
          <> attribute "fill" (maybe "none" rgb (P.ppFill paint))
          <> attribute "fill-rule" (case P.ppFillRule paint of P.NonZero -> "nonzero"; P.EvenOdd -> "evenodd")
          <> maybe (attribute "stroke" "none") stroke (P.ppStroke paint)
          <> "/>"
      P.DrawGradient rule geometry stops segments ->
        let (tag, coordinates) = case geometry of
              P.Axial (x1, y1) (x2, y2) -> ("linearGradient", [("x1", x1), ("y1", y1), ("x2", x2), ("y2", y2)])
              P.Concentric (x, y) r -> ("radialGradient", [("cx", x), ("cy", y), ("r", r)])
         in "<defs><"
              <> tag
              <> attribute "id" ident
              <> attribute "gradientUnits" "userSpaceOnUse"
              <> T.concat [attribute key (number value) | (key, value) <- coordinates]
              <> ">"
              <> T.concat ["<stop" <> attribute "offset" (number at) <> attribute "stop-color" (rgb c) <> "/>" | (at, c) <- stops]
              <> "</"
              <> tag
              <> "></defs><path"
              <> attribute "d" (T.intercalate " " (map segment segments))
              <> attribute "fill" ("url(#" <> ident <> ")")
              <> attribute "fill-rule" (case rule of P.NonZero -> "nonzero"; P.EvenOdd -> "evenodd")
              <> "/>"
    segment = \case
      P.SegMove p -> "M " <> point p
      P.SegLine p -> "L " <> point p
      P.SegCurve a b c -> "C " <> point a <> " " <> point b <> " " <> point c
      P.SegClose -> "Z"
    stroke s =
      attribute "stroke" (rgb (P.psColor s))
        <> attribute "stroke-width" (number (P.psWidth s))
        <> attribute "stroke-linecap" (case P.psCap s of P.ButtCap -> "butt"; P.RoundCap -> "round"; P.SquareCap -> "square")
        <> attribute "stroke-linejoin" (case P.psJoin s of P.MiterJoin -> "miter"; P.RoundJoin -> "round"; P.BevelJoin -> "bevel")
        <> attribute "stroke-miterlimit" (number (P.psMiterLimit s))
        <> attribute "stroke-dasharray" (if null (P.psDash s) then "none" else T.intercalate " " (map number (P.psDash s)))
        <> attribute "stroke-dashoffset" (number (P.psDashOffset s))

-- | The explicitly selected swatch, independent of page furniture and rules.
figureColor :: Style -> Maybe Cmyk
figureColor style = do
  name <- stFigureColor style
  Swatch components <- Map.lookup name (stSwatches style)
  pure components

{- | What the single-colour figures of the PDF for print are painted with
(root ADR 0837): the plates of the swatch of [figures] color when it has
plates, and its process colour otherwise.
-}
figureTint :: Style -> Maybe FigureTint
figureTint style = do
  name <- stFigureColor style
  swatch <- figureColor style
  pure $ case printInks style name of
    Just inks | not (null (D.piPlates inks)) -> Plates inks
    _ -> Process swatch
