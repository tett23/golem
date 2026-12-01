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
    stanza := fun _ _ _ => { follows := fun _ _ _ _ => .ok (0, false, false), fallback := fun _ _ c => .ok c },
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

/-- With the table kept, `runAtT` is `runAt` at that table. -/
example (pre : List Flow) (ident : Nat) (positions : List Nat) (start : Nat) (c : St) :
    runAtT CausalBoundary.inner e4 (toy pre ident positions start id) 0 c =
      (runAt CausalBoundary.inner e4 ((toy pre ident positions start id).at start) 0 c).map (fun s => (start, s)) :=
  runAtT_const CausalBoundary.inner e4 (toy pre ident positions start id) (fun _ _ _ _ _ _ => rfl) 0 c
