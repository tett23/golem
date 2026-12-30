{- | The colours and the lines a drawing paints with, for the checks of
golem preflight (root ADR 0794). A colour or a line width that is set and
not painted with is not among them.
-}
module Golem.Pdf.DrawingUse
  ( DrawingUse (..),
    drawingUse,
    thinnestLine,
    swatchUse,
    weightOnPaper,
  )
where

import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Golem.Length (Sp (..))
import Golem.Pdf.Drawing
import Golem.Pdf.Gradient
import Golem.Pdf.Import (ColorUse (..))
import Golem.Pdf.Swatch

data DrawingUse = DrawingUse
  { -- | the colour spaces painted with, each time; a swatch of plates has none, as G09020 checks the plates
    duSpaces :: [ColorUse],
    -- | the swatches painted with, each time
    duPaints :: [Swatch],
    -- | the width of each line, the matrix of its groups and the plates it is on (root ADR 0838)
    duLines :: [(Linear, Rational, [Text])]
  }
  deriving stock (Eq, Show)

instance Semigroup DrawingUse where
  DrawingUse a b c <> DrawingUse a' b' c' = DrawingUse (a <> a') (b <> b') (c <> c')

instance Monoid DrawingUse where
  mempty = DrawingUse [] [] []

-- | The part a b c d of a matrix [a b c d e f].
data Linear = Linear !Rational !Rational !Rational !Rational
  deriving stock (Eq, Ord, Show)

-- | The product of matrices: the inner one, then the outer one.
times :: Linear -> Linear -> Linear
times (Linear a b c d) (Linear a' b' c' d') =
  Linear (a * a' + b * c') (a * b' + b * d') (c * a' + d * c') (c * b' + d * d')

within :: [Rational] -> Linear -> Linear
within matrix outer = case matrix of
  a : b : c : d : _ -> times (Linear a b c d) outer
  _ -> outer

-- | The graphics state of an operator program that its painting operators read.
data Pen = Pen
  { peFill :: !DrawingUse,
    peStroke :: !DrawingUse,
    peWidth :: !Rational,
    peMatrix :: !Linear
  }

drawingUse :: Drawing -> DrawingUse
drawingUse = foldMap (item (Linear 1 0 0 1)) . drItems
  where
    item matrix = \case
      DrawPath paint _ -> foldMap (const rgb) (ppFill paint) <> foldMap (\s -> rgb <> line [] matrix (psWidth s)) (ppStroke paint)
      DrawGradient {} -> rgb
      DrawProcessPath fill stroke _ -> foldMap swatchUse fill <> foldMap (\(sw, w) -> swatchUse sw <> line (platesOf [sw]) matrix w) stroke
      DrawProcessGradient _ colors _ -> gradientUse colors
      DrawGroup inner _ items -> foldMap (item (within inner matrix)) items
      -- a form starts in GolemSRGB ('drawingContent') and with lines of width 1 (ISO 32000-1 8.4.1)
      DrawPdfOps ops -> program (Pen rgb rgb 1 matrix, []) ops
    line plates matrix width = mempty {duLines = [(matrix, width, plates)]}
    platesOf swatches = [name | sw <- swatches, (SpotInk name _, tint) <- swatchInks sw, tint /= 0]
    program _ [] = mempty
    program state@(pen, _) (op : rest) = painted pen op <> program (after state op) rest
    painted pen = \case
      PdfFill -> peFill pen
      PdfFillEvenOdd -> peFill pen
      PdfStroke -> stroked pen
      PdfFillStroke -> peFill pen <> stroked pen
      PdfFillStrokeEvenOdd -> peFill pen <> stroked pen
      PdfProcessShading _ colors -> gradientUse colors
      PdfRgbShading {} -> rgb
      _ -> mempty
    stroked pen = peStroke pen <> line (platesOf (duPaints (peStroke pen))) (peMatrix pen) (peWidth pen)
    after (pen, stack) = \case
      PdfSaveState -> (pen, pen : stack)
      PdfRestoreState | saved : outer <- stack -> (saved, outer)
      PdfConcatMatrix inner -> (pen {peMatrix = within inner (peMatrix pen)}, stack)
      PdfLineWidth width -> (pen {peWidth = width}, stack)
      PdfFillColorSpace name -> (pen {peFill = spaceUse name}, stack)
      PdfFillProcessColor sw -> (pen {peFill = swatchUse sw}, stack)
      PdfFillRgbColor _ -> (pen {peFill = rgb}, stack)
      PdfStrokeColorSpace name -> (pen {peStroke = spaceUse name}, stack)
      PdfStrokeProcessColor sw -> (pen {peStroke = swatchUse sw}, stack)
      PdfStrokeRgbColor _ -> (pen {peStroke = rgb}, stack)
      _ -> (pen, stack)

