-- | Django templates: the documentation of Django 6.0, over HTML.
module DjangoTemplateSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "DjangoTemplate"
    [ is "Variables" "a {{ b.c.0 }} d" [(Function, "{{"), (Variable, "b.c.0"), (Function, "}}")],
      is
        "Filters"
        "{{ a|join:\", \"|mine|add:-2.5 }}"
        [(Variable, "a"), (Operator, "|"), (BuiltIn, "join"), (Operator, ":"), (String', "\", \""), (Operator, "|"), (Function, "mine"), (Operator, "|"), (BuiltIn, "add"), (Operator, ":-"), (Float', "2.5"), (Function, "}}")],
      is
        "Tags"
        "{% if a > 1 and not b is None %}{% elif 'c' in d %}{% endif %}"
        [ (Function, "{%"),
          (ControlFlow, "if"),
          (Variable, "a"),
          (Operator, ">"),
          (DecVal, "1"),
          (Keyword, "and"),
          (Keyword, "not"),
          (Variable, "b"),
          (Keyword, "is"),
          (Constant, "None"),
          (Function, "%}{%"),
          (ControlFlow, "elif"),
          (String', "'c'"),
          (Keyword, "in"),
          (Variable, "d"),
          (Function, "%}{%"),
          (ControlFlow, "endif"),
          (Function, "%}")
        ],
      is
        "Built-in tag reference: extends, load, block"
        "{% extends \"a\" %}{% load b from c %}{% block d %}{% endblock d %}{% mine e=1 %}"
        [(Import, "extends"), (String', "\"a\""), (Import, "load"), (Keyword, "from"), (Keyword, "block"), (Keyword, "endblock"), (Function, "%}{%"), (Function, "mine"), (Variable, "e"), (Operator, "="), (DecVal, "1")],
      is
        "Built-in tag reference: for"
        "{% for a in b reversed %}{% empty %}{% endfor %}"
        [(ControlFlow, "for"), (Variable, "a"), (Keyword, "in"), (Variable, "b"), (Keyword, "reversed"), (ControlFlow, "empty"), (ControlFlow, "endfor")],
      is "Comments: one line" "{# {% if %} #}{{ a }}\n{# b\n{{ c }}" [(Comment, "{# {% if %} #}"), (Variable, "a"), (Comment, "{# b"), (Variable, "c")],
      is
        "comment"
        "{% comment \"a\" %}{{ b }}\n<c>{% endcomment %}{{ d }}"
        [(Keyword, "comment"), (String', "\"a\""), (Comment, "{{ b }}"), (Comment, "<c>"), (Function, "{%"), (Keyword, "endcomment"), (Variable, "d")],
      is "comment: not closed" "{% comment %}{{ b }}\n<c>" [(Comment, "{{ b }}"), (Comment, "<c>")],
      is
        "verbatim: the name of the end"
        "{% verbatim x %}{{ a }}<b>{% endverbatim %}{% endverbatim x %}{{ c }}"
        [(Function, "{%"), (Keyword, "verbatim"), (Variable, "x"), (Function, "%}"), (DataType, "<"), (Keyword, "b"), (DataType, ">"), (Function, "{%"), (Keyword, "endverbatim"), (Variable, "x"), (Function, "%}{{"), (Variable, "c")],
      none "verbatim: the text" "{% verbatim %}{{ a }} {% if b %}{% endverbatim %}" ["{{ a", "if", "b %}{%"],
      is "Translation: _() and the tags of i18n" "{% translate _(\"a\") noop %}{% blocktrans trimmed %}b{% plural %}" [(Keyword, "translate"), (Function, "_"), (String', "\"a\""), (Keyword, "noop"), (Keyword, "blocktrans"), (Keyword, "trimmed"), (Keyword, "plural")],
      is
        "HTML: tags, attributes and references"
        "<!DOCTYPE html><a b='c' d>&amp;</a>"
        [(DataType, "<!DOCTYPE"), (DataType, "><"), (Keyword, "a"), (Other, "b"), (Operator, "="), (String', "'c'"), (Other, "d"), (DataType, ">"), (DecVal, "&amp;"), (DataType, "</"), (Keyword, "a"), (DataType, ">")],
      is
        "HTML: a template within a tag"
        "<a {% if b %}c{% endif %} d=\"{% url \"e\" %}f{{ g }}\" h={{ i }}>"
        [(Keyword, "a"), (ControlFlow, "if"), (Other, "c"), (Other, "d"), (String', "\""), (Keyword, "url"), (String', "\"e\""), (String', "f"), (Variable, "g"), (String', "\""), (Other, "h"), (Variable, "i"), (DataType, ">")],
      is "HTML: a template within a comment" "<!-- a {{ b }} c -->" [(Comment, "<!-- a "), (Variable, "b"), (Comment, " c -->")],
      is
        "HTML: script and style"
        "<script>if (a) b = \"c{{ d }}\"; // it's\n</script><style>a { b: 2 }</style>"
        [(Keyword, "script"), (ControlFlow, "if"), (String', "\"c"), (Variable, "d"), (String', "\""), (Comment, "// it's"), (Keyword, "script"), (Keyword, "style"), (Keyword, "b"), (DecVal, "2"), (Keyword, "style")],
      is "HTML: a script of JSON" "<script type=\"application/json\">{\"a\": {{ b }}, \"c\": 1}</script>" [(DataType, "\"a\""), (Variable, "b"), (DecVal, "1")],
      none "text" "a { b } % #} }} %} c" ["a", "{", "}", "c"],
      is "tags not closed, omitted code" "{% if a\n{{ b\n...\n<c d=\"{{ e }}" [(ControlFlow, "if"), (Variable, "a"), (Variable, "b"), (Keyword, "c"), (Variable, "e")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives DjangoTemplate
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain DjangoTemplate

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["{% a ", "{{ ", "<a b=\"", "{% verbatim a %}", "<script>\""]
