{- | [quotes] of style.toml (root ADR 0631): the default quotation marks
of each primary language, an array of strings of two graphemes; anything
else is G03164.
-}
module QuotesSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Style (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

codesOf :: Text -> [Text]
codesOf src = case parseStyle (FileId 0) src of
  Left ds -> [c <> if diagSeverity d == Error then "" else " (not an error)" | d <- ds, let DiagnosticCode c = diagCode d]
  Right _ -> []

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
        codesOf "quotes = 1\n" @?= ["G03164"]
    ]
