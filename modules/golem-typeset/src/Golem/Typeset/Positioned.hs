-- | Positioned bases and attachments between layout and PDF drawing
-- (root ADR 0597). Coordinates are relative to the parent, with y up.
module Golem.Typeset.Positioned
  ( PositionedGroup (..),
    PositionedMetrics (..),
    PositionedSource (..),
    Placement (..),
    PositionedChild (..),
    PositionedGlyph (..),
    positionedMarks,
  )
where

import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty)
import Data.Text (Text)
import Golem.Geometry (Rect)
import Golem.Length (Sp)
import Golem.Pdf qualified as P

-- | Values supplied by the composer. The logical dimensions do not
-- change when the ink of an attachment extends beyond them.
data PositionedMetrics = PositionedMetrics
  { positionedAdvance :: !Sp,
    positionedTop :: !Sp,
    positionedBottom :: !Sp,
    positionedInk :: !(Maybe Rect)
  }
  deriving stock (Eq, Show)

-- | The original text and its half-open character range in the input run.
data PositionedSource = PositionedSource
  { positionedRange :: !(Int, Int),
    positionedText :: !Text
  }
  deriving stock (Eq, Show)

data PositionedGroup = PositionedGroup
  { positionedBase :: !(NonEmpty Placement),
    positionedAttachments :: ![Placement],
    positionedMetrics :: !PositionedMetrics,
    positionedSource :: !(Maybe PositionedSource)
  }
  deriving stock (Eq, Show)

data Placement = Placement !(Sp, Sp) !PositionedChild
  deriving stock (Eq, Show)

data PositionedChild
  = PositionedRun !P.FontRef !Sp !P.RunStyle ![PositionedGlyph]
  | PositionedNested !PositionedGroup
  deriving stock (Eq, Show)

-- | Glyph ID in the font, original advance and positioned origin.
data PositionedGlyph = PositionedGlyph !Int !Sp !(Sp, Sp)
  deriving stock (Eq, Show)

-- | Paint the original glyphs. The outermost source-bearing group supplies
-- the replacement text, as PDF ActualText spans must not be nested.
positionedMarks :: (P.FontRef -> Int -> Int) -> (Sp, Sp) -> PositionedGroup -> [P.Mark]
positionedMarks code = drawGroup True
  where
    drawGroup allowText origin group =
      case positionedSource group of
        Just source | allowText -> [P.ActualText (positionedText source) (children False)]
        _ -> children allowText
      where
        children useText = concatMap (drawChild useText origin) (toList (positionedBase group) <> positionedAttachments group)
    drawChild allowText (x, y) (Placement (dx, dy) child) =
      case child of
        PositionedNested group -> drawGroup allowText origin group
        PositionedRun font size style glyphs ->
          let gs = [(code font g, fst origin + gx, snd origin + gy) | PositionedGlyph g _ (gx, gy) <- glyphs]
           in [P.StyledGlyphRun style font size gs]
      where
        origin = (x + dx, y + dy)
