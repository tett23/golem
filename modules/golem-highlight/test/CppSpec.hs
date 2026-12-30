-- | C++: the working draft of ISO/IEC 14882 (eel.is/c++draft).
module CppSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Cpp"
    [ gives Cpp "[lex.key] keywords" "template <typename T> class A final : public B {};" [(Keyword, "template"), (Keyword, "typename"), (Keyword, "class"), (Keyword, "final"), (Keyword, "public")],
      gives Cpp "[lex.digraph] alternative tokens" "a and not b" [(Keyword, "and"), (Keyword, "not")],
      gives Cpp "[dcl.type.simple] types" "unsigned int a; char8_t b; void f();" [(DataType, "unsigned"), (DataType, "int"), (DataType, "char8_t"), (DataType, "void")],
      gives Cpp "[cstdint.syn] types of the library" "std::int32_t a; std::size_t b;" [(DataType, "int32_t"), (DataType, "size_t")],
      gives Cpp "[stmt] statements" "for (;;) { co_return x; }" [(ControlFlow, "for"), (ControlFlow, "co_return")],
      gives Cpp "[dcl.fct.def.default] default is a statement only as a label" "A() = default;\ndefault: break;" [(Keyword, "default"), (ControlFlow, "default"), (ControlFlow, "break")],
      plain Cpp "[lex.name] a name that begins with a keyword" "newer = classes + format;" ["newer", "classes", "format"],
      gives Cpp "[lex.icon] integer literals" "1'000'000 0xFFu 0b101 0o17 017 42" [(DecVal, "1'000'000"), (BaseN, "0xFFu"), (BaseN, "0b101"), (BaseN, "0o17"), (BaseN, "017"), (DecVal, "42")],
      gives Cpp "[lex.fcon] floating-point literals" "3.14 2.5f32 1e-9 0x1p4" [(Float', "3.14"), (Float', "2.5f32"), (Float', "1e-9"), (Float', "0x1p4")],
      gives Cpp "[lex.ccon] character literals" "u'x' '\\0'" [(Char', "u'x'"), (Char', "'"), (SpecialChar, "\\0"), (Char', "'")],
      gives Cpp "[lex.string] string literals" "L\"a\\x{41}\\n\"" [(String', "L\"a"), (SpecialChar, "\\x{41}\\n"), (String', "\"")],
      gives Cpp "[lex.string] raw strings" "R\"(a \"b\" \\n)\" int" [(VerbatimString, "R\"(a \"b\" \\n)\""), (DataType, "int")],
      gives Cpp "[lex.string] the delimiter of a raw string" "u8R\"sql(\nselect \")\" )sq\"\n)sql\" int" [(VerbatimString, "u8R\"sql("), (VerbatimString, "select \")\" )sq\""), (VerbatimString, ")sql\""), (DataType, "int")],
      gives Cpp "[lex.string] an open raw string goes to the end" "R\"a(b)\"\nint x;" [(VerbatimString, "R\"a(b)\""), (VerbatimString, "int x;")],
      gives Cpp "[lex.ext] user-defined literals" "\"ab\"s + 10ms + 'c'_x" [(String', "\"ab\"s"), (DecVal, "10ms"), (Char', "'c'_x")],
      gives Cpp "[lex.bool], [lex.nullptr]" "false, nullptr" [(Constant, "false"), (Constant, "nullptr")],
      gives Cpp "[lex.comment] comments" "// a\nb /* c\n d */ int" [(Comment, "// a"), (Comment, "/* c"), (Comment, " d */"), (DataType, "int")],
      gives Cpp "[lex.operators]" "a <=> b; c->*d; e::f" [(Operator, "<=>"), (Operator, ";"), (Operator, "->*"), (Operator, "::")],
      gives Cpp "[dcl.attr.grammar] attributes" "[[gnu::always_inline, nodiscard(\"a\")]] int f();" [(Attribute, "gnu"), (Attribute, "always_inline"), (Attribute, "nodiscard"), (String', "\"a\""), (DataType, "int")],
      plain Cpp "[dcl.attr.grammar] a subscript is not an attribute" "a[b[1]]" ["a", "b"],
      gives Cpp "[cpp.include], [cpp.pragma]" "#include <vector>\n#pragma once" [(Preprocessor, "#include "), (Import, "<vector>"), (Preprocessor, "#pragma once")],
      gives Cpp "[cpp.import], [module.unit]" "export module shop;\nimport std;\nimport <map>;\nauto module = 1;" [(Keyword, "export"), (Keyword, "module"), (Keyword, "import"), (Keyword, "import"), (Import, "<map>"), (Keyword, "auto"), (DecVal, "1")],
      gives Cpp "[module.global.frag]" "module;\n#include <a>" [(Keyword, "module"), (Preprocessor, "#include "), (Import, "<a>")],
      gives Cpp "omitted code" "class A {\n  ...\npublic:\n" [(Keyword, "class"), (Operator, "..."), (Keyword, "public")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "/*", "[[a(", "R\"a(", "{"]
