/- Root ADR 0352: the equations of the table the loop over the figures takes
   (`hstart`, `hitem`, `houtside`, `hrest`, `hafter`, `h0`), from a copy of
   the flow `numberComposedFlow` numbers.  Each unit gives its flows at its
   first id, and the ids of the flows run on from one unit to the next. -/
import JobsRunsGuard
import ClassifiedPrefix

namespace JobsRunsFlow
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix

/-! ### Lists of flows -/

theorem sourceText_append (a b : List Flow) : sourceText (a ++ b) = sourceText a ++ sourceText b := by
  induction a with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, sourceText, ih, List.append_assoc]

theorem sourceFigs_append (a b : List Flow) : sourceFigs (a ++ b) = sourceFigs a ++ sourceFigs b := by
  induction a with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, sourceFigs, ih, List.append_assoc]

/-- The lines of keyed flows. -/
def textOf (l : List (Option Nat × Flow)) : List Nat := sourceText (l.map Prod.snd)

theorem textOf_append (a b : List (Option Nat × Flow)) : textOf (a ++ b) = textOf a ++ textOf b := by
  simp only [textOf, List.map_append, sourceText_append]

theorem textOf_cons (e : Option Nat × Flow) (l : List (Option Nat × Flow)) :
    textOf (e :: l) = flowText e.2 ++ textOf l := by
  simp only [textOf, List.map_cons, sourceText]

/-! ### The ids a flow takes

`numberComposedFlow` gives each unit as many ids as it takes: a figure that
is not wrapped one (`numberOther`), a heading one for each of its lines,
and a wrapped figure one before the lines beside it.  `flowIds` is the ids
of a flow in its order: those of `flowText`, the figure's id of a figure
not wrapped, and the ids of a heading's lines after the first.  Where a
flow has neither (`flowIds f = flowText f`), the two are the same. -/

mutual
/-- The ids a flow takes, in order. -/
def flowIds : Flow → List Nat
  | .heading _ _ ls => headId ls :: (lineIds ls).drop 1
  | .ruled r => ruledText r
  | .wrapped i _ ls => i :: lineIds ls
  | .table _ _ header rows caption below => tableText header rows caption below
  | .boxed _ _ _ body => sourceIds body
  | .bookPart _ _ body => sourceIds body
  | .paragraph _ ls => lineIds ls
  | .continued _ ls => lineIds ls
  | .defTerm ls => lineIds ls
  | .stanza _ vs => lineIds vs.join
  | .code _ _ _ _ rows => lineIds rows
  | .figure i _ => [i]
  | .pageFigure i => [i]
  | .space _ => []
  | .blank _ => []
  | .brk _ => []
  | .needLines _ => []
  | .adjustLines _ => []
  | .master _ => []
  | .noBreak => []
  | .noBreakLines _ => []
  | .keepNext _ _ => []
  | .start _ => []
  | .switchColumns _ => []
  | .restoreColumns => []
/-- The ids flows take, in order. -/
def sourceIds : List Flow → List Nat
  | [] => []
  | f :: fs => flowIds f ++ sourceIds fs
end

theorem sourceIds_append (a b : List Flow) : sourceIds (a ++ b) = sourceIds a ++ sourceIds b := by
  induction a with
  | nil => rfl
  | cons f fs ih => simp only [List.cons_append, sourceIds, ih, List.append_assoc]

/-- A flow places as many ids as it takes: its lines' and its figures'. -/
def Placed (f : Flow) : Prop := (flowIds f).length = (flowText f).length + (flowFigs f).length

/-- Flows each of which places as many ids as it takes place as many ids as
    they take. -/
theorem sourceIds_placed : ∀ (l : List Flow), (∀ f, f ∈ l → Placed f) → (sourceIds l).length = placedCount l
  | [], _ => rfl
  | f :: fs, h => by
    have ih := sourceIds_placed fs (fun g hg => h g (List.mem_cons_of_mem f hg))
    have hf := h f (List.mem_cons_self f fs)
    simp only [placedCount, Placed] at ih hf ⊢
    simp only [sourceIds, sourceText, sourceFigs, List.length_append]
    omega

/-- Flows each of whose ids are its text have their text as their ids. -/
theorem sourceIds_plain : ∀ (l : List Flow), (∀ f, f ∈ l → flowIds f = flowText f) → sourceIds l = sourceText l
  | [], _ => rfl
  | f :: fs, h => by
    simp only [sourceIds, sourceText]
    rw [h f (List.mem_cons_self f fs), sourceIds_plain fs (fun g hg => h g (List.mem_cons_of_mem f hg))]

/-- The ids of keyed flows. -/
def idsOf (l : List (Option Nat × Flow)) : List Nat := sourceIds (l.map Prod.snd)

theorem idsOf_append (a b : List (Option Nat × Flow)) : idsOf (a ++ b) = idsOf a ++ idsOf b := by
  simp only [idsOf, List.map_append, sourceIds_append]

theorem idsOf_cons (e : Option Nat × Flow) (l : List (Option Nat × Flow)) :
    idsOf (e :: l) = flowIds e.2 ++ idsOf l := by
  simp only [idsOf, List.map_cons, sourceIds]

/-- Keyed flows each of which places as many ids as it takes. -/
theorem idsOf_placed (l : List (Option Nat × Flow)) (h : ∀ e, e ∈ l → Placed e.2) :
    (idsOf l).length = placedCount (l.map Prod.snd) := by
  apply sourceIds_placed
  intro f hf
  obtain ⟨e, he, rfl⟩ := List.mem_map.mp hf
  exact h e he

/-- The figure `ident` wrapped (`isWrapped ident`). -/
def isWrappedAt (ident : Nat) : Flow → Bool
  | .wrapped i _ _ => i == ident
  | _ => false

/-- `FContinued`. -/
def isContinued : Flow → Bool
  | .continued _ _ => true
  | _ => false

/-- What `remainingKeyed` keeps after the wrapped figure `ident`: the flows
    after it, and after the rest of the paragraph it cut short. -/
def afterWrapped (ident : Nat) (l : List (Option Nat × Flow)) : List (Option Nat × Flow) :=
  match l.dropWhile (fun e => !isWrappedAt ident e.2) with
  | [] => []
  | _ :: rest =>
    match rest with
    | [] => []
    | e :: more => if isContinued e.2 then more else e :: more

theorem foldl_add_ge (cs : List Nat) (n : Nat) : n ≤ cs.foldl Nat.add n := by
  rw [foldl_add_ownedRows]; omega

theorem mem_app {β : Type} {x : β} {a b : List β} (h : x ∈ a ++ b) : x ∈ a ∨ x ∈ b := by
  induction a with
  | nil => exact Or.inr h
  | cons y ys ih =>
    rcases List.mem_cons.mp h with h | h
    · exact Or.inl (h ▸ List.mem_cons_self y ys)
    · rcases ih h with h | h
      · exact Or.inl (List.mem_cons_of_mem y h)
      · exact Or.inr h

theorem takeWhile_dropWhile {β : Type} (p : β → Bool) (l : List β) : l.takeWhile p ++ l.dropWhile p = l := by
  induction l with
  | nil => rfl
  | cons x xs ih => by_cases h : p x = true <;> simp [List.takeWhile, List.dropWhile, h, ih]

theorem dropWhile_append_all {β : Type} (p : β → Bool) (a b : List β) (h : ∀ x, x ∈ a → p x = true) :
    (a ++ b).dropWhile p = b.dropWhile p := by
  induction a with
  | nil => rfl
  | cons x xs ih =>
    rw [List.cons_append, List.dropWhile_cons, if_pos (h x (List.mem_cons_self x xs))]
    exact ih (fun y hy => h y (List.mem_cons_of_mem x hy))

theorem takeWhile_append_all {β : Type} (p : β → Bool) (a b : List β) (h : ∀ x, x ∈ a → p x = true) :
    (a ++ b).takeWhile p = a ++ b.takeWhile p := by
  induction a with
  | nil => rfl
  | cons x xs ih =>
    have hx := h x (List.mem_cons_self x xs)
    rw [List.cons_append]
    simp only [List.takeWhile, hx]
    rw [ih (fun y hy => h y (List.mem_cons_of_mem x hy))]; rfl

