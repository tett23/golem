{- | The elements a function of .emet or a chapter listed twice puts at the
same place, which the book cannot tell apart: G04015 and G04016 (root ADR 0810).
-}
module SamePlaceBooksSpec (samePlaceBooksTests) where

import Control.Monad (forM_)
import Data.List (sort)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Project (ProjectFailure (..))
import Golem.Syntax
import Support
import System.Directory (doesDirectoryExist)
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
      "mark :: String -> Inlines",
      "mark s = inline::text s ++ [IndexMark [inline::text s] [s] IndexPoint]",
      "heading :: String -> Block",
      "heading s = Heading 1 (HeadingAttrs Nothing Nothing False False) (inline::text s)",
      "plainHeading :: String -> Block",
      "plainHeading s = Heading 1 (HeadingAttrs Nothing Nothing True False) (inline::text s)",
      "table :: String -> Block",
      "table s = TableBlock (Table [AlignLeft] [ColumnAuto] (Just (inline::text s)) False Nothing [inline::text \"列\"] [[inline::text \"値\"]])",
      "code :: String -> Block",
      "code s = CodeBlock (Code Nothing Nothing Nothing (Just (inline::text s)) False [CodeLine \"x\" Nothing Nothing False []] False)",
      "formula :: String -> Block",
      "formula s = MathBlock s \"\" [MathRow s [MathAtom s] True Nothing Nothing]",
      "theorem :: String -> Block",
      "theorem s = TheoremBlock \"teiri\" (TheoremHead \"定理\" Nothing False) (inline::text s)"
    ]

-- | A book: its name, the chapters of the manifest, the filter of a.gm, the text of a.gm, and more of style.toml.
data Case = Case
  { caseName :: !String,
    caseChapters :: ![FilePath],
    caseFilter :: !(Maybe Text),
    caseText :: !Text,
    caseStyle :: !Text,
    -- | the codes, each with the words for the kind
    caseExpected :: ![(Text, Text)]
  }

withCase :: Case -> (FilePath -> IO a) -> IO a
withCase c k =
  withChapters (TE.encodeUtf8 style) [(p, caseText c) | p <- caseChapters c] [("m.emet", functions), ("pic.svg", svg)] $ \tmp -> do
    forM_ (caseFilter c) $ \f -> TIO.appendFile (tmp </> "manifest.toml") ("\n[[filters]]\nfunction = \"m.emet\"\nfilter = \"" <> f <> "\"\nfiles = [\"a.gm\"]\n")
    k tmp
  where
    style = "[paragraph-styles.teiri]\n\n[theorems.teiri]\nname = \"定理\"\n" <> caseStyle c
    svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>"

called :: Text -> Text -> Text
called name args = "# 章\n\n@import \"m.emet\" { " <> name <> " }\n\n@" <> name <> args <> "\n"

text :: Text
text = "# 章\n\n本文。\n"

-- | The six ways of the ADR to put elements at the same place.
sixWays :: [Case]
sixWays =
  [ Case "a filter adds two of each" ["a.gm"] (Just "two-each") text "" (map untold ["見出し", "コード", "表", "定理", "式の行"]),
    Case "a command gives two of each" ["a.gm"] Nothing (called "two-of-each" "") "" (map untold ["コード", "表", "定理", "式の行"]),
    Case "a filter adds a formula after one of the manuscript" ["a.gm"] (Just "formula-after") "# 章\n\n@math\n```math\na\n```\n" "" [untold "式の行"],
    Case "a filter adds headings and index marks on two pages" ["a.gm"] (Just "pages") text "" [untold "見出し", marks],
    Case "a filter adds a mark, a list, a mark and a list" ["a.gm"] (Just "lists") text "" [untold "一覧の出力", marks],
    Case "a chapter is listed twice" ["a.gm", "a.gm"] Nothing text "" [untold "見出し"]
  ]

-- | The rest of the table of the ADR.
others :: [Case]
others =
  [ Case "a command gives one table" ["a.gm"] Nothing (called "one-table" " 甲") "" [],
    Case "a command gives two tables" ["a.gm"] Nothing (called "two-tables" "") "" [untold "表"],
    Case "a function of a separator gives two tables" ["a.gm"] Nothing "# 章\n\n前。\n---\n後。\n" "\n[separators.default]\nfunction = \"m.emet\"\ncommand = \"two-tables\"\n" [untold "表"],
    Case "a command gives a table and a code block" ["a.gm"] Nothing (called "table-and-code" "") "" [],
    Case "a command gives two tables without numbers" ["a.gm"] Nothing (called "bare-tables" "") "" [],
    Case "a filter puts a figure without a caption twice" ["a.gm"] (Just "figures") "@figure pic.svg alt=\"絵\"\n" "[figures]\nnumber = \"図{n}\"\n" [untold "図版"],
    Case "a filter adds two headings without numbers" ["a.gm"] (Just "headings") text "" [untold "見出し"]
  ]

untold :: Text -> (Text, Text)
untold kind = ("G04015", "同じ位置に" <> kind <> "が 2 個あり、")

marks :: (Text, Text)
marks = ("G04016", "同じ位置に、ページをたどる印")

overlapsOf :: [Diagnostic] -> [Diagnostic]
overlapsOf ds = [d | d <- ds, diagCode d `elem` map DiagnosticCode ["G04015", "G04016"]]

checked :: Profile -> FilePath -> IO [Diagnostic]
checked p tmp = overlapsOf . brDiagnostics <$> build (defaultOptions tmp) {optCheckOnly = True, optProfile = p}

samePlaceBooksTests :: TestTree
samePlaceBooksTests =
  testGroup
    "books with elements at the same place (root ADR 0810)"
    [ testGroup
        "root ADR 0810 I1: one diagnostic for each kind and range"
        [ testCase (caseName c) $ withCase c $ \tmp -> do
            e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
            assertBool ("a book: " <> show (evDiagnostics e)) (isJust (evBook e))
            let found = [(code, diagMessage d) | d <- overlapsOf (evDiagnostics e), let DiagnosticCode code = diagCode d]
                matches (code, start) (code', message) = code == code' && start `T.isPrefixOf` message
            assertBool (show found) (length found == length (caseExpected c) && and (zipWith matches (sort (caseExpected c)) (sort found)))
        | c <- sixWays <> others
        ],
      testGroup
        "root ADR 0810 I2, A1: the overlap is an error in prod"
        [ testCase (caseName c) $ withCase c $ \tmp ->
            forM_ [(Dev, Warning), (Prod, Error)] $ \(profile, severity) -> do
              ds <- checked profile tmp
              assertBool "G04015 is there" (DiagnosticCode "G04015" `elem` map diagCode ds)
              [(diagCode d, diagSeverity d) | d <- ds] @?= [(diagCode d, if diagCode d == DiagnosticCode "G04015" then severity else Warning) | d <- ds]
        | c <- sixWays
        ],
      testCase "root ADR 0810 I2: prod writes no output of a book with an overlap, and dev writes it" $
        forM_ [(Prod, False), (Dev, True)] $ \(profile, written) ->
          withCase (last sixWays) $ \tmp -> do
            _ <- build (defaultOptions tmp) {optTargets = Just [TargetText], optProfile = profile}
            doesDirectoryExist (tmp </> "build" </> "text") >>= (@?= written)
    ]
