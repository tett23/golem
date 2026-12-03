{- | Lines along a path (root ADR 0525): the length of a polyline, the
dashes and dots fitted to it, the half periods of a wave, the lines of
several lines and the before side of the border of a frame.
-}
module AlongSpec (tests) where

import Golem.Geometry
import Golem.Geometry.Along
import Golem.Length (Sp (..))
import Test.Tasty
import Test.Tasty.HUnit (assertBool, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "lines along a path"
    [ testGroup
        "polylines"
        [ testCase "the integer square root is toward zero" $
            map isqrt [0, 1, 2, 3, 4, 8, 9, 10, 99, 100, 101] @?= [0, 1, 1, 1, 2, 2, 3, 3, 9, 10, 10],
          testCase "the length of a segment of 3 by 4 is 5, of 1 by 1 is 1" $ do
            segmentLength (0, 0) (3, 4) @?= 5
            segmentLength (0, 0) (1, 1) @?= 1,
          testCase "the length of a closed polyline counts the segment back to its start" $ do
            polylineLength False [(0, 0), (10, 0), (10, 10)] @?= 20
            polylineLength True [(0, 0), (10, 0), (10, 10), (0, 10)] @?= 40,
          testCase "the points of a polyline at one place are made one, a closed one not repeating its start" $ do
            polylineOf (SubPath (0, 0) [LineTo (0, 0), LineTo (10, 0), LineTo (10, 0)] False) @?= [(0, 0), (10, 0)]
            polylineOf (SubPath (0, 0) [LineTo (10, 0), LineTo (10, 10), LineTo (0, 0)] True) @?= [(0, 0), (10, 0), (10, 10)],
          testCase "a subpath whose points are all at one place has no length" $ do
            zeroLength (SubPath (5, 5) [LineTo (5, 5)] False) @?= True
            zeroLength (SubPath (5, 5) [CurveTo (5, 5) (5, 6) (5, 5)] False) @?= False
        ],
      testGroup
        "root ADR 0525 I4: dashes fitted to a length"
        [ testCase "root ADR 0525 I4: open, |n × d' + (n − 1) × g' − L| <= n sp" $
            let bad =
                  [ (len, d, g, f)
                  | d <- [1 .. 12],
                    g <- [1 .. 12],
                    len <- [1 .. 160],
                    let f@(DashFit n d' g') = dashFit False (Sp len) (Sp d) (Sp g),
                    n < 1 || abs (n * unSp d' + (n - 1) * unSp g' - len) > n
                  ]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I4: closed, |n × (d' + g') − L| <= n sp" $
            let bad =
                  [ (len, d, g, f)
                  | d <- [1 .. 12],
                    g <- [1 .. 12],
                    len <- [1 .. 160],
                    let f@(DashFit n d' g') = dashFit True (Sp len) (Sp d) (Sp g),
                    n < 1 || abs (n * (unSp d' + unSp g') - len) > n
                  ]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I4: an open path of length d has one dash" $
            dfCount (dashFit False 300 300 200) @?= 1,
          testCase "root ADR 0525 I4: a closed path shorter than d + g has one dash" $
            dfCount (dashFit True 400 300 200) @?= 1,
          testCase "root ADR 0525 I4: the dashes of a rule spec: (L + g) / (d + g) rounded half up" $
            map (\l -> dfCount (dashFit False l 3 2)) [3, 4, 8, 13] @?= [1, 1, 2, 3]
        ],
      testGroup
        "root ADR 0525 I5: dots fitted to a length"
        [ testCase "root ADR 0525 I5: open, two dots or more, |(n − 1) × s − (L − w)| <= n sp" $
            let bad =
                  [ (len, w, g, f)
                  | w <- [1 .. 10],
                    g <- [1 .. 10],
                    len <- [w .. 150],
                    let f@(DotFit n s _ _) = dotFit False (Sp len) (Sp w) (Sp g),
                    n >= 2,
                    abs ((n - 1) * unSp s - (len - w)) > n
                  ]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I5: open, the first dot's centre is w/2 from the start" $
            let bad =
                  [ (len, w, g, f)
                  | w <- [2, 4 .. 10],
                    g <- [1 .. 10],
                    len <- [w .. 150],
                    let f@(DotFit n s pr ps) = dotFit False (Sp len) (Sp w) (Sp g),
                    n >= 2,
                    -- a dot of a dash of no length is at s − phase; a square dot of length w starts at its phase 0
                    s - pr /= Sp (w `div` 2) || ps /= 0
                  ]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I5: an open path of length w has one dot, its centre at L/2" $
            let DotFit n s pr _ = dotFit False 400 400 800
             in do
                  n @?= 1
                  -- round dots: the dash of no length at s − phase
                  s - pr @?= 200,
          testCase "root ADR 0525 I5: one dot of each kind has its centre at L/2" $
            let DotFit n s pr ps = dotFit False 400 200 800
             in do
                  n @?= 1
                  s - pr @?= 200
                  -- square dots: the dash of length w starts at s − phase
                  s - ps + 100 @?= 200,
          testCase "root ADR 0525 I5: closed, |n × s − L| <= n sp" $
            let bad =
                  [ (len, w, g, f)
                  | w <- [1 .. 10],
                    g <- [1 .. 10],
                    len <- [1 .. 150],
                    let f@(DotFit n s _ _) = dotFit True (Sp len) (Sp w) (Sp g),
                    n < 1 || abs (n * unSp s - len) > n
                  ]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I5: the dots of a circle, the sum of the distances within n sp of L" $
            let ps = polylineOf (circle 6553600)
                len = polylineLength True ps
                DotFit n s _ _ = dotFit True len 65536 131072
             in assertBool (show (n, s, len)) (abs (n * unSp s - unSp len) <= n)
        ],
      testGroup
        "root ADR 0525 I10: the half periods of a wave"
        [ testCase "root ADR 0525 I10: a closed path has an even number of half periods" $
            let bad = [(len, w) | w <- [1 .. 12], len <- [1 .. 200], odd (waveHalves True (Sp len) (Sp w))]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I10: an open path has the half periods of a rule spec" $
            map (\l -> waveHalves False l 10) [10, 29, 30, 50] @?= [1, 1, 2, 3],
          testCase "root ADR 0525 I10: a circle whose rule would give an odd m has m + 1 half periods" $
            let ps = polylineOf (circle 6553600)
                len = polylineLength True ps
                w = foldr const 65536 [Sp w' | w' <- [65536 ..], odd (waveHalves False len (Sp w'))]
                Path subs = wavePath True w ps
             in do
                  waveHalves True len w @?= waveHalves False len w + 1
                  map (length . subSegments) subs @?= [fromInteger (waveHalves True len w)]
                  map subClosed subs @?= [True]
        ],
      testGroup
        "root ADR 0525 I6: the lines of several lines"
        [ testCase "root ADR 0525 I6: thick-thin puts the thick line on the before side" $
            case multiLines 400 [2, 1, 1] of
              [(o1, w1), (o2, w2)] -> do
                assertBool "the first is farther toward the before side" (o1 > o2)
                (w1, w2) @?= (200, 100)
              other -> assertBool (show other) False,
          testCase "root ADR 0525 I6: thin-thick puts the thin line on the before side" $
            case multiLines 400 [1, 1, 2] of
              [(o1, w1), (o2, w2)] -> do
                assertBool "the first is farther toward the before side" (o1 > o2)
                (w1, w2) @?= (100, 200)
              other -> assertBool (show other) False,
          testCase "root ADR 0525 I6: the lines of the styles of several lines, by their number" $
            map (length . multiLines 600) [[1, 1, 1], [2, 1, 2], [2, 1, 1, 1, 2], [1, 1, 1, 1, 1]] @?= [2, 2, 3, 3],
          testCase "root ADR 0525 I6: the lines stay inside the band centred on the path" $
            let bad =
                  [ (w, r, l)
                  | w <- [4 .. 40],
                    r <- [[1, 1, 1], [2, 1, 2], [2, 1, 1], [1, 1, 2], [2, 1, 1, 1, 2], [1, 1, 2, 1, 1], [1, 1, 1, 1, 1]],
                    l@(o, Sp lw) <- multiLines (Sp w) r,
                    o + toRational lw / 2 > toRational w / 2 || o - toRational lw / 2 < negate (toRational w / 2)
                  ]
             in take 1 bad @?= [],
          testCase "root ADR 0525 I6: a polyline going right moved toward its before side goes up (y up)" $
            offsetPolyline False 100 10 [(0, 0), (100, 0)] @?= [(0, 10), (100, 10)],
          testCase "root ADR 0525 I6: a corner of the moved polyline is the crossing of the moved segments" $
            offsetPolyline False 100 10 [(0, 0), (100, 0), (100, 100)] @?= [(0, 10), (90, 10), (90, 100)],
          testCase "root ADR 0525 I6: a sharp corner farther than the limit joins the ends of the moved segments" $
            offsetPolyline False 20 10 [(0, 0), (1000, 0), (0, 10)] @?= [(0, 10), (1000, 10), (1000, -10), (0, 0)],
          testCase "root ADR 0525 I6: the border of a frame has the outside before, clockwise or counterclockwise" $
            let ccw = [(0, 0), (100, 0), (100, 100), (0, 100)]
                cw = [(0, 0), (0, 100), (100, 100), (100, 0)]
                shapeOf ps = Path [SubPath s (map LineTo rest) True | s : rest <- [ps]]
                grown ps = offsetPolyline True 100 10 (outsideFirst (shapeOf ps) ps)
             in do
                  bounds (grown ccw) @?= (-10, -10, 110, 110)
                  bounds (grown cw) @?= (-10, -10, 110, 110)
        ]
    ]
  where
    bounds ps = (minimum (map fst ps), minimum (map snd ps), maximum (map fst ps), maximum (map snd ps))

-- | A circle of radius r round the origin, of four cubic curves.
circle :: Sp -> SubPath
circle (Sp r) =
  let k = (r * 5523) `div` 10000
      p x y = (Sp x, Sp y)
   in SubPath
        (p r 0)
        [ CurveTo (p r k) (p k r) (p 0 r),
          CurveTo (p (-k) r) (p (-r) k) (p (-r) 0),
          CurveTo (p (-r) (-k)) (p (-k) (-r)) (p 0 (-r)),
          CurveTo (p k (-r)) (p r (-k)) (p r 0)
        ]
        True
