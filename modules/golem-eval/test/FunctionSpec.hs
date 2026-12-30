{- | The table of the functions of .emet in a .gm (docs/adr/0162): the
namespaces of @import, the values a function takes from .gm and the
errors of the .gm side (G02119 to G02123), the expression context, and a
.emet that could not be loaded. The functions here are written in
Haskell; golem-driver tests the ones of .emet.
-}
module FunctionSpec (tests) where

import Control.Monad.State.Strict (modify')
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..), St (..), Usage (..))
import Golem.Eval.Functions
import Golem.Eval.Value
import Golem.Parser (parseAst)
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The .emet of the tests: functions/book.emet.
book :: FunctionNamespace
book =
  FunctionNamespace
    { fnInline =
        Map.fromList
          [ ("tax-included", InlineFunction (Params [ArgNat] Nothing []) 0 "" (\vs _ sp -> Right [Text sp (shown vs)])),
            ("price", InlineFunction (Params [ArgNat] Nothing [KeywordParam "tax" ArgBool (VBool True), KeywordParam "unit" ArgString (VString "円")]) 0 "" (\vs _ sp -> Right [Text sp (shown vs)])),
            ("tags", InlineFunction (Params [ArgString] (Just ArgString) []) 0 "" (\vs _ sp -> Right [Text sp (shown vs)])),
            ("emph-twice", InlineFunction noParams 1 "" (\_ slots sp -> Right [CharStyle sp "strong" (concat slots)])),
            ("boxed", InlineFunction (Params [] Nothing [KeywordParam "box" (ArgAdt boxType [ArgInt]) (VPublicAdt boxType [ArgInt] boxConstructor [VInt 0])]) 0 "" (\vs _ sp -> Right [Text sp (shown vs)])),
            ("styled", InlineFunction noParams 0 "" (\_ _ sp -> Right [CharStyle sp "nonexistent" [Text sp "x"]]))
          ],
      fnBlock =
        Map.fromList
          [ ("word-table", BlockFunction (Params [ArgString] Nothing []) False True "" (\_ _ body _ -> Right body)),
            ("stage-direction", BlockFunction noParams True False "" (\_ mProse _ sp -> Right [Block sp Nothing Nothing (Paragraph Nothing (fromMaybe [] mProse))])),
            ("box", BlockFunction (Params [ArgString] Nothing []) True True "" (\_ mProse body sp -> Right (Block sp Nothing Nothing (Paragraph Nothing (fromMaybe [] mProse)) : body))),
            ("rule", BlockFunction noParams False False "" (\_ _ _ sp -> Right [Block sp Nothing Nothing (Paragraph Nothing [Text sp "―"])])),
            ("two-separators", BlockFunction noParams False False "" (\_ _ _ sp -> Right [Block sp Nothing Nothing (Separator "scene"), Block sp Nothing Nothing (Separator "rule")])),
            ("styled", BlockFunction noParams False False "" (\_ _ _ sp -> Right [Block sp Nothing Nothing (Paragraph (Just "nonexistent") [Text sp "x"])]))
          ],
      fnExpr =
        Map.fromList
          [ ("total", ExprFunction (Params [ArgList ArgNat] Nothing []) ArgNat "" (\vs _ -> Right (VNat (sum [n | VArray xs <- vs, VNat n <- xs])))),
            ("Box", ExprConstructor (Params [ArgTypeVar 0] Nothing []) (ArgAdt boxType [ArgTypeVar 0]) "Box" boxConstructor),
            ("sum", ExprFunction (Params [] (Just ArgNat) []) ArgNat "" (\vs _ -> Right (VNat (sum [n | VArray xs <- vs, VNat n <- xs]))))
          ],
      fnOthers = Map.fromList [("helper", "pub だけの関数です")]
    }
  where
    boxType = "functions/book.emet#Box"
    boxConstructor = boxType <> "\tBox"
    shown = foldMap valueShown
    valueShown = \case
      VNat n -> "N" <> tshow n
      VInt n -> "I" <> tshow n
      VString t -> "S" <> t <> ";"
      VBool b -> if b then "T" else "F"
      VArray xs -> "[" <> foldMap valueShown xs <> "]"
      VPublicAdt _ _ _ xs -> foldMap valueShown xs
      _ -> "?"
    tshow :: (Show a) => a -> Text
    tshow = Data.Text.pack . show

