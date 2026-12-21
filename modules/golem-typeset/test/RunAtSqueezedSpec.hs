{- | Tests for root ADR 0762 (I1, I2): single-cluster ActualText lookup
('actualTextForCluster') and linearized 'trackingAfter'.
-}
module RunAtSqueezedSpec (runAtSqueezedTests) where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Length (Sp (..))
import Golem.Typeset.Draw (trackingAfter)
import Golem.Typeset.Fonts (Shaped (..))
import Golem.Typeset.TextLayer (ClusterPart (..), actualTextForCluster, actualTextOf)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

refActualTextForCluster :: Map Int Text -> [(Int, Text, ClusterPart)] -> Maybe Text
refActualTextForCluster entries gs =
  case actualTextOf entries gs of
    [(_, r)] -> r
    _ -> Nothing

refTrackingAfter :: (Int -> Sp) -> Int -> [Shaped] -> [Sp]
refTrackingAfter gapOf len shaped =
  let starts = map shCluster shaped
      nexts = drop 1 starts <> [len]
      ends = zipWith (/=) starts nexts
      cluster c = minimum (len : filter (> c) starts) - c
   in [if e then gapOf (cluster c) else 0 | (c, e) <- zip starts ends]

mkShaped :: Int -> ClusterPart -> Shaped
mkShaped cluster part =
  Shaped
    { shFace = 0,
      shGlyph = 1,
      shAdvance = 1,
      shText = "あ",
      shTurned = False,
      shCluster = cluster,
      shOffset = (0, 0),
      shPart = part,
      shScale = 1
    }

genText :: Gen Text
genText = Gen.text (Range.linear 0 4) (Gen.element ['a', 'b', 'あ', 'い', 'f', 'i'])

genEntries :: Gen (Map Int Text)
genEntries =
  Map.fromList
    <$> Gen.list
      (Range.linear 0 12)
      ((,) <$> Gen.int (Range.linear 0 10) <*> genText)

genSingleCluster :: Gen [(Int, Text, ClusterPart)]
genSingleCluster =
  Gen.choice
    [ pure [],
      do
        g <- Gen.int (Range.linear 0 10)
        t <- genText
        pure [(g, t, ClusterWhole)],
      do
        g0 <- Gen.int (Range.linear 0 10)
        t0 <- genText
        rest <-
          Gen.list
            (Range.linear 0 5)
            ((,,) <$> Gen.int (Range.linear 0 10) <*> genText <*> pure ClusterRest)
        pure ((g0, t0, ClusterLead) : rest),
      Gen.list
        (Range.linear 2 5)
        ((,,) <$> Gen.int (Range.linear 0 10) <*> genText <*> Gen.element [ClusterWhole, ClusterLead, ClusterRest])
    ]

runAtSqueezedTests :: TestTree
runAtSqueezedTests =
  testGroup
    "Golem.Typeset.Draw.runAtSqueezed helpers (root ADR 0762)"
    [ testCase "root ADR 0762 I1: actualTextForCluster matches actualTextOf" $ do
        let entries = Map.fromList [(10, "あ"), (11, "い"), (20, "f"), (21, "i"), (30, "x")]
            cases =
              [ [],
                [(10, "あ", ClusterWhole)],
                [(10, "い", ClusterWhole)],
                [(99, "あ", ClusterWhole)],
                [(20, "fi", ClusterLead), (21, "", ClusterRest)],
                [(20, "fx", ClusterLead), (21, "", ClusterRest)],
                [(30, "xy", ClusterLead), (99, "", ClusterRest)],
                [(10, "あ", ClusterWhole), (11, "い", ClusterWhole)],
                [(20, "f", ClusterRest), (21, "i", ClusterRest)],
                [(20, "fi", ClusterLead), (21, "", ClusterRest), (10, "あ", ClusterWhole)]
              ]
        mapM_
          ( \gs ->
              assertEqual
                (show gs)
                (refActualTextForCluster entries gs)
                (actualTextForCluster entries gs)
          )
          cases
        actualTextForCluster entries [] @?= Nothing
        actualTextForCluster entries [(10, "あ", ClusterWhole)] @?= Nothing
        actualTextForCluster entries [(10, "い", ClusterWhole)] @?= Just "い"
        actualTextForCluster entries [(99, "あ", ClusterWhole)] @?= Just "あ"
        actualTextForCluster entries [(20, "fi", ClusterLead), (21, "", ClusterRest)] @?= Nothing
        actualTextForCluster entries [(20, "fx", ClusterLead), (21, "", ClusterRest)] @?= Just "fx"
        actualTextForCluster entries [(10, "あ", ClusterWhole), (11, "い", ClusterWhole)] @?= Nothing,
      testProperty "root ADR 0762 I1: actualTextForCluster matches actualTextOf on generated clusters" $
        property $ do
          entries <- forAll genEntries
          gs <- forAll genSingleCluster
          actualTextForCluster entries gs === refActualTextForCluster entries gs,
      testCase "root ADR 0762 I2: linearized trackingAfter matches quadratic definition" $ do
        let gapOf :: Int -> Sp
            gapOf n = Sp (fromIntegral (n * 100))
            cases =
              [ (0, []),
                (1, [mkShaped 0 ClusterWhole]),
                (4, [mkShaped 0 ClusterLead, mkShaped 0 ClusterRest, mkShaped 2 ClusterLead, mkShaped 2 ClusterRest]),
                (5, [mkShaped 0 ClusterWhole, mkShaped 1 ClusterWhole, mkShaped 3 ClusterWhole]),
                (4, [mkShaped 0 ClusterWhole, mkShaped 4 ClusterWhole]),
                (4, [mkShaped 2 ClusterWhole, mkShaped 0 ClusterWhole])
              ]
        mapM_
          ( \(len, shaped) ->
              assertEqual
                (show (len, map shCluster shaped))
                (refTrackingAfter gapOf len shaped)
                (map fst (trackingAfter gapOf len shaped))
          )
          cases,
      testProperty "root ADR 0762 I2: linearized trackingAfter matches quadratic definition on generated runs" $
        property $ do
          len <- forAll (Gen.int (Range.linear 0 40))
          cs <- forAll (Gen.list (Range.linear 0 40) (Gen.int (Range.linear 0 (max 0 len))))
          let shaped = [mkShaped c ClusterWhole | c <- cs]
              gapOf :: Int -> Sp
              gapOf n = Sp (fromIntegral (n * 37 + 5))
          map fst (trackingAfter gapOf len shaped) === refTrackingAfter gapOf len shaped
    ]
