module Main (main) where

import Languages (Half (..), tests)
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main = defaultMain (testGroup "golem-highlight" (tests Second))
