{- | Pagination in integer sp without snapping positions to the line grid
(root ADR 0397). The grid paginator remains a separate implementation.
-}
module Golem.Layout.Paginate.Physical
  ( PhysicalSettings (..),
    PhysicalFailure (..),
    paginatePhysical,
    paginatePhysicalBalanced,
    paginatePhysicalOpt,
    PhysicalState (..),
    PendingRule (..),
    Waiting (..),
    initial,
    checkPhysicalNotes,
    placeNext,
    PhysicalCursor (..),
    retainPhysicalPart,
    PhysicalPart (..),
    PhysicalWrap (..),
    startPhysicalCursor,
    physicalCursorPosition,
    physicalCursorIsEmpty,
    finishPhysicalUnit,
    recordPhysicalUnmet,
    keepPhysicalNext,
    fitsPhysicalFollowing,
    physicalFollowingRows,
    physicalParagraphOrigin,
    movePhysicalCursor,
    stepPhysicalCursor,
    stepPhysicalPrefix,
    physicalKeepAhead,
    finishPhysicalCursor,
    beginPhysicalWrap,
    beginPhysicalWrapAfter,
    endPhysicalWrap,
    fitting,
    fittingWrapped,
    trialParagraphPart,
    trialParagraphPartLimit,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Data.IntSet qualified as IS
import Data.List (groupBy, nub, sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, maybeToList)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text qualified
import GHC.Generics (Generic)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Code (CodeGeometry, codeSpan)
import Golem.Layout.FreeGeometry (boxExtras, faceOffset, ruleAfterEdge, ruleAfterGap, ruleAfterOutside, ruleBeforeEdge, ruleBeforeGap, rulesSharedGap)
import Golem.Layout.Paginate.BeforeSwitch
import Golem.Layout.Paginate.BookParts (slotIds)
import Golem.Layout.Paginate.Decide qualified as Decide
import Golem.Layout.Paginate.Optimize
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleSide (..))
import Golem.Length (Sp (..), linesSp)
import Golem.Project.Style.Types (KeepParts (..), PageBreakingMode (..))
import Golem.Syntax qualified

{- | Page geometry and resolved body line pitches. A missing pitch uses the
page pitch. All lengths, including the separator, are integer sp.
-}
data PhysicalSettings = PhysicalSettings
  { physicalPagePitch :: !Sp,
    physicalFontSize :: !Sp,
    physicalCapacity :: !Sp,
    physicalMaxCapacity :: !Sp,
    physicalSeparator :: !Sp,
    physicalColumns :: !(ColumnSetAt Sp),
    physicalPitches :: !(Map Int Sp),
    physicalFaces :: !(Map Int Sp),
    physicalBoxPadding :: !(Map Int Sp),
    physicalWrappedBefore :: !(Map Int Sp),
    physicalHeadingBounds :: !(Map Int (Sp, Sp)),
    -- | the unit and source of the book part being placed, other than column (root ADR 0401)
    physicalRetention :: !(Maybe (KeepParts, Golem.Syntax.SrcSpan)),
    -- | the spans of the keep-with-next of the visible separators (root ADR 0398 I7)
    physicalHeld :: !(Set Golem.Syntax.SrcSpan),
    -- | the areas of each column that a block that cannot be shortened is not placed over (root ADR 0456)
    physicalAvoid :: AvoidAt Sp,
    -- | Non-negotiable initial rows, keyed by the first line (root ADR 0476).
    physicalHardPrefixes :: !(Map Int (Int, Golem.Syntax.SrcSpan)),
    -- | how the pages are broken, from style.toml (root ADR 0646)
    physicalBreaking :: !PageBreaking
  }

data PhysicalFailure
  = PhysicalLineTooTall !Int
  | PhysicalFootnoteTooTall !NoteId
  | PhysicalHeadingTooTall !Int
  | PhysicalTableTooTall !Int
  | PhysicalTableCaptionTooTall !Int
  | PhysicalCodeTooTall !Int
  | PhysicalBoxTooTall !Int
  | PhysicalFigureTooTall !Int
  | PhysicalPrefixTooTall !Golem.Syntax.SrcSpan !Int
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

hardPrefixRows :: PhysicalSettings -> Int -> Int
hardPrefixRows cfg ident = maybe 0 fst (Map.lookup ident (physicalHardPrefixes cfg))

hardPrefixFailure :: PhysicalSettings -> Int -> PhysicalFailure
hardPrefixFailure cfg ident = case Map.lookup ident (physicalHardPrefixes cfg) of
  Just (rows, source) -> PhysicalPrefixTooTall source rows
  Nothing -> PhysicalLineTooTall ident

data PhysicalState = PhysicalState
  { psPage :: !Int,
    psColumn :: !Int,
    psSet :: !(ColumnSetAt Sp),
    -- | the set of columns outside the index, from 0 (root ADR 0717)
    psOuter :: !(ColumnSetAt Sp),
    psUsed :: !Sp,
    psNotesUsed :: !Sp,
    psSlots :: ![(Sp, Slotted)],
    psNotes :: ![(NoteId, Int, Int)],
    psCarry :: ![(NoteId, Int, Int)],
    psDeferred :: ![Waiting],
    psLabels :: ![Data.Text.Text],
    psMarks :: ![Golem.Syntax.SrcSpan],
    psDone :: ![PageOutAt Sp],
    psAdjustment :: !Sp,
    psUnmet :: ![Unmet],
    psPendingSpace :: !Sp,
    psBlankActive :: !Bool,
    psBlankSpans :: ![Golem.Syntax.SrcSpan],
    psTables :: ![TableSegmentAt Sp],
    psBoxes :: ![BoxSegmentAt Sp],
    psRules :: ![PlacedRule],
    psJoin :: !(Maybe PendingRule),
    psWaits :: ![(Unmet, Int, Int, Int, Int, Bool)],
    psSections :: ![(Int, Int)],
    -- | the notes at the foot of the page that the columns of a set started on it keep clear (root ADR 0025)
    psReserved :: !Sp,
    -- | what @page-lines changes in every column of a set started on this page (root ADR 0441)
    psSetAdjustment :: !Sp,
    -- | the extent of a column of this page across the lines: of its master frame (root ADR 0530)
    psCapacity :: !Sp,
    -- | that of the master frame of the next page, when an FMaster asks for it
    psNextCapacity :: !(Maybe Sp),
    -- | target page, column-set first line and max body height for balancing (root ADR 0654)
    psBalanceHeight :: !(Maybe (Int, Sp, Sp)),
    -- | target page -> shortfall lines for DP page breaking (root ADR 0655)
    psPageShortfall :: !(Map Int Int),
    -- | manuscript page where each waiting figure was first deferred (root ADR 0655)
    psDeferredOrigins :: !(Map Int Int),
    -- | (page, empty body lines) for each non-blank column closed (root ADR 0655)
    psColumnEmpties :: ![(Int, Int)],
    -- | (page, body height) for each non-blank column closed (root ADR 0656)
    psColumnBodyHeight :: ![(Int, Sp)]
  }
  deriving stock (Eq)

{- | The rule after of a ruled block that waits to share its area with
the rule before of the next block (golem-driver ADR 0027, root ADR
0449): the block's id, the side of the rule, and the box at the end of
the block that the rule takes at the end of the column when it does not
share: where the box starts, its pitch and its face.
-}
data PendingRule = PendingRule
  { pendingId :: !Int,
    pendingSide :: !RuleSide,
    pendingBase :: !Sp,
    pendingPitch :: !Sp,
    pendingFace :: !Sp
  }
  deriving stock (Eq, Ord, Show)

-- | The end of the face of the block whose rule after waits.
pendingFaceEnd :: PendingRule -> Sp
pendingFaceEnd pending = pendingBase pending + faceOffset (pendingPitch pending) (pendingFace pending) + pendingFace pending

-- | A figure waiting for room, or a turned figure waiting for a page of its own (golem-driver ADR 0034).
data Waiting
  = WaitingFigure !Int !Sp ![Data.Text.Text] ![Golem.Syntax.SrcSpan]
  | WaitingTurned !Int ![Data.Text.Text] ![Golem.Syntax.SrcSpan]
  | -- | a figure across a spread, waiting for an even page (root ADR 0509)
    WaitingSpread !Int ![Data.Text.Text] ![Golem.Syntax.SrcSpan]
  | -- | a split figure waiting whole: its parts, each a 'WaitingFigure' (root ADR 0623)
    WaitingSplit ![Waiting]
  deriving stock (Eq, Ord, Show)

waitingIds :: Waiting -> [Int]
waitingIds = \case
  WaitingFigure ident _ _ _ -> [ident]
  WaitingTurned ident _ _ -> [ident]
  WaitingSpread ident _ _ -> [ident]
  WaitingSplit parts -> concatMap waitingIds parts

isTurned :: Waiting -> Bool
isTurned = \case
  WaitingTurned {} -> True
  WaitingSpread {} -> True
  WaitingFigure {} -> False
  WaitingSplit {} -> False

{- | A complete, immutable placement snapshot, including notes, labels,
marks, diagnostics, deferred figures and the columns already closed.
-}
newtype PhysicalCursor = PhysicalCursor PhysicalState

-- | Retry a source composition from a complete immutable cursor snapshot.
retainPhysicalPart :: PhysicalSettings -> KeepParts -> Golem.Syntax.SrcSpan -> Data.Text.Text -> PhysicalCursor -> (PhysicalCursor -> Either PhysicalFailure (a, [Int], PhysicalCursor)) -> Either PhysicalFailure (a, PhysicalCursor)
retainPhysicalPart cfg unit source kind cursor@(PhysicalCursor initialState) compose = do
  ordinary <- trial cursor
  if unit == KeepColumn
    then do
      emptyTrial <- if emptyUnit initialState then pure ordinary else trial (nextUnit initialState)
      pure (if fits emptyTrial then accepted ordinary else report ordinary)
    else
      if fits ordinary
        then pure (accepted ordinary)
        else do
          movedTrial <- trial (nextUnit initialState)
          if fits movedTrial
            then pure (accepted movedTrial)
            else
              pure (report (if emptyUnit initialState then ordinary else movedTrial))
  where
    trial at@(PhysicalCursor starting) = do
      (value, identifiers, PhysicalCursor placed) <- compose at
      let wanted = IS.fromList identifiers
          settle st
            | any (any (`IS.member` wanted) . waitingIds) (psDeferred st) = settle (nextColumn cfg st)
            | otherwise = st
      pure (value, wanted, settle placed, key (psPage starting) (psColumn starting))
    accepted (value, _, placed, _) = (value, PhysicalCursor placed)
    report (value, _, placed, _) = (value, PhysicalCursor placed {psUnmet = psUnmet placed <> [SplitBookPart source kind unit]})
    key p c = case unit of
      KeepColumn -> (p, c)
      KeepPage -> (p, 0)
      KeepSpread -> (if p == 1 then 0 else p `div` 2, 0)
    fits (_, wanted, state, expectedUnit)
      | IS.null wanted = True
      | otherwise =
          let columns = takeWhile ((>= psPage initialState) . poNumber) (psDone state)
              entries = [(poNumber p, poColumn p, poSlots p) | p <- columns] <> [(psPage state, psColumn state, psSlots state)]
              found = Map.fromListWith min [(ident, key p c) | (p, c, slots) <- entries, (_, slot) <- slots, ident <- slotIds slot, IS.member ident wanted]
           in IS.size wanted == Map.size found && case Map.elems found of
                [] -> True
                first : rest -> first == expectedUnit && all (== first) rest
    emptyUnit st =
      empty st && psUsed st == 0 && case unit of
        KeepColumn -> True
        KeepPage -> psColumn st == 0
        KeepSpread -> psColumn st == 0 && (psPage st == 1 || even (psPage st))
    nextUnit st = PhysicalCursor (advance (nextColumn cfg st))
      where
        wanted = key (psPage st) (psColumn st)
        advance current
          | key (psPage current) (psColumn current) == wanted = advance (nextColumn cfg current)
          | otherwise = current

data PhysicalPart
  = PhysicalMoved !PhysicalCursor !Keep
  | PhysicalPlaced !Int !PhysicalCursor !Keep

-- | An exclusion exists only in its original physical column.
data PhysicalWrap = PhysicalWrap !Int !Int !Sp
  deriving stock (Eq, Show)

startPhysicalCursor :: PhysicalSettings -> PhysicalCursor
startPhysicalCursor = PhysicalCursor . initial

physicalCursorPosition :: PhysicalCursor -> (Int, Int, Sp)
physicalCursorPosition (PhysicalCursor st) = (psPage st, psColumn st, psUsed st)

physicalCursorIsEmpty :: PhysicalCursor -> Bool
physicalCursorIsEmpty (PhysicalCursor st) = empty st

finishPhysicalUnit :: PhysicalCursor -> PhysicalCursor
finishPhysicalUnit (PhysicalCursor st) = PhysicalCursor (checkWaits st)

recordPhysicalUnmet :: [Unmet] -> PhysicalCursor -> PhysicalCursor
recordPhysicalUnmet problems (PhysicalCursor st) = PhysicalCursor st {psUnmet = psUnmet st <> problems}

keepPhysicalNext :: Golem.Syntax.SrcSpan -> Int -> Bool -> PhysicalCursor -> PhysicalCursor
keepPhysicalNext span' wanted linesOnly (PhysicalCursor st) = PhysicalCursor (waitForPrior (UnmetKeepNext span') (max 1 wanted, linesOnly) st)

physicalFollowingRows :: Int -> [FlowAt Sp] -> (Int, Bool)
physicalFollowingRows = followingRows

fitsPhysicalFollowing :: PhysicalSettings -> PhysicalCursor -> Int -> [FlowAt Sp] -> Bool
fitsPhysicalFollowing cfg (PhysicalCursor st) = fitsFollowing cfg st

physicalParagraphOrigin :: PhysicalCursor -> Sp
physicalParagraphOrigin (PhysicalCursor st) = psUsed st + if empty st then 0 else psPendingSpace st

activeWrapEnd :: Maybe PhysicalWrap -> PhysicalState -> Sp
activeWrapEnd (Just (PhysicalWrap page column end)) st
  | (page, column) == (psPage st, psColumn st) = end
activeWrapEnd _ _ = 0

endPhysicalWrap :: Maybe PhysicalWrap -> PhysicalCursor -> PhysicalCursor
endPhysicalWrap region (PhysicalCursor st) = PhysicalCursor st {psUsed = max (psUsed st) (activeWrapEnd region st)}

movePhysicalCursor :: PhysicalSettings -> Maybe PhysicalWrap -> PhysicalCursor -> PhysicalCursor
movePhysicalCursor cfg region cursor = case endPhysicalWrap region cursor of
  PhysicalCursor st -> PhysicalCursor (nextColumn cfg st)

stepPhysicalCursor :: PhysicalSettings -> PhysicalCursor -> [FlowAt Sp] -> Either PhysicalFailure PhysicalCursor
stepPhysicalCursor cfg (PhysicalCursor st) flows = do
  checkPhysicalNotes cfg flows
  PhysicalCursor <$> placeAll cfg st flows

{- | Place a prefix with actual, newly composed lookahead, without placing
that lookahead or retaining any effects of its hypothetical placement.
-}
stepPhysicalPrefix :: PhysicalSettings -> PhysicalCursor -> [FlowAt Sp] -> [FlowAt Sp] -> Either PhysicalFailure PhysicalCursor
stepPhysicalPrefix cfg (PhysicalCursor st0) prefix following = do
  checkPhysicalNotes cfg prefix
  PhysicalCursor <$> go st0 prefix
  where
    go st [] = Right st
    go st (flow : rest) = do
      next <- placeNext cfg st flow (rest <> following)
      go next rest

physicalKeepAhead :: [FlowAt Sp] -> Maybe (Int, Int, [FlowAt Sp])
physicalKeepAhead = keepAhead

beginPhysicalWrap :: PhysicalSettings -> PhysicalCursor -> Int -> Sp -> [Data.Text.Text] -> [Golem.Syntax.SrcSpan] -> Either PhysicalFailure (PhysicalCursor, PhysicalWrap)
beginPhysicalWrap cfg (PhysicalCursor st) ident extent labels marks
  | extent > physicalCapacity cfg = Left (PhysicalFigureTooTall ident)
  | otherwise =
      let ready = fit cfg st extent
       in -- past the frames of wrap around it overlaps (root ADR 0456)
          case spotIn cfg ready ident (psUsed ready) extent of
            SpotAt start -> Right (PhysicalCursor (checkWaits (putSlot ready {psUsed = start} 0 (SWrapped ident) labels marks)), PhysicalWrap (psPage ready) (psColumn ready) (start + extent))
            SpotNone -> beginPhysicalWrap cfg (PhysicalCursor (nextColumn cfg ready)) ident extent labels marks
            -- left out: no exclusion, its side lines are set to the measure of the column
            SpotUnplaced -> Right (PhysicalCursor (checkWaits ready {psUnmet = psUnmet ready <> [UnplacedBlock ident]}), PhysicalWrap (psPage ready) (psColumn ready) (psUsed ready))

{- | Resolve the preceding holding group with the figure as its lookahead,
then open the exclusion at the exact committed anchor. The placeholder
is inspected by keep calculations but never placed twice.
-}
beginPhysicalWrapAfter :: PhysicalSettings -> PhysicalCursor -> [FlowAt Sp] -> Int -> Sp -> [Data.Text.Text] -> [Golem.Syntax.SrcSpan] -> Either PhysicalFailure (PhysicalCursor, PhysicalWrap)
beginPhysicalWrapAfter cfg (PhysicalCursor initialState) prefix ident extent labels marks = do
  checkPhysicalNotes cfg prefix
  go initialState (prefix <> [FWrapped ident extent labels marks []])
  where
    go st [] = beginPhysicalWrap cfg (PhysicalCursor st) ident extent labels marks
    go st [_] = beginPhysicalWrap cfg (PhysicalCursor st) ident extent labels marks
    go st (flow : rest) = do
      next <- placeNext cfg st flow rest
      go next rest

finishPhysicalCursor :: PhysicalSettings -> PhysicalCursor -> [PageOutAt Sp]
finishPhysicalCursor cfg (PhysicalCursor st) =
  let closed = close cfg (drainAll cfg st)
   in case reverse (psDone closed) of
        [] -> [PageOut 1 0 False [] [] [] [] [] (physicalColumns cfg) [] (physicalCapacity cfg) [] [] []]
        pages -> decorateSections (psSections closed) pages

initial :: PhysicalSettings -> PhysicalState
initial cfg = PhysicalState 1 0 (physicalColumns cfg) (physicalColumns cfg) 0 0 [] [] [] [] [] [] [] 0 [] 0 False [] [] [] [] Nothing [] [] 0 0 (physicalCapacity cfg) Nothing Nothing Map.empty Map.empty [] []

{- | The normal empty columns that a block sent on from a state comes to
(root ADR 0476): of its page, and of the next page when its master frame has
another extent (root ADR 0530).
-}
normalColumns :: PhysicalSettings -> PhysicalState -> [PhysicalState]
normalColumns cfg st = [(initial cfg) {psCapacity = extent} | extent <- psCapacity st : maybeToList (psNextCapacity st)]

-- | Whether a normal empty column, or a longer one the state is in, holds a line with the first line of its note.
firstRowFits :: PhysicalSettings -> PhysicalState -> LineBox -> Bool
firstRowFits cfg st line = pitchOf cfg line + (if any ((> 0) . nbLines) (lbNotes line) then physicalSeparator cfg + physicalPagePitch cfg else 0) <= max (physicalCapacity cfg) (limit cfg st)

limit :: PhysicalSettings -> PhysicalState -> Sp
limit _ st = psCapacity st + psAdjustment st

bodyMaxSp :: PhysicalSettings -> PhysicalState -> Sp
bodyMaxSp cfg st = min shortfallCap balanceCap
  where
    shortfallCap = case Map.lookup (psPage st) (psPageShortfall st) of
      Just d | d > 0 -> max 0 (limit cfg st - Sp (fromIntegral d * unSp (physicalPagePitch cfg)))
      _ -> limit cfg st
    balanceCap = case psBalanceHeight st of
      Just (p, fl, h)
        | psPage st == p && csFirstLine (psSet st) == fl -> min (limit cfg st) (fl + h)
      _ -> limit cfg st

bodyLimit :: PhysicalSettings -> PhysicalState -> Sp
bodyLimit cfg st = min (limit cfg st - psNotesUsed st) (bodyMaxSp cfg st)

room :: PhysicalSettings -> PhysicalState -> Sp
room cfg st = bodyLimit cfg st - psUsed st

empty :: PhysicalState -> Bool
empty st = null (psSlots st) && null (psNotes st) && psUsed st == csFirstLine (psSet st)

pitchOf :: PhysicalSettings -> LineBox -> Sp
pitchOf cfg line = Map.findWithDefault (physicalPagePitch cfg) (lbId line) (physicalPitches cfg)

-- A heading is allowed to occupy the top of an otherwise empty column
-- without making an impossible paragraph keep orphan the heading.
headingOnly :: PhysicalState -> Bool
headingOnly st = not (null (psSlots st)) && all (\case (_, SHeading {}) -> True; _ -> False) (psSlots st)

faceOf :: PhysicalSettings -> LineBox -> Sp
faceOf cfg line = Map.findWithDefault (physicalFontSize cfg) (lbId line) (physicalFaces cfg)

-- | A closed page records the physical start of each occupied box.
close :: PhysicalSettings -> PhysicalState -> PhysicalState
close cfg st
  | null (psSlots st) && null (psNotes st) = st
  | otherwise =
      let avail = limit cfg st - psNotesUsed st - psUsed st
          emptyLines = max 0 (fromInteger (unSp avail `div` unSp (physicalPagePitch cfg)))
          bodyH = max 0 (psUsed st - csFirstLine (psSet st))
       in st
            { psDone = page : psDone st,
              psUnmet = [],
              psColumnEmpties = (psPage st, emptyLines) : psColumnEmpties st,
              psColumnBodyHeight = (psPage st, bodyH) : psColumnBodyHeight st
            }
  where
    page = PageOut (psPage st) (psColumn st) False (psSlots st) (psNotes st) (psLabels st) (psMarks st) (psTables st) (psSet st) (psRules st) (limit cfg st) (psUnmet st) [] (psBoxes st)

