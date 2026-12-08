{- | Keyword arguments of calls in the expression context (root ADR 0613,
root ADR 0618): the values the functions take, and the errors of the
calls (G02077, G02119, G02120, G02121), with their sites and their
order. The functions here are written in Haskell; golem-driver tests a
pub fn of a .emet.
-}
module ExprKeywordSpec (tests) where

import Data.List (permutations)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Eval.Functions
import Golem.Eval.Value
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | yen n tax unit, as the example of root ADR 0613.
yen :: Integer -> Bool -> Text -> Text
yen n tax unit = T.pack (show n) <> unit <> (if tax then "（税込）" else "")

-- | The .emet of the tests; with @trap@, every function fails when it is called.
namespace :: Bool -> FunctionNamespace
namespace trap =
  emptyNamespace
    { fnExpr =
        Map.fromList
          [ ( "yen",
              ExprFunction (Params [ArgNat] Nothing [KeywordParam "tax" ArgBool (VBool True), KeywordParam "unit" ArgString (VString "円")]) ArgString "" $ called $ \case
                [VNat n, VBool tax, VString unit] -> Right (VString (yen (toInteger n) tax unit))
                vs -> Left (T.pack (show vs))
            ),
            ( "sum",
              ExprFunction (Params [] (Just ArgNat) [KeywordParam "scale" ArgNat (VNat 1)]) ArgNat "" $ called $ \case
                [VArray xs, VNat k] -> Right (VNat (k * sum [n | VNat n <- xs]))
                vs -> Left (T.pack (show vs))
            ),
            ( "card",
              ExprFunction (Params [ArgString] Nothing [KeywordParam "a" ArgNat (VNat 0), KeywordParam "b" ArgBool (VBool False), KeywordParam "c" ArgString (VString "")]) ArgString "" $ called $ \case
                [VString s, VNat a, VBool b, VString c] -> Right (VString (s <> ":" <> T.pack (show a) <> ":" <> (if b then "T" else "F") <> ":" <> c))
                vs -> Left (T.pack (show vs))
            ),
            ("Box", ExprConstructor (Params [ArgTypeVar 0] Nothing []) (ArgAdt boxType [ArgTypeVar 0]) "Box" (boxType <> "\tBox"))
          ]
    }
  where
    boxType = "functions/book.emet#Box"
    called f vs sp
      | trap = Left (diagnostic "G99999" Error sp "called")
      | otherwise = either (Left . diagnostic "G99998" Error sp) Right (f vs)

