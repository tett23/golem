{-# OPTIONS_GHC -fno-full-laziness -fno-cse #-}

{- | The choice of page breaks by dynamic programming (root ADR 0655), on
every small flow of paragraphs, headings and figures in columns of 3 to 5
grid lines, pages of one or two columns: one section, as the flows have
no page break.

The cost is counted again here from the pages laid out: the grid lines
left empty in each column of the pages before the last, squared, and the
pages each figure is placed after the page it is written on, squared and
weighed. A figure is written on the page of the line or heading written
right before it, or on page 1.
-}
module OptimalBreakEnum (optimalBreakTests) where

import Control.Monad (replicateM)
import Data.Bits (xor)
import Data.Char (ord)
import Data.IntMap.Strict qualified as IntMap
import Data.List ((\\))
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Word (Word64)
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Optimal (Schedule)
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp (..))
import PaginateEnum (Element (..), Input (..), enumFlows)
import PaginateFixtures (breakingBefore, noAvoid)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

-- | page-breaking = "optimal" with the shortfall and the weight given.
optimal :: Int -> Int -> PageBreaking
optimal s w = breakingBefore {pbOptimal = True, pbShortfall = s, pbFigureWeight = w}

-- | The default of [composition]: "optimal", page-shortfall = 2, figure-distance-weight = 10.
byDefault :: PageBreaking
byDefault = optimal 2 10

-- | The input laid out with the breaking given.
layout :: PageBreaking -> Input -> [PageOut]
layout b (Input c k es) = paginateHardPrefixes b Map.empty noAvoid Set.empty maxBound 1 (ColumnSet k 0 0 0) c (enumFlows es)

-- | The input laid out with the shortfall of each page given.
scheduled :: Schedule -> PageBreaking -> Input -> [PageOut]
scheduled sched b (Input c k es) = paginateScheduled sched b Map.empty noAvoid Set.empty maxBound 1 (ColumnSet k 0 0 0) c (enumFlows es)

-- | The shortfall of each page that the breaking chooses for the input.
chosen :: PageBreaking -> Input -> Schedule
chosen b (Input c k es) = gridSchedule (gridEnv b Map.empty noAvoid Set.empty maxBound 1 (ColumnSet k 0 0 0) c) (enumFlows es)

-- | The elements of the flows: paragraphs of 1 to 4 lines, a heading and figures of 1 to c lines.
elementsOf :: Int -> [Element]
elementsOf c = map EPara [1 .. 4] <> [EHeading] <> map EFigure [1 .. c]

-- | Every input of up to @n@ elements.
casesUpTo :: Int -> [Input]
casesUpTo n = [Input c k es | c <- [3 .. 5], k <- [1, 2], m <- [0 .. n], es <- replicateM m (elementsOf c)]

-- | The pages of a layout.
pagesOf :: [PageOut] -> Int
pagesOf ps = maximum (0 : map poNumber ps)

-- | The grid lines of each figure of the input, by its id.
figureLines :: Input -> Map.Map Int Int
figureLines input = Map.fromList [(i, n) | FFigure i n _ _ <- enumFlows (inElements input)]

-- | The grid lines used in a column, from its top.
usedIn :: Map.Map Int Int -> PageOut -> Int
usedIn figures po = maximum (0 : [pos + heightOf slot | (pos, slot) <- poSlots po])
  where
    heightOf = \case
      SHeading _ n -> n
      SFigure i -> Map.findWithDefault 1 i figures
      _ -> 1

-- | The grid lines used in each column of page @q@, the columns not written as 0.
columnsOf :: Input -> [PageOut] -> Int -> [Int]
columnsOf input ps q =
  [ maybe 0 (usedIn (figureLines input)) (lookup j [(poColumn po, po) | po <- ps, poNumber po == q, not (poBlank po)])
  | j <- [0 .. inColumns input - 1]
  ]

