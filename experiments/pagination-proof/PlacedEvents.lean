import NumberTable
namespace PlacedEvents
open PhysicalPagination NumberTextOrder NumberTextDispatch NumberOtherEvents NumberTable
set_option autoImplicit false

/-! The numbered units of `numberUnit` (`numberOther` and `numberTable`)
    under one projection: `sourceText`, the IDs in the order they are placed. -/

/-- A unit of `numberUnit`: a branch of `numberOther`, or a table that fits. -/
inductive Event where
  | other (e : NumberOtherEvents.Event)
  | table (pitch : Int) (t : Table)

def Event.apply : Event → State → State
  | .other e, s => e.apply s
  | .table pitch t, s => NumberTable.apply pitch t s

def run (events : List Event) (s : State) : State :=
  events.foldl (fun st e => e.apply st) s

/-- Whether a text call places only the first ID of its lines: a heading,
    the title of the notes, or a heading with rules. -/
def headed (c : Call) : Bool :=
  match c.stanza, c.form with
  | none, .heading _ _ | none, .notesTitle _ | none, .ruledHeading _ _ _ => true
  | _, _ => false

/-- The IDs a text call adds to `sourceText`. -/
def textIds (c : Call) (rows : List Line) : List Nat :=
  if headed c then headText rows else lineIds rows

/-- The IDs an event adds to `sourceText`, numbered from `next`. -/
def Event.placed : Event → Nat → List Nat
  | .other (.text c payload), next => textIds c (number next payload)
  | .other (.code _ _ _ _ notes count), next => lineIds (number next (codePayload notes count))
  | .other (.lineFree f _), _ => flowText f
  | .other _, _ => []
  | .table pitch t, next => ids next ((NumberTable.apply pitch t ⟨next, []⟩).next - next)

/-- A heading places the ID of its first line, and none without a line
    (`headText`); the sequence theorems keep asking for a line. A flow
    without lines added by `numberOther` places no ID either. -/
def Event.WellFormed : Event → Prop
  | .other (.text c payload) => headed c = true → payload ≠ []
  | .other (.lineFree f _) => flowText f = []
  | _ => True

private theorem source_append (left right : List Flow) :
    sourceText (left ++ right) = sourceText left ++ sourceText right := by
  induction left with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, sourceText, ih, List.append_assoc]

private theorem unsnoc_some {α : Type} (l earlier : List α) (last : α)
    (h : unsnoc l = some (earlier, last)) : l = earlier ++ [last] := by
  induction l generalizing earlier last with
  | nil => simp [unsnoc] at h
  | cons x xs ih =>
    unfold unsnoc at h
    split at h
    · rename_i hn
      cases xs with
      | nil => simp at h; simp [← h.1, ← h.2]
      | cons y ys =>
        unfold unsnoc at hn
        split at hn <;> simp at hn
    · rename_i e y hy
      simp at h
      rw [ih e y hy, ← h.1, ← h.2]
      rfl

private theorem lineIds_append (xs ys : List Line) : lineIds (xs ++ ys) = lineIds xs ++ lineIds ys := by
  simp [lineIds]

private theorem join_append (left right : List (List Line)) :
    (left ++ right).join = left.join ++ right.join := by
  induction left with
  | nil => rfl
  | cons rows rest ih => simp [List.join, ih, List.append_assoc]

private theorem before_source (c : Call) : sourceText (before c) = [] := by
  unfold before
  cases c.firstOfBlock <;> cases c.start <;> simp [sourceText, flowText]

private theorem after_source (c : Call) : sourceText (after c) = [] := by
  unfold after
  split <;> simp [sourceText, flowText]

private theorem wrap_source (box : Option (Nat × Int × Int)) (flows : List Flow) :
    sourceText (wrap box flows) = sourceText flows := by
  cases box with
  | none => rfl
  | some args => obtain ⟨i, b, a⟩ := args; simp [wrap, sourceText, flowText]

private theorem ordinary_source (form : TextForm) (rows : List Line) :
    sourceText (ordinary form rows) =
      (match form with
       | .heading _ _ | .notesTitle _ | .ruledHeading _ _ _ => headText rows
       | _ => lineIds rows) := by
  cases form <;> simp [ordinary, sourceText, flowText, ruledText]

