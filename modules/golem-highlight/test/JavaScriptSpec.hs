-- | JavaScript: ECMA-262 (the draft of tc39.es/ecma262, clause 12) and the JSX specification (facebook/jsx).
module JavaScriptSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "JavaScript"
    [ is "12.4 Comments" "a // one\n/* two\nthree */ b" [(Comment, "// one"), (Comment, "/* two"), (Comment, "three */")],
      none "12.4 Comments: the code after them" "a // one\n/* two */ b" ["b", "a"],
      is "12.4 Comments: not closed" "x /* y\nz" [(Comment, "/* y"), (Comment, "z")],
      is
        "JSDoc: block tags in a documentation comment"
        "/** Adds.\n * @param {Array<number>} xs the terms\n * mail a@b */"
        [(Comment, "/** Adds."), (Annotation, "@param"), (CommentVar, "{Array<number>}"), (Comment, " xs the terms"), (Comment, " * mail a@b */")],
      is "12.5 Hashbang Comments" "#!/usr/bin/env node\nlet x" [(Comment, "#!/usr/bin/env node"), (Keyword, "let")],
      is
        "12.7.2 Keywords and Reserved Words"
        "class A extends B {}\nif (a) return b\nimport c from 'd'"
        [(Keyword, "class"), (Keyword, "extends"), (ControlFlow, "if"), (ControlFlow, "return"), (Import, "import"), (Import, "from"), (String', "'d'")],
      none "12.7.2 Keywords and Reserved Words: longer names" "iffy(1); newer; $class; in_" ["newer", "class", "in_"],
      none "12.7.2 Keywords and Reserved Words: contextual words as names" "let of = 1; async = of; get = set" ["of", "async", "get", "set"],
      is
        "12.7.2 Keywords and Reserved Words: contextual words"
        "for (const x of xs) {}\nasync () => 1\nclass A { get b() {} static c = 1 }"
        [(Keyword, "const"), (Keyword, "of"), (Keyword, "async"), (Keyword, "get"), (Function, "b"), (Keyword, "static")],
      is "12.9.1, 12.9.2 Null and Boolean Literals" "[null, true, false]" [(Constant, "null"), (Constant, "true"), (Constant, "false")],
      is "19 The Global Object" "new Map(); Math.max(undefined)" [(BuiltIn, "Map"), (BuiltIn, "Math"), (Function, "max"), (Constant, "undefined")],
      is
        "12.9.3 Numeric Literals"
        "[1, 1_000, 10n, 1.5, .5, 1e-3, 0xFF, 0b10, 0o17, 017, 089]"
        [ (DecVal, "1"),
          (DecVal, "1_000"),
          (DecVal, "10n"),
          (Float', "1.5"),
          (Float', ".5"),
          (Float', "1e-3"),
          (BaseN, "0xFF"),
          (BaseN, "0b10"),
          (BaseN, "0o17"),
          (BaseN, "017"),
          (DecVal, "089")
        ],
      is
        "12.9.4 String Literals"
        "f('a\\n\\u{1F600}', \"it's \\x41\")"
        [(String', "'a"), (SpecialChar, "\\n\\u{1F600}"), (String', "'"), (String', "\"it's "), (SpecialChar, "\\x41"), (String', "\"")],
      is "12.9.4 String Literals: a line continuation" "'a\\\nb'" [(String', "'a"), (SpecialChar, "\\"), (String', "b'")],
      is "12.9.4 String Literals: not closed" "x = 'abc\nlet y" [(String', "'abc"), (Keyword, "let")],
      is
        "12.9.5 Regular Expression Literals"
        "x = /a[/\\]]\\d/gi; y = a / b / 2"
        [(SpecialString, "/a[/"), (SpecialChar, "\\]"), (SpecialString, "]"), (SpecialChar, "\\d"), (SpecialString, "/gi"), (Operator, "/"), (Operator, "/"), (DecVal, "2")],
      is "12.9.5 Regular Expression Literals: a division after an operand" "f(x) / 2 / g; a[0] / b /* c */" [(Operator, "/"), (DecVal, "2"), (Operator, "/"), (Operator, "/"), (Comment, "/* c */")],
      is
        "12.9.6 Template Literal Lexical Components"
        "`a${b + `c${1}`}d\\n\ne`; 2"
        [ (VerbatimString, "`a"),
          (SpecialChar, "${"),
          (Operator, "+"),
          (VerbatimString, "`c"),
          (SpecialChar, "${"),
          (DecVal, "1"),
          (SpecialChar, "}"),
          (VerbatimString, "`"),
          (SpecialChar, "}"),
          (VerbatimString, "d"),
          (SpecialChar, "\\n"),
          (VerbatimString, "e`"),
          (DecVal, "2")
        ],
      is "12.9.6 Template Literal Lexical Components: braces in a substitution" "`${ {a: {}} }b`" [(SpecialChar, "${"), (SpecialChar, "}"), (VerbatimString, "b`")],
      is "12.9.6 Template Literal Lexical Components: not closed" "`a ${b" [(VerbatimString, "`a "), (SpecialChar, "${")],
      is "13.3 Left-Hand-Side Expressions" "a.b.c(d)?.e; this.if" [(Attribute, "b"), (Function, "c"), (Operator, "?."), (Attribute, "e"), (Keyword, "this"), (Attribute, "if")],
      is "13.2.5 Object Initializer" "x = { a: 1, b : 2, c() {} }" [(DataType, "a"), (DataType, "b"), (Function, "c")],
      is
        "JSX 1.2 JSX Elements, 1.3 JSX Attributes, 1.5 JSX Strings"
        "x = <div className=\"a&lt;\" on={() => 1}>it's &amp; {y}<Foo.Bar/></div>;\nlet z"
        [ (Keyword, "<div"),
          (Other, "className"),
          (Operator, "="),
          (String', "\"a"),
          (DecVal, "&lt;"),
          (String', "\""),
          (Other, "on"),
          (Variable, "{"),
          (DecVal, "1"),
          (Variable, "}"),
          (Keyword, ">"),
          (DecVal, "&amp;"),
          (Variable, "{"),
          (Variable, "}"),
          (Function, "<Foo.Bar/>"),
          (Keyword, "</div>"),
          (Operator, ";"),
          (Keyword, "let")
        ],
      is "JSX 1.2 JSX Elements: fragments" "x = <><a/></>; 1" [(Keyword, "<><a/></>"), (DecVal, "1")],
      is "JSX 1.1 Modified Productions: only where an expression starts" "a <b; c </d/.e" [(Operator, "<"), (Operator, "<"), (SpecialString, "/d/")],
      is "omitted code" "...\nlet x = 1;\n...\nreturn x" [(Keyword, "let"), (DecVal, "1"), (ControlFlow, "return")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives JavaScript
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain JavaScript

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["`${", "(", "{", "<a>", "<a b={", "/\\/[", "/** @a {"]
