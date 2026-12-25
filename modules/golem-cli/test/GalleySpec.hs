{- | golem build --galley (root ADR 0662): the galley set apart from the
final layout, its redlines in the right column. Each test runs golem as a
process in a project in a temporary directory, with the tickets of the
fixtures of golem-preflight: three open redlines on one line.
-}
module GalleySpec (galleyTests) where

import Control.Monad (forM_, when)
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KM
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.ByteString.Lazy qualified as BL
import Data.List (isInfixOf, nub, sort)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Numeric (showHex)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist, listDirectory, removePathForcibly)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose, hIsEOF)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), StdStream (CreatePipe), proc, readCreateProcessWithExitCode, waitForProcess, withCreateProcess)
import Test.Tasty
import Test.Tasty.HUnit

galleyTests :: TestTree
galleyTests =
  testGroup
    "golem build --galley (root ADR 0662)"
    [ testCase "root_adr0662_a1_help: the options are in the help, and each is refused without the one before it, as an unknown option is" $ withProject "" $ \root -> do
        (code, out, _) <- golemIn root ["build", "--help"]
        code @?= ExitSuccess
        mapM_
          (\l -> assertBool l (l `isInfixOf` out))
          [ "[--galley]",
            "[--show-redlines]",
            "[--galley-redlines FILE]",
            "[galley] を反映したゲラの PDF と対応表を build/galley に書く",
            "ゲラの欄外に未解決の赤字を載せる",
            "指定した JSON の赤字だけをゲラに載せる",
            "-h,--help"
          ]
        forM_
          [ ["--show-redlines"],
            ["--galley-redlines", "review.json"],
            ["--galley", "--galley-redlines", "review.json"],
            ["--show-redlines", "--galley-redlines", "review.json"],
            ["--galley", "--target", "pdf"],
            ["--galley", "--source-map"],
            ["--galley", "--show-redlines", "--galley-redlines"],
            ["--galley", "--unknown"]
          ]
          $ \args -> do
            (c, o, err) <- golemIn root ("build" : args)
            assertBool (show args <> err) (c == ExitFailure 2 && o == "" && err /= "")
        doesDirectoryExist (root </> "build") >>= (@?= False),
      testCase "root_adr0662_a1_isolation: the galley goes to build/galley with its map, and the final PDF stays byte for byte" $ withProject "" $ \root -> do
        build root []
        final <- BS.readFile (root </> "build/pdf/" <> pdfName)
        build root ["--galley", "--show-redlines"]
        BS.readFile (root </> "build/pdf/" <> pdfName) >>= (@?= final)
        listDirectory (root </> "build/galley") >>= (@?= ["layout-map.json", pdfName]) . sort
        m <- layoutMap root
        lookupText "mode" m @?= Just "galley"
        -- three redlines on one line fit the column: no page at the end
        length (pagesOf m) @?= length (bodyPages m)
        assertBool "the inputs name the tickets" (any ("redlines:.golem/redlines/" `T.isPrefixOf`) (inputNames m)),
      testCase "root_adr0662_a1_isolation: no [galley] and every bundled value written give the same galley, and a size of the galley leaves the final PDF alone" $ do
        plain <- withProject "" $ \root -> build root ["--galley"] >> BS.readFile (root </> "build/galley/" <> pdfName)
        written <- withProject bundled $ \root -> build root ["--galley"] >> BS.readFile (root </> "build/galley/" <> pdfName)
        written @?= plain
        (finalPlain, galleyPlain) <- withProject "" $ \root -> do
          build root []
          build root ["--galley"]
          (,) <$> BS.readFile (root </> "build/pdf/" <> pdfName) <*> BS.readFile (root </> "build/galley/" <> pdfName)
        (finalBig, galleyBig) <- withProject "[galley]\nfont-size-pt = 14\nline-height-pt = 22\n" $ \root -> do
          build root []
          build root ["--galley"]
          (,) <$> BS.readFile (root </> "build/pdf/" <> pdfName) <*> BS.readFile (root </> "build/galley/" <> pdfName)
        finalBig @?= finalPlain
        assertBool "the galley changed" (galleyBig /= galleyPlain),
      testCase "root_adr0662_i1_margin: the redlines change neither the pages nor the rectangles of the body, and those that do not fit go to pages at the end" $ withProject "" $ \root -> do
        build root ["--galley"]
        none <- layoutMap root
        build root ["--galley", "--show-redlines"]
        three <- layoutMap root
        bodyRuns three @?= bodyRuns none
        length (pagesOf three) @?= length (pagesOf none)
        -- forty long redlines on one line overflow the column
        writeSnapshot root [ticket (T.pack ("rl-" <> show i)) 31 40 (T.replicate 200 "長") | i <- [1 .. 40 :: Int]]
        build root ["--galley", "--show-redlines", "--galley-redlines", "review.json"]
        many <- layoutMap root
        bodyRuns many @?= bodyRuns none
        assertBool "pages of redlines at the end" (length (pagesOf many) > length (pagesOf none)),
      testCase "root_adr0662_i2_redlines: the tickets of .golem/redlines/ and the same redlines in a snapshot give the same PDF" $ withProject "" $ \root -> do
        build root ["--galley", "--show-redlines"]
        fromDirectory <- BS.readFile (root </> "build/galley/" <> pdfName)
        writeSnapshot
          root
          [ ticket "rl-01937a2b-0000-7000-8000-000000000001" 31 40 "提案（表記）「始めて」→「初めて」",
            ticket "rl-01937a2b-0000-7000-8000-000000000002" 40 46 "コメント（確認）",
            ticket "rl-01937a2b-0000-7000-8000-000000000003" 64 70 "疑問（質問の本文）"
          ]
        build root ["--galley", "--show-redlines", "--galley-redlines", "review.json"]
        BS.readFile (root </> "build/galley/" <> pdfName) >>= (@?= fromDirectory),
      testCase "root_adr0662_i2_redlines: a snapshot of another manuscript, a duplicate ID, a range outside or a redline off the body stops the galley with the ID" $ withProject "" $ \root -> do
        let refusedWith tickets files expected = do
              writeSnapshotWith root files tickets
              (c, _, err) <- golemIn root ["build", "--galley", "--show-redlines", "--galley-redlines", "review.json"]
              assertBool err (c == ExitFailure 1 && "G07169" `isInfixOf` err && all (`isInfixOf` err) expected)
        digest <- manuscriptDigest root
        refusedWith [ticket "x" 0 1 "a"] [("chapters/02.gm", T.replicate 64 "0")] ["chapters/02.gm"]
        refusedWith [ticket "d" 0 1 "a", ticket "d" 2 3 "b"] [("chapters/02.gm", digest)] ["d"]
        refusedWith [ticket "far" 0 9999 "a"] [("chapters/02.gm", digest)] ["far"]
        -- the heading mark # is not drawn
        refusedWith [ticket "mark" 0 1 "a"] [("chapters/02.gm", digest)] ["mark"]
        doesFileExist (root </> "build/galley/" <> pdfName) >>= (@?= False),
      testCase "root_adr0662_i2_cache: a galley after an edit is the galley of a fresh project of the edit" $ do
        let edited = "# 第二章\n\n吾輩はここで始めて人間というものを見た。\n\nもう一つの段落。\n"
        again <- withProject "" $ \root -> do
          build root ["--galley"]
          BS.writeFile (root </> "chapters/02.gm") (TE.encodeUtf8 edited)
          build root ["--galley"]
          BS.readFile (root </> "build/galley/" <> pdfName)
        fresh <- withProject "" $ \root -> do
          BS.writeFile (root </> "chapters/02.gm") (TE.encodeUtf8 edited)
          build root ["--galley"]
          BS.readFile (root </> "build/galley/" <> pdfName)
        again @?= fresh,
      testCase "root_adr0662_i2_cache: multi-chapter cache writes .golem/cache/galley and matches a fresh build byte for byte after chapter edit and style change" $ do
        let ch1 = "# 第一章\n\n吾輩は猫である。\n"
            ch2Before = "# 第二章\n\n名前はまだ無い。\n"
            ch2After = "# 第二章\n\n名前はまだ無い。どこで生れたかとんと見当がつかぬ。\n\n" <> T.replicate 40 "吾輩はここで始めて人間というものを見た。\n\n"
            ch3 = "# 第三章\n\n何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。\n"
            setupMulti act = withProject "" $ \root -> do
              BS.writeFile (root </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["chapters/01.gm", "chapters/02.gm", "chapters/03.gm"]}))
              BS.writeFile (root </> "chapters/01.gm") (TE.encodeUtf8 ch1)
              BS.writeFile (root </> "chapters/02.gm") (TE.encodeUtf8 ch2Before)
              BS.writeFile (root </> "chapters/03.gm") (TE.encodeUtf8 ch3)
              act root
            outputs root = (,) <$> BS.readFile (root </> "build/galley/" <> pdfName) <*> BS.readFile (root </> "build/galley/layout-map.json")
        cached <- setupMulti $ \root -> do
          build root ["--galley"]
          forM_ ["eval", "flow", "paginate"] $ \sub -> do
            let dir = root </> ".golem/cache/galley" </> sub
            doesDirectoryExist dir >>= assertBool ("galley cache subdirectory exists: " <> sub)
            entries <- listDirectory dir
            assertBool ("galley cache subdirectory non-empty: " <> sub) (not (null entries))
          BS.writeFile (root </> "chapters/02.gm") (TE.encodeUtf8 ch2After)
          build root ["--galley"]
          styleOrig <- BS.readFile (root </> "style.toml")
          BS.writeFile (root </> "style.toml") (styleOrig <> "\n[galley]\nfont-size-pt = 12\n")
          build root ["--galley"]
          outputs root
        fresh <- setupMulti $ \root -> do
          BS.writeFile (root </> "chapters/02.gm") (TE.encodeUtf8 ch2After)
          styleOrig <- BS.readFile (root </> "style.toml")
          BS.writeFile (root </> "style.toml") (styleOrig <> "\n[galley]\nfont-size-pt = 12\n")
          build root ["--galley"]
          outputs root
        cached @?= fresh,
      testCase "root ADR 0810 I8: the galley of the cache tells the nodes at one place apart, as a fresh one does" $ do
        let first = "# 目次\n\n@toc depth=2\n"
            twice = "# 章\n\n猫[index reading=ねこ: 猫]である[note: 脚注[index reading=い: 犬]。]。\n\n@page-break\n\n犬[index reading=いぬ: 犬]である[note: 二つめ。]。\n"
            chapters = [("chapters/01.gm", first), ("chapters/02.gm", twice), ("chapters/03.gm", "@index\n")]
            project act = withProject "" $ \root -> do
              BS.writeFile (root </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["chapters/01.gm", "chapters/02.gm", "chapters/02.gm", "chapters/03.gm"]}))
              forM_ chapters $ \(p, t) -> BS.writeFile (root </> p) (TE.encodeUtf8 t)
              act root
            edit root = BS.writeFile (root </> "chapters/01.gm") (TE.encodeUtf8 (first <> "\n一行を足す。\n"))
            outputs root = (,) <$> BS.readFile (root </> "build/galley/" <> pdfName) <*> BS.readFile (root </> "build/galley/layout-map.json")
        cached <- project $ \root -> build root ["--galley"] >> edit root >> build root ["--galley"] >> outputs root
        fresh <- project $ \root -> edit root >> build root ["--galley"] >> outputs root
        cached @?= fresh,
      testCase "root ADR 0792 I1, I2: a galley of the kept evaluation draws the plates and the overprint of a drawing as a fresh one" $ do
        let setup act = withProject "\n[[plate]]\nname = \"Leaf\"\nrole = \"spot\"\ncmyk = [39321, 0, 58982, 0]\n[color.swatches]\nleaf = { plates = { Leaf = 32768 }, overprint-fill = true }\nink = { cmyk = [0, 0, 0, 100], overprint-stroke = true, overprint-mode = 1 }\n" $ \root -> do
              BS.writeFile (root </> "f.emet") "import golem::layout::*\nimport golem::types::*\n@block\npub fig :: Drawing\nfig = drawing 90 40 \"fig\" [path (Just (solidFill :leaf)) (Just (stroke :ink 1)) [moveTo 0 0, lineTo 30 0, lineTo 0 30, closePath]]\n"
              BS.writeFile (root </> "chapters/02.gm") (TE.encodeUtf8 "@import f.emet * as f\n\n# 第二章\n\n名前はまだ無い。\n\n@f.fig\n")
              act root
            galley root = build root ["--galley"] >> BS.readFile (root </> "build/galley/" <> pdfName)
        fresh <- setup galley
        assertBool "the plate of the drawing" ("/Separation /Leaf" `BS.isInfixOf` fresh)
        again <- setup $ \root -> do
          _ <- galley root
          listDirectory (root </> ".golem/cache/galley/eval") >>= assertBool "an evaluation kept" . not . null
          -- the lines and the pages are set again, from the evaluation kept
          mapM_ (\sub -> removePathForcibly (root </> ".golem/cache/galley" </> sub)) ["flow", "paginate"]
          galley root
        again @?= fresh,
      testCase "root ADR 0591, root ADR 0662: --galley --font-approval without --staging-dir exits with 2" $ withProject "" $ \root -> do
        forM_ [["--galley", "--font-approval"], ["--galley", "--staging-dir", "staging"]] $ \args -> do
          (c, out, err) <- golemIn root ("build" : args)
          assertBool (show (args, c, out, err)) (c == ExitFailure 2 && out == "" && err /= "")
        doesDirectoryExist (root </> "build") >>= (@?= False),
      galleyApprovalCase "root ADR 0591, root ADR 0662: --galley --font-approval --staging-dir emits pdf font-plan and writes only to stage" "" [] Approve Nothing,
      galleyApprovalCase "root ADR 0591, root ADR 0662: --galley --font-approval --staging-dir writes nothing when rejected" "" [] Reject Nothing,
      galleyApprovalCase "root ADR 0591, root ADR 0662: --galley --font-approval --staging-dir writes nothing when a font changes while waiting" "" [] Approve (Just "fonts/latin.otf"),
      galleyApprovalCase "root_adr0777_i5_external_approval: with check = ktav, the approval of the caller alone lets the galley be written" ktavCheck missingKtav Approve Nothing,
      galleyApprovalCase "root_adr0777_i5_external_approval: with check = ktav, the refusal of the caller alone stops the galley" ktavCheck missingKtav Reject Nothing
    ]
  where
    ktavCheck = "\n[font-licenses]\ncheck = \"ktav\"\n"
    -- a call of it would stop the build
    missingKtav = ["--ktav", "missing-ktav"]

