{- | The colours and the lines of the drawings of Emet (root ADR 0794), on
hand-made views. The numbers of the tests are those of the invariants of
the ADR.
-}
module DrawnFigureSpec (tests) where

import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Pdf (DrawItem (..), Drawing (..), DrawingUse (..), FigureContent (..), GradientGeometry (..), Overprint (..), Paint (..), PaintSource (..), PaintSpace (..), PathSeg (..), PdfOp (..), SpotInk (..), Swatch (..), alternateSwatch, drawingUse, knockout, swatchColor, swatchGradient, thinnestLine)
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight
import Golem.Preflight.Rules
import Golem.Preflight.View
import Golem.Syntax
import PlatesSpec (viewWith)
import Test.Tasty
import Test.Tasty.HUnit

-- ------------------------------------------------------------------ fixtures

figureSpan :: Int -> SrcSpan
figureSpan at = mkSpan (FileId 0) at (at + 1)

-- | A drawing of 100pt by 100pt that is not of an SVG, placed at a scale along its width and its height.
placedAt :: Rational -> Rational -> [DrawItem] -> ImageView
placedAt sx sy items = ImageView rect (SvgFigure (Drawing (100, 100) items [])) (figureSpan 10) "golem-layout:0-0" False rect [] rect
  where
    rect = Rect 0 0 (toSp Pt (100 * sx)) (toSp Pt (100 * sy))

figure :: [DrawItem] -> ImageView
figure = placedAt 1 1

-- | A view of three pages with these figures on them.
onPages :: [[ImageView]] -> View
onPages pages = v {vwPages = zipWith (\p ivs -> p {pvImages = ivs}) (vwPages v) (pages <> repeat [])}
  where
    v = viewWith [] [] []

-- | The diagnostics of the three checks under the built-in print, by their codes and messages.
found :: Rules -> View -> [(Text, Text)]
found r v = [(c, diagMessage d) | d <- check r v, let DiagnosticCode c = diagCode d, c `elem` ["G09008", "G09015", "G09018"]]

-- | The colour spaces of the G09008 of a figure when only these are allowed.
spaces :: [Text] -> [DrawItem] -> [Maybe Fact]
spaces allowed items =
  [lookup "color-space" (diagFacts d) | d <- check printRules {ruColorSpacesAllowed = allowed} (onPages [[figure items]]), diagCode d == DiagnosticCode "G09008"]

-- | The messages of G09018 of figures, page by page.
lines' :: [[ImageView]] -> [Text]
lines' pages = [m | ("G09018", m) <- found printRules (onPages pages)]

ink, tint, plate :: Swatch
ink = Swatch 0 0 0 100
tint = Swatch 0 50 0 0
plate = PrintSwatch (60, 0, 90, 0) [(SpotInk "Leaf" (39321, 0, 58982, 0), 65535)] knockout

triangle :: [PathSeg]
triangle = [SegMove (0, 0), SegLine (30, 0), SegLine (0, 30), SegClose]

filled :: Swatch -> DrawItem
filled sw = DrawProcessPath (Just sw) Nothing triangle

-- | A line of a width in points.
ruled :: Rational -> DrawItem
ruled width = DrawProcessPath Nothing (Just (ink, width)) triangle

box :: PdfOp
box = PdfRect 0 0 30 30

-- | Millimetres and sp in points.
mm, sp :: Rational -> Rational
mm x = x * 72 / (254 / 10)
sp x = x / 65536

-- | The matrix of a turn of some degrees.
turn :: Double -> [Rational]
turn degrees = [c, s, negate s, c, 0, 0]
  where
    c = toRational (cos (degrees * pi / 180))
    s = toRational (sin (degrees * pi / 180))

thinMessage :: Text -> Text -> Text
thinMessage weight pages = "線が細すぎます: 図版の線 golem-layout:0-0（" <> weight <> "、0.10mm 未満、PDF の " <> pages <> " ページ目）"