ctxWith :: Bool -> EvalContext
ctxWith trap = baseCtx {ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" (namespace trap)) False Set.empty}

prefix :: Text
prefix = "@import functions/book.emet * as book\n\n"

-- | The diagnostics, sorted, of a source after the @import.
diagnosticsOf :: Bool -> Text -> [Diagnostic]
diagnosticsOf trap body = sortDiagnostics (fst (evalSource (ctxWith trap) (prefix <> body)))

-- | The codes, when every function fails if called: an error of the call leaves no G99999.
callErrors :: Text -> [Text]
callErrors = map diagCodeText . diagnosticsOf True

-- | The texts of the paragraphs, and the diagnostics.
textsOf :: Text -> ([Text], [Text])
textsOf body =
  let (ds, r) = evalSource (ctxWith False) (prefix <> body)
   in ([t | Block _ _ _ (Paragraph _ is) <- resultBlocks r, Text _ t <- is], map diagCodeText ds)

-- | The offset of the first occurrence of a needle in a source after the @import (ASCII before it).
offset :: Text -> Text -> Int
offset body needle = T.length prefix + T.length (fst (T.breakOn needle body))

site :: Diagnostic -> (Text, Int, Int)
site d = (diagCodeText d, spanStart (diagSpan d), spanEnd (diagSpan d))

-- | The keyword arguments of the expressions of a source after the @import, in the order written.
keywordsOf :: Text -> [A.Located (A.Name, A.Located A.Expr)]
keywordsOf body =
  let (A.File _ bs, _, _) = parseAst (FileId 1) (prefix <> body)
   in concat [concatMap inExpr [e | A.Located _ (A.Expr e) <- is] | A.Located _ (A.Paragraph is) <- bs]
  where
    inExpr (A.Located _ e) = case e of
      A.ECall _ xs kws -> concatMap inExpr xs <> concatMap (\kw -> kw : inExpr (snd (A.locValue kw))) kws
      A.EArray xs -> concatMap inExpr xs
      A.EBinary _ a b -> inExpr a <> inExpr b
      _ -> []

tests :: TestTree
tests =
  testGroup
    "keyword arguments of expression calls (root ADR 0613, root ADR 0618)"
    [ testCase "root ADR 0613 I1, I10: the keyword arguments written take their values, the others their defaults, in the order of the signature" $ do
        textsOf "[= book.yen(1000)]\n" @?= ([yen 1000 True "円"], [])
        textsOf "[= book.yen(1000, tax=false)]\n" @?= ([yen 1000 False "円"], [])
        textsOf "[= book.yen(1000, tax=false, unit=\"ドル\")]\n" @?= ([yen 1000 False "ドル"], [])
        textsOf "[= book.yen(1000, tax = 1 > 2)]\n" @?= ([yen 1000 False "円"], [])
        textsOf "[= book.sum()]\n" @?= (["0"], [])
        textsOf "[= book.sum(1, 2, 3, scale=2)]\n" @?= (["12"], []),
      testCase "root ADR 0613 I2: the order of the keyword arguments changes neither the value nor the diagnostics" $ do
        let two = ["tax=false", "unit=\"ドル\""]
            three = ["a=2", "b=true", "c=\"x\""]
            call f first kws = "[= book." <> f <> "(" <> T.intercalate ", " (first : kws) <> ")]\n"
        mapM_ (\kws -> textsOf (call "yen" "1000" kws) @?= ([yen 1000 False "ドル"], [])) (permutations two)
        mapM_ (\kws -> textsOf (call "card" "\"s\"" kws) @?= (["s:2:T:x"], [])) (permutations three)
        mapM_ (\kws -> textsOf (call "card" "\"s\"" kws) @?= (["s:0:T:x"], [])) (permutations (drop 1 three)),
      testCase "root ADR 0613 I4, root ADR 0618: a keyword argument the signature has not is G02119 at its name, and the function is not called" $ do
        let body = "[= book.yen(1000, rate=1)]\n"
        map site (diagnosticsOf True body) @?= [("G02119", offset body "rate", offset body "rate" + 4)]
        [(spanStart sp, spanEnd sp) | d <- diagnosticsOf True body, let { sp = diagSpan d }] @?= [(spanStart (A.keywordNameSpan kw), spanEnd (A.keywordNameSpan kw)) | kw <- keywordsOf body]
        map diagMessage (diagnosticsOf True body) @?= ["シグネチャにないキーワード引数です: rate（book.yen のキーワード引数: tax、unit）"],
      testCase "root ADR 0613 I4, I14: two unknown keyword arguments are two G02119, in the order of the call" $ do
        let body = "[= book.yen(1000, rate=1, cur = 2)]\n"
        map site (diagnosticsOf True body) @?= [("G02119", offset body "rate", offset body "rate" + 4), ("G02119", offset body "cur", offset body "cur" + 3)],
      testCase "root ADR 0613 I4: a keyword argument of a built-in function or a constructor is G02119, which takes none" $ do
        let messages body = [(diagCodeText d, diagMessage d) | d <- diagnosticsOf True body]
        messages "[= sqrt(4, x=1)]\n" @?= [("G02119", "シグネチャにないキーワード引数です: x（sqrt はキーワード引数を取りません）")]
        map fst (messages "[= round(2.5, x=1, y=2)]\n") @?= ["G02119", "G02119"]
        map fst (messages "[= FontTag.Tag(\"liga\", x=1)]\n") @?= ["G02119"]
        messages "[= book.Box(1, x=1)]\n" @?= [("G02119", "シグネチャにないキーワード引数です: x（book.Box はキーワード引数を取りません）")],
      testCase "root ADR 0613 I5: a name written k times is k - 1 G02077, each at the whole keyword argument, and the function is not called" $ do
        let body = "[= book.yen(1000, tax=false, tax=true)]\n"
        map site (diagnosticsOf True body) @?= [("G02077", offset body "tax=true", offset body "tax=true" + 8)]
        callErrors "[= book.yen(1000, tax=false, tax=true, tax=false)]\n" @?= ["G02077", "G02077"]
        callErrors "[= book.yen(1000, rate=1, rate=2)]\n" @?= ["G02119", "G02119", "G02077"]
        callErrors "[= sqrt(4, x=1, x=2)]\n" @?= ["G02119", "G02119", "G02077"],
      testCase "root ADR 0613 I5: only the first value of a name written twice is checked" $
        callErrors "[= book.yen(1000, tax=false, tax=1)]\n" @?= ["G02077"],
      testCase "root ADR 0613 I6: a value whose type does not fit is G02121 at the value, with the name in the message" $ do
        let body = "[= book.yen(1000, tax=1)]\n"
            ds = diagnosticsOf True body
        map site ds @?= [("G02121", offset body "1)", offset body "1)" + 1)]
        map diagMessage ds @?= ["引数の型が合いません: book.yen のキーワード引数 tax は Bool を求めますが、自然数です"],
      testCase "root ADR 0613 I7: G02120 depends on the number of the positional arguments alone" $ do
        callErrors "[= book.yen(tax=false)]\n" @?= ["G02120"]
        callErrors "[= book.yen(1000, 2000, tax=false)]\n" @?= ["G02120"]
        sequence_
          [ (callErrors src == ["G02120"]) @?= (n /= 1)
          | n <- [0 .. 3 :: Int],
            kws <- [[], ["tax=false"], ["unit=\"x\"", "tax=true"]],
            let src = "[= book.yen(" <> T.intercalate ", " (replicate n "1000" <> kws) <> ")]\n"
          ],
      testCase "root ADR 0613 I8: a comparison in the parentheses is a positional argument" $
        callErrors "[= book.yen(1000 == 1000)]\n" @?= ["G02121"],
      testCase "root ADR 0613 I14: the diagnostics of a call are the same twice, in the order of the call" $ do
        let body = "[= book.yen(\"x\", rate=1, tax=1, tax=false, cur=2)]\n\n[= book.card(\"s\", c=1, a=true)]\n"
            raw = fst (evalSource (ctxWith True) (prefix <> body))
        raw @?= fst (evalSource (ctxWith True) (prefix <> body))
        map site raw
          @?= [ ("G02121", offset body "book.yen", offset body "book.yen" + T.length "book.yen(\"x\", rate=1, tax=1, tax=false, cur=2)"),
                ("G02119", offset body "rate", offset body "rate" + 4),
                ("G02121", offset body "1, tax=false", offset body "1, tax=false" + 1),
                ("G02077", offset body "tax=false", offset body "tax=false" + 9),
                ("G02119", offset body "cur", offset body "cur" + 3),
                ("G02121", offset body "1, a=", offset body "1, a=" + 1),
                ("G02121", offset body "true)", offset body "true)" + 4)
              ],
      testCase "root ADR 0613 I10: calls without keyword arguments are as before" $ do
        callErrors "[= book.yen()]\n" @?= ["G02120"]
        callErrors "[= book.yen(\"x\")]\n" @?= ["G02121"]
        callErrors "[= book.yen(undefined1, undefined2)]\n" @?= ["G02002"]
        callErrors "[= sqrt(\"x\")]\n" @?= ["G02001"]
    ]
