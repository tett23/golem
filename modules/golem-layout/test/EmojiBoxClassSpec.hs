{- | An emoji box (root ADR 0622): a cluster that is an emoji and matches
one of the unicode-fonts rules is one box, and its aki and kinsoku are
those of an ideograph at the same place, whatever its first character.
-}
module EmojiBoxClassSpec (emojiBoxClassTests) where

import Data.Text (Text)
import Fixtures (compose, fs, look0)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (Look (..))
import Golem.Unicode.FontMatch (isEmojiCluster)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

-- | Every emoji cluster set in the font of the unicode-fonts rules.
emojiEnv :: ComposeEnv
emojiEnv = (defaultComposeEnv fs) {ceUnicodeFont = Just (\_ t -> isEmojiCluster t)}

-- | The environment in vertical writing.
vertical :: ComposeEnv -> ComposeEnv
vertical env = env {ceVertical = True, ceCellRatio = 2}

-- | The environment in a span of a Latin language.
inLatin :: ComposeEnv -> ComposeEnv
inLatin env = env {ceLook = look0 {lkLang = Just "en"}}

-- | The items with each box left out: the glue and the penalties, which the aki and the break candidates are made of.
shape :: [Item] -> [Maybe Item]
shape = map $ \case
  Box _ _ -> Nothing
  it -> Just it

-- | The shape of the text with the emoji in it, and of the text with an ideograph in its place.
withEmoji :: ComposeEnv -> Text -> Text -> Text -> ([Maybe Item], [Maybe Item])
withEmoji env left emoji right =
  (shape (compose env (left <> emoji <> right)), shape (compose env (left <> "漢" <> right)))

keycap1, keycapHash, keycapStar, copyright, registered, family, grinning :: Text
keycap1 = "1\xFE0F\x20E3"
keycapHash = "#\xFE0F\x20E3"
keycapStar = "*\xFE0F\x20E3"
copyright = "\xA9\xFE0F"
registered = "\xAE\xFE0F"
family = "\x1F469\x200D\x1F469\x200D\x1F467\x200D\x1F466"
grinning = "\x1F600"

emojiBoxClassTests :: TestTree
emojiBoxClassTests =
  testGroup
    "root ADR 0622: the class of an emoji box"
    [ testCase "root ADR 0622 I1: 外1️⃣外 takes the aki of 外漢外" $
        uncurry (@?=) (withEmoji emojiEnv "外" keycap1 "外"),
      testCase "root ADR 0622 I1: 外1️⃣外 has no aki between Japanese and Latin" $
        [() | Glue {itemKind = JapaneseWesternGlue} <- compose emojiEnv ("外" <> keycap1 <> "外")] @?= [],
      testCase "root ADR 0622 I1: 外😀外 takes the aki of 外漢外" $
        uncurry (@?=) (withEmoji emojiEnv "外" grinning "外"),
      testCase "root ADR 0622 I1: A1️⃣B takes the aki of A漢B" $
        uncurry (@?=) (withEmoji emojiEnv "A" keycap1 "B"),
      testCase "root ADR 0622 I2: the line breaks between A and 1️⃣ as between A and 漢" $ do
        uncurry (@?=) (withEmoji emojiEnv "A" keycap1 "")
        let candidates = [() | Penalty _ p _ <- compose emojiEnv ("A" <> keycap1), p < infPenalty] <> [() | Glue {} <- compose emojiEnv ("A" <> keycap1)]
        assertBool "a break between A and 1️⃣" (not (null candidates)),
      testCase "root ADR 0622 I1, I2: A1️⃣B in a Latin span takes the aki and the breaks of A漢B there" $
        uncurry (@?=) (withEmoji (inLatin emojiEnv) "A" keycap1 "B"),
      testCase "root ADR 0622 I1: vertical 外#️⃣外 takes the aki of 外漢外" $
        uncurry (@?=) (withEmoji (vertical emojiEnv) "外" keycapHash "外"),
      testCase "root ADR 0622 I3: with no unicode-fonts, 外1️⃣外 is set as before, with the aki between Japanese and Latin" $
        length [() | Glue {itemKind = JapaneseWesternGlue} <- compose (defaultComposeEnv fs) ("外" <> keycap1 <> "外")] @?= 2,
      testCase "root ADR 0622 I3: a matched cluster that is not an emoji keeps the class of its character" $ do
        let env = (defaultComposeEnv fs) {ceUnicodeFont = Just (\_ t -> t == "A")}
        compose env "外A外" @?= compose (defaultComposeEnv fs) "外A外",
      testProperty "root ADR 0622 I1, I2: an emoji box takes the aki and the breaks of an ideograph beside any character" $ property $ do
        emoji <- forAll (Gen.element [keycap1, keycapHash, keycapStar, copyright, registered, family, grinning])
        left <- forAll (Gen.element neighbours)
        right <- forAll (Gen.element neighbours)
        env <- forAll (Gen.element [minBound .. maxBound :: Setting])
        let (got, want) = withEmoji (settingEnv env) left emoji right
        got === want
    ]
  where
    neighbours = ["", "漢", "あ", "ア", "A", "word", "1", "「", "」", "、", "。", "・", "(", ")", ","]

-- | The writing directions and spans an emoji box is set in.
data Setting = Horizontal | Vertical | LatinSpan | VerticalLatinSpan
  deriving stock (Bounded, Enum, Eq, Show)

settingEnv :: Setting -> ComposeEnv
settingEnv = \case
  Horizontal -> emojiEnv
  Vertical -> vertical emojiEnv
  LatinSpan -> inLatin emojiEnv
  VerticalLatinSpan -> vertical (inLatin emojiEnv)