nextColumn :: PhysicalSettings -> PhysicalState -> PhysicalState
nextColumn cfg st =
  let closed = close cfg st
      pageEnd = psColumn st + 1 >= csColumns (psSet st)
      newSet = if pageEnd then (psSet st) {csFirstLine = 0} else psSet st
      fresh =
        closed
          { psPage = psPage st + if pageEnd then 1 else 0,
            psColumn = if pageEnd then 0 else psColumn st + 1,
            psSet = newSet,
            psUsed = csFirstLine newSet,
            -- the next column of a set started on this page keeps the notes of the page clear (root ADR 0025)
            psNotesUsed = if pageEnd then 0 else psReserved st,
            psReserved = if pageEnd then 0 else psReserved st,
            psSlots = [],
            psNotes = [],
            psLabels = [],
            psMarks = [],
            -- the columns of a set started on the page end where its first does (root ADR 0441)
            psAdjustment = if pageEnd then 0 else psSetAdjustment st,
            psSetAdjustment = if pageEnd then 0 else psSetAdjustment st,
            -- the master frame of the next page (root ADR 0530)
            psCapacity = if pageEnd then fromMaybe (psCapacity st) (psNextCapacity st) else psCapacity st,
            psNextCapacity = if pageEnd then Nothing else psNextCapacity st,
            psPendingSpace = 0,
            psBlankActive = False,
            psTables = [],
            psBoxes = [],
            psRules = [],
            psJoin = Nothing
          }
   in keepBlank st (carryInto cfg (placeDeferred cfg (if pageEnd then placeTurned cfg fresh else fresh)))

nextPage :: PhysicalSettings -> PhysicalState -> PhysicalState
nextPage cfg st =
  let s = close cfg st
      set = (psSet st) {csFirstLine = 0}
   in keepBlank st (carryInto cfg (placeDeferred cfg (placeTurned cfg s {psPage = psPage st + 1, psColumn = 0, psSet = set, psUsed = 0, psNotesUsed = 0, psReserved = 0, psSetAdjustment = 0, psSlots = [], psNotes = [], psLabels = [], psMarks = [], psAdjustment = 0, psPendingSpace = 0, psBlankActive = False, psTables = [], psBoxes = [], psRules = [], psJoin = Nothing, psCapacity = fromMaybe (psCapacity st) (psNextCapacity st), psNextCapacity = Nothing})))

{- | A blank line still goes before the next block when figures sent on take the
top of the new column, for the block is then not at the top. Notes continued
alone leave the block at the top (golem-layout ADR 0025, root ADR 0211).
-}
keepBlank :: PhysicalState -> PhysicalState -> PhysicalState
keepBlank st next
  | psBlankActive st && not (null (psSlots next)) = next {psPendingSpace = psPendingSpace st, psBlankActive = True}
  | otherwise = next

-- | A turned figure waits for the next page, and the figures after it with it (golem-driver ADR 0034).
placeDeferred :: PhysicalSettings -> PhysicalState -> PhysicalState
placeDeferred cfg st = case psDeferred st of
  WaitingFigure ident extent labels marks : later -> case spotIn cfg st ident (psUsed st) extent of
    -- off the frames of wrap around (root ADR 0456)
    SpotAt v
      | v /= psUsed st || extent <= room cfg st -> placeDeferred cfg ((putSlot st {psUsed = v} extent (SFigure ident) labels marks) {psDeferred = later})
    SpotUnplaced -> placeDeferred cfg st {psDeferred = later, psUnmet = psUnmet st <> [UnplacedBlock ident]}
    _ -> st
  -- a split figure waits whole until its first part fits (root ADR 0623)
  WaitingSplit parts : later -> case parts of
    WaitingFigure ident extent _ _ : _
      | not (placeable ident extent) -> st
    _ -> placeParts cfg False st {psDeferred = later} parts
  _ -> st
  where
    placeable ident extent = case spotIn cfg st ident (psUsed st) extent of
      SpotAt v -> v /= psUsed st || extent <= room cfg st
      SpotUnplaced -> True
      SpotNone -> False

{- | The parts of a split figure, then the figures waiting after it (root
ADR 0623): nothing between two parts; a part in the column of the part
before it when it fits there, else at the top of the next column, the
rest of the column left empty. A part at the top of a column it does not
fit is placed there, as a figure in an empty column.
-}
placeParts :: PhysicalSettings -> Bool -> PhysicalState -> [Waiting] -> PhysicalState
placeParts cfg atTop st = \case
  [] -> placeDeferred cfg st
  parts@(WaitingFigure ident extent labels marks : more) -> case spotIn cfg st ident (psUsed st) extent of
    SpotAt v
      | atTop || v /= psUsed st || extent <= room cfg st -> placeParts cfg False (putSlot st {psUsed = v} extent (SFigure ident) labels marks) more
    SpotUnplaced -> placeParts cfg atTop st {psUnmet = psUnmet st <> [UnplacedBlock ident]} more
    SpotNone
      | atTop -> placeParts cfg False (putSlot st extent (SFigure ident) labels marks) more
    _ -> placeParts cfg True ((nextColumn cfg st {psDeferred = []}) {psDeferred = psDeferred st}) parts
  _ : more -> placeParts cfg atTop st more

{- | The place of the least part of extent @extent@ of the block @ident@
from position @u@ of the column (root ADR 0456): there without an area of
the frames of wrap around it overlaps; past them when it fits there, as at
the top of a column, without the space before it; left out of an empty
column that it fits without the frames but past them not, and there as
before in one it does not fit without them either; elsewhere, in a later
column.
-}
spotIn :: PhysicalSettings -> PhysicalState -> Int -> Sp -> Sp -> Spot Sp
spotIn cfg st ident u extent
  | v == u = SpotAt u
  | fitsAt v = SpotAt v
  | empty st = if fitsAt u then SpotUnplaced else SpotAt u
  | otherwise = SpotNone
  where
    v = clearFrom (physicalAvoid cfg (psPage st) (psColumn st) (psSet st) ident) u extent
    fitsAt w = extent <= bodyLimit cfg st - w

{- | The turned figures waiting at the start of a new page each take a page
of their own, without notes; the notes carried go on to the next page of
text (golem-driver ADR 0034).
-}
placeTurned :: PhysicalSettings -> PhysicalState -> PhysicalState
placeTurned cfg st = case psDeferred st of
  WaitingTurned ident labels marks : later ->
    let page = PageOut (psPage st) 0 False [(0, SPageFigure ident)] [] labels marks [] (psSet st) [] (limit cfg st) [] [] []
     in placeTurned cfg st {psDone = page : psDone st, psPage = psPage st + 1, psDeferred = later}
  -- a figure across a spread on an even page and the page after it; on an odd page it waits (root ADR 0509)
  WaitingSpread ident labels marks : later | even (psPage st) -> placeTurned cfg (spreadPages cfg st ident labels marks) {psDeferred = later}
  _ -> st

-- | The two pages of a figure across a spread (root ADR 0509): its halves, the labels and marks with the first.
spreadPages :: PhysicalSettings -> PhysicalState -> Int -> [Data.Text.Text] -> [Golem.Syntax.SrcSpan] -> PhysicalState
spreadPages cfg st ident labels marks =
  let page n i ls ms = PageOut n 0 False [(0, SPageFigure i)] [] ls ms [] (psSet st) [] (limit cfg st) [] [] []
   in st {psDone = page (psPage st + 1) (ident + 1) [] [] : page (psPage st) ident labels marks : psDone st, psPage = psPage st + 2}

-- | The page before is the page of a turned figure (golem-driver ADR 0039).
afterTurned :: PhysicalState -> Bool
afterTurned st = case psDone st of
  page : _ -> poNumber page == psPage st - 1 && any (\case (_, SPageFigure _) -> True; _ -> False) (poSlots page)
  [] -> False

carryInto :: PhysicalSettings -> PhysicalState -> PhysicalState
carryInto cfg st
  | null (psCarry st) = st
  | otherwise =
      let available = limit cfg st - psUsed st - psNotesUsed st - physicalSeparator cfg
          count = max 0 (fromInteger (unSp available `div` unSp (physicalPagePitch cfg)))
          (shown, remaining) = splitCarried count (psCarry st)
          extent = physicalSeparator cfg + fromIntegral (sum [n | (_, _, n) <- shown]) * physicalPagePitch cfg
       in st {psNotes = shown, psCarry = remaining, psNotesUsed = psNotesUsed st + (if null shown then 0 else extent)}

{- | The continued notes take the room that @page-lines has added to the
column, in their order, before any later note, leaving nothing for the
text, as 'carryInto' (root ADR 0444). What does not fit goes on.
-}
drainCarried :: PhysicalSettings -> PhysicalState -> PhysicalState
drainCarried cfg st
  | null (psCarry st) || null shown = st
  | otherwise =
      st
        { psNotes = foldl' joinPart (psNotes st) shown,
          psCarry = remaining,
          psNotesUsed = psNotesUsed st + separator + fromIntegral (sum [n | (_, _, n) <- shown]) * physicalPagePitch cfg
        }
  where
    separator = if psNotesUsed st == 0 then physicalSeparator cfg else 0
    available = room cfg st - separator
    count = max 0 (fromInteger (unSp available `div` unSp (physicalPagePitch cfg)))
    (shown, remaining) = splitCarried count (psCarry st)
    -- a part after the part before it of the same note joins it
    joinPart parts part@(i, from, len) = case reverse parts of
      (j, from', len') : before | j == i && from' + len' == from -> reverse before <> [(j, from', len' + len)]
      _ -> parts <> [part]

