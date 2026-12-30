{- | golem import markdown (root ADR 0607): the command run as a process,
and the source it makes read back by golem-parser (I2, I3, I4); the names
of the footnotes it makes (root ADR 0854).
-}
module MarkdownImportSpec (markdownImportTests) where

import Control.Monad (forM_, unless)
import Data.ByteString qualified as BS
import Data.Char (isSpace)
import Data.List (isInfixOf, isSubsequenceOf, (\\))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Markdown.Import (convertMarkdown)
import Golem.Markdown.Parse (parseMarkdown)
import Golem.Markdown.Tree qualified as M
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as G
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..))
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import System.Directory (createDirectory, createDirectoryLink, createFileLink, doesFileExist, removeFile)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

markdownImportTests :: TestTree
markdownImportTests =
  testGroup
    "import markdown"
    [ testCase "root ADR 0607 I5: a file becomes a new source, its warnings on the standard error" $
        withSystemTempDirectory "golem-markdown" $ \root -> do
          BS.writeFile (root </> "a.md") (TE.encodeUtf8 "# 題\n\n本文と~~消し~~\n")
          (code, out, err) <- golemAt root ["import", "markdown", "a.md", "--output", "a.gm"] ""
          assertEqual err ExitSuccess code
          out @?= ""
          BS.readFile (root </> "a.gm") >>= (@?= TE.encodeUtf8 "# 題\n\n本文と消し\n")
          assertBool err ("a.md:3:4" `isInfixOf` err)
          assertBool err ("G10002" `isInfixOf` err),
      testCase "root ADR 0607 I5: - reads the standard input and writes the standard output" $
        withSystemTempDirectory "golem-markdown" $ \root -> do
          (code, out, err) <- golemAt root ["import", "markdown", "-", "--output", "-"] "a\nb\n"
          assertEqual err ExitSuccess code
          out @?= "a b\n"
          err @?= "",
      testCase "root ADR 0607 I5: an existing output is an error and stays as it is, after the warnings" $
        withSystemTempDirectory "golem-markdown" $ \root -> do
          BS.writeFile (root </> "a.md") "~~a~~\n"
          BS.writeFile (root </> "a.gm") "existing"
          (code, _, err) <- golemAt root ["import", "markdown", "a.md", "--output", "a.gm"] ""
          code @?= ExitFailure 1
          assertBool err ("G10002" `isInfixOf` err)
          BS.readFile (root </> "a.gm") >>= (@?= "existing"),
      testCase "root ADR 0607 I5: input that is not UTF-8 writes nothing and gives one G10001" $
        withSystemTempDirectory "golem-markdown" $ \root -> do
          BS.writeFile (root </> "a.md") (BS.pack [0x61, 0x0a, 0x62, 0xff, 0x0a])
          (code, _, err) <- golemAt root ["import", "markdown", "a.md", "--output", "a.gm"] ""
          code @?= ExitFailure 1
          doesFileExist (root </> "a.gm") >>= (@?= False)
          assertBool err ("a.md:2:2" `isInfixOf` err)
          length (filter ("error[G10001]" `isInfixOf`) (lines err)) @?= 1,
      testCase "root ADR 0607 I2: the inputs of the boundary table give no G01 diagnostic" $
        mapM_ (\md -> (T.null (fst (convertMarkdown (FileId 0) md)), syntaxCodes md) @?= (T.null md, [])) boundaryInputs,
      testProperty "root ADR 0607 I2: the source of any Markdown gives no G01 diagnostic" $
        withTests 500 $
          property $ do
            md <- forAll (Gen.choice [Gen.element boundaryInputs, genMarkdown True])
            let src = fst (convertMarkdown (FileId 0) md)
            annotate (T.unpack src)
            cover 50 "the source has text" (not (T.null src))
            syntaxCodes md === [],
      testCase "root ADR 0607 I3, I4: the inputs of the boundary table without ruby and footnotes keep their text and their elements" $
        mapM_ (\md -> (T.null (markdownText md), markdownText md, markdownCounts md) @?= (T.null md, golemText md, golemCounts md)) (filter (\md -> not (T.isInfixOf "ruby" md || T.isInfixOf "[^" md)) boundaryInputs),
      testProperty "root ADR 0607 I3: the text of Markdown is the text of its source" $
        withTests 500 $
          property $ do
            md <- forAll (genMarkdown False)
            annotate (T.unpack (fst (convertMarkdown (FileId 0) md)))
            cover 50 "the Markdown has text" (not (T.null (markdownText md)))
            markdownText md === golemText md,
      testProperty "root ADR 0607 I4: paragraphs, headings, items, cells and code blocks are kept in number" $
        withTests 500 $
          property $ do
            md <- forAll (genMarkdown False)
            annotate (T.unpack (fst (convertMarkdown (FileId 0) md)))
            cover 30 "the Markdown has paragraphs" (paragraphs (markdownCounts md) > 0)
            markdownCounts md === golemCounts md,
      testCase "root ADR 0607 I3: ruby in HTML is the ruby of Golem" $
        case golemFile "<ruby>漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby>\n" of
          [G.Paragraph [G.Located _ (G.Command (G.Located _ "ruby") [G.Located _ (G.Positional (G.Word "かんじ"))] [[G.Located _ (G.Text "漢字")]])]] -> pure ()
          other -> assertFailure (show other),
      testCase "root_adr0666_a1_help: import subcommands, help, missing args, and unknown options" $
        withSystemTempDirectory "golem-import-help" $ \root -> do
          (c1, out1, _) <- golemAt root ["import", "--help"] ""
          c1 @?= ExitSuccess
          assertBool out1 ("markdown" `isInfixOf` out1 && "latex" `isInfixOf` out1 && "tikz" `isInfixOf` out1)
          (c2, out2, _) <- golemAt root ["import", "markdown", "--help"] ""
          c2 @?= ExitSuccess
          assertBool out2 ("--dialect" `isInfixOf` out2 && "--figure-alt" `isInfixOf` out2)
          (c3, _, _) <- golemAt root ["import", "latex"] ""
          c3 @?= ExitFailure 2
          (c4, _, _) <- golemAt root ["import", "tikz", "a.tex", "--output", "a.gm", "--unknown-flag"] ""
          c4 @?= ExitFailure 2,
      testCase "root_adr0666_a1_convert: CLI converts Zenn, LaTeX, and TikZ with --figure-alt and produces parseable .gm" $
        withSystemTempDirectory "golem-import-0666" $ \root -> do
          BS.writeFile (root </> "alt.json") (TE.encodeUtf8 "[\"図の説明\"]")
          BS.writeFile (root </> "article.md") (TE.encodeUtf8 ":::message alert\n注意本文\n:::\n\n$$a^2+b^2=c^2$$\n")
          (cz, _, errz) <- golemAt root ["import", "markdown", "article.md", "--dialect", "zenn", "--output", "article.gm"] ""
          assertEqual errz ExitSuccess cz
          zGm <- TE.decodeUtf8 <$> BS.readFile (root </> "article.gm")
          assertBool (T.unpack zGm) ("注意: 注意本文" `T.isInfixOf` zGm)
          let (_, _, zDs) = parseAst (FileId 0) zGm
          filter (\(Diagnostic {diagCode = DiagnosticCode c}) -> "G01" `T.isPrefixOf` c) zDs @?= []
          BS.writeFile (root </> "figure.md") "![before](img.png)\n"
          (cg, gGm, errg) <- golemAt root ["import", "markdown", "figure.md", "--output", "-", "--figure-alt", "alt.json"] ""
          assertEqual errg ExitSuccess cg
          assertBool gGm ("@figure img.png alt=\"図の説明\"" `isInfixOf` gGm)
          BS.writeFile (root </> "paper.tex") (TE.encodeUtf8 "\\section{概要}\n本文\\includegraphics{img.png}\n")
          (cl, _, errl) <- golemAt root ["import", "latex", "paper.tex", "--output", "paper.gm", "--figure-alt", "alt.json"] ""
          assertEqual errl ExitSuccess cl
          lGm <- TE.decodeUtf8 <$> BS.readFile (root </> "paper.gm")
          assertBool (T.unpack lGm) ("@figure img.png alt=\"図の説明\"" `T.isInfixOf` lGm)
          BS.writeFile (root </> "chart.tex") (TE.encodeUtf8 "\\begin{tikzcd}\nA \\arrow[r] & B\n\\end{tikzcd}\n")
          (ct, _, errt) <- golemAt root ["import", "tikz", "chart.tex", "--output", "chart.gm", "--figure-alt", "alt.json"] ""
          assertEqual errt ExitSuccess ct
          tGm <- TE.decodeUtf8 <$> BS.readFile (root </> "chart.gm")
          assertBool (T.unpack tGm) ("@math\n```tikz alt=\"図の説明\"" `T.isInfixOf` tGm),
      testCase "root ADR 0835 I3: golem import latex reads the files of the folder of its input, and says where their marks are" $
        withSystemTempDirectory "golem-import-0835" $ \root -> do
          createDirectory (root </> "book")
          createDirectory (root </> "book/chapters")
          writeUtf8 (root </> "book/lab.sty") "\\newcommand{\\lab}[1]{\\emph{#1}}\n"
          writeUtf8 (root </> "book/main.tex") "\\usepackage{lab}\n\\input{chapters/one}\n"
          writeUtf8 (root </> "book/chapters/one.tex") "甲\\lab{乙}\n丙\\foo{丁}\n"
          (code, _, err) <- golemAt root ["import", "latex", "book/main.tex", "--output", "a.gm"] ""
          assertEqual err ExitSuccess code
          out <- TE.decodeUtf8 <$> BS.readFile (root </> "a.gm")
          assertBool (T.unpack out) ("甲[italic: 乙]" `T.isInfixOf` out && "source=\"book/chapters/one.tex:2:2\"" `T.isInfixOf` out)
          assertBool err ("book/chapters/one.tex:2:2" `isInfixOf` err),
      testCase "root ADR 0835 I3: a path out of the folder of the input, by its name or by a symbolic link, is a mark and is not read" $
        unless (os == "mingw32") . withSystemTempDirectory "golem-import-0835" $ \root -> do
          createDirectory (root </> "book")
          createDirectory (root </> "outside")
          writeUtf8 (root </> "secret.tex") "秘密"
          writeUtf8 (root </> "outside/secret.tex") "秘密"
          writeUtf8 (root </> "book/inner.tex") "中身"
          createFileLink (root </> "secret.tex") (root </> "book/link.tex")
          createDirectoryLink (root </> "outside") (root </> "book/folder")
          createFileLink (root </> "book/inner.tex") (root </> "book/within.tex")
          writeUtf8 (root </> "book/main.tex") (T.unlines ["\\input{" <> path <> "}\n" | path <- ["../secret", T.pack (root </> "secret.tex"), "link", "folder/secret", "within"]])
          (code, _, err) <- golemAt (root </> "book") ["import", "latex", "main.tex", "--output", "a.gm"] ""
          assertEqual err ExitSuccess code
          out <- TE.decodeUtf8 <$> BS.readFile (root </> "book/a.gm")
          assertBool (T.unpack out) (not ("秘密" `T.isInfixOf` out) && "中身" `T.isInfixOf` out)
          T.count "@unconverted" out @?= 4
          assertBool err (not ("秘密" `isInfixOf` err)),
      testCase "root ADR 0835 I2: a file over 4 MiB and an input that reads itself stop with an error and write nothing" $
        withSystemTempDirectory "golem-import-0835" $ \root -> do
          BS.writeFile (root </> "big.tex") (BS.replicate (4 * 1024 * 1024 + 1) 97)
          forM_ ["\\input{big}\n", "\\input{main}\n"] $ \source -> do
            writeUtf8 (root </> "main.tex") source
            (code, _, err) <- golemAt root ["import", "latex", "main.tex", "--output", "a.gm"] ""
            assertEqual err (ExitFailure 1) code
            assertBool err ("error[G10108]" `isInfixOf` err)
            doesFileExist (root </> "a.gm") >>= assertBool "no output" . not,
      testCase "root ADR 0854 A1: a book of the footnotes of both dialects passes golem check" $
        withSystemTempDirectory "golem-import-0854" $ \root -> do
          (new, _, newErr) <- golemAt root ["new", "book", "--no-fonts"] ""
          assertEqual newErr ExitSuccess new
          let book = root </> "book"
              manifest = book </> "manifest.toml"
          createDirectory (book </> "fonts")
          -- golem check looks for the font file and does not read it
          BS.writeFile (book </> "fonts/NotoSerifJP-Regular.otf") "font"
          BS.writeFile (book </> "a.md") (TE.encodeUtf8 "# 題\n\n一[^1]、二[^Note]、三[^注]。\n\n[^1]: 甲\n\n[^Note]: 乙\n\n[^注]: 丙\n")
          mapM_ (importTo book "a.md") ["gfm", "zenn"]
          before <- TE.decodeUtf8 <$> BS.readFile manifest
          let edited = T.replace "[\"chapters/01.gm\"]" "[\"chapters/gfm.gm\", \"chapters/zenn.gm\"]" before
          assertBool (T.unpack before) (edited /= before)
          BS.writeFile manifest (TE.encodeUtf8 edited)
          (code, _, err) <- golemAt book ["check"] ""
          (code, err) @?= (ExitSuccess, ""),
      testCase "root ADR 0854 A2: a footnote added at the front adds its lines and changes no other" $
        withSystemTempDirectory "golem-import-0854" $ \root -> do
          createDirectory (root </> "chapters")
          let body = "一[^1]。\n\n二[^注]。\n\n"
              notes = "[^1]: 甲\n\n[^注]: 乙\n"
              source dialect = T.lines . TE.decodeUtf8 <$> BS.readFile (root </> "chapters" </> dialect <> ".gm")
          BS.writeFile (root </> "old.md") (TE.encodeUtf8 (body <> notes))
          BS.writeFile (root </> "new.md") (TE.encodeUtf8 ("零[^new]。\n\n" <> body <> "[^new]: 新\n\n" <> notes))
          let compared dialect = do
                old <- importTo root "old.md" dialect >> source dialect
                removeFile (root </> "chapters" </> dialect <> ".gm")
                new <- importTo root "new.md" dialect >> source dialect
                assertBool (show (old, new)) (old `isSubsequenceOf` new)
                filter (not . T.null) (new \\ old) @?= ["零[note fn-new]。", "@note fn-new", "  新"]
          mapM_ compared ["gfm", "zenn"]
    ]

