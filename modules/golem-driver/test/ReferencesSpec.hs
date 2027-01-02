module ReferencesSpec (refPageNumeralTests, indexTests, bibliographyFormatTests, tableTests, columnWidthTests, tocTests, indexColumnTests, urlBreakTests) where

import Codec.Archive.Zip (findEntryByPath, fromEntry, toArchive)
import Control.Monad (forM, forM_, unless, when, zipWithM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (AssembleConfig (..), Book (..), IndexGroup (..), IndexLocator (..), IndexSection (..), NoteChannelKind (..), NoteCitationContext (..), assemble, citationPiecesFor)
import Golem.Assemble.BibliographyNoteContext (NoteCitationOccurrence (..), bibliographyNoteCitations)
import Golem.Assemble.BibliographyNotes
import Golem.Bibliography (EntryPart (..), entryText, formatEntry)
import Golem.Bibliography.Csl (decodeCslRecords, recordEntry)
import Golem.Bibliography.Style
import Golem.Doc.Citation (CitePiece (..), citationText)
import Golem.Doc.IR (Alignment (..), Block (..), BlockBody (..), CiteItem (..), Code (..), Document (..), Inline, InlineF (..), locatorLabelName, noteBody, plainTable, tableCaption)
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Layout.KnuthPlass (AdjustOrder (..), BoxContent (..), Item (..), Line (..), MarkBox (..), MarkNumber (..), glueRatio, noLeaf, placeLine)
import Golem.Layout.Look (Look (..), noBoxSource, plainLook)
import Golem.Layout.PageLabel (PageLabel (..), plainLabel)
import Golem.Layout.Paginate (ColumnSetAt (..), PageOut, PageOutAt (..), Slotted (..), labelPages, markPages)
import Golem.LayoutSpec (PageGeometry (..), Rect (..), pageGeometry, typeAreaFor)
import Golem.Length (Sp (..))
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Pdf (spToPt)
import Golem.Project (ProjectFailure (..))
import Golem.Project.Bibliography.Builtin (bundledBibliographySource)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Golem.Typeset (IndexLine (..), PartLine (..), PdfInput (..), PdfLayout (..), PlacedSidenote (..), SetLine (..), TocGeometry (..), TocPage (..), indexLines, layoutPdf, tocPage)
import Golem.Typeset.Flow.Build (Settled (..), lineSpacing, numberPages, settlePages)
import Golem.Typeset.Flow.Heads (bibliographyLinesWithLabels)
import Golem.Typeset.Flow.Types (Built (bLines))
import OnlyWithPlugins (onlyWithPlugins)
import Support
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath (takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | An item of a key alone, a helper of the tests (root ADR 0495).
citeItem :: T.Text -> CiteItem r
citeItem k = CiteItem k Nothing [] []

-- | The numbers of inlines, those of the page numbers of the index inside their links (docs/adr/0267) too.
numbersIn :: [Inline] -> [Rational]
numbersIn = concatMap $ \case
  Number _ n _ -> [n]
  Resolved _ _ _ xs -> numbersIn xs
  _ -> []

refsJson :: BS.ByteString
refsJson = "[{\"id\": \"knuth1981\", \"title\": \"Breaking Paragraphs into Lines\", \"author\": [{\"family\": \"Knuth\", \"given\": \"Donald\"}], \"issued\": {\"date-parts\": [[1981]]}}]"

-- | Three entries, a, b and c, as CSL-JSON, and their entries for the PDF.
abcJson :: BS.ByteString
abcJson = "[{\"id\": \"a\", \"title\": \"A\"}, {\"id\": \"b\", \"title\": \"B\"}, {\"id\": \"c\", \"title\": \"C\"}]"

-- | The research note's APA book, article and chapter, and a page with a URL only (root ADR 0480 A2).
bundledRefsJson :: BS.ByteString
bundledRefsJson =
  TE.encodeUtf8
    "[{\"issued\": {\"date-parts\": [[2019]]}, \"publisher\": \"American Psychological Association\", \"id\": \"jackson2019\", \"type\": \"book\", \"author\": [{\"family\": \"Jackson\", \"given\": \"L. M.\"}], \"title\": \"The psychology of prejudice: From attitudes to social action\", \"edition\": 2, \"DOI\": \"10.1037/0000168-000\", \"URL\": \"https://example.org/jackson\"},\
    \ {\"issued\": {\"date-parts\": [[2019]]}, \"id\": \"grady2019\", \"type\": \"article-journal\", \"author\": [{\"family\": \"Grady\", \"given\": \"J. S.\"}, {\"family\": \"Her\", \"given\": \"M.\"}, {\"family\": \"Moreno\", \"given\": \"G.\"}, {\"family\": \"Perez\", \"given\": \"C.\"}, {\"family\": \"Yelinek\", \"given\": \"J.\"}], \"title\": \"Emotions in storybooks: A comparison of storybooks that represent ethnic and racial groups in the United States\", \"volume\": \"8\", \"issue\": \"3\", \"page\": \"207-217\", \"DOI\": \"10.1037/ppm0000185\", \"container-title\": \"Psychology of Popular Media Culture\"},\
    \ {\"issued\": {\"date-parts\": [[2019]]}, \"publisher\": \"American Psychological Association\", \"id\": \"aron2019\", \"type\": \"chapter\", \"author\": [{\"family\": \"Aron\", \"given\": \"L.\"}, {\"family\": \"Botella\", \"given\": \"M.\"}, {\"family\": \"Lubart\", \"given\": \"T.\"}], \"editor\": [{\"family\": \"Subotnik\", \"given\": \"R. F.\"}, {\"family\": \"Olszewski-Kubilius\", \"given\": \"P.\"}, {\"family\": \"Worrell\", \"given\": \"F. C.\"}], \"title\": \"Culinary arts: Talent and their development\", \"page\": \"345-359\", \"DOI\": \"10.1037/0000120-016\", \"container-title\": \"The psychology of high performance\"},\
    \ {\"issued\": {\"date-parts\": [[2020]]}, \"id\": \"web2020\", \"type\": \"webpage\", \"author\": [{\"family\": \"Web\", \"given\": \"A.\"}], \"title\": \"A page\", \"URL\": \"https://example.org/page\"}]"

-- | An article and a book, a and b, with the fields of every bundled style (root ADR 0878).
locatedRefsJson :: BS.ByteString
locatedRefsJson =
  "[{\"id\":\"a\",\"language\":\"en\",\"type\":\"article-journal\",\"title\":\"An Article\",\"container-title\":\"Journal\",\"volume\":\"8\",\"issue\":\"3\",\"page\":\"207-217\",\"issued\":{\"date-parts\":[[2019]]},\"author\":[{\"family\":\"Alpha\",\"given\":\"Ann\"}]},\
  \{\"id\":\"b\",\"language\":\"en\",\"type\":\"book\",\"title\":\"A Book\",\"publisher\":\"Pub\",\"publisher-place\":\"Tokyo\",\"issued\":{\"date-parts\":[[2020]]},\"author\":[{\"family\":\"Smith\",\"given\":\"John\"}]}]"

-- | The text of a page of HTML without its tags, a no-break space as a space.
visibleText :: T.Text -> T.Text
visibleText = T.replace "\xA0" " " . T.pack . outside . T.unpack
  where
    outside [] = []
    outside ('<' : cs) = outside (drop 1 (dropWhile (/= '>') cs))
    outside (c : cs) = c : outside cs

-- | A book of one author and an article of seven, no name with a period (root ADR 0487 I3).
noPeriodRefsJson :: T.Text
noPeriodRefsJson =
  "[{\"id\":\"one\",\"type\":\"book\",\"title\":\"A Book\",\"publisher\":\"Pub\",\"publisher-place\":\"Tokyo\",\"author\":[{\"family\":\"Smith\",\"given\":\"John\"}],\"issued\":{\"date-parts\":[[2020]]}},"
    <> "{\"id\":\"seven\",\"type\":\"article-journal\",\"title\":\"An Article\",\"container-title\":\"Journal\",\"volume\":\"8\",\"issue\":\"3\",\"page\":\"207-217\",\"issued\":{\"date-parts\":[[2019]]},\"author\":["
    <> T.intercalate "," ["{\"family\":\"" <> family <> "\",\"given\":\"Ann\"}" | family <- ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta", "Eta"]]
    <> "]}]"

abcEntries :: Map.Map T.Text [EntryPart Inline]
abcEntries = Map.fromList [(k, [EntryText ("Entry " <> T.toUpper k)]) | k <- ["a", "b", "c"]]

indexTests :: [TestTree]
indexTests =
  [ testCase "index lines: entries, sub-entries indented, pages once and in order" $ do
      let sp i = mkSpan (FileId 0) i (i + 1)
          pages = Map.map plainLabel (Map.fromList [(sp 1, 3), (sp 2, 3), (sp 3, 10), (sp 4, 12)])
          groups =
            [ IndexGroup [indexTerm "組版"] ["くみはん"] [AtMark (FileId 0, sp 1), AtMark (FileId 0, sp 2)] [],
              IndexGroup [indexTerm "組版", indexTerm "和文組版"] ["くみはん", "わぶんくみはん"] [AtMark (FileId 0, sp 3)] [],
              IndexGroup [indexTerm "和文"] ["わぶん"] [AtMark (FileId 0, sp 4)] []
            ]
      map (rendered . indexLineInlines) (indexLines False False (`Map.lookup` pages) [IndexSection "" groups]) @?= ["組版　3", "　和文組版　10", "和文　12"],
    testCase "a sub-entry without its main entry gets a main line without pages" $ do
      let sp i = mkSpan (FileId 0) i (i + 1)
      map (rendered . indexLineInlines) (indexLines False False (const (Just (plainLabel 5))) [IndexSection "" [IndexGroup [indexTerm "組版", indexTerm "和文組版"] ["くみはん", "わぶんくみはん"] [AtMark (FileId 0, sp 1)] []]]) @?= ["組版", "　和文組版　5"],
    testCase "two sub-entries share one main line" $ do
      let sp i = mkSpan (FileId 0) i (i + 1)
          groups =
            [ IndexGroup [indexTerm "組版", indexTerm "欧文組版"] ["くみはん", "おうぶんくみはん"] [AtMark (FileId 0, sp 1)] [],
              IndexGroup [indexTerm "組版", indexTerm "和文組版"] ["くみはん", "わぶんくみはん"] [AtMark (FileId 0, sp 2)] []
            ]
      map (rendered . indexLineInlines) (indexLines False False (const (Just (plainLabel 5))) [IndexSection "" groups]) @?= ["組版", "　欧文組版　5", "　和文組版　5"],
    testCase "vertical index pages are numbers separated by 、" $ do
      let sp i = mkSpan (FileId 0) i (i + 1)
          pages = Map.map plainLabel (Map.fromList [(sp 1, 3), (sp 2, 12)])
      case indexLines True False (`Map.lookup` pages) [IndexSection "" [IndexGroup [indexTerm "組版"] ["くみはん"] [AtMark (FileId 0, sp 2), AtMark (FileId 0, sp 1)] []]] of
        [IndexEntryLine l] -> do
          numbersIn l @?= [3, 12]
          rendered l @?= "組版　3、12"
        other -> assertFailure (show other),
    testCase "bibliography lines: number and entry, or the key when it is unknown (root ADR 0495 I3)" $
      map rendered (bibliographyLinesWithLabels numberLabel (Map.fromList [("knuth1981", [EntryText "Knuth Donald. Breaking."])]) [("knuth1981", 1), ("missing", 2)]) @?= ["[1] Knuth Donald. Breaking.", "[2] missing"],
    testCase "the index of a book shows the pages of its marks" $ do
      let source =
            "# 一\n\n本文[index reading=くみはん: 組版]。\n\n"
              <> fillers 3
              <> "# 二\n\n"
              <> fillers 4
              <> "本文[index reading=わぶん: 和文]。\n\n@index\n"
      r <- pagesMini "" (fiveLines <> flatHeadings) source [] Map.empty
      pages <- either (assertFailure . show) pure r
      let at t = [n | (n, ls) <- zip [1 :: Int ..] pages, any (t `T.isInfixOf`) ls]
      take 1 (at "本文") @?= [1]
      assertBool (show pages) (any ("組版　1" `elem`) pages)
      assertBool (show pages) (any ("和文　3" `elem`) pages),
    -- the copies of a title do not count (docs/adr/0145)
    testCase "PDF: an index mark of a heading on page 1 is on page 1, with @toc, [ref-title] or nested in a style on page 2" $
      mapM_
        ( \(heading, copy) -> do
            let source = "@label h\n# " <> heading <> "の章\n\n" <> fillers 6 <> copy <> "\n\n@index\n"
            r <- pagesMini "" (fiveLines <> flatHeadings) source [] Map.empty
            pages <- either (assertFailure . show) pure r
            let at t = [n | (n, ls) <- zip [1 :: Int ..] pages, any (t `T.isInfixOf`) ls]
            take 1 (at "の章") @?= [1]
            assertBool (show pages) (2 `elem` at (if copy == "@toc" then "の章" else "参照"))
            assertBool (show pages) (any ("組　1" `elem`) pages)
        )
        [ ("[index reading=くみ: 組]", "@toc"),
          ("[index reading=くみ: 組]", "参照[ref-title h]"),
          ("[strong: [index reading=くみ: 組]と]", "@toc")
        ],
    testCase "an index page that gains a digit converges" $ do
      r <- pagesMini "" fiveLines (fillers 45 <> "本文[index reading=くみはん: 組版]。\n\n@index\n") [] Map.empty
      pages <- either (assertFailure . show) pure r
      assertBool (show (drop 9 pages)) (any ("組版　10" `elem`) pages),
    testCase "citations show their number; the bibliography lists the entry" $ do
      r <- pagesMini "bibliography = [\"refs.json\"]\n" horizontalStyle "本文[cite knuth1981]。\n\n@bibliography\n" [("refs.json", refsJson)] (Map.fromList [("knuth1981", [EntryText "Knuth Donald. Breaking Paragraphs into Lines. 1981."])])
      ls <- concat <$> either (assertFailure . show) pure r
      assertBool (show ls) (any ("[1]" `T.isInfixOf`) ls)
      assertBool (show ls) (not (any ("knuth1981" `T.isInfixOf`) ls))
      assertBool (show ls) (any (\l -> "[1]" `T.isPrefixOf` l && "Knuth" `T.isInfixOf` l) ls),
    -- several lists (golem-doc ADR 0008)
    testCase "PDF: each @bibliography lists the citations of its range, numbered from 1" $ do
      let source = "本文[cite a][cite b]。\n\n@bibliography\n\n本文[cite b][cite c]。\n\n@bibliography\n"
      r <- pagesMini "bibliography = [\"refs.json\"]\n" horizontalStyle source [("refs.json", abcJson)] abcEntries
      ls <- concat <$> either (assertFailure . show) pure r
      filter ("Entry" `T.isInfixOf`) ls @?= ["[1]EntryA", "[2]EntryB", "[1]EntryB", "[2]EntryC"]
      assertBool (show ls) (any ("[1][2]" `T.isInfixOf`) ls)
      assertBool (show ls) (not (any ("[3]" `T.isInfixOf`) ls)),
    testCase "PDF: each @index has the marks of its own range" $ do
      let source = "本文[index reading=か: か]。\n\n@index\n\n本文[index reading=さ: さ]。\n\n@index\n"
      r <- pagesMini "" horizontalStyle source [] Map.empty
      ls <- concat <$> either (assertFailure . show) pure r
      filter (\l -> any (`T.isPrefixOf` l) ["か　", "さ　"]) ls @?= ["か　1", "さ　1"],
    testCase "plain text: each @bibliography lists the citations of its range" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite a][cite b]。\n\n@bibliography\n\n本文[cite b][cite c]。\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        t <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        [l | l <- T.lines t, "[" `T.isPrefixOf` l] @?= ["[1] A.", "[2] B.", "[1] B.", "[2] C."]
        assertBool (T.unpack t) ("本文[1][2]。" `T.isInfixOf` t),
    testCase "every index mark has a page" $ do
      img <- tinyImage
      let source =
            "# 見出し[index reading=み: 見]\n\n本文[index reading=ほ: 本]。[note: 注[index reading=ちゅう: 注]]\n\n= 用語[index reading=よう: 用]\n  定義。\n\n@figure images/tiny.jpg alt=\"t\"\n  キャプション[index reading=きゃ: 図]。\n\n@index\n"
      (_, pl) <- layoutOk horizontal24 source img
      sort (map spanStart (Map.keys (markPages Map.empty (gridPages pl)))) @?= offsetsIn "[index" source,
    testCase "index and bibliography: parallel and sequential, and two builds, give the same bytes" $ do
      let source = "# 一\n\n本文[index reading=くみはん: 組版][cite knuth1981]。\n\n" <> fillers 8 <> "@index\n\n@bibliography\n"
          build' parallel = withSystemTempDirectory "golem-mini" $ \tmp -> do
            BS.writeFile (tmp </> "manifest.toml") ("bibliography = [\"refs.json\"]\n" <> miniManifest)
            writeStyleWithFont tmp fiveLines
            BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
            BS.writeFile (tmp </> "refs.json") refsJson
            r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optParallel = parallel}
            assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
            case filter (".pdf" `isSuffixOf`) (brWritten r) of
              [p] -> BS.readFile p
              other -> assertFailure (show other)
      a <- build' True
      b <- build' False
      c <- build' True
      a @?= b
      a @?= c
      qpdfCheck a
  ]

{- | The project of golem-epub ADR 0002, with @toc depth=1 or without
@toc, built to HTML and EPUB: the navigation document and the index page.
-}
tocProject :: Bool -> IO (T.Text, T.Text)
tocProject withToc = withSystemTempDirectory "golem-nav" $ \tmp -> do
  let manifest = T.replace "chapters = [\"a.gm\"]" "chapters = [\"chapters/00.gm\", \"chapters/01.gm\", \"chapters/99.gm\"]\nbibliography = [\"refs.json\"]" (TE.decodeUtf8 miniManifest)
  TIO.writeFile (tmp </> "manifest.toml") (manifest <> "[targets.html]\n[targets.epub]\n")
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  BS.writeFile (tmp </> "refs.json") refsJson
  createDirectoryIfMissing True (tmp </> "chapters")
  TIO.writeFile (tmp </> "chapters/00.gm") (if withToc then "# 目次\n\n@toc depth=1\n" else "# 目次\n")
  TIO.writeFile (tmp </> "chapters/01.gm") "# 第一章\n\n## 節一\n\n### 項一\n\n本文[cite knuth1981]。\n"
  TIO.writeFile (tmp </> "chapters/99.gm") "# 参考文献\n\n@bibliography\n"
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
  let nav = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/nav.xhtml" archive)
  index <- TIO.readFile (tmp </> "build/html/index.html")
  pure (nav, index)

-- | A one-chapter project with a bibliography line and extra files.
withBibProject :: T.Text -> T.Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withBibProject bibLine source files act = withSystemTempDirectory "golem-bib" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 bibLine <> "\n" <> miniManifest <> "[targets.html]\n")
  BS.writeFile (tmp </> "style.toml") horizontalStyle
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  forM_ files $ \(to, bytes) -> BS.writeFile (tmp </> to) bytes
  act tmp

