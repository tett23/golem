{- | The choice of page breaks by dynamic programming over the pages of a
section between the page breaks written (root ADR 0655, root ADR 0656).
The pagination is run with a shortfall @d@ for each page: the body of
each column of the page is placed with @d@ grid lines fewer. Of the runs,
the one of fewest pages, then least cost, then least shortfalls from the
first page on, is chosen.

The run is the fold of the greedy pagination, driven through a 'Pager'
so that the grid pagination and the free placement share the search. A
node of the search is a checkpoint: a state between two flows whose page
is not after the page being decided, the flows left and the shortfalls
chosen. Running on from it with the shortfall of the next page places the
pages before it again the same way: the pagination is causal, as a page
reads no shortfall of a later page.
-}
module Golem.Layout.Paginate.Optimal
  ( Pager (..),
    Schedule,
    shortfallOf,
    optimalSchedule,
    keptStates,
    sectionsOf,
    figureIdsOf,
    placedFigure,
  )
where

import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (sortOn, (\\))
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate.Types (FlowAt (..), Slotted (..))

-- | The shortfall of each page, in grid lines; 0 for a page not given.
type Schedule = IntMap Int

-- | The shortfall of the page.
shortfallOf :: Schedule -> Int -> Int
shortfallOf sched p = IntMap.findWithDefault 0 p sched

{- | A pagination driven one flow at a time: the state @s@, the flows
@f@, the failures @e@, the key @k@ of the states whose futures are the
same and the diagnostics @u@.
-}
data Pager e s f k u = Pager
  { -- | one flow placed, with the flows after it to look ahead to
    pgStep :: Schedule -> s -> f -> [f] -> Either e s,
    -- | the end of the book, after the last flow
    pgEnd :: Schedule -> s -> Either e s,
    -- | the page being placed
    pgPage :: s -> Int,
    {- | the key of the state: two states of equal keys and the same flows
    left have the same future
    -} pgKey :: s -> k,
    {- | the cost of the section from its first page: the terms of the
    pages before the page given, and of the figures placed before it, or
    on it with the last argument
    -} pgCost :: Int -> Int -> Bool -> s -> Int,
    -- | the diagnostics so far
    pgUnmet :: s -> [u],
    -- | the grid lines of the body placed on a page, the columns summed, and how many columns it closed
    pgBody :: s -> Int -> (Int, Int)
  }

-- | The most states kept for a page (root ADR 0655).
keptStates :: Int
keptStates = 64

-- | A checkpoint of the search.
data Node s f = Node
  { nState :: s,
    nFlows :: [f],
    nSched :: Schedule,
    -- | whether every shortfall chosen is 0: the greedy layout, always kept
    nZero :: Bool
  }

-- | Where a run from a checkpoint stopped.
data Ran s f = Done s | Paused s [f]

{- | The flows run from a state with the schedule given until a flow goes
past page @q@ or the flows end: the state before that flow and the flows
from it, or the state at the end. With @final@, the end of the book
after the last flow. The state where the run stopped comes second.
-}
runUntil :: Pager e s f k u -> Bool -> [f] -> Schedule -> Int -> s -> [f] -> Either e (Ran s f, s)
runUntil pager final after sched q = go
  where
    go s [] = (\e -> (Done e, e)) <$> (if final then pgEnd pager sched s else Right s)
    go s (f : rest) = do
      s' <- pgStep pager sched s f (rest <> after)
      if pgPage pager s' > q then Right (Paused s (f : rest), s') else go s' rest

