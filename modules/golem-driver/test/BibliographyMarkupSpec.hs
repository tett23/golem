-- | The markup of the bibliography and of the citations in a project (root ADR 0790).
module BibliographyMarkupSpec (bibliographyMarkupTests) where

import Codec.Archive.Zip (findEntryByPath, fromEntry, toArchive)
import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Layout.Japanese (BoxKind (..), boxKind)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | An item of a journal with fields, and the markup of its fields when it has any.
item :: Text -> [(Text, Text)] -> [(Text, Text)] -> Text
item key fields markup =
  "{\"id\":" <> json key <> ",\"type\":\"book\"" <> T.concat ["," <> json k <> ":" <> json v | (k, v) <- fields] <> (if null markup then "" else "," <> custom markup) <> "}"

-- | An item of markup alone.
supplement :: Text -> [(Text, Text)] -> Text
supplement key markup = "{\"id\":" <> json key <> "," <> custom markup <> "}"

custom :: [(Text, Text)] -> Text
custom markup = "\"custom\":{\"golem\":{" <> T.intercalate "," [json k <> ":" <> json v | (k, v) <- markup] <> "}}"

json :: Text -> Text
json t = "\"" <> T.replace "\n" "\\n" (T.replace "\"" "\\\"" (T.replace "\\" "\\\\" t)) <> "\""

array :: [Text] -> BS.ByteString
array items = TE.encodeUtf8 ("[" <> T.intercalate "," items <> "]")

-- | The style that writes the title and the publisher in the marks, sorts by the title and styles the title.
declaration :: Text
declaration =
  T.unlines
    [ "[bibliography]",
      "style='custom'",
      "[bibliography.styles.custom]",
      "citation-mode='numeric'",
      "citation=['{number}', ' {title}']",
      "citation-delimiter=', '",
      "citation-prefix='('",
      "citation-suffix=')'",
      "citation-sort='written'",
      "sort=['title']",
      "hanging-indent='0pt'",
      "year-suffix=false",
      "page-range='full'",
      "range-delimiter='–'",
      "label='[{number}]'",
      "[bibliography.styles.custom.types.default]",
      "pieces=['『{title}』', '、{publisher}', '、{note}', '。']",
      "[bibliography.styles.custom.types.default.char-styles]",
      "title='strong'"
    ]

data Written = Written {wrDiagnostics :: [(Text, Text)], wrHtml :: Text, wrText :: Text, wrMarkdown :: Text, wrEpub :: Text}
  deriving stock (Eq, Show)

-- | The outputs of a source with the files of a bibliography, and the errors and warnings.
written :: Text -> Text -> [[Text]] -> IO Written
written = writtenWith "" []

-- | 'written' with lines of the manifest and more files.
writtenWith :: Text -> [(FilePath, BS.ByteString)] -> Text -> Text -> [[Text]] -> IO Written
writtenWith extra others style source files = withSystemTempDirectory "golem-0790" $ \tmp -> do
  let names = ["refs" <> show n <> ".json" | n <- [1 .. length files]]
      manifest = TE.encodeUtf8 ("bibliography = [" <> T.intercalate ", " (map (json . T.pack) names) <> "]\n") <> miniManifest <> "\n[targets.html]\n[targets.epub]\n[targets.text]\n[targets.markdown]\n" <> TE.encodeUtf8 extra
  writeProject tmp manifest (horizontalStyle <> "\n" <> TE.encodeUtf8 style) source (zip names (map array files) <> others)
  result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub, TargetText, TargetMarkdown]}
  let diagnostics = [(code, diagMessage d) | d <- brDiagnostics result, let DiagnosticCode code = diagCode d, isError d || diagSeverity d == Warning]
      unlessFailed output = if any isError (brDiagnostics result) then pure "" else output
      readOutput path = unlessFailed (TIO.readFile (tmp </> path))
  epub <- unlessFailed (maybe "" (TE.decodeUtf8 . BL.toStrict . fromEntry) . findEntryByPath "OEBPS/a.xhtml" . toArchive <$> BL.readFile (tmp </> "build/epub/book.epub"))
  Written diagnostics <$> readOutput "build/html/a.html" <*> readOutput "build/text/horizontal/a.txt" <*> readOutput "build/markdown/a.md" <*> pure epub

writtenCodes :: Written -> [Text]
writtenCodes = map fst . wrDiagnostics

both :: [(String, Text)]
both = [("default", ""), ("declared", declaration)]

