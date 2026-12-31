-- | The lexical elements of The Go Programming Language Specification.
module GoSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Go"
    [ gives Go "Comments" "a // b\n/* c\n/* d */ var" [(Comment, "// b"), (Comment, "/* c"), (Comment, "/* d */"), (Keyword, "var")],
      gives Go "Comments: an open comment runs to the end" "/* a\nvar" [(Comment, "/* a"), (Comment, "var")],
      gives Go "Keywords" "package p\nfunc f() { for i := range c { return } }" [(Keyword, "package"), (Keyword, "func"), (ControlFlow, "for"), (Operator, ":="), (Keyword, "range"), (ControlFlow, "return")],
      plain Go "Keywords: whole words" "iff format 変数 _func" ["iff", "format", "変数", "_func"],
      gives Go "Integer literals" "42 4_2 0600 0o17 0xBad_Face 0b11" [(DecVal, "42"), (DecVal, "4_2"), (BaseN, "0600"), (BaseN, "0o17"), (BaseN, "0xBad_Face"), (BaseN, "0b11")],
      gives Go "Floating-point literals" "0. 72.40 .25 1e+0 0x1p-2" [(Float', "0."), (Float', "72.40"), (Float', ".25"), (Float', "1e+0"), (Float', "0x1p-2")],
      gives Go "Imaginary literals" "3i 1.5i 0xabci" [(DecVal, "3i"), (Float', "1.5i"), (BaseN, "0xabci")],
      gives Go "Rune literals" "'a' '\\u12e4' '\\''" [(Char', "'a'"), (Char', "'"), (SpecialChar, "\\u12e4"), (Char', "'"), (Char', "'"), (SpecialChar, "\\'"), (Char', "'")],
      gives Go "String literals: interpreted" "\"a\\x41\\\"b\" + \"c\nvar" [(String', "\"a"), (SpecialChar, "\\x41\\\""), (String', "b\""), (Operator, "+"), (String', "\"c"), (Keyword, "var")],
      gives Go "String literals: raw" "`a\\n\nb` + `json:\"x\"`" [(VerbatimString, "`a\\n"), (VerbatimString, "b`"), (Operator, "+"), (VerbatimString, "`json:\"x\"`")],
      gives Go "Predeclared identifiers" "var x []string = append(nil, iota, true)" [(DataType, "string"), (Operator, "="), (BuiltIn, "append"), (Constant, "nil"), (Constant, "iota"), (Constant, "true")],
      plain Go "Selectors: names of a package or a value" "f.close(b.len, c.string)" ["close", "len", "string"],
      gives Go "omissions" "func f(xs ...int) {\n\t...\n\tx := `a" [(Keyword, "func"), (Operator, "..."), (DataType, "int"), (Operator, "..."), (Operator, ":="), (VerbatimString, "`a")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["/*", "(", "`", "'", "a.", "\""]
