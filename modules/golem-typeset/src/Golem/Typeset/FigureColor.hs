-- | Monochrome figure colours shared by raster and PDF import (root ADR 0403), in process colour or on plates (root ADR 0837).
module Golem.Typeset.FigureColor
  ( Cmyk,
    FigureTint (..),
    tintInks,
    tintColor,
    tintSpots,
    tintRaster,
    seeThrough,
    RasterKind (..),
    RasterAnalysis (..),
    analyzeRaster,
    safeAnalyzeRaster,
    safeRecolorRasterBytes,
    guardColorConversion,
    forceRasterAnalysis,
    forceImportedPage,
    recolorRasterBytes,
    rgbTone,
    checkJpegFrames,
    decodeDct,
    validateSamples,
    sampleAt,
  )
where

import Codec.Picture.Png qualified as Png
import Codec.Picture.Types qualified as J
import Control.Exception (SomeAsyncException, SomeException, evaluate, fromException, tryJust)
import Control.Monad (unless)
import Data.Bits (shiftR, (.&.))
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Maybe (isJust)
import Data.Ratio (denominator, numerator)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector.Storable qualified as V
import Golem.Color qualified as Color
import Golem.Doc.Drawing qualified as D
import Golem.Pdf qualified as P
import Golem.Pdf.Object (ObjOf (..))
import Golem.Typeset.JpegFrames (JpegFrameInfo (..), checkJpegFrames, inspectJpegFrames, maxColorBytes)
import Golem.Typeset.PdfDct (DctSamples (..), PdfDctSpec (..), decodePdfDct)

-- | The selected swatch, each component as a percentage from zero to one hundred.
type Cmyk = (Int, Int, Int, Int)

{- | What a single-colour figure is painted with (root ADR 0837): the process
colour of the swatch, or the plates of a swatch of plates in the PDF for
print, in the order of their names. One of the plates painted in a PDF of its
own is an amount, up to 65535, of the black of DeviceCMYK (root ADR 0840).
-}
data FigureTint = Process !Cmyk | Plates !D.PrintInks | PlateBlack !Int
  deriving stock (Eq, Show)

{- | The inks of a tone from 0, black, to 1, white, each from 0 to 1: the
swatch at black and none at white, in proportion between them.
-}
tintInks :: FigureTint -> Rational -> [Rational]
tintInks tint brightness = case tint of
  Process swatch -> let (c, m, y, k) = Color.tintPercent swatch brightness in [c, m, y, k]
  Plates inks -> [plate amount | (_, _, amount) <- D.piPlates inks]
  PlateBlack amount -> [0, 0, 0, plate amount]
  where
    plate amount = fromIntegral amount / 65535 * (1 - brightness)

-- | The colour space of an image in a tint.
tintColor :: FigureTint -> P.ColorSpace
tintColor = \case
  Process _ -> P.CsCmyk
  PlateBlack _ -> P.CsCmyk
  Plates inks -> P.CsInks (tintSpots inks) (P.Overprint (D.piOverprintStroke inks) (D.piOverprintFill inks) (D.piOverprintMode inks))

tintSpots :: D.PrintInks -> [P.SpotInk]
tintSpots inks = [P.SpotInk name alternate | (name, alternate, _) <- D.piPlates inks]

data RasterKind
  = Unpainted
  | Grayscale
  | SolidRgb !(Rational, Rational, Rational)
  | SolidCmyk !(Rational, Rational, Rational, Rational)
  | -- | One colour of a CIE-based space (root ADR 0425): the space's identity and the clipped components.
    SolidOther !Text ![Rational]
  | Multicolor
  deriving stock (Eq, Show)

data RasterAnalysis = RasterAnalysis
  { raKind :: !RasterKind,
    -- | Converted uncompressed pixels, DeviceCMYK or of plates, with dimensions and alpha unchanged.
    raImage :: !(Maybe P.ImageData)
  }
  deriving stock (Eq, Show)

-- | A pixel's exact components and their common maximum sample value.
data Pixel = Gray !Int !Int | Rgb !Int !Int !Int !Int | Cmyk !Int !Int !Int !Int !Int | InvalidPixel
  deriving stock (Eq)

data Seen = NoPixels | Grays | One !Pixel | Many

analyzeRaster :: Cmyk -> P.ImageData -> Either Text RasterAnalysis
analyzeRaster = tintRaster . Process

-- | A raster in a tint, when it is a single colour or gray.
tintRaster :: FigureTint -> P.ImageData -> Either Text RasterAnalysis
tintRaster tint image = (\recolored -> RasterAnalysis (rrKind recolored) (rrImage recolored)) <$> recolorRaster tint image

