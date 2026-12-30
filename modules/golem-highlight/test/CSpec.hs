-- | C: ISO/IEC 9899:2024 (C23), working draft N3220.
module CSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "C"
    [ gives C "6.4.1 keywords" "static const struct node *head;" [(Keyword, "static"), (Keyword, "const"), (Keyword, "struct"), (Operator, "*"), (Operator, ";")],
      gives C "6.4.1 keywords of types" "unsigned long n; _Bool b; _BitInt(8) c;" [(DataType, "unsigned"), (DataType, "long"), (DataType, "_Bool"), (DataType, "_BitInt")],
      gives C "7.21, 7.22.1, 7.30 types of the library" "size_t a; uint32_t b; int_fast8_t c; intptr_t d; char16_t e;" [(DataType, "size_t"), (DataType, "uint32_t"), (DataType, "int_fast8_t"), (DataType, "intptr_t"), (DataType, "char16_t")],
      gives C "6.8 statements" "if (a) return b; else goto end;" [(ControlFlow, "if"), (ControlFlow, "return"), (ControlFlow, "else"), (ControlFlow, "goto")],
      plain C "6.4.2 a name that begins with a keyword" "interval = format + returned;" ["interval", "int", "format", "for", "returned"],
      gives C "6.4.4.2 integer constants" "10ULL 0x1F 0b1010 0755 0 1'000" [(DecVal, "10ULL"), (BaseN, "0x1F"), (BaseN, "0b1010"), (BaseN, "0755"), (DecVal, "0"), (DecVal, "1'000")],
      gives C "6.4.4.3 floating constants" "1.5e-3 .5f 1. 0x1.8p+3 1e10" [(Float', "1.5e-3"), (Float', ".5f"), (Float', "1."), (Float', "0x1.8p+3"), (Float', "1e10")],
      gives C "6.4.4.5 character constants" "c = 'a'; d = '\\n'; e = L'\\x41';" [(Char', "'a'"), (Char', "'"), (SpecialChar, "\\n"), (Char', "'"), (Char', "L'"), (SpecialChar, "\\x41"), (Char', "'")],
      gives C "6.4.4.6 predefined constants" "return true || p == nullptr;" [(Constant, "true"), (Constant, "nullptr")],
      gives C "6.4.5 string literals" "u8\"a\\t\\\"b\" x" [(String', "u8\"a"), (SpecialChar, "\\t\\\""), (String', "b\"")],
      plain C "6.4.5 an open string ends with its line" "s = \"abc\nnext" ["next"],
      gives C "5.1.1.2 a string goes on after a spliced line" "\"ab\\\ncd\" int" [(String', "\"ab"), (SpecialChar, "\\"), (String', "cd\""), (DataType, "int")],
      gives C "6.4.9 comments" "a /* b\nc */ d // e" [(Comment, "/* b"), (Comment, "c */"), (Comment, "// e")],
      plain C "6.4.9 comments do not nest" "/* a /* b */ name" ["name"],
      gives C "6.4.9 an open comment goes to the end" "/* a\nint b;" [(Comment, "/* a"), (Comment, "int b;")],
      gives C "6.10.3 source file inclusion" "#include <stdio.h>\n#  include \"my.h\"" [(Preprocessor, "#include "), (Import, "<stdio.h>"), (Preprocessor, "#  include "), (Import, "\"my.h\"")],
      gives C "6.10.5 macro replacement, over two lines" "#define SQ(x) \\\n  ((x) * 2) /* c */\nint y;" [(Preprocessor, "#define SQ"), (Operator, "("), (Operator, "*"), (DecVal, "2"), (Comment, "/* c */"), (DataType, "int")],
      gives C "6.10.7 the text of #error is not of tokens" "#error don't do that\nint x;" [(Preprocessor, "#error don't do that"), (DataType, "int")],
      gives C "6.7.13 attributes" "[[deprecated(\"no\")]] int f(void);" [(Operator, "[["), (Attribute, "deprecated"), (Operator, "("), (String', "\"no\""), (Operator, ")]]"), (DataType, "int")],
      gives C "omitted code" "int main(void) {\n  ...\n  return 0;\n}" [(DataType, "int"), (Operator, "..."), (ControlFlow, "return")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "/*", "[[", "[[a("]
