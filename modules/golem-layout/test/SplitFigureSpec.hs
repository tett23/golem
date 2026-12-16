{- | The parts of a split figure are placed together (root ADR 0623): no
other flow between two parts, each part in the column of the part before
it or at the top of the next column, and what is written after the
figure before its first part or after its last. Checked over every small
input (docs/adr/0204), on the grid ('paginate') and in free placement
('paginatePhysical').

The lines are numbered from 0 in the order of the flow: @b@ lines before
the figure, @a@ lines after it. The parts are the figures 1000 and on,
each of @h@ grid lines; a figure after them, when there is one, is 2000.
-}
module SplitFigureSpec (splitFigureTests) where

import Data.List (elemIndex, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp (..))
import PaginateFixtures (breakingBefore, noAvoid, paginate)
import Test.Tasty hiding (after)
import Test.Tasty.HUnit

-- | What a column holds, in the order of the flow.
data Placed = PLine !Int | PFigure !Int
  deriving stock (Eq, Show)

-- | A placed element with its page, its column, its place and whether it is the first of its column.
data At = At {atPage :: !Int, atColumn :: !Int, atFirst :: !Bool, atWhat :: !Placed}
  deriving stock (Eq, Show)

-- | One small input.
data Case = Case
  { cColumns :: !Int,
    cCapacity :: !Int,
    cBefore :: !Int,
    cParts :: !Int,
    cHeight :: !Int,
    cAfter :: !Int,
    -- | the grid lines of a figure after the split figure, if any
    cTail :: !(Maybe Int)
  }
  deriving stock (Eq, Show)

line :: Int -> LineBox
line i = LineBox i [] [] [] 0

partIds :: Case -> [Int]
partIds c = [1000 .. 999 + cParts c]

-- | The flow of a case, the heights scaled by @unit@.
flowOf :: (Num p) => p -> Case -> [FlowAt p]
flowOf unit c =
  [FParagraph defaultKeep (map line [0 .. cBefore c - 1]) | cBefore c > 0]
    <> [FSplitFigure [FFigure i (unit * fromIntegral (cHeight c)) [] [] | i <- partIds c]]
    <> [FParagraph defaultKeep (map line [cBefore c .. cBefore c + cAfter c - 1]) | cAfter c > 0]
    <> [FFigure 2000 (unit * fromIntegral n) [] [] | Just n <- [cTail c]]

-- | Every small case: columns of 3 to 6 grid lines, pages of one or two columns.
cases :: [Case]
cases =
  [ Case cols cap b k h a t
  | cols <- [1, 2],
    cap <- [3 .. 6],
    b <- [0 .. cap + 1],
    k <- [2, 3],
    h <- [1 .. cap],
    a <- [0 .. 3],
    t <- [Nothing, Just 1, Just cap]
  ]

-- | The elements of the pages in the order of the flow: by page, column and place.
ordered :: (Ord p) => [PageOutAt p] -> [At]
ordered pages =
  [ At (poNumber p) (poColumn p) (pos == top) what
  | p <- pages,
    let placed = mapMaybe (\(pos, s) -> (,) pos <$> element s) (poSlots p),
    let top = minimum (map fst (poSlots p)),
    (pos, what) <- sortOn fst placed
  ]
  where
    element = \case
      SLine n -> Just (PLine n)
      SFigure i -> Just (PFigure i)
      _ -> Nothing

-- | The index in the order of the flow of each part.
indexOf :: [At] -> Placed -> Maybe Int
indexOf xs what = elemIndex what (map atWhat xs)

-- | The column after a column on pages of @cols@ columns.
nextColumnOf :: Int -> (Int, Int) -> (Int, Int)
nextColumnOf cols (page, column)
  | column + 1 < cols = (page, column + 1)
  | otherwise = (page + 1, 0)

-- | I1: the parts are all placed, in order, with nothing between two of them.
i1 :: Case -> [At] -> Bool
i1 c xs = case traverse (indexOf xs . PFigure) (partIds c) of
  Just is -> and (zipWith (\x y -> y == x + 1) is (drop 1 is))
  Nothing -> False

-- | I2: part k + 1 is in the column of part k, or first in the next column.
i2 :: Case -> [At] -> Bool
i2 c xs =
  let at i = lookup (PFigure i) [(atWhat x, x) | x <- xs]
      loc x = (atPage x, atColumn x)
      ok (Just p, Just q) = loc q == loc p || (loc q == nextColumnOf (cColumns c) (loc p) && atFirst q)
      ok _ = False
   in all ok (zip (map at (partIds c)) (map at (drop 1 (partIds c))))