theorem mem_dropWhile {β : Type} (p : β → Bool) (l : List β) (x : β) (hx : x ∈ l) (hp : p x = false) :
    x ∈ l.dropWhile p := by
  induction l with
  | nil => cases hx
  | cons y ys ih =>
    rw [List.dropWhile_cons]
    by_cases hy : p y = true
    · rw [if_pos hy]
      rcases List.mem_cons.mp hx with h | h
      · subst h; rw [hp] at hy; cases hy
      · exact ih h
    · rw [if_neg hy]; exact hx

/-! ### The numbered flow

`emitFlows` is the fold of `numberComposedFlow` over the units: the unit `i`
gives the flows `emit i n c` at its first id `n` and its contribution `c`,
each under the outermost list item of the unit (`itemOwners`). -/

/-- The flows of the units from `i`, the first at the id `n`. -/
def emitFlows (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) :
    Nat → Nat → List Nat → List (Option Nat × Flow)
  | _, _, [] => []
  | i, n, c :: cs => (emit i n c).map (fun f => (keyOf i, f)) ++ emitFlows emit keyOf (i + 1) (n + c) cs

theorem emitFlows_append (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (a b : List Nat) :
    ∀ i n, emitFlows emit keyOf i n (a ++ b) =
      emitFlows emit keyOf i n a ++ emitFlows emit keyOf (i + a.length) (a.foldl Nat.add n) b := by
  induction a with
  | nil => intro i n; rfl
  | cons c cs ih =>
    intro i n
    rw [List.cons_append, emitFlows, emitFlows, ih, List.append_assoc]
    simp only [List.length_cons, List.foldl_cons]
    rw [show i + 1 + cs.length = i + Nat.succ cs.length by omega]
    rfl

theorem emitFlows_ids (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat)
    (hids : ∀ i n c, sourceIds (emit i n c) = ids n c) :
    ∀ (cs : List Nat) i n, idsOf (emitFlows emit keyOf i n cs) = ids n (ownedRows cs) := by
  intro cs
  induction cs with
  | nil => intro _ _; simp [emitFlows, idsOf, sourceIds, ids, ownedRows]
  | cons c cs ih =>
    intro i n
    have hm : idsOf ((emit i n c).map (fun f => (keyOf i, f))) = ids n c := by
      simp only [idsOf, List.map_map]
      show sourceIds ((emit i n c).map id) = _
      rw [List.map_id, hids]
    rw [emitFlows, idsOf_append, hm, ih, ids_append]
    rfl

/-- A flow of `emitFlows` is a flow of a unit. -/
theorem emitFlows_mem (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) :
    ∀ (cs : List Nat) i n e, e ∈ emitFlows emit keyOf i n cs → ∃ k n' c, e.2 ∈ emit k n' c := by
  intro cs
  induction cs with
  | nil => intro i n e h; cases h
  | cons c cs ih =>
    intro i n e h
    rw [emitFlows] at h
    rcases mem_app h with h | h
    · obtain ⟨f, hf, rfl⟩ := List.mem_map.mp h
      exact ⟨i, n, c, hf⟩
    · exact ih (i + 1) (n + c) e h

/-- The entries of `emitFlows` are those of its units, under their keys. -/
theorem emitFlows_keys (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) :
    ∀ (cs : List Nat) i n e, e ∈ emitFlows emit keyOf i n cs → ∃ k, i ≤ k ∧ k < i + cs.length ∧ e.1 = keyOf k := by
  intro cs
  induction cs with
  | nil => intro i n e h; cases h
  | cons c cs ih =>
    intro i n e h
    rw [emitFlows] at h
    rcases mem_app h with h | h
    · obtain ⟨f, _, hf⟩ := List.mem_map.mp h
      refine ⟨i, Nat.le_refl _, by simp only [List.length_cons]; omega, ?_⟩
      rw [← hf]
    · obtain ⟨k, h1, h2, h3⟩ := ih (i + 1) (n + c) e h
      exact ⟨k, by omega, by simp only [List.length_cons]; omega, h3⟩

/-! ### Prefixes of the counts -/

theorem ownedRows_take_drop (l : List Nat) : ∀ k, ownedRows l = ownedRows (l.take k) + ownedRows (l.drop k) := by
  induction l with
  | nil => intro k; cases k <;> rfl
  | cons x xs ih =>
    intro k
    cases k with
    | zero => simp [ownedRows]
    | succ k => simp only [List.take, List.drop, ownedRows]; rw [ih k]; omega

theorem ownedRows_take_add (l : List Nat) : ∀ a b,
    ownedRows (l.take (a + b)) = ownedRows (l.take a) + ownedRows ((l.drop a).take b) := by
  induction l with
  | nil => intro a b; cases a <;> cases b <;> rfl
  | cons x xs ih =>
    intro a b
    cases a with
    | zero => simp [ownedRows]
    | succ a =>
      rw [show a + 1 + b = (a + b) + 1 by omega]
      show x + ownedRows (xs.take (a + b)) = x + ownedRows (xs.take a) + ownedRows ((xs.drop a).take b)
      rw [ih a b]; omega

theorem drop_of_get? {β : Type} (l : List β) : ∀ p x, l.get? p = some x → l.drop p = x :: l.drop (p + 1) := by
  induction l with
  | nil => intro p x h; cases p <;> cases h
  | cons y ys ih =>
    intro p x h
    cases p with
    | zero => cases h; rfl
    | succ p => exact ih p x h

theorem lt_of_get? {β : Type} (l : List β) : ∀ p x, l.get? p = some x → p < l.length := by
  induction l with
  | nil => intro p x h; cases p <;> cases h
  | cons y ys ih =>
    intro p x h
    cases p with
    | zero => simp
    | succ p => have := ih p x h; simp only [List.length_cons]; omega

theorem drop_cons_of_lt {β : Type} (l : List β) : ∀ k, k < l.length → ∃ c, l.drop k = c :: l.drop (k + 1) := by
  induction l with
  | nil => intro k h; cases h
  | cons y ys ih =>
    intro k h
    cases k with
    | zero => exact ⟨y, rfl⟩
    | succ k => exact ih k (by simp only [List.length_cons] at h; omega)

theorem length_take_of_le {β : Type} (l : List β) : ∀ k, k ≤ l.length → (l.take k).length = k := by
  induction l with
  | nil => intro k h; cases k with
    | zero => rfl
    | succ k => cases h
  | cons y ys ih =>
    intro k h
    cases k with
    | zero => rfl
    | succ k => simp only [List.take, List.length_cons]; rw [ih k (by simp only [List.length_cons] at h; omega)]

section
variable {α : Type} (body : Nat → Option α) (current : Nat → Option Kind) (count : Nat) (size : α → Nat)

theorem unitContributions_length (l : List (Nat × Option Nat)) :
    (unitContributions body current count size l).length = l.length := by
  induction l with
  | nil => rfl
  | cons x xs ih => rcases x with ⟨_, _ | _⟩ <;> simp [unitContributions, ih]

theorem unitContributions_take (l : List (Nat × Option Nat)) : ∀ k,
    unitContributions body current count size (l.take k) = (unitContributions body current count size l).take k := by
  induction l with
  | nil => intro k; cases k <;> rfl
  | cons x xs ih =>
    intro k
    cases k with
    | zero => rfl
    | succ k => rcases x with ⟨_, _ | _⟩ <;> simp [unitContributions, ih]

theorem unitContributions_drop (l : List (Nat × Option Nat)) : ∀ k,
    unitContributions body current count size (l.drop k) = (unitContributions body current count size l).drop k := by
  induction l with
  | nil => intro k; cases k <;> rfl
  | cons x xs ih =>
    intro k
    cases k with
    | zero => rfl
    | succ k => rcases x with ⟨_, _ | _⟩ <;> simp [unitContributions, ih]

end

theorem classifiedParts_take {α : Type} (body : Nat → Option α) (skip : Nat → Bool) (slots : List CountSlot) :
    ∀ i k, classifiedParts body skip i (slots.take k) = (classifiedParts body skip i slots).take k := by
  induction slots with
  | nil => intro i k; cases k <;> rfl
  | cons s ss ih =>
    intro i k
    cases k with
    | zero => rfl
    | succ k => simp only [List.take, classifiedParts, ih]

/-! ### Where a wrapped figure is in the numbered flow -/

theorem mem_ids (n N z : Nat) (h : z ∈ ids n N) : n ≤ z ∧ z < n + N := by
  induction N generalizing n with
  | zero => cases h
  | succ N ih =>
    rcases List.mem_cons.mp h with h | h
    · omega
    · have := ih (n + 1) h; omega

theorem wrappedAt_text (x : Nat) (f : Flow) (h : isWrappedAt x f = true) : ∃ l, flowText f = x :: l := by
  cases f with
  | wrapped i _ ls =>
    simp only [isWrappedAt, beq_iff_eq] at h
    subst h; exact ⟨lineIds ls, by simp [flowText]⟩
  | _ => simp [isWrappedAt] at h

theorem mem_idsOf (L : List (Option Nat × Flow)) (e : Option Nat × Flow) (he : e ∈ L) (z : Nat)
    (hz : z ∈ flowIds e.2) : z ∈ idsOf L := by
  induction L with
  | nil => cases he
  | cons y ys ih =>
    rw [idsOf_cons]
    rcases List.mem_cons.mp he with h | h
    · subst h; exact List.mem_append_of_mem_left _ hz
    · exact List.mem_append_of_mem_right _ (ih h)

theorem wrappedAt_ids (x : Nat) (f : Flow) (h : isWrappedAt x f = true) : ∃ l, flowIds f = x :: l := by
  cases f with
  | wrapped i _ ls =>
    simp only [isWrappedAt, beq_iff_eq] at h
    subst h; exact ⟨lineIds ls, by simp [flowIds]⟩
  | _ => simp [isWrappedAt] at h

/-- In keyed flows taking the ids from `n`, a wrapped figure has an id from
    `n`. -/
theorem wrapped_bound_ids (L : List (Option Nat × Flow)) (n N x : Nat) (ht : idsOf L = ids n N)
    (e : Option Nat × Flow) (he : e ∈ L) (hw : isWrappedAt x e.2 = true) : n ≤ x ∧ x < n + N := by
  obtain ⟨l, hl⟩ := wrappedAt_ids x e.2 hw
  have := mem_idsOf L e he x (by rw [hl]; exact List.mem_cons_self x l)
  rw [ht] at this
  exact mem_ids n N x this

theorem ids_split (n N y : Nat) (A B : List Nat) (h : ids n N = A ++ y :: B) : y = n + A.length := by
  induction A generalizing n N with
  | nil => cases N with
    | zero => cases h
    | succ N => simp only [ids, List.nil_append, List.cons.injEq] at h; simp [h.1]
  | cons a as ih => cases N with
    | zero => cases h
    | succ N =>
      simp only [ids, List.cons_append, List.cons.injEq] at h
      rw [ih (n + 1) N h.2]; simp only [List.length_cons]; omega

section
variable (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat)
  (hids : ∀ i n c, sourceIds (emit i n c) = ids n c)

theorem emitFlows_split (cs : List Nat) (i n k : Nat) (hk : k ≤ cs.length) :
    emitFlows emit keyOf i n cs =
      emitFlows emit keyOf i n (cs.take k) ++ emitFlows emit keyOf (i + k) (n + ownedRows (cs.take k)) (cs.drop k) := by
  conv => lhs; rw [← List.take_append_drop k cs]
  rw [emitFlows_append, length_take_of_le cs k hk, foldl_add_ownedRows]

/-- The flows of the units before the wrapped figure of the unit `i + k`
    are those `takeWhile` keeps before it, and `dropWhile` starts at it. -/
theorem locate (cs : List Nat) (i n k : Nat) (hk : k < cs.length)
    (hw : ∀ c, cs.drop k = c :: cs.drop (k + 1) → ∃ f fs, emit (i + k) (n + ownedRows (cs.take k)) c = f :: fs ∧
      isWrappedAt (n + ownedRows (cs.take k)) f = true) :
    (emitFlows emit keyOf i n cs).takeWhile (fun e => !isWrappedAt (n + ownedRows (cs.take k)) e.2) =
        emitFlows emit keyOf i n (cs.take k) ∧
      (emitFlows emit keyOf i n cs).dropWhile (fun e => !isWrappedAt (n + ownedRows (cs.take k)) e.2) =
        emitFlows emit keyOf (i + k) (n + ownedRows (cs.take k)) (cs.drop k) := by
  rw [emitFlows_split emit keyOf cs i n k (Nat.le_of_lt hk)]
  have none : ∀ e, e ∈ emitFlows emit keyOf i n (cs.take k) →
      (fun e : Option Nat × Flow => !isWrappedAt (n + ownedRows (cs.take k)) e.2) e = true := by
    intro e he
    cases hb : isWrappedAt (n + ownedRows (cs.take k)) e.2 with
    | false => simp [hb]
    | true =>
      have := wrapped_bound_ids _ n _ _ (emitFlows_ids emit keyOf hids _ i n) e he hb
      omega
  rw [takeWhile_append_all _ _ _ none, dropWhile_append_all _ _ _ none]
  obtain ⟨c, hc⟩ := drop_cons_of_lt cs k hk
  obtain ⟨f, fs, hf, hwf⟩ := hw c hc
  rw [hc, emitFlows, hf]
  simp only [List.map_cons, List.cons_append, List.takeWhile, List.dropWhile, hwf, Bool.not_true]
  exact ⟨List.append_nil _, rfl⟩

end

/-! ### The flow of `numberComposedFlow` and the loop's reading of it

`FlowModel` is what the numbering reads: the units' classes (`slots`, as
`ClassifiedPrefix`), the table whose keys classify them (`shape`), the
first id of the flow, each unit's list item, and the flows each unit gives
at a table, a first id and a contribution (`emit`).  `remaining`,
`beforeJob`, `inside`, `outside` and `rest` are `remainingKeyed`, the
`break` of `jobsFrom` and `itemJobs`, the flows of the item before the
figure and before the item, and the rest of the item. -/

