{- | The generators make every constructor of the semantic IR
(docs/adr/0191).

'blockKind' and 'inlineKind' name every constructor with no wildcard, so
a constructor added to the IR stops the compilation of this suite
(-Werror=incomplete-patterns) until it has a kind here too; the property
then fails with too little coverage until the generators make it.
-}
module Main (main) where

import CborExprSpec qualified
import CborSpec qualified
import Data.Foldable (for_)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.String (fromString)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Made (documentFontRoles)
import Golem.DocGen (genDocument)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Hedgehog
import Test.Tasty
import Test.Tasty.Hedgehog

-- | The constructors of 'BlockBody'.
data BlockKind
  = KParagraph
  | KHeading
  | KBulletList
  | KOrderedList
  | KDefList
  | KTable
  | KCodeBlock
  | KFigureBlock
  | KChannelOutput
  | KForcedBreak
  | KPageControl
  | KBlankLines
  | KSeparator
  | KFrameBlock
  | KPathBlock
  | KMasterBlock
  | KHideBlock
  | KHidePage
  | KTextArtBlock
  | KQuoteBlock
  | KTocBlock
  | KMathBlock
  | KTheoremBlock
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | The constructors of 'InlineF'.
data InlineKind
  = KText
  | KRuby
  | KKenten
  | KColor
  | KCharStyle
  | KTcy
  | KWarichu
  | KUpright
  | KNumber
  | KRef
  | KDeferred
  | KNote
  | KSidenote
  | KEndnote
  | KIndexMark
  | KCite
  | KProofComment
  | KLineBreak
  | KAki
  | KKern
  | KFill
  | KDistribute
  | KBoxed
  | KMathInline
  | KDisplayMath
  | KTikzInline
  | KChannelItem
  | KLink
  | KLang
  | KResolved
  | KVariationGlyph
  | KDirectCid
  | KOpenTypeFeatures
  | KFontAxes
  | KFontFallback
  | KOutlined
  | KHideInline
  | KUnit
  | KQuoteMark
  | KJoinLeft
  | KJoinUp
  deriving stock (Eq, Ord, Show, Enum, Bounded)

blockKind :: BlockBody -> BlockKind
blockKind = \case
  Paragraph {} -> KParagraph
  Heading {} -> KHeading
  BulletList {} -> KBulletList
  OrderedList {} -> KOrderedList
  DefList {} -> KDefList
  TableBlock _ -> KTable
  CodeBlock {} -> KCodeBlock
  FigureBlock {} -> KFigureBlock
  ChannelOutput {} -> KChannelOutput
  ForcedBreak {} -> KForcedBreak
  PageControl {} -> KPageControl
  BlankLines {} -> KBlankLines
  Separator {} -> KSeparator
  FrameBlock {} -> KFrameBlock
  PathBlock {} -> KPathBlock
  MasterBlock {} -> KMasterBlock
  HideBlock {} -> KHideBlock
  HidePage {} -> KHidePage
  TextArtBlock {} -> KTextArtBlock
  QuoteBlock {} -> KQuoteBlock
  TocBlock {} -> KTocBlock
  MathBlock {} -> KMathBlock
  TheoremBlock {} -> KTheoremBlock

inlineKind :: InlineF r -> InlineKind
inlineKind = \case
  Text {} -> KText
  Ruby {} -> KRuby
  Kenten {} -> KKenten
  Color {} -> KColor
  CharStyle {} -> KCharStyle
  Tcy {} -> KTcy
  Warichu {} -> KWarichu
  Upright {} -> KUpright
  Number {} -> KNumber
  Ref {} -> KRef
  Deferred {} -> KDeferred
  Note {} -> KNote
  Sidenote {} -> KSidenote
  Endnote {} -> KEndnote
  IndexMark {} -> KIndexMark
  Cite {} -> KCite
  ProofComment {} -> KProofComment
  LineBreak {} -> KLineBreak
  Aki {} -> KAki
  Kern {} -> KKern
  Fill {} -> KFill
  Distribute {} -> KDistribute
  Boxed {} -> KBoxed
  MathInline {} -> KMathInline
  DisplayMath {} -> KDisplayMath
  TikzInline {} -> KTikzInline
  ChannelItem {} -> KChannelItem
  Link {} -> KLink
  Lang {} -> KLang
  Resolved {} -> KResolved
  VariationGlyph {} -> KVariationGlyph
  DirectCid {} -> KDirectCid
  OpenTypeFeatures {} -> KOpenTypeFeatures
  FontAxes {} -> KFontAxes
  FontFallback {} -> KFontFallback
  Outlined {} -> KOutlined
  HideInline {} -> KHideInline
  InlineUnit {} -> KUnit
  QuoteMark {} -> KQuoteMark
  JoinLeft {} -> KJoinLeft
  JoinUp {} -> KJoinUp

