namespace NarrowCount
set_option autoImplicit false

/-! `narrowCount` of `numberFigure`: how many of the numbered lines of the
    paragraphs beside a wrapped figure go beside it. -/

/-- A paragraph beside the figure: its lines, and the lines of its drop
    cap (`cDropInset`), if any. -/
structure Para where
  lines : Nat
  drop : Option Nat

/-- The ends of the drop caps of the paragraphs that start beside the
    exclusion (`pos + n` for `pos < naturalCount`). -/
def dropEnds (natural : Nat) (pos : Nat) : List Para → List Nat
  | [] => []
  | p :: ps =>
    (match p.drop with
     | some n => if pos < natural then [pos + n] else []
     | none => []) ++ dropEnds natural (pos + p.lines) ps

def maxOf (start : Nat) : List Nat → Nat
  | [] => start
  | x :: xs => maxOf (max start x) xs

/-- The grid alignment: `initialEnd = maximum (naturalCount : ends)` with
    `naturalCount = exLines ex`. -/
def gridCut (exLines : Nat) (paras : List Para) : Nat := maxOf exLines (dropEnds exLines 0 paras)

/-- The free alignment: the lines from the first while each is narrowed by
    the exclusion (`length (takeWhile id ...)`). -/
def freeCut (narrowed : List Bool) : Nat := (narrowed.takeWhile id).length

private theorem maxOf_ge_start (start : Nat) (xs : List Nat) : start ≤ maxOf start xs := by
  induction xs generalizing start with
  | nil => exact Nat.le_refl _
  | cons x xs ih => exact Nat.le_trans (Nat.le_max_left _ _) (ih _)

private theorem maxOf_ge_mem (start : Nat) (xs : List Nat) (x : Nat) (h : x ∈ xs) : x ≤ maxOf start xs := by
  induction xs generalizing start with
  | nil => cases h
  | cons y ys ih =>
    cases h with
    | head => exact Nat.le_trans (Nat.le_max_right _ _) (maxOf_ge_start _ _)
    | tail _ h' => exact ih _ h'

private theorem maxOf_le (start : Nat) (xs : List Nat) (m : Nat) (hs : start ≤ m) (hx : ∀ x ∈ xs, x ≤ m) :
    maxOf start xs ≤ m := by
  induction xs generalizing start with
  | nil => exact hs
  | cons y ys ih =>
    exact ih _ (Nat.max_le.mpr ⟨hs, hx y (List.Mem.head _)⟩) (fun x h => hx x (List.Mem.tail _ h))

/-- The lines beside the figure cover at least the exclusion. -/
theorem root_adr0352_i5_grid_cut_covers (exLines : Nat) (paras : List Para) :
    exLines ≤ gridCut exLines paras := maxOf_ge_start _ _

/-- A drop cap of a paragraph that starts beside the exclusion ends beside
    the figure: no drop cap is cut by the end of the wrap. -/
theorem root_adr0352_i5_grid_cut_drops (exLines : Nat) (paras : List Para) (e : Nat)
    (h : e ∈ dropEnds exLines 0 paras) : e ≤ gridCut exLines paras := maxOf_ge_mem _ _ _ h

/-- The cut is the least that does both: any count that covers the
    exclusion and every such drop cap is at least the cut. -/
theorem root_adr0352_i5_grid_cut_least (exLines : Nat) (paras : List Para) (m : Nat)
    (hc : exLines ≤ m) (hd : ∀ e ∈ dropEnds exLines 0 paras, e ≤ m) : gridCut exLines paras ≤ m :=
  maxOf_le _ _ _ hc hd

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

private theorem take_true (bs : List Bool) : List.takeWhile id (true :: bs) = true :: List.takeWhile id bs := rfl
private theorem take_false (bs : List Bool) : List.takeWhile id (false :: bs) = [] := rfl

/-- Each drop-cap end that can extend the cut comes from a paragraph that
    starts before the end of the exclusion. -/
theorem root_adr0352_i5_grid_cut_drop_source (natural pos : Nat) (paras : List Para) (e : Nat)
    (h : e ∈ dropEnds natural pos paras) :
    ∃ s n, s < natural ∧ e = s + n := by
  induction paras generalizing pos with
  | nil => cases h
  | cons p ps ih =>
    simp only [dropEnds] at h
    rcases mem_append_cases e _ _ h with h | h
    · cases hp : p.drop with
      | none => rw [hp] at h; cases h
      | some n =>
        rw [hp] at h
        by_cases hlt : pos < natural
        · simp only [hlt, if_true] at h
          cases h with
          | head => exact ⟨pos, n, hlt, rfl⟩
          | tail _ h' => cases h'
        · simp only [hlt, if_false] at h; cases h
    · exact ih _ h

/-- Without drop caps the cut is the exclusion itself. -/
theorem root_adr0352_i5_grid_cut_plain (exLines : Nat) (paras : List Para)
    (h : ∀ p ∈ paras, p.drop = none) : gridCut exLines paras = exLines := by
  have hnil : dropEnds exLines 0 paras = [] := by
    suffices ∀ pos, dropEnds exLines pos paras = [] from this 0
    induction paras with
    | nil => intro _; rfl
    | cons p ps ih =>
      intro pos
      simp only [dropEnds, h p (List.Mem.head _), List.nil_append]
      exact ih (fun q hq => h q (List.Mem.tail _ hq)) _
  simp [gridCut, hnil, maxOf]

/-- In the free alignment the cut is never past the lines. -/
theorem root_adr0352_i5_free_cut_bound (narrowed : List Bool) : freeCut narrowed ≤ narrowed.length := by
  unfold freeCut
  induction narrowed with
  | nil => exact Nat.le_refl _
  | cons b bs ih =>
    cases b
    · rw [take_false]; exact Nat.zero_le _
    · rw [take_true]; simp only [List.length_cons]; omega

/-- Every line before the cut is narrowed by the exclusion. -/
theorem root_adr0352_i5_free_cut_prefix (narrowed : List Bool) (k : Nat) (hk : k < freeCut narrowed) :
    narrowed.get? k = some true := by
  unfold freeCut at hk
  induction narrowed generalizing k with
  | nil => cases hk
  | cons b bs ih =>
    cases b
    · rw [take_false] at hk; cases hk
    · cases k with
      | zero => rfl
      | succ k =>
        rw [take_true, List.length_cons] at hk
        exact ih k (by omega)

/-- The line at the cut, if any, is not narrowed: the cut is the whole
    narrowed prefix, not a part of it. -/
theorem root_adr0352_i5_free_cut_maximal (narrowed : List Bool) (hk : freeCut narrowed < narrowed.length) :
    narrowed.get? (freeCut narrowed) = some false := by
  unfold freeCut at hk ⊢
  induction narrowed with
  | nil => cases hk
  | cons b bs ih =>
    cases b
    · rw [take_false]; rfl
    · rw [take_true, List.length_cons]
      rw [take_true, List.length_cons, List.length_cons] at hk
      exact ih (by omega)

end NarrowCount
