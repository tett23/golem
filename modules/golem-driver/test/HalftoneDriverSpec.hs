module HalftoneDriverSpec (halftoneDriverTests) where

import Codec.Picture qualified as Image
import Codec.Picture.Jpg qualified as Jpeg
import Data.Bits (shiftR, xor)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, sort)
import Data.Text (Text)
import Golem.Driver (BuildOptions (optTargets), Target (..))
import Golem.Pdf.Import (ImportedPage (ipObjects), ObjNum, decodeImportedStream, importPage)
import Golem.Pdf.Object (ObjOf (..))
import Golem.Syntax
import Support (Notified (..), buildNotified, codesOf, fakeFontFiles, horizontalStyle, miniManifest, withBodyFont)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

halftoneDriverTests :: TestTree
halftoneDriverTests =
  testGroup
    "print halftones in the driver"
    [ testCase "root ADR 0574 I1: the same JPEG can be used at several sizes and phases or unconverted" $ do
        let src = figure "width=36pt halftone=press" <> figure "width=36pt halftone=offset" <> figure "width=12pt halftone=press" <> figure "width=36pt"
            second = preset "offset" "0.48pt"
        result <- buildHalftone TargetPdf src second [("sample.jpg", sample)]
        let notices = [d | d <- nDiagnostics result, diagCode d == DiagnosticCode "G07153"]
        sort [name | d <- notices, Just (FactText name) <- [lookup "halftone" (diagFacts d)]] @?= ["offset", "press"]
        length notices @?= 2
        images <- imagesOf result
        sort [w | (d, _) <- images, Just (OInt w) <- [lookup "Width" d]] @?= [24, 50, 150, 150]
        samples <- traverse (uncurry decodeSamples) [(d, b) | (d, b) <- images, lookup "Width" d == Just (OInt 150)]
        case samples of
          [x, y] -> assertBool "same-size grids use independent image streams" (x /= y)
          _ -> assertFailure "expected two screened images at 36pt",
      testCase "root ADR 0574 I2: a CMYK JPEG profile must match the print output intent" $ do
        profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
        let src = figure "width=12pt halftone=press"
            style = "\n[color]\nintent = \"press.icc\"\n"
            buildWith embedded = buildHalftone TargetPdf src style [("sample.jpg", withProfile embedded sample), ("press.icc", profile)]
        mismatch <- buildWith (BS.init profile <> BS.singleton (BS.last profile `xor` 1))
        codesOf (nDiagnostics mismatch) @?= ["G07154"]
        nOutputs mismatch @?= []
        matched <- buildWith profile
        images <- imagesOf matched
        [lookup "ColorSpace" d | (d, _) <- images] @?= [Just (OName "DeviceCMYK")],
      testCase "root ADR 0574 I2: even a rectangular image frame uses clipping and is refused for print" $ do
        let src = "@frame photo\n  @figure sample.jpg alt=photo halftone=press\n\nText.\n"
            style = BC.unlines ["[frames.photo]", "x = \"20pt\"", "y = \"20pt\"", "width = \"36pt\"", "height = \"36pt\"", "fit = \"fit-content\""]
        result <- buildHalftone TargetPdf src style [("sample.jpg", sample)]
        codesOf (nDiagnostics result) @?= ["G07154"]
        nOutputs result @?= [],
      testCase "root ADR 0574 I2: the PNG header limit is checked before the sample payload" $ do
        let src = "@nonumber\n@figure sample.png alt=photo halftone=press\n\nText.\n"
            buildWith width = buildHalftone TargetPdf src "" [("sample.png", pngWithoutSamples width)]
        -- At the limit the missing payload is reached. Above it the header diagnostic takes priority.
        at <- buildWith 4096
        codesOf (nDiagnostics at) @?= ["G08010"]
        nOutputs at @?= []
        above <- buildWith 4097
        codesOf (nDiagnostics above) @?= ["G07154"]
        nOutputs above @?= [],
      testCase "root ADR 0574 I2: PDF for the screen still embeds the original JPEG" $ do
        result <- buildHalftone TargetPdfScreen (figure "width=12pt halftone=press") "" [("sample.jpg", sample)]
        [code | code <- codesOf (nDiagnostics result), code `elem` ["G07151", "G07153"]] @?= []
        images <- imagesOf result
        [lookup "Width" d | (d, _) <- images] @?= [Just (OInt 24)]
    ]

figure :: ByteString -> ByteString
figure args = "@nonumber\n@figure sample.jpg alt=\"test image\" " <> args <> "\n\n"

sample :: ByteString
sample = BS.toStrict (Jpeg.encodeDirectJpegAtQualityWithMetadata 100 mempty (Image.generateImage (\_ _ -> Image.PixelCMYK8 128 128 0 0) 24 8))

preset :: ByteString -> ByteString -> ByteString
preset name x =
  BC.unlines
    [ "",
      "[halftones." <> name <> "]",
      "dpi = 300",
      "c = { lpi = 29, angle = 0, origin = [\"" <> x <> "\", \"0pt\"] }",
      "m = { lpi = 37, angle = 0 }",
      "y = { lpi = 29, angle = 0 }",
      "k = { lpi = 29, angle = 0 }"
    ]

buildHalftone :: Target -> ByteString -> ByteString -> [(FilePath, ByteString)] -> IO Notified
buildHalftone target src extra assets =
  buildNotified
    ( [ ("manifest.toml", miniManifest <> "\n[targets.pdf-screen]\n"),
        ("style.toml", withBodyFont (horizontalStyle <> preset "press" "0pt" <> extra)),
        ("a.gm", src)
      ]
        <> assets
        <> fakeFontFiles
    )
    (\o -> o {optTargets = Just [target]})

withProfile :: ByteString -> ByteString -> ByteString
withProfile profile image =
  BS.take 2 image
    <> BS.pack [0xff, 0xe2, fromIntegral (size `shiftR` 8), fromIntegral size]
    <> "ICC_PROFILE\0\1\1"
    <> profile
    <> BS.drop 2 image
  where
    size = BS.length profile + 16

pngWithoutSamples :: Integer -> ByteString
pngWithoutSamples width =
  BL.toStrict . B.toLazyByteString $
    B.byteString (BS.pack [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10])
      <> B.word32BE 13
      <> "IHDR"
      <> B.word32BE (fromInteger width)
      <> B.word32BE 4096
      <> B.byteString (BS.pack [8, 0, 0, 0, 0])
      <> B.word32BE 0
      <> B.word32BE 0
      <> "IEND"
      <> B.word32BE 0

imagesOf :: Notified -> IO [([(Text, ObjOf ObjNum)], ByteString)]
imagesOf result = do
  assertBool (show (nDiagnostics result)) (not (hasErrors (nDiagnostics result)))
  pdf <- case [bytes | (path, bytes) <- nOutputs result, ".pdf" `isSuffixOf` path] of
    [one] -> pure one
    _ -> assertFailure "expected one PDF"
  page <- either (assertFailure . show) pure (importPage 1 pdf)
  pure [(d, b) | (_, OStream d b) <- ipObjects page, lookup "Subtype" d == Just (OName "Image"), lookup "ColorSpace" d == Just (OName "DeviceCMYK")]

decodeSamples :: [(Text, ObjOf ObjNum)] -> ByteString -> IO ByteString
decodeSamples dict bytes = fst <$> either (assertFailure . show) pure (decodeImportedStream (4 * 150 * 50) dict bytes)
