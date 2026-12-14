{- | [quotes] of style.toml (root ADR 0631): the default quotation marks
of each primary language, an array of strings of two graphemes; anything
else is G03164. Keys that are equal in lower case are G03165 at each key
after the first (root ADR 0634).
-}
module QuotesSpec (tests) where

import Data.Either (isLeft)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Style (..))
import Golem.Syntax
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

codesOf :: Text -> [Text]
codesOf src = case parseStyle (FileId 0) src of
  Left ds -> [c <> if diagSeverity d == Error then "" else " (not an error)" | d <- ds, let DiagnosticCode c = diagCode d]
  Right _ -> []

-- | The offset and the message of each G03165 of a style.toml.
caseClashes :: Text -> [(Int, Text)]
caseClashes src = case parseStyle (FileId 0) src of
  Left ds -> [(spanStart (diagSpan d), diagMessage d) | d <- ds, diagCode d == DiagnosticCode "G03165"]
  Right _ -> []

-- | [quotes] with a line @key = ["<>"]@ for each key, in order.
quotesWith :: [Text] -> Text
quotesWith keys = "[quotes]\n" <> T.concat [k <> " = [\"<>\"]\n" | k <- keys]

-- | The offset of the line of a key in a style.toml.
keyAt :: Text -> Text -> Int
keyAt key src = T.length (fst (T.breakOn ("\n" <> key <> " =") src)) + 1

-- | The G03165 of a later key that differs from the first only in case.
clash :: Text -> Text -> Text -> (Int, Text)
clash src later first = (keyAt later src, "[quotes] のキーが大文字と小文字だけ違います: " <> later <> " と " <> first)

quotesOf :: Text -> Either [Diagnostic] (Map.Map Text [Text])
quotesOf = fmap stQuotes . parseStyle (FileId 0)

tests :: TestTree
tests =
  testGroup
    "[quotes] (root ADR 0631)"
    [ testCase "root ADR 0631 I1: [quotes] gives the marks of each language in order" $
        quotesOf "[quotes]\nja = [\"「」\", \"『』\"]\nfr = [\"«»\", \"“”\"]\n"
          @?= Right (Map.fromList [("ja", ["「」", "『』"]), ("fr", ["«»", "“”"])]),
      testCase "root ADR 0631 I1: without [quotes] there is no entry" $
        quotesOf "" @?= Right Map.empty,
      testCase "root ADR 0631 I1: a grapheme of more than one character is one mark" $
        quotesOf "[quotes]\nen = [\"❤️❤️\"]\n" @?= Right (Map.fromList [("en", ["❤️❤️"])]),
      testCase "root ADR 0631 I5: an empty array is G03164" $
        codesOf "[quotes]\nja = []\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: a value that is no array is G03164" $
        codesOf "[quotes]\nja = \"「」\"\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: an array of a value that is no string is G03164" $
        codesOf "[quotes]\nja = [1]\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: a string of one grapheme is G03164" $
        codesOf "[quotes]\nja = [\"「\"]\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: a string of three graphemes is G03164" $
        codesOf "[quotes]\nja = [\"「」」\"]\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: a key that is no language tag is G03164" $
        codesOf "[quotes]\n\"x_y\" = [\"«»\"]\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: a key with subtags is no primary language tag, G03164" $
        codesOf "[quotes]\nja-JP = [\"「」\"]\n" @?= ["G03164"],
      testCase "root ADR 0631 I5: [quotes] that is no table is G03164" $
        codesOf "quotes = 1\n" @?= ["G03164"],
      testCase "root ADR 0634 I1: an empty [quotes] has no G03165" $
        caseClashes "[quotes]\n" @?= [],
      testCase "root ADR 0634 I1: only ja has no G03165" $
        caseClashes (quotesWith ["ja"]) @?= [],
      testCase "root ADR 0634 I1: ja and fr have no G03165" $
        caseClashes (quotesWith ["ja", "fr"]) @?= [],
      testCase "root ADR 0634 I2, I3: ja then JA is one G03165 at JA, and style.toml is not read" $ do
        let src = quotesWith ["ja", "JA"]
        caseClashes src @?= [clash src "JA" "ja"]
        codesOf src @?= ["G03165"]
        isLeft (quotesOf src) @? "style.toml is read",
      testCase "root ADR 0634 I2, I3: JA then ja is one G03165 at ja" $ do
        let src = quotesWith ["JA", "ja"]
        caseClashes src @?= [clash src "ja" "JA"]
        codesOf src @?= ["G03165"],
      testCase "root ADR 0634 I2, I3: ja, Ja and JA are two G03165, at Ja and JA" $ do
        let src = quotesWith ["ja", "Ja", "JA"]
        caseClashes src @?= [clash src "Ja" "ja", clash src "JA" "ja"]
        codesOf src @?= ["G03165", "G03165"],
      testCase "root ADR 0634 I3: G03165 comes with the other errors of style.toml, in the order of their places" $
        codesOf "[quotes]\nJA = []\nja = [\"<>\"]\n" @?= ["G03164", "G03165"],
      testCase "root ADR 0634 I1: ja-JP and JA are G03164 and no G03165" $
        codesOf (quotesWith ["ja-JP", "JA"]) @?= ["G03164"],
      testProperty "root ADR 0634 I1, I2: the cases of ja in any order, with other keys" propCaseClashes
    ]

{- | Some of the four cases of ja in any order, mixed with some other keys:
no G03165 for fewer than two, else one at each case after the first,
naming the first.
-}
propCaseClashes :: Property
propCaseClashes = property $ do
  cases <- forAll (Gen.subsequence ["ja", "jA", "Ja", "JA"] >>= Gen.shuffle)
  others <- forAll (Gen.subsequence ["fr", "en", "de"])
  keys <- forAll (Gen.shuffle (cases <> others))
  let src = quotesWith keys
      ordered = filter (`elem` cases) keys
      expected = case ordered of
        first : rest -> [clash src k first | k <- rest]
        [] -> []
  caseClashes src === expected