tests :: TestTree
tests =
  testGroup
    "the inks and the lines of the drawings of Emet (root ADR 0794)"
    [ colorSpaceTests,
      inkTests,
      lineTests,
      unusedTests,
      otherFigureTests
    ]

colorSpaceTests :: TestTree
colorSpaceTests =
  testGroup
    "G09008"
    [ testCase "root ADR 0794 I1, I2, I3: a drawing without items and an empty program have none of the three" $ do
        found printRules (onPages [[figure []]]) @?= []
        found printRules (onPages [[figure [DrawPdfOps []]]]) @?= [],
      testCase "root ADR 0794 I1: process swatches are allowed in print, and are cmyk even in black alone" $ do
        spaces ["cmyk", "gray"] [filled ink, filled tint] @?= []
        spaces ["gray"] [filled ink] @?= [Just (FactText "cmyk")],
      testCase "root ADR 0794 I1: a swatch of plates has no colour space, a process swatch that overprints has cmyk" $ do
        spaces ["gray"] [filled plate] @?= []
        spaces ["gray"] [filled plate, filled tint] @?= [Just (FactText "cmyk")]
        spaces ["gray"] [filled (PrintSwatch (0, 0, 0, 100) [] (Overprint False True 1))] @?= [Just (FactText "cmyk")],
      testCase "root ADR 0794 I1: a gradient has the colour spaces of its stops" $ do
        let shade stops = [DrawProcessGradient (Axial (0, 0) (30, 0)) (swatchGradient (zip [0, 1] stops)) triangle]
        spaces ["gray"] (shade [ink, tint]) @?= [Just (FactText "cmyk")]
        spaces ["gray"] (shade [plate, plate]) @?= []
        spaces ["gray"] (shade [plate, tint]) @?= [Just (FactText "cmyk")]
        spaces ["gray"] [DrawPdfOps [PdfProcessShading (Axial (0, 0) (30, 0)) (swatchGradient [(0, ink), (1, tint)])]] @?= [Just (FactText "cmyk")],
      testCase "root ADR 0794 I1, I5: a colour space without a colour counts by its name where a program paints" $ do
        [ (name, spaces [] [DrawPdfOps [PdfFillColorSpace name, box, PdfFill]], spaces [] [DrawPdfOps [PdfStrokeColorSpace name, box, PdfStroke]])
          | name <- names
          ]
          @?= [ (name, [Just (FactText space)], [Just (FactText space)])
              | (name, space) <- zip names ["gray", "cmyk", "rgb", "rgb"]
              ]
        spaces ["cmyk", "gray"] [DrawPdfOps [PdfFillColorSpace "DeviceRGB", box, PdfFill]] @?= [Just (FactText "rgb")]
        spaces ["cmyk", "gray"] [DrawPdfOps [PdfFillColorSpace "DeviceRGB"]] @?= [],
      testCase "root ADR 0794 I1: a program that paints without a colour paints in sRGB" $ do
        spaces ["cmyk", "gray"] [DrawPdfOps [box, PdfFill]] @?= [Just (FactText "rgb")]
        spaces ["cmyk", "gray"] [DrawPdfOps [box, PdfStroke]] @?= [Just (FactText "rgb")]
        spaces ["cmyk", "gray"] [DrawPdfOps [PdfFillProcessColor ink, box, PdfFillStroke]] @?= [Just (FactText "rgb")]
        spaces ["cmyk", "gray"] [DrawPdfOps [PdfFillProcessColor ink, PdfStrokeProcessColor ink, box, PdfFillStrokeEvenOdd]] @?= [],
      testCase "root ADR 0794 I1: the colour spaces not allowed are in one G09008, each once" $
        spaces [] [filled ink, filled tint, DrawPdfOps [box, PdfFill, PdfFillColorSpace "DeviceGray", box, PdfFillEvenOdd]]
          @?= [Just (FactText "gray、rgb、cmyk")]
    ]
  where
    names = ["DeviceGray", "DeviceCMYK", "DeviceRGB", "GolemSRGB"]

