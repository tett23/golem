{- | The search of page breaks over the intervals between forced breaks
(root ADR 0892): each interval solved at once from a guess of the state
before it, and a page placed once for the states it is the same for. The
reference solves the intervals one after another, with every state expanded
alone, so that no page is shared and no guess is used.
-}
module IntervalSpec (intervalTests) where

import Control.Monad (forM_)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Optimize (DPNode (..), solveLayers, splitIntervals)
import Golem.Layout.Paginate.State (BoxAt (..), Env (..), Pending (..), St (..), initialState)
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import PaginateFixtures (breakingBefore, noAvoid)
import System.IO.Unsafe (unsafePerformIO)
import Test.Tasty hiding (after)
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testPropertyNamed)

type Interval = ([Flow], Bool)

-- | A book: the grid lines and the columns of a page, how its breaks are chosen, and its flows.
data Book = Book {bkCapacity :: Int, bkColumns :: Int, bkConfig :: PageOptConfig, bkFlows :: [Flow]}
  deriving stock (Show)

envOf :: Book -> Env
envOf b = Env maxBound 1 (baseOf b) KeepColumn Nothing (bkCapacity b) Set.empty noAvoid Map.empty breakingBefore

baseOf :: Book -> ColumnSet
baseOf b = ColumnSet (bkColumns b) 0 0 0

intervalsOf :: Book -> [Interval]
intervalsOf b = splitIntervals (baseOf b) (bkFlows b)

-- | The pages of a spread made alike, and not.
spreads, noSpreads :: PageOptConfig
spreads = PageOptConfig PageBreakOptimal 2 10 True 4
noSpreads = PageOptConfig PageBreakOptimal 2 10 False 4

configs :: [PageOptConfig]
configs = [spreads, noSpreads]

-- | An interval from a state, every state of a page expanded alone.
alone :: Env -> PageOptConfig -> St -> Interval -> GridSolved
alone env cfg st (flows, hasMore) =
  let winner = solveLayers 64 (concatMap (expandLayer env cfg hasMore . pure)) (intervalStart cfg st flows)
      (after, _, _) = dpState winner
   in GridSolved after (dpShortfallsRev winner)

-- | The intervals one after another: the state before each, and what it gives.
inTurn :: Env -> PageOptConfig -> St -> [Interval] -> [(St, GridSolved)]
inTurn env cfg st = \case
  [] -> []
  iv : rest -> let solved@(GridSolved after _) = alone env cfg st iv in (st, solved) : inTurn env cfg after rest

-- | The shortfalls of the pages up to the end of each interval.
shortfallsAfter :: [(St, GridSolved)] -> [Map Int Int]
shortfallsAfter = drop 1 . scanl (\m (_, GridSolved _ ds) -> foldr (uncurry Map.insert) m (filter ((> 0) . snd) ds)) Map.empty

-- | The states before the intervals that the pages of d = 0 alone give.
guessesOf :: Env -> PageOptConfig -> St -> [Interval] -> [St]
guessesOf env cfg st ivs = map fst (inTurn env cfg {pocShortfall = 0} st ivs)

-- | Equal in all that the search reads, on the same page.
sameState :: St -> St -> Bool
sameState a b = movedBy a b == Just 0

sameSolved :: GridSolved -> GridSolved -> Bool
sameSolved (GridSolved a ds) (GridSolved b es) = sameState a b && ds == es

