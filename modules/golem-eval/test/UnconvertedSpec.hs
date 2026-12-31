-- | The marks of what an import could not convert, in the evaluation (root ADR 0834).
module UnconvertedSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Plain (inlineTextWith)
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The text of the paragraphs, with the diagnostics.
result :: Text -> ([(Text, Severity, Text)], [Text])
result src =
  let (ds, r) = evalSource baseCtx src
   in ([(code, diagSeverity d, diagMessage d) | d <- ds, let DiagnosticCode code = diagCode d], [T.concat (map (inlineTextWith (const "")) is) | Paragraph _ is <- resultBodies r])

tests :: TestTree
tests =
  testGroup
    "root ADR 0834 what an import could not convert"
    [ testCase "a mark in a sentence is a warning and a tag in its paragraph" $
        result "これは[unconverted \"\\\\term{ml}\" source=\"main.tex:12:4\"]の論文です。\n"
          @?= ( [("G02827", Warning, "変換できなかった `\\term` が残っています（main.tex:12:4）")],
                ["これは【未変換：`\\term`（main.tex:12:4）】の論文です。"]
              ),
      testCase "a mark over a fence is a warning and a paragraph of the tag" $
        result "前。\n\n@unconverted source=\"main.tex:20:1\"\n```tex\n\\begin{lemma}[小さい補題]\n主張です。\n\\end{lemma}\n```\n\n後。\n"
          @?= ( [("G02827", Warning, "変換できなかった `\\begin{lemma}` が残っています（main.tex:20:1）")],
                ["前。", "【未変換：`\\begin{lemma}`（main.tex:20:1）】", "後。"]
              ),
      testCase "without source the place is not shown" $
        result "[unconverted \"\\\\foo\"]\n" @?= ([("G02827", Warning, "変換できなかった `\\foo` が残っています")], ["【未変換：`\\foo`】"]),
      testCase "a preamble names the classes and the packages, and no command" $
        result "@unconverted\n```tex\n\\documentclass[a4paper]{jsreport}\n\\usepackage{amsmath, graphicx}\n% \\usepackage{gone}\n\\usepackage[dvipdfmx]{color}\n```\n"
          @?= ( [("G02827", Warning, "変換できなかった文書の前置きが残っています。読まなかったクラス: jsreport、読まなかったパッケージ: amsmath、graphicx、color")],
                ["【未変換：文書の前置き】"]
              ),
      testCase "each mark is reported once, in a heading, a slot, a list, a table and a note"
        $ forM_
          [ "# 甲[unconverted \"\\\\a\"]\n",
            "[strong: 甲[unconverted \"\\\\a\"]]\n",
            "- 甲[unconverted \"\\\\a\"]\n",
            "- 甲\n\n  @unconverted\n  ```tex\n  \\a\n  ```\n",
            "| 甲 | [unconverted \"\\\\a|b\"] |\n| --- | --- |\n| 乙 | 丙 |\n",
            "甲[note n]\n\n@note n\n  [unconverted \"\\\\a\"]\n",
            "甲[unconverted \"\\\\a{x\\\n\\\ny}\"]乙\n"
          ]
        $ \src -> assertEqual (T.unpack src) ["G02827"] [code | (code, _, _) <- fst (result src)],
      testCase "the same command twice is two diagnostics" $
        [code | (code, _, _) <- fst (result "[unconverted \"\\\\a\"][unconverted \"\\\\a\"]\n")] @?= ["G02827", "G02827"],
      testCase "a mark without its source is an error" $
        forM_ ["[unconverted]\n", "[unconverted \"\"]\n", "@unconverted\n\n甲\n", "@unconverted\n甲\n"] $ \src ->
          assertBool (show (src, fst (result src))) (or [severity == Error | (_, severity, _) <- fst (result src)]),
      testCase "a mark has the facts of an unfinished output" $
        [diagFacts d | d <- fst (evalSource baseCtx "[unconverted \"\\\\a\"]\n")] @?= [[("unconverted", FactBool True)]],
      testCase "the label and the style over a mark of a fence are those of its paragraph" $ do
        let (ds, r) = evalSource baseCtx {ctxParaStyles = Map.empty} "@label a\n@unconverted\n```tex\n\\a\n```\n"
        [code | d <- ds, let { DiagnosticCode code = diagCode d }] @?= ["G02827"]
        map blockLabel (resultBlocks r) @?= [Just "a"]
    ]
