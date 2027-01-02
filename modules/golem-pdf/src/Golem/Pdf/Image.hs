{- | Images for PDF (golem-pdf ADR 0001). JPEG is embedded as is
(DCTDecode); PNG pixels are taken out and compressed again with Flate.
ICC profiles are kept; Golem never converts image colours. Reading is
total and bounded (docs/adr ADR 0035): no input makes it throw or run
without end, and nothing is inflated beyond what the image needs.
-}
module Golem.Pdf.Image
  ( ImageData (..),
    Alpha (..),
    ColorSpace (..),
    readImage,
    imageDimensions,
    imageResolution,
    unfilterPng,
    inflateUpTo,
    flate,
  )
where

import Codec.Compression.Zlib qualified as Z
import Codec.Compression.Zlib.Internal qualified as ZI
import Control.DeepSeq (NFData)
import Control.Monad (mfilter)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Int (Int64)
import Data.List (sortOn)
import Data.Word (Word8)
import GHC.Generics (Generic)
import Golem.Pdf.Swatch (Overprint, SpotInk)
import Golem.Syntax.SameKey (SameKey)

data ColorSpace
  = CsGray
  | CsRgb
  | CsCmyk
  | -- | palette entries (RGB triples) and bits per index
    CsIndexed !ByteString
  | {- | the plates of a figure in the single colour of a swatch of plates, a
    sample each, and the overprint of the swatch (root ADR 0837)
    -}
    CsInks ![SpotInk] !Overprint
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A soft mask: DeviceGray samples, one per pixel (golem-pdf ADR 0014).
data Alpha = Alpha
  { alphaBits :: !Int,
    alphaSamples :: !ByteString
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data ImageData = ImageData
  { imgWidth :: !Int,
    imgHeight :: !Int,
    imgBits :: !Int,
    imgColor :: !ColorSpace,
    imgIcc :: !(Maybe ByteString),
    -- | the stream data: JPEG bytes (DCT) or raw samples (to be Flate-compressed)
    imgData :: !ByteString,
    imgDct :: !Bool,
    -- | Adobe CMYK JPEGs store inverted values
    imgInvertedCmyk :: !Bool,
    -- | the soft mask of PNG: the alpha channel (colour types 4 and 6) or tRNS (golem-pdf ADR 0014), none when every pixel is opaque (golem-pdf ADR 0025)
    imgAlpha :: !(Maybe Alpha)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

readImage :: ByteString -> Either String ImageData
readImage b
  | BS.take 2 b == BS.pack [0xFF, 0xD8] = readJpeg b
  | BS.take 8 b == BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] = readPng b
  | otherwise = Left "JPEG と PNG 以外の画像は使えません"

-- | Width and height without inflating PNG samples or decoding JPEG coefficients.
imageDimensions :: ByteString -> Either String (Int, Int)
imageDimensions b
  | BS.take 2 b == BS.pack [0xFF, 0xD8] = (\i -> (imgWidth i, imgHeight i)) <$> readJpeg b
  | BS.take 8 b == BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] =
      pngChunks (BS.drop 8 b) >>= pngHeader >>= pngDimensions
  | otherwise = Left "JPEG と PNG 以外の画像は使えません"

{- | The resolution of a PNG or JPEG image in pixels per inch, across and
down (root ADR 0527): of pHYs in pixels per metre, or of the density of the
APP0 of JFIF in dots per inch or per centimetre. None for an image
without them, with no unit (a ratio of the pixels alone) or with a density
of 0, and for another image.
-}
imageResolution :: ByteString -> Maybe (Rational, Rational)
imageResolution b
  | BS.take 2 b == BS.pack [0xFF, 0xD8] = jfifDensity 2
  | BS.take 8 b == BS.pack [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] = case lookup "pHYs" =<< either (const Nothing) Just (pngChunks (BS.drop 8 b)) of
      Just d | BS.length d >= 9, BS.index d 8 == 1 -> positive (perMetre (be32 d 0), perMetre (be32 d 4))
      _ -> Nothing
  | otherwise = Nothing
  where
    perMetre n = fromIntegral n * 254 / 10000
    positive (x, y) = if x > 0 && y > 0 then Just (x, y) else Nothing
    -- the APP0 of JFIF among the segments before the image data
    jfifDensity i
      | i + 4 > BS.length b || BS.index b i /= 0xFF = Nothing
      | m == 0xD9 || m == 0xDA = Nothing
      | m == 0xE0 && BS.take 5 seg == "JFIF\0" && BS.length seg >= 12 =
          let x = fromIntegral (be16 seg 8)
              y = fromIntegral (be16 seg 10)
           in case BS.index seg 7 of
                1 -> positive (x, y)
                2 -> positive (x * 254 / 100, y * 254 / 100)
                _ -> Nothing
      | otherwise = jfifDensity (i + 2 + len)
      where
        m = BS.index b (i + 1)
        len = be16 b (i + 2)
        seg = BS.take (len - 2) (BS.drop (i + 4) b)

