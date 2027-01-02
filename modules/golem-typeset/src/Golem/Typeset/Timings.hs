{-# LANGUAGE MultiWayIf #-}
{-# LANGUAGE RankNTypes #-}

{- | Hierarchical phase timings and optional GHC RTS GC statistics for
@golem build --timings FILE@ (root ADR 0683), and the stages and the CPU
time that @--timings-detail@ adds (root ADR 0801), with the parallelism, the
time of the garbage collector and the counts of the values the stages went
through (root ADR 0831).
-}
module Golem.Typeset.Timings
  ( TimingsPhase (..),
    TimingsTarget (..),
    TimingsResult (..),
    TimingsDetail (..),
    TimingsSpan (..),
    CpuTime (..),
    GcTime (..),
    RtsStatsSnapshot (..),
    RtsDelta (..),
    TimingsReport (..),
    TimingsClock (..),
    TimingsObserver (..),
    TimingsSession,
    realTimingsClock,
    observerOfSession,
    observeSpan,
    measuresStages,
    observeForced,
    observeStage,
    StageRunner (..),
    stagesFor,
    startTimingsSession,
    withTimingsSpan,
    finishTimingsSession,
    computeRtsDelta,
    encodeTimingsReport,
    sortTimingsTargets,
    renderTargetName,
    renderPhaseName,
  )
where

import Control.DeepSeq (rnf)
import Control.Exception (SomeException, evaluate, mask, throwIO, try)
import Control.Monad (join, unless, when)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Char (ord)
import Data.Containers.ListUtils (nubOrd)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Int (Int64)
import Data.List (intersperse, sort)
import Data.Maybe (isJust, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32, Word64)
import GHC.Clock (getMonotonicTimeNSec)
import GHC.Conc (getNumCapabilities)
import GHC.Stats (RTSStats (..), getRTSStats, getRTSStatsEnabled)
import Golem.Doc.Count (IrCount (..))
import Numeric (showHex)
import System.CPUTime (getCPUTime)

data TimingsPhase
  = PhaseBuild
  | PhaseEvaluate
  | PhasePlan
  | PhaseBibliography
  | PhaseWebPrepare
  | PhaseTarget
  | PhasePdfPrepare
  | PhasePdfFonts
  | PhasePdfIntent
  | PhasePdfLayout
  | PhasePdfHalftone
  | PhasePdfEmbed
  | PhasePdfWrite
  | PhasePdfKeep
  | PhaseApproval
  | -- the phases below are only in a detailed report (root ADR 0801)
    PhaseEvaluateLoad
  | PhaseEvaluateExtensions
  | PhaseEvaluateAssets
  | PhaseEvaluateStatic
  | PhaseEvaluateS0
  | PhaseEvaluateS1
  | PhaseLayoutRound
  | PhaseLayoutCompose
  | PhaseLayoutFlow
  | PhaseLayoutPaginate
  | PhasePdfDraw
  | PhasePdfSerialize
  | PhasePdfSourceMap
  | PhaseMeasureWalk
  | -- | the counting of the values of the stage before it (root ADR 0831)
    PhaseMeasureCount
  | -- | golem preflight, its one check, and a page of it (root ADR 0899)
    PhasePreflight
  | PhasePreflightFonts
  | PhasePreflightChecks
  | PhasePreflightAreas
  | PhasePreflightCheck !Text
  | PhasePreflightPage !Int !Int
  deriving stock (Eq, Ord, Show)

data TimingsTarget
  = TTargetHtml
  | TTargetEpub
  | TTargetText
  | TTargetMarkdown
  | TTargetPdf
  | TTargetPdfScreen
  deriving stock (Eq, Ord, Show, Enum, Bounded)

data TimingsResult
  = ResultOk
  | ResultError
  | ResultInterrupted
  deriving stock (Eq, Show)

{- | What a session measures: the phases of root ADR 0683, which evaluate
nothing for the sake of the measurement, or also the stages in them and the
CPU time (root ADR 0801), which do.
-}
data TimingsDetail = PhasesOnly | WithStages
  deriving stock (Eq, Show)

-- | The CPU time of the whole process in a span, and without its children.
data CpuTime = CpuTime
  { ctNs :: !Word64,
    ctSelfNs :: !Word64
  }
  deriving stock (Eq, Show)

{- | The time the garbage collector took in a span, elapsed and of the CPU,
of a process whose RTS keeps its statistics (root ADR 0831).
-}
data GcTime = GcTime
  { gtElapsedNs :: !(Maybe Word64),
    gtCpuNs :: !(Maybe Word64),
    gtAllocated :: !(Maybe Word64)
  }
  deriving stock (Eq, Show)

data TimingsSpan = TimingsSpan
  { tsPhase :: !TimingsPhase,
    tsTargets :: ![TimingsTarget],
    tsElapsedNs :: !Word64,
    tsSelfNs :: !Word64,
    -- | in the spans of a session 'WithStages' only
    tsCpu :: !(Maybe CpuTime),
    {- | the time the threads of the process were ready to run, those on a CPU
    and those waiting for one, added up; Nothing where the system does not
    tell it (root ADR 0831)
    -} tsRunnableNs :: !(Maybe Word64),
    tsGc :: !GcTime,
    -- | the values the stage was given and made (root ADR 0831)
    tsIr :: ![IrCount],
    tsFinished :: !Bool,
    tsChildren :: ![TimingsSpan]
  }
  deriving stock (Eq, Show)

data RtsStatsSnapshot = RtsStatsSnapshot
  { rssAllocatedBytes :: !Word64,
    rssGcs :: !Word32,
    rssMajorGcs :: !Word32,
    rssGcCpuNs :: !Int64,
    rssGcElapsedNs :: !Int64,
    rssCopiedBytes :: !Word64,
    rssMaxLiveBytes :: !Word64,
    rssMaxMemInUseBytes :: !Word64
  }
  deriving stock (Eq, Show)

data RtsDelta = RtsDelta
  { rdAllocatedBytes :: !Word64,
    rdGcs :: !Word32,
    rdMajorGcs :: !Word32,
    rdGcCpuNs :: !Word64,
    rdCopiedBytes :: !Word64,
    rdMaxLiveBytes :: !Word64,
    rdMaxMemInUseBytes :: !Word64
  }
  deriving stock (Eq, Show)

data TimingsReport = TimingsReport
  { trGolemVersion :: !Text,
    trProfile :: !Text,
    trResult :: !TimingsResult,
    -- | how many Haskell threads run at once at most, in the report of a session 'WithStages' (root ADR 0831)
    trCapabilities :: !(Maybe Int),
    trRoot :: !TimingsSpan,
    trRts :: !(Maybe RtsDelta)
  }
  deriving stock (Eq, Show)

data TimingsClock = TimingsClock
  { tcNowNs :: IO Word64,
    tcRts :: IO (Maybe RtsStatsSnapshot),
    -- | the CPU time of the process; not read by a session of 'PhasesOnly'
    tcCpuNs :: IO Word64,
    -- | the time of 'tsRunnableNs' so far; not read by a session of 'PhasesOnly'
    tcRunnableNs :: IO (Maybe Word64),
    {- | evaluates a value by the function given, to end a stage and to walk
    its result again; not run by a session of 'PhasesOnly'. The function and
    the value come apart, so that the second walk is not shared with the first.
    -} tcForce :: forall a. (a -> ()) -> a -> IO ()
  }

data TimingsObserver = TimingsObserver
  { runTimedSpan :: forall a. TimingsPhase -> [TimingsTarget] -> IO a -> IO a,
    -- | what a stage does to be measured; Nothing when the stages are not measured
    observedStage :: !(Maybe StageMeasure)
  }

data StageMeasure = StageMeasure
  { -- | evaluates the result of a stage by the function given
    smForce :: forall a. (a -> ()) -> a -> IO (),
    -- | puts the counts in the last span of the phase that ended in the span now open
    smCount :: TimingsPhase -> [IrCount] -> IO ()
  }

data ActiveFrame = ActiveFrame
  { afId :: !Int,
    afPhase :: !TimingsPhase,
    afTargets :: ![TimingsTarget],
    afStartNs :: !Word64,
    afStartCpuNs :: !(Maybe Word64),
    afStartRunnableNs :: !(Maybe Word64),
    afStartGc :: !GcTime,
    afChildren :: !(IORef [(Int, TimingsSpan)])
  }

data TimingsSession = TimingsSession
  { tsDetail :: !TimingsDetail,
    tsClock :: !TimingsClock,
    tsStartRts :: !(Maybe RtsStatsSnapshot),
    tsNextId :: !(IORef Int),
    tsStack :: !(IORef [ActiveFrame]),
    tsRoot :: !(IORef (Maybe TimingsSpan)),
    tsFailure :: !(IORef (Maybe Text))
  }

-- | The clock of the process, with the reading of 'tcRunnableNs', which is of the system.
realTimingsClock :: IO (Maybe Word64) -> TimingsClock
realTimingsClock runnable =
  TimingsClock
    { tcNowNs = getMonotonicTimeNSec,
      tcRts = readRts,
      -- picoseconds, of all the threads and the garbage collector
      tcCpuNs = fromInteger . (`div` 1000) <$> getCPUTime,
      tcRunnableNs = runnable,
      tcForce = \force value -> evaluate (force value)
    }
  where
    readRts = do
      enabled <- getRTSStatsEnabled
      if not enabled
        then pure Nothing
        else do
          st <- getRTSStats
          pure $
            Just
              RtsStatsSnapshot
                { rssAllocatedBytes = allocated_bytes st,
                  rssGcs = gcs st,
                  rssMajorGcs = major_gcs st,
                  rssGcCpuNs = gc_cpu_ns st,
                  rssGcElapsedNs = gc_elapsed_ns st,
                  rssCopiedBytes = copied_bytes st,
                  rssMaxLiveBytes = max_live_bytes st,
                  rssMaxMemInUseBytes = max_mem_in_use_bytes st
                }

observerOfSession :: TimingsSession -> TimingsObserver
observerOfSession session =
  TimingsObserver
    { runTimedSpan = withTimingsSpan session,
      observedStage = case tsDetail session of
        PhasesOnly -> Nothing
        WithStages -> Just StageMeasure {smForce = tcForce (tsClock session), smCount = recordCounts session}
    }

observeSpan :: Maybe TimingsObserver -> TimingsPhase -> [TimingsTarget] -> IO a -> IO a
observeSpan Nothing _ _ act = act
observeSpan (Just obs) phase targets act = runTimedSpan obs phase targets act

-- | Whether the stages are measured (root ADR 0801).
measuresStages :: Maybe TimingsObserver -> Bool
measuresStages = maybe False (isJust . observedStage)

{- | A stage whose result is evaluated by the function given before its span
ends, and is then walked once more in a span 'PhaseMeasureWalk' beside it,
whose time is what the first walk cost at most (root ADR 0801). The values
it went through are counted by the second function in a span of their own
after it (root ADR 0831). Runs the action alone when the stages are not
measured. The first function leaves out what must not be evaluated:
functions, and values the build would never ask for.
-}
observeForced :: Maybe TimingsObserver -> TimingsPhase -> [TimingsTarget] -> (a -> ()) -> (a -> [IrCount]) -> IO a -> IO a
observeForced observer phase targets force counts act = case observer of
  Just obs | Just measure <- observedStage obs -> do
    result <- runTimedSpan obs phase targets $ do
      made <- act
      smForce measure force made
      pure made
    runTimedSpan obs PhaseMeasureWalk targets (smForce measure force result)
    countStage obs measure phase targets (counts result)
    pure result
  _ -> act

-- | A stage that makes its result whole by itself, as one that writes a file; without a walk (root ADR 0801), with its counts (root ADR 0831).
observeStage :: Maybe TimingsObserver -> TimingsPhase -> [TimingsTarget] -> [IrCount] -> IO a -> IO a
observeStage observer phase targets counts act = case observer of
  Just obs | Just measure <- observedStage obs -> do
    result <- runTimedSpan obs phase targets act
    countStage obs measure phase targets counts
    pure result
  _ -> act

-- | Counts in a span of its own, so that no stage has the time of the counting; nothing for a stage without counts.
countStage :: TimingsObserver -> StageMeasure -> TimingsPhase -> [TimingsTarget] -> [IrCount] -> IO ()
countStage obs measure phase targets counts = unless (null counts) $ do
  runTimedSpan obs PhaseMeasureCount targets (smForce measure rnf counts)
  smCount measure phase counts

{- | 'observeForced' for the outputs of one layout, which its stages are
measured for: the function that evaluates the result, and that of its counts.
-}
newtype StageRunner = StageRunner {runStage :: forall a. TimingsPhase -> (a -> ()) -> (a -> [IrCount]) -> IO a -> IO a}

stagesFor :: Maybe TimingsObserver -> [TimingsTarget] -> StageRunner
stagesFor observer targets = StageRunner (\phase force counts act -> observeForced observer phase targets force counts act)

startTimingsSession :: TimingsDetail -> TimingsClock -> IO TimingsSession
startTimingsSession detail clock = do
  rts0 <- tcRts clock
  TimingsSession detail clock rts0
    <$> newIORef 0
    <*> newIORef []
    <*> newIORef Nothing
    <*> newIORef Nothing

recordFailure :: TimingsSession -> Text -> IO ()
recordFailure session why =
  atomicModifyIORef' (tsFailure session) $ \case
    Nothing -> (Just why, ())
    existing -> (existing, ())

-- | Puts counts in the last span of a phase that ended in the span now open.
recordCounts :: TimingsSession -> TimingsPhase -> [IrCount] -> IO ()
recordCounts session phase counts = do
  stack <- readIORef (tsStack session)
  found <- case stack of
    [] -> pure False
    frame : _ -> atomicModifyIORef' (afChildren frame) $ \children ->
      case break ((== phase) . tsPhase . snd) children of
        (later, (fid, stage) : earlier) -> (later <> ((fid, stage {tsIr = counts}) : earlier), True)
        _ -> (children, False)
  unless found (recordFailure session "数を書く計測区間がありません")

withTimingsSpan :: TimingsSession -> TimingsPhase -> [TimingsTarget] -> IO a -> IO a
withTimingsSpan session phase rawTargets act = mask $ \restore -> do
  t0 <- tcNowNs (tsClock session)
  cpu0 <- readCpu
  runnable0 <- readRunnable
  gc0 <- readGc
  fid <- atomicModifyIORef' (tsNextId session) (\n -> (n + 1, n))
  childrenRef <- newIORef []
  let frame = ActiveFrame fid phase (sortTimingsTargets rawTargets) t0 cpu0 runnable0 gc0 childrenRef
  atomicModifyIORef' (tsStack session) (\fs -> (frame : fs, ()))
  res <-
    try (restore act) >>= \case
      Right a -> pure (Right a)
      Left (e :: SomeException) -> do
        -- Mark aborted so an interrupted build never publishes a partial report; the spans of a preflight so far are told (root ADR 0899).
        bottom <- listToMaybe . reverse <$> readIORef (tsStack session)
        unless (maybe False ((== PhasePreflight) . afPhase) bottom) $ do
          recordFailure session "計測が中断されました"
          atomicModifyIORef' (tsStack session) (\fs -> (filter ((/= fid) . afId) fs, ()))
        pure (Left e)
  t1 <- tcNowNs (tsClock session)
  cpu1 <- readCpu
  runnable1 <- readRunnable
  gc1 <- readGc
  popped <- atomicModifyIORef' (tsStack session) $ \case
    (top : rest) | afId top == fid -> (rest, Right (top, listToMaybe rest))
    fs -> (filter ((/= fid) . afId) fs, Left ())
  case popped of
    Left () -> recordFailure session "計測区間の入れ子が不正です"
    Right (me, parent)
      | t1 < afStartNs me -> recordFailure session "単調時計が逆行しました"
      | cpu1 < afStartCpuNs me -> recordFailure session "CPU 時間が逆行しました"
      | otherwise -> do
          let elapsed = t1 - afStartNs me
              cpu = (-) <$> cpu1 <*> afStartCpuNs me
          childrenPairs <- reverse <$> readIORef (afChildren me)
          let children = map snd childrenPairs
              childSum = sum (map tsElapsedNs children)
              childCpuSum = sum [ctNs c | Just c <- map tsCpu children]
              gcSince time = join (since <$> time (afStartGc me) <*> time gc1)
              place sp = case parent of
                Just p -> do
                  dup <- atomicModifyIORef' (afChildren p) $ \xs ->
                    if any ((== fid) . fst) xs
                      then (xs, True)
                      else ((fid, sp) : xs, False)
                  when dup (recordFailure session "子の区間が重複しました")
                Nothing -> do
                  existing <- readIORef (tsRoot session)
                  case existing of
                    Nothing -> writeIORef (tsRoot session) (Just sp)
                    Just _ -> recordFailure session "ルート区間が重複しました"
          if
            | childSum > elapsed -> recordFailure session "子の経過時間の合計が親を超えました"
            | maybe False (childCpuSum >) cpu -> recordFailure session "子の CPU 時間の合計が親を超えました"
            | otherwise ->
                place
                  TimingsSpan
                    { tsPhase = afPhase me,
                      tsTargets = afTargets me,
                      tsElapsedNs = elapsed,
                      tsSelfNs = elapsed - childSum,
                      tsCpu = (\c -> CpuTime {ctNs = c, ctSelfNs = c - childCpuSum}) <$> cpu,
                      tsRunnableNs = join (since <$> afStartRunnableNs me <*> runnable1),
                      -- each on its own: the RTS may take back the one and not the other
                      tsGc = GcTime {gtElapsedNs = gcSince gtElapsedNs, gtCpuNs = gcSince gtCpuNs, gtAllocated = gcSince gtAllocated},
                      tsIr = [],
                      tsFinished = either (const False) (const True) res,
                      tsChildren = children
                    }
  either throwIO pure res
  where
    readCpu = case tsDetail session of
      PhasesOnly -> pure Nothing
      WithStages -> Just <$> tcCpuNs (tsClock session)
    readRunnable = case tsDetail session of
      PhasesOnly -> pure Nothing
      WithStages -> tcRunnableNs (tsClock session)
    readGc = case tsDetail session of
      PhasesOnly -> pure (GcTime Nothing Nothing Nothing)
      WithStages -> (\rts -> GcTime (told . rssGcElapsedNs <$> rts) (told . rssGcCpuNs <$> rts) (rssAllocatedBytes <$> rts)) <$> tcRts (tsClock session)
    told = fromIntegral . max 0
    -- the system and the RTS may take back a little of what they told: such a span has no value
    since before after = if after >= before then Just (after - before) else Nothing

finishTimingsSession :: TimingsSession -> Text -> Text -> TimingsResult -> IO (Either Text TimingsReport)
finishTimingsSession session version profile result = do
  failed <- readIORef (tsFailure session)
  stack <- readIORef (tsStack session)
  root <- readIORef (tsRoot session)
  case (failed, stack, root) of
    (Just why, _, _) -> pure (Left why)
    (Nothing, _ : _, _) -> pure (Left "閉じていない計測区間があります")
    (Nothing, [], Nothing) -> pure (Left "ルートの計測区間がありません")
    (Nothing, [], Just rootSpan) -> do
      rts1 <- tcRts (tsClock session)
      capabilities <- case tsDetail session of
        PhasesOnly -> pure Nothing
        WithStages -> Just <$> getNumCapabilities
      pure $
        Right
          TimingsReport
            { trGolemVersion = version,
              trProfile = profile,
              trResult = result,
              trCapabilities = capabilities,
              trRoot = rootSpan,
              trRts = computeRtsDelta (tsStartRts session) rts1
            }

computeRtsDelta :: Maybe RtsStatsSnapshot -> Maybe RtsStatsSnapshot -> Maybe RtsDelta
computeRtsDelta (Just a) (Just b)
  | rssAllocatedBytes b >= rssAllocatedBytes a,
    rssGcs b >= rssGcs a,
    rssMajorGcs b >= rssMajorGcs a,
    rssGcCpuNs a >= 0,
    rssGcCpuNs b >= rssGcCpuNs a =
      Just
        RtsDelta
          { rdAllocatedBytes = rssAllocatedBytes b - rssAllocatedBytes a,
            rdGcs = rssGcs b - rssGcs a,
            rdMajorGcs = rssMajorGcs b - rssMajorGcs a,
            rdGcCpuNs = fromIntegral (rssGcCpuNs b - rssGcCpuNs a),
            rdCopiedBytes = rssCopiedBytes b - rssCopiedBytes a,
            rdMaxLiveBytes = rssMaxLiveBytes b,
            rdMaxMemInUseBytes = rssMaxMemInUseBytes b
          }
computeRtsDelta _ _ = Nothing

sortTimingsTargets :: [TimingsTarget] -> [TimingsTarget]
sortTimingsTargets = nubOrd . sort

renderTargetName :: TimingsTarget -> Text
renderTargetName = \case
  TTargetHtml -> "html"
  TTargetEpub -> "epub"
  TTargetText -> "text"
  TTargetMarkdown -> "markdown"
  TTargetPdf -> "pdf"
  TTargetPdfScreen -> "pdf-screen"

renderPhaseName :: TimingsPhase -> Text
renderPhaseName = \case
  PhaseBuild -> "build"
  PhaseEvaluate -> "evaluate"
  PhasePlan -> "plan"
  PhaseBibliography -> "bibliography"
  PhaseWebPrepare -> "web.prepare"
  PhaseTarget -> "target"
  PhasePdfPrepare -> "pdf.prepare"
  PhasePdfFonts -> "pdf.fonts"
  PhasePdfIntent -> "pdf.intent"
  PhasePdfLayout -> "pdf.layout"
  PhasePdfHalftone -> "pdf.halftone"
  PhasePdfEmbed -> "pdf.embed"
  PhasePdfWrite -> "pdf.write"
  PhasePdfKeep -> "pdf.keep"
  PhaseApproval -> "approval"
  PhaseEvaluateLoad -> "evaluate.load"
  PhaseEvaluateExtensions -> "evaluate.extensions"
  PhaseEvaluateAssets -> "evaluate.assets"
  PhaseEvaluateStatic -> "evaluate.static"
  PhaseEvaluateS0 -> "evaluate.s0"
  PhaseEvaluateS1 -> "evaluate.s1"
  PhaseLayoutRound -> "layout.round"
  PhaseLayoutCompose -> "layout.compose"
  PhaseLayoutFlow -> "layout.flow"
  PhaseLayoutPaginate -> "layout.paginate"
  PhasePdfDraw -> "pdf.draw"
  PhasePdfSerialize -> "pdf.serialize"
  PhasePdfSourceMap -> "pdf.sourceMap"
  PhaseMeasureWalk -> "measure.walk"
  PhaseMeasureCount -> "measure.count"
  PhasePreflight -> "preflight"
  PhasePreflightFonts -> "preflight.fonts"
  PhasePreflightChecks -> "preflight.checks"
  PhasePreflightAreas -> "preflight.areas"
  PhasePreflightCheck _ -> "preflight.check"
  PhasePreflightPage {} -> "preflight.page"

-- | The report as JSON: v3 when it is of a session 'WithStages' (root ADR 0801, root ADR 0831), else v1 (root ADR 0683).
encodeTimingsReport :: TimingsReport -> BL.ByteString
encodeTimingsReport r =
  B.toLazyByteString $
    jsonObj
      ( [ ("schema", jsonStr (maybe (if tsPhase (trRoot r) == PhasePreflight then "golem.preflight.timings.v1" else "golem.build.timings.v1") (const (if tsPhase (trRoot r) == PhasePreflight then "golem.preflight.timings.v1" else "golem.build.timings.v4")) (trCapabilities r))),
          ("golemVersion", jsonStr (trGolemVersion r)),
          ("profile", jsonStr (trProfile r)),
          ("result", jsonStr (case trResult r of ResultOk -> "ok"; ResultError -> "error"; ResultInterrupted -> "interrupted"))
        ]
          <> [("capabilities", B.intDec n) | Just n <- [trCapabilities r]]
          <> [ ("root", encodeSpan (trRoot r)),
               ("rts", orNull encodeRts (trRts r))
             ]
      )
      <> B.char7 '\n'
  where
    encodeSpan sp =
      jsonObj $
        [ ("phase", jsonStr (renderPhaseName (tsPhase sp))),
          ("targets", jsonArr (map (jsonStr . renderTargetName) (tsTargets sp))),
          ("elapsedNs", B.word64Dec (tsElapsedNs sp)),
          ("selfNs", B.word64Dec (tsSelfNs sp))
        ]
          <> (case tsPhase sp of PhasePreflightCheck name -> [("check", jsonStr name)]; PhasePreflightPage page areas -> [("page", B.intDec page), ("areas", B.intDec areas)]; _ -> [])
          <> [("finished", B.string7 (if tsFinished sp then "true" else "false")) | tsPhase (trRoot r) == PhasePreflight]
          <> maybe [] (encodeUse sp) (tsCpu sp)
          <> [("children", jsonArr (map encodeSpan (tsChildren sp)))]
    -- the keys of a detailed report
    encodeUse sp c =
      [ ("cpuNs", B.word64Dec (ctNs c)),
        ("selfCpuNs", B.word64Dec (ctSelfNs c)),
        ("runnableNs", orNull B.word64Dec (tsRunnableNs sp)),
        ("gcElapsedNs", orNull B.word64Dec (gtElapsedNs (tsGc sp))),
        ("gcCpuNs", orNull B.word64Dec (gtCpuNs (tsGc sp))),
        ("allocatedBytes", orNull B.word64Dec (gtAllocated (tsGc sp))),
        ("parallelism", perElapsed (Just (ctNs c))),
        ("runnableParallelism", perElapsed (tsRunnableNs sp)),
        ("ir", jsonArr (map encodeCount (tsIr sp)))
      ]
      where
        perElapsed = orNull id . (>>= (`hundredthsOf` tsElapsedNs sp))
    encodeCount n =
      jsonObj
        [ ("kind", jsonStr (icKind n)),
          ("processed", B.intDec (icProcessed n)),
          ("made", B.intDec (icMade n)),
          ("reused", B.intDec (icReused n))
        ]
    -- a quotient rounded to two decimals; none over no time
    hundredthsOf part whole
      | whole == 0 = Nothing
      | otherwise =
          let (units, rest) = ((toInteger part * 200 + toInteger whole) `div` (2 * toInteger whole)) `divMod` 100
           in Just (B.integerDec units <> B.char7 '.' <> (if rest < 10 then B.char7 '0' else mempty) <> B.integerDec rest)
    orNull = maybe (B.string7 "null")
    encodeRts d =
      jsonObj
        [ ("copiedBytes", B.word64Dec (rdCopiedBytes d)), ("maxLiveBytes", B.word64Dec (rdMaxLiveBytes d)), ("maxMemInUseBytes", B.word64Dec (rdMaxMemInUseBytes d)),
          ("allocatedBytes", B.word64Dec (rdAllocatedBytes d)),
          ("gcs", B.word32Dec (rdGcs d)),
          ("majorGcs", B.word32Dec (rdMajorGcs d)),
          ("gcCpuNs", B.word64Dec (rdGcCpuNs d))
        ]
    jsonObj fs = B.char7 '{' <> mconcat (intersperse (B.char7 ',') [jsonStr k <> B.char7 ':' <> v | (k, v) <- fs]) <> B.char7 '}'
    jsonArr xs = B.char7 '[' <> mconcat (intersperse (B.char7 ',') xs) <> B.char7 ']'
    jsonStr t = B.char7 '"' <> T.foldr (\c acc -> escapeChar c <> acc) (B.char7 '"') t
    escapeChar = \case
      '"' -> B.string7 "\\\""
      '\\' -> B.string7 "\\\\"
      '\n' -> B.string7 "\\n"
      '\r' -> B.string7 "\\r"
      '\t' -> B.string7 "\\t"
      '\b' -> B.string7 "\\b"
      '\f' -> B.string7 "\\f"
      c
        | ord c < 0x20 -> B.string7 ("\\u" <> pad4 (showHex (ord c) ""))
        | otherwise -> B.byteString (TE.encodeUtf8 (T.singleton c))
    pad4 s = replicate (4 - length s) '0' <> s
