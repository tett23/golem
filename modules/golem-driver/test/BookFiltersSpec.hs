{- | The book filters of .emet (root ADR 0610): functions of pub book that
[[book-filters]] of manifest.toml applies to the chapters after S0 and
before S1, one after another, each getting the blocks of every chapter.
-}
module BookFiltersSpec (bookFiltersTests) where

import Control.Monad (forM, forM_)
import Control.Monad.IO.Class (liftIO)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (Book (..))
import Golem.Doc.IR
import Golem.DocGen (genDocument)
import Golem.Driver
import Golem.Emet.Gm (embedBookFilterOf, loadEmbedProgram)
import Golem.Emet.Host (SourceProblem (..), noHandlers)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Hedgehog (assert, forAll, property)
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

-- | A project of chapters, with more files, and lines added to the manifest.
withBook :: [(FilePath, Text)] -> [(FilePath, Text)] -> Text -> (FilePath -> IO a) -> IO a
withBook chapters files extra k =
  withChapters "" chapters [] $ \tmp -> do
    m <- TIO.readFile (tmp </> "manifest.toml")
    TIO.writeFile (tmp </> "manifest.toml") (m <> "\n" <> extra)
    mapM_ (\(p, t) -> createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) (TE.encodeUtf8 t)) files
    k tmp

-- | The items of [[book-filters]] of b.emet, by the names of their filters.
bookItems :: [Text] -> Text
bookItems names = T.concat ["[[book-filters]]\nfunction = \"b.emet\"\nfilter = \"" <> n <> "\"\n\n" | n <- names]

header :: Text
header = ""

-- | Book filters that each add a paragraph of their name to the end of the last chapter, and ones that change the count.
filters :: Text
filters =
  T.unlines
    [ header,
      "@book(\"one\")",
      "pub one :: List Blocks -> List Blocks",
      "one bs = addLast \"one\" bs",
      "@book(\"two\")",
      "pub two :: List Blocks -> List Blocks",
      "two bs = addLast \"two\" bs",
      "@book(\"identity\")",
      "pub identity :: List Blocks -> List Blocks",
      "identity bs = bs",
      "@book(\"reverse\")",
      "pub rev :: List Blocks -> List Blocks",
      "rev bs = List.reverse bs",
      "@book(\"more\")",
      "pub more :: List Blocks -> List Blocks",
      "more bs = bs ++ [[]]",
      "@book(\"less\")",
      "pub less :: List Blocks -> List Blocks",
      "less bs = List.drop 1 bs",
      "@book(\"same\")",
      "pub same :: List Blocks -> List Blocks",
      "same bs = List.map keep bs",
      "@book(\"twice\")",
      "pub twice :: List Blocks -> List Blocks",
      "twice bs = List.map double bs",
      "@book(\"to-last\")",
      "pub toLast :: List Blocks -> List Blocks",
      "toLast bs = List.map clear (List.drop 1 bs) ++ [List.concat bs]",
      "@book(\"figure\")",
      "pub figure :: List Blocks -> List Blocks",
      "figure bs = List.map withFigure bs",
      "withFigure :: Blocks -> Blocks",
      "withFigure b = b ++ [FigureBlock (Figure (FigureFile \"data:image/svg+xml,<svg xmlns=\\\"http://www.w3.org/2000/svg\\\"></svg>\") Nothing \"x\" Nothing Nothing [] Nothing False True)]",
      "@book(\"table\")",
      "pub table :: List Blocks -> List Blocks",
      "table bs = List.map withTable bs",
      "withTable :: Blocks -> Blocks",
      "withTable b = b ++ [TableBlock (Table [AlignDefault] [] Nothing False (Just :small) [inline::text \"項\"] [[inline::text \"幅\"]])]",
      "@book(\"cycle\")",
      "pub cycle :: List Blocks -> List Blocks",
      "cycle bs = case a == 0 of { True -> bs; False -> bs }",
      "  where {",
      "    a = case 1 == 1 of { True -> a + 1; False -> 0 }",
      "  }",
      "@filter(\"file\")",
      "pub file :: Blocks -> Blocks",
      "file bs = bs ++ block::paragraph (inline::text \"ファイル\")",
      "keep :: Blocks -> Blocks",
      "keep b = b",
      "double :: Blocks -> Blocks",
      "double b = b ++ b",
      "clear :: Blocks -> Blocks",
      "clear _ = []",
      "addLast :: String -> List Blocks -> List Blocks",
      "addLast s xs = case xs of {",
      "  [] -> []",
      "  [b] -> [b ++ block::paragraph (inline::text s)]",
      "  (b : rest) -> b : addLast s rest",
      "}"
    ]

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure

