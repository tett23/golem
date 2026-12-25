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
    LabelRun (..),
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

-- | A part of a label and its size, as a multiple of the size of the type of the figure (root ADR 0804).
data LabelRun = LabelRun
  { lrScale :: !Double,
    lrPart :: !LabelPart
  }
  deriving stock (Eq, Show)

-- | One line of the text of a node.
data TikzLabel = TikzLabel
  { -- | the start of the line on its baseline
    tlAt :: !Point,
    {- | the a, b, c and d of the turn and the scaling about 'tlAt', of
    glyphs whose y goes up, as in the text matrix of PDF: (x, y) goes to
    (a x + c y, b x + d y)
    -} tlMatrix :: !(Double, Double, Double, Double),
    tlRole :: !Text,
    tlColor :: !CmykColor,
    tlOpacity :: !Double,
    tlClip :: ![Segment],
    tlContent :: ![LabelRun]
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
