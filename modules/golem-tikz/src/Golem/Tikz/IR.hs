-- | Figure IR types for TikZ drawings (root ADR 0642).
module Golem.Tikz.IR
  ( Point,
    CmykColor (..),
    LineCapStyle (..),
    LineJoinStyle (..),
    LineStyle (..),
    Segment (..),
    TikzPath (..),
    LabelPart (..),
    TikzLabel (..),
    TikzItem (..),
    TikzFigure (..),
    TikzDiagnostic (..),
  )
where

import Data.Text (Text)
import Golem.Syntax.Span (SrcSpan)

type Point = (Double, Double)

-- | CMYK colour components in [0, 1] scaled by 10000 (0.01% steps, matching golem-color).
data CmykColor = CmykColor
  { ccCyan :: !Int,
    ccMagenta :: !Int,
    ccYellow :: !Int,
    ccBlack :: !Int
  }
  deriving stock (Eq, Show)

data LineCapStyle = TikzCapButt | TikzCapRound | TikzCapSquare
  deriving stock (Eq, Show)

data LineJoinStyle = TikzJoinMiter | TikzJoinRound | TikzJoinBevel
  deriving stock (Eq, Show)

data LineStyle = LineStyle
  { lsDash :: ![Double],
    lsDashPhase :: !Double,
    lsCap :: !LineCapStyle,
    lsJoin :: !LineJoinStyle
  }
  deriving stock (Eq, Show)

data Segment
  = Move !Point
  | Line !Point
  | Curve !Point !Point !Point
  | Close
  deriving stock (Eq, Show)

data TikzPath = TikzPath
  { tpShape :: ![Segment],
    tpStroke :: !(Maybe CmykColor),
    tpFill :: !(Maybe CmykColor),
    tpWidth :: !Double,
    tpLineStyle :: !LineStyle,
    tpOpacity :: !Double,
    tpClip :: ![Segment]
  }
  deriving stock (Eq, Show)

data LabelPart
  = Literal !Text
  | Formula !Text
  deriving stock (Eq, Show)

data TikzLabel = TikzLabel
  { tlAt :: !Point,
    tlRole :: !Text,
    tlContent :: ![LabelPart]
  }
  deriving stock (Eq, Show)

data TikzItem
  = PathItem !TikzPath
  | LabelItem !TikzLabel
  deriving stock (Eq, Show)

data TikzFigure = TikzFigure
  { tfWidth :: !Double,
    tfHeight :: !Double,
    -- | from the bottom of the box up to the baseline of the line it stands in, 0 in a figure of its own (root ADR 0786)
    tfBaseline :: !Double,
    tfItems :: ![TikzItem]
  }
  deriving stock (Eq, Show)

data TikzDiagnostic = TikzDiagnostic
  { tdCode :: !Text,
    tdSpan :: !SrcSpan,
    tdMessage :: !Text,
    tdRelated :: ![(SrcSpan, Text)]
  }
  deriving stock (Eq, Show)
