-- | Fortran in fixed source form, as FORTRAN 77 describes its lines and tokens.
module FortranFixedSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "FortranFixed"
    [ gives FortranFixed "3.2.1: comment lines" "C a 'b'\n* c\n      END" [(Comment, "C a 'b'"), (Comment, "* c"), (Keyword, "END")],
      gives FortranFixed "Fixed source form: a comment after a statement" "      X = 1 ! it's" [(DecVal, "1"), (Comment, "! it's")],
      gives FortranFixed "3.2.3: a continuation line" "      X = A +\n     1    B\n      END" [(Operator, "+"), (Operator, "1"), (Keyword, "END")],
      gives FortranFixed "3.2.3: a continued character constant" "      S = 'AB\n     &CD'" [(String', "'AB"), (Operator, "&"), (String', "CD'")],
      gives FortranFixed "3.4: statement labels" "  100 CONTINUE\n      GO TO 100" [(DecVal, "100"), (Keyword, "CONTINUE"), (Keyword, "GO"), (Keyword, "TO"), (DecVal, "100")],
      gives FortranFixed "4.4, 4.5: real and double precision constants" "      X = 1.5E-3 + 2D0 + .5 + 7" [(Float', "1.5E-3"), (Float', "2D0"), (Float', ".5"), (DecVal, "7")],
      gives FortranFixed "4.8: character constants" "      PRINT *, 'IT''S'" [(Keyword, "PRINT"), (String', "'IT''S'")],
      gives FortranFixed "4.8: an open one ends with the line" "      S = 'ABC\n      END" [(String', "'ABC"), (Keyword, "END")],
      gives FortranFixed "6.3, 6.4: operators, and logical constants" "      IF (I.EQ.1 .AND. .TRUE.) GOTO 20" [(Keyword, "IF"), (Operator, ".EQ."), (DecVal, "1"), (Operator, ".AND."), (Constant, ".TRUE."), (Keyword, "GOTO"), (DecVal, "20")],
      gives FortranFixed "8: specification statements" "      INTEGER*4 I\n      DOUBLE PRECISION D\n      COMMON /BLK/ I\n      PARAMETER (N = 1)" [(DataType, "INTEGER"), (Operator, "*"), (DecVal, "4"), (DataType, "DOUBLE PRECISION"), (Keyword, "COMMON"), (Keyword, "PARAMETER")],
      gives FortranFixed "11: control statements" "      DO 10 I = 1, N\n      call sub(I)\n   10 continue" [(Keyword, "DO"), (DecVal, "10"), (Keyword, "call"), (Function, "sub"), (DecVal, "10"), (Keyword, "continue")],
      gives FortranFixed "13: a format" "  900 FORMAT (1X, F8.3, 'A', 3HB'C)" [(DecVal, "900"), (Keyword, "FORMAT"), (String', "'A'"), (String', "3HB'C")],
      plain FortranFixed "13: the edit descriptors" "  900 FORMAT (1X, F8.3)" ["1X", "8.3"],
      gives FortranFixed "15.10: intrinsic functions" "      Y = DSQRT(X) + AMAX1(A, B)" [(BuiltIn, "DSQRT"), (BuiltIn, "AMAX1")],
      plain FortranFixed "a statement keyword is no reserved word" "      DATA(I) = END + IF" ["DATA", "END", "IF"],
      gives FortranFixed "Hollerith constants: ten and twenty characters" "      X = F(10H'234567890, 20HABCDEFGHIJKLMNOPQRS', 1)" [(String', "10H'234567890"), (String', "20HABCDEFGHIJKLMNOPQRS'"), (DecVal, "1")],
      gives FortranFixed "an excerpt with omissions" "      PROGRAM P\n      ...\n      STOP" [(Keyword, "PROGRAM"), (Keyword, "STOP")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "      IF (", "REAL, ", "'\n     &", "FORMAT ("]
