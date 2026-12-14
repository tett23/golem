{- | Drawings of SVG figures in PDF operators (golem-pdf ADR 0009): paths
with their fill and stroke, and groups with a matrix and a clip. Colours
are sRGB, written in the ICCBased colour space GolemSRGB. Gradients use
clipped shadings. There is no text or transparency. Coordinates and matrices are
rounded to 1/65536 when they are written.
-}
module Golem.Pdf.Drawing
  ( Drawing (..),
    DrawItem (..),
    PathPaint (..),
    PathStroke (..),
    PathSeg (..),
    DrawOp (..),
    DrawColor (..),
    drawingContent,
    drawingContentForRecoloring,
    drawingGradients,
    screenDrawing,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text.Encoding qualified as TE
import Golem.Color (Rgb8)
import Golem.Color qualified as Color
import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..))
import Golem.Pdf.Gradient
import Golem.Pdf.Number (showRationalDigits)

-- | A drawing: its width and height, and what it draws, y downwards from the top left.
data Drawing = Drawing
  { drSize :: !(Rational, Rational),
    drItems :: ![DrawItem],
    -- | the matrix [a b c d e f] of the viewBox of an SVG into its size, applied to the items already (root ADR 0464)
    drViewBox :: ![Rational]
  }
  deriving stock (Eq, Show)

data DrawItem
  = DrawPath !PathPaint ![PathSeg]
  | DrawGradient !FillRule !GradientGeometry ![(Rational, Rgb8)] ![PathSeg]
  | DrawProcessPath !(Maybe ProcessColor) !(Maybe (ProcessColor, Rational)) ![PathSeg]
  | DrawProcessGradient !GradientGeometry ![(Rational, ProcessColor)] ![PathSeg]
  | -- | the matrix [a b c d e f], a clip (x, y, width, height) in the coordinates of the group, the items inside
    DrawGroup ![Rational] !(Maybe (Rational, Rational, Rational, Rational)) ![DrawItem]
  | -- | typed PDF drawing operators (root ADR 0580), written inside q and Q when there are any
    DrawOperators ![DrawOp]
  deriving stock (Eq, Show)

{- | A PDF drawing operator of 'DrawOperators' (root ADR 0580). A clip
consumes its path and is written as W n or W* n.
-}
data DrawOp
  = OpMove !(Rational, Rational)
  | OpLine !(Rational, Rational)
  | OpCurve !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | OpClose
  | OpRect !(Rational, Rational) !Rational !Rational
  | OpStroke
  | OpFill !FillRule
  | OpFillStroke !FillRule
  | OpEndPath
  | OpClip !FillRule
  | -- | q, the matrix [a b c d e f] as cm when there is one, the operators, Q
    OpGroup !(Maybe [Rational]) ![DrawOp]
  | OpLineWidth !Rational
  | OpLineCap !LineCap
  | OpLineJoin !LineJoin
  | OpMiterLimit !Rational
  | OpDash ![Rational] !Rational
  | OpFillColor !DrawColor
  | OpStrokeColor !DrawColor
  | OpShade !Gradient
  deriving stock (Eq, Show)

-- | Process colour in DeviceCMYK for print, sRGB in GolemSRGB for the screen.
data DrawColor = ProcessColor !ProcessColor | RgbColor !Rgb8
  deriving stock (Eq, Show)

type ProcessColor = (Int, Int, Int, Int)

data PathPaint = PathPaint
  { -- | sRGB from 0 to 255
    ppFill :: !(Maybe Rgb8),
    ppFillRule :: !FillRule,
    ppStroke :: !(Maybe PathStroke)
  }
  deriving stock (Eq, Show)

data PathStroke = PathStroke
  { psColor :: !Rgb8,
    psWidth :: !Rational,
    -- | written as J: 0 butt, 1 round, 2 square
    psCap :: !LineCap,
    -- | written as j: 0 miter, 1 round, 2 bevel
    psJoin :: !LineJoin,
    psMiterLimit :: !Rational,
    -- | empty for a solid line
    psDash :: ![Rational],
    psDashOffset :: !Rational
  }
  deriving stock (Eq, Show)

data PathSeg
  = SegMove !(Rational, Rational)
  | SegLine !(Rational, Rational)
  | SegCurve !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | SegClose
  deriving stock (Eq, Show)

-- | A number rounded to 1/65536.
fixed :: Rational -> B.Builder
fixed v = B.byteString (TE.encodeUtf8 (showRationalDigits 6 (round (v * 65536) % 65536)))

-- | A colour component from 0 to 255 as 0 to 1.
component :: Int -> Int -> B.Builder
component digits c = B.byteString (TE.encodeUtf8 (showRationalDigits digits (Color.sampleRatio c 255)))

