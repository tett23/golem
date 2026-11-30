import NumberTextDispatch
namespace NumberOtherEvents
open PhysicalPagination NumberTextOrder NumberTextDispatch
set_option autoImplicit false

/-- The rows of a unit numbered from `next` in order: the notes and the
    overhang of each row are its payload (`numberedLines`, `numberCode`). -/
def number (next : Nat) : List (List Note × Int) → List Line
  | [] => []
  | (notes, over) :: rest => ⟨next, notes, over⟩ :: number (next + 1) rest

/-- The rows of a code block: the notes of the caption on its first row,
    no overhang (`numberCode`). -/
def codePayload (notes : List Note) (count : Nat) : List (List Note × Int) :=
  match count with
  | 0 => []
  | n + 1 => (notes, 0) :: List.replicate n ([], 0)

/-- The branches of `numberOther` for a unit that is not a table and not a
    figure with the lines beside it. -/
inductive Event where
  /-- The units that leave `Numbered` as it is: controls beside a figure,
      paragraphs set beside it, a gap in its side job, `UHeldNeedLines`,
      a figure with no placed value and one that only adds its errors. -/
  | skip
  /-- `numberText`, with the payload of each row the call numbers. -/
  | text (c : Call) (payload : List (List Note × Int))
  | code (spans : List Nat) (caption : Int) (first : Nat) (continued : Bool)
      (notes : List Note) (count : Nat)
  /-- `placed (FFigure ...)`, without the turn. -/
  | figure (extent : Int)
  /-- `placed (FPageFigure ...)`: a turned figure. -/
  | pageFigure
  /-- A flow without lines and without an ID. -/
  | lineFree (f : Flow) (h : flowLines f = [])

structure State where
  next : Nat
  flow : List Flow

def Event.apply : Event → State → State
  | .skip, s => s
  | .text c payload, s =>
      ⟨s.next + payload.length, step {c with rows := number s.next payload} s.flow⟩
  | .code spans caption first continued notes count, s =>
      ⟨s.next + count,
        s.flow ++ [.code caption first continued spans (number s.next (codePayload notes count))]⟩
  | .figure extent, s => ⟨s.next + 1, s.flow ++ [.figure s.next extent]⟩
  | .pageFigure, s => ⟨s.next + 1, s.flow ++ [.pageFigure s.next]⟩
  | .lineFree f _, s => ⟨s.next, s.flow ++ [f]⟩

def run (events : List Event) (s : State) : State :=
  events.foldl (fun st e => e.apply st) s

/-- The rows an event adds, numbered from `next`. -/
def Event.rows : Event → Nat → List Line
  | .text _ payload, next => number next payload
  | .code _ _ _ _ notes count, next => number next (codePayload notes count)
  | _, _ => []

/-- The rows of a sequence of events from `next`, in order. -/
def emitted : List Event → Nat → List Line
  | [], _ => []
  | e :: es, next => e.rows next ++ emitted es (e.apply ⟨next, []⟩).next

/-- Strictly increasing numbers, none below `lo`. -/
def Inc : Nat → List Nat → Prop
  | _, [] => True
  | lo, x :: xs => lo ≤ x ∧ Inc (x + 1) xs

private theorem body_append (left right : List Flow) :
    bodyLines (left ++ right) = bodyLines left ++ bodyLines right := by
  induction left with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, bodyLines, ih, List.append_assoc]

private theorem next_indep (e : Event) (s : State) (flow : List Flow) :
    (e.apply s).next = (e.apply ⟨s.next, flow⟩).next := by
  cases e <;> rfl

private theorem code_length (notes : List Note) (count : Nat) :
    (codePayload notes count).length = count := by
  cases count <;> simp [codePayload]

/-- One event adds its rows after the earlier rows, whichever branch. -/
theorem root_adr0352_i5_other_event (e : Event) (s : State) :
    bodyLines (e.apply s).flow = bodyLines s.flow ++ e.rows s.next := by
  cases e with
  | skip => simp [Event.apply, Event.rows]
  | text c payload => exact root_adr0352_i5_dispatch _ _
  | code => simp [Event.apply, Event.rows, body_append, bodyLines, flowLines]
  | figure => simp [Event.apply, Event.rows, body_append, bodyLines, flowLines]
  | pageFigure => simp [Event.apply, Event.rows, body_append, bodyLines, flowLines]
  | lineFree f h => simp [Event.apply, Event.rows, body_append, bodyLines, h]

/-- Any sequence of these branches yields the earlier rows, then the rows
    of each event in the order of the units, numbered from the counter. -/
theorem root_adr0352_i5_other_run (events : List Event) (s : State) :
    bodyLines (run events s).flow = bodyLines s.flow ++ emitted events s.next := by
  induction events generalizing s with
  | nil => simp [run, emitted]
  | cons e es ih =>
    have h : run (e :: es) s = run es (e.apply s) := rfl
    rw [h, ih, root_adr0352_i5_other_event, emitted, List.append_assoc, next_indep e s []]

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

private theorem inc_mono (a b : Nat) (xs : List Nat) (hab : a ≤ b) (h : Inc b xs) : Inc a xs := by
  cases xs with
  | nil => trivial
  | cons x rest => exact ⟨Nat.le_trans hab h.1, h.2⟩

private theorem inc_append (lo mid : Nat) (xs ys : List Nat)
    (hx : Inc lo xs) (hb : ∀ x ∈ xs, x < mid) (hy : Inc mid ys) (hl : lo ≤ mid) :
    Inc lo (xs ++ ys) := by
  induction xs generalizing lo with
  | nil => exact inc_mono lo mid ys hl hy
  | cons x rest ih =>
    refine ⟨hx.1, ih (x + 1) hx.2 (fun y hy' => hb y (List.mem_cons_of_mem x hy')) ?_⟩
    exact hb x (List.mem_cons_self x rest)

