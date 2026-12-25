{-# LANGUAGE CPP #-}

{- | golem migrate (root ADR 0657) as the command runs it: projects in a
temporary folder, the exit code, the standard output and the bytes of the
sources. The I8 test is here rather than in golem-driver, which does not
depend on golem-fmt; it builds the book with the golem of this package.
-}
module MigrateSpec (migrateTests) where

import Control.Monad (filterM, forM_)
import Data.ByteString qualified as BS
import Data.IORef (modifyIORef, newIORef, readIORef)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, nub, sort, (\\))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Cli.Migrate (Planned (..), replaceFiles)
import Golem.Cli.Migrate.Emet (EmetRefusal (..), LegacyName (..), LegacySort (..), emetRefusals, legacyNames, migrateEmet)
import Golem.Emet.Embed (closeEntry, loadEntry)
import Golem.Emet.Embed.Prelude (golemPreludeFiles)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), spanEnd, spanStart)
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
      i8Tests,
      emetTests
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

{- | root ADR 0802: what the rule for .emet writes, and the examples of the
constructs it refuses, are read by the bundled Emet.
-}
emetTests :: TestTree
emetTests =
  testGroup
    "root ADR 0802: the rule for .emet"
    [ testCase "root ADR 0802 I1, I3: each old notation becomes the expected text, which the bundled Emet reads" $
        forM_ rewrites $ \(name, old, new) -> do
          assertEqual name (Right new) (migrateEmet old)
          assertEqual name (Right new) (migrateEmet new)
          loads name new,
      testCase "root ADR 0802 I1, I3: the old notations combined are read by the bundled Emet" $
        forM_ combined $ \(name, old) -> case migrateEmet old of
          Left ds -> assertFailure (name <> ": " <> show ds)
          Right new -> do
            assertEqual name (Right new) (migrateEmet new)
            loads name new,
      testCase "root ADR 0802 I3: any three lines are migrated once" $
        forM_ [T.unlines ls | n <- [0 .. 3 :: Int], ls <- mapM (const fragments) [1 .. n]] $ \src ->
          case migrateEmet src of
            Left _ -> pure ()
            Right out -> assertEqual (T.unpack src) (Right out) (migrateEmet out),
      testCase "root ADR 0802 I2: the bundled Emet reads the example of each refusal, and the rule leaves it" $ do
        length (nub (map erConstruct emetRefusals)) @?= 7
        forM_ emetRefusals $ \r -> do
          assertEqual (T.unpack (erConstruct r)) (Right (erFixed r)) (migrateEmet (erFixed r))
          loads (T.unpack (erConstruct r)) (erFixed r),
      testCase "root ADR 0802 I2: the .gm call of the advice on Varargs builds, and golem explain G03403 has the examples" $ do
        varargs <- maybe (assertFailure "no refusal of Varargs") pure (lookup "Varargs" [(erConstruct r, r) | r <- emetRefusals])
        assertBool (T.unpack (erAdvice varargs)) (varargsCall `T.isInfixOf` erAdvice varargs)
        withSystemTempDirectory "golem-varargs" $ \tmp -> do
          write
            tmp
            [ ("manifest.toml", manifestToml testManifest {tmChapters = ["a.gm"], tmTargets = ["text"]}),
              ("style.toml", ""),
              ("fn/tags.emet", erFixed varargs),
              ("a.gm", "@import fn/tags.emet * as f\n\n" <> varargsCall <> "\n")
            ]
          (code, _, err) <- golemIn tmp ["build", "--target", "text"]
          assertEqual err ExitSuccess code
          built <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build/text/vertical/a.txt")
          assertBool (T.unpack built) ("a、b" `T.isInfixOf` built)
        (code, out, err) <- golemIn "." ["explain", "G03403"]
        (code, err) @?= (ExitSuccess, "")
        forM_ (varargsCall : map erFixed emetRefusals) $ \example ->
          assertBool (T.unpack example <> "\nis not in\n" <> out) (example `T.isInfixOf` T.pack out),
      testCase "root ADR 0802 I4: the rule changes no .emet of the repository but those listed" $ do
        paths <- emetFiles "../.."
        assertBool (show (length paths)) (length paths > 150)
        changed <- flip filterM paths $ \path -> do
          src <- TE.decodeUtf8 <$> BS.readFile ("../.." </> path)
          pure (either (const True) (/= src) (migrateEmet src))
        sort changed @?= sort (map fst oldNotationKept),
      testCase "root ADR 0802 I5: the table has each public type and constructor of the old library once, under its name now" $ do
        old <- legacyLibrary
        let declared =
              [(LegacyType, m <> "." <> t) | (m, (t, _)) <- old]
                <> [(LegacyConstructor, m <> "." <> c) | (m, (_, cs)) <- old, (c, _) <- cs]
            listed = [(lnSort n, lnOld n) | n <- legacyNames]
        -- the compiler of the old library let no file use these two (its hiddenConstructors)
        declared \\ listed @?= [(LegacyConstructor, "Inline.Opaque"), (LegacyConstructor, "Inline.SpanOpaque")]
        listed \\ declared @?= []
        -- a name now is declared once in the prelude, in the module and the type of the table
        let now = [(m, d) | (path, src) <- Map.toList golemPreludeFiles, Just m <- [preludeModule path], d <- declarations src]
        forM_ legacyNames $ \n -> do
          let owners = case lnSort n of
                LegacyType -> [(m, t) | (m, (t, _)) <- now, t == lnNew n]
                LegacyConstructor -> [(m, t) | (m, (t, cs)) <- now, lnNew n `elem` map fst cs]
          assertEqual (show n) [(lnModule n, lnType n)] owners,
      testGroup
        "root ADR 0802 I5: the smallest file with each old name"
        [ testCase ("root ADR 0802 I5: the smallest file with each old name of " <> T.unpack m <> " is read by the bundled Emet") $ do
            old <- legacyLibrary
            let names = [n | n <- legacyNames, (m <> ".") `T.isPrefixOf` lnOld n]
            assertBool "no names" (not (null names))
            forM_ names $ \n -> do
              let src = smallest m [d | (m', d) <- old, m' == m] n
              case migrateEmet src of
                Left ds -> assertFailure (show n <> ": " <> show ds)
                Right out -> do
                  assertBool (T.unpack out) (not ((m <> ".") `T.isInfixOf` out))
                  loads (show n) out
        | m <- ["Inline", "Block", "Layout", "Pdf", "Setting"]
        ],
      testCase "root ADR 0802 I6: each refused construct is G03403 at its place" $ do
        forM_ refused $ \(construct, src, places) -> case migrateEmet src of
          Right _ -> assertFailure ("not refused: " <> T.unpack src)
          Left ds -> do
            assertEqual (T.unpack src) (map (const (DiagnosticCode "G03403")) places) (map diagCode ds)
            assertEqual (T.unpack src) places [sliceOf src d | d <- ds]
            assertBool (show ds) (all ((construct `T.isPrefixOf`) . diagMessage) ds)
        nub (sort [c | (c, _, _) <- refused]) @?= sort (map erConstruct emetRefusals),
      testCase "root ADR 0802 I6: golem migrate changes no file when one .emet has a refused construct" $
        forM_ refused $ \(_, src, places) -> do
          let files = project ["a.gm"] [("a.gm", oldRuby), ("fn/ok.emet", "import Golem.Inline\n"), ("fn/bad.emet", src)]
          ([(code, out, err)], after) <- runs files [["migrate", "a.gm", "fn/ok.emet", "fn/bad.emet"]]
          (code, out, codesIn err) @?= (ExitFailure 1, "", map (const "G03403") places)
          assertBool err ("fn/bad.emet:" `isInfixOf` err)
          after @?= files,
      testCase "root ADR 0802 I1, I3: golem migrate rewrites a file once" $ do
        let old = "import Golem.Inline\n\npub inline \"em-tag\" emTag :: String -> (prefix :: String = \"!\") -> Inlines\nemTag s p = Inline.text (p ++ s)\n"
            new = "import golem_host\n\n@defaults(prefix = \"!\")\n@inline(\"em-tag\")\npub emTag :: String -> String -> Inlines\nemTag s p = Inline.text (p ++ s)\n"
        (rs, after) <- runs (project ["a.gm"] [("a.gm", "本文。\n"), ("fn/ok.emet", old)]) [["migrate", "fn/ok.emet"], ["migrate", "fn/ok.emet"]]
        rs @?= [(ExitSuccess, "fn/ok.emet\n", ""), (ExitSuccess, "", "")]
        lookup "fn/ok.emet" after @?= Just new,
      testCase "root ADR 0802 A1: golem migrate --check has nothing to change in samples/emet-generative-art" $ do
        r <- golemIn "../../samples/emet-generative-art" ["migrate", "--check"]
        r @?= (ExitSuccess, "", ""),
      testCase "root ADR 0802 A2: an .emet with the conditional operator does not stop the rules for .gm" $ do
        let size = "pub size :: Int -> Inlines\nsize n = n < 3 ? inline::text \"small\" : inline::text \"big\"\n"
        (rs, after) <- runs (project ["a.gm"] [("a.gm", "@import fn/size.emet as f\n\n[f.size 1]\n"), ("fn/size.emet", size)]) [["migrate"]]
        rs @?= [(ExitSuccess, "a.gm\n", "")]
        lookup "a.gm" after @?= Just "@import fn/size.emet * as f\n\n[f.size 1]\n"
        lookup "fn/size.emet" after @?= Just size
    ]
  where
    sliceOf src d =
      let at = (`BS.take` TE.encodeUtf8 src)
       in TE.decodeUtf8 (BS.drop (spanStart (diagSpan d)) (at (spanEnd (diagSpan d))))

-- | The bundled Emet reads the file without an error.
loads :: String -> Text -> IO ()
loads name src =
  loadEntry "src/main.emet" (Map.singleton "src/main.emet" src) >>= \case
    Left err -> assertFailure (name <> ": " <> show err <> "\n" <> T.unpack src)
    Right entry -> closeEntry entry

-- | The call of a function whose Varargs became a List, in .gm.
varargsCall :: Text
varargsCall = "[f.tags [= [\"a\", \"b\"]]]"

-- | Old files with the text the rule writes.
rewrites :: [(String, Text, Text)]
rewrites =
  [ same "an empty file" "",
    same "the conditional operator" "size :: Int -> Inlines\nsize n = n < 3 ? inline::text \"small\" : inline::text \"big\"\n",
    ("one import", "import Golem.Inline\n", "import golem_host\n"),
    ("one import without a newline", "import Golem.Inline", "import golem_host"),
    ("six imports", T.concat ["import Golem." <> m <> "\n" | m <- libraryModules], "import golem_host\n"),
    ("golem_host before", "import golem_host\nimport Golem.Inline\nimport Golem.Block\n", "import golem_host\n"),
    ("golem_host after", "import Golem.Inline\n\nimport golem_host\n", "\nimport golem_host\n"),
    ("a comment after the import", "import Golem.Inline -- c\n", "import golem_host -- c\n"),
    ("a comment after a second import", "import Golem.Inline\nimport Golem.Block  -- c\n", "import golem_host\n-- c\n"),
    ("a lower-case name", withInline "f = Inline.text \"a\"", withHost "f = Inline.text \"a\""),
    ("a constructor", withInline "f = [Inline.Text \"a\"]", withHost "f = [Text \"a\"]"),
    ( "a name of a string and of a comment",
      withInline "f = Inline.text \"Inline.Text \\\" Inline.Text\" -- Inline.Text Setting.writingMode",
      withHost "f = Inline.text \"Inline.Text \\\" Inline.Text\" -- Inline.Text Setting.writingMode"
    ),
    ( "a character before a name",
      withInline "f = 'a' == '\"' ? [] : [Inline.Text \"\\\"\"]",
      withHost "f = 'a' == '\"' ? [] : [Text \"\\\"\"]"
    ),
    ( "names that changed",
      "import Golem.Layout\nimport Golem.Setting\nimport Golem.Pdf\n\nf :: Layout.Item -> Setting.VerticalNumbers -> List Pdf.Operator\nf _ n = case n of {\n  Setting.Kanji -> [Pdf.Fill]\n  _ -> []\n}\n",
      "import golem_host\n\nf :: DrawingItem -> VerticalNumbers -> List Operator\nf _ n = case n of {\n  SettingKanji -> [PdfFill]\n  _ -> []\n}\n"
    ),
    ( "Setting.writingMode",
      "import Golem.Setting\n\npub f :: Unit -> <GolemSetting> Bool\nf _ = case Setting.writingMode of {\n  Setting.Vertical -> True\n  _ -> False\n}\n",
      "import golem_host\n\npub f :: Unit -> <GolemSetting> Bool\nf _ = case (setting::writingMode ()) of {\n  Vertical -> True\n  _ -> False\n}\n"
    ),
    ( "Setting.verticalNumbers",
      "import Golem.Setting\n\npub f :: Unit -> <GolemSetting> Bool\nf _ = case Setting.verticalNumbers of {\n  Setting.Tcy -> True\n  _ -> False\n}\n",
      "import golem_host\n\npub f :: Unit -> <GolemSetting> Bool\nf _ = case (setting::verticalNumbers ()) of {\n  SettingTcy -> True\n  _ -> False\n}\n"
    ),
    ( "brackets in a string and in a comment of a signature",
      withInline "pub inline f :: (open :: String = \"(\") -> Inlines -- (x :: Nat)\nf open = Inline.text open",
      "import golem_host\n\n@defaults(open = \"(\")\n@inline\npub f :: String -> Inlines -- (x :: Nat)\nf open = Inline.text open\n"
    ),
    same "functions named fn, book and inline" "pub fn :: Nat -> Nat\nfn n = n\n\npub book :: Nat\nbook = 1\n\npub inline :: Nat\ninline = 2\n",
    same "the old constructs in strings and comments" "-- pub fn f, Varargs, import Golem.Inline as I\npub f :: String\nf = \"Varargs ? : \" -- Varargs\n",
    ( "a declaration with a name the file does not use from the library",
      "import Golem.Layout\n\ndata Stroke = Poly Nat\n\nf :: Layout.Item -> Layout.Item\nf x = x\n",
      "import golem_host\n\ndata Stroke = Poly Nat\n\nf :: DrawingItem -> DrawingItem\nf x = x\n"
    ),
    ( "a declaration with a name of the library in a field",
      "import Golem.Layout\n\ndata Line = Line Nat Layout.Stroke\n  | Bare\n\ntype Pen = Layout.Stroke\n",
      "import golem_host\n\ndata Line = Line Nat Stroke\n  | Bare\n\ntype Pen = Stroke\n"
    )
  ]
  where
    same name src = (name, src, src)
    withInline body = "import Golem.Inline\n\n" <> signed body
    withHost body = "import golem_host\n\n" <> signed body
    signed body
      | "f = " `T.isPrefixOf` body = "f :: Inlines\n" <> body <> "\n"
      | otherwise = body <> "\n"

libraryModules :: [Text]
libraryModules = ["Inline", "Block", "Layout", "Pdf", "File", "Setting"]

-- | Files with the imports, a kind of function, a default value and the conditional operator, one and together.
combined :: [(String, Text)]
combined =
  [ (T.unpack src, src)
  | imports <- map pure libraryModules <> [libraryModules],
    (kind, typ, small, big) <-
      [ ("inline", "Inlines", "Inline.text mark", "[Inline.Text mark]"),
        ("inline \"a-b\"", "Inlines", "Inline.text mark", "[Inline.Text mark]"),
        ("block", "Blocks", "Block.paragraph []", "[Block.Paragraph Nothing []]"),
        ("filter", "Blocks -> Blocks", "List.reverse", "List.take 1")
      ],
    mark <- ["String", "(mark :: String = \"!\")"],
    body <- [small, "n < 3 ? " <> small <> " : " <> big],
    let src = T.unlines (["import Golem." <> m | m <- imports] <> ["", "pub " <> kind <> " f :: Int -> " <> mark <> " -> " <> typ, "f n mark = " <> body])
  ]

-- | Lines whose combinations the rule must migrate in one run.
fragments :: [Text]
fragments =
  [ "",
    "import golem_host",
    "import golem::inline",
    "import Golem.Inline",
    "  import Golem.Pdf -- c",
    "import Golem.Inline as I",
    "import \"a.emet\"",
    "pub inline f :: (x :: Nat = 1) -> Inlines",
    "pub inline \"a-b\" f :: Nat",
    "pub inline inline :: Nat",
    "pub inline inline f :: Nat",
    "pub block block :: (x :: Nat = 1) -> Blocks",
    "pub filter :: (x :: Nat = 1) -> Nat",
    "pub fn fn :: Nat",
    "  -> (y :: Nat = 2) -> Nat",
    "data Text = Item | Text",
    "f = Inline.Text Setting.writingMode",
    "f = Layout.Item.Text",
    "f = \"Inline.Text",
    "f = 'a' (x :: Nat = 1)"
  ]

-- | A refused construct, a file with it, and the texts its diagnostics are at.
refused :: [(Text, Text, [Text])]
refused =
  [ ("Varargs", "pub inline items :: Varargs String -> Inlines\nitems xs = inline::text \"x\"\n", ["Varargs"]),
    ("Varargs", "pub inline items ::\n  Nat\n  -> Varargs String\n  -> Inlines\nitems n xs = inline::text \"x\"\n", ["Varargs"]),
    ("pub fn", "pub fn dbl :: Nat -> Nat\ndbl n = n + n\n", ["pub fn"]),
    ("pub fn", "pub fn \"a-b\" dbl :: Nat -> Nat\ndbl n = n + n\n", ["pub fn"]),
    ("pub book", "-- 本\npub book \"名前\" f :: List Blocks -> List Blocks\nf xs = xs\n", ["pub book"]),
    ("対応表に無い修飾名", "import Golem.Inline\n\nf :: Inlines\nf = [Inline.Nothere, Inline.Text \"a\"]\n", ["Inline.Nothere"]),
    ("対応表に無い修飾名", "import Golem.Inline\n\nf :: Inline.Inline.Text\n", ["Inline.Inline.Text"]),
    ("宣言と重なる名前", "import Golem.Layout\n\ndata Stroke = Poly Nat\n\nf :: Layout.Stroke -> Nat\nf _ = 1\n", ["Stroke"]),
    ("宣言と重なる名前", "import Golem.Inline\n\npub data Mark =\n  Dot Nat\n  | Text String\n\nf :: Inlines\nf = [Inline.Text \"a\"]\n", ["Text"]),
    ("宣言と重なる名前", "import Golem.Layout\n\ntype DrawingItem = Nat\n\nf :: Layout.Item -> Nat\nf _ = 1\n", ["DrawingItem"]),
    ("import golem::…", "import Golem.Inline\nimport golem::block\n", ["import golem::block"]),
    ("import Golem.…", "import Golem.Inline as I\n", ["import Golem.Inline as I"]),
    ("import Golem.…", "import Golem.Inline (text) -- c\n", ["import Golem.Inline (text)"]),
    ("import Golem.…", "import Golem.Foo\n", ["import Golem.Foo"])
  ]

-- | The files of the repository in the old notation on purpose, and why.
oldNotationKept :: [(FilePath, String)]
oldNotationKept =
  [ ("docs/audits/2026-11-06-evidence/range.emet", "the record of an audit, which is not changed"),
    ("manual/examples/emet/e04101-deep.emet", "an example of the manual, whose text teaches pub fn"),
    ("manual/examples/emet/g02008-bool.emet", "an example of the manual, whose text teaches pub fn"),
    ("tools/editors/test/sample.emet", "a sample of the grammars of the editors, which color the old notation"),
    ("tools/editors/tree-sitter-emet/test/highlight/functions.emet", "a test of the tree-sitter grammar, which reads the old notation")
  ]

-- | The .emet files under a folder, but for those that a build or a tool puts there.
emetFiles :: FilePath -> IO [FilePath]
emetFiles root = go ""
  where
    go dir = Directory.listDirectory (root </> dir) >>= fmap concat . mapM (entry dir)
    entry dir name = do
      let path = if null dir then name else dir <> "/" <> name
      isDir <- Directory.doesDirectoryExist (root </> path)
      isLink <- Directory.pathIsSymbolicLink (root </> path)
      if isLink || "." `isPrefixOf` name || "dist-" `isPrefixOf` name || name `elem` ["build", "node_modules", "third_party"]
        then pure []
        else if isDir then go path else pure [path | ".emet" `isSuffixOf` name]

-- | A data type: its name, and its constructors with the number of their arguments.
type DataDeclaration = (Text, [(Text, Int)])

-- | The declarations of the old library, each with the last word of its module.
legacyLibrary :: IO [(Text, DataDeclaration)]
legacyLibrary = do
  text <- TE.decodeUtf8 <$> BS.readFile "test/fixtures/legacy-emet-library.txt"
  pure [(m, d) | l <- T.lines text, (m, rest) <- [T.breakOn "\t" l], d <- declarations (T.drop 1 rest)]

-- | The module of a file of the prelude, golem::types of src/types.emet.
preludeModule :: Text -> Maybe Text
preludeModule path = ("golem::" <>) <$> (T.stripPrefix "deps/golem/src/" path >>= T.stripSuffix ".emet")

-- | The public data types and aliases of a source in the layout of the prelude, where a line that goes on is indented.
declarations :: Text -> [DataDeclaration]
declarations src = [d | l <- joined (T.lines src), Just d <- [dataType l]]
  where
    joined (l : ls) =
      let (more, rest) = span ("  " `T.isPrefixOf`) ls
       in T.unwords (l : map T.strip more) : joined rest
    joined [] = []
    dataType l = do
      (name, body) <- fmap (T.breakOn "=") (T.stripPrefix "pub data " l)
      pure (T.strip name, [constructor c | c <- T.splitOn "|" (T.drop 1 body)])
    constructor c = case T.words c of
      name : _ | "{" `T.isInfixOf` c -> (name, T.count "::" c)
      name : _ -> (name, atoms 0 (T.unpack (T.drop (T.length name) (T.strip c))))
      [] -> ("", 0)
    -- the words and the brackets outside brackets
    atoms :: Int -> String -> Int
    atoms depth cs = case cs of
      [] -> 0
      '(' : rest -> (if depth == 0 then 1 else 0) + atoms (depth + 1) rest
      ')' : rest -> atoms (depth - 1) rest
      ' ' : rest -> atoms depth rest
      _ -> let (_, rest) = break (`elem` (" ()" :: String)) cs in (if depth == 0 then 1 else 0) + atoms depth rest

{- | A small old file that uses the name: a type in a signature, a
constructor in a pattern on its type. The type of @Block.GradientFill@ had
no other constructor and has one now, so that its pattern needs another.
-}
smallest :: Text -> [DataDeclaration] -> LegacyName -> Text
smallest m declared n =
  T.unlines $
    ["import Golem." <> m, ""] <> case lnSort n of
      LegacyType -> ["same :: " <> lnOld n <> " -> " <> lnOld n, "same x = x"]
      LegacyConstructor ->
        concat
          [ ["is :: " <> m <> "." <> t <> " -> Bool", "is value = case value of {", "  " <> T.unwords (lnOld n : replicate arity "_") <> " -> True"]
              <> ["  _ -> False" | length cs > 1 || lnOld n == "Block.GradientFill"]
              <> ["}"]
          | (t, cs) <- declared,
            Just arity <- [lookup (T.drop (T.length m + 1) (lnOld n)) cs]
          ]
