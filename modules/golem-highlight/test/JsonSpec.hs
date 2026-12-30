-- | JSON: RFC 8259, and the comments of JSONC (jsonc.org).
module JsonSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Json"
    [ is
        "2 JSON Grammar: structural characters"
        "{\"a\": [1, 2]}"
        [(Function, "{"), (DataType, "\"a\""), (Function, ":"), (Other, "["), (DecVal, "1"), (Other, ","), (DecVal, "2"), (Other, "]"), (Function, "}")],
      is "3 Values" "[true, false, null]" [(Constant, "true"), (Constant, "false"), (Constant, "null")],
      none "3 Values: longer names" "[trues, nullable]" ["true", "null"],
      is "4 Objects" "{\"k\" : \"v\", \"l\": {}}" [(DataType, "\"k\""), (String', "\"v\""), (DataType, "\"l\"")],
      is "6 Numbers" "[0, -12, 1.5, -2e+3, 4E5]" [(DecVal, "0"), (DecVal, "-12"), (Float', "1.5"), (Float', "-2e+3"), (Float', "4E5")],
      is "7 Strings" "[\"a\\n\\u00e9\\\"b\"]" [(String', "\"a"), (SpecialChar, "\\n\\u00e9\\\""), (String', "b\"")],
      is "7 Strings: not closed" "{\"a\": \"b\n\"c\": 1}" [(DataType, "\"a\""), (String', "\"b"), (DataType, "\"c\""), (DecVal, "1")],
      is "JSONC: Comments" "{ // one\n/* two\n*/ \"a\": 1 }" [(Comment, "// one"), (Comment, "/* two"), (Comment, "*/"), (DataType, "\"a\"")],
      is "omitted code" "{\n  ...\n  \"a\": 1,\n  ...\n" [(DataType, "\"a\""), (DecVal, "1")],
      none "omitted code: no kind" "{ ... }" ["..."]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Json
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Json

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["[", "{", "{\"a\":[", "/*"]
