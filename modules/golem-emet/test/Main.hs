module Main (main) where

import CompileSpec (compileTests)
import Control.Monad (when)
import Data.Maybe (isNothing)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import DeclarationSpec (declarationTests)
import EmbedSpec (embedTests)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Watchdog (watchTests)
import HostValuesSpec (hostValuesTests)
import ImportPathSpec (importPathTests)
import PublicTypesSpec (publicTypesTests)
import RecipesSpec (recipesTests)
import System.Directory (doesFileExist)
import System.Environment (getExecutablePath, lookupEnv, setEnv)
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import Test.Tasty

main :: IO ()
main = do
  ensurePegHsEnv
  enterPackageDirectory
  -- the trees that the user keeps are neither read nor written (root ADR 0860 A4)
  withSystemTempDirectory "golem-emet-test" $ \cache -> do
    setEnv "XDG_CACHE_HOME" cache
    defaultMain (watchTests 300 (testGroup "golem-emet" [embedTests, compileTests, hostValuesTests, publicTypesTests, declarationTests, importPathTests, recipesTests]))

ensurePegHsEnv :: IO ()
ensurePegHsEnv = do
  existing <- lookupEnv "PEG_HS"
  when (isNothing existing) $ do
    exe <- getExecutablePath
    case findDistDir exe of
      Nothing -> pure ()
      Just distDir -> do
        let planPath = distDir </> "cache" </> "plan.json"
        hasPlan <- doesFileExist planPath
        when hasPlan $ do
          planText <- TIO.readFile planPath
          let exeSuffix = if os == "mingw32" then "peg-hs.exe" else "peg-hs"
          case extractPegHsBin exeSuffix planText of
            Nothing -> pure ()
            Just binPath -> do
              ok <- doesFileExist binPath
              when ok (setEnv "PEG_HS" binPath)
  where
    findDistDir p
      | takeFileName p == "dist-newstyle" = Just p
      | takeDirectory p == p = Nothing
      | otherwise = findDistDir (takeDirectory p)

    extractPegHsBin suffix = go
      where
        needle = "\"bin-file\":\""
        go rest = case T.breakOn needle rest of
          (_, restAfter)
            | T.null restAfter -> Nothing
            | otherwise ->
                let afterKey = T.drop (T.length needle) restAfter
                    (val, tailText) = T.breakOn "\"" afterKey
                 in if suffix `T.isSuffixOf` val
                      then Just (T.unpack val)
                      else go tailText
