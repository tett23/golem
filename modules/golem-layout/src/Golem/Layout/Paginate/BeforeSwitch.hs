{- | The spaces before a switch from a set of one column in the middle of
a page (root ADR 0819): what the flows around the switch tell of them, on
the grid and in free alignment alike. The spaces are held until the switch,
where they are placed across the page, or dropped.
-}
module Golem.Layout.Paginate.BeforeSwitch
  ( waitsFor,
    switchedSet,
    switchAhead,
    breakAfterSwitch,
    FirstBlock (..),
    firstBlockAfter,
  )
where

import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate.Types

-- | The flows that place nothing of their own: the breaks, the controls of page breaks, the blank lines and the spaces.
waitsFor :: FlowAt position -> Bool
waitsFor = \case
  FBookPart _ _ _ _ body -> all waitsFor body
  FBreak _ -> True
  FSection {} -> True
  FNoBreak _ -> True
  FNoBreakLines {} -> True
  FKeepNext {} -> True
  FNeedLines _ _ -> True
  FAdjustLines _ _ -> True
  FMaster _ -> True
  FBlank _ _ -> True
  FSpace _ -> True
  _ -> False

-- | The set of columns that a flow starts.
switchedSet :: FlowAt position -> Maybe (ColumnSetAt position)
switchedSet = \case
  FSwitchColumns set -> Just set
  FSetColumns _ set -> Just set
  _ -> Nothing

-- | Whether another set of columns starts before any block, break or section.
switchAhead :: [FlowAt position] -> Bool
switchAhead = \case
  FBookPart _ _ _ _ body : rest -> switchAhead (body <> rest)
  FBreak _ : _ -> False
  FSection {} : _ -> False
  flow : rest -> case switchedSet flow of
    Just _ -> True
    Nothing -> waitsFor flow && switchAhead rest
  [] -> False

{- | Whether a new page starts between a switch to a set of so many columns
and the first block after it: a break of the page, that of a section, of a
paragraph style or of a heading at a recto too. A break of the column is
one of the page in a set of one column.
-}
breakAfterSwitch :: Int -> [FlowAt position] -> Bool
breakAfterSwitch columns = \case
  FBookPart _ _ _ _ body : rest -> breakAfterSwitch columns (body <> rest)
  FBreak BreakColumn : rest -> columns == 1 || breakAfterSwitch columns rest
  FBreak _ : _ -> True
  FSection _ BreakColumn : rest -> breakAfterSwitch columns rest
  FSection {} : _ -> True
  FHeading {fhRecto = True} : _ -> True
  FRuled {frBody = RuledHeading {rhRecto = True}} : _ -> True
  flow : rest -> case switchedSet flow of
    Just set -> breakAfterSwitch (csColumns set) rest
    Nothing -> waitsFor flow && breakAfterSwitch columns rest
  [] -> False

-- | What the columns of a set started in the middle of a page have to hold for the block after the switch to start there.
data FirstBlock position
  = -- | a line of the type area: no block, or a figure of a page of its own, which waits for a later page
    OneLine
  | -- | the first part of the first of the flows, a block at the top of its column
    FirstPartOf ![FlowAt position]

{- | The first block after a switch, past the controls and the other
switches. A figure counts whole: at the top of the first column of a set
nothing is above it, so it is placed there and does not wait.
-}
firstBlockAfter :: (Num position) => [FlowAt position] -> FirstBlock position
firstBlockAfter = \case
  [] -> OneLine
  FRestoreColumns : _ -> OneLine
  FBookPart _ _ _ _ body : rest -> firstBlockAfter (body <> rest)
  FPageFigure {} : _ -> OneLine
  FSpreadFigure {} : _ -> OneLine
  -- no space before a table at the top of a column (golem-driver ADR 0031)
  table@FTable {} : rest -> FirstPartOf (table {ftSpaceBefore = 0} : rest)
  flows@(flow : rest) -> case switchedSet flow of
    Just _ -> firstBlockAfter rest
    Nothing
      | waitsFor flow -> firstBlockAfter rest
      | otherwise -> FirstPartOf flows