be16 :: ByteString -> Int -> Int
be16 b i = fromIntegral (BS.index b i) `shiftL` 8 .|. fromIntegral (BS.index b (i + 1))

{- | An unsigned 32-bit integer, as an 'Int64' on every target: in wasm32,
whose 'Int' is 32 bits, 2^31 and more would be negative (docs/adr ADR
0247).
-}
be32 :: ByteString -> Int -> Int64
be32 b i = fromIntegral (be16 b i) `shiftL` 16 .|. fromIntegral (be16 b (i + 2))

-- ------------------------------------------------------------------ JPEG

readJpeg :: ByteString -> Either String ImageData
readJpeg b = go 2 Nothing [] False
  where
    go i sof iccs adobe
      | i + 4 > BS.length b = finish sof iccs adobe
      | BS.index b i /= 0xFF = Left "JPEG のマーカーが壊れています"
      | otherwise =
          let m = BS.index b (i + 1)
           in if m == 0xD9 || m == 0xDA
                then finish sof iccs adobe
                else
                  let len = be16 b (i + 2)
                      seg = BS.take (len - 2) (BS.drop (i + 4) b)
                      sof' = if isSof m then Just seg else sof
                      iccs' = if m == 0xE2 && BS.length seg >= 14 && BS.take 12 seg == "ICC_PROFILE\0" then (BS.index seg 12, BS.drop 14 seg) : iccs else iccs
                      adobe' = adobe || (m == 0xEE && BS.take 5 seg == "Adobe")
                   in go (i + 2 + len) sof' iccs' adobe'
    isSof m = m >= 0xC0 && m <= 0xCF && m `notElem` [0xC4, 0xC8, 0xCC]
    finish Nothing _ _ = Left "JPEG の SOF が見つかりません"
    finish (Just sof) _ _ | BS.length sof < 6 = Left "JPEG の SOF が壊れています"
    finish (Just sof) iccs adobe = do
      let bits = fromIntegral (BS.index sof 0)
          h = be16 sof 1
          w = be16 sof 3
          comps = BS.index sof 5
      cs <- case comps of
        1 -> Right CsGray
        3 -> Right CsRgb
        4 -> Right CsCmyk
        _ -> Left "JPEG の色の成分の数が不正です"
      let icc = if null iccs then Nothing else Just (BS.concat (map snd (sortOn fst iccs)))
      Right (ImageData w h bits cs icc b True (adobe && cs == CsCmyk) Nothing)

-- ------------------------------------------------------------------ PNG

-- | The most bytes of filtered samples a PNG may have: 512 MiB (docs/adr ADR 0035).
maxPngBytes :: Integer
maxPngBytes = 2 ^ (29 :: Int)

-- | The most bytes an ICC profile in iCCP may inflate to: 32 MiB (docs/adr ADR 0035).
maxIccBytes :: Int
maxIccBytes = 32 * 1024 * 1024