-- | Imports a Markdown file in a dialect as the chapter of its name.
importTo :: FilePath -> FilePath -> String -> IO ()
importTo dir input dialect = do
  (code, _, err) <- golemAt dir ["import", "markdown", input, "--dialect", dialect, "--output", "chapters" </> dialect <> ".gm"] ""
  -- Zenn has notations that become marks, so its conversion ends with their count (root ADR 0834)
  (code, err) @?= (ExitSuccess, if dialect == "zenn" then "変換できなかった箇所: 0 件（命令などの種類: 0）、一部を落とした項目: 0 件\n" else "")

writeUtf8 :: FilePath -> Text -> IO ()
writeUtf8 path = BS.writeFile path . TE.encodeUtf8

golemAt :: FilePath -> [String] -> String -> IO (ExitCode, String, String)
golemAt dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir}

-- | The inputs of the boundary table of root ADR 0607 that are UTF-8.
boundaryInputs :: [Text]
boundaryInputs =
  [ "",
    "本文\n",
    "a\nb\n",
    "あ\nい\n",
    "\\# a\n",
    "**a[b]c\\\\d%%e|f**\n",
    "\\---\n",
    "a\\\n\\---\n",
    "- a\n\n  b\n\n  ```\n  c\n  ```\n",
    "3. a\n4. b\n",
    "````\n```\nx\n````\n",
    "~~a~~ ~~b~~\n",
    "a[^1] b[^1]\n\n[^1]: n\n",
    "a\n\n[^1]: n\n",
    "<ruby>漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby>\n"
  ]

