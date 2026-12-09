{- | G09107 to G09109 (root ADR 0644): the images a page paints itself, the
RGB colours of the pages and what is transparent, on hand-made views.
-}
module PageColourSpec (tests) where

import Data.Text (Text)
import Golem.Pdf (PageImage (..), Paint (..), PaintSource (..), PaintSpace (..), Transparency (..), TransparencyKind (..))
import Golem.Preflight
import Golem.Preflight.Rules
import Golem.Preflight.View
import Golem.Syntax
import PlatesSpec (viewWith)
import Test.Tasty
import Test.Tasty.HUnit

only :: Text -> [Diagnostic] -> [Diagnostic]
only c = filter ((== DiagnosticCode c) . diagCode)

image :: Int -> PaintSource -> Text -> PaintSpace -> PageImage
image = PageImage

withImages :: [PageImage] -> View
withImages is = (viewWith [] [] []) {vwPageImages = is}

severities :: Text -> Rules -> View -> [(Severity, Text)]
severities c r v = [(diagSeverity d, diagMessage d) | d <- only c (check r v)]

tests :: TestTree
tests =
  testGroup
    "G09107 to G09109 (root ADR 0644)"
    [ testCase "root ADR 0644: page-image-color-space and page-rgb-paint are warnings in print and off in basic, transparency off in both" $
        [(ruPageImageColorSpace r, ruPageRgbPaint r, ruTransparency r) | r <- [basicRules, printRules, noneRules]]
          @?= [(LevelOff, LevelOff, LevelOff), (LevelWarning, LevelWarning, LevelOff), (LevelOff, LevelOff, LevelOff)],
      testCase "root ADR 0644: the three tables are read with severity alone, and are in the schema" $ do
        parseRules (FileId 0) "based-on = \"none\"\n[page-image-color-space]\nseverity = \"error\"\n[page-rgb-paint]\nseverity = \"warning\"\n[transparency]\nseverity = \"error\"\n"
          @?= Right noneRules {ruPageImageColorSpace = LevelError, ruPageRgbPaint = LevelWarning, ruTransparency = LevelError}
        [k | NTable kvs <- [rulesSchema], (k, NTable [("severity", _)]) <- kvs, k `elem` ["page-image-color-space", "page-rgb-paint", "transparency"]]
          @?= ["page-image-color-space", "page-rgb-paint", "transparency"],
      testCase "root ADR 0644 I7: under print an sRGB image of a page is one G09107 warning with its pages" $
        severities "G09107" printRules (withImages [image 1 PageContent "Im2" (PsIccBased 3), image 3 PageContent "Im3" (PsIccBased 3), image 2 PageContent "Im4" PsDeviceCmyk])
          @?= [(Warning, "この設定では使えない色空間の画像がページにあります: rgb（PDF の 1、3 ページ目）")],
      testCase "root ADR 0644 I7: an image allowed, an image inside a figure and basic give no G09107" $ do
        severities "G09107" printRules (withImages [image 1 PageContent "Im1" PsDeviceCmyk, image 1 PageContent "Im2" (PsIccBased 1)]) @?= []
        severities "G09107" printRules (withImages [image 1 (FormXObject ["Fm1"]) "Im1" PsDeviceRgb]) @?= []
        severities "G09107" basicRules (withImages [image 1 PageContent "Im1" PsDeviceRgb]) @?= [],
      testCase "root ADR 0644 I7: the allowed of image-color-space decides G09107, an Indexed image by its base" $ do
        let rgbToo = printRules {ruColorSpacesAllowed = ["cmyk", "gray", "rgb"]}
        severities "G09107" rgbToo (withImages [image 1 PageContent "Im1" PsDeviceRgb]) @?= []
        map diagFacts (only "G09107" (check printRules (withImages [image 2 PageContent "Im1" PsLab])))
          @?= [[("color-space", FactText "lab"), ("pdf-pages", FactInts [2])]],
      testCase "root ADR 0644: RGB fills and strokes of the pages are G09108 by colour space, not those of the figures" $ do
        let paint page src sp = Paint page "f" src sp []
            v =
              viewWith
                [ paint 1 PageContent PsDeviceRgb,
                  paint 2 PageContent (PsIccBased 3),
                  paint 2 PageContent PsDeviceRgb,
                  paint 3 (FormXObject ["Fm1"]) PsDeviceRgb,
                  paint 3 PageContent PsDeviceCmyk,
                  paint 3 PageContent (PsIccBased 4)
                ]
                []
                []
        severities "G09108" printRules v
          @?= [(Warning, "ページに RGB の色があります: DeviceRGB（PDF の 1、2 ページ目）"), (Warning, "ページに RGB の色があります: ICCBased（PDF の 2 ページ目）")]
        severities "G09108" basicRules v @?= [],
      testCase "root ADR 0644: G09109 reports each kind of transparency once with its pages, when it is on" $ do
        let v =
              (viewWith [] [] [])
                { vwTransparencies =
                    [ Transparency 1 PageContent (SoftMaskImage "Im1"),
                      Transparency 2 PageContent (SoftMaskImage "Im2"),
                      Transparency 2 (FormXObject ["Fm1"]) (ConstantAlpha "GS1" "ca" (1 / 2)),
                      Transparency 3 PageContent (BlendMode "GS2" "Multiply")
                    ]
                }
            on' = printRules {ruTransparency = LevelError}
        severities "G09109" on' v
          @?= [ (Error, "透明を使っています: 画像の soft mask（PDF の 1、2 ページ目）"),
                (Error, "透明を使っています: ca が 1 未満（PDF の 2 ページ目）"),
                (Error, "透明を使っています: 描画モード Multiply（PDF の 3 ページ目）")
              ]
        severities "G09109" printRules v @?= []
        severities "G09109" basicRules v @?= []
    ]
