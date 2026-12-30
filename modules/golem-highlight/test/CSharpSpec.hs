-- | C#: the C# language specification (ECMA-334, draft of version 8), and the C# language reference for later versions.
module CSharpSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "CSharp"
    [ gives CSharp "6.4.4 keywords" "public sealed class A : B { }" [(Keyword, "public"), (Keyword, "sealed"), (Keyword, "class"), (Operator, ":")],
      gives CSharp "8.2.1, 8.3.1 types" "int a; string b; decimal? c; void F()" [(DataType, "int"), (DataType, "string"), (DataType, "decimal"), (DataType, "void")],
      gives CSharp "6.4.4 contextual keywords" "var q = from o in all where o.A orderby o.B descending select o;" [(Keyword, "var"), (Keyword, "from"), (Keyword, "in"), (Keyword, "where"), (Keyword, "orderby"), (Keyword, "descending"), (Keyword, "select")],
      gives CSharp "6.4.4 accessors" "int A { get; private set; } async Task B() => await C();" [(Keyword, "get"), (Keyword, "private"), (Keyword, "set"), (Keyword, "async"), (Keyword, "await")],
      plain CSharp "6.4.4 contextual keywords as names" "from = select.value; on(group); @class = file is null;" ["from", "select", "value", "group", "@class", "file"],
      gives CSharp "patterns" "x is > 1 and not 5 or null" [(Keyword, "is"), (Keyword, "and"), (Keyword, "not"), (Keyword, "or"), (Constant, "null")],
      gives CSharp "6.4.5.2, 6.4.5.7 true and null" "a == true || b == null" [(Constant, "true"), (Constant, "null")],
      gives CSharp "6.4.5.3 integer literals" "1_000L 0xFF_FFu 0b10_10" [(DecVal, "1_000L"), (BaseN, "0xFF_FFu"), (BaseN, "0b10_10")],
      gives CSharp "6.4.5.4 real literals" "1.5e3 9.99m 2f .5" [(Float', "1.5e3"), (Float', "9.99m"), (Float', "2f"), (Float', ".5")],
      gives CSharp "6.4.5.4 a digit is needed after the point" "1.ToString()" [(DecVal, "1"), (Operator, "."), (Function, "ToString")],
      gives CSharp "ranges" "a[1..3]" [(DecVal, "1"), (Operator, ".."), (DecVal, "3")],
      gives CSharp "6.4.5.5 character literals" "'a' + '\\u0041' + '\\''" [(Char', "'a'"), (Char', "'\\u0041'"), (Char', "'\\''")],
      gives CSharp "6.4.5.6 regular string literals" "\"a\\t\\\"b\"" [(String', "\"a"), (SpecialChar, "\\t\\\""), (String', "b\"")],
      gives CSharp "6.4.5.6 verbatim string literals" "@\"C:\\t\"\"x\"\"\nb\" int" [(VerbatimString, "@\"C:\\t"), (SpecialChar, "\"\""), (VerbatimString, "x"), (SpecialChar, "\"\""), (VerbatimString, "b\""), (DataType, "int")],
      gives CSharp "raw string literals" "\"\"\"\"\na \"\"\" \\n\n\"\"\"\" int" [(VerbatimString, "\"\"\"\""), (VerbatimString, "a \"\"\" \\n"), (VerbatimString, "\"\"\"\""), (DataType, "int")],
      gives CSharp "12.8.3 interpolated strings" "$\"a {b + 1:F2} {{c}}\\n\"" [(String', "$\"a "), (SpecialString, "{"), (Operator, "+"), (DecVal, "1"), (SpecialString, ":F2}"), (SpecialChar, "{{"), (String', "c"), (SpecialChar, "}}\\n"), (String', "\"")],
      gives CSharp "12.8.3 a colon inside parentheses is not of a format" "$\"{(a ? \"b\" : \"c\")}d\"" [(SpecialString, "{"), (Operator, "?"), (String', "\"b\""), (Operator, ":"), (String', "\"c\""), (SpecialString, "}"), (String', "d\"")],
      gives CSharp "12.8.3 interpolated verbatim strings" "$@\"{a}\\b\"\"\" @$\"c\"" [(VerbatimString, "$@\""), (SpecialString, "{"), (SpecialString, "}"), (VerbatimString, "\\b"), (SpecialChar, "\"\""), (VerbatimString, "\""), (VerbatimString, "@$\"c\"")],
      gives CSharp "interpolated raw strings" "$$\"\"\"{\"a\": {{b}}}\"\"\" int" [(VerbatimString, "$$\"\"\"{\"a\": "), (SpecialString, "{{"), (SpecialString, "}}"), (VerbatimString, "}\"\"\""), (DataType, "int")],
      plain CSharp "6.4.5.6 an open string ends with its line" "s = \"abc\nnext" ["next"],
      gives CSharp "6.3.3 comments" "a /* b\nc */ // d" [(Comment, "/* b"), (Comment, "c */"), (Comment, "// d")],
      gives CSharp "D documentation comments" "/// <summary>A.</summary>\nint a;" [(Documentation, "/// "), (Annotation, "<summary>"), (Documentation, "A."), (Annotation, "</summary>"), (DataType, "int")],
      gives CSharp "6.5 pre-processing directives" "  #if DEBUG // a\n#region The \"store\"\n#endif" [(Preprocessor, "#if DEBUG "), (Comment, "// a"), (Preprocessor, "#region The \"store\""), (Preprocessor, "#endif")],
      gives CSharp "12.8.10 invocations and 15.6 methods" "public int Add(int a) { return Max(a, new Point(1)); }" [(DataType, "int"), (Function, "Add"), (Keyword, "return"), (Function, "Max"), (Keyword, "new")],
      gives CSharp "6.2.5 invocations with type arguments" "a.Get<List<int>>(1); b < c;" [(Function, "Get"), (Operator, "<"), (DataType, "int"), (Operator, ">>("), (DecVal, "1"), (Operator, "<")],
      plain CSharp "12.8.17 the type of an object creation" "new Point(1)" ["Point"],
      gives CSharp "23.3 attributes" "[Serializable, Obsolete(\"no\")]\npublic class A" [(Operator, "["), (Attribute, "Serializable"), (Operator, ","), (Attribute, "Obsolete"), (Operator, "("), (String', "\"no\""), (Operator, ")]"), (Keyword, "public")],
      gives CSharp "omitted code" "class A {\n    ...\n    int b;" [(Keyword, "class"), (Operator, "..."), (DataType, "int")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "/*", "$\"{", "$$\"\"\"{{", "$\"{("]
