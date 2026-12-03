{- | The tracking inside a ruby (root ADR 0507): between two adjacent
base characters the base-tracking of [composition.ruby], between two
adjacent reading characters of a segment the tracking of its reading
look, and nothing after the last. The outer tracking stays outside.

Every character here has a fixed advance: a base character an em of the
size, 1000 sp, and a reading character an em of the reading, 500 sp. A
ruby with no neighbour does not overhang, so the width of its box, less
the tracking after it ('bcEdgeEnd' gives that back), is the larger of the
sums of the advances of its base and of its reading.
-}
module InsideTrackingSpec (tests) where

import Control.Monad (forM_)
import Data.Text qualified as T
import Fixtures (sp)
import Golem.Doc.IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look
import Golem.Layout.Ruby (RubyStyle (..), defaultRubyStyle)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "the tracking inside ruby (root ADR 0507)"
    [ testCase "root ADR 0507 I2: a base of n characters with base-tracking t is (n − 1) × t × size / 1000 longer than with 0" $
        forM_ [0 .. 3] $ \n -> forM_ trackings $ \t ->
          (n, t, inner (env t 0 Nothing) [ruby n 0]) @?= (n, t, [base n t]),
      testCase "root ADR 0507 I2, I3: every base of 0 to 3 characters and reading of 0 to 3, with every base-tracking and reading tracking" $
        forM_ [0 .. 3] $ \n -> forM_ [0 .. 3] $ \m -> forM_ trackings $ \t -> forM_ trackings $ \r ->
          (n, m, t, r, inner (env t 0 (Just r)) [ruby n m]) @?= (n, m, t, r, [max (base n t) (reading m r)]),
      testCase "root ADR 0507 I2: a base of one character does not change with base-tracking = 100" $
        inner (env 100 0 Nothing) [ruby 1 0] @?= inner (env 0 0 Nothing) [ruby 1 0],
      testCase "root ADR 0507 I2: a base of two characters with base-tracking = 100 is 0.1 em longer" $
        inner (env 100 0 Nothing) [ruby 2 0] @?= [2100],
      testCase "root ADR 0507 I2: base-tracking = 100 between the two segments of a mono ruby, nothing after the last" $ do
        widths (env 100 0 Nothing) (mono 2) @?= [1100, 1000]
        natural (env 100 0 Nothing) (mono 2) @?= 2100,
      testCase "root ADR 0507 I2: the base of a mono ruby of 1 to 3 segments with every base-tracking, with the outer tracking after each box" $
        forM_ [1 .. 3] $ \k -> forM_ trackings $ \t -> forM_ [0, 100] $ \o -> do
          (k, t, o, widths (env t o Nothing) (mono k)) @?= (k, t, o, map toInteger (replicate (k - 1) (1000 + t + o) <> [1000 + o]))
          (k, t, o, natural (env t o Nothing) (mono k)) @?= (k, t, o, fromIntegral (k * 1000 + (k - 1) * (t + o))),
      testCase "root ADR 0507 I3: a reading of three characters with tracking = 200 in its reading-style is 0.4 of a reading character longer" $
        inner (env 0 0 (Just 200)) [ruby 1 3] @?= [1700],
      testCase "root ADR 0507 I3: the outer tracking = 100 does not change a reading of three characters with no reading-style" $
        inner (env 0 100 Nothing) [ruby 1 3] @?= inner (env 0 0 Nothing) [ruby 1 3],
      testCase "root ADR 0507 I3: the outer tracking does not change the reading of a reading-style of no tracking" $
        forM_ trackings $ \o -> forM_ [0 .. 3] $ \m ->
          (o, m, inner (env 0 o (Just 0)) [ruby 1 m]) @?= (o, m, inner (env 0 0 (Just 0)) [ruby 1 m])
    ]
  where
    trackings = [-1000, 0, 100, 10000]
    fs = 1000
    -- the sum of the advances of n base characters and m reading characters
    base n t = fromIntegral (n * 1000 + max 0 (n - 1) * t)
    reading m r = fromIntegral (m * 500 + max 0 (m - 1) * (r `div` 2))
    ruby n m = Ruby sp () (RubyAnnotation [Text sp (T.replicate n "漢")] (T.replicate m "か") Nothing defaultRubyOptions)
    -- adjacent rubies of one base character each, a reading shorter than the base, are one mono ruby (root ADR 0511)
    mono k = [Ruby sp () (RubyAnnotation [Text sp "漢"] "か" Nothing defaultRubyOptions) | _ <- [1 .. k :: Int]]
    {- base-tracking t, the outer tracking o, and the reading look of the
    reading-style: Nothing is none, Just r one of tracking r -}
    env t o r =
      (defaultComposeEnv fs)
        { ceLook = (plainLook "body" fs) {lkTracking = o},
          ceRuby = (defaultRubyStyle fs) {rsBaseTracking = t},
          ceRubyReading = case r of
            Nothing -> const Nothing
            Just tr -> \lk -> Just ((readingLook lk) {lkTracking = tr})
        }
    items e xs = fst (composeInlines e xs)
    inner e xs = [unSp (w + bcEdgeEnd c) | Box w c <- items e xs]
    widths e xs = [unSp w | Box w _ <- items e xs]
    natural e xs =
      sum [w | Box w _ <- items e xs] + case reverse [c | Box _ c <- items e xs] of
        [] -> 0
        c : _ -> bcEdgeEnd c