-- | The codes of the evaluation, without the notice of no style.toml.
codesIn :: Evaluated -> [Text]
codesIn e = [c | d <- evDiagnostics e, let DiagnosticCode c = diagCode d, c /= "G03023"]

codeOf :: Text -> [Diagnostic] -> [Diagnostic]
codeOf c = filter ((== DiagnosticCode c) . diagCode)

-- | The FileId of a chapter of the project.
fileOf :: Evaluated -> FilePath -> FileId
fileOf e path = case [fid | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path] of
  fid : _ -> fid
  [] -> FileId (-1)

-- | The blocks of a file in the book S1 made.
bookBlocks :: Evaluated -> FilePath -> [Block]
bookBlocks e path = concat [docBlocks d | Just b <- [evBook e], d <- bookDocs b, docFile d == fileOf e path]

-- | The blocks of a file after S0.
s0Blocks :: Evaluated -> FilePath -> [Block]
s0Blocks e path = maybe [] (docBlocks . erDocument) (Map.lookup (fileOf e path) (evResults e))

-- | The texts of the paragraphs of blocks, a paragraph a list.
texts :: [Block] -> [[Text]]
texts bs = [concatMap inlineTexts is | Block _ _ _ (Paragraph _ is) <- bs]
  where
    inlineTexts = \case
      Text _ t -> [t]
      CharStyle _ _ xs -> concatMap inlineTexts xs
      _ -> []

chapters3 :: [(FilePath, Text)]
chapters3 = [("a.gm", "一の章。\n"), ("b.gm", "二の章。\n"), ("c.gm", "三の章。\n")]

-- | Where a value starts in manifest.toml: before the first occurrence of the piece.
inManifest :: FilePath -> Text -> IO SrcSpan
inManifest tmp piece = do
  m <- TIO.readFile (tmp </> "manifest.toml")
  let start = BS.length (TE.encodeUtf8 (fst (T.breakOn piece m)))
  pure (mkSpan (FileId 0) start start)

isTop :: SrcSpan -> Bool
isTop sp = spanStart sp == 0 && spanEnd sp == 0

-- | The deferred values of a document, at any depth.
deferredIn :: [Block] -> [DeferredExpr]
deferredIn = concatMap block
  where
    block (Block _ _ _ body) = case body of
      Paragraph _ is -> concatMap inline is
      Heading _ _ is -> concatMap inline is
      BulletList items -> concatMap (deferredIn . itemBlocks) items
      OrderedList items -> concatMap (deferredIn . itemBlocks) items
      DefList gs -> concat [concatMap inline (concat ts) <> concatMap deferredIn ds | DefGroup ts ds <- gs]
      TableBlock t -> concatMap inline (concat (maybe [] pure (tableCaption t) <> tableHeader t <> concat (tableRows t)))
      FigureBlock f -> deferredIn (figCaption f)
      FrameBlock _ bs -> deferredIn bs
      _ -> []
    inline = \case
      Deferred _ x -> [x]
      Kenten _ _ xs -> concatMap inline xs
      Color _ _ xs -> concatMap inline xs
      CharStyle _ _ xs -> concatMap inline xs
      Link _ _ xs -> concatMap inline xs
      Lang _ _ xs -> concatMap inline xs
      Outlined _ xs -> concatMap inline xs
      Distribute _ _ xs -> concatMap inline xs
      Note _ _ _ bs -> deferredIn bs
      Sidenote _ _ _ bs -> deferredIn bs
      Endnote _ _ _ bs -> deferredIn bs
      _ -> []

