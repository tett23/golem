{- | Curves made polylines (root ADR 0437 I4): de Casteljau's halving until
both inner control points are within 1/4 sp of the chord.
-}
module FlattenSpec (tests) where

import Data.Ratio ((%))
import Golem.Geometry
import Golem.Geometry.Polygon
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit (assertBool, testCase, (@?=))
import Test.Tasty.Hedgehog (testProperty)

tests :: TestTree
tests =
  testGroup
    "flattening"
    [ testCase "the squared distance of a point to a chord" $ do
        chordDistance2 (0, 0) (10, 0) (5, 3) @?= 9
        chordDistance2 (0, 0) (10, 0) (13, 4) @?= 25
        chordDistance2 (0, 0) (0, 0) (3, 4) @?= 25,
      testCase "root ADR 0437 I4: the halves of a curve meet at its middle and keep its ends" $
        let (l@(a, _, _, m), r@(m', _, _, d)) = splitCurve ((0, 0), (0, 8), (8, 8), (8, 0))
         in do
              (a, m, m', d) @?= ((0, 0), (4, 6), (4, 6), (8, 0))
              assertBool (show (l, r)) (l /= r),
      testCase "root ADR 0437 I4: each piece of a quarter of a circle is flat within (1/4 sp)^2" $
        flatWithin (quarter 6553600),
      testCase "root ADR 0437 I4: each piece of an S curve is flat within (1/4 sp)^2" $
        flatWithin ((0, 0), (3000000, 4000000), (-1000000, 4000000), (2000000, 8000000)),
      testCase "root ADR 0437 I4: the pieces follow one another from the start to the end of the curve" $
        let b@(s, _, _, e) = quarter 655360
            ps = flatPieces b
         in do
              [p0 | (p0, _, _, _) <- take 1 ps] @?= [s]
              [p3 | (_, _, _, p3) <- drop (length ps - 1) ps] @?= [e]
              and (zipWith (\(_, _, _, p3) (p0, _, _, _) -> p3 == p0) ps (drop 1 ps)) @?= True,
      testCase "root ADR 0437 I4: a curve whose control points are on its chord is not split" $
        let b = ((0, 0), (1000, 0), (3000, 0), (4000, 0))
         in flatPieces b @?= [b],
      testCase "root ADR 0437 I4: a path is flattened to the ends of its pieces" $
        let p = Path [SubPath (0, 0) [LineTo (10, 0), CurveTo (10, 5) (10, 5) (10, 10)] True]
         in flattenPath p @?= [[(0, 0), (10, 0), (10, 10)]],
      testCase "root ADR 0437 I4: the pieces are those of halving in rationals, for every curve on a small grid" $
        let points = [(x, y) | x <- [0, 1 / 3, 7], y <- [0, 5 / 8, 2]]
            curves = [(a, b, c, d) | a <- take 3 points, b <- points, c <- points, d <- points]
         in take 1 [c | c <- curves, flatPieces c /= halvedInRationals c] @?= [],
      testCase "root ADR 0437 I4: the pieces are those of halving in rationals, at the tolerance and next to it" $
        let bow h = ((0, 0), (10, h), (20, h), (30, 0))
            past w = ((0, 0), (-w, 0), (30 + w, 0), (30, 0))
            curves = [f v | f <- [bow, past], v <- [1 / 4 - 1 / 1000000007, 1 / 4, 1 / 4 + 1 / 1000000007]]
         in do
              [length (flatPieces c) == 1 | c <- curves] @?= [True, True, False, True, True, False]
              map flatPieces curves @?= map halvedInRationals curves,
      testProperty "root ADR 0437 I4: the pieces are those of halving in rationals, for any curve" $ property $ do
        c <- forAll anyCurve
        flatPieces c === halvedInRationals c
    ]

-- | The definition of the pieces: halve while a control point is too far from the chord.
halvedInRationals :: Bezier -> [Bezier]
halvedInRationals b@(p0, p1, p2, p3)
  | chordDistance2 p0 p3 p1 <= flattenTolerance2 && chordDistance2 p0 p3 p2 <= flattenTolerance2 = [b]
  | otherwise = let (l, r) = splitCurve b in halvedInRationals l <> halvedInRationals r

-- | Curves of any size up to 2 pt whose coordinates have unlike denominators; some points are the same.
anyCurve :: Gen Bezier
anyCurve = do
  size <- Gen.element [1, 100, 131072]
  let coordinate = do
        d <- Gen.element [1, 8, 3, 1000, 99999, 10000000000]
        n <- Gen.integral (Range.linearFrom 0 (negate (size * d)) (size * d))
        pure (n % d)
  pool <- Gen.list (Range.linear 1 4) ((,) <$> coordinate <*> coordinate)
  let point = Gen.element pool
  (,,,) <$> point <*> point <*> point <*> point

flatWithin :: Bezier -> IO ()
flatWithin b =
  let ps = flatPieces b
      bad = [p | p@(s, c1, c2, e) <- ps, chordDistance2 s e c1 > flattenTolerance2 || chordDistance2 s e c2 > flattenTolerance2]
   in do
        flattenTolerance2 @?= 1 / 16
        assertBool "the curve is split" (length ps > 1)
        take 1 bad @?= []

-- | A quarter of a circle of the radius, as one cubic curve.
quarter :: Rational -> Bezier
quarter r =
  let k = 5522847498 / 10000000000 * r
   in ((r, 0), (r, k), (k, r), (0, r))
