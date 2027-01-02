{- | The state of placing lines on pages (golem-layout ADR 0003) and the
operations that move it on: putting lines, blocks and figures in the
current column, closing a column, and going to the next column or page.
The queries 'free' and 'isEmpty' read the current column.
-}
module Golem.Layout.Paginate.State
  ( Env (..),
    St (..),
    Pending (..),
    BoxAt (..),
    initialState,
    top,
    cap,
    bodyMax,
    bodyCap,
    atBoxStart,
    openBox,
    closeBox,
    free,
    typeAreaFree,
    isEmpty,
    heldHere,
    addUnmet,
    keep,
    parityStart,
    blankPage,
    masterLines,
    putSlot,
    putLine,
    putLineKeeping,
    putLines,
    putLinesKeeping,
    putLinesTake,
    putLinesReserveFrom,
    putBlock,
    closePage,
    nextColumn,
    nextPage,
    startSet,
    pageFigure,
    isPageFigure,
    spreadFigure,
    flushDeferred,
    flushFigures,
    placeDeferred,
    drainPendingNotes,
    avoidHere,
    spotOf,
    spotFrom,
  )
where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import GHC.Generics (Generic)
import Golem.Doc.IR (BreakKind (..))
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..))
import Golem.Project.Style.Types (KeepParts (..))
import Golem.Syntax (SrcSpan)
import Golem.Syntax.SameKey (SameKey)

{- | What stays the same through one pagination: the most grid lines a
column may have after 'FAdjustLines' (docs/adr ADR 0030), the grid lines
of the footnote separator (golem-driver ADR 0024), the columns of the
page (docs/adr ADR 0025) and the grid lines of a column.
-}
data Env = Env
  { envMaxLines :: !Int,
    -- | a footnote line always fits under the separator and one line of text
    envSeparator :: !Int,
    envBase :: !ColumnSet,
    envKeepParts :: !KeepParts,
    envBookPartSpan :: !(Maybe SrcSpan),
    envCapacity :: !Int,
    {- | the spans of the keep-with-next of the visible separators (root
    ADR 0398 I7): a separator hold goes with the first part of the block
    after it, and with what that block keeps, as that block is placed
    -} envHeld :: !(Set SrcSpan),
    -- | the areas of each column that a block that cannot be shortened is not placed over (root ADR 0456)
    envAvoid :: AvoidAt Int,
    -- | Non-negotiable initial rows, keyed by the first line (root ADR 0476).
    envHardPrefixes :: !(Map Int (Int, SrcSpan)),
    -- | how the pages are broken, from style.toml (root ADR 0646)
    envBreaking :: !PageBreaking
  }

{- | A break not applied yet: a forced break (docs/adr ADR 0017), or the
start of a section or a paragraph (docs/adr/0260, docs/adr/0261).
-}
data Pending = PendingBreak !BreakKind | PendingStart !StartOf !BreakKind
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (SameKey)

{- | The box being placed (docs/adr/0271): its id, its grid lines before
and after each part, the first grid line of its part in the column, and
whether that part started at the top of an empty column.
-}
data BoxAt = BoxAt {baId :: !Int, baBefore :: !Int, baAfter :: !Int, baStart :: !Int, baTop :: !Bool}
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (SameKey)

