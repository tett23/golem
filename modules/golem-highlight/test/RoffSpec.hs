{- | The tokens of roff, from groff(7) of groff 1.25
(https://man7.org/linux/man-pages/man7/groff.7.html). The names of the tests
are what it tells of.
-}
module RoffSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Roff"
    [ gives
        Roff
        "requests and macros"
        ".br\n.  sp 2\n'in 1.5i\n.PP\n.so a.ms"
        [(Keyword, ".br"), (Keyword, ".  sp"), (DecVal, "2"), (Keyword, "'in"), (Float', "1.5i"), (Function, ".PP"), (Import, ".so")],
      plain
        Roff
        "a name starts a line, and is a whole word"
        "see .br here\n.brx"
        [" .br", "here"],
      gives
        Roff
        "a request is the whole word"
        ".brx"
        [(Function, ".brx")],
      gives
        Roff
        "comments"
        ".\\\" one\ntext \\\" two\n.br \\\" three\n\\# four"
        [(Comment, ".\\\" one"), (Comment, "\\\" two"), (Keyword, ".br"), (Comment, "\\\" three"), (Comment, "\\# four")],
      gives
        Roff
        "the definition of a macro"
        ".de Px\n. sp \\\\n(PDu\n.ft \\\\$1\n.."
        [(Keyword, ".de"), (Function, "Px"), (Keyword, ". sp"), (Variable, "\\\\n(PD"), (Keyword, ".ft"), (Variable, "\\\\$1"), (Keyword, "..")],
      gives
        Roff
        "the macro that ends a definition"
        ".de Px Qx\n.Qx"
        [(Keyword, ".de"), (Function, "Px"), (Function, "Qx"), (Function, ".Qx")],
      gives
        Roff
        "ig without a name goes on to .."
        ".ig\n.if a\n...\n..\n.br"
        [(Keyword, ".ig"), (Comment, ".if a"), (Comment, "..."), (Keyword, ".."), (Keyword, ".br")],
      gives
        Roff
        "ig with a name goes on to that macro"
        ".ig XX\n..\n.XXX\n.XX\n.br"
        [(Keyword, ".ig"), (Function, "XX"), (Comment, ".."), (Comment, ".XXX"), (Function, ".XX"), (Keyword, ".br")],
      gives
        Roff
        "an open ig goes on to the end of the code"
        ".ig\na\n.br"
        [(Keyword, ".ig"), (Comment, "a"), (Comment, ".br")],
      gives
        Roff
        "strings and registers"
        ".ds Ti a \"b\" \\*[Hd]\n.nr PD +1v\n\\n+(ab \\n[.$] \\*x"
        [(Keyword, ".ds"), (Variable, "Ti"), (Variable, "\\*[Hd]"), (Keyword, ".nr"), (Variable, "PD"), (Operator, "+"), (DecVal, "1v"), (Variable, "\\n+(ab"), (Variable, "\\n[.$]"), (Variable, "\\*x")],
      gives
        Roff
        "quoted arguments"
        ".B \"two \\fIwords\\fP\" \"a\"\"b\""
        [(Function, ".B"), (String', "\"two "), (Other, "\\fI"), (String', "words"), (Other, "\\fP"), (String', "\""), (String', "\"a\"\"b\"")],
      gives
        Roff
        "conditions and what is after them"
        ".if t .ft B\n.ie !\\n(.$>=2 \\{\\\n.  br\\}\n.el .sp"
        [(ControlFlow, ".if"), (Keyword, "t"), (Keyword, ".ft"), (ControlFlow, ".ie"), (Operator, "!"), (Variable, "\\n(.$"), (Operator, ">="), (DecVal, "2"), (SpecialChar, "\\{\\"), (Keyword, ".  br"), (SpecialChar, "\\}"), (ControlFlow, ".el"), (Keyword, ".sp")],
      gives
        Roff
        "a comparison of strings, with any delimiter"
        ".if '\\*[.T]'ps' .br\n.if \"a b\"c\" .sp"
        [(ControlFlow, ".if"), (String', "'"), (Variable, "\\*[.T]"), (String', "'ps'"), (Keyword, ".br"), (ControlFlow, ".if"), (String', "\"a b\"c\""), (Keyword, ".sp")],
      gives
        Roff
        "escapes of characters, fonts and sizes"
        "a\\(em \\[bu]\\- \\fBb\\fP \\f[CR]c \\s+2d\\s0 \\s12e \\m[red]f"
        [(SpecialChar, "\\(em"), (SpecialChar, "\\[bu]\\-"), (Other, "\\fB"), (Other, "\\fP"), (Other, "\\f[CR]"), (Other, "\\s+2"), (Other, "\\s0"), (Other, "\\s12"), (Other, "\\m[red]")],
      gives
        Roff
        "escapes with a delimiter of the writer, one within another"
        "\\h'1i+\\w\"ab\"u'c \\D!l 1 2!"
        [(SpecialChar, "\\h'"), (DecVal, "1i"), (SpecialChar, "\\w\""), (SpecialChar, "\""), (SpecialChar, "'"), (SpecialChar, "\\D!"), (DecVal, "1"), (DecVal, "2"), (SpecialChar, "!")],
      gives
        Roff
        "what is open ends with the line"
        ".B \"a\n.br\n\\h'1i\n.br"
        [(String', "\"a"), (Keyword, ".br"), (SpecialChar, "\\h'"), (DecVal, "1i"), (Keyword, ".br")]
    ]

opens :: [Text]
opens = ["\\h'", ".if t ", "\\[", ".ig x\n", "\\n["]
