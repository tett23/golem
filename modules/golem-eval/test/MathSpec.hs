module MathSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Cbor (documentTerm, termDocumentE)
import Golem.Doc.IR
import Golem.Eval.File.Block (evalFile, styleMathMacroDiags)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..))
import Golem.Math.MathML (Xml (..), mathExprToMathML)
import Golem.Parser (ParserOptions (..), parseAstWith)
import Golem.Project.Style.Types (Style (..), defaultStyle)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..), SrcSpan (..))
import Support (baseCtx)
import Test.Tasty
import Test.Tasty.HUnit

evalWith :: Bool -> FileId -> Text -> EvalResult
evalWith mathOn fid src =
  let (ast, _, _) = parseAstWith (ParserOptions mathOn) fid src
   in evalFile (baseCtx {ctxFile = fid, ctxMathEnabled = mathOn}) ast

tests :: TestTree
tests =
  testGroup
    "math evaluation (root ADR 0703)"
    [ testCase "root ADR 0703 I1: math disabled keeps code blocks and dollar text" $ do
        let src = "$x$\n\n```math\na = b\n```\n"
            res = evalWith False (FileId 1) src
        erDiagnostics res @?= []
        case map blockBody (docBlocks (erDocument res)) of
          [Paragraph Nothing [Text _ "$x$"], CodeBlock _] -> pure ()
          other -> assertFailure ("unexpected blocks: " <> show other),
      testCase "root ADR 0703 I3: consume evaluated math without the macro environment" $ do
        let src = "$\\newcommand{\\RR}{\\mathbb{R}} \\RR$\n\n```math\n\\begin{align} \\RR &= x \\end{align}\n```\n"
            res = evalWith True (FileId 1) src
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
      testCase "root ADR 0703 I4: discard macros from a failed formula" $ do
        let src = "$\\newcommand{\\ok}{x} \\ok$ と $\\newcommand{\\bad}{y} \\unknowncmd$ と $\\ok + \\bad$\n"
            res1 = evalWith True (FileId 1) src
            codes = map diagCode (erDiagnostics res1)
        codes @?= [DiagnosticCode "G02802", DiagnosticCode "G02802"]
        case map blockBody (docBlocks (erDocument res1)) of
          [Paragraph Nothing [MathInline {}, Text _ _, MathInline {}, Text _ _, MathInline _ _ thirdExpr]] ->
            thirdExpr
              @?= MathSeq
                [ MathAtom "\119909",
                  MathOp "mo" [MathAtom "+"],
                  MathOp "merror" [MathAtom "\\bad"]
                ]
          other -> assertFailure ("unexpected blocks: " <> show other)
        let res2 = evalWith True (FileId 2) "$\\ok$\n"
        map diagCode (erDiagnostics res2) @?= [DiagnosticCode "G02802"],
      testCase "root ADR 0639 I1, I2, I3, I4, I8: prose math, unclosed dollar, code, and escaped dollar" $ do
        let plain = "普通の段落。\n"
        docBlocks (erDocument (evalWith False (FileId 1) plain)) @?= docBlocks (erDocument (evalWith True (FileId 1) plain))
        let (ast, _, synDiags) = parseAstWith (ParserOptions True) (FileId 1) "$x$ と \\$5 と [code: $TAG] と $a\n"
            res = evalFile (baseCtx {ctxFile = FileId 1, ctxMathEnabled = True}) ast
        map diagCode synDiags @?= [DiagnosticCode "G02800"]
        erDiagnostics res @?= []
        case map blockBody (docBlocks (erDocument res)) of
          [Paragraph Nothing [MathInline _ "x" _, Text _ " と $5 と ", CharStyle _ "code" [Text _ "$TAG"], Text _ " と $a"]] -> pure ()
          other -> assertFailure ("unexpected blocks: " <> show other),
      testCase "root ADR 0639 I5, I6: command errors, style.toml [math.macros], and G02813/G02815/G02816/G02817" $ do
        let ctx = baseCtx {ctxFile = FileId 1, ctxMathEnabled = True, ctxStyle = defaultStyle {stMathMacros = Map.singleton "R" "\\mathbb{R}"}}
            (ast, _, _) = parseAstWith (ParserOptions True) (FileId 1) "$\\R$ と $\\foo$ と $\\def$ と $a \\\\ b$ と $\\newcommand{}{x}$ と $\\begin{align}a\\end{align}$\n"
            res = evalFile ctx ast
        map diagCode (erDiagnostics res)
          @?= map DiagnosticCode ["G02802", "G02803", "G02813", "G02815", "G02817"]
        case map blockBody (docBlocks (erDocument res)) of
          [Paragraph Nothing (MathInline _ "\\R" expr : _)] -> expr @?= MathAtom "\x211D"
          other -> assertFailure ("unexpected blocks: " <> show other)
        map diagCode (styleMathMacroDiags (FileId 9) (Map.singleton "bad_1" "{x")) @?= [DiagnosticCode "G02816"],
      testCase "root ADR 0639 I2, I3, I4, I8: math in @caption of a figure, a table and a code block, and in @toc-title" $ do
        let evalSyn src =
              let (ast, _, ds) = parseAstWith (ParserOptions True) (FileId 1) src
                  res = evalFile (baseCtx {ctxFile = FileId 1, ctxMathEnabled = True}) ast
               in (map diagCode (ds <> erDiagnostics res), map blockBody (docBlocks (erDocument res)))
            caption = "共通部分 $A \\cap B$（左）と差 $A  \\setminus\\{x\\}$, \\$5 [strong: $x$]"
            check = \case
              [Text _ "共通部分 ", MathInline _ "A \\cap B" _, Text _ "（左）と差 ", MathInline _ "A \\setminus\\{x\\}" _, Text _ ", $5 ", CharStyle _ "strong" [MathInline _ "x" _]] -> pure ()
              other -> assertFailure ("unexpected caption: " <> show other)
        case evalSyn ("@caption " <> caption <> "\n```tikz alt=\"線\"\n\\draw (0,0) -- (1,0);\n```\n") of
          ([], [FigureBlock f]) | [Block _ _ _ (Paragraph Nothing is)] <- figCaption f -> check is
          other -> assertFailure ("unexpected figure: " <> show other)
        case evalSyn ("@caption " <> caption <> "\n| a |\n| --- |\n| b |\n") of
          ([], [TableBlock t]) | Just is <- tableCaption t -> check is
          other -> assertFailure ("unexpected table: " <> show other)
        case evalSyn ("@caption " <> caption <> "\n```haskell\nx\n```\n") of
          ([], [CodeBlock c]) | Just is <- codeCaption c -> check is
          other -> assertFailure ("unexpected code: " <> show other)
        case evalSyn ("@toc-title " <> caption <> "\n# 題\n") of
          ([], [Heading _ a _]) | Just is <- haTocTitle a -> check is
          other -> assertFailure ("unexpected heading: " <> show other)
        let table line = evalSyn ("@caption " <> line <> "\n| a |\n| --- |\n| b |\n")
        case table "閉じない $a と [strong: b] $" of
          (codes, [TableBlock t]) | Just is <- tableCaption t -> do
            codes @?= [DiagnosticCode "G02800", DiagnosticCode "G02800"]
            case is of
              [Text _ "閉じない $a と ", CharStyle _ "strong" [Text _ "b"], Text _ " $"] -> pure ()
              other -> assertFailure ("unexpected caption: " <> show other)
          other -> assertFailure ("unexpected table: " <> show other)
        fst (table "空 $$ の数式") @?= [DiagnosticCode "G02801"]
        case evalWith False (FileId 1) "@caption 値は $a$\n| a |\n| --- |\n| b |\n" of
          res
            | [Block _ _ _ (TableBlock t)] <- docBlocks (erDocument res), Just [Text _ "値は $a$"] <- tableCaption t -> pure ()
            | otherwise -> assertFailure ("unexpected table: " <> show (erDocument res)),
      testCase "root ADR 0642, 0701: tikz fence builds FigureTikz with alt, options, caption and checks missing alt" $ do
        let okSrc = "@label fig-t1\n```tikz alt=\"線\" options=\"scale=2\" caption=\"図の説明\"\n\\draw (0,0) -- (1,0);\n```\n"
            okRes = evalWith True (FileId 1) okSrc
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
        let badSrc = "```tikz\n\\draw (0,0) -- (1,0);\n```\n"
            badRes = evalWith True (FileId 2) badSrc
        map diagCode (erDiagnostics badRes) @?= [DiagnosticCode "G02028"]
        docBlocks (erDocument badRes) @?= [],
      testCase "root ADR 0782 I1, I2, I3: the caption of a tikz fence is caption text" $ do
        let bodyOf value = snd (figureOf ("```tikz caption=\"" <> value <> "\" alt=\"a\"\n```\n"))
            plain = map erased
        plain (bodyOf "図の説明") @?= plain [Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) "図の説明"]]
        case bodyOf "共通部分 $A \\cap B$（左）" of
          [Paragraph Nothing [Text _ "共通部分 ", MathInline _ "A \\cap B" _, Text _ "（左）"]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        forM_ [("値は \\$5", "値は $5"), ("\\\\", "\\"), ("\\\"引用\\\" の例", "\"引用\" の例")] $ \(value, expected) ->
          plain (bodyOf value) @?= plain [Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) expected]]
        case bodyOf "$\\text{\\\"}$" of
          [Paragraph Nothing [MathInline _ "\\text{\"}" _]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        case bodyOf "[strong: 太字] と ]" of
          [Paragraph Nothing [CharStyle _ "strong" [Text _ "太字"], Text _ " と ]"]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        fst (figureOf "```tikz caption=\"$$\" alt=\"a\"\n```\n") @?= ["G02801"]
        fst (figureOf "```tikz caption=\"$E[3]$\" alt=\"a\"\n```\n") @?= ["G01021", "G02800"],
      testCase "root ADR 0782 I2: every short caption is read as that of @caption" $
        forM_ [T.pack v | n <- [1 .. 4], v <- replicateM n "a $\\[]=:", comparable v] $ \value -> do
          let (codes, body) = figureOf ("```tikz caption=\"" <> value <> "\" alt=\"a\"\n```\n")
              (codes', body') = figureOf ("@caption " <> value <> "\n```tikz alt=\"a\"\n```\n")
          -- a syntax error of the line of @caption can part it from the fence (G02010)
          assertEqual (show value) (filter (/= "G02010") codes') codes
          if "G02010" `elem` codes' then pure () else assertEqual (show value) (map erased body') (map erased body),
      testCase "root ADR 0782 I5: the ranges of the caption are in the value" $ do
        let value = "日本語の $a$ と $b"
            before = "前の段落。\n\n```tikz alt=\"a\" caption=\""
            src = before <> value <> "\"\n```\n"
            (ast, _, ds) = parseAstWith (ParserOptions True) (FileId 1) src
            start = utf8 before
            end = start + utf8 value
            res = evalFile (baseCtx {ctxFile = FileId 1, ctxMathEnabled = True}) ast
        map diagCode ds @?= [DiagnosticCode "G02800"]
        [(spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds] @?= [(start + utf8 "日本語の $a$ と ", start + utf8 "日本語の $a$ と $")]
        case [is | Block _ _ _ (FigureBlock f) <- docBlocks (erDocument res), Block _ _ _ (Paragraph _ is) <- figCaption f] of
          [[Text s1 "日本語の ", MathInline s2 "a" _, Text s3 " と $b"]] -> do
            (spanStart s2, spanEnd s2) @?= (start + utf8 "日本語の $", start + utf8 "日本語の $a")
            forM_ [s1, s2, s3] $ \s -> assertBool (show s) (start <= spanStart s && spanEnd s <= end)
          other -> assertFailure ("unexpected caption: " <> show other),
      testCase "root ADR 0782 I4, I7 and the forms of the value" $ do
        let blocks src = map blockBody (docBlocks (erDocument (evalWith True (FileId 1) src)))
            fence args = "```tikz alt=\"a\" " <> args <> "\n```\n"
        [figAlt f | FigureBlock f <- blocks "```tikz alt=\"$x$ \\cap\"\n```\n"] @?= ["$x$ cap"]
        let captionOf = map erased . snd . figureOf
            text t = [erased (Paragraph Nothing [Text (SrcSpan (FileId 1) 0 0) t])]
        captionOf ("@caption 後\n" <> fence "caption=\"前\"") @?= text "後"
        captionOf (fence "caption=語") @?= text "語"
        captionOf (fence "caption=[= \"$x$\"]") @?= text "$x$"
        captionOf (fence "**[{\"caption\": \"$x$\"}]") @?= text "$x$"
        case snd (figureOf (fence "caption=[strong: $x$]")) of
          [Paragraph Nothing [CharStyle _ "strong" [MathInline _ "x" _]]] -> pure ()
          other -> assertFailure ("unexpected caption: " <> show other)
        forM_ ["", " "] $ \value -> figureOf (fence ("caption=\"" <> value <> "\"")) @?= (["G02170"], [])
    ]
  where
    -- the codes of the diagnostics and the bodies of the caption of the one figure
    figureOf src =
      let (ast, _, ds) = parseAstWith (ParserOptions True) (FileId 1) src
          res = evalFile (baseCtx {ctxFile = FileId 1, ctxMathEnabled = True}) ast
       in ( [code | Diagnostic {diagCode = DiagnosticCode code} <- ds <> erDiagnostics res],
            concat [map blockBody (figCaption f) | Block _ _ _ (FigureBlock f) <- docBlocks (erDocument res)]
          )
    utf8 = BS.length . TE.encodeUtf8
    -- the shown body without the ranges
    erased = T.concat . dropRanges . T.splitOn "SrcSpan {" . T.pack . show
    dropRanges = \case
      x : xs -> x : map (T.drop 1 . T.dropWhile (/= '}')) xs
      [] -> []
    -- not blank, a closed string literal, and every [ closed in the value
    comparable v = any (/= ' ') v && closed (0 :: Int) v
    closed depth = \case
      '\\' : _ : rest -> closed depth rest
      "\\" -> False
      '[' : rest -> closed (depth + 1) rest
      ']' : rest -> closed (max 0 (depth - 1)) rest
      _ : rest -> closed depth rest
      [] -> depth == 0
