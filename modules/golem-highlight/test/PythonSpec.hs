{- | The tokens of Python, from The Python Language Reference 3.15.
The names of the tests are the sections.
-}
module PythonSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Python"
    [ gives
        Python
        "2.3.1 Keywords"
        "def f(x):\n    return not x"
        [(Keyword, "def"), (ControlFlow, "return"), (Keyword, "not")],
      plain
        Python
        "2.3 Names: names and what only begins with a keyword"
        "def g(iffy, x_in): x.is_ok"
        ["iffy", "x_in", "is_ok"],
      gives
        Python
        "2.3.1 Keywords: import"
        "from a import b as c"
        [(Import, "from"), (Import, "import"), (Import, "as")],
      gives
        Python
        "2.3.1 Keywords: the constants"
        "x = None if True else False"
        [(Operator, "="), (Constant, "None"), (ControlFlow, "if"), (Constant, "True"), (ControlFlow, "else"), (Constant, "False")],
      gives
        Python
        "2.3.2 Soft Keywords: match and case"
        "match x:\n    case [1, _]: pass"
        [(ControlFlow, "match"), (ControlFlow, "case"), (DecVal, "1"), (ControlFlow, "pass")],
      plain
        Python
        "2.3.2 Soft Keywords: as names"
        "match = 1\nmatch.group(1)\ncase, type_ = 2, 3"
        ["match", "case", "type_"],
      gives
        Python
        "2.3.2 Soft Keywords: type and lazy"
        "type A = int\nlazy import x"
        [(Keyword, "type"), (Operator, "="), (BuiltIn, "int"), (Import, "lazy"), (Import, "import")],
      gives
        Python
        "2.3.3 Reserved classes of identifiers"
        "def __init__(self): __name__"
        [(Keyword, "def"), (Function, "__init__"), (Variable, "__name__")],
      gives
        Python
        "2.1.3 Comments"
        "x = 1  # one\n"
        [(DecVal, "1"), (Comment, "# one")],
      gives
        Python
        "2.5 String literals: escapes"
        "x = \"a\\tb\\x41\\q\" + 'c'"
        [(String', "\"a"), (SpecialChar, "\\t"), (String', "b"), (SpecialChar, "\\x41"), (String', "\\q\""), (Operator, "+"), (String', "'c'")],
      gives
        Python
        "2.5: an open string ends with the line"
        "x = \"a\ny = 1"
        [(String', "\"a"), (Operator, "="), (DecVal, "1")],
      gives
        Python
        "2.5.1 Triple-quoted strings"
        "x = \"\"\"a\n\"b\"\n\"\"\" + y"
        [(String', "\"\"\"a"), (String', "\"b\""), (String', "\"\"\""), (Operator, "+")],
      gives
        Python
        "2.5.1 Triple-quoted strings: without the end"
        "x = '''a\nb = 1"
        [(String', "'''a"), (String', "b = 1")],
      gives
        Python
        "2.5.5 Bytes literals"
        "x = b\"\\x00\\u1234\""
        [(String', "b\""), (SpecialChar, "\\x00"), (String', "\\u1234\"")],
      gives
        Python
        "2.5.6 Raw string literals"
        "x = r\"\\d\\\"\" + 1"
        [(VerbatimString, "r\"\\d\\\"\""), (Operator, "+"), (DecVal, "1")],
      gives
        Python
        "2.5.7 f-strings"
        "f\"a {x + 1!r:>{w}} {{b}}\\n\""
        [(SpecialString, "f\"a "), (SpecialChar, "{"), (Operator, "+"), (DecVal, "1"), (SpecialChar, "!r:>{"), (SpecialChar, "}}"), (SpecialString, " "), (SpecialChar, "{{"), (SpecialString, "b"), (SpecialChar, "}}\\n"), (SpecialString, "\"")],
      gives
        Python
        "2.5.7 f-strings: a string within one"
        "f\"{d[\"k\"]}\""
        [(SpecialString, "f\""), (SpecialChar, "{"), (String', "\"k\""), (SpecialChar, "}"), (SpecialString, "\"")],
      gives
        Python
        "2.5.7 f-strings: an open field ends with the line"
        "f\"{x\ny = 1"
        [(SpecialString, "f\""), (SpecialChar, "{"), (Operator, "="), (DecVal, "1")],
      gives
        Python
        "2.5.8 t-strings"
        "t\"a {x}\""
        [(SpecialString, "t\"a "), (SpecialChar, "{"), (SpecialChar, "}"), (SpecialString, "\"")],
      gives
        Python
        "2.6 Numeric literals"
        "x = [1_000, 0x1F, 0o17, 0b11, 1.5e-3, 10., .5, 1e5, 3j]"
        [(DecVal, "1_000"), (BaseN, "0x1F"), (BaseN, "0o17"), (BaseN, "0b11"), (Float', "1.5e-3"), (Float', "10."), (Float', ".5"), (Float', "1e5"), (Float', "3j")],
      plain
        Python
        "2.3 Names: digits within a name"
        "x1 = a2b"
        ["x1", "a2b"],
      gives
        Python
        "2.7 Operators"
        "a := b ** 2 // c @ d -> e"
        [(Operator, ":="), (Operator, "**"), (DecVal, "2"), (Operator, "//"), (Operator, "@"), (Operator, "->")],
      gives
        Python
        "7 Function definitions: a decorator"
        "@a.b(1)\ndef f(): pass"
        [(Attribute, "@a.b"), (DecVal, "1"), (Keyword, "def"), (ControlFlow, "pass")],
      gives
        Python
        "the documentation string of a module, a class and a function"
        "\"\"\"Doc.\"\"\"\nclass A:\n    \"\"\"One\n    two.\"\"\"\n    def f(): # x\n        \"Doc.\"\n        return \"a\""
        [(Documentation, "\"\"\"Doc.\"\"\""), (Keyword, "class"), (Documentation, "\"\"\"One"), (Documentation, "    two.\"\"\""), (Keyword, "def"), (Comment, "# x"), (Documentation, "\"Doc.\""), (ControlFlow, "return"), (String', "\"a\"")],
      gives
        Python
        "Library, Built-in Functions and Exceptions"
        "print(len(x)); raise ValueError"
        [(BuiltIn, "print"), (BuiltIn, "len"), (Operator, ";"), (ControlFlow, "raise"), (BuiltIn, "ValueError")],
      plain
        Python
        "6.3.1 Attribute references: not a built-in"
        "x.print(); x.len"
        ["print", "len"],
      gives
        Python
        "left out code"
        "def f():\n    ...\n\nif x: ..."
        [(Keyword, "def"), (ControlFlow, "if")],
      gives
        Python
        "7.2.2 Annotated assignment statements"
        "x: int = 1\ny: str | None = 2"
        [(BuiltIn, "int"), (Operator, "="), (DecVal, "1"), (BuiltIn, "str"), (Operator, "|"), (Constant, "None"), (Operator, "=")],
      plain
        Python
        "6.3.3 Calls: the name of an argument is not the built-in"
        "f(type=x, max = 1)"
        ["type", "max"],
      gives
        Python
        "6.2.8 yield expressions"
        "yield from x"
        [(ControlFlow, "yield from")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "f\"{", "f'''{", "{"]
