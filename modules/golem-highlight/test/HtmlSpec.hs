-- | HTML: the HTML Living Standard of WHATWG, 13 "The HTML syntax".
module HtmlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Html"
    [ is "13.1.1 The DOCTYPE" "<!DOCTYPE html>" [(DataType, "<!DOCTYPE"), (DataType, ">")],
      is
        "13.1.2 Elements: start tags and end tags"
        "<p>a<br/></p>"
        [(DataType, "<"), (Keyword, "p"), (DataType, ">"), (DataType, "<"), (Keyword, "br"), (DataType, "/></"), (Keyword, "p"), (DataType, ">")],
      none "13.1.2 Elements: text" "<p>text</p>" ["text"],
      is
        "13.1.2.3 Attributes"
        "<a b='1' c=x d e = \"&lt;f\">"
        [ (Keyword, "a"),
          (Other, "b"),
          (Operator, "="),
          (String', "'1'"),
          (Other, "c"),
          (Operator, "="),
          (String', "x"),
          (Other, "d"),
          (Other, "e"),
          (Operator, "="),
          (String', "\""),
          (DecVal, "&lt;"),
          (String', "f\""),
          (DataType, ">")
        ],
      is "13.1.2.3 Attributes: a value over lines" "<a b=\"c\nd\">" [(String', "\"c"), (String', "d\""), (DataType, ">")],
      is "13.1.4 Character references" "x &amp; &#169; &#xA9; y" [(DecVal, "&amp;"), (DecVal, "&#169;"), (DecVal, "&#xA9;")],
      none "13.1.4 Character references: ambiguous ampersands" "a & b, c < d" ["&", "<"],
      is "13.1.5 CDATA sections" "<svg><![CDATA[ a < b ]]></svg>" [(Comment, "<![CDATA[ a < b ]]>"), (Keyword, "svg")],
      is "13.1.6 Comments" "<!-- a\nb -->c" [(Comment, "<!-- a"), (Comment, "b -->")],
      is "13.1.6 Comments: not closed" "<!-- a\nb" [(Comment, "<!-- a"), (Comment, "b")],
      is
        "13.1.2 Elements: script holds JavaScript, style holds CSS"
        "<script>if (a) 1 // </b\n</script><style>a { b: 2 }</style>"
        [(Keyword, "script"), (ControlFlow, "if"), (DecVal, "1"), (Comment, "// </b"), (Keyword, "script"), (Keyword, "style"), (Keyword, "b"), (DecVal, "2"), (Keyword, "style")],
      is "4.12.1 The script element: JSON" "<script type=\"importmap\">{\"a\": 1}</script>" [(DataType, "\"a\""), (DecVal, "1")],
      none "4.12.1 The script element: data blocks" "<script type=\"text/x\">let a = 1</script>" ["let", "1"],
      is "4.12.1 The script element: not closed" "<script>\nlet a" [(Keyword, "script"), (Keyword, "let")],
      none "13.1.2 Elements: escapable raw text" "<title>a <b> c</title>" ["b"],
      is "omitted code, tags not closed" "...\n<a href=\"x\n" [(Keyword, "a"), (Other, "href"), (String', "\"x")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Html
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Html

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["<a ", "<", "<!--", "<a b=\"", "&"]
