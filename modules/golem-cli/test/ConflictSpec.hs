-- | The conflicts Git leaves in a book, as commands (root ADR 0853).
module ConflictSpec (conflictTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isInfixOf)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

conflict :: Text
conflict = "<<<<<<< HEAD\n今日は晴れ。\n=======\n今日は雨。\n>>>>>>> feature\n"

-- | The commands that read the book in prod, and those that read it in dev.
inProd, inDev :: [[String]]
inProd = [["check", "--profile", "prod"], ["build", "--profile", "prod"], ["preflight"]]
inDev = [["check"], ["build"]]

conflictTests :: TestTree
conflictTests =
  testGroup
    "conflicts of Git (root ADR 0853)"
    [ testCase "A1 I7: a conflict in the text is G01104 in every command, exits with 1 and writes nothing" $
        inBook [("a.gm", "本文。\n\n" <> conflict)] $ \dir -> do
          forM_ (inDev <> inProd) $ \command ->
            stops dir command "a.gm:3:1: error[G01104]: Git の衝突の跡が残っています。"
          doesDirectoryExist (dir </> "build") >>= (@?= False),
      testCase "A2 I7: a conflict in a code block is a warning in dev, and an error that writes nothing in prod" $
        inBook [("a.gm", "本文。\n\n```text\n" <> conflict <> "```\n")] $ \dir -> do
          forM_ inProd $ \command -> stops dir command "a.gm:4:1: error[G01105]: コードの中に Git の衝突の跡があります。"
          doesDirectoryExist (dir </> "build") >>= (@?= False)
          (code, _, err) <- golem dir ["check"]
          code @?= ExitSuccess
          assertBool err ("a.gm:4:1: warning[G01105]" `isInfixOf` err),
      testCase "A3: conflict-example=true, and no command has G01105" $
        inBook [("a.gm", "本文。\n\n```text conflict-example=true\n" <> conflict <> "```\n")] $ \dir ->
          forM_ [["check"], ["check", "--profile", "prod"], ["preflight"]] $ \command -> do
            (_, out, err) <- golem dir command
            assertBool (out <> err) (not ("G0110" `isInfixOf` (out <> err))),
      testCase "A4: a conflict in a CSV of one column and in a file of @listing is at its line of that file" $
        inBook
          [ ("a.gm", "@table data/x.csv\n\n@listing src/x.sh\n"),
            ("data/x.csv", "a\n" <> conflict),
            ("src/x.sh", "one\ntwo\n" <> conflict)
          ]
          $ \dir -> do
            (code, _, err) <- golem dir ["check"]
            code @?= ExitFailure 1
            assertBool err ("data/x.csv:2:1: error[G01104]" `isInfixOf` err)
            assertBool err ("src/x.sh:3:1: warning[G01105]" `isInfixOf` err),
      testCase "a CSV of two columns has G01104, and not G02154" $
        inBook [("a.gm", "@table data/x.csv\n"), ("data/x.csv", "a,b\n" <> conflict)] $ \dir -> do
          (code, _, err) <- golem dir ["check"]
          code @?= ExitFailure 1
          assertBool err ("data/x.csv:2:1: error[G01104]" `isInfixOf` err && not ("G02154" `isInfixOf` err)),
      testCase "golem lint and golem inspect have the same diagnostics" $
        inBook [("a.gm", conflict)] $ \dir ->
          forM_ [["lint"], ["inspect", "a.gm", "--as", "cst"], ["inspect", "a.gm", "--as", "ir"]] $ \command ->
            stops dir command "a.gm:1:1: error[G01104]",
      testCase "A7: golem fmt leaves a manuscript with G01104 as it is, and formats one with G01105" $ do
        let text = "本文。\r\n\r\n" <> T.replace "\n" "\r\n" conflict
            code' = "本文。\r\n\r\n```text\r\n" <> T.replace "\n" "\r\n" conflict <> "```\r\n"
        inBook [("a.gm", text)] $ \dir -> do
          stops dir ["fmt"] "error[G01104]"
          BS.readFile (dir </> "a.gm") >>= (@?= TE.encodeUtf8 text)
        inBook [("a.gm", code')] $ \dir -> do
          (code, _, err) <- golem dir ["fmt"]
          assertBool err (code == ExitSuccess)
          BS.readFile (dir </> "a.gm") >>= (@?= TE.encodeUtf8 (T.replace "\r\n" "\n" code'))
    ]
  where
    golem dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""
    stops dir command text = do
      (code, out, err) <- golem dir command
      assertBool (unwords command <> "\n" <> out <> err) (text `isInfixOf` (out <> err))
      code @?= ExitFailure 1
    -- a book of a PDF and HTML, with the files over those of the book
    inBook :: [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
    inBook files act = withSystemTempDirectory "golem-conflict" $ \dir -> do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      forM_
        ( [ ("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf", "html"]})),
            ("style.toml", "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = 'fonts/body.otf'\n\n[fonts.code]\nja = 'fonts/body.otf'\n\n[color]\nintent = \"x.icc\"\n"),
            ("x.icc", profile),
            ("fonts/body.otf", noto)
          ]
            <> [(path, TE.encodeUtf8 text) | (path, text) <- files]
        )
        $ \(path, bytes) -> createDirectoryIfMissing True (takeDirectory (dir </> path)) >> BS.writeFile (dir </> path) bytes
      act dir
