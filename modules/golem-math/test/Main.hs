module Main (main) where

import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isSpace, ord)
import Data.Foldable (for_)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import DefinitionSpec qualified
import Golem.Doc.IR (MathExpr (..))
import Golem.Math.Layout
import Golem.Math.MathML (Xml (..), mathExprToMathML)
import Golem.Math.Symbols
import Golem.Math.Syntax
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..))
import Golem.Syntax.Span (FileId (..), SrcSpan (..), mkSpan)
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

-- | The tree of a formula, and its diagnostics: the code, the source they point at and the message.
readCe :: Map.Map Text Macro -> Text -> (MathExpr, [(Text, Text, Text)])
readCe ms src =
  let (ns, ds) = parseMathWithDiags ms src
      pointed (SrcSpan _ a b) = TE.decodeUtf8Lenient (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))
      codeOf (DiagnosticCode code) = code
      shown d = let g = mathDiagnostic (mkSpan (FileId 0) 0 (BS.length (TE.encodeUtf8 src))) d in (codeOf (diagCode g), pointed (diagSpan g), diagMessage g)
   in (nodesToMathExpr ns, map shown ds)

ce :: Text -> Text
ce t = "\\ce{" <> t <> "}"

-- | The tree of a @\\ce@ without an error.
ceTree :: Text -> IO MathExpr
ceTree t = case readCe Map.empty (ce t) of
  (tree, []) -> pure tree
  (_, ds) -> assertFailure (T.unpack t <> ": " <> show ds)

-- | The characters of a tree, without the spaces; and whether each letter is upright.
treeChars :: MathExpr -> [(Char, Bool)]
treeChars = \case
  MathAtom t -> [(c, False) | c <- T.unpack t]
  MathSeq xs -> concatMap treeChars xs
  MathScript b sup sub -> treeChars b <> maybe [] treeChars sub <> maybe [] treeChars sup
  MathMatrix _ rows -> concatMap (concatMap treeChars) rows
  MathOp "mspace" _ -> []
  MathOp "mathrm" [MathAtom t] -> [(c, True) | c <- T.unpack t]
  MathOp _ xs -> concatMap treeChars xs

-- | The characters that the source of a @\\ce@ stands for (I3). The brackets on an arrow are part of the arrow.
sourceChars :: Text -> String
sourceChars =
  T.unpack
    . T.map (\case '-' -> '−'; '*' -> '⋅'; '#' -> '≡'; c -> c)
    . T.filter (\c -> not (isSpace c || c `elem` ("^_{}" :: String)))
    . T.replace "->" "→"
    . labels
    . T.replace "<-" "←"
    . T.replace "<->" "↔"
    . T.replace "<=>" "⇌"
  where
    labels t = case T.breakOn "->[" t of
      (_, "") -> t
      (left, right) -> left <> "->" <> T.filter (`notElem` ("[]" :: String)) (T.drop 2 right)

isLetter' :: Char -> Bool
isLetter' c = isAsciiLower c || isAsciiUpper c

