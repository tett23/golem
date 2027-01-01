{- | Dynamic programming helpers for choosing page breaks per interval
delimited by forced page breaks (root ADR 0655).
-}
module Golem.Layout.Paginate.Optimize
  ( DPNode (..),
    splitIntervals,
    lastFilledPage,
    dpRank,
    pruneLayer,
    pickWinner,
    DPRank,
    noRank,
    leastRank,
    mayRankBefore,
    solveInterval,
    solveLayers,
    shortfallsToTry,
    spreadIndex,
    figureDistance,
    accountClosedPageCosts,
    losesRule,
  )
where

import Data.List (minimumBy, sortOn)
import Data.Map.Strict qualified as Map
import Data.Ord (Down (..), comparing)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate.Decide (startsRecto)
import Golem.Layout.Paginate.Types (ColumnSetAt (..), FlowAt (..), PageOptConfig (..), PageOutAt (..), PlacedRule (..))

-- | A state in the dynamic programming search for one interval.
data DPNode key st out = DPNode
  { dpKey :: !key,
    dpState :: !st,
    dpPages :: !Int,
    dpCost :: !Int,
    -- | last filled page and its empty lines and spread mismatch cost
    dpPendingCost :: !(Int, Int),
    -- | shortfall choices for each page in reverse order
    dpDRev :: ![Int],
    -- | (page, d) pairs in reverse order
    dpShortfallsRev :: ![(Int, Int)],
    -- | in the state that went on by d = 0 alone from the start of the interval
    dpIsGreedy :: !Bool,
    dpOutRev :: ![out]
  }

-- | Pages, cost, and d from the first page.
type DPRank = (Int, Int, [Int])

-- | Comparison key: fewer pages, lower cost, then smaller d from the first page.
dpRank :: DPNode key st out -> DPRank
dpRank n = (dpPages n, dpCost n, reverse (dpDRev n))

{- | Split a flow list into intervals at the flows that always close the
page: the breaks, the starts of sections and the starts of paragraphs of a
style with page-break, of BreakPage, BreakRecto, BreakVerso, or
BreakColumn in 1-column mode. Each pair holds the interval's flows
(including the flow that closes its last page) and whether more intervals
follow. A heading at a recto closes the page before it is placed: the
interval before it ends with a break of the same kind, and the heading,
which that break leaves nothing to close, starts the next one.
-}
splitIntervals :: ColumnSetAt pos -> [FlowAt pos] -> [([FlowAt pos], Bool)]
splitIntervals baseSet = go (csColumns baseSet) (csColumns baseSet) []
  where
    go _ _ acc [] = [(reverse acc, False) | not (null acc)]
    go cur outer acc (f : rest) = case f of
      FSwitchColumns set -> go (csColumns set) outer (f : acc) rest
      FSetColumns _ set -> go (csColumns set) (csColumns set) (f : acc) rest
      FRestoreColumns -> go outer outer (f : acc) rest
      FBreak k | closes k -> end
      FSection _ k | closes k -> end
      _ | startsRecto f && not (null acc) -> (reverse (FBreak BreakRecto : acc), True) : go cur outer [f] rest
      _ -> go cur outer (f : acc) rest
      where
        closes k = k /= BreakColumn || cur == 1
        hasMore = not (null rest)
        end = (reverse (f : acc), hasMore) : if hasMore then go cur outer [] rest else []

{- | The last of the pages that is not a blank one before a page of a given
parity, 0 when there is none: the last page of an interval that ends with
them, whose empty lines cost nothing (root ADR 0655).
-}
lastFilledPage :: [PageOutAt pos] -> Int
lastFilledPage pages = maximum (0 : [poNumber p | p <- pages, not (poBlank p)])

{- | Merge nodes with equal DP keys, keeping the best by 'dpRank'. The
cost held against the last page must also match. Cap to @maxStates@
while always preserving the all-greedy (@d = 0@) path,
or the better node of the same state that stands for it (I1).
-}
pruneLayer :: (Ord key) => Int -> [DPNode key st out] -> [DPNode key st out]
pruneLayer maxStates nodes =
  let pick (_, newRank, newNode) (oldIdx, oldRank, oldNode)
        | newRank < oldRank = (oldIdx, newRank, newNode {dpIsGreedy = greedy})
        | otherwise = (oldIdx, oldRank, oldNode {dpIsGreedy = greedy})
        where
          greedy = dpIsGreedy newNode || dpIsGreedy oldNode
      mergedMap = Map.fromListWith pick [((dpKey n, dpPendingCost n), (idx, dpRank n, n)) | (idx, n) <- zip [0 :: Int ..] nodes]
      sorted = [n | (_, _, n) <- sortOn (\(idx, r, _) -> (r, Down idx)) (Map.elems mergedMap)]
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

-- | The rank before any state is finished: every state ranks before it.
noRank :: DPRank
noRank = (maxBound, maxBound, [])

-- | The least rank of the one given and those of the nodes finished.
leastRank :: DPRank -> [DPNode key st out] -> DPRank
leastRank = foldl' (\acc n -> min acc (dpRank n))

