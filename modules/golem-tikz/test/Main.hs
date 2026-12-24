module Main (main) where

import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (LocatedText (..))
import Golem.Syntax.Span (FileId (..), SrcSpan (..))
import Golem.Tikz
import Golem.Tikz.IR
import Golem.Tikz.Math (cosDeg, expD, lnD, sinDeg, sqrtD)
import System.Directory (listDirectory)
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

-- | The height, the depth and the width of a picture in a line, by its options and its body.
inLine :: Text -> Text -> Either [Text] (Double, Double, Double)
inLine opts body = case compileInlineTikz env (Just (LocatedText (SrcSpan (FileId 0) 0 0) opts)) (loc body) of
  Left ds -> Left (map tdCode ds)
  Right f -> Right (tfHeight f - tfBaseline f, tfBaseline f, tfWidth f)

near :: (HasCallStack) => String -> Either [Text] (Double, Double, Double) -> (Double, Double, Double) -> Assertion
near what got want@(h, d, w) = case got of
  Right (h', d', w') | all ((< 1e-6) . abs) [h - h', d - d', w - w'] -> pure ()
  _ -> assertFailure (what <> ": expected " <> show want <> " but got " <> show got)

codes :: Text -> [Text]
codes = either (map tdCode) (const []) . compile

-- | The bodies of the fences of TikZ of a chapter.
tikzFences :: [Text] -> [Text]
tikzFences ls = case dropWhile (not . T.isPrefixOf "```tikz") ls of
  _ : rest | (body, others) <- break (== "```") rest -> T.intercalate "\n" body : tikzFences others
  [] -> []

