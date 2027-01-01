-- | The clusters of a page in arrays, read as they were given.
module PageRunsSpec (tests) where

import Golem.Length (Sp (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.PageRuns
import Golem.Syntax (FileId (..), mkSpan)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "Golem.Preflight.PageRuns"
    [ testCase "root ADR 0865 I2: a page without a cluster" $ kept [],
      testCase "root ADR 0865 I2: every cluster has its own places, whatever the number of those before it" $
        kept [run {srColumn = column, srRole = role, srSources = take n places, srFirst = first} | role <- [minBound ..], column <- [Nothing, Just 1, Just 3], n <- [0 .. 3], first <- [Nothing, Just (mkSpan (FileId 0) 0 0), Just (mkSpan (FileId 2) 7 9)]],
      testCase "root ADR 0865 I2, I5: a number at the ends of 32 bits or past them is not cut" $
        mapM_
          (\n -> mapM_ (\other -> kept [run, other, run]) [r | f <- fields, r <- f n])
          [2147483646, 2147483647, 2147483648, 4294967296, -1, -2147483648, -2147483649],
      testCase "root ADR 0865 I2: a page is moved past 32 bits as its clusters are" $ do
        let by = Sp 2147483647
            moved r = let Rect x y w h = srRect r in r {srRect = Rect (x + by) (y + by) w h}
            runs = [run, run {srRect = Rect (Sp 2147483647) (Sp (-1)) (Sp 4) (Sp 5)}]
        pageRuns (moveRuns by (packRuns runs)) @?= map moved runs
        pageRuns (moveRuns by (packRuns (runs <> [run {srLine = past}]))) @?= map moved runs <> [moved run {srLine = past}]
    ]
  where
    -- past 32 bits, where an Int is wider
    past = fromInteger (2 ^ (32 :: Int))
    kept runs = do
      pageRuns (packRuns runs) @?= runs
      runCount (packRuns runs) @?= length runs
    run = SourceRun (Just 1) 2 (Rect (Sp 1) (Sp (-2)) (Sp 3) (Sp 4)) RoleBody [mkSpan (FileId 0) 3 6] (Just (mkSpan (FileId 0) 3 6))
    places = [mkSpan (FileId 0) 1 2, mkSpan (FileId 1) 5 8, mkSpan (FileId 0) 3 4]
    -- an Int of the machine holds it: 32 bits on wasm32
    int n = toInteger (fromInteger n :: Int) == n
    -- a run with a number in each of its places
    fields :: [Integer -> [SourceRun]]
    fields =
      [ \n -> [run {srColumn = Just (fromInteger n)} | n > 0, int n],
        \n -> [run {srLine = fromInteger n} | int n],
        \n -> [run {srRect = r} | r <- [Rect (Sp n) 0 0 0, Rect 0 (Sp n) 0 0, Rect 0 0 (Sp n) 0, Rect 0 0 0 (Sp n)]],
        \n -> [run {srSources = [mkSpan (FileId 0) 0 (fromInteger n)]} | n >= 0, int n],
        \n -> [run {srFirst = Just (mkSpan (FileId 0) 0 (fromInteger n))} | n >= 0, int n],
        \n -> [run {srFirst = Just (mkSpan (FileId (fromInteger n)) 0 0)} | int n]
      ]
