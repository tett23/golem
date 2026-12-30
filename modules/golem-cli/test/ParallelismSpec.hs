{- | What golem build --timings FILE --timings-detail tells of the
parallelism of a stage and of the values it went through (root ADR 0831).
-}
module ParallelismSpec (parallelismTests) where

import Control.Monad (forM_, replicateM)
import Data.Aeson qualified as J
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Lazy.Char8 qualified as BLC
import Data.Foldable (toList)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.List (isInfixOf)
import Data.Text (Text)
import Data.Word (Word64)
import DetailedTimingsSpec (childrenOf, detailedReport, field, jsonSpans, phaseOf, plainBody, spansOf, timedBuild, twoRoundBody, withProjectOf)
import Golem.Doc.Count (IrCount (..))
import Golem.Driver
  ( GcTime (..),
    RtsStatsSnapshot (..),
    Target (..),
    TimingsClock (..),
    TimingsDetail (..),
    TimingsPhase (..),
    TimingsReport (..),
    TimingsResult (..),
    TimingsSpan (..),
    encodeTimingsReport,
    finishTimingsSession,
    startTimingsSession,
    withTimingsSpan,
  )
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Info (os)
import Test.Tasty
import Test.Tasty.HUnit
import TimingsSpec (golemIn, writeProject)

parallelismTests :: TestTree
parallelismTests =
  testGroup
    "the parallelism and the counts of golem build --timings-detail (root ADR 0831)"
    [ testCase "root ADR 0831 I1: a quotient over the elapsed time"
        $ forM_
          [ ((1000, 3456, Just 4000), ["\"parallelism\":3.46", "\"runnableParallelism\":4.00"]),
            ((1000, 0, Just 5), ["\"parallelism\":0.00", "\"runnableParallelism\":0.01"]),
            ((1000, 1049, Just 1995), ["\"parallelism\":1.05", "\"runnableParallelism\":2.00"]),
            ((0, 7, Just 7), ["\"parallelism\":null", "\"runnableParallelism\":null"]),
            ((1000, 1000, Nothing), ["\"parallelism\":1.00", "\"runnableParallelism\":null"])
          ]
        $ \((elapsed, cpu, runnable), expected) -> do
          json <- encodeTimingsReport <$> oneSpan (0, elapsed) (0, cpu) (Just 0, runnable) (Nothing, Nothing)
          forM_ expected $ \e -> assertBool (e <> " in " <> BLC.unpack json) (e `isInfixOf` BLC.unpack json),
      testCase "root ADR 0831 I2: a time that is not told or goes back is null" $ do
        let gc e c = Just (RtsStatsSnapshot 0 0 0 c e)
        told <- trRoot <$> oneSpan (0, 10) (0, 10) (Just 3, Just 9) (gc 2 5, gc 6 25)
        (tsRunnableNs told, tsGc told) @?= (Just 6, GcTime (Just 4) (Just 20))
        back <- trRoot <$> oneSpan (0, 10) (0, 10) (Just 9, Just 3) (gc 6 25, gc 2 5)
        (tsRunnableNs back, tsGc back) @?= (Nothing, GcTime Nothing Nothing)
        -- the one that goes back leaves the other
        cpuBack <- trRoot <$> oneSpan (0, 10) (0, 10) (Just 3, Just 9) (gc 2 25, gc 6 5)
        (tsRunnableNs cpuBack, tsGc cpuBack) @?= (Just 6, GcTime (Just 4) Nothing)
        silent <- trRoot <$> oneSpan (0, 10) (0, 10) (Nothing, Nothing) (Nothing, Nothing)
        (tsRunnableNs silent, tsGc silent) @?= (Nothing, GcTime Nothing Nothing),
      testCase "root ADR 0831 I3: nothing is read or counted without the detail" $
        withProjectOf (`writeProject` twoRoundBody) $ \root -> do
          -- the clock of the phases alone fails when the threads are read or a count is evaluated
          (_, report) <- timedBuild PhasesOnly root [TargetPdf]
          trCapabilities report @?= Nothing
          assertBool "no time of the threads" (all ((== Nothing) . tsRunnableNs) (spansOf (trRoot report)))
          assertBool "no counts" (all (null . tsIr) (spansOf (trRoot report)))
          -- the RTS keeps no statistics for --timings alone
          (code, _, err) <- golemIn root ["build", "--target", "pdf", "--timings", ".." </> "phases.json"]
          assertEqual err ExitSuccess code
          Just json <- J.decode <$> BL.readFile (root </> ".." </> "phases.json")
          field "schema" json @?= J.String "golem.build.timings.v1"
          field "rts" json @?= J.Null,
      testCase "root ADR 0831 I4: what a stage makes is what the next is given" $
        withProjectOf (`writeProject` twoRoundBody) $ \root -> do
          (_, report) <- timedBuild WithStages root [TargetPdf]
          let spans = spansOf (trRoot report)
              each phase kind = [n | s <- spans, tsPhase s == phase, n <- tsIr s, icKind n == kind]
              result n = icMade n + icReused n
              chained (from, kindFrom) (to, kindTo) = do
                let made = map result (each from kindFrom)
                assertBool (show (from, kindFrom)) (not (null made) && all (> 0) made)
                assertEqual (show (from, kindFrom, to, kindTo)) made (map icProcessed (each to kindTo))
          chained (PhaseEvaluateS0, "document.node") (PhaseEvaluateS1, "document.node")
          chained (PhaseLayoutCompose, "composition") (PhaseLayoutFlow, "composition")
          chained (PhaseLayoutCompose, "line") (PhaseLayoutFlow, "line")
          chained (PhaseLayoutFlow, "flow") (PhaseLayoutPaginate, "flow")
          chained (PhaseLayoutFlow, "lineBox") (PhaseLayoutPaginate, "lineBox")
          chained (PhasePdfDraw, "mark") (PhasePdfSerialize, "mark")
          chained (PhasePdfDraw, "glyph") (PhasePdfSerialize, "glyph")
          assertBool "operators" (all ((> 0) . icMade) (each PhasePdfSerialize "pdf.operator")),
      testCase "root ADR 0831 I5: a round tells the units composed from those taken over" $
        withProjectOf (`writeProject` twoRoundBody) $ \root -> do
          (_, report) <- timedBuild WithStages root [TargetPdf]
          -- two paragraphs, the first with a reference to a page
          [(icMade n, icReused n) | s <- spansOf (trRoot report), tsPhase s == PhaseLayoutCompose, n <- tsIr s, icKind n == "composition"]
            @?= [(2, 0), (1, 1)],
      testCase "root ADR 0831 I6: the counts do not depend on the capabilities" $
        withProjectOf (`writeProject` twoRoundBody) $ \root -> do
          one <- counts <$> detailedReport root ["--target", "pdf", "--source-map", "+RTS", "-N1", "-RTS"] ExitSuccess
          four <- counts <$> detailedReport root ["--target", "pdf", "--source-map", "+RTS", "-N4", "-RTS"] ExitSuccess
          assertBool "counts" (not (null one))
          four @?= one,
      testCase "root ADR 0831 I7: the counts are in the span of their stage, and counted after it" $
        withProjectOf (`writeProject` plainBody) $ \root -> do
          json <- detailedReport root ["--target", "pdf", "--source-map"] ExitSuccess
          let check s = do
                let phases = map phaseOf (childrenOf s)
                    counting = [stage | (stage, next) <- zip (filter (/= "measure.walk") phases) (drop 1 (filter (/= "measure.walk") phases)), next == "measure.count"]
                [phaseOf c | c <- childrenOf s, not (null (countsOf c))] @?= counting
                mapM_ check (childrenOf s)
          check json,
      testCase "root ADR 0831 A1: the report of the command tells the garbage collector and the threads" $
        withProjectOf (`writeProject` plainBody) $ \root -> do
          -- a time that goes back is null (I2), so one of a few builds has to tell each
          reports <- replicateM 3 (detailedReport root ["--target", "pdf"] ExitSuccess)
          let tells key = any (isNumber . field key) reports
          forM_ ["gcElapsedNs", "gcCpuNs"] $ \key -> assertBool (show key) (tells key)
          assertEqual "runnableNs" (os `elem` ["darwin", "linux"]) (tells "runnableNs")
    ]
  where
    isNumber = \case
      J.Number _ -> True
      _ -> False
    counts json = [(phaseOf s, countsOf s) | s <- jsonSpans json]

