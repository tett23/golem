-- | The syntax shared by OpenType feature settings in styles and inlines.
module Golem.Syntax.OpenType
  ( parseFeature,
    featureText,
    isFeatureTag,
    maxFeatureValue,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text (Text)
import Data.Text qualified as T

-- | The largest value of a feature.
maxFeatureValue :: Int
maxFeatureValue = 65535

-- | A tag: four ASCII letters and digits.
isFeatureTag :: Text -> Bool
isFeatureTag t = T.length t == 4 && T.all (\c -> isAsciiLower c || isAsciiUpper c || isDigit c) t

{- | The tag and the value of one of the four forms (docs/adr/0268); any
other text, HarfBuzz's ranges and word values among them, is Nothing.
-}
parseFeature :: Text -> Maybe (Text, Int)
parseFeature s = case T.uncons s of
  Just ('+', t) | isFeatureTag t -> Just (t, 1)
  Just ('-', t) | isFeatureTag t -> Just (t, 0)
  _ -> case T.breakOn "=" s of
    (t, "") | isFeatureTag t -> Just (t, 1)
    (t, rest)
      | isFeatureTag t,
        Just n <- T.stripPrefix "=" rest,
        not (T.null n),
        T.length n <= 5,
        T.all isDigit n,
        let v = read (T.unpack n),
        v <= maxFeatureValue ->
          Just (t, v)
    _ -> Nothing

-- | The normal form of a feature: @-tag@ for 0, @tag@ for 1, @tag=N@ otherwise.
featureText :: (Text, Int) -> Text
featureText (t, v) = case v of
  0 -> "-" <> t
  1 -> t
  _ -> t <> "=" <> T.pack (show v)