structure FlowModel (α : Type) where
  current : Nat → Option Kind
  count : Nat
  size : α → Nat
  shape : Nat → Option α
  skip : Nat → Bool
  slots : List CountSlot
  next : Nat
  keyOf : Nat → Option Nat
  emit : (Nat → Option α) → Nat → Nat → Nat → List Flow

namespace FlowModel
variable {α : Type} (m : FlowModel α)

/-- The parts of the units, as `ClassifiedPrefix` classifies them. -/
def parts : List (Nat × Option Nat) := classifiedParts m.shape m.skip 0 m.slots

/-- Each unit's contribution to the ids at the table `t`. -/
def counts (t : Nat → Option α) : List Nat := unitContributions t m.current m.count m.size m.parts

/-- The keyed flows `numberComposedFlow` gives at the table `t`. -/
def flow (t : Nat → Option α) : List (Option Nat × Flow) := emitFlows (m.emit t) m.keyOf 0 m.next (m.counts t)

/-- The unit `j` is a wrapped figure the numbering counts with its rows. -/
def Wr (j : Nat) : Prop := m.parts.get? j = some (1, some j)

/-- The first id of the unit `j` at the table `t` (`bUnitFirsts`). -/
def firstOf (t : Nat → Option α) (j : Nat) : Nat := m.next + ownedRows ((m.counts t).take j)

/-- golem-typeset's paragraphs beside the figure `job`. -/
def run (job : Nat) (call : Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α) : EngineRun α :=
  { current := m.current, count := m.count, owner := job, size := m.size,
    units := classifiedParts m.shape m.skip 0 (m.slots.take job), next := m.next, call := call }

/-- The flows after the figure `prior`. -/
def afterPrior (t : Nat → Option α) : Option Nat → List (Option Nat × Flow)
  | none => m.flow t
  | some p => afterWrapped (m.firstOf t p) (m.flow t)

/-- `remainingKeyed prior done`. -/
def remaining (t : Nat → Option α) (prior done : Option Nat) : List (Option Nat × Flow) :=
  match done with
  | none => m.afterPrior t prior
  | some key => (m.afterPrior t prior).dropWhile (fun e => e.1 == some key)

