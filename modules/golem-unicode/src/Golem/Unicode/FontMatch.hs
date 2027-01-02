{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DerivingStrategies #-}

-- | Unicode conditions for choosing a font for an extended grapheme cluster (root ADR 0549).
module Golem.Unicode.FontMatch
  ( UnicodeFontMatch,
    parseUnicodeFontMatch,
    matchesUnicodeFont,
    isEmojiCluster,
  )
where

import Data.Char (ord)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Syntax.SameKey (SameKey)
import Golem.Unicode.FontMatchTable qualified as Table
import Golem.Unicode.Grapheme (graphemeClusters)
import Golem.Unicode.Ranges (RangeTable, lookupRange, rangeTable)
import Numeric (readHex)

data UnicodeFontMatch
  = ExactCluster !Text
  | GeneralCategory !Text
  | Script !Text
  | ScalarRange !Int !Int
  | Emoji
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

-- | Parse one condition, with exact spelling for Unicode aliases.
parseUnicodeFontMatch :: Text -> Maybe UnicodeFontMatch
parseUnicodeFontMatch "emoji" = Just Emoji
parseUnicodeFontMatch text
  | Just cluster <- T.stripPrefix "char=" text, [_] <- graphemeClusters cluster = Just (ExactCluster cluster)
  | Just category <- T.stripPrefix "gc=" text, category `elem` Table.categoryAliases = Just (GeneralCategory category)
  | Just script <- T.stripPrefix "sc=" text, script `elem` Table.scriptAliases = Just (Script script)
  | otherwise = case T.splitOn ".." text of
      [single] -> (\point -> ScalarRange point point) <$> scalar single
      [start, end] -> do
        lo <- scalar start
        hi <- scalar end
        if lo <= hi && (hi < 0xD800 || lo > 0xDFFF) then Just (ScalarRange lo hi) else Nothing
      _ -> Nothing
  where
    scalar value = do
      digits <- T.stripPrefix "U+" value
      let len = T.length digits
      if len < 4 || len > 6
        then Nothing
        else case readHex (T.unpack digits) of
          [(n, "")] | n <= 0x10FFFF && (n < 0xD800 || n > 0xDFFF) -> Just n
          _ -> Nothing

{- | The input is a single cluster. Only the explicit character and emoji
conditions inspect the whole cluster.
-}
matchesUnicodeFont :: UnicodeFontMatch -> Text -> Bool
matchesUnicodeFont (ExactCluster expected) text = text == expected
matchesUnicodeFont Emoji text = isEmojiCluster text
matchesUnicodeFont condition text = case T.uncons text of
  Nothing -> False
  Just (c, _) -> case condition of
    GeneralCategory category ->
      let actual = lookupRange "Cn" categories c
       in case category of
            "LC" -> actual `elem` ["Ll", "Lt", "Lu"]
            _ -> category `T.isPrefixOf` actual
    Script script -> lookupRange "Zzzz" scripts c == script
    ScalarRange lo hi -> lo <= ord c && ord c <= hi

-- | True when the entire cluster belongs to RGI_Emoji from Emoji 17.0.
isEmojiCluster :: Text -> Bool
isEmojiCluster text
  | T.any (== '\xFE0E') text = False
  | Just (c, rest) <- T.uncons text, T.null rest = lookupRange False emojiPoints c
  | otherwise = Set.member text emojiSequences

categories :: RangeTable Text
categories = rangeTable Table.categoryRanges

scripts :: RangeTable Text
scripts = rangeTable Table.scriptRanges

emojiPoints :: RangeTable Bool
emojiPoints = rangeTable Table.emojiRanges

emojiSequences :: Set.Set Text
emojiSequences = Set.fromList Table.emojiSequences
