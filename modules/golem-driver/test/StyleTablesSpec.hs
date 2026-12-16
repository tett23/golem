{- | @style before a block command of .emet whose output is one table
(root ADR 0635): the name is the table style of the table, and a table
written in the source with the same @style gives the same.
-}
module StyleTablesSpec (styleTablesTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), SourceFile (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The table styles grid (that of [tables]) and personal, and the paragraph style small.
style :: BS.ByteString
style =
  horizontalStyle
    <> "\n[tables]\ntable-style = \"grid\"\n\n[table-styles.grid]\nrows = { weight = \"0.3pt\" }\n\n[table-styles.personal]\ncolumns = false\n\n[paragraph-styles.small]\n"

-- | Block commands of .emet: one table, one paragraph, a table and a paragraph, nothing.
functions :: BS.ByteString
functions =
  TE.encodeUtf8 . T.unlines $
    [ "import Golem.Inline",
      "import Golem.Block",
      "",
      "pub block \"t\" t :: Blocks",
      "t = one",
      "",
      "pub block \"p\" p :: Blocks",
      "p = [Block.Paragraph Nothing (Inline.text \"x\")]",
      "",
      "pub block \"tp\" tp :: Blocks",
      "tp = one ++ [Block.Paragraph Nothing (Inline.text \"x\")]",
      "",
      "pub block \"none\" none :: Blocks",
      "none = []",
      "",
      "one :: Blocks",
      "one = [Block.TableBlock (Block.Table [Block.AlignDefault] [Block.ColumnAuto] Nothing False Nothing [Inline.text \"h\"] [[Inline.text \"a\"]])]"
    ]

-- | The blocks of a.gm and the codes of the diagnostics of the project.
run :: Text -> IO ([BlockBody], [Text])
run source = withSystemTempDirectory "golem-style-tables" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm"], tmTargets = ["html"]}))
  BS.writeFile (tmp </> "style.toml") style
  writeFiles tmp [("a.gm", TE.encodeUtf8 ("@import fn.emet * as r\n\n" <> source)), ("fn.emet", functions)]
  r <- build (defaultOptions tmp) {optCheckOnly = True, optTargets = Just [TargetHtml]}
  e <- evaluateProject Dev tmp >>= either (const (assertFailure "the project does not load")) pure
  let bs = concat [maybe [] (map blockBody . docBlocks . erDocument) (Map.lookup fid (evResults e)) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm"]
  pure (bs, [c | DiagnosticCode c <- map diagCode (brDiagnostics r)])

-- | The table style names of the tables.
tableStyles :: [BlockBody] -> [Maybe Text]
tableStyles bs = [tableStyleName t | TableBlock t <- bs]

-- | A table as @r.t returns it, written in the source.
written :: Text
written = "| h |\n|---|\n| a |\n"

styleTablesTests :: TestTree
styleTablesTests =
  testGroup
    "@style before a block command that returns one table (root ADR 0635)"
    [ testCase "root ADR 0635 I1, I3: @style personal on a function's table is the table style personal, as on a table of the source" $ do
        (bs, ds) <- run "@style personal\n@r.t\n"
        (bs', ds') <- run ("@style personal\n" <> written)
        tableStyles bs @?= [Just "personal"]
        ds @?= []
        (tableStyles bs, ds) @?= (tableStyles bs', ds'),
      testCase "root ADR 0635 I2, I3: @style of an unknown name on a function's table is one G02318, and the table that of [tables]" $ do
        (bs, ds) <- run "@style nosuch\n@r.t\n"
        (bs', ds') <- run ("@style nosuch\n" <> written)
        ds @?= ["G02318"]
        tableStyles bs @?= [Nothing]
        (tableStyles bs, ds) @?= (tableStyles bs', ds'),
      testCase "root ADR 0635 I4: @style small on a function's paragraph is the paragraph style small" $ do
        (bs, ds) <- run "@style small\n@r.p\n"
        ds @?= []
        [styleRefName <$> s | Paragraph s _ <- bs] @?= [Just "small"],
      testCase "root ADR 0635 I3: @style on a function's table and paragraph, in a body between ::: lines, is G02013, as on a table and a paragraph of the source" $ do
        (bs, ds) <- run "@style personal\n:::\n@r.tp\n\n:::\n"
        (_, ds') <- run ("@style personal\n:::\n" <> written <> "\nx\n:::\n")
        ds @?= ["G02013"]
        ds @?= ds'
        (tableStyles bs, [s | Paragraph s _ <- bs]) @?= ([Nothing], [Nothing]),
      testCase "root ADR 0635 I3: @style on a function that returns nothing is G02046" $ do
        (_, ds) <- run "@style personal\n@r.none\n"
        ds @?= ["G02046"],
      testCase "root ADR 0635 I4: a function's table without @style keeps no table style and gives no diagnostic" $ do
        (bs, ds) <- run "@r.t\n"
        ds @?= []
        tableStyles bs @?= [Nothing]
    ]
