{- | Reading PNG and JPEG images and writing them as image XObjects
(golem-pdf ADR 0001, "画像"), and the font and content of a scaled glyph
run. The images are built here, a few pixels each, so that the expected
samples can be worked out by hand.
-}
module ImageSpec (tests, allocatedBy, zeros) where

import Codec.Compression.Zlib qualified as Z
import Control.Exception (SomeException, evaluate, try)
import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Word (Word8)
import GHC.Stats (allocated_bytes, getRTSStats, getRTSStatsEnabled)
import Golem.Pdf
import Golem.Pdf.Rect (Rect (..))
import Golem.TestSupport.TimeLimit (hangLimits, withinTimeLimits)
import Test.Tasty
import Test.Tasty.HUnit

-- ------------------------------------------------------------------ building images

be32 :: Int -> ByteString
be32 n = BS.pack [fromIntegral (n `shiftR` s) | s <- [24, 16, 8, 0 :: Int]]

-- | A chunk with a zero CRC (the reader does not check it).
chunk :: ByteString -> ByteString -> ByteString
chunk name d = be32 (BS.length d) <> name <> d <> be32 0

pngSignature :: ByteString
pngSignature = BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

-- | IHDR: width, height, bit depth, colour type, interlace.
ihdr :: Int -> Int -> Word8 -> Word8 -> Word8 -> ByteString
ihdr w h depth ctype interlace = chunk "IHDR" (be32 w <> be32 h <> BS.pack [depth, ctype, 0, 0, interlace])

idat :: [Word8] -> ByteString
idat raw = chunk "IDAT" (BL.toStrict (Z.compress (BL.fromStrict (BS.pack raw))))

png :: [ByteString] -> ByteString
png cs = BS.concat ([pngSignature] <> cs <> [chunk "IEND" ""])

-- | A 3×2 8-bit grey PNG; each row is its filter byte and three samples.
grey3x2 :: [Word8] -> [Word8] -> ByteString
grey3x2 row0 row1 = png [ihdr 3 2 8 0 0, idat (row0 <> row1)]

decoded :: ByteString -> Either String ByteString
decoded = fmap imgData . readImage

-- | A JPEG of markers only: SOI, the given segments, EOI.
jpegOf :: [(Word8, ByteString)] -> ByteString
jpegOf segs = BS.pack [0xFF, 0xD8] <> BS.concat [BS.pack [0xFF, m, fromIntegral ((BS.length b + 2) `shiftR` 8), fromIntegral (BS.length b + 2)] <> b | (m, b) <- segs] <> BS.pack [0xFF, 0xD9]

-- | SOF0 of a 1×1 image with the given number of components.
sof :: Int -> (Word8, ByteString)
sof n = (0xC0, BS.pack ([8, 0, 1, 0, 1, fromIntegral n] <> concat [[fromIntegral k, 0x11, 0] | k <- [1 .. n]]))

-- | The APP14 segment that Adobe writes (version 100, transform 2: YCCK).
adobe :: (Word8, ByteString)
adobe = (0xEE, "Adobe" <> BS.pack [0, 100, 0, 0, 0, 0, 2])

-- ------------------------------------------------------------------ writing

-- | A one-page document with no fonts and the image 1 drawn once.
withImage :: ImageData -> ByteString
withImage img = writePdfWithImageDigests Map.empty (document [Image (ImageRef 1) (Rect 0 0 65536 65536)]) {docImages = Map.fromList [(ImageRef 1, img)]}

document :: [Mark] -> Document
document marks =
  Document
    { docPages = [Page box box box [Tagged (LeafId [0]) marks] []],
      docFonts = Map.empty,
      docImages = Map.empty,
      docForms = Map.empty,
      docTitle = "t",
      docDate = (2026, 10, 16),
      docId = documentId "urn:uuid:11111111-2222-4333-8444-555555555555",
      docInstanceId = instanceId ["source"],
      docProducer = "Golem 0.0.0-test",
      docPdfX = Nothing,
      docLang = "ja",
      docPdfUa = Nothing,
      docStructure = structElem SDocument [KidLeaf (LeafId [0])],
      docPageLabels = [],
      docOutline = [],
      docScreen = False
    }
  where
    box = Rect 0 0 (100 * 65536) (100 * 65536)

readOk :: ByteString -> IO ImageData
readOk = either assertFailure pure . readImage

contains :: ByteString -> ByteString -> Assertion
contains pdf needle = assertBool ("expected " <> show needle) (needle `BS.isInfixOf` pdf)

-- | The decompressed data of the stream of object n.
streamOf :: Int -> ByteString -> ByteString
streamOf n pdf =
  let obj = snd (BS.breakSubstring (BC.pack ("\n" <> show n <> " 0 obj\n")) pdf)
      len = maybe 0 fst (BC.readInt (BS.drop 8 (snd (BS.breakSubstring "/Length " obj))))
      body = BS.take len (BS.drop 7 (snd (BS.breakSubstring "stream\n" obj)))
   in BL.toStrict (Z.decompress (BL.fromStrict body))

font :: Font
font = Font "ABCDEF+Dummy" (TrueTypeProgram "not really a font") False [(1, 500)] [] (880, -1000) 880 (-120) 700 80 (0, -120, 1000, 880) 0 [(1, "A")] ("Adobe", "Identity", 0)

