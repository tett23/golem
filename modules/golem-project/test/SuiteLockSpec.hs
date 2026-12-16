-- | Suite lock (root ADR 0665): canonical ordering, source tree hashing,
-- missing tools, artifact hash verification, ABI check, and verification-sha256.
module SuiteLockSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Publication (sha256Hex)
import Golem.Project.SuiteLock
import Test.Tasty
import Test.Tasty.HUnit

sampleHex64 :: Text
sampleHex64 = T.replicate 64 "a"

sampleHex64B :: Text
sampleHex64B = T.replicate 64 "b"

sampleTool :: Bool -> Text -> Tool
sampleTool srcOnly tid =
  Tool
    { toolRepository = "https://github.com/tett23/" <> tid,
      toolVersion = "0.1.0",
      toolCommit = "0123456789abcdef0123456789abcdef01234567",
      toolSourceSha256 = sampleHex64,
      toolPurpose = "suite component " <> tid,
      toolDependencies = [],
      toolAbi = Just "abi-v1",
      toolSourceOnly = srcOnly,
      toolArtifacts =
        if srcOnly
          then Map.empty
          else
            Map.fromList
              [ ("x86_64-linux", Artifact (tid <> "-linux.tar.gz") sampleHex64),
                ("aarch64-macos", Artifact (tid <> "-macos.tar.gz") sampleHex64B)
              ]
    }

nineToolsLock :: SuiteLock
nineToolsLock =
  SuiteLock
    { suiteVersion = 1,
      suiteTools = Map.fromList [(tid, sampleTool (tid == "mimoid") tid) | tid <- requiredToolIds],
      suiteSourceDependencies =
        Map.fromList
          [ ( "megillah",
              SourceDependency
                { depRepository = "https://github.com/tett23/megillah",
                  depVersion = "0.1.0",
                  depCommit = "fedcba9876543210fedcba9876543210fedcba98",
                  depSourceSha256 = sampleHex64
                }
            )
          ],
      suiteVerificationSha256 = Nothing
    }

renderReversedToml :: Text
renderReversedToml =
  T.unlines $
    ["version = 1"]
      <> concatMap
        ( \tid ->
            let srcOnly = tid == "mimoid"
             in [ "[tools." <> tid <> "]",
                  "repository = \"https://github.com/tett23/" <> tid <> "\"",
                  "version = \"0.1.0\"",
                  "commit = \"0123456789abcdef0123456789abcdef01234567\"",
                  "source-sha256 = \"" <> sampleHex64 <> "\"",
                  "purpose = \"suite component " <> tid <> "\"",
                  "dependencies = []",
                  "abi = \"abi-v1\"",
                  "source-only = " <> if srcOnly then "true" else "false"
                ]
                  <> if srcOnly
                    then ["artifacts = {}"]
                    else
                      [ "[tools." <> tid <> ".artifacts.x86_64-linux]",
                        "name = \"" <> tid <> "-linux.tar.gz\"",
                        "sha256 = \"" <> sampleHex64 <> "\"",
                        "[tools." <> tid <> ".artifacts.aarch64-macos]",
                        "name = \"" <> tid <> "-macos.tar.gz\"",
                        "sha256 = \"" <> sampleHex64B <> "\""
                      ]
        )
        (reverse requiredToolIds)
      <> [ "[source-dependencies.megillah]",
           "repository = \"https://github.com/tett23/megillah\"",
           "version = \"0.1.0\"",
           "commit = \"fedcba9876543210fedcba9876543210fedcba98\"",
           "source-sha256 = \"" <> sampleHex64 <> "\""
         ]

tests :: TestTree
tests =
  testGroup
    "suite lock (root ADR 0665)"
    [ testGroup
        "root_adr0665_i1_sort"
        [ testCase "reversing the nine tools and targets yields the exact same canonical lock" $ do
            parsed <- either (assertFailure . show) pure (parseSuiteLock renderReversedToml)
            parsed @?= nineToolsLock
            let rendered = renderSuiteLock parsed
            rendered @?= renderSuiteLock nineToolsLock
            assertBool "single trailing newline" ("\n" `T.isSuffixOf` rendered && not ("\n\n" `T.isSuffixOf` rendered))
            parseSuiteLock rendered @?= Right nineToolsLock,
          testCase "canonical tree source SHA-256 matches the ADR test vector and is order-independent" $ do
            computeTreeSourceSha256 [TreeEntry "100644" "a" "x"]
              @?= Right "6a148624f32a48d25222df50253f1a06cd76a08f18dc683fb334043a40e1a3bf"
            let e1 = TreeEntry "100644" "b/file.txt" "hello"
                e2 = TreeEntry "120000" "a/link" "../target"
                e3 = TreeEntry "160000" "sub/mod" "0123456789abcdef0123456789abcdef01234567"
            computeTreeSourceSha256 [e1, e2, e3] @?= computeTreeSourceSha256 [e3, e1, e2]
        ],
      testGroup
        "root_adr0665_i2_hash"
        [ testCase "missing required tool reports the missing ID" $ do
            let withoutPanini = T.replace "panini-lint" "extra-tool" renderReversedToml
            case parseSuiteLock withoutPanini of
              Left errs -> assertBool (show errs) (any ("panini-lint" `T.isInfixOf`) errs)
              Right _ -> assertFailure "expected missing tool failure",
          testCase "modifying one byte of a pinned artifact is rejected" $ do
            let payload = "binary-payload-v1"
                tampered = "binary-payload-v2"
                final = finalizeSuiteLock nineToolsLock (Map.singleton ("golem", "x86_64-linux") (Artifact "golem-linux.tar.gz" (sha256Hex payload)))
            verifyToolArtifact final "golem" "x86_64-linux" payload @?= Right ()
            case verifyToolArtifact final "golem" "x86_64-linux" tampered of
              Left err -> assertBool (T.unpack err) ("一致しません" `T.isInfixOf` err)
              Right () -> assertFailure "expected hash mismatch",
          testCase "ABI mismatch and tampered verification lock are rejected" $ do
            case verifySuiteAbi (Map.singleton "golem" "abi-v2") nineToolsLock of
              Left errs -> assertBool (show errs) (any ("ABI" `T.isInfixOf`) errs)
              Right () -> assertFailure "expected ABI mismatch"
            let verBytes = TE.encodeUtf8 (renderSuiteLock nineToolsLock)
                final = finalizeSuiteLock nineToolsLock Map.empty
            verifyVerificationHash verBytes final @?= Right ()
            case verifyVerificationHash (verBytes <> " ") final of
              Left err -> assertBool (T.unpack err) ("一致しません" `T.isInfixOf` err)
              Right () -> assertFailure "expected verification hash mismatch",
          testCase "source-only with artifacts or non-source-only without artifacts is rejected" $ do
            let bad1 = T.replace "source-only = true\nartifacts = {}" "source-only = false\nartifacts = {}" renderReversedToml
            case parseSuiteLock bad1 of
              Left _ -> pure ()
              Right _ -> assertFailure "expected failure for empty artifacts when source-only = false"
        ]
    ]
