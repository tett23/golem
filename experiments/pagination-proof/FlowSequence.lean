import NumberTable
import JobsRunsFlow
/- Root ADR 0352: the flows of `Numbered` in a sequence.  `nuFlow` is a
   `Data.Sequence.Seq` (root ADR 0882): a unit adds its flows at the end with
   `|<>`, which is `foldl' (Seq.|>)`, and reads the last flows with
   `Seq.viewr`; `numberComposedFlow` makes it a list with `toList` once the
   units are numbered.  The other modules model the flows as a list, which a
   unit reads with `unsnoc` or `reverse` and appends to.  The theorems here
   show that the two give the same list. -/
namespace FlowSequence
open PhysicalPagination NumberTextDispatch
set_option autoImplicit false

/-- A sequence with the operations `Flow/Build.hs` uses, and what
    `Data.Sequence` states of each on the list of the elements (`toList`):
    `Seq.empty`, `Seq.|>` and `Seq.viewr`, whose `EmptyR` is `none` and
    `earlier :> x` is `some (earlier, x)`. -/
structure Sequence (α : Type) where
  S : Type
  toList : S → List α
  empty : S
  push : S → α → S
  viewr : S → Option (S × α)
  toList_empty : toList empty = []
  toList_push : ∀ s x, toList (push s x) = toList s ++ [x]
  viewr_toList : ∀ s, (viewr s).map (fun p => (toList p.1, p.2)) = unsnoc (toList s)

variable {α : Type}

private theorem unsnoc_reverse : ∀ (x : α) (xs : List α), unsnoc (xs.reverse ++ [x]) = some (xs.reverse, x) := by
  intro x xs
  generalize xs.reverse = l
  induction l with
  | nil => rfl
  | cons y ys ih => simp [unsnoc, ih]

/-- The elements from the last to the first: a sequence that meets what
    `Sequence` asks, so the theorems below are not about nothing. -/
def reversed (α : Type) : Sequence α where
  S := List α
  toList := List.reverse
  empty := []
  push := fun s x => x :: s
  viewr := fun
    | [] => none
    | x :: xs => some (xs, x)
  toList_empty := rfl
  toList_push := fun s x => List.reverse_cons x s
  viewr_toList := fun
    | [] => rfl
    | x :: xs => by rw [List.reverse_cons, unsnoc_reverse]; rfl

/-- `|<>`: the items after those of the sequence, one after the other. -/
def Sequence.append (Q : Sequence α) (s : Q.S) (xs : List α) : Q.S := xs.foldl Q.push s

/-- `s |<> xs` has the elements of `s` and then those of `xs`. -/
theorem root_adr0352_i5_append_toList (Q : Sequence α) (xs : List α) :
    ∀ s, Q.toList (Q.append s xs) = Q.toList s ++ xs := by
  induction xs with
  | nil => intro s; exact (List.append_nil _).symm
  | cons x xs ih =>
    intro s
    show Q.toList (Q.append (Q.push s x) xs) = _
    rw [ih, Q.toList_push, List.append_assoc]
    rfl

private theorem viewr_none (Q : Sequence α) (s : Q.S) (h : Q.viewr s = none) : unsnoc (Q.toList s) = none := by
  rw [← Q.viewr_toList, h]; rfl

private theorem viewr_some (Q : Sequence α) (s e : Q.S) (x : α) (h : Q.viewr s = some (e, x)) :
    unsnoc (Q.toList s) = some (Q.toList e, x) := by
  rw [← Q.viewr_toList, h]; rfl

/-! ### `numberText` -/

/-- `flow'` of `numberText` on the sequence. -/
def step (Q : Sequence Flow) (c : Call) (flow : Q.S) : Q.S :=
  match c.stanza with
  | none => Q.append flow (before c ++ (NumberTextOrder.wrap c.box (NumberTextOrder.ordinary c.form c.rows) ++ after c))
  | some i =>
    if 0 < i then
      match Q.viewr flow with
      | some (earlier, .stanza k vs) => Q.append earlier ([.stanza k (vs ++ [c.rows])] ++ after c)
      | some (earlier, .boxed b kb ka [.stanza k vs]) =>
          Q.append earlier ([.boxed b kb ka [.stanza k (vs ++ [c.rows])]] ++ after c)
      | _ => Q.append flow (before c ++ (NumberTextOrder.wrap c.box [.stanza c.kp [c.rows]] ++ after c))
    else Q.append flow (before c ++ (NumberTextOrder.wrap c.box [.stanza c.kp [c.rows]] ++ after c))

/-- A call of `numberText` gives the flows the list model gives, whichever
    branch `Seq.viewr` selects. -/
