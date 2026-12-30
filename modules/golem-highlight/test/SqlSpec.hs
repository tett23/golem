-- | SQL: the documentation of PostgreSQL 18, SQLite and MySQL 8.4.
module SqlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Sql"
    [ gives Sql "key words, in any case" "SELECT a from b WHERE c" [(Keyword, "SELECT"), (Keyword, "from"), (Keyword, "WHERE")],
      gives Sql "more key words" "insert into t values (1) on conflict do nothing returning id" [(Keyword, "insert"), (Keyword, "into"), (Keyword, "values"), (Keyword, "on"), (Keyword, "conflict"), (Keyword, "do"), (Keyword, "nothing"), (Keyword, "returning")],
      plain Sql "words that are not reserved are names" "id, name, selected, o.order" ["id", "name", "selected", "order"],
      gives Sql "PostgreSQL 8, MySQL 13 data types" "a INTEGER, b varchar(10), c DOUBLE PRECISION, d jsonb" [(DataType, "INTEGER"), (DataType, "varchar"), (DecVal, "10"), (DataType, "DOUBLE"), (DataType, "PRECISION"), (DataType, "jsonb")],
      gives Sql "conditional expressions" "case when a then 1 else 2 end" [(ControlFlow, "case"), (ControlFlow, "when"), (ControlFlow, "then"), (ControlFlow, "else"), (ControlFlow, "end")],
      gives Sql "null and truth values" "values (NULL, true) where a IS NOT NULL" [(Constant, "NULL"), (Constant, "true"), (Keyword, "IS"), (Keyword, "NOT"), (Keyword, "NULL")],
      gives Sql "built-in functions" "count(*), left(a, 1) FROM b LEFT JOIN c" [(Function, "count"), (Function, "left"), (Keyword, "FROM"), (Keyword, "LEFT"), (Keyword, "JOIN")],
      gives Sql "PostgreSQL 4.1.2.6 numeric constants" "42 3.5 4. .001 5e2 1_000 0x1F 0b10" [(DecVal, "42"), (Float', "3.5"), (Float', "4."), (Float', ".001"), (Float', "5e2"), (DecVal, "1_000"), (BaseN, "0x1F"), (BaseN, "0b10")],
      gives Sql "PostgreSQL 4.1.2.1 string constants" "'It''s\nfine' select" [(String', "'It"), (SpecialChar, "''"), (String', "s"), (String', "fine'"), (Keyword, "select")],
      gives Sql "PostgreSQL 4.1.2.1 a backslash is a character" "'C:\\', 'b'" [(String', "'C:\\'"), (String', "'b'")],
      gives Sql "PostgreSQL 4.1.2.2 escape strings" "E'a\\n\\'b'" [(String', "E'a"), (SpecialChar, "\\n\\'"), (String', "b'")],
      gives Sql "MySQL 11.1.1 a quote after a backslash" "'It\\'s' select" [(String', "'It"), (SpecialChar, "\\'"), (String', "s'"), (Keyword, "select")],
      gives Sql "PostgreSQL 4.1.2.4 dollar quoting" "$f$ a $$ 'b\n$f$ select $1" [(VerbatimString, "$f$ a $$ 'b"), (VerbatimString, "$f$"), (Keyword, "select"), (Variable, "$1")],
      gives Sql "an open dollar quote goes to the end" "$$ a\nselect" [(VerbatimString, "$$ a"), (VerbatimString, "select")],
      gives Sql "PostgreSQL 4.1.2.5 bit strings" "X'1FF' b'101'" [(BaseN, "X'1FF'"), (BaseN, "b'101'")],
      gives Sql "delimited identifiers" "\"Order\" `key`" [(Other, "\"Order\""), (Other, "`key`")],
      gives Sql "PostgreSQL 4.1.5 comments" "a -- b\nc /* d /* e */ f */ select" [(Comment, "-- b"), (Comment, "/* d /* e */ f */"), (Keyword, "select")],
      gives Sql "MySQL 11.7 comments" "# a\nselect" [(Comment, "# a"), (Keyword, "select")],
      gives Sql "MySQL 11.7 a comment without a space, at the start of a line" "select\n#a\nselect" [(Comment, "#a"), (Keyword, "select")],
      gives Sql "PostgreSQL 4.1.3 # is an operator before a letter" "a #> b select" [(Operator, "#>"), (Keyword, "select")],
      gives Sql "parameters and variables" "a = ? and b = :id and c = @x and d = $2" [(Variable, "?"), (Variable, ":id"), (Variable, "@x"), (Variable, "$2")],
      gives Sql "PostgreSQL 4.1.3 operators" "a::int <> b || c" [(Operator, "::"), (DataType, "int"), (Operator, "<>"), (Operator, "||")],
      gives Sql "omitted code" "SELECT ...\nFROM t" [(Keyword, "SELECT"), (Keyword, "FROM")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "/*", "$a$", "'\\'"]