/-- The first id of the next unit: the ids after the flows `remainingKeyed`
    leaves are the last of the flow. -/
def nextFirst (t : Nat → Option α) (prior done : Option Nat) : Nat :=
  m.next + (idsOf (m.flow t)).length - (idsOf (m.remaining t prior done)).length

/-- The flows `break` leaves before the figure `job`. -/
def beforeJob (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : List (Option Nat × Flow) :=
  (m.remaining t prior done).takeWhile (fun e => !isWrappedAt (m.firstOf t job) e.2)

/-- The rest of the item `key` after the figure `prior`. -/
def rest (t : Nat → Option α) (key prior : Nat) : List Flow :=
  ((m.remaining t (some prior) none).takeWhile (fun e => e.1 == some key)).map Prod.snd

end FlowModel

/-- The flows of the item `key` at the end of `l` (`inside`). -/
def inside (key : Nat) (l : List (Option Nat × Flow)) : List (Option Nat × Flow) :=
  (l.reverse.takeWhile (fun e => e.1 == some key)).reverse

/-- The flows before them (`outside`). -/
def outside (key : Nat) (l : List (Option Nat × Flow)) : List (Option Nat × Flow) :=
  l.take (l.length - (inside key l).length)

namespace FlowModel
variable {α : Type} (m : FlowModel α)

/-- The flows a run places before its figure: in a list item, those of the
    item; otherwise all of them, retained. -/
def pre (itemOf : Nat → Option Nat) (retain : (Nat → Option α) → List Flow → List Flow)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : List Flow :=
  match itemOf job with
  | some key => (inside key (m.beforeJob t prior done job)).map Prod.snd
  | none => retain t ((m.beforeJob t prior done job).map Prod.snd)

/-- The flows placed before a list item, retained. -/
def before (itemOf : Nat → Option Nat) (retain : (Nat → Option α) → List Flow → List Flow)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : List Flow :=
  match itemOf job with
  | some key => retain t ((outside key (m.beforeJob t prior done job)).map Prod.snd)
  | none => []

/-- What the numbering's units give, as numberComposedFlow numbers them:
    each unit's flows take the ids from its first id, as many as it takes
    (`takes`), and each of them places as many ids as it takes, those of its
    lines and of its figures (`plain`). -/
structure Ok : Prop where
  takes : ∀ t i n c, sourceIds (m.emit t i n c) = ids n c
  plain : ∀ t i n c f, f ∈ m.emit t i n c → Placed f
  head : ∀ t i n c f fs, m.emit t i n c = f :: fs → isContinued f = false
  wrapped : ∀ t i n c, m.Wr i → 0 < c → ∃ x bs, m.emit t i n c = [.wrapped n x bs] ∨
    ∃ k ls, m.emit t i n c = [.wrapped n x bs, .continued k ls]

/-- The flows of the numbering take the ids from the first on. -/
theorem root_adr0352_i5_flow_ids (ok : m.Ok) (t : Nat → Option α) : idsOf (m.flow t) = ids m.next (ownedRows (m.counts t)) :=
  emitFlows_ids _ _ (ok.takes t) _ _ _

/-- Each flow of the numbering places as many ids as it takes. -/
theorem flow_plain (ok : m.Ok) (t : Nat → Option α) : ∀ e, e ∈ m.flow t → Placed e.2 := by
  intro e he
  obtain ⟨k, n, c, hk⟩ := emitFlows_mem _ _ _ _ _ e he
  exact ok.plain t k n c e.2 hk

theorem ownerFirst_run (job : Nat) (call : Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α)
    (t : Nat → Option α) : (m.run job call).ownerFirst t = m.firstOf t job := by
  show (unitContributions t m.current m.count m.size (classifiedParts m.shape m.skip 0 (m.slots.take job))).foldl
    Nat.add m.next = _
  rw [classifiedParts_take, unitContributions_take, foldl_add_ownedRows]; rfl

/-- The contribution of a wrapped figure: itself and the rows of the
    paragraphs it selects. -/
theorem counts_drop (j : Nat) (hj : m.Wr j) (t : Nat → Option α) :
    (m.counts t).drop j = (1 + ownedRows (countsFor (candidateKeys t m.current j m.count) (rowCount m.size t))) ::
      (m.counts t).drop (j + 1) := by
  simp only [counts]
  rw [← unitContributions_drop, ← unitContributions_drop, drop_of_get? _ j _ hj]
  rfl

/-- A wrapped figure contributes at least itself. -/
theorem counts_pos (j : Nat) (hj : m.Wr j) (t : Nat → Option α) :
    ∀ c rest, (m.counts t).drop j = c :: rest → 0 < c := by
  intro c rest h
  rw [m.counts_drop j hj t] at h
  injection h with h; omega

theorem drop_drop_add {β : Type} (l : List β) : ∀ a b, (l.drop a).drop b = l.drop (a + b) := by
  induction l with
  | nil => intro a b; cases a <;> cases b <;> rfl
  | cons x l ih =>
    intro a b
    cases a with
    | zero => rw [Nat.zero_add]; rfl
    | succ a => rw [Nat.succ_add]; exact ih a b

theorem lt_counts (j : Nat) (hj : m.Wr j) (t : Nat → Option α) : j < (m.counts t).length := by
  rw [counts, unitContributions_length]; exact lt_of_get? _ j _ hj

theorem emitFlows_head (ok : m.Ok) (t : Nat → Option α) :
    ∀ (cs : List Nat) i n e more, emitFlows (m.emit t) m.keyOf i n cs = e :: more → isContinued e.2 = false := by
  intro cs
  induction cs with
  | nil => intro i n e more h; cases h
  | cons c cs ih =>
    intro i n e more h
    rw [emitFlows] at h
    cases he : m.emit t i n c with
    | nil => rw [he] at h; exact ih _ _ _ _ h
    | cons f fs =>
      rw [he] at h
      simp only [List.map_cons, List.cons_append, List.cons.injEq] at h
      rw [← h.1]; exact ok.head t i n c f fs he

/-- `break` in the whole flow at the wrapped figure `j`. -/
theorem locate_flow (ok : m.Ok) (t : Nat → Option α) (j : Nat) (hj : m.Wr j) :
    (m.flow t).takeWhile (fun e => !isWrappedAt (m.firstOf t j) e.2) = emitFlows (m.emit t) m.keyOf 0 m.next ((m.counts t).take j) ∧
      (m.flow t).dropWhile (fun e => !isWrappedAt (m.firstOf t j) e.2) =
        emitFlows (m.emit t) m.keyOf j (m.firstOf t j) ((m.counts t).drop j) := by
  have l := locate (m.emit t) m.keyOf (ok.takes t) (m.counts t) 0 m.next j (m.lt_counts j hj t) (by
    intro c hc
    rw [Nat.zero_add]
    obtain ⟨x, bs, h⟩ := ok.wrapped t j _ c hj (m.counts_pos j hj t c _ hc)
    rcases h with h | ⟨k, ls, h⟩ <;> exact ⟨_, _, h, by simp [isWrappedAt]⟩)
  rw [Nat.zero_add] at l
  exact l

/-- After the wrapped figure `j`, `remainingKeyed` leaves the flows of the
    units after it. -/
theorem afterWrapped_flow (ok : m.Ok) (t : Nat → Option α) (j : Nat) (hj : m.Wr j) :
    afterWrapped (m.firstOf t j) (m.flow t) =
      emitFlows (m.emit t) m.keyOf (j + 1) (m.next + ownedRows ((m.counts t).take (j + 1))) ((m.counts t).drop (j + 1)) := by
  have hd := (m.locate_flow ok t j hj).2
  have hc := m.counts_drop j hj t
  have hx : m.next + ownedRows ((m.counts t).take (j + 1)) =
      m.firstOf t j + (1 + ownedRows (countsFor (candidateKeys t m.current j m.count) (rowCount m.size t))) := by
    rw [ownedRows_take_add, hc]; simp only [firstOf, List.take, ownedRows]; omega
  rw [hc, emitFlows] at hd
  unfold afterWrapped
  rw [hd, hx]
  generalize hR : emitFlows (m.emit t) m.keyOf (j + 1) _ ((m.counts t).drop (j + 1)) = R
  obtain ⟨x, bs, h⟩ := ok.wrapped t j (m.firstOf t j) (1 + ownedRows (countsFor (candidateKeys t m.current j m.count)
    (rowCount m.size t))) hj (by omega)
  rcases h with h | ⟨k, ls, h⟩
  · rw [h]
    simp only [List.map_cons, List.map_nil, List.cons_append, List.nil_append]
    cases R with
    | nil => rfl
    | cons e more =>
      have := m.emitFlows_head ok t _ _ _ e more hR
      simp only [this]; rfl
  · rw [h]
    simp only [List.map_cons, List.map_nil, List.cons_append, List.nil_append, isContinued]
    rfl

theorem idsOf_emit_length (ok : m.Ok) (t : Nat → Option α) (cs : List Nat) (i n : Nat) :
    (idsOf (emitFlows (m.emit t) m.keyOf i n cs)).length = ownedRows cs := by
  rw [emitFlows_ids _ _ (ok.takes t), ids_length]

theorem firstOf_succ (j : Nat) (hj : m.Wr j) (t : Nat → Option α) :
    m.next + ownedRows ((m.counts t).take (j + 1)) =
      m.firstOf t j + (1 + ownedRows (countsFor (candidateKeys t m.current j m.count) (rowCount m.size t))) := by
  rw [ownedRows_take_add, m.counts_drop j hj t]; simp only [firstOf, List.take, ownedRows]; omega

/-- `h0`: the loop starts at the first id of the flow. -/
theorem root_adr0352_i5_flow_h0 (t : Nat → Option α) : m.nextFirst t none none = m.next := by
  simp only [nextFirst, remaining, afterPrior]; omega

theorem dropWhile_head {β : Type} (p : β → Bool) (l : List β) (e : β) (more : List β)
    (h : l.dropWhile p = e :: more) : p e = false := by
  induction l with
  | nil => cases h
  | cons y ys ih =>
    rw [List.dropWhile_cons] at h
    by_cases hy : p y = true
    · rw [if_pos hy] at h; exact ih h
    · rw [if_neg hy] at h; injection h with h1 _; subst h1; simpa using hy

theorem mem_of_mem_dropWhile {β : Type} (p : β → Bool) (l : List β) (y : β) (h : y ∈ l.dropWhile p) : y ∈ l := by
  rw [← takeWhile_dropWhile p l]; exact List.mem_append_of_mem_right _ h

theorem dropWhile_nonempty {β : Type} (p : β → Bool) (l : List β) (y : β) (hy : y ∈ l) (hp : p y = false) :
    ∃ e more, l.dropWhile p = e :: more := by
  have := mem_dropWhile p l y hy hp
  cases h : l.dropWhile p with
  | nil => rw [h] at this; cases this
  | cons e more => exact ⟨e, more, rfl⟩

theorem afterWrapped_suffix (x : Nat) (l : List (Option Nat × Flow)) : ∃ P, l = P ++ afterWrapped x l := by
  have hs := takeWhile_dropWhile (fun e : Option Nat × Flow => !isWrappedAt x e.2) l
  unfold afterWrapped
  generalize l.dropWhile (fun e => !isWrappedAt x e.2) = D at hs
  generalize l.takeWhile (fun e => !isWrappedAt x e.2) = T at hs
  subst hs
  match D with
  | [] => exact ⟨T, rfl⟩
  | [h] => exact ⟨T ++ [h], by simp⟩
  | h :: e :: more =>
    by_cases hc : isContinued e.2 = true
    · exact ⟨T ++ [h, e], by simp [hc]⟩
    · exact ⟨T ++ [h], by simp [hc]⟩

theorem remaining_suffix (t : Nat → Option α) (prior done : Option Nat) :
    ∃ P, m.flow t = P ++ m.remaining t prior done := by
  have ha : ∃ P, m.flow t = P ++ m.afterPrior t prior := by
    cases prior with
    | none => exact ⟨[], rfl⟩
    | some p => exact afterWrapped_suffix _ _
  obtain ⟨P, hP⟩ := ha
  cases done with
  | none => exact ⟨P, hP⟩
  | some key =>
    refine ⟨P ++ (m.afterPrior t prior).takeWhile (fun e => e.1 == some key), ?_⟩
    show m.flow t = _ ++ (m.afterPrior t prior).dropWhile (fun e => e.1 == some key)
    rw [List.append_assoc, takeWhile_dropWhile]; exact hP

/-- Under `Ok`, the first id of the next unit is the first id of the flow
    plus the ids the flows before those `remainingKeyed` leaves place: each
    flow places as many ids as it takes. -/
theorem nextFirst_placed (ok : m.Ok) (t : Nat → Option α) (prior done : Option Nat)
    (P : List (Option Nat × Flow)) (hP : m.flow t = P ++ m.remaining t prior done) :
    m.nextFirst t prior done = m.next + placedCount (P.map Prod.snd) := by
  have hp : ∀ e, e ∈ P → Placed e.2 := fun e he => m.flow_plain ok t e (by rw [hP]; exact List.mem_append_of_mem_left _ he)
  simp only [nextFirst]
  rw [hP, idsOf_append, List.length_append, ← idsOf_placed P hp]
  omega

/-- `hafter`: after the wrapped figure `j`, the first id the loop reads is
    `after` of the figure's run. -/
theorem root_adr0352_i5_flow_after (ok : m.Ok) (t : Nat → Option α) (j : Nat) (hj : m.Wr j)
    (call : Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α) :
    m.nextFirst t (some j) none = (m.run j call).after t := by
  have hr : m.remaining t (some j) none = afterWrapped (m.firstOf t j) (m.flow t) := rfl
  simp only [nextFirst]
  rw [hr, m.afterWrapped_flow ok t j hj, m.idsOf_emit_length ok, flow, m.idsOf_emit_length ok]
  rw [EngineRun.after, ownerFirst_run, ownedRows_take_drop (m.counts t) (j + 1), ← Nat.add_assoc, m.firstOf_succ j hj t]
  show _ = m.firstOf t j + (1 + ownedRows (countsFor (candidateKeys t m.current j m.count) (rowCount m.size t)))
  omega

/-- Where the flows `R` that the loop has left start with the flows before a
    wrapped figure `x`, the figure's id is the first id the loop reads plus
    the ids of those flows. -/

theorem at_wrapped (ok : m.Ok) (t : Nat → Option α) (R : List (Option Nat × Flow))
    (hR : ∃ P, m.flow t = P ++ R) (x : Nat) (e : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hd : R.dropWhile (fun e => !isWrappedAt x e.2) = e :: more) :
    x = m.next + (idsOf (m.flow t)).length - (idsOf R).length +
      (idsOf (R.takeWhile (fun e => !isWrappedAt x e.2))).length := by
  obtain ⟨P, hP⟩ := hR
  have hw : isWrappedAt x e.2 = true := by simpa using dropWhile_head _ R e more hd
  obtain ⟨l, hl⟩ := wrappedAt_ids x e.2 hw
  have hs := takeWhile_dropWhile (fun e : Option Nat × Flow => !isWrappedAt x e.2) R
  rw [hd] at hs
  generalize R.takeWhile (fun e => !isWrappedAt x e.2) = T at hs ⊢
  subst hs
  have ht := m.root_adr0352_i5_flow_ids ok t
  rw [hP, idsOf_append, idsOf_append, idsOf_cons, hl, ← List.append_assoc] at ht
  have hx := ids_split _ _ _ _ _ ht.symm
  rw [hP]
  simp only [idsOf_append, idsOf_cons, hl, List.length_append, List.length_cons] at hx ⊢
  omega

/-- The flows of a suffix of the flow place as many ids as they take. -/
theorem suffix_placed (ok : m.Ok) (t : Nat → Option α) (R : List (Option Nat × Flow))
    (hR : ∃ P, m.flow t = P ++ R) : ∀ e, e ∈ R → Placed e.2 := by
  obtain ⟨P, hP⟩ := hR
  intro e he
  exact m.flow_plain ok t e (by rw [hP]; exact List.mem_append_of_mem_right P he)

theorem takeWhile_mem {β : Type} (p : β → Bool) (l : List β) (y : β) (h : y ∈ l.takeWhile p) : y ∈ l := by
  rw [← takeWhile_dropWhile p l]; exact List.mem_append_of_mem_left _ h

theorem placedCount_append (a b : List Flow) : placedCount (a ++ b) = placedCount a + placedCount b := by
  simp only [placedCount, sourceText_append, sourceFigs_append, List.length_append]; omega

/-- `break` after the wrapped figure `p` at a later wrapped figure `job`. -/
theorem locate_after (ok : m.Ok) (t : Nat → Option α) (p job : Nat) (hp : m.Wr p) (hj : m.Wr job) (hlt : p < job) :
    (m.afterPrior t (some p)).takeWhile (fun e => !isWrappedAt (m.firstOf t job) e.2) =
        emitFlows (m.emit t) m.keyOf (p + 1) (m.next + ownedRows ((m.counts t).take (p + 1)))
          (((m.counts t).drop (p + 1)).take (job - (p + 1))) ∧
      (m.afterPrior t (some p)).dropWhile (fun e => !isWrappedAt (m.firstOf t job) e.2) =
        emitFlows (m.emit t) m.keyOf job (m.firstOf t job) (((m.counts t).drop (p + 1)).drop (job - (p + 1))) := by
  have hx : m.next + ownedRows ((m.counts t).take (p + 1)) +
      ownedRows (((m.counts t).drop (p + 1)).take (job - (p + 1))) = m.firstOf t job := by
    simp only [firstOf]
    rw [Nat.add_assoc, ← ownedRows_take_add, show p + 1 + (job - (p + 1)) = job by omega]
  have hk : job - (p + 1) < ((m.counts t).drop (p + 1)).length := by
    have := m.lt_counts job hj t; rw [List.length_drop]; omega
  have l := locate (m.emit t) m.keyOf (ok.takes t) ((m.counts t).drop (p + 1)) (p + 1)
    (m.next + ownedRows ((m.counts t).take (p + 1))) (job - (p + 1)) hk (by
      intro c hc
      rw [drop_drop_add, show p + 1 + (job - (p + 1)) = job by omega] at hc
      rw [show p + 1 + (job - (p + 1)) = job by omega, hx]
      obtain ⟨x, bs, h⟩ := ok.wrapped t job (m.firstOf t job) c hj (m.counts_pos job hj t c _ hc)
      rcases h with h | ⟨k, ls, h⟩ <;> exact ⟨_, _, h, by simp [isWrappedAt]⟩)
  rw [hx, show p + 1 + (job - (p + 1)) = job by omega] at l
  show (afterWrapped (m.firstOf t p) (m.flow t)).takeWhile _ = _ ∧ (afterWrapped (m.firstOf t p) (m.flow t)).dropWhile _ = _
  rw [m.afterWrapped_flow ok t p hp]
  exact l

/-- A wrapped figure's flows start with it, under the figure's list item. -/
theorem wrapped_head (ok : m.Ok) (t : Nat → Option α) (job : Nat) (hj : m.Wr job) (x : Nat) (cs : List Nat)
    (hcs : cs ≠ []) (hpos : ∀ c rest, cs = c :: rest → 0 < c) : ∃ y more, emitFlows (m.emit t) m.keyOf job x cs = y :: more ∧
      isWrappedAt x y.2 = true ∧ y.1 = m.keyOf job := by
  cases cs with
  | nil => exact absurd rfl hcs
  | cons c rest =>
    obtain ⟨w, bs, h⟩ := ok.wrapped t job x c hj (hpos c rest rfl)
    rcases h with h | ⟨k, ls, h⟩ <;>
      exact ⟨(m.keyOf job, _), _, by rw [emitFlows, h]; rfl, by simp [isWrappedAt], rfl⟩

theorem drop_ne_nil {β : Type} (l : List β) (k : Nat) (hk : k < l.length) : l.drop k ≠ [] := by
  obtain ⟨c, hc⟩ := drop_cons_of_lt l k hk
  rw [hc]; intro h; cases h

/-- The flows after `prior` hold the wrapped figure `job`, under its item. -/
theorem wrapped_in (ok : m.Ok) (t : Nat → Option α) (prior : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) :
    ∃ y, y ∈ m.afterPrior t prior ∧ isWrappedAt (m.firstOf t job) y.2 = true ∧ y.1 = m.keyOf job := by
  cases prior with
  | none =>
    have hd := (m.locate_flow ok t job hj).2
    obtain ⟨y, more, hy, hw, hk⟩ := m.wrapped_head ok t job hj (m.firstOf t job) ((m.counts t).drop job)
      (drop_ne_nil _ _ (m.lt_counts job hj t)) (m.counts_pos job hj t)
    rw [hy] at hd
    exact ⟨y, mem_of_mem_dropWhile _ (m.flow t) _ (by rw [hd]; exact List.mem_cons_self y more), hw, hk⟩
  | some p =>
    obtain ⟨hwp, hlt⟩ := hp p rfl
    have hd := (m.locate_after ok t p job hwp hj hlt).2
    obtain ⟨y, more, hy, hw, hk⟩ := m.wrapped_head ok t job hj (m.firstOf t job)
      (((m.counts t).drop (p + 1)).drop (job - (p + 1)))
      (drop_ne_nil _ _ (by have := m.lt_counts job hj t; rw [List.length_drop]; omega))
      (by rw [drop_drop_add, show p + 1 + (job - (p + 1)) = job by omega]; exact m.counts_pos job hj t)
    rw [hy] at hd
    exact ⟨y, mem_of_mem_dropWhile _ (m.afterPrior t (some p)) _ (by rw [hd]; exact List.mem_cons_self y more), hw, hk⟩

/-- `break` finds the wrapped figure `job` in the flows `remainingKeyed`
    leaves, when it comes after `prior` and outside the item `done`. -/
theorem found (ok : m.Ok) (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ key, done = some key → m.keyOf job ≠ some key) :
    ∃ e more, (m.remaining t prior done).dropWhile (fun e => !isWrappedAt (m.firstOf t job) e.2) = e :: more := by
  obtain ⟨y, hy, hw, hk⟩ := m.wrapped_in ok t prior job hj hp
  have hn : (fun e : Option Nat × Flow => !isWrappedAt (m.firstOf t job) e.2) y = false := by simp [hw]
  cases done with
  | none => exact dropWhile_nonempty _ _ y hy hn
  | some key =>
    have hq : (fun e : Option Nat × Flow => e.1 == some key) y = false := by
      cases h : (y.1 == some key) with
      | false => simp [h]
      | true => exact absurd (hk ▸ (beq_iff_eq _ _).mp h) (hd key rfl)
    exact dropWhile_nonempty _ _ y (mem_dropWhile _ _ y hy hq) hn

/-- The flows `break` leaves before a figure place as many ids as they take. -/
theorem beforeJob_placed (ok : m.Ok) (t : Nat → Option α) (prior done : Option Nat) (job : Nat) :
    ∀ e, e ∈ m.beforeJob t prior done job → Placed e.2 :=
  fun e he => m.suffix_placed ok t _ (m.remaining_suffix t prior done) e (takeWhile_mem _ _ _ he)

/-- `hstart`: outside a list item, the figure's id is the first id the loop
    reads plus the ids the flows before it place. -/
theorem root_adr0352_i5_flow_start (ok : m.Ok) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ key, done = some key → m.keyOf job ≠ some key)
    (hk : itemOf job = none) :
    m.firstOf t job = m.nextFirst t prior done + placedCount (m.pre itemOf retain t prior done job) := by
  obtain ⟨e, more, h⟩ := m.found ok t prior done job hj hp hd
  have hw := m.at_wrapped ok t _ (m.remaining_suffix t prior done) _ e more h
  have e1 : placedCount (m.pre itemOf retain t prior done job) = (idsOf (m.beforeJob t prior done job)).length := by
    rw [idsOf_placed _ (m.beforeJob_placed ok t prior done job)]
    simp only [pre, hk, placedCount, hret, hretF]
  rw [e1]; exact hw

