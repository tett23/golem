{- | golem/bookPdf of the language server (root ADR 0897): the pages that an
answer says are changed, against the images that shem draws of them, and the
files and the diagnostics against those of golem build. Each test speaks to
golem lsp as a process.
-}
module BookPdfSpec (bookPdfTests) where

import Control.Monad (foldM, foldM_, forM, forM_, unless, when, (>=>))
import Data.Aeson qualified as J
import Data.Bits (xor)
import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.List (sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.EditedBook
import Golem.TestSupport.ExternalTool (needsTool)
import Golem.TestSupport.Sfnt (tableBytes, tableRange)
import SheetPdfSpec (Client, answer, at, built, fontsAt, inServerWith, notify, send, textAt, uriOf)
import System.Directory (canonicalizePath, createDirectory, createDirectoryIfMissing, findExecutable, listDirectory, removeDirectoryRecursive, removeFile)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

type Sources = Map FilePath BS.ByteString

bookPdfTests :: TestTree
bookPdfTests =
  testGroup
    "golem/bookPdf (root ADR 0897)"
    [ needsTool "shem" shemTool $ \shem ->
        testCase "root ADR 0897 I1, I3: after each of the edits, one on the other, the pages not said to be changed are drawn the same" $
          withProject $ \root -> do
            steps <- editedSteps
            inBook root (maybe Map.empty snd (listToMaybe steps)) $ \client -> do
              renderer <- shem
              (_, _, _, changes) <- foldM (step renderer client root) (maybe Map.empty snd (listToMaybe steps), Map.empty, Nothing, []) steps
              -- an edit in one chapter leaves most of the pages
              forM_ [(name, n, count) | (name, Just n, count) <- changes, name `elem` ["nothing", "a character", "the bytes of the picture"]] $ \(name, n, count) ->
                assertBool (name <> ": " <> show n <> " of " <> show count <> " pages") (if name == "nothing" then n == 0 else n > 0 && n < count),
      testCase "root ADR 0897 I3, I8: the files and the diagnostics are those of golem build" $
        withProject $ \root -> do
          files <- startingBook
          inBook root files $ \client -> do
            let other = Map.adjust (<> "\n\nAnother long @@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@.\n")
            foldM_
              ( \before now -> do
                  change client root before now
                  sameAsBuild client root
                  pure now
              )
              files
              [files, other "c.gm" files, other "a.gm" (other "c.gm" files)],
      testCase "root ADR 0897 I3, I4, I5: with a font that is not approved, an error in the sources and a file that cannot be replaced, nothing is written" $
        withProject $ \root -> do
          files <- startingBook
          inBook root files $ \client -> do
            first <- request client root Nothing >>= built
            let since = textAt ["revision"] first
            old <- outputs root
            length old @?= 4
            asked <- askFor client root since []
            textAt ["result", "kind"] asked @?= Just "font-approval"
            outputs root >>= (@?= old)
            let wrong = Map.adjust (<> "\n\n@nothing-such\n") "b.gm" files
            change client root files wrong
            failed <- request client root since
            assertBool (show failed) (at ["error", "code"] failed == Just (J.toJSON (-32803 :: Int)))
            outputs root >>= (@?= old)
            -- a folder in the place of the third file
            change client root wrong (Map.adjust (<> "\n\nAnother line.\n") "b.gm" files)
            let third = root </> "book-out" </> "page-values.json"
            kept <- BS.readFile third
            removeFile third
            createDirectory third
            BS.writeFile (third </> "in-the-way") ""
            blocked <- request client root since
            removeDirectoryRecursive third
            BS.writeFile third kept
            assertBool (show blocked) (isJust (at ["error"] blocked))
            outputs root >>= (@?= old)
            now <- request client root since >>= built
            -- the build before is the one compared with
            assertBool (show now) (outputPagesChanged now)
            new <- outputs root
            assertBool "the files are of this build" (new /= old)
            listDirectory root >>= (@?= sort ["a.gm", "b.gm", "book-out", "c.gm", "fonts", "images", "index.gm", "manifest.toml", "style.toml", "x.icc"]) . sort
    ]
  where
    outputPagesChanged r = case at ["changed"] r of
      Just (J.Array pages) -> not (null pages)
      _ -> False

    step renderer client root (files, images, since, done) (name, now) = do
      change client root files now
      r <- request client root since >>= built
      shown <- render renderer root
      let count = Map.size shown
          changed = case at ["changed"] r of
            Just pages | J.Success ns <- J.fromJSON pages -> Just (ns :: [Int])
            _ -> Nothing
          alike = maybe [] (\ns -> filter (`notElem` ns) [1 .. count]) changed
      at ["pageCount"] r @?= Just (J.toJSON count)
      forM_ alike $ \n -> unless (Map.lookup n images == Map.lookup n shown) (assertFailure (name <> ": page " <> show n <> " is drawn otherwise and not said to be changed: " <> show changed))
      when (isNothing since) (at ["changed"] r @?= Just "all")
      pure (now, shown, textAt ["revision"] r, (name, length <$> changed, count) : done)

-- | The fonts of the book: a TrueType font, and the same with the last point of each of its glyphs moved.
twoFonts :: IO [BS.ByteString]
twoFonts = do
  font <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
  let moved = pointsMoved font
  when (moved == font || BS.length moved /= BS.length font) (assertFailure "the outlines are as they were")
  pure [font, moved]

{- | A TrueType font with a bit of the last byte of the outline of each of its
glyphs changed: the names, the numbers and the widths of the glyphs stay.
-}
pointsMoved :: BS.ByteString -> BS.ByteString
pointsMoved font = case (tableRange "glyf" font, tableRange "loca" font, tableBytes "head" font) of
  (Just (glyf, _), Just (loca, size), Just header) ->
    let long = BS.index header 51 == 1
        word place n = BS.foldl' (\v b -> v * 256 + fromIntegral b) 0 (BS.take n (BS.drop place font)) :: Int
        offsets = if long then [word (loca + 4 * i) 4 | i <- [0 .. size `div` 4 - 1]] else [2 * word (loca + 2 * i) 2 | i <- [0 .. size `div` 2 - 1]]
        -- a glyph with contours of its own; what fills it up to the next is zeros
        lastByte (from, to)
          | to > from, word (glyf + from) 2 `elem` [1 .. 8] = take 1 [place | place <- [glyf + to - 1, glyf + to - 2 .. glyf + from + 10], BS.index font place /= 0]
          | otherwise = []
        places = concatMap lastByte (zip offsets (drop 1 offsets))
     in BS.concat (go 0 places)
  _ -> font
  where
    go from = \case
      [] -> [BS.drop from font]
      place : rest -> BS.take (place - from) (BS.drop from font) : BS.singleton (BS.index font place `xor` 64) : go (place + 1) rest

-- | The book of the edits with a figure that is turned into a halftone and a colour of its own plate.
startingBook :: IO Sources
startingBook = do
  fonts <- twoFonts
  profile <- outputProfile
  pure (sourcesOf fonts profile firstModel 100 30000)

outputProfile :: IO BS.ByteString
outputProfile = BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"

-- | The book, the same again, and after each edit, one on the other.
editedSteps :: IO [(String, Sources)]
editedSteps = do
  fonts <- twoFonts
  profile <- outputProfile
  let models = drop 1 (scanl (\(_, m) (n, (name, edit)) -> (name, edit n m)) ("", firstModel) (zip [3 ..] edits))
      -- the columns come last, as a figure is not wrapped in them
      (inOne, inTwo) = (filter ((== 1) . mColumns . snd) models, filter ((== 2) . mColumns . snd) models)
      final = maybe firstModel snd (listToMaybe (reverse inOne))
      folios = Map.adjust (TE.encodeUtf8 . T.replace "format = \"{n}\"" "format = \"- {n}\"" . TE.decodeUtf8) "style.toml"
  pure $
    [("the first build", sourcesOf fonts profile firstModel 100 30000), ("nothing", sourcesOf fonts profile firstModel 100 30000)]
      <> [(name, sourcesOf fonts profile m 100 30000) | (name, m) <- inOne]
      <> [("the picture of the halftone", sourcesOf fonts profile final 180 30000), ("the ink of the plate", sourcesOf fonts profile final 180 60000), ("the folios", folios (sourcesOf fonts profile final 180 60000))]
      <> [(name, sourcesOf fonts profile m 180 60000) | (name, m) <- inTwo]

-- | The files of a model, with the gray of the picture that is turned into a halftone, and the ink of the plate.
sourcesOf :: [BS.ByteString] -> BS.ByteString -> Model -> Int -> Int -> Sources
sourcesOf fonts profile m gray ink =
  Map.adjust (<> TE.encodeUtf8 plates) "style.toml" . Map.adjust (<> "\n\n@figure images/dots.png alt=\"d\" width=4zw halftone=press\n\n[style :inked: In ink.]\n") "c.gm" . Map.insert "images/dots.png" (picture gray) . Map.insert "x.icc" profile $
    Map.map tooLong (bookFiles fonts m)
  where
    -- the character without a glyph is an error with an output profile: a line too long for the page is a warning with a page in it
    tooLong bytes
      | "A character not in the font: " `BS.isInfixOf` bytes = TE.encodeUtf8 (T.replace "A character not in the font: 字" ("Too long: " <> T.replicate 40 "@") (TE.decodeUtf8 bytes))
      | otherwise = bytes
    plates =
      T.unlines
        [ "\n[halftones.press]\ndpi = 300\nk = { lpi = 30, angle = 45 }",
          "[color]\nintent = \"x.icc\"",
          "[[plate]]\nname = \"Ink\"\nrole = \"spot\"\ncmyk = [" <> T.pack (show ink) <> ", 0, 0, 0]",
          "[color.swatches]\nink = { plates = { \"Ink\" = 65535 } }",
          "[character-styles.inked]\nfont = \"body\"\ncolor = \"ink\""
        ]

-- | A folder for a project, without a link in its path.
withProject :: (FilePath -> IO a) -> IO a
withProject act = withSystemTempDirectory "golem-book-pdf" (canonicalizePath >=> act)

-- | Makes the files of a project those given, from those that it has.
write :: FilePath -> Sources -> Sources -> IO ()
write root before now = do
  forM_ (Map.keys (Map.difference before now)) $ \path -> removeFile (root </> path)
  forM_ [(path, bytes) | (path, bytes) <- Map.toList now, Map.lookup path before /= Just bytes] $ \(path, bytes) ->
    createDirectoryIfMissing True (takeDirectory (root </> path)) >> BS.writeFile (root </> path) bytes

-- | 'write', and tells the server of it as an editor does that has every manuscript open and watches the settings.
change :: Client -> FilePath -> Sources -> Sources -> IO ()
change client root before now = do
  write root before now
  let (manuscripts, others) = Map.partitionWithKey (\path _ -> ".gm" `T.isSuffixOf` T.pack path) (Map.union now before)
  forM_ (Map.keys manuscripts) $ \path -> case (Map.lookup path before, Map.lookup path now) of
    (Nothing, Just text) -> opened client root path text
    (Just old, Just text) | old /= text -> notify client "textDocument/didChange" (J.object ["textDocument" J..= J.object ["uri" J..= uriOf (root </> path), "version" J..= (2 :: Int)], "contentChanges" J..= [J.object ["text" J..= TE.decodeUtf8 text]]])
    (Just _, Nothing) -> notify client "textDocument/didClose" (J.object ["textDocument" J..= J.object ["uri" J..= uriOf (root </> path)]])
    _ -> pure ()
  notify client "workspace/didChangeWatchedFiles" $
    J.object ["changes" J..= [J.object ["uri" J..= uriOf (root </> path), "type" J..= (2 :: Int)] | path <- Map.keys others, Map.lookup path before /= Map.lookup path now]]

opened :: Client -> FilePath -> FilePath -> BS.ByteString -> IO ()
opened client root path text =
  notify client "textDocument/didOpen" (J.object ["textDocument" J..= J.object ["uri" J..= uriOf (root </> path), "languageId" J..= ("golem" :: Text), "version" J..= (1 :: Int), "text" J..= TE.decodeUtf8 text]])

-- | The book of the files in a server whose client has every manuscript open and watches files.
inBook :: FilePath -> Sources -> (Client -> IO a) -> IO a
inBook root files act = do
  write root Map.empty files
  inServerWith (J.object ["workspace" J..= J.object ["didChangeWatchedFiles" J..= J.object ["dynamicRegistration" J..= True]]]) root $ \client -> do
    forM_ (Map.toList files) $ \(path, text) -> when (".gm" `T.isSuffixOf` T.pack path) (opened client root path text)
    act client

-- | The book with its font approved: the whole response.
request :: Client -> FilePath -> Maybe Text -> IO J.Value
request client root since = fontsAt root ["fonts/body.otf"] >>= askFor client root since

askFor :: Client -> FilePath -> Maybe Text -> [J.Value] -> IO J.Value
askFor client root since fonts =
  send client "golem/bookPdf" (J.object (["root" J..= uriOf root, "outputDir" J..= (root </> "book-out"), "approvedFonts" J..= fonts] <> ["since" J..= name | Just name <- [since]])) >>= answer client

-- | The four files of the answers.
outputs :: FilePath -> IO Sources
outputs root = do
  names <- listDirectory (root </> "book-out")
  Map.fromList <$> forM names (\name -> (name,) <$> BS.readFile (root </> "book-out" </> name))

-- | The files and the diagnostics of an answer are those that golem build gives of the same files.
sameAsBuild :: Client -> FilePath -> IO ()
sameAsBuild client root = do
  r <- request client root Nothing >>= built
  (code, _, err) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf", "--no-notices", "--source-map", "--format", "json"]) {cwd = Just root} ""
  assertEqual err ExitSuccess code
  names <- listDirectory (root </> "build/pdf")
  forM_ [("pdf", [n | n <- names, ".pdf" `T.isSuffixOf` T.pack n]), ("layoutMap", ["layout-map.json"]), ("pages", ["pages.json"]), ("pageValues", ["page-values.json"])] $ \(key, name) -> do
    given <- maybe (assertFailure (show r)) (BS.readFile . T.unpack) (textAt [key] r)
    expected <- mapM (BS.readFile . ((root </> "build/pdf") </>)) name
    assertBool (T.unpack key) ([given] == expected)
  case at ["diagnostics"] r of
    Just (J.Array ds) -> do
      assertBool "the book has diagnostics" (not (null ds))
      Just (J.Array ds) @?= J.decodeStrict (TE.encodeUtf8 (T.pack err))
    _ -> assertFailure (show r)
  removeDirectoryRecursive (root </> "build")

-- | The images of the pages of the answer, by their numbers.
render :: FilePath -> FilePath -> IO (Map Int BS.ByteString)
render shem root = withSystemTempDirectory "golem-book-images" $ \dir -> do
  (code, _, err) <- readCreateProcessWithExitCode (proc shem ["render", "--dpi", "72", "--format", "ppm", root </> "book-out/book.pdf", dir </> "pages"]) ""
  assertEqual err ExitSuccess code
  names <- listDirectory (dir </> "pages")
  Map.fromList <$> forM names (\name -> (read (filter isDigit name),) . sha256 <$> BS.readFile (dir </> "pages" </> name))

-- | The shem that the environment names, or the one on PATH. That of the visual regression test does not draw halftones.
shemTool :: IO (Maybe FilePath)
shemTool = lookupEnv "SHEM" >>= maybe (findExecutable "shem") (pure . Just)