{- | Lines of Markdown: block starts and the characters that are syntax;
with footnotes and ruby or without them.
-}
genMarkdown :: Bool -> Gen Text
genMarkdown full = T.unlines <$> Gen.list (Range.linear 0 12) line
  where
    line = do
      start <- Gen.element (starts <> if full then ["[^1]: ", "[^2]: ", "   [^1]: "] else [])
      xs <- Gen.list (Range.linear 0 16) piece
      pure (start <> T.concat xs)
    starts = ["", "", "# ", "###### ", "- ", "+ ", "* ", "1. ", "3) ", "> ", "> > ", "> - ", "- > ", "    ", "  ", "   ", "\t", "```", "````", "~~~", "``` hs", "---", "===", "***", "| a | b |", "| --- | :-: |", "|-|", "<div>", "</div>", "<!-- ", "- [ ] ", "- [x] ", "1. [X] ", ":::", "@", "%%", "=", "=:"]
    piece =
      Gen.frequency
        [ (6, T.singleton <$> Gen.element ("*_`~[]()<>!\\#+-.|&;:%\"'= @^ \tabc" :: String)),
          (3, T.singleton <$> Gen.element ("あ漢字ルビ「」、。　" :: String)),
          (2, Gen.element (pieces <> if full then ["[^1]", "[^2]", "<ruby>親<rt>おや</rt></ruby>", "<ruby>a<rp>(</rp><rt>b c</rt><rp>)</rp></ruby>"] else []))
        ]
    pieces = ["**a**", "*b*", "`c`", "``d`e``", "~~f~~", "[g](h)", "[i](<j k> \"t\")", "![l](m.png)", "![n *o*](p q.png)", "<b>", "&amp;", "&#x41;", "&copy;", "<https://example.com/a>", "www.example.com", "a@b.example", "  ", "%%", "\\", "\\\\", "\\]", "]", "|"]

