import JobsRunsDecide
open JobsRunsDecide JobsRunsOuter JobsRunsAligned JobsRuns JobsSteps PhysicalPagination JobsRunsInputs JobsRunsOwners
  JobsRunsEmit JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of `jobsFromK` against `jobsFromT`, on the toy loop of
`JobsRunsOuterBoundary.lean` (each run places the figure's id from the
table and two lines beside it; the flows before an item, the rest of an
item and the flows after the last figure place 100, 200 and 300).  The
decisions of `jobsFromK` read the first flow at each figure's `FWrapped` in
fixed keyed flows under the keys of `itemOwners` (`rekey`), with the
figure's id as its first id.  The expected values are those of
`jobsFromT` with `itemOf` read off the same flows, and the text written
from the branches of `jobsFrom` and `itemJobs`. -/

def e40 : Env := CausalBoundary.env 40

def rowsFrom (first n : Nat) : List Line := (List.range n).map fun k => ⟨first + k, [], 0⟩

def para (first n : Nat) : Flow := .paragraph defaultKeep (rowsFrom first n)

def wr (z : Nat) : Flow := .wrapped z 0 []

def space : Flow := .space 0

def sect : Flow := .start .page

def twoLines : Beside :=
  { compose := fun c _ => rowsFrom (text c).length 2, binding := fun _ => (0, 0), keepOf := fun _ => defaultKeep,
    holds := fun _ => false, hold := fun _ _ _ s => s, ident := fun c _ => (text c).length,
    isStanza := fun _ => false, sameVerse := fun _ _ => false }

def toyRun (t : Nat) : RunAtT Nat :=
  { pre := [], ident := t, extent := 2 * CausalBoundary.zw, origin := fun _ _ => 0, positions := [5],
    table := t + 1, first := fun t _ => t,
    beside := fun _ _ _ => twoLines,
    verses := fun _ _ t _ _ c => .ok (t, c),
    controls := fun _ _ _ => [.noBreak], ahead := fun _ _ rows => rows.map (.paragraph defaultKeep ·),
    orig := fun _ _ => [],
    paragraph := fun _ _ t _ _ c => placeAll CausalBoundary.inner e40 c [.paragraph defaultKeep (rowsFrom t 2)],
    next := fun _ _ t _ _ _ => t + 2 }

def run (t : Nat) (_ _ : Option Nat) (job : Nat) (c : St) : Except Failure (Nat × St) :=
  runAtT CausalBoundary.inner e40 (toyRun t) job c

def jobsOf (itemOf : Nat → Option Nat) : JobsT Nat :=
  engineJobsT CausalBoundary.inner e40 itemOf (fun _ _ _ _ => [para 100 1]) (fun _ _ _ => [para 200 1])
    (fun _ _ _ => [para 300 1]) run none

/-- The item of a figure read off keyed flows: the key of its `FWrapped`. -/
def itemIn (l : List (Option Nat × Flow)) (j : Nat) : Option Nat :=
  match l.find? (fun e => isWrappedAt j e.2) with
  | some (k, _) => k
  | none => none

def keyAtL (l : List (Option Nat × Flow)) (retaining : Bool) (_ : Nat) (prior done : Option Nat) (job : Nat) :
    Option Nat :=
  keyAt retaining (atOn (rekey l) id prior done job)

def nextL (l : List (Option Nat × Flow)) (_ : Nat) (key prior next : Nat) : Bool :=
  nextIn key (atOn (rekey l) id (some prior) none next)

def result (r : Except Failure (Nat × St)) : Option (List Nat × Nat) :=
  match r with
  | .ok (t, s) => some (text s, t)
  | .error _ => none

def placedT (l : List (Option Nat × Flow)) (retaining : Bool) (prior done : Option Nat) (jobs : List Nat) :
    Option (List Nat × Nat) :=
  result (jobsFromT (jobsOf (itemOfC retaining (itemIn l))) prior done 0 (initial e40) jobs)

