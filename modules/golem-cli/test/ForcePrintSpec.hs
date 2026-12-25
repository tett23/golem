{- | golem build --force-print and golem preflight --force-print as commands
(root ADR 0798): the options refused, the summary, the exit codes. The book
raises G08134, by a font of 1536 units per em; what is passed and what is
written is tested in golem-driver.
-}
module ForcePrintSpec (forcePrintTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.TestSupport.Sfnt (setUnitsPerEm)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath (normalise, takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

forcePrintTests :: TestTree
forcePrintTests =
  testGroup
    "--force-print (root ADR 0798)"
    [ testCase "root ADR 0798: the option is in the help of build and of preflight" $
        inBook "a\n" $ \dir -> forM_ [("build", "build/pdf-forced に"), ("preflight", "build の --force-print と同じエラーを通して検査する")] $ \(command, text) -> do
          (code, out, _) <- golem dir [command, "--help"]
          code @?= ExitSuccess
          forM_ ["[--force-print CODE]", text] $ \l -> assertBool (l <> "\n" <> out) (l `isInfixOf` out),
      testCase "root ADR 0798 I2: a code that cannot be passed is a usage error that lists those that can, and nothing is written" $
        inBook "本文AAAの文字。\n" $ \dir -> forM_ [(c, code) | c <- [["build", "--target", "pdf"], ["preflight"]], code <- ["G08100", "all", "g07120"]] $ \(command, code) -> do
          (exit, out, err) <- golem dir (command <> ["--force-print", code])
          (exit, out) @?= (ExitFailure 2, "")
          assertBool err ((code <> "（G07107、G07120、G08134 のいずれか）") `isInfixOf` err)
          doesDirectoryExist (dir </> "build") >>= (@?= False),
      testCase "root ADR 0798: the option goes with --target pdf alone, and without the builds that write elsewhere" $
        inBook "本文AAAの文字。\n" $ \dir -> do
          forM_
            [ [],
              ["--target", "pdf-screen"],
              ["--target", "pdf", "--target", "html"],
              ["--target", "pdf:print"],
              ["--galley"],
              ["--target", "pdf", "--font-approval", "--staging-dir", "x"],
              ["--target", "pdf", "--check-font-licenses"],
              ["--target", "pdf", "--snapshot-stdin"]
            ]
            $ \args -> do
              (exit, out, err) <- golem dir (["build", "--force-print", "G08134"] <> args)
              (exit, out) @?= (ExitFailure 2, "")
              assertBool (show args <> err) ("golem build: --force-print は" `isPrefixOf` err)
          (exit, _, err) <- golem dir ["preflight", "--target", "pdf:print", "--force-print", "G08134"]
          exit @?= ExitFailure 2
          assertBool err ("golem preflight: --force-print は" `isPrefixOf` err)
          doesDirectoryExist (dir </> "build") >>= (@?= False),
      testCase "root ADR 0798 I4, A1: without the option there is no PDF; with it the PDF, the record and a summary of as many errors, which --no-notices keeps" $
        inBook "本文AAAの文字。\n" $ \dir -> do
          (stopped, _, _) <- golem dir ["build", "--target", "pdf", "--profile", "prod"]
          stopped @?= ExitFailure 1
          doesDirectoryExist (dir </> "build/pdf") >>= (@?= False)
          (exit, out, err) <- golem dir ["build", "--target", "pdf", "--profile", "prod", "--no-notices", "--force-print", "G07120", "--force-print", "G08134"]
          (exit, out) @?= (ExitSuccess, "")
          n <- length <$> recorded dir
          assertBool "passed" (n > 0)
          let count = show n
          lastLines 4 err
            @?= [ "強制出力: " <> count <> " 件のエラーを通しました（G08134 が " <> count <> " 件）",
                  "  " <> pdfPath,
                  "入稿の前に、全ページを分版できることを確かめてください:",
                  "  shem separate --dpi 600 " <> pdfPath <> " plates-check"
                ]
          length (filter ("強制出力: フォントの寸法を" `isInfixOf`) (lines err)) @?= n,
      testCase "root ADR 0798 I4: without an error the summary counts none" $
        inBook "本文の文字。\n" $ \dir -> do
          (exit, _, err) <- golem dir ["build", "--target", "pdf", "--force-print", "G08134"]
          exit @?= ExitSuccess
          take 1 (lastLines 4 err) @?= ["強制出力: 0 件のエラーを通しました"]
          recorded dir >>= (@?= []),
      testCase "root ADR 0798 I3: an error that is not passed ends with 1, no PDF and a line that names it" $
        inBook "本文\xE000 AAA の文字。\n" $ \dir -> do
          (exit, _, err) <- golem dir ["build", "--target", "pdf", "--force-print", "G08134"]
          exit @?= ExitFailure 1
          lastLines 1 err @?= ["強制出力: PDF を書いていません。1 件の通せないエラーがあります（G08100 が 1 件）"]
          doesDirectoryExist (dir </> "build/pdf-forced") >>= (@?= False),
      testCase "root ADR 0798 I4: --format json marks what was passed by the fact forced, without the summary" $
        inBook "本文AAAの文字。\n" $ \dir -> do
          (exit, _, err) <- golem dir ["build", "--target", "pdf", "--force-print", "G08134", "--format", "json"]
          exit @?= ExitSuccess
          n <- length <$> recorded dir
          case eitherDecodeStrict' (TE.encodeUtf8 (T.pack err)) of
            Right (Array ds) -> length [() | Object d <- toList ds, KeyMap.lookup "severity" d == Just (String "warning"), Just (Object facts) <- [KeyMap.lookup "facts" d], KeyMap.lookup "forced" facts == Just (Bool True)] @?= n
            other -> assertFailure (show other),
      testCase "root ADR 0798: golem preflight checks the PDF whose error is passed" $
        inBook "本文AAAの文字。\n" $ \dir -> do
          (_, _, stopped) <- golem dir ["preflight"]
          assertBool stopped ("未検査: " `isInfixOf` stopped)
          (_, _, err) <- golem dir ["preflight", "--force-print", "G08134"]
          assertBool err ("検査した PDF の SHA-256: " `isInfixOf` err && "強制出力: フォントの寸法を" `isInfixOf` err)
          doesDirectoryExist (dir </> "build") >>= (@?= False)
    ]
  where
    -- the separators of the system, as the summary writes them
    pdfPath = normalise "build/pdf-forced/urn-uuid-11111111-2222-4333-8444-555555555555.pdf"
    lastLines n = reverse . take n . reverse . lines
    golem dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""
    recorded dir = do
      names <- listDirectory (dir </> "build/pdf-forced")
      length names @?= 3
      record <- BS.readFile (dir </> "build/pdf-forced/forced-print.json")
      case eitherDecodeStrict' record of
        Right (Object o) | Just (Array items) <- KeyMap.lookup "diagnostics" o -> pure (toList items)
        other -> assertFailure (show other)
    inBook source k = withSystemTempDirectory "golem-force" $ \dir -> do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      sans <- setUnitsPerEm 1536 <$> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      forM_
        [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"]})),
          ("style.toml", "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = 'fonts/body.otf'\nlatin = 'fonts/latin.otf'\n\n[color]\nintent = \"x.icc\"\n"),
          ("a.gm", TE.encodeUtf8 (T.pack source)),
          ("x.icc", profile),
          ("fonts/body.otf", noto),
          ("fonts/latin.otf", sans)
        ]
        $ \(path, bytes) -> createDirectoryIfMissing True (takeDirectory (dir </> path)) >> BS.writeFile (dir </> path) bytes
      k dir
