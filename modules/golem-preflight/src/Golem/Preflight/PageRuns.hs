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
    bodyLines,
  )
where

import Control.Monad.ST (ST, runST)
import Data.Int (Int32)
import Data.Vector.Unboxed (Vector, (!))
import Data.Vector.Unboxed qualified as U
import Data.Vector.Unboxed.Mutable qualified as M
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

{- | The rows of the clusters, 'rowSize' numbers each - the column (0 for
none), the line, the role, the rectangle, the place of the first character
(the file -1 when it is not known) and the number of places up to its last
one - and the places, 'placeSize' numbers each: the file, the start, the end.
-}
data Table = Table !(Vector Int32) !(Vector Int32)

rowSize, placeSize :: Int
rowSize = 11
placeSize = 3

{- | The runs in the arrays, each written as it comes so that none of them
stays; as they are when a number of one does not fit.
-}
packRuns :: [SourceRun] -> PageRuns
packRuns runs = maybe (foldr seq () runs `seq` Listed runs) (Packed 0) packed
  where
    packed = runST $ do
      rows <- M.unsafeNew (256 * rowSize)
      places <- M.unsafeNew (256 * placeSize)
      fill rows places 0 0 runs

fill :: M.MVector s Int32 -> M.MVector s Int32 -> Int -> Int -> [SourceRun] -> ST s (Maybe Table)
fill rows places !r !p = \case
  [] -> Just <$> (Table <$> frozen r rows <*> frozen p places)
  SourceRun column line (Rect (Sp x) (Sp y) (Sp w) (Sp h)) role sources first : rest
    | Just c <- maybe (Just 0) positive column,
      Just l <- toInt32 (toInteger line),
      Just x32 <- toInt32 x,
      Just y32 <- toInt32 y,
      Just w32 <- toInt32 w,
      Just h32 <- toInt32 h,
      all fits first,
      all fits sources -> do
        rows' <- room r rowSize rows
        places' <- writePlaces places p sources
        let p' = p + placeSize * length sources
            (f, a, b) = maybe (-1, 0, 0) numbers first
            put k = M.unsafeWrite rows' (r + k)
        put 0 c
        put 1 l
        put 2 (fromIntegral (fromEnum role))
        put 3 x32
        put 4 y32
        put 5 w32
        put 6 h32
        put 7 f
        put 8 a
        put 9 b
        put 10 (fromIntegral (p' `div` placeSize))
        fill rows' places' (r + rowSize) p' rest
    | otherwise -> pure Nothing
  where
    positive n = if n > 0 then toInt32 (toInteger n) else Nothing
    fits (SrcSpan (FileId file) start end) = inRange file && inRange start && inRange end
    inRange n = n >= 0 && n <= fromIntegral (maxBound :: Int32)

frozen :: Int -> M.MVector s Int32 -> ST s (Vector Int32)
frozen n v = U.freeze (M.take n v)

writePlaces :: M.MVector s Int32 -> Int -> [SrcSpan] -> ST s (M.MVector s Int32)
writePlaces places !p = \case
  [] -> pure places
  sp : rest -> do
    places' <- room p placeSize places
    let (f, a, b) = numbers sp
    M.unsafeWrite places' p f
    M.unsafeWrite places' (p + 1) a
    M.unsafeWrite places' (p + 2) b
    writePlaces places' (p + placeSize) rest

numbers :: SrcSpan -> (Int32, Int32, Int32)
numbers (SrcSpan (FileId file) start end) = (fromIntegral file, fromIntegral start, fromIntegral end)

-- | The array with room for some more numbers after the first ones.
room :: Int -> Int -> M.MVector s Int32 -> ST s (M.MVector s Int32)
room used more v
  | used + more <= M.length v = pure v
  | otherwise = M.unsafeGrow v (M.length v)

-- | The runs moved right and up by a length.
moveRuns :: Sp -> PageRuns -> PageRuns
moveRuns by = \case
  Packed at table -> Packed (at + by) table
  Listed runs -> Listed (map (movedRun by) runs)

movedRun :: Sp -> SourceRun -> SourceRun
movedRun by run = let Rect x y w h = srRect run in run {srRect = Rect (x + by) (y + by) w h}

runCount :: PageRuns -> Int
runCount = \case
  Packed _ (Table rows _) -> U.length rows `div` rowSize
  Listed runs -> length runs

-- | The runs in their order, each made as it is read.
pageRuns :: PageRuns -> [SourceRun]
pageRuns = \case
  Listed runs -> runs
  Packed by table@(Table rows _) -> map (runAt by table) [0, rowSize .. U.length rows - 1]

-- | The lines of the runs of the body, in the order of the runs.
bodyLines :: PageRuns -> [Int]
bodyLines = \case
  Listed runs -> [srLine r | r <- runs, srRole r == RoleBody]
  Packed _ (Table rows _) -> [fromIntegral (rows ! (r + 1)) | r <- [0, rowSize .. U.length rows - 1], rows ! (r + 2) == fromIntegral (fromEnum RoleBody)]

runAt :: Sp -> Table -> Int -> SourceRun
runAt by (Table rows places) r =
  SourceRun
    { srColumn = let c = at 0 in if c == 0 then Nothing else Just (fromIntegral c),
      srLine = fromIntegral (at 1),
      srRect = Rect (sp 3 + by) (sp 4 + by) (sp 5) (sp 6),
      srRole = toEnum (fromIntegral (at 2)),
      srSources = [spanOf (places ! k) (places ! (k + 1)) (places ! (k + 2)) | k <- [placeSize * from, placeSize * from + placeSize .. placeSize * fromIntegral (at 10) - 1]],
      srFirst = let file = at 7 in if file < 0 then Nothing else Just (spanOf file (at 8) (at 9))
    }
  where
    at k = rows ! (r + k)
    from = if r == 0 then 0 else fromIntegral (rows ! (r - 1)) :: Int
    sp k = Sp (toInteger (at k))
    spanOf file a b = mkSpan (FileId (fromIntegral file)) (fromIntegral a) (fromIntegral b)
