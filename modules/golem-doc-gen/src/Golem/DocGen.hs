{- | The hedgehog generators of the semantic IR (docs/adr/0191), which
the test suites of golem-driver and of this package use. Only test suites
depend on this package (scripts/ci/test-only-deps.sh). The test suite of
golem-doc cannot depend on it, since cabal rejects the cycle with
golem-doc: the properties of golem-doc that use the generators are in the
test suite of this package (docs/adr/0197).
-}
module Golem.DocGen (genDocument, genInline, genExpr, genInt64) where

import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Void (Void)
import Golem.Doc.IR
import Golem.Length (Sp (..))
import Golem.Parser.AST qualified as AST
import Golem.Syntax.Span
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Numeric.Natural (Natural)

genSpan :: Gen SrcSpan
genSpan = do
  s <- Gen.int (Range.linear 0 100)
  l <- Gen.int (Range.linear 0 20)
  pure (SrcSpan (FileId 0) s (s + l))

genText :: Gen Text
genText = Gen.text (Range.linear 0 8) (Gen.element ("aあ漢😀 [" :: String))

genInline :: Gen Inline
genInline = genInlineWith (Just (pure ()))

genNoRuby :: Gen InlineNoRuby
genNoRuby = genInlineWith (Nothing :: Maybe (Gen Void))

