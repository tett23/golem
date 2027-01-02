-- | R: the R Language Definition and the help pages of the package base.
module RSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "R"
    [ gives R "Reserved: control" "if (a) b else for (i in x) next" [(ControlFlow, "if"), (ControlFlow, "else"), (ControlFlow, "for"), (ControlFlow, "in"), (ControlFlow, "next")],
      gives R "Reserved: functions and their arguments" "function(...) ..1" [(Keyword, "function"), (Keyword, "..."), (Keyword, "..1")],
      gives R "Reserved: constants" "c(TRUE, NA_real_, NA, NULL)" [(Function, "c"), (Constant, "TRUE"), (Constant, "NA_real_"), (Constant, "NA"), (Constant, "NULL")],
      plain R "10.3.2 Identifiers: a longer name is no reserved word" "if.x <- in_y + .z" ["if", "in_y", ".z"],
      gives R "NumericConstants" "1 10L 2.5 .5e-3 3i 1e6L" [(DecVal, "1"), (DecVal, "10L"), (Float', "2.5"), (Float', ".5e-3"), (Float', "3i"), (Float', "1e6L")],
      gives R "NumericConstants: hexadecimal" "0xFL + 0x1.1p1" [(BaseN, "0xFL"), (Operator, "+"), (BaseN, "0x1.1p1")],
      gives R "Quotes: escapes" "\"a\\n\\u{3bb}b\" 'c\\''" [(String', "\"a"), (SpecialChar, "\\n\\u{3bb}"), (String', "b\""), (String', "'c"), (SpecialChar, "\\'"), (String', "'")],
      gives R "Quotes: a string that is not closed goes on" "\"a\nb" [(String', "\"a"), (String', "b")],
      gives R "Quotes: raw strings" "r\"(a\\b)\" + R'--[c]-']--'" [(VerbatimString, "r\"(a\\b)\""), (Operator, "+"), (VerbatimString, "R'--[c]-']--'")],
      gives R "Quotes: a raw string with ten dashes" "r\"----------(a)---------\")----------\" + 1" [(VerbatimString, "r\"----------(a)---------\")----------\""), (Operator, "+"), (DecVal, "1")],
      gives R "Quotes: a raw string that is not closed" "r\"{a\n1" [(VerbatimString, "r\"{a"), (VerbatimString, "1")],
      gives R "Quotes: names in backticks" "`x y` <- 1" [(Variable, "`x y`"), (Operator, "<-"), (DecVal, "1")],
      gives R "10.3.4 Special operators" "a %in% b %% 2" [(Operator, "%in%"), (Operator, "%%"), (DecVal, "2")],
      gives R "Syntax: operators" "x <<- a$b |> stats::sd()" [(Operator, "<<-"), (Operator, "$"), (Operator, "|>"), (Operator, "::"), (Function, "sd")],
      gives R "Syntax: the short form of function" "\\(x) x^2" [(Keyword, "\\"), (Operator, "^"), (DecVal, "2")],
      gives R "the names of arguments" "f(a = 1,\n  b.c = 2, d == 3)" [(Function, "f"), (Attribute, "a"), (Operator, "="), (Attribute, "b.c"), (Operator, "="), (Operator, "==")],
      gives R "10.2 Comments" "x # \"a\ny" [(Comment, "# \"a")],
      plain R "names and brackets have no kind" "x[[y]] {z}" ["x", "[", "y", "{", "z"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "[", "{", "r\"(", "`"]
