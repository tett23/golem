{- | The tokens of Yaml, from YAML 1.2.2.
The names of the tests are the sections.
-}
module YamlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Yaml"
    [ gives
        Yaml
        "5.3 Indicator Characters: keys, entries and plain scalars"
        "a:\n  - b c\n  - d: e"
        [(Function, "a"), (Keyword, ":"), (Keyword, "-"), (Attribute, "b c"), (Keyword, "-"), (Function, "d"), (Keyword, ":"), (Attribute, "e")],
      gives
        Yaml
        "6.6 Comments"
        "# one\na: b # two"
        [(Comment, "# one"), (Function, "a"), (Keyword, ":"), (Attribute, "b"), (Comment, "# two")],
      gives
        Yaml
        "7.3.3 Plain Style: # and : within a word"
        "a: http://x:80/#b"
        [(Function, "a"), (Keyword, ":"), (Attribute, "http://x:80/#b")],
      gives
        Yaml
        "6.8 Directives, 9.1.2 Document Markers"
        "%YAML 1.2\n---\na: 1\n..."
        [(Preprocessor, "%YAML 1.2"), (Preprocessor, "---"), (Function, "a"), (Keyword, ":"), (DecVal, "1"), (Preprocessor, "...")],
      gives
        Yaml
        "6.9 Node Properties, 7.1 Alias Nodes"
        "a: &x !!str b\nc: *x"
        [(Function, "a"), (Keyword, ":"), (Other, "&x"), (Other, "!!str"), (Attribute, "b"), (Function, "c"), (Keyword, ":"), (Other, "*x")],
      gives
        Yaml
        "7.3.1 Double-Quoted Style"
        "a: \"b\\tc\\x41 #d\""
        [(String', "\"b"), (SpecialChar, "\\t"), (String', "c"), (SpecialChar, "\\x41"), (String', " #d\"")],
      gives
        Yaml
        "7.3.2 Single-Quoted Style"
        "a: 'it''s'"
        [(String', "'it"), (SpecialChar, "''"), (String', "s'")],
      gives
        Yaml
        "7.4 Flow Collection Styles"
        "a: [b, 1, {c: d}]"
        [(Keyword, ":"), (Keyword, "["), (Attribute, "b"), (Keyword, ","), (DecVal, "1"), (Keyword, ","), (Keyword, "{"), (Function, "c"), (Keyword, ":"), (Attribute, "d"), (Keyword, "}]")],
      gives
        Yaml
        "7.4.2 Flow Mappings: a quoted key with an adjacent value"
        "{\"a\":1, \"b c\": true}"
        [(Keyword, "{"), (Function, "\"a\""), (Keyword, ":"), (DecVal, "1"), (Keyword, ","), (Function, "\"b c\""), (Keyword, ":"), (Constant, "true"), (Keyword, "}")],
      gives
        Yaml
        "8.1.2 Literal Style: the content is a scalar"
        "a:\n  run: |\n    if: x # y\n\n    - z\n  b: 1"
        [(Function, "run"), (Keyword, ":"), (Char', "|"), (Attribute, "if: x # y"), (Attribute, "- z"), (Function, "b"), (Keyword, ":"), (DecVal, "1")],
      gives
        Yaml
        "8.1.1 Block Scalar Headers, 8.1.3 Folded Style"
        "a: >-2 # x\n    b\nc: |+\nd: 1"
        [(Char', ">-2"), (Comment, "# x"), (Attribute, "b"), (Function, "c"), (Keyword, ":"), (Char', "|+"), (Function, "d"), (Keyword, ":"), (DecVal, "1")],
      gives
        Yaml
        "8.1 Block Scalar Styles: in an entry"
        "- |\n  a: b\n- c"
        [(Keyword, "-"), (Char', "|"), (Attribute, "a: b"), (Keyword, "-"), (Attribute, "c")],
      gives
        Yaml
        "8.2.2 Block Mappings: an explicit key"
        "? a b\n: c"
        [(Keyword, "?"), (Function, "a b"), (Keyword, ":"), (Attribute, "c")],
      gives
        Yaml
        "8.2.2 Block Mappings: a key with spaces and a quoted one"
        "a b/c: 1\n\"d: e\": 2"
        [(Function, "a b/c"), (Keyword, ":"), (DecVal, "1"), (Function, "\"d: e\""), (Keyword, ":"), (DecVal, "2")],
      gives
        Yaml
        "10.3.2 Tag Resolution: numbers"
        "[12, -7, 0x1F, 0o17, 1.5, 1e3, -.inf, .nan]"
        [(DecVal, "12"), (DecVal, "-7"), (BaseN, "0x1F"), (BaseN, "0o17"), (Float', "1.5"), (Float', "1e3"), (Float', "-.inf"), (Float', ".nan")],
      gives
        Yaml
        "10.3.2 Tag Resolution: constants"
        "a: true\nb: null\nc: ~\nd: yes\ne: 1.2.3"
        [(Constant, "true"), (Constant, "null"), (Constant, "~"), (Attribute, "yes"), (Attribute, "1.2.3")],
      gives
        Yaml
        "7.3.1: an open string goes on to the end of the code"
        "a: \"b\nc: 1"
        [(String', "\"b"), (String', "c: 1")],
      gives
        Yaml
        "left out code"
        "a:\n  ...\n  b: 1"
        [(Function, "a"), (Keyword, ":"), (Attribute, "..."), (Function, "b"), (Keyword, ":"), (DecVal, "1")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["[", "{", "{a: ", "- ", "- - "]
