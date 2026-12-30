{- | golem build --timings FILE --timings-detail (root ADR 0801): the stages of
the evaluation and of the layout and the CPU time in the report, without a
difference in the outputs, and nothing of it without --timings-detail.
-}
module DetailedTimingsSpec
  ( detailedTimingsTests,
    plainBody,
    twoRoundBody,
    withProjectOf,
    timedBuild,
    spansOf,
    detailedReport,
    jsonSpans,
    phaseOf,
    childrenOf,
    field,
  )
where

import Control.Exception (evaluate)
import Control.Monad (forM_, when)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.List (isInfixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Golem.Driver
  ( BuildOptions (..),
    BuildResult (..),
    CpuTime (..),
    Target (..),
    TimingsClock (..),
    TimingsDetail (..),
    TimingsPhase (..),
    TimingsReport (..),
    TimingsResult (..),
    TimingsSession,
    TimingsSpan (..),
    build,
    defaultOptions,
    encodeTimingsReport,
    finishTimingsSession,
    observerOfSession,
    startTimingsSession,
    withTimingsSpan,
  )
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), hasErrors)
import System.Directory (doesFileExist)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import TimingsSpec (collectPhases, golemIn, isLeft, treeBytes, withTwoProjects, writeProject)

detailedTimingsTests :: TestTree
detailedTimingsTests =
  testGroup
    "golem build --timings-detail (root ADR 0801)"
    [ testGroup "root ADR 0801 I1: build with detailed timings" $
        [ testCase (label <> " " <> profile <> " " <> unwords targets) (sameBuild body (["--profile", profile] <> targets) succeeds)
        | (label, body, succeeds) <- [("a book", plainBody, True), ("an evaluation that fails", "[unknown-command\n", False)],
          profile <- ["dev", "prod"],
          targets <- pdfTargets
        ]
          <> [ testCase "a book whose pages do not settle" (sameBuildOf writeUnsettledBook ["--target", "pdf"] False),
               testCase "the outputs of the web and the text" (sameBuild twoRoundBody ["--target", "html", "--target", "epub", "--target", "text"] True),
               testCase "pages of free alignment with a wrapped figure" (sameBuildOf writeWrappedBook ["--target", "pdf", "--source-map"] True)
             ],
      testCase "root ADR 0801 I2: nested cpu spans" $ do
        -- the CPU time of a span is that of its children and its own, more than the elapsed time with several threads
        nested <- runCpuClock [0, 10, 40, 40, 110, 150] twoChildren
        case nested of
          Right r -> do
            tsCpu (trRoot r) @?= Just (CpuTime 150 50)
            map tsCpu (tsChildren (trRoot r)) @?= [Just (CpuTime 30 30), Just (CpuTime 70 70)]
          Left e -> assertFailure (T.unpack e)
        -- the children took all of the CPU time of their parent
        whole <- runCpuClock [0, 0, 40, 40, 100, 100] twoChildren
        fmap (tsCpu . trRoot) whole @?= Right (Just (CpuTime 100 0))
        -- one nanosecond more than their parent
        over <- runCpuClock [0, 0, 41, 40, 100, 100] twoChildren
        assertBool "children exceeding their parent fail" (isLeft over)
        -- a CPU time that runs backwards
        backwards <- runCpuClock [100, 99] (\s -> withTimingsSpan s PhaseBuild [] (pure ()))
        assertBool "a backward CPU time fails" (isLeft backwards),
      testCase "root ADR 0801 I3: one span for each round" $
        forM_ [("settled at once", (`writeProject` plainBody), 1, []), ("a page reference", (`writeProject` twoRoundBody), 2, []), ("not settled", writeUnsettledBook, 5, [DiagnosticCode "G07021"])] $ \(label, write, rounds, codes) ->
          withProjectOf write $ \root -> do
            (result, report) <- timedBuild WithStages root [TargetPdf]
            assertEqual (label <> ": codes") codes (map diagCode (brDiagnostics result))
            let layouts = [s | s <- spansOf (trRoot report), tsPhase s == PhasePdfLayout]
            assertEqual label [rounds] (map (length . filter ((== PhaseLayoutRound) . tsPhase) . tsChildren) layouts)
            assertEqual (label <> ": no other rounds") rounds (length (filter ((== PhaseLayoutRound) . fst) (collectPhases (trRoot report)))),
      testCase "root ADR 0801 I4: walk spans" $
        forM_ [["--target", "pdf", "--target", "pdf-screen", "--source-map"], ["--target", "html", "--target", "text"]] $ \targets ->
          withProjectOf (`writeProject` twoRoundBody) $ \root -> do
            json <- detailedReport root targets ExitSuccess
            let check span' = do
                  let children = childrenOf span'
                      followed = zip children (map phaseOf (drop 1 children) <> [""])
                  assertBool "a walk is not first" (take 1 (map phaseOf children) /= ["measure.walk"])
                  forM_ followed $ \(child, next) -> do
                    assertEqual (T.unpack (phaseOf child) <> " then " <> T.unpack next) (phaseOf child `elem` walkedPhases) (next == "measure.walk")
                    when (phaseOf child == "measure.walk") $ childrenOf child @?= []
                  mapM_ check children
            check json,
      testCase "root ADR 0801 I5: disabled detail" $
        withProjectOf (`writeProject` twoRoundBody) $ \root -> do
          (timed, report) <- timedBuild PhasesOnly root [TargetPdf, TargetPdfScreen, TargetHtml]
          assertBool "build with --timings" (not (hasErrors (brDiagnostics timed)))
          assertBool "no phase of a detailed report" (all ((`notElem` detailedPhases) . fst) (collectPhases (trRoot report)))
          assertBool "no CPU time" (all ((== Nothing) . tsCpu) (spansOf (trRoot report)))
          plain <- build (defaultOptions root) {optTargets = Just [TargetPdf, TargetPdfScreen, TargetHtml]}
          assertBool "build without --timings" (not (hasErrors (brDiagnostics plain))),
      testCase "root ADR 0801 I6: v1 report" $
        withProjectOf (`writeProject` plainBody) $ \root -> do
          (_, report) <- timedBuild PhasesOnly root [TargetPdf]
          encodeTimingsReport report @?= v1Report,
      testCase "root ADR 0801 A1: detailed CLI report" $
        withProjectOf (`writeProject` twoRoundBody) $ \root -> do
          json <- detailedReport root ["--target", "pdf", "--source-map"] ExitSuccess
          checkSums json
          let under parent = [map phaseOf (childrenOf s) | s <- jsonSpans json, phaseOf s == parent]
              walked phases = concat [p : "measure.walk" : ["measure.count" | p `elem` countedPhases] | p <- phases]
          under "evaluate" @?= [walked ["evaluate.load", "evaluate.extensions", "evaluate.assets", "evaluate.static", "evaluate.s0", "evaluate.s1"]]
          under "pdf.layout" @?= [walked ["layout.round", "layout.round"]]
          under "layout.round" @?= replicate 2 (walked ["layout.compose", "layout.flow", "layout.paginate"])
          under "pdf.prepare" @?= [["pdf.fonts", "pdf.intent", "pdf.layout", "pdf.halftone"] <> walked ["pdf.draw"] <> ["pdf.embed"]]
          under "pdf.write" @?= [["pdf.serialize", "measure.count", "pdf.sourceMap", "measure.count"]]
          -- without --source-map
          unmapped <- detailedReport root ["--target", "pdf"] ExitSuccess
          [map phaseOf (childrenOf s) | s <- jsonSpans unmapped, phaseOf s == "pdf.write"] @?= [["pdf.serialize", "measure.count"]]
          -- the two PDFs are drawn and written each in its own spans
          both <- detailedReport root ["--target", "pdf", "--target", "pdf-screen"] ExitSuccess
          [targetsOf s | s <- jsonSpans both, phaseOf s == "pdf.draw"] @?= [["pdf"], ["pdf-screen"]]
          [targetsOf s | s <- jsonSpans both, phaseOf s == "pdf.serialize"] @?= [["pdf"], ["pdf-screen"]],
      testCase "root ADR 0801: a book stopped before S0 has no stage after it" $
        withProjectOf (`writeProject` "[unknown-command\n") $ \root -> do
          json <- detailedReport root ["--target", "pdf"] (ExitFailure 1)
          concat [[phaseOf c | c <- childrenOf s, phaseOf c `notElem` ["measure.walk", "measure.count"]] | s <- jsonSpans json, phaseOf s == "evaluate"]
            @?= ["evaluate.load", "evaluate.extensions", "evaluate.assets", "evaluate.static"]
          assertBool "no layout" (all ((/= "pdf.layout") . phaseOf) (jsonSpans json)),
      testCase "root ADR 0801: --timings-detail is refused without --timings and twice" $
        withProjectOf (`writeProject` plainBody) $ \root -> do
          forM_ [["build", "--timings-detail"], ["build", "--timings", "../t.json", "--timings-detail", "--timings-detail"], ["build", "--timings-detail", "--timings-detail"]] $ \args -> do
            (code, out, err) <- golemIn root args
            assertBool (show args <> " code=" <> show code <> " err=" <> err) (code == ExitFailure 2 && out == "" && "--timings-detail" `isInfixOf` err)
          treeBytes (root </> "build") >>= (@?= Map.empty)
          doesFileExist (root </> ".." </> "t.json") >>= assertBool "no report" . not
          (_, help, _) <- golemIn root ["build", "--help"]
          assertBool "help" ("--timings-detail" `isInfixOf` help)
    ]
  where
    pdfTargets =
      [ ["--target", "pdf"],
        ["--target", "pdf", "--source-map"],
        ["--target", "pdf-screen"],
        ["--target", "pdf", "--target", "pdf-screen", "--source-map"]
      ]
    twoChildren s = withTimingsSpan s PhaseBuild [] $ do
      withTimingsSpan s PhaseEvaluate [] (pure ())
      withTimingsSpan s PhasePlan [] (pure ())