genInlineWith :: Maybe (Gen r) -> Gen (InlineF r)
genInlineWith mr =
  Gen.recursive
    Gen.choice
    ( [ Text <$> genSpan <*> genText,
        VariationGlyph <$> genSpan <*> Gen.element ['葛', '㐂'] <*> Gen.element ['\xFE00', '\xE0100', '\xE0101'],
        DirectCid <$> genSpan <*> ((,) <$> genSpan <*> Gen.int (Range.linear 1 65535)) <*> ((,"body") <$> genSpan) <*> ((,"Adobe-Japan1") <$> genSpan) <*> Gen.element ["葛", "日"],
        Tcy <$> genSpan <*> Gen.choice [TcyLiteral <$> genText, TcyNumber <$> genRational],
        Warichu <$> genSpan <*> genText,
        Upright <$> genSpan <*> genText,
        Number <$> genSpan <*> genRational <*> Gen.maybe (Gen.element [StyleKanji, StyleKanjiDigits]),
        Ref <$> genSpan <*> Gen.enumBounded <*> genText,
        Deferred <$> genSpan <*> (DeferredExpr <$> genExpr),
        -- every kind of a mark, a target of one level or two (docs/adr/0265)
        IndexMark <$> genSpan <*> (IndexEntry <$> Gen.list (Range.singleton 1) genText <*> Gen.list (Range.singleton 1) genText <*> genIndexKind),
        ProofComment <$> genSpan <*> genText,
        LineBreak <$> genSpan,
        Kern <$> genSpan <*> genRational,
        Aki <$> genSpan <*> Gen.choice [AkiZw <$> genRatio, AkiAbs . Sp <$> genNonNegative64],
        -- a fill (root ADR 0491)
        Fill <$> genSpan,
        -- an item of a channel of a plugin (golem-doc ADR 0007)
        ChannelItem <$> genSpan <*> (ChannelItemData <$> genText <*> Gen.maybe genText <*> Gen.maybe genText <*> Gen.list (Range.linear 0 2) (Text <$> genSpan <*> genText)),
        -- an inline math expression (root ADR 0700, root ADR 0723)
        MathInline <$> genSpan <*> genText <*> genMathExpr
      ]
        <> maybe [] (\gr -> [Ruby <$> genSpan <*> gr <*> (RubyAnnotation <$> Gen.list (Range.linear 0 2) genNoRuby <*> genText <*> pure Nothing <*> pure defaultRubyOptions)]) mr
    )
    [ Kenten <$> genSpan <*> Gen.maybe genText <*> sub,
      Color <$> genSpan <*> genText <*> sub,
      CharStyle <$> genSpan <*> genText <*> sub,
      OpenTypeFeatures <$> genSpan <*> Gen.list (Range.linear 1 3) ((,) <$> genSpan <*> Gen.element ["smcp", "-liga", "salt=2"]) <*> fontScope,
      FontAxes <$> genSpan <*> Gen.maybe ((,"Bold") <$> genSpan) <*> Gen.list (Range.singleton 1) ((\at value -> (at, "wght", value)) <$> genSpan <*> genRational) <*> fontScope,
      -- the body of a note: paragraphs without a style, one for a sidenote (docs/adr/0263); a label or none (root ADR 0422)
      Note <$> genSpan <*> Gen.int (Range.linear 1 99) <*> Gen.maybe genText <*> Gen.list (Range.linear 1 3) para,
      Sidenote <$> genSpan <*> Gen.int (Range.linear 1 99) <*> Gen.maybe genText <*> fmap pure para,
      -- the body of an endnote: paragraphs without a style, as a note (root ADR 0412)
      Endnote <$> genSpan <*> Gen.int (Range.linear 1 99) <*> Gen.maybe genText <*> Gen.list (Range.linear 1 3) para,
      -- a citation of distinct keys, with any locator, prefix and suffix (docs/adr/0266)
      Cite <$> genSpan <*> citeItems,
      -- a link to an external URL (docs/adr ADR 0182)
      Link <$> genSpan <*> genText <*> sub,
      -- a language span (docs/adr ADR 0187)
      Lang <$> genSpan <*> genText <*> sub,
      -- a phrase spread over a width greater than 0 (root ADR 0491)
      Distribute <$> genSpan <*> Gen.choice [AkiZw <$> Gen.filter (> 0) genRatio, AkiAbs . Sp <$> Gen.filter (> 0) genNonNegative64] <*> sub,
      -- the box of a regex style: a width greater than 0, the tracking inside from -1000 to 10000 (root ADR 0661)
      Boxed <$> genSpan <*> (InlineBox <$> Gen.enumBounded <*> Gen.filter (> 0) genRatio <*> Gen.maybe (Gen.int (Range.linear (-1000) 10000))) <*> sub
    ]
  where
    sub = Gen.list (Range.linear 0 3) (genInlineWith mr)
    fontScope = Gen.list (Range.linear 1 3) (genInlineWith mr)
    para = (\sp is -> Block sp Nothing Nothing (Paragraph Nothing is)) <$> genSpan <*> Gen.list (Range.linear 0 3) genInline
    citeItems = do
      keys <- nub <$> Gen.list (Range.linear 1 3) genText
      traverse (\k -> do constructor <- Gen.element [CiteItem, CiteYearItem]; constructor k <$> Gen.maybe genLocator <*> sub <*> sub) keys
    genLocator = Locator <$> Gen.enumBounded <*> Gen.choice [LocNumber <$> genNonNegative64, range, LocText <$> Gen.text (Range.linear 1 8) (Gen.element ("ixv5f." :: String))]
    range = (\a b -> LocRange (min a b) (max a b)) <$> genNonNegative64 <*> genNonNegative64

{- | A non-negative amount in zw, in lowest terms as 'Rational' keeps it;
the numerator and the denominator reach the end of int64 (golem-doc ADR
0006).
-}
genRatio :: Gen Rational
genRatio =
  (\n d -> fromInteger n / fromInteger d)
    <$> Gen.choice [Gen.integral (Range.linear 0 40), genNonNegative64]
    <*> Gen.choice [Gen.integral (Range.linear 1 12), Gen.integral (Range.linear 1 maxInt64), pure maxInt64]

maxInt64, minInt64 :: Integer
maxInt64 = 2 ^ (63 :: Int) - 1
minInt64 = negate (2 ^ (63 :: Int))

-- | An integer of the CDDL @int64@, with its ends (golem-doc ADR 0006).
genInt64 :: Gen Integer
genInt64 =
  Gen.choice
    [ Gen.integral (Range.linearFrom 0 (-1000000000000) 1000000000000),
      Gen.integral (Range.linearFrom 0 minInt64 maxInt64),
      Gen.element [maxInt64, minInt64, maxInt64 - 1, minInt64 + 1, 4294967296, -4294967297]
    ]

