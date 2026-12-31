{- | The functions of .emet in a book (docs/adr/0162): commands, the
expression context, filters, the data types of the IR, and the errors of
an .emet that does not load.
-}
module CallsSpec (callsTests) where

import Control.Monad (forM, forM_)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import GHC.Clock (getMonotonicTimeNSec)
import Golem.Assemble (Book (..))
import Golem.Doc.IR
import Golem.DocGen (genDocument, genInline)
import Golem.Driver
import Golem.Emet.IR (decodeBlocks, decodeInlines, encodeBlocks, encodeInlines, runEnc)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import System.Directory (createDirectoryIfMissing, createFileLink, doesDirectoryExist, listDirectory)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

book :: Text
book =
  T.unlines
    [ "import golem_host",
      "",
      "@inline(\"tax-included\")\npub taxIncluded :: Nat -> Inlines",
      "taxIncluded n = inline::text (String.fromNat (div (n * 11) 10) ++ \"円\")",
      "",
      "@defaults(tax = True, unit = \"円\")\n@inline\npub price :: Nat -> Bool -> String -> Inlines",
      "price n tax unit = inline::text (String.fromNat n ++ unit ++ (case tax of { True -> \"（税込）\"; False -> \"\" }))",
      "",
      "@inline(\"emph-twice\")\npub emphTwice :: Inlines -> Inlines",
      "emphTwice xs = inline::style :strong (xs ++ xs)",
      "",
      "@inline(\"first-text\")\npub firstText :: Inlines -> Inlines",
      "firstText (x : _) = case x of { Text s -> inline::text (\"[\" ++ s ++ \"]\"); _ -> [] }",
      "firstText _ = []",
      "",
      "@varargs\n@inline\npub tags :: String -> List String -> Inlines",
      "tags sep words = inline::text (String.join sep words)",
      "",
      "@block(\"word-table\")\npub wordTable :: String -> Blocks -> Blocks",
      "wordTable name body = block::paragraph (inline::text name) ++ body",
      "",
      "@block\npub rule :: Blocks",
      "rule = block::paragraph (inline::text \"――\")",
      "",
      "@block\npub heading :: Blocks",
      "heading = [Heading 1 (HeadingAttrs Nothing Nothing False False) (inline::text \"見出し\")]",
      "",
      "@block\npub styled :: Blocks",
      "styled = block::styled :nonexistent (inline::text \"x\")",
      "",
      "pub total :: List Nat -> Nat",
      "total xs = List.foldl add 0 xs",
      "  where {",
      "    add a b = a + b",
      "  }",
      "",
      "@varargs\npub sum :: List Nat -> Nat",
      "sum xs = total xs",
      "",
      "pub helper :: Nat",
      "helper = 1"
    ]

{- | pub fn with keyword arguments (root ADR 0613), and one that calls yen
in the .emet, where the values are positional.
-}
keywordBook :: Text
keywordBook =
  T.unlines
    [ "@defaults(tax = True, unit = \"円\")\npub yen :: Nat -> Bool -> String -> String",
      "yen n tax unit = String.fromNat n ++ unit ++ (case tax of { True -> \"（税込）\"; False -> \"\" })",
      "",
      "pub positional :: Nat -> Bool -> String -> String",
      "positional n tax unit = yen n tax unit",
      "",
      "@defaults(scale = 1)\n@varargs\npub sum :: List Nat -> Nat -> Nat",
      "sum xs scale = List.foldl add 0 xs * scale",
      "  where {",
      "    add a b = a + b",
      "  }"
    ]

-- | A project of chapters, with files of .emet and more, and lines added to the manifest.
withBook :: [(FilePath, Text)] -> [(FilePath, Text)] -> Text -> (FilePath -> IO a) -> IO a
withBook chapters files extra k =
  withChapters "" chapters [] $ \tmp -> do
    TIO.appendFile (tmp </> "manifest.toml") ("\n" <> extra)
    mapM_ (\(p, t) -> createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) (TE.encodeUtf8 t)) files
    k tmp

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure

-- | The codes of the evaluation, without the notice of no style.toml.
codesIn :: Evaluated -> [Text]
codesIn e = [c | d <- evDiagnostics e, let DiagnosticCode c = diagCode d, c /= "G03023"]

-- | The blocks of a file of the project.
blocksOf :: Evaluated -> FilePath -> [Block]
blocksOf e path = concat [docBlocks (erDocument r) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path, Just r <- [Map.lookup fid (evResults e)]]

