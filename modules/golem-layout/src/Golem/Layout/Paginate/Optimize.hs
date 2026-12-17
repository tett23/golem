{- | Dynamic programming helpers for choosing page breaks per interval
delimited by forced page breaks (root ADR 0655).
-}
module Golem.Layout.Paginate.Optimize
  ( DPNode (..),
    splitIntervals,
    dpRank,
    pruneLayer,
    pickWinner,
    solveInterval,
    spreadIndex,
    figureDistance,
    accountSpreadMismatch,
  )
where

import Data.List (minimumBy, sortOn)
import Data.Ord (comparing)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate.Types (ColumnSetAt (..), FlowAt (..), PageOptConfig (..))

-- | A state in the dynamic programming search for one interval.
data DPNode key st out = DPNode
  { dpKey :: !key,
    dpState :: !st,
    dpPages :: !Int,
    dpCost :: !Int,
    -- | shortfall choices for each page in reverse order
    dpDRev :: ![Int],
    -- | (page, d) pairs in reverse order
    dpShortfallsRev :: ![(Int, Int)],
    dpIsGreedy :: !Bool,
    dpOutRev :: ![out]
  }

-- | Comparison key: fewer pages, lower cost, then smaller d from the first page.
dpRank :: DPNode key st out -> (Int, Int, [Int])
dpRank n = (dpPages n, dpCost n, reverse (dpDRev n))

{- | Split a flow list into intervals at forced page breaks (BreakPage,
BreakRecto, BreakVerso, or BreakColumn in 1-column mode). Each pair
holds the interval's flows (including the terminating FBreak) and whether
more intervals follow.
-}
splitIntervals :: ColumnSetAt pos -> [FlowAt pos] -> [([FlowAt pos], Bool)]
splitIntervals baseSet = go (csColumns baseSet) (csColumns baseSet) []
  where
    go _ _ acc [] = [(reverse acc, False) | not (null acc)]
    go cur outer acc (f : rest) = case f of
      FSwitchColumns set -> go (csColumns set) outer (f : acc) rest
      FSetColumns _ set -> go (csColumns set) (csColumns set) (f : acc) rest
      FRestoreColumns -> go outer outer (f : acc) rest
      FBreak k
        | k /= BreakColumn || cur == 1 ->
            let hasMore = not (null rest)
             in (reverse (f : acc), hasMore) : if hasMore then go cur outer [] rest else []
      _ -> go cur outer (f : acc) rest

{- | Merge nodes with equal DP keys, keeping the best by 'dpRank', then
cap to @maxStates@ while always preserving the all-greedy (@d = 0@) path.
-}
pruneLayer :: (Eq key) => Int -> [DPNode key st out] -> [DPNode key st out]
pruneLayer maxStates nodes =
  let merged = foldl' insertMerged [] nodes
      insertMerged acc n = case break (\m -> dpKey m == dpKey n) acc of
        (before, m : after) ->
          let better = if dpRank n < dpRank m then n else m
           in -- If one is greedy and lost strictly on rank, we only drop it because
              -- the winner has the exact same future key and strictly better rank.
              before <> (better : after)
        (_, []) -> n : acc
      sorted = sortOn dpRank merged
   in if length sorted <= maxStates
        then sorted
        else
          let topN = take maxStates sorted
           in if any dpIsGreedy topN
                then topN
                else case filter dpIsGreedy sorted of
                  (g : _) -> take (maxStates - 1) sorted <> [g]
                  [] -> topN

-- | Pick the winning node from finished states.
pickWinner :: [DPNode key st out] -> DPNode key st out
pickWinner = minimumBy (comparing dpRank)

-- | Run breadth-first DP per page until all states finish the interval.
solveInterval ::
  (Eq key) =>
  Int ->
  (DPNode key st out -> ([DPNode key st out], [DPNode key st out])) ->
  DPNode key st out ->
  DPNode key st out
solveInterval maxStates expand initial = go [] [initial]
  where
    go finished [] = pickWinner finished
    go finished active =
      let expanded = map expand active
          fin' = finished <> concatMap fst expanded
          bestPages = case fin' of
            [] -> maxBound
            _ -> minimum (map dpPages fin')
          cont' = pruneLayer maxStates [n | n <- concatMap snd expanded, dpPages n < bestPages]
       in go fin' cont'

{- | Spread index of a physical page (root ADR 0656): page 1 is 0, pages
2-3 are 1, pages 4-5 are 2, and so on.
-}
spreadIndex :: Int -> Int
spreadIndex p = p `div` 2

{- | Distance of a deferred figure from its origin page to its placed page,
measured in spreads when @balanceSpreads@ is 'True' or in pages otherwise.
-}
figureDistance :: Bool -> Int -> Int -> Int
figureDistance balanceSpreads origP placedP
  | balanceSpreads = max 0 (spreadIndex placedP - spreadIndex origP)
  | otherwise = max 0 (placedP - origP)

{- | Account for spread left-right line-count mismatch across newly closed
pages in ascending page-number order, returning the updated carried left-page
line count and added cost (root ADR 0656).
-}
accountSpreadMismatch ::
  PageOptConfig ->
  Bool ->
  Int ->
  Maybe (Int, Int) ->
  [(Int, Int)] ->
  (Maybe (Int, Int), Int)
accountSpreadMismatch optCfg finished maxP prevLeft pageBodies
  | not (pocBalanceSpreads optCfg) = (Nothing, 0)
  | otherwise = foldl' step (prevLeft, 0) pageBodies
  where
    w = pocSpreadWeight optCfg
    step (leftSt, acc) (pg, linesCnt)
      | finished && pg == maxP = (Nothing, acc)
      | even pg = (Just (pg, linesCnt), acc)
      | Just (lp, lLines) <- leftSt, lp == pg - 1 = let d = lLines - linesCnt in (Nothing, acc + w * d * d)
      | otherwise = (Nothing, acc)
