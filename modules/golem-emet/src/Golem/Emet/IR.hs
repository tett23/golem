{- | The semantic IR as values of .emet (docs/adr/0162): the data types of
the built-in modules @Inline@ and @Block@ ('Golem.Emet.Builtins'), whose
constructors are those of the serialisation of the ABI with the plugins.

What the data types do not show is carried beside the values: the span
of each node, the label of each block and of each note (root ADR 0422), the number of each note and the
expression of each 'Deferred', and the language of each block (docs/adr ADR 0187). A node that comes in has one more field
after its own, the index of what it carries; a function reads it as any
other value only through the patterns, which do not see it. A node a
function makes has no such field and takes the span given for a new node
(the call of a command, or the top of the file of a filter); a node
passed through keeps its own. A deferred expression can only come in:
its constructor is hidden, and its value is the index of the expression.
-}
module Golem.Emet.IR
  ( Result (..),
    Carried,
    emptyCarried,
    Enc,
    runEnc,
    runEncWith,
    carryTable,
    tableMaterialValue,
    encodeInlines,
    encodeBlocks,
    carriedDeferred,
    decodeInlines,
    decodeBlocks,
    decodeFilterBlocks,
    hiddenSpan,
    decodeDrawing,
    decodePdfProgram,
    encodeInlinesValue,
    encodeBlocksValue,
    decodeInlinesValue,
    decodeBlocksValue,
    decodeFilterBlocksValue,
    resultToEmbedValue,
    pushCarriedMeta,
    decodeDrawingValue,
    decodePdfProgramValue,
  )
where

import Control.Monad (when)
import Control.Monad.State.Strict
import Data.Foldable (toList)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Sequence (Seq)
import Data.Sequence qualified as Seq
import Data.Text (Text)
import Data.Text qualified as T
import Data.Void (absurd)
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR
import Golem.Emet.Host (EmbedValue (..), TableMaterial (..))
import Golem.Eval.Value (Value (..), kentenConstructor, kentenShapeWire, legacyKentenShape, numberOf)
import Golem.Syntax
import Numeric.Natural (Natural)

{- | A value that a call returns or takes: a value of the expression
context, a character, a constructor and its fields, a list or a tuple. A
function cannot be passed in or out.
-}
data Result
  = RPrim !Value
  | RChar !Char
  | RCon !Text ![Result]
  | RList ![Result]
  | RTuple ![Result]
  | -- | a function, which cannot leave the evaluator
    RFun
  deriving stock (Eq, Show)

{- | What a node carries that its fields do not show: its span, the label
of a block or a note (root ADR 0422), the language of a block, the number
of a note, the outline (root ADR 0464) and the placement (root ADR
0509) of a figure, and the table style (root ADR 0526) and source rule
row (root ADR 0695) of a table. A filter passes them through.
-}
data Hidden = Hidden !SrcSpan !(Maybe Text) !(Maybe Text) !Int !(Maybe Text, FigurePlacement, Maybe Text, Bool)

noBlockExtras :: (Maybe Text, FigurePlacement, Maybe Text, Bool)
noBlockExtras = (Nothing, noPlacement, Nothing, False)

data PendingNote = PendingFootnote | PendingEndnote
  deriving stock (Eq)

-- | What the nodes that came in carry, by their indexes.
data Carried = Carried
  { cHidden :: !(Seq Hidden),
    cDeferred :: !(Seq DeferredExpr),
    -- | the overrides of the rubies that came in (root ADR 0379, 0511)
    cRubyFormatting :: !(Seq RubyOptions),
    cPendingNotes :: !(Map.Map Natural PendingNote),
    cTables :: !(Seq Table),
    cFontArgumentSpans :: !(Map.Map Natural [SrcSpan]),
    cGlyphFallbacks :: !(Map.Map Natural Text),
    -- | the boxes of regex styles that came in, by the index of their text (root ADR 0661)
    cBoxes :: !(Map.Map Natural Inline),
    cBundled :: !Bool,
    cCheckingBundled :: !Bool
  }

emptyCarried :: Carried
emptyCarried = Carried Seq.empty Seq.empty Seq.empty Map.empty Seq.empty Map.empty Map.empty Map.empty False False

-- | The deferred expressions that came in, which alone may go out.
carriedDeferred :: Carried -> [DeferredExpr]
carriedDeferred = toList . cDeferred

type Enc = State Carried

runEnc :: Enc a -> (a, Carried)
runEnc = runEncWith emptyCarried

runEncWith :: Carried -> Enc a -> (a, Carried)
runEncWith = flip runState

-- | A node with the index of what it carries after its fields, as @$in@, which no program can write.
node :: Text -> [Result] -> Hidden -> Enc Result
node c fs h = do
  i <- gets (Seq.length . cHidden)
  modify' (\s -> s {cHidden = cHidden s Seq.|> h})
  pure (RCon c (fs <> [RCon "$in" [nat i]]))

-- | The span of a node that came in, by its index (root ADR 0609).
hiddenSpan :: Carried -> Integer -> Maybe SrcSpan
hiddenSpan carried i
  | i < 0 || i > toInteger (maxBound :: Int) = Nothing
  | otherwise = (\(Hidden sp _ _ _ _) -> sp) <$> Seq.lookup (fromInteger i) (cHidden carried)

{- | What a node carries after its fields (root ADR 0609): the index of
what came in with it (@$in@), the construction position of a node a
filter made (@$made@) and the ranges given with @at@ (@$at@), the last
of which counts.
-}
trailing :: Int -> [Result] -> ([Result], Maybe Natural, Maybe SrcSpan, Maybe SrcSpan)
trailing n fs =
  let (own, rest) = splitAt n fs
   in ( own,
        case [i | RCon "$in" [RPrim (VNat i)] <- rest] of
          i : _ -> Just i
          [] -> Nothing,
        lastOf [sp | RCon "$made" xs <- rest, Just sp <- [rangeOf xs]],
        lastOf [sp | RCon "$at" xs <- rest, Just sp <- [rangeOf xs]]
      )
  where
    lastOf xs = case reverse xs of
      x : _ -> Just x
      [] -> Nothing
    rangeOf = \case
      [RPrim (VNat f), RPrim (VNat a), RPrim (VNat b)] | a <= b -> Just (mkSpan (FileId (fromIntegral f)) (fromIntegral a) (fromIntegral b))
      _ -> Nothing

-- | The index after the fields of a node, Nothing for a node made.
trailingIndex :: Int -> [Result] -> Maybe Natural
trailingIndex n fs = let (_, i, _, _) = trailing n fs in i

nat :: (Integral a) => a -> Result
nat = RPrim . VNat . fromIntegral

int :: (Integral a) => a -> Result
int = RPrim . VInt . toInteger

str :: Text -> Result
str = RPrim . VString

symbol :: Text -> Result
symbol = RPrim . VSymbol

kentenResult :: Text -> Result
kentenResult name = maybe (str name) (\shape -> con (T.pack (show shape)) []) (legacyKentenShape name)

bool :: Bool -> Result
bool = RPrim . VBool

con :: Text -> [Result] -> Result
con = RCon

maybeR :: (a -> Result) -> Maybe a -> Result
maybeR f = maybe (con "Nothing" []) (\x -> con "Just" [f x])

maybeE :: (a -> Enc Result) -> Maybe a -> Enc Result
maybeE f = maybe (pure (con "Nothing" [])) (fmap (\x -> con "Just" [x]) . f)

listE :: (a -> Enc Result) -> [a] -> Enc Result
listE f xs = RList <$> mapM f xs

encodeInlines :: [Inline] -> Enc Result
encodeInlines = listE encodeInline

encodeNoRuby :: [InlineNoRuby] -> Enc Result
encodeNoRuby = listE (encodeInline . withRuby)

withRuby :: InlineNoRuby -> Inline
withRuby = \case
  Text s t -> Text s t
  Kenten s sh xs -> Kenten s sh (map withRuby xs)
  Color s c xs -> Color s c (map withRuby xs)
  CharStyle s c xs -> CharStyle s c (map withRuby xs)
  Tcy s t -> Tcy s t
  Warichu s t -> Warichu s t
  Upright s t -> Upright s t
  InlineUnit s a t -> InlineUnit s a t
  Number s n st -> Number s n st
  Ref s k l -> Ref s k l
  Deferred s e -> Deferred s e
  Note s n lbl bs -> Note s n lbl bs
  Sidenote s n lbl bs -> Sidenote s n lbl bs
  Endnote s n lbl bs -> Endnote s n lbl bs
  IndexMark s e -> IndexMark s (absurd <$> e)
  Cite s is -> Cite s (map (fmap absurd) is)
  ProofComment s t -> ProofComment s t
  LineBreak s -> LineBreak s
  JoinLeft s -> JoinLeft s
  JoinUp s -> JoinUp s
  Aki s a -> Aki s a
  Kern s q -> Kern s q
  VariationGlyph s b v fallback -> VariationGlyph s b v fallback
  DirectCid s n role collection fallback -> DirectCid s n role collection fallback
  OpenTypeFeatures s features fallback xs -> OpenTypeFeatures s features fallback (map withRuby xs)
  FontAxes s name axes xs -> FontAxes s name axes (map withRuby xs)
  FontFallback s roles xs -> FontFallback s roles (map withRuby xs)
  Outlined s xs -> Outlined s (map withRuby xs)
  Fill s -> Fill s
  HideInline s w -> HideInline s w
  Distribute s w xs -> Distribute s w (map withRuby xs)
  Boxed s w xs -> Boxed s w (map withRuby xs)
  MathInline s src expr -> MathInline s src expr
  DisplayMath s lbl m -> DisplayMath s lbl m
  TikzInline s alt body opts -> TikzInline s alt body opts
  ChannelItem s c -> ChannelItem s c
  Link s u xs -> Link s u (map withRuby xs)
  Lang s l xs -> Lang s l (map withRuby xs)
  Resolved s k l xs -> Resolved s k l (map withRuby xs)
  QuoteMark s q t -> QuoteMark s q t