-- | The texts of the paragraphs of a file, a paragraph a list.
texts :: Evaluated -> FilePath -> [[Text]]
texts e path = [concatMap inlineTexts is | Block _ _ _ (Paragraph _ is) <- blocksOf e path]
  where
    inlineTexts = \case
      Text _ t -> [t]
      CharStyle _ _ xs -> concatMap inlineTexts xs
      _ -> []

-- | A .emet with an error of types (E02101).
badEmet :: Text
badEmet = "@inline\npub f :: Nat -> Inlines\nf n = n\n"

imported :: Text -> Text
imported body = "@import functions/book.emet * as book\n\n" <> body

{- | A book whose chapter calls a block command of a .emet that returns a
table of two columns with the body rows given, the cells a and b of text:
the codes of the evaluation and the number of tables in the chapter
(root ADR 0636 I10).
-}
joinedTable :: Text -> ([Text] -> Int -> IO a) -> IO a
joinedTable rows k =
  withBook [("a.gm", imported "@book.joined\n")] [("functions/book.emet", source)] "" $ \tmp -> do
    e <- evaluated tmp
    k (codesIn e) (length [() | Block _ _ _ (TableBlock _) <- blocksOf e "a.gm"])
  where
    source =
      T.unlines
        [ "",
          "",
          "@block\npub joined :: Blocks",
          "joined = block::table [inline::text \"h\", inline::text \"i\"] " <> rows,
          "",
          "a :: Inlines",
          "a = inline::text \"a\"",
          "",
          "b :: Inlines",
          "b = inline::text \"b\""
        ]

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