{- | Whether a state that goes on may still finish before the least rank of
those finished. The cost held for the last page is not included in the rank.
No page takes from the pages, the cost or the d of a state, so
one that ranks after it stays after it. One of the same pages may finish with no
page more: a need-lines at the end of the interval goes on from its last page,
and the page gone on to is left blank and is none of its pages.
-}
mayRankBefore :: DPRank -> DPNode key st out -> Bool
mayRankBefore best n = dpRank n < best

{- | Whether a ruled block loses a rule by closing the page early (G07046,
golem-driver ADR 0027, root ADR 0655 I8): a rule drawn at d = 0 is not
drawn, and its block is not among the flows left. The notice is made from
the pages after the search, so the search compares the rules itself.
-}
losesRule :: [PlacedRule] -> [PlacedRule] -> [FlowAt pos] -> Bool
losesRule atFull drawn left = any (\r -> key r `notElem` map key drawn && prId r `notElem` concatMap ruled left) atFull
  where
    key r = (prId r, prBefore r)
    ruled = \case
      FRuled {frId = i} -> [i]
      FBookPart _ _ _ _ body -> concatMap ruled body
      _ -> []

-- | Run breadth-first DP per page until all states finish the interval.
solveInterval ::
  (Ord key) =>
  Int ->
  (DPNode key st out -> ([DPNode key st out], [DPNode key st out])) ->
  DPNode key st out ->
  DPNode key st out
solveInterval maxStates = solveLayers maxStates . map

-- | As 'solveInterval', the states of a page expanded together: the results are those of each state, in order.
solveLayers ::
  (Ord key) =>
  Int ->
  ([DPNode key st out] -> [([DPNode key st out], [DPNode key st out])]) ->
  DPNode key st out ->
  DPNode key st out
solveLayers maxStates expandAll initial = go [] noRank [initial]
  where
    go finRev _ [] = pickWinner (reverse finRev)
    go finRev best active =
      let expanded = expandAll active
          newFin = concatMap fst expanded
          finRev' = foldl' (flip (:)) finRev newFin
          best' = leastRank best newFin
          cont' = pruneLayer maxStates [n | n <- concatMap snd expanded, mayRankBefore best' n]
       in go finRev' best' cont'

{- | The shortfalls to try on the next page after @d = 0@. None when @d = 0@
ends the interval on that page, for no other choice ranks before it: one that
ends on the page too has the same cost (the last page counts no empty lines and
no spread mismatch, and its figures are on the same page) and a larger @d@, and
one that goes on has more pages, or the same pages when the page after is left
blank, at no lower cost.
-}
shortfallsToTry ::
  Int ->
  -- | the state before the page
  DPNode key st out ->
  -- | whether @d = 0@ ends the interval
  Bool ->
  -- | the state after the page with @d = 0@
  DPNode key st out ->
  [Int]
shortfallsToTry shortfall before ended after
  | ended && dpPages after <= dpPages before + 1 = []
  | otherwise = [1 .. shortfall]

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

{- | Charge the empty lines and spread mismatch of closed pages only once
another filled page follows them (root ADRs 0655 and 0656). A step can close
the last filled page before a later step finishes the interval, for example
when a need-lines leaves only trailing space to process.
-}
accountClosedPageCosts ::
  PageOptConfig ->
  Bool ->
  Int ->
  (Int, Int) ->
  Maybe (Int, Int) ->
  [(Int, Int)] ->
  [(Int, Int)] ->
  (Maybe (Int, Int), Int, (Int, Int))
accountClosedPageCosts optCfg finished lastFilled (prevPage, pending) prevLeft empties pageBodies =
  let (beforeLast, fromLast) = span ((< lastFilled) . fst) pageBodies
      (leftBefore, earlierSpreadCost) = accountSpreadMismatch optCfg prevLeft beforeLast
      (leftAfter, lastSpreadCost) = accountSpreadMismatch optCfg leftBefore fromLast
      earlierEmptyCost = sum [e * e | (pg, e) <- empties, pg < lastFilled]
      lastEmptyCost = sum [e * e | (pg, e) <- empties, pg >= lastFilled]
      settled = if lastFilled > prevPage then pending else 0
      unsettled = pending - settled
      newPending = if finished then (0, 0) else (max prevPage lastFilled, unsettled + lastEmptyCost + lastSpreadCost)
   in (leftAfter, settled + earlierEmptyCost + earlierSpreadCost, newPending)

{- | Account for spread left-right line-count mismatch across newly closed
pages in ascending page-number order, returning the updated carried left-page
line count and added cost (root ADR 0656).
-}
accountSpreadMismatch ::
  PageOptConfig ->
  Maybe (Int, Int) ->
  [(Int, Int)] ->
  (Maybe (Int, Int), Int)
accountSpreadMismatch optCfg prevLeft pageBodies
  | not (pocBalanceSpreads optCfg) = (Nothing, 0)
  | otherwise = foldl' step (prevLeft, 0) pageBodies
  where
    w = pocSpreadWeight optCfg
    step (leftSt, acc) (pg, linesCnt)
      | even pg = (Just (pg, linesCnt), acc)
      | Just (lp, lLines) <- leftSt, lp == pg - 1 = let d = lLines - linesCnt in (Nothing, acc + w * d * d)
      | otherwise = (Nothing, acc)
