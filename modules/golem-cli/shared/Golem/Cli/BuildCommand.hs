-- | The two CLI paths through the build pipeline (Golem ADR 0337).
module Golem.Cli.BuildCommand (BuildMode (..), runBuild, buildOptions, jsonResult) where

import Data.Text (Text)
import Golem.Driver
import Golem.Syntax
import System.Exit (ExitCode (..))

-- | Check only, or write the targets, with layout-map.json when the flag is set (root ADR 0663).
data BuildMode = CheckOnly | WriteTargets [Target] Bool

runBuild :: FilePath -> BuildMode -> Profile -> CropMarks -> Bool -> Bool -> IO BuildResult
runBuild root mode profile marks quiet verbose = build (buildOptions root mode profile marks quiet verbose)

{- | The options of a build from the options of the command line. Every path
through the build starts from them, whether it checks the fonts or not (root
ADR 0778), and changes last what is its own, such as how the files are read
(root ADR 0674). The PDFs that golem build writes are kept (root ADR 0800).
-}
buildOptions :: FilePath -> BuildMode -> Profile -> CropMarks -> Bool -> Bool -> BuildOptions
buildOptions root mode profile marks quiet verbose =
  let (checkOnly, targets, sourceMap) = case mode of
        CheckOnly -> (True, allTargets, False)
        WriteTargets [] m -> (False, allTargets, m)
        WriteTargets ts m -> (False, ts, m)
   in (defaultOptions root) {optTargets = Just targets, optProfile = profile, optCheckOnly = checkOnly, optMarks = marks, optNoNotices = quiet, optVerbose = verbose, optSourceMap = sourceMap, optKeptPdfs = if checkOnly then NoKeptPdfs else KeepPdfs}

jsonResult :: BuildResult -> (ExitCode, Text)
jsonResult r =
  let ds = brDiagnostics r
   in (if hasErrors ds then ExitFailure 1 else ExitSuccess, renderJson (brSources r) ds)
