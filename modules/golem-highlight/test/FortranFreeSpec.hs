-- | Fortran in free source form, as the manuals and FORTRAN 77 describe its tokens.
module FortranFreeSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "FortranFree"
    [ gives FortranFree "Free source form: comments" "x = 1 ! it's \"a\"\n!> b" [(DecVal, "1"), (Comment, "! it's \"a\""), (Comment, "!> b")],
      gives FortranFree "Free source form: a continued statement" "x = a + & ! c\n  ! d\n  & b\nend" [(Operator, "+"), (Operator, "&"), (Comment, "! c"), (Comment, "! d"), (Operator, "&"), (Keyword, "end")],
      gives FortranFree "Free source form: a continued character constant" "s = \"ab &\n  &cd\" // 'e'" [(String', "\"ab "), (Operator, "&"), (Operator, "&"), (String', "cd\""), (Operator, "//"), (String', "'e'")],
      gives FortranFree "Free source form: statements after a semicolon" "x = 1; call f(x)" [(DecVal, "1"), (Keyword, "call"), (Function, "f")],
      gives FortranFree "Integer and real constants" "1 42_int64 1.5e-3_dp 1.0d0 .5 1." [(DecVal, "1"), (DecVal, "42_int64"), (Float', "1.5e-3_dp"), (Float', "1.0d0"), (Float', ".5"), (Float', "1.")],
      gives FortranFree "BOZ literal constants" "m = int(z'FF') + b\"01\" + 'AB'x" [(BuiltIn, "int"), (BaseN, "z'FF'"), (BaseN, "b\"01\""), (BaseN, "'AB'x")],
      gives FortranFree "Character constants" "print *, 'it''s ! x', \"a\"\"b\"" [(Keyword, "print"), (Operator, "*"), (String', "'it''s ! x'"), (String', "\"a\"\"b\"")],
      gives FortranFree "an open character constant ends with the line" "s = 'abc\nend" [(String', "'abc"), (Keyword, "end")],
      gives FortranFree "Logical constants and dotted operators" "l = 1.eq.2 .and. .not. .true. .my. .false._lk" [(DecVal, "1"), (Operator, ".eq."), (DecVal, "2"), (Operator, ".and."), (Operator, ".not."), (Constant, ".true."), (Operator, ".my."), (Constant, ".false._lk")],
      gives FortranFree "Declarations and their attributes" "real(dp), intent(in), allocatable :: x(:)\ndouble precision y" [(DataType, "real"), (Keyword, "intent"), (Keyword, "in"), (Keyword, "allocatable"), (DataType, "double precision")],
      gives FortranFree "Procedures" "pure integer function f(x) result(r)\nend function f" [(Keyword, "pure"), (DataType, "integer"), (Keyword, "function"), (Keyword, "result"), (Keyword, "end"), (Keyword, "function")],
      gives FortranFree "Derived types" "type, extends(base) :: t\ncontains\nprocedure, pass :: go\nend type\ntype(t) :: a" [(Keyword, "type"), (Keyword, "extends"), (Keyword, "contains"), (Keyword, "procedure"), (Keyword, "pass"), (Keyword, "end"), (Keyword, "type"), (Keyword, "type"), (DataType, "t")],
      gives FortranFree "Constructs" "outer: do i = 1, n\nif (a > b) then\nELSE IF (c) THEN\nif (d) exit outer\nend do outer" [(Keyword, "do"), (Keyword, "if"), (Operator, ">"), (Keyword, "then"), (Keyword, "ELSE"), (Keyword, "IF"), (Keyword, "THEN"), (Keyword, "if"), (Keyword, "exit"), (Keyword, "end"), (Keyword, "do")],
      plain FortranFree "a statement keyword is no reserved word" "data = 1\nend(i) = type + if\na%do = value" ["data", "end", "type", "if", "do", "value"],
      gives FortranFree "Hollerith constants: ten and twenty characters" "      X = F(10H'234567890, 20HABCDEFGHIJKLMNOPQRS', 1)" [(String', "10H'234567890"), (String', "20HABCDEFGHIJKLMNOPQRS'"), (DecVal, "1")],
      gives FortranFree "Intrinsic procedures" "y = SQRT(x) + size (a)" [(BuiltIn, "SQRT"), (BuiltIn, "size")],
      gives FortranFree "USE" "use, intrinsic :: m, only: k" [(Keyword, "use"), (Keyword, "intrinsic"), (Keyword, "only")],
      gives FortranFree "a line of the preprocessor" "#ifdef X\nimplicit none" [(Preprocessor, "#ifdef X"), (Keyword, "implicit"), (Keyword, "none")],
      gives FortranFree "an excerpt with omissions" "do i = 1, n\n  ...\nend do" [(Keyword, "do"), (Keyword, "end"), (Keyword, "do")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "if (", "real, ", "\"&\n&", "&\n", "x("]
