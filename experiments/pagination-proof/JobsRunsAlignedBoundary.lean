import JobsRunsAligned
open JobsRunsAligned JobsRuns JobsSteps PhysicalPagination
set_option autoImplicit false

/-! Boundaries of `runAtT` in a column of 4 grid lines (`CausalBoundary.env 4`),
the table a number: the first id it gives every paragraph.  Each paragraph
beside the figure places two lines numbered from the table, not from the
cursor, as golem-typeset's `paragraph` numbers from `bUnitFirsts built`.
The table the paragraph returns is the one it read plus the lines it placed
(the table that agrees with the cursor it leaves), or, in the contrast
cases, the one it read or a table one too far.  The expected text is written
from the branches of `runJob` and `paragraphs`: the prefix's lines, the
figure's id, then two ids from the table per paragraph. -/

def e4 : Env := CausalBoundary.env 4

def rowsFrom (first n : Nat) : List Line := (List.range n).map fun k => ⟨first + k, [], 0⟩

def twoLines : Beside :=
  { compose := fun c _ => rowsFrom (text c).length 2, binding := fun _ => (0, 0), keepOf := fun _ => defaultKeep,
    holds := fun _ => false, hold := fun _ _ _ s => s, ident := fun c _ => (text c).length,
    isStanza := fun _ => false, sameVerse := fun _ _ => false }

/-- A run whose paragraphs number from the table `t` and return `next t`. -/
def toy (pre : List Flow) (ident : Nat) (positions : List Nat) (start : Nat) (next : Nat → Nat) : RunAtT Nat :=
  { pre := pre, ident := ident, extent := 2 * CausalBoundary.zw, origin := fun _ _ => 0, positions := positions,
    table := start, first := fun t _ => t,
    beside := fun _ _ _ => twoLines,
    verses := fun _ _ t _ _ c => .ok (t, c),
    controls := fun _ _ _ => [.noBreak], ahead := fun _ _ rows => rows.map (.paragraph defaultKeep ·),
    orig := fun _ _ => [],
    paragraph := fun _ _ t _ _ c => placeAll CausalBoundary.inner e4 c [.paragraph defaultKeep (rowsFrom t 2)],
    next := fun _ _ t _ _ _ => next t }

/-- The text, the figures and the last table of a run from the start. -/
def placed (r : RunAtT Nat) : Option (List Nat × List Nat × Nat) :=
  match runAtT CausalBoundary.inner e4 r 0 (initial e4) with
  | .ok (t, s) => some (text s, figs s, t)
  | .error _ => none

def para (first n : Nat) : Flow := .paragraph defaultKeep (rowsFrom first n)

def cases : List (String × Option (List Nat × List Nat × Nat) × Option (List Nat × List Nat × Nat)) :=
  [("nothing beside", placed (toy [para 0 1] 1 [] 2 (· + 2)), some ([0, 1], [], 2)),
   ("one beside, aligned", placed (toy [para 0 1] 1 [5] 2 (· + 2)), some ([0, 1, 2, 3], [], 4)),
   ("two beside, aligned", placed (toy [para 0 1] 1 [5, 6] 2 (· + 2)), some ([0, 1, 2, 3, 4, 5], [], 6)),
   ("three beside, aligned", placed (toy [para 0 1] 1 [5, 6, 7] 2 (· + 2)),
     some ([0, 1, 2, 3, 4, 5, 6, 7], [], 8)),
   ("figure, then two beside", placed (toy [.figure 50 CausalBoundary.zw] 0 [5, 6] 1 (· + 2)),
     some ([0, 1, 2, 3, 4], [50], 5)),
   ("table not handed on", placed (toy [para 0 1] 1 [5, 6] 2 id), some ([0, 1, 2, 3, 2, 3], [], 2)),
   ("table one too far", placed (toy [para 0 1] 1 [5, 6] 2 (· + 3)), some ([0, 1, 2, 3, 5, 6], [], 8)),
   ("first id off the cursor", placed (toy [para 0 1] 1 [5] 7 (· + 2)), some ([0, 1, 7, 8], [], 9))]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"runAtT differs from the branches of runJob: {repr bad}")

/-! Boundaries of `idCount`: the number of ids placed at a cursor counts
the figures' ids as well as the text.  A figure that is not wrapped takes
the next id (`nuNext = nextId + 1` in `numberOther`), so after the figure 0
the wrapped figure takes 1 and the paragraphs beside it 2 to 5.  The table
gives the first paragraph the id after the figure's, as `I5_runAtT_steps`
asks (`ha`, `h0`); the ids placed are then 0 to 5, each once, and the run
places what `runPlacedT` says.  In the contrast the figure's id is the
length of the text before it, as the version before the ids were counted
asked: it is 0, the id of the figure before it. -/

/-- The text, the figures and `idCount` of the cursor a run leaves. -/
def placedN (r : RunAtT Nat) : Option (List Nat × List Nat × Nat) :=
  match runAtT CausalBoundary.inner e4 r 0 (initial e4) with
  | .ok (_, s) => some (text s, figs s, idCount s)
  | .error _ => none

def idCases : List (String × Option (List Nat × List Nat × Nat) × Option (List Nat × List Nat × Nat)) :=
  [("figure, then two beside, ids counted", placedN (toy [.figure 0 CausalBoundary.zw] 1 [5, 6] 2 (· + 2)),
     some ([1, 2, 3, 4, 5], [0], 6)),
   ("nothing before, ids counted", placedN (toy [] 0 [5] 1 (· + 2)), some ([0, 1, 2], [], 3)),
   ("contrast: figure's id from the text", placedN (toy [.figure 0 CausalBoundary.zw] 0 [5] 1 (· + 2)),
     some ([0, 1, 2], [0], 4))]

#eval show IO Unit from do
  let bad := idCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"idCount differs from the ids placed: {repr bad}")
  -- with the figure's id from `idCount`, the ids placed are 0 to 5 once each
  match placedN (toy [.figure 0 CausalBoundary.zw] 1 [5, 6] 2 (· + 2)) with
  | some (t, g, n) =>
    unless (g ++ t) == List.range n do throw (IO.userError s!"the ids placed are not 0 to {n}: {repr (g ++ t)}")
    -- `runPlacedT`: the prefix's lines and figures, the figure's id, then
    -- lines numbered on from the ids placed at the start, the prefix's and
    -- the figure's
    unless (t, g) == ([] ++ [1] ++ ids (0 + placedCount [.figure 0 CausalBoundary.zw] + 1) 4, [0]) do
      throw (IO.userError "the run does not place what runPlacedT says")
  | none => throw (IO.userError "the run failed")
  -- contrast: from the text alone the figure's id repeats the figure's before it
  match placedN (toy [.figure 0 CausalBoundary.zw] 0 [5] 1 (· + 2)) with
  | some (t, g, _) =>
    if (g ++ t).length == (g ++ t).eraseDups.length then
      throw (IO.userError "the contrast should repeat an id")
  | none => throw (IO.userError "the contrast run failed")

