import JobsRunsStart
open JobsRunsStart JobsRunsNext PartsFirstIds PhysicalPagination BesideProducer BesideOwnership BesideReuse
set_option autoImplicit false

/-! The indices of a run and the figure's first id, on the table of
`JobsRunsAdvanceBoundary`: the figure 1 owns the paragraphs 2, 3 and 4 of 2,
0 and 5 rows, the unit 0 before it contributes 1 id, and the flow starts at
the id 10.  The expected indices are written from `besideParagraphs`: keys
with a value are taken, a control is passed over, anything else ends the
list.  The expected first ids are written from `numberComposedFlow` and
`besideFirsts`: the figure has 10 plus the unit 0's 1, the first paragraph
beside it the next id. -/

def kinds : Nat → Option Kind
  | 0 => some .other
  | 1 => some .figure
  | 2 => some .paragraph
  | 3 => some .paragraph
  | 4 => some .paragraph
  | 5 => some .figure
  | 6 => some .paragraph
  | _ => none

def body : Nat → Option Nat := fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none

/-- The key 3 a control, with no value. -/
def kindsControl : Nat → Option Kind := fun k => if k = 3 then some .control else kinds k
def bodyControl : Nat → Option Nat := fun k => if k = 3 then none else body k

def run (current : Nat → Option Kind) : EngineRun Nat :=
  { current := current, count := 7, owner := 1, size := id, units := [(1, none)], next := 10,
    call := fun _ _ _ _ _ =>
      { compose := fun _ _ _ => [], part := fun _ _ _ => ([], []), combine := fun _ _ _ _ v => v, afterUnits := fun _ _ _ => [], items := 0,
        lastWanted := 0, follows := fun _ => true, hold := id, keep := defaultKeep } }

def member (b : Nat → Option Nat) (k : Nat) : Bool := (b k).isSome

-- the paragraphs after the figure, up to the figure 5
example : besideGo (member body) (controlAt kinds) 2 5 = [2, 3, 4] := by decide
-- a control is passed over
example : besideGo (member bodyControl) (controlAt kindsControl) 2 5 = [2, 4] := by decide
-- the key 3 with neither a value nor a control kind ends the list
example : besideGo (member bodyControl) (controlAt kinds) 2 5 = [2] := by decide
-- from the figure 5, the paragraph 6
example : besideGo (member body) (controlAt kinds) 6 1 = [6] := by decide
-- the figure's first id and the first paragraph's
example : (run kinds).ownerFirst body = 11 := by decide
example : (run kinds).first body 2 = 12 := by decide
-- contrast: the second key starts after the first's rows, not at the figure's next id
example : (run kinds).first body 3 = 14 := by decide

theorem body_typed : ∀ k, (body k).isSome = true → kinds k = some .paragraph := by
  intro k hk
  revert hk; unfold body; split <;> first | decide | (intro h; simp at h)

/-- The general theorem on this table. -/
example : (run kinds).Inv body (11 + 1) [2, 3, 4] :=
  root_adr0352_i5_engine_h0 (run kinds) body [2, 3, 4] 11 body_typed (by decide) (by decide)
