module PluginsSpec (pluginTests, cacheHomeRestored) where

import Codec.Archive.Zip (findEntryByPath, fromEntry, toArchive)
import Control.Monad (forM_)
import Data.Bifunctor (second)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (Book (..))
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.Cbor (encodeDocument, encodeInlines)
import Golem.Doc.IR (Alignment (..), Block (..), BlockBody (..), Document (..), Inline, InlineF (..), ListItem (..), RubyAnnotation (..), Table (..), TcyContent (..), TextArt (..), UnitAttrs (..), UnitClass (..), UnitVertical (..), plainTable)
import Golem.Driver
import Golem.Eval.Builtin (builtinName, unPluginCommandName)
import Golem.Eval.File.Context (EvalResult (..), PluginHook (..))
import Golem.Evaluate.Lint (lintProject)
import Golem.Evaluate.Plugins (LoadedPlugins (..), describePlugins, loadPlugins)
import Golem.Plugin (HostContext (..), maxDataBytes)
import Golem.Plugin.Lock (defaultCacheDir, lockPlugins, renderLock)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Manifest (parseManifest)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Env (withEnv)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.TestSupport.Wat (needsWat2wasm, watToWasm)
import Golem.Typeset (PdfInput (..))
import Support
import System.Directory (createDirectoryIfMissing, createFileLink, listDirectory)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

{- | XDG_CACHE_HOME after the plugin tests is what it was when the suite
started: the tests that set it set it back (docs/adr ADR 0072). The
suite is not -threaded, so this runs after the plugin tests.
-}
cacheHomeRestored :: Maybe String -> TestTree
cacheHomeRestored start =
  testCase "XDG_CACHE_HOME is as it was when the suite started (docs/adr ADR 0072)" $
    lookupEnv "XDG_CACHE_HOME" >>= (@?= start)

-- | A project with the identity plugin locked and cached.
withPluginProject :: BS.ByteString -> (FilePath -> IO a) -> IO a
withPluginProject = withPlugins [("identity", "identity.wat")]

{- | A project with plugins (name, wat file of golem-plugin's tests) locked
and cached; each is at https://example.com/<name>.wasm.
-}
withPlugins :: [(T.Text, FilePath)] -> BS.ByteString -> (FilePath -> IO a) -> IO a
withPlugins plugins manifestExtra k = withSystemTempDirectory "golem-driver" $ \tmp -> do
  copyTree fixture tmp
  manifest <- BS.readFile (tmp </> "manifest.toml")
  BS.writeFile (tmp </> "manifest.toml") (manifest <> manifestExtra)
  lockIn plugins tmp (k tmp)

{- | Runs an action with the plugins (name, wat file of golem-plugin's
tests) locked in plugins.lock of a project and cached in the project's
cache, and XDG_CACHE_HOME set to that cache until the action ends (docs/adr
ADR 0072); each plugin is at https://example.com/<name>.wasm.
-}
lockIn :: [(T.Text, FilePath)] -> FilePath -> IO a -> IO a
lockIn plugins tmp act = do
  served <- mapM serve plugins
  withEnv "XDG_CACHE_HOME" (tmp </> "cache") $ do
    cache <- defaultCacheDir
    r <- lockPlugins (\u -> pure (maybe (Left "404") Right (lookup u served))) cache (Map.fromList [(name, pluginUrl name) | (name, _) <- plugins])
    either (assertFailure . show) (TIO.writeFile (tmp </> "plugins.lock") . renderLock) r
    act
  where
    pluginUrl name = "https://example.com/" <> name <> ".wasm"
    -- a wat file of golem-plugin's tests, or a sample plugin built into extensions/ (docs/adr/0106, root ADR 0604)
    serve (name, file)
      | ".wasm" `T.isSuffixOf` T.pack file = (pluginUrl name,) <$> BS.readFile (".." </> ".." </> "extensions" </> file)
      | otherwise = do
          src <- TIO.readFile ("../golem-plugin/test/plugins" </> file)
          wasm <- watToWasm src >>= either (assertFailure . T.unpack) pure
          pure (pluginUrl name, wasm)

-- | The declaration of a plugin as withPlugins serves it.
pluginDeclOf :: BS.ByteString -> BS.ByteString -> BS.ByteString
pluginDeclOf name extra = "\n[plugins." <> name <> "]\nurl = \"https://example.com/" <> name <> ".wasm\"\n" <> extra

-- | A [[filters]] item for chapters/01.gm.
filterDecl :: BS.ByteString -> BS.ByteString -> BS.ByteString
filterDecl plugin name = "\n[[filters]]\nplugin = \"" <> plugin <> "\"\nfilter = \"" <> name <> "\"\nfiles = [\"chapters/01.gm\"]\n"

-- | Where the value plugin of the item of [[filters]] of a plugin starts in manifest.toml (root ADR 0609).
pluginValue :: BuildResult -> FilePath -> BS.ByteString -> IO (Maybe SrcSpan)
pluginValue r tmp name = do
  m <- BS.readFile (tmp </> "manifest.toml")
  let (before, _) = BS.breakSubstring ("plugin = \"" <> name <> "\"\nfilter") m
      start = BS.length before + BS.length "plugin = "
  pure ((\fid -> mkSpan fid start start) <$> sourceFileId r "manifest.toml")

-- | The span at the top of a file of the build.
topOf :: BuildResult -> FilePath -> Maybe SrcSpan
topOf r path = (\fid -> mkSpan fid 0 0) <$> sourceFileId r path

-- | The codes and messages of the diagnostics, all at the top of the manifest.
atManifestTop :: BuildResult -> IO [(DiagnosticCode, T.Text)]
atManifestTop r0 = do
  let r = withoutFollowOns r0
      ds = brDiagnostics r
  assertEqual "at the top of manifest.toml" (map (const (topOf r "manifest.toml")) ds) (map (Just . diagSpan) ds)
  pure [(diagCode d, diagMessage d) | d <- ds]

{- | The codes and messages of the diagnostics, all at the start of the
value of the first key of manifest.toml written as @key = @ (root ADR 0609).
-}
atManifestValue :: BuildResult -> FilePath -> BS.ByteString -> IO [(DiagnosticCode, T.Text)]
atManifestValue r0 tmp key = do
  m <- BS.readFile (tmp </> "manifest.toml")
  let r = withoutFollowOns r0
      ds = brDiagnostics r
      start = BS.length (fst (BS.breakSubstring (key <> " = ") m)) + BS.length (key <> " = ")
      at = (\fid -> mkSpan fid start start) <$> sourceFileId r "manifest.toml"
  assertEqual ("at the value of " <> show key <> " in manifest.toml") (map (const at) ds) (map (Just . diagSpan) ds)
  pure [(diagCode d, diagMessage d) | d <- ds]

{- | A build without G02282, which follows from an error of the plugins at
each name of a command they might have given (root ADR 0461).
-}
withoutFollowOns :: BuildResult -> BuildResult
withoutFollowOns r = r {brDiagnostics = filter ((/= DiagnosticCode "G02282") . diagCode) (brDiagnostics r)}

-- | The number of G02282 of a build.
followOns :: BuildResult -> Int
followOns r = length [() | d <- brDiagnostics r, diagCode d == DiagnosticCode "G02282"]

{- | A one-chapter project, a.gm, with the plugin chan of channels.wat
(golem-doc ADR 0007), for PDF, HTML and plain text.
-}
withChannels :: BS.ByteString -> T.Text -> (FilePath -> IO a) -> IO a
withChannels style source k = withSystemTempDirectory "golem-channels" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "[targets.html]\n[targets.text]\n" <> pluginDeclOf "chan" "")
  BS.writeFile (tmp </> "style.toml") style
  TIO.writeFile (tmp </> "a.gm") source
  lockIn [("chan", "channels.wat")] tmp (k tmp)

-- | The text of the lines of each page of the PDF of a project.
pdfPages :: FilePath -> IO [[T.Text]]
pdfPages tmp = do
  e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
  book <- maybe (assertFailure (show (evDiagnostics e))) pure (evBook e)
  assertEqual "no errors" [] (map diagCode (filter isError (evDiagnostics e)))
  layoutPages fakeProvider (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing)
    >>= either (assertFailure . show) pure

-- | The channels of plugins (golem-doc ADR 0007).
channelTests :: [TestTree]
channelTests =
  [ testCase "root ADR 0547 I2, I3: a reserved name and a malformed name are G06109 each, an error at the top of manifest.toml" $
      withPlugins [("bad", "channels-bad.wat")] (pluginDeclOf "bad" "") $ \tmp -> do
        r <- build (defaultOptions tmp)
        ds <- atManifestTop r
        map diagSeverity (brDiagnostics (withoutFollowOns r)) @?= [Error, Error]
        sort ds
          @?= sort
            [ (DiagnosticCode "G06109", "bad: このチャネルの名前は使えません: index"),
              (DiagnosticCode "G06109", "bad: このチャネルの名前は使えません: Glossary")
            ],
    testCase "root ADR 0547 I2: two plugins declaring glossary and a reserved name are G06012 and G06109" $
      withPlugins [("a", "channels.wat"), ("b", "channels.wat"), ("bad", "channels-bad.wat")] (pluginDeclOf "a" "" <> pluginDeclOf "b" "" <> pluginDeclOf "bad" "") $ \tmp -> do
        r <- build (defaultOptions tmp)
        ds <- atManifestTop r
        -- a and b, both channels.wat, also give the commands term and person, each G06006 once
        sort ds
          @?= sort
            [ (DiagnosticCode "G06006", "複数のプラグインが同じコマンドを提供しています: person（a、b）"),
              (DiagnosticCode "G06006", "複数のプラグインが同じコマンドを提供しています: term（a、b）"),
              (DiagnosticCode "G06012", "複数のプラグインが同じチャネルを宣言しています: glossary（a、b）"),
              (DiagnosticCode "G06012", "複数のプラグインが同じチャネルを宣言しています: people（a、b）"),
              (DiagnosticCode "G06109", "bad: このチャネルの名前は使えません: index"),
              (DiagnosticCode "G06109", "bad: このチャネルの名前は使えません: Glossary")
            ],
    testCase "root ADR 0785 I10: a delimiter of two plugins is one G06013" $
      withPlugins [("b", "dollar-math.wat"), ("a", "dollar-math.wasm")] (pluginDeclOf "b" "" <> pluginDeclOf "a" "") $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r
          >>= ( @?=
                  [ (DiagnosticCode "G06013", "複数のプラグインが同じ数式の区切りを宣言しています: $$（a、b）"),
                    (DiagnosticCode "G06013", "複数のプラグインが同じ数式の区切りを宣言しています: $（a、b）")
                  ]
              ),
    testCase "root ADR 0785 I11: the delimiters of a plugin whose every call traps" $
      forM_ ["dollar-math.wat", "dollar-math.wasm"] $ \file -> do
        let source = "# 章\n\n値 \\$5 と $[0,1)$ と [code: $x]。\n\n$$\ny\n$$\n\n$$z$$\n"
            formulas plugins extra = withPlugins plugins extra $ \tmp -> do
              TIO.writeFile (tmp </> "chapters/01.gm") source
              r <- evaluateProject Dev tmp
              case r of
                Left f -> assertFailure (show (pfDiagnostics f))
                Right e -> do
                  let docs = T.pack (show (map erDocument (Map.elems (evResults e))))
                  pure ([diagCode d | d <- evDiagnostics e, isError d], T.count "MathInline " docs, T.count "MathBlock " docs)
        formulas [("dollar-math", file)] (pluginDeclOf "dollar-math" "") >>= (@?= ([], 1, 2))
        -- without the plugin the $ are characters, and the [ between them is an error
        formulas [] "" >>= (@?= ([DiagnosticCode "G01021"], 0, 0)),
    testCase "root ADR 0785: after an error of the plugins the sources have no delimiter" $
      withPlugins [("dollar-math", "dollar-math.wat")] (pluginDeclOf "dollar-math" "" <> "\n[plugins.gone]\npath = \"gone.wasm\"\n") $ \tmp -> do
        TIO.writeFile (tmp </> "chapters/01.gm") "$x$ と $y\n"
        r <- build (defaultOptions tmp)
        [diagCode d | d <- brDiagnostics (withoutFollowOns r), isError d] @?= [DiagnosticCode "G06104"],
    testCase "G06012: two plugins declare glossary" $
      withPlugins [("a", "channels.wat"), ("b", "channels.wat")] (pluginDeclOf "a" "" <> pluginDeclOf "b" "") $ \tmp -> do
        r <- build (defaultOptions tmp)
        ds <- atManifestTop r
        [d | d@(DiagnosticCode "G06012", _) <- ds]
          @?= [ (DiagnosticCode "G06012", "複数のプラグインが同じチャネルを宣言しています: glossary（a、b）"),
                (DiagnosticCode "G06012", "複数のプラグインが同じチャネルを宣言しています: people（a、b）")
              ],
    testCase "root ADR 0461 I4: an undeclared channel after the plugins failed to load is G02282" $
      withPlugins [("chan", "channels.wat")] (pluginDeclOf "chan" "") $ \tmp -> do
        BS.writeFile (tmp </> "plugins.lock") ""
        BS.appendFile (tmp </> "chapters/02.gm") "\n@channel glossary\n"
        r <- build (defaultOptions tmp)
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G02282", DiagnosticCode "G06002"],
    testCase "PDF: the entries of people have their pages, those of glossary none; a note item has the page of its mark" $
      withChannels horizontalStyle ("人[person 甲: 甲]。\n\n語[term ご ご: 語]。\n\n" <> fillers 35 <> "本文[note: 注[person 乙: 乙]]。\n\n@channel people\n\n@channel glossary\n") $ \tmp -> do
        ls <- concat <$> pdfPages tmp
        assertBool (show ls) ("甲　1" `elem` ls)
        assertBool (show ls) ("乙　2" `elem` ls)
        assertBool (show ls) ("語" `elem` ls)
        assertBool (show ls) (not (any ("語　" `T.isPrefixOf`) ls)),
    testCase "PDF: in vertical text the pages are in kanji" $
      withChannels pdfStyle "人[person 甲: 甲]。\n\n@channel people\n" $ \tmp -> do
        ls <- concat <$> pdfPages tmp
        assertBool (show ls) ("甲　一" `elem` ls),
    testCase "HTML: an id at each item, the list links to it in another file; the same bytes twice" $
      withPlugins [("chan", "channels.wat")] (pluginDeclOf "chan" "") $ \tmp -> do
        TIO.appendFile (tmp </> "chapters/01.gm") "\n人[person 甲: 甲]。\n"
        TIO.appendFile (tmp </> "chapters/02.gm") "\n@channel people\n"
        let html = do
              r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
              assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
              (,) <$> TIO.readFile (tmp </> "build/html/chapters/01.html") <*> TIO.readFile (tmp </> "build/html/chapters/02.html")
        (one, two) <- html
        assertBool (T.unpack one) ("<span id=\"c-people-" `T.isInfixOf` one)
        assertBool (T.unpack two) ("<section class=\"channel\" data-channel=\"people\">" `T.isInfixOf` two)
        assertBool (T.unpack two) ("<li>甲 <a href=\"../chapters/01.html#c-people-" `T.isInfixOf` two)
        again <- html
        again @?= (one, two),
    testCase "plain text: the body of each entry on a line" $
      withChannels horizontalStyle "人[person 甲: 甲]と[person 乙: 乙]。\n\n@channel people\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        t <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        t @?= "人甲と乙。\n\n甲\n乙\n"
  ]

{- | A one-chapter project, a.gm, with the plugin of datum.wat, which
answers [datum] with the bytes of its data table, declared as lk with
the given keys after its url, and the given files.
-}
withDatum :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withDatum = withDataPlugin "datum.wat"

-- | The same with a plugin of the given file: a wat file or a sample plugin.
withDataPlugin :: FilePath -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withDataPlugin plugin decl source files k = withSystemTempDirectory "golem-data" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf "lk" decl)
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  TIO.writeFile (tmp </> "a.gm") source
  writeFiles tmp files
  lockIn [("lk", plugin)] tmp (k tmp)