functionCtx :: EvalContext
functionCtx = baseCtx {ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" book) False Set.empty, ctxCharStyles = Set.singleton "strong"}

withImport :: Text -> Text
withImport body = "@import functions/book.emet * as book\n\n" <> body

codesOf :: Text -> [Text]
codesOf src = map diagCodeText (fst (evalSource functionCtx (withImport src)))

argumentCounts :: EvalContext
argumentCounts =
  baseCtx
    { ctxFunctions =
        FunctionTable
          ( Map.singleton
              "functions/book.emet"
              emptyNamespace
                { fnInline =
                    Map.fromList
                      [ ("fixed", command [ArgNat, ArgNat] Nothing),
                        ("variadic", command [ArgNat, ArgNat] (Just ArgNat)),
                        ("one", command [ArgNat] Nothing)
                      ]
                }
          )
          False
          Set.empty
    }
  where
    command required rest = InlineFunction (Params required rest []) 0 "" (\_ _ _ -> Right [])

argumentCountTests :: TestTree
argumentCountTests =
  testGroup
    "positional arguments of Emet commands"
    [ testCase "root ADR 0565 I1, I3: the second missing argument comes from the static pass at the call end" $
        checkMissing "[book.fixed 1]\n" ["2"] True,
      testCase "root ADR 0565 I1, I2, I3: two missing arguments do not hide the slot error" $ do
        let command = "[book.fixed: unexpected slot]\n"
        checkMissing command ["1", "2"] True
        let slotCount input = length [d | d <- evaluated input, diagCodeText d == "G02122"]
        slotCount command @?= slotCount "[book.fixed 1 2: unexpected slot]\n"
        slotCount command @?= 1,
      testCase "root ADR 0565 I1, I3: an empty spread leaves two required positions before the variadic argument" $
        checkMissing "[book.variadic *[[]]]\n" ["1", "2"] False,
      testCase "root ADR 0565 I4: several extra positional arguments give one diagnostic" $ do
        let command = "[book.one 1 2 3]\n"
        length (arity (checked command)) @?= 1
        length (arity (evaluated command)) @?= 1
    ]
  where
    checked command =
      let (file, _, parsing) = parseAst (FileId 1) (withImport command)
       in parsing <> staticCommandDiagnostics argumentCounts file
    evaluated = sortDiagnostics . fst . evalSource argumentCounts . withImport
    arity ds = [d | d <- ds, diagCodeText d == "G02120"]
    checkMissing command positions checkStatic = do
      let end = Data.Text.length (withImport command) - 1
          expected = [(end, end, n <> " 番目の位置引数がありません") | n <- positions]
          actual = arity (evaluated command)
      length actual @?= length expected
      map (\d -> (spanStart (diagSpan d), spanEnd (diagSpan d))) actual @?= [(s, e) | (s, e, _) <- expected]
      zipWith Data.Text.isSuffixOf [m | (_, _, m) <- expected] (map diagMessage actual) @?= replicate (length expected) True
      arity (checked command) @?= if checkStatic then actual else []

texts :: Text -> [Text]
texts src = [t | Block _ _ _ (Paragraph _ is) <- resultBlocks (evalResult functionCtx (withImport src)), Text _ t <- is]

tests :: TestTree
tests =
  testGroup
    "the functions of .emet in .gm (docs/adr/0162)"
    [ argumentCountTests,
      testCase "root ADR 0570 I5: nested general Emet commands spend the enclosing body budget" $ do
        let metric = emptyNamespace {fnBlock = Map.singleton "block" meteredBlock, fnInline = Map.singleton "inline" meteredInline}
            c = functionCtx {ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" metric) False Set.empty}
            withBudget fuel _ tag execute = do
              modify' (\st -> st {stBuiltinFuel = Just fuel})
              result <- execute tag
              modify' (\st -> st {stBuiltinFuel = Nothing})
              pure result
            hosted fuel = c {ctxBuiltinBody = Just (withBudget fuel)}
            source = withImport "@lang en\n:::\n@book.block\n\n[book.inline] [book.inline]\n:::\n"
            render context = [foldMap (\case Text _ t -> t; _ -> "") inlines | Paragraph _ inlines <- resultBodies (evalResult context source)]
            paragraph sp t = Block sp Nothing Nothing (Paragraph Nothing [Text sp t])
            meteredBlock =
              MeteredBlockFunction
                noParams
                False
                False
                ""
                (\_ _ _ sp -> Right [paragraph sp "default"])
                (\fuel _ _ _ sp -> (Right [paragraph sp (maybe "default" (Data.Text.pack . show) fuel)], [], 2))
            meteredInline =
              MeteredInlineFunction
                noParams
                0
                ""
                (\_ _ sp -> Right [Text sp "default"])
                (\fuel _ _ sp -> (Right [Text sp (maybe "default" (Data.Text.pack . show) fuel)], [], 3))
        render c @?= ["default", "default default"]
        render (hosted 9) @?= ["9", "7 4"]
        render (hosted 4) @?= ["4", "2 0"],
      testCase "root ADR 0398 I6: two Emet separators share a span but keep distinct names" $ do
        let bs = resultBlocks (evalResult functionCtx (withImport "@book.two-separators\n"))
        case bs of
          [Block a _ _ (Separator "scene"), Block b _ _ (Separator "rule")] -> a @?= b
          other -> assertFailure (show other),
      testCase "an inline command of a namespace gets its values" $ do
        texts "[book.tax-included 1000]\n" @?= ["N1000"]
        codesOf "[book.tax-included 1000]\n" @?= [],
      testCase "the namespace is the file's: without @import, G02022" $ do
        let (ds, _) = evalSource functionCtx "[book.tax-included 1000]\n"
        map diagCodeText ds @?= ["G02022"],
      testCase "a name the namespace has not is G02022, a block one G02009" $ do
        codesOf "[book.nothing]\n" @?= ["G02022"]
        codesOf "@book.nothing\n" @?= ["G02009"],
      testCase "root ADR 0518 I1, I2: ranges are rejected on written Emet arguments before evaluation" $ do
        let (literal, _, _) = parseAst (FileId 1) (withImport "[book.tax-included 1...3]\n")
            (computed, _, _) = parseAst (FileId 1) (withImport "[book.tax-included [= 1...3]]\n")
        map diagCodeText (staticCommandDiagnostics functionCtx literal) @?= ["G02113"]
        codesOf "[book.tax-included 1...3]\n" @?= ["G02113"]
        map diagCodeText (staticCommandDiagnostics functionCtx computed) @?= []
        codesOf "[book.tax-included [= 1...3]]\n" @?= ["G02113"],
      testCase "root ADR 0515 I1, I3: unknown keys and static types are separate from slots" $ do
        sort (codesOf "[book.price 1 bogus=true: slot]\n") @?= ["G02119", "G02122"]
        sort (codesOf "[book.price text: slot]\n") @?= ["G02121", "G02122"],
      testCase "root ADR 0515 I1, I3: extra positional values do not hide a slot error" $
        sort (codesOf "[book.price 1 2: slot]\n") @?= ["G02120", "G02122"],
      testCase "root ADR 0515 I2: a dynamic argument type is still checked by evaluation" $
        codesOf "[book.price [= \"not a number\"]]\n" @?= ["G02121"],
      testCase "root ADR 0515 I1, I3: a body and an invalid argument are reported independently" $
        sort (codesOf "@book.rule extra\n  本体\n") @?= ["G02120", "G02123"],
      testCase "keyword arguments take their defaults, and the values given" $ do
        texts "[book.price 1000]\n" @?= ["N1000TS円;"]
        texts "[book.price 1000 tax=false unit=\" 円\"]\n" @?= ["N1000FS 円;"]
        codesOf "[book.price 1000 rate=1]\n" @?= ["G02119"],
      testCase "root ADR 0583 I1: a concrete ADT keyword specializes its manuscript argument" $ do
        texts "[book.boxed]\n" @?= ["I0"]
        texts "[book.boxed box=[= book.Box(8)]]\n" @?= ["I8"]
        codesOf "[book.boxed box=[= book.Box(\"eight\")]]\n" @?= ["G02121"],
      testCase "a keyword argument written twice is G02077, as for a built-in command" $
        codesOf "[book.price 1000 tax=false tax=true]\n" @?= ["G02077"],
      testCase "Golem ADR 0351 I7, I8: every unknown occurrence and later duplicate keeps its own site" $ do
        let src = withImport "[book.price 1 x=1 x=2 x=3]\n"
            (ds, _) = evalSource functionCtx src
            index needle = Data.Text.length (fst (Data.Text.breakOn needle src))
            site d = (diagCodeText d, spanStart (diagSpan d), spanEnd (diagSpan d))
        map site (sortDiagnostics ds)
          @?= [ ("G02119", index "x=1", index "x=1" + 1),
                ("G02119", index "x=2", index "x=2" + 1),
                ("G02077", index "x=2", index "x=2" + 3),
                ("G02119", index "x=3", index "x=3" + 1),
                ("G02077", index "x=3", index "x=3" + 3)
              ],
      testCase "Golem ADR 0351 I6, I7: independent unknown, duplicate and type errors survive" $ do
        let src = withImport "[book.price 1 x=1 x=2 tax=abc]\n"
            (ds, _) = evalSource functionCtx src
            index needle = Data.Text.length (fst (Data.Text.breakOn needle src))
            site d = (diagCodeText d, spanStart (diagSpan d), spanEnd (diagSpan d))
        map site (sortDiagnostics ds)
          @?= [ ("G02119", index "x=1", index "x=1" + 1),
                ("G02119", index "x=2", index "x=2" + 1),
                ("G02077", index "x=2", index "x=2" + 3),
                ("G02121", index "abc", index "abc" + 3)
              ],
      testCase "Golem ADR 0351 I7: equal and separated duplicates keep their errors" $ do
        let src = withImport "[book.price 1 x=1 tax=true x=1 tax=abc]\n"
            (ds, _) = evalSource functionCtx src
        map diagCodeText (sortDiagnostics ds)
          @?= ["G02119", "G02119", "G02077", "G02077", "G02121"],
      testCase "Golem ADR 0351 I8: two missing required values are reported separately" $ do
        let f = InlineFunction (Params [ArgNat, ArgString, ArgBool] Nothing []) 0 "" (\_ _ _ -> Right [])
            ctx = baseCtx {ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" emptyNamespace {fnInline = Map.singleton "f" f}) False Set.empty}
            (ds, _) = evalSource ctx (withImport "[book.f abc]\n")
        map diagCodeText (sortDiagnostics ds) @?= ["G02121", "G02120", "G02120"]
        let omissions = [diagMessage d | d <- sortDiagnostics ds, diagCodeText d == "G02120"]
        zipWith Data.Text.isSuffixOf ["2 番目の位置引数がありません", "3 番目の位置引数がありません"] omissions @?= [True, True],
      testCase "Golem ADR 0351 I6: an earlier value failure keeps the later argument number" $ do
        let f = InlineFunction (Params [ArgNat, ArgNat] Nothing []) 0 "" (\_ _ _ -> Right [])
            ctx = baseCtx {ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" emptyNamespace {fnInline = Map.singleton "f" f}) False Set.empty}
            (ds, _) = evalSource ctx (withImport "[book.f [= missing] abc]\n")
        assertBool "later argument type is reported" (any (Data.Text.isInfixOf "2 番目" . diagMessage) ds),
      testCase "G02120 for the number of positional arguments, G02121 for a type" $ do
        codesOf "[book.tax-included]\n" @?= ["G02120"]
        codesOf "[book.tax-included 1 2]\n" @?= ["G02120"]
        codesOf "[book.tax-included abc]\n" @?= ["G02121"]
        codesOf "[book.price 1 tax=abc]\n" @?= ["G02121"],
      testCase "variable arguments are a list of the rest, maybe empty" $ do
        texts "[book.tags ・ 組版 校正]\n" @?= ["S・;[S組版;S校正;]"]
        texts "[book.tags ・]\n" @?= ["S・;[]"]
        codesOf "[book.tags]\n" @?= ["G02120"]
        codesOf "[book.tags ・ 1]\n" @?= ["G02121"],
      testCase "the prose slots go to the function, and the number of them is G02122" $ do
        let r = evalResult functionCtx (withImport "[book.emph-twice: 本文[note: 注]]\n")
        [length xs | Block _ _ _ (Paragraph _ [CharStyle _ _ xs]) <- resultBlocks r] @?= [2]
        [n | Block _ _ _ (Paragraph _ [CharStyle _ _ [_, Note _ n _ _]]) <- resultBlocks r] @?= [1]
        codesOf "[book.emph-twice]\n" @?= ["G02122"],
      testCase "the body goes to a block command; a body to one that takes none is G02123" $ do
        let r = evalResult functionCtx (withImport "@book.word-table data/words.tsv\n  本体\n")
        [t | Block _ _ _ (Paragraph _ [Text _ t]) <- resultBlocks r] @?= ["本体"]
        codesOf "@book.rule\n  本体\n" @?= ["G02123"],
      testCase "@label goes to the first block a block command returns" $ do
        let r = evalResult functionCtx (withImport "@label rule\n@book.rule\n")
        [l | Block _ l Nothing _ <- resultBlocks r] @?= [Just "rule"],
      testCase "the names a function returns are checked as those of the built-in commands" $ do
        codesOf "[book.styled]\n" @?= ["G02018"]
        codesOf "@book.styled\n" @?= ["G02047"],
      testCase "a pub fn in the expression context" $ do
        texts "[= book.total([1, 2])]\n" @?= ["3"]
        texts "[= book.sum(1, 2, 3)]\n" @?= ["6"]
        texts "[= book.sum()]\n" @?= ["0"]
        codesOf "[= book.total(1)]\n" @?= ["G02121"]
        codesOf "[= book.total()]\n" @?= ["G02120"],
      testCase "a function that is no pub fn in an expression is G02100, which tells why (root ADR 0547)" $ do
        let (ds, _) = evalSource functionCtx (withImport "[= book.helper(1)]\n")
        map diagCodeText ds @?= ["G02100"]
        map diagMessage ds @?= ["book.helper は式から呼べません（pub だけの関数です）。式から呼べるのは、@inline などの注釈を付けず、文字列や数などの値を返す公開の関数です"],
      testCase "root ADR 0693 I1, I2: pass inline prose and a block body separately" $ do
        let src1 = "@book.stage-direction: ああ[strong: する]こうする\n"
            r1 = evalResult functionCtx (withImport src1)
        case resultBlocks r1 of
          [Block _ _ _ (Paragraph _ [Text sp1 "ああ", CharStyle _ "strong" [Text _ "する"], Text _ "こうする"])] ->
            assertBool "prose text keeps its source span" (spanStart sp1 > Data.Text.length (withImport "") && spanEnd sp1 > spanStart sp1)
          other -> assertFailure (show other)
        let r2 = evalResult functionCtx (withImport "@book.box \"見出し\": 題[strong: 強調]\n  本体。\n")
        case resultBlocks r2 of
          [Block _ _ _ (Paragraph _ [Text _ "題", CharStyle _ "strong" [Text _ "強調"]]), Block _ _ _ (Paragraph _ [Text _ "本体。"])] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0693 I3: preserve existing block arguments" $ do
        let r = evalResult functionCtx (withImport "@book.word-table \"a: b\"\n  本体\n")
        [t | Block _ _ _ (Paragraph _ [Text _ t]) <- resultBlocks r] @?= ["本体"],
      testCase "root ADR 0693 I4: a prose slot mismatch reports the call site" $ do
        let checkMismatch input = do
              let (ds, r) = evalSource functionCtx (withImport input)
              map diagCodeText ds @?= ["G02122"]
              resultBlocks r @?= []
              let callOffset = Data.Text.length (withImport "")
              map (spanStart . diagSpan) ds @?= [callOffset]
        checkMismatch "@book.stage-direction\n"
        checkMismatch "@book.rule: 散文\n"
        checkMismatch "@index: 散文\n",
      testCase "root ADR 0461 I1: each call through a namespace whose .emet could not be loaded is G02279" $ do
        let ctx = baseCtx {ctxFunctions = FunctionTable Map.empty True Set.empty}
            (ds, _) = evalSource ctx (withImport "[book.x 1]\n\n@book.y\n\n[= book.z(1)]\n")
        map diagCodeText ds @?= ["G02279", "G02279", "G02279"],
      testCase "a function is not called after an error of its arguments" $ do
        let f = InlineFunction (Params [ArgNat] Nothing []) 0 "" (\_ _ sp -> Left [diagnostic "G99999" Error sp "called"])
            ctx = baseCtx {ctxFunctions = FunctionTable (Map.singleton "functions/book.emet" emptyNamespace {fnInline = Map.singleton "f" f}) False Set.empty}
            (ds, _) = evalSource ctx (withImport "[book.f abc]\n[book.f]\n[book.f 1 x=1]\n")
        map diagCodeText ds @?= ["G02121", "G02120", "G02119"],
      testCase "the namespace of an .emet counts as used" $ do
        let r = evalResult functionCtx (withImport "[book.tax-included 1]\n")
        Map.keys (usageNamespaceRefs (erUsage r)) @?= ["book"]
        [ns | (ns, _, _) <- usageImports (erUsage r)] @?= ["book"]
    ]
