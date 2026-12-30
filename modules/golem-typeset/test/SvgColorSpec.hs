module SvgColorSpec (svgColorTests) where

import Data.ByteString qualified as BS
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Color qualified as Color
import Golem.Pdf qualified as P
import Golem.Pdf.Object qualified as O
import Golem.Svg qualified as S
import Golem.Typeset.FigureColor (analyzeRaster)
import Golem.Typeset.PdfColor (recolorImportedPage)
import Golem.Typeset.Svg (drawingImportedPage, drawingSvg, recolorFigure, svgDrawing)
import Test.Tasty
import Test.Tasty.HUnit

svgColorTests :: TestTree
svgColorTests =
  testGroup
    "root ADR 0386 figure colours"
    [ testCase "root ADR 0386 I1: one SVG colour changes independently" $
        recolorFigure (0, 100, 100, 0) (P.SvgFigure (drawing [black])) @?= P.SvgFigure (drawing [(255, 0, 0)]),
      testCase "root ADR 0386 I1: grouped strokes keep their geometry and line style" $ do
        let stroke = P.PathStroke (rgb black) 2 P.RoundCap P.BevelJoin 4 [1, 2] 1
            drawing' color = P.Drawing (10, 10) [P.DrawGroup [1, 0, 0, 1, 2, 3] (Just (0, 0, 8, 8)) [P.DrawPath (P.PathPaint Nothing P.NonZero (Just stroke {P.psColor = rgb color})) [P.SegMove (0, 0), P.SegLine (10, 10)]]] [1, 0, 0, 1, 0, 0]
        recolorFigure (0, 100, 100, 0) (P.SvgFigure (drawing' black)) @?= P.SvgFigure (drawing' (255, 0, 0)),
      testCase "root ADR 0403 I1: SVG white gray and black preserve their tone" $
        recolorFigure (0, 100, 100, 0) (P.SvgFigure (drawing [(255, 255, 255), (128, 128, 128), black])) @?= P.SvgFigure (drawing [(255, 255, 255), (255, 128, 128), (255, 0, 0)]),
      testCase "root ADR 0403 I1: SVG PDF paint uses direct CMYK and keeps the geometry" $ do
        let original = drawingImportedPage (drawing [(255, 255, 255), (128, 128, 128), black])
            swatch = (0, 100, 100, 0)
        case recolorImportedPage swatch (analyzeRaster swatch) original of
          Right (Just converted) -> do
            assertBool "white" ("0 0 0 0 k" `BS.isInfixOf` P.ipContent converted)
            assertBool "black" ("0 1 1 0 k" `BS.isInfixOf` P.ipContent converted)
            P.ipBox converted @?= P.ipBox original
            P.ipSize converted @?= P.ipSize original
          other -> assertFailure (show other),
      testCase "root ADR 0403 I1: SVG gray avoids double rounding before CMYK conversion" $ do
        let original = drawingImportedPage (drawing [(7, 7, 7)])
            swatch = (0, 2, 0, 0)
        case recolorImportedPage swatch (analyzeRaster swatch) original of
          Right (Just converted) -> assertBool "2 percent magenta times 248/255 rounds to 0.01945098" ("0 0.01945098 0 0 k" `BS.isInfixOf` P.ipContent converted)
          other -> assertFailure (show other),
      testCase "root ADR 0403 I2: SVG without recolouring retains its original precision" $ do
        let original = drawing [(7, 7, 7)]
        assertBool "ordinary RGB remains four digits" ("0.0275 0.0275 0.0275 sc" `BS.isInfixOf` P.drawingContent original)
        assertBool "conversion keeps twelve digits before CMYK" ("0.027450980392" `BS.isInfixOf` P.drawingContentForRecoloring original),
      testCase "root ADR 0386 I1: normalized SVG retains its geometry and paint" $ do
        let d = drawing [(30, 60, 90)]
        case S.readSvg (TE.encodeUtf8 (drawingSvg d)) of
          Left problem -> assertFailure (show problem)
          Right svg -> svgDrawing svg @?= d,
      testCase "root ADR 0386 I1: raster image bytes are unchanged" $ do
        let figure = P.RasterFigure (P.ImageData 1 1 8 P.CsRgb Nothing "RGB" False False Nothing)
        recolorFigure (0, 100, 100, 0) figure @?= figure,
      testCase "root ADR 0386 I1: imported PDF page is unchanged" $ do
        let figure = P.VectorFigure (P.ImportedPage "hash" 1 (0, 0, 10, 10) 0 (10, 10) (O.ODict []) Nothing "content" [] [] 0 Nothing)
        recolorFigure (0, 100, 100, 0) figure @?= figure,
      testCase "root ADR 0386 I1: multiple SVG colours are unchanged" $ do
        let figure = P.SvgFigure (drawing [black, (255, 0, 0)])
        recolorFigure (0, 100, 100, 0) figure @?= figure,
      -- the bytes below were written by the code before root ADR 0496
      testCase "root ADR 0496 I3: an SVG figure with every fill rule, cap and join writes the bytes of before" $ do
        let d = svgDrawing (readOrFail paints)
        P.drawingContent d @?= "1 0 0 -1 0 10 cm\n/GolemSRGB cs /GolemSRGB CS\nq\n1 0 0 sc\n0 0 1 SC 0.5 w 1 J 2 j 4 M [] 0 d\n0 0 m\n5 0 l\n5 5 l\nh\nB*\nQ\nq\n0 0.502 0 SC 1 w 2 J 1 j 4 M [1 2] 0 d\n1 1 m\n2 2 l\nS\nQ\nq\n1 0.102 0 sc\n1 1 m\n4 1 l\n4 4 l\n1 4 l\nh\nf\nQ\nq\n0.6667 0.7333 0.8 sc\n0 0 0 SC 1 w 0 J 0 j 4 M [] 0 d\n0 0 m\n1 1 l\nB\nQ\n"
        P.drawingContentForRecoloring d @?= "1 0 0 -1 0 10 cm\n/GolemSRGB cs /GolemSRGB CS\nq\n1 0 0 sc\n0 0 1 SC 0.5 w 1 J 2 j 4 M [] 0 d\n0 0 m\n5 0 l\n5 5 l\nh\nB*\nQ\nq\n0 0.501960784314 0 SC 1 w 2 J 1 j 4 M [1 2] 0 d\n1 1 m\n2 2 l\nS\nQ\nq\n1 0.101960784314 0 sc\n1 1 m\n4 1 l\n4 4 l\n1 4 l\nh\nf\nQ\nq\n0.666666666667 0.733333333333 0.8 sc\n0 0 0 SC 1 w 0 J 0 j 4 M [] 0 d\n0 0 m\n1 1 l\nB\nQ\n",
      testCase "root ADR 0496 I3: the normalized SVG of a figure is the text of before" $
        drawingSvg (svgDrawing (readOrFail paints))
          @?= "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"20\" height=\"10\" viewBox=\"0 0 20 10\"><path d=\"M 0 0 L 5 0 L 5 5 Z\" fill=\"rgb(255,0,0)\" fill-rule=\"evenodd\" stroke=\"rgb(0,0,255)\" stroke-width=\"0.5\" stroke-linecap=\"round\" stroke-linejoin=\"bevel\" stroke-miterlimit=\"4\" stroke-dasharray=\"none\" stroke-dashoffset=\"0\"/><path d=\"M 1 1 L 2 2\" fill=\"none\" fill-rule=\"nonzero\" stroke=\"rgb(0,128,0)\" stroke-width=\"1\" stroke-linecap=\"square\" stroke-linejoin=\"round\" stroke-miterlimit=\"4\" stroke-dasharray=\"1 2\" stroke-dashoffset=\"0\"/><path d=\"M 1 1 L 4 1 L 4 4 L 1 4 Z\" fill=\"rgb(255,26,0)\" fill-rule=\"nonzero\" stroke=\"none\"/><path d=\"M 0 0 L 1 1\" fill=\"rgb(170,187,204)\" fill-rule=\"nonzero\" stroke=\"rgb(0,0,0)\" stroke-width=\"1\" stroke-linecap=\"butt\" stroke-linejoin=\"miter\" stroke-miterlimit=\"4\" stroke-dasharray=\"none\" stroke-dashoffset=\"0\"/></svg>",
      testCase "root ADR 0496 I3: a recoloured SVG figure writes the bytes of before" $
        case recolorFigure (0, 100, 100, 0) (P.SvgFigure (svgDrawing (readOrFail grays))) of
          P.SvgFigure d -> do
            P.drawingContent d @?= "1 0 0 -1 0 10 cm\n/GolemSRGB cs /GolemSRGB CS\nq\n1 0.502 0.502 sc\n1 0.0275 0.0275 SC 1 w 1 J 0 j 4 M [] 0 d\n0 0 m\n5 0 l\n5 5 l\nh\nB\nQ\nq\n1 1 1 sc\n1 1 m\n2 2 l\nf*\nQ\n"
            P.drawingContentForRecoloring d @?= "1 0 0 -1 0 10 cm\n/GolemSRGB cs /GolemSRGB CS\nq\n1 0.501960784314 0.501960784314 sc\n1 0.027450980392 0.027450980392 SC 1 w 1 J 0 j 4 M [] 0 d\n0 0 m\n5 0 l\n5 5 l\nh\nB\nQ\nq\n1 1 1 sc\n1 1 m\n2 2 l\nf*\nQ\n"
          other -> assertFailure (show other),
      testGroup
        "root ADR 0496 I4: the fill rules, caps and joins of an SVG figure write the operators and numbers of before"
        ( [ testCase ("root ADR 0496 I4: fill-rule " <> rule <> (if stroked then " with a stroke" else "") <> " paints with " <> show op) $
              let content = P.drawingContent (svgDrawing (readOrFail (svgOf ("<path d=\"M0 0 L1 1\" fill-rule=\"" <> TE.encodeUtf8 (T.pack rule) <> "\"" <> (if stroked then " stroke=\"#000\"" else "") <> "/>"))))
               in assertBool (show content) (("1 1 l\n" <> op <> "\nQ\n") `BS.isSuffixOf` content)
          | (rule, stroked, op) <- [("nonzero", False, "f"), ("evenodd", False, "f*"), ("nonzero", True, "B"), ("evenodd", True, "B*")]
          ]
            <> [ testCase ("root ADR 0496 I4: stroke-linecap " <> cap <> " and stroke-linejoin " <> join <> " write " <> show expected) $
                   let content = P.drawingContent (svgDrawing (readOrFail (svgOf ("<path d=\"M0 0 L1 1\" fill=\"none\" stroke=\"#000\" stroke-linecap=\"" <> TE.encodeUtf8 (T.pack cap) <> "\" stroke-linejoin=\"" <> TE.encodeUtf8 (T.pack join) <> "\"/>"))))
                    in assertBool (show content) (expected `BS.isInfixOf` content)
               | (cap, capNumber) <- [("butt", "0"), ("round", "1"), ("square", "2")],
                 (join, joinNumber) <- [("miter", "0"), ("round", "1"), ("bevel", "2")],
                 let expected = " w " <> capNumber <> " J " <> joinNumber <> " j "
               ]
        )
    ]
  where
    svgOf body = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\">" <> body <> "</svg>"
    readOrFail bytes = either (error . show) id (S.readSvg bytes)
    paints = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"20\" height=\"10\" viewBox=\"0 0 20 10\"><path d=\"M0 0 L5 0 L5 5 Z\" fill=\"#ff0000\" fill-rule=\"evenodd\" stroke=\"rgb(0,0,255)\" stroke-width=\"0.5\" stroke-linecap=\"round\" stroke-linejoin=\"bevel\"/><path d=\"M1 1 L2 2\" fill=\"none\" stroke=\"green\" stroke-linecap=\"square\" stroke-linejoin=\"round\" stroke-dasharray=\"1 2\"/><rect x=\"1\" y=\"1\" width=\"3\" height=\"3\" fill=\"rgb(300,10%,0)\"/><path d=\"M0 0 L1 1\" fill=\"#abc\" stroke=\"#000\"/></svg>"
    grays = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><path d=\"M0 0 L5 0 L5 5 Z\" fill=\"#808080\" stroke=\"#070707\" stroke-linecap=\"round\"/><path d=\"M1 1 L2 2\" fill=\"white\" fill-rule=\"evenodd\"/></svg>"
    rgb (r, g, b) = Color.rgb8Clamped r g b
    black = (0, 0, 0)
    drawing colors = P.Drawing (10, 10) [P.DrawPath (P.PathPaint (Just (rgb color)) P.NonZero Nothing) [P.SegMove (0, 0), P.SegLine (10, 10)] | color <- colors] [1, 0, 0, 1, 0, 0]
