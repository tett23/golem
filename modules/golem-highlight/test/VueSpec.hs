-- | Vue: the single-file components and the templates of the documentation of Vue 3.
module VueSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Vue"
    [ is
        "SFC: script and style"
        "<script setup>\nlet a = 1 // b\n</script>\n<style scoped>\na { b: 2 }\n</style>"
        [(Keyword, "script"), (Other, "setup"), (Keyword, "let"), (DecVal, "1"), (Comment, "// b"), (DataType, "</"), (Keyword, "script"), (Keyword, "style"), (Keyword, "b"), (DecVal, "2"), (Keyword, "style")],
      is "SFC: lang" "<script lang=\"ts\">\nlet a: number\n</script>" [(String', "\"ts\""), (Keyword, "let"), (DataType, "number"), (Keyword, "script")],
      none "SFC: a pre-processor that is not known" "<template lang=\"pug\">\np(a=\"b\") {{ 1 }}\n</template>\n<style lang='styl'>\na\n  b: 2\n</style>" ["p(", "b\")", "1", "2"],
      is "SFC: a custom block of data" "<i18n lang=\"json\">\n{\"a\": 1}\n</i18n><b>" [(Keyword, "i18n"), (DataType, "\"a\""), (DecVal, "1"), (Keyword, "i18n"), (Keyword, "b")],
      none "HTML: lang is a language of people elsewhere" "<p lang=\"en\">if a</p>" ["if"],
      is "SFC: comments" "<!-- a\nb --><c>" [(Comment, "<!-- a"), (Comment, "b -->"), (Keyword, "c")],
      is
        "Text Interpolation"
        "<p>a {{ b + 1 ? 'c' : \"d\" }} e</p>"
        [(SpecialString, "{{"), (Operator, "+"), (DecVal, "1"), (Operator, "?"), (String', "'c'"), (Operator, ":"), (String', "\"d\""), (SpecialString, "}}"), (DataType, "</"), (Keyword, "p")],
      is "Text Interpolation: TypeScript" "<script lang=\"ts\"></script>{{ (a as number) }}" [(SpecialString, "{{"), (Import, "as"), (DataType, "number"), (SpecialString, "}}")],
      is
        "Directives, arguments, modifiers, shorthands"
        "<a v-if=\"b > 1\" v-on:c.d='e(2)' :f=\"3\" @g.h=\"i++\" .j=\"4\" :k v-else>"
        [ (Other, "v-if"),
          (Operator, "="),
          (String', "\""),
          (Operator, ">"),
          (DecVal, "1"),
          (String', "\""),
          (Other, "v-on:c.d"),
          (String', "'"),
          (DecVal, "2"),
          (String', "'"),
          (Other, ":f"),
          (DecVal, "3"),
          (Other, "@g.h"),
          (Operator, "++"),
          (Other, ".j"),
          (DecVal, "4"),
          (Other, ":k"),
          (Other, "v-else"),
          (DataType, ">")
        ],
      is "Dynamic Arguments" "<a :[b]=\"1\" @[c].d=\"2\">" [(Other, ":["), (Other, "]"), (DecVal, "1"), (Other, "@["), (Other, "].d"), (DecVal, "2")],
      is "v-for" "<a v-for=\"(b, i) in 10\" /><a v-for=\"{ c } of d\">" [(Other, "v-for"), (Keyword, "in"), (DecVal, "10"), (DataType, "/><"), (Other, "v-for"), (Keyword, "of"), (String', "\""), (DataType, ">")],
      is "v-for: the other quotes inside" "<a v-for=\"b in ['c']\" d>" [(Keyword, "in"), (String', "'c'"), (Other, "d")],
      is "v-slot" "<a #b=\"{ c }\" v-slot:d=\"e\">" [(Other, "#b"), (String', "\""), (Other, "v-slot:d"), (DataType, ">")],
      is "an attribute without a directive" "<a b=\"1 + c\" d=e f>&amp;" [(Other, "b"), (Operator, "="), (String', "\"1 + c\""), (Other, "d"), (Operator, "="), (String', "e"), (Other, "f"), (DataType, ">"), (DecVal, "&amp;")],
      is "a directive over lines" "<a :b=\"{\n  c: 1\n}\">" [(Other, ":b"), (DecVal, "1"), (String', "\""), (DataType, ">")],
      is "omitted code, not closed" "...\n<a :b=\"1\n" [(Keyword, "a"), (Other, ":b"), (DecVal, "1")],
      is "script: not closed" "<script>\nlet a" [(Keyword, "script"), (Keyword, "let")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Vue
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Vue

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["<a ", "{{", "<a :b=\"", "<script>", "<!--"]
