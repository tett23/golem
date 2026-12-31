module Main (main) where

import Data.Bifunctor (bimap)
import Data.ByteString qualified as BS
import Data.Char (isAsciiUpper)
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Drawing (PrintInks (..), ProcessColor)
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
      teStyleColor = const Nothing,
      teNode = \runs -> NodeBox (sum [5 * lrScale r * widthOf (lrPart r) | r <- runs]) (7 * maximum (map lrScale runs)) (2 * maximum (map lrScale runs)) (8.8 * maximum (map lrScale runs)),
      teLines = fixedLines,
      teFile = FileId 0,
      teFontSize = 10,
      teStyles = Map.empty
    }
  where
    widthOf = \case
      Literal t -> fromIntegral (T.length t)
      Formula t -> fromIntegral (T.length t) + 2
      FormulaPiece _ t -> fromIntegral (T.length t) + 2

-- | A picture for print with swatches of plates (root ADR 0837).
platedCompile :: Text -> Either [TikzDiagnostic] TikzFigure
platedCompile src = compileTikz env {teColor = (`Map.lookup` swatches)} Nothing (loc src)
  where
    swatches =
      Map.fromList
        [ ("gold", on [("gold", foil, 65535)] False False 0),
          ("silver", on [("silver", grey, 20000)] False False 0),
          ("pale", on [("gold", foil, 3)] False False 0),
          ("over", on [("gold", foil, 65535)] True True 1),
          ("knock", on [] True True 1)
        ]
    on plates stroke fill mode = TikzColor (CmykColor 0 3000 8000 0) (Just (PrintInks plates stroke fill mode))

-- | The alternate colours of the plates.
foil, grey :: ProcessColor
foil = (0, 19660, 52428, 0)
grey = (0, 0, 0, 30000)

{- | Lines of characters 5 wide, broken before the character that does not
fit, or before and after a formula; a word in capitals does not break.
-}
fixedLines :: Double -> Text -> [LabelRun] -> [TextLine]
fixedLines width _ = map (lineOf 0) . go 0 [] . concatMap unitsOf
  where
    unitsOf run = case lrPart run of
      Literal t -> [run {lrPart = Literal u} | u <- T.groupBy (\a b -> isAsciiUpper a && isAsciiUpper b) t]
      _ -> [run]
    go _ line [] = [reverse line | not (null line)]
    go x line (u : us)
      | not (null line), x + widthOf u > width = reverse line : go (widthOf u) [u] us
      | otherwise = go (x + widthOf u) (u : line) us
    widthOf run = case lrPart run of
      Literal t -> 5 * lrScale run * fromIntegral (T.length t)
      Formula t -> 5 * lrScale run * (fromIntegral (T.length t) + 2)
      FormulaPiece _ t -> 5 * lrScale run * (fromIntegral (T.length t) + 2)
    lineOf x line =
      let scale = maximum (map lrScale line)
          runs = zipWith (\at run -> run {lrX = Just at}) (scanl (+) x (map widthOf line)) line
       in TextLine (sum (map widthOf line)) (7 * scale) (2 * scale) (8.8 * scale) runs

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
sameItems = sameItemsMoved 0.5

-- | Whether the drawings are the same but for a move to the right and down.
sameItemsMoved :: Double -> [TikzItem] -> [TikzItem] -> Bool
sameItemsMoved by xs ys = length xs == length ys && and (zipWith same xs ys)
  where
    same (PathItem a) (PathItem b) = a {tpShape = [], tpClip = []} == b {tpShape = [], tpClip = []} && segments (tpShape a) (tpShape b) && segments (tpClip a) (tpClip b)
    same (LabelItem a) (LabelItem b) = tlRole a == tlRole b && tlContent a == tlContent b && tlMatrix a == tlMatrix b && tlColor a == tlColor b && moved (tlAt a) (tlAt b) && segments (tlClip a) (tlClip b)
    same _ _ = False
    segments as bs = length as == length bs && and (zipWith segment as bs)
    segment (Move p) (Move q) = moved p q
    segment (Line p) (Line q) = moved p q
    segment (Curve p q r) (Curve s t u) = moved p s && moved q t && moved r u
    segment Close Close = True
    segment _ _ = False
    moved (x, y) (x', y') = abs (x + by - x') < 1e-6 && abs (y + by - y') < 1e-6