callsTests :: TestTree
callsTests =
  testGroup
    "the functions of .emet in a book (docs/adr/0162)"
    [ testCase "root ADR 0612 I8: a call over the expanded size is one E04103 and leaves the output of the other call as it is" $ do
        let library =
              T.unlines
                [ "",
                  -- 10,001 texts of the same 10,000 characters: over 100,000,000 once sharing is undone
                  "@inline\npub big :: Inlines",
                  "big = List.map (pick (Text \"" <> T.replicate 10000 "a" <> "\")) (List.range 1 10001)",
                  "pick :: Inline -> Int -> Inline",
                  "pick t i = t",
                  "@inline\npub fine :: Inlines",
                  "fine = inline::text \"良\""
                ]
        withBook [("a.gm", imported "前[book.big]中[book.fine]後\n")] [("functions/book.emet", library)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E04103"]
          withBook [("a.gm", imported "前中[book.fine]後\n")] [("functions/book.emet", library)] "" $ \tmp' -> do
            e' <- evaluated tmp'
            codesIn e' @?= []
            map T.concat (texts e "a.gm") @?= map T.concat (texts e' "a.gm"),
      testCase "root_adr0612_a2_big_limit" $ do
        let library =
              T.unlines
                [ "",
                  "@block",
                  "pub big :: Int -> Int -> Blocks",
                  "big n k = List.map (pick (Paragraph Nothing (inline::text (dbl k \"a\")))) (List.range 1 n)",
                  "",
                  "pick :: Block -> Int -> Block",
                  "pick b i = b",
                  "",
                  "dbl :: Int -> String -> String",
                  "dbl k s = case k <= 0 of { True -> s; False -> dbl (k - 1) (s ++ s) }"
                ]
        t0 <- getMonotonicTimeNSec
        withBook [("a.gm", "@import functions/fn.emet * as fn\n\n@fn.big 200000 10\n")] [("functions/fn.emet", library)] "" $ \tmp -> do
          e <- evaluated tmp
          t1 <- getMonotonicTimeNSec
          let elapsedSec = fromIntegral (t1 - t0) / (1e9 :: Double)
          assertEqual (show (evDiagnostics e)) ["E04103"] (codesIn e)
          assertBool ("expected <= 10s, got " <> show elapsedSec <> "s") (elapsedSec <= 10.0),
      testCase "root ADR 0583 I2, I3: Symbol survives public Emet signatures and remains distinct from String" $ do
        let library =
              T.unlines
                [ "",
                  "",
                  "pub echo :: Symbol -> Symbol",
                  "echo name = name",
                  "pub echoMany :: List Symbol -> List Symbol",
                  "echoMany names = names",
                  "pub textId :: String -> String",
                  "textId text = text",
                  "@defaults(ink = :accent)\n@inline\npub stamp :: Symbol -> Inlines",
                  "stamp ink = inline::text \"stamp\"",
                  "@block\npub mark :: List Symbol -> Blocks",
                  "mark names = block::paragraph (inline::text \"mark\")"
                ]
            source = imported "@set name = book.echo(:accent)\n\n[book.stamp] [book.stamp ink=[= name]] [book.stamp ink=:accent] [= book.textId(\"text\")]\n\n@book.mark [= book.echoMany([name, :\"別名\"])]\n"
            bad = imported "[book.stamp ink=\"accent\"] [= book.textId(:accent)]\n\n@book.mark [= [\"accent\"]]\n"
        withBook [("a.gm", source)] [("functions/book.emet", library)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          map T.concat (texts e "a.gm") @?= ["stamp stamp stamp text", "mark"]
        withBook [("a.gm", bad)] [("functions/book.emet", library)] "" $ \tmp -> do
          e <- evaluated tmp
          sort (codesIn e) @?= ["G02121", "G02121", "G02121"],
      testCase "root ADR 0874 I1: a function of .emet takes :name and the prose after it, by a namespace and by a listed name" $ do
        let library =
              T.unlines
                [ "import golem_host",
                  "@inline\npub m :: Symbol -> Inlines",
                  "m role = inline::text (tell role)",
                  "@inline\npub p :: Symbol -> Inlines -> Inlines",
                  "p role text = inline::text (tell role) ++ text",
                  "@inline\npub o :: Inlines -> Inlines",
                  "o text = text",
                  "@block\npub b :: Symbol -> Blocks",
                  "b role = block::paragraph (inline::text (tell role))",
                  "@block\npub lead :: Symbol -> Inlines -> Blocks",
                  "lead role text = block::paragraph (inline::text (tell role) ++ text)",
                  "tell :: Symbol -> String",
                  "tell role = \"<\" ++ Symbol.name role ++ \">\""
                ]
            run source check = withBook [("a.gm", "@import functions/my.emet * as my\n@import functions/my.emet { m, p, o, b, lead }\n\n" <> source)] [("functions/my.emet", library)] "" $ \tmp -> evaluated tmp >>= check
            gives source expected = run source $ \e -> do
              assertEqual (T.unpack source <> show (evDiagnostics e)) [] (codesIn e)
              assertEqual (T.unpack source) expected (map T.concat (texts e "a.gm"))
        forM_ ["my.", ""] $ \ns -> do
          gives (T.concat ["[" <> ns <> s <> "]\n\n" | s <- ["m :em", "p :em : 本文", "p :em: 本文", "p [= :em]: 本文", "p :\"文\" : 本文", "o: em"]]) ["<em>", "<em>本文", "<em>本文", "<em>本文", "<文>本文", "em"]
          gives (T.concat ["@" <> ns <> s <> "\n\n" | s <- ["b :em", "lead :em : 散文", "lead :em: 散文", "lead [= :em]: 散文"]]) ["<em>", "<em>散文", "<em>散文", "<em>散文"]
          run ("[" <> ns <> "o :em]\n") $ \e -> sort (codesIn e) @?= ["G02120", "G02122"],
      testCase "root ADR 0398 I6: two generated separator names at one span resolve separately" $
        withBook [("a.gm", "@import functions/scene.emet * as scene\n\n@scene.two\n")] [("style.toml", "[separators.scene]\nkind = \"text\"\ntext = \"＊\"\n[separators.rule]\nkind = \"rule\"\n"), ("functions/scene.emet", "import golem_host\n@block\npub two :: Blocks\ntwo = block::separator :scene ++ block::separator :rule\n")] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          map (Map.size . bookSeparators) (maybe [] pure (evBook e)) @?= [2],
      testCase "root ADR 0398 A3: Emet filters preserve or remove a separator before resolution" $ do
        let style = "[separators.default]\nkind = \"text\"\ntext = \"＊\"\n"
            filterFile = "@filter\npub keep :: Blocks -> Blocks\nkeep bs = bs\n\n@filter\npub omit :: Blocks -> Blocks\nomit bs = []\n"
        forM_ [("keep", 1), ("omit", 0)] $ \(filterName, expected) ->
          withBook [("a.gm", "前\n---\n後\n")] [("style.toml", style), ("functions/filter.emet", filterFile)] ("[[filters]]\nfunction = \"functions/filter.emet\"\nfilter = \"" <> filterName <> "\"\nfiles = [\"a.gm\"]\n") $ \tmp -> do
            e <- evaluated tmp
            codesIn e @?= []
            map (Map.size . bookSeparators) (maybe [] pure (evBook e)) @?= [expected],
      testCase "root ADR 0398 A5: function paths include a style separator definition" $
        withBook [("a.gm", "前\n")] [("style.toml", "[separators.default]\nfunction = \"functions/scene.emet\"\ncommand = \"scene-break\"\n"), ("functions/scene.emet", "@block(\"scene-break\")\npub sceneBreak :: Blocks\nsceneBreak = []\n")] "" $ \tmp -> do
          e <- evaluated tmp
          functionPaths tmp (evProject e) >>= (@?= ["functions/scene.emet"]),
      testCase "root ADR 0398 A5, root ADR 0547 I2, I3: a missing separator function file is G03002 at style.toml" $
        withBook [("a.gm", "前\n---\n後\n")] [("style.toml", "[separators.default]\nfunction = \"functions/missing.emet\"\ncommand = \"scene-break\"\n")] "" $ \tmp -> do
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [("G03002", evStyleFile e)] [(code, spanFile (diagSpan d)) | d <- evDiagnostics e, let DiagnosticCode code = diagCode d, code `elem` ["G03002", "G03006"]],
      -- a path written with .. is refused when style.toml is read; a link that leaves the root reaches the function
      testCase "root ADR 0547 I2, I3: a separator function file outside the root is G03003 at style.toml" $
        withSystemTempDirectory "golem-outside" $ \outside -> withBook [("a.gm", "前\n---\n後\n")] [("style.toml", "[separators.default]\nfunction = \"functions/link.emet\"\ncommand = \"scene-break\"\n")] "" $ \tmp -> do
          BS.writeFile (outside </> "scene.emet") "@block(\"scene-break\")\npub sceneBreak :: Blocks\nsceneBreak = []\n"
          createDirectoryIfMissing True (tmp </> "functions")
          createFileLink (outside </> "scene.emet") (tmp </> "functions/link.emet")
          e <- evaluated tmp
          assertEqual (show (evDiagnostics e)) [("G03003", evStyleFile e)] [(code, spanFile (diagSpan d)) | d <- evDiagnostics e, let DiagnosticCode code = diagCode d, code `elem` ["G03003", "G03006"]],
      testCase "root ADR 0398 A5, root ADR 0547 I2, I3: a separator function with arguments is G03170 at style.toml" $
        withBook [("a.gm", "前\n---\n後\n")] [("style.toml", "[separators.default]\nfunction = \"functions/scene.emet\"\ncommand = \"scene-break\"\n"), ("functions/scene.emet", "@block(\"scene-break\")\npub sceneBreak :: String -> Blocks\nsceneBreak name = []\n")] "" $ \tmp -> do
          e <- evaluated tmp
          [("G03170", evStyleFile e)] @?= [(code, spanFile (diagSpan d)) | d <- evDiagnostics e, let DiagnosticCode code = diagCode d, code `elem` ["G03006", "G03141", "G03170"]],
      testCase "root ADR 0547 I2, I3: a separator function the .emet does not have is G03141 at style.toml" $
        withBook [("a.gm", "前\n---\n後\n")] [("style.toml", "[separators.default]\nfunction = \"functions/scene.emet\"\ncommand = \"nothing\"\n"), ("functions/scene.emet", "@block(\"scene-break\")\npub sceneBreak :: Blocks\nsceneBreak = []\n")] "" $ \tmp -> do
          e <- evaluated tmp
          [("G03141", evStyleFile e)] @?= [(code, spanFile (diagSpan d)) | d <- evDiagnostics e, let DiagnosticCode code = diagCode d, code `elem` ["G03006", "G03141", "G03170"]],
      testCase "root ADR 0398 I8 A6: separator function expands empty, blank and multiple blocks" $ do
        let style = "[separators.default]\nfunction = \"functions/scene.emet\"\ncommand = \"scene-break\"\n"
            cases =
              [ ("[]", ["前", "後"]),
                ("[BlankLines 1]", ["前", "blank", "後"]),
                ("block::paragraph (inline::text \"A\") ++ block::paragraph (inline::text \"B\")", ["前", "A", "B", "後"])
              ]
        forM_ cases $ \(result, expected) ->
          withBook [("a.gm", "前\n---\n後\n")] [("style.toml", style), ("functions/scene.emet", "@block(\"scene-break\")\npub sceneBreak :: Blocks\nsceneBreak = " <> result <> "\n")] "" $ \tmp -> do
            e <- evaluated tmp
            codesIn e @?= []
            let kinds = [case blockBody b of BlankLines _ -> "blank"; Paragraph _ xs -> T.concat [t | Text _ t <- xs]; _ -> "other" | assembled <- maybe [] pure (evBook e), doc <- bookDocs assembled, b <- docBlocks doc]
            kinds @?= expected,
      testProperty "the data types of the IR give back any IR, with its spans, labels and numbers of notes" $ property $ do
        doc <- forAll genDocument
        let sp = mkSpan (FileId 9) 1 2
            (r, carried) = runEnc (encodeBlocks (docBlocks doc))
        decodeBlocks carried sp r === Right (docBlocks doc)
        is <- forAll (Gen.list (Range.linear 0 5) genInline)
        let (ri, ci) = runEnc (encodeInlines is)
        decodeInlines ci sp ri === Right is,
      testCase "the fixture of the functions builds the same bytes and diagnostics, twice, in parallel and in sequence" $ do
        runs <- forM [True, True, False] $ \par -> withSystemTempDirectory "golem-functions" $ \tmp -> do
          copyTree "../../examples/driver/functions" tmp
          r <- build (defaultOptions tmp) {optParallel = par}
          outs <- filesUnder (tmp </> "build")
          pure ([(diagCode d, diagSpan d, diagMessage d) | d <- brDiagnostics r], outs)
        case runs of
          run0 : rest -> do
            [c | (c, _, _) <- fst run0, c /= DiagnosticCode "G03023"] @?= []
            assertBool "outputs" (not (null (snd run0)))
            mapM_ (@?= run0) rest
          [] -> assertFailure "no run",
      testCase "an inline command of a namespace is the inlines the function returns, at the call" $
        withBook [("a.gm", imported "[book.tax-included 1000]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["1100円"]]
          let start = BS.length (TE.encodeUtf8 (imported ""))
          [(spanStart sp, spanEnd sp) | Block _ _ _ (Paragraph _ is) <- blocksOf e "a.gm", Text sp _ <- is] @?= [(start, start + T.length "[book.tax-included 1000]")],
      testCase "the namespace is the file's: a file without @import has G02022" $
        withBook [("a.gm", imported "[book.tax-included 1000]\n"), ("b.gm", "[book.tax-included 1000]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G02022"],
      testCase "a prose slot is the Inlines of the function, a note in it stays a note, and its text can be matched" $
        withBook [("a.gm", imported "[book.emph-twice: 本文[note: 注]]\n\n[book.first-text: 語[note: 注]]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["本文", "本文"], ["[語]"]]
          length [() | Block _ _ _ (Paragraph _ [CharStyle _ _ xs]) <- blocksOf e "a.gm", Note {} <- xs] @?= 2,
      testCase "the body of a block command, and @label on the first block it returns" $
        withBook [("a.gm", imported "@label words\n@book.word-table 語彙\n  本体。\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          [(l, t) | Block _ l Nothing (Paragraph _ [Text _ t]) <- take 2 (blocksOf e "a.gm")] @?= [(Just "words", "語彙"), (Nothing, "本体。")],
      -- docs/adr ADR 0187
      testCase "a block passed through a function keeps its language; a block the function makes has none, and takes @lang written on the call" $ do
        withBook [("a.gm", imported "@book.word-table 語彙\n  @lang de\n  Deutsch.\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          [(l, t) | Block _ _ l (Paragraph _ [Text _ t]) <- blocksOf e "a.gm"] @?= [(Nothing, "語彙"), (Just "de", "Deutsch.")]
        withBook [("a.gm", imported "@lang en\n:::\n@book.word-table 語彙\n  @lang de\n  Deutsch.\n:::\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          [(l, t) | Block _ _ l (Paragraph _ [Text _ t]) <- blocksOf e "a.gm"] @?= [(Just "en", "語彙"), (Just "de", "Deutsch.")],
      testCase "keyword arguments: the defaults, the values given, and G02119" $
        withBook [("a.gm", imported "[book.price 1000]\n\n[book.price 1000 tax=false unit=\" 円\"]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["1000円（税込）"], ["1000 円"]],
      testCase "the errors of the arguments of .gm" $
        withBook [("a.gm", imported "[book.price 1000 rate=1]\n\n[book.tax-included]\n\n[book.tax-included abc]\n\n[book.emph-twice]\n\n@book.rule\n  本体\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G02119", "G02120", "G02121", "G02122", "G02123"],
      testCase "pub fn in the expression context; a function that is no pub fn is G02100 (root ADR 0547), which tells why" $
        withBook [("a.gm", imported "[= book.total([1, 2])]、[= book.sum(1, 2, 3)]、[= book.sum()]\n\n[= book.rule()]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G02100"]
          take 1 (texts e "a.gm") @?= [["3、6、0"]]
          assertBool "it tells which functions are" (any (("式から呼べるのは、@inline などの注釈を付けず" `T.isInfixOf`) . diagMessage) (evDiagnostics e)),
      testCase "root ADR 0613 I1: a pub fn called with keyword arguments returns the value of the call in the .emet with the values in the order of the signature"
        $ withBook
          [ ( "a.gm",
              imported
                ( T.unlines
                    [ "[= book.yen(1000)]、[= book.positional(1000, true, \"円\")]",
                      "",
                      "[= book.yen(1000, tax=false)]、[= book.positional(1000, false, \"円\")]",
                      "",
                      "[= book.yen(1000, unit=\"ドル\", tax = false)]、[= book.positional(1000, false, \"ドル\")]",
                      "",
                      "[= book.sum()]、[= book.sum(1, 2, 3, scale=2)]"
                    ]
                )
            )
          ]
          [("functions/book.emet", keywordBook)]
          ""
        $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["1000円（税込）、1000円（税込）"], ["1000円、1000円"], ["1000ドル、1000ドル"], ["0、12"]],
      testCase "root ADR 0613 I3, I4: the errors of a call with keyword arguments in a book" $
        withBook [("a.gm", imported "[= book.yen(1000, rate=1)]\n")] [("functions/book.emet", keywordBook)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G02119"],
      testCase "variable arguments" $
        withBook [("a.gm", imported "[book.tags ・ 組版 校正]\n\n[book.tags ・]x\n\n[book.tags]\n\n[book.tags ・ 1]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G02120", "G02121"]
          take 2 (texts e "a.gm") @?= [["組版・校正"], ["x"]],
      testCase "a block command that returns a heading is E06104; a paragraph style that is not defined is G02047" $
        withBook [("a.gm", imported "@book.heading\n\n@book.styled\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E06104", "G02047"],
      testCase "root ADR 0636 I10: a table with an L-shaped join from a block command of a .emet is E06104, and not used" $
        joinedTable "[[a, b], [[JoinUp], a], [[JoinUp], [JoinLeft]]]" $ \codes tables -> do
          codes @?= ["E06104"]
          tables @?= 0,
      testCase "root ADR 0636 I10: a mark of a join beside other content from a block command of a .emet is E06104" $
        joinedTable "[[a, b ++ [JoinLeft]]]" $ \codes tables -> do
          codes @?= ["E06104"]
          tables @?= 0,
      testCase "root ADR 0636 I10: a rectangle of joins and a line break at the top of a cell from a .emet are used" $
        joinedTable "[[a, [JoinLeft]], [a ++ [LineBreak] ++ b, a]]" $ \codes tables -> do
          codes @?= []
          tables @?= 1,
      testCase "root ADR 0461 I1, I6: a .emet with an error of types: G02279 at each call through its namespace" $
        withBook [("a.gm", imported "[book.x 1]\n\n@book.y\n\n[= book.z(1)]\n")] [("functions/book.emet", badEmet)] "" $ \tmp -> do
          e <- evaluated tmp
          sort (codesIn e) @?= ["G02279", "G02279", "G02279", "emet/E02101"],
      testCase "root ADR 0461 I1, I6: { total } of a .emet with an error of types and [= total(1)] twice: its error and G02279 twice" $
        withBook [("a.gm", "@import functions/book.emet { total }\n\n[= total(1)]\n\n[= total(1)]\n")] [("functions/book.emet", badEmet)] "" $ \tmp -> do
          e <- evaluated tmp
          sort (codesIn e) @?= ["G02279", "G02279", "emet/E02101"]
          [diagMessage d | d <- evDiagnostics e, diagCode d == DiagnosticCode "G02279"] @?= replicate 2 ".emet の誤りのため、この名前を呼べません: total",
      testCase "root ADR 0461 I1: a name of a .emet with an error and one of a .emet without, called once each: G02279 twice" $
        withBook [("a.gm", "@import functions/bad.emet { f }\n@import functions/good.emet { g }\n\n[= f(1)]\n\n[= g(1)]\n")] [("functions/bad.emet", badEmet), ("functions/good.emet", "pub g :: Nat -> Nat\ng n = n\n")] "" $ \tmp -> do
          e <- evaluated tmp
          sort (codesIn e) @?= ["G02279", "G02279", "emet/E02101"],
      testCase "root ADR 0461 I6: the calls of a .emet without errors are as before" $
        withBook [("a.gm", "@import functions/good.emet { g }\n\n[= g(1)]\n")] [("functions/good.emet", "pub g :: Nat -> Nat\ng n = n\n")] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["1"]],
      testCase "a filter of a .emet, with a ruby in a ruby, is E06104 at the top of the file"
        $ withBook
          [("a.gm", "本文。\n")]
          [("functions/f.emet", "@filter\npub nest :: Blocks -> Blocks\nnest bs = bs ++ block::paragraph [Ruby (RubyAnnotation (inline::ruby \"b\" (inline::text \"a\")) \"c\" Nothing)]\n")]
          "[[filters]]\nfunction = \"functions/f.emet\"\nfilter = \"nest\"\nfiles = [\"a.gm\"]\n"
        $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E06104"]
          [spanStart (diagSpan d) | d <- evDiagnostics e, diagCode d == DiagnosticCode "E06104"] @?= [0],
      testCase "root ADR 0783 I4: a filter of a .emet keeps the displayed formula of a paragraph and makes one; one in a character style is E06104" $ do
        let formula = "DisplayMath Nothing \"y\" \"\" [MathRow \"y\" [MathAtom \"y\"] False Nothing Nothing]"
            filters =
              "@filter\npub made :: Blocks -> Blocks\nmade bs = bs ++ block::paragraph (inline::text \"前\" ++ ["
                <> formula
                <> "])\n\n@filter\npub inside :: Blocks -> Blocks\ninside bs = bs ++ block::paragraph [CharStyle :strong ["
                <> formula
                <> "]]\n"
            evaluatedWith name k =
              withBook
                [("a.gm", "# 章\n\n文\n@math\n```math\nx = 1 \\label{eq-x}\n```\n後\n")]
                [("functions/f.emet", filters)]
                ("[[filters]]\nfunction = \"functions/f.emet\"\nfilter = \"" <> name <> "\"\nfiles = [\"a.gm\"]\n")
                (\tmp -> evaluated tmp >>= k)
            shape e = [[case i of DisplayMath _ _ m -> "$" <> mathBlockSource m; Text _ t -> t; _ -> "?" | i <- is] | Block _ _ _ (Paragraph _ is) <- blocksOf e "a.gm"]
        evaluatedWith "made" $ \e -> do
          codesIn e @?= []
          shape e @?= [["文", "$x = 1 \\label{eq-x}", "後"], ["前", "$y"]]
        evaluatedWith "inside" $ \e -> codesIn e @?= ["E06104"],
      testCase "root ADR 0786 I12: a function of a .emet keeps, changes and reads a picture in a line" $ do
        let functions =
              T.unlines
                [ "@inline\npub keep :: Inlines -> Inlines",
                  "keep xs = xs",
                  "",
                  "@inline\npub renamed :: Inlines -> Inlines",
                  "renamed (x : _) = case x of { TikzInline alt body options -> [TikzInline (alt ++ \"!\") body options]; _ -> [] }",
                  "renamed _ = []",
                  "",
                  "@inline\npub words :: Inlines -> Inlines",
                  "words xs = inline::text (inline::plain xs)"
                ]
            formula = "[math alt=\"丸\": \\tikz[scale=2] \\fill (0,0) circle (2pt);]"
        withBook
          [("a.gm", "@import functions/f.emet * as f\n\n" <> T.intercalate "\n\n" [formula, "[f.keep: " <> formula <> "]", "[f.renamed: " <> formula <> "]", "[f.words: " <> formula <> "]"] <> "\n")]
          [("functions/f.emet", functions)]
          ""
          $ \tmp -> do
            e <- evaluated tmp
            codesIn e @?= []
            let shape i = case i of
                  TikzInline _ alt body options -> (alt, map locText body, fmap locText options)
                  Text _ t -> ("text " <> t, [], Nothing)
                  _ -> ("?", [], Nothing)
                picture alt = (alt, ["\\fill (0,0) circle (2pt);"], Just "scale=2")
            [map shape is | Block _ _ _ (Paragraph _ is) <- blocksOf e "a.gm"] @?= [[picture "丸"], [picture "丸"], [picture "丸!"], [("text 丸", [], Nothing)]],
      -- docs/adr ADR 0182
      testCase "a filter of a .emet that makes a link of javascript: is E06104; one of https is a link"
        $ withBook
          [("a.gm", "本文。\n")]
          [("functions/f.emet", "@filter\npub bad :: Blocks -> Blocks\nbad bs = bs ++ block::paragraph [Link \"javascript:alert(1)\" (inline::text \"x\")]\n\n@filter\npub good :: Blocks -> Blocks\ngood bs = bs ++ block::paragraph [Link \"https://example.com/\" (inline::text \"x\")]\n")]
          "[[filters]]\nfunction = \"functions/f.emet\"\nfilter = \"bad\"\nfiles = [\"a.gm\"]\n"
        $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E06104"],
      testCase "a filter of a .emet rewrites the document; a node it makes is at the top of the file"
        $ withBook
          [("a.gm", "本文。\n")]
          [("functions/f.emet", "@filter(\"add-end\")\npub addEnd :: Blocks -> Blocks\naddEnd bs = bs ++ block::paragraph (inline::text \"終\")\n")]
          "[[filters]]\nfunction = \"functions/f.emet\"\nfilter = \"add-end\"\nfiles = [\"a.gm\"]\n"
        $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["本文。"], ["終"]]
          [spanStart sp | Block sp _ _ (Paragraph _ [Text _ "終"]) <- blocksOf e "a.gm"] @?= [0]
          [spanStart sp | Block sp _ _ (Paragraph _ [Text _ "本文。"]) <- blocksOf e "a.gm"] @?= [0]
          [spanEnd sp > 0 | Block sp _ _ (Paragraph _ [Text _ "本文。"]) <- blocksOf e "a.gm"] @?= [True],
      testCase "plugin and function both, or neither, in [[filters]] are G03001" $ do
        withBook [("a.gm", "x\n")] [] "[[filters]]\nplugin = \"p\"\nfunction = \"f.emet\"\nfilter = \"x\"\nfiles = [\"a.gm\"]\n" $ \tmp ->
          evaluateProject Dev tmp >>= \case
            Left f -> [c | DiagnosticCode c <- map diagCode (pfDiagnostics f)] @?= ["G03001"]
            Right _ -> assertFailure "no error"
        withBook [("a.gm", "x\n")] [] "[[filters]]\nfilter = \"x\"\nfiles = [\"a.gm\"]\n" $ \tmp ->
          evaluateProject Dev tmp >>= \case
            Left f -> [c | DiagnosticCode c <- map diagCode (pfDiagnostics f)] @?= ["G03001"]
            Right _ -> assertFailure "no error",
      testCase "root ADR 0547 I2: a filter the .emet has not is G03141; a .emet of [[filters]] that is missing is G03002" $ do
        withBook [("a.gm", "x\n")] [("f.emet", "@filter\npub k :: Blocks -> Blocks\nk bs = bs\n")] "[[filters]]\nfunction = \"f.emet\"\nfilter = \"nothing\"\nfiles = [\"a.gm\"]\n" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G03141"]
        withBook [("a.gm", "x\n")] [] "[[filters]]\nfunction = \"none.emet\"\nfilter = \"k\"\nfiles = [\"a.gm\"]\n" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["G03002"],
      testCase "a requirement of a .emet of [[filters]] not in [functions.requires] is E05104 in a build"
        $ withBook
          [("a.gm", "x\n")]
          [("f.emet", "import golem_host\n@filter\npub k :: Blocks -> <GolemFile> Blocks\nk bs = bs ++ block::paragraph (inline::text (file::read \"w.tsv\"))\n"), ("w.tsv", "w\n")]
          "[[filters]]\nfunction = \"f.emet\"\nfilter = \"k\"\nfiles = [\"a.gm\"]\n"
        $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E05104"],
      testCase "root ADR 0461 I1: a requirement of a .emet of @import not in [functions.requires] is E05104 in a build, and its call G02279" $
        withBook [("a.gm", imported "[book.w]\n")] [("functions/book.emet", "import golem_host\n@inline\npub w :: <GolemFile> Inlines\nw = inline::text (file::read \"w.tsv\")\n"), ("w.tsv", "w\n")] "" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= ["E05104", "G02279"],
      testCase "file::read of a file of [functions.requires] in a command" $
        withBook [("a.gm", imported "[book.w]\n")] [("functions/book.emet", "import golem_host\n@inline\npub w :: <GolemFile> Inlines\nw = inline::text (String.trim (file::read \"w.tsv\"))\n"), ("w.tsv", "語\n")] "[functions.requires]\nfile = [\"w.tsv\"]\n" $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= [["語"]],
      testCase "the .emet the project uses are watched with the files of @table" $
        withBook [("a.gm", imported "[book.tax-included 1]\n")] [("functions/book.emet", book)] "" $ \tmp -> do
          e <- evaluated tmp
          assertBool (show (evTableFiles e)) ("functions/book.emet" `elem` evTableFiles e),
      testCase "the diagnostics of a .emet point into it" $
        withBook [("a.gm", imported "[book.x]\n")] [("functions/book.emet", "@inline\npub f :: Nat -> Inlines\nf n = n\n")] "" $ \tmp -> do
          e <- evaluated tmp
          sort [siPath si | d <- evDiagnostics e, diagCode d == DiagnosticCode "emet/E02101", Just si <- [Map.lookup (spanFile (diagSpan d)) (evAssetSources e)]] @?= ["functions/book.emet"]
    ]