-- | The cost of a layout of one section (root ADR 0655), counted from its pages.
costOf :: Int -> Input -> [PageOut] -> Int
costOf weight input ps =
  let lastPage = pagesOf ps
      gaps = sum [let g = inLines input - u in g * g | q <- [1 .. lastPage - 1], u <- columnsOf input ps q]
      places = Map.fromList [(i, poNumber po) | po <- ps, (_, SFigure i) <- poSlots po]
      lineAt = Map.fromList [(l, poNumber po) | po <- ps, (_, slot) <- poSlots po, l <- case slot of SLine l -> [l]; SHeading l _ -> [l]; _ -> []]
      origins = go 1 (enumFlows (inElements input))
        where
          go _ [] = []
          go p (f : rest) = case f of
            FParagraph _ ls -> go (maybe p (\l -> Map.findWithDefault p (lbId l) lineAt) (lastOf ls)) rest
            FHeading {fhLines = ls} -> go (maybe p (\l -> Map.findWithDefault p (lbId l) lineAt) (lastOf ls)) rest
            FFigure i _ _ _ -> (i, p) : go p rest
            _ -> go p rest
          lastOf ls = if null ls then Nothing else Just (last ls)
      distance (i, o) = let k = Map.findWithDefault o i places - o in k * k
   in gaps + weight * sum (map distance origins)

-- | The schedule with the shortfall of page @q@ set to 0.
zeroAt :: Int -> Schedule -> Schedule
zeroAt = IntMap.delete

-- | Whether page @q@ closes no more than @s@ grid lines of each column early against 0 there (I4).
withinShortfall :: Int -> Input -> PageBreaking -> Schedule -> Int -> Bool
withinShortfall s input b sched q =
  sum (columnsOf input (scheduled sched b input) q) >= sum (columnsOf input (scheduled (zeroAt q sched) b input) q) - s * inColumns input

-- | The diagnostics of a layout.
unmetOf :: [PageOut] -> [Unmet]
unmetOf = concatMap poUnmet

-- | Whether a schedule is one that the choice may use: I4 and no diagnostic of its own on each page.
admissible :: Int -> Input -> PageBreaking -> Schedule -> Bool
admissible s input b sched =
  and
    [ withinShortfall s input b sched q && null (unmetOn q sched \\ unmetOn q (zeroAt q sched))
    | q <- IntMap.keys sched
    ]
  where
    unmetOn q sc = concat [poUnmet po | po <- scheduled sc b input, poNumber po <= q]

-- | Every schedule of shortfalls up to @s@ on pages 1 to @n@.
schedules :: Int -> Int -> [Schedule]
schedules s n = [IntMap.fromList [(q, d) | (q, d) <- zip [1 ..] ds, d > 0] | ds <- replicateM n [0 .. s]]

-- | The hashes of the layouts of every input of up to four elements by the pagination before root ADR 0655, in the grid and in free placement.
gridPinned, freePinned :: Word64
gridPinned = 7015947009386193781
freePinned = 9484700108151544811

fnv :: Word64 -> String -> Word64
fnv = foldl' (\h ch -> (h `xor` fromIntegral (ord ch)) * 1099511628211)

-- | The hash of the layouts of the inputs given, in their order.
hashOf :: (Show a) => (Input -> a) -> [Input] -> Word64
hashOf f = foldl' (\h input -> fnv h (show (f input))) 14695981039346656037

-- | The input in free placement: a grid line is 10 sp, and so is the pitch of the page.
freeLayout :: PageBreaking -> Input -> Either PhysicalFailure [PageOutAt Sp]
freeLayout b (Input c k es) =
  paginatePhysical
    (PhysicalSettings 10 10 (Sp (10 * toInteger c)) (Sp (10 * toInteger c)) 0 (ColumnSet k 0 0 0) Map.empty Map.empty Map.empty Map.empty Map.empty Nothing Set.empty noAvoid Map.empty b)
    (map (fmap (\n -> Sp (10 * toInteger n))) (enumFlows es))

-- | The pages of free placement in grid lines of 10 sp, to count their cost as the grid's.
onGrid :: [PageOutAt Sp] -> [PageOut]
onGrid = map (fmap (\(Sp n) -> fromInteger (n `div` 10)))

