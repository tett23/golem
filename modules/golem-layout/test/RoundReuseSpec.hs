{- | The intervals of a round taken from the round before when only the ids of
their lines and blocks and their page numbers are others (root ADR 0893), and
what the proof of experiments/interval-reuse-proof assumes of a page placed.
Each interval of the round before is marked, so that the intervals taken from
it are told from those solved again.

GOLEM_PAGINATION_DEEP=1 reads many more books from seeds (pagination-proof.yml).
-}
module RoundReuseSpec (roundReuseTests) where

import Control.Monad (forM, forM_, unless)
import Data.List (find)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Set qualified as Set
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Optimize (DPNode (..))
import Golem.Layout.Paginate.State (BoxAt (..), Env (..), St (..), initialState)
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Project.Style.Types (PageBreakingMode (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import PaginateFixtures (breakingBefore)
import RoundBooks
import System.Environment (lookupEnv)
import Test.Tasty (TestName, TestTree, testGroup)
import Test.Tasty.HUnit

-- | A round of a book, given the round before.
roundOf :: Case -> Maybe GridRoundCache -> [Flow] -> ([PageOut], GridRoundCache)
roundOf c before = paginateGridRound before (cCfg c) (cBalance c) (cBreaking c) (cHard c) (cHeld c) (cCap c + 2) 1 (cBase c) (cCap c)

intervalsOf :: GridRoundCache -> [GridInterval]
intervalsOf (GridRoundCache _ _ _ intervals) = intervals

{- | A round with each of its intervals marked: a page far before the first,
closed no line early, which changes no shortfall.
-}
marked :: GridRoundCache -> GridRoundCache
marked (GridRoundCache key flows pages intervals) = GridRoundCache key flows pages [GridInterval input st (GridSolved out (ds <> [(-1000000, 0)])) sf | GridInterval input st (GridSolved out ds) sf <- intervals]

isMark :: (Int, Int) -> Bool
isMark (page, _) = page < -500000

-- | Whether each interval of a round was taken from the marked round before.
takenOver :: GridRoundCache -> [Bool]
takenOver cache = [any isMark ds | GridInterval _ _ (GridSolved _ ds) _ <- intervalsOf cache]

{- | Equal in every field, but for what a state of the round before keeps and
no page placed reads: the sections started, which are only added to, and the
old ids in the column closed last, on a page before, and in the controls not met.
-}
sameState :: St -> St -> Bool
sameState a b = movedBy a b == Just 0 && rest a == rest b
  where
    rest st = (map withoutIds (take 1 (sDone st)), map unmetWithoutId (sUnmet st), sPageShortfall st, sColumnEmpties st, sColumnBodyLines st)

-- | A column with 0 for every id of a line or a block.
withoutIds :: PageOut -> PageOut
withoutIds po =
  po
    { poSlots = [(at, slot s) | (at, s) <- poSlots po],
      poTables = [t {tsTable = 0} | t <- poTables po],
      poRules = [r {prId = 0} | r <- poRules po],
      poBoxes = [x {bsBox = 0} | x <- poBoxes po],
      poUnmet = map unmetWithoutId (poUnmet po)
    }
  where
    slot = \case
      SLine _ -> SLine 0
      SFigure _ -> SFigure 0
      SWrapped _ -> SWrapped 0
      SPageFigure _ -> SPageFigure 0
      SHeading _ n -> SHeading 0 n
      SCode _ n g -> SCode 0 n g

unmetWithoutId :: Unmet -> Unmet
unmetWithoutId = withUnmetId (const 0)

-- | A control not met with its id of a line or a block, if it has one, changed.
withUnmetId :: (Int -> Int) -> Unmet -> Unmet
withUnmetId f u = case u of
  TallHeading i n left -> TallHeading (f i) n left
  TallHeadingExtent i n left -> TallHeadingExtent (f i) n left
  SplitKept i -> SplitKept (f i)
  UnplacedBlock i -> UnplacedBlock (f i)
  UnkeptTableRows i -> UnkeptTableRows (f i)
  ShortCodePart i -> ShortCodePart (f i)
  ShortPart part i asked placed -> ShortPart part (f i) asked placed
  SplitBookPart {} -> u
  UnmetNoBreak _ -> u
  UnmetNeedLines _ _ -> u
  UnmetAdjust {} -> u
  DroppedBlank _ -> u
  UnmetKeepNext _ -> u
  UnplaceableFootnote _ _ -> u
  UnplaceablePrefix _ _ -> u

-- | What is wrong with a round given the round before, against the round without it, and the intervals taken over.
compared :: Case -> GridRoundCache -> [Flow] -> ([String], [Bool])
compared c before flows = (wrong, taken)
  where
    given = marked before
    (pages, cache) = roundOf c (Just given) flows
    (alonePages, alone) = roundOf c Nothing flows
    taken = takenOver cache
    GridReuse whole count reused = gridRoundReuse (Just given) cache
    wrong =
      ["the pages" | pages /= alonePages]
        <> ["the number of intervals" | length (intervalsOf cache) /= length (intervalsOf alone)]
        <> concat (zipWith3 interval [1 :: Int ..] (intervalsOf cache) (intervalsOf alone))
        <> ["the count: " <> show (reused, taken) | (count, reused) /= (length taken, length (filter id taken))]
        <> ["the whole round" | whole && not (and taken)]
    interval i (GridInterval input st (GridSolved out ds) sf) (GridInterval input' st' (GridSolved out' ds') sf') =
      [ "interval " <> show i <> ": " <> what
      | (what, same) <-
          [ ("the flows", input == input'),
            ("the state before", sameState st st'),
            ("the lines closed early", filter (not . isMark) ds == ds'),
            ("the state after", sameState out out'),
            ("the shortfalls", sf == sf')
          ],
        not same
      ]

-- * books from seeds

-- | The seeds of the books read: the first number of them, with GOLEM_PAGINATION_DEEP the second.
seeds :: Int -> Int -> IO [Int]
seeds few many = (\deep -> [1 .. if deep == Just "1" then many else few]) <$> lookupEnv "GOLEM_PAGINATION_DEEP"

{- | How far each interval is from the one at its place in the round before:
whether its ids are others, and its first page; nothing when its flows are
others but for their ids, or when one of the two only is the last.
-}
shiftsOf :: GridRoundCache -> GridRoundCache -> [Maybe (Bool, Int)]
shiftsOf before after = zipWith shift (intervalsOf before) (intervalsOf after)
  where
    shift (GridInterval (old, more) from _ _) (GridInterval (new, more') st _ _) =
      let k = firstId new - firstId old
       in if more == more' && map (moveIds k) old == new then Just (k /= 0, sPage st - sPage from) else Nothing
    firstId flows = sum (take 1 (concatMap flowSlotIds flows))

-- * small books

-- | Pages of six lines of one column.
small :: PageOptConfig -> Case
small cfg = Case 6 (ColumnSet 1 0 0 0) cfg True breakingBefore Set.empty Map.empty "" [] []

-- | The pages of a spread made alike, and not.
spreads, noSpreads :: PageOptConfig
spreads = PageOptConfig PageBreakOptimal 2 10 True 4
noSpreads = PageOptConfig PageBreakOptimal 2 10 False 4

book :: [[Flow]] -> [Flow]
book = number False 0 . concat

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 0) i (i + 1)

blankLine :: LineBox
blankLine = LineBox 0 [] [] [] 0

para, loose, heading, figure :: Int -> Flow
para n = FParagraph defaultKeep (replicate n blankLine)
-- broken anywhere
loose n = FParagraph (Keep 1 1 False) (replicate n blankLine)
heading n = FHeading 1 False n [blankLine]
figure n = FFigure 0 n [] []

pageBreak :: Flow
pageBreak = FBreak BreakPage

-- | Two intervals with a choice of page breaks, the second with a line more, and one of a single page.
laterA, laterB, laterB1, lastOne :: [Flow]
laterA = [para 13, heading 2, para 4, pageBreak]
laterB = [para 9, figure 4, para 10, pageBreak]
laterB1 = [para 9, figure 4, para 11, pageBreak]
lastOne = [para 3]

-- | An interval after which figures wait.
waiting :: [Flow]
waiting = [para 5, figure 3, figure 4, para 2, pageBreak]

-- | An interval after which the rest of a note waits.
noted :: [Flow]
noted = [para 2, FParagraph defaultKeep [LineBox 0 [NoteBody (NoteId (spanAt 9) 1) 9] [] [] 0], pageBreak]

-- | An interval that ends in the empty column of a set of columns begun on its page.
midway :: [Flow]
midway = [para 3, FSetColumns True (ColumnSet 1 0 0 0), FSection (OfSection 1) BreakColumn]

-- | An interval that leaves page 1 empty, so that the next one starts on it, and one of two pages in its place.
opening, opened :: [Flow]
opening = [FRestoreColumns, FSection (OfSection 1) BreakPage]
opened = [FSetColumns True (ColumnSet 1 0 0 0), loose 12, FSection (OfSection 1) BreakPage]

{- | Two rounds: the name, the intervals before and after, and which of those
after are taken over. The last interval of a book ends with its lines on the
page of the state after it, so it is taken over only when its ids are the same.
-}
smallRounds :: [(TestName, [[Flow]], [[Flow]], [Bool])]
smallRounds =
  [ ("I1: no flows before", [[]], first 3 : rest, [False, False, False, False]),
    ("I1: no flows after", first 3 : rest, [[]], []),
    ("I1: one interval", [lastOne], [[para 4]], [False]),
    ("I1, I2: a line more on the page of the first interval", first 3 : rest, first 4 : rest, [False, True, True, False]),
    ("I1, I2: the first interval two pages longer", first 3 : rest, first 15 : rest, [False, True, True, False]),
    ("I1, I2: the first interval two pages shorter", first 15 : rest, first 3 : rest, [False, True, True, False]),
    ("I1, I2: an empty line in the first interval, the ids the same", first 3 : rest, [loose 3, FSpace 1, pageBreak] : rest, [False, True, True, True]),
    ("I1, I4: the first interval a page longer", first 3 : rest, first 9 : rest, [False, False, False, False]),
    ("I1, I4: an interval moved from page 1", opening : rest, opened : rest, [False, False, True, False]),
    ("I1, I4: an interval moved to page 1", opened : rest, opening : rest, [False, False, True, False]),
    ("I1, I2: a line in the middle of a later interval", first 3 : rest, [first 3, laterA, laterB1, lastOne], [True, True, False, False]),
    ("I1, I2: a line in the first and one in a later interval", first 3 : rest, [first 4, laterA, laterB1, lastOne], [False, True, False, False]),
    ("I1, I2: an interval after the last", [first 3, laterA, laterB], [first 4, laterA, laterB, lastOne], [False, False, False, False]),
    ("I1, I2: the last interval gone", [first 3, laterA, laterB, lastOne], [first 4, laterA, laterB], [False, False, False]),
    -- those after the ones in common are paired from the end (root ADR 0896)
    ("I1, root ADR 0896 I1: an interval of two pages more after the first", first 3 : rest, first 3 : first 9 : rest, [True, False, True, True, False]),
    ("I1, root ADR 0896 I1: an interval of two pages gone after the first", first 3 : first 9 : rest, first 3 : rest, [True, True, True, False]),
    ("I1, I3: figures wait over the end of an interval, the ids moved", [first 3, waiting, laterA, laterB, lastOne], [first 4, waiting, laterA, laterB, lastOne], [False, False, False, True, False]),
    ("I1, I3: figures wait over the end of an interval, the ids the same", [first 3, waiting, laterA, lastOne], [[loose 3, FSpace 1, pageBreak], waiting, laterA, lastOne], [False, True, True, True]),
    ("I1, I2: a note goes on over the end of an interval, the ids moved", [first 3, noted, laterA, lastOne], [first 4, noted, laterA, lastOne], [False, True, True, False]),
    ("I1, I3: an interval starts in the middle of a page, the ids moved", [first 3, midway, laterA, laterB, lastOne], [first 4, midway, laterA, laterB, lastOne], [False, False, False, True, False]),
    ("I1, I3: an interval starts in the middle of a page, the ids the same", [first 3, midway, laterA, lastOne], [[loose 3, FSpace 1, pageBreak], midway, laterA, lastOne], [False, True, True, True])
  ]
  where
    first n = [loose n, pageBreak]
    rest = [laterA, laterB, lastOne]

-- | The second round compared, with the intervals it takes over, and a third one of the first book again.
checkRounds :: Case -> [Flow] -> [Flow] -> [Bool] -> Assertion
checkRounds c old new expected = do
  let (_, before) = roundOf c Nothing old
      (wrong, taken) = compared c before new
  wrong @?= []
  taken @?= expected
  fst (compared c (snd (roundOf c (Just before) new)) old) @?= []

-- | The states that hold an id that the search reads in one field.
holding :: St -> [(String, St)]
holding st =
  [ ("sSlots", st {sSlots = [(0, SLine 1)]}),
    ("sTables", st {sTables = [TableSegment 1 0 Nothing 1]}),
    ("sRules", st {sRules = [PlacedRule 1 False 0]}),
    ("sJoin", st {sJoin = Just (1, RuleGrid 16 10, RuleSide 2 2 1 False Nothing, 1)}),
    ("sDeferred", st {sDeferred = [FFigure 1 2 [] []]}),
    ("sDeferredOrigins", st {sDeferredOrigins = Map.singleton 1 1}),
    ("sBox", st {sBox = Just (BoxAt 1 0 0 0 True)}),
    ("sBoxes", st {sBoxes = [BoxSegment 1 0 1]}),
    ("sNoBreak", st {sNoBreak = [(UnmetNoBreak (spanAt 1), sPage st, 0, 0, (1, False))]}),
    ("sDone", closedOn (sPage st) st)
  ]

-- | The state with a line in the column closed last, on a page.
closedOn :: Int -> St -> St
closedOn p st = st {sDone = [PageOut p 0 False [(0, SLine 1)] [] [] [] [] (ColumnSet 1 0 0 0) [] 6 [] [] []]}

-- * a page placed

{- | What the proof of experiments/interval-reuse-proof assumes of a page
placed from a state, H1 Forward, H2 NoNewIds and H3 NoWaitAtEnd of its
design.md: for each, whether a page shows it, and whether it holds.
-}
assumptions :: [(String, St -> [ResumeGrid] -> PageRun -> Bool, St -> PageRun -> Bool)]
assumptions =
  [ ("H1: the page of the state", \_ _ _ -> True, \st run -> sPage (prState run) >= sPage st),
    ("H1: the columns closed", \_ _ run -> not (null (prClosed run)), \st run -> all ((>= sPage st) . poNumber) (prClosed run)),
    ("H1: the lines of the pages", \_ _ run -> not (null (prBodies run)), \st run -> all ((>= sPage st) . fst) (prBodies run)),
    ("H1: the empty lines", \_ _ run -> not (null (prEmpties run)), \st run -> all ((>= sPage st) . fst) (prEmpties run)),
    ("H1: the page filled last", \_ _ run -> prLastFilled run /= 0, \st run -> prLastFilled run >= sPage st),
    ("H1: a no-break that waits from a page before", \st _ run -> any (< sPage st) (waits (prState run)), \st run -> all (`elem` waits st) (filter (< sPage st) (waits (prState run)))),
    ("H2: no id of its own", \st left _ -> not (stateHasId st || any leftHasId left || any columnHasId (headRead st)), \_ run -> not (stateHasId (prState run) || any unmetHasId (prUnmets run <> sUnmet (prState run)) || any leftHasId (prLeft run) || any columnHasId (prClosed run))),
    ("H3: no no-break waits after the interval", \_ _ run -> prFinished run, \_ run -> null (sNoBreak (prState run))),
    ("H3: nor one that waited before its last page", \st _ run -> prFinished run && not (null (sNoBreak st)), \_ run -> null (sNoBreak (prState run)))
  ]
  where
    waits st = [p | (_, p, _, _, _) <- sNoBreak st]
    -- the column closed last is read whole on the page of the state, and when a control waits from its page or one before
    headRead st = [po | po <- take 1 (sDone st), poNumber po >= sPage st || any (<= poNumber po) (waits st)]

flowHasId :: Flow -> Bool
flowHasId f = moveIds 1 f /= f

leftHasId :: ResumeGrid -> Bool
leftHasId = \case
  RFlow _ f -> flowHasId f
  _ -> True

unmetHasId :: Unmet -> Bool
unmetHasId u = withUnmetId (+ 1) u /= u

columnHasId :: PageOut -> Bool
columnHasId po = not (null (poSlots po) && null (poTables po) && null (poRules po) && null (poBoxes po)) || any unmetHasId (poUnmet po)

stateHasId :: St -> Bool
stateHasId st = not (null (sSlots st) && null (sTables st) && null (sRules st) && isNothing (sJoin st) && null (sDeferred st) && Map.null (sDeferredOrigins st) && isNothing (sBox st) && null (sBoxes st))

{- | Every state the pages of an interval start with, whichever d each page
before takes: a superset of those the search keeps. A block that no page
closed early holds goes on for ever, which the search leaves out by its rank;
after 25 pages only d = 0 goes on here.
-}
reached :: Env -> PageOptConfig -> Bool -> St -> [Flow] -> [(St, [ResumeGrid])]
reached env cfg more start flows = go (0 :: Int) [(start, items)]
  where
    (_, items, _) = dpState (intervalStart cfg start flows)
    go _ [] = []
    go n layer = layer <> go (n + 1) (take 64 (distinct (concatMap (after (if n < 25 then [0 .. pocShortfall cfg] else [0])) layer)))
    after ds (st, left) =
      [ ((prState run) {sDone = prClosed run <> take 1 (sDone st)}, prLeft run)
      | d <- ds,
        let run = placePage env cfg more st left d,
        not (prFinished run)
      ]
    distinct = reverse . foldl' (\seen x -> if isJust (find (alike x) seen) then seen else x : seen) []
    alike (st, left) (st', left') = left == left' && samePlacing st st'

{- | How many pages show each of 'assumptions', and whether it holds: the
pages of the intervals of both rounds of a book, and of the intervals without
their flows that have an id.
-}
placedIn :: Case -> Map (String, Bool) Int
placedIn c =
  Map.fromListWith
    (+)
    [ ((name, holds st run), 1)
    | flows <- [cOld c, cNew c],
      GridInterval (ivFlows, more) start _ _ <- intervalsOf (snd (roundOf c Nothing flows)),
      let bare = filter (not . flowHasId) ivFlows,
      input <- ivFlows : [bare | bare /= ivFlows, not (null bare)],
      (st, left) <- reached env (cCfg c) more start input,
      d <- [0 .. pocShortfall (cCfg c)],
      let run = placePage env (cCfg c) more st left d,
      (name, shows', holds) <- assumptions,
      shows' st left run
    ]
  where
    env = envOfCase c

roundReuseTests :: TestTree
roundReuseTests =
  testGroup
    "the intervals of a round taken from the round before (root ADR 0893)"
    [ testGroup
        "two rounds of a small book"
        [testCase ("root ADR 0893 " <> name) $ forM_ [spreads, noSpreads] $ \cfg -> checkRounds (small cfg) (book old) (book new) expected | (name, old, new, expected) <- smallRounds],
      testCase "root ADR 0893 I1, I4: the intervals after the first are taken over exactly when it moves them an even number of pages" $
        forM_ [(cfg, by) | cfg <- [spreads, noSpreads], by <- [-3 .. 3]] $ \(cfg, by) -> do
          let pagesFirst n = book [[loose (6 * n), pageBreak], laterA, laterB, lastOne]
          checkRounds (small cfg) (pagesFirst 4) (pagesFirst (4 + by)) [by == 0, even by, even by, by == 0],
      testCase "root ADR 0893 I1, I3: with hard initial rows an interval is taken over only when its ids are the same" $
        forM_ [spreads, noSpreads] $ \cfg -> do
          -- the first line of the second interval after the change, and a line within its paragraph before
          let hard = (small cfg) {cHard = Map.singleton 5 (3, spanAt 1)}
              after first = book [first, laterA, laterB, lastOne]
          checkRounds hard (after [loose 4, pageBreak]) (after [loose 5, pageBreak]) [False, False, False, False]
          checkRounds hard (after [loose 4, pageBreak]) (after [loose 4, FSpace 1, pageBreak]) [False, True, True, True],
      testCase "root ADR 0893 I1: a round of another configuration gives nothing" $ do
        let flows = book [[loose 3, pageBreak], laterA, laterB, lastOne]
            (pages, cache) = roundOf (small noSpreads) (Just (marked (snd (roundOf (small spreads) Nothing flows)))) flows
        pages @?= fst (roundOf (small noSpreads) Nothing flows)
        takenOver cache @?= [False, False, False, False],
      testCase "root ADR 0893 I3: an interval with an id in one field of the state before or after it is taken over only when its ids are the same" $ do
        let env = envOfCase (small spreads)
            empty = (initialState env) {sPage = 3}
            flows start = number False start [para 3, pageBreak]
            taken start before out = isJust (solvedBefore env before (flows start, True) (GridInterval (flows 0, True) before (GridSolved out []) Map.empty))
        assertBool "no id" (taken 5 empty empty)
        [name | (name, st) <- holding empty, taken 5 st empty] @?= []
        [name | (name, st) <- holding empty, taken 5 empty st] @?= []
        [name | (name, st) <- holding empty, not (taken 0 st st)] @?= []
        [name | (name, st) <- holding empty, holdsNoId st] @?= []
        -- the ids of a column of a page before are not read
        assertBool "a column of a page before" (taken 5 (closedOn 2 empty) empty && taken 5 empty (closedOn 2 empty)),
      testCase "root ADR 0893 I1, I2, I3, I4: two rounds of books from seeds are as without the round before, and the intervals taken over are counted" $ do
        numbers <- seeds 400 16000
        seen <- forM numbers $ \seed -> do
          let c = caseOf seed
              (_, before) = roundOf c Nothing (cOld c)
              (_, next) = roundOf c (Just before) (cNew c)
              (wrong, taken) = compared c before (cNew c)
              (wrongBack, _) = compared c next (cOld c)
          unless (null wrong && null wrongBack) $ assertFailure ("seed " <> show seed <> ", " <> cChange c <> ": " <> show (take 5 wrong, take 5 wrongBack))
          pure [((moved, by, took), 1 :: Int) | (Just (moved, by), took) <- zip (shiftsOf before next) taken]
        let kinds = Map.fromListWith (+) (concat seen)
            shown what moved took apart = assertBool (what <> ": " <> show kinds) (or [True | (moved', by, took') <- Map.keys kinds, moved' == moved, took' == took, apart by])
        shown "taken over, the same" False True (== 0)
        shown "taken over, other ids" True True (== 0)
        shown "taken over, other pages" False True (/= 0)
        shown "taken over, other ids and pages" True True (/= 0)
        shown "solved again for its ids" True False (== 0)
        shown "solved again for its pages" False False odd
        [by | (_, by, True) <- Map.keys kinds, odd by] @?= [],
      testCase "root ADR 0893 I2: every kind of flow with its ids moved is the flow numbered from there, and comes back" $ do
        numbers <- seeds 400 4000
        let books = map (cOld . caseOf) numbers
            wrong =
              [ (seed, k, take 1 (consIn f))
              | (seed, flows) <- zip numbers books,
                k <- [1, -3, 1000],
                (f, there) <- zip (number False 10 flows) (number False (10 + k) flows),
                moveIds k f /= there || moveIds (-k) there /= f || flowSlotIds there /= map (+ k) (flowSlotIds f)
              ]
            present = Set.fromList (concatMap (concatMap consIn) books)
        wrong @?= []
        [name | name <- flowCons <> bodyCons, name `Set.notMember` present] @?= [],
      testCase "root ADR 0893: a page placed goes forward, makes no id and leaves no no-break after an interval, as the proof assumes (H1, H2, H3)" $ do
        -- in the book of 803 a no-break waits over a page
        numbers <- (803 :) <$> seeds 60 2000
        let seen = Map.unionsWith (+) (map (placedIn . caseOf) numbers)
        [(name, n) | ((name, False), n) <- Map.toList seen] @?= []
        [name | (name, _, _) <- assumptions, (name, True) `Map.notMember` seen] @?= []
    ]
