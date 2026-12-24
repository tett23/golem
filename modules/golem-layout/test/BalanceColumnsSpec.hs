{- | Balancing the heights of columns on a page where a multi-column flow
ends (root ADR 0654): invariants I1 to I4 on grid and free placement.
-}
module BalanceColumnsSpec (balanceColumnsTests) where

import Control.Monad (forM_)
import Data.List (groupBy)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp (..))
import Golem.Syntax (FileId (..), mkSpan)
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

notedLine :: Int -> NoteId -> Int -> LineBox
notedLine i nid nlines = LineBox i [NoteBody nid nlines] [] [] 0

balGrid :: Bool -> Int -> Int -> [Flow] -> [PageOut]
balGrid bal cols = balGridWith bal (ColumnSet cols 0 0 0)

balGridWith :: Bool -> ColumnSet -> Int -> [Flow] -> [PageOut]
balGridWith bal = paginateHardPrefixesBalanced bal breakingBefore Map.empty noAvoid Set.empty maxBound 1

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

balFree :: Bool -> PhysicalSettings -> [FlowAt Sp] -> [PageOutAt Sp]
balFree bal cfg flows = either (error . show) id (paginatePhysicalBalanced bal cfg flows)

slotGridHeight :: Map.Map Int Int -> Slotted -> Int
slotGridHeight _ (SLine _) = 1
slotGridHeight hs (SFigure i) = Map.findWithDefault 1 i hs
slotGridHeight hs (SWrapped i) = Map.findWithDefault 1 i hs
slotGridHeight _ (SPageFigure _) = 0
slotGridHeight hs (SHeading i _) = Map.findWithDefault 1 i hs
slotGridHeight _ (SCode _ _ g) = g

flowHeightsGrid :: [Flow] -> Map.Map Int Int
flowHeightsGrid = Map.fromList . concatMap go
  where
    go (FFigure i n _ _) = [(i, n)]
    go (FSplitFigure parts) = concatMap go parts
    go (FWrapped i n _ _ _) = [(i, n)]
    go (FHeading _ _ n (l : _)) = [(lbId l, n)]
    go _ = []

colBodyHeight :: Map.Map Int Int -> PageOut -> Int
colBodyHeight hs p = case poSlots p of
  [] -> 0
  ss -> maximum [pos + slotGridHeight hs s - csFirstLine (poColumnSet p) | (pos, s) <- ss]

flowHeightsFree :: [FlowAt Sp] -> Map.Map Int Sp
flowHeightsFree = Map.fromList . concatMap go
  where
    go (FFigure i n _ _) = [(i, n)]
    go (FSplitFigure parts) = concatMap go parts
    go (FWrapped i n _ _ _) = [(i, n)]
    go (FHeading _ _ n (l : _)) = [(lbId l, n)]
    go _ = []

slotFreeHeight :: Sp -> Map.Map Int Sp -> Slotted -> Sp
slotFreeHeight pitch _ (SLine _) = pitch
slotFreeHeight _ hs (SFigure i) = Map.findWithDefault 0 i hs
slotFreeHeight _ hs (SWrapped i) = Map.findWithDefault 0 i hs
slotFreeHeight _ _ (SPageFigure _) = 0
slotFreeHeight _ hs (SHeading i _) = Map.findWithDefault 0 i hs
slotFreeHeight pitch _ (SCode _ _ g) = fromIntegral g * pitch

colBodyExtent :: Sp -> Map.Map Int Sp -> PageOutAt Sp -> Sp
colBodyExtent pitch hs p = case poSlots p of
  [] -> 0
  ss -> maximum [pos + slotFreeHeight pitch hs s - csFirstLine (poColumnSet p) | (pos, s) <- ss]

groupPages :: (Eq pos) => [PageOutAt pos] -> [[PageOutAt pos]]
groupPages = groupBy (\a b -> poNumber a == poNumber b && csFirstLine (poColumnSet a) == csFirstLine (poColumnSet b))

elementsSig :: [PageOutAt pos] -> ([Slotted], [(NoteId, Int)], [Int])
elementsSig ps =
  ( concatMap (map snd . poSlots) ps,
    Map.toAscList $ Map.fromListWith (+) [(nid, len) | p <- ps, (nid, _, len) <- poFootnotes p],
    Map.keys (Map.fromList [(tsTable t, ()) | p <- ps, t <- poTables p])
  )

colLineCounts :: [PageOut] -> [(Int, Int, Int)]
colLineCounts ps = [(poNumber p, poColumn p, length (poSlots p)) | p <- ps]

