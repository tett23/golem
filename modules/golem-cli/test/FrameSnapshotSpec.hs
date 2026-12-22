{- | golem build --snapshot-stdin (root ADR 0674): a trial build of the PDF
in dev from the unsaved files on standard input, its diagnostics with the
revision, and the trial that writes nothing (root ADR 0776). Each test runs golem as a process in a project in a temporary
directory.
-}
module FrameSnapshotSpec (frameSnapshotTests, noOutputTests) where

import Control.Exception (IOException, try)
import Control.Monad (forM_, unless, when)
import Data.ByteString qualified as BS
import Data.List (isInfixOf, sort)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, createDirectoryLink, doesDirectoryExist, doesFileExist, getPermissions, listDirectory, removePathForcibly, setOwnerExecutable, setPermissions)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), StdStream (..), createProcess, proc, terminateProcess, waitForProcess)
import System.Timeout (timeout)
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

{- | --no-output (root ADR 0776): the diagnostics of the trial without a
file written or removed in the project, and the trial of a book whose
fonts are checked.
-}
noOutputTests :: TestTree
noOutputTests =
  testGroup
    "golem build --snapshot-stdin --no-output (root ADR 0776)"
    [ testCase "root_adr0776_help: the option is in the usage and in the list" $ withProject $ \root -> do
        (code, out, _) <- golemIn root ["build", "--help"] ""
        code @?= ExitSuccess
        mapM_ (\l -> assertBool l (l `isInfixOf` out)) ["[--no-output]", "  --no-output              成果物を書かずに diagnostics だけを出す（--snapshot-stdin"],
      testCase "root_adr0776_i1_i2_no_build: a book without build/ and without diagnostics gives [] and stays without build/" $ withProject $ \root -> do
        (code, out, err) <- unwritten root ["--no-output"] (frameOf 20)
        (code, out, words err) @?= (ExitSuccess, "", ["[]"])
        doesDirectoryExist (root </> "build") >>= (@?= False),
      testCase "root_adr0776_i1_previous_outputs: the PDF of prod and every .DS_Store stay" $ withProject $ \root -> do
        (code, _, err) <- golemIn root ["build", "--target", "pdf", "--profile", "prod"] ""
        assertEqual err ExitSuccess code
        forM_ [".DS_Store", "build/pdf/.DS_Store"] $ \path -> BS.writeFile (root </> path) "finder"
        before <- treeOf root
        assertBool (show (map fst before)) (length [() | (path, _) <- before, "build/pdf/" `isInfixOf` path] >= 2)
        forM_ [(frameOf 20, ExitSuccess), (snapshot, ExitSuccess), (brokenStyle, ExitFailure 1)] $ \(input, expected) -> do
          (tried, _, errs) <- unwritten root ["--no-output"] input
          assertEqual errs expected tried,
      testCase "root_adr0776_i2_i5_frame: a frame that fits and one a character over give the same diagnostics with and without --no-output" $
        forM_ [(20, 0), (21, 1)] $ \(characters, count) -> withProject $ \root -> do
          tried@(code, _, err) <- unwritten root ["--no-output"] (frameOf characters)
          code @?= ExitSuccess
          occurrences "\"G07139\"" err @?= count
          occurrences "\"revision\":7" err @?= count
          golemIn root trial (frameOf characters) >>= (@?= tried)
          -- the trial that may write makes the PDF
          written <- listDirectory (root </> "build/pdf")
          assertBool (show written) (any (".pdf" `isInfixOf`) written),
      testCase "root_adr0776_i1_i2_broken_input: a style.toml that is not TOML and an input that is not JSON stop both trials in the same way" $
        forM_ [(brokenStyle, "\"G03006\""), ("not json", "golem build: ")] $ \(input, reason) -> withProject $ \root -> do
          tried@(code, _, err) <- unwritten root ["--no-output"] input
          code @?= ExitFailure 1
          assertBool err (reason `isInfixOf` err)
          length (lines err) @?= 1
          golemIn root trial input >>= (@?= tried),
      testCase "root_adr0776_i1_output_place: build/pdf that is a link and build that is a file are no error without output" $
        unless (os == "mingw32") $
          withProject $ \root -> withSystemTempDirectory "golem-frame-outside" $ \outside -> do
            createDirectoryIfMissing True (root </> "build")
            createDirectoryLink outside (root </> "build/pdf")
            (_, _, plain) <- golemIn root trial (frameOf 20)
            assertBool plain ("\"G08013\"" `isInfixOf` plain)
            assertNothingSaid =<< unwritten root ["--no-output"] (frameOf 20)
            listDirectory outside >>= (@?= [])
            removePathForcibly (root </> "build")
            BS.writeFile (root </> "build") "a file"
            (_, _, blocked) <- golemIn root trial (frameOf 20)
            assertBool blocked ("\"G08104\"" `isInfixOf` blocked)
            assertNothingSaid =<< unwritten root ["--no-output"] (frameOf 20),
      testCase "root_adr0776_timings: --timings writes its file outside the project" $ withProject $ \root -> withSystemTempDirectory "golem-frame-outside" $ \outside -> do
        assertNothingSaid =<< unwritten root ["--no-output", "--timings", outside </> "timings.json"] (frameOf 20)
        doesFileExist (outside </> "timings.json") >>= assertBool "timings.json",
      testCase "root_adr0776_i1_i3_refused: the options that do not go together stop with 2 before standard input is read" $ withProject $ \root -> withSystemTempDirectory "golem-frame-stage" $ \stage ->
        forM_
          [ (["build", "--no-output"], "golem check"),
            (["build", "--target", "pdf", "--no-output"], "golem check"),
            (trial <> ["--no-output", "--source-map"], "--source-map"),
            (trial <> ["--font-approval", "--staging-dir", stage], "--font-approval"),
            (trial <> ["--font-approval"], "--font-approval"),
            (trial <> ["--staging-dir", stage], "--staging-dir"),
            (trial <> ["--check-font-licenses"], "--check-font-licenses"),
            (trial <> ["--no-output", "--font-approval", "--staging-dir", stage], "--font-approval"),
            (trial <> ["--no-output", "--staging-dir", stage], "--staging-dir"),
            (trial <> ["--no-output", "--check-font-licenses"], "--check-font-licenses")
          ]
          $ \(args, reason) -> do
            before <- treeOf root
            (code, out, err) <- golemUnread root args
            assertEqual (show args <> err) (ExitFailure 2, "", 1) (code, out, length (lines err))
            assertBool err (reason `isInfixOf` err)
            treeOf root >>= (@?= before)
            listDirectory stage >>= (@?= []),
      testCase "root_adr0776_i4_checked_book: check = ktav on the disk or in the input stops the trial that writes with G08126" $
        forM_ [(True, frameOf 20), (False, checkedInput)] $ \(onDisk, input) -> withProject $ \root -> do
          when onDisk $ BS.appendFile (root </> "manifest.toml") ktavCheck
          (code, _, err) <- unwritten root [] input
          code @?= ExitFailure 1
          length (lines err) @?= 1
          forM_ ["\"G08126\"", "--no-output", "manifest.toml", "\"revision\":7"] $ \part -> assertBool err (part `isInfixOf` err),
      testCase "root_adr0776_a1_ktav_not_called: with check = ktav and a ktav that fails, --no-output gives the diagnostics of the page" $
        forM_ [True, False] $ \onDisk -> withProject $ \root -> withSystemTempDirectory "golem-frame-ktav" $ \outside -> do
          let ktav = outside </> "ktav"
          BS.writeFile ktav (TE.encodeUtf8 (T.pack ("#!/bin/sh\necho called >> '" <> outside </> "calls" <> "'\nexit 1\n")))
          getPermissions ktav >>= setPermissions ktav . setOwnerExecutable True
          when onDisk $ BS.appendFile (root </> "manifest.toml") ktavCheck
          (code, _, err) <- unwritten root ["--no-output", "--ktav", ktav] (if onDisk then snapshot else checkedInput)
          assertEqual err ExitSuccess code
          occurrences "\"G07139\"" err @?= (if onDisk then 1 else 0)
          doesFileExist (outside </> "calls") >>= (@?= False)
    ]
  where
    trial = ["build", "--target", "pdf", "--profile", "dev", "--format", "json", "--snapshot-stdin"]
    -- the trial with more options, after which the project has the files it had
    unwritten root options input = do
      before <- treeOf root
      result <- golemIn root (trial <> options) input
      treeOf root >>= (@?= before)
      pure result
    assertNothingSaid (code, out, err) = (code, out, words err) @?= (ExitSuccess, "", ["[]"])
    ktavCheck = "\n[font-licenses]\ncheck = \"ktav\"\n"
    brokenStyle = "{\"revision\":7,\"files\":{\"style.toml\":\"[page\\n\"}}"
    checkedInput = "{\"revision\":7,\"files\":{\"manifest.toml\":" <> TE.encodeUtf8 (T.pack (show (T.unpack (manifestOf <> TE.decodeUtf8 ktavCheck)))) <> "}}"
    occurrences part = length . filter (T.isPrefixOf part) . T.tails . T.pack

