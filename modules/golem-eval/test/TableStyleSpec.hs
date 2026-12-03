-- | @table-style, the table style of a table (root ADR 0526).
module TableStyleSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..), PluginHook (..), noPlugins)
import Golem.Project.Style.Types (Style (..), TableStyleDef (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A context with the table style grid and the CSV t.csv.
ctx :: EvalContext
ctx =
  baseCtx
    { ctxStyle = (ctxStyle baseCtx) {stTableStyles = Map.fromList [("grid", TableStyleDef Map.empty)]},
      ctxAssets = Map.fromList [("t.csv", AssetText (FileId 5) "a,b\n1,2\n")]
    }

-- | The names of the table styles of the tables of a source, with the codes of the diagnostics.
run :: EvalContext -> Text -> ([Maybe Text], [Text])
run c src =
  let (ds, r) = evalSource c src
   in ([tableStyleName t | TableBlock t <- resultBodies r], map diagCodeText ds)

-- | A `|` table and the same as @table, after the attribute lines.
both :: Text -> [Text]
both attrs = [attrs <> "| a | b |\n|---|---|\n| 1 | 2 |\n", attrs <> "@table t.csv\n"]

tests :: TestTree
tests =
  testGroup
    "@table-style (root ADR 0526)"
    [ testCase "root ADR 0526: @table-style gives the name to a | table and to @table" $
        forM_ (both "@table-style grid\n") $
          \src -> run ctx src @?= ([Just "grid"], []),
      testCase "root ADR 0526: the built-in default is a name too" $
        forM_ (both "@table-style default\n") $
          \src -> run ctx src @?= ([Just "default"], []),
      testCase "root ADR 0526 I1: a table without @table-style has no name" $
        forM_ (both "") $
          \src -> run ctx src @?= ([Nothing], []),
      testCase "root ADR 0526: @table-style goes with the other attributes, in any order" $
        run ctx "@caption 表\n@table-style grid\n@nonumber\n| a |\n|---|\n| 1 |\n" @?= ([Just "grid"], []),
      testCase "root ADR 0526 I7: a name that is not there is G02318 for each table, and the table has no name" $ do
        forM_ (both "@table-style none-such\n") $ \src -> run ctx src @?= ([Nothing], ["G02318"])
        let three = "@table-style a\n| a |\n|---|\n| 1 |\n\n@table-style grid\n| a |\n|---|\n| 1 |\n\n@table-style b\n| a |\n|---|\n| 1 |\n\n@table-style c\n@table t.csv\n"
        run ctx three @?= ([Nothing, Just "grid", Nothing, Nothing], ["G02318", "G02318", "G02318"]),
      testCase "root ADR 0526: a second @table-style on a table is G02320 alone, not G02012, each one after the first, and the first is used" $ do
        run ctx "@table-style grid\n@table-style default\n| a |\n|---|\n| 1 |\n" @?= ([Just "grid"], ["G02320"])
        run ctx "@table-style grid\n@table-style default\n@table-style grid\n@table t.csv\n" @?= ([Just "grid"], ["G02320", "G02320"]),
      testCase "root ADR 0526: a second @table-style is G02320 even when the first is G02318" $
        run ctx "@table-style none-such\n@table-style grid\n| a |\n|---|\n| 1 |\n" @?= ([Nothing], ["G02318", "G02320"]),
      testCase "root ADR 0526: @table-style whose argument is not one name is G02319, and it is dropped" $
        forM_ ["@table-style\n", "@table-style grid default\n", "@table-style name=grid\n", "@table-style [= \"grid\"]\n"] $ \attr ->
          run ctx (attr <> "| a |\n|---|\n| 1 |\n") @?= ([Nothing], ["G02319"]),
      testCase "root ADR 0526: a dropped @table-style leaves the next one as the first" $
        run ctx "@table-style\n@table-style grid\n| a |\n|---|\n| 1 |\n" @?= ([Just "grid"], ["G02319"]),
      testCase "root ADR 0526: @table-style on a block that is not a table is G02013" $ do
        snd (run ctx "@table-style grid\n本文\n") @?= ["G02013"]
        snd (run ctx "@table-style grid\n- 項目\n") @?= ["G02013"],
      testCase "root ADR 0526 I7: a table a filter returns with a name that is not there is G02318 for each, and has no name" $ do
        let named n = Block (mkSpan (FileId 1) 0 1) Nothing Nothing (TableBlock ((plainTable [AlignDefault] [[Text (mkSpan (FileId 1) 0 1) "a"]] []) {tableStyleName = Just n}))
            hook = noPlugins {phApplyFilters = \_ (Document f bs) -> Right (Document f (bs <> [named "none-such", named "grid", named "other"]), [])}
        run ctx {ctxPlugins = hook} "本文\n" @?= ([Nothing, Just "grid", Nothing], ["G02318", "G02318"])
    ]