cited :: Text
cited = "本文[cite a]。\n\n@bibliography\n"

wordFields :: [Text]
wordFields =
  ["title", "title-short", "original-title", "part-title", "reviewed-title", "volume-title", "volume-title-short", "event-title", "container-title", "container-title-short", "collection-title"]
    <> ["publisher", "publisher-place", "original-publisher", "original-publisher-place", "archive", "archive-place", "genre", "medium", "note"]

bibliographyMarkupTests :: [TestTree]
bibliographyMarkupTests =
  [ testCase "root ADR 0790 I1: keep bibliographies without markup" $
      forM_ both $ \(name, style) -> do
        let source = "本文[cite a prefix=\"参照 \"]と[cite b]。\n\n@bibliography\n"
            fieldsA = [("title", "論"), ("publisher", "社[注]")]
            plain extra = [["{\"id\":\"a\",\"type\":\"book\",\"title\":\"論\",\"publisher\":\"社[注]\"" <> extra <> "}", item "b" [("title", "別")] []]]
        base <- written style source [[item "a" fieldsA [], item "b" [("title", "別")] []]]
        writtenCodes base @?= []
        assertBool (name <> T.unpack (wrText base)) ("社[注]" `T.isInfixOf` wrText base)
        -- a custom that is not of Golem changes nothing
        forM_ [",\"custom\":{}", ",\"custom\":{\"golem\":{}}", ",\"custom\":{\"other\":{\"title\":\"[x\"}}", ",\"custom\":3"] $ \extra ->
          written style source (plain extra) >>= (@?= base),
    testCase "root ADR 0790 I2: keep brackets in standard fields" $
      forM_ wordFields $ \field -> do
        let style = T.replace "pieces=['『{title}』', '、{publisher}', '、{note}', '。']" ("pieces=['『{" <> field <> "}』']") (T.replace "citation=['{number}', ' {title}']" "citation=['{number}']" declaration)
            value = "[upright: SM]の] [注] \\[ [math: x"
        result <- written style cited [[item "a" [(field, value)] []]]
        writtenCodes result @?= []
        forM_ [wrText result, wrHtml result, wrEpub result] $ \output -> assertBool (T.unpack (field <> output)) (value `T.isInfixOf` output)
        assertBool (T.unpack (wrMarkdown result)) (T.concatMap (\c -> if c `elem` ("[]\\" :: String) then "\\" <> T.singleton c else T.singleton c) value `T.isInfixOf` wrMarkdown result),
    testCase "root ADR 0790 I3: keep order and plain text" $
      forM_ both $ \(_, style) -> do
        let source = "本文[cite c][cite a][cite b]。\n\n@bibliography\n"
            works marks = [[item key [("title", title), ("publisher", "社")] (marks title) | (key, title) <- [("a", "SMの店"), ("b", "Bの店"), ("c", "Cの店")]]]
        plain <- written style source (works (const []))
        marked <- written style source (works (\title -> [("title", "[upright: " <> T.dropEnd 2 title <> "][ruby みせ: の店]"), ("publisher", "[strong: 社]")]))
        writtenCodes plain @?= []
        writtenCodes marked @?= []
        wrText marked @?= wrText plain
        assertBool "the HTML has the markup" (wrHtml marked /= wrHtml plain && "<ruby>" `T.isInfixOf` wrHtml marked)
        -- without the elements of the markup, the characters are in the same order
        assertEqual "HTML" (characters (wrHtml plain)) (characters (T.replace "<rp>（</rp><rt>みせ</rt><rp>）</rp>" "" (wrHtml marked))),
    testCase "root ADR 0790 I4: fall back to the standard field" $
      forM_ both $ \(_, style) -> do
        let title standard markup = written style cited [[item "a" [("title", standard)] [("title", markup) | not (T.null markup)]]]
        same <- title "SM" "[upright: SM]"
        writtenCodes same @?= []
        assertBool (T.unpack (wrHtml same)) ("class=\"upright\"" `T.isInfixOf` wrHtml same)
        forM_ [("SM論", "[upright: SM]"), ("SM", "SMの"), ("SM", "[strong: ]"), ("SM", " ")] $ \(standard, markup) -> do
          plain <- title standard ""
          other <- title standard markup
          writtenCodes other @?= ["G03433"]
          other {wrDiagnostics = []} @?= plain
        -- what has no characters of its own is not compared
        forM_ [("A∩B", "[math: A \\cap B]", "<math"), ("空の語", "空の[hide: 語]", "空の"), ("前後", "前[fill]後", "前")] $ \(standard, markup, shown) -> do
          result <- title standard markup
          writtenCodes result @?= []
          assertBool (T.unpack (wrHtml result)) (shown `T.isInfixOf` wrHtml result)
          plain <- title standard ""
          wrText result @?= wrText plain
          assertBool "the markup is set" (wrHtml result /= wrHtml plain),
    testCase "root ADR 0790 I5: add markup from a supplement" $
      forM_ both $ \(_, style) -> do
        let fields = [("title", "SMの店"), ("publisher", "SM社")]
            title = ("title", "[upright: SM]の店")
            publisher = ("publisher", "[upright: SM]社")
        whole <- written style cited [[item "a" fields [title, publisher]]]
        writtenCodes whole @?= []
        forM_
          [ [[item "a" fields []], [supplement "a" [title, publisher]]],
            [[item "a" fields [], supplement "a" [title, publisher]]],
            -- one field at a time, and the later markup of a field
            [[item "a" fields [publisher]], [supplement "a" [("title", "[strong: SMの店]")], supplement "a" [title]]]
          ]
          $ \files -> written style cited files >>= (@?= whole)
        -- another item of the same id takes the place of the item with its markup
        plain <- written style cited [[item "a" fields []]]
        written style cited [[item "a" fields [title, publisher]], [item "a" fields []]] >>= (@?= plain)
        orphan <- written style cited [[supplement "a" [title], item "a" fields []]]
        wrDiagnostics orphan @?= [("G03434", "式を足す先の項目がありません: refs1.json（/0）: 前に id が a の項目を書きます")]
        -- a supplement of an item of a file that was not read is not told
        unread <- written style cited [[item "b" fields [], "{\"id\":\"a\",\"title\":\"\\u0001\"}"], [supplement "a" [title]]]
        writtenCodes unread @?= ["G02021", "G03108"],
    testCase "root ADR 0790 I6: check items that are not cited" $ do
      let wrong =
            [ ("G03431", [item "a" [("title", "SM")] [("title", "[upright: SM")]]),
              ("G03431", [item "a" [("title", "SM")] [("title", "[strong: SM[note: 注]]")]]),
              ("G03431", [item "a" [("title", "SM")] [("title", "[cite a]")]]),
              ("G03431", [item "a" [("title", "SM")] [("title", "[unknown: SM]")]]),
              ("G03431", [item "a" [("title", "SM")] [("title", "S\n\nM")]]),
              ("G03431", [item "a" [("title", "SM")] [("title", "# SM")]]),
              ("G03432", [item "a" [("title", "SM"), ("DOI", "10.1/a")] [("DOI", "10.1/a")]]),
              ("G03432", [item "a" [("title", "SM")] [("publisher", "社")]]),
              ("G03432", ["{\"id\":\"a\",\"title\":\"SM\",\"custom\":{\"golem\":{\"title\":3}}}"]),
              ("G03432", ["{\"id\":\"a\",\"title\":\"SM\",\"custom\":{\"golem\":\"SM\"}}"]),
              ("G03433", [item "a" [("title", "SM")] [("title", "[upright: MS]")]]),
              ("G03434", [supplement "z" [("title", "SM")], item "a" [("title", "SM")] []])
            ]
      forM_ wrong $ \(code, items) -> do
        inUse <- written "" cited [items]
        unused <- written "" "本文。\n\n@bibliography\n" [items]
        writtenCodes inUse @?= [code]
        wrDiagnostics unused @?= wrDiagnostics inUse
      -- the message has the file, the pointer, and the code and the message of the cause
      broken <- written "" "本文。\n" [[item "b" [("title", "論")] [], item "a" [("title", "SM")] [("title", "[tcy: [strong: SM]]")]]]
      wrDiagnostics broken @?= [("G03431", "参考文献の式を読めません: refs1.json（/1/custom/golem/title）: G02040 縦中横の中身は地の文に限ります")],
    testCase "root ADR 0790 I7: keep plain prefixes and suffixes" $ do
      let files = [[item "a" [("title", "論")] []]]
          mark source = do
            result <- written "" (source <> "\n\n@bibliography\n") files
            writtenCodes result @?= []
            pure (T.takeWhile (/= '。') (wrText result))
      forM_ [("prefix=\"see \"", "[see 1]"), ("prefix=\"\"", "[1]"), ("prefix=see suffix=\" ff.\"", "[see1 ff.]"), ("suffix=\"。\"", "[1"), ("prefix=\"“a”  \"", "[“a”  1]")] $ \(args, expected) ->
        mark ("[cite a " <> args <> "]。") >>= (@?= expected)
      -- the same characters with markup
      forM_ [("prefix=\"[strong: see] \"", "[see 1]"), ("prefix=[strong: see]", "[see1]"), ("suffix=\" \\[ff\\]\"", "[1 [ff]]")] $ \(args, expected) ->
        mark ("[cite a " <> args <> "]。") >>= (@?= expected),
    testCase "root ADR 0790 A1, A2: S and M stand each on its own in the entries, the marks and the prefixes" $ do
      let uprightBoxes style source = do
            (_, layout) <- layoutMiniWith ("bibliography = [\"refs.json\"]\n" <> miniManifest) (pdfStyle <> "\n" <> TE.encodeUtf8 style) source [("refs.json", array [item "a" [("title", "技術：SMの論")] [("title", "技術：[upright: SM]の論")]])] >>= either (assertFailure . show) pure
            pure [bcText c | sl <- Map.elems (plLines layout), Box _ c <- lineItems (slLine sl), boxKind c == KindUpright]
      uprightBoxes "" cited >>= (@?= ["S", "M"])
      uprightBoxes declaration cited >>= (@?= ["S", "M", "S", "M"])
      uprightBoxes "" "本文[cite a prefix=\"[upright: AB]の \" suffix=[upright: CD]]。\n" >>= (@?= ["A", "B", "C", "D"]),
    testCase "root ADR 0790 A2: the markup of a field is in the character style of the field in every output" $ do
      result <- written declaration "本文[cite a suffix=\"の[strong: 店]\"]。\n\n@bibliography\n" [[item "a" [("title", "SM論")] [("title", "[upright: SM][ruby ろん: 論]")]]]
      writtenCodes result @?= []
      forM_ [wrHtml result, wrEpub result] $ \html -> do
        let marks = T.breakOnAll "<span class=\"upright\">SM</span><ruby" html
        length marks @?= 2
        assertBool (T.unpack html) (any (T.isSuffixOf "class=\"cs-strong\">" . fst) marks)
      T.count "SM<ruby>論" (wrMarkdown result) @?= 2
      assertBool (T.unpack (wrMarkdown result)) ("の**店**" `T.isInfixOf` wrMarkdown result)
      T.count "SM論" (wrText result) @?= 2,
    testCase "root ADR 0790: the styles of the body and the filters do not reach the markup" $ do
      let style = "[paragraph-styles.body]\nregex-styles = [{ pattern = '[A-Z]+', style = 'strong' }]\n"
          filterOf = "[[filters]]\nfunction = \"f.emet\"\nfilter = \"file\"\nfiles = [\"a.gm\"]\n"
          function = TE.encodeUtf8 (T.unlines ["@filter(\"file\")", "pub file :: Blocks -> Blocks", "file bs = bs ++ [ Paragraph Nothing [ Text \"ファイル\" ] ]"])
      result <- writtenWith filterOf [("f.emet", function)] style "本文のABと[cite a prefix=\"[strong: 参] \"]。\n\n@bibliography\n" [[item "a" [("title", "SM論")] [("title", "SM[ruby ろん: 論]")]]]
      writtenCodes result @?= []
      -- they reach the body, whose citation keeps the markup of its prefix
      forM_ ["本文の<strong>AB</strong>と", "<strong>参</strong> ", "ファイル", "『SM<ruby"] $ \part ->
        assertBool (T.unpack (part <> "\n" <> wrHtml result)) (part `T.isInfixOf` wrHtml result),
    testCase "root ADR 0790: a URL that touches a field with markup is not cut out of it" $ do
      let linked markup = wrHtml <$> written (declaration <> "\n") cited [[item "a" [("title", "論"), ("note", "http://example.com/SM")] [("note", markup) | not (T.null markup)]]]
      plain <- linked ""
      marked <- linked "http://example.com/[strong: SM]"
      assertBool (T.unpack plain) ("href=\"http://example.com/SM\"" `T.isInfixOf` plain)
      assertBool (T.unpack marked) (not ("href=\"http://example.com" `T.isInfixOf` marked))
      sort (T.unpack (characters plain)) @?= sort (T.unpack (characters marked))
  ]
  where
    -- the text of a page without its elements
    characters html = T.concat [T.drop 1 (T.dropWhile (/= '>') piece) | piece <- T.splitOn "<" (snd (T.breakOn "<main" html))]
