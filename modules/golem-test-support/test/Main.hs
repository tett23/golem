{-# LANGUAGE CApiFFI #-}
{-# LANGUAGE CPP #-}

{- | Tests of "Golem.TestSupport.ExternalTool" (docs/adr/0028).

The wrapped tests are run directly with 'run', and whether tools are
required is passed as an argument instead of through the environment
("Golem.TestSupport.ExternalTool.Internal"). Only the tests of the
variable itself set it, with 'withEnv' (docs/adr ADR 0092).
-}
module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Exception (Exception, SomeException, evaluate, throwIO, try)
import Control.Monad (forM_, guard, replicateM, void)
import CssCascadeSpec (cssCascadeTests)
import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.IORef (modifyIORef, newIORef, readIORef)
import Data.List (isPrefixOf, isSuffixOf, nub, stripPrefix)
import Data.Maybe (isNothing)
import Data.Text qualified as T
import EnumSpec (enumTests)
import Foreign.C.Types (CUInt (..))
import GHC.Clock (getMonotonicTime)
import Golem.TestSupport.Bytes
import Golem.TestSupport.Env
import Golem.TestSupport.ExternalTool
import Golem.TestSupport.ExternalTool.Internal
import Golem.TestSupport.Gen
import Golem.TestSupport.Manifest
import Golem.TestSupport.PackageDirectory
import Golem.TestSupport.Parallel
import Golem.TestSupport.Skipped
import Golem.TestSupport.TimeLimit
import Golem.TestSupport.Watchdog
import Hedgehog.Gen qualified as Gen
import System.CPUTime (getCPUTime)
import System.Directory (getCurrentDirectory)
import System.Environment (getExecutablePath, lookupEnv, setEnv, unsetEnv, withArgs)
import System.Exit (ExitCode (..))
import System.IO (hPutStrLn, stderr)
import System.Info (os)
import System.Process (CreateProcess (..), StdStream (..), createProcess, getPid, proc, readCreateProcessWithExitCode)
import Test.Tasty (DependencyType (..), TestTree, after, defaultMain, testGroup, withResource)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, testCaseInfo, (@?=))
import Test.Tasty.Options (OptionSet, singleOption)
import Test.Tasty.Providers (IsTest (..))
import Test.Tasty.Runners (Result (..), TestTree (..), resultSuccessful)

main :: IO ()
main = lookupEnv "GOLEM_WATCHDOG_CHILD" >>= maybe allTests watchdogChild

allTests :: IO ()
allTests =
  defaultMain
    $ testGroup "golem-test-support"
    $ [ needsToolTests,
        optionalToolTests,
        requiredByEnvTests,
        envFlagTests,
        withEnvTests,
        parallelTests,
        raceFactorTests,
        hexTests,
        genTextTests,
        manifestTests,
        skippedTests,
        timeLimitTests,
        watchdogTests,
        watchdogListingTests,
        watchdogResourceTests,
        enumTests,
        cssCascadeTests,
        packageDirectoryTests
      ]
      <> debugRtsTests

-- | enterPackageDirectory on the native target (docs/adr/0293 A5).
packageDirectoryTests :: TestTree
packageDirectoryTests =
  testGroup
    "enterPackageDirectory"
    [ testCase "A5 native: GOLEM_TEST_PACKAGE_DIR set, the working directory stays" $ do
        before <- getCurrentDirectory
        withEnv "GOLEM_TEST_PACKAGE_DIR" "/" enterPackageDirectory
        getCurrentDirectory >>= (@?= before)
    ]

found, missing :: IO (Maybe FilePath)
found = pure (Just "/usr/bin/tool")
missing = pure Nothing

-- | The results of every single test of a tree, in order.
runAll :: TestTree -> IO [(String, Result)]
runAll = runAllWith mempty

-- | 'runAll' with the options given.
runAllWith :: OptionSet -> TestTree -> IO [(String, Result)]
runAllWith opts = \case
  SingleTest n t -> (\r -> [(n, r)]) <$> run opts t (const (pure ()))
  TestGroup _ ts -> concat <$> mapM (runAllWith opts) ts
  _ -> pure []

runOne :: TestTree -> IO Result
runOne tree =
  runAll tree >>= \case
    [(_, r)] -> pure r
    rs -> fail ("expected one test, got " <> show (length rs))

passing :: IO FilePath -> TestTree
passing _ = testCase "inner" (pure ())

failing :: IO FilePath -> TestTree
failing _ = testCase "inner" (assertFailure "inner failure")

needsToolTests :: TestTree
needsToolTests =
  testGroup
    "needsToolWith"
    [ testCase "found, passing: success, not SKIP" $ do
        r <- runOne (needsToolWith (pure False) "tool" found passing)
        assertBool "successful" (resultSuccessful r)
        assertBool "not SKIP" (resultShortDescription r /= "SKIP"),
      testCase "found, failing: failure" $ do
        r <- runOne (needsToolWith (pure False) "tool" found failing)
        assertBool "failed" (not (resultSuccessful r)),
      testCase "found: the test gets the path" $ do
        ref <- newIORef []
        let mk path = testCase "inner" (path >>= \p -> modifyIORef ref (p :))
        r <- runOne (needsToolWith (pure False) "tool" found mk)
        assertBool "successful" (resultSuccessful r)
        readIORef ref >>= (@?= ["/usr/bin/tool"]),
      testCase "missing, not required: SKIP" $ do
        r <- runOne (needsToolWith (pure False) "tool" missing failing)
        assertBool "successful" (resultSuccessful r)
        resultShortDescription r @?= "SKIP"
        resultDescription r @?= "tool is not installed; GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes this a failure",
      testCase "missing, required: failure" $ do
        r <- runOne (needsToolWith (pure True) "tool" missing passing)
        assertBool "failed" (not (resultSuccessful r))
        resultDescription r @?= "tool is not installed, and GOLEM_REQUIRE_EXTERNAL_TOOLS=1 requires it",
      testCase "every single test of nested groups is wrapped" $ do
        let mk p = testGroup "outer" [passing p, testGroup "inner" [failing p, passing p]]
        rs <- runAll (needsToolWith (pure False) "tool" missing mk)
        length rs @?= 3
        map (resultShortDescription . snd) rs @?= ["SKIP", "SKIP", "SKIP"]
        assertBool "all successful" (all (resultSuccessful . snd) rs),
      testCase "missingTool" $ do
        resultShortDescription (missingTool "qpdf" False) @?= "SKIP"
        assertBool "not required: success" (resultSuccessful (missingTool "qpdf" False))
        assertBool "required: failure" (not (resultSuccessful (missingTool "qpdf" True)))
        resultDescription (missingTool "qpdf" True) @?= "qpdf is not installed, and GOLEM_REQUIRE_EXTERNAL_TOOLS=1 requires it"
    ]

optionalToolTests :: TestTree
optionalToolTests =
  testGroup
    "optionalToolWith"
    [ testCase "found: the path" $
        optionalToolWith (pure True) "tool" found >>= (@?= Just "/usr/bin/tool"),
      testCase "missing, not required: Nothing" $
        optionalToolWith (pure False) "tool" missing >>= (@?= Nothing),
      testCase "missing, required: throws" $ do
        r <- try (optionalToolWith (pure True) "tool" missing) :: IO (Either SomeException (Maybe FilePath))
        case r of
          Left _ -> pure ()
          Right v -> assertFailure ("expected an exception, got " <> show v)
    ]

{- | 'needsTool' and 'optionalTool' read @GOLEM_REQUIRE_EXTERNAL_TOOLS@
(docs/adr ADR 0092). The variable is set with 'withEnv' and set back
afterwards: CI runs the tests with it set to @1@. golem-test-support-test
is not -threaded, so nothing else reads it at the same time. The values
in full are the tests of 'envFlagBy'.
-}
requiredByEnvTests :: TestTree
requiredByEnvTests =
  testGroup
    "GOLEM_REQUIRE_EXTERNAL_TOOLS (docs/adr ADR 0092)"
    [ testCase "needsTool, missing, 1: failure" $ do
        r <- withRequired "1" (runOne (needsTool "tool" missing passing))
        assertBool "failed" (not (resultSuccessful r))
        resultDescription r @?= "tool is not installed, and GOLEM_REQUIRE_EXTERNAL_TOOLS=1 requires it",
      testCase "needsTool, missing, 0: SKIP" $ do
        r <- withRequired "0" (runOne (needsTool "tool" missing failing))
        assertBool "successful" (resultSuccessful r)
        resultShortDescription r @?= "SKIP",
      testCase "needsTool, missing, true: SKIP" $ do
        r <- withRequired "true" (runOne (needsTool "tool" missing failing))
        assertBool "successful" (resultSuccessful r)
        resultShortDescription r @?= "SKIP",
      testCase "optionalTool, missing, 1: throws" $ do
        r <- try (withRequired "1" (optionalTool "tool" missing)) :: IO (Either SomeException (Maybe FilePath))
        case r of
          Left _ -> pure ()
          Right v -> assertFailure ("expected an exception, got " <> show v),
      testCase "optionalTool, missing, 0: Nothing" $
        withRequired "0" (optionalTool "tool" missing) >>= (@?= Nothing)
    ]
  where
    withRequired = withEnv "GOLEM_REQUIRE_EXTERNAL_TOOLS"

envFlagTests :: TestTree
envFlagTests =
  testGroup
    "envFlagBy (docs/adr ADR 0074)"
    [ testCase "1: on" $ envFlagBy (Just "1") @?= True,
      testCase "unset: off" $ envFlagBy Nothing @?= False,
      testCase "empty: off" $ envFlagBy (Just "") @?= False,
      testCase "0: off" $ envFlagBy (Just "0") @?= False,
      testCase "yes: off" $ envFlagBy (Just "yes") @?= False,
      testCase "true: off" $ envFlagBy (Just "true") @?= False
    ]

parallelTests :: TestTree
parallelTests =
  testGroup
    "inParallel"
    [ testCase "the results come in the order of the actions" $
        inParallel [pure n | n <- [1 .. 8 :: Int]] >>= (@?= map Right [1 .. 8]),
      testCase "a failing action gives Left with its exception; the others are not affected" $
        inParallel [pure ("a" :: String), ioError (userError "boom"), pure "c"] >>= (@?= [Right "a", Left "user error (boom)", Right "c"]),
      testCase "a result that throws when evaluated gives Left" $ do
        rs <- inParallel [pure [1, 2 :: Int], pure (error "late")]
        case rs of
          [Right [1, 2], Left e] | "late" `isPrefixOf` e -> pure ()
          _ -> assertFailure (show rs)
    ]

{- | The variable only these tests use. golem-test-support-test is not
-threaded, so nothing else reads it at the same time.
-}
withEnvVar :: String
withEnvVar = "GOLEM_TEST_SUPPORT_WITH_ENV"

withEnvTests :: TestTree
withEnvTests =
  testGroup
    "withEnv (docs/adr ADR 0072, ADR 0086)"
    [ testCase "the value is set inside, and the old one comes back afterwards" $ do
        setEnv withEnvVar "old"
        inside <- withEnv withEnvVar "new" (lookupEnv withEnvVar)
        inside @?= Just "new"
        lookupEnv withEnvVar >>= (@?= Just "old")
        unsetEnv withEnvVar,
      testCase "a variable that was not set is unset again afterwards" $ do
        unsetEnv withEnvVar
        inside <- withEnv withEnvVar "new" (lookupEnv withEnvVar)
        inside @?= Just "new"
        lookupEnv withEnvVar >>= (@?= Nothing),
      testCase "the old value comes back when the action throws" $ do
        setEnv withEnvVar "old"
        r <- try (withEnv withEnvVar "new" (throwIO (userError "boom"))) :: IO (Either IOError ())
        either (const (pure ())) (const (assertFailure "expected an exception")) r
        lookupEnv withEnvVar >>= (@?= Just "old")
        unsetEnv withEnvVar,
      testCase "a variable that was not set is unset again when the action throws" $ do
        unsetEnv withEnvVar
        r <- try (withEnv withEnvVar "new" (throwIO (userError "boom"))) :: IO (Either IOError ())
        either (const (pure ())) (const (assertFailure "expected an exception")) r
        lookupEnv withEnvVar >>= (@?= Nothing)
    ]

raceFactorTests :: TestTree
raceFactorTests =
  testGroup
    "raceFactorBy (docs/adr ADR 0075, ADR 0086)"
    ( [ testCase "unset: 1" $ raceFactorBy Nothing @?= Right 1,
        testCase "40: 40" $ raceFactorBy (Just "40") @?= Right 40
      ]
        <> [ testCase (show v <> ": refused") $
               raceFactorBy (Just v) @?= Left ("GOLEM_RACE_TESTS must be an integer of 1 or more, not " <> show v)
           | v <- ["", "0", "07", "x", "1234567"]
           ]
    )

hexTests :: TestTree
hexTests =
  testGroup
    "hex (docs/adr ADR 0087)"
    [ testCase "empty: empty" $ hex BS.empty @?= "",
      testCase "two lower-case digits a byte" $ hex (BS.pack [0x00, 0x0f, 0xff]) @?= "000fff"
    ]

genTextTests :: TestTree
genTextTests =
  testCase "genText: the characters of the set, from 0 to 80 of them (docs/adr ADR 0087)" $ do
    ts <- replicateM 100 (Gen.sample genText)
    let chars = "ab 漢字かな\r\n😀𠮷x" :: String
    assertBool "every character is of the set" (all (T.all (`elem` chars)) ts)
    assertBool "from 0 to 80 characters" (all (\t -> T.length t >= 0 && T.length t <= 80) ts)

{- | The manifests that 'manifestToml' makes, against the literals of the
tests it replaced, copied as they were (docs/adr ADR 0087): changing
'manifestToml' fails these.
-}
manifestTests :: TestTree
manifestTests =
  testGroup
    "manifestToml (docs/adr ADR 0087)"
    [ testCase "testManifest: the manifest of golem-lsp's TableWatchSpec" $
        manifestToml testManifest
          @?= "chapters = [\"a.gm\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"ja\"\ndate = 2026-10-11\n\n[source]\nparagraph-separator = \"blank-line\"\n\n[targets.html]\n",
      testCase "three targets: the manifest of golem-driver's DiagnosticsSpec" $
        manifestToml testManifest {tmTargets = ["html", "epub", "text"]}
          @?= "chapters = [\"a.gm\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"ja\"\ndate = 2026-10-11\n\n[source]\nparagraph-separator = \"blank-line\"\n\n[targets.html]\n\n[targets.epub]\n\n[targets.text]\n",
      testCase "two chapters: golem-cli's manifestWith of a.gm and b.gm" $
        manifestToml testManifest {tmChapters = ["a.gm", "b.gm"]}
          @?= T.pack
            ( "chapters = "
                <> "[\"a.gm\", \"b.gm\"]"
                <> "\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"ja\"\ndate = 2026-10-11\n\n[source]\nparagraph-separator = \"blank-line\"\n\n[targets.html]\n"
            ),
      testCase "sections after the date: the manifest of golem-lsp's creators test" $
        manifestToml
          testManifest
            { tmTitle = "LSP",
              tmExtra = "\n[[metadata.creators]]\nname = \"A\"\nrole = \"author\"\n\n[[metadata.contributors]]\nname = \"B\"\nrole = \"cover-designer\"\n\n[[metadata.printings]]\nedition = 1\nprinting = 1\ndate = 2026-10-16\n"
            }
          @?= "chapters = [\"a.gm\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"LSP\"\nlanguage = \"ja\"\ndate = 2026-10-11\n\n[[metadata.creators]]\nname = \"A\"\nrole = \"author\"\n\n[[metadata.contributors]]\nname = \"B\"\nrole = \"cover-designer\"\n\n[[metadata.printings]]\nedition = 1\nprinting = 1\ndate = 2026-10-16\n\n[source]\nparagraph-separator = \"blank-line\"\n\n[targets.html]\n",
      testCase "tmSource: another separator, or no [source] (docs/adr/0193)" $ do
        manifestToml testManifest {tmSource = Just "line"}
          @?= "chapters = [\"a.gm\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"ja\"\ndate = 2026-10-11\n\n[source]\nparagraph-separator = \"line\"\n\n[targets.html]\n"
        manifestToml testManifest {tmSource = Nothing}
          @?= "chapters = [\"a.gm\"]\n\n[metadata]\nid = \"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle = \"T\"\nlanguage = \"ja\"\ndate = 2026-10-11\n\n[targets.html]\n",
      testCase "testBookId" $ testBookId @?= "urn:uuid:11111111-2222-4333-8444-555555555555"
    ]

skippedTests :: TestTree
skippedTests =
  testGroup
    "the line of the tests skipped (docs/adr ADR 0074)"
    [ testCase "one line for each reason, the count first" $
        skippedLines [("tests skipped: qpdf is not installed (GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes them failures)", 3)]
          @?= ["3 tests skipped: qpdf is not installed (GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes them failures)"],
      testCase "nothing skipped: no line" $ skippedLines [] @?= [],
      testCase "the reasons in order" $
        skippedLines [("b", 1), ("a", 2)] @?= ["2 a", "1 b"],
      testCase "a test of a missing tool not required is counted by its name, in the counter of the run" $ do
        skips <- newSkips
        let counted = runAllWith (singleOption (SkipCounter (Just skips)))
        _ <- counted (needsToolWith (pure False) "tool" missing passing)
        _ <- counted (needsToolWith (pure False) "tool" missing failing)
        _ <- counted (needsToolWith (pure True) "tool" missing passing)
        _ <- counted (needsToolWith (pure False) "tool" found passing)
        _ <- optionalToolWith (pure False) "tool" missing
        skippedSoFar skips >>= (@?= [("tests skipped: tool is not installed (GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes them failures)", 2)]),
      testCase "without a counter nothing is counted" $ do
        skips <- newSkips
        _ <- runAll (needsToolWith (pure False) "tool" missing passing)
        skippedSoFar skips >>= (@?= [])
    ]

-- | The CPU time of the process, in seconds.
cpuNow :: IO Double
cpuNow = (/ 1e12) . fromInteger <$> getCPUTime

-- | The exception an action ends with, or the value it returns.
outcome :: (Exception e) => IO a -> IO (Either e a)
outcome = try

{- | 'withinTimeLimits' (docs/adr ADR 0091). golem-test-support-test is
not -threaded, so the CPU time of the process is the test's.
-}
timeLimitTests :: TestTree
timeLimitTests =
  testGroup
    "withinTimeLimits (docs/adr ADR 0091)"
    [ testCase "a computation that does not end fails by the CPU time, in less than 3 seconds of it" $ do
        t0 <- cpuNow
        start <- evaluate (0 :: Integer)
        r <- outcome (withinTimeLimits (TimeLimits 1 60) (evaluate (length [start ..])))
        t1 <- cpuNow
        case r of
          Left (CpuTimeExceeded 1) -> pure ()
          Left e -> assertFailure ("another limit: " <> show e)
          Right n -> assertFailure ("ended with " <> show n)
        assertBool ("used " <> show (t1 - t0) <> " s") (t1 - t0 < 3),
      testCase "sleeping for 2 seconds does not use the CPU time, and ends" $
        withinTimeLimits (TimeLimits 1 60) (threadDelay 2000000 >> pure "slept") >>= (@?= ("slept" :: String)),
      testCase "sleeping for 60 seconds fails by the wall-clock time, with less than 1 second of CPU time" $ do
        t0 <- cpuNow
        r <- outcome (withinTimeLimits (TimeLimits 60 1) (threadDelay 60000000))
        t1 <- cpuNow
        case r of
          Left (WallTimeExceeded 1) -> pure ()
          Left e -> assertFailure ("another limit: " <> show e)
          Right () -> assertFailure "slept for 60 seconds"
        assertBool ("used " <> show (t1 - t0) <> " s") (t1 - t0 < 1),
      testCase "the value of the action is returned" $
        withinTimeLimits hangLimits (pure (42 :: Int)) >>= (@?= 42),
      testCase "the exception of the action comes out as it is" $ do
        r <- try (withinTimeLimits hangLimits (throwIO (userError "boom") :: IO ()))
        r @?= Left (userError "boom"),
      testCase "the messages" $ do
        show (CpuTimeExceeded 60) @?= "used more than 60 seconds of CPU time"
        show (WallTimeExceeded 300) @?= "took more than 300 seconds of wall-clock time",
      hangLimitsTest
    ]

{- | The value of 'hangLimits' on the platform the suite is built for
(docs/adr ADR 0388): the native build runs it in the CI, a build for
wasm32 the one for wasm32.
-}
hangLimitsTest :: TestTree
#if defined(wasm32_HOST_ARCH)
hangLimitsTest =
  testCase "root ADR 0388 I2, I3: on wasm32, hangLimits is 600 seconds of CPU time and 1200 of wall-clock time" $ do
    hangLimits @?= TimeLimits {cpuSeconds = 600, wallSeconds = 1200}
    assertBool "the wall-clock time is longer than the CPU time" (wallSeconds hangLimits > cpuSeconds hangLimits)
#else
hangLimitsTest =
  testCase "root ADR 0388 I1, I3: natively, hangLimits is 60 seconds of CPU time and 300 of wall-clock time" $ do
    hangLimits @?= TimeLimits {cpuSeconds = 60, wallSeconds = 300}
    assertBool "the wall-clock time is longer than the CPU time" (wallSeconds hangLimits > cpuSeconds hangLimits)
#endif

-- * the watchdog (docs/adr ADR 0117)

-- | sleep(3) of the C library, called unsafe: it holds the one OS thread of the non-threaded runtime.
foreign import capi unsafe "unistd.h sleep" c_sleep :: CUInt -> IO CUInt

{- | The suites that the tests of the watchdog run in a child process of
this program, by the value of GOLEM_WATCHDOG_CHILD. The limit is 3 seconds: the watchdog
calls the runtime stuck when it has not run a thread for 2 seconds.
-}
watchdogChild :: String -> IO ()
watchdogChild = \case
  -- a test that waits in Haskell: the runtime still runs
  "waits" -> defaultMain (watchTests 3 (testGroup "g" [testCase "waits" (threadDelay 60000000)]))
  -- a test that holds the runtime: no Haskell thread runs
  "holds" -> defaultMain (watchTests 3 (testGroup "g" [testCase "holds" (void (c_sleep 60))]))
  -- tests that end, in a process that does not exit
  "stays" -> (try (defaultMain (watchTests 3 (testCase "ends" (pure ())))) :: IO (Either ExitCode ())) >> threadDelay 60000000
  -- tests that end within the limit
  "ends" -> defaultMain (watchTests 3 (testGroup "g" [testCase "a" (threadDelay 100000), testCase "b" (pure ())]))
  -- a test that waits while a child of the process sleeps (root ADR 0501)
  "child" -> startChildren 1 "/bin/sleep" ["20"] >> waitsUnderTheWatchdog
  -- a test that waits while a child that has ended is not waited for (root ADR 0501)
  "zombie" -> startChildren 1 "/bin/true" [] >> waitsUnderTheWatchdog
  -- tests that wait while 64 and 65 children sleep (root ADR 0501)
  "children64" -> startChildren 64 "/bin/sleep" ["20"] >> waitsUnderTheWatchdog
  "children65" -> startChildren 65 "/bin/sleep" ["20"] >> waitsUnderTheWatchdog
  -- the trees of the table of root ADR 0528, under a limit of 2 seconds
  "resource-slow" -> defaultMain (watchTests 2 (testGroup "g" [testCase "first" (pure ()), after AllFinish "first" (withResource (threadDelay 3000000) pure (\_ -> testCase "second" (pure ())))]))
  "resource-stays" -> (try (defaultMain (watchTests 2 (testGroup "g" [withResource (pure ()) pure (\_ -> testCase "ends" (pure ()))]))) :: IO (Either ExitCode ())) >> threadDelay 60000000
  "resource-then-waits" -> defaultMain (watchTests 2 (testGroup "g" [withResource (pure ()) pure (\_ -> testCase "waits" (threadDelay 60000000))]))
  -- a test that waits while a resource of another group is being acquired, two tests at once
  "resource-acquiring" -> withArgs ["--num-threads", "2"] (defaultMain (watchTests 2 (testGroup "g" [testCase "waits" (threadDelay 60000000), testGroup "r" [withResource (threadDelay 60000000) pure (\_ -> testCase "uses" (pure ()))]])))
  other -> fail ("GOLEM_WATCHDOG_CHILD: " <> other)

{- | Starts n children of the program at the absolute path given (the
child suites have no PATH), without the streams of this process, and
writes their pids to the standard error, one a line (root ADR 0501).
-}
startChildren :: Int -> FilePath -> [String] -> IO ()
startChildren n path args = do
  pids <- replicateM n $ do
    (_, _, _, h) <- createProcess (proc path args) {std_in = NoStream, std_out = NoStream, std_err = NoStream, close_fds = True}
    getPid h
  forM_ pids $ \pid -> hPutStrLn stderr (startedPrefix <> maybe "?" show pid)

-- | Waits under the watchdog with threadDelay, not waitForProcess: the suite is not -threaded.
waitsUnderTheWatchdog :: IO ()
waitsUnderTheWatchdog = defaultMain (watchTests 3 (testGroup "g" [testCase "waits" (threadDelay 60000000)]))

-- | The beginning of a line of startChildren.
startedPrefix :: String
startedPrefix = "started child "

-- | Runs a child suite: its exit code, its standard error and the seconds it took.
runChild :: String -> IO (ExitCode, String, Double)
runChild mode = do
  self <- getExecutablePath
  t0 <- getMonotonicTime
  (code, _, err) <- readCreateProcessWithExitCode (proc self []) {env = Just [("GOLEM_WATCHDOG_CHILD", mode)]} ""
  t1 <- getMonotonicTime
  pure (code, err, t1 - t0)

{- | The child was stopped by the watchdog within 10 seconds, wrote lines
that begin with the texts given, and did not write the text forbidden.
-}
abortedWith :: String -> [String] -> String -> IO String
abortedWith mode expected forbidden = do
  (code, err, took) <- runChild mode
  let ls = lines err
  assertBool ("exit code " <> show code <> ", standard error:\n" <> err) (code /= ExitSuccess)
  assertBool ("took " <> show took <> " s") (took < 10)
  mapM_ (\l -> assertBool ("no line " <> show l <> " in:\n" <> err) (any (l `isPrefixOf`) ls)) (expected <> ["watchdog: aborting the process"])
  assertBool ("the text " <> show forbidden <> " in:\n" <> err) (null forbidden || not (T.pack forbidden `T.isInfixOf` T.pack err))
  pure err

watchdogTests :: TestTree
watchdogTests =
  testGroup
    "watchTests (docs/adr ADR 0117)"
    [ testCase "a test that waits is named, and the runtime is not stuck"
        $ void
        $ abortedWith "waits" ["watchdog: \"g/waits\" has run for more than 3 seconds of wall-clock time", "watchdog: the Haskell runtime last ran a thread"] "stuck",
      testCase "a test that holds the runtime is named, and the runtime is stuck" $
        abortedWith "holds" ["watchdog: \"g/holds\" has run for more than 3 seconds of wall-clock time", "watchdog: the Haskell runtime last ran a thread"] "" >>= \err ->
          assertBool err ("(it is stuck, not only the tests)" `T.isInfixOf` T.pack err),
      testCase "a process that does not exit after its tests is stopped"
        $ void
        $ abortedWith "stays" ["watchdog: no test is running, and the last one ended"] "has run for",
      testCase "tests that end within the limit end the process as usual, and the watchdog says nothing" $ do
        (code, err, _) <- runChild "ends"
        code @?= ExitSuccess
        assertBool err (not ("watchdog" `T.isInfixOf` T.pack err)),
      testCase "the name of a test: its groups and its own, joined with /" $
        watchedName ["a", "b"] "c" @?= "a/b/c"
    ]

-- * the resources under the watchdog (root ADR 0528)

-- | The line that the watchdog writes for a resource that is being acquired or released.
resourceLinePrefix :: String
resourceLinePrefix = "watchdog: a resource of the group "

{- | The trees of the table of root ADR 0528 in child processes, with a
limit of 2 seconds: the time to acquire a resource is not counted as
time with no test running.
-}
watchdogResourceTests :: TestTree
watchdogResourceTests =
  testGroup
    "the resources under watchTests (root ADR 0528)"
    [ testCase "root ADR 0528 I1: a resource that takes 3 seconds, after a test and before one, does not stop the process" $ do
        (code, err, _) <- runChild "resource-slow"
        assertBool ("exit code " <> show code <> ", standard error:\n" <> err) (code == ExitSuccess)
        assertBool err (not ("watchdog" `T.isInfixOf` T.pack err)),
      testCase "root ADR 0528 I2: a process that does not exit after the tests of a resource is stopped" $
        void (abortedWith "resource-stays" ["watchdog: no test is running, and the last one ended"] resourceLinePrefix),
      testCase "root ADR 0528 I3: a test that runs for 3 seconds after a resource is stopped and named" $
        void (abortedWith "resource-then-waits" ["watchdog: \"g/waits\" has run for more than 2 seconds of wall-clock time"] resourceLinePrefix),
      testCase "root ADR 0528 I4: a tree without resources is stopped with the same lines, and none of a resource" $
        void (abortedWith "waits" ["watchdog: \"g/waits\" has run for more than 3 seconds of wall-clock time", "watchdog: the Haskell runtime last ran a thread"] resourceLinePrefix),
      testCase "root ADR 0528: when the watchdog fires while a resource is being acquired, one line names its group" $ do
        err <- abortedWith "resource-acquiring" ["watchdog: \"g/waits\" has run for more than 2 seconds of wall-clock time", resourceLinePrefix <> "\"g/r\" is being acquired or released"] ""
        length (filter (resourceLinePrefix `isPrefixOf`) (lines err)) @?= 1
    ]

-- * the child processes and threads that the watchdog lists (root ADR 0501)

-- | A child process of a listing: its pid, its state, its wchan and its lines.
data ListedChild = ListedChild {childPid :: Int, childState :: String, childLines :: [String]}

-- | The lines of root ADR 0501 on Linux, read in the order of I7.
data Listing = Listing {listedChildren :: [ListedChild], moreChildren :: Maybe String, noChild :: Bool, ownThreads :: Int}

-- | The pid and the state of a line of a child process, \"watchdog: child <pid> (<name>) state <state> wchan <wchan>\".
childLine :: String -> Maybe (Int, String)
childLine l = do
  r <- stripPrefix "watchdog: child " l
  let (ds, r') = span isDigit r
  guard (not (null ds))
  r'' <- stripPrefix " (" r'
  guard (')' `elem` r'')
  case words (reverse (takeWhile (/= ')') (reverse r''))) of
    ["state", st, "wchan", _] -> Just (read ds, st)
    _ -> Nothing

-- | A line of a thread, \"<prefix><tid> (<name>) state <state> wchan <wchan>\".
threadLine :: String -> String -> Bool
threadLine prefix l = case stripPrefix prefix l of
  Just r ->
    let (ds, r') = span isDigit r
     in not (null ds) && " (" `isPrefixOf` r' && case words (reverse (takeWhile (/= ')') (reverse r'))) of
          ["state", _, "wchan", _] -> True
          _ -> False
  Nothing -> False