-- | A natural number of the CDDL @uint64@ (docs/adr ADR 0102).
genNat :: Gen Natural
genNat = fromInteger <$> genNonNegative64

-- | A non-negative integer of the CDDL @int64@, with its end.
genNonNegative64 :: Gen Integer
genNonNegative64 = Gen.choice [Gen.integral (Range.linear 0 10000000), Gen.integral (Range.linear 0 maxInt64), pure maxInt64]

-- | Every kind of expression and every operator (golem-doc ADR 0001).
genExpr :: Gen (AST.Located AST.Expr)
genExpr =
  AST.Located
    <$> genSpan
    <*> Gen.recursive
      Gen.choice
      [ AST.ENat . fromInteger <$> genNonNegative64,
        AST.EInt <$> genInt,
        AST.ERat <$> genRatio,
        AST.EString <$> genText,
        AST.EBool <$> Gen.bool,
        pure AST.ENil,
        AST.EVar <$> Gen.list (Range.linear 1 3) genText,
        pure AST.EError
      ]
      [ AST.EArray <$> Gen.list (Range.linear 0 3) genExpr,
        AST.EHash <$> Gen.list (Range.linear 0 3) ((,) <$> genText <*> genExpr),
        AST.EBinary <$> Gen.element binaryOps <*> genExpr <*> genExpr,
        AST.ERange <$> genExpr <*> genExpr,
        AST.EUnary AST.Negate <$> genExpr,
        AST.ECall <$> genText <*> Gen.list (Range.linear 0 2) genExpr
      ]

binaryOps :: [AST.BinaryOp]
binaryOps = [AST.Add, AST.Sub, AST.Mul, AST.Div, AST.Mod, AST.Pow, AST.OpEq, AST.OpNe, AST.OpLt, AST.OpLe, AST.OpGt, AST.OpGe]

-- | Integers of the CDDL @int64@ (golem-doc ADR 0006), with the ends of the CBOR heads.
genInt :: Gen Integer
genInt =
  Gen.choice
    [ Gen.integral (Range.linearFrom 0 (-100) 100),
      Gen.element [23, 24, 255, 256, 65535, 65536, 4294967295, 4294967296, maxInt64, -24, -25, minInt64],
      genInt64
    ]

