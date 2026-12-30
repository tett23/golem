{- | The small inputs of root ADR 0819 on a page of ten lines, for the grid
and for free alignment: a block of some lines, a space, a switch from one
column to two and blocks after it, with where the columns are to start.
-}
module SwitchSpaces
  ( Space (..),
    SwitchCase (..),
    switchCases,
    switchFlows,
    Started (..),
    started,
    expectedStart,
    switchNoteStart,
  )
where

import Data.List (nub)
import Data.Ratio ((%))
import Golem.Layout.Paginate
import Golem.Syntax (FileId (..), mkSpan)

data Space = Spaces | Blanks
  deriving stock (Eq, Show, Enum, Bounded)

-- | The lines before the switch, those of the note of the first of them, the space in lines, and the first part of the block after it.
data SwitchCase = SwitchCase
  { scBefore :: !Int,
    scNote :: !Int,
    scSpace :: !Rational,
    scKind :: !Space,
    scFirst :: !Int,
    -- | the first part is a heading, else a paragraph of keep-all-lines
    scHeading :: !Bool,
    -- | the switch of the index, else that of the manuscript
    scIndex :: !Bool
  }
  deriving stock (Show)

-- | Every input whose lines and note fit the page, with the spaces given.
switchCases :: [Rational] -> [SwitchCase]
switchCases spaces =
  [ SwitchCase before note space kind first isHeading index
  | before <- [0 .. 10],
    note <- [0, 2],
    note == 0 || before > 0,
    before + noteLines note <= 10,
    space <- spaces,
    kind <- [minBound ..],
    kind == Spaces || space == fromInteger (round space),
    first <- [1 .. 4],
    isHeading <- [False, True],
    index <- [False, True]
  ]

-- | The separator of one line and the note.
noteLines :: Int -> Int
noteLines note = if note == 0 then 0 else note + 1

-- | The flows of a case, a line of the page being @pitch@; the lines after the switch have ids from 100.
switchFlows :: (Num position) => (Rational -> position) -> SwitchCase -> [FlowAt position]
switchFlows across c =
  [FParagraph (Keep 1 1 False) [LineBox i [NoteBody (NoteId at 0) (scNote c) | i == 0, scNote c > 0] [] [] 0 | i <- [0 .. scBefore c - 1]] | scBefore c > 0]
    <> [ case scKind c of
           Spaces -> FSpace (across (scSpace c))
           Blanks -> FBlank at (round (scSpace c))
       | scSpace c > 0
       ]
    <> [if scIndex c then FSwitchColumns two else FSetColumns True two]
    <> [ if scHeading c
           then FHeading 2 False (across (fromIntegral (scFirst c))) [LineBox 100 [] [] [] 0]
           else FParagraph (Keep 1 1 True) [LineBox (100 + i) [] [] [] 0 | i <- [0 .. scFirst c - 1]]
       ]
    <> [FFigure 199 (across 1) [] [] | scHeading c]
    <> [FParagraph (Keep 1 1 False) [LineBox (200 + i) [] [] [] 0] | i <- [0 .. 29]]
  where
    at = mkSpan (FileId 0) 0 1
    two = ColumnSet 2 0 0 0

-- | The page of the first columns of two, the starts of those columns, the start of the block after the switch, and the blank lines dropped.
data Started position = Started
  { stPage :: !Int,
    stFirsts :: ![position],
    stBlock :: ![position],
    stDropped :: !Int
  }
  deriving stock (Eq, Show)

started :: (Eq position) => [PageOutAt position] -> Maybe (Started position)
started pages = case [p | p <- pages, csColumns (poColumnSet p) == 2, not (null (poSlots p))] of
  [] -> Nothing
  columns@(first : _) ->
    Just
      Started
        { stPage = poNumber first,
          stFirsts = nub [csFirstLine (poColumnSet p) | p <- columns, poNumber p == poNumber first] <> [at | p <- columns, poNumber p == poNumber first, (at, _) : _ <- [poSlots p], at /= csFirstLine (poColumnSet p)],
          stBlock = [at | (at, _) : _ <- [poSlots first]],
          stDropped = length [() | p <- pages, DroppedBlank _ <- poUnmet p]
        }

-- | The end of the columns on the page of the switch.
switchNoteStart :: SwitchCase -> Int
switchNoteStart c = 10 - noteLines (scNote c)

-- | The page and the line the columns start at, and the blank lines dropped (root ADR 0819).
expectedStart :: SwitchCase -> (Int, Rational, Int)
expectedStart c
  | scSpace c == 0 = if before < end then (1, before, 0) else (2, 0, 0)
  | scBefore c == 0 = (1, 0, blanks)
  | before + scSpace c + needed <= end = (1, before + scSpace c, 0)
  | otherwise = (2, 0, blanks)
  where
    before = toInteger (scBefore c) % 1
    end = toInteger (switchNoteStart c) % 1
    -- a heading keeps the figure of a line after it
    needed = toInteger (scFirst c + (if scHeading c then 1 else 0)) % 1
    blanks = if scKind c == Blanks then 1 else 0
