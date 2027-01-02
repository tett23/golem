-- | The helpers that read style.toml and the values of its enumerations, which the decoder and the schema share (docs/adr ADR 0169, root ADR 0497).
module Golem.Project.Style.Read
  ( withValue,
    optKeyAt,
    reqKeyAt,
    textAt,
    keyPosition,
    keyAnn,
    validStyleName,
    kentenShapeNames,
    enumKey,
    baseSpacingValues,
    bindingValues,
    foldLineValues,
    foldPagesValues,
    groupAlignValues,
    keepPartsValues,
    kinsokuValues,
    nestedKagiValues,
    leaderValues,
    lineBreaksValues,
    markShapeValues,
    markerValues,
    monoAlignValues,
    numberingValues,
    overhangOntoValues,
    pageBreakingValues,
    rubyAdjacentValues,
    pageBreakValues,
    placementValues,
    refPageValues,
    sideValues,
    verticalValues,
    writingModeValues,
    captionPositionValues,
    figureCaptionPositionValues,
    figureCaptionAlignValues,
    alignValues,
  )
where

import Data.Char (isAsciiLower, isDigit)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Toml.Schema
import Toml.Semantics (valueAnn)
import Prelude hiding (fail)

{- | 'fromValue' and then a check of what it read, which fails at the
value (golem-project ADR 0008).
-}
withValue :: (FromValue a) => (l -> a -> Matcher l b) -> Value' l -> Matcher l b
withValue k v = fromValue v >>= k (valueAnn v)

-- | An optional key with the position of its value.
optKeyAt :: (FromValue a) => Text -> ParseTable l (Maybe (l, a))
optKeyAt k = optKeyOf k (\v -> (valueAnn v,) <$> fromValue v)

-- | A required key with the position of its value.
reqKeyAt :: (FromValue a) => Text -> ParseTable l (l, a)
reqKeyAt k = reqKeyOf k (\v -> (valueAnn v,) <$> fromValue v)

-- | 'optKeyAt' of a string.
textAt :: Text -> ParseTable l (Maybe (l, Text))
textAt = optKeyAt

-- | The position of the value of a key of a table; the table's own without it.
keyPosition :: Value' l -> Text -> l
keyPosition v k = case v of
  Table' l (MkTable t) -> maybe l (valueAnn . snd) (Map.lookup k t)
  _ -> valueAnn v

-- | The position of the name of a key of a table (root ADR 0873).
keyAnn :: Value' l -> Text -> l
keyAnn v k = case v of
  Table' l (MkTable t) -> maybe l fst (Map.lookup k t)
  _ -> valueAnn v

-- | Style names are used as HTML classes: [a-z][a-z0-9-]*.
validStyleName :: Text -> Bool
validStyleName n = case T.uncons n of
  Just (c, rest) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
  Nothing -> False

{- | The names of the shapes of kenten, in [kenten shape=...] and in
[composition] kenten (golem-driver ADR 0019): those of CSS
text-emphasis-style.
-}
kentenShapeNames :: [Text]
kentenShapeNames = ["sesame", "open-sesame", "dot", "open-dot", "circle", "open-circle", "double-circle", "open-double-circle", "triangle", "open-triangle"]

enumKey :: Text -> [Text] -> ParseTable l (Maybe Text)
enumKey k allowed =
  optKeyOf k $ withValue $ \l x ->
    if x `notElem` allowed
      then failAt l (T.unpack (k <> " に使えない値です: " <> x <> "（" <> T.intercalate ", " allowed <> " のどれか）"))
      else pure x

{- | The values of the enumerations of style.toml, written once for the
decoder and the schema (docs/adr ADR 0169).
-}
bindingValues, writingModeValues, lineBreaksValues, pageBreakValues, pageBreakingValues, monoAlignValues, groupAlignValues, baseSpacingValues, overhangOntoValues, kinsokuValues, nestedKagiValues, keepPartsValues, sideValues, markerValues, verticalValues, refPageValues, placementValues, numberingValues, markShapeValues, leaderValues :: [Text]
bindingValues = ["right", "left"]
writingModeValues = ["vertical", "horizontal"]
lineBreaksValues = ["join", "keep"]
pageBreakValues = ["recto", "any"]
monoAlignValues = ["center", "start"]
groupAlignValues = ["1:2:1", "0:1:0", "center", "start"]
baseSpacingValues = ["1:2:1", "0:1:0", "center"]
overhangOntoValues = ["kana", "none"]
kinsokuValues = ["strict", "loose"]
-- [composition] nested-kagi (root ADR 0632)
nestedKagiValues = ["normal", "short"]
-- [composition] page-breaking (root ADR 0655)
pageBreakingValues = ["optimal", "greedy"]
keepPartsValues = ["column", "page", "spread"]
sideValues = ["outside", "left", "right"]
markerValues = ["number", "symbol", "none"]
verticalValues = ["kanji", "kanji-digits", "tcy", "auto", "auto-digits"]
refPageValues = verticalValues <> ["sideways"]
placementValues = ["page-foot", "chapter-end"]
numberingValues = ["chapter", "file", "book", "page"]
-- [notes] mark-shape (docs/adr/0381): "flat" alone; the usual marks are set without the key
markShapeValues = ["flat"]
leaderValues = ["dots", "none"]

-- | [page] fold-marks, and the pages of a fold (root ADR 0797).
foldLineValues, foldPagesValues :: [Text]
foldLineValues = ["solid", "dashed", "none"]
foldPagesValues = ["all", "odd", "even"]

-- | [composition.ruby] adjacent (root ADR 0511).
rubyAdjacentValues :: [Text]
rubyAdjacentValues = ["jukugo", "separate"]

-- | [tables] caption-position (docs/adr/0262).
captionPositionValues :: [Text]
captionPositionValues = ["above", "below"]

-- | [figures] caption-position and caption-align (root ADR 0509).
figureCaptionPositionValues, figureCaptionAlignValues :: [Text]
figureCaptionPositionValues = ["above", "below", "side"]
figureCaptionAlignValues = ["start", "center", "end"]

-- | The values of align, in the order of 'ParaAlign' (docs/adr/0189).
alignValues :: [Text]
alignValues = ["left", "center", "right", "left-justified", "center-justified", "right-justified", "fully-justified", "towards-spine", "away-from-spine", "distributed"]
