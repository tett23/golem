-- | The lexical conventions of the Lua 5.4 and 5.5 Reference Manuals.
module LuaSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Lua"
    [ gives Lua "3.1: comments" "a -- b\n--[[ c\n]] local --[==[ d ]] ]==] x" [(Comment, "-- b"), (Comment, "--[[ c"), (Comment, "]]"), (Keyword, "local"), (Comment, "--[==[ d ]] ]==]"), (Variable, "x")],
      gives Lua "3.1: an open long comment runs to the end" "--[[ a\nlocal" [(Comment, "--[[ a"), (Comment, "local")],
      gives Lua "3.1: reserved words" "local function f() if not a then return nil end end" [(Keyword, "local"), (Keyword, "function"), (ControlFlow, "if"), (Keyword, "not"), (ControlFlow, "then"), (ControlFlow, "return"), (Constant, "nil"), (ControlFlow, "end")],
      gives Lua "3.1: names" "endless and And" [(Variable, "endless"), (Keyword, "and"), (Variable, "And")],
      gives Lua "3.1: strings and escapes" "'a\\n\\65\\u{48}\"' \"b'\\z\n  c\"" [(String', "'a"), (SpecialChar, "\\n\\65\\u{48}"), (String', "\"'"), (String', "\"b'"), (SpecialChar, "\\z"), (String', "c\"")],
      gives Lua "3.1: an open string ends with its line" "x = \"a\nlocal" [(String', "\"a"), (Keyword, "local")],
      gives Lua "3.1: long strings" "x = [[a\\n]] .. [=[b]]\n]=]" [(VerbatimString, "[[a\\n]]"), (Operator, ".."), (VerbatimString, "[=[b]]"), (VerbatimString, "]=]")],
      gives Lua "3.1: numbers" "3 0xff 3.0 34e1 0x1p4 .5 0xA.8" [(DecVal, "3"), (BaseN, "0xff"), (Float', "3.0"), (Float', "34e1"), (Float', "0x1p4"), (Float', ".5"), (Float', "0xA.8")],
      gives Lua "3.1: operators" "#t ~= a // 2 ... ::top::" [(Operator, "#"), (Variable, "t"), (Operator, "~="), (Operator, "//"), (DecVal, "2"), (Operator, "..."), (Operator, "::"), (Variable, "top"), (Operator, "::")],
      gives Lua "3.3.7: attributes" "local x <const>, y <close>" [(Attribute, "<const>"), (Attribute, "<close>")],
      gives Lua "5.5, 3.1: global" "global x\nglobal = 1" [(Keyword, "global"), (Variable, "x"), (Variable, "global")],
      gives Lua "6: the functions of the library" "print(string.format(\"%d\", t.print))" [(Function, "print"), (Function, "string.format"), (Variable, "t"), (Operator, "."), (Variable, "print")],
      gives Lua "7: the first line" "#!/usr/bin/env lua\nlocal" [(Comment, "#!/usr/bin/env lua"), (Keyword, "local")],
      gives Lua "omissions" "function f()\n  ...\nend" [(Keyword, "function"), (Operator, "..."), (ControlFlow, "end")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["(", "--[[", "[[", "[=", "a."]
