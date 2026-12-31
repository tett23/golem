{- | The tokens of Perl, from its documentation (5.44, https://perldoc.perl.org/).
The names of the tests are the pages and the sections.
-}
module PerlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Perl"
    [ gives
        Perl
        "perlsyn: Compound Statements"
        "OUTER: foreach my $x (@xs) { next OUTER unless $x }"
        [(Other, "OUTER:"), (ControlFlow, "foreach"), (Keyword, "my"), (Variable, "$x"), (Variable, "@xs"), (ControlFlow, "next"), (ControlFlow, "unless"), (Variable, "$x")],
      gives
        Perl
        "perlfunc: use, package, sub"
        "package My::Pod v1.2; use strict; sub run :lvalue { }"
        [(Keyword, "package"), (Function, "My::Pod"), (Float', "v1.2"), (Import, "use"), (Keyword, "sub"), (Function, "run"), (Attribute, ":lvalue")],
      plain
        Perl
        "perlfunc: not within a name"
        "iffy(); my_sub(); printer()"
        ["if", "my", "print"],
      gives
        Perl
        "perlsub: Prototypes and Signatures"
        "sub f($$;@) { } sub g($a, $b = 2) { }"
        [(Function, "f"), (DataType, "$$;@"), (Function, "g"), (Variable, "$a"), (Variable, "$b"), (DecVal, "2")],
      gives
        Perl
        "perlclass: field and its attributes"
        "class P :isa(Q); field $n :param = 1;"
        [(Keyword, "class"), (Function, "P"), (Attribute, ":isa(Q)"), (Keyword, "field"), (Variable, "$n"), (Attribute, ":param"), (DecVal, "1")],
      gives
        Perl
        "perlsyn: comments, and the pod between = and =cut"
        "$x; # one\n\n=head1 NAME\n\nif\n\n=cut\n\n$y"
        [(Variable, "$x"), (Comment, "# one"), (Annotation, "=head1"), (Documentation, " NAME"), (Documentation, "if"), (Annotation, "=cut"), (Variable, "$y")],
      gives
        Perl
        "perldata: __END__"
        "1;\n__END__\nif $x\n=pod"
        [(DecVal, "1"), (Keyword, "__END__"), (Comment, "if $x"), (Annotation, "=pod")],
      gives
        Perl
        "perldata: numbers"
        "(1_000, 0xff, 0b11, 017, 0o17, 1.5, .5, 1e3, 0x1p2, 1.2.3)"
        [(DecVal, "1_000"), (BaseN, "0xff"), (BaseN, "0b11"), (BaseN, "017"), (BaseN, "0o17"), (Float', "1.5"), (Float', ".5"), (Float', "1e3"), (BaseN, "0x1p2"), (Float', "1.2.3")],
      gives
        Perl
        "perlop: a range is no float"
        "1..10"
        [(DecVal, "1"), (Operator, ".."), (DecVal, "10")],
      gives
        Perl
        "perlvar: names, signs and braces"
        "$_; @{$x}; $#names; ${^MATCH}; %ENV; $1; $@; $$; @$r; *STDOUT; $My::x"
        [(Variable, "$_"), (Variable, "@"), (Variable, "$x"), (Variable, "$#names"), (Variable, "${^MATCH}"), (Variable, "%ENV"), (Variable, "$1"), (Variable, "$@"), (Variable, "$$"), (Variable, "@$r"), (Variable, "*STDOUT"), (Variable, "$My::x")],
      gives
        Perl
        "perlop: a slash after a value divides"
        "$x / 2; f(1) / 3; $h{y} / 4; time / 5 # /"
        [(Operator, "/"), (DecVal, "2"), (Operator, "/"), (DecVal, "3"), (Operator, "/"), (DecVal, "4"), (Operator, "/"), (DecVal, "5"), (Comment, "# /")],
      gives
        Perl
        "perlop: a slash elsewhere starts a pattern"
        "split /,\\s*/, $x; if (/a$|b/i) { }"
        [(Function, "split"), (SpecialString, "/,"), (SpecialChar, "\\s"), (SpecialString, "*/"), (Variable, "$x"), (SpecialString, "/a$|b/i")],
      gives
        Perl
        "perlop: // after a value, and as an empty pattern"
        "shift // 1; $x // 2; split //, $y"
        [(Operator, "//"), (DecVal, "1"), (Operator, "//"), (DecVal, "2"), (SpecialString, "//"), (Variable, "$y")],
      gives
        Perl
        "perlop: % and & after a value"
        "$x %3; $x &$y; %h"
        [(Operator, "%"), (DecVal, "3"), (Operator, "&"), (Variable, "$y"), (Variable, "%h")],
      gives
        Perl
        "perlop: the word operators, x and the file tests"
        "$a eq $b and '-' x 3 or -e $f"
        [(Operator, "eq"), (Operator, "and"), (VerbatimString, "'-'"), (Operator, "x"), (DecVal, "3"), (Operator, "or"), (Operator, "-e")],
      plain
        Perl
        "perlop: a word before => and in a subscript is a string"
        "(y => 1, if => 2, $h{s}, $h->{print}, $o->print, q => 3)"
        ["y", "if", "s", "print", "q"],
      gives
        Perl
        "perlop: double quotes"
        "\"a\\n $x->{k}[0] @{[ f(1) ]} \\x{263A}\" . 'b\\'$c'"
        [(String', "\"a"), (SpecialChar, "\\n"), (Variable, "$x"), (SpecialChar, "@{"), (DecVal, "1"), (SpecialChar, "}"), (SpecialChar, "\\x{263A}"), (String', "\""), (Operator, "."), (VerbatimString, "'b"), (SpecialChar, "\\'"), (VerbatimString, "$c'")],
      gives
        Perl
        "perlop: the brackets of q nest"
        "q{a{b}c}, qq<$x>, qw/a b/, q#c#"
        [(Other, "q{"), (VerbatimString, "a{b}c"), (Other, "}"), (Other, "qq<"), (Variable, "$x"), (Other, ">"), (Other, "qw/"), (VerbatimString, "a b"), (Other, "/"), (Other, "q#"), (VerbatimString, "c"), (Other, "#")],
      gives
        Perl
        "perlop: # after a space is a comment"
        "q #a"
        [(Comment, "#a")],
      gives
        Perl
        "perlop: s, tr and y"
        "s/a(b)/$1/g; s{a} {b}e; s,a,b,; tr/a-z/A-Z/r"
        [(Other, "s/"), (SpecialString, "a(b)"), (Other, "/"), (Variable, "$1"), (Other, "/g"), (Other, "s{"), (SpecialString, "a"), (Other, "}"), (Other, "{"), (String', "b"), (Other, "}e"), (Other, "s,"), (Other, ","), (Other, ","), (Other, "tr/"), (String', "a-z"), (Other, "/"), (String', "A-Z"), (Other, "/r")],
      gives
        Perl
        "perlop: m, qr, and no interpolation between '"
        "$x =~ m!^\\d+$y!x; qr'$z'"
        [(Operator, "=~"), (Other, "m!"), (SpecialString, "^"), (SpecialChar, "\\d"), (SpecialString, "+"), (Variable, "$y"), (Other, "!x"), (Other, "qr'"), (SpecialString, "$z"), (Other, "'")],
      gives
        Perl
        "perlop: here-docs"
        "print <<A, <<~'B' . 1;\n$x\nA\n  $y\n  B\nif"
        [(Function, "print"), (Operator, "<<A"), (Operator, "<<~'B'"), (DecVal, "1"), (Variable, "$x"), (Operator, "A"), (VerbatimString, "  $y"), (Operator, "  B"), (ControlFlow, "if")],
      gives
        Perl
        "perlop: a here-doc after a file handle, and a shift of bits"
        "print $fh <<\"E\";\na $x\nE\n$x << 2"
        [(Variable, "$fh"), (Operator, "<<\"E\""), (String', "a "), (Variable, "$x"), (Operator, "E"), (Operator, "<<"), (DecVal, "2")],
      gives
        Perl
        "perlop: I/O Operators"
        "while (<STDIN>) { <$fh>; $a < $b }"
        [(Operator, "<STDIN>"), (Operator, "<$fh>"), (Variable, "$a"), (Operator, "<"), (Variable, "$b")],
      gives
        Perl
        "perlsyn: the ellipsis"
        "sub f { ... }"
        [(Function, "f"), (Operator, "...")],
      gives
        Perl
        "an open string and an open here-doc go on to the end of the code"
        "\"a\nb"
        [(String', "\"a"), (String', "b")],
      gives
        Perl
        "an open here-doc goes on to the end of the code"
        "<<A;\nif"
        [(Operator, "<<A"), (String', "if")]
    ]

opens :: [Text]
opens = ["\"@{[", "(", "{", "s{", "<<A;"]