countsOf :: J.Value -> [J.Value]
countsOf s = case field "ir" s of
  J.Array ns -> toList ns
  _ -> []

-- | A report of one span, from the readings of its start and its end: the clock, the CPU time, the time of the threads and the RTS.
oneSpan :: (Word64, Word64) -> (Word64, Word64) -> (Maybe Word64, Maybe Word64) -> (Maybe RtsStatsSnapshot, Maybe RtsStatsSnapshot) -> IO TimingsReport
oneSpan now cpu runnable rts = do
  nows <- readings now
  cpus <- readings cpu
  runnables <- readings runnable
  -- the session reads the RTS at its own start and end too
  collectors <- newIORef [fst rts, fst rts, snd rts, snd rts]
  session <-
    startTimingsSession
      WithStages
      TimingsClock {tcNowNs = next nows, tcRts = next collectors, tcCpuNs = next cpus, tcRunnableNs = next runnables, tcForce = \_ _ -> pure ()}
  withTimingsSpan session PhaseBuild [] (pure ())
  finishTimingsSession session "0.0.0" "dev" ResultOk >>= either (assertFailure . ("no report: " <>) . show @Text) pure
  where
    readings (a, b) = newIORef [a, b]
    next ref = atomicModifyIORef' ref $ \case
      r : rs -> (rs, r)
      [] -> error "more readings than a span has"
