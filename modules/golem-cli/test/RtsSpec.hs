-- | The native executable's startup settings (root ADR 0590).
module RtsSpec (rtsTests) where

import Control.Monad (forM_)
import Data.List (isInfixOf, isPrefixOf)
import GHC.Conc (getNumProcessors)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode, readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

rtsTests :: TestTree
rtsTests =
  testGroup
    "the runtime of golem"
    [ testCase "root ADR 0590 I1: lsp, check and --version set the small startup profile" $ do
        processors <- getNumProcessors
        forM_ ["lsp", "check", "--version"] $ \command -> do
          -- the server reads the statistics of the collector (root ADR 0896)
          let expected = [if processors == 1 then "-N1" else "-N2", "-A64m"] <> ["-T" | command == "lsp"]
          assertSettings [command, "+RTS", "--info", "-RTS"] expected
          assertSettings ["+RTS", "--info", "-RTS", command] expected,
      testCase "root ADR 0590 I2: build and unrecognized commands set the threaded build profile" $
        forM_ [[], ["build"], ["unknown"], ["+RTS", "lsp", "-RTS"]] $ \args ->
          assertSettings (["+RTS", "--info", "-RTS"] <> args) ["-N", "-A64m"],
      -- GHCRTS comes after -with-rtsopts, so the check of the environment
      -- can change the number of capabilities (docs/adr/0050)
      testCase "root ADR 0590 I3: GHCRTS=-N1 overrides the small startup profile" $
        usingN "-N1" [] "-N1",
      testCase "root ADR 0590 I3: command-line -N4 overrides GHCRTS=-N1" $
        usingN "-N1" ["-N4"] "-N4",
      -- golem is not linked with -rtsopts: the options of the collector
      -- cannot be changed from outside (docs/adr/0050, docs/adr/0249)
      testCase "root ADR 0590 I3: +RTS -A8m is refused" $ do
        (code, _, err) <- readProcessWithExitCode "golem" ["check", "+RTS", "-A8m", "-RTS"] ""
        (code, "Most RTS options are disabled" `isInfixOf` err) @?= (ExitFailure 1, True)
    ]
  where
    cleanEnv = filter ((/= "GHCRTS") . fst) <$> getEnvironment
    assertSettings args expected = do
      clean <- cleanEnv
      (code, out, _) <- readCreateProcessWithExitCode (proc "golem" args) {env = Just clean} ""
      assertEqual (show args) (ExitSuccess, True, Just expected) (code, rtsWay `isInfixOf` out, words <$> infoValue "Flag -with-rtsopts" out)
    usingN inherited cli expected = do
      clean <- cleanEnv
      (code, _, err) <- readCreateProcessWithExitCode (proc "golem" (["--version", "+RTS", "-s"] <> cli <> ["-RTS"])) {env = Just (("GHCRTS", inherited) : clean)} ""
      assertEqual err (ExitSuccess, True) (code, ("using " <> expected <> ")") `isInfixOf` err)
    rtsWay = "(\"RTS way\", \"rts_thr\")"

{- | The value of a field of @+RTS --info@, whose lines are
@,("NAME", "VALUE")@.
-}
infoValue :: String -> String -> Maybe String
infoValue name out = case [rest | l <- lines out, Just rest <- [stripTo (dropWhile (`elem` (" ,[" :: String)) l)]] of
  (v : _) -> Just (takeWhile (/= '"') v)
  [] -> Nothing
  where
    key = "(\"" <> name <> "\", \""
    stripTo l
      | key `isPrefixOf` l = Just (drop (length key) l)
      | otherwise = Nothing