genBlock :: Gen Block
genBlock =
  Block
    <$> genSpan
    <*> Gen.maybe genText
    -- the language of the block (docs/adr ADR 0187)
    <*> Gen.maybe genText
    <*> Gen.recursive
      Gen.choice
      [ Paragraph <$> Gen.maybe genStyleRef <*> inl,
        Heading <$> Gen.int (Range.linear 1 3) <*> attrs <*> inl,
        CodeBlock <$> genCode,
        ChannelOutput <$> Gen.choice [Gen.element [TocOutput 2, IndexOutput, BibliographyOutput], CustomOutput <$> genText <*> Gen.maybe genText],
        TableBlock <$> genTable,
        -- a path of the manuscript, by its number or declared (root ADR 0525)
        PathBlock <$> Gen.choice [PathNumber <$> Gen.int (Range.linear 1 9), PathDeclared <$> (PathDecl <$> genText <*> Gen.element ["mm", "pt", "Q"] <*> Gen.element ["left", "inside", "outside"] <*> Gen.maybe genText)]
      ]
      [ BulletList <$> Gen.list (Range.linear 1 3) (ListItem <$> Gen.maybe genNat <*> Gen.list (Range.linear 0 2) genBlock),
        OrderedList <$> Gen.list (Range.linear 1 3) (ListItem Nothing <$> Gen.list (Range.linear 0 2) genBlock),
        DefList <$> Gen.list (Range.linear 1 2) (DefGroup <$> Gen.list (Range.linear 1 2) inl <*> Gen.list (Range.linear 1 2) (Gen.list (Range.linear 0 2) genBlock)),
        FigureBlock <$> (Figure <$> Gen.choice [FigureFile <$> genText, FigureTikz <$> Gen.list (Range.linear 0 2) (LocatedText <$> genSpan <*> genText) <*> Gen.maybe (LocatedText <$> genSpan <*> genText)] <*> Gen.maybe genText <*> genText <*> Gen.maybe Gen.enumBounded <*> Gen.maybe genText <*> Gen.list (Range.linear 0 1) genBlock <*> Gen.maybe (Gen.integral (Range.linear 1 9)) <*> Gen.bool <*> Gen.bool <*> Gen.maybe genText <*> (FigurePlacement <$> Gen.maybe Gen.enumBounded <*> Gen.maybe Gen.enumBounded <*> Gen.maybe (Gen.element ["0", "1zw", "3mm"]) <*> Gen.maybe (Gen.integral (Range.linear 2 4)) <*> Gen.bool <*> Gen.maybe Gen.enumBounded <*> Gen.maybe genText <*> Gen.maybe Gen.enumBounded <*> Gen.maybe (Gen.element ["0", "1", "1zw"]) <*> Gen.maybe (Gen.element ["0", "1", "1zw"]))),
        -- a text frame of paragraphs (root ADR 0438)
        FrameBlock <$> Gen.element ["quote", "a", "side-1"] <*> Gen.list (Range.linear 0 2) (Block <$> genSpan <*> Gen.maybe genText <*> Gen.maybe genText <*> (Paragraph <$> Gen.maybe genStyleRef <*> inl)),
        -- a quote of paragraphs (root ADR 0696)
        QuoteBlock <$> Gen.list (Range.linear 0 2) (Block <$> genSpan <*> Gen.maybe genText <*> Gen.maybe genText <*> (Paragraph <$> Gen.maybe genStyleRef <*> inl)),
        -- the master page of the pages after it (root ADR 0530)
        MasterBlock <$> Gen.element ["body", "first-page", "a"],
        -- a display math block (root ADR 0700)
        MathBlock <$> (MathBlockBody <$> genText <*> genText <*> Gen.list (Range.linear 1 2) (MathRow <$> genSpan <*> genText <*> Gen.list (Range.linear 1 2) genMathExpr <*> Gen.bool <*> Gen.maybe genText <*> Gen.maybe genText)),
        -- a theorem paragraph (root ADR 0700)
        TheoremBlock <$> genStyleRef <*> (TheoremHead <$> genText <*> Gen.maybe genText <*> Gen.bool) <*> inl
      ]
  where
    inl = Gen.list (Range.linear 0 4) genInline
    attrs = HeadingAttrs <$> Gen.maybe inl <*> Gen.maybe genNat <*> Gen.bool <*> Gen.bool

{- | A paragraph style (root ADR 0467): a name alone, or a name with keys
other than based-on and their words or strings.
-}
genStyleRef :: Gen StyleRef
genStyleRef =
  StyleRef
    <$> genText
    <*> (Map.fromList <$> Gen.list (Range.linear 0 2) ((,) <$> Gen.element ["line-pitch", "space-before", "next-style", "indent"] <*> Gen.choice [StyleWord <$> genText, StyleString <$> genText]))

{- | A table of two columns (docs/adr/0262): no widths or one for each,
every width above 0, nonumber only with a caption, the built-in table as
Nothing, as Golem.Doc.Validate wants; with or without the name of a table
style (root ADR 0526).
-}
genTable :: Gen Table
genTable = do
  cap <- Gen.maybe inl
  Table
    <$> Gen.list (Range.singleton 2) Gen.enumBounded
    <*> Gen.choice [pure [], Gen.list (Range.singleton 2) width]
    <*> pure cap
    <*> maybe (pure False) (const Gen.bool) cap
    <*> Gen.maybe (Gen.filter (/= "table") genStyleRef)
    <*> Gen.list (Range.singleton 2) inl
    <*> Gen.list (Range.linear 0 2) (Gen.list (Range.singleton 2) inl)
    -- the name of a table style (root ADR 0526)
    <*> Gen.maybe (Gen.element ["default", "grid", "ruled-rows"])
  where
    inl = Gen.list (Range.linear 0 4) genInline
    width =
      Gen.choice
        [ pure ColumnAuto,
          ColumnZw . abs <$> Gen.filter (/= 0) genRatio,
          ColumnAbs . Sp <$> Gen.filter (> 0) genNonNegative64,
          ColumnPercent . abs <$> Gen.filter (/= 0) genRatio
        ]

