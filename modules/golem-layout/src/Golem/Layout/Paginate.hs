{- | Placing lines on pages (golem-layout ADR 0003): greedy page breaking
on the line grid, no orphans or widows, headings and definition terms
kept with what follows, recto starts, figures moved to the next page
when they do not fit, footnotes on the page of their marker, and the
fixed point of page-number references (S2).

Everything is counted in grid lines: a footnote line takes one grid
line from the bottom of the page and the footnote area is separated
from the text by the grid lines of the separator, one unless
[notes.rule] asks for more (golem-driver ADR 0024).

A page may have several columns (docs/adr ADR 0018): the unit of the
break is the column, the flow goes through the columns of a page in
order and then to the next page, and each 'PageOut' is one column of a
page.
-}
module Golem.Layout.Paginate
  ( LineBox (..),
    ColumnSet,
    ColumnSetAt (..),
    NoteId (..),
    NoteBody (..),
    Flow,
    FlowAt (..),
    Slotted (..),
    PageOut,
    PageOutAt (..),
    Unmet (..),
    AdjustLimit (..),
    TableSegment,
    TableSegmentAt (..),
    BoxSegment,
    BoxSegmentAt (..),
    RuledBody,
    RuledBodyAt (..),
    PlacedRule (..),
    HeadingBlock (..),
    Keep (..),
    defaultKeep,
    flowSlotIds,
    StartOf (..),
    Part (..),
    splitAtBreak,
    firstPart,
    headingBlock,
    headingBlockAligned,
    Need (..),
    PageBreaking (..),
    PageOptConfig (..),
    paginateHardPrefixes,
    paginateHardPrefixesBalanced,
    paginateHardPrefixesOpt,
    paginateHardPrefixesOptCached,
    GridRoundCache (..),
    paginateGridRound,
    GridReuse (..),
    gridRoundReuse,
    GridInterval (..),
    solveIntervals,
    GridSolved (..),
    solveWith,
    solvedBefore,
    holdsNoId,
    moveIds,
    movedBy,
    moveSolved,
    movePages,
    samePlacing,
    ResumeGrid (..),
    intervalStart,
    PageRun (..),
    placePage,
    expandLayer,
    AvoidAt,
    clearFrom,
    Spot (..),
    pageLabels,
    labelPages,
    markPages,
    maxIterations,
  )
where

import Control.Applicative ((<|>))
import Data.Bifunctor (bimap)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.List (find, groupBy, mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, maybeToList)
import Data.Ord (Down (..))
import Data.Ratio ((%))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import GHC.Conc (par, pseq)
import GHC.Generics (Generic)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Code (CodeGeometry, codeSpan)
import Golem.Layout.PageLabel
import Golem.Layout.Paginate.BeforeSwitch
import Golem.Layout.Paginate.BookParts (flattenBookParts, flowSlotIds, placeBookPart)
import Golem.Layout.Paginate.Cache (PaginateCheckpoint, placeAllWithCache)
import Golem.Layout.Paginate.Decide
import Golem.Layout.Paginate.Optimize
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..), ruleAfter, ruleAfterAtEnd)
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (HeadingBlockAlign (..), KeepParts (..), PageBreakingMode (..))
import Golem.Syntax (SrcSpan)
import Golem.Syntax.SameKey (SameKey, sameKey)

{- | The pitch, span and offset of a heading of size @s@ and @m@ lines on
a grid of font size @fs@ and pitch @p@: the body's ratio of pitch to
size is kept, the span is the fewest grid lines that hold it but at
least @least@ (golem-driver ADR 0032), and the heading is centred in
them. One rounding.
-}
headingBlock :: Sp -> Sp -> Sp -> Int -> Int -> HeadingBlock
headingBlock = headingBlockAligned HeadingCenter

headingBlockAligned :: HeadingBlockAlign -> Sp -> Sp -> Sp -> Int -> Int -> HeadingBlock
headingBlockAligned alignment (Sp fs) (Sp p) (Sp s) m least =
  let hp = round (p * s % fs)
      extent = toInteger (max 1 m - 1) * hp + s
      n = max (toInteger (max 1 least)) ((extent + p - fs + p - 1) `div` p)
      area = (n - 1) * p + fs
      availableSpace = max 0 (area - extent)
      offset = case alignment of
        HeadingStart -> 0
        HeadingCenter -> availableSpace `div` 2
        HeadingEnd -> availableSpace
   in HeadingBlock (Sp hp) (fromInteger n) (Sp offset)

{- | Lays the flow out on pages of the columns of @base@ (docs/adr ADR
0018), @capacity@ grid lines each, with:

- @separatorLines@, the grid lines of the footnote separator
  (golem-driver ADR 0024);
- @base@, the columns of the page as a set (docs/adr ADR 0025):
  'FSwitchColumns' starts another set of columns, after the lines used on
  a page of one column or on the next page otherwise, and
  'FRestoreColumns' goes back to the set before it on the next page, that
  of @base@ or of the last 'FSetColumns' (root ADR 0717);
- @maxLines@, the most grid lines a column may have after 'FAdjustLines'
  (docs/adr ADR 0030);
- @held@, the spans of the keep-with-next of the visible separators (root
  ADR 0398 I7): a separator hold goes with what the block after it keeps,
  and that block does not leave the hold for its own keeps;
- @avoid@, the areas of the frames of wrap around of each column (root
  ADR 0456): the tables, code blocks and figures are placed off them, the
  tables and code blocks broken before them as between columns, a table
  without its header row again after them;
- @hard@, the hard initial rows to retain (root ADR 0476);
- @breaking@, how the pages are broken, from style.toml (root ADR 0646).

The figures given are assumed to be no taller than a column: golem-driver
shrinks a figure to fit an empty column (golem-driver ADR 0034). A taller
one is placed in an empty column, past its end; that is not a rule
(docs/adr/0206).
-}
paginateHardPrefixes :: PageBreaking -> Map Int (Int, SrcSpan) -> AvoidAt Int -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateHardPrefixes breaking hard avoid held maxLines separatorLines base capacity flows =
  let -- a footnote line always fits under the separator and one line of text
      env = Env maxLines (max 1 (min separatorLines (capacity - 2))) base KeepColumn Nothing capacity held avoid hard breaking
      final = closePage env (placeAll env (initialState env) flows)
      done = reverse (sDone final)
      -- controls not met in a column that made no output go with the last column
      leftover = reverse (sUnmet final)
   in case reverse done of
        [] -> [PageOut 1 0 False [] [] [] [] [] base [] capacity leftover [] []]
        lastPage : earlier -> withSections (sSections final) (reverse (lastPage {poUnmet = poUnmet lastPage <> leftover} : earlier))

