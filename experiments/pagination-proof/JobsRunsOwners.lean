/- Root ADR 0352: the keys of the flows, as `remainingKeyed` gives them.
   The copy keys each flow by the outermost list item of the unit that
   emits it (`FlowModel.flow`), while golem-typeset's `itemOwners` keys each
   flow by its owner (`Map.lookupLE` of its first slot id) and lets a flow
   without slot ids inherit the owner before it only when the owners before
   and after it are under one item.  The flows without slot ids that a unit
   with ids emits (`FSpace` after a table, `FSection` before and
   `FKeepNext` after a paragraph) can so be keyed differently.  This file
   keys the copy's flows the way `itemOwners` does (`rekey`) and proves that
   the lists the loop reads (`remainingKeyed`, the rest of an item, the
   flows before a figure and their `inside` and `outside`) carry the same
   lines and figures under either key, and that the first flow at a figure
   has the same key. -/
import JobsRunsInputs

namespace JobsRunsOwners
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs

/-! ### Flows without slot ids

`owner f = listToMaybe (flowSlotIds f) >>= ...`: a flow without slot ids has
no owner.  The flows of the copy without slot ids are those with neither
lines nor figures (`bare`). -/

/-- `null . flowSlotIds`: neither lines nor figures. -/
def bare (f : Flow) : Bool := (flowText f).isEmpty && (flowFigs f).isEmpty

theorem bare_nil (f : Flow) (h : bare f = true) : flowText f = [] ∧ flowFigs f = [] := by
  unfold bare at h
  cases ht : flowText f <;> cases hg : flowFigs f <;> simp_all [List.isEmpty]

theorem wrapped_not_bare (x : Nat) (f : Flow) (h : isWrappedAt x f = true) : bare f = false := by
  obtain ⟨l, hl⟩ := wrappedAt_text x f h
  simp [bare, hl, List.isEmpty]

/-- The owner `raw` of a flow: none without slot ids, the outermost item of
    the unit that emits it otherwise. -/
def rawOf (e : Option Nat × Flow) : Option (Option Nat) := if bare e.2 then none else some e.1

/-- The keys `itemOwners` gives the flows: `u >>= listToMaybe . itemPaths`
    of each owner it finds. -/
def keysOf (l : List (Option Nat × Flow)) : List (Option Nat) :=
  (itemOwners id (l.map rawOf)).map (fun o => o.bind id)

/-- The flows keyed as `remainingKeyed` keys them. -/
def rekey (l : List (Option Nat × Flow)) : List (Option Nat × Flow) := (keysOf l).zip (l.map Prod.snd)

/-! ### Lists that differ only in the keys of bare flows -/

/-- The same flows, with the same key where a flow is not bare. -/
def Agree : List (Option Nat × Flow) → List (Option Nat × Flow) → Prop
  | [], [] => True
  | e :: l, e' :: l' => e.2 = e'.2 ∧ (bare e.2 = false → e.1 = e'.1) ∧ Agree l l'
  | _, _ => False

/-- The flows that are not bare. -/
def core (l : List (Option Nat × Flow)) : List Flow := (l.map Prod.snd).filter (fun f => !bare f)

/-- Every flow is bare. -/
def AllBare (l : List (Option Nat × Flow)) : Prop := ∀ e, e ∈ l → bare e.2 = true

theorem sourceText_filter : ∀ fs : List Flow, sourceText (fs.filter (fun f => !bare f)) = sourceText fs
  | [] => rfl
  | f :: fs => by
    cases h : bare f
    · simp only [List.filter, h, Bool.not_false]
      rw [sourceText_cons, sourceText_cons, sourceText_filter fs]
    · simp only [List.filter, h, Bool.not_true]
      rw [sourceText_cons, (bare_nil f h).1, sourceText_filter fs]; rfl

theorem sourceFigs_cons (f : Flow) (fs : List Flow) : sourceFigs (f :: fs) = flowFigs f ++ sourceFigs fs := by
  rw [sourceFigs]

theorem sourceFigs_filter : ∀ fs : List Flow, sourceFigs (fs.filter (fun f => !bare f)) = sourceFigs fs
  | [] => rfl
  | f :: fs => by
    cases h : bare f
    · simp only [List.filter, h, Bool.not_false]
      rw [sourceFigs_cons, sourceFigs_cons, sourceFigs_filter fs]
    · simp only [List.filter, h, Bool.not_true]
      rw [sourceFigs_cons, (bare_nil f h).2, sourceFigs_filter fs]; rfl

/-- The lines of keyed flows are those of their flows that are not bare. -/
theorem textOf_core (l : List (Option Nat × Flow)) : sourceText (core l) = textOf l := sourceText_filter _

theorem figs_core (l : List (Option Nat × Flow)) : sourceFigs (core l) = sourceFigs (l.map Prod.snd) :=
  sourceFigs_filter _

theorem core_nil : core [] = [] := rfl

theorem core_cons (e : Option Nat × Flow) (l : List (Option Nat × Flow)) :
    core (e :: l) = (if bare e.2 then [] else [e.2]) ++ core l := by
  cases h : bare e.2 <;> simp [core, List.filter, h]

theorem core_append (a b : List (Option Nat × Flow)) : core (a ++ b) = core a ++ core b := by
  induction a with
  | nil => rfl
  | cons e a ih => rw [List.cons_append, core_cons, core_cons, ih, List.append_assoc]

theorem core_allBare (l : List (Option Nat × Flow)) (h : AllBare l) : core l = [] := by
  induction l with
  | nil => rfl
  | cons e l ih =>
    rw [core_cons, if_pos (h e (List.mem_cons_self _ _)), ih (fun x hx => h x (List.mem_cons_of_mem _ hx))]; rfl

theorem core_reverse (l : List (Option Nat × Flow)) : core l.reverse = (core l).reverse := by
  induction l with
  | nil => rfl
  | cons e l ih =>
    rw [List.reverse_cons, core_append, ih, core_cons e l, List.reverse_append]
    cases h : bare e.2 <;> simp [core, List.filter, h]

theorem allBare_append (a b : List (Option Nat × Flow)) (ha : AllBare a) (hb : AllBare b) : AllBare (a ++ b) := by
  intro e he
  rcases JobsRunsFlow.mem_app he with h | h
  · exact ha e h
  · exact hb e h

theorem agree_refl : ∀ l : List (Option Nat × Flow), Agree l l
  | [] => trivial
  | _ :: l => ⟨rfl, fun _ => rfl, agree_refl l⟩

