/-
root ADR 0670 の第二段: 補題と結論の証明が使う補助の事実。

指示者が承認した命題 (LineBreaking.lean の L と C) の外にある。
Lean 4.7.0 の core にないリストの事実と、モデルの関数の一歩ずつの性質を置く。
承認した補題が使う予定の先にない事実は、ここから直接使う。
-/
import LineBreakingModel

namespace LineBreaking

/-! ## リスト -/

theorem mem_append_iff {α : Type} {a : α} {l₁ l₂ : List α} :
    a ∈ l₁ ++ l₂ ↔ a ∈ l₁ ∨ a ∈ l₂ := by
  induction l₁ with
  | nil => simp
  | cons x xs ih => simp [List.mem_cons, ih, or_assoc]

theorem mem_nil_iff' {α : Type} {a : α} : a ∈ ([] : List α) ↔ False := by
  simp

theorem mem_singleton_iff {α : Type} {a b : α} : a ∈ [b] ↔ a = b := by
  simp [List.mem_cons]

theorem mem_reverse_iff {α : Type} {a : α} {l : List α} : a ∈ l.reverse ↔ a ∈ l := by
  induction l with
  | nil => simp
  | cons x xs ih => simp [List.reverse_cons, mem_append_iff, ih, List.mem_cons, or_comm]

theorem mem_filterMap_iff {α β : Type} {f : α → Option β} {l : List α} {b : β} :
    b ∈ l.filterMap f ↔ ∃ a ∈ l, f a = some b := by
  induction l with
  | nil => simp [List.filterMap]
  | cons x xs ih =>
    simp only [List.filterMap]
    cases h : f x with
    | none =>
      simp only [ih, List.mem_cons]
      constructor
      · rintro ⟨a, ha, hfa⟩; exact ⟨a, Or.inr ha, hfa⟩
      · rintro ⟨a, ha | ha, hfa⟩
        · subst ha; rw [h] at hfa; cases hfa
        · exact ⟨a, ha, hfa⟩
    | some y =>
      simp only [ih, List.mem_cons]
      constructor
      · rintro (hb | ⟨a, ha, hfa⟩)
        · exact ⟨x, Or.inl rfl, by rw [h, hb]⟩
        · exact ⟨a, Or.inr ha, hfa⟩
      · rintro ⟨a, ha | ha, hfa⟩
        · subst ha; rw [h] at hfa; cases hfa; exact Or.inl rfl
        · exact Or.inr ⟨a, ha, hfa⟩

theorem filterMap_eq_nil {α β : Type} {f : α → Option β} {l : List α}
    (h : l.filterMap f = []) : ∀ a ∈ l, f a = none := by
  intro a ha
  cases hfa : f a with
  | none => rfl
  | some b =>
    have : b ∈ l.filterMap f := mem_filterMap_iff.mpr ⟨a, ha, hfa⟩
    rw [h] at this; cases this

theorem mem_of_head? {α : Type} {l : List α} {a : α} (h : l.head? = some a) : a ∈ l := by
  cases l with
  | nil => cases h
  | cons x xs => simp [List.head?] at h; subst h; exact List.mem_cons_self _ _

theorem head?_eq_none {α : Type} {l : List α} (h : l.head? = none) : l = [] := by
  cases l with
  | nil => rfl
  | cons x xs => cases h

theorem range_loop {n : Nat} {acc : List Nat} :
    List.range.loop n acc = List.range.loop n [] ++ acc := by
  induction n generalizing acc with
  | zero => simp [List.range.loop]
  | succ k ih =>
    simp only [List.range.loop]
    rw [ih (acc := k :: acc), ih (acc := [k]), List.append_assoc]
    rfl

theorem range_succ (n : Nat) : List.range (n + 1) = List.range n ++ [n] := by
  simp only [List.range, List.range.loop]
  exact range_loop

theorem mem_range_iff {n m : Nat} : m ∈ List.range n ↔ m < n := by
  induction n with
  | zero => simp [List.range, List.range.loop]
  | succ k ih =>
    rw [range_succ, mem_append_iff, ih, mem_singleton_iff]
    omega

theorem filter_append' {α : Type} (p : α → Bool) (l₁ l₂ : List α) :
    (l₁ ++ l₂).filter p = l₁.filter p ++ l₂.filter p := by
  induction l₁ with
  | nil => rfl
  | cons x xs ih =>
    by_cases h : p x = true
    · simp [List.filter_cons_of_pos _ h, ih]
    · simp [List.filter_cons_of_neg _ h, ih]

