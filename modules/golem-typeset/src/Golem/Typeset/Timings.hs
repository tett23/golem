{-# LANGUAGE MultiWayIf #-}
{-# LANGUAGE RankNTypes #-}

{- | Hierarchical phase timings and optional GHC RTS GC statistics for
@golem build --timings FILE@ (root ADR 0683), and the stages and the CPU
time that @--timings-detail@ adds (root ADR 0801).
-}
module Golem.Typeset.Timings
  ( TimingsPhase (..),
    TimingsTarget (..),
    TimingsResult (..),
    TimingsDetail (..),
    TimingsSpan (..),
    CpuTime (..),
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

import Control.Exception (evaluate, mask, onException)
import Control.Monad (when)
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
import GHC.Stats (RTSStats (..), getRTSStats, getRTSStatsEnabled)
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

data TimingsSpan = TimingsSpan
  { tsPhase :: !TimingsPhase,
    tsTargets :: ![TimingsTarget],
    tsElapsedNs :: !Word64,
    tsSelfNs :: !Word64,
    -- | in the spans of a session 'WithStages' only
    tsCpu :: !(Maybe CpuTime),
    tsChildren :: ![TimingsSpan]
  }
  deriving stock (Eq, Show)

data RtsStatsSnapshot = RtsStatsSnapshot
  { rssAllocatedBytes :: !Word64,
    rssGcs :: !Word32,
    rssMajorGcs :: !Word32,
    rssGcCpuNs :: !Int64
  }
  deriving stock (Eq, Show)

data RtsDelta = RtsDelta
  { rdAllocatedBytes :: !Word64,
    rdGcs :: !Word32,
    rdMajorGcs :: !Word32,
    rdGcCpuNs :: !Word64
  }
  deriving stock (Eq, Show)

data TimingsReport = TimingsReport
  { trGolemVersion :: !Text,
    trProfile :: !Text,
    trResult :: !TimingsResult,
    trRoot :: !TimingsSpan,
    trRts :: !(Maybe RtsDelta)
  }
  deriving stock (Eq, Show)

data TimingsClock = TimingsClock
  { tcNowNs :: IO Word64,
    tcRts :: IO (Maybe RtsStatsSnapshot),
    -- | the CPU time of the process; not read by a session of 'PhasesOnly'
    tcCpuNs :: IO Word64,
    {- | evaluates a value by the function given, to end a stage and to walk
    its result again; not run by a session of 'PhasesOnly'. The function and
    the value come apart, so that the second walk is not shared with the first.
    -} tcForce :: forall a. (a -> ()) -> a -> IO ()
  }

data TimingsObserver = TimingsObserver
  { runTimedSpan :: forall a. TimingsPhase -> [TimingsTarget] -> IO a -> IO a,
    -- | how a stage evaluates its result; Nothing when the stages are not measured
    observedForce :: !(Maybe ForceResult)
  }

newtype ForceResult = ForceResult (forall a. (a -> ()) -> a -> IO ())

data ActiveFrame = ActiveFrame
  { afId :: !Int,
    afPhase :: !TimingsPhase,
    afTargets :: ![TimingsTarget],
    afStartNs :: !Word64,
    afStartCpuNs :: !(Maybe Word64),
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

realTimingsClock :: TimingsClock
realTimingsClock =
  TimingsClock
    { tcNowNs = getMonotonicTimeNSec,
      tcRts = readRts,
      -- picoseconds, of all the threads and the garbage collector
      tcCpuNs = fromInteger . (`div` 1000) <$> getCPUTime,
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
                  rssGcCpuNs = gc_cpu_ns st
                }

observerOfSession :: TimingsSession -> TimingsObserver
observerOfSession session =
  TimingsObserver
    { runTimedSpan = withTimingsSpan session,
      observedForce = case tsDetail session of
        PhasesOnly -> Nothing
        WithStages -> Just (ForceResult (tcForce (tsClock session)))
    }

observeSpan :: Maybe TimingsObserver -> TimingsPhase -> [TimingsTarget] -> IO a -> IO a
observeSpan Nothing _ _ act = act
observeSpan (Just obs) phase targets act = runTimedSpan obs phase targets act

-- | Whether the stages are measured (root ADR 0801).
measuresStages :: Maybe TimingsObserver -> Bool
measuresStages = maybe False (isJust . observedForce)

{- | A stage whose result is evaluated by the function given before its span
ends, and is then walked once more in a span 'PhaseMeasureWalk' beside it,
whose time is what the first walk cost at most (root ADR 0801). Runs the
action alone when the stages are not measured. The function leaves out what
must not be evaluated: functions, and values the build would never ask for.
-}
observeForced :: Maybe TimingsObserver -> TimingsPhase -> [TimingsTarget] -> (a -> ()) -> IO a -> IO a
observeForced observer phase targets force act = case observer of
  Just obs | Just (ForceResult run) <- observedForce obs -> do
    result <- runTimedSpan obs phase targets $ do
      made <- act
      run force made
      pure made
    runTimedSpan obs PhaseMeasureWalk targets (run force result)
    pure result
  _ -> act

-- | A stage that makes its result whole by itself, as one that writes a file; without a walk (root ADR 0801).
observeStage :: Maybe TimingsObserver -> TimingsPhase -> [TimingsTarget] -> IO a -> IO a
observeStage observer phase targets act = case observer of
  Just obs | Just _ <- observedForce obs -> runTimedSpan obs phase targets act
  _ -> act

-- | 'observeForced' for the outputs of one layout, which its stages are measured for.
newtype StageRunner = StageRunner {runStage :: forall a. TimingsPhase -> (a -> ()) -> IO a -> IO a}

stagesFor :: Maybe TimingsObserver -> [TimingsTarget] -> StageRunner
stagesFor observer targets = StageRunner (\phase force act -> observeForced observer phase targets force act)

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

withTimingsSpan :: TimingsSession -> TimingsPhase -> [TimingsTarget] -> IO a -> IO a
withTimingsSpan session phase rawTargets act = mask $ \restore -> do
  t0 <- tcNowNs (tsClock session)
  cpu0 <- readCpu
  fid <- atomicModifyIORef' (tsNextId session) (\n -> (n + 1, n))
  childrenRef <- newIORef []
  let frame = ActiveFrame fid phase (sortTimingsTargets rawTargets) t0 cpu0 childrenRef
  atomicModifyIORef' (tsStack session) (\fs -> (frame : fs, ()))
  res <-
    restore act `onException` do
      -- Mark aborted so an interrupted build never publishes a partial report.
      recordFailure session "計測が中断されました"
      atomicModifyIORef' (tsStack session) (\fs -> (filter ((/= fid) . afId) fs, ()))
  t1 <- tcNowNs (tsClock session)
  cpu1 <- readCpu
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
                      tsChildren = children
                    }
  pure res
  where
    readCpu = case tsDetail session of
      PhasesOnly -> pure Nothing
      WithStages -> Just <$> tcCpuNs (tsClock session)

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
      pure $
        Right
          TimingsReport
            { trGolemVersion = version,
              trProfile = profile,
              trResult = result,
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
            rdGcCpuNs = fromIntegral (rssGcCpuNs b - rssGcCpuNs a)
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

-- | The report as JSON: v2 when its spans have the CPU time (root ADR 0801), else v1 (root ADR 0683).
encodeTimingsReport :: TimingsReport -> BL.ByteString
encodeTimingsReport r =
  B.toLazyByteString $
    jsonObj
      [ ("schema", jsonStr (maybe "golem.build.timings.v1" (const "golem.build.timings.v2") (tsCpu (trRoot r)))),
        ("golemVersion", jsonStr (trGolemVersion r)),
        ("profile", jsonStr (trProfile r)),
        ("result", jsonStr (case trResult r of ResultOk -> "ok"; ResultError -> "error")),
        ("root", encodeSpan (trRoot r)),
        ("rts", maybe (B.string7 "null") encodeRts (trRts r))
      ]
      <> B.char7 '\n'
  where
    encodeSpan sp =
      jsonObj $
        [ ("phase", jsonStr (renderPhaseName (tsPhase sp))),
          ("targets", jsonArr (map (jsonStr . renderTargetName) (tsTargets sp))),
          ("elapsedNs", B.word64Dec (tsElapsedNs sp)),
          ("selfNs", B.word64Dec (tsSelfNs sp))
        ]
          <> maybe [] (\c -> [("cpuNs", B.word64Dec (ctNs c)), ("selfCpuNs", B.word64Dec (ctSelfNs c))]) (tsCpu sp)
          <> [("children", jsonArr (map encodeSpan (tsChildren sp)))]
    encodeRts d =
      jsonObj
        [ ("allocatedBytes", B.word64Dec (rdAllocatedBytes d)),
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
