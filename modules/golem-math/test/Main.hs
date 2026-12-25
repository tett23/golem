module Main (main) where

import Data.ByteString qualified as BS
import Data.Char (ord)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (MathExpr (..))
import Golem.Math.Layout
import Golem.Math.MathML (Xml (..), mathExprToMathML)
import Golem.Math.Symbols
import Golem.Math.Syntax
import Golem.Syntax.Span (FileId (..), mkSpan)
import Test.Tasty
import Test.Tasty.HUnit

parseMath' :: Map.Map Text Macro -> Text -> ([Node], [MathError])
parseMath' ms src = let (ns, ds) = parseMathWithDiags ms src in (ns, map mdError ds)

parseDisplay' :: Map.Map Text Macro -> Text -> (Display, [MathError])
parseDisplay' ms src = let (d, ds) = parseDisplayWithDiags ms src in (d, map mdError ds)

mkMacro :: Int -> Text -> Macro
mkMacro k b = Macro k b Nothing

testMathFont :: MathFont
testMathFont =
  MathFont
    { mfFace = 1,
      mfConstantRaw = \case
        0 -> 70 -- scriptPercentScaleDown
        1 -> 50 -- scriptScriptPercentScaleDown
        15 -> 250 -- axisHeight
        17 -> 400 -- superscriptShiftUp
        20 -> 200 -- subscriptShiftDown
        27 -> 50 -- fractionRuleThickness
        28 -> 400 -- fractionNumeratorShiftUp
        30 -> 400 -- fractionDenominatorShiftDown
        32 -> 100 -- fractionNumeratorGapMin
        34 -> 100 -- fractionDenominatorGapMin
        _ -> 100,
      mfUnitsPerEm = 1000,
      mfGlyph = \_ c -> Just (ord c),
      mfMetrics = \g ->
        if g == ord (styleChar VItalic 'W')
          then (8, (0, 0, 8, 1))
          else
            if g == ord (styleChar VItalic 'N')
              then (5, (0, 0, 5, 1))
              else (1 % 2, (0, -(1 % 10), 1 % 2, 7 % 10)),
      mfItalic = const 0,
      mfTopAccent = const Nothing,
      mfVariants = \_ _ -> [],
      mfAssembly = \_ _ -> ([], 0),
      mfMinOverlap = const (1 % 10),
      mfKern = \_ _ _ -> 0,
      mfText = \t -> [(1, ord c, T.singleton c, 1 % 2, (0, 0, 1 % 2, 7 % 10)) | c <- T.unpack t]
    }

