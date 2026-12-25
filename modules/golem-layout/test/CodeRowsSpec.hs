{- | The rows of code on each side of a break of a code block (root ADR 0811):
invariants I1 to I8 on every small input, on the grid and in free placement.
-}
module CodeRowsSpec (codeRowsTests) where

import Control.Monad (forM_, unless, when)
import Data.Either (isRight)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Golem.Layout.Code (CodeGeometry (..), codeSpan)
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp (..))
import Golem.Project.Style.Types (PageBreakingMode (..))
import PaginateFixtures (breakingBefore, noAvoid, paginate, paginateAvoiding)
import Test.Tasty
import Test.Tasty.HUnit

-- | A code block in a column of @cCapacity@ grid lines, after @cUsed@ lines of a paragraph.
data Case = Case
  { cCapacity :: Int,
    cUsed :: Int,
    -- | the rows of code, without the one of the file name
    cRows :: Int,
    cPadded :: Bool,
    cCaption :: Bool,
    cNamed :: Bool,
    cContinued :: Bool,
    cHeading :: Bool
  }
  deriving stock (Show)

-- | Nothing but the rows, in a column of 10 grid lines of which @left@ are left.
plain :: Int -> Int -> Case
plain rows left = Case 10 (10 - left) rows False False False False False

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

geometryOf :: Case -> CodeGeometry
geometryOf c = CodeGeometry 10 10 10 10 (if cPadded c then 3 else 0)

-- | The row of the file name.
named :: Case -> Int
named c = fromEnum (cNamed c)

-- | The rows of the block, those of the file name too.
rowsOf :: Case -> Int
rowsOf c = named c + cRows c

-- | The keep that golem-typeset gives the block.
keepOf :: Case -> Keep
keepOf c = Keep (named c + 2) 2 False

-- | The keep that breaks a block as before root ADR 0811.
keepBefore :: Keep
keepBefore = Keep 1 1 False

-- | The flows, a grid line @unit@ long: the rows of the block from id 100.
flowsOf :: (Num pos) => pos -> Keep -> Case -> [FlowAt pos]
flowsOf unit kp c =
  [FParagraph (Keep 1 1 False) (map line [0 .. cUsed c - 1]) | cUsed c > 0]
    <> [FHeading 1 False unit [line 50] | cHeading c]
    <> [FCode (geometryOf c) (if cCaption c then unit else 0) (named c + 1) kp (cContinued c) (map line [100 .. 100 + rowsOf c - 1])]

onGrid :: Keep -> Case -> [PageOut]
onGrid kp c = paginate 1 (cCapacity c) (flowsOf 1 kp c)

settings :: Int -> PhysicalSettings
settings capacity =
  PhysicalSettings
    10
    10
    size
    size
    10
    (ColumnSet 1 0 0 0)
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
  where
    size = Sp (fromIntegral capacity * 10)

freely :: Keep -> Case -> Either PhysicalFailure [PageOutAt Sp]
freely kp c = paginatePhysical (settings (cCapacity c)) (flowsOf 10 kp c)

-- | The parts of the block: the page, the first row and the rows of code.
partsOf :: Case -> [PageOutAt pos] -> [(Int, Int, Int)]
partsOf c pages = [(poNumber p, i, if i == 100 then k - named c else k) | p <- pages, (_, SCode i k _) <- poSlots p]

codeRows :: Case -> [PageOutAt pos] -> [Int]
codeRows c pages = [k | (_, _, k) <- partsOf c pages]

-- | The notices of G07113 of the block.
shortParts :: [PageOutAt pos] -> [Int]
shortParts pages = [i | p <- pages, ShortCodePart i <- poUnmet p]

-- | The grid lines of a part of @k@ rows, those of the file name too, with the caption of a first part.
linesOf :: Case -> Bool -> Int -> Int
linesOf c isFirst k = (if isFirst && cCaption c then 1 else 0) + codeSpan (geometryOf c) (k + (if cContinued c && k < rowsOf c then 1 else 0))

-- | The fewest rows of the first part, those of the file name too: the whole of three rows of code or fewer.
firstRows :: Case -> Int
firstRows c = if cRows c <= 3 then rowsOf c else named c + 2

-- | Whether an empty column holds what root ADR 0811 I4 asks for.
roomy :: Case -> Bool
roomy c = cRows c >= 4 && linesOf c True (firstRows c) <= cCapacity c && linesOf c False 3 <= cCapacity c

