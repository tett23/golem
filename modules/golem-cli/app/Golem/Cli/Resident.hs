{- | Proof of concept (branch poc/resident-incremental): golem resident builds
the PDF for print of the book in the working directory once for each line of
the standard input, all in one process, and answers each with one line of JSON:
the cost of that build alone. The bits of GOLEM_RESIDENT are the parts of
'Golem.Resident.Part' that are kept between the builds, 63 when it is not set.

A line @build@ builds; a line @timings FILE@ builds with the detailed timings.
-}
module Golem.Cli.Resident (residentBuilds) where

import Control.Monad (unless)
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as K
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Lazy.Char8 qualified as BL8
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word64)
import Foreign.C.Types (CInt (..))
import Foreign.Marshal.Alloc (alloca)
import Foreign.Ptr (Ptr)
import Foreign.Storable (peek)
import GHC.Clock (getMonotonicTimeNSec)
import Golem.Cli.BuildCommand (BuildMode (..), buildOptions, jsonResult)
import Golem.Cli.Commit (golemCommit)
import Golem.Cli.RunnableTime (runnableTimeNs)
import Golem.Driver
import Golem.Driver.Version (golemVersion)
import Golem.Resident qualified as R
import Golem.Syntax.Diagnostic (Profile (..))
import System.CPUTime (getCPUTime)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.IO (hFlush, isEOF, stdout)

residentBuilds :: IO ExitCode
residentBuilds = do
  bits <- maybe 63 read <$> lookupEnv "GOLEM_RESIDENT"
  R.startResident bits
  let next = do
        end <- isEOF
        unless end $ do
          line <- getLine
          answer (words line)
          next
  next
  pure ExitSuccess

answer :: [String] -> IO ()
answer request = do
  (instructions, _, _) <- usage
  cpu <- getCPUTime
  clock <- getMonotonicTimeNSec
  result <- case request of
    ["timings", file] -> do
      session <- startTimingsSession WithStages (realTimingsClock runnableTimeNs)
      made <- build options {optTimings = Just (observerOfSession session)}
      finishTimingsSession session golemVersion "dev" ResultOk >>= either (const (pure ())) (BL.writeFile file . encodeTimingsReport)
      pure made
    _ -> build options
  let (code, report) = jsonResult result
  clock' <- code `seq` getMonotonicTimeNSec
  cpu' <- getCPUTime
  (instructions', footprint, peak) <- usage
  counts <- R.takeCounts
  BL8.putStrLn . J.encode . J.object $
    [ "ok" J..= (code == ExitSuccess),
      "G" J..= (fromIntegral (instructions' - instructions) / 1e9 :: Double),
      "cpu" J..= (fromIntegral (cpu' - cpu) / 1e12 :: Double),
      "real" J..= (fromIntegral (clock' - clock) / 1e9 :: Double),
      "footprint" J..= footprint,
      "rss" J..= peak
    ]
      <> [K.fromString name J..= ns | (name, ns) <- Map.toList (Map.fromListWith (flip (<>)) counts)]
      <> ["report" J..= T.take 2000 report | code /= ExitSuccess]
  hFlush stdout
  where
    options = (buildOptions "." (WriteTargets [TargetPdf] True) Dev NoMarks True False) {optGolemCommit = golemCommit}

usage :: IO (Word64, Word64, Word64)
usage = alloca $ \instructions -> alloca $ \footprint -> alloca $ \peak -> do
  _ <- readUsage instructions footprint peak
  (,,) <$> peek instructions <*> peek footprint <*> peek peak

foreign import ccall safe "golem_usage" readUsage :: Ptr Word64 -> Ptr Word64 -> Ptr Word64 -> IO CInt