-- | A book of a paragraph, whose layout settles in one round.
plainBody :: Text
plainBody = "本文の文字 Golem。\n"

-- | A book with a page reference, whose layout settles in the second round.
twoRoundBody :: Text
twoRoundBody = "参照は[ref-page later]ページ。\n\n@page-break\n\n@label later\n本文の文字 Golem。\n"

{- | A book whose pages, numbered in Roman numerals, never settle: with VIII
for the page of the label the first paragraph takes two lines and moves the
label to page 9, and with IX it takes one line and moves it back.
-}
writeUnsettledBook :: FilePath -> IO ()
writeUnsettledBook root = do
  writeProject root (T.replicate 15 "本" <> "[ref-page later]\n\n" <> T.replicate 78 "本。\n\n" <> "@label later\n本文。\n")
  replaceIn (root </> "manifest.toml") "\"a.gm\"" "{ file = \"a.gm\", page-numbering = { style = \"upper-roman\" } }"

-- | A book on pages of free alignment, laid out while its lines beside a wrapped figure are numbered.
writeWrappedBook :: FilePath -> IO ()
writeWrappedBook root = do
  writeProject root ("@nonumber\n@figure tiny.jpg alt=\"t\" wrap=start width=6zw\n\n" <> T.replicate 90 "本" <> "。\n\n# 見出し\n\n" <> twoRoundBody)
  BS.readFile "../golem-pdf/test/fixtures/tiny.jpg" >>= BS.writeFile (root </> "tiny.jpg")
  replaceIn (root </> "style.toml") "[page.grid]" "[page.grid]\nalignment = \"free\""

