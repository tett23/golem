{-# LANGUAGE OverloadedStrings #-}

module HalftoneSpec (halftoneTests) where

import Data.Aeson (eitherDecodeStrict, withObject, (.:), (.:?))
import Data.Aeson.Types (parseEither)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf.Import (ImportedPage (ipObjects), decodeImportedStream, importPage)
import Golem.Pdf.Object (ObjOf (..))
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (copyFile, createDirectory, listDirectory)
import System.Exit (ExitCode (ExitSuccess))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (cwd), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

halftoneTests :: TestTree
halftoneTests =
  testCase "root ADR 0574 I1, I2, I3, I4, I5, A1, A2: shifted cyan and moiré in the print PDF" $
    withProject $ \root -> do
      (base, diagnostics) <- buildPdf root "0pt"
      (shifted, shiftedDiagnostics) <- buildPdf root "-0.18pt"
      map (plate base) [1, 2, 3] @?= map (plate shifted) [1, 2, 3]
      assertBool "the cyan lattice moved" (plate base 0 /= plate shifted 0)
      assertBool "each output sample is binary" (BS.all (\v -> v == 0 || v == 255) base)
      BS.take 4 base @?= BS.replicate 4 0
      BS.take 4 (BS.drop (149 * 4) base) @?= BS.replicate 4 255
      [ppi | ("G07151", Just ppi, _) <- diagnostics] @?= [48]
      [present | ("G07153", _, Just present) <- diagnostics] @?= [("press", ["C", "M"], "9")]
      shiftedDiagnostics @?= diagnostics
      -- All CI architectures check the same 45-degree samples.
      sha256 base @?= BS.pack [0x63, 0x69, 0x1b, 0x1e, 0x5a, 0x16, 0x75, 0x0d, 0x15, 0x54, 0xbc, 0x5c, 0x31, 0x57, 0xcc, 0x64, 0x9a, 0x8b, 0x0f, 0x55, 0xc2, 0xc8, 0xdc, 0xdc, 0x8a, 0x10, 0x76, 0xc0, 0x12, 0x43, 0x09, 0x01]

plate :: ByteString -> Int -> ByteString
plate samples c = BS.pack [BS.index samples p | p <- [c, c + 4 .. BS.length samples - 1]]

withProject :: (FilePath -> IO ()) -> IO ()
withProject action = withSystemTempDirectory "golem-halftone" $ \root -> do
  BS.writeFile (root </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf"]}))
  BS.writeFile (root </> "a.gm") "@nonumber\n@figure sample.jpg width=36pt alt=\"test image\" halftone=press\n"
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
      "latin = \"fonts/body.otf\"",
      "[halftones.press]",
      "dpi = 300",
      "c = { lpi = 28, angle = 45, origin = [\"" <> x <> "\", \"0pt\"] }",
      "m = { lpi = 37, angle = 45 }",
      "y = { lpi = 28, angle = 0 }",
      "k = { lpi = 28, angle = 0 }"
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
  BS.writeFile (root </> "style.toml") (TE.encodeUtf8 (T.pack (style x)))
  (code, out, err) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf", "--format", "json"]) {cwd = Just root} ""
  assertEqual (out <> err) ExitSuccess code
  reports <- readReports err
  let output = root </> "build/pdf"
  pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory output
  file <- case pdfs of
    [pdf] -> BS.readFile (output </> pdf)
    _ -> assertFailure ("expected one PDF, got " <> show pdfs)
  page <- either (assertFailure . show) pure (importPage 1 file)
  samples <- case [(d, b) | (_, OStream d b) <- ipObjects page, lookup "Subtype" d == Just (OName "Image"), lookup "ColorSpace" d == Just (OName "DeviceCMYK")] of
    [(dict, bytes)] -> do
      map (`lookup` dict) ["BitsPerComponent", "Width", "Height"] @?= map (Just . OInt) [8, 150, 50]
      assertBool "image interpolation is off" (lookup "Interpolate" dict /= Just (OBool True))
      assertBool "no Adobe reversal is left in the image dictionary" (isNothing (lookup "Decode" dict))
      fst <$> either (assertFailure . show) pure (decodeImportedStream (4 * 150 * 50) dict bytes)
    _ -> assertFailure "expected one DeviceCMYK image"
  pure (samples, reports)
