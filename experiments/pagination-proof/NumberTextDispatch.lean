import NumberTextOrder
namespace NumberTextDispatch
open PhysicalPagination NumberTextOrder
set_option autoImplicit false

/-- `Data.List.unsnoc`: the elements before the last and the last. -/
def unsnoc {α : Type} : List α → Option (List α × α)
  | [] => none
  | x :: xs =>
    match unsnoc xs with
    | none => some ([], x)
    | some (earlier, last) => some (x :: earlier, last)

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

private theorem unsnoc_snoc {α : Type} : ∀ (l : List α) (x : α), unsnoc (l ++ [x]) = some (l, x)
  | [], _ => rfl
  | y :: ys, x => by simp [unsnoc, unsnoc_snoc ys x]

private theorem body_append (left right : List Flow) :
    bodyLines (left ++ right) = bodyLines left ++ bodyLines right := by
  induction left with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, bodyLines, ih, List.append_assoc]

/-- The inputs of one `numberText` call that decide the shape of `flow'`.
    `start` is `fst (paraStartAndKeep u)` and `keepNext` its second, both
    `Nothing`/`0` for a unit that is not a paragraph. -/
structure Call where
  stanza : Option Nat
  form : TextForm
  kp : Keep
  box : Option (Nat × Int × Int)
  firstOfBlock : Bool
  lastOfBlock : Bool
  start : Option BreakKind
  keepNext : Nat
  span : Nat
  rows : List Line

/-- `before`: the start of the paragraph before its first part. -/
def before (c : Call) : List Flow :=
  if c.firstOfBlock then c.start.toList.map Flow.start else []

/-- `after`: the keep-with-next after the last part of a paragraph. -/
def after (c : Call) : List Flow :=
  if c.lastOfBlock ∧ 0 < c.keepNext then [.keepNext c.keepNext c.span] else []

/-- `flow'` of `numberText`, with the `unsnoc` classification and the
    guard `i > 0` of the two branches that join an earlier stanza. -/
def step (c : Call) (flow : List Flow) : List Flow :=
  match c.stanza with
  | none => flow ++ before c ++ wrap c.box (ordinary c.form c.rows) ++ after c
  | some i =>
    if 0 < i then
      match unsnoc flow with
      | some (earlier, .stanza k vs) => earlier ++ [.stanza k (vs ++ [c.rows])] ++ after c
      | some (earlier, .boxed b kb ka [.stanza k vs]) =>
          earlier ++ [.boxed b kb ka [.stanza k (vs ++ [c.rows])]] ++ after c
      | _ => flow ++ before c ++ wrap c.box [.stanza c.kp [c.rows]] ++ after c
    else flow ++ before c ++ wrap c.box [.stanza c.kp [c.rows]] ++ after c

private theorem before_lines (c : Call) : bodyLines (before c) = [] := by
  unfold before
  cases c.firstOfBlock <;> cases c.start <;> simp [bodyLines, flowLines]

private theorem after_lines (c : Call) : bodyLines (after c) = [] := by
  unfold after
  split <;> simp [bodyLines, flowLines]

/-- Whichever branch `unsnoc` and the guard select, one call appends
    exactly its numbered rows after every earlier row. -/
theorem root_adr0352_i5_dispatch (c : Call) (flow : List Flow) :
    bodyLines (step c flow) = bodyLines flow ++ c.rows := by
  have fresh : ∀ fs : List Flow, bodyLines fs = c.rows →
      bodyLines (flow ++ before c ++ fs ++ after c) = bodyLines flow ++ c.rows := by
    intro fs h
    simp only [body_append, before_lines, after_lines, h, List.append_nil]
  have stanza := fresh (wrap c.box [.stanza c.kp [c.rows]]) (by
    have := root_adr0352_i5_new_stanza [] c.kp c.box c.rows
    simpa [bodyLines] using this)
  unfold step
  cases _hs : c.stanza with
  | none =>
    simp only
    exact fresh _ (by
      have := root_adr0352_i5_ordinary [] c.form c.box c.rows
      simpa [bodyLines] using this)
  | some i =>
    simp only
    split
    · split
      · rename_i earlier k vs hu
        rw [unsnoc_some flow earlier _ hu, body_append, after_lines, List.append_nil]
        exact root_adr0352_i5_append_stanza earlier k vs c.rows
      · rename_i earlier b kb ka k vs hu
        rw [unsnoc_some flow earlier _ hu, body_append, after_lines, List.append_nil]
        exact root_adr0352_i5_append_boxed_stanza earlier k b kb ka vs c.rows
      · exact stanza
    · exact stanza