data St = St
  { sPage :: !Int,
    sColumn :: !Int,
    sUsed :: !Int, -- grid lines used from the top
    sNoteLines :: !Int, -- footnote lines used from the bottom (separator included)
    sSlots :: ![(Int, Slotted)],
    sNotes :: ![(NoteId, Int, Int)],
    sLabels :: ![Text],
    sMarks :: ![SrcSpan],
    sTables :: ![TableSegment],
    sDone :: ![PageOut],
    sDeferred :: ![Flow],
    sPendingNotes :: ![(NoteId, Int, Int)], -- note id, next line, remaining

    -- | forced breaks not applied yet, in the order written (docs/adr ADR 0017)
    sBreaks :: ![Pending],
    -- | the sections started and the page each opened, in order (docs/adr/0260)
    sSections :: ![(Int, Int)],
    -- | the set of columns in effect, its first line on this page (docs/adr ADR 0025)
    sSet :: !ColumnSet,
    -- | the set of columns outside the index, from line 0 (root ADR 0717)
    sOuter :: !ColumnSet,
    -- | footnote lines that every column of the set leaves at the foot of this page
    sReserved :: !Int,
    -- | the rules placed in the column (golem-driver ADR 0027)
    sRules :: ![PlacedRule],
    {- | the rule after of the ruled block just placed, waiting for the
    block after it to share its area: id, grid, rule and last grid line
    -} sJoin :: !(Maybe (Int, RuleGrid, RuleSide, Int)),
    -- | the largest need-lines not applied yet (docs/adr ADR 0030)
    sNeed :: !(Maybe (SrcSpan, Int)),
    {- | the page and column the need-lines was judged in before the spaces
    after it, judged again for the block after them (golem-layout ADR 0027)
    -} sNeedAt :: !(Maybe (Int, Int)),
    {- | the spaces written in the column after the last block, each with
    the grid lines it asks for and those it took: not counted when a
    need-lines after them is judged (golem-layout ADR 0043)
    -} sSpaces :: ![(Int, Int)],
    -- | the grid lines the current column is changed by
    sAdjust :: !Int,
    -- | the controls not met, for the next column closed
    sUnmet :: ![Unmet],
    {- | the no-break and the keep-with-next (docs/adr/0261) waiting for the
    next flow: what is recorded when not met, the page, the column and the
    slots before it, and the lines of the next flow that the column must take
    and whether only its lines count
    -} sNoBreak :: ![(Unmet, Int, Int, Int, (Int, Bool))],
    -- | the blank lines not placed yet, in the order written (docs/adr ADR 0046)
    sBlank :: ![(SrcSpan, Int)],
    -- | the grid lines of the spaces held until the switch after them (root ADR 0819)
    sBeforeSwitch :: !Int,
    -- | whether any flow has been placed
    sSeen :: !Bool,
    -- | whether the last flow was a figure sent on
    sLastDeferred :: !Bool,
    -- | whether the column has nothing but headings placed from its top (golem-layout ADR 0019)
    sHeadingOnly :: !Bool,
    -- | the box being placed (docs/adr/0271)
    sBox :: !(Maybe BoxAt),
    -- | the parts of boxes in the column (docs/adr/0271)
    sBoxes :: ![BoxSegment],
    -- | the grid lines @page-lines changes in every column of a set started on this page, against the type area (root ADR 0441)
    sSetAdjust :: !Int,
    -- | the grid lines of a column of this page: of its master frame (root ADR 0530)
    sCapacity :: !Int,
    -- | the grid lines of a column of the master frame of the next page, when an FMaster asks for them
    sNextCapacity :: !(Maybe Int),
    -- | target page, column-set first line and max body height for balancing (root ADR 0654)
    sBalanceHeight :: !(Maybe (Int, Int, Int)),
    -- | target page -> shortfall lines for DP page breaking (root ADR 0655)
    sPageShortfall :: !(Map Int Int),
    -- | manuscript page where each waiting figure was first deferred (root ADR 0655)
    sDeferredOrigins :: !(Map Int Int),
    -- | (page, empty body lines) for each non-blank column closed (root ADR 0655)
    sColumnEmpties :: ![(Int, Int)],
    -- | (page, body lines) for each non-blank column closed (root ADR 0656)
    sColumnBodyLines :: ![(Int, Int)]
  }
  deriving stock (Eq, Generic)
  deriving anyclass (SameKey)

-- | Page 1, column 0, nothing placed, in the columns of the page.
initialState :: Env -> St
initialState env = St 1 0 0 0 [] [] [] [] [] [] [] [] [] [] (envBase env) {csFirstLine = 0} (envBase env) {csFirstLine = 0} 0 [] Nothing Nothing Nothing [] 0 [] [] [] 0 False False False Nothing [] 0 (envCapacity env) Nothing Nothing Map.empty Map.empty [] []