-- | The characters of the inlines of a box (root ADR 0661): texts in character styles.
boxedText :: [Inline] -> Text
boxedText = T.concat . map (\case Text _ t -> t; CharStyle _ _ ys -> boxedText ys; Boxed _ _ ys -> boxedText ys; _ -> "")

encodeNote :: Text -> Maybe PendingNote -> SrcSpan -> Int -> Maybe Text -> [Block] -> Enc Result
encodeNote name pending sp number label body = do
  encoded <- encodeBlocks body
  case pending of
    Just kind | number > 0 && null body ->
      modify' $ \carried ->
        let index = fromIntegral (Seq.length (cHidden carried))
         in carried {cPendingNotes = Map.insert index kind (cPendingNotes carried)}
    _ -> pure ()
  node name [encoded] (Hidden sp label Nothing number noBlockExtras)

encodeInline :: Inline -> Enc Result
encodeInline = \case
  Text sp t -> at sp "Text" [str t]
  -- the overrides of a ruby, which its data type does not have, are carried by their index (root ADR 0511)
  Ruby sp _ a -> do
    b <- encodeNoRuby (raBase a)
    let fields = [b, str (raReading a), maybeR str (raOtherReading a)]
    annotation <-
      if raOptions a == defaultRubyOptions
        then pure (con "RubyAnnotation" fields)
        else do
          i <- gets (Seq.length . cRubyFormatting)
          modify' (\cx -> cx {cRubyFormatting = cRubyFormatting cx Seq.|> raOptions a})
          pure (con "RubyAnnotation" (fields <> [nat i]))
    at sp "Ruby" [annotation]
  Kenten sp sh xs -> encodeInlines xs >>= \b -> at sp "Kenten" [maybeR kentenResult sh, b]
  Color sp c xs -> encodeInlines xs >>= \b -> at sp "Color" [symbol c, b]
  CharStyle sp c xs -> encodeInlines xs >>= \b -> at sp "CharStyle" [symbol c, b]
  Tcy sp t -> at sp "Tcy" [case t of TcyLiteral literal -> con "TcyLiteral" [str literal]; TcyNumber q -> con "TcyNumber" [RPrim (VRat q)]]
  Warichu sp t -> at sp "Warichu" [str t]
  Upright sp t -> at sp "Upright" [str t]
  Number sp n st -> at sp "Number" [RPrim (VRat n), maybeR numberStyle st]
  Ref sp k l -> at sp "Ref" [con (refKind k) [], str l]
  Deferred sp e -> do
    j <- gets (Seq.length . cDeferred)
    modify' (\s -> s {cDeferred = cDeferred s Seq.|> e})
    at sp "Deferred" [con "Opaque" [nat j]]
  -- the label of a note is carried as that of a block (root ADR 0422)
  Note sp n lbl bs -> encodeNote "Note" (Just PendingFootnote) sp n lbl bs
  Sidenote sp n lbl bs -> encodeNote "Sidenote" Nothing sp n lbl bs
  Endnote sp n lbl bs -> encodeNote "Endnote" (Just PendingEndnote) sp n lbl bs
  -- the kind of a mark (docs/adr/0265)
  IndexMark sp (IndexEntry ts rs k) -> listE encodeInlines ts >>= \terms -> at sp "IndexMark" [terms, RList (map str rs), indexKind k]
  -- the items of a citation (docs/adr/0266)
  Cite sp is -> listE citeItemE is >>= \items -> at sp "Cite" [items]
  ProofComment sp t -> at sp "ProofComment" [str t]
  LineBreak sp -> at sp "LineBreak" []
  -- the marks of the joins of table cells (root ADR 0636)
  JoinLeft sp -> at sp "JoinLeft" []
  JoinUp sp -> at sp "JoinUp" []
  Aki sp a -> at sp "Aki" [aki a]
  Kern sp q -> at sp "Kern" [RPrim (VRat q)]
  VariationGlyph sp base selector fallback -> glyphAt sp fallback "VariationGlyph" [str (T.singleton base), str (T.singleton selector)]
  DirectCid sp (nsp, n) (rsp, role) (csp, collection) fallback ->
    fontAt sp [nsp, rsp, csp] "DirectCid" [nat n, symbol role, str collection, str fallback]
  OpenTypeFeatures sp features fallback xs -> do
    body <- encodeInlines xs
    carryFallback fallback
    fontAt sp (map fst features) "OpenTypeFeatures" [RList (map (str . snd) features), body]
  FontAxes sp name axes xs -> do
    body <- encodeInlines xs
    let spans = maybe sp fst name : [atSpan | (atSpan, _, _) <- axes]
        axis (_, tag, value) = con "FontAxis" [str tag, RPrim (VRat value)]
    fontAt sp spans "FontAxes" [maybeR (str . snd) name, RList (map axis axes), body]
  Outlined sp xs -> do
    body <- encodeInlines xs
    at sp "Outlined" [body]
  -- a string set as one unit (root ADR 0602)
  InlineUnit sp (UnitAttrs f c v a) t -> at sp "Unit" [maybeR symbol f, unitClassR c, unitVerticalR v, maybeR str a, str t]
  FontFallback sp roles xs -> do
    body <- encodeInlines xs
    let pair (target, _, role) = con "FontFallbackRole" [str target, symbol role]
    fontAt sp [a | (_, a, _) <- roles] "FontFallback" [RList (map pair roles), body]
  ChannelItem sp (ChannelItemData c k r body) -> encodeInlines body >>= \b -> at sp "ChannelItem" [str c, maybeR str k, maybeR str r, b]
  -- a link to an external URL (docs/adr ADR 0182)
  Link sp u xs -> encodeInlines xs >>= \b -> at sp "Link" [str u, b]
  -- a language span (docs/adr ADR 0187)
  Lang sp l xs -> encodeInlines xs >>= \b -> at sp "Lang" [str l, b]
  -- [fill] and [distribute] (root ADR 0491): the width of a distribute as the amount of an aki
  Fill sp -> at sp "Fill" []
  HideInline sp w -> at sp "HideInline" [aki w]
  Distribute sp w xs -> encodeInlines xs >>= \b -> at sp "Distribute" [aki w, b]
  MathInline sp src expr -> at sp "MathInline" [str src, mathExprR expr]
  -- a displayed formula inside a paragraph (root ADR 0783)
  DisplayMath sp lbl m -> mathBlockR m >>= \fields -> at sp "DisplayMath" (maybeR str lbl : fields)
  TikzInline sp alt body opts -> at sp "TikzInline" [str alt, RList (map locatedTextR body), maybeR locatedTextR opts]
  {- the functions run in S0, before the regex styles lay their boxes
  (root ADR 0661): a box is the text of its characters, and comes back
  as it came in when the text is the same -}
  x@(Boxed sp _ xs) -> do
    index <- gets (fromIntegral . Seq.length . cHidden)
    modify' (\cx -> cx {cBoxes = Map.insert index x (cBoxes cx)})
    at sp "Text" [str (boxedText xs)]
  {- the functions run in S0, before the assembly resolves the references
  (docs/adr/0215): a resolved one would be the reference as written -}
  Resolved sp k l _ -> at sp "Ref" [con (refKind k) [], str l]
  -- a quotation mark [q] placed (root ADR 0631)
  QuoteMark sp q t -> at sp "QuoteMark" [quoteSideR q, str t]
  where
    at sp c fs = node c fs (Hidden sp Nothing Nothing 0 noBlockExtras)
    carryFallback :: Maybe Text -> Enc ()
    carryFallback = mapM_ $ \alt -> do
      index <- gets (fromIntegral . Seq.length . cHidden)
      modify' (\carried -> carried {cGlyphFallbacks = Map.insert index alt (cGlyphFallbacks carried)})
    glyphAt sp fallback c fs = carryFallback fallback >> at sp c fs
    fontAt sp spans c fs = do
      index <- gets (fromIntegral . Seq.length . cHidden)
      modify' (\carried -> carried {cFontArgumentSpans = Map.insert index spans (cFontArgumentSpans carried)})
      at sp c fs
    numberStyle = \case
      StyleKanji -> con "Kanji" []
      StyleKanjiDigits -> con "KanjiDigits" []
      StyleTcy -> con "TateChuYoko" []
    refKind = \case
      RefNumber -> "RefNumber"
      RefTitle -> "RefTitle"
      RefPage -> "RefPage"
      RefNumberFull -> "RefNumberFull"
      RefNumberBare -> "RefNumberBare"
    indexKind = \case
      IndexPoint -> con "IndexPoint" []
      IndexRangeBegin -> con "IndexRangeBegin" []
      IndexRangeEnd -> con "IndexRangeEnd" []
      IndexSee k ts -> con "IndexSee" [con (seeKindName k) [], RList (map str ts)]
    seeKindName = \case
      SeeAuto -> "SeeAuto"
      SeeOnly -> "SeeOnly"
      SeeAlso -> "SeeAlso"
    citeItemE item = (\a b -> con (if citationYearOnly item then "CiteYearItem" else "CiteItem") [str (citKey item), maybeR locator (citLocator item), a, b]) <$> encodeInlines (citPrefix item) <*> encodeInlines (citSuffix item)
    locator (Locator l v) = con "Locator" [str (locatorLabelName l), locatorValue v]
    locatorValue = \case
      LocNumber n -> con "LocNumber" [nat (max 0 n)]
      LocRange a b -> con "LocRange" [nat (max 0 a), nat (max 0 b)]
      LocText t -> con "LocText" [str t]