/-! ## 狭義に増える列 -/

theorem ascending_cons_iff {a : Nat} {l : List Nat} :
    ascending (a :: l) ↔ (∀ x ∈ l, a < x) ∧ ascending l := by
  induction l generalizing a with
  | nil => simp [ascending]
  | cons b rest ih =>
    simp only [ascending]
    constructor
    · rintro ⟨hab, hb⟩
      have := (ih (a := b)).mp hb
      refine ⟨?_, hb⟩
      intro x hx
      rcases List.mem_cons.mp hx with hx | hx
      · omega
      · have := this.1 x hx; omega
    · rintro ⟨hx, hb⟩
      exact ⟨hx b (List.mem_cons_self _ _), hb⟩

theorem ascending_filter (p : Nat → Bool) :
    ∀ {l : List Nat}, ascending l → ascending (l.filter p)
  | [], _ => by simp [ascending]
  | a :: l, h => by
    have ⟨hlt, hl⟩ := ascending_cons_iff.mp h
    have ih := ascending_filter p hl
    by_cases hp : p a = true
    · rw [List.filter_cons_of_pos _ hp]
      refine ascending_cons_iff.mpr ⟨?_, ih⟩
      intro x hx
      exact hlt x (List.mem_filter.mp hx).1
    · rw [List.filter_cons_of_neg _ hp]; exact ih

