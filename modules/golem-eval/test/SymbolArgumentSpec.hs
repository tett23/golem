{- | :name as a positional argument (root ADR 0874): the value that a
function of .emet takes, how each built-in command reads it, and the
built-in names that the grammar lists.
-}
module SymbolArgumentSpec (tests) where

import Control.Monad (forM_)
import Data.List (sort, (\\))
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.IR
import Golem.Eval.Builtin (allBuiltins, builtinBlockCommands, builtinName)
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Eval.Functions
import Golem.Eval.Value
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Syntax
import Peg.Grammar qualified as Grammar
import Peg.Grammar.Parser (parseGrammar)
import Support
import Test.Tasty
import Test.Tasty.HUnit

{- | functions/my.emet: m takes a Symbol, p a Symbol and prose, o prose
alone, k a Symbol by its keyword and prose; the block commands b a Symbol,
lead a Symbol and prose.
-}
my :: FunctionNamespace
my =
  emptyNamespace
    { fnInline = Map.fromList [("m", inline symbol 0), ("p", inline symbol 1), ("o", inline noParams 1), ("k", inline (Params [] Nothing [KeywordParam "role" ArgSymbol (VSymbol "none")]) 1)],
      fnBlock = Map.fromList [("b", block False), ("lead", block True)]
    }
  where
    symbol = Params [ArgSymbol] Nothing []
    inline params slots = InlineFunction params slots "" (\vs written sp -> Right (Text sp (foldMap shown vs) : concat written))
    block prose = BlockFunction symbol prose False "" (\vs written _ sp -> Right [Block sp Nothing Nothing (Paragraph Nothing (Text sp (foldMap shown vs) : concat written))])
    shown = \case
      VSymbol n -> "<" <> n <> ">"
      _ -> "?"

ctx :: EvalContext
ctx = baseCtx {ctxFunctions = FunctionTable (Map.singleton "functions/my.emet" my) False Set.empty}

-- | The text of the paragraphs of a call, and the codes of its diagnostics.
called :: Text -> ([Text], [Text])
called src = (sort (map diagCodeText ds), [T.concat [t | Text _ t <- is] | Paragraph _ is <- resultBodies r])
  where
    (ds, r) = evalSource ctx (imports <> src <> "\n")
    imports = "@import functions/my.emet * as my\n@import functions/my.emet { m, p, o, k, b, lead }\n\n"

-- | The tree of a source without its spans, and the codes of its diagnostics.
tree :: Text -> ([DiagnosticCode], String)
tree src = (map diagCode ds, withoutSpans bs)
  where
    (A.File _ bs, _, ds) = parseAst (FileId 1) src

withoutSpans :: [A.Located A.Block] -> String
withoutSpans = erase . show
  where
    erase s@(c : rest)
      | take 9 s == "SrcSpan {" = erase (drop 1 (dropWhile (/= '}') s))
      | otherwise = c : erase rest
    erase [] = []

-- | The literals of a rule that is one choice of them.
grammarNames :: Text -> IO [Text]
grammarNames name = do
  source <- TIO.readFile "../golem-parser/grammar/Golem.hpeg"
  grammar <- either (fail . show) pure (parseGrammar source)
  case [map Grammar.itemExpr (Grammar.altItems alt) | rule <- Grammar.grammarRules grammar, Grammar.ruleName rule == name, alt <- Grammar.ruleAlts rule] of
    [[Grammar.EGroup choices]] -> mapM literal choices
    other -> fail (T.unpack name <> ": expected one choice, found " <> show other)
  where
    literal = \case
      [item] | Grammar.ELit text _ <- Grammar.itemExpr item -> pure text
      items -> fail (T.unpack name <> ": expected a literal, found " <> show items)

symbolInline, symbolBlock :: [Text]
symbolInline = ["style", "color"]
symbolBlock = ["style-def", "style", "master", "frame", "separator"]

