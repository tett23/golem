import NumberOtherEvents
namespace NumberTable
open PhysicalPagination NumberOtherEvents
set_option autoImplicit false

/-- The rows of a table, each numbered on from the last line of the row
    before it (`starts = scanl (+) rowsStart heights`). -/
def numberRows (next : Nat) : List (List (List Note × Int)) → List (List Line)
  | [] => []
  | row :: rest => number next row :: numberRows (next + row.length) rest

def total : List (List (List Note × Int)) → Nat
  | [] => 0
  | row :: rest => row.length + total rest

/-- The grid lines of a table that `numberTable` sets: the header row,
    the rows, the caption (its notes on its first line), and the side of
    the caption. -/
structure Table where
  header : List (List Note × Int)
  rows : List (List (List Note × Int))
  caption : List (List Note × Int)
  below : Bool

/-- The first ID of the header row: after the caption above, else the counter. -/
def rowsStart (t : Table) (next : Nat) : Nat := if t.below then next else next + t.caption.length

/-- The first ID of the caption: after the rows below, else the counter. -/
def captionStart (t : Table) (next : Nat) : Nat :=
  if t.below then next + t.header.length + total t.rows else next

/-- `spaceBefore`: no grid line after a heading, a ruled heading, or the
    space after a table; one otherwise. -/
def spaceBefore (pitch : Int) (flow : List Flow) : Int :=
  match flow.reverse with
  | .heading _ _ _ :: _ => 0
  | .ruled r :: _ => if r.heading.isSome then 0 else pitch
  | .space _ :: .table _ _ _ _ _ _ :: _ => 0
  | _ => pitch

/-- `numberTable` of a table that fits: the counter and the flow after it. -/
def apply (pitch : Int) (t : Table) (s : State) : State :=
  ⟨s.next + t.caption.length + (t.header.length + total t.rows),
    s.flow ++ [.table (rowsStart t s.next) (spaceBefore pitch s.flow)
        (number (rowsStart t s.next) t.header)
        (numberRows (rowsStart t s.next + t.header.length) t.rows)
        (number (captionStart t s.next) t.caption) t.below,
      .space pitch]⟩

private theorem number_ids (next : Nat) (payload : List (List Note × Int)) :
    lineIds (number next payload) = ids next payload.length := by
  induction payload generalizing next with
  | nil => rfl
  | cons p ps ih => cases p; simp [number, lineIds, ids] at *; exact ih (next + 1)

private theorem lineIds_append (xs ys : List Line) : lineIds (xs ++ ys) = lineIds xs ++ lineIds ys := by
  simp [lineIds]

private theorem rows_ids (next : Nat) (rows : List (List (List Note × Int))) :
    lineIds (numberRows next rows).join = ids next (total rows) := by
  induction rows generalizing next with
  | nil => rfl
  | cons row rest ih =>
    simp only [numberRows, List.join, total]
    rw [lineIds_append, number_ids, ih, ids_append]

private theorem source_append (left right : List Flow) :
    sourceText (left ++ right) = sourceText left ++ sourceText right := by
  induction left with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, sourceText, ih, List.append_assoc]

/-- A table adds to the placed text exactly the IDs from the counter to the
    new counter, one after the other, whether its caption is above or below. -/
theorem root_adr0352_i5_table_text (pitch : Int) (t : Table) (s : State) :
    sourceText (apply pitch t s).flow =
      sourceText s.flow ++ ids s.next ((apply pitch t s).next - s.next) := by
  simp only [apply, source_append]
  congr 1
  simp only [sourceText, flowText, tableText, List.append_nil, number_ids, rows_ids]
  cases hb : t.below
  · simp only [rowsStart, captionStart, hb, if_false, ite_false]
    rw [ids_append, show s.next + t.caption.length + t.header.length =
      s.next + (t.caption.length + t.header.length) by omega, ids_append]
    congr 1; omega
  · simp only [rowsStart, captionStart, hb, if_true, ite_true]
    rw [ids_append, show s.next + t.header.length + total t.rows =
      s.next + (t.header.length + total t.rows) by omega, ids_append]
    congr 1; omega

