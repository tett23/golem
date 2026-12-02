import JobsRunsCommitted
open JobsRunsCommitted JobsRunsAdvance JobsRunsInputs PhysicalPagination
set_option autoImplicit false

/-! Boundaries of the lines `parts` commits, on `partsC`.  A column holds 2
lines; the paragraph has three items, one line each.  The part composed
from the item `start` has the lines `900 + start`, ... and a break after
each, at the item after it; its rows are numbered from 10 plus the lines
before it.  The expected values are written from `parts` by hand: the first
part places the lines 900 and 901 in the first column and commits them with
their breaks 1 and 2, and the second part, from the item 2, places the
line 902 in the second column and ends the paragraph. -/

def envOf (capacity columns : Nat) : Env :=
  {pagePitch := 1, fontSize := 1, capacity := capacity, maxCapacity := capacity, separator := 1,
   columns := columns, firstLine := 0, pitchOf := fun _ => 1, faceOf := fun _ => 1,
   headingBounds := fun _ => none, wrappedBefore := fun _ => 0, boxPadding := fun _ => none,
   firstNeed := fun _ _ _ => 0, retention := none, held := fun _ => false}

def env (columns : Nat) : Env := envOf 2 columns

/-- The lines and the breaks of the part composed from the item `start`. -/
def part (_ : St) (_ start : Nat) : List Line × List Nat :=
  (((List.range 3).drop start).map fun k => ⟨900 + k, [], 0⟩, ((List.range 3).drop start).map (· + 1))

/-- The rows of the part, numbered from 10 after the `b` lines before it. -/
def rows (_ : St) (b start : Nat) : List (Line × Nat) :=
  ((List.range 3).drop start).map fun k => (⟨10 + b + (k - start), [], 0⟩, k + 1)

/-- The breaker reads the lines committed only through their number. -/
def breaker (at' : St) (cl : List Line) (_ : List Nat) (start : Nat) : List (Line × Nat) := rows at' cl.length start

def run (columns : Nat) : Except Failure ((St × (List Line × List Nat) × Nat) × St) :=
  partsC (env columns) none breaker part 3 0 (fun _ => true) id none ⟨1, 1, false⟩ true 0 [] [] (initial (env columns))

def runK (columns : Nat) : Except Failure ((St × Nat × Nat) × St) :=
  partsK (env columns) none rows 3 0 (fun _ => true) id none ⟨1, 1, false⟩ true 0 0 (initial (env columns))

def summary : Except Failure ((St × (List Line × List Nat) × Nat) × St) → Option (List Nat × List Nat × Nat × List Nat)
  | .ok ((_, (cl, br), start), s) => some (cl.map (·.id), br, start, text s)
  | .error _ => none

def summaryK : Except Failure ((St × Nat × Nat) × St) → Option (Nat × Nat × List Nat)
  | .ok ((_, b, start), s) => some (b, start, text s)
  | .error _ => none

#eval show IO Unit from do
  -- two columns: the first part commits the lines 900 and 901 and their breaks
  unless summary (run 2) == some ([900, 901], [1, 2], 2, [10, 11, 12]) do
    throw (IO.userError s!"the lines committed differ: {repr (summary (run 2))}")
  -- partsK counts them: two lines before the last part, from the item 2
  unless summaryK (runK 2) == some (2, 2, [10, 11, 12]) do
    throw (IO.userError s!"partsK differs: {repr (summaryK (runK 2))}")
  -- the value stored: the lines committed, then the last part's
  match run 2 with
  | .ok ((at', (cl, br), start), _) =>
    let v := combined ⟨[], []⟩ ⟨(part at' cl.length start).1, (part at' cl.length start).2⟩ cl br
    unless v.lines.map (·.id) == [900, 901, 902] && v.breaks == [1, 2, 3] do
      throw (IO.userError "combined should hold the committed lines and the last part's")
  | .error _ => throw (IO.userError "the paragraph should end")
  -- one column: the last part goes to the next page with the same lines committed
  unless summary (run 1) == some ([900, 901], [1, 2], 2, [10, 11, 12]) do
    throw (IO.userError s!"one column differs: {repr (summary (run 1))}")
  -- contrast: a column of 3 lines holds the paragraph in one part, and no line is committed
  let whole := partsC (envOf 3 1) none breaker part 3 0 (fun _ => true) id none ⟨1, 1, false⟩ true 0 [] []
    (initial (envOf 3 1))
  unless summary whole == some ([], [], 0, [10, 11, 12]) do
    throw (IO.userError s!"one part differs: {repr (summary whole)}")

-- the lines committed are as many as partsK counts
example : (run 2).map projC = runK 2 :=
  partsC_partsK (env 2) none breaker part 3 0 (fun _ => true) id rows (fun _ _ _ _ => rfl)
    (fun _ _ _ => by simp only [rows, part, List.length_map]; exact Nat.le_refl _)
    none ⟨1, 1, false⟩ true 0 [] [] (initial (env 2))

#print axioms JobsRunsAdvance.partsC_partsK
#print axioms JobsRunsAdvance.engineBreaker_change
#print axioms JobsRunsNext.engine_trial_partsK
#print axioms JobsRunsNext.engine_paragraph_run
#print axioms JobsRunsCommitted.root_adr0352_i5_parts_committed_count
#print axioms JobsRunsCommitted.root_adr0352_i5_committed_size
#print axioms JobsRunsCommitted.root_adr0352_i5_committed_values_inputs