/-- Whichever branch `numberText` takes, it adds to `sourceText` the IDs of
    its rows, or the first one of a heading. -/
theorem root_adr0352_i5_placed_text (c : Call) (flow : List Flow) :
    sourceText (step c flow) = sourceText flow ++ textIds c c.rows := by
  have fresh : ∀ fs : List Flow, sourceText fs = textIds c c.rows →
      sourceText (flow ++ before c ++ fs ++ after c) = sourceText flow ++ textIds c c.rows := by
    intro fs h
    simp only [source_append, before_source, after_source, h, List.append_nil]
  unfold step
  cases hs : c.stanza with
  | none =>
    simp only
    apply fresh
    rw [wrap_source, ordinary_source]
    cases hf : c.form <;> simp [textIds, headed, hs, hf]
  | some i =>
    simp only
    have stanzaIds : textIds c c.rows = lineIds c.rows := by simp [textIds, headed, hs]
    have newStanza := fresh (wrap c.box [.stanza c.kp [c.rows]]) (by
      rw [wrap_source, stanzaIds]; simp [sourceText, flowText])
    split
    · split
      · rename_i earlier k vs hu
        rw [unsnoc_some flow earlier _ hu, source_append, after_source, List.append_nil, stanzaIds,
          source_append, source_append]
        simp [sourceText, flowText, join_append, lineIds_append, List.append_assoc]
      · rename_i earlier b kb ka k vs hu
        rw [unsnoc_some flow earlier _ hu, source_append, after_source, List.append_nil, stanzaIds,
          source_append, source_append]
        simp [sourceText, flowText, join_append, lineIds_append, List.append_assoc]
      · exact newStanza
    · exact newStanza

/-- Every event adds its placed IDs after the earlier ones. -/
theorem root_adr0352_i5_placed_event (e : Event) (s : State) :
    sourceText (e.apply s).flow = sourceText s.flow ++ e.placed s.next := by
  cases e with
  | table pitch t =>
    show sourceText (NumberTable.apply pitch t s).flow = _
    rw [root_adr0352_i5_table_text]
    rfl
  | other e =>
    cases e with
    | text c payload => exact root_adr0352_i5_placed_text _ _
    | skip => simp [Event.apply, NumberOtherEvents.Event.apply, Event.placed]
    | code => simp [Event.apply, NumberOtherEvents.Event.apply, Event.placed, source_append, sourceText, flowText]
    | figure => simp [Event.apply, NumberOtherEvents.Event.apply, Event.placed, source_append, sourceText, flowText]
    | pageFigure => simp [Event.apply, NumberOtherEvents.Event.apply, Event.placed, source_append, sourceText, flowText]
    | lineFree f h =>
      simp only [Event.apply, NumberOtherEvents.Event.apply, Event.placed, source_append]
      simp [sourceText]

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

private theorem number_inc (next : Nat) (payload : List (List Note × Int)) :
    Inc next (lineIds (number next payload)) ∧
      ∀ x ∈ lineIds (number next payload), x < next + payload.length := by
  induction payload generalizing next with
  | nil => exact ⟨trivial, by simp [number, lineIds]⟩
  | cons p ps ih =>
    obtain ⟨notes, over⟩ := p
    have ⟨hi, hb⟩ := ih (next + 1)
    refine ⟨⟨Nat.le_refl next, hi⟩, ?_⟩
    intro x hx
    simp only [number, lineIds, List.map, List.length_cons] at hx ⊢
    cases hx with
    | head => omega
    | tail _ hx' => have := hb x hx'; omega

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

private theorem code_length (notes : List Note) (count : Nat) :
    (codePayload notes count).length = count := by
  cases count <;> simp [codePayload]

/-- The placed IDs of one well-formed event increase from the counter and
    stay below the counter after it. -/