theorem ascending_append_single {l : List Nat} {b : Nat} :
    ascending (l ++ [b]) ↔ ascending l ∧ ∀ x ∈ l, x < b := by
  induction l with
  | nil => simp [ascending]
  | cons a rest ih =>
    rw [List.cons_append, ascending_cons_iff, ascending_cons_iff, ih]
    simp only [mem_append_iff, List.mem_cons, mem_nil_iff', or_false]
    constructor
    · rintro ⟨hx, hr, hb⟩
      refine ⟨⟨fun x h => hx x (Or.inl h), hr⟩, ?_⟩
      rintro x (rfl | h)
      · exact hx b (Or.inr rfl)
      · exact hb x h
    · rintro ⟨⟨hx, hr⟩, hb⟩
      refine ⟨?_, hr, fun x h => hb x (Or.inr h)⟩
      rintro x (h | rfl)
      · exact hx x h
      · exact hb a (Or.inl rfl)

theorem ascending_range (n : Nat) : ascending (List.range n) := by
  induction n with
  | zero => simp [List.range, List.range.loop, ascending]
  | succ k ih =>
    rw [range_succ, ascending_append_single]
    exact ⟨ih, fun x hx => mem_range_iff.mp hx⟩

/-- 狭義に増え、`[m, n)` に入る列の長さは `n - m` 以下である。 -/
theorem ascending_length_le :
    ∀ {l : List Nat} {m n : Nat}, ascending l → (∀ x ∈ l, m ≤ x ∧ x < n) →
      l.length ≤ n - m
  | [], _, _, _, _ => by simp
  | a :: l, m, n, h, hb => by
    have ⟨hlt, hl⟩ := ascending_cons_iff.mp h
    have ha := hb a (List.mem_cons_self _ _)
    have ih := ascending_length_le (m := a + 1) (n := n) hl (fun x hx =>
      ⟨hlt x hx, (hb x (List.mem_cons_of_mem _ hx)).2⟩)
    simp only [List.length_cons]
    omega

/-! ## 最初に見つけたものを残す畳み込み -/

/-- 一つずつ見て、今の候補か新しいものを残す畳み込みの結果は、初めの値か列の要素である。 -/
theorem foldl_pick {α : Type} (f : Option α → α → Option α)
    (hf : ∀ best x r, f best x = some r → r = x ∨ best = some r) :
    ∀ (l : List α) (init : Option α) (r : α),
      l.foldl f init = some r → init = some r ∨ r ∈ l
  | [], init, r, h => Or.inl h
  | x :: xs, init, r, h => by
    rcases foldl_pick f hf xs (f init x) r h with h1 | h1
    · rcases hf init x r h1 with h2 | h2
      · exact Or.inr (h2 ▸ List.mem_cons_self _ _)
      · exact Or.inl h2
    · exact Or.inr (List.mem_cons_of_mem _ h1)

/-- 何かを残す畳み込みは、空でない列で `none` を返さない。 -/
theorem foldl_pick_some {α : Type} (f : Option α → α → Option α)
    (hf : ∀ best x, f best x ≠ none) :
    ∀ (l : List α) (init : Option α), l ≠ [] → l.foldl f init ≠ none
  | [], _, h => absurd rfl h
  | [x], init, _ => hf init x
  | x :: y :: ys, init, _ => foldl_pick_some f hf (y :: ys) (f init x) (by simp)

/-! ## 入力の項目 -/

namespace Input

variable (inp : Input)

theorem lt_n_of_itemAt {i : Nat} {it : Item} (h : inp.itemAt i = some it) : i < inp.n := by
  unfold itemAt at h
  unfold n
  by_cases hn : i < inp.items.length
  · exact hn
  · rw [List.get?_len_le (Nat.le_of_not_lt hn)] at h; cases h

theorem itemAt_n : inp.itemAt inp.n = none := List.get?_len_le (Nat.le_refl _)

theorem isBreak_lt {i : Nat} (h : inp.isBreak i = true) : i < inp.n := by
  unfold isBreak at h
  cases hi : inp.itemAt i with
  | none => rw [hi] at h; cases h
  | some it => exact inp.lt_n_of_itemAt hi

theorem isBreak_not_box {i : Nat} (h : inp.isBreak i = true) : inp.isBoxAt i = false := by
  unfold isBreak at h
  unfold isBoxAt
  cases hi : inp.itemAt i with
  | none => rfl
  | some it =>
    rw [hi] at h
    cases it with
    | box _ _ => cases h
    | glue _ _ _ _ => rfl
    | penalty _ _ _ => rfl

theorem isBreak_of_isCandidate {pass i : Nat} (h : inp.isCandidate pass i = true) :
    inp.isBreak i = true := by
  unfold isCandidate at h
  simp only [Bool.and_eq_true] at h
  exact h.1

theorem isCandidate_of_forced (wf : WellFormed inp) (pass : Nat) {i : Nat}
    (h : inp.isForced i = true) : inp.isCandidate pass i = true := by
  have hp := wf.forcedNotPattern i h
  unfold isCandidate
  unfold isForced at h
  unfold isBreak
  cases hi : inp.itemAt i with
  | none => rw [hi] at h; cases h
  | some it =>
    rw [hi] at h
    cases it with
    | box _ _ => cases h
    | glue _ _ _ _ => cases h
    | penalty w p hy =>
      simp only [decide_eq_true_eq] at h
      simp only [hp, Bool.not_false, Bool.or_true, Bool.and_true, decide_eq_true_eq]
      unfold infPenalty at h ⊢
      omega

theorem mem_candidates {pass c : Nat} :
    c ∈ inp.candidates pass ↔ inp.isCandidate pass c = true := by
  unfold candidates
  rw [List.mem_filter, mem_range_iff]
  constructor
  · exact fun h => h.2
  · exact fun h => ⟨inp.isBreak_lt (inp.isBreak_of_isCandidate h), h⟩

theorem candidates_ascending (pass : Nat) : ascending (inp.candidates pass) :=
  ascending_filter _ (ascending_range _)

/-! ## 行頭で落とす項目 -/

theorem skipAux_ge : ∀ (fuel j : Nat), j ≤ inp.skipAux fuel j
  | 0, j => by simp [skipAux]
  | fuel + 1, j => by
    have ih := skipAux_ge fuel (j + 1)
    cases hi : inp.itemAt j with
    | none => simp [skipAux, hi]
    | some it =>
      cases it with
      | box _ _ => simp [skipAux, hi]
      | penalty w p h =>
        simp only [skipAux, hi]
        split
        · exact Nat.le_refl _
        · exact Nat.le_trans (Nat.le_succ j) ih
      | glue w y z k =>
        cases k with
        | fill => simp [skipAux, hi]
        | other => simp only [skipAux, hi]; exact Nat.le_trans (Nat.le_succ j) ih

theorem skipAux_not_box :
    ∀ (fuel j k : Nat), j ≤ k → k < inp.skipAux fuel j → inp.isBoxAt k = false
  | 0, j, k, h1, h2 => by simp [skipAux] at h2; omega
  | fuel + 1, j, k, h1, h2 => by
    have ih := skipAux_not_box fuel (j + 1) k
    cases hi : inp.itemAt j with
    | none => simp [skipAux, hi] at h2; omega
    | some it =>
      cases it with
      | box _ _ => simp [skipAux, hi] at h2; omega
      | penalty w p h =>
        simp only [skipAux, hi] at h2
        split at h2
        · omega
        · by_cases hk : k = j
          · subst hk; unfold isBoxAt; rw [hi]; rfl
          · exact ih (by omega) h2
      | glue w y z kd =>
        cases kd with
        | fill => simp [skipAux, hi] at h2; omega
        | other =>
          simp only [skipAux, hi] at h2
          by_cases hk : k = j
          · subst hk; unfold isBoxAt; rw [hi]; rfl
          · exact ih (by omega) h2

theorem after_gt (i : Nat) : i < inp.after i := by
  exact Nat.lt_of_lt_of_le (Nat.lt_succ_self i) (inp.skipAux_ge inp.n (i + 1))

theorem after_last (h : 0 < inp.n) : inp.after (inp.n - 1) = inp.n := by
  unfold after
  have : inp.n - 1 + 1 = inp.n := by omega
  rw [this]
  cases hn : inp.n with
  | zero => rw [hn] at h; exact absurd h (Nat.lt_irrefl 0)
  | succ k =>
    have := inp.itemAt_n
    rw [hn] at this
    simp [skipAux, this]

/-- 節点の後の行の始まりより後の位置は、その節点より後にある。 -/
theorem before_of_lineStart_lt {a : Node} {p : Nat} (h : a.lineStart inp < p) :
    a.before p = true := by
  cases a with
  | start => rfl
  | brk q _ _ _ _ _ _ =>
    have := inp.after_gt q
    simp only [Node.lineStart] at h
    simp only [Node.before, decide_eq_true_eq]
    omega

/-! ## 一つの候補の消費 -/

theorem fits_of_feasible (ps : Pass) (a : Node) (b : Nat)
    (h : (inp.evaluate ps a b).feasible = true) : (inp.evaluate ps a b).fits = true := by
  have e : (inp.evaluate ps a b).feasible
      = ((inp.evaluate ps a b).fits && decide ((inp.evaluate ps a b).bad ≤ ps.tolerance)) := rfl
  rw [e, Bool.and_eq_true] at h
  exact h.1

theorem mem_insertNode {acc : List Node} {node x : Node} (h : x ∈ insertNode acc node) :
    x ∈ acc ∨ x = node := by
  unfold insertNode at h
  split at h
  · rcases List.mem_map.mp h with ⟨m, hm, hx⟩
    split at hx
    · exact Or.inr hx.symm
    · exact Or.inl (hx ▸ hm)
  · rcases mem_append_iff.mp h with h | h
    · exact Or.inl h
    · exact Or.inr (mem_singleton_iff.mp h)

theorem mem_foldl_insertNode {β : Type} (mk : β → Node) (P : Node → Prop) :
    ∀ (l : List β) (acc : List Node), (∀ x ∈ acc, P x) → (∀ e ∈ l, P (mk e)) →
      ∀ x ∈ l.foldl (fun acc e => insertNode acc (mk e)) acc, P x
  | [], _, hacc, _ => hacc
  | e :: es, acc, hacc, hl => by
    apply mem_foldl_insertNode mk P es
    · intro x hx
      rcases mem_insertNode hx with hx | hx
      · exact hacc x hx
      · exact hx ▸ hl e (List.mem_cons_self _ _)
    · exact fun e' he' => hl e' (List.mem_cons_of_mem _ he')