-- | The first grid line of the set of columns on this page.
top :: St -> Int
top st = csFirstLine (sSet st)

{- | The grid lines of the current column (docs/adr ADR 0030), less the
grid lines after the part of the box being placed (docs/adr/0271).
-}
cap :: Env -> St -> Int
cap env st = columnLines env st - maybe 0 baAfter (sBox st)

-- | The grid lines of the current column (docs/adr ADR 0030).
columnLines :: Env -> St -> Int
columnLines _ st = sCapacity st + sAdjust st

-- | The upper grid line for body content in the current column (root ADR 0654, 0655).
bodyMax :: Env -> St -> Int
bodyMax env st = min shortfallCap balanceCap
  where
    shortfallCap = case Map.lookup (sPage st) (sPageShortfall st) of
      Just d | d > 0 -> max 0 (cap env st - d)
      _ -> cap env st
    balanceCap = case sBalanceHeight st of
      Just (p, fl, h)
        | sPage st == p && top st == fl ->
            min (cap env st) (top st + h - maybe 0 baAfter (sBox st))
      _ -> cap env st

-- | The grid lines of the current column available to body content (root ADR 0654).
bodyCap :: Env -> St -> Int
bodyCap env st = min (cap env st - sNoteLines st) (bodyMax env st)

-- | The grid lines left in the current column.
free :: Env -> St -> Int
free env st = bodyCap env st - sUsed st

{- | The grid lines left in the current column for the columns of a set
started after it: they end at the type area or above the footnotes of the
column, whichever comes first (root ADR 0025, root ADR 0030, root ADR
0441).
-}
typeAreaFree :: Env -> St -> Int
typeAreaFree env st = min (sCapacity st) (columnLines env st - sNoteLines st) - sUsed st

{- | Whether nothing is placed in the current column; in a part of a box
that starts at the top of an empty column, nothing but the grid lines
before the part (docs/adr/0271).
-}
isEmpty :: St -> Bool
isEmpty st = null (sNotes st) && (sUsed st == top st || (maybe False baTop (sBox st) && atBoxStart st))

{- | Whether a separator hold waits in the current column for the block
being placed (root ADR 0398 I7): the hold went there with what that block
keeps, or to an empty column when that is more than a column, so the
block does not leave it for its own keeps, as from an empty column.
-}
heldHere :: Env -> St -> Bool
heldHere env st = or [Set.member sp (envHeld env) | (UnmetKeepNext sp, p, c, _, _) <- sNoBreak st, p == sPage st, c == sColumn st]

-- | Whether nothing but the grid lines before the part of the box being placed is placed in it (docs/adr/0271).
atBoxStart :: St -> Bool
atBoxStart st = maybe False (\b -> sUsed st == baStart b + baBefore b) (sBox st)

{- | A part of the box from here (docs/adr/0271): its grid lines before,
taken at the top of a column too.
-}
openBox :: St -> St
openBox st = case sBox st of
  Nothing -> st
  Just b -> st {sBox = Just b {baStart = sUsed st, baTop = sUsed st == top st && null (sNotes st)}, sUsed = sUsed st + baBefore b}

{- | The part of the box in the column closed (docs/adr/0271): from its
first grid line to the grid lines after its last line; a part with no
line is none.
-}
closeBox :: St -> St
closeBox st = case sBox st of
  Nothing -> st
  Just b -> case [g | (g, SLine _) <- sSlots st, g >= baStart b] of
    [] -> st
    gs -> st {sBoxes = sBoxes st <> [BoxSegment (baId b) (baStart b) (maximum gs + baAfter b)]}

addUnmet :: Unmet -> St -> St
addUnmet u st = st {sUnmet = u : sUnmet st}

