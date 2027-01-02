module EmetCompileSpec (emetCompileTests) where

import Control.Exception (bracket)
import Control.Monad (forM, forM_)
import Data.ByteString qualified as BS
import Data.List (isInfixOf, isPrefixOf, isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR qualified as D
import Golem.Emet.Embed (EmbedArg (..), EmbedValue (..), callEntryWithConfig, closeEntry, defaultEmbedCallConfig, loadEntry)
import Golem.Emet.Wasm (compileEmetToWasm)
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Plugin (callCommand, loadPlugin, pluginCommands)
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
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
                evalRes <- fmap fst <$> callEntryWithConfig e defaultEmbedCallConfig "prefix" [ArgString arg]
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

          built <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build/text/vertical/a.txt")
          assertBool ("expected '前置き: 本文' in:\n" <> T.unpack built) ("前置き: 本文" `T.isInfixOf` built),
      testCase "root_adr0733_i1_no_legacy_golem_emet_imports_outside_package" $ do
        let allowed =
              [ "Golem.Emet.Embed",
                "Golem.Emet.Embed.Prelude",
                "Golem.Emet.Gm",
                "Golem.Emet.Host",
                "Golem.Emet.IR",
                "Golem.Emet.Path",
                "Golem.Emet.Wasm"
              ]
            isLegacyImportLine line =
              case words line of
                ("import" : "qualified" : modName : _) -> isDisallowed modName
                ("import" : modName : _) -> isDisallowed modName
                _ -> False
            isDisallowed modName =
              ("Golem.Emet" == modName || "Golem.Emet." `isPrefixOf` modName)
                && modName `notElem` allowed
            walk dir = do
              entries <- listDirectory dir
              fmap concat . forM entries $ \e -> do
                let p = dir </> e
                isDir <- doesDirectoryExist p
                if isDir
                  then if e == "golem-emet" || e == "dist-newstyle" then pure [] else walk p
                  else pure [p | ".hs" `isSuffixOf` e]
        hasModules <- doesDirectoryExist "modules"
        let modulesDir = if hasModules then "modules" else ".."
        hsFiles <- walk modulesDir
        offenders <- fmap concat . forM hsFiles $ \fp -> do
          txt <- TE.decodeUtf8 <$> BS.readFile fp
          pure [(fp, l) | l <- lines (T.unpack txt), isLegacyImportLine l]
        offenders @?= [],
      testCase "root ADR 0614 I10: golem repl emet gives the settings of a book without a style.toml, wherever it runs" $
        withSystemTempDirectory "golem-0614-i10" $ \tmp -> do
          writeUtf8Lf (tmp </> "style.toml") "[page]\nwriting-mode = \"vertical\"\n"
          (code, out, err) <-
            readCreateProcessWithExitCode
              (proc "golem" ["repl", "emet"]) {cwd = Just tmp}
              "setting::writingMode ()\nsetting::verticalNumbers ()\n[setting::writingMode ()]\n"
          assertEqual err ExitSuccess code
          lines out @?= ["Horizontal", "SettingKanji", "[Horizontal]"],
      testCase "root_adr0733_i3_repl_and_lint_via_embed" $
        withSystemTempDirectory "golem-0733-i3" $ \tmp -> do
          (cRepl, outRepl, errRepl) <-
            readCreateProcessWithExitCode
              (proc "golem" ["repl", "emet"]) {cwd = Just tmp}
              "21 * 2\n"
          assertEqual errRepl ExitSuccess cRepl
          assertBool ("expected 42 in repl output, got:\n" <> outRepl) ("42" `isInfixOf` outRepl)

          let manifest = manifestToml testManifest {tmChapters = ["a.gm"]}
          writeUtf8Lf (tmp </> "manifest.toml") manifest
          writeUtf8Lf (tmp </> "style.toml") ""
          writeUtf8Lf (tmp </> "a.gm") "@import fn/helper.emet * as h\n\n[= h.twice(21)]\n"
          createDirectoryIfMissing True (tmp </> "fn")
          writeUtf8Lf (tmp </> "fn/helper.emet") "pub twice :: Nat -> Nat -> Nat\ntwice n unused = n * 2\n"
          (cLint, outLint, errLint) <- golemAt tmp ["lint"]
          assertBool ("expected emet lint diagnostic, got code=" <> show cLint <> " out=" <> outLint <> " err=" <> errLint) (cLint /= ExitSuccess && "emet/" `isInfixOf` errLint),
      testCase "root ADR 0162, ADR 0733 I3: golem lint gives each finding of each .emet once" $
        withSystemTempDirectory "golem-0162-lint" $ \tmp -> do
          let manifest = manifestToml testManifest {tmChapters = ["a.gm"]}
              unusedBinding = "\npub f :: Nat -> Nat\nf n = n\n  where {\n    left = 1\n  }\n"
              lint = readCreateProcessWithExitCode (proc "golem" ["lint"]) {cwd = Just tmp} ""
              count code err = length [() | l <- lines err, code `isInfixOf` l]
          writeUtf8Lf (tmp </> "manifest.toml") manifest
          writeUtf8Lf (tmp </> "a.gm") "@import a.emet * as a\n@import b.emet * as b\n@import lib.emet * as lib\n\n[= a.f(1) + b.g(1) + lib.f(1)]\n"
          writeUtf8Lf (tmp </> "lib.emet") ("pub one :: Nat\none = 1\n" <> unusedBinding)
          writeUtf8Lf (tmp </> "a.emet") "pub f :: Nat -> Nat\nf n = n\n"
          writeUtf8Lf (tmp </> "b.emet") "import \"lib.emet\"\n\npub g :: Nat -> Nat\ng n = n + one\n\nhidden :: Nat\nhidden = 1\n"
          (_, _, err) <- lint
          count "notice[E02109]" err @?= 1
          -- a finding of a file that is not the first of the project
          assertBool err (count "b.emet:6:" err == 1 && count "error[emet/E07103]" err == 1)
          writeUtf8Lf (tmp </> "manifest.toml") (manifest <> "\n[diagnostics]\nsilence-notices = [\"E02109\"]\n")
          (_, _, silenced) <- lint
          count "notice[E02109]" silenced @?= 0
    ]