inkTests :: TestTree
inkTests =
  testGroup
    "G09015"
    [ testCase "root ADR 0794 I2: a swatch of the drawings of 351% is too much, one of 350% is not" $
        found printRules (viewWith [] [] []) {vwFigureSwatches = Map.fromList [("at", (100, 100, 100, 50)), ("over", (100, 100, 100, 51))]}
          @?= [("G09015", "色の総インキ量が多すぎます: over（351%、350% 超）")],
      testCase "root ADR 0794 I2: a swatch of the pages and one of the drawings are each reported once" $
        found printRules (viewWith [] [] []) {vwSwatchesUsed = Map.fromList [("b", (100, 100, 100, 100))], vwFigureSwatches = Map.fromList [("a", (90, 90, 90, 90))]}
          @?= [("G09015", "色の総インキ量が多すぎます: " <> m) | m <- ["a（360%、350% 超）", "b（400%、350% 超）"]],
      testCase "root ADR 0794 I2: G09021 does not name the swatches of the drawings" $
        [diagMessage d | d <- check noneRules {ruCmyPlates = LevelError} (viewWith [Paint 1 "f" PageContent PsDeviceCmyk ["0.9", "0.9", "0.9", "0.9"]] [] []) {vwFigureSwatches = Map.fromList [("a", (90, 90, 90, 90))]}]
          @?= ["C、M、Y の版に出る色があります: DeviceCMYK 0.9 0.9 0.9 0.9（PDF の 1 ページ目）"],
      testCase "root ADR 0794 I2: the colours of the stops of a gradient are those of their swatches" $
        sequence_
          [ map swatchColor (duPaints (drawingUse (Drawing (100, 100) [DrawProcessGradient (Axial (0, 0) (30, 0)) (swatchGradient (zip [0, 1 / 2, 1] stops)) triangle] [])))
              @?= map swatchColor stops
          | stops <-
              [ [ink, Swatch 100 100 100 51, tint],
                [plate, Swatch 100 100 100 51, tint],
                [plate, other, plate],
                [PrintSwatch (0, 0, 0, 100) [] (Overprint False True 1), PrintSwatch (9, 9, 9, 9) [] (Overprint False True 1), PrintSwatch (0, 0, 0, 0) [] (Overprint False True 1)]
              ]
          ],
      testCase "root ADR 0794 I2: swatches are of one colour whatever their overprint, and not when only their alternate colours are the same" $ do
        swatchColor ink @?= swatchColor (PrintSwatch (0, 0, 0, 100) [] (Overprint True True 1))
        assertBool "a plate is not its alternate colour" (swatchColor plate /= swatchColor (let (c, m, y, k) = alternateSwatch plate in Swatch c m y k))
    ]
  where
    other = PrintSwatch (90, 20, 90, 40) [(SpotInk "Leaf" (39321, 0, 58982, 0), 32768), (SpotInk "Moss" (55705, 19660, 62258, 26214), 1)] knockout

