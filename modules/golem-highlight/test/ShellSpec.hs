{- | The tokens of the shells, from the Shell Command Language of POSIX.1-2024, the Bash Reference Manual 5.3 and the Zsh manual.
The names of the tests are the sections.
-}
module ShellSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Shell"
    [ gives
        Shell
        "POSIX 2.4 Reserved Words: at the start of a command"
        "if true; then\n  echo if\nfi\n"
        [(ControlFlow, "if"), (Function, "true"), (Keyword, ";"), (ControlFlow, "then"), (BuiltIn, "echo"), (ControlFlow, "fi")],
      plain
        Shell
        "POSIX 2.4 Reserved Words: not as an argument"
        "echo if then done"
        ["if", "then", "done"],
      gives
        Shell
        "POSIX 2.4 Reserved Words: a word that only begins with one is a name"
        "done_all x"
        [(Extension, "done_all")],
      gives
        Shell
        "POSIX 2.9.1.4 Command Search: a special built-in, a standard utility, another command"
        "cd build && mkdir -p out && golem build"
        [(BuiltIn, "cd"), (Keyword, "&&"), (Function, "mkdir"), (Attribute, "-p"), (Keyword, "&&"), (Extension, "golem")],
      plain
        Shell
        "POSIX 2.9.1 Simple Commands: the arguments"
        "golem build book.gm"
        ["build", "book.gm"],
      gives
        Shell
        "a prompt: $ alone is a word, and what follows are its arguments"
        "$ golem build --target pdf"
        [(Extension, "$"), (Attribute, "--target")],
      plain
        Shell
        "a prompt: the command after it"
        "$ golem build --target pdf"
        ["golem", "pdf"],
      gives
        Shell
        "XBD 12.2 Utility Syntax Guidelines: options"
        "ls -l --color=auto -- -"
        [(Function, "ls"), (Attribute, "-l"), (Attribute, "--color"), (Operator, "="), (Attribute, "--")],
      gives
        Shell
        "POSIX 2.2.1 Escape Character"
        "echo a\\ b \\\n  c"
        [(SpecialChar, "\\ "), (SpecialChar, "\\")],
      gives
        Shell
        "POSIX 2.2.1 Escape Character: a command that goes on after its assignments"
        "A=1 \\\n  B=2 \\\n  sort -u"
        [(Variable, "A"), (Operator, "="), (SpecialChar, "\\"), (Variable, "B"), (Operator, "="), (SpecialChar, "\\"), (Function, "sort"), (Attribute, "-u")],
      gives
        Shell
        "POSIX 2.2.2 Single-Quotes: a backslash is no escape"
        "echo 'a\\' b"
        [(String', "'a\\'")],
      gives
        Shell
        "POSIX 2.2.3 Double-Quotes"
        "echo \"a $x \\\" $(pwd) \\n\""
        [(String', "\"a "), (Variable, "$x"), (String', " "), (SpecialChar, "\\\""), (String', " "), (Variable, "$("), (BuiltIn, "pwd"), (Variable, ")"), (String', " \\n\"")],
      gives
        Shell
        "POSIX 2.2.4 Dollar-Single-Quotes"
        "echo $'a\\tb\\x41'"
        [(String', "$'a"), (SpecialChar, "\\t"), (String', "b"), (SpecialChar, "\\x41"), (String', "'")],
      gives
        Shell
        "POSIX 2.2.2: an open quote goes on to the end of the code"
        "echo 'a\nb"
        [(String', "'a"), (String', "b")],
      gives
        Shell
        "POSIX 2.3 Token Recognition: a comment"
        "x # one\n# two"
        [(Comment, "# one"), (Comment, "# two")],
      plain
        Shell
        "POSIX 2.3 Token Recognition: # within a word"
        "echo a#b http://x/#y"
        ["#"],
      gives
        Shell
        "POSIX 2.5.2 Special Parameters"
        "echo $? $# $@ $1 ${10} $$"
        [(Variable, "$?"), (Variable, "$#"), (Variable, "$@"), (Variable, "$1"), (Variable, "${10}"), (Variable, "$$")],
      gives
        Shell
        "POSIX 2.6.2 Parameter Expansion"
        "echo ${x:-word} ${x%.*} ${#x}"
        [(Variable, "${x"), (Operator, ":-"), (Variable, "}"), (Variable, "${x"), (Operator, "%"), (Preprocessor, "*"), (Variable, "}"), (Variable, "${"), (Operator, "#"), (Variable, "x}")],
      gives
        Shell
        "Bash 3.5.3 Shell Parameter Expansion: substring and replacement"
        "echo ${x:1:2} ${x//a/b} ${a[@]}"
        [(Variable, "${x"), (Operator, ":"), (DecVal, "1"), (Operator, ":"), (DecVal, "2"), (Variable, "}"), (Variable, "${x"), (Operator, "//"), (Operator, "/"), (Variable, "}"), (Variable, "${a"), (Operator, "[@]"), (Variable, "}")],
      gives
        Shell
        "POSIX 2.6.3 Command Substitution"
        "a=$(ls -l) b=`date`"
        [(Variable, "a"), (Operator, "="), (Variable, "$("), (Function, "ls"), (Attribute, "-l"), (Variable, ")"), (Variable, "b"), (Operator, "="), (Keyword, "`"), (Function, "date"), (Keyword, "`")],
      gives
        Shell
        "POSIX 2.6.4 Arithmetic Expansion"
        "echo $((n * 2 + 0x1F))"
        [(Variable, "$((n"), (Operator, "*"), (DecVal, "2"), (Operator, "+"), (BaseN, "0x1F"), (Variable, "))")],
      gives
        Shell
        "POSIX 2.7 Redirection"
        "make >out 2>&1 <in"
        [(Function, "make"), (Operator, ">"), (DecVal, "2"), (Operator, ">&"), (DecVal, "1"), (Operator, "<")],
      gives
        Shell
        "POSIX 2.7.4 Here-Document"
        "cat <<EOF >out\na $x \"b\"\nEOF\nls"
        [(Function, "cat"), (Operator, "<<EOF"), (Operator, ">"), (String', "a "), (Variable, "$x"), (String', " \"b\""), (Operator, "EOF"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.7.4 Here-Document: a quoted delimiter"
        "cat <<'EOF' | sort\na $x\nEOF\nls"
        [(Operator, "<<'EOF'"), (Keyword, "|"), (Function, "sort"), (String', "a $x"), (Operator, "EOF"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.7.4 Here-Document: leading tabs"
        "cat <<-END\n\ta\n\tEND\nls"
        [(Operator, "<<-END"), (String', "\ta"), (Operator, "\tEND"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.7.4 Here-Document: two on a line"
        "cat <<A; cat <<B\n1\nA\n2\nB\nls"
        [(Operator, "<<A"), (Keyword, ";"), (Function, "cat"), (Operator, "<<B"), (String', "1"), (Operator, "A"), (String', "2"), (Operator, "B"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.7.4 Here-Document: in a substitution"
        "x=$(cat <<EOF\na\nEOF\n)\nls"
        [(Variable, "$("), (Function, "cat"), (Operator, "<<EOF"), (String', "a"), (Operator, "EOF"), (Variable, ")"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.7.4 Here-Document: without its end"
        "cat <<EOF\na\nb"
        [(Operator, "<<EOF"), (String', "a"), (String', "b")],
      gives
        Shell
        "Bash 3.6.7 Here Strings"
        "cat <<< \"$x\""
        [(Function, "cat"), (Operator, "<<<"), (String', "\""), (Variable, "$x"), (String', "\"")],
      gives
        Shell
        "POSIX 2.9.1.2 Variable Assignments"
        "LANG=C sort"
        [(Variable, "LANG"), (Operator, "="), (Function, "sort")],
      gives
        Shell
        "Bash 6.7 Arrays"
        "a=(x \"y\")\na[0]+=z"
        [(Variable, "a"), (Operator, "="), (Variable, "("), (String', "\"y\""), (Variable, ")"), (Variable, "a"), (Operator, "["), (DecVal, "0"), (Operator, "]+=")],
      gives
        Shell
        "Bash 4.2 Bash Builtin Commands: the names of declare and local"
        "local n=1 m\nexport PATH"
        [(BuiltIn, "local"), (Variable, "n"), (Operator, "="), (Variable, "m"), (BuiltIn, "export"), (Variable, "PATH")],
      gives
        Shell
        "POSIX 2.9.4.2 The for Loop"
        "for f in a *.c; do echo $f; done"
        [(ControlFlow, "for"), (Variable, "f"), (Keyword, "in"), (Preprocessor, "*"), (Keyword, ";"), (ControlFlow, "do"), (BuiltIn, "echo"), (Variable, "$f"), (Keyword, ";"), (ControlFlow, "done")],
      gives
        Shell
        "POSIX 2.9.4.3 Case Conditional Construct"
        "case $x in\n  a|b*) ls ;;\n  *) return 1 ;;\nesac\nls"
        [(ControlFlow, "case"), (Variable, "$x"), (Keyword, "in"), (SpecialString, "a"), (Keyword, "|"), (SpecialString, "b"), (Preprocessor, "*"), (Keyword, ")"), (Function, "ls"), (ControlFlow, ";;"), (Preprocessor, "*"), (Keyword, ")"), (ControlFlow, "return"), (DecVal, "1"), (ControlFlow, ";;"), (ControlFlow, "esac"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.9.5 Function Definition Command"
        "greet() { ls; }"
        [(Function, "greet()"), (Keyword, "{"), (Function, "ls"), (Keyword, ";"), (Keyword, "}")],
      gives
        Shell
        "Bash 3.3 Shell Functions"
        "function greet { ls; }"
        [(Keyword, "function"), (Function, "greet"), (Keyword, "{"), (Function, "ls")],
      gives
        Shell
        "Bash 3.2.5.2 Conditional Constructs: [["
        "if [[ -f $x && $y =~ ^a+$ ]]; then"
        [(ControlFlow, "if"), (Keyword, "[["), (Other, "-f"), (Variable, "$x"), (Keyword, "&&"), (Variable, "$y"), (Other, "=~"), (SpecialString, "^a+$"), (Keyword, "]];"), (ControlFlow, "then")],
      gives
        Shell
        "POSIX test: the brackets and the operators"
        "[ -z \"$x\" ] && [ 1 -lt 2 ]"
        [(BuiltIn, "["), (Other, "-z"), (String', "\""), (Variable, "$x"), (String', "\""), (BuiltIn, "]"), (Keyword, "&&"), (BuiltIn, "["), (Other, "-lt"), (BuiltIn, "]")],
      gives
        Shell
        "Bash 3.2.5.2 Conditional Constructs: (("
        "((i++)); for ((i = 0; i < 3; i++)); do"
        [(Keyword, "(("), (Variable, "i"), (Operator, "++"), (Keyword, "));"), (ControlFlow, "for"), (Keyword, "(("), (Variable, "i"), (Operator, "="), (DecVal, "0"), (Keyword, ";"), (Variable, "i"), (Operator, "<"), (DecVal, "3")],
      gives
        Shell
        "Bash 3.5.6 Process Substitution"
        "diff <(ls a) b"
        [(Function, "diff"), (Operator, "<("), (Function, "ls"), (Operator, ")")],
      gives
        Shell
        "POSIX 2.14 Pattern Matching Notation"
        "ls [a-z]*.?"
        [(Function, "ls"), (SpecialString, "[a-z]"), (Preprocessor, "*"), (Preprocessor, "?")],
      gives
        Shell
        "Zsh 6.5 Reserved Words"
        "foreach x (a b)\nend\nautoload -U colors"
        [(ControlFlow, "foreach"), (ControlFlow, "end"), (BuiltIn, "autoload"), (Attribute, "-U")],
      gives
        Shell
        "left out code"
        "if [ -f a ]; then\n  ...\nfi"
        [(ControlFlow, "if"), (BuiltIn, "["), (Other, "-f"), (BuiltIn, "]"), (Keyword, ";"), (ControlFlow, "then"), (ControlFlow, "fi")],
      gives
        Shell
        "left out code: in a case"
        "case $x in\n  ...\nesac\nls"
        [(ControlFlow, "case"), (Keyword, "in"), (ControlFlow, "esac"), (Function, "ls")],
      gives
        Shell
        "POSIX 2.3 Token Recognition: a comment after a redirection without its word"
        "x <a>  # b"
        [(Extension, "x"), (Operator, "<"), (Operator, ">"), (Comment, "# b")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["$(", "${", "`", "((", "\"$(", "case a in ", "{ ( "]
