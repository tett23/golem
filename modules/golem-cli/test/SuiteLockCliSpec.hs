-- | CLI tests for @golem suite-lock@ (root ADR 0665).
module SuiteLockCliSpec (suiteLockCliTests) where

import Control.Monad (forM_, unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.SuiteLock
  ( SuiteLock (..),
    Tool (..),
    TreeEntry (..),
    computeTreeSourceSha256,
    renderSuiteLock,
    requiredToolIds,
  )
import System.Directory (createDirectory, doesFileExist, findExecutable, getPermissions, setOwnerExecutable, setPermissions)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import System.Timeout (timeout)
import Test.Tasty
import Test.Tasty.HUnit

runGolem :: FilePath -> [String] -> IO (ExitCode, String, String)
runGolem cwd args =
  readCreateProcessWithExitCode (proc "golem" args) {cwd = Just cwd} ""

runGit :: FilePath -> [String] -> IO ()
runGit cwd args = do
  (code, out, err) <- readCreateProcessWithExitCode (proc "git" args) {cwd = Just cwd} ""
  assertEqual ("git " <> unwords args <> "\n" <> out <> err) ExitSuccess code

-- | A repository in @dir@ with one commit of the given files (mode 100644).
commitFiles :: FilePath -> [(FilePath, ByteString)] -> IO ()
commitFiles dir files = do
  runGit dir ["init", "-q"]
  runGit dir ["config", "user.email", "test@example.com"]
  runGit dir ["config", "user.name", "Test"]
  forM_ files $ \(path, bytes) -> BS.writeFile (dir </> path) bytes
  runGit dir ["add", "-A"]
  runGit dir ["commit", "-q", "--allow-empty", "-m", "init"]

-- | @n@ files of 50 bytes whose contents all differ.
smallFiles :: Int -> [(FilePath, ByteString)]
smallFiles n =
  [ ("f" <> show i, B8.pack (take 50 (show i <> replicate 50 'x')))
  | i <- [1 .. n]
  ]

{- | The root ADR 0665 digest of the files of 'commitFiles', from the bytes
written to the commit.
-}
expectedTreeHash :: [(FilePath, ByteString)] -> IO Text
expectedTreeHash files =
  either (assertFailure . T.unpack) pure $
    computeTreeSourceSha256 [TreeEntry "100644" (B8.pack path) bytes | (path, bytes) <- files]

{- | @golem suite-lock tree-hash@ of HEAD of @dir@, stopped after 30 seconds
(root ADR 0073); reaching the limit fails the test.
-}
treeHashWithin30s :: FilePath -> IO (ExitCode, String, String)
treeHashWithin30s dir = do
  res <- timeout (30 * 1000000) (runGolem dir ["suite-lock", "tree-hash", "--repo", dir, "--commit", "HEAD"])
  maybe (assertFailure "golem suite-lock tree-hash did not finish in 30 seconds") pure res

-- | The bytes of 'verificationLock' rewritten in a non-canonical way.
blankLinesBeforeSections :: ByteString
blankLinesBeforeSections =
  TE.encodeUtf8 (T.replace "\n[" "\n\n[" (renderSuiteLock verificationLock))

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
          assertEqual "mismatched ABI" (ExitFailure 1) cBadAbi,
      testCase "root ADR 0768 I1: tree-hash of an empty commit, of one file, and of two files with the same content" $ do
        let cases =
              [ ([], "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
                ([("a", "x")], "6a148624f32a48d25222df50253f1a06cd76a08f18dc683fb334043a40e1a3bf"),
                ([("a", "x"), ("b", "x")], "5a4781dd16ab0f6d55ae521900dba7201210cb06375bd8c8d52774c9dc75aa67")
              ]
        forM_ cases $ \(files, digest) ->
          withSystemTempDirectory "golem-sl-0768" $ \dir -> do
            commitFiles dir files
            (code, out, err) <- treeHashWithin30s dir
            assertEqual err ExitSuccess code
            out @?= digest <> "\n",
      testCase "root ADR 0768 I1, I2: tree-hash of trees whose object IDs and blobs exceed the pipes finishes in 30 seconds" $ do
        let big = B8.pack (take (1024 * 1024) (cycle "0123456789abcdef"))
            trees = [smallFiles 3000, smallFiles 3500, smallFiles 4000 <> [("big", big)]]
        forM_ trees $ \files ->
          withSystemTempDirectory "golem-sl-0768" $ \dir -> do
            commitFiles dir files
            expected <- expectedTreeHash files
            (code, out, err) <- treeHashWithin30s dir
            assertEqual err ExitSuccess code
            out @?= T.unpack expected <> "\n",
      -- The stand-in git is a shell script, which Windows does not run as
      -- the git that golem starts, so the case runs on the other systems.
      testCase "root ADR 0768 I3: when git cat-file stops while object IDs are written, tree-hash prints no hash and exits 1" $
        unless (os == "mingw32") $
          withSystemTempDirectory "golem-sl-0768" $ \dir -> do
            let repo = dir </> "repo"
                fakeBin = dir </> "bin"
            createDirectory repo
            createDirectory fakeBin
            commitFiles repo (smallFiles 3500)
            realGit <- findExecutable "git" >>= maybe (assertFailure "git is not on PATH") pure
            let fakeGit = fakeBin </> "git"
            writeFile fakeGit $
              unlines
                [ "#!/bin/sh",
                  "for a in \"$@\"; do",
                  "  if [ \"$a\" = cat-file ]; then head -c 1 >/dev/null; exit 0; fi",
                  "done",
                  "exec '" <> realGit <> "' \"$@\""
                ]
            getPermissions fakeGit >>= setPermissions fakeGit . setOwnerExecutable True
            envVars <- getEnvironment
            let path = maybe fakeBin ((fakeBin <> ":") <>) (lookup "PATH" envVars)
                env' = ("PATH", path) : [kv | kv@(k, _) <- envVars, k /= "PATH"]
            res <-
              timeout
                (30 * 1000000)
                (readCreateProcessWithExitCode (proc "golem" ["suite-lock", "tree-hash", "--repo", repo, "--commit", "HEAD"]) {cwd = Just repo, env = Just env'} "")
            case res of
              Nothing -> assertFailure "golem suite-lock tree-hash did not finish in 30 seconds"
              Just (code, out, err) -> do
                assertEqual err (ExitFailure 1) code
                out @?= "",
      testCase "root ADR 0769 A1: finalize and verify both exit 0 for a verification lock with blank lines before its sections" $
        withSystemTempDirectory "golem-sl-0769" $ \dir -> do
          let verPath = dir </> "verification.lock.toml"
              finalPath = dir </> "suite.lock.toml"
          BS.writeFile verPath blankLinesBeforeSections
          (cFin, _, errFin) <- runGolem dir ["suite-lock", "finalize", "--verification-lock", verPath, "--out", finalPath]
          assertEqual errFin ExitSuccess cFin
          (cVer, _, errVer) <- runGolem dir ["suite-lock", "verify", "--lock", finalPath, "--verification-lock", verPath]
          assertEqual errVer ExitSuccess cVer,
      testCase "root ADR 0769 I5: finalize of a lock that already has verification-sha256 exits 1 and writes no final lock" $
        withSystemTempDirectory "golem-sl-0769" $ \dir -> do
          let verPath = dir </> "verification.lock.toml"
              finalPath = dir </> "suite.lock.toml"
          BS.writeFile verPath (TE.encodeUtf8 (renderSuiteLock verificationLock {suiteVerificationSha256 = Just sampleHex64}))
          (code, _, err) <- runGolem dir ["suite-lock", "finalize", "--verification-lock", verPath, "--out", finalPath]
          code @?= ExitFailure 1
          assertBool err ("検査用ロックに既に verification-sha256 が含まれています" `T.isInfixOf` T.pack err)
          written <- doesFileExist finalPath
          assertBool "the final lock was written" (not written)
    ]
