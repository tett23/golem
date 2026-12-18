module EmetCompileSpec (emetCompileTests) where

import Control.Exception (bracket)
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isInfixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Doc.IR qualified as D
import Golem.Emet.Embed (EmbedArg (..), EmbedValue (..), callEntry, closeEntry, loadEntry)
import Golem.Emet.Wasm (compileEmetToWasm)
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Plugin (callCommand, loadPlugin, pluginCommands)
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

golemAt :: FilePath -> [String] -> IO (ExitCode, String, String)
golemAt dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""

writeUtf8Lf :: FilePath -> T.Text -> IO ()
writeUtf8Lf path = BS.writeFile path . TE.encodeUtf8

emetCompileTests :: TestTree
emetCompileTests =
  testGroup
    "root ADR 0557: golem emet compile"
    [ testCase "root_adr0557_a1_help" $
        withSystemTempDirectory "golem-0557-help" $ \tmp -> do
          (code, out, err) <- golemAt tmp ["emet", "compile", "--help"]
          code @?= ExitSuccess
          err @?= ""
          forM_
            [ "使い方: golem emet compile FILE --output FILE.wasm",
              "インラインコマンドを一つ公開する Emet の入口",
              "--output FILE.wasm",
              "出力する Wasm プラグイン",
              "-h,--help",
              "このヘルプを表示する"
            ]
            (\needle -> assertBool ("missing in help: " <> needle <> "\n" <> out) (needle `isInfixOf` out))

          (cMissing1, _, _) <- golemAt tmp ["emet", "compile"]
          cMissing1 @?= ExitFailure 2

          (cMissing2, _, _) <- golemAt tmp ["emet", "compile", "a.emet"]
          cMissing2 @?= ExitFailure 2

          (cUnknown, _, _) <- golemAt tmp ["emet", "compile", "a.emet", "--output", "a.wasm", "--unknown"]
          cUnknown @?= ExitFailure 2,
      testCase "root_adr0557_i1_wasm_matches_evaluator" $ do
        let src =
              T.unlines
                [ "helper :: String -> String",
                  "helper s = \"前置き: \" ++ s",
                  "",
                  "pub prefix :: String -> Inlines",
                  "prefix message = inline::text (helper message)"
                ]
            files = Map.singleton "prefix.emet" src
        compiled <- compileEmetToWasm "prefix.emet" files
        case compiled of
          Left diags -> assertFailure ("compileEmetToWasm failed: " <> show diags)
          Right (cmdName, wasm) -> do
            cmdName @?= "prefix"
            pluginRes <- loadPlugin wasm
            plugin <- either (assertFailure . ("loadPlugin failed: " <>) . show) pure pluginRes
            loaded <- loadEntry "prefix.emet" files
            entry <- either (assertFailure . ("loadEntry failed: " <>) . show) pure loaded
            bracket (pure entry) closeEntry $ \e -> do
              let callSp = mkSpan (FileId 3) 12 34
              forM_ ["", "hello", "本文"] $ \arg -> do
                evalRes <- callEntry e "prefix" [ArgString arg]
                evalInls <- case evalRes of
                  Right (ValInlines ins) -> pure ins
                  other -> assertFailure ("unexpected eval result: " <> show other)
                case callCommand plugin cmdName [PluginPositional (VString arg)] [] callSp of
                  Left pErr -> assertFailure ("callCommand failed: " <> show pErr)
                  Right (wasmInls, diags) -> do
                    diags @?= []
                    length wasmInls @?= length evalInls
                    case (wasmInls, evalInls) of
                      ([D.Text sp got], [D.Text _ expected]) -> do
                        sp @?= callSp
                        got @?= expected
                      _ -> assertFailure ("unexpected inlines: " <> show (wasmInls, evalInls)),
      testCase "root_adr0557_i2_host_loads_compiled_wasm" $ do
        let src =
              T.unlines
                [ "pub prefix :: String -> Inlines",
                  "prefix message = inline::text (\"前置き: \" ++ message)"
                ]
            files = Map.singleton "prefix.emet" src
        r1 <- compileEmetToWasm "prefix.emet" files
        r2 <- compileEmetToWasm "prefix.emet" files
        case (r1, r2) of
          (Right (n1, w1), Right (n2, w2)) -> do
            n1 @?= "prefix"
            n2 @?= "prefix"
            w1 @?= w2
            pluginRes <- loadPlugin w1
            plugin <- either (assertFailure . ("loadPlugin failed: " <>) . show) pure pluginRes
            pluginCommands plugin @?= ["prefix"]
          other -> assertFailure ("unexpected compile results: " <> show other),
      testCase "root_adr0557_i3_failure_preserves_existing_output" $
        withSystemTempDirectory "golem-0557-i3" $ \tmp -> do
          let sentinel = BS.pack [0x73, 0x65, 0x6e, 0x74, 0x69, 0x6e, 0x65, 0x6c]
              outPath = tmp </> "out.wasm"
              badEmet = tmp </> "bad.emet"
          BS.writeFile outPath sentinel
          writeUtf8Lf
            badEmet
            ( T.unlines
                [ "pub bad :: String -> <GolemFile> Inlines",
                  "bad p = inline::text (perform GolemFile.read p)"
                ]
            )
          (code, _, err) <- golemAt tmp ["emet", "compile", "bad.emet", "--output", "out.wasm"]
          code @?= ExitFailure 1
          assertBool ("expected diagnostic on stderr, got: " <> err) (not (null err))
          afterBytes <- BS.readFile outPath
          afterBytes @?= sentinel,
      testCase "root_adr0557_a1_compile_and_build_manuscript" $
        withSystemTempDirectory "golem-0557-a1" $ \tmp -> do
          let emetPath = tmp </> "prefix.emet"
              manifest =
                manifestToml testManifest {tmTargets = ["text"]}
                  <> "\n[plugins.prefix]\npath = \"prefix.wasm\"\n"
          writeUtf8Lf
            emetPath
            ( T.unlines
                [ "pub prefix :: String -> Inlines",
                  "prefix message = inline::text (\"前置き: \" ++ message)"
                ]
            )
          (cCompile, _, errCompile) <- golemAt tmp ["emet", "compile", "prefix.emet", "--output", "prefix.wasm"]
          assertEqual errCompile ExitSuccess cCompile

          writeUtf8Lf (tmp </> "manifest.toml") manifest
          writeUtf8Lf (tmp </> "style.toml") ""
          writeUtf8Lf (tmp </> "a.gm") "[prefix \"本文\"]\n"

          (cBuild, _, errBuild) <- golemAt tmp ["build", "--target", "text"]
          assertEqual errBuild ExitSuccess cBuild

          built <- TIO.readFile (tmp </> "build/text/vertical/a.txt")
          assertBool ("expected '前置き: 本文' in:\n" <> T.unpack built) ("前置き: 本文" `T.isInfixOf` built)
    ]
