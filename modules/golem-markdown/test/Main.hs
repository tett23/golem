module Main (main) where

import Control.Monad (forM_, replicateM, unless)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isDigit)
import Data.List (sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Golem.Assemble
import Golem.Doc.IR
import Golem.Markdown
import Golem.Markdown.Convert (ByteSpan (..), ConversionWarning (..), Dialect (..), MarkdownDialect (..), conversionSummary, importManuscript)
import Golem.Markdown.Import (convertMarkdown)
import Golem.Markdown.Inline (normalizeLabel)
import Golem.Markdown.Parse (parseLinkDestinations, parseMarkdown)
import Golem.Markdown.Tree (DestinationSpan (..))
import Golem.Markdown.Tree qualified as P
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Severity (..), diagnostic)
import Golem.Syntax.Position (LineCol (..), mkLineIndex, offsetToLineCol)
import Golem.Syntax.Span
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Html (renderHtml)
import LatexImportSpec (Fuzzing, fuzzingFromEnvironment, latexImportTests)
import SpecExamples
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

main :: IO ()
main = do
  enterPackageDirectory
  checkDestinations
  commonMark <- readExamples . decodeUtf8 <$> BS.readFile "test/commonmark/spec.txt"
  gfm <- readExamples . decodeUtf8 <$> BS.readFile "test/commonmark/gfm-extensions.txt"
  fuzzing <- fuzzingFromEnvironment
  defaultMain (tests fuzzing commonMark gfm)

-- | The converted source, or the diagnostics as a source no test expects.
latex, zenn :: Text -> Text
latex = converted Latex
zenn = converted (Markdown Zenn)

converted :: Dialect -> Text -> Text
converted dialect src = case importManuscript dialect [] "main.tex" (FileId 0) (encodeUtf8 src) of
  (Just out, _, _) -> decodeUtf8 out
  (Nothing, _, ds) -> T.pack (show ds)

-- | The formulas in the paragraphs, in the slots too.
formulas :: [A.Located A.Block] -> [Text]
formulas = foldParagraphs (\case A.MathInline tex -> [tex]; _ -> [])

texts :: [A.Located A.Block] -> [Text]
texts = foldParagraphs (\case A.Text t -> [t]; A.Escaped t -> [T.singleton t]; _ -> [])

foldParagraphs :: (A.Inline -> [Text]) -> [A.Located A.Block] -> [Text]
foldParagraphs f blocks = concat [concatMap inline is | A.Located _ (A.Paragraph is) <- blocks]
  where
    inline (A.Located _ i) = case i of
      A.Command _ _ slots -> concatMap (concatMap inline) slots
      _ -> f i

{- | The marks of a source that an import could not convert, each with its
value and where it was (root ADR 0834).
-}
marksOf :: [A.Located A.Block] -> [(Text, Text)]
marksOf = concatMap (block . A.locValue)
  where
    block = \case
      A.Paragraph is -> inlines is
      A.Heading _ is -> inlines is
      A.BulletList items -> marksOf (concat items)
      A.OrderedList items -> marksOf (concat items)
      A.Table _ hdr rows -> concatMap inlines (hdr <> concat rows)
      A.BlockCommand _ _ caption body -> maybe [] (inlines . A.locValue) caption <> marksOf body
      A.Attributed commands target -> case [args | A.Located _ (A.BlockCommand (A.Located _ "unconverted") args _ _) <- commands] of
        args : _ | Just (A.Located _ (A.CodeBlock _ _ ls)) <- target -> [(T.intercalate "\n" (map A.locValue ls), source args)]
        _ -> marksOf commands <> marksOf (maybe [] pure target)
      A.Fenced _ body -> marksOf body
      _ -> []
    inlines = concatMap (inline . A.locValue)
    inline = \case
      A.Command (A.Located _ "unconverted") args _ -> [(value, source args) | A.Located _ (A.Positional (A.StringLit value)) <- args]
      A.Command _ _ slots -> concatMap inlines slots
      _ -> []
    source args = T.concat [v | A.Located _ (A.Keyword (A.Located _ "source") (A.StringLit v)) <- args]

{- | The marks read back from the conversion, and those its warnings of G10100
and G10102 say, in order: the source of each range, and where it is. A line of
three backquotes in a fence has a space before it (root ADR 0834 I1).
-}
readMarks :: Dialect -> Text -> ([(Text, Text)], [(Text, Text)])
readMarks dialect src = (sort (map (first guarded) (marksOf (A.fileBlocks file))), sort [(guarded (slice (cwSource w)), place (cwSource w)) | w <- ws, cwCode w `elem` ["G10100", "G10102"]])
  where
    bytes = encodeUtf8 src
    (out, ws, _) = importManuscript dialect [] "main.tex" (FileId 0) bytes
    (file, _, _) = parseAst (FileId 0) (maybe "" decodeUtf8 out)
    slice (ByteSpan s e) = T.replace "\r" "\n" (T.replace "\r\n" "\n" (decodeUtf8 (BS.take (e - s) (BS.drop s bytes))))
    place at = let LineCol l c = offsetToLineCol (mkLineIndex src) (byteSpanStart at) in "main.tex:" <> T.pack (show (l + 1)) <> ":" <> T.pack (show (c + 1))
    guarded = T.intercalate "\n" . map (\l -> if "```" `T.isPrefixOf` l then " " <> l else l) . T.lines . (<> "\n")

-- | The inputs of the table of root ADR 0834, each with the marks it has.
unconvertedInputs :: [(Text, Int)]
unconvertedInputs =
  [ ("", 0),
    ("\\foo", 1),
    ("\\foo{甲}\n", 1),
    ("\\section{方法\\foo{甲}}\n", 1),
    ("\\emph{前\\foo{乙}後}\n", 1),
    ("文\\footnote{前\\foo{乙}後}。\n", 1),
    ("文\\footnote{\\foo{乙}}。\n", 1),
    ("\\begin{tabular}{ll}甲 & \\foo{a|b]\n\"c\"}\\\\乙 & \\bar\\end{tabular}\n", 2),
    ("\\begin{itemize}\\item \\foo{甲\n乙}\\item 前\\foo{甲\n\n乙}後\\end{itemize}\n", 2),
    ("\\begin{description}\\item[甲\\foo] 乙\\end{description}\n", 1),
    ("\\foo{甲}で始まる文。\n", 1),
    ("途中に\\foo{甲}がある文。\n", 1),
    ("終わりは\\foo{甲}\n", 1),
    ("a \\foo{\"甲\" \\\\ \\\"o\n```\n%% 乙} b\n", 1),
    ("\\begin{lemma}\r\n```\r\n\"甲\" \\alpha\r\n\r\n\\end{lemma}\r\n", 1),
    ("前\\foo{甲\r\n乙}後\r\n", 1),
    ("\\begin{document}\n文。\n\\end{document}\n\n  \n", 0),
    ("\\begin{document}\n文。\n\\end{document}\nあとがき\n", 1),
    ("\\documentclass{article}\n\\usepackage{a,b}\n\\begin{document}\n文。\n\\end{document}\n", 0),
    ("\\begin{theorem}\\label{a}甲\\end{theorem}\n\n定理\\ref{a}。\n", 2),
    ("\\fig{a.pdf}{fig:a}\n\n図\\ref{fig:a}。\n", 2),
    ("文。\n\n\\begin{lemma}\n甲\n\n乙 \\bar\n", 1),
    ("\\foo{甲}\\foo{甲}\n", 2),
    ("前{\\bf 甲}後\n", 1),
    ("前{後\n\n次}\n", 1),
    ("前{後\n", 1),
    ("前}後\n", 1),
    ("\\研究室{甲}です\n", 1),
    ("\\begin{定理}甲\\end{定理}\n", 1),
    ("\\", 1),
    ("\\verb|\\foo{| と \\\\[2pt] と \\\"{o}\n", 2),
    ("\\begin{itemize}\\setlength{\\itemsep}{0pt}\\item 甲\\end{itemize}\n\n次。\n", 1),
    ("\\emph{\\includegraphics{a.pdf}}\n", 1)
  ]

