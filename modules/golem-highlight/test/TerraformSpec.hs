-- | Terraform: the HCL native syntax specification and the Terraform language.
module TerraformSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Terraform"
    [ is "Comments and Whitespace" "# a\nb // c \"\n/* d\ne */ 1" [(Comment, "# a"), (Comment, "// c \""), (Comment, "/* d"), (Comment, "e */"), (DecVal, "1")],
      is "Comments and Whitespace: not closed" "/* a\nb" [(Comment, "/* a"), (Comment, "b")],
      is "Numeric Literals" "[1, 2.5, 3e4, 5.6E-7]" [(DecVal, "1"), (Float', "2.5"), (Float', "3e4"), (Float', "5.6E-7")],
      is
        "Operators and Delimiters"
        "a = -b * 2 >= c && !d ? e : f..."
        [(Attribute, "a"), (Operator, "="), (Operator, "-"), (Operator, "*"), (DecVal, "2"), (Operator, ">="), (Operator, "&&"), (Operator, "!"), (Operator, "?"), (Operator, "...")],
      is
        "Blocks: a type and labels"
        "resource \"x\" \"y\" {\n  lifecycle {\n    a = 1\n  }\n}\nfoo bar {}"
        [(Keyword, "resource"), (String', "\"x\""), (String', "\"y\""), (Keyword, "lifecycle"), (Attribute, "a"), (Operator, "="), (DecVal, "1"), (Keyword, "foo")],
      none "Blocks: a label of an identifier" "foo bar {}" ["bar"],
      is "Attribute Definitions" "for = 1\n\"k\" = 2\na-b= 3\nc == 4" [(Attribute, "for"), (Operator, "="), (String', "\"k\""), (Operator, "="), (Attribute, "a-b"), (Operator, "="), (Operator, "==")],
      is "Literal Values" "[true, false, null, a.null]" [(Constant, "true"), (Constant, "false"), (Constant, "null")],
      none "Attribute Access" "[a.null, a.0.string, nullable]" ["null", "0", "string"],
      is
        "For Expressions"
        "{for k, v in var.a : k => v... if v != \"\"}"
        [(ControlFlow, "for"), (ControlFlow, "in"), (Variable, "var"), (Operator, "=>"), (Operator, "..."), (ControlFlow, "if"), (Operator, "!="), (String', "\"\"")],
      is "Splat Operators" "a[*].b" [(Operator, "*")],
      is
        "Function Calls"
        "max(a, mine(1), provider::x::y(2))"
        [(BuiltIn, "max"), (Function, "mine"), (DecVal, "1"), (Function, "provider::x::y"), (DecVal, "2")],
      is "Type Constraints" "type = map(object({ a = optional(string) }))" [(Attribute, "type"), (Operator, "="), (DataType, "map"), (DataType, "object"), (Attribute, "a"), (Operator, "="), (DataType, "optional"), (DataType, "string")],
      is
        "References to Named Values"
        "[local.a, module.b.c, each.key, path.root, data.d.e, self.f, terraform.workspace, count.index]"
        [(Variable, "local"), (Variable, "module"), (Variable, "each"), (Variable, "path"), (Variable, "data"), (Variable, "self"), (Variable, "terraform"), (Variable, "count")],
      is
        "Quoted Template Expressions"
        "\"a\\n\\u00e9 $${b} %%{ ${upper(\"c${1}\")} $d\" + 1"
        [(String', "\"a"), (SpecialChar, "\\n\\u00e9"), (String', " "), (SpecialChar, "$${"), (String', "b} "), (SpecialChar, "%%{"), (String', " "), (SpecialString, "${"), (BuiltIn, "upper"), (String', "\"c"), (SpecialString, "${"), (DecVal, "1"), (SpecialString, "}"), (String', "\""), (SpecialString, "}"), (String', " $d\""), (Operator, "+")],
      is "Quoted Template Expressions: not closed" "a = \"b\nc = 1" [(String', "\"b"), (Attribute, "c")],
      is
        "Template Interpolations: braces inside, strip markers"
        "\"${~ {a = 1} ~}b\""
        [(String', "\""), (SpecialString, "${~"), (Attribute, "a"), (Operator, "="), (DecVal, "1"), (SpecialString, "~}"), (String', "b\"")],
      is
        "Template Directives"
        "\"%{ if a ~}b%{ else }c%{endif}%{ for x in y }%{ endfor }\""
        [(String', "\""), (SpecialString, "%{"), (ControlFlow, "if"), (SpecialString, "~}"), (String', "b"), (SpecialString, "%{"), (ControlFlow, "else"), (SpecialString, "}"), (String', "c"), (SpecialString, "%{"), (ControlFlow, "endif"), (SpecialString, "}%{"), (ControlFlow, "for"), (ControlFlow, "in"), (SpecialString, "}%{"), (ControlFlow, "endfor"), (SpecialString, "}"), (String', "\"")],
      is
        "Heredoc Template Expressions"
        "a = <<EOT\nb \\n \"${c.d}\" $${\n  EOT\nEOT\ne = 1"
        [(Attribute, "a"), (Operator, "="), (Operator, "<<EOT"), (String', "b \\n \""), (SpecialString, "${"), (SpecialString, "}"), (String', "\" "), (SpecialChar, "$${"), (String', "  EOT"), (Operator, "EOT"), (Attribute, "e")],
      is "Heredoc Template Expressions: <<-" "a(<<-X\n  b\n  X\n, 1)" [(Operator, "<<-X"), (String', "  b"), (Operator, "  X"), (DecVal, "1")],
      is "Heredoc Template Expressions: not closed" "<<X\na\nXY" [(Operator, "<<X"), (String', "a"), (String', "XY")],
      is "omitted code" "variable \"a\" {\n  ...\n}\nb = 1" [(Keyword, "variable"), (Operator, "..."), (Attribute, "b")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Terraform
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Terraform

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["\"${", "\"%{ if {", "<<A\n", "/*", "a \"b"]
