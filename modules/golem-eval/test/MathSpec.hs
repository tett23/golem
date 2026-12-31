module MathSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.List (permutations, subsequences, zip4)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Cbor (documentTerm, termDocumentE)
import Golem.Doc.IR
import Golem.Eval.File.Block (evalFile, styleMathMacroDiags)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..))
import Golem.Math.MathML (Xml (..), mathExprToMathML)
import Golem.Parser (MathDelimiter (..), ParserOptions (..), noDelimiters, parseAst, parseAstWith)
import Golem.Project.Style.Types (Style (..), defaultStyle)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..), SrcSpan (..))
import Support (baseCtx)
import Test.Tasty
import Test.Tasty.HUnit

evalWith :: FileId -> Text -> EvalResult
evalWith fid src =
  let (ast, _, _) = parseAst fid src
   in evalFile (baseCtx {ctxFile = fid}) ast

-- | The shown body without the ranges.
erased :: BlockBody -> Text
erased = T.concat . dropRanges . T.splitOn "SrcSpan {" . T.pack . show
  where
    dropRanges = \case
      x : xs -> x : map (T.drop 1 . T.dropWhile (/= '}')) xs
      [] -> []

sameAs :: ([Text], [BlockBody]) -> ([Text], [BlockBody]) -> Assertion
sameAs (codes, bodies) (codes', bodies') = (codes, map erased bodies) @?= (codes', map erased bodies')

-- | Square brackets of one kind only are without the other of their pair.
oneSided :: String -> Bool
oneSided = go (0 :: Int) (0 :: Int)
  where
    go open alone = \case
      '[' : rest -> go (open + 1) alone rest
      ']' : rest | open > 0 -> go (open - 1) alone rest
      ']' : rest -> go open (alone + 1) rest
      _ : rest -> go open alone rest
      [] -> (open > 0) /= (alone > 0)

-- | The codes of the parser and the evaluator, and the bodies of the blocks.
evalBoth :: Text -> ([Text], [BlockBody])
evalBoth = evalBothWith noDelimiters

evalBothWith :: ParserOptions -> Text -> ([Text], [BlockBody])
evalBothWith opts src =
  let (ast, _, ds) = parseAstWith opts (FileId 1) src
      res = evalFile (baseCtx {ctxFile = FileId 1}) ast
   in ([code | Diagnostic {diagCode = DiagnosticCode code} <- ds <> erDiagnostics res], map blockBody (docBlocks (erDocument res)))

