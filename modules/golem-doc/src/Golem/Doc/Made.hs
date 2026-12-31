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
    Placed (..),
    traversePlaced,
    documentTexts,
    traverseLanguageSpans,
    documentPictures,
    documentFontRoles,
    pictureKey,
    inlineTexts,
    traverseInlineSpans,
    withoutPlaces,
    withPlace,
    withoutOrigins,
    documentNodeSpans,
    settleMade,
    traverseFormulas,
    placelessAt,
    unborrowed,
  )
where

import Control.Monad.State.Strict (evalState, state)
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.IntMap.Strict qualified as IntMap
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Syntax.Span

{- | Every span of the nodes of a document, in the order of the document,
each node before what it holds: the spans of the blocks, of the inlines,
of the lines of code that have one, of the rows of the displayed formulas
and of the arguments of the inlines of fonts.
-}
traverseSpans :: (Applicative f) => (SrcSpan -> f SrcSpan) -> Document -> f Document
traverseSpans f = traverseNodes f (const . f)

-- | 'traverseSpans' with the spans of the texts given with their texts.
traverseNodes :: (Applicative f) => (SrcSpan -> f SrcSpan) -> (SrcSpan -> Text -> f SrcSpan) -> Document -> f Document
traverseNodes f g = traverseWith (Visit False f (const f) g (\s body opts -> (,body,opts) <$> f s) (rowSpans f) (const pure) (const (pure . codeLangSpan)))

{- | A node the assembled book finds by its place (root ADR 0810): what the
ids of HTML tell of it.
-}
data Placed
  = -- | a heading, with its label
    PlacedHeading !(Maybe Text)
  | PlacedIndexMark
  | -- | an item of a channel, with the channel
    PlacedItem !Text
  | -- | an output of a list, a figure, a code block, a table, a theorem, a displayed formula, a row of one, a note or a citation
    PlacedOther
  deriving stock (Eq, Show)

-- | The spans of the nodes the assembled book finds by their places, in the order of 'traverseSpans' (root ADR 0810).
traversePlaced :: (Applicative f) => (Placed -> SrcSpan -> f SrcSpan) -> Document -> f Document
traversePlaced f = traverseWith (Visit True pure f (const . pure) (\s body opts -> pure (s, body, opts)) (rowSpans (f PlacedOther)) (const pure) (const (pure . codeLangSpan)))

-- | The displayed formulas of a document, in order, in blocks and in paragraphs.
traverseFormulas :: (Applicative f) => (MathBlockBody -> f MathBlockBody) -> Document -> f Document
traverseFormulas f = traverseWith (Visit True pure (const pure) (const . pure) (\s body opts -> pure (s, body, opts)) f (const pure) (const (pure . codeLangSpan)))

{- | Where the languages of the code blocks of a document are written, in
order, each with the span of its block (root ADR 0856). They are no spans
of nodes: 'traverseSpans' passes them over.
-}
traverseLanguageSpans :: (Applicative f) => (SrcSpan -> Code -> f (Maybe SrcSpan)) -> Document -> f Document
traverseLanguageSpans = traverseWith . Visit True pure (const pure) (const . pure) (\s body opts -> pure (s, body, opts)) pure (const pure)

rowSpans :: (Applicative f) => (SrcSpan -> f SrcSpan) -> MathBlockBody -> f MathBlockBody
rowSpans f m = (\rows -> m {mathBlockRows = rows}) <$> traverse (\r -> (\s -> r {mathRowSpan = s}) <$> f (mathRowSpan r)) (mathBlockRows m)

-- | What is done at the span of each node: of one the book finds by its place, of a text and of a picture of TikZ in a line, with what they hold; at a displayed formula; at the font role of a unit or of a picture drawn with characters; and at the language of a code block.
data Visit f = Visit
  { -- | whether texts are passed over, so that a row of texts alone is not made again (root ADR 0810)
    viPassesTexts :: Bool,
    viNode :: SrcSpan -> f SrcSpan,
    viPlaced :: Placed -> SrcSpan -> f SrcSpan,
    viText :: SrcSpan -> Text -> f SrcSpan,
    viPicture :: SrcSpan -> [LocatedText] -> Maybe LocatedText -> f (SrcSpan, [LocatedText], Maybe LocatedText),
    viFormula :: MathBlockBody -> f MathBlockBody,
    -- | the font role of a unit or of a picture drawn with characters, at the node of the span
    viFontRole :: SrcSpan -> Maybe Text -> f (Maybe Text),
    -- | where the language of a code block is written, at the block of the span
    viLanguage :: SrcSpan -> Code -> f (Maybe SrcSpan)
  }

