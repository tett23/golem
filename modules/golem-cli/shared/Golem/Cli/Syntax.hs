-- | The syntax of the sources that golem fmt and golem migrate read (root ADR 0785).
module Golem.Cli.Syntax (syntaxOfPaths) where

import Control.Monad (filterM)
import Data.Set qualified as Set
import Golem.Evaluate (manifestSyntax)
import Golem.Parser (ParserOptions, noDelimiters)
import Golem.Project (ProjectFailure)
import Golem.Project.Files (diskFiles)
import System.Directory (canonicalizePath)
import System.FilePath (isRelative, makeRelative)

{- | The syntax of each of the paths given: for a source under the working
folder, what the plugins of its manifest.toml declare, and for one outside
it, no delimiter. No path stands for the sources of the project. The
plugins that cannot be read are an error, unless every path is outside.
-}
syntaxOfPaths :: [FilePath] -> IO (Either ProjectFailure (FilePath -> ParserOptions))
syntaxOfPaths paths = do
  root <- canonicalizePath "."
  outside <- filterM (fmap (not . isRelative . makeRelative root) . canonicalizePath) paths
  let isOutside = (`Set.member` Set.fromList outside)
      syntax opts path = if isOutside path then noDelimiters else opts
  if not (null paths) && length outside == length paths
    then pure (Right (const noDelimiters))
    else fmap syntax <$> manifestSyntax (diskFiles ".") "."
