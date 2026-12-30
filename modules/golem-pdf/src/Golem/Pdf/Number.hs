{- | Numbers in PDF syntax (golem-pdf ADR 0001): sp converted to pt,
rounded to four decimals half to even with integer arithmetic, trailing
zeros removed. 'showRationalDigits' also writes the matrices of PDF
figures, whose entries are small (golem-pdf ADR 0008). 'hex4' and
'decimal10' write the glyph codes and the xref offsets with a Builder,
the bytes Text.Printf wrote (docs/adr ADR 0254).
-}
module Golem.Pdf.Number
  ( Sp (..),
    spToPt,
    spToPtBuilder,
    showRational4Builder,
    showRationalDigits,
    hex4,
    decimal10,
    writeFixed4,
  )
where

import Data.Bits (shiftR, (.&.))
import Data.ByteString.Builder qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.Int (Int64)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Word (Word16, Word8)
import Golem.Length (Sp (..), ptText)
import Golem.Length.Decimal (showRationalDigits)

-- | Sp as pt, at most four decimals (docs/adr ADR 0103).
spToPt :: Sp -> Text
spToPt = ptText

-- | 'spToPt' written directly to a 'B.Builder' without intermediate 'Text' (root ADR 0727).
spToPtBuilder :: Sp -> B.Builder
spToPtBuilder (Sp v)
  | abs v <= 900000000000000 =
      let num64 = fromIntegral v * (10000 :: Int64)
          (q, m) = num64 `divMod` 65536
          rounded = case compare (2 * m) 65536 of
            LT -> q
            GT -> q + 1
            EQ -> if even q then q else q + 1
       in writeFixed4Int64 rounded
  | otherwise = showRational4Builder (v % 65536)

-- | 'showRationalDigits 4' written directly to a 'B.Builder' without intermediate 'Text' (root ADR 0727).
showRational4Builder :: Rational -> B.Builder
showRational4Builder r
  | q < 0 = B.char7 '-' <> writeFixed4NonNegInteger (negate q)
  | otherwise = writeFixed4NonNegInteger q
  where
    scaled = r * 10000
    n = numerator scaled
    d = denominator scaled
    (q0, m) = n `divMod` d
    q = case compare (2 * m) d of
      LT -> q0
      GT -> q0 + 1
      EQ -> if even q0 then q0 else q0 + 1

-- | An amount in units of the fourth decimal.
writeFixed4 :: Int -> B.Builder
writeFixed4 = writeFixed4Int64 . fromIntegral

writeFixed4Int64 :: Int64 -> B.Builder
writeFixed4Int64 x
  | x < 0 =
      if x == minBound
        then B.char7 '-' <> writeFixed4NonNegInteger (negate (toInteger x))
        else B.char7 '-' <> writeFixed4NonNegInt64 (negate x)
  | otherwise = writeFixed4NonNegInt64 x

writeFixed4NonNegInt64 :: Int64 -> B.Builder
writeFixed4NonNegInt64 x =
  let (i, f) = x `quotRem` 10000
   in B.int64Dec i <> writeFrac4 (fromIntegral f)

writeFixed4NonNegInteger :: Integer -> B.Builder
writeFixed4NonNegInteger x
  | x <= toInteger (maxBound :: Int64) = writeFixed4NonNegInt64 (fromInteger x)
  | otherwise =
      let (i, f) = x `quotRem` 10000
       in B.integerDec i <> writeFrac4 (fromInteger f)

writeFrac4 :: Int -> B.Builder
writeFrac4 0 = mempty
writeFrac4 f =
  let d1 = f `quot` 1000
      r1 = f `rem` 1000
      d2 = r1 `quot` 100
      r2 = r1 `rem` 100
      d3 = r2 `quot` 10
      d4 = r2 `rem` 10
      dot = B.char7 '.'
      digit d = B.word8 (fromIntegral (0x30 + d))
   in if d4 /= 0
        then dot <> digit d1 <> digit d2 <> digit d3 <> digit d4
        else
          if d3 /= 0
            then dot <> digit d1 <> digit d2 <> digit d3
            else
              if d2 /= 0
                then dot <> digit d1 <> digit d2
                else dot <> digit d1

{- | A glyph code as four upper-case hexadecimal digits, the bytes of
printf "%04X" (docs/adr ADR 0254): each nibble from the top, 0-9 then A-F.
-}
hex4 :: Word16 -> B.Builder
hex4 g = digit 12 <> digit 8 <> digit 4 <> digit 0
  where
    digit :: Int -> B.Builder
    digit s = B.word8 (hexDigit (fromIntegral ((g `shiftR` s) .&. 0xF)))
    hexDigit :: Word8 -> Word8
    hexDigit d = if d < 10 then 0x30 + d else 0x37 + d

{- | A non-negative number in at least ten decimal digits, zeros first:
the bytes of printf "%010d" (docs/adr ADR 0254), for the offsets of the
xref table.
-}
decimal10 :: Int -> B.Builder
decimal10 n = B.byteString (BC.replicate (10 - digits n) '0') <> B.intDec n
  where
    digits :: Int -> Int
    digits k = if k < 10 then 1 else 1 + digits (k `div` 10)