syntaxCodes :: Text -> [Text]
syntaxCodes md =
  let (src, _) = convertMarkdown (FileId 0) md
      (_, _, ds) = parseAst (FileId 1) src
   in [c | Diagnostic {diagCode = DiagnosticCode c} <- ds, "G01" `T.isPrefixOf` c]

golemFile :: Text -> [G.Block]
golemFile md =
  let (src, _) = convertMarkdown (FileId 0) md
      (file, _, _) = parseAst (FileId 1) src
   in map G.locValue (G.fileBlocks file)

-- ------------------------------------------------------------------ I3

{- | The characters of Markdown as the conversion keeps them, white space
left out: text, code, the destinations of links, the descriptions of
images, the characters of HTML, and the boxes of tasks.
-}
markdownText :: Text -> Text
markdownText = T.filter (not . isSpace) . T.concat . concatMap (block True) . parseMarkdown
  where
    block figures = \case
      M.Paragraph _ [M.Image _ dest _ desc] | figures -> [dest, inlineText desc]
      M.Paragraph _ is -> [inlineText is]
      M.Heading _ _ is -> [inlineText is]
      M.ThematicBreak _ -> []
      M.CodeBlock _ _ ls -> map snd ls
      M.HtmlBlock _ ls -> map snd ls
      M.BlockQuote _ bs -> concatMap (block False) bs
      M.List _ _ _ items -> concatMap item items
      M.Table _ _ h rs -> map inlineText (h <> concat rs)
      M.FootnoteDef {} -> []
    item (M.Item _ task bs) = maybe "" (\t -> if t then "☑" else "☐") task : concatMap (block True) bs
    inlineText = T.concat . map inline
    inline = \case
      M.Str t -> t
      M.SoftBreak -> ""
      M.HardBreak -> ""
      M.CodeSpan t -> t
      M.Emph is -> inlineText is
      M.Strong is -> inlineText is
      M.Strikethrough _ is -> inlineText is
      M.Link dest _ is -> dest <> inlineText is
      M.Autolink dest _ -> dest
      M.Image _ _ _ desc -> inlineText desc
      M.RawHtml _ t -> t
      M.FootnoteRef _ l -> "[^" <> l <> "]"
      M.MathInline t -> "$" <> t <> "$"

