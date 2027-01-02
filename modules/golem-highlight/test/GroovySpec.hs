-- | Groovy: the language documentation of groovy-lang.org, by the sections of its page "Syntax".
module GroovySpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Groovy"
    [ gives Groovy "2 reserved keywords" "abstract class A extends B { def x = new C() }" [(Keyword, "abstract"), (Keyword, "class"), (Keyword, "extends"), (Keyword, "def"), (Keyword, "new")],
      gives Groovy "2 control flow" "if (a) return b else throw c\nfor (i in 1..3) { break }" [(ControlFlow, "if"), (ControlFlow, "return"), (ControlFlow, "else"), (ControlFlow, "throw"), (ControlFlow, "for"), (Keyword, "in"), (DecVal, "1"), (Operator, ".."), (DecVal, "3"), (ControlFlow, "break")],
      gives Groovy "2 contextual keywords" "trait A {}\nvar x = y as int\nsealed interface B permits C {}" [(Keyword, "trait"), (Keyword, "var"), (Keyword, "as"), (DataType, "int"), (Keyword, "sealed"), (Keyword, "interface"), (Keyword, "permits")],
      plain Groovy "2 contextual keywords as names, and names after a dot" "record = trait + var; foo.case; iffy; foo.as" ["record", "trait", "var", "case", "if", "as"],
      gives Groovy "3 calls and the names of methods" "boolean isLow(String s) { s.trim() }" [(DataType, "boolean"), (Function, "isLow"), (BuiltIn, "String"), (Function, "trim")],
      gives Groovy "1.1 to 1.4 comments" "#!/usr/bin/env groovy\n// a\n/* b\n*/ def" [(Comment, "#!/usr/bin/env groovy"), (Comment, "// a"), (Comment, "/* b"), (Comment, "*/"), (Keyword, "def")],
      gives Groovy "1.3 Groovydoc" "/**\n * A.\n * @param n b\n */ def" [(Documentation, "/**"), (Documentation, " * A."), (Annotation, "@param"), (CommentVar, "n"), (Documentation, " b"), (Documentation, " */"), (Keyword, "def")],
      gives Groovy "4.1 and 4.2 single-quoted strings" "'a\\'$b' + '''c\n\\t$d'''" [(String', "'a"), (SpecialChar, "\\'"), (String', "$b'"), (Operator, "+"), (String', "'''c"), (SpecialChar, "\\t"), (String', "$d'''")],
      gives Groovy "4.4 double-quoted strings" "\"a $b.c ${d.e('f') + 1}\\$\" in" [(String', "\"a "), (SpecialString, "$b.c"), (SpecialString, "${"), (Function, "e"), (String', "'f'"), (DecVal, "1"), (SpecialString, "}"), (SpecialChar, "\\$"), (String', "\""), (Keyword, "in")],
      gives Groovy "4.4.3 triple-double-quoted strings" "\"\"\"\na \"b\" ${ -> [c: 1] }\n\"\"\" in" [(String', "\"\"\""), (String', "a \"b\" "), (SpecialString, "${"), (Operator, "->"), (DecVal, "1"), (SpecialString, "}"), (String', "\"\"\""), (Keyword, "in")],
      gives Groovy "4.5 slashy strings" "x =~ /a\\d+\\/${b}$/ in\nprintln /c d/\nz ~/e/" [(Operator, "=~"), (String', "/a\\d+"), (SpecialChar, "\\/"), (SpecialString, "${"), (SpecialString, "}"), (String', "$/"), (Keyword, "in"), (String', "/c d/"), (Operator, "~"), (String', "/e/")],
      gives Groovy "a division is no slashy string" "a / 2 / b + f(1) / 3 + x[0]/4 /= 5" [(Operator, "/"), (DecVal, "2"), (Operator, "/"), (Operator, "+"), (DecVal, "1"), (Operator, ")"), (Operator, "/"), (DecVal, "3"), (Operator, "]/"), (DecVal, "4"), (Operator, "/="), (DecVal, "5")],
      gives Groovy "4.6 dollar slashy strings" "$/a $b $$ $/ /c/$ in" [(String', "$/a "), (SpecialString, "$b"), (SpecialChar, "$$"), (SpecialChar, "$/"), (String', " /c/$"), (Keyword, "in")],
      gives Groovy "6 numbers" "42 1_000L 7G 0xFF 0b101 017 1.5 1.5e3f 2d 0" [(DecVal, "42"), (DecVal, "1_000L"), (DecVal, "7G"), (BaseN, "0xFF"), (BaseN, "0b101"), (BaseN, "017"), (Float', "1.5"), (Float', "1.5e3f"), (Float', "2d"), (DecVal, "0")],
      gives Groovy "7 booleans, and null" "a == true ?: null" [(Operator, "=="), (Constant, "true"), (Operator, "?:"), (Constant, "null")],
      gives Groovy "operators and closures" "a?.b*.c { x, y -> x <=> y }" [(Operator, "?."), (Operator, "*."), (Operator, "{"), (Operator, "->"), (Operator, "<=>")],
      gives Groovy "annotations" "@CompileStatic\n@interface A {}" [(Attribute, "@CompileStatic"), (Keyword, "@interface")],
      plain Groovy "an open string ends with its line" "def s = 'abc\nnext" ["next"],
      gives Groovy "omitted code" "class A {\n  ...\n  def f(x" [(Keyword, "class"), (Operator, "..."), (Keyword, "def"), (Function, "f")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["\"${", "$/${", "\"\"\"${{", "= /${", "a /b "]
