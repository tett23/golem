{- | The decisions of placing lines on pages (golem-layout ADR 0003):
what the flows after a place need, how many lines fit, and the plan of a
ruled block. They read the state and never change it.
-}
module Golem.Layout.Paginate.Decide
  ( Need (..),
    Plan,
    noteLinesOf,
    nextNeed,
    keptNeed,
    keepAhead,
    nextFirstLines,
    splitAtBreak,
    firstPart,
    codeLeast,
    codeRowsKept,
    codeFirstRows,
    shortCodePart,
    grid,
    termNeed,
    needIn,
    headingNeed,
    fitting,
    tableHead,
    roomForLine,
    afterPageFigure,
    startsRecto,
    isRecto,
    isHeadingBody,
    planOf,
    planNeed,
    planParts,
  )
where

import Data.List (find)
import Data.Maybe (fromMaybe, isJust, listToMaybe)
import Data.Set qualified as Set
import Golem.Layout.Code (codeSpan)
import Golem.Layout.Paginate.BookParts (flattenBookParts)
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types
import Golem.Layout.RuleArea (RuleGrid (..), RuleSide (..), ruleAfter, ruleAfterAtEnd, ruleBefore, ruleBeforeAtStart, rulesJoined)
import Golem.Length (Sp)

{- | The first part of what follows a heading, a term or a kept paragraph:
its grid lines and the lines of the notes of its lines (golem-layout ADR 0019).
-}
data Need = Need {needGrid :: !Int, needNotes :: !Int}

instance Semigroup Need where
  Need a b <> Need c d = Need (a + c) (b + d)

instance Monoid Need where
  mempty = Need 0 0

{- | The plan of a ruled block: the grid lines of the area of its rule
before, its rules placed before it, the grid lines of the area of its rule
after, its rules placed after it, and the rule after that waits for the
next block.
-}
type Plan = (Int, [PlacedRule], Int, [PlacedRule], Maybe (Int, RuleGrid, RuleSide, Int))

-- | The lines of the notes of some lines.
noteLinesOf :: [LineBox] -> Int
noteLinesOf = sum . map nbLines . concatMap lbNotes

-- | The first part of what follows, with the notes of its lines (golem-layout ADR 0019).
nextNeed :: Env -> [Flow] -> Need
nextNeed env = \case
  (FBookPart _ _ _ _ body : rest) -> nextNeed env (body <> rest)
  -- a heading at a recto starts a page of its own: nothing before it keeps it (docs/adr/0206)
  (f : _) | startsRecto f -> mempty
  -- the first part that can be split from the rest (golem-layout ADR 0021)
  -- with the keep of the paragraph (docs/adr/0261); when that is the whole
  -- and it keeps with what follows it, that too (docs/adr/0261, its I6 and K4)
  (FParagraph kp ls : more) -> chained env (length ls) (firstPart kp True (length ls)) (\k -> linesNeed (take k ls)) more
  (FContinued kp ls : more) -> chained env (length ls) (firstPart kp False (length ls)) (\k -> linesNeed (take k ls)) more
  -- of a stanza, its verse lines (docs/adr/0180, golem-layout ADR 0021)
  (FStanza kp vs : more) -> chained env (length vs) (firstPart kp True (length vs)) (\k -> linesNeed (concat (take k vs))) more
  (FTable _ sp h rows capt below : _) -> grid (sp + tableHead h rows capt below)
  (FDefTerm ls : _) -> termNeed ls
  -- a heading keeps what follows it, a heading after it too (golem-driver ADR 0032)
  (FHeading _ _ n ls : rest) -> Need n (noteLinesOf ls) <> nextNeed env rest
  (FFigure _ n _ _ : _) -> grid (min n capacity)
  -- of a split figure, its first part (root ADR 0623)
  (FSplitFigure parts : rest) -> nextNeed env (take 1 parts <> rest)
  (FPageFigure {} : _) -> mempty
  (FSpreadFigure {} : _) -> mempty
  -- with the notes of the side lines (root ADR 0443)
  (FWrapped _ n _ _ ls : _) -> Need (max n (length ls)) (noteLinesOf ls)
  -- the space before a paragraph goes with what follows it (docs/adr/0205)
  (FSpace n : rest) -> spaced env n (nextNeed env rest)
  (FBreak _ : _) -> mempty
  (FSection {} : _) -> mempty
  -- the controls of page breaks are skipped (docs/adr ADR 0030)
  (FNoBreak _ : rest) -> nextNeed env rest
  (FNoBreakLines _ _ : rest) -> nextNeed env rest
  (FKeepNext _ _ : rest) -> nextNeed env rest
  (FNeedLines _ _ : rest) -> nextNeed env rest
  (FAdjustLines _ _ : rest) -> nextNeed env rest
  (FMaster _ : rest) -> nextNeed env rest
  -- blank lines go with what follows, at most a column (docs/adr ADR 0046)
  (FBlank _ n : rest) -> let r = nextNeed env rest in r {needGrid = min capacity (min capacity n + needGrid r)}
  (FCode g caption first kp cont ls : _)
    | null ls -> mempty
    | otherwise -> let k = codeFirstRows kp True (codeLeast first True (length ls)) (length ls) in Need (caption + codeSpan g (k + (if cont && k < length ls then 1 else 0))) (noteLinesOf (take k ls))
  -- a heading before the index columns on a page of one column keeps their first line
  (FSwitchColumns _ : rest) | csColumns (envBase env) == 1 -> nextNeed env rest
  (FSwitchColumns _ : _) -> mempty
  (FRestoreColumns : _) -> mempty
  -- likewise before another set of columns on the same page (root ADR 0717)
  (FSetColumns True _ : rest) -> nextNeed env rest
  (FSetColumns False _ : _) -> mempty
  -- a ruled block keeps whole, its areas counted inside a column (golem-driver ADR 0027);
  -- a ruled heading counts its notes, a ruled paragraph does not
  (fr@FRuled {} : _) ->
    let size = fst (insideBefore fr) + bodySize (frBody fr) + fst (insideAfter fr)
     in case frBody fr of
          RuledHeading _ _ ls -> Need size (noteLinesOf ls)
          RuledLines _ _ -> grid size
  -- a box: its grid lines before and the first part of its body, and its grid lines after when that is all of it (docs/adr/0271)
  (FBoxed _ kb ka body : _) ->
    let n = nextNeed env body
        whole = case body of
          [FParagraph kp ls] -> firstPart kp True (length ls) >= length ls
          [FStanza kp vs] -> firstPart kp True (length vs) >= length vs
          _ -> False
     in n {needGrid = kb + needGrid n + (if whole then ka else 0)}
  [] -> mempty
  where
    capacity = envCapacity env

