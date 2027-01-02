{-# LANGUAGE PatternSynonyms #-}

module Golem.Syntax.Span
  ( FileId (..),
    SrcSpan (MkSrcSpan, SrcSpan, spanFile, spanStart, spanEnd, spanNth, spanMade, spanOrigins, spanSourceNode),
    Made (..),
    madeBy,
    plainSpan,
    AnchorStep (..),
    SourceNode (..),
    SegmentKind (..),
    Segment (..),
    withOrigins,
    textSegments,
    charSpans,
    originSpan,
    sourceCharacters,
    tracedCharacters,
    joinOrigins,
    cutOrigins,
    verbatimOrigins,
    tokenOrigins,
    sliceOrigins,
    mkSpan,
    spanLength,
    spanContains,
    FileTable,
    emptyFileTable,
    registerFile,
    lookupPath,
    fileTableEntries,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Syntax.SameKey (SameKey)

{- | Identifies a source file. Ids are assigned in a deterministic order
(manifest order, then first reference), never per run.
-}
newtype FileId = FileId Int
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | A half-open byte range in the UTF-8 encoding of a file, with the order of a
node among the nodes at that range ('spanNth', root ADR 0810), 0 but where the
assembly told several apart. The order takes part in equality and order, and no
output has it.

Three things ride with a span outside its range (root ADR 0609, root ADR 0663),
and none takes part in equality, order or 'Show', so the comparison of the IR
and every output leave them out: whether a node a filter made has a range of
its own ('spanMade'), the table of the origins of the characters of a text
('spanOrigins'), and the containing CST node ('spanSourceNode').
-}

-- | A CST kind and its zero-based index among siblings of that kind.
data AnchorStep = AnchorStep
  { anchorKind :: !Text,
    anchorIndex :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The path from the root to the CST node that contains a written token.
data SourceNode = SourceNode
  { sourceNodePath :: ![AnchorStep],
    sourceNodeSpan :: !SrcSpan
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data SrcSpan = MkSrcSpan
  { spanFile :: !FileId,
    spanStart :: !Int,
    spanEnd :: !Int,
    -- | the order among the nodes at one range, from 0 (root ADR 0810)
    spanNth :: !Int,
    spanMade :: !Made,
    spanOrigins :: !(Maybe [Segment]),
    spanSourceNode :: !(Maybe SourceNode)
  }
  deriving stock (Generic)
  deriving anyclass (NFData, SameKey)

-- | A span of the range alone.
pattern SrcSpan :: FileId -> Int -> Int -> SrcSpan
pattern SrcSpan f s e <- MkSrcSpan f s e _ _ _ _
  where
    SrcSpan f s e = MkSrcSpan f s e 0 Unmade Nothing Nothing

{-# COMPLETE SrcSpan #-}

instance Eq SrcSpan where
  a == b = (spanFile a, spanStart a, spanEnd a, spanNth a) == (spanFile b, spanStart b, spanEnd b, spanNth b)

instance Ord SrcSpan where
  compare a b = compare (spanFile a, spanStart a, spanEnd a, spanNth a) (spanFile b, spanStart b, spanEnd b, spanNth b)

-- | As the derived instance of the record of the range alone, with the order when it is not 0.
instance Show SrcSpan where
  showsPrec d sp =
    showParen (d >= 11) $
      showString "SrcSpan {spanFile = "
        . shows (spanFile sp)
        . showString ", spanStart = "
        . shows (spanStart sp)
        . showString ", spanEnd = "
        . shows (spanEnd sp)
        . (if spanNth sp == 0 then id else showString ", spanNth = " . shows (spanNth sp))
        . showString "}"

{- | Where the range of a node a filter made comes from (root ADR 0609):
the range of a node of the manuscript ('Unmade'), one borrowed from the
nearest node with a range of its own, with the construction position of
the node ('Borrowed'), or none at all, the top of the file, with the
construction position ('Placeless'). A diagnostic at a borrowed range
names the construction position as its related position; one at a
placeless node is put at the construction position.
-}
data Made = Unmade | Borrowed !SrcSpan | Placeless !SrcSpan
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | The construction position of a node a filter made, Nothing for a node with a range of its own.
madeBy :: SrcSpan -> Maybe SrcSpan
madeBy sp = case spanMade sp of
  Unmade -> Nothing
  Borrowed c -> Just c
  Placeless c -> Just c

-- | The range alone, without what rides with it.
plainSpan :: SrcSpan -> SrcSpan
plainSpan (SrcSpan f s e) = SrcSpan f s e

{- | The kinds of the segments of the table of the origins of a text (root
ADR 0609): characters written as they are, each mapped to its own bytes;
one character made of one token, such as an escape, mapped to the whole
token; and characters without a token, each mapped to the range of the
node that holds them.
-}
data SegmentKind = OneToOneSegment | TokenSegment | NodeSegment
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData, SameKey)

-- | A segment: its kind, the number of its characters and its range.
data Segment = Segment
  { segKind :: !SegmentKind,
    segCount :: !Int,
    segSpan :: !SrcSpan
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

withoutOrigins :: SrcSpan -> SrcSpan
withoutOrigins sp = sp {spanOrigins = Nothing}

-- | The span with the table of the origins of a text.
withOrigins :: [Segment] -> SrcSpan -> SrcSpan
withOrigins segs sp = sp {spanOrigins = Just segs}

{- | The table of the origins of a text at a span: the table the span
carries when it fits the text, otherwise one segment of the node, the
span itself. A table fits when its counts add up to the length of the
text, each count is above 0, a token has one character and each segment
written as it is covers the bytes of its characters.
-}
textSegments :: SrcSpan -> Text -> [Segment]
textSegments sp t = case spanOrigins sp of
  Just segs | fits segs (T.unpack t) -> segs
  _ -> [Segment NodeSegment n (withoutOrigins sp) | let n = T.length t, n > 0]
  where
    fits [] cs = null cs
    fits (Segment k n s : rest) cs
      | n < 1 || length here /= n = False
      | k == TokenSegment && n /= 1 = False
      | k == OneToOneSegment && utf8Length here /= spanLength s = False
      | otherwise = fits rest more
      where
        (here, more) = splitAt n cs

utf8Length :: String -> Int
utf8Length = BS.length . TE.encodeUtf8 . T.pack

-- | The range each character of a text maps to, in order.
charSpans :: SrcSpan -> Text -> [SrcSpan]
charSpans sp t = go (textSegments sp t) (T.unpack t)
  where
    go [] _ = []
    go (Segment k n s : rest) cs =
      let (here, more) = splitAt n cs
          mine = case k of
            OneToOneSegment ->
              let starts = scanl (+) (spanStart s) (map (utf8Length . pure) here)
               in zipWith (SrcSpan (spanFile s)) starts (drop 1 starts)
            _ -> replicate n (plainSpan s)
       in mine <> go rest more

{- | What @Inline.spanOf@ gives for a text at a span (root ADR 0609): the
range from the least start to the greatest end of the ranges characters
@s@ to @e - 1@ map to; for @s == e@, the range of length 0 at the start
of character @s@, at the end of the last character when @s@ is the
length, or at the start of the span for an empty text. Nothing when @s@
is after @e@ or @e@ is past the end.
-}
originSpan :: SrcSpan -> Text -> Int -> Int -> Maybe SrcSpan
originSpan sp t s e
  | s < 0 || s > e || e > n = Nothing
  | s == e = Just point
  | otherwise = case take (e - s) (drop s cs) of
      xs@(x : _) -> Just (SrcSpan (spanFile x) (minimum (map spanStart xs)) (maximum (map spanEnd xs)))
      [] -> Nothing
  where
    n = T.length t
    cs = charSpans sp t
    point
      | s < n, x : _ <- drop s cs = SrcSpan (spanFile x) (spanStart x) (spanStart x)
      | n > 0, x : _ <- reverse cs = SrcSpan (spanFile x) (spanEnd x) (spanEnd x)
      | otherwise = SrcSpan (spanFile sp) (spanStart sp) (spanStart sp)

{- | A span of a text written as it is in the source: the bytes of its
range are those of the text, so each character maps to its own bytes. A
span that has a table, or whose range is not the text, is as it is.
-}
verbatimOrigins :: SrcSpan -> Text -> SrcSpan
verbatimOrigins sp t
  | Nothing <- spanOrigins sp,
    BS.length (TE.encodeUtf8 t) == spanLength sp =
      withOrigins [Segment OneToOneSegment (T.length t) (withoutOrigins sp) | not (T.null t)] sp
  | otherwise = sp

-- | The span of the one character an escape such as @\\#@ makes: it maps to the whole token.
tokenOrigins :: SrcSpan -> SrcSpan
tokenOrigins sp = withOrigins [Segment TokenSegment 1 (withoutOrigins sp)] sp

{- | Original byte ranges in scalar-value order, with their containing
CST nodes. A text run can mix original characters and generated ones.
-}
sourceCharacters :: SrcSpan -> Text -> [Maybe SrcSpan]
sourceCharacters sp t = charactersOf (textSegments sp t) t

{- | 'sourceCharacters' when the span carries a table that fits the text,
nothing when it does not: the origins of its characters are not known
(root ADR 0663).
-}
tracedCharacters :: SrcSpan -> Text -> Maybe [Maybe SrcSpan]
tracedCharacters sp t = (`charactersOf` t) <$> fittingSegments sp t
  where
    fittingSegments s txt = case spanOrigins s of
      Just segs | fits segs (T.unpack txt) -> Just segs
      _ -> Nothing
    fits [] cs = null cs
    fits (Segment k n s : rest) cs
      | n < 1 || length here /= n = False
      | k == TokenSegment && n /= 1 = False
      | k == OneToOneSegment && utf8Length here /= spanLength s = False
      | otherwise = fits rest more
      where
        (here, more) = splitAt n cs

charactersOf :: [Segment] -> Text -> [Maybe SrcSpan]
charactersOf segments t = go segments (T.unpack t)
  where
    go [] _ = []
    go (Segment k n s : rest) cs =
      let (here, more) = splitAt n cs
          mine
            | Nothing <- spanSourceNode s = replicate n Nothing
            | k == OneToOneSegment =
                let starts = scanl (+) (spanStart s) (map (utf8Length . pure) here)
                 in zipWith (\a b -> Just (s {spanStart = a, spanEnd = b})) starts (drop 1 starts)
            | k == TokenSegment = replicate n (Just s)
            | otherwise = replicate n Nothing
       in mine <> go rest more

-- | Move the tables into a combined text span when any input is tracked.
joinOrigins :: [(SrcSpan, Text)] -> SrcSpan -> SrcSpan
joinOrigins pieces target
  | any (isJust . spanOrigins . fst) pieces =
      withOrigins (concatMap (uncurry textSegments) pieces) target
  | otherwise = target

-- | Keep the diagnostic range chosen by the caller and the indicated characters.
cutOrigins :: SrcSpan -> Text -> Int -> Int -> SrcSpan -> SrcSpan
cutOrigins old text from to target =
  target {spanOrigins = spanOrigins (sliceOrigins old text from to)}

{- | The span of the characters @from@ to @to - 1@ of a text cut from it:
the range of the text, with the part of its table those characters map to.
-}
sliceOrigins :: SrcSpan -> Text -> Int -> Int -> SrcSpan
sliceOrigins sp t from to
  | Nothing <- spanOrigins sp = sp
  | otherwise = withOrigins (go (textSegments sp t) (T.unpack t) 0) sp
  where
    go [] _ _ = []
    go (Segment k n s : rest) cs i =
      let (here, more) = splitAt n cs
          lo = max from i
          hi = min to (i + n)
          piece
            | lo >= hi = []
            | k == OneToOneSegment =
                let before = utf8Length (take (lo - i) here)
                    inside = utf8Length (take (hi - lo) (drop (lo - i) here))
                    start = spanStart s + before
                 in [Segment OneToOneSegment (hi - lo) (s {spanStart = start, spanEnd = start + inside})]
            | otherwise = [Segment k (hi - lo) s]
       in piece <> go rest more (i + n)

mkSpan :: FileId -> Int -> Int -> SrcSpan
mkSpan f s e
  | s < 0 || e < s = error ("mkSpan: invalid range " <> show (s, e))
  | otherwise = SrcSpan f s e

spanLength :: SrcSpan -> Int
spanLength sp = spanEnd sp - spanStart sp

-- | Whether the first span contains the second one.
spanContains :: SrcSpan -> SrcSpan -> Bool
spanContains outer inner =
  spanFile outer == spanFile inner
    && spanStart outer <= spanStart inner
    && spanEnd inner <= spanEnd outer

{- | Bidirectional mapping between file ids and normalised paths
relative to the project root.
-}
data FileTable = FileTable
  { ftNext :: !Int,
    ftByPath :: !(Map FilePath FileId),
    ftById :: !(Map FileId FilePath)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

emptyFileTable :: FileTable
emptyFileTable = FileTable 0 Map.empty Map.empty

-- | Registers a path, returning the existing id if already present.
registerFile :: FilePath -> FileTable -> (FileId, FileTable)
registerFile path ft = case Map.lookup path (ftByPath ft) of
  Just fid -> (fid, ft)
  Nothing ->
    let fid = FileId (ftNext ft)
     in ( fid,
          FileTable
            { ftNext = ftNext ft + 1,
              ftByPath = Map.insert path fid (ftByPath ft),
              ftById = Map.insert fid path (ftById ft)
            }
        )

lookupPath :: FileId -> FileTable -> Maybe FilePath
lookupPath fid = Map.lookup fid . ftById

-- | Entries in id order.
fileTableEntries :: FileTable -> [(FileId, FilePath)]
fileTableEntries = Map.toAscList . ftById