data GalleyApprovalReply = Approve | Reject
  deriving stock (Eq)

-- | A galley with the reply of the caller, with more of manifest.toml and more options.
galleyApprovalCase :: String -> BS.ByteString -> [String] -> GalleyApprovalReply -> Maybe FilePath -> TestTree
galleyApprovalCase name manifest options reply replacement = testCase name $ withProject "" $ \root ->
  withSystemTempDirectory "golem-galley-stage" $ \stage -> do
    BS.appendFile (root </> "manifest.toml") manifest
    let command =
          (proc "golem" (["build", "--galley", "--show-redlines", "--font-approval", "--staging-dir", stage, "--format", "json"] <> options))
            { cwd = Just root,
              std_in = CreatePipe,
              std_out = CreatePipe,
              std_err = CreatePipe
            }
    withCreateProcess command $ \inputHandle outputHandle errorsHandle process -> case (inputHandle, outputHandle, errorsHandle) of
      (Just stdin, Just stdout, Just stderr) -> do
        empty <- hIsEOF stdout
        when empty $ BS.hGetContents stderr >>= assertFailure . show
        raw <- B8.hGetLine stdout
        (kind, plan, targets, fonts) <- either assertFailure pure $ Aeson.eitherDecodeStrict' raw >>= parseEither parsePlan
        kind @?= ("font-plan" :: Text)
        targets @?= (["pdf"] :: [Text])
        assertBool "galley font-plan is non-empty" (not (null fonts))
        forM_ fonts $ \(target, path, usage) -> do
          target @?= ("pdf" :: Text)
          usage @?= ("pdf-subset" :: Text)
          assertBool path (path `elem` ["fonts/latin.otf", "fonts/ja.otf"])
        listDirectory stage >>= (@?= [])
        doesDirectoryExist (root </> "build") >>= (@?= False)
        forM_ replacement $ \path -> BS.writeFile (root </> path) "replacement"
        BL.hPutStr stdin (Aeson.encode (Aeson.object ["type" Aeson..= ("font-approval" :: Text), "version" Aeson..= (1 :: Int), "planId" Aeson..= plan, "approved" Aeson..= (reply == Approve)]) <> "\n")
        hClose stdin
        out <- BS.hGetContents stdout
        errors <- BS.hGetContents stderr
        exit <- waitForProcess process
        doesDirectoryExist (root </> "build") >>= (@?= False)
        if reply == Approve && isNothing replacement
          then do
            assertEqual (show errors) ExitSuccess exit
            (complete, confirmedPlan, written) <- either assertFailure pure $ Aeson.eitherDecodeStrict' out >>= parseEither parseComplete
            complete @?= ("build-complete" :: Text)
            confirmedPlan @?= plan
            sort written @?= sort ["build/galley/layout-map.json", "build/galley/" <> T.pack pdfName]
            listDirectory (stage </> "build/galley") >>= (@?= ["layout-map.json", pdfName]) . sort
            stagedMap <- BS.readFile (stage </> "build/galley/layout-map.json") >>= maybe (assertFailure "staged layout-map.json") pure . Aeson.decodeStrict'
            lookupText "mode" stagedMap @?= Just "galley"
          else do
            assertBool (show (exit, out, errors)) (exit /= ExitSuccess && BS.null out)
            listDirectory stage >>= (@?= [])
      _ -> assertFailure "approval transport pipes were not created"
  where
    parsePlan :: Value -> Parser (Text, Text, [Text], [(Text, FilePath, Text)])
    parsePlan = Aeson.withObject "font-plan" $ \o ->
      (,,,) <$> o Aeson..: "type" <*> o Aeson..: "planId" <*> o Aeson..: "targets" <*> (o Aeson..: "fonts" >>= mapM parseFont)
    parseComplete :: Value -> Parser (Text, Text, [Text])
    parseComplete = Aeson.withObject "build-complete" $ \o ->
      (,,) <$> o Aeson..: "type" <*> o Aeson..: "planId" <*> o Aeson..: "files"
    parseFont :: Value -> Parser (Text, FilePath, Text)
    parseFont = Aeson.withObject "planned font" $ \o ->
      (,,) <$> o Aeson..: "target" <*> o Aeson..: "path" <*> o Aeson..: "use"

