{- | The colours the PDF paints with, process or of plates (root ADR 0660),
and what names them in the resources: the pages and the drawings of the
Form XObjects name a colour space and a graphics state alike (root ADR 0792).
-}
module Golem.Pdf.Swatch
  ( Swatch (..),
    SpotInk (..),
    Overprint (..),
    alternateSwatch,
    processRatios,
    swatchInks,
    swatchOverprint,
    swatchColor,
    knockout,
    processInks,
    isProcessInk,
    colorantName,
    spotSpaceName,
    overprintName,
    componentRatio,
    PlateUses (..),
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Color qualified as Color
import Golem.Pdf.Number (showRationalDigits)
import Golem.Pdf.Sha256 (sha256)
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Text (tshow)
import Text.Printf (printf)

-- | Process colour in percent.
data Swatch
  = Swatch !Int !Int !Int !Int
  | PrintSwatch !(Int, Int, Int, Int) ![(SpotInk, Int)] !Overprint
  | {- | the black of DeviceCMYK alone at a 16-bit tint: what a plate of
    finishing is painted with in the PDF of its own (root ADR 0840)
    -}
    BlackTint !Int
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A colorant name and its 16-bit alternate process color.
data SpotInk = SpotInk !Text !(Int, Int, Int, Int)
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

data Overprint = Overprint !Bool !Bool !Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

alternateSwatch :: Swatch -> (Int, Int, Int, Int)
alternateSwatch (Swatch c m y k) = (c, m, y, k)
alternateSwatch (PrintSwatch cmyk _ _) = cmyk
alternateSwatch (BlackTint t) = (0, 0, 0, round (toInteger t * 100 % 65535))

-- | The process colour of a swatch without plates, each component from 0 to 1.
processRatios :: Swatch -> [Rational]
processRatios = \case
  BlackTint t -> [0, 0, 0, toInteger t % 65535]
  sw -> let (c, m, y, k) = alternateSwatch sw in map Color.percentRatio [c, m, y, k]

-- | The plates of a swatch with their tints; none for a process colour.
swatchInks :: Swatch -> [(SpotInk, Int)]
swatchInks = \case
  PrintSwatch _ inks _ -> inks
  _ -> []

-- | The graphics state a swatch paints with.
swatchOverprint :: Swatch -> Overprint
swatchOverprint = \case
  PrintSwatch _ _ overprint -> overprint
  _ -> knockout

{- | What makes two swatches the same colour (root ADR 0794): the process
colour and the plates it is on, whatever the overprint. A plate at 0 is as
one the swatch does not have.
-}
swatchColor :: Swatch -> ((Int, Int, Int, Int), [(SpotInk, Int)])
swatchColor sw = (alternateSwatch sw, filter ((/= 0) . snd) (swatchInks sw))

-- | No overprint, the state a page starts with.
knockout :: Overprint
knockout = Overprint False False 0

{- | The process colorants as inks of a DeviceN that has plates too (root
ADR 0793), in the order of DeviceCMYK. No plate has these names: style.toml
reserves them (root ADR 0660).
-}
processInks :: [SpotInk]
processInks =
  [ SpotInk "Cyan" (65535, 0, 0, 0),
    SpotInk "Magenta" (0, 65535, 0, 0),
    SpotInk "Yellow" (0, 0, 65535, 0),
    SpotInk "Black" (0, 0, 0, 65535)
  ]

isProcessInk :: SpotInk -> Bool
isProcessInk = (`elem` processInks)

-- | The original colorant names are written with uppercase PDF name escapes.
colorantName :: Text -> Text
colorantName = T.pack . concatMap escape . BS.unpack . TE.encodeUtf8
  where
    escape b
      | b >= 33 && b <= 126 && toEnum (fromIntegral b) `notElem` ("()<>[]{}/%#" :: String) = [toEnum (fromIntegral b)]
      | otherwise = printf "#%02X" b

spotSpaceName :: [SpotInk] -> Text
spotSpaceName inks =
  "Plate" <> TE.decodeUtf8 (BL.toStrict (B.toLazyByteString (B.byteStringHex digest)))
  where
    digest = sha256 (BS.intercalate "\0" [TE.encodeUtf8 name | SpotInk name _ <- inks])

overprintName :: Overprint -> Text
overprintName (Overprint stroke fill mode) =
  "PlateOP" <> (if stroke then "1" else "0") <> (if fill then "1" else "0") <> tshow mode

componentRatio :: Int -> Text
componentRatio value = showRationalDigits 8 (toInteger value % 65535)

{- | What the resources need: the plates declared, the plates of each
colour space the content names, the graphics states, and the plates of each
colour space written in a shading (root ADR 0793).
-}
data PlateUses = PlateUses
  { puDeclared :: ![SpotInk],
    puSpaces :: ![[SpotInk]],
    puStates :: ![Overprint],
    puShadings :: ![[SpotInk]]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

instance Semigroup PlateUses where
  PlateUses a b c d <> PlateUses a' b' c' d' = PlateUses (a <> a') (b <> b') (c <> c') (d <> d')

instance Monoid PlateUses where
  mempty = PlateUses [] [] [] []
