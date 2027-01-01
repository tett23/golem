{- | The PDFs kept outside build/ (root ADR 0800): what is kept, for how
long, and what a build that writes no PDF says of them. The names of the
tests have the numbers of the invariants of the ADR.
-}
module KeptPdfSpec (keptPdfTests) where

import Control.Exception (throw)
import Control.Monad (forM, forM_, replicateM, replicateM_, void)
import Data.ByteString qualified as BS
import Data.List (isPrefixOf, nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Driver.KeptPdf
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Manifest (pdfOutputName)
import Golem.Syntax
import Golem.TestSupport.Sfnt (patchTable)
import Support
import System.Directory (createDirectory, createDirectoryIfMissing, createDirectoryLink, doesDirectoryExist, doesFileExist, listDirectory, removeDirectoryRecursive, removeFile)
import System.FilePath (makeRelative, takeDirectory, takeExtension, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

keptPdfTests :: TestTree
keptPdfTests =
  testGroup
    "the PDFs kept outside build/ (root ADR 0800)"
    [ testCase "root ADR 0800 I4: of every order of six builds, at most three of prod and one of dev stay, and they are the newest" $
        forM_ (replicateM 6 [Dev, Prod]) $ \profiles -> do
          let kept = foldl (\old k -> let ids = k : old in filter (`notElem` supersededKept ids) ids) [] (zipWith KeptId [1 ..] profiles)
              newest n p = take n [k | k <- reverse (zipWith KeptId [1 ..] profiles), kiProfile k == p]
          length [() | KeptId _ Prod <- kept] @?= min 3 (length (filter (== Prod) profiles))
          sort (map kiNumber kept) @?= sort (map kiNumber (newest 3 Prod <> newest 1 Dev)),
      testCase "root ADR 0800: the newest of prod is shown, and that of dev when it is newer or alone" $ do
        shownKept [] @?= []
        shownKept [KeptId 1 Dev] @?= [KeptId 1 Dev]
        shownKept [KeptId 1 Dev, KeptId 2 Prod, KeptId 3 Prod] @?= [KeptId 3 Prod]
        shownKept [KeptId 4 Dev, KeptId 2 Prod, KeptId 3 Prod] @?= [KeptId 3 Prod, KeptId 4 Dev],
      testCase "root ADR 0800: the names of the folders" $ do
        map keptFolderName [KeptId 12 Prod, KeptId 13 Dev, KeptId 12345 Dev] @?= ["0012-prod", "0013-dev", "12345-dev"]
        map parseKeptFolderName ["0012-prod", "12345-dev"] @?= [Just (KeptId 12 Prod), Just (KeptId 12345 Dev)]
        map parseKeptFolderName ["12-prod", "0012-draft", "0012", ".new-1", "-012-dev", "0012-prod-old"] @?= replicate 6 Nothing,
      testCase "root ADR 0800: the message names the changed inputs, five of them and the number of the rest" $ do
        let shown n = keptMessage now [ShownKept Prod "p.pdf" (Just record) (map (T.pack . show) [1 .. n :: Int]) []]
        line 3 (shown 5) @?= "  その後に変わった入力: 1、2、3、4、5"
        line 3 (shown 6) @?= "  その後に変わった入力: 1、2、3、4、5、ほか 1 件"
        shown 1
          @?= T.intercalate
            "\n"
            [ "今回の PDF は書き出せませんでした。前に書き出せた PDF を残しています",
              "  p.pdf",
              "  prod、トンボ japanese、golem 1（aaaaaaaaa、今と同じ）",
              "  その後に変わった入力: 1",
              "  今の原稿の PDF ではありません。入稿に使うなら、全ページを見て確かめてください"
            ],
      testCase "root ADR 0800: without a changed input, the message says whether golem is what differs" $ do
        let shown was is = let m = keptMessage is [ShownKept Prod "p.pdf" (Just record {krGolem = was}) [] []] in (line 2 m, line 3 m)
            built = GolemBuild
        shown (bnGolem now) now @?= ("  prod、トンボ japanese、golem 1（aaaaaaaaa、今と同じ）", "  その後に変わった入力: なし")
        shown (built "1" (Just commitB)) now @?= ("  prod、トンボ japanese、golem 1（bbbbbbbbb、今は 1、aaaaaaaaa）", "  読んだ入力は同じで、golem だけが違います")
        shown (built "0" Nothing) now @?= ("  prod、トンボ japanese、golem 0（コミット不明、今は 1、aaaaaaaaa）", "  読んだ入力は同じで、golem だけが違います")
        shown (built "1" Nothing) now @?= ("  prod、トンボ japanese、golem 1（コミット不明、今と同じ golem かどうかは分かりません）", "  その後に変わった入力: なし")
        snd (shown (bnGolem now) now {bnGolem = built "1" Nothing}) @?= "  その後に変わった入力: なし"
        forM_ [now {bnProfile = Dev}, now {bnMarks = "none"}] $ \other ->
          snd (shown (built "0" Nothing) other) @?= "  読んだ入力は同じで、golem と、プロファイルかトンボの指定が違います",
      testCase "root ADR 0800: kept.json is read as it was written, and another version is not" $ do
        let bytes = BS.toStrict (encodeKeptRecord record)
        decodeKeptRecord bytes @?= Just record
        decodeKeptRecord (BS.toStrict (encodeKeptRecord record {krGolem = GolemBuild "1" Nothing})) @?= Just record {krGolem = GolemBuild "1" Nothing}
        assertBool "null" ("\"commit\":null" `BS.isInfixOf` BS.toStrict (encodeKeptRecord record {krGolem = GolemBuild "1" Nothing}))
        decodeKeptRecord (replaceIn "\"version\":1," "\"version\":2," bytes) @?= Nothing
        decodeKeptRecord "{" @?= Nothing,
      testCase "root ADR 0800: a file outside the project is recorded without its place" $ do
        map (`keptInput` "s") ["a.gm", "./fonts/x.otf"] @?= [InputPath "a.gm" "s", InputPath "fonts/x.otf" "s"]
        map (`keptInput` "s") ["/Library/Fonts/x.otf", "../shared/x.otf"] @?= replicate 2 (InputOutside "x.otf" "s"),
      testCase "root ADR 0800 I3: a build that fails without a kept PDF writes and says nothing of one" $
        inBook $ \dir -> do
          breakBook dir
          r <- buildIn dir Prod
          assertBool "an error" (hasErrors (brDiagnostics r))
          coded "G08157" r @?= []
          doesDirectoryExist (dir </> ".golem") >>= (@?= False),
      testCase "root ADR 0800 I1, I2, I5, A1: after a dev build, a prod build that fails removes build/pdf and names the PDF kept, which is that of the dev build" $
        inBook $ \dir -> do
          first <- buildIn dir Dev
          brDiagnostics first @?= []
          written <- filesUnder (dir </> "build/pdf")
          kept <- filesUnder (dir </> ".golem/kept-pdf/pdf/0001-dev")
          Map.delete "kept.json" kept @?= written
          before <- filesUnder (dir </> ".golem")
          breakBook dir
          r <- buildIn dir Prod
          doesDirectoryExist (dir </> "build/pdf") >>= (@?= False)
          path <- toldPath "dev" r
          bytes <- BS.readFile (dir </> path)
          [bytes] @?= [b | (name, b) <- Map.toList written, takeExtension name == ".pdf"]
          filesUnder (dir </> ".golem") >>= (@?= before)
          [notice'] <- pure (coded "G08157" r)
          diagSeverity notice' @?= Warning
          assertBool "in the message" (T.pack path `T.isInfixOf` diagMessage notice')
          lookup "dev-changed-inputs" (diagFacts notice') @?= Just (FactTexts ["a.gm"])
          last (sortDiagnostics (brDiagnostics r)) @?= notice',
      testCase "root ADR 0800 I2: kept.json has the target, the profile, the marks, the golem, the PDF and the files read" $
        inBook $ \dir -> do
          void (build (options dir Prod) {optMarks = WesternMarks, optGolemCommit = Just commitA, optSourceMap = True})
          names <- Map.keys <$> filesUnder (dir </> "build/pdf")
          Just r <- decodeKeptRecord <$> BS.readFile (dir </> ".golem/kept-pdf/pdf/0001-prod/kept.json")
          assertBool (show names) ("layout-map.json" `elem` names)
          (krTarget r, krProfile r, krMarks r, gbCommit (krGolem r)) @?= ("pdf", Prod, "western", Just commitA)
          assertBool (show r) (T.unpack (krPdfFile r) `elem` names)
          [path | InputPath path _ <- krInputs r] @?= sort ["a.gm", "fonts/body.otf", "fonts/latin.otf", "manifest.toml", "style.toml", "x.icc"]
          text <- TE.decodeUtf8 <$> BS.readFile (dir </> ".golem/kept-pdf/pdf/0001-prod/kept.json")
          assertBool "no absolute path" (not (T.pack dir `T.isInfixOf` text)),
      testCase "root ADR 0800 I2: without GOLEM_COMMIT the commit is null and the PDF is kept" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          json <- BS.readFile (dir </> ".golem/kept-pdf/pdf/0001-prod/kept.json")
          assertBool (show json) ("\"commit\":null" `BS.isInfixOf` json),
      testCase "root ADR 0800 I4: the fourth prod build removes the oldest of prod alone, and builds of dev leave prod as it is" $
        inBook $ \dir -> do
          forM_ [1 .. 3 :: Int] $ \n -> write dir n >> buildIn dir Prod
          keptIn dir "pdf" >>= (@?= ["0001-prod", "0002-prod", "0003-prod"])
          write dir 4 >> void (buildIn dir Prod)
          keptIn dir "pdf" >>= (@?= ["0002-prod", "0003-prod", "0004-prod"])
          prod <- filesUnder (dir </> ".golem/kept-pdf/pdf")
          forM_ [5 .. 14] $ \n -> write dir n >> buildIn dir Dev
          keptIn dir "pdf" >>= (@?= ["0002-prod", "0003-prod", "0004-prod", "0014-dev"])
          later <- filesUnder (dir </> ".golem/kept-pdf/pdf")
          Map.filterWithKey (\path _ -> not ("0014-dev" `isPrefixOf` path)) later @?= prod,
      testCase "root ADR 0800 I4: the same bytes are not kept twice, with a file of Finder there too" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          BS.writeFile (dir </> ".golem/kept-pdf/pdf/0001-prod/.DS_Store") "finder"
          replicateM_ 2 (buildIn dir Prod)
          keptIn dir "pdf" >>= (@?= ["0001-prod"]),
      testCase "root ADR 0800 I3: build/ has the same files whether PDFs are kept or not, and .gitignore keeps them out of Git" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          kept <- filesUnder (dir </> "build")
          BS.readFile (dir </> ".golem/kept-pdf/.gitignore") >>= (@?= "*\n")
          listDirectory (dir </> ".golem/kept-pdf") >>= (@?= [".gitignore", "pdf"]) . sort
          removeDirectoryRecursive (dir </> "build")
          removeDirectoryRecursive (dir </> ".golem")
          void (build (options dir Prod) {optKeptPdfs = NoKeptPdfs})
          filesUnder (dir </> "build") >>= (@?= kept)
          doesDirectoryExist (dir </> ".golem") >>= (@?= False),
      testCase "root ADR 0800 I1, I5: a named PDF that is written is kept, and one that is not has its earlier PDF named" $
        inBook $ \dir -> do
          BS.writeFile (dir </> "manifest.toml") (miniManifest <> "\n[pdf-outputs.a]\nfrom = \"pdf\"\n\n[pdf-outputs.b]\nfrom = \"pdf\"\n")
          let named = [TargetNamedPdf name | Just name <- map pdfOutputName ["a", "b"]]
              run = build (options dir Prod) {optTargets = Just named}
          first <- run
          filter isError (brDiagnostics first) @?= []
          keptIn dir "pdf-outputs/a" >>= (@?= ["0001-prod"])
          old <- filesUnder (dir </> ".golem/kept-pdf/pdf-outputs/b")
          write dir 2
          -- the folder of b is a file, which stops b alone
          removeDirectoryRecursive (dir </> "build/pdf-outputs/b")
          BS.writeFile (dir </> "build/pdf-outputs/b") "file"
          r <- run
          assertBool "b fails" (hasErrors (brDiagnostics r))
          keptIn dir "pdf-outputs/a" >>= (@?= ["0001-prod", "0002-prod"])
          filesUnder (dir </> ".golem/kept-pdf/pdf-outputs/b") >>= (@?= old)
          [d] <- pure (coded "G08157" r)
          lookup "target" (diagFacts d) @?= Just (FactText "pdf:b")
          assertBool (show d) ("pdf:b: 今回の" `T.isPrefixOf` diagMessage d && ".golem/kept-pdf/pdf-outputs/b/0001-prod/" `T.isInfixOf` diagMessage d),
      testCase "root ADR 0800 I1, I5: a font that cannot be embedded removes build/pdf, and the PDF kept stays" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          before <- filesUnder (dir </> ".golem")
          noto <- notoBytes
          BS.writeFile (dir </> "fonts/body.otf") (patchTable "OS/2" 8 "\0\2" noto)
          r <- buildIn dir Dev
          assertBool "G08004" (not (null (coded "G08004" r)))
          doesDirectoryExist (dir </> "build/pdf") >>= (@?= False)
          _ <- toldPath "prod" r
          filesUnder (dir </> ".golem") >>= (@?= before),
      testCase "root ADR 0800 I1, I5: with a manifest that cannot be read, the kept PDF is named" $
        forM_ [(`BS.writeFile` "chapters = ["), removeFile] $ \spoil ->
          inBook $ \dir -> do
            void (buildIn dir Prod)
            before <- filesUnder (dir </> ".golem")
            spoil (dir </> "manifest.toml")
            r <- buildIn dir Prod
            path <- toldPath "prod" r
            doesFileExist (dir </> path) >>= (@?= True)
            [d] <- pure (coded "G08157" r)
            fmap siPath (Map.lookup (spanFile (diagSpan d)) (brSources r)) @?= Just "manifest.toml"
            lookup "prod-changed-inputs" (diagFacts d) @?= Just (FactTexts ["manifest.toml"])
            filesUnder (dir </> ".golem") >>= (@?= before),
      testCase "root ADR 0800 I5: neither --no-notices nor a kept.json that cannot be read hides the path" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          BS.writeFile (dir </> ".golem/kept-pdf/pdf/0001-prod/kept.json") "{"
          breakBook dir
          r <- build (options dir Prod) {optNoNotices = True}
          _ <- toldPath "prod" r
          [d] <- pure (coded "G08157" r)
          assertBool (show d) ("kept.json を読めない" `T.isInfixOf` diagMessage d),
      testCase "root ADR 0800 I5: a build that failed before it began names the kept PDF" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          r <- tellOfKeptPdfs (options dir Prod) (BuildResult [diagnostic "G03420" Error (mkSpan (FileId 0) 0 0) "m"] Map.empty [])
          _ <- toldPath "prod" r
          assertBool "the other diagnostic keeps its place" (Map.notMember (FileId 0) (brSources r)),
      testCase "root ADR 0800 I6: links and files on the way are not followed, a warning says so, and the build succeeds" $
        forM_ [(link, folder) | link <- [True, False], folder <- [".golem", ".golem/kept-pdf", ".golem/kept-pdf/pdf"]] $ \(link, folder) ->
          inBook $ \dir -> do
            createDirectoryIfMissing True (takeDirectory (dir </> folder))
            createDirectory (dir </> "elsewhere")
            if link then createDirectoryLink (dir </> "elsewhere") (dir </> folder) else BS.writeFile (dir </> folder) "file"
            r <- buildIn dir Prod
            hasErrors (brDiagnostics r) @?= False
            assertBool "written" (not (null (brWritten r)))
            map diagSeverity (coded "G08158" r) @?= [Warning]
            listDirectory (dir </> "elsewhere") >>= (@?= [])
            breakBook dir
            buildIn dir Prod >>= (@?= []) . coded "G08157",
      testCase "root ADR 0800 I1, I6: a copy that fails in the middle leaves the earlier ones and nothing of its own" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          before <- filesUnder (dir </> ".golem")
          write dir 2
          void (build (options dir Prod) {optKeptPdfs = NoKeptPdfs})
          names <- Map.keys <$> filesUnder (dir </> "build/pdf")
          let source files = KeptSource "pdf" "pdf" now [dir </> "build/pdf" </> name | name <- files]
              failed run = do
                reason <- run
                assertBool "a reason" (isJust reason)
                filesUnder (dir </> ".golem") >>= (@?= before)
          failed (keepPdf dir (source (names <> ["gone.json"]) []))
          -- the disk is full after the PDF was written, before kept.json was
          failed (keepPdf dir (source names [("a.gm", throw (userError "No space left on device"))]))
          keepPdf dir (source names []) >>= (@?= Nothing)
          keptIn dir "pdf" >>= (@?= ["0001-prod", "0002-prod"]),
      testCase "root ADR 0800: what a build that was killed left of a copy is removed by the next one" $
        inBook $ \dir -> do
          writeFiles dir [(".golem/kept-pdf/pdf/.new-1/new/book.pdf", "half")]
          void (buildIn dir Prod)
          listDirectory (dir </> ".golem/kept-pdf/pdf") >>= (@?= ["0001-prod"]) . sort,
      testCase "root ADR 0800: --force-print, a trial, a check, the PDF for the screen and a build without output keep nothing" $
        inBook $ \dir -> do
          let kept act = act >> doesDirectoryExist (dir </> ".golem/kept-pdf")
          kept (build (options dir Prod) {optForcePrint = Set.fromList (take 1 forceCodes)}) >>= (@?= False)
          kept (build (options dir Dev) {optKeptPdfs = TellKeptPdfs}) >>= (@?= False)
          kept (build (options dir Dev) {optCheckOnly = True}) >>= (@?= False)
          kept (build (options dir Dev) {optTargets = Just [TargetPdfScreen]}) >>= (@?= False)
          kept (buildWithoutOutput (options dir Dev)) >>= (@?= False),
      testCase "root ADR 0800 I5: --force-print and a trial that fail name the kept PDF; --no-output does not" $
        inBook $ \dir -> do
          void (buildIn dir Prod)
          breakBook dir
          _ <- toldPath "prod" =<< build (options dir Prod) {optForcePrint = Set.fromList (take 1 forceCodes)}
          _ <- toldPath "prod" =<< build (options dir Dev) {optKeptPdfs = TellKeptPdfs}
          buildWithoutOutput (options dir Dev) >>= (@?= []) . coded "G08157"
          build (options dir Dev) {optTargets = Just [TargetText]} >>= (@?= []) . coded "G08157",
      testCase "root ADR 0800 I1, I5: a build whose fonts are approved keeps what it publishes, and one that is refused names the kept PDF" $
        inBook $ \dir -> withSystemTempDirectory "golem-kept-stage" $ \stage -> do
          let run reply name = do
                createDirectory (stage </> name)
                buildWithFontApprovalAndPublish (stage </> name) (\_ _ -> pure reply) (publish (stage </> name)) (options dir Prod)
              publish from _ r = pure . Right . ([],) . forM_ (brWritten r) $ \path -> do
                createDirectoryIfMissing True (takeDirectory (dir </> path))
                BS.readFile (from </> path) >>= BS.writeFile (dir </> path)
          r <- run True "a"
          filter isError (brDiagnostics r) @?= []
          written <- filesUnder (dir </> "build/pdf")
          kept <- filesUnder (dir </> ".golem/kept-pdf/pdf/0001-prod")
          Map.delete "kept.json" kept @?= written
          Just json <- pure (Map.lookup "kept.json" kept >>= decodeKeptRecord)
          assertBool (show json) ("fonts/body.otf" `elem` [path | InputPath path _ <- krInputs json])
          refused <- run False "b"
          assertBool "refused" (hasErrors (brDiagnostics refused))
          void (toldPath "prod" refused),
      testGroup
        "root ADR 0800: a file over its limit is refused by its size, and is not read to remember the inputs"
        [ testCase (T.unpack code <> ", " <> how) $
            inBook $ \dir -> withSystemTempDirectory "golem-kept-stage" $ \stage -> do
              let disk = diskFiles dir
                  files =
                    disk
                      { filesRead = \p -> if p == big then assertFailure "the large file was read" else filesRead disk p,
                        filesSize = \p -> if p == big then pure (2 ^ (40 :: Int)) else filesSize disk p
                      }
              BS.writeFile (dir </> big) "a"
              BS.appendFile (dir </> file) text
              r <- run stage (options dir Prod) {optFiles = files}
              nub (map diagCode (filter isError (brDiagnostics r))) @?= [DiagnosticCode code]
        | let big = "big.csv",
          (code, file, text) <-
            [ ("G02088", "a.gm", "\n@table big.csv\n"),
              ("E05105", "manifest.toml", "\n[functions.requires]\nfile = [\"big.csv\"]\n")
            ],
          (how, run) <-
            [ ("a build", const build),
              ("a build whose fonts are approved", \stage -> fmap fst . buildWithFontApproval stage (\_ _ -> pure True))
            ]
        ],
      testCase "root ADR 0800 I5: a file read from outside the project is named as not compared" $
        inBook $ \dir -> do
          let disk = diskFiles dir
              outside = dir </> "fonts/latin.otf"
              files = disk {filesResolve = \p -> if p == "fonts/latin.otf" then pure (Right outside) else filesResolve disk p}
          void (build (options dir Prod) {optFiles = files})
          breakBook dir
          r <- build (options dir Prod) {optFiles = files}
          [d] <- pure (coded "G08157" r)
          lookup "prod-outside-inputs" (diagFacts d) @?= Just (FactTexts ["latin.otf"])
          assertBool (show d) ("比べていない、プロジェクトの外の入力: latin.otf" `T.isInfixOf` diagMessage d)
    ]
  where
    commitA = T.replicate 40 "a"
    commitB = T.replicate 40 "b"
    now = BuildNow (GolemBuild "1" (Just commitA)) Prod "japanese"
    record = KeptRecord "pdf" Prod "japanese" (GolemBuild "1" (Just commitA)) "book.pdf" "00" [InputPath "a.gm" "01", InputOutside "x.otf" "02"]
    line n text = T.splitOn "\n" text !! n
    coded c r = [d | d <- brDiagnostics r, diagCode d == DiagnosticCode c]

    options dir profile = (defaultOptions dir) {optTargets = Just [TargetPdf], optProfile = profile, optKeptPdfs = KeepPdfs}
    buildIn dir profile = build (options dir profile)
    write dir n = BS.writeFile (dir </> "a.gm") (TE.encodeUtf8 ("本文" <> T.replicate n "あ" <> "AAAの文字。\n"))
    breakBook dir = BS.writeFile (dir </> "a.gm") "@no-such-command\n"

    -- the path of the one G08157, in its facts under the profile
    toldPath profile r = case coded "G08157" r of
      [d] | Just (FactText path) <- lookup (profile <> "-path") (diagFacts d) -> pure (T.unpack path)
      ds -> assertFailure (show ds)
    keptIn dir output = sort <$> listDirectory (dir </> ".golem/kept-pdf" </> output)

    -- every file under a folder, by its path from it
    filesUnder dir = Map.fromList <$> go dir
      where
        go folder = do
          names <- listDirectory folder
          concat
            <$> forM
              names
              ( \name -> do
                  directory <- doesDirectoryExist (folder </> name)
                  if directory then go (folder </> name) else (\bytes -> [(makeRelative dir (folder </> name), bytes)]) <$> BS.readFile (folder </> name)
              )

    inBook k = withSystemTempDirectory "golem-kept" $ \dir -> do
      noto <- notoBytes
      (sans, _) <- realLatinFonts
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      writeFiles
        dir
        [ ("manifest.toml", miniManifest),
          ("style.toml", horizontalStyle <> "\n[fonts.body]\nja = 'fonts/body.otf'\nlatin = 'fonts/latin.otf'\n\n[color]\nintent = \"x.icc\"\n"),
          ("a.gm", TE.encodeUtf8 "本文AAAの文字。\n"),
          ("x.icc", profile),
          ("fonts/body.otf", noto),
          ("fonts/latin.otf", sans)
        ]
      k dir