replaceIn :: FilePath -> Text -> Text -> IO ()
replaceIn file from to = BS.readFile file >>= BS.writeFile file . TE.encodeUtf8 . T.replace from to . TE.decodeUtf8

-- | The same project built with and without --timings-detail: the same files, the same output and the same exit code.
sameBuild :: Text -> [String] -> Bool -> Assertion
sameBuild body = sameBuildOf (`writeProject` body)

sameBuildOf :: (FilePath -> IO ()) -> [String] -> Bool -> Assertion
sameBuildOf write args succeeds =
  withTwoProjects plainBody $ \dirA dirB -> do
    mapM_ write [dirA, dirB]
    let timings = ".." </> "timings.json"
    plain@(code, _, _) <- golemIn dirA ("build" : args)
    detailed <- golemIn dirB (["build", "--timings", timings, "--timings-detail"] <> args)
    detailed @?= plain
    assertEqual (show plain) succeeds (code == ExitSuccess)
    filesA <- treeBytes (dirA </> "build")
    filesB <- treeBytes (dirB </> "build")
    filesB @?= filesA
    doesFileExist (dirB </> timings) >>= assertBool "a report"

withProjectOf :: (FilePath -> IO ()) -> (FilePath -> IO a) -> IO a
withProjectOf write act =
  withSystemTempDirectory "golem-timings-detail" $ \parent -> do
    let root = parent </> "proj"
    write root
    act root

