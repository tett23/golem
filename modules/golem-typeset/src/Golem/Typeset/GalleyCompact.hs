{-# OPTIONS_GHC -Wwarn #-}
{-# LANGUAGE MagicHash #-}
{-# LANGUAGE UnboxedTuples #-}

{- | PoC: a compact form of 'ChapterFlowCache'. The looks, the sources of
the sizes, the sites of the leaves, the texts, the glues and the penalties
are tables of their distinct values; a line names the items of its unit by
runs of places. What is rare goes through the codec of the galley.
-}
module Golem.Typeset.GalleyCompact (Kept (..), Reads (..), Wanted (..), loadAssumed, loadUnits, saveAssumed, saveUnits, segments, trimUnits, keptBytes, unitKey, outsideSpans, insideOf) where

import Control.Exception (IOException, evaluate, onException, try)
import Control.Monad (when)
import Control.Monad.State.Strict (State, gets, modify', runState)
import Data.Binary (get, put)
import Data.Binary.Get (Get, runGetOrFail)
import Data.Binary.Put (Put, execPut, runPut)
import Data.Bits (shiftL, shiftR, testBit, xor, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Builder.Extra qualified as BE
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Unsafe qualified as BU
import Data.Either (partitionEithers)
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.Map.Strict qualified as Map
import Data.List (isPrefixOf, isSuffixOf, sortBy)
import Data.Maybe (catMaybes, isJust, listToMaybe)
import Data.Ord (Down (..), comparing)
import Data.Primitive.SmallArray (SmallArray, indexSmallArray, sizeofSmallArray, smallArrayFromListN)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (Inline, Table (..))
import Golem.Doc.Made (traverseInlineSpans)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Leaf (..), Line (..))
import Golem.Layout.Look (Look)
import Golem.Layout.Paginate.Cache (getNoteId, getSourceNode, getSrcSpan, putNoteId, putSourceNode, putSrcSpan, spanMark)
import Golem.Layout.Table (SetCell (..), SetTable (..))
import Golem.Layout.PageLabel (PageLabel (..))
import Golem.Length (Sp (..))
import Golem.Numerals.Notation (Notation (..), notations)
import Golem.Project.Style.Resolve (SizeSource)
import Golem.Syntax (FileId (..), Made (..), SourceNode (..), SrcSpan (..))
import Golem.Syntax.Span (Segment (..))
import Golem.Typeset.Flow.Types (Assumed (..), Composed (..), Frame (..), FrameKind (..), PartLine (..), Unit (..), UnitKind (..), emptyAssumed)
import Golem.Typeset.Flow.Seal (Dep (..), Trace, hash128, readTrace)
import Golem.Typeset.GalleyCache
import GHC.Exts (isTrue#, reallyUnsafePtrEquality#)
import Data.Time.Clock (getCurrentTime)
import System.Directory (createDirectoryIfMissing, getFileSize, getModificationTime, listDirectory, removeFile, renameFile, setModificationTime)
import System.IO (hClose, openBinaryTempFile)
import System.FilePath ((</>))

-- ---------------------------------------------------------------- writing

-- | The values, and the places of those with a span written out.
data Places = Places !Int !(Map.Map ByteString Int) !IntSet.IntSet

emptyTable :: Places
emptyTable = Places 0 Map.empty IntSet.empty

data W = W {wLooks :: !Places, wSizes :: !Places, wSites :: !Places, wTexts :: !Places, wSmall :: !Places, wNodes :: !Places, wFixed :: !Bool, wOwn :: !Int, wFile :: !Int, mLooks :: [(Look, Int)], mSizes :: [(SizeSource, Int)], mSites :: [([Int], Int)], mNodes :: [(SourceNode, Int)], mSmall :: [(Item, Int)]}

intern :: (W -> Places) -> (Places -> W -> W) -> ByteString -> State W Int
intern field set k = do
  Places n m f <- gets field
  case Map.lookup k m of
    Just i -> when (IntSet.member i f) (modify' (\w -> w {wFixed = True})) >> pure i
    Nothing
      | hasSpan k -> modify' (\w -> (set (Places (n + 1) (Map.insert k n m) (IntSet.insert n f)) w) {wFixed = True}) >> pure n
      | otherwise -> modify' (set (Places (n + 1) (Map.insert k n m) f)) >> pure n

hasSpan :: ByteString -> Bool
hasSpan = BS.isInfixOf (bytesOf (put spanMark))

bytesOf :: Put -> ByteString
bytesOf = small . execPut

-- | The bytes of a short value: the first buffer of 'B.toLazyByteString' is of 4 KB, and there are more values than those.
small :: B.Builder -> ByteString
small = BL.toStrict . BE.toLazyByteStringWith (BE.untrimmedStrategy 240 4000) BL.empty

-- | Whether two values are one object: the values of a unit are shared between its items.
same :: a -> a -> Bool
same !a !b = isTrue# (reallyUnsafePtrEquality# a b)

-- | The place of a value among the last ones met, or the place it is found at.
met :: (W -> [(a, Int)]) -> ([(a, Int)] -> W -> W) -> (a -> State W Int) -> a -> State W Int
met field set find !x = do
  known <- gets field
  case [i | (y, i) <- known, same x y] of
    i : _ -> pure i
    [] -> do
      i <- find x
      modify' (set (take 6 ((x, i) : known)))
      pure i

look' :: Look -> State W Int
look' = met mLooks (\m w -> w {mLooks = m}) (intern wLooks (\t w -> w {wLooks = t}) . bytesOf . putLook)

text' :: Text -> State W Int
text' t = intern wTexts (\x w -> w {wTexts = x}) (TE.encodeUtf8 t)

size' :: SizeSource -> State W Int
size' = met mSizes (\m w -> w {mSizes = m}) (intern wSizes (\t w -> w {wSizes = t}) . bytesOf . putSizeSource)

site' :: [Int] -> State W Int
site' = met mSites (\m w -> w {mSites = m}) $ \s -> do
  -- a place in the unit is from the number of the unit (odd), another one is as it is (even)
  own <- gets wOwn
  case s of
    i : rest | i == own -> (\n -> 2 * n + 1) <$> intern wSites (\t w -> w {wSites = t}) (small (ints rest))
    _ -> (2 *) <$> intern wSites (\t w -> w {wSites = t}) (small (ints s))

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
    n <- maybe (pure mempty) (fmap nat . met mNodes (\m w -> w {mNodes = m}) (node' . bytesOf . putSourceNode)) node
    own <- gets wFile
    pure (nat (maybe 0 (const 2) orig + maybe 0 (const 4) node) <> nat (if f == own then 0 else f + 1) <> nat a <> int (b - a) <> int nth <> os <> n)
  _ -> pure (nat 1 <> old (putSrcSpan x))
  where
    seg (Segment k n s) = (\bs -> nat (fromEnum k) <> int n <> bs) <$> span' s

node' :: ByteString -> State W Int
node' k = do
  Places n m f <- gets wNodes
  case Map.lookup k m of
    Just i -> pure i
    Nothing -> modify' (\w -> w {wNodes = Places (n + 1) (Map.insert k n m) f}) >> pure n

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
    pure . small $
      nat 0 <> nat flags <> sp w <> nat t <> nat l <> nat s <> nat st <> int (leafIndex (bcLeaf c)) <> int (bcAt c)
        <> src
        <> (if hasEdges then foldMap sp edges else mempty)
        <> (if null bases then mempty else nat (length bases) <> foldMap nat bases)
        <> (if bcTag c /= 0 then int (bcTag c) else mempty)
        <> (if isRare then old (putRare rare) else mempty)
  other -> (\i -> small (nat (i + 1))) <$> met mSmall (\m w -> w {mSmall = m}) (intern wSmall (\t w -> w {wSmall = t}) . bytesOf . putItem) other
  where
    bit' :: Int -> Bool -> Int
    bit' n b = if b then 1 `shiftL` n else 0

-- | A line: runs of the places of the items of the unit (n > 0, the skip from the end of the run before), and items written out (0).
line' :: SmallArray Item -> Int -> Line -> State W (Int, B.Builder)
line' own p0 l = do
  (p1, runs) <- go p0 (lineItems l)
  pure (p1, nat (length (lineItems l)) <> runs <> old (putLineRest l))
  where
    n = sizeofSmallArray own
    at i = indexSmallArray own i
    -- the items of a line are for the most part those of the unit themselves; one made again is compared
    alike q k = same (at q) k || at q == k
    go p [] = pure (p, mempty)
    go p ks@(k : more) = case [q | q <- [p .. min (n - 1) (p + 40)], same (at q) k] <> [q | q <- [p .. min (n - 1) (p + 40)], at q == k] of
      q : _ -> do
        let len = runOf q ks
        (p', b) <- go (q + len) (drop len ks)
        pure (p', nat len <> nat (q - p) <> b)
      [] -> do
        !bytes <- item' k
        (p', b) <- go p more
        pure (p', nat 0 <> B.byteString bytes <> b)
    runOf q (k : ks) | q < n, alike q k = 1 + runOf (q + 1) ks
    runOf _ _ = 0 :: Int

lines' :: SmallArray Item -> [Line] -> State W B.Builder
lines' own ls = go 0 ls (nat (length ls))
  where
    go _ [] !b = pure b
    go p (x : xs) !b = line' own p x >>= \(p', b') -> go p' xs (b <> b')

composed' :: Composed -> State W B.Builder
composed' c = do
  own <- mapM item' (cItems c)
  let n = length own
      arr = smallArrayFromListN n (cItems c)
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

-- | The definitions a unit read: of a unit composed now, or of one that was kept.
data Reads = Reading !Trace | Reads !(Set.Set Dep)

data Kept = KeptSingle !Composed | KeptBeside !(Composed, Int) | KeptTable !TableResult

-- | A unit looked for: its key, and the file and the offset it starts at.
data Wanted = Wanted {wtKey :: !ByteString, wtFile :: !Int, wtBase :: !Int, wtIndex :: !Int}

{- | The key of a sealed unit ('Golem.Typeset.Flow.Seal'): what is read of
it freely, taken apart by position; what is not in the key is a value whose
reading marks the unit, but the place in the book, which what is kept is
written from. The places in its file are from the start of the unit. With
@grouped@, a paragraph beside a figure: its rules, lists and frames are as
they are.
-}
unitKey :: ByteString -> (SrcSpan -> ByteString) -> Bool -> Maybe (Map.Map Int (Sp, Sp)) -> Map.Map Int Sp -> Unit -> Wanted
unitKey given sourceOf grouped cuts widths unit@(Unit kind _label inlines sp look _style lists marker para rules stanza source frames index _lang box _context _document columns boxes part) =
  Wanted (hash128 (bytesOf key)) f base index
  where
    SrcSpan (FileId f) base _ = sp
    -- the file of the unit is one number for all: a chapter put before it changes that of the file
    move = moveSpan f home (negate base)
    home = -1
    nowhere = SrcSpan (FileId 0) 0 0
    spansOf = concatMap (getConst . traverseInlineSpans (\x -> Const [x]))
    bare = map (runIdentity . traverseInlineSpans (const (Identity nowhere)))
    shown :: (Show a) => a -> Put
    shown = put . show
    key = do
      put given
      put (fmap (map (\(k, (Sp a, Sp b)) -> (k, a, b)) . Map.toAscList) cuts)
      put [unSp w | w <- Map.elems widths]
      putSrcSpan (move sp)
      put (sourceOf sp)
      cells <- case kind of
        UTocEntry l _ i w -> shown (l, i, w) >> pure []
        UTable t -> shown (isJust (tableCaption t), t {tableCaption = Nothing, tableHeader = map (const []) (tableHeader t), tableRows = map (map (const [])) (tableRows t)}) >> pure (tableTexts t)
        k -> putUnitKindKey k >> pure []
      let texts = inlines : maybe [] pure marker <> cells
          spans = concatMap spansOf texts
      put (length texts, isJust marker)
      mapM_ (putInlines . bare) texts
      mapM_ (putSrcSpan . move) spans
      mapM_ (put . sourceOf) (outsideSpans unit)
      putLook look
      putSizeSource source
      shown (length lists, para, stanza, box, columns, part)
      put [(n, runPut (putMathBox b)) | (n, b) <- IntMap.toAscList boxes]
      shown [if grouped then (n, moveFrame k) else (0, moveFrame k) | Frame n k _ <- frames]
      if grouped then shown (rules, lists) else pure ()
    moveFrame = \case
      FEndNote c x a b -> FEndNote c (move x) a b
      FEndNoteMore x -> FEndNoteMore (move x)
      k -> k

-- | The spans of the inlines of a unit that are not in its own span: their sources are in its key one by one.
outsideSpans :: Unit -> [SrcSpan]
outsideSpans u = filter (not . (`insideOf` uSpan u)) (concatMap (getConst . traverseInlineSpans (\x -> Const [x])) (uInlines u <> concat (uMarker u) <> cells))
  where
    cells = case uKind u of
      UTable t -> concat (tableTexts t)
      _ -> []

tableTexts :: Table -> [[Inline]]
tableTexts t = maybe id (:) (tableCaption t) (tableHeader t <> concat (tableRows t))

insideOf :: SrcSpan -> SrcSpan -> Bool
insideOf a b = spanFile a == spanFile b && spanStart a >= spanStart b && spanEnd a <= spanEnd b

-- | The spans in the file f moved by d, in the file to.
moveSpan :: Int -> Int -> Int -> SrcSpan -> SrcSpan
moveSpan f to d x@(MkSrcSpan (FileId g) a b nth made orig node)
  | d == 0 && f == to = x
  | otherwise =
      let !k = if f == g then d else 0
       in MkSrcSpan (FileId (if f == g then to else g)) (a + k) (b + k) nth (moveMade made) (map (\(Segment c n s) -> Segment c n (moveSpan f to d s)) <$> orig) (moveNode f to d <$> node)
  where
    moveMade = \case
      Unmade -> Unmade
      Borrowed s -> Borrowed (moveSpan f to d s)
      Placeless s -> Placeless (moveSpan f to d s)

moveNode :: Int -> Int -> Int -> SourceNode -> SourceNode
moveNode f to d (SourceNode path s) = SourceNode path (moveSpan f to d s)

-- | The files of the units kept of a document, by the name of the document, the newest first, with their sizes.
segments :: FilePath -> ByteString -> IO [FilePath]
segments cacheDir doc = do
  names <- either (const [] :: IOException -> [FilePath]) id <$> try (listDirectory (cacheDir </> "flow"))
  timed <- mapM (\n -> either (const Nothing :: IOException -> Maybe a) (Just . (,cacheDir </> "flow" </> n)) <$> try (getModificationTime (cacheDir </> "flow" </> n))) [n | n <- names, (named doc <> "-") `isPrefixOf` n, ".units" `isSuffixOf` n]
  pure (map snd (sortBy (comparing (Down . fst)) (catMaybes timed)))

named :: ByteString -> String
named = concatMap (\w -> [digit (w `shiftR` 4), digit (w .&. 15)]) . BS.unpack . BS.take 8
  where
    digit n = toEnum (fromIntegral n + if n < 10 then 48 else 87)

-- | The first bytes of a file: the form of the units kept, and the hash of the rest.
form :: ByteString
form = "golem units 1\n"

{- | What is kept of units, written: the bytes are made before the trace of
a unit is read, so that all of it was evaluated. A unit that read a value
outside its key is left out. A unit equal to one before it in the same
document is written once. With files to replace, those are removed once the
new one is there.
-}
saveUnits :: FilePath -> ByteString -> [FilePath] -> (Dep -> ByteString) -> [(Wanted, Reads, Kept)] -> IO ()
saveUnits _ _ _ _ [] = pure ()
saveUnits cacheDir doc replaced hashOf units = do
  let one w0 (Wanted key f base index, reads', kept) = do
        let (b, w1) = runState (kept' kept) (unitState w0 f index)
            !bytes = build b
            fixed = hasSpan bytes || wFixed w1
        (deps, out) <- case reads' of
          Reading trace -> readTrace trace
          Reads deps -> pure (deps, Nothing)
        let !made = B.byteString key <> nat (fromEnum fixed) <> nat f <> nat base
        pure $ case out of
          Just _ -> (w0, Nothing)
          Nothing -> (w1, Just (made, deps, raw bytes))
      go w seen acc = \case
        [] -> pure (w, reverse acc)
        x@(k, _, _) : more
          | Set.member (wtKey k) seen -> go w seen acc more
          | otherwise -> one w x >>= \(w', y) -> go w' (Set.insert (wtKey k) seen) (maybe acc (: acc) y) more
      table (Places n m _) = nat n <> foldMap raw (Map.elems (Map.fromList [(i, k) | (k, i) <- Map.toList m]))
  _ <- try @IOException $ do
    (w1, body) <- go emptyState Set.empty [] units
    if null body
      then pure ()
      else do
        let dir = cacheDir </> "flow"
            sets = Map.fromList (zip (Set.toList (Set.fromList [d | (_, d, _) <- body])) [0 ..])
            set ds = nat (Set.size ds) <> foldMap (\d@(Dep a c n') -> nat (2 * fromEnum a + fromEnum c) <> raw (TE.encodeUtf8 n') <> B.byteString (hashOf d)) (Set.toList ds)
            !content = build (foldMap table [wLooks w1, wSizes w1, wSites w1, wTexts w1, wNodes w1, wSmall w1] <> nat (Map.size sets) <> foldMap set (Map.keys sets) <> nat (length body) <> foldMap (\(a, d, b) -> a <> nat (sets Map.! d) <> b) body)
            !sum' = hash128 content
            path = dir </> (named doc <> "-" <> named sum' <> ".units")
        createDirectoryIfMissing True dir
        -- a name of its own: another golem may write the same
        (temporary, h) <- openBinaryTempFile dir "writing.tmp"
        (BS.hPut h (form <> sum') >> BS.hPut h content >> hClose h >> renameFile temporary path) `onException` (hClose h >> removeFile temporary)
        mapM_ (\p -> when (p /= path) (removeQuietly p)) replaced
  pure ()

removeQuietly :: FilePath -> IO ()
removeQuietly p = either (const () :: IOException -> ()) id <$> try (removeFile p)

emptyState :: W
emptyState = W emptyTable emptyTable emptyTable emptyTable emptyTable emptyTable False 0 0 [] [] [] [] []

unitState :: W -> Int -> Int -> W
unitState w f index = w {wFixed = False, wOwn = index, wFile = f, mLooks = [], mSizes = [], mSites = [], mNodes = [], mSmall = []}

kept' :: Kept -> State W B.Builder
kept' = \case
  KeptSingle c -> (nat 0 <>) <$> composed' c
  KeptBeside (c, k) -> (\b -> nat 1 <> b <> int k) <$> composed' c
  KeptTable r -> (nat 2 <>) <$> table' r

-- | The bytes of one unit with its tables: two compositions with the same bytes are read as the same.
keptBytes :: Wanted -> Kept -> ByteString
keptBytes (Wanted _ f _ index) k =
  let (b, w) = runState (kept' k) (unitState emptyState f index)
   in build (b <> foldMap (\(Places _ m _) -> foldMap (\(x, i) -> raw x <> nat i) (Map.toAscList m)) [wLooks w, wSizes w, wSites w, wTexts w, wNodes w, wSmall w])

{- | The files used last kept, up to a number of bytes: the others are
removed, those left by a golem that was stopped too.
-}
trimUnits :: FilePath -> Integer -> IO ()
trimUnits cacheDir most = do
  let dir = cacheDir </> "flow"
  names <- either (const [] :: IOException -> [FilePath]) id <$> try (listDirectory dir)
  files <- catMaybes <$> mapM (\n -> either (const Nothing :: IOException -> Maybe a) Just <$> try ((\t s -> (t, s, dir </> n)) <$> getModificationTime (dir </> n) <*> getFileSize (dir </> n))) names
  let newest = sortBy (comparing (\(t, _, _) -> Down t)) files
      sizes = drop 1 (scanl (\n (_, s, _) -> n + s) 0 newest)
  mapM_ removeQuietly [p | ((_, _, p), upTo) <- zip newest sizes, upTo > most]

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

data T = T !(SmallArray Look) !(SmallArray SizeSource) !(SmallArray [Int]) !(SmallArray Text) !(SmallArray SourceNode) !(SmallArray Item) !Int !Int !Int [Int]

rSpan :: SmallArray SourceNode -> Int -> Int -> R SrcSpan
rSpan nodes file delta =
  rNat >>= \case
    1 -> rOld getSrcSpan
    flags -> do
      f0 <- rNat
      a0 <- rNat
      let !f = if f0 == 0 then file else f0 - 1
          !a = if f0 == 0 then a0 + delta else a0
      len <- rInt
      nth <- rInt
      orig <- if testBit flags 1 then Just <$> rMany ((\k n x -> Segment (toEnum k) n x) <$> rNat <*> rInt <*> rSpan nodes file delta) else pure Nothing
      node <- if testBit flags 2 then (\i -> let !x = indexSmallArray nodes i in Just x) <$> rNat else pure Nothing
      pure $! MkSrcSpan (FileId f) a (a + len) nth Unmade orig node

rItem :: T -> R Item
rItem (T looks sizes sites texts nodes small file delta own own0) =
  rNat >>= \case
    0 -> do
      flags <- rNat
      w <- rSp
      t <- rNat
      l <- rNat
      s <- rNat
      st <- rNat
      li <- rInt
      at0 <- rInt
      src <- rSpan nodes file delta
      -- the place of the first character is an offset in the file of the source
      let !at = if at0 >= 0 && spanFile src == FileId file then at0 + delta else at0
      (e1, e2, e3, e4, e5, e6) <- if testBit flags 1 then (,,,,,) <$> rSp <*> rSp <*> rSp <*> rSp <*> rSp <*> rSp else pure (0, 0, 0, 0, 0, 0)
      bases <- if testBit flags 2 then rMany (indexSmallArray looks <$> rNat) else pure []
      tag <- if testBit flags 5 then rInt else pure 0
      (mk, wa, inn, ma) <- if testBit flags 4 then rOld getRare else pure (Nothing, Nothing, Nothing, Nothing)
      let !tx = indexSmallArray texts t
          !lk = indexSmallArray looks l
          !sz = indexSmallArray sizes s
          !si = case indexSmallArray sites (st `div` 2) of
            place
              | even st -> place
              | [0] <- place -> own0
              | otherwise -> own : place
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

{- | The units looked for that are kept, by the numbers they are looked for
under, with the definitions they read, which are the same now. A file that is not whole, or of
another form, is removed and its units are composed again. A file that
gave a unit is marked as used.
-}
loadUnits :: [FilePath] -> (Dep -> Maybe ByteString) -> [(Int, Wanted)] -> IO [(Int, (Kept, Set.Set Dep))]
loadUnits files hashOf = go files
  where
    go _ [] = pure []
    go [] _ = pure []
    go (path : more) left = do
      res <- try @IOException (BS.readFile path)
      let whole = [body | Right b <- [res], Just rest <- [BS.stripPrefix form b], let (sum', body) = BS.splitAt 16 rest, BS.length sum' == 16, hash128 body == sum']
      case whole of
        [] -> removeQuietly path >> go more left
        body : _ -> do
          let (tables, kept) = run directory body
              (found, rest) = partitionEithers [maybe (Right x) (Left . (i,)) (hit kept w) | x@(i, w) <- left]
              ts = Map.fromList [(p, tables p) | (_, (p, _, _)) <- found]
          here <- mapM (\(i, (p, deps, f)) -> (i,) . (,deps) <$> evaluate (f (ts Map.! p))) found
          if null found then pure () else either (const () :: IOException -> ()) id <$> try (getCurrentTime >>= setModificationTime path)
          (here <>) <$> go more rest
    hit units (Wanted key f base index) =
      listToMaybe
        [ ((f0, f, base - base0), deps, \(T a b c d e g h i _ _) -> run (rKept (T a b c d e g h i index [index, 0])) bytes)
        | (fixed, f0, base0, (valid, deps), bytes) <- Map.findWithDefault [] key units,
          valid,
          not (fixed && (f0 /= f || base0 /= base))
        ]
    rKept :: T -> R Kept
    rKept t =
      rNat >>= \case
        0 -> KeptSingle <$> rComposed t
        1 -> (\c k -> KeptBeside (c, k)) <$> rComposed t <*> rInt
        _ -> KeptTable <$> rTable t
    table g = rArray (rOld g)
    directory = do
      looks <- table getLook
      sizes <- table getSizeSource
      sites <- rArray (run (rMany rInt) <$> rRaw)
      texts <- rArray (TE.decodeUtf8 . BS.copy <$> rRaw)
      nodes <- table getSourceNode
      small' <- table getItem
      sets <- rArray ((\ds -> (and [hashOf d == Just h | (d, h) <- ds], Set.fromList (map fst ds))) <$> rMany ((\a name h -> (Dep (a >= 2) (odd a) (TE.decodeUtf8 (BS.copy name)), h)) <$> rNat <*> rRaw <*> rTake 16))
      let moved (f0, f, d) = T looks sizes sites texts (if d == 0 && f0 == f then nodes else fmap (moveNode f0 f d) nodes) small' f d 0 []
      units <- rMany ((\key fixed f base set bytes -> (key, [(fixed /= 0, f, base, indexSmallArray sets set, bytes)])) <$> rTake 16 <*> rNat <*> rNat <*> rNat <*> rNat <*> rRaw)
      pure (moved, Map.fromListWith (flip (<>)) units)

rTake :: Int -> R ByteString
rTake n = R (\b i -> (# BU.unsafeTake n (BU.unsafeDrop i b), i + n #))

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