theorem step_mem (ps : Pass) (actives : List Node) (b : Nat) (node : Node)
    (h : node ∈ inp.step ps actives b) :
    (node ∈ actives ∧ inp.isForced b = false)
      ∨ ∃ a ∈ actives, ∃ f g d, node = .brk b (a.lines + 1) f g d .normal a
          ∧ (inp.evaluate ps a b).feasible = true := by
  unfold step at h
  rcases mem_append_iff.mp h with h | h
  · left
    cases hf : inp.isForced b with
    | true => rw [hf] at h; cases h
    | false =>
      rw [hf] at h
      simp only [ite_false] at h
      rcases List.mem_map.mp h with ⟨e, he, rfl⟩
      rcases List.mem_map.mp (List.mem_filter.mp he).1 with ⟨a, ha, rfl⟩
      exact ⟨ha, rfl⟩
  · right
    refine mem_foldl_insertNode _ (fun x => ∃ a ∈ actives, ∃ f g d,
        x = .brk b (a.lines + 1) f g d .normal a ∧ (inp.evaluate ps a b).feasible = true)
      _ [] (fun x hx => by cases hx) ?_ node h
    intro e he
    have ⟨he1, he2⟩ := List.mem_filter.mp he
    rcases List.mem_map.mp he1 with ⟨a, ha, rfl⟩
    exact ⟨a, ha, _, _, _, rfl, he2⟩