-- | Catch synchronous codec failures while forcing every returned raster buffer.
safeAnalyzeRaster :: FigureTint -> P.ImageData -> IO (Either Text RasterAnalysis)
safeAnalyzeRaster tint image = guardColorConversion forceRasterAnalysis (tintRaster tint image)

safeRecolorRasterBytes :: Cmyk -> BS.ByteString -> IO (Either Text (Maybe (P.ImageData, BS.ByteString)))
safeRecolorRasterBytes swatch bytes = guardColorConversion forceChanged (recolorRasterBytes swatch bytes)
  where
    forceChanged Nothing = ()
    forceChanged (Just (image, png)) = forceImage image `seq` BS.length png `seq` ()

-- | Evaluation stays inside the boundary; cancellation and other asynchronous exceptions propagate.
guardColorConversion :: (a -> ()) -> Either Text a -> IO (Either Text a)
guardColorConversion force result = do
  caught <- tryJust synchronous (evaluate evaluated)
  pure $ case caught of
    Left _ -> Left "図版の色変換中に復号処理が失敗しました"
    Right value -> value
  where
    synchronous :: SomeException -> Maybe SomeException
    synchronous problem = case (fromException problem :: Maybe SomeAsyncException) of
      Just _ -> Nothing
      Nothing -> Just problem
    evaluated = case result of
      Left why -> T.length why `seq` Left why
      Right value -> force value `seq` Right value

forceRasterAnalysis :: RasterAnalysis -> ()
forceRasterAnalysis analysis = forceKind (raKind analysis) `seq` maybe () forceImage (raImage analysis)
  where
    forceKind (SolidRgb (r, g, b)) = tone r `seq` tone g `seq` tone b
    forceKind (SolidCmyk (c, m, y, k)) = tone c `seq` tone m `seq` tone y `seq` tone k
    forceKind (SolidOther key values) = T.length key `seq` foldr (\value rest -> tone value `seq` rest) () values
    forceKind other = other `seq` ()
    tone value = numerator value `seq` denominator value `seq` ()

forceImage :: P.ImageData -> ()
forceImage image = BS.length (P.imgData image) `seq` maybe () (\alpha -> BS.length (P.alphaSamples alpha) `seq` ()) (P.imgAlpha image)

-- | Force converted PDF streams and nested resources before leaving the codec boundary.
forceImportedPage :: P.ImportedPage -> ()
forceImportedPage page =
  BS.length (P.ipFile page)
    `seq` BS.length (P.ipContent page)
    `seq` box (P.ipBox page)
    `seq` size (P.ipSize page)
    `seq` object (P.ipResources page)
    `seq` maybe () object (P.ipGroup page)
    `seq` foldr (\(key, value) rest -> key `seq` object value `seq` rest) () (P.ipObjects page)
    `seq` foldr (\color rest -> case color of P.UseIcc n bytes -> n `seq` BS.length bytes `seq` rest; _ -> color `seq` rest) () (P.ipColors page)
  where
    tone value = numerator value `seq` denominator value `seq` ()
    box (a, b, c, d) = tone a `seq` tone b `seq` tone c `seq` tone d
    size (w, h) = tone w `seq` tone h
    dictionary = foldr (\(key, value) rest -> T.length key `seq` object value `seq` rest) ()
    object = \case
      ODict pairs -> dictionary pairs
      OArr values -> foldr (\value rest -> object value `seq` rest) () values
      OStream pairs bytes -> dictionary pairs `seq` BS.length bytes `seq` ()
      OStr bytes -> BS.length bytes `seq` ()
      OHex bytes -> BS.length bytes `seq` ()
      OName name -> T.length name `seq` ()
      OReal number -> T.length number `seq` ()
      OInt number -> number `seq` ()
      ORef key -> key `seq` ()
      OBool value -> value `seq` ()
      ONull -> ()

-- | Return PNG only for a figure whose colour changes. A multi-colour source is not re-encoded.
recolorRasterBytes :: Cmyk -> BS.ByteString -> Either Text (Maybe (P.ImageData, BS.ByteString))
recolorRasterBytes swatch bytes = do
  original <- either (Left . T.pack) Right (P.readImage bytes)
  recolored <- recolorRaster (Process swatch) original
  pure ((,) <$> rrImage recolored <*> ((\png -> png swatch) <$> rrPng recolored))

data Recolored = Recolored
  { rrKind :: !RasterKind,
    rrImage :: !(Maybe P.ImageData),
    -- | the PNG for the screen, made from the process colour when it is read
    rrPng :: Maybe (Cmyk -> BS.ByteString)
  }