-- | The bibliography of a project: its errors and warnings, and its entries by key.
bibOf :: T.Text -> [(FilePath, BS.ByteString)] -> IO ([Diagnostic], Map.Map T.Text T.Text)
bibOf bibLine files = fmap (Map.map entryText) <$> bibPartsOf bibLine files

-- | The same with the entries as parts.
bibPartsOf :: T.Text -> [(FilePath, BS.ByteString)] -> IO ([Diagnostic], Map.Map T.Text [EntryPart Inline])
bibPartsOf bibLine files = withBibProject bibLine "本文。\n" files $ \tmp -> do
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> assertFailure (show (pfDiagnostics f))
    Right e -> pure ([d | d <- evDiagnostics e, isError d || diagSeverity d == Warning], evBibliography e)

customBibliographyDeclaration :: T.Text
customBibliographyDeclaration =
  T.unlines
    [ "[bibliography]",
      "style='custom'",
      "[bibliography.styles.custom]",
      "citation-mode='numeric'",
      "citation=['ref-{number}']",
      "citation-delimiter=', '",
      "citation-prefix='('",
      "citation-suffix=')'",
      "citation-sort='written'",
      "sort=['citation']",
      "hanging-indent='0pt'",
      "year-suffix=false",
      "page-range='full'",
      "range-delimiter='–'",
      "[bibliography.styles.custom.types.book]",
      "pieces=['DOI {DOI}.']"
    ]

-- | A Japanese entry, by a literal author, as CSL-JSON.
jaRefsJson :: BS.ByteString
jaRefsJson = TE.encodeUtf8 "[{\"id\": \"jisx4061\", \"title\": \"JIS X 4061:1996 日本語文字列照合順番\", \"publisher\": \"日本規格協会\", \"issued\": {\"date-parts\": [[1996]]}}, {\"id\": \"lit\", \"author\": [{\"literal\": \"日本規格協会\", \"family\": \"x\"}], \"title\": \"照合順番\", \"issued\": {\"literal\": \"n.d.\"}}]"