theorem take_left {β : Type} (a b : List β) : (a ++ b).take a.length = a := by
  induction a with
  | nil => cases b <;> rfl
  | cons x xs ih => show x :: (xs ++ b).take xs.length = x :: xs; rw [ih]

theorem outside_inside (key : Nat) (l : List (Option Nat × Flow)) : outside key l ++ inside key l = l := by
  have hs := takeWhile_dropWhile (fun e : Option Nat × Flow => e.1 == some key) l.reverse
  have hl : l = (l.reverse.dropWhile (fun e => e.1 == some key)).reverse ++
      (l.reverse.takeWhile (fun e => e.1 == some key)).reverse := by
    rw [← List.reverse_append, hs, List.reverse_reverse]
  simp only [outside, inside]
  generalize (l.reverse.takeWhile (fun e => e.1 == some key)).reverse = T at hl ⊢
  generalize (l.reverse.dropWhile (fun e => e.1 == some key)).reverse = D at hl
  subst hl
  rw [List.length_append, Nat.add_sub_cancel, take_left]

/-- `houtside`: for the first figure of a list item, its id is the first id
    the loop reads plus the ids the flows before the item and those of the
    item before the figure place. -/
theorem root_adr0352_i5_flow_outside (ok : m.Ok) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (t : Nat → Option α) (prior done : Option Nat) (job key : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k)
    (hk : itemOf job = some key) :
    m.firstOf t job = m.nextFirst t prior done + placedCount (m.before itemOf retain t prior done job) +
      placedCount (m.pre itemOf retain t prior done job) := by
  obtain ⟨e, more, h⟩ := m.found ok t prior done job hj hp hd
  have hw := m.at_wrapped ok t _ (m.remaining_suffix t prior done) _ e more h
  have e1 : placedCount (m.before itemOf retain t prior done job) +
      placedCount (m.pre itemOf retain t prior done job) = (idsOf (m.beforeJob t prior done job)).length := by
    rw [idsOf_placed _ (m.beforeJob_placed ok t prior done job)]
    conv => rhs; rw [← outside_inside key (m.beforeJob t prior done job)]
    rw [List.map_append, placedCount_append]
    simp only [before, pre, hk, placedCount, hret, hretF]
  rw [Nat.add_assoc, e1]; exact hw

