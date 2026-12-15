{- | The shorthands of the tests for the pagination of the product,
'paginateHardPrefixes' and the needs of 'nextNeed' and 'keptNeed', with
the arguments the tests do not vary at their values of a plain book: no
hard initial rows, no frames of wrap around, no separator holds, no
limit on the grid lines after 'FAdjustLines', a footnote separator of one
grid line and a page of one set of columns (root ADR 0495 I3).
-}
module PaginateFixtures
  ( paginate,
    paginateIn,
    paginateWithin,
    paginateHeld,
    paginateAvoiding,
    breakingBefore,
    noAvoid,
    lookAhead,
    keptLookAhead,
  )
where

import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Decide (keptNeed, nextNeed)
import Golem.Layout.Paginate.State (Env (..))
import Golem.Project.Style.Types (KeepParts (..))
import Golem.Syntax (SrcSpan)

-- | The flow on pages of @columns@ columns of @capacity@ grid lines each.
paginate :: Int -> Int -> [Flow] -> [PageOut]
paginate columns = paginateIn 1 (ColumnSet columns 0 0 0)

-- | The flow with the grid lines of the footnote separator and the columns of the page as a set.
paginateIn :: Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateIn = paginateWithin maxBound

-- | The flow with the most grid lines a column may have after 'FAdjustLines'.
paginateWithin :: Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateWithin = paginateHeld Set.empty

-- | The flow with the spans of the keep-with-next of the visible separators.
paginateHeld :: Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateHeld = paginateAvoiding noAvoid

-- | The flow with the areas of the frames of wrap around of each column.
paginateAvoiding :: AvoidAt Int -> Set SrcSpan -> Int -> Int -> ColumnSet -> Int -> [Flow] -> [PageOut]
paginateAvoiding = paginateHardPrefixes breakingBefore Map.empty

{- | The page breaking of the tests written before root ADR 0646 and
0655: tables broken as before root ADR 0646, with keep-first-rows = 1 and
keep-last-rows = 1, and pages closed as before root ADR 0655, with
page-breaking = "greedy".
-}
breakingBefore :: PageBreaking
breakingBefore = PageBreaking 1 1 False 0 10

-- | No frame of wrap around in any column.
noAvoid :: AvoidAt position
noAvoid _ _ _ _ = []

-- | What a heading keeps with it in a column of @capacity@ grid lines.
lookAhead :: Int -> [Flow] -> Need
lookAhead = nextNeed . lookAheadEnv

-- | What a paragraph before a no-break keeps with it in a column of @capacity@ grid lines.
keptLookAhead :: Int -> [Flow] -> Maybe Need
keptLookAhead = keptNeed . lookAheadEnv

-- | A page of one column of the given grid lines.
lookAheadEnv :: Int -> Env
lookAheadEnv capacity = Env maxBound 1 (ColumnSet 1 0 0 0) KeepColumn Nothing capacity Set.empty noAvoid Map.empty breakingBefore