{- | The content stream of a drawing: y turned upwards over its height,
then each item. Fill colours use @sc@ and stroke colours @SC@ in the
colour space GolemSRGB, which the resources must name.
-}
drawingContent :: Drawing -> ByteString
drawingContent = drawingContentWithPrecision 4 True

{- | Avoid an intermediate four-digit RGB rounding before process-colour conversion.
The ordinary writer retains its historical precision and byte output.
-}
drawingContentForRecoloring :: Drawing -> ByteString
drawingContentForRecoloring = drawingContentWithPrecision 12 False

drawingGradients :: Drawing -> Map Gradient Int
drawingGradients = gradientNames . concatMap gradients . drItems
  where
    gradients = \case
      DrawGradient _ geometry stops _ -> [Gradient geometry (RgbGradient stops)]
      DrawProcessGradient geometry stops _ -> [Gradient geometry (CmykGradient stops)]
      DrawProcessPath {} -> []
      DrawPath {} -> []
      DrawGroup _ _ inner -> concatMap gradients inner
      DrawOperators ops -> concatMap shadings ops
    shadings = \case
      OpShade g -> [g]
      OpGroup _ ops -> concatMap shadings ops
      _ -> []

drawingContentWithPrecision :: Int -> Bool -> Drawing -> ByteString
drawingContentWithPrecision digits straightCurves drawing@(Drawing (_, h) items _) =
  BL.toStrict (B.toLazyByteString ("1 0 0 -1 0 " <> fixed h <> " cm\n/GolemSRGB cs /GolemSRGB CS\n" <> mconcat (map item items)))
  where
    sp = B.char7 ' '
    nl = B.char7 '\n'
    names = drawingGradients drawing
    point (x, y) = fixed x <> sp <> fixed y
    item = \case
      DrawOperators [] -> mempty
      DrawOperators ops -> "q" <> nl <> mconcat (map operator ops) <> "Q" <> nl
      DrawGroup m clip inner ->
        "q "
          <> mconcat [fixed v <> sp | v <- m]
          <> "cm"
          <> nl
          <> maybe mempty (\(x, y, w, hh) -> fixed x <> sp <> fixed y <> sp <> fixed w <> sp <> fixed hh <> " re W n" <> nl) clip
          <> mconcat (map item inner)
          <> "Q"
          <> nl
      DrawGradient rule geometry stops segs ->
        shadeClipped rule (\op -> mconcat (map seg segs) <> op <> nl) (names Map.! Gradient geometry (RgbGradient stops))
      DrawProcessGradient geometry stops segs ->
        shadeClipped NonZero (\op -> mconcat (map seg segs) <> op <> nl) (names Map.! Gradient geometry (CmykGradient stops))
      DrawProcessPath fill stroke segs ->
        let process (c, m, y, k) = mconcat [fixed (Color.percentRatio value) <> sp | value <- [c, m, y, k]]
            paint = maybe mempty (\c -> process c <> "k" <> nl) fill
            line = maybe mempty (\(c, w) -> process c <> "K " <> fixed w <> " w 0 J 0 j 4 M [] 0 d" <> nl) stroke
            op = case (fill, stroke) of
              (Just _, Just _) -> "B"
              (Just _, Nothing) -> "f"
              (Nothing, Just _) -> "S"
              (Nothing, Nothing) -> "n"
         in "q" <> nl <> paint <> line <> mconcat (map seg segs) <> op <> nl <> "Q" <> nl
      DrawPath p segs ->
        let rgb c = let (r, g, b) = Color.rgb8Components c in component digits r <> sp <> component digits g <> sp <> component digits b
            fill = maybe mempty (\c -> rgb c <> " sc" <> nl) (ppFill p)
            stroke = case ppStroke p of
              Nothing -> mempty
              Just s ->
                rgb (psColor s)
                  <> " SC "
                  <> fixed (psWidth s)
                  <> " w "
                  <> B.intDec (capNumber (psCap s))
                  <> " J "
                  <> B.intDec (joinNumber (psJoin s))
                  <> " j "
                  <> fixed (psMiterLimit s)
                  <> " M ["
                  <> mconcat (zipWith (\i d -> (if i == (0 :: Int) then mempty else sp) <> fixed d) [0 ..] (psDash s))
                  <> "] "
                  <> fixed (psDashOffset s)
                  <> " d"
                  <> nl
            path = mconcat (map seg (strokeSegments p segs))
            op = case (ppFill p, ppStroke p) of
              (Just _, Just _) -> case ppFillRule p of NonZero -> "B"; EvenOdd -> "B*"
              (Just _, Nothing) -> case ppFillRule p of NonZero -> "f"; EvenOdd -> "f*"
              (Nothing, Just _) -> "S"
              (Nothing, Nothing) -> "n"
         in "q" <> nl <> fill <> stroke <> path <> op <> nl <> "Q" <> nl
    dash ds phase = "[" <> mconcat (zipWith (\i d -> (if i == (0 :: Int) then mempty else sp) <> fixed d) [0 ..] ds) <> "] " <> fixed phase <> " d" <> nl
    winding NonZero = mempty
    winding EvenOdd = "*"
    color space values = case values of
      ProcessColor (c, m, y, k) -> "/DeviceCMYK " <> space <> nl <> mconcat [fixed (Color.percentRatio v) <> sp | v <- [c, m, y, k]]
      RgbColor rgb -> let (r, g, b) = Color.rgb8Components rgb in "/GolemSRGB " <> space <> nl <> mconcat [component digits v <> sp | v <- [r, g, b]]
    operator = \case
      OpMove p -> point p <> " m" <> nl
      OpLine p -> point p <> " l" <> nl
      OpCurve a b c -> point a <> sp <> point b <> sp <> point c <> " c" <> nl
      OpClose -> "h" <> nl
      OpRect p w hh -> point p <> sp <> fixed w <> sp <> fixed hh <> " re" <> nl
      OpStroke -> "S" <> nl
      OpFill r -> "f" <> winding r <> nl
      OpFillStroke r -> "B" <> winding r <> nl
      OpEndPath -> "n" <> nl
      OpClip r -> "W" <> winding r <> " n" <> nl
      OpGroup m inner -> "q" <> nl <> maybe mempty (\vs -> mconcat [fixed v <> sp | v <- vs] <> "cm" <> nl) m <> mconcat (map operator inner) <> "Q" <> nl
      OpLineWidth w -> fixed w <> " w" <> nl
      OpLineCap c -> B.intDec (capNumber c) <> " J" <> nl
      OpLineJoin j -> B.intDec (joinNumber j) <> " j" <> nl
      OpMiterLimit m -> fixed m <> " M" <> nl
      OpDash ds phase -> dash ds phase
      OpFillColor c -> color "cs" c <> "sc" <> nl
      OpStrokeColor c -> color "CS" c <> "SC" <> nl
      OpShade g -> "/Sh" <> B.intDec (names Map.! g) <> " sh" <> nl
    -- Preview can thicken an isolated horizontal or vertical line inside
    -- a native-size SVG Form. Collinear control points keep the same path,
    -- and fixed still writes both endpoints and the common axis as before.
    strokeSegments PathPaint {ppFill = Nothing, ppStroke = Just stroke} [SegMove start@(x0, y0), SegLine end@(x1, y1)]
      | straightCurves,
        psWidth stroke > 0,
        null (psDash stroke),
        start /= end,
        x0 == x1 || y0 == y1 =
          let at fraction = (x0 + fraction * (x1 - x0), y0 + fraction * (y1 - y0))
           in [SegMove start, SegCurve (at (1 / 4)) (at (3 / 4)) end]
    strokeSegments _ segs = segs
    seg = \case
      SegMove p -> point p <> " m" <> nl
      SegLine p -> point p <> " l" <> nl
      SegCurve a b c -> point a <> sp <> point b <> sp <> point c <> " c" <> nl
      SegClose -> "h" <> nl