def placedK (l : List (Option Nat × Flow)) (retaining : Bool) (prior done : Option Nat) (jobs : List Nat) :
    Option (List Nat × Nat) :=
  result (jobsFromK (jobsOf (itemOfC retaining (itemIn l))) (keyAtL l retaining) (nextL l) prior done 0
    (initial e40) jobs)

/-- Figures 10 and 20 in item 1, with a section start before the item and
    a bare space between its figures, then figure 30 outside any item. -/
def items : List (Option Nat × Flow) :=
  [(some 1, sect), (some 1, wr 10), (some 1, para 11 1), (some 1, space), (some 1, wr 20), (some 1, space),
    (none, wr 30)]

/-- Figure 10 outside any item, then figures 20 and 30 in item 2, with a
    space keyed by the figure before it. -/
def later : List (Option Nat × Flow) :=
  [(none, wr 10), (none, space), (some 2, wr 20), (some 2, wr 30), (some 2, para 31 1)]

/-- Two items one after the other: figure 10 in item 1, figure 20 in item 2. -/
def twoItems : List (Option Nat × Flow) :=
  [(some 1, wr 10), (some 1, space), (some 2, sect), (some 2, wr 20)]

def cases : List (String × Option (List Nat × Nat) × Option (List Nat × Nat)) :=
  [("no figure", placedK items true none none [], some ([300], 0)),
   ("two figures in an item, then one", placedK items true none none [10, 20, 30],
     some ([100, 0, 1, 2, 3, 4, 5, 200, 6, 7, 8, 300], 9)),
   ("one figure, then two in an item", placedK later true none none [10, 20, 30],
     some ([0, 1, 2, 100, 3, 4, 5, 6, 7, 8, 200, 300], 9)),
   ("two items one after the other", placedK twoItems true none none [10, 20],
     some ([100, 0, 1, 2, 200, 100, 3, 4, 5, 200, 300], 6)),
   ("not retaining: no item", placedK items false none none [10, 20, 30],
     some ([0, 1, 2, 3, 4, 5, 6, 7, 8, 300], 9))]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"jobsFromK differs from the branches of jobsFrom: {repr bad}")

#eval show IO Unit from do
  -- jobsFromK and jobsFromT agree where the loop starts (hdone holds)
  for (l, jobs) in [(items, [10, 20, 30]), (later, [10, 20, 30]), (twoItems, [10, 20]), (items, [10]), (items, [30]),
      (later, [20, 30]), (later, [])] do
    for r in [true, false] do
      unless placedK l r none none jobs == placedT l r none none jobs do
        throw (IO.userError s!"jobsFromK and jobsFromT differ on {jobs} (retaining {r})")

#eval show IO Unit from do
  -- without hdone (a finished item 1 and no figure before it), the flows of
  -- item 1 are dropped and the first flow at figure 10 is missing: the
  -- loops differ
  unless placedK twoItems true none (some 1) [10, 20] == some ([0, 1, 2, 100, 3, 4, 5, 200, 300], 6) &&
      placedT twoItems true none (some 1) [10, 20] == some ([100, 0, 1, 2, 200, 100, 3, 4, 5, 200, 300], 6) do
    throw (IO.userError "jobsFromK should differ from jobsFromT without hdone")
  unless keyAtL twoItems true 0 none (some 1) 10 == none && itemIn twoItems 10 == some 1 do
    throw (IO.userError "the item read at figure 10 should be missing without hdone")
  -- with hdone (item 1 finished at figure 20), figure 30 is read outside it
  unless keyAtL items true 0 (some 20) (some 1) 30 == none do
    throw (IO.userError "figure 30 should be outside any item")
  -- nextIn: figure 20 is in item 1 after figure 10, figure 30 is not
  unless nextL items 0 1 10 20 && !nextL items 0 1 20 30 do
    throw (IO.userError "nextIn differs from the items")

#print axioms JobsRunsDecide.root_adr0352_i5_decide_jobsFrom
#print axioms JobsRunsDecide.root_adr0352_i5_decide_inputs