/-! ## 追い出しとはみ出しの救済 -/

theorem pushOut_mem (ps : Pass) (cands : List Nat) (actives : List Node)
    (b : Nat) (node : Node) (h : inp.pushOut ps cands actives b = some node) :
    ∃ a ∈ actives, ∃ p f g d, node = .brk p (a.lines + 1) f g d .pushedOut a
      ∧ p ∈ cands ∧ p < b ∧ a.lineStart inp < p
      ∧ (inp.evaluate ps a p).fits = true := by
  unfold pushOut at h
  simp only at h
  rcases foldl_pick _ (by
      intro best x r hr
      cases best with
      | none => exact Or.inl (Option.some.inj hr).symm
      | some y =>
        simp only at hr
        split at hr
        · exact Or.inl (Option.some.inj hr).symm
        · exact Or.inr hr) _ _ _ h with h | h
  · cases h
  rcases mem_filterMap_iff.mp h with ⟨a, ha, hp⟩
  cases hl : inp.latestFitting ps cands a b with
  | none => rw [hl] at hp; cases hp
  | some p =>
    rw [hl] at hp
    simp only [Option.map, Option.some.injEq] at hp
    unfold latestFitting at hl
    have hm := mem_of_head? hl
    have ⟨hm1, hm2⟩ := List.mem_filter.mp hm
    have ⟨hm3, hm4⟩ := List.mem_filter.mp (mem_reverse_iff.mp hm1)
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hm4
    exact ⟨a, ha, p, _, _, _, hp.symm, hm3, hm4.1, hm4.2, hm2⟩

theorem pushOut_none (ps : Pass) (cands : List Nat) (actives : List Node)
    (b : Nat) (h : inp.pushOut ps cands actives b = none) :
    ∀ a ∈ actives, ∀ p ∈ cands, p < b → a.lineStart inp < p →
      (inp.evaluate ps a p).fits = false := by
  intro a ha p hp hpb hpa
  unfold pushOut at h
  simp only at h
  have hnil : actives.filterMap (fun a =>
      (inp.latestFitting ps cands a b).map (fun p =>
        Node.brk p (a.lines + 1) (inp.evaluate ps a p).fit (inp.flaggedAt p)
          (a.dem + (inp.evaluate ps a p).dem) .pushedOut a)) = [] := by
    apply Classical.byContradiction
    intro hne
    exact foldl_pick_some _ (by
      intro best x
      cases best with
      | none => simp
      | some y => simp only; split <;> simp) _ _ hne h
  have hl := filterMap_eq_nil hnil a ha
  cases hlf : inp.latestFitting ps cands a b with
  | some q => rw [hlf] at hl; cases hl
  | none =>
    unfold latestFitting at hlf
    have he := List.filter_eq_nil.mp (head?_eq_none hlf) p
      (mem_reverse_iff.mpr (List.mem_filter.mpr ⟨hp, by
        simp only [Bool.and_eq_true, decide_eq_true_eq]; exact ⟨hpb, hpa⟩⟩))
    cases hfit : (inp.evaluate ps a p).fits with
    | false => rfl
    | true => exact absurd hfit he

theorem rescue_mem (actives : List Node) (b : Nat) (node : Node)
    (h : node ∈ inp.overfullRescue actives b) :
    ∃ a ∈ actives, ∃ g d, node = .brk b (a.lines + 1) 3 g d .overfull a := by
  unfold overfullRescue at h
  simp only at h
  split at h
  · cases h
  · rename_i a hbest
    rcases foldl_pick _ (by
        intro best x r hr
        cases best with
        | none => exact Or.inl (Option.some.inj hr).symm
        | some y =>
          simp only at hr
          split at hr
          · exact Or.inl (Option.some.inj hr).symm
          · exact Or.inr hr) _ _ _ hbest with hb | hb
    · cases hb
    · exact ⟨a, hb, _, _, mem_singleton_iff.mp h⟩