-- | A manuscript of LaTeX made of parts that open, close and break its constructs.
genTex :: Gen Text
genTex =
  T.concat
    <$> Gen.list
      (Range.linear 0 14)
      ( Gen.element
          [ "甲乙。",
            "a b",
            " ",
            "\n",
            "\r\n",
            "\n\n",
            "\\foo",
            "\\foo{甲|\"]\\\\}",
            "\\foo[a]{b\n```\nc}",
            "\\foo{a\r\n\r\nb}",
            "\\研究室{甲}",
            "\\emph{",
            "\\footnote{",
            "\\section{",
            "\\begin{x}",
            "\\end{x}",
            "\\begin{itemize}",
            "\\item ",
            "\\end{itemize}",
            "\\begin{tabular}{l|p{3cm}}",
            " & ",
            "\\\\",
            "\\end{tabular}",
            "\\begin{document}",
            "\\end{document}",
            "\\label{a}",
            "\\ref{a}",
            "\\",
            "{",
            "}",
            "]",
            "$",
            "%%",
            "\"",
            "\x3000"
          ]
      )

-- | The TeX with one spelling for each square bracket, without its spaces.
sameBrackets :: Text -> Text
sameBrackets = T.replace "\\lbrack" "[" . T.replace "\\rbrack" "]" . T.filter (/= ' ')

-- | The square brackets of the text around a formula.
sameText :: Text -> Text
sameText = T.filter (`elem` ("[]" :: String))

config :: MarkdownConfig
config = MarkdownConfig "ja" False False Map.empty T.unpack

