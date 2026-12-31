-- | CSS: CSS Syntax Module Level 3, with Selectors Level 4 and CSS Values Level 4.
module CssSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Css"
    [ is "4.3.2 Consume comments" "a {} /* b\nc */ .d {}" [(Comment, "/* b"), (Comment, "c */"), (Function, ".d")],
      is "4.3.2 Consume comments: not closed" "/* b\nc" [(Comment, "/* b"), (Comment, "c")],
      is
        "4.3.5 Consume a string token"
        "a { content: \"\\201C x\" 'y' }"
        [(String', "\""), (SpecialChar, "\\201C "), (String', "x\""), (String', "'y'")],
      is "4.3.5 Consume a string token: not closed" "a { content: \"x\n color: red }" [(String', "\"x"), (Constant, "red")],
      is
        "4.3.13 Consume a number, 4.3.3 Consume a numeric token"
        "a { margin: 0 -1.5em 10% 1e3 }"
        [(DecVal, "0"), (Float', "-1.5"), (DataType, "em"), (DecVal, "10"), (DataType, "%"), (Float', "1e3")],
      is "4.3.4 Consume an ident-like token: functions and url()" "a { b: url(x/y.png) calc(1px) }" [(Function, "url("), (String', "x/y.png"), (Function, ")"), (Function, "calc("), (DecVal, "1"), (DataType, "px"), (Function, ")")],
      is "4 Tokenization: hash and at-keyword tokens" "@media x { #id { color: #06c } }" [(Import, "@media"), (Preprocessor, "#id"), (Constant, "#06c")],
      is
        "5.5.5 Consume a block's contents: declarations and nested rules"
        ".a { color: red; &:hover { margin: 0 } }"
        [(Function, ".a"), (Keyword, "color"), (Char', ":"), (Constant, "red"), (Operator, ";"), (Operator, "&"), (Information, ":hover"), (Keyword, "margin"), (DecVal, "0")],
      is "5.5.6 Consume a declaration: a value with a string" "a { b: c(\"d\"); e: 1 }" [(Keyword, "b"), (String', "\"d\""), (Keyword, "e")],
      is "5.5.6 Consume a declaration: !important" "a { x: y !important; }" [(Keyword, "x"), (Attribute, "!important"), (Operator, ";")],
      is "5.5.6 Consume a declaration: a fragment" "color: blue;\n...\nmargin: 1px" [(Keyword, "color"), (Constant, "blue"), (Keyword, "margin"), (DecVal, "1")],
      is "Custom Properties 2" "a { --b: 1; c: var(--b) }" [(Variable, "--b"), (DecVal, "1"), (Function, "var("), (Variable, "--b"), (Function, ")")],
      is
        "Selectors 4: type, pseudo and attribute selectors, combinators"
        "a:not(.b) > c::before, [d^=\"e\"] {}"
        [(Information, ":not("), (Function, ".b"), (Information, ")"), (Operator, ">"), (Information, "::before"), (Operator, ","), (Extension, "["), (Operator, "^="), (String', "\"e\""), (Extension, "]")],
      none "Selectors 4: type selectors" "main p { }" ["main", "p"],
      is "Media Queries: conditions" "@media (min-width: 600px) and (a) {}" [(Import, "@media"), (Keyword, "min-width"), (Char', ":"), (DecVal, "600"), (DataType, "px"), (Keyword, "and")],
      is "4.3.7 Consume an escaped code point" ".a\\:b {}" [(Function, ".a\\:b")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Css
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Css

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["a{", "a:b(", "a:", "@a (", "[", "a:not("]