-- | The number of J for a cap (ISO 32000-1 8.4.3.3).
capNumber :: LineCap -> Int
capNumber = \case
  ButtCap -> 0
  RoundCap -> 1
  SquareCap -> 2

-- | The number of j for a join (ISO 32000-1 8.4.3.4).
joinNumber :: LineJoin -> Int
joinNumber = \case
  MiterJoin -> 0
  RoundJoin -> 1
  BevelJoin -> 2

-- | Screen PDF uses the same sRGB conversion as the page's process marks.
screenDrawing :: Drawing -> Drawing
screenDrawing d = d {drItems = map screen (drItems d)}
  where
    rgb c = let (r, g, b) = Color.cmykPercentToRgb8 c in Color.rgb8Clamped r g b
    screen = \case
      DrawProcessPath fill stroke segs ->
        DrawPath (PathPaint (rgb <$> fill) NonZero ((\(c, w) -> PathStroke (rgb c) w ButtCap MiterJoin 4 [] 0) <$> stroke)) segs
      DrawProcessGradient geometry stops segs -> DrawGradient NonZero geometry [(at, rgb c) | (at, c) <- stops] segs
      DrawGroup matrix clip items -> DrawGroup matrix clip (map screen items)
      DrawOperators ops -> DrawOperators (map screenOp ops)
      item -> item
    screenOp = \case
      OpFillColor (ProcessColor c) -> OpFillColor (RgbColor (rgb c))
      OpStrokeColor (ProcessColor c) -> OpStrokeColor (RgbColor (rgb c))
      OpShade g -> OpShade (screenGradient g)
      OpGroup m ops -> OpGroup m (map screenOp ops)
      other -> other
