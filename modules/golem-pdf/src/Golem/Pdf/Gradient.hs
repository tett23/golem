-- | The vector shadings of gradient fills (root ADR 0576).
module Golem.Pdf.Gradient
  ( Gradient (..),
    GradientGeometry (..),
    GradientColors (..),
    gradientNames,
    gradientResources,
    gradientPlates,
    gradientOverprint,
    swatchGradient,
    gradientSwatches,
    screenGradient,
    shadeClipped,
  )
where

import Control.DeepSeq (NFData (..))
import Data.ByteString.Builder qualified as B
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Color qualified as Color
import Golem.Geometry (FillRule (..))
import Golem.Pdf.Number (showRationalDigits)
import Golem.Pdf.Object (ObjOf (..))
import Golem.Pdf.Swatch
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Text (tshow)

type Point = (Rational, Rational)

-- | Coordinates in the user space of the path that clips the shading.
data GradientGeometry = Axial !Point !Point | Concentric !Point !Rational
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | Each stop has its offset on [0, 1] and either sRGB or process colour.
The endpoints are present and offsets strictly increase.
-}
data GradientColors
  = RgbGradient ![(Rational, Color.Rgb8)]
  | CmykGradient ![(Rational, (Int, Int, Int, Int))]
  | {- | the overprint, the colorants, and each stop with its process colour
    for the screen and its tints from 0 to 1 (root ADR 0793)
    -}
    PlateGradient !Overprint ![SpotInk] ![(Rational, (Int, Int, Int, Int), [Rational])]
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (SameKey)

instance NFData GradientColors where
  rnf = \case
    -- a colour of golem-color, which has no deepseq (root ADR 0474), is whole once it is evaluated
    RgbGradient stops -> foldr (\(at, color) rest -> rnf at `seq` color `seq` rest) () stops
    CmykGradient stops -> rnf stops
    PlateGradient overprint inks stops -> rnf (overprint, inks, stops)

data Gradient = Gradient !GradientGeometry !GradientColors
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The colours of stops in swatches (root ADR 0793): process colours
without overprint in DeviceCMYK as they were; otherwise on the plates of
all the stops, a plate a stop does not have at 0. A stop in a process
colour brings the four process colorants, so that no stop falls back to
its alternate colour. A shading is a fill, so the overprint of strokes is
left out. The overprint is that of the first stop: a definition with stops
that differ is refused (G03435).
-}
swatchGradient :: [(Rational, Swatch)] -> GradientColors
swatchGradient stops
  | all (process . snd) stops, overprint == knockout = CmykGradient [(at, alternateSwatch sw) | (at, sw) <- stops]
  | otherwise = PlateGradient overprint inks [(at, alternateSwatch sw, map (tint sw) inks) | (at, sw) <- stops]
  where
    overprint = case map (swatchOverprint . snd) stops of
      Overprint _ True mode : _ -> Overprint False True mode
      _ -> knockout
    process = null . swatchInks
    inks = [ink | any (process . snd) stops, ink <- processInks] <> Set.toAscList (Set.fromList (concatMap (map fst . swatchInks . snd) stops))
    tint sw ink
      | process sw = let (c, m, y, k) = alternateSwatch sw in maybe 0 Color.percentRatio (lookup ink (zip processInks [c, m, y, k]))
      | otherwise = maybe 0 (\t -> toInteger t % 65535) (lookup ink (swatchInks sw))

{- | The swatches of the stops, from the colours 'swatchGradient' gives, for
'swatchColor': the overprint is that of the gradient. None for sRGB.
-}
gradientSwatches :: GradientColors -> [Swatch]
gradientSwatches = \case
  RgbGradient _ -> []
  CmykGradient stops -> [Swatch c m y k | (_, (c, m, y, k)) <- stops]
  PlateGradient overprint inks stops ->
    [PrintSwatch cmyk [(ink, round (tint * 65535)) | (ink, tint) <- zip inks tints, not (isProcessInk ink)] overprint | (_, cmyk, tints) <- stops]

-- | The graphics state a gradient of plates paints with.
gradientOverprint :: GradientColors -> Maybe Overprint
gradientOverprint = \case
  PlateGradient overprint _ _ -> Just overprint
  _ -> Nothing

-- | The colour space and the graphics state a gradient of plates needs; process colorants alone are DeviceCMYK.
gradientPlates :: Gradient -> PlateUses
gradientPlates (Gradient _ colors) = case colors of
  PlateGradient overprint inks _ -> PlateUses [] [] [overprint] [inks | not (all isProcessInk inks)]
  _ -> mempty

-- | One resource for each distinct shading in a page or form.
gradientNames :: [Gradient] -> Map Gradient Int
gradientNames gradients = Map.fromDistinctAscList (zip (Set.toAscList (Set.fromList gradients)) [1 ..])

gradientResources :: ObjOf ref -> [([SpotInk], ObjOf ref)] -> Map Gradient Int -> [(Text, ObjOf ref)]
gradientResources srgb spaces names =
  [("Shading", ODict [("Sh" <> tshow n, shading srgb spaces g) | (g, n) <- Map.toList names]) | not (Map.null names)]

screenGradient :: Gradient -> Gradient
screenGradient gradient@(Gradient geometry colors) = case colors of
  CmykGradient stops -> process stops
  PlateGradient _ _ stops -> process [(at, c) | (at, c, _) <- stops]
  RgbGradient _ -> gradient
  where
    process stops = Gradient geometry (RgbGradient [(at, let (r, g, b) = Color.cmykPercentToRgb8 c in Color.rgb8Clamped r g b) | (at, c) <- stops])

-- | Paint the shading inside the path without letting the clip escape.
shadeClipped :: FillRule -> (B.Builder -> B.Builder) -> Gradient -> Int -> B.Builder
shadeClipped rule path (Gradient _ colors) name =
  "q\n" <> foldMap (\overprint -> "/" <> B.byteString (TE.encodeUtf8 (overprintName overprint)) <> " gs\n") (gradientOverprint colors) <> path (case rule of NonZero -> "W n"; EvenOdd -> "W* n") <> "/Sh" <> B.intDec name <> " sh\nQ\n"

shading :: ObjOf ref -> [([SpotInk], ObjOf ref)] -> Gradient -> ObjOf ref
shading srgb spaces (Gradient geometry colors) =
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
      -- the space is written in the shading: its dictionary cannot name one of the resources
      PlateGradient _ inks ss -> (fromMaybe (OName "DeviceCMYK") (lookup inks spaces), [(at, tints) | (at, _, tints) <- ss])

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