{- | What a paragraph before a no-break keeps with it: the spaces before
the no-break and the first part of what follows it, its spaces too, at
most a column (golem-layout ADR 0022).
-}
keptNeed :: Env -> [Flow] -> Maybe Need
keptNeed env rest =
  let flat = flattenBookParts rest
   in (\(before, _, n, after) -> spaced env (sum [max 0 k | FSpace k <- before]) (followNeed env (holds env flat) n after)) <$> keepAhead flat

{- | Whether the controls at the start of the flows hold a separator
(root ADR 0398 I7): a keep-with-next of a visible separator among them.
-}
holds :: Env -> [Flow] -> Bool
holds env = go
  where
    go = \case
      FKeepNext sp _ : more -> Set.member sp (envHeld env) || go more
      f : more | soft f || control f -> go more
      _ -> False
    control = \case
      FNoBreak _ -> True
      FNoBreakLines _ _ -> True
      _ -> False

{- | The flows before a no-break or a keep-with-next (docs/adr/0261) that
the paragraph waits past, the tail lines of that paragraph, the first
lines requested by keep-with-next for the following block, and the
remaining flows. Repeated controls take the maximum in each direction.
-}
keepAhead :: [Flow] -> Maybe ([Flow], Int, Int, [Flow])
keepAhead rest = case span soft rest of
  (before, c : after) | Just (lastLines, firstLines) <- control c -> Just (go before lastLines firstLines after)
  _ -> Nothing
  where
    control = \case
      FNoBreak _ -> Just (2, 0)
      FNoBreakLines _ n -> Just (n, 0)
      FKeepNext _ n -> Just (0, n)
      _ -> Nothing
    go before lastLines firstLines after = case span soft after of
      (more, c : after') | Just (lastMore, firstMore) <- control c -> go (before <> more) (max lastLines lastMore) (max firstLines firstMore) after'
      _ -> (before, lastLines, firstLines, after)

{- | The first part of what follows a keep-with-next of @n@ lines
(docs/adr/0261): of a paragraph or a stanza, its first part made at
least @n@ lines (verse lines), at most the whole; when that is the whole
and it keeps with what follows it too, that too, at most a column. With
@n@ = 0, the first part of 'nextNeed'. After a separator hold, when
@held@ (root ADR 0398 I7), what a no-break after the whole first part
keeps is added too, as a keep-with-next adds it, so that the hold goes
where the block is placed.
-}
followNeed :: Env -> Bool -> Int -> [Flow] -> Need
followNeed env held n after
  | n <= 0 && not held = nextNeed env after
  | otherwise = case after of
      FParagraph kp ls : more -> chainedHeld env held (length ls) (max (firstPart kp True (length ls)) (min n (length ls))) (\k -> linesNeed (take k ls)) more
      FContinued kp ls : more -> chainedHeld env held (length ls) (max (firstPart kp False (length ls)) (min n (length ls))) (\k -> linesNeed (take k ls)) more
      FStanza kp vs : more -> chainedHeld env held (length vs) (max (firstPart kp True (length vs)) (min n (length vs))) (\k -> linesNeed (concat (take k vs))) more
      _ -> nextNeed env after

{- | The first part of @k@ of the @total@ lines (verse lines) of a
paragraph or a stanza, the need of so many given; when that is the whole
and a keep-with-next follows it, the first part of what follows that too,
with the spaces before it, at most a column (docs/adr/0261). A no-break
alone adds nothing.
-}
chained :: Env -> Int -> Int -> (Int -> Need) -> [Flow] -> Need
chained env = chainedHeld env False

{- | 'chained' of the block after a separator hold when @held@ (root ADR
0398 I7): a no-break after the whole block adds the first part of what
follows it too.
-}
chainedHeld :: Env -> Bool -> Int -> Int -> (Int -> Need) -> [Flow] -> Need
chainedHeld env held total k needOf more =
  let base = needOf k
   in case keepAhead more of
        Just (before, l, m, after')
          | k >= total,
            m > 0 || (held && l > 0) ->
              let r = spaced env (sum [max 0 x | FSpace x <- before]) (followNeed env (holds env more) m after')
               in Need (min (envCapacity env) (needGrid base + needGrid r)) (needNotes base + needNotes r)
        _ -> base

{- | The lines of the first part of what follows a keep-with-next of @n@
lines that must be in the column of the paragraph before
(docs/adr/0261): of a paragraph, its first part made at least @n@ lines;
of a stanza, the lines of its first verse lines so made; one slot of
anything else. With whether only the lines count, not the figures placed
in the column.
-}
nextFirstLines :: Int -> [Flow] -> (Int, Bool)
nextFirstLines n after = case dropWhile skipped (flattenBookParts after) of
  FBookPart _ _ _ _ body : more -> nextFirstLines n (body <> more)
  -- of a box, those of its body (docs/adr/0271)
  FBoxed {fbBody = body} : _ -> nextFirstLines n body
  FParagraph kp ls : _ -> (max (firstPart kp True (length ls)) (min n (length ls)), True)
  FContinued kp ls : _ -> (max (firstPart kp False (length ls)) (min n (length ls)), True)
  FStanza kp vs : _ -> (length (concat (take (max (firstPart kp True (length vs)) (min n (length vs))) vs)), True)
  _ -> (1, False)
  where
    skipped = \case
      FSpace _ -> True
      FNeedLines {} -> True
      FAdjustLines {} -> True
      FMaster {} -> True
      FNoBreak _ -> True
      FNoBreakLines {} -> True
      FKeepNext {} -> True
      FBlank {} -> True
      _ -> False

-- | @n@ lines of space before what follows, at most a column.
spaced :: Env -> Int -> Need -> Need
spaced env n r = r {needGrid = min (envCapacity env) (max 0 n + needGrid r)}

{- | Of @n@ lines (or verse lines) of which @k@ fit before a break, how
many go before it (golem-layout ADR 0003): the last line does not go
alone after the break (a widow), and the first line of a paragraph that
starts here does not stay alone before it (an orphan).
-}
splitAtBreak :: Keep -> Bool -> Int -> Int -> Int
splitAtBreak kp isStart n k
  | k >= n = k
  -- keep-all-lines (docs/adr/0261)
  | kAll kp = 0
  | otherwise =
      let k1 = if n - k < kLast kp then max 0 (n - kLast kp) else k -- widow: the last part at least kLast
       in if isStart && k1 > 0 && k1 < kFirst kp then 0 else k1 -- orphan: the first part at least kFirst

{- | The first part of @n@ lines that what comes before keeps with it: the
fewest lines, at least kFirst, that 'splitAtBreak' places before a break
(golem-layout ADR 0021, docs/adr/0261); all of a paragraph of
keep-all-lines. With 'defaultKeep', all of three lines or fewer, two of more.
-}
firstPart :: Keep -> Bool -> Int -> Int
firstPart kp isStart n
  | kAll kp = n
  | otherwise = fromMaybe n (find (\k -> splitAtBreak kp isStart n k == k) [min (kFirst kp) n .. n])

{- | The keep of a part of a code block (root ADR 0811): the first part has
the fewest rows of the first part of a paragraph; a part after it, which
may start under a frame of wrap around, those of the last part.
-}
codePartKeep :: Keep -> Bool -> Keep
codePartKeep kp isFirst = if isFirst then kp else kp {kFirst = kLast kp}

{- | The fewest rows of a part of a code block of @n@ rows left where no
break keeps its keep: the rows of the file name and one row of code, or
one row (golem-driver ADR 0017, golem-driver ADR 0023).
-}
codeLeast :: Int -> Bool -> Int -> Int
codeLeast first isFirst n = if isFirst then min n (max 1 first) else 1

{- | Of @n@ rows of a code block left, of which @k@ fit, how many are
placed so that both sides of the break keep enough rows, at least @least@;
0 when none are (root ADR 0811).
-}
codeRowsKept :: Keep -> Bool -> Int -> Int -> Int -> Int
codeRowsKept kp isFirst least n k =
  let kept = splitAtBreak (codePartKeep kp isFirst) True n k
   in if kept < least then 0 else kept

-- | The fewest rows that 'codeRowsKept' places of @n@ rows left.
codeFirstRows :: Keep -> Bool -> Int -> Int -> Int
codeFirstRows kp isFirst least n = max least (firstPart (codePartKeep kp isFirst) True n)

-- | Whether a part of @k@ of the @n@ rows left breaks the code block with too few rows on a side (root ADR 0811).
shortCodePart :: Keep -> Bool -> Int -> Int -> Bool
shortCodePart kp isFirst n k = k < n && (k < kFirst (codePartKeep kp isFirst) || n - k < kLast kp)

-- | The flows a no-break looks past.
soft :: Flow -> Bool
soft = \case
  FNoBreakLines _ 0 -> True
  FNeedLines {} -> True
  FAdjustLines {} -> True
  FMaster {} -> True
  FSpace _ -> True
  _ -> False

grid :: Int -> Need
grid n = Need n 0

linesNeed :: [LineBox] -> Need
linesNeed ls = Need (length ls) (noteLinesOf ls)

termNeed :: [LineBox] -> Need
termNeed = linesNeed

{- | The need of a heading or a term @a@ and what follows it @b@ in the
column of @st@: the separator once, if the column has no notes yet and
either has notes (golem-layout ADR 0013, 0019).
-}
needIn :: Env -> St -> Need -> Need -> Int
needIn env st a b =
  let notes = needNotes a + needNotes b
      sep = if sNoteLines st == 0 && notes > 0 then envSeparator env else 0
   in needGrid a + needGrid b + notes + sep

-- | The grid lines of a heading, the lines of its notes and the separator if they are the first notes.
headingNeed :: Env -> St -> Int -> [LineBox] -> Int
headingNeed env st n ls = needIn env st (Need n (noteLinesOf ls)) mempty

{- | The grid lines a table keeps together at its start (golem-layout ADR
0025, docs/adr/0262): its header row and first row, and its caption above
them, or below them when the first row is the last.
-}
tableHead :: [LineBox] -> [[LineBox]] -> [LineBox] -> Bool -> Int
tableHead h rows capt below =
  length h + maybe 0 length (listToMaybe rows) + (if not below || length rows <= 1 then length capt else 0)

-- | How many lines fit, with their notes.
fitting :: Env -> St -> [LineBox] -> Int
fitting env st = go 0 (sUsed st) (sNoteLines st)
  where
    c = cap env st
    bm = bodyMax env st
    sep0 = envSeparator env
    go !n !_ !_ [] = n
    go !n !u !nl (l : rest) =
      let noteLines = sum (map nbLines (lbNotes l))
          sep = if nl == 0 && noteLines > 0 then sep0 else 0
          u' = u + 1
          nl' = nl + noteLines + sep
       in if u' + nl' <= c && u' <= bm
            then go (n + 1) u' nl' rest
            else n

-- | Room for the first line, the separator and a line of its notes if it has any.
roomForLine :: Env -> St -> [LineBox] -> Bool
roomForLine env st ls =
  let noteLines = noteLinesOf (take 1 ls)
      sep = if sNoteLines st == 0 && noteLines > 0 then envSeparator env else 0
   in bodyMax env st - sUsed st >= 1 && cap env st - sUsed st - sNoteLines st >= 1 + (if noteLines > 0 then sep + 1 else 0)

-- | Whether the page before is a turned figure (golem-driver ADR 0039).
afterPageFigure :: St -> Bool
afterPageFigure st = case sDone st of
  (po : _) -> poNumber po == sPage st - 1 && any (\case (_, SPageFigure _) -> True; _ -> False) (poSlots po)
  [] -> False

-- | Whether the flow is a heading at a recto.
startsRecto :: FlowAt pos -> Bool
startsRecto = \case
  FBookPart _ _ _ _ body -> maybe False startsRecto (listToMaybe body)
  FHeading {fhRecto = True} -> True
  FRuled {frBody = RuledHeading {rhRecto = True}} -> True
  _ -> False

isRecto :: RuledBody -> Bool
isRecto = \case
  RuledHeading True _ _ -> True
  _ -> False

isHeadingBody :: RuledBody -> Bool
isHeadingBody = \case
  RuledHeading {} -> True
  _ -> False

bodyLines :: RuledBody -> [LineBox]
bodyLines = \case
  RuledLines _ ls -> ls
  RuledHeading _ _ ls -> ls

bodySize :: RuledBody -> Int
bodySize = \case
  RuledLines _ ls -> length ls
  RuledHeading _ n _ -> n

firstOverhang :: Flow -> Sp
firstOverhang fr = maybe 0 lbOverhang (listToMaybe (bodyLines (frBody fr)))

-- | The areas inside a column, for 'nextNeed'.
insideBefore, insideAfter :: Flow -> (Int, Sp)
insideBefore fr = maybe (0, 0) (\b -> ruleBefore (frGrid fr) b (firstOverhang fr)) (frBefore fr)
insideAfter fr = maybe (0, 0) (\a -> ruleAfter (frGrid fr) a (frNextOverhang fr)) (frAfter fr)

-- | Whether the rule after waits for the next block to share its area.
joinsNext :: Flow -> [Flow] -> Bool
joinsNext fr rest =
  isJust (frAfter fr) && case flattenBookParts rest of
    (FRuled {frJoined = True, frBefore = Just _} : _) -> True
    _ -> False

{- | The plan of a block at the place of the column: the lines of its
areas, its rules placed before and after it, and the rule after that
waits for the next block.
-}
planOf :: Env -> St -> Flow -> [Flow] -> Maybe ((Int, RuleGrid, RuleSide, Int), RuleSide) -> Plan
planOf env st fr rest joined =
  let g@(RuleGrid p h) = frGrid fr
      u = sUsed st
      n = bodySize (frBody fr)
      r1 = firstOverhang fr
      (k1, before) = case (joined, frBefore fr) of
        (Just ((aid, ga, a, aLast), b), _) ->
          let (k, offA, offB) = rulesJoined ga a b r1
              joinBase = fromIntegral (aLast :: Int) * p + h
           in (k, [PlacedRule aid False (joinBase + offA), PlacedRule (frId fr) True (joinBase + offB)])
        (Nothing, Just b)
          | u == top st ->
              let (k, off) = ruleBeforeAtStart g b {rsdOutside = if top st == 0 then rsdOutside b else Nothing} r1
               in (k, [PlacedRule (frId fr) True (fromIntegral u * p + off)])
          | otherwise ->
              let (k, off) = ruleBefore g b r1
               in (k, [PlacedRule (frId fr) True (fromIntegral (u - 1) * p + h + off)])
        (Nothing, Nothing) -> (0, [])
      lastLine = u + k1 + n - 1
      (k2, after) = case frAfter fr of
        Just a
          | not (joinsNext fr rest) ->
              let (ki, offi) = ruleAfter g a (frNextOverhang fr)
                  notes = sNoteLines st > 0 || not (all (null . lbNotes) (bodyLines (frBody fr)))
                  (k, off)
                    | lastLine + 1 + ki >= cap env st - sNoteLines st = ruleAfterAtEnd g a {rsdOutside = if notes then Nothing else rsdOutside a}
                    | otherwise = (ki, offi)
               in (k, [PlacedRule (frId fr) False (fromIntegral lastLine * p + h + off)])
        _ -> (0, [])
      waiting = case frAfter fr of
        Just a | joinsNext fr rest -> Just (frId fr, g, a, lastLine)
        _ -> Nothing
   in (k1, before, k2, after, waiting)

planNeed :: Env -> St -> Flow -> Plan -> Int
planNeed env st fr plan = needIn env st (planParts fr plan) mempty

-- | A paragraph's block fits by its grid lines alone, a heading's counts its notes.
planParts :: Flow -> Plan -> Need
planParts fr (k1, _, k2, _, _) = case frBody fr of
  RuledLines _ ls -> grid (k1 + length ls + k2)
  RuledHeading _ n ls -> Need (k1 + n + k2) (noteLinesOf ls)
