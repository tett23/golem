-- | Figure IR types for TikZ drawings (root ADR 0642, 0837).
module Golem.Tikz.IR
  ( Point,
    CmykColor (..),
    TikzColor (..),
    processColor,
    tikzPlates,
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

import Control.DeepSeq (NFData)
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Doc.Drawing (PrintInks (..))
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Span (FileId, SrcSpan)

type Point = (Double, Double)

-- | CMYK colour components in [0, 1] scaled by 10000 (0.01% steps, matching golem-color).
data CmykColor = CmykColor
  { ccCyan :: !Int,
    ccMagenta :: !Int,
    ccYellow :: !Int,
    ccBlack :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A colour with what the PDF for print paints it with (root ADR 0837): the
process colour is that of the PDF for the screen and of SVG, and the plates
or the overprint of its swatch are nothing for a plain process colour, and
in a picture that is not for print.
-}
data TikzColor = TikzColor
  { tcProcess :: !CmykColor,
    tcPrint :: !(Maybe PrintInks)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

processColor :: CmykColor -> TikzColor
processColor c = TikzColor c Nothing

-- | The names of the plates of a colour; none for a process colour.
tikzPlates :: TikzColor -> [Text]
tikzPlates c = [name | Just inks <- [tcPrint c], (name, _, _) <- piPlates inks]

data LineCapStyle = TikzCapButt | TikzCapRound | TikzCapSquare
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data LineJoinStyle = TikzJoinMiter | TikzJoinRound | TikzJoinBevel
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data LineStyle = LineStyle
  { lsDash :: ![Double],
    lsDashPhase :: !Double,
    lsCap :: !LineCapStyle,
    lsJoin :: !LineJoinStyle
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Segment
  = Move !Point
  | Line !Point
  | Curve !Point !Point !Point
  | Close
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data TikzPath = TikzPath
  { tpShape :: ![Segment],
    tpStroke :: !(Maybe TikzColor),
    tpFill :: !(Maybe TikzColor),
    tpWidth :: !Double,
    tpLineStyle :: !LineStyle,
    tpOpacity :: !Double,
    tpClip :: ![Segment]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data LabelPart
  = Literal !Text
  | Formula !Text
  | -- | a piece of a formula, from 0, between the places where a line can break in it (root ADR 0805)
    FormulaPiece !Int !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A part of a label (root ADR 0804, 0805).
data LabelRun = LabelRun
  { {- | where it starts from the start of the line, in a line that the line
    breaking of the body made; 'Nothing' for a part right after the one
    before it, whose type is set as one string, without the spacing of a line
    -} lrX :: !(Maybe Double),
    -- | its size, as a multiple of the size of the type of the figure
    lrScale :: !Double,
    -- | the names of its character styles, the outermost first
    lrStyle :: ![Text],
    lrPart :: !LabelPart
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | One line of the text of a node.
data TikzLabel = TikzLabel
  { -- | the start of the line on its baseline
    tlAt :: !Point,
    {- | the a, b, c and d of the turn and the scaling about 'tlAt', of
    glyphs whose y goes up, as in the text matrix of PDF: (x, y) goes to
    (a x + c y, b x + d y)
    -} tlMatrix :: !(Double, Double, Double, Double),
    tlRole :: !Text,
    tlColor :: !TikzColor,
    tlOpacity :: !Double,
    tlClip :: ![Segment],
    tlContent :: ![LabelRun]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data TikzItem
  = PathItem !TikzPath
  | LabelItem !TikzLabel
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data TikzFigure = TikzFigure
  { tfWidth :: !Double,
    tfHeight :: !Double,
    -- | from the bottom of the box up to the baseline of the line it stands in, 0 in a figure of its own (root ADR 0786)
    tfBaseline :: !Double,
    tfItems :: ![TikzItem],
    -- | the lines of nodes of @text width@ that are longer than it: the statement of each, and by how much (root ADR 0805)
    tfOverfull :: ![(SrcSpan, Double)],
    -- | the file whose character styles its type has
    tfFile :: !FileId
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data TikzDiagnostic = TikzDiagnostic
  { tdCode :: !Text,
    tdSpan :: !SrcSpan,
    tdMessage :: !Text,
    tdRelated :: ![(SrcSpan, Text)]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)
