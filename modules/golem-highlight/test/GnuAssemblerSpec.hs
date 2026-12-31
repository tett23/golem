-- | The GNU assembler, by "Using as" of the GNU Binutils.
module GnuAssemblerSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "GnuAssembler"
    [ gives GnuAssembler "Statements: a label, an instruction and a directive" "main: pushq %rbp\n .globl main" [(Function, "main:"), (Keyword, "pushq"), (Keyword, "%rbp"), (Keyword, ".globl")],
      gives GnuAssembler "Statements: a semicolon separates statements" "nop; ret" [(Keyword, "nop"), (Operator, ";"), (ControlFlow, "ret")],
      gives GnuAssembler "Comments: # to the end of the line, and blocks over lines" "nop # a b\n/* c\nd */ nop" [(Keyword, "nop"), (Comment, "# a b"), (Comment, "/* c"), (Comment, "d */"), (Keyword, "nop")],
      gives GnuAssembler "Comments: an open block goes to the end" "nop /* a\nb" [(Keyword, "nop"), (Comment, "/* a"), (Comment, "b")],
      gives GnuAssembler "ARM: @ starts a comment, # an immediate operand" "ldr r0, [r1, #4] @ load" [(Keyword, "ldr"), (DecVal, "#4"), (Comment, "@ load")],
      gives GnuAssembler "AArch64: // starts a comment" "mov x0, #0x10 // c" [(Keyword, "mov"), (BaseN, "#0x10"), (Comment, "// c")],
      gives GnuAssembler "Strings: the escapes" ".ascii \"a\\n\\101\\x41b\"" [(Keyword, ".ascii"), (String', "\"a"), (SpecialChar, "\\n\\101\\x41b"), (String', "\"")],
      gives GnuAssembler "Strings: an open string ends with its line" ".ascii \"abc\nnop" [(String', "\"abc"), (Keyword, "nop")],
      gives GnuAssembler "Characters: a quote and one character" "movb $'A, %al\nmovb $'\\n', %al" [(Char', "'A"), (Keyword, "%al"), (Char', "'\\n'")],
      gives GnuAssembler "Integers" ".long 0b1010, 017, 0xFF, 74" [(BaseN, "0b1010"), (BaseN, "017"), (BaseN, "0xFF"), (DecVal, "74")],
      gives GnuAssembler "Flonums" ".float 0f1.5e3, 0e-2, 1.5" [(Float', "0f1.5e3"), (Float', "0e-2"), (Float', "1.5")],
      gives GnuAssembler "AT&T syntax: the immediate operand and the memory operand" "movl $1, -4(%rbp,%rax,8)" [(DecVal, "$1"), (DecVal, "4"), (Keyword, "%rbp"), (Keyword, "%rax"), (DecVal, "8")],
      gives GnuAssembler "Symbol Names: local labels" "1: jne 1b\n jmp 2f" [(Function, "1:"), (ControlFlow, "jne"), (Function, "1b"), (ControlFlow, "jmp"), (Function, "2f")],
      plain GnuAssembler "Setting Symbols: the symbol before = and its uses" "count = 5\n.long count" ["count"],
      gives GnuAssembler ".macro: the arguments" ".macro sum val=0\n.long \\val\nsum \"\\val\", \\@" [(Keyword, ".macro"), (Variable, "\\val"), (Keyword, "sum"), (Variable, "\\val"), (Variable, "\\@")],
      gives GnuAssembler ".type: the type of a symbol" ".type f, @function" [(Keyword, ".type"), (Attribute, "@function")],
      gives GnuAssembler "Preprocessing: a line of the C preprocessor" "#include \"a.h\"\n# text" [(Preprocessor, "#include \"a.h\""), (Comment, "# text")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["/*", "(", "\"", "\\", "1:"]
