-- | Platform-independent IEEE 754 Double transcendental functions (root ADR 0642).
-- Avoids platform libm so native and wasm32 produce identical coordinates.
module Golem.Tikz.Math
  ( piD,
    eD,
    sqrtD,
    expD,
    lnD,
    sinRad,
    cosRad,
    sinDeg,
    cosDeg,
    tanDeg,
    atanD,
    atan2D,
    asinD,
    acosD,
  )
where

piD :: Double
piD = 3.1415926535897932384626433832795

eD :: Double
eD = 2.7182818284590452353602874713527

ln2 :: Double
ln2 = 0.69314718055994530941723212145818

sqrt2 :: Double
sqrt2 = 1.4142135623730950488016887242097

sqrtD :: Double -> Double
sqrtD x
  | isNaN x || x < 0 = 0 / 0
  | x == 0 = 0
  | isInfinite x = x
  | otherwise = go initial 0
  where
    (m, e) = decodeFloat x
    e' = e + 52
    initial = encodeFloat (abs m `div` 2 + 1) ((e' `div` 2) - 52)
    go :: Double -> Int -> Double
    go g n
      | n >= 64 = g
      | otherwise =
          let g' = 0.5 * (g + x / g)
           in if g' == g then g' else go g' (n + 1)

expD :: Double -> Double
expD x
  | isNaN x = x
  | x > 709.782712893384 = 1 / 0
  | x < -745.1332191019412 = 0
  | otherwise =
      let k = round (x / ln2) :: Int
          r = x - fromIntegral k * ln2
          series = taylorExp r
       in scaleFloat k series
  where
    taylorExp r = go 1 1 1
      where
        go :: Int -> Double -> Double -> Double
        go n term acc
          | n > 30 = acc
          | otherwise =
              let term' = term * r / fromIntegral n
                  acc' = acc + term'
               in if acc' == acc then acc' else go (n + 1) term' acc'

lnD :: Double -> Double
lnD x
  | isNaN x || x < 0 = 0 / 0
  | x == 0 = -(1 / 0)
  | isInfinite x = 1 / 0
  | otherwise =
      let (m0, k0) = frexp2 x
          (m, k) = if m0 < 1 / sqrt2 then (m0 * 2, k0 - 1) else (m0, k0)
          y = (m - 1) / (m + 1)
          y2 = y * y
          s = 2 * go y2 1 y y
       in fromIntegral k * ln2 + s
  where
    frexp2 v =
      let (m, e) = decodeFloat v
          b = floatDigits v
       in (encodeFloat m (-b), e + b)
    go :: Double -> Int -> Double -> Double -> Double
    go y2 k term acc
      | k > 60 = acc
      | otherwise =
          let term' = term * y2
              denom = fromIntegral (2 * k + 1)
              acc' = acc + term' / denom
           in if acc' == acc then acc' else go y2 (k + 1) term' acc'

-- | Reduce angle in radians to [-pi/4, pi/4] and quadrant index mod 4.
reduceRad :: Double -> (Int, Double)
reduceRad x =
  let halfPi = piD / 2
      q = round (x / halfPi) :: Integer
      r = x - fromIntegral q * halfPi
   in (fromIntegral (q `mod` 4), r)

sinSeries :: Double -> Double
sinSeries r = go 1 r r
  where
    r2 = r * r
    go :: Int -> Double -> Double -> Double
    go n term acc
      | n > 20 = acc
      | otherwise =
          let d = fromIntegral (2 * n * (2 * n + 1))
              term' = negate term * r2 / d
              acc' = acc + term'
           in if acc' == acc then acc' else go (n + 1) term' acc'

cosSeries :: Double -> Double
cosSeries r = go 1 1 1
  where
    r2 = r * r
    go :: Int -> Double -> Double -> Double
    go n term acc
      | n > 20 = acc
      | otherwise =
          let d = fromIntegral ((2 * n - 1) * (2 * n))
              term' = negate term * r2 / d
              acc' = acc + term'
           in if acc' == acc then acc' else go (n + 1) term' acc'

sinRad :: Double -> Double
sinRad x
  | isNaN x || isInfinite x = 0 / 0
  | otherwise = case reduceRad x of
      (0, r) -> sinSeries r
      (1, r) -> cosSeries r
      (2, r) -> negate (sinSeries r)
      (_, r) -> negate (cosSeries r)

cosRad :: Double -> Double
cosRad x
  | isNaN x || isInfinite x = 0 / 0
  | otherwise = case reduceRad x of
      (0, r) -> cosSeries r
      (1, r) -> negate (sinSeries r)
      (2, r) -> negate (cosSeries r)
      (_, r) -> sinSeries r

reduceDeg :: Double -> (Int, Double)
reduceDeg deg =
  let q = round (deg / 90) :: Integer
      r = deg - fromIntegral q * 90
   in (fromIntegral (q `mod` 4), r * (piD / 180))

sinDeg :: Double -> Double
sinDeg d
  | isNaN d || isInfinite d = 0 / 0
  | otherwise = case reduceDeg d of
      (0, r) -> sinSeries r
      (1, r) -> cosSeries r
      (2, r) -> negate (sinSeries r)
      (_, r) -> negate (cosSeries r)

cosDeg :: Double -> Double
cosDeg d
  | isNaN d || isInfinite d = 0 / 0
  | otherwise = case reduceDeg d of
      (0, r) -> cosSeries r
      (1, r) -> negate (sinSeries r)
      (2, r) -> negate (cosSeries r)
      (_, r) -> sinSeries r

tanDeg :: Double -> Double
tanDeg d = sinDeg d / cosDeg d

atanD :: Double -> Double
atanD x
  | isNaN x = x
  | x < 0 = negate (atanD (negate x))
  | x > 1 = piD / 2 - atanD (1 / x)
  | x > 0.2679491924311227 = piD / 6 + atanSmall ((x * sqrt3 - 1) / (x + sqrt3))
  | otherwise = atanSmall x
  where
    sqrt3 = 1.7320508075688772
    atanSmall y = go 1 y y
      where
        y2 = y * y
        go :: Int -> Double -> Double -> Double
        go n term acc
          | n > 40 = acc
          | otherwise =
              let term' = negate term * y2
                  acc' = acc + term' / fromIntegral (2 * n + 1)
               in if acc' == acc then acc' else go (n + 1) term' acc'

atan2D :: Double -> Double -> Double
atan2D y x
  | x > 0 = atanD (y / x)
  | x < 0 && y >= 0 = atanD (y / x) + piD
  | x < 0 && y < 0 = atanD (y / x) - piD
  | x == 0 && y > 0 = piD / 2
  | x == 0 && y < 0 = -(piD / 2)
  | otherwise = 0

asinD :: Double -> Double
asinD x
  | isNaN x || abs x > 1 = 0 / 0
  | abs x == 1 = if x > 0 then piD / 2 else -(piD / 2)
  | otherwise = atanD (x / sqrtD (1 - x * x))

acosD :: Double -> Double
acosD x = piD / 2 - asinD x