/-- The flows `numberOther` appends between units of text without lines:
    `FSpace`, `FBreak`, the `FSection` of a section and the four controls. -/
inductive Control where
  | space (n : Int)
  | brk (k : BreakKind)
  | section (k : BreakKind)
  | noBreak
  | noBreakLines (n : Nat)
  | needLines (n : Nat)
  | adjustLines (n : Int)

def Control.flow : Control → Flow
  | .space n => .space n
  | .brk k => .brk k
  | .section k => .start k
  | .noBreak => .noBreak
  | .noBreakLines n => .noBreakLines n
  | .needLines n => .needLines n
  | .adjustLines n => .adjustLines n

inductive Event where
  | text (c : Call)
  | control (c : Control)

def Event.apply : Event → List Flow → List Flow
  | .text c, flow => step c flow
  | .control c, flow => flow ++ [c.flow]

def Event.rows : Event → List Line
  | .text c => c.rows
  | .control _ => []

/-- The flow after the events one after the other from `init`. -/
def run (events : List Event) (init : List Flow) : List Flow :=
  events.foldl (fun flow e => e.apply flow) init

/-- Any sequence of calls and line-free controls yields the earlier rows,
    then the numbered rows of each call in the order of the calls. -/
theorem root_adr0352_i5_run (events : List Event) (init : List Flow) :
    bodyLines (run events init) = bodyLines init ++ (events.map Event.rows).join := by
  induction events generalizing init with
  | nil => simp [run]
  | cons e es ih =>
    have h : run (e :: es) init = run es (e.apply init) := rfl
    rw [h, ih]
    cases e with
    | text c => simp [Event.apply, Event.rows, root_adr0352_i5_dispatch, List.append_assoc]
    | control k =>
      cases k <;>
        simp [Event.apply, Event.rows, Control.flow, body_append, bodyLines, flowLines]

/-- A stanza call without a keep marker after it leaves a stanza, boxed
    alone or not, at the end of the flow; the next verse with `i > 0`
    therefore joins it instead of starting a new stanza. -/
theorem root_adr0352_i5_stanza_tail (c : Call) (flow : List Flow) (i : Nat)
    (hs : c.stanza = some i) (ha : after c = []) :
    ∃ earlier k vs, unsnoc (step c flow) = some (earlier, .stanza k vs) ∨
      ∃ b kb ka, unsnoc (step c flow) = some (earlier, .boxed b kb ka [.stanza k vs]) := by
  unfold step
  rw [hs]
  simp only
  have fresh : ∃ earlier k vs,
      unsnoc (flow ++ before c ++ wrap c.box [.stanza c.kp [c.rows]] ++ after c) =
        some (earlier, .stanza k vs) ∨
      ∃ b kb ka, unsnoc (flow ++ before c ++ wrap c.box [.stanza c.kp [c.rows]] ++ after c) =
        some (earlier, .boxed b kb ka [.stanza k vs]) := by
    rw [ha, List.append_nil]
    cases hb : c.box with
    | none =>
      exact ⟨_, _, _, Or.inl (by simp only [wrap, ← List.append_assoc]; exact unsnoc_snoc _ _)⟩
    | some args =>
      obtain ⟨b, kb, ka⟩ := args
      exact ⟨_, _, _, Or.inr ⟨b, kb, ka, by
        simp only [wrap, ← List.append_assoc]; exact unsnoc_snoc _ _⟩⟩
  split
  · split
    · rw [ha, List.append_nil]
      exact ⟨_, _, _, Or.inl (unsnoc_snoc _ _)⟩
    · rw [ha, List.append_nil]
      exact ⟨_, _, _, Or.inr ⟨_, _, _, unsnoc_snoc _ _⟩⟩
    · exact fresh
  · exact fresh

end NumberTextDispatch