bibliographyFormatTests :: [TestTree]
bibliographyFormatTests =
  [ testCase "root ADR 0470 I4, I9: declared list order and labels reach text HTML and EPUB" $
      forM_ [(labelled, sortKey) | labelled <- [False, True], sortKey <- ["title", "author"]] $ \(labelled, sortKey) ->
        withBibProject "bibliography = [\"refs.json\"]" "[cite c] [cite a] [cite b]\n\n@bibliography\n" [("refs.json", TE.encodeUtf8 "[{\"id\":\"a\",\"title\":\"A\",\"author\":[{\"family\":\"Kádár\"}]},{\"id\":\"b\",\"title\":\"B\",\"author\":[{\"family\":\"Kz\"}]},{\"id\":\"c\",\"title\":\"C\",\"author\":[{\"family\":\"Z\"}]}]")] $ \tmp -> do
          let declaration = T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}']" (T.replace "sort=['citation']" ("sort=['" <> sortKey <> "']\n" <> if labelled then "label='({number:kanji})'" else "") customBibliographyDeclaration))
          TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.names.author]\npart-delimiter=''\n")
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText, TargetHtml, TargetEpub]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          let expected = if labelled then "(二) A\n(三) B\n(一) C" else "A\nB\nC"
          assertBool (T.unpack output) (expected `T.isInfixOf` output)
          html <- TIO.readFile (tmp </> "build/html/a.html")
          assertBool "native list numbering disabled" ("list-style: none" `T.isInfixOf` html)
          assertBool "first label" ((if labelled then "(二) A</li>" else ">A</li>") `T.isInfixOf` html)
          archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
          let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
          assertBool "EPUB label" ((if labelled then "(二) A</li>" else ">A</li>") `T.isInfixOf` xhtml),
    testCase "root ADR 0470 I7: author-sorted lists warn once per missing Japanese author key" $
      forM_ [False, True] $ \listed ->
        withBibProject "bibliography = [\"refs.json\"]" ("[cite a] [cite b]\n" <> if listed then "\n@bibliography\n" else "") [("refs.json", TE.encodeUtf8 "[{\"id\":\"a\",\"title\":\"A\",\"author\":[{\"family\":\"山田\"}]},{\"id\":\"b\",\"title\":\"B\",\"author\":[{\"family\":\"山田\"}]}]")] $ \tmp -> do
          let declaration = T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}']" (T.replace "sort=['citation']" "sort=['author']" customBibliographyDeclaration)) <> "\n[bibliography.styles.custom.names.author]\npart-delimiter=''\n"
          TIO.appendFile (tmp </> "style.toml") declaration
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          length [() | d <- brDiagnostics result, diagCode d == DiagnosticCode "G03306"] @?= if listed then 1 else 0,
    testCase "root ADR 0470 I7: missing author keys are deduplicated by name across language delimiters" $
      forM_ [False, True] $ \differentGiven ->
        let source = "[{\"id\":\"a\",\"title\":\"A\",\"language\":\"ja\",\"author\":[{\"family\":\"山田\",\"given\":\"太郎\"}]},{\"id\":\"b\",\"title\":\"B\",\"language\":\"en\",\"author\":[{\"family\":\"山田\",\"given\":\"" <> (if differentGiven then "次郎" else "太郎") <> "\"}]}]"
         in withBibProject "bibliography = [\"refs.json\"]" "[cite a] [cite b]\n\n@bibliography\n" [("refs.json", TE.encodeUtf8 source)] $ \tmp -> do
              let declaration = T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}']" (T.replace "sort=['citation']" "sort=['author']" customBibliographyDeclaration)) <> "\n[bibliography.styles.custom.names.author]\npart-delimiter=''\n[bibliography.styles.custom.languages.en.names.author]\npart-delimiter=', '\n"
              TIO.appendFile (tmp </> "style.toml") declaration
              TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
              result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              assertEqual "no errors" [] (filter isError (brDiagnostics result))
              length [() | d <- brDiagnostics result, diagCode d == DiagnosticCode "G03306"] @?= if differentGiven then 2 else 1,
    testCase "root ADR 0487 I1, I2: a given name J. before '. {year}' keeps its two periods and warns once at the head of style.toml" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite smith]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"smith\",\"type\":\"book\",\"title\":\"A Book\",\"publisher\":\"Pub\",\"author\":[{\"family\":\"Smith\",\"given\":\"J.\"}],\"issued\":{\"date-parts\":[[2020]]}}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") "\n[bibliography]\nstyle = 'chicago-author-date'\n"
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText, TargetHtml]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        let warned = [d | d <- brDiagnostics result, diagCode d == DiagnosticCode "G03307"]
        map diagMessage warned @?= ["文献 smith の author が「.」で終わり、続く書式の文字列が「.」で始まるので、「..」と出力します"]
        map diagSeverity warned @?= [Warning]
        [(takeFileName . siPath <$> Map.lookup (spanFile (diagSpan d)) (brSources result), spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- warned] @?= [(Just "style.toml", 0, 0)]
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("Smith, J.. 2020." `T.isInfixOf` output),
    testCase "root ADR 0487 I1: John before '. {year}' does not warn" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite smith]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"smith\",\"type\":\"book\",\"title\":\"A Book\",\"publisher\":\"Pub\",\"author\":[{\"family\":\"Smith\",\"given\":\"John\"}],\"issued\":{\"date-parts\":[[2020]]}}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") "\n[bibliography]\nstyle = 'chicago-author-date'\n"
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        [d | d <- brDiagnostics result, diagCode d == DiagnosticCode "G03307"] @?= []
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("Smith, John. 2020." `T.isInfixOf` output),
    testCase "root ADR 0487 I1: one list entry and two notes of the same work warn three times" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite a]。再[cite a]。\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"title\":\"Done.\",\"author\":[{\"family\":\"Smith\",\"given\":\"John\"}]}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") "\n[bibliography]\nstyle = 'chicago-notes-bibliography'\n"
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText, TargetHtml]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        [diagMessage d | d <- brDiagnostics result, diagCode d == DiagnosticCode "G03307"] @?= replicate 3 "文献 a の title が「.」で終わり、続く書式の文字列が「.」で始まるので、「..」と出力します",
    testCase "root ADR 0487 I3: no bundled style warns for names without a period, with one author and with seven" $
      forM_ ["ieee", "vancouver", "sist02", "unified-linguistics", "apa", "chicago-notes-bibliography", "chicago-author-date"] $ \name ->
        withBibProject "bibliography = [\"refs.json\"]" "本文[cite one]。[cite seven]。\n\n@bibliography\n" [("refs.json", TE.encodeUtf8 noPeriodRefsJson)] $ \tmp -> do
          TIO.appendFile (tmp </> "style.toml") ("\n[bibliography]\nstyle = '" <> name <> "'\n")
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          assertEqual (T.unpack name) [] (filter isError (brDiagnostics result))
          assertEqual (T.unpack name) [] [d | d <- brDiagnostics result, diagCode d == DiagnosticCode "G03307"]
          output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          assertBool (T.unpack name <> ": " <> T.unpack output) (not ("et al.." `T.isInfixOf` output))
          when (name == "vancouver") $ assertBool (T.unpack output) ("et al. An Article." `T.isInfixOf` output),
    testCase "root ADR 0470 I5: prepared identical-source marks reach S1 and PDF by distinct note contexts" $
      forM_ ["footnote", "endnote"] $ \channel -> do
        result <- withMiniInput fakeProvider miniManifest horizontalStyle "seed" [] $ \input geom fonts -> do
          let original = piBook input
              fid = case bookDocs original of Document file _ : _ -> file; _ -> FileId 0
              source = mkSpan fid 0 1
              items = [citeItem "a", citeItem "b"]
              mark = Cite source items
              raw = [Document fid [Block source Nothing Nothing (Paragraph Nothing [mark, Text source " / ", mark, Text source " / ", mark])]]
              style = emptyBibliographyStyle {bsCitationMode = Just "note", bsNoteChannel = Just channel} :: BibliographyStyle Int
              config = AssembleConfig Map.empty "{n}" Map.empty NumberPerBook [] "{n}" "{n}" Map.empty 16 NumberPerBook Map.empty "({chapter}.{n})"
              (assembled, diagnostics) = assemble config (\_ _ _ -> Right "") (prepareBibliographyNotes style raw)
              noteOccurrences = bibliographyNoteCitations (bookDocs assembled)
              prepared = Map.fromList [(ncoContext occurrence, (ncoSpan occurrence, ncoItems occurrence, [CiteText ("C" <> T.pack (show (nccNumber (ncoContext occurrence))))])) | occurrence <- noteOccurrences]
              book = original {bookDocs = bookDocs assembled, bookNoteCitationPieces = prepared}
              allLines layout = concat [slLine sl : concatMap snd (slNotes sl) | sl <- Map.elems (plLines layout)]
              allText layout = T.concat [bcText box | line <- allLines layout, Box _ box <- lineItems line]
          diagnostics @?= []
          map (nccNumber . ncoContext) noteOccurrences @?= [1, 2, 3]
          map (nccOccurrence . ncoContext) noteOccurrences @?= [0, 0, 0]
          map ncoSpan noteOccurrences @?= replicate 3 source
          map ncoItems noteOccurrences @?= replicate 3 items
          resolved <- layoutPdf input {piBook = book} geom fonts >>= either (assertFailure . show) pure
          forM_ ["C1", "C2", "C3"] $ \token -> T.count token (allText resolved) @?= 1
        either (assertFailure . show) pure result,
    testCase "root ADR 0470 I5: PDF keeps repeated document note contexts separate" $
      forM_ [(channel, chapterEnd, site, prefixCount, sameChapter) | (channel, chapterEnd) <- [(FootnoteChannel, False), (FootnoteChannel, True), (EndnoteChannel, False), (SidenoteChannel, False)], site <- [0 :: Int .. 3], prefixCount <- [0, 1], sameChapter <- [False, True]] $ \(channel, chapterEnd, site, prefixCount, sameChapter) -> do
        let style = horizontalStyle <> "\n[notes]\nnumbering='file'\nplacement='" <> (if chapterEnd then "chapter-end" else "page-foot") <> "'\n[endnotes]\nnumbering='file'\n" <> if channel == SidenoteChannel then "\n[sidenotes]\nwidth='6zw'\ngap='1zw'\n" else ""
        result <- withMiniInput fakeProvider miniManifest style "seed" [] $ \input geom fonts -> do
          let original = piBook input
              fid = case bookDocs original of Document file _ : _ -> file; _ -> FileId 0
              target = mkSpan fid 0 1
              citation = mkSpan fid 2 3
              items = [citeItem "a"]
              mark = Cite citation items
              para xs = Block target Nothing Nothing (Paragraph Nothing xs)
              note = case channel of FootnoteChannel -> Note; SidenoteChannel -> Sidenote; EndnoteChannel -> Endnote
              content = [Text target "X", note target 1 Nothing [para [mark]]]
              document =
                Document
                  fid
                  [ case site of
                      1 -> Block target Nothing Nothing (TableBlock (plainTable [AlignLeft] [] [[content]]))
                      2 -> Block target Nothing Nothing (TableBlock ((plainTable [AlignLeft] [] [[[Text target "cell"]]]) {tableCaption = Just content}))
                      3 -> Block target Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing (Just content) True [] False))
                      _ -> para content
                  ]
              table = Map.fromList [(NoteCitationContextInDocument target channel 1 0 k, (citation, items, [CiteText text])) | (k, text) <- [(prefixCount, "DOCZERO"), (prefixCount + 1, "DOCONE")]]
              chapterOf = if sameChapter then replicate (prefixCount + 2) 0 else [0 .. prefixCount + 1]
              book = original {bookDocs = replicate prefixCount (Document fid []) <> [document, document], bookChapterOf = chapterOf, bookNoteCitationPieces = table}
              allLines layout = concat [slLine sl : concatMap snd (slNotes sl) | sl <- Map.elems (plLines layout)] <> [ptLine part | placed <- concat (Map.elems (plSidenotes layout)), part <- psLines placed]
              allText layout = T.concat [bcText box | line <- allLines layout, Box _ box <- lineItems line]
          resolved <- layoutPdf input {piBook = book} geom fonts >>= either (assertFailure . show) pure
          forM_ ["DOCZERO", "DOCONE"] $ \token -> assertEqual (show (channel, chapterEnd, site, prefixCount, sameChapter, token)) 1 (T.count token (allText resolved))
        either (assertFailure . show) pure result,
    testGroup
      "PDF note occurrence consumers"
      [ testCase ("root ADR 0470 I5: PDF structural note ordinals in " <> name <> if vertical then " vertically" else " horizontally") $ do
          let style =
                replaceIn "writing-mode = \"horizontal\"" (if vertical then "writing-mode = \"vertical\"" else "writing-mode = \"horizontal\"") (replaceIn "lines = 30" "lines = 12" horizontalStyle)
                  <> (if channel == SidenoteChannel then "\n[sidenotes]\nwidth='6zw'\ngap='1zw'\n" else "")
                  <> "\n[notes]\nplacement='"
                  <> (if atChapterEnd then "chapter-end" else "page-foot")
                  <> "'\n"
                  <> if keeps then "\n[paragraph-styles.sidenote]\nline-breaks='keep'\n" else ""
          result <- withMiniInput fakeProvider miniManifest style "seed" [] $ \input geom fonts -> do
            pgVertical geom @?= vertical
            let original = piBook input
                fid = case bookDocs original of Document file _ : _ -> file; _ -> FileId 0
                target = mkSpan fid 0 1
                citation = mkSpan fid 2 3
                items = [citeItem "a"]
                mark = Cite citation items
                para xs = Block target Nothing Nothing (Paragraph Nothing xs)
                note = case channel of FootnoteChannel -> Note; SidenoteChannel -> Sidenote; EndnoteChannel -> Endnote
                body n = if n == (1 :: Int) then if channel == SidenoteChannel then [para (if keeps then [mark, LineBreak target, mark, LineBreak target, mark] else [mark, mark, mark])] else [para [Lang target "en" [mark, mark]], para [mark]] else [para [mark]]
                content = [mark, note target 1 Nothing (body 1)] <> [note target 2 Nothing (body 2) | channel /= SidenoteChannel]
                base = original {bookDocs = [Document fid [para content]], bookCitationPieces = Map.singleton citation [(items, [CiteText "G"])]}
                table = Map.fromList [(NoteCitationContext target channel n occurrence, (citation, items, [CiteText text])) | (n, occurrence, text) <- [(1, 0, "C0"), (1, 1, "C1"), (1, 2, "C2"), (2, 0, "D0")]]
                allLines layout = concat [slLine sl : concatMap snd (slNotes sl) | sl <- Map.elems (plLines layout)] <> [ptLine part | placed <- concat (Map.elems (plSidenotes layout)), part <- psLines placed]
                allText layout = T.concat [bcText box | line <- allLines layout, Box _ box <- lineItems line]
                equivalent = Map.map (\(source, values, _) -> (source, values, [CiteText "G"])) table
                mismatched = Map.map (\(source, _, pieces) -> (source, [citeItem "different"], pieces)) table
            legacy <- layoutPdf input {piBook = base} geom fonts >>= either (assertFailure . show) pure
            resolved <- layoutPdf input {piBook = base {bookNoteCitationPieces = table}} geom fonts >>= either (assertFailure . show) pure
            let text = allText resolved
            forM_ ["C0", "C1", "C2"] $ \token -> T.count token text @?= 1
            T.count "D0" text @?= if channel == SidenoteChannel then 0 else 1
            T.count "G" text @?= 1
            T.count "G" (allText legacy) @?= if channel == SidenoteChannel then 4 else 5
            assertBool "all note bodies fit" (all (null . poUnmet) (plPages resolved))
            forM_ [equivalent, mismatched] $ \prepared -> do
              control <- layoutPdf input {piBook = base {bookNoteCitationPieces = prepared}} geom fonts >>= either (assertFailure . show) pure
              map lineItems (allLines control) @?= map lineItems (allLines legacy)
          either (assertFailure . show) pure result
      | (name, channel, atChapterEnd, vertical, keeps) <- [(name, channel, atChapterEnd, vertical, False) | (name, channel, atChapterEnd) <- [("footnotes", FootnoteChannel, False), ("chapter notes", FootnoteChannel, True), ("endnotes", EndnoteChannel, False)], vertical <- [False, True]] <> [("sidenotes", SidenoteChannel, False, False, False), ("kept sidenotes", SidenoteChannel, False, False, True)]
      ],
    testCase "root ADR 0470 I5 root ADR 0495 I3, root ADR 0547 I2, I3: final page-local first-note notation ranges stop PDF generation (G03171)" $
      forM_ [(50, False, True), (51, False, True), (51, True, True), (51, False, False)] $ \(targetNumber, resetPage, usePieces) -> do
        let style = replaceIn "size = \"A5\"" "size = { width = \"841mm\", height = \"1189mm\" }" (replaceIn "lines = 30" "lines = 150" horizontalStyle) <> "\n[notes]\nnumbering='page'\n"
        result <- withMiniInput fakeProvider miniManifest style "seed" [] $ \input geom fonts -> do
          let original = piBook input
              fid = case bookDocs original of Document file _ : _ -> file; _ -> FileId 0
              target = mkSpan fid 0 1
              citation = mkSpan fid 2 3
              items = [citeItem "a"]
              nodes = concat [[LineBreak target | resetPage && n == targetNumber, _ <- [1 .. 150 :: Int]] <> [Note target n Nothing (noteBody target (if n == targetNumber + 1 then [Cite citation items] else [Text target "x"]))] | n <- [1 .. targetNumber + 1]]
              piece = CiteNoteNumber target targetNumber (Just "circled") Nothing
              prepared = Map.singleton (NoteCitationContext target FootnoteChannel (if usePieces then targetNumber + 1 else 999) 0) (citation, items, [piece])
              book = original {bookDocs = [Document fid [Block target Nothing Nothing (Paragraph Nothing nodes)]], bookNoteCitationPieces = prepared}
          -- the pages settled before the notes are numbered per page, then numbered on them as the product does
          initial@(Settled _ _ _ initialPages) <- settlePages lineSpacing input {piBook = book} geom fonts >>= either (assertFailure . show) pure
          unless resetPage (length initialPages @?= 1)
          let final = numberPages initial
          if targetNumber == 50 || resetPage || not usePieces
            then do
              layout <- either (assertFailure . show) pure final
              let finalReferenceText = [bcText box | sl <- Map.elems (plLines layout), line <- slLine sl : concatMap snd (slNotes sl), Box _ box <- lineItems line, Just markBox <- [bcMark box], Just CiteNoteMarkNumber {} <- [mbNumber markBox]]
              finalReferenceText @?= [if resetPage then "①" else "㊿" | usePieces]
            else case final of
              Left ds -> do
                -- root ADR 0547 I2, I3: a first-note number the notation cannot write is G03171
                codesOf ds @?= ["G03171"]
                map diagSpan ds @?= [mkSpan (piStyleFile input) 0 0]
              Right _ -> assertFailure "an actual first-note number outside circled must stop the PDF"
        either (assertFailure . show) pure result,
    testCase "root ADR 0470 I5 root ADR 0495 I3: note-local ordinals retain deferred first-note targets during page renumbering" $ do
      result <- withMiniInput fakeProvider miniManifest (replaceIn "lines = 30" "lines = 5" horizontalStyle <> "\n[notes]\nnumbering='page'\n") "seed" [] $ \input geom fonts -> do
        let original = piBook input
            fid = case bookDocs original of Document file _ : _ -> file; _ -> FileId 0
            target = mkSpan fid 0 1
            citation = mkSpan fid 2 3
            items = [citeItem "a"]
            mark = Cite citation items
            note n body = Note target n Nothing (noteBody target body)
            filler = concat (replicate 7 [Text target "あ", LineBreak target])
            source = [Text target "始", note 1 [Text target "unrelated"], LineBreak target] <> filler <> [Text target "次", note 2 [mark, Text target " / ", mark], LineBreak target] <> filler <> [Text target "後", note 3 [mark]]
            reference = [CiteNoteNumber target 2 Nothing (Just "2")]
            table = Map.fromList [(NoteCitationContext target FootnoteChannel n occurrence, (citation, items, pieces)) | (n, occurrence, pieces) <- [(2, 0, [CiteText "FIRST"]), (2, 1, reference), (3, 0, reference)]]
            book = original {bookDocs = [Document fid [Block target Nothing Nothing (Paragraph Nothing source)]], bookNoteCitationPieces = table}
            allLines lines' = concat [slLine sl : concatMap snd (slNotes sl) | sl <- Map.elems lines']
            references lines' = [(mnNumber number, bcText box) | line <- allLines lines', Box _ box <- lineItems line, Just markBox <- [bcMark box], Just number@CiteNoteMarkNumber {} <- [mbNumber markBox]]
            calls lines' = length [() | line <- allLines lines', Box _ box <- lineItems line, Just markBox <- [bcMark box], Just number <- [mbNumber markBox], mnCall number]
        -- the lines settled before the notes are numbered per page, and those numbered on them
        initial@(Settled _ _ built _) <- settlePages lineSpacing input {piBook = book} geom fonts >>= either (assertFailure . show) pure
        numbered <- either (assertFailure . show) pure (numberPages initial)
        references (bLines built) @?= [(2, "2"), (2, "2")]
        references (plLines numbered) @?= [(1, "1"), (1, "1")]
        calls (bLines built) @?= 3
        calls (plLines numbered) @?= 3
      either (assertFailure . show) pure result,
    testCase "root ADR 0470 I5 root ADR 0495 I3: shared-span first notes retain S1 identity, page renumbering and non-page-local fallbacks" $
      forM_ [("page", False), ("book", False), ("page", True)] $ \(numbering, endnotes) -> do
        result <- withMiniInput fakeProvider miniManifest (replaceIn "lines = 30" "lines = 5" horizontalStyle <> "\n[notes]\nnumbering='" <> numbering <> "'\n") "seed" [] $ \input geom fonts -> do
          let original = piBook input
              fid = case bookDocs original of Document file _ : _ -> file; _ -> FileId 0
              target = mkSpan fid 0 1
              citation = mkSpan fid 2 3
              note = if endnotes then Endnote else Note
              filler = concat (replicate 7 [Text target "あ", LineBreak target])
              content = [Text target "始", note target 1 Nothing (noteBody target [Text target "first"]), LineBreak target] <> filler <> [Text target "次", note target 2 Nothing (noteBody target [Text target "second"]), LineBreak target, Text citation "参[", Cite citation [citeItem "a"], Text citation "/", Cite citation [citeItem "b"], Text citation "]"]
              pieces = Map.singleton citation [([citeItem "a"], [CiteNoteNumber target 1 (Just "kanji") (Just "一")]), ([citeItem "b"], [CiteNoteNumber target 2 (Just "kanji") (Just "二")])]
              book = original {bookDocs = [Document fid [Block target Nothing Nothing (Paragraph Nothing content)]], bookCitationPieces = pieces}
              deferred lines' = [(mnNumber number, bcText box) | sl <- Map.elems lines', Box _ box <- lineItems (slLine sl), Just mark <- [bcMark box], Just number@CiteNoteMarkNumber {} <- [mbNumber mark]]
              calls lines' = length [() | sl <- Map.elems lines', Box _ box <- lineItems (slLine sl), Just mark <- [bcMark box], Just number <- [mbNumber mark], mnCall number]
              text lines' = T.concat [bcText box | sl <- Map.elems lines', Box _ box <- lineItems (slLine sl)]
              pageLocal = numbering == "page" && not endnotes
          -- the lines settled before the notes are numbered per page, and those numbered on them
          unnumbered@(Settled _ _ built _) <- settlePages lineSpacing input {piBook = book} geom fonts >>= either (assertFailure . show) pure
          deferred (bLines built) @?= if pageLocal then [(1, "一"), (2, "二")] else []
          numberedLayout <- either (assertFailure . show) pure (numberPages unnumbered)
          assertBool "notes reach separate physical pages" (length (gridPages numberedLayout) >= 2)
          deferred (plLines numberedLayout) @?= if pageLocal then [(1, "一"), (1, "一")] else []
          assertBool "the reference text keeps its resolved or ordinary form" ((if pageLocal then "参[一/一]" else "参[一/二]") `T.isInfixOf` text (plLines numberedLayout))
          calls (plLines numberedLayout) @?= calls (bLines built)
          when pageLocal $ calls (plLines numberedLayout) @?= 2
        either (assertFailure . show) pure result,
    testCase "root ADR 0470 I2: relative hanging indent retains font units without a PDF grid" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        let declaration = T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}']" (T.replace "hanging-indent='0pt'" "hanging-indent='1.5zw'" customBibliographyDeclaration))
        TIO.writeFile (tmp </> "style.toml") declaration
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "HTML-only dimensions need no PDF grid" [] (filter isError (brDiagnostics result))
        html <- TIO.readFile (tmp </> "build/html/a.html")
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        forM_ [html, xhtml] $ \output ->
          assertBool (T.unpack output) ("padding-inline-start: 1.5em; text-indent: -1.5em" `T.isInfixOf` output),
    testCase "root ADR 0470 I2: hanging indent offsets only continuation lines in both writing directions" $
      forM_ [False, True] $ \vertical -> do
        let declaration = T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}']" (T.replace "hanging-indent='0pt'" "hanging-indent='20pt'" customBibliographyDeclaration))
            style = replaceIn "writing-mode = \"horizontal\"" (if vertical then "writing-mode = \"vertical\"" else "writing-mode = \"horizontal\"") (replaceIn "lines = 30" "lines = 12" horizontalStyle) <> TE.encodeUtf8 declaration
            manifest = "bibliography = [\"refs.json\"]\n" <> miniManifest
            records = TE.encodeUtf8 ("[{\"id\":\"a\",\"title\":\"" <> T.replicate 30 "あ" <> "\"}]")
        result <- withMiniInput fakeProvider manifest style "[cite a]\n\n@bibliography\n" [("refs.json", records)] $ \input geom fonts -> do
          layout <- layoutPdf input geom fonts >>= either (assertFailure . show) pure
          let entries = [sl | sl <- Map.elems (plLines layout), "あ" `T.isInfixOf` setLineText sl]
          assertBool "entry wraps" (length entries >= 2)
          map slIndent entries @?= 0 : replicate (length entries - 1) (20 * pt)
          assertBool "no fixed numeric label" (not (any (T.isInfixOf "[1]" . setLineText) entries))
        either (assertFailure . show) pure result,
    testCase "root ADR 0470: project loading retains the last complete CSL record without changing legacy entries"
      $ withBibProject
        "bibliography = [\"first.json\", \"second.json\"]"
        "[cite shared]\n\n@bibliography\n"
        [ ("first.json", "[{\"id\":\"shared\",\"title\":\"Earlier\",\"DOI\":\"old\"}]"),
          ("second.json", "[{\"id\":\"shared\",\"title\":\"Later\",\"DOI\":\"10.1/later\",\"publisher-place\":\"Kyoto\"}]")
        ]
      $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}, {publisher-place}, DOI {DOI}.']" customBibliographyDeclaration))
        ev <- evaluateProject Dev tmp
        case ev of
          Left failure -> assertFailure (show (pfDiagnostics failure))
          Right e -> do
            map diagCode (filter isError (evDiagnostics e)) @?= []
            Map.map entryText (evBibliography e) @?= Map.singleton "shared" "Later."
            maybe [] (map entryText . Map.elems . bookBibliographyEntries) (evBook e) @?= ["Later, Kyoto, DOI 10.1/later."],
    testCase "root ADR 0547 I2, I3: a locator label without a declared style is G03166 at the citation" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a chapter=2]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        map diagCode (filter isError (brDiagnostics result)) @?= [DiagnosticCode "G03166"],
    testCase "root ADR 0385 I1: locator and literal affixes reach every text output" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a chapter=2 prefix=\"<a>&\\[cite x\\]\" suffix=\"?\"]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        let declaration = T.replace "citation=['ref-{number}']" "citation=['ref-{number}', ', {locator}']" (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration)
        TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.locator-labels]\nchapter=['ch.', 'chs.']\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("(<a>&[cite x]ref-1, ch. 2?)" `T.isInfixOf` output)
        html <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack html) ("&lt;a&gt;&amp;[cite x]ref-" `T.isInfixOf` html)
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        assertBool (T.unpack xhtml) ("&lt;a&gt;&amp;[cite x]ref-" `T.isInfixOf` xhtml),
    testCase "root ADR 0878 I1: a locator of any of the 26 kinds shows its value or is an error in every bundled style" $ do
      let styles = filter (/= "golem") builtinBibliographyNames
          kinds = map locatorLabelName [minBound .. maxBound]
      (length styles, length kinds) @?= (7, 26)
      shown <- forM styles $ \name -> do
        marks <- forM kinds $ \kind ->
          withBibProject "bibliography = [\"refs.json\"]" ("本文[cite a " <> kind <> "=7319]。\n\n@bibliography\n") [("refs.json", locatedRefsJson)] $ \tmp -> do
            TIO.appendFile (tmp </> "style.toml") ("\n[bibliography]\nstyle = '" <> name <> "'\n")
            TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
            result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
            case map diagCode (filter isError (brDiagnostics result)) of
              [] -> do
                output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
                assertBool (T.unpack (name <> " " <> kind <> ": " <> output)) ("7319" `T.isInfixOf` output)
                pure [kind]
              codes -> [] <$ assertEqual (T.unpack (name <> " " <> kind)) [DiagnosticCode "G03166"] (nub codes)
        pure (name, concat marks)
      -- a style that refuses every locator would hold I1 too
      [(name, kindsShown) | (name, kindsShown) <- shown, name `elem` ["sist02", "vancouver"]]
        @?= [("vancouver", ["chapter", "page"]), ("sist02", ["chapter", "page"])],
    testCase "root ADR 0878 I1, I2: the marks of sist02 and vancouver are those of the table" $
      forM_ [("sist02", "[1, p. 112-115]"), ("vancouver", "[1, p. 112-5]")] $ \(name, range) -> do
        let marks =
              [ ("[cite a]", Right "[1]"),
                ("[cite a page=12]", Right "[1, p. 12]"),
                ("[cite a page=112...115]", Right range),
                ("[cite a section=2]", Left "G03166"),
                ("[cites: [cite a page=12]|[cite b]]", Right "[1, p. 12], [2]")
              ]
        forM_ marks $ \(mark, expected) ->
          withBibProject "bibliography = [\"refs.json\"]" ("本文" <> mark <> "。\n\n@bibliography\n") [("refs.json", locatedRefsJson)] $ \tmp -> do
            TIO.appendFile (tmp </> "style.toml") ("\n[bibliography]\nstyle = '" <> name <> "'\n")
            TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
            result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
            let codes = map diagCode (filter isError (brDiagnostics result))
            case expected of
              Left code -> assertEqual (T.unpack (name <> " " <> mark)) [DiagnosticCode code] codes
              Right text -> do
                assertEqual (T.unpack (name <> " " <> mark)) [] codes
                output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
                assertBool (T.unpack (name <> " " <> mark <> ": " <> output)) (("本文" <> text <> "。") `T.isInfixOf` output),
    testCase "root ADR 0878 I2, I3, A1: a page adds only the locator to the mark in PDF, HTML, EPUB and text" $
      forM_ ["sist02", "vancouver"] $ \name -> do
        let selected = "\n[bibliography]\nstyle = '" <> name <> "'\n"
            outputs :: T.Text -> IO [(T.Text, T.Text)]
            outputs mark = do
              let source = "本文" <> mark <> "。\n\n@bibliography\n"
              texts <- withBibProject "bibliography = [\"refs.json\"]" source [("refs.json", locatedRefsJson)] $ \tmp -> do
                TIO.appendFile (tmp </> "style.toml") selected
                TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
                result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
                assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
                text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
                html <- TIO.readFile (tmp </> "build/html/a.html")
                archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
                let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
                pure [("text", text), ("HTML", visibleText html), ("EPUB", visibleText xhtml)]
              pages <- pagesMini "bibliography = [\"refs.json\"]\n" (horizontalStyle <> TE.encodeUtf8 selected) source [("refs.json", locatedRefsJson)] Map.empty
              pdf <- either (assertFailure . show) (pure . T.concat . concat) pages
              pure (("PDF", pdf) : texts)
            -- the lines of the PDF, joined, have no glyphs of spaces
            markIn output text = if output == "PDF" then T.replace " " "" text else text
        plain <- outputs "[cite a]"
        located <- outputs "[cite a page=12]"
        forM_ (zip plain located) $ \((output, without), (_, with)) -> do
          let label = T.unpack (name <> " " <> output <> ": ")
          assertBool (label <> T.unpack with) (("本文" <> markIn output "[1, p. 12]" <> "。") `T.isInfixOf` with)
          assertBool (label <> T.unpack without) ("本文[1]。" `T.isInfixOf` without)
          assertBool (label <> T.unpack without) (markIn output "An Article" `T.isInfixOf` without)
          assertEqual label without (T.replace (markIn output "[1, p. 12]") "[1]" with),
    testCase "root ADR 0470 I6: a selected bundled IEEE book matches the primary example" $
      let records = "[{\"id\":\"robot\",\"type\":\"book\",\"author\":[{\"family\":\"Klaus\",\"given\":\"B.\"},{\"family\":\"Horn\",\"given\":\"P.\"}],\"title\":\"Robot Vision\",\"publisher\":\"MIT Press\",\"publisher-place\":\"Cambridge, MA, USA\",\"issued\":{\"date-parts\":[[1986]]}}]"
       in withBibProject "bibliography = [\"refs.json\"]" "[cite robot]\n\n@bibliography\n" [("refs.json", records)] $ \tmp -> do
            TIO.appendFile (tmp </> "style.toml") "\n[bibliography]\nstyle='ieee'\n"
            TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
            result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
            assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
            output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
            assertBool (T.unpack output) ("B. Klaus and P. Horn, Robot Vision. Cambridge, MA, USA: MIT Press, 1986." `T.isInfixOf` output),
    testCase "root ADR 0488 I1, I3: same-author years receive suffixes in citation order after number notation" $
      forM_ [False, True] $ \languageOverride ->
        let records = "[{\"id\":\"z\",\"type\":\"book\",\"language\":\"en\",\"title\":\"Z\",\"author\":[{\"family\":\"Author\",\"given\":\"One\"}],\"issued\":{\"date-parts\":[[1988]]}},{\"id\":\"a\",\"type\":\"book\",\"language\":\"en\",\"title\":\"A\",\"author\":[{\"family\":\"Author\",\"given\":\"One\"}],\"issued\":{\"date-parts\":[[1988]]}},{\"id\":\"unused\",\"type\":\"book\",\"author\":[{\"family\":\"Author\",\"given\":\"One\"}],\"issued\":{\"date-parts\":[[1988]]}}]"
         in withBibProject "bibliography = [\"refs.json\"]" "[cite z] [cite a]\n\n@bibliography\n" [("refs.json", records)] $ \tmp -> do
              let base = T.replace "citation=['ref-{number}']" "citation=['{year:kanji-digits}']" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title} {year:kanji-digits}.']" customBibliographyDeclaration)
                  declaration = if languageOverride then base <> "\n[bibliography.styles.custom.languages.ja]\nyear-suffix=true\n" else T.replace "year-suffix=false" "year-suffix=true" base
              TIO.appendFile (tmp </> "style.toml") declaration
              TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
              result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
              output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
              assertBool (T.unpack output) (all (`T.isInfixOf` output) ["(一九八八a) (一九八八b)", "Z 一九八八a.", "A 一九八八b."])
              -- Works in one mark count in written order.
              TIO.writeFile (tmp </> "a.gm") "[cites: [cite a]|[cite z]]\n\n@bibliography\n"
              marked <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              assertEqual "marked errors" [] (map diagCode (filter isError (brDiagnostics marked)))
              markedText <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
              assertBool (T.unpack markedText) (all (`T.isInfixOf` markedText) ["(一九八八a, 一九八八b)", "Z 一九八八b.", "A 一九八八a."])
              -- Separate bibliography scopes do not disambiguate each other.
              TIO.writeFile (tmp </> "a.gm") "[cite z]\n\n@bibliography\n\n[cite a]\n\n@bibliography\n"
              scoped <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              assertEqual "scoped errors" [] (map diagCode (filter isError (brDiagnostics scoped)))
              scopedText <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
              T.count "(一九八八)" scopedText @?= 2
              -- An uncited peer does not make a single cited work ambiguous.
              TIO.writeFile (tmp </> "a.gm") "[cite z]\n\n@bibliography\n"
              single <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              assertEqual "single errors" [] (map diagCode (filter isError (brDiagnostics single)))
              singleText <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
              T.count "(一九八八)" singleText @?= 1,
    testCase "root ADR 0488 I2, I4, I6: single authors precede coauthored works in marks and lists without suffixes" $ do
      let records = TE.encodeUtf8 "[{\"id\":\"kr\",\"type\":\"book\",\"language\":\"en\",\"title\":\"KR\",\"author\":[{\"family\":\"Kudo\"},{\"family\":\"Richardson\"}],\"issued\":{\"date-parts\":[[2018]]}},{\"id\":\"k\",\"type\":\"book\",\"language\":\"en\",\"title\":\"Solo\",\"author\":[{\"family\":\"Kudo\"}],\"issued\":{\"date-parts\":[[2018]]}},{\"id\":\"km\",\"type\":\"book\",\"language\":\"en\",\"title\":\"KM\",\"author\":[{\"family\":\"Kudo\"},{\"family\":\"Matsumoto\"}],\"issued\":{\"date-parts\":[[2018]]}},{\"id\":\"abe\",\"type\":\"book\",\"language\":\"en\",\"title\":\"Abe\",\"author\":[{\"family\":\"Abe\"},{\"family\":\"Zeta\"}],\"issued\":{\"date-parts\":[[2018]]}}]"
      withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite kr]|[cite k]|[cite km]|[cite abe]]\n\n@bibliography\n" [("refs.json", records)] $ \tmp -> do
        let declaration =
              T.replace "sort=['citation']" "sort=['author', 'year', 'title']"
                $ T.replace "year-suffix=false" "year-suffix=true"
                $ T.replace "citation-sort='written'" "citation-sort='author-year'"
                $ T.replace "citation=['ref-{number}']" "citation=['{title} {year}']"
                $ T.replace "pieces=['DOI {DOI}.']" "pieces=['{title} {year}.']" customBibliographyDeclaration
        TIO.appendFile (tmp </> "style.toml") (declaration <> "[bibliography.styles.custom.names.author]\npart-delimiter=' '\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("(Abe 2018, Solo 2018, KM 2018, KR 2018)" `T.isInfixOf` output)
        let listed = snd (T.breakOn "Abe 2018." output)
            positions = [T.length (fst (T.breakOn entry listed)) | entry <- ["Abe 2018.", "Solo 2018.", "KM 2018.", "KR 2018."]]
        assertBool (T.unpack output) (positions == sort positions && all (< T.length listed) positions),
    testCase "root ADR 0470: citation year order keeps locators and affixes on their keys" $
      forM_ [False, True] $ \languageOverride ->
        let records = "[{\"id\":\"a\",\"language\":\"en\",\"issued\":{\"date-parts\":[[1990]]}},{\"id\":\"b\",\"language\":\"en\",\"issued\":{\"date-parts\":[[1970]]}},{\"id\":\"c\",\"language\":\"en\",\"issued\":{\"date-parts\":[[1985]]}}]"
         in withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite a page=11 prefix=\"A\"]|[cite b page=22 prefix=\"B\"]|[cite c page=33 prefix=\"C\"]]\n" [("refs.json", records)] $ \tmp -> do
              let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
                  ordered = if languageOverride then base <> "\n[bibliography.styles.custom.languages.ja]\ncitation-sort='year'\n" else T.replace "citation-sort='written'" "citation-sort='year'" base
                  declaration = T.replace "citation=['ref-{number}']" "citation=['ref-{number}', ', {locator}']" ordered
              TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.locator-labels]\npage=['p.', 'pp.']\n")
              TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
              result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
              assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
              output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
              assertBool (T.unpack output) ("(Bref-2, p. 22, Cref-3, p. 33, Aref-1, p. 11)" `T.isInfixOf` output),
    testCase "root ADR 0470: formatted citation numbers retain bibliography links" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        let declaration = T.replace "ref-{number}" "{number:kanji}" (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration)
        TIO.appendFile (tmp </> "style.toml") declaration
        TIO.appendFile (tmp </> "manifest.toml") "[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
        html <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack html) ("#cite-a\">一</a>" `T.isInfixOf` html)
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        assertBool (T.unpack xhtml) ("#cite-a\">一</a>" `T.isInfixOf` xhtml),
    testCase "root ADR 0385: default style emits literal affixes in every text output" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a prefix=\"<a>&\\[cite x\\]\" suffix=\"?\"]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("[<a>&[cite x]1?]" `T.isInfixOf` output)
        html <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack html) ("&lt;a&gt;&amp;[cite x]" `T.isInfixOf` html),
    testCase "root ADR 0480 I1, root ADR 0547 I2, I3: final record language controls the required sort separator (G03166)" $
      forM_ ["en", "ja"] $ \language ->
        withBibProject "bibliography = [\"refs.json\"]" "本文[cite a]。\n" [("refs.json", TE.encodeUtf8 ("[{\"id\":\"a\",\"language\":\"" <> language <> "\",\"author\":[{\"family\":\"Smith\",\"given\":\"John\",\"golem-sort-key\":\"Smith\"}]}]"))] $ \tmp -> do
          let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
          TIO.appendFile (tmp </> "style.toml") (base <> "\n[bibliography.styles.custom.languages.ja]\nsort=['author']\n[bibliography.styles.custom.languages.ja.names.author]\npart-delimiter=''\n")
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          let errors = filter isError (brDiagnostics result)
          if language == "en"
            then do
              -- root ADR 0547 I2, I3: a missing item is G03166
              map diagCode errors @?= [DiagnosticCode "G03166"]
              assertBool (show errors) (all (T.isInfixOf "names.author.part-delimiter" . diagMessage) errors)
            else assertEqual "explicit empty Japanese separator" [] errors,
    testCase "root ADR 0480 I2: explicit locator placement and spacing reach all text outputs" $
      forM_ [(position, delimiter) | position <- ["before", "after"], delimiter <- ["", " ", "  ", " | "]] $ \(position, delimiter) ->
        withBibProject "bibliography = [\"refs.json\"]" "本文[cite a page=5]。\n" [("refs.json", abcJson)] $ \tmp -> do
          createDirectoryIfMissing True (tmp </> "fonts")
          forM_ fakeFontFiles $ \(path, bytes) -> BS.writeFile (tmp </> path) bytes
          let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
              expected = if position == "before" then "頁" <> delimiter <> "5" else "5" <> delimiter <> "頁"
          TIO.appendFile (tmp </> "style.toml") (T.replace "citation=['ref-{number}']" "citation=['{locator}']" base <> "locator-labels={page=['頁','頁']}\nlocator-positions={page='" <> position <> "'}\nlocator-delimiters={page='" <> delimiter <> "'}\n")
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          assertBool (T.unpack text) (("(" <> expected <> ")") `T.isInfixOf` text)
          html <- TIO.readFile (tmp </> "build/html/a.html")
          let visible = T.pack . outside False . T.unpack
              outside _ [] = []
              outside _ ('<' : cs) = outside True cs
              outside _ ('>' : cs) = outside False cs
              outside True (_ : cs) = outside True cs
              outside False (c : cs) = c : outside False cs
          assertBool (T.unpack html) (expected `T.isInfixOf` visible html)
          assertBool "literal delimiter is preserved" (("white-space: pre\">" <> delimiter <> "</span>") `T.isInfixOf` html)
          archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
          let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
          assertBool (T.unpack xhtml) (expected `T.isInfixOf` visible xhtml)
          BS.appendFile (tmp </> "style.toml") fakeBody
          forM_ [False, True] $ \kept -> do
            let mark = "[cite a page=\"" <> T.replicate 21 "1" <> "\"]"
                source = if kept then "[style no-break: " <> mark <> "]\n" else mark <> "\n"
            TIO.writeFile (tmp </> "a.gm") source
            pdf <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
            assertEqual "PDF has no errors" [] (filter isError (brDiagnostics pdf))
            let overflowCodes = [code | d <- brDiagnostics pdf, let DiagnosticCode code = diagCode d, code `elem` ["G07105", "G07122"]]
            assertEqual "ordinary overflow remains distinct from a user no-break range" [if kept then "G07122" else "G07105"] overflowCodes,
    testCase "root ADR 0480 I3: citation and year templates follow the selected record type" $
      forM_ (["typed", "global", "empty"] :: [T.Text]) $ \bookTemplate ->
        withBibProject "bibliography = [\"refs.json\"]" "通常 [cites: [cite b]|[cite a]|[cite r]|[cite m]]。\n\n年 [cites: [cite b form=year]|[cite a form=year]|[cite r form=year]|[cite m form=year]]。\n" [("refs.json", "[{\"id\":\"b\",\"type\":\"book\",\"title\":\"Book\",\"issued\":{\"date-parts\":[[2001]]}},{\"id\":\"a\",\"type\":\"article-journal\",\"title\":\"Article\",\"issued\":{\"date-parts\":[[2002]]}},{\"id\":\"r\",\"type\":\"report\",\"title\":\"Report\",\"issued\":{\"date-parts\":[[2003]]}},{\"id\":\"m\",\"title\":\"Missing\",\"issued\":{\"date-parts\":[[2004]]}}]")] $ \tmp -> do
          let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
              global = T.replace "citation-mode='numeric'" "citation-mode='author-year'\ncitation-year=['GY-{year}']" (T.replace "citation=['ref-{number}']" "citation=['G-{title}']" base)
              book = case bookTemplate of "typed" -> "citation=['B-{title}']\ncitation-year=['BY-{year}']\n"; "empty" -> "citation=[]\ncitation-year=[]\n"; _ -> ""
              typed = "\n[bibliography.styles.custom.types.book]\npieces=[]\n" <> book <> "[bibliography.styles.custom.types.article-journal]\npieces=[]\ncitation=['A-{title}']\ncitation-year=['AY-{year}']\n[bibliography.styles.custom.types.default]\npieces=[]\ncitation=['D-{title}']\ncitation-year=['DY-{year}']\n"
              normalBook = case bookTemplate of "typed" -> "B-Book, "; "empty" -> ""; _ -> "G-Book, "
              yearBook = case bookTemplate of "typed" -> "BY-2001, "; "empty" -> ""; _ -> "GY-2001, "
          TIO.appendFile (tmp </> "style.toml") (global <> typed)
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          assertBool (T.unpack output) (("(" <> normalBook <> "A-Article, D-Report, D-Missing)") `T.isInfixOf` output)
          assertBool (T.unpack output) (("(" <> yearBook <> "AY-2002, DY-2003, DY-2004)") `T.isInfixOf` output),
    testCase "root ADR 0480 I3: a non-string CSL type is absent rather than an inferred type name" $
      withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite n]|[cite s]|[cite absent]]\n" [("refs.json", "[{\"id\":\"n\",\"type\":1,\"title\":\"Number\"},{\"id\":\"s\",\"type\":\"1\",\"title\":\"String\"},{\"id\":\"absent\",\"type\":null,\"title\":\"Absent\"}]")] $ \tmp -> do
        let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
        TIO.appendFile (tmp </> "style.toml") (base <> "[bibliography.styles.custom.types.default]\npieces=[]\ncitation=['D-{title}']\n[bibliography.styles.custom.types.'1']\npieces=[]\ncitation=['S-{title}']\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("(D-Number, S-String, D-Absent)" `T.isInfixOf` output),
    testCase "root ADR 0480 I4: author-year order uses raw author keys stable unknown years and original citation payloads" $ do
      let records = TE.encodeUtf8 "[{\"id\":\"b\",\"language\":\"en\",\"author\":[{\"family\":\"Beta\"}],\"issued\":{\"date-parts\":[[1900]]}},{\"id\":\"z\",\"language\":\"en\",\"author\":[{\"family\":\"Alpha\"}],\"issued\":{\"date-parts\":[[2000]]}},{\"id\":\"x\",\"language\":\"en\",\"author\":[{\"family\":\"Alpha\"}],\"issued\":{\"literal\":\"寛永某年\"}},{\"id\":\"c\",\"language\":\"en\",\"author\":[{\"family\":\"Alpha\"}]},{\"id\":\"a\",\"language\":\"en\",\"author\":[{\"family\":\"Alpha\"}],\"issued\":{\"date-parts\":[[2000]]}},{\"id\":\"g\",\"language\":\"en\",\"author\":[{\"family\":\"Gamma\",\"golem-sort-key\":\"Able\"}],\"issued\":{\"date-parts\":[[2020]]}},{\"id\":\"e\",\"language\":\"en\",\"issued\":{\"date-parts\":[[1950]]}}]"
          source = "[cites: [cite b page=11 prefix=\"B\"]|[cite z page=22 prefix=\"A\"]|[cite x page=33 prefix=\"N\"]|[cite c page=44 prefix=\"M\"]|[cite a page=55 prefix=\"T\"]|[cite g page=66 prefix=\"G\"]|[cite e page=77 prefix=\"E\"]]\n"
          expected = "(Eref-7 p. 77, Gref-6 p. 66, Nref-3 p. 33, Mref-4 p. 44, Aref-2 p. 22, Tref-5 p. 55, Bref-1 p. 11)"
      withBibProject "bibliography = [\"refs.json\"]" source [("refs.json", records)] $ \tmp -> do
        let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
            declaration = T.replace "citation-sort='written'" "citation-sort='author-year'" (T.replace "citation=['ref-{number}']" "citation=['ref-{number}', ' {locator}']" base)
        TIO.appendFile (tmp </> "style.toml") (declaration <> "[bibliography.styles.custom.names.author]\npart-delimiter=' '\n[bibliography.styles.custom.locator-labels]\npage=['p.', 'pp.']\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) (expected `T.isInfixOf` output)
        html <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack html) (expected `T.isInfixOf` T.replace "\xA0" " " html)
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        assertBool (T.unpack xhtml) (expected `T.isInfixOf` T.replace "\xA0" " " xhtml),
    testCase "root ADR 0480 I4: book language chooses the order and record language chooses the author separator" $
      forM_ ["ja", "en"] $ \bookLanguage ->
        withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite ja]|[cite en]]\n" [("refs.json", "[{\"id\":\"ja\",\"language\":\"ja\",\"author\":[{\"family\":\"AA\",\"given\":\"A\"}]},{\"id\":\"en\",\"language\":\"en\",\"author\":[{\"family\":\"A\",\"given\":\"Z\"}]}]")] $ \tmp -> do
          let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
          TIO.appendFile (tmp </> "style.toml") (base <> "[bibliography.styles.custom.names.author]\npart-delimiter=' '\n[bibliography.styles.custom.languages.ja]\ncitation-sort='author-year'\n[bibliography.styles.custom.languages.ja.names.author]\npart-delimiter=''\n")
          manifest <- TIO.readFile (tmp </> "manifest.toml")
          TIO.writeFile (tmp </> "manifest.toml") (T.replace "language = \"ja\"" ("language = \"" <> bookLanguage <> "\"") manifest <> "[targets.text]\n")
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          let expected = if bookLanguage == "ja" then "(ref-2, ref-1)" else "(ref-1, ref-2)"
          assertBool (T.unpack output) (expected `T.isInfixOf` output),
    testCase "root ADR 0475 I5: non-string record languages follow the book language" $
      withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite n]|[cite en]|[cite absent]]\n" [("refs.json", "[{\"id\":\"n\",\"language\":1,\"title\":\"Number\"},{\"id\":\"en\",\"language\":\"en\",\"title\":\"English\"},{\"id\":\"absent\",\"language\":null,\"title\":\"Absent\"}]")] $ \tmp -> do
        let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
        TIO.appendFile (tmp </> "style.toml") (T.replace "citation=['ref-{number}']" "citation=['E-{title}']" base <> "[bibliography.styles.custom.languages.ja]\ncitation=['J-{title}']\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("(J-Number, E-English, J-Absent)" `T.isInfixOf` output),
    testCase "root ADR 0480 I4: citation author order adds no reading warning without an author-sorted list" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n" [("refs.json", TE.encodeUtf8 "[{\"id\":\"a\",\"author\":[{\"family\":\"山田\"}]}]")] $ \tmp -> do
        let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
        TIO.appendFile (tmp </> "style.toml") (T.replace "citation-sort='written'" "citation-sort='author-year'" base <> "[bibliography.styles.custom.names.author]\npart-delimiter=''\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        assertBool (show (brDiagnostics result)) (DiagnosticCode "G03306" `notElem` map diagCode (brDiagnostics result)),
    testCase "root ADR 0480 I5, I6: conditional links and explicit ordinals reach the shared outputs" $
      withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite a]|[cite b]|[cite c]|[cite d]|[cite e]|[cite f]]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"title\":\"A\",\"DOI\":\"10.1/<a>&\",\"URL\":\"https://example.org/hidden\",\"edition\":\"1\"},{\"id\":\"b\",\"title\":\"B\",\"DOI\":\"10.1/b\",\"edition\":\"2nd\"},{\"id\":\"c\",\"title\":\"C\",\"URL\":\"https://example.org/c?q=1&x=2\",\"edition\":\"1.5\"},{\"id\":\"d\",\"title\":\"D\",\"edition\":2},{\"id\":\"e\",\"title\":\"E\",\"DOI\":\"\",\"URL\":\"\",\"edition\":12},{\"id\":\"f\",\"title\":\"F\",\"edition\":\"123456789012345678901\"}]")] $ \tmp -> do
        let declaration = T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{title}: ', '{edition:ordinal-en}', ' doi={DOI}', '{!DOI} url={URL}', '{!DOI}{!URL} no-link']" customBibliographyDeclaration)
            expected = ["A: 1st doi=10.1/<a>&", "B: 2nd doi=10.1/b", "C: 1.5 url=https://example.org/c?q=1&x=2", "D: 2nd no-link", "E: 12th no-link", "F: 123456789012345678901st no-link"]
        TIO.appendFile (tmp </> "style.toml") declaration
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack text) (all (`T.isInfixOf` text) expected)
        html <- TIO.readFile (tmp </> "build/html/a.html")
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        forM_ [html, xhtml] $ \page -> do
          assertBool (T.unpack page) ("A: 1st doi=10.1/&lt;a&gt;&amp;" `T.isInfixOf` page)
          assertBool (T.unpack page) ("href=\"https://example.org/c?q=1&amp;x=2\"" `T.isInfixOf` page)
          assertBool "DOI suppresses the alternative URL" (not ("https://example.org/hidden" `T.isInfixOf` page))
          assertBool "literal values are escaped once" (not ("&amp;lt;" `T.isInfixOf` page)),
    testCase "root ADR 0480 I6, root ADR 0547 I2, I3: zero and negative string or JSON integer ordinals report G03171" $
      forM_ ["0", "-1", "\"0\"", "\"-1\""] $ \edition ->
        withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"edition\":" <> edition <> "}]")] $ \tmp -> do
          TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{edition:ordinal-en}']" customBibliographyDeclaration))
          result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
          map diagCode (filter isError (brDiagnostics result)) @?= [DiagnosticCode "G03171"],
    testCase "root ADR 0547 I2, I3: a record whose type has no format and no default is G03166" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"type\":\"article-journal\",\"DOI\":\"10.1/a\"}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") customBibliographyDeclaration
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        map diagCode (filter isError (brDiagnostics result)) @?= [DiagnosticCode "G03166"],
    testCase "root ADR 0547 I2, I3: a locator of a declared style without its label is G03166" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a chapter=2]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace "citation=['ref-{number}']" "citation=['ref-{number}', ' {locator}']" (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration))
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        map diagCode (filter isError (brDiagnostics result)) @?= [DiagnosticCode "G03166"],
    testCase "root ADR 0547 I2: a key not in the data is G02021 at the citation alone" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a] [cite nosuch]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration)
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        map diagCode (filter isError (brDiagnostics result)) @?= [DiagnosticCode "G02021"],
    testCase "root ADR 0480 I6: unscaled JSON integer coefficients reach explicit ordinal formatting without narrowing" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"edition\":123456789012345678901,\"volume\":123456789012345678903,\"issued\":{\"date-parts\":[[1e1000000000]]}}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" (T.replace "citation=['ref-{number}']" "citation=['citation={edition}', 'ref-{number}']" (T.replace "pieces=['DOI {DOI}.']" "pieces=['edition={edition:ordinal-en}', ' plain={edition}', '{!edition} ABSENT', ' other={volume}', ' year={year:kanji}']" customBibliographyDeclaration)))
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("edition=123456789012345678901st plain=123456789012345678901" `T.isInfixOf` output)
        assertBool "the ordinal and its absence guard use the same field availability" (not ("ABSENT" `T.isInfixOf` output))
        assertBool "other fields, separate citation arrays and guarded years keep the existing projection" (not (any (`T.isInfixOf` output) ["other=", "citation=", "year="]))
        html <- TIO.readFile (tmp </> "build/html/a.html")
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        forM_ [html, xhtml] $ \page -> assertBool (T.unpack page) ("edition=123456789012345678901st" `T.isInfixOf` page),
    testCase "root ADR 0480 I6: scaled and non-integral JSON numbers reach explicit ordinals as decimal text" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a][cite b][cite c][cite d][cite e]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"edition\":2.5},{\"id\":\"b\",\"edition\":1e2},{\"id\":\"c\",\"edition\":2.0},{\"id\":\"d\",\"edition\":123456789012345678901e1},{\"id\":\"e\",\"edition\":1e1000000000}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['E={edition:ordinal-en}']" customBibliographyDeclaration))
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        forM_ ["E=2.5\n", "E=100th\n", "E=2nd\n", "E=1234567890123456789010th\n", "E=1.0e1000000000\n"] $ \expected -> assertBool (T.unpack output) (expected `T.isInfixOf` output),
    testCase "root ADR 0480 I6, root ADR 0547 I2, I3: negative unscaled JSON integer coefficients report G03171" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", "[{\"id\":\"a\",\"edition\":-123456789012345678901}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" "pieces=['{edition:ordinal-en}']" customBibliographyDeclaration))
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        map diagCode (filter isError (brDiagnostics result)) @?= [DiagnosticCode "G03171"],
    testCase "root ADR 0480 I5, root ADR 0547 I2, I3: malformed absence guards retain G03304 and a missing name table is G03166" $
      forM_ [("{!DOI?}", "G03304"), ("{!DOI:kanji}", "G03304"), ("{!unknown}", "G03304"), ("{!author}fallback", "G03166")] $ \(piece, code) ->
        withBibProject "bibliography = [\"refs.json\"]" "[cite a]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
          TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" (T.replace "pieces=['DOI {DOI}.']" ("pieces=['" <> piece <> "']") customBibliographyDeclaration))
          result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
          assertBool (show (brDiagnostics result)) (DiagnosticCode code `elem` map diagCode (filter isError (brDiagnostics result))),
    testCase "root ADR 0470 I5: the normal CLI turns note-mode citations into notes and cites the first note again" $
      forM_ ["footnote", "endnote"] $ \channel ->
        withBibProject "bibliography = [\"refs.json\"]" "本文[cite a]。次[cite b]。再[cite a page=5]。書き手[note: 注[cite b][cite c]。]\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
          let base = fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration)
              declaration = T.replace "citation-mode='numeric'" ("citation-mode='note'\nnote-channel='" <> channel <> "'\nsubsequent=['S{first-note}']") (T.replace "citation=['ref-{number}']" "citation=['N{title}']" base)
          TIO.appendFile (tmp </> "style.toml") (declaration <> "[bibliography.styles.custom.types.default]\npieces=['{title}']\n")
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText, TargetHtml]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          -- three generated notes and the writer's note; the writer's note makes none
          forM_ ["(NA)", "(NB)", "(NC)", "(S1)", "(S2)"] $ \token -> assertEqual (T.unpack token <> " in " <> T.unpack output) 1 (T.count token output)
          assertBool "the citation leaves the running text" (not ("本文(NA)" `T.isInfixOf` output))
          html <- TIO.readFile (tmp </> "build/html/a.html")
          forM_ ["(NA)", "(S1)", "(S2)"] $ \token -> assertBool (T.unpack html) (token `T.isInfixOf` html),
    testCase "root ADR 0470 I1, root ADR 0475 I7, root ADR 0480 I7: a book without a style keeps the legacy marks, entries and diagnostics" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite knuth1981]。\n\n@bibliography\n" [("refs.json", refsJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText, TargetHtml]}
        brDiagnostics result @?= []
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        record <- either (assertFailure . show) pure (decodeCslRecords (BL.fromStrict refsJson)) >>= \case [one] -> pure one; _ -> assertFailure "one record"
        assertBool (T.unpack output) ("本文[1]。" `T.isInfixOf` output)
        assertBool (T.unpack output) (("[1] " <> entryText (formatEntry (const Nothing) (recordEntry record))) `T.isInfixOf` output),
    testCase "root ADR 0475 A1, root ADR 0480 A1: each bundled style and its writer copy give the same PDF, HTML, EPUB and text" $
      forM_ ["ieee", "vancouver", "sist02", "unified-linguistics", "apa", "chicago-notes-bibliography", "chicago-author-date"] $ \name -> do
        source <- maybe (assertFailure ("no bundled " <> T.unpack name)) pure (bundledBibliographySource name)
        let copy = T.replace ("[bibliography.styles." <> name) "[bibliography.styles.writer-copy" (T.replace ("style = '" <> name <> "'") "style = 'writer-copy'" source)
            outputs declaration = withBibProject "bibliography = [\"refs.json\"]" "本文[cite jackson2019 page=5]。[cites: [cite grady2019 page=7]|[cite aron2019]]。再[cite jackson2019]。\n\n@bibliography\n" [("refs.json", bundledRefsJson)] $ \tmp -> do
              createDirectoryIfMissing True (tmp </> "fonts")
              forM_ fakeFontFiles $ \(path, bytes) -> BS.writeFile (tmp </> path) bytes
              TIO.appendFile (tmp </> "style.toml") ("\n" <> declaration)
              BS.appendFile (tmp </> "style.toml") fakeBody
              TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
              result <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetEpub, TargetText], optFonts = fakeProvider}
              assertEqual (T.unpack name) [] (filter isError (brDiagnostics result))
              text <- BS.readFile (tmp </> "build/text/horizontal/a.txt")
              html <- BS.readFile (tmp </> "build/html/a.html")
              archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
              let xhtml = maybe "" (BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
              pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory (tmp </> "build/pdf")
              pdf <- mapM (BS.readFile . ((tmp </> "build/pdf") </>)) (sort pdfs)
              pure (text, html, xhtml, pdf)
        named <- outputs ("[bibliography]\nstyle = '" <> name <> "'\n")
        copied <- outputs copy
        let (nText, nHtml, nXhtml, nPdf) = named
            (cText, cHtml, cXhtml, cPdf) = copied
        assertEqual (T.unpack name <> " text") nText cText
        assertEqual (T.unpack name <> " html") nHtml cHtml
        assertEqual (T.unpack name <> " epub") nXhtml cXhtml
        -- the second /ID of the trailer hashes the inputs, style.toml among them
        let withoutId pdf = let (before, rest) = BS.breakSubstring "/ID [" pdf in before <> BS.drop 1 (BC.dropWhile (/= ']') rest)
        assertBool (T.unpack name <> " pdf") (map withoutId nPdf == map withoutId cPdf && not (null nPdf)),
    testCase "root ADR 0480 A2: bundled APA DOI and URL, book and article, multiple citations and editions follow the research examples" $
      withBibProject "bibliography = [\"refs.json\"]" "[cites: [cite jackson2019]|[cite grady2019]] [cite web2020]\n\n@bibliography\n" [("refs.json", bundledRefsJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") "\n[bibliography]\nstyle = 'apa'\n"
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        -- the research note's APA book and article; the book also has a URL, which the DOI replaces
        forM_
          [ "(Grady et al., 2019; Jackson, 2019)",
            "Jackson, L. M. (2019). The psychology of prejudice: From attitudes to social action (2nd ed.). American Psychological Association. https://doi.org/10.1037/0000168-000\n",
            "Grady, J. S., Her, M., Moreno, G., Perez, C., & Yelinek, J. (2019). Emotions in storybooks: A comparison of storybooks that represent ethnic and racial groups in the United States. Psychology of Popular Media Culture, 8(3), 207\8211\&217. https://doi.org/10.1037/ppm0000185",
            "Web, A. (2020). A page. https://example.org/page"
          ]
          $ \expected -> assertBool (T.unpack output) (expected `T.isInfixOf` output),
    testCase "root ADR 0475 I1: no list needs no entry type declaration" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite a]。\n" [("refs.json", abcJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (fst (T.breakOn "[bibliography.styles.custom.types.book]" customBibliographyDeclaration))
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("(ref-1)" `T.isInfixOf` output),
    testCase "root ADR 0470: citation uses explicitly declared short names" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite knuth1981]。\n\n@bibliography\n" [("refs.json", refsJson)] $ \tmp -> do
        let declaration = T.replace "citation-mode='numeric'" "citation-mode='author-year'\ncitation-year=[]" (T.replace "citation=['ref-{number}']" "citation=['{author}, {year}']" (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration))
        TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.names.short]\ndelimiter=''\nlast-delimiter=''\n")
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
        output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack output) ("(Knuth, 1981)" `T.isInfixOf` output),
    testCase "root ADR 0470: year-only citation selects citation-year only in author-year mode" $
      forM_ ["numeric", "author-year"] $ \mode ->
        withBibProject "bibliography = [\"refs.json\"]" "本文[cite knuth1981 form=year prefix=\"before \" suffix=\" after\"]。\n\n@bibliography\n" [("refs.json", refsJson)] $ \tmp -> do
          let base = T.replace "citation-mode='numeric'" ("citation-mode='" <> mode <> "'\ncitation-year=['{year}']") (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration)
              declaration = if mode == "author-year" then T.replace "citation=['ref-{number}']" "citation=['{author}, {year}']" base else base
          TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.names.short]\ndelimiter=''\nlast-delimiter=''\n")
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
          assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
          output <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          let expected = if mode == "author-year" then "(before 1981 after)" else "(before ref-1 after)"
          assertBool (T.unpack output) (expected `T.isInfixOf` output),
    testCase "root ADR 0470 I4: two citation marks may share a plugin source span" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite a] と [cite b]。\n\n@bibliography\n" [("refs.json", abcJson)] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration)
        evaluated <- evaluateProject Dev tmp
        case evaluated of
          Left failure -> assertFailure (show (pfDiagnostics failure))
          Right e -> do
            let shared = mkSpan (fst (Map.findMin (evResults e))) 0 1
                rewrite (Document fid blocks) = Document fid [case blockBody b of Paragraph st xs -> b {blockBody = Paragraph st [case inline of Cite _ items -> Cite shared items; _ -> inline | inline <- xs]}; _ -> b | b <- blocks]
                results = Map.map (\r -> r {erDocument = rewrite (erDocument r)}) (evResults e)
            case evReassemble e results of
              (Nothing, ds) -> assertFailure (show ds)
              (Just book, ds) -> do
                assertEqual "no errors" [] (map diagCode (filter isError ds))
                citationText (citationPiecesFor book shared [(citeItem "a", Just 1)]) @?= "(ref-1)"
                citationText (citationPiecesFor book shared {spanNth = 1} [(citeItem "b", Just 2)]) @?= "(ref-2)",
    testCase "root ADR 0470: ordinary and year forms of the same key retain a shared plugin span" $
      withBibProject "bibliography = [\"refs.json\"]" "[cite knuth1981 form=year] と [cite knuth1981]。\n\n@bibliography\n" [("refs.json", refsJson)] $ \tmp -> do
        let declaration = T.replace "citation-mode='numeric'" "citation-mode='author-year'\ncitation-year=['{year}']" (T.replace "citation=['ref-{number}']" "citation=['{author}, {year}']" (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration))
        TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.names.short]\ndelimiter=''\nlast-delimiter=''\n")
        evaluated <- evaluateProject Dev tmp
        case evaluated of
          Left failure -> assertFailure (show (pfDiagnostics failure))
          Right e -> do
            let shared = mkSpan (fst (Map.findMin (evResults e))) 0 1
                rewrite (Document fid blocks) = Document fid [case blockBody b of Paragraph st xs -> b {blockBody = Paragraph st [case inline of Cite _ items -> Cite shared items; _ -> inline | inline <- xs]}; _ -> b | b <- blocks]
                results = Map.map (\r -> r {erDocument = rewrite (erDocument r)}) (evResults e)
            case evReassemble e results of
              (Nothing, ds) -> assertFailure (show ds)
              (Just book, ds) -> do
                assertEqual "no errors" [] (map diagCode (filter isError ds))
                citationText (citationPiecesFor book shared [(CiteYearItem "knuth1981" Nothing [] [], Just 1)]) @?= "(1981)"
                citationText (citationPiecesFor book shared {spanNth = 1} [(citeItem "knuth1981", Just 1)]) @?= "(Knuth, 1981)",
    testCase "root ADR 0470: selected declaration formats retained CSL metadata in HTML" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite custom]。\n\n@bibliography\n" [("refs.json", "[{\"id\":\"custom\",\"type\":\"book\",\"title\":\"Legacy title\",\"DOI\":\"10.1/example\"}]")] $ \tmp -> do
        TIO.appendFile (tmp </> "style.toml") customBibliographyDeclaration
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        page <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack page) ("DOI 10.1/example." `T.isInfixOf` page)
        text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool (T.unpack text) ("DOI 10.1/example." `T.isInfixOf` text)
        assertBool (T.unpack text) ("(ref-1)" `T.isInfixOf` text)
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        assertBool (T.unpack xhtml) ("DOI 10.1/example." `T.isInfixOf` xhtml),
    testCase "root ADR 0482 I1, I2: non-PDF sidenote bodies in ruby captions and cells occur once" $
      withBibProject "" "# 章\n\n本文[sidenote: 注一]。\n\n[ruby じ: 字[sidenote: 注二]]。\n\n@caption 表[sidenote: 注三]\n| A[sidenote: 注四] |\n| --- |\n| B[sidenote: 注五] |\n\n@caption コード[sidenote: 注六]\n```text\ncode\n```\n" [] $ \tmp -> do
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
        assertEqual "no errors" [] (filter isError (brDiagnostics result))
        text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        html <- TIO.readFile (tmp </> "build/html/a.html")
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        forM_ [text, html, xhtml] $ \output ->
          forM_ ["注一", "注二", "注三", "注四", "注五", "注六"] $ \body -> assertEqual (T.unpack body <> " in " <> T.unpack output) 1 (T.count body output)
        forM_ [1 :: Int .. 6] $ \n -> do
          let number = T.pack (show n)
          assertEqual "text mark and body" 2 (T.count ("※" <> number) text)
          forM_ [html, xhtml] $ \output ->
            assertEqual "one HTML/XHTML callmark per sidenote" 1 (T.count ("<sup class=\"sidenote-ref\">" <> number <> "</sup>") output),
    testCase "root ADR 0470 I5 and root ADR 0482 I2: declared citation formats reach ruby note bodies in all non-PDF media" $
      forM_ ["note", "endnote", "sidenote"] $ \channel ->
        withBibProject "bibliography = [\"refs.json\"]" ("[ruby じ: 字[" <> channel <> ": 注[cite a]]]。\n\n@bibliography\n") [("refs.json", "[{\"id\":\"a\",\"type\":\"book\",\"title\":\"A\",\"DOI\":\"10.1/a\"}]")] $ \tmp -> do
          TIO.appendFile (tmp </> "style.toml") customBibliographyDeclaration
          TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
          result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetText, TargetEpub]}
          assertEqual "no errors" [] (filter isError (brDiagnostics result))
          text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
          html <- TIO.readFile (tmp </> "build/html/a.html")
          archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
          let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
          assertEqual (T.unpack text) 1 (T.count "(ref-1)" text)
          forM_ [html, xhtml] $ \output -> assertEqual (T.unpack output) 1 (T.count "(ref-<a href=\"#cite-a\">1</a>)" output),
    testCase "root ADR 0482 I1, I2, I3: writer notes in captions and ruby retain bodies and PDF destinations" $
      withBibProject "" "# 章\n\n本文[note: 注一]。\n\n[ruby じ: 字[note: 注二]]。\n\n@caption 表[note: 注三]\n| A[note: 注四] |\n| --- |\n| B[note: 注五] |\n\n@caption コード[note: 注六]\n```text\ncode\n```\n" [] $ \tmp -> do
        createDirectoryIfMissing True (tmp </> "fonts")
        BS.writeFile (tmp </> "fonts/b.otf") "fake font selected by fakeProvider"
        BS.appendFile (tmp </> "style.toml") fakeBody
        TIO.appendFile (tmp </> "manifest.toml") "[targets.text]\n[targets.epub]\n"
        result <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetText, TargetEpub], optFonts = fakeProvider}
        assertEqual "every PDF note destination exists" [] (filter isError (brDiagnostics result))
        text <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        html <- TIO.readFile (tmp </> "build/html/a.html")
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let xhtml = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath "OEBPS/a.xhtml" archive)
        forM_ [text, html, xhtml] $ \output ->
          assertBool (T.unpack output) (all (`T.isInfixOf` output) ["注一", "注二", "注三", "注四", "注五", "注六"]),
    testCase "EPUB navigation and the HTML index page follow the depth of @toc (golem-epub ADR 0002)" $ do
      (nav, index) <- tocProject True
      assertBool (T.unpack nav) (not (any (`T.isInfixOf` nav) ["節一", "項一"]))
      assertBool (T.unpack nav) ("第一章" `T.isInfixOf` nav)
      assertBool (T.unpack index) (not (any (`T.isInfixOf` index) ["toc-2", "toc-3"]))
      assertBool (T.unpack index) ("toc-1" `T.isInfixOf` index),
    testCase "without @toc, the EPUB navigation and the HTML index page have every level (golem-epub ADR 0002)" $ do
      (nav, index) <- tocProject False
      assertBool (T.unpack nav) (all (`T.isInfixOf` nav) ["第一章", "節一", "項一"])
      assertBool (T.unpack index) (all (`T.isInfixOf` index) ["toc-1", "toc-2", "toc-3"]),
    testCase "HTML and EPUB: a cite mark links to the bibliography in another file (golem-html ADR 0003)" $
      withSystemTempDirectory "golem-cite" $ \tmp -> do
        let manifest = T.replace "chapters = [\"a.gm\"]" "chapters = [\"chapters/00.gm\", \"chapters/01.gm\", \"chapters/99.gm\"]\nbibliography = [\"refs.json\"]" (TE.decodeUtf8 miniManifest)
        TIO.writeFile (tmp </> "manifest.toml") (manifest <> "[targets.html]\n[targets.epub]\n")
        BS.writeFile (tmp </> "style.toml") horizontalStyle
        BS.writeFile (tmp </> "refs.json") refsJson
        createDirectoryIfMissing True (tmp </> "chapters")
        TIO.writeFile (tmp </> "chapters/00.gm") "@toc depth=1\n"
        TIO.writeFile (tmp </> "chapters/01.gm") "本文[cite knuth1981]。\n"
        TIO.writeFile (tmp </> "chapters/99.gm") "@bibliography\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        let link ext = "<span class=\"cite\">[<a href=\"../chapters/99." <> ext <> "#cite-knuth1981\">1</a>]</span>"
            entry = "<li id=\"cite-knuth1981\">"
        html01 <- TIO.readFile (tmp </> "build/html/chapters/01.html")
        html99 <- TIO.readFile (tmp </> "build/html/chapters/99.html")
        assertBool (T.unpack html01) (link "html" `T.isInfixOf` html01)
        assertBool (T.unpack html99) (entry `T.isInfixOf` html99)
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let page p = maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath p archive)
        assertBool "EPUB 01" (link "xhtml" `T.isInfixOf` page "OEBPS/chapters/01.xhtml")
        assertBool "EPUB 99" (entry `T.isInfixOf` page "OEBPS/chapters/99.xhtml"),
    testCase "a literal author and a literal date are in the entry" $ do
      (ds, m) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", jaRefsJson)]
      ds @?= []
      Map.lookup "lit" m @?= Just "日本規格協会、照合順番、n.d.。"
      Map.lookup "jisx4061" m @?= Just "JIS X 4061:1996 日本語文字列照合順番、日本規格協会、1996。",
    testCase "root ADR 0609 I13: a missing file is G03026 at the start of its element of bibliography" $ do
      (ds, m) <- bibOf "bibliography = [\"nope.json\"]" []
      map (\d -> (diagCode d, diagSeverity d, diagSpan d, diagMessage d)) ds @?= [(DiagnosticCode "G03026", Error, mkSpan (FileId 0) 16 16, "参考文献のファイルがありません: nope.json")]
      m @?= Map.empty,
    testCase "root ADR 0547 I2, I3: a file that is not JSON is G03160, one that is not an array G03161" $ do
      (ds1, _) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", "{")]
      map (\d -> (diagCode d, diagSeverity d)) ds1 @?= [(DiagnosticCode "G03160", Error)]
      assertBool (show ds1) (all (("参考文献のファイルを JSON として読めません: refs.json（" `T.isPrefixOf`) . diagMessage) ds1)
      (ds2, _) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", "{}")]
      map (\d -> (diagCode d, diagSeverity d)) ds2 @?= [(DiagnosticCode "G03161", Error)]
      map diagMessage ds2 @?= ["参考文献のファイルは CSL-JSON の配列で書きます: refs.json"],
    unwritableTests,
    testCase "an absolute path is G03003" $ do
      (ds, _) <- bibOf "bibliography = [\"/abs.json\"]" []
      map diagCode ds @?= [DiagnosticCode "G03003"],
    testCase "golem check reports G03026 after the G02021 it causes" $
      withBibProject "bibliography = [\"nope.json\"]" "本文[cite jlreq]。\n" [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optCheckOnly = True}
        -- G08007 of the fontless PDF target comes after them
        take 2 (map diagCode (filter isError (brDiagnostics r))) @?= [DiagnosticCode "G02021", DiagnosticCode "G03026"],
    testCase "HTML lists a Japanese entry with 、 and 。" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite jisx4061]。\n\n@bibliography\n" [("refs.json", jaRefsJson)] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        page <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack page) ("JIS X 4061:1996 日本語文字列照合順番、日本規格協会、1996。</li>" `T.isInfixOf` page),
    testCase "the PDF bibliography line has no space before a Latin period (root ADR 0495 I3)" $ do
      (_, m) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", jaRefsJson)]
      let ls = map rendered (bibliographyLinesWithLabels numberLabel (Map.map (pure . EntryText) m) [("jisx4061", 1)])
      assertBool (show ls) (not (any ("日本規格協会 ." `T.isInfixOf`) ls))
      assertBool (show ls) (any ("日本規格協会、" `T.isInfixOf`) ls),
    -- golem-doc ADR 0005
    testCase "a type that is not a string is no type" $ do
      (ds, m) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", TE.encodeUtf8 "[{\"id\": \"a\", \"type\": 1, \"title\": \"組版\"}, {\"id\": \"b\", \"title\": \"組版\"}, {\"id\": \"c\", \"type\": \"book\", \"title\": \"組版\"}]")]
      ds @?= []
      Map.lookup "a" m @?= Map.lookup "b" m
      Map.lookup "c" m @?= Just "『組版』。",
    testCase "a volume as a number or a string is the same; a number that is not an integer is not read" $ do
      (_, m) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", "[{\"id\": \"n\", \"title\": \"T\", \"container-title\": \"J\", \"volume\": 11}, {\"id\": \"s\", \"title\": \"T\", \"container-title\": \"J\", \"volume\": \"11\"}, {\"id\": \"f\", \"title\": \"T\", \"container-title\": \"J\", \"volume\": 11.5}, {\"id\": \"e\", \"title\": \"T\", \"container-title\": \" \", \"page\": \"\"}]")]
      Map.lookup "n" m @?= Just "T. J, vol. 11."
      Map.lookup "s" m @?= Just "T. J, vol. 11."
      Map.lookup "f" m @?= Just "T. J."
      Map.lookup "e" m @?= Just "T.",
    testCase "the date-parts of accessed as strings are the same as numbers" $ do
      let item d = "{\"id\": \"" <> d <> "\", \"title\": \"T\", \"URL\": \"https://example.com/\", \"accessed\": {\"date-parts\": [" <> (if d == "s" then "[\"2026\", \"10\", \"16\"]" else "[2026, 10, 16]") <> "]}}"
      (_, m) <- bibOf "bibliography = [\"refs.json\"]" [("refs.json", "[" <> item "s" <> ", " <> item "n" <> "]")]
      Map.lookup "s" m @?= Just "T. https://example.com/ (accessed October 16, 2026)."
      Map.lookup "n" m @?= Map.lookup "s" m,
    testCase "HTML: a URL of https is a link of class cs-url; javascript: is a span" $
      withBibProject "bibliography = [\"refs.json\"]" "本文[cite jlreq][cite js]。\n\n@bibliography\n" [("refs.json", urlRefsJson)] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        page <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool (T.unpack page) ("<a class=\"cs-url\" href=\"https://www.w3.org/TR/jlreq/\">https://www.w3.org/TR/jlreq/</a>" `T.isInfixOf` page)
        assertBool (T.unpack page) ("<span class=\"cs-url\">javascript:alert(1)</span>" `T.isInfixOf` page)
        assertBool (T.unpack page) (not ("href=\"javascript" `T.isInfixOf` page))
        css' <- TIO.readFile (tmp </> "build/html/style.css")
        assertBool (T.unpack css') (not ("cs-url" `T.isInfixOf` css')),
    testCase "PDF: the URL of an entry is in the character style url, in a link (docs/adr ADR 0182, root ADR 0495 I3)" $ do
      (_, m) <- bibPartsOf "bibliography = [\"refs.json\"]" [("refs.json", urlRefsJson)]
      case bibliographyLinesWithLabels numberLabel m [("jlreq", 1)] of
        -- the number its own inline: the label of the entry in the structure tree (docs/adr ADR 0183)
        [[Text _ number, Text _ before, Link _ u0 [CharStyle _ "url" [Text _ u]], Text _ rest]] -> do
          number @?= "[1] "
          u0 @?= u
          before @?= "「日本語組版処理の要件」、W3C、2020、"
          u @?= "https://www.w3.org/TR/jlreq/"
          rest @?= "（2026年10月16日閲覧）。"
        other -> assertFailure (show other)
  ]
    <> onlyWithPlugins
      [ testCase "root ADR 0470: an actual SDK Wasm filter preserves the explicit year form" $ do
          wasm <- BS.readFile (".." </> ".." </> "extensions" </> "auto-tcy.wasm")
          withBibProject "bibliography = [\"refs.json\"]" "12\n\n[cite knuth1981 form=year]。\n" [("refs.json", refsJson), ("auto-tcy.wasm", wasm)] $ \tmp -> do
            TIO.writeFile (tmp </> "style.toml") (T.replace "writing-mode = \"horizontal\"" "writing-mode = \"vertical\"" (TE.decodeUtf8 horizontalStyle))
            let declaration = T.replace "citation-mode='numeric'" "citation-mode='author-year'\ncitation-year=['{year}']" (T.replace "citation=['ref-{number}']" "citation=['{author}, {year}']" (T.replace ".types.book]" ".types.default]" customBibliographyDeclaration))
            TIO.appendFile (tmp </> "style.toml") (declaration <> "\n[bibliography.styles.custom.names.short]\ndelimiter=''\nlast-delimiter=''\n")
            TIO.appendFile (tmp </> "manifest.toml") "[plugins.auto-tcy]\npath='auto-tcy.wasm'\n[[filters]]\nplugin='auto-tcy'\nfilter='auto-tcy'\nfiles=['a.gm']\n"
            result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
            assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics result)))
            html <- TIO.readFile (tmp </> "build/html/a.html")
            assertBool (T.unpack html) ("<span class=\"tcy\">12</span>" `T.isInfixOf` html)
            assertBool (T.unpack html) ("(1981)" `T.isInfixOf` html)
      ]

