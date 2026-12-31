-- | Kotlin: the Kotlin language specification, and the keyword reference of the Kotlin documentation.
module KotlinSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Kotlin"
    [ gives Kotlin "hard keywords" "class A : B { val x = this as C }" [(Keyword, "class"), (Keyword, "val"), (Variable, "x"), (Keyword, "this"), (Keyword, "as")],
      gives Kotlin "modifier keywords" "private suspend fun f() {}\ndata class A(private val b: Int)\nfun <reified T> g(vararg xs: T)" [(Keyword, "private"), (Keyword, "suspend"), (Keyword, "fun"), (Function, "f"), (Keyword, "data"), (Keyword, "class"), (Keyword, "private"), (Keyword, "val"), (Keyword, "fun"), (Keyword, "reified"), (Function, "g"), (Keyword, "vararg")],
      gives Kotlin "modifier keywords that begin with a hard keyword" "inline fun f()\ninternal infix fun g()\ninner class A" [(Keyword, "inline"), (Keyword, "fun"), (Keyword, "internal"), (Keyword, "infix"), (Keyword, "fun"), (Keyword, "inner"), (Keyword, "class")],
      plain Kotlin "soft keywords as names" "data = open + inner.value; get(0)" ["data", "open", "inner", "value", "get"],
      gives Kotlin "soft keywords" "val x by lazy { 1 }\n    get() = 1\n    private set\ninit { }\ncompanion object" [(Keyword, "by"), (Keyword, "get"), (Keyword, "private"), (Keyword, "set"), (Keyword, "init"), (Keyword, "companion"), (Keyword, "object")],
      gives Kotlin "control flow" "if (a) return else when (b) { is C -> throw d }" [(ControlFlow, "if"), (ControlFlow, "return"), (ControlFlow, "else"), (ControlFlow, "when"), (Keyword, "is"), (ControlFlow, "throw")],
      gives Kotlin "built-in types" "a: Int, b: List<String>, c: Any?" [(DataType, "Int"), (DataType, "String"), (DataType, "Any")],
      gives Kotlin "IntegerLiteral, HexLiteral, BinLiteral" "1_000L 42u 0xFF 0b10UL" [(DecVal, "1_000L"), (DecVal, "42u"), (BaseN, "0xFF"), (BaseN, "0b10UL")],
      gives Kotlin "RealLiteral" "1.5 .5 2f 1e-3 1.5e3f" [(Float', "1.5"), (Float', ".5"), (Float', "2f"), (Float', "1e-3"), (Float', "1.5e3f")],
      gives Kotlin "a range is not a RealLiteral" "0..<10 1..3" [(DecVal, "0"), (Operator, "..<"), (DecVal, "10"), (DecVal, "1"), (Operator, ".."), (DecVal, "3")],
      gives Kotlin "BooleanLiteral, NullLiteral" "true ?: null" [(Constant, "true"), (Operator, "?:"), (Constant, "null")],
      gives Kotlin "CharacterLiteral" "'a' '\\n' '\\u0041'" [(Char', "'a'"), (Char', "'\\n'"), (Char', "'\\u0041'")],
      gives Kotlin "line strings" "\"a\\t$b $1 ${c + \"d\"}e\"" [(String', "\"a"), (SpecialChar, "\\t"), (SpecialString, "$b"), (String', " $1 "), (SpecialString, "${"), (Operator, "+"), (String', "\"d\""), (SpecialString, "}"), (String', "e\"")],
      gives Kotlin "a brace inside an interpolation" "\"${a.map { it }}b\" fun" [(SpecialString, "${"), (Operator, "{"), (Operator, "}"), (SpecialString, "}"), (String', "b\""), (Keyword, "fun")],
      gives Kotlin "multiline strings" "\"\"\"\na \"b\" \\n $c\n\"\"\"\" fun" [(VerbatimString, "\"\"\""), (VerbatimString, "a \"b\" \\n "), (SpecialString, "$c"), (VerbatimString, "\"\"\"\""), (Keyword, "fun")],
      gives Kotlin "multi-dollar interpolation" "$$\"\"\"$a $$b $${c}\"\"\"" [(VerbatimString, "$$\"\"\"$a "), (SpecialString, "$$b"), (SpecialString, "$${"), (SpecialString, "}"), (VerbatimString, "\"\"\"")],
      plain Kotlin "an open string ends with its line" "s = \"abc\nnext" ["next"],
      gives Kotlin "DelimitedComment nests" "/* a /* b */ c */ fun // d" [(Comment, "/* a /* b */ c */"), (Keyword, "fun"), (Comment, "// d")],
      gives Kotlin "documentation comments" "/**\n * A [B].\n * @param id c\n */" [(Documentation, "/**"), (Documentation, " * "), (Annotation, "@param"), (Documentation, " "), (CommentVar, "id"), (Documentation, " c"), (Documentation, " */")],
      gives Kotlin "annotations" "@file:JvmName(\"A\")\n@Test fun" [(Attribute, "@file:JvmName"), (Operator, "("), (String', "\"A\""), (Attribute, "@Test"), (Keyword, "fun")],
      gives Kotlin "labels" "loop@ for (i in a) break@loop" [(Attribute, "loop@"), (ControlFlow, "for"), (Keyword, "in"), (ControlFlow, "break"), (Attribute, "@loop")],
      gives Kotlin "packages and imports" "package a.b\nimport c.d as E\nimport f.*" [(Keyword, "package"), (Import, "a"), (Import, "b"), (Keyword, "import"), (Import, "c"), (Import, "d"), (Keyword, "as"), (Keyword, "import"), (Import, "f"), (Operator, ".*")],
      gives Kotlin "extension functions" "fun <T> List<T>.second(): T" [(Keyword, "fun"), (Operator, "<"), (Function, "second")],
      plain Kotlin "escaped identifiers" "`if` + `a b`" ["if", "a b"],
      gives Kotlin "omitted code" "class A {\n    ...\n    val b" [(Keyword, "class"), (Operator, "..."), (Keyword, "val")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "/*", "\"${", "\"\"\"${", "\"${{"]
