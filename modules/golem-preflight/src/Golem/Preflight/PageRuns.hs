{- | The clusters of a page for the source map, in unboxed arrays: a row for
each cluster and a table of the places in the source, whose rows from the
end of the cluster before it to its own end are its places. The runs of a
book live from the drawing to the source map, and the garbage collector
does not look into the arrays.
-}
module Golem.Preflight.PageRuns
  ( SourceRun (..),
    RunRole (..),
    PageRuns,
    packRuns,
    moveRuns,
    pageRuns,
    runCount,
    sharedRuns,
  )
where

import Data.Int (Int32)
import Data.Vector.Unboxed (Vector, (!))
import Data.Vector.Unboxed qualified as U
import Data.Word (Word8)
import Golem.Resident qualified as R
import Golem.Length (Sp (..))
import Golem.Pdf.GlyphBuf (toInt32)
import Golem.Pdf.Rect (Rect (..))
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan)

-- | The runs of a page, moved by a length on both axes: in arrays, or as they are when a number of one does not fit.
data PageRuns = Packed !Sp !Table | Listed ![SourceRun]

instance Eq PageRuns where
  a == b = pageRuns a == pageRuns b

instance Show PageRuns where
  showsPrec d = showsPrec d . pageRuns

{- | A cluster drawn, as the source map gives it (root ADR 0663): its
column from 1 when it is in one, the line of the page it is on, its
rectangle in the default user space, what it is, the places in the
source of its characters in the order of the source, and the place of
its first character when that is known.
-}
data SourceRun = SourceRun
  { srColumn :: !(Maybe Int),
    srLine :: !Int,
    srRect :: !Rect,
    srRole :: !RunRole,
    srSources :: ![SrcSpan],
    srFirst :: !(Maybe SrcSpan)
  }
  deriving stock (Eq, Show)

-- | What a cluster is: of the body, of a ruby, of a line drawn again, or generated (root ADR 0663).
data RunRole = RoleBody | RoleRuby | RoleCopy | RoleGenerated
  deriving stock (Eq, Ord, Show, Enum, Bounded)

data Table = Table
  { -- | the column, 0 for none
    tbColumn :: !(Vector Int32),
    tbLine :: !(Vector Int32),
    tbRole :: !(Vector Word8),
    tbX :: !(Vector Int32),
    tbY :: !(Vector Int32),
    tbW :: !(Vector Int32),
    tbH :: !(Vector Int32),
    -- | the row after the last of its places
    tbPlaces :: !(Vector Int32),
    -- | the place of its first character, the file -1 when it is not known
    tbFirstFile :: !(Vector Int32),
    tbFirstStart :: !(Vector Int32),
    tbFirstEnd :: !(Vector Int32),
    -- | the places, in the order of the clusters
    tbFile :: !(Vector Int32),
    tbStart :: !(Vector Int32),
    tbEnd :: !(Vector Int32)
  }

data Row = Row !Int32 !Int32 !Word8 !Int32 !Int32 !Int32 !Int32 !Place ![Place]

data Place = Place !Int32 !Int32 !Int32

packRuns :: [SourceRun] -> PageRuns
packRuns runs = maybe (foldr seq () runs `seq` Listed runs) (Packed 0 . tableOf) (traverse rowOf runs)

rowOf :: SourceRun -> Maybe Row
rowOf (SourceRun column line (Rect (Sp x) (Sp y) (Sp w) (Sp h)) role sources first) =
  Row
    <$> maybe (Just 0) positive column
    <*> toInt32 (toInteger line)
    <*> pure (fromIntegral (fromEnum role))
    <*> toInt32 x
    <*> toInt32 y
    <*> toInt32 w
    <*> toInt32 h
    <*> maybe (Just (Place (-1) 0 0)) placeOf first
    <*> traverse placeOf sources
  where
    positive n = if n > 0 then toInt32 (toInteger n) else Nothing
    placeOf (SrcSpan (FileId file) start end)
      | file < 0 = Nothing
      | otherwise = Place <$> toInt32 (toInteger file) <*> toInt32 (toInteger start) <*> toInt32 (toInteger end)

