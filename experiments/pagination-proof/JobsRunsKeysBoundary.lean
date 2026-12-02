import JobsRunsKeys
open JobsRunsFlow JobsRunsFlow.FlowModel JobsRunsKeys JobsRunsNext PhysicalPagination BesideProducer BesideOwnership
  BesideClassifiedPrefix CausalFirstIds
set_option autoImplicit false

/-! The flow of `JobsRunsFlowBoundary.lean`: thirteen units from the id 10,
the figure 1 owning the paragraphs 2 and 3 of 2 and 0 rows, the figure 5
owning the paragraph 6 of 3 rows, the figure 8 owning the paragraph 9 of 1
row.  `store 2 5` is the table a run of the figure 1 hands on when it
stores 5 rows at the paragraph 2: it has the keys of `body`, so the copy
that classifies at it gives what the copy at `body` gives (the figure 1's
unit ends at 17 and the figure 5 moves to 19).  `extra` has the key 4 as
well, which no run stores: there the figure 1 also owns the paragraph 4 of
1 row, and the unit 4 stops counting its 2 lines, so the figure 5 is at 15;
the copy that classifies at `body` counts the unit 4 twice and puts it at
17. -/

def kinds : Nat → Option Kind
  | 0 => some .other
  | 1 | 5 | 8 | 11 => some .figure
  | _ => some .paragraph

def body : Nat → Option Nat := fun k => match k with | 2 => some 2 | 3 => some 0 | 6 => some 3 | 9 => some 1 | _ => none

def mkLines : Nat → Nat → List Line
  | _, 0 => []
  | n, c + 1 => ⟨n, [], 0⟩ :: mkLines (n + 1) c

def emitAt (_ : Nat → Option Nat) (i n c : Nat) : List Flow :=
  if i = 1 ∨ i = 5 ∨ i = 8 ∨ i = 11 then
    .wrapped n 0 (mkLines (n + 1) (min 1 (c - 1))) :: (if c ≤ 2 then [] else [.continued defaultKeep (mkLines (n + 2) (c - 2))])
  else if c = 0 then [] else [.paragraph defaultKeep (mkLines n c)]

def model (shape : Nat → Option Nat) : FlowModel Nat :=
  { current := kinds, count := 13, size := id, shape := shape, skip := fun _ => false,
    slots := [.ordinary 1, .wrapped, .ordinary 5, .ordinary 5, .ordinary 2, .wrapped, .ordinary 4, .ordinary 1,
      .wrapped, .ordinary 2, .ordinary 2, .wrapped, .ordinary 1],
    next := 10, keyOf := fun i => if 4 ≤ i ∧ i ≤ 10 then some 7 else none, emit := emitAt }

def m : FlowModel Nat := model body

def call : Region → Int → (Nat → Option Nat) → Nat → List Nat → PartsCall Nat := fun _ _ _ _ _ =>
  { compose := fun _ _ _ => [], part := fun _ _ _ => ([], []), combine := fun _ cl _ _ _ => cl.length, afterUnits := fun _ _ _ => [], items := 0,
    lastWanted := 0, follows := fun _ => true, hold := id, keep := defaultKeep }

def store (k v : Nat) : Nat → Option Nat := adjustBeside (fun _ => v) k body

def itemOf : Nat → Option Nat := m.keyOf

def len (fs : List Flow) : Nat := (sourceText fs).length

def extra : Nat → Option Nat := fun k => if k = 4 then some 1 else body k

def cases : List (String × Nat × Nat) :=
  [("store 2 5: after the figure 1, classified at the table", (m.withShape (store 2 5)).nextFirst (store 2 5) (some 1) none, 17),
   ("store 2 5: the run's after, classified at the table", ((m.withShape (store 2 5)).run 1 call).after (store 2 5), 17),
   ("store 2 5: the figure 5, classified at the table", (m.withShape (store 2 5)).firstOf (store 2 5) 5, 19),
   ("store 2 5: the figure 5, classified at body", m.firstOf (store 2 5) 5, 19),
   ("body: the figure 8, classified at the table", (m.withShape body).firstOf body 8, 21),
   ("body: after the item, classified at the table", (m.withShape body).nextFirst body (some 8) (some 7), 25),
   ("extra: after the figure 1 and its 2, 0 and 1 rows", (m.withShape extra).nextFirst extra (some 1) none, 15),
   ("extra: the figure 5 when the unit 4 is a paragraph beside the figure 1", (m.withShape extra).firstOf extra 5, 15),
   ("contrast: classified at body, the unit 4 counts twice", m.firstOf extra 5, 17)]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the first ids at the table differ: {repr bad}")

-- storing a composition keeps the keys, so the classification at the table is that at `body`
example : classifiedParts (store 2 5) (fun _ => false) 0 m.slots = m.parts := by decide
-- the empty table: no unit is beside a figure, and the classification differs
example : classifiedParts (fun _ : Nat => (none : Option Nat)) (fun _ => false) 0 m.slots ≠ m.parts := by decide
-- the table with the key 4 classifies the unit 4 as beside a figure
example : (classifiedParts extra (fun _ => false) 0 m.slots).get? 4 = some (0, none) ∧ m.parts.get? 4 = some (2, none) := by
  decide