recolorRaster :: FigureTint -> P.ImageData -> Either Text Recolored
recolorRaster tint original = do
  checkDimensions original
  image <- if P.imgDct original then decodeDct original else pure original
  validateSamples image
  seen <- scan image 0 NoPixels
  let kind = case seen of
        NoPixels -> Unpainted
        Grays -> Grayscale
        One (Rgb r g b m) -> SolidRgb (ratio r m, ratio g m, ratio b m)
        One (Cmyk c m y k top) -> SolidCmyk (ratio c top, ratio m top, ratio y top, ratio k top)
        _ -> Multicolor
  if kind == Multicolor || kind == Unpainted
    then pure (Recolored kind Nothing Nothing)
    else do
      let bits = if P.imgBits image == 16 || maybe False ((== 16) . P.alphaBits) (P.imgAlpha image) then 16 else 8
          maximumSample = 2 ^ bits - 1 :: Int
          pixels = P.imgWidth image * P.imgHeight image
          brightness pixel = if kind == Grayscale then grayValue (pixelAt image pixel) else 0
          channels = length (tintInks tint 0)
          component pixel channel = tintInks tint (brightness pixel) !! channel
          sample pixel channel = Color.quantizeEven maximumSample (component pixel channel)
          byteAt i =
            let sampleIndex = if bits == 16 then i `div` 2 else i
                value = sample (sampleIndex `div` channels) (sampleIndex `mod` channels)
             in fromIntegral (if bits == 16 && even i then value `shiftR` 8 else value .&. 255)
          size = pixels * channels * (bits `div` 8)
          bytes = fst (BS.unfoldrN size (\i -> Just (byteAt i, i + 1)) 0)
          converted = image {P.imgBits = bits, P.imgColor = tintColor tint, P.imgIcc = Nothing, P.imgData = bytes, P.imgDct = False, P.imgInvertedCmyk = False}
          rgb8 swatch pixel channel = case Color.rgb8OfTintPercent swatch (brightness pixel) of (r, g, b) -> [r, g, b] !! channel
          rgb16 swatch pixel channel = case Color.rgb16OfTintPercent swatch (brightness pixel) of (r, g, b) -> [r, g, b] !! channel
          alpha pixel = maybe maximumSample (\a -> let (v, m) = alphaAt image a pixel in Color.quantizeEven maximumSample (ratio v m)) (P.imgAlpha image)
          png8 swatch = Png.encodePng (J.Image (P.imgWidth image) (P.imgHeight image) (V.generate (pixels * 4) (\i -> if i `mod` 4 == 3 then fromIntegral (alpha (i `div` 4)) else fromIntegral (rgb8 swatch (i `div` 4) (i `mod` 4)))) :: J.Image J.PixelRGBA8)
          png16 swatch = Png.encodePng (J.Image (P.imgWidth image) (P.imgHeight image) (V.generate (pixels * 4) (\i -> if i `mod` 4 == 3 then fromIntegral (alpha (i `div` 4)) else fromIntegral (rgb16 swatch (i `div` 4) (i `mod` 4)))) :: J.Image J.PixelRGBA16)
      pure (Recolored kind (Just converted) (Just (\swatch -> BL.toStrict (if bits == 16 then png16 swatch else png8 swatch))))
  where
    scan image i seen
      | i == P.imgWidth image * P.imgHeight image = pure seen
      | maybe False ((== 0) . fst . (\a -> alphaAt image a i)) (P.imgAlpha image) = scan image (i + 1) seen
      | otherwise = case pixelAt image i of
          InvalidPixel -> Left "図版のパレットの画素が範囲外です"
          pixel -> case (seen, isGray pixel) of
            (NoPixels, True) -> scan image (i + 1) Grays
            (NoPixels, False) -> scan image (i + 1) (One pixel)
            (Grays, True) -> scan image (i + 1) Grays
            (One first, False) | pixel == first -> scan image (i + 1) seen
            _ -> pure Many

-- | Whether some pixel of an image is not opaque.
seeThrough :: P.ImageData -> Bool
seeThrough image = or [any (\pixel -> let (level, top) = alphaAt image alpha pixel in level < top) [0 .. P.imgWidth image * P.imgHeight image - 1] | Just alpha <- [P.imgAlpha image]]

ratio :: Int -> Int -> Rational
ratio = Color.sampleRatio

isGray :: Pixel -> Bool
isGray = \case
  Gray _ _ -> True
  Rgb r g b _ -> r == g && g == b
  Cmyk c m y _ _ -> c == m && m == y
  InvalidPixel -> False

grayValue :: Pixel -> Rational
grayValue = \case
  Gray g m -> ratio g m
  Rgb r _ _ m -> ratio r m
  Cmyk c _ _ k m -> Color.neutralCmykGrayRaw (ratio c m) (ratio k m)
  InvalidPixel -> 1 -- only an invisible palette pixel can reach conversion

-- | The CMYK tone is computed before the screen approximation, without intermediate rounding.
rgbTone :: Cmyk -> Rational -> (Int, Int, Int)
rgbTone = Color.rgb8OfTintPercent

