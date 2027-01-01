-- | Exact millimetre geometry and configuration for book covers (root ADR 0697).
module Golem.Cli.Cover.Config
  ( MmRect (..),
    Paper (..),
    PaperWeight (..),
    Spine (..),
    CoverPlan (..),
    productionFile,
    parseCoverPlan,
    pdfRect,
    planJson,
    paperJson,
    spineJson,
  )
where

import Control.Monad (when)
import Data.Aeson (Object, Value (..), eitherDecodeStrict', object, withObject, (.:), (.:?), (.=))
import Data.Aeson.Key (Key)
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Parser, parseEither)
import Data.Bifunctor (bimap, first)
import Data.ByteString (ByteString)
import Data.List (mapAccumL)
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Unit (..), toSp)
import Golem.Pdf.Rect (Rect (..))
import Golem.Project.Die (Die, faultMessage, mapPath, resolveDie)
import Golem.Project.Paper
import Golem.Project.PathData (Path, readStylePath)
import Golem.Project.Production (Binding (..), Instructions (..), Method (..), trimMm)
import System.FilePath.Posix qualified as Posix
import System.FilePath.Windows qualified as Windows

data MmRect = MmRect
  { leftMm, topMm, widthMm, heightMm :: !Rational
  }
  deriving stock (Eq, Show)

-- | The width as it is given, reckoned from the pages of the body, or read from its production.json with a correction (root ADR 0842).
data Spine = Explicit !Rational | Automatic !Integer !Rational | FromProduction !FilePath !Rational
  deriving stock (Eq, Show)

data CoverPlan = CoverPlan
  { planKind :: !Text,
    planBinding :: !Text,
    planMedia, planTrim, planBleed :: !MmRect,
    planPanels :: ![(Text, MmRect)],
    planSpineMm :: !Rational,
    planBodyPaper, planOutputPaper :: !Paper,
    planSpineSource :: !Spine,
    -- | the instructions of the body of a cover whose spine is read from them
    planProduction :: !(Maybe Instructions),
    planArt :: !(Maybe FilePath),
    planFinish :: !Text,
    -- | what the sheet is cut to (root ADR 0843)
    planDie :: !(Maybe Die)
  }
  deriving stock (Eq, Show)

-- | The production.json the spine of a configuration is read from, if it is.
productionFile :: ByteString -> Either Text (Maybe FilePath)
productionFile bytes = decoded bytes $ \fields ->
  fields .:? "spine" >>= \case
    Just (Object spine) | KeyMap.member "mode" spine -> spineFile <$> parseSpine spine
    _ -> pure Nothing
  where
    spineFile = \case
      FromProduction file _ -> Just file
      _ -> Nothing

-- | A configuration, with the instructions of its 'productionFile'.
parseCoverPlan :: Maybe Instructions -> ByteString -> Either Text CoverPlan
parseCoverPlan production bytes = decoded bytes (parseConfig production)

