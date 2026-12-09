{- | The numbers of the rows of a table in G07042 and G07163, counted as
the table is written (root ADR 0637): a table written with `|` from its
header row as 1, its rule row 2 and its body from 3; one of @table from
its header row as 1 and its body from 2; one a function returns from its
header row as 1 if it has one, its body from 1 otherwise. A table of no
header row and a body of cells is not valid IR (Golem.Doc.Validate), so a
function's table here has a header row. The tables of plugins and of the
filters of plugins are in PluginsSpec.
-}
module TableRowNumbersSpec (tableRowNumbersTests) where

import Data.ByteString qualified as BS
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The codes and the messages of the errors of a one-chapter project in fiveLines.
errorsOf :: T.Text -> [(FilePath, BS.ByteString)] -> IO [(T.Text, T.Text)]
errorsOf source files = do
  (errs, _) <- buildMiniErrors fakeProvider True fiveLines source files
  pure [(c, diagMessage d) | d <- errs, let DiagnosticCode c = diagCode d]

-- | A cell of more lines than a page of fiveLines holds.
tall :: T.Text
tall = T.replicate 400 "あ"

-- | A cell of more lines than a page of fiveLines holds, in columns of 10pt: words narrower than the column.
tallNarrow :: T.Text
tallNarrow = T.unwords (replicate 300 "a")

-- | G07042 at a row.
tooTall :: Int -> (T.Text, T.Text)
tooTall n = ("G07042", "表の " <> T.pack (show n) <> " 行目が見出しの行とともに一ページに収まりません")

-- | Block commands of .emet whose tables have a header row and a header row of empty cells, both a body row of a cell too tall.
functions :: BS.ByteString
functions =
  TE.encodeUtf8 . T.unlines $
    [ "import Golem.Inline",
      "import Golem.Block",
      "",
      "pub block \"headed\" headed :: Blocks",
      "headed = [Block.TableBlock (Block.Table [Block.AlignDefault] [] Nothing False Nothing [Inline.text \"h\"] [[Inline.text \"" <> tall <> "\"]])]",
      "",
      "pub block \"blank\" blank :: Blocks",
      "blank = [Block.TableBlock (Block.Table [Block.AlignDefault] [] Nothing False Nothing [[]] [[Inline.text \"" <> tall <> "\"]])]"
    ]

-- | A source that calls a block command of functions.
calling :: T.Text -> T.Text
calling name = "@import fn.emet * as r\n\n@r." <> name <> "\n"

tableRowNumbersTests :: [TestTree]
tableRowNumbersTests =
  [ testCase "root ADR 0637 I2: G07042 for the first body row of a | table is row 3" $
      errorsOf ("| 項 |\n|---|\n| " <> tall <> " |\n") [] >>= (@?= [tooTall 3]),
    testCase "root ADR 0637 I1, I2: G07163 for a region from the first body row of a | table is row 3, as G07042 for that row" $ do
      errorsOf "@column-widths 10pt 10pt\n| 項 | 値 |\n|---|---|\n| abcdefghijkl | [join-left] |\n" []
        >>= (@?= [("G07163", "表の結合したセルが、またがる列の幅に収まりません（3 行目の 1 列目から）")])
      errorsOf ("@column-widths 10pt 10pt\n| 項 | 値 |\n|---|---|\n| " <> tallNarrow <> " | 値 |\n") [] >>= (@?= [tooTall 3]),
    testCase "root ADR 0637 I1, I2: G07163 and G07042 for the second body row of the same | table are row 4" $ do
      errorsOf "@column-widths 10pt 10pt\n| 項 | 値 |\n|---|---|\n| 甲 | 乙 |\n| abcdefghijkl | [join-left] |\n" []
        >>= (@?= [("G07163", "表の結合したセルが、またがる列の幅に収まりません（4 行目の 1 列目から）")])
      errorsOf ("@column-widths 10pt 10pt\n| 項 | 値 |\n|---|---|\n| 甲 | 乙 |\n| " <> tallNarrow <> " | 値 |\n") [] >>= (@?= [tooTall 4]),
    testCase "root ADR 0637 I2: G07042 for a region of two rows from the second body row of a | table is row 4" $ do
      -- four lines of a cell: each row with the header row fits a page of fiveLines, the two rows of the region do not
      let four = "あ[br]い[br]う[br]え"
          joined = "| 項 | 値 |\n|---|---|\n| 甲 | 乙 |\n| 丙 | " <> four <> " |\n| [join-up] | " <> four <> " |\n"
      errorsOf joined [] >>= (@?= [tooTall 4])
      errorsOf (T.replace "[join-up]" "丁" joined) [] >>= (@?= []),
    testCase "root ADR 0637 I2: G07042 for the first body row of a | table whose header cells are all empty is row 3" $
      errorsOf ("|  |\n|---|\n| " <> tall <> " |\n") [] >>= (@?= [tooTall 3]),
    testCase "root ADR 0637: G07163 for a region in the header row is row 1" $
      errorsOf "@column-widths 10pt 10pt\n| abcdefghijkl | [join-left] |\n|---|---|\n| 甲 | 乙 |\n" []
        >>= (@?= [("G07163", "表の結合したセルが、またがる列の幅に収まりません（1 行目の 1 列目から）")]),
    testCase "root ADR 0637 I3: G07042 for the first body row of a table of @table is row 2" $
      errorsOf "@table t.csv\n" [("t.csv", TE.encodeUtf8 ("項\n" <> tall <> "\n"))] >>= (@?= [tooTall 2]),
    testCase "root ADR 0637 I4: G07042 for the first body row of a table a function returns with a header row is row 2" $
      errorsOf (calling "headed") [("fn.emet", functions)] >>= (@?= [tooTall 2]),
    testCase "root ADR 0637 I4: G07042 for the first body row of a table a function returns with a header row of empty cells is row 2" $
      errorsOf (calling "blank") [("fn.emet", functions)] >>= (@?= [tooTall 2])
  ]
