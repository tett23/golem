/-
Root ADR 0352 (invariants 3 and 5): separator holds in free/non-grid
placement and settled need-lines invariants, building on `Separator.lean`.

All 7 lemmas and theorems are proved with no extra assumptions and no placeholders.
The 4 `Separator.slotIds` references in `free_hold_uniq_of_chain` and
`I3_free_separator_hold_no_error` are explicitly qualified so they resolve to
`WholePagination.Separator.slotIds` rather than colliding with `WholePagination.slotIds`.
-/
import Separator

namespace WholePagination
namespace SeparatorFreeHold

open WholePagination
open WholePagination.Separator

set_option autoImplicit false

/-- Predicate asserting that every settled `needLines` flow surviving inside
    a hold starting at `pos` fits within `capacity`. -/
def NeedFitsInHold (capacity : Nat) : Nat → List Separator.Unit → Prop
  | _, [] => True
  | pos, u :: rest =>
    (∀ k f, u = .other .pass [.needLines k] f → pos + k ≤ capacity) ∧
      NeedFitsInHold capacity (pos + holdLines u) rest

/-- Boundary assumptions for free-placement execution of separator holds
    (`Paginate/Physical.hs` / `Flow.hs` correspondence). No global assumption. -/
structure FreeHoldSpec where
  /-- Column-capacity upper bound for free-placement hold evaluation. -/
  capacity : Nat
  /-- Whether free-mode separator placement preserves `env.keptNeed` on holds. -/
  freeEnv : Env
  /-- Free-mode separator height is non-negative. -/
  sep_nonneg : 0 ≤ freeEnv.separator
  /-- Free-mode fitting satisfies `PlainFitting`. -/
  plain_fit : PlainFitting freeEnv
  /-- Capacity matches the free-mode environment capacity. -/
  cap_eq : (capacity : Int) ≤ freeEnv.capacity

/-- Lemma (stage 1): inside an active hold where every unit satisfies
    `inHold u = true`, `settleHolds` guarantees every surviving `needLines`
    request fits within `capacity`.
    The `hall` premise excludes non-hold units that hit the `none` branch of
    `settleHolds` (`Separator.lean:242-245`) without calling `settleNeed`. -/
theorem I3_hold_need_settled_fits (capacity pos : Nat) (us : List Separator.Unit)
    (hall : ∀ u ∈ us, inHold u = true) :
    NeedFitsInHold capacity pos (settleHolds capacity (some pos) us) := by
  induction us generalizing pos with
  | nil => simp [settleHolds, NeedFitsInHold]
  | cons u rest ih =>
    have hu : inHold u = true := hall u (List.mem_cons_self _ _)
    have hr : ∀ v ∈ rest, inHold v = true := fun v hv => hall v (List.mem_cons_of_mem _ hv)
    simp only [settleHolds, hu, ite_true, NeedFitsInHold]
    constructor
    · intro k f heq
      cases u with
      | other kind fs fo =>
        cases kind with
        | pass =>
          cases fs with
          | nil => simp [settleNeed] at heq
          | cons fl fls =>
            cases fl with
            | needLines k' =>
              cases fls with
              | nil =>
                unfold settleNeed at heq
                by_cases hlt : capacity < pos + k'
                · simp [hlt] at heq
                · simp [hlt] at heq
                  rcases heq with ⟨rfl, rfl⟩
                  omega
              | cons _ _ => simp [settleNeed] at heq
            | _ => simp [settleNeed] at heq
        | _ => simp [settleNeed] at heq
      | _ => simp [settleNeed] at heq
    · have hlines : holdLines (settleNeed capacity pos u) = holdLines u := by
        cases u with
        | other kind fs fo =>
          cases kind with
          | pass =>
            cases fs with
            | nil => rfl
            | cons fl fls =>
              cases fl with
              | needLines k' =>
                cases fls with
                | nil =>
                  unfold settleNeed
                  by_cases hlt : capacity < pos + k' <;> simp [hlt, holdLines]
                | cons _ _ => rfl
              | _ => rfl
          | _ => rfl
        | _ => rfl
      rw [hlines]
      exact ih (pos + holdLines u) hr

/-- Lemma (stage 1): settling a single unit inside a hold either drops an
    oversized `needLines` (`> capacity - pos`) or keeps one that fits. -/
theorem settleNeed_fits (capacity pos k : Nat) (f : Option Nat) :
    settleNeed capacity pos (.other .pass [.needLines k] f) = .other .pass [] f ∨
      (pos + k ≤ capacity ∧
        settleNeed capacity pos (.other .pass [.needLines k] f) = .other .pass [.needLines k] f) := by
  unfold settleNeed
  by_cases h : capacity < pos + k
  · exact Or.inl (if_pos h)
  · exact Or.inr ⟨by omega, if_neg h⟩

