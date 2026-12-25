{- | A drawing returned to the layout by Emet (root ADR 0579). Coordinates
are in points, with the origin at the top left.
-}
module Golem.Doc.Drawing
  ( Drawing (..),
    PdfOp (..),
    drawingSize,
    drawingAlt,
    Item (..),
    Fill (..),
    Stroke (..),
    Segment (..),
    Transform (..),
    DeclaredDrawing,
    ResolvedDrawing,
    ProcessColor,
    Paint (..),
    PrintInks (..),
    processPaint,
    Shading (..),
    figureDrawingSource,
    isFigureDrawingSource,
  )
where

import Control.DeepSeq (NFData)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)

type DeclaredDrawing = Drawing Text Text

type ResolvedDrawing = Drawing Paint Shading

type ProcessColor = (Int, Int, Int, Int)

{- | A swatch resolved: its process colour in percent, the alternate colour
of a swatch of plates, and what the PDF for print paints with instead
(root ADR 0792). The PDF for the screen, HTML and EPUB use the process
colour alone.
-}
data Paint = Paint
  { paintProcess :: !ProcessColor,
    paintPrint :: !(Maybe PrintInks)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The plates of a swatch in the order of their names, each with its
alternate colour and its tint, both from 0 to 65535, and the overprint of
strokes and fills and its mode. A process colour with overprint has no
plates.
-}
data PrintInks = PrintInks
  { piPlates :: ![(Text, ProcessColor, Int)],
    piOverprintStroke :: !Bool,
    piOverprintFill :: !Bool,
    piOverprintMode :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A process colour without overprint.
processPaint :: ProcessColor -> Paint
processPaint c = Paint c Nothing

data Drawing color gradient
  = Drawing !Rational !Rational !Text ![Item color gradient]
  | PdfProgram !Rational !Rational !Text ![PdfOp color gradient]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

drawingSize :: Drawing color gradient -> (Rational, Rational)
drawingSize = \case
  Drawing w h _ _ -> (w, h)
  PdfProgram w h _ _ -> (w, h)

drawingAlt :: Drawing color gradient -> Text
drawingAlt = \case
  Drawing _ _ alt _ -> alt
  PdfProgram _ _ alt _ -> alt

data PdfOp color gradient
  = PdfMove !Rational !Rational
  | PdfLine !Rational !Rational
  | PdfCurve !Rational !Rational !Rational !Rational !Rational !Rational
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
  | PdfConcatMatrix !Rational !Rational !Rational !Rational !Rational !Rational
  | PdfLineWidth !Rational
  | PdfLineCap !Int
  | PdfLineJoin !Int
  | PdfMiterLimit !Rational
  | PdfDash ![Rational] !Rational
  | PdfFillColorSpace !Text
  | PdfFillColor !color
  | PdfStrokeColorSpace !Text
  | PdfStrokeColor !color
  | PdfShading !gradient
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Item color gradient
  = Path !(Maybe (Fill color gradient)) !(Maybe (Stroke color)) ![Segment]
  | Group !Transform ![Item color gradient]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Fill color gradient = SolidFill !color | GradientFill !gradient
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Stroke color = Stroke !color !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Segment
  = MoveTo !(Rational, Rational)
  | LineTo !(Rational, Rational)
  | CurveTo !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | ClosePath
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Transform
  = Matrix !Rational !Rational !Rational !Rational !Rational !Rational
  | Rotate !Rational !Rational !Rational
  | Translate !Rational !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Shading
  = Axial !(Rational, Rational) !(Rational, Rational) ![(Rational, Paint)]
  | Concentric !(Rational, Rational) !Rational ![(Rational, Paint)]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | The reference to a native drawing placed by an explicit @figure.
The drawing table also holds drawings produced by standalone block calls.
-}
figureDrawingSource :: Text -> Text
figureDrawingSource = (figureDrawingPrefix <>)

isFigureDrawingSource :: Text -> Bool
isFigureDrawingSource = T.isPrefixOf figureDrawingPrefix

figureDrawingPrefix :: Text
figureDrawingPrefix = "golem-figure:"