traverseWith :: (Applicative f) => Visit f -> Document -> f Document
traverseWith visit (Document file bs) = Document file <$> traverse (blockT visit) bs

-- | The bodies and the options of the pictures of TikZ in the lines of a document, in order (root ADR 0786).
documentPictures :: Document -> [([LocatedText], Maybe LocatedText)]
documentPictures = getConst . traverseWith (Visit True (\_ -> Const []) (\_ _ -> Const []) (\_ _ -> Const []) (\_ body opts -> Const [(body, opts)]) (\_ -> Const []) (\_ _ -> Const []) (\_ _ -> Const []))

{- | The font roles that the units and the pictures drawn with characters
(root ADR 0602) of a document name, each with the span of its node, in
order, wherever they are (root ADR 0877). One that names no role has none.
-}
documentFontRoles :: Document -> [(SrcSpan, Text)]
documentFontRoles = getConst . traverseWith (Visit True (\_ -> Const []) (\_ _ -> Const []) (\_ _ -> Const []) (\_ _ _ -> Const []) (\_ -> Const []) (\s role -> Const [(s, r) | Just r <- [role]]) (\_ _ -> Const []))

{- | The name of a picture of TikZ in a line by what it is drawn from (root
ADR 0786): two pictures of one body and the same options are one drawing.
-}
pictureKey :: [LocatedText] -> Maybe LocatedText -> Text
pictureKey body opts = "golem-inline-tikz:" <> T.intercalate "\n" (map locText body) <> maybe "" (("\0" <>) . locText) opts

-- | The texts of a document with their spans, in order.
documentTexts :: Document -> [(SrcSpan, Text)]
documentTexts = getConst . traverseNodes (\_ -> Const []) (\s t -> Const [(s, t)])

-- | The texts of inlines with their spans, in order.
inlineTexts :: InlineF r -> [(SrcSpan, Text)]
inlineTexts = getConst . inlineT (Visit False (\_ -> Const []) (\_ _ -> Const []) (\s t -> Const [(s, t)]) (\_ _ _ -> Const []) (\_ -> Const []) (\_ _ -> Const []) (\_ _ -> Const []))

blockT :: (Applicative f) => Visit f -> Block -> f Block
blockT visit@Visit {viNode = f} (Block sp lbl lang body) = (\sp' body' -> Block sp' lbl lang body') <$> at sp <*> bodyT body
  where
    at = case body of
      Heading {} -> viPlaced visit (PlacedHeading lbl)
      ChannelOutput _ -> viPlaced visit PlacedOther
      TocBlock _ _ -> viPlaced visit PlacedOther
      FigureBlock _ -> viPlaced visit PlacedOther
      CodeBlock _ -> viPlaced visit PlacedOther
      TableBlock _ -> viPlaced visit PlacedOther
      TheoremBlock {} -> viPlaced visit PlacedOther
      MathBlock _ -> viPlaced visit PlacedOther
      _ -> f
    inls = traverse (inlineT visit)
    blocks = traverse (blockT visit)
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
          <*> traverse row (tableRows t)
      CodeBlock c ->
        (\lsp cap ls -> CodeBlock c {codeLangSpan = lsp, codeCaption = cap, codeLines = ls})
          <$> viLanguage visit sp c
          <*> traverse inls (codeCaption c)
          <*> traverse (\l -> (\s -> l {clSpan = s}) <$> traverse f (clSpan l)) (codeLines c)
      FigureBlock fig -> (\cap -> FigureBlock fig {figCaption = cap}) <$> blocks (figCaption fig)
      FrameBlock name held -> FrameBlock name <$> blocks held
      QuoteBlock held -> QuoteBlock <$> blocks held
      TocBlock depth held -> TocBlock depth <$> traverse (blockT visit) held
      TheoremBlock st hd is -> TheoremBlock st hd <$> inls is
      MathBlock m -> MathBlock <$> viFormula visit m
      TextArtBlock t -> (\role -> TextArtBlock t {taFont = role}) <$> viFontRole visit sp (taFont t)
      other -> pure other
    -- a table has cells by the million, most of them of texts alone (docs/adr/0224)
    row cells
      | viPassesTexts visit && all (all isText) cells = pure cells
      | otherwise = traverse inls cells
    isText = \case
      Text _ _ -> True
      _ -> False
    item (ListItem n held) = ListItem n <$> blocks held

