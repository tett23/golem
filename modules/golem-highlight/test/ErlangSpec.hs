-- | Erlang: the Erlang Reference Manual, by the names of its chapters and sections.
module ErlangSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Erlang"
    [ gives Erlang "Reserved Words" "case X of a when Y -> b; _ -> c end" [(Keyword, "case"), (Variable, "X"), (Keyword, "of"), (Constant, "a"), (Keyword, "when"), (Operator, "->"), (Variable, "_"), (Keyword, "end")],
      gives Erlang "Expressions: operators" "X rem 2 =:= 0 andalso Y /= Z ++ W" [(Operator, "rem"), (DecVal, "2"), (Operator, "=:="), (Operator, "andalso"), (Operator, "/="), (Operator, "++")],
      gives Erlang "Expressions: calls, and functions of the module erlang" "low(X) -> length(X), lists:map(F, X), maps:get(k, M)." [(Function, "low"), (BuiltIn, "length"), (Function, "map"), (Function, "get"), (Constant, "k")],
      plain Erlang "a name that begins with a reserved word, and a module" "ending() -> lists:map(F), of_x(1)." ["lists"],
      gives Erlang "Number" "1_000 16#FF 2#101 3.14 1.0e-10 16#f.e#e+2" [(DecVal, "1_000"), (BaseN, "16#FF"), (BaseN, "2#101"), (Float', "3.14"), (Float', "1.0e-10"), (Float', "16#f.e#e+2")],
      gives Erlang "Number: characters" "[$a, $\\n, $\\\\, $\\x{3A9}, $\"]" [(Char', "$a"), (Char', "$\\n"), (Char', "$\\\\"), (Char', "$\\x{3A9}"), (Char', "$\"")],
      gives Erlang "Atom" "{ok, 'odd atom', a@b, true}" [(Constant, "ok"), (Constant, "'odd atom'"), (Constant, "a@b"), (Constant, "true")],
      gives Erlang "String and Escape Sequences" "\"a\\tb\\x{41}\\^A\"" [(String', "\"a"), (SpecialChar, "\\t"), (String', "b"), (SpecialChar, "\\x{41}\\^A"), (String', "\"")],
      gives Erlang "Triple-Quoted Strings" "X = \"\"\"\n  a \"b\" \\n\n  \"\"\"\nend" [(VerbatimString, "\"\"\""), (VerbatimString, "  a \"b\" \\n"), (VerbatimString, "  \"\"\""), (Keyword, "end")],
      gives Erlang "Triple-Quoted Strings: a longer mark" "\"\"\"\"\n\"\"\"\n\"\"\"\"\nend" [(VerbatimString, "\"\"\"\""), (VerbatimString, "\"\"\""), (VerbatimString, "\"\"\"\""), (Keyword, "end")],
      gives Erlang "Sigil" "~\"a\\n\" ~s(b) ~B[c\\n]" [(String', "~\"a"), (SpecialChar, "\\n"), (String', "\""), (String', "~s(b)"), (VerbatimString, "~B[c\\n]")],
      gives Erlang "Bit Syntax, Map and Record" "<<1:8/little>> #{a => 1} R#item.n" [(Operator, "<<"), (DecVal, "1"), (DecVal, "8"), (Constant, "little"), (Operator, ">>"), (Operator, "=>"), (Variable, "R"), (Constant, "item")],
      gives Erlang "Modules: declarations" "-module(shop).\n-export([low/2]).\n-custom(1)." [(Keyword, "-module"), (Constant, "shop"), (Keyword, "-export"), (Constant, "low"), (Attribute, "-custom")],
      gives Erlang "Modules: documentation" "-moduledoc \"\"\"\nA.\n\"\"\".\n-doc(\"B\")." [(Attribute, "-moduledoc"), (Documentation, "\"\"\""), (Documentation, "A."), (Documentation, "\"\"\""), (Attribute, "-doc"), (Documentation, "\"B\"")],
      gives Erlang "Preprocessor" "-define(LIMIT, 10).\n-ifdef(TEST).\n-endif.\nf() -> {?LIMIT, ??X}." [(Preprocessor, "-define"), (Preprocessor, "LIMIT"), (DecVal, "10"), (Preprocessor, "-ifdef"), (Preprocessor, "-endif"), (Preprocessor, "?LIMIT"), (Preprocessor, "??X")],
      gives Erlang "Types and Function Specifications" "-type items() :: [atom()].\n-spec f(integer()) -> list(term())." [(Keyword, "-type"), (DataType, "items"), (Operator, "::"), (DataType, "atom"), (Keyword, "-spec"), (Function, "f"), (DataType, "integer"), (DataType, "list"), (DataType, "term")],
      gives Erlang "Comments" "a. % if\n%% b" [(Constant, "a"), (Comment, "% if"), (Comment, "%% b")],
      plain Erlang "a minus sign inside an expression" "f(X) -> X -module." ["-module"],
      gives Erlang "an open quoted atom ends with its line" "'a b\nend" [(Constant, "'a b"), (Keyword, "end")],
      gives Erlang "omitted code" "f(X) ->\n    ...\n    case X of" [(Function, "f"), (Operator, "->"), (Operator, "..."), (Keyword, "case"), (Keyword, "of")],
      gives Erlang "Triple-Quoted Strings of eight quotes" "\"\"\"\"\"\"\"\"\n\"\"\" a\n\"\"\"\"\"\"\"\". if" [(VerbatimString, "\"\"\"\"\"\"\"\""), (VerbatimString, "\"\"\" a"), (VerbatimString, "\"\"\"\"\"\"\"\""), (Keyword, "if")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "\"\"\"\n", "~(", "\n-doc(", "<<\""]
