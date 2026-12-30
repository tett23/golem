{- | The papers of a book (root ADRs 0697 and 0842), and the numbers of their
JSON: exact decimals of at most 12 places, no larger than 10^12.
-}
module Golem.Project.Paper
  ( Paper (..),
    PaperWeight (..),
    paperJson,
    parsePaper,

    -- * Exact decimals
    decimalJson,
    exactDecimal,
    decimalLimits,
    maxMeasure,

    -- * Reading JSON
    knownKeys,
    require,
    choice,
    positiveCount,
    positiveNumber,
    optionalNumber,
    boundedNumber,
  )
where

import Control.DeepSeq (NFData)
import Control.Monad (unless)
import Data.Aeson (Object, Value (Number), object, withObject, withScientific, (.:), (.:?), (.=))
import Data.Aeson.Key (Key)
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Parser)
import Data.Ratio (denominator, numerator)
import Data.Scientific (Scientific)
import Data.Scientific qualified as Scientific
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)

data Paper = Paper
  { paperName :: !Text,
    paperWeight :: !PaperWeight,
    paperThicknessMm :: !(Maybe Rational)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data PaperWeight
  = GrammageGsm !Rational
  | -- | the kilograms, the width and the height in mm and the number of the sheets
    Ream !Rational !Rational !Rational !Integer
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

paperJson :: Paper -> Value
paperJson paper =
  object
    ( ["name" .= paperName paper, "weight" .= weightJson (paperWeight paper)]
        <> ["thicknessMm" .= decimalJson t | Just t <- [paperThicknessMm paper]]
    )

weightJson :: PaperWeight -> Value
weightJson (GrammageGsm gsm) = object ["grammageGsm" .= decimalJson gsm]
weightJson (Ream kg width height sheets) =
  object ["kg" .= decimalJson kg, "widthMm" .= decimalJson width, "heightMm" .= decimalJson height, "sheets" .= sheets]

parsePaper :: Object -> Parser Paper
parsePaper fields = do
  knownKeys ["name", "weight", "thicknessMm"] fields
  name <- fields .: "name"
  require (not (T.null (T.strip name))) "name には用紙の名前を指定してください"
  weight <- fields .: "weight" >>= withObject "weight" parseWeight
  thickness <- optionalNumber fields "thicknessMm"
  require (maybe True (> 0) thickness) "thicknessMm は正の値を指定してください"
  pure (Paper name weight thickness)

parseWeight :: Object -> Parser PaperWeight
parseWeight fields
  | KeyMap.member "grammageGsm" fields = do
      knownKeys ["grammageGsm"] fields
      GrammageGsm <$> positiveNumber fields "grammageGsm"
  | otherwise = do
      knownKeys ["kg", "widthMm", "heightMm", "sheets"] fields
      Ream <$> positiveNumber fields "kg" <*> positiveNumber fields "widthMm" <*> positiveNumber fields "heightMm" <*> positiveCount fields "sheets"

-- | A number of JSON, exact to the last of the 12 places.
decimalJson :: Rational -> Value
decimalJson number = Number (Scientific.normalize (Scientific.scientific (round (number * maxMeasure)) (negate decimalPlaces)))

-- | The value of a decimal that keeps to 'decimalLimits', bounding the exponent before the conversion.
exactDecimal :: Scientific -> Maybe Rational
exactDecimal given
  | power < negate decimalPlaces || power > decimalPlaces || abs exact > maxMeasure = Nothing
  | otherwise = Just exact
  where
    number = Scientific.normalize given
    power = Scientific.base10Exponent number
    exact = toRational number

decimalLimits :: Text
decimalLimits = "絶対値が 10^12 以下、小数点以下が 12 桁以内の数"

decimalPlaces :: Int
decimalPlaces = 12

maxMeasure :: Rational
maxMeasure = 10 ^ decimalPlaces

choice :: Object -> Key -> [Text] -> Parser Text
choice fields key choices = do
  value <- fields .: key
  require (value `elem` choices) (Key.toString key <> " は " <> T.unpack (T.intercalate "、" choices) <> " のいずれかを指定してください")
  pure value

knownKeys :: [Key] -> Object -> Parser ()
knownKeys keys fields = case filter (`notElem` keys) (KeyMap.keys fields) of
  [] -> pure ()
  unknown : _ -> fail ("未知のキーです: " <> Key.toString unknown)

require :: Bool -> String -> Parser ()
require valid message = unless valid (fail message)

positiveCount :: Object -> Key -> Parser Integer
positiveCount fields key = do
  number <- positiveNumber fields key
  require (denominator number == 1) (Key.toString key <> " は整数を指定してください")
  pure (numerator number)

positiveNumber :: Object -> Key -> Parser Rational
positiveNumber fields key = do
  number <- boundedNumber fields key
  require (number > 0) (Key.toString key <> " は正の値を指定してください")
  pure number

optionalNumber :: Object -> Key -> Parser (Maybe Rational)
optionalNumber fields key = fields .:? key >>= traverse (decimal key)

boundedNumber :: Object -> Key -> Parser Rational
boundedNumber fields key = fields .: key >>= decimal key

decimal :: Key -> Value -> Parser Rational
decimal key =
  withScientific (Key.toString key) $
    maybe (fail (Key.toString key <> " は" <> T.unpack decimalLimits <> "を指定してください")) pure . exactDecimal