-- ------------------------------------------------------------------ tests

filterTests :: TestTree
filterTests =
  testGroup
    "PNG scanline filters"
    [ testCase "None keeps the samples" $
        decoded (grey3x2 [0, 10, 20, 30] [0, 1, 2, 3]) @?= Right (BS.pack [10, 20, 30, 1, 2, 3]),
      testCase "Sub adds the sample to the left, modulo 256" $
        -- 200; 100 + 200 = 300 = 44 (mod 256); 1 + 44
        decoded (grey3x2 [1, 200, 100, 1] [0, 0, 0, 0]) @?= Right (BS.pack [200, 44, 45, 0, 0, 0]),
      testCase "Up adds the sample above" $
        decoded (grey3x2 [0, 10, 20, 30] [2, 1, 2, 3]) @?= Right (BS.pack [10, 20, 30, 11, 22, 33]),
      testCase "Up on the first row adds zero" $
        decoded (grey3x2 [2, 7, 8, 9] [0, 0, 0, 0]) @?= Right (BS.pack [7, 8, 9, 0, 0, 0]),
      testCase "Average adds the floor of the mean of left and above" $
        -- 4 + (0 + 10) / 2 = 9; 6 + (9 + 20) / 2 = 6 + 14 = 20; 8 + (20 + 30) / 2 = 33
        decoded (grey3x2 [0, 10, 20, 30] [3, 4, 6, 8]) @?= Right (BS.pack [10, 20, 30, 9, 20, 33]),
      testCase "Average does not overflow when left and above are large" $
        -- 0 + (0 + 250) / 2 = 125; 1 + (125 + 250) / 2 = 1 + 187 = 188; 0 + (188 + 250) / 2 = 219
        decoded (grey3x2 [0, 250, 250, 250] [3, 0, 1, 0]) @?= Right (BS.pack [250, 250, 250, 125, 188, 219]),
      testCase "Paeth predicts from whichever of left, above and upper left is nearest" $
        -- row 0 is 100 15 20. Row 1:
        -- x0: left 0, above 100, upper left 0 -> above (100); 166 + 100 = 10 (mod 256)
        -- x1: left 10, above 15, upper left 100; p = -75 -> left (10); 0 + 10 = 10
        -- x2: left 10, above 20, upper left 15; p = 15 -> upper left (15); 1 + 15 = 16
        decoded (grey3x2 [0, 100, 15, 20] [4, 166, 0, 1]) @?= Right (BS.pack [100, 15, 20, 10, 10, 16]),
      testCase "Paeth prefers above to upper left when they are equally near" $
        -- row 0 is 20 40 0. Row 1:
        -- x0: above (20) is nearest; 246 + 20 = 10 (mod 256)
        -- x1: left 10, above 40, upper left 20; p = 30, both 10 away -> above (40); 0 + 40 = 40
        -- x2: left 40, above 0, upper left 40; p = 0 -> above (0); 0 + 0 = 0
        decoded (grey3x2 [0, 20, 40, 0] [4, 246, 0, 0]) @?= Right (BS.pack [20, 40, 0, 10, 40, 0]),
      testCase "the filters of an RGB image work on whole pixels of three bytes" $
        -- a 2×1 RGB row with Sub: the second pixel adds the first, byte for byte
        decoded (png [ihdr 2 1 8 2 0, idat [1, 10, 20, 30, 1, 2, 3]]) @?= Right (BS.pack [10, 20, 30, 11, 22, 33])
    ]

