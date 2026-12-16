-- | Exact millimetre geometry and configuration for book covers (root ADR 0697).
module Golem.Cli.Cover.Config
  ( MmRect (..),
    Paper (..),
    PaperWeight (..),
    Spine (..),
    CoverPlan (..),
    parseCoverPlan,
    planJson,
    paperJson,
    spineJson,
  )
where

import Control.Monad (unless)
import Data.Aeson (Object, Value (Number), eitherDecodeStrict', object, withObject, withScientific, (.:), (.:?), (.=))
import Data.Aeson.Key (Key)
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString (ByteString)
import Data.List (mapAccumL)
import Data.Maybe (fromMaybe, isNothing)
import Data.Ratio (denominator, numerator)
import Data.Scientific qualified as Scientific
import Data.Text (Text)
import Data.Text qualified as T
import System.FilePath.Posix qualified as Posix
import System.FilePath.Windows qualified as Windows

data MmRect = MmRect
  { leftMm, topMm, widthMm, heightMm :: !Rational
  }
  deriving stock (Eq, Show)

data Paper = Paper
  { paperName :: !Text,
    paperWeight :: !PaperWeight,
    paperThicknessMm :: !(Maybe Rational)
  }
  deriving stock (Eq, Show)

data PaperWeight
  = GrammageGsm !Rational
  | Ream !Rational !Rational !Rational !Integer
  deriving stock (Eq, Show)

data Spine = Explicit !Rational | Automatic !Integer !Rational
  deriving stock (Eq, Show)

data CoverPlan = CoverPlan
  { planKind :: !Text,
    planBinding :: !Text,
    planMedia, planTrim, planBleed :: !MmRect,
    planPanels :: ![(Text, MmRect)],
    planSpineMm :: !Rational,
    planBodyPaper, planOutputPaper :: !Paper,
    planSpineSource :: !Spine,
    planArt :: !(Maybe FilePath),
    planFinish :: !Text
  }
  deriving stock (Eq, Show)

parseCoverPlan :: ByteString -> Either Text CoverPlan
parseCoverPlan bytes = case eitherDecodeStrict' bytes >>= parseEither (withObject "cover" parseConfig) of
  Left reason -> Left (T.pack reason)
  Right plan -> Right plan

parseConfig :: Object -> Parser CoverPlan
parseConfig fields = do
  knownKeys ["kind", "binding", "widthMm", "heightMm", "bodyPaper", "outputPaper", "spine", "frontFlapMm", "backFlapMm", "bleedMm", "media", "trim", "artwork", "finish"] fields
  kind <- choice fields "kind" ["cover", "jacket"]
  binding <- choice fields "binding" ["left", "right"]
  width <- positiveNumber fields "widthMm"
  height <- positiveNumber fields "heightMm"
  body <- fields .: "bodyPaper" >>= withObject "bodyPaper" parsePaper
  output <- fields .: "outputPaper" >>= withObject "outputPaper" parsePaper
  spine <- fields .: "spine" >>= withObject "spine" parseSpine
  spineWidth <- resolveSpine body spine
  frontFlap <- flapWidth kind fields "frontFlapMm"
  backFlap <- flapWidth kind fields "backFlapMm"
  bleed <- boundedNumber fields "bleedMm"
  require (bleed >= 0) "bleedMm は 0 以上で指定してください"
  statedTrim <- fields .:? "trim" >>= traverse (withObject "trim" parseRect)
  statedMedia <- fields .:? "media" >>= traverse (withObject "media" parseSize)
  artwork <- fields .:? "artwork" >>= traverse relativeArt
  finish <- choice fields "finish" ["none", "pp-gloss", "pp-matte"]
  let trimWidth = 2 * width + spineWidth + frontFlap + backFlap
      trim = fromMaybe (MmRect bleed bleed trimWidth height) statedTrim
      bleedBox = MmRect (leftMm trim - bleed) (topMm trim - bleed) (widthMm trim + 2 * bleed) (heightMm trim + 2 * bleed)
      media = fromMaybe (MmRect 0 0 (leftMm bleedBox + widthMm bleedBox) (topMm bleedBox + heightMm bleedBox)) statedMedia
  require (widthMm trim == trimWidth && heightMm trim == height) "trim の幅はパネル幅の合計、高さは仕上がりの高さに合わせてください"
  require (fits media bleedBox && widthMm media <= maxMeasure && heightMm media <= maxMeasure) "media に trim と塗り足しが収まる寸法を指定してください"
  let rightPanels =
        [("front-flap", frontFlap) | frontFlap > 0]
          <> [("front", width), ("spine", spineWidth), ("back", width)]
          <> [("back-flap", backFlap) | backFlap > 0]
      ordered = if binding == "right" then rightPanels else reverse rightPanels
      panels = snd (mapAccumL (nextPanel trim) (leftMm trim) ordered)
  pure (CoverPlan kind binding media trim bleedBox panels spineWidth body output spine artwork finish)

nextPanel :: MmRect -> Rational -> (Text, Rational) -> (Rational, (Text, MmRect))
nextPanel trim left (name, width) = (left + width, (name, MmRect left (topMm trim) width (heightMm trim)))

fits :: MmRect -> MmRect -> Bool
fits outer inner =
  leftMm inner >= leftMm outer
    && topMm inner >= topMm outer
    && leftMm inner + widthMm inner <= leftMm outer + widthMm outer
    && topMm inner + heightMm inner <= topMm outer + heightMm outer

flapWidth :: Text -> Object -> Key -> Parser Rational
flapWidth kind fields key = do
  configured <- optionalNumber fields key
  let width = fromMaybe 0 configured
      field = Key.toString key
  if kind == "jacket"
    then require (width > 0) (field <> " はカバーの袖の正の幅を指定してください")
    else require (width == 0) (field <> " は本体表紙に指定できません")
  pure width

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

parseSpine :: Object -> Parser Spine
parseSpine fields
  | KeyMap.member "widthMm" fields = do
      require (not (KeyMap.member "bodyPages" fields || KeyMap.member "adjustmentMm" fields)) "spine の widthMm と自動計算の指定は併記できません"
      knownKeys ["widthMm"] fields
      Explicit <$> positiveNumber fields "widthMm"
  | otherwise = do
      knownKeys ["bodyPages", "adjustmentMm"] fields
      Automatic <$> positiveCount fields "bodyPages" <*> (fromMaybe 0 <$> optionalNumber fields "adjustmentMm")

resolveSpine :: Paper -> Spine -> Parser Rational
resolveSpine _ (Explicit width) = pure width
resolveSpine paper (Automatic pages adjustment) = do
  thickness <- maybe (fail "自動計算には bodyPaper.thicknessMm が必要です") pure (paperThicknessMm paper)
  let width = fromInteger ((pages + 1) `div` 2) * thickness + adjustment
  require (width > 0 && width <= maxMeasure) "spine の計算結果は指定可能な正の幅でなければなりません"
  pure width

parseRect :: Object -> Parser MmRect
parseRect fields = do
  knownKeys ["leftMm", "topMm", "widthMm", "heightMm"] fields
  MmRect <$> boundedNumber fields "leftMm" <*> boundedNumber fields "topMm" <*> positiveNumber fields "widthMm" <*> positiveNumber fields "heightMm"

parseSize :: Object -> Parser MmRect
parseSize fields = do
  knownKeys ["widthMm", "heightMm"] fields
  MmRect 0 0 <$> positiveNumber fields "widthMm" <*> positiveNumber fields "heightMm"

relativeArt :: FilePath -> Parser FilePath
relativeArt path = do
  let upward = ".." `elem` (Posix.splitDirectories path <> Windows.splitDirectories path)
  require
    (not (T.null (T.strip (T.pack path))) && '\0' `notElem` path && Posix.isRelative path && Windows.isRelative path && not (Windows.hasDrive path || upward))
    "artwork は設定ファイルのディレクトリ内の相対パスで指定してください"
  pure path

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

-- Keep input arithmetic exact, bounding the exponent before conversion.
decimal :: Key -> Value -> Parser Rational
decimal key = withScientific (Key.toString key) $ \given -> do
  let number = Scientific.normalize given
      power = Scientific.base10Exponent number
      invalid = Key.toString key <> " は絶対値が 10^12 以下、小数点以下が 12 桁以内の数を指定してください"
  require (power >= negate decimalPlaces && power <= decimalPlaces) invalid
  let exact = toRational number
  require (abs exact <= maxMeasure) invalid
  pure exact

decimalPlaces :: Int
decimalPlaces = 12

maxMeasure :: Rational
maxMeasure = 10 ^ decimalPlaces

decimalJson :: Rational -> Value
decimalJson number = Number (Scientific.normalize (Scientific.scientific (round (number * maxMeasure)) (negate decimalPlaces)))

planJson :: CoverPlan -> Value
planJson plan =
  object
    [ "kind" .= planKind plan,
      "binding" .= planBinding plan,
      "media" .= rectJson (planMedia plan),
      "trim" .= rectJson (planTrim plan),
      "bleed" .= rectJson (planBleed plan),
      "panels" .= [object ["name" .= name, "rect" .= rectJson rect] | (name, rect) <- planPanels plan],
      "spine" .= spineJson plan,
      "bodyPaper" .= paperJson (planBodyPaper plan),
      "outputPaper" .= paperJson (planOutputPaper plan),
      "finish" .= planFinish plan,
      "artwork" .= planArt plan,
      "template" .= isNothing (planArt plan)
    ]

rectJson :: MmRect -> Value
rectJson rect =
  object
    [ "leftMm" .= decimalJson (leftMm rect),
      "topMm" .= decimalJson (topMm rect),
      "widthMm" .= decimalJson (widthMm rect),
      "heightMm" .= decimalJson (heightMm rect)
    ]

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

spineJson :: CoverPlan -> Value
spineJson plan = object ("widthMm" .= decimalJson (planSpineMm plan) : source)
  where
    source = case planSpineSource plan of
      Explicit _ -> ["mode" .= ("explicit" :: Text)]
      Automatic pages adjustment ->
        ["mode" .= ("automatic" :: Text), "bodyPages" .= pages, "adjustmentMm" .= decimalJson adjustment]