{- | The next columns, until the grid lines the column needs are free or
the column is empty: the figures sent on and the continued notes take
the top of a column gone on to, so the need is found again there
(golem-layout ADR 0023). Each column gone on to after the first places
a figure or a note line waiting, or is empty.
-}
keep :: Env -> St -> (St -> Int) -> St
keep env st need = if need st > free env st && not (isEmpty st) then keep env (nextColumn env st) need else st

{- | Start in column 0 of a page whose number satisfies p, after a blank
page if needed. The figures sent on and the continued notes are placed
first, so the page started and a blank page hold nothing of them
(golem-layout ADR 0024).
-}
parityStart :: Env -> (Int -> Bool) -> St -> St
parityStart env p st =
  let st0 = flushDeferred env st
      st1 = if isEmpty st0 && sColumn st0 == 0 then st0 else nextPage env st0
   in if p (sPage st1) then st1 else blankPage env st1

blankPage :: Env -> St -> St
blankPage _ st = st {sDone = PageOut (sPage st) 0 True [] [] [] [] [] (sSet st) {csFirstLine = 0} [] (sCapacity st) [] [] [] : sDone st, sPage = sPage st + 1, sCapacity = fromMaybe (sCapacity st) (sNextCapacity st), sNextCapacity = Nothing}

{- | The grid lines of a column of the master frame of the pages after an
'FMaster' (root ADR 0530): of the page it is on while nothing is placed
on the page, else of the next page.
-}
masterLines :: Int -> St -> St
masterLines k st
  | sColumn st == 0 && null (sSlots st) && null (sNotes st) && sUsed st == top st && null (sBreaks st) && all ((/= sPage st) . poNumber) (sDone st) = st {sCapacity = k, sNextCapacity = Nothing}
  | otherwise = st {sNextCapacity = Just k}

putSlot :: St -> Int -> Slotted -> [Text] -> [SrcSpan] -> St
putSlot st n s labels marks = st {sSlots = (sUsed st, s) : sSlots st, sUsed = sUsed st + n, sLabels = reverseAppend labels (sLabels st), sMarks = reverseAppend marks (sMarks st), sHeadingOnly = False}

reverseAppend :: [a] -> [a] -> [a]
reverseAppend xs ys = foldl' (flip (:)) ys xs

putLine :: Env -> St -> LineBox -> St
putLine env = putLineKeeping env 0

-- | A line, its notes in the room left after @reserve@ more grid lines of its block.
putLineKeeping :: Env -> Int -> St -> LineBox -> St
putLineKeeping env reserve st l = fst (placeRun env reserve 0 1 st [l])

-- | Lines, as 'putLine' on each in turn (root ADR 0765).
putLines :: Env -> St -> [LineBox] -> St
putLines env = putLinesKeeping env 0

-- | Lines, as 'putLineKeeping' on each in turn with one reserve (root ADR 0765).
putLinesKeeping :: Env -> Int -> St -> [LineBox] -> St
putLinesKeeping env reserve st ls = fst (placeRun env reserve 0 maxBound st ls)

-- | The first @k@ lines, as 'putLine' on each, and the lines after them (root ADR 0765).
putLinesTake :: Env -> Int -> St -> [LineBox] -> (St, [LineBox])
putLinesTake env = placeRun env 0 0

{- | Lines of a ruled block, as 'putLineKeeping' on each, the first keeping
@reserve@ grid lines after it and each next one fewer (root ADR 0765).
-}
putLinesReserveFrom :: Env -> Int -> St -> [LineBox] -> St
putLinesReserveFrom env reserve st ls = fst (placeRun env reserve 1 maxBound st ls)

