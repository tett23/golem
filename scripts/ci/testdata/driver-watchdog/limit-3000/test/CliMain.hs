module Main (main) where

import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)

main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (watchTests 3000 . const tests)
