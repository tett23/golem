{- | The fonts of a PDF/X-4 as golem-pdf ADR 0019 reads golem-pdf ADR 0017:
no .notdef drawn (G08100 an error in dev too), widths and vertical metrics
that are terminating decimals (G08134), and the CFF of a name-keyed font
made CID-keyed, whose seac components must be in the font (G08115,
golem-pdf ADR 0020).
-}
module PdfX4FontsSpec (pdfX4FontsTests) where

import Data.Bits (shiftR)
import Data.ByteString qualified as BS
import Data.List (nub)
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Word (Word8)
import Golem.Driver (BuildOptions (..))
import Golem.Syntax (Diagnostic (..), Severity (..))
import Golem.TestSupport.Sfnt (setUnitsPerEm)
import Support
import Test.Tasty
import Test.Tasty.HUnit

pdfX4FontsTests :: TestTree
pdfX4FontsTests =
  testGroup
    "the fonts of a PDF/X-4 (golem-pdf ADR 0019)"
    [ testCase "golem-pdf ADR 0019 I3: a character drawn as glyph 0 in a PDF/X-4 is an error G08100 in dev, and no PDF is written" $ do
        noto <- notoBytes
        x4 <- buildWith True (bodyStyle horizontalStyle) [("fonts/body.otf", noto)] "本文\xE000の文字。\n"
        map diagSeverity (ofCode "G08100" x4) @?= [Error]
        bPdf x4 @?= Nothing,
      testCase "golem-pdf ADR 0019 I3: without the output intent, G08100 stays a warning and the PDF is written" $ do
        noto <- notoBytes
        plain <- buildWith False (bodyStyle horizontalStyle) [("fonts/body.otf", noto)] "本文\xE000の文字。\n"
        ofCode "G08100" plain @?= []
        assertBool "a PDF" (isJust (bPdf plain)),
      testCase "golem-pdf ADR 0019 I5: a glyph whose width is not a terminating decimal is one G08134 in a PDF/X-4, however often it is used, and no PDF" $ do
        noto <- notoBytes
        sans <- setUnitsPerEm 1536 <$> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        b <- buildWith True (latinStyle horizontalStyle) [("fonts/body.otf", noto), ("fonts/latin.otf", sans)] "本文AAAの文字。\n"
        let found = ofCode "G08134" b
            messages = map diagMessage found
        assertBool (show messages) (not (null found))
        messages @?= nub messages
        map diagSeverity found @?= map (const Error) found
        -- the A, glyph 2 of Source Sans Pro, once, at its first character
        [whereIs b d | d <- found, "fonts/latin.otf のグリフ 2" `T.isSuffixOf` diagMessage d] @?= [(Just "a.gm", 6)]
        bPdf b @?= Nothing,
      testCase "golem-pdf ADR 0019 I5: without the output intent, the same font writes a PDF without G08134" $ do
        noto <- notoBytes
        sans <- setUnitsPerEm 1536 <$> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        b <- buildWith False (latinStyle horizontalStyle) [("fonts/body.otf", noto), ("fonts/latin.otf", sans)] "本文AAAの文字。\n"
        ofCode "G08134" b @?= []
        assertBool "a PDF" (isJust (bPdf b)),
      testCase "golem-pdf ADR 0019 I5: DW2 counts as glyph 0, once, at the first character set vertically" $ do
        noto <- setUnitsPerEm 1536 <$> notoBytes
        b <- buildWith True (bodyStyle pdfStyle) [("fonts/body.otf", noto)] "本文の文字。\n"
        let zero = [d | d <- ofCode "G08134" b, " のグリフ 0" `T.isSuffixOf` diagMessage d]
        map (whereIs b) zero @?= [(Just "a.gm", 0)]
        bPdf b @?= Nothing,
      testCase "golem-pdf ADR 0019 I7: fonts of unitsPerEm 1000 and 2048 give no G08134 in a PDF/X-4" $ do
        noto <- notoBytes
        andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
        b <- buildWith True (latinStyle horizontalStyle) [("fonts/body.otf", noto), ("fonts/latin.otf", andika)] "本文 Andika ABC の文字。\n"
        bErrors b @?= []
        assertBool "a PDF" (isJust (bPdf b)),
      testCase "golem-pdf ADR 0019 I1: the CFF of a name-keyed font is written CID-keyed, its Top DICT starting with the ROS" $ do
        noto <- notoBytes
        (sans, _) <- realLatinFonts
        b <- buildWith True (latinStyle horizontalStyle) [("fonts/body.otf", noto), ("fonts/latin.otf", sans)] "本文 Latin の文字。\n"
        pdf <- maybe (assertFailure (show (bErrors b))) pure (bPdf b)
        streams <- inflateAll pdf
        let cffs = [s | s <- streams, BS.take 3 s == BS.pack [1, 0, 4]]
        -- Noto Serif JP is CID-keyed already, Source Sans Pro made so
        length cffs @?= 2
        map startsWithRos cffs @?= [True, True],
      testCase "golem-pdf ADR 0020 I2, I3: a seac whose component the font has not is one G08115 at the top of style.toml, no G08135, and no PDF" $ do
        noto <- notoBytes
        (sans, _) <- realLatinFonts
        -- b (glyph 29) as a seac of the code 0, which StandardEncoding has no character for
        let broken = patch 51650 56 14 (num 0 <> num 0 <> num 0 <> num 193 <> [14]) sans
        b <- buildWith True (latinStyle horizontalStyle) [("fonts/body.otf", noto), ("fonts/latin.otf", broken)] "本文 ab の文字。\n"
        map (whereIs b) (ofCode "G08115" b) @?= [(Just "style.toml", 0)]
        ofCode "G08135" b @?= []
        bPdf b @?= Nothing
    ]
  where
    buildWith intent style files source = do
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      let withIntent = if intent then style <> "\n[color]\nintent = \"x.icc\"\n" else style
      buildMarksFilesWith source (\o -> o {optFonts = realProvider}) (Just withIntent) (("x.icc", profile) : files)
    bodyStyle style = style <> "\n[fonts.body]\nja = 'fonts/body.otf'\n"
    latinStyle style = style <> "\n[fonts.body]\nja = 'fonts/body.otf'\nlatin = 'fonts/latin.otf'\n"

