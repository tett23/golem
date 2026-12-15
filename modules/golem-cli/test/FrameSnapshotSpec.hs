{- | golem build --snapshot-stdin (root ADR 0674): a trial build of the PDF
in dev from the unsaved files on standard input, its diagnostics with the
revision. Each test runs golem as a process in a project in a temporary
directory.
-}
module FrameSnapshotSpec (frameSnapshotTests) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as BS
import Data.List (isInfixOf)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), StdStream (..), createProcess, proc, waitForProcess)
import Test.Tasty
import Test.Tasty.HUnit

frameSnapshotTests :: TestTree
frameSnapshotTests =
  testGroup
    "golem build --snapshot-stdin (root ADR 0674)"
    [ testCase "root_adr0674_a1_help: the option is in the help, and prod, other targets, a missing value and an unknown option are refused" $ withProject $ \root -> do
        (code, out, _) <- golemIn root ["build", "--help"] ""
        code @?= ExitSuccess
        mapM_ (\l -> assertBool l (l `isInfixOf` out)) ["[--snapshot-stdin]", "--snapshot-stdin", "標準入力の revision と files を使って dev で試し組みする", "-h,--help"]
        mapM_
          ( \(args, expected) -> do
              (c, o, err) <- golemIn root ("build" : args) snapshot
              assertBool (show args <> err) (c == expected && o == "" && err /= "")
          )
          [ (["--target", "pdf", "--profile", "prod", "--snapshot-stdin"], ExitFailure 2),
            (["--snapshot-stdin"], ExitFailure 2),
            (["--target", "html", "--snapshot-stdin"], ExitFailure 2),
            (["--target", "pdf", "--snapshot-stdin", "--profile"], ExitFailure 2),
            (["--target", "pdf", "--snapshot-stdin", "--unknown"], ExitFailure 2)
          ]
        (c, _, err) <- golemIn root ["build", "--target", "pdf", "--profile", "dev", "--snapshot-stdin"] "{\"files\":{}}"
        assertBool err (c == ExitFailure 1 && err /= ""),
      testCase "root_adr0674_a1_help: the unsaved manuscript is set in place of the disk, and its G07139 has the revision" $ withProject $ \root -> do
        (c, out, err) <- golemIn root ["build", "--target", "pdf", "--profile", "dev", "--snapshot-stdin", "--format", "json"] snapshot
        assertEqual err ExitSuccess c
        -- the diagnostics in JSON are on stderr
        assertBool (show (out, err)) ("\"G07139\"" `isInfixOf` err && "\"revision\":7" `isInfixOf` err && "\"origin\":\"lead\"" `isInfixOf` err)
        -- dev writes the PDF of the trial
        doesDirectoryExist (root </> "build/pdf") >>= assertBool "build/pdf"
        -- the disk alone fits
        (c', _, err') <- golemIn root ["build", "--target", "pdf", "--profile", "dev", "--format", "json"] ""
        c' @?= ExitSuccess
        assertBool err' (not ("G07139" `isInfixOf` err'))
    ]

-- | The unsaved a.gm: its frame a character over.
snapshot :: BS.ByteString
snapshot = TE.encodeUtf8 ("{\"revision\":7,\"files\":{\"a.gm\":\"前。\\n\\n@frame lead\\n  " <> T.replicate 21 "あ" <> "\\n\\n後。\\n\"}}")

-- | A project whose a.gm on the disk fits its frame lead of two lines of ten characters.
withProject :: (FilePath -> IO a) -> IO a
withProject act = withSystemTempDirectory "golem-frame-snapshot" $ \root -> do
  latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      style =
        "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n\n[frames.lead]\nx = \"20pt\"\ny = \"20pt\"\nwidth = \"100pt\"\nheight = \"25pt\"\n"
  write "fonts/latin.otf" latin
  write "fonts/ja.otf" ja
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["a.gm"]}))
  write "style.toml" style
  write "a.gm" (TE.encodeUtf8 ("前。\n\n@frame lead\n  " <> T.replicate 20 "あ" <> "\n\n後。\n"))
  act root

-- | Run golem in a directory with the bytes on its standard input; stdout and stderr as UTF-8.
golemIn :: FilePath -> [String] -> BS.ByteString -> IO (ExitCode, String, String)
golemIn dir args input = do
  (Just i, Just o, Just e, h) <- createProcess (proc "golem" args) {cwd = Just dir, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
  _ <- try (BS.hPut i input >> hClose i) :: IO (Either IOException ())
  out <- BS.hGetContents o
  err <- BS.hGetContents e
  code <- waitForProcess h
  pure (code, T.unpack (TE.decodeUtf8 out), T.unpack (TE.decodeUtf8 err))