pngTests :: TestTree
pngTests =
  testGroup
    "PNG colour types"
    [ testCase "a palette PNG keeps its indices and the PLTE entries" $ do
        img <- readOk (png [ihdr 3 1 8 3 0, chunk "PLTE" (BS.pack [255, 0, 0, 0, 0, 255]), idat [0, 1, 0, 1]])
        (imgColor img, imgData img, imgIcc img) @?= (CsIndexed (BS.pack [255, 0, 0, 0, 0, 255]), BS.pack [1, 0, 1], Nothing),
      testCase "a grey PNG with alpha splits the alpha into the soft mask" $ do
        img <- readOk (png [ihdr 2 1 8 4 0, idat [0, 10, 255, 20, 128]])
        (imgColor img, imgData img, imgAlpha img) @?= (CsGray, BS.pack [10, 20], Just (Alpha 8 (BS.pack [255, 128]))),
      testCase "the iCCP profile is decompressed after its name and compression method" $ do
        let profile = "an ICC profile" :: ByteString
            iccp = chunk "iCCP" ("sRGB\0\0" <> BL.toStrict (Z.compress (BL.fromStrict profile)))
        img <- readOk (png [ihdr 1 1 8 2 0, iccp, idat [0, 1, 2, 3]])
        imgIcc img @?= Just profile,
      testCase "PDF: a palette PNG without a profile is Indexed over the sRGB profile" $ do
        img <- readOk (png [ihdr 3 1 8 3 0, chunk "PLTE" (BS.pack [255, 0, 0, 0, 0, 255]), idat [0, 1, 0, 1]])
        -- objects: catalog, pages, page, content, the image (5), its profile (6)
        let pdf = withImage img
        pdf `contains` "/ColorSpace [/Indexed [/ICCBased 6 0 R] 1 <ff00000000ff>]"
        pdf `contains` "6 0 obj\n<< /Filter /FlateDecode /Length",
      testCase "root ADR 0531 I4: two image references share an XObject without sharing their rectangles" $ do
        let bytes = grey3x2 [0, 1, 2, 3] [0, 4, 5, 6]
        img <- either assertFailure pure (readImage bytes)
        let first = ImageRef 1
            second = ImageRef 2
            doc = (document [Image first (Rect 0 0 65536 65536), Image second (Rect 65536 0 131072 65536)]) {docImages = Map.fromList [(first, img), (second, img)]}
            pdf = writePdfWithImageDigests (Map.fromList [(first, sha256 bytes), (second, sha256 bytes)]) doc
        length (filter (BS.isInfixOf "/Subtype /Image") (BC.lines pdf)) @?= 1
        let stream = streamOf 4 pdf
        assertBool "keeps the first rectangle" (BS.isInfixOf "1 0 0 1 0 0 cm /Im1 Do" stream)
        assertBool "keeps the second rectangle" (BS.isInfixOf "2 0 0 1 1 0 cm /Im1 Do" stream),
      testCase "PDF: the samples of a palette PNG are the indices, Flate-compressed" $ do
        img <- readOk (png [ihdr 3 1 8 3 0, chunk "PLTE" (BS.pack [255, 0, 0, 0, 0, 255]), idat [0, 1, 0, 1]])
        streamOf 5 (withImage img) @?= BS.pack [1, 0, 1],
      testCase "PDF: a palette PNG with its own profile uses that profile" $ do
        let iccp = chunk "iCCP" ("p\0\0" <> BL.toStrict (Z.compress "own profile"))
        img <- readOk (png [ihdr 1 1 8 3 0, iccp, chunk "PLTE" (BS.pack [1, 2, 3]), idat [0, 0]])
        streamOf 6 (withImage img) @?= "own profile",
      testCase "PDF: a grey PNG without a profile is DeviceGray and gets no profile" $ do
        img <- readOk (png [ihdr 1 1 8 0 0, idat [0, 7]])
        let pdf = withImage img
        pdf `contains` "/ColorSpace /DeviceGray"
        assertBool "no ICCBased" (not ("/ICCBased" `BS.isInfixOf` pdf))
    ]

-- | A tRNS chunk.
trns :: [Word8] -> ByteString
trns = chunk "tRNS" . BS.pack

-- | The alpha plane of a PNG, or the reason it was refused.
alphaOf :: ByteString -> Either String (Maybe Alpha)
alphaOf = fmap imgAlpha . readImage

