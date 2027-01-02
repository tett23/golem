-- | F#: the language reference of Microsoft Learn, by the names of its articles.
module FSharpSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "FSharp"
    [ gives FSharp "Keyword Reference" "match x with\n| y when z -> if a then b else c" [(Keyword, "match"), (Keyword, "with"), (Operator, "|"), (Keyword, "when"), (Operator, "->"), (Keyword, "if"), (Keyword, "then"), (Keyword, "else")],
      gives FSharp "Keyword Reference: keywords with an exclamation mark" "let! x = f\nreturn! y\ndo! z" [(Keyword, "let!"), (Keyword, "return!"), (Keyword, "do!")],
      gives FSharp "let bindings" "let rec f x = x\nlet mutable n = 1\nlet g (y: int) : string = y" [(Keyword, "let"), (Keyword, "rec"), (Keyword, "let"), (Keyword, "mutable"), (DecVal, "1"), (DataType, "int"), (DataType, "string")],
      gives FSharp "types and members" "type Item =\n  member this.Add(x) = x\n  static member Create() = 1" [(Keyword, "type"), (Keyword, "member"), (Keyword, "static"), (Keyword, "member")],
      gives FSharp "Import Declarations" "open System.IO\nmodule A" [(Keyword, "open"), (Keyword, "module")],
      gives FSharp "FSharp.Core" "xs |> List.map id |> ignore; printfn \"%d\" 1" [(Operator, "|>"), (BuiltIn, "id"), (Operator, "|>"), (BuiltIn, "ignore"), (BuiltIn, "printfn"), (String', "\"%d\"")],
      plain FSharp "a name that holds a keyword, and a member" "letter ``let x`` x.type' List.max matching' x'if" ["let", "type", "max", "match", "if"],
      gives FSharp "Literals: integers" "42 1_000L 86uy 9I 0xFFul 0b1010 0o17" [(DecVal, "42"), (DecVal, "1_000L"), (DecVal, "86uy"), (DecVal, "9I"), (BaseN, "0xFFul"), (BaseN, "0b1010"), (BaseN, "0o17")],
      gives FSharp "Literals: floating-point numbers" "1.5 2.3e-32f 0.7M 4f 1..3" [(Float', "1.5"), (Float', "2.3e-32f"), (Float', "0.7M"), (Float', "4f"), (DecVal, "1"), (Operator, ".."), (DecVal, "3")],
      gives FSharp "Literals: characters, not a type parameter" "'a' '\\n' '\\u0061' 'b'B f<'T>" [(Char', "'a'"), (Char', "'\\n'"), (Char', "'\\u0061'"), (Char', "'b'B"), (Operator, "<"), (Operator, ">")],
      gives FSharp "Strings" "\"a\\tb\nc\\065\" \"d\"B true" [(String', "\"a"), (SpecialChar, "\\t"), (String', "b"), (String', "c"), (SpecialChar, "\\065"), (String', "\""), (String', "\"d\"B"), (Constant, "true")],
      gives FSharp "Strings: verbatim and triple quoted" "@\"C:\\d\"\"x\"\" \" null \"\"\"a \"b\" \\n\"\"\" null" [(VerbatimString, "@\"C:\\d\"\"x\"\" \""), (Constant, "null"), (VerbatimString, "\"\"\"a \"b\" \\n\"\"\""), (Constant, "null")],
      gives FSharp "Interpolated strings" "$\"a {f \"b\" {| c = 1 |}} {{d}}\" + e" [(String', "$\"a "), (SpecialString, "{"), (String', "\"b\""), (DecVal, "1"), (Operator, "|}"), (SpecialString, "}"), (SpecialChar, "{{"), (String', "d"), (SpecialChar, "}}"), (String', "\""), (Operator, "+")],
      gives FSharp "Interpolated strings: verbatim, and extended syntax" "$@\"\\a{b}\" $$\"\"\"{a} {{1}}\"\"\"" [(VerbatimString, "$@\"\\a"), (SpecialString, "{"), (SpecialString, "}"), (VerbatimString, "\""), (VerbatimString, "$$\"\"\"{a} "), (SpecialString, "{{"), (DecVal, "1"), (SpecialString, "}}"), (VerbatimString, "\"\"\"")],
      gives FSharp "comments nest" "(* a (* b *) \"*)\" c\n*) let // d\n/// e" [(Comment, "(* a (* b *) \"*)\" c"), (Comment, "*)"), (Keyword, "let"), (Comment, "// d"), (Documentation, "/// e")],
      gives FSharp "the operator (*) opens no comment" "(*) let" [(Operator, "(*)"), (Keyword, "let")],
      gives FSharp "Attributes" "[<Literal>]\n[<Struct; Name(\"A\")>]\ntype B" [(Attribute, "[<Literal>]"), (Attribute, "[<Struct; Name"), (String', "\"A\""), (Attribute, ">]"), (Keyword, "type")],
      gives FSharp "Compiler Directives" "#if DEBUG && X\n#r \"nuget: A\"\n#endif" [(Preprocessor, "#if DEBUG && X"), (Preprocessor, "#r"), (String', "\"nuget: A\""), (Preprocessor, "#endif")],
      gives FSharp "an open string goes on to the end" "let s = \"a\nlet" [(Keyword, "let"), (String', "\"a"), (String', "let")],
      gives FSharp "omitted code" "let f x =\n    ...\n    if x" [(Keyword, "let"), (Operator, "..."), (Keyword, "if")],
      gives FSharp "Interpolated strings with six dollars" "$$$$$$\"\"\"a{{{b}}} {{{{{{1}}}}}}\"\"\" if" [(VerbatimString, "$$$$$$\"\"\"a{{{b}}} "), (SpecialString, "{{{{{{"), (DecVal, "1"), (SpecialString, "}}}}}}"), (VerbatimString, "\"\"\""), (Keyword, "if")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(*", "$\"{", "$$\"\"\"{{", "[<A ", "$\"{{{"]
