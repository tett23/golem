{- | The die that cuts a page or a cover (root ADR 0843): the outline of the
trimmed sheet or its rounded corners, and the windows cut out of it; what
is wrong with a shape; and the object die of production.json and
finishing.json.
-}
module Golem.Project.Die
  ( -- * As it is written
    DieShape (..),
    Corners (..),
    DieDef (..),
    drawsLine,

    -- * On a sheet
    Die (..),
    Corner (..),
    resolveDie,
    mirrorDie,
    mapPath,
    dieLines,
    dieOutlineEdges,
    dieWindowEdges,
    dieLineWeight,
    DieFault (..),
    DiePart (..),
    faultCode,
    faultMessage,

    -- * In production.json and finishing.json
    DieCommand (..),
    DieInstructions (..),
    dieInstructions,
    dieEncoding,
    dieJson,
    parseDie,
    diePhrase,
  )
where

import Control.DeepSeq (NFData)
import Data.Aeson (KeyValue, Object, ToJSON (..), Value (..), object, withArray, withObject, withText, (.:), (.=))
import Data.Aeson.Encoding qualified as Json
import Data.Aeson.Key (Key)
import Data.Aeson.Types (Parser)
import Data.Char (isDigit)
import Data.Foldable (toList)
import Data.List (sort)
import Data.Maybe (isJust, mapMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Geometry
import Golem.Geometry.Outline
import Golem.Geometry.Polygon (RPoint)
import Golem.Length (Sp (..), Unit (..), fromSp, toSp)
import Golem.Length.Decimal (showRationalDigits)
import Golem.Project.Paper
import Golem.Syntax.SameKey (SameKey)

-- | The corners a radius rounds.
data Corners = ForeEdge | AllCorners
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Corners rounded by a radius in mm, the name of a path, or the trimmed rectangle as it is.
data DieShape = Rounded !Rational !Corners | Outline !Text | PlainRect
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | [page.die]: the shape, and the names of the paths of the windows.
data DieDef = DieDef {dieShape :: !DieShape, dieWindows :: ![Text]}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Whether the die has a line to cut along: rounded corners alone are ordered by their radius.
drawsLine :: DieDef -> Bool
drawsLine (DieDef shape windows) = not (null windows) || case shape of Outline _ -> True; _ -> False

{- | A die on a sheet, its origin at the lower left: every subpath is closed.
The polygons are for the checks and are made when they are read.
-}
data Die = Die
  { dieTrim :: !Rect,
    dieOutline :: !(Maybe SubPath),
    -- | the radius in mm
    dieCorners :: !(Maybe (Rational, [Corner])),
    dieHoles :: ![SubPath],
    dieOutlinePolygon :: [RPoint],
    dieHolePolygons :: [[RPoint]]
  }
  deriving stock (Eq, Show)

-- | The outline, or a window by its place from 1.
data DiePart = OutlinePart | WindowPart !Int
  deriving stock (Eq, Show)

data DieFault
  = NotOneClosed !DiePart
  | TouchesItself !DiePart
  | OffTrim
  | WindowOutside !Int
  | WindowsMeet !Int !Int
  | RadiusTooLarge
  deriving stock (Eq, Show)

{- | The die of a trimmed rectangle from its outline, or its corners and
their radius in mm, and its windows, or every fault of the shape.
-}
resolveDie :: Rect -> Maybe Path -> Maybe (Rational, [Corner]) -> [Path] -> Either [DieFault] Die
resolveDie trim@(Rect x y w h) outline corners windows
  | null faults = Right (Die trim (snd <$> outer) corners (map snd holes) outerPolygon (map (outlinePolygon . snd) holes))
  | otherwise = Left faults
  where
    parts = [(OutlinePart, p) | Just p <- [outline]] <> [(WindowPart i, p) | (i, p) <- zip [1 ..] windows]
    closed = [(part, sub) | (part, Path [sub]) <- parts, subClosed sub, not (null (subSegments sub))]
    outer = case [c | c@(OutlinePart, _) <- closed] of
      c : _ -> Just c
      [] -> Nothing
    holes = [(i, sub) | (WindowPart i, sub) <- closed]
    radius = toSp Mm . fst <$> corners
    outerPolygon = outlinePolygon $ case (outer, radius, corners) of
      (Just (_, sub), _, _) -> sub
      (_, Just r, Just (_, at)) -> roundedRect trim r at
      _ -> roundedRect trim 0 []
    faults
      | not (null broken) = broken
      | otherwise = [OffTrim | Just (_, sub) <- [outer], not (onTrim (outlinePolygon sub))] <> tooLarge <> if null tooLarge then outside <> meeting else []
    broken = [NotOneClosed part | (part, _) <- parts, part `notElem` map fst closed] <> [TouchesItself part | (part, sub) <- closed, not (simplePolygon (outlinePolygon sub))]
    tooLarge = [RadiusTooLarge | Just r <- [radius], Just (_, at) <- [corners], any (\(a, b, side) -> fromIntegral (length (filter (`elem` at) [a, b])) * r > side) [(TopLeft, TopRight, w), (TopRight, BottomRight, h), (BottomRight, BottomLeft, w), (BottomLeft, TopLeft, h)]]
    polygons = [(i, outlinePolygon sub) | (i, sub) <- holes]
    outside = [WindowOutside i | (i, poly) <- polygons, polygonsTouch outerPolygon poly || not (all (insidePolygon outerPolygon) (take 1 poly))]
    meeting = [WindowsMeet i j | (i, a) <- polygons, (j, b) <- polygons, i < j, polygonsTouch a b || any (insidePolygon a) (take 1 b) || any (insidePolygon b) (take 1 a)]
    -- each side of the box round the outline is within 0.01 mm of that of the trimmed rectangle, which is rounded to sp too
    onTrim poly =
      let (xs, ys) = unzip poly
          at a (Sp b) = abs (a - toRational b) <= fromInteger (ceiling (10 * dieTolerance))
       in at (minimum xs) x && at (maximum xs) (x + w) && at (minimum ys) y && at (maximum ys) (y + h)

{- | The die of a page whose gutter is on the other side: the sheet is cut
once, so that its back has the die turned over the middle of the page.
-}
mirrorDie :: Die -> Die
mirrorDie (Die trim@(Rect x _ w _) outline corners holes outer holePolygons) =
  Die trim (mapSubPath flipped <$> outline) (fmap (map other) <$> corners) (map (mapSubPath flipped) holes) (map across outer) (map (map across) holePolygons)
  where
    flipped (a, b) = (x + x + w - a, b)
    across (a, b) = (toRational (unSp (x + x + w)) - a, b)
    other = \case
      TopLeft -> TopRight
      TopRight -> TopLeft
      BottomRight -> BottomLeft
      BottomLeft -> BottomRight

mapPath :: (Point -> Point) -> Path -> Path
mapPath f (Path subs) = Path (map (mapSubPath f) subs)

mapSubPath :: (Point -> Point) -> SubPath -> SubPath
mapSubPath f (SubPath start segments shut) = SubPath (f start) (map segment segments) shut
  where
    segment = \case
      LineTo p -> LineTo (f p)
      CurveTo a b p -> CurveTo (f a) (f b) (f p)

-- | The lines to cut along: the outline and the windows.
dieLines :: Die -> [SubPath]
dieLines die = maybe id (:) (dieOutline die) (dieHoles die)

-- | 0.1 mm.
dieLineWeight :: Sp
dieLineWeight = toSp Mm (1 % 10)

-- | The edges of the outline that are not along a side of the trimmed rectangle, which the checks of the trim see.
dieOutlineEdges :: Die -> [((Rational, Rational), (Rational, Rational))]
dieOutlineEdges die = filter (not . alongTrim) (polygonEdges (dieOutlinePolygon die))
  where
    Rect x y w h = dieTrim die
    alongTrim ((ax, ay), (bx, by)) = or ([close ax s && close bx s | s <- [x, x + w]] <> [close ay s && close by s | s <- [y, y + h]])
    close a (Sp b) = abs (a - toRational b) <= fromInteger (ceiling (10 * dieTolerance))

dieWindowEdges :: Die -> [((Rational, Rational), (Rational, Rational))]
dieWindowEdges = concatMap polygonEdges . dieHolePolygons

faultCode :: DieFault -> Text
faultCode = \case
  NotOneClosed _ -> "G03353"
  TouchesItself _ -> "G03353"
  OffTrim -> "G03354"
  WindowOutside _ -> "G03355"
  WindowsMeet _ _ -> "G03355"
  RadiusTooLarge -> "G03356"

faultMessage :: DieFault -> Text
faultMessage = \case
  NotOneClosed part -> "型の" <> partName part <> "には、Z で閉じた部分パスをちょうど一つ書きます"
  TouchesItself part -> "型の" <> partName part <> "が、自分と交わるか接しています"
  OffTrim -> "型の輪郭の外接矩形が、仕上がりの矩形と合いません（四辺とも 0.01mm まで）"
  WindowOutside i -> "型の" <> partName (WindowPart i) <> "が、輪郭の外に出るか、輪郭に接しています"
  WindowsMeet i j -> "型の窓が重なるか接しています（" <> T.show i <> " 番目と " <> T.show j <> " 番目）"
  RadiusTooLarge -> "型の角丸の半径が、仕上がりの辺に収まりません"
  where
    partName = \case
      OutlinePart -> "輪郭"
      WindowPart i -> "窓（" <> T.show i <> " 番目）"

-- | A command of a path, in pt from the lower left of the PDF.
data DieCommand = MoveTo ![Rational] | LineBy ![Rational] | CurveBy ![Rational] | ClosePath
  deriving stock (Eq, Show)

-- | The object die: the name of the plate the lines are on, or the name and the digest of the PDF of the lines.
data DieInstructions = DieInstructions
  { diOutline :: !(Maybe [DieCommand]),
    diCorners :: !(Maybe (Rational, [Corner])),
    diWindows :: ![[DieCommand]],
    diPlate :: !(Maybe Text),
    diPdf :: !(Maybe (Text, Text))
  }
  deriving stock (Eq, Show)

{- | The die in the coordinates of a PDF whose trimmed page starts at a
point, rounded as the PDF writes them.
-}
dieInstructions :: Point -> Maybe Text -> Maybe (Text, Text) -> Die -> DieInstructions
dieInstructions (ox, oy) plate pdf die = DieInstructions (commands <$> dieOutline die) (dieCorners die) (map commands (dieHoles die)) plate pdf
  where
    commands (SubPath start segments _) = MoveTo (at start) : map command segments <> [ClosePath]
    command = \case
      LineTo p -> LineBy (at p)
      CurveTo a b p -> CurveBy (concatMap at [a, b, p])
    at (x, y) = map (rounded . fromSp Pt) [x + ox, y + oy]
    rounded n = round (n * 10000) % 10000

cornerWords :: [(Text, Corner)]
cornerWords = [("topLeft", TopLeft), ("topRight", TopRight), ("bottomRight", BottomRight), ("bottomLeft", BottomLeft)]

dieEncoding :: DieInstructions -> Json.Encoding
dieEncoding = Json.pairs . mconcat . dieFields

dieJson :: DieInstructions -> Value
dieJson = object . dieFields

-- | Every key in the order of the table of root ADR 0843.
dieFields :: (KeyValue e field) => DieInstructions -> [field]
dieFields d =
  [ "outline" .= fmap path (diOutline d),
    "corners" .= fmap Rounding (diCorners d),
    "windows" .= map path (diWindows d),
    "plate" .= diPlate d,
    "pdf" .= (fst <$> diPdf d),
    "pdfSha256" .= (snd <$> diPdf d)
  ]
  where
    path = map $ \case
      MoveTo ns -> word "M" ns
      LineBy ns -> word "L" ns
      CurveBy ns -> word "C" ns
      ClosePath -> word "Z" []
    word name ns = toJSON (String name : map decimalJson ns)

newtype Rounding = Rounding (Rational, [Corner])

instance ToJSON Rounding where
  toJSON = object . roundingFields
  toEncoding = Json.pairs . mconcat . roundingFields

roundingFields :: (KeyValue e field) => Rounding -> [field]
roundingFields (Rounding (radius, at)) = ["radiusMm" .= decimalJson radius, "at" .= [name | (name, corner) <- cornerWords, corner `elem` at]]

-- | The object die of production.json, with every key and no other.
parseDie :: Object -> Parser DieInstructions
parseDie fields = do
  knownKeys ["outline", "corners", "windows", "plate", "pdf", "pdfSha256"] fields
  outline <- fields .: "outline" >>= orNull pathFrom
  corners <- fields .: "corners" >>= orNull (withObject "corners" cornersFrom)
  windows <- fields .: "windows" >>= withArray "windows" (traverse pathFrom . toList)
  plate <- fields .: "plate" >>= orNull (withText "plate" pure)
  pdf <- fields .: "pdf" >>= orNull (withText "pdf" pure)
  digest <- fields .: "pdfSha256" >>= orNull (withText "pdfSha256" pure)
  require (maybe True (\d -> T.length d == 64 && T.all (\c -> isDigit c || c >= 'a' && c <= 'f') d) digest) "die の pdfSha256 は小文字の十六進 64 桁でなければなりません"
  require (isJust pdf == isJust digest) "die の pdf と pdfSha256 は、両方を書くか、両方を null にします"
  require (isJust outline || isJust corners || not (null windows)) "die には、outline、corners、windows のどれかが要ります"
  pure (DieInstructions outline corners windows plate ((,) <$> pdf <*> digest))
  where
    orNull :: (Value -> Parser a) -> Value -> Parser (Maybe a)
    orNull read' = \case
      Null -> pure Nothing
      value -> Just <$> read' value
    cornersFrom object' = do
      knownKeys ["radiusMm", "at"] object'
      radius <- positiveNumber object' ("radiusMm" :: Key)
      at <- object' .: "at"
      let known = mapMaybe (`lookup` cornerWords) at
      require (length known == length at && not (null at) && and (zipWith (<) known (drop 1 known))) "die の at は、topLeft、topRight、bottomRight、bottomLeft の順に一つずつでなければなりません"
      pure (radius, known)
    pathFrom value =
      withArray "die" (traverse (withArray "die" (command . toList)) . toList) value >>= \case
        path@(MoveTo _ : rest@(_ : _ : _)) | ClosePath <- last rest, all inner (init rest) -> pure path
        _ -> fail "die のパスは、M で始まり、L か C を挟み、Z で終わります"
    inner = \case
      LineBy _ -> True
      CurveBy _ -> True
      _ -> False
    command = \case
      String "M" : ns | length ns == 2 -> MoveTo <$> traverse number ns
      String "L" : ns | length ns == 2 -> LineBy <$> traverse number ns
      String "C" : ns | length ns == 6 -> CurveBy <$> traverse number ns
      [String "Z"] -> pure ClosePath
      _ -> fail "die のパスの命令が読めません"
    number = \case
      Number n | Just exact <- exactDecimal n -> pure exact
      _ -> fail "die のパスの座標は数でなければなりません"

-- | The die in Japanese, for production.txt.
diePhrase :: DieInstructions -> Text
diePhrase d = T.intercalate "、" (rounded <> ["変形の輪郭" | isJust (diOutline d)] <> ["窓 " <> T.show (length (diWindows d)) <> " か所" | not (null (diWindows d))] <> line)
  where
    rounded = ["角丸の半径 " <> showRationalDigits 12 radius <> " mm（" <> T.intercalate "、" (map corner (sort at)) <> "）" | Just (radius, at) <- [diCorners d]]
    line = ["線は " <> name <> " にある" | Just (name, _) <- [diPdf d]] <> ["線は版 " <> T.unwords (T.words name) <> " にある" | Just name <- [diPlate d]]
    corner = \case
      TopLeft -> "左上"
      TopRight -> "右上"
      BottomRight -> "右下"
      BottomLeft -> "左下"