inlineT :: (Applicative f) => Visit f -> InlineF r -> f (InlineF r)
inlineT visit@Visit {viNode = f, viPlaced = placed} = \case
  Text s t -> (`Text` t) <$> viText visit s t
  Ruby s r a -> (\s' base -> Ruby s' r a {raBase = base}) <$> f s <*> traverse (inlineT visit) (raBase a)
  Kenten s k xs -> Kenten <$> f s <*> pure k <*> inls xs
  Color s c xs -> Color <$> f s <*> pure c <*> inls xs
  CharStyle s c xs -> CharStyle <$> f s <*> pure c <*> inls xs
  Tcy s c -> (`Tcy` c) <$> f s
  Warichu s t -> (`Warichu` t) <$> f s
  Upright s t -> (`Upright` t) <$> f s
  Number s q st -> (\s' -> Number s' q st) <$> f s
  Ref s k l -> (\s' -> Ref s' k l) <$> f s
  Deferred s e -> (`Deferred` e) <$> f s
  Note s n l bs -> (\s' bs' -> Note s' n l bs') <$> placed PlacedOther s <*> traverse (blockT visit) bs
  Sidenote s n l bs -> (\s' bs' -> Sidenote s' n l bs') <$> placed PlacedOther s <*> traverse (blockT visit) bs
  Endnote s n l bs -> (\s' bs' -> Endnote s' n l bs') <$> placed PlacedOther s <*> traverse (blockT visit) bs
  IndexMark s e -> (\s' ts -> IndexMark s' e {ieTerms = ts}) <$> placed PlacedIndexMark s <*> traverse inls (ieTerms e)
  Cite s items -> Cite <$> placed PlacedOther s <*> traverse item items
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
  InlineUnit s a t -> (\s' role -> InlineUnit s' a {unitFont = role} t) <$> f s <*> viFontRole visit s (unitFont a)
  Fill s -> Fill <$> f s
  Distribute s w xs -> Distribute <$> f s <*> pure w <*> inls xs
  Boxed s b xs -> Boxed <$> f s <*> pure b <*> inls xs
  HideInline s w -> (`HideInline` w) <$> f s
  MathInline s src expr -> (\s' -> MathInline s' src expr) <$> f s
  DisplayMath s lbl m -> (`DisplayMath` lbl) <$> placed PlacedOther s <*> viFormula visit m
  TikzInline s alt body opts -> (\(s', body', opts') -> TikzInline s' alt body' opts') <$> viPicture visit s body opts
  ChannelItem s c -> (\s' body -> ChannelItem s' c {ciBody = body}) <$> placed (PlacedItem (ciChannel c)) s <*> inls (ciBody c)
  Link s u xs -> Link <$> f s <*> pure u <*> inls xs
  Lang s l xs -> Lang <$> f s <*> pure l <*> inls xs
  Resolved s k l xs -> Resolved <$> f s <*> pure k <*> pure l <*> inls xs
  QuoteMark s q t -> (\s' -> QuoteMark s' q t) <$> f s
  JoinLeft s -> JoinLeft <$> f s
  JoinUp s -> JoinUp <$> f s
  where
    inls = traverse (inlineT visit)
    item = \case
      CiteItem k l p q -> CiteItem k l <$> inls p <*> inls q
      CiteYearItem k l p q -> CiteYearItem k l <$> inls p <*> inls q

-- | 'traverseSpans' over one inline.
traverseInlineSpans :: (Applicative f) => (SrcSpan -> f SrcSpan) -> InlineF r -> f (InlineF r)
traverseInlineSpans f = inlineT (Visit False f (const f) (const . f) (\s body opts -> (,body,opts) <$> f s) (rowSpans f) (const pure) (const (pure . codeLangSpan)))

-- | Inlines at the top of the file at every depth, to compare what is written without where (root ADR 0789).
withoutPlaces :: [InlineF r] -> [InlineF r]
withoutPlaces = withPlace (mkSpan (FileId 0) 0 0)

-- | Inlines at one place at every depth: those of a text that is in no source of the book (root ADR 0790).
withPlace :: SrcSpan -> [InlineF r] -> [InlineF r]
withPlace place = runIdentity . traverse (inlineT (Visit False (Identity . const place) (\_ _ -> Identity place) (\_ _ -> Identity place) (\_ body opts -> Identity (place, map placed body, placed <$> opts)) (rowSpans (Identity . const place)) (const pure) (const (pure . codeLangSpan))))
  where
    placed t = t {locSpan = place}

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
