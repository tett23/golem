-- | Initialization files, as the functions of Win32 read them.
module IniSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Ini"
    [ gives Ini "String: a section and its key" "[section]\nkey=string" [(Keyword, "[section]"), (DataType, "key"), (Operator, "="), (String', "string")],
      gives Ini "String: a value in quotation marks" "a='x y'\nb=\"z\"" [(DataType, "a"), (String', "'x y'"), (DataType, "b"), (String', "\"z\"")],
      gives Ini "String: a value holds = and ;" "a=b=c;d" [(DataType, "a"), (Operator, "="), (String', "b=c;d")],
      gives Ini "String: blanks around the key and the value" " my key = my value" [(DataType, "my key"), (Operator, "="), (String', "my value")],
      gives Ini "String: a key without a value" "a=\nb=1" [(DataType, "a"), (Operator, "="), (DataType, "b"), (Operator, "="), (String', "1")],
      gives Ini "Section: a line that starts with a semicolon" "; a=1\nb=2" [(Comment, "; a=1"), (DataType, "b")],
      plain Ini "Section: a semicolon later in a line starts no comment" "x ; y" ["y"],
      plain Ini "String: an open section and a line without =" "[abc\nxyz" ["abc", "xyz"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["[", "a=\"", " "]
