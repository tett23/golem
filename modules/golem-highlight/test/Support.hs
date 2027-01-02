-- | Checks of the tokens of a language.
module Support (gives, plain, tokensOf) where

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
gives :: Bundled -> TestName -> Text -> [(TokenKind, Text)] -> TestTree
gives language name code expected =
  testCase name (assertBool (unlines ["expected " <> show expected, "within   " <> show actual]) (expected `isSubsequenceOf` actual))
  where
    actual = [(k, t) | line <- tokensOf language code, Token (Just k) t <- line]

-- | None of these texts is in a token with a kind.
plain :: Bundled -> TestName -> Text -> [Text] -> TestTree
plain language name code texts =
  testCase name (assertBool (show actual) (and [not (t `T.isInfixOf` c) | t <- texts, c <- actual]))
  where
    actual = [t | line <- tokensOf language code, Token (Just _) t <- line]

-- | The tokens of a language of golem, whose grammar reads every code (I2).
tokensOf :: Bundled -> Text -> [[Token]]
tokensOf language code = either (error . show) id (tokenize builtIn (Bundled language) code)
