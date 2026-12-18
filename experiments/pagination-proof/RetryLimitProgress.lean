/- Root ADR 0352, Invariant 4: the retry-limit decrease conditions in
   `PhysicalPagination.parts` (lines 3332 and 3343) are always satisfied
   when `limit` is `none` or `some cap` with `0 < cap`, and both recursive
   retry calls preserve `0 < cap`. Therefore neither retry-limit
   `noProgress` branch in `parts` is reachable. -/
import Physical

namespace PhysicalPagination

private theorem fittingGo_le (env : Env) (st : St) (used notes : Int) (rows : List Line) :
    fittingGo env st used notes rows ≤ rows.length := by
  induction rows generalizing used notes with
  | nil => simp [fittingGo]
  | cons head tail ih =>
    simp only [fittingGo, List.length_cons]
    split
    · split
      · exact Nat.succ_le_succ (ih _ _)
      · exact Nat.zero_le _
    · split
      · exact Nat.succ_le_succ (ih _ _)
      · exact Nat.zero_le _

private theorem fitting_le (env : Env) (st : St) (rows : List Line) :
    fitting env st rows ≤ rows.length :=
  fittingGo_le env st _ _ rows

private theorem fittingWrapGo_le (env : Env) (st : St) (e used notes : Int) (rows : List Line) :
    fittingWrapGo env st e used notes rows ≤ rows.length := by
  induction rows generalizing used notes with
  | nil => simp [fittingWrapGo]
  | cons head tail ih =>
    simp only [fittingWrapGo, List.length_cons]
    split
    · split
      · exact Nat.succ_le_succ (ih _ _)
      · exact Nat.zero_le _
    · split
      · exact Nat.succ_le_succ (ih _ _)
      · exact Nat.zero_le _

private theorem fittingHere_le (env : Env) (region : Region) (st : St) (rows : List Line) :
    fittingHere env region st rows ≤ rows.length := by
  unfold fittingHere
  split
  · exact fitting_le env st rows
  · exact fittingWrapGo_le env st _ _ _ rows

private theorem splitAtBreak_bound (k : Keep) (isStart : Bool) (total count : Nat)
    (hc : count ≤ total) : splitAtBreak k isStart total count ≤ total := by
  unfold splitAtBreak
  split
  · exact hc
  · split
    · exact Nat.zero_le _
    · dsimp only
      split <;> split <;> first | exact Nat.zero_le _ | exact Nat.sub_le _ _ | exact hc

private theorem limited_bound (limit : Option Nat) (n : Nat) : limited limit n ≤ n := by
  cases limit with
  | none => exact Nat.le_refl n
  | some m => exact Nat.min_le_right m n

private theorem trialWrapRest_count_le (env : Env) (region : Region) (limit : Option Nat)
    (k : Keep) (start : Bool) (st : St) (rows : List Line) (fid : Nat)
    (hne : 0 < rows.length)
    (count : Nat) (placed : St) (relaxed : Keep)
    (h : trialWrapRest env region limit k start st rows fid = .ok (.placed count placed relaxed)) :
    count ≤ rows.length := by
  unfold trialWrapRest at h
  dsimp only at h
  split at h
  · simp at h
  · split at h
    · simp at h
    · injection h with h; injection h with h1 _ _
      subst h1
      have hfit : fittingHere env region st rows ≤ rows.length := fittingHere_le env region st rows
      have hsel : limited limit (splitAtBreak k start rows.length (fittingHere env region st rows)) ≤ rows.length :=
        Nat.le_trans (limited_bound limit _) (splitAtBreak_bound k start rows.length _ hfit)
      split
      · exact Nat.max_le.mpr ⟨hne, hfit⟩
      · exact hsel

/-- Any placed result of `trialWrap` places at most `rows.length` lines. -/
theorem root_adr0352_i4_trialWrap_count_le (env : Env) (region : Region) (limit : Option Nat)
    (k : Keep) (start : Bool) (st : St) (rows : List Line)
    (count : Nat) (placed : St) (relaxed : Keep)
    (h : trialWrap env region limit k start st rows = .ok (.placed count placed relaxed)) :
    count ≤ rows.length := by
  unfold trialWrap at h
  split at h
  · cases h
  unfold trialWrapFrom at h
  cases rows with
  | nil =>
    simp only [trialWrapFrom] at h
    injection h with h; injection h with h1 _ _
    subst h1; exact Nat.le_refl 0
  | cons first tail =>
    simp only [trialWrapFrom] at h
    split at h
    · simp at h
    · split at h
      · split at h
        · exact trialWrapRest_count_le env region limit _ start _ (first :: tail) first.id
            (by simp) count placed relaxed h
        · simp at h
      · exact trialWrapRest_count_le env region limit k start st (first :: tail) first.id
          (by simp) count placed relaxed h