-- | A Japanese web page with a URL and a date of access, and an entry with a URL of javascript:.
urlRefsJson :: BS.ByteString
urlRefsJson = TE.encodeUtf8 "[{\"id\": \"jlreq\", \"type\": \"webpage\", \"title\": \"日本語組版処理の要件\", \"publisher\": \"W3C\", \"issued\": {\"date-parts\": [[2020]]}, \"URL\": \"https://www.w3.org/TR/jlreq/\", \"accessed\": {\"date-parts\": [[2026, 10, 16]]}}, {\"id\": \"js\", \"title\": \"Script\", \"URL\": \"javascript:alert(1)\"}]"

-- | The label of an entry of the bibliography by its number: @[n] @.
numberLabel :: T.Text -> Int -> T.Text
numberLabel _ n = "[" <> T.pack (show n) <> "] "

-- | A line of one box of a width (a page number in the tests of tocPage).
oneBoxLine :: Sp -> Line
oneBoxLine w = Line [Box w (BoxContent "1" False 0 0 0 (plainLook "body" (10 * pt)) 0 0 [] 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing)] 0 w 0 (0, 0) 0 (0, 0) Nothing AdjustUniform

-- | fs = 10pt, measure = 120pt, W = 15pt, g = 5pt, u = 10pt.
tocGeom :: Bool -> TocGeometry
tocGeom leaders = TocGeometry (120 * pt) (15 * pt) (5 * pt) (10 * pt) leaders (plainLook "body" (10 * pt))

