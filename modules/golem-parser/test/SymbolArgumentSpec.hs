{- | :name as a positional argument of a command that is not built in, and
the : that starts the prose (root ADR 0874). golem-eval, which has the
list of the built-in commands, tests how each of them reads it.
-}
module SymbolArgumentSpec (tests) where

import Control.Monad (forM_)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Parser (parseAst)
import Golem.Parser.AST
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

{- | The codes of the diagnostics of a source and, of each of its commands,
the arguments that are words or Symbols and the text of the prose.
-}
calls :: Text -> ([DiagnosticCode], [([Text], [Text])])
calls src = (map diagCode ds, concatMap (block . locValue) bs)
  where
    (File _ bs, _, ds) = parseAst (FileId 0) src
    block = \case
      Paragraph is -> [(arguments args, map prose slots) | Located _ (Command _ args slots) <- is]
      BlockCommand _ args slot _ -> [(arguments args, maybe [] (pure . prose . locValue) slot)]
      _ -> []
    arguments args = [v | Located _ a <- args, Just v <- [argument a]]
    argument = \case
      Positional (ExprArg (Located _ (ESymbol n))) -> Just (":" <> n)
      Positional (Word w) -> Just w
      Keyword (Located _ k) (ExprArg (Located _ (ESymbol n))) -> Just (k <> "=:" <> n)
      _ -> Nothing
    prose is = T.concat [t | Located _ (Text t) <- is]

-- | The one command of a source without diagnostics: its arguments and prose.
isRead :: Text -> ([Text], [Text]) -> Assertion
isRead src expected = assertEqual (T.unpack src) ([], [expected]) (calls (src <> "\n"))

tests :: TestTree
tests =
  testGroup
    "a Symbol as a positional argument (root ADR 0874)"
    [ testCase "root ADR 0874 I1: a command that is not built in reads :name" $
        forM_ ["my.p", "p", "strong-x", "style-x", "strong.x", "my.strong", "colors", "codes", "toc-x", "note2"] $ \name -> do
          isRead ("[" <> name <> " :em]") ([":em"], [])
          isRead ("[" <> name <> " :em : 本文]") ([":em"], ["本文"])
          isRead ("[" <> name <> " :em: 本文]") ([":em"], ["本文"])
          isRead ("[" <> name <> " :\"文\" : 本文]") ([":文"], ["本文"])
          isRead ("[" <> name <> " a :em :b_c k=:d : 本文]") (["a", ":em", ":b_c", "k=:d"], ["本文"])
          isRead ("@" <> name <> " :em") ([":em"], [])
          isRead ("@" <> name <> " :em : 散文") ([":em"], ["散文"])
          isRead ("@" <> name <> " :em: 散文") ([":em"], ["散文"]),
      testCase "root ADR 0874 I2: a : without a space before it or a literal after it starts the prose" $ do
        forM_ [(pre, post, text) | pre <- ["", " "], post <- ["", " "], text <- ["em", "\"em\"", "文", "1", "-a", "="]] $ \(pre, post, text) ->
          isRead
            ("[my.o" <> pre <> ":" <> post <> text <> "]")
            (if pre == " " && post == "" && text `elem` ["em", "\"em\""] then ([":em"], []) else ([], [text]))
        isRead "[my.o :]" ([], [""])
        isRead "[my.o x:em]" (["x"], ["em"])
        isRead "@my.lead: em" ([], ["em"])
        isRead "@my.lead : em" ([], ["em"])
    ]