theorem agree_core : ∀ (l l' : List (Option Nat × Flow)), Agree l l' → core l = core l'
  | [], [], _ => rfl
  | e :: l, e' :: l', ⟨h2, _, h⟩ => by rw [core_cons, core_cons, h2, agree_core l l' h]
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim

theorem agree_flows : ∀ (l l' : List (Option Nat × Flow)), Agree l l' → l.map Prod.snd = l'.map Prod.snd
  | [], [], _ => rfl
  | e :: l, e' :: l', ⟨h2, _, h⟩ => by simp only [List.map_cons, h2, agree_flows l l' h]
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim

theorem agree_append : ∀ (a a' b b' : List (Option Nat × Flow)), Agree a a' → Agree b b' → Agree (a ++ b) (a' ++ b')
  | [], [], _, _, _, hb => hb
  | _ :: a, _ :: a', b, b', ⟨h2, h1, h⟩, hb => ⟨h2, h1, agree_append a a' b b' h hb⟩
  | [], _ :: _, _, _, h, _ => h.elim
  | _ :: _, [], _, _, h, _ => h.elim

theorem agree_reverse : ∀ (l l' : List (Option Nat × Flow)), Agree l l' → Agree l.reverse l'.reverse
  | [], [], _ => trivial
  | e :: l, e' :: l', ⟨h2, h1, h⟩ => by
    rw [List.reverse_cons, List.reverse_cons]
    exact agree_append _ _ _ _ (agree_reverse l l' h) ⟨h2, h1, trivial⟩
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim

/-- Two predicates that agree on agreeing heads keep agreeing lists. -/
theorem agree_takeWhile (p p' : Option Nat × Flow → Bool)
    (hp : ∀ e e', e.2 = e'.2 → (bare e.2 = false → e.1 = e'.1) → p e = p' e') :
    ∀ (l l' : List (Option Nat × Flow)), Agree l l' → Agree (l.takeWhile p) (l'.takeWhile p') ∧
      Agree (l.dropWhile p) (l'.dropWhile p')
  | [], [], _ => ⟨trivial, trivial⟩
  | e :: l, e' :: l', ⟨h2, h1, h⟩ => by
    have he := hp e e' h2 h1
    simp only [List.takeWhile, List.dropWhile, he]
    cases p' e'
    · exact ⟨trivial, ⟨h2, h1, h⟩⟩
    · exact ⟨⟨h2, h1, (agree_takeWhile p p' hp l l' h).1⟩, (agree_takeWhile p p' hp l l' h).2⟩
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim

/-- A predicate that reads only the flow. -/
theorem agree_flowWhile (p : Flow → Bool) (l l' : List (Option Nat × Flow)) (h : Agree l l') :
    Agree (l.takeWhile (fun e => p e.2)) (l'.takeWhile (fun e => p e.2)) ∧
      Agree (l.dropWhile (fun e => p e.2)) (l'.dropWhile (fun e => p e.2)) :=
  agree_takeWhile _ _ (fun e e' h2 _ => by simp only [h2]) l l' h

/-- `bare e.2 || e.1 == some k`. -/
def P (k : Nat) (e : Option Nat × Flow) : Bool := bare e.2 || e.1 == some k

/-- `(== Just key)` of the key. -/
def Q (k : Nat) (e : Option Nat × Flow) : Bool := e.1 == some k

theorem agree_P (k : Nat) (l l' : List (Option Nat × Flow)) (h : Agree l l') :
    Agree (l.takeWhile (P k)) (l'.takeWhile (P k)) ∧ Agree (l.dropWhile (P k)) (l'.dropWhile (P k)) :=
  agree_takeWhile _ _ (fun e e' h2 h1 => by
    unfold P
    rw [← h2]
    cases hb : bare e.2
    · rw [h1 hb]
    · rfl) l l' h

theorem agree_tail : ∀ (D D' : List (Option Nat × Flow)), Agree D D' →
    Agree (match D with
      | [] => []
      | _ :: rest => match rest with
        | [] => []
        | e :: more => if isContinued e.2 then more else e :: more)
      (match D' with
      | [] => []
      | _ :: rest => match rest with
        | [] => []
        | e :: more => if isContinued e.2 then more else e :: more)
  | [], [], _ => trivial
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim
  | _ :: [], _ :: [], _ => trivial
  | _ :: [], _ :: _ :: _, h => h.2.2.elim
  | _ :: _ :: _, _ :: [], h => h.2.2.elim
  | _ :: e :: more, _ :: e' :: more', ⟨_, _, h2, h1, hm⟩ => by
    show Agree (if isContinued e.2 then more else e :: more) (if isContinued e'.2 then more' else e' :: more')
    rw [← h2]
    cases isContinued e.2
    · exact ⟨h2, h1, hm⟩
    · exact hm

theorem agree_afterWrapped (x : Nat) (l l' : List (Option Nat × Flow)) (h : Agree l l') :
    Agree (afterWrapped x l) (afterWrapped x l') := by
  have hd := (agree_flowWhile (fun f => !isWrappedAt x f) l l' h).2
  unfold afterWrapped
  generalize l.dropWhile (fun e => !isWrappedAt x e.2) = D at hd
  generalize l'.dropWhile (fun e => !isWrappedAt x e.2) = D' at hd
  exact agree_tail D D' hd

/-! ### Runs of an item after a flow of it

`H k S`: in `S`, a bare flow followed by a flow of the item `k` with slot ids
is itself keyed `k`.  This holds of what follows a flow of `k` with slot ids,
both in the copy and under `itemOwners`; under it, the runs `takeWhile` and
`dropWhile` of `(== Just k)` differ from those of "bare or keyed `k`" only
by bare flows. -/

def H (k : Nat) (S : List (Option Nat × Flow)) : Prop :=
  ∀ U x V, S = U ++ x :: V → bare x.2 = true → (∃ y, y ∈ V ∧ bare y.2 = false ∧ y.1 = some k) → x.1 = some k

theorem H_tail (k : Nat) (e : Option Nat × Flow) (S : List (Option Nat × Flow)) (h : H k (e :: S)) : H k S :=
  fun U x V hS hx hy => h (e :: U) x V (by rw [hS]; rfl) hx hy

theorem mem_append_left' {β : Type} {x : β} {a : List β} (b : List β) (h : x ∈ a) : x ∈ a ++ b := by
  induction a with
  | nil => cases h
  | cons y a ih =>
    rcases List.mem_cons.mp h with e | e
    · rw [e]; exact List.mem_cons_self _ _
    · exact List.mem_cons_of_mem _ (ih e)

theorem mem_append_right' {β : Type} {x : β} (a : List β) {b : List β} (h : x ∈ b) : x ∈ a ++ b := by
  induction a with
  | nil => exact h
  | cons y a ih => exact List.mem_cons_of_mem _ ih

theorem H_prefix (k : Nat) (S T : List (Option Nat × Flow)) (h : H k (S ++ T)) : H k S :=
  fun U x V hS hx ⟨y, hy, hb, hk⟩ => h U x (V ++ T) (by rw [hS, List.append_assoc]; rfl) hx
    ⟨y, mem_append_left' T hy, hb, hk⟩

theorem mem_takeWhile_mem {β : Type} (p : β → Bool) : ∀ (l : List β) (x : β), x ∈ l.takeWhile p → x ∈ l
  | [], _, h => h
  | y :: ys, x, h => by
    by_cases hy : p y = true
    · simp only [List.takeWhile, hy] at h
      rcases List.mem_cons.mp h with e | e
      · rw [e]; exact List.mem_cons_self _ _
      · exact List.mem_cons_of_mem _ (mem_takeWhile_mem p ys x e)
    · simp only [List.takeWhile, Bool.not_eq_true] at hy
      simp only [List.takeWhile, hy] at h
      cases h

theorem split_of_mem {β : Type} : ∀ (l : List β) (x : β), x ∈ l → ∃ U V, l = U ++ x :: V
  | [], _, h => by cases h
  | y :: ys, x, h => by
    rcases List.mem_cons.mp h with e | e
    · exact ⟨[], ys, by rw [e]; rfl⟩
    · obtain ⟨U, V, hl⟩ := split_of_mem ys x e
      exact ⟨y :: U, V, by rw [hl]; rfl⟩

/-- The run of the item `k` and what follows it, against those of the bare
    flows and the flows of `k`. -/
theorem forward (k : Nat) : ∀ (S : List (Option Nat × Flow)), H k S →
    core (S.takeWhile (Q k)) = core (S.takeWhile (P k)) ∧
      ∃ B, AllBare B ∧ S.dropWhile (Q k) = B ++ S.dropWhile (P k)
  | [], _ => ⟨rfl, [], (fun _ h => by cases h), rfl⟩
  | e :: S, h => by
    cases hq : Q k e
    · cases hb : bare e.2
      · have hp : P k e = false := by simp only [P, hb, Bool.false_or]; exact hq
        refine ⟨?_, [], (fun _ h => by cases h), ?_⟩
        · simp only [List.takeWhile, hq, hp]
        · simp only [List.dropWhile, hq, hp]; rfl
      · have hp : P k e = true := by simp [P, hb]
        have hall : AllBare (S.takeWhile (P k)) := by
          intro y hy
          cases hyb : bare y.2
          · have hpy := mem_takeWhile_imp (P k) S y hy
            have hk : y.1 = some k := by
              simp only [P, hyb, Bool.false_or, beq_iff_eq] at hpy; exact hpy
            have := h [] e S rfl hb ⟨y, mem_takeWhile_mem _ S y hy, hyb, hk⟩
            simp [Q, this] at hq
          · rfl
        simp only [List.takeWhile, List.dropWhile, hq, hp]
        refine ⟨?_, e :: S.takeWhile (P k), ?_, ?_⟩
        · rw [core_nil, core_cons, if_pos hb, core_allBare _ hall]; rfl
        · intro y hy
          rcases List.mem_cons.mp hy with e' | e'
          · rw [e']; exact hb
          · exact hall y e'
        · show e :: S = (e :: S.takeWhile (P k)) ++ S.dropWhile (P k)
          rw [List.cons_append, JobsRunsFlow.takeWhile_dropWhile]
    · have hp : P k e = true := by
        simp only [P]; rw [show (e.1 == some k) = true from hq, Bool.or_true]
      obtain ⟨ht, B, hB, hd⟩ := forward k S (H_tail k e S h)
      simp only [List.takeWhile, List.dropWhile, hq, hp]
      refine ⟨by rw [core_cons, core_cons, ht], B, hB, hd⟩

theorem core_takeWhile_bare (k : Nat) : ∀ (A B : List (Option Nat × Flow)), AllBare B →
    core ((A ++ B).takeWhile (P k)) = core (A.takeWhile (P k))
  | [], B, hB => by
    have : B.takeWhile (P k) = B := by
      induction B with
      | nil => rfl
      | cons b B ih =>
        have hb := hB b (List.mem_cons_self _ _)
        simp only [List.takeWhile, P, hb, Bool.true_or]
        rw [ih (fun x hx => hB x (List.mem_cons_of_mem _ hx))]
    rw [List.nil_append, this, core_allBare B hB]; rfl
  | e :: A, B, hB => by
    rw [List.cons_append]
    simp only [List.takeWhile]
    cases P k e
    · rfl
    · simp only; rw [core_cons, core_cons, core_takeWhile_bare k A B hB]

/-! ### Items keep their flows together

`CA M`: a flow between two flows of the item `k` is keyed `k`.  The copy's
flows have it when the units of one item are contiguous (`hcont`).
`K2 M`: the same for a bare flow between two flows of `k` with slot ids;
`itemOwners` gives it, and it carries over to the reversed list. -/

def CA (M : List (Option Nat × Flow)) : Prop :=
  ∀ U x V k, M = U ++ x :: V → (∃ a, a ∈ U ∧ a.1 = some k) → (∃ y, y ∈ V ∧ y.1 = some k) → x.1 = some k

def K2 (M : List (Option Nat × Flow)) : Prop :=
  ∀ U x V k, M = U ++ x :: V → bare x.2 = true → (∃ a, a ∈ U ∧ bare a.2 = false ∧ a.1 = some k) →
    (∃ y, y ∈ V ∧ bare y.2 = false ∧ y.1 = some k) → x.1 = some k

theorem K2_of_CA (M : List (Option Nat × Flow)) (h : CA M) : K2 M :=
  fun U x V k hM _ ⟨a, ha, _, hk⟩ ⟨y, hy, _, hyk⟩ => h U x V k hM ⟨a, ha, hk⟩ ⟨y, hy, hyk⟩

theorem mem_reverse' {β : Type} {x : β} : ∀ {l : List β}, x ∈ l → x ∈ l.reverse
  | [], h => h
  | y :: l, h => by
    rw [List.reverse_cons]
    rcases List.mem_cons.mp h with e | e
    · rw [e]; exact mem_append_right' _ (List.mem_cons_self _ _)
    · exact mem_append_left' _ (mem_reverse' e)

theorem K2_reverse (M : List (Option Nat × Flow)) (h : K2 M) : K2 M.reverse := by
  intro U x V k hM hx ⟨a, ha, hab, hak⟩ ⟨y, hy, hyb, hyk⟩
  have e : M = V.reverse ++ x :: U.reverse := by
    rw [← List.reverse_reverse M, hM, List.reverse_append, List.reverse_cons, List.append_assoc]; rfl
  exact h V.reverse x U.reverse k e hx ⟨y, mem_reverse' hy, hyb, hyk⟩ ⟨a, mem_reverse' ha, hab, hak⟩

/-- What follows a flow of `k` with slot ids has the property `H k`. -/
theorem H_of_K2 (k : Nat) (M Pfx S : List (Option Nat × Flow)) (a : Option Nat × Flow) (h : K2 M)
    (hM : M = Pfx ++ a :: S) (ha : bare a.2 = false) (hk : a.1 = some k) : H k S :=
  fun U x V hS hx hy => h (Pfx ++ a :: U) x V k (by rw [hM, hS, List.append_assoc]; rfl) hx
    ⟨a, mem_append_right' Pfx (List.mem_cons_self _ _), ha, hk⟩ hy

theorem split_append {β : Type} (x : β) (V R : List β) : ∀ (B U : List β), B ++ R = U ++ x :: V →
    (∃ V1, B = U ++ x :: V1 ∧ V = V1 ++ R) ∨ (∃ U2, U = B ++ U2 ∧ R = U2 ++ x :: V)
  | [], U, h => .inr ⟨U, rfl, h⟩
  | b :: B, [], h => by
    injection h with h1 h2
    exact .inl ⟨B, by rw [h1]; rfl, h2.symm⟩
  | b :: B, u :: U, h => by
    injection h with h1 h2
    rcases split_append x V R B U h2 with ⟨V1, hB, hV⟩ | ⟨U2, hU, hR⟩
    · exact .inl ⟨V1, by rw [hB, h1]; rfl, hV⟩
    · exact .inr ⟨U2, by rw [hU, h1]; rfl, hR⟩

theorem emit_key (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (i n c : Nat)
    (x : Option Nat × Flow) (h : x ∈ (emit i n c).map (fun f => (keyOf i, f))) : x.1 = keyOf i := by
  obtain ⟨f, _, hf⟩ := List.mem_map.mp h
  rw [← hf]

section
variable (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat)
  (hcont : ∀ a b c key, a < b → b < c → keyOf a = some key → keyOf c = some key → keyOf b = some key)

theorem emitFlows_left : ∀ (cs : List Nat) (s n j k : Nat) (U V : List (Option Nat × Flow)) (x : Option Nat × Flow),
    j < s → keyOf j = some k → emitFlows emit keyOf s n cs = U ++ x :: V → (∃ y, y ∈ V ∧ y.1 = some k) →
      x.1 = some k
  | [], _, _, _, _, U, _, _, _, _, h, _ => by cases U <;> cases h
  | c :: cs, s, n, j, k, U, V, x, hj, hk, h, ⟨y, hy, hyk⟩ => by
    rw [emitFlows] at h
    rcases split_append x V _ _ U h with ⟨V1, hB, hV⟩ | ⟨U2, _, hR⟩
    · have hx : x.1 = keyOf s := emit_key emit keyOf s n c x (by rw [hB]; exact mem_append_right' U (List.mem_cons_self _ _))
      rw [hV] at hy
      rcases JobsRunsFlow.mem_app hy with hy | hy
      · have : y.1 = keyOf s := emit_key emit keyOf s n c y (by
          rw [hB]; exact mem_append_right' U (List.mem_cons_of_mem _ hy))
        rw [hx, ← this, hyk]
      · obtain ⟨jy, h1, _, h3⟩ := emitFlows_keys emit keyOf cs (s + 1) (n + c) y hy
        rw [hx]
        exact hcont j s jy k hj (by omega) hk (by rw [← h3]; exact hyk)
    · exact emitFlows_left cs (s + 1) (n + c) j k U2 V x (by omega) hk hR ⟨y, hy, hyk⟩

/-- The copy's flows keep each item together, when its units do. -/
theorem emitFlows_CA : ∀ (cs : List Nat) (i n : Nat), CA (emitFlows emit keyOf i n cs)
  | [], _, _, U, _, _, _, h, _, _ => by cases U <;> cases h
  | c :: cs, i, n, U, x, V, k, h, ⟨a, ha, hak⟩, hy => by
    rw [emitFlows] at h
    rcases split_append x V _ _ U h with ⟨V1, hB, _⟩ | ⟨U2, hU, hR⟩
    · have hx : x.1 = keyOf i := emit_key emit keyOf i n c x (by rw [hB]; exact mem_append_right' U (List.mem_cons_self _ _))
      have ha' : a.1 = keyOf i := emit_key emit keyOf i n c a (by rw [hB]; exact mem_append_left' _ ha)
      rw [hx, ← ha', hak]
    · rw [hU] at ha
      rcases JobsRunsFlow.mem_app ha with ha | ha
      · have ha' : a.1 = keyOf i := emit_key emit keyOf i n c a ha
        exact emitFlows_left emit keyOf hcont cs (i + 1) (n + c) i k U2 V x (by omega) (by rw [← ha', hak]) hR hy
      · exact emitFlows_CA cs (i + 1) (n + c) U2 x V k hR ⟨a, ha, hak⟩ hy
end

/-! ### The keys `itemOwners` gives

At a flow with slot ids, `itemOwners` keeps the flow's own owner, so the
key is the copy's.  At a bare flow between two flows of `k` with slot ids,
the nearest owners before and after it are of `k` (`CA`), and the flow
inherits the one before it (`fill_inherit`). -/

theorem get?_mid {β : Type} (U : List β) (x : β) (V : List β) : (U ++ x :: V).get? U.length = some x := by
  rw [List.get?_append_right (Nat.le_refl _), Nat.sub_self]; rfl

theorem get?_mem {β : Type} : ∀ (U : List β) (q : Nat) (a : β), U.get? q = some a → a ∈ U
  | [], _, _, h => by cases h
  | u :: U, 0, a, h => by cases h; exact List.mem_cons_self _ _
  | u :: U, q + 1, a, h => List.mem_cons_of_mem _ (get?_mem U q a h)

theorem mem_get? {β : Type} : ∀ (U : List β) (a : β), a ∈ U → ∃ q, q < U.length ∧ U.get? q = some a
  | [], _, h => by cases h
  | u :: U, a, h => by
    rcases List.mem_cons.mp h with e | e
    · exact ⟨0, Nat.succ_pos _, by rw [e]; rfl⟩
    · obtain ⟨q, hq, hg⟩ := mem_get? U a e
      exact ⟨q + 1, by simp only [List.length_cons]; omega, hg⟩

theorem get?_split {β : Type} : ∀ (l : List β) (p : Nat) (x : β), l.get? p = some x →
    ∃ U V, l = U ++ x :: V ∧ U.length = p
  | [], _, _, h => by cases h
  | y :: l, 0, x, h => by cases h; exact ⟨[], l, rfl, rfl⟩
  | y :: l, p + 1, x, h => by
    obtain ⟨U, V, hl, hU⟩ := get?_split l p x h
    exact ⟨y :: U, V, by rw [hl]; rfl, by rw [List.length_cons, hU]⟩

theorem mem_left {β : Type} (U V l : List β) (x a : β) (q : Nat) (hl : l = U ++ x :: V) (hq : q < U.length)
    (h : l.get? q = some a) : a ∈ U := by
  rw [hl, List.get?_append hq] at h; exact get?_mem U q a h

theorem mem_right {β : Type} (U V l : List β) (x a : β) (r : Nat) (hl : l = U ++ x :: V) (hr : U.length < r)
    (h : l.get? r = some a) : a ∈ V := by
  rw [hl, List.get?_append_right (Nat.le_of_lt hr), show r - U.length = (r - U.length - 1) + 1 by omega] at h
  exact get?_mem V _ a h

theorem get?_left {β : Type} (U V : List β) (x a : β) (h : a ∈ U) :
    ∃ q, q < U.length ∧ (U ++ x :: V).get? q = some a := by
  obtain ⟨q, hq, hg⟩ := mem_get? U a h
  exact ⟨q, hq, by rw [List.get?_append hq]; exact hg⟩

theorem get?_right {β : Type} (U V : List β) (x a : β) (h : a ∈ V) :
    ∃ r, U.length < r ∧ (U ++ x :: V).get? r = some a := by
  obtain ⟨q, _, hg⟩ := mem_get? V a h
  refine ⟨U.length + 1 + q, by omega, ?_⟩
  rw [List.get?_append_right (by omega), show U.length + 1 + q - U.length = q + 1 by omega]
  exact hg

theorem get?_zip {β γ : Type} : ∀ (a : List β) (b : List γ) (p : Nat) (x : β × γ), (a.zip b).get? p = some x →
    a.get? p = some x.1 ∧ b.get? p = some x.2
  | [], _, _, _, h => by cases h
  | _ :: _, [], _, _, h => by cases h
  | y :: a, z :: b, 0, x, h => by cases h; exact ⟨rfl, rfl⟩
  | _ :: a, _ :: b, p + 1, x, h => get?_zip a b p x h

theorem zip_get? {β γ : Type} : ∀ (a : List β) (b : List γ) (p : Nat) (x : β) (y : γ),
    a.get? p = some x → b.get? p = some y → (a.zip b).get? p = some (x, y)
  | [], _, _, _, _, h, _ => by cases h
  | _ :: _, [], _, _, _, _, h => by cases h
  | _ :: _, _ :: _, 0, _, _, h1, h2 => by cases h1; cases h2; rfl
  | _ :: a, _ :: b, p + 1, x, y, h1, h2 => zip_get? a b p x y h1 h2

theorem keysOf_length (l : List (Option Nat × Flow)) : (keysOf l).length = l.length := by
  unfold keysOf itemOwners
  rw [List.length_map, mapAccumR_future, length_mapAccumL, length_zipNext, List.length_map]

theorem rekey_length (l : List (Option Nat × Flow)) : (rekey l).length = l.length := by
  unfold rekey
  rw [length_zip_same _ _ (by rw [keysOf_length, List.length_map]), keysOf_length]

/-- The key `itemOwners` gives the flow `p`, from the owners nearest it. -/
theorem key_spec (l : List (Option Nat × Flow)) (p : Nat) (hp : p < l.length) :
    ∃ e pv nx, l.get? p = some e ∧ (keysOf l).get? p = some ((fill id pv (rawOf e, nx)).2.bind id) ∧
      PrevOK none (l.map rawOf) p pv ∧ NextOK (l.map rawOf) p nx := by
  obtain ⟨u, pv, nx, hu, ho, hpv, hnx⟩ := owners_spec (id : Option Nat → Option Nat) (l.map rawOf) none p
    (by rw [List.length_map]; exact hp)
  rw [List.get?_map] at hu
  cases he : l.get? p with
  | none => rw [he] at hu; cases hu
  | some e =>
    rw [he] at hu
    cases hu
    refine ⟨e, pv, nx, rfl, ?_, hpv, hnx⟩
    unfold keysOf
    rw [List.get?_map]
    have : itemOwners id (l.map rawOf) = (mapAccumL (fill id) none (zipNext (l.map rawOf))).2 := by
      simp only [itemOwners, mapAccumR_future]
    rw [this, ho]; rfl

theorem rekey_get? (l : List (Option Nat × Flow)) (p : Nat) (x : Option Nat × Flow) (h : (rekey l).get? p = some x) :
    ∃ e pv nx, l.get? p = some e ∧ x = ((fill id pv (rawOf e, nx)).2.bind id, e.2) ∧
      PrevOK none (l.map rawOf) p pv ∧ NextOK (l.map rawOf) p nx := by
  obtain ⟨h1, h2⟩ := get?_zip _ _ p x h
  have hp : p < l.length := by
    have := lt_of_get?_some _ p _ h2; rw [List.length_map] at this; exact this
  obtain ⟨e, pv, nx, he, hk, hpv, hnx⟩ := key_spec l p hp
  rw [List.get?_map, he] at h2
  rw [hk] at h1
  exact ⟨e, pv, nx, he, Prod.ext (Option.some.inj h1).symm (Option.some.inj h2).symm, hpv, hnx⟩

theorem fill_own (k : Option Nat) (pv nx : Option (Option Nat)) : (fill id pv (some k, nx)).2.bind id = k := by
  cases k <;> simp [fill]

/-- At a flow with slot ids, the key `itemOwners` gives is the copy's. -/
theorem rekey_own (e : Option Nat × Flow) (pv nx : Option (Option Nat)) (h : bare e.2 = false) :
    (fill id pv (rawOf e, nx)).2.bind id = e.1 := by
  simp only [rawOf, h]; exact fill_own e.1 pv nx

theorem agree_of_get? : ∀ (l l' : List (Option Nat × Flow)), l.length = l'.length →
    (∀ p e e', l.get? p = some e → l'.get? p = some e' → e.2 = e'.2 ∧ (bare e.2 = false → e.1 = e'.1)) → Agree l l'
  | [], [], _, _ => trivial
  | e :: l, e' :: l', hl, h => by
    obtain ⟨h2, h1⟩ := h 0 e e' rfl rfl
    exact ⟨h2, h1, agree_of_get? l l' (by simpa using hl) (fun p x x' hx hx' => h (p + 1) x x' hx hx')⟩
  | [], _ :: _, hl, _ => by cases hl
  | _ :: _, [], hl, _ => by cases hl

/-- The copy's flows and those keyed as `itemOwners` keys them agree. -/
theorem agree_rekey (l : List (Option Nat × Flow)) : Agree l (rekey l) := by
  refine agree_of_get? l (rekey l) (rekey_length l).symm (fun p e e' he he' => ?_)
  obtain ⟨e0, pv, nx, h0, hx, _, _⟩ := rekey_get? l p e' he'
  rw [he] at h0; cases h0
  rw [hx]
  exact ⟨rfl, fun hb => (rekey_own e pv nx hb).symm⟩

theorem rawOf_some (e : Option Nat × Flow) (w : Option Nat) (h : rawOf e = some w) : bare e.2 = false ∧ w = e.1 := by
  unfold rawOf at h
  cases hb : bare e.2 <;> simp [hb] at h
  exact ⟨rfl, h.symm⟩

theorem raw_get? (l : List (Option Nat × Flow)) (j : Nat) (w : Option (Option Nat))
    (h : (l.map rawOf).get? j = some w) : ∃ e, l.get? j = some e ∧ w = rawOf e := by
  rw [List.get?_map] at h
  cases he : l.get? j with
  | none => rw [he] at h; cases h
  | some e => rw [he] at h; cases h; exact ⟨e, rfl, rfl⟩

theorem raw_of_get? (l : List (Option Nat × Flow)) (j : Nat) (e : Option Nat × Flow) (h : l.get? j = some e) :
    (l.map rawOf).get? j = some (rawOf e) := by
  rw [List.get?_map, h]; rfl

/-- `itemOwners` keeps each item together around its bare flows. -/
theorem K2_rekey (l : List (Option Nat × Flow)) (hc : CA l) : K2 (rekey l) := by
  intro U x V k hM hx ⟨a, ha, hab, hak⟩ ⟨y, hy, hyb, hyk⟩
  have hp : (rekey l).get? U.length = some x := by rw [hM]; exact get?_mid U x V
  obtain ⟨q, hq, hga⟩ := get?_left U V x a ha
  obtain ⟨r, hr, hgy⟩ := get?_right U V x y hy
  rw [← hM] at hga hgy
  obtain ⟨ex, pv, nx, _, hxe, hpv, hnx⟩ := rekey_get? l _ x hp
  obtain ⟨ea, _, _, hea, hae, _, _⟩ := rekey_get? l _ a hga
  obtain ⟨ey, _, _, hey, hye, _, _⟩ := rekey_get? l _ y hgy
  have hxb : bare ex.2 = true := by rw [hxe] at hx; exact hx
  have hab' : bare ea.2 = false := by rw [hae] at hab; exact hab
  have hyb' : bare ey.2 = false := by rw [hye] at hyb; exact hyb
  have hak' : ea.1 = some k := by rw [hae, rekey_own ea _ _ hab'] at hak; exact hak
  have hyk' : ey.1 = some k := by rw [hye, rekey_own ey _ _ hyb'] at hyk; exact hyk
  have hra : (l.map rawOf).get? q = some (some (some k)) := by
    rw [raw_of_get? l q ea hea]; simp [rawOf, hab', hak']
  have hry : (l.map rawOf).get? r = some (some (some k)) := by
    rw [raw_of_get? l r ey hey]; simp [rawOf, hyb', hyk']
  -- the owner before the flow is of `k`
  have hP : pv = some (some k) := by
    rcases pv with _ | w
    · have := (hpv.2 rfl).2 q hq; rw [hra] at this; cases this
    · rcases hpv.1 w rfl with ⟨p0, hp0, hg0, hbt⟩ | ⟨hs, _⟩
      · obtain ⟨e0, he0, hw0⟩ := raw_get? l p0 _ hg0
        obtain ⟨hb0, hw⟩ := rawOf_some e0 w hw0.symm
        have hqp : q ≤ p0 := by
          cases Nat.lt_or_ge p0 q with
          | inl hlt => have := hbt q hlt hq; rw [hra] at this; cases this
          | inr h => exact h
        rw [hw]
        cases Nat.eq_or_lt_of_le hqp with
        | inl heq => subst heq; rw [hea] at he0; cases he0; rw [hak']
        | inr hlt =>
          obtain ⟨U0, V0, hl0, hU0⟩ := get?_split l p0 e0 he0
          rw [hc U0 e0 V0 k hl0 ⟨ea, mem_left U0 V0 l e0 ea q hl0 (by omega) hea, hak'⟩
            ⟨ey, mem_right U0 V0 l e0 ey r hl0 (by omega) hey, hyk'⟩]
      · cases hs
  -- and so is the owner after it
  have hN : nx = some (some k) := by
    rcases nx with _ | w
    · exact absurd hry (hnx.2 rfl r (some k) hr)
    · obtain ⟨r0, hr0, hg0, hbt⟩ := hnx.1 w rfl
      obtain ⟨e0, he0, hw0⟩ := raw_get? l r0 _ hg0
      obtain ⟨hb0, hw⟩ := rawOf_some e0 w hw0.symm
      have hrr : r0 ≤ r := by
        cases Nat.lt_or_ge r r0 with
        | inl hlt => have := hbt r hr hlt; rw [hry] at this; cases this
        | inr h => exact h
      rw [hw]
      cases Nat.eq_or_lt_of_le hrr with
      | inl heq => subst heq; rw [hey] at he0; cases he0; rw [hyk']
      | inr hlt =>
        obtain ⟨U0, V0, hl0, hU0⟩ := get?_split l r0 e0 he0
        rw [hc U0 e0 V0 k hl0 ⟨ea, mem_left U0 V0 l e0 ea q hl0 (by omega) hea, hak'⟩
          ⟨ey, mem_right U0 V0 l e0 ey r hl0 (by omega) hey, hyk'⟩]
  have hraw : rawOf ex = none := by simp [rawOf, hxb]
  rw [hxe, hraw, hP, hN]
  exact fill_inherit k

/-! ### What the loop reads, under either key

`afterOn`, `remainingOn`, `beforeOn` and `atOn` are `afterPrior`,
`remainingKeyed`, `before` and `atJob` of `causalFreeFlow` on any keyed
flows: the copy's (`FlowModel.flow`) or those keyed as `itemOwners` keys
them (`rekey`). -/

def afterOn (M : List (Option Nat × Flow)) (first : Nat → Nat) : Option Nat → List (Option Nat × Flow)
  | none => M
  | some p => afterWrapped (first p) M

def remainingOn (M : List (Option Nat × Flow)) (first : Nat → Nat) (prior done : Option Nat) :
    List (Option Nat × Flow) :=
  match done with
  | none => afterOn M first prior
  | some key => (afterOn M first prior).dropWhile (Q key)

def beforeOn (M : List (Option Nat × Flow)) (first : Nat → Nat) (prior done : Option Nat) (job : Nat) :
    List (Option Nat × Flow) :=
  (remainingOn M first prior done).takeWhile (fun e => !isWrappedAt (first job) e.2)

def atOn (M : List (Option Nat × Flow)) (first : Nat → Nat) (prior done : Option Nat) (job : Nat) :
    List (Option Nat × Flow) :=
  atJob (first job) (remainingOn M first prior done)

theorem remaining_on {α : Type} (m : JobsRunsFlow.FlowModel α) (t : Nat → Option α) (prior done : Option Nat) :
    m.remaining t prior done = remainingOn (m.flow t) (m.firstOf t) prior done := by
  cases prior <;> cases done <;> rfl

/-- Two lists of keyed flows that differ by bare flows at their starts and
    otherwise agree. -/
def Rel (S S' : List (Option Nat × Flow)) : Prop :=
  ∃ B B' Z Z', S = B ++ Z ∧ S' = B' ++ Z' ∧ AllBare B ∧ AllBare B' ∧ Agree Z Z'

theorem rel_core (S S' : List (Option Nat × Flow)) (h : Rel S S') : core S = core S' := by
  obtain ⟨B, B', Z, Z', hS, hS', hB, hB', hZ⟩ := h
  rw [hS, hS', core_append, core_append, core_allBare B hB, core_allBare B' hB', agree_core Z Z' hZ]

theorem not_wrapped_bare (x : Nat) (e : Option Nat × Flow) (h : bare e.2 = true) :
    (fun e : Option Nat × Flow => !isWrappedAt x e.2) e = true := by
  cases hw : isWrappedAt x e.2
  · simp [hw]
  · rw [wrapped_not_bare x e.2 hw] at h; cases h

theorem rel_before (x : Nat) (S S' : List (Option Nat × Flow)) (h : Rel S S') :
    Rel (S.takeWhile (fun e => !isWrappedAt x e.2)) (S'.takeWhile (fun e => !isWrappedAt x e.2)) := by
  obtain ⟨B, B', Z, Z', hS, hS', hB, hB', hZ⟩ := h
  refine ⟨B, B', _, _, ?_, ?_, hB, hB', (agree_flowWhile (fun f => !isWrappedAt x f) Z Z' hZ).1⟩
  · rw [hS, takeWhile_append_all _ _ _ (fun e he => not_wrapped_bare x e (hB e he))]
  · rw [hS', takeWhile_append_all _ _ _ (fun e he => not_wrapped_bare x e (hB' e he))]

/-- After a flow of `k` with slot ids, as `afterWrapped` leaves it. -/
theorem H_after (k x : Nat) (M : List (Option Nat × Flow)) (y : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hK : K2 M) (hd : M.dropWhile (fun e => !isWrappedAt x e.2) = y :: more) (hy : bare y.2 = false)
    (hk : y.1 = some k) : H k (afterWrapped x M) := by
  have hM : M = M.takeWhile (fun e => !isWrappedAt x e.2) ++ y :: more := by
    rw [← hd, JobsRunsFlow.takeWhile_dropWhile]
  have hm := H_of_K2 k M _ more y hK hM hy hk
  unfold afterWrapped
  rw [hd]
  cases more with
  | nil => intro U _ _ hS; cases U <;> cases hS
  | cons e more =>
    show H k (if isContinued e.2 then more else e :: more)
    cases isContinued e.2
    · exact hm
    · exact H_tail k e more hm

/-- The figure `p` of the copy: its `FWrapped` keyed by its unit. -/
theorem anchor {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok) (t : Nat → Option α) (p : Nat) (hp : m.Wr p) :
    ∃ y more, (m.flow t).dropWhile (fun e => !isWrappedAt (m.firstOf t p) e.2) = y :: more ∧
      bare y.2 = false ∧ y.1 = m.keyOf p := by
  have hd := (m.locate_flow ok t p hp).2
  obtain ⟨y, more, hy, hw, hk⟩ := m.wrapped_head ok t p hp (m.firstOf t p) ((m.counts t).drop p)
    (JobsRunsFlow.FlowModel.drop_ne_nil _ _ (m.lt_counts p hp t)) (m.counts_pos p hp t)
  exact ⟨y, more, by rw [hd, hy], wrapped_not_bare _ _ hw, hk⟩

theorem anchor_agree (x : Nat) (M M' : List (Option Nat × Flow)) (h : Agree M M') (y : Option Nat × Flow)
    (more : List (Option Nat × Flow)) (hd : M.dropWhile (fun e => !isWrappedAt x e.2) = y :: more)
    (hy : bare y.2 = false) :
    ∃ y' more', M'.dropWhile (fun e => !isWrappedAt x e.2) = y' :: more' ∧ y'.2 = y.2 ∧ y'.1 = y.1 ∧
      Agree more more' := by
  have ha := (agree_flowWhile (fun f => !isWrappedAt x f) M M' h).2
  rw [hd] at ha
  generalize M'.dropWhile (fun e => !isWrappedAt x e.2) = D at ha ⊢
  match D, ha with
  | y' :: more', ⟨h2, h1, hm⟩ => exact ⟨y', more', rfl, h2.symm, (h1 hy).symm, hm⟩


theorem allBare_reverse (B : List (Option Nat × Flow)) (h : AllBare B) : AllBare B.reverse := by
  intro e he
  have := mem_reverse' he
  rw [List.reverse_reverse] at this
  exact h e this

/-- `inside` of the flows before a flow of `k` with slot ids: the flows with
    slot ids of the run of bare flows and flows of `k` at their end. -/
theorem core_inside_side (k : Nat) (M Pf B T more : List (Option Nat × Flow)) (w : Option Nat × Flow) (hK : K2 M)
    (hM : M = Pf ++ (B ++ (T ++ w :: more))) (hB : AllBare B) (hw : bare w.2 = false) (hwk : w.1 = some k) :
    core (inside k (B ++ T)) = (core (T.reverse.takeWhile (P k))).reverse := by
  have hr : M.reverse = more.reverse ++ w :: ((T.reverse ++ B.reverse) ++ Pf.reverse) := by
    rw [hM]; simp only [List.reverse_append, List.reverse_cons, List.append_assoc]; rfl
  have hH := H_prefix k _ _ (H_of_K2 k M.reverse more.reverse _ w (K2_reverse M hK) hr hw hwk)
  show core ((B ++ T).reverse.takeWhile (Q k)).reverse = _
  rw [core_reverse, List.reverse_append, (forward k _ hH).1, core_takeWhile_bare k _ _ (allBare_reverse B hB)]

/-! ### On any keyed flows whose items keep together

The arguments below read of the keyed flows `M` only that each item keeps
its flows together (`CA M`), that a finished item and the item of a figure
are those of a flow with slot ids (the anchor), and the first flow at the
figure.  The keys of `M` need not be the copy's (`FlowModel.flow`): they may
be golem-typeset's owners, such as the paragraph beside a figure that owns
its `FContinued`. -/

/-- `remainingKeyed` keyed by `itemOwners` over `M` differs from it only by
    bare flows at its start, when a finished item is that of a flow with slot
    ids at the figure `prior`. -/
theorem rel_remaining_of (M : List (Option Nat × Flow)) (first : Nat → Nat) (hca : CA M) (prior done : Option Nat)
    (hanc : ∀ key, done = some key → ∃ p y more, prior = some p ∧
      M.dropWhile (fun e => !isWrappedAt (first p) e.2) = y :: more ∧ bare y.2 = false ∧ y.1 = some key) :
    Rel (remainingOn M first prior done) (remainingOn (rekey M) first prior done) := by
  have hag := agree_rekey M
  have ha : Agree (afterOn M first prior) (afterOn (rekey M) first prior) := by
    cases prior with
    | none => exact hag
    | some p => exact agree_afterWrapped _ _ _ hag
  cases done with
  | none => exact ⟨[], [], _, _, rfl, rfl, (fun _ h => by cases h), (fun _ h => by cases h), ha⟩
  | some key =>
    obtain ⟨p, y, more, hpr, hy, hyb, hyk⟩ := hanc key rfl
    subst hpr
    obtain ⟨y', more', hy', h2, h1, _⟩ := anchor_agree _ _ _ hag y more hy hyb
    have hL := H_after key _ _ y more (K2_of_CA _ hca) hy hyb hyk
    have hR := H_after key _ _ y' more' (K2_rekey _ hca) hy' (by rw [h2]; exact hyb) (by rw [h1, hyk])
    obtain ⟨_, B, hB, hdB⟩ := forward key _ hL
    obtain ⟨_, B', hB', hdB'⟩ := forward key _ hR
    exact ⟨B, B', _, _, hdB, hdB', hB, hB', (agree_P key _ _ ha).2⟩

/-- The rest of an item after a flow with slot ids of it at `x` has the same
    flows with slot ids under either key. -/
theorem core_rest_of (M : List (Option Nat × Flow)) (hca : CA M) (key x : Nat) (y : Option Nat × Flow)
    (more : List (Option Nat × Flow)) (hy : M.dropWhile (fun e => !isWrappedAt x e.2) = y :: more)
    (hyb : bare y.2 = false) (hyk : y.1 = some key) :
    core ((afterWrapped x M).takeWhile (Q key)) = core ((afterWrapped x (rekey M)).takeWhile (Q key)) := by
  have hag := agree_rekey M
  obtain ⟨y', more', hy', h2, h1, _⟩ := anchor_agree _ _ _ hag y more hy hyb
  have hL := H_after key _ _ y more (K2_of_CA _ hca) hy hyb hyk
  have hR := H_after key _ _ y' more' (K2_rekey _ hca) hy' (by rw [h2]; exact hyb) (by rw [h1, hyk])
  rw [(forward key _ hL).1, (forward key _ hR).1]
  exact agree_core _ _ (agree_P key _ _ (agree_afterWrapped _ _ _ hag)).1

theorem remainingOn_suffix (M : List (Option Nat × Flow)) (first : Nat → Nat) (prior done : Option Nat) :
    ∃ P, M = P ++ remainingOn M first prior done := by
  have ha : ∃ P, M = P ++ afterOn M first prior := by
    cases prior with
    | none => exact ⟨[], rfl⟩
    | some p => exact JobsRunsFlow.FlowModel.afterWrapped_suffix _ _
  obtain ⟨P, hP⟩ := ha
  cases done with
  | none => exact ⟨P, hP⟩
  | some key =>
    refine ⟨P ++ (afterOn M first prior).takeWhile (Q key), ?_⟩
    show M = P ++ (afterOn M first prior).takeWhile (Q key) ++ (afterOn M first prior).dropWhile (Q key)
    rw [List.append_assoc, JobsRunsFlow.takeWhile_dropWhile]; exact hP

/-- Before a figure at `x` whose first flow is of the item `key`: the flows
    before it, its `inside` and its `outside` have the same flows with slot
    ids under either key, and the first flow at the figure has the same key. -/
theorem core_inside_of (M : List (Option Nat × Flow)) (first : Nat → Nat) (hca : CA M) (prior done : Option Nat)
    (hanc : ∀ key, done = some key → ∃ p y more, prior = some p ∧
      M.dropWhile (fun e => !isWrappedAt (first p) e.2) = y :: more ∧ bare y.2 = false ∧ y.1 = some key)
    (x key : Nat) (w : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hw : atJob x (remainingOn M first prior done) = w :: more) (hwk : w.1 = some key) :
    core ((remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2)) =
        core ((remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2)) ∧
      core (inside key ((remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2))) =
        core (inside key ((remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2))) ∧
      core (outside key ((remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2))) =
        core (outside key ((remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2))) := by
  obtain ⟨BL, BR, ZL, ZR, hSL, hSR, hBL, hBR, hZ⟩ := rel_remaining_of M first hca prior done hanc
  have nw : ∀ B : List (Option Nat × Flow), AllBare B → ∀ e, e ∈ B →
      (fun e : Option Nat × Flow => !isWrappedAt x e.2) e = true :=
    fun B hB e he => not_wrapped_bare _ e (hB e he)
  have hwL : ZL.dropWhile (fun e => !isWrappedAt x e.2) = w :: more := by
    unfold atJob at hw; rw [hSL, dropWhile_append_all _ _ _ (nw BL hBL)] at hw; exact hw
  have hwb : bare w.2 = false := by
    apply wrapped_not_bare x
    simpa using JobsRunsFlow.FlowModel.dropWhile_head _ ZL w more hwL
  obtain ⟨w', more', hwR, h2, h1, _⟩ := anchor_agree _ _ _ hZ w more hwL hwb
  have hXL : (remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2) =
      BL ++ ZL.takeWhile (fun e => !isWrappedAt x e.2) := by
    rw [hSL, takeWhile_append_all _ _ _ (nw BL hBL)]
  have hXR : (remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2) =
      BR ++ ZR.takeWhile (fun e => !isWrappedAt x e.2) := by
    rw [hSR, takeWhile_append_all _ _ _ (nw BR hBR)]
  have hTL : ZL = ZL.takeWhile (fun e => !isWrappedAt x e.2) ++ w :: more := by
    rw [← hwL, JobsRunsFlow.takeWhile_dropWhile]
  have hTR : ZR = ZR.takeWhile (fun e => !isWrappedAt x e.2) ++ w' :: more' := by
    rw [← hwR, JobsRunsFlow.takeWhile_dropWhile]
  have hT := (agree_flowWhile (fun f => !isWrappedAt x f) ZL ZR hZ).1
  obtain ⟨PL, hPL⟩ := remainingOn_suffix M first prior done
  obtain ⟨PR, hPR⟩ := remainingOn_suffix (rekey M) first prior done
  have hiL := core_inside_side key M PL BL _ more w (K2_of_CA _ hca) (by rw [hPL, hSL, ← hTL]) hBL hwb hwk
  have hiR := core_inside_side key (rekey M) PR BR _ more' w' (K2_rekey _ hca)
    (by rw [hPR, hSR, ← hTR]) hBR (by rw [h2]; exact hwb) (by rw [h1, hwk])
  have hX : core ((remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2)) =
      core ((remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2)) := by
    rw [hXL, hXR, core_append, core_append, core_allBare BL hBL, core_allBare BR hBR, agree_core _ _ hT]
  have hin : core (inside key ((remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2))) =
      core (inside key ((remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2))) := by
    rw [hXL, hXR, hiL, hiR, agree_core _ _ (agree_P key _ _ (agree_reverse _ _ hT)).1]
  refine ⟨hX, hin, ?_⟩
  have e1 := congrArg core (JobsRunsFlow.FlowModel.outside_inside key
    ((remainingOn M first prior done).takeWhile (fun e => !isWrappedAt x e.2)))
  have e2 := congrArg core (JobsRunsFlow.FlowModel.outside_inside key
    ((remainingOn (rekey M) first prior done).takeWhile (fun e => !isWrappedAt x e.2)))
  rw [core_append] at e1 e2
  rw [hX, ← e2, hin] at e1
  exact List.append_cancel_right e1

/-- The first flow at a figure at `x` has the same key under either key,
    when it has slot ids. -/
theorem heads_of (M : List (Option Nat × Flow)) (first : Nat → Nat) (hca : CA M) (prior done : Option Nat)
    (hanc : ∀ key, done = some key → ∃ p y more, prior = some p ∧
      M.dropWhile (fun e => !isWrappedAt (first p) e.2) = y :: more ∧ bare y.2 = false ∧ y.1 = some key)
    (x : Nat) (w : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hw : atJob x (remainingOn M first prior done) = w :: more) :
    ∃ w' more', atJob x (remainingOn (rekey M) first prior done) = w' :: more' ∧ w'.1 = w.1 := by
  obtain ⟨BL, BR, ZL, ZR, hSL, hSR, hBL, hBR, hZ⟩ := rel_remaining_of M first hca prior done hanc
  have nw : ∀ B : List (Option Nat × Flow), AllBare B → ∀ e, e ∈ B →
      (fun e : Option Nat × Flow => !isWrappedAt x e.2) e = true :=
    fun B hB e he => not_wrapped_bare _ e (hB e he)
  have hwL : ZL.dropWhile (fun e => !isWrappedAt x e.2) = w :: more := by
    unfold atJob at hw; rw [hSL, dropWhile_append_all _ _ _ (nw BL hBL)] at hw; exact hw
  have hwb : bare w.2 = false := by
    apply wrapped_not_bare x
    simpa using JobsRunsFlow.FlowModel.dropWhile_head _ ZL w more hwL
  obtain ⟨w', more', hwR, _, h1, _⟩ := anchor_agree _ _ _ hZ w more hwL hwb
  refine ⟨w', more', ?_, h1⟩
  unfold atJob; rw [hSR, dropWhile_append_all _ _ _ (nw BR hBR)]; exact hwR

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok)
  (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
  (t : Nat → Option α)

theorem flow_CA : CA (m.flow t) := emitFlows_CA (m.emit t) m.keyOf hcont (m.counts t) 0 m.next
/-- The anchor of a finished item in the copy's flows: the `FWrapped` of
    the figure `prior`, whose item it is. -/
theorem anchors (prior done : Option Nat) (hp : ∀ p, prior = some p → m.Wr p)
    (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    ∀ key, done = some key → ∃ p y more, prior = some p ∧
      (m.flow t).dropWhile (fun e => !isWrappedAt (m.firstOf t p) e.2) = y :: more ∧ bare y.2 = false ∧
        y.1 = some key := by
  intro key hk
  obtain ⟨p, hpr, hkp⟩ := hd key hk
  obtain ⟨y, more, hy, hyb, hyk⟩ := anchor m ok t p (hp p hpr)
  exact ⟨p, y, more, hpr, hy, hyb, by rw [hyk, hkp]⟩

/-- `remainingKeyed` under the key of `itemOwners` differs from the copy's
    only by bare flows at its start, when a finished item `done` is the
    item of the figure `prior`. -/
theorem rel_remaining (prior done : Option Nat) (hp : ∀ p, prior = some p → m.Wr p)
    (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    Rel (remainingOn (m.flow t) (m.firstOf t) prior done) (remainingOn (rekey (m.flow t)) (m.firstOf t) prior done) :=
  rel_remaining_of _ _ (flow_CA m hcont t) prior done (anchors m ok t prior done hp hd)

/-- The rest of an item after its figure `prior` has the same flows with
    slot ids under either key. -/
theorem core_rest (key prior : Nat) (hp : m.Wr prior) (hk : m.keyOf prior = some key) :
    core ((remainingOn (m.flow t) (m.firstOf t) (some prior) none).takeWhile (Q key)) =
      core ((remainingOn (rekey (m.flow t)) (m.firstOf t) (some prior) none).takeWhile (Q key)) := by
  obtain ⟨y, more, hy, hyb, hyk⟩ := anchor m ok t prior hp
  exact core_rest_of _ (flow_CA m hcont t) key _ y more hy hyb (by rw [hyk, hk])

/-- Before a figure of the item `key`: the flows the run places with it
    (`inside`) and those placed before the item (`outside`) have the same
    flows with slot ids under either key, and the first flow at the figure
    has the same key. -/
theorem core_inside (prior done : Option Nat) (job key : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k)
    (hdone : ∀ k, done = some k → ∃ p, prior = some p ∧ m.keyOf p = some k) (hk : m.keyOf job = some key) :
    core (inside key (beforeOn (m.flow t) (m.firstOf t) prior done job)) =
        core (inside key (beforeOn (rekey (m.flow t)) (m.firstOf t) prior done job)) ∧
      core (outside key (beforeOn (m.flow t) (m.firstOf t) prior done job)) =
        core (outside key (beforeOn (rekey (m.flow t)) (m.firstOf t) prior done job)) := by
  obtain ⟨w, more, hw, hwk⟩ := JobsRunsInputs.FlowModel.head_remaining m ok t prior done job hj hp hd
  rw [remaining_on] at hw
  exact (core_inside_of _ _ (flow_CA m hcont t) prior done (anchors m ok t prior done (fun p h => (hp p h).1) hdone)
    _ key w more hw (by rw [hwk, hk])).2

/-- The first flow at a figure has the same key under either key: it is the
    figure's `FWrapped`, which has slot ids. -/
theorem heads (prior done : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k)
    (hdone : ∀ k, done = some k → ∃ p, prior = some p ∧ m.keyOf p = some k) :
    ∃ w more w' more', atOn (m.flow t) (m.firstOf t) prior done job = w :: more ∧
      atOn (rekey (m.flow t)) (m.firstOf t) prior done job = w' :: more' ∧ w'.1 = w.1 ∧ w.1 = m.keyOf job := by
  obtain ⟨w, more, hw, hwk⟩ := JobsRunsInputs.FlowModel.head_remaining m ok t prior done job hj hp hd
  rw [remaining_on] at hw
  obtain ⟨w', more', hw', h1⟩ := heads_of _ _ (flow_CA m hcont t) prior done
    (anchors m ok t prior done (fun p h => (hp p h).1) hdone) _ w more hw
  exact ⟨w, more, w', more', hw, hw', h1, hwk⟩

theorem keyAt_head (r : Bool) (y y' : Option Nat × Flow) (a b : List (Option Nat × Flow)) (h : y'.1 = y.1) :
    keyAt r (y' :: b) = keyAt r (y :: a) := by
  rcases y with ⟨k, f⟩; rcases y' with ⟨k', f'⟩
  simp only at h; subst h
  cases r <;> cases k' <;> rfl

theorem nextIn_head (key : Nat) (y y' : Option Nat × Flow) (a b : List (Option Nat × Flow)) (h : y'.1 = y.1) :
    nextIn key (y' :: b) = nextIn key (y :: a) := by
  rcases y with ⟨k, f⟩; rcases y' with ⟨k', f'⟩
  simp only at h; subst h
  cases k' <;> rfl

/-- `jobsFrom` reads the same item of a figure under the key of
    `itemOwners` as the copy: `itemOfC`. -/
theorem root_adr0352_i5_owners_keyAt (retaining : Bool) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : m.G prior done (job :: later)) (hdone : ∀ k, done = some k → ∃ p, prior = some p ∧ m.keyOf p = some k) :
    keyAt retaining (atOn (rekey (m.flow t)) (m.firstOf t) prior done job) = itemOfC retaining m.keyOf job := by
  have hA := JobsRunsInputs.FlowModel.root_adr0352_i5_inputs_keyAt m ok retaining t prior done job later g
  rw [remaining_on] at hA
  obtain ⟨_, hwp, hjs⟩ := g
  obtain ⟨hw, hlt, hd⟩ := hjs job (List.mem_cons_self _ _)
  obtain ⟨w, more, w', more', hL, hR, h1, _⟩ := heads m ok hcont t prior done job hw
    (fun p hp' => ⟨hwp p hp', hlt p hp'⟩) hd hdone
  rw [hR, keyAt_head retaining w w' more more' h1, ← hL]
  exact hA

/-- `itemJobs` takes the same next figure into the item under the key of
    `itemOwners` as the copy. -/
theorem root_adr0352_i5_owners_nextIn (key prior next : Nat) (hp : m.Wr prior) (hn : m.Wr next) (hlt : prior < next) :
    nextIn key (atOn (rekey (m.flow t)) (m.firstOf t) (some prior) none next) = true ↔
      itemOfC true m.keyOf next = some key := by
  obtain ⟨w, more, w', more', hL, hR, h1, _⟩ := heads m ok hcont t (some prior) none next hn
    (fun p hp' => by cases hp'; exact ⟨hp, hlt⟩) (fun _ h => by cases h) (fun _ h => by cases h)
  rw [hR, nextIn_head key w w' more more' h1, ← hL]
  have := JobsRunsInputs.FlowModel.root_adr0352_i5_inputs_nextIn m ok t key prior next hp hn hlt
  rw [remaining_on] at this
  exact this

/-- Equal flows with slot ids: equal lines and figures. -/
theorem content_of_core (S S' : List (Option Nat × Flow)) (h : core S = core S') :
    textOf S = textOf S' ∧ sourceFigs (S.map Prod.snd) = sourceFigs (S'.map Prod.snd) := by
  rw [← textOf_core, ← textOf_core, ← figs_core, ← figs_core, h]; exact ⟨rfl, rfl⟩

/-- `remainingKeyed` under the key of `itemOwners` has the copy's lines and
    figures, when a finished item is the item of the figure before it. -/
theorem root_adr0352_i5_owners_remaining (prior done : Option Nat) (hp : ∀ p, prior = some p → m.Wr p)
    (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    textOf (remainingOn (rekey (m.flow t)) (m.firstOf t) prior done) = textOf (m.remaining t prior done) ∧
      sourceFigs ((remainingOn (rekey (m.flow t)) (m.firstOf t) prior done).map Prod.snd) =
        sourceFigs ((m.remaining t prior done).map Prod.snd) := by
  rw [remaining_on]
  exact content_of_core _ _ (rel_core _ _ (rel_remaining m ok hcont t prior done hp hd)).symm

/-- The rest of an item under the key of `itemOwners` has the copy's lines
    and figures. -/
theorem root_adr0352_i5_owners_rest (key prior : Nat) (hp : m.Wr prior) (hk : m.keyOf prior = some key) :
    textOf ((remainingOn (rekey (m.flow t)) (m.firstOf t) (some prior) none).takeWhile (Q key)) =
        sourceText (m.rest t key prior) ∧
      sourceFigs (((remainingOn (rekey (m.flow t)) (m.firstOf t) (some prior) none).takeWhile (Q key)).map Prod.snd) =
        sourceFigs (m.rest t key prior) :=
  content_of_core _ _ (core_rest m ok hcont t key prior hp hk).symm

/-- Before a figure, under the key of `itemOwners`: the flows before it,
    those of its item (`inside`) and those before the item (`outside`) have
    the copy's lines and figures. -/
theorem root_adr0352_i5_owners_before (prior done : Option Nat) (job key : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k)
    (hdone : ∀ k, done = some k → ∃ p, prior = some p ∧ m.keyOf p = some k) :
    textOf (beforeOn (rekey (m.flow t)) (m.firstOf t) prior done job) = textOf (m.beforeJob t prior done job) ∧
      sourceFigs ((beforeOn (rekey (m.flow t)) (m.firstOf t) prior done job).map Prod.snd) =
        sourceFigs ((m.beforeJob t prior done job).map Prod.snd) ∧
      (m.keyOf job = some key →
        textOf (inside key (beforeOn (rekey (m.flow t)) (m.firstOf t) prior done job)) =
            textOf (inside key (m.beforeJob t prior done job)) ∧
          textOf (outside key (beforeOn (rekey (m.flow t)) (m.firstOf t) prior done job)) =
            textOf (outside key (m.beforeJob t prior done job))) := by
  have hb : m.beforeJob t prior done job = beforeOn (m.flow t) (m.firstOf t) prior done job := by
    unfold JobsRunsFlow.FlowModel.beforeJob beforeOn; rw [remaining_on]
  rw [hb]
  have hr := rel_before (m.firstOf t job) _ _ (rel_remaining m ok hcont t prior done (fun p h => (hp p h).1) hdone)
  obtain ⟨h1, h2⟩ := content_of_core _ _ (rel_core _ _ hr).symm
  refine ⟨h1, h2, fun hk => ?_⟩
  obtain ⟨hi, ho⟩ := core_inside m ok hcont t prior done job key hj hp hd hdone hk
  exact ⟨(content_of_core _ _ hi.symm).1, (content_of_core _ _ ho.symm).1⟩

end

end JobsRunsOwners
