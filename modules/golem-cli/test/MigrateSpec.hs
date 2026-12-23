{-# LANGUAGE CPP #-}

{- | golem migrate (root ADR 0657) as the command runs it: projects in a
temporary folder, the exit code, the standard output and the bytes of the
sources. The I8 test is here rather than in golem-driver, which does not
depend on golem-fmt; it builds the book with the golem of this package.
-}
module MigrateSpec (migrateTests) where

import Data.ByteString qualified as BS
import Data.IORef (modifyIORef, newIORef, readIORef)
import Data.List (isInfixOf, isPrefixOf, sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Cli.Migrate (Planned (..), replaceFiles)
import Golem.Cli.Migrate.Emet (migrateEmet)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..))
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory qualified as Directory
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty hiding (after)
import Test.Tasty.HUnit

-- | The files of a project of the chapters, with the files given.
project :: [Text] -> [(FilePath, Text)] -> [(FilePath, Text)]
project chapters files = ("manifest.toml", manifestToml testManifest {tmChapters = chapters}) : files

checkUnreadable :: FilePath -> IO ()
#if defined(mingw32_HOST_OS)
checkUnreadable _ = pure ()
#else
checkUnreadable tmp = do
  Directory.setPermissions (tmp </> "b.gm") Directory.emptyPermissions
  (code', out', err') <- golemIn tmp ["migrate", "a.gm", "b.gm"]
  (code', out', codesIn err') @?= (ExitFailure 1, "", ["G03329"])
#endif

-- | The runs of golem in a folder of the files, and the files after them.
runs :: [(FilePath, Text)] -> [[String]] -> IO ([(ExitCode, String, String)], [(FilePath, Text)])
runs = runsWith []

-- | The same with sample plugins of extensions/, each at a path of the folder.
runsWith :: [(FilePath, FilePath)] -> [(FilePath, Text)] -> [[String]] -> IO ([(ExitCode, String, String)], [(FilePath, Text)])
runsWith plugins files steps = withSystemTempDirectory "golem-migrate" $ \tmp -> do
  write tmp files
  mapM_ (\(path, wasm) -> BS.readFile ("../../extensions" </> wasm) >>= BS.writeFile (tmp </> path)) plugins
  rs <- mapM (golemIn tmp) steps
  after <- mapM (\(p, _) -> (p,) . TE.decodeUtf8 <$> BS.readFile (tmp </> p)) files
  pure (rs, after)

write :: FilePath -> [(FilePath, Text)] -> IO ()
write tmp = mapM_ (\(p, c) -> Directory.createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) (TE.encodeUtf8 c))

golemIn :: FilePath -> [String] -> IO (ExitCode, String, String)
golemIn tmp args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just tmp} ""

-- | A project of the chapter a.gm with the plugin dollar-math, whose wasm is not among the files.
dollarProject :: [(FilePath, Text)] -> [(FilePath, Text)]
dollarProject files = ("manifest.toml", manifestToml testManifest {tmChapters = ["a.gm"]} <> "\n[plugins.dollar-math]\npath = \"dollar-math.wasm\"\n") : files

-- | The codes of the diagnostics in the output, in order.
codesIn :: String -> [String]
codesIn = go
  where
    go s = case s of
      '[' : 'G' : rest | (digits, ']' : more) <- span (`elem` ['0' .. '9']) rest, length digits == 5 -> ('G' : digits) : go more
      _ : rest -> go rest
      [] -> []

oldRuby :: Text
oldRuby = "[ruby: 東/京|とう/きょう]\n"

newRuby :: Text
newRuby = "[ruby とう: 東][ruby きょう: 京]\n"