trnsTests :: TestTree
trnsTests =
  testGroup
    "tRNS transparency becomes an 8-bit soft mask (golem-pdf ADR 0014)"
    [ testCase "palette, 8 bits: the alpha of each index, 255 for an index beyond tRNS" $
        alphaOf (png [ihdr 3 1 8 3 0, chunk "PLTE" (BS.pack [1, 2, 3, 4, 5, 6, 7, 8, 9]), trns [0, 128], idat [0, 0, 1, 2]])
          @?= Right (Just (Alpha 8 (BS.pack [0, 128, 255]))),
      testCase "palette, 2 bits: the indices are read from the high bits, and the padding is not read" $
        -- indices 2 0 1 and two bits of padding (3): 10 00 01 11
        alphaOf (png [ihdr 3 1 2 3 0, chunk "PLTE" (BS.pack [1 .. 12]), trns [10, 20, 30, 40], idat [0, 0x87]])
          @?= Right (Just (Alpha 8 (BS.pack [30, 10, 20]))),
      testCase "palette, 2 bits, two rows: each row starts on its own byte" $
        -- 3×2: row 0 is 3 2 1 and padding 0, row 1 is 0 1 2 and padding 3
        alphaOf (png [ihdr 3 2 2 3 0, chunk "PLTE" (BS.pack [1 .. 12]), trns [10, 20, 30, 40], idat [0, 0xE4, 0, 0x1B]])
          @?= Right (Just (Alpha 8 (BS.pack [40, 30, 20, 10, 20, 30]))),
      testCase "grey, 8 bits: the sample equal to tRNS is transparent" $
        alphaOf (png [ihdr 2 1 8 0 0, trns [0x00, 0x80], idat [0, 0x00, 0x80]])
          @?= Right (Just (Alpha 8 (BS.pack [255, 0]))),
      testCase "grey, 2 bits: the high bits of tRNS are dropped" $
        alphaOf (png [ihdr 4 1 2 0 0, trns [0xFF, 0x02], idat [0, 0x1B]])
          @?= Right (Just (Alpha 8 (BS.pack [255, 255, 0, 255]))),
      testCase "RGB, 8 bits: the colour equal to tRNS is transparent" $
        alphaOf (png [ihdr 2 1 8 2 0, trns [0, 0, 0, 255, 0, 0], idat [0, 255, 0, 0, 0, 255, 0]])
          @?= Right (Just (Alpha 8 (BS.pack [255, 0]))),
      testCase "RGB, 16 bits: the samples are compared in 16 bits, not narrowed to 8" $
        alphaOf (png [ihdr 2 1 16 2 0, trns [0, 0, 0, 0xFF, 0, 0], idat [0, 0, 0, 0, 0xFF, 0, 0, 0, 0, 0, 0, 0, 0]])
          @?= Right (Just (Alpha 8 (BS.pack [0, 255]))),
      testCase "grey, 16 bits: the samples are compared in 16 bits" $
        alphaOf (png [ihdr 2 1 16 0 0, trns [0, 1], idat [0, 0, 1, 0, 0]])
          @?= Right (Just (Alpha 8 (BS.pack [0, 255]))),
      testCase "golem-pdf ADR 0025 I1: a tRNS that matches no pixel gives no soft mask" $
        alphaOf (png [ihdr 2 1 8 2 0, trns [0, 1, 0, 2, 0, 3], idat [0, 255, 0, 0, 0, 255, 0]]) @?= Right Nothing,
      testCase "colour types 4 and 6 with tRNS are refused" $ do
        alphaOf (png [ihdr 1 1 8 4 0, trns [0, 0], idat [0, 1, 2]]) @?= Left "アルファのある PNG に tRNS があります"
        alphaOf (png [ihdr 1 1 8 6 0, trns [0, 0, 0, 0, 0, 0], idat [0, 1, 2, 3, 4]]) @?= Left "アルファのある PNG に tRNS があります",
      testCase "a palette tRNS longer than PLTE is refused" $
        alphaOf (png [ihdr 1 1 8 3 0, chunk "PLTE" (BS.pack [1 .. 6]), trns [0, 0, 0], idat [0, 0]]) @?= Left "PNG の tRNS がパレットより長いです",
      testCase "a tRNS whose length does not fit the colour type is refused" $ do
        alphaOf (png [ihdr 1 1 8 0 0, trns [0], idat [0, 0]]) @?= Left "PNG の tRNS の長さが色の種類に合いません"
        alphaOf (png [ihdr 1 1 8 0 0, trns [0, 0, 0], idat [0, 0]]) @?= Left "PNG の tRNS の長さが色の種類に合いません"
        alphaOf (png [ihdr 1 1 8 2 0, trns [0, 0], idat [0, 1, 2, 3]]) @?= Left "PNG の tRNS の長さが色の種類に合いません",
      testCase "two tRNS chunks are refused" $
        alphaOf (png [ihdr 1 1 8 0 0, trns [0, 0], trns [0, 0], idat [0, 0]]) @?= Left "PNG に tRNS が二つ以上あります",
      -- 65536 × 8193 is 2^29 + 65536 pixels; the filtered samples are 8193 × 8193 bytes, under 512 MiB
      testCase "a tRNS PNG of more than 2^29 pixels is refused before IDAT is inflated" $ withinTimeLimits hangLimits $ do
        alphaOf (png [ihdr 65536 8193 1 0 0, trns [0, 0], idat [0, 0]]) @?= Left "tRNS を持つ PNG の画素が多すぎます"
        alphaOf (png [ihdr 65536 8193 1 0 0, idat [0, 0]]) @?= Left "PNG の画素のデータが足りません",
      testCase "colour type 6, 16 bits: the alpha plane stays 16 bits" $
        alphaOf (png [ihdr 1 1 16 6 0, idat [0, 1, 2, 3, 4, 5, 6, 0xAB, 0xCD]])
          @?= Right (Just (Alpha 16 (BS.pack [0xAB, 0xCD]))),
      testCase "a PNG without tRNS and without alpha has no soft mask" $
        alphaOf (png [ihdr 1 1 8 2 0, idat [0, 1, 2, 3]]) @?= Right Nothing,
      testCase "PDF: a 2-bit palette PNG with tRNS has a soft mask of 8 bits, DeviceGray" $ do
        img <- readOk (png [ihdr 3 1 2 3 0, chunk "PLTE" (BS.pack [1 .. 12]), trns [10, 20, 30, 40], idat [0, 0x87]])
        -- objects: catalog, pages, page, content, the image (5), its soft mask (6), the sRGB profile (7)
        let pdf = withImage img
            objectAt n = BS.take 300 (snd (BS.breakSubstring (BC.pack ("\n" <> show (n :: Int) <> " 0 obj\n")) pdf))
        assertBool (show (objectAt 5)) ("/BitsPerComponent 2 " `BS.isInfixOf` objectAt 5)
        assertBool (show (objectAt 5)) ("/SMask 6 0 R" `BS.isInfixOf` objectAt 5)
        assertBool (show (objectAt 6)) ("/BitsPerComponent 8 /ColorSpace /DeviceGray " `BS.isInfixOf` objectAt 6)
        streamOf 6 pdf @?= BS.pack [30, 10, 20],
      testCase "PDF: an RGB PNG with tRNS has no colour key Mask" $ do
        img <- readOk (png [ihdr 2 1 8 2 0, trns [0, 0, 0, 255, 0, 0], idat [0, 255, 0, 0, 0, 255, 0]])
        assertBool "no /Mask" (not ("/Mask " `BS.isInfixOf` withImage img))
    ]