theorem mem_of_mem_reverse {β : Type} (l : List β) (x : β) (h : x ∈ l.reverse) : x ∈ l := by
  induction l with
  | nil => cases h
  | cons y ys ih =>
    rw [List.reverse_cons] at h
    rcases mem_app h with h | h
    · exact List.mem_cons_of_mem y (ih h)
    · rcases List.mem_cons.mp h with h | h
      · rw [h]; exact List.mem_cons_self y ys
      · cases h

theorem inside_all (key : Nat) (l : List (Option Nat × Flow)) (h : ∀ e, e ∈ l → e.1 = some key) : inside key l = l := by
  have ht := takeWhile_append_all (fun e : Option Nat × Flow => e.1 == some key) l.reverse []
    (fun e he => by simp [h e (mem_of_mem_reverse l e he)])
  rw [List.append_nil] at ht
  simp only [List.takeWhile, List.append_nil] at ht
  simp only [inside, ht, List.reverse_reverse]

theorem length_take_le {β : Type} (l : List β) : ∀ k, (l.take k).length ≤ k := by
  induction l with
  | nil => intro k; cases k <;> simp
  | cons y ys ih =>
    intro k
    cases k with
    | zero => simp
    | succ k => simp only [List.take, List.length_cons]; have := ih k; omega

