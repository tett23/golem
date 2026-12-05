{- | The cmap records kept by the FreeType-style interface (root ADR
0238) and Golem's missing-glyph behavior when a trimmed array extends
past the whole cmap table (root ADR 0581).

The format 6 case uses the same corrupted Noto Serif JP font as
broken-cmap in scripts/wasm/compare.sh. In the format 10 case, a format
12 record supplies the nominal glyph while the other record tests the
bounds of the trimmed array.
-}
module CmapSpec (cmapTests) where

import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Word (Word8)
import Foreign.C.Types (CInt (..), CSize (..))
import Foreign.Ptr (Ptr, castPtr)
import Golem.Font (Font, fontBytes, glyphMetrics, loadFont, shapeRequest, shapeUnits)
import Test.Tasty hiding (after)
import Test.Tasty.HUnit

foreign import ccall safe "golem_test_num_charmaps" c_numCharmaps :: Ptr Word8 -> CSize -> IO CInt

-- | The FreeType-compatible charmap count, or -1 for an unreadable font.
numCharmaps :: ByteString -> IO Int
numCharmaps b = unsafeUseAsCStringLen b $ \(p, n) -> fromIntegral <$> c_numCharmaps (castPtr p) (fromIntegral n)

-- | The cmap subtables, by their format and their offset from the start of the file.
subtables :: ByteString -> [(Int, Int)]
subtables font =
  [ (be16 o, o)
  | Just cmap <- [cmapOffset font],
    k <- [0 .. be16 (cmap + 2) - 1],
    let o = cmap + be32 (cmap + 4 + 8 * k + 4)
  ]
  where
    be16 = decode16 font
    be32 = decode32 font

decode16 :: ByteString -> Int -> Int
decode16 font i = fromIntegral (BS.index font i) `shiftL` 8 .|. fromIntegral (BS.index font (i + 1))

decode32 :: ByteString -> Int -> Int
decode32 font i = decode16 font i `shiftL` 16 .|. decode16 font (i + 2)

cmapOffset :: ByteString -> Maybe Int
cmapOffset font =
  lookup
    "cmap"
    [(BS.take 4 (BS.drop r font), decode32 font (r + 8)) | k <- [0 .. decode16 font 4 - 1], let r = 12 + 16 * k]

{- | A preferred format 12 with glyph 1 at U+0041, and a second encoding
with one glyph in format 10. Its count occupies bytes 64 through 67.
-}
format10Cmap :: ByteString
format10Cmap =
  BS.concat
    [ BS.pack [0, 0, 0, 2, 0, 1, 0, 1, 0, 0, 0, 48, 0, 3, 0, 10, 0, 0, 0, 20],
      BS.pack [0, 12, 0, 0, 0, 0, 0, 28, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 65, 0, 0, 0, 65, 0, 0, 0, 1],
      BS.pack [0, 10, 0, 0, 0, 0, 0, 22, 0, 0, 0, 0, 0, 0, 0, 65, 0, 0, 0, 1, 0, 1]
    ]

writeBytes :: Int -> ByteString -> ByteString -> ByteString
writeBytes off replacement font =
  BS.take off font <> replacement <> BS.drop (off + BS.length replacement) font

load :: ByteString -> IO Font
load bytes = loadFont bytes >>= either (assertFailure . show) pure

-- | The font with the two bytes at an offset replaced.
poke2 :: Int -> (Word8, Word8) -> ByteString -> ByteString
poke2 at (a, b) = writeBytes at (BS.pack [a, b])

-- | The offset of a field of the first subtable of the format.
field :: Int -> Int -> ByteString -> Maybe Int
field format off font = case [o | (f, o) <- subtables font, f == format] of
  o : _ -> Just (o + off)
  [] -> Nothing

cmapTests :: FilePath -> TestTree
cmapTests notoPath =
  testGroup
    "the cmap subtables that FreeType refuses (docs/adr/0238)"
    [ testCase "I3: the format 6 subtable broken as broken-cmap breaks it is left out: one charmap less" $ do
        noto <- BS.readFile notoPath
        -- entryCount of the format 6 subtable, which compare.sh sets to FF FF
        field 6 8 noto @?= Just 30205
        BS.unpack (BS.take 2 (BS.drop 30205 noto)) @?= [0x00, 0x01]
        before <- numCharmaps noto
        after <- numCharmaps (poke2 30205 (0xFF, 0xFF) noto)
        (before, after) @?= (6, 5),
      testCase "I3: a broken format 4 subtable, to which two encoding records point, is left out twice" $ do
        noto <- BS.readFile notoPath
        -- segCountX2 of the format 4 subtable
        at <- maybe (assertFailure "no format 4 subtable") pure (field 4 6 noto)
        before <- numCharmaps noto
        after <- numCharmaps (poke2 at (0xFF, 0xFE) noto)
        (before, after) @?= (6, 4),
      testCase "root ADR 0581 A1: a format 6 array outside cmap disables shaping through cmap" $ do
        noto <- BS.readFile notoPath
        at <- maybe (assertFailure "no format 6 subtable") pure (field 6 8 noto)
        let invalid = poke2 at (0xFF, 0xFF) noto
        healthy <- load noto
        broken <- load invalid
        let request = shapeRequest "\xFE45"
            shaped font = [gid | (gid, _, _) <- shapeUnits font request]
        case shaped healthy of
          [gid] | gid > 0 -> glyphMetrics broken gid @?= glyphMetrics healthy gid
          actual -> assertFailure ("sesame is missing from the healthy font: " <> show actual)
        shaped broken @?= [0]
        fontBytes broken @?= invalid,
      testCase "root ADR 0581 A1: a format 10 array outside cmap disables shaping through cmap" $ do
        noto <- BS.readFile notoPath
        off <- maybe (assertFailure "no cmap table") pure (cmapOffset noto)
        let valid = writeBytes off format10Cmap noto
            invalid = writeBytes (off + 64) (BS.replicate 4 0xFF) valid
            shaped font = [gid | (gid, _, _) <- shapeUnits font (shapeRequest "AA")]
        healthy <- load valid
        broken <- load invalid
        shaped healthy @?= [1, 1]
        shaped broken @?= [0, 0]
        fontBytes broken @?= invalid
    ]