-- | Whether a paragraph style has keys of @style (root ADR 0467).
hasKeys :: StyleRef -> Bool
hasKeys = not . Map.null . styleRefKeys

-- | The keys of a paragraph style as a List StyleKey, in the order of the keys (root ADR 0467).
styleKeysR :: StyleRef -> Result
styleKeysR r = RList [con "StyleKey" [str k, value v] | (k, v) <- Map.toAscList (styleRefKeys r)]
  where
    value = \case
      StyleWord w -> con "StyleWord" [str w]
      StyleString t -> con "StyleString" [str t]

-- | Store a driver table once, keeping cells and style metadata intact.
carryTable :: Table -> Enc TableMaterial
carryTable table = state $ \carried ->
  let tables = cTables carried
   in (TableMaterial (Seq.length tables), carried {cTables = tables Seq.|> table})

-- | The tag cannot be written as a constructor in Emet source.
tableMaterialValue :: TableMaterial -> Result
tableMaterialValue (TableMaterial index) = con "$tableMaterial" [nat index]

encodeTable :: Table -> Enc Result
encodeTable (Table al ws cap nonum st h rows _ _) = do
  c <- maybeE encodeInlines cap
  hs <- listE encodeInlines h
  rs <- listE (listE encodeInlines) rows
  pure (con "Table" [RList (map alignment al), RList (map columnWidth ws), c, bool nonum, maybeR (symbol . styleRefName) st, hs, rs])
  where
    columnWidth = \case
      ColumnAuto -> con "ColumnAuto" []
      ColumnZw q -> con "ColumnZw" [RPrim (VRat q)]
      w@(ColumnAbs _) -> con "ColumnAbs" [nat (fromMaybe 0 (columnAbsoluteSp w))]
      ColumnPercent q -> con "ColumnPercent" [RPrim (VRat q)]
    alignment = \case
      AlignDefault -> con "AlignDefault" []
      AlignLeft -> con "AlignLeft" []
      AlignCenter -> con "AlignCenter" []
      AlignRight -> con "AlignRight" []

encodeBlocks :: [Block] -> Enc Result
encodeBlocks = listE encodeBlock

encodeBlock :: Block -> Enc Result
encodeBlock (Block sp lbl blang body) = do
  (c, fs) <- case body of
    -- a style with keys (root ADR 0467) is a KeyedParagraph; one without keys is as before
    Paragraph (Just r) xs | hasKeys r -> encodeInlines xs >>= \b -> pure ("KeyedParagraph", [symbol (styleRefName r), styleKeysR r, b])
    Paragraph st xs -> encodeInlines xs >>= \b -> pure ("Paragraph", [maybeR (symbol . styleRefName) st, b])
    Heading lv (HeadingAttrs toc n nonum notoc) xs -> do
      t <- maybeE encodeInlines toc
      b <- encodeInlines xs
      pure ("Heading", [nat lv, con "HeadingAttrs" [t, maybeR nat n, bool nonum, bool notoc], b])
    BulletList items -> (\is -> ("BulletList", [is])) <$> listE item items
    OrderedList items -> (\is -> ("OrderedList", [is])) <$> listE item items
    DefList gs -> (\g -> ("DefList", [g])) <$> listE (\(DefGroup ts ds) -> (\a b -> con "DefGroup" [a, b]) <$> listE encodeInlines ts <*> listE encodeBlocks ds) gs
    TableBlock t -> do
      bundled <- gets cBundled
      if bundled
        then (\material -> ("TableBlock", [tableMaterialValue material])) <$> carryTable t
        else do
          table <- encodeTable t
          pure $ case tableStyle t of
            -- the cells in a style with keys (root ADR 0467)
            Just r | hasKeys r -> ("KeyedTableBlock", [table, styleKeysR r])
            _ -> ("TableBlock", [table])
    CodeBlock (Code lang nums file cap diff ls nonum) -> do
      c <- maybeE encodeInlines cap
      cls <- mapM codeLine ls
      pure ("CodeBlock", [con "Code" [maybeR str lang, maybeR bool nums, maybeR str file, c, bool diff, RList cls, bool nonum]])
    FigureBlock (Figure src web alt wrap width cap page rot nonum _ _) -> do
      c <- encodeBlocks cap
      pure ("FigureBlock", [con "Figure" [figureSourceR src, maybeR str web, str alt, maybeR wrapR wrap, maybeR str width, c, maybeR nat page, bool rot, bool nonum]])
    ChannelOutput ch -> pure ("ChannelOutput", [channel ch])
    ForcedBreak k -> pure ("ForcedBreak", [con (breakKind k) []])
    PageControl pc -> pure ("PageControl", [pageControl pc])
    BlankLines n -> pure ("BlankLines", [nat n])
    Separator name -> pure ("Separator", [symbol name])
    FrameBlock name bs -> (\b -> ("FrameBlock", [symbol name, b])) <$> encodeBlocks bs
    -- a quote of paragraphs (root ADR 0696)
    QuoteBlock bs -> (\b -> ("QuoteBlock", [b])) <$> encodeBlocks bs
    -- a table of contents set by hand (root ADR 0850)
    TocBlock depth bs -> (\b -> ("TocBlock", [nat depth, b])) <$> encodeBlocks (NE.toList bs)
    -- a display math block (root ADR 0700)
    MathBlock m -> ("MathBlock",) <$> mathBlockR m
    -- a theorem paragraph (root ADR 0700); a function runs before the assembly, so its head has a word (root ADR 0783)
    TheoremBlock st (TheoremHead title qed) is -> do
      xs <- encodeInlines is
      let th = con "TheoremHead" [str (maybe "" ttName title), maybeR str (title >>= ttNumber), bool qed]
      pure $
        if hasKeys st
          then ("KeyedTheoremBlock", [str (styleRefName st), styleKeysR st, th, xs])
          else ("TheoremBlock", [str (styleRefName st), th, xs])
    -- a path of the manuscript, by its number or declared (root ADR 0525)
    PathBlock (PathNumber n) -> pure ("PathBlock", [con "PathNumber" [nat n]])
    PathBlock (PathDeclared (PathDecl d u x st)) -> pure ("PathBlock", [con "PathDeclared" [str d, str u, str x, maybeR symbol st]])
    PathBlock (PathPainted (PathDecl d u x st) g) -> pure ("PathBlock", [con "PathPainted" [str d, str u, str x, maybeR symbol st, con "GradientFill" [symbol g]]])
    MasterBlock name -> pure ("MasterBlock", [symbol name])
    HideBlock w h -> pure ("HideBlock", [maybeR aki w, aki h])
    HidePage page x y w h -> pure ("HidePage", nat page : map (aki . AkiAbs) [x, y, w, h])
    -- a picture drawn with characters (root ADR 0602)
    TextArtBlock (TextArt ls f a q) -> pure ("TextArtBlock", [RList (map str ls), maybeR symbol f, maybeR str a, RPrim (VRat q)])
  let extras = case body of
        FigureBlock f -> (figOutline f, figPlacement f, Nothing, False)
        TableBlock t -> (Nothing, noPlacement, tableStyleName t, tableRuleRow t)
        _ -> noBlockExtras
  node c fs (Hidden sp lbl blang 0 extras)
  where
    item (ListItem n bs) = (\b -> con "ListItem" [maybeR nat n, b]) <$> encodeBlocks bs
    {- the span of a line is not a field, as those of the blocks: a line
    that came in carries it, one a function made has none (docs/adr/0218) -}
    codeLine (CodeLine t n m hl cs lsp) =
      let fs = [str t, maybeR nat n, maybeR diffMark m, bool hl, RList (map nat cs)]
       in maybe (pure (con "CodeLine" fs)) (\s -> node "CodeLine" fs (Hidden s Nothing Nothing 0 noBlockExtras)) lsp
    diffMark = \case
      DiffAdded -> con "Added" []
      DiffRemoved -> con "Removed" []
      DiffContext -> con "Unchanged" []
    wrapR = \case
      WrapStart -> con "WrapStart" []
      WrapEnd -> con "WrapEnd" []
    figureSourceR = \case
      FigureFile path -> con "FigureFile" [str path]
      FigureTikz tikzBody opts -> con "FigureTikz" [RList (map locatedTextR tikzBody), maybeR locatedTextR opts]
    channel = \case
      TocOutput d -> con "TocOutput" [nat d]
      IndexOutput -> con "IndexOutput" []
      BibliographyOutput -> con "BibliographyOutput" []
      CustomOutput n st -> con "CustomOutput" [str n, maybeR str st]
    breakKind = \case
      BreakPage -> "BreakPage"
      BreakRecto -> "BreakRecto"
      BreakVerso -> "BreakVerso"
      BreakColumn -> "BreakColumn"
    pageControl = \case
      NoBreak -> con "NoBreak" []
      NoBreakLines n -> con "NoBreakLines" [nat n]
      NeedLines n -> con "NeedLines" [nat n]
      AdjustLines n -> con "AdjustLines" [int n]
      ColumnSwitch name -> con "ColumnSwitch" [maybeR str name]

