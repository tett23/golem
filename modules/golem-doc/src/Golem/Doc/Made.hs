{- | The ranges of the nodes a filter made (root ADR 0609). The nodes of a
document are taken in the order of the document, each before what it
holds; a node a filter made without a range of its own takes that of the
nearest node before it with one, or, with none before it, the nearest one
after it, and keeps its construction position ('Borrowed'). In a document
without any node of a range of its own, it keeps the top of the file
('Placeless').
-}
module Golem.Doc.Made
  ( traverseSpans,
    traverseNodes,
    documentTexts,
    inlineTexts,
    traverseInlineSpans,
    withoutOrigins,
    documentNodeSpans,
    settleMade,
    placelessAt,
    unborrowed,
  )
where

import Control.Monad.State.Strict (evalState, state)
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.IntMap.Strict qualified as IntMap
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Syntax.Span

{- | Every span of the nodes of a document, in the order of the document,
each node before what it holds: the spans of the blocks, of the inlines,
of the lines of code that have one and of the arguments of the inlines
of fonts.
-}
traverseSpans :: (Applicative f) => (SrcSpan -> f SrcSpan) -> Document -> f Document
traverseSpans f = traverseNodes f (const . f)

-- | 'traverseSpans' with the spans of the texts given with their texts.
traverseNodes :: (Applicative f) => (SrcSpan -> f SrcSpan) -> (SrcSpan -> Text -> f SrcSpan) -> Document -> f Document
traverseNodes f g (Document file bs) = Document file <$> traverse (blockT f g) bs

-- | The texts of a document with their spans, in order.
documentTexts :: Document -> [(SrcSpan, Text)]
documentTexts = getConst . traverseNodes (\_ -> Const []) (\s t -> Const [(s, t)])

-- | The texts of inlines with their spans, in order.
inlineTexts :: InlineF r -> [(SrcSpan, Text)]
inlineTexts = getConst . inlineT (\_ -> Const []) (\s t -> Const [(s, t)])

blockT :: (Applicative f) => (SrcSpan -> f SrcSpan) -> (SrcSpan -> Text -> f SrcSpan) -> Block -> f Block
blockT f g (Block sp lbl lang body) = (\sp' body' -> Block sp' lbl lang body') <$> f sp <*> bodyT body
  where
    inls = traverse (inlineT f g)
    blocks = traverse (blockT f g)
    bodyT = \case
      Paragraph st is -> Paragraph st <$> inls is
      Heading lv a is -> (\toc is' -> Heading lv a {haTocTitle = toc} is') <$> traverse inls (haTocTitle a) <*> inls is
      BulletList items -> BulletList <$> traverse item items
      OrderedList items -> OrderedList <$> traverse item items
      DefList gs -> DefList <$> traverse (\(DefGroup ts ds) -> DefGroup <$> traverse inls ts <*> traverse blocks ds) gs
      TableBlock t ->
        (\c h r -> TableBlock t {tableCaption = c, tableHeader = h, tableRows = r})
          <$> traverse inls (tableCaption t)
          <*> traverse inls (tableHeader t)
          <*> traverse (traverse inls) (tableRows t)
      CodeBlock c ->
        (\cap ls -> CodeBlock c {codeCaption = cap, codeLines = ls})
          <$> traverse inls (codeCaption c)
          <*> traverse (\l -> (\s -> l {clSpan = s}) <$> traverse f (clSpan l)) (codeLines c)
      FigureBlock fig -> (\cap -> FigureBlock fig {figCaption = cap}) <$> blocks (figCaption fig)
      FrameBlock name held -> FrameBlock name <$> blocks held
      other -> pure other
    item (ListItem n held) = ListItem n <$> blocks held

