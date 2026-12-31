-- | MATLAB, as its documentation describes it.
module MatlabSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Matlab"
    [ gives Matlab "Keywords: iskeyword" "while x\nend" [(Keyword, "while"), (Variable, "x"), (Keyword, "end")],
      gives Matlab "Keywords: a longer name is no keyword" "ending = 1" [(Variable, "ending"), (Operator, "="), (DecVal, "1")],
      gives Matlab "Keywords: the name of a function" "function [a, b] = f(x)" [(Keyword, "function"), (Variable, "a"), (Variable, "b"), (Operator, "="), (Function, "f"), (Variable, "x")],
      gives Matlab "Keywords: a function without outputs" "function go\nend" [(Keyword, "function"), (Function, "go"), (Keyword, "end")],
      gives Matlab "Classes: the blocks of a class" "properties (Access = private)\n  methods = 1" [(Keyword, "properties"), (Variable, "Access"), (Variable, "methods"), (DecVal, "1")],
      gives Matlab "Decimal numbers" "[1 2.5 .5e-3 4i]" [(DecVal, "1"), (Float', "2.5"), (Float', ".5e-3"), (Float', "4i")],
      gives Matlab "Decimal numbers: a point of an operator" "2.^x" [(DecVal, "2"), (Operator, ".^"), (Variable, "x")],
      gives Matlab "Integers: hexadecimal and binary values" "0x2As32 + 0b101" [(BaseN, "0x2As32"), (Operator, "+"), (BaseN, "0b101")],
      gives Matlab "Operators: character arrays and strings" "a = ['it''s' \"b\"\"c\"]" [(Variable, "a"), (Operator, "="), (String', "'it''s'"), (String', "\"b\"\"c\"")],
      gives Matlab "Operators: a string that is not closed" "a = 'b\nc" [(String', "'b"), (Variable, "c")],
      gives Matlab "Operators: transposes" "a' * b(1)' + [c' 'd']" [(Variable, "a"), (Operator, "'"), (Operator, "*"), (Operator, "'"), (Operator, "+"), (Operator, "'"), (String', "'d'")],
      gives Matlab "Operators: a function handle" "f = @(x) x.^2;" [(Operator, "="), (Operator, "@"), (Variable, "x"), (Operator, ".^"), (DecVal, "2"), (Operator, ";")],
      gives Matlab "Operators: line continuation" "a = 1 ... one\n + 2" [(Operator, "..."), (Comment, " one"), (Operator, "+"), (DecVal, "2")],
      gives Matlab "Operators: a command of the system" "!ls -l\nx" [(BaseN, "!ls -l"), (Variable, "x")],
      gives Matlab "Comments: a line" "x = 1; % one\ny" [(Operator, ";"), (Comment, "% one"), (Variable, "y")],
      gives Matlab "Comments: a block" "%{\na = 1\n%}\nb" [(Comment, "%{"), (Comment, "a = 1"), (Comment, "%}"), (Variable, "b")],
      gives Matlab "Comments: a block that is not closed" "%{\na" [(Comment, "%{"), (Comment, "a")],
      gives Matlab "Comments: a mark with text after it opens no block" "%{ a\nb" [(Comment, "%{ a"), (Variable, "b")],
      gives Matlab "the values true and Inf" "true, Inf" [(Constant, "true"), (Operator, ","), (Constant, "Inf")],
      plain Matlab "brackets have no kind" "x(1)" ["(", ")"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "[", "{", "%{\n", "'"]
