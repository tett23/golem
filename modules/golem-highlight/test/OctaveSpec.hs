-- | GNU Octave, as its manual describes it.
module OctaveSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Octave"
    [ gives Octave "Keywords: control" "while x\nendwhile" [(ControlFlow, "while"), (ControlFlow, "endwhile")],
      gives Octave "Keywords: a longer word first" "unwind_protect\nunwind_protect_cleanup\nend_unwind_protect" [(ControlFlow, "unwind_protect"), (ControlFlow, "unwind_protect_cleanup"), (ControlFlow, "end_unwind_protect")],
      gives Octave "Keywords: declarations" "global a\nfunction r = f (x)\nendfunction" [(Keyword, "global"), (Keyword, "function"), (Operator, "="), (Function, "f"), (Keyword, "endfunction")],
      plain Octave "Keywords: a longer name is no keyword" "ending + do_it" ["ending", "do_it"],
      gives Octave "Numeric Data Types: decimal numbers" "[1 1_000 .105 1.05e-1 3i]" [(DecVal, "1"), (DecVal, "1_000"), (Float', ".105"), (Float', "1.05e-1"), (Float', "3i")],
      gives Octave "Numeric Data Types: hexadecimal and binary numbers" "0xFF 0b10_1010 0x1u32" [(BaseN, "0xFF"), (BaseN, "0b10_1010"), (BaseN, "0x1u32")],
      gives Octave "Escape Sequences in String Constants: quotation marks" "\"a\\tb\\x41\\033\"" [(String', "\"a"), (SpecialChar, "\\t"), (String', "b"), (SpecialChar, "\\x41\\033"), (String', "\"")],
      gives Octave "Escape Sequences in String Constants: apostrophes" "x = 'can''t\\n'" [(Operator, "="), (String', "'can''t\\n'")],
      gives Octave "Escape Sequences in String Constants: not closed" "a = \"b\n1" [(Operator, "="), (String', "\"b"), (DecVal, "1")],
      gives Octave "Continuation Lines: in a string" "\"a\\\nb\"" [(String', "\"a"), (SpecialChar, "\\"), (String', "b\"")],
      gives Octave "Continuation Lines: an ellipsis" "x = 1 ... one\n+ 2" [(Operator, "..."), (Comment, " one"), (Operator, "+")],
      gives Octave "Arithmetic Operators: transposes" "a' * b.' + ['c']'" [(Operator, "'"), (Operator, "*"), (Operator, ".'"), (Operator, "+"), (String', "'c'"), (Operator, "'")],
      gives Octave "Operator Index" "a += b ** 2 != !c" [(Operator, "+="), (Operator, "**"), (DecVal, "2"), (Operator, "!="), (Operator, "!")],
      gives Octave "Single Line Comments" "x # one\ny % two" [(Comment, "# one"), (Comment, "% two")],
      gives Octave "Block Comments" "#{\na = 1\n#}\n2" [(Comment, "#{"), (Comment, "a = 1"), (Comment, "#}"), (DecVal, "2")],
      gives Octave "Block Comments: not closed" "  %{\na" [(Comment, "%{"), (Comment, "a")],
      gives Octave "Mathematical Constants" "pi * Inf" [(Constant, "pi"), (Operator, "*"), (Constant, "Inf")],
      plain Octave "names and brackets have no kind" "disp (x.end)" ["disp", "(", "x", "end"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "[", "{", "#{\n", "\""]
