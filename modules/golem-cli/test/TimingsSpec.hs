{- | golem build --timings FILE (root ADR 0683): hierarchical phase timings and
optional GHC RTS GC statistics written to a new JSON file outside the project
without altering build outputs, diagnostics or exit codes.
-}
module TimingsSpec
  ( timingsTests,
    collectPhases,
    golemIn,
    isLeft,
    treeBytes,
    withTwoProjects,
    writeProject,
  )
where

import Control.Exception (SomeException, try)
import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.List (isInfixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Golem.Driver
  ( BuildOptions (..),
    BuildResult (..),
    GcTime (..),
    KeptPdfs (..),
    RtsStatsSnapshot (..),
    Target (..),
    TimingsClock (..),
    TimingsDetail (..),
    TimingsPhase (..),
    TimingsReport (..),
    TimingsResult (..),
    TimingsSession,
    TimingsSpan (..),
    TimingsTarget (..),
    build,
    computeRtsDelta,
    defaultOptions,
    encodeTimingsReport,
    finishTimingsSession,
    observerOfSession,
    startTimingsSession,
    withTimingsSpan,
  )
import Golem.Syntax (hasErrors)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, createFileLink, doesDirectoryExist, doesFileExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath (makeRelative, takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

timingsTests :: TestTree
timingsTests =
  testGroup
    "golem build --timings (root ADR 0683)"
    [ testCase "root ADR 0683 I1: build with timings" $ do
        forM_
          [ ("all-dev-human", []),
            ("pdf-prod-json", ["--target", "pdf", "--profile", "prod", "--format", "json"]),
            ("both-pdfs", ["--target", "pdf", "--target", "pdf-screen"]),
            ("web", ["--target", "html", "--target", "epub", "--target", "text"])
          ]
          $ \(label, extraArgs) ->
            withTwoProjects "本文の文字 Golem。\n" $ \dirA dirB -> do
              let timingsFile = ".." </> ("timings-" <> label <> ".json")
              (c1, out1, err1) <- golemIn dirA ("build" : extraArgs)
              (c2, out2, err2) <- golemIn dirB (["build", "--timings", timingsFile] <> extraArgs)
              (c2, out2, err2) @?= (c1, out1, err1)
              filesA <- treeBytes (dirA </> "build")
              filesB <- treeBytes (dirB </> "build")
              filesB @?= filesA
              doesFileExist (dirB </> timingsFile) >>= assertBool (label <> ": timings file created"),
      testCase "root ADR 0683 I1: build with timings on evaluation failure" $
        withTwoProjects "[unknown-command\n" $ \dirA dirB -> do
          let timingsFile = ".." </> "timings-fail.json"
          (c1, out1, err1) <- golemIn dirA ["build", "--format", "json"]
          (c2, out2, err2) <- golemIn dirB ["build", "--timings", timingsFile, "--format", "json"]
          (c2, out2, err2) @?= (c1, out1, err1)
          assertBool "expected failure" (c1 /= ExitSuccess)
          doesFileExist (dirB </> timingsFile) >>= assertBool "timings file created on failure",
      testCase "root ADR 0683 I2: nested spans" $ do
        -- 1) leaf with equal start and end => elapsed 0, self 0
        rep0 <- runFakeClock [100, 100] Nothing $ \s -> withTimingsSpan s PhaseBuild [] (pure ())
        case rep0 of
          Right r -> do
            tsElapsedNs (trRoot r) @?= 0
            tsSelfNs (trRoot r) @?= 0
          Left e -> assertFailure (T.unpack e)
        -- 2) parent 100ns, children 40ns and 60ns => self 0
        rep1 <- runFakeClock [0, 0, 40, 40, 100, 100] Nothing $ \s ->
          withTimingsSpan s PhaseBuild [] $ do
            withTimingsSpan s PhaseEvaluate [] (pure ())
            withTimingsSpan s PhasePlan [] (pure ())
        case rep1 of
          Right r -> do
            tsElapsedNs (trRoot r) @?= 100
            tsSelfNs (trRoot r) @?= 0
            map tsElapsedNs (tsChildren (trRoot r)) @?= [40, 60]
          Left e -> assertFailure (T.unpack e)
        -- 3) parent 100ns, children sum 101ns => failure
        rep2 <- runFakeClock [0, 0, 50, 50, 101, 100] Nothing $ \s ->
          withTimingsSpan s PhaseBuild [] $ do
            withTimingsSpan s PhaseEvaluate [] (pure ())
            withTimingsSpan s PhasePlan [] (pure ())
        assertBool "children exceeding parent must fail" (isLeft rep2)
        -- 4) backward clock => failure
        rep3 <- runFakeClock [100, 99] Nothing $ \s -> withTimingsSpan s PhaseBuild [] (pure ())
        assertBool "backward clock must fail" (isLeft rep3),
      testCase "root ADR 0683 I3: shared PDF layout" $
        withProject "本文の文字 Golem。\n" $ \root -> do
          -- single PDF
          s1 <- startTimingsSession PhasesOnly (stoppedClock {tcNowNs = pure 10})
          r1 <- build (defaultOptions root) {optTargets = Just [TargetPdf], optTimings = Just (observerOfSession s1)}
          assertBool "pdf ok" (not (hasErrors (brDiagnostics r1)))
          rep1 <- either (assertFailure . T.unpack) pure =<< finishTimingsSession s1 "0.0.0" "dev" ResultOk
          let phases1 = collectPhases (trRoot rep1)
          assertBool "has pdf.prepare" ((PhasePdfPrepare, [TTargetPdf]) `elem` phases1)
          assertBool "has pdf.fonts" ((PhasePdfFonts, [TTargetPdf]) `elem` phases1)
          assertBool "has pdf.layout" ((PhasePdfLayout, [TTargetPdf]) `elem` phases1)
          assertBool "has pdf.embed" ((PhasePdfEmbed, [TTargetPdf]) `elem` phases1)
          assertBool "has pdf.write" ((PhasePdfWrite, [TTargetPdf]) `elem` phases1)
          assertBool "no approval" (all ((/= PhaseApproval) . fst) phases1)
          assertBool "no pdf.keep: the library keeps no PDF unless asked to" (all ((/= PhasePdfKeep) . fst) phases1)
          -- root ADR 0800: the copy of the PDF is timed, and is asked for by golem build
          s0 <- startTimingsSession PhasesOnly (stoppedClock {tcNowNs = pure 10})
          r0 <- build (defaultOptions root) {optTargets = Just [TargetPdf], optTimings = Just (observerOfSession s0), optKeptPdfs = KeepPdfs}
          assertBool "kept ok" (not (hasErrors (brDiagnostics r0)))
          rep0 <- either (assertFailure . T.unpack) pure =<< finishTimingsSession s0 "0.0.0" "dev" ResultOk
          filter ((== PhasePdfKeep) . fst) (collectPhases (trRoot rep0)) @?= [(PhasePdfKeep, [TTargetPdf])]
          -- both PDFs: shared layout and shared embed
          s2 <- startTimingsSession PhasesOnly (stoppedClock {tcNowNs = pure 10})
          r2 <- build (defaultOptions root) {optTargets = Just [TargetPdf, TargetPdfScreen], optTimings = Just (observerOfSession s2)}
          assertBool "both pdfs ok" (not (hasErrors (brDiagnostics r2)))
          rep2 <- either (assertFailure . T.unpack) pure =<< finishTimingsSession s2 "0.0.0" "dev" ResultOk
          let phases2 = collectPhases (trRoot rep2)
          length (filter ((== PhasePdfPrepare) . fst) phases2) @?= 1
          length (filter ((== PhasePdfLayout) . fst) phases2) @?= 1
          length (filter ((== PhasePdfEmbed) . fst) phases2) @?= 1
          assertBool "print write" ((PhasePdfWrite, [TTargetPdf]) `elem` phases2)
          assertBool "screen write" ((PhasePdfWrite, [TTargetPdfScreen]) `elem` phases2)
          -- html only: no pdf phases
          s3 <- startTimingsSession PhasesOnly (stoppedClock {tcNowNs = pure 10})
          r3 <- build (defaultOptions root) {optTargets = Just [TargetHtml], optTimings = Just (observerOfSession s3)}
          assertBool "html ok" (not (hasErrors (brDiagnostics r3)))
          rep3 <- either (assertFailure . T.unpack) pure =<< finishTimingsSession s3 "0.0.0" "dev" ResultOk
          assertBool "no pdf phases in html" (all ((`notElem` [PhasePdfPrepare, PhasePdfLayout, PhasePdfWrite]) . fst) (collectPhases (trRoot rep3)))
          -- sequential vs parallel composition keeps single pdf.layout
          s4 <- startTimingsSession PhasesOnly (stoppedClock {tcNowNs = pure 10})
          r4 <- build (defaultOptions root) {optTargets = Just [TargetPdf], optParallel = False, optTimings = Just (observerOfSession s4)}
          assertBool "seq ok" (not (hasErrors (brDiagnostics r4)))
          rep4 <- either (assertFailure . T.unpack) pure =<< finishTimingsSession s4 "0.0.0" "dev" ResultOk
          collectPhases (trRoot rep4) @?= phases1,
      testCase "root ADR 0683 I4: report bytes" $ do
        let snap0 = Just (RtsStatsSnapshot 100 2 1 500 0)
            snap1 = Just (RtsStatsSnapshot 100 2 1 500 0)
            snap2 = Just (RtsStatsSnapshot 99 2 1 500 0)
        computeRtsDelta Nothing Nothing @?= Nothing
        computeRtsDelta snap0 snap2 @?= Nothing
        let reportZero =
              TimingsReport
                { trGolemVersion = "1.2.3",
                  trProfile = "prod",
                  trResult = ResultOk,
                  trCapabilities = Nothing,
                  trRoot = TimingsSpan PhaseBuild [] 10 10 Nothing Nothing (GcTime Nothing Nothing) [] [],
                  trRts = computeRtsDelta snap0 snap1
                }
            expectedZero =
              "{\"schema\":\"golem.build.timings.v1\",\"golemVersion\":\"1.2.3\",\"profile\":\"prod\",\"result\":\"ok\",\"root\":{\"phase\":\"build\",\"targets\":[],\"elapsedNs\":10,\"selfNs\":10,\"children\":[]},\"rts\":{\"allocatedBytes\":0,\"gcs\":0,\"majorGcs\":0,\"gcCpuNs\":0}}\n"
            reportNull = reportZero {trResult = ResultError, trRts = Nothing}
            expectedNull =
              "{\"schema\":\"golem.build.timings.v1\",\"golemVersion\":\"1.2.3\",\"profile\":\"prod\",\"result\":\"error\",\"root\":{\"phase\":\"build\",\"targets\":[],\"elapsedNs\":10,\"selfNs\":10,\"children\":[]},\"rts\":null}\n"
        encodeTimingsReport reportZero @?= expectedZero
        encodeTimingsReport reportNull @?= expectedNull,
      testCase "root ADR 0683 I5: exclusive report" $
        withSystemTempDirectory "golem-timings-i5" $ \parent -> do
          let root = parent </> "proj"
          writeProject root "本文の文字 Golem。\n"
          let existing = parent </> "existing.json"
              linked = parent </> "link.json"
          BS.writeFile existing "KEEP"
          createFileLink existing linked
          forM_
            [ ["build", "--timings"],
              ["build", "--timings", ""],
              ["build", "--timings", "-"],
              ["build", "--timings", "inside.json"],
              ["build", "--timings", "build/inside.json"],
              ["build", "--timings", existing],
              ["build", "--timings", linked],
              ["build", "--timings", parent </> "missing" </> "out.json"],
              ["build", "--timings", "../a.json", "--timings", "../b.json"]
            ]
            $ \args -> do
              (code, out, err) <- golemIn root args
              assertBool (show args <> " code=" <> show code <> " err=" <> err) (code == ExitFailure 2 && out == "" && err /= "")
          BS.readFile existing >>= (@?= "KEEP")
          -- interrupted build does not publish a report
          s <- startTimingsSession PhasesOnly (stoppedClock {tcNowNs = pure 10})
          (_ :: Either SomeException ()) <- try (withTimingsSpan s PhaseBuild [] (fail "interrupted"))
          res <- finishTimingsSession s "0.0.0" "dev" ResultError
          assertBool "interrupted session fails" (isLeft res),
      testCase "root ADR 0683 A1: CLI report" $
        withSystemTempDirectory "golem-timings-a1" $ \parent -> do
          let root = parent </> "proj"
          writeProject root "SECRET_BODY_TEXT\n"
          (hc, hout, _) <- golemIn root ["build", "--help"]
          hc @?= ExitSuccess
          assertBool "help mentions --timings" ("--timings FILE" `isInfixOf` hout)
          assertBool "help description" ("ビルドの処理時間と取得できた GC 統計をプロジェクト外の新規 JSON ファイルに書く" `isInfixOf` hout)
          (c1, _, err1) <- golemIn root ["build", "--target", "pdf", "--profile", "prod", "--timings", "../print.json"]
          assertEqual err1 ExitSuccess c1
          rawPdf <- BS.readFile (parent </> "print.json")
          let txtPdf = TE.decodeUtf8 rawPdf
          assertBool "no manuscript text" (not ("SECRET_BODY_TEXT" `T.isInfixOf` txtPdf))
          assertBool "no project path" (not (T.pack root `T.isInfixOf` txtPdf))
          case J.decodeStrict rawPdf of
            Just (J.Object obj) -> do
              KeyMap.lookup "schema" obj @?= Just (J.String "golem.build.timings.v1")
              KeyMap.lookup "profile" obj @?= Just (J.String "prod")
              KeyMap.lookup "result" obj @?= Just (J.String "ok")
              KeyMap.lookup "rts" obj @?= Just J.Null
              case KeyMap.lookup "root" obj of
                Just rootVal -> checkSpanTree rootVal
                Nothing -> assertFailure "missing root"
            _ -> assertFailure "invalid json"
          -- EPUB with +RTS -T -RTS reports 4 RTS counters
          (c2, _, err2) <- golemIn root ["build", "--target", "epub", "--timings", "../epub.json", "+RTS", "-T", "-RTS"]
          assertEqual err2 ExitSuccess c2
          rawEpub <- BS.readFile (parent </> "epub.json")
          case J.decodeStrict rawEpub of
            Just (J.Object obj) -> case KeyMap.lookup "rts" obj of
              Just (J.Object rts) ->
                forM_ ["allocatedBytes", "gcs", "majorGcs", "gcCpuNs"] $ \k ->
                  assertBool (T.unpack k) (isJust (KeyMap.lookup (Key.fromText k) rts))
              other -> assertFailure ("expected rts object, got: " <> show other)
            _ -> assertFailure "invalid epub json",
      testCase "root ADR 0683 A2: disabled observer" $
        withProject "本文の文字 Golem。\n" $ \root -> do
          -- defaultOptions has optTimings = Nothing, never calls clock or RTS stats
          r <- build (defaultOptions root) {optTargets = Just [TargetHtml]}
          assertBool "normal build ok" (not (hasErrors (brDiagnostics r)))
    ]

