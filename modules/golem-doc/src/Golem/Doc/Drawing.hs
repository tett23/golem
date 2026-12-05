{- | A drawing returned to the layout by Emet (root ADR 0579). Coordinates
are in points, with the origin at the top left.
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
    figureDrawingSource,
    isFigureDrawingSource,
  )
where

import Data.Text (Text)
import Data.Text qualified as T

type DeclaredDrawing = Drawing Text Text

type ResolvedDrawing = Drawing ProcessColor Shading

type ProcessColor = (Int, Int, Int, Int)

data Drawing color gradient = Drawing !Rational !Rational !Text ![Item color gradient]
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

-- | The reference to a native drawing placed by an explicit @figure.
-- The drawing table also holds drawings produced by standalone block calls.
figureDrawingSource :: Text -> Text
figureDrawingSource = (figureDrawingPrefix <>)

isFigureDrawingSource :: Text -> Bool
isFigureDrawingSource = T.isPrefixOf figureDrawingPrefix

figureDrawingPrefix :: Text
figureDrawingPrefix = "golem-figure:"
