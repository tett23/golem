import JobsRunsValues
open JobsRunsValues JobsRunsBase JobsRunsInputs PhysicalPagination
set_option autoImplicit false

/-! Boundaries of the value `paragraph` stores, on the copy `Composed`.
The call composes `b + 1` rows (as `args` of `JobsRunsBaseBoundary.lean`), and
the part composed has one line for each of them; the lines committed are
`b` lines numbered from 50.  The expected numbers of lines are written from
`combined` by hand: the lines committed and those composed for the part.
A call whose committed lines are not `countBefore` breaks `CombineSize`,
so the premise `hb` is needed. -/

def rowsFrom (first n : Nat) : List Line := (ids first n).map fun k => ⟨k, [], 0⟩

def args : CallArgs :=
  { compose := fun _ b _ => (ids 0 (b + 1)).map fun k => (⟨k, [], 0⟩, 0), afterUnits := fun _ _ _ => [],
    items := 0, lastWanted := 0, follows := fun _ => true, keepAfter := 0, span := 0, probe := fun _ => (0, true),
    keep := defaultKeep }

/-- The part composed: one line for each row of the call. -/
def tail (a : CallArgs) (at' : St) (b start : Nat) : Composed :=
  { lines := rowsFrom 100 (a.compose at' b start).length, breaks := [] }

/-- `committed` of `paragraph`: `countBefore` lines. -/
def committedB (_ : CallArgs) (_ : St) (b _ : Nat) (_ : Composed) : List Line := rowsFrom 50 b

/-- A wrong `committed`: one line more than `countBefore`. -/
def committedOver (_ : CallArgs) (_ : St) (b _ : Nat) (_ : Composed) : List Line := rowsFrom 50 (b + 1)

def noBreaks (_ : CallArgs) (_ : St) (_ _ : Nat) (_ : Composed) : List Nat := []

def source (n : Nat) : Composed := { lines := rowsFrom 0 n, breaks := [] }

def at0 : St := initial (CausalBoundary.env 4)

def sizes : List (String × Nat × Nat) :=
  [("no line committed, one composed, the source's 7 lines replaced",
      sizeC (bodyCombine committedB noBreaks tail args at0 0 0 (source 7)), 1),
   ("two lines committed, three composed", sizeC (bodyCombine committedB noBreaks tail args at0 2 0 (source 7)), 5),
   ("an empty source", sizeC (bodyCombine committedB noBreaks tail args at0 3 0 (source 0)), 7),
   ("the lines are those committed, then those composed",
      ((bodyCombine committedB noBreaks tail args at0 2 0 (source 7)).lines.map (·.id)).length, 5)]

#eval show IO Unit from do
  let bad := sizes.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the line counts differ: {repr bad}")
  -- the lines of `combined`: the committed ones (50, 51), then the part's (100, 101, 102)
  unless (bodyCombine committedB noBreaks tail args at0 2 0 (source 7)).lines.map (·.id) == [50, 51, 100, 101, 102] do
    throw (IO.userError "combined should hold the committed lines, then those composed")
  -- the source's own lines are not kept
  unless (bodyCombine committedB noBreaks tail args at0 0 0 (source 7)).lines.map (·.id) == [100] do
    throw (IO.userError "combined should replace the source's lines")
  -- one committed line too many breaks `CombineSize`
  unless sizeC (bodyCombine committedOver noBreaks tail args at0 2 0 (source 7)) == 6 &&
      2 + (args.compose at0 2 0).length == 5 do
    throw (IO.userError "a wrong committed should break CombineSize")

-- `combined` of `paragraph` has the lines `CombineSize` asks for
example : CombineSize sizeC (bodyCombine committedB noBreaks tail) :=
  root_adr0352_i5_values_combine_size committedB noBreaks tail (fun _ _ _ _ => 0)
    (fun _ _ b _ _ => by simp only [committedB, rowsFrom, List.length_map, length_ids])
    (fun a at' b start => by
      simp only [numberedRows, tail, rowsFrom, List.length_map, length_ids]
      rw [length_zip_same _ _ (by rw [length_ids, length_zip_same _ _ (by rw [length_ids, List.length_map,
        length_ids]), length_ids]), length_ids])

#print axioms JobsRunsBase.root_adr0352_i5_set_combine_size
#print axioms JobsRunsValues.root_adr0352_i5_values_combine_size
#print axioms JobsRunsValues.root_adr0352_i5_values_inputs