main :: IO ()
main =
  defaultMain $
    testGroup
      "golem-math"
      [ testCase "letters and operators" $
          fst (parseMath' Map.empty "a+b") @?= [NChar VNormal 'a' Ord, NChar VNormal '+' Bin, NChar VNormal 'b' Ord],
        testCase "scripts and primes" $
          fst (parseMath' Map.empty "x_i^2") @?= [NScripts (NChar VNormal 'x' Ord) (Just [NChar VNormal '2' Ord]) (Just [NChar VNormal 'i' Ord])],
        testCase "frac and sqrt index" $
          fst (parseMath' Map.empty "\\frac{1}{\\sqrt[3]{x}}")
            @?= [NFrac FracRule Nothing [NChar VNormal '1' Ord] [NSqrt (Just [NChar VNormal '3' Ord]) [NChar VNormal 'x' Ord]]],
        testGroup
          "root ADR 0640: the class of a symbol and the limits of an operator outlive the semantic IR"
          [ testCase (T.unpack src) $
              let nodes = fst (parseMath' Map.empty src)
               in mathExprToNodes (nodesToMathExpr nodes) @?= nodes
          | src <- ["1-2", "1\\iff 2", "1\\propto 2", "1:2", "1\\mapsto 2", "\\{1\\}", "\\bigcup_{1}^{2}3", "\\bigcap_{1}3", "\\sum_{1}3", "\\int_{1}^{2}3", "\\lim_{1}3", "\\limsup_{1}3", "\\sin 3"]
          ],
        testGroup
          "root ADR 0639: an alphabet goes down to the letters and outlives the semantic IR"
          $ let through src = mathExprToNodes (nodesToMathExpr (fst (parseMath' Map.empty src)))
                up c = NChar VUpright c Ord
                plain c = NChar VNormal c Ord
             in [ testCase "\\mathrm" $ through "\\mathrm{H_2O}" @?= [NScripts (up 'H') Nothing (Just [plain '2']), up 'O'],
                  testCase "\\mathbf" $ through "\\mathbf{A_x}" @?= [NScripts (plain '\x1D400') Nothing (Just [plain '\x1D431'])],
                  testCase "in a fraction" $ through "\\mathrm{\\frac{A}{B}}" @?= [NFrac FracRule Nothing [up 'A'] [up 'B']],
                  testCase "an alphabet inside another" $ through "\\mathrm{A\\mathbf{B}}" @?= [up 'A', plain '\x1D401'],
                  testCase "a letter without one stays in italics" $ through "A" @?= [plain '\x1D434'],
                  testCase "in TeX, the letters of a name are one word" $
                    mathExprToTex (nodesToMathExpr (fst (parseMath' Map.empty "\\mathrm{id}_1 + 2\\mathrm{GL} = 3")))
                      @?= "\\mathrm{id}_{1} + 2 \\mathrm{GL} = 3",
                  testCase "in MathML" $
                    mathExprToMathML False "" (nodesToMathExpr (fst (parseMath' Map.empty "\\mathrm{A}")))
                      @?= XEl "math" [("xmlns", "http://www.w3.org/1998/Math/MathML"), ("display", "inline"), ("alttext", "")] [XEl "mi" [("mathvariant", "normal")] [XText "A"]]
                ],
        testCase "unknown commands are each reported" $
          snd (parseMath' Map.empty "\\foo + \\bar x + \\color{red}") @?= [UnknownCommand "foo", Unsupported "color"],
        testCase "left right" $
          snd (parseMath' Map.empty "\\left( x \\right]") @?= [],
        testCase "unmatched left" $
          snd (parseMath' Map.empty "\\left( x") @?= [UnmatchedLeft],
        testCase "newcommand in the formula" $
          fst (parseMath' Map.empty "\\newcommand{\\RR}{\\mathbb{R}} \\RR")
            @?= [NVariant VDoubleStruck [NChar VNormal 'R' Ord]],
        testCase "book macros with an argument" $
          fst (parseMath' (Map.fromList [("norm", mkMacro 1 "\\lVert #1 \\rVert")]) "\\norm{x}")
            @?= [NChar VNormal '‖' Open, NChar VNormal 'x' Ord, NChar VNormal '‖' Close],
        testCase "align rows with tags, labels and notag" $ do
          let (Display rows, es) = parseDisplay' Map.empty "\\begin{align} a &= b \\label{e1} \\\\ c &= d \\notag \\\\ e &= f \\tag{*} \\end{align}"
          es @?= []
          map drLabel rows @?= [Just "e1", Nothing, Nothing]
          map drNumbered rows @?= [True, False, True]
          map drTag rows @?= [Nothing, Nothing, Just "*"]
          map (length . drCells) rows @?= [2, 2, 2],
        testCase "root ADR 0702 I1, I2: retain display rows and cells" $ do
          let src = "\\begin{align}\n  \\vec{x} &= \\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix} \\label{eq1} \\\\\n  &= \\vec{y} \\tag{*}\n\\end{align}"
              macros = Map.fromList [("vec", mkMacro 1 "\\mathbf{#1}")]
              (Display rows, diags) = parseDisplayWithDiags macros src
          diags @?= []
          length rows @?= 2
          case rows of
            [r1, r2] -> do
              -- Original source retains macro call & inner '&', excludes numbering commands
              drSource r1 @?= "\\vec{x} &= \\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}"
              drSource r2 @?= "&= \\vec{y}"
              drLabel r1 @?= Just "eq1"
              drTag r2 @?= Just "*"
              drNumbered r1 @?= True
              drNumbered r2 @?= True
              -- UTF-8 byte spans point into the original formula excluding outer env and \\\\
              let slice (s, e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 src)))
              assertBool "r1 span starts with \\vec{x}" ("\\vec{x}" `T.isPrefixOf` slice (drSpan r1))
              assertBool "r1 span ends with \\label{eq1}" ("\\label{eq1}" `T.isSuffixOf` slice (drSpan r1))
              assertBool "r2 span starts with &=" ("&=" `T.isPrefixOf` slice (drSpan r2))
              -- Cell counts and empty leading cell in r2
              length (drCells r1) @?= 2
              length (drCells r2) @?= 2
              case drCells r2 of
                c1 : _ -> do
                  c1 @?= []
                  nodesToMathExpr c1 @?= MathSeq []
                [] -> assertFailure "expected 2 cells"
            _ -> assertFailure "expected 2 rows"
          -- Single expression without outer delimiters gives 1 row, 1 cell
          let (Display singleRows, singleDiags) = parseDisplayWithDiags macros "\\vec{a} + b"
          singleDiags @?= []
          case singleRows of
            [sr] -> do
              drSource sr @?= "\\vec{a} + b"
              length (drCells sr) @?= 1
            _ -> assertFailure "expected 1 row",
        testCase "root ADR 0702 I3: diagnose macro-generated display structure" $ do
          let defSpan = mkSpan (FileId 0) 0 15
              macros =
                Map.fromList
                  [ ("rowbrk", Macro 0 "a \\\\ b" (Just defSpan)),
                    ("maketag", Macro 0 "\\tag{1}" (Just defSpan)),
                    ("mat", Macro 0 "\\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}" (Just defSpan))
                  ]
              src = "\\begin{align} \\rowbrk & \\maketag \\\\ \\mat &= 0 \\end{align}"
              (Display rows, diags) = parseDisplayWithDiags macros src
          length rows @?= 2
          -- \\rowbrk and \\maketag produce G02818; nested \\mat does not
          let g02818 = [d | d@(MathDiag _ (MacroGeneratedDisplayStructure _) _ _) <- diags]
          length g02818 @?= 2
          case g02818 of
            [d1, d2] -> do
              let slice (s, e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 src)))
              slice (mdSpan d1) @?= "\\rowbrk"
              mdDefSpan d1 @?= Just defSpan
              slice (mdSpan d2) @?= "\\maketag"
              mdDefSpan d2 @?= Just defSpan
            _ -> assertFailure "expected 2 G02818 diagnostics",
        testCase "mathml escapes alttext and converts MathExpr" $ do
          let expr = nodesToMathExpr (fst (parseMath' Map.empty "a<b"))
          mathExprToMathML False "a<b" expr @?= XEl "math" [("xmlns", "http://www.w3.org/1998/Math/MathML"), ("display", "inline"), ("alttext", "a<b")] [XEl "mrow" [] [XEl "mi" [] [XText "\119886"], XEl "mo" [] [XText "<"], XEl "mi" [] [XText "\119887"]]],
        testCase "root ADR 0639 I6: expansion depth 64 vs 65, blackboard bold R, and non-Latin unchanged" $ do
          let (validMs, errs) = parseStyleMacros (Map.fromList [("R", "\\mathbb{R}")])
          errs @?= []
          let exprSym = nodesToMathExpr (fst (parseMath' validMs "\\symbb{R}"))
              exprBb = nodesToMathExpr (fst (parseMath' validMs "\\mathbb{R}"))
              exprUni = nodesToMathExpr (fst (parseMath' validMs "\x211D"))
              exprMacro = nodesToMathExpr (fst (parseMath' validMs "\\R"))
          exprSym @?= exprBb
          exprBb @?= exprUni
          exprMacro @?= exprBb
          nodesToMathExpr (fst (parseMath' Map.empty "\\symbb{あ}")) @?= nodesToMathExpr (fst (parseMath' Map.empty "あ"))
          let nm i = T.replicate (i + 1) "a"
              chain n = Map.fromList [(nm i, Macro 0 (if i == n then "x" else "\\" <> nm (i + 1)) Nothing) | i <- [0 .. n :: Int]]
          map mdError (snd (parseMathWithDiags (chain 64) "\\a")) @?= []
          map mdError (snd (parseMathWithDiags (chain 65) "\\a")) @?= [MacroTooDeep]
          snd (parseStyleMacros (Map.fromList [("bad1", "x"), ("good", "{a")]))
            @?= [("bad1", "マクロ名は空でない英字列にします"), ("good", "マクロ本体の波括弧が対応していません")],
        testCase "root ADR 0640 I1, I6: box metrics and fraction alignment" $ do
          let fracNodes = fst (parseMath' Map.empty "\\frac{N}{W}")
              b1 = layoutDisplay testMathFont fracNodes
              b2 = layoutDisplay testMathFont fracNodes
              nOrd = ord (styleChar VItalic 'N')
              wOrd = ord (styleChar VItalic 'W')
          b1 @?= b2
          case [(rx, ry, rw, rh) | IRule rx ry rw rh <- bItems b1] of
            [(rx, ry, rw, rh)] -> do
              rw @?= 8
              case [x | IGlyph x _ _ _ g <- bItems b1, g == nOrd] of
                [nx] -> (nx - rx) @?= (3 % 2)
                other -> assertFailure ("expected numerator glyph N, got: " <> show other)
              let numYs = [y | IGlyph _ y _ _ g <- bItems b1, g == nOrd]
                  denYs = [y | IGlyph _ y _ _ g <- bItems b1, g == wOrd]
              case (numYs, denYs) of
                ([ny], [dy]) -> do
                  assertBool "numerator bottom above rule top" (ny >= ry + rh)
                  assertBool "denominator top below rule bottom" (dy + 1 <= ry)
                _ -> assertFailure "expected N and W glyphs"
            other -> assertFailure ("expected 1 fraction rule, got: " <> show other),
        testCase "root ADR 0640 I4: inline break points after relation and binary operator" $ do
          let pieces = layoutInlinePieces testMathFont (fst (parseMath' Map.empty "a + b = c"))
          map (gapPenalty . snd) pieces @?= [10000, 700, 10000, 500, 10000],
        testCase "root ADR 0640 I5: superscript baseline above subscript baseline" $ do
          let b = layoutInline testMathFont (fst (parseMath' Map.empty "x^2_i"))
              supYs = [y | IGlyph _ y _ _ g <- bItems b, g == ord '2']
              subYs = [y | IGlyph _ y _ _ g <- bItems b, g == ord (styleChar VItalic 'i')]
          case (supYs, subYs) of
            ([sy], [iy]) -> assertBool "superscript above subscript" (sy > iy)
            other -> assertFailure ("expected sup and sub glyphs, got: " <> show other)
      ]