theorem rescue_ne_nil (actives : List Node) (b : Nat) (h : actives ≠ []) :
    inp.overfullRescue actives b ≠ [] := by
  unfold overfullRescue
  simp only
  split
  · rename_i hbest
    exact absurd hbest (foldl_pick_some _ (by
      intro best x
      cases best with
      | none => simp
      | some y => simp only; split <;> simp) _ _ h)
  · simp


/-! ## 行の評価 -/

/-- `evaluate` の三つ組の「はみ出す」の欄。 -/
theorem overfull_bit (sf S x1 x4 : Int) (pf : Bool) :
    ((if sf > 0 then (x1, false, false)
      else if sf = 0 then ((0 : Int), false, false)
      else if -sf > S then ((10000 : Int), true, true)
      else if pf then ((0 : Int), true, false)
      else (x4, true, false)) : Int × Bool × Bool).2.2 = (decide (sf < 0) && decide (-sf > S)) := by
  by_cases h1 : sf > 0
  · rw [if_pos h1]; simp [show ¬ sf < 0 by omega]
  · rw [if_neg h1]
    by_cases h2 : sf = 0
    · rw [if_pos h2]; simp [show ¬ sf < 0 by omega]
    · rw [if_neg h2]
      by_cases h3 : -sf > S
      · rw [if_pos h3]; simp [h3, show sf < 0 by omega]
      · rw [if_neg h3]; cases pf <;> simp [h3]

theorem fits_eq (ps : Pass) (a : Node) (b : Nat) :
    (inp.evaluate ps a b).fits =
      !(decide (inp.lineWidth a.lines - inp.natural (a.lineStart inp) b < 0)
        && decide (-(inp.lineWidth a.lines - inp.natural (a.lineStart inp) b)
            > inp.sumOver Item.shrink (a.lineStart inp) b)) := by
  rw [← overfull_bit]
  rfl

/-! ## 箱の番号 -/

theorem boxesIn_empty {s b : Nat} (h : b ≤ s) : inp.boxesIn s b = [] := by
  unfold boxesIn
  rw [show b - s = 0 by omega]
  rfl

