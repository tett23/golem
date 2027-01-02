-- | Julia: the documentation on docs.julialang.org, by the names of its pages.
module JuliaSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Julia"
    [ gives Julia "Keywords" "module A\nconst n = 1\nlet x = begin 2 end\nend" [(Keyword, "module"), (Keyword, "const"), (DecVal, "1"), (Keyword, "let"), (Keyword, "begin"), (DecVal, "2"), (Keyword, "end"), (Keyword, "end")],
      gives Julia "Keywords: control flow" "for i in xs\n  if a continue elseif b return c else break end\nend" [(ControlFlow, "for"), (Keyword, "in"), (ControlFlow, "if"), (ControlFlow, "continue"), (ControlFlow, "elseif"), (ControlFlow, "return"), (ControlFlow, "else"), (ControlFlow, "break"), (Keyword, "end")],
      gives Julia "Keywords: pairs of words and words that depend on the place" "mutable struct A end\nabstract type B end\nf(x::T) where {T} = x isa T" [(Keyword, "mutable struct"), (Keyword, "abstract type"), (Function, "f"), (Keyword, "where"), (Keyword, "isa")],
      plain Julia "words that are names in other places" "type = mutable + abstract; where = outer, public" ["type", "mutable", "abstract", "where", "outer", "public"],
      gives Julia "Keywords: import and using" "using A: b as c\nimport D" [(Import, "using"), (Keyword, "as"), (Import, "import")],
      gives Julia "calls and the names of functions" "function low!(x)\n  y = sqrt(x.n)\nend" [(Keyword, "function"), (Function, "low!"), (Function, "sqrt"), (Keyword, "end")],
      gives Julia "Types" "struct A{T<:Real} <: Any\n  a::Vector{Int64}" [(Keyword, "struct"), (Operator, "<:"), (DataType, "Real"), (Operator, "<:"), (DataType, "Any"), (Operator, "::"), (DataType, "Vector"), (DataType, "Int64")],
      gives Julia "Integers" "10_000 0xff 0b10 0o17 2x^2 1:n" [(DecVal, "10_000"), (BaseN, "0xff"), (BaseN, "0b10"), (BaseN, "0o17"), (DecVal, "2"), (Operator, "^"), (DecVal, "2"), (DecVal, "1"), (Operator, ":")],
      gives Julia "Floating-Point Numbers" "1.5 .5 1. 1e10 2.5f-4 0x1.8p3 Inf NaN32" [(Float', "1.5"), (Float', ".5"), (Float', "1."), (Float', "1e10"), (Float', "2.5f-4"), (Float', "0x1.8p3"), (Constant, "Inf"), (Constant, "NaN32")],
      gives Julia "Characters, and the adjoint" "'a' '\\n' '\\u03a9' '\\'' x' + [1 2]' * y''" [(Char', "'a'"), (Char', "'\\n'"), (Char', "'\\u03a9'"), (Char', "'\\''"), (Operator, "'"), (Operator, "+"), (DecVal, "2"), (Operator, "'"), (Operator, "*"), (Operator, "''")],
      gives Julia "String Literals and Interpolation" "\"a\\t$b $(c[\"d\"] + (1))\\$\" end" [(String', "\"a"), (SpecialChar, "\\t"), (SpecialString, "$b"), (SpecialString, "$("), (String', "\"d\""), (Operator, "+"), (DecVal, "1"), (SpecialString, ")"), (SpecialChar, "\\$"), (String', "\""), (Keyword, "end")],
      gives Julia "Triple-Quoted String Literals" "\"\"\"\na \"b\" $c\n\"\"\" end" [(String', "\"\"\""), (String', "a \"b\" "), (SpecialString, "$c"), (String', "\"\"\""), (Keyword, "end")],
      gives Julia "Non-Standard String Literals" "r\"^\\d+\\\"$\"im raw\"C:\\d\" b\"\\xff\" v\"1.2\" end" [(SpecialString, "r\"^\\d+\\\"$\"im"), (VerbatimString, "raw\"C:\\d\""), (VerbatimString, "b\"\\xff\""), (VerbatimString, "v\"1.2\""), (Keyword, "end")],
      gives Julia "Running External Programs" "`ls -l $f` end" [(SpecialString, "`ls -l $f`"), (Keyword, "end")],
      gives Julia "Metaprogramming: symbols, quotes and macros" "[:a, :end, :(b + 1)]\n@time f()\nx ? y : z" [(Constant, ":a"), (Constant, ":end"), (Operator, ":"), (Operator, "+"), (Preprocessor, "@time"), (Function, "f"), (Operator, "?"), (Operator, ":")],
      gives Julia "Mathematical Operations" "a .+ b ÷ 2 ∈ c |> d => !e ≤ α" [(Operator, ".+"), (Operator, "÷"), (Operator, "∈"), (Operator, "|>"), (Operator, "=>"), (Operator, "!"), (Operator, "≤")],
      gives Julia "Punctuation: comments nest" "#= a #= b =# c\n=# end # d" [(Comment, "#= a #= b =# c"), (Comment, "=#"), (Keyword, "end"), (Comment, "# d")],
      gives Julia "values" "true && nothing === missing" [(Constant, "true"), (Operator, "&&"), (Constant, "nothing"), (Operator, "==="), (Constant, "missing")],
      gives Julia "an open string goes on to the end" "x = \"a\nend" [(Operator, "="), (String', "\"a"), (String', "end")],
      gives Julia "omitted code" "function f(x)\n    ...\nend" [(Keyword, "function"), (Function, "f"), (Operator, "..."), (Keyword, "end")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["#=", "\"$(", "\"\"\"$((", "(", "`$("]