readPng :: ByteString -> Either String ImageData
readPng b = do
  chunks <- pngChunks (BS.drop 8 b)
  ihdr <- pngHeader chunks
  (w, h) <- pngDimensions ihdr
  let depth = fromIntegral (BS.index ihdr 8) :: Int
      ctype = BS.index ihdr 9
      interlace = BS.index ihdr 12
      idat = BS.concat [d | (n, d) <- chunks, n == "IDAT"]
  icc <- case lookup "iCCP" chunks of
    Nothing -> Right Nothing
    Just c ->
      let rest = BS.drop 1 (BS.dropWhile (/= 0) c)
       in case inflateUpTo (maxIccBytes + 1) (BS.drop 1 rest) of
            Left _ -> Left "PNG の ICC プロファイルを展開できません"
            Right p
              | BS.length p > maxIccBytes -> Left "PNG の ICC プロファイルが大きすぎます"
              | otherwise -> Right (Just p)
  if interlace /= 0
    then Left "インターレースの PNG は使えません"
    else do
      (channels, cs) <- case ctype of
        0 -> Right (1, CsGray)
        2 -> Right (3, CsRgb)
        3 -> maybe (Left "PNG のパレットがありません") (\p -> Right (1, CsIndexed p)) (lookup "PLTE" chunks)
        4 -> Right (2, CsGray)
        6 -> Right (4, CsRgb)
        _ -> Left "PNG の色の種類が不正です"
      if depth `notElem` allowedDepths ctype
        then Left "PNG のビット深度が色の種類に合いません"
        else Right ()
      trns <- pngTrns ctype depth cs [d | (n, d) <- chunks, n == "tRNS"]
      -- the size in Integer, so that it cannot overflow (docs/adr ADR 0035)
      let rowBytesI = (toInteger w * toInteger channels * toInteger depth + 7) `div` 8
          needed = toInteger h * (rowBytesI + 1)
      if needed > maxPngBytes
        then Left "PNG の画像が大きすぎます"
        else Right ()
      -- the alpha plane of tRNS is a byte a pixel (golem-pdf ADR 0014)
      case trns of
        Just _ | toInteger w * toInteger h > maxTrnsPixels -> Left "tRNS を持つ PNG の画素が多すぎます"
        _ -> Right ()
      let rowBytes = fromInteger rowBytesI
          bpp = max 1 ((channels * depth) `div` 8)
      -- only as many bytes as the rows need are inflated
      raw <- either (const (Left "PNG の画素のデータを展開できません")) Right (inflateUpTo (fromInteger needed) idat)
      pixels <- unfilterPng bpp rowBytes h raw
      let hasAlpha = ctype == 4 || ctype == 6
          sampleBytes = depth `div` 8
          (color, alpha)
            | hasAlpha =
                let px = channels * sampleBytes
                    colorBytes = (channels - 1) * sampleBytes
                    split i = (BS.take colorBytes (BS.drop i pixels), BS.take sampleBytes (BS.drop (i + colorBytes) pixels))
                    parts = [split i | i <- [0, px .. BS.length pixels - px]]
                    -- in place, up to the first sample below the maximum (golem-pdf ADR 0025)
                    opaqueFrom i = i >= BS.length pixels || (BS.all (== 255) (snd (split i)) && opaqueFrom (i + px))
                 in (BS.concat (map fst parts), if opaqueFrom 0 then Nothing else Just (Alpha depth (BS.concat (map snd parts))))
            | otherwise = (pixels, mfilter (not . BS.all (== 255) . alphaSamples) (trnsAlpha w h depth channels rowBytes pixels <$> trns))
      Right (ImageData w h depth cs icc color False False alpha)

pngHeader :: [(ByteString, ByteString)] -> Either String ByteString
pngHeader chunks = maybe (Left "PNG の IHDR がありません") Right (lookup "IHDR" chunks)

-- | Inspect the width and height as Int64 before converting to Int (docs/adr ADR 0247).
pngDimensions :: ByteString -> Either String (Int, Int)
pngDimensions ihdr
  | BS.length ihdr < 13 || invalid w || invalid h = Left "PNG の IHDR が壊れています"
  | otherwise = Right (fromIntegral w, fromIntegral h)
  where
    w = be32 ihdr 0
    h = be32 ihdr 4
    invalid size = size <= 0 || size > 0x7FFFFFFF

-- | The most pixels a PNG with tRNS may have: 2^29 (golem-pdf ADR 0014).
maxTrnsPixels :: Integer
maxTrnsPixels = 2 ^ (29 :: Int)

-- | What tRNS says: the alpha of each palette index, or the one transparent colour.
data Trns
  = TrnsPalette !ByteString
  | TrnsKey ![Int]

{- | The tRNS chunks of a PNG, checked against the PNG specification
(11.3.1.1): one at most, none with an alpha channel, no longer than the
palette, and of the length of one colour. The key keeps only the low bits
of the bit depth, as the specification tells a decoder to.
-}
pngTrns :: Word8 -> Int -> ColorSpace -> [ByteString] -> Either String (Maybe Trns)
pngTrns ctype depth cs = \case
  [] -> Right Nothing
  [t]
    | ctype == 4 || ctype == 6 -> Left "アルファのある PNG に tRNS があります"
    | CsIndexed p <- cs -> if BS.length t > BS.length p `div` 3 then Left "PNG の tRNS がパレットより長いです" else Right (Just (TrnsPalette t))
    | ctype == 0 && BS.length t == 2 -> Right (Just (key t 1))
    | ctype == 2 && BS.length t == 6 -> Right (Just (key t 3))
    | otherwise -> Left "PNG の tRNS の長さが色の種類に合いません"
  _ -> Left "PNG に tRNS が二つ以上あります"
  where
    key t n = TrnsKey [be16 t (2 * i) .&. (2 ^ depth - 1) | i <- [0 .. n - 1]]

