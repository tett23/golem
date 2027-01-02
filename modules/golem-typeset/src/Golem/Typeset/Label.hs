{- | The type of the labels of drawings, set in one line: that of the nodes
of TikZ pictures and that of the labels of the drawings of Emet (root ADR
0808). The arithmetic of the coordinates is the caller's: a part is placed
from a start with a function from em to a length.
-}
module Golem.Typeset.Label
  ( LabelPiece (..),
    SetPiece (..),
    setPiece,
    Placed (..),
    PlacedPart (..),
    placeParts,
    placePart,
    outlineSegments,
  )
where

import Data.List (mapAccumL)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR (MathExpr)
import Golem.Font (OutlineSegment (..))
import Golem.Math.Layout qualified as ML
import Golem.Math.Syntax (mathExprToNodes)
import Golem.Syntax.SameKey (SameKey)
import Golem.Typeset.Fonts (LoadedFonts (..), Shaped (..), Shaping (..))
import Golem.Typeset.Math (mathFontOf)
import Golem.Typeset.TextLayer (ClusterPart (..))

-- | A part of a label: text, or a formula.
data LabelPiece = TextPiece !Text | MathPiece !MathExpr

-- | A part with the glyphs of its fonts: the glyphs of a text, or the face of the formula and its box.
data SetPiece = SetText ![Shaped] | SetMath !Int !ML.Box

-- | A part in a role, set horizontally; nothing for a formula without a font for math.
setPiece :: LoadedFonts -> Text -> LabelPiece -> Maybe SetPiece
setPiece fonts role = \case
  TextPiece t -> Just (SetText (lfShape fonts (Shaping role False [] False) t))
  MathPiece expr -> (\mf -> SetMath (ML.mfFace mf) (ML.layoutInline mf (mathExprToNodes expr))) <$> mathFontOf fonts role

{- | What is drawn of a part: a glyph from the start of its advance, its
place and its offset from there and its size in em, y up; or a rule from
the start of the part, its bottom left, its width and its height in em.
-}
data Placed n
  = PlacedGlyph
      { pgStart :: !n,
        pgAt :: !(Rational, Rational),
        pgOffset :: !(Rational, Rational),
        pgSize :: !Rational,
        pgFace :: !Int,
        pgGlyph :: !Int,
        -- | the characters of the glyph; a space for a glyph of a formula that is known by the formula alone
        pgText :: !Text,
        pgCluster :: !ClusterPart
      }
  | PlacedRule !n !Rational !Rational !Rational !Rational
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | A part placed: where it starts and ends, what is drawn, and the characters of a formula no font has, with the face of the formula.
data PlacedPart n = PlacedPart
  { ppStart :: !n,
    ppEnd :: !n,
    ppItems :: ![Placed n],
    ppMissing :: ![(Int, Char)]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | The parts of a label one after another from a start, each with its lengths from em.
placeParts :: (Num n) => n -> [(Rational -> n, SetPiece)] -> [PlacedPart n]
placeParts = (snd .) . mapAccumL (\x (at, piece) -> let placed = placePart x at piece in (ppEnd placed, placed))

-- | A part of a label from a start, with its lengths from em.
placePart :: (Num n) => n -> (Rational -> n) -> SetPiece -> PlacedPart n
placePart x at = \case
  SetText shaped ->
    let (end, glyphs) = mapAccumL (\here g -> (here + at (shAdvance g), PlacedGlyph here (0, 0) (shOffset g) 1 (shFace g) (shGlyph g) (shText g) (shPart g))) x shaped
     in PlacedPart x end glyphs []
  SetMath face box -> PlacedPart x (x + at (ML.bW box)) (mapMaybe item (ML.bItems box)) [(face, c) | c <- ML.missingChars box]
  where
    item = \case
      ML.IGlyph gx gy s face g -> Just (PlacedGlyph x (gx, gy) (0, 0) s face g " " ClusterWhole)
      ML.INotdef gx gy s face t -> Just (PlacedGlyph x (gx, gy) (0, 0) s face 0 t ClusterWhole)
      ML.IRule rx ry w h -> Just (PlacedRule x rx ry w h)
      ML.IMissing _ -> Nothing

-- | An outline as the segments of a drawing, a quadratic curve as the cubic it is.
outlineSegments :: ((Rational, Rational) -> (Rational, Rational)) -> [OutlineSegment] -> [D.Segment]
outlineSegments at = go (0, 0)
  where
    go _ [] = []
    go cur (s : rest) = case s of
      OutlineMove p -> D.MoveTo (at p) : go p rest
      OutlineLine p -> D.LineTo (at p) : go p rest
      OutlineQuad c p ->
        let c1 = mix cur c
            c2 = mix p c
         in D.CurveTo (at c1) (at c2) (at p) : go p rest
      OutlineCubic a b p -> D.CurveTo (at a) (at b) (at p) : go p rest
      OutlineClose -> D.ClosePath : go cur rest
    mix (ax, ay) (cx, cy) = (ax + 2 / 3 * (cx - ax), ay + 2 / 3 * (cy - ay))
