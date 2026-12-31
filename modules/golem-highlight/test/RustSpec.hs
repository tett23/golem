-- | The lexical structure of The Rust Reference.
module RustSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Rust"
    [ gives Rust "Comments: line and nested block comments" "a // b\n/* c /* d */ e */ let" [(Comment, "// b"), (Comment, "/* c /* d */ e */"), (Keyword, "let")],
      gives Rust "Comments: documentation" "//! a\n/// b\n//// c\n/** d */ /*! e */ x /*** f */ /**/" [(Documentation, "//! a"), (Documentation, "/// b"), (Comment, "//// c"), (Documentation, "/** d */"), (Documentation, "/*! e */"), (Comment, "/*** f */"), (Comment, "/**/")],
      gives Rust "Comments: an open comment runs to the end" "/* a\nlet" [(Comment, "/* a"), (Comment, "let")],
      gives Rust "Keywords" "pub fn f() where { let mut x = y as z; if a { return } }" [(Keyword, "pub"), (Keyword, "fn"), (Keyword, "where"), (Keyword, "let"), (Keyword, "mut"), (Keyword, "as"), (ControlFlow, "if"), (ControlFlow, "return")],
      plain Rust "Keywords: whole words" "format matches_all iff letter" ["format", "matches_all", "iff", "letter"],
      gives Rust "Keywords: weak keywords" "union U {} safe fn f(); &raw const x" [(Keyword, "union"), (Keyword, "safe"), (Keyword, "fn"), (Keyword, "raw"), (Keyword, "const")],
      plain Rust "Keywords: weak keywords as names" "a.union(b); let safe = raw;" ["union", "safe", "raw"],
      plain Rust "Identifiers: raw identifiers and paths" "r#type a::b::c 名前" ["type", "a", "b", "c", "名前"],
      gives Rust "Tokens: characters and bytes" "'a' '\\n' b'x' '\"'" [(Char', "'a'"), (Char', "'"), (SpecialChar, "\\n"), (Char', "'"), (Char', "b'x'"), (Char', "'\"'")],
      gives Rust "Tokens: strings" "\"a\\\"\\x41\nb\" b\"c\" c\"d\"" [(String', "\"a"), (SpecialChar, "\\\"\\x41"), (String', "b\""), (String', "b\"c\""), (String', "c\"d\"")],
      gives Rust "Tokens: string continuation" "\"a\\\n   b\"" [(String', "\"a"), (SpecialChar, "\\"), (String', "b\"")],
      gives Rust "Tokens: raw strings" "r\"\\\" + r##\"a\"# \\n\n\"## + br#\"b\"# + cr\"c\"" [(VerbatimString, "r\"\\\""), (VerbatimString, "r##\"a\"# \\n"), (VerbatimString, "\"##"), (VerbatimString, "br#\"b\"#"), (VerbatimString, "cr\"c\"")],
      gives Rust "Tokens: an open raw string runs to the end" "r#\"a\"\nlet" [(VerbatimString, "r#\"a\""), (VerbatimString, "let")],
      gives Rust "Tokens: integers" "1_000u32 0xff_u8 0o70 0b11 5f32" [(DecVal, "1_000u32"), (BaseN, "0xff_u8"), (BaseN, "0o70"), (BaseN, "0b11"), (DecVal, "5f32")],
      gives Rust "Tokens: floats" "1.5f64 1e10 12E+99_f64 2. 0..9" [(Float', "1.5f64"), (Float', "1e10"), (Float', "12E+99_f64"), (Float', "2."), (DecVal, "0"), (Operator, ".."), (DecVal, "9")],
      gives Rust "Tokens: tuple indices" "x.0.1 + 2.max(3)" [(Operator, "."), (DecVal, "0"), (Operator, "."), (DecVal, "1"), (Operator, "+"), (DecVal, "2"), (Operator, "."), (DecVal, "3")],
      gives Rust "Tokens: lifetimes and loop labels" "&'a str 'static 'outer: loop {}" [(Operator, "&"), (Other, "'a"), (DataType, "str"), (Other, "'static"), (Other, "'outer"), (Operator, ":"), (ControlFlow, "loop")],
      gives Rust "Types, Preludes" "Option<Vec<u8>> Some(true) Clone" [(DataType, "Option"), (DataType, "Vec"), (DataType, "u8"), (Constant, "Some"), (Constant, "true"), (BuiltIn, "Clone")],
      gives Rust "Macros" "println!(\"{x}\"); macro_rules! m { () => {} } a!=b" [(Preprocessor, "println!"), (String', "\"{x}\""), (Preprocessor, "macro_rules!"), (Operator, "=>"), (Operator, "!=")],
      gives Rust "Attributes" "#![no_std]\n#[doc(alias = \"a]\", b[c])] fn" [(Attribute, "#![no_std]"), (Attribute, "#[doc(alias = "), (String', "\"a]\""), (Attribute, ", b[c])]"), (Keyword, "fn")],
      gives Rust "omissions" "fn f() {\n    ...\n    let x = \"a" [(Keyword, "fn"), (Operator, "..."), (Keyword, "let"), (String', "\"a")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["/*", "{", "#[", "r#\"", "\"", "'"]
