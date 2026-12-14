{-# LANGUAGE PatternSynonyms #-}

module Golem.Syntax.Span
  ( FileId (..),
    SrcSpan (SrcSpan, spanFile, spanStart, spanEnd, spanOrigins, spanSourceNode),
    AnchorStep (..),
    SourceNode (..),
    SegmentKind (..),
    Segment (..),
    withOrigins,
    textSegments,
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

import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE

{- | Identifies a source file. Ids are assigned in a deterministic order
(manifest order, then first reference), never per run.
-}
newtype FileId = FileId Int
  deriving stock (Eq, Ord, Show)

-- | A CST kind and its zero-based index among siblings of that kind.
data AnchorStep = AnchorStep
  { anchorKind :: !Text,
    anchorIndex :: !Int
  }
  deriving stock (Eq, Show)

-- | The path from the root to the CST node that contains a written token.
data SourceNode = SourceNode
  { sourceNodePath :: ![AnchorStep],
    sourceNodeSpan :: !SrcSpan
  }
  deriving stock (Eq, Show)

{- | A half-open UTF-8 byte range. In-memory text origins and the containing
CST node do not participate in comparisons, display or wire encoding.
-}
data SrcSpan = MkSrcSpan
  { spanFile :: !FileId,
    spanStart :: !Int,
    spanEnd :: !Int,
    spanOrigins :: !(Maybe [Segment]),
    spanSourceNode :: !(Maybe SourceNode)
  }

-- | A span of the range alone.
pattern SrcSpan :: FileId -> Int -> Int -> SrcSpan
pattern SrcSpan f s e <- MkSrcSpan f s e _ _
  where
    SrcSpan f s e = MkSrcSpan f s e Nothing Nothing

{-# COMPLETE SrcSpan #-}

instance Eq SrcSpan where
  a == b = (spanFile a, spanStart a, spanEnd a) == (spanFile b, spanStart b, spanEnd b)

instance Ord SrcSpan where
  compare a b = compare (spanFile a, spanStart a, spanEnd a) (spanFile b, spanStart b, spanEnd b)

-- | As the derived instance of the record of the range alone.
instance Show SrcSpan where
  showsPrec d sp =
    showParen (d >= 11) $
      showString "SrcSpan {spanFile = "
        . shows (spanFile sp)
        . showString ", spanStart = "
        . shows (spanStart sp)
        . showString ", spanEnd = "
        . shows (spanEnd sp)
        . showString "}"

-- | Keep the range and its containing CST node, without a table.
withoutOrigins :: SrcSpan -> SrcSpan
withoutOrigins sp = sp {spanOrigins = Nothing}

{- | The kinds of the segments of the table of the origins of a text (root
ADR 0609 and root ADR 0663): characters written as they are, each mapped to its own bytes;
one character made of one token, such as an escape, mapped to the whole
token; and characters without a token, each mapped to the range of the
node that holds them.
-}
data SegmentKind = OneToOneSegment | TokenSegment | NodeSegment
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | A segment: its kind, the number of its characters and its range.
data Segment = Segment
  { segKind :: !SegmentKind,
    segCount :: !Int,
    segSpan :: !SrcSpan
  }
  deriving stock (Eq, Show)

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
textSegments sp t = fromMaybe [Segment NodeSegment n (withoutOrigins sp) | let n = T.length t, n > 0] (fittingSegments sp t)

-- | The table a span carries when it fits the text.
fittingSegments :: SrcSpan -> Text -> Maybe [Segment]
fittingSegments sp t = case spanOrigins sp of
  Just segs | fits segs (T.unpack t) -> Just segs
  _ -> Nothing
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
  deriving stock (Eq, Show)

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
