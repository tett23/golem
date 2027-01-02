-- | Swift, by The Swift Programming Language.
module SwiftSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Swift"
    [ gives Swift "Whitespace and Comments: a block nests" "/* a /* b */ c */ let // d" [(Comment, "/* a /* b */ c */"), (Keyword, "let"), (Comment, "// d")],
      gives Swift "Whitespace and Comments: an open block goes to the end" "let /* a\nb" [(Keyword, "let"), (Comment, "/* a"), (Comment, "b")],
      gives Swift "Keywords: a function and its types" "public func f(x: Int) async throws -> String { return nil }" [(Keyword, "public"), (Keyword, "func"), (Function, "f"), (DataType, "Int"), (Keyword, "async"), (Keyword, "throws"), (Operator, "->"), (DataType, "String"), (ControlFlow, "return"), (Constant, "nil")],
      gives Swift "Keywords: the control flow" "switch n { case 1: break\ndefault: x }" [(ControlFlow, "switch"), (ControlFlow, "case"), (DecVal, "1"), (ControlFlow, "break"), (ControlFlow, "default")],
      plain Swift "Identifiers: backticks, labels and members may be reserved words" "`class`(for: x.default, in: y)" ["class", "for", "default", "in"],
      gives Swift "Keywords in a context" "final class A { lazy var b: Int { get set } }" [(Keyword, "final"), (Keyword, "class"), (Keyword, "lazy"), (Keyword, "var"), (Keyword, "get"), (Keyword, "set")],
      plain Swift "Keywords out of their context" "get = some + final" ["get", "some", "final"],
      gives Swift "Integer Literals and Floating-Point Literals" "1_000 0xFF 0o17 0b11 1.25e-2 2e3 0x1.8p3" [(DecVal, "1_000"), (BaseN, "0xFF"), (BaseN, "0o17"), (BaseN, "0b11"), (Float', "1.25e-2"), (Float', "2e3"), (Float', "0x1.8p3")],
      gives Swift "Integer Literals: a range is no float" "0..<9" [(DecVal, "0"), (Operator, "..<"), (DecVal, "9")],
      gives Swift "String Literals: escapes and interpolation" "\"a\\n\\u{41}\\(b + (c) + \"d\")e\"" [(String', "\"a"), (SpecialChar, "\\n\\u{41}\\("), (Operator, "+"), (Operator, "("), (String', "\"d\""), (SpecialChar, ")"), (String', "e\"")],
      gives Swift "String Literals: many lines" "let a = \"\"\"\n b \"c\"\n \"\"\"\nvar" [(Keyword, "let"), (String', "\"\"\""), (String', " b \"c\""), (String', " \"\"\""), (Keyword, "var")],
      gives Swift "String Literals: extended delimiters" "#\"a \\n \\#n \"b\" \\#(c)\"# ##\"d\"#e\"##" [(VerbatimString, "#\"a \\n "), (SpecialChar, "\\#n"), (VerbatimString, " \"b\" "), (SpecialChar, "\\#("), (SpecialChar, ")"), (VerbatimString, "\"#"), (VerbatimString, "##\"d\"#e\"##")],
      gives Swift "String Literals: six number signs" "######\"a\"#####b\\######n\"###### let ######/a/#/######" [(VerbatimString, "######\"a\"#####b"), (SpecialChar, "\\######n"), (VerbatimString, "\"######"), (Keyword, "let"), (SpecialString, "######/a/#/######")],
      plain Swift "Identifiers: letters outside ASCII" "let 値1 = é" ["値1", "é"],
      gives Swift "String Literals: an open string and an open interpolation end with the line" "\"a\\(b\nlet \"c\nvar" [(String', "\"a"), (SpecialChar, "\\("), (Keyword, "let"), (String', "\"c"), (Keyword, "var")],
      gives Swift "Regular Expression Literals" "let r = /a[b\\/]+/\nlet s = #/a/b/#" [(Keyword, "let"), (SpecialString, "/a[b\\/]+/"), (Keyword, "let"), (SpecialString, "#/a/b/#")],
      gives Swift "Operators: a division is no regular expression" "x = a / b / c; y = (d)/2/e" [(Operator, "="), (Operator, "/"), (Operator, "/"), (Operator, ")/"), (DecVal, "2"), (Operator, "/")],
      gives Swift "Attributes, macros and compiler control" "@objc\n#if os(iOS)\n#warning(\"a\")\nf(#selector(g), #file)" [(Attribute, "@objc"), (Preprocessor, "#if"), (Preprocessor, "#warning"), (String', "\"a\""), (Keyword, "#selector"), (BuiltIn, "#file")],
      gives Swift "Import Declaration and closures" "import struct A.B\nx.map { $0 }" [(Keyword, "import"), (Keyword, "struct"), (Import, "A.B"), (Variable, "$0")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["\"\\(", "/*", "(", "{", "#\"\\#(", "/a"]