private theorem number_ids (next : Nat) (payload : List (List Note × Int)) :
    Inc next ((number next payload).map Line.id) ∧
      ∀ x ∈ (number next payload).map Line.id, x < next + payload.length := by
  induction payload generalizing next with
  | nil => simp [number, Inc]
  | cons p ps ih =>
    obtain ⟨notes, over⟩ := p
    have ⟨hi, hb⟩ := ih (next + 1)
    refine ⟨⟨Nat.le_refl next, hi⟩, ?_⟩
    intro x hx
    simp only [number, List.map, List.mem_cons] at hx
    simp only [List.length_cons]
    rcases hx with hx | hx
    · rw [hx]; omega
    · have := hb x hx; omega

private theorem event_ids (e : Event) (next : Nat) :
    Inc next ((e.rows next).map Line.id) ∧
      (∀ x ∈ (e.rows next).map Line.id, x < (e.apply ⟨next, []⟩).next) ∧
      next ≤ (e.apply ⟨next, []⟩).next := by
  cases e with
  | text c payload =>
    have := number_ids next payload
    exact ⟨this.1, this.2, Nat.le_add_right _ _⟩
  | code spans caption first continued notes count =>
    have := number_ids next (codePayload notes count)
    rw [code_length] at this
    exact ⟨this.1, this.2, Nat.le_add_right _ _⟩
  | skip => exact ⟨trivial, by simp [Event.rows], Nat.le_refl _⟩
  | figure => exact ⟨trivial, by simp [Event.rows], Nat.le_succ _⟩
  | pageFigure => exact ⟨trivial, by simp [Event.rows], Nat.le_succ _⟩
  | lineFree => exact ⟨trivial, by simp [Event.rows], Nat.le_refl _⟩

private theorem run_next (events : List Event) (s : State) (flow : List Flow) :
    (run events s).next = (run events ⟨s.next, flow⟩).next := by
  induction events generalizing s flow with
  | nil => rfl
  | cons e es ih =>
    show (run es (e.apply s)).next = (run es (e.apply ⟨s.next, flow⟩)).next
    rw [ih (e.apply s) [], ih (e.apply ⟨s.next, flow⟩) [], next_indep e s flow]

private theorem emitted_ids (events : List Event) (next : Nat) :
    Inc next ((emitted events next).map Line.id) ∧
      (∀ x ∈ (emitted events next).map Line.id, x < (run events ⟨next, []⟩).next) ∧
      next ≤ (run events ⟨next, []⟩).next := by
  induction events generalizing next with
  | nil => exact ⟨trivial, by simp [emitted], Nat.le_refl _⟩
  | cons e es ih =>
    have ⟨ei, eb, el⟩ := event_ids e next
    have ⟨ri, rb, rl⟩ := ih (e.apply ⟨next, []⟩).next
    have hr : (run (e :: es) ⟨next, []⟩).next = (run es ⟨(e.apply ⟨next, []⟩).next, []⟩).next := by
      show (run es (e.apply ⟨next, []⟩)).next = _
      exact run_next es _ []
    rw [hr]
    simp only [emitted, List.map_append]
    refine ⟨inc_append next _ _ _ ei eb ri el, ?_, Nat.le_trans el rl⟩
    intro x hx
    rcases mem_append_cases x _ _ hx with hx | hx
    · exact Nat.lt_of_lt_of_le (eb x hx) rl
    · exact rb x hx

/-- If the IDs of the rows so far increase and stay below the counter,
    they still do after any sequence of these branches: no two rows share
    an ID, and the rows keep the order of their IDs. -/
theorem root_adr0352_i5_other_ids (events : List Event) (s : State)
    (hi : Inc 0 ((bodyLines s.flow).map Line.id))
    (hb : ∀ x ∈ (bodyLines s.flow).map Line.id, x < s.next) :
    Inc 0 ((bodyLines (run events s).flow).map Line.id) ∧
      ∀ x ∈ (bodyLines (run events s).flow).map Line.id, x < (run events s).next := by
  have ⟨ei, eb, el⟩ := emitted_ids events s.next
  rw [run_next events s [], root_adr0352_i5_other_run, List.map_append]
  refine ⟨inc_append 0 s.next _ _ hi hb ei (Nat.zero_le _), ?_⟩
  intro x hx
  rcases mem_append_cases x _ _ hx with hx | hx
  · exact Nat.lt_of_lt_of_le (hb x hx) el
  · exact eb x hx

/-- The counter advances by the rows of the text and code units and by one
    for each placed figure. -/
def Event.size : Event → Nat
  | .text _ payload => payload.length
  | .code _ _ _ _ _ count => count
  | .figure _ | .pageFigure => 1
  | .skip | .lineFree _ _ => 0

theorem root_adr0352_i5_other_next (events : List Event) (s : State) :
    (run events s).next = s.next + (events.map Event.size).foldl (· + ·) 0 := by
  induction events generalizing s with
  | nil => rfl
  | cons e es ih =>
    show (run es (e.apply s)).next = _
    rw [ih]
    have he : (e.apply s).next = s.next + e.size := by cases e <;> rfl
    rw [he, List.map_cons, List.foldl_cons, Nat.zero_add]
    have shift : ∀ (l : List Nat) (a : Nat), l.foldl (· + ·) a = a + l.foldl (· + ·) 0 := by
      intro l
      induction l with
      | nil => intro a; rfl
      | cons y ys ihl => intro a; simp only [List.foldl_cons]; rw [ihl (a + y), ihl (0 + y)]; omega
    rw [shift _ e.size, Nat.add_assoc]

end NumberOtherEvents
