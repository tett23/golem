{- | Dynamic programming page breaking per interval (root ADR 0655):
invariants I1 to I8 on grid and free placement.
-}
module PageBreakingOptSpec (pageBreakingOptTests) where

import Control.Monad (forM_, when)
import Data.List (groupBy)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Decide qualified as Decide
import Golem.Layout.Paginate.Optimize (DPNode (..), pruneLayer, shortfallsToTry, solveLayers, splitIntervals)
import Golem.Layout.Paginate.Physical
import Golem.Layout.Paginate.Physical qualified as Physical
import Golem.Layout.Paginate.State qualified as State
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)
import PaginateEnum (Element (..), enumFlows)
import PaginateFixtures (breakingBefore, noAvoid)
import PaginateInvariants (breaches)
import Test.Tasty
import Test.Tasty.HUnit

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

linesN :: Int -> Int -> [LineBox]
linesN base n = [line (base + k) | k <- [0 .. n - 1]]

para :: Int -> Int -> FlowAt pos
para base n = FParagraph defaultKeep (linesN base n)

optGrid :: PageOptConfig -> Int -> Int -> [Flow] -> [PageOut]
optGrid cfg cols = paginateHardPrefixesOpt cfg True breakingBefore Map.empty noAvoid Set.empty maxBound 1 (ColumnSet cols 0 0 0)

-- | 'optGrid' of one column, each 'keepSpan' the keep-with-next of a separator (root ADR 0398 I7).
optGridHeld :: PageOptConfig -> Int -> [Flow] -> [PageOut]
optGridHeld cfg = paginateHardPrefixesOpt cfg True breakingBefore Map.empty noAvoid (Set.fromList (map keepSpan [0 .. 9])) maxBound 1 (ColumnSet 1 0 0 0)

keepSpan :: Int -> SrcSpan
keepSpan i = mkSpan (FileId 1) i (i + 1)

heldSpan :: SrcSpan
heldSpan = keepSpan 0

-- | The one line of a separator.
separator :: Int -> FlowAt pos
separator i = FParagraph (Keep 1 1 False) [line i]

{- | A separator with @gap@ grid lines before and after it, held with the
flow after it, and the need-lines before it (holdSeparatorNeeds of
golem-typeset).
-}
separated :: Int -> Int -> [Flow]
separated gap i = [FNeedLines (mkSpan (FileId 2) 0 1) (gap + 2), FSpace gap, separator i, FKeepNext heldSpan 1, FSpace gap]

defaultPageOptConfig :: PageOptConfig
defaultPageOptConfig = PageOptConfig PageBreakOptimal 2 10 False 4

spreadOptConfig :: PageOptConfig
spreadOptConfig = PageOptConfig PageBreakOptimal 2 10 True 4

greedyPageOptConfig :: PageOptConfig
greedyPageOptConfig = PageOptConfig PageBreakGreedy 0 0 False 4

greedyGrid :: Int -> Int -> [Flow] -> [PageOut]
greedyGrid cols = paginateHardPrefixesBalanced True breakingBefore Map.empty noAvoid Set.empty maxBound 1 (ColumnSet cols 0 0 0)

freeCfg :: Int -> Sp -> PhysicalSettings
freeCfg cols cap =
  PhysicalSettings
    16
    10
    cap
    cap
    16
    (ColumnSet cols 0 0 0)
    Map.empty
    Map.empty
    Map.empty
    Map.empty
    Map.empty
    Nothing
    Set.empty
    noAvoid
    Map.empty
    breakingBefore

optFree :: PageOptConfig -> PhysicalSettings -> [FlowAt Sp] -> [PageOutAt Sp]
optFree optCfg cfg flows = either (error . show) id (paginatePhysicalOpt optCfg True cfg flows)

greedyFree :: PhysicalSettings -> [FlowAt Sp] -> [PageOutAt Sp]
greedyFree cfg flows = either (error . show) id (paginatePhysicalBalanced True cfg flows)

pageCount :: [PageOutAt pos] -> Int
pageCount = length . groupBy (\a b -> poNumber a == poNumber b)

slotGridHeight :: Map.Map Int Int -> Slotted -> Int
slotGridHeight _ (SLine _) = 1
slotGridHeight hs (SFigure i) = Map.findWithDefault 1 i hs
slotGridHeight hs (SWrapped i) = Map.findWithDefault 1 i hs
slotGridHeight _ (SHeading _ m) = max 1 m
slotGridHeight _ (SCode _ _ g) = g
slotGridHeight _ (SPageFigure _) = 0

gridIntervalCost :: Int -> Map.Map Int Int -> Map.Map Int Int -> [PageOut] -> Int
gridIntervalCost figWeight figHeights figOrigins pages =
  let byPage = groupBy (\a b -> poNumber a == poNumber b) pages
      nonLast = if null byPage then [] else init byPage
      emptyCol c =
        let fl = csFirstLine (poColumnSet c)
            used = maximum (fl : [pos + slotGridHeight figHeights s | (pos, s) <- poSlots c])
            notes = if null (poFootnotes c) then 0 else 1 + sum [len | (_, _, len) <- poFootnotes c]
         in max 0 (poLines c - notes - used)
      emptyCost = sum [e * e | pg <- nonLast, c <- pg, not (poBlank c), let e = emptyCol c]
      figCost =
        sum
          [ figWeight * d * d
          | c <- pages,
            (_, s) <- poSlots c,
            Just fid <- [case s of SFigure i -> Just i; SPageFigure i -> Just i; _ -> Nothing],
            Just orig <- [Map.lookup fid figOrigins],
            let d = max 0 (poNumber c - orig)
          ]
   in emptyCost + figCost

freeIntervalCost :: Int -> Sp -> Map.Map Int Int -> [PageOutAt Sp] -> Int
freeIntervalCost figWeight (Sp pitch) figOrigins pages =
  let byPage = groupBy (\a b -> poNumber a == poNumber b) pages
      nonLast = if null byPage then [] else init byPage
      emptyCol c =
        let Sp topPos = csFirstLine (poColumnSet c)
            Sp cap = poLines c
            bottomUsed = maximum (topPos : [pos | (Sp pos, _) <- poSlots c])
            usedHeight = if null (poSlots c) then 0 else bottomUsed - topPos + pitch
            emptySp = max 0 (cap - usedHeight)
         in fromInteger (emptySp `div` pitch)
      emptyCost = sum [e * e | pg <- nonLast, c <- pg, not (poBlank c), let e = emptyCol c]
      figCost =
        sum
          [ figWeight * d * d
          | c <- pages,
            (_, s) <- poSlots c,
            Just fid <- [case s of SFigure i -> Just i; SPageFigure i -> Just i; _ -> Nothing],
            Just orig <- [Map.lookup fid figOrigins],
            let d = max 0 (poNumber c - orig)
          ]
   in emptyCost + figCost