private theorem minimumFront_pos (isStart : Bool) (lastWanted : Nat) (k : Keep) :
    1 ≤ minimumFront isStart lastWanted k := by
  unfold minimumFront
  split
  · apply Nat.le_trans _ (Nat.le_max_left _ _)
    split <;> omega
  · exact Nat.le_refl 1

private theorem forcedPrefix_false_bound (limit : Option Nat) (count total : Nat)
    (hpos : ∀ n, limit = some n → 0 < n)
    (hcount : count ≤ total)
    (hnot : forcedPrefix limit count = false)
    (hgt : 0 < count) :
    count - 1 < limitRank limit total := by
  cases limit with
  | none =>
    simp only [limitRank]
    omega
  | some cap =>
    have hcap : 0 < cap := hpos cap rfl
    simp only [forcedPrefix, Bool.and_eq_false_iff, decide_eq_false_iff_not] at hnot
    simp only [limitRank]
    rcases hnot with hle | hle
    · exact absurd hcap hle
    · omega

/-- In the first retry branch of `parts` (when `forcedPrefix` is false and
    `minimumFront ≤ count - max lastWanted (max 1 relaxed.last)`), the new retry
    bound is strictly positive and strictly smaller than `limitRank`. -/
theorem root_adr0352_i4_parts_first_retry_decreases (env : Env) (region : Region)
    (limit : Option Nat) (k : Keep) (isStart : Bool) (st : St)
    (rows : List Line) (count : Nat) (placed : St) (relaxed : Keep) (lastWanted : Nat)
    (hpos : ∀ n, limit = some n → 0 < n)
    (htrial : trialWrap env region limit k isStart st rows = .ok (.placed count placed relaxed))
    (hnotForced : forcedPrefix limit count = false)
    (hmin : minimumFront isStart lastWanted k ≤ count - max lastWanted (max 1 relaxed.last)) :
    0 < count - max lastWanted (max 1 relaxed.last) ∧
    count - max lastWanted (max 1 relaxed.last) < limitRank limit rows.length := by
  have hmf : 1 ≤ minimumFront isStart lastWanted k := minimumFront_pos isStart lastWanted k
  have hnew_pos : 0 < count - max lastWanted (max 1 relaxed.last) := by omega
  have hstep : 1 ≤ max lastWanted (max 1 relaxed.last) :=
    Nat.le_trans (Nat.le_max_left 1 relaxed.last) (Nat.le_max_right lastWanted _)
  have hcount_pos : 0 < count := by omega
  have hle : count ≤ rows.length :=
    root_adr0352_i4_trialWrap_count_le env region limit k isStart st rows count placed relaxed htrial
  have hbound : count - 1 < limitRank limit rows.length :=
    forcedPrefix_false_bound limit count rows.length hpos hle hnotForced hcount_pos
  have hsub : count - max lastWanted (max 1 relaxed.last) ≤ count - 1 := by omega
  exact ⟨hnew_pos, Nat.lt_of_le_of_lt hsub hbound⟩

/-- In the second retry branch of `parts` (when `forcedPrefix` is false and
    `minimumFront < count`), the new retry bound `count - 1` is strictly positive
    and strictly smaller than `limitRank`. -/
theorem root_adr0352_i4_parts_second_retry_decreases (env : Env) (region : Region)
    (limit : Option Nat) (k : Keep) (isStart : Bool) (st : St)
    (rows : List Line) (count : Nat) (placed : St) (relaxed : Keep) (lastWanted : Nat)
    (hpos : ∀ n, limit = some n → 0 < n)
    (htrial : trialWrap env region limit k isStart st rows = .ok (.placed count placed relaxed))
    (hnotForced : forcedPrefix limit count = false)
    (hmin : minimumFront isStart lastWanted k < count) :
    0 < count - 1 ∧ count - 1 < limitRank limit rows.length := by
  have hmf : 1 ≤ minimumFront isStart lastWanted k := minimumFront_pos isStart lastWanted k
  have hcount_gt1 : 1 < count := by omega
  have hnew_pos : 0 < count - 1 := by omega
  have hle : count ≤ rows.length :=
    root_adr0352_i4_trialWrap_count_le env region limit k isStart st rows count placed relaxed htrial
  have hbound : count - 1 < limitRank limit rows.length :=
    forcedPrefix_false_bound limit count rows.length hpos hle hnotForced (by omega)
  exact ⟨hnew_pos, hbound⟩

end PhysicalPagination