splitCarried :: Int -> [(NoteId, Int, Int)] -> ([(NoteId, Int, Int)], [(NoteId, Int, Int)])
splitCarried _ [] = ([], [])
splitCarried room' allNotes@((ident, offset, count) : rest)
  | room' <= 0 = ([], allNotes)
  | count <= room' = let (a, b) = splitCarried (room' - count) rest in ((ident, offset, count) : a, b)
  | otherwise = ([(ident, offset, room')], (ident, offset + room', count - room') : rest)

{- | Move a pending boundary space together with its next block. If it does
not fit, the new column starts with the block and drops that space.
-}
fit :: PhysicalSettings -> PhysicalState -> Sp -> PhysicalState
fit cfg st amount
  | empty st && amount <= room cfg st = dropAtTop st
  | empty st && psAdjustment st < 0 = dropAtTop (nextColumn cfg st)
  | amount + psPendingSpace st <= room cfg st = (if psBlankActive st then st else reported st) {psUsed = psUsed st + psPendingSpace st, psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
  | empty st = dropAtTop st
  | psBlankActive st = fit cfg (nextColumn cfg st) amount
  | otherwise = dropAtTop (nextColumn cfg st)
  where
    dropAtTop current = (reported current) {psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
    reported current = current {psUnmet = psUnmet current <> map DroppedBlank (psBlankSpans current)}

putSlot :: PhysicalState -> Sp -> Slotted -> [Data.Text.Text] -> [Golem.Syntax.SrcSpan] -> PhysicalState
putSlot st extent slot labels marks =
  st {psSlots = psSlots st <> [(psUsed st, slot)], psUsed = psUsed st + extent, psLabels = psLabels st <> labels, psMarks = psMarks st <> marks}

{- | The first line of a note must reserve its separator once. A note's
unplaced suffix remains in line counts so its continuation is exact.
-}
putLine :: PhysicalSettings -> PhysicalState -> LineBox -> Either PhysicalFailure PhysicalState
putLine = putLineWithReserve False

putLineWithReserve :: Bool -> PhysicalSettings -> PhysicalState -> LineBox -> Either PhysicalFailure PhysicalState
putLineWithReserve allowNoteContinuation cfg st line = do
  let pitch = pitchOf cfg line
      notes = lbNotes line
      noteCount = sum (map nbLines notes)
      separator = if noteCount > 0 && psNotesUsed st == 0 then physicalSeparator cfg else 0
      available = limit cfg st - psUsed st - pitch - psNotesUsed st - separator
      noteRoom = max 0 (fromIntegral (max 0 (unSp available `div` unSp (physicalPagePitch cfg))))
      (shown, carry) = splitNotes noteRoom notes
      shownCount = sum [n | (_, _, n) <- shown]
      noteLength = fromIntegral shownCount * physicalPagePitch cfg
  if pitch > physicalCapacity cfg
    then Left (PhysicalLineTooTall (lbId line))
    else
      if noteCount > 0 && null shown && empty st && not allowNoteContinuation && pitch + separator + physicalPagePitch cfg > limit cfg st
        then case notes of
          firstNote : _ -> Left (PhysicalFootnoteTooTall (nbId firstNote))
          [] -> Right st
        else
          Right
            ( (putSlot st pitch (SLine (lbId line)) (lbLabels line) (lbMarks line))
                { psNotesUsed = psNotesUsed st + (if null shown then 0 else separator) + noteLength,
                  psNotes = psNotes st <> shown,
                  psCarry = psCarry st <> carry
                }
            )

splitNotes :: Int -> [NoteBody] -> ([(NoteId, Int, Int)], [(NoteId, Int, Int)])
splitNotes = go
  where
    go _ [] = ([], [])
    go capacity (NoteBody ident count : rest)
      | count <= capacity = let (a, b) = go (capacity - count) rest in ((ident, 0, count) : a, b)
      | capacity > 0 = ([(ident, 0, capacity)], (ident, capacity, count - capacity) : [(nbId x, 0, nbLines x) | x <- rest])
      | otherwise = ([], (ident, 0, count) : [(nbId x, 0, nbLines x) | x <- rest])

-- | Number of consecutive lines whose boxes and newly referenced notes fit.
fitting :: PhysicalSettings -> PhysicalState -> [LineBox] -> Int
fitting cfg st = go 0 (psUsed st + if empty st then 0 else psPendingSpace st) (psNotesUsed st)
  where
    lim = limit cfg st
    bm = bodyMaxSp cfg st
    sep0 = physicalSeparator cfg
    pitch0 = physicalPagePitch cfg
    go !n !_ !_ [] = n
    go !n !used !notesUsed (line : rest) =
      let pitch = pitchOf cfg line
          notes = sum (map nbLines (lbNotes line))
          sep = if notes > 0 && notesUsed == 0 then sep0 else 0
          used' = used + pitch
          notes' = notesUsed + sep + fromIntegral notes * pitch0
       in if used' + notes' <= lim && used' <= bm
            then go (n + 1) used' notes' rest
            else n

fittingWrapped :: PhysicalSettings -> PhysicalState -> Sp -> [LineBox] -> Int
fittingWrapped cfg st figureEnd = go 0 (psUsed st) (psNotesUsed st)
  where
    lim = limit cfg st
    sep0 = physicalSeparator cfg
    pitch0 = physicalPagePitch cfg
    wrappedBefore = physicalWrappedBefore cfg
    go !n !_ !_ [] = n
    go !n !used !notesUsed (line : rest) =
      let gap = Map.findWithDefault 0 (lbId line) wrappedBefore
          notes = sum (map nbLines (lbNotes line))
          separator = if notes > 0 && notesUsed == 0 then sep0 else 0
          used' = used + gap + pitchOf cfg line
       in if max figureEnd used' + notesUsed + (if notes > 0 then separator + pitch0 else 0) <= lim
            then
              let available = lim - max figureEnd used' - notesUsed - separator
                  fittingNotes = max 0 (min notes (fromInteger (unSp available `div` unSp pitch0)))
                  notes' = notesUsed + (if fittingNotes == 0 then 0 else separator + fromIntegral fittingNotes * pitch0)
               in go (n + 1) used' notes' rest
            else n

putWrappedLine :: PhysicalSettings -> Sp -> PhysicalState -> LineBox -> Either PhysicalFailure PhysicalState
putWrappedLine cfg figureEnd st line = do
  let reserve = max 0 (figureEnd - psUsed st - pitchOf cfg line)
      adjusted = st {psAdjustment = psAdjustment st - reserve}
  placed <- putLine cfg adjusted line
  pure placed {psAdjustment = psAdjustment st}

placeWrappedOverflow :: PhysicalSettings -> PhysicalState -> [LineBox] -> Either PhysicalFailure PhysicalState
placeWrappedOverflow _ st [] = Right st
placeWrappedOverflow cfg st (line : rest) = do
  let gap = if empty st then 0 else Map.findWithDefault 0 (lbId line) (physicalWrappedBefore cfg)
      withGap = st {psPendingSpace = psPendingSpace st + gap}
      ready = if fitting cfg withGap [line] == 0 && not (empty st) then nextColumn cfg st else st
      readyGap = ready {psPendingSpace = psPendingSpace ready + if empty ready then 0 else gap}
      atLine = fit cfg readyGap (pitchOf cfg line)
  placed <- putLine cfg atLine line
  placeWrappedOverflow cfg placed rest

splitAtBreak :: Keep -> Bool -> Int -> Int -> Int
splitAtBreak keep isStart total count
  | count >= total = count
  | kAll keep = 0
  | otherwise =
      let widow = if total - count < kLast keep then max 0 (total - kLast keep) else count
       in if isStart && widow > 0 && widow < kFirst keep then 0 else widow

{- | A verse line is kept whole when it fits; the keep counts verse lines,
rather than the wrapped display rows inside each verse line.
-}
placeStanza :: PhysicalSettings -> Keep -> PhysicalState -> [[LineBox]] -> Either PhysicalFailure PhysicalState
placeStanza cfg keep0 st0 vs0 =
  placeStanzaStep Nothing cfg keep0 True st0 vs0
    >>= either (const (Left (PhysicalLineTooTall 0))) Right . either (const (Right st0)) Right

placeStanzaStep :: Maybe Int -> PhysicalSettings -> Keep -> Bool -> PhysicalState -> [[LineBox]] -> Either PhysicalFailure (Either (PhysicalState, Keep, Bool, [[LineBox]]) PhysicalState)
placeStanzaStep targetP cfg = go
  where
    stepCol kp st' isStart' vs' =
      let next = nextColumn cfg st'
       in case targetP of
            Just tp | psPage next > tp -> Right (Left (next, kp, isStart', vs'))
            _ -> go kp isStart' next vs'
    go _ _ st [] = Right (Right st)
    go keep start st verses@(firstVerse : remainingVerses) = do
      let count = fitting cfg st (concat verses)
          whole = length (takeWhile (<= count) (drop 1 (scanl (+) 0 (map length verses))))
          selected = splitAtBreak keep start (length verses) whole
          emptyish = empty st || (headingOnly st && count > 0)
          firstLine = safeHead firstVerse
          required = if start then maybe 0 (hardPrefixRows cfg . lbId) firstLine else 0
          -- the verse lines of the initial rows: more than one for a paragraph with tall formulas
          initialVerses = take (1 + length (takeWhile (< required) (drop 1 (scanl (+) 0 (map length verses))))) verses
          initialRows = concat initialVerses
      if length initialVerses > 1 && whole < length initialVerses && (count > 0 || maybe False (firstRowFits cfg st) firstLine)
        then
          if empty st && all (\column -> fitting cfg column initialRows < length initialRows) (normalColumns cfg st)
            then Left (hardPrefixFailure cfg (maybe 0 lbId firstLine))
            else stepCol keep st start verses
        else
          if kAll keep && start && whole < length verses
            then
              if empty st || headingOnly st
                then go (keep {kAll = False}) start (st {psUnmet = psUnmet st <> [SplitKept (maybe 0 lbId (safeHead firstVerse))]}) verses
                else stepCol keep st start verses
            else
              if selected == 0 && not emptyish
                then stepCol keep st start verses
                else
                  if selected == 0 && whole > 0
                    then do
                      let firstId = maybe 0 lbId (safeHead firstVerse)
                          short =
                            [ShortPart FirstPart firstId (kFirst keep) whole | start, whole < kFirst keep]
                              <> [ShortPart LastPart firstId (kLast keep) (length verses - whole) | length verses - whole < kLast keep]
                      placed <- placeLines cfg defaultKeep start st (concat (take whole verses))
                      let warned = placed {psUnmet = psUnmet placed <> short}
                      if whole == length verses
                        then Right (Right warned)
                        else stepCol keep warned False (drop whole verses)
                    else
                      if selected == 0
                        then do
                          placed <- placeLines cfg defaultKeep True st firstVerse
                          go keep False placed remainingVerses
                        else do
                          placed <- placeLines cfg (Keep 1 1 False) start st (concat (take selected verses))
                          if selected == length verses
                            then Right (Right placed)
                            else stepCol keep placed False (drop selected verses)

{- | Trial only the next part. A caller may rebreak the unconsumed source
items after a move, using the new physical column's available width.
-}
trialParagraphPart :: PhysicalSettings -> Maybe PhysicalWrap -> Keep -> Bool -> PhysicalCursor -> [LineBox] -> Either PhysicalFailure PhysicalPart
trialParagraphPart cfg region = trialParagraphPartLimit cfg region Nothing

{- | A finite local prefix restriction lets the composer retain a widow
after the remaining source is rebroken at a wider column. The ordinary
paginator passes no restriction and retains its original decisions.
-}
trialParagraphPartLimit :: PhysicalSettings -> Maybe PhysicalWrap -> Maybe Int -> Keep -> Bool -> PhysicalCursor -> [LineBox] -> Either PhysicalFailure PhysicalPart
trialParagraphPartLimit cfg region prefixLimit keep0 start0 cursor0 rows0 = do
  checkPhysicalNotes cfg [FParagraph keep0 rows0]
  go keep0 start0 cursor0 rows0
  where
    fittingHere st rows
      | activeWrapEnd region st == 0 = fitting cfg st rows
      | otherwise =
          let end = activeWrapEnd region st
              lim = limit cfg st
              sep0 = physicalSeparator cfg
              pitch0 = physicalPagePitch cfg
              goFit !n !_ !_ [] = n
              goFit !n !used !notesUsed (line : rest) =
                let used' = used + pitchOf cfg line
                    notes = sum (map nbLines (lbNotes line))
                    separator = if notes > 0 && notesUsed == 0 then sep0 else 0
                    notes' = notesUsed + separator + fromIntegral notes * pitch0
                 in if max end used' + notes' <= lim
                      then goFit (n + 1) used' notes' rest
                      else n
           in goFit 0 (psUsed st + if empty st then 0 else psPendingSpace st) (psNotesUsed st) rows
    go keep _ cursor [] = Right (PhysicalPlaced 0 cursor keep)
    go keep start cursor@(PhysicalCursor st) rows@(firstLine : _) = do
      let total = length rows
          count = fittingHere st rows
          required = if start then hardPrefixRows cfg (lbId firstLine) else 0
          normal = map (\column -> fitting cfg column rows) (normalColumns cfg st)
          kept = splitAtBreak keep start total count
          -- the widow line kept would split the initial rows, which are not split for it (root ADR 0476 I1)
          splitsInitial = kept > 0 && kept < required
          selected = maybe id min prefixLimit (if splitsInitial then 0 else kept)
          emptyish = empty st || (headingOnly st && count > 0)
          -- a normal empty column keeps both the initial rows and the widow line
          betterLater = splitsInitial && any ((>= required) . splitAtBreak keep start total) normal
          move = Right (PhysicalMoved (movePhysicalCursor cfg region cursor) keep)
      if pitchOf cfg firstLine > physicalCapacity cfg
        then Left (PhysicalLineTooTall (lbId firstLine))
        else
          if count < required && (count > 0 || firstRowFits cfg st firstLine)
            then
              if empty st && activeWrapEnd region st == 0 && all (< required) normal
                then Left (hardPrefixFailure cfg (lbId firstLine))
                else move
            else
              if kAll keep && start && count < total
                then
                  if empty st || headingOnly st
                    then go (keep {kAll = False}) start (PhysicalCursor st {psUnmet = psUnmet st <> [SplitKept (lbId firstLine)]}) rows
                    else move
                else
                  if (empty st && psAdjustment st < 0 && count == 0) || (selected == 0 && not emptyish) || betterLater
                    then move
                    else do
                      let takeCount = if selected == 0 then max 1 count else selected
                          here = take takeCount rows
                          forced = selected == 0 && emptyish && takeCount < total
                          short =
                            [ShortPart FirstPart (lbId firstLine) (kFirst keep) takeCount | forced, start, takeCount < kFirst keep]
                              <> [ShortPart LastPart (lbId firstLine) (kLast keep) (total - takeCount) | forced, total - takeCount < kLast keep]
                          ready = fit cfg st (sum (map (pitchOf cfg) here))
                          put s line = if activeWrapEnd region s > 0 then putWrappedLine cfg (activeWrapEnd region s) s line else putLine cfg s line
                      placed <- foldl' (\acc line -> acc >>= \s -> put s line) (Right ready) here
                      Right (PhysicalPlaced takeCount (PhysicalCursor placed {psUnmet = psUnmet placed <> short}) keep)

placeLines :: PhysicalSettings -> Keep -> Bool -> PhysicalState -> [LineBox] -> Either PhysicalFailure PhysicalState
placeLines cfg keep0 start0 st0 rows0 = do
  res <- placeLinesStep Nothing cfg keep0 start0 st0 rows0
  case res of
    Right st -> Right st
    Left (st, _, _, _) -> Right st

placeLinesStep :: Maybe Int -> PhysicalSettings -> Keep -> Bool -> PhysicalState -> [LineBox] -> Either PhysicalFailure (Either (PhysicalState, Keep, Bool, [LineBox]) PhysicalState)
placeLinesStep targetP cfg keep0 start0 st0 = go keep0 start0 (PhysicalCursor st0)
  where
    go _ _ (PhysicalCursor st) [] = Right (Right st)
    go keep start cursor rows = do
      part <- trialParagraphPart cfg Nothing keep start cursor rows
      case part of
        PhysicalMoved next relaxed -> go relaxed start next rows
        PhysicalPlaced count next@(PhysicalCursor placed) relaxed ->
          if count == length rows
            then Right (Right placed)
            else
              let PhysicalCursor moved = movePhysicalCursor cfg Nothing next
                  remRows = drop count rows
               in case targetP of
                    Just tp | psPage moved > tp -> Right (Left (moved, relaxed, False, remRows))
                    _ -> go relaxed False (PhysicalCursor moved) remRows

checkPhysicalNotes :: PhysicalSettings -> [FlowAt Sp] -> Either PhysicalFailure ()
checkPhysicalNotes cfg flows = do
  let impossibleNote = physicalSeparator cfg + physicalPagePitch cfg > physicalCapacity cfg
      notes = [nbId n | line <- concatMap flowLines flows, n <- lbNotes line]
  case (impossibleNote, notes) of
    (True, n : _) -> Left (PhysicalFootnoteTooTall n)
    _ -> Right ()

paginatePhysical :: PhysicalSettings -> [FlowAt Sp] -> Either PhysicalFailure [PageOutAt Sp]
paginatePhysical cfg flows = do
  checkPhysicalNotes cfg flows
  final <- placeAll cfg (initial cfg) flows
  pure (finishPhysicalCursor cfg (PhysicalCursor final))

{- | Like 'paginatePhysical', balancing column heights on pages where a
multi-column flow ends when @balance@ is 'True' (root ADR 0654).
-}
paginatePhysicalBalanced :: Bool -> PhysicalSettings -> [FlowAt Sp] -> Either PhysicalFailure [PageOutAt Sp]
paginatePhysicalBalanced = paginatePhysicalBalancedWith Map.empty

paginatePhysicalBalancedWith :: Map Int Int -> Bool -> PhysicalSettings -> [FlowAt Sp] -> Either PhysicalFailure [PageOutAt Sp]
paginatePhysicalBalancedWith shortfalls balance cfg flows
  | not balance && Map.null shortfalls = paginatePhysical cfg flows
  | otherwise = do
      checkPhysicalNotes cfg flows
      let initSt = (initial cfg) {psPageShortfall = shortfalls}
      (final0, checkpoints, closedByBreak) <- placeAllTracked cfg Map.empty Set.empty initSt flows
      let closed = close cfg (drainAll cfg final0)
          rawPages = case reverse (psDone closed) of
            [] -> [PageOut 1 0 False [] [] [] [] [] (physicalColumns cfg) [] (physicalCapacity cfg) [] [] []]
            pages -> pages
          heights = collectFlowHeightsFree flows
          groups = groupBy (\a b -> pageGroupKeySp a == pageGroupKeySp b) rawPages
          lastKey = case reverse groups of
            ((c : _) : _) -> Just (pageGroupKeySp c)
            _ -> Nothing
          balancedGroups = if balance then map (balancePhysicalGroup cfg heights checkpoints closedByBreak lastKey) groups else groups
      pure (decorateSections (psSections closed) (concat balancedGroups))

{- | Like 'paginatePhysicalBalanced', optimizing page breaks per interval
by dynamic programming when 'pocMode' is 'PageBreakOptimal' and
'pocShortfall' > 0 (root ADR 0655).
-}
paginatePhysicalOpt :: PageOptConfig -> Bool -> PhysicalSettings -> [FlowAt Sp] -> Either PhysicalFailure [PageOutAt Sp]
paginatePhysicalOpt optCfg balance cfg flows
  | pocMode optCfg == PageBreakGreedy || pocShortfall optCfg <= 0 =
      paginatePhysicalBalanced balance cfg flows
  | otherwise = do
      checkPhysicalNotes cfg flows
      let intervals = splitIntervals (physicalColumns cfg) flows
          goIntervals stAcc sfAcc [] = Right (stAcc, sfAcc)
          goIntervals stAcc sfAcc ((ivFlows, hasMore) : moreIvs) = do
            winner <- solveFreeInterval cfg optCfg hasMore stAcc ivFlows
            let sfAcc' = foldl' (\m (p, d) -> if d > 0 then Map.insert p d m else m) sfAcc (dpShortfallsRev winner)
                (stAcc', _, _) = dpState winner
            goIntervals stAcc' sfAcc' moreIvs
      (_, shortfalls) <- goIntervals (initial cfg) Map.empty intervals
      paginatePhysicalBalancedWith shortfalls balance cfg flows

pageGroupKeySp :: PageOutAt Sp -> (Int, Sp)
pageGroupKeySp p = (poNumber p, csFirstLine (poColumnSet p))

placeAllTracked ::
  PhysicalSettings ->
  Map (Int, Sp) (PhysicalState, [FlowAt Sp]) ->
  Set (Int, Sp) ->
  PhysicalState ->
  [FlowAt Sp] ->
  Either PhysicalFailure (PhysicalState, Map (Int, Sp) (PhysicalState, [FlowAt Sp]), Set (Int, Sp))
placeAllTracked cfg cps closed st [] =
  let keyBefore = (psPage st, csFirstLine (psSet st))
      cps' = Map.insertWith (\_ old -> old) keyBefore (st, []) cps
      settled = drainCarry cfg st
      cps'' =
        if (psPage settled, csFirstLine (psSet settled)) /= keyBefore
          then Map.insertWith (\_ old -> old) (psPage settled, csFirstLine (psSet settled)) (st, []) cps'
          else cps'
   in Right (settled, cps'', closed)
placeAllTracked cfg cps closed st allFlows@(flow : rest) = do
  let keyBefore = (psPage st, csFirstLine (psSet st))
      cps' = Map.insertWith (\_ old -> old) keyBefore (st, allFlows) cps
  next <- placeNext cfg st flow rest
  let keyAfter = (psPage next, csFirstLine (psSet next))
      cps'' =
        if keyAfter /= keyBefore
          then Map.insertWith (\_ old -> old) keyAfter (st, allFlows) cps'
          else cps'
      closed' =
        if psPage next > psPage st && closedPageByBreakPhysical flow
          then Set.insert keyBefore closed
          else closed
  placeAllTracked cfg cps'' closed' next rest

closedPageByBreakPhysical :: FlowAt Sp -> Bool
closedPageByBreakPhysical = \case
  FBreak BreakPage -> True
  FBreak BreakRecto -> True
  FBreak BreakVerso -> True
  FSection _ BreakPage -> True
  FSection _ BreakRecto -> True
  FSection _ BreakVerso -> True
  FHeading _ True _ _ -> True
  FSwitchColumns {} -> True
  FSetColumns {} -> True
  FRestoreColumns -> True
  _ -> False

placeAllUntilSp :: PhysicalSettings -> (Int, Sp) -> PhysicalState -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
placeAllUntilSp cfg target@(targetP, targetFl) st flows
  | psPage st > targetP || (psPage st == targetP && csFirstLine (psSet st) > targetFl) = Right (close cfg st)
  | otherwise = case flows of
      [] -> Right (close cfg (drainAll cfg st))
      (flow : rest) -> do
        next <- placeNext cfg st flow rest
        placeAllUntilSp cfg target next rest

collectFlowHeightsFree :: [FlowAt Sp] -> Map Int Sp
collectFlowHeightsFree = Map.fromList . concatMap go
  where
    go (FFigure i n _ _) = [(i, n)]
    go (FSplitFigure parts) = concatMap go parts
    go (FWrapped i n _ _ _) = [(i, n)]
    go (FHeading _ _ n (l : _)) = [(lbId l, n)]
    go (FBookPart _ _ _ _ body) = concatMap go body
    go (FBoxed _ _ _ body) = concatMap go body
    go _ = []

balancePhysicalGroup ::
  PhysicalSettings ->
  Map Int Sp ->
  Map (Int, Sp) (PhysicalState, [FlowAt Sp]) ->
  Set (Int, Sp) ->
  Maybe (Int, Sp) ->
  [PageOutAt Sp] ->
  [PageOutAt Sp]
balancePhysicalGroup _ _ _ _ _ [] = []
balancePhysicalGroup cfg heights checkpoints closedByBreak lastKey origCols@(firstCol : _)
  | cols < 2 = origCols
  | any poBlank origCols = origCols
  | any isTurnedSlot origCols = origCols
  | not isTarget = origCols
  | otherwise = case Map.lookup key checkpoints of
      Nothing -> origCols
      Just (cpSt, cpFlows) ->
        fromMaybe origCols $ listToMaybe [newCols | h <- candidates, Just newCols <- [tryBalancePhysical cfg key origCols cpSt cpFlows h]]
  where
    key@(_, fl) = pageGroupKeySp firstCol
    cols = csColumns (poColumnSet firstCol)
    isTurnedSlot c = any (\case (_, SPageFigure _) -> True; _ -> False) (poSlots c)
    isTarget = Set.member key closedByBreak || Just key == lastKey
    capVal = maximum (map poLines origCols) - fl
    slotExt (SLine i) = Map.findWithDefault (physicalPagePitch cfg) i (physicalPitches cfg)
    slotExt (SFigure i) = Map.findWithDefault 0 i heights
    slotExt (SWrapped i) = Map.findWithDefault 0 i heights
    slotExt (SHeading i _) = Map.findWithDefault 0 i heights
    slotExt (SCode _ _ g) = fromIntegral g * physicalPagePitch cfg
    slotExt (SPageFigure _) = 0
    ends =
      [ pos + slotExt s - fl
      | c <- origCols,
        (pos, s) <- poSlots c
      ]
    origMaxH = maximum (0 : ends)
    candidates = nub (sort [e | e <- ends, e > 0, e < min capVal origMaxH])

tryBalancePhysical :: PhysicalSettings -> (Int, Sp) -> [PageOutAt Sp] -> PhysicalState -> [FlowAt Sp] -> Sp -> Maybe [PageOutAt Sp]
tryBalancePhysical cfg target@(p, fl) origCols cpSt cpFlows h =
  case placeAllUntilSp cfg target (cpSt {psBalanceHeight = Just (p, fl, h)}) cpFlows of
    Left _ -> Nothing
    Right resSt ->
      let newCols = [c | c <- reverse (psDone resSt), pageGroupKeySp c == target]
          origUnmets = concatMap poUnmet origCols
          newUnmets = concatMap poUnmet newCols
          colsLimit = case origCols of
            (c : _) -> csColumns (poColumnSet c)
            [] -> 0
          sameElements =
            not (null newCols)
              && length newCols <= colsLimit
              && physicalSig origCols == physicalSig newCols
              && all (`elem` origUnmets) newUnmets
       in if sameElements then Just newCols else Nothing

physicalSig :: [PageOutAt Sp] -> ([Slotted], [(NoteId, Int)], [Int], [Int], [PlacedRule], [Data.Text.Text], [Golem.Syntax.SrcSpan])
physicalSig ps =
  ( concatMap (map snd . poSlots) ps,
    Map.toAscList $ Map.fromListWith (+) [(nid, len) | c <- ps, (nid, _, len) <- poFootnotes c],
    Map.keys (Map.fromList [(tsTable t, ()) | c <- ps, t <- poTables c]),
    Map.keys (Map.fromList [(bsBox b, ()) | c <- ps, b <- poBoxes c]),
    concatMap poRules ps,
    concatMap poLabels ps,
    concatMap poMarks ps
  )

decorateSections :: [(Int, Int)] -> [PageOutAt Sp] -> [PageOutAt Sp]
decorateSections starts = go Nothing
  where
    go _ [] = []
    go previous (page : rest)
      | previous == Just (poNumber page) = page : go previous rest
      | otherwise = page {poSections = [ident | (ident, number) <- starts, number == poNumber page]} : go (Just (poNumber page)) rest

drainCarry :: PhysicalSettings -> PhysicalState -> PhysicalState
drainCarry cfg st
  | null (psCarry st) && null (psDeferred st) = st
  | otherwise = drainCarry cfg (nextColumn cfg st)

{- | The end of the flows. Only figures can follow the blank lines left, and they
start the next column, so the blank lines are dropped there (golem-layout ADR 0026).
-}
drainAll :: PhysicalSettings -> PhysicalState -> PhysicalState
drainAll cfg st
  | null (psBlankSpans st) = drainCarry cfg st
  | null (psDeferred st) = drainCarry cfg (dropped cleared)
  | otherwise = drainCarry cfg (dropped (nextColumn cfg cleared))
  where
    cleared = st {psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
    dropped s = s {psUnmet = psUnmet s <> map DroppedBlank (psBlankSpans st)}

placeAll :: PhysicalSettings -> PhysicalState -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
placeAll _ st [] = Right st
placeAll cfg st (flow : rest) = do
  next <- placeNext cfg st flow rest
  placeAll cfg next rest

placeNext :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
-- the lines of the master frame of the pages after it (root ADR 0530)
placeNext cfg st (FMaster k) _ = Right (masterExtent cfg st k)
-- a column is as long as the master frame of its page (root ADR 0530)
placeNext cfg0 st0 flow rest = do
  let cfg = cfg0 {physicalCapacity = psCapacity st0}
      -- the figures waiting go before a heading, the rest of the column left empty (root ADR 0652)
      st = if headingFlow flow then flushWaiting cfg st0 else st0
  let afterBlank = if occupies flow && not (mayWait flow) then blankFits cfg (flow : rest) st else st
      before = case flow of
        FRuled {} -> afterBlank
        _ -> afterBlank {psJoin = Nothing}
  placed <- case (flow, keepAhead rest) of
    (FParagraph keep lines', Just (lastCount, firstCount, later)) -> placeWithNext cfg keep True before lines' lastCount firstCount later
    (FContinued keep lines', Just (lastCount, firstCount, later)) -> placeWithNext cfg keep False before lines' lastCount firstCount later
    (FStanza keep verses, Just (lastCount, firstCount, later)) -> placeStanzaWithNext cfg keep before verses lastCount firstCount later
    (FNoBreak span', _) -> Right (waitForPrior (UnmetNoBreak span') (followingRows 0 rest) before)
    (FNoBreakLines span' n, _) | n > 0 -> Right (waitForPrior (UnmetNoBreak span') (followingRows 0 rest) before)
    (FKeepNext span' n, _) -> Right (waitForPrior (UnmetKeepNext span') (followingRows n rest) before)
    (FDefTerm lines', _)
      -- the first description line is kept by the book part's unit (root ADR 0401)
      | isJust (physicalRetention cfg) -> placeLines cfg (Keep 1 1 False) True before lines'
    (FDefTerm lines', _) ->
      let extent = sum (map (pitchOf cfg) lines')
          ready = keepFollowing cfg False before extent lines' rest
       in placeLines cfg defaultKeep True ready lines'
    (FHeading _ recto extent lines', _) ->
      let ready = if recto then parityStart cfg odd before else keepFollowing cfg True before extent lines' rest
       in placeHeading cfg ready (maybe 0 lbId (safeHead lines')) extent lines'
    (ruled@FRuled {}, _) -> placeRuledKeeping cfg before ruled rest
    -- the spaces before a switch from a set of one column add up, held until it (root ADR 0819)
    (FSpace n, _) | held -> Right before {psPendingSpace = psPendingSpace before + max 0 n}
    (FBlank span' n, _) | held -> Right before {psPendingSpace = psPendingSpace before + linesSp n (physicalPagePitch cfg), psBlankActive = True, psBlankSpans = psBlankSpans before <> [span' | n > 0]}
    -- they go with the switch to the column that a need-lines sends it to
    (FNeedLines {}, _) | held -> (\s -> s {psPendingSpace = psPendingSpace before, psBlankActive = psBlankActive before}) <$> placeFlow cfg before flow
    _ | Just set <- switchedSet flow -> placeFlow cfg (spaceBeforeSwitch cfg before set rest) flow
    _ -> placeFlow cfg before flow
  -- the space before a figure that waits is not between it and the switch
  pure (if occupies flow then checkWaits (if held then withoutSpace placed else placed) else placed)
  where
    held = csColumns (psSet st0) == 1 && switchAhead rest

-- | A figure that waits when it does not fit, without a new column before it (golem-layout ADR 0026).
mayWait :: FlowAt Sp -> Bool
mayWait = \case
  FFigure {} -> True
  FSplitFigure {} -> True
  _ -> False

-- | The next columns until the blank line and the first of the flows fit, or the blank line is dropped at a top.
blankFits :: PhysicalSettings -> [FlowAt Sp] -> PhysicalState -> PhysicalState
blankFits cfg flows st
  | psBlankActive st && not (empty st) && need > room cfg st = blankFits cfg flows (nextColumn cfg st)
  | otherwise = st
  where
    need = min (physicalCapacity cfg) (psPendingSpace st + firstNeed cfg (psNotesUsed st > 0) 1 flows)

-- | A heading of any level, with rules or without (root ADR 0652).
headingFlow :: FlowAt Sp -> Bool
headingFlow = \case
  FHeading {} -> True
  FRuled {frBody = RuledHeading {}} -> True
  _ -> False

-- | The next columns until the figures waiting are placed (root ADR 0652).
flushWaiting :: PhysicalSettings -> PhysicalState -> PhysicalState
flushWaiting cfg st
  | null (psDeferred st) = st
  | otherwise = flushWaiting cfg (nextColumn cfg st)

occupies :: FlowAt Sp -> Bool
occupies = \case
  FParagraph {} -> True
  FContinued {} -> True
  FStanza {} -> True
  FDefTerm {} -> True
  FHeading {} -> True
  FFigure {} -> True
  FSplitFigure {} -> True
  FWrapped {} -> True
  FPageFigure {} -> True
  FSpreadFigure {} -> True
  FTable {} -> True
  FCode {} -> True
  FRuled {} -> True
  FBoxed {} -> True
  _ -> False

checkWaits :: PhysicalState -> PhysicalState
checkWaits st = foldl' check (st {psWaits = []}) (psWaits st)
  where
    check acc (unmet, page, column, priorSlots, required, linesOnly) =
      let current = psPage acc == page && psColumn acc == column
          added slots = sum [case slot of SLine {} -> 1; SHeading _ n -> max 1 n; _ -> if linesOnly then 0 else 1 | (_, slot) <- drop priorSlots slots]
          inCurrent = if current then added (psSlots acc) else 0
          inDone = maximum (0 : [added (poSlots out) | out <- psDone acc, poNumber out == page, poColumn out == column])
       in if max inCurrent inDone >= max 1 required
            then acc
            else
              if current
                then acc {psUnmet = psUnmet acc <> [unmet]}
                else acc {psDone = [if poNumber out == page && poColumn out == column then out {poUnmet = poUnmet out <> [unmet]} else out | out <- psDone acc]}

followingRows :: Int -> [FlowAt Sp] -> (Int, Bool)
followingRows wanted = \case
  FParagraph keep lines' : _ -> (max (Decide.firstPart keep True (length lines')) (min wanted (length lines')), True)
  FContinued keep lines' : _ -> (max (Decide.firstPart keep False (length lines')) (min wanted (length lines')), True)
  FStanza keep verses : _ -> (length (concat (take (max (Decide.firstPart keep True (length verses)) (min wanted (length verses))) verses)), True)
  FSpace {} : rest -> followingRows wanted rest
  FNeedLines {} : rest -> followingRows wanted rest
  FAdjustLines {} : rest -> followingRows wanted rest
  FMaster {} : rest -> followingRows wanted rest
  FNoBreak {} : rest -> followingRows wanted rest
  FNoBreakLines {} : rest -> followingRows wanted rest
  FKeepNext {} : rest -> followingRows wanted rest
  _ -> (1, False)

keepAhead :: [FlowAt Sp] -> Maybe (Int, Int, [FlowAt Sp])
keepAhead flows = case span soft flows of
  (before, control : rest) | Just (lastCount, firstCount) <- counts control -> Just (collect before lastCount firstCount rest)
  _ -> Nothing
  where
    soft = \case
      FSpace {} -> True
      FNeedLines {} -> True
      FAdjustLines {} -> True
      FMaster {} -> True
      FNoBreakLines _ 0 -> True
      _ -> False
    counts = \case
      FNoBreak _ -> Just (2, 0)
      FNoBreakLines _ n -> Just (n, 0)
      FKeepNext _ n -> Just (0, n)
      _ -> Nothing
    collect before lastCount firstCount rest = case span soft rest of
      (between, control : later) | Just (lastMore, firstMore) <- counts control -> collect (before <> between) (max lastCount lastMore) (max firstCount firstMore) later
      _ -> (lastCount, firstCount, before <> rest)

firstNeed :: PhysicalSettings -> Bool -> Int -> [FlowAt Sp] -> Sp
firstNeed cfg hasNotes wanted = \case
  FParagraph keep lines' : rest -> paragraphNeed keep True lines' rest
  FContinued keep lines' : rest -> paragraphNeed keep False lines' rest
  FStanza keep verses : rest ->
    let count = prefixCount keep True (length verses)
        chosen = concat (take count verses)
     in lineNeed chosen + followingNeed (count == length verses) chosen rest
  FSpace space : rest -> space + firstNeed cfg hasNotes wanted rest
  FBlank _ n : rest -> linesSp n (physicalPagePitch cfg) + firstNeed cfg hasNotes wanted rest
  FNeedLines _ _ : rest -> firstNeed cfg hasNotes wanted rest
  FAdjustLines _ _ : rest -> firstNeed cfg hasNotes wanted rest
  FMaster _ : rest -> firstNeed cfg hasNotes wanted rest
  FNoBreak _ : rest -> firstNeed cfg hasNotes wanted rest
  FNoBreakLines _ _ : rest -> firstNeed cfg hasNotes wanted rest
  FKeepNext _ _ : rest -> firstNeed cfg hasNotes wanted rest
  FHeading {fhRecto = True} : _ -> 0
  FHeading {fhSpan = extent, fhLines = lines'} : rest -> extent + noteNeed lines' + firstNeed cfg (hasNotes || not (all (null . lbNotes) lines')) 1 rest
  FDefTerm lines' : _ -> lineNeed lines'
  FFigure {ffLines = extent} : _ -> extent
  -- of a split figure, its first part (root ADR 0623)
  FSplitFigure parts : rest -> firstNeed cfg hasNotes wanted (take 1 parts <> rest)
  FWrapped {fwLines = extent} : _ -> extent
  FTable {ftSpaceBefore = before, ftHeader = header, ftRows = rows, ftCaption = caption, ftCaptionBelow = below} : _ ->
    let chosen = header <> fromMaybe [] (safeHead rows) <> (if not below || length rows <= 1 then caption else [])
        extent = before + fromIntegral (length chosen) * physicalPagePitch cfg
        complete = extent + noteNeed chosen
        noted = not (all (null . lbNotes) chosen)
        minimumNotes = if noted then physicalPagePitch cfg + (if hasNotes then 0 else physicalSeparator cfg) else 0
     in if complete <= physicalCapacity cfg then complete else extent + minimumNotes
  FCode {fcGeometry = geometry, fcCaption = caption, fcFirst = first, fcKeep = keep, fcContinued = continued, fcRows = rows} : _ ->
    -- the first part its keep asks for (root ADR 0811)
    let count = max (Decide.codeLeast first True (length rows)) (prefixCount keep True (length rows))
        continuation = if continued && count < length rows then 1 else 0
        extent = caption + fromIntegral (codeSpan geometry (count + continuation)) * physicalPagePitch cfg
        notes = sum [nbLines note | row <- take count rows, note <- lbNotes row]
        separator = if notes > 0 && not hasNotes then physicalSeparator cfg else 0
        complete = extent + separator + fromIntegral notes * physicalPagePitch cfg
     in if complete <= physicalCapacity cfg then complete else extent + separator + (if notes > 0 then physicalPagePitch cfg else 0)
  _ -> 0
  where
    prefixCount keep start total =
      case [n | n <- [max (Decide.firstPart keep start total) (min total (max 1 wanted)) .. total], splitAtBreak keep start total n == n] of
        n : _ -> n
        [] -> total
    paragraphNeed keep start lines' rest =
      let count = prefixCount keep start (length lines')
          chosen = take count lines'
       in lineNeed chosen + followingNeed (count == length lines') chosen rest
    followingNeed whole chosen rest = case (whole, keepAhead rest) of
      (True, Just (_, firstCount, later)) ->
        let withNotes = hasNotes || not (all (null . lbNotes) chosen)
         in firstNeed cfg withNotes firstCount later
      _ -> 0
    lineNeed lines' = sum (map (pitchOf cfg) lines') + noteNeed lines'
    noteNeed lines' =
      let noteCount = sum [nbLines note | line <- lines', note <- lbNotes line]
          separator = if noteCount > 0 && not hasNotes then physicalSeparator cfg else 0
       in separator + fromIntegral noteCount * physicalPagePitch cfg

-- A ruled block's added space depends on the actual preceding face. Try
-- that pure placement to judge a keep; measuring it as an edge would either
-- lose the keep or move an exactly fitting block unnecessarily.
fitsFollowing :: PhysicalSettings -> PhysicalState -> Int -> [FlowAt Sp] -> Bool
fitsFollowing cfg st wanted = go 0
  where
    go extra = \case
      FSpace space : rest -> go (extra + space) rest
      FNeedLines {} : rest -> go extra rest
      FAdjustLines {} : rest -> go extra rest
      FMaster {} : rest -> go extra rest
      FNoBreak {} : rest -> go extra rest
      FNoBreakLines {} : rest -> go extra rest
      FKeepNext {} : rest -> go extra rest
      FHeading {fhRecto = True} : _ -> True
      FRuled {frBody = RuledHeading True _ _} : _ -> True
      heading@FHeading {fhSpan = extent, fhLines = lines'} : rest
        | extra + psPendingSpace st + firstNeed cfg (psNotesUsed st > 0) 1 [heading] <= room cfg st ->
            case placeHeading cfg (st {psPendingSpace = psPendingSpace st + extra}) (maybe 0 lbId (safeHead lines')) extent lines' of
              Right placed -> sameColumn placed && fitsFollowing cfg placed 1 rest
              Left _ -> False
        | otherwise -> False
      ruled@FRuled {} : rest ->
        case placeRuled cfg (st {psPendingSpace = psPendingSpace st + extra}) ruled rest of
          Right placed -> sameColumn placed
          Left _ -> False
      boxed@FBoxed {} : _ ->
        case placeFlow cfg (st {psPendingSpace = psPendingSpace st + extra}) boxed of
          Right placed ->
            let prior = length (psSlots st)
             in (sameColumn placed && length (psSlots placed) > prior)
                  || any (\page -> (poNumber page, poColumn page) == (psPage st, psColumn st) && length (poSlots page) > prior) (psDone placed)
          Left _ -> False
      rest -> extra + firstNeed cfg (psNotesUsed st > 0) wanted rest <= room cfg st
    sameColumn placed = (psPage placed, psColumn placed) == (psPage st, psColumn st)

-- Keep the first usable part of the following block with a heading or
-- definition term. An empty column is the finite relaxation boundary.
keepFollowing :: PhysicalSettings -> Bool -> PhysicalState -> Sp -> [LineBox] -> [FlowAt Sp] -> PhysicalState
keepFollowing cfg heading = keepFollowingWaiting cfg heading (const Nothing)

{- | 'keepFollowing' with the rule after that the block leaves waiting for
the next block, from the start of the block (root ADR 0449): the area
the next block shares counts in that block.
-}
keepFollowingWaiting :: PhysicalSettings -> Bool -> (Sp -> Maybe PendingRule) -> PhysicalState -> Sp -> [LineBox] -> [FlowAt Sp] -> PhysicalState
keepFollowingWaiting cfg heading waitingFrom st extent lines' later =
  let noteCount = sum [nbLines note | line <- lines', note <- lbNotes line]
      notes = fromIntegral noteCount * physicalPagePitch cfg + (if noteCount > 0 && psNotesUsed st == 0 then physicalSeparator cfg else 0)
      origin = psUsed st + psPendingSpace st
      virtualSlots =
        if heading
          then [(origin, SHeading (maybe 0 lbId (safeHead lines')) (length lines'))]
          else zip (scanl (+) origin (map (pitchOf cfg) lines')) (map (SLine . lbId) lines')
      virtual = st {psUsed = origin + extent, psNotesUsed = psNotesUsed st + notes, psSlots = psSlots st <> virtualSlots, psPendingSpace = 0, psJoin = waitingFrom origin}
      (wanted, following) = case keepAhead later of
        Just (_, n, rest) -> (n, rest)
        Nothing -> (1, later)
   in if not (empty st) && not (fitsFollowing cfg virtual wanted following)
        then nextColumn cfg st
        else st

placeWithNext :: PhysicalSettings -> Keep -> Bool -> PhysicalState -> [LineBox] -> Int -> Int -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
placeWithNext cfg keep start st lines' lastCount firstCount later = do
  full <- placeLines cfg keep start st lines'
  if fitsFollowing cfg full firstCount later
    then Right full
    else do
      let length' = length lines'
          requested = max lastCount (kLast keep)
          minimumFirst = if lastCount > 0 then max 2 (kFirst keep) else kFirst keep
          backCount = if kAll keep || length' <= requested || length' - requested < minimumFirst then length' else requested
          (front, back) = splitAt (length' - backCount) lines'
      if null back
        then Right full
        else do
          before <- placeLines cfg keep start st front
          let next = if empty before || heldHere cfg before then before else nextColumn cfg before
          placeLines cfg keep (start && null front) next back

placeStanzaWithNext :: PhysicalSettings -> Keep -> PhysicalState -> [[LineBox]] -> Int -> Int -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
placeStanzaWithNext cfg keep st verses lastCount firstCount later = do
  full <- placeStanza cfg keep st verses
  if fitsFollowing cfg full firstCount later
    then Right full
    else do
      let total = length verses
          requested = max lastCount (kLast keep)
          backCount = if kAll keep || total <= requested || total - requested < kFirst keep then total else requested
          (front, back) = splitAt (total - backCount) verses
      before <- placeStanza cfg keep st front
      if null back || empty before || heldHere cfg before
        then Right full
        else placeStanza cfg keep (nextColumn cfg before) back

{- | Whether a separator hold waits in the current column for the block
being placed (root ADR 0398 I7): the hold went there with what that block
keeps, or to an empty column when that is more than a column, so the
block does not leave it for its own keeps, as from an empty column.
-}
heldHere :: PhysicalSettings -> PhysicalState -> Bool
heldHere cfg st = or [Set.member sp (physicalHeld cfg) | (UnmetKeepNext sp, page, column, _, _, _) <- psWaits st, page == psPage st, column == psColumn st]

{- | Another set of columns in free alignment, as 'Golem.Layout.Paginate'
does on the grid (root ADR 0025, root ADR 0441, root ADR 0717): after the
length used on a page of a set of one column while room is left there,
on the next page otherwise.
-}
switchPhysicalColumns :: PhysicalSettings -> PhysicalState -> ColumnSetAt Sp -> Either PhysicalFailure PhysicalState
switchPhysicalColumns cfg st set =
  let settled = drainCarry cfg st
      -- the set ends at the type area or above the footnotes of the column before, whichever comes first (root ADR 0441)
      adjustment = min (psNotesUsed settled) (psAdjustment settled)
      setRoom = min (physicalCapacity cfg) (limit cfg settled - psNotesUsed settled) - psUsed settled
   in if (csColumns (psSet settled) == 1 && setRoom > 0) || (empty settled && psColumn settled == 0)
        then
          let first = psUsed settled
              closed = close cfg settled
           in Right closed {psSet = set {csFirstLine = first}, psColumn = 0, psReserved = psNotesUsed settled, psAdjustment = adjustment, psSetAdjustment = adjustment, psUsed = first, psSlots = [], psNotes = [], psLabels = [], psMarks = [], psTables = [], psBoxes = [], psRules = [], psJoin = Nothing, psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
        else let fresh = nextPage cfg settled in Right fresh {psSet = set {csFirstLine = 0}}

{- | The spaces before a switch in free alignment, as 'Golem.Layout.Paginate'
does on the grid (root ADR 0819): from a set of one column, taken when they
and the first part of the block after the switch fit the columns of the set,
else dropped, the set starting on the next page. At the top of a column, and
where a page break is before the block, they are dropped, and the set starts
there.
-}
spaceBeforeSwitch :: PhysicalSettings -> PhysicalState -> ColumnSetAt Sp -> [FlowAt Sp] -> PhysicalState
spaceBeforeSwitch cfg0 st0 set rest
  | total == 0 && null (psBlankSpans st0) = st0
  | atTop && (columns == 1 || psColumn st == 0) = dropped st
  | columns /= 1 = st0
  | breakAfterSwitch (csColumns set) rest = dropped st
  | fits = st {psUsed = psUsed st + total}
  | otherwise = dropped (nextPage cfg st)
  where
    columns = csColumns (psSet st0)
    total = psPendingSpace st0
    st = drainCarry cfg0 st0 {psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
    cfg = cfg0 {physicalCapacity = psCapacity st}
    atTop = psUsed st == csFirstLine (psSet st)
    dropped s = s {psUnmet = psUnmet s <> map DroppedBlank (psBlankSpans st0)}
    -- the room of the set, without the height the columns are balanced to, which holds the body only (root ADR 0654)
    after = st {psUsed = psUsed st + total, psAdjustment = min (psNotesUsed st) (psAdjustment st), psBalanceHeight = Nothing}
    fits = case firstBlockAfter rest of
      OneLine -> physicalPagePitch cfg <= room cfg after
      -- a term with the first part of its definition
      FirstPartOf (term@(FDefTerm lines') : more) ->
        firstNeed cfg (psNotesUsed after > 0) 1 [term] <= room cfg after
          && (let kept = keepFollowing cfg False after (sum (map (pitchOf cfg) lines')) lines' more in (psPage kept, psColumn kept) == (psPage after, psColumn after))
      FirstPartOf flows -> room cfg after > 0 && fitsFollowing cfg after 1 flows

{- | The extent of a column of the master frame of the pages after an
'FMaster' of k lines (root ADR 0530), (k - 1) × P + F: of the page it is
on while nothing is placed on the page, else of the next page.
-}
masterExtent :: PhysicalSettings -> PhysicalState -> Int -> PhysicalState
masterExtent cfg st k
  | psColumn st == 0 && null (psSlots st) && null (psNotes st) && psUsed st == csFirstLine (psSet st) && all ((/= psPage st) . poNumber) (psDone st) = st {psCapacity = extent, psNextCapacity = Nothing}
  | otherwise = st {psNextCapacity = Just extent}
  where
    extent = fromIntegral (max 1 k - 1) * physicalPagePitch cfg + physicalFontSize cfg

placeFlow :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> Either PhysicalFailure PhysicalState
placeFlow cfg st = \case
  FMaster k -> Right (masterExtent cfg st k)
  FBookPart unit source kind identifiers body -> do
    let retaining = if unit == KeepColumn then cfg else cfg {physicalRetention = Just (unit, source)}
    (_, PhysicalCursor placed) <-
      retainPhysicalPart
        cfg
        unit
        source
        kind
        (PhysicalCursor st)
        ( \(PhysicalCursor at) -> do
            final <- placeAll retaining at body
            pure ((), identifiers, PhysicalCursor final)
        )
    pure placed
  FParagraph keep lines' -> placeLines cfg keep True st lines'
  FContinued keep lines' -> placeLines cfg keep False st lines'
  FDefTerm lines' -> placeLines cfg defaultKeep True st lines'
  FStanza keep verses -> placeStanza cfg keep st verses
  FSpace n -> Right st {psPendingSpace = if psBlankActive st then psPendingSpace st else psPendingSpace st + max 0 n}
  FBlank span' n -> Right st {psPendingSpace = (if psBlankActive st then psPendingSpace st else 0) + linesSp n (physicalPagePitch cfg), psBlankActive = True, psBlankSpans = psBlankSpans st <> [span' | n > 0]}
  -- a split figure waits whole; placed, its parts follow its first with nothing between (root ADR 0623)
  FSplitFigure parts -> case ([ident | FFigure ident extent _ _ <- parts, extent > physicalCapacity cfg], [WaitingFigure ident extent labels marks | FFigure ident extent labels marks <- parts]) of
    (tall : _, _) -> Left (PhysicalFigureTooTall tall)
    (_, waiting@(WaitingFigure ident extent _ _ : _))
      | not (null (psDeferred st)) -> Right (deferWaiting st (WaitingSplit waiting))
      | extent + psPendingSpace st > room cfg st && not (empty st) ->
          Right (deferWaiting (withoutSpace st) (WaitingSplit waiting))
      | otherwise ->
          let ready = fit cfg st extent
           in Right $ case spotIn cfg ready ident (psUsed ready) extent of
                SpotNone -> deferWaiting (if psBlankActive st && not (empty st) then st else withoutSpace ready) (WaitingSplit waiting)
                _ -> placeParts cfg (empty ready) ready waiting
    _ -> Right st
  FFigure ident extent labels marks
    | extent > physicalCapacity cfg -> Left (PhysicalFigureTooTall ident)
    | not (null (psDeferred st)) ->
        Right (deferWaiting st (WaitingFigure ident extent labels marks))
    | extent + psPendingSpace st > room cfg st && not (empty st) ->
        Right (deferWaiting (withoutSpace st) (WaitingFigure ident extent labels marks))
    | otherwise ->
        let ready = fit cfg st extent
         in Right $ case spotIn cfg ready ident (psUsed ready) extent of
              SpotAt v -> putSlot ready {psUsed = v} extent (SFigure ident) labels marks
              -- left out of an empty column by the frames of wrap around (root ADR 0456)
              SpotUnplaced -> ready {psUnmet = psUnmet ready <> [UnplacedBlock ident]}
              SpotNone -> deferWaiting (if psBlankActive st && not (empty st) then st else withoutSpace ready) (WaitingFigure ident extent labels marks)
  flow@(FWrapped ident extent labels marks beside) -> do
    let beforeLine line = Map.findWithDefault 0 (lbId line) (physicalWrappedBefore cfg)
        ready = fit cfg st extent
    if extent > physicalCapacity cfg
      then Left (PhysicalFigureTooTall ident)
      else case spotIn cfg ready ident (psUsed ready) extent of
        SpotNone -> placeFlow cfg (nextColumn cfg ready) flow
        SpotUnplaced -> placeLines cfg defaultKeep False ready {psUnmet = psUnmet ready <> [UnplacedBlock ident]} beside
        SpotAt v -> do
          let start = ready {psUsed = v}
              origin = psUsed start
              withFigure = putSlot start 0 (SWrapped ident) labels marks
              count = fittingWrapped cfg withFigure (origin + extent) beside
              (alongside, later) = splitAt count beside
          placed <- foldl' (\acc line -> acc >>= \s -> putWrappedLine cfg (origin + extent) (s {psUsed = psUsed s + beforeLine line}) line) (Right withFigure) alongside
          let afterFigure = placed {psUsed = max (psUsed placed) (origin + extent)}
          if null later then Right afterFigure else placeWrappedOverflow cfg (nextColumn cfg afterFigure) later
  FHeading _ recto extent lines' ->
    let firstId = maybe 0 lbId (safeHead lines')
        headingState = if recto then parityStart cfg odd st else st
     in placeHeading cfg headingState firstId extent lines'
  FBreak kind -> Right (breakAt cfg kind st)
  FSection startOf kind ->
    let settled = drainCarry cfg st
        started = case kind of
          BreakColumn | empty settled -> settled
          BreakPage | empty settled && psColumn settled == 0 -> settled
          _ -> breakAt cfg kind settled
     in Right $ case startOf of
          OfSection ident -> started {psSections = psSections started <> [(ident, psPage started)]}
          OfParagraph _ -> started
  FNeedLines span' n ->
    let required = linesSp n (physicalPagePitch cfg)
        bounded = min required (physicalCapacity cfg)
        tooMuch = required > physicalCapacity cfg
        marked = if tooMuch then st {psUnmet = psUnmet st <> [UnmetNeedLines span' n]} else st
        -- without the height the columns are balanced to, which holds the body only (root ADR 0654)
        left current = room cfg current {psBalanceHeight = Nothing}
        judge current
          | bounded <= left current = current
          | empty current && psAdjustment current < 0 = judge (nextColumn cfg current)
          | empty current = current
          | otherwise = judge (nextColumn cfg current)
     in Right (judge marked)
  FAdjustLines span' n ->
    let Sp pagePitch = physicalPagePitch cfg
        Sp baseLength = physicalCapacity cfg
        Sp maximumLength = physicalMaxCapacity cfg
        Sp usedLength = psUsed st + psNotesUsed st
        Sp faceLength = physicalFontSize cfg
        Sp oldAdjustment = psAdjustment st
        wanted = oldAdjustment `div` pagePitch + fromIntegral n
        lower = ceilDiv (max faceLength usedLength - baseLength) pagePitch
        upper = (maximumLength - baseLength) `div` pagePitch
        chosen = max lower (min upper wanted)
        limitReason
          | chosen < wanted = AdjustNoRoom
          | usedLength > faceLength = AdjustLinesPlaced
          | otherwise = AdjustOneLine
        limited = [UnmetAdjust span' (fromInteger chosen) limitReason | chosen /= wanted]
     in -- the continued notes take the room added first (root ADR 0444)
        Right (drainCarried cfg st {psAdjustment = fromInteger chosen * physicalPagePitch cfg, psUnmet = psUnmet st <> limited})
  FNoBreak span' -> Right (waitForPrior (UnmetNoBreak span') (1, False) st)
  FNoBreakLines _ n | n <= 0 -> Right st
  FNoBreakLines span' _ -> Right (waitForPrior (UnmetNoBreak span') (1, False) st)
  FKeepNext span' _ -> Right (waitForPrior (UnmetKeepNext span') (1, False) st)
  FRestoreColumns -> Right ((nextPage cfg st) {psSet = psOuter st})
  -- the set of columns stays up to the next one, and the index goes back to it (root ADR 0717)
  FSetColumns _ set -> (\s -> s {psOuter = set {csFirstLine = 0}}) <$> switchPhysicalColumns cfg st set
  FSwitchColumns set -> switchPhysicalColumns cfg st set
  -- a turned figure takes a page with nothing on it, or waits (golem-driver ADR 0034)
  FPageFigure ident labels marks
    | null (psDeferred st) && psColumn st == 0 && psUsed st == 0 && empty st -> Right (nextPage cfg (putSlot st (physicalCapacity cfg) (SPageFigure ident) labels marks))
    | otherwise -> Right (deferWaiting st (WaitingTurned ident labels marks))
  -- a figure across a spread takes an even page with nothing on it and the page after it, or waits (root ADR 0509)
  FSpreadFigure ident labels marks
    | null (psDeferred st) && psColumn st == 0 && psUsed st == 0 && empty st && even (psPage st) -> Right (nextPage cfg (putSlot (nextPage cfg (putSlot st (physicalCapacity cfg) (SPageFigure ident) labels marks)) (physicalCapacity cfg) (SPageFigure (ident + 1)) [] []))
    | otherwise -> Right (deferWaiting st (WaitingSpread ident labels marks))
  FTable ident before header rows caption below
    | Just (unit, source) <- physicalRetention cfg ->
        keptRows cfg st ident $ \keeps s0 -> do
          placed <- placeTableAcross cfg unit source s0 ident before header rows caption below
          pure (if maybe True (\k -> keptIn k (rowPartsOf s0 placed rows)) keeps then Just placed else Nothing)
    | otherwise -> keptRows cfg st ident (\keeps s0 -> placeTable keeps cfg s0 ident before header rows caption below)
  FCode geometry caption first keep continued rows -> placeCode cfg st geometry caption first keep continued rows
  ruled@FRuled {} -> placeRuled cfg st ruled []
  FBoxed ident before after [FParagraph keep lines'] -> placeBoxedParagraph cfg st ident before after keep [(0, line) | line <- lines']
  FBoxed ident before after [FStanza keep verses] -> placeBoxedStanza cfg st ident before after keep verses
  FBoxed ident before after body | Just (gaps, units) <- collectMixedBoxUnits body -> placeBoxedStanzaWith (boxKeepMarks body) (boxKeepCounts body) (boxUnitKeeps body) gaps cfg st ident before after (Keep 1 1 False) units
  FBoxed ident before after body -> do
    let padding = Map.findWithDefault 0 ident (physicalBoxPadding cfg)
        lines' = concatMap flowLines body
        (beforeExtra, afterExtra) = case (safeHead lines', safeHead (reverse lines')) of
          (Just first, Just last') -> boxExtras (pitchOf cfg first) (faceOf cfg first) (pitchOf cfg last') (faceOf cfg last') padding
          _ -> (before, after)
        minimumSize = case safeHead lines' of
          Nothing -> 0
          Just first -> let (a, b) = boxExtras (pitchOf cfg first) (faceOf cfg first) (pitchOf cfg first) (faceOf cfg first) padding in a + pitchOf cfg first + b
    if minimumSize > physicalCapacity cfg
      then Left (PhysicalBoxTooTall ident)
      else do
        let start = fit cfg st minimumSize
        placed <- foldl' (\acc flow -> acc >>= \s -> placeFlow cfg s flow) (Right (start {psUsed = psUsed start + beforeExtra})) body
        let end = psUsed placed + afterExtra
        pure placed {psUsed = end, psBoxes = psBoxes placed <> [BoxSegment ident (psUsed start) end]}

flowLines :: FlowAt Sp -> [LineBox]
flowLines = \case
  FParagraph _ ls -> ls
  FContinued _ ls -> ls
  FStanza _ verses -> concat verses
  FDefTerm ls -> ls
  FHeading {fhLines = ls} -> ls
  FWrapped {fwBeside = ls} -> ls
  FTable {ftHeader = header, ftRows = rows, ftCaption = caption} -> header <> concat rows <> caption
  FCode {fcRows = ls} -> ls
  FRuled {frBody = RuledLines _ ls} -> ls
  FRuled {frBody = RuledHeading _ _ ls} -> ls
  FBoxed {fbBody = body} -> concatMap flowLines body
  _ -> []

boxKeepLinks :: [FlowAt Sp] -> [(Int, Golem.Syntax.SrcSpan, Int)]
boxKeepLinks = go Nothing
  where
    go _ [] = []
    go prior (FSpace {} : rest) = go prior rest
    go prior (FKeepNext span' wanted : rest) =
      [(ident, span', fst (followingRows wanted rest)) | ident <- maybe [] pure prior] <> go prior rest
    go prior (flow : rest) =
      let lastRow = lbId <$> safeHead (reverse (flowLines flow))
       in go (lastRow <|> prior) rest

boxKeepMarks :: [FlowAt Sp] -> Map Int [Golem.Syntax.SrcSpan]
boxKeepMarks body = Map.fromListWith (<>) [(ident, [span']) | (ident, span', _) <- boxKeepLinks body]

-- The following prefix counts display rows, including whole selected verse lines.
boxKeepCounts :: [FlowAt Sp] -> Map Int Int
boxKeepCounts body = Map.fromListWith max [(ident, count) | (ident, _, count) <- boxKeepLinks body]

-- Equal box decorations do not combine the paragraphs' individual keep policies.
data BoxUnitKeep = BoxUnitKeep
  { bukKeep :: !Keep,
    bukParagraph :: !Int,
    bukIndex :: !Int,
    bukCount :: !Int
  }

boxUnitKeeps :: [FlowAt Sp] -> Map Int BoxUnitKeep
boxUnitKeeps body =
  Map.fromList
    [ (lbId firstLine, BoxUnitKeep keep paragraph index (length units))
    | flow <- body,
      (keep, rawUnits) <- case flow of
        FParagraph k lines' -> [(k, [[line] | line <- lines'])]
        FStanza k verses -> [(k, verses)]
        _ -> [],
      let units = filter (not . null) rawUnits,
      paragraph <- maybe [] (pure . lbId) (safeHead (concat units)),
      (index, unit) <- zip [0 ..] units,
      firstLine <- maybe [] pure (safeHead unit)
    ]

collectMixedBoxUnits :: [FlowAt Sp] -> Maybe (Map Int Sp, [[LineBox]])
collectMixedBoxUnits = go 0 Map.empty []
  where
    go _ gaps units [] = Just (gaps, reverse units)
    go pending gaps units (FSpace n : rest) = go (pending + n) gaps units rest
    go pending gaps units (FParagraph _ lines' : rest) = append pending gaps units [[line] | line <- lines'] rest
    go pending gaps units (FStanza _ verses : rest) = append pending gaps units verses rest
    go pending gaps units (FKeepNext _ _ : rest) = go pending gaps units rest
    go _ _ _ _ = Nothing
    append pending gaps units rawUnits rest =
      let incoming = filter (not . null) rawUnits
       in case safeHead (concat incoming) of
            Nothing -> go pending gaps units rest
            Just first -> go 0 (if pending == 0 then gaps else Map.insert (lbId first) pending gaps) (reverse incoming <> units) rest

placeBoxedParagraph :: PhysicalSettings -> PhysicalState -> Int -> Sp -> Sp -> Keep -> [(Sp, LineBox)] -> Either PhysicalFailure PhysicalState
placeBoxedParagraph = placeBoxedParagraphWithKeeps Map.empty

placeBoxedParagraphWithKeeps :: Map Int [Golem.Syntax.SrcSpan] -> PhysicalSettings -> PhysicalState -> Int -> Sp -> Sp -> Keep -> [(Sp, LineBox)] -> Either PhysicalFailure PhysicalState
placeBoxedParagraphWithKeeps keepMarks cfg starting ident fallbackBefore fallbackAfter keep0 = go keep0 True starting
  where
    padding = Map.findWithDefault 0 ident (physicalBoxPadding cfg)
    extras first last' =
      if Map.member ident (physicalBoxPadding cfg)
        then boxExtras (pitchOf cfg first) (faceOf cfg first) (pitchOf cfg last') (faceOf cfg last') padding
        else (fallbackBefore, fallbackAfter)
    fragmentSize st ls = case (safeHead ls, safeHead (reverse ls)) of
      (Just (_, first), Just (_, last')) ->
        let (a, b) = extras first last'
            notes = sum [nbLines note | (_, line) <- ls, note <- lbNotes line]
            separator = if notes > 0 && psNotesUsed st == 0 then physicalSeparator cfg else 0
         in a + sum [pitchOf cfg line + if index == (0 :: Int) then 0 else gap | (index, (gap, line)) <- zip [0 ..] ls] + b + separator + fromIntegral notes * physicalPagePitch cfg
      _ -> 0
    bareLineSize first = let (a, b) = extras first first in a + pitchOf cfg first + b
    go _ _ st [] = Right st
    go keep isStart st lines'@((_, first) : _) =
      let firstSize = bareLineSize first
          firstNote = safeHead (filter ((> 0) . nbLines) (lbNotes first))
          availableIn column = maximum (0 : [k | k <- [1 .. length lines'], fragmentSize column (take k lines') + psPendingSpace column <= room cfg column])
          available = availableIn st
          required = if isStart then hardPrefixRows cfg (lbId first) else 0
          normal = map availableIn (normalColumns cfg st)
          kept = splitAtBreak keep isStart (length lines') available
          -- as in 'trialParagraphPartLimit' (root ADR 0476 I1)
          splitsInitial = kept > 0 && kept < required
          selected = if splitsInitial then 0 else kept
          betterLater = splitsInitial && any ((>= required) . splitAtBreak keep isStart (length lines')) normal
          candidateCount = if selected == 0 then max 1 available else selected
          crossing =
            if candidateCount < length lines'
              then case safeHead (reverse (take candidateCount lines')) of
                Just (_, lastHere) -> Map.lookup (lbId lastHere) keepMarks
                Nothing -> Nothing
              else Nothing
       in if firstSize > physicalCapacity cfg
            then Left (PhysicalBoxTooTall ident)
            else
              if firstSize + physicalSeparator cfg + physicalPagePitch cfg > physicalCapacity cfg && isJust firstNote
                then maybe (Left (PhysicalBoxTooTall ident)) (Left . PhysicalFootnoteTooTall . nbId) firstNote
                else
                  if available < required
                    then
                      if empty st && all (< required) normal
                        then Left (hardPrefixFailure cfg (lbId first))
                        else go keep isStart (nextColumn cfg st) lines'
                    else
                      if kAll keep && isStart && available < length lines'
                        then
                          if empty st
                            then go (keep {kAll = False}) isStart (st {psUnmet = psUnmet st <> [SplitKept (lbId first)]}) lines'
                            else go keep isStart (nextColumn cfg st) lines'
                        else
                          if betterLater || ((selected == 0 || (isJust crossing && candidateCount == 1)) && not (empty st))
                            then go keep isStart (nextColumn cfg st) lines'
                            else
                              let count = if isJust crossing && candidateCount > 1 then candidateCount - 1 else candidateCount
                                  (here, rest) = splitAt count lines'
                                  forced = selected == 0 && empty st && not (null rest)
                                  short =
                                    [ShortPart FirstPart (lbId first) (kFirst keep) count | forced, isStart, count < kFirst keep]
                                      <> [ShortPart LastPart (lbId first) (kLast keep) (length rest) | forced, length rest < kLast keep]
                                      <> [UnmetKeepNext span' | candidateCount == 1, empty st, spans <- maybe [] pure crossing, span' <- spans]
                               in case (safeHead here, safeHead (reverse here)) of
                                    (Just (_, firstHere), Just (_, lastHere)) -> do
                                      let (beforeExtra, afterExtra) = extras firstHere lastHere
                                          ready = fit cfg st (fragmentSize st here)
                                          origin = psUsed ready
                                          bodyState = ready {psUsed = origin + beforeExtra, psAdjustment = psAdjustment ready - afterExtra}
                                      placed <- foldl' (\acc (index, (gap, line)) -> acc >>= \s -> putLine cfg (s {psUsed = psUsed s + if index == (0 :: Int) then 0 else gap}) line) (Right bodyState) (zip [0 ..] here)
                                      let end = psUsed placed + afterExtra
                                          finished = placed {psUsed = end, psAdjustment = psAdjustment ready, psBoxes = psBoxes placed <> [BoxSegment ident origin end], psUnmet = psUnmet placed <> short}
                                      if null rest then Right finished else go keep False (nextColumn cfg finished) rest
                                    _ -> Right st

placeBoxedStanza :: PhysicalSettings -> PhysicalState -> Int -> Sp -> Sp -> Keep -> [[LineBox]] -> Either PhysicalFailure PhysicalState
placeBoxedStanza cfg starting ident before afterSide keep verses =
  placeBoxedStanzaWith Map.empty Map.empty Map.empty Map.empty cfg starting ident before afterSide keep (filter (not . null) verses)

placeBoxedStanzaWith :: Map Int [Golem.Syntax.SrcSpan] -> Map Int Int -> Map Int BoxUnitKeep -> Map Int Sp -> PhysicalSettings -> PhysicalState -> Int -> Sp -> Sp -> Keep -> [[LineBox]] -> Either PhysicalFailure PhysicalState
placeBoxedStanzaWith keepMarks keepCounts unitKeeps gaps cfg starting ident fallbackBefore fallbackAfter keep0 = go keep0 True [] Nothing starting
  where
    padding = Map.lookup ident (physicalBoxPadding cfg)
    extras first last' = maybe (fallbackBefore, fallbackAfter) (boxExtras (pitchOf cfg first) (faceOf cfg first) (pitchOf cfg last') (faceOf cfg last')) padding
    size st open verses = case (safeHead (concat verses), safeHead (reverse (concat verses))) of
      (Just first, Just last') ->
        let (a, b) = extras first last'
            notes = sum [nbLines note | line <- concat verses, note <- lbNotes line]
            separator = if notes > 0 && psNotesUsed st == 0 then physicalSeparator cfg else 0
            betweenUnits = sum [Map.findWithDefault 0 (lbId firstLine) gaps | (index, firstLine : _) <- zip [0 :: Int ..] verses, index > 0 || hasOpen open]
         in (if hasOpen open then 0 else a) + sum (map (pitchOf cfg) (concat verses)) + betweenUnits + b + separator + fromIntegral notes * physicalPagePitch cfg
      _ -> 0
    go _ _ _ open st [] = Right (seal open st)
    go keep isStart relaxed open st verses@(firstVerse : _) =
      let candidates = [k | k <- [1 .. length verses], size st open (take k verses) + psPendingSpace st <= room cfg st]
          available = if null candidates then 0 else last candidates
          selected
            | Map.null unitKeeps = splitAtBreak keep isStart (length verses) available
            | otherwise = maximum (0 : [n | n <- [1 .. available], legalBreak relaxed verses n])
          paragraphCount
            | Map.null unitKeeps = splitAtBreak keep isStart (length verses) available
            | otherwise = maximum (0 : [n | n <- [1 .. available], paragraphBreak relaxed verses n])
          hard = maybe 0 (hardPrefixRows cfg . lbId) (safeHead firstVerse)
          initialUnits = take (1 + length (takeWhile (< hard) (drop 1 (scanl (+) 0 (map length verses))))) verses
          heldLater = or [size column Nothing initialUnits <= room cfg column | column <- normalColumns cfg st]
          -- no empty column holds the whole verse line of the initial rows, which is broken after them
          brokenVerse = empty st && available == 0 && not heldLater && length firstVerse >= hard
          minimumFirst = case safeHead firstVerse of
            Nothing -> 0
            Just line ->
              let (before, after) = extras line line
               in before + pitchOf cfg line + after + (if any ((> 0) . nbLines) (lbNotes line) then physicalSeparator cfg + physicalPagePitch cfg else 0)
       in if hard > 0 && length (concat (take available verses)) < hard && minimumFirst <= physicalCapacity cfg && not brokenVerse
            then
              if empty st && not heldLater
                then Left (hardPrefixFailure cfg (maybe 0 lbId (safeHead firstVerse)))
                else go keep isStart relaxed Nothing (nextColumn cfg (seal open st)) verses
            else
              if selected == 0 && not (empty st)
                then go keep isStart relaxed Nothing (nextColumn cfg (seal open st)) verses
                else
                  if selected == 0 && paragraphCount == 0 && empty st && kAll keep && isStart
                    then go (keep {kAll = False}) isStart relaxed open (st {psUnmet = psUnmet st <> [SplitKept (maybe 0 lbId (safeHead firstVerse))]}) verses
                    else
                      if selected == 0 && paragraphCount == 0 && empty st && maybe False (\bounds -> kAll (bukKeep bounds) && bukParagraph bounds `notElem` relaxed) (boundsOf firstVerse)
                        then
                          let paragraph = maybe 0 bukParagraph (boundsOf firstVerse)
                           in go keep isStart (paragraph : relaxed) open (st {psUnmet = psUnmet st <> [SplitKept paragraph]}) verses
                        else
                          if selected == 0 && available == 0
                            then do
                              let unitKeep = fallbackKeep relaxed firstVerse
                              placed <- placeBoxedParagraph cfg st ident fallbackBefore fallbackAfter unitKeep [(0, line) | line <- firstVerse]
                              let (resumed, continuing) = reopen firstVerse placed
                              go keep False relaxed continuing resumed (drop 1 verses)
                            else do
                              let count
                                    | selected > 0 = selected
                                    | paragraphCount > 0 = paragraphCount
                                    | otherwise = available
                                  (here, later) = splitAt count verses
                                  rows = concat here
                                  forced = selected == 0 && not (null later)
                                  firstId = maybe 0 lbId (safeHead firstVerse)
                                  short =
                                    ( if Map.null unitKeeps
                                        then
                                          [ShortPart FirstPart firstId (kFirst keep) count | forced, isStart, count < kFirst keep]
                                            <> [ShortPart LastPart firstId (kLast keep) (length later) | forced, length later < kLast keep]
                                        else boundaryWarnings forced verses count
                                    )
                                      <> [UnmetKeepNext span' | forced, span' <- linkBreaks verses count]
                              case (safeHead rows, safeHead (reverse rows)) of
                                (Just first, Just last') -> do
                                  let (beforeExtra, afterExtra) = extras first last'
                                      ready = fit cfg st (size st open here)
                                      origin = maybe (psUsed ready) (bsFirst . fst) open
                                      firstGap = if hasOpen open then Map.findWithDefault 0 (lbId first) gaps else 0
                                      before = if hasOpen open then 0 else beforeExtra
                                      bodyState = ready {psUsed = psUsed ready + before + firstGap, psAdjustment = psAdjustment ready - afterExtra}
                                  placed <-
                                    foldl'
                                      ( \acc (index, verse) ->
                                          acc >>= \s ->
                                            let gap = if index == (0 :: Int) then 0 else maybe 0 (\line -> Map.findWithDefault 0 (lbId line) gaps) (safeHead verse)
                                             in foldl' (\lineAcc line -> lineAcc >>= \lineState -> putLine cfg lineState line) (Right (s {psUsed = psUsed s + gap})) verse
                                      )
                                      (Right bodyState)
                                      (zip [0 :: Int ..] here)
                                  let end = psUsed placed + afterExtra
                                      finished = placed {psUsed = end, psAdjustment = psAdjustment ready, psBoxes = psBoxes placed <> [BoxSegment ident origin end], psUnmet = psUnmet placed <> short}
                                  if null later then Right finished else go keep False relaxed Nothing (nextColumn cfg finished) later
                                _ -> Right st

    hasOpen = isJust
    seal Nothing st = st
    seal (Just (segment, after)) st = st {psUsed = psUsed st + after, psBoxes = psBoxes st <> [segment]}
    reopen verse st = case (reverse (psBoxes st), safeHead (reverse verse)) of
      (segment : earlier, Just lastLine)
        | bsBox segment == ident,
          bsLast segment == psUsed st ->
            let (_, after) = extras lastLine lastLine
             in (st {psUsed = psUsed st - after, psBoxes = reverse earlier}, Just (segment, after))
      _ -> (st, Nothing)
    boundsOf unit = safeHead unit >>= (\line -> Map.lookup (lbId line) unitKeeps)
    fallbackKeep relaxed unit = case boundsOf unit of
      Just bounds -> let value = bukKeep bounds in if bukParagraph bounds `elem` relaxed then value {kAll = False} else value
      Nothing -> Keep 1 1 False
    atGroupStart verses bounds = case [bukIndex value | Just value <- map boundsOf verses, bukParagraph value == bukParagraph bounds] of
      index : _ -> index == 0
      [] -> False
    boundary verses n = case (drop (n - 1) verses, drop n verses) of
      (before : _, afterUnit : _) -> case (boundsOf before, boundsOf afterUnit) of
        (Just a, Just b) | bukParagraph a == bukParagraph b -> Just (a, b)
        _ -> Nothing
      _ -> Nothing
    legalBreak relaxed verses n = paragraphBreak relaxed verses n && null (linkBreaks verses n)
    linkBreaks verses n
      | n >= length verses = []
      | otherwise =
          let cut = length (concat (take n verses))
           in [span' | (index, line) <- zip [0 ..] (concat verses), index < cut, Just wanted <- [Map.lookup (lbId line) keepCounts], wanted > cut - index - 1, span' <- Map.findWithDefault [] (lbId line) keepMarks]
    hardLegal verses n
      | Map.null (physicalHardPrefixes cfg) = True
      | otherwise =
          let rows = concat verses
              cut = length (concat (take n verses))
           in and [cut >= offset + required | (offset, line) <- zip [0 ..] (take cut rows), Just (required, _) <- [Map.lookup (lbId line) (physicalHardPrefixes cfg)]]
    paragraphBreak relaxed verses n
      | not (hardLegal verses n) = False
      | otherwise = case boundary verses n of
          Nothing -> True
          Just (a, b) ->
            let keep = bukKeep a
                firstCount = bukIndex a + 1
                lastCount = bukCount b - bukIndex b
             in (not (kAll keep) || bukParagraph a `elem` relaxed)
                  && (not (atGroupStart verses a) || firstCount >= kFirst keep)
                  && lastCount >= kLast keep
    boundaryWarnings forced verses n = case boundary verses n of
      Just (a, b)
        | forced ->
            let keep = bukKeep a
                firstCount = bukIndex a + 1
                lastCount = bukCount b - bukIndex b
             in [ShortPart FirstPart (bukParagraph a) (kFirst keep) firstCount | atGroupStart verses a, firstCount < kFirst keep]
                  <> [ShortPart LastPart (bukParagraph b) (kLast keep) lastCount | lastCount < kLast keep]
      _ -> []

placeRuledKeeping :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
placeRuledKeeping cfg st ruled@FRuled {} later = do
  full <- placeRuled cfg st ruled later
  if movesForFollowing cfg st ruled full later
    then placeRuled cfg (nextColumn cfg (flushPendingRule cfg st)) ruled {frJoined = False} later
    else Right full
placeRuledKeeping cfg st flow later = placeRuled cfg st flow later

-- | Whether a ruled block placed as full goes on to the next column for what it keeps with it.
movesForFollowing :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> PhysicalState -> [FlowAt Sp] -> Bool
movesForFollowing cfg st ruled full later =
  let following = case keepAhead later of
        Just (_, wanted, rest) -> Just (wanted, rest)
        Nothing -> case frBody ruled of
          RuledHeading {} -> Just (1, later)
          _ -> Nothing
   in case following of
        Just (wanted, rest) -> not (empty st) && not (fitsFollowing cfg full wanted rest)
        Nothing -> False

{- | Whether the flows begin with a ruled paragraph or heading whose rule
before shares the area of the rule after before it (root ADR 0449); a
heading that starts a recto page does not share it.
-}
joinsNext :: [FlowAt Sp] -> Bool
joinsNext = \case
  FRuled {frBody = RuledHeading True _ _} : _ -> False
  FRuled {frJoined = True, frBefore = Just _} : _ -> True
  _ -> False

{- | Whether a ruled block that joins the block before it cannot share the
area in this column: the rule after of that block is placed as its own
(root ADR 0449). The block then starts in the next column.
-}
startsAfterOwnRule :: PhysicalState -> FlowAt Sp -> Bool
startsAfterOwnRule st ruled =
  joinsNext [ruled] && isNothing (psJoin st) && not (empty st) && case safeHead (reverse (psSlots st)) of
    Just (lastAt, _) -> or [not (prBefore r) && prAt r >= lastAt | r <- psRules st]
    Nothing -> False

{- | A ruled paragraph in this column: with its rule after waiting to share
its area with the next block's rule before when that block goes on in
this column (golem-driver ADR 0027, 「隣り合う罫線」), or with the area of
its own before the next block when the rule lies in the column. Else the
rule ends the column: its own area at the end of the column is counted
in the block, so that the rule stays in the column (root ADR 0397 I8).
Nothing when the block goes on to the next column.
-}
ruledHere :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Either PhysicalFailure (Maybe PhysicalState)
ruledHere cfg st ruled laterFlows = do
  inside <- ruledLinesHere cfg st ruled laterFlows
  let settled = case (inside, laterFlows) of
        (Just placed, next : later)
          | joinsNext laterFlows -> settlesHere cfg placed next later
          | otherwise -> ruleAfterInColumn cfg ruled placed
        _ -> True
  if settled && (isJust inside || null laterFlows) then Right inside else ruledLinesHere cfg st ruled []

-- | Whether a flow is a ruled block with a rule before of its own.
ruledBefore :: FlowAt Sp -> Bool
ruledBefore = \case
  FRuled {frBefore = Just _} -> True
  _ -> False

{- | Whether the rule after of a ruled block placed lies in the column,
above its notes, or out of it past the end of a column without notes
(root ADR 0450).
-}
ruleAfterInColumn :: PhysicalSettings -> FlowAt Sp -> PhysicalState -> Bool
ruleAfterInColumn cfg ruled placed =
  and [prAt r + rsdWeight side <= limit cfg placed - psNotesUsed placed || outside side r | Just side <- [frAfter ruled], r <- psRules placed, prId r == frId ruled, not (prBefore r)]
  where
    outside side r = case rsdOutside side of
      Just available -> psNotesUsed placed == 0 && prAt r >= limit cfg placed && prAt r + rsdWeight side - limit cfg placed <= available
      Nothing -> False

-- | Whether the block after a rule after that waits takes that rule into its area in the same column.
settlesHere :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Bool
settlesHere cfg st next later = case frBody next of
  RuledHeading {}
    | headingDropsRules cfg next -> False
    | otherwise -> case placeRuled cfg st next later of
        Right placed -> (psPage placed, psColumn placed) == (psPage st, psColumn st) && not (movesForFollowing cfg st next placed later)
        Left _ -> False
  RuledLines {} -> case ruledHere cfg st next later of
    Right (Just placed) -> not (movesForFollowing cfg st next placed later)
    _ -> False

{- | A ruled paragraph placed in this column with the flows after it, or
Nothing when it does not fit the room. An empty column keeps the block
even when it is longer than the room ('fit'), as when a column switch
starts the column down the page; the block does not fit it then and is
broken without rules (golem-driver ADR 0035, root ADR 0397 I8).
-}
ruledLinesHere :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Either PhysicalFailure (Maybe PhysicalState)
ruledLinesHere cfg st ruled ahead = case ruledLinesPlan cfg st ruled ahead of
  Nothing -> Right Nothing
  Just (extent, place)
    | extent > physicalCapacity cfg -> Right Nothing
    | otherwise ->
        let ready = fit cfg st extent
         in if (psPage ready, psColumn ready) /= (psPage st, psColumn st) || extent > room cfg ready then Right Nothing else Just <$> place ready

{- | The extent of a ruled paragraph with the flows after it, and how it is
placed from a state. Its rule after waits to share an area when the flows
after begin with a ruled paragraph that joins it (golem-driver ADR 0027).
-}
ruledLinesPlan :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Maybe (Sp, PhysicalState -> Either PhysicalFailure PhysicalState)
ruledLinesPlan cfg st ruled laterFlows = case frBody ruled of
  RuledLines _ lines' -> case (safeHead lines', safeHead (reverse lines')) of
    (Just first, Just last') ->
      let firstPitch = pitchOf cfg first
          lastPitch = pitchOf cfg last'
          beforeGeometry side = case psJoin st of
            Just pending
              | frJoined ruled ->
                  let priorEnd = pendingFaceEnd pending
                      gap = psUsed st + faceOffset firstPitch (faceOf cfg first) - priorEnd
                      (extra, priorPosition, currentPosition) = rulesSharedGap gap (pendingSide pending) side (lbOverhang first)
                   in (extra, priorEnd + currentPosition, [PlacedRule (pendingId pending) False (priorEnd + priorPosition)])
            _ -> case safeHead (reverse (psSlots st)) of
              Just (priorAt, SLine priorId)
                | psPendingSpace st == 0 ->
                    let priorLine = LineBox priorId [] [] [] 0
                        priorEnd = priorAt + faceOffset (pitchOf cfg priorLine) (faceOf cfg priorLine) + faceOf cfg priorLine
                        gap = psUsed st + faceOffset firstPitch (faceOf cfg first) - priorEnd
                        (extra, position) = ruleBeforeGap gap side (lbOverhang first)
                     in (extra, priorEnd + position, [])
              _ ->
                let (extra, position) = ruleBeforeEdge firstPitch (faceOf cfg first) (if empty st && psUsed st == 0 then side else side {rsdOutside = Nothing}) (lbOverhang first)
                 in (extra, psUsed st + position, [])
          beforeExtra = maybe 0 (\side -> let (extra, _, _) = beforeGeometry side in extra) (frBefore ruled)
          joiningNext = joinsNext laterFlows
          noNotes = psNotesUsed st == 0 && all (null . lbNotes) lines'
          -- the start of the last line box of the block placed here
          lastStart = (if empty st then psUsed st else psUsed st + psPendingSpace st) + beforeExtra + sum (map (pitchOf cfg) lines') - lastPitch
          -- the rule after out of the column, right after the last line, from the start of its box (root ADR 0450)
          outsideAt end start side = if noNotes then ruleAfterOutside lastPitch (faceOf cfg last') (end - start) side else Nothing
          afterGeometry end start side = case (outsideAt end start side, laterFlows) of
            (Just position, _) -> (0, position)
            (_, nextFlow : _)
              | nextLine : _ <- flowLines nextFlow ->
                  let gap = lastPitch - faceOf cfg last' - faceOffset lastPitch (faceOf cfg last') + faceOffset (pitchOf cfg nextLine) (faceOf cfg nextLine)
                      (extra, position) = ruleAfterGap gap side (frNextOverhang ruled)
                   in (extra, faceOffset lastPitch (faceOf cfg last') + faceOf cfg last' + position)
            _ -> ruleAfterEdge lastPitch (faceOf cfg last') lastPitch side {rsdOutside = Nothing}
          afterExtra = if joiningNext then 0 else maybe 0 (fst . afterGeometry (limit cfg st) lastStart) (frAfter ruled)
          extent = beforeExtra + sum (map (pitchOf cfg) lines') + afterExtra
          -- the lines of the block after each line and the area of its rule after, kept from that line's notes (golem-driver ADR 0027)
          belowEach = map (+ afterExtra) (drop 1 (scanr (+) 0 (map (pitchOf cfg) lines')))
          place ready = do
            let origin = psUsed ready
                withBefore = ready {psUsed = origin + beforeExtra}
                putKeeping acc (below, line) = acc >>= \s -> putLineWithReserve True cfg s {psAdjustment = psAdjustment ready - below} line
            placed <- foldl' putKeeping (Right withBefore) (zip belowEach lines')
            let sharedRules = concat [prior | side <- maybe [] pure (frBefore ruled), let (_, _, prior) = beforeGeometry side]
                startRule = [PlacedRule (frId ruled) True position | side <- maybe [] pure (frBefore ruled), let (_, position, _) = beforeGeometry side]
                start = psUsed placed - lastPitch
                end = limit cfg ready
                endRule = [PlacedRule (frId ruled) False (start + snd (afterGeometry end start side)) | not joiningNext, side <- maybe [] pure (frAfter ruled)]
                waiting = if joiningNext then (\side -> PendingRule (frId ruled) side start lastPitch (faceOf cfg last')) <$> frAfter ruled else Nothing
                -- a rule out of the column closes it (root ADR 0450)
                closes = not joiningNext && or [isJust (outsideAt end start side) | Just side <- [frAfter ruled]]
            pure placed {psUsed = if closes then max end (psUsed placed) else psUsed placed + afterExtra, psAdjustment = psAdjustment ready, psRules = psRules placed <> sharedRules <> startRule <> endRule, psJoin = waiting}
       in Just (extent, place)
    _ -> Nothing
  RuledHeading {} -> Nothing

placeRuled :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Either PhysicalFailure PhysicalState
placeRuled cfg st ruled@FRuled {} laterFlows = case frBody ruled of
  RuledLines keep lines' -> case ruledLinesPlan cfg st ruled laterFlows of
    Nothing -> Right st
    Just (inPlace, _)
      -- the block that cannot share the area of the rule after before it starts in the next column (root ADR 0449)
      | startsAfterOwnRule st ruled && least <= physicalCapacity cfg ->
          placeRuled cfg (nextColumn cfg st) ruled {frJoined = False} laterFlows
      | otherwise -> do
          here <- ruledHere cfg st ruled laterFlows
          case here of
            Just placed -> Right placed
            Nothing
              | frJoined ruled && isJust (psJoin st) && not (empty st) ->
                  placeRuled cfg (nextColumn cfg (flushPendingRule cfg st)) ruled {frJoined = False} laterFlows
              | least > physicalCapacity cfg -> placeLines cfg keep True st lines'
              | otherwise ->
                  -- a block an empty column cannot hold with its rules is broken without them (golem-driver ADR 0035)
                  let moved = fit cfg st (room cfg st + 1)
                   in if (psPage moved, psColumn moved) == (psPage st, psColumn st)
                        then placeLines cfg keep True st lines'
                        else placeRuled cfg moved ruled laterFlows
      where
        -- the block in an empty column too, where its rule after may go out of the column at its end (root ADR 0450)
        least = min inPlace (maybe inPlace fst (ruledLinesPlan cfg (nextColumn cfg st) ruled {frJoined = False} laterFlows))
  RuledHeading recto extent lines'
    -- a heading that does not share the area of the rule after that waits takes it as its own before it (root ADR 0449)
    | isJust (psJoin st) && not (joinsNext [ruled] && not (headingDropsRules cfg ruled)) ->
        placeRuled cfg (flushPendingRule cfg st) ruled {frJoined = False} laterFlows
    | isJust (psJoin st) -> do
        joined <- ruledHeadingHere cfg st ruled laterFlows recto extent lines'
        if (psPage joined, psColumn joined) == (psPage st, psColumn st)
          then Right joined
          else placeRuled cfg (nextColumn cfg (flushPendingRule cfg st)) ruled {frJoined = False} laterFlows
    | startsAfterOwnRule st ruled && not (headingDropsRules cfg ruled) ->
        placeRuled cfg (nextColumn cfg st) ruled {frJoined = False} laterFlows
    | otherwise -> ruledHeadingHere cfg st ruled laterFlows recto extent lines'
placeRuled _ st _ _ = Right st

-- | The area of the rule before of a ruled heading at the edge of a column and its place from the start of the heading's box.
headingBeforeEdge :: PhysicalSettings -> Int -> RuleSide -> LineBox -> (Sp, Sp)
headingBeforeEdge cfg firstId side line =
  let size = faceOf cfg line
      virtualPitch = maybe (pitchOf cfg line) (\(firstFaceAt, _) -> 2 * firstFaceAt + size) (Map.lookup firstId (physicalHeadingBounds cfg))
   in ruleBeforeEdge virtualPitch size side (lbOverhang line)

-- | The end of a heading's face and the space after it to the end of its box.
headingLastFace :: PhysicalSettings -> Int -> Sp -> LineBox -> (Sp, Sp)
headingLastFace cfg firstId extent line = case Map.lookup firstId (physicalHeadingBounds cfg) of
  Nothing -> let pitch = pitchOf cfg line in (extent - pitch + faceOffset pitch (faceOf cfg line) + faceOf cfg line, pitch - faceOf cfg line - faceOffset pitch (faceOf cfg line))
  Just (_, lastFaceEnd) -> (lastFaceEnd, extent - lastFaceEnd)

{- | The box at the end of a heading that its rule after takes at the end
of a column: where it starts from the start of the heading's box, its
pitch and its face.
-}
headingEndBox :: PhysicalSettings -> Int -> Sp -> LineBox -> (Sp, Sp, Sp)
headingEndBox cfg firstId extent line =
  let (faceEnd, trailing) = headingLastFace cfg firstId extent line
      size = faceOf cfg line
   in case Map.lookup firstId (physicalHeadingBounds cfg) of
        Nothing -> (extent - pitchOf cfg line, pitchOf cfg line, size)
        Just _ -> (faceEnd - size - trailing, 2 * trailing + size, size)

-- | Whether an empty column cannot hold a ruled heading with its rules at its edges, so that it drops them (golem-driver ADR 0035).
headingDropsRules :: PhysicalSettings -> FlowAt Sp -> Bool
headingDropsRules cfg = \case
  ruled@FRuled {frBody = RuledHeading _ extent lines'} ->
    let firstId = maybe 0 lbId (safeHead lines')
        startExtra = sum [fst (headingBeforeEdge cfg firstId side line) | Just side <- [frBefore ruled], Just line <- [safeHead lines']]
        noteCount = sum [nbLines note | line <- lines', note <- lbNotes line]
        -- the rule after at the end of the column, out of it when it may be (root ADR 0450)
        endExtra =
          sum
            [ fst (ruleAfterEdge pitch face (physicalCapacity cfg - startExtra - base) (if noteCount == 0 then side else side {rsdOutside = Nothing}))
            | Just side <- [frAfter ruled],
              Just line <- [safeHead (reverse lines')],
              let (base, pitch, face) = headingEndBox cfg firstId extent line
            ]
        headingNotes = fromIntegral noteCount * physicalPagePitch cfg + (if noteCount > 0 then physicalSeparator cfg else 0)
     in startExtra + extent + endExtra + headingNotes > physicalCapacity cfg
  _ -> False

-- | Whether a heading's rule after waits for the next block, or is in the gap before the next line, or at the end of the column.
data HeadingAfter = AfterWaiting | AfterInterior | AfterEdge
  deriving stock (Eq)

{- | A ruled heading from a state: its rule before shares the area of the
rule after that waits (root ADR 0449), or is its own; its rule after
waits for the next block that shares its area in this column, or is its
own.
-}
ruledHeadingHere :: PhysicalSettings -> PhysicalState -> FlowAt Sp -> [FlowAt Sp] -> Bool -> Sp -> [LineBox] -> Either PhysicalFailure PhysicalState
ruledHeadingHere cfg st ruled@FRuled {} laterFlows recto extent lines' = do
  let firstId = maybe 0 lbId (safeHead lines')
      firstLine = safeHead lines'
      lastLine = safeHead (reverse lines')
      joiningNext = joinsNext laterFlows && isJust (frAfter ruled)
      -- the rule after that waits for the next block, from the start of the heading's box
      waitingFrom start = case (frAfter ruled, lastLine) of
        (Just side, Just line) | joiningNext -> let (base, pitch, face) = headingEndBox cfg firstId extent line in Just (PendingRule (frId ruled) side (start + base) pitch face)
        _ -> Nothing
      headingState = if recto then parityStart cfg odd st else keepFollowingWaiting cfg True waitingFrom st extent lines' laterFlows
      beforeEdge = headingBeforeEdge cfg firstId
      -- where the heading's face starts in its box
      faceAt line = maybe (faceOffset (pitchOf cfg line) (faceOf cfg line)) fst (Map.lookup firstId (physicalHeadingBounds cfg))
      {- The rule before as a ruled paragraph's (golem-driver ADR 0027, root
      ADR 0397 「段落の罫線」): in the area it shares with the rule after
      that waits (root ADR 0449); out of the column only at the start of a
      column at the edge of the type area (golem-driver ADR 0040); after a
      line, in the gap between the faces; else in the heading's own area,
      as after the rule after of a ruled paragraph, which takes its own
      area in that gap. Its area, its place from the start of the
      heading's box, and the rule after it shares the area with.
      -}
      beforeShared at side line = case psJoin at of
        Just pending
          | frJoined ruled ->
              let priorEnd = pendingFaceEnd pending
                  (extra, priorPosition, position) = rulesSharedGap (psUsed at + faceAt line - priorEnd) (pendingSide pending) side (lbOverhang line)
               in (extra, priorEnd + position - psUsed at, [PlacedRule (pendingId pending) False (priorEnd + priorPosition)])
        _ -> let (extra, position) = beforeGeometry at side line in (extra, position, [])
      beforeGeometry at side line = case safeHead (reverse (psSlots at)) of
        Just (priorAt, SLine priorId)
          | psPendingSpace at == 0 && null [r | r <- psRules at, not (prBefore r), prAt r >= priorAt] ->
              let priorLine = LineBox priorId [] [] [] 0
                  priorEnd = priorAt + faceOffset (pitchOf cfg priorLine) (faceOf cfg priorLine) + faceOf cfg priorLine
                  (extra, position) = ruleBeforeGap (psUsed at + faceAt line - priorEnd) side (lbOverhang line)
               in (extra, priorEnd + position - psUsed at)
        _ -> beforeEdge (if empty at && psUsed at == 0 then side else side {rsdOutside = Nothing}) line
      {- The rule after as a ruled paragraph's (golem-driver ADR 0027, root
      ADR 0397 「段落の罫線」): in the middle of a column, in the gap between
      the faces with its outer space and the overhang of the next line
      (`max(0, i + w + o + r - g)`), unless the next block has a rule
      before of its own; else, at the end of the column, without the
      outer space. Its area and its place from the start of the heading's
      box.
      -}
      afterGeometry end start interior side line =
        let (faceEnd, trailing) = headingLastFace cfg firstId extent line
         in case (outsideAt end start side line, laterFlows) of
              (Just position, _) -> (0, position)
              (_, nextFlow : _)
                | interior,
                  not (ruledBefore nextFlow),
                  nextLine : _ <- flowLines nextFlow ->
                    let gap = trailing + faceOffset (pitchOf cfg nextLine) (faceOf cfg nextLine)
                        (extra, position) = ruleAfterGap gap side (frNextOverhang ruled)
                     in (extra, faceEnd + position)
              _ ->
                let (base, pitch, face) = headingEndBox cfg firstId extent line
                    (extra, position) = ruleAfterEdge pitch face pitch side {rsdOutside = Nothing}
                 in (extra, base + position)
      noNotes = psNotesUsed headingState == 0 && all (null . lbNotes) lines'
      -- the rule after out of the column, right after the heading, from the start of its box, for the end of the column and the start of the box (root ADR 0450)
      outsideAt end start side line =
        let (base, pitch, face) = headingEndBox cfg firstId extent line
         in if noNotes then (base +) <$> ruleAfterOutside pitch face (end - start - base) side else Nothing
      beforeExtra = maybe 0 (\side -> maybe 0 (\line -> let (extra, _, _) = beforeShared headingState side line in extra) firstLine) (frBefore ruled)
      -- where the heading's box starts when it is placed from headingState
      startHere = (if empty headingState then psUsed headingState else psUsed headingState + psPendingSpace headingState) + beforeExtra
      afterExtraOf mode
        | mode == AfterWaiting = 0
        | otherwise = maybe 0 (\side -> maybe 0 (fst . afterGeometry (limit cfg headingState) startHere (mode == AfterInterior) side) lastLine) (frAfter ruled)
      -- the state the heading is placed from, and how it is placed there, with its rule after waiting, interior or at the end of the column
      attempt mode =
        let afterExtra = afterExtraOf mode
            headingSize = beforeExtra + headingNeed cfg headingState extent lines' + afterExtra
            adjustedException = empty headingState && psAdjustment headingState < 0 && headingSize > room cfg headingState && headingSize <= physicalCapacity cfg - psUsed headingState - psNotesUsed headingState
            ready =
              if adjustedException
                then headingState {psPendingSpace = 0, psBlankActive = False, psBlankSpans = [], psUnmet = psUnmet headingState <> [TallHeadingExtent firstId extent (room cfg headingState)]}
                else fit cfg headingState headingSize
            place = do
              let origin = psUsed ready
              placed0 <- putHeading cfg (ready {psUsed = origin + beforeExtra, psAdjustment = psAdjustment ready - afterExtra}) firstId extent lines'
              let placed = placed0 {psAdjustment = psAdjustment ready}
                  -- the same column as headingState: the geometry of its fit, the place from origin
                  before = [(origin + position, shared) | side <- maybe [] pure (frBefore ruled), line <- maybe [] pure firstLine, let (_, position, shared) = beforeShared headingState side line]
                  startRule = [PlacedRule (frId ruled) True at | (at, _) <- before]
                  sharedRules = concatMap snd before
                  start = psUsed placed - extent
                  end = limit cfg ready
                  endRule = [PlacedRule (frId ruled) False (start + snd (afterGeometry end start (mode == AfterInterior) side line)) | mode /= AfterWaiting, side <- maybe [] pure (frAfter ruled), line <- maybe [] pure lastLine]
                  waiting = if mode == AfterWaiting then waitingFrom start else Nothing
                  -- a rule out of the column closes it (root ADR 0450)
                  closes = mode /= AfterWaiting && or [isJust (outsideAt end start side line) | Just side <- [frAfter ruled], Just line <- [lastLine]]
              pure placed {psUsed = if closes then max end (psUsed placed) else psUsed placed + afterExtra, psRules = psRules placed <> sharedRules <> startRule <> endRule, psJoin = waiting}
         in (ready, place)
      moves ready = (psPage ready, psColumn ready) /= (psPage headingState, psColumn headingState)
  if extent > physicalCapacity cfg
    then Left (PhysicalHeadingTooTall firstId)
    else
      if headingDropsRules cfg ruled
        then case frAfter ruled of
          Just _ -> placeRuled cfg headingState ruled {frAfter = Nothing, frJoined = False} laterFlows
          Nothing -> case frBefore ruled of
            Just _ -> placeRuled cfg headingState ruled {frBefore = Nothing, frJoined = False} laterFlows
            Nothing -> placeHeading cfg headingState firstId extent lines'
        else do
          -- the interior rule after while it and its area lie in the column, else the rule at the end of the column (root ADR 0397 I8)
          let (insideReady, insidePlace) = attempt AfterInterior
              (edgeReady, edgePlace) = attempt AfterEdge
              (waitingReady, waitingPlace) = attempt AfterWaiting
              atEnd
                | moves edgeReady = placeRuled cfg edgeReady ruled laterFlows
                | otherwise = edgePlace
              own
                | moves insideReady = atEnd
                | otherwise = do
                    inside <- insidePlace
                    if ruleAfterInColumn cfg ruled inside then Right inside else atEnd
          -- the rule after waits when the next block shares its area in this column (root ADR 0449)
          case laterFlows of
            next : later
              | joiningNext && not (moves waitingReady) -> do
                  waited <- waitingPlace
                  if settlesHere cfg waited next later then Right waited else own
            _ -> own
ruledHeadingHere _ st _ _ _ _ _ = Right st

safeHead :: [a] -> Maybe a
safeHead [] = Nothing
safeHead (x : _) = Just x

flushPendingRule :: PhysicalSettings -> PhysicalState -> PhysicalState
flushPendingRule cfg st = case psJoin st of
  Nothing -> st
  Just pending ->
    let end = limit cfg st
        -- out of the column past its end, which closes the column (root ADR 0450)
        outside = if psNotesUsed st == 0 then ruleAfterOutside (pendingPitch pending) (pendingFace pending) (end - pendingBase pending) (pendingSide pending) else Nothing
        (extra, position) = ruleAfterEdge (pendingPitch pending) (pendingFace pending) (pendingPitch pending) (pendingSide pending) {rsdOutside = Nothing}
     in case outside of
          Just at -> st {psUsed = max end (psUsed st), psRules = psRules st <> [PlacedRule (pendingId pending) False (pendingBase pending + at)], psJoin = Nothing}
          Nothing -> st {psUsed = psUsed st + extra, psRules = psRules st <> [PlacedRule (pendingId pending) False (pendingBase pending + position)], psJoin = Nothing}

waitFor :: Unmet -> (Int, Bool) -> PhysicalState -> PhysicalState
waitFor unmet (required, linesOnly) st =
  let combined = maximum (required : [n | (_, _, _, _, n, _) <- psWaits st])
      onlyLines = linesOnly || or [flag | (_, _, _, _, _, flag) <- psWaits st]
      prior = [(u, page, column, count, combined, onlyLines) | (u, page, column, count, _, _) <- psWaits st]
   in st {psWaits = prior <> [(unmet, psPage st, psColumn st, length (psSlots st), combined, onlyLines)]}

waitForPrior :: Unmet -> (Int, Bool) -> PhysicalState -> PhysicalState
waitForPrior unmet required st
  | empty st || not (null (psDeferred st)) = st {psUnmet = psUnmet st <> [unmet]}
  | otherwise = waitFor unmet required st

ceilDiv :: Integer -> Integer -> Integer
ceilDiv numerator denominator = negate (negate numerator `div` denominator)

{- | A heading remains one slot, while its note bodies use the same physical
reservation and continuation rules as body lines.
-}
putHeading :: PhysicalSettings -> PhysicalState -> Int -> Sp -> [LineBox] -> Either PhysicalFailure PhysicalState
putHeading cfg st firstId extent lines' = do
  let line = LineBox firstId (concatMap lbNotes lines') (concatMap lbLabels lines') (concatMap lbMarks lines') 0
      settings = cfg {physicalPitches = Map.insert firstId extent (physicalPitches cfg)}
  placed <- putLine settings st line
  pure placed {psSlots = psSlots st <> [(psUsed st, SHeading firstId (length lines'))]}

headingNeed :: PhysicalSettings -> PhysicalState -> Sp -> [LineBox] -> Sp
headingNeed cfg st extent lines' =
  let notes = sum [nbLines note | line <- lines', note <- lbNotes line]
      separator = if notes > 0 && psNotesUsed st == 0 then physicalSeparator cfg else 0
      complete = extent + separator + fromIntegral notes * physicalPagePitch cfg
   in if complete <= physicalCapacity cfg
        then complete
        else extent + separator + (if notes > 0 then physicalPagePitch cfg else 0)

placeHeading :: PhysicalSettings -> PhysicalState -> Int -> Sp -> [LineBox] -> Either PhysicalFailure PhysicalState
placeHeading cfg st firstId extent lines'
  | extent > physicalCapacity cfg = Left (PhysicalHeadingTooTall firstId)
  | empty st && psAdjustment st < 0 && required > room cfg st && required <= physicalCapacity cfg - psUsed st - psNotesUsed st =
      let ready = st {psPendingSpace = 0, psBlankActive = False, psBlankSpans = [], psUnmet = psUnmet st <> [TallHeadingExtent firstId extent (room cfg st)]}
       in putHeading cfg ready firstId extent lines'
  | otherwise = putHeading cfg (fit cfg st required) firstId extent lines'
  where
    required = headingNeed cfg st extent lines'

placeCode :: PhysicalSettings -> PhysicalState -> CodeGeometry -> Sp -> Int -> Keep -> Bool -> [LineBox] -> Either PhysicalFailure PhysicalState
placeCode cfg st0 geometry caption first keep continued rows0 = do
  res <- placeCodeStep Nothing (maybe 0 lbId (safeHead rows0)) True cfg st0 geometry caption first keep continued rows0
  case res of
    Right st -> Right st
    Left (st, _, _) -> Right st

-- | 'placeCode' of a code block by the id of its first row, up to the end of a page.
placeCodeStep :: Maybe Int -> Int -> Bool -> PhysicalSettings -> PhysicalState -> CodeGeometry -> Sp -> Int -> Keep -> Bool -> [LineBox] -> Either PhysicalFailure (Either (PhysicalState, Bool, [LineBox]) PhysicalState)
placeCodeStep targetP ident isFirst0 cfg st0 geometry caption first keep continued = go False st0 isFirst0
  where
    pitch = physicalPagePitch cfg
    areasOf st = physicalAvoid cfg (psPage st) (psColumn st) (psSet st) ident
    -- the areas of the frames of wrap around that end the room of the column from a position before its end (root ADR 0456)
    cutsRoom st p = [a | (a, b) <- areasOf st, b > p, a < limit cfg st - psNotesUsed st]
    stepCol st' isFirst' rows' =
      let next = nextColumn cfg st'
       in case targetP of
            Just tp | psPage next > tp -> Right (Left (next, isFirst', rows'))
            _ -> go False next isFirst' rows'
    -- past a frame, as at the top of a column (root ADR 0456)
    movedTo v st = st {psUsed = v, psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
    -- @unkept@: no place of the column, empty or with only headings, holds a part of the keep of the block,
    -- so its rows are placed there as many as fit (root ADR 0811)
    go unkept st isFirst rows = case rows of
      [] -> Right (Right st)
      firstRow : _ ->
        let total = length rows
            captionLength = if isFirst then caption else 0
            minimumRows = Decide.codeLeast first isFirst total
            wantedRows = Decide.codeFirstRows keep isFirst minimumRows total
            spanOf n = captionLength + fromIntegral (codeSpan geometry (n + if continued && n < total then 1 else 0)) * pitch
            minimumExtent = spanOf minimumRows
            originOf s = psUsed s + (if empty s then 0 else psPendingSpace s)
            origin = originOf st
            fittingAt s =
              let boundarySpace = originOf s - psUsed s
                  before = minimum (room cfg s - boundarySpace : [max 0 (a - originOf s) | a <- cutsRoom s (originOf s)])
                  fullNeed n = spanOf n + fromIntegral (sum [nbLines note | row <- take n rows, note <- lbNotes row]) * pitch + (if psNotesUsed s == 0 && not (all (null . lbNotes) (take n rows)) then physicalSeparator cfg else 0)
               in length (takeWhile (\n -> fullNeed n <= before) [1 .. total])
            keptAt = Decide.codeRowsKept keep isFirst minimumRows total . fittingAt
            fittingRows = fittingAt st
            keptRowCount = Decide.codeRowsKept keep isFirst minimumRows total fittingRows
            minimumNeed = headingNeed cfg st minimumExtent (take minimumRows rows)
            count
              | keptRowCount > 0 = keptRowCount
              | not unkept = 0
              | fittingRows >= minimumRows = fittingRows
              | empty st && null (cutsRoom st origin) && minimumNeed <= physicalCapacity cfg = minimumRows
              | otherwise = 0
            placeRows = do
              let (here, later) = splitAt count rows
                  gridLines = codeSpan geometry (count + if continued && not (null later) then 1 else 0)
                  extent = spanOf count
                  ready = fit cfg st (headingNeed cfg st extent here)
                  slot = SCode (lbId firstRow) count gridLines
                  notes = concatMap lbNotes here
              attached <-
                if null notes
                  then Right (putSlot ready extent slot (concatMap lbLabels here) (concatMap lbMarks here))
                  else do
                    let virtual = LineBox (lbId firstRow) notes (concatMap lbLabels here) (concatMap lbMarks here) 0
                        settings = cfg {physicalPitches = Map.insert (lbId firstRow) extent (physicalPitches cfg)}
                    withNotes <- putLine settings ready virtual
                    pure withNotes {psSlots = psSlots ready <> [(psUsed ready, slot)]}
              let placed = if Decide.shortCodePart keep isFirst total count then attached {psUnmet = psUnmet attached <> [ShortCodePart ident]} else attached
              -- the next part past a frame in the column, or in the next column
              if null later
                then Right (Right placed)
                else
                  if null (cutsRoom placed (psUsed placed))
                    then stepCol placed False later
                    else go False placed False later
            result
              | minimumExtent > physicalCapacity cfg = Left (PhysicalCodeTooTall (lbId firstRow))
              | minimumNeed > physicalCapacity cfg = case [nbId note | row <- take minimumRows rows, note <- lbNotes row] of
                  note : _ -> Left (PhysicalFootnoteTooTall note)
                  [] -> Left (PhysicalCodeTooTall (lbId firstRow))
              | count > 0 = placeRows
              | not unkept && (empty st || headingOnly st) = case spotIn cfg st ident origin (spanOf wantedRows) of
                  SpotAt v | v /= origin && keptAt (movedTo v st) > 0 -> go False (movedTo v st) isFirst rows
                  _ -> go True st isFirst rows
              | null (cutsRoom st origin) = stepCol st isFirst rows
              | otherwise = case spotIn cfg st ident origin (if unkept then minimumExtent else spanOf wantedRows) of
                  SpotAt v | v /= origin -> go unkept (movedTo v st) isFirst rows
                  SpotUnplaced -> Right (Right st {psUnmet = psUnmet st <> [UnplacedBlock ident]})
                  _ -> stepCol st isFirst rows
         in result

{- | Reserve each indivisible table part before accepting its notes. A
header's note cannot consume the space needed by the first body row.
-}
tableNeed :: PhysicalSettings -> PhysicalState -> Bool -> [LineBox] -> Sp
tableNeed cfg st complete lines' =
  let count = sum [nbLines note | line <- lines', note <- lbNotes line]
      notes = if complete then count else min 1 count
      separator = if count > 0 && psNotesUsed st == 0 then physicalSeparator cfg else 0
   in fromIntegral (length lines' + notes) * physicalPagePitch cfg + separator

checkTableNotes :: PhysicalSettings -> [LineBox] -> Either PhysicalFailure ()
checkTableNotes cfg lines' =
  case [nbId note | line <- lines', note <- lbNotes line] of
    ident : _ | tableNeed cfg (initial cfg) False lines' > physicalCapacity cfg -> Left (PhysicalFootnoteTooTall ident)
    _ -> Right ()

tableReady :: PhysicalSettings -> PhysicalState -> Sp -> [LineBox] -> PhysicalState
tableReady cfg st before lines' =
  let space = if empty st then 0 else before
      required = tableNeed cfg st False lines'
   in if required + space + (if empty st then 0 else psPendingSpace st) <= room cfg st
        then fit cfg st (required + space)
        else tableReady cfg (nextColumn cfg st) before lines'

{- | A table placed by @at@ with the body rows that keep-first-rows and
keep-last-rows ask for on each side of every break (root ADR 0646): from
here, or else from the start of the next column once; else as before
them, recorded ('UnkeptTableRows'). With both 1, as before them.
-}
keptRows :: PhysicalSettings -> PhysicalState -> Int -> (Maybe (Int, Int) -> PhysicalState -> Either PhysicalFailure (Maybe PhysicalState)) -> Either PhysicalFailure PhysicalState
keptRows cfg st ident at
  | keeps == (1, 1) = ordinary st
  | otherwise =
      at (Just keeps) st >>= \case
        Just placed -> Right placed
        Nothing
          | empty st -> unkept <$> ordinary st
          | otherwise -> let moved = nextColumn cfg st in at (Just keeps) moved >>= maybe (unkept <$> ordinary moved) Right
  where
    keeps = (pbKeepFirstRows (physicalBreaking cfg), pbKeepLastRows (physicalBreaking cfg))
    ordinary s = fromMaybe s <$> at Nothing s
    unkept placed = placed {psUnmet = psUnmet placed <> [UnkeptTableRows ident]}

{- | The body rows of a table in each column they are placed in, in order,
of the columns closed after @before@ and the column of @after@.
-}
rowPartsOf :: PhysicalState -> PhysicalState -> [[LineBox]] -> [Int]
rowPartsOf before after rows =
  let firsts = IS.fromList [lbId l | l : _ <- rows]
      closed = reverse (takeWhile (\po -> (poNumber po, poColumn po) >= (psPage before, psColumn before)) (psDone after))
      columns = [poSlots po | po <- closed] <> [psSlots after]
   in filter (> 0) [length [() | (_, SLine l) <- slots, IS.member l firsts] | slots <- columns]

-- | Whether every break has kf parts or more before it and kl or more after it (root ADR 0646).
keptIn :: (Int, Int) -> [Int] -> Bool
keptIn (kf, kl) parts = all (>= kf) (take (length parts - 1) parts) && all (>= kl) (drop 1 parts)

placeTable :: Maybe (Int, Int) -> PhysicalSettings -> PhysicalState -> Int -> Sp -> [LineBox] -> [[LineBox]] -> [LineBox] -> Bool -> Either PhysicalFailure (Maybe PhysicalState)
placeTable keeps cfg st0 ident before header rows caption below = do
  let pitch = physicalPagePitch cfg
      firstRow = fromMaybe [] (safeHead rows)
      captionRows = if not below || length rows <= 1 then caption else []
      firstPart = (if below then [] else caption) <> header <> firstRow <> (if below then captionRows else [])
      minimumExtent = fromIntegral (length firstPart) * pitch
      failKind = if not (null captionRows) then PhysicalTableCaptionTooTall ident else PhysicalTableTooTall ident
      rowTooTall = any (\row -> fromIntegral (length header + length row) * pitch > physicalCapacity cfg) rows
      lastRow = fromMaybe [] (safeHead (reverse rows))
      lastCaptionTooTall = below && fromIntegral (length header + length lastRow + length caption) * pitch > physicalCapacity cfg
      repeated = [line {lbNotes = [], lbLabels = [], lbMarks = []} | line <- header]
      remainingParts = [repeated <> row <> (if below && index == length rows - 1 then caption else []) | (index, row) <- zip [1 ..] (drop 1 rows)]
  if minimumExtent > physicalCapacity cfg
    then Left failKind
    else
      if rowTooTall
        then Left (PhysicalTableTooTall ident)
        else
          if lastCaptionTooTall
            then Left (PhysicalTableCaptionTooTall ident)
            else do
              mapM_ (checkTableNotes cfg) (firstPart : remainingParts)
              let ready = tableReady cfg st0 before firstPart
                  start0 = ready {psUsed = psUsed ready + if empty ready then 0 else before}
                  reserve = fromIntegral (length header + length firstRow) * pitch
                  continue start = do
                    placedCaption <- if below then Right start else placeTableLinesReserved cfg reserve start caption
                    placeTableRows keeps cfg ident header rows caption below placedCaption
              -- the header row and the first row off the frames of wrap around (root ADR 0456)
              case spotIn cfg start0 ident (psUsed start0) minimumExtent of
                SpotAt v -> continue start0 {psUsed = v}
                SpotUnplaced -> Right (Just ready {psUnmet = psUnmet ready <> [UnplacedBlock ident]})
                SpotNone -> placeTable keeps cfg (nextColumn cfg ready) ident before header rows caption below

{- | A table within page or spread retention (root ADR 0377 and root ADR
0401): whole rows go on in the next column, the header and the first row
may be in different columns of the unit, and the header is repeated only
where a new physical page begins. A lower caption is kept in the unit of
the last row.
-}
placeTableAcross :: PhysicalSettings -> KeepParts -> Golem.Syntax.SrcSpan -> PhysicalState -> Int -> Sp -> [LineBox] -> [[LineBox]] -> [LineBox] -> Bool -> Either PhysicalFailure PhysicalState
placeTableAcross cfg unit source st0 ident before header rows caption below = do
  let capacity = physicalCapacity cfg
      columns = fromIntegral (max 1 (csColumns (psSet st0)))
      rowTooTall = any (\row -> extent row > capacity || extent header > capacity || extent header + extent row > capacity * columns) rows
  if not (null caption) && extent caption > capacity
    then Left (PhysicalTableCaptionTooTall ident)
    else
      if rowTooTall
        then Left (PhysicalTableTooTall ident)
        else do
          mapM_ (checkTableNotes cfg) (caption : header : rows)
          let started
                | empty st0 = st0
                | before + psPendingSpace st0 <= room cfg st0 = st0 {psUsed = psUsed st0 + psPendingSpace st0 + before, psPendingSpace = 0, psBlankActive = False, psBlankSpans = []}
                | otherwise = nextColumn cfg st0
              lowered = below && not (null caption)
              bodyRows = if lowered then take (length rows - 1) rows else rows
              groups = [(GroupCaption, caption) | not below, not (null caption)] <> [(GroupHeader, header) | not (null header)] <> [(GroupRow, row) | row <- bodyRows]
          placed <- go started (psUsed started) Nothing groups
          if lowered then lowerCaption placed else Right (finish placed)
  where
    pitch = physicalPagePitch cfg
    extent ls = fromIntegral (length ls) * pitch
    repeated = [line {lbNotes = [], lbLabels = [], lbMarks = []} | line <- header]
    record st first headerEnd
      | psUsed st <= first = st
      | otherwise = st {psTables = psTables st <> [TableSegment ident first headerEnd (psUsed st - pitch)]}
    finish (st, first, headerEnd) = record st first headerEnd
    fits st ls = tableNeed cfg st True ls <= room cfg st
    go st first headerEnd [] = Right (st, first, headerEnd)
    go st first headerEnd groups@((kind, ls) : remaining)
      | fits st ls || empty st = do
          placed <- placeTableLinesReserved cfg 0 st ls
          let (first', headerEnd') = case kind of
                GroupCaption -> (psUsed placed, headerEnd)
                GroupHeader -> (first, Just (psUsed placed - pitch))
                GroupRow -> (first, headerEnd)
          go placed first' headerEnd' remaining
      | otherwise = do
          let fresh = nextColumn cfg (record st first headerEnd)
          if kind == GroupRow && psPage fresh /= psPage st && not (null repeated)
            then do
              withHeader <- placeTableLinesReserved cfg 0 fresh repeated
              let headerEnd' = Just (psUsed withHeader - pitch)
              if fits withHeader ls
                then go withHeader (psUsed fresh) headerEnd' groups
                else do
                  -- a header and a row taller than one column: the row in the next column of the page
                  let next = nextColumn cfg (record withHeader (psUsed fresh) headerEnd')
                  placed <- placeTableLinesReserved cfg 0 next ls
                  go placed (psUsed next) Nothing remaining
            else go fresh (psUsed fresh) Nothing groups
    -- the last row and the lower caption are retained together in the unit
    lowerCaption (st, first, headerEnd) = do
      let closed = record st first headerEnd
          lastRow = concat (take 1 (reverse rows))
          tailOf at = do
            let mustRepeat = psPage at /= psPage st && not (null repeated) && not (null lastRow)
            (rowPlaced, rowFirst, rowHeader) <-
              if mustRepeat
                then do
                  withHeader <- placeTableLinesReserved cfg 0 at repeated
                  go withHeader (psUsed at) (Just (psUsed withHeader - pitch)) [(GroupRow, lastRow)]
                else go at (psUsed at) Nothing [(GroupRow, lastRow) | not (null lastRow)]
            placeCaption (record rowPlaced rowFirst rowHeader)
      (_, PhysicalCursor kept) <-
        retainPhysicalPart cfg unit source "表の末尾とキャプション" (PhysicalCursor closed) $ \(PhysicalCursor at) -> do
          done <- tailOf at
          pure ((), map lbId (lastRow <> caption), PhysicalCursor done)
      Right kept
    placeCaption st = placeTableLinesReserved cfg 0 (if fits st caption || empty st then st else nextColumn cfg st) caption

data TableGroup = GroupCaption | GroupHeader | GroupRow
  deriving stock (Eq)

placeTableLinesReserved :: PhysicalSettings -> Sp -> PhysicalState -> [LineBox] -> Either PhysicalFailure PhysicalState
placeTableLinesReserved cfg reserve = go
  where
    go st [] = Right st
    go st (line : rest) = do
      let later = reserve + fromIntegral (length rest) * physicalPagePitch cfg
          adjusted = st {psAdjustment = psAdjustment st - later}
      placed <- putLineWithReserve True cfg adjusted line
      go (placed {psAdjustment = psAdjustment st}) rest

{- | The rows of a table from its header row. With @keeps@, a break keeps
keep-first-rows body rows or more before it and keep-last-rows or more
after it, moved back over the rows of the part in the column when the
rows after it are too few; none when no break of the column does
(root ADR 0646).
-}
placeTableRows :: Maybe (Int, Int) -> PhysicalSettings -> Int -> [LineBox] -> [[LineBox]] -> [LineBox] -> Bool -> PhysicalState -> Either PhysicalFailure (Maybe PhysicalState)
placeTableRows keeps cfg ident header rows caption below startingState = do
  let headerStart = psUsed startingState
      following = fromMaybe [] (safeHead rows) <> (if below && length rows <= 1 then caption else [])
  withHeader <- placeTableLinesReserved cfg (fromIntegral (length following) * pitch) startingState header
  go headerStart True True [] withHeader rows
  where
    pitch = physicalPagePitch cfg
    -- a part of the table, with the header row or not
    finish start headed st
      | psUsed st <= start = st
      | otherwise =
          let segment = TableSegment ident start (if null header || not headed then Nothing else Just (start + fromIntegral (length header - 1) * pitch)) (psUsed st - pitch)
           in st {psTables = psTables st <> [segment]}
    go start headed _ _ st [] = Just <$> (if below then placeTableLinesReserved cfg 0 (finish start headed st) caption else Right (finish start headed st))
    go start headed isFirst part st (row : rest) = do
      let lastCaption = if below && null rest then caption else []
          withLastCaption = row <> lastCaption
          firstRow = psUsed st == start + (if headed then fromIntegral (length header) * pitch else 0)
          -- a row over a frame of wrap around goes on past it in the column, without the header row again (root ADR 0456)
          past = clearFrom (physicalAvoid cfg (psPage st) (psColumn st) (psSet st) ident) (psUsed st) (fromIntegral (length withLastCaption) * pitch)
          moved = (finish start headed st) {psUsed = past}
      if past /= psUsed st && tableNeed cfg moved True withLastCaption <= room cfg moved
        then go past False isFirst part moved (row : rest)
        else
          if past == psUsed st && (tableNeed cfg st True withLastCaption <= room cfg st || firstRow)
            then do
              placed <- placeTableLinesReserved cfg (fromIntegral (length lastCaption) * pitch) st row
              go start headed isFirst (part <> [(start, headed, st, row : rest)]) placed rest
            else case keeps of
              Nothing -> breakBefore start headed st (row : rest)
              Just (kf, kl) ->
                let kept = length part - max 0 (kl - length (row : rest))
                 in if kept < kf || (not isFirst && kept < kl)
                      then Right Nothing
                      else case drop kept part of
                        (startk, headedk, stk, rowsk) : _ -> breakBefore startk headedk stk rowsk
                        [] -> breakBefore start headed st (row : rest)
    -- the part closed here and the rows from the next column, the header row again
    breakBefore start headed st = \case
      [] -> go start headed False [] st []
      remaining@(row : rest) -> do
        let lastCaption = if below && null rest then caption else []
            withLastCaption = row <> lastCaption
            fresh = nextColumn cfg (finish start headed st)
            repeated = [line {lbNotes = [], lbLabels = [], lbMarks = []} | line <- header]
            ready0 = tableReady cfg fresh 0 (repeated <> withLastCaption)
            -- the header row again and the row off the frames (root ADR 0456)
            ready = case spotIn cfg ready0 ident (psUsed ready0) (fromIntegral (length repeated + length withLastCaption) * pitch) of
              SpotAt v -> ready0 {psUsed = v}
              _ -> ready0
        withHeader <- placeTableLinesReserved cfg (fromIntegral (length withLastCaption) * pitch) ready repeated
        go (psUsed ready) True False [] withHeader remaining

breakAt :: PhysicalSettings -> BreakKind -> PhysicalState -> PhysicalState
breakAt cfg kind st = case kind of
  BreakColumn
    -- a waiting turned figure is placed first, on a page of its own (golem-driver ADR 0034, 0039)
    | csColumns (psSet st) > 1 && not (any isTurned (psDeferred st)) -> nextColumn cfg st
    | otherwise -> breakPage
  BreakPage -> breakPage
  BreakRecto -> parity odd
  BreakVerso -> parity even
  where
    parity accept = parityStart cfg accept st
    breakPage
      -- the page after a turned figure is already a new page (golem-driver ADR 0039)
      | empty st && psColumn st == 0 && afterTurned st = st
      | otherwise = nextPage cfg st

parityStart :: PhysicalSettings -> (Int -> Bool) -> PhysicalState -> PhysicalState
parityStart cfg accept st =
  let settled = drainCarry cfg st
      next = if empty settled && psColumn settled == 0 then settled else nextPage cfg settled
   in if accept (psPage next)
        then next
        else
          if empty next
            then next {psDone = PageOut (psPage next) 0 True [] [] [] [] [] (psSet next) [] (limit cfg next) [] [] [] : psDone next, psPage = psPage next + 1}
            else nextPage cfg next

-- | A waiting figure takes the spaces of styles before it, and leaves a blank line to the next block that does not wait (golem-layout ADR 0026).
withoutSpace :: PhysicalState -> PhysicalState
withoutSpace st
  | psBlankActive st = st
  | otherwise = st {psPendingSpace = 0}

deferWaiting :: PhysicalState -> Waiting -> PhysicalState
deferWaiting st w =
  let origins = case waitingIds w of
        (fid : _) -> Map.insertWith (\_ old -> old) fid (psPage st) (psDeferredOrigins st)
        [] -> psDeferredOrigins st
   in st {psDeferred = psDeferred st <> [w], psDeferredOrigins = origins}

data ResumeFree
  = RFFlow !(FlowAt Sp)
  | RFLines !Keep !Bool ![LineBox]
  | RFStanza !Keep !Bool ![[LineBox]]
  | RFCode !Int !CodeGeometry !Sp !Int !Keep !Bool !Bool ![LineBox]
  deriving stock (Eq, Show)

data ResumeFreeKey
  = RFKFlow !Int
  | RFKLines !Int !Keep !Bool !Int
  | RFKStanza !Int !Keep !Bool !Int !Int
  | RFKCode !Int !Bool !Bool !Int
  deriving stock (Eq, Ord)

resumeFreeKey :: [ResumeFree] -> Maybe ResumeFreeKey
resumeFreeKey [] = Nothing
resumeFreeKey (x : xs) =
  let remLen = length xs
   in Just $ case x of
        RFFlow _ -> RFKFlow remLen
        RFLines kp isStart ls -> RFKLines remLen kp isStart (length ls)
        RFStanza kp isStart vs -> RFKStanza remLen kp isStart (length vs) (maybe 0 length (listToMaybe vs))
        RFCode _ _ _ _ _ isFirst same ls -> RFKCode remLen isFirst same (length ls)

data DPKeyFree = DPKeyFree
  { dpfPage :: !Int,
    dpfColumn :: !Int,
    dpfUsed :: !Sp,
    dpfNotesUsed :: !Sp,
    dpfRemaining :: !(Maybe ResumeFreeKey),
    dpfSet :: !(ColumnSetAt Sp),
    dpfOuter :: !(ColumnSetAt Sp),
    dpfSlots :: ![(Sp, Slotted)],
    dpfNotes :: ![(NoteId, Int, Int)],
    dpfCarry :: ![(NoteId, Int, Int)],
    dpfDeferred :: ![Waiting],
    dpfDeferredOrigins :: !(Map Int Int),
    dpfAdjustment :: !Sp,
    dpfPendingSpace :: !Sp,
    dpfBlankActive :: !Bool,
    dpfBlankSpans :: ![Golem.Syntax.SrcSpan],
    dpfJoin :: !(Maybe PendingRule),
    dpfWaits :: ![(Unmet, Int, Int, Int, Int, Bool)],
    dpfReserved :: !Sp,
    dpfSetAdjustment :: !Sp,
    dpfCapacity :: !Sp,
    dpfNextCapacity :: !(Maybe Sp),
    dpfAfterTurned :: !Bool,
    dpfLeftSpreadLines :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Ord)

dpKeyFree :: Bool -> Maybe (Int, Int) -> PhysicalState -> [ResumeFree] -> DPKeyFree
dpKeyFree balSpreads leftSpread st remItems =
  DPKeyFree
    { dpfPage = psPage st,
      dpfColumn = psColumn st,
      dpfSet = psSet st,
      dpfOuter = psOuter st,
      dpfUsed = psUsed st,
      dpfNotesUsed = psNotesUsed st,
      dpfSlots = psSlots st,
      dpfNotes = psNotes st,
      dpfCarry = psCarry st,
      dpfDeferred = psDeferred st,
      dpfDeferredOrigins = if balSpreads then Map.map spreadIndex (psDeferredOrigins st) else psDeferredOrigins st,
      dpfAdjustment = psAdjustment st,
      dpfPendingSpace = psPendingSpace st,
      dpfBlankActive = psBlankActive st,
      dpfBlankSpans = psBlankSpans st,
      dpfJoin = psJoin st,
      dpfWaits = psWaits st,
      dpfReserved = psReserved st,
      dpfSetAdjustment = psSetAdjustment st,
      dpfCapacity = psCapacity st,
      dpfNextCapacity = psNextCapacity st,
      dpfAfterTurned = afterTurned st,
      dpfLeftSpreadLines = if balSpreads then leftSpread else Nothing,
      dpfRemaining = resumeFreeKey remItems
    }

solveFreeInterval ::
  PhysicalSettings ->
  PageOptConfig ->
  Bool ->
  PhysicalState ->
  [FlowAt Sp] ->
  Either PhysicalFailure (DPNode DPKeyFree (PhysicalState, [ResumeFree], Maybe (Int, Int)) (PageOutAt Sp))
solveFreeInterval cfg optCfg hasMore initSt ivFlows =
  let initItems = map RFFlow ivFlows
      initNode = DPNode (dpKeyFree balSpreads Nothing initSt initItems) (initSt, initItems, Nothing) 0 0 (0, 0) [] [] True []
   in go [] noRank [initNode]
  where
    shortfall = pocShortfall optCfg
    figWeight = pocFigureWeight optCfg
    balSpreads = pocBalanceSpreads optCfg
    go finRev _ [] = Right (pickWinner (reverse finRev))
    go finRev best active = do
      expanded <- mapM expand active
      let newFin = concatMap fst expanded
          finRev' = foldl' (flip (:)) finRev newFin
          best' = leastRank best newFin
          cont' = pruneLayer 64 [n | n <- concatMap snd expanded, mayRankBefore best' n]
      go finRev' best' cont'
    expand node = do
      let (st0, rem0, leftSpread0) = dpState node
          p = psPage st0
          prevHead = take 1 (psDone st0)
          prevCount = length prevHead
          runWith d = do
            let stRun = st0 {psPageShortfall = if d > 0 then Map.singleton p d else Map.empty, psDone = prevHead, psColumnEmpties = [], psColumnBodyHeight = [], psUnmet = []}
            res <- stepOnePageFree cfg hasMore p stRun rem0
            let (finished, st1, rem1) = case res of
                  Left (s', r') -> (False, s', r')
                  Right s' -> (True, s', [])
                pagesOf st = reverse (take (length (psDone st) - prevCount) (psDone st))
                newPages = pagesOf st1
                -- a control waiting on the page closed is met on it or not at all: 'checkWaits' records it there
                -- only with the next page, and it is a diagnostic of this one
                judged = if finished then st1 else checkWaits st1
                unmets = concatMap poUnmet (pagesOf judged) <> psUnmet judged
                (origins', figCost) = foldl' accountPage (psDeferredOrigins st1, 0) newPages
                origins'' = if finished then foldl' dropUnplaced origins' (psUnmet st1) else origins'
                empties = psColumnEmpties st1
                maxP = lastFilledPage newPages
                pageNums = IS.toAscList (IS.fromList [poNumber c | c <- newPages])
                bodyMap = Map.fromListWith (+) (psColumnBodyHeight st1)
                pitch = unSp (physicalPagePitch cfg)
                pageBodies = [(pg, max 0 (fromInteger (unSp (Map.findWithDefault 0 pg bodyMap) `div` pitch))) | pg <- pageNums]
                (leftSpread', closedCost, pendingCost) =
                  accountClosedPageCosts optCfg finished maxP (dpPendingCost node) leftSpread0 empties pageBodies
                -- One step can close the first column of the next page.
                -- The rest of that page must not add to the count again.
                lastClosed = maybe 0 poNumber (listToMaybe prevHead)
                pageCountAdded = length (filter (\pg -> pg > lastClosed && (not finished || pg <= maxP)) pageNums)
                stClean = st1 {psPageShortfall = Map.empty, psDeferredOrigins = origins'', psColumnEmpties = [], psColumnBodyHeight = []}
                node' =
                  DPNode
                    { dpKey = dpKeyFree balSpreads leftSpread' stClean rem1,
                      dpState = (stClean, rem1, leftSpread'),
                      dpPages = dpPages node + pageCountAdded,
                      dpCost = dpCost node + figCost + closedCost,
                      dpPendingCost = pendingCost,
                      dpDRev = d : dpDRev node,
                      dpShortfallsRev = (p, d) : dpShortfallsRev node,
                      dpIsGreedy = dpIsGreedy node && d == 0,
                      dpOutRev = reverse newPages <> dpOutRev node
                    }
                -- the rules drawn, that waiting to be drawn too
                drawn = concatMap poRules newPages <> psRules st1 <> [PlacedRule (pendingId j) False 0 | Just j <- [psJoin st1]]
            pure (finished, (unmets, drawn, [f | RFFlow f <- rem1]), node')
          accountPage (origMap, accCost) c =
            let (m1, c1) = foldl' (accountSlot (poNumber c)) (origMap, accCost) (poSlots c)
                m2 = foldl' dropUnplaced m1 (poUnmet c)
             in (m2, c1)
          accountSlot pg (m, acc) (_, slot) = case slot of
            SFigure fid -> charge figWeight pg fid (m, acc)
            SPageFigure fid -> charge figWeight pg fid (m, acc)
            _ -> (m, acc)
          charge w pg fid (m, acc) = case Map.lookup fid m of
            Just origP ->
              let dist = figureDistance balSpreads origP pg
               in (Map.delete fid m, acc + w * dist * dist)
            Nothing -> (m, acc)
          dropUnplaced m (UnplacedBlock fid) = Map.delete fid m
          dropUnplaced m _ = m
      (fin0, (unmet0, rules0, _), node0) <- runWith 0
      let -- a block begun on the page before and ended on this one is placed before the d of this one is chosen;
          -- the layout places it within d, so it has to fit there
          holdsPlaced d = psColumn st0 == 0 && isNothing (psJoin st0) && psUsed st0 <= bodyMaxSp cfg st0 {psPageShortfall = Map.singleton p d}
          restCandidates =
            [ (finD, nodeD)
            | d <- shortfallsToTry shortfall node fin0 node0,
              holdsPlaced d,
              Right (finD, (unmetD, rulesD, leftD), nodeD) <- [runWith d],
              dpPages nodeD > dpPages node,
              all (`elem` unmet0) unmetD,
              not (losesRule rules0 rulesD leftD)
            ]
          allCandidates = (fin0, node0) : restCandidates
      pure ([n | (True, n) <- allCandidates], [n | (False, n) <- allCandidates])

stepOnePageFree ::
  PhysicalSettings ->
  Bool ->
  Int ->
  PhysicalState ->
  [ResumeFree] ->
  Either PhysicalFailure (Either (PhysicalState, [ResumeFree]) PhysicalState)
stepOnePageFree cfg hasMore targetP = go
  where
    go st []
      | hasMore = Right (Right st)
      | otherwise = Right (Right (close cfg (drainAll cfg st)))
    go st (item : rest) =
      let flowRest = [f | RFFlow f <- rest]
          -- the flow that ends the interval closes its last page
          finishFlow st' = if psPage st' > targetP && not (hasMore && null rest) then Right (Left (st', rest)) else go st' rest
       in case item of
            RFLines kp isStart ls -> do
              res <- placeLinesStep (Just targetP) cfg kp isStart st ls
              case res of
                Left (st', kp', isStart', ls') -> Right (Left (st', RFLines kp' isStart' ls' : rest))
                Right st' -> finishFlow (checkWaits st')
            RFStanza kp isStart vs -> do
              res <- placeStanzaStep (Just targetP) cfg kp isStart st vs
              case res of
                Left (st', kp', isStart', vs') -> Right (Left (st', RFStanza kp' isStart' vs' : rest))
                Right st' -> finishFlow (checkWaits st')
            RFCode ident geom capt first kp cont isFirst ls -> do
              res <- placeCodeStep (Just targetP) ident isFirst cfg st geom capt first kp cont ls
              case res of
                Left (st', isFirst', ls') -> Right (Left (st', RFCode ident geom capt first kp cont isFirst' ls' : rest))
                Right st' -> finishFlow (checkWaits st')
            RFFlow f -> case (f, keepAhead flowRest) of
              (FParagraph kp ls, Nothing) -> stepLinesFlow True kp ls
              (FContinued kp ls, Nothing) -> stepLinesFlow False kp ls
              _ -> do
                st' <- placeNext cfg st f flowRest
                -- sent on whole, it is placed again from the start of its page, within the d of that page
                let start = until ((> targetP) . psPage) (nextColumn cfg) (flushPendingRule cfg st)
                if psPage st' > targetP && not (hasMore && null rest) && placeNext cfg start f flowRest == Right st'
                  then Right (Left (start, item : rest))
                  else finishFlow st'
              where
                stepLinesFlow isStart kp ls =
                  let cfg' = cfg {physicalCapacity = psCapacity st}
                      before = (blankFits cfg' (f : flowRest) st) {psJoin = Nothing}
                   in if psPage before > targetP
                        then Right (Left (before, item : rest))
                        else do
                          res <- placeLinesStep (Just targetP) cfg' kp isStart before ls
                          case res of
                            Left (st', kp', isStart', ls') -> Right (Left (st', RFLines kp' isStart' ls' : rest))
                            Right st' -> finishFlow (checkWaits st')