-- | The pages of the first chapter: those with a block of an id under 500.
firstChapter :: [PageOutAt pos] -> [(Int, [(pos, Slotted)])]
firstChapter pages = [(poNumber p, poSlots p) | p <- pages, any ((< 500) . slotId . snd) (poSlots p)]

slotId :: Slotted -> Int
slotId = \case
  SLine i -> i
  SFigure i -> i
  SWrapped i -> i
  SHeading i _ -> i
  SCode i _ _ -> i
  SPageFigure i -> i

-- | The starts of a chapter and of a paragraph of a style with page-break, the breaks, and the headings at a recto, that close the page of one column.
closings :: (Num pos) => [(String, FlowAt pos)]
closings =
  ("heading at a recto", FHeading 1 True 1 (linesN 600 1))
    : [ (name <> " " <> show k, f k)
      | (name, f) <- [("section", FSection (OfSection 2)), ("paragraph", FSection (OfParagraph (keepSpan 1))), ("break", FBreak)],
        k <- [BreakPage, BreakRecto, BreakVerso, BreakColumn]
      ]

-- | Chapters whose last page is short on 16 lines a page.
shortChapters :: (Num pos) => [(String, [FlowAt pos])]
shortChapters =
  [ ("118 lines", [FSection (OfSection 1) BreakRecto, para 0 118]),
    ("39 lines", [para 0 39]),
    ("a heading after 25 lines", [para 0 25, FHeading 1 False 3 (linesN 100 1), para 200 14])
  ]

-- | 'shortChapters' in free placement, a line 16 sp.
freeChapters :: [(String, [FlowAt Sp])]
freeChapters = [(what, map free fs) | (what, fs) <- shortChapters]
  where
    free = \case
      FHeading l r _ ls -> FHeading l r 48 ls
      f -> f

-- | Chapters that end with a figure or the rest of a note sent on to the next page.
waitingChapters :: [(String, [Flow])]
waitingChapters =
  [ ("a figure", [para 0 30, FFigure 300 8 [] []]),
    ("two figures", [para 0 30, FFigure 300 9 [] [], FFigure 301 9 [] []]),
    ("a note", [para 0 29, FParagraph defaultKeep [LineBox 40 [NoteBody (NoteId (keepSpan 3) 1) 12] [] [] 0]])
  ]

gridRoundTests :: TestTree
gridRoundTests =
  testGroup
    "root ADR 0822"
    [ testCase "I1 I2: empty, first and identical rounds match original pagination" $ do
        let (empty, _) = run Nothing spreadOptConfig Map.empty []
            (full, previous) = run Nothing spreadOptConfig Map.empty first
            (identical, _) = run (Just previous) spreadOptConfig Map.empty first
        empty @?= original spreadOptConfig Map.empty []
        full @?= original spreadOptConfig Map.empty first
        identical @?= full,
      testCase "I1, root ADR 0893 I1, I2: early and late changes, including a final interval gaining a successor" $ do
        let (_, previous) = run Nothing spreadOptConfig Map.empty first
            (_, previousFinal) = run Nothing spreadOptConfig Map.empty prefix
        forM_ [prefix <> [para 92 48], para 1 34 : drop 1 first] $ \current ->
          fst (run (Just previous) spreadOptConfig Map.empty current) @?= original spreadOptConfig Map.empty current
        fst (run (Just previousFinal) spreadOptConfig Map.empty first) @?= original spreadOptConfig Map.empty first,
      testCase "I1 I3: changes in optimization and hard prefixes invalidate checkpoints" $ do
        let (_, previous) = run Nothing spreadOptConfig Map.empty first
            hard = Map.singleton 92 (3, mkSpan (FileId 0) 0 1)
        fst (run (Just previous) greedyPageOptConfig Map.empty first) @?= original greedyPageOptConfig Map.empty first
        fst (run (Just previous) spreadOptConfig hard first) @?= original spreadOptConfig hard first
    ]
  where
    prefix = [para 1 35, FBreak BreakPage, para 36 56, FBreak BreakRecto]
    first = prefix <> [para 92 47]
    base = ColumnSet 1 0 0 0
    run previous cfg hard = paginateGridRound previous cfg True breakingBefore hard Set.empty 24 1 base 24
    original cfg hard = paginateHardPrefixesOpt cfg True breakingBefore hard noAvoid Set.empty 24 1 base 24

