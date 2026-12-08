{- | A drawing returned to the layout by Emet: the items of the layout IR
(root ADR 0579), or the typed PDF drawing operators of @Pdf.Program@ (root
ADR 0580). Coordinates are in points, with the origin at the top left.
-}
module Golem.Doc.Drawing
  ( Drawing (..),
    Item (..),
    Fill (..),
    Stroke (..),
    Segment (..),
    Transform (..),
    DeclaredDrawing,
    ResolvedDrawing,
    ProcessColor,
    Shading (..),
    Operator (..),
    Winding (..),
    Cap (..),
    Join (..),
    drawingSize,
    drawingAlt,
    figureDrawingSource,
    isFigureDrawingSource,
  )
where

import Data.Text (Text)
import Data.Text qualified as T

type DeclaredDrawing = Drawing Text Text

type ResolvedDrawing = Drawing ProcessColor Shading

type ProcessColor = (Int, Int, Int, Int)

data Drawing color gradient
  = Drawing !Rational !Rational !Text ![Item color gradient]
  | -- | the width, the height, the alt text and the operators in their order (root ADR 0580)
    Program !Rational !Rational !Text ![Operator color gradient]
  deriving stock (Eq, Show)

-- | The width and the height of a drawing, in points.
drawingSize :: Drawing color gradient -> (Rational, Rational)
drawingSize = \case
  Drawing w h _ _ -> (w, h)
  Program w h _ _ -> (w, h)

drawingAlt :: Drawing color gradient -> Text
drawingAlt = \case
  Drawing _ _ alt _ -> alt
  Program _ _ alt _ -> alt

{- | A PDF drawing operator (root ADR 0580): the construction of a path (m
l c h re), its painting (S f f* B B* n) or clip (W n, W* n), a group (q, an
optional cm, Q), the state of the line, the colours of swatches, and a
shading of a gradient.
-}
data Operator color gradient
  = OpMoveTo !(Rational, Rational)
  | OpLineTo !(Rational, Rational)
  | OpCurveTo !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | OpClosePath
  | -- | the corner, the width and the height
    OpRectangle !(Rational, Rational) !Rational !Rational
  | OpStroke
  | OpFill !Winding
  | OpFillStroke !Winding
  | OpEndPath
  | OpClip !Winding
  | OpGroup !(Maybe Transform) ![Operator color gradient]
  | OpLineWidth !Rational
  | OpLineCap !Cap
  | OpLineJoin !Join
  | OpMiterLimit !Rational
  | -- | the lengths of the dashes and gaps, and the phase
    OpDash ![Rational] !Rational
  | OpFillColor !color
  | OpStrokeColor !color
  | OpShade !gradient
  deriving stock (Eq, Show)

data Winding = NonZero | EvenOdd
  deriving stock (Eq, Show)

data Cap = ButtCap | RoundCap | SquareCap
  deriving stock (Eq, Show)

data Join = MiterJoin | RoundJoin | BevelJoin
  deriving stock (Eq, Show)

data Item color gradient
  = Path !(Maybe (Fill color gradient)) !(Maybe (Stroke color)) ![Segment]
  | Group !Transform ![Item color gradient]
  deriving stock (Eq, Show)

data Fill color gradient = SolidFill !color | GradientFill !gradient
  deriving stock (Eq, Show)

data Stroke color = Stroke !color !Rational
  deriving stock (Eq, Show)

data Segment
  = MoveTo !(Rational, Rational)
  | LineTo !(Rational, Rational)
  | CurveTo !(Rational, Rational) !(Rational, Rational) !(Rational, Rational)
  | ClosePath
  deriving stock (Eq, Show)

data Transform
  = Matrix !Rational !Rational !Rational !Rational !Rational !Rational
  | Rotate !Rational !Rational !Rational
  | Translate !Rational !Rational
  deriving stock (Eq, Show)

data Shading
  = Axial !(Rational, Rational) !(Rational, Rational) ![(Rational, ProcessColor)]
  | Concentric !(Rational, Rational) !Rational ![(Rational, ProcessColor)]
  deriving stock (Eq, Show)

{- | The reference to a native drawing placed by an explicit @figure.
The drawing table also holds drawings produced by standalone block calls.
-}
figureDrawingSource :: Text -> Text
figureDrawingSource = (figureDrawingPrefix <>)

isFigureDrawingSource :: Text -> Bool
isFigureDrawingSource = T.isPrefixOf figureDrawingPrefix

figureDrawingPrefix :: Text
figureDrawingPrefix = "golem-figure:"
