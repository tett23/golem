import PlacedEvents
namespace WrappedNumbering
open PhysicalPagination NumberOtherEvents NumberTable PlacedEvents
set_option autoImplicit false

/-- The lines of the paragraphs beside a wrapped figure, each paragraph
    numbered on from the last line of the one before (`go` of `numberFigure`). -/
def numberParas : Nat → List (List (List Note × Int)) → List Line
  | _, [] => []
  | next, p :: ps => number next p ++ numberParas (next + p.length) ps

/-- A figure with the paragraphs beside it (`numberFigure` with an
    exclusion and no error): the paragraphs and the payload of each line,
    the number of lines set beside it (`narrowCount`, any number), and the
    keep of the last paragraph. -/
structure Wrapped where
  extent : Int
  paras : List (List (List Note × Int))
  cut : Nat
  keep : Keep

/-- The counter and the flow after the figure: the figure takes the counter,
    its paragraphs the IDs after it; the lines up to the cut go beside it in
    `FWrapped`, the rest after it in `FContinued` when there are any. -/
def apply (w : Wrapped) (s : State) : State :=
  ⟨s.next + 1 + total w.paras,
    s.flow ++ [.wrapped s.next w.extent ((numberParas (s.next + 1) w.paras).take w.cut)] ++
      (if ((numberParas (s.next + 1) w.paras).drop w.cut).isEmpty then []
       else [.continued w.keep ((numberParas (s.next + 1) w.paras).drop w.cut)])⟩

private theorem source_append (left right : List Flow) :
    sourceText (left ++ right) = sourceText left ++ sourceText right := by
  induction left with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, sourceText, ih, List.append_assoc]

private theorem body_append (left right : List Flow) :
    bodyLines (left ++ right) = bodyLines left ++ bodyLines right := by
  induction left with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, bodyLines, ih, List.append_assoc]

private theorem number_ids (next : Nat) (payload : List (List Note × Int)) :
    lineIds (number next payload) = ids next payload.length := by
  induction payload generalizing next with
  | nil => rfl
  | cons p ps ih => cases p; simp [number, lineIds, ids] at *; exact ih (next + 1)

private theorem lineIds_append (xs ys : List Line) : lineIds (xs ++ ys) = lineIds xs ++ lineIds ys := by
  simp [lineIds]

private theorem paras_ids (next : Nat) (paras : List (List (List Note × Int))) :
    lineIds (numberParas next paras) = ids next (total paras) := by
  induction paras generalizing next with
  | nil => rfl
  | cons p ps ih => simp only [numberParas, total]; rw [lineIds_append, number_ids, ih, ids_append]

private theorem take_drop_ids (rows : List Line) (cut : Nat) :
    lineIds (rows.take cut) ++ lineIds (rows.drop cut) = lineIds rows := by
  rw [← lineIds_append, List.take_append_drop]

private theorem split_source (keep : Keep) (rest : List Line) :
    sourceText (if rest.isEmpty then [] else [.continued keep rest]) = lineIds rest := by
  cases rest <;> simp [List.isEmpty, sourceText, flowText, lineIds]

private theorem split_body (keep : Keep) (rest : List Line) :
    bodyLines (if rest.isEmpty then [] else [.continued keep rest]) = rest := by
  cases rest <;> simp [List.isEmpty, bodyLines, flowLines]

/-- Wherever the lines beside the figure end, the figure and its paragraphs
    add to `sourceText` exactly the IDs from the counter to the new counter:
    the figure first, then every line of its paragraphs in order. -/
theorem root_adr0352_i5_wrapped_text (w : Wrapped) (s : State) :
    sourceText (apply w s).flow = sourceText s.flow ++ ids s.next ((apply w s).next - s.next) := by
  simp only [apply, source_append, List.append_assoc]
  congr 1
  rw [split_source]
  simp only [sourceText, flowText, List.append_nil, List.cons_append]
  rw [take_drop_ids, paras_ids, show s.next + 1 + total w.paras - s.next = total w.paras + 1 by omega]
  rfl

/-- No line of the paragraphs is lost or moved by the cut: the lines beside
    the figure and those continued after it are all the numbered lines. -/