-- | The files under a folder and their bytes, by their paths from it.
filesUnder :: FilePath -> IO [(FilePath, BS.ByteString)]
filesUnder dir = do
  entries <- sort <$> listDirectory dir
  concat
    <$> forM
      entries
      ( \e -> do
          isDir <- doesDirectoryExist (dir </> e)
          if isDir then map (first (e </>)) <$> filesUnder (dir </> e) else (\b -> [(e, b)]) <$> BS.readFile (dir </> e)
      )

-- | The fixture of the book filters, with the fonts of the PDF path of the determinism check.
withFixture :: (FilePath -> IO a) -> IO a
withFixture k = withSystemTempDirectory "golem-book-filters" $ \tmp -> do
  copyTree "../../examples/driver/book-filters" tmp
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "fonts" </> "ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts" </> "latin.otf")
  k tmp

-- | The lines of the body of the PDF of a build, as the composition sets them.
pdfLines :: FilePath -> IO [Text]
pdfLines tmp = manuscriptLines (defaultOptions tmp) {optFonts = fakeProvider} >>= either (\(_, ds) -> assertFailure (show ds) >> fail "unreachable") (pure . fst)

bookFiltersTests :: TestTree
bookFiltersTests =
  testGroup
    "the book filters of .emet (root ADR 0610)"
    [ testCase "root ADR 0610 I1: without book filters the book is unchanged" $
        withBook chapters3 [("b.emet", filters)] "" $ \tmp -> do
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [] (codesIn e)
          -- the book S1 makes from the results of S0, as before: the chapters of S0 as they are
          [texts (bookBlocks e p) | (p, _) <- chapters3] @?= [texts (s0Blocks e p) | (p, _) <- chapters3]
          fmap bookDocs (fst (evReassemble e (evResults e))) @?= fmap bookDocs (evBook e),
      testCase "root ADR 0610 I2: book filters apply once each in their order" $
        withBook chapters3 [("b.emet", filters)] (bookItems ["one", "two"]) $ \tmp -> do
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [] (codesIn e)
          texts (bookBlocks e "c.gm") @?= [["三の章。"], ["one"], ["two"]]
          [texts (bookBlocks e p) | p <- ["a.gm", "b.gm"]] @?= [[["一の章。"]], [["二の章。"]]]
          -- the other order, the other way round
          withBook chapters3 [("b.emet", filters)] (bookItems ["two", "one"]) $ \tmp' -> do
            e' <- evaluated tmp'
            texts (bookBlocks e' "c.gm") @?= [["三の章。"], ["two"], ["one"]],
      testCase "root ADR 0610 I3: the input of a book filter is the chapters after S0"
        $ withBook
          chapters3
          [("b.emet", filters)]
          ("[[filters]]\nfunction = \"b.emet\"\nfilter = \"file\"\nfiles = [\"a.gm\"]\n\n" <> bookItems ["reverse"])
        $ \tmp -> do
          TIO.appendFile (tmp </> "style.toml") "\n[character-styles.n]\nsynthetic-bold = true\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = '一', style = \"n\" }]\n"
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [] (codesIn e)
          -- the chapters in the other order: each file has the blocks of S0 of the file across
          [map blockBody (bookBlocks e p) | p <- ["a.gm", "b.gm", "c.gm"]] @?= [map blockBody (s0Blocks e p) | p <- ["c.gm", "b.gm", "a.gm"]]
          -- the file filter and the regex style are in the blocks of S0 of a.gm
          texts (s0Blocks e "a.gm") @?= [["一", "の章。"], ["ファイル"]],
      testCase "root ADR 0610 I4: a book filter that changes the number of files is E06120" $
        forM_ [("more", 1 :: Int), ("less", 1), ("same", 0)] $ \(name, n) ->
          withBook chapters3 [("b.emet", filters)] (bookItems [name, "one"]) $ \tmp -> do
            e <- evaluated tmp
            (name, length (codeOf "E06120" (evDiagnostics e))) @?= (name, n)
            if n == 0
              then texts (bookBlocks e "c.gm") @?= [["三の章。"], ["one"]]
              else -- S1 goes on from the chapters of S0, without the book filters after it
                [texts (bookBlocks e p) | (p, _) <- chapters3] @?= [texts (s0Blocks e p) | (p, _) <- chapters3],
      testCase "root ADR 0610 I3, I4: an element of no blocks makes the file empty, with no error" $
        withBook chapters3 [("b.emet", filters)] (bookItems ["to-last"]) $ \tmp -> do
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [] (codesIn e)
          [texts (bookBlocks e p) | p <- ["a.gm", "b.gm"]] @?= [[], []]
          texts (bookBlocks e "c.gm") @?= [["一の章。"], ["二の章。"], ["三の章。"]],
      testCase "root ADR 0610 I5: book filters do not run after an error of S0" $
        withBook [("a.gm", "[nosuchcommand]\n"), ("b.gm", "二の章。\n")] [("b.emet", filters)] (bookItems ["more"]) $ \tmp -> do
          e <- evaluated tmp
          assertBool "an error of S0" (any isError (evDiagnostics e))
          codeOf "E06120" (evDiagnostics e) @?= []
          assertBool "no book" (null (evBook e)),
      testCase "root ADR 0610 I6: book filters are deterministic" $ do
        runs <- forM [True, True, False] $ \par -> withFixture $ \tmp -> do
          r <- build (defaultOptions tmp) {optParallel = par}
          outs <- filesUnder (tmp </> "build")
          pure ([(diagCode d, diagSpan d, diagMessage d) | d <- brDiagnostics r], outs)
        case runs of
          run0 : rest -> do
            [c | (c, _, _) <- fst run0, c /= DiagnosticCode "G03023"] @?= []
            assertBool "outputs" (not (null (snd run0)))
            mapM_ (@?= run0) rest
          [] -> assertFailure "no run",
      withResource
        ( let src = "@book\npub f :: List Blocks -> List Blocks\nf bs = List.reverse (List.map backwards bs)\nbackwards :: Blocks -> Blocks\nbackwards b = List.reverse b\n"
           in loadEmbedProgram (\path -> pure (if path == "main.emet" then Right (FileId 100, TE.encodeUtf8 src) else Left MissingFile)) ["main.emet"]
        )
        (\_ -> pure ())
        $ \getLoaded ->
          testProperty "root ADR 0610 I7: a deferred value a book filter returns is one it received" $ property $ do
            docs <- forAll (Gen.list (Range.linear 0 4) genDocument)
            let files = zipWith (\i d -> d {docFile = FileId i}) [1 ..] docs
            loaded <- liftIO getLoaded
            case loaded of
              (_, Just prog) | Just run <- embedBookFilterOf noHandlers prog "main.emet" "f" -> case run Nothing 0 files of
                Right (out, _) -> do
                  let received = Set.fromList (map show (concatMap (deferredIn . docBlocks) files))
                  assert (all (all ((`Set.member` received) . show) . deferredIn . docBlocks) out)
                Left _ -> pure ()
              _ -> assert False,
      testCase "root ADR 0610 I12: the diagnostics of a book filter are not at the top of a file" $ do
        withBook chapters3 [("b.emet", filters)] (bookItems ["more"]) $ \tmp -> do
          e <- evaluated tmp
          site <- inManifest tmp "\"more\""
          case codeOf "E06120" (evDiagnostics e) of
            [d] -> do
              diagSpan d @?= site
              map (\(sp, _) -> spanFile sp /= FileId 0 && not (isTop sp)) (diagRelated d) @?= [True]
            ds -> assertFailure (show ds)
        withBook chapters3 [("b.emet", filters)] (bookItems ["figure"]) $ \tmp -> do
          e <- evaluated tmp
          let ds = codeOf "E06104" (evDiagnostics e)
          length ds @?= 3
          forM_ ds $ \d -> assertBool (show d) (not (isTop (diagSpan d)))
        withBook chapters3 [("b.emet", filters)] (bookItems ["cycle"]) $ \tmp -> do
          e <- evaluated tmp
          site <- inManifest tmp "\"cycle\""
          case codeOf "E04102" (evDiagnostics e) of
            [d] -> do
              assertBool (show d) (spanFile (diagSpan d) `notElem` [FileId 0, FileId 1, FileId 2, FileId 3] && not (isTop (diagSpan d)))
              map fst (diagRelated d) @?= [site]
            ds -> assertFailure (show ds),
      testCase "root ADR 0610 I15, root ADR 0547 I2: a filter of the other kind is G03141" $ do
        withBook chapters3 [("b.emet", filters)] (bookItems ["file"]) $ \tmp -> do
          ds <- either pfDiagnostics evDiagnostics <$> evaluateProject Dev tmp
          site <- inManifest tmp "\"file\""
          case codeOf "G03141" ds of
            [d] -> do
              diagSpan d @?= site
              assertBool (show (diagMessage d)) ("[[filters]]" `T.isInfixOf` diagMessage d)
            other -> assertFailure (show other)
        withBook chapters3 [("b.emet", filters)] "[[filters]]\nfunction = \"b.emet\"\nfilter = \"one\"\nfiles = [\"a.gm\"]\n" $ \tmp -> do
          ds <- either pfDiagnostics evDiagnostics <$> evaluateProject Dev tmp
          site <- inManifest tmp "\"one\""
          case codeOf "G03141" ds of
            [d] -> do
              diagSpan d @?= site
              assertBool (show (diagMessage d)) ("[[book-filters]]" `T.isInfixOf` diagMessage d)
            other -> assertFailure (show other)
        withBook chapters3 [] "[[book-filters]]\nfunction = \"none.emet\"\nfilter = \"x\"\n" $ \tmp -> do
          ds <- either pfDiagnostics evDiagnostics <$> evaluateProject Dev tmp
          site <- inManifest tmp "\"none.emet\""
          map diagSpan (codeOf "G03002" ds) @?= [site],
      testCase "root ADR 0610 I16: the output is checked with the styles of its file" $ do
        -- a paragraph of a style of a.gm, moved to c.gm, which does not have it
        withBook [("a.gm", "@style-def paragraph mine\n\n@style mine\n一の章。\n"), ("b.gm", "二の章。\n"), ("c.gm", "三の章。\n")] [("b.emet", filters)] (bookItems ["to-last"]) $ \tmp -> do
          e <- evaluated tmp
          map (spanFile . diagSpan) (codeOf "G02047" (evDiagnostics e)) @?= [fileOf e "a.gm"]
        -- a block with a label twice is G04001 of S1
        withBook [("a.gm", "@label here\n# 見出し\n"), ("b.gm", "二の章。\n")] [("b.emet", filters)] (bookItems ["twice"]) $ \tmp -> do
          e <- evaluated tmp
          assertBool (show (codesIn e)) ("G04001" `elem` codesIn e)
        {- a table a book filter makes of a paragraph style no file has is G02047 at the table, in each file;
        the name of the table style of a table is the one of S0 the function received, which Emet cannot
        set, so that G02318 of a book filter is not reachable -}
        withBook [("a.gm", "一の章。\n"), ("b.gm", "二の章。\n")] [("b.emet", filters)] (bookItems ["table"]) $ \tmp -> do
          e <- evaluated tmp
          map (spanFile . diagSpan) (codeOf "G02047" (evDiagnostics e)) @?= [fileOf e "a.gm", fileOf e "b.gm"]
          [tableStyleName t | Block _ _ _ (TableBlock t) <- bookBlocks e "a.gm"] @?= [Nothing],
      testCase "root ADR 0610 I17: the handlers of book filters return what those of S0 return" $ do
        let emet =
              T.unlines
                [ "import golem_host",
                  "@book(\"read\")",
                  "pub readBook :: List Blocks -> <GolemFile> List Blocks",
                  "readBook bs = List.map (withText (\"本:\" ++ file::read \"data/x.tsv\")) bs",
                  "withText :: String -> Blocks -> Blocks",
                  "withText s b = b ++ block::paragraph (inline::text s)",
                  "@filter(\"read\")",
                  "pub readFile :: Blocks -> <GolemFile> Blocks",
                  "readFile bs = bs ++ block::paragraph (inline::text (\"ファイル:\" ++ file::read \"data/x.tsv\"))"
                ]
        withBook [("a.gm", "一の章。\n")] [("b.emet", emet), ("data/x.tsv", "語\tご\n")] ("[functions.requires]\nfile = [\"data/x.tsv\"]\n\n[[filters]]\nfunction = \"b.emet\"\nfilter = \"read\"\nfiles = [\"a.gm\"]\n\n" <> bookItems ["read"]) $ \tmp -> do
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [] (codesIn e)
          texts (bookBlocks e "a.gm") @?= [["一の章。"], ["ファイル:語\tご\n"], ["本:語\tご\n"]]
        -- the setting of the book (root ADR 0614) is the same in S0 and in the book filters
        let modes =
              T.unlines
                [ "import golem_host",
                  "@book(\"mode\")",
                  "pub bookMode :: List Blocks -> <GolemSetting> List Blocks",
                  "bookMode bs = List.map (withText (\"本:\" ++ modeText ())) bs",
                  "@filter(\"mode\")",
                  "pub fileMode :: Blocks -> <GolemSetting> Blocks",
                  "fileMode bs = withText (\"ファイル:\" ++ modeText ()) bs",
                  "modeText :: Unit -> <GolemSetting> String",
                  "modeText _ = case setting::writingMode () of {",
                  "  Vertical -> \"v\"",
                  "  Horizontal -> \"h\"",
                  "}",
                  "withText :: String -> Blocks -> Blocks",
                  "withText s b = b ++ block::paragraph (inline::text s)"
                ]
        forM_ [("", "h"), ("[page]\nsize = \"A5\"\nwriting-mode = \"vertical\"\n", "v")] $ \(style, mode) ->
          withBook [("a.gm", "一の章。\n")] [("b.emet", modes)] ("[[filters]]\nfunction = \"b.emet\"\nfilter = \"mode\"\nfiles = [\"a.gm\"]\n\n" <> bookItems ["mode"]) $ \tmp -> do
            TIO.appendFile (tmp </> "style.toml") style
            e <- evaluated tmp
            assertEqual (show (evDiagnostics e)) [] (codesIn e)
            texts (bookBlocks e "a.gm") @?= [["一の章。"], ["ファイル:" <> mode], ["本:" <> mode]],
      testCase "root ADR 0610 A1: a book filter adds the terms of every chapter to the end of the last one" $
        withFixture $ \tmp -> do
          ls <- pdfLines tmp
          assertBool (show ls) (any ("用語の一覧" `T.isInfixOf`) ls),
      testCase "root ADR 0610 A2: ruby only on the first occurrence in the whole book" $
        withFixture $ \tmp -> do
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [] (codesIn e)
          let rubies p = [raReading a | Block _ _ _ (Paragraph _ is) <- bookBlocks e p, Ruby _ _ a <- is]
          rubies "01.gm" @?= ["もじ"]
          rubies "02.gm" @?= [],
      testCase "root ADR 0610 A3: golem build gives the same bytes and diagnostics twice" $ do
        runs <- forM [(), ()] $ \_ -> withFixture $ \tmp -> do
          r <- build (defaultOptions tmp)
          outs <- filesUnder (tmp </> "build")
          pure ([(diagCode d, diagSpan d, diagMessage d) | d <- brDiagnostics r], outs)
        case runs of
          [a, b] -> do
            assertBool "a PDF" (any ((".pdf" `isSuffixOf`) . fst) (snd a))
            a @?= b
          _ -> assertFailure "two runs"
    ]
