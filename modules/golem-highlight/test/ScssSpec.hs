-- | SCSS: the Sass documentation, over CSS Syntax Module Level 3.
module ScssSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Scss"
    [ gives Scss "Syntax, Comments" "a {} // b\n/* c\nd */ .e {}" [(Comment, "// b"), (Comment, "/* c"), (Comment, "d */"), (Function, ".e")],
      gives Scss "Syntax, Comments: documentation" "/// Uses @param\n.a {}" [(Documentation, "/// Uses "), (Annotation, "@param"), (Function, ".a")],
      gives Scss "Syntax, Comments: not closed" "/* a\nb" [(Comment, "/* a"), (Comment, "b")],
      gives Scss "Variables" "$a-b: 1px !default;\n$c: m.$pi;" [(Variable, "$a-b"), (Char', ":"), (DecVal, "1"), (DataType, "px"), (Attribute, "!default"), (Operator, ";"), (Variable, "$c"), (Variable, "$pi")],
      gives Scss "Interpolation: selectors, properties and strings" ".a-#{$b}-c { #{$d}-e: \"f#{$g}\"; }" [(Function, ".a-"), (Operator, "#{"), (Variable, "$b"), (Operator, "}"), (Function, "-c"), (Operator, "#{"), (Variable, "$d"), (Operator, "}"), (Keyword, "-e"), (String', "\"f"), (Variable, "$g"), (String', "\"")],
      gives Scss "Style Rules: declarations and nested rules" "a { color: red; &:hover { b:c } }" [(Keyword, "color"), (Char', ":"), (Constant, "red"), (Operator, "&"), (Information, ":hover"), (Keyword, "b"), (Constant, "c")],
      gives Scss "Property Declarations: nesting" "font: { size: 1.5em; }" [(Keyword, "font"), (Keyword, "size"), (Float', "1.5"), (DataType, "em")],
      gives Scss "Parent Selector: a suffix" "&--a:hover { b: c }" [(Operator, "&"), (Information, ":hover"), (Keyword, "b"), (Constant, "c")],
      gives Scss "Placeholder Selectors" "%a-b { x: y } c { @extend %a-b !optional; }" [(BuiltIn, "%a-b"), (Import, "@extend"), (BuiltIn, "%a-b"), (Attribute, "!optional")],
      gives Scss "@use and @forward" "@use \"a\" as b;\n@forward 'c' hide d;" [(Import, "@use"), (String', "\"a\""), (Keyword, "as"), (Import, "@forward"), (Keyword, "hide")],
      gives Scss "@mixin and @include" "@mixin a($b, $c: 1, $d...) {}\n@include e.a(2);" [(Import, "@mixin"), (Function, "a("), (Variable, "$b"), (Variable, "$c"), (DecVal, "1"), (Variable, "$d"), (Operator, "..."), (Function, ")"), (Import, "@include"), (Function, "a("), (DecVal, "2")],
      gives Scss "@function" "@function a($b) { @return $b * 2; }" [(Import, "@function"), (ControlFlow, "@return"), (Variable, "$b"), (Operator, "*"), (DecVal, "2")],
      gives Scss "Flow Control: @if and @else" "@if not $a { } @else if $b == null { } @else { }" [(ControlFlow, "@if"), (Operator, "not"), (ControlFlow, "@else if"), (Operator, "=="), (Constant, "null"), (ControlFlow, "@else")],
      gives Scss "Flow Control: @each and @for" "@each $a, $b in (c: 1) {}\n@for $i from 1 through 3 {}" [(ControlFlow, "@each"), (Keyword, "in"), (Keyword, "c"), (DecVal, "1"), (ControlFlow, "@for"), (Keyword, "from"), (Keyword, "through"), (DecVal, "3")],
      gives Scss "Operators" "$a: 10 % 3 + 5%;" [(DecVal, "10"), (Operator, "%"), (DecVal, "3"), (Operator, "+"), (DecVal, "5"), (DataType, "%")],
      gives Scss "Values: strings and their escapes" "a { b: \"\\1F46D x\" 'y' }" [(String', "\""), (SpecialChar, "\\1F46D "), (String', "x\""), (String', "'y'")],
      gives Scss "Values: a string that is not closed" "$a: \"b\n$c: 1" [(String', "\"b"), (Variable, "$c"), (DecVal, "1")],
      gives Scss "Values: url()" "a { b: url(//c/d.png) }" [(Function, "url("), (String', "//c/d.png"), (Function, ")")],
      gives Scss "Values: colors" "$a: #06c;" [(Constant, "#06c")],
      gives Scss "Media Queries" "@media screen and (min-width: 600px) {}" [(Import, "@media"), (Operator, "and"), (Keyword, "min-width"), (DecVal, "600"), (DataType, "px")],
      plain Scss "type selectors have no kind" "main p { }" ["main", "p"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["#{", "(", "[", "a:not(", "{"]
