module Main (main) where

import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)

main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (const tests)

watched = watchTests 300 tests