-- | The PDF of the book of the test manifest.
pdfName :: FilePath
pdfName = "urn-uuid-11111111-2222-4333-8444-555555555555.pdf"

-- | The bundled values, all written.
bundled :: Text
bundled = "[galley]\npaper = \"A4\"\nwriting-mode = \"horizontal\"\ncolumns = 1\nfont-size-pt = 11\nline-height-pt = 18\nmargin-mm = [20, 20, 20, 20]\nredline-width-mm = 40\nredline-gap-mm = 5\n"

-- | A project of chapters/02.gm and the open tickets of the fixture, with more of style.toml.
withProject :: Text -> (FilePath -> IO a) -> IO a
withProject more act = withSystemTempDirectory "golem-galley" $ \root -> do
  latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  let fixture = "../golem-preflight/test/fixtures/redlines/open-kinds"
      write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      style =
        "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"15pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n\n"
  write "fonts/latin.otf" latin
  write "fonts/ja.otf" ja
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["chapters/02.gm"]}))
  write "style.toml" (TE.encodeUtf8 (style <> more))
  BS.readFile (fixture </> "chapters/02.gm") >>= write "chapters/02.gm"
  tickets <- listDirectory (fixture </> ".golem/redlines")
  forM_ tickets $ \t -> BS.readFile (fixture </> ".golem/redlines" </> t) >>= write (".golem/redlines" </> t)
  act root

