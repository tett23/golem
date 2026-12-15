-- | Quotes written with > and fences of quote and prose (root ADR 0696).
module QuoteSpec (tests) where

import Data.List (stripPrefix)
import Data.Text (Text)
import Golem.Parser
import Golem.Parser.AST qualified as A
import Golem.Parser.CST (render)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

fid :: FileId
fid = FileId 0

-- | The blocks of a source without their spans, and its diagnostics.
shapeOf :: Text -> (String, [DiagnosticCode])
shapeOf src =
  let (f, _, ds) = parseAst fid src
   in (eraseSpans (show (A.fileBlocks f)), map diagCode ds)

eraseSpans :: String -> String
eraseSpans input
  | Just rest <- stripPrefix "SrcSpan {" input = eraseSpans (drop 1 (dropWhile (/= '}') rest))
eraseSpans (c : rest)
  | c == '"' || c == '\'' = c : inLiteral c rest
  | otherwise = c : eraseSpans rest
  where
    inLiteral d ('\\' : x : more) = '\\' : x : inLiteral d more
    inLiteral d (x : more)
      | x == d = x : eraseSpans more
      | otherwise = x : inLiteral d more
    inLiteral _ [] = []
eraseSpans [] = []

blocksOf :: Text -> [A.Block]
blocksOf src = let (f, _, _) = parseAst fid src in map A.locValue (A.fileBlocks f)

-- | The inlines of the paragraphs of a quote, without their spans.
quoteParagraphs :: A.Block -> Maybe [[A.Inline]]
quoteParagraphs = \case
  A.Quoted ps -> Just [map A.locValue is | A.Located _ (A.Paragraph is) <- ps]
  _ -> Nothing

isCode :: A.Block -> Bool
isCode = \case
  A.CodeBlock {} -> True
  _ -> False

isQuote :: A.Block -> Bool
isQuote = \case
  A.Quoted {} -> True
  _ -> False

lossless :: Text -> Assertion
lossless src = render (fst (parse fid src)) @?= src

tests :: TestTree
tests =
  testGroup
    "quotes and fences of prose (root ADR 0696)"
    [ testCase "root ADR 0696 I1, I3: parse quoted and fenced prose" $ do
        let marked = "> 山を越え、川を渡る。\n>\n> 夜になるまで歩いた。\n"
            fenced = "```quote\n山を越え、川を渡る。\n\n夜になるまで歩いた。\n```\n"
        mapM_ lossless [marked, fenced]
        -- the two ways give the same paragraphs in the same quote, with no source
        snd (shapeOf marked) @?= []
        snd (shapeOf fenced) @?= []
        map quoteParagraphs (blocksOf marked) @?= [Just [[A.Text "山を越え、川を渡る。"], [A.Text "夜になるまで歩いた。"]]]
        map quoteParagraphs (blocksOf fenced) @?= map quoteParagraphs (blocksOf marked)
        -- the lines of a paragraph are one paragraph, as outside a quote
        map quoteParagraphs (blocksOf "> 一行目\n> 二行目\n") @?= [Just [[A.Text "一行目", A.SoftBreak, A.Text "二行目"]]]
        map quoteParagraphs (blocksOf "```quote\n一行目\n二行目\n```\n") @?= map quoteParagraphs (blocksOf "> 一行目\n> 二行目\n")
        -- inline commands are read as in a paragraph
        map (fmap length . quoteParagraphs) (blocksOf "> [strong: 強い]文。\n") @?= [Just 1]
        case blocksOf "> [strong: 強い]文。\n" of
          [A.Quoted [A.Located _ (A.Paragraph (A.Located _ (A.Command (A.Located _ "strong") [] [_]) : _))]] -> pure ()
          other -> assertFailure (show other)
        -- nothing in a quote starts a block
        map quoteParagraphs (blocksOf "> - 項目ではない\n> # 見出しではない\n") @?= [Just [[A.Text "- 項目ではない", A.SoftBreak, A.Text "# 見出しではない"]]]
        -- a fence of prose makes paragraphs and no quote
        case blocksOf "```prose\n夜になるまで歩いた。\n\n- 散文。\n```\n" of
          [A.ProseFence [A.Located _ (A.Paragraph [A.Located _ (A.Text "夜になるまで歩いた。")]), A.Located _ (A.Paragraph [A.Located _ (A.Text "- 散文。")])]] -> pure ()
          other -> assertFailure (show other)
        -- a fence with no language or another language is code
        map isCode (blocksOf "```\n> 引用ではない\n```\n") @?= [True]
        map isCode (blocksOf "```haskell\nmain = pure ()\n```\n") @?= [True]
        map isCode (blocksOf "```quotes\nx\n```\n") @?= [True]
        -- an escaped > and a > without a space are text
        case blocksOf "\\> 引用ではない\n" of
          [A.Paragraph [A.Located _ (A.Escaped '>'), A.Located _ (A.Text " 引用ではない")]] -> pure ()
          other -> assertFailure (show other)
        map isQuote (blocksOf "\\> 引用ではない\n") @?= [False]
        map isQuote (blocksOf ">引用ではない\n") @?= [False]
        -- a line outside the quote closes it, and a quote line ends a paragraph
        map isQuote (blocksOf "> 引用\n本文\n") @?= [True, False]
        map isQuote (blocksOf "本文\n> 引用\n") @?= [False, True]
        -- the lines of > alone part paragraphs, at the edges too
        map quoteParagraphs (blocksOf ">\n> 一\n>\n>\n> 二\n>\n") @?= [Just [[A.Text "一"], [A.Text "二"]]],
      testCase "root ADR 0696 I1: a quote in a list item and in a body" $ do
        mapM_ lossless ["- 項目\n\n  > 引用\n", "@lang en\n> quote\n"]
        snd (shapeOf "- 項目\n\n  > 引用\n") @?= []
        snd (shapeOf "@lang en\n> quote\n") @?= []
        case blocksOf "@lang en\n> quote\n" of
          [A.Attributed _ (Just (A.Located _ (A.Quoted _)))] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0696 I1: a fence of prose without its closing fence is an error" $ do
        let src = "```quote\n山。\n"
        lossless src
        assertBool "an error" (not (null (snd (shapeOf src))))
    ]