-- | A clock that stands still, and measures nothing of the stages (root ADR 0801).
stoppedClock :: TimingsClock
stoppedClock = TimingsClock {tcNowNs = pure 0, tcRts = pure Nothing, tcCpuNs = pure 0, tcRunnableNs = pure Nothing, tcForce = \_ _ -> pure ()}

runFakeClock :: [Word64] -> Maybe RtsStatsSnapshot -> (TimingsSession -> IO ()) -> IO (Either Text TimingsReport)
runFakeClock ticks rts act = do
  ref <- newIORef ticks
  let nextTick = atomicModifyIORef' ref $ \case
        (t : ts) -> (ts, t)
        [] -> ([], 0)
  session <- startTimingsSession PhasesOnly stoppedClock {tcNowNs = nextTick, tcRts = pure rts}
  act session
  finishTimingsSession session "0.0.0" "dev" ResultOk

collectPhases :: TimingsSpan -> [(TimingsPhase, [TimingsTarget])]
collectPhases sp = (tsPhase sp, tsTargets sp) : concatMap collectPhases (tsChildren sp)

checkSpanTree :: J.Value -> Assertion
checkSpanTree (J.Object o) = do
  let intField k = case KeyMap.lookup k o of
        Just (J.Number n) -> round n :: Integer
        _ -> -1
      elapsed = intField "elapsedNs"
      selfNs = intField "selfNs"
      children = case KeyMap.lookup "children" o of
        Just (J.Array arr) -> toList arr
        _ -> []
      childElapsed = sum (map childElapsedOf children)
      childElapsedOf = \case
        J.Object co -> case KeyMap.lookup "elapsedNs" co of
          Just (J.Number n) -> round n
          _ -> 0
        _ -> 0
  assertBool "non-negative elapsed" (elapsed >= 0)
  assertBool "non-negative self" (selfNs >= 0)
  elapsed @?= selfNs + childElapsed
  mapM_ checkSpanTree children