-- | A book of files at the paths, each of its blocks at offsets 0, 1, ...
bookOf :: [(FilePath, [BlockBody])] -> (FileTable, Book)
bookOf files =
  let (ft, docs) = foldl add (emptyFileTable, []) files
      add (t, ds) (path, bodies) =
        let (fid, t') = registerFile path t
         in (t', ds <> [Document fid [Block (mkSpan fid i (i + 1)) Nothing Nothing b | (i, b) <- zip [0 ..] bodies]])
   in ( ft,
        Book
          { bookDocs = docs,
            bookHeadings = Map.empty,
            bookAnchors = Map.empty,
            bookFigures = Map.empty,
            bookListings = Map.empty,
            bookTables = Map.empty,
            bookToc = [],
            bookTocDepth = Nothing,
            bookIndexes = [],
            bookBibliographies = [],
            bookBibliographyEntries = Map.empty,
            bookBibliographyMarkup = [],
            bookFrameMarkup = Map.empty,
            bookBibliographyLabels = Map.empty,
            bookBibliographyHangingIndent = Nothing,
            bookCitationPieces = Map.empty,
            bookNoteCitationPieces = Map.empty,
            bookCiteMarks = Map.empty,
            bookLabels = Map.empty,
            bookReferenced = Set.empty,
            bookUnnamedPages = [],
            bookChapterOf = [],
            bookChannels = [],
            bookChannelDecls = Map.empty,
            bookTitleSeparators = Map.empty,
            bookTitleFormats = Map.empty,
            bookImages = Map.empty,
            bookDrawings = Map.empty,
            bookLinePictures = Map.empty,
            bookNumbering = Nothing,
            bookSeparators = Map.empty,
            bookTheoremNameStyles = Map.empty
          }
      )

render :: [(FilePath, [BlockBody])] -> [(FilePath, Text)]
render files = let (ft, book) = bookOf files in renderMarkdown config ft book

-- | The Markdown of one file of the blocks.
one :: [BlockBody] -> Text
one bodies = case render [("a.gm", bodies)] of
  [(_, t)] -> t
  other -> error ("not one file: " <> show other)

sp :: SrcSpan
sp = mkSpan (FileId 0) 0 1

txt :: Text -> Inline
txt = Text sp

para :: [Inline] -> BlockBody
para = Paragraph Nothing

-- | The characters of the boundary table (root ADR 0606).
boundaryChars :: String
boundaryChars = "*_[<`\\|$"

-- | Starts of a line that are blocks in Markdown (root ADR 0606).
lineStarts :: [Text]
lineStarts = ["#", "# ", "-", "- ", "1.", "1. ", "1)", ">", "+ ", "* ", "=", "===", "---", "    ", "\t", "```", "~~~", "| a |", "<div>", "[^1]: ", "2. "]

genText :: Gen Text
genText = do
  start <- Gen.element ("" : lineStarts)
  xs <- Gen.list (Range.linear 0 20) genChar
  mixed <- Gen.shuffle (xs <> boundaryChars)
  end <- Gen.element ["", " ", "  ", "\\", "#", " #"]
  pure (start <> T.pack mixed <> end)
  where
    genChar =
      Gen.frequency
        [ (4, Gen.element ("\\`*_{}[]()<>#+-.!|~&=:;'\"^/0123456789 \t" :: String)),
          (3, Gen.alphaNum),
          (2, Gen.element ("あ漢字ルビ　「」、。（）" :: String)),
          (1, Gen.filter (\c -> c >= ' ' && c /= '\DEL') Gen.unicode)
        ]

-- | A code line: text without a line break.
genCode :: Gen Text
genCode = do
  xs <- Gen.list (Range.linear 0 12) (Gen.element ("`~ \tab*_<>\\|#-" :: String))
  fence <- Gen.element ["", "```", "````", "~~~"]
  pure (fence <> T.pack xs)

-- | The blocks with every offset at 0, to compare the shape of a tree.
unpos :: [P.Block] -> [P.Block]
unpos = map block
  where
    block = \case
      P.Paragraph _ is -> P.Paragraph 0 (map inl is)
      P.Heading _ n is -> P.Heading 0 n (map inl is)
      P.ThematicBreak _ -> P.ThematicBreak 0
      P.CodeBlock _ info ls -> P.CodeBlock 0 info [(0, l) | (_, l) <- ls]
      P.HtmlBlock _ ls -> P.HtmlBlock 0 [(0, l) | (_, l) <- ls]
      P.BlockQuote _ bs -> P.BlockQuote 0 (map block bs)
      P.List _ k t items -> P.List 0 k t [P.Item 0 task (map block bs) | P.Item _ task bs <- items]
      P.Table _ as h rs -> P.Table 0 as (map (map inl) h) (map (map (map inl)) rs)
      P.FootnoteDef _ l bs -> P.FootnoteDef 0 l (map block bs)
    inl = \case
      P.Emph is -> P.Emph (map inl is)
      P.Strong is -> P.Strong (map inl is)
      P.Strikethrough _ is -> P.Strikethrough 0 (map inl is)
      P.Link u t is -> P.Link u t (map inl is)
      P.Image _ u t is -> P.Image 0 u t (map inl is)
      P.RawHtml _ t -> P.RawHtml 0 t
      P.FootnoteRef _ l -> P.FootnoteRef 0 l
      i -> i

-- | The text of inlines that are all text.
plainOf :: [P.Inline] -> Maybe Text
plainOf = fmap T.concat . traverse (\case P.Str t -> Just t; _ -> Nothing)

paragraphText :: [P.Block] -> Maybe Text
paragraphText = \case
  [P.Paragraph _ is] -> plainOf is
  _ -> Nothing

codeOf :: [P.Block] -> Maybe (Maybe Text, [Text])
codeOf = \case
  [P.CodeBlock _ info ls] -> Just (info, map snd ls)
  _ -> Nothing

-- | The Golem source of Markdown text and the codes of its diagnostics.
convert :: Text -> (Text, [Text])
convert md = let (out, ds) = convertMarkdown (FileId 0) md in (out, codesOf ds)

-- | The Golem source of the bytes of a GFM file and its diagnostics.
importGfm :: BS.ByteString -> (Maybe Text, [Diagnostic])
importGfm bytes = let (out, _, ds) = importManuscript (Markdown Gfm) [] "main.md" (FileId 0) bytes in (fmap decodeUtf8 out, ds)

codesOf :: [Diagnostic] -> [Text]
codesOf ds = [c | Diagnostic {diagCode = DiagnosticCode c} <- ds]

-- | Lines of Markdown: block starts and the characters that are syntax.
genMarkdown :: Gen Text
genMarkdown = T.unlines <$> Gen.list (Range.linear 0 12) line
  where
    line = do
      start <- Gen.element ["", "", "# ", "## ", "- ", "+ ", "* ", "1. ", "3) ", "> ", "> > ", "    ", "  ", "```", "````", "~~~", "---", "===", "| a | b |", "| --- | :-: |", "[^1]: ", "[^2]: ", "<div>", "- [ ] ", "- [x] "]
      xs <- Gen.list (Range.linear 0 16) piece
      pure (start <> T.concat xs)
    piece =
      Gen.frequency
        [ (6, T.singleton <$> Gen.element ("*_`~[]()<>!\\#+-.|&;:%\"' \tabc" :: String)),
          (3, T.singleton <$> Gen.element ("あ漢字ルビ「」、。" :: String)),
          (2, Gen.element ["**a**", "*b*", "`c`", "~~d~~", "[e](f)", "![g](h.png)", "<i>", "&amp;", "&#x41;", "[^1]", "[^2]", "<https://example.com>", "www.example.com", "<ruby>親<rt>おや</rt></ruby>", "  ", "%%"])
        ]

{- | The inputs of the boundary table of root ADR 0607: the Markdown, the
Golem source, and the codes of the diagnostics.
-}
boundaries :: [(String, Text, Text, [Text])]
boundaries =
  [ ("an empty input", "", "", []),
    ("one paragraph", "本文\n", "本文\n", []),
    ("a soft break between Latin letters", "a\nb\n", "a b\n", []),
    ("a soft break between kana", "あ\nい\n", "あい\n", []),
    ("an escaped number sign", "\\# a\n", "\\# a\n", []),
    ("strong emphasis with [ ] \\ %% |", "**a[b]c\\\\d%%e|f**\n", "[strong: a\\[b\\]c\\\\d\\%%e\\|f]\n", []),
    ("a line of --- that is not a setext underline", "\\---\n", "\\---\n", []),
    ("a line of --- after a hard break", "a\\\n\\---\n", "a\\\n\\---\n", []),
    ("two paragraphs and a code block in an item", "- a\n\n  b\n\n  ```\n  c\n  ```\n", "- a\n\n  b\n\n  ```\n  c\n  ```\n", []),
    ("an ordered list from 3", "3. a\n4. b\n", "@number 3\n+ a\n+ b\n", []),
    ("a line of ``` in a block of ````", "````\n```\nx\n````\n", "```\n ```\nx\n```\n", ["G10007"]),
    ("percent signs of two inlines in a paragraph", "100% ~%~%\n", "100% \\%%\n", ["G10002"]),
    ("percent signs of two inlines in a heading", "# ~%~%\n", "# \\%%\n", ["G10002"]),
    ("percent signs of two inlines in a cell", "| ~%~% |\n| --- |\n", "| \\%% |\n|---|\n", ["G10002"]),
    ("percent signs of two inlines in a slot", "**~%~%** `%`%\n", "[strong: \\%%] [code: %]%\n", ["G10002"]),
    ("three percent signs of two inlines", "~%%~%\n", "\\%\\%%\n", ["G10002"]),
    ("two strikethroughs", "~~a~~ ~~b~~\n", "a b\n", ["G10002", "G10002"]),
    ("a footnote with two references", "a[^1] b[^1]\n\n[^1]: n\n", "a[note fn-1] b\n\n@note fn-1\n  n\n", ["G10010"]),
    ("a footnote that is not referenced", "a\n\n[^1]: n\n", "a\n", ["G10009"]),
    ("ruby with rp", "<ruby>漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby>\n", "[ruby かんじ: 漢字]\n", [])
  ]

{- | The inputs of the boundary table of root ADR 0854: the Markdown, the
Golem source, and the codes of the diagnostics.
-}
noteBoundaries :: [(String, Text, Text, [Text])]
noteBoundaries =
  [ ("no footnote", "a\n", "a\n", []),
    ("one footnote [^1]", "a[^1]\n\n[^1]: n\n", "a[note fn-1]\n\n@note fn-1\n  n\n", []),
    ("the definitions of [^2] and [^1] in this order", "a[^1] b[^2]\n\n[^2]: n\n\n[^1]: m\n", "a[note fn-1] b[note fn-2]\n\n@note fn-2\n  n\n\n@note fn-1\n  m\n", []),
    ("[^Note] and [^note]", "a[^Note] b[^note]\n\n[^note]: n\n", "a[note fn-note] b\n\n@note fn-note\n  n\n", ["G10010"]),
    ("a label that is not ASCII", "a[^注]\n\n[^注]: n\n", "a[note fnx-e6b3a8]\n\n@note fnx-e6b3a8\n  n\n", []),
    ("a label that looks like the bytes of another", "a[^注] b[^x-e6b3a8]\n\n[^注]: n\n\n[^x-e6b3a8]: m\n", "a[note fnx-e6b3a8] b[note fn-x-e6b3a8]\n\n@note fnx-e6b3a8\n  n\n\n@note fn-x-e6b3a8\n  m\n", []),
    ("[^a.b] and [^a-b]", "a[^a.b] b[^a-b]\n\n[^a.b]: n\n\n[^a-b]: m\n", "a[note fnx-612e62] b[note fn-a-b]\n\n@note fnx-612e62\n  n\n\n@note fn-a-b\n  m\n", []),
    ("a byte below 16", "a[^\x01]\n\n[^\x01]: n\n", "a[note fnx-01]\n\n@note fnx-01\n  n\n", [])
  ]

{- | Labels of footnotes that are different after normalization: letters,
digits, signs, and labels that look like the names made from others.
-}
genLabels :: Gen [Text]
genLabels = Map.elems . Map.fromList . map (\l -> (normalizeLabel l, l)) <$> Gen.list (Range.constant 1 6) text
  where
    text =
      Gen.frequency
        [ (4, T.pack <$> Gen.list (Range.linear 1 4) (Gen.element ("ab12-_" :: String))),
          (4, T.pack <$> Gen.list (Range.linear 1 4) (Gen.element ("abAB1-_.:#注脚éß" :: String))),
          (1, Gen.element ["x-e6b3a8", "fnx-e6b3a8", "e6b3a8", "注", "x-2e", ".", "fn-1", "1"])
        ]

-- | Markdown with a paragraph for each reference and a definition for each label.
withNotes :: [Text] -> [Text] -> Text
withNotes refs defs = T.intercalate "\n\n" (["本文[^" <> l <> "]。" | l <- refs] <> ["[^" <> l <> "]: 注" | l <- defs]) <> "\n"

-- | The names of the footnotes of a source, in the order of their definitions.
noteNames :: Text -> [Text]
noteNames src = [name | l <- T.lines src, Just name <- [T.stripPrefix "@note " l]]

-- | The source with each footnote named by the number of its definition.
numberedNotes :: Text -> Text
numberedNotes src = foldl number src (zip [1 :: Int ..] (noteNames src))
  where
    number t (k, name) =
      T.replace ("@note " <> name <> "\n") ("@note #" <> T.pack (show k) <> "\n") (T.replace ("[note " <> name <> "]") ("[note #" <> T.pack (show k) <> "]") t)

-- | Elements that are changed or dropped, with the codes they give.
changed :: [(String, Text, [Text])]
changed =
  [ ("an image in a paragraph", "a ![b](c.png)\n", ["G10003"]),
    ("two inline HTML tags", "a <b>c</b>\n", ["G10004", "G10004"]),
    ("an HTML block", "<div>\na\n</div>\n", ["G10004"]),
    ("a heading in a quote", "> # h\n", ["G10005"]),
    ("a nested quote", "> > a\n", ["G10006"]),
    ("a heading in a footnote", "a[^1]\n\n[^1]: n\n\n    # h\n", ["G10008"]),
    ("two lines of ``` in one code block", "````\n```\n```\n````\n", ["G10007", "G10007"]),
    ("two unreferenced footnotes", "a\n\n[^1]: n\n[^2]: m\n", ["G10009", "G10009"]),
    ("three references to one footnote", "a[^1][^1][^1]\n\n[^1]: n\n", ["G10010", "G10010"]),
    ("an image alone in a quote", "> ![a](b.png)\n", ["G10003"]),
    ("an image alone in a footnote", "a[^1]\n\n[^1]: ![x](y.png)\n", ["G10003"])
  ]

-- | Elements that are kept, with no diagnostics.
kept :: [(String, Text)]
kept =
  [ ("headings", "# a\n\nb\n=\n"),
    ("emphasis, strong emphasis and code", "*a* **b** `c`\n"),
    ("links and autolinks", "[a](https://example.com/ \"t\") <https://example.com> www.example.com\n"),
    ("a lone image", "![a](b.png)\n"),
    ("lists and tasks", "- a\n- [ ] b\n\n1. c\n2. [x] d\n"),
    ("a table", "| a | b |\n| :- | -: |\n| c | d |\n"),
    ("code blocks", "```hs\nx\n```\n\n    y\n"),
    ("a thematic break and a quote", "---\n\n> a\n"),
    ("a footnote", "a[^1]\n\n[^1]: n\n"),
    ("entities", "&amp; &#x41; &copy;\n")
  ]

specTest :: Text -> Example -> TestTree
specTest file ex =
  testCase ("root ADR 0607 I4: " <> T.unpack file <> " example " <> show (exNumber ex) <> " (" <> T.unpack (exSection ex) <> ")") $
    renderHtml (parseMarkdown (exMarkdown ex)) @?= expected
  where
    expected
      | file == "spec.txt", Just html <- lookup (exNumber ex) withExtensions = html
      | otherwise = exHtml ex

{- | The CommonMark examples that the extended autolinks of GFM change: the
HTML of cmark-gfm with the autolink extension, in place of that of the
CommonMark specification.
-}
withExtensions :: [(Int, Text)]
withExtensions =
  [ (602, "<p>&lt;<a href=\"https://foo.bar/baz\">https://foo.bar/baz</a> bim&gt;</p>\n"),
    (606, "<p>&lt;<a href=\"mailto:foo+@bar.example.com\">foo+@bar.example.com</a>&gt;</p>\n"),
    (608, "<p>&lt; <a href=\"https://foo.bar\">https://foo.bar</a> &gt;</p>\n"),
    (611, "<p><a href=\"https://example.com\">https://example.com</a></p>\n"),
    (612, "<p><a href=\"mailto:foo@bar.example.com\">foo@bar.example.com</a></p>\n")
  ]

-- | The blocks with every list tight, for a reader that does not tell them apart.
tightened :: [P.Block] -> [P.Block]
tightened = map block
  where
    block = \case
      P.List o k _ items -> P.List o k True [P.Item io t (tightened bs) | P.Item io t bs <- items]
      P.BlockQuote o bs -> P.BlockQuote o (tightened bs)
      b -> b

tests :: Fuzzing -> [Example] -> [Example] -> TestTree
tests fuzzing commonMark gfm =
  testGroup
    "golem-markdown"
    [ latexImportTests fuzzing,
      testCase "root ADR 0850 I4: a table of contents set by hand is the list of a @toc without a body of its depth" $
        forM_ [1 .. 3] $ \depth -> do
          let at = mkSpan (FileId 0) 0 1
              entry l t = TocEntry l Nothing [Text at t] t (FileId 0) at
              rendered b = let (ft, book) = bookOf [("a.gm", [b])] in map snd (renderMarkdown config ft book {bookToc = [entry 1 "章", entry 2 "節", entry 3 "項"]})
          rendered (TocBlock depth (Block at Nothing Nothing (Paragraph Nothing [Text at "手で組んだ目次"]) :| [])) @?= rendered (ChannelOutput (TocOutput depth))
          map (length . T.lines) (rendered (ChannelOutput (TocOutput depth))) @?= [depth],
      testCase "root ADR 0606 I2: the files of a book of 0, 1 and 2 files" $ do
        map fst (render []) @?= []
        map fst (render [("a.gm", [])]) @?= ["a.md"]
        map fst (render [("a.gm", []), ("chapters/02.gm", [])]) @?= ["a.md", "chapters/02.md"],
      testCase "root ADR 0606 I2: an empty source file is an empty Markdown file" $
        render [("a.gm", [])] @?= [("a.md", "")],
      testCase "root ADR 0606 I2, I4: one paragraph is its line and a newline" $ do
        one [para [txt "本文"]] @?= "本文\n"
        unpos (parseMarkdown (one [para [txt "本文"]])) @?= [P.Paragraph 0 [P.Str "本文"]],
      testCase "root ADR 0606 I3, I4: a paragraph that starts as a block stays a paragraph" $
        mapM_
          (\t -> paragraphText (parseMarkdown (one [para [txt t]])) @?= Just t)
          ["# 見出し", "- 項目", "1. 項目", "> 引用", "1) 項目", "===", "    字下げ", "| a | b |", "```", "* * *"],
      testProperty "root ADR 0606 I3, I4: text read back as a paragraph, a heading, an item and a cell is the same text" $ property $ do
        t <- forAll genText
        paragraphText (parseMarkdown (one [para [txt t]])) === Just t
        case parseMarkdown (one [Heading 1 noHeadingAttrs [txt t]]) of
          [P.Heading _ 1 is] -> plainOf is === Just t
          other -> annotateShow other >> failure
        case parseMarkdown (one [BulletList [ListItem Nothing [Block sp Nothing Nothing (para [txt t])]]]) of
          [P.List _ (P.Bullet _) _ [P.Item _ Nothing [P.Paragraph _ is]]] -> plainOf is === Just t
          other -> annotateShow other >> failure
        case parseMarkdown (one [TableBlock (plainTable [AlignLeft, AlignLeft] [[txt "h"], [txt "i"]] [[[txt t], [txt "x"]]])]) of
          [P.Table _ _ [_, _] [[cell, _]]] -> plainOf cell === Just t
          other -> annotateShow other >> failure,
      testCase "root ADR 0606 I3, I4: a heading that ends in U+3000 keeps it" $
        case parseMarkdown (one [Heading 1 noHeadingAttrs [txt "a\x3000"]]) of
          [P.Heading _ 1 is] -> plainOf is @?= Just "a\x3000"
          other -> assertFailure (show other),
      testCase "root ADR 0636: a joined cell is an empty cell of the GFM table, a line break in a cell br" $
        T.lines (one [TableBlock (plainTable [AlignLeft, AlignLeft] [[txt "h"], [JoinLeft sp]] [[[txt "a", LineBreak sp, txt "b"], [txt "x"]], [[JoinUp sp], [txt "y"]]])])
          @?= ["| h |  |", "| :--- | :--- |", "| a<br>b | x |", "|  | y |"],
      testCase "root ADR 0606 I3, I4: a cell with a pipe is not split" $
        case parseMarkdown (one [TableBlock (plainTable [AlignLeft] [[txt "h"]] [[[txt "a|b"]]])]) of
          [P.Table _ _ [_] [[cell]]] -> plainOf cell @?= Just "a|b"
          other -> assertFailure (show other),
      testCase "root ADR 0606 I6: a code block with three backticks has a fence of four, and its content back" $ do
        let code = CodeBlock (Code (Just "hs") Nothing Nothing Nothing Nothing False [CodeLine "```" Nothing Nothing False [] Nothing, CodeLine "x" Nothing Nothing False [] Nothing] False)
        T.lines (one [code]) @?= ["````hs", "```", "x", "````"]
        codeOf (parseMarkdown (one [code])) @?= Just (Just "hs", ["```", "x"]),
      testProperty "root ADR 0606 I6: the lines of a code block read back are the same" $ property $ do
        ls <- forAll (Gen.list (Range.linear 0 5) genCode)
        let code = CodeBlock (Code (Just "txt") Nothing Nothing Nothing Nothing False [CodeLine l Nothing Nothing False [] Nothing | l <- ls] False)
        codeOf (parseMarkdown (one [code])) === Just (Just "txt", ls),
      testCase "root ADR 0606 I6: inline code with one backtick is in two backticks, and its content back" $ do
        one [para [CharStyle sp "code" [txt "a`b"]]] @?= "``a`b``\n"
        unpos (parseMarkdown (one [para [CharStyle sp "code" [txt "a`b"]]])) @?= [P.Paragraph 0 [P.CodeSpan "a`b"]],
      testProperty "root ADR 0606 I6: the content of inline code read back is the same" $ property $ do
        t <- forAll (Gen.filter (not . T.null) genCode)
        unpos (parseMarkdown (one [para [txt "x", CharStyle sp "code" [txt t], txt "y"]])) === [P.Paragraph 0 [P.Str "x", P.CodeSpan t, P.Str "y"]],
      testCase "root ADR 0606 I4: two notes of a file are [^1] and [^2], defined at its end" $ do
        let note n body = Note sp n Nothing (noteBody sp [txt body])
            md = one [para [txt "本文", note 1 "一つめ", txt "と", note 2 "二つめ"]]
        unpos (parseMarkdown md)
          @?= [ P.Paragraph 0 [P.Str "本文", P.FootnoteRef 0 "1", P.Str "と", P.FootnoteRef 0 "2"],
                P.FootnoteDef 0 "1" [P.Paragraph 0 [P.Str "一つめ"]],
                P.FootnoteDef 0 "2" [P.Paragraph 0 [P.Str "二つめ"]]
              ],
      testCase "root ADR 0606 I4: a sidenote in a quote, a theorem, a note or a sidenote has its definition" $ do
        let side n body = Sidenote sp n Nothing (noteBody sp body)
            quote = QuoteBlock [Block sp Nothing Nothing (para [txt "引用", side 1 [txt "甲"]])]
            theorem = TheoremBlock (StyleRef "theorem" mempty) (TheoremHead Nothing False) [txt "命題", side 2 [txt "乙"]]
            noted = para [txt "本文", Note sp 1 Nothing (noteBody sp [txt "注", side 3 [txt "丙", side 4 [txt "丁"]]])]
            md = one [quote, theorem, noted]
        [T.count ("[^s" <> n <> "]: ") md | n <- ["1", "2", "3", "4"]] @?= [1, 1, 1, 1]
        [T.count t md | t <- ["甲", "乙", "丙", "丁"]] @?= [1, 1, 1, 1],
      testCase "root ADR 0606: ruby, kenten, a language, emphasis and links" $ do
        let ruby = Ruby sp () (RubyAnnotation [Text sp "漢<字"] "かん" Nothing defaultRubyOptions)
        one [para [ruby]] @?= "<ruby>漢&lt;字<rp>（</rp><rt>かん</rt><rp>）</rp></ruby>\n"
        one [para [Kenten sp Nothing [txt "圏"]]] @?= "<span class=\"kenten kenten-sesame\">圏</span>\n"
        one [para [Lang sp "en" [txt "a*b"]]] @?= "<span lang=\"en\">a\\*b</span>\n"
        one [para [CharStyle sp "strong" [txt "強"], CharStyle sp "italic" [txt "斜"]]] @?= "**強***斜*\n"
        one [para [Link sp "https://example.com/" [txt "https://example.com/"]]] @?= "<https://example.com/>\n"
        one [para [Link sp "https://example.com/a b" [txt "例"]]] @?= "[例](<https://example.com/a b>)\n"
        one [para [Link sp "x(1).md" [txt "例"]]] @?= "[例](x\\(1\\).md)\n",
      testCase "root ADR 0606 I4: a heading, lists and their nesting are read as such" $ do
        let item bs = ListItem Nothing [Block sp Nothing Nothing b | b <- bs]
            md =
              one
                [ Heading 2 noHeadingAttrs [txt "節"],
                  BulletList [item [para [txt "a"], BulletList [item [para [txt "b"]]]], item [para [txt "c"]]],
                  OrderedList [ListItem (Just 3) [Block sp Nothing Nothing (para [txt "d"])], item [para [txt "e"], OrderedList [ListItem (Just 5) [Block sp Nothing Nothing (para [txt "f"])]]]]
                ]
            list k bs = P.List 0 k True [P.Item 0 Nothing b | b <- bs]
            p t = P.Paragraph 0 [P.Str t]
        tightened (unpos (parseMarkdown md))
          @?= [ P.Heading 0 2 [P.Str "節"],
                list (P.Bullet '-') [[p "a", list (P.Bullet '-') [[p "b"]]], [p "c"]],
                list (P.Ordered 3 '.') [[p "d"], [p "e", list (P.Ordered 5 '.') [[p "f"]]]]
              ],
      testGroup "root ADR 0607: the CommonMark 0.31.2 examples" (map (specTest "spec.txt") commonMark),
      testGroup "root ADR 0607: the GFM 0.29 extension examples" (map (specTest "gfm-extensions.txt") gfm),
      testCase "root ADR 0607 I4: the specification files have their examples" $ do
        length commonMark @?= 652
        length gfm @?= 23,
      testProperty "root ADR 0607 I1: the same Markdown gives the same source and diagnostics" $ property $ do
        md <- forAll genMarkdown
        convertMarkdown (FileId 0) md === convertMarkdown (FileId 0) md
        importGfm (encodeUtf8 md) === importGfm (encodeUtf8 md),
      testCase "root ADR 0607 I1: the inputs of the boundary table give the same source twice" $
        mapM_ (\(_, md, _, _) -> convertMarkdown (FileId 0) md @?= convertMarkdown (FileId 0) md) boundaries,
      testGroup
        "root ADR 0607: the boundary table"
        [ testCase ("root ADR 0607 I3, I4, I5: " <> name) $ convert md @?= (out, codes)
        | (name, md, out, codes) <- boundaries
        ],
      testCase "root ADR 0607 I5: bytes that are not UTF-8 write nothing and give one G10001" $ do
        let (out, ds) = importGfm (BS.pack [0x61, 0xff, 0x62])
        out @?= Nothing
        codesOf ds @?= ["G10001"]
        map (spanStart . diagSpan) ds @?= [1],
      testCase "root ADR 0607 I5: UTF-8 bytes give the source of their text" $
        importGfm (encodeUtf8 "あ\nい\n") @?= (Just "あい\n", []),
      testGroup
        "root ADR 0607 I5: an element that is changed gives its code each time"
        [testCase ("root ADR 0607 I5: " <> name) $ snd (convert md) @?= codes | (name, md, codes) <- changed],
      testGroup
        "root ADR 0607 I5: an element that is kept gives no diagnostic"
        [testCase ("root ADR 0607 I5: " <> name) $ snd (convert md) @?= [] | (name, md) <- kept],
      testProperty "root ADR 0607 I5: every diagnostic is a warning of a code of the ADR" $ property $ do
        md <- forAll genMarkdown
        let codes = snd (convert md)
        annotateShow codes
        Hedgehog.assert (all (`elem` ["G10002", "G10003", "G10004", "G10005", "G10006", "G10007", "G10008", "G10009", "G10010"]) codes),
      testCase "root ADR 0606 I3, I4: U+3000 at the ends of a cell, a heading and a paragraph is text" $ do
        unpos (parseMarkdown "| a |\n| - |\n| \x3000b\x3000 |\n") @?= [P.Table 0 [P.AlignNone] [[P.Str "a"]] [[[P.Str "\x3000b\x3000"]]]]
        unpos (parseMarkdown "# \x3000h\x3000\n\n\x3000p\x3000\n") @?= [P.Heading 0 1 [P.Str "\x3000h\x3000"], P.Paragraph 0 [P.Str "\x3000p\x3000"]]
        unpos (parseMarkdown "\x3000\n") @?= [P.Paragraph 0 [P.Str "\x3000"]],
      testCase "root ADR 0607 I3: a hard break in a prose slot is a soft break" $
        convert "**a\\\nb** *c  \nd*\n" @?= ("[strong: a b] [italic: c d]\n", []),
      testCase "root ADR 0607 I3: an image alone in a quote or a note is its alternative text" $ do
        convert "> ![a](b.png)\n" @?= ("@style quote\na\n", ["G10003"])
        fst (convert "a[^1]\n\n[^1]: ![x](y.png)\n") @?= "a[note fn-1]\n\n@note fn-1\n  x\n",
      testGroup
        "root ADR 0854 I1, I2, I3, I4: the names of footnotes, in GFM and in Zenn"
        [ testCase name $ do
            convert md @?= (out, codes)
            zenn md @?= out
        | (name, md, out, codes) <- noteBoundaries
        ],
      testCase "root ADR 0854 I3: a footnote added at the front leaves the lines of the others as they are" $
        fst (convert (withNotes ["new", "1", "注"] ["new", "1", "注"]))
          @?= "本文[note fn-new]。\n\n本文[note fn-1]。\n\n本文[note fnx-e6b3a8]。\n\n@note fn-new\n  注\n\n@note fn-1\n  注\n\n@note fnx-e6b3a8\n  注\n",
      testProperty "root ADR 0854 I1, I2: different labels have different names of the characters of @note" $ property $ do
        labels <- forAll genLabels
        let names = noteNames (fst (convert (withNotes labels labels)))
        annotateShow names
        cover 20 "a label with other characters" (any ("fnx-" `T.isPrefixOf`) names)
        cover 20 "a label of the characters of @note" (any ("fn-" `T.isPrefixOf`) names)
        length names === length labels
        Set.size (Set.fromList names) === length labels
        Hedgehog.assert (all (T.all (\c -> isAsciiLower c || isDigit c || c `elem` ("-_" :: String))) names),
      testProperty "root ADR 0854 I3: the name of a footnote does not change with the other footnotes and their order" $ property $ do
        labels <- forAll genLabels
        others <- forAll (Gen.shuffle =<< Gen.subsequence labels)
        let names ls = Map.fromList (zip ls (noteNames (fst (convert (withNotes ls ls)))))
        cover 20 "some of several footnotes" (length others > 1)
        names others === Map.restrictKeys (names labels) (Set.fromList others),
      testProperty "root ADR 0854 I4: but for the names, the source and the diagnostics are those of footnotes labelled by their numbers" $ property $ do
        labels <- forAll genLabels
        counts <- forAll (mapM (const (Gen.int (Range.constant 0 2))) labels)
        let used = [l | (l, n) <- zip labels counts, n > 0]
            numbers = Map.fromList (zip used [1 :: Int ..] <> zip [l | (l, 0) <- zip labels counts] [100 ..])
            digits l = T.pack (show (numbers Map.! l))
            refs = concat (zipWith (flip replicate) labels counts)
            (out, codes) = convert (withNotes refs labels)
            (out', codes') = convert (withNotes (map digits refs) (map digits labels))
        noteNames out' === ["fn-" <> digits l | l <- used]
        (numberedNotes out, codes) === (numberedNotes out', codes'),
      testCase "root ADR 0607 I5: a diagnostic points at the Markdown line of its element" $ do
        let (_, ds) = convertMarkdown (FileId 0) "a\n\n~~b~~\n"
        map (spanStart . diagSpan) ds @?= [3],
      testCase "root ADR 0643 I5, I6: non-math dollar signs outside code are escaped, while code and math keep them" $ do
        one [para [txt "$5 ", CharStyle sp "code" [txt "$TAG"], txt " ", MathInline sp "x+1" (MathAtom "x")]]
          @?= "\\$5 `$TAG` $x+1$\n"
        one [Heading 1 noHeadingAttrs [txt "$h ", MathInline sp "a" (MathAtom "a")]]
          @?= "# \\$h $a$\n"
        one [CodeBlock (Code (Just "sh") Nothing Nothing Nothing Nothing False [CodeLine "echo $HOME" Nothing Nothing False [] Nothing] False)]
          @?= "```sh\necho $HOME\n```\n"
        one [MathBlock (MathBlockBody "a+b" "equation" [])]
          @?= "$$\na+b\n$$\n",
      testCase "root ADR 0783: a formula inside a paragraph is a paragraph of Markdown, and a paragraph that goes on with a theorem has its text" $ do
        let formula = DisplayMath sp Nothing (MathBlockBody "a+b" "" [])
        one [para [txt "前", formula, txt "後"]] @?= "前\n\n$$\na+b\n$$\n\n後\n"
        one [TheoremBlock (StyleRef "proof" mempty) (TheoremHead Nothing True) [formula, txt "後"]] @?= "$$\na+b\n$$\n\n後\n",
      testCase "root_adr0666_i2_grammar: Zenn extensions do not trigger inside code blocks and 4-colon wraps 3-colon" $ do
        let md = encodeUtf8 "```hs:Main.hs\n:::message\nhi\n:::\n```\n\n::::details 外側\n:::message\n内側\n:::\n::::\n"
            (mOut, ws, ds) = importManuscript (Markdown Zenn) [] "main.tex" (FileId 0) md
        ds @?= []
        ws @?= []
        case mOut of
          Nothing -> assertFailure "expected Just"
          Just out -> do
            let txtOut = decodeUtf8 out
            assertBool (T.unpack txtOut) ("@caption Main.hs\n```hs\n:::message\nhi\n:::\n```" `T.isInfixOf` txtOut)
            assertBool (T.unpack txtOut) ("### 外側\n\n注: 内側" `T.isInfixOf` txtOut),
      testCase "root_adr0666_i1_raw: CRLF, unknown env/cmd, unclosed Zenn, unknown attr, Zenn embed preserve exact bytes" $ do
        let slice bs (ByteSpan s e) = BS.take (e - s) (BS.drop s bs)
            cases =
              [ (Markdown Zenn, ":::unknown\r\nhi\r\n:::\r\n"),
                (Markdown Zenn, ":::message\r\nunclosed"),
                (Markdown Zenn, "@[youtube](dQw4w9WgXcQ)\r\n"),
                (Latex, "\\documentclass{article}\r\n\\begin{document}\r\n\\unknowncmd[a]{b}\r\n\\begin{customenv}\r\ninner\r\n\\end{customenv}\r\n\\end{document}\r\n"),
                (Tikz, "\\begin{unknown}\r\nx\r\n\\end{unknown}\r\n")
              ]
        mapM_
          ( \(d, inp) -> do
              let bs = encodeUtf8 inp
                  (mOut, ws, _) = importManuscript d [] "main.tex" (FileId 0) bs
              case mOut of
                Nothing -> assertFailure ("expected Just for " <> show d)
                Just out -> do
                  assertBool "expected warnings" (not (null ws))
                  let (readBack, reported) = readMarks d inp
                  readBack @?= reported
                  -- each warning says where its mark is
                  mapM_ (\w -> assertBool (show w) ("unconverted " `BS.isInfixOf` slice out (cwOutput w))) [w | w <- ws, cwCode w `elem` ["G10100", "G10102"]]
          )
          cases,
      testCase "root_adr0666_i2_dialect: same input switches behavior between GFM and Zenn" $ do
        let inp = encodeUtf8 ":::message\nhello\n:::\n\n$x+1$\n"
            (mGfm, _, _) = importManuscript (Markdown Gfm) [] "main.tex" (FileId 0) inp
            (mZenn, _, _) = importManuscript (Markdown Zenn) [] "main.tex" (FileId 0) inp
        fmap decodeUtf8 mGfm @?= Just ":::message hello :::\n\n$x+1$\n"
        fmap decodeUtf8 mZenn @?= Just "注: hello\n\n[math: x+1]\n",
      testCase "root_adr0666_a1_zenn_footnotes: a footnote is read through the document, whatever stands between its reference and its definition" $ do
        let md = "一[^b]と二[^a]。\n\n[^a]: 甲\n\n:::message\n三[^c]。\n:::\n\n$$\nx\n$$\n\n[^b]: 乙と$y$\n[^c]: 丙\n"
            (out, _, ds) = importManuscript (Markdown Zenn) [] "main.tex" (FileId 0) (encodeUtf8 md)
        ds @?= []
        fmap decodeUtf8 out
          @?= Just "一[note fn-b]と二[note fn-a]。\n\n注: 三[note fn-c]。\n\n@math\n```tex\nx\n```\n\n@note fn-a\n  甲\n\n@note fn-b\n  乙と[math: y]\n\n@note fn-c\n  丙\n",
      testCase "root_adr0666_a1_zenn_note_warnings: a second reference and a definition without a reference are warned about where they stand" $ do
        let md = "$$\nx\n$$\n\n一[^a]と二[^a]。\n\n:::message\n三\n:::\n\n[^a]: 甲\n[^b]: 乙\n"
            (out, _, ds) = importManuscript (Markdown Zenn) [] "main.tex" (FileId 0) (encodeUtf8 md)
            offset needle = BS.length (encodeUtf8 (fst (T.breakOn needle md)))
        fmap decodeUtf8 out @?= Just "@math\n```tex\nx\n```\n\n一[note fn-a]と二。\n\n注: 三\n\n@note fn-a\n  甲\n"
        ds
          @?= [ diagnostic "G10010" Warning (mkSpan (FileId 0) (offset "[^a]。") (offset "[^a]。")) "同じ脚注の二つめ以降の参照を落としました",
                diagnostic "G10009" Warning (mkSpan (FileId 0) (offset "[^b]: ") (offset "[^b]: ")) "どこからも参照されない脚注の定義を落としました"
              ],
      testCase "root_adr0666_i2_zenn_is_gfm: Markdown without the notations of Zenn has the source and the diagnostics of GFM" $ do
        let own md = not (any (`T.isInfixOf` md) ["$", ":::", "```", "~~~", "@["])
            inputs = filter own ([md | (_, md, _, _) <- boundaries] <> ["折り返す\n段落\n", "- [x] 済み\n- [ ] まだ\n", "a\r\n\r\n~~b~~\r\n"])
            converted' dialect md = let (out, _, ds) = importManuscript dialect [] "main.tex" (FileId 0) (encodeUtf8 md) in (fmap decodeUtf8 out, ds)
        assertBool "there are inputs" (length inputs > 10)
        mapM_ (\md -> (md, converted' (Markdown Zenn) md) @?= (md, converted' (Markdown Gfm) md)) inputs,
      testCase "root_adr0666_a1_figure_alt: both dialects of Markdown take the alternative texts in the order of the figures" $
        forM_ [Gfm, Zenn] $ \dialect -> do
          let withAlts alts = let (out, _, ds) = importManuscript (Markdown dialect) alts "main.md" (FileId 0) "![a](a.png)\n\n- ![b](b.png)\n\n![c](c.png)\n" in (fmap decodeUtf8 out, ds)
              figures = filter ("@figure" `T.isPrefixOf`) . map T.strip . concatMap (T.splitOn "- ") . maybe [] T.lines
          figures (fst (withAlts ["一", "二"])) @?= ["@figure a.png alt=\"一\"", "@figure b.png alt=\"二\"", "@figure c.png alt=\"c\""]
          figures (fst (withAlts [])) @?= ["@figure a.png alt=\"a\"", "@figure b.png alt=\"b\"", "@figure c.png alt=\"c\""],
      testCase "root_adr0666_a1_convert: LaTeX and TikZ convert supported constructs and warn on missing figure alt" $ do
        let tex = encodeUtf8 "\\section{導入}\\label{sec:intro}\n\\textbf{太字}と\\emph{斜体}、\\href{https://example.com}{例}、\\footnote{脚注}。\n\\begin{itemize}\\item 一\\item 二\\end{itemize}\n\\begin{tabular}{lr}\\toprule A & B \\\\ \\midrule 1 & 2 \\\\ \\bottomrule\\end{tabular}\n\\includegraphics{fig.png}\n"
            (mTexOut, texWs, _) = importManuscript Latex [] "main.tex" (FileId 0) tex
        case mTexOut of
          Nothing -> assertFailure "expected Just for LaTeX"
          Just out -> do
            let t = decodeUtf8 out
            assertBool (T.unpack t) ("# 導入" `T.isInfixOf` t)
            assertBool (T.unpack t) ("[strong: 太字]" `T.isInfixOf` t)
            assertBool (T.unpack t) ("[italic: 斜体]" `T.isInfixOf` t)
            assertBool (T.unpack t) ("[link \"https://example.com\": 例]" `T.isInfixOf` t)
            assertBool (T.unpack t) ("@figure fig.png alt=\"\"" `T.isInfixOf` t)
            assertBool (show texWs) (any (\w -> cwCode w == "G10101") texWs)
        let tikz = encodeUtf8 "\\begin{tikzpicture}[scale=2]\n\\draw (0,0) -- (1,1);\n\\end{tikzpicture}\n"
            (mTikzOut, tikzWs, _) = importManuscript Tikz ["矢印の図"] "main.tex" (FileId 0) tikz
        tikzWs @?= []
        case mTikzOut of
          Nothing -> assertFailure "expected Just for TikZ"
          Just out -> do
            let t = decodeUtf8 out
            assertBool (T.unpack t) ("@math\n```tikz options=\"scale=2\" alt=\"矢印の図\"" `T.isInfixOf` t)
            assertBool (T.unpack t) ("\\draw (0,0) -- (1,1);" `T.isInfixOf` t),
      testCase "root ADR 0666: a figure of Markdown with no alternative text is G10101 at the image, in GFM and in Zenn" $
        forM_ [Gfm, Zenn] $ \dialect -> do
          let converted' md = let (out, _, ds) = importManuscript (Markdown dialect) [] "main.md" (FileId 0) (encodeUtf8 md) in (fmap decodeUtf8 out, [(diagCode d, diagSeverity d, spanStart (diagSpan d)) | d <- ds])
          converted' "あ\n\n![](a.png)\n\n- ![](b.png)\n" @?= (Just "あ\n\n@figure a.png alt=\"\"\n\n- \\ \n\n  @figure b.png alt=\"\"\n", [(DiagnosticCode "G10101", Warning, 5), (DiagnosticCode "G10101", Warning, 19)])
          converted' "![図](a.png)\n" @?= (Just "@figure a.png alt=\"図\"\n", [])
          -- an image in a line is no figure
          map (\(c, _, _) -> c) (snd (converted' "あ![](a.png)\n")) @?= [DiagnosticCode "G10003"],
      testCase "root ADR 0784 I11: every short formula reads back as the formula the conversion read" $
        forM_ [T.pack f | n <- [1 .. 4], f <- replicateM n "a()[]|"] $ \f ->
          forM_ [("", ""), ("\\textbf{", "}"), ("[", "]"), ("", " ] と [a]"), ("\\emph{x ] \\textbf{", "} ]}")] $ \(open, close) -> do
            let out = latex ("a" <> open <> "$" <> f <> "$" <> close <> "b\n")
                (file, _, ds) = parseAst (FileId 0) out
            assertEqual (show (f, open, out)) [] (map diagMessage ds)
            assertEqual (show (f, open, out)) [sameBrackets f] (map sameBrackets (formulas (A.fileBlocks file)))
            assertEqual (show (f, open, out)) (sameText (open <> close)) (T.filter (`elem` ("[]" :: String)) (T.concat (texts (A.fileBlocks file)))),
      testCase "root ADR 0784 I11: every short formula of Zenn reads back" $
        forM_ [T.pack f | n <- [1 .. 4], f <- replicateM n "a()[]|"] $ \f ->
          forM_ [("", ""), ("**", "**"), ("", " ] と [a]")] $ \(open, close) -> do
            let out = zenn ("a" <> open <> "$" <> f <> "$" <> close <> "b\n")
                (file, _, ds) = parseAst (FileId 0) out
            assertEqual (show (f, open, out)) [] (map diagMessage ds)
            assertEqual (show (f, open, out)) [sameBrackets f] (map sameBrackets (formulas (A.fileBlocks file))),
      testCase "root ADR 0784: how the conversion writes formulas and figures" $ do
        latex "a $x+1$ b\n" @?= "a [math: x+1] b\n"
        latex "\\textbf{$|x|$}\n" @?= "[strong: [math: |x|]]\n"
        latex "$[0,1)$ と $K[X]$ と $(0,b]$\n" @?= "[math: \\lbrack 0,1)] と [math: K[X]] と [math: (0,b\\rbrack]\n"
        latex "$[a,1)$\n" @?= "[math: \\lbrack a,1)]\n"
        latex "$]a[$ と $[(]$\n" @?= "[math: \\rbrack a\\lbrack] と [math: \\lbrack(\\rbrack]\n"
        latex "$a % 注釈 ]\n+ 5\\% b$\n" @?= "[math: a  + 5\\% b]\n"
        latex "$x$ と ] と \\$5\n" @?= "[math: x] と \\] と $5\n"
        latex "\\[ x = [0,1) \\]\n" @?= "@math\n```tex\n\\begin{equation*} x = [0,1) \\end{equation*}\n```\n"
        zenn "$$\n[0,1)\n$$\n" @?= "@math\n```tex\n[0,1)\n```\n"
        zenn "$x$ と **$[0,1)$**\n" @?= "[math: x] と [strong: [math: \\lbrack 0,1)]]\n"
        latex "\\begin{tikzpicture}\n\\draw (0,0);\n\\end{tikzpicture}\n" @?= "@math\n```tikz alt=\"\"\n\\draw (0,0);\n```\n",
      testCase "root_adr0679_i1_partition: empty and CRLF inputs across all 4 dialects" $ do
        mapM_
          ( \d -> do
              let (mEmpty, _, dsEmpty) = importManuscript d [] "main.tex" (FileId 0) BS.empty
              dsEmpty @?= []
              case mEmpty of
                Nothing -> assertFailure ("expected Just on empty input for " <> show d)
                Just out -> out @?= BS.empty
              let crlf = encodeUtf8 "hello\r\nworld\r\n"
                  (mCrlf, _, _) = importManuscript d [] "main.tex" (FileId 0) crlf
              case mCrlf of
                Nothing -> assertFailure ("expected Just on CRLF input for " <> show d)
                Just out -> assertBool (show d) (not (BS.null out))
          )
          [Markdown Gfm, Markdown Zenn, Latex, Tikz],
      testCase "root_adr0679_i2_raw: astral char adjacent to unknown syntax and unclosed fence preserves bytes at offset" $ do
        let slice bs (ByteSpan s e) = BS.take (e - s) (BS.drop s bs)
            texIn = encodeUtf8 "𝄞 \\unknowncmd[a]{b}\n"
            (mTexOut, texWs, _) = importManuscript Latex [] "main.tex" (FileId 0) texIn
        case mTexOut of
          Nothing -> assertFailure "expected Just for LaTeX astral input"
          Just out -> do
            assertBool "expected G10100 warning" (any (\w -> cwCode w == "G10100") texWs)
            decodeUtf8 out @?= "𝄞 [unconverted \"\\\\unknowncmd[a\\]{b}\" source=\"main.tex:1:3\"]\n"
            map (slice texIn . cwSource) texWs @?= [encodeUtf8 "\\unknowncmd[a]{b}"]
        let zennIn = encodeUtf8 "𝄞\n\n:::message\nunclosed"
            (mZennOut, zennWs, _) = importManuscript (Markdown Zenn) [] "main.tex" (FileId 0) zennIn
        case mZennOut of
          Nothing -> assertFailure "expected Just for Zenn astral input"
          Just out -> do
            assertBool "expected G10100 warning" (any (\w -> cwCode w == "G10100") zennWs)
            uncurry (@?=) (readMarks (Markdown Zenn) (decodeUtf8 zennIn))
            assertBool "astral char precedes raw" ("𝄞" `T.isInfixOf` decodeUtf8 out),
      testCase "root_adr0679_i3_preamble: preamble only classified in LaTeX while preserving bytes in all 4 dialects" $ do
        let preBytes = encodeUtf8 "\\documentclass{article}\n\\setcounter{page}{3}\n\\begin{document}\nhi\n\\end{document}\n"
        mapM_
          ( \d -> do
              let (mOut, ws, _) = importManuscript d [] "main.tex" (FileId 0) preBytes
              case mOut of
                Nothing -> assertFailure ("expected Just for " <> show d)
                Just out -> do
                  case d of
                    Latex -> assertBool "expected G10102 in LaTeX" (any (\w -> cwCode w == "G10102") ws)
                    _ -> assertBool ("unexpected G10102 in " <> show d) (all (\w -> cwCode w /= "G10102") ws)
                  uncurry (@?=) (readMarks d (decodeUtf8 preBytes))
                  assertBool ("preserved in " <> show d) ("\\setcounter{page}{3}" `T.isInfixOf` decodeUtf8 out)
          )
          [Markdown Gfm, Markdown Zenn, Latex, Tikz],
      testCase "root_adr0679_a1_proofs: 4-dialect conversion outputs match raw/preamble spans" $ do
        let cases =
              [ (Markdown Gfm, encodeUtf8 "# Title\n\nBody text\n"),
                (Markdown Zenn, encodeUtf8 ":::message\nhi\n:::\n\n@[youtube](dQw4w9WgXcQ)\n"),
                (Latex, encodeUtf8 "\\documentclass{article}\n\\begin{document}\n\\section{Intro}\n\\begin{customenv}\nx\n\\end{customenv}\n\\end{document}\n"),
                (Tikz, encodeUtf8 "\\begin{tikzpicture}\n\\draw (0,0)--(1,1);\n\\end{tikzpicture}\n\\begin{unknown}\nx\n\\end{unknown}\n")
              ]
        mapM_
          ( \(d, bs) -> do
              uncurry (@?=) (readMarks d (decodeUtf8 bs))
          )
          cases,
      testCase "root ADR 0834 I1, I2: the marks of the table read back as their sources, one for each warning" $
        forM_ unconvertedInputs $ \(src, n) -> do
          let (readBack, reported) = readMarks Latex src
          assertEqual (T.unpack (latex src)) reported readBack
          assertEqual (T.unpack (latex src)) n (length readBack)
          assertEqual (T.unpack (latex src)) [] (let (_, _, ds) = parseAst (FileId 0) (latex src) in map diagMessage ds),
      testProperty "root ADR 0834 I1, I2: every mark of a made manuscript reads back as its source" . withTests 1000 . property $ do
        src <- forAll genTex
        annotate (T.unpack (latex src))
        uncurry (===) (readMarks Latex src),
      testCase "root ADR 0834 I2: a source without anything unconverted has no mark and no warning" $ do
        let (_, ws, ds) = importManuscript Latex [] "main.tex" (FileId 0) (encodeUtf8 "\\section{甲}\n乙\\emph{丙}$x$。\n")
        (ws, ds) @?= ([], []),
      testCase "root ADR 0834 I4: a command in a sentence does not change the number of paragraphs" $
        forM_ [("", "で始まる文。"), ("途中に", "がある文。"), ("終わりは", ""), ("前の文。\n", "\n後の文。"), ("\\begin{itemize}\\item 前", "後\\end{itemize}")] $ \(before, following) -> do
          let paragraphs t = T.count "\n\n" (T.replace "\\\n" "" (latex (before <> t <> following <> "\n")))
          paragraphs "\\foo{甲\n\n乙}" @?= paragraphs "語",
      testCase "root ADR 0834: how the conversion writes the marks" $ do
        latex "これは\\term{ml}の論文です。\n" @?= "これは[unconverted \"\\\\term{ml}\" source=\"main.tex:1:4\"]の論文です。\n"
        latex "前。\n\n\\begin{lemma}[小さい補題]\n主張です。\n\\end{lemma}\n\n後。\n"
          @?= "前。\n\n@unconverted source=\"main.tex:3:1\"\n```tex\n\\begin{lemma}[小さい補題]\n主張です。\n\\end{lemma}\n```\n\n後。\n"
        latex "\\foo{a}\n\n文。\n" @?= "@unconverted source=\"main.tex:1:1\"\n```tex\n\\foo{a}\n```\n\n文。\n",
      testCase "root ADR 0834: a warning names what is left out of a converted item" $ do
        let dropped src = let (_, ws, _) = importManuscript Latex ["図"] "main.tex" (FileId 0) (encodeUtf8 src) in [cwReason w | w <- ws, cwCode w == "G10103"]
        -- a star is the commands of the heading (root ADR 0835)
        dropped "\\section*{甲}\n" @?= []
        latex "\\section*{甲}\n" @?= "@nonumber\n@notoc\n# 甲\n"
        dropped "\\includegraphics[width=8cm, angle=90]{a.pdf}\n" @?= ["`\\includegraphics` の指定 `width=8cm`、`angle=90` を落としました"]
        dropped "\\begin{tabular}{|l|p{3cm}|}甲 & 乙\\\\[2pt]\\end{tabular}\n" @?= ["`tabular` の縦罫 `|l|p{3cm}|`、列の幅 `p{3cm}`、行の間隔 `[2pt]` を落としました"]
        dropped "\\section{甲}\\includegraphics{a.pdf}\\begin{tabular}{lr}甲 & 乙\\end{tabular}\n" @?= []
        latex "\\begin{tabular}{|l|p{3cm}|}甲 & $|x|$\\\\\\hline 丙 & \\emph{丁}\\end{tabular}\n" @?= "| 甲 | [math: |x|] |\n|:---|---|\n| 丙 | [italic: 丁] |\n",
      testCase "root ADR 0834: the summary counts the marks, the kinds of their commands and the items that lost a part" $ do
        let (_, ws, _) = importManuscript Latex [] "main.tex" (FileId 0) (encodeUtf8 "\\begin{tabular}{|l|}甲\\end{tabular}\n\n\\foo{a}と\\foo{b}と\\bar。\n")
        conversionSummary ws @?= "変換できなかった箇所: 3 件（命令などの種類: 2）、一部を落とした項目: 1 件"
    ]

checkDestinations :: IO ()
checkDestinations = do
  checkDestination
    "root ADR 0687 I1: inline destinations preserve title and punctuation"
    "[chapter](<a b.gm#section> \"label\") ![plate](a(b).png?rev=1#crop)"
    ["a b.gm#section", "a(b).png?rev=1#crop"]
  checkDestination
    "root ADR 0687 I1: used definitions resolve and code is literal"
    "[chapter][r]\n\n[r]: a.gm#section\n\n`[sample](example.gm)`\n\n    ![code](code.png)\n"
    ["a.gm#section"]
  checkSpans
    "root ADR 0687 I1: a destination span keeps the table escape of its leading pipe"
    "| a |\n| - |\n| [x](\\|old.png) [y](a\\|b.png?q#f) |\n"
    [(DestinationSpan 18 27, "|old.png"), (DestinationSpan 33 41, "a|b.png?q#f")]

checkSpans :: String -> Text -> [(DestinationSpan, Text)] -> IO ()
checkSpans lbl source expected = do
  let actual = parseLinkDestinations source
  unless (actual == expected) (fail (lbl ++ ": " ++ show actual))
  putStrLn lbl

checkDestination :: String -> Text -> [Text] -> IO ()
checkDestination caseName source expected = do
  let actual = concatMap (concatMap (concatMap urls)) (parseMarkdown source)
  unless (actual == expected) (fail (caseName ++ ": " ++ show actual))
  putStrLn caseName
  where
    urls = \case
      P.Link url _ xs -> url : concatMap urls xs
      P.Image _ url _ xs -> url : concatMap urls xs
      P.Emph xs -> concatMap urls xs
      P.Strong xs -> concatMap urls xs
      P.Strikethrough _ xs -> concatMap urls xs
      _ -> []
