-- | GraphQL: the specification, October 2021 Edition.
module GraphQlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "GraphQl"
    [ gives GraphQl "2.3 Operations and 2.10 Variables" "query A($b: Int = 1) { c(d: $b) }" [(Keyword, "query"), (Variable, "$b"), (DataType, "Int"), (DecVal, "1"), (Variable, "$b")],
      gives GraphQl "2.8 Fragments" "fragment a on B { ... on C { d } ...e }" [(Keyword, "fragment"), (Keyword, "on"), (Keyword, "on")],
      plain GraphQl "2.4 Selection Sets: fields are no keywords" "{ type input on: query }" ["type", "input", "on", "query"],
      gives GraphQl "2.9.1 Int Value and 2.9.2 Float Value" "{ a(b: -10, c: 1.5e-3, d: 2E5) }" [(DecVal, "-10"), (Float', "1.5e-3"), (Float', "2E5")],
      gives GraphQl "2.9.3 Boolean Value and 2.9.5 Null Value" "{ a(b: [true, null]) }" [(Constant, "true"), (Constant, "null")],
      gives GraphQl "2.9.4 String Value" "{ a(b: \"c\\n\\u00e9\") }" [(String', "\"c"), (SpecialChar, "\\n\\u00e9"), (String', "\"")],
      gives GraphQl "2.9.4 String Value: block strings" "\"\"\"\na \"b\" \\\"\"\" c\n\"\"\"\ntype D" [(String', "\"\"\""), (String', "a \"b\" "), (SpecialChar, "\\\"\"\""), (String', " c"), (String', "\"\"\""), (Keyword, "type")],
      gives GraphQl "2.9.4 String Value: not closed" "\"a\ntype B" [(String', "\"a"), (Keyword, "type")],
      gives GraphQl "2.12 Directives" "{ a @include(if: true) }" [(Attribute, "@include"), (Constant, "true")],
      gives GraphQl "2.1.4 Comments" "a # \"b\nenum C { D }" [(Comment, "# \"b"), (Keyword, "enum")],
      gives GraphQl "3.3 Schema" "schema { query: Query }" [(Keyword, "schema"), (Keyword, "query")],
      gives GraphQl "3.4.3 Type Extensions and interfaces" "extend type A implements B & C { d: [ID!] }" [(Keyword, "extend"), (Keyword, "type"), (Keyword, "implements"), (DataType, "ID")],
      gives GraphQl "3.13 Directives" "directive @a(b: Float) repeatable on FIELD" [(Keyword, "directive"), (Attribute, "@a"), (DataType, "Float"), (Keyword, "repeatable"), (Keyword, "on")],
      plain GraphQl "3.13 Directives: locations" "directive @a on FIELD | QUERY" ["FIELD", "QUERY"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["{", "(", "[", "\"\"\"", "schema {"]
