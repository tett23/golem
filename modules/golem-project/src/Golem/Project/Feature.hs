{- | OpenType features of style.toml (docs/adr/0268): the four ways of
writing one, @tag@, @+tag@, @-tag@ and @tag=N@, their normal form, and a
list of features with the last value of each tag kept.
-}
module Golem.Project.Feature
  ( Feature (..),
    FeatureSite (..),
    parseFeature,
    featureText,
    normalFeatures,
    normalFeatureTexts,
    featureMessage,
    maxFeatureValue,
    isFeatureTag,
  )
where

import Control.DeepSeq (NFData)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Syntax (SrcSpan)
import Golem.Syntax.OpenType (featureText, isFeatureTag, maxFeatureValue, parseFeature)
import Golem.Syntax.SameKey (SameKey)

{- | Where a feature was written, for G08103 (docs/adr/0268): a value of
style.toml by its line and column, a @style-def, or nowhere (a feature
Golem makes).
-}
data FeatureSite
  = SiteNone
  | -- | the line and the column of the value in style.toml, from 1
    SiteToml !Int !Int
  | -- | the line of a @style-def
    SiteSource !SrcSpan
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | A feature: its tag of four characters and its value, 0 to 65535.
data Feature = Feature
  { ftTag :: !Text,
    ftValue :: !Int,
    ftSite :: !FeatureSite
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The last value of each tag, at the place of its last value
(docs/adr/0268): HarfBuzz takes the last feature of a tag, so the list
shapes as the one given.
-}
normalFeatures :: [(Text, Int)] -> [(Text, Int)]
normalFeatures fs =
  let lastAt = Map.fromList [(t, i) | (i, (t, _)) <- zip [0 :: Int ..] fs]
   in [f | (i, f@(t, _)) <- zip [0 ..] fs, Map.lookup t lastAt == Just i]

-- | 'normalFeatures' in the normal form, as the shaping and CSS take it.
normalFeatureTexts :: [Feature] -> [Text]
normalFeatureTexts fs = map featureText (normalFeatures [(ftTag f, ftValue f) | f <- fs])

-- | The message of G03124 (docs/adr/0268).
featureMessage :: Text -> Text
featureMessage s = "OpenType の機能の書き方が正しくありません: " <> s <> "（smcp、-liga、salt=2 のように書きます）"
