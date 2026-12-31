-- | Makefiles, as the GNU Make Manual describes them.
module MakefileSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Makefile"
    [ gives Makefile "comments go on after a backslash" "# a \\\n b\nX = 1 # c" [(Comment, "# a \\"), (Comment, " b"), (Variable, "X"), (Operator, "="), (Comment, "# c")],
      gives Makefile "an escaped # begins no comment" "X = a\\#b # c" [(SpecialChar, "\\#"), (Comment, "# c")],
      gives Makefile "a rule and its recipe" "prog: main.o | build\n\t@cc -o $@ $^" [(Function, "prog"), (Operator, ":"), (Operator, "|"), (Operator, "@"), (Variable, "$@"), (Variable, "$^")],
      gives Makefile "a recipe on the line of the rule" "%.o: %.c ; $(CC) -c $<" [(Function, "%.o"), (Operator, ":"), (Variable, "$(CC)"), (Variable, "$<")],
      gives Makefile "4.9: special targets" ".PHONY: all\n.c.o:" [(BuiltIn, ".PHONY"), (Operator, ":"), (Function, ".c.o"), (Operator, ":")],
      gives Makefile "5.1: the shell reads strings and comments" "\techo \"a $(X) # b\" $$HOME # c" [(String', "\"a "), (Variable, "$(X)"), (String', " # b\""), (SpecialChar, "$$"), (Comment, "# c")],
      gives Makefile "5.5: the prefixes of a recipe line" "\t-rm x\n\t+@y" [(Operator, "-"), (Operator, "+@")],
      gives Makefile "6.1: references" "X = $(A) ${B} $C $(D_$(E))" [(Variable, "X"), (Variable, "$(A)"), (Variable, "${B}"), (Variable, "$C"), (Variable, "$(D_$(E))")],
      gives Makefile "6.3.1: a substitution reference" "O = $(S:.c=.o)" [(Variable, "$(S"), (Operator, ":"), (Operator, "="), (Variable, ")")],
      gives Makefile "6.5: the assignments" "A := 1\nB ?= 2\nC += 3\nD != ls\nE ::= 5" [(Variable, "A"), (Operator, ":="), (Variable, "B"), (Operator, "?="), (Variable, "C"), (Operator, "+="), (Variable, "D"), (Operator, "!="), (Variable, "E"), (Operator, "::=")],
      gives Makefile "6.8: define" "define run =\necho $(1)\nendef" [(Keyword, "define"), (Variable, "run"), (Operator, "="), (Variable, "$(1)"), (Keyword, "endef")],
      gives Makefile "6.11: a variable of a target" "prog: private CFLAGS += -g" [(Function, "prog"), (Keyword, "private"), (Variable, "CFLAGS"), (Operator, "+=")],
      gives Makefile "7.2: conditionals" "ifeq ($(CC),gcc)\n  X = 1\nelse ifneq \"$(A)\" 'b'\nelse\nendif" [(ControlFlow, "ifeq"), (Variable, "$(CC)"), (Variable, "X"), (ControlFlow, "else"), (ControlFlow, "ifneq"), (String', "\""), (Variable, "$(A)"), (String', "\""), (String', "'b'"), (ControlFlow, "else"), (ControlFlow, "endif")],
      gives Makefile "8.1: function calls nest" "O = $(patsubst %.c,%.o,$(wildcard *.c))" [(Variable, "$("), (BuiltIn, "patsubst"), (Variable, "$("), (BuiltIn, "wildcard"), (Variable, "))")],
      gives Makefile "8.1: call" "$(call run,(a),b)" [(Variable, "$("), (BuiltIn, "call"), (Function, "run"), (Variable, ")")],
      gives Makefile "A: directives" "-include $(D)\noverride X = 1\nexport PATH\nvpath %.c src" [(Keyword, "-include"), (Variable, "$(D)"), (Keyword, "override"), (Variable, "X"), (Keyword, "export"), (Keyword, "vpath")],
      gives Makefile "A: a variable with the name of a directive" "include = 1" [(Variable, "include"), (Operator, "=")],
      gives Makefile "an open reference ends with the line" "X = $(A\nY = \"b" [(Variable, "$(A"), (Variable, "Y"), (Operator, "=")],
      plain Makefile "an excerpt with omissions" "all:\n    ...\n    cp a: b" ["...", "cp a"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["$(", "${", "$(if (", "\t\"", "a:"]
