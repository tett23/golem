-- | The fit of a tate-chu-yoko in its box (golem-driver ADR 0045), with fixed advances.
module TcySpec (tcyTests) where

import Control.Monad (replicateM)
import Golem.Typeset.Tcy (TcyFit (..), squeezed, tcyFit, trackedAdvances)
import Test.Tasty
import Test.Tasty.HUnit

-- | The size of the box: 10pt in sp.
s :: Integer
s = 10 * 65536

tcyTests :: [TestTree]
tcyTests =
  [ testCase "I4: W = s − 1 sp is not scaled" $
      tfScale (tcyFit s [s `div` 2, s `div` 2 - 1]) @?= 1000,
    testCase "I4: W = s is not scaled" $ do
      let f = tcyFit s [s `div` 2, s `div` 2]
      tfScale f @?= 1000
      tfWidth f @?= s,
    testCase "I4: W = s + 1 sp is scaled by ⌊1000 × s / W⌋, at most 999, and W' ≤ s" $ do
      let f = tcyFit s [s `div` 2, s `div` 2 + 1]
      tfScale f @?= fromInteger ((1000 * s) `div` (s + 1))
      assertBool (show f) (tfScale f <= 999 && tfWidth f <= s),
    testCase "I4: W = 2s is scaled by 500, W' = s" $ do
      let f = tcyFit s [s `div` 2, s `div` 2, s `div` 2, s `div` 2]
      tfScale f @?= 500
      tfWidth f @?= s,
    testCase "I4: W' ≤ s for every W from s to 4s in steps of 997 sp" $
      let bad = [w | w <- [s, s + 997 .. 4 * s], let f = tcyFit s [w], tfWidth f > s || (w > s && tfScale f /= fromInteger ((1000 * s) `div` w))]
       in bad @?= [],
    testCase "I2: the glyphs start at the scaled sums of the advances before them, in order" $ do
      let f = tcyFit s [s, s `div` 2, s]
      tfOffsets f @?= [0, squeezed (tfScale f) s, squeezed (tfScale f) (s + s `div` 2)]
      assertBool (show f) (and (zipWith (<) (tfOffsets f) (drop 1 (tfOffsets f)))),
    testCase "an empty tate-chu-yoko has no glyphs and no width" $
      tcyFit s [] @?= TcyFit 1000 0 [],
    -- root ADR 0507: the tracking inside, in thousandths of s, between two clusters and not after the last
    testCase "root ADR 0507: the tracking goes after each glyph that ends a cluster, but the last" $ do
      trackedAdvances 7 [(10, True), (20, False), (30, True), (40, True)] @?= [17, 20, 37, 40]
      trackedAdvances 7 [(10, True)] @?= [10]
      trackedAdvances 7 [] @?= [],
    testCase "root ADR 0507 I4: two glyphs of 0.4 s with a tracking of 100 inside are 0.9 s, not squeezed, inside the box of s" $ do
      let f = tcyFit s (trackedAdvances (thousandthsOf 100) [(2 * s `div` 5, True), (2 * s `div` 5, True)])
      tfScale f @?= 1000
      tfWidth f @?= 2 * (2 * s `div` 5) + thousandthsOf 100
      assertBool (show f) (tfWidth f <= s),
    testCase "root ADR 0507 I4, I5: two glyphs of 0.48 s with a tracking of 100 inside are wider than s and squeezed into it" $ do
      let w = 2 * (12 * s `div` 25) + thousandthsOf 100
          f = tcyFit s (trackedAdvances (thousandthsOf 100) [(12 * s `div` 25, True), (12 * s `div` 25, True)])
      assertBool (show w) (w > s)
      tfScale f @?= fromInteger ((1000 * s) `div` w)
      assertBool (show f) (tfWidth f <= s),
    testCase "root ADR 0507 I4, I5: every 0 to 3 glyphs of 0.3 s to 0.6 s with a tracking of -1000, 0, 100 or 10000: inside the box, squeezed exactly when wider" $
      let advances = [3 * s `div` 10, s `div` 2, 3 * s `div` 5]
          glyphs = concat [replicateM n advances | n <- [0 .. 3]]
          bad =
            [ (t, as, f)
            | t <- [-1000, 0, 100, 10000],
              as <- glyphs,
              let tracked = trackedAdvances (thousandthsOf t) [(a, True) | a <- as]
                  w = sum tracked
                  f = tcyFit s tracked,
              tfWidth f > s || (w > s) /= (tfScale f /= 1000) || w /= sum as + toInteger (max 0 (length as - 1)) * thousandthsOf t
            ]
       in bad @?= []
  ]
  where
    thousandthsOf :: Integer -> Integer
    thousandthsOf t = (t * s) `div` 1000