{- | The rows of the table of golem-pdf ADR 0025: an image whose alpha
samples are all the maximum has no soft mask, one smaller sample keeps it.
-}
opaqueTests :: TestTree
opaqueTests =
  testGroup
    "a soft mask is written only when a pixel is not opaque (golem-pdf ADR 0025)"
    [ testCase "golem-pdf ADR 0025 I1: one pixel of alpha 255 has no soft mask" $
        opaque [ihdr 1 1 8 6 0, idat [0, 1, 2, 3, 255]],
      testCase "golem-pdf ADR 0025 I1: a grey pixel of alpha 255 has no soft mask" $
        opaque [ihdr 1 1 8 4 0, idat [0, 1, 255]],
      testCase "golem-pdf ADR 0025 I2: one pixel of alpha 254 keeps the soft mask" $
        masked (Alpha 8 (BS.pack [254])) [ihdr 1 1 8 6 0, idat [0, 1, 2, 3, 254]],
      testCase "golem-pdf ADR 0025 I2: alpha 254 in the last pixel alone keeps the soft mask" $
        masked (Alpha 8 (BS.pack [255, 255, 255, 254])) [ihdr 2 2 8 6 0, idat [0, 1, 2, 3, 255, 4, 5, 6, 255, 0, 7, 8, 9, 255, 10, 11, 12, 254]],
      testCase "golem-pdf ADR 0025 I1: 16 bits, alpha 65535 alone has no soft mask" $ do
        opaque [ihdr 2 1 16 6 0, idat [0, 0, 1, 0, 2, 0, 3, 255, 255, 0, 4, 0, 5, 0, 6, 255, 255]]
        opaque [ihdr 1 1 16 4 0, idat [0, 0, 1, 255, 255]],
      testCase "golem-pdf ADR 0025 I2: 16 bits, alpha 65280 keeps the soft mask" $
        masked (Alpha 16 (BS.pack [255, 0])) [ihdr 1 1 16 6 0, idat [0, 0, 1, 0, 2, 0, 3, 255, 0]],
      testCase "golem-pdf ADR 0025 I2: 16 bits, alpha 255 (only the low byte is 255) keeps the soft mask" $
        masked (Alpha 16 (BS.pack [0, 255])) [ihdr 1 1 16 4 0, idat [0, 0, 1, 0, 255]],
      testCase "golem-pdf ADR 0025 I1: a palette whose tRNS bytes are all 255 has no soft mask" $
        opaque [ihdr 2 1 8 3 0, palette, trns [255, 255], idat [0, 0, 1]],
      testCase "golem-pdf ADR 0025 I1: a palette whose transparent index no pixel uses has no soft mask" $
        opaque [ihdr 2 1 8 3 0, palette, trns [0], idat [0, 1, 1]],
      testCase "golem-pdf ADR 0025 I2: neither alpha nor tRNS is as before" $
        opaque [ihdr 2 1 8 3 0, palette, idat [0, 0, 1]],
      testCase "golem-pdf ADR 0025 I3: opaque RGBA is written as the RGB of its colour samples, 8 and 16 bits" $ do
        samePdf [ihdr 2 1 8 6 0, idat [0, 1, 2, 3, 255, 4, 5, 6, 255]] [ihdr 2 1 8 2 0, idat [0, 1, 2, 3, 4, 5, 6]]
        samePdf [ihdr 1 1 16 6 0, idat [0, 1, 2, 3, 4, 5, 6, 255, 255]] [ihdr 1 1 16 2 0, idat [0, 1, 2, 3, 4, 5, 6]],
      testCase "golem-pdf ADR 0025 I3: opaque grey with alpha is written as the grey of its samples, 8 and 16 bits" $ do
        samePdf [ihdr 2 1 8 4 0, idat [0, 1, 255, 2, 255]] [ihdr 2 1 8 0 0, idat [0, 1, 2]]
        samePdf [ihdr 1 1 16 4 0, idat [0, 1, 2, 255, 255]] [ihdr 1 1 16 0 0, idat [0, 1, 2]]
    ]
  where
    palette = chunk "PLTE" (BS.pack [1 .. 6])
    images = countOf "/Subtype /Image"
    opaque chunks = do
      img <- readOk (png chunks)
      imgAlpha img @?= Nothing
      let pdf = withImage img
      assertBool "no /SMask" (not ("/SMask" `BS.isInfixOf` pdf))
      images pdf @?= 1
    masked alpha chunks = do
      img <- readOk (png chunks)
      imgAlpha img @?= Just alpha
      let pdf = withImage img
      pdf `contains` "/SMask 6 0 R"
      images pdf @?= 2
      streamOf 6 pdf @?= alphaSamples alpha
    samePdf a b = do
      x <- readOk (png a)
      y <- readOk (png b)
      x @?= y
      withImage x @?= withImage y

-- | How many times a needle occurs.
countOf :: ByteString -> ByteString -> Int
countOf needle hay = case BS.breakSubstring needle hay of
  (_, rest)
    | BS.null rest -> 0
    | otherwise -> 1 + countOf needle (BS.drop (BS.length needle) rest)