inlineT :: (Applicative f) => (SrcSpan -> f SrcSpan) -> (SrcSpan -> Text -> f SrcSpan) -> InlineF r -> f (InlineF r)
inlineT f g = \case
  Text s t -> (`Text` t) <$> g s t
  Ruby s r a -> (\s' base -> Ruby s' r a {raBase = base}) <$> f s <*> traverse (inlineT f g) (raBase a)
  Kenten s k xs -> Kenten <$> f s <*> pure k <*> inls xs
  Color s c xs -> Color <$> f s <*> pure c <*> inls xs
  CharStyle s c xs -> CharStyle <$> f s <*> pure c <*> inls xs
  Tcy s c -> (`Tcy` c) <$> f s
  Warichu s t -> (`Warichu` t) <$> f s
  Upright s t -> (`Upright` t) <$> f s
  Number s q st -> (\s' -> Number s' q st) <$> f s
  Ref s k l -> (\s' -> Ref s' k l) <$> f s
  Deferred s e -> (`Deferred` e) <$> f s
  Note s n l bs -> (\s' bs' -> Note s' n l bs') <$> f s <*> traverse (blockT f g) bs
  Sidenote s n l bs -> (\s' bs' -> Sidenote s' n l bs') <$> f s <*> traverse (blockT f g) bs
  Endnote s n l bs -> (\s' bs' -> Endnote s' n l bs') <$> f s <*> traverse (blockT f g) bs
  IndexMark s e -> (`IndexMark` e) <$> f s
  Cite s items -> Cite <$> f s <*> traverse item items
  ProofComment s t -> (`ProofComment` t) <$> f s
  LineBreak s -> LineBreak <$> f s
  Aki s a -> (`Aki` a) <$> f s
  Kern s q -> (`Kern` q) <$> f s
  VariationGlyph s b v fb -> (\s' -> VariationGlyph s' b v fb) <$> f s
  DirectCid s (ns, n) (rs, r) (cs, c) fb ->
    (\s' ns' rs' cs' -> DirectCid s' (ns', n) (rs', r) (cs', c) fb) <$> f s <*> f ns <*> f rs <*> f cs
  OpenTypeFeatures s fs fb xs ->
    (\s' fs' xs' -> OpenTypeFeatures s' fs' fb xs') <$> f s <*> traverse (\(at, x) -> (,x) <$> f at) fs <*> inls xs
  FontAxes s name axes xs ->
    FontAxes
      <$> f s
      <*> traverse (\(at, x) -> (,x) <$> f at) name
      <*> traverse (\(at, tag, v) -> (,tag,v) <$> f at) axes
      <*> inls xs
  FontFallback s roles xs ->
    FontFallback <$> f s <*> traverse (\(t, at, r) -> (t,,r) <$> f at) roles <*> inls xs
  Outlined s xs -> Outlined <$> f s <*> inls xs
  InlineUnit s a t -> (\s' -> InlineUnit s' a t) <$> f s
  Fill s -> Fill <$> f s
  Distribute s w xs -> Distribute <$> f s <*> pure w <*> inls xs
  Boxed s b xs -> Boxed <$> f s <*> pure b <*> inls xs
  HideInline s w -> (`HideInline` w) <$> f s
  MathInline s src expr -> (\s' -> MathInline s' src expr) <$> f s
  DisplayMath s lbl m -> (\s' -> DisplayMath s' lbl m) <$> f s
  ChannelItem s c -> (\s' body -> ChannelItem s' c {ciBody = body}) <$> f s <*> inls (ciBody c)
  Link s u xs -> Link <$> f s <*> pure u <*> inls xs
  Lang s l xs -> Lang <$> f s <*> pure l <*> inls xs
  Resolved s k l xs -> Resolved <$> f s <*> pure k <*> pure l <*> inls xs
  QuoteMark s q t -> (\s' -> QuoteMark s' q t) <$> f s
  JoinLeft s -> JoinLeft <$> f s
  JoinUp s -> JoinUp <$> f s
  where
    inls = traverse (inlineT f g)
    item = \case
      CiteItem k l p q -> CiteItem k l <$> inls p <*> inls q
      CiteYearItem k l p q -> CiteYearItem k l <$> inls p <*> inls q

-- | 'traverseSpans' over one inline.
traverseInlineSpans :: (Applicative f) => (SrcSpan -> f SrcSpan) -> InlineF r -> f (InlineF r)
traverseInlineSpans f = inlineT f (const . f)

{- | The document without the tables of the origins of its texts (root ADR
0609), which no output has.
-}
withoutOrigins :: Document -> Document
withoutOrigins = runIdentity . traverseSpans (\s -> Identity s {spanOrigins = Nothing})

-- | The spans of the nodes of a document, in the order of 'traverseSpans'.
documentNodeSpans :: Document -> [SrcSpan]
documentNodeSpans = getConst . traverseSpans (\s -> Const [s])

{- | The rules of the ranges of the nodes a filter made (root ADR 0609),
applied when the output of a filter is read back: a node without a range
of its own ('madeBy') takes the range of the nearest node before it with
one, or after it with none before it, as a borrowed range; with no such
node in the document, it keeps the top of the file and its construction
position.
-}
settleMade :: Document -> Document
settleMade doc =
  let spans = zip [0 :: Int ..] (documentNodeSpans doc)
      own = IntMap.fromList [(i, s) | (i, s) <- spans, spanMade s == Unmade]
      settle i s = case madeBy s of
        Nothing -> s
        Just c -> case IntMap.lookupLT i own of
          Just (_, near) -> borrowed near c
          Nothing -> case IntMap.lookupGT i own of
            Just (_, near) -> borrowed near c
            Nothing -> (mkSpan (docFile doc) 0 0) {spanMade = Placeless c}
      borrowed near c = (plainSpan near) {spanMade = Borrowed c}
   in evalState (traverseSpans (\s -> state (\i -> (settle i s, i + 1))) doc) 0

{- | The nodes of the output of a plugin's filter at the top of the file,
which a plugin writes for a node without a range (root ADR 0609), made at
the construction position given: the value of @plugin@ of the item of
[[filters]].
-}
placelessAt :: SrcSpan -> Document -> Document
placelessAt c = runIdentity . traverseSpans (\s -> Identity (if spanMade s == Unmade && spanStart s == 0 && spanEnd s == 0 then s {spanMade = Placeless c} else s))

{- | The document as a plugin gets it (root ADR 0609): a node with a
borrowed range or none goes at the top of the file, as a node without a
range, since the ABI does not carry the mark nor the construction
position.
-}
unborrowed :: Document -> Document
unborrowed doc = runIdentity (traverseSpans (\s -> Identity (if spanMade s == Unmade then s else mkSpan (docFile doc) 0 0)) doc)
