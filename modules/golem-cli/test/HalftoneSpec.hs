{-# LANGUAGE OverloadedStrings #-}

module HalftoneSpec (halftoneTests) where

import Data.Aeson (eitherDecodeStrict, withObject, (.:), (.:?))
import Data.Aeson.Types (parseEither)
import Data.Bits (shiftR, xor)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf, sort)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Pdf.Import (ImportedPage (ipObjects), ObjNum, decodeImportedStream, importPage)
import Golem.Pdf.Object (ObjOf (..))
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (copyFile, createDirectory, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (cwd), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

halftoneTests :: TestTree
halftoneTests =
  testGroup
    "print halftones"
    [ testCase "root ADR 0574 I1, I2, A1: shifting C moves only C in a DeviceCMYK stream" $
        withProject $ \root -> do
          (base, diagnostics) <- buildPdf root "0pt"
          (shifted, _) <- buildPdf root "0.18pt"
          map (plate base) [1, 2, 3] @?= map (plate shifted) [1, 2, 3]
          assertBool "the cyan lattice moved" (plate base 0 /= plate shifted 0)
          assertBool "each output sample is binary" (BS.all (\v -> v == 0 || v == 255) base)
          BS.take 4 base @?= BS.replicate 4 0
          BS.take 4 (BS.drop (1079 * 4) base) @?= BS.replicate 4 255
          [ppi | ("G07151", Just ppi, _) <- diagnostics] @?= [19],
      testCase "root ADR 0574 I3, I4, I5, A2: a moiré notice leaves the print PDF available" $
        withProject $ \root -> do
          (base, diagnostics) <- buildPdf root "0pt"
          (shifted, shiftedDiagnostics) <- buildPdf root "-0.18pt"
          [present | ("G07153", _, Just present) <- diagnostics] @?= [("press", ["C", "M"], "5")]
          shiftedDiagnostics @?= diagnostics
          -- The same non-axis-parallel samples are checked on all CI architectures.
          sha256 base @?= BS.pack [0xc5, 0xce, 0x5b, 0xf5, 0x25, 0x1e, 0x48, 0x33, 0x9c, 0x5d, 0xa2, 0xc6, 0xc8, 0xcf, 0xc7, 0x38, 0xf5, 0xc3, 0x24, 0x1c, 0xe6, 0x3e, 0xfc, 0x7b, 0xf5, 0xa8, 0x1c, 0xbf, 0x77, 0x05, 0xfb, 0x54]
          assertBool "the origin change affects the output" (shifted /= base),
      testCase "root ADR 0574 I1: the same JPEG can be used at several sizes and phases or unconverted" $
        withProject $ \root -> do
          writeFile (root </> "a.gm") (figure "width=90pt halftone=press" <> figure "width=90pt halftone=offset" <> figure "width=30pt halftone=press" <> figure "width=90pt" <> "Text.\n")
          writeFile (root </> "style.toml") (style "0pt" <> preset "offset" "0.18pt")
          reports <- runBuild root "pdf" ExitSuccess
          let covered = [name | ("G07153", _, Just (name, _, _)) <- reports]
          sort covered @?= ["offset", "press"]
          images <- imagesOnPage root "pdf"
          let width dict = [w | Just (OInt w) <- [lookup "Width" dict]]
          sort (concatMap (width . fst) images) @?= [24, 360, 1080, 1080]
          samples <- traverse (uncurry decodeSamples) [(d, b) | (d, b) <- images, width d == [1080]]
          case samples of
            [x, y] -> assertBool "same-size grids use independent image streams" (x /= y)
            _ -> assertFailure "expected two screened images at 90pt",
      testCase "root ADR 0574 I2: a CMYK JPEG profile must match the print output intent" $
        withProject $ \root -> do
          profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
          image <- BS.readFile (root </> "sample.jpg")
          BS.writeFile (root </> "press.icc") profile
          writeFile (root </> "style.toml") (style "0pt" <> "\n[color]\nintent = \"press.icc\"\n")
          BS.writeFile (root </> "sample.jpg") (withProfile (BS.init profile <> BS.singleton (BS.last profile `xor` 1)) image)
          mismatch <- runBuild root "pdf" (ExitFailure 1)
          [code | (code, _, _) <- mismatch] @?= ["G07154"]
          BS.writeFile (root </> "sample.jpg") (withProfile profile image)
          _ <- runBuild root "pdf" ExitSuccess
          images <- imagesOnPage root "pdf"
          [lookup "ColorSpace" d | (d, _) <- images] @?= [Just (OName "DeviceCMYK")],
      testCase "root ADR 0574 I2: even a rectangular image frame uses clipping and is refused for print" $
        withProject $ \root -> do
          writeFile (root </> "a.gm") "@frame photo\n  @figure sample.jpg alt=photo halftone=press\n\nText.\n"
          writeFile (root </> "style.toml") (style "0pt" <> unlines ["[frames.photo]", "x = \"20pt\"", "y = \"20pt\"", "width = \"72pt\"", "height = \"72pt\"", "fit = \"fit-content\""])
          report <- runBuild root "pdf" (ExitFailure 1)
          [code | (code, _, _) <- report] @?= ["G07154"],
      testCase "root ADR 0574 I2: the PNG header limit is checked before the sample payload" $
        withProject $ \root -> do
          writeFile (root </> "a.gm") "@nonumber\n@figure sample.png alt=photo halftone=press\n\nText.\n"
          writeFile (root </> "style.toml") (style "0pt")
          -- Both PNGs have no sample payload. At the limit that fault is
          -- reached. Above the limit the header diagnostic takes priority.
          BS.writeFile (root </> "sample.png") (pngWithoutSamples 4096)
          at <- runBuild root "pdf" (ExitFailure 1)
          [code | (code, _, _) <- at] @?= ["G08010"]
          BS.writeFile (root </> "sample.png") (pngWithoutSamples 4097)
          above <- runBuild root "pdf" (ExitFailure 1)
          [code | (code, _, _) <- above] @?= ["G07154"],
      testCase "root ADR 0574 I2: PDF for the screen still embeds the original JPEG" $
        withProject $ \root -> do
          TIO.writeFile (root </> "manifest.toml") (manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf-screen"]})
          writeFile (root </> "style.toml") (style "0pt")
          reports <- runBuild root "pdf-screen" ExitSuccess
          [code | (code, _, _) <- reports, code `elem` ["G07151", "G07153"]] @?= []
          images <- imagesOnPage root "pdf-screen"
          [lookup "Width" d | (d, _) <- images] @?= [Just (OInt 24)]
    ]

plate :: ByteString -> Int -> ByteString
plate samples c = BS.pack [BS.index samples p | p <- [c, c + 4 .. BS.length samples - 1]]

figure :: String -> String
figure args = "@nonumber\n@figure \"sample.jpg\" alt=\"test image\" " <> args <> "\n\n"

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

withProject :: (FilePath -> IO ()) -> IO ()
withProject action = withSystemTempDirectory "golem-halftone" $ \root -> do
  TIO.writeFile (root </> "manifest.toml") (manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf"]})
  writeFile (root </> "a.gm") (figure "width=90pt halftone=press" <> "Text.\n")
  createDirectory (root </> "fonts")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (root </> "fonts/body.otf")
  -- libjpeg-turbo 3.2.0 at quality 100, with three 8 × 8 blocks of
  -- Adobe CMYK samples (255,255,255,255), (127,127,127,127), (0,0,0,0).
  copyFile "test/fixtures/halftone-cmyk.jpg" (root </> "sample.jpg")
  action root

style :: String -> String
style x =
  unlines
    [ "[page]",
      "size = \"A4\"",
      "writing-mode = \"horizontal\"",
      "[page.grid]",
      "font-size = \"10pt\"",
      "characters = 25",
      "lines = 30",
      "line-pitch = \"15pt\"",
      "columns = 1",
      "position = { top = \"18mm\", gutter = \"20mm\" }",
      "[fonts.body]",
      "latin = \"fonts/body.otf\""
    ]
    <> preset "press" x

preset :: String -> String -> String
preset name x =
  unlines
    [ "[halftones." <> name <> "]",
      "dpi = 864",
      "c = { lpi = 100, angle = 15, origin = [\"" <> x <> "\", \"0pt\"] }",
      "m = { lpi = 105, angle = 15 }",
      "y = { lpi = 100, angle = 0 }",
      "k = { lpi = 100, angle = 0 }"
    ]

type Report = (Text, Maybe Int, Maybe (Text, [Text], Text))

readReports :: String -> IO [Report]
readReports "" = pure []
readReports line = do
  values <- either assertFailure pure (eitherDecodeStrict (TE.encodeUtf8 (T.pack line)))
  either assertFailure pure (traverse (parseEither report) values)
  where
    report = withObject "diagnostic" $ \o -> do
      code <- o .: "code"
      let facts key parser = do
            value <- o .:? "facts"
            traverse (withObject key parser) value
      case (code :: Text) of
        "G07151" -> (code,,Nothing) <$> facts "resolution facts" (.: "ppi")
        "G07153" -> (code,Nothing,) <$> facts "moiré facts" (\f -> (,,) <$> f .: "halftone" <*> f .: "inks" <*> f .: "cycles-per-inch")
        _ -> pure (code, Nothing, Nothing)

buildPdf :: FilePath -> String -> IO (ByteString, [Report])
buildPdf root x = do
  writeFile (root </> "style.toml") (style x)
  reports <- runBuild root "pdf" ExitSuccess
  images <- imagesOnPage root "pdf"
  samples <- case images of
    [(dict, bytes)] -> do
      map (`lookup` dict) ["BitsPerComponent", "Width", "Height"] @?= map (Just . OInt) [8, 1080, 360]
      assertBool "image interpolation is off" (lookup "Interpolate" dict /= Just (OBool True))
      assertBool "no Adobe reversal is left in the image dictionary" (isNothing (lookup "Decode" dict))
      decodeSamples dict bytes
    _ -> assertFailure "expected one DeviceCMYK image"
  pure (samples, reports)

runBuild :: FilePath -> String -> ExitCode -> IO [Report]
runBuild root target expected = do
  (code, out, err) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", target, "--format", "json"]) {cwd = Just root} ""
  assertEqual (out <> err) expected code
  readReports err

imagesOnPage :: FilePath -> String -> IO [([(Text, ObjOf ObjNum)], ByteString)]
imagesOnPage root target = do
  let output = root </> "build" </> target
  pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory output
  file <- case pdfs of
    [pdf] -> BS.readFile (output </> pdf)
    _ -> assertFailure ("expected one PDF, got " <> show pdfs)
  page <- either (assertFailure . show) pure (importPage 1 file)
  pure [(d, b) | (_, OStream d b) <- ipObjects page, lookup "Subtype" d == Just (OName "Image"), lookup "ColorSpace" d == Just (OName "DeviceCMYK")]

decodeSamples :: [(Text, ObjOf ObjNum)] -> ByteString -> IO ByteString
decodeSamples dict bytes = fst <$> either (assertFailure . show) pure (decodeImportedStream (4 * 1080 * 360) dict bytes)
