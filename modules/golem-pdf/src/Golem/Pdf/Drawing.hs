{- | Drawings of SVG figures in PDF operators (golem-pdf ADR 0009): paths
with their fill and stroke, and groups with a matrix and a clip. Colours
are sRGB, written in the ICCBased colour space GolemSRGB. Gradients use
clipped shadings. There is no text or transparency. Coordinates and matrices are
rounded to 1/65536 when they are written.
-}
module Golem.Pdf.Drawing
  ( Drawing (..),
    DrawItem (..),
    PdfOp (..),
    PathPaint (..),
    PathStroke (..),
    PathSeg (..),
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
import Data.Text (Text)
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
  | DrawPdfOps ![PdfOp]
  deriving stock (Eq, Show)

data PdfOp
  = PdfMove !(Rational, Rational)
  | PdfLine !(Rational, Rational)
  | PdfCurve !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | PdfClose
  | PdfRect !Rational !Rational !Rational !Rational
  | PdfStroke
  | PdfFill
  | PdfFillEvenOdd
  | PdfFillStroke
  | PdfFillStrokeEvenOdd
  | PdfEndPath
  | PdfClip
  | PdfClipEvenOdd
  | PdfSaveState
  | PdfRestoreState
  | PdfConcatMatrix ![Rational]
  | PdfLineWidth !Rational
  | PdfLineCap !Int
  | PdfLineJoin !Int
  | PdfMiterLimit !Rational
  | PdfDash ![Rational] !Rational
  | PdfFillColorSpace !Text
  | PdfFillProcessColor !ProcessColor
  | PdfFillRgbColor !Rgb8
  | PdfStrokeColorSpace !Text
  | PdfStrokeProcessColor !ProcessColor
  | PdfStrokeRgbColor !Rgb8
  | PdfProcessShading !GradientGeometry ![(Rational, ProcessColor)]
  | PdfRgbShading !GradientGeometry ![(Rational, Rgb8)]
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
      DrawPdfOps ops -> concatMap opGradients ops
    opGradients = \case
      PdfProcessShading geometry stops -> [Gradient geometry (CmykGradient stops)]
      PdfRgbShading geometry stops -> [Gradient geometry (RgbGradient stops)]
      _ -> []

drawingContentWithPrecision :: Int -> Bool -> Drawing -> ByteString
drawingContentWithPrecision digits straightCurves drawing@(Drawing (_, h) items _) =
  BL.toStrict (B.toLazyByteString ("1 0 0 -1 0 " <> fixed h <> " cm\n/GolemSRGB cs /GolemSRGB CS\n" <> mconcat (map item items)))
  where
    sp = B.char7 ' '
    nl = B.char7 '\n'
    names = drawingGradients drawing
    point (x, y) = fixed x <> sp <> fixed y
    process (c, m, y, k) = mconcat [fixed (Color.percentRatio value) <> sp | value <- [c, m, y, k]]
    rgb c = let (r, g, b) = Color.rgb8Components c in component digits r <> sp <> component digits g <> sp <> component digits b
    item = \case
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
        let paint = maybe mempty (\c -> process c <> "k" <> nl) fill
            line = maybe mempty (\(c, w) -> process c <> "K " <> fixed w <> " w 0 J 0 j 4 M [] 0 d" <> nl) stroke
            op = case (fill, stroke) of
              (Just _, Just _) -> "B"
              (Just _, Nothing) -> "f"
              (Nothing, Just _) -> "S"
              (Nothing, Nothing) -> "n"
         in "q" <> nl <> paint <> line <> mconcat (map seg segs) <> op <> nl <> "Q" <> nl
      DrawPath p segs ->
        let fill = maybe mempty (\c -> rgb c <> " sc" <> nl) (ppFill p)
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
      DrawPdfOps ops -> mconcat (map pdfOp ops)
    pdfOp = \case
      PdfMove p -> point p <> " m" <> nl
      PdfLine p -> point p <> " l" <> nl
      PdfCurve a b c -> point a <> sp <> point b <> sp <> point c <> " c" <> nl
      PdfClose -> "h" <> nl
      PdfRect x y w h' -> fixed x <> sp <> fixed y <> sp <> fixed w <> sp <> fixed h' <> " re" <> nl
      PdfStroke -> "S" <> nl
      PdfFill -> "f" <> nl
      PdfFillEvenOdd -> "f*" <> nl
      PdfFillStroke -> "B" <> nl
      PdfFillStrokeEvenOdd -> "B*" <> nl
      PdfEndPath -> "n" <> nl
      PdfClip -> "W n" <> nl
      PdfClipEvenOdd -> "W* n" <> nl
      PdfSaveState -> "q" <> nl
      PdfRestoreState -> "Q" <> nl
      PdfConcatMatrix m -> mconcat [fixed v <> sp | v <- m] <> "cm" <> nl
      PdfLineWidth w -> fixed w <> " w" <> nl
      PdfLineCap c -> B.intDec c <> " J" <> nl
      PdfLineJoin j -> B.intDec j <> " j" <> nl
      PdfMiterLimit m -> fixed m <> " M" <> nl
      PdfDash ds off ->
        "[" <> mconcat (zipWith (\i d -> (if i == (0 :: Int) then mempty else sp) <> fixed d) [0 ..] ds) <> "] " <> fixed off <> " d" <> nl
      PdfFillColorSpace cs -> "/" <> B.byteString (TE.encodeUtf8 cs) <> " cs" <> nl
      PdfFillProcessColor c -> "/DeviceCMYK cs " <> process c <> "sc" <> nl
      PdfFillRgbColor c -> "/GolemSRGB cs " <> rgb c <> " sc" <> nl
      PdfStrokeColorSpace cs -> "/" <> B.byteString (TE.encodeUtf8 cs) <> " CS" <> nl
      PdfStrokeProcessColor c -> "/DeviceCMYK CS " <> process c <> "SC" <> nl
      PdfStrokeRgbColor c -> "/GolemSRGB CS " <> rgb c <> " SC" <> nl
      PdfProcessShading geometry stops ->
        "/Sh" <> B.intDec (names Map.! Gradient geometry (CmykGradient stops)) <> " sh" <> nl
      PdfRgbShading geometry stops ->
        "/Sh" <> B.intDec (names Map.! Gradient geometry (RgbGradient stops)) <> " sh" <> nl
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
      DrawPdfOps ops -> DrawPdfOps (map screenOp ops)
      item -> item
    screenOp = \case
      PdfFillProcessColor c -> PdfFillRgbColor (rgb c)
      PdfStrokeProcessColor c -> PdfStrokeRgbColor (rgb c)
      PdfProcessShading geometry stops -> PdfRgbShading geometry [(at, rgb c) | (at, c) <- stops]
      op -> op
