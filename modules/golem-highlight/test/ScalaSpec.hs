-- | Scala: the syntax summary of Scala 3, and the chapters 1 and 12 of the specification of Scala 2.13.
module ScalaSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Scala"
    [ gives Scala "regular keywords" "sealed trait A\nprivate lazy val b = new C" [(Keyword, "sealed"), (Keyword, "trait"), (Keyword, "private"), (Keyword, "lazy"), (Keyword, "val"), (Keyword, "new")],
      gives Scala "control flow" "x match { case n if n > 1 => throw n }\nfor i <- a do b" [(ControlFlow, "match"), (ControlFlow, "case"), (ControlFlow, "if"), (Operator, "=>"), (ControlFlow, "throw"), (ControlFlow, "for"), (Operator, "<-"), (ControlFlow, "do")],
      gives Scala "soft keywords" "inline def f(using c: D): E = 1\nextension (s: String) def g = 2\nopaque type T = Int\nend f" [(Keyword, "inline"), (Keyword, "def"), (Function, "f"), (Keyword, "using"), (Keyword, "extension"), (DataType, "String"), (Function, "g"), (Keyword, "opaque"), (Keyword, "type"), (DataType, "Int"), (Keyword, "end")],
      plain Scala "soft keywords as names" "open = inline + end; using(1) as; x.extension" ["open", "inline", "end", "as", "extension"],
      gives Scala "calls and the names of functions" "def twice(n: Int) = xs.map(f)\ndef +(o: A) = o" [(Function, "twice"), (Function, "map"), (Keyword, "def"), (Function, "+")],
      gives Scala "12.1 and 12.2 root and value classes, 12.5 Predef" "val a: Any = println(b: Boolean)" [(DataType, "Any"), (BuiltIn, "println"), (DataType, "Boolean")],
      plain Scala "1.1 identifiers" "iffy `if x` val_x new_= a.match" ["if", "val", "new", "match"],
      gives Scala "1.3.1 integers" "42 1_000L 0x2A 0b101 1.max(2)" [(DecVal, "42"), (DecVal, "1_000L"), (BaseN, "0x2A"), (BaseN, "0b101"), (DecVal, "1"), (Function, "max"), (DecVal, "2")],
      gives Scala "1.3.2 floating point numbers" "1.5 .5f 6.02e23 10D 1e-3" [(Float', "1.5"), (Float', ".5f"), (Float', "6.02e23"), (Float', "10D"), (Float', "1e-3")],
      gives Scala "1.3.3 booleans, and null" "true || null" [(Constant, "true"), (Operator, "||"), (Constant, "null")],
      gives Scala "1.3.4 characters, and 1.3.8 symbols" "'a' '\\n' '\\u0041' '\\'' 'sym" [(Char', "'a'"), (Char', "'\\n'"), (Char', "'\\u0041'"), (Char', "'\\''"), (Constant, "'sym")],
      gives Scala "1.3.5 strings" "\"a\\tb$c\" + \"\"\"d \"e\"\n\\n\"\"\"\" + f" [(String', "\"a"), (SpecialChar, "\\t"), (String', "b$c\""), (VerbatimString, "\"\"\"d \"e\""), (VerbatimString, "\\n\"\"\"\""), (Operator, "+")],
      gives Scala "1.3.5 interpolated strings" "s\"a $b ${c.d(\"e\") + {1}}$$ \\n\" if" [(String', "s\"a "), (SpecialString, "$b"), (SpecialString, "${"), (Function, "d"), (String', "\"e\""), (DecVal, "1"), (SpecialString, "}"), (SpecialChar, "$$"), (SpecialChar, "\\n"), (String', "\""), (ControlFlow, "if")],
      gives Scala "1.3.5 the interpolators raw and those of more than one line" "raw\"\\d$x\" s\"\"\"a\n${1}\"\"\"" [(VerbatimString, "raw\"\\d"), (SpecialString, "$x"), (VerbatimString, "\""), (String', "s\"\"\"a"), (SpecialString, "${"), (DecVal, "1"), (SpecialString, "}"), (String', "\"\"\"")],
      gives Scala "1.4 comments nest" "/* a /* b */\nc */ val // d" [(Comment, "/* a /* b */"), (Comment, "c */"), (Keyword, "val"), (Comment, "// d")],
      gives Scala "Scaladoc" "/** A.\n  * @param n b\n  * @return c\n  */ def" [(Documentation, "/** A."), (Annotation, "@param"), (CommentVar, "n"), (Annotation, "@return"), (Documentation, " c"), (Documentation, "  */"), (Keyword, "def")],
      gives Scala "annotations and quotes" "@main def f = '{ ${x} + 1 }" [(Attribute, "@main"), (Keyword, "def"), (Function, "f"), (DecVal, "1")],
      plain Scala "an open string ends with its line" "val s = \"abc\nnext" ["next"],
      gives Scala "omitted code" "class A {\n  ...\n  def f(x" [(Keyword, "class"), (Operator, "..."), (Keyword, "def"), (Function, "f")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["/*", "s\"${", "s\"\"\"${{", "(", "/** "]