-- | A line of a picture of TikZ or its options.
locatedTextR :: LocatedText -> Result
locatedTextR (LocatedText (SrcSpan (FileId f) s e) t) = con "LocatedText" [con "Span" [nat f, nat s, nat e], str t]

-- | The fields of a displayed formula, a block or in a paragraph.
mathBlockR :: MathBlockBody -> Enc [Result]
mathBlockR (MathBlockBody src env rows) = (\rs -> [str src, str env, RList rs]) <$> mapM mathRowR rows
  where
    mathRowR (MathRow s src' cells num tag rowLbl) =
      node "MathRow" [str src', RList (map mathExprR cells), bool num, maybeR str tag, maybeR str rowLbl] (Hidden s Nothing Nothing 0 (Nothing, noPlacement, Nothing, False))

mathExprR :: MathExpr -> Result
mathExprR = \case
  MathAtom t -> con "MathAtom" [str t]
  MathSeq xs -> con "MathSeq" [RList (map mathExprR xs)]
  MathOp op args -> con "MathOp" [str op, RList (map mathExprR args)]
  MathScript base sub sup -> con "MathScript" [mathExprR base, maybeR mathExprR sub, maybeR mathExprR sup]
  MathMatrix env rows -> con "MathMatrix" [str env, RList (map (RList . map mathExprR) rows)]

{- | The class of a unit in .emet (root ADR 0602).
| The side of a quotation mark [q] placed in .emet (root ADR 0631).
-}
quoteSideR :: QuoteSide -> Result
quoteSideR = \case
  QuoteOpening -> con "QuoteOpening" []
  QuoteClosing -> con "QuoteClosing" []

quoteSideD :: Result -> Dec QuoteSide
quoteSideD = \case
  RCon "QuoteOpening" [] -> pure QuoteOpening
  RCon "QuoteClosing" [] -> pure QuoteClosing
  r -> bad ("引用符の側ではない値です: " <> shown r)

unitClassR :: UnitClass -> Result
unitClassR = \case
  UnitIdeograph -> con "UnitIdeograph" []
  UnitWestern -> con "UnitWestern" []

-- | The orientation of a unit in vertical text in .emet (root ADR 0602).
unitVerticalR :: UnitVertical -> Result
unitVerticalR = \case
  UnitSideways -> con "UnitSideways" []
  UnitUpright -> con "UnitUpright" []

-- * Decoding

unitClassD :: Result -> Dec UnitClass
unitClassD = \case
  RCon "UnitIdeograph" [] -> pure UnitIdeograph
  RCon "UnitWestern" [] -> pure UnitWestern
  r -> bad ("一塊のインラインの種類ではない値です: " <> shown r)

unitVerticalD :: Result -> Dec UnitVertical
unitVerticalD = \case
  RCon "UnitSideways" [] -> pure UnitSideways
  RCon "UnitUpright" [] -> pure UnitUpright
  r -> bad ("一塊のインラインの向きではない値です: " <> shown r)

-- | Why a value is no IR; the types of .emet keep it from happening, but for the ranges of integers.
type Dec = Either Text

{- | What a value is read back for: the output of a command, whose new
nodes take the span of the call, or that of a filter, whose new nodes
take the top of the file and their construction position, the place of
the constructor, or the one given for a node without it (root ADR 0609).
-}
data Mode = ForCall | ForFilter !SrcSpan

data Ctx = Ctx !Carried !SrcSpan !Mode

{- | The fields of a node of n fields, and what it carries: its own when it
came in, a new one at the span of new nodes otherwise; a range given with
@at@ is its range (root ADR 0609).
-}
fieldsOf :: Ctx -> Int -> [Result] -> ([Result], Hidden)
fieldsOf (Ctx carried sp mode) n fs =
  let (own, index, made, given) = trailing n fs
      fresh = case mode of
        ForCall -> sp
        ForFilter c -> sp {spanMade = Placeless (fromMaybe c made)}
      Hidden hsp lbl lang num extra = case index of
        Just i | Just h <- Seq.lookup (fromIntegral i) (cHidden carried) -> h
        _ -> Hidden fresh Nothing Nothing 0 noBlockExtras
   in (own, Hidden (fromMaybe hsp given) lbl lang num extra)

bad :: Text -> Dec a
bad = Left

listD :: (Result -> Dec a) -> Result -> Dec [a]
listD f = \case
  RList xs -> mapM f xs
  r -> bad ("リストではない値です: " <> shown r)

maybeD :: (Result -> Dec a) -> Result -> Dec (Maybe a)
maybeD f = \case
  RCon "Nothing" [] -> pure Nothing
  RCon "Just" [x] -> Just <$> f x
  r -> bad ("Maybe ではない値です: " <> shown r)

strD :: Result -> Dec Text
strD = \case
  RPrim (VString t) -> pure t
  r -> bad ("文字列ではない値です: " <> shown r)

symbolD :: Result -> Dec Text
symbolD (RPrim (VSymbol name)) = pure name
symbolD legacy = strD legacy

kentenD :: Result -> Dec Text
kentenD (RCon tag []) | Just shape <- kentenConstructor tag = pure (kentenShapeWire shape)
kentenD legacy = strD legacy

boolD :: Result -> Dec Bool
boolD = \case
  RPrim (VBool b) -> pure b
  r -> bad ("真偽値ではない値です: " <> shown r)

-- | An integer of the CDDL @int64@ (golem-doc ADR 0006).
intD :: Result -> Dec Integer
intD = \case
  RPrim v
    | Just (_, q) <- numberOf v,
      q == fromInteger (round q) ->
        let n = round q
         in if inInt64 n then pure n else bad ("整数が範囲の外です: " <> T.pack (show n))
  r -> bad ("整数ではない値です: " <> shown r)

natD :: Result -> Dec Natural
natD r = intD r >>= \n -> if n < 0 then bad ("負の数です: " <> T.pack (show n)) else pure (fromInteger n)

smallD :: Result -> Dec Int
smallD r = fromInteger <$> intD r

ratD :: Result -> Dec Rational
ratD = \case
  RPrim v | Just (_, q) <- numberOf v -> pure q
  r -> bad ("数ではない値です: " <> shown r)

shown :: Result -> Text
shown = \case
  RCon c _ -> c
  RList _ -> "リスト"
  RTuple _ -> "組"
  RChar _ -> "文字"
  RPrim _ -> "値"
  RFun -> "関数"

{- | The inlines of a value of @Inlines@: the carried of what came in, and
the span of the nodes a function made.
-}
decodeInlines :: Carried -> SrcSpan -> Result -> Dec [Inline]
decodeInlines carried sp = listD (inlineD (Ctx carried sp ForCall))

inlinesD :: Ctx -> Result -> Dec [Inline]
inlinesD cx = listD (inlineD cx)

inlineD :: Ctx -> Result -> Dec Inline
inlineD cx = \case
  RCon c fs -> case c of
    "Text" -> one1 $ \s t -> do
      written <- strD t
      pure $ case trailingIndex 1 fs of
        Just i | Just x@(Boxed _ _ ys) <- Map.lookup i (cBoxes carried), boxedText ys == written -> x
        _ -> Text s written
    "Ruby" -> one1 $ \s a -> Ruby s () <$> annotation a
    "Kenten" -> one2 $ \s sh xs -> Kenten s <$> maybeD kentenD sh <*> inlinesD cx xs
    "Color" -> one2 $ \s n xs -> Color s <$> symbolD n <*> inlinesD cx xs
    "CharStyle" -> one2 $ \s n xs -> CharStyle s <$> symbolD n <*> inlinesD cx xs
    "Tcy" -> one1 $ \s t ->
      Tcy s
        <$> ( case t of
                RCon "TcyLiteral" [literal] -> TcyLiteral <$> strD literal
                RCon "TcyNumber" [q] -> TcyNumber <$> ratD q
                other -> bad ("縦中横の中身ではない値です: " <> shown other)
            )
    "Warichu" -> one1 $ \s t -> Warichu s <$> strD t
    "Upright" -> one1 $ \s t -> Upright s <$> strD t
    "Number" -> one2 $ \s n st -> do
      q <- ratD n
      style <- maybeD numberStyle st
      if style == Just StyleTcy then bad "明示した縦中横は TcyNumber で表します" else pure (Number s q style)
    "Ref" -> one2 $ \s k l -> Ref s <$> refKind k <*> strD l
    "Deferred" -> one1 $ \s d -> Deferred s <$> deferred d
    "Note" -> withNumber (Just PendingFootnote) Note
    "Sidenote" -> withNumber Nothing Sidenote
    "Endnote" -> withNumber (Just PendingEndnote) Endnote
    "IndexMark" -> one 3 $ \s -> \case
      [ts, rs, k] -> (\a b k' -> IndexMark s (IndexEntry a b k')) <$> listD (inlinesD cx) ts <*> listD strD rs <*> indexKindD k
      _ -> arity
    "Cite" -> one1 $ \s items -> Cite s <$> listD citeItemD items
    "ProofComment" -> one1 $ \s t -> ProofComment s <$> strD t
    "LineBreak" -> one 0 $ \s _ -> pure (LineBreak s)
    "JoinLeft" -> one 0 $ \s _ -> pure (JoinLeft s)
    "JoinUp" -> one 0 $ \s _ -> pure (JoinUp s)
    "Aki" -> one1 $ \s a -> Aki s <$> akiD a
    "Kern" -> one1 $ \s q -> Kern s <$> ratD q
    "VariationGlyph" -> one2 $ \s base selector -> VariationGlyph s <$> scalarD base <*> scalarD selector <*> pure (glyphFallback 2)
    "DirectCid" -> one 4 $ \s -> \case
      [rawNumber, rawRole, rawCollection, rawFallback] -> do
        number <- natD rawNumber
        when (number < 1 || number > 65535) (bad "CID は 1 から 65535 の範囲です")
        role <- symbolD rawRole
        collection <- strD rawCollection
        fallback <- strD rawFallback
        let at i = fromMaybe s (numberedSpan 4 i)
        pure (DirectCid s (at 0, fromIntegral number) (at 1, role) (at 2, collection) fallback)
      _ -> arity
    "OpenTypeFeatures" -> one2 $ \s rawFeatures rawBody -> do
      features <- listD strD rawFeatures
      body <- inlinesD cx rawBody
      pure (OpenTypeFeatures s (zipWith (\i feature -> (fromMaybe s (numberedSpan 2 i), feature)) [0 ..] features) (glyphFallback 2) body)
    "FontAxes" -> one 3 $ \s -> \case
      [rawName, rawAxes, rawBody] -> do
        name <- maybeD strD rawName
        axes <- listD fontAxisD rawAxes
        body <- inlinesD cx rawBody
        let at i = fromMaybe s (numberedSpan 3 i)
        pure (FontAxes s ((at 0,) <$> name) (zipWith (\i (tag, q) -> (at i, tag, q)) [1 ..] axes) body)
      _ -> arity
    "Outlined" -> one1 $ \s body -> Outlined s <$> inlinesD cx body
    "Unit" -> one 5 $ \s -> \case
      [f, k, v, a, t] -> InlineUnit s <$> (UnitAttrs <$> maybeD symbolD f <*> unitClassD k <*> unitVerticalD v <*> maybeD strD a) <*> strD t
      _ -> arity
    "FontFallback" -> one2 $ \s rawRoles rawBody -> do
      let pair = \case
            RCon "FontFallbackRole" [target, role] -> (,) <$> strD target <*> symbolD role
            _ -> Left "FontFallbackRole の値が不正です"
      roles <- listD pair rawRoles
      body <- inlinesD cx rawBody
      pure (FontFallback s (zipWith (\i (target, role) -> (target, fromMaybe s (numberedSpan 2 i), role)) [0 ..] roles) body)
    "ChannelItem" -> one 4 $ \s -> \case
      [ch, k, r, xs] -> (\a b d e -> ChannelItem s (ChannelItemData a b d e)) <$> strD ch <*> maybeD strD k <*> maybeD strD r <*> inlinesD cx xs
      _ -> arity
    "Link" -> one2 $ \s u xs -> Link s <$> strD u <*> inlinesD cx xs
    "Lang" -> one2 $ \s l xs -> Lang s <$> strD l <*> inlinesD cx xs
    "Fill" -> one 0 $ \s _ -> pure (Fill s)
    "QuoteMark" -> one2 $ \s q t -> QuoteMark s <$> quoteSideD q <*> strD t
    "HideInline" -> one1 $ \s w -> HideInline s <$> akiD w
    "Distribute" -> one2 $ \s w xs -> Distribute s <$> akiD w <*> inlinesD cx xs
    "MathInline" -> one2 $ \s src expr -> MathInline s <$> strD src <*> mathExprD expr
    "DisplayMath" -> one 4 $ \s -> \case
      [lbl, src, env, rs] -> DisplayMath s <$> maybeD strD lbl <*> mathBlockD cx src env rs
      _ -> arity
    "TikzInline" -> one 3 $ \s -> \case
      [alt, tikzBody, opts] -> TikzInline s <$> strD alt <*> listD locatedTextD tikzBody <*> maybeD locatedTextD opts
      _ -> arity
    _ -> bad ("インラインではない値です: " <> c)
    where
      arity = bad ("欄の数が合いません: " <> c)
      glyphFallback arityCount = do
        index <- trailingIndex arityCount fs
        Map.lookup index (cGlyphFallbacks carried)
      numberedSpan arityCount i = do
        index <- trailingIndex arityCount fs
        spans <- Map.lookup index (cFontArgumentSpans carried)
        case drop i spans of
          at : _ -> Just at
          [] -> Nothing
      one n k =
        let (xs, Hidden s _ _ _ _) = fieldsOf cx n fs
         in if length xs == n then k s xs else arity
      one1 k = one 1 $ \s -> \case
        [a] -> k s a
        _ -> arity
      one2 k = one 2 $ \s -> \case
        [a, b] -> k s a b
        _ -> arity
      withNumber pending mk =
        let (xs, Hidden s lbl _ num _) = fieldsOf cx 1 fs
            decodedBody body
              | cCheckingBundled carried,
                RList [] : _ <- fs,
                Just index <- trailingIndex 1 fs,
                Just kind <- pending,
                Map.lookup index (cPendingNotes carried) == Just kind =
                  pure [Block s Nothing Nothing (Paragraph Nothing [])]
              | otherwise = listD (blockD cx) body
         in case xs of
              [body] -> mk s num lbl <$> decodedBody body
              _ -> arity
  r -> bad ("インラインではない値です: " <> shown r)
  where
    Ctx carried _ _ = cx
    scalarD value =
      strD value >>= \t -> case T.uncons t of
        Just (ch, rest) | T.null rest -> pure ch
        _ -> bad "Unicode スカラー値が一つ必要です"
    fontAxisD = \case
      RCon "FontAxis" [tag, val] -> (,) <$> strD tag <*> ratD val
      other -> bad ("フォントの軸ではない値です: " <> shown other)
    annotation = \case
      RCon "RubyAnnotation" (base : reading : other : rest) | length rest <= 1 -> do
        bs <- inlinesD cx base
        nr <- maybe (bad "ルビの親文字にルビがあります") pure (traverse noRuby bs)
        r <- strD reading
        o <- maybeD strD other
        let opts = case rest of
              [RPrim (VNat j)] | Just formatting <- Seq.lookup (fromIntegral j) (cRubyFormatting carried) -> formatting
              _ -> defaultRubyOptions
        pure (RubyAnnotation nr r o opts)
      r -> bad ("ルビの注記ではない値です: " <> shown r)
    numberStyle = \case
      RCon "Kanji" [] -> pure StyleKanji
      RCon "KanjiDigits" [] -> pure StyleKanjiDigits
      RCon "TateChuYoko" [] -> pure StyleTcy
      r -> bad ("数の書き方ではない値です: " <> shown r)
    refKind = \case
      RCon "RefNumber" [] -> pure RefNumber
      RCon "RefTitle" [] -> pure RefTitle
      RCon "RefPage" [] -> pure RefPage
      RCon "RefNumberFull" [] -> pure RefNumberFull
      RCon "RefNumberBare" [] -> pure RefNumberBare
      r -> bad ("参照の種類ではない値です: " <> shown r)
    deferred = \case
      RCon "Opaque" [RPrim (VNat j)] | Just e <- Seq.lookup (fromIntegral j) (cDeferred carried) -> pure e
      r -> bad ("遅延した値ではない値です: " <> shown r)
    indexKindD = \case
      RCon "IndexPoint" [] -> pure IndexPoint
      RCon "IndexRangeBegin" [] -> pure IndexRangeBegin
      RCon "IndexRangeEnd" [] -> pure IndexRangeEnd
      RCon "IndexSee" [k, ts] -> IndexSee <$> seeKindD k <*> listD strD ts
      r -> bad ("索引の印の種類ではない値です: " <> shown r)
    seeKindD = \case
      RCon "SeeAuto" [] -> pure SeeAuto
      RCon "SeeOnly" [] -> pure SeeOnly
      RCon "SeeAlso" [] -> pure SeeAlso
      r -> bad ("参照の種類ではない値です: " <> shown r)
    citeItemD = \case
      RCon "CiteItem" [k, l, p, q] -> CiteItem <$> strD k <*> maybeD locatorD l <*> inlinesD cx p <*> inlinesD cx q
      RCon "CiteYearItem" [k, l, p, q] -> CiteYearItem <$> strD k <*> maybeD locatorD l <*> inlinesD cx p <*> inlinesD cx q
      r -> bad ("引用の項目ではない値です: " <> shown r)
    locatorD = \case
      RCon "Locator" [l, v] -> Locator <$> (strD l >>= \t -> maybe (bad ("位置の種類ではない値です: " <> t)) pure (locatorLabelNamed t)) <*> locatorValueD v
      r -> bad ("引用の位置ではない値です: " <> shown r)
    locatorValueD = \case
      RCon "LocNumber" [n] -> LocNumber . toInteger <$> natD n
      RCon "LocRange" [a, b] -> (\x y -> LocRange (toInteger x) (toInteger y)) <$> natD a <*> natD b
      RCon "LocText" [t] -> LocText <$> strD t
      r -> bad ("引用の位置の値ではない値です: " <> shown r)

akiD :: Result -> Dec AkiAmount
akiD = \case
  RCon "Zw" [q] -> AkiZw <$> ratD q
  RCon "Sp" [n] -> akiAbsolute . toInteger <$> natD n
  r -> bad ("アキの量ではない値です: " <> shown r)

aki :: AkiAmount -> Result
aki = \case
  AkiZw q -> con "Zw" [RPrim (VRat q)]
  a@(AkiAbs _) -> con "Sp" [nat (fromMaybe 0 (akiAbsoluteSp a))]

-- | The blocks of a value of @Blocks@, as 'decodeInlines'.
decodeBlocks :: Carried -> SrcSpan -> Result -> Dec [Block]
decodeBlocks carried sp = listD (blockD (Ctx carried sp ForCall))

{- | The blocks a filter returns (root ADR 0609): a node it made has the top
of the file given and its construction position, the place of its
constructor, or the one given for a node without it.
-}
decodeFilterBlocks :: Carried -> SrcSpan -> SrcSpan -> Result -> Dec [Block]
decodeFilterBlocks carried top made = listD (blockD (Ctx carried top (ForFilter made)))

blockD :: Ctx -> Result -> Dec Block
blockD cx = \case
  RCon c fs -> case c of
    "Paragraph" -> one 2 $ \case
      [st, xs] -> Paragraph <$> maybeD (fmap styleNamed . symbolD) st <*> inls xs
      _ -> arity
    "KeyedParagraph" -> one 3 $ \case
      [n, ks, xs] -> Paragraph . Just <$> keyedD n ks <*> inls xs
      _ -> arity
    "KeyedTableBlock" -> one 2 $ \case
      [t, ks] -> do
        table <- tableD t
        case tableStyle table of
          Just r -> (\r' -> TableBlock table {tableStyle = Just r'}) <$> keyedD (str (styleRefName r)) ks
          Nothing -> bad "キーを持つ表の段落スタイルがありません"
      _ -> arity
    "Heading" -> one 3 $ \case
      [lv, attrs, xs] -> Heading <$> smallD lv <*> headingAttrs attrs <*> inls xs
      _ -> arity
    "BulletList" -> one1 (fmap BulletList . listD item)
    "OrderedList" -> one1 (fmap OrderedList . listD item)
    "DefList" -> one1 (fmap DefList . listD group)
    "TableBlock" -> case fs of
      RCon "$tableMaterial" [RPrim (VNat index)] : _
        | Ctx carried _ _ <- cx,
          cBundled carried,
          index <= fromIntegral (maxBound :: Int),
          Just table <- Seq.lookup (fromIntegral index) (cTables carried) ->
            let (fields, Hidden source label lang _ _) = fieldsOf cx 1 fs
                view = if cCheckingBundled carried then Table [] [] Nothing False Nothing [] [] Nothing False else table
             in case fields of
                  [_] -> pure (Block source label lang (TableBlock view))
                  _ -> arity
      _ -> one1 (fmap TableBlock . tableD)
    "CodeBlock" -> one1 (fmap CodeBlock . codeD)
    "FigureBlock" -> one1 (fmap FigureBlock . figure)
    "ChannelOutput" -> one1 (fmap ChannelOutput . channel)
    "ForcedBreak" -> one1 (fmap ForcedBreak . breakKind)
    "PageControl" -> one1 (fmap PageControl . pageControl)
    "BlankLines" -> one1 $ \n -> BlankLines . fromInteger <$> (intD n >>= \m -> if m < 0 then bad "負の数です" else pure m)
    "Separator" -> one1 (fmap Separator . symbolD)
    "FrameBlock" -> one 2 $ \case
      [name, bs] -> FrameBlock <$> symbolD name <*> blocks bs
      _ -> arity
    "QuoteBlock" -> one1 (fmap QuoteBlock . blocks)
    "TocBlock" -> one 2 $ \case
      [d, bs] -> TocBlock <$> smallD d <*> (blocks bs >>= maybe (bad "目次の本体が空です") pure . NE.nonEmpty)
      _ -> arity
    "MathBlock" -> one 3 $ \case
      [src, env, rs] -> MathBlock <$> mathBlockD cx src env rs
      _ -> arity
    "TheoremBlock" -> one 3 $ \case
      [st, th, is] -> (TheoremBlock . styleNamed <$> strD st) <*> theoremHeadD th <*> inls is
      _ -> arity
    "KeyedTheoremBlock" -> one 4 $ \case
      [st, ks, th, is] -> TheoremBlock <$> keyedD st ks <*> theoremHeadD th <*> inls is
      _ -> arity
    "PathBlock" -> one1 $ \case
      RCon "PathNumber" [n] -> PathBlock . PathNumber . fromInteger <$> (intD n >>= \m -> if m < 1 then bad "パスの番号は 1 以上です" else pure m)
      RCon "PathDeclared" [d, u, x, st] -> PathBlock . PathDeclared <$> (PathDecl <$> strD d <*> strD u <*> strD x <*> maybeD symbolD st)
      RCon "PathPainted" [d, u, x, st, RCon "GradientFill" [g]] -> PathBlock <$> (PathPainted <$> (PathDecl <$> strD d <*> strD u <*> strD x <*> maybeD symbolD st) <*> symbolD g)
      r -> bad ("パスではない値です: " <> shown r)
    "MasterBlock" -> one1 (fmap MasterBlock . symbolD)
    "TextArtBlock" -> one 4 $ \case
      [ls, f, a, q] -> TextArtBlock <$> (TextArt <$> listD strD ls <*> maybeD symbolD f <*> maybeD strD a <*> ratD q)
      _ -> arity
    "HideBlock" -> one 2 $ \case
      [w, h] -> HideBlock <$> maybeD akiD w <*> akiD h
      _ -> arity
    "HidePage" -> one 5 $ \case
      [p, x, y, w, h] -> do
        page <- natD p
        if page <= fromIntegral (maxBound :: Int)
          then HidePage (fromIntegral page) <$> absolute x <*> absolute y <*> absolute w <*> absolute h
          else bad "黒塗りのページ番号が範囲外です"
      _ -> arity
    _ -> bad ("ブロックではない値です: " <> c)
    where
      absolute v =
        akiD v >>= \case
          AkiAbs n -> pure n
          _ -> bad "黒塗りの位置は絶対寸法で指定します"
      arity = bad ("欄の数が合いません: " <> c)
      one n k =
        let (xs, Hidden s lbl blang _ extras) = fieldsOf cx n fs
         in if length xs == n then Block s lbl blang . withBlockExtras extras <$> k xs else arity
      withBlockExtras (outline, placement, tableStyleN, ruleRow) = \case
        FigureBlock f -> FigureBlock f {figOutline = outline, figPlacement = placement}
        TableBlock t -> TableBlock t {tableStyleName = tableStyleN, tableRuleRow = ruleRow}
        other -> other
      one1 k = one 1 $ \case
        [a] -> k a
        _ -> arity
  r -> bad ("ブロックではない値です: " <> shown r)
  where
    inls = inlinesD cx
    blocks = listD (blockD cx)
    -- a paragraph style and its keys, each key once (root ADR 0467)
    keyedD n ks = do
      name <- symbolD n
      pairs <- listD keyD ks
      let names = map fst pairs
      if length names /= Map.size (Map.fromList pairs)
        then bad ("段落スタイルのキーを二度書いています: " <> name)
        else pure (StyleRef name (Map.fromList pairs))
    keyD = \case
      RCon "StyleKey" [k, v] -> (,) <$> strD k <*> valueD v
      r -> bad ("段落スタイルのキーではない値です: " <> shown r)
    valueD = \case
      RCon "StyleWord" [w] -> StyleWord <$> strD w
      RCon "StyleString" [t] -> StyleString <$> strD t
      r -> bad ("段落スタイルのキーの値ではない値です: " <> shown r)
    headingAttrs = \case
      RCon "HeadingAttrs" [t, n, nonum, notoc] -> HeadingAttrs <$> maybeD inls t <*> maybeD natD n <*> boolD nonum <*> boolD notoc
      r -> bad ("見出しの属性ではない値です: " <> shown r)
    item = \case
      RCon "ListItem" [n, bs] -> ListItem <$> maybeD natD n <*> blocks bs
      r -> bad ("リストの項目ではない値です: " <> shown r)
    group = \case
      RCon "DefGroup" [ts, ds] -> DefGroup <$> listD inls ts <*> listD blocks ds
      r -> bad ("定義の組ではない値です: " <> shown r)
    alignment = \case
      RCon "AlignDefault" [] -> pure AlignDefault
      RCon "AlignLeft" [] -> pure AlignLeft
      RCon "AlignCenter" [] -> pure AlignCenter
      RCon "AlignRight" [] -> pure AlignRight
      r -> bad ("揃えではない値です: " <> shown r)
    tableD = \case
      RCon "Table" [al, ws, cap, nonum, st, h, rows] -> Table <$> listD alignment al <*> listD columnWidthD ws <*> maybeD inls cap <*> boolD nonum <*> maybeD (fmap styleNamed . symbolD) st <*> listD inls h <*> listD (listD inls) rows <*> pure Nothing <*> pure False
      r -> bad ("表ではない値です: " <> shown r)
    columnWidthD = \case
      RCon "ColumnAuto" [] -> pure ColumnAuto
      RCon "ColumnZw" [q] -> ColumnZw <$> ratD q
      RCon "ColumnAbs" [n] -> columnAbsolute . toInteger <$> natD n
      RCon "ColumnPercent" [q] -> ColumnPercent <$> ratD q
      r -> bad ("列の幅ではない値です: " <> shown r)
    codeD = \case
      RCon "Code" [lang, nums, file, cap, diff, ls, nonum] -> Code <$> maybeD strD lang <*> maybeD boolD nums <*> maybeD strD file <*> maybeD inls cap <*> boolD diff <*> listD codeLine ls <*> boolD nonum
      r -> bad ("コードではない値です: " <> shown r)
    codeLine = \case
      RCon "CodeLine" fs@(t : n : m : hl : cs : rest) | length rest <= 1 -> CodeLine <$> strD t <*> maybeD natD n <*> maybeD diffMark m <*> boolD hl <*> listD smallD cs <*> pure (carriedSpan fs)
      r -> bad ("コードの行ではない値です: " <> shown r)
    -- the span a line carries when it came in (docs/adr/0218)
    carriedSpan fs =
      let Ctx carried _ _ = cx
       in case trailingIndex 5 fs of
            Just i | Just (Hidden s _ _ _ _) <- Seq.lookup (fromIntegral i) (cHidden carried) -> Just s
            _ -> Nothing
    diffMark = \case
      RCon "Added" [] -> pure DiffAdded
      RCon "Removed" [] -> pure DiffRemoved
      RCon "Unchanged" [] -> pure DiffContext
      r -> bad ("差分の印ではない値です: " <> shown r)
    figure = \case
      RCon "Figure" [src, web, alt, wrap, width, cap, page, rot, nonum] -> Figure <$> figureSourceD src <*> maybeD strD web <*> strD alt <*> maybeD wrapD wrap <*> maybeD strD width <*> blocks cap <*> maybeD natD page <*> boolD rot <*> boolD nonum <*> pure Nothing <*> pure noPlacement
      r -> bad ("図版ではない値です: " <> shown r)
    figureSourceD = \case
      RCon "FigureFile" [path] -> FigureFile <$> strD path
      RCon "FigureTikz" [body, opts] -> FigureTikz <$> listD locatedTextD body <*> maybeD locatedTextD opts
      r -> bad ("図版の取得元ではない値です: " <> shown r)
    wrapD = \case
      RCon "WrapStart" [] -> pure WrapStart
      RCon "WrapEnd" [] -> pure WrapEnd
      r -> bad ("回り込みではない値です: " <> shown r)
    channel = \case
      RCon "TocOutput" [d] -> TocOutput <$> smallD d
      RCon "IndexOutput" [] -> pure IndexOutput
      RCon "BibliographyOutput" [] -> pure BibliographyOutput
      RCon "CustomOutput" [n, st] -> CustomOutput <$> strD n <*> maybeD strD st
      r -> bad ("一覧の出力ではない値です: " <> shown r)
    breakKind = \case
      RCon "BreakPage" [] -> pure BreakPage
      RCon "BreakRecto" [] -> pure BreakRecto
      RCon "BreakVerso" [] -> pure BreakVerso
      RCon "BreakColumn" [] -> pure BreakColumn
      r -> bad ("改ページの種類ではない値です: " <> shown r)
    pageControl = \case
      RCon "NoBreak" [] -> pure NoBreak
      RCon "NoBreakLines" [n] -> NoBreakLines <$> natD n
      RCon "NeedLines" [n] -> NeedLines <$> smallD n
      RCon "AdjustLines" [n] -> AdjustLines <$> smallD n
      RCon "ColumnSwitch" [name] -> ColumnSwitch <$> maybeD strD name
      r -> bad ("改ページの制御ではない値です: " <> shown r)