lineTests :: TestTree
lineTests =
  testGroup
    "G09018"
    [ testCase "root ADR 0794 I3: a line of 0.1mm is not too thin, one 1sp thinner is" $ do
        let Sp limit = toSp Mm (1 / 10)
        lines' [[figure [ruled (mm (1 / 10))]]] @?= []
        lines' [[figure [ruled (sp (limit % 1))]]] @?= []
        lines' [[figure [ruled (sp ((limit - 1) % 1))]]] @?= [thinMessage "0.10mm" "1"],
      testCase "root ADR 0794 I3: a line of 0.15mm placed at half its size is 0.08mm, at the figure" $ do
        let half = check printRules (onPages [[placedAt (1 / 2) (1 / 2) [ruled (mm (15 / 100))]]])
        [(diagSpan d, diagMessage d, lookup "pdf-pages" (diagFacts d)) | d <- half, diagCode d == DiagnosticCode "G09018"]
          @?= [(figureSpan 10, thinMessage "0.08mm" "1", Just (FactInts [1]))]
        lines' [[figure [ruled (mm (15 / 100))]]] @?= [],
      testCase "root ADR 0794 I3: a figure has one G09018 with its thinnest line, and each figure of a command its own" $ do
        lines' [[figure [ruled (mm (8 / 100)), DrawGroup [1, 0, 0, 1, 5, 5] Nothing [ruled (mm (5 / 100))], ruled 1]]] @?= [thinMessage "0.05mm" "1"]
        let second = (figure [ruled (mm (6 / 100))]) {ivPath = "golem-layout:0-1"}
        lines' [[figure [ruled (mm (5 / 100))], second]]
          @?= [thinMessage "0.05mm" "1", T.replace "0-0" "0-1" (thinMessage "0.06mm" "1")],
      testCase "root ADR 0794 I3: a program strokes with the width and the matrix in force, 1 at first" $ do
        let program ops = lines' [[figure [DrawPdfOps ops]]]
        program [box, PdfStroke] @?= []
        program [PdfConcatMatrix [1 / 20, 0, 0, 1 / 20, 0, 0], box, PdfStroke] @?= [thinMessage "0.02mm" "1"]
        program [PdfLineWidth (mm (5 / 100)), box, PdfFillStroke] @?= [thinMessage "0.05mm" "1"]
        program [PdfLineWidth (mm (5 / 100)), box, PdfFillStrokeEvenOdd] @?= [thinMessage "0.05mm" "1"]
        program [PdfSaveState, PdfConcatMatrix [1 / 20, 0, 0, 1 / 20, 0, 0], PdfLineWidth 1, PdfRestoreState, box, PdfStroke] @?= []
        program [PdfLineWidth 0, box, PdfStroke] @?= [thinMessage "0.00mm" "1"],
      testCase "root ADR 0794 I3: a matrix that shears makes a line as thin as its smallest singular value" $
        -- the smallest singular value of [1 1; 0 1] is (√5 − 1) / 2
        weight 1 1 (Just [1, 1, 0, 1, 0, 0]) (100000 / 65536) @?= Just (Sp 61803),
      testCase "root ADR 0794 I3, I4: the weight is the width at the smallest of the scales, whatever the turn" $
        sequence_
          [ do
              assertEqual (show (k, degrees, sx, sy)) expected (weightIn [k * a | a <- turn degrees])
              assertEqual (show (k, degrees, sx, sy, "groups" :: Text)) expected (weightOf [DrawGroup (turn degrees) Nothing [DrawGroup [k, 0, 0, k, 0, 0] Nothing [ruled width]]])
          | k <- [1 / 2, 1, 2],
            degrees <- [0, 30, 90],
            (sx, sy) <- [(1, 1), (1, 3), (2, 1 / 4)],
            let width = 12344 / 65536
                expected = Just (Sp (round (12344 * k * min sx sy)))
                weightIn matrix = weight sx sy (Just matrix) width
                weightOf items = thinnestLine (const True) (65536 * sx, 65536 * sy) (drawingUse (Drawing (100, 100) items []))
          ],
      testCase "root ADR 0794 I4: a figure turned onto its page, with a rectangle that is not square, is as thin as before" $ do
        let items = [ruled (mm (5 / 100))]
            wide = Rect 0 0 (toSp Pt 200) (toSp Pt 100)
            high = Rect 0 0 (toSp Pt 100) (toSp Pt 200)
            drawing = SvgFigure (Drawing (200, 100) items [])
            level = ImageView wide drawing (figureSpan 10) "golem-layout:0-0" False wide [] wide
        lines' [[level]] @?= [thinMessage "0.05mm" "1"]
        lines' [[level {ivRect = high, ivPlaced = high, ivTurned = True}]] @?= lines' [[level]]
        lines' [[figure [DrawGroup (turn 30) Nothing [ruled (mm (15 / 100))]]]] @?= [],
      testCase "root ADR 0794 I4: the parts of a figure cut by a column or a page have one G09018, of the figure whole" $ do
        let whole = figure [ruled (mm (5 / 100))]
            Rect x y w h = ivPlaced whole
            part = whole {ivRect = Rect x y w (Sp (unSp h `div` 2))}
        lines' [[part, part]] @?= lines' [[whole]]
        lines' [[part], [part]] @?= [thinMessage "0.05mm" "1、2"],
      testCase "root ADR 0794 I3: the severity and the threshold are those of [stroke-weight]" $ do
        let v = onPages [[figure [ruled (mm (5 / 100))]]]
        [diagSeverity d | d <- check noneRules {ruStrokeWeight = LevelError, ruStrokeMin = toSp Mm (6 / 100)} v] @?= [Error]
        found noneRules {ruStrokeWeight = LevelError, ruStrokeMin = toSp Mm (4 / 100)} v @?= []
        found printRules {ruStrokeWeight = LevelOff} v @?= []
    ]
  where
    -- the weight of a line of a width in a group of a matrix, placed at these scales
    weight sx sy matrix width =
      thinnestLine (const True) (65536 * sx, 65536 * sy) (drawingUse (Drawing (100, 100) [maybe id (\m item -> DrawGroup m Nothing [item]) matrix (ruled width)] []))