migrateTests :: TestTree
migrateTests =
  testGroup
    "golem migrate (root ADR 0657)"
    [ testCase "root ADR 0657 I2, I5: a project without an old notation is left as it is, and nothing is shown" $ do
        let files = project ["a.gm"] [("a.gm", "本文。\n")]
        ([(code, out, err)], after) <- runs files [["migrate"]]
        (code, out, err) @?= (ExitSuccess, "", "")
        after @?= files,
      testCase "root ADR 0657 I1, I2, I5, I9: two chapters and an imported file are rewritten, their paths shown in order, and nothing the second time" $ do
        let files =
              project
                ["b.gm", "a.gm"]
                [ ("a.gm", "@import c.gm * as c\n\n" <> oldRuby),
                  ("b.gm", "[ruby: 五月雨|さみだれ]\n"),
                  ("c.gm", "@import d.gm as d\n\n@set x = 1\n"),
                  ("d.gm", "@set y = 2\n")
                ]
        ([(code, out, err), (code', out', err')], after) <- runs files [["migrate"], ["migrate"]]
        (code, out, err) @?= (ExitSuccess, "a.gm\nb.gm\nc.gm\n", "")
        (code', out', err') @?= (ExitSuccess, "", "")
        lookup "a.gm" after @?= Just ("@import c.gm * as c\n\n" <> newRuby)
        lookup "b.gm" after @?= Just "[ruby さみだれ: 五月雨]\n"
        lookup "c.gm" after @?= Just "@import d.gm * as d\n\n@set x = 1\n"
        lookup "d.gm" after @?= Just "@set y = 2\n",
      testCase "root ADR 0657 I4: a syntax error in the second file changes no file" $ do
        let files = project ["a.gm", "b.gm"] [("a.gm", oldRuby), ("b.gm", "[strong: 閉じない\n")]
        ([(code, out, err)], after) <- runs files [["migrate", "a.gm", "b.gm"]]
        assertEqual err (ExitFailure 1) code
        out @?= ""
        after @?= files,
      testCase "root ADR 0657 I4, I5, I7: --check shows the one file to change with 1, changes nothing, and shows the same twice" $ do
        let files = project ["a.gm", "b.gm"] [("a.gm", oldRuby), ("b.gm", "本文。\n")]
        ([r1, r2], after) <- runs files [["migrate", "--check"], ["migrate", "--check"]]
        r1 @?= (ExitFailure 1, "a.gm\n", "")
        r2 @?= r1
        after @?= files,
      testCase "root ADR 0657 I5: a.gm and ./a.gm are one file" $ do
        ([(code, out, _)], after) <- runs (project ["a.gm"] [("a.gm", oldRuby)]) [["migrate", "a.gm", "./a.gm"]]
        (code, out) @?= (ExitSuccess, "a.gm\n")
        lookup "a.gm" after @?= Just newRuby,
      testCase "root ADR 0657 I4: an unknown rule is G03327, and no file changes" $ do
        let files = project ["a.gm"] [("a.gm", oldRuby)]
        ([(code, out, err)], after) <- runs files [["migrate", "--rule", "nope"]]
        (code, out, codesIn err) @?= (ExitFailure 1, "", ["G03327"])
        after @?= files,
      testCase "root ADR 0657 I4: a path not .gm, a missing path and a file not UTF-8 are G03328, G03002 and G03330, and no file changes" $ do
        let files = project ["a.gm"] [("a.gm", oldRuby), ("x.txt", oldRuby)]
        ([(c1, o1, e1), (c2, o2, e2)], after) <- runs files [["migrate", "a.gm", "x.txt"], ["migrate", "a.gm", "none.gm"]]
        (c1, o1, codesIn e1) @?= (ExitFailure 1, "", ["G03328"])
        (c2, o2, codesIn e2) @?= (ExitFailure 1, "", ["G03002"])
        after @?= files
        withSystemTempDirectory "golem-migrate" $ \tmp -> do
          write tmp (project ["a.gm"] [("a.gm", oldRuby)])
          BS.writeFile (tmp </> "b.gm") "\xff\n"
          (code, out, err) <- golemIn tmp ["migrate", "a.gm", "b.gm"]
          (code, out, codesIn err) @?= (ExitFailure 1, "", ["G03330"])
          BS.readFile (tmp </> "a.gm") >>= (@?= TE.encodeUtf8 oldRuby),
      testCase "root_adr0731_i1_i2_migrate_emet_rules_and_idempotence" $ do
        let oldEmet =
              "import Golem.Inline\n\npub inline \"em-tag\" emTag :: String -> (prefix :: String = \"!\") -> Inlines\nemTag s p = inline::text (p ++ s)\n"
            wantEmet =
              "import golem::inline\n\n@defaults(prefix = \"!\")\n@inline(\"em-tag\")\npub emTag :: String -> String -> Inlines\nemTag s p = inline::text (p ++ s)\n"
            badEmet =
              "pub inline items :: Varargs String -> Inlines\nitems xs = inline::text \"x\"\n"
            files = project ["a.gm"] [("a.gm", "本文。\n"), ("fn/ok.emet", oldEmet)]
        ([(c1, o1, e1), (c2, o2, e2)], after1) <- runs files [["migrate", "fn/ok.emet"], ["migrate", "fn/ok.emet"]]
        (c1, o1, e1) @?= (ExitSuccess, "fn/ok.emet\n", "")
        (c2, o2, e2) @?= (ExitSuccess, "", "")
        lookup "fn/ok.emet" after1 @?= Just wantEmet
        migrateEmet wantEmet @?= Right wantEmet
        let badFiles = project ["a.gm"] [("a.gm", "本文。\n"), ("fn/bad.emet", badEmet)]
        ([(cb, ob, eb)], afterBad) <- runs badFiles [["migrate", "fn/bad.emet"]]
        (cb, ob, codesIn eb) @?= (ExitFailure 1, "", ["G03403"])
        lookup "fn/bad.emet" afterBad @?= Just badEmet,
      testCase "root ADR 0657 I4: a symbolic link is G03331 and an unreadable file G03329, and no file changes" $
        withSystemTempDirectory "golem-migrate" $ \tmp -> do
          write tmp (project ["a.gm"] [("a.gm", oldRuby), ("b.gm", oldRuby)])
          Directory.createFileLink "b.gm" (tmp </> "l.gm")
          (code, out, err) <- golemIn tmp ["migrate", "a.gm", "l.gm"]
          (code, out, codesIn err) @?= (ExitFailure 1, "", ["G03331"])
          checkUnreadable tmp
          BS.readFile (tmp </> "a.gm") >>= (@?= TE.encodeUtf8 oldRuby),
      testCase "root ADR 0657 I5: a file changed after it was read stops the replacement from it on, the files before it replaced" $
        withSystemTempDirectory "golem-migrate" $ \tmp -> do
          BS.writeFile (tmp </> "a.gm") "A\n"
          BS.writeFile (tmp </> "b.gm") "B changed\n"
          BS.writeFile (tmp </> "c.gm") "C\n"
          replaced <- newIORef []
          let planned = [Planned "a.gm" (tmp </> "a.gm") "A\n" "A2\n", Planned "b.gm" (tmp </> "b.gm") "B\n" "B2\n", Planned "c.gm" (tmp </> "c.gm") "C\n" "C2\n"]
          stopped <- replaceFiles (\p -> modifyIORef replaced (<> [plShown p])) planned
          fmap (fmap diagCode) stopped @?= Just ("b.gm", DiagnosticCode "G03334")
          readIORef replaced >>= (@?= ["a.gm"])
          mapM (BS.readFile . (tmp </>)) ["a.gm", "b.gm", "c.gm"] >>= (@?= ["A2\n", "B changed\n", "C\n"])
          Directory.listDirectory tmp >>= (@?= ["a.gm", "b.gm", "c.gm"]) . sort,
      testCase "root ADR 0657 I6, I9: the / of an index moves to a level only with --rule index-levels-0511" $ do
        let files = project ["a.gm"] [("a.gm", "[index reading=くみはん/わぶん: 組版/和文]\n")]
        ([(c1, o1, _), (c2, o2, _)], after) <- runs files [["migrate"], ["migrate", "--rule", "index-levels-0511"]]
        (c1, o1) @?= (ExitSuccess, "")
        (c2, o2) @?= (ExitSuccess, "a.gm\n")
        lookup "a.gm" after @?= Just "[index reading=くみはん sub=和文 sub-reading=わぶん: 組版]\n",
      testCase "root ADR 0691 I2: an ambiguous index is an error only with the explicit rule" $ do
        let files = project ["a.gm"] [("a.gm", "[index reading=あ: a/b]\n[index reading=あ/い/う: a/b/c]\n")]
            explicit = ["migrate", "--rule", "index-levels-0511"]
        ([(code, out, err), normal@(status, paths, issues), checked], changed) <- runs files [["migrate"], explicit, explicit <> ["--check"]]
        (code, out, err) @?= (ExitSuccess, "", "")
        checked @?= normal
        (status, paths, codesIn issues) @?= (ExitFailure 1, "", ["G03337", "G03337"])
        changed @?= files,
      testCase "root ADR 0691 I1: migrate only proven mappings" $ do
        let codeSpan = "\n```gm\n[ruby: 東/京 | とう]\n```\n"
            files = project ["a.gm"] [("a.gm", oldRuby <> "\n" <> newRuby <> codeSpan)]
        ([(code, out, err)], changed) <- runs files [["migrate"]]
        (code, out, err) @?= (ExitSuccess, "a.gm\n", "")
        lookup "a.gm" changed @?= Just (newRuby <> "\n" <> newRuby <> codeSpan),
      testCase "root ADR 0691 I3: errors prevent every write" $ do
        let bad = "\n[ruby: 東/京 | とう]\n[ruby: 東 | と/う]\n"
            table = "\n@style body\n@table-style grid\n| a |\n|---|\n| b |\n"
            files = project ["a.gm", "b.gm", "c.gm"] [("a.gm", oldRuby), ("b.gm", bad <> table), ("c.gm", table)]
            args = ["migrate", "a.gm", "b.gm", "c.gm"]
        ([normal@(_, _, err), checked], changed) <- runs files [args, args <> ["--check"]]
        checked @?= normal
        let (code, out, _) = normal
        (code, out, sort (codesIn err)) @?= (ExitFailure 1, "", ["G03333", "G03333", "G03337", "G03337"])
        mapM_ (\site -> assertBool err (site `isInfixOf` err)) ["b.gm:2:", "b.gm:3:", "b.gm:6:", "c.gm:3:"]
        changed @?= files,
      testCase "root ADR 0691 I4: paths omitted still diagnose readable chapters and their imports after a project load error" $ do
        let files =
              project
                ["a.gm", "missing.gm", "b.gm", "absent.gm", "../outside.gm"]
                [("a.gm", oldRuby), ("b.gm", "@import c.gm as c\n\n[ruby: 東/京 | とう]\n"), ("c.gm", "[ruby: 東 | と/う]\n")]
        ([normal@(_, _, err), checked], changed) <- runs files [["migrate"], ["migrate", "--check"]]
        checked @?= normal
        let (code, out, _) = normal
        (code, out, codesIn err) @?= (ExitFailure 1, "", ["G03002", "G03002", "G03003", "G03337", "G03337"])
        mapM_ (\site -> assertBool err (site `isInfixOf` err)) ["manifest.toml:", "absent.gm", "../outside.gm", "b.gm:3:", "c.gm:1:"]
        changed @?= files,
      testCase "root ADR 0691 I4: an unreadable chapter does not hide the next diagnostic or repeat the first" $
        withSystemTempDirectory "golem-migrate" $ \tmp -> do
          let files = project ["a.gm", "bad.gm", "b.gm"] [("a.gm", oldRuby), ("b.gm", "[ruby: 東 | と/う]\n")]
          write tmp files
          BS.writeFile (tmp </> "bad.gm") "\xff\n"
          (code, out, err) <- golemIn tmp ["migrate"]
          (code, out, codesIn err) @?= (ExitFailure 1, "", ["G01001", "G03337"])
          mapM_ (\site -> assertBool err (site `isInfixOf` err)) ["bad.gm:1:", "b.gm:1:"]
          mapM_ (\(p, text) -> BS.readFile (tmp </> p) >>= (@?= TE.encodeUtf8 text)) files
          BS.readFile (tmp </> "bad.gm") >>= (@?= "\xff\n"),
      testCase "root ADR 0691 I2: @table-style and @style on one table are an error" $ do
        let files = project ["a.gm"] [("a.gm", "@style body\n@table-style grid\n| a |\n|---|\n| b |\n")]
        ([(code, out, err)], after) <- runs files [["migrate"]]
        (code, out, codesIn err) @?= (ExitFailure 1, "", ["G03333"])
        assertBool err ("error[G03333]" `isInfixOf` err)
        after @?= files,
      testCase "root ADR 0657: two @table-style on a table without @style are G03336, with --check too, and no file changes" $ do
        let files = project ["a.gm", "b.gm"] [("a.gm", oldRuby), ("b.gm", "@table-style a\n@table-style b\n| a |\n|---|\n| b |\n")]
        ([(c1, o1, e1), (c2, o2, e2)], after) <- runs files [["migrate", "--check"], ["migrate"]]
        (c1, o1, codesIn e1) @?= (ExitFailure 1, "", ["G03336"])
        (c2, o2, codesIn e2) @?= (ExitFailure 1, "", ["G03336"])
        assertBool e2 ("b.gm:2:" `isInfixOf` e2)
        after @?= files,
      testCase "root ADR 0657 I10: a project whose plugin overrides ruby keeps its rubies" $ do
        let manifest = manifestToml testManifest {tmChapters = ["a.gm"]} <> "\n[plugins.rubyish]\npath = \"rubyish.wasm\"\noverrides = [\"ruby\"]\n"
            rubies = oldRuby <> "\n[ruby: 東/京 | とう]\n"
            files = [("manifest.toml", manifest), ("a.gm", rubies <> "\n@import v.gm as v\n"), ("v.gm", "@set x = 1\n")]
        ([(code, out, err)], after) <- runsWith [("rubyish.wasm", "lookup.wasm")] files [["migrate", "a.gm"]]
        (code, out, err) @?= (ExitSuccess, "a.gm\n", "")
        lookup "a.gm" after @?= Just (rubies <> "\n@import v.gm * as v\n"),
      testCase "root ADR 0785 I9: golem fmt and golem migrate change no file when a plugin cannot be read" $ do
        let files = dollarProject [("a.gm", "[strong :x]\n\n" <> oldRuby), ("v.gm", "[strong :x]\n")]
        (rs, after) <- runs files [["fmt"], ["fmt", "a.gm", "v.gm"], ["fmt", "--check"], ["migrate"], ["migrate", "a.gm"], ["migrate", "--check"]]
        [(code, out, codesIn err) | (code, out, err) <- rs] @?= replicate 6 (ExitFailure 1, "", ["G06104"])
        after @?= files,
      testCase "root ADR 0785 I8: golem check, golem fmt and golem migrate read the same formulas" $ do
        let source = "値 \\$5 と $[ruby: 東/京|とう/きょう] [0,1)$。\n\n$$\n[strong :x]\n$$\n"
            files = dollarProject [("a.gm", source <> "\n[strong :x]\n\n" <> oldRuby)]
        (rs, after) <- runsWith [("dollar-math.wasm", "dollar-math.wasm")] files [["migrate"], ["fmt"], ["fmt", "a.gm"], ["inspect", "a.gm", "--as", "ir"]]
        take 3 [(code, err) | (code, _, err) <- rs] @?= replicate 3 (ExitSuccess, "")
        lookup "a.gm" after @?= Just (source <> "\n[strong: x]\n\n" <> newRuby)
        let tree = T.pack (concat [out | (_, out, _) <- drop 3 rs])
        (T.count "MathInline" tree, T.count "MathBlockBody" tree) @?= (1, 1),
      testCase "root ADR 0785: a source outside the project has no delimiter, and needs no plugin" $
        withSystemTempDirectory "golem-outside" $ \tmp -> do
          write tmp (("other.gm", "$[strong :x]$\n") : [("book" </> p, t) | (p, t) <- dollarProject [("a.gm", "本文。\n")]])
          (code, _, err) <- golemIn (tmp </> "book") ["fmt", "../other.gm"]
          (code, err) @?= (ExitSuccess, "")
          BS.readFile (tmp </> "other.gm") >>= (@?= "$[strong: x]$\n"),
      testCase "root ADR 0657 I3: golem fmt leaves an old ruby and an @import without *" $ do
        let files = project ["a.gm"] [("a.gm", "[ruby: 東/京 | とう/きょう]\n\n@import f.emet { total as total }\n")]
        ([(code, _, err)], after) <- runs files [["fmt", "a.gm"]]
        assertEqual err ExitSuccess code
        after @?= files,
      testCase "root ADR 0657: --list shows the rules in their order, whether by default, what they do and their ADR" $ do
        ([(code, out, err)], _) <- runs [] [["migrate", "--list"]]
        (code, err) @?= (ExitSuccess, "")
        map (takeWhile (/= '\t')) (lines out) @?= ["index-levels-0511", "import-star-0451", "import-alias-0458", "ruby-0511", "table-style-0542", "index-escape-0544", "emet-tett23-0731"]
        assertBool out ("index-levels-0511\t既定で当てない\t" `isPrefixOf` out)
        assertBool out (all (\l -> length (filter (== '\t') l) == 3) (lines out)),
      i8Tests
    ]

{- | I8: the book of a project before and after the rules that keep the
output gives the same PDF, but for the second element of /ID, which is
made from the input (the specification, root ADR 0475 A1), and the
same codes but those the old notation caused. Before import-star-0451 the
build stops at G03295; before table-style-0542 at G02009 and at G02011,
which the unknown @table-style in the attributes of the table also causes.
Only the codes are compared for these two.
-}
i8Tests :: TestTree
i8Tests =
  testGroup
    "root ADR 0657 I8: the rules that keep the output"
    [ book "import-alias-0458" [("a.gm", "@import v.gm { total as total }\n\nTotal [= total].\n"), ("v.gm", "@set total = 3\n")] [],
      book "index-escape-0544" [("a.gm", "Term [index reading=ab: a\\/b] here.\n")] [],
      book "import-star-0451" [("a.gm", "@import v.gm as v\n\nTotal [= v.total].\n"), ("v.gm", "@set total = 3\n")] ["G03295"],
      book "table-style-0542" [("a.gm", "@table-style grid\n| a |\n|---|\n| b |\n")] ["G02009", "G02011"]
    ]
  where
    pdf = "build/pdf/urn-uuid-11111111-2222-4333-8444-555555555555.pdf"
    book rule files fixed = testCase ("root ADR 0657 I8: " <> rule) $
      withSystemTempDirectory "golem-migrate-pdf" $ \tmp -> do
        Directory.createDirectoryIfMissing True (tmp </> "fonts")
        BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" >>= BS.writeFile (tmp </> "fonts/latin.otf")
        write tmp (("manifest.toml", manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf"], tmChapters = ["a.gm"]}) : ("style.toml", style) : files)
        (c1, _, e1) <- golemIn tmp ["build", "--target", "pdf"]
        let samePdf = null fixed
        before <- if samePdf then Just . withoutInstance <$> BS.readFile (tmp </> pdf) else pure Nothing
        (cm, om, em) <- golemIn tmp ["migrate", "--rule", rule]
        (cm, om, em) @?= (ExitSuccess, "a.gm\n", "")
        (c2, _, e2) <- golemIn tmp ["build", "--target", "pdf"]
        assertEqual e2 ExitSuccess c2
        filter (`notElem` fixed) (codesIn e1) @?= codesIn e2
        assertBool e1 (all (`elem` codesIn e1) fixed)
        if samePdf
          then do
            assertEqual e1 ExitSuccess c1
            after <- withoutInstance <$> BS.readFile (tmp </> pdf)
            assertBool "the same PDF" (before == Just after)
          else assertEqual e1 (ExitFailure 1) c1
    -- the PDF without its trailer /ID, whose second element is made from the input
    withoutInstance bytes =
      let (head', rest) = BS.breakSubstring "/ID [" bytes
       in head' <> BS.drop 1 (BS.dropWhile (/= 93) rest)
    style =
      "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\n\n[table-styles.grid]\ncolumns = { }\n"