-- | The S0 inlines of the paragraphs of a.gm, and every diagnostic.
lookedUp :: Map.Map FilePath T.Text -> FilePath -> IO ([Inline], [(DiagnosticCode, T.Text)])
lookedUp overlay tmp = do
  e <- evaluateProjectWith (diskFiles tmp) overlay Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
  let inls = [i | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm", Just r <- [Map.lookup fid (evResults e)], b <- docBlocks (erDocument r), Paragraph _ is <- [blockBody b], i <- is]
  pure (inls, [(diagCode d, diagMessage d) | d <- evDiagnostics e])

texts :: [Inline] -> [T.Text]
texts is = [t | Text _ t <- is]

{- | A one-chapter project, a.gm, with datum.wat built into
plugins/datum.wasm and declared as lk with the given keys, and the given
files: a plugin of the project's path (docs/adr/0109), no plugins.lock.
-}
withLocal :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withLocal decl source files k = withSystemTempDirectory "golem-local" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> "\n[plugins.lk]\n" <> decl)
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  TIO.writeFile (tmp </> "a.gm") source
  src <- TIO.readFile "../golem-plugin/test/plugins/datum.wat"
  wasm <- watToWasm src >>= either (assertFailure . T.unpack) pure
  writeFiles tmp (("plugins/datum.wasm", wasm) : files)
  k tmp

{- | A project as 'withLocal' with datum.wat declaring the data * instead
of table (docs/adr/0119): it takes data of any name, and answers [datum]
with the data table, which must be the first data by name.
-}
withAnyDatum :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withAnyDatum = withDescribedDatum "\\a2\\64data\\81\\61*\\68commands\\81\\65datum" 25

{- | A project as 'withLocal' with datum.wat answering golem_describe with
the given bytes (escaped for wat) of the given length instead of its own.
-}
withDescribedDatum :: T.Text -> Int -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withDescribedDatum describe size decl source files k = withSystemTempDirectory "golem-described" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> "\n[plugins.lk]\npath = \"datum.wasm\"\n" <> decl)
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  TIO.writeFile (tmp </> "a.gm") source
  src <- TIO.readFile "../golem-plugin/test/plugins/datum.wat"
  -- at 256, after the other data of datum.wat, however long it is
  let withDescription =
        T.replace "(i64.const 29)" ("(i64.const " <> T.pack (show size) <> ")")
          . T.replace "(i64.shl (i64.const 16) (i64.const 32))" "(i64.shl (i64.const 256) (i64.const 32))"
          . T.replace "(data (i32.const 16) \"" "(data (i32.const 256) \""
          . T.replace "\"\\a2\\64data\\81\\65table\\68commands\\81\\65datum\"" ("\"" <> describe <> "\"")
  assertBool "datum.wat declares table" (withDescription src /= src)
  wasm <- watToWasm (withDescription src) >>= either (assertFailure . T.unpack) pure
  writeFiles tmp (("datum.wasm", wasm) : files)
  k tmp

{- | A one-chapter project, a.gm, with the plugins (name, wat file or
sample plugin) declared with the given text after their url.
-}
withBlockProject :: [(T.Text, FilePath, BS.ByteString)] -> T.Text -> (FilePath -> IO a) -> IO a
withBlockProject plugins source k = withSystemTempDirectory "golem-blocks" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> foldMap (\(n, _, decl) -> pluginDeclOf (TE.encodeUtf8 n) decl) plugins)
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  TIO.writeFile (tmp </> "a.gm") source
  lockIn [(n, f) | (n, f, _) <- plugins] tmp (k tmp)

-- | The S0 blocks of a.gm.
blocksOf :: FilePath -> IO ([Block], [(DiagnosticCode, T.Text)])
blocksOf tmp = do
  e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
  let bs = [b | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm", Just r <- [Map.lookup fid (evResults e)], b <- docBlocks (erDocument r)]
  pure (bs, [(diagCode d, diagMessage d) | d <- evDiagnostics e])

{- | A one-chapter project, a.gm, with the plugin tb of fixed.wat whose
block command tbl answers with one table of one column, a header cell and
a body cell, of the table style other, and the table styles personal and
other (root ADR 0635). The table stands at the span of the call, the line
of @tbl in a.gm (FileId 1), as the spans of a block command's output are
the call's or those of its body (docs/adr/0122).
-}
withTablePlugin :: T.Text -> (FilePath -> IO a) -> IO a
withTablePlugin source k = withSystemTempDirectory "golem-style-table" $ \tmp -> do
  let start = BS.length (TE.encodeUtf8 (fst (T.breakOn "@tbl\n" source)))
      call = mkSpan (FileId 1) start (start + BS.length "@tbl\n")
      cell = [Text call "表"]
      table = Block call Nothing Nothing (TableBlock (Table [AlignDefault] [] Nothing False Nothing [cell] [[cell]] (Just "other") False))
      -- [abi, file, blocks]: the blocks after the three bytes of the heads
      blocks = BS.drop 3 (encodeDocument (Document (FileId 1) [table]))
      -- {"blocks": ["tbl"]}, and [[blocks, []], []]: no images, no diagnostics
      describe = "\xa1\x66" <> "blocks" <> "\x81\x63" <> "tbl"
      response = "\x82\x82" <> blocks <> "\x80\x80"
      escape = T.pack . concatMap (printf "\\%02x") . BS.unpack
  src <- TIO.readFile "../golem-plugin/test/plugins/fixed.wat"
  TIO.writeFile (tmp </> "tb.wat")
    $ T.replace "{{ABI}}" "9"
      . T.replace "{{DESCRIBE}}" (escape describe)
      . T.replace "{{DESCRIBE_LEN}}" (T.pack (show (BS.length describe)))
      . T.replace "{{RESPONSE}}" (escape response)
      . T.replace "{{RESPONSE_LEN}}" (T.pack (show (BS.length response)))
    $ src
  let project = tmp </> "p"
  createDirectoryIfMissing True project
  BS.writeFile (project </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf "tb" "")
  BS.writeFile (project </> "style.toml") (horizontalStyle <> "\n[table-styles.personal]\ncolumns = false\n\n[table-styles.other]\nrows = false\n")
  TIO.writeFile (project </> "a.gm") source
  lockIn [("tb", tmp </> "tb.wat")] project (k project)

{- | The codes and the messages of the errors of a one-chapter project, a.gm,
built to PDF in fiveLines with the plugins (name, wat file) locked and the
declarations given (root ADR 0637).
-}
pdfErrorsWith :: [(T.Text, FilePath)] -> BS.ByteString -> T.Text -> IO [(T.Text, T.Text)]
pdfErrorsWith plugins decl source = withSystemTempDirectory "golem-row-numbers" $ \tmp -> do
  let project = tmp </> "p"
  createDirectoryIfMissing True project
  writeProject project (miniManifest <> decl) fiveLines source []
  lockIn plugins project $ do
    r <- build (defaultOptions project) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
    pure [(c, diagMessage d) | d <- brDiagnostics r, isError d, let DiagnosticCode c = diagCode d]

{- | fixed.wat in a directory as a plugin whose block command tbl answers with
the table given, at the span of the call @tbl at the start of a.gm; the
path of its wat file.
-}
tablePluginAt :: FilePath -> (SrcSpan -> Table) -> IO FilePath
tablePluginAt dir table = do
  let call = mkSpan (FileId 1) 0 (BS.length "@tbl\n")
      blocks = BS.drop 3 (encodeDocument (Document (FileId 1) [Block call Nothing Nothing (TableBlock (table call))]))
  fixedPluginAt dir ("\xa1\x66" <> "blocks" <> "\x81\x63" <> "tbl") ("\x82\x82" <> blocks <> "\x80\x80")

-- | fixed.wat in a directory, with the CBOR of golem_describe and of every response; the path of its wat file.
fixedPluginAt :: FilePath -> BS.ByteString -> BS.ByteString -> IO FilePath
fixedPluginAt dir describe response = do
  src <- TIO.readFile "../golem-plugin/test/plugins/fixed.wat"
  TIO.writeFile (dir </> "tb.wat")
    $ T.replace "{{ABI}}" "9"
      . T.replace "{{DESCRIBE}}" (watBytes describe)
      . T.replace "{{DESCRIBE_LEN}}" (T.pack (show (BS.length describe)))
      . T.replace "{{RESPONSE}}" (watBytes response)
      . T.replace "{{RESPONSE_LEN}}" (T.pack (show (BS.length response)))
    $ src
  pure (dir </> "tb.wat")

-- | prepend-block.wat in a directory: the filter prepend puts the block of this CBOR first in the file of FileId 2; the path of its wat file.
prependPluginAt :: FilePath -> BS.ByteString -> IO FilePath
prependPluginAt dir block = do
  src <- TIO.readFile "../golem-plugin/test/plugins/prepend-block.wat"
  TIO.writeFile (dir </> "prepend.wat")
    $ T.replace "{{BLOCK_LEN_PLUS_2}}" (T.pack (show (BS.length block + 2)))
      . T.replace "{{BLOCK_LEN}}" (T.pack (show (BS.length block)))
      . T.replace "{{BLOCK}}" (watBytes block)
      . T.replace "{{FILE}}" "2"
      . T.replace "{{ABI}}" "9"
    $ src
  pure (dir </> "prepend.wat")

-- | Bytes as a string of wat.
watBytes :: BS.ByteString -> T.Text
watBytes = T.pack . concatMap (printf "\\%02x") . BS.unpack

-- | A cell of more lines than a page of fiveLines holds.
tallCell :: T.Text
tallCell = T.replicate 400 "あ"

-- | G07042 at a row.
rowTooTall :: Int -> (T.Text, T.Text)
rowTooTall n = ("G07042", "表の " <> T.pack (show n) <> " 行目が見出しの行とともに一ページに収まりません")

-- | The numbers of the rows of the tables of plugins in diagnostics (root ADR 0637).
pluginTableRowTests :: [TestTree]
pluginTableRowTests =
  [ -- a table of no header row and a body of cells is not valid IR (Golem.Doc.Validate): the plugin's table has one
    testCase "root ADR 0637 I4: G07042 for the first body row of a table a plugin returns with a header row is row 2" $
      withSystemTempDirectory "golem-plugin-table" $ \dir -> do
        wat <- tablePluginAt dir (\call -> plainTable [AlignDefault] [[Text call "項"]] [[[Text call tallCell]]])
        pdfErrorsWith [("tb", wat)] (pluginDeclOf "tb" "") "@tbl\n" >>= (@?= [rowTooTall 2]),
    testCase "root ADR 0637 I5: G07042 for the first body row of a | table through a filter of a plugin is row 2" $
      pdfErrorsWith
        [("identity", "identity.wat")]
        (pluginDeclOf "identity" "" <> "\n[[filters]]\nplugin = \"identity\"\nfilter = \"same\"\nfiles = [\"a.gm\"]\n")
        ("| 項 |\n|---|\n| " <> tallCell <> " |\n")
        >>= (@?= [rowTooTall 2])
  ]

-- | The table style names of the tables of a.gm, and the codes of the diagnostics.
pluginTableStyles :: FilePath -> IO ([Maybe T.Text], [DiagnosticCode])
pluginTableStyles tmp = do
  (bs, ds) <- blocksOf tmp
  pure ([tableStyleName t | Block _ _ _ (TableBlock t) <- bs], map fst ds)

-- | @style before a block command of a plugin that returns one table (root ADR 0635).
styleTableTests :: [TestTree]
styleTableTests =
  [ testCase "root ADR 0635 I1: @style personal on a plugin's table of the table style other is personal" $
      withTablePlugin "@style personal\n@tbl\n" $ \tmp ->
        pluginTableStyles tmp >>= (@?= ([Just "personal"], [])),
    testCase "root ADR 0635 I2: @style of an unknown name on a plugin's table of the table style other is one G02318, and the table other" $
      withTablePlugin "@style nosuch\n@tbl\n" $ \tmp ->
        pluginTableStyles tmp >>= (@?= ([Just "other"], [DiagnosticCode "G02318"])),
    testCase "root ADR 0635 I4: a plugin's table without @style keeps its table style" $
      withTablePlugin "@tbl\n" $ \tmp ->
        pluginTableStyles tmp >>= (@?= ([Just "other"], []))
  ]

-- | Block commands of plugins (docs/adr/0122), with grid.wat.
blockCommandTests :: [TestTree]
blockCommandTests =
  [ testCase "@grid puts out the blocks of the plugin at the call" $
      withBlockProject [("gr", "grid.wat", "")] "@grid\n" $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        [(spanStart (blockSpan b), spanEnd (blockSpan b), [t | Paragraph _ is <- [blockBody b], Text _ t <- is]) | b <- bs] @?= [(0, 6, ["表"])],
    testCase "a block command is not an inline command, nor an inline command a block command" $
      withBlockProject [("gr", "grid.wat", ""), ("lookup", "lookup.wasm", "")] "[grid]\n\n@lookup x\n" $ \tmp -> do
        (_, ds) <- blocksOf tmp
        map fst ds @?= [DiagnosticCode "G02022", DiagnosticCode "G02009"],
    testCase "root ADR 0461 I4: @grid, [grid] and @nope after a plugin failed to load are G02282 each" $
      withBlockProject [("gr", "grid.wat", "data = { table = \"none.tsv\" }\n")] "@grid\n\n[grid]\n\n@nope\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        map diagCode (brDiagnostics r) @?= replicate 3 (DiagnosticCode "G02282") <> [DiagnosticCode "G06101", DiagnosticCode "G06102"],
    testCase "root ADR 0461 I4: two unknown inline commands after a plugin failed to load are G02282 twice" $
      withBlockProject [("gr", "grid.wat", "data = { table = \"none.tsv\" }\n")] "[nope] [nada]\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        [diagMessage d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G02282"]
          @?= [ "プラグインの誤りのため、この名前のコマンドがあるかを決められません: nope",
                "プラグインの誤りのため、この名前のコマンドがあるかを決められません: nada"
              ],
    testCase "root ADR 0459 I1: a block command of a plugin takes the next paragraph as its body" $ do
      let shape (bs, ds) = ([(blockLabel b, blockLang b, [t | Paragraph _ is <- [blockBody b], Text _ t <- is]) | b <- bs], ds)
      next <- withBlockProject [("gr", "grid.wat", "")] "@grid\n本文\n" (fmap shape . blocksOf)
      indented <- withBlockProject [("gr", "grid.wat", "")] "@grid\n  本文\n" (fmap shape . blocksOf)
      -- grid.wat reads no body: both forms pass the paragraph to it, and both fail alike
      next @?= indented
      assertBool "no G02011" (DiagnosticCode "G02011" `notElem` map fst (snd next)),
    testCase "root ADR 0473 I1, A2: a Wasm plugin receives only the next line-mode paragraph" $
      withBlockProject [("echo", "block-body-echo.wat", "")] "@manifest paragraph-separator=line\n\n@body-one\nAlpha\nBeta\n" $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        [(blockLabel b, blockLang b, st, [t | Text _ t <- is]) | b@(Block _ _ _ (Paragraph st is)) <- bs] @?= [(Nothing, Nothing, Nothing, ["Alpha"]), (Nothing, Nothing, Nothing, ["Beta"])]
        length bs @?= 2,
    testCase "root ADR 0473 I3, A2: a Wasm plugin receives both fenced line-mode paragraphs" $
      withBlockProject [("echo", "block-body-echo.wat", "")] "@manifest paragraph-separator=line\n\n@body-two\n:::\nAlpha\nBeta\n:::\n" $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        [(blockLabel b, blockLang b, st, [t | Text _ t <- is]) | b@(Block _ _ _ (Paragraph st is)) <- bs] @?= [(Nothing, Nothing, Nothing, ["Alpha"]), (Nothing, Nothing, Nothing, ["Beta"])]
        length bs @?= 2,
    testCase "root ADR 0461 I4, I5: a block command left unknown after a plugin failed to load is G02282, and G02011 as for a command that puts out blocks" $
      withBlockProject [("gr", "grid.wat", "data = { table = \"none.tsv\" }\n")] "@grid\n\n@nope\n本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G02011", DiagnosticCode "G02282", DiagnosticCode "G02282", DiagnosticCode "G06101", DiagnosticCode "G06102"],
    testCase "G06006: two plugins with the same block command" $
      withBlockProject [("a", "grid.wat", ""), ("b", "grid.wat", "")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06006", "複数のプラグインが同じブロックコマンドを提供しています: @grid（a、b）")]),
    testCase "a block command in a list item takes @label" $
      withBlockProject [("gr", "grid.wat", "")] "- 項目\n\n  @label t\n  @grid\n" $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        case map blockBody bs of
          [BulletList [ListItem _ [_, Block _ (Just "t") Nothing (Paragraph _ [Text _ "表"])]]] -> pure ()
          other -> assertFailure (show other)
  ]

