{- | The second pass over a page (root ADR 0898): the marks drawn without
the ToUnicode entries, and the entries of the glyphs they leave.
-}
module TextPassSpec (textPassTests) where

import Data.Map.Strict qualified as Map
import Golem.Pdf qualified as P
import Golem.Typeset.TextPass (TextEntries, entriesFor, settleText)
import Test.Tasty
import Test.Tasty.HUnit

-- | Three clusters of one font, the second of two glyphs, in one run.
drawn :: [P.Mark]
drawn = [P.PendingText [cluster [1] "a", cluster [2, 3] "bc", cluster [4] "d"] [run [1, 2, 3, 4]]]
  where
    cluster glyphs = P.TextCluster [(font, g) | g <- glyphs]

font :: P.FontRef
font = P.FontRef 0

run :: [Int] -> P.Mark
run glyphs = P.GlyphRun font 10 [(fromIntegral g, fromIntegral g, 0) | g <- glyphs]

allGiven :: TextEntries
allGiven = Map.fromList [(font, Map.fromList [(1, "a"), (2, "bc"), (4, "d"), (9, "z")]), (P.FontRef 1, Map.fromList [(1, "q")])]

without :: Int -> TextEntries
without g = Map.adjust (Map.delete g) font allGiven

settled :: TextEntries -> [P.Mark] -> [P.Mark]
settled entries marks = P.contentMarks (settleText entries (P.Artifact P.Layout marks))

textPassTests :: TestTree
textPassTests =
  testGroup
    "the text of the glyphs of a page (root ADR 0898)"
    [ testCase "root ADR 0898 I2: a text the entries give back leaves the glyphs in the run they were drawn in" $
        settled allGiven drawn @?= [run [1, 2, 3, 4]],
      testCase "root ADR 0898 I2: a cluster the entries do not give back is alone in ActualText, and the others stay together" $ do
        settled (without 1) drawn @?= [P.ActualText "a" [run [1]], run [2, 3, 4]]
        settled (without 2) drawn @?= [run [1], P.ActualText "bc" [run [2, 3]], run [4]]
        settled (without 4) drawn @?= [run [1, 2, 3], P.ActualText "d" [run [4]]]
        settled Map.empty drawn @?= [P.ActualText "a" [run [1]], P.ActualText "bc" [run [2, 3]], P.ActualText "d" [run [4]]],
      testCase "root ADR 0898 I2: two runs of one font stay two" $ do
        let two = [P.PendingText [P.TextCluster [(font, g)] t | (g, t) <- [(1, "a"), (4, "d"), (9, "z")]] [run [1, 4], run [9]]]
        settled allGiven two @?= [run [1, 4], run [9]]
        settled (without 1) two @?= [P.ActualText "a" [run [1]], run [4], run [9]],
      testCase "root ADR 0898 I2: the entries of a page are those of the glyphs it leaves, inside other marks too, and settle it as all of them do" $ do
        let contents = [P.Moved (P.MoveBy 0 0) [P.Artifact P.Layout [P.Saved [P.ConcealableGlyphs Nothing [] drawn]]]]
            own = entriesFor contents allGiven
        own @?= Map.fromList [(font, Map.fromList [(1, "a"), (2, "bc"), (4, "d")])]
        map (settleText own) contents @?= map (settleText allGiven) contents
        map (settleText (entriesFor contents (without 2))) contents @?= map (settleText (without 2)) contents
    ]