jpegTests :: TestTree
jpegTests =
  testGroup
    "JPEG colour"
    [ testCase "an Adobe CMYK JPEG is marked inverted" $ do
        img <- readOk (jpegOf [adobe, sof 4])
        (imgColor img, imgInvertedCmyk img) @?= (CsCmyk, True),
      testCase "a CMYK JPEG without the Adobe segment is not inverted" $ do
        img <- readOk (jpegOf [sof 4])
        (imgColor img, imgInvertedCmyk img) @?= (CsCmyk, False),
      testCase "an Adobe segment on an RGB JPEG does not invert it" $ do
        img <- readOk (jpegOf [adobe, sof 3])
        (imgColor img, imgInvertedCmyk img) @?= (CsRgb, False),
      testCase "a one-component JPEG is grey" $ do
        img <- readOk (jpegOf [sof 1])
        (imgColor img, imgWidth img, imgHeight img, imgBits img) @?= (CsGray, 1, 1, 8),
      testCase "PDF: an inverted CMYK JPEG has the Decode array 1 0 four times" $ do
        img <- readOk (jpegOf [adobe, sof 4])
        withImage img `contains` "/ColorSpace /DeviceCMYK /Decode [1 0 1 0 1 0 1 0] /Filter /DCTDecode",
      testCase "PDF: a CMYK JPEG that is not inverted has no Decode array" $ do
        img <- readOk (jpegOf [sof 4])
        withImage img `contains` "/ColorSpace /DeviceCMYK /Filter /DCTDecode"
    ]

rejectionTests :: TestTree
rejectionTests =
  testGroup
    "unsupported images are rejected"
    [ testCase "neither JPEG nor PNG" $
        decoded "GIF89a\1\0\1\0" @?= Left "JPEG と PNG 以外の画像は使えません",
      testCase "an interlaced PNG" $
        decoded (png [ihdr 1 1 8 0 1, idat [0, 0]]) @?= Left "インターレースの PNG は使えません",
      testCase "a PNG colour type that does not exist" $
        decoded (png [ihdr 1 1 8 5 0, idat [0, 0]]) @?= Left "PNG の色の種類が不正です",
      testCase "a palette PNG without PLTE" $
        decoded (png [ihdr 1 1 8 3 0, idat [0, 0]]) @?= Left "PNG のパレットがありません",
      testCase "a PNG without IHDR" $
        decoded (png [idat [0, 0]]) @?= Left "PNG の IHDR がありません",
      testCase "a PNG chunk cut short" $
        decoded (pngSignature <> be32 100 <> "IHDR" <> BS.replicate 20 0) @?= Left "PNG のチャンクが途中で切れています",
      testCase "a PNG with fewer rows than its height" $
        decoded (png [ihdr 1 2 8 0 0, idat [0, 0]]) @?= Left "PNG の画素のデータが足りません",
      testCase "a JPEG whose segment does not start with FF" $
        decoded (BS.pack [0xFF, 0xD8, 0x00, 0xC0, 0, 2, 0, 0]) @?= Left "JPEG のマーカーが壊れています",
      testCase "a JPEG without SOF" $
        decoded (jpegOf [adobe]) @?= Left "JPEG の SOF が見つかりません",
      testCase "a JPEG of two components" $
        decoded (jpegOf [sof 2]) @?= Left "JPEG の色の成分の数が不正です"
    ]

scaledRunTests :: TestTree
scaledRunTests =
  testGroup
    "scaled glyph runs in the PDF (golem-layout ADR 0005)"
    [ testCase "the font of a page with only a scaled run is a page resource and embedded" $ do
        let pdf = writePdfWithImageDigests Map.empty (document [ScaledGlyphRun (FontRef 7) (9 * 65536) 1015 [(1, 0, 0)]]) {docFonts = Map.fromList [(FontRef 7, font)]}
        pdf `contains` "/Resources << /Font << /F1 5 0 R >> >>"
        pdf `contains` "/BaseFont /ABCDEF+Dummy",
      testCase "the page content of a scaled run sets Tz in percent" $ do
        let pdf = writePdfWithImageDigests Map.empty (document [ScaledGlyphRun (FontRef 7) (9 * 65536) 1015 [(1, 65536, 2 * 65536)]]) {docFonts = Map.fromList [(FontRef 7, font)]}
        streamOf 4 pdf @?= "/Document << /MCID 0 >> BDC\nq BT /F1 9 Tf 101.5 Tz\n1 0 0 1 1 2 Tm <0001> Tj\nET Q\nEMC\n"
    ]

tests :: TestTree
tests = testGroup "images and scaled runs (golem-pdf ADR 0001)" [filterTests, pngTests, trnsTests, opaqueTests, jpegTests, rejectionTests, hostileTests, intWidthTests, scaledRunTests, resolutionTests]

-- ------------------------------------------------------------------ resolutions