/-- The counter advances by the caption and all the grid lines of the rows. -/
theorem root_adr0352_i5_table_next (pitch : Int) (t : Table) (s : State) :
    (apply pitch t s).next = s.next + t.caption.length + (t.header.length + total t.rows) := rfl

/-- The payloads of the grid lines stay in order: IDs aside, each part of
    the table carries the given notes and overhangs. -/
theorem root_adr0352_i5_table_payload (next : Nat) (payload : List (List Note × Int)) :
    (number next payload).map (fun l => (l.notes, l.overhang)) = payload := by
  induction payload generalizing next with
  | nil => rfl
  | cons p ps ih => cases p; simp [number, ih]

/-- A table straight after a table takes no grid line of space before it. -/
theorem root_adr0352_i5_table_after_table (pitch : Int) (t : Table) (s : State) :
    spaceBefore pitch (apply pitch t s).flow = 0 := by
  simp [apply, spaceBefore, List.reverse_append]

private theorem inc_range (lo a n : Nat) (h : lo ≤ a) : Inc lo (ids a n) := by
  induction n generalizing lo a with
  | zero => trivial
  | succ n ih => exact ⟨h, ih (a + 1) (a + 1) (Nat.le_refl _)⟩

private theorem mem_ids (x a n : Nat) (h : x ∈ ids a n) : a ≤ x ∧ x < a + n := by
  induction n generalizing a with
  | zero => cases h
  | succ n ih =>
    cases h with
    | head => omega
    | tail _ h' => have := ih (a + 1) h'; omega

private theorem mem_append_cases {α : Type} (x : α) (xs ys : List α) (h : x ∈ xs ++ ys) :
    x ∈ xs ∨ x ∈ ys := by
  induction xs with
  | nil => exact Or.inr h
  | cons y rest ih =>
    cases h with
    | head => exact Or.inl (List.Mem.head _)
    | tail _ h' =>
      rcases ih h' with h'' | h''
      · exact Or.inl (List.Mem.tail _ h'')
      · exact Or.inr h''

private theorem inc_append (lo mid : Nat) (xs ys : List Nat)
    (hx : Inc lo xs) (hb : ∀ x ∈ xs, x < mid) (hy : Inc mid ys) (hl : lo ≤ mid) :
    Inc lo (xs ++ ys) := by
  induction xs generalizing lo with
  | nil =>
    cases ys with
    | nil => trivial
    | cons y rest => exact ⟨Nat.le_trans hl hy.1, hy.2⟩
  | cons x rest ih =>
    refine ⟨hx.1, ih (x + 1) hx.2 (fun y hy' => hb y (List.Mem.tail _ hy')) ?_⟩
    exact hb x (List.Mem.head _)

/-- If the placed IDs so far increase and stay below the counter, they
    still do after a table, with its caption above or below. -/
theorem root_adr0352_i5_table_ids (pitch : Int) (t : Table) (s : State)
    (hi : Inc 0 (sourceText s.flow)) (hb : ∀ x ∈ sourceText s.flow, x < s.next) :
    Inc 0 (sourceText (apply pitch t s).flow) ∧
      ∀ x ∈ sourceText (apply pitch t s).flow, x < (apply pitch t s).next := by
  have hn : s.next ≤ (apply pitch t s).next := by simp only [apply]; omega
  rw [root_adr0352_i5_table_text]
  refine ⟨inc_append 0 s.next _ _ hi hb (inc_range _ _ _ (Nat.le_refl _)) (Nat.zero_le _), ?_⟩
  intro x hx
  rcases mem_append_cases x _ _ hx with hx | hx
  · exact Nat.lt_of_lt_of_le (hb x hx) hn
  · have := mem_ids x _ _ hx; omega

end NumberTable
