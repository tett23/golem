{- | The nodes a function of .emet or a chapter listed twice puts at one
place: the book is that of the same nodes written each at its own (root ADR 0810).
-}
module SamePlaceBooksSpec (samePlaceBooksTests) where

import Control.Monad (forM_, unless, when)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Syntax
import Support
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

functions :: Text
functions =
  T.unlines
    [ "import golem_host",
      "",
      "@block(\"two-tables\")",
      "pub twoTables :: Blocks",
      "twoTables = [table \"甲\", table \"乙\"]",
      "",
      "@block(\"one-table\")",
      "pub oneTable :: String -> Blocks",
      "oneTable s = [table s]",
      "",
      "@block(\"table-and-code\")",
      "pub tableAndCode :: Blocks",
      "tableAndCode = [table \"甲\", code \"乙\"]",
      "",
      "@block(\"bare-tables\")",
      "pub bareTables :: Blocks",
      "bareTables = [TableBlock (Table [AlignLeft] [ColumnAuto] Nothing False Nothing [inline::text \"列\"] [[inline::text \"値\"]]), TableBlock (Table [AlignLeft] [ColumnAuto] Nothing False Nothing [inline::text \"列\"] [[inline::text \"値\"]])]",
      "",
      "@block(\"two-formulas\")",
      "pub twoFormulas :: Blocks",
      "twoFormulas = [formula \"a\", formula \"b\"]",
      "",
      "@block(\"two-of-each\")",
      "pub twoOfEach :: Blocks",
      "twoOfEach = [code \"甲\", table \"甲\", formula \"a\", theorem \"甲\", code \"乙\", table \"乙\", formula \"b\", theorem \"乙\"]",
      "",
      "@filter(\"figures\")",
      "pub figures :: Blocks -> Blocks",
      "figures bs = bs ++ bs",
      "",
      "@filter(\"headings\")",
      "pub headings :: Blocks -> Blocks",
      "headings bs = bs ++ [plainHeading \"甲\", plainHeading \"乙\"]",
      "",
      "@filter(\"two-each\")",
      "pub twoEach :: Blocks -> Blocks",
      "twoEach bs = bs ++ [heading \"甲\", heading \"乙\"] ++ twoOfEach",
      "",
      "@filter(\"formula-after\")",
      "pub formulaAfter :: Blocks -> Blocks",
      "formulaAfter bs = bs ++ [formula \"b\"]",
      "",
      "@filter(\"lists\")",
      "pub lists :: Blocks -> Blocks",
      "lists bs = bs ++ block::paragraph (mark \"甲\") ++ [ChannelOutput IndexOutput] ++ block::paragraph (mark \"乙\") ++ [ChannelOutput IndexOutput]",
      "",
      "@filter(\"pages\")",
      "pub pages :: Blocks -> Blocks",
      "pages bs = [ChannelOutput (TocOutput 2)] ++ bs ++ [heading \"甲\"] ++ block::paragraph (mark \"甲\") ++ [ForcedBreak BreakPage, heading \"乙\"] ++ block::paragraph (mark \"乙\") ++ [ChannelOutput IndexOutput]",
      "",
      "@filter(\"looks\")",
      "pub looks :: Blocks -> Blocks",
      "looks bs = bs ++ block::paragraph [IndexMark [[Kenten Nothing [Text \"甲\"]]] [\"甲\"] IndexPoint] ++ block::paragraph [IndexMark [[Upright \"甲\"]] [\"甲\"] IndexPoint] ++ [ChannelOutput IndexOutput]",
      "",
      "@block(\"one-code\")",
      "pub oneCode :: String -> Blocks",
      "oneCode s = [code s]",
      "",
      "@block(\"one-formula\")",
      "pub oneFormula :: String -> Blocks",
      "oneFormula s = [formula s]",
      "",
      "@block(\"one-theorem\")",
      "pub oneTheorem :: String -> Blocks",
      "oneTheorem s = [theorem s]",
      "",
      "mark :: String -> Inlines",
      "mark s = inline::text s ++ [IndexMark [inline::text s] [s] IndexPoint]",
      "heading :: String -> Block",
      "heading s = Heading 1 (HeadingAttrs Nothing Nothing False False) (inline::text s)",
      "plainHeading :: String -> Block",
      "plainHeading s = Heading 1 (HeadingAttrs Nothing Nothing True False) (inline::text s)",
      "table :: String -> Block",
      "table s = TableBlock (Table [AlignLeft] [ColumnAuto] (Just (inline::text s)) False Nothing [inline::text \"列\"] [[inline::text \"値\"]])",
      "code :: String -> Block",
      "code s = CodeBlock (Code Nothing Nothing Nothing Nothing (Just (inline::text s)) False [CodeLine \"x\" Nothing Nothing False []] False)",
      "formula :: String -> Block",
      "formula s = MathBlock s \"\" [MathRow s [MathAtom s] True Nothing Nothing]",
      "theorem :: String -> Block",
      "theorem s = TheoremBlock \"teiri\" (TheoremHead \"定理\" Nothing False) (inline::text s)"
    ]