balanceColumnsTests :: TestTree
balanceColumnsTests =
  testGroup
    "balance columns before page breaks (root ADR 0654)"
    [ testGroup "grid placement" gridTests,
      testGroup "free placement" freeTests,
      testGroup "exhaustive small inputs" exhaustiveTests
    ]

gridTests :: [TestTree]
gridTests =
  [ testCase "root ADR 0654 I1, I2: 2 columns, last page 10 lines -> 5 and 5" $ do
      let flows = [para 0 10]
          ps = balGrid True 2 10 flows
          unbal = balGrid False 2 10 flows
      colLineCounts ps @?= [(1, 0, 5), (1, 1, 5)]
      elementsSig ps @?= elementsSig unbal,
    testCase "root ADR 0654 I1, I2: 2 columns, last page 11 lines -> 6 and 5" $ do
      let flows = [para 0 11]
          ps = balGrid True 2 14 flows
          unbal = balGrid False 2 14 flows
      colLineCounts ps @?= [(1, 0, 6), (1, 1, 5)]
      elementsSig ps @?= elementsSig unbal,
    testCase "root ADR 0654 I2: 2 columns, last page 1 line -> 1 and 0" $ do
      let flows = [para 0 1]
          ps = balGrid True 2 10 flows
      colLineCounts ps @?= [(1, 0, 1)],
    testCase "root ADR 0654 I2: 2 columns, 3-line paragraph with Keep 2 2 -> 3 and 0" $ do
      let flows = [para 0 3]
          ps = balGrid True 2 10 flows
      colLineCounts ps @?= [(1, 0, 3)],
    testCase "root ADR 0654 I2: 2 columns, last page both columns full -> unchanged" $ do
      let flows = [para 0 10, para 100 10]
          ps = balGrid True 2 10 flows
          unbal = balGrid False 2 10 flows
      ps @?= unbal,
    testCase "root ADR 0654 I1, I2: page before recto break -> balanced" $ do
      let flows = [para 0 8, FBreak BreakRecto, para 100 4]
          ps = balGrid True 2 10 flows
          unbal = balGrid False 2 10 flows
          p1 = filter ((== 1) . poNumber) ps
          u1 = filter ((== 1) . poNumber) unbal
      colLineCounts p1 @?= [(1, 0, 4), (1, 1, 4)]
      elementsSig p1 @?= elementsSig u1,
    testCase "root ADR 0654 I1, I2: page before forced page break -> balanced" $ do
      let flows = [para 0 6, FBreak BreakPage, para 100 4]
          ps = balGrid True 2 10 flows
          p1 = filter ((== 1) . poNumber) ps
      colLineCounts p1 @?= [(1, 0, 3), (1, 1, 3)],
    testCase "root ADR 0654 I3: column before column break -> unchanged" $ do
      let flows = [para 0 4, FBreak BreakColumn, para 100 10, para 200 10]
          ps = balGrid True 2 10 flows
          unbal = balGrid False 2 10 flows
      filter ((== 1) . poNumber) ps @?= filter ((== 1) . poNumber) unbal,
    testCase "root ADR 0654 I3: intermediate page -> unchanged" $ do
      let flows = [para 0 24]
          ps = balGrid True 2 10 flows
          unbal = balGrid False 2 10 flows
      filter ((== 1) . poNumber) ps @?= filter ((== 1) . poNumber) unbal
      colLineCounts (filter ((== 2) . poNumber) ps) @?= [(2, 0, 2), (2, 1, 2)],
    testCase "root ADR 0654 I3: balance-columns = false -> unchanged" $ do
      let flows = [para 0 10]
          ps = balGrid False 2 10 flows
      colLineCounts ps @?= [(1, 0, 10)],
    testCase "root ADR 0654 I4: 1-column book body -> unchanged" $ do
      let flows = [para 0 6]
          ps = balGrid True 1 10 flows
          unbal = balGrid False 1 10 flows
      ps @?= unbal,
    testCase "root ADR 0654 I1, I2: 1-column book with 2-column index last page -> balanced" $ do
      let flows = [para 0 4, FSwitchColumns (ColumnSet 2 0 0 0), para 100 6]
          ps = balGrid True 1 10 flows
          unbal = balGrid False 1 10 flows
          idxCols = filter ((== 2) . csColumns . poColumnSet) ps
          idxUnbal = filter ((== 2) . csColumns . poColumnSet) unbal
      colLineCounts idxCols @?= [(1, 0, 3), (1, 1, 3)]
      elementsSig idxCols @?= elementsSig idxUnbal,
    testCase "root ADR 0654 I2: footnotes stay at bottom of column, h applies to body only" $ do
      let nid = NoteId (mkSpan (FileId 0) 0 1) 0
          l0 = notedLine 0 nid 2
          flows = [FParagraph (Keep 1 1 False) (l0 : linesN 1 7)]
          ps = balGrid True 2 10 flows
          unbal = balGrid False 2 10 flows
      colLineCounts ps @?= [(1, 0, 4), (1, 1, 4)]
      elementsSig ps @?= elementsSig unbal
      map poFootnotes ps @?= [[(nid, 0, 2)], []],
    testCase "root ADR 0654 I1, A4 (P3, P4): a height that would make a blank line wait past the page is not used" $ do
      let flows = blankBetweenFigures
          ps = balGrid True 2 3 flows
          unbal = balGrid False 2 3 flows
      droppedOn unbal @?= [(1, 1)]
      ps @?= unbal
      breaches 1 flows ps @?= [],
    testCase "root ADR 0654 I2, A4 (P9): the controls after the last block do not keep the columns from being balanced" $ do
      let at i = mkSpan (FileId 1) i (i + 1)
          heights flows = [n | (_, _, n) <- colLineCounts (balGrid True 2 5 ([para 0 3, para 3 4] <> flows))]
      heights [] @?= [3, 4]
      heights [FNeedLines (at 0) 2, FSpace 1, FNeedLines (at 1) 4] @?= [3, 4]
      heights [FNeedLines (at 0) 2, FNeedLines (at 1) 4, FSpace 1] @?= [3, 4],
    testCase "root ADR 0654 I2: a need-lines asks for the lines left in the column, not up to h" $ do
      let flows = needLinesBeforeFigure 1
      map (map snd . poSlots) (balGrid True 2 4 flows) @?= [[SLine 0, SFigure 1000], [SLine 1]],
    testCase "root ADR 0654 A4 (P5): a figure that a need-lines met by the column leaves in place does not make the figure after it wait" $ do
      let flows = [para 0 1, FNeedLines (mkSpan (FileId 1) 0 1) 3, FFigure 1000 1 [] [], FBlank (mkSpan (FileId 1) 1 2) 1, FFigure 1001 1 [] []]
          ps = balGrid True 2 4 flows
      ps @?= balGrid False 2 4 flows
      breaches 1 flows ps @?= []
  ]