unusedTests :: TestTree
unusedTests =
  testCase "root ADR 0794 I5: a colour and a line width set and not painted with change nothing" $
    sequence_
      [ assertEqual (show unused) (results ops) (results (unused <> ops))
      | ops <- [[], painting],
        unused <-
          [ [PdfSaveState, PdfFillColorSpace "DeviceRGB", PdfStrokeColorSpace "DeviceRGB", PdfLineWidth (1 / 100), PdfRestoreState],
            [PdfFillProcessColor (Swatch 100 100 100 100), PdfStrokeProcessColor (Swatch 100 100 100 100), PdfLineWidth (1 / 100)],
            [PdfLineWidth (1 / 100), PdfStrokeColorSpace "DeviceRGB", box, PdfEndPath, box, PdfClip]
          ]
      ]
  where
    painting = [PdfFillProcessColor plate, PdfStrokeProcessColor tint, PdfLineWidth (mm (5 / 100)), box, PdfFillStroke]
    results ops =
      let items = [DrawPdfOps ops]
          use = drawingUse (Drawing (100, 100) items [])
       in (found printRules {ruColorSpacesAllowed = []} (onPages [[figure items]]), nub (duSpaces use), duPaints use)

otherFigureTests :: TestTree
otherFigureTests =
  testGroup
    "the other figures"
    [ testCase "root ADR 0794 I6: an SVG is rgb, and its lines are not checked" $ do
        let iv = figure [ruled (mm (5 / 100))]
            svg = iv {ivContent = SvgFigure (Drawing (100, 100) [ruled (mm (5 / 100))] [1, 0, 0, 1, 0, 0]), ivPath = "a.svg"}
        found printRules (onPages [[svg]]) @?= [("G09008", "この設定では使えない色空間の図版です: a.svg（rgb）。Golem は画像の色を変換しないので、CMYK に変換した画像に替えます")],
      testCase "root ADR 0794 I6: the rules of the pages are reported first, as before" $ do
        let v = onPages [[figure [ruled (mm (5 / 100))]]]
            rule = RuleView "表の罫線" (toSp Mm (6 / 100)) (Rect 0 0 (Sp 1000) (Sp 1000)) RuleInPage []
            withRule = v {vwPages = [p {pvRules = [rule | pvIndex p == 2]} | p <- vwPages v]}
        [m | ("G09018", m) <- found printRules withRule] @?= ["線が細すぎます: 表の罫線（0.06mm、0.10mm 未満、PDF の 2 ページ目）", thinMessage "0.05mm" "1"]
    ]
