-- | The Nix language, by the Nix Reference Manual, version 2.28.
module NixSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Nix"
    [ gives Nix "Comments" "# a\n/* b\nc */ x" [(Comment, "# a"), (Comment, "/* b"), (Comment, "c */")],
      gives Nix "Identifiers: the reserved words" "let a = 1; in if b then rec { } else c" [(Keyword, "let"), (Variable, "a"), (Operator, "="), (DecVal, "1"), (Keyword, "in"), (Keyword, "if"), (Keyword, "then"), (Keyword, "rec"), (Keyword, "else")],
      plain Nix "Identifiers: hyphens and quotes are letters" "[ in-x a' let' ]" ["in-x", "a'", "let'"],
      gives Nix "Functions: the arguments" "{ lib, enable ? true, ... }@args: x: x" [(Variable, "lib"), (Variable, "enable"), (Operator, "?"), (Constant, "true"), (Operator, "..."), (Variable, "args"), (Variable, "x"), (Operator, ":")],
      gives Nix "Numbers" "123 123.43 .27e13" [(DecVal, "123"), (Float', "123.43"), (Float', ".27e13")],
      gives Nix "String literals: the escapes and an interpolation" "\"a\\n${b + \"c\"}$${d}\"" [(String', "\"a"), (SpecialChar, "\\n${"), (Operator, "+"), (String', "\"c\""), (SpecialChar, "}"), (String', "$${d}\"")],
      gives Nix "String literals: an indented string" "''\n  a ${b} ''${c} ''' ''\\n\n'' 1" [(String', "''"), (String', "  a "), (SpecialChar, "${"), (SpecialChar, "}"), (SpecialChar, "''$"), (String', "{c} "), (SpecialChar, "'''"), (SpecialChar, "''\\n"), (String', "''"), (DecVal, "1")],
      gives Nix "String literals: a URI" "url = http://example.org/foo.tar.bz2;" [(Variable, "url"), (SpecialString, "http://example.org/foo.tar.bz2"), (Operator, ";")],
      gives Nix "Paths" "[ ./a.nix ../b /etc/c ~/d ./x-${v}.nix ]" [(SpecialString, "./a.nix"), (SpecialString, "../b"), (SpecialString, "/etc/c"), (SpecialString, "~/d"), (SpecialString, "./x-"), (SpecialChar, "${"), (SpecialChar, "}"), (SpecialString, ".nix")],
      gives Nix "Lookup path" "import <nixpkgs/nixos>" [(BuiltIn, "import"), (SpecialString, "<nixpkgs/nixos>")],
      gives Nix "Operators" "a // b ++ c -> d == e || !f" [(Operator, "//"), (Operator, "++"), (Operator, "->"), (Operator, "=="), (Operator, "||"), (Operator, "!")],
      gives Nix "Built-ins" "builtins.toString (throw \"x\")" [(BuiltIn, "builtins.toString"), (BuiltIn, "throw"), (String', "\"x\"")],
      gives Nix "String interpolation: braces nest" "\"${ { a = 1; }.a }b\"" [(SpecialChar, "${"), (Operator, "{"), (Variable, "a"), (DecVal, "1"), (SpecialChar, "}"), (String', "b\"")],
      gives Nix "an open string goes to the end" "a = \"b\nc" [(Variable, "a"), (String', "\"b"), (String', "c")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["\"${", "''${", "{", "(", "a+", "/*"]