/-- Invariant 3 (free-hold chain together): starting from a clear state with
    nothing held, a chain of visible separators and the following block remain
    `TogetherAll` when the hold fits the free-mode column capacity. -/
theorem I3_free_separator_hold_together (spec : FreeHoldSpec) (st : St)
    (c : Clear st) (hw : heldHere spec.freeEnv st = false)
    (k1 : Link) (ks : List Link) (kq : Keep) (l0 : Line) (ls : List Line)
    (rest : List Flow) (n p : Nat)
    (hk : ∀ k ∈ k1 :: ks, k.line.notes = [] ∧ 1 ≤ k.kp.last ∧ spec.freeEnv.held k.sp = true)
    (hb : ∀ x ∈ l0 :: ls, x.notes = [])
    (hkept : spec.freeEnv.keptNeed
        (.keepNext 1 k1.sp :: (gapFlows k1.gap ++ (chainFlows ks ++ .paragraph kq (l0 :: ls) :: rest)))
      = some ⟨n, 0⟩)
    (hfront : spec.freeEnv.keptNeed rest = none ∨
      ((l0 :: ls).length - keptCut (previousKeep spec.freeEnv rest kq) (l0 :: ls).length ≤ p ∨
        splitAtBreak kq true ((l0 :: ls).length - keptCut (previousKeep spec.freeEnv rest kq) (l0 :: ls).length) p = p))
    (hhold : 1 + (n : Int) ≤ spec.freeEnv.capacity)
    (hp : 1 ≤ p) (hpn : p + gapLines k1.gap + chainLines ks ≤ n)
    (hpart : (l0 :: ls).length ≤ p ∨ splitAtBreak kq true (l0 :: ls).length p = p) :
    ∃ s3, placeAll spec.freeEnv st (chainFlows (k1 :: ks) ++ .paragraph kq (l0 :: ls) :: rest) =
        placeAll spec.freeEnv s3 rest ∧
      TogetherAll s3 ((k1 :: ks).map (·.line.id) ++ [l0.id]) ∧
      Notes.Rel st s3 [] :=
  I3_separator_chain_together spec.freeEnv spec.sep_nonneg spec.plain_fit st c hw k1 ks kq l0 ls
    rest n p hk hb hkept hfront hhold hp hpn hpart

/-- Lemma (stage 2): derives single-column output placement from
    `I3_free_separator_hold_together`. -/
theorem I3_free_separator_hold_one_column (spec : FreeHoldSpec) (st : St)
    (c : Clear st) (hw : heldHere spec.freeEnv st = false)
    (k1 : Link) (ks : List Link) (kq : Keep) (l0 : Line) (ls : List Line)
    (rest : List Flow) (n p : Nat)
    (hk : ∀ k ∈ k1 :: ks, k.line.notes = [] ∧ 1 ≤ k.kp.last ∧ spec.freeEnv.held k.sp = true)
    (hb : ∀ x ∈ l0 :: ls, x.notes = [])
    (hkept : spec.freeEnv.keptNeed
        (.keepNext 1 k1.sp :: (gapFlows k1.gap ++ (chainFlows ks ++ .paragraph kq (l0 :: ls) :: rest)))
      = some ⟨n, 0⟩)
    (hfront : spec.freeEnv.keptNeed rest = none ∨
      ((l0 :: ls).length - keptCut (previousKeep spec.freeEnv rest kq) (l0 :: ls).length ≤ p ∨
        splitAtBreak kq true ((l0 :: ls).length - keptCut (previousKeep spec.freeEnv rest kq) (l0 :: ls).length) p = p))
    (hhold : 1 + (n : Int) ≤ spec.freeEnv.capacity)
    (hp : 1 ≤ p) (hpn : p + gapLines k1.gap + chainLines ks ≤ n)
    (hpart : (l0 :: ls).length ≤ p ∨ splitAtBreak kq true (l0 :: ls).length p = p)
    (hf : Notes.Fresh st (Notes.sourceNotes rest)) :
    ∃ q ∈ (closePage spec.freeEnv (placeAll spec.freeEnv st
        (chainFlows (k1 :: ks) ++ .paragraph kq (l0 :: ls) :: rest))).done,
      ∀ i ∈ (k1 :: ks).map (·.line.id) ++ [l0.id], i ∈ slotsIds q.slots :=
  I3_separator_chain_one_column spec.freeEnv spec.sep_nonneg spec.plain_fit st c hw k1 ks kq l0 ls
    rest n p hk hb hkept hfront hhold hp hpn hpart hf

/-- Lemma (stage 2, separated from no-error theorem per tier1 review):
    unique column ownership of each held line ID follows from `Uniq` of source
    text IDs together with exclusion of unlisted slots — NOT assumed directly at
    conclusion strength. -/