-- | A summary line, \"watchdog: <number><suffix>\".
summaryLine :: String -> String -> Bool
summaryLine suffix l = case stripPrefix "watchdog: " l of
  Just r -> let (ds, r') = span isDigit r in not (null ds) && r' == suffix
  Nothing -> False

-- | Reads the lines between the heartbeat of root ADR 0117 and the line of the abort as a listing of Linux (I1, I7).
readListing :: [String] -> Either String Listing
readListing = children []
  where
    children acc (l : rest)
      | Just (pid, st) <- childLine l =
          let (ts, rest') = span (threadLine ("watchdog: child " <> show pid <> " thread ")) rest
              (more, rest'') = span (summaryLine (" more threads of " <> show pid <> " are not listed")) rest'
           in if null ts || length more > 1
                then Left ("the child " <> show pid <> " is not followed by its threads")
                else children (ListedChild pid st (l : ts <> more) : acc) rest''
    children acc ls = case ls of
      (l : rest) | summaryLine " more child processes are not listed" l -> own (reverse acc) (Just l) False rest
      (l : rest) | l == "watchdog: no child process" && null acc -> own [] Nothing True rest
      _ -> own (reverse acc) Nothing False ls
    own cs more none ls =
      let (ts, rest) = span (threadLine "watchdog: thread ") ls
       in case rest of
            [] -> Right (Listing cs more none (length ts))
            [l] | summaryLine " more threads of this process are not listed" l -> Right (Listing cs more none (length ts))
            (l : _) -> Left ("an unexpected line: " <> show l)

{- | Runs a child suite stopped by the watchdog: the pids it started, and
the lines between the heartbeat of root ADR 0117 and the line of the
abort, after checking that the lines of 0117 come as before (I5).
-}
listedBy :: String -> IO ([Int], [String], String)
listedBy mode = do
  err <- abortedWith mode ["watchdog: \"g/waits\" has run for more than 3 seconds of wall-clock time", "watchdog: the Haskell runtime last ran a thread"] ""
  let ls = lines err
      pids = [read p | l <- ls, Just p <- [stripPrefix startedPrefix l], all isDigit p, not (null p)]
      -- the line of the Haskell threads of root ADR 0520 follows the lines of 0501 when the flag debug-rts is on
      between = takeWhile (\l -> l /= "watchdog: aborting the process" && not (haskellThreadsPrefix `isPrefixOf` l)) (drop 1 (dropWhile (not . ("watchdog: the Haskell runtime last ran a thread" `isPrefixOf`)) ls))
      ours l = any (`isPrefixOf` l) ["watchdog: child ", "watchdog: thread ", "watchdog: no child process", "watchdog: no /proc"] || " are not listed" `isSuffixOf` l
  assertBool ("the line of the abort is not the last:\n" <> err) (last ls == "watchdog: aborting the process")
  assertBool ("a line of root ADR 0501 out of its place:\n" <> err) (length (filter ours ls) == length (filter ours between))
  pure (pids, between, err)

-- | Reads the listing of a child suite on Linux, failing on a listing out of the order of I7.
linuxListing :: String -> IO ([Int], Listing, String)
linuxListing mode = do
  (pids, between, err) <- listedBy mode
  case readListing between of
    Left e -> assertFailure (e <> " in:\n" <> err)
    Right l -> do
      assertBool ("no thread of this process (I3):\n" <> err) (ownThreads l >= 1)
      pure (pids, l, err)

{- | The lines of the child processes and threads of root ADR 0501, by
the rows of its table of boundaries: those of Linux on Linux, the one of
macOS on macOS.
-}
watchdogListingTests :: TestTree
watchdogListingTests =
  testGroup "the child processes and threads that watchTests lists (root ADR 0501)" $
    case os of
      "linux" -> linuxTests
      "darwin" -> [macTest]
      _ -> []
  where
    linuxTests =
      [ testCase "root ADR 0501 I1, I3, I5: on Linux, with no child, one line of no child process and the threads of this process" $ do
          (_, l, err) <- linuxListing "waits"
          assertBool err (null (listedChildren l) && noChild l && isNothing (moreChildren l)),
        testCaseInfo "root ADR 0501 I1, I2, I5, I7: on Linux, a sleeping child is listed once in state S, followed by its threads, then the threads of this process" $ do
          (pids, l, err) <- linuxListing "child"
          case listedChildren l of
            [c] -> do
              assertBool ("the pid is not one started:\n" <> err) (pids == [childPid c])
              childState c @?= "S"
              assertBool err (not (noChild l) && isNothing (moreChildren l))
              pure (unlines (childLines c))
            cs -> assertFailure ("children listed: " <> show (length cs) <> "\n" <> err),
        testCase "root ADR 0501 I1, I2: on Linux, a child that has ended and is not waited for is listed once in state Z" $ do
          (pids, l, err) <- linuxListing "zombie"
          case listedChildren l of
            [c] -> do
              assertBool ("the pid is not one started:\n" <> err) (pids == [childPid c])
              childState c @?= "Z"
            cs -> assertFailure ("children listed: " <> show (length cs) <> "\n" <> err),
        testCase "root ADR 0501 I1, I6: on Linux, 64 children are all listed, with no summary" $ do
          (pids, l, err) <- linuxListing "children64"
          let listed = map childPid (listedChildren l)
          length pids @?= 64
          length listed @?= 64
          assertBool ("pids not started, or listed twice:\n" <> err) (all (`elem` pids) listed && nub listed == listed)
          assertBool err (isNothing (moreChildren l) && not (noChild l)),
        testCase "root ADR 0501 I1, I6: on Linux, of 65 children 64 are listed, and one line says 1 more" $ do
          (pids, l, err) <- linuxListing "children65"
          let listed = map childPid (listedChildren l)
          length pids @?= 65
          length listed @?= 64
          assertBool ("pids not started, or listed twice:\n" <> err) (all (`elem` pids) listed && nub listed == listed)
          moreChildren l @?= Just "watchdog: 1 more child processes are not listed"
      ]
    macTest =
      testCase "root ADR 0501 I4, I5: on macOS, one line of no /proc, and no line of a child or a thread" $ do
        (_, between, err) <- listedBy "child"
        between @?= ["watchdog: no /proc, so the processes are not listed"]
        assertBool err (not (any (\l -> "watchdog: child " `isPrefixOf` l || "watchdog: thread " `isPrefixOf` l) (lines err)))

-- * the Haskell threads with the debug RTS (root ADR 0520)

-- | The beginning of the line that the watchdog writes after those of root ADR 0501 with the flag debug-rts.
haskellThreadsPrefix :: String
haskellThreadsPrefix = "watchdog: the Haskell threads"

{- | With the flag debug-rts, the suite is linked with -debug, and the
watchdog says after the lines of root ADR 0501 that it cannot list the
Haskell threads of this suite, which is not -threaded; the threaded
runtime is tested in golem-test-support-debug-rts-test (root ADR 0520
I1). With the flag off, the tests of 0117 and 0501 above check I2.
-}
debugRtsTests :: [TestTree]
#ifdef GOLEM_DEBUG_RTS
debugRtsTests =
  [ testCase "root ADR 0520: the watchdog of a suite that is not -threaded says that the Haskell threads are not listed, then aborts" $ do
      err <- abortedWith "waits" ["watchdog: \"g/waits\" has run for more than 3 seconds of wall-clock time"] "by printAllThreads"
      let ls = lines err
      drop (length ls - 2) ls @?= ["watchdog: the Haskell threads are not listed: the runtime is not threaded, and cannot be paused", "watchdog: aborting the process"]
  ]
#else
debugRtsTests = []
#endif
