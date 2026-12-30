-- | The lexical syntax of TOML 1.1.0.
module TomlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Toml"
    [ gives Toml "Comment" "a = 1 # one = 1" [(DataType, "a"), (Operator, "="), (DecVal, "1"), (Comment, "# one = 1")],
      gives Toml "Keys" "bare-key_1 = 1\n1234 = 2\n\"q k\" = 3\na . 'b'.c = 4" [(DataType, "bare-key_1"), (DataType, "1234"), (DecVal, "2"), (DataType, "\"q k\""), (DataType, "a . 'b'.c")],
      plain Toml "Keys: a word without = is not a key" "abc\n= 1" ["abc"],
      gives Toml "String: basic, escapes" "a = \"x\\n\\u00E9\\\"y\"" [(String', "\"x"), (SpecialChar, "\\n\\u00E9\\\""), (String', "y\"")],
      gives Toml "String: reserved escapes are errors" "a = \"\\q\"" [(String', "\""), (Error', "\\q"), (String', "\"")],
      gives Toml "String: an open string ends with its line" "a = \"x\nb = 1" [(String', "\"x"), (DataType, "b"), (DecVal, "1")],
      gives Toml "String: multi-line basic" "a = \"\"\"x \"y\"\nz\"\"\"\"\nb = 1" [(String', "\"\"\"x \"y\""), (String', "z\"\"\"\""), (DataType, "b")],
      gives Toml "String: literal" "a = 'C:\\x' # c" [(VerbatimString, "'C:\\x'"), (Comment, "# c")],
      gives Toml "String: multi-line literal" "a = '''x'\ny'''\nb = 1" [(VerbatimString, "'''x'"), (VerbatimString, "y'''"), (DataType, "b")],
      gives Toml "String: an open multi-line string runs to the end" "a = \"\"\"x\nb = 1" [(String', "\"\"\"x"), (String', "b = 1")],
      gives Toml "Integer" "a = [+1_000, -17, 0xDEAD_beef, 0o755, 0b11]" [(DecVal, "+1_000"), (DecVal, "-17"), (BaseN, "0xDEAD_beef"), (BaseN, "0o755"), (BaseN, "0b11")],
      gives Toml "Float" "a = [-0.01, 5e+22, 6.6e-34, inf, -nan]" [(Float', "-0.01"), (Float', "5e+22"), (Float', "6.6e-34"), (Float', "inf"), (Float', "-nan")],
      gives Toml "Boolean" "a = true\nb = false" [(Constant, "true"), (Constant, "false")],
      plain Toml "Boolean, Float: whole words" "a = trueish\nb = info" ["trueish", "info"],
      gives Toml "Date-time" "a = 1979-05-27T07:32:00.5-07:00\nb = 1979-05-27 07:32Z\nc = 1979-05-27\nd = 07:32:00.5" [(BaseN, "1979-05-27T07:32:00.5-07:00"), (BaseN, "1979-05-27 07:32Z"), (BaseN, "1979-05-27"), (BaseN, "07:32:00.5")],
      gives Toml "Array: an array on a line of its own is not a table" "a = [\n  [\"x\"]\n]\n[t]" [(DataType, "a"), (String', "\"x\""), (Keyword, "[t]")],
      gives Toml "Table" "[a.\"b c\"] # c\nx = 1" [(Keyword, "[a.\"b c\"]"), (Comment, "# c"), (DataType, "x")],
      gives Toml "Array of Tables" "[[ a ]]\nx = 1" [(Keyword, "[[ a ]]"), (DataType, "x")],
      gives Toml "Inline Table" "a = { x = 1, y.z = 'w' }" [(DataType, "a"), (DataType, "x"), (DataType, "y.z"), (VerbatimString, "'w'")],
      gives Toml "omissions" "[t]\n...\na = ...\nb = 2" [(Keyword, "[t]"), (DataType, "a"), (DataType, "b"), (DecVal, "2")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["[", "a=[", "{a=", "\"\"\"", "'''", "a.", "1."]