theorem free_hold_uniq_of_chain (spec : FreeHoldSpec) (st : St)
    (flows : List Flow) (ids : List Nat)
    (hd : Uniq ((text st ++ sourceText flows).bind Separator.slotIds))
    (hn : ∀ i ∈ ids, ∀ q ∈ (closePage spec.freeEnv (placeAll spec.freeEnv st flows)).done.reverse,
      ∀ s ∈ q.slots, unlisted s.2 = true → i ∉ Separator.slotIds s.2) :
    ∀ i ∈ ids,
      ∀ q ∈ (closePage spec.freeEnv (placeAll spec.freeEnv st flows)).done.reverse,
      ∀ q' ∈ (closePage spec.freeEnv (placeAll spec.freeEnv st flows)).done.reverse,
      i ∈ slotsIds q.slots → i ∈ slotsIds q'.slots → q = q' :=
  fun i hi q hq q' hq' hm hm' =>
    once_of_uniq spec.freeEnv st flows i hd (hn i hi) q hq q' hq' hm hm'

/-- Invariant 3 (no G07134 in free mode): composes `I3_free_separator_hold_one_column`
    with the stage-2 uniqueness lemma `free_hold_uniq_of_chain`. -/
theorem I3_free_separator_hold_no_error (spec : FreeHoldSpec) (st : St)
    (c : Clear st) (hw : heldHere spec.freeEnv st = false)
    (k1 : Link) (ks : List Link) (kq : Keep) (l0 : Line) (ls : List Line)
    (rest : List Flow) (n p : Nat)
    (hk : ∀ k ∈ k1 :: ks, k.line.notes = [] ∧ 1 ≤ k.kp.last ∧ spec.freeEnv.held k.sp = true)
    (hb : ∀ x ∈ l0 :: ls, x.notes = [])
    (hkept : spec.freeEnv.keptNeed
        (.keepNext 1 k1.sp :: (gapFlows k1.gap ++ (chainFlows ks ++ .paragraph kq (l0 :: ls) :: rest)))
      = some ⟨n, 0⟩)
    (hfront : spec.freeEnv.keptNeed rest = none ∨
      ((l0 :: ls).length - keptCut (previousKeep spec.freeEnv rest kq) (l0 :: ls).length ≤ p ∨
        splitAtBreak kq true ((l0 :: ls).length - keptCut (previousKeep spec.freeEnv rest kq) (l0 :: ls).length) p = p))
    (hhold : 1 + (n : Int) ≤ spec.freeEnv.capacity)
    (hp : 1 ≤ p) (hpn : p + gapLines k1.gap + chainLines ks ≤ n)
    (hpart : (l0 :: ls).length ≤ p ∨ splitAtBreak kq true (l0 :: ls).length p = p)
    (hf : Notes.Fresh st (Notes.sourceNotes rest))
    (us : List ((Nat × Nat × Keep × Line) × List Separator.Unit))
    (hus : us.map (·.1.2.2.2.id) = (k1 :: ks).map (·.line.id))
    (hm : ∀ y ∈ us, ∀ m ∈ y.2, passes m = true) (fs : List Flow)
    (hd : Uniq ((text st ++ sourceText (chainFlows (k1 :: ks) ++ .paragraph kq (l0 :: ls) :: rest)).bind Separator.slotIds))
    (hn : ∀ i ∈ (k1 :: ks).map (·.line.id) ++ [l0.id],
      ∀ q ∈ (closePage spec.freeEnv (placeAll spec.freeEnv st
        (chainFlows (k1 :: ks) ++ .paragraph kq (l0 :: ls) :: rest))).done.reverse,
      ∀ s ∈ q.slots, unlisted s.2 = true → i ∉ Separator.slotIds s.2) :
    0 ∉ holdErrors (sepUnits us ++ [.other .block fs (some l0.id)])
      (closePage spec.freeEnv (placeAll spec.freeEnv st
        (chainFlows (k1 :: ks) ++ .paragraph kq (l0 :: ls) :: rest))).done.reverse :=
  I3_separator_chain_no_error spec.freeEnv spec.sep_nonneg spec.plain_fit st c hw k1 ks kq l0 ls
    rest n p hk hb hkept hfront hhold hp hpn hpart hf us hus hm fs hd hn

/-- Invariant 5: free-mode separator post-processing keeps placed pages intact
    and only appends G07134 diagnostics. -/
theorem I5_free_separator_post_preserves_pages (diagnostics : List Nat)
    (us : List Separator.Unit) (pages : List PageOut) :
    (postProcess diagnostics us pages).1 = pages ∧
      ∃ added, (postProcess diagnostics us pages).2 = diagnostics ++ added :=
  I5_separator_post_keeps_pages diagnostics us pages

end SeparatorFreeHold
end WholePagination