-- | Whether the Top DICT of a CFF table starts with the ROS operator (12 30).
startsWithRos :: BS.ByteString -> Bool
startsWithRos cff =
  let be n o = foldl (\a i -> a * 256 + fromIntegral (BS.index cff (o + i))) 0 [0 .. n - 1] :: Int
      indexEnd o = let count = be 2 o; offSize = be 1 (o + 2) in if count == 0 then o + 2 else o + 3 + (count + 1) * offSize - 1 + be offSize (o + 3 + count * offSize)
      tops = indexEnd (be 1 2)
      size = be 1 (tops + 2)
      start = tops + 3 + 2 * size - 1 + be size (tops + 3)
      end = tops + 3 + 2 * size - 1 + be size (tops + 3 + size)
      dict = BS.take (end - start) (BS.drop start cff)
   in BS.pack [12, 30] `BS.isInfixOf` BS.take 16 dict

-- | The bytes of a font file from an offset replaced by a program, the rest of the length filled.
patch :: Int -> Int -> Word8 -> [Word8] -> BS.ByteString -> BS.ByteString
patch at len fill program f = BS.take at f <> BS.pack program <> BS.replicate (len - length program) fill <> BS.drop (at + len) f

-- | A number of a Type 2 CharString.
num :: Int -> [Word8]
num v
  | v >= -107 && v <= 107 = [fromIntegral (v + 139)]
  | v >= 108 && v <= 1131 = let w = v - 108 in [fromIntegral (247 + w `div` 256), fromIntegral (w `mod` 256)]
  | otherwise = [28, fromIntegral (v `shiftR` 8), fromIntegral v]