{- | The characters of a Golem source, white space left out: text and
escaped characters, the arguments of commands but those of @style and
@number, and the lines of code.
-}
golemText :: Text -> Text
golemText = T.filter (not . isSpace) . T.concat . concatMap block . golemFile
  where
    block = \case
      G.Paragraph is -> [inlines is]
      G.Heading _ is -> [inlines is]
      G.BulletList items -> concatMap (concatMap (block . G.locValue)) items
      G.OrderedList items -> concatMap (concatMap (block . G.locValue)) items
      G.Table _ h rs -> map inlines (h <> concat rs)
      G.CodeBlock _ _ ls -> map G.locValue ls
      G.BlockCommand (G.Located _ name) args _ bs ->
        (if name `elem` ["style", "number"] then [] else map argument args) <> concatMap (block . G.locValue) bs
      G.Attributed bs b -> concatMap (block . G.locValue) (bs <> maybe [] pure b)
      G.Fenced _ bs -> concatMap (block . G.locValue) bs
      _ -> []
    inlines = T.concat . map (inline . G.locValue)
    inline = \case
      G.Text t -> t
      G.Escaped c -> T.singleton c
      G.Command _ args slots -> T.concat (map argument args) <> T.concat (map inlines slots)
      _ -> ""
    argument (G.Located _ a) = case a of
      G.Positional v -> value v
      G.Keyword _ v -> value v
      _ -> ""
    value = \case
      G.Word t -> t
      G.StringLit t -> t
      _ -> ""

