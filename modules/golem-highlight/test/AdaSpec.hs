-- | Ada, as clause 2 of the Reference Manual describes its lexical elements.
module AdaSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Ada"
    [ gives Ada "2.2: delimiters" "A := B ** 2 /= C; X => 1 .. 3" [(Operator, ":="), (Operator, "**"), (Operator, "/="), (Operator, "=>"), (Operator, "..")],
      gives Ada "2.4.1: decimal literals" "12 1E6 123_456 0.456 3.14159_26 1E-3" [(DecVal, "12"), (DecVal, "1E6"), (DecVal, "123_456"), (Float', "0.456"), (Float', "3.14159_26"), (Float', "1E-3")],
      gives Ada "2.4.1: a range starts after a whole number" "1..10" [(DecVal, "1"), (Operator, ".."), (DecVal, "10")],
      gives Ada "2.4.2: based literals" "2#1111_0000# 16#F.FF#E+2 16#ab" [(BaseN, "2#1111_0000#"), (BaseN, "16#F.FF#E+2"), (BaseN, "16#ab")],
      gives Ada "2.5: character literals" "'A' ''' ' '" [(Char', "'A'"), (Char', "'''"), (Char', "' '")],
      gives Ada "2.6: string literals" "\"a \"\"b\"\" -- c\" & \"\"" [(String', "\"a \"\"b\"\" -- c\""), (Operator, "&"), (String', "\"\"")],
      gives Ada "2.6: an open string ends with the line" "\"abc\nend" [(String', "\"abc"), (Keyword, "end")],
      gives Ada "2.7: comments" "null; -- it's \"a\"\nend" [(Keyword, "null"), (Comment, "-- it's \"a\""), (Keyword, "end")],
      gives Ada "2.8: pragmas" "pragma Inline (Push);" [(Keyword, "pragma"), (Preprocessor, "Inline")],
      gives Ada "2.9: reserved words in any case" "IF a THEN Return; elsif" [(Keyword, "IF"), (Keyword, "THEN"), (Keyword, "Return"), (Keyword, "elsif")],
      plain Ada "2.9: a part of a name is no reserved word" "Is_End : If_Set; endif" ["Is", "End", "If", "endif"],
      gives Ada "4.1.4: attributes, also named by reserved words" "A'Range X'Access T'Image (Y) P (1)'Length" [(Attribute, "Range"), (Attribute, "Access"), (Attribute, "Image"), (Attribute, "Length")],
      gives Ada "4.7: a qualified expression" "Character'('a')" [(DataType, "Character"), (Char', "'a'")],
      gives Ada "A.1: the package Standard" "X : Natural := 0; B : boolean := True;" [(DataType, "Natural"), (DataType, "boolean"), (Constant, "True")],
      gives Ada "an excerpt with omissions" "procedure P is\n   ...\nbegin" [(Keyword, "procedure"), (Keyword, "is"), (Keyword, "begin")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "[", "\"", "16#", "X'"]
