-- | NASM, by the documentation of NASM 3.02.
module NasmSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Nasm"
    [ gives Nasm "3.1: a label, an instruction, its operands and a comment" "main: mov eax, [ebx+4] ; load" [(Function, "main:"), (Keyword, "mov"), (Keyword, "eax"), (Keyword, "ebx"), (DecVal, "4"), (Comment, "; load")],
      gives Nasm "3.1: a prefix and its instruction" "rep movsb\nlock inc dword [x]" [(Keyword, "rep"), (Keyword, "movsb"), (Keyword, "lock"), (Keyword, "inc"), (DataType, "dword")],
      plain Nasm "3.1: a label without a colon, and $ before a name" "msg db 1\nmov ecx, $eax" ["msg", "$eax"],
      gives Nasm "3.2: pseudo-instructions" "len equ $ - msg\ntimes 4 db 0\nbuf: resb 64" [(DataType, "equ"), (Operator, "$"), (DataType, "times"), (DecVal, "4"), (DataType, "db"), (Function, "buf:"), (DataType, "resb")],
      gives Nasm "3.4.1: numeric constants" "dw 200, 0200d, 0c8h, $0c8, 0hc8, 310q, 0o310, 11b, 0y1100_1000" [(DecVal, "200"), (DecVal, "0200d"), (BaseN, "0c8h"), (BaseN, "$0c8"), (BaseN, "0hc8"), (BaseN, "310q"), (BaseN, "0o310"), (BaseN, "11b"), (BaseN, "0y1100_1000")],
      gives Nasm "3.4.2: only the backquoted string has escapes" "db 'a\\n', \"it's\", `b\\n\\x41`" [(String', "'a\\n'"), (String', "\"it's\""), (String', "`b"), (SpecialChar, "\\n\\x41"), (String', "`")],
      gives Nasm "3.4.2: an open string ends with its line" "db 'abc\nmov al, 1" [(String', "'abc"), (Keyword, "mov"), (Keyword, "al")],
      gives Nasm "3.4.6: floating-point constants" "dd 1.2, 1.e10, 0x1p+2, __?Infinity?__" [(Float', "1.2"), (Float', "1.e10"), (Float', "0x1p+2"), (BuiltIn, "__?Infinity?__")],
      gives Nasm "3.6: SEG and WRT" "mov ax, seg x\ncall f wrt ..plt" [(Keyword, "ax"), (Keyword, "seg"), (ControlFlow, "call"), (Keyword, "wrt")],
      gives Nasm "3.9: local labels" ".loop: jnz .loop" [(Function, ".loop:"), (ControlFlow, "jnz")],
      gives Nasm "5.6: a macro, its parameters and its labels" "%macro p 1\n%%l: sub esp, %1\njmp %%l\n%endmacro" [(Preprocessor, "%macro"), (Function, "%%l:"), (Keyword, "sub"), (Variable, "%1"), (ControlFlow, "jmp"), (Function, "%%l"), (Preprocessor, "%endmacro")],
      gives Nasm "5.3 and 5.5: a definition and a function" "%define cat(a,b) a %+ b\n%assign n %strlen('ab')" [(Preprocessor, "%define"), (Operator, "%+"), (Preprocessor, "%assign"), (BuiltIn, "%strlen"), (String', "'ab'")],
      gives Nasm "8: directives, also in brackets" "bits 64\n[section .text]\nglobal main" [(Keyword, "bits"), (DecVal, "64"), (Operator, "["), (Keyword, "section"), (Operator, "]"), (Keyword, "global")],
      gives Nasm "the case of the reserved words does not count" "MOV EAX, DWORD [X]\nY DB 1" [(Keyword, "MOV"), (Keyword, "EAX"), (DataType, "DWORD"), (DataType, "DB")],
      plain Nasm "an ellipsis has no kind" "nop\n..." ["..."]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["[", "(", "%{", "`", "a:"]