checkSpanTree other = assertFailure ("expected span object, got: " <> show other)

isLeft :: Either a b -> Bool
isLeft (Left _) = True
isLeft (Right _) = False

withTwoProjects :: Text -> (FilePath -> FilePath -> IO a) -> IO a
withTwoProjects body act =
  withSystemTempDirectory "golem-timings-a" $ \parentA ->
    withSystemTempDirectory "golem-timings-b" $ \parentB -> do
      let rootA = parentA </> "proj"
          rootB = parentB </> "proj"
      writeProject rootA body
      writeProject rootB body
      act rootA rootB

withProject :: Text -> (FilePath -> IO a) -> IO a
withProject body act =
  withSystemTempDirectory "golem-timings" $ \root -> do
    writeProject root body
    act root

writeProject :: FilePath -> Text -> IO ()
writeProject root body = do
  latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      style =
        "[page]\nsize = \"A4\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 16\nlines = 10\nline-pitch = \"14pt\"\ncolumns = 1\ncolumn-gap = \"2zw\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n"
          <> "[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n"
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm"]}))
  write "style.toml" (TE.encodeUtf8 style)
  write "a.gm" (TE.encodeUtf8 body)
  write "fonts/latin.otf" latin
  write "fonts/ja.otf" ja

golemIn :: FilePath -> [String] -> IO (ExitCode, String, String)
golemIn dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""

treeBytes :: FilePath -> IO (Map.Map FilePath BS.ByteString)
treeBytes root = do
  exists <- doesDirectoryExist root
  if not exists
    then pure Map.empty
    else Map.fromList <$> go root
  where
    go dir = do
      entries <- sort <$> listDirectory dir
      concat <$> mapM (step dir) entries
    step dir name = do
      let full = dir </> name
      isDir <- doesDirectoryExist full
      if isDir
        then go full
        else do
          bs <- BS.readFile full
          pure [(makeRelative root full, bs)]