-- | I3: what is written after the figure is before its first part or after its last.
i3 :: Case -> [At] -> Bool
i3 c xs = fromMaybe False $ do
  firstId <- safeHead (partIds c)
  finalId <- safeHead (reverse (partIds c))
  first <- indexOf xs (PFigure firstId)
  final <- indexOf xs (PFigure finalId)
  let after = [PLine n | n <- [cBefore c .. cBefore c + cAfter c - 1]] <> [PFigure 2000 | Just _ <- [cTail c]]
  pure (and [maybe True (\i -> i < first || i > final) (indexOf xs w) | w <- after])

gridOrder :: Case -> [At]
gridOrder c = ordered (paginate (cColumns c) (cCapacity c) (flowOf 1 c))

pitch :: Sp
pitch = 16

physicalOf :: Case -> PhysicalSettings
physicalOf c =
  let capacity = pitch * fromIntegral (cCapacity c)
   in PhysicalSettings pitch 10 capacity capacity 0 (ColumnSet (cColumns c) 0 0 0) Map.empty Map.empty Map.empty Map.empty Map.empty Nothing Set.empty noAvoid Map.empty breakingBefore

freeOrder :: Case -> [At]
freeOrder c = either (const []) ordered (paginatePhysical (physicalOf c) (flowOf pitch c))

-- | The first case that breaks the property, if any.
counterexample :: (Case -> [At]) -> (Case -> [At] -> Bool) -> Maybe (Case, [At])
counterexample order holds = case [(c, xs) | c <- cases, let xs = order c, not (holds c xs)] of
  found : _ -> Just found
  [] -> Nothing

property :: String -> (Case -> [At]) -> (Case -> [At] -> Bool) -> TestTree
property name order holds = testCase name (counterexample order holds @?= Nothing)

safeHead :: [a] -> Maybe a
safeHead = \case
  x : _ -> Just x
  [] -> Nothing

-- | The flow with each split figure replaced by its parts.
unsplit :: [FlowAt p] -> [FlowAt p]
unsplit = concatMap (\case FSplitFigure parts -> parts; f -> [f])

splitFigureTests :: TestTree
splitFigureTests =
  testGroup
    "split figures (root ADR 0623)"
    [ property "root ADR 0623 I1: on the grid nothing is placed between two parts of a split figure" gridOrder i1,
      property "root ADR 0623 I1: in free placement nothing is placed between two parts of a split figure" freeOrder i1,
      property "root ADR 0623 I2: on the grid a part is in the column of the part before it or first in the next column" gridOrder i2,
      property "root ADR 0623 I2: in free placement a part is in the column of the part before it or first in the next column" freeOrder i2,
      property "root ADR 0623 I3: on the grid what follows a split figure is before its first part or after its last" gridOrder i3,
      property "root ADR 0623 I3: in free placement what follows a split figure is before its first part or after its last" freeOrder i3,
      testCase "root ADR 0623 I4: on the grid a split figure of one part is placed as the figure" $
        [c | c <- cases, let one = c {cParts = 1}, paginate (cColumns c) (cCapacity c) (flowOf 1 one) /= paginate (cColumns c) (cCapacity c) (unsplit (flowOf 1 one))] @?= [],
      testCase "root ADR 0623 I4: in free placement a split figure of one part is placed as the figure" $
        [c | c <- cases, let one = c {cParts = 1}, fmap (map poSlots) (paginatePhysical (physicalOf c) (flowOf pitch one)) /= fmap (map poSlots) (paginatePhysical (physicalOf c) (unsplit (flowOf pitch one)))] @?= [],
      testCase "root ADR 0623 I1, I3: the parts of the investigation follow one another before the text after them" $
        -- a column of 30 grid lines: a line, three parts of 10, two paragraphs after
        let c = Case 1 30 1 3 10 2 Nothing
         in map atWhat (gridOrder c) @?= [PLine 0, PFigure 1000, PFigure 1001, PFigure 1002, PLine 1, PLine 2],
      testCase "root ADR 0623 I1, I2: a part that does not fit leaves the rest of the column empty" $
        -- split=3 of 2 grid lines in a column of 5 after one line: parts 1 and 2 there, part 3 at the top of the next
        let c = Case 1 5 1 3 2 2 Nothing
            xs = gridOrder c
         in ( map atWhat xs,
              [(atPage x, atFirst x) | x <- xs, atWhat x == PFigure 1002]
            )
              @?= ([PLine 0, PFigure 1000, PFigure 1001, PFigure 1002, PLine 1, PLine 2], [(2, True)]),
      testCase "root ADR 0623 I1, I3: a first part sent on lets the text after it go before it" $
        let c = Case 1 4 3 2 3 1 Nothing
         in map atWhat (gridOrder c) @?= [PLine 0, PLine 1, PLine 2, PLine 3, PFigure 1000, PFigure 1001],
      testCase "root ADR 0623 I1, I3: a figure after a split figure goes after its last part" $
        let c = Case 1 6 0 2 2 0 (Just 1)
         in map atWhat (gridOrder c) @?= [PFigure 1000, PFigure 1001, PFigure 2000]
    ]