decoded :: ByteString -> (Object -> Parser a) -> Either Text a
decoded bytes parser = first T.pack (eitherDecodeStrict' bytes >>= parseEither (withObject "cover" parser))

parseConfig :: Maybe Instructions -> Object -> Parser CoverPlan
parseConfig production fields = do
  knownKeys ["kind", "binding", "widthMm", "heightMm", "bodyPaper", "outputPaper", "spine", "frontFlapMm", "backFlapMm", "bleedMm", "media", "trim", "artwork", "finish", "die"] fields
  kind <- choice fields "kind" ["cover", "jacket"]
  binding <- choice fields "binding" ["left", "right"]
  width <- positiveNumber fields "widthMm"
  height <- positiveNumber fields "heightMm"
  output <- fields .: "outputPaper" >>= withObject "outputPaper" parsePaper
  spine <- fields .: "spine" >>= withObject "spine" parseSpine
  (body, spineWidth) <- case spine of
    FromProduction _ adjustment -> do
      when (KeyMap.member "bodyPaper" fields) (fail "bodyPaper は production.json から取るので、spine の mode が production のときは書けません")
      maybe (fail "spine の production.json がありません") (producedSpine binding width height adjustment) production
    _ -> do
      paper <- fields .: "bodyPaper" >>= withObject "bodyPaper" parsePaper
      (paper,) <$> resolveSpine paper spine
  frontFlap <- flapWidth kind fields "frontFlapMm"
  backFlap <- flapWidth kind fields "backFlapMm"
  bleed <- boundedNumber fields "bleedMm"
  require (bleed >= 0) "bleedMm は 0 以上で指定してください"
  statedTrim <- fields .:? "trim" >>= traverse (withObject "trim" parseRect)
  statedMedia <- fields .:? "media" >>= traverse (withObject "media" parseSize)
  artwork <- fields .:? "artwork" >>= traverse (relativePath "artwork")
  finish <- choice fields "finish" ["none", "pp-gloss", "pp-matte"]
  let trimWidth = 2 * width + spineWidth + frontFlap + backFlap
      trim = fromMaybe (MmRect bleed bleed trimWidth height) statedTrim
      bleedBox = MmRect (leftMm trim - bleed) (topMm trim - bleed) (widthMm trim + 2 * bleed) (heightMm trim + 2 * bleed)
      media = fromMaybe (MmRect 0 0 (leftMm bleedBox + widthMm bleedBox) (topMm bleedBox + heightMm bleedBox)) statedMedia
  require (widthMm trim == trimWidth && heightMm trim == height) "trim の幅はパネル幅の合計、高さは仕上がりの高さに合わせてください"
  require (fits media bleedBox && widthMm media <= maxMeasure && heightMm media <= maxMeasure) "media に trim と塗り足しが収まる寸法を指定してください"
  die <- fields .:? "die" >>= traverse (withObject "die" (parseDieOf kind (pdfRect (heightMm media) trim)))
  let rightPanels =
        [("front-flap", frontFlap) | frontFlap > 0]
          <> [("front", width), ("spine", spineWidth), ("back", width)]
          <> [("back-flap", backFlap) | backFlap > 0]
      ordered = if binding == "right" then rightPanels else reverse rightPanels
      panels = snd (mapAccumL (nextPanel trim) (leftMm trim) ordered)
  pure (CoverPlan kind binding media trim bleedBox panels spineWidth body output spine production artwork finish die)

{- | The die of a sheet: its paths are in mm from the upper left corner of
the trimmed sheet, whose four corners are all on the fore edges. The
corners of a jacket are at the ends of its flaps.
-}
parseDieOf :: Text -> Rect -> Object -> Parser Die
parseDieOf kind (Rect x y w h) fields = do
  knownKeys ["cornerRadiusMm", "corners", "outline", "windows"] fields
  radius <- if KeyMap.member "cornerRadiusMm" fields then Just <$> positiveNumber fields "cornerRadiusMm" else pure Nothing
  require (isNothing radius || kind == "cover") "die の cornerRadiusMm は、ブックカバーには指定できません。角が袖の端になります"
  when (KeyMap.member "corners" fields) $ do
    _ <- choice fields "corners" ["fore-edge", "all"]
    require (isJust radius) "die の corners には cornerRadiusMm が要ります"
  outline <- fields .:? "outline" >>= traverse (pathOf "outline")
  windows <- fields .:? "windows" >>= traverse (pathOf "windows") . fromMaybe []
  require (isNothing radius || isNothing outline) "die の cornerRadiusMm と outline は併記できません"
  require (isJust radius || isJust outline || not (null windows)) "die に型がありません。cornerRadiusMm、outline、windows のどれかを書きます"
  either (fail . T.unpack . T.intercalate "、" . map faultMessage) pure (resolveDie (Rect x y w h) outline ((,[minBound ..]) <$> radius) windows)
  where
    pathOf :: String -> Text -> Parser Path
    pathOf key text = either (\e -> fail ("die の " <> key <> " のパスが読めません: " <> show e)) (pure . mapPath (bimap (x +) (y + h -))) (readStylePath Mm text)

-- | Round the absolute edges once so adjacent boxes share the same edge.
pdfRect :: Rational -> MmRect -> Rect
pdfRect mediaHeight (MmRect left top width height) =
  let sp = toSp Mm
      x = sp left
      y = sp (mediaHeight - top - height)
   in Rect x y (sp (left + width) - x) (sp (mediaHeight - top) - y)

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

parseSpine :: Object -> Parser Spine
parseSpine fields
  | KeyMap.member "mode" fields = do
      _ <- choice fields "mode" ["production"]
      knownKeys ["mode", "file", "adjustmentMm"] fields
      FromProduction <$> (fields .: "file" >>= relativePath "file") <*> (fromMaybe 0 <$> optionalNumber fields "adjustmentMm")
  | KeyMap.member "widthMm" fields = do
      require (not (KeyMap.member "bodyPages" fields || KeyMap.member "adjustmentMm" fields)) "spine の widthMm と自動計算の指定は併記できません"
      knownKeys ["widthMm"] fields
      Explicit <$> positiveNumber fields "widthMm"
  | otherwise = do
      knownKeys ["bodyPages", "adjustmentMm"] fields
      Automatic <$> positiveCount fields "bodyPages" <*> (fromMaybe 0 <$> optionalNumber fields "adjustmentMm")

resolveSpine :: Paper -> Spine -> Parser Rational
resolveSpine paper = \case
  Automatic pages adjustment -> do
    thickness <- maybe (fail "自動計算には bodyPaper.thicknessMm が必要です") pure (paperThicknessMm paper)
    spineWithin (fromInteger ((pages + 1) `div` 2) * thickness + adjustment)
  Explicit width -> pure width
  FromProduction {} -> fail "spine の production.json がありません"

spineWithin :: Rational -> Parser Rational
spineWithin width = do
  require (width > 0 && width <= maxMeasure) "spine の計算結果は指定可能な正の幅でなければなりません"
  pure width

{- | The paper of the body and the width of the spine from production.json,
when it is of a book of the size and the side of the cover that has a
spine (root ADR 0842).
-}
producedSpine :: Text -> Rational -> Rational -> Rational -> Instructions -> Parser (Paper, Rational)
producedSpine binding width height adjustment production = do
  require (inTrimMm production == (inMm width, inMm height)) "production.json の trim が、カバーの widthMm と heightMm と合いません"
  require (maybe True ((== binding) . side) (inBinding production)) "production.json の binding が、カバーの binding と合いません"
  when (inMethod production == Just Saddle) (fail "production.json の method が saddle の本には、背の面がありません")
  block <- maybe (fail "production.json の blockThicknessMm がありません。本文用紙の紙厚を書いて組み直します") pure (inBlockThicknessMm production)
  paper <- maybe (fail "production.json の bodyPaper がありません") pure (inBodyPaper production)
  (paper,) <$> spineWithin (block + adjustment)
  where
    -- as the sizes of production.json are
    inMm = trimMm . toSp Mm
    side = \case
      BoundLeft -> "left"
      BoundRight -> "right"

parseRect :: Object -> Parser MmRect
parseRect fields = do
  knownKeys ["leftMm", "topMm", "widthMm", "heightMm"] fields
  MmRect <$> boundedNumber fields "leftMm" <*> boundedNumber fields "topMm" <*> positiveNumber fields "widthMm" <*> positiveNumber fields "heightMm"

parseSize :: Object -> Parser MmRect
parseSize fields = do
  knownKeys ["widthMm", "heightMm"] fields
  MmRect 0 0 <$> positiveNumber fields "widthMm" <*> positiveNumber fields "heightMm"

relativePath :: String -> FilePath -> Parser FilePath
relativePath key path = do
  let upward = ".." `elem` (Posix.splitDirectories path <> Windows.splitDirectories path)
  require
    (not (T.null (T.strip (T.pack path))) && '\0' `notElem` path && Posix.isRelative path && Windows.isRelative path && not (Windows.hasDrive path || upward))
    (key <> " は設定ファイルのディレクトリ内の相対パスで指定してください")
  pure path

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

spineJson :: CoverPlan -> Value
spineJson plan = object ("widthMm" .= decimalJson (planSpineMm plan) : source)
  where
    source = case planSpineSource plan of
      Explicit _ -> ["mode" .= ("explicit" :: Text)]
      Automatic pages adjustment ->
        ["mode" .= ("automatic" :: Text), "bodyPages" .= pages, "adjustmentMm" .= decimalJson adjustment]
      FromProduction _ adjustment ->
        ["mode" .= ("production" :: Text), "adjustmentMm" .= decimalJson adjustment]
          <> concat [["productionPdfSha256" .= inPdfSha256 p, "blockThicknessMm" .= fmap decimalJson (inBlockThicknessMm p)] | Just p <- [planProduction plan]]