main :: IO ()
main =
  defaultMain $
    testGroup
      "root ADR 0642 golem-tikz"
      [ logarithmicAxes,
        scopedDefinitions,
        testCase "root ADR 0642 I1: empty tikz fence gives zero-sized figure with no errors" $ do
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
              [map lrPart (tlContent l) | LabelItem l <- tfItems fig] @?= [[Formula "x", Literal " and A"]]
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
              [tpStroke p | PathItem p <- tfItems fig] @?= [Just (processColor (CmykColor 0 5000 5000 0))]
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds)
          case compile "\\draw[color={cmyk:cyan,1;magenta,0;yellow,0;black,0.25}] (0,0) -- (1,0);" of
            Right fig ->
              [tpStroke p | PathItem p <- tfItems fig] @?= [Just (processColor (CmykColor 10000 0 0 2500))]
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds),
        testCase "root ADR 0837 I1, I2: a mix is on the plates of its colours, each tint rounded once, in fills, lines and type" $ do
          let inks c = (\i -> (piPlates i, (piOverprintStroke i, piOverprintFill i, piOverprintMode i))) <$> tcPrint c
              drawn expr =
                either
                  (map (Left . tdCode))
                  (\fig -> [Right (inks c) | PathItem p <- tfItems fig, c <- concatMap (foldMap pure) [tpFill p, tpStroke p]] <> [Right (inks (tlColor l)) | LabelItem l <- tfItems fig])
                  (platedCompile ("\\filldraw[" <> expr <> "] (0,0) rectangle (1,1); \\node[" <> expr <> "] at (3,3) {A};"))
              on expr want = (expr, drawn expr) @?= (expr, replicate 3 (Right want))
              no = (False, False, 0)
              gold tint = ("gold", foil, tint)
              silver tint = ("silver", grey, tint)
          on "gold" (Just ([gold 65535], no))
          on "gold!50" (Just ([gold 32768], no))
          on "gold!0" (Just ([gold 0], no))
          on "gold!50!white" (Just ([gold 32768], no))
          on "white!50!gold" (Just ([gold 32768], no))
          on "pale!50" (Just ([gold 2], no))
          on "pale!50!pale" (Just ([gold 3], no))
          on "gold!50!silver" (Just ([gold 32768, silver 10000], no))
          on "silver!25!gold" (Just ([gold 49151, silver 5000], no))
          on "gold!100!silver" (Just ([gold 65535, silver 0], no))
          on "gold!50!pale" (Just ([gold 32769], no))
          on "over!50" (Just ([gold 32768], (True, True, 1)))
          on "knock" (Just ([], (True, True, 1)))
          on "knock!50" Nothing
          on "black" Nothing
          mapM_ (\expr -> (expr, drawn expr) @?= (expr, [Left "G08160", Left "G08160"])) ["gold!50!black", "gold!0!black", "gold!100!black", "black!50!gold", "gold!50!over", "gold!50!knock"]
          case platedCompile "\\draw (0,0) -- (1,0);\n\\fill[gold!50!black] (0,0) circle (1);" of
            Left [d] -> do
              tdSpan d @?= SrcSpan (FileId 0) 22 60
              tdMessage d @?= "版で表せない塗りです: gold!50!black（版 gold、版の色とプロセスカラーは混ぜられません）。gold!50 のように、スウォッチの濃度で書きます"
            other -> assertFailure (show other),
        testCase "root ADR 0837 I1: a colour of plates with an opacity under 1 is an error, and one of 1 is not" $ do
          let found src = either (map tdCode) (const []) (platedCompile src)
          mapM_ (\src -> (src, found src) @?= (src, [])) ["\\fill[gold,opacity=1] (0,0) circle (1);", "\\fill[black,opacity=0.5] (0,0) circle (1);", "\\node[opacity=1,gold] {A};"]
          mapM_
            (\src -> (src, found src) @?= (src, ["G08160"]))
            [ "\\fill[gold,opacity=0.99] (0,0) circle (1);",
              "\\draw[gold,draw opacity=0.5] (0,0) -- (1,0);",
              "\\node[gold,opacity=0.5] {A};",
              "\\node[text=gold,text opacity=0.5] {A};",
              "\\node[draw=gold,opacity=0.5] {};",
              "\\begin{scope}[opacity=0.5] \\fill[gold] (0,0) circle (1); \\end{scope}",
              "\\begin{scope} \\clip (0,0) circle (1); \\fill[gold,opacity=0.5] (0,0) circle (1); \\end{scope}",
              "\\foreach \\x in {1} \\fill[gold,opacity=0.5] (\\x,0) circle (1);"
            ],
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
          codes "\\begin{tikzcd} A \\ar[r, \"\"{name=rlud}] & B \\end{tikzcd}" @?= ["G08810"],
        testCase "root ADR 0642: a tick says its own number" $ do
          ticks "xmin=0, xmax=0.01, ymin=0, ymax=1" @?= ["0", "0.002", "0.004", "0.006", "0.008", "0.01", "0", "0.2", "0.4", "0.6", "0.8", "1"]
          ticks "xmin=-0.0005, xmax=0.0005, ymin=0, ymax=40" @?= ["-0.0004", "-0.0002", "0", "0.0002", "0.0004", "0", "10", "20", "30", "40"]
          ticks "xmin=0, xmax=1000, ymin=0, ymax=1, xtick={0,500,1000}, ytick={0,0.25,1}" @?= ["0", "500", "1000", "0", "0.25", "1"],
        testCase "root ADR 0642 I2: a key that is not drawn is an error" $ do
          let one src = (src, codes src) @?= (src, ["G08812"])
          mapM_
            one
            [ "\\draw[" <> k <> "] (0,0) -- (1,0);"
            | k <- ["top color=red", "ball color=red", "shade", "shading=axis", "tension=1", "relative", "aspect=2", "allow upside down", "decorate", "decorate, decoration=coil", "decorate, decoration={brace, foo=1}", "preaction={fill=red}"]
            ]
          mapM_
            one
            [ "\\begin{axis}[" <> k <> "]\\addplot {x};\\end{axis}"
            | k <- ["legend style={draw=none}", "tick align=outside", "minor tick num=1", "nosuchkey", "grid=minor", "legend pos=south", "axis lines=right", "enlargelimits=0.2", "clip=maybe"]
            ]
          mapM_ one ["\\begin{axis}\\addplot[" <> k <> "] {x};\\end{axis}" | k <- ["mark=triangle*", "mark options={red}", "restrict x to domain=0:1"]]
          codes "\\begin{axis}[samples=1]\\addplot {x};\\end{axis}" @?= ["G08821"]
          codes "\\begin{axis}[width=1/0]\\addplot {x};\\end{axis}" @?= ["G08816"]
          codes "\\pgfplotsset{compat=1.18}\n\\usepgfplotslibrary{polar}\n\\draw (0,0) -- (1,0);" @?= ["G08811", "G08811"],
        testCase "root ADR 0642: decorations that are drawn, and a grid of one direction" $ do
          codes "\\draw[decorate, decoration={brace, mirror, amplitude=4pt, raise=2pt}] (0,0) -- (3,0);" @?= []
          codes "\\draw[decorate, decoration={snake, segment length=3mm}] (0,0) -- (3,0);" @?= []
          let lines' o = either (const 0) (\f -> length [() | PathItem _ <- tfItems f]) (compile ("\\begin{axis}[xmin=0, xmax=1, ymin=0, ymax=1, xtick={0,1}, ytick={0,0.5,1}" <> o <> "]\\end{axis}"))
          lines' ", xmajorgrids" - lines' "" @?= 2
          lines' ", ymajorgrids" - lines' "" @?= 3
          lines' ", grid=major" - lines' "" @?= 5
          lines' ", grid=none" - lines' "" @?= 0,
        testCase "root ADR 0642: a line break before a closing brace ends no node" $ do
          labels "\\node {a\\\\}; \\node at (2,0) {b};" @?= [[Literal "a"], [Literal "b"]],
        testCase "root ADR 0804 I1: a key that is not drawn is an error" $ do
          let one src = (src, codes src) @?= (src, ["G08812"])
          mapM_ one ["\\node[" <> k <> "] {A};" | k <- ["transform shape", "align=none", "font=\\sffamily", "font=Large", "font=\\small\\ttfamily", "xscale=2", "yscale=2", "xslant=1", "yslant=1", "rotate around={30:(0,0)}", "x=2cm"]]
          mapM_ one ["\\begin{tikzcd}[" <> k <> "] A \\ar[r] & B \\end{tikzcd}" | k <- ["cramped", "math mode=false", "background color=red", "nosuchkey"]]
          mapM_
            one
            [ "\\draw (0,0) [red] -- (1,0);",
              "\\draw[thick] [red] (0,0) -- (1,0);",
              "\\matrix[matrix of nodes, rotate=90] {A & B \\\\};",
              "\\begin{axis}\\addplot[only marks, badkey] {x};\\end{axis}",
              "\\begin{axis}\\addplot {x};\\addlegendentry[red]{A}\\end{axis}"
            ]
          codes "\\node[xscale=2, draw] {}; \\draw ([yshift=1mm]0,0) -- (1,0);" @?= [],
        testCase "root ADR 0804 I1: name= names a node as the parentheses do" $ do
          codes "\\node[name=a] {A}; \\draw (a) -- (2,0);" @?= []
          compile "\\node[draw, name=a] {A}; \\draw (a.east) -- (2,0);" @?= compile "\\node[draw] (a) {A}; \\draw (a.east) -- (2,0);"
          compile "\\matrix[matrix of nodes, name=m] {A \\\\}; \\draw (m-1-1) -- (2,0);" @?= compile "\\matrix[matrix of nodes] (m) {A \\\\}; \\draw (m-1-1) -- (2,0);",
        testCase "root ADR 0804 I2: one G08811 for each place of a command that is not read" $ do
          let n count' src = (src, codes src) @?= (src, replicate count' "G08811")
          n 1 "\\node {\\textsf{A}};"
          n 2 "\\node {\\textsf{A}\\textsf{B}};"
          n 0 "\\node {$\\mathbf{A}$};"
          n 1 "\\node {$\\mathbf{A}$ \\sffamily A};"
          n 2 "\\draw (0,0) -- node {\\textsf{A}} (1,0) node {\\texttt{B}};"
          n 1 "\\node[label=above:{\\textsf{x}}] {A};"
          n 1 "\\matrix[matrix of nodes] {\\textsf{A} & B \\\\};"
          n 1 "\\begin{axis}[xlabel=\\textsf{x}, xticklabels={a,b}, xtick={0,1}]\\addplot {x};\\end{axis}"
          -- a style is one place, however many nodes have it
          n 1 "\\tikzset{s/.style={label=above:{\\textsf{x}}}} \\node[s] {A}; \\node[s] {B};"
          -- so is what a loop writes, and each of its values
          n 1 "\\foreach \\x in {1,2,3} { \\node at (\\x,0) {\\textsf{A}}; }"
          n 2 "\\foreach \\l in {\\textsf{A},\\textsf{B}} { \\node {\\l}; }"
          n 2 "\\foreach \\l in {a,\\textsf{B}} { \\node {\\l\\foo{}}; }"
          n 1 "\\foreach \\l in {\\textsf{B},a} { \\node {\\l}; \\node {\\l}; }"
          n 0 "\\foreach \\l in {\\alpha,\\beta} { \\node {$\\l$}; }"
          -- another error of the statement hides none
          codes "\\node[bad] {\\textsf{A}\\textsf{B}};" @?= ["G08812", "G08811", "G08811"]
          messages "\\node {\\textcolor{red}{A}};" @?= ["TikZ のノードの字で使えない命令です: \\textcolor。ノードを分けて色を付ける"],
        testCase "root ADR 0805 I1: a node of text width is as wide as it, whatever its lines are" $ do
          let boxed o t = compile ("\\node[draw, inner sep=0pt, outer sep=0pt, line width=0pt, " <> o <> "] {" <> t <> "};")
              widthOf fig = [maximum xs - minimum xs | PathItem frame <- tfItems fig, let xs = [x | seg <- tpShape frame, Just (x, _) <- [pointOf seg]]]
              pointOf = \case Move p -> Just p; Line p -> Just p; _ -> Nothing
              wide o t = case boxed o t of
                Right fig -> case widthOf fig of
                  [w] -> assertBool (show (o, t, w)) (abs (w - 40) < 1e-6)
                  other -> assertFailure (show other)
                Left ds -> assertFailure (show ds)
          mapM_ (uncurry wide) [("text width=40pt" <> a, t) | a <- ["", ", align=right", ", align=center", ", align=justify", ", font=\\Huge"], t <- ["", "a", "abcdefgh", "abcdefghi", "a\\\\b", "ABCDEFGHIJKL", "$x$"]]
          map (length . tlContent) (labelsOf "\\node[text width=40pt] {};") @?= []
          map (T.length . lineText) (labelsOf "\\node[text width=40pt] {abcdefgh};") @?= [8]
          map (T.length . lineText) (labelsOf "\\node[text width=40pt] {abcdefghi};") @?= [8, 1]
          -- an empty value is no width
          compile "\\node[text width=40pt, text width={}] {abcdefghi};" @?= compile "\\node {abcdefghi};"
          compile "\\begin{scope}[text width=40pt]\\node {abcdefghi};\\end{scope}" @?= compile "\\node[text width=40pt] {abcdefghi};"
          compile "\\matrix[matrix of nodes, text width=40pt] {abcdefghi & b \\\\};" @?= compile "\\matrix[matrix of nodes, nodes={text width=40pt}] {abcdefghi & b \\\\};"
          mapM_ (\w -> (w, codes ("\\node[text width=" <> w <> "] {A};")) @?= (w, ["G08816"])) ["0pt", "-1cm"],
        testCase "root ADR 0805 I1: the lines of a node of text width are where align puts them" $ do
          let placed o = [fst (tlAt l) | l <- labelsOf ("\\useasboundingbox (0,0) rectangle (1,1); \\node[anchor=west, inner sep=0pt, outer sep=0pt, text width=40pt" <> o <> "] {abcdefghij};")]
              starts o = [x - minimum (placed "") | x <- placed o]
              nearly a b = assertBool (show (a, b)) (length a == length b && and (zipWith (\x y -> abs (x - y) < 1e-6) a b))
          starts "" `nearly` [0, 0]
          starts ", align=left" `nearly` [0, 0]
          starts ", align=justify" `nearly` [0, 0]
          starts ", align=right" `nearly` [0, 30]
          starts ", align=center" `nearly` [0, 15]
          let downs = map (snd . tlAt) (labelsOf "\\node[text width=40pt, font=\\small] {abcdefghijklmnopqrst};")
          zipWith (-) (drop 1 downs) downs `nearly` [10.8, 10.8],
        testCase "root ADR 0805 I2: a line longer than text width is told with the place of its statement" $ do
          let over src = either (const []) (map (\(SrcSpan _ from _, by) -> (from, round (by * 1000) :: Int)) . tfOverfull) (compile src)
          over "\\node[text width=40pt] {abcdefghij};" @?= []
          over "\\node {a};\n\\node[text width=40pt] {ab ABCDEFGHIJ c};" @?= [(11, 10000)]
          over "\\node[text width=40pt, align=right] {ABCDEFGHIJ\\\\ABCDEFGHI};" @?= [(0, 10000), (0, 5000)]
          over "\\matrix[matrix of nodes, nodes={text width=40pt}] {ABCDEFGHIJ & b \\\\};" @?= [(0, 10000)]
          let startOf o = map (fst . tlAt) (labelsOf ("\\useasboundingbox (0,0) rectangle (1,1); \\node[text width=40pt, align=" <> o <> "] {ABCDEFGHIJ};"))
          startOf "center" @?= startOf "left"
          startOf "right" @?= startOf "left",
        testCase "root ADR 0805 I4: the lines of a node in order are its type" $ do
          let source = "abcdefghi\\textbf{jkl}m\\\\nop"
          T.concat (map lineText (labelsOf ("\\node[text width=20pt] {" <> source <> "};"))) @?= "abcdefghijklmnop"
          [T.concat (concat [[t | Literal t <- [lrPart r]] | r <- tlContent l, lrStyle r == ["bold"]]) | l <- labelsOf ("\\node[text width=20pt] {" <> source <> "};")] @?= ["", "", "jkl", "", ""],
        testCase "root ADR 0805: a command of bold and italic is a character style of the body" $ do
          let styles src = [[(lrStyle r, lrPart r) | r <- tlContent l] | l <- labelsOf src]
              (b, i) = (["bold"], ["italic"])
          styles "\\node {a\\textbf{b}c};" @?= [[([], Literal "a"), (b, Literal "b"), ([], Literal "c")]]
          styles "\\node {{\\bfseries a}b\\itshape c};" @?= [[(b, Literal "a"), ([], Literal "b"), (i, Literal "c")]]
          styles "\\node {\\textbf{a\\textit{b}}};" @?= [[(b, Literal "a"), (["bold", "italic"], Literal "b")]]
          -- a style inside itself is one, and an argument can be one character
          styles "\\node {\\textbf{\\textbf a}};" @?= [[(b, Literal "a")]]
          styles "\\node {\\textbf ab};" @?= [[(b, Literal "a"), ([], Literal "b")]]
          -- a formula has no style of the body
          styles "\\node {\\textbf{a$x$}};" @?= [[(b, Literal "a"), ([], Formula "x")]]
          styles "\\node[font=\\bfseries\\small] {a$x$};" @?= [[(b, Literal "a"), ([], Formula "x")]]
          map (map lrScale . tlContent) (labelsOf "\\node[font=\\bfseries\\small] {a$x$};") @?= [[0.9, 0.9]]
          styles "\\node[font=\\bfseries, font=\\small] {a};" @?= [[([], Literal "a")]]
          styles "\\node[font=\\itshape, label=above:{\\textbf{x}}] {a};" `has` [(b, Literal "x")]
          styles "\\matrix[matrix of nodes, font=\\bfseries] {a \\\\};" @?= [[(b, Literal "a")]]
          styles "\\node {\\textbf{a}\\\\\\textbf{b}};" @?= [[(b, Literal "a")], [(b, Literal "b")]]
          -- a line break of the source beside a Japanese character, over the edge of a style
          styles "\\node {\\textbf{\28201}\n\24230};" @?= [[(b, Literal "\28201"), ([], Literal "\24230")]]
          styles "\\node {a\n\\textbf{\24230}};" @?= [[([], Literal "a"), (b, Literal "\24230")]]
          styles "\\node {a\n\\textbf{b}};" @?= [[([], Literal "a "), (b, Literal "b")]]
          mapM_ (\c -> (c, codes ("\\node {" <> c <> "{a}};")) @?= (c, ["G08811"])) ["\\textsf", "\\sffamily", "\\textcolor"]
          codes "\\node {\\textbf$x$};" @?= ["G08811"]
          codes "\\foreach \\l in {a,\\textbf{b}} { \\node {\\l}; }" @?= [],
        testCase "root ADR 0804 I3: braces group and an escape is its character" $ do
          labels "\\node {50\\%}; \\node {\\{x\\}}; \\node {{a}{b}}; \\node {\\&\\#\\_\\$};" @?= [[Literal "50%"], [Literal "{x}"], [Literal "ab"], [Literal "&#_$"]]
          labels "\\node {a $x_{1}$ {b $y$}};" @?= [[Literal "a ", Formula "x_{1}", Literal " b ", Formula "y"]]
          labels "\\node {}; \\node {{}}; \\node { };" @?= []
          labels "\\node {~ -- };" @?= [[Literal "~ -- "]]
          labels "\\begin{axis}[legend entries={R\\&D}]\\addplot {x};\\end{axis}" `has` [Literal "R&D"],
        testCase "root ADR 0804 I3: a value of a loop loses one pair of braces" $ do
          labels "\\foreach \\l in {{34},b} { \\node {\\l}; }" @?= [[Literal "34"], [Literal "b"]]
          labels "\\foreach \\x/\\l in {1/{34},2/{a/b},3/{{c}}} { \\node at (\\x,0) {\\l}; }" @?= [[Literal "34"], [Literal "a/b"], [Literal "c"]]
          labels "\\foreach \\l in {a/b} { \\node {\\l}; }" @?= [[Literal "a/b"]]
          labels "\\foreach \\l in {1} { \\node {\\l回}; }" @?= [[Literal "1回"]]
          compile "\\foreach \\p in {{(0,0)},{(1,1)}} { \\fill \\p circle (1pt); }" @?= compile "\\fill (0,0) circle (1pt); \\fill (1,1) circle (1pt);",
        testCase "root ADR 0804 I1: every key of a node with type changes its picture" $ do
          let differs with without = assertBool (T.unpack with) (either (const False) (const True) (compile with) && compile with /= compile without)
          mapM_
            (\k -> differs ("\\node[" <> k <> "] {A};") "\\node {A};")
            ["red", "color=red", "text=red", "opacity=0.5", "fill opacity=0.5", "text opacity=0.5", "transparent", "rotate=30", "scale=2", "font=\\Large"]
          mapM_
            (\k -> differs ("\\draw (0,0) -- (1,1); \\node[" <> k <> "] {A};") "\\draw (0,0) -- (1,1); \\node {A};")
            ["shift={(3,1)}", "xshift=1cm", "yshift=1cm"]
          mapM_ (\k -> differs ("\\node[" <> k <> "] {A\\\\Bbbb};") "\\node {A\\\\Bbbb};") ["align=left", "align=right", "align=flush left", "align=flush right"]
          differs "\\draw (0,0) -- node[sloped, above] {A} (1,1);" "\\draw (0,0) -- node[above] {A} (1,1);"
          compile "\\node[align=left] {A\\\\Bbbb};" @?= compile "\\node[align=flush left] {A\\\\Bbbb};",
        testCase "root ADR 0804 I1: no key of a plot, a node, a cell or a matrix is read and dropped" $ do
          let one src = (src, codes src) @?= (src, ["G08812"])
              differs with without = assertBool (T.unpack with) (either (const False) (const True) (compile with) && compile with /= compile without)
          one "\\begin{axis}\\addplot[only marks, mark size=1pt] {x};\\end{axis}"
          mapM_ (\k -> one ("\\begin{axis}\\addplot[" <> k <> "] {x};\\end{axis}")) ["shift={(1,1)}", "xshift=1cm", "scale=2", "rotate=30"]
          mapM_
            (\k -> one ("\\matrix[matrix of nodes] {|[" <> k <> "]| A & B \\\\};"))
            ["label=above:L", "pin=above:P", "initial", "above=1cm", "left", "preaction={draw}", "clip", "decorate"]
          one "\\matrix[matrix of nodes, nodes={label=above:L}] {A & A \\\\};"
          mapM_
            (\k -> one ("\\node (a) {}; \\matrix[matrix of nodes, " <> k <> "] {A & B \\\\};"))
            ["label=above:L", "pin=above:P", "initial", "right=of a", "circle", "minimum size=2cm", "outer sep=3pt"]
          mapM_ (\k -> one ("\\node[draw, " <> k <> "] {A};")) ["preaction={draw=red}", "clip", "decorate, decoration=zigzag", "use as bounding box"]
          one "\\node[pin=above:P, pin edge={bend left}] {A};"
          mapM_ (\k -> differs ("\\node[draw, " <> k <> "] {A};") "\\node[draw] {A};") ["rounded corners", "line join=round", "line cap=round"]
          mapM_
            (\k -> differs ("\\matrix[matrix of nodes] {|[draw, " <> k <> "]| A & B \\\\};") "\\matrix[matrix of nodes] {|[draw]| A & B \\\\};")
            ["dashed", "double", "rounded corners", "circle"]
          mapM_
            (\k -> differs ("\\matrix[matrix of nodes, draw, " <> k <> "] {A & B \\\\};") "\\matrix[matrix of nodes, draw] {A & B \\\\};")
            ["dashed", "double", "rounded corners", "inner ysep=9pt"]
          let joined src = compile ("\\matrix[matrix of nodes] (m) " <> src)
          joined "{|[name=a]| A & B \\\\}; \\draw (a) -- (3,0);" @?= joined "{A & B \\\\}; \\draw (m-1-1) -- (3,0);"
          joined "{|(a) [red]| A & B \\\\}; \\draw (a) -- (3,0);" @?= joined "{|[red]| A & B \\\\}; \\draw (m-1-1) -- (3,0);",
        testCase "root ADR 0804 I1: the shape, the room and the lines of a node come from the scope around it" $
          mapM_
            (\k -> compile ("\\begin{scope}[" <> k <> "]\\node[draw] {A\\\\Bbb};\\end{scope}") @?= compile ("\\node[draw, " <> k <> "] {A\\\\Bbb};"))
            ["align=left", "circle", "inner sep=9pt", "outer sep=9pt", "minimum size=3cm", "anchor=west"],
        testCase "root ADR 0804 I1: a place on a scope or a path, a transformation of a part of a path and a cell off its baseline are errors" $ do
          let one src = (src, codes src) @?= (src, ["G08812"])
              places = ["above", "below=1cm", "left", "right=of a", "above left", "label=above:L", "pin=above:P", "initial", "initial text=go"]
              moves = ["shift={(1,1)}", "xshift=1cm", "yshift=1cm", "scale=2", "rotate=30", "xslant=1", "x=2cm"]
          mapM_ (\k -> one ("\\node (a) {}; \\begin{scope}[" <> k <> "]\\node {A};\\end{scope}")) places
          mapM_ (\k -> one ("\\node (a) {}; \\draw[" <> k <> "] (0,0) -- node {A} (1,0);")) places
          one "\\tikzset{every path/.style={above}} \\draw (0,0) -- node {A} (1,0);"
          mapM_ (\k -> one ("\\path (0,0) edge[" <> k <> "] (1,0);")) moves
          one "\\tikzset{every edge/.style={draw, xshift=1cm}} \\path (0,0) edge (1,0);"
          mapM_ (\k -> one ("\\draw (0,0) to[" <> k <> "] (1,0);")) moves
          mapM_ (\k -> one ("\\draw (0,0) circle[radius=1, " <> k <> "];")) moves
          mapM_ (\k -> one ("\\draw (0,0) grid[step=1, " <> k <> "] (2,2);")) moves
          mapM_ (\k -> one ("\\draw plot[domain=0:1, " <> k <> "] (\\x,\\x);")) moves
          mapM_ (\k -> one ("\\matrix[matrix of nodes] {|[anchor=" <> k <> "]| A & B \\\\};")) ["north", "south", "center", "west", "mid", "north east", "30"]
          one "\\matrix[matrix of nodes, nodes={anchor=center}] {A & A \\\\};"
          mapM_ (\k -> codes ("\\matrix[matrix of nodes] {|[anchor=" <> k <> "]| A & B \\\\};") @?= []) ["base", "base west", "base east"],
        testCase "root ADR 0804: a transformation of the line of a pin or of an arc changes nothing, as in TikZ" $
          mapM_
            ( \k -> do
                compile ("\\node[pin=above:P, pin edge={red, " <> k <> "}] {A};") @?= compile "\\node[pin=above:P, pin edge={red}] {A};"
                compile ("\\draw (0,0) arc[start angle=0, end angle=60, radius=1, " <> k <> "];") @?= compile "\\draw (0,0) arc[start angle=0, end angle=60, radius=1];"
            )
            ["shift={(1,1)}", "xshift=1cm", "scale=2", "rotate=30"],
        testCase "root ADR 0804 I1: the distances and the line of a pin come from the scope around the node" $
          mapM_
            (\k -> compile ("\\begin{scope}[" <> k <> "]\\node[label=above:L, pin=below:P] {A};\\end{scope}") @?= compile ("\\node[" <> k <> ", label=above:L, pin=below:P] {A};"))
            ["label distance=5mm", "pin distance=2cm", "pin edge={red}"],
        testCase "root ADR 0804: a line break of the source in the type of a node is a space, and nothing beside a Japanese character" $ do
          labels "\\node {\28201\n\24230};" @?= [[Literal "\28201\24230"]]
          labels "\\node {\28201A\n\24230};" @?= [[Literal "\28201A\24230"]]
          labels "\\node {$x$\nB};" @?= [[Formula "x", Literal " B"]]
          labels "\\node {A\nB};" @?= [[Literal "A B"]]
          labels "\\node {A  \n   B};" @?= [[Literal "A B"]]
          labels "\\node {A % note\n   B};" @?= [[Literal "A B"]]
          labels "\\node {A\\\\\n  B};" @?= [[Literal "A"], [Literal "B"]]
          labels "\\matrix[matrix of nodes] {A\nB & C \\\\};" @?= [[Literal "A B"], [Literal "C"]]
          labels "\\node[label={above:L\nM}] {A};" @?= [[Literal "A"], [Literal "L M"]],
        testCase "root ADR 0804 I4: the colour and the opacity that reach a node are those of its type" $ do
          let inks src = either (map (\d -> (tdCode d, 0))) (\fig -> [(name (tcProcess (tlColor l)), tlOpacity l) | LabelItem l <- tfItems fig]) (compile src)
              name c = Map.findWithDefault "?" (ccMagenta c, ccCyan c, ccBlack c) (Map.fromList [((10000, 0, 0), "red"), ((10000, 10000, 0), "blue"), ((0, 0, 10000), "black")])
              one src want = (src, inks src) @?= (src, [want])
          one "\\node {A};" ("black", 1)
          one "\\node[red] {A $x$};" ("red", 1)
          one "\\node[text=red,color=blue] {A};" ("blue", 1)
          one "\\node[color=blue,text=red] {A};" ("red", 1)
          one "\\node[text=red,blue] {A};" ("blue", 1)
          one "\\draw[red] (0,0) -- node {A} (1,0);" ("red", 1)
          one "\\draw[draw=red] (0,0) -- node {A} (1,0);" ("black", 1)
          one "\\begin{scope}[text=red] \\node {A}; \\end{scope}" ("red", 1)
          one "\\begin{scope}[every node/.style={draw,red}] \\node {A}; \\end{scope}" ("red", 1)
          one "\\node[opacity=0.3] {A};" ("black", 0.3)
          one "\\node[fill=red, fill opacity=0.3] {A};" ("black", 0.3)
          one "\\node[fill opacity=0.3, text opacity=1] {A};" ("black", 1)
          one "\\node[text opacity=0.5, opacity=0.3] {A};" ("black", 0.5)
          one "\\begin{scope}[opacity=0.3] \\node {A}; \\end{scope}" ("black", 0.3)
          one "\\matrix[matrix of nodes] {|[red]| A \\\\};" ("red", 1)
          one "\\matrix[matrix of nodes, red] {A \\\\};" ("red", 1)
          one "\\node[label={[red]above:B}] {};" ("red", 1)
          -- a label has the options of the path, not those of its node
          inks "\\node[fill, text=red, label=above:B] {A};" @?= [("red", 1), ("black", 1)]
          drop 2 (inks "\\begin{tikzcd} A \\ar[r, red, \"f\"] & B \\end{tikzcd}") @?= [("red", 1)],
        testCase "root ADR 0804 I5: the box of the type is in the frame, turned and scaled with it" $
          sequence_
            [ case compile ("\\node[draw, inner sep=" <> sep <> ", rotate=" <> angle <> ", scale=" <> size <> ", anchor=" <> anchor <> place <> "] {" <> text <> "};") of
                Right fig -> case tfItems fig of
                  PathItem frame : lines' -> do
                    let corners = [p | s <- tpShape frame, Just p <- [case s of Move p -> Just p; Line p -> Just p; _ -> Nothing]]
                    length corners @?= 4
                    assertBool "it has lines" (not (null lines'))
                    sequence_ [assertBool (show (sep, angle, size, anchor, text, c, corners)) (inside corners c) | LabelItem l <- lines', c <- labelBox l]
                  other -> assertFailure (show other)
                Left ds -> assertFailure (show ds)
            | sep <- ["0pt", "3pt"],
              angle <- ["0", "30", "90", "-135"],
              size <- ["0.5", "1", "2"],
              anchor <- ["center", "south west", "east", "base"],
              place <- ["", ", shift={(1,2)}"],
              text <- ["A", "Abc $x$", "A\\\\Bbbb\\\\C", "{\\tiny a}\\\\\\Huge B\\\\"]
            ],
        testCase "root ADR 0804 I5: a node turns about its anchor" $ do
          -- the anchor is at the point, whatever the turn
          let boxOf o = case compile ("\\useasboundingbox (0,0) rectangle (1,1); \\node[" <> o <> "] {Ab};") of
                Right fig -> [labelBox l | LabelItem l <- tfItems fig]
                Left ds -> error (show ds)
              south o = case boxOf o of
                [[a, b, _, _]] -> ((fst a + fst b) / 2, (snd a + snd b) / 2)
                other -> error (show other)
              close (a, b) (c, d) = assertBool (show ((a, b), (c, d))) (abs (a - c) < 1e-6 && abs (b - d) < 1e-6)
          close (south "inner sep=0pt, outer sep=0pt, anchor=south, rotate=90") (south "inner sep=0pt, outer sep=0pt, anchor=south")
          close (south "inner sep=0pt, outer sep=0pt, anchor=south, scale=3") (south "inner sep=0pt, outer sep=0pt, anchor=south"),
        testCase "root ADR 0820 I1 I2: ordinary line breaks keep the default pitch" $ do
          let starts src = either (error . show) (\fig -> [snd (tlAt l) | LabelItem l <- tfItems fig]) (compile src)
              gaps src = let ys = starts src in zipWith (-) (drop 1 ys) ys
              near' src want = assertBool (T.unpack src <> show (gaps src)) (length (gaps src) == length want && and (zipWith (\a b -> abs (a - b) < 1e-6) (gaps src) want))
          near' "\\node {A\\\\B};" [12]
          near' "\\node {A\\\\B\\\\C};" [12, 12]
          near' "\\node {A\\\\[2pt]B};" [14]
          near' "\\node {A\\\\ [-2pt] B};" [10]
          near' "\\node[font=\\small] {A\\\\B};" [10.8]
          near' "\\node {\\Large A\\\\B};" [16.252]
          near' "\\node {A\\\\\\\\B};" [24]
          near' "\\node {A\\\\{\\Large B}\\\\C\\\\D};" [15.372, 12.38, 12]
          near' "\\node {A\\\\[4pt]{\\Large B}};" [19.372]
          near' "\\node {A\\\\[-20pt]{\\Large B}};" [-4.628]
          -- an empty last line has its room and no label
          let height src = either (error . show) tfHeight (compile src)
          assertBool "the room" (abs (height "\\node {A\\\\};" - height "\\node {A};" - 10) < 1e-6)
          -- the lines are centred without align
          let lefts src = either (error . show) (\fig -> [round (fst (tlAt l)) | LabelItem l <- tfItems fig]) (compile src) :: [Int]
              from src = let xs = lefts src in map (subtract (minimum xs)) xs
          from "\\node {A\\\\Bcdef};" @?= [10, 0]
          from "\\node[align=left] {A\\\\Bcdef};" @?= [0, 0]
          from "\\node[align=right] {A\\\\Bcdef};" @?= [20, 0]
          codes "\\node {{A\\\\B}};" @?= ["G08811"]
          codes "\\node {A\\\\[2]B};" @?= ["G08811"],
        testCase "root ADR 0820 I1 I3 I5: wrapped rows use their own spacing tops" $ do
          let node = "\\node[text width=40pt] {a};"
              rows upperDepth lowerTop _ _ _ =
                [TextLine 5 7 upperDepth 8.8 [run], TextLine 5 7 2.5 lowerTop [run], TextLine 5 7 2.5 8.8 [run]]
              run = LabelRun {lrX = Nothing, lrScale = 1, lrStyle = [], lrPart = Literal "a"}
              gaps upperDepth lowerTop =
                case compileTikz (env {teLines = rows upperDepth lowerTop}) Nothing (loc node) of
                  Right fig ->
                    let ys = [snd (tlAt label) | LabelItem label <- tfItems fig]
                     in zipWith (-) (drop 1 ys) ys
                  Left ds -> error (show ds)
              near' top expected = case gaps 2.5 top of
                [firstGap, secondGap] ->
                  assertBool (show (firstGap, secondGap)) (abs (firstGap - expected) < 1e-6 && abs (secondGap - 12) < 1e-6)
                other -> assertFailure (show other)
          near' 8.8 12
          near' 8.800005 12
          near' 8.9 12.1,
        testCase "root ADR 0804 I3: a command of the size holds to the end of its group" $ do
          let sizes src = either (error . show) (\fig -> [[(lrScale r, lrPart r) | r <- tlContent l] | LabelItem l <- tfItems fig]) (compile src)
          sizes "\\node {{\\Large A}B};" @?= [[(1.44, Literal "A"), (1, Literal "B")]]
          sizes "\\node {a \\small b $x$};" @?= [[(1, Literal "a "), (0.9, Literal "b "), (0.9, Formula "x")]]
          -- of the size of the figure, not of font=
          sizes "\\node[font=\\small] {a{\\Large b}};" @?= [[(0.9, Literal "a"), (1.44, Literal "b")]]
          sizes "\\node {\\Large A\\\\B};" @?= [[(1.44, Literal "A")], [(1.44, Literal "B")]]
          [concatMap (map fst) (sizes ("\\node {\\" <> n <> " A};")) | n <- ["tiny", "scriptsize", "footnotesize", "small", "normalsize", "large", "Large", "LARGE", "huge", "Huge"]] @?= map pure [0.5, 0.7, 0.8, 0.9, 1, 1.2, 1.44, 1.728, 2.074, 2.488],
        testCase "root ADR 0804 I7: nothing that reaches the type leaves it as it was" $ do
          let plain = "\\node[draw] {A};"
          mapM_ (\k -> (k, compile ("\\node[draw, " <> k <> "] {A};")) @?= (k, compile plain)) ["rotate=0", "scale=1", "opacity=1", "text=black", "font=\\normalsize", "align=left"]
          either (error . show) (\fig -> [(tlMatrix l, tlClip l) | LabelItem l <- tfItems fig]) (compile plain) @?= [((1, 0, 0, 1), [])]
          -- the scaling and the turn of a scope move a node only
          either (error . show) (\fig -> [tlMatrix l | LabelItem l <- tfItems fig]) (compile "\\begin{scope}[scale=2, rotate=30] \\node at (1,0) {A}; \\end{scope}") @?= [(1, 0, 0, 1)],
        testCase "root ADR 0804: a clip holds for the type" $
          either (error . show) (\fig -> [not (null (tlClip l)) | LabelItem l <- tfItems fig]) (compile "\\node {A}; \\clip (0,0) rectangle (1,1); \\node {B};") @?= [False, True],
        testCase "root ADR 0804: a cell is turned with its frame, and the matrix has its room" $
          case compile "\\matrix[matrix of nodes, nodes={draw, inner sep=1pt}] {|[rotate=90]| Abcdef & B \\\\ C & D \\\\};" of
            Right fig -> do
              let frames = [[p | s <- tpShape f, Just p <- [case s of Move p -> Just p; Line p -> Just p; _ -> Nothing]] | PathItem f <- tfItems fig, Just _ <- [tpStroke f]]
                  boxes = [labelBox l | LabelItem l <- tfItems fig]
                  span' f ps = (minimum (map f ps), maximum (map f ps))
                  apart (_, a) (b, _) = a <= b + 1e-6
              length frames @?= 4
              sequence_ [assertBool (show (f, b)) (all (inside f) b) | (f, b) <- zip frames boxes]
              case frames of
                [a, b, c, _] -> do
                  assertBool "beside" (span' fst a `apart` span' fst b)
                  assertBool "below" (span' snd a `apart` span' snd c)
                _ -> assertFailure (show frames)
            Left ds -> assertFailure (show ds),
        testCase "root ADR 0804 A2: the name of the y axis is clear of the axis, its ticks and their numbers" $
          case compile "\\begin{axis}[xlabel=$x$, ylabel={A long name}, xmin=0, xmax=1, ymin=0, ymax=1000]\\addplot {x};\\end{axis}" of
            Right fig -> do
              let named = [labelBox l | LabelItem l <- tfItems fig, map lrPart (tlContent l) == [Literal "A long name"]]
                  others = [labelBox l | LabelItem l <- tfItems fig, map lrPart (tlContent l) /= [Literal "A long name"]]
                  -- all but the plot, which is clipped to the frame
                  strokes = [p | PathItem f <- tfItems fig, null (tpClip f), Just _ <- [tpStroke f], s <- tpShape f, Just p <- [case s of Move p -> Just p; Line p -> Just p; _ -> Nothing]]
                  bounds ps = (minimum (map fst ps), minimum (map snd ps), maximum (map fst ps), maximum (map snd ps))
                  meets (a, b, c, d) (e, f, g, h) = a < g && e < c && b < h && f < d
              length named @?= 1
              assertBool "there are numbers" (length others > 5)
              sequence_ [assertBool (show (bounds n, bounds o)) (not (bounds n `meets` bounds o)) | n <- named, o <- others]
              sequence_ [assertBool (show (bounds n, x)) (right < x) | n <- named, let (_, _, right, _) = bounds n, (x, _) <- strokes]
            Left ds -> assertFailure (show ds),
        testCase "root ADR 0642: an error is on the line of its statement" $ do
          let at src = either (map (\d -> (tdCode d, line src (tdSpan d)))) (const []) (compile src)
              line src (SrcSpan _ from _) = 1 + T.count "\n" (T.take from src)
          at "\\draw (0,0) -- (1,0);\n% a comment\n  \\foo;\n\\draw (0,0) % more\n  -- (1,0);\n\\draw[bad] (0,0);" @?= [("G08811", 3), ("G08812", 6)]
          at "\\draw (0,0) -- (1,0);\n\\begin{scope}\n\\draw (0,0) -- (1,0);\n\\foo;\n\\end{scope}\n\\bar;" @?= [("G08811", 4), ("G08811", 6)]
          at "\n\n\\begin{axis}[nosuchkey]\n\\end{axis}\n\n" @?= [("G08812", 3)],
        testCase "root ADR 0642 I2: a key written once in a loop is one error" $ do
          codes "\\foreach \\x in {1,2,3} { \\draw[bad=\\x] (0,0) -- (\\x,0); }" @?= ["G08812"]
          codes "\\foreach \\x in {1,2,3} { \\foreach \\y in {1,2} { \\foo; } \\draw[bad] (0,0); }" @?= ["G08811", "G08812"]
          codes "\\foreach \\x in {1,2,3} { \\draw (0,0) -- (\\x,0); } \\foo;" @?= ["G08811"],
        testCase "root ADR 0642 I1: a pin is a label joined to its node by a line" $ do
          case (compile "\\node[draw, pin=above:{far}] {a};", compile "\\node[draw, label=above:{far}] {a};") of
            (Right pinned, Right labelled) -> do
              [map lrPart (tlContent l) | LabelItem l <- tfItems pinned] @?= [[Literal "a"], [Literal "far"]]
              count pinned - count labelled @?= 1
              assertBool "further away than a label" (abs (tfHeight pinned - tfHeight labelled - 12.9) < 1e-6)
            other -> assertFailure (show other)
          codes "\\node[pin={[red]north east:{far}}, pin distance=1cm, pin edge={thick}] {a};" @?= []
          codes "\\node[pin=nowhere:{far}] {a};" @?= ["G08812"],
        testCase "root ADR 0642 I1: a plot after -- goes on from the current point" $ do
          case compile "\\draw (0,0) -- plot coordinates {(1,1) (2,0)};" of
            Right fig -> case [tpShape p | PathItem p <- tfItems fig] of
              [[Move _, Line _, Line _]] -> pure ()
              other -> assertFailure (show other)
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds)
          case compile "\\draw (0,0) plot coordinates {(1,1) (2,0)};" of
            Right fig -> length [() | PathItem p <- tfItems fig, Move _ <- tpShape p] @?= 2
            Left ds -> assertFailure ("unexpected diagnostics: " <> show ds)
      ]
  where
    messages = either (map tdMessage) (const []) . compile
    labels src = either (map ((: []) . Literal . tdCode)) (\fig -> [map lrPart (tlContent l) | LabelItem l <- tfItems fig]) (compile src)
    -- the corners of the box of a line, from the start of its baseline: below, below its end, above its end, above
    labelBox l =
      let (NodeBox w h d _, (a, b, c, e), (x0, y0)) = (teNode env (tlContent l), tlMatrix l, tlAt l)
       in [(x0 + a * x + c * y, y0 - (b * x + e * y)) | (x, y) <- [(0, -d), (w, -d), (w, h), (0, h)]]
    -- whether a point is in a convex quadrilateral
    inside corners (x, y) =
      let sides = [(cx - bx) * (y - by) - (cy - by) * (x - bx) | ((bx, by), (cx, cy)) <- zip corners (drop 1 corners <> take 1 corners)]
       in all (>= -1e-6) sides || all (<= 1e-6) sides
    has found one = assertBool (show found) (one `elem` found)
    -- the lines of type of a picture, and the characters of one
    labelsOf src = either (const []) (\fig -> [l | LabelItem l <- tfItems fig]) (compile src)
    lineText l = T.concat [t | Literal t <- map lrPart (tlContent l)]
    count f = length [() | PathItem _ <- tfItems f]
    ticks o = case compile ("\\begin{axis}[" <> o <> "]\\end{axis}") of
      Right fig -> [t | LabelItem l <- tfItems fig, Formula t <- map lrPart (tlContent l)]
      Left ds -> map tdCode ds

-- | root ADR 0807: the axes on logarithmic scales.
logarithmicAxes :: TestTree
logarithmicAxes =
  testGroup
    "root ADR 0807 axes on logarithmic scales"
    [ testCase "root ADR 0807 I1: xmode and ymode without log change nothing" $ do
        let body = "]\\addplot[domain=0:4, unbounded coords=jump] {x^2-3};\\draw (1,1) -- ++(1,1);\\end{axis}"
        figure ("\\begin{axis}[xmode=normal, ymode=linear" <> body) >>= (@?=) (compile ("\\begin{axis}[" <> body)) . Right
        codes "\\begin{axis}[xmode=ln]\\end{axis}" @?= ["G08812"]
        codes "\\begin{axis}[ymode=]\\end{axis}" @?= ["G08812"]
        -- the later of two is the one
        compile "\\begin{axis}[xmode=log, xmode=linear]\\addplot {x};\\end{axis}" @?= compile "\\begin{axis}\\addplot {x};\\end{axis}",
      testCase "root ADR 0807 I2: the three environments are axis with the modes" $
        sequence_
          [ do
              one <- figure ("\\begin{" <> name <> "}[" <> o <> "]" <> body <> "\\end{" <> name <> "}")
              Right one @?= compile ("\\begin{axis}[" <> modes <> o <> "]" <> body <> "\\end{axis}")
          | (name, modes) <- [("semilogxaxis", "xmode=log,"), ("semilogyaxis", "ymode=log,"), ("loglogaxis", "xmode=log,ymode=log,")],
            (o, body) <-
              [ ("", ""),
                ("xmin=1, xmax=1e3, grid", "\\addplot[domain=1:1000] {x};\\node at (10,10) {A};"),
                ("axis lines=middle, enlargelimits", "\\addplot+ coordinates {(1,2) (30,400)};\\legend{A}"),
                ("ymode=linear, xmode=linear", "\\addplot coordinates {(1,2) (30,400)};")
              ]
          ],
      testCase "root ADR 0807 I3: values and their places are those of the logarithms on an even axis" $ do
        let frame = "xtick={1,10,1000}, ytick={0.01,1,100}, xticklabels={a,b,c}, yticklabels={d,e,f}, "
            even' = "xtick={0,1,3}, ytick={-2,0,2}, xticklabels={a,b,c}, yticklabels={d,e,f}, "
            limits = "xmin=1, xmax=1000, ymin=0.01, ymax=100, "
            evenLimits = "xmin=0, xmax=3, ymin=-2, ymax=2, "
            same o body o' body' = do
              a <- figure ("\\begin{loglogaxis}[" <> frame <> o <> "]" <> body <> "\\end{loglogaxis}")
              b <- figure ("\\begin{axis}[" <> even' <> o' <> "]" <> body' <> "\\end{axis}")
              assertBool (T.unpack body <> "\n" <> show a <> "\n" <> show b) (sameItemsMoved 0 (tfItems a) (tfItems b))
        -- the range of the points, and one that is made wider
        same "" "\\addplot[mark=*] coordinates {(1,0.01) (10,100) (1000,1)};" "" "\\addplot[mark=*] coordinates {(0,-2) (1,2) (3,0)};"
        same "enlargelimits" "\\addplot coordinates {(1,0.01) (1000,100)};" "enlargelimits" "\\addplot coordinates {(0,-2) (3,2)};"
        same "enlargelimits, ymin=0.01, ymax=100" "\\addplot coordinates {(1,0.01) (1000,100)};" "enlargelimits, ymin=-2, ymax=2" "\\addplot coordinates {(0,-2) (3,2)};"
        -- the middle axes and the grid go along the lower ends
        same (limits <> "axis lines=box, grid") "" (evenLimits <> "axis lines=box, grid") ""
        same (limits <> "axis lines=left") "" (evenLimits <> "axis lines=left") ""
        -- the samples of a function
        same limits "\\addplot[domain=1:100, samples=3, mark=*] {x};" evenLimits "\\addplot[mark=*] coordinates {(0,0) (1,1) (2,2)};"
        same (limits <> "domain=100:1, samples=3") "\\addplot {x};" evenLimits "\\addplot coordinates {(2,2) (1,1) (0,0)};"
        same limits "\\addplot[samples at={1,10}] {1/x};" evenLimits "\\addplot coordinates {(0,0) (1,-1)};"
        same limits "\\addplot[domain=1:100, samples=3, restrict y to domain=1:10] {x};" evenLimits "\\addplot coordinates {(0,0) (1,1)};"
        -- the other statements
        mapM_
          (\(body, body') -> same limits body evenLimits body')
          [ ("\\node at (10,100) {A};", "\\node at (1,2) {A};"),
            ("\\node[right=2mm, rotate=90] at (axis cs:10,1) {A};", "\\node[right=2mm, rotate=90] at (axis cs:1,0) {A};"),
            ("\\draw (10,1) -- (100,10) -| (1000,1) |- (10,0.1);", "\\draw (1,0) -- (2,1) -| (3,0) |- (1,-1);"),
            ("\\draw (10,1) rectangle (100,10);", "\\draw (1,0) rectangle (2,1);"),
            ("\\draw (1,1) .. controls (10,1) and (10,10) .. (100,10);", "\\draw (0,0) .. controls (1,0) and (1,1) .. (2,1);"),
            ("\\draw (10,1) circle (2pt) (10,10) ellipse (2pt and 3pt);", "\\draw (1,0) circle (2pt) (1,1) ellipse (2pt and 3pt);"),
            ("\\draw (10,1) circle[radius=2pt];", "\\draw (1,0) circle[radius=2pt];"),
            ("\\draw[xshift=3pt, yshift=1mm] (10,1) -- ([xshift=2pt]100,1);", "\\draw[xshift=3pt, yshift=1mm] (1,0) -- ([xshift=2pt]2,0);"),
            ("\\begin{scope}[yshift=2pt, red]\\draw (10,1) -- (100,1);\\end{scope}", "\\begin{scope}[yshift=2pt, red]\\draw (1,0) -- (2,0);\\end{scope}"),
            ("\\node[draw] (a) at (10,1) {A}; \\coordinate (b) at (100,1); \\draw (a.north) -- (b) to[bend left] (a);", "\\node[draw] (a) at (1,0) {A}; \\coordinate (b) at (2,0); \\draw (a.north) -- (b) to[bend left] (a);"),
            ("\\foreach \\x in {1,10,100} { \\fill (\\x,\\x/100) circle (1pt); }", "\\foreach \\x in {0,1,2} { \\fill (\\x,\\x-2) circle (1pt); }"),
            ("\\clip (1,1) rectangle (10,10); \\draw (1,1) -- (100,100);", "\\clip (0,0) rectangle (1,1); \\draw (0,0) -- (2,2);")
          ]
        -- an even direction beside the other keeps its lengths
        a <- figure "\\begin{semilogxaxis}[xmin=1, xmax=100, ymin=0, ymax=2, xtick={1,10,100}, xticklabels={a,b,c}]\\draw (10,1cm) -- (100,1.5);\\end{semilogxaxis}"
        b <- figure "\\begin{axis}[xmin=0, xmax=2, ymin=0, ymax=2, xtick={0,1,2}, xticklabels={a,b,c}]\\draw (1,1cm) -- (2,1.5);\\end{axis}"
        assertBool "an even y" (sameItemsMoved 0 (tfItems a) (tfItems b)),
      testCase "root ADR 0807 I3: the middle axes go along the lower end of a logarithmic direction" $ do
        let limits lo hi = "axis lines=middle, xmin=" <> lo <> ", xmax=" <> hi <> ", ymin=" <> lo <> ", ymax=" <> hi <> ", xticklabels={a,b}, yticklabels={c,d}, "
        a <- figure ("\\begin{loglogaxis}[" <> limits "1" "100" <> "xtick={1,10}, ytick={1,10}]\\end{loglogaxis}")
        b <- figure ("\\begin{axis}[" <> limits "0" "2" <> "xtick={0,1}, ytick={0,1}]\\end{axis}")
        assertBool (show a <> "\n" <> show b) (sameItemsMoved 0 (tfItems a) (tfItems b)),
      testCase "root ADR 0807 I4: a value of 0 or less is an error" $ do
        let one src = (src, codes src) @?= (src, ["G08816"])
            onY o body = "\\begin{semilogyaxis}[" <> o <> "]" <> body <> "\\end{semilogyaxis}"
            onX o body = "\\begin{semilogxaxis}[" <> o <> "]" <> body <> "\\end{semilogxaxis}"
        mapM_
          one
          [ onY "ymin=0" "",
            onY "ymax=-1" "",
            onY "ytick={0,1}" "",
            onX "xmin=0" "",
            onX "xtick={-1,1}" "",
            onY "" "\\addplot coordinates {(1,0)};",
            onY "" "\\addplot coordinates {(1,0) (2,-1)};",
            onY "unbounded coords=jump" "\\addplot[domain=1:2, samples at={0,1}, restrict y to domain=0:1] {1};",
            onX "" "\\addplot {x};",
            onX "" "\\addplot ({x},{x});",
            onX "domain=0:1" "\\addplot {x};",
            onX "" "\\addplot[domain=-1:1] {x};",
            onX "unbounded coords=discard" "\\addplot[samples at={0,1}] {x};",
            onY "" "\\node at (1,0) {A};",
            onY "" "\\draw (0,1) -- (1,-3);",
            onX "" "\\draw (0,1) -- (1,3);",
            -- a range that has no length on the axis, or no end
            onY "ymin=10, ymax=1" "",
            onY "" "\\addplot coordinates {(1,1e308)};"
          ]
        messages (onY "" "\\addplot coordinates {(1,0)};") @?= ["対数目盛りの軸に 0 以下の値は置けません: 0"]
        messages (onX "" "\\addplot {x};") @?= ["対数目盛りの軸に 0 以下の値は置けません: -5。domain を正の値で書いてください"]
        -- the points of coordinates need no domain, and the even direction takes any value
        codes (onX "" "\\addplot coordinates {(1,0) (2,-1)};") @?= []
        codes (onY "" "\\addplot[domain=-1:1] {exp(x)};") @?= [],
      testCase "root ADR 0807 I4: unbounded coords leaves out a point of 0 or less, or breaks the line there" $ do
        let axis o body = figure ("\\begin{semilogyaxis}[xmin=0, xmax=3, ymin=1, ymax=100" <> o <> "]" <> body <> "\\end{semilogyaxis}")
        without <- axis "" "\\addplot[mark=*] coordinates {(0,1) (2,10) (3,100)};"
        axis ", unbounded coords=discard" "\\addplot[mark=*] coordinates {(0,1) (1,0) (2,10) (3,100)};" >>= (@?= without)
        axis "" "\\addplot[mark=*, unbounded coords=discard] coordinates {(0,1) (1,-2) (2,10) (3,100)};" >>= (@?= without)
        broken <- axis "" "\\addplot[unbounded coords=jump] coordinates {(0,1) (1,0) (2,10) (3,100)};"
        joined <- axis "" "\\addplot coordinates {(0,1) (2,10) (3,100)};"
        moves broken - moves joined @?= 1
        -- what a plot writes goes before what its axis writes
        axis ", unbounded coords=jump" "\\addplot[unbounded coords=discard] coordinates {(0,1) (1,0) (2,10) (3,100)};" >>= (@?= joined),
      testCase "root ADR 0807 I5: the ticks of the ranges of the table" $ do
        let onY o body = ticksOf ("\\begin{semilogyaxis}[xtick=\\empty, " <> o <> "]" <> body <> "\\end{semilogyaxis}")
            powers = Right . map (\k -> "10^{" <> T.pack (show (k :: Int)) <> "}")
        onY "ymin=1e-5, ymax=1e20" "" @?= powers [-5, 0, 5, 10, 15, 20]
        onY "ymin=1, ymax=1e5" "" @?= powers [0 .. 5]
        onY "ymin=1, ymax=1e6" "" @?= powers [0, 2, 4, 6]
        onY "" "\\addplot coordinates {(1,1)};" @?= powers [-1, 0, 1]
        onY "ymin=2, ymax=30" "" @?= Right ["2\\cdot 10^{0}", "5\\cdot 10^{0}", "10^{1}", "2\\cdot 10^{1}"]
        onY "ymin=0.03, ymax=0.06" "" @?= Right ["3\\cdot 10^{-2}", "4\\cdot 10^{-2}", "5\\cdot 10^{-2}", "6\\cdot 10^{-2}"]
        onY "ymin=2.1, ymax=2.2" "" @?= Left ["G08816"]
        codes "\\begin{semilogyaxis}[ymin=2.1, ymax=2.2, ytick={2.15}]\\end{semilogyaxis}" @?= []
        ticksOf "\\begin{loglogaxis}\\end{loglogaxis}" @?= powers [0, 1, 0, 1],
      testCase "root ADR 0807 I5: small ticks between the powers of ten that are next to each other" $ do
        let paths o = (\f -> [tpShape p | PathItem p <- tfItems f]) <$> figure ("\\begin{semilogyaxis}[xtick=\\empty, axis lines=left, " <> o <> "]\\end{semilogyaxis}")
            extra o listed = do
              own <- paths o
              written <- paths (o <> ", ytick={" <> listed <> "}")
              pure (length own - length written, length [() | [Move (x, y), Line (x', y')] <- own, abs (y - y') < 1e-9, abs (abs (x - x') - 0.1 * 72.27 / 2.54) < 1e-6])
        extra "ymin=1, ymax=1e5" "1,10,100,1000,1e4,1e5" >>= (@?= (40, 40))
        -- those of the powers at the ends that are cut
        extra "ymin=5, ymax=300" "10,100" >>= (@?= (5 + 8 + 2, 5 + 8 + 2))
        extra "ymin=1e-5, ymax=1e20" "1e-5,1,1e5,1e10,1e15,1e20" >>= (@?= (0, 0))
        extra "ymin=2, ymax=30" "2,5,10,20" >>= (@?= (0, 0)),
      testCase "root ADR 0807 I5 I6: the ticks of a range are in it, 2 to 9 of them, and written as they are" $
        sequence_
          [ case ticksOf ("\\begin{semilogyaxis}[xtick=\\empty, ymin=" <> shown a <> ", ymax=" <> shown b <> "]\\end{semilogyaxis}") of
              Right ls -> do
                let vs = map valueOf ls
                assertBool (show (a, b, ls)) (length ls >= 2 && length ls <= 9 && all (\v -> v >= a * (1 - 1e-9) && v <= b * (1 + 1e-9)) vs)
              -- a quarter of ten from a power of ten has that power alone
              Left cs -> (j, i `mod` 4, cs) @?= (i + 1, 0, ["G08816"])
          | i <- [-40 .. 39 :: Int],
            j <- [i + 1 .. 40],
            let (a, b) = (quarter i, quarter j)
          ],
      testCase "root ADR 0807 I6: a tick is written by its value, not rounded" $ do
        let values = ["0.003", "1500", "7", "1e-5", "1.23456789", "2.5e19", "1e22", "0.1"]
        case ticksOf ("\\begin{semilogyaxis}[xtick=\\empty, ymin=1e-6, ymax=1e23, ytick={" <> T.intercalate "," values <> "}]\\end{semilogyaxis}") of
          Right ls -> map valueOf ls @?= map (read . T.unpack) values
          Left cs -> assertFailure (show cs)
        ticksOf "\\begin{semilogyaxis}[xtick=\\empty, ytick={1,10}, yticklabels={$a$,$b$}]\\end{semilogyaxis}" @?= Right ["a", "b"],
      testCase "root ADR 0807: the keys and the ways of writing that a logarithmic axis does not take" $ do
        let one src = (src, codes src) @?= (src, ["G08812"])
            inside body = "\\begin{semilogyaxis}[ymin=1, ymax=100, xmin=0, xmax=2]" <> body <> "\\end{semilogyaxis}"
        mapM_ one ["\\begin{semilogyaxis}[" <> k <> "]\\end{semilogyaxis}" | k <- ["axis equal", "axis equal image", "log basis y=2", "minor ytick={2}", "extra y ticks={2}", "axis equal, ymode=log"]]
        codes "\\begin{semilogyaxis}[axis equal=false]\\end{semilogyaxis}" @?= []
        mapM_
          (one . inside)
          [ "\\draw (0,1) -- +(1,1);",
            "\\draw (0,1) -- ++(1pt,1pt);",
            "\\draw ++(1,1) -- (0,1);",
            "\\draw +(1,1) -- (0,1);",
            "\\draw (0,1) .. controls +(1,1) .. (1,1);",
            "\\draw (30:1) -- (0,1);",
            "\\draw ($(0,1)!0.5!(1,10)$) -- (0,1);",
            "\\draw (0,1) circle (1);",
            "\\draw (0,1) ellipse (1pt and 1);",
            "\\draw (0,1) circle[radius=1];",
            "\\draw (0,1) grid (1,10);",
            "\\draw plot coordinates {(0,1) (1,10)};",
            "\\draw (0,1) -- plot coordinates {(0,1) (1,10)};",
            "\\draw (0,1) arc (0:90:1pt);",
            "\\draw (0,2pt) -- (0,1);",
            "\\draw[scale=2] (0,1) -- (1,1);",
            "\\draw[y=2pt] (0,1) -- (1,1);",
            "\\draw[rotate=30] (0,1) -- (1,1);",
            "\\draw[shift={(1,1)}] (0,1) -- (1,1);",
            "\\draw ([scale=2]0,1) -- (1,1);",
            "\\begin{scope}[scale=2]\\end{scope}"
          ]
        codes (inside "\\draw[shift={(1pt,2pt)}] (0,1) -- (1,1);\\node[rotate=30, scale=2] at (0,1) {A};") @?= []
        -- after the axis, and in the figure around it, all is as before
        codes (inside "" <> "\\draw (0,0) -- ++(1,1) arc (0:90:1);") @?= [],
      testCase "root ADR 0807 A2: the half-lives drawn by hand and on a logarithmic axis are within 0.1 mm" $ do
        let read' f = TE.decodeUtf8 <$> BS.readFile ("test/fixtures/" <> f)
            coloured = compileTikz env {teColor = const (Just (processColor (CmykColor 0 0 0 10000)))} Nothing . loc
            -- the centres of the marks, and the feet of the ticks of 0.1 cm and 0.15 cm
            places fig =
              ( [ (sum xs / fromIntegral (length xs), sum ys / fromIntegral (length ys))
                | PathItem p <- tfItems fig,
                  isJust (tpFill p),
                  let ends = [q | Curve _ _ q <- tpShape p],
                  length ends >= 4,
                  let (xs, ys) = unzip ends
                ],
                [q | PathItem p <- tfItems fig, [Move q@(x, y), Line (x', y')] <- [tpShape p], abs (x - x') + abs (y - y') < 5]
              )
        hand <- either (assertFailure . show) (pure . places) . coloured =<< read' "half-lives-by-hand.tikz"
        axis <- either (assertFailure . show) (pure . places) . coloured =<< read' "half-lives.tikz"
        bimap length length hand @?= (55, 13)
        bimap length length axis @?= (55, 13)
        let origin (_, ts) = (maybe 0 fst (listToMaybe ts), maybe 0 snd (listToMaybe (reverse ts)))
            from (ox, oy) ps = [(x - ox, y - oy) | (x, y) <- ps]
            off = [sqrtD ((x - x') * (x - x') + (y - y') * (y - y')) * 25.4 / 72.27 | part <- [fst, snd], ((x, y), (x', y')) <- zip (from (origin hand) (part hand)) (from (origin axis) (part axis))]
        assertBool ("mm: " <> show (maximum off)) (maximum off < 0.1),
      testCase "root ADR 0807 A3: the figure of Lindley's paradox on logarithmic axes" $ do
        src <- TE.decodeUtf8 <$> BS.readFile "test/fixtures/lindley.tikz"
        codes src @?= []
    ]
  where
    figure src = either (\ds -> assertFailure (T.unpack src <> ": " <> show ds)) pure (compile src)
    messages = either (map tdMessage) (const []) . compile
    ticksOf src = either (Left . map tdCode) (\fig -> Right [t | LabelItem l <- tfItems fig, Formula t <- map lrPart (tlContent l)]) (compile src)
    moves fig = length [() | PathItem p <- tfItems fig, Move _ <- tpShape p]
    shown v = T.pack (show (v :: Double))
    quarter :: Int -> Double
    quarter i = if i `mod` 4 == 0 then read ("1e" <> show (i `div` 4)) else expD (fromIntegral i / 4 * lnD 10)
    -- the number that a label of a tick writes
    valueOf :: Text -> Double
    valueOf t = case T.splitOn "\\cdot " t of
      [m, p] -> read (T.unpack (m <> "e" <> power p))
      _ -> read (T.unpack ("1e" <> power t))
    power p = T.dropEnd 1 (T.drop 4 p)

{- | Where the definitions of a picture apply (root ADR 0885): the pictures
of a row are the same, and an error has the places that go with it.
-}
scopedDefinitions :: TestTree
scopedDefinitions =
  testGroup
    "root ADR 0885: definitions and their scopes"
    [ testCase "root ADR 0885 I1: a picture does not depend on the others" $ do
        let one = "\\tikzset{edge/.style={line width=3pt}} \\draw[edge] (0,0) -- (1,0);"
            other = "\\draw[edge] (0,0) -- (1,0);"
        reverse (map compile [other, one]) @?= map compile [one, other]
        widths one @?= Right [3]
        related other @?= [("G08812", [])],
      testCase "root ADR 0885 I2: a style after a loop is the one before it" $ do
        let edge w = "\\tikzset{edge/.style={line width=" <> w <> "pt}} "
        widths (edge "1" <> "\\foreach \\x in {} { " <> edge "3" <> "} \\draw[edge] (0,0) -- (1,0);") @?= Right [1]
        widths (edge "1" <> "\\foreach \\x in {1,2} { \\draw[edge] (\\x,0) -- (\\x,1); " <> edge "3" <> "} \\draw[edge] (3,0) -- (3,1);") @?= Right [1, 1, 1]
        widths (edge "1" <> "\\foreach \\x in {1} { \\tikzstyle{edge}=[line width=3pt] \\draw[edge] (\\x,0) -- (\\x,1); } \\draw[edge] (3,0) -- (3,1);") @?= Right [3, 1]
        widths (edge "1" <> "\\foreach \\x in {1} { \\begin{scope} " <> edge "3" <> "\\draw[edge] (0,0) -- (0,1); \\end{scope} \\draw[edge] (\\x,0) -- (\\x,1); }") @?= Right [3, 1]
        -- the statement after a loop whose body is a loop is not in it
        widths ("\\foreach \\x in {1,2} \\foreach \\y in {1,2} { \\draw (\\x,\\y) -- (3,3); } " <> edge "2" <> "\\draw[edge] (0,0) -- (1,0); \\draw[edge] (0,0) -- (0,1);") @?= Right [0.4, 0.4, 0.4, 0.4, 2, 2],
      testCase "root ADR 0885 I2: the error of a style that has ended says where it was defined" $ do
        let applies = "この定義は、書いた \\foreach の一回、scope、axis の中だけで適用されます"
            at src piece = let start = T.length (fst (T.breakOn piece src)); from = T.length (T.takeWhileEnd (/= '\n') (T.take start src)) in (SrcSpan (FileId 0) (start - from) (start - from + T.length (T.takeWhile (/= '\n') (T.drop (start - from) src))), applies)
            check what want src pieces = (what, related src) @?= (what :: String, [(want, map (at src) pieces)])
        check "a loop" "G08812" "\\foreach \\x in {1} { \\tikzset{edge/.style={line width=3pt}} \\draw[edge] (\\x,0) -- (\\x,1); }\n\\draw[edge] (3,0) -- (3,1);" ["\\foreach"]
        check "the line in a loop" "G08812" "\\foreach \\y in {1}\n{\n  \\foreach \\x in {1,2} {\n    \\tikzset{pale/.style={dotted},\n      edge/.style={line width=3pt}}\n    \\draw[edge] (\\x,0) -- (\\x,1);\n  }\n}\n\\draw[edge] (3,0) -- (3,1);" ["edge/"]
        check "a scope" "G08812" "\\begin{scope}\n\\tikzstyle{edge}=[thick]\n\\end{scope}\n\\draw[edge] (3,0) -- (3,1);" ["\\tikzstyle"]
        check "the options of a scope" "G08812" "\\begin{scope}[\n edge/.style=thick]\n\\end{scope}\n\\draw[edge=2] (3,0) -- (3,1);" [" edge/"]
        check "the last one" "G08812" "\\begin{scope}\n\\tikzset{edge/.style=thick}\n\\end{scope}\n\\begin{scope}\n\\tikzset{edge/.style=thin}\n\\end{scope}\n\\draw[edge] (3,0) -- (3,1);" ["\\tikzset{edge/.style=thin"]
        check "append" "G08813" "\\begin{scope}\n\\tikzset{edge/.style=thick}\n\\end{scope}\n\\tikzset{edge/.append style=thin}" ["\\tikzset{edge/.style"]
        check "in the options of a scope" "G08812" "\\begin{scope}\n\\tikzset{edge/.style=thick}\n\\end{scope}\n\\begin{scope}[edge]\\end{scope}" ["\\tikzset"]
        check "a name that no style has" "G08812" "\\begin{scope}\n\\tikzset{edge/.style=thick}\n\\end{scope}\n\\draw[egde] (3,0) -- (3,1);" []
        check "before its definition" "G08812" "\\draw[edge] (3,0) -- (3,1);\n\\tikzset{edge/.style=thick}" []
        -- a style that applies is not explained by its scope
        check "where a style is not read" "G08812" "\\tikzset{edge/.style=thick}\n\\draw[preaction={edge}] (3,0) -- (3,1);" [],
      testCase "root ADR 0885 I3: each pass of a loop starts with the same styles" $
        compile "\\tikzset{edge/.style=thick} \\foreach \\x in {1,2,3} { \\tikzset{edge/.append style={xshift=1cm}} \\draw[edge] (\\x,0) -- (\\x,1); }"
          @?= compile "\\foreach \\x in {1,2,3} { \\draw[thick, xshift=1cm] (\\x,0) -- (\\x,1); }",
      testCase "root ADR 0885 I4: an inner loop has its own names" $ do
        let same got want = (got, compile got) @?= (got, compile want)
            lines' xs = T.concat ["\\draw (" <> x <> ",0) -- (" <> x <> ",1);" | x <- xs] <> "\\draw (0,0) -- (0,2);"
            at0 body = body <> "\\draw (0,0) -- (0,2);"
        same (at0 "\\foreach \\x in {1,2} { \\foreach \\x in {5,6} { \\draw (\\x,0) -- (\\x,1); } }") (lines' ["5", "6", "5", "6"])
        same (at0 "\\foreach \\y in {3} { \\foreach \\x [evaluate=\\x as \\y using \\x+\\y] in {1,2} { \\draw (\\y,0) -- (\\y,1); } }") (lines' ["4", "5"])
        same (at0 "\\foreach \\x [count=\\i] in {7,8} { \\foreach \\y [count=\\i] in {7,8,9} { \\draw (\\i,0) -- (\\i,1); } }") (lines' ["1", "2", "3", "1", "2", "3"])
        -- the list and the first value of remember are read before the names have values
        same (at0 "\\foreach \\x in {1,2} { \\foreach \\x in {\\x,...,3} { \\draw (\\x,0) -- (\\x,1); } }") (lines' ["1", "2", "3", "2", "3"])
        same (at0 "\\foreach \\y in {5} { \\foreach \\x [remember=\\x as \\y (initially \\y)] in {1,2} { \\draw (\\y,0) -- (\\y,1); } }") (lines' ["5", "1"])
        -- a name whose value comes before the expression is the inner one
        same (at0 "\\foreach \\i/\\z in {9/3} { \\foreach \\x [count=\\i, evaluate=\\x as \\z using \\i+\\z, evaluate=\\x as \\w using 2*\\z] in {7,8} { \\draw (\\w,0) -- (\\w,1); } }") (lines' ["8", "10"])
        -- the outer value comes back, and goes through the loops that do not take its name
        same (at0 "\\foreach \\x in {1,2} { \\foreach \\x in {5} { \\draw (\\x,0) -- (\\x,1); } \\draw (\\x,0) -- (\\x,1); }") (lines' ["5", "1", "5", "2"])
        same (at0 "\\foreach \\x/\\c in {1/a,2/b} \\foreach \\y in {\\x} \\foreach \\c in {\\y,4} \\draw (\\c,0) -- (\\c,1);") (lines' ["1", "4", "2", "4"])
        -- the same loops with a name of their own
        sequence_
          [ same (at0 (loop "\\x")) (at0 (loop "\\q"))
          | loop <-
              [ \v -> "\\foreach \\x in {1,2} { \\foreach " <> v <> " in {5,...,7} { \\draw (" <> v <> ",0) -- (" <> v <> ",1); } }",
                \v -> "\\foreach \\x in {1,2} { \\foreach " <> v <> "/\\y in {5/1,6/2} { \\draw (" <> v <> ",0) -- (" <> v <> ",\\y); } }",
                \v -> "\\foreach \\x in {1,2} { \\foreach \\y [count=" <> v <> " from 4] in {5,6} { \\draw (" <> v <> ",0) -- (\\y,1); } }",
                \v -> "\\foreach \\x in {1,2} { \\foreach \\y [evaluate=\\y as " <> v <> " using 2*\\y] in {5,6} { \\draw (" <> v <> ",0) -- (\\y,1); } }",
                \v -> "\\foreach \\x in {1,2} { \\foreach \\y [remember=\\y as " <> v <> " (initially 3)] in {5,6} { \\draw (" <> v <> ",0) -- (\\y,1); } }",
                \v -> "\\foreach \\x in {1,2} { \\foreach \\z in {1,2} { \\foreach " <> v <> " in {5,6} { \\draw (" <> v <> ",\\z) -- (0,1); } } }"
              ]
          ],
      testCase "root ADR 0885 I5: the names of nodes and coordinates last to the end of the picture" $ do
        compile "\\foreach \\x in {1,2} { \\begin{scope} \\coordinate (p\\x) at (\\x,\\x); \\end{scope} } \\draw (p1) -- (p2);" @?= compile "\\draw (1,1) -- (2,2);"
        codes "\\foreach \\x in {1,2} { \\node (p\\x) at (\\x,\\x) {a}; } \\draw (p1) -- (p2);" @?= [],
      testCase "root ADR 0885 I6: a clip in a loop is in a scope of its body" $ do
        let circle = "\\clip (\\x,0) circle (0.4); "
            square = "\\fill (\\x,0) rectangle (3,1); "
            loop body = "\\foreach \\x in {1,2} { " <> body <> "}"
            scope body = "\\begin{scope} " <> body <> "\\end{scope} "
            clips = either (Left . map tdCode) (\f -> Right [length (filter (== Close) (tpClip p)) | PathItem p <- tfItems f]) . compile
        fmap (map (\d -> (tdCode d, tdMessage d, tdRelated d))) (either Just (const Nothing) (compile (loop (circle <> square))))
          @?= Just [("G08823", "\\foreach の中の \\clip は、一回ごとに \\begin{scope} と \\end{scope} で囲みます", [])]
        codes (loop ("\\path[clip] (0,0) circle (1); " <> square)) @?= ["G08823"]
        codes (scope (loop (circle <> square))) @?= ["G08823"]
        codes "\\foreach \\l in {\\textsf{A}} { \\clip (0,0) circle (1); \\node {\\l}; }" @?= ["G08823", "G08811"]
        codes (loop (scope ("\\foreach \\y in {1} { " <> circle <> square <> "}"))) @?= ["G08823"]
        clips (loop (scope (circle <> square))) @?= Right [1, 1]
        clips (loop (scope (circle <> "\\foreach \\y in {1,2} { " <> square <> "}"))) @?= Right [1, 1, 1, 1]
        clips ("\\clip (0,0) circle (3); " <> loop square) @?= Right [1, 1]
        -- the area of a graph has its own scope
        codes (loop "\\begin{axis}[xmin=0, xmax=1, ymin=0, ymax=1] \\addplot {x}; \\end{axis} ") @?= [],
      testCase "root ADR 0885 I2: an option of tikzset applies as one of a scope, from there to the end of its scope" $ do
        let same got want = (got, compile got) @?= (got, compile want)
            line = "\\draw (0,0) -- (1,2);"
            scoped o body = "\\begin{scope}[" <> o <> "]" <> body <> "\\end{scope}"
        sequence_
          [ same (line <> "\\tikzset{" <> o <> "}" <> line <> "\\node {a};") (line <> scoped o (line <> "\\node {a};"))
          | o <- ["line width=3pt", "red, dashed", "xshift=1cm, scale=2", "y=2cm", "font=\\small", "every node/.style=draw, thick", "e/.style={line width=2pt}, e", "every path/.style={dotted}"]
          ]
        widths "\\tikzset{edge/.style=thick} \\tikzset{edge} \\draw (0,0) -- (1,0);" @?= Right [0.8]
        widths ("\\begin{scope} \\tikzset{line width=3pt} " <> line <> "\\end{scope} " <> line) @?= Right [3, 0.4]
        widths ("\\foreach \\x in {1,2} { " <> line <> " \\tikzset{line width=3pt} " <> line <> " } " <> line) @?= Right [0.4, 3, 0.4, 3, 0.4]
        -- the last one is the one, also after the options of the picture
        widths ("\\begin{scope}[thin] \\tikzset{line width=3pt} \\tikzset{line width=2pt} " <> line <> "\\end{scope}") @?= Right [2]
        codes ("\\foreach \\x in {1} { \\tikzset{thick} \\clip (0,0) circle (1); }" <> line) @?= ["G08823"],
      testCase "root ADR 0642: pgfmathsetmacro names the value of an expression" $ do
        let same got want = (got, compile got) @?= (got, compile want)
            line x = "\\draw (0,0) -- (" <> x <> ",1);"
        same ("\\pgfmathsetmacro{\\a}{2*sqrt(4)} " <> line "\\a") (line "4")
        same ("\\pgfmathsetmacro\\a{1+1}\n" <> line "\\a") (line "2")
        same ("\\pgfmathsetmacro{\\a}{2}; \\pgfmathsetmacro{\\b}{\\a^2} " <> line "\\b+\\a") (line "6")
        same "\\pgfmathsetmacro{\\w}{3} \\tikzset{edge/.style={line width=\\w pt}} \\draw[edge] (0,0) -- (\\w cm,1);" "\\draw[line width=3pt] (0,0) -- (3,1);"
        same "\\pgfmathsetmacro{\\n}{1+2} \\node (n\\n) {\\n}; \\draw (n3) -- (2,2);" "\\node (a) {3}; \\draw (a) -- (2,2);"
        same ("\\pgfmathsetmacro{\\m}{3} \\foreach \\x in {1,...,\\m} { \\pgfmathsetmacro{\\y}{\\x*\\m} " <> line "\\y" <> " }") (line "3" <> line "6" <> line "9")
        same "\\pgfmathsetmacro{\\m}{3} \\begin{axis}[xmin=0, xmax=\\m]\\addplot {\\m*x};\\end{axis}" "\\begin{axis}[xmin=0, xmax=3]\\addplot {3*x};\\end{axis}"
        same "\\pgfmathsetmacro{\\s}{1/100} \\node {\\s};" "\\node {0.01};"
        -- pgfmathparse gives its value to pgfmathresult
        same ("\\pgfmathparse{2+1} " <> line "\\pgfmathresult") (line "3")
        same ("\\pgfmathparse{2+1} \\pgfmathsetmacro{\\a}{\\pgfmathresult*2} \\pgfmathparse{1} " <> line "\\a+\\pgfmathresult") (line "7"),
      testCase "root ADR 0885 I2: the value of pgfmathsetmacro applies from there to the end of its scope" $ do
        let same got want = (got, compile got) @?= (got, compile want)
            line x = "\\draw (0,0) -- (" <> x <> ",1);"
            set n v = "\\pgfmathsetmacro{" <> n <> "}{" <> v <> "} "
        same (set "\\a" "1" <> line "\\a" <> set "\\a" "\\a+1" <> line "\\a") (line "1" <> line "2")
        same (set "\\a" "1" <> "\\begin{scope}[yshift=\\a cm] " <> set "\\a" "2" <> line "\\a" <> "\\end{scope} " <> line "\\a") ("\\begin{scope}[yshift=1cm] " <> line "2" <> "\\end{scope} " <> line "1")
        same (set "\\a" "1" <> "\\foreach \\x in {5,6} { " <> line "\\a" <> set "\\a" "\\x" <> line "\\a" <> "} " <> line "\\a") (T.concat (map line ["1", "5", "1", "6", "1"]))
        -- a loop has its own names, and a value of the name of its variable is the later one
        same (set "\\x" "9" <> "\\foreach \\x in {1,2} { " <> line "\\x" <> "} " <> line "\\x") (T.concat (map line ["1", "2", "9"]))
        same ("\\foreach \\x in {1,2} { " <> line "\\x" <> set "\\x" "\\x*3" <> line "\\x" <> "}") (T.concat (map line ["1", "3", "2", "6"]))
        -- out of its scope the name is not known, and the error is on its line
        codes ("\\foreach \\x in {1} { " <> set "\\a" "\\x" <> "} " <> line "\\a") @?= ["G08810"]
        codes (line "\\a" <> set "\\a" "1") @?= ["G08810"]
        either (map tdSpan) (const []) (compile "\\pgfmathsetmacro{\\long}{1}\n\\draw (0,0) -- (\\long,\\long);\n\\begin{scope}\n\\draw[bad] (0,0) -- (1,0);\n\\end{scope}\n\\draw[bad] (\\long,0) -- (1,0);") @?= [SrcSpan (FileId 0) 71 97, SrcSpan (FileId 0) 110 140],
      testCase "root ADR 0642: a pgfmathsetmacro that is not read is an error" $ do
        codes "\\pgfmathsetmacro{\\a}{1/0}" @?= ["G08816"]
        codes "\\pgfmathsetmacro{\\a}{b} \\draw (0,0) -- (1,0);" @?= ["G08810"]
        codes "\\pgfmathsetmacro{a}{1}" @?= ["G08810"]
        codes "\\pgfmathsetmacro{\\a}" @?= ["G08810"]
        codes "\\pgfmathparse 1" @?= ["G08810"]
        codes "\\pgfmathsetlength{\\a}{1};" @?= ["G08811"],
      testCase "root ADR 0885 I2: tikzset in an axis applies to the plots after it, to the end of the axis" $ do
        let same got want = (got, compile got) @?= (got, compile want)
            axis env' body = "\\begin{" <> env' <> "}[domain=1:10, samples=3]" <> body <> "\\end{" <> env' <> "}"
            plot o = "\\addplot[" <> o <> "] {x};"
        sequence_
          [ do
              same (axis env' ("\\tikzset{" <> o <> "};" <> plot "" <> plot "mark=*")) (axis env' (plot o <> plot (o <> ", mark=*")))
              same (axis env' (plot "" <> "\\tikzset{" <> o <> "}" <> plot "blue")) (axis env' (plot "" <> plot (o <> ", blue")))
              same (axis env' ("\\tikzset{e/.style={" <> o <> "}}" <> plot "e, mark=o")) (axis env' (plot (o <> ", mark=o")))
              same (axis env' ("\\tikzstyle{e}=[" <> o <> "]" <> plot "e")) (axis env' (plot o))
              same ("\\tikzset{e/.style={" <> o <> "}}" <> axis env' (plot "e, mark=*")) (axis env' (plot (o <> ", mark=*")))
          | env' <- ["axis", "semilogxaxis", "loglogaxis"],
            o <- ["line width=3pt", "red, dashed", "color=blue"]
          ]
        same (axis "axis" ("\\tikzset{red}\\tikzset{line width=2pt}" <> plot "thick" <> "\\legend{a}")) (axis "axis" (plot "red, thick" <> "\\legend{a}"))
        same (axis "axis" ("\\tikzset{e/.style=red}\\tikzset{e/.append style={mark=*, samples=5}}" <> plot "e")) (axis "axis" (plot "red, mark=*, samples=5"))
        -- every path of the axis is that of its plots
        let dashes src = either (Left . map tdCode) (\f -> Right [lsDash (tpLineStyle p) | PathItem p <- tfItems f, tpWidth p == 2]) (compile src)
        dashes (axis "axis" ("\\tikzset{every path/.style=dashed};" <> plot "line width=2pt")) @?= Right [[3, 3]]
        dashes (axis "axis" (plot "line width=2pt" <> "\\tikzset{every path/.style=dashed};")) @?= Right [[]]
        -- neither the axis nor what follows it has them
        same (axis "axis" ("\\tikzset{line width=3pt};" <> plot "thin") <> "\\draw (0,0) -- (1,1);") (axis "axis" (plot "thin") <> "\\draw (0,0) -- (1,1);")
        -- one that a plot does not take is an error, and what tikzset does not take is one error
        codes (axis "axis" ("\\tikzset{xshift=1cm};" <> plot "")) @?= ["G08812"]
        codes (axis "axis" ("\\tikzset{e/.style={scale=2}};" <> plot "e")) @?= ["G08812"]
        codes (axis "axis" ("\\tikzset{badkey};" <> plot "" <> plot "")) @?= ["G08812"]
        codes (axis "axis" ("\\tikzset{label=a};" <> plot "" <> plot "")) @?= ["G08812"]
        codes (axis "axis" ("\\tikzset{e/.style=red};" <> plot "") <> "\\draw[e] (0,0) -- (1,1);") @?= ["G08812"],
      testCase "root ADR 0885 I6: a clip of a style is the clip of the options of a path" $ do
        let same got want = (got, compile got) @?= (got, compile want)
            square = "\\fill (0,0) rectangle (3,1);"
            c = "\\tikzset{c/.style={clip}, d/.style={draw, c}} "
        sequence_
          [ do
              same (c <> cmd <> "[c] (0,0) circle (0.4); " <> square) (cmd <> "[clip] (0,0) circle (0.4); " <> square)
              same (c <> cmd <> "[d] (0,0) circle (0.4); " <> square) (cmd <> "[draw, clip] (0,0) circle (0.4); " <> square)
              same (c <> "\\begin{scope} " <> cmd <> "[c] (0,0) circle (0.4); " <> square <> "\\end{scope}" <> square) ("\\begin{scope} " <> cmd <> "[clip] (0,0) circle (0.4); " <> square <> "\\end{scope}" <> square)
              codes (c <> "\\foreach \\x in {1,2} { " <> cmd <> "[c] (0,0) circle (0.4); " <> square <> "}") @?= ["G08823"]
              codes (c <> "\\foreach \\x in {1,2} { \\begin{scope} " <> cmd <> "[d] (0,0) circle (0.4); " <> square <> "\\end{scope} }") @?= []
          | cmd <- ["\\path", "\\draw", "\\fill", "\\filldraw"]
          ]
        -- the options of a scope do not clip, as in TikZ
        same ("\\begin{scope}[clip]" <> square <> "\\end{scope}") square
        -- a style that no longer applies clips nothing
        codes ("\\begin{scope}" <> c <> "\\end{scope} \\path[c] (0,0) circle (0.4);") @?= ["G08812"],
      testCase "root ADR 0885: an option of tikzset that does not apply is an error" $ do
        codes "\\tikzset{badkey=1} \\draw (0,0) -- (1,0);" @?= ["G08812"]
        codes "\\tikzset{line width=no}" @?= ["G08810"]
        codes "\\tikzset{label=a}" @?= ["G08812"]
        codes "\\tikzset{clip} \\draw (0,0) -- (1,0);" @?= ["G08812"]
        -- the styles beside it are defined
        codes "\\tikzset{edge/.style=thick, badkey} \\draw[edge] (0,0) -- (1,0);" @?= ["G08812"]
    ]
  where
    widths = either (Left . map tdCode) (\f -> Right [tpWidth p | PathItem p <- tfItems f]) . compile
    related = either (map (\d -> (tdCode d, tdRelated d))) (const []) . compile
