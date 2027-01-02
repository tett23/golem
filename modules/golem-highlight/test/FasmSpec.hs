-- | flat assembler, by the flat assembler 1.73 Programmer's Manual.
module FasmSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Fasm"
    [ gives Fasm "1.2.1: an instruction, its operands and a comment" "  mov eax, [x+4] ; load" [(BuiltIn, "mov"), (Keyword, "eax"), (Operator, "["), (DecVal, "4"), (Comment, "; load")],
      gives Fasm "1.2.1: a quote written twice stays in the string" "db 'it''s \"on\"', 0" [(DataType, "db"), (String', "'it''s \"on\"'"), (DecVal, "0")],
      gives Fasm "1.2.1: a semicolon in a string starts no comment" "db ';' ; c" [(String', "';'"), (Comment, "; c")],
      gives Fasm "1.2.1: a backslash joins the next line" "db 1, \\\n rb" [(DecVal, "1"), (Operator, "\\"), (DataType, "rb")],
      gives Fasm "1.2.1: an open string ends with its line" "db 'abc\nmov al, 1" [(String', "'abc"), (BuiltIn, "mov"), (Keyword, "al")],
      gives Fasm "1.2.3: labels" "start: nop\n.next: jne .next\n@@: jmp @b" [(Function, "start:"), (BuiltIn, "nop"), (Function, ".next:"), (ControlFlow, "jne"), (Function, "@@:"), (ControlFlow, "jmp")],
      plain Fasm "1.2.3: a label before a data directive is no instruction" "msg db 1\nCOUNT = 2" ["msg", "COUNT"],
      gives Fasm "1.2.4: the bases of the numbers" "db 0FFh, 0x1F, $FF, 17o, 1010b, 10" [(BaseN, "0FFh"), (BaseN, "0x1F"), (BaseN, "$FF"), (BaseN, "17o"), (BaseN, "1010b"), (DecVal, "10")],
      gives Fasm "1.2.4: floating point values" "dd 1.0, 1E0, 1f" [(Float', "1.0"), (Float', "1E0"), (Float', "1f")],
      gives Fasm "1.2.4: the current offset" "dw $ - $$" [(Operator, "$"), (Operator, "-"), (Operator, "$$")],
      gives Fasm "Table 1.1: size operators" "mov dword [ebx], 1\nmov dqword [ecx], xmm0" [(DataType, "dword"), (Keyword, "ebx"), (DataType, "dqword"), (Keyword, "ecx"), (Keyword, "xmm0")],
      gives Fasm "2.1.8: a repeat prefix and its instruction" "rep movsb" [(BuiltIn, "rep"), (BuiltIn, "movsb")],
      gives Fasm "2.2.2: conditional assembly" "if defined x & y > 5\nelse if z eq 0\nend if" [(ControlFlow, "if"), (Operator, "defined"), (ControlFlow, "else if"), (Operator, "eq"), (ControlFlow, "end if")],
      gives Fasm "2.3.3: a macroinstruction" "macro m reg, [v] {\n forward\n dd `v#h\n}" [(Preprocessor, "macro"), (Operator, "{"), (Preprocessor, "forward"), (DataType, "dd"), (Operator, "`"), (Operator, "#"), (Operator, "}")],
      gives Fasm "2.3.1: including a file" "include 'a.inc'" [(Preprocessor, "include"), (String', "'a.inc'")],
      gives Fasm "2.4.2: a section and its flags" "format PE GUI\nsection '.text' code readable" [(BuiltIn, "format"), (Attribute, "PE"), (Attribute, "GUI"), (BuiltIn, "section"), (Attribute, "code"), (Attribute, "readable")],
      plain Fasm "an ellipsis has no kind" "mov al, 1\n..." ["..."]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["[", "{", "'", "\\\n", "(", "a:"]