-- | A line, a need-lines of 3 lines, a figure and a line: with 4 lines in the column the need-lines is met after the first line.
needLinesBeforeFigure :: pos -> [FlowAt pos]
needLinesBeforeFigure h = [para 0 1, FNeedLines (mkSpan (FileId 1) 0 1) 3, FFigure 1000 h [] [], para 1 1]

{- | A blank line between two figures before a recto: with the first figure
in its column, the blank line is dropped at the top of the second one; with
the first figure sent on, it waits for the heading of the recto.
-}
blankBetweenFigures :: [Flow]
blankBetweenFigures =
  [ para 0 2,
    FFigure 1000 1 [] [],
    FBlank (mkSpan (FileId 1) 0 1) 1,
    FFigure 1001 1 [] [],
    FHeading 1 True 1 [line 2]
  ]

-- | The page and the column of each blank line recorded as dropped.
droppedOn :: [PageOut] -> [(Int, Int)]
droppedOn ps = [(poNumber p, poColumn p) | p <- ps, DroppedBlank _ <- poUnmet p]

freeTests :: [TestTree]
freeTests =
  [ testCase "root ADR 0654 I1, I2 (free): 2 columns, last page 10 lines -> 5 and 5" $ do
      let cfg = freeCfg 2 160
          flows = [para 0 10]
          ps = balFree True cfg flows
          unbal = balFree False cfg flows
      [(poNumber p, poColumn p, length (poSlots p)) | p <- ps] @?= [(1, 0, 5), (1, 1, 5)]
      elementsSig ps @?= elementsSig unbal,
    testCase "root ADR 0654 I1, I2 (free): 2 columns, last page 11 lines -> 6 and 5" $ do
      let cfg = freeCfg 2 224
          flows = [para 0 11]
          ps = balFree True cfg flows
          unbal = balFree False cfg flows
      [(poNumber p, poColumn p, length (poSlots p)) | p <- ps] @?= [(1, 0, 6), (1, 1, 5)]
      elementsSig ps @?= elementsSig unbal,
    testCase "root ADR 0654 I2 (free): 3-line paragraph with Keep 2 2 -> 3 and 0" $ do
      let cfg = freeCfg 2 160
          flows = [para 0 3]
          ps = balFree True cfg flows
      [(poNumber p, poColumn p, length (poSlots p)) | p <- ps] @?= [(1, 0, 3)],
    testCase "root ADR 0654 I1, I2 (free): page before recto break -> balanced" $ do
      let cfg = freeCfg 2 160
          flows = [para 0 8, FBreak BreakRecto, para 100 4]
          ps = balFree True cfg flows
          p1 = filter ((== 1) . poNumber) ps
      [(poNumber p, poColumn p, length (poSlots p)) | p <- p1] @?= [(1, 0, 4), (1, 1, 4)],
    testCase "root ADR 0654 I2 (free): a need-lines asks for the lines left in the column, not up to h" $ do
      let flows = needLinesBeforeFigure 16
      map (map snd . poSlots) (balFree True (freeCfg 2 64) flows) @?= [[SLine 0, SFigure 1000], [SLine 1]],
    testCase "root ADR 0654 I3 (free): balance-columns = false -> unchanged" $ do
      let cfg = freeCfg 2 160
          flows = [para 0 10]
          ps = balFree False cfg flows
      [(poNumber p, poColumn p, length (poSlots p)) | p <- ps] @?= [(1, 0, 10)],
    testCase "root ADR 0654 I1, I2 (free): 1-column book with 2-column index last page -> balanced" $ do
      let cfg = freeCfg 1 160
          flows = [para 0 4, FSwitchColumns (ColumnSet 2 0 0 0), para 100 6]
          ps = balFree True cfg flows
          idxCols = filter ((== 2) . csColumns . poColumnSet) ps
      [(poNumber p, poColumn p, length (poSlots p)) | p <- idxCols] @?= [(1, 0, 3), (1, 1, 3)]
  ]