{- | The resolution of an image, by which a frame takes it at 100% (root
ADR 0527): pHYs of PNG in pixels per metre, the density of JFIF in dots per
inch or per centimetre; none without them, or with no unit.
-}
resolutionTests :: TestTree
resolutionTests =
  testGroup
    "the resolution of an image (root ADR 0527)"
    [ testCase "root ADR 0527 I8: a PNG without pHYs, or with pHYs of no unit, has no resolution" $ do
        imageResolution (grey3x2 [0, 1, 2, 3] [0, 4, 5, 6]) @?= Nothing
        imageResolution (png [ihdr 3 2 8 0 0, chunk "pHYs" (be32 2835 <> be32 2835 <> BS.pack [0]), idat [0, 1, 2, 3, 0, 4, 5, 6]]) @?= Nothing,
      testCase "root ADR 0527: pHYs in pixels per metre is a resolution in pixels per inch" $
        imageResolution (png [ihdr 3 2 8 0 0, chunk "pHYs" (be32 5000 <> be32 10000 <> BS.pack [1]), idat [0, 1, 2, 3, 0, 4, 5, 6]]) @?= Just (127, 254),
      testCase "root ADR 0527: the density of JFIF in dots per inch and per centimetre" $ do
        imageResolution (jpegOf [jfif 1 300 150, sof 3]) @?= Just (300, 150)
        imageResolution (jpegOf [jfif 2 100 100, sof 3]) @?= Just (254, 254)
        imageResolution (jpegOf [jfif 0 1 1, sof 3]) @?= Nothing
        imageResolution (jpegOf [sof 3]) @?= Nothing,
      testCase "root ADR 0527: a density of 0 is no resolution" $ do
        imageResolution (jpegOf [jfif 1 0 300, sof 3]) @?= Nothing
        imageResolution (png [ihdr 3 2 8 0 0, chunk "pHYs" (be32 0 <> be32 2835 <> BS.pack [1]), idat [0, 1, 2, 3, 0, 4, 5, 6]]) @?= Nothing
    ]
  where
    -- the APP0 of JFIF 1.02: its unit and its densities
    jfif :: Word8 -> Int -> Int -> (Word8, ByteString)
    jfif unit x y = (0xE0, "JFIF\0" <> BS.pack [1, 2, unit, fromIntegral (x `shiftR` 8), fromIntegral x, fromIntegral (y `shiftR` 8), fromIntegral y, 0, 0])

-- ------------------------------------------------------------------ hostile images

-- | The result of reading, fully evaluated; an exception is a failure.
total :: ByteString -> IO (Either String ByteString)
total b = do
  r <- try (evaluate (forceResult (readImage b)))
  case r of
    Left (e :: SomeException) -> assertFailure ("readImage threw: " <> show e)
    Right x -> pure x
  where
    forceResult = \case
      Left e -> length e `seq` Left e
      Right img -> BS.length (imgData img) `seq` maybe () (`seq` ()) (imgIcc img) `seq` Right (imgData img)

-- | A zlib stream of n zero bytes, made lazily.
zeros :: Int -> ByteString
zeros n = BL.toStrict (Z.compress (BL.replicate (fromIntegral n) 0))

-- | Bytes allocated by an action (GHC.Stats; the suite runs with -T).
allocatedBy :: IO a -> IO (a, Integer)
allocatedBy act = do
  enabled <- getRTSStatsEnabled
  if not enabled
    then assertFailure "the test suite needs +RTS -T"
    else do
      before <- allocated_bytes <$> getRTSStats
      x <- act
      afterAct <- allocated_bytes <$> getRTSStats
      pure (x, toInteger (afterAct - before))

