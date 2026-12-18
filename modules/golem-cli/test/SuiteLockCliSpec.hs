-- | CLI tests for @golem suite-lock@ (root ADR 0665).
module SuiteLockCliSpec (suiteLockCliTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.SuiteLock
  ( SuiteLock (..),
    Tool (..),
    renderSuiteLock,
    requiredToolIds,
  )
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

runGolem :: FilePath -> [String] -> IO (ExitCode, String, String)
runGolem cwd args =
  readCreateProcessWithExitCode (proc "golem" args) {cwd = Just cwd} ""

runGit :: FilePath -> [String] -> IO ()
runGit cwd args = do
  (code, out, err) <- readCreateProcessWithExitCode (proc "git" args) {cwd = Just cwd} ""
  assertEqual ("git " <> unwords args <> "\n" <> out <> err) ExitSuccess code

sampleHex64 :: Text
sampleHex64 = T.replicate 64 "a"

verificationLock :: SuiteLock
verificationLock =
  SuiteLock
    { suiteVersion = 1,
      suiteTools =
        Map.fromList
          [ ( tid,
              Tool
                { toolRepository = "https://github.com/tett23/" <> tid,
                  toolVersion = "0.1.0",
                  toolCommit = "0123456789abcdef0123456789abcdef01234567",
                  toolSourceSha256 = sampleHex64,
                  toolPurpose = "suite component " <> tid,
                  toolDependencies = [],
                  toolAbi = Just "abi-v1",
                  toolSourceOnly = True,
                  toolArtifacts = Map.empty
                }
            )
          | tid <- requiredToolIds
          ],
      suiteSourceDependencies = Map.empty,
      suiteVerificationSha256 = Nothing
    }

suiteLockCliTests :: TestTree
suiteLockCliTests =
  testGroup
    "suite-lock CLI (root ADR 0665)"
    [ testCase "tree-hash matches the canonical digest of root ADR 0665" $
        withSystemTempDirectory "golem-sl-tree" $ \dir -> do
          runGit dir ["init", "-q"]
          runGit dir ["config", "user.email", "test@example.com"]
          runGit dir ["config", "user.name", "Test"]
          BS.writeFile (dir </> "a") "x"
          runGit dir ["add", "a"]
          runGit dir ["commit", "-q", "-m", "init"]
          (code, out, err) <- runGolem dir ["suite-lock", "tree-hash", "--repo", dir, "--commit", "HEAD"]
          assertEqual err ExitSuccess code
          out @?= "6a148624f32a48d25222df50253f1a06cd76a08f18dc683fb334043a40e1a3bf\n",
      testCase "finalize and verify check verification-sha256, artifacts, and ABI" $
        withSystemTempDirectory "golem-sl-fin" $ \dir -> do
          let verPath = dir </> "verification.lock.toml"
              finalPath = dir </> "suite.lock.toml"
              artPath = dir </> "golem-x86_64-linux.tar.gz"
          BS.writeFile verPath (TE.encodeUtf8 (renderSuiteLock verificationLock))
          BS.writeFile artPath "deterministic-golem-archive"

          (cFin, _, errFin) <-
            runGolem
              dir
              [ "suite-lock",
                "finalize",
                "--verification-lock",
                verPath,
                "--artifact",
                "golem:x86_64-linux=" <> artPath,
                "--out",
                finalPath
              ]
          assertEqual errFin ExitSuccess cFin

          (cOk, _, errOk) <-
            runGolem
              dir
              [ "suite-lock",
                "verify",
                "--lock",
                finalPath,
                "--verification-lock",
                verPath,
                "--artifact",
                "golem:x86_64-linux=" <> artPath,
                "--abi",
                "golem=abi-v1"
              ]
          assertEqual errOk ExitSuccess cOk

          -- Tampered artifact is rejected
          BS.writeFile artPath "tampered-golem-archive"
          (cBadArt, _, _) <-
            runGolem
              dir
              [ "suite-lock",
                "verify",
                "--lock",
                finalPath,
                "--artifact",
                "golem:x86_64-linux=" <> artPath
              ]
          assertEqual "tampered artifact" (ExitFailure 1) cBadArt

          -- Tampered verification lock is rejected
          BS.writeFile artPath "deterministic-golem-archive"
          BS.appendFile verPath "# tampered\n"
          (cBadVer, _, _) <-
            runGolem
              dir
              [ "suite-lock",
                "verify",
                "--lock",
                finalPath,
                "--verification-lock",
                verPath
              ]
          assertEqual "tampered verification lock" (ExitFailure 1) cBadVer

          -- Mismatched ABI is rejected
          (cBadAbi, _, _) <-
            runGolem
              dir
              [ "suite-lock",
                "verify",
                "--lock",
                finalPath,
                "--abi",
                "golem=abi-v2"
              ]
          assertEqual "mismatched ABI" (ExitFailure 1) cBadAbi
    ]