-- | Every file and folder under a directory: the bytes of a file, and nothing of a folder.
treeOf :: FilePath -> IO [(FilePath, Maybe BS.ByteString)]
treeOf root = sort <$> go ""
  where
    go rel = do
      names <- listDirectory (root </> rel)
      concat <$> mapM (entry . (if null rel then id else ((rel <> "/") <>))) names
    entry path = do
      isDir <- doesDirectoryExist (root </> path)
      if isDir then ((path, Nothing) :) <$> go path else (\bytes -> [(path, Just bytes)]) <$> BS.readFile (root </> path)

-- | Run golem with a standard input that stays open and has nothing: it ends only when it does not read it.
golemUnread :: FilePath -> [String] -> IO (ExitCode, String, String)
golemUnread dir args = do
  (Just i, Just o, Just e, h) <- createProcess (proc "golem" args) {cwd = Just dir, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
  ended <- timeout 120000000 $ do
    out <- BS.hGetContents o
    err <- BS.hGetContents e
    code <- waitForProcess h
    pure (code, T.unpack (TE.decodeUtf8 out), T.unpack (TE.decodeUtf8 err))
  result <- maybe (terminateProcess h >> assertFailure ("golem waits for its standard input: " <> show args)) pure ended
  hClose i
  pure result

-- | The unsaved a.gm: its frame a character over.
snapshot :: BS.ByteString
snapshot = frameOf 21

-- | An unsaved a.gm whose frame lead has as many characters.
frameOf :: Int -> BS.ByteString
frameOf n = TE.encodeUtf8 ("{\"revision\":7,\"files\":{\"a.gm\":\"前。\\n\\n@frame lead\\n  " <> T.replicate n "あ" <> "\\n\\n後。\\n\"}}")

-- | The manifest.toml of 'withProject'.
manifestOf :: T.Text
manifestOf = manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["a.gm"]}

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
  write "manifest.toml" (TE.encodeUtf8 manifestOf)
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
