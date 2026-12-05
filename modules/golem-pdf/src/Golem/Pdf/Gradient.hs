-- | The vector shadings of gradient fills (root ADR 0576).
module Golem.Pdf.Gradient
  ( Gradient (..),
    GradientGeometry (..),
    GradientColors (..),
    gradientNames,
    gradientResources,
    screenGradient,
    shadeClipped,
  )
where

import Data.ByteString.Builder qualified as B
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Color qualified as Color
import Golem.Geometry (FillRule (..))
import Golem.Pdf.Number (showRationalDigits)
import Golem.Pdf.Object (ObjOf (..))
import Golem.Syntax.Text (tshow)

type Point = (Rational, Rational)

-- | Coordinates in the user space of the path that clips the shading.
data GradientGeometry = Axial !Point !Point | Concentric !Point !Rational
  deriving stock (Eq, Ord, Show)

{- | Each stop has its offset on [0, 1] and either sRGB or process colour.
The endpoints are present and offsets strictly increase.
-}
data GradientColors
  = RgbGradient ![(Rational, Color.Rgb8)]
  | CmykGradient ![(Rational, (Int, Int, Int, Int))]
  deriving stock (Eq, Ord, Show)

data Gradient = Gradient !GradientGeometry !GradientColors
  deriving stock (Eq, Ord, Show)

-- | One resource for each distinct shading in a page or form.
gradientNames :: [Gradient] -> Map Gradient Int
gradientNames gradients = Map.fromDistinctAscList (zip (Set.toAscList (Set.fromList gradients)) [1 ..])

gradientResources :: ObjOf ref -> Map Gradient Int -> [(Text, ObjOf ref)]
gradientResources srgb names =
  [("Shading", ODict [("Sh" <> tshow n, shading srgb g) | (g, n) <- Map.toList names]) | not (Map.null names)]

screenGradient :: Gradient -> Gradient
screenGradient (Gradient geometry (CmykGradient stops)) =
  Gradient geometry (RgbGradient [(at, let (r, g, b) = Color.cmykPercentToRgb8 c in Color.rgb8Clamped r g b) | (at, c) <- stops])
screenGradient gradient = gradient

-- | Paint the shading inside the path without letting the clip escape.
shadeClipped :: FillRule -> (B.Builder -> B.Builder) -> Int -> B.Builder
shadeClipped rule path name =
  "q\n" <> path (case rule of NonZero -> "W n"; EvenOdd -> "W* n") <> "/Sh" <> B.intDec name <> " sh\nQ\n"

shading :: ObjOf ref -> Gradient -> ObjOf ref
shading srgb (Gradient geometry colors) =
  ODict
    [ ("ShadingType", OInt kind),
      ("ColorSpace", colorSpace),
      ("Coords", OArr (map real coords)),
      ("Function", interpolation stops),
      ("Extend", OArr [OBool True, OBool True])
    ]
  where
    (kind, coords) = case geometry of
      Axial (x1, y1) (x2, y2) -> (2, [x1, y1, x2, y2])
      Concentric (x, y) r -> (3, [x, y, 0, x, y, r])
    (colorSpace, stops) = case colors of
      RgbGradient ss ->
        ( srgb,
          [(at, let (r, g, b) = Color.rgb8Components c in map (`Color.sampleRatio` 255) [r, g, b]) | (at, c) <- ss]
        )
      CmykGradient ss ->
        (OName "DeviceCMYK", [(at, map Color.percentRatio [c, m, y, k]) | (at, (c, m, y, k)) <- ss])

interpolation :: [(Rational, [Rational])] -> ObjOf ref
interpolation stops =
  case zipWith segment colors (drop 1 colors) of
    [] -> let values = concat colors in segment values values
    [one] -> one
    parts ->
      ODict
        [ ("FunctionType", OInt 3),
          ("Domain", domain),
          ("Functions", OArr parts),
          ("Bounds", OArr [OReal (showRationalDigits precision at) | (at, _) <- drop 1 (take (length parts) stops)]),
          ("Encode", OArr (concat (replicate (length parts) [OInt 0, OInt 1])))
        ]
  where
    -- Keep distinct offsets distinct when they are closer than the ordinary
    -- writing precision. Extra digits are needed only for those functions.
    colors = map snd stops
    offsets = map fst stops
    smallest = minimum (1 : zipWith (-) (drop 1 offsets) offsets)
    precision = if smallest <= 0 then 12 else until (\n -> 10 ^^ negate n < smallest) (+ 1) (12 :: Int)
    segment start end =
      ODict
        [ ("FunctionType", OInt 2),
          ("Domain", domain),
          ("C0", OArr (map real start)),
          ("C1", OArr (map real end)),
          ("N", OInt 1)
        ]
    domain = OArr [OInt 0, OInt 1]

real :: Rational -> ObjOf ref
real = OReal . showRationalDigits 12
