import JobsRunsFlow
open JobsRunsFlow JobsRunsFlow.FlowModel JobsRunsNext PhysicalPagination BesideProducer BesideOwnership
  BesideClassifiedPrefix CausalFirstIds
set_option autoImplicit false

/-! The flow of thirteen units from the id 10.  The figure 1 owns the
paragraphs 2 and 3 of 2 and 0 rows; the figure 5 in the list item 7 owns
the paragraph 6 of 3 rows; the figure 8 in the same item owns the paragraph
9 of 1 row; the figure 11 after the item owns none.  The units 0, 4, 7, 10
and 12 give 1, 2, 1, 2 and 1 lines, and the units 4 to 10 are in the item.
A wrapped figure gives its first line beside it in `FWrapped` and the rest
in `FContinued`.  The expected ids are written from `numberComposedFlow` and
`remainingKeyed`: the figures have the ids 11, 16, 21 and 25, and the units
after them start at 14, 20, 23 and 26. -/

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

def cases : List (String × Nat × Nat) :=
  [("the first id of the flow (h0)", m.nextFirst body none none, 10),
   ("the figure 1 after the unit 0 of one line", m.firstOf body 1, 10 + len (m.pre itemOf (fun _ fs => fs) body none none 1)),
   ("after the figure 1 and its 2 and 0 rows (hafter)", m.nextFirst body (some 1) none, 14),
   ("after equals the run's after", (m.run 1 call).after body, 14),
   ("the item's flows before the figure 5 (houtside)", len (m.pre itemOf (fun _ fs => fs) body (some 1) none 5), 2),
   ("no flows before the item", len (m.before itemOf (fun _ fs => fs) body (some 1) none 5), 0),
   ("from the start of the flow, the item's flows before the figure 5", len (m.pre itemOf (fun _ fs => fs) body none none 5), 2),
   ("from the start of the flow, the flows before the item", len (m.before itemOf (fun _ fs => fs) body none none 5), 4),
   ("the figure 5", m.firstOf body 5, 16),
   ("after the figure 5 and its 3 rows", m.nextFirst body (some 5) none, 20),
   ("the item's flows between the figures 5 and 8 (hitem)", len (m.pre itemOf (fun _ fs => fs) body (some 5) none 8), 1),
   ("the figure 8", m.firstOf body 8, 21),
   ("after the figure 8 and its row", m.nextFirst body (some 8) none, 23),
   ("the rest of the item after the figure 8 (hrest)", len (m.rest body 7 8), 2),
   ("after the item", m.nextFirst body (some 8) (some 7), 25),
   ("the figure 11 right after the item", m.firstOf body 11, 25 + len (m.pre itemOf (fun _ fs => fs) body (some 8) (some 7) 11)),
   ("after the figure 11 of no rows", m.nextFirst body (some 11) none, 26),
   ("the paragraph 2 stores 5 rows: after the figure 1", m.nextFirst (store 2 5) (some 1) none, 17),
   ("the paragraph 2 stores 5 rows: the run's after", (m.run 1 call).after (store 2 5), 17),
   ("the paragraph 2 stores 5 rows: the figure 5 moves", m.firstOf (store 2 5) 5, 19),
   ("contrast: dropping only the wrapped figure keeps its continued line", 10 + (textOf (m.flow body)).length -
     (textOf (List.drop 1 ((m.flow body).dropWhile (fun e : Option Nat × Flow => !isWrappedAt 11 e.2)))).length, 13),
   ("contrast: the rest of the item not dropped after it", 10 + (textOf (m.flow body)).length -
     (textOf (m.afterPrior body (some 8))).length, 23)]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the first ids of the flow differ: {repr bad}")

-- the units 2, 3, 6 and 9 beside a figure give no flows of their own
example : (m.counts body) = [1, 3, 0, 0, 2, 4, 0, 1, 2, 0, 2, 1, 1] := by decide
-- the wrapped figures are the units 1, 5, 8 and 11
example : m.Wr 1 ∧ m.Wr 5 ∧ m.Wr 8 ∧ m.Wr 11 ∧ ¬ m.Wr 2 := by simp only [FlowModel.Wr]; decide
-- contrast: the classes read the domain of `shape`; an empty table counts the paragraphs beside as lines
example : (model (fun _ => none)).counts body ≠ m.counts body := by decide
