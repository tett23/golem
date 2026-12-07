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

{- | Paint the original glyphs with the text-drawing operators of their
fonts. The outermost source-bearing group supplies the replacement text,
as PDF ActualText spans must not be nested. Adjacent runs of one font,
size and style are one text object, and a run without synthetic styles
is drawn without saving the graphics state, so the font stays set where
the span ends: readers such as Poppler size the replacement text by it.
-}
positionedMarks :: (P.FontRef -> Int -> Int) -> (Sp, Sp) -> PositionedGroup -> [P.Mark]
positionedMarks code = drawGroup True
  where
    drawGroup allowText origin group =
      case positionedSource group of
        Just source | allowText -> [P.ActualText (positionedText source) (children False)]
        _ -> children allowText
      where
        children useText = merged (concatMap (drawChild useText origin) (toList (positionedBase group) <> positionedAttachments group))
    drawChild allowText (x, y) (Placement (dx, dy) child) =
      case child of
        PositionedNested group -> map Left (drawGroup allowText origin group)
        PositionedRun font size style glyphs ->
          [Right ((font, size, style), [(code font g, fst origin + gx, snd origin + gy) | PositionedGlyph g _ (gx, gy) <- glyphs])]
      where
        origin = (x + dx, y + dy)
    merged = \case
      Right (key, gs) : Right (key', gs') : rest | key == key' -> merged (Right (key, gs <> gs') : rest)
      Right ((font, size, style), gs) : rest -> runMark style font size gs : merged rest
      Left mark : rest -> mark : merged rest
      [] -> []

-- | A run drawn as the rest of the PDF draws one of its style.
runMark :: P.RunStyle -> P.FontRef -> Sp -> [(Int, Sp, Sp)] -> P.Mark
runMark style font size gs
  | P.rsSlant style /= 0 || P.rsEmbolden style /= 0 || P.rsRotated style = P.StyledGlyphRun style font size gs
  | P.rsScale style /= 1000 = P.ScaledGlyphRun font size (P.rsScale style) gs
  | otherwise = P.GlyphRun font size gs