{- | Places at most @limit@ lines, the @j@-th keeping @reserve - j * step@
grid lines after it, and gives the lines left (root ADR 0765). The fields
a line changes are carried as arguments and the state is built once; the
capacity of the column does not change while lines are placed. No line
gives back the state itself.
-}
placeRun :: Env -> Int -> Int -> Int -> St -> [LineBox] -> (St, [LineBox])
placeRun env reserve0 step limit st ls0
  | limit <= 0 || null ls0 = (st, ls0)
  | otherwise = go 0 reserve0 (sUsed st) (sNoteLines st) (sSlots st) (sNotes st) (sPendingNotes st) (sLabels st) (sMarks st) ls0
  where
    capacity = cap env st
    separator = envSeparator env
    go !n !reserve !used !noteLines !slots !notes !pending !labels !marks ls = case ls of
      l : rest
        | n < limit ->
            let slots' = (used, SLine (lbId l)) : slots
                labels' = if null (lbLabels l) then labels else reverseAppend (lbLabels l) labels
                marks' = if null (lbMarks l) then marks else reverseAppend (lbMarks l) marks
             in case lbNotes l of
                  [] -> go (n + 1) (reserve - step) (used + 1) noteLines slots' notes pending labels' marks' rest
                  bodies ->
                    let lineNotes = foldl' (\acc nb -> acc + nbLines nb) 0 bodies
                        sep = if noteLines == 0 && lineNotes > 0 then separator else 0
                        room = capacity - used - 1 - reserve - noteLines - sep
                        (shown, held) = splitNotes room bodies
                        noteLines' = noteLines + (if null shown && reserve > 0 then 0 else sep) + foldl' (\acc (_, _, c) -> acc + c) 0 shown
                     in go (n + 1) (reserve - step) (used + 1) noteLines' slots' (reverseAppend shown notes) (reverseAppend held pending) labels' marks' rest
      _ -> (placedRun st used noteLines slots notes pending labels marks, ls)