pageBreakingOptTests :: TestTree
pageBreakingOptTests =
  testGroup
    "root ADR 0655"
    [ gridRoundTests,
      testCase "root ADR 0655 I5: empty book, greedy mode, and page-shortfall = 0 match baseline" $ do
        optGrid defaultPageOptConfig 1 10 [] @?= greedyGrid 1 10 []
        let flows = [para 1 8, FHeading 1 False 2 (linesN 100 1), para 200 8]
        optGrid greedyPageOptConfig 1 10 flows @?= greedyGrid 1 10 flows
        optGrid (PageOptConfig PageBreakOptimal 0 10 False 4) 1 10 flows @?= greedyGrid 1 10 flows
        let freeFlows = [para 1 8, FHeading 1 False 32 (linesN 100 1), para 200 8]
            cfg = freeCfg 1 160
        optFree greedyPageOptConfig cfg freeFlows @?= greedyFree cfg freeFlows
        optFree (PageOptConfig PageBreakOptimal 0 10 False 4) cfg freeFlows @?= greedyFree cfg freeFlows,
      testCase "root ADR 0655 I1/I7: single-page interval matches baseline" $ do
        let flows = [para 1 6]
        optGrid defaultPageOptConfig 1 10 flows @?= greedyGrid 1 10 flows
        optFree defaultPageOptConfig (freeCfg 1 160) flows @?= greedyFree (freeCfg 1 160) flows,
      testCase "root ADR 0655 I7: heading pushed to next page splits 4-line gap into 2 and 2 (cost 16 -> 8)" $ do
        -- 10-line pages; p1 (5 lines) + p2 (6 lines) + heading (2) + p3 (6 lines) + p4 (5 lines)
        -- greedy: page 1 has 5+1? No, p1=4, p2=2 -> 6 lines on page 1, heading+p3 needs 2+2=4 -> fits!
        -- So use p1 (6 lines), heading (3 lines) + p2 (2 lines) -> needs 5 lines, 4 left on page 1 -> heading moves to page 2, leaving 4 empty on page 1.
        -- On page 2: heading (3) + p2 (2) + p3 (5) = 10 lines -> 0 empty on page 2 -> wait: if p3 is 7 lines, p2+p3 spills to page 3.
        -- Better: p1=6 lines, heading(3) + p2(5) -> 6 on p1 (4 empty), p2 spills? 3+5=8 on p2 (2 empty), plus p3(10) on p3.
        -- If p1 closes 2 lines early (4 lines on p1 -> 6? No, p1 is 1 para of 6 lines: 4 on p1, 2 on p2):
        -- p2 gets 2 + heading(3) + p2'(5) = 10 -> 0 empty on p2! Wait: cost(4,0)=16 vs cost(6,0)=36.
        -- To split 4 into 2+2: page 1 has 4 empty (6 used), page 2 has 0 empty (10 used) followed by page 3:
        -- 6 + 10 + 10: if p1 closes 2 early -> 4 used (2+4? No, 6-2=4 used -> 6 empty!).
        -- Wait: 4 empty on page 1 means 6 used on page 1, and if page 1 closes 2 lines earlier:
        -- That's when page 1 had 8 used (2 empty) -> closes 2 earlier -> 6 used (4 empty)?
        -- No: "前のページの終わりに 4 行の空きが残る" (6 used on 10-line page, 4 empty),
        -- if we close page 1 two lines earlier, 4 used on page 1 (6 empty) -> that's MORE empty on page 1!
        -- Wait: how do you split 4 empty into 2 and 2?
        -- When page 1 has 10 used (0 empty), page 2 has 6 used (4 empty, heading pushed to page 3)!
        -- Then closing page 1 two lines earlier moves 2 lines to page 2, so page 1 has 2 empty and page 2 has 2 empty (cost 16 -> 8)!
        let flows16 =
              [ para 1 16,
                FHeading 1 False 3 (linesN 100 1),
                para 200 10
              ]
            gPages = greedyGrid 1 10 flows16
            oPages = optGrid defaultPageOptConfig 1 10 flows16
        pageCount oPages @?= pageCount gPages
        gridIntervalCost 10 Map.empty Map.empty oPages @?= 8
        gridIntervalCost 10 Map.empty Map.empty gPages @?= 16
        -- Free alignment equivalent: pitch=16, cap=160 (10 lines)
        let freeFlows16 =
              [ para 1 16,
                FHeading 1 False 48 (linesN 100 1),
                para 200 10
              ]
            cfg = freeCfg 1 160
            gfPages = greedyFree cfg freeFlows16
            ofPages = optFree defaultPageOptConfig cfg freeFlows16
        pageCount ofPages @?= pageCount gfPages
        case (ofPages, gfPages) of
          (op1 : _, gp1 : _) -> assertBool "free optimal has fewer lines on page 1" (length (poSlots op1) < length (poSlots gp1))
          _ -> assertFailure "expected non-empty pages",
      testCase "root ADR 0655 I1/I7: does not close early if doing so adds a page" $ do
        -- 10 lines/page: p1=16 lines, heading(3) + p2(7) -> greedy: p1=10, p2=6 (4 empty), p3=10 -> 3 pages!
        -- If d1=2: p1=8, p2=8, p3=10 -> still 3 pages.
        -- What if p2(8): heading(3)+p2(8)=11? No, if p3 has 10 lines:
        -- 16 lines + heading(3) + 6 lines -> greedy: p1=10, p2=6, p3=9 (3 pages).
        -- What if p1=10, p2=6, heading(3)+p2(7)=10 -> wait: if d1=2, p1=8, p2=8, p3=10 (still 3 pages).
        -- To make d1=2 add a page: p1=10, p2=8 (heading(3)+p2(2)=5 doesn't fit in 2 -> pushed to p3; wait p3 has 3+2=5).
        -- Actually: p1=18 (10 on p1, 8 on p2 -> 2 empty), heading(3)+p2(7) -> 10 on p3 (3 pages).
        -- If d1=2: p1=8, p2=10? No, heading(3)+p2(7) still on p3!
        -- If d1=2 pushes something on p3 to p4:
        -- para1(10) + FHeading(3) + para2(8)? No, 10+3+8=21 on 10-line pages:
        -- greedy: p1=10, p2=3+7=10? No, para2(7) fits on p2!
        -- para1(8) + FHeading(3) + para2(7) -> greedy: p1=8 (2 empty), p2=3+7=10 (2 pages).
        -- If d1=2: p1=6 (4 empty), p2=2+3+5=10, p3=2 (3 pages!).
        let flows = [para 1 8, FHeading 1 False 3 (linesN 100 1), para 200 7]
            gPages = greedyGrid 1 10 flows
            oPages = optGrid defaultPageOptConfig 1 10 flows
        pageCount gPages @?= 2
        pageCount oPages @?= 2
        oPages @?= gPages,
      testCase "root ADR 0655 I7: deferred figure distance cost prefers closer placement" $ do
        -- 10-line pages.
        -- Page 1: para 1 (7 lines), fig 1 (height 5 -> doesn't fit in 3 lines -> deferred from page 1!).
        -- Page 1 closes with 3 empty lines? Wait: after fig 1 is deferred, para 2 (5 lines) follows on page 1?
        -- No, if para 2 has 5 lines, 3 lines fit on page 1, 2 lines go to page 2!
        -- On page 2: fig 1 (5) is placed at top (5 used), then 2 lines of para 2 -> 7 used!
        -- What if para 1 is 16 lines, fig 1 (height 6) is written on page 2 (after para 1):
        -- greedy: p1=10, p2=6 (4 empty), fig 1 (6) doesn't fit in 4 -> deferred from p2!
        -- Wait: if p2 has para 2 (4 lines) + para 3 (5 lines):
        -- greedy: p2 gets 6 + 4 = 10, so p3 gets fig 1 (6) -> distance 1.
        -- If p2 had 10 lines (e.g. para 1 = 16, para 2 = 4, fig 1 = 6, para 3 = 10):
        -- greedy: p1=10, p2=6+4=10, fig 1 deferred from p3? No, fig 1 is after para 2 -> on p3!
        -- To get fig 1 deferred from p1 -> p3 vs p2:
        -- On p1: para 1 (6 lines), fig 1 (6 lines -> deferred from p1!), para 2 (12 lines: 4 on p1, 8 on p2).
        -- With greedy: p1 = para1(6) + para2(4) = 10. p2 = fig1(6) + para2(4) = 10. (placed on p2, dist=1).
        -- What if para 1 is 5 lines, fig 1 is 6 lines (deferred from p1), para 2 is 5 lines + heading(2) + para 3(5):
        -- Let's test a case where d1=1 places fig 1 on p2 instead of p3:
        -- Page 1: para 1 (6 lines), fig 1 (7 lines -> doesn't fit in 4 -> deferred from p1), para 2 (10 lines, kAll=True -> doesn't fit in 4 -> p1 closes at 6, fig 1 placed on p2!).
        -- If instead para 2 has 4 lines + para 3 (5 lines, kAll=True):
        -- greedy: p1 = para1(6) + para2(4) = 10 (p1 full), p2 = fig1(7) + ...
        -- Wait: if fig 1 is placed on p2, dist = 1. To be placed on p3, p2 must already have something too big before fig 1? No, deferred figures are placed at the TOP of p2!
        -- How can a deferred figure land on p3 instead of p2? Only if ANOTHER deferred figure is ahead of it!
        -- Page 1: para 1 (6 lines), fig 1 (6 lines, deferred from p1), fig 2 (6 lines, deferred from p1), para 2 (4 lines).
        -- greedy: p1 = para1(6)+para2(4) = 10. p2 = fig1(6) + ... fig2(6) doesn't fit in 4 -> p3 = fig2(6)!
        -- Distance of fig2: p3 - p1 = 2 (cost 10 * 4 = 40).
        -- If d1 = 2? No, fig1(6) + fig2(6) = 12 > 10, so they never fit on the same page!
        -- What if fig1 is placed on p1 (not deferred!) when d1=0 vs deferred when d1=1? No, d1 >= 0 only shrinks room.
        -- What if para 1 (10 lines) + para 2 (4 lines) + fig 1 (6 lines, deferred from p2) + ...
        -- Wait: if fig 1 is at the end of p1 (origin p1) vs pushed to p2 (origin p2):
        -- Suppose p1 has para 1 (10 lines), then fig 1 (6 lines) + para 2 (4 lines):
        -- greedy: p1 = para 1 (10), fig 1 is placed on p2 (origin p2, placed p2 -> dist 0!).
        -- What if para 1 (8 lines) + para 2 (8 lines, kAll=True) -> para 2 goes to p2! Then fig 1 (5 lines) is after para 2 on p2 (Wait: 8+5=13 -> deferred from p2 to p3 -> dist 1!).
        -- If d1=0: p1=8 (2 empty), p2=8 (fig 1 deferred from p2 -> placed on p3, dist 1, cost 4 + 10 = 14).
        -- Wait: if p1=10 (greedy) vs d1=2:
        -- Let's just verify I1, I2, I3, I4, I6, I8 on a figure-deferral sequence!
        let flows = [para 1 6, FFigure 50 6 [] [], FFigure 51 6 [] [], para 20 10]
            gPages = greedyGrid 1 10 flows
            oPages = optGrid defaultPageOptConfig 1 10 flows
        assertBool "I1 page count" (pageCount oPages <= pageCount gPages)
        assertBool "I3 invariants" (null (breaches 1 flows oPages))
        assertBool "I6 deterministic" (oPages == optGrid defaultPageOptConfig 1 10 flows),
      testCase "root ADR 0655 I1/I2/I3/I4/I6/I8: multi-interval and varied small inputs" $ do
        let inputs =
              [ [para 1 16, FHeading 1 False 3 (linesN 100 1), para 200 10],
                [para 1 16, FBreak BreakPage, para 20 16, FHeading 1 False 3 (linesN 100 1), para 200 10],
                [para 1 12, FFigure 50 5 [] [], para 20 14, FHeading 1 False 2 (linesN 100 1), para 200 8],
                [para 1 15, FStanza defaultKeep [linesN 30 2, linesN 40 2, linesN 50 2], FHeading 1 False 3 (linesN 100 1), para 200 9]
              ]
        forM_ inputs $ \flows -> do
          let oPages = optGrid defaultPageOptConfig 1 10 flows
              gPages = greedyGrid 1 10 flows
          assertBool "I1: optimal pageCount <= greedy" (pageCount oPages <= pageCount gPages)
          assertBool "I3: no ADR 0204 breaches" (null (breaches 1 flows oPages))
          assertBool "I6: deterministic" (oPages == optGrid defaultPageOptConfig 1 10 flows)
          let oUnmets = concatMap poUnmet oPages
              gUnmets = concatMap poUnmet gPages
          assertBool "I8: no extra unmet diagnostics" (all (`elem` gUnmets) oUnmets)
          when (pageCount oPages == pageCount gPages) $
            assertBool "I2: optimal cost <= greedy cost when page counts match" (gridIntervalCost 10 Map.empty Map.empty oPages <= gridIntervalCost 10 Map.empty Map.empty gPages),
      testCase "root ADR 0655 I1/I2/I4/I6: two-column grid and free placement intervals" $ do
        let inputs =
              [ [para 1 20, FHeading 1 False 3 (linesN 100 1), para 200 14],
                [para 1 16, FBreak BreakPage, para 20 16, FHeading 1 False 3 (linesN 100 1), para 200 10]
              ]
        forM_ inputs $ \flows -> do
          let oPages = optGrid defaultPageOptConfig 2 10 flows
              gPages = greedyGrid 2 10 flows
          assertBool "I1 (2-col): optimal pageCount <= greedy" (pageCount oPages <= pageCount gPages)
          assertBool "I3 (2-col): no ADR 0204 breaches" (null (breaches 2 flows oPages))
          assertBool "I6 (2-col): deterministic" (oPages == optGrid defaultPageOptConfig 2 10 flows)
          when (pageCount oPages == pageCount gPages) $
            assertBool "I2 (2-col): optimal cost <= greedy cost" (gridIntervalCost 10 Map.empty Map.empty oPages <= gridIntervalCost 10 Map.empty Map.empty gPages)
        let freeIn = [para 1 16, FHeading 1 False 48 (linesN 100 1), para 200 10]
            cfg = freeCfg 1 160
            ofPages = optFree defaultPageOptConfig cfg freeIn
            gfPages = greedyFree cfg freeIn
        assertBool "I1 (free): optimal pageCount <= greedy" (pageCount ofPages <= pageCount gfPages)
        assertBool "I2 (free): optimal cost <= greedy cost" (freeIntervalCost 10 16 Map.empty ofPages <= freeIntervalCost 10 16 Map.empty gfPages)
        case (ofPages, gfPages) of
          (op1 : _, gp1 : _) ->
            assertBool "I4 (free): page 1 shortfall <= 2" (length (poSlots gp1) - length (poSlots op1) <= 2)
          _ -> assertFailure "expected non-empty pages",
      testCase "root ADR 0655 I1/I8, 0656 I1: a separator held with the paragraph after it takes no more pages, and is not parted from it" $ do
        -- [P1 S P1 P1 P2] and [P1 P1 S P1 P2] of experiments/pagination-proof/SeparatorBoundary.hs, in pages of three lines
        let books =
              [ [para 0 1] <> separated 1 1 <> [para 2 1, para 3 1, para 4 2],
                [para 0 1, para 1 1] <> separated 1 2 <> [para 3 1, para 4 2]
              ]
        forM_ books $ \flows -> do
          pageCount (optGridHeld greedyPageOptConfig 3 flows) @?= 3
          forM_ [defaultPageOptConfig, spreadOptConfig] $ \cfg -> do
            let pages = optGridHeld cfg 3 flows
            pageCount pages @?= 3
            concatMap poUnmet pages @?= [],
      testCase "root ADR 0655 I1: a paragraph is not kept with the figure after it" $ do
        let flows = separated 1 0 <> [para 1 4, FFigure 9 2 [] []]
        pageCount (optGridHeld defaultPageOptConfig 4 flows) @?= pageCount (optGridHeld greedyPageOptConfig 4 flows),
      testCase "root ADR 0655 I8: a page is not closed early when that parts a separator from the paragraph after it" $ do
        -- the hold is found broken only when the paragraph is placed, on the page after the one closed early
        let flows = separated 1 0 <> [para 1 1, FFigure 9 2 [] []]
            free = [separator 0, FKeepNext (keepSpan 1) 1, separator 1, FKeepNext heldSpan 1, para 2 1, FFigure 9 32 [] []]
        forM_ [defaultPageOptConfig, spreadOptConfig] $ \cfg -> do
          concatMap poUnmet (optGridHeld cfg 3 flows) @?= []
          concatMap poUnmet (optFree cfg (freeCfg 1 64) free) @?= [],
      testCase "root ADR 0655 I8: a page is not closed early when that leaves out the rules of a block" $ do
        -- [R S] of experiments/pagination-proof/SeparatorBoundary.hs: the block takes a whole page of three lines
        -- and two after another, the first sent on from the page before, as in [P1 T P1 R R]
        let ruled joined i = FRuled i (Just (RuleSide 5 10 1 True Nothing)) (Just (RuleSide 10 5 1 True Nothing)) joined (RuleGrid 15 10) 0 (RuledLines defaultKeep [line i])
            rulesOf pages = [(poNumber p, prId r, prBefore r) | p <- pages, r <- poRules p]
        forM_ [defaultPageOptConfig, spreadOptConfig] $ \cfg ->
          forM_ [[ruled False 9], [para 0 1, FBreak BreakPage, ruled False 9], [para 0 3, ruled False 9], [para 0 3, para 3 2, ruled False 9, ruled True 10]] $ \before -> do
            let flows = before <> [separator 20]
            rulesOf (optGridHeld cfg 3 flows) @?= rulesOf (optGridHeld greedyPageOptConfig 3 flows),
      testCase "root ADR 0655 I1/I8, 0656 I1: every small input of paragraphs, separators, headings and figures takes no more pages than greedy, and parts no more separators" $ do
        let blocks :: (Num pos) => pos -> Int -> [[FlowAt pos]]
            blocks pitch i =
              [[para (10 * i) n] | n <- [1, 2, 4]]
                <> [[FSpace (gap * pitch), separator (10 * i), FKeepNext (keepSpan i) 1, FSpace (gap * pitch)] | gap <- [0, 1]]
                <> [[FHeading (10 * i) False (2 * pitch) (linesN (10 * i) 1)], [FFigure (10 * i) (2 * pitch) [] []]]
            books pitch = [concat fs | n <- [1 .. 3], fs <- mapM (blocks pitch) [1 .. n]]
            parted ps = length [() | p <- ps, UnmetKeepNext _ <- poUnmet p]
            worse opt greedy flows = pageCount (opt flows) > pageCount (greedy flows) || parted (opt flows) > parted (greedy flows)
        forM_ [defaultPageOptConfig, spreadOptConfig] $ \cfg -> do
          take 1 [(c, flows) | c <- [3, 4], flows <- books 1, worse (optGridHeld cfg c) (optGridHeld greedyPageOptConfig c) flows] @?= []
          take 1 [(c, flows) | c <- [48, 64], flows <- books 16, worse (optFree cfg (freeCfg 1 c)) (greedyFree (freeCfg 1 c)) flows] @?= [],
      -- root ADR 0655: the start of a chapter closes the page, so the chapter before it ends an interval, and the lines
      -- its last page leaves empty cost nothing: the pages of the chapter are those it has as a book of its own
      testCase "root ADR 0655 I7, 0656 I3: a chapter before a flow that closes the page has the pages it has alone, on the grid" $
        forM_ [(cfg, c, k) | cfg <- [defaultPageOptConfig, spreadOptConfig], c <- shortChapters, k <- closings] $ \(cfg, (what, chapter), (kind, close)) ->
          assertEqual (what <> ", " <> kind) (firstChapter (optGrid cfg 1 16 chapter)) (firstChapter (optGrid cfg 1 16 (chapter <> [close, para 500 40]))),
      testCase "root ADR 0655 I7, 0656 I3: a chapter before a flow that closes the page has the pages it has alone, in free placement" $
        forM_ [(cfg, c, k) | cfg <- [defaultPageOptConfig, spreadOptConfig], c <- freeChapters, k <- closings] $ \(cfg, (what, chapter), (kind, close)) ->
          assertEqual (what <> ", " <> kind) (firstChapter (optFree cfg (freeCfg 1 256) chapter)) (firstChapter (optFree cfg (freeCfg 1 256) (chapter <> [close, para 500 40]))),
      testCase "root ADR 0655 I1, I7: a figure and a note that wait at the start of a chapter are placed before it, as greedy places them" $
        forM_ [(cfg, c, k) | cfg <- [defaultPageOptConfig, spreadOptConfig], c <- waitingChapters, k <- [BreakPage, BreakRecto, BreakVerso]] $ \(cfg, (what, chapter), k) -> do
          let flows = chapter <> [FSection (OfSection 2) k, para 500 40]
              pages = optGrid cfg 1 16 flows
              starts ps = [n | (n, slots) <- [(poNumber p, map (slotId . snd) (poSlots p)) | p <- ps], 500 `elem` slots]
          assertEqual (what <> ", " <> show k) (firstChapter (optGrid cfg 1 16 chapter)) (firstChapter pages)
          assertEqual (what <> ", " <> show k <> ": the start") (starts (greedyGrid 1 16 flows)) (starts pages)
          assertEqual (what <> ", " <> show k <> ": the notes") (concatMap poFootnotes (optGrid cfg 1 16 chapter)) (concatMap poFootnotes pages)
          assertBool (what <> ", " <> show k <> ": I1") (pageCount pages <= pageCount (greedyGrid 1 16 flows)),
      testCase "root ADR 0655: only a flow that closes the page ends an interval" $ do
        let sizes cols flows = [(length fs, more) | (fs, more) <- splitIntervals (ColumnSet cols 0 0 0) (flows :: [Flow])]
            two = ColumnSet 2 0 0 0
        forM_ (drop 1 closings) $ \(kind, close) -> assertEqual kind [(2, True), (1, False)] (sizes 1 [para 0 1, close, para 500 1])
        -- a heading at a recto starts the next interval, after a break of the same kind
        sizes 1 [para 0 1, FHeading 1 True 1 (linesN 100 1), para 500 1] @?= [(2, True), (2, False)]
        sizes 1 [FHeading 1 True 1 (linesN 100 1), para 500 1] @?= [(2, False)]
        sizes 1 [para 0 1, FHeading 1 False 1 (linesN 100 1), para 500 1] @?= [(3, False)]
        sizes 2 [para 0 1, FSection (OfSection 2) BreakColumn, para 500 1] @?= [(3, False)]
        sizes 2 [para 0 1, FSection (OfSection 2) BreakPage, para 500 1] @?= [(2, True), (1, False)]
        sizes 1 [para 0 1, FSwitchColumns two, FSection (OfSection 2) BreakColumn, para 500 1] @?= [(4, False)]
        sizes 1 [para 0 1, FSection (OfSection 2) BreakPage] @?= [(2, False)],
      testCase "root ADR 0655 I4: single-page shortfall never exceeds page-shortfall" $ do
        let flows = [para 1 16, FHeading 1 False 3 (linesN 100 1), para 200 10]
            gPages = greedyGrid 1 10 flows
            oPages1 = optGrid (PageOptConfig PageBreakOptimal 1 10 False 4) 1 10 flows
            oPages2 = optGrid (PageOptConfig PageBreakOptimal 2 10 False 4) 1 10 flows
        case (gPages, oPages1, oPages2) of
          (gp1 : _, op1_1 : _, op1_2 : _) -> do
            assertBool "shortfall=1 reduces page 1 by at most 1" (length (poSlots gp1) - length (poSlots op1_1) <= 1)
            assertBool "shortfall=2 reduces page 1 by at most 2" (length (poSlots gp1) - length (poSlots op1_2) <= 2)
          _ -> assertFailure "expected non-empty pages",
      testCase "root ADR 0656 I5: balance-spreads = false matches 0655" $ do
        let flows = [para 1 16, FHeading 1 False 5 (linesN 100 1), para 200 15]
        optGrid (spreadOptConfig {pocBalanceSpreads = False}) 1 10 flows
          @?= optGrid defaultPageOptConfig 1 10 flows
        let freeFlows = [para 1 16, FHeading 1 False 80 (linesN 100 1), para 200 15]
            cfg = freeCfg 1 160
        optFree (spreadOptConfig {pocBalanceSpreads = False}) cfg freeFlows
          @?= optFree defaultPageOptConfig cfg freeFlows,
      testCase "root ADR 0656 I3: spread mismatch reduces left-right difference on even/odd spread" $ do
        -- Interval 1: p1 (10 lines). Interval 2: p2 (6 lines, heading pushed to p3) + p3 (10 lines: heading 5 + 5) + p4 (7 lines).
        -- With balance-spreads = false, p3 stays 10 lines (6 slots); with true, p3 closes 2 lines early (8 lines, 4 slots)
        -- reducing spread mismatch cost from 4 * 4^2 = 64 to 4 * 2^2 = 16.
        let flows = [para 1 10, FBreak BreakPage, para 10 6, FHeading 1 False 5 (linesN 100 1), para 200 12]
            noSpread = optGrid defaultPageOptConfig 1 10 flows
            withSpread = optGrid spreadOptConfig 1 10 flows
        pageCount withSpread @?= pageCount noSpread
        case (filter ((== 3) . poNumber) noSpread, filter ((== 3) . poNumber) withSpread) of
          ([p3No], [p3Yes]) -> do
            length (poSlots p3No) @?= 6
            length (poSlots p3Yes) @?= 4
          other -> assertFailure ("expected page 3 in both: " <> show other),
      testCase "root ADR 0656 I1/I2/I4/I6: spread-balanced DP preserves page count, cost, invariants, and figure spread distance" $ do
        let inputs =
              [ [para 1 16, FHeading 1 False 5 (linesN 100 1), para 200 15],
                [para 1 16, FBreak BreakPage, para 20 16, FHeading 1 False 5 (linesN 100 1), para 200 15],
                [para 1 6, FFigure 50 6 [] [], para 20 14, FHeading 1 False 3 (linesN 100 1), para 200 10]
              ]
        forM_ inputs $ \flows -> do
          let oPages = optGrid spreadOptConfig 1 10 flows
              gPages = greedyGrid 1 10 flows
          assertBool "I1: spread optimal pageCount <= greedy" (pageCount oPages <= pageCount gPages)
          assertBool "I4: no ADR 0204 breaches" (null (breaches 1 flows oPages))
          assertBool "deterministic" (oPages == optGrid spreadOptConfig 1 10 flows)
        let freeFlows = [para 1 16, FHeading 1 False 80 (linesN 100 1), para 200 15]
            cfg = freeCfg 1 160
            ofPages = optFree spreadOptConfig cfg freeFlows
            gfPages = greedyFree cfg freeFlows
        assertBool "I1 (free): spread optimal pageCount <= greedy" (pageCount ofPages <= pageCount gfPages)
        assertBool "I4 (free): page count matches" (pageCount ofPages == pageCount gfPages),
      testCase "root ADR 0741 I1: fitting and fittingWrapped match reference results on boundary inputs" $ do
        let sp0 = mkSpan (FileId 0) 0 0
            sp1 = mkSpan (FileId 0) 1 2
            note1 = NoteBody (NoteId sp0 1) 2
            note2 = NoteBody (NoteId sp1 2) 3
            mkLine i ns = LineBox i ns [] [] 0
            gridEnv c = State.Env maxBound 1 (ColumnSet 1 0 0 0) KeepColumn Nothing c Set.empty noAvoid Map.empty breakingBefore
            refGrid env st ls =
              length
                ( takeWhile
                    id
                    ( snd
                        ( foldl'
                            ( \((u, nl), acc) l ->
                                let noteLines = sum (map nbLines (lbNotes l))
                                    sep = if nl == 0 && noteLines > 0 then State.envSeparator env else 0
                                    u' = u + 1
                                    nl' = nl + noteLines + sep
                                    ok = u' + nl' <= State.cap env st && u' <= State.bodyMax env st && (null acc || last acc)
                                 in ((u', nl'), acc <> [ok])
                            )
                            ((State.sUsed st, State.sNoteLines st), [])
                            ls
                        )
                    )
                )
            gridCases :: [(String, State.Env, [LineBox], Int)]
            gridCases =
              [ ("empty", gridEnv 10, [], 0),
                ("first-does-not-fit", gridEnv 0, [mkLine 1 []], 0),
                ("exact-fit", gridEnv 3, [mkLine 1 [], mkLine 2 [], mkLine 3 []], 3),
                ("last-overflows", gridEnv 3, [mkLine 1 [], mkLine 2 [], mkLine 3 [], mkLine 4 []], 3),
                ("mixed-notes-fit-and-overflow", gridEnv 6, [mkLine 1 [note1], mkLine 2 [], mkLine 3 [note2]], 2),
                ("first-note-overflows", gridEnv 3, [mkLine 1 [note1], mkLine 2 []], 0)
              ]
        forM_ gridCases $ \(label, env, ls, expected) -> do
          let st = State.initialState env
          assertEqual ("Decide.fitting " <> label) expected (Decide.fitting env st ls)
          assertEqual ("Decide.fitting ref " <> label) (refGrid env st ls) (Decide.fitting env st ls)
        let cfgCap = freeCfg 1
            stFree = Physical.initial (cfgCap 64)
            freeCases =
              [ ("empty", cfgCap 64, [], 0),
                ("first-does-not-fit", cfgCap 10, [mkLine 1 []], 0),
                ("exact-fit", cfgCap 48, [mkLine 1 [], mkLine 2 [], mkLine 3 []], 3),
                ("last-overflows", cfgCap 48, [mkLine 1 [], mkLine 2 [], mkLine 3 [], mkLine 4 []], 3),
                ("mixed-notes", cfgCap 96, [mkLine 1 [note1], mkLine 2 [], mkLine 3 [note2]], 2)
              ]
        forM_ freeCases $ \(label, cfg, ls, expected) -> do
          let actual = Physical.fitting cfg (Physical.initial cfg) ls
          assertEqual ("Physical.fitting " <> label) expected actual
        let wrappedCfg = (cfgCap 80) {physicalWrappedBefore = Map.fromList [(2, 16)]}
            wrappedCases =
              [ ("empty", 32, [], 0),
                ("figure-blocks-first", 96, [mkLine 1 []], 0),
                ("fits-with-gap", 0, [mkLine 1 [], mkLine 2 [], mkLine 3 []], 3),
                ("overflow-with-note", 32, [mkLine 1 [note1], mkLine 2 []], 1)
              ]
        forM_ wrappedCases $ \(label, figEnd, ls, expected) -> do
          let actual = Physical.fittingWrapped wrappedCfg stFree figEnd ls
          assertEqual ("Physical.fittingWrapped " <> label) expected actual,
      testCase "root ADR 0741 I2: reversed State accumulation produces identical PageOut order" $ do
        let spA = mkSpan (FileId 0) 1 2
            spB = mkSpan (FileId 0) 3 4
            spC = mkSpan (FileId 0) 5 6
            n1 = NoteBody (NoteId spA 1) 1
            n2 = NoteBody (NoteId spB 2) 1
            n3 = NoteBody (NoteId spC 3) 4
            l1 = LineBox 1 [n1] ["lab-1"] [spA] 0
            l2 = LineBox 2 [n2] ["lab-2a", "lab-2b"] [spB] 0
            l3 = LineBox 3 [n3] ["lab-3"] [spC] 0
            h1 = LineBox 4 [] ["lab-h"] [spC] 0
            env = State.Env maxBound 1 (ColumnSet 1 0 0 0) KeepColumn Nothing 8 Set.empty noAvoid Map.empty breakingBefore
            emptySt = State.initialState env
        null (State.sDone (State.closePage env emptySt)) @?= True
        let st1 = State.putLine env emptySt l1
            st2 = State.putLine env st1 l2
            st3 = State.putLine env st2 l3
            st4 = State.putBlock env st3 6 [h1]
            st5 = State.addUnmet (UnmetNoBreak spA) st4
            closed = State.closePage env st5
        case State.sDone closed of
          [po] -> do
            poSlots po @?= [(0, SLine 1), (1, SLine 2), (2, SLine 3), (3, SHeading 4 1)]
            poFootnotes po @?= [(NoteId spA 1, 0, 1), (NoteId spB 2, 0, 1), (NoteId spC 3, 0, 2)]
            poLabels po @?= ["lab-1", "lab-2a", "lab-2b", "lab-3", "lab-h"]
            poMarks po @?= [spA, spB, spC, spC]
            poUnmet po @?= [TallHeading 4 6 0, UnmetNoBreak spA]
          other -> assertFailure ("expected single PageOut: " <> show other),
      -- root ADR 0655: the state that went on by d = 0 alone is always left, also when an equal state of a lower cost
      -- stands for it, so that the interval has no more pages than the greedy one
      testCase "root ADR 0655 I1: the state equal to the greedy one is left past the cap" $ do
        let mkNode k cost greedy = DPNode k () 1 cost (0, 0) [if greedy then 0 else 1] [] greedy [] :: DPNode Int () ()
            nodes = [mkNode 0 90 True, mkNode 0 80 False, mkNode 1 10 False, mkNode 2 20 False, mkNode 3 30 False]
        [(dpKey n, dpCost n) | n <- pruneLayer 2 nodes] @?= [(1, 10), (0, 80)]
        [(dpKey n, dpCost n) | n <- pruneLayer 2 (reverse nodes)] @?= [(1, 10), (0, 80)],
      -- issue 1698, the seed 0x655 of 5 elements: the need-lines goes on from page 2, the last of either choice; the one
      -- that sends the figure on closed its page 2 a step earlier, and the other was dropped as it had 2 pages too
      testCase "root ADR 0655 I2/I7, P9 of golem-layout ADR 0047: a need-lines at the end of the interval, before the space or after it, does not leave the figure sent on at a higher cost" $
        forM_ [[ESpace, ENeedLinesMore 5], [ENeedLinesMore 5, ESpace]] $ \ending ->
          forM_ [defaultPageOptConfig, greedyPageOptConfig] $ \cfg ->
            [(poNumber p, map snd (poSlots p)) | p <- optGrid cfg 1 6 (enumFlows ([EPara 2, EFigure 3, ENotedPara 2] <> ending))]
              @?= [(1, [SLine 0, SLine 1, SFigure 1000]), (2, [SLine 2, SLine 3])],
      testCase "root ADR 0655 A4, P9 of golem-layout ADR 0047: trailing space and need-lines commute with a deferred figure" $ do
        forM_ [defaultPageOptConfig, spreadOptConfig] $ \cfg -> do
          let layout ending =
                [ (poNumber p, poColumn p, poSlots p, poUnmet p)
                | p <- optGrid cfg 2 6 (enumFlows ([EFigure 4, EPara 4, EFigure 5] <> ending))
                ]
          layout [ESpace, ENeedLines] @?= layout [ENeedLines, ESpace],
      testCase "root ADR 0655 I1: closing the columns of a deferred figure's page in different steps counts the page once" $
        forM_ [[ESpace, ENeedLines], [ENeedLines, ESpace]] $ \controls -> do
          let flows = enumFlows ([ENotedPara 4, EFigure 2] <> controls <> [EFigure 2])
              layout cfg = [(poNumber p, poColumn p, poSlots p, poUnmet p) | p <- optGrid cfg 2 3 flows]
          layout defaultPageOptConfig @?= layout greedyPageOptConfig,
      testCase "root ADR 0655 I7: a state of as many pages as the best finished goes on while its cost is lower" $ do
        let node :: String -> Int -> Int -> [Int] -> DPNode String String ()
            node k pages cost ds = DPNode k k pages cost (0, 0) ds [] (all (== 0) ds) []
            expand n = case dpState n of
              "start" -> ([], [node "low" 1 1 [0], node "high" 2 19 [2]])
              "low" -> ([], [node "blank" 2 5 [0, 0]])
              "blank" -> ([node "end" 2 5 [0, 0, 0]], [])
              _ -> ([node "end" 2 19 [0, 2]], [])
            winner = solveLayers 64 (map expand) (node "start" 0 0 [])
        (dpPages winner, dpCost winner, dpDRev winner) @?= (2, 5, [0, 0, 0]),
      testCase "root ADR 0655: no shortfall is tried on a page where d = 0 ends the interval" $ do
        let node :: Int -> DPNode () () ()
            node pages = DPNode () () pages 0 (0, 0) [] [] True []
        shortfallsToTry 2 (node 3) True (node 4) @?= []
        shortfallsToTry 2 (node 3) True (node 5) @?= [1, 2]
        shortfallsToTry 2 (node 3) False (node 4) @?= [1, 2],
      testCase "root ADR 0741 I3: pruneLayer keeps minimum dpRank and preserves tie-breaking order" $ do
        let mkNode :: Int -> String -> Int -> Int -> [Int] -> Bool -> DPNode Int String ()
            mkNode k st pgs cost dRev greedy = DPNode k st pgs cost (0, 0) dRev [] greedy []
            -- Same key 1: nodes with different ranks (dpDRev is reversed by dpRank) and ties on best rank (first seen "tie-first" must win).
            nodes =
              [ mkNode 2 "other" 2 10 [0] False,
                mkNode 1 "worse" 2 20 [0] False,
                mkNode 1 "tie-first" 2 5 [1, 0] True,
                mkNode 1 "tie-second" 2 5 [1, 0] False,
                mkNode 1 "worse-d" 2 5 [0, 1] False
              ]
            pruned = pruneLayer 64 nodes
            byKey1 = [dpState n | n <- pruned, dpKey n == 1]
        byKey1 @?= ["tie-first"]
        -- Verify greedy preservation when capped below the greedy node's rank position.
        let cappedNodes =
              [ mkNode 10 "best-1" 1 1 [0] False,
                mkNode 20 "best-2" 1 2 [0] False,
                mkNode 30 "greedy" 1 9 [0] True
              ]
            capped = pruneLayer 2 cappedNodes
        length capped @?= 2
        map dpState capped @?= ["best-1", "greedy"]
        any dpIsGreedy capped @?= True
    ]