-- | The chapters of the manifest with their text, the filter of a.gm, and more of style.toml.
data Manuscript = Manuscript
  { maChapters :: ![(FilePath, Text)],
    maFilter :: !(Maybe Text),
    maStyle :: !Text
  }

{- | A book with nodes at one place, and the manuscript of the same nodes
written each at its own; and what the text of the book has, so that two books
wrong in the same way do not pass.
-}
data Case = Case
  { caseName :: !String,
    caseAtOnePlace :: !Manuscript,
    caseApart :: !Manuscript,
    caseText :: ![Text]
  }

withManuscript :: Manuscript -> (FilePath -> IO a) -> IO a
withManuscript m k =
  withChapters (TE.encodeUtf8 style) (maChapters m) [("m.emet", functions), ("pic.svg", svg)] $ \tmp -> do
    mapM (\(to, from) -> (to,) <$> BS.readFile ("../../samples/math/fonts/" <> from)) [("ja.otf", "NotoSerifJP-Regular.otf"), ("latin.otf", "SourceSerif4-Regular.otf"), ("math.otf", "STIX2Math.otf")] >>= writeFiles tmp
    forM_ (maFilter m) $ \f -> TIO.appendFile (tmp </> "manifest.toml") ("\n[[filters]]\nfunction = \"m.emet\"\nfilter = \"" <> f <> "\"\nfiles = [\"a.gm\"]\n")
    k tmp
  where
    style = TE.decodeUtf8 horizontalStyle <> "\n[fonts.body]\nja = \"ja.otf\"\nlatin = \"latin.otf\"\n\n[fonts.math]\nlatin = \"math.otf\"\n\n[headings.1]\nnumber = \"{n}章\"\n\n[paragraph-styles.teiri]\n\n[theorems.teiri]\nname = \"定理\"\n" <> maStyle m
    svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>"

-- | One chapter, a.gm.
chapter :: Text -> Manuscript
chapter t = Manuscript [("a.gm", t)] Nothing ""

filtered :: Text -> Text -> Manuscript
filtered f t = (chapter t) {maFilter = Just f}

importing :: Text -> Text
importing t = "@import \"m.emet\" { two-tables, table-and-code, bare-tables, two-of-each, one-table, one-code, one-formula, one-theorem }\n\n" <> t

plain :: Text
plain = "# 章\n\n本文。\n"

-- | Two of each element a block command can give, one at a time.
eachAlone :: Text
eachAlone = T.concat ["\n@one-code " <> s <> "\n\n@one-table " <> s <> "\n\n@one-formula " <> x <> "\n\n@one-theorem " <> s <> "\n" | (s, x) <- [("甲", "a"), ("乙", "b")]]

markOf :: Text -> Text
markOf s = "\n" <> s <> "[index reading=" <> s <> ": " <> s <> "]\n"

-- | The six ways of the ADR to put nodes at one place.
sixWays :: [Case]
sixWays =
  [ Case "a filter adds two of each" (filtered "two-each" plain) (chapter (importing (plain <> "\n# 甲\n\n# 乙\n" <> eachAlone))) ["2章", "3章"],
    Case "a command gives two of each" (chapter (importing "# 章\n\n@two-of-each\n")) (chapter (importing ("# 章\n" <> eachAlone))) ["1章"],
    Case "a filter adds a formula after one of the manuscript" (filtered "formula-after" formula) (chapter (importing (formula <> "\n@one-formula b\n"))) [],
    Case "a filter adds headings and index marks on two pages" (filtered "pages" plain) (chapter ("@toc depth=2\n\n" <> plain <> "\n# 甲\n" <> markOf "甲" <> "\n@page-break\n\n# 乙\n" <> markOf "乙" <> "\n@index\n")) ["2章", "3章"],
    Case "a filter adds a mark, a list, a mark and a list" (filtered "lists" plain) (chapter (plain <> T.concat [markOf s <> "\n@index\n" | s <- ["甲", "乙"]])) [],
    Case "a chapter is listed twice" (Manuscript [("a.gm", plain), ("a.gm", plain)] Nothing "") (Manuscript [("a.gm", plain), ("b.gm", plain)] Nothing "") ["1章", "2章"]
  ]
  where
    formula = "# 章\n\n@math\n```math\na\n```\n"

