{- | Editions (root ADR 0848): a publication file with manifest and output
sets another book of the same manuscripts in folders of its own. The
commands are run as they are, on a small vertical book in B6 and its 105 mm
x 148 mm edition with one more sheet.
-}
module EditionsSpec (editionsTests) where

import Control.Monad (forM, forM_, unless, when)
import Data.Aeson (Value (..), eitherDecodeStrict', object, (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import System.Directory
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

editionsTests :: TestTree
editionsTests =
  testGroup
    "editions (root ADR 0848)"
    [ legacyTests,
      isolationTests,
      lockTests,
      equivalenceTests,
      noticeTests,
      cacheTests,
      positionTests,
      acceptanceTests,
      checkTests,
      helpTests
    ]

legacyTests :: TestTree
legacyTests =
  testGroup
    "root_adr0848_i1_legacy"
    [ testCase "without a publication, and with one of style alone, the outputs, the kept PDFs and the lock stay where they were" $ inBook $ \dir -> do
        write dir "editions/style-only.toml" (publication "style = \"editions/bunko-style.toml\"\n")
        built dir ["--target", "pdf", "--target", "epub"] >>= (@?= [])
        listDirectory (dir </> "build") >>= (@?= ["epub", "pdf"]) . sort
        plain <- treeOf (dir </> "build")
        built dir ["--target", "pdf", "--target", "epub", "--publication", "editions/style-only.toml"] >>= (@?= [])
        listDirectory (dir </> "build") >>= (@?= ["epub", "pdf"]) . sort
        styled <- treeOf (dir </> "build")
        Map.keys styled @?= Map.keys plain
        assertBool "the style is another" (styled /= plain)
        listDirectory (dir </> ".golem/kept-pdf") >>= (@?= [".gitignore", "pdf"]) . sort
        listDirectory (dir </> "editions") >>= (@?= ["publication.lock.json"]) . filter ("lock.json" `isSuffixOf`)
        lock <- readText dir "editions/publication.lock.json"
        assertBool "no key of an edition" (not (any (`T.isInfixOf` lock) ["\"manifest\"", "\"output\"", "manifest.toml"]))
    ]

isolationTests :: TestTree
isolationTests =
  testGroup
    "root_adr0848_i2_i3_isolation"
    [ testCase "whatever changes in the files of the edition alone, the outputs outside its folder stay byte for byte" $ inBook $ \dir -> do
        _ <- built dir ["--target", "pdf", "--target", "epub"]
        before <- treeOf (dir </> "build")
        let changes =
              [ ("nothing", pure ()),
                ("the commentary", append dir "essay.gm" "\n足した段落である。\n"),
                ("the style", edit dir "editions/bunko-style.toml" "lines = 7" "lines = 6"),
                ("a copied chapter", copyFile (dir </> "two.gm") (dir </> "two-bunko.gm") >> append dir "two-bunko.gm" "\n文庫の段落である。\n" >> edit dir "editions/bunko-manifest.toml" "\"two.gm\"" "\"two-bunko.gm\""),
                ("an undefined label", append dir "essay.gm" "\n[ref-page no-such]\n"),
                ("a manifest that is not TOML", write dir "editions/bunko-manifest.toml" "chapters = [\n")
              ]
        forM_ changes $ \(what, change) -> do
          change
          unlock dir
          (code, _) <- golemJson dir (["build", "--target", "pdf", "--target", "epub"] <> bunko)
          when (what `elem` ["an undefined label", "a manifest that is not TOML" :: String]) (code @?= ExitFailure 1)
          after <- treeOf (dir </> "build")
          assertEqual what before (Map.filterWithKey (\p _ -> not ("editions/bunko/" `isPrefixOf` p)) after)
        _ <- built dir ["--target", "pdf", "--target", "epub"]
        again <- treeOf (dir </> "build")
        Map.filterWithKey (\p _ -> not ("editions/" `isPrefixOf` p)) again @?= before,
      testCase "what cannot be an edition is G03420 and writes nothing" $ inBook $ \dir -> do
        write dir "editions/manifest.toml" "chapters = []\n"
        forM_
          [ "manifest = \"editions/bunko-manifest.toml\"\n",
            "output = \"con\"\n",
            "output = \"\"\n",
            "output = \"Bunko\"\n",
            "output = 1\n",
            "manifest = \"editions/manifest.toml\"\noutput = \"bunko\"\n"
          ]
          $ \keys -> do
            write dir "editions/bunko.toml" (publication keys)
            (code, ds) <- golemJson dir (["build", "--target", "pdf"] <> bunko)
            (code, codesOf ds) @?= (ExitFailure 1, ["G03420"])
            doesDirectoryExist (dir </> "build") >>= (@?= False)
            listDirectory (dir </> "editions") >>= (@?= []) . filter ("lock.json" `isSuffixOf`),
      testCase "two publication files with one output: the later is refused with both paths, and the outputs of the first stay" $ inBook $ \dir -> do
        _ <- built dir (["--target", "pdf"] <> bunko)
        before <- treeOf (dir </> "build")
        copyFile (dir </> "editions/bunko.toml") (dir </> "editions/kdp.toml")
        forM_ [["build", "--target", "pdf"], ["build", "--galley"]] $ \args -> do
          (code, ds) <- golemJson dir (args <> ["--publication", "editions/kdp.toml"])
          (code, codesOf ds) @?= (ExitFailure 1, ["G03443"])
          forM_ ["editions/bunko.toml", "editions/kdp.toml"] $ \p -> assertBool (T.unpack p) (all ((p `T.isInfixOf`) . dMessage) ds)
          treeOf (dir </> "build") >>= (@?= before)
        -- the folder removed, the name is free
        removeDirectoryRecursive (dir </> "build/editions/bunko")
        built dir ["--target", "pdf", "--publication", "editions/kdp.toml"] >>= (@?= expectedNotices),
      testCase "a build of the edition with --force-print that fails leaves build/pdf-forced of the book" $ inBook $ \dir -> do
        write dir "build/pdf-forced/kept.pdf" "the book"
        write dir "build/editions/bunko/pdf-forced/old.pdf" "the edition"
        write dir "editions/bunko-manifest.toml" "chapters = [\n"
        (code, _) <- golemJson dir (["build", "--target", "pdf", "--force-print", "G08134"] <> bunko)
        code @?= ExitFailure 1
        readText dir "build/pdf-forced/kept.pdf" >>= (@?= "the book")
        doesPathExist (dir </> "build/editions/bunko/pdf-forced/old.pdf") >>= (@?= False),
      testCase "the galley and the kept PDFs of an edition have folders of their own" $ inBook $ \dir -> do
        _ <- built dir ["--target", "pdf"]
        _ <- built dir (["--target", "pdf"] <> bunko)
        _ <- built dir (["--galley"] <> bunko)
        listDirectory (dir </> "build/editions/bunko") >>= (@?= ["edition.json", "galley", "pdf"]) . sort
        listDirectory (dir </> "build") >>= (@?= ["editions", "pdf"]) . sort
        listDirectory (dir </> ".golem/kept-pdf/pdf") >>= (@?= 1) . length
        listDirectory (dir </> ".golem/kept-pdf/editions/bunko/pdf") >>= (@?= 1) . length
    ]

lockTests :: TestTree
lockTests =
  testGroup
    "root_adr0848_i4_lock"
    [ testCase "two editions in one folder, built in turn, each with its lock; the manifest is one of the fixed inputs" $ inBook $ \dir -> do
        edited <- T.replace "output = \"bunko\"" "output = \"kdp\"" <$> readText dir "editions/bunko.toml"
        write dir "editions/kdp.toml" edited
        forM_ [bunko, kdp, bunko, kdp] $ \args -> built dir (["--target", "pdf"] <> args) >>= (@?= expectedNotices)
        locks dir >>= (@?= ["bunko.edition.lock.json", "kdp.edition.lock.json"])
        lock <- readText dir "editions/bunko.edition.lock.json"
        assertBool (T.unpack lock) ("editions/bunko-manifest.toml" `T.isInfixOf` lock)
        append dir "editions/bunko-manifest.toml" "\n"
        (code, ds) <- golemJson dir (["build", "--target", "pdf"] <> bunko)
        -- the PDF kept from the build before is told too (root ADR 0800)
        (code, codesOf ds) @?= (ExitFailure 1, ["G03423", "G08157"])
        assertBool "the name of the lock" (all (("bunko.edition.lock.json" `T.isInfixOf`) . dMessage) [d | d <- ds, dCode d == "G03423"]),
      testCase "publication.toml with output beside one without: two locks" $ inBook $ \dir -> do
        readText dir "editions/bunko.toml" >>= write dir "editions/publication.toml"
        write dir "editions/style-only.toml" (publication "style = \"editions/bunko-style.toml\"\n")
        forM_ ["editions/publication.toml", "editions/style-only.toml", "editions/publication.toml"] $ \p -> do
          (code, _) <- golemJson dir ["build", "--target", "pdf", "--publication", p]
          code @?= ExitSuccess
        locks dir >>= (@?= ["publication.edition.lock.json", "publication.lock.json"])
    ]
  where
    kdp = ["--publication", "editions/kdp.toml"]
    locks dir = sort . filter ("lock.json" `isSuffixOf`) <$> listDirectory (dir </> "editions")

equivalenceTests :: TestTree
equivalenceTests =
  testGroup
    "root_adr0848_i5_i6_equivalence"
    [ testCase "the outputs are those of a project with the chosen files as manifest.toml and style.toml" $ inBook $ \dir -> inBook $ \copy -> do
        let targets = concat [["--target", t] | t <- ["pdf", "epub", "html", "text", "markdown"]]
        _ <- built dir (targets <> bunko)
        renameFile (copy </> "editions/bunko-manifest.toml") (copy </> "manifest.toml")
        renameFile (copy </> "editions/bunko-style.toml") (copy </> "style.toml")
        _ <- built copy targets
        edition <- treeOf (dir </> "build/editions/bunko")
        alone <- treeOf (copy </> "build")
        Map.keys (Map.delete "edition.json" edition) @?= Map.keys alone
        [p | (p, bytes) <- Map.toList alone, (withoutInstance <$> Map.lookup p edition) /= Just (withoutInstance bytes)] @?= [],
      testCase "with a trim written over the style too" $ inBook $ \dir -> inBook $ \copy -> do
        edit dir "editions/bunko.toml" "output =" "trim = { width = \"110mm\", height = \"150mm\" }\noutput ="
        _ <- built dir (["--target", "pdf"] <> bunko)
        renameFile (copy </> "editions/bunko-manifest.toml") (copy </> "manifest.toml")
        renameFile (copy </> "editions/bunko-style.toml") (copy </> "style.toml")
        edit copy "style.toml" "width = \"105mm\", height = \"148mm\"" "width = \"110mm\", height = \"150mm\""
        _ <- built copy ["--target", "pdf"]
        edition <- treeOf (dir </> "build/editions/bunko/pdf")
        alone <- treeOf (copy </> "build/pdf")
        Map.map withoutInstance edition @?= Map.map withoutInstance alone,
      testCase "a sheet of both that refers to a label of a sheet of the book alone stops the edition" $ inBook $ \dir -> do
        edit dir "manifest.toml" "\"two.gm\"," "\"two.gm\", \"note.gm\","
        write dir "note.gm" "@label note\n# 覚え書き\n\n覚え書きの本文である。\n"
        append dir "one.gm" "\n覚え書きは[ref-page note]ページにある。\n"
        built dir ["--target", "pdf"] >>= (@?= [])
        (code, ds) <- golemJson dir (["build", "--target", "pdf"] <> bunko)
        code @?= ExitFailure 1
        assertBool (show ds) (any (\d -> dSeverity d == "error" && dFile d == "one.gm" && "note" `T.isInfixOf` dMessage d) ds)
    ]

noticeTests :: TestTree
noticeTests =
  testGroup
    "root_adr0848_i7_i8_notices"
    [ testCase "every pair of up to three sheets in any order: the notice of the sheets if and only if they differ" $ inBook $ \dir -> do
        let sheets = ["one.gm", "two.gm", "essay.gm"]
            orders = [["one.gm"], ["two.gm"], ["one.gm", "two.gm"], ["two.gm", "one.gm"], ["one.gm", "essay.gm", "two.gm"], ["essay.gm", "two.gm", "one.gm"]]
        forM_ sheets $ \s -> write dir s "本文である。\n"
        forM_ [(r, e) | r <- orders, e <- orders] $ \(root, edition) -> do
          chapters dir "manifest.toml" root
          chapters dir "editions/bunko-manifest.toml" edition
          (code, ds) <- golemJson dir (["check"] <> bunko)
          (code, codesOf ds) @?= (ExitSuccess, ["G03440" | root /= edition])
          forM_ ds $ \d -> do
            (dSeverity d, dFile d) @?= ("notice", "editions/bunko-manifest.toml")
            forM_ sheets $ \s ->
              assertEqual (T.unpack (dMessage d)) ((T.pack s `elem` root) /= (T.pack s `elem` edition)) (T.pack s `T.isInfixOf` dMessage d)
            let both = [filter (`elem` edition) root, filter (`elem` root) edition]
            assertEqual "the order" (length (filter (== head' both) both) /= 2) ("順" `T.isInfixOf` dMessage d),
      testCase "one notice for a shared sheet with an adjustment, at the first; none for the sheets of the edition alone" $ inBook $ \dir -> do
        let commands = ["@page-lines +1", "@page-break", "@column-break", "@need-lines 2", "@no-page-break"]
            put sheet cs = write dir sheet (T.unlines ("本文である。" : concat [["", c, "", "続きである。"] | c <- cs]))
        put "two.gm" []
        forM_ ([[]] <> map pure commands <> [["@page-lines +1", "@page-lines +1"], ["@blank-line", "@columns 1"]]) $ \cs -> do
          let counted = filter (`elem` commands) cs
          put "one.gm" cs
          put "essay.gm" ["@page-break"]
          (_, ds) <- golemJson dir (["check"] <> bunko)
          let found = [d | d <- ds, dCode d == "G03441"]
          [(dFile d, dLine d, dSeverity d) | d <- found] @?= [("one.gm", 3, "notice") | not (null counted)]
          forM_ found $ \d -> assertBool (T.unpack (dMessage d)) ((" " <> T.pack (show (length counted)) <> " 個") `T.isInfixOf` dMessage d),
      testCase "no shared sheet: no notice of an adjustment" $ inBook $ \dir -> do
        write dir "one.gm" "本文である。\n\n@page-break\n\n続きである。\n"
        chapters dir "manifest.toml" ["one.gm"]
        chapters dir "editions/bunko-manifest.toml" ["essay.gm"]
        (_, ds) <- golemJson dir (["check"] <> bunko)
        codesOf ds @?= ["G03440"],
      testCase "the manifest.toml of the root chosen, or output alone: neither the sheets nor metadata.id are told, the adjustments are" $ inBook $ \dir -> do
        append dir "one.gm" "\n@page-break\n\n続きである。\n"
        forM_ ["manifest = \"manifest.toml\"\noutput = \"bunko\"\n", "output = \"bunko\"\n"] $ \keys -> do
          write dir "editions/bunko.toml" (publication keys)
          (code, ds) <- golemJson dir (["check"] <> bunko)
          (code, codesOf ds) @?= (ExitSuccess, ["G03441"]),
      testCase "one metadata.id for two books is a warning; golem preflight leaves the adjustments out" $ inBook $ \dir -> do
        append dir "one.gm" "\n@page-break\n\n続きである。\n"
        edit dir "editions/bunko-manifest.toml" "21111111" "11111111"
        (_, checked) <- golemJson dir (["check"] <> bunko)
        sort (codesOf checked) @?= ["G03440", "G03441", "G03442"]
        [(dSeverity d, dFile d) | d <- checked, dCode d == "G03442"] @?= [("warning", "editions/bunko-manifest.toml")]
        (_, _, err) <- golem dir (["preflight"] <> bunko) ""
        [c | c <- ["G03440", "G03441", "G03442"], c `isInfixOf` err] @?= ["G03440", "G03442"]
        (_, plain) <- golemJson dir ["check"]
        filter ("G0344" `T.isPrefixOf`) (codesOf plain) @?= []
    ]
  where
    head' xs = case xs of
      x : _ -> x
      [] -> []

cacheTests :: TestTree
cacheTests =
  testCase "root_adr0848_i9_cache: two books built in turn twice are those built without a cache" $ inBook $ \dir -> do
    let build args = built dir (["--target", "pdf", "--target", "epub"] <> args)
    forM_ [[], bunko, [], bunko] build
    cached <- treeOf (dir </> "build")
    removeDirectoryRecursive (dir </> "build")
    removePathForcibly (dir </> ".golem")
    forM_ [[], bunko] build
    treeOf (dir </> "build") >>= (@?= cached)

positionTests :: TestTree
positionTests =
  testGroup
    "root_adr0848_i10_positions"
    [ testCase "an error of the chosen manifest or style is at its path, line and column, in every command" $ inBook $ \dir -> do
        write dir "editions/lint.toml" "rules = []\n"
        let manifest = "editions/bunko-manifest.toml"
            style = "editions/bunko-style.toml"
            cases =
              [ (manifest, "\nno-such-key = 1\n"),
                (manifest, "\n= broken\n"),
                (style, "\n[no-such-table]\nx = 1\n"),
                (style, "\n[page.no-such]\n"),
                (style, "\n= broken\n")
              ]
        forM_ cases $ \(file, added) -> do
          original <- readText dir file
          append dir file added
          -- the same text as the file of the project itself
          let own = if file == manifest then "manifest.toml" else "style.toml"
          root <- readText dir own
          write dir own (original <> added)
          (_, expected) <- golemJson dir ["check"]
          write dir own root
          let places p ds = sort [(dCode d, dLine d, dColumn d) | d <- ds, dFile d == p, dSeverity d == "error"]
          assertBool (T.unpack added) (not (null (places (T.pack own) expected)))
          forM_ [["check"], ["lint"], ["build", "--target", "pdf"]] $ \command -> do
            unlock dir
            (code, ds) <- golemJson dir (command <> bunko)
            code @?= ExitFailure 1
            assertEqual (show command <> T.unpack added) (places (T.pack own) expected) (places (T.pack file) ds)
            [dFile d | d <- ds, dFile d == T.pack own] @?= []
          write dir file original,
      testCase "under a trim written over it, an error of the style is still at its line" $ inBook $ \dir -> do
        edit dir "editions/bunko.toml" "output =" "trim = { width = \"110mm\", height = \"150mm\" }\noutput ="
        edit dir "editions/bunko-style.toml" "characters = 14" "characters = -14"
        text <- readText dir "editions/bunko-style.toml"
        let line = 1 + length (takeWhile (not . ("characters" `T.isPrefixOf`)) (T.lines text))
        (code, ds) <- golemJson dir (["check"] <> bunko)
        code @?= ExitFailure 1
        [(dFile d, dLine d) | d <- ds, dSeverity d == "error"] @?= [("editions/bunko-style.toml", line)]
    ]

acceptanceTests :: TestTree
acceptanceTests =
  testCase "root_adr0848_a1_a2_a3_editions" $ inBook $ \dir -> do
    -- A1: the book and its edition one after the other, in two places
    built dir ["--target", "pdf", "--source-map"] >>= (@?= [])
    built dir (["--target", "pdf", "--source-map"] <> bunko) >>= (@?= expectedNotices)
    [book] <- pdfs dir "build/pdf"
    [edition] <- pdfs dir "build/editions/bunko/pdf"
    book @?= "urn-uuid-11111111-2222-4333-8444-555555555555.pdf"
    edition @?= "urn-uuid-21111111-2222-4333-8444-555555555555.pdf"
    starts <- forM ["build/pdf", "build/editions/bunko/pdf"] $ \folder -> readText dir (folder </> "pages.json")
    ["essay.gm" `T.isInfixOf` s | s <- starts] @?= [False, True]
    original <- BS.readFile (dir </> "build/pdf" </> book)
    -- A2: the commentary, the style and a chapter copied for the edition change
    append dir "essay.gm" "\n足した段落である。\n"
    edit dir "editions/bunko-style.toml" "lines = 7" "lines = 8"
    copyFile (dir </> "two.gm") (dir </> "two-bunko.gm")
    append dir "two-bunko.gm" "\n文庫の段落である。\n"
    edit dir "editions/bunko-manifest.toml" "\"two.gm\"" "\"two-bunko.gm\""
    unlock dir
    _ <- built dir (["--target", "pdf"] <> bunko)
    BS.readFile (dir </> "build/pdf" </> book) >>= assertBool "the PDF of the book" . (== original)
    _ <- built dir ["--target", "pdf"]
    BS.readFile (dir </> "build/pdf" </> book) >>= assertBool "the PDF of the book, built again" . (== original)
    -- A3: an adjustment in a shared chapter
    before <- T.lines <$> readText dir "one.gm"
    append dir "one.gm" "\n@page-lines +1\n\n調整した段落である。\n"
    (code, _, err) <- golem dir (["build", "--target", "pdf"] <> bunko) ""
    code @?= ExitSuccess
    assertBool err (("one.gm:" <> show (length before + 2) <> ":") `isInfixOf` err && "notice[G03441]" `isInfixOf` err)
  where
    pdfs dir folder = filter (".pdf" `isSuffixOf`) <$> listDirectory (dir </> folder)

checkTests :: TestTree
checkTests =
  testGroup
    "root ADR 0848: golem check, golem lint, golem preflight and the trial builds of an edition"
    [ testCase "check, lint and a trial build neither read nor write the lock" $ inBook $ \dir -> do
        write dir "editions/bunko.edition.lock.json" "stale"
        forM_ [["check"], ["lint"]] $ \command -> do
          (code, _) <- golemJson dir (command <> bunko)
          code @?= ExitSuccess
        (code, _, err) <- golem dir (["build", "--target", "pdf", "--snapshot-stdin", "--format", "json"] <> bunko) "{\"revision\":1,\"files\":{}}"
        (code, err) @?= (ExitSuccess, err)
        readText dir "editions/bunko.edition.lock.json" >>= (@?= "stale")
        doesDirectoryExist (dir </> "build/editions/bunko/pdf") >>= (@?= True)
        doesDirectoryExist (dir </> "build/pdf") >>= (@?= False)
        (stopped, ds) <- golemJson dir (["preflight"] <> bunko)
        (stopped, codesOf ds) @?= (ExitFailure 1, ["G03423"]),
      testCase "a trial build reads the unsaved texts of the publication and of the files it chooses" $ inBook $ \dir -> do
        manifest <- readText dir "editions/bunko-manifest.toml"
        let trial files = golem dir (["build", "--target", "pdf", "--no-output", "--snapshot-stdin", "--format", "json"] <> bunko) (T.unpack (TE.decodeUtf8 (BL.toStrict (Aeson.encode (object ["revision" .= (7 :: Int), "files" .= object files])))))
        (code, _, err) <- trial ["editions/bunko-manifest.toml" .= ("unknown-key = 1\n" <> manifest)]
        ds <- diagnosticsOf err
        (code, [dFile d | d <- ds, dSeverity d == "error"]) @?= (ExitFailure 1, ["editions/bunko-manifest.toml"])
        (refused, _, err') <- trial ["editions/bunko.toml" .= publication "output = \"con\"\n"]
        ds' <- diagnosticsOf err'
        (refused, codesOf ds') @?= (ExitFailure 1, ["G03420"])
        doesDirectoryExist (dir </> "build") >>= (@?= False),
      testCase "golem preflight of an edition counts the redlines of its sheets alone" $ inBook $ \dir -> do
        let name = "rl-01937a2b-0000-7000-8000-000000000001.json"
            fixture = "../golem-preflight/test/fixtures/redlines/open-kinds"
        -- the redline as it is: a changed one is one of no manuscript, which counts
        readText fixture "chapters/02.gm" >>= write dir "chapters/02.gm"
        edit dir "manifest.toml" "\"two.gm\"," "\"two.gm\", \"chapters/02.gm\","
        readText fixture (".golem/redlines" </> name) >>= write dir (".golem/redlines" </> name)
        forM_ [([], True), (bunko, False)] $ \(args, counted) -> do
          (_, ds) <- golemJson dir (["preflight"] <> args)
          assertEqual (show ds) counted (any ((`elem` ["G09115", "G09116"]) . dCode) ds)
    ]

helpTests :: TestTree
helpTests = testCase "root_adr0848_a1_help: golem check and golem lint have --publication FILE; golem build and golem preflight keep their words" $ inBook $ \dir -> do
  forM_ ["check", "lint"] $ \command -> do
    (code, out, _) <- golem dir [command, "--help"] ""
    code @?= ExitSuccess
    forM_ ["[--publication FILE]", "出版プロファイルを指定し、選んだマニフェストと体裁で検査する"] $ \l -> assertBool out (l `isInfixOf` out)
    (missing, _, err) <- golem dir [command, "--publication"] ""
    (missing, null err) @?= (ExitFailure 2, False)
    (gone, ds) <- golemJson dir [command, "--publication", "gone.toml"]
    (gone, codesOf ds) @?= (ExitFailure 1, ["G03420"])
  forM_ ["build", "preflight"] $ \command -> do
    (_, out, _) <- golem dir [command, "--help"] ""
    assertBool out ("出版プロファイルを指定し、固定した入力を照合する" `isInfixOf` out)

-- | The edition of 'inBook'.
bunko :: [String]
bunko = ["--publication", "editions/bunko.toml"]

-- | The notices of 'inBook': the commentary is in the edition alone.
expectedNotices :: [Text]
expectedNotices = ["G03440"]

-- | A publication file of one profile with these keys.
publication :: Text -> Text
publication keys = "version = 1\n\n[selection]\nbook = \"bunko\"\n\n[profiles.bunko]\nkind = \"book\"\n" <> keys

-- | The small book: a table of contents, two chapters and an index with the name of the edition, and the edition with a commentary.
inBook :: (FilePath -> IO a) -> IO a
inBook k = withSystemTempDirectory "golem-editions" $ \dir -> do
  createDirectoryIfMissing True (dir </> "fonts")
  copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (dir </> "fonts/body.otf")
  write dir "manifest.toml" (manifest ["toc.gm", "one.gm", "two.gm", "back.gm"] "11111111" "単行本")
  write dir "editions/bunko-manifest.toml" (manifest ["toc.gm", "one.gm", "two.gm", "essay.gm", "back.gm"] "21111111" "文庫")
  write dir "style.toml" (style "\"B6\"" 20 10)
  write dir "editions/bunko-style.toml" (style "{ width = \"105mm\", height = \"148mm\" }" 14 7)
  write dir "editions/bunko.toml" (publication "manifest = \"editions/bunko-manifest.toml\"\nstyle = \"editions/bunko-style.toml\"\noutput = \"bunko\"\n")
  write dir "toc.gm" "@toc depth=1\n"
  write dir "one.gm" ("@label one\n# 一\n\n" <> body)
  write dir "two.gm" ("@label two\n# 二\n\n第一章は[ref-page one]ページにある。[index reading=はこだて: 函館]の港。\n\n" <> body)
  write dir "essay.gm" "@label essay\n# 解説\n\n解説の本文である。\n"
  write dir "back.gm" "# 奥付\n\n[= vars.edition_name]\n\n@index\n"
  k dir
  where
    body = T.intercalate "\n" (replicate 6 "これは本文の段落である。海は暗く、船は進む。波の音が遠くまで聞こえていた。\n")
    manifest sheets book name =
      T.unlines
        [ chapterLine sheets,
          "",
          "[metadata]",
          "id = \"urn:uuid:" <> book <> "-2222-4333-8444-555555555555\"",
          "title = \"見本\"",
          "language = \"ja\"",
          "date = 2026-10-11",
          "",
          "[vars]",
          "edition_name = \"" <> name <> "\"",
          "",
          "[source]",
          "paragraph-separator = \"blank-line\"",
          "",
          "[targets.pdf]",
          "[targets.epub]"
        ]
    style :: Text -> Int -> Int -> Text
    style size characters lines' =
      T.unlines
        [ "[page]",
          "size = " <> size,
          "binding = \"right\"",
          "writing-mode = \"vertical\"",
          "",
          "[page.grid]",
          "font-size = \"13Q\"",
          "characters = " <> T.pack (show characters),
          "lines = " <> T.pack (show lines'),
          "line-pitch = \"22H\"",
          "columns = 1",
          "position = { top = \"10mm\", gutter = \"12mm\" }",
          "",
          "[masters.body]",
          "folio = { position = \"bottom-outside\", format = \"{n}\" }",
          "",
          "[fonts.body]",
          "ja = \"fonts/body.otf\""
        ]

chapterLine :: [Text] -> Text
chapterLine sheets = "chapters = [" <> T.intercalate ", " ["\"" <> s <> "\"" | s <- sheets] <> "]"

-- | The sheets of a manifest replaced.
chapters :: FilePath -> FilePath -> [Text] -> IO ()
chapters dir file sheets = readText dir file >>= write dir file . T.unlines . (chapterLine sheets :) . drop 1 . T.lines

write :: FilePath -> FilePath -> Text -> IO ()
write dir file text = createDirectoryIfMissing True (takeDirectory (dir </> file)) >> BS.writeFile (dir </> file) (TE.encodeUtf8 text)

readText :: FilePath -> FilePath -> IO Text
readText dir file = TE.decodeUtf8 <$> BS.readFile (dir </> file)

append :: FilePath -> FilePath -> Text -> IO ()
append dir file text = readText dir file >>= write dir file . (<> text)

-- | One text of a file for another; it is there.
edit :: FilePath -> FilePath -> Text -> Text -> IO ()
edit dir file from to = do
  text <- readText dir file
  assertBool (T.unpack from) (from `T.isInfixOf` text)
  write dir file (T.replace from to text)

-- | The locks of the editions removed, for inputs that change on purpose.
unlock :: FilePath -> IO ()
unlock dir = listDirectory (dir </> "editions") >>= mapM_ (\f -> when ("lock.json" `isSuffixOf` f) (removeFile (dir </> "editions" </> f)))

golem :: FilePath -> [String] -> String -> IO (ExitCode, String, String)
golem dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir}

data Told = Told {dCode :: Text, dSeverity :: Text, dFile :: Text, dLine :: Int, dColumn :: Int, dMessage :: Text}
  deriving stock (Show)

codesOf :: [Told] -> [Text]
codesOf = map dCode

golemJson :: FilePath -> [String] -> IO (ExitCode, [Told])
golemJson dir args = do
  (code, _, err) <- golem dir (args <> ["--format", "json"]) ""
  (code,) <$> diagnosticsOf err

diagnosticsOf :: String -> IO [Told]
diagnosticsOf err = case eitherDecodeStrict' (TE.encodeUtf8 (T.pack err)) of
  Right (Array ds) -> pure (map told (toList ds))
  _ -> assertFailure err
  where
    told d = Told (text "code" d) (text "severity" d) (text "file" (at "span" d)) (number "line" (at "span" d)) (number "column" (at "span" d)) (text "message" d)
    at k = \case
      Object o | Just v <- KeyMap.lookup k o -> v
      _ -> Null
    text k v = case at k v of
      String t -> t
      _ -> ""
    number k v = case at k v of
      Number n -> round n
      _ -> 0

-- | A build that writes its outputs, with the codes of its diagnostics.
built :: FilePath -> [String] -> IO [Text]
built dir args = do
  (code, ds) <- golemJson dir ("build" : args)
  unless (code == ExitSuccess) (assertFailure (show args <> show ds))
  pure (codesOf ds)

-- | The files under a folder with their bytes, by their paths from it.
treeOf :: FilePath -> IO (Map FilePath BS.ByteString)
treeOf root = Map.fromList <$> go ""
  where
    go rel = do
      names <- listDirectory (root </> rel)
      concat
        <$> forM
          names
          ( \name -> do
              let path = if null rel then name else rel <> "/" <> name
              folder <- doesDirectoryExist (root </> path)
              if folder then go path else (\bytes -> [(path, bytes)]) <$> BS.readFile (root </> path)
          )

-- | A PDF without its /ID, which has the text of the style.
withoutInstance :: BS.ByteString -> BS.ByteString
withoutInstance bytes = let (before, rest) = BS.breakSubstring "/ID [" bytes in before <> BS.dropWhile (/= 93) rest