-- | golem in a directory: the exit code, stdout and stderr.
golemIn :: FilePath -> [String] -> IO (ExitCode, String, String)
golemIn dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""

-- | golem build with the arguments, which must succeed.
build :: FilePath -> [String] -> IO ()
build root args = do
  (c, _, err) <- golemIn root ("build" : args)
  assertEqual err ExitSuccess c

manuscriptDigest :: FilePath -> IO Text
manuscriptDigest root = T.pack . concatMap (\w -> let s = showHex w "" in if length s == 1 then '0' : s else s) . BS.unpack . sha256 <$> BS.readFile (root </> "chapters/02.gm")

-- | A ticket of the snapshot by the editor of the fixture.
ticket :: Text -> Int -> Int -> Text -> Value
ticket i s e t =
  Object
    ( KM.fromList
        [ ("id", String i),
          ("file", String "chapters/02.gm"),
          ("start", Number (fromIntegral s)),
          ("end", Number (fromIntegral e)),
          ("author", String "編集者の名前"),
          ("created_at", String "2026-12-01T10:00:00+09:00"),
          ("text", String t)
        ]
    )

writeSnapshot :: FilePath -> [Value] -> IO ()
writeSnapshot root ts = manuscriptDigest root >>= \d -> writeSnapshotWith root [("chapters/02.gm", d)] ts