-- | The state after a run of lines. Apart from the loop, which then does not hold every field of the state.
placedRun :: St -> Int -> Int -> [(Int, Slotted)] -> [(NoteId, Int, Int)] -> [(NoteId, Int, Int)] -> [Text] -> [SrcSpan] -> St
placedRun st used noteLines slots notes pending labels marks =
  st
    { sSlots = slots,
      sUsed = used,
      sNoteLines = noteLines,
      sNotes = notes,
      sPendingNotes = pending,
      sLabels = labels,
      sMarks = marks,
      sHeadingOnly = False
    }
{-# NOINLINE placedRun #-}

-- | A heading: one block of n grid lines; the notes of its lines as in 'putLine'.
putBlock :: Env -> St -> Int -> [LineBox] -> St
putBlock _ st _ [] = st
putBlock env st n ls@(l0 : _) =
  let tall = [TallHeading (lbId l0) n (free env st) | n > free env st]
      notes = concatMap lbNotes ls
      noteLines = sum (map nbLines notes)
      sep = if sNoteLines st == 0 && noteLines > 0 then envSeparator env else 0
      room = cap env st - sUsed st - n - sNoteLines st - sep
      (shown, pending) = splitNotes room notes
   in st
        { sSlots = (sUsed st, SHeading (lbId l0) (length ls)) : sSlots st,
          sUsed = sUsed st + n,
          sNoteLines = sNoteLines st + (if null shown then 0 else sep) + sum [c | (_, _, c) <- shown],
          sNotes = reverseAppend shown (sNotes st),
          sPendingNotes = reverseAppend pending (sPendingNotes st),
          sLabels = foldl' (\acc line -> reverseAppend (lbLabels line) acc) (sLabels st) ls,
          sMarks = foldl' (\acc line -> reverseAppend (lbMarks line) acc) (sMarks st) ls,
          sHeadingOnly = isEmpty st || sHeadingOnly st,
          sUnmet = reverseAppend tall (sUnmet st)
        }

-- | A note longer than the room continues on the next page.
splitNotes :: Int -> [NoteBody] -> ([(NoteId, Int, Int)], [(NoteId, Int, Int)])
splitNotes = go'
  where
    go' _ [] = ([], [])
    go' r (NoteBody i len : rest)
      | len <= r = let (a, b) = go' (r - len) rest in ((i, 0, len) : a, b)
      | r > 0 = ([(i, 0, r)], (i, r, len - r) : [(j, 0, m) | NoteBody j m <- rest])
      | otherwise = ([], (i, 0, len) : [(j, 0, m) | NoteBody j m <- rest])

-- | An empty column makes no output.
closePage :: Env -> St -> St
closePage env st =
  if null (sSlots st) && null (sNotes st)
    then st
    else
      st
        { sDone = PageOut (sPage st) (sColumn st) False (reverse (sSlots st)) (reverse (sNotes st)) (reverse (sLabels st)) (reverse (sMarks st)) (sTables st) (sSet st) (sRules st) (columnLines env st) (reverse (sUnmet st)) [] (sBoxes st) : sDone st,
          sUnmet = [],
          sColumnEmpties = (sPage st, max 0 (columnLines env st - sNoteLines st - sUsed st)) : sColumnEmpties st,
          sColumnBodyLines = (sPage st, max 0 (sUsed st - csFirstLine (sSet st))) : sColumnBodyLines st
        }

-- | The next column of the page, or column 0 of the next page.
nextColumn :: Env -> St -> St
nextColumn env st = advance env (sColumn st + 1 >= csColumns (sSet st)) st

nextPage :: Env -> St -> St
nextPage env = advance env True

advance :: Env -> Bool -> St -> St
advance env toPage st =
  let -- the part of the box in the column ends here; the next part starts in the next column (docs/adr/0271)
      closed = closePage env (closeBox st)
      -- a page left with nothing in any column is blank
      written = any ((== sPage st) . poNumber) (sDone closed)
      closed' = if toPage && not written then closed {sDone = PageOut (sPage st) 0 True [] [] [] [] [] (sSet st) {csFirstLine = 0} [] (sCapacity st) [] [] [] : sDone closed} else closed
      fresh =
        closed'
          { sPage = if toPage then sPage st + 1 else sPage st,
            sColumn = if toPage then 0 else sColumn st + 1,
            sSet = if toPage then (sSet st) {csFirstLine = 0} else sSet st,
            sReserved = if toPage then 0 else sReserved st,
            -- the columns of a set started on the page end where its first does (root ADR 0441)
            sAdjust = if toPage then 0 else sSetAdjust st,
            -- the master frame of the next page (root ADR 0530)
            sCapacity = if toPage then fromMaybe (sCapacity st) (sNextCapacity st) else sCapacity st,
            sNextCapacity = if toPage then Nothing else sNextCapacity st,
            sSetAdjust = if toPage then 0 else sSetAdjust st,
            sUsed = if toPage then 0 else top st,
            sNoteLines = if toPage then 0 else sReserved st,
            sSlots = [],
            sNotes = [],
            sLabels = [],
            sMarks = [],
            sTables = [],
            sRules = [],
            sJoin = Nothing,
            sPendingNotes = [],
            sSpaces = [],
            sHeadingOnly = False,
            sBoxes = []
          }
      -- the turned figures waiting first take pages of their own before the notes go on (golem-driver ADR 0034)
      (fresh', waiting) = if toPage then pageFigures env fresh (sDeferred st) else (fresh, sDeferred st)
      withNotes = foldl' (carryNote env) fresh' (reverse (sPendingNotes st))
   in openBox (placeDeferred env withNotes {sDeferred = []} waiting)

{- | The set starts at line @first@ of the page, above the footnotes
already there. Its columns end at the type area or above the footnotes of
the column before, whichever comes first: the lines added by @page-lines
belong to that column alone (root ADR 0030), and the lines it took away
end the set too (root ADR 0441).
-}
startSet :: Env -> St -> ColumnSet -> Int -> St
startSet env st set first =
  let adjust = min (sNoteLines st) (sAdjust st)
   in (closePage env st)
        { sSet = set {csFirstLine = first},
          sColumn = 0,
          sAdjust = adjust,
          sSetAdjust = adjust,
          sUsed = first,
          sReserved = sNoteLines st,
          sSlots = [],
          sNotes = [],
          sLabels = [],
          sMarks = [],
          sTables = [],
          sRules = [],
          sJoin = Nothing,
          sSpaces = [],
          sHeadingOnly = False,
          sBoxes = []
        }

{- | The figures of pages of their own waiting first, each on its page: a
turned figure on the page, a figure of a spread on an even page and the
page after it (root ADR 0509); one of a spread on an odd page waits, and
those after it with it. With what is left waiting.
-}
pageFigures :: Env -> St -> [Flow] -> (St, [Flow])
pageFigures env st = \case
  FPageFigure i labels marks : rest -> pageFigures env (pageFigure env st i labels marks) rest
  FSpreadFigure i labels marks : rest | even (sPage st) -> pageFigures env (spreadFigure env st i labels marks) rest
  rest -> (st, rest)

-- | The two pages of a figure across a spread (root ADR 0509): its halves, the labels and marks with the first.
spreadFigure :: Env -> St -> Int -> [Text] -> [SrcSpan] -> St
spreadFigure env st i labels marks = pageFigure env (pageFigure env st i labels marks) (i + 1) [] []

isPageFigure :: Flow -> Bool
isPageFigure = \case
  FPageFigure {} -> True
  FSpreadFigure {} -> True
  _ -> False

-- | A page of nothing but a turned figure; the next page starts empty.
pageFigure :: Env -> St -> Int -> [Text] -> [SrcSpan] -> St
pageFigure _ st i labels marks =
  st
    { sDone = PageOut (sPage st) 0 False [(0, SPageFigure i)] [] labels marks [] (sSet st) {csFirstLine = 0} [] (sCapacity st) [] [] [] : sDone st,
      sPage = sPage st + 1
    }

carryNote :: Env -> St -> (NoteId, Int, Int) -> St
carryNote env st (i, from, len) =
  let sep = if sNoteLines st == 0 then envSeparator env else 0
      -- A previous column set may reserve more lines than this column holds.
      room = max 0 (cap env st - sNoteLines st - sep - 1)
      shown = min len room
   in if len > 0 && room <= 0 && isEmpty st && sReserved st == 0
        then addUnmet (UnplaceableFootnote i (cap env st)) st
        else
          st
            { sNotes = (i, from, shown) : sNotes st,
              sNoteLines = sNoteLines st + sep + shown,
              sPendingNotes = if shown < len then (i, from + shown, len - shown) : sPendingNotes st else sPendingNotes st
            }

{- | The continued notes take the room that @page-lines has added to the
column, or that the end of a box gives back, in their order, before any
later note (root ADR 0444): all of it
when the column has text, all but one line when it has none, as
'carryNote' leaves one. What does not fit goes on to the next column.
-}
drainPendingNotes :: Env -> St -> St
drainPendingNotes env st
  | null (sPendingNotes st) || room <= 0 = st
  | otherwise =
      st
        { sNotes = foldl' joinNotePartRev (sNotes st) shown,
          sNoteLines = sNoteLines st + sep + sum [n | (_, _, n) <- shown],
          sPendingNotes = reverse rest
        }
  where
    sep = if sNoteLines st == 0 then envSeparator env else 0
    room = cap env st - sUsed st - sNoteLines st - sep - (if null (sSlots st) then 1 else 0)
    (shown, rest) = takeNoteLines room (reverse (sPendingNotes st))

-- | The first @r@ lines of notes in parts, in their order, and the rest.
takeNoteLines :: Int -> [(NoteId, Int, Int)] -> ([(NoteId, Int, Int)], [(NoteId, Int, Int)])
takeNoteLines _ [] = ([], [])
takeNoteLines r notes@((i, from, len) : more)
  | r <= 0 = ([], notes)
  | len <= r = let (a, b) = takeNoteLines (r - len) more in ((i, from, len) : a, b)
  | otherwise = ([(i, from, r)], (i, from + r, len - r) : more)

-- | A part of a note after the reversed parts of a column, joined to the preceding part of the same note.
joinNotePartRev :: [(NoteId, Int, Int)] -> (NoteId, Int, Int) -> [(NoteId, Int, Int)]
joinNotePartRev ((j, from', len') : before) (i, from, len)
  | j == i && from' + len' == from = (j, from', len' + len) : before
joinNotePartRev parts part = part : parts

{- | The figures sent on, at the top of the column, off the areas of the
frames of wrap around (root ADR 0456).
-}
placeDeferred :: Env -> St -> [Flow] -> St
placeDeferred _ st [] = st
placeDeferred env st (FFigure i n labels marks : rest) = case spotOf env st i n of
  SpotAt u -> placeDeferred env (putSlot st {sUsed = u} n (SFigure i) labels marks) rest
  SpotUnplaced -> placeDeferred env (addUnmet (UnplacedBlock i) st) rest
  SpotNone -> st {sDeferred = FFigure i n labels marks : rest}
-- a split figure waits whole until its first part fits (root ADR 0623)
placeDeferred env st (FSplitFigure parts : rest) = case parts of
  FFigure i n _ _ : _ | SpotNone <- spotOf env st i n -> st {sDeferred = FSplitFigure parts : rest}
  _ -> placeParts env False st parts rest
-- a turned figure waits for the next page, and the figures after it with it (golem-driver ADR 0034)
placeDeferred _ st rest@(FPageFigure {} : _) = st {sDeferred = rest}
placeDeferred _ st rest@(FSpreadFigure {} : _) = st {sDeferred = rest}
placeDeferred env st (_ : rest) = placeDeferred env st rest

{- | The parts of a split figure, then the figures waiting after it
(root ADR 0623): nothing between two parts; a part in the column of the
part before it when it fits there, else at the top of the next column,
the rest of the column left empty. A part at the top of a column it does
not fit is placed there, past its end, as a figure in an empty column.
-}
placeParts :: Env -> Bool -> St -> [Flow] -> [Flow] -> St
placeParts env atTop st parts rest = case parts of
  [] -> placeDeferred env st rest
  FFigure i n labels marks : more -> case spotOf env st i n of
    SpotAt u -> placeParts env False (putSlot st {sUsed = u} n (SFigure i) labels marks) more rest
    SpotUnplaced -> placeParts env atTop (addUnmet (UnplacedBlock i) st) more rest
    SpotNone
      | atTop -> placeParts env False (putSlot st n (SFigure i) labels marks) more rest
      | otherwise -> placeParts env True (nextColumn env st {sDeferred = []}) parts rest
  _ : more -> placeParts env atTop st more rest

flushDeferred :: Env -> St -> St
flushDeferred env st
  | null (sDeferred st) && null (sPendingNotes st) = st
  | otherwise = flushDeferred env (nextColumn env st)

-- | The figures sent on are placed, the continued notes may go on beside them (golem-layout ADR 0015).
flushFigures :: Env -> St -> St
flushFigures env st
  | null (sDeferred st) = st
  | otherwise = flushFigures env (nextColumn env st)

-- | The areas of the current column that the block @i@ is not placed over (root ADR 0456).
avoidHere :: Env -> St -> Int -> [(Int, Int)]
avoidHere env st = envAvoid env (sPage st) (sColumn st) (sSet st)

{- | The place of the least part of @n@ grid lines of the block @i@ from
the grid lines used (root ADR 0456). Without an area it overlaps, it is
where it was before: there when it fits or the column is empty. Past the
areas, there when it fits. An empty column that it fits without the
frames, but past them not, leaves it out; one that it does not fit even
without them places it as before.
-}
spotOf :: Env -> St -> Int -> Int -> Spot Int
spotOf env st i = spotFrom env st i (sUsed st)

-- | 'spotOf' from grid line @u@ of the column.
spotFrom :: Env -> St -> Int -> Int -> Int -> Spot Int
spotFrom env st i u n
  | v == u = if fitsAt u || isEmpty st then SpotAt u else SpotNone
  | fitsAt v = SpotAt v
  | isEmpty st = if fitsAt u then SpotUnplaced else SpotAt u
  | otherwise = SpotNone
  where
    v = clearFrom (avoidHere env st i) u n
    fitsAt w = n <= bodyCap env st - w
