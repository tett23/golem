-- | Common Lisp: ANSI INCITS 226-1994, by the sections of the Common Lisp HyperSpec.
module CommonLispSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "CommonLisp"
    [ gives CommonLisp "3.1.2.1.2.1 special forms" "(let* ((a 1)) (if a (progn b) (return-from c)))" [(Keyword, "let*"), (DecVal, "1"), (Keyword, "if"), (Keyword, "progn"), (Keyword, "return-from")],
      gives CommonLisp "macros" "(dolist (x xs) (when x (setf y x)))" [(Keyword, "dolist"), (Keyword, "when"), (Keyword, "setf")],
      gives CommonLisp "2.1.4 the reader ignores the case" "(DEFUN F () (Mapcar #'car NIL))" [(Keyword, "DEFUN"), (Function, "F"), (BuiltIn, "Mapcar"), (Operator, "#'"), (BuiltIn, "car"), (Constant, "NIL")],
      gives CommonLisp "definitions and their names" "(defvar *x* 1)\n(defclass item () ())\n(defmethod area ((s item)) t)" [(Keyword, "defvar"), (Variable, "*x*"), (Keyword, "defclass"), (DataType, "item"), (Keyword, "defmethod"), (Function, "area"), (Constant, "t")],
      gives CommonLisp "1.9 symbols of the package" "(format nil (string-upcase a) *print-base*)" [(BuiltIn, "format"), (Constant, "nil"), (BuiltIn, "string-upcase"), (BuiltIn, "*print-base*")],
      plain CommonLisp "a known word inside a symbol" "(if-let my-list list-of cl-user::car t1)" ["if", "list", "car", "t1"],
      gives CommonLisp "3.4 lambda list keywords" "(lambda (a &optional b &key c &rest d))" [(Keyword, "lambda"), (Keyword, "&optional"), (Keyword, "&key"), (Keyword, "&rest")],
      gives CommonLisp "2.3.1 numbers" "42 -7 10. 1/10 1.5 .5 1.5d0 6.02E+23" [(DecVal, "42"), (DecVal, "-7"), (DecVal, "10."), (DecVal, "1/10"), (Float', "1.5"), (Float', ".5"), (Float', "1.5d0"), (Float', "6.02E+23")],
      gives CommonLisp "2.3.1 a token with a digit that is a symbol" "(1+ x 2d)" [(BuiltIn, "1+")],
      gives CommonLisp "2.4.8 rational numbers in a radix, and bit vectors" "#xFF #b-101 #o17 #36rZZ #*1011" [(BaseN, "#xFF"), (BaseN, "#b-101"), (BaseN, "#o17"), (BaseN, "#36rZZ"), (BaseN, "#*1011")],
      gives CommonLisp "2.4.5 strings" "\"a\\\"b\nc\" t" [(String', "\"a"), (SpecialChar, "\\\""), (String', "b"), (String', "c\""), (Constant, "t")],
      gives CommonLisp "2.4.8.1 characters" "(#\\a #\\Space #\\( #\\\" nil)" [(Char', "#\\a"), (Char', "#\\Space"), (Char', "#\\("), (Char', "#\\\""), (Constant, "nil")],
      gives CommonLisp "2.4.4 and 2.4.8.19 comments, which nest" "; if\n#| a #| b |# c\n|# nil" [(Comment, "; if"), (Comment, "#| a #| b |# c"), (Comment, "|#"), (Constant, "nil")],
      plain CommonLisp "2.1.4.5 multiple escapes" "|if \"let\"| a|b c|d x\\;y" ["if", "let", "b c", "y"],
      gives CommonLisp "2.3.5 keywords and uninterned symbols" "(:use #:shop)" [(Attribute, ":use"), (Attribute, "#:shop")],
      gives CommonLisp "2.4.8 other dispatching characters" "#+sbcl a #-(or ccl) b #.(c) #1=(d #1#) #P\"e\" #2A((1))" [(Preprocessor, "#+sbcl"), (Preprocessor, "#-"), (Preprocessor, "#."), (Operator, "#1="), (Operator, "#1#"), (Operator, "#P"), (String', "\"e\""), (Operator, "#2A"), (DecVal, "1")],
      gives CommonLisp "2.4.6 and 2.4.7 backquote and comma" "`(a ,b ,@c 'd)" [(Operator, "`"), (Operator, ","), (Operator, ",@"), (Operator, "'")],
      gives CommonLisp "an open comment goes on to the end" "(if #| a\nlet" [(Keyword, "if"), (Comment, "#| a"), (Comment, "let")],
      gives CommonLisp "omitted code" "(defun f (x)\n  ...\n  (car x" [(Keyword, "defun"), (Function, "f"), (BuiltIn, "car")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["#|", "(", "\"", "|", "#("]
