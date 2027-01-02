{- | The bases of ruby that PDFKit does not give to screen readers (root ADR
0891). In vertical text it gives a base the stretch of the line from the
end of the character before it, or the start of the base, to its own end,
or the start of the reading, and drops a base whose stretch has no length.
What PDFKit does is inferred from its results, not read from its source.
-}
module Golem.Typeset.RubyExtent (dropsRubyBase) where

import Data.Maybe (listToMaybe)
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P

-- | A character of vertical text in ten-thousandths of a point, as the PDF writes it: its start along the line, where it is across it, and its size.
data Place = Place !Integer !Integer !Integer

{- | Whether PDFKit drops the base of a ruby of vertical text: the glyphs of
the marks before the base, the last first, the marks of the base, and those
of its readings. The character before counts when it is on the axis of the
line, within a point, as the reading of another ruby and a mark of kenten
are not. The end of a character is its start and its size, not its advance.
-}
dropsRubyBase :: [[P.Mark]] -> [P.Mark] -> [P.Mark] -> Bool
dropsRubyBase before base reading = case (places base, places reading) of
  (firstBase@(Place start _ _) : rest, Place readingStart _ _ : _) ->
    let end = endOf (foldl (\_ p -> p) firstBase rest)
        -- twice the places, so that the middle of two is a whole number
        from = maybe (2 * start) (middle start) (listToMaybe [e | p <- take 1 (concatMap (reverse . places) before), onAxis firstBase p, let e = endOf p, e > start])
        to = if readingStart < end then middle readingStart end else 2 * end
     in abs (to - from) <= 2 * hundredth
  _ -> False
  where
    middle = (+)
    endOf (Place start _ size) = start + size
    onAxis (Place _ a _) (Place _ b _) = abs (a - b) < 100 * hundredth
    hundredth = 100

-- | The glyphs of the marks of a run, in the order drawn.
places :: [P.Mark] -> [Place]
places = concatMap $ \case
  P.GlyphRun _ size glyphs -> run size glyphs
  P.ScaledGlyphRun _ size _ glyphs -> run size glyphs
  P.RotatedGlyphRun _ size glyphs -> run size glyphs
  P.StyledGlyphRun _ _ size glyphs -> run size glyphs
  P.TransformedGlyphRun _ size _ glyphs -> run size [(g, x, y) | (_, g, x, y) <- glyphs]
  P.Saved marks -> places marks
  P.ActualText _ marks -> places marks
  P.ConcealableGlyphs _ _ marks -> places marks
  P.PendingText _ marks -> places marks
  P.PdfKitFormula _ _ _ marks -> places marks
  _ -> []
  where
    run size glyphs = [Place (negate (written y)) (written x) (written size) | (_, x, y) <- glyphs]
    -- rounded as the PDF writes a length, so that the decision is that of the numbers in the PDF
    written (Sp v) = round (toRational v * 10000 / 65536)