-- | What the search gives against the reference: the states after the intervals, the shortfalls, and the pages.
agrees :: Book -> Bool
agrees b = length found == length expected && and (zipWith3 same found expected (shortfallsAfter expected)) && pages == serial
  where
    cfg = bkConfig b
    ivs = intervalsOf b
    found = solveIntervals (envOf b) cfg [] (initialState (envOf b)) Map.empty ivs
    expected = inTurn (envOf b) cfg (initialState (envOf b)) ivs
    same (GridInterval _ st solved sf) (before, expected') sf' = sameState st before && sameSolved solved expected' && sf == sf'
    pages = fst (paginateGridRound Nothing cfg True breakingBefore Map.empty Set.empty maxBound 1 (baseOf b) (bkCapacity b) (bkFlows b))
    serial = paginateHardPrefixesOpt cfg True breakingBefore Map.empty noAvoid Set.empty maxBound 1 (baseOf b) (bkCapacity b) (bkFlows b)

-- | The guess and the state before each interval but the first.
boundaries :: Book -> [(St, St)]
boundaries b = drop 1 (zip (guessesOf env cfg start ivs) (map fst (inTurn env cfg start ivs)))
  where
    env = envOf b
    cfg = bkConfig b
    start = initialState env
    ivs = intervalsOf b

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

linesAt :: Int -> Int -> [LineBox]
linesAt i n = map line [i .. i + n - 1]

para :: Int -> Int -> Flow
para i n = FParagraph defaultKeep (linesAt i n)

spanAt :: Int -> SrcSpan
spanAt i = mkSpan (FileId 0) i (i + 1)

-- | A line with a note of @n@ grid lines.
noted :: Int -> Int -> Flow
noted i n = FParagraph defaultKeep [LineBox i [NoteBody (NoteId (spanAt i) 1) n] [] [] 0]

figure :: Int -> Int -> Flow
figure i n = FFigure i n [] []

page :: Int -> Flow
page i = FPageFigure i [] []

heading :: Int -> Int -> Flow
heading i n = FHeading 1 False n (linesAt i 1)

-- | The grid lines of a page of the small books.
pageLines :: Int
pageLines = 6

{- | Intervals whose pages of d = 0 end as those chosen: each ends on the
same page with the same waiting.
-}
plainBodies :: Int -> [[Flow]]
plainBodies i =
  [ [],
    [para i 3],
    [para i 13],
    [para i 10, heading (i + 50) 2, para (i + 60) 4],
    [para i 2, FKeepNext (spanAt i) 1, para (i + 10) 2]
  ]

{- | Intervals whose pages of d = 0 end as those chosen do not: the page
after them, the figures or the notes that wait, or the page closed last.
-}
missedBodies :: Int -> [[Flow]]
missedBodies i =
  [ [figure i 2, figure (i + 10) 3, page (i + 20)],
    [figure i 2, figure (i + 10) 3, page (i + 20), page (i + 30)],
    [para i 5, figure (i + 10) 4],
    -- before a break to an odd page, the page after them is two pages away
    [para i 1, figure (i + 10) 4, figure (i + 20) 2, noted (i + 30) 3],
    waitingFigure i,
    waitingNote i,
    [para i 5, page (i + 10), para (i + 20) 3]
  ]

-- | Another figure waits after the pages of d = 0 than after those chosen.
waitingFigure :: Int -> [Flow]
waitingFigure i = [para i 5, figure (i + 10) 3, figure (i + 20) 4, para (i + 30) 2]

-- | More of a note waits after the pages of d = 0 than after those chosen.
waitingNote :: Int -> [Flow]
waitingNote i = [figure i 3, heading (i + 10) 2, page (i + 20), noted (i + 30) 7]

-- | A set of columns begun on the page, and a section in its empty column: an interval ended with no page closed.
setEnd :: [Flow]
setEnd = [FSetColumns True (ColumnSet 1 0 0 0), FSection (OfSection 1) BreakColumn]

ends :: [[Flow]]
ends = [[FBreak BreakPage], [FBreak BreakRecto], [FSection (OfSection 1) BreakVerso], setEnd]

-- | Every book of two intervals of these kinds, alone and before a third.
smallBooks :: [Book]
smallBooks =
  [ Book pageLines columns cfg (one <> end <> two <> third)
  | (columns, cfg) <- [(1, spreads), (1, noSpreads), (2, spreads)],
    one <- plainBodies 0 <> missedBodies 0,
    end <- ends,
    two <- plainBodies 1000 <> missedBodies 1000,
    third <- [[], [FBreak BreakPage, para 2000 9, heading 2050 2, para 2060 4], FBreak BreakPage : waitingFigure 2000 <> [FBreak BreakPage, para 3000 9, heading 3050 2, para 3060 4]]
  ]

{- | How the guess of the state before an interval differs from the state,
when the result from the guess is taken over and when it is not.
-}
data Guess = Equal | Moved Int | OtherPage Int | OtherFigures | OtherNotes | OtherwiseMissed
  deriving stock (Eq, Ord, Show)

guessOf :: (St, St) -> Guess
guessOf (guess, st)
  | Just k <- movedBy guess st = if k == 0 then Equal else Moved k
  | sPage guess /= sPage st = OtherPage (sPage st - sPage guess)
  | sDeferred guess /= sDeferred st = OtherFigures
  | sPendingNotes guess /= sPendingNotes st || sNotes guess /= sNotes st = OtherNotes
  | otherwise = OtherwiseMissed

-- | Flows of many kinds, each given its ids.
genFlow :: Gen (Int -> Flow)
genFlow =
  Gen.frequency
    [ (8, (\kp n i -> FParagraph kp (linesAt i n)) <$> genKeep <*> Gen.int (Range.linear 1 14)),
      (2, flip noted <$> Gen.int (Range.linear 1 10)),
      (2, flip heading <$> Gen.int (Range.linear 1 3)),
      (4, flip figure <$> Gen.int (Range.linear 2 6)),
      (1, pure page),
      (1, pure (\i -> FSpreadFigure i [] [])),
      (1, (\kp ns i -> FStanza kp (zipWith (\j n -> linesAt (i + 10 * j) n) [0 ..] ns)) <$> genKeep <*> Gen.list (Range.linear 1 4) (Gen.int (Range.linear 1 2))),
      (1, (\ns h below i -> FTable i 0 (linesAt (i + 1) h) (zipWith (\j n -> linesAt (i + 10 * j) n) [1 ..] ns) [] below) <$> Gen.list (Range.linear 1 5) (Gen.int (Range.linear 1 2)) <*> Gen.int (Range.linear 0 1) <*> Gen.bool),
      (1, (\before after n i -> FBoxed i before after [para (i + 1) n]) <$> Gen.int (Range.linear 0 1) <*> Gen.int (Range.linear 0 1) <*> Gen.int (Range.linear 1 8)),
      (1, (\unit n i -> FBookPart unit (spanAt i) "part" [i .. i + n - 1] [para i n]) <$> Gen.element [KeepColumn, KeepPage, KeepSpread] <*> Gen.int (Range.linear 1 14)),
      (1, const . FSpace <$> Gen.int (Range.linear 1 2)),
      (1, (\n i -> FBlank (spanAt i) n) <$> Gen.int (Range.linear 1 2)),
      (1, (\n i -> FNeedLines (spanAt i) n) <$> Gen.int (Range.linear 1 6)),
      (1, (\n i -> FKeepNext (spanAt i) n) <$> Gen.int (Range.linear 0 3)),
      (1, pure (FNoBreak . spanAt)),
      (1, (\n i -> FAdjustLines (spanAt i) n) <$> Gen.int (Range.linearFrom 0 (-2) 2)),
      (1, const . FMaster <$> Gen.int (Range.linear 5 8)),
      (1, (\n -> const (FSetColumns True (ColumnSet n 0 0 0))) <$> Gen.int (Range.linear 1 2)),
      (1, (\n -> const (FSwitchColumns (ColumnSet n 0 0 0))) <$> Gen.int (Range.linear 1 2)),
      (1, pure (const FRestoreColumns))
    ]
  where
    genKeep = Gen.frequency [(3, pure defaultKeep), (1, Keep <$> Gen.int (Range.linear 1 3) <*> Gen.int (Range.linear 1 3) <*> Gen.bool)]

genBook :: Gen Book
genBook = do
  capacity <- Gen.int (Range.linear 5 9)
  columns <- Gen.frequency [(3, pure 1), (1, pure 2)]
  cfg <- PageOptConfig PageBreakOptimal <$> Gen.int (Range.linear 1 2) <*> Gen.int (Range.linear 0 10) <*> Gen.bool <*> Gen.int (Range.linear 0 4)
  chapters <- Gen.list (Range.linear 1 6) ((<>) <$> Gen.list (Range.linear 0 7) genFlow <*> (map const <$> Gen.element ends))
  rest <- Gen.list (Range.linear 0 4) genFlow
  pure (Book capacity columns cfg (zipWith (\i f -> f (100 * i)) [0 ..] (concat chapters <> rest)))

-- | States before an interval: at the top of a page, with figures or notes waiting, and under the lines of a page.
starts :: PageOptConfig -> [St]
starts cfg = [st | body <- plainBodies 0 <> missedBodies 0, end <- [[FBreak BreakPage], setEnd], let GridSolved st _ = alone env cfg (initialState env) (body <> end, True)]
  where
    env = envOf (Book pageLines 1 cfg [])

-- | A state on page @p@.
onPage :: Int -> St -> St
onPage p st = movePages (p - sPage st) st

{- | Intervals that read the side or the spread of a page, those that close
no page, and plain ones.
-}
readers :: [Interval]
readers =
  [(body <> end, True) | body <- plainBodies 1000 <> missedBodies 1000, end <- ends]
    <> [ ([para 1000 9, heading 1050 2, para 1060 4], False),
         ([FMaster pageLines], False),
         ([FSpreadFigure 1000 [] [], para 1010 9, FBreak BreakPage], True),
         ([para 1000 3, FBookPart KeepSpread (spanAt 1100) "part" [1100 .. 1111] [para 1100 12], FBreak BreakPage], True),
         -- more than a spread: placed on page 1, sent on from page 3
         ([FBookPart KeepSpread (spanAt 1000) "part" [1000 .. 1012] [para 1000 13], FBreak BreakPage], True)
       ]

-- | The states after a page of a layer, all that the search reads of them.
described :: [([DPNode key (St, rest, side) PageOut], [DPNode key (St, rest, side) PageOut])] -> String
described layer = show [map (map node) [finished, going] | (finished, going) <- layer]
  where
    node n = let (st, _, _) = dpState n in (sPage st, sColumn st, sUsed st, (dpPages n, dpCost n, dpPendingCost n, dpDRev n, dpIsGreedy n), dpOutRev n)

intervalTests :: TestTree
intervalTests =
  testGroup
    "the search of page breaks by intervals (root ADR 0892)"
    [ testCase "root ADR 0892 I1: a book of no flows has no interval and the pages of the book laid out in turn" $
        forM_ [Book pageLines columns cfg [] | columns <- [1, 2], cfg <- configs] $ \b -> do
          length (intervalsOf b) @?= 0
          length (solveIntervals (envOf b) (bkConfig b) [] (initialState (envOf b)) Map.empty []) @?= 0
          assertBool (show b) (agrees b),
      testCase "root ADR 0892 I1: a book of one interval is solved as it is" $
        forM_ [Book pageLines columns cfg body | columns <- [1, 2], cfg <- configs, body <- drop 1 (plainBodies 0) <> missedBodies 0] $ \b -> do
          length (intervalsOf b) @?= 1
          assertBool (show b) (agrees b),
      testCase "root ADR 0892 I1, I3, I4: every small book is that of the intervals solved in turn, each state alone" $
        forM_ smallBooks $
          \b -> assertBool (show b) (agrees b),
      testCase "root ADR 0892 I1, I3, I4: the small books have every kind of guess" $ do
        let kinds = Map.fromListWith (+) [(guessOf x, 1 :: Int) | b <- smallBooks, x <- boundaries b]
        -- a guess of the same page, or an even number of pages away, is taken over; the others are not
        forM_ [Equal, Moved (-2), OtherPage (-1), OtherPage 1, OtherFigures, OtherNotes, OtherwiseMissed] $ \kind ->
          assertBool (show kind <> ": " <> show kinds) (Map.member kind kinds),
      testPropertyNamed "root ADR 0892 I1, I3, I4: a book of flows of many kinds is that of the intervals solved in turn" "prop_intervalsInTurn" $
        withTests 1000 . property $ do
          b <- forAll genBook
          let guesses = map guessOf (boundaries b)
          classify "a guess taken over from other pages" (or [True | Moved _ <- guesses])
          classify "a guess that misses" (any (\case Equal -> False; Moved _ -> False; _ -> True) guesses)
          assert (agrees b),
      testGroup
        "root ADR 0892 I3: what waits before an interval is another by d = 0, and the interval is solved again"
        [ testCase name $ do
            let b = Book pageLines 1 cfg (body <> [FBreak BreakPage] <> next)
                env = envOf b
            case (boundaries b, intervalsOf b) of
              ([(guess, st)], [_, iv]) -> do
                assertBool "what waits" (waits guess /= waits st)
                movedBy guess st @?= Nothing
                assertBool "the guess would give another result" (not (sameSolved (alone env cfg guess iv) (alone env cfg st iv)))
              other -> assertFailure (show (length (fst other)) <> " boundaries")
            assertBool (show b) (agrees b)
        | (name, cfg, body, waits) <-
            [ ("the figures sent on", noSpreads, waitingFigure 0, \st -> (sDeferred st, [])),
              ("the rest of a note", spreads, waitingNote 0, \st -> ([], sPendingNotes st))
            ],
          next <- [[para 1000 9, heading 1050 2, para 1060 4]]
        ],
      testCase "root ADR 0892 I3: a guess that differs in one field that the search reads is not taken over" $ do
        let st = initialState (envOf (Book pageLines 1 spreads []))
            read' =
              [ ("sColumn", st {sColumn = 1}),
                ("sUsed", st {sUsed = 1}),
                ("sNoteLines", st {sNoteLines = 2}),
                ("sSlots", st {sSlots = [(0, SLine 1)]}),
                ("sNotes", st {sNotes = [(NoteId (spanAt 1) 1, 0, 1)]}),
                ("sLabels", st {sLabels = ["a"]}),
                ("sMarks", st {sMarks = [spanAt 1]}),
                ("sTables", st {sTables = [TableSegment 1 0 Nothing 1]}),
                ("sDeferred", st {sDeferred = [figure 1 2]}),
                ("sPendingNotes", st {sPendingNotes = [(NoteId (spanAt 1) 1, 0, 1)]}),
                ("sBreaks", st {sBreaks = [PendingBreak BreakPage]}),
                ("sSet", st {sSet = ColumnSet 2 0 0 0}),
                ("sOuter", st {sOuter = ColumnSet 2 0 0 0}),
                ("sReserved", st {sReserved = 1}),
                ("sRules", st {sRules = [PlacedRule 1 False 0]}),
                ("sJoin", st {sJoin = Just (1, RuleGrid 16 10, RuleSide 2 2 1 False Nothing, 1)}),
                ("sNeed", st {sNeed = Just (spanAt 1, 2)}),
                ("sNeedAt", st {sNeedAt = Just (1, 0)}),
                ("sSpaces", st {sSpaces = [(1, 1)]}),
                ("sAdjust", st {sAdjust = 1}),
                ("sNoBreak", st {sNoBreak = [(UnmetNoBreak (spanAt 1), 1, 0, 0, (1, False))]}),
                ("sBlank", st {sBlank = [(spanAt 1, 1)]}),
                ("sBeforeSwitch", st {sBeforeSwitch = 1}),
                ("sSeen", st {sSeen = True}),
                ("sLastDeferred", st {sLastDeferred = True}),
                ("sHeadingOnly", st {sHeadingOnly = True}),
                ("sBox", st {sBox = Just (BoxAt 1 0 0 0 True)}),
                ("sBoxes", st {sBoxes = [BoxSegment 1 0 1]}),
                ("sSetAdjust", st {sSetAdjust = 1}),
                ("sCapacity", st {sCapacity = 5}),
                ("sNextCapacity", st {sNextCapacity = Just 5}),
                ("sBalanceHeight", st {sBalanceHeight = Just (1, 0, 3)}),
                ("sDeferredOrigins", st {sDeferredOrigins = Map.singleton 1 1})
              ]
        [name | (name, other) <- read', isJust (movedBy other st) || isJust (movedBy st other)] @?= ([] :: [String]),
      testCase "root ADR 0892 I4: a guess 0, 2 or 40 pages away is taken over, one 1 or 3 away or moved from or to page 1 is not" $
        forM_ [(cfg, st, p, k) | cfg <- configs, st <- starts cfg, p <- [1 .. 5], k <- shifts, p + k >= 1] $ \(_, st, p, k) ->
          movedBy (onPage p st) (elsewhere (onPage (p + k) st)) @?= if k == 0 || (even k && p > 1 && p + k > 1) then Just k else Nothing,
      testCase "root ADR 0892 I5: the result of a guess with its pages moved is that of the state moved" $
        forM_ [(cfg, st, p, k, iv) | cfg <- configs, st <- starts cfg, p <- [1 .. 5], k <- shifts, p + k >= 1, iv <- readers] $ \(cfg, st, p, k, iv) -> do
          let env = envOf (Book pageLines 1 cfg [])
              guess = onPage p st
              there = elsewhere (onPage (p + k) st)
              direct@(GridSolved after _) = alone env cfg there iv
          forM_ (movedBy guess there) $ \m -> do
            let moved@(GridSolved after' _) = moveSolved m guess there (solveWith env cfg guess iv)
            assertBool (show (sPage guess, k, iv)) (sameSolved moved direct)
            take 1 (sDone after') @?= take 1 (sDone after),
      testCase "root ADR 0892 I5: every page number of a state is moved" $ do
        let full p =
              (initialState (envOf (Book pageLines 1 spreads [])))
                { sPage = p,
                  sDone = [PageOut (p - 1) 0 False [] [] [] [] [] (ColumnSet 1 0 0 0) [] pageLines [] [] [], PageOut (p - 2) 0 False [] [] [] [] [] (ColumnSet 1 0 0 0) [] pageLines [] [] []],
                  sSections = [(1, p - 2), (2, p)],
                  sNeedAt = Just (p, 0),
                  sNoBreak = [(UnmetNoBreak (spanAt 1), p - 1, 0, 2, (1, False))],
                  sBalanceHeight = Just (p, 0, 3),
                  sPageShortfall = Map.fromList [(p - 1, 1), (p, 2)],
                  sDeferredOrigins = Map.fromList [(7, p - 1), (8, p)],
                  sColumnEmpties = [(p, 2)],
                  sColumnBodyLines = [(p, 4)]
                }
        forM_ shifts $ \k -> assertBool (show k) (movePages k (full 5) == full (5 + k)),
      testCase "root ADR 0892 I4: an odd number of pages away, and from page 1, a result with its pages moved would be another" $ do
        let wrong ps ks = or [not (sameSolved (moveSolved k guess there (alone env cfg guess iv)) (alone env cfg there iv)) | cfg <- configs, let env = envOf (Book pageLines 1 cfg []), st <- starts cfg, p <- ps, let guess = onPage p st, k <- ks, let there = onPage (p + k) st, iv <- readers]
        assertBool "one page on" (wrong [2, 3] [1])
        assertBool "from page 1" (wrong [1] [2]),
      testCase "root ADR 0892 I1, I3: an interval that starts on the page of the column closed last is taken over only when that column is equal" $ do
        let env = envOf (Book pageLines 1 spreads [])
            after end = let GridSolved st _ = alone env spreads (initialState env) (para 0 3 : end, True) in st
            under = after setEnd
            next = after [FBreak BreakPage]
        map poNumber (take 1 (sDone under)) @?= [sPage under]
        movedBy under under @?= Just 0
        movedBy (otherColumn under) under @?= Nothing
        map poNumber (take 1 (sDone next)) @?= [sPage next - 1]
        movedBy (otherColumn next) next @?= Just 0,
      testCase "root ADR 0892 I1: the page of two states that differ only in their costs is placed once, for the results of both" $ do
        placed <- newIORef []
        let b = Book pageLines 1 spreads []
            env = (envOf b) {envAvoid = recorded placed}
            GridSolved st _ = alone (envOf b) spreads (initialState (envOf b)) ([para 0 3, FBreak BreakPage], True)
            start = intervalStart spreads st [figure 100 3, para 110 9]
            dearer = start {dpCost = 7, dpPages = 1, dpDRev = [1], dpIsGreedy = False}
            placings nodes = do
              writeIORef placed []
              let layer = described (expandLayer env spreads False nodes)
              layer `seq` length layer @?= length (described (expandLayer (envOf b) spreads False nodes))
              layer @?= described (concatMap (expandLayer (envOf b) spreads False . pure) nodes)
              length <$> readIORef placed
        one <- placings [start]
        assertBool "a figure is placed" (one > 0)
        two <- placings [start, dearer]
        two @?= one
        -- the same two with the column closed last of another page placed apart
        apart <- placings [start, start {dpState = let (s, rest, side) = dpState start in (s {sUsed = 1}, rest, side)}]
        assertBool "two states that are not the same are placed apart" (apart > one),
      testCase "root ADR 0892 I1: two states of a no-break that waits, the column closed last another, are placed apart" $ do
        let env = envOf (Book pageLines 1 spreads [])
            GridSolved st0 _ = alone env spreads (initialState env) ([para 0 3, FBreak BreakPage], True)
            waiting = st0 {sNoBreak = [(UnmetNoBreak (spanAt 9), 1, 0, 0, (1, False))]}
            empty = waiting {sDone = [c {poSlots = []} | c <- sDone waiting]}
            nodes = [intervalStart spreads st [para 100 2, para 110 9] | st <- [waiting, empty]]
            singly = map (expandLayer env spreads False . pure) nodes
        assertBool "the same but for the column closed" (samePlacing waiting {sNoBreak = []} empty {sNoBreak = []})
        samePlacing waiting empty @?= False
        described (expandLayer env spreads False nodes) @?= described (concat singly)
        case map described singly of
          [a, c] -> assertBool "the no-break is met in one of them only" (a /= c)
          _ -> assertFailure "two states"
    ]
  where
    shifts = [-3 .. 4] <> [40]
    -- what the search does not read is another
    elsewhere st = (if all ((< sPage st) . poNumber) (take 1 (sDone st)) then otherColumn st else st) {sSections = [(9, 1)], sUnmet = [UnmetNoBreak (spanAt 1)]}
    otherColumn st = st {sDone = [c {poLabels = ["other"]} | c <- sDone st]}

-- | No frame of wrap around, each place asked for recorded: a figure placed asks for that of its column.
recorded :: IORef [Int] -> AvoidAt Int
recorded placed p _ _ i = unsafePerformIO (atomicModifyIORef' placed (\seen -> (p * 1000 + i : seen, [])))
{-# NOINLINE recorded #-}