tests :: TestTree
tests =
  testGroup
    "a Symbol as a positional argument (root ADR 0874)"
    [ testCase "root ADR 0874 I1: :name passes what [= :name] at its place passes, by a namespace and by a listed name" $
        forM_ ["my.", ""] $ \ns -> do
          let same written explicit expected = do
                assertEqual (T.unpack explicit) expected (called explicit)
                assertEqual (T.unpack written) expected (called written)
              i s = "[" <> ns <> s <> "]"
              b s = "@" <> ns <> s
          same (i "m :em") (i "m [= :em]") ([], ["<em>"])
          forM_ ["p :em : 本文", "p :em: 本文", "p :em:本文"] $ \s -> same (i s) (i "p [= :em]: 本文") ([], ["<em>本文"])
          forM_ ["p :\"文\" : 本文", "p :\"文\": 本文"] $ \s -> same (i s) (i "p [= :\"文\"]: 本文") ([], ["<文>本文"])
          same (i "k role=:em : 本文") (i "k role=[= :em]: 本文") ([], ["<em>本文"])
          same (b "b :em") (b "b [= :em]") ([], ["<em>"])
          forM_ ["lead :em : 散文", "lead :em: 散文"] $ \s -> same (b s) (b "lead [= :em]: 散文") ([], ["<em>散文"])
          -- one Symbol too many, and no prose
          same (i "o :em") (i "o [= :em]") (["G02120", "G02122"], [""])
          same (i "m :em :em") (i "m [= :em] [= :em]") (["G02120"], [""]),
      testCase "root ADR 0874 I2: the prose of a function without a space before the : or a literal after it" $
        forM_ ["my.", ""] $ \ns ->
          forM_ [("o: em", "em"), ("o:em", "em"), ("o : em", "em"), ("o :文", "文"), ("o :1", "1")] $ \(s, text) ->
            assertEqual (T.unpack (ns <> s)) ([], [text]) (called ("[" <> ns <> s <> "]")),
      testCase "root ADR 0874 I3: each built-in inline command reads :name as before" $
        forM_ (map builtinName allBuiltins) $ \name -> do
          let command args slot = [located (A.Paragraph [located (A.Command (located name) args [[located (A.Text slot)]])])]
              expected
                | name == "math" = [located (A.Paragraph [located (A.MathInline "em: 本")])]
                -- what is hidden stays out of the tree
                | name == "hide" = [located (A.Paragraph [located (A.Command (located name) [] [[located A.ErrorInline]])])]
                | name `elem` symbolInline = command [symbolArgument] "本"
                | otherwise = command [] "em: 本"
          assertEqual (T.unpack name) ([], withoutSpans expected) (tree ("[" <> name <> " :em: 本]\n")),
      testCase "root ADR 0874 I3: each built-in block command reads :name as before" $
        forM_ builtinBlockCommands $ \name -> do
          let command args slot = [located (A.BlockCommand (located name) args slot [])]
              expected
                | name `elem` symbolBlock = ([], withoutSpans (command [symbolArgument] Nothing))
                | name `elem` ["caption", "toc-title"] = ([], withoutSpans (command [located (A.Positional (A.Word ":em"))] Nothing))
                | otherwise = ([DiagnosticCode "G01010"], withoutSpans [located A.ErrorBlock])
          assertEqual (T.unpack name) expected (tree ("@" <> name <> " :em\n")),
      testCase "root ADR 0874 I6: the built-in names of the grammar are those of the evaluation" $ do
        inlineNames <- grammarNames "BuiltinInlineName"
        blockNames <- grammarNames "BuiltinBlockName"
        sort inlineNames @?= sort (map builtinName allBuiltins)
        sort blockNames @?= sort builtinBlockCommands
        -- the first literal that matches is taken, so a name stands before its beginnings
        forM_ [inlineNames, blockNames] $ \names ->
          [(a, b) | (i, a) <- zip [0 :: Int ..] names, b <- drop (i + 1) names, a `T.isPrefixOf` b] @?= []
        symbolInlineNames <- grammarNames "SymbolInlineName"
        symbolBlockNames <- grammarNames "SymbolBlockName"
        (symbolInlineNames \\ inlineNames, symbolBlockNames \\ blockNames) @?= ([], [])
    ]
  where
    located :: a -> A.Located a
    located = A.Located (mkSpan (FileId 1) 0 0)
    symbolArgument = located (A.Positional (A.ExprArg (located (A.ESymbol "em"))))
