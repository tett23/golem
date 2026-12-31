-- | GDScript, as the documentation of Godot Engine 4 describes it.
module GdScriptSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "GdScript"
    [ gives GdScript "Keywords: control" "if a:\n\tpass\nelif b:\n\treturn" [(ControlFlow, "if"), (ControlFlow, "pass"), (ControlFlow, "elif"), (ControlFlow, "return")],
      gives GdScript "Keywords: declarations and operators" "static func f(): return not a and b" [(Keyword, "static"), (Keyword, "func"), (Function, "f"), (ControlFlow, "return"), (Keyword, "not"), (Keyword, "and")],
      plain GdScript "Keywords: a longer name is no keyword" "variable + is_on + format" ["var", "is_on", "for"],
      gives GdScript "Built-in types" "var a: Vector2i = Vector2(1, 2) as Array[int]" [(DataType, "Vector2i"), (Operator, "="), (DataType, "Vector2"), (DecVal, "1"), (Keyword, "as"), (DataType, "Array"), (DataType, "int")],
      gives GdScript "Literals: numbers" "[45, 0x8f51, 0b10_10, 3.14, 58.1e-10, 1_000]" [(DecVal, "45"), (BaseN, "0x8f51"), (BaseN, "0b10_10"), (Float', "3.14"), (Float', "58.1e-10"), (DecVal, "1_000")],
      gives GdScript "Literals: strings and their escapes" "\"a\\n\\u0041\" + 'b'" [(String', "\"a"), (SpecialChar, "\\n\\u0041"), (String', "\""), (Operator, "+"), (String', "'b'")],
      gives GdScript "Literals: a string in three quotation marks" "\"\"\"a \"b\"\nc\"\"\"" [(String', "\"\"\"a \"b\""), (String', "c\"\"\"")],
      gives GdScript "Literals: a string that is not closed" "var a = \"b\nvar" [(String', "\"b"), (Keyword, "var")],
      gives GdScript "Literals: raw strings" "r\"a\\\"b\" + 1" [(VerbatimString, "r\"a\\\"b\""), (Operator, "+"), (DecVal, "1")],
      gives GdScript "Literals: names of signals and paths" "[&\"run\", ^\"A/B\"]" [(SpecialString, "&\"run\""), (SpecialString, "^\"A/B\"")],
      gives GdScript "Literals: nodes" "$A/B.hide(%Bar)" [(Variable, "$A/B"), (Function, "hide"), (Variable, "%Bar")],
      gives GdScript "Operators: a remainder names no node" "a %b + \"%d\" % c" [(Operator, "%"), (Operator, "+"), (String', "\"%d\""), (Operator, "%")],
      gives GdScript "Literals: constants" "[null, true, PI, INF]" [(Constant, "null"), (Constant, "true"), (Constant, "PI"), (Constant, "INF")],
      gives GdScript "Annotations" "@export_range(0, 1) var a" [(Attribute, "@export_range"), (DecVal, "0"), (DecVal, "1"), (Keyword, "var")],
      gives GdScript "Comments and code regions" "#region A\nx # b\n#endregion" [(RegionMarker, "#region A"), (Comment, "# b"), (RegionMarker, "#endregion")],
      gives GdScript "Documentation comments" "## Uses [param a].\n## @deprecated: b" [(Documentation, "## Uses "), (Annotation, "[param a]"), (Documentation, "."), (Documentation, "## "), (Annotation, "@deprecated"), (Documentation, ": b")],
      gives GdScript "@GlobalScope: methods" "print(lerpf(a, b))" [(BuiltIn, "print"), (BuiltIn, "lerpf")],
      gives GdScript "Operators" "x := a ** 2 -> b" [(Operator, ":="), (Operator, "**"), (DecVal, "2"), (Operator, "->")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "[", "{", "\"\"\"", "$"]
