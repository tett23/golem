module Main (main) where

import Data.List (sort, tails)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Evaluate.Explain (Explanation (..), lookupExplanation)
import Golem.Evaluate.Explain.Embedded (documentTexts)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

tests :: TestTree
tests =
  testGroup
    "golem-evaluate"
    [ -- documentTexts are the documents of docs/diagnostics/ byte for byte
      -- (golem-driver's DiagnosticsSpec checks it), and need no file on wasm32
      testCase "root ADR 0600 I3: docs/diagnostics/ has one G08126 and one G08128, each with its ADRs" $
        map (rootAdrsOf documentText) ["G08126", "G08128"] @?= [[["0591", "0592", "0776", "0798", "0895"]], [["0598"]]],
      testCase "root ADR 0634 A2, root ADR 0547 I2: golem explain G03165 shows its one section, with root ADRs 0547 and 0634" $ do
        exTitle <$> lookupExplanation "G03165" @?= Just "[quotes] のキーが大文字と小文字だけ違います"
        rootAdrsOf documentText "G03165" @?= [["0547", "0634"]]
    ]
  where
    documentText = T.unlines (map snd documentTexts)

{- | For each section headed @## CODE@, the numbers of the root ADRs that its
@- ADR: @ lines link to, sorted.
-}
rootAdrsOf :: Text -> Text -> [[Text]]
rootAdrsOf doc code =
  [ sort (concatMap linked (filter ("- ADR: " `T.isPrefixOf`) (takeWhile (not . ("## " `T.isPrefixOf`)) rest)))
  | heading : rest <- tails (T.lines doc),
    heading == "## " <> code
  ]
  where
    linked line = map (T.take 4) (drop 1 (T.splitOn "](../adr/" line))