{- | Overriding the built-in block commands (root ADR 0453): block-overrides
of the manifest, its errors, and a plugin's override with a listed import.
-}
blockOverrideTests :: [TestTree]
blockOverrideTests =
  [ testCase "root ADR 0453 I4: @separator calls the plugin of block-overrides" $
      withBlockProject [("sp", "block-separator.wat", "block-overrides = [\"separator\"]\n")] "@separator\n" $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        [[t | Paragraph _ is <- [blockBody b], Text _ t <- is] | b <- bs] @?= [["表"]],
    testCase "root ADR 0453 I7: a built-in block command not in block-overrides is G06007 once" $
      withBlockProject [("sp", "block-separator.wat", "")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06007", "組み込みのブロックコマンドと衝突しています（block-overrides で宣言してください）: sp.@separator")]),
    testCase "root ADR 0453 I7, root ADR 0547 I3: a fixed built-in block command is G06108 once, an error" $
      withBlockProject [("bb", "block-builtins.wat", "block-overrides = [\"separator\"]\n")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        map diagSeverity (brDiagnostics (withoutFollowOns r)) @?= [Error]
        atManifestTop r >>= (@?= [(DiagnosticCode "G06108", "上書きできない組み込みのブロックコマンドと衝突しています: bb.@frame")]),
    testCase "root ADR 0547 I2: an undeclared @separator and @frame are G06007 and G06108 once each" $
      withBlockProject [("bb", "block-builtins.wat", "")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        ds <- atManifestTop r
        sort ds
          @?= sort
            [ (DiagnosticCode "G06007", "組み込みのブロックコマンドと衝突しています（block-overrides で宣言してください）: bb.@separator"),
              (DiagnosticCode "G06108", "上書きできない組み込みのブロックコマンドと衝突しています: bb.@frame")
            ],
    testCase "root ADR 0453 I7: a fixed name in block-overrides is G06008 once" $
      withBlockProject [("bb", "block-builtins.wat", "block-overrides = [\"separator\", \"frame\"]\n")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06008", "上書きできる組み込みのブロックコマンドではありません: bb.@frame")]),
    testCase "root ADR 0453 I7: a name the plugin does not provide in block-overrides is G06008 once" $
      withBlockProject [("gr", "grid.wat", "block-overrides = [\"toc\"]\n")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06008", "プラグインが提供していないブロックコマンドを block-overrides に書いています: gr.@toc")]),
    testCase "root ADR 0453 I7: block-overrides is no key of overrides, nor overrides of block-overrides" $ do
      withBlockProject [("sp", "block-separator.wat", "overrides = [\"separator\"]\n")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        ds <- atManifestTop r
        sort (map fst ds) @?= [DiagnosticCode "G06007", DiagnosticCode "G06008"]
      withPlugins [("ov", "override-ruby.wat")] (pluginDeclOf "ov" "block-overrides = [\"ruby\"]\n") $ \tmp -> do
        r <- build (defaultOptions tmp)
        ds <- atManifestTop r
        sort (map fst ds) @?= [DiagnosticCode "G06007", DiagnosticCode "G06008"],
    testCase "root ADR 0471 I5: block-overrides = [\"note\"]: @note of each of two files calls the plugin" $
      withBlockProject [("nt", "block-note.wat", "block-overrides = [\"note\"]\n")] "@note\n" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"], tmChapters = ["a.gm", "b.gm"]}) <> pluginDeclOf "nt" "block-overrides = [\"note\"]\n")
        TIO.writeFile (tmp </> "b.gm") "本文。\n\n@note\n"
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        let paragraphs path = [[t | Paragraph _ is <- [blockBody b], Text _ t <- is] | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path, Just r <- [Map.lookup fid (evResults e)], b <- docBlocks (erDocument r)]
        paragraphs "a.gm" @?= [["表"]]
        paragraphs "b.gm" @?= [["本文。"], ["表"]]
        [(diagCode d, diagMessage d) | d <- evDiagnostics e] @?= [],
    testCase "root ADR 0471 I7: a plugin that provides frame is G06108 (root ADR 0547), and block-overrides = [\"frame\"] G06008" $ do
      withBlockProject [("bb", "block-builtins.wat", "block-overrides = [\"separator\"]\n")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06108", "上書きできない組み込みのブロックコマンドと衝突しています: bb.@frame")])
      withBlockProject [("bb", "block-builtins.wat", "block-overrides = [\"separator\", \"frame\"]\n")] "本文\n" $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06008", "上書きできる組み込みのブロックコマンドではありません: bb.@frame")]),
    testCase "root ADR 0471: a file that overrides @figure and @table reads none of their files" $
      withBlockProject [] "@import f.emet { figure, table }\n\n@figure a.png\n\n@table t.tsv\n" $ \tmp -> do
        BS.writeFile (tmp </> "f.emet") "@block\npub figure :: String -> Blocks\nfigure _ = block::paragraph (inline::text \"F\")\n\n@block\npub table :: String -> Blocks\ntable _ = block::paragraph (inline::text \"T\")\n"
        BS.writeFile (tmp </> "t.tsv") "a\tb\n1\t2\n"
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool "t.tsv is not read" ("t.tsv" `notElem` evTableFiles e)
        [(diagCode d, diagMessage d) | d <- evDiagnostics e] @?= []
        (bs, _) <- blocksOf tmp
        [[t | Paragraph _ is <- [blockBody b], Text _ t <- is] | b <- bs] @?= [["F"], ["T"]],
    testCase "root ADR 0453 I5: a plugin's override and a listed name are G02271 once, and @separator calls the plugin" $
      withBlockProject [("sp", "block-separator.wat", "block-overrides = [\"separator\"]\n")] "@import f.emet { separator }\n\n@separator\n" $ \tmp -> do
        BS.writeFile (tmp </> "f.emet") "@block\npub separator :: Blocks\nseparator = block::paragraph (inline::text \"EMET\")\n"
        (bs, ds) <- blocksOf tmp
        ds @?= [(DiagnosticCode "G02271", "プラグインのコマンドと同じ名前は取り込めません: separator")]
        [[t | Paragraph _ is <- [blockBody b], Text _ t <- is] | b <- bs] @?= [["表"]],
    testCase "root ADR 0453: golem lint counts a call of an overridden name as a use of the listed name (G05003)" $
      withBlockProject [] "@import f.emet { toc, bibliography }\n\n@toc\n" $ \tmp -> do
        BS.writeFile (tmp </> "f.emet") "@block\npub toc :: Blocks\ntoc = block::paragraph (inline::text \"T\")\n\n@block\npub bibliography :: Blocks\nbibliography = block::paragraph (inline::text \"B\")\n"
        (_, ds) <- lintProject (diskFiles tmp) Dev False True tmp
        [(diagCode d, diagMessage d) | d <- ds, diagCode d `elem` [DiagnosticCode "G05003", DiagnosticCode "G02270"]] @?= [(DiagnosticCode "G05003", "使われていない import の名前です: bibliography")]
  ]

{- | A one-chapter project, a.gm, for PDF, HTML and EPUB with the fake
fonts, and the sample plugin bar-chart (docs/adr/0123) declared as bc
with the data sales.
-}
withBarChart :: T.Text -> (FilePath -> IO a) -> IO a
withBarChart source k = withSystemTempDirectory "golem-chart" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf", "html", "epub"]}) <> pluginDeclOf "bc" "data = { sales = \"sales.tsv\" }\n")
  BS.writeFile (tmp </> "style.toml") (withBodyFont horizontalStyle)
  TIO.writeFile (tmp </> "a.gm") source
  writeFiles tmp (("sales.tsv", TE.encodeUtf8 "月\t売上\n1月\t12\n2月\t30\n") : fakeFontFiles)
  lockIn [("bc", "bar-chart.wasm")] tmp (k tmp)

-- | The SVG bar-chart draws for 12 and 30.
chartSvg :: BS.ByteString
chartSvg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 400 200\" width=\"400\" height=\"200\"><rect x=\"20\" y=\"120\" width=\"160\" height=\"80\" fill=\"#404040\"/><rect x=\"220\" y=\"0\" width=\"160\" height=\"200\" fill=\"#404040\"/><rect x=\"0\" y=\"199\" width=\"400\" height=\"1\" fill=\"#000000\"/></svg>"

-- | Where HTML and EPUB put it.
chartPath :: FilePath
chartPath = "images/golem-plugin/" <> concatMap (printf "%02x") (BS.unpack (sha256 chartSvg)) <> ".svg"

-- | The figures of plugins (docs/adr/0123).
pluginFigureTests :: [TestTree]
pluginFigureTests =
  [ testCase "a bar chart of a plugin is a figure with a number, in PDF, HTML and EPUB" $
      withBarChart "# 章\n\n@label c\n@bar-chart sales alt=\"売上の棒グラフ\"\n  月ごとの売上\n\n[ref-number c]\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optFonts = fakeProvider}
        filter isError (brDiagnostics r) @?= []
        BS.readFile (tmp </> "build/html" </> chartPath) >>= (@?= chartSvg)
        page <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack page) (T.pack chartPath `T.isInfixOf` page)
        epubs <- filter (".epub" `isSuffixOf`) <$> listDirectory (tmp </> "build/epub")
        case epubs of
          [f] -> do
            a <- toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub" </> f)
            fmap (BL.toStrict . fromEntry) (findEntryByPath ("OEBPS/" <> chartPath) a) @?= Just chartSvg
          other -> assertFailure (show other)
        assertBool "a PDF" (any (".pdf" `isSuffixOf`) (brWritten r))
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        fmap (Map.size . bookFigures) (evBook e) @?= Just 1,
    testCase "the same input gives the same PDF, twice" $
      withBarChart "# 章\n\n@bar-chart sales alt=\"x\"\n" $ \tmp -> do
        let pdfOf = do
              r <- build (defaultOptions tmp) {optFonts = fakeProvider, optTargets = Just [TargetPdf]}
              case filter (".pdf" `isSuffixOf`) (brWritten r) of
                [p] -> BS.readFile p
                ps -> assertFailure (show ps)
        a <- pdfOf
        b <- pdfOf
        a @?= b,
    testCase "the source of a plugin's image written in @figure is a URL, G02060" $
      withBarChart ("@figure \"golem-plugin-image://" <> T.pack (drop (length ("images/golem-plugin/" :: String)) chartPath) <> "\" alt=x\n") $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        map diagCode (evDiagnostics e) @?= [DiagnosticCode "G02060"],
    testCase "the errors of the plugin give no figure" $
      withBarChart "@bar-chart sales\n" $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        map diagCode (evDiagnostics e) @?= [DiagnosticCode "bc/alt"],
    testCase "root ADR 0430 I1, I3: G08102: a figure of the source where HTML and EPUB put the images of plugins" $
      withBarChart "# 章\n\n@figure ./images/golem-plugin/x.svg alt=x\n" $ \tmp -> do
        writeFiles tmp [("images/golem-plugin/x.svg", chartSvg)]
        r <- build (defaultOptions tmp) {optFonts = fakeProvider}
        [(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d]
          @?= [(DiagnosticCode "G08102", "図版の画像の出力のパスが、プラグインの画像を置くフォルダ images/golem-plugin と重なります: ./images/golem-plugin/x.svg")]
        assertBool "no HTML" (not (any (("build/html/" `T.isInfixOf`) . T.pack) (brWritten r)))
        assertBool "a PDF" (any (".pdf" `isSuffixOf`) (brWritten r)),
    testCase "root ADR 0430 I1, I3: G08102 for a figure at images/golem-plugin/a.png" $
      withBarChart "# 章\n\n@figure ./images/golem-plugin/a.png alt=x\n" $ \tmp -> do
        writeFiles tmp [("images/golem-plugin/a.png", "\x89PNG\r\n\x1a\n")]
        r <- build (defaultOptions tmp) {optFonts = fakeProvider}
        [(diagCode d, diagMessage d) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08102"]
          @?= [(DiagnosticCode "G08102", "図版の画像の出力のパスが、プラグインの画像を置くフォルダ images/golem-plugin と重なります: ./images/golem-plugin/a.png")],
    testCase "root ADR 0430 I3: no G08102 for a figure under images/golem-plugin-x/" $
      withBarChart "# 章\n\n@figure ./images/golem-plugin-x/x.svg alt=x\n" $ \tmp -> do
        writeFiles tmp [("images/golem-plugin-x/x.svg", chartSvg)]
        r <- build (defaultOptions tmp) {optFonts = fakeProvider}
        [diagCode d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08102"] @?= [],
    testCase "root ADR 0430 I3: no G08102 for a figure out of images/golem-plugin" $
      withBarChart "# 章\n\n@figure ./images/x.svg alt=x\n" $ \tmp -> do
        writeFiles tmp [("images/x.svg", chartSvg)]
        r <- build (defaultOptions tmp) {optFonts = fakeProvider}
        [diagCode d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08102"] @?= []
  ]

-- | The context of the book a plugin asks for (docs/adr/0121).
contextTests :: [TestTree]
contextTests =
  [ testCase "G06105: a plugin that asks for context Golem does not have" $
      withDescribedDatum "\\a3\\64data\\81\\65table\\68commands\\81\\65datum\\67context\\82\\68language\\65media" 53 "" "本文\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06105", "lk: Golem が渡せない文脈を求めています: language、media（渡せる文脈: vertical-numbers、writing-mode）")]),
    testCase "the LSP watches style.toml when a plugin asks for context, and not otherwise" $ do
      withDescribedDatum "\\a3\\64data\\81\\65table\\68commands\\81\\65datum\\67context\\81\\6cwriting-mode" 51 "" "本文\n" [] $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool (show (evTableFiles e)) ("style.toml" `elem` evTableFiles e)
      withLocal "path = \"plugins/datum.wasm\"\n" "本文\n" [] $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool (show (evTableFiles e)) ("style.toml" `notElem` evTableFiles e),
    testCase "the context is the writing mode of [page] and [numbers] vertical, with their defaults" $ do
      let ctxOf t = either (assertFailure . show) (pure . hostContext) (parseStyle (FileId 0) t)
      ctxOf "" >>= (@?= HostContext "horizontal" "kanji")
      ctxOf (TE.decodeUtf8 pdfStyle) >>= (@?= HostContext "vertical" "kanji")
      ctxOf (TE.decodeUtf8 pdfStyle <> "\n[numbers]\nvertical = \"tcy\"\n") >>= (@?= HostContext "vertical" "tcy")
  ]

{- | A one-chapter project, a.gm, in a style, with a sample plugin of
extensions/ (docs/adr/0106) declared under its own name with the given
keys after its url, the given extra text of the manifest, and the given
files.
-}
withSample :: BS.ByteString -> T.Text -> BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withSample style name decl extra source files k = withSystemTempDirectory "golem-sample" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf (TE.encodeUtf8 name) decl <> extra)
  BS.writeFile (tmp </> "style.toml") style
  TIO.writeFile (tmp </> "a.gm") source
  writeFiles tmp files
  lockIn [(name, T.unpack name <> ".wasm")] tmp (k tmp)

-- | 'horizontalStyle' in vertical writing.
verticalStyle :: BS.ByteString
verticalStyle = TE.encodeUtf8 (T.replace "writing-mode = \"horizontal\"" "writing-mode = \"vertical\"" (TE.decodeUtf8 horizontalStyle))

-- | The inlines in a short form: a text as it is, a number of the style tcy as #n, a tcy as [tcy: t].
shapes :: [Inline] -> [T.Text]
shapes = map $ \case
  Text _ t -> t
  i@(Tcy _ (TcyNumber _)) -> "#" <> inlineText i
  i@Number {} -> "number " <> inlineText i
  Tcy _ (TcyLiteral t) -> "[tcy: " <> t <> "]"
  Warichu _ t -> "[warichu: " <> t <> "]"
  Upright _ t -> "[upright: " <> t <> "]"
  CharStyle _ s xs -> "[" <> s <> ": " <> T.concat (shapes xs) <> "]"
  _ -> "?"

{- | The sample plugin kansuji overrides number-text (docs/adr/0125), with
the integration tests of docs/adr/0110, 0112 and 0121 that need it.
-}
kansujiTests :: [TestTree]
kansujiTests =
  [ testCase "integers, decimals, fractions and negative numbers in kanji in vertical writing" $
      kansuji verticalStyle "[number-text 123]、[number-text 12]、[number-text 123 style=kanji-digits]、[number-text [= 3.14]]、[number-text [= 2 / 3]]、[number-text [= -3]]、[number-text [= 3.0]]\n" $ \r ->
        -- the text of the plugin and the text around it are one text node
        r @?= (["百二十三、十二、一二三、三・一四、三分の二、マイナス三、三"], []),
    testCase "the words -3 and 3.14 reach the plugin as numbers (docs/adr/0111)" $
      kansuji verticalStyle "[number-text -3]、[number-text 3.14]\n" $ \r ->
        r @?= (["マイナス三、三・一四"], []),
    testCase "style=tcy gives the number node, and form=fraction a fraction" $
      kansuji verticalStyle "[number-text 12 style=tcy][number-text [= 0.5] form=fraction]\n" $ \r ->
        r @?= (["#12", "二分の一"], []),
    testCase "the default style is [numbers] vertical of style.toml, the context vertical-numbers (docs/adr/0121)" $
      kansuji (verticalStyle <> "\n[numbers]\nvertical = \"auto\"\n") "[number-text 12]と[number-text 120]\n" $ \r ->
        r @?= (["#12", "と百二十"], []),
    testCase "in horizontal writing an integer is the number node and a rational is in Arabic numerals (the context writing-mode)" $
      kansuji horizontalStyle "[number-text 123]、[number-text [= 3.14]]、[number-text [= 2 / 3]]、[number-text [= -3]]、[number-text 12 style=kanji]\n" $ \r ->
        r @?= (["number 123", "、3.14、2/3、", "number -3", "、", "number 12"], []),
    testCase "style.toml is watched, since kansuji asks for its context (docs/adr/0121)" $
      withSample verticalStyle "kansuji" "overrides = [\"number-text\"]\n" "" "x\n" [] $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool (show (evTableFiles e)) ("style.toml" `elem` evTableFiles e),
    testCase "style.toml is not watched for lookup, which asks for no context (docs/adr/0121)" $
      withDataPlugin "lookup.wasm" "data = { table = \"w.tsv\" }\n" "x\n" [("w.tsv", "key\tv\n")] $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool (show (evTableFiles e)) ("style.toml" `notElem` evTableFiles e),
    testCase "a word that is no number: the diagnostic of the plugin, with the name of its declaration (docs/adr/0108)" $
      kansuji verticalStyle "[number-text abc]\n" $ \r ->
        r @?= ([], [(DiagnosticCode "kansuji/not-number", "number-text には数を渡します: abc")]),
    testCase "G02091: an integer past int64 does not reach the plugin (golem-doc ADR 0006)" $
      kansuji verticalStyle "[number-text 9223372036854775808][number-text [= 1 / 9223372036854775808]]\n" $ \r ->
        second (map fst) r @?= ([], [DiagnosticCode "G02091", DiagnosticCode "G02091"]),
    testCase "*[expr] and **[expr] are expanded into the arguments of the plugin (docs/adr/0110, 0112)" $
      kansuji verticalStyle "[number-text *[[123]]]と[number-text 12 **[{style: \"tcy\"}]]\n" $ \r ->
        r @?= (["百二十三と", "#12"], []),
    testCase "G02111, G02112 and G02077: a spread of the wrong type, and a key twice, where the first key is used (docs/adr/0110, 0112)" $
      mapM_
        (\(source, out, code) -> kansuji verticalStyle source $ \r -> second (map fst) r @?= (out, [DiagnosticCode code]))
        [ ("[number-text *[12]]\n", [], "G02111"),
          ("[number-text 12 **[[1]]]\n", [], "G02112"),
          ("[number-text 12 style=kanji **[{style: \"tcy\"}]]\n", ["十二"], "G02077")
        ],
    testCase "the largest int64 in kanji" $
      kansuji verticalStyle "[number-text 9223372036854775807]\n" $ \r ->
        r @?= (["九百二十二京三千三百七十二兆三百六十八億五千四百七十七万五千八百七"], [])
  ]
  where
    kansuji style source k =
      withSample style "kansuji" "overrides = [\"number-text\"]\n" "" source [] $ \tmp ->
        lookedUp Map.empty tmp >>= \(is, ds) -> k (shapes is, ds)

-- | The sample filter auto-tcy (docs/adr/0128), with the integration test of docs/adr/0121 that needs it.
autoTcyTests :: [TestTree]
autoTcyTests =
  [ testCase "two digits and !? in tate-chu-yoko, 3.14 and 123 left alone" $
      autoTcy verticalStyle "" "第12回、本当か!?、3.14、123、[strong: 34]\n" $ \r ->
        r @?= (["第", "#12", "回、本当か", "[tcy: !?]", "、3.14、123、", "[strong: #34]"], []),
    testCase "a chunk across nodes is left alone with a warning" $
      autoTcy verticalStyle "" "[strong: 1]2\n" $ \r ->
        r @?= (["[strong: 1]", "2"], [(DiagnosticCode "auto-tcy/split", "ノードの境をまたぐので縦中横にしませんでした: 12。[tcy: ...] か [number-text ... style=tcy] で書いてください")]),
    testCase "the warning is a warning, not an error" $
      withSample verticalStyle "auto-tcy" "" filters "[strong: 1]2\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp)
        [(diagCode d, diagSeverity d) | d <- brDiagnostics r] @?= [(DiagnosticCode "auto-tcy/split", Warning)],
    testCase "in horizontal writing the filter changes nothing and warns of nothing (the context writing-mode)" $
      autoTcy horizontalStyle "" "第12回、本当か!?、[strong: 1]2\n" $ \r ->
        r @?= (["第12回、本当か!?、", "[strong: 1]", "2"], []),
    testCase "code and an explicit tcy are not rewritten" $
      autoTcy verticalStyle "" "[code: 12][tcy: !?]\n" $ \r ->
        r @?= (["[code: 12]", "[tcy: !?]"], []),
    testCase "the data config chooses the counts of digits and the marks" $
      autoTcy verticalStyle "data = { config = \"tcy.conf\" }\n" "12と123と!!!\n" $ \r ->
        r @?= (["12と", "#123", "と", "[tcy: !!!]"], []),
    testCase "root ADR 0582, root ADR 0602: a manuscript with the kerns, the units and the font scopes passes through the filter as it is" $ do
      kaomoji <- BS.readFile (".." </> ".." </> "extensions" </> "kaomoji.emet")
      let source =
            T.unlines
              [ "@import kaomoji.emet { kaomoji }",
                "",
                "あ[kern 0.1zw]い[fill]う[distribute 5zw: 二字][distribute 3mm: 二字]え[ivs \"U+E0100\": 葛][ivs \"U+E0100\" fallback=\"葛\": 葛]",
                "",
                "お[hide: 秘密]か[outline: 輪郭]き[kaomoji: (^_^)]く[q: 引用]け[font-fallback pdf=:body : 字]",
                "",
                "| a | b |",
                "|---|---|",
                "| 1 | [join-left] |",
                "| [join-up] | [join-left] |"
              ]
          read' extra = withSample horizontalStyle "auto-tcy" "" extra source [("kaomoji.emet", kaomoji)] $ \tmp -> do
            e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
            pure (map diagCode (evDiagnostics e), [map (withoutRuleRow . blockBody) (docBlocks (erDocument r)) | r <- Map.elems (evResults e)])
          -- the host does not send this one to a plugin (root ADR 0637)
          withoutRuleRow = \case
            TableBlock t -> TableBlock t {tableRuleRow = False}
            b -> b
      plain <- read' ""
      fst plain @?= []
      read' filters >>= (@?= plain),
    -- docs/adr/0162
    testCase "the filters of .emet and of plugins apply in the order of [[filters]]" $ do
      let emet =
            TE.encodeUtf8 . T.unlines $
              [ "",
                "",
                "@filter\npub add :: Blocks -> Blocks",
                "add bs = bs ++ block::paragraph (inline::text \"12\")",
                "",
                "@filter\npub count :: Blocks -> Blocks",
                "count bs = bs ++ block::paragraph (inline::text (String.fromInt (List.length (List.select isTcy (List.concatMap inlinesOf bs)))))",
                "",
                "inlinesOf :: Block -> Inlines",
                "inlinesOf (Paragraph _ xs) = xs",
                "inlinesOf _ = []",
                "",
                "isTcy :: Inline -> Bool",
                "isTcy (Tcy (TcyNumber _)) = True",
                "isTcy _ = False"
              ]
          function name = "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"" <> name <> "\"\nfiles = [\"a.gm\"]\n"
          ordered first = withSample verticalStyle "auto-tcy" "" (first <> function "count") "本文。\n" [("f.emet", emet)] $ \tmp ->
            lookedUp Map.empty tmp >>= \(is, ds) -> pure (shapes is, ds)
      ordered (function "add" <> filters) >>= (@?= (["本文。", "#12", "1"], []))
      ordered (filters <> function "add") >>= (@?= (["本文。", "12", "0"], [])),
    testCase "root ADR 0398 A3 I8: separators expand once after Emet and plugin filters in either order" $ do
      let emet =
            TE.encodeUtf8 . T.unlines $
              [ "",
                "",
                "@filter\npub add :: Blocks -> Blocks",
                "add bs = bs ++ block::paragraph (inline::text \"12\") ++ block::separator :default"
              ]
          definition = "@block\npub scene :: Blocks\nscene = block::paragraph (inline::text \"12\")\n"
          style = verticalStyle <> "\n[separators.default]\nfunction = \"scene.emet\"\ncommand = \"scene\"\n"
          function = "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"add\"\nfiles = [\"a.gm\"]\n"
          ordered order = withSample style "auto-tcy" "" order "本文。\n---\n" [("f.emet", emet), ("scene.emet", definition)] $ \tmp -> do
            e <- evaluateProjectWith (diskFiles tmp) Map.empty Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
            let s0Names = [name | r <- Map.elems (evResults e), b <- docBlocks (erDocument r), Separator name <- [blockBody b]]
                blocks = [b | assembled <- maybe [] pure (evBook e), doc <- bookDocs assembled, b <- docBlocks doc]
                inls = [i | b <- blocks, Paragraph _ is <- [blockBody b], i <- is]
                s1Names = [name | b <- blocks, Separator name <- [blockBody b]]
            s0Names @?= ["default", "default"]
            s1Names @?= []
            pure (shapes inls, [(diagCode d, diagMessage d) | d <- evDiagnostics e])
      ordered (function <> filters) >>= (@?= (["本文。", "12", "#12", "12"], []))
      ordered (filters <> function) >>= (@?= (["本文。", "12", "12", "12"], [])),
    testCase "an error of the config points at the top of the file, in horizontal writing too" $
      withSample horizontalStyle "auto-tcy" "data = { config = \"bad.conf\" }\n" filters "12\n" [("bad.conf", "digits = 9\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        [(diagCode d, diagSpan d) | d <- brDiagnostics r] @?= [(DiagnosticCode "auto-tcy/config-digits", topOf' r)]
  ]
  where
    filters = "\n[[filters]]\nplugin = \"auto-tcy\"\nfilter = \"auto-tcy\"\nfiles = [\"a.gm\"]\n"
    autoTcy style decl source k =
      withSample style "auto-tcy" decl filters source [("tcy.conf", "digits = 3\nmarks = !!!\n")] $ \tmp ->
        lookedUp Map.empty tmp >>= \(is, ds) -> k (shapes is, ds)
    topOf' r = fromMaybe (error "no a.gm") (topOf r "a.gm")

{- | A one-chapter project, a.gm, with the sample plugin tsv-table
(docs/adr/0129) declared as tt with the data the declaration gives.
-}
withTsvTable :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withTsvTable decl source files k = withSystemTempDirectory "golem-tsv" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf "tt" decl)
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  TIO.writeFile (tmp </> "a.gm") source
  writeFiles tmp files
  lockIn [("tt", "tsv-table.wasm")] tmp (k tmp)

-- | A table without its spans: the alignments and the texts of the cells.
tableShape :: BlockBody -> Maybe (String, [[T.Text]], [[[T.Text]]])
tableShape = \case
  TableBlock Table {tableAligns = al, tableHeader = h, tableRows = rows} -> Just (show al, map texts h, map (map texts) rows)
  _ -> Nothing

salesTsv :: BS.ByteString
salesTsv = TE.encodeUtf8 "品目\t数\t備考\n\"りんご\"\t12\t\nみかん\t3\t\\x\n"

{- | The sample plugin tsv-table (docs/adr/0129), with the integration
tests of docs/adr/0110, 0119 and 0122 that need it.
-}
tsvTableTests :: [TestTree]
tsvTableTests =
  [ testCase "@tsv-table makes the table @table makes of the same TSV, with align (docs/adr/0110)" $
      withTsvTable "data = { sales = \"data/sales.tsv\" }\n" "@tsv-table sales align=left,right,center\n\n@table data/sales.tsv align=left,right,center\n" [("data/sales.tsv", salesTsv)] $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        case map (tableShape . blockBody) bs of
          [Just a, Just b] -> do
            a @?= b
            a @?= ("[AlignLeft,AlignRight,AlignCenter]", [["品目"], ["数"], ["備考"]], [[["\"りんご\""], ["12"], []], [["みかん"], ["3"], ["\\x"]]])
          other -> assertFailure (show other),
    testCase "the nodes of the table are at the call (docs/adr/0122)" $
      withTsvTable "data = { sales = \"s.tsv\" }\n" "@tsv-table sales\n" [("s.tsv", "a\nb\n")] $ \tmp -> do
        (bs, _) <- blocksOf tmp
        case bs of
          [Block sp _ _ (TableBlock Table {tableHeader = [[Text csp "a"]], tableRows = [[[Text rsp "b"]]]})] -> do
            (spanStart sp, spanEnd sp) @?= (0, 17)
            csp @?= sp
            rsp @?= sp
          other -> assertFailure (show other),
    testCase "data of any name: two tables of two files, typeset to text (docs/adr/0119)" $
      withTsvTable "data = { sales = \"s.tsv\", costs = \"c.tsv\" }\n" "@tsv-table sales\n\n@tsv-table costs\n" [("s.tsv", TE.encodeUtf8 "売上\n100\n"), ("c.tsv", TE.encodeUtf8 "費用\n40\n")] $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        map (tableShape . blockBody) bs @?= [Just ("[AlignDefault]", [["売上"]], [[["100"]]]), Just ("[AlignDefault]", [["費用"]], [[["40"]]])]
        r <- build (defaultOptions tmp)
        brDiagnostics r @?= []
        out <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        map (`T.isInfixOf` out) ["売上", "100", "費用", "40"] @?= [True, True, True, True],
    testCase "@label gives the table its label" $
      withTsvTable "data = { sales = \"s.tsv\" }\n" "@label t\n@tsv-table sales\n" [("s.tsv", "a\n")] $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        map blockLabel bs @?= [Just "t"],
    testCase "a table in a list item" $
      withTsvTable "data = { sales = \"s.tsv\" }\n" "- 項目\n\n  @tsv-table sales\n" [("s.tsv", "a\n")] $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        case map blockBody bs of
          [BulletList [ListItem _ [_, Block _ _ _ (TableBlock _)]]] -> pure ()
          other -> assertFailure (show other),
    testCase "the errors of the TSV are the plugin's, at the call, and give no table" $
      withTsvTable "data = { sales = \"s.tsv\" }\n" "@tsv-table sales\n\n@tsv-table costs\n" [("s.tsv", "a\tb\n1\n")] $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        bs @?= []
        ds
          @?= [ (DiagnosticCode "tt/cells", "sales の 2 行目のセルの数が見出しの行と違います（見出しの行は 2、この行は 1）"),
                (DiagnosticCode "tt/no-data", "manifest.toml の data にない名前です: costs")
              ],
    testCase "a name of data that is not a name is G06102 for a plugin of any name (docs/adr/0119)" $
      withTsvTable "data = { Sales = \"s.tsv\" }\n" "x\n" [("s.tsv", "a\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [DiagnosticCode "G06102"]) . map fst,
    testCase "[tsv-table] is an unknown command; @lookup an unknown block command" $
      withTsvTable "data = { sales = \"s.tsv\" }\n" "[tsv-table sales]\n\n@lookup x\n" [("s.tsv", "a\n")] $ \tmp -> do
        (_, ds) <- blocksOf tmp
        map fst ds @?= [DiagnosticCode "G02022", DiagnosticCode "G02009"],
    testCase "G06006: two plugins with the same block command" $
      withSystemTempDirectory "golem-tsv" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf "t1" "" <> pluginDeclOf "t2" "")
        BS.writeFile (tmp </> "style.toml") horizontalStyle
        TIO.writeFile (tmp </> "a.gm") "x\n"
        lockIn [("t1", "tsv-table.wasm"), ("t2", "tsv-table.wasm")] tmp $ do
          r <- build (defaultOptions tmp)
          atManifestTop r >>= (@?= [(DiagnosticCode "G06006", "複数のプラグインが同じブロックコマンドを提供しています: @tsv-table（t1、t2）")]),
    testCase "data of 64 MiB reaches the plugin, which reports its own limit" $
      withTsvTable "data = { big = \"big.tsv\" }\n" "@tsv-table big\n" [] $ \tmp -> do
        BS.writeFile (tmp </> "big.tsv") (BS.replicate (fromIntegral maxDataBytes) 0x61)
        (bs, ds) <- blocksOf tmp
        bs @?= []
        map fst ds @?= [DiagnosticCode "tt/limit"],
    -- docs/adr/0129: about 7.2e8 of the 1e9 instructions of a call
    testCase "the largest TSV the plugin takes, of Japanese text, stays within the fuel" $ do
      let cellOf r c = T.pack ("c" <> show r <> "-" <> show c) <> T.replicate 52 "あ"
          tsv = TE.encodeUtf8 (T.unlines [T.intercalate "\t" [cellOf r c | c <- [1 .. 5 :: Int]] | r <- [1 .. 10000 :: Int]])
      assertBool (show (BS.length tsv)) (BS.length tsv <= 8 * 1024 * 1024 && BS.length tsv > 8 * 1000 * 1000)
      withTsvTable "data = { big = \"big.tsv\" }\n" "@tsv-table big\n" [("big.tsv", tsv)] $ \tmp -> do
        (bs, ds) <- blocksOf tmp
        ds @?= []
        map (fmap (\(_, h, rows) -> (length h, length rows)) . tableShape . blockBody) bs @?= [Just (5, 9999)],
    testCase "root ADR 0461 I4: the block command and the inline command after a plugin fails to load are G02282 each" $
      withTsvTable "data = { sales = \"none.tsv\" }\n" "@tsv-table sales\n\n[tsv-table sales]\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp)
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G02282", DiagnosticCode "G02282", DiagnosticCode "G06101"],
    testCase "the table is built to text" $
      withTsvTable "data = { sales = \"s.tsv\" }\n" "@tsv-table sales\n" [("s.tsv", salesTsv)] $ \tmp -> do
        r <- build (defaultOptions tmp)
        filter isError (brDiagnostics r) @?= []
        out <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack out) ("みかん" `T.isInfixOf` out)
  ]

{- | A small CBOR encoder for the responses of check-data.wat: arrays,
text strings, small unsigned integers and null.
-}
data Cbor = CArr [Cbor] | CText T.Text | CUInt Int | CNull

cborBytes :: Cbor -> BS.ByteString
cborBytes = \case
  CArr xs -> headOf 0x80 (length xs) <> foldMap cborBytes xs
  CText t -> let b = TE.encodeUtf8 t in headOf 0x60 (BS.length b) <> b
  CUInt n -> headOf 0x00 n
  CNull -> BS.singleton 0xf6
  where
    headOf major n
      | n < 24 = BS.singleton (fromIntegral (major + n))
      | n < 256 = BS.pack [fromIntegral (major + 24), fromIntegral n]
      | otherwise = BS.pack [fromIntegral (major + 25), fromIntegral (n `div` 256), fromIntegral (n `mod` 256)]

{- | A one-chapter project, a.gm, with check-data.wat built into
plugins/check.wasm and declared as lk (docs/adr/0120), with the data
table = "t.tsv" and the given files. The plugin provides the command
shout and takes the data table; it answers golem_invoke and
golem_check_data with the given responses.
-}
withChecker :: BS.ByteString -> [Cbor] -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withChecker invoke check source files k = withSystemTempDirectory "golem-check" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> "\n[plugins.lk]\npath = \"plugins/check.wasm\"\ndata = { table = \"t.tsv\" }\n")
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  TIO.writeFile (tmp </> "a.gm") source
  src <- TIO.readFile "../golem-plugin/test/plugins/check-data.wat"
  let describe = BS.concat [BS.pack [0xa2], cborBytes (CText "commands"), cborBytes (CArr [CText "shout"]), cborBytes (CText "data"), cborBytes (CArr [CText "table"])]
      checkB = cborBytes (CArr check)
      escape = T.pack . concatMap (\w -> '\\' : hex2 w) . BS.unpack
      hex2 w = [digit (w `div` 16), digit (w `mod` 16)]
      digit d = "0123456789abcdef" !! fromIntegral d
      filled =
        T.replace "{{DESCRIBE}}" (escape describe)
          . T.replace "{{DESCRIBE_LEN}}" (T.pack (show (BS.length describe)))
          . T.replace "{{RESPONSE}}" (escape invoke)
          . T.replace "{{RESPONSE_LEN}}" (T.pack (show (BS.length invoke)))
          . T.replace "{{CHECK}}" (escape checkB)
          . T.replace "{{CHECK_LEN}}" (T.pack (show (BS.length checkB)))
          $ src
  wasm <- watToWasm filled >>= either (assertFailure . T.unpack) pure
  writeFiles tmp (("plugins/check.wasm", wasm) : files)
  k tmp

-- | [[], []]: no inlines and no diagnostics.
emptyAnswer :: BS.ByteString
emptyAnswer = cborBytes (CArr [CArr [], CArr []])

{- | An answer with a diagnostic at a span of no request, G06009 if a
command is called at all.
-}
calledAnswer :: BS.ByteString
calledAnswer = cborBytes (CArr [CArr [], CArr [CArr [CText "called", CUInt 1, CArr [CUInt 99, CUInt 0, CUInt 0], CText "m"]]])

-- | A data-diagnostic of golem_check_data.
dataDiag :: T.Text -> Int -> T.Text -> Maybe Int -> T.Text -> Cbor
dataDiag code sev name = noNameDiag' code sev (CText name)

-- | A data-diagnostic of golem_check_data with a null name (docs/adr/0136).
noNameDiag :: T.Text -> Int -> Maybe Int -> T.Text -> Cbor
noNameDiag code sev = noNameDiag' code sev CNull

noNameDiag' :: T.Text -> Int -> Cbor -> Maybe Int -> T.Text -> Cbor
noNameDiag' code sev name line msg = CArr [CText code, CUInt sev, name, maybe CNull CUInt line, CText msg]

-- | Where each diagnostic of a build points: the file, the line and the column, as rendered.
pointedAt :: BuildResult -> [T.Text]
pointedAt r = filter (not . T.null) [l | l <- T.lines (renderHuman (brSources r) (brDiagnostics r)), ": error[" `T.isInfixOf` l || ": warning[" `T.isInfixOf` l]

-- | The check of a plugin's data at load (docs/adr/0120).
checkDataTests :: [TestTree]
checkDataTests =
  [ testCase "an error of golem_check_data points at its line of the file of the data, once, and no command runs; each call is G02282" $
      withChecker calledAnswer [dataDiag "tsv-columns" 0 "table" (Just 2) "欄の数が違います"] "[shout]\n\n[shout]\n\n[shout]\n" [("t.tsv", "a\tb\nc\nd\te\n")] $ \tmp -> do
        r0 <- build (defaultOptions tmp)
        let r = withoutFollowOns r0
        followOns r0 @?= 3
        pointedAt r @?= ["t.tsv:2:1: error[lk/tsv-columns]: 欄の数が違います"]
        map (spanStart . diagSpan) (brDiagnostics r) @?= [4]
        map (Just . spanFile . diagSpan) (brDiagnostics r) @?= [sourceFileId r "t.tsv"],
    testCase "an error of the data is reported in a book that calls no command" $
      withChecker calledAnswer [dataDiag "tsv-columns" 0 "table" (Just 2) "欄の数が違います"] "本文\n" [("t.tsv", "a\tb\nc\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        pointedAt r @?= ["t.tsv:2:1: error[lk/tsv-columns]: 欄の数が違います"],
    testCase "root ADR 0461 I4: G02282 in place of G02022 after an error of the data" $
      withChecker calledAnswer [dataDiag "tsv-empty" 0 "table" Nothing "空です"] "[shout]\n" [("t.tsv", "")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        pointedAt r @?= ["a.gm:1:2: error[G02282]: プラグインの誤りのため、この名前のコマンドがあるかを決められません: shout", "t.tsv:1:1: error[lk/tsv-empty]: 空です"],
    testCase "a warning of the data: the plugin loads and its commands run" $
      withChecker emptyAnswer [dataDiag "tsv-blank" 1 "table" (Just 1) "空の行です"] "[shout]\n" [("t.tsv", "\na\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        pointedAt r @?= ["t.tsv:1:1: warning[lk/tsv-blank]: 空の行です"],
    testCase "the commands of a plugin with nothing to report run" $
      withChecker calledAnswer [] "[shout]\n" [("t.tsv", "a\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G06009"],
    testCase "an error with a null name is at the top of manifest.toml, once, and no command runs (docs/adr/0136)" $
      withChecker calledAnswer [noNameDiag "no-data" 0 Nothing "データを渡してください"] "[shout]\n\n[shout]\n" [("t.tsv", "a\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "lk/no-data", "データを渡してください")]),
    testCase "G06009: a name the plugin was not given, a line out of the file, a code of the wrong form" $
      mapM_
        ( \(d, why) -> withChecker emptyAnswer [d] "本文\n" [("t.tsv", "a\nb\n")] $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= [(DiagnosticCode "G06009", "lk.golem_check_data: プラグインの出力が不正です: " <> why)])
        )
        [ (dataDiag "x" 0 "other" Nothing "m", "渡していないデータの名前です: other"),
          (dataDiag "x" 0 "table" (Just 3) "m", "データの行がありません: table: 3"),
          (dataDiag "Lookup/x" 0 "table" Nothing "m", "診断のコードの形が不正です: Lookup/x"),
          (noNameDiag "x" 0 (Just 1) "m", "データの名前のない診断に行があります")
        ]
  ]

-- | Data of any name (docs/adr/0119).
anyDataTests :: [TestTree]
anyDataTests =
  [ testCase "a plugin that declares * takes data of names the project chooses" $
      withAnyDatum "data = { table = \"t.txt\", units = \"s.txt\", weights = \"c.txt\" }\n" "[datum]\n" [("t.txt", "value"), ("s.txt", "s"), ("c.txt", "c")] $ \tmp -> do
        (inls, ds) <- lookedUp Map.empty tmp
        (texts inls, ds) @?= (["value"], []),
    testCase "G06102: a name of data of the wrong form, for a plugin that declares *" $
      withAnyDatum "data = { table = \"t.txt\", Sales = \"t.txt\" }\n" "[datum]\n" [("t.txt", "value")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06102", "プラグインが受け取らないデータの名前です: lk.Sales（受け取る名前: 英小文字で始まる任意の名前）")])
  ]

-- | A plugin of the project's path (docs/adr/0109).
localPluginTests :: [TestTree]
localPluginTests =
  [ testCase "a plugin of the project's path runs without plugins.lock" $
      withLocal "path = \"plugins/datum.wasm\"\ndata = { table = \"v.txt\" }\n" "[datum]\n" [("v.txt", "value")] $ \tmp -> do
        (inls, ds) <- lookedUp Map.empty tmp
        (texts inls, ds) @?= (["value"], [])
        listDirectory tmp >>= (@?= False) . elem "plugins.lock",
    testCase "the file of a plugin of the project's path is watched like the files of @table" $
      withLocal "path = \"./plugins/datum.wasm\"\n" "本文\n" [] $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool (show (evTableFiles e)) ("plugins/datum.wasm" `elem` evTableFiles e),
    testCase "G06104: a plugin of the project's path that is not there" $
      withLocal "path = \"plugins/none.wasm\"\n" "本文\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestValue r tmp "path" >>= (@?= [(DiagnosticCode "G06104", "プラグインのファイルがありません: lk: plugins/none.wasm")]),
    testCase "G03003: a path of a plugin outside the project, absolute or a URL" $
      mapM_
        ( \(path, why) -> withLocal ("path = \"" <> path <> "\"\n") "本文\n" [] $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestValue r tmp "path" >>= (@?= [(DiagnosticCode "G03003", why <> ": lk: " <> TE.decodeUtf8 path)])
        )
        [ ("../datum.wasm", "プロジェクトルートの外を指しています"),
          ("/etc/hosts", "絶対パスは使えません"),
          ("https://example.com/datum.wasm", "URL は使えません")
        ]
  ]

-- | The words of the glossary tests: kana sorts カーニング before 組版.
glossaryTsv :: BS.ByteString
glossaryTsv = TE.encodeUtf8 "# 語\t読み\t定義\t参照\n組版\tくみはん\t版を組むこと\nカーニング\t\t字間の調整\tkern\n組む\tくむ\t版を作ること\n"

{- | A one-chapter project, a.gm, with the sample plugin glossary of
extensions/ (docs/adr/0126) and its words in terms.tsv, for PDF, HTML and
plain text.
-}
withGlossary :: BS.ByteString -> T.Text -> (FilePath -> IO a) -> IO a
withGlossary = withGlossaryOf glossaryTsv

-- | 'withGlossary' with the given terms.tsv.
withGlossaryOf :: BS.ByteString -> BS.ByteString -> T.Text -> (FilePath -> IO a) -> IO a
withGlossaryOf tsv style source k = withSystemTempDirectory "golem-glossary" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "[targets.html]\n[targets.text]\n" <> pluginDeclOf "glossary" "data = { terms = \"terms.tsv\" }\n")
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "terms.tsv") tsv
  TIO.writeFile (tmp </> "a.gm") source
  lockIn [("glossary", "glossary.wasm")] tmp (k tmp)

-- | The sample plugin glossary (docs/adr/0126) through every target.
glossaryTests :: [TestTree]
glossaryTests =
  [ -- カーニング has no reading in the TSV: the word is its reading, and it sorts before くみはん
    testCase "plain text: the words in the order of their readings, each with its definition" $
      withGlossary horizontalStyle "[term: 組版]と[term: カーニング]。\n\n@label kern\n# 字間\n\n@channel glossary\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        t <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        t @?= "組版とカーニング。\n\n1　字間\n\nカーニング　字間の調整（→「字間」）\n組版　版を組むこと\n",
    testCase "PDF: each entry has the pages of the word, and the page of its label after the arrow" $
      withGlossary horizontalStyle ("[term: 組版]。\n\n" <> fillers 35 <> "[term: 組版]と[term: カーニング]。\n\n@label kern\n# 字間\n\n@channel glossary\n") $ \tmp -> do
        t <- T.concat . concat <$> pdfPages tmp
        assertBool (show t) ("カーニング　字間の調整（→2）　2組版　版を組むこと　1,2" `T.isSuffixOf` t),
    -- the page of the label in the numerals of [numbers], as [ref-page] in the text (docs/adr/0118)
    testCase "PDF: in vertical text the page of the label is in kanji, as [ref-page] in the text" $
      withGlossary pdfStyle "[term: カーニング]。[ref-page kern]\n\n@label kern\n# 字間\n\n@channel glossary\n" $ \tmp -> do
        ls <- concat <$> pdfPages tmp
        assertBool (show ls) ("カーニング。一" `elem` ls)
        assertBool (show ls) ("カーニング　字間の調整（→一）　一" `elem` ls),
    -- docs/adr/0127
    testCase "a headword in the argument: two forms of the word make one entry with two places" $
      withGlossary horizontalStyle "[term 組む: 組んだ]版と[term: 組む]版。\n\n@channel glossary\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        t <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        t @?= "組んだ版と組む版。\n\n組む　版を作ること\n"
        html <- TIO.readFile (tmp </> "build/html/a.html")
        (T.count "<li>" html, T.count "href=\"#c-glossary-" html + T.count "a.html#c-glossary-" html) @?= (1, 2),
    testCase "G04003: the label of the fourth column is not in the book" $
      withGlossary horizontalStyle "[term: カーニング]。\n\n@channel glossary\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        [(diagCode d, diagMessage d) | d <- brDiagnostics r] @?= [(DiagnosticCode "G04003", "存在しないラベルへの参照です: kern")],
    testCase "a word the data does not have is the plugin's error, at the call; the word stays in the text" $
      withGlossary horizontalStyle "前[term: 版面]後\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        [(diagCode d, diagMessage d, spanStart (diagSpan d)) | d <- brDiagnostics r] @?= [(DiagnosticCode "glossary/unknown", "terms にない語です: 版面", 3)],
    -- docs/adr/0120: the check of the data at load, through a real plugin
    testCase "a bad line of terms is reported once, at its line, however many [term] the book has" $
      withGlossaryOf (TE.encodeUtf8 "組版\tくみはん\t版を組むこと\n\nx\ty\n") horizontalStyle "[term: 組版]と[term: 組版]と[term: 組版]。\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        -- each [term] is G02282 (root ADR 0461)
        followOns r @?= 3
        pointedAt (withoutFollowOns r) @?= ["terms.tsv:3:1: error[glossary/tsv-columns]: terms の 3 行めの欄の数が 3 か 4 ではありません"],
    testCase "a bad line of terms is reported in a book without [term]" $
      withGlossaryOf (TE.encodeUtf8 "組版\t\t版を組むこと\n") horizontalStyle "本文。\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        pointedAt r @?= ["terms.tsv:1:1: error[glossary/tsv-no-reading]: terms の 1 行めの語は漢字を含むので、読みが要ります: 組版"],
    testCase "glossary/no-data: no terms, once at the top of manifest.toml, with or without [term] (docs/adr/0136)" $
      mapM_
        ( \source -> withSystemTempDirectory "golem-glossary" $ \tmp -> do
            BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "[targets.text]\n" <> pluginDeclOf "glossary" "")
            BS.writeFile (tmp </> "style.toml") horizontalStyle
            TIO.writeFile (tmp </> "a.gm") source
            lockIn [("glossary", "glossary.wasm")] tmp $ do
              r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              atManifestTop r >>= (@?= [(DiagnosticCode "glossary/no-data", "manifest.toml で data の terms を渡してください")])
        )
        ["本文。\n", "[term: 組版]と[term: 組版]と[term: 組版]。\n"],
    -- the copies of a title do not count (docs/adr/0145)
    testCase "PDF: a word of a heading on page 1 has the page 1, with @toc or [ref-title] on page 2" $
      mapM_
        ( \copy -> withGlossary horizontalStyle ("@label h\n# [term: 組版]の章\n\n" <> fillers 35 <> copy <> "\n\n@channel glossary\n") $ \tmp -> do
            t <- T.concat . concat <$> pdfPages tmp
            assertBool (show t) ("組版　版を組むこと　1" `T.isSuffixOf` t)
        )
        ["@toc", "参照[ref-title h]"],
    testCase "HTML: a word of a heading copied by [ref-title] links to the heading only" $
      withGlossary horizontalStyle "@label h\n# [term: 組版]の章\n\n参照[ref-title h]。\n\n@channel glossary\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        html <- TIO.readFile (tmp </> "build/html/a.html")
        (T.count "id=\"c-glossary-" html, T.count "href=\"#c-glossary-" html + T.count "a.html#c-glossary-" html) @?= (1, 1),
    testCase "HTML: an index mark nested in a style of a heading has no id in @toc" $
      withGlossary horizontalStyle "@toc\n\n# [strong: [index reading=はんめん: 版面]と]\n\n@index\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        html <- TIO.readFile (tmp </> "build/html/a.html")
        T.count "id=\"i-" html @?= 1,
    testCase "HTML: a word and an index mark in a heading have their ids once, not again in @toc of the same file" $
      withGlossary horizontalStyle "@toc\n\n# [term: 組版]と[index reading=はんめん: 版面]\n\n@channel glossary\n\n@index\n" $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        html <- TIO.readFile (tmp </> "build/html/a.html")
        map (`T.count` html) ["id=\"c-glossary-", "id=\"i-"] @?= [1, 1],
    testCase "HTML and EPUB: the list links to the words in another file; the same bytes twice" $
      withPlugins [("glossary", "glossary.wasm")] (pluginDeclOf "glossary" "data = { terms = \"terms.tsv\" }\n") $ \tmp -> do
        BS.writeFile (tmp </> "terms.tsv") (TE.encodeUtf8 "組版\tくみはん\t版を組むこと\tintro\n")
        TIO.appendFile (tmp </> "chapters/01.gm") "\n[term: 組版]を試す。\n"
        TIO.appendFile (tmp </> "chapters/02.gm") "\n# 用語集\n\n@channel glossary\n"
        let out = do
              r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
              assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
              (,,) <$> TIO.readFile (tmp </> "build/html/chapters/01.html") <*> TIO.readFile (tmp </> "build/html/chapters/02.html") <*> BS.readFile (tmp </> "build/epub/book.epub")
        (one, two, epub) <- out
        assertBool (T.unpack one) ("<span id=\"c-glossary-" `T.isInfixOf` one)
        assertBool (T.unpack two) ("<section class=\"channel\" data-channel=\"glossary\">" `T.isInfixOf` two)
        assertBool (T.unpack two) ("<li>組版　版を組むこと（→<a href=\"../chapters/01.html#" `T.isInfixOf` two)
        assertBool (T.unpack two) ("） <a href=\"../chapters/01.html#c-glossary-" `T.isInfixOf` two)
        again <- out
        again @?= (one, two, epub)
  ]

{- | A two-chapter project, a.gm and b.gm, with a sample ruby plugin of
extensions/ declared as the given name with the given data, as a filter of
both chapters, and the given files.
-}
withRubyFilter :: T.Text -> BS.ByteString -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withRubyFilter name decl files k = withSystemTempDirectory "golem-ruby" $ \tmp -> do
  let n = TE.encodeUtf8 name
  BS.writeFile (tmp </> "manifest.toml") $
    TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = ["text"]})
      <> pluginDeclOf n decl
      <> "\n[[filters]]\nplugin = \""
      <> n
      <> "\"\nfilter = \""
      <> n
      <> "\"\nfiles = [\"a.gm\", \"b.gm\"]\n"
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  writeFiles tmp files
  lockIn [(name, T.unpack name <> ".wasm")] tmp (k tmp)

{- | The paragraphs of each chapter after the filters, a ruby as its bases
each followed by 《reading》, and every diagnostic with the file it is in.
-}
rubyText :: FilePath -> IO ([(FilePath, [T.Text])], [(DiagnosticCode, Maybe FilePath, T.Text)])
rubyText tmp = do
  e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
  let srcs = projectSources (evProject e)
      pathOf fid = sfPath <$> Map.lookup fid srcs
      paras = [(sfPath sf, [T.concat (map shown is) | b <- docBlocks (erDocument r), Paragraph _ is <- [blockBody b]]) | (fid, sf) <- Map.toList srcs, Just r <- [Map.lookup fid (evResults e)]]
      shown = \case
        Text _ t -> t
        Ruby _ _ a -> T.concat (map inlineText (raBase a)) <> "《" <> raReading a <> "》"
        _ -> ""
  pure (sort paras, [(diagCode d, pathOf (spanFile (diagSpan d)), diagMessage d) | d <- evDiagnostics e])

-- | The sample plugin sou-ruby (docs/adr/0130).
souRubyTests :: [TestTree]
souRubyTests =
  [ testCase "with the TSV only: every word gets its ruby, a kanji the TSV does not have is a warning once a file" $
      withRubyFilter "sou-ruby" "data = { words = \"words.tsv\" }\n" [("words.tsv", TE.encodeUtf8 "東京\tとうきょう\n住/む\tす/\n"), ("a.gm", TE.encodeUtf8 "東京に住む。大阪と大阪。\n\n東京。\n"), ("b.gm", TE.encodeUtf8 "大阪の東京。\n")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        (paras, ds) <- rubyText tmp
        paras @?= [("a.gm", ["東京《とうきょう》に住《す》む。大阪と大阪。", "東京《とうきょう》。"]), ("b.gm", ["大阪の東京《とうきょう》。"])]
        ds
          @?= [ (DiagnosticCode "sou-ruby/unread", Just "a.gm", "読みの分からない漢字です: 大阪"),
                (DiagnosticCode "sou-ruby/unread", Just "b.gm", "読みの分からない漢字です: 大阪")
              ],
    testCase "some of the files of a dictionary: sou-ruby/dict, once for each file of the filter" $
      withRubyFilter "sou-ruby" "data = { words = \"words.tsv\", dict-trie = \"dict.trie\", dict-unk = \"unk.bin\" }\n" [("words.tsv", TE.encodeUtf8 "東京\tとうきょう\n"), ("dict.trie", "x"), ("unk.bin", "x"), ("a.gm", TE.encodeUtf8 "東京。\n"), ("b.gm", TE.encodeUtf8 "東京。\n")] $ \tmp -> do
        (paras, ds) <- rubyText tmp
        paras @?= [("a.gm", ["東京。"]), ("b.gm", ["東京。"])]
        let missing = "辞書のファイルが足りません: dict-char-def、dict-matrix、dict-metadata、dict-vals、dict-vals-idx、dict-words、dict-words-idx"
        ds @?= [(DiagnosticCode "sou-ruby/dict", Just f, missing) | f <- ["a.gm", "b.gm"]]
  ]

-- | The sample plugin first-ruby (docs/adr/0131).
firstRubyTests :: [TestTree]
firstRubyTests =
  [ testCase "the first occurrence in each file gets ruby, b.gm again; a ruby of the source counts" $
      withRubyFilter "first-ruby" "data = { words = \"words.tsv\" }\n" [("words.tsv", TE.encodeUtf8 "東京\tとうきょう\n大阪\tおおさか\n"), ("a.gm", TE.encodeUtf8 "# 東京\n\n東京と[ruby おおさか: 大阪]。\n\n東京と大阪。\n"), ("b.gm", TE.encodeUtf8 "大阪と東京と東京。\n")] $ \tmp -> do
        (paras, ds) <- rubyText tmp
        paras @?= [("a.gm", ["東京《とうきょう》と大阪《おおさか》。", "東京と大阪。"]), ("b.gm", ["大阪《おおさか》と東京《とうきょう》と東京。"])]
        ds @?= [],
    testCase "an error of the TSV is reported once for each file of the filter" $
      withRubyFilter "first-ruby" "data = { words = \"words.tsv\" }\n" [("words.tsv", TE.encodeUtf8 "東京\n"), ("a.gm", TE.encodeUtf8 "東京。\n"), ("b.gm", TE.encodeUtf8 "東京。\n")] $ \tmp -> do
        (paras, ds) <- rubyText tmp
        paras @?= [("a.gm", ["東京。"]), ("b.gm", ["東京。"])]
        ds @?= [(DiagnosticCode "first-ruby/tsv", Just f, "words の 1 行め: 語と読みをタブで区切った二つの欄がありません") | f <- ["a.gm", "b.gm"]],
    testCase "first-ruby/no-words: no words in the data, once at the top of manifest.toml (docs/adr/0136)" $
      withRubyFilter "first-ruby" "" [("a.gm", TE.encodeUtf8 "東京。\n"), ("b.gm", "")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "first-ruby/no-words", "manifest.toml の data で words を渡してください")])
  ]

-- | The data a project passes to a plugin (docs/adr/0105).
dataTests :: [TestTree]
dataTests =
  [ testCase "the sample plugin lookup gives the value of a key in its TSV (docs/adr/0106)" $
      withDataPlugin "lookup.wasm" "data = { table = \"data/words.tsv\" }\n" "[lookup: key]\n" [("data/words.tsv", "# words\nkey\tvalue\nkey\tsecond\n")] $ \tmp -> do
        (inls, ds) <- lookedUp Map.empty tmp
        (texts inls, ds) @?= (["value"], []),
    testCase "the code of a plugin's diagnostic has the name of the plugin before it, in human and JSON output (docs/adr/0108)" $
      withSystemTempDirectory "golem-data" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf "lookup" "data = { table = \"w.tsv\" }\n")
        BS.writeFile (tmp </> "style.toml") horizontalStyle
        TIO.writeFile (tmp </> "a.gm") "[lookup: none]\n"
        BS.writeFile (tmp </> "w.tsv") "key\tvalue\n"
        lockIn [("lookup", "lookup.wasm")] tmp $ do
          r <- build (defaultOptions tmp)
          map diagCode (brDiagnostics r) @?= [DiagnosticCode "lookup/no-key"]
          let human = renderHuman (brSources r) (brDiagnostics r)
              json = renderJson (brSources r) (brDiagnostics r)
          assertBool (T.unpack human) ("error[lookup/no-key]" `T.isInfixOf` human)
          assertBool (T.unpack json) ("\"code\":\"lookup/no-key\"" `T.isInfixOf` json),
    testCase "the sample plugin lookup without its data reports its own diagnostic (docs/adr/0106)" $
      withDataPlugin "lookup.wasm" "" "[lookup: key]\n" [] $ \tmp -> do
        (_, ds) <- lookedUp Map.empty tmp
        map fst ds @?= [DiagnosticCode "lk/no-table"],
    testCase "the plugin reads the file the manifest passes as data" $
      withDatum "data = { table = \"data/words.tsv\" }\n" "[datum]\n" [("data/words.tsv", "value")] $ \tmp -> do
        (inls, ds) <- lookedUp Map.empty tmp
        (texts inls, ds) @?= (["value"], []),
    testCase "without the data the plugin reports its own diagnostic" $
      withDatum "" "[datum]\n" [] $ \tmp -> do
        (_, ds) <- lookedUp Map.empty tmp
        map fst ds @?= [DiagnosticCode "lk/no-table"],
    testCase "a changed file gives the new value when the project is evaluated again" $
      withDatum "data = { table = \"words.tsv\" }\n" "[datum]\n" [("words.tsv", "one")] $ \tmp -> do
        lookedUp Map.empty tmp >>= (@?= ["one"]) . texts . fst
        BS.writeFile (tmp </> "words.tsv") "two"
        lookedUp Map.empty tmp >>= (@?= ["two"]) . texts . fst,
    testCase "the text of the editor comes before the file (as for @table, golem-eval ADR 0004)" $
      withDatum "data = { table = \"words.tsv\" }\n" "[datum]\n" [("words.tsv", "disk")] $ \tmp ->
        lookedUp (Map.fromList [("words.tsv", "editor")]) tmp >>= (@?= ["editor"]) . texts . fst,
    testCase "the files of data are watched like the files of @table" $
      withDatum "data = { table = \"./data/../words.tsv\" }\n" "[datum]\n" [("words.tsv", "v")] $ \tmp -> do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        assertBool (show (evTableFiles e)) ("words.tsv" `elem` evTableFiles e),
    testCase "G06101: a file of data that is not there" $
      withDatum "data = { table = \"none.tsv\" }\n" "[datum]\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06101", "プラグインのデータのファイルがありません: lk.table: none.tsv")]),
    testCase "G06102: a name of data the plugin does not take" $
      withDatum "data = { table = \"w.tsv\", tabel = \"w.tsv\" }\n" "[datum]\n" [("w.tsv", "v")] $ \tmp -> do
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06102", "プラグインが受け取らないデータの名前です: lk.tabel（受け取る名前: table）")]),
    testCase "G03003: a path of data outside the project, absolute or a URL" $
      mapM_
        ( \(path, why) -> withDatum ("data = { table = \"" <> path <> "\" }\n") "[datum]\n" [] $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestValue r tmp "table" >>= (@?= [(DiagnosticCode "G03003", why <> ": lk.table: " <> TE.decodeUtf8 path)])
        )
        [ ("../w.tsv", "プロジェクトルートの外を指しています"),
          ("/etc/hosts", "絶対パスは使えません"),
          ("https://example.com/w.tsv", "URL は使えません")
        ],
    testCase "G03003: a symbolic link out of the project" $
      withSystemTempDirectory "golem-outside" $ \out -> do
        BS.writeFile (out </> "w.tsv") "secret"
        withDatum "data = { table = \"w.tsv\" }\n" "[datum]\n" [] $ \tmp -> do
          createFileLink (out </> "w.tsv") (tmp </> "w.tsv")
          r <- build (defaultOptions tmp)
          atManifestValue r tmp "table" >>= (@?= [DiagnosticCode "G03003"]) . map fst,
    testCase "G06103: data over the limit, all the files of a plugin together" $
      withDatum "data = { table = \"big.tsv\" }\n" "[datum]\n" [] $ \tmp -> do
        BS.writeFile (tmp </> "big.tsv") (BS.replicate (fromIntegral maxDataBytes + 1) 0x20)
        r <- build (defaultOptions tmp)
        atManifestTop r >>= (@?= [(DiagnosticCode "G06103", "プラグインのデータが上限（67108864 バイト）を超えています: lk（67108865 バイト）")]),
    testCase "root ADR 0461 I4: G02282 in place of G02022 after an error of the data" $
      withDatum "data = { table = \"none.tsv\" }\n" "[datum]\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp)
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G02282", DiagnosticCode "G06101"]
  ]

-- | The SHA-256 of a file in hexadecimal, as plugins.lock writes it.
sha256Hex :: BS.ByteString -> T.Text
sha256Hex = T.pack . concatMap (printf "%02x") . BS.unpack . sha256

{- | The fixture epub-forms, whose EPUB CI runs epubcheck on (docs/adr ADR
0232): its plugin glossary is extensions/glossary.wasm, put in a cache
by the SHA-256 of its plugins.lock, so that the url is not fetched.
-}
epubFormsTests :: [TestTree]
epubFormsTests =
  [ testCase "I12: plugins.lock of epub-forms has the SHA-256 of extensions/glossary.wasm" $ do
      wasm <- BS.readFile "../../extensions/glossary.wasm"
      lock <- TIO.readFile "../../examples/driver/epub-forms/plugins.lock"
      assertBool (T.unpack lock) (("sha256 = \"" <> sha256Hex wasm <> "\"") `T.isInfixOf` lock),
    testCase "I12: the EPUB of epub-forms has a citation linking into another file, a navigation of depth 1 and the list of a channel" $
      withSystemTempDirectory "golem-epub-forms" $ \tmp -> do
        copyTree "../../examples/driver/epub-forms" tmp
        wasm <- BS.readFile "../../extensions/glossary.wasm"
        createDirectoryIfMissing True (tmp </> "cache/golem/plugins")
        BS.writeFile (tmp </> "cache/golem/plugins" </> T.unpack (sha256Hex wasm) <> ".wasm") wasm
        r <- withEnv "XDG_CACHE_HOME" (tmp </> "cache") $ build (defaultOptions tmp) {optTargets = Just [TargetEpub]}
        map diagCode (brDiagnostics r) @?= []
        archive <- toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub/book.epub")
        let entry path = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath path archive)
            chapter = entry "OEBPS/chapters/01.xhtml"
            back = entry "OEBPS/chapters/99.xhtml"
            nav = entry "OEBPS/nav.xhtml"
        -- the citation of 01.gm links to the bibliography of 99.gm (golem-html ADR 0003)
        assertBool (T.unpack chapter) ("href=\"../chapters/99.xhtml#cite-knuth1981\"" `T.isInfixOf` chapter)
        assertBool (T.unpack back) ("id=\"cite-knuth1981\"" `T.isInfixOf` back)
        -- @toc depth=1: the headings of levels 2 and 3 are not in the navigation (golem-epub ADR 0002)
        assertBool (T.unpack nav) ("章一" `T.isInfixOf` nav)
        assertBool (T.unpack nav) (not (any (`T.isInfixOf` nav) ["節一", "項一", "語の一覧"]))
        -- the channel of the plugin, with its entries (golem-doc ADR 0007)
        assertBool (T.unpack back) ("data-channel=\"glossary\"" `T.isInfixOf` back)
        assertBool (T.unpack back) (all (`T.isInfixOf` back) ["組版", "行分割"])
  ]

{- | The tests of the plugins. Those that serve a plugin written in wat
need wat2wasm, and are a SKIP without it (root ADR 0495); the sample
plugins of extensions/ need nothing.
-}
pluginTests :: [TestTree]
pluginTests =
  map needsWat2wasm (channelTests <> dataTests <> localPluginTests <> anyDataTests <> checkDataTests)
    <> [testGroup "the sample plugin glossary (docs/adr/0126)" glossaryTests]
    <> [testGroup "the fixture epub-forms (docs/adr ADR 0232)" epubFormsTests]
    <> [testGroup "the sample plugin sou-ruby (docs/adr/0130)" souRubyTests]
    <> [testGroup "the sample plugin first-ruby (docs/adr/0131)" firstRubyTests]
    <> map needsWat2wasm contextTests
    <> kansujiTests
    <> autoTcyTests
    <> tsvTableTests
    <> map needsWat2wasm (blockCommandTests <> styleTableTests <> pluginTableRowTests <> blockOverrideTests)
    <> pluginFigureTests
    <> map needsWat2wasm watPluginTests
  where
    -- the tests of plugins written in wat (golem-plugin's tests)
    watPluginTests =
      [ testCase "a filter runs over the declared files and keeps the output" $ do
          plain <- buildAndRead Dev "build/text/horizontal/chapters/01.txt"
          filtered <- withPluginProject pluginDecl $ \tmp -> do
            r <- build (defaultOptions tmp)
            assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
            BL.fromStrict <$> BS.readFile (tmp </> "build/text/horizontal/chapters/01.txt")
          filtered @?= plain,
        testCase "root ADR 0877 I1, I2: files of a filter of a plugin are resolved as the paths of the chapters, and a name that is no chapter is an error at its element" $
          withPlugins [("identity", "identity.wat")] (pluginDeclOf "identity" "" <> "\n[[filters]]\nplugin = \"identity\"\nfilter = \"same\"\nfiles = [\"./chapters/01.gm\", \"chapters/none.gm\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            m <- BS.readFile (tmp </> "manifest.toml")
            let start = BS.length (fst (BS.breakSubstring "\"chapters/none.gm\"" m))
            [(diagCode d, diagMessage d, diagSpan d) | d <- brDiagnostics r, isError d]
              @?= [(DiagnosticCode "G03002", "ファイルがありません: chapters/none.gm", mkSpan fid start start) | Just fid <- [sourceFileId r "manifest.toml"]],
        testCase "root ADR 0877 I2: a filter of a plugin is applied to a chapter written in another way" $
          withPlugins [("loop", "loop-filter.wat")] (pluginDeclOf "loop" "" <> "\n[[filters]]\nplugin = \"loop\"\nfilter = \"spin\"\nfiles = [\"./chapters/01.gm\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            [diagCode d | d <- brDiagnostics r, isError d] @?= [DiagnosticCode "G06009"],
        testCase "root ADR 0877 I3: a unit and pictures drawn with characters of a plugin of a role that is not there are one G03008 at the call" $
          forM_ [("cmd", "あ[cmd]い\n", "[cmd]"), ("blk", "@blk\n", "@blk\n")] $ \(name, source, call) ->
            withSystemTempDirectory "golem-plugin-roles" $ \dir -> do
              let start = BS.length (fst (BS.breakSubstring call (TE.encodeUtf8 source)))
                  at = mkSpan (FileId 1) start (start + BS.length call)
                  unit = InlineUnit at (UnitAttrs (Just "nosuch") UnitIdeograph UnitSideways Nothing) "(^_^)"
                  art = Block at Nothing Nothing (TextArtBlock (TextArt ["(^_^)"] (Just "nosuch") (Just "顔") 1))
                  paragraph = Block at Nothing Nothing (Paragraph Nothing [unit, unit])
                  isInline = name == ("cmd" :: T.Text)
                  -- a map of one field to the one name, and [output, diagnostics]: a block command answers with its images too
                  describe = "\xa1" <> (if isInline then "\x68" <> "commands" else "\x66" <> "blocks") <> "\x81\x63" <> TE.encodeUtf8 name
                  response
                    | isInline = "\x82" <> encodeInlines [unit, unit] <> "\x80"
                    | otherwise = "\x82\x82" <> BS.drop 3 (encodeDocument (Document (FileId 1) [art, art, paragraph])) <> "\x80\x80"
              wat <- fixedPluginAt dir describe response
              withSystemTempDirectory "golem-plugin-roles-project" $ \project -> do
                BS.writeFile (project </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["text"]}) <> pluginDeclOf "tb" "")
                BS.writeFile (project </> "style.toml") horizontalStyle
                TIO.writeFile (project </> "a.gm") source
                lockIn [("tb", wat)] project $ do
                  r <- build (defaultOptions project)
                  [(diagCode d, diagMessage d, Just (diagSpan d)) | d <- brDiagnostics r, isError d]
                    @?= [(DiagnosticCode "G03008", "style.toml にないフォントの役割です: nosuch", (\fid -> mkSpan fid start (start + BS.length call)) <$> sourceFileId r "a.gm")],
        testCase "root ADR 0877 I3: a picture a filter of a plugin made of a role that is not there is G03008" $
          withSystemTempDirectory "golem-prepend" $ \dir -> do
            let block = BS.drop 4 (encodeDocument (Document (FileId 2) [Block (mkSpan (FileId 2) 0 0) Nothing Nothing (TextArtBlock (TextArt ["(^_^)"] (Just "nosuch") (Just "顔") 1))]))
            wat <- prependPluginAt dir block
            withPlugins [("pre", wat)] (pluginDeclOf "pre" "" <> filterDecl "pre" "prepend") $ \tmp -> do
              r <- build (defaultOptions tmp)
              [(diagCode d, diagMessage d, Just (spanFile (diagSpan d))) | d <- brDiagnostics r, isError d]
                @?= [(DiagnosticCode "G03008", "style.toml にないフォントの役割です: nosuch", sourceFileId r "chapters/01.gm")],
        testCase "G06009: a command whose answer is invalid names the command, at the call" $
          withPluginProject pluginDecl $ \tmp -> do
            BS.appendFile (tmp </> "chapters/02.gm") "\n[broken: x]\n"
            r <- build (defaultOptions tmp)
            case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G06009"] of
              [d] -> do
                assertBool (show d) ("identity.broken: " `T.isPrefixOf` diagMessage d)
                Just (spanFile (diagSpan d)) @?= sourceFileId r "chapters/02.gm"
                assertBool (show d) (spanStart (diagSpan d) > 0)
              ds -> assertFailure (show ds),
        testCase "root ADR 0609 I1: G06009 of a filter that fails is at the value plugin of its item of [[filters]]" $
          withPlugins [("loop", "loop-filter.wat")] (pluginDeclOf "loop" "" <> filterDecl "loop" "spin") $ \tmp -> do
            r <- build (defaultOptions tmp)
            at <- pluginValue r tmp "loop"
            case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G06009"] of
              [d] -> do
                assertBool (show d) ("loop.spin: " `T.isPrefixOf` diagMessage d)
                Just (diagSpan d) @?= at
              ds -> assertFailure (show ds),
        testCase "root ADR 0609 I1: G06009 of a filter that traps is at the value plugin, with the function and the offset" $
          withPlugins [("crash", "trap-filter.wat")] (pluginDeclOf "crash" "" <> filterDecl "crash" "crash") $ \tmp -> do
            r <- build (defaultOptions tmp)
            at <- pluginValue r tmp "crash"
            case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G06009"] of
              [d] -> do
                assertBool (show d) ("（関数 4 のオフセット " `T.isInfixOf` diagMessage d)
                Just (diagSpan d) @?= at
              ds -> assertFailure (show ds),
        testCase "root ADR 0609 I7, I8: a table with an unknown table style a plugin puts first is G02318 at the block after it, with the value plugin as related" $
          withSystemTempDirectory "golem-prepend" $ \dir -> do
            -- a table of one column, a header cell and a body cell, of the table style nostyle,
            -- at the top of the file of chapters/01.gm (FileId 2, after front.gm)
            let top = mkSpan (FileId 2) 0 0
                cell = [Text top "表"]
                table = Block top Nothing Nothing (TableBlock (Table [AlignDefault] [] Nothing False Nothing [cell] [[cell]] (Just "nostyle") False))
                -- [abi, file, [table]]: the block after the four bytes of the heads
                block = BS.drop 4 (encodeDocument (Document (FileId 2) [table]))
            wat <- prependPluginAt dir block
            withPlugins [("pre", wat)] (pluginDeclOf "pre" "" <> filterDecl "pre" "prepend") $ \tmp -> do
              r <- build (defaultOptions tmp)
              at <- pluginValue r tmp "pre"
              case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G02318"] of
                [d] -> do
                  Just (spanFile (diagSpan d)) @?= sourceFileId r "chapters/01.gm"
                  assertBool (show d) (spanEnd (diagSpan d) > 0)
                  diagRelated d @?= [(fromMaybe (mkSpan (FileId 0) 0 0) at, madeHereMessage)]
                ds -> assertFailure (show (brDiagnostics r, ds)),
        -- docs/adr ADR 0101
        testCase "G06100: a command that writes NaN, Infinity or -Infinity in a deferred expression, at the call" $
          mapM_
            ( \(name, v) -> withPlugins [("nf", "nonfinite.wat")] (pluginDeclOf "nf" "") $ \tmp -> do
                BS.appendFile (tmp </> "chapters/02.gm") ("\n[" <> TE.encodeUtf8 name <> "]\n")
                r <- build (defaultOptions tmp)
                case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G06100"] of
                  [d] -> do
                    diagMessage d @?= "nf." <> name <> ": 遅延した式に有限でない浮動小数点数（" <> v <> "）があります"
                    Just (spanFile (diagSpan d)) @?= sourceFileId r "chapters/02.gm"
                  ds -> assertFailure (show ds)
            )
            nonFinite,
        testCase "root ADR 0609 I1: G06100 of a filter that writes NaN, Infinity or -Infinity in a deferred expression, at the value plugin" $
          mapM_
            ( \(name, v) -> withPlugins [("nf", "nonfinite.wat")] (pluginDeclOf "nf" "" <> filterDecl "nf" (TE.encodeUtf8 name)) $ \tmp -> do
                r <- build (defaultOptions tmp)
                at <- pluginValue r tmp "nf"
                case [d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G06100"] of
                  [d] -> do
                    diagMessage d @?= "nf." <> name <> ": 遅延した式に有限でない浮動小数点数（" <> v <> "）があります"
                    Just (diagSpan d) @?= at
                  ds -> assertFailure (show ds)
            )
            nonFinite,
        testCase "G06002: a plugin missing from the lock, or with another URL there" $
          withPluginProject pluginDecl $ \tmp -> do
            locked <- TIO.readFile (tmp </> "plugins.lock")
            BS.writeFile (tmp </> "plugins.lock") ""
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= [(DiagnosticCode "G06002", "plugins.lock にないプラグインです。golem plugin lock を実行してください: identity")])
            r' <- withEnv "XDG_CACHE_HOME" (tmp </> "empty-cache") $ build (defaultOptions tmp) {optCheckOnly = True}
            map diagCode (brDiagnostics r') @?= [DiagnosticCode "G06002"]
            TIO.writeFile (tmp </> "plugins.lock") (T.replace "identity.wasm" "other.wasm" locked)
            r'' <- build (defaultOptions tmp)
            atManifestTop r'' >>= (@?= [(DiagnosticCode "G06002", "plugins.lock の URL が manifest.toml と違います。golem plugin lock を実行してください: identity")]),
        testCase "root ADR 0461 I4: G06002, and G02282 in place of G02022 for the commands after a plugin fails to load" $
          withPluginProject pluginDecl $ \tmp -> do
            BS.writeFile (tmp </> "plugins.lock") ""
            BS.appendFile (tmp </> "chapters/02.gm") "\n[broken: x]\n"
            r <- build (defaultOptions tmp)
            map diagCode (brDiagnostics r) @?= [DiagnosticCode "G02282", DiagnosticCode "G06002"],
        testCase "G06003: an uncached plugin asks for golem plugin fetch" $
          withPluginProject pluginDecl $ \tmp -> do
            r <- withEnv "XDG_CACHE_HOME" (tmp </> "empty-cache") $ build (defaultOptions tmp)
            atManifestTop r >>= (@?= [(DiagnosticCode "G06003", "キャッシュにないプラグインです。golem plugin fetch を実行してください: identity")]),
        testCase "G06004: a cached plugin that does not match its hash" $
          withPluginProject pluginDecl $ \tmp -> do
            cache <- defaultCacheDir
            files <- listDirectory cache
            forM_ files $ \f -> do
              b <- BS.readFile (cache </> f)
              BS.writeFile (cache </> f) (BS.cons (BS.head b + 1) (BS.tail b))
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= [(DiagnosticCode "G06004", "キャッシュの配布物のハッシュが plugins.lock と一致しません: identity")]),
        testCase "G06005: a plugin that cannot be loaded" $
          withPlugins [("imports", "imports.wat")] (pluginDeclOf "imports" "") $ \tmp -> do
            r <- build (defaultOptions tmp)
            ds <- atManifestTop r
            map fst ds @?= [DiagnosticCode "G06005"]
            assertBool (show ds) (all (T.isPrefixOf "imports: プラグインが import を要求しています" . snd) ds),
        testCase "G06006: one per command, naming the plugins in order" $
          withPlugins [("b", "identity.wat"), ("a", "identity.wat")] (pluginDeclOf "b" "" <> pluginDeclOf "a" "") $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= [(DiagnosticCode "G06006", "複数のプラグインが同じコマンドを提供しています: broken（a、b）")]),
        testCase "G06007: a collision with a built-in command, each of which may be overridden (root ADR 0471)" $
          withPlugins [("names", "builtin-names.wat")] (pluginDeclOf "names" "") $ \tmp -> do
            r <- build (defaultOptions tmp)
            ds <- atManifestTop r
            sort ds
              @?= sort
                [ (DiagnosticCode "G06007", "組み込みのコマンドと衝突しています（overrides で宣言してください）: names.ruby"),
                  (DiagnosticCode "G06007", "組み込みのコマンドと衝突しています（overrides で宣言してください）: names.note"),
                  (DiagnosticCode "G06007", "組み込みのコマンドと衝突しています（overrides で宣言してください）: names.link")
                ],
        testCase "G06008: one per name in overrides" $ do
          let g06008 m = [(DiagnosticCode "G06008", m)]
          withPluginProject (pluginDeclWith "overrides = [\"ruby\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= g06008 "プラグインが提供していないコマンドを overrides に書いています: identity.ruby")
          withPluginProject (pluginDeclWith "overrides = [\"xyz\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= g06008 "プラグインが提供していないコマンドを overrides に書いています: identity.xyz")
          -- note and link may be overridden since root ADR 0471
          -- (the chapters then call the plugin, which answers nothing: diagnostics of their own)
          withPlugins [("names", "builtin-names.wat")] (pluginDeclOf "names" "overrides = [\"note\", \"ruby\", \"link\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            filter (`elem` [DiagnosticCode "G06007", DiagnosticCode "G06008"]) (map diagCode (brDiagnostics r)) @?= [],
        testCase "root ADR 0784: math in overrides and in block-overrides is G06008 each" $
          withPlugins [("m", "override-math.wat")] (pluginDeclOf "m" "overrides = [\"math\"]\nblock-overrides = [\"math\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            ds <- atManifestTop r
            sort ds
              @?= sort
                [ (DiagnosticCode "G06008", "上書きできる組み込みのコマンドではありません: m.math"),
                  (DiagnosticCode "G06008", "上書きできる組み込みのブロックコマンドではありません: m.@math")
                ],
        -- docs/adr ADR 0031, root ADR 0471
        testCase "root ADR 0471 I5: overrides = [\"code\"], [\"aki\"] and [\"cite\"] load" $ do
          withPlugins [("cd", "override-code.wat")] (pluginDeclOf "cd" "overrides = [\"code\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            brDiagnostics r @?= []
          withPlugins [("ak", "override-aki.wat")] (pluginDeclOf "ak" "overrides = [\"aki\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= [])
          withPlugins [("ct", "override-cite.wat")] (pluginDeclOf "ct" "overrides = [\"cite\"]\n") $ \tmp -> do
            r <- build (defaultOptions tmp)
            atManifestTop r >>= (@?= []),
        testCase "evPluginCommands: the names of the commands of the plugins" $
          withPlugins [("identity", "identity.wat")] (pluginDeclOf "identity" "") $ \tmp -> do
            e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
            evPluginCommands e @?= ["broken"],
        testCase "with a syntax error the plugins are loaded: their names, the hook of evReevaluate and their diagnostics" $ do
          withPlugins [("identity", "identity.wat")] (pluginDeclOf "identity" "") $ \tmp -> do
            TIO.appendFile (tmp </> "chapters/01.gm") "\n[broken: x]\n"
            TIO.appendFile (tmp </> "chapters/02.gm") "\n本文の [b\n"
            e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
            evPluginCommands e @?= ["broken"]
            case [(fid, sf) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "chapters/01.gm"] of
              [(fid, sf)] -> do
                let codes = map diagCode (erDiagnostics (evReevaluate e fid sf))
                assertBool (show codes) (DiagnosticCode "G02022" `notElem` codes)
                codes @?= [DiagnosticCode "G02002", DiagnosticCode "G02002", DiagnosticCode "G06009"]
              other -> assertFailure (show (map fst other))
          withPlugins [("identity", "identity.wat")] (pluginDeclOf "identity" "") $ \tmp -> do
            TIO.appendFile (tmp </> "chapters/02.gm") "\n本文の [b\n"
            BS.writeFile (tmp </> "plugins.lock") ""
            e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
            let codes = map diagCode (evDiagnostics e)
            assertBool (show codes) (DiagnosticCode "G06002" `elem` codes)
            assertBool (show codes) (any (\(DiagnosticCode c) -> "G01" `T.isPrefixOf` c) codes)
            evPluginCommands e @?= [],
        testCase "Golem ADR 0330 F1: undeclared plugin and missing filter use distinct codes and value positions" $ do
          withPluginProject (pluginDeclOf "identity" "" <> filterDecl "ghost" "x") $ \tmp -> do
            r <- build (defaultOptions tmp)
            [(diagCode d, diagMessage d) | d <- filter isError (brDiagnostics r)] @?= [(DiagnosticCode "G06010", "宣言されていないプラグインです: ghost（フィルタ ghost.x）")]
            manifest <- BS.readFile (tmp </> "manifest.toml")
            map (spanStart . diagSpan) (filter isError (brDiagnostics r)) @?= [BS.length (fst (BS.breakSubstring "\"ghost\"" manifest))]
          withPluginProject (pluginDeclOf "identity" "" <> filterDecl "identity" "nope") $ \tmp -> do
            r <- build (defaultOptions tmp)
            manifest <- BS.readFile (tmp </> "manifest.toml")
            map diagCode (filter isError (brDiagnostics r)) @?= [DiagnosticCode "G06107"]
            map (spanStart . diagSpan) (filter isError (brDiagnostics r)) @?= [BS.length (fst (BS.breakSubstring "\"nope\"" manifest))],
        testCase "Golem ADR 0330 F2: a provided filter has no declaration error" $
          withPluginProject (pluginDeclOf "identity" "" <> filterDecl "identity" "same") $ \tmp -> do
            r <- build (defaultOptions tmp)
            assertBool (show (map diagCode (brDiagnostics r))) (all (\d -> diagCode d `notElem` [DiagnosticCode "G06010", DiagnosticCode "G06107"]) (brDiagnostics r)),
        testCase "the hook keeps overrides by type and other commands by name (docs/adr ADR 0027)" $ do
          -- (all names, the names of the overrides): the commands of the plugins
          -- and the overrides they declare
          let keysOf plugins extra = withPlugins plugins extra $ \tmp -> do
                cache <- defaultCacheDir
                lockText <- TIO.readFile (tmp </> "plugins.lock")
                m <- TIO.readFile (tmp </> "manifest.toml") >>= either (assertFailure . show) pure . parseManifest (FileId 0)
                declarations <- describePlugins tmp cache (FileId 0) "" lockText m
                hook <- loadPlugins declarations tmp Map.empty (FileId 0) "" (FileId 1) (FileId 2) (HostContext "horizontal" "kanji") (\_ _ _ _ _ _ -> Nothing) m >>= either (assertFailure . show) pure . lpHook
                let overrides = map builtinName (Map.keys (phOverrides hook))
                pure (sort (overrides <> map unPluginCommandName (Map.keys (phCommands hook))), sort overrides)
          keysOf [("ov", "override-ruby.wat")] (pluginDeclOf "ov" "overrides = [\"ruby\"]\n") >>= (@?= (["greet", "ruby"], ["ruby"]))
          -- root ADR 0471 I5: cite, which a plugin may override since 0471, is a key of the overrides
          keysOf [("ct", "override-cite.wat")] (pluginDeclOf "ct" "overrides = [\"cite\"]\n") >>= (@?= (["cite"], ["cite"]))
          keysOf [("identity", "identity.wat")] (pluginDeclOf "identity" "") >>= (@?= (["broken"], [])),
        testCase "G06011: plugins.lock that cannot be read points into plugins.lock" $
          withPluginProject pluginDecl $ \tmp -> do
            BS.writeFile (tmp </> "plugins.lock") "[plugins.identity\nurl = 1\n"
            r <- build (defaultOptions tmp)
            map diagCode (brDiagnostics r) @?= [DiagnosticCode "G06011"]
            assertBool "plugins.lock is a source" (isJust (sourceFileId r "plugins.lock"))
            map (Just . spanFile . diagSpan) (brDiagnostics r) @?= [sourceFileId r "plugins.lock"]
      ]
    pluginDecl = pluginDeclWith ""
    -- the commands and filters of nonfinite.wat and the values they write (docs/adr ADR 0101)
    nonFinite :: [(T.Text, T.Text)]
    nonFinite = [("nan", "NaN"), ("inf", "Infinity"), ("ninf", "-Infinity")]
    pluginDeclWith extra = pluginDeclOf "identity" extra <> filterDecl "identity" "same"
