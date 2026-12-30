{- | Deterministic CBOR for the semantic IR (golem-doc ADR 0001).

Sum types are arrays @[tag, fields...]@; maps are never used, so no key
order is involved. Integers use the shortest form (cborg does this). The
host writes no float: a rational is tag 30 (docs/adr ADR 0101), and a
float a plugin writes in an expression is read as its exact rational.
-}
module Golem.Doc.Cbor
  ( encodeDocument,
    encodeInlines,
    decodeInlines,
    documentTerm,
    blocksTerm,
    inlinesTerm,
    termDocumentE,
    termBlocksE,
    termInlinesE,
    DecodeError (..),
    describeDecodeError,
    rationalTerm,
    spanT,
    termSpan,
  )
where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (Term (..), decodeTerm, encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Monad (when, (>=>))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BL
import Data.Functor.Identity (Identity (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, listToMaybe)
import Data.Ratio (denominator, numerator, (%))
import Data.String (IsString (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Void (Void, absurd)
import GHC.Float (float2Double)
import Golem.Doc.IR
import Golem.Doc.Made (traverseInlineSpans, withoutOrigins)
import Golem.Length (Sp (..))
import Golem.Parser.AST qualified as AST
import Golem.Syntax.Span
import Numeric.Natural (Natural)

-- ------------------------------------------------------------------ encoding

{- | The CBOR of a document as an output: without the tables of the
origins of its texts, which only a request to a plugin carries (root ADR
0609).
-}
encodeDocument :: Document -> ByteString
encodeDocument = toStrictByteString . encodeTerm . documentTerm . withoutOrigins

encodeInlines :: [Inline] -> ByteString
encodeInlines = toStrictByteString . encodeTerm . inlinesTerm . map (runIdentity . traverseInlineSpans (\s -> Identity s {spanOrigins = Nothing}))

int :: (Integral a) => a -> Term
int = TInteger . checked . toInteger

{- | An integer of the IR as it is encoded. The evaluator keeps every
integer within int64 (G02091), so one out of range is a bug of the host
(golem-doc ADR 0006): the encoding never writes a bignum.
-}
checked :: Integer -> Integer
checked n
  | inInt64 n = n
  | otherwise = error ("golem-doc: an integer out of int64 reached the encoder: " <> show n)

text :: Text -> Term
text = TString

opt :: (a -> Term) -> Maybe a -> Term
opt = maybe TNull

list :: (a -> Term) -> [a] -> Term
list f = TList . map f

tagged :: Int -> [Term] -> Term
tagged t xs = TList (int t : xs)

spanT :: SrcSpan -> Term
spanT (SrcSpan (FileId f) s e) = TList [int f, int s, int e]

-- | A segment of the table of the origins of a text (root ADR 0609): its kind, the number of its characters and its range.
segmentT :: Segment -> Term
segmentT (Segment k n sp) = TList [int (fromEnum k), int n, spanT sp]

{- | A rational as the CDDL @rational@: tag 30 of the numerator and the
denominator in lowest terms (RFC 8949, docs/adr ADR 0101), the
denominator 1 for an integral value.
-}
rationalTerm :: Rational -> Term
rationalTerm q = TTagged 30 (TList [int (numerator q), int (denominator q)])

-- | The blocks of a block command's body or output (docs/adr/0122).
blocksTerm :: [Block] -> Term
blocksTerm = list blockT

documentTerm :: Document -> Term
documentTerm (Document (FileId f) bs) = TList [int abiVersion, int f, list blockT bs]

blockT :: Block -> Term
blockT (Block sp lbl lang body) = TList [spanT sp, opt text lbl, opt text lang, bodyT body]

bodyT :: BlockBody -> Term
bodyT = \case
  Paragraph st is -> tagged 10 [opt styleRefT st, inlinesTerm is]
  Heading l a is -> tagged 1 [int l, attrsT a, inlinesTerm is]
  BulletList items -> tagged 2 [list itemT items]
  OrderedList items -> tagged 3 [list itemT items]
  DefList gs -> tagged 4 [list (\(DefGroup ts ds) -> TList [list inlinesTerm ts, list (list blockT) ds]) gs]
  -- tag 5 is retired (docs/adr/0262)
  TableBlock t -> tagged 14 [tableT t]
  CodeBlock c -> tagged 6 [codeT c]
  FigureBlock fig -> tagged 7 [figureT fig]
  ChannelOutput c -> tagged 8 [channelT c]
  ForcedBreak k -> tagged 11 [int (fromEnum k)]
  PageControl c -> tagged 12 [pageControlT c]
  BlankLines n -> tagged 13 [int n]
  Separator name -> tagged 15 [text name]
  FrameBlock name bs -> tagged 16 [text name, list blockT bs]
  -- a path of the manuscript: its number, or its declaration by a plugin or Emet (root ADR 0525)
  PathBlock (PathNumber n) -> tagged 17 [int n]
  PathBlock (PathDeclared (PathDecl d u x st)) -> tagged 17 [text d, text u, text x, opt text st]
  PathBlock (PathPainted (PathDecl d u x st) g) -> tagged 17 [text d, text u, text x, opt text st, text g]
  MasterBlock name -> tagged 18 [text name]
  QuoteBlock bs -> tagged 19 [list blockT bs]
  HideBlock w h -> tagged 22 [opt hideSizeT w, hideSizeT h]
  HidePage page x y w h -> tagged 23 (int page : map (int . unSp) [x, y, w, h])
  -- a picture drawn with characters (root ADR 0602)
  TextArtBlock (TextArt ls f a q) -> tagged 24 [list text ls, opt text f, opt text a, rationalTerm q]
  -- a table of contents set by hand (root ADR 0850)
  TocBlock depth bs -> tagged 25 [int depth, list blockT (NE.toList bs)]
  MathBlock m -> mathBlockT m
  -- a paragraph that goes on with a theorem has no word (root ADR 0783)
  TheoremBlock st (TheoremHead title qed) is -> tagged 38 [styleRefT st, TList [opt (text . ttName) title, opt text (title >>= ttNumber), TBool qed], inlinesTerm is]

hideSizeT :: AkiAmount -> Term
hideSizeT (AkiZw r) = tagged 0 [rationalTerm r]
hideSizeT (AkiAbs x) = tagged 1 [int (unSp x)]

termHideSize :: Term -> D AkiAmount
termHideSize t =
  asList t >>= \case
    [tag, value] | Right 0 <- asIntI tag -> AkiZw <$> asRational value
    [tag, value] | Right 1 <- asIntI tag -> AkiAbs . Sp <$> asInt value
    _ -> bad "黒塗りの寸法"

mathBlockT :: MathBlockBody -> Term
mathBlockT (MathBlockBody src env rows) = tagged 37 [text src, text env, list mathRowT rows]

mathRowT :: MathRow -> Term
mathRowT (MathRow s src cells num tag lbl) =
  TList [spanT s, text src, list mathExprT cells, TBool num, opt text tag, opt text lbl]

mathExprT :: MathExpr -> Term
mathExprT = \case
  MathAtom t -> TList [int (0 :: Int), text t]
  MathSeq xs -> TList [int (1 :: Int), list mathExprT xs]
  MathOp op args -> TList [int (2 :: Int), text op, list mathExprT args]
  MathScript base sub sup -> TList [int (3 :: Int), mathExprT base, opt mathExprT sub, opt mathExprT sup]
  MathMatrix env rows -> TList [int (4 :: Int), text env, list (list mathExprT) rows]

{- | A paragraph style (root ADR 0467): its name alone without keys, as
before the ADR; with keys, the name and the keys in the order of their
names, each a key and its value, a word [0, text] or a string [1, text].
-}
styleRefT :: StyleRef -> Term
styleRefT (StyleRef n ks)
  | Map.null ks = text n
  | otherwise = TList [text n, TList [TList [text k, valueT v] | (k, v) <- Map.toAscList ks]]
  where
    valueT = \case
      StyleWord w -> TList [int (0 :: Int), text w]
      StyleString t -> TList [int (1 :: Int), text t]

pageControlT :: PageControl -> Term
pageControlT = \case
  NoBreak -> TList [int (0 :: Int)]
  NoBreakLines n -> TList [int (3 :: Int), int n]
  NeedLines n -> TList [int (1 :: Int), int n]
  AdjustLines n -> TList [int (2 :: Int), int n]
  -- the set of columns from here on (root ADR 0717)
  ColumnSwitch name -> TList (int (4 :: Int) : maybe [] (pure . text) name)

{- | A table (docs/adr/0262); the name of its table style is an eighth
field, written only when it has one (root ADR 0526). Whether it has a
rule row is the host's alone and not written (root ADR 0637).
-}
tableT :: Table -> Term
tableT (Table al ws cap nn st h rows tsn _) =
  TList ([list (int . fromEnum) al, list columnWidthT ws, opt inlinesTerm cap, TBool nn, opt styleRefT st, list inlinesTerm h, list (list inlinesTerm) rows] <> maybe [] (pure . text) tsn)

-- | The width of a column: auto, zw, sp or percent (docs/adr/0262).
columnWidthT :: ColumnWidth -> Term
columnWidthT = \case
  ColumnAuto -> TList [int (0 :: Int)]
  ColumnZw q -> TList [int (1 :: Int), rationalTerm q]
  ColumnAbs x -> TList [int (2 :: Int), int (unSp x)]
  ColumnPercent q -> TList [int (3 :: Int), rationalTerm q]

codeT :: Code -> Term
codeT (Code lang _ nums file cap diff ls nn) =
  TList [opt text lang, opt TBool nums, opt text file, opt inlinesTerm cap, TBool diff, list lineT ls, TBool nn]
  where
    lineT (CodeLine t n d h cs lsp) = TList [text t, opt int n, opt (int . fromEnum) d, TBool h, list int cs, opt spanT lsp]

attrsT :: HeadingAttrs -> Term
attrsT (HeadingAttrs tt n nn nt) = TList [opt inlinesTerm tt, opt int n, TBool nn, TBool nt]

itemT :: ListItem -> Term
itemT (ListItem n bs) = TList [opt int n, list blockT bs]

figureT :: Figure -> Term
figureT (Figure src web alt wr w cap pg rot nn ol pl)
  | pl == noPlacement = TList (common <> [opt text ol])
  | otherwise = TList (common <> [opt text ol, placementT pl])
  where
    common = [figureSourceT src, opt text web, text alt, opt (int . fromEnum) wr, opt text w, list blockT cap, opt int pg, TBool rot, TBool nn]

figureSourceT :: FigureSource -> Term
figureSourceT = \case
  FigureFile path -> text path
  FigureTikz body opts -> tikzSourceT body opts

-- | The source of a picture of TikZ, the same in a figure and in the text (root ADR 0701, root ADR 0786).
tikzSourceT :: [LocatedText] -> Maybe LocatedText -> Term
tikzSourceT body opts = tagged 0 [list locatedTextT body, opt locatedTextT opts]

locatedTextT :: LocatedText -> Term
locatedTextT (LocatedText sp t) = TList [spanT sp, text t]

-- | The arguments of root ADR 0509 of a figure, written only when some is.
placementT :: FigurePlacement -> Term
placementT (FigurePlacement cpos calign cgap split spread extent preset al sb sa) =
  let base = [opt (int . fromEnum) cpos, opt (int . fromEnum) calign, opt text cgap, opt int split, TBool spread, opt (int . fromEnum) extent]
      extra =
        if isJust al || isJust sb || isJust sa
          then [opt text preset, opt (int . fromEnum) al, opt text sb, opt text sa]
          else maybe [] (pure . text) preset
   in TList (base <> extra)

channelT :: ChannelBlock -> Term
channelT = \case
  TocOutput d -> tagged 0 [int d]
  IndexOutput -> tagged 1 []
  BibliographyOutput -> tagged 2 []
  CustomOutput n st -> tagged 3 [text n, opt text st]

inlinesTerm :: [Inline] -> Term
inlinesTerm = list (inlineT (const TNull))

inlineT :: (r -> Term) -> InlineF r -> Term
inlineT rt = \case
  -- the table of the origins of a text, when it has one (root ADR 0609)
  Text s t -> tagged 0 ([spanT s, text t] <> [list segmentT segs | Just segs <- [spanOrigins s], textSegments s t == segs])
  Ruby s r a -> let _ = rt r in tagged 4 [spanT s, list (inlineT absurd) (raBase a), text (raReading a), opt text (raOtherReading a), rubyOptionsT (raOptions a)]
  Kenten s sh xs -> tagged 5 [spanT s, opt text sh, sub xs]
  Color s c xs -> tagged 6 [spanT s, text c, sub xs]
  CharStyle s c xs -> tagged 7 [spanT s, text c, sub xs]
  Tcy s t -> tagged 8 [spanT s, tcyTerm t]
  Warichu s t -> tagged 27 [spanT s, text t]
  Upright s t -> tagged 28 [spanT s, text t]
  Number _ _ (Just StyleTcy) -> error "golem-doc: explicit TCY must use TcyNumber"
  Number s n st -> tagged 9 [spanT s, rationalTerm n, opt (int . fromEnum) st]
  Ref s k l -> tagged 10 [spanT s, int (fromEnum k), text l]
  Deferred s (DeferredExpr e) -> tagged 11 [spanT s, exprT e]
  -- 12 and 13 are retired: the body is blocks (docs/adr/0263)
  -- the label after the body, only when the note has one (root ADR 0422)
  Note s n lbl bs -> tagged 23 ([spanT s, int n, list blockT bs] <> maybe [] (pure . text) lbl)
  Sidenote s n lbl bs -> tagged 24 ([spanT s, int n, list blockT bs] <> maybe [] (pure . text) lbl)
  -- an endnote (root ADR 0412)
  Endnote s n lbl bs -> tagged 26 ([spanT s, int n, list blockT bs] <> maybe [] (pure . text) lbl)
  IndexMark s (IndexEntry ts rs k) -> tagged 14 [spanT s, TList (map sub ts), list text rs, indexKindT k]
  -- 15 is retired: a citation is its items (docs/adr/0266)
  Cite s is -> tagged 25 [spanT s, list citeItemT is]
  ProofComment s t -> tagged 16 [spanT s, text t]
  LineBreak s -> tagged 17 [spanT s]
  Aki s (AkiZw r) -> tagged 18 [spanT s, TList [int (numerator r), int (denominator r)], TNull]
  Aki s (AkiAbs x) -> tagged 18 [spanT s, TNull, int (unSp x)]
  -- [fill] and [distribute] (root ADR 0491): the width of a distribute as the amount of an aki
  Fill s -> tagged 29 [spanT s]
  HideInline s w -> tagged 48 [spanT s, hideSizeT w]
  Kern s q -> tagged 31 [spanT s, rationalTerm q]
  VariationGlyph s b v fallback -> tagged 32 ([spanT s, text (T.singleton b), text (T.singleton v)] <> foldMap (pure . text) fallback)
  DirectCid s (nsp, n) role collection fallback ->
    tagged 33 [spanT s, TList [spanT nsp, int n], locatedText role, locatedText collection, text fallback]
  OpenTypeFeatures s fs fallback xs -> tagged 34 ([spanT s, list locatedText fs, sub xs] <> foldMap (pure . text) fallback)
  Outlined s xs -> tagged 39 [spanT s, sub xs]
  -- a string set as one unit (root ADR 0602)
  InlineUnit s (UnitAttrs f c v a) t -> tagged 40 [spanT s, opt text f, int (fromEnum c), int (fromEnum v), opt text a, text t]
  FontAxes s name axes xs -> tagged 35 [spanT s, opt locatedText name, list axis axes, sub xs]
  FontFallback s roles xs -> tagged 38 [spanT s, list (\(target, at, role) -> TList [text target, locatedText (at, role)]) roles, sub xs]
  Distribute s (AkiZw r) xs -> tagged 30 [spanT s, TList [int (numerator r), int (denominator r)], TNull, sub xs]
  Distribute s (AkiAbs x) xs -> tagged 30 [spanT s, TNull, int (unSp x), sub xs]
  -- the box of a regex style (root ADR 0661): its kind, its width and the tracking inside
  Boxed s (InlineBox k w t) xs -> tagged 36 [spanT s, int (fromEnum k), rationalTerm w, opt int t, sub xs]
  MathInline s src expr -> tagged 37 [spanT s, text src, mathExprT expr]
  -- a displayed formula inside a paragraph (root ADR 0783)
  DisplayMath s lbl m -> tagged 52 [spanT s, opt text lbl, mathBlockT m]
  -- a picture of TikZ in the line (root ADR 0786)
  TikzInline s alt body opts -> tagged 53 [spanT s, text alt, tikzSourceT body opts]
  ChannelItem s (ChannelItemData c k r body) -> tagged 19 [spanT s, text c, opt text k, opt text r, inlinesTerm body]
  -- a link to an external URL (docs/adr ADR 0182)
  Link s u xs -> tagged 20 [spanT s, text u, sub xs]
  -- a language span (docs/adr ADR 0187)
  Lang s l xs -> tagged 21 [spanT s, text l, sub xs]
  Resolved s k l xs -> tagged 22 [spanT s, int (fromEnum k), text l, sub xs]
  -- a quotation mark [q] placed, its side and its grapheme (root ADR 0631)
  QuoteMark s q t -> tagged 49 [spanT s, int (fromEnum q), text t]
  -- the marks of the joins of table cells (root ADR 0636)
  JoinLeft s -> tagged 50 [spanT s]
  JoinUp s -> tagged 51 [spanT s]
  where
    sub = list (inlineT rt)
    citeItemT item = TList ([text (citKey item), opt locatorT (citLocator item), sub (citPrefix item), sub (citSuffix item)] <> [text "year" | citationYearOnly item])
    locatorT (Locator l v) = TList [text (locatorLabelName l), locatorValueT v]
    locatorValueT = \case
      LocNumber n -> TList [int (0 :: Int), int n]
      LocRange a b -> TList [int (1 :: Int), int a, int b]
      LocText t -> TList [int (2 :: Int), text t]

-- | The kind of an index mark (docs/adr/0265): [0], [1], [2], or [3, see, target].
indexKindT :: IndexKind -> Term
indexKindT = \case
  IndexPoint -> TList [int (0 :: Int)]
  IndexRangeBegin -> TList [int (1 :: Int)]
  IndexRangeEnd -> TList [int (2 :: Int)]
  IndexSee k ts -> TList [int (3 :: Int), int (fromEnum k), list text ts]

rubyOptionsT :: RubyOptions -> Term
rubyOptionsT o = TList [int (fromEnum (roSide o)), int (fromEnum (roOverhangSide o)), opt rubySizeT (roSize o), opt text (roAlign o), list (opt text) (roReadingKenten o), list (opt text) (roOtherKenten o)]
  where
    rubySizeT (RubySizeAbsolute (Sp n)) = tagged 0 [int n]
    rubySizeT (RubySizeRelative r) = tagged 1 [rationalTerm r]

exprT :: AST.Located AST.Expr -> Term
exprT (AST.Located s e) = case e of
  AST.EInt i -> tagged 0 [spanT s, int i]
  AST.ENat n -> tagged 12 [spanT s, int n]
  AST.ERat q -> tagged 13 [spanT s, rationalTerm q]
  AST.EString t -> tagged 2 [spanT s, text t]
  AST.ESymbol t -> tagged 15 [spanT s, text t]
  AST.EBool b -> tagged 3 [spanT s, TBool b]
  AST.ENil -> tagged 4 [spanT s]
  AST.EArray xs -> tagged 5 [spanT s, list exprT xs]
  AST.EHash kvs -> tagged 6 [spanT s, list (\(k, v) -> TList [text k, exprT v]) kvs]
  AST.EVar ns -> tagged 7 [spanT s, list text ns]
  -- the keyword arguments with their spans (root ADR 0613, root ADR 0618)
  AST.ECall f xs kws -> tagged 8 [spanT s, text f, list exprT xs, list (\(AST.Located ks (k, v)) -> TList [spanT ks, text k, exprT v]) kws]
  AST.EUnary _ x -> tagged 9 [spanT s, exprT x]
  AST.EBinary op a b -> tagged 10 [spanT s, int (binopIndex op), exprT a, exprT b]
  -- the closed range a...b, not an operator of 10 (docs/adr ADR 0113)
  AST.ERange a b -> tagged 14 [spanT s, exprT a, exprT b]
  AST.EError -> tagged 11 [spanT s]

binops :: [AST.BinaryOp]
binops = [AST.Add, AST.Sub, AST.Mul, AST.Div, AST.Mod, AST.Pow, AST.OpEq, AST.OpNe, AST.OpLt, AST.OpLe, AST.OpGt, AST.OpGe]

binopIndex :: AST.BinaryOp -> Int
binopIndex op = length (takeWhile (/= op) binops)

-- ------------------------------------------------------------------ decoding

{- | Why a term is no IR: it does not conform to the schema, or a float a
plugin wrote in an expression has no finite value (G06100, docs/adr ADR
0101), with the value as text: NaN, Infinity or -Infinity.
-}
data DecodeError
  = SchemaError Text
  | FloatNotFinite Text
  deriving stock (Eq, Show)

instance IsString DecodeError where
  fromString = SchemaError . T.pack

describeDecodeError :: DecodeError -> Text
describeDecodeError = \case
  SchemaError t -> t
  FloatNotFinite v -> "遅延した式に有限でない浮動小数点数（" <> v <> "）があります"

type D = Either DecodeError

decodeInlines :: ByteString -> Either Text [Inline]
decodeInlines bs = first describeDecodeError (termOf bs >>= termInlinesE)

termOf :: ByteString -> D Term
termOf bs = case deserialiseFromBytes decodeTerm (BL.fromStrict bs) of
  Left e -> Left (SchemaError (T.pack (show e)))
  Right (rest, t)
    | BL.null rest -> Right t
    | otherwise -> Left "CBOR の後に余分なバイト列があります"

bad :: Text -> D a
bad what = Left (SchemaError ("スキーマに合いません: " <> what))

{- | An integer of the CDDL @int64@ (golem-doc ADR 0006); a larger one,
a bignum (tags 2 and 3) included, does not conform.
-}
asInt :: Term -> D Integer
asInt = \case
  TInt i -> Right (toInteger i)
  TInteger i
    | inInt64 i -> Right i
    | otherwise -> bad "整数が範囲の外です"
  _ -> bad "整数"

{- | An integer of a field of type 'Int'. 'asInt' has checked the range,
which is the range of 'Int', so 'fromInteger' never rounds it.
-}
asIntI :: Term -> D Int
asIntI t = fromInteger <$> asInt t

asText :: Term -> D Text
asText = \case
  TString t -> Right t
  _ -> bad "文字列"

asBool :: Term -> D Bool
asBool = \case
  TBool b -> Right b
  _ -> bad "真偽値"

asList :: Term -> D [Term]
asList = \case
  TList xs -> Right xs
  _ -> bad "配列"

asOpt :: (Term -> D a) -> Term -> D (Maybe a)
asOpt _ TNull = Right Nothing
asOpt f t = Just <$> f t

asEnum :: forall a. (Bounded a, Enum a) => Term -> D a
asEnum t = do
  i <- asIntI t
  if i >= fromEnum (minBound :: a) && i <= fromEnum (maxBound :: a) then Right (toEnum i) else bad "列挙の範囲"

{- | A float a plugin wrote in an expression, as its exact rational, a
negative zero as 0 (docs/adr ADR 0101); NaN and the infinities have none.
-}
asFloatRational :: Term -> D Rational
asFloatRational = \case
  THalf f -> exact (float2Double f)
  TFloat f -> exact (float2Double f)
  TDouble d -> exact d
  _ -> bad "浮動小数点数"
  where
    exact d
      | isNaN d = Left (FloatNotFinite "NaN")
      | isInfinite d = Left (FloatNotFinite (if d > 0 then "Infinity" else "-Infinity"))
      | otherwise = Right (toRational d)

-- | The CDDL @rational@ in lowest terms with a denominator of 1 or more.
asRational :: Term -> D Rational
asRational = \case
  TTagged 30 (TList [n, d]) -> do
    n' <- asInt n
    d' <- asInt d
    if d' < 1
      then bad "有理数"
      else if gcd n' d' /= 1 then bad "有理数が既約ではありません" else Right (n' % d')
  _ -> bad "有理数"

-- | An item of a citation (docs/adr/0266), its prefix and suffix read by @sub@.
termCiteItem :: (Term -> D [InlineF r]) -> Term -> D (CiteItem r)
termCiteItem sub t =
  asList t >>= \case
    [k, l, p, q] -> CiteItem <$> asText k <*> asOpt termLocator l <*> sub p <*> sub q
    [k, l, p, q, TString "year"] -> CiteYearItem <$> asText k <*> asOpt termLocator l <*> sub p <*> sub q
    _ -> bad "引用の項目"
  where
    termLocator x =
      asList x >>= \case
        [l, v] -> Locator <$> (asText l >>= maybe (bad "位置の種類") Right . locatorLabelNamed) <*> termLocatorValue v
        _ -> bad "引用の位置"
    termLocatorValue x =
      asList x >>= \case
        [i, n] | Right 0 <- asIntI i -> LocNumber . toInteger <$> asNatural n
        [i, a, b] | Right 1 <- asIntI i -> LocRange . toInteger <$> asNatural a <*> (toInteger <$> asNatural b)
        [i, v] | Right 2 <- asIntI i -> LocText <$> asText v
        _ -> bad "引用の位置の値"

-- | The kind of an index mark (docs/adr/0265).
termIndexKind :: Term -> D IndexKind
termIndexKind t =
  asList t >>= \case
    [i] | Right 0 <- asIntI i -> Right IndexPoint
    [i] | Right 1 <- asIntI i -> Right IndexRangeBegin
    [i] | Right 2 <- asIntI i -> Right IndexRangeEnd
    [i, k, ts] | Right 3 <- asIntI i -> IndexSee <$> asEnum k <*> (asList ts >>= traverse asText)
    _ -> bad "索引の印の種類"

-- | The CDDL @uint64@ as a natural number.
asNatural :: Term -> D Natural
asNatural t = asInt t >>= \i -> if i < 0 then bad "自然数" else Right (fromInteger i)

termSpan :: Term -> D SrcSpan
termSpan t =
  asList t >>= \case
    [f, s, e] -> do
      f' <- asIntI f
      s' <- asIntI s
      e' <- asIntI e
      if s' < 0 || e' < s' then bad "位置の範囲" else Right (SrcSpan (FileId f') s' e')
    _ -> bad "位置"

segment :: Term -> D Segment
segment t =
  asList t >>= \case
    [k, n, sp] -> Segment <$> asEnum k <*> asIntI n <*> termSpan sp
    _ -> bad "出どころの表の区間"

termDocumentE :: Term -> D Document
termDocumentE t =
  asList t >>= \case
    [v, f, bs] -> do
      v' <- asIntI v
      when (v' /= abiVersion) $
        Left (SchemaError ("ABI のバージョンが異なります: " <> T.pack (show v')))
      Document . FileId <$> asIntI f <*> (asList bs >>= traverse termBlock)
    _ -> bad "文書"

-- | The inverse of 'blocksTerm'.
termBlocksE :: Term -> D [Block]
termBlocksE t = asList t >>= traverse termBlock

termBlock :: Term -> D Block
termBlock t =
  asList t >>= \case
    [sp, lbl, lang, body] -> Block <$> termSpan sp <*> asOpt asText lbl <*> asOpt asText lang <*> termBody body
    _ -> bad "ブロック"

termBody :: Term -> D BlockBody
termBody t =
  asList t >>= \case
    (tag : fs) ->
      asIntI tag >>= \case
        10 | [st, is] <- fs -> Paragraph <$> asOpt termStyleRef st <*> termInlinesE is
        1 | [l, a, is] <- fs -> Heading <$> asIntI l <*> termAttrs a <*> termInlinesE is
        2 | [xs] <- fs -> BulletList <$> (asList xs >>= traverse termItem)
        3 | [xs] <- fs -> OrderedList <$> (asList xs >>= traverse termItem)
        4 | [gs] <- fs -> DefList <$> (asList gs >>= traverse termGroup)
        -- 5 is retired (docs/adr/0262)
        14 | [t'] <- fs -> TableBlock <$> termTable t'
        6 | [c] <- fs -> CodeBlock <$> termCode c
        7 | [fig] <- fs -> FigureBlock <$> termFigure fig
        8 | [c] <- fs -> ChannelOutput <$> termChannel c
        11 | [k] <- fs -> ForcedBreak <$> asEnum k
        12 | [c] <- fs -> PageControl <$> termPageControl c
        13 | [n] <- fs -> BlankLines . fromInteger <$> asInt n
        15 | [name] <- fs -> Separator <$> asText name
        16 | [name, bs] <- fs -> FrameBlock <$> asText name <*> (asList bs >>= traverse termBlock)
        17 | [n] <- fs -> PathBlock . PathNumber <$> asIntI n
        17 | [d, u, x, st] <- fs -> PathBlock . PathDeclared <$> (PathDecl <$> asText d <*> asText u <*> asText x <*> asOpt asText st)
        17 | [d, u, x, st, g] <- fs -> PathBlock <$> (PathPainted <$> (PathDecl <$> asText d <*> asText u <*> asText x <*> asOpt asText st) <*> asText g)
        18 | [name] <- fs -> MasterBlock <$> asText name
        19 | [bs] <- fs -> QuoteBlock <$> (asList bs >>= traverse termBlock)
        22 | [w, h] <- fs -> HideBlock <$> asOpt termHideSize w <*> termHideSize h
        23 | [page, x, y, w, h] <- fs -> HidePage <$> asIntI page <*> spValue x <*> spValue y <*> spValue w <*> spValue h
          where
            spValue = fmap Sp . asInt
        24 | [ls, f, a, q] <- fs -> TextArtBlock <$> (TextArt <$> (asList ls >>= traverse asText) <*> asOpt asText f <*> asOpt asText a <*> asRational q)
        25 | [depth, bs] <- fs -> do
          held <- asList bs >>= traverse termBlock
          maybe (bad "目次の本体") (\body -> (`TocBlock` body) <$> asIntI depth) (NE.nonEmpty held)
        37 -> MathBlock <$> termMathBlock t
        38
          | [st, hd, is] <- fs ->
              TheoremBlock <$> termStyleRef st <*> termTheoremHead hd <*> termInlinesE is
        -- 0 (paragraph without a style) and 9 (verse) are retired (docs/adr ADR 0005)
        _ -> bad "ブロックの種類"
    [] -> bad "ブロックの種類"

termMathBlock :: Term -> D MathBlockBody
termMathBlock t =
  asList t >>= \case
    [tag, src, env, rows] | Right 37 <- asIntI tag -> do
      src' <- asText src
      env' <- asText env
      rs <- asList rows >>= traverse termMathRow
      if null rs then bad "ディスプレイ数式の行" else Right (MathBlockBody src' env' rs)
    _ -> bad "ディスプレイ数式"

termMathRow :: Term -> D MathRow
termMathRow t =
  asList t >>= \case
    [sp, src, cells, num, tag, lbl] -> do
      sp' <- termSpan sp
      src' <- asText src
      cs <- asList cells >>= traverse termMathExpr
      if null cs
        then bad "ディスプレイ数式の列"
        else MathRow sp' src' cs <$> asBool num <*> asOpt asText tag <*> asOpt asText lbl
    _ -> bad "ディスプレイ数式の行"

termMathExpr :: Term -> D MathExpr
termMathExpr t =
  asList t >>= \case
    tag : rest ->
      asIntI tag >>= \case
        0 | [a] <- rest -> MathAtom <$> asText a
        1 | [ps] <- rest -> MathSeq <$> (asList ps >>= traverse termMathExpr)
        2 | [op, args] <- rest -> MathOp <$> asText op <*> (asList args >>= traverse termMathExpr)
        3 | [base, sub, sup] <- rest -> MathScript <$> termMathExpr base <*> asOpt termMathExpr sub <*> asOpt termMathExpr sup
        4 | [env, rows] <- rest -> MathMatrix <$> asText env <*> (asList rows >>= traverse (asList >=> traverse termMathExpr))
        _ -> bad "数式の構文木"
    [] -> bad "数式の構文木"

termTheoremHead :: Term -> D TheoremHead
termTheoremHead t =
  asList t >>= \case
    [TNull, TNull, qed] -> TheoremHead Nothing <$> asBool qed
    [name, num, qed] -> TheoremHead . Just <$> (TheoremTitle <$> asText name <*> asOpt asText num) <*> asBool qed
    _ -> bad "定理の頭書き"

termPageControl :: Term -> D PageControl
termPageControl t =
  asList t >>= \case
    [k] | Right 0 <- asIntI k -> Right NoBreak
    [k, n] | Right 3 <- asIntI k -> NoBreakLines <$> asNatural n
    [k, n] | Right 1 <- asIntI k -> NeedLines <$> asIntI n
    [k, n] | Right 2 <- asIntI k -> AdjustLines <$> asIntI n
    [k] | Right 4 <- asIntI k -> Right (ColumnSwitch Nothing)
    [k, name] | Right 4 <- asIntI k -> ColumnSwitch . Just <$> asText name
    _ -> bad "改ページの制御"

termTable :: Term -> D Table
termTable t =
  asList t >>= \case
    -- the name of the table style is the eighth, which a plugin may leave out (root ADR 0526)
    [al, ws, cap, nn, st, h, rows] -> termTable (TList [al, ws, cap, nn, st, h, rows, TNull])
    [al, ws, cap, nn, st, h, rows, tsn] ->
      Table
        <$> (asList al >>= traverse asEnum)
        <*> (asList ws >>= traverse termColumnWidth)
        <*> asOpt termInlinesE cap
        <*> asBool nn
        <*> asOpt termStyleRef st
        <*> (asList h >>= traverse termInlinesE)
        <*> (asList rows >>= traverse (asList >=> traverse termInlinesE))
        <*> asOpt asText tsn
        -- the rule row is not in the CBOR (root ADR 0637)
        <*> pure False
    _ -> bad "表"

{- | A paragraph style (root ADR 0467): a name, or a name and its keys,
at least one, in the order of their names, each key once.
-}
termStyleRef :: Term -> D StyleRef
termStyleRef = \case
  TString n -> Right (styleNamed n)
  TList [n, TList ks@(_ : _)] -> do
    name <- asText n
    pairs <- traverse key ks
    let names = map fst pairs
    if and (zipWith (<) names (drop 1 names))
      then Right (StyleRef name (Map.fromList pairs))
      else bad "段落スタイルのキーの順"
  _ -> bad "段落スタイル"
  where
    key t =
      asList t >>= \case
        [k, v] -> (,) <$> asText k <*> value v
        _ -> bad "段落スタイルのキー"
    value t =
      asList t >>= \case
        [k, w] | Right 0 <- asIntI k -> StyleWord <$> asText w
        [k, w] | Right 1 <- asIntI k -> StyleString <$> asText w
        _ -> bad "段落スタイルのキーの値"

termColumnWidth :: Term -> D ColumnWidth
termColumnWidth t =
  asList t >>= \case
    [k] | Right 0 <- asIntI k -> Right ColumnAuto
    [k, q] | Right 1 <- asIntI k -> ColumnZw <$> asRational q
    [k, x] | Right 2 <- asIntI k -> ColumnAbs . Sp . toInteger <$> asNatural x
    [k, q] | Right 3 <- asIntI k -> ColumnPercent <$> asRational q
    _ -> bad "列の幅"

termCode :: Term -> D Code
termCode t =
  asList t >>= \case
    [l, n, f, c, d, ls, nn] -> (`Code` Nothing) <$> asOpt asText l <*> asOpt asBool n <*> asOpt asText f <*> asOpt termInlinesE c <*> asBool d <*> (asList ls >>= traverse termLine) <*> asBool nn
    _ -> bad "コードブロック"
  where
    termLine x =
      asList x >>= \case
        [s, n, d, h, cs, lsp] -> CodeLine <$> asText s <*> asOpt asNatural n <*> asOpt asEnum d <*> asBool h <*> (asList cs >>= traverse asIntI) <*> asOpt termSpan lsp
        _ -> bad "コードの行"

termAttrs :: Term -> D HeadingAttrs
termAttrs t =
  asList t >>= \case
    [tt, n, nn, nt] -> HeadingAttrs <$> asOpt termInlinesE tt <*> asOpt asNatural n <*> asBool nn <*> asBool nt
    _ -> bad "見出しの属性"

termItem :: Term -> D ListItem
termItem t =
  asList t >>= \case
    [n, bs] -> ListItem <$> asOpt asNatural n <*> (asList bs >>= traverse termBlock)
    _ -> bad "リストの項目"

termGroup :: Term -> D DefGroup
termGroup t =
  asList t >>= \case
    [ts, ds] -> DefGroup <$> (asList ts >>= traverse termInlinesE) <*> (asList ds >>= traverse (asList >=> traverse termBlock))
    _ -> bad "定義リストの組"

termFigure :: Term -> D Figure
termFigure t =
  asList t >>= \case
    -- the outline is the tenth, which a plugin may leave out (root ADR 0464)
    [src, web, alt, wr, w, cap, pg, rot, nn] -> termFigure (TList [src, web, alt, wr, w, cap, pg, rot, nn, TNull])
    -- the arguments of root ADR 0509 are the eleventh, which a plugin may leave out
    [src, web, alt, wr, w, cap, pg, rot, nn, ol] -> termFigure (TList [src, web, alt, wr, w, cap, pg, rot, nn, ol, TList [TNull, TNull, TNull, TNull, TBool False, TNull]])
    [src, web, alt, wr, w, cap, pg, rot, nn, ol, pl] ->
      Figure <$> termFigureSource src <*> asOpt asText web <*> asText alt <*> asOpt asEnum wr <*> asOpt asText w <*> (asList cap >>= traverse termBlock) <*> asOpt asNatural pg <*> asBool rot <*> asBool nn <*> asOpt asText ol <*> termPlacement pl
    _ -> bad "図版"

termFigureSource :: Term -> D FigureSource
termFigureSource = \case
  TString s -> pure (FigureFile s)
  t -> uncurry FigureTikz <$> termTikzSource t

termTikzSource :: Term -> D ([LocatedText], Maybe LocatedText)
termTikzSource = \case
  TList [TInt 0, body, opts] ->
    (,) <$> (asList body >>= traverse termLocatedText) <*> asOpt termLocatedText opts
  _ -> bad "図版の取得元"

termLocatedText :: Term -> D LocatedText
termLocatedText t =
  asList t >>= \case
    [sp, s] -> LocatedText <$> termSpan sp <*> asText s
    _ -> bad "位置付きの文字列"

termPlacement :: Term -> D FigurePlacement
termPlacement t =
  asList t >>= \case
    [cpos, calign, cgap, split, spread, extent] -> termPlacement (TList [cpos, calign, cgap, split, spread, extent, TNull])
    [cpos, calign, cgap, split, spread, extent, preset] -> termPlacement (TList [cpos, calign, cgap, split, spread, extent, preset, TNull, TNull, TNull])
    [cpos, calign, cgap, split, spread, extent, preset, al, sb, sa] ->
      FigurePlacement
        <$> asOpt asEnum cpos
        <*> asOpt asEnum calign
        <*> asOpt asText cgap
        <*> asOpt asNatural split
        <*> asBool spread
        <*> asOpt asEnum extent
        <*> asOpt asText preset
        <*> asOpt asEnum al
        <*> asOpt asText sb
        <*> asOpt asText sa
    _ -> bad "図版の配置"

termChannel :: Term -> D ChannelBlock
termChannel t =
  asList t >>= \case
    [tag, d] ->
      asIntI tag >>= \case
        0 -> TocOutput <$> asIntI d
        _ -> bad "チャネル"
    [tag] ->
      asIntI tag >>= \case
        1 -> Right IndexOutput
        2 -> Right BibliographyOutput
        _ -> bad "チャネル"
    [tag, n, st] ->
      asIntI tag >>= \case
        3 -> CustomOutput <$> asText n <*> asOpt asText st
        _ -> bad "チャネル"
    _ -> bad "チャネル"

termInlinesE :: Term -> D [Inline]
termInlinesE t = asList t >>= traverse (termInline (const (Right ())))

{- | The ruby decoder decides whether ruby is allowed: inside a ruby base it
is 'Left', which is how nested ruby is rejected.
-}
termInline :: (Term -> D r) -> Term -> D (InlineF r)
termInline rd t =
  asList t >>= \case
    (tag : sp : fs) -> do
      s <- termSpan sp
      i <- asIntI tag
      let sub x = asList x >>= traverse (termInline rd)
      case (i, fs) of
        (0, [x]) -> Text s <$> asText x
        -- a table of the origins that fits the text (root ADR 0609)
        (0, [x, o]) -> do
          t' <- asText x
          segs <- asList o >>= traverse segment
          let s' = withOrigins segs s
          if textSegments s' t' == segs then Right (Text s' t') else bad "地の文の出どころの表"
        (4, [base, reading, other, options]) -> Ruby s <$> rd TNull <*> termRuby base reading other options
        (5, [sh, x]) -> Kenten s <$> asOpt asText sh <*> sub x
        (6, [c, x]) -> Color s <$> asText c <*> sub x
        (7, [c, x]) -> CharStyle s <$> asText c <*> sub x
        (8, [x]) -> Tcy s <$> asTcyContent x
        (27, [x]) -> Warichu s <$> asText x
        (28, [x]) -> Upright s <$> asText x
        (9, [n, st]) -> Number s <$> asRational n <*> asOpt asNumberStyle st
        (10, [k, l]) -> Ref s <$> asEnum k <*> asText l
        (11, [e]) -> Deferred s . DeferredExpr <$> termExpr e
        -- 12 and 13 are retired (docs/adr/0263)
        -- a note, a sidenote and an endnote (root ADR 0412), with a label after the body or not (root ADR 0422)
        (23, n : x : l) | length l <= 1 -> Note s <$> asIntI n <*> traverse asText (listToMaybe l) <*> (asList x >>= traverse termBlock)
        (24, n : x : l) | length l <= 1 -> Sidenote s <$> asIntI n <*> traverse asText (listToMaybe l) <*> (asList x >>= traverse termBlock)
        (26, n : x : l) | length l <= 1 -> Endnote s <$> asIntI n <*> traverse asText (listToMaybe l) <*> (asList x >>= traverse termBlock)
        (14, [ts, rs, k]) -> (\a b c -> IndexMark s (IndexEntry a b c)) <$> (asList ts >>= traverse sub) <*> (asList rs >>= traverse asText) <*> termIndexKind k
        -- 15 is retired (docs/adr/0266)
        (25, [x]) -> Cite s <$> (asList x >>= traverse (termCiteItem sub))
        (16, [x]) -> ProofComment s <$> asText x
        (17, []) -> Right (LineBreak s)
        -- aki (docs/adr ADR 0019): zw as numerator and denominator, or sp; exactly one of them
        (18, [TList [n, d], TNull]) -> do
          n' <- toInteger <$> asNatural n
          d' <- asInt d
          if d' > 0 then Right (Aki s (AkiZw (n' % d'))) else bad "アキの分母"
        (18, [TNull, x]) -> Aki s . AkiAbs . Sp . toInteger <$> asNatural x
        -- [fill] and [distribute] (root ADR 0491): the width of a distribute as the amount of an aki
        (29, []) -> Right (Fill s)
        (48, [w]) -> HideInline s <$> termHideSize w
        (31, [q]) -> Kern s <$> asRational q
        (32, [b, v]) -> VariationGlyph s <$> asScalar b <*> asScalar v <*> pure Nothing
        (32, [b, v, alt]) -> VariationGlyph s <$> asScalar b <*> asScalar v <*> (Just <$> asText alt)
        (33, [n, role, collection, fallback]) ->
          DirectCid s <$> termLocated asIntI n <*> termLocated asText role <*> termLocated asText collection <*> asText fallback
        (34, [features, xs]) -> OpenTypeFeatures s <$> (asList features >>= traverse (termLocated asText)) <*> pure Nothing <*> sub xs
        (34, [features, xs, alt]) -> OpenTypeFeatures s <$> (asList features >>= traverse (termLocated asText)) <*> (Just <$> asText alt) <*> sub xs
        (35, [name, axes, xs]) ->
          FontAxes s <$> asOpt (termLocated asText) name <*> (asList axes >>= traverse termFontAxis) <*> sub xs
        (39, [xs]) -> Outlined s <$> sub xs
        (40, [f, c, v, a, x]) -> InlineUnit s <$> (UnitAttrs <$> asOpt asText f <*> asEnum c <*> asEnum v <*> asOpt asText a) <*> asText x
        (38, [roles, xs]) -> FontFallback s <$> (asList roles >>= traverse termFontFallback) <*> sub xs
        (30, [TList [n, d], TNull, x]) -> do
          n' <- toInteger <$> asNatural n
          d' <- asInt d
          if d' > 0 then Distribute s (AkiZw (n' % d')) <$> sub x else bad "distribute の幅の分母"
        (30, [TNull, w, x]) -> Distribute s . AkiAbs . Sp . toInteger <$> asNatural w <*> sub x
        (36, [k, w, tr, x]) -> Boxed s <$> (InlineBox <$> asEnum k <*> asRational w <*> asOpt asIntI tr) <*> sub x
        (37, [src, expr]) -> MathInline s <$> asText src <*> termMathExpr expr
        (52, [lbl, m]) -> DisplayMath s <$> asOpt asText lbl <*> termMathBlock m
        (53, [alt, src]) -> (\a (body, opts) -> TikzInline s a body opts) <$> asText alt <*> termTikzSource src
        -- an item of a channel of a plugin (golem-doc ADR 0007)
        (19, [c, k, r, x]) -> fmap (ChannelItem s) (ChannelItemData <$> asText c <*> asOpt asText k <*> asOpt asText r <*> termInlinesE x)
        -- a link to an external URL (docs/adr ADR 0182)
        (20, [u, x]) -> Link s <$> asText u <*> sub x
        -- a language span (docs/adr ADR 0187)
        (21, [l, x]) -> Lang s <$> asText l <*> sub x
        -- a reference that the assembly resolved (docs/adr/0215)
        (22, [k, l, x]) -> Resolved s <$> asEnum k <*> asText l <*> sub x
        -- a quotation mark [q] placed (root ADR 0631)
        (49, [q, x]) -> QuoteMark s <$> asEnum q <*> asText x
        (50, []) -> Right (JoinLeft s)
        (51, []) -> Right (JoinUp s)
        -- 1, 2 and 3 (strong, bold, italic) are retired: they are character styles (docs/adr ADR 0005)
        _ -> bad "インラインの種類"
    _ -> bad "インライン"

-- | The fields of a ruby (root ADR 0511): its base, reading, reading on the other side and overrides.
termRuby :: Term -> Term -> Term -> Term -> D RubyAnnotation
termRuby base reading other options =
  RubyAnnotation <$> (asList base >>= traverse (termInline noRubyHere)) <*> asText reading <*> asOpt asText other <*> termRubyOptions options
  where
    noRubyHere :: Term -> D Void
    noRubyHere _ = Left "ルビの中にルビがあります"

termRubyOptions :: Term -> D RubyOptions
termRubyOptions t =
  asList t >>= \case
    [side, overhang, size, align, marks, otherMarks] -> RubyOptions <$> asEnum side <*> asEnum overhang <*> asOpt sizeOf size <*> asOpt asText align <*> (asList marks >>= traverse (asOpt asText)) <*> (asList otherMarks >>= traverse (asOpt asText))
    _ -> bad "ルビの指定"
  where
    sizeOf t' =
      asList t' >>= \case
        [tag, n] ->
          asInt tag >>= \case
            0 -> RubySizeAbsolute . Sp <$> asInt n
            1 -> RubySizeRelative <$> asRational n
            _ -> bad "ルビの寸法"
        _ -> bad "ルビの寸法"

termExpr :: Term -> D (AST.Located AST.Expr)
termExpr t =
  asList t >>= \case
    (tag : sp : fs) -> do
      s <- termSpan sp
      i <- asIntI tag
      AST.Located s <$> case (i, fs) of
        (0, [x]) -> AST.EInt <$> asInt x
        -- written by a plugin, never by the host (docs/adr ADR 0101)
        (1, [x]) -> AST.ERat <$> asFloatRational x
        (12, [x]) -> AST.ENat <$> asNatural x
        (13, [x]) -> AST.ERat <$> asRational x
        (2, [x]) -> AST.EString <$> asText x
        (15, [x]) -> AST.ESymbol <$> asText x
        (3, [x]) -> AST.EBool <$> asBool x
        (4, []) -> Right AST.ENil
        (5, [xs]) -> AST.EArray <$> (asList xs >>= traverse termExpr)
        (6, [kvs]) -> AST.EHash <$> (asList kvs >>= traverse kv)
        (7, [ns]) -> AST.EVar <$> (asList ns >>= traverse asText)
        (8, [f, xs, kws]) -> AST.ECall <$> asText f <*> (asList xs >>= traverse termExpr) <*> (asList kws >>= traverse keyword)
        (9, [x]) -> AST.EUnary AST.Negate <$> termExpr x
        (10, [op, a, b]) -> do
          o <- asIntI op
          if o < 0 || o >= length binops then bad "演算子" else AST.EBinary (binops !! o) <$> termExpr a <*> termExpr b
        (11, []) -> Right AST.EError
        (14, [a, b]) -> AST.ERange <$> termExpr a <*> termExpr b
        _ -> bad "式"
    _ -> bad "式"
  where
    kv x =
      asList x >>= \case
        [k, v] -> (,) <$> asText k <*> termExpr v
        _ -> bad "連想配列の要素"
    -- the value in the file of the keyword argument, after its name, and ending with it (root ADR 0618)
    keyword x =
      asList x >>= \case
        [ks, k, v] -> do
          kw <- (\sp' n e -> AST.Located sp' (n, e)) <$> termSpan ks <*> asText k <*> termExpr v
          let AST.Located kSpan (_, AST.Located vSpan _) = kw
          if spanFile vSpan == spanFile kSpan && spanEnd (AST.keywordNameSpan kw) <= spanStart vSpan && spanEnd vSpan == spanEnd kSpan
            then Right kw
            else bad "キーワード引数の位置"
        _ -> bad "キーワード引数"

-- | The common TCY payload of root ADR 0479.
tcyTerm :: TcyContent -> Term
tcyTerm (TcyLiteral t) = TList [int (0 :: Int), text t]
tcyTerm (TcyNumber q) = TList [int (1 :: Int), rationalTerm q]

asTcyContent :: Term -> D TcyContent
asTcyContent (TList [tag, value]) =
  asIntI tag >>= \case
    0 -> TcyLiteral <$> asText value
    1 -> TcyNumber <$> asRational value
    _ -> bad "縦中横の中身"
asTcyContent _ = bad "縦中横の中身"

asNumberStyle :: Term -> D NumberStyle
asNumberStyle value =
  asEnum value >>= \style ->
    if style == StyleTcy then bad "Number の表記" else pure style

locatedText :: (SrcSpan, Text) -> Term
locatedText (sp, value) = TList [spanT sp, text value]

axis :: (SrcSpan, Text, Rational) -> Term
axis (sp, tag, value) = TList [spanT sp, text tag, rationalTerm value]

termLocated :: (Term -> D a) -> Term -> D (SrcSpan, a)
termLocated readValue t =
  asList t >>= \case
    [sp, value] -> (,) <$> termSpan sp <*> readValue value
    _ -> Left (SchemaError "引数の位置と値が必要です")

termFontFallback :: Term -> D (Text, SrcSpan, Text)
termFontFallback = \case
  TList [target, loc] -> do
    t <- asText target
    (at, name) <- termLocated asText loc
    pure (t, at, name)
  _ -> bad "代替先フォント"

termFontAxis :: Term -> D (SrcSpan, Text, Rational)
termFontAxis t =
  asList t >>= \case
    [sp, tag, value] -> (,,) <$> termSpan sp <*> asText tag <*> asRational value
    _ -> Left (SchemaError "フォントの軸には位置とタグと値が必要です")

asScalar :: Term -> D Char
asScalar t =
  asText t >>= \value -> case T.uncons value of
    Just (scalar, rest) | T.null rest -> Right scalar
    _ -> Left (SchemaError "Unicode スカラー値が一つ必要です")
