module Main (main) where

import DataSpec qualified
import Languages (Half (..), tests)
import NamesSpec qualified
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main = defaultMain (testGroup "golem-highlight" (tests First <> [NamesSpec.tests, DataSpec.tests]))
