{- | The tokens of manuals, from mdoc(7), man(7) and roff(7) of mandoc
(https://mandoc.bsd.lv/man/). The names of the tests are the sections.
-}
module MandocSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Mandoc"
    [ gives
        Mandoc
        "mdoc, MACRO OVERVIEW"
        ".Dd January 1, 2027\n.Dt LS 1\n.Os\n.Sh NAME"
        [(Function, ".Dd"), (DecVal, "2027"), (Function, ".Dt"), (DecVal, "1"), (Function, ".Os"), (Function, ".Sh")],
      gives
        Mandoc
        "mdoc, MACRO SYNTAX: callable macros"
        ".Op Fl w Ar file\n.It Fl n"
        [(Function, ".Op"), (Function, "Fl"), (Function, "Ar"), (Function, ".It"), (Function, "Fl")],
      plain
        Mandoc
        "mdoc, MACRO SYNTAX: a macro that is not callable, one after \\&, one after a macro that is not parsed, and one in a text"
        ".Fl Sh\n.Op \\&Fl O\n.Nd Ar b\nPa c"
        ["Sh", "Fl O", "Ar", "Pa"],
      gives
        Mandoc
        "mdoc, MACRO REFERENCE: the options of Bl"
        ".Bl -tag -width \"-n\" -compact\n.El"
        [(Function, ".Bl"), (Attribute, "-tag"), (Attribute, "-width"), (String', "\"-n\""), (Attribute, "-compact"), (Function, ".El")],
      gives
        Mandoc
        "mdoc, MACRO SYNTAX: quoted arguments"
        ".Fn \"int main\" \"int argc\""
        [(Function, ".Fn"), (String', "\"int main\""), (String', "\"int argc\"")],
      gives
        Mandoc
        "man, MACRO OVERVIEW"
        ".TH LS 1 \"2027-01-01\"\n.SH NAME\nls \\- list\n.BR cat (1)"
        [(Function, ".TH"), (DecVal, "1"), (String', "\"2027-01-01\""), (Function, ".SH"), (SpecialChar, "\\-"), (Function, ".BR")],
      gives
        Mandoc
        "roff, REQUEST REFERENCE"
        ".br\n.if n .sp 1\n.so a.1"
        [(Keyword, ".br"), (ControlFlow, ".if"), (Keyword, "n"), (Keyword, ".sp"), (DecVal, "1"), (Import, ".so")],
      gives
        Mandoc
        "roff, Comments"
        ".\\\" $Id$\n.Nm \\\" a"
        [(Comment, ".\\\" $Id$"), (Function, ".Nm"), (Comment, "\\\" a")],
      gives
        Mandoc
        "roff, ig: the macro of its end"
        ".ig Xx\n.Sh A\n..\n.Xx\n.Pp"
        [(Keyword, ".ig"), (Function, "Xx"), (Comment, ".Sh A"), (Comment, ".."), (Function, ".Xx"), (Function, ".Pp")],
      gives
        Mandoc
        "roff, escapes"
        "\\fBa\\fP \\*(Ba \\(bu \\e"
        [(Other, "\\fB"), (Other, "\\fP"), (Variable, "\\*(Ba"), (SpecialChar, "\\(bu"), (SpecialChar, "\\e")],
      gives
        Mandoc
        "an open quote ends with the line"
        ".Fn \"a\n.Pp"
        [(Function, ".Fn"), (String', "\"a"), (Function, ".Pp")]
    ]

opens :: [Text]
opens = [".Op \"", "\\h'", ".if n ", ".ig x\n"]
