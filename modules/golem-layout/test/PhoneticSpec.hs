{- | IPA as a class of its own in the composition (root ADR 0601): no
break and no hyphenation inside an IPA word (I2), and the space between
Japanese and a Phonetic character the space between Japanese and Latin
(I4).
-}
module PhoneticSpec (phoneticTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (compose, fs)
import Golem.Layout.Hyphenation.EnUs (englishUS)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Test.Tasty
import Test.Tasty.HUnit

-- | The environment of US English words: the patterns would hyphenate a Latin word.
enUS :: ComposeEnv
enUS = (defaultComposeEnv fs) {cePatterns = const (Just englishUS)}

-- | The texts of the boxes of items.
boxTexts :: [Item] -> [Text]
boxTexts its = [bcText c | Box _ c <- its, not (T.null (bcText c))]

-- | The items before the end of the paragraph.
body :: [Item] -> [Item]
body its = take (length its - 3) its

-- | The lines of a paragraph of a measure of @n@ half-ems, each the texts of its boxes.
linesOf :: Int -> Text -> [[Text]]
linesOf n t =
  let its = compose enUS t
      br = breakParagraph defaultParams (const (Sp (unSp fs * fromIntegral n `div` 2))) its
   in [boxTexts (lineItems l) | l <- brLines br]

phoneticTests :: TestTree
phoneticTests =
  testGroup
    "IPA words (root ADR 0601)"
    [ testCase "root ADR 0601 I2: an IPA word is one box, with no penalty and no glue inside it" $
        mapM_
          ( \w -> do
              (w, body (compose enUS w)) @?= (w, [x | x@Box {} <- body (compose enUS w)])
              (w, boxTexts (compose enUS w)) @?= (w, [w])
          )
          ["ˈfoʊnətɪk", "hyphenationʃ", "ʃhyphenation", "lime-treeʃ", "tʃ", "ʰ"],
      testCase "root ADR 0601 I2: a soft hyphen inside an IPA word is no break" $
        boxTexts (compose enUS "ˈfoʊ\xADnə\xADtɪk") @?= ["ˈfoʊnətɪk"],
      testCase "root ADR 0601 I2: a Latin word beside an IPA word is still hyphenated" $
        boxTexts (compose enUS "hyphenation ʃ") @?= ["hy", "phen", "ation", "ʃ"],
      testCase "root ADR 0601 I2: an IPA word that just fits stays on the line, not hyphenated" $
        -- "ab" (1 em), a space (1/4 em) and ˈfoʊnətɪk (9 half-ems): 5.75 em in 6 em
        linesOf 12 "ab ˈfoʊnətɪk" @?= [["ab", "ˈfoʊnətɪk"]],
      testCase "root ADR 0601 I2: an IPA word over the line by a quarter em goes to the next line whole" $
        linesOf 11 "ab ˈfoʊnətɪk" @?= [["ab"], ["ˈfoʊnətɪk"]],
      testCase "root ADR 0601 I4: the space between Japanese and a Phonetic character is that between Japanese and Latin" $
        mapM_
          (\(ipa, latin) -> (ipa, glues (compose enUS ipa)) @?= (ipa, glues (compose enUS latin)))
          [("発音ʃを", "発音sを"), ("ʃを", "sを"), ("発音ʃ", "発音s"), ("「ʰ」", "「s」"), ("漢ˈfoʊnətɪk漢", "漢sfoanatak漢")],
      testCase "root ADR 0601 I4: no space between a Latin and a Phonetic character" $
        [g | g@Glue {} <- body (compose enUS "aʃb")] @?= []
    ]
  where
    glues its = [(itemKind g, itemWidth g, itemStretch g, itemShrink g) | g@Glue {} <- its]