leaderCount :: TocPage -> Int
leaderCount tp = length [() | Box {} <- lineItems (tpLeader tp)]

-- | Twelve chapters of a few lines each, after a table of contents.
twelveChapters :: T.Text
twelveChapters = "@toc\n\n" <> T.concat ["# 章" <> T.singleton k <> "\n\n" <> fillers 3 | k <- "あいうえおかきくけこさし"]

-- | The page number at the end of a line of the table of contents.
trailingNumber :: T.Text -> Maybe Int
trailingNumber l = case T.takeWhileEnd (`elem` ['0' .. '9']) l of
  ds | not (T.null ds) -> Just (read (T.unpack ds))
  _ -> Nothing

-- | The lines of the table of contents of a book's pages: the lines with a leader.
tocLinesOf :: [[T.Text]] -> [T.Text]
tocLinesOf pages = [l | ls <- pages, l <- ls, "…" `T.isInfixOf` l]

-- | The first page (from 1) with a line that ends with a text and is not in the table of contents.
pageWith :: [[T.Text]] -> T.Text -> Maybe Int
pageWith pages t = case [n | (n, ls) <- zip [1 ..] pages, any (\l -> t `T.isSuffixOf` l && not ("…" `T.isInfixOf` l)) ls] of
  (n : _) -> Just n
  [] -> Nothing

