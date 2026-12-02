import JobsRunsAfter
open JobsRunsAfter JobsRunsStart JobsRunsNext PartsFirstIds PhysicalPagination BesideProducer BesideOwnership
  BesideReuse CausalFirstIds
set_option autoImplicit false

/-! The first id after a figure, on the table of `JobsRunsStartBoundary`:
the figure 1 owns the paragraphs 2, 3 and 4 of 2, 0 and 5 rows, the figure 5
the paragraph 6 of 1 row, the unit 0 contributes 1 id, and the flow starts at
the id 10.  The expected ids are written from `numberComposedFlow`: a unit
after a figure starts at the figure's first id plus one for the figure plus
the rows of the paragraphs its owner selects. -/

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

def runOf (owner : Nat) (units : List (Nat × Option Nat)) : EngineRun Nat :=
  { current := kinds, count := 7, owner := owner, size := id, units := units, next := 10,
    call := fun _ _ _ _ _ =>
      { compose := fun _ _ _ => [], part := fun _ _ _ => ([], []), combine := fun _ cl _ _ _ => cl.length, afterUnits := fun _ _ _ => [], items := 0,
        lastWanted := 0, follows := fun _ => true, hold := id, keep := defaultKeep } }

def first1 : EngineRun Nat := runOf 1 [(1, none)]
def first5 : EngineRun Nat := runOf 5 [(1, none), (1, some 1)]

def store (k v : Nat) : Nat → Option Nat := adjustBeside (fun _ => v) k body

def cases : List (String × Nat × Nat) :=
  [("no paragraph beside the figure", first1.after (fun _ => none), 12),
   ("three paragraphs of 2, 0 and 5 rows", first1.after body, 19),
   ("the figure 5 after the figure 1 and its 7 rows, one paragraph", first5.after body, 21),
   ("the last paragraph stores 9 rows", first1.after (store 4 9), 23),
   ("the last paragraph stores 0 rows", first1.after (store 4 0), 14),
   ("the scan over the units and the figure's own", (unitContributions body kinds 7 id
     ((1, none) :: [(1, some 1)])).foldl Nat.add 10, 19),
   ("contrast: without the figure's own id", first1.ownerFirst body +
     ownedRows (countsFor (first1.keys body) (rowCount id body)), 18),
   ("contrast: the first paragraph stores 7 rows, not the last", first1.after (store 2 7), 24)]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the first id after the figure differs: {repr bad}")

-- `after_advance` on the last key: the first id of the paragraph 4 plus its new rows
example : first1.after (store 4 9) = first1.first body 4 + 9 := by decide
-- contrast: on the first key the rows of the keys after it come too
example : first1.after (store 2 7) ≠ first1.first body 2 + 7 := by decide

theorem body_typed : ∀ k, (body k).isSome = true → kinds k = some .paragraph := by
  intro k hk
  revert hk; unfold body; split <;> first | decide | (intro h; simp at h)

/-- The general theorem on this table. -/
example : first1.after (store 4 9) = first1.first body 4 + rowCount id (store 4 9) 4 :=
  after_advance first1
    { figure := rfl, earlier := by intro _ _ h; simp [first1, runOf] at h,
      hold := fun _ _ _ _ _ s => Step.refl s, size := fun _ _ _ _ _ => ⟨fun _ _ _ _ _ => by simp [first1, runOf], fun _ _ _ => by simp [first1, runOf]⟩ }
    body (fun _ => 9) [2, 3] 4 body_typed (by decide)

/-- The invariant with no index left, where the run starts beside no paragraph. -/
example : first1.InvAfter (fun _ => none) (11 + 1) [] :=
  root_adr0352_i5_engine_h0_after first1 (fun _ => none) [] 11 (by intro _ h; simp at h) (by decide) (by decide)
