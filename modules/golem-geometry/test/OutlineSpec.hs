-- | The outlines a die cuts (root ADR 0843).
module OutlineSpec (tests) where

import Control.Monad (forM_)
import Data.Ratio (denominator, numerator, (%))
import Golem.Geometry
import Golem.Geometry.Outline
import Golem.Geometry.Polygon (Bezier, RPoint, chordDistance2)
import Golem.Length (Sp (..))
import Hedgehog (forAll, property, (===))
import Hedgehog qualified as H
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit (assertBool, assertEqual, testCase, (@?=))
import Test.Tasty.Hedgehog (testProperty)

tests :: TestTree
tests =
  testGroup
    "outlines (root ADR 0843)"
    [ testProperty "root ADR 0843 I6: a flattened curve stays within the tolerance" . property $ do
        points <- forAll (Gen.list (Range.singleton 4) ((,) <$> coordinate <*> coordinate))
        case points of
          [p0, p1, p2, p3] -> do
            let vertices = outlinePolygon (SubPath p0 [CurveTo p1 p2 p3] False)
                curve = (exact p0, exact p1, exact p2, exact p3)
                ts = parameters curve vertices
            H.annotateShow vertices
            -- the vertices are on the curve, in order from its start to its end
            length ts === length vertices
            (take 1 ts, drop (length ts - 1) ts) === ([0], [1])
            [ (t, a, b)
              | ((t0, t1), (a, b)) <- zip (zip ts (drop 1 ts)) (zip vertices (drop 1 vertices)),
                k <- [1 .. 3],
                let t = t0 + (t1 - t0) * (k % 4),
                chordDistance2 a b (at curve t) > dieTolerance * dieTolerance
              ]
              === []
          _ -> H.failure,
      testCase "root ADR 0843 I6: an outline without curves is its own polygon" $
        outlinePolygon (closed [(0, 0), (10, 0), (10, 7), (0, 7)]) @?= [(0, 0), (10, 0), (10, 7), (0, 7)],
      testCase "root ADR 0843 I7: what crosses or touches itself is not simple" $ do
        let is expected name points = assertEqual name expected (simplePolygon (outlinePolygon (closed points)))
        is True "a rectangle" [(0, 0), (10, 0), (10, 7), (0, 7)]
        is True "a rectangle closed twice" [(0, 0), (10, 0), (10, 7), (0, 7), (0, 0)]
        is True "a point on a side" [(0, 0), (5, 0), (10, 0), (10, 7), (0, 7)]
        is True "an L" [(0, 0), (10, 0), (10, 5), (5, 5), (5, 10), (0, 10)]
        is False "an 8" [(0, 0), (10, 10), (10, 0), (0, 10)]
        is False "a corner on another side" [(0, 0), (10, 0), (10, 10), (5, 0), (0, 10)]
        is False "a corner on a corner" [(0, 0), (5, 5), (10, 0), (10, 10), (5, 5), (0, 10)]
        is False "a side back over the one before" [(0, 0), (10, 0), (5, 0), (5, 5)]
        is False "a line" [(0, 0), (10, 0)]
        is False "a point" [(0, 0), (0, 0)],
      testCase "root ADR 0843 I7: a curve that crosses itself is not simple" $ do
        simplePolygon (outlinePolygon (SubPath (0, 0) [CurveTo (30000000, 20000000) (-20000000, 20000000) (10000000, 0)] True)) @?= False
        simplePolygon (outlinePolygon (SubPath (0, 0) [CurveTo (0, 20000000) (10000000, 20000000) (10000000, 0)] True)) @?= True,
      testCase "root ADR 0843 I7: polygons that share a point touch" $ do
        let square x y = outlinePolygon (closed [(x, y), (x + 10, y), (x + 10, y + 10), (x, y + 10)])
        polygonsTouch (square 0 0) (square 10 10) @?= True
        polygonsTouch (square 0 0) (square 11 10) @?= False
        polygonsTouch (square 0 0) (square 5 5) @?= True
        polygonsTouch (square 0 0) (outlinePolygon (closed [(2, 2), (4, 2), (4, 4)])) @?= False
        insidePolygon (square 0 0) (2, 2) @?= True
        insidePolygon (square 0 0) (12, 2) @?= False,
      testCase "root ADR 0843 I8: the distance of a line from a rectangle, and whether it goes through" $ do
        let rect = Rect 0 0 10 10
        rectDistance2 rect ((13, -5), (13, 20)) @?= 9
        rectDistance2 rect ((13, 14), (20, 14)) @?= 25
        rectDistance2 rect ((10, -5), (10, 20)) @?= 0
        rectDistance2 rect ((4, 4), (5, 5)) @?= 0
        entersRect rect ((10, -5), (10, 20)) @?= False
        entersRect rect ((9, -5), (9, 20)) @?= True
        entersRect rect ((4, 4), (5, 5)) @?= True
        entersRect rect ((5, 10), (5, 20)) @?= False
        entersRect rect ((5, 9), (5, 20)) @?= True
        entersRect rect ((20, 0), (0, 20)) @?= False
        entersRect rect ((19, 0), (0, 19)) @?= True,
      testCase "root ADR 0843: the arc of a rounded corner is within 0.03% of the radius" $ do
        let r = 1000000
            polygon = outlinePolygon (roundedRect (Rect 0 0 4000000 5000000) (Sp r) [TopRight])
            centre = (3000000, 4000000)
            distance2 (x, y) = (x - fst centre) ^ (2 :: Int) + (y - snd centre) ^ (2 :: Int)
            arc = [p | p@(x, y) <- polygon, x >= 3000000, y >= 4000000]
        assertBool "a curve" (length arc > 8)
        forM_ arc $ \p -> assertBool (show p) (abs (distance2 p / toRational (r * r) - 1) < 6 % 10000)
        [p | p@(x, y) <- polygon, x < 3000000 || y < 4000000] @?= [(0, 5000000), (4000000, 0), (0, 0)]
    ]
  where
    coordinate = Sp <$> Gen.integral (Range.linearFrom 0 (-15000000) 15000000)

closed :: [Point] -> SubPath
closed points = SubPath start (map LineTo rest) True
  where
    (start, rest) = case points of
      p : ps -> (p, ps)
      [] -> error "no points"

exact :: Point -> RPoint
exact (Sp x, Sp y) = (toRational x, toRational y)

-- | The point of a curve of whole control points, by the polynomials of Bernstein over the denominator of the parameter.
at :: Bezier -> Rational -> RPoint
at (p0, p1, p2, p3) t = (each fst, each snd)
  where
    (n, d) = (numerator t, denominator t)
    u = d - n
    each f = (u * u * u * whole (f p0) + 3 * u * u * n * whole (f p1) + 3 * u * n * n * whole (f p2) + n * n * n * whole (f p3)) % (d * d * d)
    whole = numerator

-- | The parameter of each vertex, until one is not on the curve: a piece of halving is 1 / 2^k long and starts at a multiple of its length.
parameters :: Bezier -> [RPoint] -> [Rational]
parameters curve vertices = case vertices of
  v : rest | v == at curve 0 -> 0 : go 0 rest
  _ -> []
  where
    go _ [] = []
    go t (v : rest) = case [t' | k <- [0 .. 40 :: Int], denominator t <= 2 ^ k, let t' = t + 1 / 2 ^ k, t' <= 1, at curve t' == v] of
      t' : _ -> t' : go t' rest
      [] -> []
