-- | What painting covers and shares (root ADR 0838).
module PaintedSpec (tests) where

import Golem.Geometry (FillRule (..), LineCap (..), LineJoin (..))
import Golem.Geometry.Painted
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog

rect :: Rational -> Rational -> Rational -> Rational -> Shape
rect x y w h = filled NonZero [[(x, y), (x + w, y), (x + w, y + h), (x, y + h)]]

identity :: Affine
identity = Affine 1 0 0 1 0 0

pen :: Pen
pen = Pen 10 ButtCap MiterJoin 10 [] 0

-- | The box around the parts of a region; nothing when it has no area.
regionBounds :: Region -> Maybe Box
regionBounds r = case regionParts r of
  [] -> Nothing
  bs -> Just (Box (minimum [x | Box x _ _ _ <- bs]) (minimum [y | Box _ y _ _ <- bs]) (maximum [x | Box _ _ x _ <- bs]) (maximum [y | Box _ _ _ y <- bs]))

bounds :: Shape -> Maybe Box
bounds s = regionBounds (region [s])

tests :: TestTree
tests =
  testGroup
    "what painting covers (root ADR 0838)"
    [ testCase "root ADR 0838 I3: rectangles overlap when they share a positive area" $
        sequence_
          [ assertEqual (show (x, y, w, h)) (x < 10 && x + w > 0 && y < 10 && y + h > 0) (overlap (region [rect 0 0 10 10]) (region [rect x y w h]))
          | x <- [-12 .. 11],
            y <- [-3, -2, -1, 0, 9, 10, 11],
            w <- [1, 2, 30],
            h <- [1, 2]
          ],
      testCase "root ADR 0838 I3: an edge off its place by the digits of a matrix still only touches" $ do
        overlap (region [rect 0 0 10 10]) (region [rect (10 - 1 / 100) 0 10 10]) @?= False
        overlap (region [rect 0 0 10 10]) (region [rect 9 0 10 10]) @?= True,
      testCase "root ADR 0838 I3: a triangle touches along its slope" $ do
        let lower = filled NonZero [[(0, 0), (10, 0), (0, 10)]]
            upper d = filled NonZero [[(10 - d, 10 - d), (10 - d, -d), (-d, 10 - d)]]
        overlap (region [lower]) (region [upper 0]) @?= False
        overlap (region [lower]) (region [upper 1]) @?= True
        overlap (region [lower]) (region [rect 6 6 4 4]) @?= False,
      testCase "root ADR 0838 I3: crossing bars overlap, though no corner is in the other" $
        overlap (region [rect 0 4 20 2]) (region [rect 9 (-5) 2 20]) @?= True,
      testCase "root ADR 0838 I3: a hole and a clip are not covered" $ do
        let square a b = [(a, a), (b, a), (b, b), (a, b)]
            ring rule = filled rule [square 0 30, square 10 20]
        overlap (region [ring EvenOdd]) (region [rect 10 10 10 10]) @?= False
        overlap (region [ring NonZero]) (region [rect 10 10 10 10]) @?= True
        overlap (region [rect 0 0 30 30, rect 0 0 10 30]) (region [rect 10 0 10 30]) @?= False
        regionBounds (region [rect 0 0 30 30, rect 5 (-5) 10 20]) @?= Just (Box 5 0 15 15)
        regionBounds (region [ring EvenOdd, rect 5 12 40 2]) @?= Just (Box 5 12 30 14),
      testCase "root ADR 0838: a stroke covers its width, its corners and its ends" $ do
        let straight cap = bounds (stroked identity pen {penCap = cap} [Line False [(0, 0), (100, 0)]])
        map straight [ButtCap, RoundCap, SquareCap] @?= map Just [Box 0 (-5) 100 5, Box (-5) (-5) 105 5, Box (-5) (-5) 105 5]
        bounds (stroked identity pen [Line True [(0, 0), (100, 0), (100, 50), (0, 50)]]) @?= Just (Box (-5) (-5) 105 55)
        let elbow join' = overlap (region [stroked identity pen {penJoin = join'} [Line False [(0, 0), (100, 0), (100, 50)]]]) (region [rect 104 (-5) 1 1])
        map elbow [MiterJoin, BevelJoin, RoundJoin] @?= [True, False, False]
        bounds (stroked (Affine 2 0 0 3 7 0) pen [Line False [(7, 0), (207, 0)]]) @?= Just (Box 7 (-15) 207 15)
        bounds (stroked (Affine 1 0 0 0 0 0) pen [Line False [(0, 0), (9, 0)]]) @?= Nothing,
      testCase "root ADR 0838: a dashed stroke leaves its gaps" $ do
        let dashes cap = region [stroked identity pen {penCap = cap, penDash = [10, 20], penPhase = 5} [Line False [(0, 0), (100, 0)]]]
            covered cap = [x | x <- [0, 5 .. 95], overlap (dashes cap) (region [rect x (-1) 5 2])]
        covered ButtCap @?= [0, 25, 30, 55, 60, 85, 90]
        covered SquareCap @?= [0, 5, 20, 25, 30, 35, 50, 55, 60, 65, 80, 85, 90, 95]
        let dots = region [stroked identity pen {penCap = RoundCap, penDash = [0, 20]} [Line False [(0, 0), (100, 0)]]]
        [x | x <- [0, 1 .. 40], overlap dots (region [rect x (-1) 1 2])] @?= [0 .. 4] <> [15 .. 24] <> [35 .. 40],
      testCase "root ADR 0838: a matrix and its inverse" $ do
        let m = Affine 2 1 (-3) 5 7 (-11)
        fmap (andThen m) (inverse m) @?= Just identity
        transform (Affine 2 0 0 2 0 0 `andThen` Affine 1 0 0 1 5 0) (1, 1) @?= (7, 2),
      testProperty "root ADR 0838 I3: the parts of two polygons and a clip share an area exactly when the polygons do in it" . property $ do
        let point = (,) <$> coordinate <*> coordinate
            coordinate = fromInteger <$> Gen.integral (Range.linearFrom 0 (-20) 20)
            shape = filled <$> Gen.element [NonZero, EvenOdd] <*> Gen.list (Range.linear 1 2) (Gen.list (Range.linear 3 6) point)
        a <- forAll shape
        b <- forAll shape
        let both = regionParts (region [a, b])
        (not (null both), not (null both)) === (overlap (region [a]) (region [b]), overlap (region [b]) (region [a]))
        -- cutting the plane in cells of 2 finds nothing outside the parts, and something in the box of each part
        let cells = [(x, y) | x <- [-20, -18 .. 18], y <- [-20, -18 .. 18]]
            hit (x, y) = overlap (region [a, b]) (region [rect x y 2 2])
            near (x, y) (Box x0 y0 x1 y1) = x < x1 && x + 2 > x0 && y < y1 && y + 2 > y0
        [c | c <- cells, hit c, not (any (near c) both)] === []
        any hit cells === not (null both),
      testProperty "root ADR 0838 I3: strokes overlap exactly when their outlines taken whole share an area" . property $ do
        let coordinate = fromInteger <$> Gen.integral (Range.linearFrom 0 (-20) 20)
            point = (,) <$> coordinate <*> coordinate
            line = Line <$> Gen.bool <*> Gen.list (Range.linear 2 5) point
            drawn = do
              width <- fromInteger <$> Gen.integral (Range.linear 1 6)
              cap <- Gen.element [ButtCap, RoundCap, SquareCap]
              join' <- Gen.element [MiterJoin, RoundJoin, BevelJoin]
              stroked identity pen {penWidth = width, penCap = cap, penJoin = join'} <$> Gen.list (Range.linear 1 2) line
            area = filled <$> Gen.element [NonZero, EvenOdd] <*> Gen.list (Range.linear 1 2) (Gen.list (Range.linear 3 6) point)
        a <- forAll drawn
        b <- forAll (Gen.choice [area, drawn])
        clip <- forAll (Gen.list (Range.linear 0 1) area)
        overlap (region (a : clip)) (region [b]) === not (null (regionParts (region (a : b : clip)))),
      testProperty "the reach of a stroke holds its bounds" . property $ do
        let small = fromInteger <$> Gen.integral (Range.linearFrom 0 (-9) 9)
            thin = (/ 7) . fromInteger <$> Gen.integral (Range.linear 0 99)
            line = Line <$> Gen.bool <*> Gen.list (Range.linear 1 5) ((,) . (/ 3) <$> small <*> small)
        matrix <- forAll (Affine <$> small <*> small <*> small <*> small <*> small <*> small)
        drawn <-
          forAll $
            Pen
              <$> thin
              <*> Gen.element [ButtCap, RoundCap, SquareCap]
              <*> Gen.element [MiterJoin, RoundJoin, BevelJoin]
              <*> Gen.element [1, 2, 10, 1000, 1001, 1000000]
              <*> Gen.element [[], [2, 1], [0, 3]]
              <*> thin
        found <- forAll (region . (: []) . stroked matrix drawn <$> Gen.list (Range.linear 1 2) line)
        case regionBounds found of
          Nothing -> success
          Just inner@(Box x0 y0 x1 y1) -> do
            annotateShow inner
            reach <- evalMaybe (regionReach found)
            let Box u0 v0 u1 v1 = reach
            annotateShow reach
            assert (u0 <= x0 && v0 <= y0 && u1 >= x1 && v1 >= y1)
    ]
