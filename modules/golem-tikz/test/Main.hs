module Main (main) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (LocatedText (..))
import Golem.Syntax.Span (FileId (..), SrcSpan (..))
import Golem.Tikz
import Golem.Tikz.IR
import Golem.Tikz.Math (cosDeg, expD, lnD, sinDeg, sqrtD)
import Test.Tasty
import Test.Tasty.HUnit

env :: TikzEnv
env =
  TikzEnv
    { teColor = const Nothing,
      teNode = \t -> NodeBox (fromIntegral (T.length t) * 5) 7 2,
      teFontSize = 10,
      teStyles = Map.empty
    }

loc :: Text -> [LocatedText]
loc src = go 0 (T.splitOn "\n" src)
  where
    go _ [] = []
    go off (l : ls) =
      let len = T.length l
       in LocatedText (SrcSpan (FileId 0) off (off + len)) l : go (off + len + 1) ls

compile :: Text -> Either [TikzDiagnostic] TikzFigure
compile src = compileTikz env Nothing (loc src)

codes :: Text -> [Text]
codes = either (map tdCode) (const []) . compile

main :: IO ()
main =
  defaultMain $
    testGroup
      "root ADR 0642 golem-tikz"
      [ testCase "root ADR 0642 I1: empty tikz fence gives zero-sized figure with no errors" $ do
          case compile "" of
            Right fig -> do
              tfWidth fig @?= 0
              tfHeight fig @?= 0
              tfItems fig @?= []
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0642 I1: single line gives one path" $ do
          case compile "\\draw (0,0) -- (1,0);" of
            Right fig ->
              length [() | PathItem _ <- tfItems fig] @?= 1
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0642 I1: node math and literal parts" $ do
          case compile "\\node at (0,0) {$x$ and A};" of
            Right fig ->
              [tlContent l | LabelItem l <- tfItems fig] @?= [[Formula "x", Literal " and A"]]
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0642 I1: transcendental functions and default 101-point plot" $ do
          assertBool "sin(30)" (abs (sinDeg 30 - 0.5) < 1e-12)
          assertBool "cos(60)" (abs (cosDeg 60 - 0.5) < 1e-12)
          assertBool "sqrt(2)" (abs (sqrtD 2 - 1.4142135623730951) < 1e-12)
          assertBool "exp(1)" (abs (expD 1 - 2.718281828459045) < 1e-12)
          assertBool "ln(e)" (abs (lnD (expD 1) - 1) < 1e-12)
          case compile "\\begin{axis}\\addplot {sin(deg(x))};\\end{axis}" of
            Right fig ->
              let plotPaths = [length (tpShape p) | PathItem p <- tfItems fig, length (tpShape p) > 10]
               in assertBool "101 sample points" (101 `elem` plotPaths)
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0642 I2: unsupported commands, libraries, environments and recovery" $ do
          codes "\\foo (0,0) -- (1,0);" @?= ["G08811"]
          codes "\\usetikzlibrary{arrows}\n\\draw (0,0) -- (1,0);" @?= ["G08811"]
          codes "\\shade (0,0) rectangle (1,1);" @?= ["G08811"]
          codes "\\begin{unknown} x \\end{unknown}" @?= ["G08818"]
          codes "\\begin{axis}\\addplot table {x y};\\end{axis}" @?= ["G08819"]
          codes "\\draw[badkey=1] (0,0) -- (1,0);\n\\foo (0,0);\n\\draw (0,0) -- (2,0);" @?= ["G08812", "G08811"],
        testCase "root ADR 0642 I7: cmyk colours, swatches, and mixing" $ do
          case compile "\\draw[color=red!50] (0,0) -- (1,0);" of
            Right fig ->
              [tpStroke p | PathItem p <- tfItems fig] @?= [Just (CmykColor 0 5000 5000 0)]
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds)
          case compile "\\draw[color={cmyk:cyan,1;magenta,0;yellow,0;black,0.25}] (0,0) -- (1,0);" of
            Right fig ->
              [tpStroke p | PathItem p <- tfItems fig] @?= [Just (CmykColor 10000 0 0 2500)]
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0642 I8: unsupported colour models" $ do
          codes "\\draw[color={rgb:red,1}] (0,0) -- (1,0);" @?= ["G08815"]
          codes "\\draw[color={HTML:FF0000}] (0,0) -- (1,0);" @?= ["G08815"]
          codes "\\draw[color={hsb:hue,0.5;saturation,1;brightness,1}] (0,0) -- (1,0);" @?= ["G08815"],
        testCase "root ADR 0642 I1, I2: plots and arrows" $ do
          codes "\\begin{axis}\\addplot coordinates {(0,0) (1,1)};\\end{axis}" @?= []
          codes "\\begin{tikzcd} A \\ar[r] & B \\ar[rr] \\end{tikzcd}" @?= ["G08817"]
          codes "\\begin{axis}\\addplot3 {x};\\end{axis}" @?= ["G08820"]
          codes "\\draw[badkey=1] (0,0) -- (1,0);\n\\draw (0,0) -- (2,0);" @?= ["G08812"],
        testCase "root ADR 0642 I1: samples boundaries" $ do
          codes "\\begin{axis}\\addplot[samples=1] {x};\\end{axis}" @?= ["G08821"]
          codes "\\begin{axis}\\addplot[samples=65536] {x};\\end{axis}" @?= ["G08821"]
          codes "\\begin{axis}\\addplot[samples=2] {x};\\end{axis}" @?= []
          codes "\\begin{axis}\\addplot[samples=65535] {x};\\end{axis}" @?= [],
        testCase "root ADR 0690 I1, I2: double-line geometry and tips" $ do
          case compile "\\draw[double, double distance=1.4pt] (0,0) -- (2,1);" of
            Right fig ->
              length [() | PathItem _ <- tfItems fig] @?= 3
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds)
          case compile "\\begin{tikzcd} A \\ar[r, equal] & B \\ar[r, Rightarrow] & C \\end{tikzcd}" of
            Right fig ->
              -- equal: 3 bands (no tip), Rightarrow: 3 bands + 1 Implies tip = 7 paths
              length [() | PathItem _ <- tfItems fig] @?= 7
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0690 I3: preserve single arrows" $ do
          let bb = "\\useasboundingbox (-0.5,-0.5) rectangle (2.5,1.5);\n"
              single1 = compile (bb <> "\\draw[->] (0,0) -- (2,0);")
              single2 = compile (bb <> "\\draw[->] (0,0) -- (2,0);\n\\draw[double] (0,1) -- (2,1);")
          case (single1, single2) of
            (Right f1, Right f2) ->
              take 2 (tfItems f2) @?= take 2 (tfItems f1)
            _ -> assertFailure "expected single arrow to compile",
        testCase "root ADR 0690 I4: reject unsupported double lines" $ do
          codes "\\draw[double distance=0pt] (0,0) -- (1,0);" @?= ["G08816"]
          codes "\\draw[double] (0,0) -- (0,0);" @?= ["G08816"]
          codes "\\draw[double] (0,0) .. controls (1,1) and (2,1) .. (3,0);" @?= ["G08812"]
          codes "\\draw[double, dashed] (0,0) -- (1,0);" @?= ["G08812"]
          codes "\\draw[double, opacity=0.5] (0,0) -- (1,0);" @?= ["G08812"]
          codes "\\draw[double, line cap=round] (0,0) -- (1,0);" @?= ["G08812"]
          codes "\\draw[double=nosuchswatch] (0,0) -- (1,0);" @?= ["G08814"],
        testCase "root ADR 0692 I1, I2, I3: named arrow endpoints" $ do
          let forward =
                T.unlines
                  [ "\\begin{tikzcd}",
                    "A \\ar[r, bend left, \"\"{name=U, below}] \\ar[r, bend right, \"\"{name=D, above}] & B \\\\",
                    "\\ar[from=U, to=D, Rightarrow]",
                    "\\end{tikzcd}"
                  ]
              backward =
                T.unlines
                  [ "\\begin{tikzcd}",
                    "\\ar[from=U, to=D, Rightarrow] \\\\",
                    "A \\ar[r, bend left, \"\"{name=U, below}] \\ar[r, bend right, \"\"{name=D, above}] & B",
                    "\\end{tikzcd}"
                  ]
          case (compile forward, compile backward) of
            (Right f1, Right f2) -> do
              -- Empty named labels emit no LabelItem
              [l | LabelItem l <- tfItems f1, null (tlContent l)] @?= []
              -- Forward and backward references produce the same number of paths and labels
              length [() | PathItem _ <- tfItems f1] @?= length [() | PathItem _ <- tfItems f2]
              length [() | LabelItem _ <- tfItems f1] @?= length [() | LabelItem _ <- tfItems f2]
            (Left ds, _) -> assertFailure ("forward failed: " <> show ds)
            (_, Left ds) -> assertFailure ("backward failed: " <> show ds),
        testCase "root ADR 0692 I4: missing and duplicate endpoints" $ do
          codes "\\begin{tikzcd} A \\ar[r, from=NoSuch] & B \\end{tikzcd}" @?= ["G08812"]
          codes "\\begin{tikzcd} A \\ar[from=NoSuch] & B \\end{tikzcd}" @?= ["G08817"]
          codes "\\begin{tikzcd} A \\ar[r, \"\"{name=U}] \\ar[r, \"\"{name=U}] & B \\end{tikzcd}" @?= ["G08822"]
          codes "\\begin{tikzcd} A \\ar[r, \"\"{name=rlud}] & B \\end{tikzcd}" @?= ["G08810"]
      ]
