{- | The body of @toc (root ADR 0850): what may not be in it, the headings it
refers to, and the list the outputs other than the PDF put out for it.
-}
module Golem.Assemble.Toc
  ( tocBodyErrors,
    tocReferences,
    isTocEntry,
    automaticTocBlocks,
  )
where

import Data.List.NonEmpty (NonEmpty)
import Data.List.NonEmpty qualified as NE
import Data.Maybe (isJust)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Syntax

{- | G04017: one error for each thing in the body that the rest of the book
numbers, lists or refers to. The other outputs do not set the body, so the
numbers and the targets would differ among them. Whether a paragraph style
makes numbered theorems is given.
-}
tocBodyErrors :: (Text -> Bool) -> NonEmpty Block -> [Diagnostic]
tocBodyErrors numbersTheorem held =
  [ diagnostic "G04017" Error sp ("@toc の本体に書けないものです: " <> what)
  | (sp, what) <- concatMap blockFinds (NE.toList held)
  ]
  where
    blockFinds b@(Block sp label _ body) =
      [(sp, "@label") | isJust label]
        <> maybe [] (\what -> [(sp, what)]) (numberedOrListed body)
        <> concatMap formulaFinds (formulas b)
        <> concatMap (foldInlines inlineFinds) (blockInlines b)
        <> concatMap blockFinds (inner body)
    numberedOrListed = \case
      Heading {} -> Just "見出し"
      TocBlock _ _ -> Just "@toc"
      ChannelOutput c -> Just $ case c of
        TocOutput _ -> "@toc"
        IndexOutput -> "@index"
        BibliographyOutput -> "@bibliography"
        CustomOutput _ _ -> "@channel"
      FigureBlock f | not (figNoNumber f) -> Just "番号を持つ図版"
      TableBlock Table {tableCaption = Just _, tableNoNumber = False} -> Just "番号を持つ表"
      CodeBlock Code {codeCaption = Just _, codeNoNumber = False} -> Just "番号を持つコードブロック"
      TheoremBlock st hd _ | isJust (thTitle hd), numbersTheorem (styleRefName st) -> Just "番号を持つ定理"
      _ -> Nothing
    -- a formula with a number is one thing, the labels of its rows with it
    formulaFinds (sp, label, m) =
      [(sp, "@label") | isJust label]
        <> if any (\r -> mathRowNumbered r || isJust (mathRowTag r)) (mathBlockRows m)
          then [(sp, "番号を持つ数式")]
          else [(mathRowSpan r, "数式のラベル") | r <- mathBlockRows m, isJust (mathRowLabel r)]
    formulas (Block sp _ _ body) = case body of
      MathBlock m -> [(sp, Nothing, m)]
      Paragraph _ is -> [(dsp, label, m) | DisplayMath dsp label m <- is]
      TheoremBlock _ _ is -> [(dsp, label, m) | DisplayMath dsp label m <- is]
      _ -> []
    inlineFinds :: InlineF r -> [(SrcSpan, Text)]
    inlineFinds = \case
      Note sp _ _ _ -> [(sp, "脚注")]
      Sidenote sp _ _ _ -> [(sp, "傍注")]
      Endnote sp _ _ _ -> [(sp, "後注")]
      IndexMark sp _ -> [(sp, "索引の印")]
      Cite sp _ -> [(sp, "引用")]
      ChannelItem sp _ -> [(sp, "チャネルの項目")]
      _ -> []

{- | The labels the blocks show the title or the page of, by [ref-title] and
[ref-page] at any depth. [ref-number] shows neither.
-}
tocReferences :: [Block] -> Set Text
tocReferences = Set.fromList . concatMap refs
  where
    refs b = concatMap (foldInlines ref) (blockInlines b) <> concatMap refs (inner (blockBody b))
    ref :: InlineF r -> [Text]
    ref = \case
      Ref _ kind label | shows' kind -> [label]
      Resolved _ kind label _ | shows' kind -> [label]
      _ -> []
    shows' kind = kind == RefTitle || kind == RefPage

{- | Whether a block at the top of the body is an entry of the table: a
paragraph with a [ref-title] or a [ref-page].
-}
isTocEntry :: Block -> Bool
isTocEntry b = case blockBody b of
  Paragraph _ _ -> refers
  TheoremBlock {} -> refers
  _ -> False
  where
    refers = not (Set.null (tocReferences [b]))

-- | The blocks with each table of contents set by hand the list of a @toc without a body.
automaticTocBlocks :: [Block] -> [Block]
automaticTocBlocks = map $ \b ->
  b
    { blockBody = case blockBody b of
        TocBlock depth _ -> ChannelOutput (TocOutput depth)
        BulletList items -> BulletList (map item items)
        OrderedList items -> OrderedList (map item items)
        DefList gs -> DefList [g {dgDefs = map automaticTocBlocks (dgDefs g)} | g <- gs]
        other -> other
    }
  where
    item i = i {itemBlocks = automaticTocBlocks (itemBlocks i)}

{- | The blocks right inside a block. A figure in a frame takes no number, so
it is not among them.
-}
inner :: BlockBody -> [Block]
inner = \case
  BulletList items -> concatMap itemBlocks items
  OrderedList items -> concatMap itemBlocks items
  DefList gs -> concat (concatMap dgDefs gs)
  FigureBlock f -> figCaption f
  FrameBlock _ bs -> [b | b <- bs, not (isFigure b)]
  QuoteBlock bs -> bs
  TocBlock _ bs -> NE.toList bs
  _ -> []
  where
    isFigure b = case blockBody b of
      FigureBlock _ -> True
      _ -> False

-- | The inlines of a block itself, those of its caption too.
blockInlines :: Block -> [Inline]
blockInlines b = case blockBody b of
  Paragraph _ is -> is
  Heading _ _ is -> is
  TheoremBlock _ _ is -> is
  DefList gs -> concat (concatMap dgTerms gs)
  TableBlock t -> concat (tableCaption t) <> concat (tableHeader t) <> concat (concat (tableRows t))
  CodeBlock c -> concat (codeCaption c)
  _ -> []

-- | What is found at an inline and at those inside it, in order, the base of a ruby and the body of a note too.
foldInlines :: (forall s. InlineF s -> [a]) -> InlineF r -> [a]
foldInlines f i =
  f i <> case i of
    Ruby _ _ a -> concatMap (foldInlines f) (raBase a)
    Kenten _ _ xs -> into xs
    Color _ _ xs -> into xs
    CharStyle _ _ xs -> into xs
    OpenTypeFeatures _ _ _ xs -> into xs
    FontAxes _ _ _ xs -> into xs
    FontFallback _ _ xs -> into xs
    Outlined _ xs -> into xs
    Boxed _ _ xs -> into xs
    Distribute _ _ xs -> into xs
    Link _ _ xs -> into xs
    Lang _ _ xs -> into xs
    Resolved _ _ _ xs -> into xs
    Note _ _ _ bs -> note bs
    Sidenote _ _ _ bs -> note bs
    Endnote _ _ _ bs -> note bs
    ChannelItem _ c -> concatMap (foldInlines f) (ciBody c)
    IndexMark _ e -> concatMap into (ieTerms e)
    Cite _ items -> into (citeInlines items)
    _ -> []
  where
    into = concatMap (foldInlines f)
    note = concatMap (concatMap (foldInlines f)) . noteParagraphs