{- | A build of the library timed by a clock that counts its readings. With
'PhasesOnly', what measures the stages fails when it is called.
-}
timedBuild :: TimingsDetail -> FilePath -> [Target] -> IO (BuildResult, TimingsReport)
timedBuild detail root targets = do
  ticks <- newIORef 0
  cpuTicks <- newIORef 0
  let clock = case detail of
        PhasesOnly -> TimingsClock {tcNowNs = count ticks, tcRts = pure Nothing, tcCpuNs = fail "the CPU time is read", tcRunnableNs = fail "the time of the threads is read", tcForce = \_ _ -> fail "a result is evaluated for the report"}
        WithStages -> TimingsClock {tcNowNs = count ticks, tcRts = pure Nothing, tcCpuNs = count cpuTicks, tcRunnableNs = pure Nothing, tcForce = \force value -> evaluate (force value)}
  session <- startTimingsSession detail clock
  result <- build (defaultOptions root) {optTargets = Just targets, optTimings = Just (observerOfSession session)}
  report <- either (assertFailure . T.unpack) pure =<< finishTimingsSession session "1.2.3" "dev" ResultOk
  pure (result, report)
  where
    count :: IORef Word64 -> IO Word64
    count ref = atomicModifyIORef' ref (\n -> (n + 1, n + 1))

-- | Spans under a CPU clock of these readings and a clock that stands still.
runCpuClock :: [Word64] -> (TimingsSession -> IO ()) -> IO (Either Text TimingsReport)
runCpuClock readings act = do
  ref <- newIORef readings
  let next = atomicModifyIORef' ref $ \case
        r : rs -> (rs, r)
        [] -> ([], 0)
  session <- startTimingsSession WithStages TimingsClock {tcNowNs = pure 7, tcRts = pure Nothing, tcCpuNs = next, tcRunnableNs = pure Nothing, tcForce = \_ _ -> pure ()}
  act session
  readIORef ref >>= (@?= [])
  finishTimingsSession session "0.0.0" "dev" ResultOk

spansOf :: TimingsSpan -> [TimingsSpan]
spansOf s = s : concatMap spansOf (tsChildren s)

-- | The root span of the detailed report of a build by the CLI.
detailedReport :: FilePath -> [String] -> ExitCode -> IO J.Value
detailedReport root args expected =
  withSystemTempDirectory "golem-timings-report" $ \out -> do
    let file = out </> "report.json"
    (code, _, err) <- golemIn root (["build", "--timings", file, "--timings-detail"] <> args)
    assertEqual err expected code
    raw <- BS.readFile file
    case J.decodeStrict raw of
      Just (J.Object o) | Just root' <- KeyMap.lookup "root" o -> do
        KeyMap.lookup "schema" o @?= Just (J.String "golem.build.timings.v3")
        assertBool "the keys in their order" (keysInOrder (TE.decodeUtf8 raw))
        pure root'
      _ -> assertFailure "not a report"
  where
    keysInOrder text = case T.splitOn "\"phase\":" text of
      _ : spans -> all (ordered ["\"targets\":", "\"elapsedNs\":", "\"selfNs\":", "\"cpuNs\":", "\"selfCpuNs\":", "\"runnableNs\":", "\"gcElapsedNs\":", "\"gcCpuNs\":", "\"parallelism\":", "\"runnableParallelism\":", "\"ir\":", "\"children\":"]) spans
      [] -> False
    ordered [] _ = True
    ordered (k : ks) text = let (_, rest) = T.breakOn k text in not (T.null rest) && ordered ks rest

