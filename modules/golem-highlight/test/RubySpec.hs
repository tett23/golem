{- | The tokens of Ruby, from the documentation of Ruby 3.4 (syntax).
The names of the tests are the sections.
-}
module RubySpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Ruby"
    [ gives
        Ruby
        "keywords"
        "def f(x)\n  return unless x\nend"
        [(Keyword, "def"), (ControlFlow, "return"), (ControlFlow, "unless"), (ControlFlow, "end")],
      gives
        Ruby
        "calling_methods: a keyword after a dot is a method"
        "x.end; x&.if"
        [(Function, "end"), (Function, "if")],
      plain
        Ruby
        "keywords: not within a name"
        "ended; f"
        ["end", "f"],
      gives
        Ruby
        "keywords: the constants and self"
        "self == nil || true"
        [(Keyword, "self"), (Operator, "=="), (Constant, "nil"), (Operator, "||"), (Constant, "true")],
      gives
        Ruby
        "keywords: defined? and __FILE__"
        "defined?(x) && __FILE__"
        [(Keyword, "defined?"), (Operator, "&&"), (Constant, "__FILE__")],
      gives
        Ruby
        "comments"
        "x # one\n=begin\ntwo\n=end\ny # three"
        [(Comment, "# one"), (Comment, "=begin"), (Comment, "two"), (Comment, "=end"), (Comment, "# three")],
      gives
        Ruby
        "miscellaneous: __END__"
        "x # a\n__END__\nif x"
        [(Comment, "# a"), (Comment, "__END__"), (Comment, "if x")],
      gives
        Ruby
        "literals: Integer, Float, Rational and Complex"
        "[1_234, 0xff, 0b11, 0o17, 017, 12.34, 1e-2, 3r, 2i]"
        [(DecVal, "1_234"), (BaseN, "0xff"), (BaseN, "0b11"), (BaseN, "0o17"), (BaseN, "017"), (Float', "12.34"), (Float', "1e-2"), (Float', "3r"), (Float', "2i")],
      gives
        Ruby
        "literals: a range is no float"
        "1..10"
        [(DecVal, "1"), (Operator, ".."), (DecVal, "10")],
      gives
        Ruby
        "literals: Double-Quoted String"
        "\"a #{x + \"b\"} \\n #@c\""
        [(String', "\"a "), (SpecialChar, "#{"), (Operator, "+"), (String', "\"b\""), (SpecialChar, "}"), (String', " "), (SpecialChar, "\\n"), (String', " "), (SpecialChar, "#"), (Variable, "@c"), (String', "\"")],
      gives
        Ruby
        "literals: Single-Quoted String"
        "'a \\' \\n #{x}'"
        [(VerbatimString, "'a "), (SpecialChar, "\\'"), (VerbatimString, " \\n #{x}'")],
      gives
        Ruby
        "literals: an open string goes on to the end of the code"
        "x = \"a\nb"
        [(String', "\"a"), (String', "b")],
      gives
        Ruby
        "literals: Character"
        "x = ?a"
        [(Operator, "="), (Char', "?a")],
      plain
        Ruby
        "literals: a conditional is no character"
        "x ? a : b"
        ["a", "b"],
      gives
        Ruby
        "literals: Here Document"
        "x = f(<<~A, 1)\n  b #{c} \\n\n  A\ny = 1"
        [(Operator, "<<~A"), (DecVal, "1"), (String', "  b "), (SpecialChar, "#{"), (SpecialChar, "}"), (SpecialChar, "\\n"), (Operator, "  A"), (Operator, "="), (DecVal, "1")],
      gives
        Ruby
        "literals: Here Document in single quotes"
        "x = <<-'A'\nb #{c}\nA\ny = 1"
        [(Operator, "<<-'A'"), (VerbatimString, "b #{c}"), (Operator, "A"), (DecVal, "1")],
      gives
        Ruby
        "literals: two Here Documents on a line"
        "p(<<A, <<B)\n1\nA\n2\nB\n3"
        [(Operator, "<<A"), (Operator, "<<B"), (String', "1"), (Operator, "A"), (String', "2"), (Operator, "B"), (DecVal, "3")],
      gives
        Ruby
        "literals: Here Document without its end"
        "x = <<A\nb\nc"
        [(Operator, "<<A"), (String', "b"), (String', "c")],
      gives
        Ruby
        "literals: Symbol"
        ":a, :b?, :\"c d\", {e: 1}, :+"
        [(Warning, ":a"), (Warning, ":b?"), (Warning, ":\"c d\""), (Warning, "e:"), (DecVal, "1"), (Warning, ":+")],
      gives
        Ruby
        "literals: Regexp"
        "x =~ /a\\d#{y}[\\/]/mi"
        [(Operator, "=~"), (SpecialString, "/a"), (SpecialChar, "\\d#{"), (SpecialChar, "}"), (SpecialString, "["), (SpecialChar, "\\/"), (SpecialString, "]/mi")],
      gives
        Ruby
        "literals: / after a value divides"
        "a / b / 2; (c) / 2; d[0] /2"
        [(Operator, "/"), (Operator, "/"), (DecVal, "2"), (Operator, "/"), (DecVal, "2"), (DecVal, "0"), (Operator, "/"), (DecVal, "2")],
      gives
        Ruby
        "literals: / after a method and a space"
        "puts /a b/"
        [(Function, "puts"), (SpecialString, "/a b/")],
      gives
        Ruby
        "literals: Percent Literals"
        "%w[a [b] c] + %Q(a#{b}) + %r{a/b}i"
        [(Other, "%w["), (VerbatimString, "a [b] c"), (Other, "]"), (Operator, "+"), (Other, "%Q("), (String', "a"), (SpecialChar, "#{"), (SpecialChar, "}"), (Other, ")"), (Operator, "+"), (Other, "%r{"), (SpecialString, "a/b"), (Other, "}i")],
      gives
        Ruby
        "literals: % after a value is the remainder"
        "a % b; 7 %(2)"
        [(Operator, "%"), (DecVal, "7"), (Operator, "%"), (DecVal, "2")],
      gives
        Ruby
        "assignment: instance, class and global variables"
        "@a = @@b = $c = $1"
        [(Variable, "@a"), (Operator, "="), (Variable, "@@b"), (Operator, "="), (Variable, "$c"), (Operator, "="), (Variable, "$1")],
      gives
        Ruby
        "assignment: constants and classes"
        "MAX = Foo::Bar.new"
        [(Constant, "MAX"), (Operator, "="), (DataType, "Foo"), (Operator, "::"), (DataType, "Bar"), (Function, "new")],
      gives
        Ruby
        "Kernel and Module: methods without a receiver"
        "require \"a\"\nattr_reader :b\nputs 1"
        [(Function, "require"), (String', "\"a\""), (Function, "attr_reader"), (Warning, ":b"), (Function, "puts"), (DecVal, "1")],
      gives
        Ruby
        "left out code"
        "class A\n  ...\nend"
        [(Keyword, "class"), (Constant, "A"), (ControlFlow, "end")],
      gives
        Ruby
        "keywords: BEGIN"
        "BEGIN { }"
        [(Keyword, "BEGIN"), (Operator, "{"), (Operator, "}")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["\"#{", "{", "(", "/#{", "%w[", "%(#{"]