cases :: [Case]
cases =
  [ Case capacity used rows padded caption name continued heading
  | capacity <- [1 .. 8],
    used <- [0 .. capacity - 1],
    rows <- [0 .. 6],
    padded <- [False, True],
    caption <- [False, True],
    name <- [False, True],
    rows > 0 || not (caption || name),
    continued <- [False, True],
    heading <- [False, True]
  ]

-- | I1 to I4 and I8 on the pages of an input.
invariants :: String -> Case -> [PageOutAt pos] -> Assertion
invariants mode c pages = do
  let parts = partsOf c pages
      sizes = codeRows c pages
      what = mode <> " " <> show c <> " " <> show parts
      short = shortParts pages
      split = length parts > 1
      headingPage = [poNumber p | p <- pages, (_, SHeading 50 _) <- poSlots p]
  when (split && null short) $ assertBool ("I1 " <> what) (all (>= 2) sizes)
  when (cRows c <= 3 && null short) $ assertBool ("I2 " <> what) (not split)
  assertEqual ("I3 " <> what) [100 .. 100 + rowsOf c - 1] (concat [[i .. i + k - 1] | p <- pages, (_, SCode i k _) <- poSlots p])
  -- a column that holds only the heading is the case of I8
  when (roomy c && not (cHeading c)) $ assertEqual ("I4 " <> what) [] short
  when (cHeading c && cRows c > 0 && 1 + linesOf c True (firstRows c) <= cCapacity c) $
    assertEqual ("I8 " <> what) headingPage (take 1 [n | (n, _, _) <- parts])