field :: J.Key -> J.Value -> J.Value
field k = \case
  J.Object o -> fromMaybe J.Null (KeyMap.lookup k o)
  _ -> J.Null

phaseOf :: J.Value -> Text
phaseOf s = case field "phase" s of
  J.String p -> p
  _ -> ""

targetsOf :: J.Value -> [J.Value]
targetsOf s = case field "targets" s of
  J.Array ts -> toList ts
  _ -> []

childrenOf :: J.Value -> [J.Value]
childrenOf s = case field "children" s of
  J.Array cs -> toList cs
  _ -> []

jsonSpans :: J.Value -> [J.Value]
jsonSpans s = s : concatMap jsonSpans (childrenOf s)

checkSums :: J.Value -> Assertion
checkSums s = do
  forM_ [("elapsedNs", "selfNs"), ("cpuNs", "selfCpuNs")] $ \(whole, self) ->
    number whole s @?= number self s + sum (map (number whole) (childrenOf s))
  mapM_ checkSums (childrenOf s)
  where
    number k v = case field k v of
      J.Number n -> n
      _ -> -1

-- | The stages whose results are evaluated whole, each followed by its walk.
walkedPhases :: [Text]
walkedPhases = ["evaluate.load", "evaluate.extensions", "evaluate.assets", "evaluate.static", "evaluate.s0", "evaluate.s1", "layout.round", "layout.compose", "layout.flow", "layout.paginate", "pdf.draw"]

-- | The stages whose values are counted, each followed by the counting (root ADR 0831).
countedPhases :: [Text]
countedPhases = ["evaluate.s0", "evaluate.s1", "layout.compose", "layout.flow", "layout.paginate", "pdf.draw"]

detailedPhases :: [TimingsPhase]
detailedPhases =
  [ PhaseEvaluateLoad,
    PhaseEvaluateExtensions,
    PhaseEvaluateAssets,
    PhaseEvaluateStatic,
    PhaseEvaluateS0,
    PhaseEvaluateS1,
    PhaseLayoutRound,
    PhaseLayoutCompose,
    PhaseLayoutFlow,
    PhaseLayoutPaginate,
    PhasePdfDraw,
    PhasePdfSerialize,
    PhasePdfSourceMap,
    PhaseMeasureWalk,
    PhaseMeasureCount
  ]

{- | The report of 'plainBody' as root ADR 0683 has it, by a clock that counts
its readings: its bytes are those before root ADR 0801.
-}
v1Report :: BL.ByteString
v1Report =
  "{\"schema\":\"golem.build.timings.v1\",\"golemVersion\":\"1.2.3\",\"profile\":\"dev\",\"result\":\"ok\",\"root\":{\"phase\":\"build\",\"targets\":[],\"elapsedNs\":21,\"selfNs\":4,\"children\":[{\"phase\":\"evaluate\",\"targets\":[],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]},{\"phase\":\"bibliography\",\"targets\":[],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]},{\"phase\":\"target\",\"targets\":[\"pdf\"],\"elapsedNs\":15,\"selfNs\":3,\"children\":[{\"phase\":\"pdf.prepare\",\"targets\":[\"pdf\"],\"elapsedNs\":11,\"selfNs\":6,\"children\":[{\"phase\":\"pdf.fonts\",\"targets\":[\"pdf\"],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]},{\"phase\":\"pdf.intent\",\"targets\":[\"pdf\"],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]},{\"phase\":\"pdf.layout\",\"targets\":[\"pdf\"],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]},{\"phase\":\"pdf.halftone\",\"targets\":[\"pdf\"],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]},{\"phase\":\"pdf.embed\",\"targets\":[\"pdf\"],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]}]},{\"phase\":\"pdf.write\",\"targets\":[\"pdf\"],\"elapsedNs\":1,\"selfNs\":1,\"children\":[]}]}]},\"rts\":null}\n"
