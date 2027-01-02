{-# LANGUAGE CPP #-}

{- | The exit codes and the Japanese usage messages of golem (golem-cli ADR
0004), and golem --version (docs/adr/0004).
-}
module Main (main) where

import AlephSpec (alephTests)
import BibtexImportSpec (bibtexImportTests)
import BookPdfSpec (bookPdfTests)
import CffRandomSpec (cffRandomTests)
import CommandsSpec (commandsTests)
#if defined(mingw32_HOST_OS)
import System.IO (IOMode (ReadMode), withFile)
#else
import Control.Exception (finally)
#endif
import ConflictSpec (conflictTests)
import Control.Monad (forM_)
import CoverDieSpec (coverDieTests)
import CoverSpec (coverTests)
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isHexDigit)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import DetailedTimingsSpec (detailedTimingsTests)
import DisplayMathSpec (displayMathTests)
import EditionsSpec (editionsTests)
import EmetCompileSpec (emetCompileTests)
import FinishingPlatesSpec (finishingPlatesTests)
import FmtRubySpec (fmtRubyTests)
import FmtTableSpec (fmtTableTests)
import FontBomSpec (fontBomTests)
import ForcePrintSpec (forcePrintTests)
import FrameSnapshotSpec (frameSnapshotTests, noOutputTests)
import GalleySpec (galleyTests)
import Golem.Driver.Version (golemVersion)
import Golem.Evaluate.Explain (catalog)
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.TestSupport.Watchdog (watchTests)
import HalftoneSpec (halftoneTests)
import KeptPdfSpec (keptPdfTests)
import KinsokuSetsSpec (kinsokuSetsTests)
import KinsokuSpec (kinsokuTests)
import LatexImportWasmSpec (latexImportWasmTests)
import LayoutMapSpec (layoutMapTests)
import ListTargetsSpec (listTargetsTests)
import LocaleSpec (localeTests)
import MarkdownImportSpec (markdownImportTests)
import MigrateSpec (migrateTests)
import ParallelismSpec (parallelismTests)
import PathAnchorSpec (pathAnchorTests)
import PdfReplaceSpec (pdfReplaceTests)
import RtsSpec (rtsTests)
import SheetFirstSpec (sheetFirstTests)
import SheetPdfSpec (sheetPdfTests)
import SpecimenSpec (specimenTests)
import SuiteLockCliSpec (suiteLockCliTests)
#if defined(mingw32_HOST_OS)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist)
#else
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getPermissions, setOwnerWritable, setPermissions)
#endif
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit
import Test.Tasty.Runners (NumThreads (..))
import Text.Printf (printf)
import TheoremImportSpec (theoremImportTests)
import TimingsSpec (timingsTests)
import UnconvertedSpec (unconvertedTests)
import ValidateSpec (validateTests)