locatedTextD :: Result -> Dec LocatedText
locatedTextD = \case
  RCon "LocatedText" [sp, t] -> LocatedText <$> spanD sp <*> strD t
  r -> bad ("位置付きの文字列ではない値です: " <> shown r)
  where
    spanD = \case
      RCon "Span" [f, s, e] -> (SrcSpan . FileId . fromIntegral <$> natD f) <*> (fromIntegral <$> natD s) <*> (fromIntegral <$> natD e)
      r -> bad ("位置ではない値です: " <> shown r)

mathBlockD :: Ctx -> Result -> Result -> Result -> Dec MathBlockBody
mathBlockD cx src env rs = do
  src' <- strD src
  env' <- strD env
  rows <- listD (mathRowD cx) rs
  if null rows
    then bad "ディスプレイ数式の行が空です"
    else pure (MathBlockBody src' env' rows)

mathRowD :: Ctx -> Result -> Dec MathRow
mathRowD cx = \case
  RCon "MathRow" fs ->
    let (xs, Hidden s _ _ _ _) = fieldsOf cx 5 fs
     in case xs of
          [src, cells, num, tag, lbl] -> do
            src' <- strD src
            cs <- listD mathExprD cells
            if null cs
              then bad "ディスプレイ数式の列が空です"
              else MathRow s src' cs <$> boolD num <*> maybeD strD tag <*> maybeD strD lbl
          _ -> bad "欄の数が合いません: MathRow"
  r -> bad ("ディスプレイ数式の行ではない値です: " <> shown r)

