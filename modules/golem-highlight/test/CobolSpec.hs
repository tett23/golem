-- | COBOL, as the GnuCOBOL Programmer's Guide describes the source lines and the literals.
module CobolSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Cobol"
    [ gives Cobol "Fixed format: the sequence numbers and the indicator" "000100 STOP RUN.\n000200* it's a comment\n      / page" [(Comment, "000100"), (Keyword, "STOP"), (Keyword, "RUN"), (Comment, "000200* it's a comment"), (Comment, "/ page")],
      gives Cobol "Fixed format: a debugging line" "      D    DISPLAY X." [(Preprocessor, "D"), (Keyword, "DISPLAY")],
      gives Cobol "Fixed format: a continued literal" "           DISPLAY \"AB\n      -    \"CD\"." [(String', "\"AB"), (Operator, "-"), (String', "\"CD\"")],
      gives Cobol "Comments anywhere" "move 1 to x *> it's \"one\"\nexit" [(Keyword, "move"), (DecVal, "1"), (Keyword, "to"), (Comment, "*> it's \"one\""), (Keyword, "exit")],
      gives Cobol "Reserved words in any case" "Perform Varying i From 1 By 1 Until i > 9\nEND-PERFORM" [(Keyword, "Perform"), (Keyword, "Varying"), (Keyword, "From"), (Keyword, "By"), (Keyword, "Until"), (Operator, ">"), (DecVal, "9"), (Keyword, "END-PERFORM")],
      plain Cobol "a part of a word is no reserved word" "MOVE-IT. END-OF-FILE 1ST-ADD IF_X" ["MOVE", "END", "1", "ADD", "IF"],
      gives Cobol "Data Description: level numbers" "       01  REC.\n           05  A  PIC X." [(DecVal, "01"), (DecVal, "05"), (Keyword, "PIC"), (DataType, "X")],
      gives Cobol "PICTURE: the symbols" "PIC S9(4)V99 COMP-3. PICTURE IS ZZ,ZZ9.99. pic $$,$$9.99CR" [(DataType, "S9(4)V99"), (DataType, "COMP-3"), (Keyword, "PICTURE"), (Keyword, "IS"), (DataType, "ZZ,ZZ9.99"), (Keyword, "pic"), (DataType, "$$,$$9.99CR")],
      gives Cobol "Numeric Literals" "ADD 12.5 -7 1.5E3 H#FF." [(Float', "12.5"), (Operator, "-"), (DecVal, "7"), (Float', "1.5E3"), (BaseN, "H#FF")],
      gives Cobol "Alphanumeric Literals" "'it''s' \"a\"\"b\" & Z\"c\" N'd' X\"0D0A\"" [(String', "'it''s'"), (String', "\"a\"\"b\""), (Operator, "&"), (String', "Z\"c\""), (String', "N'd'"), (BaseN, "X\"0D0A\"")],
      gives Cobol "an open literal ends with the line" "DISPLAY 'abc\nEXIT" [(String', "'abc"), (Keyword, "EXIT")],
      gives Cobol "Figurative Constants" "MOVE SPACES TO A. VALUE ZERO" [(Constant, "SPACES"), (Constant, "ZERO")],
      gives Cobol "Internal registers" "MOVE 0 TO RETURN-CODE" [(DecVal, "0"), (Keyword, "TO"), (Variable, "RETURN-CODE")],
      gives Cobol "Intrinsic Functions" "COMPUTE X = FUNCTION MAX(A B) ** 2" [(Keyword, "COMPUTE"), (Operator, "="), (Keyword, "FUNCTION"), (BuiltIn, "MAX"), (Operator, "**"), (DecVal, "2")],
      gives Cobol "Compiler Directing Facility" ">>SOURCE FORMAT IS FREE\n       >>IF X DEFINED\n       >>END-IF" [(Preprocessor, ">>SOURCE"), (Preprocessor, ">>IF"), (Preprocessor, ">>END-IF")],
      gives Cobol "an excerpt with omissions" "IF A = B\n   ...\nELSE" [(Keyword, "IF"), (Operator, "="), (Keyword, "ELSE")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "\"", "PIC ", "PIC .", "FUNCTION F("]
