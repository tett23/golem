-- | Dart: the documentation of the language on dart.dev, by the names of its pages.
module DartSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Dart"
    [ gives Dart "Keywords: reserved words" "class A extends B with C { const A(this.x) : super(); }" [(Keyword, "class"), (Keyword, "extends"), (Keyword, "with"), (Keyword, "const"), (Keyword, "this"), (Keyword, "super")],
      gives Dart "Keywords: control flow" "if (a) return b; else throw c;\nswitch (d) { case 1 when e: break; }" [(ControlFlow, "if"), (ControlFlow, "return"), (ControlFlow, "else"), (ControlFlow, "throw"), (ControlFlow, "switch"), (ControlFlow, "case"), (ControlFlow, "when"), (ControlFlow, "break")],
      gives Dart "Keywords: built-in identifiers" "abstract class A implements B {\n  static late int n;\n  bool get b => x;\n  Future<void> f() async {}\n  operator ==(o)" [(Keyword, "abstract"), (Keyword, "implements"), (Keyword, "static"), (Keyword, "late"), (Keyword, "get"), (DataType, "Future"), (Keyword, "async"), (Keyword, "operator"), (Operator, "==(")],
      plain Dart "built-in identifiers as names" "show = part + get(set, on: 1); a.hide; type.late" ["show", "part", "get", "set", "on", "hide", "type", "late"],
      plain Dart "a name that begins with a reserved word, and a member" "iffy; doIt(); a.class_; $new; a.is" ["if", "do", "class", "new", "is"],
      gives Dart "directives" "import 'dart:io' show File;\nexport 'a.dart';\npart 'b.dart';" [(Keyword, "import"), (String', "'dart:io'"), (Keyword, "show"), (Keyword, "export"), (Keyword, "part")],
      gives Dart "Built-in types" "List<int> xs; dynamic a; void f(String s)" [(DataType, "List"), (DataType, "int"), (DataType, "dynamic"), (DataType, "void"), (DataType, "String")],
      gives Dart "Numbers" "42 1_000 0xFF 1.5 1.4e5 .5 1e3" [(DecVal, "42"), (DecVal, "1_000"), (BaseN, "0xFF"), (Float', "1.5"), (Float', "1.4e5"), (Float', ".5"), (Float', "1e3")],
      gives Dart "Booleans, Null and Symbols" "true ?? null; #radix" [(Constant, "true"), (Operator, "??"), (Constant, "null"), (Constant, "#radix")],
      gives Dart "Strings: escapes" "'a\\'b\\u{1F600}' \"\\x41c\"" [(String', "'a"), (SpecialChar, "\\'"), (String', "b"), (SpecialChar, "\\u{1F600}"), (String', "'"), (String', "\""), (SpecialChar, "\\x41"), (String', "c\"")],
      gives Dart "Strings: interpolation" "'$a ${f({'b': 1})}c' if" [(String', "'"), (SpecialString, "$a"), (SpecialString, "${"), (String', "'b'"), (DecVal, "1"), (SpecialString, "}"), (String', "c'"), (ControlFlow, "if")],
      gives Dart "Strings: more than one line" "'''\na 'b' $c\n''' is" [(String', "'''"), (String', "a 'b' "), (SpecialString, "$c"), (String', "'''"), (Keyword, "is")],
      gives Dart "Strings: raw" "r'\\n $x' r\"\"\"a\n\\b\"\"\" is" [(VerbatimString, "r'\\n $x'"), (VerbatimString, "r\"\"\"a"), (VerbatimString, "\\b\"\"\""), (Keyword, "is")],
      gives Dart "Operators" "a?.b ??= c..d() ~/ 2 >>> 1" [(Operator, "?."), (Operator, "??="), (Operator, ".."), (Operator, "~/"), (DecVal, "2"), (Operator, ">>>")],
      gives Dart "Comments nest" "/* a /* b */\nc */ is // d" [(Comment, "/* a /* b */"), (Comment, "c */"), (Keyword, "is"), (Comment, "// d")],
      gives Dart "Comments: documentation" "/// A [b].\n/** c\n */\nvar" [(Documentation, "/// A [b]."), (Documentation, "/** c"), (Documentation, " */"), (Keyword, "var")],
      gives Dart "Metadata" "@override\n@p.Todo('a')\nvoid" [(Attribute, "@override"), (Attribute, "@p.Todo"), (String', "'a'"), (DataType, "void")],
      plain Dart "an open string ends with its line" "s = 'abc\nnext" ["next"],
      gives Dart "omitted code" "class A {\n  ...\n  void f() {" [(Keyword, "class"), (Operator, "..."), (DataType, "void")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["/*", "'${", "\"\"\"${{", "(", "/**"]
