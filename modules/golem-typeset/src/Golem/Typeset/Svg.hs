{- | SVG figures for the PDF (golem-pdf ADR 0009): the drawing of
golem-svg as the drawing of golem-pdf, and the wording of G08011.
golem-pdf does not depend on golem-svg; this module joins them.
-}
module Golem.Typeset.Svg
  ( svgDrawing,
    recolorFigure,
    drawingImportedPage,
    drawingSvg,
    figureColor,
    unsupportedMessage,
    markerMessage,
    markerSegmentsMessage,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Color qualified as Color
import Golem.Length.Decimal (showRationalDigits)
import Golem.Pdf qualified as P
import Golem.Pdf.Object qualified as O
import Golem.Project.Style.Types (Style (..), Swatch (..))
import Golem.Svg qualified as S
import Golem.Typeset.FigureColor (Cmyk, rgbTone)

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

-- | Reuse the PDF colour traversal without changing the ordinary SVG writer.
drawingImportedPage :: P.Drawing -> P.ImportedPage
drawingImportedPage drawing =
  let (width, height) = P.drSize drawing
      content = P.drawingContentForRecoloring drawing
      srgb = O.OArr [O.OName "ICCBased", O.ORef 0]
      shadings = P.gradientResources srgb (P.drawingGradients drawing)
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
    paint convert = P.SvgFigure drawing {P.drItems = map (replace convert) (P.drItems drawing)}
    replace convert (P.DrawPath p segments) = P.DrawPath p {P.ppFill = convert <$> P.ppFill p, P.ppStroke = (\stroke -> stroke {P.psColor = convert (P.psColor stroke)}) <$> P.ppStroke p} segments
    replace convert (P.DrawGradient rule geometry stops segments) = P.DrawGradient rule geometry [(at, convert c) | (at, c) <- stops] segments
    replace convert (P.DrawGroup matrix clip items) = P.DrawGroup matrix clip (map (replace convert) items)
    replace _ x@P.DrawProcessPath {} = x
    replace _ x@P.DrawProcessGradient {} = x
recolorFigure _ figure = figure

-- | A self-contained SVG of the supported drawing subset, preserving geometry.
drawingSvg :: P.Drawing -> Text
drawingSvg (P.Drawing (width, height) items _) =
  "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"" <> number width <> "\" height=\"" <> number height <> "\" viewBox=\"0 0 " <> number width <> " " <> number height <> "\">" <> children "g" items <> "</svg>"
  where
    number = showRationalDigits 12
    point (x, y) = number x <> " " <> number y
    attribute key value = " " <> key <> "=\"" <> value <> "\""
    rgb c = let (r, g, b) = Color.rgb8Components c in "rgb(" <> T.intercalate "," (map (T.pack . show) [r, g, b]) <> ")"
    children prefix xs = T.concat [item (prefix <> "-" <> T.pack (show i)) x | (i, x) <- zip [0 :: Int ..] xs]
    item ident = \case
      P.DrawProcessPath {} -> ""
      P.DrawProcessGradient {} -> ""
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
