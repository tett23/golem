module SourceSettingsSpec (tests) where

import Data.List (nub)
import Data.Text (Text)
import Golem.Parser.SourceSettings
import Test.Tasty
import Test.Tasty.HUnit

-- | The separator a value of paragraph-separator gives, or the error.
separator :: Text -> Either Text ParagraphSeparator
separator v = case lookup "paragraph-separator" sourceKeys of
  Nothing -> Left "no key"
  Just f -> (\g -> ssParagraphSeparator (g (SourceSettings LineSeparated))) <$> f v

isLeft :: Either a b -> Bool
isLeft = either (const True) (const False)

tests :: TestTree
tests =
  testGroup
    "source settings (docs/adr ADR 0013)"
    [ testCase "the default separates paragraphs by a newline (docs/adr/0193)" $
        ssParagraphSeparator defaultSourceSettings @?= LineSeparated,
      testCase "paragraph-separator takes line and blank-line" $ do
        separator "line" @?= Right LineSeparated
        separator "blank-line" @?= Right BlankLineSeparated
        ssParagraphSeparator . ($ defaultSourceSettings) <$> maybe (Left "no key") ($ "line") (lookup "paragraph-separator" sourceKeys) @?= Right LineSeparated,
      testCase "root ADR 0547 I2: the keys of manifest.toml are the last names of its keys, tables and their keys among them" $ do
        mapM_ (\k -> assertBool (show k) (k `elem` manifestKeys)) ["metadata", "title", "chapters", "targets", "pdf", "isbn", "pdfa", "silence-notices", "requires", "page-numbering", "start", "vars"]
        mapM_ (\(k, _) -> assertBool (show k) (k `elem` manifestKeys)) sourceKeys
        assertBool "a key written twice" (length manifestKeys == length (nub manifestKeys))
        assertBool "paragraph-separater" ("paragraph-separater" `notElem` manifestKeys),
      testCase "other values are errors" $ do
        assertBool "Line" (isLeft (separator "Line"))
        assertBool "lines" (isLeft (separator "lines"))
    ]