tocTests :: [TestTree]
tocTests =
  [ testCase "a toc line's leaders end at the same place and its page number ends at the measure" $ do
      let at e = tocPage (tocGeom True) (e * pt) (oneBoxLine (10 * pt))
          a = at 60
      leaderCount a @?= 3
      tpLeaderStart a @?= 70 * pt
      tpNumberStart a @?= 110 * pt
      let b = at 62
      tpLeaderStart b @?= 70 * pt
      tpLeaderStart b + fromIntegral (leaderCount b) * 10 * pt @?= 100 * pt
      let c = at 85
      leaderCount c @?= 1
      tpLeaderStart c @?= 90 * pt,
    testCase "a toc line with a wide number, an overfull title, or no leaders" $ do
      let wide = tocPage (tocGeom True) (60 * pt) (oneBoxLine (20 * pt))
      tpNumberStart wide @?= 100 * pt
      tpLeaderStart wide + fromIntegral (leaderCount wide) * 10 * pt @?= 95 * pt
      let over = tocPage (tocGeom True) (118 * pt) (oneBoxLine (10 * pt))
      tpNumberStart over @?= 123 * pt
      leaderCount over @?= 0
      forM_ [60, 62, 85, 118] $ \e -> do
        let none = tocPage (tocGeom False) (e * pt) (oneBoxLine (10 * pt))
            dots = tocPage (tocGeom True) (e * pt) (oneBoxLine (10 * pt))
        leaderCount none @?= 0
        tpNumberStart none @?= tpNumberStart dots,
    testCase "toc lines are shortened by the reserve and indented by level" $ do
      (_, ls) <- verseLines horizontalStyle "@toc depth=2\n\n# 一\n\n本文。\n\n## 節\n\n本文。\n\n# 二\n\n本文。\n"
      take 3 ls @?= [(85 * pt, 0), (75 * pt, 10 * pt), (85 * pt, 0)],
    testCase "a toc over three pages shows the page of each heading" $ do
      r <- pagesMini "" fiveLines twelveChapters [] Map.empty
      pages <- either (assertFailure . show) pure r
      let tocs = tocLinesOf pages
      length tocs @?= 12
      [n | (n, ls) <- zip [1 :: Int ..] pages, any ("…" `T.isInfixOf`) ls] @?= [1, 2, 3]
      forM_ (zip tocs "あいうえおかきくけこさし") $ \(l, k) ->
        trailingNumber l @?= pageWith pages ("章" <> T.singleton k),
    testCase "the toc lines do not depend on the page numbers" $ do
      (_, first) <- verseLines fiveLines twelveChapters
      (_, pl) <- layoutOk fiveLines twelveChapters []
      [(lineTarget (slLine sl), slIndent sl) | sl <- Map.elems (plLines pl)] @?= first
      let boxesOf sl = [bcText c | Box _ c <- lineItems (slLine sl)]
      assertBool "toc lines" (not (any (any ("…" `T.isInfixOf`) . boxesOf) (take 12 (Map.elems (plLines pl))))),
    testCase "a heading that moves from page 9 to 10 shows 10 and converges" $ do
      r <- pagesMini "" fiveLines ("@toc\n\n" <> fillers 44 <> "# 終\n\n本文。\n") [] Map.empty
      pages <- either (assertFailure . show) pure r
      pageWith pages "終" @?= Just 10
      map trailingNumber (tocLinesOf pages) @?= [Just 10],
    testCase "a recto heading after a blank page shows its odd page" $ do
      r <- pagesMini "" (fiveLines <> "\n[headings.1]\npage-break = \"recto\"\n") "@toc\n\n# 一\n\n本文。\n\n# 二\n\n本文。\n" [] Map.empty
      pages <- either (assertFailure . show) pure r
      map trailingNumber (tocLinesOf pages) @?= [Just 3, Just 5]
      pageWith pages "一" @?= Just 3
      pages !! 1 @?= [],
    testCase "every toc entry within the depth has a page" $ do
      (_, pl) <- layoutOk fiveLines "@toc depth=2\n\n# 一\n\n## 節\n\n### 項\n\n本文。\n\n# 二\n\n## 節二\n\n本文。\n" []
      Map.size (plTocPages pl) @?= 4,
    testCase "leader = none draws no leader but the page" $ do
      r <- pagesMini "" (fiveLines <> flatHeadings <> "\n[toc]\nleader = \"none\"\n") "@toc\n\n# 一\n\n本文。\n" [] Map.empty
      pages <- either (assertFailure . show) pure r
      case concat pages of
        (l : _) -> do
          assertBool (show l) (not ("…" `T.isInfixOf` l))
          trailingNumber l @?= Just 1
        [] -> assertFailure "no lines",
    testCase "vertical toc page numbers are kanji" $ do
      r <- pagesMini "" pdfStyle ("@toc\n\n" <> fillers 34 <> "# 終\n\n本文。\n") [] Map.empty
      pages <- either (assertFailure . show) pure r
      case tocLinesOf pages of
        [l] -> assertBool (show l) ("…三" `T.isSuffixOf` l)
        other -> assertFailure (show other),
    testCase "toc page numbers end at the right edge of the type area" $ do
      let source = "@toc depth=2\n\n# 一\n\n## 節\n\n本文。\n\n# 二\n\n本文。\n"
          style = horizontalStyle <> "\n[headings.1]\nnumber = \"{n:kanji}\"\n\n[headings.2]\nnumber = \"{n:kanji}\"\n"
      content <- miniPdf fakeProvider True style source [] >>= fmap BS.concat . inflateAll
      geom <- either (assertFailure . show) pure (parseStyle (FileId 0) (TE.decodeUtf8 style) >>= pageGeometry (FileId 0) False)
      let ta = typeAreaFor geom 1
          ones = [d | d <- drawnGlyphs content, dGlyph d == fromEnum '1']
      length ones @?= 3
      map dX ones @?= replicate 3 (TE.encodeUtf8 (spToPt (rectX ta + 115 * pt))),
    testCase "a book with a toc: parallel and sequential, and two builds, give the same bytes" $ do
      a <- miniPdf fakeProvider True fiveLines twelveChapters []
      b <- miniPdf fakeProvider False fiveLines twelveChapters []
      c <- miniPdf fakeProvider True fiveLines twelveChapters []
      a @?= b
      a @?= c
      qpdfCheck a
  ]