theorem root_adr0352_i5_step_toList (Q : Sequence Flow) (c : Call) (flow : Q.S) :
    Q.toList (step Q c flow) = NumberTextDispatch.step c (Q.toList flow) := by
  unfold step NumberTextDispatch.step
  cases c.stanza with
  | none => simp only [root_adr0352_i5_append_toList, List.append_assoc]
  | some i =>
    simp only
    split
    · cases hv : Q.viewr flow with
      | none =>
        rw [viewr_none Q flow hv]
        simp only [root_adr0352_i5_append_toList, List.append_assoc]
      | some p =>
        obtain ⟨e, x⟩ := p
        rw [viewr_some Q flow e x hv]
        split
        · next h =>
          cases h
          simp only [root_adr0352_i5_append_toList, List.append_assoc]
        · next h =>
          cases h
          simp only [root_adr0352_i5_append_toList, List.append_assoc]
        · next h1 h2 =>
          split
          · next h => cases h; exact absurd rfl (h1 _ _ _)
          · next h => cases h; exact absurd rfl (h2 _ _ _ _ _ _)
          · simp only [root_adr0352_i5_append_toList, List.append_assoc]
    · simp only [root_adr0352_i5_append_toList, List.append_assoc]

/-! ### `numberTable` -/

/-- `spaceBefore` of `numberTable` on the sequence. -/
def spaceBefore (Q : Sequence Flow) (pitch : Int) (flow : Q.S) : Int :=
  match Q.viewr flow with
  | some (_, .heading _ _ _) => 0
  | some (_, .ruled r) => if r.heading.isSome then 0 else pitch
  | some (earlier, .space _) =>
    match Q.viewr earlier with
    | some (_, .table _ _ _ _ _ _) => 0
    | _ => pitch
  | _ => pitch

private theorem unsnoc_none : ∀ (l : List α), unsnoc l = none → l = []
  | [], _ => rfl
  | x :: xs, h => by
    unfold unsnoc at h
    split at h <;> cases h

private theorem unsnoc_some : ∀ (l e : List α) (x : α), unsnoc l = some (e, x) → l = e ++ [x]
  | [], _, _, h => by cases h
  | y :: ys, e, x, h => by
    unfold unsnoc at h
    split at h
    · next hn => cases h; rw [unsnoc_none ys hn]; rfl
    · next e' x' hs => cases h; rw [unsnoc_some ys e' x hs]; rfl

private theorem reverse_snoc (l : List α) (x : α) : (l ++ [x]).reverse = x :: l.reverse := by
  rw [List.reverse_append]; rfl

/-- The space before a table is the one the list model reads of the
    reversed flows. -/
theorem root_adr0352_i5_space_toList (Q : Sequence Flow) (pitch : Int) (flow : Q.S) :
    spaceBefore Q pitch flow = NumberTable.spaceBefore pitch (Q.toList flow) := by
  unfold spaceBefore NumberTable.spaceBefore
  cases hv : Q.viewr flow with
  | none => rw [unsnoc_none _ (viewr_none Q flow hv)]; rfl
  | some p =>
    obtain ⟨e, x⟩ := p
    rw [unsnoc_some _ _ _ (viewr_some Q flow e x hv), reverse_snoc]
    cases x with
    | space n =>
      cases hw : Q.viewr e with
      | none => rw [unsnoc_none _ (viewr_none Q e hw)]; simp only [hw]; rfl
      | some q =>
        obtain ⟨e', y⟩ := q
        rw [unsnoc_some _ _ _ (viewr_some Q e e' y hw), reverse_snoc]
        simp only [hw]
        cases y <;> rfl
    | _ => rfl

/-! ### The fold over the units -/

/-- The fold of `numberComposedFlow` over the units from `i`, the first at
    the id `n`: each adds its flows to the sequence. -/
def numbered (Q : Sequence Flow) (emit : Nat → Nat → Nat → List Flow) (i n : Nat) (s : Q.S) (cs : List Nat) :
    Nat × Nat × Q.S :=
  cs.foldl (fun st c => (st.1 + 1, st.2.1 + c, Q.append st.2.2 (emit st.1 st.2.1 c))) (i, n, s)

private theorem numbered_from (Q : Sequence Flow) (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat)
    (cs : List Nat) : ∀ i n s, Q.toList (numbered Q emit i n s cs).2.2 =
      Q.toList s ++ (JobsRunsFlow.emitFlows emit keyOf i n cs).map Prod.snd := by
  induction cs with
  | nil => intro i n s; exact (List.append_nil _).symm
  | cons c cs ih =>
    intro i n s
    show Q.toList (numbered Q emit (i + 1) (n + c) (Q.append s (emit i n c)) cs).2.2 = _
    have hmap : ∀ l : List Flow, (l.map (fun f => (keyOf i, f))).map Prod.snd = l := by
      intro l
      induction l with
      | nil => rfl
      | cons f fs ihl => simp only [List.map_cons, ihl]
    rw [ih, root_adr0352_i5_append_toList, JobsRunsFlow.emitFlows, List.map_append, hmap, List.append_assoc]

/-- The flows the units add to the empty sequence are, as a list
    (`flow = toList (nuFlow numbered)`), those of `emitFlows`. -/
theorem root_adr0352_i5_numbered_toList (Q : Sequence Flow) (emit : Nat → Nat → Nat → List Flow)
    (keyOf : Nat → Option Nat) (i n : Nat) (cs : List Nat) :
    Q.toList (numbered Q emit i n Q.empty cs).2.2 = (JobsRunsFlow.emitFlows emit keyOf i n cs).map Prod.snd := by
  rw [numbered_from Q emit keyOf, Q.toList_empty]; rfl

end FlowSequence