theorem root_adr0352_i5_placed_fresh (e : Event) (s : State) (hw : e.WellFormed) :
    Inc s.next (e.placed s.next) ∧ ∀ x ∈ e.placed s.next, x < (e.apply s).next := by
  cases e with
  | table pitch t =>
    have ⟨hi, hb⟩ := ids_inc s.next s.next ((NumberTable.apply pitch t ⟨s.next, []⟩).next - s.next) (Nat.le_refl _)
    refine ⟨hi, fun x hx => ?_⟩
    have := hb x hx
    simp only [Event.apply, NumberTable.apply] at this ⊢
    omega
  | other e =>
    cases e with
    | text c payload =>
      have ⟨hi, hb⟩ := number_inc s.next payload
      simp only [Event.placed, Event.apply, NumberOtherEvents.Event.apply, textIds]
      cases hh : headed c
      · exact ⟨hi, hb⟩
      · have hp : payload ≠ [] := hw hh
        cases payload with
        | nil => exact absurd rfl hp
        | cons p ps =>
          obtain ⟨notes, over⟩ := p
          refine ⟨⟨Nat.le_refl _, trivial⟩, ?_⟩
          intro x hx
          simp only [number, headText, lineIds, List.take, List.map] at hx
          simp only [List.length_cons]
          cases hx with
          | head => omega
          | tail _ hx' => cases hx'
    | code spans caption first continued notes count =>
      have ⟨hi, hb⟩ := number_inc s.next (codePayload notes count)
      rw [code_length] at hb
      exact ⟨hi, hb⟩
    | skip => exact ⟨trivial, fun x hx => by cases hx⟩
    | figure => exact ⟨trivial, fun x hx => by cases hx⟩
    | pageFigure => exact ⟨trivial, fun x hx => by cases hx⟩
    | lineFree f h =>
      have hf : flowText f = [] := hw
      simp only [Event.placed, hf]
      exact ⟨trivial, fun x hx => by cases hx⟩

private theorem next_mono (e : Event) (s : State) : s.next ≤ (e.apply s).next := by
  cases e with
  | table pitch t => simp only [Event.apply, NumberTable.apply]; omega
  | other e => cases e <;> simp only [Event.apply, NumberOtherEvents.Event.apply] <;> omega

/-- Over any sequence of well-formed tables and `numberOther` branches, the
    placed IDs stay strictly increasing and below the counter: no two
    placed lines share an ID, and the placed order is the ID order. -/
theorem root_adr0352_i5_placed_run (events : List Event) (s : State)
    (hw : ∀ e ∈ events, e.WellFormed)
    (hi : Inc 0 (sourceText s.flow)) (hb : ∀ x ∈ sourceText s.flow, x < s.next) :
    Inc 0 (sourceText (run events s).flow) ∧
      ∀ x ∈ sourceText (run events s).flow, x < (run events s).next := by
  induction events generalizing s with
  | nil => exact ⟨hi, hb⟩
  | cons e es ih =>
    show Inc 0 (sourceText (run es (e.apply s)).flow) ∧ _
    apply ih (e.apply s) (fun x hx => hw x (List.Mem.tail _ hx))
    · rw [root_adr0352_i5_placed_event]
      exact inc_append 0 s.next _ _ hi hb (root_adr0352_i5_placed_fresh e s (hw e (List.Mem.head _))).1
        (Nat.zero_le _)
    · intro x hx
      rw [root_adr0352_i5_placed_event] at hx
      rcases mem_append_cases x _ _ hx with hx | hx
      · exact Nat.lt_of_lt_of_le (hb x hx) (next_mono e s)
      · exact (root_adr0352_i5_placed_fresh e s (hw e (List.Mem.head _))).2 x hx

/-- Without a line, a heading places no ID, as `flowSlotIds` (`take 1`), and
    keeps the order. -/
theorem root_adr0352_i5_placed_empty_heading :
    sourceText (step
      { stanza := none, form := .heading true 0, kp := defaultKeep, box := none,
        firstOfBlock := false, lastOfBlock := false, start := none, keepNext := 0, span := 0,
        rows := [] } [.paragraph defaultKeep [⟨3, [], 0⟩]]) = [3] := by
  simp [step, sourceText, flowText, ordinary, wrap, before, after, lineIds, headText]

end PlacedEvents