{- | The alpha plane of tRNS, 8 bits a pixel: the palette alpha of each
index (255 beyond tRNS), or 0 where every sample equals the key and 255
elsewhere. Samples are compared at their own depth, 16 bits included;
the padding bits at the end of a row are never read.
-}
trnsAlpha :: Int -> Int -> Int -> Int -> Int -> ByteString -> Trns -> Alpha
trnsAlpha w h depth channels rowBytes pixels t = Alpha 8 (fst (BS.unfoldrN (w * h) (\i -> Just (alphaAt i, i + 1)) 0))
  where
    alphaAt i =
      let (y, x) = i `divMod` w
          samples = [sampleAt y (x * channels + c) | c <- [0 .. channels - 1]]
       in case t of
            TrnsPalette a -> case samples of
              [k] | k < BS.length a -> BS.index a k
              _ -> 255
            TrnsKey k -> if samples == k then 0 else 255
    sampleAt y s = case depth of
      16 -> be16 pixels (y * rowBytes + 2 * s)
      8 -> fromIntegral (BS.index pixels (y * rowBytes + s))
      _ ->
        let bit = s * depth
            byte = fromIntegral (BS.index pixels (y * rowBytes + bit `div` 8)) :: Int
         in (byte `shiftR` (8 - depth - bit `mod` 8)) .&. (2 ^ depth - 1)

-- | The bit depths the PNG specification allows for each colour type.
allowedDepths :: Word8 -> [Int]
allowedDepths = \case
  0 -> [1, 2, 4, 8, 16]
  2 -> [8, 16]
  3 -> [1, 2, 4, 8]
  4 -> [8, 16]
  6 -> [8, 16]
  _ -> []

{- | Flate (zlib) at level 9, the highest. The level decides the bytes of
every compressed stream of the output, so there is one place for it.
-}
flate :: ByteString -> ByteString
flate = BL.toStrict . Z.compressWith Z.defaultCompressParams {Z.compressLevel = Z.compressionLevel 9} . BL.fromStrict

{- | At most @limit@ bytes of a zlib stream, inflating no further; Left when
the stream is broken before that. A stream that ends early gives what it
has.
-}
inflateUpTo :: Int -> ByteString -> Either String ByteString
inflateUpTo limit input = go 0 [] stream
  where
    stream =
      ZI.foldDecompressStreamWithInput
        Chunk
        (const End)
        (Broken . show)
        (ZI.decompressST ZI.zlibFormat ZI.defaultDecompressParams)
        (BL.fromStrict input)
    go n acc = \case
      _ | n >= limit -> Right (BS.take limit (BS.concat (reverse acc)))
      Chunk c rest -> go (n + BS.length c) (c : acc) rest
      End -> Right (BS.concat (reverse acc))
      Broken e -> Left e

-- | The output of inflating, as far as it is read.
data Inflated = Chunk !ByteString Inflated | End | Broken String

pngChunks :: ByteString -> Either String [(ByteString, ByteString)]
pngChunks b
  | BS.length b < 12 = Right []
  | otherwise =
      -- the length compared as Int64 with the bytes left, so that one of 2^31 or more is cut short in wasm32 too (docs/adr ADR 0247)
      let len64 = be32 b 0
          name = BS.take 4 (BS.drop 4 b)
       in if len64 > fromIntegral (BS.length b - 8)
            then Left "PNG のチャンクが途中で切れています"
            else
              let len = fromIntegral len64
                  dat = BS.take len (BS.drop 8 b)
               in if name == "IEND" then Right [] else ((name, dat) :) <$> pngChunks (BS.drop (12 + len) b)

-- | Reverses the PNG scanline filters (None, Sub, Up, Average, Paeth).
unfilterPng :: Int -> Int -> Int -> ByteString -> Either String ByteString
unfilterPng bpp rowBytes h raw
  | BS.length raw < h * (rowBytes + 1) = Left "PNG の画素のデータが足りません"
  | otherwise = Right (BS.concat (reverse (snd (foldl' row (BS.replicate rowBytes 0, []) [0 .. h - 1]))))
  where
    row (prev, acc) y =
      let off = y * (rowBytes + 1)
          ftype = BS.index raw off
          line = BS.take rowBytes (BS.drop (off + 1) raw)
          out = decode ftype prev line
       in (out, out : acc)
    decode :: Word8 -> ByteString -> ByteString -> ByteString
    decode ftype prev line = BS.pack (reverse (foldl' go [] [0 .. rowBytes - 1]))
      where
        go done i =
          let x = BS.index line i
              a = if i >= bpp then done !! (bpp - 1) else 0
              b' = BS.index prev i
              c = if i >= bpp then BS.index prev (i - bpp) else 0
              v = case ftype of
                1 -> x + a
                2 -> x + b'
                3 -> x + fromIntegral ((fromIntegral a + fromIntegral b' :: Int) `div` 2)
                4 -> x + paeth a b' c
                _ -> x
           in v : done
    paeth :: Word8 -> Word8 -> Word8 -> Word8
    paeth a b c =
      let p = fromIntegral a + fromIntegral b - fromIntegral c :: Int
          pa = abs (p - fromIntegral a)
          pb = abs (p - fromIntegral b)
          pc = abs (p - fromIntegral c)
       in if pa <= pb && pa <= pc then a else if pb <= pc then b else c
