-- | Visual Basic .NET, as the lexical grammar of its language specification describes it.
module MonoBasicSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "MonoBasic"
    [ gives MonoBasic "Comments: a quote, REM and XML comments" "x = 1 ' \"a\"\nRem b\n''' <c/>\nRemove()" [(Comment, "' \"a\""), (Comment, "Rem b"), (Documentation, "''' <c/>")],
      gives MonoBasic "Keywords in any case" "IF a THEN\nelseif Not b\nEnd If" [(Keyword, "IF"), (Keyword, "THEN"), (Keyword, "elseif"), (Keyword, "Not"), (Keyword, "End"), (Keyword, "If")],
      plain MonoBasic "Identifiers: escaped names, and names that begin with a keyword" "[Class] = EndDate + _If" ["Class", "End", "If"],
      plain MonoBasic "a member with the name of a keyword" "x.End.[Next]" ["End", "Next"],
      gives MonoBasic "Type Characters" "Dim a%, b$ = c!d" [(Keyword, "Dim"), (Operator, "=")],
      gives MonoBasic "Keywords: the primitive types, and values" "Dim a As Integer = Nothing, b As boolean = True" [(DataType, "Integer"), (Constant, "Nothing"), (DataType, "boolean"), (Constant, "True")],
      gives MonoBasic "Integer Literals" "10 90_946 &H8000S &O17 &B0101 5UL" [(DecVal, "10"), (DecVal, "90_946"), (BaseN, "&H8000S"), (BaseN, "&O17"), (BaseN, "&B0101"), (DecVal, "5UL")],
      gives MonoBasic "Floating-Point Literals" "1.5 .5E-3 2E10 3F 4.5D 6#" [(Float', "1.5"), (Float', ".5E-3"), (Float', "2E10"), (Float', "3F"), (Float', "4.5D"), (Float', "6#")],
      gives MonoBasic "String Literals" "\"a\"\"b ' c\" & \"\"" [(String', "\"a\"\"b ' c\""), (Operator, "&"), (String', "\"\"")],
      gives MonoBasic "String Literals: an open one ends with the line" "x = \"abc\nEnd" [(String', "\"abc"), (Keyword, "End")],
      gives MonoBasic "Character Literals" "\"x\"c \"\"\"\"C" [(Char', "\"x\"c"), (Char', "\"\"\"\"C")],
      gives MonoBasic "Date Literals" "#8/23/1970 3:45:39 AM# # 1PM #" [(Float', "#8/23/1970 3:45:39 AM#"), (Float', "# 1PM #")],
      gives MonoBasic "Interpolated Strings" "$\"a {n:D3} {If(x = 1, \"s\", y)} {{b}}\"" [(String', "$\"a "), (SpecialString, "{"), (SpecialString, ":D3}"), (SpecialString, "{"), (Keyword, "If"), (Operator, "="), (DecVal, "1"), (String', "\"s\""), (SpecialString, "}"), (SpecialChar, "{{"), (String', "b"), (SpecialChar, "}}"), (String', "\"")],
      gives MonoBasic "Preprocessing directives" "#Region \"Main\"\n# If DEBUG Then\n#End If" [(Preprocessor, "#Region"), (String', "\"Main\""), (Preprocessor, "# If"), (Keyword, "Then"), (Preprocessor, "#End If")],
      gives MonoBasic "unreserved keywords in their places" "Dim q = From p In ps Where p.Ok Order By p.N\nAwait T()" [(Keyword, "From"), (Keyword, "In"), (Keyword, "Where"), (Keyword, "Order"), (Keyword, "By"), (Keyword, "Await")],
      plain MonoBasic "an unreserved keyword as a name" "From = Key + Text" ["From", "Key", "Text"],
      gives MonoBasic "Line Continuation, and an excerpt with omissions" "Sub Print( _\n  a As T)\n  ...\nEnd Sub" [(Keyword, "Sub"), (Keyword, "As"), (Keyword, "End"), (Keyword, "Sub")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "{", "$\"{", "$\"{(", "#1", "["]