tableOf :: [Row] -> Table
tableOf rows =
  Table
    { tbColumn = each (\(Row c _ _ _ _ _ _ _ _) -> c),
      tbLine = each (\(Row _ l _ _ _ _ _ _ _) -> l),
      tbRole = each (\(Row _ _ r _ _ _ _ _ _) -> r),
      tbX = each (\(Row _ _ _ x _ _ _ _ _) -> x),
      tbY = each (\(Row _ _ _ _ y _ _ _ _) -> y),
      tbW = each (\(Row _ _ _ _ _ w _ _ _) -> w),
      tbH = each (\(Row _ _ _ _ _ _ h _ _) -> h),
      tbPlaces = U.fromListN n (drop 1 (scanl (\k (Row _ _ _ _ _ _ _ _ ps) -> k + fromIntegral (length ps)) 0 rows)),
      tbFirstFile = each (\(Row _ _ _ _ _ _ _ (Place f _ _) _) -> f),
      tbFirstStart = each (\(Row _ _ _ _ _ _ _ (Place _ a _) _) -> a),
      tbFirstEnd = each (\(Row _ _ _ _ _ _ _ (Place _ _ b) _) -> b),
      tbFile = place (\(Place f _ _) -> f),
      tbStart = place (\(Place _ a _) -> a),
      tbEnd = place (\(Place _ _ b) -> b)
    }
  where
    n = length rows
    places = concatMap (\(Row _ _ _ _ _ _ _ _ ps) -> ps) rows
    m = length places
    each :: (U.Unbox a) => (Row -> a) -> Vector a
    each f = U.fromListN n (map f rows)
    place f = U.fromListN m (map f places)

-- | The runs moved right and up by a length.
-- | Whether two are the same runs in memory, at one place: False tells nothing (proof of concept).
sharedRuns :: PageRuns -> PageRuns -> Bool
sharedRuns (Packed a t) (Packed b u) = a == b && R.samePointer t u
sharedRuns _ _ = False

moveRuns :: Sp -> PageRuns -> PageRuns
moveRuns by = \case
  Packed at table -> Packed (at + by) table
  Listed runs -> Listed (map (movedRun by) runs)

movedRun :: Sp -> SourceRun -> SourceRun
movedRun by run = let Rect x y w h = srRect run in run {srRect = Rect (x + by) (y + by) w h}

runCount :: PageRuns -> Int
runCount = \case
  Packed _ table -> U.length (tbLine table)
  Listed runs -> length runs

-- | The runs in their order, each made as it is read.
pageRuns :: PageRuns -> [SourceRun]
pageRuns = \case
  Listed runs -> runs
  Packed by table -> map (runAt by table) [0 .. U.length (tbLine table) - 1]

runAt :: Sp -> Table -> Int -> SourceRun
runAt by table i =
  SourceRun
    { srColumn = let c = tbColumn table ! i in if c == 0 then Nothing else Just (fromIntegral c),
      srLine = fromIntegral (tbLine table ! i),
      srRect = Rect (sp tbX + by) (sp tbY + by) (sp tbW) (sp tbH),
      srRole = toEnum (fromIntegral (tbRole table ! i)),
      srSources = [spanOf (tbFile table ! k) (tbStart table ! k) (tbEnd table ! k) | k <- [from .. fromIntegral (tbPlaces table ! i) - 1]],
      srFirst = let file = tbFirstFile table ! i in if file < 0 then Nothing else Just (spanOf file (tbFirstStart table ! i) (tbFirstEnd table ! i))
    }
  where
    from = if i == 0 then 0 else fromIntegral (tbPlaces table ! (i - 1))
    sp field = Sp (toInteger (field table ! i))
    spanOf file a b = mkSpan (FileId (fromIntegral file)) (fromIntegral a) (fromIntegral b)
