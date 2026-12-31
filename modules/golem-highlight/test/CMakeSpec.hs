-- | CMake, as cmake-language(7) describes the source files.
module CMakeSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "CMake"
    [ gives CMake "Command Invocations: commands in any case" "project(Demo C)\nMESSAGE (STATUS hi)\nmy_fn(a)" [(BuiltIn, "project"), (BuiltIn, "MESSAGE"), (Function, "my_fn")],
      plain CMake "Command Invocations: a command name among the arguments" "set(message list (file) x)" ["message", "list", "file"],
      gives CMake "Control Structures" "foreach(i RANGE 3)\n  break()\nendforeach()" [(ControlFlow, "foreach"), (DecVal, "3"), (ControlFlow, "break"), (ControlFlow, "endforeach")],
      gives CMake "Function: a definition" "function(f x)\nendfunction()" [(Keyword, "function"), (Keyword, "endfunction")],
      gives CMake "if: tests and operators" "if(NOT (A AND ${V} VERSION_LESS 1.2))\nelseif(DEFINED ENV{X})" [(ControlFlow, "if"), (Keyword, "NOT"), (Keyword, "AND"), (Variable, "${V}"), (Keyword, "VERSION_LESS"), (DecVal, "1.2"), (ControlFlow, "elseif"), (Keyword, "DEFINED")],
      plain CMake "if: the tests are words of a condition only" "set(X AND TARGETS)" ["AND", "TARGETS"],
      gives CMake "if: constants" "option(X \"d\" ON)\nset(Y false)" [(String', "\"d\""), (Constant, "ON"), (Constant, "false")],
      gives CMake "Bracket Argument" "set(T [=[\n${a} \\n ]] b\n]=] c)" [(VerbatimString, "[=["), (VerbatimString, "${a} \\n ]] b"), (VerbatimString, "]=]")],
      gives CMake "Bracket Argument: eight equals signs" "set(T [========[a]=======]b]========] c)" [(VerbatimString, "[========[a]=======]b]========]")],
      gives CMake "Bracket Argument: an open one goes on to the end" "set(T [[a\nb)" [(VerbatimString, "[[a"), (VerbatimString, "b)")],
      gives CMake "Quoted Argument: references and escapes" "set(X \"a ${b}/c\\n\\\"d\")" [(String', "\"a "), (Variable, "${b}"), (String', "/c"), (SpecialChar, "\\n\\\""), (String', "d\"")],
      gives CMake "Unquoted Argument: escapes and lists" "set(X a\\;b;${c})" [(SpecialChar, "\\;"), (Variable, "${c}")],
      plain CMake "Unquoted Argument: a number is a whole element" "set(X a1 ${b}2 3d off_x)" ["1", "2", "3", "off"],
      gives CMake "Variable References: they nest" "f(${a_${b}_c} $ENV{HOME} $CACHE{d})" [(Function, "f"), (Variable, "${a_${b}_c}"), (Variable, "$ENV{HOME}"), (Variable, "$CACHE{d}")],
      gives CMake "generator expressions" "f($<$<CONFIG:Debug>:${x}> \"$<BOOL:y>\")" [(SpecialString, "$<$<CONFIG"), (SpecialString, ">"), (Variable, "${x}"), (SpecialString, ">"), (String', "\""), (SpecialString, "$<BOOL"), (String', ":y"), (SpecialString, ">"), (String', "\"")],
      gives CMake "Comments" "#[[ a\nb ]] set(X) # c\nf(a # d\n)" [(Comment, "#[[ a"), (Comment, "b ]]"), (BuiltIn, "set"), (Comment, "# c"), (Function, "f"), (Comment, "# d")],
      gives CMake "an excerpt inside the arguments, and an open command" "  \"a b\" ${c})\nif(x" [(String', "\"a b\""), (Variable, "${c}"), (ControlFlow, "if")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "f(", "if(", "${", "$<", "\"$<", "[=["]
