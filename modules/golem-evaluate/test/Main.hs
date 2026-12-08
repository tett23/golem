module Main (main) where

import BundledSpec (bundledTests)
import Data.List (sort, tails)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Evaluate.Explain.Embedded (documentText)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

tests :: TestTree
tests =
  testGroup
    "golem-evaluate"
    [ -- documentText is docs/diagnostics.md byte for byte (golem-driver's
      -- DiagnosticsSpec checks it), and needs no file on wasm32
      testCase "root ADR 0600 I3: docs/diagnostics.md has one G08126 and one G08128, each with its ADRs" $
        map (rootAdrsOf documentText) ["G08126", "G08128"] @?= [[["0591", "0592"]], [["0598"]]],
      bundledTests
    ]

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
    linked line = map (T.take 4) (drop 1 (T.splitOn "](adr/" line))
