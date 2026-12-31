-- | Elixir: the syntax reference, the operators reference and the page of the sigils.
module ElixirSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Elixir"
    [ gives Elixir "reserved words" "fn a when a and not b -> c end" [(Keyword, "fn"), (Keyword, "when"), (Keyword, "and"), (Keyword, "not"), (Operator, "->"), (Keyword, "end")],
      gives Elixir "control flow" "if a do\n  raise b\nelse\n  case c do" [(ControlFlow, "if"), (Keyword, "do"), (ControlFlow, "raise"), (ControlFlow, "else"), (ControlFlow, "case"), (Keyword, "do")],
      gives Elixir "definitions and their names" "defmodule A.B do\n  def low?(n), do: n\n  defp f do" [(Keyword, "defmodule"), (Keyword, "do"), (Keyword, "def"), (Function, "low?"), (Attribute, "do:"), (Keyword, "defp"), (Function, "f"), (Keyword, "do")],
      gives Elixir "alias, import, require and use" "use A\nimport B, only: [c: 1]" [(Import, "use"), (Import, "import"), (Attribute, "only:"), (Attribute, "c:"), (DecVal, "1")],
      gives Elixir "Kernel, and calls" "is_nil(hd(a)) |> Enum.map(f(b))" [(BuiltIn, "is_nil"), (BuiltIn, "hd"), (Operator, "|>"), (Function, "map"), (Function, "f")],
      plain Elixir "a name that begins with a reserved word, and a field" "ending = item.end + do_it + in?" ["end", "do", "in"],
      gives Elixir "numbers" "1_000 0xFF 0b10 0o17 3.14 1.0e-10 1..5" [(DecVal, "1_000"), (BaseN, "0xFF"), (BaseN, "0b10"), (BaseN, "0o17"), (Float', "3.14"), (Float', "1.0e-10"), (DecVal, "1"), (Operator, ".."), (DecVal, "5")],
      gives Elixir "atoms" "{:ok, :low?, :\"a b\", :++, nil, true}" [(Constant, ":ok"), (Constant, ":low?"), (Constant, ":\"a b\""), (Constant, ":++"), (Constant, "nil"), (Constant, "true")],
      gives Elixir "strings" "\"a\\n#{b <> \"c\"}d\" 'e'" [(String', "\"a"), (SpecialChar, "\\n"), (SpecialString, "#{"), (Operator, "<>"), (String', "\"c\""), (SpecialString, "}"), (String', "d\""), (String', "'e'")],
      gives Elixir "a brace inside an interpolation" "\"#{%{a: 1}}b\" end" [(SpecialString, "#{"), (Operator, "%"), (Attribute, "a:"), (DecVal, "1"), (SpecialString, "}"), (String', "b\""), (Keyword, "end")],
      gives Elixir "heredocs" "\"\"\"\na \"b\" #{c}\n\"\"\" end" [(String', "\"\"\""), (String', "a \"b\" "), (SpecialString, "#{"), (SpecialString, "}"), (String', "\"\"\""), (Keyword, "end")],
      gives Elixir "characters" "[?a, ?\\n, ?\\s, ?\"]" [(Char', "?a"), (Char', "?\\n"), (Char', "?\\s"), (Char', "?\"")],
      gives Elixir "sigils" "~w(a b)a ~s|c#{d}\\t| ~D[2027-01-01]" [(String', "~w(a b)a"), (String', "~s|c"), (SpecialString, "#{"), (SpecialString, "}"), (SpecialChar, "\\t"), (String', "|"), (VerbatimString, "~D[2027-01-01]")],
      gives Elixir "sigils in upper case have neither escapes nor interpolation" "~S(a #{b} \\n) end" [(VerbatimString, "~S(a #{b} \\n)"), (Keyword, "end")],
      gives Elixir "regular expressions" "~r/^(\\d+)\\/$/iu end" [(SpecialString, "~r/^(\\d+)\\/$/iu"), (Keyword, "end")],
      gives Elixir "module attributes" "@limit 10\n@spec f(t) :: t" [(Attribute, "@limit"), (DecVal, "10"), (Attribute, "@spec"), (Function, "f"), (Operator, "::")],
      gives Elixir "documentation" "@moduledoc \"\"\"\nA #{:b}.\n\"\"\"\n@doc \"C\"\n@doc false" [(Attribute, "@moduledoc"), (Documentation, "\"\"\""), (Documentation, "A "), (SpecialString, "#{"), (Constant, ":b"), (SpecialString, "}"), (Documentation, "."), (Documentation, "\"\"\""), (Attribute, "@doc"), (Documentation, "\"C\""), (Attribute, "@doc"), (Constant, "false")],
      gives Elixir "captures and default arguments" "&(&1 + &2)\ndef f(a \\\\ 1) # b" [(Operator, "&"), (Variable, "&1"), (Operator, "+"), (Variable, "&2"), (Keyword, "def"), (Function, "f"), (Operator, "\\\\"), (DecVal, "1"), (Comment, "# b")],
      gives Elixir "an open string goes on to the end" "x = \"a\nend" [(Operator, "="), (String', "\"a"), (String', "end")],
      gives Elixir "omitted code" "def f do\n  ...\nend" [(Keyword, "def"), (Function, "f"), (Keyword, "do"), (Operator, "..."), (Keyword, "end")],
      gives Elixir "code points" "?a ?\\n ?\" nil" [(Char', "?a"), (Char', "?\\n"), (Char', "?\""), (Constant, "nil")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["\"#{", "~r/#{", "\"#{{", "~w(", "'"]
