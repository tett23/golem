{- | Kana with a voiced sound mark (root ADR 0673): the result of
@[dakuten: ...]@ and the clusters of a kana and U+3099 that are set as one
character.
-}
module Golem.Unicode.Kana
  ( voicedKana,
    dakutenBase,
  )
where

import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Unicode.FontMatchTable qualified as Table
import Golem.Unicode.Grapheme (graphemeClusters)
import Golem.Unicode.Ranges (RangeTable, lookupRange, rangeTable)

{- | Whether a character is a Letter (General_Category L) whose Unicode
17.0.0 Script is Hiragana or Katakana: small, halfwidth and extended kana
included, the prolonged sound mark (Common) and the marks not.
-}
isKanaLetter :: Char -> Bool
isKanaLetter c =
  lookupRange "Zzzz" scripts c `elem` ["Hira", "Kana"]
    && "L" `T.isPrefixOf` lookupRange "Cn" categories c

{- | The kana base of a cluster of a kana letter and U+3099 alone, which
is set as one character (root ADR 0673).
-}
dakutenBase :: Text -> Maybe Char
dakutenBase t = case T.unpack t of
  [base, '\x3099'] | isKanaLetter base -> Just base
  _ -> Nothing

{- | The text of @[dakuten: t]@ (root ADR 0673), or Nothing when @t@ is not
one grapheme of a kana letter with at most one voiced or semi-voiced sound
mark: empty, two graphemes, a combining mark alone, or a character other
than kana. A kana already voiced is kept as written; a semi-voiced kana
loses its mark for U+3099; any other kana is followed by U+3099. The
halfwidth marks U+FF9E and U+FF9F count as U+3099 and U+309A after a
halfwidth kana, for this judgement only.
-}
voicedKana :: Text -> Maybe Text
voicedKana t = case graphemeClusters t of
  [cluster] -> do
    (base, marks) <- T.uncons cluster
    let (letter, decomposed) = maybe (base, marks) (\(b, m) -> (b, T.cons m marks)) (IntMap.lookup (fromEnum base) decompositions)
    if not (isKanaLetter letter)
      then Nothing
      else case map (judged letter) (T.unpack decomposed) of
        [] -> Just (T.pack [letter, '\x3099'])
        [Just '\x3099'] -> Just t
        [Just '\x309A'] -> Just (T.pack [letter, '\x3099'])
        _ -> Nothing
  _ -> Nothing
  where
    judged letter m
      | m `elem` ['\x3099', '\x309A'] = Just m
      | isHalfwidth letter && m == '\xFF9E' = Just '\x3099'
      | isHalfwidth letter && m == '\xFF9F' = Just '\x309A'
      | otherwise = Nothing
    isHalfwidth c = c >= '\xFF66' && c <= '\xFF9D'

categories :: RangeTable Text
categories = rangeTable Table.categoryRanges

scripts :: RangeTable Text
scripts = rangeTable Table.scriptRanges

{- | The canonical decompositions of Unicode 17.0.0 into a kana and U+3099
or U+309A (UnicodeData.txt); there are no others.
-}
decompositions :: IntMap (Char, Char)
decompositions =
  IntMap.fromList
    [ (fromEnum c, (toEnum b, toEnum m))
    | (c, b, m) <-
        [ ('\x304C', 0x304B, 0x3099),
          ('\x304E', 0x304D, 0x3099),
          ('\x3050', 0x304F, 0x3099),
          ('\x3052', 0x3051, 0x3099),
          ('\x3054', 0x3053, 0x3099),
          ('\x3056', 0x3055, 0x3099),
          ('\x3058', 0x3057, 0x3099),
          ('\x305A', 0x3059, 0x3099),
          ('\x305C', 0x305B, 0x3099),
          ('\x305E', 0x305D, 0x3099),
          ('\x3060', 0x305F, 0x3099),
          ('\x3062', 0x3061, 0x3099),
          ('\x3065', 0x3064, 0x3099),
          ('\x3067', 0x3066, 0x3099),
          ('\x3069', 0x3068, 0x3099),
          ('\x3070', 0x306F, 0x3099),
          ('\x3071', 0x306F, 0x309A),
          ('\x3073', 0x3072, 0x3099),
          ('\x3074', 0x3072, 0x309A),
          ('\x3076', 0x3075, 0x3099),
          ('\x3077', 0x3075, 0x309A),
          ('\x3079', 0x3078, 0x3099),
          ('\x307A', 0x3078, 0x309A),
          ('\x307C', 0x307B, 0x3099),
          ('\x307D', 0x307B, 0x309A),
          ('\x3094', 0x3046, 0x3099),
          ('\x309E', 0x309D, 0x3099),
          ('\x30AC', 0x30AB, 0x3099),
          ('\x30AE', 0x30AD, 0x3099),
          ('\x30B0', 0x30AF, 0x3099),
          ('\x30B2', 0x30B1, 0x3099),
          ('\x30B4', 0x30B3, 0x3099),
          ('\x30B6', 0x30B5, 0x3099),
          ('\x30B8', 0x30B7, 0x3099),
          ('\x30BA', 0x30B9, 0x3099),
          ('\x30BC', 0x30BB, 0x3099),
          ('\x30BE', 0x30BD, 0x3099),
          ('\x30C0', 0x30BF, 0x3099),
          ('\x30C2', 0x30C1, 0x3099),
          ('\x30C5', 0x30C4, 0x3099),
          ('\x30C7', 0x30C6, 0x3099),
          ('\x30C9', 0x30C8, 0x3099),
          ('\x30D0', 0x30CF, 0x3099),
          ('\x30D1', 0x30CF, 0x309A),
          ('\x30D3', 0x30D2, 0x3099),
          ('\x30D4', 0x30D2, 0x309A),
          ('\x30D6', 0x30D5, 0x3099),
          ('\x30D7', 0x30D5, 0x309A),
          ('\x30D9', 0x30D8, 0x3099),
          ('\x30DA', 0x30D8, 0x309A),
          ('\x30DC', 0x30DB, 0x3099),
          ('\x30DD', 0x30DB, 0x309A),
          ('\x30F4', 0x30A6, 0x3099),
          ('\x30F7', 0x30EF, 0x3099),
          ('\x30F8', 0x30F0, 0x3099),
          ('\x30F9', 0x30F1, 0x3099),
          ('\x30FA', 0x30F2, 0x3099),
          ('\x30FE', 0x30FD, 0x3099)
        ]
    ]
