import JobsRunsOuter
open JobsRunsOuter JobsRunsAligned JobsRuns JobsSteps PhysicalPagination
set_option autoImplicit false

/-! Boundaries of `jobsFromT` in a column of 40 grid lines
(`CausalBoundary.env 40`), the table a number: the first id the next run
reads.  Each run places the figure's id from the table, then one paragraph
beside it of two lines numbered on from it, and returns the table three
further on.  The flows before a list item, the rest of an item and the flows
after the last figure each place one line of a fixed id (100, 200, 300).
The expected text is written from the branches of `jobsFrom` and `itemJobs`:
a figure not in an item runs from the table the run before it returned
(`placedBuilt`); a figure in an item runs after the flows before the item,
the later figures of the item each from the table the run before returned
(`nextBuilt`), then the rest of the item, and the loop goes on from the
table the last run returned. -/

def e40 : Env := CausalBoundary.env 40

def rowsFrom (first n : Nat) : List Line := (List.range n).map fun k => ⟨first + k, [], 0⟩

def para (first n : Nat) : Flow := .paragraph defaultKeep (rowsFrom first n)

def twoLines : Beside :=
  { compose := fun c _ => rowsFrom (text c).length 2, binding := fun _ => (0, 0), keepOf := fun _ => defaultKeep,
    holds := fun _ => false, hold := fun _ _ _ s => s, ident := fun c _ => (text c).length,
    isStanza := fun _ => false, sameVerse := fun _ _ => false }

/-- The run of a figure at the table `t`: the figure's id `t`, then a
    paragraph numbered from `t + 1`; the table it returns is `t + 3`. -/
def toyRun (t : Nat) : RunAtT Nat :=
  { pre := [], ident := t, extent := 2 * CausalBoundary.zw, origin := fun _ _ => 0, positions := [5],
    table := t + 1, first := fun t _ => t,
    beside := fun _ _ _ => twoLines,
    stanza := fun _ _ _ => { follows := fun _ _ _ _ => .ok (0, false, false), fallback := fun _ _ c => .ok c },
    controls := fun _ _ _ => [.noBreak], ahead := fun _ _ rows => rows.map (.paragraph defaultKeep ·),
    orig := fun _ _ => [],
    paragraph := fun _ _ t _ _ c => placeAll CausalBoundary.inner e40 c [.paragraph defaultKeep (rowsFrom t 2)],
    next := fun _ _ t _ _ _ => t + 2 }

def run (t : Nat) (_ _ : Option Nat) (job : Nat) (c : St) : Except Failure (Nat × St) :=
  runAtT CausalBoundary.inner e40 (toyRun t) job c

/-- A loop that drops the table each run returns. -/
def runDropped (t : Nat) (prior done : Option Nat) (job : Nat) (c : St) : Except Failure (Nat × St) :=
  (run t prior done job c).map fun r => (t, r.2)

def jobsOf (itemOf : Nat → Option Nat) (run : Nat → Option Nat → Option Nat → Nat → St → Except Failure (Nat × St)) :
    JobsT Nat :=
  engineJobsT CausalBoundary.inner e40 itemOf (fun _ _ _ _ => [para 100 1]) (fun _ _ _ => [para 200 1])
    (fun _ _ _ => [para 300 1]) run none

def noItem : Nat → Option Nat := fun _ => none
def item : Nat → Option Nat := fun j => if j = 10 ∨ j = 20 then some 1 else none

/-- The text and the last table of the loop from the table 0. -/
def placed (j : JobsT Nat) (jobs : List Nat) : Option (List Nat × Nat) :=
  match jobsFromT j none none 0 (initial e40) jobs with
  | .ok (t, s) => some (text s, t)
  | .error _ => none

def cases : List (String × Option (List Nat × Nat) × Option (List Nat × Nat)) :=
  [("no figure", placed (jobsOf noItem run) [], some ([300], 0)),
   ("one figure", placed (jobsOf noItem run) [10], some ([0, 1, 2, 300], 3)),
   ("two figures, the table handed on", placed (jobsOf noItem run) [10, 20], some ([0, 1, 2, 3, 4, 5, 300], 6)),
   ("three figures", placed (jobsOf noItem run) [10, 20, 30],
     some ([0, 1, 2, 3, 4, 5, 6, 7, 8, 300], 9)),
   ("two figures in an item, then one", placed (jobsOf item run) [10, 20, 30],
     some ([100, 0, 1, 2, 3, 4, 5, 200, 6, 7, 8, 300], 9)),
   ("one figure, then two in an item", placed (jobsOf item run) [30, 10, 20],
     some ([0, 1, 2, 100, 3, 4, 5, 6, 7, 8, 200, 300], 9)),
   ("contrast: the table not handed on", placed (jobsOf noItem runDropped) [10, 20],
     some ([0, 1, 2, 0, 1, 2, 300], 0)),
   ("contrast: not handed on in an item", placed (jobsOf item runDropped) [10, 20, 30],
     some ([100, 0, 1, 2, 0, 1, 2, 200, 0, 1, 2, 300], 0))]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"jobsFromT differs from the branches of jobsFrom: {repr bad}")

-- the pieces read only `itemOf`
example : jobPieces (jobsOf item run).shape none none [10, 20, 30] =
    [.outside none none 10, .run none none 10, .run (some 10) none 20, .rest 1 20, .run (some 20) (some 1) 30,
      .finish (some 30) none] := by
  simp [jobPieces, itemPieces, jobsOf, engineJobsT, JobsT.shape, item, lastOf, List.takeWhile, List.dropWhile,
    List.getLast]