smallTable :: T.Text
smallTable = "| 項目 | 値 |\n|:---|---:|\n| 幅 | 10 |\n| 高さ | 20 |\n"

-- | The table of the developer manual on what determinism asks of purity, without its code (golem-driver ADR 0037).
purityTable :: T.Text
purityTable =
  T.unlines
    [ "| 規則 | 守る場所 | 仕組み |",
      "| --- | --- | --- |",
      "| 時計を読まない | golem-pdf、golem-epub | 日時は metadata.date から作り、zip の時刻には 0 を渡す |",
      "| 乱数を使わない | golem-cli | golem new の id だけ。ライブラリには引数で渡す |",
      "| 環境変数、ロケール | golem-project、golem-plugin | 原稿はバイト列で読む。XDG_CACHE_HOME は場所だけを決める |",
      "| ディレクトリを列挙しない | golem-driver | 読むファイルは assetRefs が原稿から集める |",
      "| 走査の順を固定する | すべて | Data.Map。freeze のフラグ |",
      "| 並列の結果の順 | golem-driver | mapConcurrently は入力の順で返す |",
      "| 浮動小数点数 | golem-eval、golem-layout、golem-font | 超越関数を持たない。sp と有理数。-ffp-contract=off |",
      "| ネイティブライブラリ | golem-font、golem-plugin、golem-pdf | 同梱してバージョンを固定する。純粋な関数として包む。wasmtime の設定 |"
    ]

-- | The cell lines of the tables of a layout: their start in the table and their text.
tableCellLines :: PdfLayout -> [(Sp, T.Text)]
tableCellLines pl = [(slIndent sl, T.concat [bcText c | Box _ c <- lineItems (slLine sl)]) | sls <- Map.elems (plTableLines pl), (_, sl) <- sls]

-- | The grid of the developer manual (B5, 13Q, 40 characters a line) with Noto Serif JP.
notoTableLayout :: T.Text -> IO PdfLayout
notoTableLayout src = do
  noto <- notoBytes
  let style =
        TE.encodeUtf8 . T.unlines $
          [ "[page]\nsize = \"B5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n",
            "[page.grid]\nfont-size = \"13Q\"\ncharacters = 40\nlines = 34\nline-pitch = \"22H\"\nposition = { top = \"28mm\", gutter = \"24mm\" }\n",
            "[fonts.body]\nja = \"fonts/noto.otf\"\n"
          ]
  r <- layoutMiniFonts realProvider miniManifest style src [("fonts/noto.otf", noto)]
  either (assertFailure . show) (pure . snd) r

columnWidthTests :: [TestTree]
columnWidthTests =
  [ testCase "the short first column of the purity table is not broken (golem-driver ADR 0037)" $ do
      pl <- notoTableLayout purityTable
      sort [t | (0, t) <- tableCellLines pl]
        @?= sort ["規則", "時計を読まない", "乱数を使わない", "環境変数、ロケール", "ディレクトリを列挙しない", "走査の順を固定する", "並列の結果の順", "浮動小数点数", "ネイティブライブラリ"],
    testCase "no line of a cell of the purity table is one Japanese character (golem-driver ADR 0037)" $ do
      pl <- notoTableLayout purityTable
      let lonely = [t | (_, t) <- tableCellLines pl, T.length t == 1, T.all (> '\x2fff') t]
      lonely @?= [],
    testCase "the last two characters of a cell are not broken apart (golem-driver ADR 0037)" $ do
      (_, pl) <- layoutOk horizontalStyle "| 甲 | 乙 |\n|---|---|\n| ああああああああ | いろはにほあ |\n" []
      [t | (_, t) <- tableCellLines pl, "あ" `T.isSuffixOf` t, not ("ああ" `T.isPrefixOf` t)] @?= ["ほあ"],
    testCase "a cell of two characters is two characters wide at its narrowest (golem-driver ADR 0037)" $ do
      -- six columns of two characters and five gaps do not fit 12 characters
      let cells = "| " <> T.intercalate " | " (replicate 6 "あい") <> " |\n"
      (errs, _) <- buildMini fakeProvider True horizontalStyle (cells <> "|" <> T.replicate 6 "---|" <> "\n" <> cells) []
      errs @?= [DiagnosticCode "G07041"]
      layoutMini horizontalStyle (cells <> "|" <> T.replicate 6 "---|" <> "\n" <> cells) [] >>= (@?= [("G07041", "表の列の最小の幅の合計（42.33mm）が使える幅（24.69mm）に収まりません", FileId 1, 0, 138)]) . layoutErrors
  ]

tableTests :: [TestTree]
tableTests =
  [ testCase "a table has three rules: top, below the header, bottom" $ do
      content <- miniPdf fakeProvider True horizontalStyle ("前。\n\n" <> smallTable <> "\n後。\n") [] >>= fmap BS.concat . inflateAll
      length (rulesIn content) @?= 3,
    testCase "a table across two pages repeats its header and its rules" $ do
      let rows = T.concat ["| 行" <> T.pack (show i) <> " | " <> T.pack (show i) <> " |\n" | i <- [1 .. 6 :: Int]]
      pdf <- miniPdf fakeProvider True fiveLines ("| 項目 | 値 |\n|---|---|\n" <> rows) []
      pages <- pageContents pdf
      length (concatMap rulesIn pages) @?= 6
      length [() | c <- pages, fromEnum '項' `elem` map dGlyph (drawnGlyphs c)] @?= 2,
    testCase "vertical: rules run down the page and columns follow each other downwards" $ do
      content <- miniPdf fakeProvider True pdfStyle "前。\n\n| 項目 | 値 |\n|---|---|\n| 幅 | 広い |\n" [] >>= fmap BS.concat . inflateAll
      let rs = rulesIn content
      length rs @?= 3
      assertBool (show rs) (all (\case [_, _, w, h] -> ptToRational w < ptToRational h; _ -> False) rs)
      let ds = drawnGlyphs content
      case ([d | d <- ds, dGlyph d == fromEnum '幅'], [d | d <- ds, dGlyph d == fromEnum '広']) of
        ([a], b : _) -> do
          dX a @?= dX b
          assertBool (show (dY a, dY b)) (ptToRational (dY b) < ptToRational (dY a))
        other -> assertFailure (show other),
    testCase "columns too wide for the measure, or a row taller than a page, are errors (root ADR 0637: the row as written)" $ do
      let wide = "| " <> T.intercalate " | " (replicate 13 "字") <> " |\n|" <> T.replicate 13 "---|" <> "\n| " <> T.intercalate " | " (replicate 13 "字") <> " |\n"
      (e1, p1) <- buildMini fakeProvider True horizontalStyle wide []
      (e1, p1) @?= ([DiagnosticCode "G07041"], Nothing)
      layoutMini horizontalStyle wide [] >>= (@?= [("G07041", "表の列の最小の幅の合計（45.86mm）が使える幅（0.00mm）に収まりません", FileId 1, 0, 214)]) . layoutErrors
      let tall = "| 項目 | 値 |\n|---|---|\n| " <> T.replicate 60 "あ" <> " | 1 |\n"
      (e2, p2) <- buildMini fakeProvider True fiveLines tall []
      (e2, p2) @?= ([DiagnosticCode "G07042"], Nothing)
      layoutMini fiveLines tall [] >>= (@?= [("G07042", "表の 3 行目が見出しの行とともに一ページに収まりません", FileId 1, 0, 216)]) . layoutErrors,
    testCase "a table from CSV is set the same way" $ do
      content <- miniPdf fakeProvider True horizontalStyle "@table data.csv\n" [("data.csv", TE.encodeUtf8 "項目,値\n幅,10\n")] >>= fmap BS.concat . inflateAll
      length (rulesIn content) @?= 3
      assertBool "cells" (fromEnum '幅' `elem` map dGlyph (drawnGlyphs content)),
    testCase "a table has a grid line of space before and after it (golem-driver ADR 0031)" $ do
      content <- miniPdf fakeProvider True horizontalStyle ("前。\n\n" <> smallTable <> "\n後。\n") [] >>= fmap BS.concat . inflateAll
      [mae, kou, taka, ato] <- mapM (baselineOf content) "前項高後"
      approx (mae - kou) 30
      approx (taka - ato) 30,
    testCase "the rules are c outside the ink of the table: a + c above, d + c below (golem-driver ADR 0031)" $ do
      -- the fake font: ink from 0.8 above to 0.1 below the baseline; a = 8pt, d = 1pt, c = (15 - 9) / 2 = 3pt
      content <- miniPdf fakeProvider True horizontalStyle ("前。\n\n" <> smallTable <> "\n後。\n") [] >>= fmap BS.concat . inflateAll
      [kou, haba, taka] <- mapM (baselineOf content) "項幅高"
      let centres = sort [ptToRational y + ptToRational h / 2 | [_, y, _, h] <- rulesIn content]
      length centres @?= 3
      zipWithM_ approx centres (sort [kou + 11, kou - 4, taka - 4])
      approx haba (kou - 15),
    testCase "an empty header row: two rules, the body after the space (golem-driver ADR 0031)" $ do
      content <- miniPdf fakeProvider True horizontalStyle ("前。\n\n" <> emptyHeaderTable 2 <> "\n後。\n") [] >>= fmap BS.concat . inflateAll
      length (rulesIn content) @?= 2
      [mae, first] <- mapM (baselineOf content) "前行"
      approx (mae - first) 30,
    testCase "an empty header row across pages: two rules on each page, no header (golem-driver ADR 0031)" $ do
      pdf <- miniPdf fakeProvider True fiveLines (emptyHeaderTable 7) []
      pages <- pageContents pdf
      map (length . rulesIn) pages @?= [2, 2],
    testCase "a book that starts with a table: its first row on the first grid line (golem-driver ADR 0031)" $ do
      table <- miniPdf fakeProvider True horizontalStyle smallTable [] >>= fmap BS.concat . inflateAll
      para <- miniPdf fakeProvider True horizontalStyle "項目。\n" [] >>= fmap BS.concat . inflateAll
      a <- baselineOf table '項'
      b <- baselineOf para '項'
      approx a b,
    testCase "vertical: the rules midway between the em boxes, and a line of space before and after (golem-driver ADR 0031)" $ do
      content <- miniPdf fakeProvider True pdfStyle "前。\n\n| 項目 | 値 |\n|---|---|\n| 幅 | 広い |\n\n後。\n" [] >>= fmap BS.concat . inflateAll
      let pitch = 22 / 4 * 72 / 25.4
          xOf c = case [ptToRational (dX d) | d <- drawnGlyphs content, dGlyph d == fromEnum c] of
            (x : _) -> pure x
            [] -> assertFailure (show c)
          near a b = assertBool (show (fromRational a :: Double, fromRational b :: Double)) (abs (a - b) < 1 / 100)
      [mae, kou, haba, ato] <- mapM xOf "前項幅後"
      near (mae - kou) (2 * pitch)
      near (haba - ato) (2 * pitch)
      let centres = sort [ptToRational x + ptToRational w / 2 | [x, _, w, _] <- rulesIn content]
      case centres of
        [c1, c2, c3] -> do
          near c1 (haba - pitch / 2)
          near c2 (kou - pitch / 2)
          near c3 (kou + pitch / 2)
        other -> assertFailure (show other),
    testCase "two tables in a row are a grid line apart (golem-driver ADR 0031)" $ do
      let second = "| 名前 | 数 |\n|---|---|\n| 長 | 1 |\n"
      content <- miniPdf fakeProvider True horizontalStyle ("前。\n\n" <> smallTable <> "\n" <> second <> "\n後。\n") [] >>= fmap BS.concat . inflateAll
      [taka, na] <- mapM (baselineOf content) "高名"
      approx (taka - na) 30,
    testCase "a table right after a heading starts on the next grid line, with no line of space (golem-driver ADR 0031)" $ do
      -- headings of one line on the body grid: the paragraph and the table both one pitch below
      let style = horizontalStyle <> flatHeadings
      toTable <- headingGap style smallTable '項'
      toText <- headingGap style "本文。\n" '本'
      approx toTable 15
      approx toText 15,
    testCase "a table after a heading with a rule after starts where a paragraph would (golem-driver ADR 0031)" $ do
      let style = horizontalStyle <> "\n[headings.1]\nsize = \"1zw\"\nlines = 1\nrule-after = { weight = \"0.5pt\", space-before = \"2pt\", space-after = \"10pt\" }\n"
      toTable <- headingGap style smallTable '項'
      toText <- headingGap style "本文。\n" '本'
      approx toTable toText,
    testCase "HTML keeps an empty header row as an empty row of the head (golem-driver ADR 0031)" $ do
      (html, _) <- htmlMini horizontalStyle (emptyHeaderTable 2)
      assertBool (T.unpack html) ("<thead>" `T.isInfixOf` html),
    testCase "tables: parallel and sequential, and two builds, give the same bytes" $ do
      let source = "前。\n\n" <> smallTable <> "\n後。\n\n" <> smallTable
      a <- miniPdf fakeProvider True horizontalStyle source []
      b <- miniPdf fakeProvider False horizontalStyle source []
      c <- miniPdf fakeProvider True horizontalStyle source []
      a @?= b
      a @?= c
      qpdfCheck a
  ]

-- | How far below the heading 章 the first line after it is, by a character of that line, in pt.
headingGap :: BS.ByteString -> T.Text -> Char -> IO Rational
headingGap style following c = do
  content <- miniPdf fakeProvider True style ("# 章\n\n" <> following) [] >>= fmap BS.concat . inflateAll
  (-) <$> baselineOf content '章' <*> baselineOf content c

-- | A table whose header row has only empty cells, with n body rows 行1, 行2, ...
emptyHeaderTable :: Int -> T.Text
emptyHeaderTable n = "| | |\n|---|---|\n" <> T.concat ["| 行" <> T.pack (show i) <> " | " <> T.pack (show i) <> " |\n" | i <- [1 .. n]]

