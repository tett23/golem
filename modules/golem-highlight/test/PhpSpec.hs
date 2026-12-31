{- | The tokens of Php, from the PHP Manual.
The names of the tests are the sections.
-}
module PhpSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Php"
    [ gives
        Php
        "Keywords"
        "abstract class A extends B { public function f() {} }"
        [(Keyword, "abstract"), (Keyword, "class"), (Keyword, "extends"), (Keyword, "public"), (Keyword, "function")],
      gives
        Php
        "Keywords: control, in any case of letters"
        "IF ($a) { return; } elseif ($b) { echo 1; }"
        [(ControlFlow, "IF"), (Variable, "$a"), (ControlFlow, "return"), (ControlFlow, "elseif"), (Variable, "$b"), (Keyword, "echo"), (DecVal, "1")],
      plain
        Php
        "Keywords: not as a member"
        "$a->list; A::class_; $a->for"
        ["list", "class_", "for"],
      gives
        Php
        "PHP tags: what is outside of them is no code"
        "<p class=\"a\"><?= $x ?></p>\n<?php\nif (1) {}"
        [(Keyword, "<?="), (Variable, "$x"), (Keyword, "?>"), (Keyword, "<?php"), (ControlFlow, "if"), (DecVal, "1")],
      plain
        Php
        "PHP tags: the text outside of them"
        "<p class=\"a\"><?= $x ?>if</p>"
        ["<p", "\"a\"", "if"],
      gives
        Php
        "Comments"
        "// one\n# two\n/* three\nfour */ $a"
        [(Comment, "// one"), (Comment, "# two"), (Comment, "/* three"), (Comment, "four */"), (Variable, "$a")],
      gives
        Php
        "Comments: a line comment ends with the closing tag"
        "// a ?>b<?php $c"
        [(Comment, "// a "), (Keyword, "?>"), (Keyword, "<?php"), (Variable, "$c")],
      gives
        Php
        "T_DOC_COMMENT"
        "/**\n * A.\n * @param int $x\n */"
        [(Documentation, "/**"), (Documentation, " * A."), (Annotation, "@param"), (Documentation, " */")],
      gives
        Php
        "Integers and floats"
        "[1_000, 0x1F, 0b11, 0o17, 017, 1.5, .5, 1e3]"
        [(DecVal, "1_000"), (BaseN, "0x1F"), (BaseN, "0b11"), (BaseN, "0o17"), (BaseN, "017"), (Float', "1.5"), (Float', ".5"), (Float', "1e3")],
      gives
        Php
        "Strings: single quoted"
        "'a \\' \\n $b'"
        [(String', "'a "), (SpecialChar, "\\'"), (String', " \\n $b'")],
      gives
        Php
        "Strings: double quoted"
        "\"a $b[0] {$c->d(1)} $e->f \\n \\u{41} \\q\""
        [(String', "\"a "), (Variable, "$b"), (DecVal, "0"), (String', " "), (Variable, "$c"), (DecVal, "1"), (String', " "), (Variable, "$e"), (String', " "), (SpecialChar, "\\n"), (String', " "), (SpecialChar, "\\u{41}"), (String', " \\q\"")],
      gives
        Php
        "Strings: an open string goes on to the end of the code"
        "\"a\n$b"
        [(String', "\"a"), (Variable, "$b")],
      gives
        Php
        "Strings: heredoc"
        "$a = <<<EOT\n  b $c \"d\"\n  EOT;\n$e"
        [(SpecialString, "<<<EOT"), (String', "  b "), (Variable, "$c"), (String', " \"d\""), (SpecialString, "EOT"), (Other, ";"), (Variable, "$e")],
      gives
        Php
        "Strings: nowdoc"
        "$a = <<<'EOT'\nb $c\nEOT;\n$e"
        [(VerbatimString, "<<<'EOT'"), (VerbatimString, "b $c"), (VerbatimString, "EOT"), (Other, ";"), (Variable, "$e")],
      gives
        Php
        "Strings: heredoc without its end"
        "<<<EOT\na\nb"
        [(SpecialString, "<<<EOT"), (String', "a"), (String', "b")],
      gives
        Php
        "Types"
        "function f(int $a, ?string $b): void"
        [(Keyword, "function"), (DataType, "int"), (Variable, "$a"), (DataType, "string"), (Variable, "$b"), (DataType, "void")],
      gives
        Php
        "Constants"
        "null; TRUE; PHP_EOL; __DIR__; MY_ONE"
        [(Constant, "null"), (Constant, "TRUE"), (Constant, "PHP_EOL"), (Constant, "__DIR__"), (Constant, "MY_ONE")],
      gives
        Php
        "Operators"
        "$a === $b && !$c ?? $d ** 2"
        [(Operator, "==="), (Operator, "&&"), (Operator, "!"), (Operator, "??"), (Operator, "**"), (DecVal, "2")],
      gives
        Php
        "Functions: a call"
        "strlen($a); f(1)"
        [(Function, "strlen"), (Variable, "$a"), (Function, "f"), (DecVal, "1")],
      gives
        Php
        "Magic methods"
        "public function __construct() {}"
        [(BuiltIn, "__construct")],
      gives
        Php
        "Attribute syntax"
        "#[Attribute(1)]\nclass A {}"
        [(Attribute, "#[Attribute"), (DecVal, "1"), (Keyword, "class")],
      gives
        Php
        "Predefined exceptions"
        "throw new Exception(\"a\")"
        [(ControlFlow, "throw"), (Keyword, "new"), (BuiltIn, "Exception"), (String', "\"a\"")],
      gives
        Php
        "left out code"
        "function f() {\n  ...\n}\n$a"
        [(Keyword, "function"), (Variable, "$a")],
      gives
        Php
        "Comparison Operators: the spaceship"
        "$a <=> $b >= 1; [1 => 2]"
        [(Variable, "$a"), (Operator, "<=>"), (Variable, "$b"), (Operator, ">="), (DecVal, "1"), (Other, ";"), (DecVal, "1"), (DecVal, "2")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["\"{$a", "(", "{", "[", "\"${"]
