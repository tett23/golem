-- | Zig, by the Zig Language Reference, version 0.15.1.
module ZigSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Zig"
    [ gives Zig "Comments: the three kinds" "//! top\n/// doc\n// note\n//// four" [(Documentation, "//! top"), (Documentation, "/// doc"), (Comment, "// note"), (Comment, "//// four")],
      gives Zig "Keyword Reference" "pub fn f() !void { const x = 1; }" [(Keyword, "pub"), (Keyword, "fn"), (Operator, "!"), (DataType, "void"), (Keyword, "const"), (DecVal, "1")],
      gives Zig "Keyword Reference: the control flow" "while (a) { if (b) continue else return; } defer c(); x catch y orelse z;" [(ControlFlow, "while"), (ControlFlow, "if"), (ControlFlow, "continue"), (ControlFlow, "else"), (ControlFlow, "return"), (ControlFlow, "defer"), (ControlFlow, "catch"), (Keyword, "orelse")],
      gives Zig "Primitive Types: integers of any width" "u7 i128 usize f32 c_ulonglong comptime_int anyopaque" [(DataType, "u7"), (DataType, "i128"), (DataType, "usize"), (DataType, "f32"), (DataType, "c_ulonglong"), (DataType, "comptime_int"), (DataType, "anyopaque")],
      gives Zig "Primitive Values" "true null undefined" [(Constant, "true"), (Constant, "null"), (Constant, "undefined")],
      gives Zig "Integers and Floats" "1_000 0xFF_FF 0o17 0b1010 1.5e-3 0x1.8p3 2e5" [(DecVal, "1_000"), (BaseN, "0xFF_FF"), (BaseN, "0o17"), (BaseN, "0b1010"), (Float', "1.5e-3"), (Float', "0x1.8p3"), (Float', "2e5")],
      gives Zig "for: a range is no float" "for (0..9) |i| {}" [(ControlFlow, "for"), (DecVal, "0"), (Operator, ".."), (DecVal, "9"), (Operator, "|")],
      gives Zig "Escape Sequences" "\"a\\n\\x41\\u{1F4A9}b\" '\\n'" [(String', "\"a"), (SpecialChar, "\\n\\x41\\u{1F4A9}"), (String', "b\""), (Char', "'\\n'")],
      gives Zig "Multiline String Literals: no escapes" "\\\\a \"b\" \\n\n  \\\\c\n;" [(VerbatimString, "\\\\a \"b\" \\n"), (VerbatimString, "\\\\c")],
      gives Zig "an open string ends with its line" "\"abc\nvar x" [(String', "\"abc"), (Keyword, "var")],
      gives Zig "Builtin Functions and Identifiers" "@import(\"std\").@\"a b\"" [(BuiltIn, "@import"), (String', "\"std\""), (String', "@\"a b\"")],
      gives Zig "Operators" "a +% b ++ c.* == d.?" [(Operator, "+%"), (Operator, "++"), (Operator, ".*"), (Operator, "=="), (Operator, ".?")],
      plain Zig "Identifiers that hold a reserved word" "iffy.constant(u, i8x, orx)" ["iffy", "constant", "i8x", "orx"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "{", "[", "\"", "\\\\"]
