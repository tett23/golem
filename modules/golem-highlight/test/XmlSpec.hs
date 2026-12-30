-- | XML: Extensible Markup Language (XML) 1.0 (Fifth Edition).
module XmlSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Xml"
    [ is "2.8 Prolog and Document Type Declaration: the XML declaration" "<?xml version=\"1.0\"?>" [(Function, "<?xml"), (Other, "version="), (String', "\"1.0\""), (Function, "?>")],
      is "2.6 Processing Instructions" "<?go a=\"b\"?>" [(Function, "<?go"), (Function, "?>")],
      is
        "2.8 Prolog and Document Type Declaration"
        "<!DOCTYPE a SYSTEM \"a.dtd\" [\n<!ELEMENT a (#PCDATA)>\n]>\n<a/>"
        [(DataType, "<!DOCTYPE"), (DataType, "a"), (String', "\"a.dtd\""), (DataType, "["), (DataType, "<!ELEMENT"), (DataType, "a"), (DataType, ">"), (DataType, "]>"), (Keyword, "a")],
      is "3.1 Start-Tags, End-Tags, and Empty-Element Tags" "<x:a b = 'c&lt;'>d</x:a>" [(Keyword, "x:a"), (Other, "b"), (Other, "="), (String', "'c"), (DecVal, "&lt;"), (String', "'"), (Keyword, "x:a")],
      none "2.4 Character Data and Markup" "<a>text</a>" ["text", "<", ">"],
      is "4.1 Character and Entity References" "&amp;&#10; &#xA;" [(DecVal, "&amp;&#10;"), (DecVal, "&#xA;")],
      is "4.2 Entity Declarations" "<!ENTITY % p \"&#38;x\"> %p;" [(DataType, "<!ENTITY"), (DataType, "p"), (String', "\""), (DecVal, "&#38;"), (String', "x\""), (DataType, ">")],
      is "2.5 Comments" "<!-- a\n<b> --><c/>" [(Comment, "<!-- a"), (Comment, "<b> -->"), (Keyword, "c")],
      is "2.7 CDATA Sections" "<![CDATA[ <a> & ]]><b/>" [(BaseN, "<![CDATA["), (BaseN, "]]>"), (Keyword, "b")],
      none "2.7 CDATA Sections: their text" "<![CDATA[ <a> ]]>" ["a>"],
      is "a number as text, omitted code, a value not closed" "<a>1</a>\n...\n<b c=\"d\n" [(Keyword, "a"), (Keyword, "b"), (Other, "c="), (String', "\"d")],
      is "2.5 Comments: not closed" "<!-- a\nb" [(Comment, "<!-- a"), (Comment, "b")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Xml
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Xml

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["<a ", "<a>", "<!DOCTYPE a [", "<![CDATA[", "<a b=\"&"]
