-- | MIPS assembly, by "Using as" of the GNU Binutils and the help of MARS.
module MipsSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Mips"
    [ gives Mips "Statements: a label, an instruction, registers and a comment" "loop: lw $t2, 0($t0) # load" [(Other, "loop:"), (Keyword, "lw"), (DataType, "$t2"), (DecVal, "0"), (DataType, "$t0"), (Comment, "# load")],
      gives Mips "Statements: an instruction with dots in its name" "c.lt.s $f0, $f2\nadd.s $f4, $f0, $f2" [(Keyword, "c.lt.s"), (DataType, "$f0"), (Keyword, "add.s"), (DataType, "$f4")],
      gives Mips "MIPS-Chars: a semicolon separates statements" "nop; jr $ra" [(Keyword, "nop"), (Keyword, "jr"), (DataType, "$ra")],
      gives Mips "MIPS-Macros: a register by its number" "lui $8, 1" [(Keyword, "lui"), (DataType, "$8"), (DecVal, "1")],
      gives Mips "Directives" ".data\nx: .word 1, -2" [(DataType, ".data"), (Other, "x:"), (DataType, ".word"), (DecVal, "1"), (Operator, "-"), (DecVal, "2")],
      gives Mips "Integers and Flonums" ".word 0x1F, 017, 42\n.float 3.14, 1.0e-5" [(BaseN, "0x1F"), (BaseN, "017"), (DecVal, "42"), (Float', "3.14"), (Float', "1.0e-5")],
      gives Mips "Strings: the escapes" ".asciiz \"a\\t\\\"b\"" [(DataType, ".asciiz"), (String', "\"a"), (SpecialChar, "\\t\\\""), (String', "b\"")],
      gives Mips "Strings: an open string ends with its line" ".asciiz \"abc\nnop" [(String', "\"abc"), (Keyword, "nop")],
      gives Mips "Characters" ".byte 'a', '\\n'" [(Char', "'a'"), (Char', "'\\n'")],
      gives Mips "Comments: a block over lines" "/* a\nb */ nop" [(Comment, "/* a"), (Comment, "b */"), (Keyword, "nop")],
      gives Mips "a relocation operator" "lui $at, %hi(msg)" [(DataType, "$at"), (BuiltIn, "%hi")],
      gives Mips "MARS: the parameters of a macro" ".macro done (%v)\nli $a0, %v\n.end_macro" [(DataType, ".macro"), (Variable, "%v"), (Keyword, "li"), (DataType, "$a0"), (Variable, "%v"), (DataType, ".end_macro")],
      plain Mips "a symbol among the operands and an ellipsis" "la $t0, array\n..." ["array", "..."]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["/*", "(", "\"", "x:"]