-- | Two lengths in pt within 1/100pt.
approx :: Rational -> Rational -> Assertion
approx a b = assertBool (show (fromRational a :: Double, fromRational b :: Double)) (abs (a - b) < 1 / 100)

-- | The baseline in pt of the first glyph of a character drawn.
baselineOf :: BS.ByteString -> Char -> IO Rational
baselineOf content c = case [ptToRational (dY d) | d <- drawnGlyphs content, dGlyph d == fromEnum c] of
  (y : _) -> pure y
  [] -> assertFailure ("no " <> [c])

-- | A one-column style of 32 characters a line, the column gap 2zw (docs/adr ADR 0025).
horizontal32 :: BS.ByteString
horizontal32 = replaceIn "characters = 12" "characters = 32" (replaceIn "columns = 1" "columns = 1\ncolumn-gap = \"2zw\"" horizontalStyle)

-- | A style with [index] of @n@ columns after it.
withIndexColumns :: T.Text -> BS.ByteString -> BS.ByteString
withIndexColumns n style = style <> "\n[index]\ncolumns = " <> BC.pack (T.unpack n) <> "\n"

-- | Forty index marks, each on its own term, then a heading and the index.
indexSource :: T.Text
indexSource =
  T.concat ["本文[index reading=" <> r <> ": 語" <> r <> "]。" | r <- indexReadings] <> "\n\n# 索引\n\n@index\n"

indexReadings :: [T.Text]
indexReadings = [a <> b | a <- ["あ", "い", "う", "え", "お"], b <- ["か", "き", "く", "け", "こ", "さ", "し", "す"]]

-- | The lines of the index entries on a page.
indexLinesOn :: PdfLayout -> PageOut -> [SetLine]
indexLinesOn pl p = [sl | (_, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)], "語" `T.isPrefixOf` setLineText sl]

indexColumnTests :: [TestTree]
indexColumnTests =
  [ testCase "PDF: one column of 32 characters, two index columns 2zw apart are 15 characters wide" $ do
      let style = withIndexColumns "2" (replaceIn "lines = 30" "lines = 10" horizontal32)
      (geom, pl) <- layoutOk style indexSource []
      let entries = [sl | p <- gridPages pl, sl <- indexLinesOn pl p]
      length entries @?= 40
      nub [lineTarget (slLine sl) | sl <- entries] @?= [15 * 10 * pt]
      nub [csMeasure (poColumnSet p) | p <- gridPages pl, not (null (indexLinesOn pl p))] @?= [15 * 10 * pt]
      content <- miniPdf fakeProvider True style indexSource [] >>= pageContents
      -- the heading of the index goes on to page 2 with the first section
      -- heading and the entry it keeps with (docs/adr/0261, its I6 and K4)
      let first = [poNumber p | p <- gridPages pl, not (null (indexLinesOn pl p))]
          ta = typeAreaFor geom 2
          x1 = TE.encodeUtf8 (spToPt (rectX ta + 17 * 10 * pt))
      take 1 first @?= [2]
      assertBool "the second column starts 17 characters on" (any (any ((== x1) . dX) . drawnGlyphs) (take 1 (drop 1 content))),
    testCase "PDF: the lines of the index columns are on the grid of the type area" $ do
      -- the entries alone, without the headings of docs/adr/0265; the text
      -- before the index balanced (docs/adr/0274), so that it takes the lines
      -- that leave ten for the second column of the index
      let style = withIndexColumns "2" (replaceIn "lines = 30" "lines = 10" horizontal32 <> "\n[paragraph-styles.body]\nline-adjustment = \"balanced\"\n") <> "section-headings = false\n"
      (geom, _) <- layoutOk style indexSource []
      content <- miniPdf fakeProvider True style indexSource [] >>= pageContents
      let ta = typeAreaFor geom 1
          x1 = TE.encodeUtf8 (spToPt (rectX ta + 17 * 10 * pt))
          grid = [TE.encodeUtf8 (spToPt (rectY ta + rectH ta - g)) | g <- pgLineGrid geom]
          ys = [dY d | c <- content, d <- drawnGlyphs c, dX d == x1]
      length ys @?= 11
      assertBool (show ys) (all (`elem` grid) ys),
    testCase "PDF: the running head is drawn once on the page of the switch and on the index pages" $ do
      let style = withIndexColumns "2" (replaceIn "lines = 30" "lines = 10" horizontal32) <> "\n[masters.body]\nrunning-head = { position = \"top-outside\", content = \"title\" }\n"
      content <- miniPdf fakeProvider True style indexSource [] >>= pageContents
      assertBool "pages" (length content >= 2)
      map (\c -> length [d | d <- drawnGlyphs c, dGlyph d == fromEnum 'T']) content @?= map (const 1) content,
    testCase "PDF: without [index], or with as many columns as the page, the bytes are the same" $ do
      let style = replaceIn "lines = 30" "lines = 10" horizontal32
      a <- miniPdf fakeProvider True style indexSource []
      b <- miniPdf fakeProvider True (withIndexColumns "1" style) indexSource []
      c <- miniPdf fakeProvider True (withIndexColumns "1" style <> "column-gap = \"5zw\"\n") indexSource []
      -- the instance ID is made from every input, style.toml among them (docs/adr/0004)
      let body = fst . BS.breakSubstring "trailer"
      body a @?= body b
      body a @?= body c,
    testCase "G07044: index columns of exactly 8 characters are not G07044; a narrower gap that leaves less is" $ do
      -- 24 characters: two columns of 8 and a gap of 8, or of 7.5 and 9
      let style gap = withIndexColumns "2" horizontal24 <> "column-gap = \"" <> gap <> "\"\n" <> fakeBody
      ok <- buildMarksFilesWith indexSource (\o -> o {optCheckOnly = True}) (Just (style "8zw")) fakeFontFiles
      map diagCode (bErrors ok) @?= []
      over <- buildMarksFilesWith indexSource (\o -> o {optCheckOnly = True}) (Just (style "9zw")) fakeFontFiles
      map diagCode (bErrors over) @?= [DiagnosticCode "G07044"],
    testCase "G07044: index columns under 8 characters, at the value of columns, also in golem check" $ do
      let style = withIndexColumns "5" horizontalStyle
          src = BC.unpack style
          at = length (takeWhile (/= "[index]") (lines src))
          offset = sum (map ((+ 1) . length) (take at (lines src))) + length ("[index]\ncolumns = " :: String)
      b <- buildMarksFilesWith indexSource id (Just (style <> fakeBody)) fakeFontFiles
      map diagMessage (ofCode "G07044" b) @?= ["索引の段の行長が足りません。columns を減らすか column-gap を狭めてください"]
      map (whereIs b) (ofCode "G07044" b) @?= [(Just "style.toml", offset)]
      bPdf b @?= Nothing
      c <- buildMarksFilesWith indexSource (\o -> o {optCheckOnly = True}) (Just (style <> fakeBody)) fakeFontFiles
      map diagCode (ofCode "G07044" c) @?= [DiagnosticCode "G07044"],
    testCase "PDF: with a sidenote column, two index columns are not G07157 and leave the column out" $ do
      let style = withIndexColumns "2" (replaceIn "characters = 12" "characters = 24" sidenoteStyle) <> "column-gap = \"2zw\"\n"
      (_, pl) <- layoutOk style indexSource []
      nub [lineTarget (slLine sl) | p <- gridPages pl, sl <- indexLinesOn pl p] @?= [11 * 10 * pt],
    testCase "PDF: a page reference after an index of fewer pages converges on the right page" $ do
      let style = withIndexColumns "2" (replaceIn "lines = 30" "lines = 10" horizontal32)
          source = "参照は[ref-page later]ページ。\n\n" <> indexSource <> "\n@label later\n後。\n"
      (_, pl) <- layoutOk style source []
      later <- maybe (assertFailure "later") (pure . plIndex) (Map.lookup "later" (labelPages Map.empty (gridPages pl)))
      let refLine = [setLineText sl | sl <- Map.elems (plLines pl), "参照は" `T.isPrefixOf` setLineText sl]
      refLine @?= ["参照は" <> T.pack (show later) <> "ページ。"]
      let one = withIndexColumns "1" (replaceIn "lines = 30" "lines = 10" horizontal32)
      (_, pl1) <- layoutOk one source []
      assertBool "fewer pages" (fmap plIndex (Map.lookup "later" (labelPages Map.empty (gridPages pl1))) > Just later),
    testCase "PDF: vertical, the index columns run from top to bottom" $ do
      let style = withIndexColumns "2" pdfStyle <> "column-gap = \"2zw\"\n"
      (geom, pl) <- layoutOk style indexSource []
      nub [lineTarget (slLine sl) | p <- gridPages pl, sl <- indexLinesOn pl p] @?= [20 * pgFontSize geom]
      content <- miniPdf fakeProvider True style indexSource [] >>= pageContents
      let ta = typeAreaFor geom 1
          ta2 = typeAreaFor geom 2
          y1 r = TE.encodeUtf8 (spToPt (rectY r + rectH r - 22 * pgFontSize geom))
      assertBool "a glyph at the top of the second column" (any (any (\d -> dY d `elem` [y1 ta, y1 ta2]) . drawnGlyphs) content),
    testCase "HTML and EPUB: [index] columns change nothing" $ do
      let out style = withSystemTempDirectory "golem-index-columns" $ \tmp -> do
            BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\n\n[targets.epub]\n")
            BS.writeFile (tmp </> "style.toml") style
            BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 indexSource)
            r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
            assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
            buildFiles (tmp </> "build")
      one <- out horizontalStyle
      two <- out (withIndexColumns "2" horizontalStyle)
      assertBool "files" (not (Map.null one))
      two @?= one
  ]

urlBreakTests :: [TestTree]
urlBreakTests =
  [ testCase "PDF: the first line of an entry with a long URL is not spaced out" $ do
      (noto, serif) <- (,) <$> notoBytes <*> BS.readFile "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf"
      -- the page of the user manual: A5, 13Q, 32 characters a line
      let style =
            "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 32\nlines = 29\nline-pitch = \"22H\"\nposition = { top = \"22mm\", gutter = \"14mm\" }\n\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/serif.ttf\"\n"
          refs = TE.encodeUtf8 "[{\"id\": \"ms-wsl-filesystems\", \"type\": \"webpage\", \"title\": \"ファイル システム間での作業\", \"publisher\": \"Microsoft\", \"URL\": \"https://learn.microsoft.com/ja-jp/windows/wsl/filesystems\"}]"
      r <- layoutMiniFonts realProvider ("bibliography = [\"refs.json\"]\n" <> miniManifest) style "本文[cite ms-wsl-filesystems]。\n\n@bibliography\n" [("fonts/noto.otf", noto), ("fonts/serif.ttf", serif), ("refs.json", refs)]
      (_, pl) <- either (assertFailure . show) pure r
      case [slLine sl | sl <- Map.elems (plLines pl), "[1]" `T.isPrefixOf` setLineText sl] of
        l : _ -> assertBool (show (glueRatio l, boxText l, lineTexts pl)) (glueRatio l <= 1)
        [] -> assertFailure (show (lineTexts pl)),
    testCase "PDF: a quarter em after a note mark before a URL in code, and no break there" $ do
      (gaps, breaks) <- noteGaps "本文。[note: [code: https://github.com/tett23/golem/blob/main/docs/golem-pdf/adr/0004-crop-marks-and-bleed.md]（トンボ）]\n"
      map (uncurry (-)) gaps @?= [0]
      breaks @?= 0,
    testCase "PDF: a quarter em after a note mark before Japanese" $ do
      (gaps, breaks) <- noteGaps "本文。[note: 和文で始まる注。]\n"
      map (uncurry (-)) gaps @?= [0]
      breaks @?= 0
  ]
  where
    boxText l = T.concat [bcText c | Box _ c <- lineItems l]
    {- the gap between the end of the note mark and the start of the first
    character of the body in the first line of each footnote, with a
    quarter of the mark's size; and the breaks between them -}
    noteGaps src = do
      (noto, sans) <- (,) <$> notoBytes <*> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      let style =
            "[page]\nsize = \"B5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 40\nlines = 34\nline-pitch = \"22H\"\nposition = { top = \"28mm\", gutter = \"24mm\" }\n\n[fonts.body]\nja = \"fonts/noto.otf\"\n\n[fonts.code]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/code.otf\"\n"
      r <- layoutMiniFonts realProvider miniManifest style src [("fonts/noto.otf", noto), ("fonts/code.otf", sans)]
      (_, pl) <- either (assertFailure . show) pure r
      let firsts = [l | sl <- Map.elems (plLines pl), (_, l : _) <- slNotes sl]
          results = mapMaybe markGap firsts
      length results @?= length firsts
      pure (map fst results, sum (map snd results))
    -- the mark is the first box; the body starts at the next box with text, at the start of its background if it is code
    markGap l = case [(it, at) | (it, at) <- placeLine l] of
      (Box w mark, at) : rest -> case break (isText . fst) rest of
        (between, (Box {}, next) : _) ->
          Just ((next - (at + w), Sp (round (toRational (unSp (lkSize (bcLook mark))) / 4))), length [() | (it, _) <- between, isBreak it])
        _ -> Nothing
      _ -> Nothing
    isText = \case
      Box _ c -> bcText c /= ""
      _ -> False
    isBreak = \case
      Glue {} -> True
      Penalty _ p _ -> p < 10000
      Box {} -> False

{- | The numerals of [ref-page] in vertical text: [numbers] vertical by
default, [numbers] ref-page when the book sets it (docs/adr/0118).
-}
refPageNumeralTests :: [TestTree]
refPageNumeralTests =
  [ testCase "PDF: vertical, by default as [numbers] vertical (kanji)" $
      refLine (pdfStyle <> "\n[numbers]\nvertical = \"kanji\"\n") 1 >>= (@?= "参照は一ページ。"),
    testCase "PDF: vertical, ref-page omitted follows vertical = \"kanji-digits\"" $
      refLine (pdfStyle <> "\n[numbers]\nvertical = \"kanji-digits\"\n") 12 >>= (@?= "参照は一二ページ。"),
    testCase "PDF: vertical, ref-page = \"kanji\" over vertical = \"kanji-digits\"" $
      refLine (pdfStyle <> "\n[numbers]\nvertical = \"kanji-digits\"\nref-page = \"kanji\"\n") 12 >>= (@?= "参照は十二ページ。"),
    testCase "PDF: vertical, ref-page = \"sideways\" sets the digits" $
      refLine (pdfStyle <> "\n[numbers]\nref-page = \"sideways\"\n") 12 >>= (@?= "参照は12ページ。"),
    testCase "PDF: horizontal, ref-page changes nothing" $
      refLine (horizontalStyle <> "\n[numbers]\nref-page = \"kanji\"\n") 1 >>= (@?= "参照は1ページ。")
  ]
  where
    -- the line of the reference to a label on page p
    refLine style p = do
      let filler = T.concat (replicate (p - 1) "あ\n\n@page-break\n\n")
      (_, pl) <- layoutOk style ("参照は[ref-page later]ページ。\n\n" <> filler <> "@label later\n後。\n") []
      case [setLineText sl | sl <- Map.elems (plLines pl), "参照は" `T.isPrefixOf` setLineText sl] of
        [l] -> pure l
        ls -> assertFailure (show ls)

{- | The fixture of the bibliographies, its refs.json with one text replaced:
the CLI reproduction of the security audit of 2026-11-05 (V-03).
-}
withRefsReplaced :: T.Text -> T.Text -> (FilePath -> IO a) -> IO a
withRefsReplaced fromText toText act = withSystemTempDirectory "golem-bib" $ \tmp -> do
  copyTree "../../examples/driver/bibliographies" tmp
  refs <- BS.readFile (tmp </> "refs.json")
  let from = TE.encodeUtf8 fromText
      to = TE.encodeUtf8 toText
      (before, rest) = BS.breakSubstring from refs
  assertBool "the text to replace" (not (BS.null rest))
  BS.writeFile (tmp </> "refs.json") (before <> to <> BS.drop (BS.length from) rest)
  act tmp

{- | The G03108 errors of a build, and whether HTML and EPUB were written;
the cite marks of the file also give G02021, as its keys are not read.
-}
unwritableBuild :: Profile -> [Target] -> FilePath -> IO ([(DiagnosticCode, T.Text)], Bool, Bool)
unwritableBuild profile targets tmp = do
  r <- build (defaultOptions tmp) {optTargets = Just targets, optProfile = profile, optFonts = fakeProvider}
  html <- doesDirectoryExist (tmp </> "build/html")
  epub <- doesDirectoryExist (tmp </> "build/epub")
  pure ([(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d, diagCode d == DiagnosticCode "G03108"], html, epub)

-- | A character that cannot be written to the output in CSL-JSON is G03108 (docs/adr/0159).
unwritableTests :: TestTree
unwritableTests =
  testGroup
    "G03108 (docs/adr/0159)"
    [ testCase "U+0001 in the title of a cited item: G03108 for HTML and EPUB, in dev and prod, and neither is written" $
        withRefsReplaced "\"日本語組版処理の要件\"" "\"audit-control-\\u0001\"" $ \tmp ->
          forM_ [Dev, Prod] $ \profile -> do
            (errs, html, epub) <- unwritableBuild profile [TargetHtml, TargetEpub] tmp
            assertEqual (show profile) [(DiagnosticCode "G03108", "参考文献のファイルに出力に書けない文字（U+0001）があります: refs.json（/0/title）")] errs
            (html, epub) @?= (False, False),
      testCase "plain text and PDF report G03108 too" $
        withRefsReplaced "\"日本語組版処理の要件\"" "\"audit-control-\\u0001\"" $ \tmp ->
          forM_ [[TargetText], [TargetPdf]] $ \targets -> do
            (errs, _, _) <- unwritableBuild Dev targets tmp
            map fst errs @?= [DiagnosticCode "G03108"],
      testCase "a character in an item that is not cited is G03108 too, with ほか" $
        withRefsReplaced "}}]" "}}, {\"id\": \"unused\", \"note\": \"\\u001b\", \"title\": \"\\u0001\"}]" $ \tmp -> do
          (errs, _, _) <- unwritableBuild Dev [TargetHtml] tmp
          errs @?= [(DiagnosticCode "G03108", "参考文献のファイルに出力に書けない文字（U+001B）があります: refs.json（/3/note）、ほか 1 件")]
    ]

-- | The declaration with every key omitted (root ADR 0495: a test fixture).
emptyBibliographyStyle :: BibliographyStyle d
emptyBibliographyStyle = BibliographyStyle Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