mathExprD :: Result -> Dec MathExpr
mathExprD = \case
  RCon "MathAtom" [a] -> MathAtom <$> strD a
  RCon "MathSeq" [ps] -> MathSeq <$> listD mathExprD ps
  RCon "MathOp" [op, args] -> MathOp <$> strD op <*> listD mathExprD args
  RCon "MathScript" [base, sub, sup] -> MathScript <$> mathExprD base <*> maybeD mathExprD sub <*> maybeD mathExprD sup
  RCon "MathMatrix" [env, rows] -> MathMatrix <$> strD env <*> listD (listD mathExprD) rows
  r -> bad ("数式の構文木ではない値です: " <> shown r)

theoremHeadD :: Result -> Dec TheoremHead
theoremHeadD = \case
  RCon "TheoremHead" [name, num, qed] -> TheoremHead . Just <$> (TheoremTitle <$> strD name <*> maybeD strD num) <*> boolD qed
  r -> bad ("定理の頭書きではない値です: " <> shown r)

{- | The layout drawing (root ADR 0579) or the PDF drawing operators (root
ADR 0580) returned by a public block function.
-}
decodeDrawing :: Result -> Dec D.DeclaredDrawing
decodeDrawing = \case
  RCon "Drawing" [w, h, alt, items] -> D.Drawing <$> ratD w <*> ratD h <*> strD alt <*> listD item items
  _ -> bad "Layout.Drawing が必要です"
  where
    item = \case
      RCon "Path" [f, s, ps] -> D.Path <$> maybeD fill f <*> maybeD stroke s <*> listD segment ps
      RCon "Group" [t, items] -> D.Group <$> transform t <*> listD item items
      -- a label (root ADR 0808)
      RCon "Label" [st, x, y, ps] -> D.Label <$> labelStyle st <*> point x y <*> listD labelPart ps
      _ -> bad "図版の描画項目が不正です"
    labelStyle = \case
      RCon "LabelStyle" [font, size, fill', at] -> D.LabelStyle <$> maybeD symbolD font <*> ratD size <*> symbolD fill' <*> anchor at
      _ -> bad "図版のラベルのスタイルが不正です"
    anchor = \case
      RCon "AnchorStart" [] -> pure D.AnchorStart
      RCon "AnchorMiddle" [] -> pure D.AnchorMiddle
      RCon "AnchorEnd" [] -> pure D.AnchorEnd
      _ -> bad "図版のラベルのそろえ方が不正です"
    labelPart = \case
      RCon "LabelText" [t] -> D.LabelText <$> strD t
      RCon "LabelMath" [t] -> (`D.LabelMath` ()) <$> strD t
      _ -> bad "図版のラベルの部分が不正です"
    fill = \case
      RCon "SolidFill" [n] -> D.SolidFill <$> symbolD n
      RCon "GradientFill" [n] -> D.GradientFill <$> symbolD n
      _ -> bad "図版の塗りが不正です"
    stroke = \case
      RCon "Stroke" [n, w] -> D.Stroke <$> symbolD n <*> ratD w
      _ -> bad "図版の線が不正です"
    segment = \case
      RCon "MoveTo" [x, y] -> D.MoveTo <$> point x y
      RCon "LineTo" [x, y] -> D.LineTo <$> point x y
      RCon "CurveTo" [ax, ay, bx, by, cx, cy] -> D.CurveTo <$> point ax ay <*> point bx by <*> point cx cy
      RCon "ClosePath" [] -> pure D.ClosePath
      _ -> bad "図版のパス要素が不正です"
    transform = \case
      RCon "Matrix" [a, b, c, d, e, f] -> D.Matrix <$> ratD a <*> ratD b <*> ratD c <*> ratD d <*> ratD e <*> ratD f
      RCon "Rotate" [a, x, y] -> D.Rotate <$> ratD a <*> ratD x <*> ratD y
      RCon "Translate" [x, y] -> D.Translate <$> ratD x <*> ratD y
      _ -> bad "図版の変換が不正です"
    point x y = (,) <$> ratD x <*> ratD y

decodePdfProgram :: Result -> Dec D.DeclaredDrawing
decodePdfProgram = \case
  RCon "Program" [w, h, alt, ops] -> D.PdfProgram <$> ratD w <*> ratD h <*> strD alt <*> listD pdfOp ops
  _ -> bad "Pdf.Program が必要です"
  where
    pdfOp = \case
      RCon "PdfMoveTo" [x, y] -> D.PdfMove <$> ratD x <*> ratD y
      RCon "PdfLineTo" [x, y] -> D.PdfLine <$> ratD x <*> ratD y
      RCon "PdfCurveTo" [x1, y1, x2, y2, x3, y3] ->
        D.PdfCurve <$> ratD x1 <*> ratD y1 <*> ratD x2 <*> ratD y2 <*> ratD x3 <*> ratD y3
      RCon "PdfClosePath" [] -> pure D.PdfClose
      RCon "Rect" [x, y, w, h] -> D.PdfRect <$> ratD x <*> ratD y <*> ratD w <*> ratD h
      RCon "PdfStroke" [] -> pure D.PdfStroke
      RCon "PdfFill" [] -> pure D.PdfFill
      RCon "FillEvenOdd" [] -> pure D.PdfFillEvenOdd
      RCon "FillStroke" [] -> pure D.PdfFillStroke
      RCon "FillStrokeEvenOdd" [] -> pure D.PdfFillStrokeEvenOdd
      RCon "EndPath" [] -> pure D.PdfEndPath
      RCon "Clip" [] -> pure D.PdfClip
      RCon "ClipEvenOdd" [] -> pure D.PdfClipEvenOdd
      RCon "SaveState" [] -> pure D.PdfSaveState
      RCon "RestoreState" [] -> pure D.PdfRestoreState
      RCon "ConcatMatrix" [a, b, c, d, e, f] ->
        D.PdfConcatMatrix <$> ratD a <*> ratD b <*> ratD c <*> ratD d <*> ratD e <*> ratD f
      RCon "LineWidth" [w] -> D.PdfLineWidth <$> ratD w
      RCon "LineCap" [c] -> D.PdfLineCap <$> smallD c
      RCon "LineJoin" [j] -> D.PdfLineJoin <$> smallD j
      RCon "MiterLimit" [m] -> D.PdfMiterLimit <$> ratD m
      RCon "Dash" [ds, off] -> D.PdfDash <$> listD ratD ds <*> ratD off
      RCon "FillColorSpace" [cs] -> D.PdfFillColorSpace <$> strD cs
      RCon "FillColor" [c] -> D.PdfFillColor <$> strD c
      RCon "StrokeColorSpace" [cs] -> D.PdfStrokeColorSpace <$> strD cs
      RCon "StrokeColor" [c] -> D.PdfStrokeColor <$> strD c
      RCon "Shading" [s] -> D.PdfShading <$> strD s
      _ -> bad "Pdf.Operator の値が不正です"

resultToEmbedValue :: Result -> EmbedValue
resultToEmbedValue = \case
  RPrim VNil -> ValUnit
  RPrim (VBool b) -> ValBool b
  RPrim (VNat n) -> ValInt (toInteger n)
  RPrim (VInt i) -> ValInt i
  RPrim (VRat r) -> ValRat r
  RPrim (VString s) -> ValString s
  RPrim (VSymbol s) -> ValSymbol s
  RPrim _ -> ValUnit
  RChar c -> ValChar c
  RCon name fields -> ValCon name (map resultToEmbedValue fields)
  RList xs -> ValList (map resultToEmbedValue xs)
  RTuple xs -> ValTuple (map resultToEmbedValue xs)
  _ -> ValUnit

embedValueToResult :: EmbedValue -> Result
embedValueToResult = \case
  ValUnit -> RPrim VNil
  ValBool b -> RPrim (VBool b)
  ValInt i -> RPrim (if i >= 0 then VNat (fromInteger i) else VInt i)
  ValRat r -> RPrim (VRat r)
  ValChar c -> RChar c
  ValString s -> RPrim (VString s)
  ValSymbol s -> RPrim (VSymbol s)
  ValTuple xs -> RTuple (map embedValueToResult xs)
  ValList xs -> RList (map embedValueToResult xs)
  ValCon name fields -> RCon name (map embedValueToResult fields)
  ValInlines _ -> RList []
  ValBlocks _ -> RList []

encodeInlinesValue :: [Inline] -> Enc EmbedValue
encodeInlinesValue = fmap (stripCarriedVal . resultToEmbedValue) . encodeInlines

encodeBlocksValue :: [Block] -> Enc EmbedValue
encodeBlocksValue = fmap (stripCarriedVal . resultToEmbedValue) . encodeBlocks

stripCarriedVal :: EmbedValue -> EmbedValue
stripCarriedVal = \case
  ValList xs -> ValList (map stripCarriedVal xs)
  ValTuple xs -> ValTuple (map stripCarriedVal xs)
  ValCon ctor fields ->
    let stripped = map stripCarriedVal fields
        trimmed =
          if isNodeCtor ctor && not (null stripped)
            then case reverse stripped of
              (ValCon "$in" _ : rest) -> reverse rest
              (ValInt _ : rest) -> reverse rest
              _ -> stripped
            else stripped
     in ValCon ctor trimmed
  other -> other
  where
    isNodeCtor c =
      c
        `elem` [ "Text",
                 "Ruby",
                 "Kenten",
                 "Color",
                 "CharStyle",
                 "Tcy",
                 "Warichu",
                 "Upright",
                 "Number",
                 "Ref",
                 "Deferred",
                 "Note",
                 "Sidenote",
                 "Endnote",
                 "IndexMark",
                 "Cite",
                 "ProofComment",
                 "LineBreak",
                 "JoinLeft",
                 "JoinUp",
                 "Aki",
                 "Kern",
                 "VariationGlyph",
                 "DirectCid",
                 "OpenTypeFeatures",
                 "FontAxes",
                 "ChannelItem",
                 "Link",
                 "Lang",
                 "Fill",
                 "HideInline",
                 "Distribute",
                 "FontFallback",
                 "Outlined",
                 "Unit",
                 "QuoteMark",
                 "MathInline",
                 "DisplayMath",
                 "TikzInline",
                 "Paragraph",
                 "KeyedParagraph",
                 "Heading",
                 "BulletList",
                 "OrderedList",
                 "DefList",
                 "TableBlock",
                 "KeyedTableBlock",
                 "CodeBlock",
                 "CodeLine",
                 "FigureBlock",
                 "FrameBlock",
                 "QuoteBlock",
                 "TocBlock",
                 "Separator",
                 "BlankLines",
                 "ChannelOutput",
                 "ForcedBreak",
                 "PageControl",
                 "PathBlock",
                 "MasterBlock",
                 "HideBlock",
                 "HidePage",
                 "TextArtBlock",
                 "MathBlock",
                 "MathRow",
                 "TheoremBlock"
               ]

decodeInlinesValue :: Carried -> SrcSpan -> EmbedValue -> Either Text [Inline]
decodeInlinesValue carried sp = decodeInlines carried sp . embedValueToResult

decodeBlocksValue :: Carried -> SrcSpan -> EmbedValue -> Either Text [Block]
decodeBlocksValue carried sp = decodeBlocks carried sp . embedValueToResult

decodeFilterBlocksValue :: Carried -> SrcSpan -> SrcSpan -> EmbedValue -> Either Text [Block]
decodeFilterBlocksValue carried docSp newSp = decodeFilterBlocks carried docSp newSp . embedValueToResult

decodeDrawingValue :: EmbedValue -> Either Text D.DeclaredDrawing
decodeDrawingValue = decodeDrawing . embedValueToResult

pushCarriedMeta :: SrcSpan -> Maybe Text -> Maybe Text -> Int -> Carried -> (Integer, Carried)
pushCarriedMeta sp lbl lng noteNum c =
  let idx = toInteger (Seq.length (cHidden c))
      c' = c {cHidden = cHidden c Seq.|> Hidden sp lbl lng noteNum noBlockExtras}
   in (idx, c')

decodePdfProgramValue :: EmbedValue -> Either Text D.DeclaredDrawing
decodePdfProgramValue = decodePdfProgram . embedValueToResult