codeRowsTests :: TestTree
codeRowsTests =
  testGroup
    "two rows of code on each side of a break (root ADR 0811)"
    [ testCase "root ADR 0811: the table of examples" $
        forM_ examples $ \(what, c, expected, notices) -> do
          let gridPages = onGrid (keepOf c) c
          assertEqual ("grid: " <> what) expected [(n, k) | (n, _, k) <- partsOf c gridPages]
          assertEqual ("grid notices: " <> what) notices (shortParts gridPages)
          case freely (keepOf c) c of
            Left failure -> assertFailure (what <> ": " <> show failure)
            Right pages -> do
              assertEqual ("free: " <> what) expected [(n, k) | (n, _, k) <- partsOf c pages]
              assertEqual ("free notices: " <> what) notices (shortParts pages),
      testCase "root ADR 0811 I1: with padding, the part before the break takes three grid lines" $
        [slot | p <- onGrid (Keep 2 2 False) (plain 4 4) {cPadded = True}, (_, slot@SCode {}) <- poSlots p] @?= [SCode 100 2 3, SCode 102 2 3],
      testCase "root ADR 0811 I1, I2, I3, I4, I8: every small input on the grid" $
        forM_ cases $
          \c -> invariants "grid" c (onGrid (keepOf c) c),
      testCase "root ADR 0811 I1, I2, I3, I4, I8: every small input in free placement" $
        forM_ cases $
          \c -> either (const (pure ())) (invariants "free" c) (freely (keepOf c) c),
      testCase "root ADR 0811 I5: a block whose parts had two rows of code is placed as before" $
        forM_ cases $ \c -> do
          let sameAsBefore :: (Eq pos, Show pos) => String -> [PageOutAt pos] -> [PageOutAt pos] -> Assertion
              sameAsBefore mode before after = do
                let sizes = codeRows c before
                when (length sizes <= 1 || (cRows c > 3 && all (>= 2) sizes)) $
                  assertEqual (mode <> " " <> show c) [(poNumber p, poSlots p) | p <- before] [(poNumber p, poSlots p) | p <- after]
          sameAsBefore "grid" (onGrid keepBefore c) (onGrid (keepOf c) c)
          case (freely keepBefore c, freely (keepOf c) c) of
            (Right before, Right after) -> sameAsBefore "free" before after
            _ -> pure (),
      testCase "root ADR 0811 I6: the grid and free placement break at the same rows" $
        forM_ cases $ \c -> case freely (keepOf c) c of
          Left _ -> pure ()
          Right pages -> assertEqual (show c) (partsOf c (onGrid (keepOf c) c)) (partsOf c pages),
      testCase "root ADR 0811 I7: what free placement placed before is placed" $
        forM_ cases $
          \c -> when (isRight (freely keepBefore c)) $ assertBool (show c) (isRight (freely (keepOf c) c)),
      testCase "root ADR 0811 I1: the page breaks chosen for the least empty lines do not leave a row alone" $
        forM_ [(capacity, used, rows, after, spreads) | capacity <- [5 .. 8], used <- [0 .. capacity + 2], rows <- [2 .. 8], after <- [0, 3, 7], spreads <- [False, True]] $ \(capacity, used, rows, after, spreads) -> do
          let c = Case capacity used rows False False False False False
              cfg = PageOptConfig PageBreakOptimal 2 10 spreads 4
              check :: String -> [PageOutAt pos] -> Assertion
              check mode pages = do
                let sizes = codeRows c pages
                    what = mode <> " " <> show (c, after, spreads, sizes)
                assertEqual what rows (sum sizes)
                assertEqual ("notices " <> what) [] (shortParts pages)
                unless (length sizes <= 1) $ assertBool ("I1, I2 " <> what) (rows > 3 && all (>= 2) sizes)
              following :: [FlowAt pos]
              following = [FParagraph defaultKeep (map line [200 .. 199 + after]) | after > 0]
          check "grid" (paginateHardPrefixesOpt cfg True breakingBefore Map.empty noAvoid Set.empty maxBound 1 (ColumnSet 1 0 0 0) capacity (flowsOf 1 (keepOf c) c <> following))
          case paginatePhysicalOpt cfg True (settings capacity) (flowsOf 10 (keepOf c) c <> following) of
            Left failure -> assertFailure (show (c, failure))
            Right pages -> check "free" pages,
      testCase "root ADR 0811 I1: before and after an area of a frame of wrap around" $ do
        let block n = FCode (CodeGeometry 10 10 10 10 0) 0 1 defaultKeep False (map line [100 .. 99 + n])
            before = FParagraph defaultKeep (map line [0, 1])
            placed areas n = [slot | p <- paginateAvoiding (\page _ _ _ -> if page == 1 then areas else []) Set.empty maxBound 1 (ColumnSet 1 0 0 0) 20 [before, block n], poNumber p == 1, slot@(_, SCode {}) <- poSlots p]
        placed [(4, 7)] 3 @?= [(7, SCode 100 3 3)]
        placed [(5, 8)] 4 @?= [(2, SCode 100 2 2), (8, SCode 102 2 2)]
        placed [(4, 7), (10, 12)] 6 @?= [(2, SCode 100 2 2), (7, SCode 102 2 2), (12, SCode 104 2 2)],
      testCase "root ADR 0811 I1: before and after an area of a frame of wrap around in free placement" $ do
        let block n = FCode (CodeGeometry 10 10 10 10 0) 0 1 defaultKeep False (map line [100 .. 99 + n])
            before = FParagraph defaultKeep (map line [0, 1])
            cfg areas = (settings 20) {physicalAvoid = \page _ _ _ -> if page == 1 then areas else []}
            placed areas n = fmap (\pages -> [slot | p <- pages, poNumber p == 1, slot@(_, SCode {}) <- poSlots p]) (paginatePhysical (cfg areas) [before, block n])
        placed [(40, 75)] 3 @?= Right [(75, SCode 100 3 3)]
        placed [(50, 75)] 4 @?= Right [(20, SCode 100 2 2), (75, SCode 102 2 2)]
    ]
  where
    -- the input, the page and the rows of code of each part, and the notices
    examples =
      [ ("no rows", plain 0 10, [], []),
        ("one row, one line left", plain 1 1, [(1, 1)], []),
        ("two rows, one line left", plain 2 1, [(2, 2)], []),
        ("three rows, two lines left", plain 3 2, [(2, 3)], []),
        ("four rows, three lines left", plain 4 3, [(1, 2), (2, 2)], []),
        ("21 rows from an empty column", plain 21 10, [(1, 10), (2, 9), (3, 2)], []),
        ("four rows with padding, four lines left", (plain 4 4) {cPadded = True}, [(1, 2), (2, 2)], []),
        ("a file name and three rows, three lines left", (plain 3 3) {cNamed = True}, [(2, 3)], []),
        ("five rows that say they are continued, four lines left", (plain 5 4) {cContinued = True}, [(1, 3), (2, 2)], []),
        ("a heading and five rows, two lines left", (plain 5 2) {cHeading = True}, [(2, 5)], []),
        ("three rows in columns of two lines", (plain 3 10) {cCapacity = 2, cUsed = 0}, [(1, 2), (2, 1)], [100])
      ]
