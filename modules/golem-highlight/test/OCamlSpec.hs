{- | The tokens of OCaml, from its manual (release 5.4,
https://ocaml.org/manual/5.4/). The names of the tests are the pages and the
sections.
-}
module OCamlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "OCaml"
    [ gives
        OCaml
        "lex, Keywords"
        "let rec f x = if x then 1 else match x with _ -> true"
        [(Keyword, "let"), (Keyword, "rec"), (Operator, "="), (Keyword, "if"), (Keyword, "then"), (DecVal, "1"), (Keyword, "else"), (Keyword, "match"), (Keyword, "with"), (Operator, "->"), (Constant, "true")],
      plain
        OCaml
        "lex, Keywords: not within a name"
        "letter in' of_int x_if"
        ["let", "in", "of", "if"],
      gives
        OCaml
        "core: types and exceptions"
        "exception E of string list;; raise Not_found"
        [(Keyword, "exception"), (Keyword, "of"), (DataType, "string"), (DataType, "list"), (Operator, ";;"), (DataType, "Not_found")],
      gives
        OCaml
        "names: modules"
        "open Printf\nList.map M.N.f"
        [(Keyword, "open"), (DataType, "Printf"), (DataType, "List"), (DataType, "M"), (DataType, "N")],
      gives
        OCaml
        "lex, Comments: they nest"
        "(* a (* b *) c *) 1"
        [(Comment, "(* a (* b *) c *)"), (DecVal, "1")],
      gives
        OCaml
        "lex, Comments: none starts within a string or a character"
        "(* \"(*\" '\"' don't *) 1 (* \" *)\n2 \"(*\" 3"
        [(Comment, "(* \"(*\" '\"' don't *)"), (DecVal, "1"), (Comment, "(* \" *)"), (DecVal, "2"), (String', "\"(*\""), (DecVal, "3")],
      gives
        OCaml
        "ocamldoc: documentation comments and their tags"
        "(** A tree.\n@param x a *) (*** b *) (**) 1"
        [(Documentation, "(** A tree."), (Annotation, "@param"), (Documentation, " x a *)"), (Comment, "(*** b *)"), (Comment, "(**)"), (DecVal, "1")],
      gives
        OCaml
        "lex, Integer literals"
        "[1_000; 0xFF; 0o17; 0b11L; 3n; -2l]"
        [(DecVal, "1_000"), (BaseN, "0xFF"), (BaseN, "0o17"), (BaseN, "0b11L"), (DecVal, "3n"), (Operator, "-"), (DecVal, "2l")],
      gives
        OCaml
        "lex, Floating-point literals"
        "[1.; 3.14; 1e-3; 0x1.8p3]"
        [(Float', "1."), (Float', "3.14"), (Float', "1e-3"), (Float', "0x1.8p3")],
      gives
        OCaml
        "lex, Character literals"
        "['a'; '\\n'; '\\''; '\\xff'; '\\065'; '\"']"
        [(Char', "'a'"), (Char', "'\\n'"), (Char', "'\\''"), (Char', "'\\xff'"), (Char', "'\\065'"), (Char', "'\"'")],
      plain
        OCaml
        "types: a variable is no character"
        "'a tree * 'b t"
        ["'a", "'b"],
      gives
        OCaml
        "lex, String literals"
        "\"a\\t\\\"b\\u{263A}\" ^ x"
        [(String', "\"a"), (SpecialChar, "\\t\\\""), (String', "b"), (SpecialChar, "\\u{263A}"), (String', "\""), (Operator, "^")],
      gives
        OCaml
        "lex, String literals: {id| ... |id}"
        "{|a \\n \"|} {sql|b |} |x} c|sql} 1"
        [(VerbatimString, "{|a \\n \"|}"), (VerbatimString, "{sql|b |} |x} c|sql}"), (DecVal, "1")],
      gives
        OCaml
        "extensionnodes: quoted ones, infix ones and those in brackets"
        "{%html xx|<b>|}|xx} [%sexp 1] let%lwt x = [%%a.b]"
        [(Attribute, "{%html "), (VerbatimString, "xx|<b>|}|xx}"), (Attribute, "[%sexp"), (DecVal, "1"), (Keyword, "let"), (Attribute, "%lwt"), (Attribute, "[%%a.b")],
      gives
        OCaml
        "attributes"
        "type t = int [@@deriving show] [@@@warning \"-32\"]"
        [(Keyword, "type"), (DataType, "int"), (Attribute, "[@@deriving"), (Attribute, "[@@@warning"), (String', "\"-32\"")],
      gives
        OCaml
        "bindingops"
        "let* x = y and+ z = w"
        [(Keyword, "let*"), (Keyword, "and+")],
      gives
        OCaml
        "toplevel: directives and the prompt"
        "#use \"a.ml\";;\n# 1;;\no#m"
        [(Preprocessor, "#use"), (String', "\"a.ml\""), (Operator, ";;"), (Operator, "#"), (DecVal, "1"), (Operator, "#")],
      plain
        OCaml
        "expr: labels, tags and brackets"
        "f ~cmp ?n:x `Tag [| y |]"
        ["cmp", "~", "?", "`", "|"],
      gives
        OCaml
        "an open comment goes on to the end of the code"
        "(* a\nlet"
        [(Comment, "(* a"), (Comment, "let")],
      gives
        OCaml
        "an open string goes on to the end of the code"
        "\"a\nlet"
        [(String', "\"a"), (String', "let")]
    ]

opens :: [Text]
opens = ["(*", "(**", "{a|", "(", "(*\""]
