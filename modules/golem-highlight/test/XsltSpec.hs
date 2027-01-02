-- | XSLT 3.0 and 2.0, with XPath 3.1, over XML 1.0.
module XsltSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Xslt"
    [ gives Xslt "XSLT Namespace: elements" "<xsl:if test=\"a\"><br/></xsl:if>" [(BuiltIn, "xsl:if"), (Other, "test="), (String', "\""), (Keyword, "br"), (BuiltIn, "xsl:if")],
      gives Xslt "XML: other elements and their attributes" "<a b='c&lt;'>d</a>" [(Keyword, "a"), (Other, "b="), (String', "'c"), (DecVal, "&lt;"), (String', "'"), (Keyword, "a")],
      gives Xslt "XML: the declaration" "<?xml version=\"1.0\"?>" [(Function, "<?xml"), (Other, "version="), (String', "\"1.0\""), (Function, "?>")],
      gives Xslt "XML: comments" "<!-- a\n<b> --><c/>" [(Comment, "<!-- a"), (Comment, "<b> -->"), (Keyword, "c")],
      gives Xslt "XML: a comment that is not closed" "<!-- a\nb" [(Comment, "<!-- a"), (Comment, "b")],
      gives Xslt "XML: CDATA sections and references" "<![CDATA[ a ]]>&#160;" [(BaseN, "<![CDATA["), (BaseN, "]]>"), (DecVal, "&#160;")],
      gives Xslt "XML: an entity of the document type" "<!DOCTYPE a [ <!ENTITY nbsp \"&#160;\"> ]>\n<a/>" [(DataType, "<!DOCTYPE"), (DataType, "["), (DataType, "<!ENTITY"), (String', "\""), (DecVal, "&#160;"), (String', "\""), (DataType, ">"), (DataType, "]>"), (Keyword, "a")],
      gives Xslt "Attribute value templates" "<a b=\"x{$c}{{y}}\"/>" [(String', "\"x"), (Operator, "{"), (Variable, "$c"), (Operator, "}"), (SpecialChar, "{{"), (String', "y"), (SpecialChar, "}}"), (String', "\"")],
      gives Xslt "Attribute value templates: no namespace" "<a xmlns:b=\"{c}\"/>" [(Other, "xmlns:b="), (String', "\"{c}\"")],
      gives Xslt "XPath: string literals and functions" "<xsl:value-of select=\"concat('it''s', @a)\"/>" [(Other, "select="), (String', "\""), (Function, "concat"), (String', "'it''s'"), (Operator, "@"), (String', "\"")],
      gives Xslt "XPath: numbers" "<xsl:if test=\"1 + 2.5 = 1e3\"/>" [(DecVal, "1"), (Operator, "+"), (Float', "2.5"), (Operator, "="), (Float', "1e3")],
      gives Xslt "XPath: comments" "<xsl:if test=\"a (: b (: c :) :) = 1\"/>" [(Comment, "(: b (: c :) :)"), (Operator, "="), (DecVal, "1")],
      gives Xslt "XPath: words between operands" "<xsl:if test=\"$a div 2 and b instance of element()\"/>" [(Variable, "$a"), (Operator, "div"), (DecVal, "2"), (Operator, "and"), (Keyword, "instance of"), (Function, "element")],
      plain Xslt "XPath: the same words as names" "<xsl:if test=\"div/and\"/>" ["div", "and"],
      gives Xslt "XPath: for and if" "<xsl:sequence select='for $a in b return if (c) then 1 else 2'/>" [(Keyword, "for"), (Variable, "$a"), (Keyword, "in"), (Keyword, "return"), (Keyword, "if"), (Keyword, "then"), (DecVal, "1"), (Keyword, "else"), (DecVal, "2")],
      gives Xslt "XPath: axes" "<xsl:if test=\"ancestor::*//a | text()\"/>" [(Keyword, "ancestor"), (Operator, "::*//"), (Operator, "|"), (Function, "text")],
      gives Xslt "a value that is not closed" "<xsl:if test=\"$a\n<b/>" [(Variable, "$a"), (Keyword, "b")],
      plain Xslt "XML: text" "<a>text 1 {b}</a>" ["text", "1", "{b}"]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["<a>", "<xsl:if test=\"(: ", "<!--", "<a b=\"{", "<![CDATA["]