-- | The rest of the table of the ADR.
others :: [Case]
others =
  [ Case "a command gives two tables" (chapter (importing "# 章\n\n@two-tables\n")) (chapter (importing ("# 章\n\n" <> tables))) ["1-1", "1-2"],
    Case "a function of a separator gives two tables" (chapter "# 章\n\n前。\n\n---\n\n後。\n") {maStyle = "\n[separators.default]\nfunction = \"m.emet\"\ncommand = \"two-tables\"\n"} (chapter (importing ("# 章\n\n前。\n\n" <> tables <> "\n後。\n"))) ["1-1", "1-2"],
    Case "a command gives a table and a code block" (chapter (importing "# 章\n\n@table-and-code\n")) (chapter (importing "# 章\n\n@one-table 甲\n\n@one-code 乙\n")) ["1-1"],
    Case "a filter puts a figure without a caption twice" (filtered "figures" figures) (chapter (figures <> "\n" <> figures)) [],
    Case "a filter adds two headings without numbers" (filtered "headings" ("@toc depth=2\n\n" <> plain)) (chapter ("@toc depth=2\n\n" <> plain <> "\n@nonumber\n# 甲\n\n@nonumber\n# 乙\n")) []
  ]
  where
    tables = "@one-table 甲\n\n@one-table 乙\n"
    figures = "# 章\n\n@figure pic.svg alt=\"絵\"\n\n@caption 題\n@figure pic.svg alt=\"絵\"\n"

{- | The files of an output of a book, without errors. The places in the
names of the ids of HTML are left out: each is the number of the name in the
book, so that a link to another place is seen.
-}
outputOf :: Target -> Manuscript -> IO [BS.ByteString]
outputOf target m = withManuscript m $ \tmp -> do
  r <- build (defaultOptions tmp) {optTargets = Just [target]}
  assertEqual "no errors" [] [(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d]
  files <- mapM (\p -> (p,) <$> BS.readFile p) (brWritten r)
  pure $ case target of
    TargetHtml -> map TE.encodeUtf8 (numberedIds (map (TE.decodeUtf8 . snd) files))
    -- without the source map, and without the name of the file, which is of its manuscript
    TargetPdf -> [BC.unlines (filter (not . ("<< /ID [" `BS.isPrefixOf`)) (BC.lines pdf)) | (p, pdf) <- files, ".pdf" `isSuffixOf` p]
    _ -> map snd files

numberedIds :: [Text] -> [Text]
numberedIds pages = map (T.intercalate "\"" . map numbered . T.splitOn "\"") pages
  where
    ids = [i | page <- pages, let pieces = T.splitOn "\"" page, (before, i) <- zip pieces (drop 1 pieces), " id=" `T.isSuffixOf` before, any (`T.isPrefixOf` i) ["h-", "i-"]]
    names = Map.fromList (zip ids [1 :: Int ..])
    -- an id, or a link to one in its page or another
    numbered piece = let (file, name) = T.breakOnEnd "#" piece in maybe piece (\n -> file <> "place-" <> T.pack (show n)) (Map.lookup name names)

samePlaceBooksTests :: TestTree
samePlaceBooksTests =
  testGroup
    "books with nodes at one place (root ADR 0810)"
    [ testGroup
        "root ADR 0810 I7, I8, A2, A5: the outputs are those of the same nodes written at their own places"
        [ testCase (caseName c <> ", " <> name) $ do
            told <- outputOf target (caseAtOnePlace c)
            own <- outputOf target (caseApart c)
            assertBool "an output" (not (null told))
            unless (told == own) $ assertFailure (show (take 3 [(a, b) | (a, b) <- zip (concatMap BC.lines told) (concatMap BC.lines own), a /= b]))
            when (target == TargetText) $ forM_ (caseText c) $ \t -> assertBool (T.unpack t) (TE.encodeUtf8 t `BS.isInfixOf` BS.concat told)
        | c <- sixWays <> others,
          (name, target) <- [("text", TargetText), ("Markdown", TargetMarkdown), ("HTML", TargetHtml), ("PDF", TargetPdf)],
          -- the other outputs have the names of the files, and one file has one page
          target == TargetPdf || length (maChapters (caseAtOnePlace c)) == 1
        ],
      testCase "root ADR 0810 I10: the two places of G04106 are at order 0" $
        withManuscript (filtered "looks" plain) $ \tmp -> do
          ds <- brDiagnostics <$> build (defaultOptions tmp) {optCheckOnly = True}
          case [d | d <- ds, diagCode d == DiagnosticCode "G04106"] of
            [d] -> do
              map spanNth (diagSpan d : map fst (diagRelated d)) @?= replicate (1 + length (diagRelated d)) 0
              assertBool "another place" (not (null (diagRelated d)))
            other -> assertFailure (show other)
    ]
