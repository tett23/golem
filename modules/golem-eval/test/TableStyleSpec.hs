-- | @style, the table style of a table (root ADR 0526).
module TableStyleSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..), PluginHook (..), noPlugins)
import Golem.Project.Style.Types (LineBreaks (JoinLines), Style (..), TableStyleDef (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A context with the table style grid and the CSV t.csv.
ctx :: EvalContext
ctx =
  baseCtx
    { ctxStyle = (ctxStyle baseCtx) {stTableStyles = Map.fromList [("grid", TableStyleDef Map.empty)]},
      ctxParaStyles = Map.singleton "grid" JoinLines,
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
    "@style (root ADR 0526)"
    [ testCase "root ADR 0542 I1: style selects the table style for both table syntaxes" $
        forM_ (both "@style grid\n") $
          \src -> run ctx src @?= ([Just "grid"], []),
      testCase "root ADR 0583 I2: a Symbol selects the table style in both table syntaxes" $
        forM_ [":grid", ":\"grid\""] $ \name ->
          forM_ (both ("@style " <> name <> "\n")) $ \src ->
            run ctx src @?= ([Just "grid"], []),
      testCase "root ADR 0542 I1: the same name can refer to a paragraph style and a table style" $ do
        let (diagnostics, result) = evalSource ctx "@style grid\n本文。\n\n@style grid\n| a |\n|---|\n| b |\n"
        map diagCodeText diagnostics @?= []
        [style | Paragraph style _ <- resultBodies result] @?= [Just "grid"]
        [tableStyleName table | TableBlock table <- resultBodies result] @?= [Just "grid"],
      testCase "root ADR 0542 I1: a duplicate style reports each extra occurrence and uses the last" $
        forM_ (both "@style grid\n@style default\n@style grid\n") $ \src ->
          run ctx src @?= ([Just "grid"], ["G02012", "G02012"]),
      testCase "root ADR 0542 I1: explicitly mixing a table and a paragraph reports a body error" $
        snd (run ctx "@style grid\n:::\n本文。\n\n| a |\n|---|\n| b |\n:::\n") @?= ["G02013"],
      testCase "root ADR 0526: @style gives the name to a | table and to @table" $
        forM_ (both "@style grid\n") $
          \src -> run ctx src @?= ([Just "grid"], []),
      testCase "root ADR 0526: the built-in default is a name too" $
        forM_ (both "@style default\n") $
          \src -> run ctx src @?= ([Just "default"], []),
      testCase "root ADR 0526 I1: a table without @style has no name" $
        forM_ (both "") $
          \src -> run ctx src @?= ([Nothing], []),
      testCase "root ADR 0526: @style goes with the other attributes, in any order" $
        forM_ (both "@caption 表\n@style grid\n@nonumber\n") $
          \src -> run ctx src @?= ([Just "grid"], []),
      testCase "root ADR 0526 I7: a name that is not there is G02318 for each table, and the table has no name" $ do
        forM_ (both "@style none-such\n") $ \src -> run ctx src @?= ([Nothing], ["G02318"])
        let three = "@style a\n| a |\n|---|\n| 1 |\n\n@style grid\n| a |\n|---|\n| 1 |\n\n@style b\n| a |\n|---|\n| 1 |\n\n@style c\n@table t.csv\n"
        run ctx three @?= ([Nothing, Just "grid", Nothing, Nothing], ["G02318", "G02318", "G02318"]),
      testCase "root ADR 0526: @style whose argument is not one name is G02319, and it is dropped" $
        forM_ ["@style\n", "@style grid default\n", "@style name=grid\n", "@style [= \"grid\"]\n"] $ \attr ->
          run ctx (attr <> "| a |\n|---|\n| 1 |\n") @?= ([Nothing], ["G02319"]),
      testCase "root ADR 0542 I1: the former keyword is unknown in a manuscript" $
        snd (run ctx "@table-style grid\n| a |\n|---|\n| b |\n") @?= ["G02009", "G02011"],
      testCase "root ADR 0526 I7: a table a filter returns with a name that is not there is G02318 for each, and has no name" $ do
        let named n = Block (mkSpan (FileId 1) 0 1) Nothing Nothing (TableBlock ((plainTable [AlignDefault] [[Text (mkSpan (FileId 1) 0 1) "a"]] []) {tableStyleName = Just n}))
            hook = noPlugins {phApplyFilters = \h _ (Document f bs) -> Right (Document f (bs <> [named "none-such", named "grid", named "other"]), [], h)}
        run ctx {ctxPlugins = hook} "本文\n" @?= ([Nothing, Just "grid", Nothing], ["G02318", "G02318"])
    ]
