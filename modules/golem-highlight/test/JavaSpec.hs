-- | Java: The Java Language Specification, Java SE 25 Edition.
module JavaSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Java"
    [ gives Java "3.9 keywords" "public final class A extends B" [(Keyword, "public"), (Keyword, "final"), (Keyword, "class"), (Keyword, "extends")],
      gives Java "3.9 contextual keywords" "sealed interface A permits B {} record P(int x) {} non-sealed class C {} var v = 1;" [(Keyword, "sealed"), (Keyword, "interface"), (Keyword, "permits"), (Keyword, "record"), (DataType, "int"), (Keyword, "non-sealed"), (Keyword, "class"), (Keyword, "var")],
      plain Java "3.9 contextual keywords as names" "record = var.open + module; to = with;" ["record", "var", "open", "module", "to", "with"],
      gives Java "7.7 modules" "module a.b {\n  requires transitive c.d;\n  exports a.b to e;\n}" [(Keyword, "module"), (Keyword, "requires"), (Keyword, "transitive"), (Keyword, "exports"), (Keyword, "to")],
      gives Java "4.2 primitive types" "int[] a; boolean b; void f()" [(DataType, "int"), (DataType, "boolean"), (DataType, "void")],
      gives Java "14 statements" "if (a) { throw e; } else yield b;" [(ControlFlow, "if"), (ControlFlow, "throw"), (ControlFlow, "else"), (ControlFlow, "yield")],
      gives Java "14.11, 9.4 default of a switch and of a method" "default -> 1; default void f() {}" [(ControlFlow, "default"), (Keyword, "default")],
      gives Java "3.10.1 integer literals" "1_000L 0xCAFE 0b10 0755 0" [(DecVal, "1_000L"), (BaseN, "0xCAFE"), (BaseN, "0b10"), (BaseN, "0755"), (DecVal, "0")],
      gives Java "3.10.2 floating-point literals" "1.5e-3 .5 2f 1. 0x1.8p1 09.5" [(Float', "1.5e-3"), (Float', ".5"), (Float', "2f"), (Float', "1."), (Float', "0x1.8p1"), (Float', "09.5")],
      gives Java "3.10.3, 3.10.8 true and null" "a = true; b = null;" [(Constant, "true"), (Constant, "null")],
      gives Java "3.10.4 character literals" "'a' '\\'' '\\u0041'" [(Char', "'a'"), (Char', "'\\''"), (Char', "'\\u0041'")],
      gives Java "3.10.5 string literals" "\"a\\t\\\"b\"" [(String', "\"a"), (SpecialChar, "\\t\\\""), (String', "b\"")],
      gives Java "3.10.6 text blocks" "\"\"\"\n  a \"b\" \\\n  c\\n\n  \"\"\"; int" [(String', "\"\"\""), (String', "  a \"b\" "), (SpecialChar, "\\"), (String', "  c"), (SpecialChar, "\\n"), (String', "  \"\"\""), (DataType, "int")],
      plain Java "3.10.5 an open string ends with its line" "s = \"abc\nnext" ["next"],
      gives Java "3.7 comments" "a /* b\nc */ // d" [(Comment, "/* b"), (Comment, "c */"), (Comment, "// d")],
      gives Java "documentation comments" "/**\n * A {@link B}.\n * @param id the {number}\n */\nint" [(Documentation, "/**"), (Documentation, " * A "), (Annotation, "{@link"), (Documentation, " B}."), (Documentation, " * "), (Annotation, "@param"), (Documentation, " "), (CommentVar, "id"), (Documentation, " the {number}"), (Documentation, " */"), (DataType, "int")],
      gives Java "Markdown documentation comments" "/// A.\n/// @return b" [(Documentation, "/// A."), (Documentation, "/// "), (Annotation, "@return"), (Documentation, " b")],
      gives Java "9.7 annotations" "@Entity(name = \"a\") @java.lang.Override @interface A" [(Attribute, "@Entity"), (String', "\"a\""), (Attribute, "@java.lang.Override"), (Keyword, "@interface")],
      gives Java "7.4, 7.5 packages and imports" "package a.b;\nimport static c.D.*;\nimport module java.base;" [(Keyword, "package"), (Import, "a"), (Import, "b"), (Keyword, "import"), (Keyword, "static"), (Import, "c"), (Import, "D"), (Operator, ".*;"), (Keyword, "import"), (Keyword, "module"), (Import, "java"), (Import, "base")],
      gives Java "java.lang" "String s = Math.max(1, 2);" [(BuiltIn, "String"), (BuiltIn, "Math"), (Function, "max")],
      gives Java "15.12 invocations and 15.9 instance creation" "add(new Point(1));" [(Function, "add"), (Keyword, "new")],
      plain Java "15.9 the type of an instance creation" "new Point(1)" ["Point"],
      gives Java "omitted code" "class A {\n    ...\n    int b;" [(Keyword, "class"), (Operator, "..."), (DataType, "int")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "/*", "/**{@a", "\"\"\"\\", "@a("]