rgb :: DrawingUse
rgb = inSpace UseRgb

inSpace :: ColorUse -> DrawingUse
inSpace space = mempty {duSpaces = [space]}

-- | The first colour of a colour space by its name; the others a program may name are RGB.
spaceUse :: Text -> DrawingUse
spaceUse = \case
  "DeviceGray" -> inSpace UseGray
  "DeviceCMYK" -> inSpace UseCmyk
  _ -> rgb

swatchUse :: Swatch -> DrawingUse
swatchUse sw = mempty {duSpaces = [UseCmyk | null (swatchInks sw)], duPaints = [sw]}

-- | A gradient of plates has the process colorants when a stop is a process colour ('swatchGradient').
gradientUse :: GradientColors -> DrawingUse
gradientUse colors = case colors of
  RgbGradient _ -> rgb
  CmykGradient _ -> stops [UseCmyk]
  PlateGradient _ inks _ -> stops [UseCmyk | any isProcessInk inks]
  where
    stops spaces = mempty {duSpaces = spaces, duPaints = gradientSwatches colors}

{- | The thinnest line of a drawing on the paper, of the lines whose plates are
asked for (root ADR 0838; a line of a process colour has none), placed at a
scale along its width and its height in sp a unit; nothing without a line.
-}
thinnestLine :: ([Text] -> Bool) -> (Rational, Rational) -> DrawingUse -> Maybe Sp
thinnestLine wanted (sx, sy) use
  | Map.null widths = Nothing
  | otherwise = Just (minimum [lineWeight (times matrix (Linear sx 0 0 sy)) width | (matrix, width) <- Map.toList widths])
  where
    widths = Map.fromListWith min [(matrix, width) | (matrix, width, plates) <- duLines use, wanted plates]

-- | A width on the paper, by the part a b c d of the matrix it is in and the scale of 'thinnestLine': the size of the type of a label (root ADR 0808).
weightOnPaper :: (Rational, Rational, Rational, Rational) -> (Rational, Rational) -> Rational -> Sp
weightOnPaper (a, b, c, d) (sx, sy) = lineWeight (times (Linear a b c d) (Linear sx 0 0 sy))

{- | The width of a line times the smallest singular value of its matrix,
rounded to sp with halves up. With S = a² + b² + c² + d² and D = ad − bc,
twice the square of the weight is p − √(p² − 4e), where p = w²S and
e = w⁴D². So the weight is k/2 or more when k² ≤ 2p and
4k²p − k⁴ ≤ 16e: no root is taken.
-}
lineWeight :: Linear -> Rational -> Sp
lineWeight (Linear a b c d) width = Sp (search 0 (until (not . reaches) (* 2) 1))
  where
    p = width * width * (a * a + b * b + c * c + d * d)
    e = (width * width * (a * d - b * c)) ^ (2 :: Int)
    -- whether the weight is n − 1/2 or more, for n from 1
    reaches n =
      let k2 = (2 * n - 1) * (2 * n - 1) :: Integer
       in k2 % 1 <= 2 * p && (4 * k2) % 1 * p - (k2 * k2) % 1 <= 16 * e
    -- the largest that reaches, between one that does (or 0) and one that does not
    search low high
      | high - low <= 1 = low
      | reaches middle = search middle high
      | otherwise = search low middle
      where
        middle = (low + high) `div` 2
