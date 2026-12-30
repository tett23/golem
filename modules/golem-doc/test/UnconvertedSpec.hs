-- | How a mark of what an import could not convert is named (root ADR 0834).
module UnconvertedSpec (tests) where

import Control.Monad (forM_)
import Data.Text qualified as T
import Golem.Doc.IR (Inline, InlineF (..))
import Golem.Doc.Plain (inlineTextWith)
import Golem.Doc.Unconverted
import Golem.Syntax.Span (FileId (..), mkSpan)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "root ADR 0834 unconverted"
    [ testCase "a mark is named by the command or the environment it starts with, or by its kind" $
        forM_
          [ ("\\term{ml}", "`\\term`"),
            ("\\研究室{佐藤}", "`\\研究室`"),
            ("\\begin{lemma}[甲]\\foo\\end{lemma}", "`\\begin{lemma}`"),
            ("\\begin{定理}甲\\end{定理}", "`\\begin{定理}`"),
            ("% 注釈\n\\foo", "`\\foo`"),
            ("\\\\[2pt]", "`\\\\`"),
            ("% 甲\n\\documentclass{a}", "文書の前置き"),
            ("@[youtube](abc)\n", "埋め込み"),
            ("}", "読めない文字")
          ]
          $ \(raw, name) -> assertEqual (T.unpack raw) name (unconvertedName raw),
      testCase "the commands of a rest are each named once, without those in a comment" $
        unconvertedCommands "\\a{b}\\begin{x}\\a% \\c\n\\end{x}\\d" @?= ["\\a", "\\begin{x}", "\\d"],
      testCase "the words of a tag are between brackets in a copy of a title, without the style" $ do
        let sp = mkSpan (FileId 0) 0 1
            title = [Text sp "甲", unconvertedInline sp "\\foo{a}" (Just "a.tex:1:2")] :: [Inline]
            copied = unconvertedAsText title
        T.concat (map (inlineTextWith (const "")) copied) @?= "甲【未変換：`\\foo`（a.tex:1:2）】"
        length [() | CharStyle {} <- copied] @?= 0
    ]
