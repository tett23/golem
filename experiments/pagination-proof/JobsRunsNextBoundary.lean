import JobsRunsNext
open JobsRunsNext JobsRunsAdvance PartsFirstIds PhysicalPagination BesideProducer BesideOwnership BesideReuse
set_option autoImplicit false

/-! The keys and first ids golem-typeset's paragraph reads from the table,
on the table of `JobsRunsAdvanceBoundary`: the figure 1 owns the paragraphs
2, 3 and 4 of 2, 0 and 5 rows, after a unit of 10 ids, so the paragraph 2
starts at 12.  The expected keys are those `besideParagraphs` selects, and
the expected ids are written from `besideFirsts`: the owner's first id plus
one plus the rows of the owned paragraphs before the key. -/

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

def run : EngineRun Nat :=
  { current := kinds, count := 7, owner := 1, size := id, units := [(1, none)], next := 10,
    call := fun _ _ _ _ _ =>
      { compose := fun _ _ _ => [], part := fun _ _ _ => ([], []), combine := fun _ _ _ _ v => v, afterUnits := fun _ _ _ => [], items := 0,
        lastWanted := 0, follows := fun _ => true, hold := id, keep := defaultKeep } }

/-- The paragraph 2 storing 7 rows, as `parts` stores `combined`. -/
def stored : Nat → Option Nat := adjustBeside (fun _ => 7) 2 body

-- the keys split at a key, and a key the owner does not select
example : keysBefore [2, 3, 4] 3 = [2] ∧ keysAfter [2, 3, 4] 3 = [4] := by decide
example : keysBefore [2, 3, 4] 2 = [] ∧ keysAfter [2, 3, 4] 2 = [3, 4] := by decide
example : keysBefore [2, 3, 4] 4 = [2, 3] ∧ keysAfter [2, 3, 4] 4 = [] := by decide
example : keysBefore [2, 3, 4] 6 = [2, 3, 4] ∧ keysAfter [2, 3, 4] 6 = [] := by decide
-- the owner selects the same keys before and after the paragraph stores rows
example : run.keys body = [2, 3, 4] := by decide
example : run.keys stored = [2, 3, 4] := by decide
-- the first ids before the change
example : run.first body 2 = 12 ∧ run.first body 3 = 14 ∧ run.first body 4 = 14 := by decide
-- after the paragraph 2 stores 7 rows, the keys after it start 7 after its first id 12
example : run.first stored 2 = 12 ∧ run.first stored 3 = 19 ∧ run.first stored 4 = 19 := by decide
-- contrast: split as if the key had no keys before it, the key 3 starts at the owner's
example : (besideFirst stored kinds 7 id [(1, none)] [] [] [4] 3 10).getD 0 = 12 := by decide

theorem stored_typed : ∀ k, (stored k).isSome = true → kinds k = some .paragraph := by
  intro k hk
  rw [show (stored k).isSome = (body k).isSome from root_adr0352_i5_adjust_preserves_domain _ _ _ _] at hk
  revert hk; unfold body; split <;> first | decide | (intro h; simp at h)

-- the invariant after the paragraph 2: the keys left are [3, 4] and start at 19
example : run.Inv stored 19 [3, 4] := ⟨stored_typed, [2], by decide, by intro j hj; cases hj; decide⟩
-- contrast: the first id the key 3 had before the 7 rows were stored does not keep it
example : ¬ run.Inv stored 14 [3, 4] := by
  intro ⟨_, _, _, h⟩
  have := h 3 rfl
  revert this; decide

/-- The general split on these keys. -/
example : keysBefore ([2] ++ 3 :: [4]) 3 = [2] ∧ keysAfter ([2] ++ 3 :: [4]) 3 = [4] :=
  keys_split [2] [4] 3 (by simp [NoRepeat])