tests :: TestTree
tests =
  testGroup
    "math evaluation (root ADR 0703)"
    [ testCase "root ADR 0784 I7: the dollar sign is a character everywhere" $ do
        let texts src = case evalBoth src of
              ([], [Paragraph Nothing is]) -> T.concat [case i of Text _ t -> t; CharStyle _ _ [Text _ t] -> t; other -> T.pack (show other) | i <- is]
              other -> T.pack (show other)
        texts "値は $5 と \\$6 と $x$\n" @?= "値は $5 と $6 と $x$"
        texts "[code: $TAG] と $$ と $a\n" @?= "$TAG と $$ と $a"
        texts "本文の ] は字\n" @?= "本文の ] は字"
        case evalBoth "| $a$ |\n| --- |\n| $ |\n" of
          ([], [TableBlock _]) -> pure ()
          other -> assertFailure (show other)
        -- every short text of the characters of a formula without a command
        forM_ [T.pack v | n <- [1 .. 4], v <- replicateM n "a $]|", any (/= ' ') v] $ \text -> do
          let (codes, bodies) = evalBoth ("x" <> text <> "\n")
          assertBool (show text) (not (any ("G028" `T.isPrefixOf`) codes) && not ("MathInline" `T.isInfixOf` T.pack (show bodies))),
      testCase "root ADR 0785 I7: the two forms of $$ are the fence after @math in the IR" $ do
        let withDollars = evalBothWith (ParserOptions (Set.fromList [DollarInline, DollarDisplay]))
            fence s = "@math\n```\n" <> s <> "\n```\n"
        forM_ ["x", "\\frac{a}{b} = c", "a &= b \\\\ c &= d", "\\text{$x$}", "x[", "\\unknown", "\\newcommand{\\R}{r} \\R"] $ \s ->
          forM_ [("$$\n" <> s <> "\n$$\n", fence s), ("$$" <> s <> "$$\n", fence s), ("前の文\n$$" <> s <> "$$\n後の文\n", "前の文\n" <> fence s <> "後の文\n"), ("@label eq\n$$" <> s <> "$$\n", "@label eq\n" <> fence s)] $ \(dollars, fenced) ->
            withDollars dollars `sameAs` evalBoth fenced
        -- both have the formula, not an error alone
        fst (withDollars "$$x$$\n") @?= []
        withDollars "$$\n$$\n" `sameAs` evalBoth "@math\n```\n```\n",
      testCase "root ADR 0785: @math before $$ is G02012" $
        fst (evalBothWith (ParserOptions (Set.fromList [DollarDisplay])) "@math\n$$x$$\n") @?= ["G02012"],
      testCase "root ADR 0784 I8: a fence without @math is code in every language" $
        forM_ ["", "tex", "math", "tikz", "python"] $ \lang ->
          case evalBoth ("```" <> lang <> "\n\\draw (0,0);\n```\n") of
            ([], [CodeBlock c]) -> codeLang c @?= (if T.null lang then Nothing else Just lang)
            other -> assertFailure (T.unpack lang <> ": " <> show other),
      testCase "root ADR 0784 I9: the fence after @math is the displayed formula it was" $ do
        let source = "\\frac{a}{b} = c"
            expected =
              MathBlock
                ( MathBlockBody
                    source
                    ""
                    [MathRow (SrcSpan (FileId 1) 0 0) source [MathSeq [MathOp "frac" [MathAtom "\119886", MathAtom "\119887"], MathOp "mo" [MathAtom "="], MathAtom "\119888"]] True Nothing Nothing]
                )
        forM_ ["", "tex", "math", "tex title=\"x\""] $ \lang ->
          case evalBoth ("@math\n```" <> lang <> "\n" <> source <> "\n```\n") of
            ([], [body]) -> erased body @?= erased expected
            other -> assertFailure (T.unpack lang <> ": " <> show other)
        case evalBoth "@math\n```\n```\n" of
          (_, [MathBlock _]) -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0784 I9: @math stands in any order with the other attributes" $ do
        let figure = "```tikz alt=\"線\"\n\\draw (0,0) -- (1,0);\n```\n"
            attributes = ["@math\n", "@label fig-a\n", "@caption 線\n"]
            -- the figure, its label and its caption
            read' src =
              let (ast, _, ds) = parseAst (FileId 1) src
                  res = evalFile (baseCtx {ctxFile = FileId 1}) ast
               in (map diagCode (ds <> erDiagnostics res), [(l, map (erased . blockBody) (figCaption f)) | Block _ l _ (FigureBlock f) <- docBlocks (erDocument res)])
        forM_ (permutations attributes) $ \order ->
          (order, read' (T.concat order <> figure)) @?= (order, ([], [(Just "fig-a", [erased (Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) "線"])])]))
        case evalBoth "@math\n@lang en\n```\nx\n```\n" of
          (codes, bodies) -> evalBoth "@lang en\n@math\n```\nx\n```\n" `sameAs` (codes, bodies),
      testCase "root ADR 0784: @math that has no fence to read" $ do
        let codesOf = fst . evalBoth
        codesOf "@math\n" @?= ["G02010"]
        codesOf "@math\n@math\n```\nx\n```\n" @?= ["G02012"]
        codesOf "@math\n段落。\n" @?= ["G02013"]
        codesOf "@math\n# 題\n" @?= ["G02013"]
        codesOf "@math\n:::\n段落。\n:::\n" @?= ["G02013"]
        codesOf "@math x\n```\nx\n```\n" @?= ["G02824"]
        -- as for the other attributes
        codesOf "@math: x\n```\nx\n```\n" @?= ["G02122"]
        case evalBoth "@math\n```python\nx\n```\n" of
          (["G02824"], [CodeBlock _]) -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0784: a formula without the colon is G02038" $
        forM_ ["[math]", "[math x]", "[math x=1]", "[math x: y]"] $ \command -> do
          let (ast, _, ds) = parseAst (FileId 1) (command <> "\n")
          [(code, diagMessage d) | d@Diagnostic {diagCode = DiagnosticCode code} <- ds <> erDiagnostics (evalFile (baseCtx {ctxFile = FileId 1}) ast)]
            @?= [("G02038", "数式は [math: 式]、図は [math alt=\"…\": 図] と書きます")],
      testCase "root ADR 0786 I3, I4: read one picture or one formula" $ do
        forM_
          [ ("[math: \\tikz \\draw (0,0);]", ["G02028"]),
            ("[math alt=\"a\": \\tikz \\draw (0,0);]", []),
            ("[math alt=\"\": \\tikz \\draw (0,0);]", []),
            ("[math alt=\"a\" : \\tikz \\draw (0,0);]", []),
            ("[math alt=\"a\" x=\"b\": \\tikz \\draw (0,0);]", ["G02038"]),
            ("[math alt=\"a\" alt=\"b\": \\tikz \\draw (0,0);]", ["G02038"]),
            ("[math alt=a: \\tikz \\draw (0,0);]", ["G02038"]),
            ("[math alt=\"a\"]", ["G02038"]),
            ("[math alt=\"a\":]", ["G02801"]),
            ("[math alt=\"a\": \\tikz{}]", []),
            ("[math alt=\"a\": \\tikz \\draw (0,0)]", ["G08810"]),
            ("[math alt=\"a\": \\tikz \\draw (0,0); \\tikz \\draw (1,0);]", ["G02823"]),
            ("[math alt=\"a\": x + \\tikz \\draw (0,0);]", ["G02823"]),
            ("[math: x + \\tikz \\draw (0,0);]", ["G02823"]),
            ("[math alt=\"x\": x^2]", ["G02038"])
          ]
          $ \(src, codes) -> (src, fst (evalBoth ("前" <> src <> "後\n"))) @?= (src, codes)
        case evalBoth "[math alt=\"図 \\\"a\\\"\": \\tikz[red]{a\nb}]\n" of
          ([], [Paragraph Nothing [TikzInline _ "図 \"a\"" [LocatedText _ "a", LocatedText _ "b"] (Just (LocatedText _ "red"))]]) -> pure ()
          other -> assertFailure (show other)
        let messages src =
              let (ast, _, _) = parseAst (FileId 1) src
               in map diagMessage (erDiagnostics (evalFile (baseCtx {ctxFile = FileId 1}) ast))
        messages "[math alt=\"x\": x^2]\n" @?= ["alt は TikZ の図にだけ書けます"]
        messages "[math: \\tikz{}]\n" @?= ["図版には alt の代替テキストが必要です"],
      testCase "root ADR 0786: characters that no output holds are errors in the alternate text" $
        fst (evalBoth "[math alt=\"a\1b\": \\tikz{}]\n") @?= ["G02089"],
      testCase "root ADR 0784 I4: a bracket alone is an error of the parser or the evaluator" $
        forM_ [v | n <- [1 .. 5], v <- replicateM n "a()[]|\\ ", oneSided v, last v /= '\\'] $ \v ->
          assertBool (show v) (not (null (fst (evalBoth ("[math: " <> T.pack v <> "]\n"))))),
      testCase "root ADR 0703 I3: consume evaluated math without the macro environment" $ do
        let src = "[math: \\newcommand{\\RR}{\\mathbb{R}} \\RR]\n\n@math\n```math\n\\newcommand{\\RR}{\\mathbb{R}}\n\\begin{align} \\RR &= x \\end{align}\n```\n"
            res = evalWith (FileId 1) src
        erDiagnostics res @?= []
        let doc = erDocument res
        case termDocumentE (documentTerm doc) of
          Left err -> assertFailure ("CBOR decode failed: " <> show err)
          Right roundtripped -> do
            roundtripped @?= doc
            case map blockBody (docBlocks roundtripped) of
              [Paragraph Nothing [MathInline _ _ inlineExpr], MathBlock mb] -> do
                mathExprToMathML False "\\RR" inlineExpr
                  @?= XEl "math" [("xmlns", "http://www.w3.org/1998/Math/MathML"), ("display", "inline"), ("alttext", "\\RR")] [XEl "mi" [] [XText "\x211D"]]
                case mathBlockRows mb of
                  [r1] -> case mathRowCells r1 of
                    [c1, c2] -> do
                      mathExprToMathML True (mathRowSource r1) c1
                        @?= XEl "math" [("xmlns", "http://www.w3.org/1998/Math/MathML"), ("display", "block"), ("alttext", "\\RR &= x")] [XEl "mi" [] [XText "\x211D"]]
                      mathExprToMathML True (mathRowSource r1) c2
                        @?= XEl "math" [("xmlns", "http://www.w3.org/1998/Math/MathML"), ("display", "block"), ("alttext", "\\RR &= x")] [XEl "mrow" [] [XEl "mo" [] [XText "="], XEl "mi" [] [XText "\119909"]]]
                    other -> assertFailure ("expected 2 cells, got: " <> show other)
                  other -> assertFailure ("expected 1 row, got: " <> show other)
              other -> assertFailure ("unexpected blocks: " <> show other),
      testCase "root ADR 0806 I4: a chemical formula is the same in a line, in a fence and between dollar signs" $
        forM_ ["H2O", "SO4^2-", "^{227}_{90}Th", "C6H5-CHO", "CuSO4*5H2O", "N2 + 3H2 <=> 2NH3", "A ->[+ H2O] B"] $ \s -> do
          let tex = "\\ce{" <> s <> "}"
              withDollars = evalBothWith (ParserOptions (Set.fromList [DollarInline, DollarDisplay]))
              treeOf result = case result of
                ([], [Paragraph Nothing [MathInline _ _ tree]]) -> Just tree
                ([], [MathBlock mb]) | [row] <- mathBlockRows mb, [cell] <- mathRowCells row -> Just cell
                _ -> Nothing
              inline = treeOf (evalBoth ("[math: " <> tex <> "]\n"))
          assertBool (T.unpack s) (isJust inline)
          treeOf (evalBoth ("@math\n```\n" <> tex <> "\n```\n")) @?= inline
          treeOf (withDollars ("$" <> tex <> "$\n")) @?= inline
          treeOf (withDollars ("$$" <> tex <> "$$\n")) @?= inline,
      testCase "root ADR 0806: G02826 is where the formula cannot be read, and a macro named \\ce comes first (I5)" $ do
        let whole = "@math\n```\n\\begin{align} a &= \\ce{H2O} \\\\ b &= \\ce{A+B} \\end{align}\n```\n\n式 [math: x + \\ce{NO_x}]\n"
            res = evalWith (FileId 1) whole
            at (SrcSpan _ s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 whole)))
        [(diagCode d, at (diagSpan d)) | d <- erDiagnostics res] @?= [(DiagnosticCode "G02826", "+"), (DiagnosticCode "G02826", "x")]
        fst (evalBoth "[math: \\newcommand{\\ce}[1]{\\mathrm{#1}} \\ce{H_x}]\n") @?= []
        -- the definition is for its own formula (root ADR 0884)
        fst (evalBoth "[math: \\newcommand{\\ce}[1]{\\mathrm{#1}} \\ce{H_x}] と [math: \\ce{H_x}]\n") @?= ["G02826"],
      testCase "root ADR 0884 I2: neither a formula that is read nor one that fails gives its macros to another" $ do
        let src = "[math: \\newcommand{\\ok}{x} \\ok] と [math: \\newcommand{\\bad}{y} \\unknowncmd] と [math: \\ok + \\bad]\n"
            res1 = evalWith (FileId 1) src
            codes = map diagCode (erDiagnostics res1)
        codes @?= replicate 3 (DiagnosticCode "G02802")
        case map blockBody (docBlocks (erDocument res1)) of
          [Paragraph Nothing [MathInline {}, Text _ _, MathInline {}, Text _ _, MathInline _ _ thirdExpr]] ->
            thirdExpr
              @?= MathSeq
                [ MathOp "merror" [MathAtom "\\ok"],
                  MathOp "mo" [MathAtom "+"],
                  MathOp "merror" [MathAtom "\\bad"]
                ]
          other -> assertFailure ("unexpected blocks: " <> show other)
        let res2 = evalWith (FileId 2) "[math: \\ok]\n"
        map diagCode (erDiagnostics res2) @?= [DiagnosticCode "G02802"],
      testCase "root ADR 0884 I1, I2, I5: in every order each formula is what it is alone" $ do
        let formulas =
              [ "[math: x + 1]",
                "[math: \\newcommand{\\a}{x}\\a]",
                "[math: \\a + \\b]",
                "[math: \\newcommand{\\a}{y}\\newcommand{\\pi}{z}\\a\\pi]",
                "[math: \\pi {\\newcommand{\\b}{x}}]",
                "@math\n```\n\\newcommand{\\b}{1}\n\\begin{align} \\b &= \\a \\end{align}\n```"
              ]
            book ctx = T.concat (map (<> "\n\n") ctx)
            -- the body, and the code and the place in the formula of each diagnostic
            outcome fs =
              let src = book fs
                  starts = scanl (+) 0 [BS.length (TE.encodeUtf8 f) + 2 | f <- fs]
                  res = evalWith (FileId 1) src
                  within from to d = let at = spanStart (diagSpan d) in at >= from && at < to
               in [ (f, erased (blockBody b), [(diagCode d, spanStart (diagSpan d) - from, spanEnd (diagSpan d) - from, diagMessage d) | d <- erDiagnostics res, within from to d])
                  | (f, b, from, to) <- zip4 fs (docBlocks (erDocument res)) starts (drop 1 starts)
                  ]
            alone = concatMap (outcome . pure) formulas
        [length ds | (_, _, ds) <- alone] @?= [0, 0, 2, 0, 1, 1]
        forM_ (permutations formulas) $ \fs ->
          forM_ (zip fs (outcome fs)) $ \(f, here) -> [here] @?= [found | found@(g, _, _) <- alone, f == g]
        -- and with formulas taken away
        forM_ (filter (not . null) (subsequences formulas)) $ \fs ->
          outcome fs @?= [found | found@(g, _, _) <- alone, g `elem` fs],
      testCase "root ADR 0884 I2: a definition in a note, an argument, a heading, a quote, a list or a cell is not for the formula outside"
        $ forM_
          [ "本文[note: [math: DEF]]と [math: \\a]\n",
            "[strong: [math: DEF]] と [math: \\a]\n",
            "# [math: DEF]\n\n[math: \\a]\n",
            "> [math: DEF]\n\n[math: \\a]\n",
            "- [math: DEF]\n\n[math: \\a]\n",
            "| [math: DEF] |\n| --- |\n| x |\n\n[math: \\a]\n",
            "| [math: DEF] | [math: \\a] |\n| --- | --- |\n| x | y |\n",
            "本文[note n]\n\n@note n\n[math: DEF]\n\n[math: \\a]\n",
            "[math: \\a]\n\n@math\n```\nDEF\n```\n",
            "[math: \\a] と [math: DEF]\n"
          ]
        $ \template -> do
          let definition = "\\newcommand{\\a}{x}"
              src = T.replace "DEF" (definition <> "\\a") template
              at (SrcSpan _ s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 src)))
          assertEqual
            (T.unpack src)
            [(DiagnosticCode "G02802", "\\a", [(definition, "この定義は、書いた式の中だけで適用されます")])]
            [(diagCode d, T.strip (at (diagSpan d)), [(at sp, t) | (sp, t) <- diagRelated d]) | d <- erDiagnostics (evalWith (FileId 1) src)],
      testCase "root ADR 0884 I3: the environment of a displayed formula is its name, after definitions too" $
        forM_ [("\\newcommand{\\a}{x}\n", "align"), ("", "align"), ("", "gather*")] $ \(definitions, name) ->
          case evalBoth ("@math\n```\n" <> definitions <> "\\begin{" <> name <> "}\nx\n\\end{" <> name <> "}\n```\n") of
            ([], [MathBlock body]) -> mathBlockEnvironment body @?= name
            other -> assertFailure (show other),
      testCase "root ADR 0884: the related place is the first definition of the name in the file" $ do
        let related src = [[spanStart sp | (sp, _) <- diagRelated d] | d <- erDiagnostics (evalWith (FileId 1) src)]
        related "[math: \\newcommand{\\a}{x}\\a] [math: \\a] [math: \\newcommand{\\a}{y}\\a]\n" @?= [[7]]
        related "[math: \\newcommand{\\a}{x}\\a] [math: \\b]\n" @?= [[]],
      testCase "root ADR 0884 I4: a macro of [math.macros] with arguments is for every formula" $ do
        let (ast, _, _) = parseAst (FileId 1) "[math: \\pair{a}{b}]\n\n[math: \\pair{a}{b}]\n"
            res = evalFile baseCtx {ctxFile = FileId 1, ctxStyle = defaultStyle {stMathMacros = Map.singleton "pair" "\\langle #1,#2\\rangle"}} ast
            trees = \case Paragraph Nothing [MathInline _ _ tree] -> [tree]; _ -> []
            written = concatMap (trees . blockBody) (docBlocks (erDocument (evalWith (FileId 1) "[math: \\newcommand{\\pair}[2]{\\langle #1,#2\\rangle}\\pair{a}{b}]\n")))
        erDiagnostics res @?= []
        concatMap (trees . blockBody) (docBlocks (erDocument res)) @?= written <> written,
      testCase "root ADR 0639 I5, I6: command errors, style.toml [math.macros], and G02813/G02815/G02816/G02817" $ do
        let ctx = baseCtx {ctxFile = FileId 1, ctxStyle = defaultStyle {stMathMacros = Map.singleton "R" "\\mathbb{R}"}}
            (ast, _, _) = parseAst (FileId 1) "[math: \\R] と [math: \\foo] と [math: \\def] と [math: a \\\\ b] と [math: \\newcommand{}{x}] と [math: \\begin{align}a\\end{align}]\n"
            res = evalFile ctx ast
        map diagCode (erDiagnostics res)
          @?= map DiagnosticCode ["G02802", "G02803", "G02813", "G02815", "G02817"]
        case map blockBody (docBlocks (erDocument res)) of
          [Paragraph Nothing (MathInline _ "\\R" expr : _)] -> expr @?= MathAtom "\x211D"
          other -> assertFailure ("unexpected blocks: " <> show other)
        map diagCode (styleMathMacroDiags (FileId 9) (Map.singleton "bad_1" "{x")) @?= [DiagnosticCode "G02816"],
      testCase "root ADR 0784 I3: math in @caption of a figure, a table and a code block, and in @toc-title" $ do
        let caption = "共通部分 [math: A \\cap B]（左）と差 [math: A \\setminus\\{x\\}], \\$5 [strong: [math: x]]"
            check = \case
              [Text _ "共通部分 ", MathInline _ "A \\cap B" _, Text _ "（左）と差 ", MathInline _ "A \\setminus\\{x\\}" _, Text _ ", $5 ", CharStyle _ "strong" [MathInline _ "x" _]] -> pure ()
              other -> assertFailure ("unexpected caption: " <> show other)
        case evalBoth ("@caption " <> caption <> "\n@math\n```tikz alt=\"線\"\n\\draw (0,0) -- (1,0);\n```\n") of
          ([], [FigureBlock f]) | [Block _ _ _ (Paragraph Nothing is)] <- figCaption f -> check is
          other -> assertFailure ("unexpected figure: " <> show other)
        case evalBoth ("@caption " <> caption <> "\n| a |\n| --- |\n| b |\n") of
          ([], [TableBlock t]) | Just is <- tableCaption t -> check is
          other -> assertFailure ("unexpected table: " <> show other)
        case evalBoth ("@caption " <> caption <> "\n```haskell\nx\n```\n") of
          ([], [CodeBlock c]) | Just is <- codeCaption c -> check is
          other -> assertFailure ("unexpected code: " <> show other)
        case evalBoth ("@toc-title " <> caption <> "\n# 題\n") of
          ([], [Heading _ a _]) | Just is <- haTocTitle a -> check is
          other -> assertFailure ("unexpected heading: " <> show other)
        fst (evalBoth "@caption 空 [math:] の数式\n| a |\n| --- |\n| b |\n") @?= ["G02801"],
      testCase "root ADR 0642, 0701: tikz fence builds FigureTikz with alt, options, caption and checks missing alt" $ do
        let okSrc = "@label fig-t1\n@math\n```tikz alt=\"線\" options=\"scale=2\" caption=\"図の説明\"\n\\draw (0,0) -- (1,0);\n```\n"
            okRes = evalWith (FileId 1) okSrc
        erDiagnostics okRes @?= []
        case docBlocks (erDocument okRes) of
          [Block _ (Just "fig-t1") Nothing (FigureBlock f)] -> do
            figAlt f @?= "線"
            case figSource f of
              FigureTikz [LocatedText _ "\\draw (0,0) -- (1,0);"] (Just (LocatedText _ "scale=2")) -> pure ()
              other -> assertFailure ("unexpected figSource: " <> show other)
            case map blockBody (figCaption f) of
              [Paragraph Nothing [Text _ "図の説明"]] -> pure ()
              other -> assertFailure ("unexpected figCaption: " <> show other)
          other -> assertFailure ("unexpected blocks: " <> show other)
        let badSrc = "@math\n```tikz\n\\draw (0,0) -- (1,0);\n```\n"
            badRes = evalWith (FileId 2) badSrc
        map diagCode (erDiagnostics badRes) @?= [DiagnosticCode "G02028"]
        docBlocks (erDocument badRes) @?= [],
      testCase "root ADR 0782 I1, I2, root ADR 0787 I2: the caption of a tikz fence is caption text" $ do
        let bodyOf value = snd (figureOf ("@math\n```tikz caption=\"" <> value <> "\" alt=\"a\"\n```\n"))
            plain = map erased
        plain (bodyOf "図の説明") @?= plain [Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) "図の説明"]]
        case bodyOf "共通部分 [math: A \\cap B]（左）" of
          [Paragraph Nothing [Text _ "共通部分 ", MathInline _ "A \\cap B" _, Text _ "（左）"]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        forM_ [("値は \\$5", "値は $5"), ("\\\\", "\\"), ("\\\"引用\\\" の例", "\"引用\" の例")] $ \(value, expected) ->
          plain (bodyOf value) @?= plain [Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) expected]]
        case bodyOf "[math: \\text{\\\"}]" of
          [Paragraph Nothing [MathInline _ "\\text{\"}" _]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        case bodyOf "[strong: 太字] と ]" of
          [Paragraph Nothing [CharStyle _ "strong" [Text _ "太字"], Text _ " と ]"]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        fst (figureOf "@math\n```tikz caption=\"[math:]\" alt=\"a\"\n```\n") @?= ["G02801"]
        fst (figureOf "@math\n```tikz caption=\"[math: (0,1]]\" alt=\"a\"\n```\n") @?= ["G02822"],
      testCase "root ADR 0782 I2: every short caption is read as that of @caption" $
        forM_ [T.pack v | n <- [1 .. 4], v <- replicateM n "a $\\[]=:", comparable v] $ \value -> do
          let (codes, body) = figureOf ("@math\n```tikz caption=\"" <> value <> "\" alt=\"a\"\n```\n")
              (codes', body') = figureOf ("@caption " <> value <> "\n@math\n```tikz alt=\"a\"\n```\n")
          -- a syntax error of the line of @caption can part it from the fence (G02010)
          assertEqual (show value) (filter (/= "G02010") codes') codes
          if "G02010" `elem` codes' then pure () else assertEqual (show value) (map erased body') (map erased body),
      testCase "root ADR 0782 I5: the ranges of the caption are in the value" $ do
        let value = "日本語の [math: a] と [math:]"
            before = "前の段落。\n\n@math\n```tikz alt=\"a\" caption=\""
            src = before <> value <> "\"\n```\n"
            (ast, _, ds) = parseAst (FileId 1) src
            start = utf8 before
            end = start + utf8 value
            res = evalFile (baseCtx {ctxFile = FileId 1}) ast
        map diagCode ds @?= [DiagnosticCode "G02801"]
        [(spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds] @?= [(start + utf8 "日本語の [math: a] と ", end)]
        case [is | Block _ _ _ (FigureBlock f) <- docBlocks (erDocument res), Block _ _ _ (Paragraph _ is) <- figCaption f] of
          [Text s1 "日本語の " : MathInline s2 "a" _ : Text s3 " と " : _] -> do
            (spanStart s2, spanEnd s2) @?= (start + utf8 "日本語の [math: ", start + utf8 "日本語の [math: a")
            forM_ [s1, s2, s3] $ \s -> assertBool (show s) (start <= spanStart s && spanEnd s <= end)
          other -> assertFailure ("unexpected caption: " <> show other),
      testCase "root ADR 0782 I4, I7, root ADR 0784 I3 and the forms of the value" $ do
        let blocks src = map blockBody (docBlocks (erDocument (evalWith (FileId 1) src)))
            fence args = "@math\n```tikz alt=\"a\" " <> args <> "\n```\n"
        [figAlt f | FigureBlock f <- blocks "@math\n```tikz alt=\"$x$ \\cap\"\n```\n"] @?= ["$x$ cap"]
        let captionOf = map erased . snd . figureOf
            text t = [erased (Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) t])]
        captionOf ("@caption 後\n" <> fence "caption=\"前\"") @?= text "後"
        captionOf (fence "caption=語") @?= text "語"
        captionOf (fence "caption=[= \"[math: x]\"]") @?= text "[math: x]"
        captionOf (fence "**[{\"caption\": \"[math: x]\"}]") @?= text "[math: x]"
        case snd (figureOf (fence "caption=[strong: [math: x]]")) of
          [Paragraph Nothing [CharStyle _ "strong" [MathInline _ "x" _]]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        forM_ ["", " "] $ \value -> figureOf (fence ("caption=\"" <> value <> "\"")) @?= (["G02170"], []),
      testCase "root ADR 0787 I2, I3, I4: a caption with string arguments is that of @caption"
        $ forM_
          [ ("[math alt=\\\"右向き\\\": \\tikz \\draw (0,0) -- (0.3,0);]", "[math alt=\"右向き\": \\tikz \\draw (0,0) -- (0.3,0);]"),
            ("[math alt=\\\"射\\\": \\begin{tikzcd} A \\arrow[r, \\\"f\\\"] & B \\end{tikzcd}]", "[math alt=\"射\": \\begin{tikzcd} A \\arrow[r, \"f\"] & B \\end{tikzcd}]"),
            ("出典は [link \\\"https://example.com\\\": 例]", "出典は [link \"https://example.com\": 例]"),
            ("[link \\\"\\\": 例]", "[link \"\": 例]"),
            ("[strong: [link \\\"https://example.com\\\": \\\"v\\\"]]", "[strong: [link \"https://example.com\": \\\"v\\\"]]"),
            ("[= \\\"値\\\"] と [= {\\\"a\\\": \\\"b\\\"} == nil]", "[= \"値\"] と [= {\"a\": \"b\"} == nil]"),
            ("a\\\"b と \\\"引用\\\" と [strong: \\\"引用\\\"]", "a\\\"b と \\\"引用\\\" と [strong: \\\"引用\\\"]"),
            ("[code: [ivs \\\"U+E0100\\\": 葛]]", "[code: [ivs \"U+E0100\": 葛]]")
          ]
        $ \(written, plain) ->
          figureOf ("@math\n```tikz caption=\"" <> written <> "\" alt=\"a\"\n```\n") `sameAs` figureOf ("@caption " <> plain <> "\n@math\n```tikz alt=\"a\"\n```\n")
    ]
  where
    -- the codes of the diagnostics and the bodies of the caption of the one figure
    figureOf src =
      let (ast, _, ds) = parseAst (FileId 1) src
          res = evalFile (baseCtx {ctxFile = FileId 1}) ast
       in ( [code | Diagnostic {diagCode = DiagnosticCode code} <- ds <> erDiagnostics res],
            concat [map blockBody (figCaption f) | Block _ _ _ (FigureBlock f) <- docBlocks (erDocument res)]
          )
    utf8 = BS.length . TE.encodeUtf8
    -- not blank, a closed string literal, and every [ closed in the value
    comparable v = any (/= ' ') v && closed (0 :: Int) v
    closed depth = \case
      '\\' : _ : rest -> closed depth rest
      "\\" -> False
      '[' : rest -> closed (depth + 1) rest
      ']' : rest -> closed (max 0 (depth - 1)) rest
      _ : rest -> closed depth rest
      [] -> depth == 0