chemicalFormulas :: TestTree
chemicalFormulas =
  testGroup
    "root ADR 0806: chemical formulas"
    [ testCase "I1, I2, I3, I7: every string of H 2 + - ^ space ( ) up to five characters" $
        for_ [T.pack s | len <- [0 .. 5 :: Int], s <- mapM (const "H2+-^ ()") [1 .. len]] $ \t -> do
          let result@(tree, ds) = readCe Map.empty (ce t)
              (wide, wideDs) = readCe Map.empty (ce ("  " <> T.replace " " "   " t <> " "))
          case ds of
            [] -> do
              assertBool ("I2 " <> show t) (and [ok | (c, ok) <- treeChars tree, isLetter' c])
              assertEqual ("I3 " <> show t) (sort (sourceChars t)) (sort (map fst (treeChars tree)))
              assertEqual ("I7 " <> show t) result (wide, wideDs)
            [(code, _, _)] -> do
              assertEqual ("I1 " <> show t) ("G02826", MathOp "merror" [MathAtom "\\ce"]) (code, tree)
              assertEqual ("I7 " <> show t) 1 (length wideDs)
            _ -> assertFailure ("I1 " <> show t <> ": " <> show ds),
      testGroup
        "I2, I3: the trees at the boundaries"
        [ testCase (T.unpack t) $ do
            tree <- ceTree t
            tree @?= expected
            sort (map fst (treeChars tree)) @?= sort (sourceChars t)
            assertBool "the letters are upright" (and [ok | (c, ok) <- treeChars tree, isLetter' c])
            -- the tree outlives the layout nodes (PDF) as well
            nodesToMathExpr (mathExprToNodes tree) @?= tree
        | (t, expected) <-
            [ ("H", up "H"),
              ("Cl", up "Cl"),
              ("H2O", MathSeq [sub (up "H") [n '2'], up "O"]),
              ("2H2O", MathSeq [n '2', thin, sub (up "H") [n '2'], up "O"]),
              ("2 H2O", MathSeq [n '2', thin, sub (up "H") [n '2'], up "O"]),
              ("1/2O2", MathSeq [n '1', MathAtom "/", n '2', thin, sub (up "O") [n '2']]),
              ("0.5 O2", MathSeq [n '0', MathAtom ".", n '5', thin, sub (up "O") [n '2']]),
              ("SO4^2-", MathSeq [up "S", sup (sub (up "O") [n '4']) [n '2', minus]]),
              ("Cl-", sup (up "Cl") [minus]),
              ("Fe^{III}", sup (up "Fe") [up "III"]),
              ("Fe^{II}Fe^{III}2O4", MathSeq [sup (up "Fe") [up "II"], sup (sub (up "Fe") [n '2']) [up "III"], sub (up "O") [n '4']]),
              ("[AgCl2]-", MathSeq [open '[', up "Ag", sub (up "Cl") [n '2'], sup (close ']') [minus]]),
              ("(Na+)2", MathSeq [open '(', sup (up "Na") [plus], sub (close ')') [n '2']]),
              ("^{227}_{90}Th^+", MathSeq [MathScript (MathSeq []) (Just (MathSeq [n '2', n '2', n '7'])) (Just (MathSeq [n '9', n '0'])), sup (up "Th") [plus]]),
              ("H{}^3HO", MathSeq [up "H", MathScript (MathSeq []) (Just (n '3')) Nothing, up "H", up "O"]),
              ("H^{3}HO", MathSeq [sup (up "H") [n '3'], up "H", up "O"]),
              ("^1_0n", MathSeq [MathScript (MathSeq []) (Just (n '1')) (Just (n '0')), up "n"]),
              ("^0_{-1}e^-", MathSeq [MathScript (MathSeq []) (Just (n '0')) (Just (MathSeq [minus, n '1'])), sup (up "e") [minus]]),
              ("2e-", MathSeq [n '2', thin, sup (up "e") [minus]]),
              ("NaCl(aq)", MathSeq [up "Na", up "Cl", open '(', up "aq", close ')']),
              ("C6H5-CHO", MathSeq [sub (up "C") [n '6'], sub (up "H") [n '5'], minus, up "C", up "H", up "O"]),
              ("CH2=CH2", MathSeq [up "C", sub (up "H") [n '2'], sign "=", up "C", sub (up "H") [n '2']]),
              ("HC#CH", MathSeq [up "H", up "C", sign "≡", up "C", up "H"]),
              ("A - B", MathSeq [up "A", mo "−", up "B"]),
              ("A = B", MathSeq [up "A", mo "=", up "B"]),
              ("CuSO4*5H2O", hydrate),
              ("CuSO4 * 5 H2O", hydrate),
              ("N2 + 3H2 <=> 2NH3", MathSeq [sub (up "N") [n '2'], mo "+", n '3', thin, sub (up "H") [n '2'], mo "⇌", n '2', thin, up "N", sub (up "H") [n '3']]),
              ("A -> B", MathSeq [up "A", mo "→", up "B"]),
              ("A <- B", MathSeq [up "A", mo "←", up "B"]),
              ("A <-> B", MathSeq [up "A", mo "↔", up "B"]),
              ("A ->[H2O] B", MathSeq [up "A", MathOp "munderover" [mo "→", MathSeq [], MathSeq [sub (up "H") [n '2'], up "O"]], up "B"]),
              ("A ->[+ e-][- H2O] B", MathSeq [up "A", MathOp "munderover" [mo "→", MathSeq [mo "−", sub (up "H") [n '2'], up "O"], MathSeq [mo "+", sup (up "e") [minus]]], up "B"])
            ]
        ],
      testGroup
        "I1: one G02826 at the first characters that cannot be read"
        [ testCase (T.unpack t) $ case readCe Map.empty (ce t) of
            (tree, [(code, at, message)]) -> do
              (code, at) @?= ("G02826", pointed)
              assertBool (T.unpack message) ("化学式を読めません: " `T.isPrefixOf` message)
              tree @?= MathOp "merror" [MathAtom "\\ce"]
            other -> assertFailure (show other)
        | (t, pointed) <-
            [ ("", "\\ce{}"),
              (" ", "\\ce{ }"),
              ("H^3HO", "^3"),
              ("NO_x", "x"),
              ("Fe^n+", "n"),
              ("x H2O", "x"),
              ("(CH2)n", "n"),
              ("cis-PtCl2", "cis"),
              ("A+B", "+"),
              ("A->B", "->"),
              ("A ->B", "B"),
              ("A <--> B", "<-->"),
              ("A <=>> B", "<=>>"),
              ("A <<=> B", "<<=>"),
              ("A <=>[H2O] B", "["),
              ("A ->[] B", "[]"),
              ("A ->[B -> C] D", "->"),
              ("BaSO4 v", "v"),
              ("BaSO4 ^", "^"),
              ("NO^{.-}", "."),
              ("A\\bond{-}B", "\\bond"),
              ("CuSO4.5H2O", "."),
              ("$n$H2O", "$"),
              ("\\alpha", "\\alpha"),
              ("A & B", "&"),
              ("A \\\\ B", "\\\\"),
              ("{H2}O", "{"),
              ("A +", "+"),
              ("+ A", "+"),
              ("A + + B", "+"),
              ("2", "2"),
              ("A 2", "2"),
              ("[A B]", " "),
              ("Cl--", "-")
            ]
        ],
      testCase "I1: a formula has one error, and the rest is read" $ do
        let (tree, ds) = readCe Map.empty "\\ce{NO_x+B} + \\ce{H}"
        [code | (code, _, _) <- ds] @?= ["G02826"]
        tree @?= MathSeq [MathOp "merror" [MathAtom "\\ce"], mo "+", up "H"],
      testCase "I1: the place in a display formula, and in text" $ do
        let src = "\\begin{align} A &= \\ce{H2O} \\\\ B &= \\text{x $\\ce{H2+O}$} \\end{align}"
            (_, ds) = parseDisplayWithDiags Map.empty src
            slice (a, b) = TE.decodeUtf8 (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))
        map (\d -> (mdCode d, slice (mdSpan d))) ds @?= [("G02826", "+")],
      testCase "a missing argument is G02804, and an open brace is G02805" $ do
        [code | (code, _, _) <- snd (readCe Map.empty "\\ce")] @?= ["G02804"]
        [code | (code, _, _) <- snd (readCe Map.empty "\\frac{\\ce}{2}")] @?= ["G02804"]
        [code | (code, _, _) <- snd (readCe Map.empty "\\ce{H")] @?= ["G02805"],
      testCase "a \\ce made by a macro is at the call, with the definition" $ do
        let at = (3, 9)
            ms = Map.fromList [("bad", Macro 0 "\\ce{NO_x}" (Just at)), ("wrap", Macro 1 "\\ce{#1}" (Just at))]
            places src = [(slice src (mdSpan d), mdDefSpan d) | d <- snd (parseMathWithDiags ms src)]
            rowPlaces src = [(slice src (mdSpan d), mdDefSpan d) | d <- snd (parseDisplayWithDiags ms src)]
            slice src (a, b) = TE.decodeUtf8 (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))
        for_ [places, rowPlaces] $ \f -> do
          f "x + \\bad" @?= [("\\bad", Just at)]
          f "x + \\wrap{NO_y}" @?= [("y", Nothing)],
      testCase "I5: a macro of the author named \\ce comes first" $ do
        let src = "\\newcommand{\\ce}[1]{\\text{#1}} \\ce{H+}"
        readCe Map.empty src @?= (MathOp "mtext" [MathAtom "H+"], []),
      testCase "I4: the same tree inline and in a display" $
        for_ ["H2O", "N2 + 3H2 <=> 2NH3", "SO4^2-"] $ \t -> do
          tree <- ceTree t
          let (Display rows, ds) = parseDisplayWithDiags Map.empty (ce t)
          ds @?= []
          map (map nodesToMathExpr . drCells) rows @?= [[tree]],
      testCase "the TeX, the MathML and the layout" $ do
        tree <- ceTree "SO4^2-"
        mathExprToTex tree @?= "\\mathrm{S} \\mathrm{O}_{4}^{2 −}"
        cl <- ceTree "Cl-"
        case mathExprToMathML False "" cl of
          XEl "math" _ [xml] -> xml @?= XEl "msup" [] [XEl "mi" [("mathvariant", "normal")] [XText "Cl"], XEl "mi" [] [XText "−"]]
          other -> assertFailure (show other)
        let box = layoutInline testMathFont (fst (parseMath' Map.empty (ce "O4^2-")))
            at c = [(x, y) | IGlyph x y _ _ g <- bItems box, g == ord c]
        case (at '4', at '2', at '−') of
          ([(x4, y4)], [(x2, y2)], [(xm, _)]) -> assertBool "the charge is raised, after the subscript" (x4 < x2 && x2 < xm && y4 < 0 && y2 > 0)
          other -> assertFailure (show other)
    ]
  where
    up = MathOp "mathrm" . pure . MathAtom
    n c = MathOp "mn" [MathAtom (T.singleton c)]
    mo = MathOp "mo" . pure . MathAtom
    sign = MathOp "mi" . pure . MathAtom
    minus = sign "−"
    plus = sign "+"
    thin = MathOp "mspace" [MathAtom "0.16666666666666666em"]
    open = sign . T.singleton
    close = sign . T.singleton
    seq' = \case [x] -> x; xs -> MathSeq xs
    sub b xs = MathScript b Nothing (Just (seq' xs))
    sup b xs = MathScript b (Just (seq' xs)) Nothing
    hydrate = MathSeq [up "Cu", up "S", sub (up "O") [n '4'], mo "⋅", n '5', thin, sub (up "H") [n '2'], up "O"]

main :: IO ()
main =
  defaultMain $
    testGroup
      "golem-math"
      [ chemicalFormulas,
        DefinitionSpec.tests,
        testCase "letters and operators" $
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
          let defSpan = (0, 15)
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