/-- `hitem`: for a later figure of a list item, its id is the first id the
    loop reads after the figure before it plus the lines of the item between
    them.  The units between two figures of one item are in the item. -/
theorem root_adr0352_i5_flow_item (ok : m.Ok) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) (key : Nat)
    (hkey : ∀ j, itemOf j = some key → m.keyOf j = some key)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (t : Nat → Option α) (prior next : Nat) (hp : m.Wr prior) (hj : m.Wr next) (hlt : prior < next)
    (hip : itemOf prior = some key) (hin : itemOf next = some key) :
    m.firstOf t next = m.nextFirst t (some prior) none +
      placedCount (m.pre itemOf retain t (some prior) none next) := by
  obtain ⟨e, more, h⟩ := m.found ok t (some prior) none next hj (fun p hp' => by cases hp'; exact ⟨hp, hlt⟩)
    (fun k hk => by cases hk)
  have hw := m.at_wrapped ok t _ (m.remaining_suffix t (some prior) none) _ e more h
  have hb : m.beforeJob t (some prior) none next = emitFlows (m.emit t) m.keyOf (prior + 1)
      (m.next + ownedRows ((m.counts t).take (prior + 1))) (((m.counts t).drop (prior + 1)).take (next - (prior + 1))) :=
    (m.locate_after ok t prior next hp hj hlt).1
  have hall : ∀ e, e ∈ m.beforeJob t (some prior) none next → e.1 = some key := by
    intro e he
    rw [hb] at he
    obtain ⟨k, h1, h2, h3⟩ := emitFlows_keys _ _ _ _ _ e he
    have := length_take_le ((m.counts t).drop (prior + 1)) (next - (prior + 1))
    rw [h3]
    exact hcont prior k next key (by omega) (by omega) (hkey prior hip) (hkey next hin)
  have e1 : placedCount (m.pre itemOf retain t (some prior) none next) =
      (idsOf (m.beforeJob t (some prior) none next)).length := by
    rw [idsOf_placed _ (m.beforeJob_placed ok t (some prior) none next)]
    simp only [pre, hin]
    rw [inside_all key _ hall]
  rw [e1]; exact hw

/-- `hrest`: after the rest of a list item, the first id the loop reads is
    the one before it plus the ids the rest places. -/
theorem root_adr0352_i5_flow_rest (ok : m.Ok) (t : Nat → Option α) (key prior : Nat) :
    m.nextFirst t (some prior) (some key) = m.nextFirst t (some prior) none + placedCount (m.rest t key prior) := by
  obtain ⟨P, hP⟩ := m.remaining_suffix t (some prior) none
  have hs := takeWhile_dropWhile (fun e : Option Nat × Flow => e.1 == some key) (m.afterPrior t (some prior))
  have hn : m.remaining t (some prior) none = m.afterPrior t (some prior) := rfl
  have hk : m.remaining t (some prior) (some key) = (m.afterPrior t (some prior)).dropWhile (fun e => e.1 == some key) := rfl
  have hpl : ∀ e, e ∈ (m.afterPrior t (some prior)).takeWhile (fun e => e.1 == some key) → Placed e.2 :=
    fun e he => m.suffix_placed ok t _ ⟨P, hP⟩ e (by rw [hn]; exact takeWhile_mem _ _ _ he)
  have hr : placedCount (m.rest t key prior) =
      (idsOf ((m.afterPrior t (some prior)).takeWhile (fun e => e.1 == some key))).length := by
    rw [idsOf_placed _ hpl]; rfl
  simp only [nextFirst]
  rw [hk, hn, hr]
  rw [hn] at hP
  have hF : (idsOf (m.flow t)).length = (idsOf P).length + (idsOf (m.afterPrior t (some prior))).length := by
    rw [hP, idsOf_append, List.length_append]
  have hA : (idsOf (m.afterPrior t (some prior))).length =
      (idsOf ((m.afterPrior t (some prior)).takeWhile (fun e => e.1 == some key))).length +
      (idsOf ((m.afterPrior t (some prior)).dropWhile (fun e => e.1 == some key))).length := by
    conv => lhs; rw [← hs]
    rw [idsOf_append, List.length_append]
  omega

/-! ### What the loop knows of the figures left -/

/-- The figures in increasing order. -/
def Ascending : List Nat → Prop
  | [] => True
  | a :: l => (∀ b, b ∈ l → a < b) ∧ Ascending l

/-- The guard of the loop: the figures left are wrapped figures in order,
    after the figure `prior`, and outside the item `done`. -/
def G (prior done : Option Nat) (jobs : List Nat) : Prop :=
  Ascending jobs ∧ (∀ p, prior = some p → m.Wr p) ∧
    ∀ j, j ∈ jobs → m.Wr j ∧ (∀ p, prior = some p → p < j) ∧ (∀ key, done = some key → m.keyOf j ≠ some key)