hostileTests :: TestTree
hostileTests =
  testGroup
    "hostile images end, without exceptions and within limits (docs/adr ADR 0035)"
    [ testCase "alpha with a bit depth under 8 is an error, not an endless list"
        $ withinTimeLimits hangLimits
        $ total (png [ihdr 2 1 4 6 0, idat [0, 0, 0, 0, 0]]) >>= (@?= Left "PNG のビット深度が色の種類に合いません"),
      testCase "a bit depth the colour type does not allow is an error" $
        total (png [ihdr 1 1 16 3 0, chunk "PLTE" (BS.pack [1, 2, 3]), idat [0, 0, 0]]) >>= (@?= Left "PNG のビット深度が色の種類に合いません"),
      testCase "an IHDR shorter than 13 bytes is an error" $
        total (png [chunk "IHDR" (be32 1 <> be32 1 <> BS.pack [8]), idat [0, 0]]) >>= (@?= Left "PNG の IHDR が壊れています"),
      testCase "a width or height of 0 is an error" $
        total (png [ihdr 0 1 8 0 0, idat [0]]) >>= (@?= Left "PNG の IHDR が壊れています"),
      testCase "a size that overflows Int is too large, at once"
        $ withinTimeLimits hangLimits
        $ total (png [ihdr 0x7FFFFFFF 0x7FFFFFFF 16 6 0, idat [0, 0]]) >>= (@?= Left "PNG の画像が大きすぎます"),
      testCase "more than 512 MiB of samples is too large" $
        total (png [ihdr 30000 30000 16 6 0, idat [0, 0]]) >>= (@?= Left "PNG の画像が大きすぎます"),
      -- 32768 rows of a filter byte and 16383 samples: exactly 2^29 bytes (docs/adr ADR 0068)
      testCase "exactly 512 MiB of filtered samples is not too large (docs/adr ADR 0068)" $
        total (png [ihdr 16383 32768 8 0 0, idat [0, 0]]) >>= (@?= Left "PNG の画素のデータが足りません"),
      testCase "one row beyond 512 MiB of filtered samples is too large (docs/adr ADR 0068)" $
        total (png [ihdr 16383 32769 8 0 0, idat [0, 0]]) >>= (@?= Left "PNG の画像が大きすぎます"),
      testCase "an IDAT that is not zlib is an error" $
        total (png [ihdr 1 1 8 0 0, chunk "IDAT" "not zlib at all"]) >>= (@?= Left "PNG の画素のデータを展開できません"),
      testCase "an IDAT that inflates to 64 MiB is read only as far as the image needs" $ do
        let bomb = png [ihdr 1 1 8 0 0, chunk "IDAT" (zeros (64 * 1024 * 1024))]
        _ <- evaluate (BS.length bomb)
        (r, bytes) <- allocatedBy (total bomb)
        r @?= Right (BS.pack [0])
        assertBool ("allocated " <> show bytes) (bytes < 16 * 1024 * 1024),
      testCase "an ICC profile that inflates beyond 32 MiB is an error" $ do
        let iccp = chunk "iCCP" ("p\0\0" <> zeros (64 * 1024 * 1024))
        total (png [ihdr 1 1 8 0 0, iccp, idat [0, 0]]) >>= (@?= Left "PNG の ICC プロファイルが大きすぎます"),
      testCase "an ICC profile that inflates to exactly 32 MiB is read (docs/adr ADR 0068)" $ do
        let iccp = chunk "iCCP" ("p\0\0" <> zeros (32 * 1024 * 1024))
        total (png [ihdr 1 1 8 0 0, iccp, idat [0, 0]]) >>= (@?= Right (BS.pack [0])),
      testCase "an ICC profile that inflates to 32 MiB and one byte is an error (docs/adr ADR 0068)" $ do
        let iccp = chunk "iCCP" ("p\0\0" <> zeros (32 * 1024 * 1024 + 1))
        total (png [ihdr 1 1 8 0 0, iccp, idat [0, 0]]) >>= (@?= Left "PNG の ICC プロファイルが大きすぎます"),
      testCase "an ICC profile that is not zlib is an error" $
        total (png [ihdr 1 1 8 0 0, chunk "iCCP" "p\0\0garbage", idat [0, 0]]) >>= (@?= Left "PNG の ICC プロファイルを展開できません"),
      testCase "a JPEG SOF shorter than 6 bytes is an error" $
        total (jpegOf [(0xC0, BS.pack [8, 0, 1])]) >>= (@?= Left "JPEG の SOF が壊れています"),
      testCase "a JPEG APP2 ICC piece shorter than 14 bytes is left out" $ do
        r <- try (evaluate (fmap imgIcc (readImage (jpegOf [(0xE2, "ICC_PROFILE\0"), sof 3]))))
        case r of
          Left (e :: SomeException) -> assertFailure ("readImage threw: " <> show e)
          Right x -> x @?= Right Nothing
    ]

-- ------------------------------------------------------------------ the width of Int

{- | I7 (docs/adr ADR 0247): the IHDR is taken when, and only when, its
width and height are from 1 to 2^31 - 1; a chunk longer than the bytes
left is cut short, whatever its length, and reading it ends.
-}
intWidthTests :: TestTree
intWidthTests =
  testGroup
    "I7: the IHDR and the length of a chunk, independent of the width of Int (docs/adr ADR 0247)"
    ( [ testCase ("I7: an IHDR of width " <> show w <> " is " <> if ok then "taken" else "refused") $ do
          r <- total (png [ihdr w 1 8 0 0, idat [0, 0]])
          if ok then assertBool (show r) (r /= Left ihdrBroken) else r @?= Left ihdrBroken
      | (w, ok) <- [(0, False), (1, True), (2 ^ (31 :: Int) - 1, True), (2 ^ (31 :: Int), False), (2 ^ (32 :: Int) - 1, False)]
      ]
        <> [ testCase ("I7: an IHDR of height " <> show h <> " is " <> if ok then "taken" else "refused") $ do
               r <- total (png [ihdr 1 h 8 0 0, idat [0, 0]])
               if ok then assertBool (show r) (r /= Left ihdrBroken) else r @?= Left ihdrBroken
           | (h, ok) <- [(0, False), (1, True), (2 ^ (31 :: Int) - 1, True), (2 ^ (31 :: Int), False), (2 ^ (32 :: Int) - 1, False)]
           ]
        <> [ testCase "I7: a chunk as long as the bytes left is read" $ do
               r <- total (lastChunk 5 5)
               r @?= Right (BS.pack [0])
           ]
        <> [ testCase ("I7: a chunk of length " <> show n <> ", longer than the bytes left, is cut short, within the time limits") $ do
               r <- withinTimeLimits hangLimits (total (lastChunk n 5))
               r @?= Left "PNG のチャンクが途中で切れています"
           | n <- [6, 2 ^ (31 :: Int), 2 ^ (32 :: Int) - 13, 2 ^ (32 :: Int) - 1]
           ]
    )
  where
    ihdrBroken = "PNG の IHDR が壊れています"
    -- a 1×1 grey PNG and, last, a chunk whose length says n and that has k bytes after its name, without a CRC
    lastChunk n k = pngSignature <> ihdr 1 1 8 0 0 <> idat [0, 0] <> be32 n <> "tEXt" <> BS.replicate k 0x41
