-- | The indent of a paragraph that starts with an opening bracket in the PDF (root ADR 0374, 0469, 0788).
module OpeningIndentSpec (openingIndentTests) where

import Data.Text (Text)
import Golem.Doc.IR
import Golem.Layout.Aki (AkiPos (..), AkiSet, akiBetween, defaultAkiSet, withAkiRule)
import Golem.Layout.Aki qualified as A
import Golem.Layout.Look (plainLook)
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (OpeningIndent (..), ParaAlign (..))
import Golem.Syntax.Span (FileId (..), SrcSpan, mkSpan)
import Golem.Typeset.Flow.Types (Indent (..), openingIndent)
import Golem.Unicode.CharClass (CharClass (..))
import Test.Tasty
import Test.Tasty.HUnit

-- | The size of the paragraph, 10pt.
fs :: Sp
fs = 655360

sp0 :: SrcSpan
sp0 = mkSpan (FileId 0) 0 0

txt :: Text -> Inline
txt = Text sp0

{- | The table of root ADR 0469 I2, the same as in the tests of golem-html:
a paragraph, the language of its block, and whether its first character
is an opening bracket. A paragraph that keeps its lines is judged by its
first line, which these paragraphs start.
-}
openingTable :: [(String, [Inline], Maybe Text, Bool)]
openingTable =
  [ ("「 first", [txt "「あ」"], Nothing, True),
    ("あ first", [txt "あ「い」"], Nothing, False),
    ("( first in a [lang en] span", [Lang sp0 "en" [txt "(a)"]], Nothing, False),
    ("“ first in a [lang en] span", [Lang sp0 "en" [txt "“a”"]], Nothing, False),
    ("“ first in a block of ja", [txt "“あ”"], Just "ja", True),
    ("“ first in a block of en", [txt "“a”"], Just "en", False),
    ("an empty paragraph", [], Nothing, False),
    ("「 first in a character style after an empty text", [txt "", CharStyle sp0 "em" [txt "「あ」"]], Nothing, True),
    ("「 first in the base of ruby", [Ruby sp0 () (RubyAnnotation [Text sp0 "「漢"] "かん" Nothing defaultRubyOptions)], Nothing, True),
    ("a line break first", [LineBreak sp0, txt "「あ」"], Nothing, False)
  ]

-- | The first-line indent with opening-indent = "half", the indent 2em and the first-line indent f.
firstWith :: Sp -> Maybe Text -> [Inline] -> Sp
firstWith f blang = inFirst . openingWith OpeningHalf defaultAkiSet f blang

-- | The indent of a paragraph with an opening-indent and a first-line indent.
openingWith :: OpeningIndent -> AkiSet -> Sp -> Maybe Text -> [Inline] -> Indent
openingWith oi set f blang = openingIndent (Just oi) set (plainLook "body" fs) blang (indentOf f)

indentOf :: Sp -> Indent
indentOf f = Indent (2 * fs) f 0 ParaLeftJustified False

-- | A length in characters of the size of the paragraph.
em :: Rational -> Sp
em r = Sp (truncate (r * toRational (unSp fs)))

-- | An aki set of a space between the start of a paragraph and an opening bracket.
withStart :: Rational -> AkiSet
withStart a = withAkiRule [AkiParagraphStart] [AkiChar Opening] (A.Aki 0 a a) defaultAkiSet

{- | The space before the opening bracket that starts a paragraph, from its indent: the
first-line indent, and the space of the aki set unless the indent holds it.
-}
spaceBefore :: AkiSet -> Indent -> Sp
spaceBefore set ind = inFirst ind + em (if inHoldsOpening ind then 0 else A.akiOptimum (akiBetween set AkiParagraphStart (AkiChar Opening)))

openingIndentTests :: TestTree
openingIndentTests =
  testGroup
    "the indent of a paragraph that starts with an opening bracket (root ADR 0374, 0469, root ADR 0495 I3)"
    ( [ testCase ("root ADR 0469 I2: " <> name) $ (firstWith fs blang is /= fs) @?= opens
      | (name, is, blang, opens) <- openingTable
      ]
        <> [ testCase "root ADR 0469 I1: a style without opening-indent keeps its indent" $
               openingIndent Nothing defaultAkiSet (plainLook "body" fs) Nothing (indentOf fs) [txt "「あ」"] @?= indentOf fs,
             testCase "root ADR 0469 I4: a first-line indent of 1em becomes 0.5em" $ firstWith fs Nothing [txt "「あ」"] @?= Sp (unSp fs `div` 2),
             testCase "root ADR 0469 I4: a first-line indent of 0.25em becomes 0" $ firstWith (Sp (unSp fs `div` 4)) Nothing [txt "「あ」"] @?= 0,
             testCase "root ADR 0469 I4: a first-line indent of -1em stays -1em" $ firstWith (negate fs) Nothing [txt "「あ」"] @?= negate fs
           ]
        <> [ testCase ("root ADR 0788 I1: with f = " <> show f <> " and a = " <> show a <> ", the space before 「 is max(a, f - h), in the indent alone") $ do
               let set = withStart a
                   placed = openingWith OpeningTight set (em f) Nothing [txt "「あ」"]
               spaceBefore set placed @?= em (max a (f - 1 / 2))
               placed @?= (indentOf (em (max a (f - 1 / 2)))) {inHoldsOpening = True}
           | f <- [1 / 4, 1 / 2, 1, 2],
             a <- [0, 1 / 4, 1 / 2, 1]
           ]
        <> [ testCase ("root ADR 0788 I2: a paragraph of " <> name <> " with f = " <> show f <> " and a = " <> show a <> " is as with normal") $
               openingWith OpeningTight (withStart a) (em f) Nothing is @?= openingWith OpeningNormal (withStart a) (em f) Nothing is
           | (name, opens, is) <- firsts,
             f <- [-1, 0, 1 / 4, 1, 2],
             a <- [0, 1 / 2],
             not (opens && f > 0)
           ]
        <> [ testCase ("root ADR 0788 I4: normal and half with f = " <> show f <> " keep the space of the aki set") $
               [openingWith oi defaultAkiSet (em f) Nothing [txt "「あ」"] | oi <- [OpeningNormal, OpeningHalf]]
                 @?= [indentOf (em f), indentOf (em (max (min f 0) (f - 1 / 2)))]
           | f <- [-1, 0, 1 / 4, 1, 2]
           ]
        <> [ testCase ("root ADR 0788 I1, I2: " <> name <> ", judged as with half") $
               inHoldsOpening (openingWith OpeningTight defaultAkiSet fs blang is) @?= opens
           | (name, is, blang, opens) <- openingTable
           ]
    )
  where
    -- the starts of a paragraph: whether an opening bracket is first
    firsts =
      [ ("「", True, [txt "「あ」"]),
        ("no character", False, []),
        ("あ", False, [txt "あ「い」"]),
        ("・", False, [txt "・「い」"]),
        ("a full-width space", False, [txt "\x3000「い」"]),
        ("[aki]", False, [Aki sp0 (AkiZw 1), txt "「い」"])
      ]