theorem gnext (prior done : Option Nat) (job : Nat) (later : List Nat) (g : m.G prior done (job :: later)) :
    m.G (some job) none later := by
  obtain ⟨⟨hinc, hl⟩, _, hj⟩ := g
  refine ⟨hl, fun p hp => by cases hp; exact (hj job (List.mem_cons_self _ _)).1, fun j hm => ?_⟩
  exact ⟨(hj j (List.mem_cons_of_mem _ hm)).1, fun p hp => by cases hp; exact hinc j hm, fun key hk => by cases hk⟩

theorem gend (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (prior key : Nat) (later : List Nat) (hp : itemOf prior = some key)
    (hh : ∀ x, later.head? = some x → itemOf x ≠ some key) (g : m.G (some prior) none later) :
    m.G (some prior) (some key) later := by
  have hk : ∀ j, itemOf j = m.keyOf j := by
    rcases hkey with h | h
    · rw [h prior] at hp; cases hp
    · exact h
  obtain ⟨hinc, hwp, hj⟩ := g
  refine ⟨hinc, hwp, fun j hm => ⟨(hj j hm).1, (hj j hm).2.1, fun k hdk hjk => ?_⟩⟩
  cases hdk
  cases later with
  | nil => cases hm
  | cons h rest =>
    have hh' : m.keyOf h ≠ some key := by rw [← hk]; exact hh h rfl
    rcases List.mem_cons.mp hm with e | e
    · subst e; exact hh' hjk
    · have hph := (hj h (List.mem_cons_self _ _)).2.1 prior rfl
      have hhj := hinc.1 j e
      exact hh' (hcont prior h j key hph hhj (by rw [← hk]; exact hp) hjk)

/-- The premises `EngineRun.Ok` of golem-typeset's paragraphs beside a
    wrapped figure: the earlier owners come from the classes of the units
    before it; the kind of the figure and the calls are given. -/
theorem run_ok (job : Nat) (call : Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α)
    (hfig : m.current job = some .figure)
    (hold : ∀ region origin t index later s, Step s ((call region origin t index later).hold s) [] [])
    (size : ∀ region origin t index later, (call region origin t index later).Sized m.size) :
    (m.run job call).Ok := by
  refine ⟨hfig, ?_, hold, size⟩
  intro fixed prior hm
  have r := root_adr0352_i5_classified_owner_range m.shape m.skip 0 (m.slots.take job) fixed prior hm
  have := length_take_le m.slots job
  show prior < job
  omega

end FlowModel

/-! ### The loop over the figures on golem-typeset's flow -/

open FlowModel in
/-- `root_adr0352_i5_engine_jobsFromT_afterG` on the flow `numberComposedFlow`
    numbers: the equations of the table (`hstart`, `hitem`, `houtside`,
    `hrest`, `hafter`), `h0`, `hid` and the owners of `EngineRun.Ok` are
    theorems of the flow, for the wrapped figures in order from the start of
    the flow. -/
theorem root_adr0352_i5_flow_jobsFromT {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : FlowModel α) (mok : m.Ok)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (call : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (htable : ∀ t prior done job, (base t prior done job).table = t)
    (hident : ∀ t prior done job, (base t prior done job).ident = m.firstOf t job)
    (hpre : ∀ t prior done job, (base t prior done job).pre = m.pre itemOf retain t prior done job)
    (hfig : ∀ j, m.Wr j → m.current j = some .figure)
    (callHold : ∀ t prior done job region origin t₁ index later s,
      Step s ((call t prior done job region origin t₁ index later).hold s) [] [])
    (callSize : ∀ t prior done job region origin t₁ index later,
      (call t prior done job region origin t₁ index later).Sized m.size)
    (verses : ∀ t prior done job, (m.run job (call t prior done job)).Ok → ∀ region origin t₁ index later c t' s,
      (m.run job (call t prior done job)).InvAfter t₁ (idCount c) (index :: later) →
      (base t prior done job).verses region origin t₁ index later c = .ok (t', s) →
      CountsN c s ∧ (m.run job (call t prior done job)).InvAfter t' (idCount s) (verseSpan ((base t prior done job).beside region origin t₁) index later).2)
    (controls : ∀ t prior done job t₁ p index,
      sourceText ((base t prior done job).controls t₁ p index) = [] ∧
        sourceFigs ((base t prior done job).controls t₁ p index) = [])
    (typed : ∀ t prior done job k, ((base t prior done job).table k).isSome = true →
      (m.run job (call t prior done job)).current k = some .paragraph)
    (hpos : ∀ t prior done job, (base t prior done job).positions =
      besideGo (fun k => ((base t prior done job).table k).isSome) (controlAt (m.run job (call t prior done job)).current)
        ((m.run job (call t prior done job)).owner + 1) ((m.run job (call t prior done job)).count - ((m.run job (call t prior done job)).owner + 1)))
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : idCount cursor = m.next)
    (h : jobsFromT (engineJobsT inner e itemOf (m.before itemOf retain) m.rest after
      (fun t prior done job c => runAtT inner e ((m.run job (call t prior done job)).runAtT e (base t prior done job)) job c)
      part) none none t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (m.before itemOf retain) m.rest after
        (fun t prior done job c u => runPlacedT ((m.run job (call t prior done job)).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (m.before itemOf retain) m.rest after
        (fun t prior done job c => runAtT inner e ((m.run job (call t prior done job)).runAtT e (base t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have facts : ∀ prior done job later, m.G prior done (job :: later) →
      m.Wr job ∧ (∀ p, prior = some p → m.Wr p ∧ p < job) ∧ (∀ key, done = some key → m.keyOf job ≠ some key) :=
    fun prior done job later g =>
      let hj := g.2.2 job (List.mem_cons_self _ _)
      ⟨hj.1, fun p hp => ⟨g.2.1 p hp, hj.2.1 p hp⟩, hj.2.2⟩
  have keyed : ∀ key j, itemOf j = some key → (∀ i, itemOf i = some key → m.keyOf i = some key) := by
    intro key j hj i hi
    rcases hkey with hk | hk
    · rw [hk j] at hj; cases hj
    · rw [← hk]; exact hi
  have g0 : m.G none none jobs := by
    refine ⟨hinc, ?_, ?_⟩
    · intro p hp; cases hp
    · intro j hj
      refine ⟨hjobs j hj, ?_, ?_⟩
      · intro p hp; cases hp
      · intro k hk; cases hk
  exact root_adr0352_i5_engine_jobsFromT_afterG inner hi e itemOf (m.before itemOf retain) m.rest after part
    (fun t prior done job => m.run job (call t prior done job)) base verses controls typed hpos
    (fun t prior done job => by rw [hident, htable, ownerFirst_run])
    m.nextFirst m.G
    (fun t prior done job later g =>
      m.run_ok job _ (hfig job (facts prior done job later g).1) (callHold t prior done job) (callSize t prior done job))
    m.gnext (m.gend itemOf hkey hcont)
    (fun t prior done job later g hk => by
      obtain ⟨hj, hp, hd⟩ := facts prior done job later g
      rw [hident, hpre]; exact m.root_adr0352_i5_flow_start mok itemOf retain hret hretF t prior done job hj hp hd hk)
    (fun t prior next more key g hip hin => by
      obtain ⟨hj, hp, _⟩ := facts (some prior) none next more g
      obtain ⟨hwp, hlt⟩ := hp prior rfl
      rw [hident, hpre]
      exact m.root_adr0352_i5_flow_item mok itemOf retain key (keyed key prior hip) hcont t prior next hwp hj hlt hip hin)
    (fun t prior done job later key g hk => by
      obtain ⟨hj, hp, hd⟩ := facts prior done job later g
      rw [hident, hpre]; exact m.root_adr0352_i5_flow_outside mok itemOf retain hret hretF t prior done job key hj hp hd hk)
    (fun t key prior _ _ _ => m.root_adr0352_i5_flow_rest mok t key prior)
    (fun t prior done job later t₁ g =>
      m.root_adr0352_i5_flow_after mok t₁ job (facts prior done job later g).1 (call t prior done job))
    none none t cursor jobs t' s
    g0
    (by rw [m.root_adr0352_i5_flow_h0, h0]) h

end JobsRunsFlow
