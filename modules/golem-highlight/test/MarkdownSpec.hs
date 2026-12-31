-- | Markdown: CommonMark 0.31.2, and the tables and task lists of GitHub Flavored Markdown 0.29.
module MarkdownSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Markdown"
    [ is "4.2 ATX headings" "# A *b* `c`\ntext\n###### D ##" [(Function, "# A *b* `c`"), (Function, "###### D ##")],
      none "4.2 ATX headings: seven marks, no space" "####### a\n\n#b" ["a", "b"],
      is "4.3 Setext headings" "Title\n=====\n\nSub\n---\n" [(Function, "Title"), (Function, "====="), (Function, "Sub"), (Function, "---")],
      none "4.1 Thematic breaks" "a\n\n---\n\n* * *\n" ["-", "*"],
      is "4.4 Indented code blocks" "a\n\n    b *c*\n\n\td\n\ne" [(Information, "    b *c*"), (Information, "\td")],
      none "4.4 Indented code blocks: they do not interrupt a paragraph" "a\n    b" ["b"],
      is "4.5 Fenced code blocks: a known language" "```js\nlet a = 1\n```\nb `c`" [(Information, "```js"), (Keyword, "let"), (DecVal, "1"), (Information, "```"), (Information, "`c`")],
      none "4.5 Fenced code blocks: a language that is not known" "```nope\nlet a\n```\n" ["let a"],
      is "4.5 Fenced code blocks: a longer fence" "~~~~\n~~~\nb\n~~~~\n`c`" [(Information, "~~~"), (Information, "b"), (Information, "~~~~"), (Information, "`c`")],
      is "4.5 Fenced code blocks: not closed" "```json\n[1,\n" [(Information, "```json"), (DecVal, "1")],
      is "4.6 HTML blocks" "<div class=\"a\">\n*b*\n</div>" [(DataType, "<"), (Keyword, "div"), (Other, "class"), (Operator, "="), (String', "\"a\""), (DataType, ">"), (DataType, "</"), (Keyword, "div")],
      is "4.7 Link reference definitions" "[a]: http://b 'c'\n" [(Other, "[a]: http://b 'c'")],
      is "5.1 Block quotes" "> a `b`\n> c\n\nd" [(Attribute, "> a "), (Information, "`b`"), (Attribute, "> c")],
      is "5.2 List items" "- a\n  - `b`\n\n10. c\n2) d" [(SpecialString, "- "), (SpecialString, "- "), (Information, "`b`"), (SpecialString, "10. "), (SpecialString, "2) ")],
      is "5.2 List items: a fenced code block in one" "- a\n\n  ```js\n  let b\n  ```\n- c" [(Information, "```js"), (Keyword, "let"), (Information, "```"), (SpecialString, "- ")],
      none "5.2 List items: a paragraph in one is not code" "- a\n\n    b\n" ["b"],
      is "GFM 5.3 Task list items" "- [ ] a\n- [x] b" [(Variable, "[ ]"), (Variable, "[x]")],
      is "GFM 4.10 Tables" "| a | b |\n|---|--:|\n| 1 | `c` |\n" [(Preprocessor, "|"), (Preprocessor, "|---|--:|"), (Preprocessor, "|"), (Information, "`c`"), (Preprocessor, "|")],
      none "GFM 4.10 Tables: a cell ends in a code span" "| a | b |\n|---|---|\n| `c | d` |" ["c", "d"],
      is "GFM 4.10 Tables: an escaped mark in a code span" "| a |\n|---|\n| `c\\|d` |" [(Information, "`c\\|d`")],
      is "2.4 Backslash escapes" "\\* \\# \\a" [(SpecialChar, "\\*"), (SpecialChar, "\\#")],
      is "2.5 Entity and numeric character references" "&copy; &#35; &#x22;" [(DecVal, "&copy;"), (DecVal, "&#35;"), (DecVal, "&#x22;")],
      is "6.1 Code spans" "a ``b ` c`` d `e\nf` g" [(Information, "``b ` c``"), (Information, "`e"), (Information, "f`")],
      none "6.1 Code spans: not closed" "a `b c\n\nd" ["b"],
      none "6.2 Emphasis and strong emphasis" "*a* **b** _c_" ["a", "b", "c"],
      is "6.3 Links" "[a](b \"c\") [d][e]" [(Comment, "["), (Other, "a"), (Comment, "](b \"c\")"), (Comment, "["), (Other, "d"), (Comment, "][e]")],
      is "6.4 Images" "x ![a](b.png) y" [(Alert, "![a](b.png)")],
      is "6.5 Autolinks" "x <https://a.example/b> y" [(Other, "<https://a.example/b>")],
      is "6.6 Raw HTML" "a <b> <!-- c --> </b>" [(DataType, "<"), (Keyword, "b"), (DataType, ">"), (Comment, "<!-- c -->"), (DataType, "</"), (Keyword, "b")],
      none "numbers and words are text" "a 1 snake_case 2 < 3 & 4" ["1", "snake", "<", "&"]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Markdown
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Markdown

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["> ", "- ", "[", "`` ` ", "<a ", "\n```a\n"]
