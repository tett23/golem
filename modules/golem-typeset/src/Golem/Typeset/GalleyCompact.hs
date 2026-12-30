{-# LANGUAGE UnboxedTuples #-}

{- | PoC: a compact form of 'ChapterFlowCache'. The looks, the sources of
the sizes, the sites of the leaves, the texts, the glues and the penalties
are tables of their distinct values; a line names the items of its unit by
runs of places. What is rare goes through the codec of the galley.
-}
module Golem.Typeset.GalleyCompact (loadAssumed, loadChapterFlowCompact, saveAssumed, saveChapterFlowCompact) where

import Control.Exception (IOException, evaluate, try)
import Control.Monad.State.Strict (State, gets, modify', runState)
import Data.Binary (get, put)
import Data.Binary.Get (Get, runGetOrFail)
import Data.Binary.Put (Put, runPut)
import Data.Bits (shiftL, shiftR, testBit, xor, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Unsafe qualified as BU
import Data.Map.Strict qualified as Map
import Data.Primitive.SmallArray (SmallArray, indexSmallArray, sizeofSmallArray, smallArrayFromListN)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Leaf (..), Line (..))
import Golem.Layout.Look (Look)
import Golem.Layout.Paginate.Cache (getNoteId, getSourceNode, getSrcSpan, putNoteId, putSourceNode, putSrcSpan)
import Golem.Layout.Table (SetCell (..), SetTable (..))
import Golem.Layout.PageLabel (PageLabel (..))
import Golem.Length (Sp (..))
import Golem.Numerals.Notation (Notation (..), notations)
import Golem.Project.Style.Resolve (SizeSource)
import Golem.Syntax (FileId (..), Made (..), SourceNode (..), SrcSpan (..))
import Golem.Syntax.Span (Segment (..))
import Golem.Typeset.Flow.Types (Assumed (..), Composed (..), PartLine (..), emptyAssumed)
import Golem.Typeset.GalleyCache
import System.Directory (createDirectoryIfMissing, renameFile)
import System.FilePath ((</>))

-- ---------------------------------------------------------------- writing

data Table = Table !Int !(Map.Map ByteString Int)

emptyTable :: Table
emptyTable = Table 0 Map.empty

data W = W {wLooks :: !Table, wSizes :: !Table, wSites :: !Table, wTexts :: !Table, wSmall :: !Table, wNodes :: !Table}

intern :: (W -> Table) -> (Table -> W -> W) -> ByteString -> State W Int
intern field set k = do
  Table n m <- gets field
  case Map.lookup k m of
    Just i -> pure i
    Nothing -> modify' (set (Table (n + 1) (Map.insert k n m))) >> pure n

bytesOf :: Put -> ByteString
bytesOf = BL.toStrict . runPut

look' :: Look -> State W Int
look' l = intern wLooks (\t w -> w {wLooks = t}) (bytesOf (putLook l))

text' :: Text -> State W Int
text' t = intern wTexts (\x w -> w {wTexts = x}) (TE.encodeUtf8 t)

size' :: SizeSource -> State W Int
size' s = intern wSizes (\t w -> w {wSizes = t}) (bytesOf (putSizeSource s))

site' :: [Int] -> State W Int
site' s = intern wSites (\t w -> w {wSites = t}) (build (ints s))

build :: B.Builder -> ByteString
build = BL.toStrict . B.toLazyByteString

nat :: Int -> B.Builder
nat n
  | n < 128 = B.word8 (fromIntegral n)
  | otherwise = B.word8 (fromIntegral (n .&. 127) .|. 128) <> nat (n `shiftR` 7)

int :: Int -> B.Builder
int n = nat (((n `shiftL` 1) `xor` (n `shiftR` 63)) .&. maxBound)

sp :: Sp -> B.Builder
sp (Sp n) = int (fromInteger n)

ints :: [Int] -> B.Builder
ints xs = nat (length xs) <> foldMap int xs

raw :: ByteString -> B.Builder
raw b = nat (BS.length b) <> B.byteString b

old :: Put -> B.Builder
old = raw . bytesOf

-- | A span: a part made is written by the codec of the galley, the nodes are a table.
span' :: SrcSpan -> State W B.Builder
span' x@(MkSrcSpan (FileId f) a b nth made orig node) = case made of
  Unmade -> do
    os <- maybe (pure mempty) (\ss -> (\bs -> nat (length ss) <> mconcat bs) <$> mapM seg ss) orig
    n <- maybe (pure mempty) (fmap nat . intern wNodes (\t w -> w {wNodes = t}) . bytesOf . putSourceNode) node
    pure (nat (maybe 0 (const 2) orig + maybe 0 (const 4) node) <> nat f <> nat a <> int (b - a) <> int nth <> os <> n)
  _ -> pure (nat 1 <> old (putSrcSpan x))
  where
    seg (Segment k n s) = (\bs -> nat (fromEnum k) <> int n <> bs) <$> span' s

-- | An item: 0 and a box, or the place of a glue or a penalty in its table plus one.
item' :: Item -> State W ByteString
item' = \case
  Box w c -> do
    t <- text' (bcText c)
    l <- look' (bcLook c)
    s <- size' (fst (bcSource c))
    st <- site' (leafSite (bcLeaf c))
    bases <- mapM look' (bcBaseLooks c)
    src <- span' (snd (bcSource c))
    let edges = [bcProtrudeStart c, bcProtrudeEnd c, bcEdgeStart c, bcEdgeEnd c, bcPadStart c, bcPadEnd c]
        hasEdges = any (/= 0) edges
        rare = (bcMark c, bcWarichu c, bcInner c, bcMath c)
        isRare = case rare of (Nothing, Nothing, Nothing, Nothing) -> False; _ -> True
        flags = bit' 0 (bcExpandable c) + bit' 1 hasEdges + bit' 2 (not (null bases)) + bit' 4 isRare + bit' 5 (bcTag c /= 0)
    pure . build $
      nat 0 <> nat flags <> sp w <> nat t <> nat l <> nat s <> nat st <> int (leafIndex (bcLeaf c)) <> int (bcAt c)
        <> src
        <> (if hasEdges then foldMap sp edges else mempty)
        <> (if null bases then mempty else nat (length bases) <> foldMap nat bases)
        <> (if bcTag c /= 0 then int (bcTag c) else mempty)
        <> (if isRare then old (putRare rare) else mempty)
  other -> (\i -> build (nat (i + 1))) <$> intern wSmall (\t w -> w {wSmall = t}) (bytesOf (putItem other))
  where
    bit' :: Int -> Bool -> Int
    bit' n b = if b then 1 `shiftL` n else 0

-- | A line: runs of the places of the items of the unit (n > 0, the skip from the end of the run before), and items written out (0).
line' :: SmallArray ByteString -> Int -> Line -> State W (Int, B.Builder)
line' own p0 l = do
  keys <- mapM item' (lineItems l)
  let (p1, runs) = go p0 keys
  let rest =
        nat (length (lineItems l)) <> runs <> old (putLineRest l)
  pure (p1, rest)
  where
    n = sizeofSmallArray own
    at i = indexSmallArray own i
    go p [] = (p, mempty)
    go p ks@(k : more) = case [q | q <- [p .. min (n - 1) (p + 40)], at q == k] of
      q : _ ->
        let len = runOf q ks
            (p', b) = go (q + len) (drop len ks)
         in (p', nat len <> nat (q - p) <> b)
      [] -> let (p', b) = go p more in (p', nat 0 <> B.byteString k <> b)
    runOf q (k : ks) | q < n, at q == k = 1 + runOf (q + 1) ks
    runOf _ _ = 0 :: Int

lines' :: SmallArray ByteString -> [Line] -> State W B.Builder
lines' own ls = go 0 ls (nat (length ls))
  where
    go _ [] !b = pure b
    go p (x : xs) !b = line' own p x >>= \(p', b') -> go p' xs (b <> b')

composed' :: Composed -> State W B.Builder
composed' c = do
  own <- mapM item' (cItems c)
  let n = length own
      arr = smallArrayFromListN n own
      none = smallArrayFromListN 0 []
  body <- lines' arr (cLines c)
  notes <- mapM (\(i, ls) -> (old (putNoteId i) <>) <$> lines' none ls) (cNotes c)
  sides <- mapM (\(i, s, ps) -> (\bs -> int i <> old (putSrcSpan s) <> nat (length ps) <> mconcat bs) <$> mapM (\(PartLine r x l) -> (\(_, b) -> int r <> sp x <> b) <$> line' none 0 l) ps) (cSidenotes c)
  pure (nat n <> foldMap B.byteString own <> body <> nat (length notes) <> mconcat notes <> nat (length sides) <> mconcat sides <> old (putComposedRest c))

table' :: TableResult -> State W B.Builder
table' = \case
  Left r -> pure (nat 0 <> old (putTableRefusal r))
  Right (SetTable ws w hdr rows hl rls sps, extras) -> do
    h <- cells hdr
    rs <- mapM cells rows
    es <- list (list (list extra)) extras
    pure (nat 1 <> h <> nat (length rs) <> mconcat rs <> es <> old (putSetTable (SetTable ws w [] [] hl rls sps)))
  where
    none = smallArrayFromListN 0 []
    list :: (a -> State W B.Builder) -> [a] -> State W B.Builder
    list f xs = (\bs -> nat (length xs) <> mconcat bs) <$> mapM f xs
    cells = list (\(SetCell off ls sh) -> (\b -> sp off <> b <> nat (length sh) <> foldMap sp sh) <$> lines' none ls)
    extra (ns, sns, mks) = do
      a <- list (\(i, ls) -> (old (putNoteId i) <>) <$> lines' none ls) ns
      b <- list (\(x, ps) -> (old (putSrcSpan x) <>) <$> list (\(PartLine r x' l) -> (\(_, q) -> int r <> sp x' <> q) <$> line' none 0 l) ps) sns
      pure (a <> b <> nat (length mks) <> foldMap (old . putSrcSpan) mks)

saveChapterFlowCompact :: FilePath -> ByteString -> ChapterFlowCache -> IO ()
saveChapterFlowCompact cacheDir key (ChapterFlowCache s b t) = do
  let dir = cacheDir </> "flow"
      path = dir </> (hexKey key <> ".compact")
      act = do
        xs <- mapM (\(i, c) -> (nat i <>) <$> composed' c) s
        ys <- mapM (\(i, (c, k)) -> (\x -> nat i <> x <> int k) <$> composed' c) b
        zs <- mapM (\(i, r) -> (nat i <>) <$> table' r) t
        pure (nat (length xs) <> mconcat xs <> nat (length ys) <> mconcat ys <> nat (length zs) <> mconcat zs)
      (body, w) = runState act (W emptyTable emptyTable emptyTable emptyTable emptyTable emptyTable)
      table (Table n m) = nat n <> foldMap raw (Map.elems (Map.fromList [(i, k) | (k, i) <- Map.toList m]))
  _ <- try @IOException $ do
    createDirectoryIfMissing True dir
    BL.writeFile (path <> ".tmp") (B.toLazyByteString (foldMap table [wLooks w, wSizes w, wSites w, wTexts w, wNodes w, wSmall w] <> body))
    renameFile (path <> ".tmp") path
  pure ()

-- ---------------------------------------------------------------- reading

newtype R a = R (ByteString -> Int -> (# a, Int #))

instance Functor R where
  fmap f (R g) = R (\b i -> case g b i of (# a, j #) -> (# f a, j #))
  {-# INLINE fmap #-}

instance Applicative R where
  pure a = R (\_ i -> (# a, i #))
  {-# INLINE pure #-}
  R f <*> R g = R (\b i -> case f b i of (# h, j #) -> case g b j of (# a, k #) -> (# h a, k #))
  {-# INLINE (<*>) #-}

instance Monad R where
  R g >>= f = R (\b i -> case g b i of (# a, j #) -> let !(R h) = f a in h b j)
  {-# INLINE (>>=) #-}

rNat :: R Int
rNat = R $ \b i0 ->
  let go !acc !s !i =
        let w = fromIntegral (BU.unsafeIndex b i) :: Int
         in if w < 128 then (# acc .|. (w `shiftL` s), i + 1 #) else go (acc .|. ((w .&. 127) `shiftL` s)) (s + 7) (i + 1)
      w0 = fromIntegral (BU.unsafeIndex b i0) :: Int
   in if w0 < 128 then (# w0, i0 + 1 #) else go 0 0 i0

rInt :: R Int
rInt = (\n -> (n `shiftR` 1) `xor` negate (n .&. 1)) <$> rNat

rSp :: R Sp
rSp = (\ !n -> Sp (toInteger n)) <$> rInt

rRaw :: R ByteString
rRaw = rNat >>= \n -> R (\b i -> (# BU.unsafeTake n (BU.unsafeDrop i b), i + n #))

rOld :: Get a -> R a
rOld g = (`oldValue` g) <$> rRaw

oldValue :: ByteString -> Get a -> a
oldValue b g = case runGetOrFail g (BL.fromStrict b) of
  Right (_, _, a) -> a
  Left (_, _, e) -> error e

rTimes :: Int -> R a -> R [a]
rTimes 0 _ = pure []
rTimes n r = do
  !a <- r
  (a :) <$> rTimes (n - 1) r

rMany :: R a -> R [a]
rMany r = rNat >>= \n -> rTimes n r

rArray :: R a -> R (SmallArray a)
rArray r = rNat >>= \n -> smallArrayFromListN n <$> rTimes n r

run :: R a -> ByteString -> a
run (R f) b = case f b 0 of (# a, _ #) -> a

data T = T !(SmallArray Look) !(SmallArray SizeSource) !(SmallArray [Int]) !(SmallArray Text) !(SmallArray SourceNode) !(SmallArray Item)

rSpan :: SmallArray SourceNode -> R SrcSpan
rSpan nodes =
  rNat >>= \case
    1 -> rOld getSrcSpan
    flags -> do
      f <- rNat
      a <- rNat
      len <- rInt
      nth <- rInt
      orig <- if testBit flags 1 then Just <$> rMany ((\k n x -> Segment (toEnum k) n x) <$> rNat <*> rInt <*> rSpan nodes) else pure Nothing
      node <- if testBit flags 2 then (\i -> let !x = indexSmallArray nodes i in Just x) <$> rNat else pure Nothing
      pure $! MkSrcSpan (FileId f) a (a + len) nth Unmade orig node

rItem :: T -> R Item
rItem (T looks sizes sites texts nodes small) =
  rNat >>= \case
    0 -> do
      flags <- rNat
      w <- rSp
      t <- rNat
      l <- rNat
      s <- rNat
      st <- rNat
      li <- rInt
      at <- rInt
      src <- rSpan nodes
      (e1, e2, e3, e4, e5, e6) <- if testBit flags 1 then (,,,,,) <$> rSp <*> rSp <*> rSp <*> rSp <*> rSp <*> rSp else pure (0, 0, 0, 0, 0, 0)
      bases <- if testBit flags 2 then rMany (indexSmallArray looks <$> rNat) else pure []
      tag <- if testBit flags 5 then rInt else pure 0
      (mk, wa, inn, ma) <- if testBit flags 4 then rOld getRare else pure (Nothing, Nothing, Nothing, Nothing)
      let !tx = indexSmallArray texts t
          !lk = indexSmallArray looks l
          !sz = indexSmallArray sizes s
          !si = indexSmallArray sites st
      pure $! Box w (BoxContent tx (testBit flags 0) e1 e2 tag lk e3 e4 bases e5 e6 (sz, src) mk (Leaf si li) at wa inn ma)
    n -> pure $! indexSmallArray small (n - 1)

rLine :: T -> SmallArray Item -> Int -> R (Int, Line)
rLine t own p0 = do
  n <- rNat
  (p, xs) <- go p0 n
  rest <- rOld getLineRest
  let !l = rest xs
  pure (p, l)
  where
    go p 0 = pure (p, [])
    go p n =
      rNat >>= \case
        0 -> do
          !x <- rItem t
          (p', xs) <- go p (n - 1)
          pure (p', x : xs)
        len -> do
          skip <- rNat
          let q = p + skip
          (p', xs) <- go (q + len) (n - len)
          pure (p', foldr (\i ys -> indexSmallArray own i : ys) xs [q .. q + len - 1])

rLines :: T -> SmallArray Item -> R [Line]
rLines t own = rNat >>= go 0
  where
    go _ 0 = pure []
    go p n = rLine t own p >>= \(p', l) -> (l :) <$> go p' (n - 1 :: Int)

rComposed :: T -> R Composed
rComposed t = do
  own <- rArray (rItem t)
  let none = smallArrayFromListN 0 []
  body <- rLines t own
  notes <- rMany ((,) <$> rOld getNoteId <*> rLines t none)
  sides <- rMany ((,,) <$> rInt <*> rOld getSrcSpan <*> rMany (PartLine <$> rInt <*> rSp <*> (snd <$> rLine t none 0)))
  rest <- rOld getComposedRest
  pure (rest body notes sides [indexSmallArray own i | i <- [0 .. sizeofSmallArray own - 1]])

rTable :: T -> R TableResult
rTable t =
  rNat >>= \case
    0 -> Left <$> rOld getTableRefusal
    _ -> do
      h <- cells
      rs <- rMany cells
      es <- rMany (rMany (rMany extra))
      rest <- rOld getSetTable
      pure (Right (rest {stHeader = h, stRows = rs}, es))
  where
    none = smallArrayFromListN 0 []
    cells = rMany (SetCell <$> rSp <*> rLines t none <*> rMany rSp)
    extra =
      (,,)
        <$> rMany ((,) <$> rOld getNoteId <*> rLines t none)
        <*> rMany ((,) <$> rOld getSrcSpan <*> rMany (PartLine <$> rInt <*> rSp <*> (snd <$> rLine t none 0)))
        <*> rMany (rOld getSrcSpan)

loadChapterFlowCompact :: FilePath -> ByteString -> IO (Maybe ChapterFlowCache)
loadChapterFlowCompact cacheDir key = do
  res <- try @IOException (BS.readFile (cacheDir </> "flow" </> (hexKey key <> ".compact")))
  case res of
    Left _ -> pure Nothing
    Right b -> Just <$> evaluate (run whole b)
  where
    table g = rArray (rOld g)
    whole = do
      looks <- table getLook
      sizes <- table getSizeSource
      sites <- rArray (run (rMany rInt) <$> rRaw)
      texts <- rArray (TE.decodeUtf8 . BS.copy <$> rRaw)
      nodes <- table getSourceNode
      small <- table getItem
      let t = T looks sizes sites texts nodes small
      s <- rMany ((,) <$> rNat <*> rComposed t)
      bs <- rMany ((\i c k -> (i, (c, k))) <$> rNat <*> rComposed t <*> rInt)
      tables <- rMany ((,) <$> rNat <*> rTable t)
      pure (ChapterFlowCache s bs tables)

-- ---------------------------------------------------------------- the pages assumed

type Label = (Int, Integer, Maybe Text, Int)

saveAssumed :: FilePath -> Assumed -> IO ()
saveAssumed dir (Assumed ls ms cs masters _) = do
  _ <- try @IOException $ do
    createDirectoryIfMissing True dir
    BL.writeFile (dir </> "assumed.bin.tmp") . runPut $
      put
        ( [(k, label l) | (k, l) <- Map.toList ls],
          [((f, a, b, n), label l) | (MkSrcSpan (FileId f) a b n _ _ _, l) <- Map.toList ms],
          [(i, [(k, (x, y)) | (k, (Sp x, Sp y)) <- Map.toList m]) | (i, m) <- Map.toList cs],
          Map.toList masters
        )
    renameFile (dir </> "assumed.bin.tmp") (dir </> "assumed.bin")
  pure ()
  where
    label :: PageLabel -> Label
    label (PageLabel i n notation first) = (i, n, notationName <$> notation, first)

loadAssumed :: FilePath -> IO Assumed
loadAssumed dir = do
  res <- try @IOException (BS.readFile (dir </> "assumed.bin"))
  pure $ case res of
    Right b
      | Right (_, _, (ls, ms, cs, masters)) <- runGetOrFail (get :: Get ([(Text, Label)], [((Int, Int, Int, Int), Label)], [(Int, [(Int, (Integer, Integer))])], [(Int, Maybe Text)])) (BL.fromStrict b) ->
          Assumed
            (Map.fromList [(k, label l) | (k, l) <- ls])
            (Map.fromList [(MkSrcSpan (FileId f) x y n Unmade Nothing Nothing, label l) | ((f, x, y, n), l) <- ms])
            (Map.fromList [(i, Map.fromList [(k, (Sp x, Sp y)) | (k, (x, y)) <- m]) | (i, m) <- cs])
            (Map.fromList masters)
            (asUnplaced emptyAssumed)
    _ -> emptyAssumed
  where
    label (i, n, notation, first) = PageLabel i n (notation >>= notationNamed') first
    notationNamed' name = lookup name [(notationName x, x) | x <- notations]