main :: IO ()
-- The watchdog of docs/adr/0117 names the running tests if the suite stops,
-- as it once did on aarch64 after `golem build --nope` (run 46144917352).
-- The suite still stopped in CI with one test thread that did not return,
-- so the outermost 'localOption' overrides @-j@ and tasty runs one test at
-- a time, as golem-emet-test does (root ADR 0521, root ADR 0207). The
-- restriction works around a GHC bug (#28001), not a property of Golem: an
-- ADR lifts it once a GHC that fixes it is in use or the cause is known.
main = defaultMain (watchTests 300 (localOption (NumThreads 1) tests))

-- | Runs golem in an empty directory; the output is stdout followed by stderr.
golem :: [String] -> IO (ExitCode, String)
golem args = withSystemTempDirectory "golem-cli" $ \tmp -> do
  (code, out, err) <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
  pure (code, out <> err)

exitsWith :: ExitCode -> [String] -> TestTree
exitsWith expected args = testCase (unwords ("golem" : args)) $ do
  (code, out) <- golem args
  assertEqual out expected code

-- | English that must not reach the user.
english :: [String]
english =
  [ "Usage:",
    "Available options",
    "Available commands",
    "Invalid option",
    "Invalid argument",
    "Missing:",
    "Did you mean",
    "expects an argument",
    "option --",
    "Show this help text",
    "unknown ",
    "typesetting system",
    "Build the targets",
    "Create a project",
    "Build profile",
    "Diagnostic format"
  ]

-- | Runs golem in an empty directory and keeps stdout and stderr apart.
golemSplit :: [String] -> IO (ExitCode, String, String)
golemSplit args = withSystemTempDirectory "golem-cli" $ \tmp ->
  readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""

versionTests :: TestTree
versionTests =
  testGroup
    "golem --version (docs/adr/0004)"
    [ testCase "prints golem and the version on stdout and exits with 0" $ do
        (code, out, err) <- golemSplit ["--version"]
        code @?= ExitSuccess
        out @?= T.unpack ("golem " <> golemVersion <> "\n")
        err @?= "",
      testCase "the version is the content of VERSION" $ do
        v <- T.strip <$> TIO.readFile "../../VERSION"
        (_, out, _) <- golemSplit ["--version"]
        out @?= T.unpack ("golem " <> v <> "\n"),
      testCase "no English in golem --version" $ do
        (_, out, err) <- golemSplit ["--version"]
        case filter (`isInfixOf` (out <> err)) english of
          [] -> pure ()
          found -> assertFailure (show found <> "\n" <> out <> err),
      testCase "golem --help shows --version" $ do
        (_, out) <- golem ["--help"]
        assertBool out ("--version" `isInfixOf` out && "バージョンを表示する" `isInfixOf` out),
      exitsWith (ExitFailure 2) ["build", "--version"]
    ]

{- | --publication of golem build and golem preflight (root ADR 0664): the
help, and an option without its value or misspelt is refused.
-}
publicationHelpTests :: TestTree
publicationHelpTests =
  testGroup
    "root_adr0664_a1_help"
    ( concat
        [ [ testCase ("golem " <> command <> " --help shows --publication") $ do
              (code, out, _) <- golemSplit [command, "--help"]
              code @?= ExitSuccess
              assertBool out (("golem " <> command) `isInfixOf` out && "[--publication FILE]" `isInfixOf` out)
              assertBool out ("--publication FILE" `isInfixOf` out && "出版プロファイルを指定し、固定した入力を照合する" `isInfixOf` out),
            exitsWith (ExitFailure 2) [command, "--publication"],
            exitsWith (ExitFailure 2) [command, "--publicaton", "publication.toml"]
          ]
        | command <- ["build", "preflight"]
        ]
    )

{- | golem build and golem preflight share the fixed publication lock and apply
the resolved preflight rules (root ADR 0664).
-}
publicationPreflightTests :: TestTree
publicationPreflightTests =
  testGroup
    "root_adr0664_preflight"
    [ exitsWith (ExitFailure 2) ["preflight", "--publication", "publication.toml", "--rules", "preflight.toml"],
      testCase "golem build and golem preflight share publication.lock.json and apply resolved preflight rules" $
        withPreflightProject (preflightProject "Body text.\n") [] $ \tmp -> do
          createDirectoryIfMissing True (tmp </> "profiles")
          BS.writeFile (tmp </> "profiles" </> "printer.toml") "based-on = \"none\"\nname = \"PubPrinter\"\n"
          BS.writeFile (tmp </> "publication.toml") . TE.encodeUtf8 . T.unlines $
            [ "version = 1",
              "[selection]",
              "label = \"house\"",
              "[profiles.house]",
              "kind = \"label\"",
              "preflight = \"profiles/printer.toml\""
            ]
          (buildCode, _, buildErr) <- runIn tmp ["build", "--publication", "publication.toml", "--target", "pdf", "--profile", "prod"]
          assertEqual buildErr ExitSuccess buildCode
          lockBefore <- BS.readFile (tmp </> "publication.lock.json")
          (preCode, _, preErr) <- runIn tmp ["preflight", "--publication", "publication.toml"]
          assertEqual preErr ExitSuccess preCode
          assertBool preErr ("設定: PubPrinter、基にした設定: none" `isInfixOf` preErr)
          lockAfter <- BS.readFile (tmp </> "publication.lock.json")
          lockAfter @?= lockBefore
          BS.writeFile (tmp </> "profiles" </> "printer.toml") "based-on = \"none\"\nname = \"PubPrinter\" \n"
          (mismatchCode, _, mismatchErr) <- runIn tmp ["preflight", "--publication", "publication.toml"]
          assertEqual mismatchErr (ExitFailure 1) mismatchCode
          assertBool mismatchErr ("G03423" `isInfixOf` mismatchErr)
          lockKept <- BS.readFile (tmp </> "publication.lock.json")
          lockKept @?= lockBefore
    ]

messages :: [(String, [String])]
messages =
  [ ("help", ["--help"]),
    ("build-help", ["build", "--help"]),
    ("unknown-option", ["build", "--nope"]),
    ("unknown-command", ["nope"]),
    ("misspelt-command", ["buld"]),
    ("bad-profile", ["build", "--profile", "nope"]),
    ("missing-value", ["build", "--profile"]),
    ("explain-help", ["explain", "--help"]),
    ("explain-unknown-code", ["explain", "G99999"]),
    ("explain-bad-code", ["explain", "nope"])
  ]

tests :: TestTree
tests =
  testGroup
    "golem-cli (ADR 0004)"
    [ testGroup
        "exit codes"
        [ exitsWith (ExitFailure 2) ["build", "--nope"],
          exitsWith (ExitFailure 2) ["nope"],
          exitsWith (ExitFailure 2) ["new", "--language", "fr", "book"],
          exitsWith (ExitFailure 2) ["build", "--profile", "nope"],
          exitsWith (ExitFailure 2) ["build", "--target", "nope"],
          exitsWith (ExitFailure 2) ["inspect", "a.gm", "--as", "nope"],
          exitsWith ExitSuccess [],
          exitsWith ExitSuccess ["--help"],
          testCase "a bad option to golem new creates nothing" $
            withSystemTempDirectory "golem-cli" $ \tmp -> do
              (code, _) <- readCreateProcessWithExitCode (proc "golem" ["new", "--language", "fr", "book"]) {cwd = Just tmp} "" >>= \(c, o, e) -> pure (c, o <> e)
              code @?= ExitFailure 2
              doesDirectoryExist (tmp </> "book") >>= assertBool "no directory" . not
        ],
      testGroup
        "messages"
        ( [ goldenVsString (name <> "." <> stream) ("test/golden/" <> name <> "." <> stream <> ".txt") (BL.fromStrict . TE.encodeUtf8 . T.pack . pick <$> golemSplit args)
          | (name, args) <- messages,
            (stream, pick) <- [("stdout", \(_, out, _) -> out), ("stderr", \(_, _, err) -> err)]
          ]
            <> [ testCase "golem --help: 0, the usage on stdout, nothing on stderr (golem-cli ADR 0001)" $ do
                   (code, out, err) <- golemSplit ["--help"]
                   code @?= ExitSuccess
                   assertBool "usage on stdout" ("使い方: golem COMMAND" `isPrefixOf` out)
                   err @?= "",
                 testCase "golem with no argument: 0, the usage of --help on stdout, nothing on stderr (root ADR 0737)" $ do
                   (_, help, _) <- golemSplit ["--help"]
                   (code, out, err) <- golemSplit []
                   code @?= ExitSuccess
                   out @?= help
                   err @?= ""
               ]
            <> [ testCase ("no English in " <> name) $ do
                   (_, out) <- golem args
                   case filter (`isInfixOf` out) english of
                     [] -> pure ()
                     found -> assertFailure (show found <> "\n" <> out)
               | (name, args) <- messages
               ]
        ),
      versionTests,
      adr0737Tests,
      publicationHelpTests,
      publicationPreflightTests,
      testCase "golem fmt leaves @verse alone (golem-fmt ADR 0002)" $
        withSystemTempDirectory "golem-cli" $ \tmp -> do
          BS.writeFile (tmp </> "a.gm") "@verse\n  Full fathom five\n"
          (code, _, _) <- readCreateProcessWithExitCode (proc "golem" ["fmt", "--check", "a.gm"]) {cwd = Just tmp} ""
          code @?= ExitSuccess
          (code', _, _) <- readCreateProcessWithExitCode (proc "golem" ["fmt", "a.gm"]) {cwd = Just tmp} ""
          code' @?= ExitSuccess
          BS.readFile (tmp </> "a.gm") >>= (@?= "@verse\n  Full fathom five\n"),
      testCase "Golem ADR 0329 O3 and O4: fmt cleans only selected regular Finder files" $
        withSystemTempDirectory "golem-cli" $ \tmp -> do
          createDirectoryIfMissing True (tmp </> "chapters")
          createDirectoryIfMissing True (tmp </> "other")
          BS.writeFile (tmp </> "chapters/a.gm") (TE.encodeUtf8 "本文。\n")
          forM_ [tmp, tmp </> "chapters", tmp </> "other"] $ \dir -> BS.writeFile (dir </> ".DS_Store") "finder"
          let fmt args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
          (checked, _, _) <- fmt ["fmt", "--check", "chapters/a.gm"]
          checked @?= ExitSuccess
          forM_ [tmp, tmp </> "chapters", tmp </> "other"] $ \dir -> doesFileExist (dir </> ".DS_Store") >>= (@?= True)
          (formatted, _, _) <- fmt ["fmt", "chapters/a.gm"]
          formatted @?= ExitSuccess
          forM_ [tmp, tmp </> "chapters"] $ \dir -> doesFileExist (dir </> ".DS_Store") >>= (@?= False)
          doesFileExist (tmp </> "other/.DS_Store") >>= (@?= True),
      fmtCrTests,
      fmtTableTests,
      fmtRubyTests,
      migrateTests,
      coverDieTests,
      coverTests,
      finishingPlatesTests,
      fontBomTests,
      forcePrintTests,
      conflictTests,
      keptPdfTests,
      unconvertedTests,
      editionsTests,
      pdfReplaceTests,
      missingFontTests,
      marksTests,
      shortFootnoteTests,
      preflightTests,
      namedPdfTests,
      explainTests,
      tomlMessageTests,
      noticeTests,
      commandsTests,
      validateTests,
      bibtexImportTests,
      pathAnchorTests,
      halftoneTests,
      kinsokuTests,
      alephTests,
      displayMathTests,
      emetCompileTests,
      markdownImportTests,
      theoremImportTests,
      latexImportWasmTests,
      kinsokuSetsTests,
      frameSnapshotTests,
      noOutputTests,
      galleyTests,
      layoutMapTests,
      listTargetsTests,
      cffRandomTests,
      localeTests,
      rtsTests,
      sheetPdfTests,
      bookPdfTests,
      sheetFirstTests,
      specimenTests,
      suiteLockCliTests,
      timingsTests,
      detailedTimingsTests,
      parallelismTests,
      testCase "root ADR 0565 A1: golem check lists the two missing positions in declaration order" $ do
        let files =
              [ ("manifest.toml", crManifest ["a.gm"]),
                ("a.gm", "@import arity.emet * as arity\n\n[arity.combine]\n"),
                ("arity.emet", "import golem_host\n@inline\npub combine :: Nat -> Nat -> Inlines\ncombine a b = inline::text (String.fromNat (a + b))\n")
              ]
        ([(status, _, err)], _) <- golemSteps files [["check"]]
        assertEqual err (ExitFailure 1) status
        let missing = filter ("error[G02120]" `isInfixOf`) (lines err)
        length missing @?= 2
        zipWith isSuffixOf ["1 番目の位置引数がありません", "2 番目の位置引数がありません"] missing @?= [True, True],
      testCase "root ADR 0567 I1, I2: golem check reports both the dedicated diagnostic and each new unknown key" $ do
        let source = "@manifest title=x\n\n[kenten wrong=1 **[{wrong: 2, extra: 3}]: x]\n"
            files = [(p, if p == "a.gm" then source else c) | (p, c) <- noticeFiles]
            fromDiagnostic = J.withObject "diagnostic" $ \d -> do
              code <- d J..: "code"
              location <- d J..: "span"
              (start, end) <- J.withObject "span" (\sp -> (,) <$> sp J..: "start" <*> sp J..: "end") location
              pure (code :: String, start :: Int, end :: Int)
        ([(status, _, err)], _) <- golemSteps files [["check", "--format", "json"]]
        assertEqual err (ExitFailure 1) status
        let parsed = J.eitherDecodeStrict' (TE.encodeUtf8 (T.pack err)) >>= parseEither (mapM fromDiagnostic)
        sort <$> parsed @?= Right [("G02164", 10, 17), ("G02339", 27, 32), ("G02339", 35, 59), ("G02339", 35, 59)],
      testCase "golem lint reports G05001 after the spaces at the end of a line (golem-lint ADR 0002)" $ do
        (_, err) <- golemIn [(p, if p == "a.gm" then "word  \nword\n" else c) | (p, c) <- projectFiles] ["lint"]
        assertBool err ("error[G05001]" `isInfixOf` err),
      -- golem-parser ADR 0010
      testCase "a backslash after the last | of a table row is G01024, not G01010" $
        mapM_
          ( \src -> do
              (code, err) <- golemIn [(p, if p == "a.gm" then src else c) | (p, c) <- syntaxErrorFiles] ["check"]
              assertEqual err (ExitFailure 1) code
              assertBool err ("error[G01024]" `isInfixOf` err && not ("error[G01010]" `isInfixOf` err))
          )
          ["| a | b |\\\n|---|---|\n| c | d |\n", "| a | b |\n|---|---|\n| c | d |\\\n| e | f |\n"]
    ]

-- | A manifest whose chapters are the given files.
crManifest :: [FilePath] -> String
crManifest chs = T.unpack (manifestToml testManifest {tmChapters = map T.pack chs})

{- | Runs the commands of golem one after another in a directory holding
the project; the exit code, stdout and stderr of each, and the files
afterwards.
-}
golemSteps :: [(FilePath, String)] -> [[String]] -> IO ([(ExitCode, String, String)], [(FilePath, String)])
golemSteps = golemStepsWith []

-- | The same with sample plugins of extensions/, each at a path of the directory.
golemStepsWith :: [(FilePath, FilePath)] -> [(FilePath, String)] -> [[String]] -> IO ([(ExitCode, String, String)], [(FilePath, String)])
golemStepsWith plugins files steps = withSystemTempDirectory "golem-cli" $ \tmp -> do
  mapM_ (\(p, wasm) -> BS.readFile ("../../extensions" </> wasm) >>= BS.writeFile (tmp </> p)) plugins
  mapM_ (\(p, c) -> BL.writeFile (tmp </> p) (BL.fromStrict (TE.encodeUtf8 (T.pack c)))) files
  rs <- mapM (\args -> readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} "") steps
  result <- mapM (\(p, _) -> (p,) . T.unpack . TE.decodeUtf8 <$> BS.readFile (tmp </> p)) files
  pure (rs, result)

-- | golem fmt without arguments and the CR of the sources (golem-fmt ADR 0004).
fmtCrTests :: TestTree
fmtCrTests =
  testGroup
    "golem fmt without arguments fixes CR (golem-fmt ADR 0004)"
    [ testCase "a lone CR in a chapter is fixed, and golem check reports no G01003" $ do
        ([(code, _, err), (_, _, err')], files') <- golemSteps [("manifest.toml", crManifest ["a.gm"]), ("a.gm", "本文。\r次。\n")] [["fmt"], ["check"]]
        assertEqual err ExitSuccess code
        lookup "a.gm" files' @?= Just "本文。\n次。\n"
        assertBool err' (not ("G01003" `isInfixOf` err')),
      testCase "two chapters with CRLF, neither importing the other, are both fixed" $ do
        ([(code, _, err)], files') <- golemSteps [("manifest.toml", crManifest ["a.gm", "b.gm"]), ("a.gm", "一。\r\n二。\r\n"), ("b.gm", "三。\r\n")] [["fmt"]]
        assertEqual err ExitSuccess code
        lookup "a.gm" files' @?= Just "一。\n二。\n"
        lookup "b.gm" files' @?= Just "三。\n",
      testCase "a file read only by @import is fixed too" $ do
        ([(code, _, err)], files') <- golemSteps [("manifest.toml", crManifest ["a.gm"]), ("a.gm", "@import c.gm * as c\n\n本文。\n"), ("c.gm", "一。\r\n")] [["fmt"]]
        assertEqual err ExitSuccess code
        lookup "c.gm" files' @?= Just "一。\n"
        lookup "a.gm" files' @?= Just "@import c.gm * as c\n\n本文。\n",
      testCase "a CR in manifest.toml is G01003, and nothing is rewritten" $ do
        let files = [("manifest.toml", T.unpack (T.replace "\n" "\r\n" (T.pack (crManifest ["a.gm"])))), ("a.gm", "本文。\r\n")]
        ([(code, _, err)], files') <- golemSteps files [["fmt"]]
        assertEqual err (ExitFailure 1) code
        assertBool err ("error[G01003]" `isInfixOf` err)
        files' @?= files,
      testCase "a CR and another syntax error in a chapter: nothing is rewritten" $ do
        let files = [("manifest.toml", crManifest ["a.gm"]), ("a.gm", "[strong: 閉じない\r\n")]
        ([(code, _, err)], files') <- golemSteps files [["fmt"]]
        assertEqual err (ExitFailure 1) code
        files' @?= files,
      -- the same chapter as golem-lsp's test of formatting with a plugin that overrides ruby
      testCase "root ADR 0511: the old notation of a ruby a plugin overrides is kept" $ do
        let manifest = crManifest ["b.gm"] <> "\n[plugins.rubyish]\npath = \"rubyish.wasm\"\noverrides = [\"ruby\"]\n"
        ([(code, _, err)], files') <- golemStepsWith [("rubyish.wasm", "lookup.wasm")] [("manifest.toml", manifest), ("b.gm", "@label second\n# 次の章\n\n\n\n[ruby: 東/京|とう/きょう]\n")] [["fmt"]]
        assertEqual err ExitSuccess code
        lookup "b.gm" files' @?= Just "@label second\n# 次の章\n\n[ruby: 東/京 | とう/きょう]\n",
      -- docs/adr/0162
      testCase "golem fmt formats a .emet given, and those the project uses without arguments" $ do
        let messy = "@inline\npub f :: Nat -> Inlines\nf x = inline::text \"x\"   \n\n\n\nhelper :: Nat\nhelper = 1\n"
            tidy = "@inline\npub f :: Nat -> Inlines\nf x = inline::text \"x\"\n\nhelper :: Nat\nhelper = 1\n"
        ([(code, _, err)], files') <- golemSteps [("f.emet", messy)] [["fmt", "f.emet"]]
        assertEqual err ExitSuccess code
        lookup "f.emet" files' @?= Just tidy
        ([(code', _, err'), (lcode, _, lerr)], files'') <- golemSteps [("manifest.toml", crManifest ["a.gm"]), ("a.gm", "@import f.emet * as f\n\n[f.f 1]\n"), ("f.emet", messy)] [["fmt"], ["lint"]]
        assertEqual err' ExitSuccess code'
        lookup "f.emet" files'' @?= Just tidy
        -- the lint of .emet: helper is not used
        assertEqual lerr ExitSuccess lcode
        assertBool lerr ("warning[emet/E07103]" `isInfixOf` lerr),
      testCase "golem fmt --check shows a chapter with a CR and rewrites nothing" $ do
        let files = [("manifest.toml", crManifest ["a.gm"]), ("a.gm", "本文。\r\n")]
        ([(code, out, err)], files') <- golemSteps files [["fmt", "--check"]]
        assertEqual err (ExitFailure 1) code
        lines out @?= ["a.gm"]
        files' @?= files
    ]

-- | Runs golem in a project whose body font is missing (golem-project ADR 0004).
inMissingProject :: [String] -> IO (ExitCode, String)
inMissingProject args = withSystemTempDirectory "golem-cli" $ \tmp -> do
  createDirectoryIfMissing True (tmp </> "chapters")
  -- HTML embeds the fonts, so that it looks for their files (docs/adr/0423)
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["chapters/01.gm"]} <> "fonts = \"embed\"\n"))
  BS.writeFile (tmp </> "style.toml") (TE.encodeUtf8 "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = \"fonts/missing.otf\"\n")
  BS.writeFile (tmp </> "chapters/01.gm") (TE.encodeUtf8 "# はじめに\n\n本文。\n")
  (code, _, err) <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
  pure (code, err)

missingFontTests :: TestTree
missingFontTests =
  testGroup
    "files of style.toml per target (golem-project ADR 0004)"
    [ testCase "golem check fails with G08002 and G03010" $ do
        (code, err) <- inMissingProject ["check"]
        assertEqual err (ExitFailure 1) code
        assertBool err ("G08002" `isInfixOf` err && "G03010" `isInfixOf` err),
      testCase "golem build --target html succeeds with G03010" $ do
        (code, err) <- inMissingProject ["build", "--target", "html"]
        assertEqual err ExitSuccess code
        assertBool err ("G03010" `isInfixOf` err)
    ]

-- | A project without bleed: a manifest with the HTML and PDF targets and one chapter.
projectFiles :: [(FilePath, String)]
projectFiles =
  [ ( "manifest.toml",
      T.unpack (manifestToml testManifest {tmTargets = ["html", "pdf"]})
    ),
    ("a.gm", "本文。\n")
  ]

-- | Runs golem in a directory holding the project; the output is stderr.
golemIn :: [(FilePath, String)] -> [String] -> IO (ExitCode, String)
golemIn files args = withSystemTempDirectory "golem-cli" $ \tmp -> do
  mapM_ (\(p, c) -> BL.writeFile (tmp </> p) (BL.fromStrict (TE.encodeUtf8 (T.pack c)))) files
  (code, _, err) <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
  pure (code, err)

shortFootnoteTests :: TestTree
shortFootnoteTests =
  testGroup
    "Golem ADR 0353 I1, I2: short columns with PDF footnotes"
    [ testCase "Golem ADR 0353 I1, I2, Golem ADR 0352 I4: capacities 1 and 2 report G07125, and capacity 3 writes the PDF" $
        forM_ ([1, 2, 3] :: [Int]) $ \capacity -> withSystemTempDirectory "golem-short-note" $ \tmp -> do
          createDirectoryIfMissing True (tmp </> "fonts")
          BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" >>= BS.writeFile (tmp </> "fonts/latin.otf")
          BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf"]}))
          BS.writeFile (tmp </> "style.toml") (TE.encodeUtf8 (T.pack ("[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = " <> show capacity <> "\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\n")))
          BS.writeFile (tmp </> "a.gm") "A[note: B]\n"
          -- Golem ADR 0353 I1: a build that never terminates is caught by
          -- 'watchTests' 300 in 'main', which names this test and stops the suite.
          (code, _, err) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf"]) {cwd = Just tmp} ""
          if capacity == 3
            then do
              assertEqual err ExitSuccess code
              doesFileExist (tmp </> "build/pdf/urn-uuid-11111111-2222-4333-8444-555555555555.pdf") >>= assertBool "expected PDF"
            else do
              assertEqual err (ExitFailure 1) code
              assertBool err ("a.gm:1:2: error[G07125]" `isInfixOf` err)
              doesDirectoryExist (tmp </> "build/pdf") >>= assertBool "no PDF" . not
    ]

marksTests :: TestTree
marksTests =
  testGroup
    "--marks (golem-pdf ADR 0004)"
    [ testCase "golem build --marks nope is a usage error" $ do
        (code, out) <- golem ["build", "--marks", "nope"]
        assertEqual out (ExitFailure 2) code
        assertBool out ("未知のトンボの形です: nope" `isInfixOf` out),
      testCase "golem check --marks nope is a usage error" $ do
        (code, out) <- golem ["check", "--marks", "nope"]
        assertEqual out (ExitFailure 2) code
        assertBool out ("未知のトンボの形です: nope" `isInfixOf` out),
      exitsWith (ExitFailure 2) ["build", "--marks"],
      testCase "Japanese marks without bleed: G07002 for PDF, nothing for HTML" $ do
        (code, err) <- golemIn projectFiles ["build", "--target", "pdf", "--marks", "japanese"]
        assertEqual err (ExitFailure 1) code
        assertBool err ("G07002" `isInfixOf` err)
        (code', err') <- golemIn projectFiles ["build", "--target", "html", "--marks", "japanese"]
        assertEqual err' ExitSuccess code',
      -- golem check checks the four targets, whatever the targets of the
      -- manifest (golem-pdf ADR 0010); without style.toml it also fails
      -- with G08007, so the test looks at G07002, not at the exit code
      testCase "golem check --marks japanese is G07002 without [targets.pdf] in the manifest (golem-pdf ADR 0010)" $ do
        (_, err) <- golemIn htmlOnlyFiles ["check", "--marks", "japanese"]
        assertBool err ("G07002" `isInfixOf` err),
      testCase "golem check --marks western is not G07002 without [targets.pdf] (golem-pdf ADR 0010)" $ do
        (_, err) <- golemIn htmlOnlyFiles ["check", "--marks", "western"]
        assertBool err (not ("G07002" `isInfixOf` err))
    ]
  where
    htmlOnlyFiles = [(p, if p == "manifest.toml" then T.unpack (T.replace "\n\n[targets.pdf]\n" "\n" (T.pack c)) else c) | (p, c) <- projectFiles]

-- | golem explain and the hint after the diagnostics (ADR 0005).
explainTests :: TestTree
explainTests =
  testGroup
    "golem explain (ADR 0005)"
    [ testCase "golem explain G01017 prints the section and exits with 0" $ do
        (code, out, _) <- golemSplit ["explain", "G01017"]
        code @?= ExitSuccess
        assertBool out ("## G01017\n" `isPrefixOf` out),
      testCase "the code is case-insensitive" $ do
        (_, upper, _) <- golemSplit ["explain", "G01017"]
        (code, lower, _) <- golemSplit ["explain", "g01017"]
        code @?= ExitSuccess
        lower @?= upper,
      testCase "a retired code is shown and exits with 0" $ do
        (code, out, _) <- golemSplit ["explain", "G02044"]
        code @?= ExitSuccess
        assertBool out ("## G02044\n" `isPrefixOf` out && "- 状態: 廃止" `isInfixOf` out),
      testCase "golem explain lists every code, the retired ones marked" $ do
        (code, out, _) <- golemSplit ["explain"]
        code @?= ExitSuccess
        length (lines out) @?= Map.size catalog
        assertBool out (any (\l -> "G02044  " `isPrefixOf` l && "（廃止）" `isSuffixOf` l) (lines out))
        map (take 6) (lines out) @?= map T.unpack (Map.keys catalog),
      testCase "golem explain G02058 prints the section of G02058 (docs/adr 0061)" $ do
        (code, out, _) <- golemSplit ["explain", "G02058"]
        code @?= ExitSuccess
        assertBool out ("## G02058\n" `isPrefixOf` out),
      testCase "a code of four digits is a usage error (docs/adr 0061)" $ do
        (code, out, err) <- golemSplit ["explain", "G0258"]
        code @?= ExitFailure 2
        out @?= ""
        assertBool err ("診断のコードは G か E の後に 5 桁の数字を続けたものです: G0258" `isPrefixOf` err),
      testCase "a code of E and four digits names G and E (docs/adr/0176)" $ do
        (code, out, err) <- golemSplit ["explain", "E0101"]
        code @?= ExitFailure 2
        out @?= ""
        err @?= "診断のコードは G か E の後に 5 桁の数字を続けたものです: E0101\n",
      testCase "golem explain e01100 prints the section of E01100 (docs/adr/0176)" $ do
        (code, out, err) <- golemSplit ["explain", "e01100"]
        code @?= ExitSuccess
        err @?= ""
        assertBool out ("## E01100\n" `isPrefixOf` out),
      testCase "a code of a plugin is one line that it has no section here, and exits with 0 (docs/adr/0108)" $ do
        (code, out, err) <- golemSplit ["explain", "lookup/no-key"]
        code @?= ExitSuccess
        out @?= "lookup/no-key: プラグインの診断のコードです。説明は golem にはないので、プラグインの文書を参照してください\n"
        err @?= "",
      testCase "a code of a plugin among codes of Golem keeps its place (docs/adr/0108)" $ do
        (_, a, _) <- golemSplit ["explain", "G01017"]
        (code, out, _) <- golemSplit ["explain", "lk/x", "G01017"]
        code @?= ExitSuccess
        out @?= "lk/x: プラグインの診断のコードです。説明は golem にはないので、プラグインの文書を参照してください\n\n" <> a,
      testCase "the codes of plugins of the form of docs/adr/0139 are one line each, and exit with 0 (docs/adr/0151)" $
        forM_ ["x/a", "x/a-", "x/no-key-2"] $ \c -> do
          (code, out, err) <- golemSplit ["explain", c]
          assertEqual c ExitSuccess code
          out @?= c <> ": プラグインの診断のコードです。説明は golem にはないので、プラグインの文書を参照してください\n"
          err @?= "",
      testCase "a code of a plugin not of the form of docs/adr/0139 is a usage error (docs/adr/0151)" $
        forM_ ["x/404", "x/-", "x/0", "x/2x", "x/-a", "lookup/No-key", "G01017/"] $ \c -> do
          (code, out, err) <- golemSplit ["explain", c]
          assertEqual c (ExitFailure 2) code
          out @?= ""
          err @?= badPluginCode afterSlash c <> "\n",
      testCase "golem explain x/404 G01017: the section of G01017, then the line on x/404 (docs/adr/0151)" $ do
        (_, a, _) <- golemSplit ["explain", "G01017"]
        (code, out, err) <- golemSplit ["explain", "x/404", "G01017"]
        code @?= ExitFailure 2
        out @?= a
        err @?= badPluginCode afterSlash "x/404" <> "\n",
      pluginCodeOrderTests,
      emetExplainTests,
      exitsWith (ExitFailure 2) ["explain", "G99999"],
      exitsWith (ExitFailure 2) ["explain", "nope"],
      severalCodesTests,
      testCase "golem check with a syntax error ends with the hint" $ do
        (code, err) <- golemIn syntaxErrorFiles ["check"]
        assertEqual err (ExitFailure 1) code
        last (lines err) @?= "コードの説明は golem explain <コード> で表示できます（例: golem explain G01017）"
        assertEqual err 1 (length (filter ("golem explain" `isInfixOf`) (lines err))),
      -- root ADR 0478; the shorthand left the core by root ADR 0603.
      testCase "root ADR 0478 I3: golem check accepts explicit rational numbers" $ do
        (code, err) <- golemIn [(p, if p == "a.gm" then "数は [number-text 0.10] と [number-text 0.1]、縦中横は [number-text 1.5 style=tcy] です。\n" else c) | (p, c) <- noticeFiles] ["check"]
        assertEqual err ExitSuccess code
        assertBool err (not ("error[" `isInfixOf` err)),
      testCase "root ADR 0603 I1: golem check reads ##1.5.0## as text, without G02078" $ do
        (code, err) <- golemIn [(p, if p == "a.gm" then "数は ##1.5.0## です。\n" else c) | (p, c) <- noticeFiles] ["check"]
        assertEqual err ExitSuccess code
        assertBool err (not ("G02078" `isInfixOf` err)),
      testCase "golem check --format json writes only JSON" $ do
        (code, err) <- golemIn syntaxErrorFiles ["check", "--format", "json"]
        assertEqual err (ExitFailure 1) code
        assertBool err (isJust (J.decode (BL.fromStrict (TE.encodeUtf8 (T.pack err))) :: Maybe J.Value))
    ]

{- | The line on a code of a plugin not of the form of docs/adr/0139
(docs/adr/0151): the second half names the place to fix (docs/adr/0164).
-}
badPluginCode :: String -> String -> String
badPluginCode why c = "プラグインの診断のコードの形が不正です: " <> c <> "。" <> why

-- | The second halves of the lines on malformed codes of plugins (docs/adr/0164).
twoSlashes, beforeSlash, afterSlash :: String
twoSlashes = "/ は一つだけです"
beforeSlash = "/ の前はプラグインの宣言の名前で、空でなく、空白を含みません"
afterSlash = "/ の後は英小文字で始まり、英小文字、数字、- だけからなります"

{- | The dedup of golem explain does not depend on the order of the arguments,
and a malformed code of a plugin is told where it is wrong (docs/adr/0164).
-}
pluginCodeOrderTests :: TestTree
pluginCodeOrderTests =
  testGroup
    "codes of plugins: dedup and messages (docs/adr/0164)"
    [ testCase "golem explain X/A x/a and x/a X/A: the line on x/a, and X/A is an error" $ do
        (_, a, _) <- golemSplit ["explain", "x/a"]
        forM_ [["X/A", "x/a"], ["x/a", "X/A"]] $ \args -> do
          (code, out, err) <- golemSplit ("explain" : args)
          assertEqual (unwords args) (ExitFailure 2) code
          out @?= a
          err @?= badPluginCode afterSlash "X/A" <> "\n",
      testCase "golem explain lk/x LK/x: two lines, for two declarations" $ do
        (code, out, err) <- golemSplit ["explain", "lk/x", "LK/x"]
        code @?= ExitSuccess
        out @?= pluginLine "lk/x" <> "\n\n" <> pluginLine "LK/x" <> "\n"
        err @?= "",
      testCase "golem explain x/a x/a: one line" $ do
        (code, out, err) <- golemSplit ["explain", "x/a", "x/a"]
        code @?= ExitSuccess
        out @?= pluginLine "x/a" <> "\n"
        err @?= "",
      testCase "golem explain nope NOPE: one line on nope" $ do
        (code, out, err) <- golemSplit ["explain", "nope", "NOPE"]
        code @?= ExitFailure 2
        out @?= ""
        err @?= "診断のコードは G か E の後に 5 桁の数字を続けたものです: nope\n",
      testCase "two or more slashes: / is only one" $
        forM_ ["a/b/c", "x/a/", "/a/b"] $ \c -> do
          (code, out, err) <- golemSplit ["explain", c]
          assertEqual c (ExitFailure 2) code
          out @?= ""
          err @?= badPluginCode twoSlashes c <> "\n",
      testCase "the name before the slash is empty or has a space" $
        forM_ ["x /a", "/a", "x y/A", "/A"] $ \c -> do
          (code, out, err) <- golemSplit ["explain", c]
          assertEqual c (ExitFailure 2) code
          out @?= ""
          err @?= badPluginCode beforeSlash c <> "\n"
    ]
  where
    pluginLine c = c <> ": プラグインの診断のコードです。説明は golem にはないので、プラグインの文書を参照してください"

-- | golem explain emet/E0xxxx (root ADR 0752).
emetExplainTests :: TestTree
emetExplainTests =
  testGroup
    "emet/ diagnostic codes (root ADR 0752)"
    [ testCase "root ADR 0752 I1, I4, A1: emet/E01001 and emet/e01001 match and dedup to one section" $ do
        (codeU, outU, errU) <- golemSplit ["explain", "emet/E01001"]
        codeU @?= ExitSuccess
        errU @?= ""
        assertBool outU ("## emet/E01001\n\n" `isPrefixOf` outU)
        assertBool outU ("E01001:" `isInfixOf` outU)
        (codeL, outL, errL) <- golemSplit ["explain", "emet/e01001"]
        codeL @?= ExitSuccess
        errL @?= ""
        outL @?= outU
        (codeM, outM, errM) <- golemSplit ["explain", "EMET/e01001"]
        codeM @?= ExitSuccess
        errM @?= ""
        outM @?= outU
        forM_ [["emet/E01001", "emet/e01001"], ["emet/e01001", "emet/E01001"], ["emet/E01001", "EMET/e01001"]] $ \args -> do
          (codeD, outD, errD) <- golemSplit ("explain" : args)
          assertEqual (unwords args) ExitSuccess codeD
          errD @?= ""
          outD @?= outU,
      testCase "root ADR 0752 I2, A1: unknown and malformed emet/ codes exit with 2" $ do
        (codeU, outU, errU) <- golemSplit ["explain", "emet/E99999"]
        codeU @?= ExitFailure 2
        outU @?= ""
        errU @?= "未知の Emet 診断のコードです: emet/E99999\n"
        forM_ ["emet/", "EMET/", "emet/bad"] $ \c -> do
          (codeB, outB, errB) <- golemSplit ["explain", c]
          assertEqual c (ExitFailure 2) codeB
          outB @?= ""
          errB @?= "Emet の診断のコードの形が不正です: " <> c <> "\n",
      testCase "root ADR 0752 I3, A1: emet/a/b and lookup/No-key keep existing pluginCode errors" $ do
        (codeS, outS, errS) <- golemSplit ["explain", "emet/a/b"]
        codeS @?= ExitFailure 2
        outS @?= ""
        errS @?= badPluginCode twoSlashes "emet/a/b" <> "\n"
        (codeP, outP, errP) <- golemSplit ["explain", "lookup/No-key"]
        codeP @?= ExitFailure 2
        outP @?= ""
        errP @?= badPluginCode afterSlash "lookup/No-key" <> "\n",
      testCase "root ADR 0752 I1: combined emet/E01001 G01017 and partial failure emet/E99999 G01017" $ do
        (_, emetOut, _) <- golemSplit ["explain", "emet/E01001"]
        (_, gOut, _) <- golemSplit ["explain", "G01017"]
        (codeOk, outOk, errOk) <- golemSplit ["explain", "emet/E01001", "G01017"]
        codeOk @?= ExitSuccess
        errOk @?= ""
        outOk @?= emetOut <> "\n" <> gOut
        (codePart, outPart, errPart) <- golemSplit ["explain", "emet/E99999", "G01017"]
        codePart @?= ExitFailure 2
        outPart @?= gOut
        errPart @?= "未知の Emet 診断のコードです: emet/E99999\n"
    ]

-- | golem explain with several codes (golem-cli ADR 0009).
severalCodesTests :: TestTree
severalCodesTests =
  testGroup
    "golem explain with several codes (ADR 0009)"
    [ testCase "golem explain G01017 G01002: the sections in order, a blank line between" $ do
        (_, a, _) <- golemSplit ["explain", "G01017"]
        (_, b, _) <- golemSplit ["explain", "G01002"]
        (code, out, err) <- golemSplit ["explain", "G01017", "G01002"]
        assertEqual err ExitSuccess code
        out @?= a <> "\n" <> b
        err @?= "",
      testCase "golem explain G01002 G01017: the order of the command line" $ do
        (_, a, _) <- golemSplit ["explain", "G01017"]
        (_, b, _) <- golemSplit ["explain", "G01002"]
        (code, out, err) <- golemSplit ["explain", "G01002", "G01017"]
        assertEqual err ExitSuccess code
        out @?= b <> "\n" <> a,
      testCase "a code given twice, in any case, is shown once" $ do
        (_, expected, _) <- golemSplit ["explain", "G01017", "G01002"]
        (code, out, err) <- golemSplit ["explain", "G01017", "g01017", "G01002", "G01017"]
        assertEqual err ExitSuccess code
        out @?= expected,
      testCase "an unknown code among them: 2, the others on stdout, one line on stderr" $ do
        (_, expected, _) <- golemSplit ["explain", "G01017", "G01002"]
        (code, out, err) <- golemSplit ["explain", "G01017", "G99999", "G01002"]
        code @?= ExitFailure 2
        out @?= expected
        err @?= "未知の診断のコードです: G99999。プラグインが出す診断は、プラグインの文書を参照してください\n",
      testCase "every bad code is reported once, in order" $ do
        (_, expected, _) <- golemSplit ["explain", "G01017"]
        (code, out, err) <- golemSplit ["explain", "G01017", "G0101", "nope", "G0101"]
        code @?= ExitFailure 2
        out @?= expected
        lines err @?= ["診断のコードは G か E の後に 5 桁の数字を続けたものです: G0101", "診断のコードは G か E の後に 5 桁の数字を続けたものです: nope"],
      testCase "a code of four digits alone: 2, nothing on stdout, one line and no usage on stderr" $ do
        (code, out, err) <- golemSplit ["explain", "G0258"]
        code @?= ExitFailure 2
        out @?= ""
        err @?= "診断のコードは G か E の後に 5 桁の数字を続けたものです: G0258\n",
      testCase "golem explain G01017 --format json is a usage error" $ do
        (code, out, _) <- golemSplit ["explain", "G01017", "--format", "json"]
        code @?= ExitFailure 2
        out @?= ""
    ]

-- | The TOML messages are Japanese in the output of golem check (golem-project ADR 0007).
tomlMessageTests :: TestTree
tomlMessageTests =
  testGroup
    "TOML messages in Japanese (golem-project ADR 0007)"
    [ testCase "G03135 and G03136 show no message of toml-parser (root ADR 0547)" $ do
        (code, err) <- golemIn [("manifest.toml", T.unpack (T.replace "title = \"T\"\n" "" (T.pack manifestText))), ("a.gm", "本文。\n")] ["check"]
        assertEqual err (ExitFailure 1) code
        assertBool err ("G03135" `isInfixOf` err && "必須のキーがありません: metadata.title" `isInfixOf` err)
        (code', err') <- golemIn [("manifest.toml", manifestText), ("style.toml", "[page]\nsize = \"A5\"\nbindng = \"left\"\n"), ("a.gm", "本文。\n")] ["check"]
        assertEqual err' (ExitFailure 1) code'
        assertBool err' ("G03136" `isInfixOf` err' && "知らないキーです: page.bindng" `isInfixOf` err')
        mapM_
          (\w -> assertBool (w <> " in " <> err <> err') (not (w `isInfixOf` (err <> err'))))
          ["unexpected key", "missing key", "expected ", "lexical error", "parse error"],
      -- golem-project ADR 0008: the errors of style.toml are at their value
      testCase "a padding without a unit is at the value of padding" $ do
        (code, err) <- golemIn [("manifest.toml", manifestText), ("style.toml", "[page]\nsize = \"A5\"\n\n[paragraph-styles.code]\npadding = \"1\"\n"), ("a.gm", "本文。\n")] ["check"]
        assertEqual err (ExitFailure 1) code
        assertBool err (not ("style.toml:1:1" `isInfixOf` err))
        assertBool err ("style.toml:5:11: error[G03006]" `isPrefixOf` err),
      testCase "a paragraph style larger than the grid is at the value of size" $ do
        let style = "[page]\nsize = \"A5\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 40\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"14mm\", gutter = \"14mm\" }\n\n[paragraph-styles.body]\nsize = \"30Q\"\n"
        (code, err) <- golemIn [("manifest.toml", manifestText), ("style.toml", style), ("a.gm", "本文。\n")] ["check"]
        assertEqual err (ExitFailure 1) code
        assertBool err ("style.toml:11:8: error[G03011]" `isInfixOf` err)
    ]
  where
    manifestText = T.unpack (manifestToml testManifest)

-- | A project whose only chapter has an unclosed bracket (G01017).
syntaxErrorFiles :: [(FilePath, String)]
syntaxErrorFiles =
  [ ( "manifest.toml",
      T.unpack (manifestToml testManifest)
    ),
    ("a.gm", "[strong: 閉じない\n")
  ]

{- | A project with a notice only (G02063). The body font is a file that is
not a font: golem check looks for it and does not read it.
-}
noticeFiles :: [(FilePath, String)]
noticeFiles =
  [ ( "manifest.toml",
      T.unpack (manifestToml testManifest {tmTargets = ["html", "text"]})
    ),
    ("style.toml", "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = \"a.otf\"\n"),
    ("a.otf", "not a font"),
    ("a.gm", "[tcy: 10]\n")
  ]

-- | The notices with an error (G02022) and a warning (G02005 in prod).
mixedFiles :: [(FilePath, String)]
mixedFiles = [(p, if p == "a.gm" then "[tcy: 10]\n\n[unknown: x] %%= 校正 %%\n" else c) | (p, c) <- noticeFiles]

-- | Runs golem in the project and returns the exit code, stderr and the files under build/.
golemOutputs :: [(FilePath, String)] -> [String] -> IO (ExitCode, String, [(FilePath, BL.ByteString)])
golemOutputs files args = withSystemTempDirectory "golem-cli" $ \tmp -> do
  mapM_ (\(p, c) -> BL.writeFile (tmp </> p) (BL.fromStrict (TE.encodeUtf8 (T.pack c)))) files
  (code, _, err) <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
  outs <- mapM (\p -> (p,) <$> BL.readFile (tmp </> "build" </> p)) ["html/a.html", "text/vertical/a.txt", "text/horizontal/a.txt"]
  pure (code, err, outs)

-- | The notices (golem-syntax ADR 0002).
noticeTests :: TestTree
noticeTests =
  testGroup
    "notices (golem-syntax ADR 0002)"
    [ testCase "notices alone exit with 0, in dev and in prod" $
        mapM_
          ( \args -> do
              (code, err) <- golemIn noticeFiles args
              assertEqual (unwords args <> "\n" <> err) ExitSuccess code
              assertBool err ("notice[G02063]" `isInfixOf` err)
          )
          [build, ["check"], ["lint"], build <> ["--profile", "prod"], ["check", "--profile", "prod"], ["lint", "--profile", "prod"]],
      testCase "--no-notices drops the notices and keeps errors and warnings" $
        mapM_
          ( \cmd -> do
              (_, err) <- golemIn mixedFiles (cmd <> ["--profile", "prod", "--no-notices"])
              assertBool err (not ("notice[" `isInfixOf` err))
              assertBool err ("error[G02022]" `isInfixOf` err && "warning[G02005]" `isInfixOf` err)
              (_, json) <- golemIn mixedFiles (cmd <> ["--profile", "prod", "--no-notices", "--format", "json"])
              assertBool json (not ("\"notice\"" `isInfixOf` json))
              assertBool json ("\"G02022\"" `isInfixOf` json && "\"G02005\"" `isInfixOf` json)
              (_, loud) <- golemIn mixedFiles (cmd <> ["--profile", "prod", "--format", "json"])
              assertBool loud ("\"severity\":\"notice\"" `isInfixOf` loud)
          )
          [build, ["check"], ["lint"]],
      testCase "the hint follows notices alone, and not --no-notices" $ do
        (_, err) <- golemIn noticeFiles ["check"]
        last (lines err) @?= "コードの説明は golem explain <コード> で表示できます（例: golem explain G02063）"
        (code, quiet) <- golemIn noticeFiles ["check", "--no-notices"]
        code @?= ExitSuccess
        quiet @?= "",
      testCase "golem build --no-notices writes the same bytes" $ do
        (_, _, loud) <- golemOutputs noticeFiles build
        (_, err, quiet) <- golemOutputs noticeFiles (build <> ["--no-notices"])
        err @?= ""
        quiet @?= loud,
      exitsWith (ExitFailure 2) ["fmt", "--no-notices"],
      exitsWith (ExitFailure 2) ["explain", "--no-notices"],
      -- docs/adr 0104
      testCase "build --verbose, check -v and lint --verbose are accepted" $
        mapM_
          ( \args -> do
              (code, err) <- golemIn noticeFiles args
              assertEqual (unwords args <> "\n" <> err) ExitSuccess code
              assertBool err ("notice[G02063]" `isInfixOf` err)
          )
          [build <> ["--verbose"], ["check", "-v"], ["lint", "--verbose"]],
      -- docs/adr/0161, docs/adr/0162: an info of a .emet a .gm uses
      testCase "golem check gives E05108 with --verbose only" $ do
        let files =
              [ (p, if p == "manifest.toml" then c <> "\n[functions.requires]\nfile = [\"w.tsv\"]\n" else c) | (p, c) <- noticeFiles, p /= "a.gm"
              ]
                <> [ ("a.gm", "@import f.emet * as f\n\n[f.x]\n"),
                     ("f.emet", "import golem_host\n@inline\npub x :: <GolemFile> Inlines\nx = inline::text \"x\"\n"),
                     ("w.tsv", "w\n")
                   ]
        (code, quiet) <- golemIn files ["check"]
        assertEqual quiet ExitSuccess code
        assertBool quiet (not ("E05108" `isInfixOf` quiet))
        (code', loud) <- golemIn files ["check", "--verbose"]
        assertEqual loud ExitSuccess code'
        assertBool loud ("info[E05108]" `isInfixOf` loud),
      testCase "--verbose and --no-notices together drop the notices" $ do
        (code, err) <- golemIn noticeFiles ["check", "-v", "--no-notices"]
        code @?= ExitSuccess
        err @?= "",
      testCase "golem build --verbose writes the same bytes and the same diagnostics" $ do
        (_, err, loud) <- golemOutputs noticeFiles build
        (_, err', verbose) <- golemOutputs noticeFiles (build <> ["--verbose"])
        err' @?= err
        verbose @?= loud,
      exitsWith (ExitFailure 2) ["fmt", "--verbose"],
      exitsWith (ExitFailure 2) ["explain", "-v"],
      exitsWith (ExitFailure 2) ["inspect", "a.gm", "--verbose"],
      exitsWith (ExitFailure 2) ["preflight", "-v"],
      testCase "golem -v is a misuse and prints no version" $ do
        (code, out, err) <- golemSplit ["-v"]
        code @?= ExitFailure 2
        assertBool out (not ("golem " `isPrefixOf` out))
        assertBool err (not ("golem 0" `isInfixOf` err))
    ]
  where
    -- the PDF needs a real font, so golem build writes the other targets
    build = ["build", "--target", "html", "--target", "text"]

-- ------------------------------------------------------------------ golem preflight (golem-cli ADR 0006)

withProtectedPdf :: FilePath -> FilePath -> IO a -> IO a
#if defined(mingw32_HOST_OS)
withProtectedPdf pdfPath _parentDir action = withFile pdfPath ReadMode (\_ -> action)
#else
withProtectedPdf _pdfPath parentDir action = do
  perms <- getPermissions parentDir
  setPermissions parentDir (setOwnerWritable False perms)
  action `finally` setPermissions parentDir perms
#endif

-- | A Latin book with a real font, 3mm of bleed and a synthetic output intent.
preflightProject :: String -> [(FilePath, String)]
preflightProject body =
  [ ("manifest.toml", T.unpack (manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf"]})),
    ("style.toml", "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\nbleed = \"3mm\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"25mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\n\n[color]\nintent = \"intent.icc\"\n"),
    ("intent.icc", "fake profile"),
    ("a.gm", body)
  ]

-- | Runs golem in the project with the font copied in; stdout and stderr apart.
golemPreflight :: [(FilePath, String)] -> [String] -> IO (ExitCode, String, String, FilePath -> IO BL.ByteString)
golemPreflight files = golemPreflightWith files []

golemPreflightWith :: [(FilePath, String)] -> [(FilePath, BL.ByteString)] -> [String] -> IO (ExitCode, String, String, FilePath -> IO BL.ByteString)
golemPreflightWith files bins args =
  withPreflightProject files bins $ \tmp -> do
    (code, out, err) <- runIn tmp args
    -- the PDF of golem build in the same project, read before the directory goes
    _ <- runIn tmp ["build", "--target", "pdf", "--profile", "prod"]
    let pdfPath = tmp </> "build/pdf/urn-uuid-11111111-2222-4333-8444-555555555555.pdf"
    exists <- doesFileExist pdfPath
    pdf <- if exists then BL.readFile pdfPath else pure ""
    pure (code, out, err, const (pure pdf))

runIn :: FilePath -> [String] -> IO (ExitCode, String, String)
runIn tmp args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""

withPreflightProject :: [(FilePath, String)] -> [(FilePath, BL.ByteString)] -> (FilePath -> IO a) -> IO a
withPreflightProject files bins action = do
  font <- BL.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  withSystemTempDirectory "golem-cli" $ \tmp -> do
    createDirectoryIfMissing True (tmp </> "fonts")
    BL.writeFile (tmp </> "fonts/latin.otf") font
    mapM_ (\(p, c) -> BL.writeFile (tmp </> p) (BL.fromStrict (TE.encodeUtf8 (T.pack c)))) files
    mapM_ (\(p, b) -> BL.writeFile (tmp </> p) b) bins
    action tmp

namedPdfTests :: TestTree
namedPdfTests =
  testGroup
    "root ADR 0689 named PDF selection"
    [ testCase "root_adr0689_i2_named: help lists the selectors for both commands" $
        forM_ [("build", "--target TARGET"), ("preflight", "--target pdf:<名前>")] $ \(command, usage) -> do
          (code, out, err) <- golemSplit [command, "--help"]
          assertEqual err ExitSuccess code
          assertBool out (usage `isInfixOf` out && "pdf:<名前>" `isInfixOf` out),
      testCase "root_adr0689_i2_named: invalid names are usage errors" $
        forM_ ["build", "preflight"] $ \command ->
          forM_ ["pdf:", "pdf:Reader", "pdf:a/b", "pdf:com1", "pdf:nul", "pdf:日本語"] $ \target -> do
            (code, _, err) <- golemSplit [command, "--target", target]
            assertEqual err (ExitFailure 2) code
            assertBool err ("名前付き PDF" `isInfixOf` err && target `isInfixOf` err),
      testCase "root_adr0689_i2_named: preflight accepts a single named PDF" $ do
        (legacy, _, legacyError) <- golemSplit ["preflight", "--target", "pdf"]
        assertEqual legacyError (ExitFailure 2) legacy
        (repeatTarget, _, repeatError) <- golemSplit ["preflight", "--target", "pdf:exchange", "--target", "pdf:exchange"]
        assertEqual repeatError (ExitFailure 2) repeatTarget
        (code, _, err) <- golemSplit ["preflight", "--target", "pdf:exchange"]
        assertEqual err (ExitFailure 1) code,
      testCase "root_adr0689_i2_named: an undefined name stops all writes" $
        withPreflightProject files [] $ \tmp -> do
          (code, _, err) <- runIn tmp ["build", "--target", "pdf:exchange", "--target", "pdf:missing"]
          assertEqual err (ExitFailure 1) code
          assertBool err ("pdf:missing" `isInfixOf` err)
          doesFileExist (tmp </> built "exchange") >>= (@?= False),
      testCase "root_adr0689_i2_named: duplicate and reordered selections keep one PDF per name" $
        withPreflightProject files [] $ \tmp -> do
          let buildNamed names = runIn tmp (["build", "--profile", "prod"] <> concatMap (\name -> ["--target", "pdf:" <> name]) names)
              readBuilt = mapM (BS.readFile . (tmp </>) . built) ["exchange", "reader"]
          (code, _, err) <- buildNamed ["exchange", "reader", "exchange"]
          assertEqual err ExitSuccess code
          initial <- readBuilt
          map (BS.take 8) initial @?= ["%PDF-2.0", "%PDF-1.7"]
          (reordered, _, reorderedErr) <- buildNamed ["reader", "exchange"]
          assertEqual reorderedErr ExitSuccess reordered
          readBuilt >>= (@?= initial),
      testCase "root_adr0715_i2_kept_on_failure: replacing a locked or unwritable named PDF keeps the prior output and reports G08143" $
        withPreflightProject files [] $ \tmp -> do
          let buildNamed names = runIn tmp (["build", "--profile", "prod"] <> concatMap (\name -> ["--target", "pdf:" <> name]) names)
              pdfPath = tmp </> built "exchange"
          (code0, _, err0) <- buildNamed ["exchange"]
          assertEqual err0 ExitSuccess code0
          initial <- BS.readFile pdfPath
          BS.writeFile (tmp </> "a.gm") "Updated body text.\n"
          (code1, _, err1) <- withProtectedPdf pdfPath (tmp </> "build/pdf-outputs") (buildNamed ["exchange"])
          assertEqual err1 (ExitFailure 1) code1
          assertBool err1 ("G08143" `isInfixOf` err1)
          BS.readFile pdfPath >>= (@?= initial),
      testCase "root_adr0689_i3_profiles: preflight checks each named PDF that build would write" $
        forM_ [("exchange", "2.0"), ("reader", "1.7")] $ \(name, version) ->
          withPreflightProject files [] $ \tmp -> do
            let target = ["--target", "pdf:" <> name]
            (code, _, err) <- runIn tmp (["preflight"] <> target)
            assertEqual err ExitSuccess code
            assertBool err (("pdf:" <> name) `isInfixOf` err)
            assertBool err (("出力形式: PDF " <> version <> "。") `isInfixOf` err)
            assertBool err (not ("PDF/X-4" `isInfixOf` err))
            doesFileExist (tmp </> built name) >>= (@?= False)
            (builtCode, _, builtErr) <- runIn tmp (["build", "--profile", "prod"] <> target)
            assertEqual builtErr ExitSuccess builtCode
            pdf <- BS.readFile (tmp </> built name)
            assertBool err (sha256Hex pdf `isInfixOf` err)
    ]
  where
    files =
      ("preflight.toml", "based-on = \"screen\"\n")
        : [ (path, content <> if path == "manifest.toml" then outputs else "")
          | (path, content) <- preflightProject "Body text.\n"
          ]
    outputs = "\n[pdf-outputs.exchange]\nfrom = \"pdf\"\npdf-version = \"2.0\"\nintent = \"none\"\n[pdf-outputs.reader]\nfrom = \"pdf-screen\"\n"
    built name = "build/pdf-outputs" </> name </> "urn-uuid-11111111-2222-4333-8444-555555555555.pdf"

-- | Runs golem once in the project with the font copied in: the exit code, stderr, and whether the PDF exists after it.
golemBuildOnce :: [(FilePath, String)] -> [String] -> IO (ExitCode, String, Bool)
golemBuildOnce files args = do
  font <- BL.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  withSystemTempDirectory "golem-cli" $ \tmp -> do
    createDirectoryIfMissing True (tmp </> "fonts")
    BL.writeFile (tmp </> "fonts/latin.otf") font
    mapM_ (\(p, c) -> BL.writeFile (tmp </> p) (BL.fromStrict (TE.encodeUtf8 (T.pack c)))) files
    (code, _, err) <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
    written <- doesFileExist (tmp </> "build/pdf/urn-uuid-11111111-2222-4333-8444-555555555555.pdf")
    pure (code, err, written)

preflightTests :: TestTree
preflightTests =
  testGroup
    "golem preflight (golem-cli ADR 0006)"
    [ testCase "no error: 0, and the summary names the PDF built with --profile prod" $ do
        (code, _, err, built) <- golemPreflight (withPdfXOff "" "Body text.\n") ["preflight"]
        assertEqual err ExitSuccess code
        let summary = last (lines err)
        assertBool summary ("プリフライト（" `isPrefixOf` summary)
        let digest = takeWhile isHexDigit (T.unpack (T.drop (T.length "SHA-256: ") (snd (T.breakOn "SHA-256: " (T.pack summary)))))
        length digest @?= 64
        pdf <- built ""
        digest @?= sha256Hex (BL.toStrict pdf),
      testCase "warnings only: 0" $ do
        (code, _, err, _) <- golemPreflight (withPdfXOff "[bleed-size]\nseverity = \"warning\"\nmin = \"5mm\"\n" "Body text.\n") ["preflight"]
        assertEqual err ExitSuccess code
        assertBool err ("warning[G09010]" `isInfixOf` err),
      testCase "ADR 0325: preflight reports one error for a missing glyph" $ do
        (code, _, err, _) <- golemPreflight (withPdfXOff "" "Body \xE000 text.\n") ["preflight"]
        assertEqual err (ExitFailure 1) code
        assertBool err ("error[G09002]" `isInfixOf` err)
        assertBool err (not ("G08100" `isInfixOf` err))
        assertBool err ("エラー 1、警告 0" `isInfixOf` err),
      testCase "golem-pdf ADR 0016 A3: PDF/X-4 diagnostics through golem preflight" $ do
        let body = "Body text.\n"
            args = ["preflight", "--format", "json"]
            fromDiagnostic = J.withObject "diagnostic" $ \d -> do
              code <- d J..: "code"
              severity <- d J..: "severity"
              facts <- d J..:? "facts" J..!= J.object []
              J.withObject
                "facts"
                ( \f -> do
                    clause <- f J..:? "iso-clause"
                    rule <- f J..:? "rule"
                    verification <- f J..:? "verification"
                    object <- f J..:? "pdf-object"
                    pages <- f J..:? "pdf-pages"
                    pure (code :: T.Text, severity :: T.Text, clause :: Maybe T.Text, rule :: Maybe T.Text, verification :: Maybe T.Text, object :: Maybe Int, pages :: Maybe [Int])
                )
                facts
        (failure, _, violations, _) <- golemPreflight (preflightProject "Body \xE000 text.\n") args
        assertEqual violations (ExitFailure 1) failure
        let parsed = J.eitherDecodeStrict' (TE.encodeUtf8 (T.pack violations)) >>= parseEither (mapM fromDiagnostic)
        case parsed of
          Left problem -> assertFailure (problem <> "\n" <> violations)
          Right findings -> do
            let matching = [(clause, rule, page) | ("G09014", "error", Just clause, Just rule, Just "violation", Just object, page) <- findings, object > 0]
            -- the fake profile of the project is a violation of the fixture (golem-pdf ADR 0018)
            assertBool violations (("6.4.2.1", "output-profile-icc", Nothing) `elem` matching)
            assertBool violations (("6.5.2", "glyph-notdef", Just [1]) `elem` matching)
        let warnings = ("preflight.toml", "[pdf-x]\nseverity = \"warning\"\n") : preflightProject body
        (success, _, warning, _) <- golemPreflight warnings ["preflight"]
        assertEqual warning ExitSuccess success
        assertBool warning ("warning[G09014]" `isInfixOf` warning)
        (off, _, disabled, _) <- golemPreflight (withPdfXOff "" body) args
        assertEqual disabled ExitSuccess off
        assertBool disabled (not ("G09014" `isInfixOf` disabled)),
      testCase "golem build: G08100 is a warning in dev and an error without the PDF in prod (docs/adr 0081)" $ do
        (code, _, err, prodPdf) <- golemPreflight (withoutIntent "Body \xE000 text.\n") ["build", "--target", "pdf", "--format", "json"]
        assertEqual err ExitSuccess code
        case J.eitherDecode (BL.fromStrict (TE.encodeUtf8 (T.pack err))) :: Either String J.Value of
          Left e -> assertFailure (e <> "\n" <> err)
          Right _ -> pure ()
        assertBool err ("\"code\":\"G08100\",\"severity\":\"warning\"" `isInfixOf` err)
        assertBool err (all (`isInfixOf` err) ["\"facts\":{", "\"code-point\":\"U+E000\"", "\"font\":", "\"pdf-pages\":[1]", "\"count\":1"])
        -- golemPreflight builds with --profile prod afterwards: no PDF
        pdf <- prodPdf ""
        pdf @?= ""
        (code', _, err', _) <- golemPreflight (withoutIntent "Body \xE000 text.\n") ["build", "--target", "pdf", "--profile", "prod", "--format", "json"]
        assertEqual err' (ExitFailure 1) code'
        assertBool err' ("\"code\":\"G08100\",\"severity\":\"error\"" `isInfixOf` err'),
      testCase "golem-pdf ADR 0019 I3: in PDF/X-4 output G08100 is an error in dev too, and no PDF is written" $ do
        (code, err, written) <- golemBuildOnce (preflightProject "Body \xE000 text.\n") ["build", "--target", "pdf", "--format", "json"]
        assertEqual err (ExitFailure 1) code
        assertBool "no PDF" (not written)
        assertBool err ("\"code\":\"G08100\",\"severity\":\"error\"" `isInfixOf` err)
        assertBool err (not ("\"severity\":\"warning\"" `isInfixOf` err)),
      exitsWith (ExitFailure 2) ["preflight", "--profile", "dev"],
      exitsWith (ExitFailure 2) ["preflight", "--rules"],
      testCase "--format json: valid, no summary, G09006 with ppi" $ do
        img <- BL.readFile "../golem-pdf/test/fixtures/tiny.jpg"
        let files = preflightProject "# Chapter\n\n@figure tiny.jpg alt=\"t\"\n\nBody text.\n"
        (_, _, err, _) <- golemPreflightWith files [("tiny.jpg", img)] ["preflight", "--format", "json"]
        case J.eitherDecode (BL.fromStrict (TE.encodeUtf8 (T.pack err))) :: Either String J.Value of
          Left e -> assertFailure (e <> "\n" <> err)
          Right _ -> pure ()
        assertBool err (not ("プリフライト（" `isInfixOf` err))
        assertBool err ("\"code\":\"G09006\"" `isInfixOf` err && "\"facts\":{" `isInfixOf` err && "\"ppi\":" `isInfixOf` err),
      testCase "Golem ADR 0321 D1 and D2: explicit missing and invalid UTF-8 rules have distinct codes" $
        withSystemTempDirectory "golem-rules" $ \other -> do
          BS.writeFile (other </> "printer.toml") "based-on = \"none\"\nname = \"Printer\"\n"
          (code, _, err, _) <- golemPreflight (preflightProject "Body text.\n") ["preflight", "--rules", other </> "printer.toml"]
          assertEqual err ExitSuccess code
          assertBool err ("設定: Printer、基にした設定: none" `isInfixOf` err)
          (code', _, err', _) <- golemPreflight (preflightProject "Body text.\n") ["preflight", "--rules", other </> "missing.toml"]
          assertEqual err' (ExitFailure 1) code'
          assertBool err' ("error[G09100]" `isInfixOf` err')
          BS.writeFile (other </> "bad.toml") (BS.pack [0xff])
          (code'', _, err'', _) <- golemPreflight (preflightProject "Body text.\n") ["preflight", "--rules", other </> "bad.toml"]
          assertEqual err'' (ExitFailure 1) code''
          assertBool err'' ("error[G09101]" `isInfixOf` err'')
    ]

{- | Isolate the unrelated checks from the synthetic output intent.
| The project of 'preflightProject' without the output intent: its PDF is not PDF/X-4.
-}
withoutIntent :: String -> [(FilePath, String)]
withoutIntent body =
  [ (path, if path == "style.toml" then T.unpack (T.replace "\n[color]\nintent = \"intent.icc\"\n" "" (T.pack c)) else c)
  | (path, c) <- preflightProject body,
    path /= "intent.icc"
  ]

withPdfXOff :: String -> String -> [(FilePath, String)]
withPdfXOff config body =
  ("preflight.toml", "[pdf-x]\nseverity = \"off\"\n" <> config) : preflightProject body

-- | Lower-case hexadecimal SHA-256.
sha256Hex :: BS.ByteString -> String
sha256Hex = concatMap (printf "%02x") . BS.unpack . sha256

adr0737Tests :: TestTree
adr0737Tests =
  testGroup
    "root ADR 0737: golem help and no-args output"
    [ testCase "root_adr0737_i1_help_defaults_to_human_and_rejects_conflicting_flags" $ do
        (codeDefault, outDefault, errDefault) <- golemSplit ["help"]
        (codeHuman, outHuman, errHuman) <- golemSplit ["help", "--human"]
        (codeHelp, outHelp, _) <- golemSplit ["--help"]
        codeDefault @?= ExitSuccess
        codeHuman @?= ExitSuccess
        codeHelp @?= ExitSuccess
        errDefault @?= ""
        errHuman @?= ""
        outDefault @?= outHuman
        outDefault @?= outHelp
        (codeConflict, outConflict, errConflict) <- golemSplit ["help", "--human", "--ai"]
        codeConflict @?= ExitFailure 2
        outConflict @?= ""
        assertBool "stderr must be non-empty on --human --ai" (not (null errConflict)),
      testCase "root_adr0737_i2_no_args_outputs_human_help_with_ai_guidance" $ do
        (code, out, err) <- golemSplit []
        code @?= ExitSuccess
        err @?= ""
        assertBool ("expected コマンド: in:\n" <> out) ("コマンド:" `isInfixOf` out)
        assertBool ("expected AI Help: in:\n" <> out) ("AI Help:" `isInfixOf` out)
        assertBool ("expected --ai guidance in:\n" <> out) ("golem help [<SUBCOMMAND>...] --ai" `isInfixOf` out),
      testCase "root_adr0737_i3_help_ai_outputs_valid_json_for_root_and_nested_subcommands" $ do
        let decodeHelpJson args = do
              (code, out, err) <- golemSplit args
              code @?= ExitSuccess
              err @?= ""
              case J.eitherDecodeStrict' (TE.encodeUtf8 (T.pack out)) >>= parseEither parseDoc of
                Left msg -> assertFailure ("invalid JSON for " <> show args <> ": " <> msg <> "\n" <> out)
                Right doc -> pure doc
            parseDoc = J.withObject "HelpAiDocument" $ \o -> do
              sv <- o J..: "schema_version" :: Parser T.Text
              cmd <- o J..: "command" :: Parser T.Text
              path <- o J..: "path" :: Parser [T.Text]
              about <- o J..: "about" :: Parser (Maybe T.Text)
              usage <- o J..: "usage" :: Parser T.Text
              argsList <- o J..: "args" :: Parser [J.Value]
              opts <- o J..: "options" :: Parser [J.Value]
              subs <- o J..: "subcommands" :: Parser [J.Object]
              examples <- o J..: "examples" :: Parser [T.Text]
              subNames <- mapM (J..: "name") subs
              pure (sv, cmd, path, about, usage, argsList, opts, subNames :: [T.Text], examples)
        (sv0, cmd0, path0, _, _, _, _, subs0, _) <- decodeHelpJson ["help", "--ai"]
        sv0 @?= "1"
        cmd0 @?= "golem"
        path0 @?= ["golem"]
        assertBool ("expected help in root subcommands: " <> show subs0) ("help" `elem` subs0)
        (sv1, cmd1, path1, _, _, _, _, _, _) <- decodeHelpJson ["help", "build", "--ai"]
        sv1 @?= "1"
        cmd1 @?= "build"
        path1 @?= ["golem", "build"]
        (sv2, cmd2, path2, _, _, _, _, _, _) <- decodeHelpJson ["help", "import", "markdown", "--ai"]
        sv2 @?= "1"
        cmd2 @?= "markdown"
        path2 @?= ["golem", "import", "markdown"]
        (sv3, cmd3, path3, _, _, _, _, _, ex3) <- decodeHelpJson ["help", "aleph", "anchor", "encode", "--ai"]
        sv3 @?= "1"
        cmd3 @?= "encode"
        path3 @?= ["golem", "aleph", "anchor", "encode"]
        assertBool "expected non-empty examples for aleph anchor encode" (not (null ex3)),
      testCase "root_adr0737_i4_help_unknown_subcommand_fails_with_nonzero_exit" $
        forM_ [["help", "unknown-cmd"], ["help", "unknown-cmd", "--ai"], ["help", "aleph", "unknown-sub", "--ai"]] $ \args -> do
          (code, out, err) <- golemSplit args
          code @?= ExitFailure 2
          out @?= ""
          assertBool ("stderr must be non-empty for " <> show args) (not (null err)),
      testCase "root_adr0737_i5_a1_a2_legacy_help_and_outside_project" $
        withSystemTempDirectory "golem-cli-outside" $ \tmp ->
          forM_ [["--help"], ["build", "--help"], ["help", "--ai"]] $ \args -> do
            (code, out, err) <- readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""
            code @?= ExitSuccess
            err @?= ""
            assertBool ("stdout must be non-empty for " <> show args) (not (null out))
    ]