optimalBreakTests :: TestTree
optimalBreakTests =
  testGroup
    "the page breaks chosen by dynamic programming (root ADR 0655)"
    [ testCase "root ADR 0655 I1, I2: no more pages than the greedy layout, and no more cost with as many, on every input of up to four elements" $
        firstBad
          [ (input, (pagesOf o, costOf 10 input o), (pagesOf g, costOf 10 input g))
          | input <- casesUpTo 4,
            let o = layout byDefault input
                g = layout breakingBefore input,
            pagesOf o > pagesOf g || (pagesOf o == pagesOf g && costOf 10 input o > costOf 10 input g)
          ],
      testCase "root ADR 0655 I4: no page closes more than page-shortfall grid lines of each column early, on every input of up to four elements" $
        firstBad
          [ (input, q)
          | input <- casesUpTo 4,
            let sched = chosen byDefault input,
            q <- IntMap.keys sched,
            not (withinShortfall 2 input byDefault sched q)
          ],
      testCase "root ADR 0655 I8: the diagnostics are those of the pages laid out with 0 there, on every input of up to four elements" $
        firstBad
          [ (input, extra)
          | input <- casesUpTo 4,
            let sched = chosen byDefault input
                zeros = concat [[po | po <- scheduled (zeroAt q sched) byDefault input, poNumber po == q] | q <- [1 .. pagesOf (layout byDefault input)]]
                extra = unmetOf (layout byDefault input) \\ unmetOf zeros,
            not (null extra)
          ],
      testCase "root ADR 0655 I7: the layout chosen is of the fewest pages and the least cost of every schedule that may be used, on every input of up to three elements" $
        firstBad
          [ (input, best, got)
          | input <- casesUpTo 3,
            let g = layout breakingBefore input
                candidates = [scheduled sc byDefault input | sc <- schedules 2 (pagesOf g), admissible 2 input byDefault sc]
                best = minimum [(pagesOf ps, costOf 10 input ps) | ps <- g : candidates]
                o = layout byDefault input
                got = (pagesOf o, costOf 10 input o),
            got /= best
          ],
      testCase "root ADR 0655 I5: with page-breaking = \"greedy\" or page-shortfall = 0 every input of up to four elements is laid out as before the ADR" $ do
        hashOf (layout breakingBefore) (casesUpTo 4) @?= gridPinned
        hashOf (layout (optimal 0 10)) (casesUpTo 4) @?= gridPinned,
      testCase "root ADR 0655 I1, I2: in free placement, no more pages than the greedy layout, and no more cost with as many, on every input of up to four elements" $
        firstBad
          [ (input, (pagesOf o, costOf 10 input o), (pagesOf g, costOf 10 input g))
          | input <- casesUpTo 4,
            Right o <- [onGrid <$> freeLayout byDefault input],
            Right g <- [onGrid <$> freeLayout breakingBefore input],
            pagesOf o > pagesOf g || (pagesOf o == pagesOf g && costOf 10 input o > costOf 10 input g)
          ],
      testCase "root ADR 0655 I5: in free placement, with page-breaking = \"greedy\" or page-shortfall = 0 every input of up to four elements is laid out as before the ADR" $ do
        hashOf (freeLayout breakingBefore) (casesUpTo 4) @?= freePinned
        hashOf (freeLayout (optimal 0 10)) (casesUpTo 4) @?= freePinned,
      testCase "root ADR 0655 I6: in free placement, the same input gives the same layout" $
        firstBad [input | input <- casesUpTo 3, freeLayout byDefault input /= freeLayout byDefault input],
      testCase "root ADR 0655 I6: the same input gives the same layout" $
        firstBad [input | input <- casesUpTo 3, layout byDefault input /= layout byDefault input],
      testCase "root ADR 0655 I7: a heading sent on leaves 4 lines empty; the page before closes 2 lines early, the empty lines 2 and 2 (cost 16 to 8)" $ do
        -- 6 lines: paragraphs of 2 lines, the heading at the end of page 1 sent on with the paragraph after it
        let input = Input 6 1 [EPara 2, EPara 2, EHeading, EPara 4, EPara 2, EHeading, EPara 4]
            g = layout breakingBefore input
            o = layout byDefault input
        assertBool (show g) (pagesOf o <= pagesOf g)
        assertBool (show (costOf 10 input o, costOf 10 input g)) (costOf 10 input o < costOf 10 input g),
      testCase "root ADR 0655 I1, I7: a page closed early that would add a page is not closed early" $ do
        -- one page of 5 full lines: closing it early adds a page
        let input = Input 5 1 [EPara 4, EPara 1]
        layout byDefault input @?= layout breakingBefore input,
      testCase "root ADR 0655 I1, I7: an empty flow and a flow of one page are laid out as greedy" $ do
        layout byDefault (Input 5 1 []) @?= layout breakingBefore (Input 5 1 [])
        layout byDefault (Input 5 1 [EPara 3]) @?= layout breakingBefore (Input 5 1 [EPara 3])
    ]
  where
    firstBad :: (Show a) => [a] -> IO ()
    firstBad = \case
      [] -> pure ()
      bad : _ -> assertFailure (show bad)

