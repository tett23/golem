import JobsRunsValues
open JobsRunsValues JobsRunsBase JobsRunsInputs PhysicalPagination
set_option autoImplicit false

/-! Boundaries of the value `paragraph` stores, on the copy `Composed`.
The part composed after `b` lines has `b + 1` lines numbered from 100 and
one break after each (as `args` of `JobsRunsBaseBoundary.lean`); the lines
committed are numbered from 50.  The expected numbers of lines are written
from `combined` by hand: the lines committed and those composed for the
part.  A value whose part is composed after another number of lines than
those committed breaks `CombineSize`, so `countBefore = length committed`
is needed. -/

def rowsFrom (first n : Nat) : List Line := (ids first n).map fun k => ⟨k, [], 0⟩

def args : CallArgs :=
  { part := fun _ b _ => (rowsFrom 100 (b + 1), ids 1 (b + 1)), firstId := fun _ b _ => 200 + b,
    itemAfter := fun _ _ _ k => k + 1, afterUnits := fun _ _ _ => [],
    items := 0, lastWanted := 0, follows := fun _ => true, keepAfter := 0, span := 0, probe := fun _ => (0, true),
    keep := defaultKeep }

def source (n : Nat) : Composed := { lines := rowsFrom 0 n, breaks := [] }

def at0 : St := initial (CausalBoundary.env 4)

/-- A wrong value: the part composed after one line more than those
    committed. -/
def overCombine (a : CallArgs) (at' : St) (cl : List Line) (br : List Nat) (start : Nat) (v : Composed) : Composed :=
  combined v { lines := (a.part at' (cl.length + 1) start).1, breaks := (a.part at' (cl.length + 1) start).2 } cl br

def sizes : List (String × Nat × Nat) :=
  [("no line committed, one composed, the source's 7 lines replaced",
      sizeC (bodyCombine args at0 [] [] 0 (source 7)), 1),
   ("two lines committed, three composed", sizeC (bodyCombine args at0 (rowsFrom 50 2) [3, 4] 0 (source 7)), 5),
   ("an empty source", sizeC (bodyCombine args at0 (rowsFrom 50 3) [] 0 (source 0)), 7),
   ("a row for each line of the part", (args.compose at0 2 0).length, 3)]

#eval show IO Unit from do
  let bad := sizes.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the line counts differ: {repr bad}")
  -- the lines of `combined`: the committed ones (50, 51), then the part's (100, 101, 102)
  unless (bodyCombine args at0 (rowsFrom 50 2) [3, 4] 0 (source 7)).lines.map (·.id) == [50, 51, 100, 101, 102] do
    throw (IO.userError "combined should hold the committed lines, then those composed")
  -- the breaks of `combined`: the committed ones, then the part's
  unless (bodyCombine args at0 (rowsFrom 50 2) [3, 4] 0 (source 7)).breaks == [3, 4, 1, 2, 3] do
    throw (IO.userError "combined should hold the committed breaks, then those composed")
  -- the source's own lines are not kept
  unless (bodyCombine args at0 [] [] 0 (source 7)).lines.map (·.id) == [100] do
    throw (IO.userError "combined should replace the source's lines")
  -- the rows: the part's lines numbered from `firstId` (202 after two lines), each with the item after it
  unless (args.compose at0 2 0).map (fun r => (r.1.id, r.2)) == [(202, 1), (203, 2), (204, 3)] do
    throw (IO.userError "the rows should be numberedLines of the part")
  -- a part composed after one line more than those committed breaks `CombineSize`
  unless sizeC (overCombine args at0 (rowsFrom 50 2) [] 0 (source 7)) == 6 &&
      2 + (args.compose at0 2 0).length == 5 do
    throw (IO.userError "a part composed after another count should break CombineSize")

-- `combined` of `paragraph` has the lines `CombineSize` asks for, with no premise
example : CombineSize sizeC bodyCombine := root_adr0352_i5_values_combine_size

#print axioms JobsRunsBase.root_adr0352_i5_set_combine_size
#print axioms JobsRunsBase.root_adr0352_i5_call_rows
#print axioms JobsRunsValues.root_adr0352_i5_values_combine_size
#print axioms JobsRunsValues.root_adr0352_i5_values_inputs
