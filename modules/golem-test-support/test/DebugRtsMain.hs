{-# LANGUAGE CApiFFI #-}
{-# LANGUAGE CPP #-}

{- | The Haskell threads that the watchdog lists with the flag debug-rts
(root ADR 0520 I1), in a suite that is -threaded, as the suites under the
watchdog are. With the flag, the suite is linked with -debug, and only
debug-rts-nightly.yml builds it so (root ADR 0523); without it, as in the
pull requests, the watchdog of this threaded suite lists no Haskell
thread (root ADR 0520 I2).

The tests run this program again with GOLEM_WATCHDOG_CHILD set, as those
of root ADR 0501 in golem-test-support-test do, and read its standard
error.
-}
module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Monad (void)
import Data.Char (isDigit)
import Data.List (isPrefixOf, stripPrefix)
import Foreign.C.Types (CUInt (..))
import GHC.Clock (getMonotonicTime)
import Golem.TestSupport.Watchdog (watchTests)
import System.Environment (getExecutablePath, lookupEnv)
import System.Exit (ExitCode (..))
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, testCase, testCaseInfo, (@?=))

-- | sleep(3) of the C library, called unsafe: the thread holds its capability, and rts_pause waits for it.
foreign import capi unsafe "unistd.h sleep" c_sleep :: CUInt -> IO CUInt

main :: IO ()
main = lookupEnv "GOLEM_WATCHDOG_CHILD" >>= maybe tests child

{- | The suites that the tests run in a child process, under a limit of 2
seconds. The tests sleep for 60 seconds, not 3, so that they do not end
before the watchdog, which looks once a second, sees them.
-}
child :: String -> IO ()
child = \case
  -- a test that waits in Haskell: the runtime pauses
  "sleeps" -> defaultMain (watchTests 2 (testGroup "g" [testCase "sleeps" (threadDelay 60000000)]))
  -- a test that holds its capability in an unsafe call: the runtime does not pause
  "holds" -> defaultMain (watchTests 2 (testGroup "g" [testCase "holds" (void (c_sleep 60))]))
  other -> fail ("GOLEM_WATCHDOG_CHILD: " <> other)

-- | Runs a child suite: its exit code, its standard error and the seconds it took.
runChild :: String -> IO (ExitCode, String, Double)
runChild mode = do
  self <- getExecutablePath
  t0 <- getMonotonicTime
  (code, _, err) <- readCreateProcessWithExitCode (proc self []) {env = Just [("GOLEM_WATCHDOG_CHILD", mode)]} ""
  t1 <- getMonotonicTime
  pure (code, err, t1 - t0)

-- | The line before the Haskell threads.
threadsLine :: String
threadsLine = "watchdog: the Haskell threads, by printAllThreads of the debug RTS:"

-- | The last line of the watchdog.
abortLine :: String
abortLine = "watchdog: aborting the process"

-- | A line of root ADR 0501: the threads of this process and no child on Linux, no /proc elsewhere.
listing :: String -> Bool
listing l = any (`isPrefixOf` l) ["watchdog: thread ", "watchdog: no child process", "watchdog: no /proc"]

-- | A line of a thread of printAllThreads, \"\\tthread <id> @ <address> ...\".
haskellThread :: String -> Bool
haskellThread l = case stripPrefix "thread" (dropWhile (== '\t') l) of
  Just r -> case span isDigit (dropWhile (== ' ') r) of
    (ds, rest) -> not (null ds) && " @ " `isPrefixOf` rest
  Nothing -> False

{- | The child was stopped within the seconds given, named its test, wrote
the lines of root ADR 0501, and ended with the line of the abort: its
standard error.
-}
stopped :: String -> Double -> IO [String]
stopped mode within = do
  (code, err, took) <- runChild mode
  let ls = lines err
  assertBool ("exit code " <> show code <> ", standard error:\n" <> err) (code /= ExitSuccess)
  assertBool ("took " <> show took <> " s:\n" <> err) (took < within)
  assertBool ("no line of the test past the limit:\n" <> err) (any (("watchdog: \"g/" <> mode <> "\" has run for more than 2 seconds") `isPrefixOf`) ls)
  assertBool ("no line of root ADR 0501:\n" <> err) (any listing ls)
  assertBool ("the line of the abort is not the last:\n" <> err) (not (null ls) && last ls == abortLine)
  pure ls

tests :: IO ()
tests =
  defaultMain $
    testGroup "the Haskell threads that watchTests lists with the debug RTS (root ADR 0520)" debugRtsTests

{- | With the flag debug-rts, the Haskell threads after the lines of root
ADR 0501 (I1); without it, those lines alone, as before root ADR 0520
(I2).
-}
debugRtsTests :: [TestTree]
#ifdef GOLEM_DEBUG_RTS
debugRtsTests =
  [ testCaseInfo "root ADR 0520 I1: a test past a limit of 2 seconds, the lines of root ADR 0501, then the Haskell threads, then the abort" $ do
      ls <- stopped "sleeps" 10
      let (before, rest) = break (== threadsLine) ls
          threads = takeWhile (/= abortLine) (drop 1 rest)
          err = unlines ls
      assertBool ("no line before the Haskell threads:\n" <> err) (not (null rest))
      assertBool ("a line of root ADR 0501 after the Haskell threads:\n" <> err) (any listing before && not (any listing rest))
      assertBool ("no Haskell thread:\n" <> err) (any haskellThread threads)
      pure (unlines threads),
    testCase "root ADR 0520 I1: when the runtime does not pause in 10 seconds, the process aborts without the Haskell threads" $ do
      ls <- stopped "holds" 20
      let err = unlines ls
      assertBool ("the Haskell threads are listed:\n" <> err) (threadsLine `notElem` ls && not (any haskellThread ls))
      drop (length ls - 2) ls @?= ["watchdog: the Haskell threads are not listed: the runtime did not pause in 10 seconds", abortLine]
  ]
#else
debugRtsTests =
  [ testCaseInfo "root ADR 0520 I2: without the flag debug-rts, a threaded suite past its limit writes the lines of root ADR 0501, no Haskell thread, then the abort" $ do
      ls <- stopped "sleeps" 10
      let err = unlines ls
      assertBool ("a line of the Haskell threads:\n" <> err) (threadsLine `notElem` ls && not (any ("watchdog: the Haskell threads are not listed" `isPrefixOf`) ls) && not (any haskellThread ls))
      filter (not . listing) (dropWhile (not . listing) ls) @?= [abortLine]
      pure (unlines (filter listing ls))
  ]
#endif