{- | Like 'paginateHardPrefixesOpt', reusing unchanged chapters and suffix
pagination when previous checkpoints match (root ADR 0662).
-}
paginateHardPrefixesOptCached :: Maybe [PaginateCheckpoint] -> PageOptConfig -> Bool -> PageBreaking -> Map Int (Int, SrcSpan) -> AvoidAt Int -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> ([PageOut], Maybe [PaginateCheckpoint])
paginateHardPrefixesOptCached prevCache optCfg balance breaking hard avoid held maxLines separatorLines base capacity flows
  | not balance || (csColumns base == 1 && not (anyMultiCol flows)) =
      let env = Env maxLines (max 1 (min separatorLines (capacity - 2))) base KeepColumn Nothing capacity held avoid hard breaking
          shortfalls =
            if pocMode optCfg == PageBreakGreedy || pocShortfall optCfg <= 0
              then Map.empty
              else
                let intervals = splitIntervals base flows
                    goIntervals stAcc sfAcc [] = (stAcc, sfAcc)
                    goIntervals stAcc sfAcc ((ivFlows, hasMore) : moreIvs) =
                      let winner = solveGridInterval env optCfg hasMore stAcc ivFlows
                          sfAcc' = foldl' (\m (p, d) -> if d > 0 then Map.insert p d m else m) sfAcc (dpShortfallsRev winner)
                          (stAcc', _, _) = dpState winner
                       in goIntervals stAcc' sfAcc' moreIvs
                 in snd (goIntervals (initialState env) Map.empty intervals)
          (final, cps) = placeAllWithCache step (\e s -> closePage e (placeAll e s [])) env prevCache ((initialState env) {sPageShortfall = shortfalls}) flows
          done = reverse (sDone final)
          leftover = reverse (sUnmet final)
          pages = case reverse done of
            [] -> [PageOut 1 0 False [] [] [] [] [] base [] capacity leftover [] []]
            lastPage : earlier -> withSections (sSections final) (reverse (lastPage {poUnmet = poUnmet lastPage <> leftover} : earlier))
       in (pages, Just cps)
  | otherwise = (paginateHardPrefixesOpt optCfg balance breaking hard avoid held maxLines separatorLines base capacity flows, Nothing)
  where
    anyMultiCol = any $ \case
      FSwitchColumns cs -> csColumns cs > 1
      FSetColumns _ cs -> csColumns cs > 1
      FBookPart _ _ _ _ body -> anyMultiCol body
      FBoxed _ _ _ body -> anyMultiCol body
      _ -> False

{- | Like 'paginateHardPrefixes', balancing column heights on pages where a
multi-column flow ends when @balance@ is 'True' (root ADR 0654).
-}
paginateHardPrefixesBalanced :: Bool -> PageBreaking -> Map Int (Int, SrcSpan) -> AvoidAt Int -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateHardPrefixesBalanced = paginateHardPrefixesBalancedWith Map.empty

paginateHardPrefixesBalancedWith :: Map Int Int -> Bool -> PageBreaking -> Map Int (Int, SrcSpan) -> AvoidAt Int -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateHardPrefixesBalancedWith shortfalls balance breaking hard avoid held maxLines separatorLines base capacity flows
  | not balance && Map.null shortfalls = paginateHardPrefixes breaking hard avoid held maxLines separatorLines base capacity flows
  | otherwise =
      let env = Env maxLines (max 1 (min separatorLines (capacity - 2))) base KeepColumn Nothing capacity held avoid hard breaking
          initSt = (initialState env) {sPageShortfall = shortfalls}
          (final0, checkpoints, closedByBreak) = placeAllTracked env Map.empty Set.empty initSt flows
          final = closePage env final0
          leftover = reverse (sUnmet final)
          done = reverse (sDone final)
          rawPages = case reverse done of
            [] -> [PageOut 1 0 False [] [] [] [] [] base [] capacity leftover [] []]
            lastPage : earlier -> reverse (lastPage {poUnmet = poUnmet lastPage <> leftover} : earlier)
          heights = collectFlowHeightsGrid flows
          groups = groupBySameSet rawPages
          lastKey = case reverse groups of
            ((c : _) : _) -> Just (pageGroupKey c)
            _ -> Nothing
          balancedGroups = if balance then map (balanceGroup env heights checkpoints closedByBreak lastKey) groups else groups
       in withSections (sSections final) (concat balancedGroups)

{- | Like 'paginateHardPrefixesBalanced', optimizing page breaks per interval
by dynamic programming when 'pocMode' is 'PageBreakOptimal' and
'pocShortfall' > 0 (root ADR 0655).
-}
paginateHardPrefixesOpt :: PageOptConfig -> Bool -> PageBreaking -> Map Int (Int, SrcSpan) -> AvoidAt Int -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateHardPrefixesOpt optCfg balance breaking hard avoid held maxLines separatorLines base capacity flows
  | pocMode optCfg == PageBreakGreedy || pocShortfall optCfg <= 0 =
      paginateHardPrefixesBalanced balance breaking hard avoid held maxLines separatorLines base capacity flows
  | otherwise =
      let env = Env maxLines (max 1 (min separatorLines (capacity - 2))) base KeepColumn Nothing capacity held avoid hard breaking
          intervals = splitIntervals base flows
          goIntervals stAcc sfAcc [] = (stAcc, sfAcc)
          goIntervals stAcc sfAcc ((ivFlows, hasMore) : moreIvs) =
            let (stAcc', sfAcc') = solveGridIntervalFrom env optCfg stAcc sfAcc (ivFlows, hasMore)
             in goIntervals stAcc' sfAcc' moreIvs
          (_, shortfalls) = goIntervals (initialState env) Map.empty intervals
       in paginateHardPrefixesBalancedWith shortfalls balance breaking hard avoid held maxLines separatorLines base capacity flows

{- | In-memory pagination of one S2 round on a grid without wrap-around
frames. The key holds every non-flow input; the avoid function is empty.
-}
data GridRoundKey = GridRoundKey !PageOptConfig !Bool !PageBreaking !(Map Int (Int, SrcSpan)) !(Set SrcSpan) !Int !Int !ColumnSet !Int
  deriving stock (Generic)
  deriving anyclass (SameKey)

data GridRoundCache = GridRoundCache !GridRoundKey ![Flow] [PageOut] [GridInterval]
  deriving stock (Generic)
  deriving anyclass (SameKey)

{- | An interval of a round: its flows and whether more intervals follow, the
state before it, what it gave, and the shortfalls of the pages up to its end.
-}
data GridInterval = GridInterval !([Flow], Bool) !St !GridSolved !(Map Int Int)
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | What the search of a round reads of its key, no frame of wrap around among it.
roundEnv :: GridRoundKey -> Env
roundEnv (GridRoundKey _ _ breaking hard held maxLines separatorLines base capacity) =
  Env maxLines (max 1 (min separatorLines (capacity - 2))) base KeepColumn Nothing capacity held (\_ _ _ _ -> []) hard breaking

{- | Reuse the whole pagination on an exact match. Otherwise reuse the
prefix of equal DP intervals, each with the same incoming state because
all earlier intervals matched, and each interval after it that is the same
but for its page numbers and the ids of its lines ('solvedBefore', root ADR
0893). The final placement still runs over the whole flow in that case.
-}
paginateGridRound :: Maybe GridRoundCache -> PageOptConfig -> Bool -> PageBreaking -> Map Int (Int, SrcSpan) -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> ([PageOut], GridRoundCache)
paginateGridRound old optCfg balance breaking hard held maxLines separatorLines base capacity flows =
  case old of
    Just memo@(GridRoundCache oldKey oldFlows pages _)
      | sameKey oldKey key && sameKey oldFlows flows -> (pages, memo)
    _ ->
      let oldCheckpoints = case old of
            Just (GridRoundCache oldKey _ _ cps) | sameKey oldKey key -> cps
            _ -> []
          prefix = takeCommon intervals oldCheckpoints
          (start, shortfalls) = case listToMaybe (reverse prefix) of
            Just (GridInterval _ _ (GridSolved st _) sf) -> (st, sf)
            Nothing -> (initialState env, Map.empty)
          fresh = solveIntervals env optCfg (drop (length prefix) (pairedWith (length prefix) (length intervals) oldCheckpoints)) start shortfalls (drop (length prefix) intervals)
          checkpoints = prefix <> fresh
          finalShortfalls = case listToMaybe (reverse fresh) of
            Just (GridInterval _ _ _ sf) -> sf
            Nothing -> shortfalls
          pages = paginateHardPrefixesBalancedWith finalShortfalls balance breaking hard (envAvoid env) held maxLines separatorLines base capacity flows
       in (pages, GridRoundCache key flows pages checkpoints)
  where
    key = GridRoundKey optCfg balance breaking hard held maxLines separatorLines base capacity
    env = roundEnv key
    intervals
      | pocMode optCfg == PageBreakGreedy || pocShortfall optCfg <= 0 = []
      | otherwise = splitIntervals base flows
    takeCommon (input : inputs) (checkpoint@(GridInterval previous _ _ _) : rest)
      | sameKey input previous = checkpoint : takeCommon inputs rest
    takeCommon _ _ = []

{- | The interval before for each of @n@ intervals, the first @common@ of both
being the same: the others are paired from the end, so that an interval more
or less leaves those after it with their own (root ADR 0896).
-}
pairedWith :: Int -> Int -> [a] -> [Maybe a]
pairedWith common n before = [if i < common then at i else fromEnd (i + length before - n) | i <- [0 .. n - 1]]
  where
    fromEnd i = if i < common then Nothing else at i
    at i = IntMap.lookup i places
    places = IntMap.fromDistinctAscList (zip [0 ..] before)

{- | The intervals solved one after another from a state, in parallel: each
is solved at once from the state that the pages of d = 0 alone give before
it, and taken over when the state before it is that one, or that one an even
number of pages on ('movedBy'); any other is solved again from the state
before it. The result is that of solving them in turn (root ADR 0892). An
interval takes what the one paired with it in the round before gave, where it
can ('solvedBefore').
-}
solveIntervals :: Env -> PageOptConfig -> [Maybe GridInterval] -> St -> Map Int Int -> [([Flow], Bool)] -> [GridInterval]
solveIntervals env optCfg before start shortfalls intervals = case intervals of
  _ : _ : _ -> foldr seq () guesses `pseq` foldr (par . snd) () longestFirst `pseq` chained start shortfalls (zip3 guesses guessed asked)
  _ -> chained start shortfalls [(start, solveFrom start input, input) | input <- asked]
  where
    asked = zip (before <> repeat Nothing) intervals
    solveFrom st (old, input) = fromMaybe (solveWith env optCfg st input) (old >>= solvedBefore env st input)
    full st input = let GridSolved st' _ = solveWith env optCfg {pocShortfall = 0} st input in st'
    guesses = scanl full start (take (length intervals - 1) intervals)
    guessed = zipWith solveFrom guesses asked
    longestFirst = sortOn (Down . fst) (zip (map (length . fst) intervals) guessed)
    chained _ _ [] = []
    chained st sf ((guess, solved, input) : rest) =
      let result@(GridSolved st' ds) = case movedBy guess st of
            Just k -> moveSolved k guess st solved
            Nothing -> solveFrom st input
          sf' = addShortfalls sf ds
       in GridInterval (snd input) st result sf' : chained st' sf' rest

-- | The state after an interval, and the d of each of its pages, the last first.
data GridSolved = GridSolved !St ![(Int, Int)]
  deriving stock (Generic)
  deriving anyclass (SameKey)

-- | An interval solved from a state.
solveWith :: Env -> PageOptConfig -> St -> ([Flow], Bool) -> GridSolved
solveWith env optCfg st (flows, hasMore) =
  let winner = solveGridInterval env optCfg hasMore st flows
      (st', _, _) = dpState winner
   in GridSolved st' (dpShortfallsRev winner)

-- | The shortfalls of the pages before an interval and those of its pages.
addShortfalls :: Map Int Int -> [(Int, Int)] -> Map Int Int
addShortfalls = foldl' (\m (p, d) -> if d > 0 then Map.insert p d m else m)

{- | How many pages on a state is from another that an interval solved from
it gives the same: none when it is not. All that the search reads of the
state is equal ('samePlacing'), its page numbers the same number of pages on:
an even number, as left and right pages and spreads differ, and neither on
page 1, which is a spread of its own.
-}
movedBy :: St -> St -> Maybe Int
movedBy guess st
  | even k && (k == 0 || (sPage guess > 1 && sPage st > 1)) && samePlacing (unsectioned (movePages k guess)) (unsectioned st) = Just k
  | otherwise = Nothing
  where
    k = sPage st - sPage guess
    -- the sections started are only added to
    unsectioned s = s {sSections = []}

{- | What an interval of the round before gave, for the interval at its
place now with the state before it (root ADR 0893): when its flows are the
same but for the ids of the lines and blocks, all the same number on, and the
state before it is the same but for its page numbers ('movedBy'). The search
compares the ids of a flow only with each other, so it goes the same. With
other ids, no state before or after the interval may hold an id that the
search reads, and no line may have a hard prefix, which is found by its id.
-}
solvedBefore :: Env -> St -> ([Flow], Bool) -> GridInterval -> Maybe GridSolved
solvedBefore env st (flows, hasMore) (GridInterval (oldFlows, oldMore) from solved@(GridSolved out _) _)
  | hasMore == oldMore,
    k == 0 || (Map.null (envHardPrefixes env) && holdsNoId from && holdsNoId out),
    Just pages <- movedBy from st,
    sameFlows oldFlows flows =
      Just (moveSolved pages from st solved)
  | otherwise = Nothing
  where
    k = firstId flows - firstId oldFlows
    firstId = fromMaybe 0 . listToMaybe . concatMap flowSlotIds
    sameFlows (a : as) (b : bs) = sameKey (if k == 0 then a else moveIds k a) b && sameFlows as bs
    sameFlows as bs = null as && null bs

{- | Whether a state holds no id of a line or a block that the search reads
(root ADR 0893). The column closed last holds ids, but of one on a page
before only whether it is a figure of its own is read ('samePlacing').
-}
holdsNoId :: St -> Bool
holdsNoId st =
  null (sSlots st)
    && null (sTables st)
    && null (sRules st)
    && isNothing (sJoin st)
    && null (sDeferred st)
    && Map.null (sDeferredOrigins st)
    && isNothing (sBox st)
    && null (sBoxes st)
    && null (sNoBreak st)
    && closedBefore st

-- | Whether the column closed last, if any, is on a page before that of the state.
closedBefore :: St -> Bool
closedBefore st = all ((< sPage st) . poNumber) (take 1 (sDone st))

{- | A flow with every id in it @k@ on (root ADR 0893). Every constructor is
written with its fields, so that a new one, or a new field, is a warning or an
error here.
-}
moveIds :: Int -> Flow -> Flow
moveIds 0 = id
moveIds k = go
  where
    go f = case f of
      FBookPart unit source name ids body -> FBookPart unit source name (map (+ k) ids) (map go body)
      FParagraph kp ls -> FParagraph kp (map line ls)
      FStanza kp verses -> FStanza kp (map (map line) verses)
      FHeading level recto n ls -> FHeading level recto n (map line ls)
      FDefTerm ls -> FDefTerm (map line ls)
      FFigure i n labels marks -> FFigure (i + k) n labels marks
      FSplitFigure parts -> FSplitFigure (map go parts)
      FWrapped i n labels marks beside -> FWrapped (i + k) n labels marks (map line beside)
      FPageFigure i labels marks -> FPageFigure (i + k) labels marks
      FSpreadFigure i labels marks -> FSpreadFigure (i + k) labels marks
      FContinued kp ls -> FContinued kp (map line ls)
      FTable i space header rows caption below -> FTable (i + k) space (map line header) (map (map line) rows) (map line caption) below
      FCode geometry caption first kp continued rows -> FCode geometry caption first kp continued (map line rows)
      FRuled i before after joined ruleGrid overhang body -> FRuled (i + k) before after joined ruleGrid overhang (ruled body)
      FBoxed i before after body -> FBoxed (i + k) before after (map go body)
      FSpace _ -> f
      FBreak _ -> f
      FSection _ _ -> f
      FKeepNext _ _ -> f
      FSwitchColumns _ -> f
      FRestoreColumns -> f
      FSetColumns _ _ -> f
      FNoBreak _ -> f
      FNoBreakLines _ _ -> f
      FNeedLines _ _ -> f
      FAdjustLines _ _ -> f
      FMaster _ -> f
      FBlank _ _ -> f
    ruled = \case
      RuledLines kp ls -> RuledLines kp (map line ls)
      RuledHeading recto n ls -> RuledHeading recto n (map line ls)
    line (LineBox i notes labels marks overhang) = LineBox (i + k) notes labels marks overhang

-- | The result of an interval solved from @guess@, for the state @st@ that is @k@ pages on.
moveSolved :: Int -> St -> St -> GridSolved -> GridSolved
moveSolved k guess st (GridSolved out ds) =
  let moved = movePages k out
      -- with no page closed in the interval, the page closed last is that before the state
      closedIn = any ((>= sPage guess) . poNumber) (take 1 (sDone out))
   in GridSolved moved {sDone = if closedIn then sDone moved else take 1 (sDone st)} [(p + k, d) | (p, d) <- ds]

-- | A state with every page number in it @k@ on.
movePages :: Int -> St -> St
movePages 0 st = st
movePages k st =
  st
    { sPage = sPage st + k,
      sDone = [po {poNumber = poNumber po + k} | po <- sDone st],
      sSections = [(i, p + k) | (i, p) <- sSections st],
      sNeedAt = (\(p, c) -> (p + k, c)) <$> sNeedAt st,
      sNoBreak = [(u, p + k, c, n, l) | (u, p, c, n, l) <- sNoBreak st],
      sBalanceHeight = (\(p, l, h) -> (p + k, l, h)) <$> sBalanceHeight st,
      sPageShortfall = Map.mapKeysMonotonic (+ k) (sPageShortfall st),
      sDeferredOrigins = Map.map (+ k) (sDeferredOrigins st),
      sColumnEmpties = [(p + k, n) | (p, n) <- sColumnEmpties st],
      sColumnBodyLines = [(p + k, n) | (p, n) <- sColumnBodyLines st]
    }

-- | What a round of the pagination took over from the round before it (root ADR 0831).
data GridReuse = GridReuse
  { -- | the pages of the round before, as they are
    grWhole :: !Bool,
    -- | the intervals the page breaks are optimized over, and those not solved again
    grIntervals :: !Int,
    grReusedIntervals :: !Int
  }
  deriving stock (Eq, Show)

{- | What 'paginateGridRound' took over, from the round given to it and the
round it gave: the intervals before the first change and those after it, whose
results 'solvedBefore' gives (root ADR 0893).
-}
gridRoundReuse :: Maybe GridRoundCache -> GridRoundCache -> GridReuse
gridRoundReuse previous (GridRoundCache key flows _ intervals) = case previous of
  Just (GridRoundCache oldKey oldFlows _ oldIntervals)
    | sameKey oldKey key ->
        let whole = sameKey oldFlows flows
            common = length (takeWhile id (zipWith (\(GridInterval a _ _ _) (GridInterval b _ _ _) -> sameKey a b) oldIntervals intervals))
            taken = length (filter id (zipWith (maybe (const False) takenOver) (pairedWith common (length intervals) oldIntervals) intervals))
         in GridReuse whole (length intervals) (if whole then length intervals else taken)
  _ -> GridReuse False (length intervals) 0
  where
    takenOver old (GridInterval input st _ _) = isJust (solvedBefore (roundEnv key) st input old)

solveGridIntervalFrom :: Env -> PageOptConfig -> St -> Map Int Int -> ([Flow], Bool) -> (St, Map Int Int)
solveGridIntervalFrom env optCfg st sf input = let GridSolved st' ds = solveWith env optCfg st input in (st', addShortfalls sf ds)

pageGroupKey :: PageOutAt pos -> (Int, pos)
pageGroupKey p = (poNumber p, csFirstLine (poColumnSet p))

groupBySameSet :: (Eq pos) => [PageOutAt pos] -> [[PageOutAt pos]]
groupBySameSet = groupBy (\a b -> pageGroupKey a == pageGroupKey b)

placeAllTracked ::
  Env ->
  Map (Int, Int) (St, [Flow]) ->
  Set (Int, Int) ->
  St ->
  [Flow] ->
  (St, Map (Int, Int) (St, [Flow]), Set (Int, Int))
placeAllTracked env cps closed st [] =
  let keyBefore = (sPage st, top st)
      cps' = Map.insertWith (\_ old -> old) keyBefore (st, []) cps
      st1 = foldl' (\s' (u, _, _, _, _) -> addUnmet u s') st (sNoBreak st)
      st2 = st1 {sBreaks = [], sNeed = Nothing, sNeedAt = Nothing, sNoBreak = [], sBlank = []}
      dropBlanks s = foldl' (\s' (sp, _) -> addUnmet (DroppedBlank sp) s') s (sBlank st1)
      res
        | null (sBlank st1) = flushDeferred env st2
        | null (sDeferred st2) = flushDeferred env (dropBlanks st2)
        | otherwise = flushDeferred env (dropBlanks (nextColumn env st2))
      cps'' =
        if (sPage res, top res) /= keyBefore
          then Map.insertWith (\_ old -> old) (sPage res, top res) (st, []) cps'
          else cps'
   in (res, cps'', closed)
placeAllTracked env cps closed st allFlows@(f : rest) =
  let keyBefore = (sPage st, top st)
      cps' = Map.insertWith (\_ old -> old) keyBefore (st, allFlows) cps
      st' = step env {envCapacity = sCapacity st} st f rest
      keyAfter = (sPage st', top st')
      cps'' =
        if keyAfter /= keyBefore
          then Map.insertWith (\_ old -> old) keyAfter (st, allFlows) cps'
          else cps'
      closed' =
        if sPage st' > sPage st && closedPageByBreak st f
          then Set.insert keyBefore closed
          else closed
   in placeAllTracked env cps'' closed' st' rest

closedPageByBreak :: St -> Flow -> Bool
closedPageByBreak st f = case f of
  FSwitchColumns {} -> True
  FSetColumns {} -> True
  FRestoreColumns -> True
  FHeading _ True _ _ -> True
  FBreak {} -> False
  FSection {} -> False
  FNoBreak {} -> False
  FNoBreakLines {} -> False
  FKeepNext {} -> False
  FNeedLines {} -> False
  FMaster {} -> False
  FBlank {} -> False
  _ -> any isPageOrParityBreak (sBreaks st)
  where
    isPageOrParityBreak = \case
      PendingBreak k -> k /= BreakColumn
      PendingStart _ k -> k /= BreakColumn

-- | A flow laid out so far: how many of its flows are placed, the state after them, and the flows left.
data Placed = Placed !Int !St [Flow]

-- | Places the flows until one of them leaves the set of columns of the target, or there are none left.
placeUntilLeft :: Env -> (Int, Int) -> St -> [Flow] -> Placed
placeUntilLeft env target = go 0
  where
    go n st flows = case flows of
      f : rest | (sPage st, top st) <= target -> go (n + 1) (step env {envCapacity = sCapacity st} st f rest) rest
      _ -> Placed n st flows

-- | The last column closed, after the end of the book when no flow is left.
closePlaced :: Env -> Placed -> St
closePlaced env (Placed _ st flows) = closePage env (if null flows then placeAll env st [] else st)

collectFlowHeightsGrid :: [Flow] -> Map Int Int
collectFlowHeightsGrid = Map.fromList . concatMap go
  where
    go (FFigure i n _ _) = [(i, n)]
    go (FSplitFigure parts) = concatMap go parts
    go (FWrapped i n _ _ _) = [(i, n)]
    go (FHeading _ _ n (l : _)) = [(lbId l, n)]
    go (FBookPart _ _ _ _ body) = concatMap go body
    go (FBoxed _ _ _ body) = concatMap go body
    go _ = []

balanceGroup ::
  Env ->
  Map Int Int ->
  Map (Int, Int) (St, [Flow]) ->
  Set (Int, Int) ->
  Maybe (Int, Int) ->
  [PageOut] ->
  [PageOut]
balanceGroup _ _ _ _ _ [] = []
balanceGroup env heights checkpoints closedByBreak lastKey origCols@(firstCol : _)
  | cols < 2 = origCols
  | any poBlank origCols = origCols
  | any isTurnedSlot origCols = origCols
  | not isTarget = origCols
  | otherwise = case Map.lookup key checkpoints of
      Nothing -> origCols
      Just (cpSt, cpFlows) ->
        let orig = placeUntilLeft env key cpSt cpFlows
         in fromMaybe origCols $ listToMaybe [newCols | h <- candidates, Just newCols <- [tryBalanceGrid env key origCols orig cpSt cpFlows h]]
  where
    key@(_, fl) = pageGroupKey firstCol
    cols = csColumns (poColumnSet firstCol)
    isTurnedSlot c = any (\case (_, SPageFigure _) -> True; _ -> False) (poSlots c)
    isTarget = Set.member key closedByBreak || Just key == lastKey
    capVal = maximum (map poLines origCols) - fl
    slotLen (SLine _) = 1
    slotLen (SFigure i) = Map.findWithDefault 1 i heights
    slotLen (SWrapped i) = Map.findWithDefault 1 i heights
    slotLen (SHeading i _) = Map.findWithDefault 1 i heights
    slotLen (SCode _ _ g) = g
    slotLen (SPageFigure _) = 0
    colEnd c = case poSlots c of
      [] -> fl
      ss -> maximum [pos + slotLen s | (pos, s) <- ss]
    origMaxH = maximum (0 : [colEnd c - fl | c <- origCols])
    totalLines = sum [sum (map (slotLen . snd) (poSlots c)) | c <- origCols]
    minH = max 1 ((totalLines + cols - 1) `div` cols)
    candidates = [minH .. min (capVal - 1) (origMaxH - 1)]

{- | Whether the pages after the set of columns are laid out alike from
two layouts of its flows. They are not laid out again after a balanced
page, so a height is usable only then (root ADR 0654): a blank line that
the height makes wait behind a figure sent on belongs to a block of a later
page, and would be neither placed nor recorded as dropped.

A need-lines or a space at the end of the page may leave the set in one
layout and not in the other: the layouts are compared after the same flows.
-}
samePagesAfter :: Env -> (Int, Int) -> Placed -> Placed -> Bool
samePagesAfter env target a@(Placed m _ _) b@(Placed n _ _) = onward (catchUp a) == onward (catchUp b)
  where
    catchUp placed@(Placed k st flows) = case flows of
      f : rest | k < max m n -> catchUp (Placed (k + 1) (step env {envCapacity = sCapacity st} st f rest) rest)
      _ -> placed
    onward placed@(Placed _ _ flows) =
      let st = closePlaced env placed
       in ( takeWhile ((> target) . pageGroupKey) (sDone st),
            if null flows
              then Nothing
              else Just ((sPage st, sColumn st, sUsed st, sNoteLines st), sBlank st, sBeforeSwitch st, sNeed st, sDeferred st, sPendingNotes st, sBreaks st, sUnmet st)
          )

tryBalanceGrid :: Env -> (Int, Int) -> [PageOut] -> Placed -> St -> [Flow] -> Int -> Maybe [PageOut]
tryBalanceGrid env target@(p, fl) origCols orig cpSt cpFlows h =
  let placed = placeUntilLeft env target (cpSt {sBalanceHeight = Just (p, fl, h)}) cpFlows
      resSt = closePlaced env placed
      newCols = [c | c <- reverse (sDone resSt), pageGroupKey c == target]
      origUnmets = concatMap poUnmet origCols
      newUnmets = concatMap poUnmet newCols
      isLastBookPage = null cpFlows && null (sDeferred resSt) && null (sPendingNotes resSt)
      -- For the last page, unmet controls left in sUnmet go to the last column.
      finalNewCols = case reverse newCols of
        lastC : earlier
          | isLastBookPage || all (`elem` origUnmets) (sUnmet resSt) ->
              reverse (lastC {poUnmet = poUnmet lastC <> reverse (sUnmet resSt)} : earlier)
        _ -> newCols
      colsLimit = case origCols of
        (c : _) -> csColumns (poColumnSet c)
        [] -> 0
      sameElements =
        not (null finalNewCols)
          && length finalNewCols <= colsLimit
          && gridSig origCols == gridSig finalNewCols
          && all (`elem` origUnmets) newUnmets
          && samePagesAfter env target orig placed
   in if sameElements then Just finalNewCols else Nothing

gridSig :: [PageOutAt pos] -> ([Slotted], [(NoteId, Int)], [Int], [Int], [PlacedRule], [Text], [SrcSpan])
gridSig ps =
  ( concatMap (map snd . poSlots) ps,
    Map.toAscList $ Map.fromListWith (+) [(nid, len) | c <- ps, (nid, _, len) <- poFootnotes c],
    nubSort (concatMap (map tsTable . poTables) ps),
    nubSort (concatMap (map bsBox . poBoxes) ps),
    concatMap poRules ps,
    concatMap poLabels ps,
    concatMap poMarks ps
  )
  where
    nubSort = Map.keys . Map.fromList . map (,())

{- | The sections on the first column of the page each opened
(docs/adr/0260). A section whose page has no column, the book ending
there, has no page.
-}
withSections :: [(Int, Int)] -> [PageOutAt position] -> [PageOutAt position]
withSections starts = go Nothing
  where
    firsts = sectionFirstPages starts
    go _ [] = []
    go prev (p : rest)
      | prev == Just (poNumber p) = p : go prev rest
      | otherwise = p {poSections = Map.findWithDefault [] (poNumber p) firsts} : go (Just (poNumber p)) rest

{- | Each flow in turn. Breaks, need-lines and blank lines left at the end
of the book are dropped (docs/adr ADR 0017, 0030, 0046). The blank lines
left there passed over figures that wait, with nothing after them to go
with: those at the end of the book are dropped where they are written.
They are dropped at the top of the column the figures waiting start in,
or of the column a break placed them in, and recorded (golem-layout ADR
0026).
-}
placeAll :: Env -> St -> [Flow] -> St
placeAll env st [] =
  let st1 = foldl' (\s' (u, _, _, _, _) -> addUnmet u s') st (sNoBreak st)
      st2 = st1 {sBreaks = [], sNeed = Nothing, sNeedAt = Nothing, sNoBreak = [], sBlank = []}
      dropBlanks s = foldl' (\s' (sp, _) -> addUnmet (DroppedBlank sp) s') s (sBlank st1)
   in if null (sBlank st1)
        then flushDeferred env st2
        else
          if null (sDeferred st2)
            then flushDeferred env (dropBlanks st2)
            else flushDeferred env (dropBlanks (nextColumn env st2))
-- the grid lines of a column are those of the master frame of the page (root ADR 0530)
placeAll env st (f : rest) = placeAll env (step env {envCapacity = sCapacity st} st f rest) rest

{- | One flow placed, with the flows after it to look ahead to; inside a
box, those of its body and those after the box (docs/adr/0271).
-}
step :: Env -> St -> Flow -> [Flow] -> St
step env st f rest = case f of
  FBookPart unit sp kind retained body ->
    let run = go
          where
            go here [] = here
            go here (g : more) = go (step env {envKeepParts = unit, envBookPartSpan = Just sp} here g (more <> rest)) more
     in placeBookPart env run (if null retained then st else applyBreaks env st) unit sp kind retained body
  -- a no-break with nothing before it, or after a figure sent on, cannot be met
  FNoBreakLines _ 0 -> st
  FNoBreakLines sp _ -> step env st (FNoBreak sp) rest
  FNoBreak sp
    | not (sSeen st) || sLastDeferred st -> addUnmet (UnmetNoBreak sp) st
    | otherwise -> waitFor (UnmetNoBreak sp) (1, False) st
  -- a keep-with-next as a no-break, the first part of what follows in the column (docs/adr/0261)
  FKeepNext sp n
    | not (sSeen st) || sLastDeferred st -> addUnmet (UnmetKeepNext sp) st
    | otherwise -> waitFor (UnmetKeepNext sp) (nextFirstLines n rest) st
  -- the larger need-lines is kept; one larger than the need-lines judged is judged again (golem-layout ADR 0035),
  -- before the spaces placed after the block before it (golem-layout ADR 0043)
  FNeedLines sp n -> needMore env sp n st
  -- the continued notes take the room added first (root ADR 0444)
  FAdjustLines sp k -> drainPendingNotes env (adjustLines env (applyBreaks env st) sp k)
  -- the lines of the master frame of the pages after it (root ADR 0530)
  FMaster k -> masterLines k st
  -- blank lines with nothing after them that places anything are the end of the book's (docs/adr ADR 0046)
  FBlank sp n
    | all waitsFor rest -> st
    | otherwise -> st {sBlank = sBlank st <> [(sp, n)]}
  FBreak _ -> place env st f rest
  FSection {} -> place env st f rest
  -- the space between paragraphs is not the flow a no-break waits for;
  -- need-lines is judged before it, the space not counted (golem-layout ADR 0027)
  -- nor the spaces before it, written after the block before (golem-layout ADR 0043)
  FSpace n
    -- the spaces before a switch from a set of one column are held until it (root ADR 0819)
    | csColumns (sSet st) == 1 && switchAhead rest -> let st1 = needBeforeSpaces env (applyBreaks env st) in st1 {sBeforeSwitch = sBeforeSwitch st1 + max 0 n}
    | otherwise -> placeSpace env (needBeforeSpaces env (applyBreaks env st)) n
  _ ->
    let -- the breaks first: going on to the next page places the figures waiting, and this one may not wait;
        -- the figures waiting go before a heading, the rest of the column left empty (root ADR 0652)
        stB = (if isHeadingFlow f then flushFigures env else id) (applyBreaks env st)
        waiting = waitsBehind stB f
        -- a figure that waits takes neither the need-lines nor the blank lines before it (golem-layout ADR 0026)
        st1
          | waiting = checkNoBreak (place env stB f rest)
          | otherwise = checkNoBreak (placeFlow env (spaceBefore (needBefore env stB (f : rest))) f rest)
        spaceBefore s = case switchedSet f of
          Just set | csColumns (sSet s) == 1 && (sBeforeSwitch s > 0 || any ((> 0) . snd) (sBlank s)) -> spaceBeforeSwitch env s set rest
          _ -> placeBlank env s f rest
        deferred = case f of
          FFigure i _ _ _ -> any (\case FFigure j _ _ _ -> i == j; _ -> False) (sDeferred st1)
          FSplitFigure {} -> f `elem` sDeferred st1
          -- the flow after a turned figure is never on its page
          FPageFigure {} -> True
          FSpreadFigure {} -> True
          _ -> False
        -- the spaces before a need-lines are those after the last block (golem-layout ADR 0043), a figure sent on by
        -- itself one too: a figure that waits keeps them, unless the breaks before it go on from their column (golem-layout ADR 0047)
        spaces = if waiting && null (sBreaks st) then sSpaces st1 else []
     in st1 {sSeen = True, sLastDeferred = deferred, sSpaces = spaces}

{- | Need-lines after need-lines, with no block between: the larger is
kept. When it is larger than the one judged before a space, the column
it was judged in is forgotten, so that the larger is judged before the
next space or before the block (golem-layout ADR 0035); one no larger is
met already. A need-lines kept after spaces placed after the block
before it is judged before them, as before a space after it, the spaces
not counted (golem-layout ADR 0043).
-}
needMore :: Env -> SrcSpan -> Int -> St -> St
needMore env sp n st = case sNeed st of
  Just (_, n0)
    | n <= n0 -> st
  _ -> needAfterSpaces env st {sNeed = Just (sp, n), sNeedAt = Nothing}

{- | A need-lines after the spaces written after the block before it,
with no break between, is judged before them ('needBeforeSpaces'), as
before a space after it (golem-layout ADR 0043). After a break, the
spaces are in a column the flow leaves, and the need-lines waits for the
next space or block.
-}
needAfterSpaces :: Env -> St -> St
needAfterSpaces env st
  | null (sSpaces st) || not (null (sBreaks st)) = st
  | otherwise = needBeforeSpaces env st

{- | The need-lines judged before the spaces written after the block
before ('needBeforeSpace'), their grid lines not counted
(golem-layout ADR 0043). In the column judged in, the spaces stay where
they are; when the flow goes on to a later column, they are placed again
there, as the spaces after a need-lines are: dropped at the top of the
column, and after the figures sent on placed there.
-}
needBeforeSpaces :: Env -> St -> St
needBeforeSpaces env st =
  let k = sum (map snd (sSpaces st))
      st1 = needBeforeSpace env st {sUsed = sUsed st - k}
   in if (sPage st1, sColumn st1) == (sPage st, sColumn st)
        then st1 {sUsed = sUsed st1 + k}
        else foldl' (placeSpace env) st1 (map fst (sSpaces st))

-- | A space of n grid lines, kept with the grid lines it took (golem-layout ADR 0043).
placeSpace :: Env -> St -> Int -> St
placeSpace env st n =
  let st1 = place env st (FSpace n) []
   in st1 {sSpaces = sSpaces st <> [(n, sUsed st1 - sUsed st)]}

{- | Need-lines before a space is judged there, the space not counted,
and kept with the column it was judged in: the block after the spaces is
judged again (golem-layout ADR 0027). Judged once in a column; judged
again if a break has gone on from it.
-}
needBeforeSpace :: Env -> St -> St
needBeforeSpace env st = case sNeed st of
  Nothing -> st
  Just (sp, n)
    | sNeedAt st == Just (sPage st, sColumn st) -> st
    | n > cap env st -> applyNeed env st {sNeedAt = Nothing}
    | otherwise ->
        let st1 = applyNeed env st {sNeedAt = Nothing}
         in st1 {sNeed = Just (sp, n), sNeedAt = Just (sPage st1, sColumn st1)}

{- | The need-lines before a block, after the breaks. Judged before the
spaces in the column the block is in, it holds when the first part of the
block fits there after them; else the block goes on, and in the columns
gone on to the need-lines is judged again, after the figures sent on and
the continued notes (golem-layout ADR 0025, 0027). Otherwise it is
judged here ('applyNeed').
-}
needBefore :: Env -> St -> [Flow] -> St
needBefore env st flows = case (sNeed st, sNeedAt st) of
  (Just (_, n), Just at)
    | at == (sPage st, sColumn st) ->
        keep env st {sNeed = Nothing, sNeedAt = Nothing} (\s -> if (sPage s, sColumn s) == at then needIn env s mempty (nextNeed env flows) else needLines env s n)
  (Nothing, Nothing) -> st
  _ -> applyNeed env st {sNeedAt = Nothing}

{- | Whether a figure waits, placing nothing where it is in the flow: a
figure after a figure sent on, or a turned figure that cannot take the
page now ('place', golem-layout ADR 0015, golem-driver ADR 0034).
-}
waitsBehind :: St -> Flow -> Bool
waitsBehind st = \case
  FFigure {} -> not (null (sDeferred st))
  FSplitFigure {} -> not (null (sDeferred st))
  FPageFigure {} -> not (null (sDeferred st) && sColumn st == 0 && sUsed st == 0 && null (sNotes st) && sNoteLines st == 0)
  FSpreadFigure {} -> not (null (sDeferred st) && sColumn st == 0 && sUsed st == 0 && null (sNotes st) && sNoteLines st == 0 && even (sPage st))
  _ -> False

{- | A heading of any level, with rules or without: the text before it is
not pulled before the figures waiting (root ADR 0652).
-}
isHeadingFlow :: Flow -> Bool
isHeadingFlow = \case
  FHeading {} -> True
  FRuled {frBody = RuledHeading {}} -> True
  _ -> False

{- | The blank lines go in the column of the first part of what follows;
at the top of a column they are dropped and recorded, never cut
(docs/adr ADR 0046). A heading at a recto starts its page first. The
next columns are gone on to until the blank lines and the first part fit
or the column is at its top: the figures sent on take the top of a
column gone on to and the continued notes its foot, and a column with
figures sent on is not at its top (golem-layout ADR 0025). The going on
stops at the top of a column, one with continued notes only too, where
the blank lines would be dropped anyway (docs/adr/0211).
-}
placeBlank :: Env -> St -> Flow -> [Flow] -> St
placeBlank env st0 f rest = case sBlank st0 of
  [] -> st0
  blanks ->
    let capacity = envCapacity env
        st1 = if startsRecto f then parityStart env odd st0 else st0
        total = foldl' (\a (_, n) -> min capacity (a + min capacity n)) 0 blanks
        -- at the top of a column the blank lines are dropped: nothing more is needed for them
        st2 = keep env st1 (\s -> if sUsed s == top s then 0 else total + needIn env s mempty (nextNeed env (f : rest)))
     in if sUsed st2 == top st2
          then foldl' (\s' (sp, _) -> addUnmet (DroppedBlank sp) s') st2 {sBlank = []} blanks
          else st2 {sUsed = sUsed st2 + total, sBlank = []}

{- | The spaces between the block before a switch from a set of one column
and the block after it (root ADR 0819), placed before the switch: across
the page, when they and the first part of the block after them fit the
columns of the set; else dropped, the set starting on the next page. At the
top of a column, and where a page break is before the block, they are
dropped, and the set starts there. The figures sent on and the continued
notes go before the switch, as before one without spaces.
-}
spaceBeforeSwitch :: Env -> St -> ColumnSet -> [Flow] -> St
spaceBeforeSwitch env st0 set rest
  | breakAfterSwitch (csColumns set) rest || sUsed st == top st = dropped st
  | needed <= free here started = st {sUsed = sUsed st + total}
  | otherwise = dropped (nextPage env st)
  where
    st = flushDeferred env st0 {sBlank = [], sBeforeSwitch = 0}
    here = env {envCapacity = sCapacity st}
    capacity = envCapacity here
    total = foldl' (\a n -> min capacity (a + max 0 (min capacity n))) 0 (sBeforeSwitch st0 : map snd (sBlank st0))
    dropped s = foldl' (\s' (sp, _) -> addUnmet (DroppedBlank sp) s') s (sBlank st0)
    -- without the height the columns are balanced to, which holds the body only (root ADR 0654)
    started = startSet here st {sBalanceHeight = Nothing} set (sUsed st + total)
    needed = max 1 $ case firstBlockAfter rest of
      OneLine -> 1
      -- a term with the first part of its definition
      FirstPartOf (FDefTerm ls : more) -> needIn here started (termNeed ls) (nextNeed here more)
      FirstPartOf flows -> needIn here started mempty (nextNeed here flows)

{- | A need-lines beyond the grid lines of the column is unmet and goes to
the next column; any other goes on until its lines are free or the
column is empty, the figures sent on and the continued notes counted in
the columns gone on to (golem-layout ADR 0025).
-}
applyNeed :: Env -> St -> St
applyNeed env st = case sNeed st of
  Nothing -> st
  Just (sp, n)
    | n > cap env st ->
        let st1 = addUnmet (UnmetNeedLines sp n) st {sNeed = Nothing}
         in if isEmpty st1 then st1 else nextColumn env st1
    | otherwise -> keep env st {sNeed = Nothing} (\s -> needLines env s n)

{- | The grid lines that a need-lines of @n@ asks to be 'free'. It is met
where the column has @n@ lines left without the height the columns are
balanced to, which holds the body only (root ADR 0654): it then asks for no
more than there are, and the block after it is placed by its own needs.
-}
needLines :: Env -> St -> Int -> Int
needLines env st n
  | free env st {sBalanceHeight = Nothing} >= n = min n (free env st)
  | otherwise = n

-- | At least one line and the lines placed, at most maxLines.
adjustLines :: Env -> St -> SrcSpan -> Int -> St
adjustLines env st sp k =
  let capacity = envCapacity env
      want = sAdjust st + k
      placed = sUsed st + sNoteLines st
      got = max (max 1 placed - capacity) (min (envMaxLines env - capacity) want)
      st1 = st {sAdjust = got}
      limit
        | got < want = AdjustNoRoom
        | placed >= 1 = AdjustLinesPlaced
        | otherwise = AdjustOneLine
   in if got /= want then addUnmet (UnmetAdjust sp got limit) st1 else st1

-- | A paragraph before a no-break or a keep-with-next keeps its last lines with what follows.
placeFlow :: Env -> St -> Flow -> [Flow] -> St
placeFlow env st f rest = case (f, keptNeed env rest) of
  (FParagraph kp ls, Just n) -> placeKept env (previousKeep kp) (placeLines env kp) st True ls n
  -- a stanza keeps its last verse lines as a paragraph its last lines (docs/adr/0205)
  (FStanza kp vs, Just n) -> placeKept env kp (placeStanza env kp) st True vs n
  (FContinued kp ls, Just n) -> placeKept env (previousKeep kp) (placeLines env kp) st False ls n
  (FDefTerm ls, Just n) ->
    let initial = case keepAhead rest of
          Just (_, requested, _, _) | requested > 0 -> st
          _ -> keep env st (\s -> needIn env s (termNeed ls) (nextNeed env rest))
     in placeKept env (previousKeep defaultKeep) (placeLines env defaultKeep) initial True ls n
  _ -> place env st f rest
  where
    previousKeep kp = case keepAhead rest of
      Just (_, requested, _, _)
        | requested > 0 ->
            kp {kLast = max (kLast kp) requested, kFirst = max 2 (kFirst kp)}
      _ -> kp

{- | The last kLast lines, or the whole paragraph of kLast lines or fewer
or of fewer than kFirst + kLast, go to the next column, not from an
empty one; of a stanza, its verse lines (docs/adr/0205, docs/adr/0261).
With 'defaultKeep', the last two lines, or the whole of three or fewer.
-}
placeKept :: Env -> Keep -> (St -> Bool -> [a] -> St) -> St -> Bool -> [a] -> Need -> St
placeKept env kp placeIn st isStart ls n =
  let st1 = placeIn st isStart ls
      len = length ls
      (front, back) = splitAt (len - (if kAll kp || len <= kLast kp || len - kLast kp < kFirst kp then len else kLast kp)) ls
      stA = placeIn st isStart front
      here = placeIn stA (isStart && null front) back
      fits s = needIn env s mempty n <= free env s
      fitsHere = sPage here == sPage stA && sColumn here == sColumn stA && fits here
   in if fits st1
        then st1
        else
          if fitsHere
            then here
            else if isEmpty stA || heldHere env stA then st1 else placeIn (nextColumn env stA) (isStart && null front) back

{- | A no-break or a keep-with-next waiting for the next flow
(docs/adr/0261): at the place of the first, the larger of the lines they
ask for.
-}
waitFor :: Unmet -> (Int, Bool) -> St -> St
waitFor u k st = case sNoBreak st of
  [] -> st {sNoBreak = [(u, sPage st, sColumn st, length (sSlots st), k)]}
  ws@((_, p, c, n, (k0, l0)) : _) ->
    let both = bimap (max k0) (l0 ||) k
     in st {sNoBreak = [(u', p, c, n, both) | (u', _, _, _, _) <- ws <> [(u, p, c, n, k)]]}

{- | The flow after a no-break must start in the column where the flow
before it ended; after a keep-with-next, its first part (docs/adr/0261).
Each control waiting that is not met is recorded.
-}
checkNoBreak :: St -> St
checkNoBreak st = case sNoBreak st of
  [] -> st
  ws@((_, p, c, n, (k, linesOnly)) : _) ->
    let linesIn = sum . map (slotLineCount linesOnly . snd) . drop n
        added
          | (sPage st, sColumn st) == (p, c) = let slots = sSlots st in sum (map (slotLineCount linesOnly . snd) (take (max 0 (length slots - n)) slots))
          | otherwise = maximum (0 : [linesIn (poSlots po) | po <- sDone st, poNumber po == p, poColumn po == c])
        met = added >= max 1 k
     in (if met then st else foldl' (\s' (u, _, _, _, _) -> addUnmet u s') st ws) {sNoBreak = []}

-- | The lines a slot holds; one for a figure or a code block, none when only the lines count.
slotLineCount :: Bool -> Slotted -> Int
slotLineCount linesOnly = \case
  SLine _ -> 1
  SHeading _ m -> max 1 m
  _ -> if linesOnly then 0 else 1

applyBreaks :: Env -> St -> St
applyBreaks env st
  | null (sBreaks st) = st
  | otherwise = foldl' (applyBreak env) st {sBreaks = []} (sBreaks st)

applyBreak :: Env -> St -> Pending -> St
applyBreak env st = \case
  PendingBreak k -> applyBreakKind env st k
  PendingStart of_ k -> startBefore env st of_ k

{- | The start of a section (docs/adr/0260) or of a paragraph of a style
with page-break (docs/adr/0261): to the next column unless the column is
empty; to the next page unless the page is empty; to an odd or an even
page, as @page-break recto and verso. Before a page, the figures sent on
and the continued notes are placed first. The page a section starts on
is recorded as its first page.
-}
startBefore :: Env -> St -> StartOf -> BreakKind -> St
startBefore env st of_ k =
  let st1 = case k of
        BreakColumn -> if isEmpty st then st else nextColumn env st
        BreakPage ->
          let st0 = flushDeferred env st
           in if isEmpty st0 && sColumn st0 == 0 then st0 else nextPage env st0
        BreakRecto -> parityStart env odd st
        BreakVerso -> parityStart env even st
   in case of_ of
        OfSection i -> st1 {sSections = sSections st1 <> [(i, sPage st1)]}
        OfParagraph _ -> st1

applyBreakKind :: Env -> St -> BreakKind -> St
applyBreakKind env st = \case
  BreakPage -> breakPage env st
  BreakRecto -> parityStart env odd st
  BreakVerso -> parityStart env even st
  BreakColumn
    -- a waiting turned figure is placed first, on a page of its own (golem-driver ADR 0034, 0039)
    | csColumns (sSet st) > 1 && not (any isPageFigure (sDeferred st)) -> nextColumn env st
    | otherwise -> breakPage env st

breakPage :: Env -> St -> St
breakPage env st
  -- a set of columns started below lines of the page is empty, its page is not (root ADR 0819)
  | top st > 0 = nextPage env st
  -- the page is closed even when empty; an empty page is blank
  | isEmpty st && sColumn st == 0 && not (afterPageFigure st) = blankPage env st
  -- the page after a turned figure is already a new page (golem-driver ADR 0039)
  | isEmpty st && sColumn st == 0 = st
  | otherwise = nextPage env st

place :: Env -> St -> Flow -> [Flow] -> St
place env st f rest = case f of
  FBookPart _ _ _ _ body -> foldBody st body
  FRuled {} -> placeRuled env st f rest
  FParagraph kp ls -> placeLines env kp st True ls
  FStanza kp vs -> placeStanza env kp st True vs
  FContinued kp ls -> placeLines env kp st False ls
  -- the space before a table only below the first line of a column (golem-driver ADR 0031);
  -- in the columns gone on to, the header and the first row are kept together (golem-layout ADR 0025)
  -- the caption with the lines it touches (docs/adr/0262)
  FTable i sp0 h rows capt below -> keptRows env st i $ \keeps s0 ->
    if envKeepParts env /= KeepColumn
      then
        let space = if sUsed s0 == top s0 then 0 else sp0
            started = if space <= free env s0 then s0 {sUsed = sUsed s0 + space} else nextColumn env s0
            placed = placeTableAcross env started i h rows capt below
         in if maybe True (\k -> keptIn k (rowPartsOf s0 placed rows)) keeps then Just placed else Nothing
      else
        let sp = if sUsed s0 == top s0 then 0 else sp0
            headed = tableHead h rows capt below
         in if sp + headed <= free env s0 || isEmpty s0
              then tableAt env s0 i (sUsed s0 + max 0 (min sp (free env s0))) headed (\s -> placeTable keeps env s i h rows capt below)
              else let st1 = keep env (nextColumn env s0) (const headed) in tableAt env st1 i (sUsed st1) headed (\s -> placeTable keeps env s i h rows capt below)
  FDefTerm ls
    | envKeepParts env /= KeepColumn -> placeLines env (Keep 1 1 False) st True ls
    | otherwise -> placeLines env defaultKeep (keep env st (\s -> needIn env s (termNeed ls) need)) True ls
  -- the notes of a heading count as the notes of a line do (golem-layout ADR 0013)
  FHeading _ recto n ls ->
    let st1 = if recto then parityStart env odd st else keep env st (\s -> needIn env s (Need n (noteLinesOf ls)) need)
        st2 = if headingNeed env st1 n ls <= free env st1 || isEmpty st1 then st1 else nextColumn env st1
     in putBlock env st2 n ls
  -- figures keep the order written: after a figure sent on, the next ones wait too (golem-layout ADR 0015)
  -- a split figure waits whole; placed, its parts follow its first with nothing between (root ADR 0623)
  FSplitFigure _
    | not (null (sDeferred st)) -> deferFigure st f
    | otherwise ->
        let res = placeDeferred env st [f]
         in if null (sDeferred res) then res else recordDeferredOrigin st res f
  FFigure i n labels marks
    | not (null (sDeferred st)) -> deferFigure st f
    | otherwise -> case spotOf env st i n of
        SpotAt u -> putSlot st {sUsed = u} n (SFigure i) labels marks
        -- left out of an empty column by the frames of wrap around (root ADR 0456)
        SpotUnplaced -> addUnmet (UnplacedBlock i) st
        SpotNone -> deferFigure st f
  -- a turned figure takes a page with nothing on it, or waits (golem-driver ADR 0034)
  FPageFigure i labels marks
    | null (sDeferred st) && sColumn st == 0 && sUsed st == 0 && null (sNotes st) && sNoteLines st == 0 -> pageFigure env st {sAdjust = 0} i labels marks
    | otherwise -> deferFigure st f
  -- a figure across a spread takes an even page with nothing on it and the page after it, or waits (root ADR 0509)
  FSpreadFigure i labels marks
    | null (sDeferred st) && sColumn st == 0 && sUsed st == 0 && null (sNotes st) && sNoteLines st == 0 && even (sPage st) -> spreadFigure env st {sAdjust = 0} i labels marks
    | otherwise -> deferFigure st f
  FWrapped i n labels marks beside ->
    let st0 = flushFigures env st
        size = max n (length beside)
        -- the continued notes take the foot of the columns gone on to (golem-layout ADR 0025);
        -- the figure fits with the notes of its side lines and their separator (root ADR 0443)
        kept = keep env st0 (\s -> needIn env s (Need size (noteLinesOf beside)) mempty)
     in case spotOf env kept i n of
          -- past the frames of wrap around it overlaps, with its side lines (root ADR 0456)
          SpotAt u ->
            let st1 = kept {sUsed = u}
                st2 = putSlot st1 0 (SWrapped i) labels marks
                placed = placeLines env defaultKeep st2 False beside
                -- the side lines their notes send on take the next column from its top (golem-driver ADR 0005)
                sentOn = (sPage placed, sColumn placed) /= (sPage st2, sColumn st2)
             in if sentOn then placed else placed {sUsed = max (sUsed st1 + size) (sUsed placed)}
          SpotNone -> place env (nextColumn env kept) f rest
          -- left out, its side lines are lines of the column (root ADR 0456)
          SpotUnplaced -> placeLines env defaultKeep (addUnmet (UnplacedBlock i) kept) False beside
  FBreak k -> st {sBreaks = sBreaks st <> [PendingBreak k]}
  FSection of_ k -> st {sBreaks = sBreaks st <> [PendingStart of_ k]}
  FCode g caption first kp cont ls -> placeCode env st (g, caption, first, kp, cont) True ls
  FSwitchColumns set -> switchColumns env st set
  -- the set of columns stays up to the next one, and the index goes back to it (root ADR 0717)
  FSetColumns _ set -> (switchColumns env st set) {sOuter = set {csFirstLine = 0}}
  FRestoreColumns
    | isEmpty st && sColumn st == 0 && top st == 0 -> st {sSet = sOuter st}
    | otherwise -> (nextPage env st) {sSet = sOuter st}
  -- nothing at the top of a column, nor of a part of a box (docs/adr/0271)
  FSpace n
    | sUsed st == top st || atBoxStart st -> st
    | otherwise -> st {sUsed = sUsed st + max 0 (min n (free env st))}
  -- the controls of page breaks are handled in placeAll (docs/adr ADR 0030)
  FNoBreak _ -> st
  FNoBreakLines {} -> st
  FKeepNext {} -> st
  FNeedLines _ _ -> st
  FAdjustLines _ _ -> st
  FMaster _ -> st
  FBlank _ _ -> st
  {- a box (docs/adr/0271): where its grid lines before, the first part
  of its body and its grid lines after fit; its body placed as outside a
  box, each part of it in a column closed by its grid lines after; the
  room kept for those that its last part does not take, as when that part
  has no text line, goes to the continued notes first (root ADR 0444) -}
  FBoxed i kb ka body ->
    let st1 = keep env st (\s -> kb + ka + needIn env s mempty (nextNeed env body))
        inBox = foldBody (openBox st1 {sBox = Just (BoxAt i kb ka 0 False)}) body
        closed = closeBox inBox
        ends = [bsLast b + 1 | b <- drop (length (sBoxes inBox)) (sBoxes closed)]
     in drainPendingNotes env closed {sBox = Nothing, sUsed = maximum (sUsed closed : ends)}
  where
    need = nextNeed env rest
    foldBody s0 body = foldl' (\s (g, more) -> step env s g (more <> rest)) s0 [(g, drop k body) | (k, g) <- zip [1 ..] body]

{- | Another set of columns (root ADR 0025, root ADR 0717): from a set of
one column, after the lines used on its page, unless none are left; from
a set of more columns, on the next page, unless nothing is on this one.
The set ends at the type area or above the footnotes, whichever comes
first (root ADR 0030, root ADR 0441).
-}
switchColumns :: Env -> St -> ColumnSet -> St
switchColumns env st set =
  let st1 = flushDeferred env st
   in if (csColumns (sSet st1) == 1 && typeAreaFree env st1 > 0) || (isEmpty st1 && sColumn st1 == 0)
        then startSet env st1 set (sUsed st1)
        else (nextPage env st1) {sSet = set {csFirstLine = 0}}

-- | How a code block is placed: its geometry, the grid lines of its caption, 'fcFirst', 'fcKeep' and 'fcContinued'.
type CodeLook = (CodeGeometry, Int, Int, Keep, Bool)

{- | A code block: as many rows as their grid lines fit in the column and
its keep lets it (root ADR 0811), the rest in the next column; at least one
row in an empty column (golem-driver ADR 0017). The first part has its
caption and the rows of its file name; a part before the last has a row for
the text that it continues (golem-driver ADR 0023).
-}
placeCode :: Env -> St -> CodeLook -> Bool -> [LineBox] -> St
placeCode env st0 c isFirst ls = placeCodeFrom env st0 (maybe 0 lbId (listToMaybe ls)) c isFirst ls

{- | 'placeCode' of a code block by the id of its first row: a part ends
before an area of a frame of wrap around as at the end of a column, and
the next part is placed past it in the column (root ADR 0456). An empty
column that the least part fits without the frames, but past them not,
leaves the code block out.
-}
placeCodeFrom :: Env -> St -> Int -> CodeLook -> Bool -> [LineBox] -> St
placeCodeFrom env st ident c isFirst ls = either undefined id (placeCodeFromStep Nothing env st ident c isFirst ls)

placeCodeFromStep :: Maybe Int -> Env -> St -> Int -> CodeLook -> Bool -> [LineBox] -> Either (St, Bool, [LineBox]) St
placeCodeFromStep targetP env st0 ident (g, cap0, first, kp, cont) = go False st0
  where
    stepCol s isFirst ls =
      let s' = nextColumn env s
       in case targetP of
            Just tp | sPage s' > tp -> Left (s', isFirst, ls)
            _ -> go False s' isFirst ls
    -- the areas of the frames that end the room of the column before its end
    cutsRoom s = [a | (a, b) <- avoidHere env s ident, b > sUsed s, a < sUsed s + free env s]
    -- @unkept@: no place of the column, empty or with only headings, holds a part of the keep of the block,
    -- so its rows are placed there as many as fit (root ADR 0811)
    go _ st _ [] = Right st
    go unkept st isFirst ls
      | kept > 0 = put kept
      | not unkept && (isEmpty st || sHeadingOnly st) = case spotOf env st ident (spanOf wanted) of
          SpotAt v | v /= sUsed st && keptAt (st {sUsed = v}) > 0 -> go False (st {sUsed = v}) isFirst ls
          _ -> go True st isFirst ls
      | unkept && fits >= least = put fits
      | null (cutsRoom st) = if unkept && isEmpty st then put least else stepCol st isFirst ls
      | otherwise = case spotOf env st ident (spanOf (if unkept then least else wanted)) of
          SpotAt v
            | v /= sUsed st -> go unkept (st {sUsed = v}) isFirst ls
            -- an empty column that it does not fit even without the frames
            | unkept || wanted == least -> put least
            | otherwise -> stepCol st isFirst ls
          SpotUnplaced -> Right (addUnmet (UnplacedBlock ident) st)
          SpotNone -> stepCol st isFirst ls
      where
        len = length ls
        captionRows = if isFirst then cap0 else 0
        least = codeLeast first isFirst len
        wanted = codeFirstRows kp isFirst least len
        spanOf j = captionRows + codeSpan g (j + (if cont && j < len then 1 else 0))
        fitsAt s =
          let room = minimum (free env s : [max 0 (a - sUsed s) | a <- cutsRoom s])
           in length (takeWhile (\j -> headingNeed env s (spanOf j) (take j ls) <= room) [1 .. len])
        keptAt = codeRowsKept kp isFirst least len . fitsAt
        fits = fitsAt st
        kept = codeRowsKept kp isFirst least len fits
        put k =
          let (part, rest) = splitAt k ls
              n = spanOf k
              l0 = maybe 0 lbId (listToMaybe part)
              placed
                | all (null . lbNotes) part = putSlot st n (SCode l0 k n) (concatMap lbLabels part) (concatMap lbMarks part)
                | otherwise = (putBlock env st n part) {sSlots = (sUsed st, SCode l0 k n) : sSlots st, sHeadingOnly = False}
              st1 = if shortCodePart kp isFirst len k then addUnmet (ShortCodePart ident) placed else placed
           in if null rest
                then Right st1
                else
                  -- the next part past the frame in the column, or in the next column
                  if null (cutsRoom st1)
                    then stepCol st1 False rest
                    else go False st1 False rest

{- | Lines of one paragraph; orphans and widows are moved, by the keep of
the paragraph (docs/adr/0261). A paragraph of keep-all-lines that its
column does not hold starts the next column; one that an empty column
does not hold either is broken, and that is recorded ('SplitKept'). A
part shorter than its keep placed in an empty column is recorded
('ShortPart').
-}
placeLines :: Env -> Keep -> St -> Bool -> [LineBox] -> St
placeLines _ _ st _ [] = st
placeLines env kp0 st0 isStart0 ls0@(l0 : _) = either undefined id (placeLinesFrom Nothing env (lbId l0) kp0 st0 isStart0 ls0)

placeLinesFrom :: Maybe Int -> Env -> Int -> Keep -> St -> Bool -> [LineBox] -> Either (St, Keep, Bool, [LineBox]) St
placeLinesFrom _ _ _ _ st _ [] = Right st
placeLinesFrom targetP env pid kp0 st0 isStart0 ls0 = go kp0 st0 isStart0 ls0
  where
    stepCol kp s isStart' ls' =
      let s' = nextColumn env s
       in case targetP of
            Just tp | sPage s' > tp -> Left (s', kp, isStart', ls')
            _ -> go kp s' isStart' ls'
    go _ st _ [] = Right st
    go kp st isStart ls
      | Just (required, source) <- hard,
        k0 < required,
        roomForLine env normal ls =
          if isEmpty st && fitting env normal ls < required
            then Right (addUnmet (UnplaceablePrefix source required) st)
            else stepCol kp st isStart ls
      | sAdjust st < 0 && isEmpty st && not (roomForLine env st ls) = stepCol kp st isStart ls
      | kAll kp && isStart && k0 < n =
          if isEmpty st || sHeadingOnly st
            then go kp {kAll = False} (addUnmet (SplitKept pid) st) isStart ls
            else stepCol kp st isStart ls
      | k >= n = Right (putLines env st ls)
      | otherwise =
          let short =
                [ShortPart FirstPart pid (kFirst kp) k | forced, isStart, k < kFirst kp]
                  <> [ShortPart LastPart pid (kLast kp) (n - k) | forced, n - k < kLast kp]
              (taken, left) = putLinesTake env k st ls
              st1 = foldl' (flip addUnmet) taken short
           in stepCol kp st1 (isStart && k == 0) left
      where
        n = length ls
        k0 = fitting env st ls
        emptyish = isEmpty st || (sHeadingOnly st && roomForLine env st ls)
        k2 = splitAtBreak kp isStart n k0
        forced = emptyish && (k2 == 0 || initialRowsSplit)
        -- The widow line kept would split the initial rows here and in every empty column after this one: the rows
        -- that fit are placed (root ADR 0476 I1, I2). A longer column on the way takes the paragraph as it asks.
        initialRowsSplit = case hard of
          Just (required, _) -> k0 >= required && all ((< required) . splitAtBreak kp isStart n) (k0 : map (\column -> fitting env column ls) (normal : later))
          Nothing -> False
        selected = if forced then max 1 (min n k0) else k2
        -- A cut may not enter a later paragraph's hard prefix in a wrapped run.
        k
          | Map.null (envHardPrefixes env) = selected
          | otherwise = minimum (selected : [offset | (offset, line) <- zip [0 ..] (take selected ls), Just (required, _) <- [Map.lookup (lbId line) (envHardPrefixes env)], selected < offset + required, offset > 0 || roomForLine env normal ls])
        hard = listToMaybe ls >>= (\line -> Map.lookup (lbId line) (envHardPrefixes env))
        normal = normalOf (sCapacity st)
        later = map normalOf (maybeToList (sNextCapacity st))
        -- An empty column of a master frame with so many grid lines, which the pages gone on to may have changed (root ADR 0530).
        normalOf capacity = openBox ((initialState env) {sBox = sBox st, sCapacity = capacity})

{- | The verse lines of a stanza (docs/adr/0180): a verse line is not
broken between columns, and a column neither ends with the first verse
line of a stanza alone nor starts with its last alone, as 'placeLines'
counts lines. A stanza that cannot be placed so in an empty column, or in
a column of nothing but headings, places as many verse lines as fit, or
breaks its first verse line as a paragraph when none fits.
-}
placeStanza :: Env -> Keep -> St -> Bool -> [[LineBox]] -> St
placeStanza _ _ st _ [] = st
placeStanza env kp0 st0 isStart0 vs0 = either undefined id (placeStanzaFrom Nothing env (maybe 0 lbId (listToMaybe (concat vs0))) kp0 st0 isStart0 vs0)

placeStanzaFrom :: Maybe Int -> Env -> Int -> Keep -> St -> Bool -> [[LineBox]] -> Either (St, Keep, Bool, [[LineBox]]) St
placeStanzaFrom _ _ _ _ st _ [] = Right st
placeStanzaFrom targetP env pid kp0 st0 isStart0 vs0 = go kp0 st0 isStart0 vs0
  where
    stepCol kp s isStart' vs' =
      let s' = nextColumn env s
       in case targetP of
            Just tp | sPage s' > tp -> Left (s', kp, isStart', vs')
            _ -> go kp s' isStart' vs'
    go _ st _ [] = Right st
    go kp st isStart vs =
      let n = length vs
          room = fitting env st (concat vs)
          k0 = length (takeWhile (<= room) (drop 1 (scanl (+) 0 (map length vs))))
          k2 = splitAtBreak kp isStart n k0
          putVerses s = putLines env s . concat
          split forced k =
            let short =
                  [ShortPart FirstPart pid (kFirst kp) k | forced, isStart, k < kFirst kp]
                    <> [ShortPart LastPart pid (kLast kp) (n - k) | forced, n - k < kLast kp]
             in stepCol kp (foldl' (flip addUnmet) (putVerses st (take k vs)) short) False (drop k vs)
          emptyish = isEmpty st || (sHeadingOnly st && roomForLine env st (concat vs))
       in if kAll kp && isStart && k0 < n
            then
              if isEmpty st || sHeadingOnly st
                then go kp {kAll = False} (addUnmet (SplitKept pid) st) isStart vs
                else stepCol kp st isStart vs
            else
              if k2 >= n
                then Right (putVerses st vs)
                else
                  if k2 > 0
                    then split False k2
                    else
                      if emptyish
                        then case vs of
                          v : more
                            | k0 == 0 ->
                                let st1 = placeLines env defaultKeep st isStart v
                                    short = [ShortPart LastPart pid (kLast kp) (n - 1) | n - 1 < kLast kp, not (null more)]
                                 in go kp (foldl' (flip addUnmet) st1 short) False more
                          _ -> split True k0
                        else stepCol kp st isStart vs

{- | A paragraph or heading with rules (golem-driver ADR 0027): the area of
its rule before, its lines and the area of its rule after as one block.
A paragraph's block fits by its grid lines alone, its notes go on when
they do not fit; a heading's counts its notes (golem-layout ADR 0013).
A block that ends at the end of the column counts its rule after at
the edge; one that does not fit an empty column is broken.
-}
placeRuled :: Env -> St -> Flow -> [Flow] -> St
placeRuled env st fr rest = case sJoin st of
  Just j
    | frJoined fr,
      Just b <- frBefore fr,
      not (isRecto (frBody fr)),
      Just placed <- settleRuled env st fr rest (Just (j, b)) ->
        placed
  -- a block that cannot share the area in this column starts in the next one, after the rule of its own (root ADR 0449)
  Just _
    | frJoined fr,
      isJust (frBefore fr),
      not (isRecto (frBody fr)) ->
        placeRuled env (nextColumn env (flushJoin env st)) fr rest
  Just _ -> placeRuled env (flushJoin env st) fr rest
  Nothing ->
    let st1 = if isRecto (frBody fr) then parityStart env odd st else st
        -- a ruled paragraph of keep-with-next goes whole with the first part of what follows (docs/adr/0261)
        keepNext = case (frBody fr, keepAhead rest) of
          (RuledLines {}, Just (_, _, n, _)) | n > 0 -> keptNeed env rest
          _ -> Nothing
        st2
          | isHeadingBody (frBody fr) && not (isRecto (frBody fr)) = keep env st1 (\s -> needIn env s (planParts fr (planOf env s fr rest Nothing)) (nextNeed env rest))
          | Just kn <- keepNext = keep env st1 (\s -> needIn env s (planParts fr (planOf env s fr rest Nothing)) kn)
          | otherwise = st1
     in case settleRuled env st2 fr rest Nothing of
          Just placed -> placed
          Nothing
            | isEmpty st2 -> splitRuled env st2 fr rest
            | otherwise ->
                let st3 = nextColumn env st2
                 in fromMaybe (splitRuled env st3 fr rest) (settleRuled env st3 fr rest Nothing)

{- | A block placed here when its block fits the room. Its rule after
shares an area with the next block's rule before only when that block
goes on in this column (golem-driver ADR 0027, 「隣り合う罫線」);
otherwise the area is its own and is counted in the block, so that the
rule stays in the column.
-}
settleRuled :: Env -> St -> Flow -> [Flow] -> Maybe ((Int, RuleGrid, RuleSide, Int), RuleSide) -> Maybe St
settleRuled env st fr rest joined =
  let fits plan = planNeed env st fr plan <= free env st
      shared = planOf env st fr rest joined
      own = planOf env st fr [] joined
      placed = commitRuled env st fr shared
   in if fits shared && settlesAfter env placed rest
        then Just placed
        else if fits own then Just (commitRuled env st fr own) else Nothing

{- | Whether the rule after that waits stays in the column: the next block
takes it into its area in this column, or its own area fits the room.
-}
settlesAfter :: Env -> St -> [Flow] -> Bool
settlesAfter env st rest = case sJoin st of
  Nothing -> True
  Just j -> case flattenBookParts rest of
    next@FRuled {frJoined = True, frBefore = Just b} : later
      | not (isRecto (frBody next)),
        isJust (settleRuled env st next later (Just (j, b))) ->
          True
    _ -> maybe True ((<= free env st) . snd) (ownAfter env st)

commitRuled :: Env -> St -> Flow -> Plan -> St
commitRuled env st fr (k1, before, k2, after, waiting) =
  let st1 = st {sRules = sRules st <> before, sUsed = sUsed st + k1, sJoin = Nothing}
      st2 = case frBody fr of
        RuledLines _ ls -> putLinesReserveFrom env (length ls - 1 + k2) st1 ls
        RuledHeading _ n ls -> (putBlock env st1 n ls) {sHeadingOnly = isEmpty st || sHeadingOnly st}
   in st2 {sRules = sRules st2 <> after, sUsed = min (sUsed st2 + k2) (max (sUsed st2) (cap env st2 - sNoteLines st2)), sJoin = waiting}

{- | A block that does not fit an empty column (golem-driver ADR 0027,
0035): the lines of a paragraph are broken as any paragraph's, without
its rules and their areas; a heading drops its rule after, then its
rule before, until it fits.
-}
splitRuled :: Env -> St -> Flow -> [Flow] -> St
splitRuled env st0 fr rest =
  let st = if isEmpty st0 then st0 else nextColumn env st0
      (k1, before, _, _, _) = planOf env st fr rest Nothing
   in case frBody fr of
        RuledLines kp ls -> placeLines env kp st True ls
        RuledHeading _ n ls ->
          let (_, _, k2, after, _) = planOf env st fr [] Nothing
           in if k1 + headingNeed env st n ls + k2 <= free env st
                then commitRuled env st fr (k1, before, k2, after, Nothing)
                else
                  if k1 + headingNeed env st n ls <= free env st
                    then commitRuled env st fr (k1, before, 0, [], Nothing)
                    else putBlock env st n ls

-- | The rule after of the block before, in its own area: nothing shares it.
flushJoin :: Env -> St -> St
flushJoin env st = case ownAfter env st of
  Nothing -> st
  Just (rule, k) -> st {sRules = sRules st <> [rule], sUsed = sUsed st + min k (free env st), sJoin = Nothing}

-- | The rule after that waits, in its own area: the rule and the grid lines of the area.
ownAfter :: Env -> St -> Maybe (PlacedRule, Int)
ownAfter env st = case sJoin st of
  Nothing -> Nothing
  Just (aid, g@(RuleGrid p h), a, aLast) ->
    let (ki, offi) = ruleAfter g a 0
        (k, off)
          | aLast + 1 + ki >= cap env st - sNoteLines st = ruleAfterAtEnd g a {rsdOutside = if sNoteLines st > 0 then Nothing else rsdOutside a}
          | otherwise = (ki, offi)
     in Just (PlacedRule aid False (fromIntegral aLast * p + h + off), k)

{- | A table: rows whole, a page break between rows repeats the header
without its labels, notes and marks (golem-driver ADR 0008). The
repeated header and the next row go on past the columns that the figures
sent on and the continued notes leave too little of (golem-layout ADR 0025).
-}
placeTable :: Maybe (Int, Int) -> Env -> St -> Int -> [LineBox] -> [[LineBox]] -> [LineBox] -> Bool -> Maybe St
placeTable keeps env st i h rows capt below =
  let st0 = if below then st else putLines env st capt
      start = sUsed st0
      st1 = putLines env st0 h
      -- the last row takes the caption below with it (docs/adr/0262)
      withCaption rest r = if below && null rest then r <> capt else r
      {- a part of the table: from its first grid line, with the header row
      or not; whether it is the first part, and the state before each row of
      the part in the column, to break before one of them (root ADR 0646) -}
      rowsFrom stc first headed _ _ [] = Just (segment stc first headed)
      rowsFrom stc first headed isFirst part (r : rest)
        -- a row over a frame of wrap around goes on past it in the column, without the header row again (root ADR 0456)
        | past /= sUsed stc && length r' <= cap env stc - past - sNoteLines stc =
            rowsFrom (segment stc first headed) {sUsed = past} past False isFirst part (r : rest)
        | past == sUsed stc && (fitting env stc r' >= length r' || sUsed stc == first + (if headed then length h else 0)) =
            rowsFrom (putLines env stc r) first headed isFirst (part <> [(stc, first, headed, r : rest)]) rest
        | otherwise = case keeps of
            Nothing -> breakBefore stc first headed (r : rest)
            Just (kf, kl) ->
              let placed = length part
                  -- the rows left after the break are at least keep-last-rows
                  kept = placed - max 0 (kl - length (r : rest))
               in if kept < kf || (not isFirst && kept < kl)
                    then Nothing
                    else case drop kept part of
                      (stk, firstk, headedk, rowsk) : _ -> breakBefore stk firstk headedk rowsk
                      [] -> breakBefore stc first headed (r : rest)
        where
          r' = withCaption rest r
          past = clearFrom (avoidHere env stc i) (sUsed stc) (length r')
      -- the part closed here and the rows from the next column, the header row again
      breakBefore stc first headed rs = case rs of
        [] -> Just (segment stc first headed)
        r : rest ->
          let r' = withCaption rest r
              closed = segment stc first headed
              fresh0 = keep env (nextColumn env closed) (const (length h + length r'))
              -- the header row again and the row off the frames of wrap around (root ADR 0456)
              fresh = case spotOf env fresh0 i (length h + length r') of
                SpotAt v -> fresh0 {sUsed = v}
                _ -> fresh0
              repeated = putLines env fresh [l {lbNotes = [], lbLabels = [], lbMarks = []} | l <- h]
           in rowsFrom repeated (sUsed fresh) True False [] rs
      headerEnd first headed = if null h || not headed then Nothing else Just (first + length h - 1)
      segment stc first headed
        | sUsed stc <= first = stc
        | otherwise = stc {sTables = sTables stc <> [TableSegment i first (headerEnd first headed) (sUsed stc - 1)]}
   in (\placed -> if below then putLines env placed capt else placed) <$> rowsFrom st1 start True True [] rows

{- | A table placed by @at@ with the body rows that keep-first-rows and
keep-last-rows ask for on each side of every break (root ADR 0646): from
here, or else from the start of the next column once; else as before
them, recorded ('UnkeptTableRows'). With both 1, as before them.
-}
keptRows :: Env -> St -> Int -> (Maybe (Int, Int) -> St -> Maybe St) -> St
keptRows env st i at
  | keeps == (1, 1) = ordinary st
  | otherwise = case at (Just keeps) st of
      Just placed -> placed
      Nothing
        | isEmpty st -> unkept (ordinary st)
        | otherwise -> let moved = nextColumn env st in fromMaybe (unkept (ordinary moved)) (at (Just keeps) moved)
  where
    keeps = (pbKeepFirstRows (envBreaking env), pbKeepLastRows (envBreaking env))
    ordinary s = fromMaybe s (at Nothing s)
    unkept = addUnmet (UnkeptTableRows i)

{- | The body rows of a table in each column they are placed in, in order,
of the columns closed after @before@ and the column of @after@.
-}
rowPartsOf :: St -> St -> [[LineBox]] -> [Int]
rowPartsOf before after rows =
  let firsts = Map.fromList [(lbId l, ()) | l : _ <- rows]
      closed = reverse (takeWhile (\po -> (poNumber po, poColumn po) >= (sPage before, sColumn before)) (sDone after))
      columns = [poSlots po | po <- closed] <> [sSlots after]
   in filter (> 0) [length [() | (_, SLine l) <- slots, Map.member l firsts] | slots <- columns]

-- | Whether every break has kf parts or more before it and kl or more after it (root ADR 0646).
keptIn :: (Int, Int) -> [Int] -> Bool
keptIn (kf, kl) parts = all (>= kf) (take (length parts - 1) parts) && all (>= kl) (drop 1 parts)

{- | A table from grid line @u@ of its column, placed by @continue@ (root
ADR 0456): there when its header row and first row (@headed@ grid lines)
miss the areas of the frames of wrap around; else past them when they fit
there, else in the next column. An empty column that they fit without the
frames, but past them not, leaves the table out.
-}
tableAt :: Env -> St -> Int -> Int -> Int -> (St -> Maybe St) -> Maybe St
tableAt env st i u headed continue = case spotFrom env st i u headed of
  SpotAt v -> continue st {sUsed = v}
  SpotUnplaced -> Just (addUnmet (UnplacedBlock i) st)
  SpotNone ->
    let st1 = keep env (nextColumn env st) (const headed)
     in tableAt env st1 i (sUsed st1) headed continue

{- | Within page/spread retention, a header is repeated when a physical
page changes, while columns of the same page may separate whole rows.
-}
placeTableAcross :: Env -> St -> Int -> [LineBox] -> [[LineBox]] -> [LineBox] -> Bool -> St
placeTableAcross env initial ident header rows caption below =
  finish (go True initial (sUsed initial) Nothing groups)
  where
    groups = [(False, caption) | not below && not (null caption)] <> [(True, header) | not (null header)] <> [(False, row) | row <- rows] <> [(False, caption) | below && not (null caption)]
    repeated = [line {lbNotes = [], lbLabels = [], lbMarks = []} | line <- header]
    record state first headerEnd
      | sUsed state <= first = state
      | otherwise =
          let segment = TableSegment ident first headerEnd (sUsed state - 1)
           in case reverse (sTables state) of
                previous : earlier
                  | tsTable previous == ident && tsLast previous + 1 == first ->
                      state {sTables = reverse earlier <> [previous {tsLast = tsLast segment, tsHeaderEnd = tsHeaderEnd previous <|> headerEnd}]}
                _ -> state {sTables = sTables state <> [segment]}
    finish (state, first, headerEnd) = record state first headerEnd
    go _ state first headerEnd [] = (state, first, headerEnd)
    go True state first headerEnd tailGroups@[(False, row), (False, captionLines)]
      | below,
        not (null caption),
        captionLines == caption,
        Just source <- envBookPartSpan env =
          let closed = record state first headerEnd
              run start _ =
                let mustRepeat = sPage start /= sPage state && not (null repeated)
                    withHeader = if mustRepeat then putLines env start repeated else start
                    headingEnd = if mustRepeat then Just (sUsed withHeader - 1) else Nothing
                 in finish (go False withHeader (sUsed start) headingEnd tailGroups)
              retained = map lbId (row <> captionLines)
              kept = placeBookPart env run closed (envKeepParts env) source "表の末尾とキャプション" retained [FContinued defaultKeep (row <> captionLines)]
           in (kept, sUsed kept, Nothing)
    go retain state first headerEnd ((isHeader, lines') : remaining) = placeGroup False state first headerEnd
      where
        placeGroup retried here beginning headingEnd
          | fitting env here lines' >= length lines' || isEmpty here =
              let isCaption = not (null caption) && lines' == caption
                  bordered = if isCaption && below then record here beginning headingEnd else here
                  after = putLines env bordered lines'
                  beginning' = if isCaption then sUsed after else beginning
                  headingEnd'
                    | isCaption = Nothing
                    | isHeader = Just (sUsed after - 1)
                    | otherwise = headingEnd
               in go retain after beginning' headingEnd' remaining
          | otherwise =
              let closed = record here beginning headingEnd
                  fresh = nextColumn env closed
                  mustRepeat = sPage fresh /= sPage here && not isHeader && not retried && not (null repeated)
                  afterHeader = if mustRepeat then putLines env fresh repeated else fresh
                  endHeader = if mustRepeat then Just (sUsed afterHeader - 1) else Nothing
               in placeGroup (retried || mustRepeat) afterHeader (sUsed fresh) endHeader

{- | The label of each page by its number (docs/adr/0260), from the
sections given and the first pages the pagination recorded.
-}
pageLabels :: Map Int Section -> [PageOutAt position] -> Map Int PageLabel
pageLabels sections ps =
  pageLabelsOf sections (Map.fromListWith (flip (<>)) [(poNumber p, poSections p) | p <- ps]) (maximum (0 : map poNumber ps))

-- | The page label of each label (docs/adr/0260).
labelPages :: Map Int Section -> [PageOutAt position] -> Map Text PageLabel
labelPages sections ps =
  let labels = pageLabels sections ps
   in Map.fromList [(l, Map.findWithDefault (plainLabel (poNumber p)) (poNumber p) labels) | p <- ps, l <- poLabels p]

-- | The page label of each index mark (golem-driver ADR 0007, docs/adr/0260).
markPages :: Map Int Section -> [PageOutAt position] -> Map SrcSpan PageLabel
markPages sections ps =
  let labels = pageLabels sections ps
   in Map.fromList [(m, Map.findWithDefault (plainLabel (poNumber p)) (poNumber p) labels) | p <- ps, m <- poMarks p]

-- | The most rounds of the fixed point of page-number references (S2).
maxIterations :: Int
maxIterations = 5

figureKey :: Flow -> Maybe Int
figureKey = \case
  FFigure i _ _ _ -> Just i
  FSplitFigure (FFigure i _ _ _ : _) -> Just i
  FPageFigure i _ _ -> Just i
  FSpreadFigure i _ _ -> Just i
  _ -> Nothing

deferFigure :: St -> Flow -> St
deferFigure st f = recordDeferredOrigin st (st {sDeferred = sDeferred st <> [f]}) f

recordDeferredOrigin :: St -> St -> Flow -> St
recordDeferredOrigin origSt resSt f =
  let origins = case figureKey f of
        Just i -> Map.insertWith (\_ old -> old) i (sPage origSt) (sDeferredOrigins resSt)
        Nothing -> sDeferredOrigins resSt
   in resSt {sDeferredOrigins = origins}

data ResumeGrid
  = -- | a flow, and how many flows of the interval are after it
    RFlow !Int !Flow
  | RLines !Int !Keep !Bool ![LineBox]
  | RStanza !Int !Keep !Bool ![[LineBox]]
  | RCode !Int !CodeLook !Bool ![LineBox]
  deriving stock (Eq, Show)

data ResumeGridKey
  = RKFlow !Int
  | RKLines !Int !Int !Keep !Bool !Int
  | RKStanza !Int !Int !Keep !Bool !Int !Int
  | RKCode !Int !Int !Bool !Int
  deriving stock (Eq, Ord)

resumeGridKey :: [ResumeGrid] -> Maybe ResumeGridKey
resumeGridKey [] = Nothing
resumeGridKey (x : xs) =
  -- what is left after the first is flows not begun, so the next one has the count
  let remLen = case xs of
        RFlow n _ : _ -> n + 1
        _ -> length xs
   in Just $ case x of
        RFlow _ _ -> RKFlow remLen
        RLines pid kp isStart ls -> RKLines remLen pid kp isStart (length ls)
        RStanza pid kp isStart vs -> RKStanza remLen pid kp isStart (length vs) (maybe 0 length (listToMaybe vs))
        RCode ident _ isFirst ls -> RKCode remLen ident isFirst (length ls)

data DPKeyGrid = DPKeyGrid
  { dpgPage :: !Int,
    dpgColumn :: !Int,
    dpgUsed :: !Int,
    dpgNoteLines :: !Int,
    dpgRemaining :: !(Maybe ResumeGridKey),
    dpgSlots :: ![(Int, Slotted)],
    dpgNotes :: ![(NoteId, Int, Int)],
    dpgDeferred :: ![Flow],
    dpgDeferredOrigins :: !(Map Int Int),
    dpgPendingNotes :: ![(NoteId, Int, Int)],
    dpgBreaks :: ![Pending],
    dpgSet :: !ColumnSet,
    dpgOuter :: !ColumnSet,
    dpgReserved :: !Int,
    dpgNeed :: !(Maybe (SrcSpan, Int)),
    dpgNeedAt :: !(Maybe (Int, Int)),
    dpgSpaces :: ![(Int, Int)],
    dpgAdjust :: !Int,
    dpgNoBreak :: ![(Unmet, Int, Int, Int, (Int, Bool))],
    dpgBlank :: ![(SrcSpan, Int)],
    dpgBeforeSwitch :: !Int,
    dpgSeen :: !Bool,
    dpgLastDeferred :: !Bool,
    dpgHeadingOnly :: !Bool,
    dpgBox :: !(Maybe BoxAt),
    dpgBoxes :: ![BoxSegment],
    dpgSetAdjust :: !Int,
    dpgCapacity :: !Int,
    dpgNextCapacity :: !(Maybe Int),
    dpgAfterPageFigure :: !Bool,
    dpgLeftSpreadLines :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Ord)

dpKeyGrid :: Bool -> Maybe (Int, Int) -> St -> [ResumeGrid] -> DPKeyGrid
dpKeyGrid balSpreads leftSpread st remItems =
  DPKeyGrid
    { dpgPage = sPage st,
      dpgColumn = sColumn st,
      dpgUsed = sUsed st,
      dpgNoteLines = sNoteLines st,
      dpgSlots = sSlots st,
      dpgNotes = sNotes st,
      dpgDeferred = sDeferred st,
      dpgDeferredOrigins = if balSpreads then Map.map spreadIndex (sDeferredOrigins st) else sDeferredOrigins st,
      dpgPendingNotes = sPendingNotes st,
      dpgBreaks = sBreaks st,
      dpgSet = sSet st,
      dpgOuter = sOuter st,
      dpgReserved = sReserved st,
      dpgNeed = sNeed st,
      dpgNeedAt = sNeedAt st,
      dpgSpaces = sSpaces st,
      dpgAdjust = sAdjust st,
      dpgNoBreak = sNoBreak st,
      dpgBlank = sBlank st,
      dpgBeforeSwitch = sBeforeSwitch st,
      dpgSeen = sSeen st,
      dpgLastDeferred = sLastDeferred st,
      dpgHeadingOnly = sHeadingOnly st,
      dpgBox = sBox st,
      dpgBoxes = sBoxes st,
      dpgSetAdjust = sSetAdjust st,
      dpgCapacity = sCapacity st,
      dpgNextCapacity = sNextCapacity st,
      dpgAfterPageFigure = afterPageFigure st,
      dpgLeftSpreadLines = if balSpreads then leftSpread else Nothing,
      dpgRemaining = resumeGridKey remItems
    }

{- | A page placed from a state with a shortfall d: all that the search
takes of it but the costs, which depend on the pages before the state too.
-}
data PageRun = PageRun
  { -- | whether the interval ends on it
    prFinished :: !Bool,
    -- | the state after it, its pages done those of this step alone
    prState :: !St,
    prLeft :: ![ResumeGrid],
    -- | the pages closed, the last first
    prClosed :: ![PageOut],
    prUnmets :: [Unmet],
    -- | the rules drawn, those waiting to be drawn too
    prDrawn :: [PlacedRule],
    prFigureCost :: !Int,
    prLastFilled :: !Int,
    prEmpties :: [(Int, Int)],
    prBodies :: [(Int, Int)]
  }

{- | Whether a page placed from one state is the same placed from the
other, the flows left being the same. All the fields that placing it reads
or adds to are equal; of the page closed last it reads only whether it is
the page before with a figure of its own ('afterPageFigure'), unless it is
a column of the same page or a no-break waits for what was placed in it
('checkNoBreak').
-}
samePlacing :: St -> St -> Bool
samePlacing a b = sameKey (bare a) (bare b) && afterPageFigure a == afterPageFigure b && ((null (sNoBreak a) && closedBefore a && closedBefore b) || sameKey (take 1 (sDone a)) (take 1 (sDone b)))
  where
    bare st = st {sDone = [], sUnmet = [], sPageShortfall = Map.empty, sColumnEmpties = [], sColumnBodyLines = []}

-- | A state of the search of an interval: the state of the page, the flows left, and the left page of its spread.
type GridNode = DPNode DPKeyGrid (St, [ResumeGrid], Maybe (Int, Int)) PageOut

solveGridInterval :: Env -> PageOptConfig -> Bool -> St -> [Flow] -> GridNode
solveGridInterval env optCfg hasMore initSt ivFlows = solveLayers 64 (expandLayer env optCfg hasMore) (intervalStart optCfg initSt ivFlows)

-- | The state of the search before the first page of an interval.
intervalStart :: PageOptConfig -> St -> [Flow] -> GridNode
intervalStart optCfg st flows = DPNode (dpKeyGrid (pocBalanceSpreads optCfg) Nothing st items) (st, items, Nothing) 0 0 (0, 0) [] [] True []
  where
    items = zipWith RFlow [length flows - 1, length flows - 2 ..] flows

{- | The states after the next page of each state, those that finish the
interval and those that go on: each as expanded alone, a page placed once
for the states that it is the same for ('samePlacing', root ADR 0892).
-}
expandLayer :: Env -> PageOptConfig -> Bool -> [GridNode] -> [([GridNode], [GridNode])]
expandLayer env optCfg hasMore nodes = zipWith expand (placings nodes) nodes
  where
    shortfall = pocShortfall optCfg
    balSpreads = pocBalanceSpreads optCfg
    -- the page of each state by d: placed once for the states that differ only in what came before them
    placings = snd . mapAccumL placing Map.empty
    placing seen node =
      let (st0, rem0, _) = dpState node
          at = (sPage st0, sColumn st0, sUsed st0, resumeGridKey rem0)
          earlier = Map.findWithDefault [] at seen
       in case find (samePlacing st0 . fst) earlier of
            Just (_, runs) -> (seen, (runs !!))
            Nothing -> let runs = map (placePage env optCfg hasMore st0 rem0) [0 .. max 0 shortfall] in (Map.insert at ((st0, runs) : earlier) seen, (runs !!))
    expand runOf node =
      let (st0, _, leftSpread0) = dpState node
          p = sPage st0
          prevHead = take 1 (sDone st0)
          runWith d =
            let run = runOf d
                finished = prFinished run
                maxP = prLastFilled run
                (leftSpread', closedCost, pendingCost) =
                  accountClosedPageCosts optCfg finished maxP (dpPendingCost node) leftSpread0 (prEmpties run) (prBodies run)
                -- One step can close the first column of the next page.
                -- The rest of that page must not add to the count again.
                lastClosed = maybe 0 poNumber (listToMaybe prevHead)
                pageCountAdded = length (filter (\(pg, _) -> pg > lastClosed && (not finished || pg <= maxP)) (prBodies run))
                stClean = (prState run) {sDone = prClosed run <> prevHead}
                node' =
                  DPNode
                    { dpKey = dpKeyGrid balSpreads leftSpread' stClean (prLeft run),
                      dpState = (stClean, prLeft run, leftSpread'),
                      dpPages = dpPages node + pageCountAdded,
                      dpCost = dpCost node + prFigureCost run + closedCost,
                      dpPendingCost = pendingCost,
                      dpDRev = d : dpDRev node,
                      dpShortfallsRev = (p, d) : dpShortfallsRev node,
                      dpIsGreedy = dpIsGreedy node && d == 0,
                      dpOutRev = prClosed run <> dpOutRev node
                    }
             in (finished, (prUnmets run, prDrawn run, [f | RFlow _ f <- prLeft run]), node')
          -- a block begun on the page before and ended on this one is placed before the d of this one is chosen;
          -- the layout places it within d, so it has to fit there
          holdsPlaced d = sColumn st0 == 0 && isNothing (sJoin st0) && sUsed st0 <= bodyMax env st0 {sPageShortfall = Map.singleton p d}
          (fin0, (unmet0, rules0, _), node0) = runWith 0
          candidates =
            (fin0, node0)
              : [ (finD, nodeD)
                | d <- shortfallsToTry shortfall node fin0 node0,
                  holdsPlaced d,
                  let (finD, (unmetD, rulesD, leftD), nodeD) = runWith d,
                  dpPages nodeD > dpPages node,
                  all (`elem` unmet0) unmetD,
                  not (losesRule rules0 rulesD leftD)
                ]
          fins = [n | (True, n) <- candidates]
          conts = [n | (False, n) <- candidates]
       in (fins, conts)

-- | The next page of a state with the flows left of its interval, closed d lines early.
placePage :: Env -> PageOptConfig -> Bool -> St -> [ResumeGrid] -> Int -> PageRun
placePage env optCfg hasMore st0 rem0 d =
  let p = sPage st0
      prevHead = take 1 (sDone st0)
      stRun = st0 {sPageShortfall = if d > 0 then Map.singleton p d else Map.empty, sDone = prevHead, sColumnEmpties = [], sColumnBodyLines = [], sUnmet = []}
      (finished, st1, rem1) = case stepOnePageGrid env hasMore p stRun rem0 of
        Left (s', r') -> (False, s', r')
        Right s' -> (True, s', [])
      closedRev = take (length (sDone st1) - length prevHead) (sDone st1)
      newPages = reverse closedRev
      -- the controls waiting on the page closed are met on it or not at all: one parted there from the
      -- flow after it is recorded only with the next page, and is a diagnostic of this one
      unmets = concatMap poUnmet newPages <> sUnmet (if finished then st1 else checkNoBreak st1)
      (origins', figCost) = foldl' accountPage (sDeferredOrigins st1, 0) newPages
      origins'' = if finished then foldl' dropUnplaced origins' (sUnmet st1) else origins'
      bodyMap = Map.fromListWith (+) (sColumnBodyLines st1)
   in PageRun
        { prFinished = finished,
          prState = st1 {sDone = closedRev, sPageShortfall = Map.empty, sDeferredOrigins = origins'', sColumnEmpties = [], sColumnBodyLines = []},
          prLeft = rem1,
          prClosed = closedRev,
          prUnmets = unmets,
          prDrawn = concatMap poRules newPages <> sRules st1 <> [PlacedRule i False 0 | Just (i, _, _, _) <- [sJoin st1]],
          prFigureCost = figCost,
          prLastFilled = lastFilledPage newPages,
          prEmpties = sColumnEmpties st1,
          prBodies = [(pg, Map.findWithDefault 0 pg bodyMap) | pg <- IntSet.toAscList (IntSet.fromList [poNumber c | c <- newPages])]
        }
  where
    figWeight = pocFigureWeight optCfg
    balSpreads = pocBalanceSpreads optCfg
    accountPage (origMap, accCost) c =
      let (m1, c1) = foldl' (accountSlot (poNumber c)) (origMap, accCost) (poSlots c)
          m2 = foldl' dropUnplaced m1 (poUnmet c)
       in (m2, c1)
    accountSlot pg (m, acc) (_, slot) = case slot of
      SFigure fid -> charge figWeight pg fid (m, acc)
      SPageFigure fid -> charge figWeight pg fid (m, acc)
      _ -> (m, acc)
    charge w pg fid (m, acc) = case Map.lookup fid m of
      Just origP ->
        let dist = figureDistance balSpreads origP pg
         in (Map.delete fid m, acc + w * dist * dist)
      Nothing -> (m, acc)
    dropUnplaced m (UnplacedBlock fid) = Map.delete fid m
    dropUnplaced m _ = m

stepOnePageGrid :: Env -> Bool -> Int -> St -> [ResumeGrid] -> Either (St, [ResumeGrid]) St
stepOnePageGrid env hasMore targetP = go
  where
    go st []
      | hasMore =
          let st1 = applyBreaks env st
              st2 = foldl' (\s' (u, _, _, _, _) -> addUnmet u s') st1 (sNoBreak st1)
           in Right st2 {sNoBreak = [], sLastDeferred = True}
      | otherwise =
          let st1 = foldl' (\s' (u, _, _, _, _) -> addUnmet u s') st (sNoBreak st)
              st2 = st1 {sBreaks = [], sNeed = Nothing, sNeedAt = Nothing, sNoBreak = [], sBlank = []}
              dropBlanks s = foldl' (\s' (sp, _) -> addUnmet (DroppedBlank sp) s') s (sBlank st1)
              res
                | null (sBlank st1) = flushDeferred env st2
                | null (sDeferred st2) = flushDeferred env (dropBlanks st2)
                | otherwise = flushDeferred env (dropBlanks (nextColumn env st2))
           in Right (closePage env res)
    go st (item : rest) =
      let flowRest = [f | RFlow _ f <- rest]
          env' = env {envCapacity = sCapacity st}
          finishFlow st1 =
            let st2 = checkNoBreak st1
                st3 = st2 {sSeen = True, sLastDeferred = False, sSpaces = []}
             in if sPage st3 > targetP then Left (st3, rest) else go st3 rest
       in case item of
            RLines pid kp isStart ls -> case placeLinesFrom (Just targetP) env' pid kp st isStart ls of
              Left (st', kp', isStart', ls') ->
                let stChecked = if isStart' then st' else checkNoBreak st'
                 in Left (stChecked, RLines pid kp' isStart' ls' : rest)
              Right st' -> finishFlow st'
            RStanza pid kp isStart vs -> case placeStanzaFrom (Just targetP) env' pid kp st isStart vs of
              Left (st', kp', isStart', vs') ->
                let stChecked = if isStart' then st' else checkNoBreak st'
                 in Left (stChecked, RStanza pid kp' isStart' vs' : rest)
              Right st' -> finishFlow st'
            RCode ident c isFirst ls -> case placeCodeFromStep (Just targetP) env' st ident c isFirst ls of
              Left (st', isFirst', ls') ->
                let stChecked = if isFirst' then st' else checkNoBreak st'
                 in Left (stChecked, RCode ident c isFirst' ls' : rest)
              Right st' -> finishFlow st'
            RFlow _ f -> case f of
              -- as 'step' places it; one kept with what follows it is placed whole ('placeFlow')
              FParagraph kp ls@(l0 : _)
                | Nothing <- keptNeed env' flowRest ->
                    let stB = applyBreaks env' st
                     in if sPage stB > targetP
                          then Left (stB, item : rest)
                          else
                            let stPre = placeBlank env' (needBefore env' stB (f : flowRest)) f flowRest
                             in if sPage stPre > targetP
                                  then Left (stPre, item : rest)
                                  else go stPre (RLines (lbId l0) kp True ls : rest)
              _ ->
                let st' = step env' st f flowRest
                    -- sent on whole, it is placed again from the start of its page, within the d of that page
                    start = until ((> targetP) . sPage) (nextColumn env') (flushJoin env' st)
                    again = step env {envCapacity = sCapacity start} start f flowRest
                 in if sPage st' > targetP
                      then Left (if again == st' then (start, item : rest) else (st', rest))
                      else go st' rest