-- | A code block; nonumber only with a caption, as Golem.Doc.Validate wants (docs/adr/0200).
genCode :: Gen Code
genCode = do
  cap <- Gen.maybe (Gen.list (Range.linear 0 2) genInline)
  Code
    <$> Gen.maybe genText
    <*> Gen.maybe Gen.bool
    <*> Gen.maybe genText
    <*> pure cap
    <*> Gen.bool
    <*> Gen.list (Range.linear 0 3) (CodeLine <$> genText <*> Gen.maybe genNat <*> Gen.maybe Gen.enumBounded <*> Gen.bool <*> Gen.list (Range.linear 0 2) (Gen.int (Range.linear 1 50)) <*> Gen.maybe genSpan)
    <*> maybe (pure False) (const Gen.bool) cap

genDocument :: Gen Document
genDocument = Document (FileId 0) <$> Gen.list (Range.linear 0 5) genTopBlock

-- | A block at the top of a document, where a forced break may stand (docs/adr ADR 0017).
genTopBlock :: Gen Block
genTopBlock =
  Gen.frequency
    [ (5, genBlock),
      (1, Block <$> genSpan <*> pure Nothing <*> pure Nothing <*> (ForcedBreak <$> Gen.enumBounded)),
      -- a manual control of page breaks (docs/adr ADR 0030)
      ( 1,
        Block
          <$> genSpan
          <*> pure Nothing
          <*> pure Nothing
          <*> ( PageControl
                  <$> Gen.choice
                    [ pure NoBreak,
                      NoBreakLines . fromIntegral <$> Gen.int (Range.linear 0 8),
                      NeedLines <$> Gen.int (Range.linear 1 40),
                      AdjustLines <$> Gen.filter (/= 0) (Gen.int (Range.linear (-5) 5)),
                      ColumnSwitch <$> Gen.maybe (Gen.element ["body", "wide", "a"])
                    ]
              )
      ),
      -- blank lines (docs/adr ADR 0046)
      (1, Block <$> genSpan <*> pure Nothing <*> pure Nothing <*> (BlankLines <$> Gen.int64 (Range.exponential 1 maxBound))),
      (1, Block <$> genSpan <*> pure Nothing <*> pure Nothing <*> (Separator <$> Gen.text (Range.linear 1 16) Gen.alphaNum))
    ]

-- | Every kind of an index mark, a target of one level or two (docs/adr/0265).
genIndexKind :: Gen IndexKind
genIndexKind = Gen.choice [pure IndexPoint, pure IndexRangeBegin, pure IndexRangeEnd, IndexSee <$> Gen.enumBounded <*> Gen.list (Range.linear 1 2) (Gen.text (Range.linear 1 8) (Gen.element ("aあ漢😀 [" :: String)))]

genRational :: Gen Rational
genRational = (%) <$> genInt64 <*> Gen.integral (Range.linear 1 (2 ^ (63 :: Int) - 1))

genMathExpr :: Gen MathExpr
genMathExpr =
  Gen.recursive
    Gen.choice
    [MathAtom <$> genText]
    [ MathSeq <$> Gen.list (Range.linear 0 3) genMathExpr,
      MathOp <$> genText <*> Gen.list (Range.linear 0 2) genMathExpr,
      MathScript <$> genMathExpr <*> Gen.maybe genMathExpr <*> Gen.maybe genMathExpr,
      MathMatrix <$> genText <*> Gen.list (Range.linear 0 2) (Gen.list (Range.linear 0 2) genMathExpr)
    ]
