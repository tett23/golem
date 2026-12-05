{-# LANGUAGE BangPatterns #-}

-- | Halftone samples and the low-frequency combinations of their screens (root ADR 0574).
module Golem.Typeset.Halftone
  ( halftonePixelLimit,
    halftoneImage,
    halftoneError,
    moireNotice,
  )
where

import Control.Monad (unless)
import Control.Monad.ST (runST)
import Data.Bits (setBit, (.&.))
import Data.ByteString qualified as BS
import Data.ByteString.Internal qualified as BSI
import Data.List (foldl', subsequences)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Ratio (denominator, numerator, (%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector.Unboxed qualified as V
import Data.Vector.Unboxed.Mutable qualified as M
import Data.Word (Word8)
import Foreign.Storable (pokeByteOff)
import Golem.Length qualified as L
import Golem.Length.Decimal (showRationalDigits)
import Golem.Pdf qualified as P
import Golem.Project.Style.Types (Halftone (..), HalftonePlate (..), ProcessInk (..), processInks)
import Golem.Syntax
import Golem.Typeset.FigureColor (decodeDct, guardColorConversion, sampleAt, validateSamples)

halftonePixelLimit :: Integer
halftonePixelLimit = 2 ^ (24 :: Int)

halftoneError :: SrcSpan -> Text -> Diagnostic
halftoneError sp reason = diagnostic "G07154" Error sp ("図版をハーフトーンに変換できません: " <> reason)

type Vec = (Integer, Integer)

-- | Spatial frequencies use units of a billionth of a cycle per inch.
frequencyUnit :: Integer
frequencyUnit = 10 ^ (9 :: Int)

data Screen = Screen !ProcessInk !Vec !(L.Sp, L.Sp)

{- | With the input angles already quantized, compute sine and cosine with
fixed-point series on [0, pi/2). Quantization never uses the host libm.
-}
screenOf :: ProcessInk -> HalftonePlate -> Screen
screenOf ink p = Screen ink (quantize 0 scale, quantize 1 radians) (hpOrigin p)
  where
    scale = 10 ^ (50 :: Int)
    piUnits = 314159265358979323846264338327950288419716939937510
    radians = (piUnits * hpAngle p) `div` 180000
    square = radians * radians
    series :: Integer -> Integer -> Integer
    series n start = go (n + 1) start start (20 :: Int)
      where
        go _ _ !acc 0 = acc
        go k !term !acc remaining =
          let next = negate ((term * square) `quot` (k * (k + 1) * scale * scale))
           in go (k + 2) next (acc + next) (remaining - 1)
    quantize n start = round ((hpLpi p * frequencyUnit * series n start) % scale)

add :: Vec -> Vec -> Vec
add (x, y) (a, b) = (x + a, y + b)

turn :: Vec -> Vec
turn (x, y) = (-y, x)

{- | Integer numerators over one common denominator for an axis's phase
at pixel (0,0) and for each horizontal and vertical pixel step.
-}
data Phase = Phase !Integer !Integer !Integer !Integer

phase :: (Rational, Rational) -> (L.Sp, L.Sp) -> Vec -> Phase
phase (dx, dy) (ox, oy) (ux, uy) =
  let fx = fromInteger ux * dx
      fy = fromInteger uy * dy
      first = (fx + fy) / 2 - fromInteger ux * L.fromSp L.In ox - fromInteger uy * L.fromSp L.In oy
      d = frequencyUnit * foldl' lcm 1 (map denominator [first, fx, fy])
      numeratorAt v = numerator v * (d `quot` (frequencyUnit * denominator v))
   in Phase (numeratorAt first) (numeratorAt fx) (numeratorAt fy) d

distance :: Int -> Int -> Phase -> (Integer, Integer)
distance x y (Phase start dx dy period) =
  let offset = (start + toInteger x * dx + toInteger y * dy) `mod` period
   in (min offset (period - offset), period)

inkSample :: P.ImageData -> ProcessInk -> Int -> Int
inkSample image ink pixel = case P.imgColor image of
  P.CsGray -> (2 ^ bits - 1) - sample 1 0
  _ -> sample 4 (fromEnum ink)
  where
    bits = P.imgBits image
    sample channels = sampleAt (P.imgData image) (P.imgWidth image) channels bits pixel

data DotPlate = DotPlate !ProcessInk !Phase !Phase

{- | Only integer arithmetic is used at each output pixel. Cross-multiplying
implements the strict threshold without rounding either tone or distance.
-}
dot :: P.ImageData -> Int -> Int -> Int -> Int -> DotPlate -> Int
dot image top pixel x y (DotPlate ink u v)
  | tone == top = 255
  | tone > 0 && inside u && inside v = 255
  | otherwise = 0
  where
    tone = inkSample image ink pixel
    inside p =
      let (d, period) = distance x y p
       in 4 * d * d * toInteger top < toInteger tone * period * period

raster :: (Int, Int) -> (Rational, Rational) -> [Screen] -> P.ImageData -> BS.ByteString
raster (w, h) (width, height) screens image = BSI.unsafeCreate (4 * w * h) $ \ptr -> do
  let rows y !out
        | y == h = pure ()
        | otherwise = columns y (V.unsafeIndex inRows y) 0 out
      columns !y !sourceRow !x !out
        | x == w = rows (y + 1) out
        | otherwise = do
            let source = sourceRow + V.unsafeIndex inCols x
            -- Initialize only the unused plates; the others get their ink independently.
            case plates of
              [k] -> do
                pokeByteOff ptr out (0 :: Word8)
                pokeByteOff ptr (out + 1) (0 :: Word8)
                pokeByteOff ptr (out + 2) (0 :: Word8)
                pokeByteOff ptr (out + 3) (fromIntegral (dot image top source x y k) :: Word8)
              _ -> mapM_ (paint out source x y) plates
            columns y sourceRow (x + 1) (out + 4)
      paint out source x y p@(DotPlate ink _ _) =
        pokeByteOff ptr (out + fromEnum ink) (fromIntegral (dot image top source x y p) :: Word8)
  rows 0 0
  where
    top = 2 ^ P.imgBits image - 1
    spacing = (width / fromIntegral w, height / fromIntegral h)
    plates = [DotPlate ink (phase spacing origin u) (phase spacing origin (turn u)) | Screen ink u origin <- screens]
    inCols = V.generate w (centre (P.imgWidth image) w)
    inRows = V.generate h ((* P.imgWidth image) . centre (P.imgHeight image) h)
    centre source output i = fromInteger (((2 * toInteger i + 1) * toInteger source) `quot` (2 * toInteger output))

data Moire = Moire ![ProcessInk] !Integer

type Bounds = (Int, Int, Int, Int)

emptyBounds :: Bounds
emptyBounds = (maxBound, maxBound, minBound, minBound)

union :: Bounds -> Bounds -> Bounds
union (l, t, r, b) (x, y, x', y') = (min l x, min t y, max r x', max b y')

{- | Merge cells by their exact set of intermediate-tone inks, then use
all supersets of the inks under analysis to form their common bounds.
-}
coverage :: P.ImageData -> V.Vector Bounds
coverage image = runST $ do
  boxes <- M.replicate 16 emptyBounds
  let !w = P.imgWidth image
      !pixels = w * P.imgHeight image
      !top = 2 ^ P.imgBits image - 1
      visit !i
        | i == pixels = V.unsafeFreeze boxes
        | otherwise = do
            let select bits ink =
                  let t = inkSample image ink i
                   in if t > 0 && t < top then setBit bits (fromEnum ink) else bits
                mask = foldl' select 0 universe
            if mask .&. (mask - 1) == 0
              then visit (i + 1)
              else do
                let (y, x) = i `quotRem` w
                M.unsafeModify boxes (union (x, y, x, y)) mask
                visit (i + 1)
  visit 0
  where
    universe = map snd processInks

findMoire :: (Rational, Rational) -> P.ImageData -> [Screen] -> Maybe Moire
findMoire _ _ [_] = Nothing
findMoire (width, height) image screens =
  case candidates of
    [] -> Nothing
    x : xs -> let (squared, _, inks) = foldl' min x xs in Just (Moire inks squared)
  where
    boxes = coverage image
    candidates =
      [ (squared, length inks, inks)
      | ss <- subsequences screens,
        length ss >= 2,
        let inks = [ink | Screen ink _ _ <- ss]
            mask = foldl' (\value -> setBit value . fromEnum) 0 inks
            (l, t, r, b) = foldl' union emptyBounds [V.unsafeIndex boxes m | m <- [mask .. 15], m .&. mask == mask],
        l <= r,
        let overlapW = fromIntegral (r - l + 1) * width / fromIntegral (P.imgWidth image)
            overlapH = fromIntegral (b - t + 1) * height / fromIntegral (P.imgHeight image),
        (x, y) <- foldr (\s rest -> [add a z | a <- vectors s, z <- rest]) [(0, 0)] ss,
        let squared = x * x + y * y,
        squared > 0,
        squared <= (10 * frequencyUnit) ^ (2 :: Int),
        fromInteger (abs x) * overlapW + fromInteger (abs y) * overlapH >= fromInteger (2 * frequencyUnit)
      ]
    vectors (Screen _ u@(ux, uy) _) =
      [add (m * ux, m * uy) (n * vx, n * vy) | m <- [-1 .. 1], n <- [-1 .. 1], m /= 0 || n /= 0]
      where
        (vx, vy) = turn u

-- | Round cycles per inch to three decimals without converting through Double.
frequency :: Integer -> Text
frequency squared = showRationalDigits 3 (rounded % 1000)
  where
    step = frequencyUnit `quot` 1000
    below a b
      | b - a <= 1 = a
      | m * m * step * step <= squared = below m b
      | otherwise = below a m
      where
        m = (a + b) `quot` 2
    lower = below 0 10001
    rounded = case compare (4 * squared) (((2 * lower + 1) * step) ^ (2 :: Int)) of
      GT -> lower + 1
      EQ | odd lower -> lower + 1
      _ -> lower

moireNotice :: SrcSpan -> Text -> Moire -> Diagnostic
moireNotice sp preset (Moire inks squared) =
  (diagnostic "G07153" Notice sp ("図版の網点にモアレが生じる可能性があります: " <> preset <> "（" <> T.intercalate "、" names <> " 版、" <> hz <> " 周期/インチ）"))
    { diagFacts = [("halftone", FactText preset), ("inks", FactTexts names), ("cycles-per-inch", FactText hz)]
    }
  where
    names = [T.toUpper key | (key, i) <- processInks, i `elem` inks]
    hz = frequency squared

halftoneImage :: Maybe BS.ByteString -> Halftone -> (L.Sp, L.Sp) -> P.ImageData -> IO (Either Text (P.ImageData, Maybe Moire))
halftoneImage intent preset (w, h) original = guardColorConversion force $ do
  let physical@(width, height) = (L.fromSp L.In w, L.fromSp L.In h)
      dpi = toInteger (htDpi preset)
      cols = ceiling (fromInteger dpi * width)
      rows = ceiling (fromInteger dpi * height)
      sourceWidth = toInteger (P.imgWidth original)
      sourceHeight = toInteger (P.imgHeight original)
  unless (cols > 0 && rows > 0 && cols * rows <= halftonePixelLimit) (Left "網点に変換した画像は 2^24 画素以下の正の寸法で指定します")
  unless (sourceWidth > 0 && sourceHeight > 0 && sourceWidth * sourceHeight <= halftonePixelLimit) (Left "元画像は 2^24 画素以下の正の寸法で指定します")
  unless (maybe True (BS.all (== 255) . P.alphaSamples) (P.imgAlpha original)) (Left "透過のある画像は網点に変換できません")
  inks <- case P.imgColor original of
    P.CsGray -> Right [Black]
    P.CsCmyk | P.imgDct original -> do
      unless (isNothing (P.imgIcc original) || P.imgIcc original == intent) $
        Left "CMYK JPEG の ICC プロファイルが出力インテントと一致しません"
      Right (map snd processInks)
    _ -> Left "灰色の PNG、灰色の JPEG、CMYK の JPEG が使えます"
  screens <- traverse (plate dpi) inks
  image <- if P.imgDct original then decodeDct original else pure original
  validateSamples image
  let dimensions@(nx, ny) = (fromInteger cols, fromInteger rows)
      screened = P.ImageData nx ny 8 P.CsCmyk Nothing (raster dimensions physical screens image) False False Nothing
  pure (screened, findMoire physical image screens)
  where
    plate dpi ink = do
      spec <- maybe (Left ("版の設定がありません: " <> inkName ink)) Right (Map.lookup ink (htPlates preset))
      unless (dpi >= 8 * hpLpi spec) (Left ("dpi は使う版の lpi の 8 倍以上で指定します: " <> inkName ink))
      pure (screenOf ink spec)
    inkName ink = T.toUpper (T.concat [key | (key, i) <- processInks, ink == i])
    force (image, moire) = BS.length (P.imgData image) `seq` maybe () (\(Moire inks squared) -> length inks `seq` squared `seq` ()) moire
