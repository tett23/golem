{- | The glyphs of one font and size on one baseline shown by one TJ: a
number between two glyphs moves the second from where the width of the
first leaves it to where the marks put it. The widths are those of W and
W2 as written, and the position a reader reaches is kept exactly, so that
an error never adds up along a line.
-}
module Golem.Pdf.ShowText
  ( Advances,
    Flow (..),
    Precision (..),
    advances,
    showGlyphs,
    fixed4,
    shownExactly,
  )
where

import Data.ByteString.Builder qualified as B
import Data.Ratio (denominator, numerator, (%))
import Data.Vector.Unboxed qualified as U
import Golem.Length (Sp (..))
import Golem.Pdf.Number (hex4, writeFixed4)

{- | The advance of each glyph along its text in 10^-8 of 1/1000 em, and that
of a glyph without one. 'unknownAdvance' where the written width is not whole
in that unit: the glyph after it is placed by a Tm.
-}
data Advances = Advances !Int !(U.Vector Int)

unknownAdvance :: Int
unknownAdvance = minBound

advances :: Rational -> [(Int, Rational)] -> Advances
advances missing known = Advances (unit missing) (U.accum (\_ v -> v) (U.replicate size (unit missing)) [(g, unit w) | (g, w) <- known, g >= 0, g < size])
  where
    size = min 0x10000 (1 + maximum (0 : map fst known))
    unit w =
      let scaled = w * 100000000
       in if denominator scaled == 1 && abs w < 4000 then fromInteger (numerator scaled) else unknownAdvance

-- | The way the glyphs follow each other: along x, down in a vertical font, or down turned 90 degrees clockwise.
data Flow = Along | Down | TurnedDown
  deriving stock (Eq, Show)

data Precision = Precision
  { -- | decimals of the numbers of a TJ, 0 to 8
    prDecimals :: !Int,
    -- | how far a glyph may be from its place without a number, in 10^-7 pt
    prSlack :: !Int
  }
  deriving stock (Eq, Show)

-- | Positions a reader may be away from the marks, in pt: half of the last decimal of the numbers at the size, or the slack.
shownExactly :: Precision -> Sp -> Rational
shownExactly (Precision decimals slack) (Sp size) = max (toInteger slack % 10000000) (size % (65536 * 2000 * 10 ^ decimals))

-- | An amount in sp as pt in units of the fourth decimal, half to even, as it is written.
fixed4 :: Int -> Int
fixed4 v = case compare (2 * m) 65536 of
  LT -> q
  GT -> q + 1
  EQ -> if even q then q else q + 1
  where
    (q, m) = (v * 10000) `divMod` 65536

{- | The operators that show glyphs from one to before another, at their
origins in sp. Between BT and ET, with the font and the size set.
-}
showGlyphs :: Precision -> Advances -> Flow -> Int -> (Int -> Int) -> (Int -> Int) -> (Int -> Int) -> Int -> Int -> B.Builder
showGlyphs (Precision decimals slack) (Advances missing table) flow size codeAt xAt yAt = segments
  where
    size4 = fixed4 size
    usable = size4 >= 1000 && size4 <= 4000000
    matrix = if flow == TurnedDown then "0 -1 1 0 " else "1 0 0 1 " :: B.Builder
    step = 10 ^ (8 - decimals) :: Int
    slackUnits = slack * 100000000
    advance g = if g < U.length table then table U.! g else missing
    -- the place along the text and across it
    place i =
      let x = fixed4 (xAt i)
          y = fixed4 (yAt i)
       in if flow == Along then (x, y) else (negate y, x)
    code i = hex4 (fromIntegral (codeAt i))
    segments !from !to
      | from >= to = mempty
      | otherwise =
          let (along0, across0) = place from
              (next, moved, shown) = follow along0 across0 to from 0 False mempty
              glyphs = "<" <> code from <> shown <> ">"
           in matrix
                <> writeFixed4 (fixed4 (xAt from))
                <> " "
                <> writeFixed4 (fixed4 (yAt from))
                <> " Tm "
                <> (if moved then "[" <> glyphs <> "] TJ\n" else glyphs <> " Tj\n")
                <> segments next to
    -- the glyph shown last, and where it was put from the first in 10^-11 of the fourth decimal
    follow along0 across0 to !i !at !moved shown
      | next >= to || not usable || width == unknownAdvance || across /= across0 || abs distance > 20000000 = (next, moved, shown)
      | abs (wanted - (at + width * size4)) <= slackUnits = follow along0 across0 to next (at + width * size4) moved (shown <> code next)
      | number == 0 = follow along0 across0 to next (at + width * size4) moved (shown <> code next)
      | otherwise = follow along0 across0 to next (at + (width - number) * size4) True (shown <> ">" <> decimal (if flow == Down then negate number else number) <> "<" <> code next)
      where
        next = i + 1
        width = advance (codeAt i)
        (along, across) = place next
        distance = along - along0
        wanted = distance * 100000000000
        -- rounded once, to the last decimal written
        number = step * nearest (width * size4 - (wanted - at)) (size4 * step)
    nearest a b = (2 * a + b) `div` (2 * b)
    decimal v
      | v < 0 = "-" <> decimal (negate v)
      | otherwise =
          let (whole, part) = v `quotRem` 100000000
           in (if whole == 0 && part /= 0 then mempty else B.intDec whole) <> (if part == 0 then mempty else "." <> fraction part 10000000)
    fraction part unit
      | part == 0 = mempty
      | otherwise = let (d, r) = part `quotRem` unit in B.intDec d <> fraction r (unit `quot` 10 :: Int)
