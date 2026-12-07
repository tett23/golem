{- | A string set as one unit (root ADR 0602): one box from outside, of
the class of an ideograph or of a Latin word, with no break, hyphen nor
aki inside it; turned as a whole in vertical text, or upright by the rules
of vertical text; an element of its reading when it has one.
-}
module UnitSpec (unitTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (fs, sp, sp0)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Length (zwToSp)
import Test.Tasty
import Test.Tasty.HUnit

-- | A unit of a class, sideways, with a reading or none.
unit :: IR.UnitClass -> IR.UnitVertical -> Maybe Text -> Text -> IR.Inline
unit cls v alt = IR.InlineUnit sp (IR.UnitAttrs Nothing cls v alt)

kaomoji :: Text
kaomoji = "(´・ω・`)"

items :: ComposeEnv -> [IR.Inline] -> [Item]
items env = fst . composeInlines env

boxTexts :: [Item] -> [Text]
boxTexts its = [bcText c | Box _ c <- its]

-- | The lines of a paragraph broken at a width of a number of ems.
linesAt :: Rational -> [IR.Inline] -> [[Text]]
linesAt ems is =
  let its = items (defaultComposeEnv fs) is
   in map (boxTexts . lineItems) (brLines (breakParagraph defaultParams (const (zwToSp fs ems)) its))

unitTests :: TestTree
unitTests =
  testGroup
    "root ADR 0602: units"
    [ testCase "root ADR 0602 I1: a unit is one box, with no break, hyphen nor glue inside it" $ do
        let its = items (defaultComposeEnv fs) [sp0 "あい", unit IR.UnitIdeograph IR.UnitSideways Nothing kaomoji, sp0 "う"]
        boxTexts its @?= ["あ", "い", kaomoji, "う"]
        [boxKind c | Box _ c <- its, bcText c == kaomoji] @?= [KindUnitIdeograph],
      testCase "root ADR 0602 I1: a western unit has no hyphen and no break inside it" $ do
        let its = items (defaultComposeEnv fs) [unit IR.UnitWestern IR.UnitSideways Nothing "well-known-face"]
        boxTexts its @?= ["well-known-face"]
        -- the unit is the first item: no break, hyphen or glue before or inside it, only the end of the paragraph after it
        take 1 [bcText c | Box _ c <- take 1 its] @?= ["well-known-face"]
        [() | Penalty _ _ h <- its, h /= NoHyphen] @?= [],
      testCase "root ADR 0602 I1: the line breaks before a unit that does not fit, not inside it" $
        -- four ideographs of 1 em and a unit of five Latin characters of 1/2 em: 6.5 ems in a line of 6
        linesAt 6 [sp0 "ああああ", unit IR.UnitIdeograph IR.UnitSideways Nothing "(^_^)"] @?= [["あ", "あ", "あ", "あ"], ["(^_^)"]],
      testCase "root ADR 0602 I1: a unit longer than the line at its start stays whole on one line" $
        linesAt 2 [sp0 "あ", unit IR.UnitIdeograph IR.UnitSideways Nothing "(^_^)", sp0 "い"] @?= [["あ"], ["(^_^)"], ["い"]],
      testCase "root ADR 0602 I1: an ideograph unit takes no aki beside a Japanese character, a western one the aki between Japanese and Latin" $ do
        let kinds cls = [k | Glue {itemKind = k} <- items (defaultComposeEnv fs) [sp0 "あ", unit cls IR.UnitSideways Nothing "(^_^)", sp0 "い"]]
        filter (== JapaneseWesternGlue) (kinds IR.UnitIdeograph) @?= []
        filter (== JapaneseWesternGlue) (kinds IR.UnitWestern) @?= [JapaneseWesternGlue, JapaneseWesternGlue],
      testCase "root ADR 0602 I1: a western unit right after a Latin word does not break from it" $ do
        let its = items (defaultComposeEnv fs) [sp0 "ab", unit IR.UnitWestern IR.UnitSideways Nothing "(^_^)"]
        boxTexts its @?= ["ab", "(^_^)"]
        [() | Penalty _ p _ <- takeWhile (not . isUnitBox) its, p < infPenalty] @?= [],
      testCase "root ADR 0602 I3: in vertical text a sideways unit is one box as wide as its horizontal run" $ do
        let env = (defaultComposeEnv fs) {ceVertical = True, ceUnitAdvance = \upright _ t -> if upright then 7 else fromIntegral (T.length t)}
            its = items env [unit IR.UnitIdeograph IR.UnitSideways Nothing "(^_^)"]
        [(w, boxKind c) | Box w c <- its] @?= [(zwToSp fs 5, KindUnitIdeograph)]
        assertBool "turned as one run" (and [isSidewaysUnit True c | Box _ c <- its]),
      testCase "root ADR 0602 I3: in vertical text an upright unit is one box measured by the rules of vertical text" $ do
        let env = (defaultComposeEnv fs) {ceVertical = True, ceUnitAdvance = \upright _ t -> if upright then 7 else fromIntegral (T.length t)}
            its = items env [unit IR.UnitWestern IR.UnitUpright Nothing "(^_^)"]
        [(w, boxKind c) | Box w c <- its] @?= [(zwToSp fs 7, KindUnitUprightWestern)]
        assertBool "not turned as one run" (not (or [isSidewaysUnit True c | Box _ c <- its])),
      testCase "root ADR 0602 I3: in horizontal text upright is a horizontal unit" $ do
        let its = items (defaultComposeEnv fs) [unit IR.UnitIdeograph IR.UnitUpright Nothing "(^_^)"]
        [boxKind c | Box _ c <- its] @?= [KindUnitIdeograph],
      testCase "root ADR 0602 I9: a unit with a reading is an element of its reading, one without is not" $ do
        let structure is = inlineStructure (defaultComposeEnv fs) is
            alts ns = [a | NodeElem (RoleAlt a) _ <- ns]
        alts (structure [sp0 "あ", unit IR.UnitIdeograph IR.UnitSideways (Just "喜ぶ顔") "ヽ(°∀°)ノ"]) @?= ["喜ぶ顔"]
        alts (structure [sp0 "あ", unit IR.UnitIdeograph IR.UnitSideways Nothing "(^_^)"]) @?= []
    ]
  where
    isUnitBox = \case
      Box _ c -> isUnitKind (boxKind c)
      _ -> False