-- | Whether the drawings of a figure are those of a picture in a line, moved by its margin.
sameItems :: [TikzItem] -> [TikzItem] -> Bool
sameItems xs ys = length xs == length ys && and (zipWith same xs ys)
  where
    same (PathItem a) (PathItem b) = a {tpShape = [], tpClip = []} == b {tpShape = [], tpClip = []} && segments (tpShape a) (tpShape b) && segments (tpClip a) (tpClip b)
    same (LabelItem a) (LabelItem b) = tlRole a == tlRole b && tlContent a == tlContent b && moved (tlAt a) (tlAt b)
    same _ _ = False
    segments as bs = length as == length bs && and (zipWith segment as bs)
    segment (Move p) (Move q) = moved p q
    segment (Line p) (Line q) = moved p q
    segment (Curve p q r) (Curve s t u) = moved p s && moved q t && moved r u
    segment Close Close = True
    segment _ _ = False
    moved (x, y) (x', y') = abs (x + 0.5 - x') < 1e-6 && abs (y + 0.5 - y') < 1e-6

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
        testCase "root ADR 0786 I1: compile an inline picture as its fence" $ do
          files <- concat <$> traverse (\d -> map ((d <> "/") <>) . filter (".gm" `isSuffixOf`) <$> listDirectory d) ["../../samples/math/stats", "../../samples/math/groups-lattices", "../../samples/law-philosophy/chapters"]
          fences <- concatMap (tikzFences . T.lines . TE.decodeUtf8Lenient) <$> traverse BS.readFile files
          assertBool ("the samples have pictures: " <> show (length fences)) (length fences > 30)
          sequence_
            [ case (compileInlineTikz env Nothing (loc src), compile src) of
                (Right one, Right fence) -> do
                  -- without the margin of 0.5pt on each side
                  assertBool (T.unpack src) (abs (tfWidth one + 1 - tfWidth fence) < 1e-6 && abs (tfHeight one + 1 - tfHeight fence) < 1e-6)
                  assertBool (T.unpack src) (sameItems (tfItems one) (tfItems fence))
                (one, fence) -> either (map tdCode) (const []) one @?= either (map tdCode) (const []) fence
            | src <- fences
            ],
        testCase "root ADR 0786 I5: the options say where the baseline of a picture is" $ do
          let square = "\\fill (0,-10pt) rectangle (20pt,30pt);"
              check o = near (T.unpack o) (inLine o square)
          check "" (40, 0, 20)
          check "baseline=default" (40, 0, 20)
          check "baseline" (30, 10, 20)
          check "baseline=0pt" (30, 10, 20)
          check "baseline=(0,0)" (30, 10, 20)
          check "baseline=5pt" (25, 15, 20)
          check "baseline={5pt}" (25, 15, 20)
          check "baseline=1pt, baseline=5pt" (25, 15, 20)
          check "baseline=-20pt" (50, -10, 20)
          check "baseline=40pt" (-10, 50, 20)
          check "baseline=(3,5pt)" (25, 15, 20)
          near "in cm" (inLine "baseline=(0,1)" square) (30 - 72.27 / 2.54, 10 + 72.27 / 2.54, 20)
          check "baseline=(current bounding box.north)" (0, 40, 20)
          check "baseline=(current bounding box.center)" (20, 20, 20)
          check "baseline=(current bounding box.south east)" (40, 0, 20)
          check "baseline=(current bounding box)" (20, 20, 20)
          -- the transformations are not those of a number
          near "scale" (inLine "scale=2, baseline=1pt" square) (59, 21, 40)
          near "shift" (inLine "yshift=3pt, baseline=(0,1pt)" square) (32, 8, 20)
          near "y" (inLine "y=2cm, baseline=(0,1)" "\\fill (0,0) rectangle (20pt,2);") (4 * 72.27 / 2.54 - 72.27 / 2.54, 72.27 / 2.54, 20)
          -- the width of the line is of the box, with no margin
          near "a circle" (inLine "" "\\draw (0,0) circle (10pt);") (20.4, 0, 20.4)
          near "a circle on its centre" (inLine "baseline=0pt" "\\draw (0,0) circle (10pt);") (10.2, 10.2, 20.4)
          near "useasboundingbox" (inLine "" "\\useasboundingbox (0,0) rectangle (4pt,3pt); \\draw (0,0) circle (10pt);") (3, 0, 4),
        testCase "root ADR 0786 I5: a node of the finished picture is on the baseline" $ do
          let node = "\\node[inner sep=0pt, outer sep=0pt] (X) at (0,20pt) {ab}; \\fill (0,0) rectangle (1pt,10pt);"
          near "base" (inLine "baseline=(X.base)" node) (7, 17.5, 10)
          near "shifted" (inLine "yshift=9pt, baseline=(X.base)" node) (7, 17.5, 10)
          near "the node itself" (inLine "baseline=(X)" node) (4.5, 20, 10)
          near "south" (inLine "baseline=(X.south)" node) (9, 15.5, 10)
          inLine "baseline=(Y.base)" node @?= Left ["G08817"]
          inLine "baseline=(X.nowhere)" node @?= Left ["G08812"]
          inLine "baseline=there" node @?= Left ["G08812"]
          inLine "baseline=(X.base" node @?= Left ["G08812"],
        testCase "root ADR 0786 I5: baseline in another place is not read" $ do
          let base = "\\fill (0,0) rectangle (10pt,10pt);"
          near "in a scope" (inLine "" ("\\begin{scope}[baseline=5pt]" <> base <> "\\end{scope}")) (10, 0, 10)
          near "in a command" (inLine "" "\\fill[baseline=(Y.base)] (0,0) rectangle (10pt,10pt);") (10, 0, 10)
          fmap tfBaseline (compileTikz env (Just (LocatedText (SrcSpan (FileId 0) 0 0) "baseline=(Y.base)")) (loc base)) @?= Right 0,
        testCase "root ADR 0786 I5: tikz-cd stands on its only row, or on 0" $ do
          let cd o body = inLine "" ("\\begin{tikzcd}" <> o <> body <> "\\end{tikzcd}")
              depthOf = fmap (\(_, d, _) -> fromIntegral (round (d * 1e6) :: Integer) / 1e6 :: Double)
          -- the depth of the text and the inner sep below it
          case depthOf (cd "" " A \\arrow[r, \"f\"] & B ") of
            Right d -> assertBool (show d) (abs (d - 2 - 0.85 * 4.3) < 1e-6)
            other -> assertFailure (show other)
          depthOf (cd "[sep=small]" " A & B \\\\ ") @?= depthOf (cd "" " A & B ")
          -- two rows are around 0
          case cd "" " A \\\\ B " of
            Right (h, d, _) -> assertBool (show (h, d)) (abs (h - d) < 1e-6)
            other -> assertFailure (show other)
          depthOf (cd "[baseline=default]" " A & B ") @?= Right 0
          near "the written value in a single row" (cd "[baseline=(current bounding box.north)]" " A & B ") (0, 2 + 7 + 2 * 0.85 * 4.3, 30 + 24 + 4 * 4.3)
          depthOf (cd "[baseline=(tikzcd-2-1.base)]" " A \\\\ B ") @?= depthOf (cd "" " B "),
        testCase "root ADR 0786 I3: an empty picture has no size" $ do
          near "no options" (inLine "" "") (0, 0, 0)
          near "options" (inLine "red" " ") (0, 0, 0),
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
