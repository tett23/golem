-- | Checks of the tokens of a language.
module Support (gives, plain) where

import Data.List (isSubsequenceOf)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Highlight
import Test.Tasty (TestName, TestTree)
import Test.Tasty.HUnit (assertBool, testCase)

{- | The code holds these tokens in this order: each is a whole token (the
neighbours of one kind joined) of the kind. Tokens without a kind and tokens
between them need not be listed.
-}
gives :: Language -> TestName -> Text -> [(TokenKind, Text)] -> TestTree
gives language name code expected =
  testCase name (assertBool (unlines ["expected " <> show expected, "within   " <> show actual]) (expected `isSubsequenceOf` actual))
  where
    actual = [(k, t) | line <- tokenize language code, Token (Just k) t <- line]

-- | None of these texts is in a token with a kind.
plain :: Language -> TestName -> Text -> [Text] -> TestTree
plain language name code texts =
  testCase name (assertBool (show actual) (and [not (t `T.isInfixOf` c) | t <- texts, c <- actual]))
  where
    actual = [t | line <- tokenize language code, Token (Just _) t <- line]