-- | The kinds of the blocks and the inlines in a document, at any depth.
kinds :: Document -> (Set BlockKind, Set InlineKind)
kinds = foldMap block . docBlocks
  where
    block b = (Set.singleton (blockKind (blockBody b)), mempty) <> body (blockBody b)
    blocks = foldMap block
    body = \case
      Paragraph _ is -> inlines is
      Heading _ a is -> foldMap inlines (haTocTitle a) <> inlines is
      BulletList items -> foldMap (blocks . itemBlocks) items
      OrderedList items -> foldMap (blocks . itemBlocks) items
      DefList gs -> foldMap (\g -> foldMap inlines (dgTerms g) <> foldMap blocks (dgDefs g)) gs
      TableBlock Table {tableHeader = hs, tableRows = rows} -> foldMap inlines hs <> foldMap (foldMap inlines) rows
      CodeBlock c -> foldMap inlines (codeCaption c)
      FigureBlock f -> blocks (figCaption f)
      ChannelOutput _ -> mempty
      ForcedBreak _ -> mempty
      PageControl _ -> mempty
      BlankLines _ -> mempty
      Separator _ -> mempty
      FrameBlock _ bs -> blocks bs
      PathBlock _ -> mempty
      MasterBlock _ -> mempty
      HideBlock _ _ -> mempty
      HidePage {} -> mempty
      TextArtBlock _ -> mempty
      QuoteBlock bs -> blocks bs
      TocBlock _ bs -> foldMap block bs
      MathBlock _ -> mempty
      TheoremBlock _ _ is -> inlines is
    inlines :: [InlineF r] -> (Set BlockKind, Set InlineKind)
    inlines = foldMap inline
    inline :: InlineF r -> (Set BlockKind, Set InlineKind)
    inline i = (mempty, Set.singleton (inlineKind i)) <> children i
    children :: InlineF r -> (Set BlockKind, Set InlineKind)
    children = \case
      Ruby _ _ a -> inlines (raBase a)
      Kenten _ _ is -> inlines is
      Color _ _ is -> inlines is
      CharStyle _ _ is -> inlines is
      Note _ _ _ bs -> foldMap inlines (noteParagraphs bs)
      Sidenote _ _ _ bs -> foldMap inlines (noteParagraphs bs)
      Endnote _ _ _ bs -> foldMap inlines (noteParagraphs bs)
      ChannelItem _ c -> inlines (ciBody c)
      Link _ _ is -> inlines is
      Lang _ _ is -> inlines is
      OpenTypeFeatures _ _ _ is -> inlines is
      FontAxes _ _ _ is -> inlines is
      FontFallback _ _ is -> inlines is
      Outlined _ is -> inlines is
      Resolved _ _ _ is -> inlines is
      Distribute _ _ is -> inlines is
      Boxed _ _ is -> inlines is
      MathInline {} -> mempty
      DisplayMath {} -> mempty
      TikzInline {} -> mempty
      Fill {} -> mempty
      Text {} -> mempty
      Tcy {} -> mempty
      Warichu {} -> mempty
      Upright {} -> mempty
      InlineUnit {} -> mempty
      QuoteMark {} -> mempty
      JoinLeft {} -> mempty
      JoinUp {} -> mempty
      Number {} -> mempty
      Ref {} -> mempty
      Deferred {} -> mempty
      IndexMark {} -> mempty
      Cite {} -> mempty
      ProofComment {} -> mempty
      LineBreak {} -> mempty
      Aki {} -> mempty
      Kern {} -> mempty
      VariationGlyph {} -> mempty
      DirectCid {} -> mempty
      HideInline {} -> mempty

main :: IO ()
main = defaultMainReportingSkips (const tests)

tests :: TestTree
tests =
  testGroup
    "golem-doc-gen"
    [ -- the rarest kinds are in about 3% of the documents of up to 12 blocks (2026-12-07):
      -- in 1000 documents, too few to cover 1% is far from chance,
      -- where in the 100 of the default it is not (docs/adr/0191)
      testProperty "root ADR 0738 I2: the generators make every constructor of the IR" $ withTests 1000 $ property $ do
        (bs, is) <- kinds <$> forAll genDocument
        for_ [minBound .. maxBound] $ \k -> cover 1 (fromString ("block " <> show k)) (k `Set.member` bs)
        -- the generators make the IR of the evaluation (S0), which has no resolved reference (docs/adr/0215)
        for_ [k | k <- [minBound .. maxBound], k /= KResolved] $ \k -> cover 1 (fromString ("inline " <> show k)) (k `Set.member` is),
      testProperty "root ADR 0877 I3: documentFontRoles finds the role of every unit and of every picture drawn with characters, wherever it is" $ withTests 500 $ property $ do
        d <- forAll genDocument
        let shown = T.pack (show d)
            written = sum [T.count (field <> " = Just ") shown | field <- ["unitFont", "taFont"]]
        -- about 10% of the documents have one (2026-12-31), so a floor of 10 fails by chance
        cover 4 "with a role" (written > 0)
        length (documentFontRoles d) === written,
      -- the properties of golem-doc that use the generators (docs/adr/0197)
      CborSpec.tests,
      CborExprSpec.tests
    ]
