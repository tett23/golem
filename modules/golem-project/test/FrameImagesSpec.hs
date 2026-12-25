-- | The image of a frame of style.toml and its fitting (root ADR 0527), and its markup (root ADR 0809).
module FrameImagesSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (FitAnchor (..), FrameDef (..), FrameFit (..), FrameMarkup (..), MasterDef (..), MasterPlace (..), RunningHeadDef (..), Style (..))
import Golem.Syntax
import Support (offsetOf)
import Test.Tasty
import Test.Tasty.HUnit

-- | A4 horizontal, 30 characters of 10pt and 30 lines of 16pt, with the style keys after it.
horizontal :: Text -> Text
horizontal = ("[page]\nsize = \"A4\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", gutter = \"25mm\" }\n" <>)

errors :: Text -> [(DiagnosticCode, Int)]
errors src = either (map (\d -> (diagCode d, spanStart (diagSpan d)))) (const []) (parseStyle (FileId 0) src)

codes :: Text -> [DiagnosticCode]
codes = map fst . errors

framesOf :: Text -> Map.Map Text FrameDef
framesOf src = either (error . show) stFrames (parseStyle (FileId 0) src)

-- | The frame x of the measure of the type area, with more keys.
frameX :: Text -> Text
frameX more = "[frames.x]\nx = \"20mm\"\ny = \"40mm\"\nwidth = \"300pt\"\nheight = \"474pt\"\n" <> more

tests :: TestTree
tests =
  testGroup
    "the images of the frames of style.toml (root ADR 0527)"
    [ testCase "root ADR 0527: a frame reads image, alt, fit and fit-anchor; fit is none and fit-anchor center by default" $ do
        let fs = framesOf (horizontal (frameX "image = \"images/photo.jpg\"\nalt = \"写真\"\nfit = \"fill-proportionally\"\nfit-anchor = \"bottom-right\"\n" <> "[frames.y]\nx = \"0mm\"\ny = \"0mm\"\nwidth = \"10mm\"\nheight = \"10mm\"\n"))
        fmap (\f -> (frImage f, frAlt f, frFit f, frFitAnchor f)) (Map.lookup "x" fs) @?= Just (Just "images/photo.jpg", Just "写真", FitFillProportionally, AnchorBottomRight)
        fmap (\f -> (frImage f, frAlt f, frFit f, frFitAnchor f)) (Map.lookup "y" fs) @?= Just (Nothing, Nothing, FitNone, AnchorCenter),
      testCase "root ADR 0527: each value of fit and fit-anchor reads" $ do
        forM_ (zip ["none", "fill-proportionally", "fit-proportionally", "fit-content", "center"] [FitNone, FitFillProportionally, FitProportionally, FitContent, FitCenter]) $ \(t, v) ->
          fmap frFit (Map.lookup "x" (framesOf (horizontal (frameX ("fit = \"" <> t <> "\"\n"))))) @?= Just v
        forM_
          ( zip
              ["top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"]
              [AnchorTopLeft, AnchorTop, AnchorTopRight, AnchorLeft, AnchorCenter, AnchorRight, AnchorBottomLeft, AnchorBottom, AnchorBottomRight]
          )
          $ \(t, v) -> fmap frFitAnchor (Map.lookup "x" (framesOf (horizontal (frameX ("fit-anchor = \"" <> t <> "\"\n"))))) @?= Just v,
      testCase "root ADR 0527, root ADR 0547 I2, I3: a wrong word of fit or fit-anchor is G03006 at the value, one that is no string G03142" $
        forM_ [("fit = \"stretch\"\n", "\"stretch\"", "G03006"), ("fit-anchor = \"middle\"\n", "\"middle\"", "G03006"), ("fit = 1\n", "1\n", "G03142")] $ \(keys, at, code) -> do
          let src = horizontal (frameX keys)
          errors src @?= [(DiagnosticCode code, offsetOf src at)],
      testCase "root ADR 0527 I9: a frame with both text and image is G03315 once, at image" $ do
        let src = horizontal (frameX "text = \"文\"\nimage = \"a.png\"\n")
        errors src @?= [(DiagnosticCode "G03315", offsetOf src "\"a.png\"")],
      testCase "root ADR 0527 I9: two frames with both text and image are G03315 once each" $
        codes (horizontal (frameX "text = \"文\"\nimage = \"a.png\"\n" <> "[frames.y]\nx = \"0mm\"\ny = \"0mm\"\nwidth = \"10mm\"\nheight = \"10mm\"\ntext = \"文\"\nimage = \"b.png\"\n")) @?= replicate 2 (DiagnosticCode "G03315"),
      testCase "root ADR 0530 I7, root ADR 0527: a master frame with image is G03322 alone" $
        codes (horizontal (frameX "image = \"a.png\"\n" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [DiagnosticCode "G03322"],
      testCase "root ADR 0809: markup is one text for both pages, or even and odd" $ do
        let markupOf t = Map.lookup "x" (framesOf (horizontal (frameX ("markup = " <> t <> "\n")))) >>= frMarkup
        markupOf "\"[folio]\"" @?= Just (FrameMarkup {fmOdd = "[folio]", fmEven = "[folio]"})
        markupOf "{ even = \"左\", odd = \"右\" }" @?= Just (FrameMarkup {fmOdd = "右", fmEven = "左"}),
      testCase "root ADR 0809: markup of one side alone, of another key or of another type is an error" $
        forM_ ["{ even = \"左\" }", "{ odd = \"右\" }", "{ even = \"左\", odd = \"右\", both = \"両\" }", "1", "[\"a\"]"] $ \t ->
          assertBool (show t) (not (null (codes (horizontal (frameX ("markup = " <> t <> "\n")))))),
      testCase "root ADR 0809: markup with text or image is G03436 once, at markup" $ do
        let both keys = horizontal (frameX ("markup = \"[folio]\"\n" <> keys))
        forM_ ["text = \"文\"\n", "image = \"a.png\"\n"] $ \keys ->
          errors (both keys) @?= [(DiagnosticCode "G03436", offsetOf (both keys) "\"[folio]\"")]
        codes (both "text = \"文\"\nimage = \"a.png\"\n") @?= [DiagnosticCode "G03315", DiagnosticCode "G03436"],
      testCase "root ADR 0809: a master frame with markup is G03322 alone" $
        codes (horizontal (frameX "markup = \"題\"\n" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [DiagnosticCode "G03322"],
      testCase "root ADR 0809: the position of a folio and a running head may be frame, in both layouts of the pages" $
        forM_ [("", "gutter"), ("layout = \"single\"\n", "left")] $ \(layout, side) -> do
          let style = parseStyle (FileId 0) ("[page]\nsize = \"A4\"\nwriting-mode = \"horizontal\"\n" <> layout <> "[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", " <> side <> " = \"25mm\" }\n[masters.a]\nfolio = { position = \"frame\", format = \"{n}\" }\nrunning-head = { position = \"frame\", content = \"title\" }\n")
          case style of
            Left ds -> assertFailure (show ds)
            Right s -> fmap (\md -> (fst <$> mdFolio md, rhPosition <$> mdRunningHead md)) (Map.lookup "a" (stMasters s)) @?= Just (Just PlaceInFrame, Just PlaceInFrame)
    ]
