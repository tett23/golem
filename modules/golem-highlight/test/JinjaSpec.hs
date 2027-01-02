-- | Jinja: the Template Designer Documentation.
module JinjaSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Jinja"
    [ gives Jinja "Synopsis: statements" "{% if a %}b{% endif %}" [(RegionMarker, "{%"), (ControlFlow, "if"), (RegionMarker, "%}"), (RegionMarker, "{%"), (ControlFlow, "endif"), (RegionMarker, "%}")],
      plain Jinja "Synopsis: text and names" "<if a=\"1\">{{ b.if }}" ["if", "a", "1", "b"],
      gives Jinja "Whitespace Control" "{%- set a = 1 -%} {{- a -}}" [(RegionMarker, "{%-"), (Keyword, "set"), (Operator, "="), (DecVal, "1"), (RegionMarker, "-%}"), (RegionMarker, "{{-"), (RegionMarker, "-}}")],
      gives Jinja "Comments" "a {# b\nc #} d" [(Comment, "{# b"), (Comment, "c #}")],
      gives Jinja "Comments: not closed" "{# a\n{{ 1 }}" [(Comment, "{# a"), (Comment, "{{ 1 }}")],
      gives Jinja "Escaping: raw" "{% raw %}{{ 1 }}{% endraw %}" [(Keyword, "raw"), (RegionMarker, "%}"), (RegionMarker, "{%"), (Keyword, "endraw"), (RegionMarker, "%}")],
      plain Jinja "Escaping: raw text" "{% raw %}{{ abc }}" ["abc"],
      gives Jinja "Literals: strings" "{{ \"a\\nb\" ~ 'c' }}" [(String', "\"a\\nb\""), (Operator, "~"), (String', "'c'")],
      gives Jinja "Literals: a string that is not closed" "{{ 'a\n1 }}" [(String', "'a"), (DecVal, "1"), (RegionMarker, "}}")],
      gives Jinja "Literals: numbers" "{{ 123_456, 42.23, 42.1e2 }}" [(DecVal, "123_456"), (Float', "42.23"), (Float', "42.1e2")],
      gives Jinja "Literals: a dict before the end" "{{ {'a': true}}}" [(Operator, "{"), (String', "'a'"), (Constant, "true"), (Operator, "}"), (RegionMarker, "}}")],
      gives Jinja "For" "{% for a in b if not c recursive %}" [(ControlFlow, "for"), (Operator, "in"), (ControlFlow, "if"), (Operator, "not"), (ControlFlow, "recursive")],
      gives Jinja "Import" "{% from 'a' import b as c without context %}" [(Import, "from"), (String', "'a'"), (Import, "import"), (Import, "as"), (Import, "without"), (Import, "context")],
      gives Jinja "Macros" "{% macro input(a='') %}{{ caller() }}" [(Keyword, "macro"), (Function, "input"), (Operator, "("), (Operator, "="), (String', "''"), (Operator, ")"), (BuiltIn, "caller"), (Operator, "()")],
      gives Jinja "Template Inheritance" "{% extends 'a' %}{% block b scoped required %}" [(Keyword, "extends"), (Keyword, "block"), (Keyword, "scoped"), (Keyword, "required")],
      gives Jinja "Filters" "{{ a|join(', ')|mine }}{% filter upper %}" [(Operator, "|"), (BuiltIn, "join"), (Operator, ")|"), (Function, "mine"), (Keyword, "filter"), (BuiltIn, "upper")],
      gives Jinja "Tests" "{{ a is not defined and b is divisibleby 3 }}" [(Operator, "is"), (Operator, "not"), (BuiltIn, "defined"), (Operator, "and"), (Operator, "is"), (BuiltIn, "divisibleby"), (DecVal, "3")],
      gives Jinja "Math" "{{ a // 2 ** 3 }}" [(Operator, "//"), (DecVal, "2"), (Operator, "**")],
      gives Jinja "omitted code" "{% if a %}\n...\n{% else" [(ControlFlow, "if"), (RegionMarker, "%}"), (RegionMarker, "{%"), (ControlFlow, "else")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["{{", "{%", "{#", "{", "("]
