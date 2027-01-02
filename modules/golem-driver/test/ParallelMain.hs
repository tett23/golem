module Main (main) where

import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Parallel (raceFactor)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)
import ParallelSpec (parallelTests, sourceMapChild, sourceMapChildKey)
import ResidentSpec (residentChild, residentChildKey)
import System.Environment (lookupEnv)

{- | The tests under the watchdog (docs/adr ADR 0117): a test that runs
for more than 300 seconds of wall-clock time for each repetition of
GOLEM_RACE_TESTS aborts the suite with its name, even when the runtime
itself is stuck. Alone, the slowest test takes about 9 seconds.
With GOLEM_SOURCE_MAP_CHILD the program builds that project instead (root
ADR 0880 I3), and with GOLEM_RESIDENT_CHILD the edited books in that folder
(root ADR 0896 I3).
-}
main :: IO ()
main = lookupEnv sourceMapChildKey >>= maybe (lookupEnv residentChildKey >>= maybe tests residentChild) sourceMapChild

tests :: IO ()
tests = enterPackageDirectory >> raceFactor >>= \race -> defaultMainReportingSkips (const (watchTests (300 * toInteger race) (parallelTests race)))
