-- | The two CLI paths through the build pipeline (Golem ADR 0337).
module Golem.Cli.BuildCommand (BuildMode (..), runBuild, jsonResult) where

import Data.Text (Text)
import Golem.Driver
import Golem.Syntax
import System.Exit (ExitCode (..))

-- | Check only, or write the targets, with layout-map.json when the flag is set (root ADR 0663).
data BuildMode = CheckOnly | WriteTargets [Target] Bool

runBuild :: FilePath -> BuildMode -> Profile -> CropMarks -> Bool -> Bool -> IO BuildResult
runBuild root mode profile marks quiet verbose =
  let (checkOnly, targets, sourceMap) = case mode of
        CheckOnly -> (True, allTargets, False)
        WriteTargets [] m -> (False, allTargets, m)
        WriteTargets ts m -> (False, ts, m)
   in build (defaultOptions root) {optTargets = Just targets, optProfile = profile, optCheckOnly = checkOnly, optMarks = marks, optNoNotices = quiet, optVerbose = verbose, optSourceMap = sourceMap}

jsonResult :: BuildResult -> (ExitCode, Text)
jsonResult r =
  let ds = brDiagnostics r
   in (if hasErrors ds then ExitFailure 1 else ExitSuccess, renderJson (brSources r) ds)