theorem boxesIn_succ {s b : Nat} (h : s ≤ b) :
    inp.boxesIn s (b + 1) = inp.boxesIn s b ++ (if inp.isBoxAt b then [b] else []) := by
  unfold boxesIn
  rw [show b + 1 - s = (b - s) + 1 by omega, range_succ, List.map_append, filter_append']
  congr 1
  simp only [List.map, show b - s + s = b by omega]
  by_cases hb : inp.isBoxAt b = true
  · rw [List.filter_cons_of_pos _ hb, if_pos hb]; rfl
  · rw [List.filter_cons_of_neg _ hb, if_neg hb]; rfl

theorem boxesIn_split {s x : Nat} (hsx : s ≤ x) :
    ∀ y, x ≤ y → inp.boxesIn s x ++ inp.boxesIn x y = inp.boxesIn s y
  | 0, h => by
    rw [inp.boxesIn_empty (show 0 ≤ x by omega), List.append_nil]
    rw [show x = 0 by omega]
  | y + 1, h => by
    by_cases hy : x = y + 1
    · subst hy; rw [inp.boxesIn_empty (Nat.le_refl _), List.append_nil]
    · rw [inp.boxesIn_succ (show x ≤ y by omega), inp.boxesIn_succ (show s ≤ y by omega),
        ← List.append_assoc, boxesIn_split hsx y (by omega)]

/-- 箱のない範囲を足しても、箱の番号は変わらない。 -/
theorem boxesIn_no_box {s x : Nat} (hsx : s ≤ x) :
    ∀ y, x ≤ y → (∀ j, x ≤ j → j < y → inp.isBoxAt j = false) →
      inp.boxesIn s y = inp.boxesIn s x
  | 0, h, _ => by rw [show x = 0 by omega]
  | y + 1, h, hj => by
    by_cases hy : x = y + 1
    · rw [hy]
    · rw [inp.boxesIn_succ (show s ≤ y by omega),
        boxesIn_no_box hsx y (by omega) (fun j h1 h2 => hj j h1 (by omega)),
        if_neg (by rw [hj y (by omega) (by omega)]; simp), List.append_nil]

end Input

/-! ## 段階の並び -/

theorem getLast?_get? {α : Type} : ∀ {l : List α} {x : α},
    l.getLast? = some x → l.get? (l.length - 1) = some x
  | [], _, h => by cases h
  | [a], x, h => by simp [List.getLast?, List.getLast] at h; subst h; rfl
  | a :: b :: rest, x, h => by
    have : (b :: rest).getLast? = some x := by
      simp only [List.getLast?, List.getLast] at h ⊢; exact h
    have ih := getLast?_get? this
    simp only [List.length_cons] at ih ⊢
    exact ih

namespace Input

variable (inp : Input)

theorem last_forced (wf : WellFormed inp) : 0 < inp.n ∧ inp.isForced (inp.n - 1) = true := by
  obtain ⟨w, p, h, hl, hp⟩ := wf.endsForced
  have hg := getLast?_get? hl
  have hpos : 0 < inp.n := by
    unfold n
    cases hi : inp.items with
    | nil => rw [hi] at hl; cases hl
    | cons _ _ => simp
  refine ⟨hpos, ?_⟩
  unfold isForced itemAt
  unfold n
  rw [hg]
  simp only [decide_eq_true_eq]
  exact hp

/-- 最初に成功した段階を残す畳み込み。 -/
theorem foldl_first_some (l : List Pass) :
    ∀ (init : Option Breaks) (bs : Breaks),
      l.foldl (fun r ps => match r with
        | some x => some x
        | none => inp.run ps) init = some bs →
      init = some bs ∨ ∃ ps ∈ l, inp.run ps = some bs := by
  induction l with
  | nil => intro init bs h; exact Or.inl h
  | cons p ps ih =>
    intro init bs h
    rcases ih _ bs h with h1 | ⟨q, hq, hrun⟩
    · cases init with
      | some x => exact Or.inl h1
      | none => exact Or.inr ⟨p, List.mem_cons_self _ _, h1⟩
    · exact Or.inr ⟨q, List.mem_cons_of_mem _ hq, hrun⟩

theorem foldl_first_some_ne_none (l : List Pass) :
    ∀ (init : Option Breaks), (∃ ps ∈ l, inp.run ps ≠ none) →
      l.foldl (fun r ps => match r with
        | some x => some x
        | none => inp.run ps) init ≠ none := by
  have keep : ∀ (l : List Pass) (x : Breaks), l.foldl (fun r ps => match r with
        | some x => some x
        | none => inp.run ps) (some x) = some x := by
    intro l x
    induction l with
    | nil => rfl
    | cons _ _ ih => exact ih
  induction l with
  | nil => intro init ⟨ps, hps, _⟩; cases hps
  | cons p ps ih =>
    intro init ⟨q, hq, hrun⟩
    simp only [List.foldl]
    cases init with
    | some x => rw [keep]; simp
    | none =>
      simp only
      rcases List.mem_cons.mp hq with hq | hq
      · subst hq
        cases hr : inp.run q with
        | none => exact absurd hr hrun
        | some y => rw [keep]; simp
      · exact ih _ ⟨q, hq, hrun⟩

theorem best_ne_none {ends : List Node} (h : ends ≠ []) : Input.best ends ≠ none := by
  unfold Input.best
  exact foldl_pick_some _ (by
    intro best x
    cases best with
    | none => simp
    | some y => simp only; split <;> simp) _ _ h

theorem mem_passes_last : (⟨4, infPenalty - 1, inp.params.emergencyStretch, true⟩ : Pass) ∈ inp.passes := by
  unfold passes
  exact mem_append_iff.mpr (Or.inr (List.mem_cons_self _ _))

theorem pass_four {ps : Pass} (h : ps ∈ inp.passes) (ha : ps.allowOverfull = true) : ps.number = 4 := by
  unfold passes at h
  simp only [mem_append_iff] at h
  rcases h with ((h | h) | h) | h
  · split at h
    · rw [mem_singleton_iff.mp h] at ha; cases ha
    · cases h
  · rw [mem_singleton_iff.mp h] at ha; cases ha
  · split at h
    · rw [mem_singleton_iff.mp h] at ha; cases ha
    · cases h
  · rw [mem_singleton_iff.mp h]

end Input

end LineBreaking