-- ------------------------------------------------------------------ I4

-- | The numbers of paragraphs, headings, items, cells and code blocks.
data Counts = Counts {paragraphs, headings, items, cells, codeBlocks :: Int}
  deriving stock (Eq, Show)

instance Semigroup Counts where
  Counts a b c d e <> Counts a' b' c' d' e' = Counts (a + a') (b + b') (c + c') (d + d') (e + e')

instance Monoid Counts where
  mempty = Counts 0 0 0 0 0

{- | The elements of Markdown read by CommonMark: an image alone in a
paragraph out of a quote is a figure and not a paragraph, and an HTML
block is a paragraph for each run of lines that are not blank.
-}
markdownCounts :: Text -> Counts
markdownCounts = foldMap (block True) . parseMarkdown
  where
    block figures = \case
      M.Paragraph _ [M.Image {}] | figures -> mempty
      M.Paragraph {} -> mempty {paragraphs = 1}
      M.Heading {} -> mempty {headings = 1}
      M.CodeBlock {} -> mempty {codeBlocks = 1}
      M.HtmlBlock _ ls -> mempty {paragraphs = length (filter (not . null) (groups (map snd ls)))}
      M.BlockQuote _ bs -> foldMap (block False) bs
      M.List _ _ _ is -> foldMap (\(M.Item _ _ bs) -> mempty {items = 1} <> foldMap (block True) bs) is
      M.Table _ _ h rs -> mempty {cells = length h + sum (map length rs)}
      _ -> mempty
    groups ls = case break (T.all (`elem` [' ', '\t'])) ls of
      (g, []) -> [g]
      (g, _ : r) -> g : groups r

{- | The elements of the source read by Golem; the paragraph of one escaped
space that holds the marker line of an item whose first block is not a
paragraph is not counted.
-}
golemCounts :: Text -> Counts
golemCounts = foldMap block . golemFile
  where
    block = \case
      G.Paragraph [G.Located _ (G.Escaped ' ')] -> mempty
      -- the box of a task item whose first block is no paragraph ("- ☐ \\ ")
      G.Paragraph [G.Located _ (G.Text box), G.Located _ (G.Escaped ' ')] | box `elem` ["☐ ", "☑ "] -> mempty
      G.Paragraph {} -> mempty {paragraphs = 1}
      G.Heading {} -> mempty {headings = 1}
      G.CodeBlock {} -> mempty {codeBlocks = 1}
      G.BulletList is -> foldMap item is
      G.OrderedList is -> foldMap item is
      G.Table _ h rs -> mempty {cells = length h + sum (map length rs)}
      G.BlockCommand _ _ _ bs -> foldMap (block . G.locValue) bs
      G.Attributed bs b -> foldMap (block . G.locValue) (bs <> maybe [] pure b)
      G.Fenced _ bs -> foldMap (block . G.locValue) bs
      _ -> mempty
    item bs = mempty {items = 1} <> foldMap (block . G.locValue) bs