theorem root_adr0352_i5_wrapped_lines (w : Wrapped) (s : State) :
    bodyLines (apply w s).flow = bodyLines s.flow ++ numberParas (s.next + 1) w.paras := by
  simp only [apply, body_append, List.append_assoc]
  congr 1
  rw [split_body]
  simp only [bodyLines, flowLines, List.append_nil, List.take_append_drop]

/-- IDs aside, the lines carry the notes and overhangs of the paragraphs in order. -/
theorem root_adr0352_i5_wrapped_payload (next : Nat) (paras : List (List (List Note × Int))) :
    (numberParas next paras).map (fun l => (l.notes, l.overhang)) = paras.join := by
  induction paras generalizing next with
  | nil => rfl
  | cons p ps ih =>
    simp only [numberParas, List.map_append, List.join, ih, root_adr0352_i5_table_payload]

/-- The units of `numberUnit` so far, with a wrapped figure among them. -/
inductive Event where
  | placed (e : PlacedEvents.Event)
  | wrapped (w : Wrapped)

def Event.apply : Event → State → State
  | .placed e, s => e.apply s
  | .wrapped w, s => WrappedNumbering.apply w s

def Event.WellFormed : Event → Prop
  | .placed e => e.WellFormed
  | .wrapped _ => True

def run (events : List Event) (s : State) : State :=
  events.foldl (fun st e => e.apply st) s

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

private theorem ids_inc (lo a n : Nat) (h : lo ≤ a) :
    Inc lo (ids a n) ∧ ∀ x ∈ ids a n, a ≤ x ∧ x < a + n := by
  induction n generalizing lo a with
  | zero => exact ⟨trivial, fun x hx => by cases hx⟩
  | succ n ih =>
    have ⟨hi, hb⟩ := ih (a + 1) (a + 1) (Nat.le_refl _)
    refine ⟨⟨h, hi⟩, ?_⟩
    intro x hx
    cases hx with
    | head => omega
    | tail _ hx' => have := hb x hx'; omega

/-- One event keeps the placed IDs increasing below the counter. -/
private theorem step_inv (e : Event) (s : State) (hw : e.WellFormed)
    (hi : Inc 0 (sourceText s.flow)) (hb : ∀ x ∈ sourceText s.flow, x < s.next) :
    Inc 0 (sourceText (e.apply s).flow) ∧ ∀ x ∈ sourceText (e.apply s).flow, x < (e.apply s).next := by
  cases e with
  | placed e =>
    have h := root_adr0352_i5_placed_run [e] s (fun x hx => by cases hx with | head => exact hw | tail _ h => cases h) hi hb
    exact h
  | wrapped w =>
    show Inc 0 (sourceText (apply w s).flow) ∧ ∀ x ∈ sourceText (apply w s).flow, x < (apply w s).next
    have hn : s.next ≤ (apply w s).next := by simp only [apply]; omega
    have ⟨ii, ib⟩ := ids_inc s.next s.next ((apply w s).next - s.next) (Nat.le_refl _)
    rw [root_adr0352_i5_wrapped_text]
    refine ⟨inc_append 0 s.next _ _ hi hb ii (Nat.zero_le _), ?_⟩
    intro x hx
    rcases mem_append_cases x _ _ hx with hx | hx
    · exact Nat.lt_of_lt_of_le (hb x hx) hn
    · have := ib x hx; omega

/-- With wrapped figures among the other units, the placed IDs stay strictly
    increasing and below the counter over any well-formed sequence. -/
theorem root_adr0352_i5_wrapped_run (events : List Event) (s : State)
    (hw : ∀ e ∈ events, e.WellFormed)
    (hi : Inc 0 (sourceText s.flow)) (hb : ∀ x ∈ sourceText s.flow, x < s.next) :
    Inc 0 (sourceText (run events s).flow) ∧
      ∀ x ∈ sourceText (run events s).flow, x < (run events s).next := by
  induction events generalizing s with
  | nil => exact ⟨hi, hb⟩
  | cons e es ih =>
    have ⟨hi', hb'⟩ := step_inv e s (hw e (List.Mem.head _)) hi hb
    exact ih (e.apply s) (fun x hx => hw x (List.Mem.tail _ hx)) hi' hb'

end WrappedNumbering