writeSnapshotWith :: FilePath -> [(Text, Text)] -> [Value] -> IO ()
writeSnapshotWith root files ts =
  BL.writeFile (root </> "review.json") . Aeson.encode . Object $
    KM.fromList [("version", Number 1), ("files", Object (KM.fromList [(Key.fromText k, String v) | (k, v) <- files])), ("tickets", Aeson.toJSON ts)]

layoutMap :: FilePath -> IO Value
layoutMap root = BS.readFile (root </> "build/galley/layout-map.json") >>= maybe (assertFailure "layout-map.json") pure . Aeson.decodeStrict'

lookupText :: Text -> Value -> Maybe Text
lookupText k = \case
  Object o | Just (String t) <- KM.lookup (Key.fromText k) o -> Just t
  _ -> Nothing

arrayOf :: Text -> Value -> [Value]
arrayOf k = \case
  Object o | Just a <- KM.lookup (Key.fromText k) o, Aeson.Success xs <- Aeson.fromJSON a -> xs
  _ -> []

pagesOf :: Value -> [Value]
pagesOf = arrayOf "pages"

inputNames :: Value -> [Text]
inputNames m = [t | i <- arrayOf "inputs" m, Just t <- [lookupText "name" i]]

-- | The runs of the body: their pages, rectangles and sources.
bodyRuns :: Value -> [Value]
bodyRuns m = [Object (KM.filterWithKey (\k _ -> k `elem` ["page", "rect", "sources", "column"]) o) | r@(Object o) <- arrayOf "runs" m, lookupText "role" r == Just "body"]

-- | The pages with a run of the body.
bodyPages :: Value -> [Value]
bodyPages m = nub [p | Object o <- bodyRuns m, Just p <- [KM.lookup "page" o]]