checkDimensions :: P.ImageData -> Either Text ()
checkDimensions image = do
  unless (P.imgWidth image > 0 && P.imgHeight image > 0) (Left "図版の寸法が不正です")
  let bytesPerSample = if P.imgBits image > 8 || maybe False ((> 8) . P.alphaBits) (P.imgAlpha image) then 2 else 1
      size = toInteger (P.imgWidth image) * toInteger (P.imgHeight image) * 4 * bytesPerSample
  unless (size <= maxColorBytes) (Left "図版の色変換の展開後サイズが 512 MiB を超えます")

validateSamples :: P.ImageData -> Either Text ()
validateSamples image = do
  unless (P.imgBits image `elem` [1, 2, 4, 8, 16]) (Left "図版の画素のビット数を扱えません")
  let channels = case P.imgColor image of P.CsGray -> 1; P.CsRgb -> 3; P.CsCmyk -> 4; P.CsIndexed _ -> 1; P.CsInks inks _ -> toInteger (length inks)
  unless (toInteger (BS.length (P.imgData image)) >= sampleBytes (P.imgBits image) channels) (Left "図版の画素が途中で終わっています")
  case P.imgAlpha image of
    Nothing -> pure ()
    Just alpha -> do
      unless (P.alphaBits alpha `elem` [1, 2, 4, 8, 16]) (Left "図版の不透明度のビット数を扱えません")
      unless (toInteger (BS.length (P.alphaSamples alpha)) >= sampleBytes (P.alphaBits alpha) 1) (Left "図版の不透明度が途中で終わっています")
  where
    sampleBytes bits channels = ((toInteger (P.imgWidth image) * channels * toInteger bits + 7) `div` 8) * toInteger (P.imgHeight image)

pixelAt :: P.ImageData -> Int -> Pixel
pixelAt image pixel =
  let bits = P.imgBits image
      top = 2 ^ bits - 1
      at channels = sampleAt (P.imgData image) (P.imgWidth image) channels bits pixel
   in case P.imgColor image of
        P.CsGray -> Gray (at 1 0) top
        P.CsRgb -> Rgb (at 3 0) (at 3 1) (at 3 2) top
        P.CsCmyk -> Cmyk (at 4 0) (at 4 1) (at 4 2) (at 4 3) top
        P.CsInks {} -> InvalidPixel -- a figure is read before it is on plates
        P.CsIndexed palette ->
          let index = at 1 0 * 3
           in if index + 2 >= BS.length palette then InvalidPixel else Rgb (fromIntegral (BS.index palette index)) (fromIntegral (BS.index palette (index + 1))) (fromIntegral (BS.index palette (index + 2))) 255

sampleAt :: BS.ByteString -> Int -> Int -> Int -> Int -> Int -> Int
sampleAt bytes width channels bits pixel channel =
  let perByte = if bits < 8 then 8 `div` bits else 1
      rowBytes = if bits >= 8 then width * channels * (bits `div` 8) else (width * channels + perByte - 1) `div` perByte
      sample = (pixel `mod` width) * channels + channel
      byte = (pixel `div` width) * rowBytes + (if bits >= 8 then sample * (bits `div` 8) else sample `div` perByte)
      within = if bits >= 8 then 0 else (sample `mod` perByte) * bits
   in if bits == 16
        then fromIntegral (BS.index bytes byte) * 256 + fromIntegral (BS.index bytes (byte + 1))
        else (fromIntegral (BS.index bytes byte) `shiftR` (8 - bits - within)) .&. (2 ^ bits - 1)

alphaAt :: P.ImageData -> P.Alpha -> Int -> (Int, Int)
alphaAt image alpha pixel = (sampleAt (P.alphaSamples alpha) (P.imgWidth image) 1 (P.alphaBits alpha) pixel 0, 2 ^ P.alphaBits alpha - 1)

decodeDct :: P.ImageData -> Either Text P.ImageData
decodeDct image = do
  info <- inspectJpegFrames (P.imgData image)
  let components = length (jpegComponentIds info)
      names = BS.pack (jpegComponentIds info)
      implicitYcck = names == "YCcK"
      adobe = jpegAdobeTransform info
      hint
        | components == 3 && names == "RGB" = Just 0
        | components == 4 && implicitYcck = Just 1
        | otherwise = Nothing
  unless (isJust adobe || names `notElem` ["YCc", "RGBA", "YCcA"]) (Left "JPEG の画素の形式を扱えません")
  native <- dctImage <$> decodePdfDct (PdfDctSpec components hint (P.imgWidth image) (P.imgHeight image) (fromInteger maxColorBytes)) (P.imgData image)
  let inverted = components == 4 && (isJust adobe || implicitYcck)
  pure native {P.imgData = if inverted then BS.map Color.invert8 (P.imgData native) else P.imgData native}
