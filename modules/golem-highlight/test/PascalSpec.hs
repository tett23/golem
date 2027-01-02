-- | Pascal, as chapter 1 of the Free Pascal Reference guide describes its tokens.
module PascalSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Pascal"
    [ gives Pascal "1.1: symbols" "a := b <> c; p^ += 1" [(Operator, ":="), (Operator, "<>"), (Operator, "^"), (Operator, "+="), (DecVal, "1")],
      gives Pascal "1.2: the three forms of comments" "{ it's\na } x (* b *) // c\nend" [(Comment, "{ it's"), (Comment, "a }"), (Comment, "(* b *)"), (Comment, "// c"), (Keyword, "end")],
      gives Pascal "1.2: nested comments" "{ a (* } *) b } begin" [(Comment, "{ a (* } *) b }"), (Keyword, "begin")],
      gives Pascal "1.2: an open comment goes on to the end" "(* a\nbegin" [(Comment, "(* a"), (Comment, "begin")],
      gives Pascal "a compiler directive" "{$IFDEF UNIX}\nuses" [(Preprocessor, "{$IFDEF UNIX}"), (Keyword, "uses")],
      gives Pascal "1.3.1, 1.3.2: reserved words in any case" "BEGIN Try x Finally end; UNTIL" [(Keyword, "BEGIN"), (Keyword, "Try"), (Keyword, "Finally"), (Keyword, "end"), (Keyword, "UNTIL")],
      gives Pascal "1.3.3: modifiers after a declaration" "procedure P; virtual; abstract;\nfunction F: Integer; external 'c' ;" [(Keyword, "procedure"), (Keyword, "virtual"), (Keyword, "abstract"), (Keyword, "function"), (DataType, "Integer"), (Keyword, "external"), (String', "'c'")],
      plain Pascal "1.3.3: a modifier can be a name" "Message := Read(Index); Name: Integer" ["Message", "Read", "Index", "Name"],
      gives Pascal "1.3.3: the specifiers of a property" "property Size: Integer read FSize write FSize default 1;" [(Keyword, "property"), (DataType, "Integer"), (Keyword, "read"), (Keyword, "write"), (Keyword, "default"), (DecVal, "1")],
      gives Pascal "1.3.3: a property with parameters" "property Items[Index: Integer]: T read Get; default;" [(Keyword, "property"), (DataType, "Integer"), (Keyword, "read"), (Keyword, "default")],
      plain Pascal "1.4: an ampersand makes a name of a reserved word" "procedure &do; begins" ["do", "begins"],
      gives Pascal "1.5: hint directives" "C = 12 deprecated;" [(DecVal, "12"), (Keyword, "deprecated")],
      gives Pascal "1.6: numbers" "10 $FF &17 %101 6.28E+0 1e3" [(DecVal, "10"), (BaseN, "$FF"), (BaseN, "&17"), (BaseN, "%101"), (Float', "6.28E+0"), (Float', "1e3")],
      gives Pascal "1.6: a range starts after a whole number" "[1..5]" [(DecVal, "1"), (Operator, ".."), (DecVal, "5")],
      gives Pascal "1.8: character strings" "'It''s' + #13#10 + ''" [(String', "'It''s'"), (Operator, "+"), (Char', "#13#10"), (Operator, "+"), (String', "''")],
      gives Pascal "1.8: an open string ends with the line" "s := 'abc\nend" [(String', "'abc"), (Keyword, "end")],
      gives Pascal "3.1: ordinal and real types, and values" "b: Boolean = True; d: double; p := nil" [(DataType, "Boolean"), (Constant, "True"), (DataType, "double"), (Constant, "nil")],
      gives Pascal "an excerpt with omissions" "if x then\n  ...\nelse" [(Keyword, "if"), (Keyword, "then"), (Keyword, "else")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "{", "(*", "property a[", "'"]
