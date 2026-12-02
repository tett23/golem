module Main (main) where

import Data.List (sort)
import Golem.Color

clamp :: Int -> Int
clamp = max 0 . min 255

assert :: (Eq a, Show a) => String -> a -> a -> IO ()
assert name expected actual = if expected == actual then pure () else error (name <> ": " <> show actual <> " /= " <> show expected)

expectJust :: String -> Maybe a -> a
expectJust _ (Just value) = value
expectJust name Nothing = error (name <> ": construction failed")

main :: IO ()
main = do
  let black = expectJust "black" (rgb 0 0 0)
      white = expectJust "white" (rgb 1 1 1)
      sample = expectJust "sample" (rgb (1 / 5) (2 / 5) (3 / 5))
      grayRgb = expectJust "gray" (rgb (1 / 2) (1 / 2) (1 / 2))
      sample8 = expectJust "sample8" (rgb8 51 102 153)
      sample16 = expectJust "sample16" (rgb16 13107 26214 39321)
  assert "root ADR 0474 I1, root ADR 0495 I3: black" (cmyk 0 0 0 1) (Just (rgbToCmyk black))
  assert "root ADR 0474 I1, root ADR 0495 I3: white" (cmyk 0 0 0 0) (Just (rgbToCmyk white))
  assert "root ADR 0474 I1, root ADR 0495 I3: sample" (cmyk (2 / 3) (1 / 3) 0 (2 / 5)) (Just (rgbToCmyk sample))
  assert "root ADR 0474 I7, root ADR 0495 I3: inverse" (rgb (1 / 5) (2 / 5) (3 / 5)) (Just (cmykToRgb (rgbToCmyk sample)))
  assert "root ADR 0474 I7, root ADR 0495 I3: gray inverse" grayRgb (cmykToRgb (rgbToCmyk grayRgb))
  assert "root ADR 0474 I2: rgb8" (170, 85, 0, 102) (cmyk8Components (rgb8ToCmyk8 sample8))
  assert "root ADR 0474 I2, root ADR 0495 I3: rgb16" (showCmyk16 (43690, 21845, 0, 26214)) (show (rgb16ToCmyk16 sample16))
  assert "root ADR 0474 I4: old screen" (184, 138, 92) (cmykPercentToRgb8 (20, 40, 60, 10))
  assert "root ADR 0474 I1: invalid" Nothing (rgb (-1) 0 0)
  assert "root ADR 0474 I1: invalid high" Nothing (cmyk 0 0 0 2)
  assert "root ADR 0474 I1: gray invalid" Nothing (gray (3 / 2))
  assert "root ADR 0474 I1: rgb8 invalid" Nothing (rgb8 0 0 256)
  assert "root ADR 0474 I1: rgb16 invalid" Nothing (rgb16 65536 0 0)
  mapM_ (\(r, g, b) -> assert "root ADR 0496 I2: rgb8Clamped brings each component into 0 to 255" (rgb8 (clamp r) (clamp g) (clamp b)) (Just (rgb8Clamped r g b))) [(r, g, b) | r <- [-1, 0, 1, 254, 255, 256], g <- [-300, 128, 300], b <- [0, 255]]
  assert "root ADR 0496 I2: Rgb8 is ordered by its components" [(0, 0, 1), (0, 1, 0), (1, 0, 0)] (map rgb8Components (sort [rgb8Clamped 1 0 0, rgb8Clamped 0 0 1, rgb8Clamped 0 1 0]))
  assert "root ADR 0474 I5, root ADR 0495 I3: neutral gray" (3 / 8) (neutralCmykGrayRaw (1 / 2) (1 / 4))
  assert "root ADR 0474 I4: CSS percentage" 128 (percentageToRgb8 50)
  assert "root ADR 0474 I4: PDF half-up" 1 (quantizeHalfUp 1 (1 / 2))
  assert "root ADR 0474 I2: inverse tie-even" (128, 0, 0, 253) (cmyk8Components (rgb8ToCmyk8 (expectJust "tie" (rgb8 1 2 2))))
  mapM_ compare8 [(r, g, b) | r <- [0, 1, 2, 51, 128, 255], g <- [0, 2, 51, 128, 255], b <- [0, 1, 51, 128, 255]]
  mapM_ compare16 [(r, g, b) | r <- [0, 1, 13107, 65535], g <- [0, 21845, 65535], b <- [0, 39321, 65535]]
  let sequence16 = iterate (\x -> (1103515245 * x + 12345) `mod` 65536) (47 :: Int)
  mapM_ compare16 (take 1024 (zip3 sequence16 (drop 1 sequence16) (drop 2 sequence16)))
  assert "root ADR 0474 I2: 16-bit product fits Word64" True (toInteger (65535 :: Int) ^ (2 :: Int) < 2 ^ (64 :: Int))
  putStrLn "root ADR 0474: 18 checks and 1210 integer parity cases passed"

{- | The components that 'rgbToCmyk' must give, written out in the test
(root ADR 0474 I1). 'rationalCmyk' checks that 'rgbToCmyk' gives exactly
these, so the integer parity compares against the product's own rational
result (root ADR 0495 I3).
-}
expectedCmyk :: (Rational, Rational, Rational) -> (Rational, Rational, Rational, Rational)
expectedCmyk (r, g, b)
  | v == 0 = (0, 0, 0, 1)
  | otherwise = ((v - r) / v, (v - g) / v, (v - b) / v, 1 - v)
  where
    v = max r (max g b)

rationalCmyk :: String -> Int -> (Int, Int, Int) -> (Rational, Rational, Rational, Rational)
rationalCmyk name top (r, g, b) =
  let unit x = fromIntegral x / fromIntegral top
      components@(c, m, y, k) = expectedCmyk (unit r, unit g, unit b)
      actual = rgbToCmyk (expectJust "rgb parity" (rgb (unit r) (unit g) (unit b)))
   in if cmyk c m y k == Just actual then components else error (name <> ": rgbToCmyk gave " <> show actual <> " /= " <> show components)

-- | The text that the derived 'Show' of 'Cmyk16' gives for these components.
showCmyk16 :: (Int, Int, Int, Int) -> String
showCmyk16 (c, m, y, k) = unwords ("Cmyk16" : map (\x -> showsPrec 11 x "") [c, m, y, k])

compare8 :: (Int, Int, Int) -> IO ()
compare8 (r, g, b) =
  let name = "root ADR 0474 I2, root ADR 0495 I3: 8-bit rational parity"
      actual = cmyk8Components (rgb8ToCmyk8 (expectJust "rgb8 parity" (rgb8 r g b)))
      (c, m, y, k) = rationalCmyk name 255 (r, g, b)
   in assert name (round (255 * c), round (255 * m), round (255 * y), round (255 * k)) actual

compare16 :: (Int, Int, Int) -> IO ()
compare16 (r, g, b) =
  let name = "root ADR 0474 I2, root ADR 0495 I3: 16-bit rational parity"
      actual = show (rgb16ToCmyk16 (expectJust "rgb16 parity" (rgb16 r g b)))
      (c, m, y, k) = rationalCmyk name 65535 (r, g, b)
   in assert name (showCmyk16 (round (65535 * c), round (65535 * m), round (65535 * y), round (65535 * k))) actual