exhaustiveTests :: [TestTree]
exhaustiveTests =
  [ testCase "root ADR 0654 I1, I2, A4: 2-column and 3-column small inputs preserve 0204 invariants and balance" $ do
      let smallElems base =
            [ para base 1,
              para base 3,
              para base 5,
              FHeading 2 False 2 [line base],
              FBreak BreakPage
            ]
          inputs =
            [ [e1, e2, e3]
            | e1 <- smallElems 0,
              e2 <- smallElems 100,
              e3 <- smallElems 200
            ]
      forM_ [2, 3] $ \cols ->
        forM_ inputs $ \flows -> do
          let unbal = balGrid False cols 6 flows
              bal = balGrid True cols 6 flows
          breaches 1 flows bal @?= []
          breaches 1 flows unbal @?= []
          let gsBal = groupPages bal
              gsUnbal = groupPages unbal
          length gsBal @?= length gsUnbal
          forM_ (zip gsBal gsUnbal) $ \(gb, gu) -> do
            elementsSig gb @?= elementsSig gu
            let hs = flowHeightsGrid flows
                maxB = maximum (0 : map (colBodyHeight hs) gb)
                maxU = maximum (0 : map (colBodyHeight hs) gu)
            assertBool ("balanced height <= unbalanced: " <> show (maxB, maxU)) (maxB <= maxU),
    testCase "root ADR 0654 I1, I2 (free): 2-column and 3-column small inputs balance" $ do
      let smallElems base =
            [ para base 1,
              para base 3,
              para base 5,
              FHeading 2 False 32 [line base],
              FBreak BreakPage
            ]
          inputs =
            [ [e1, e2, e3]
            | e1 <- smallElems 0,
              e2 <- smallElems 100,
              e3 <- smallElems 200
            ]
      forM_ [2, 3] $ \cols ->
        forM_ inputs $ \flows -> do
          let cfg = freeCfg cols 96
              unbal = balFree False cfg flows
              bal = balFree True cfg flows
              gsBal = groupPages bal
              gsUnbal = groupPages unbal
          length gsBal @?= length gsUnbal
          forM_ (zip gsBal gsUnbal) $ \(gb, gu) -> do
            elementsSig gb @?= elementsSig gu
            let hs = flowHeightsFree flows
                maxB = maximum (0 : map (colBodyExtent 16 hs) gb)
                maxU = maximum (0 : map (colBodyExtent 16 hs) gu)
            assertBool ("free balanced extent <= unbalanced: " <> show (maxB, maxU)) (maxB <= maxU)
  ]
