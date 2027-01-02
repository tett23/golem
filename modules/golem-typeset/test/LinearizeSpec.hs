{- | Tests for root ADR 0759 (I6-I7): 'Paragraphs' semigroup in
'Golem.Typeset.Flow.Heads' and last-feature-wins preservation in
'Golem.Typeset.Flow.Types'.
-}
module LinearizeSpec (linearizeTests) where

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Assemble (Book (..))
import Golem.Doc.IR qualified as IR
import Golem.Numerals.Numbering (TitlePiece (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import Golem.Typeset.Flow.Heads (numberedParagraphs)
import Golem.Typeset.Flow.Types (scriptExtraFeatures, titleForms)
import Golem.Typeset.Fonts (normalTexts)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

sp :: SrcSpan
sp = mkSpan (FileId 0) 0 0

txt :: Text -> IR.Inline
txt = IR.Text sp

-- | Reference implementation of 'Paragraphs' before root ADR 0759.
newtype RefParagraphs = RefParagraphs [[IR.Inline]]

instance Semigroup RefParagraphs where
  RefParagraphs [] <> b = b
  a <> RefParagraphs [] = a
  RefParagraphs a <> RefParagraphs (b : bs) = RefParagraphs (init a <> [last a <> b] <> bs)

instance Monoid RefParagraphs where
  mempty = RefParagraphs []

refFormat :: [TitlePiece] -> Text -> Text -> [[IR.Inline]] -> [[IR.Inline]]
refFormat pieces num sep paras =
  let go = \case
        TitleText t -> RefParagraphs [[txt t]]
        TitleNumber -> RefParagraphs [[txt num]]
        TitleTitle -> RefParagraphs paras
        TitleSeparator -> RefParagraphs [[txt sep]]
      RefParagraphs ps = foldMap go pieces
   in if null ps then [[]] else ps

bookWithFormat :: [TitlePiece] -> Book
bookWithFormat pieces =
  Book
    { bookDocs = [],
      bookSeparators = Map.empty,
      bookHeadings = Map.empty,
      bookAnchors = Map.empty,
      bookFigures = Map.empty,
      bookListings = Map.empty,
      bookTables = Map.empty,
      bookToc = [],
      bookTocDepth = Nothing,
      bookIndexes = [],
      bookBibliographies = [],
      bookBibliographyEntries = Map.empty,
      bookBibliographyMarkup = [],
      bookFrameMarkup = Map.empty,
      bookBibliographyLabels = Map.empty,
      bookBibliographyHangingIndent = Nothing,
      bookCitationPieces = Map.empty,
      bookNoteCitationPieces = Map.empty,
      bookCiteMarks = Map.empty,
      bookLabels = Map.empty,
      bookReferenced = Set.empty,
      bookUnnamedPages = [],
      bookChapterOf = [],
      bookChannels = [],
      bookChannelDecls = Map.empty,
      bookTitleSeparators = Map.singleton (FileId 0, Nothing) ": ",
      bookTitleFormats = Map.singleton (FileId 0, Nothing) pieces,
      bookTheoremNameStyles = Map.empty,
      bookImages = Map.empty,
      bookDrawings = Map.empty,
      bookLinePictures = Map.empty,
      bookNumbering = Nothing
    }

genFeatureToken :: Gen Text
genFeatureToken =
  Gen.element
    [ "subs",
      "+subs",
      "-subs",
      "subs=0",
      "subs=1",
      "sups",
      "+sups",
      "-sups",
      "sups=0",
      "sups=1",
      "liga",
      "-liga",
      "smcp",
      "salt=2",
      "invalid"
    ]

linearizeTests :: TestTree
linearizeTests =
  testGroup
    "linearized typeset helpers (root ADR 0759)"
    [ testCase "root ADR 0759 I6: numberedParagraphs matches reference across empty, single, and multiple paragraphs" $ do
        let formats =
              [ [],
                [TitleNumber, TitleSeparator, TitleTitle],
                [TitleText "図", TitleNumber, TitleText "（", TitleTitle, TitleText "）"],
                [TitleTitle, TitleSeparator, TitleNumber, TitleText " ", TitleTitle],
                [TitleText "前", TitleText "後"]
              ]
            paraInputs =
              [ [],
                [[]],
                [[txt "見出し"]],
                [[txt "一段目"], [txt "二段目"]],
                [[txt "a"], [txt "b"], [txt "c"]]
              ]
        mapM_
          ( \fmt ->
              mapM_
                ( \ps ->
                    assertEqual
                      (show (fmt, ps))
                      (refFormat fmt "1.2" ": " ps)
                      (numberedParagraphs (titleForms (bookWithFormat fmt)) "ja" sp (Nothing, Nothing) (Just "1.2") ps)
                )
                paraInputs
          )
          formats,
      testCase "root ADR 0759 I7: scriptExtraFeatures preserves last-feature-wins semantics" $ do
        let cases =
              [ ("subs", ["-subs"]),
                ("sups", ["sups=0"]),
                ("subs", ["liga", "-subs", "smcp"]),
                ("sups", ["sups=0", "-liga", "subs=1"]),
                ("subs", ["subs=0", "-subs", "liga", "subs=2"]),
                ("sups", ["-sups", "sups=0", "invalid", "kern"])
              ]
        mapM_
          ( \(feat, extra) ->
              assertEqual
                (show (feat, extra))
                (normalTexts (extra <> [feat]))
                (scriptExtraFeatures feat extra)
          )
          cases,
      testProperty "root ADR 0759 I7: scriptExtraFeatures matches normalTexts (extra <> [feature])" $
        property $ do
          feat <- forAll (Gen.element ["subs", "sups"])
          extra <- forAll (Gen.list (Range.linear 0 12) genFeatureToken)
          scriptExtraFeatures feat extra === normalTexts (extra <> [feat])
    ]