{- | The schedule of a section, its flows from the state given, the
shortfalls up to @limit@, the last section with @final@, the flows after
it @after@ to look ahead to; @sched0@ holds the shortfalls of the
sections before. A shortfall that adds a diagnostic the shortfall 0 does
not, or that leaves more than @limit@ lines of each column of the page to
the next page, is not used (root ADR 0655).
-}
optimalSchedule :: (Eq k, Eq u) => Pager e s f k u -> Int -> Bool -> [f] -> Schedule -> s -> [f] -> Either e Schedule
optimalSchedule pager limit final after sched0 s0 flows0 = search p0 [Node s0 flows0 sched0 True] []
  where
    p0 = pgPage pager s0
    order sched = IntMap.elems (IntMap.filterWithKey (\p _ -> p >= p0) sched)
    finishedMeasure (s, sched) = let pages = pgPage pager s in (pages, pgCost pager p0 pages True s, order sched)
    search _ [] done = Right (snd (minimumOn finishedMeasure done))
    search q nodes done = do
      expanded <- concat <$> mapM (expand q) nodes
      let finished = [(s, sched) | Left (s, sched) <- expanded]
          paused = [n | Right n <- expanded]
      search (q + 1) (prune (foldl' insertNode [] paused)) (done <> finished)
    expand q n = do
      runs <- mapM (\d -> (,) d <$> runUntil pager final after (IntMap.insert q d (nSched n)) q (nState n) (nFlows n)) [0 .. limit]
      let before = pgUnmet pager (nState n)
          added end = pgUnmet pager end \\ before
          (zeroAdded, zeroBody) = case lookup 0 runs of
            Just (_, end) -> (added end, pgBody pager end q)
            Nothing -> ([], (0, 0))
          usable d end = d == 0 || (null (added end \\ zeroAdded) && fst (pgBody pager end q) >= fst zeroBody - limit * max 1 (snd zeroBody))
      pure
        [ case ran of
            Done s -> Left (s, sched)
            Paused s rest -> Right (Node s rest sched (nZero n && d == 0))
        | (d, (ran, end)) <- runs,
          usable d end,
          let sched = IntMap.insert q d (nSched n)
        ]
    key n = (length (nFlows n), pgKey pager (nState n), IntMap.filterWithKey (\p _ -> p >= pgPage pager (nState n)) (nSched n))
    nodeMeasure n = let s = nState n in (pgPage pager s, pgCost pager p0 (pgPage pager s) False s, order (nSched n))
    -- of the nodes of the same future, the one of least cost, then least shortfalls
    insertNode kept n = case break (\m -> key m == key n) kept of
      (front, m : back) ->
        let better = if nodeMeasure n < nodeMeasure m then n else m
         in front <> [better {nZero = nZero n || nZero m}] <> back
      (_, []) -> kept <> [n]
    prune ns
      | length ns <= keptStates = ns
      | otherwise =
          let sorted = sortOn nodeMeasure ns
           in take keptStates (filter nZero sorted <> filter (not . nZero) sorted)

minimumOn :: (Ord b) => (a -> b) -> [a] -> a
minimumOn f = foldr1 (\a b -> if f a <= f b then a else b)

{- | The sections of the flow (root ADR 0655): each up to and with a page
break written that always closes the page, the last up to the end. A
column break closes the page in pages of one column, @columns@.
-}
sectionsOf :: Int -> [FlowAt p] -> [[FlowAt p]]
sectionsOf columns = go []
  where
    go acc [] = [reverse acc | not (null acc)]
    go acc (f : rest)
      | closes f = reverse (f : acc) : go [] rest
      | otherwise = go (f : acc) rest
    closes = \case
      FBreak BreakColumn -> columns == 1
      FBreak _ -> True
      _ -> False

-- | The ids of the figures of a flow (root ADR 0655).
figureIdsOf :: FlowAt p -> [Int]
figureIdsOf = \case
  FFigure {ffId = i} -> [i]
  FWrapped {fwId = i} -> [i]
  FPageFigure {fpId = i} -> [i]
  FSpreadFigure {fsId = i} -> [i]
  FSplitFigure parts -> concatMap figureIdsOf parts
  FBookPart _ _ _ _ body -> concatMap figureIdsOf body
  FBoxed {fbBody = body} -> concatMap figureIdsOf body
  _ -> []

-- | The id of the figure of a slot placed (root ADR 0655).
placedFigure :: Slotted -> [Int]
placedFigure = \case
  SFigure i -> [i]
  SWrapped i -> [i]
  SPageFigure i -> [i]
  _ -> []
