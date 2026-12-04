-- | Measure the separate changes of root ADR 0535 on one set of inputs.
module Main (main) where

import Control.Monad (unless)
import RegionSpec (StripStage (..), stripStagePasses)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  stage <-
    getArgs >>= \case
      ["old-separate"] -> pure OldSeparate
      ["old-shared"] -> pure OldShared
      ["current-shared"] -> pure CurrentShared
      _ -> die "usage: golem-geometry-strip-stages old-separate|old-shared|current-shared"
  unless (stripStagePasses stage) (die "a strip invariant failed")
  putStrLn "PASS"
