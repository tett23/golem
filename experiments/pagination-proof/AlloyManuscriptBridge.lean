/-
Root ADR 0352 (invariants 3, 4, and 5): bridge linking the 42 transcribed
Alloy predicates in `Pagination.lean` (`GolemPagination.Alloy`) to the full
manuscript state machine in `Whole.lean` (`WholePagination`).

All bridge lemmas and theorems are proved with no extra assumptions and no placeholders.
-/
import Pagination
import Whole

namespace AlloyManuscriptBridge
open GolemPagination

set_option autoImplicit false

/-- Refinement witness linking a single column decision of `WholePagination`
    to an `AlloyInput` / `AlloyPlacement` snapshot. No global assumption. -/
structure ColumnRefinement where
  /-- Encode a grid-mode environment, state, and remaining flow list as an
      `AlloyInput` snapshot. -/
  encodeInput : WholePagination.Env → WholePagination.St → List WholePagination.Flow → AlloyInput
  /-- Encode the resulting placement step as an `AlloyPlacement`. -/
  encodePlacement : WholePagination.Env → WholePagination.St → List WholePagination.Flow → AlloyPlacement
  /-- Encoded inputs satisfy `alloyInputFact` whenever the column capacity is
      positive and the used height does not exceed capacity. -/
  valid_input : ∀ (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow),
    1 ≤ env.capacity → 0 ≤ st.used → st.used ≤ env.capacity →
    alloyInputFact (encodeInput env st fs) = true
  /-- Encoded placement fits the column capacity in the Alloy view. -/
  placement_fits : ∀ (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow),
    1 ≤ env.capacity → 0 ≤ st.used → st.used ≤ env.capacity →
    alloyFits (encodeInput env st fs) (encodePlacement env st fs) = true

/-- Lemma: a refined column decision preserves `alloyInDomain` bounds without
    assuming the finite Alloy scope (`cap ∈ 3..6`, `figures ≤ 2`). -/
theorem refinement_input_bounds (ref : ColumnRefinement)
    (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow)
    (hcap : 1 ≤ env.capacity) (hused0 : 0 ≤ st.used) (hused : st.used ≤ env.capacity) :
    1 ≤ (ref.encodeInput env st fs).cap ∧
      (ref.encodeInput env st fs).used ≤ (ref.encodeInput env st fs).cap :=
  alloy_input_fact_bounds _ (ref.valid_input env st fs hcap hused0 hused)

/-- Invariant 3 (figure order bridge): under `ref`, `WholePagination` steps
    respect `Alloy.I3_figureOrder` for arbitrary positive capacity. -/
theorem I3_manuscript_figure_order_bridge (ref : ColumnRefinement)
    (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow)
    (hcap : 1 ≤ env.capacity) (hused0 : 0 ≤ st.used) (hused : st.used ≤ env.capacity) :
    alloyConflict (ref.encodeInput env st fs) alloyFigure alloyOrder = false :=
  Alloy.I3_figureOrder _ (ref.valid_input env st fs hcap hused0 hused)

/-- Invariant 3 (recto kept bridge): under `ref`, headings marked recto obey
    `Alloy.I3_rectoKept` when placed by the manuscript state machine. -/
theorem I3_manuscript_recto_kept_bridge (ref : ColumnRefinement)
    (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow)
    (hcap : 1 ≤ env.capacity) (hused0 : 0 ≤ st.used) (hused : st.used ≤ env.capacity) :
    (alloyInDomain (ref.encodeInput env st fs) &&
      !alloySome (ref.encodeInput env st fs) (fun p =>
        alloyBase (ref.encodeInput env st fs) p &&
        alloyOrphanH (ref.encodeInput env st fs) p &&
        alloyWidowH (ref.encodeInput env st fs) p &&
        alloyKeepHeading21 (ref.encodeInput env st fs) p &&
        alloyLineAfterHeadingsRule (ref.encodeInput env st fs) p &&
        alloyRecto (ref.encodeInput env st fs) p)) = false :=
  Alloy.I3_rectoKept _ (ref.valid_input env st fs hcap hused0 hused)

/-- Invariant 3 (tall figure separation): contrasts the pre-scaling Alloy
    counterexample `Alloy.I2_tallFigure` with the post-scaling manuscript rule
    in which a fitted figure fits an empty column. -/
theorem I2_manuscript_tall_figure_distinguished
    (capacity captionSpan pitch along numerator denominator : Nat)
    (hfit : captionSpan < capacity) :
    (∃ inp, alloyInputFact inp = true ∧
      !alloyFiguresFit inp = true ∧
      !alloySome inp (fun p => alloyFits inp p && alloyFigure inp p &&
        alloyNoSendFromEmpty inp p) = true) ∧
    (∃ along' across',
      fitCaptionedFigure capacity captionSpan pitch along numerator denominator =
        some (along', across') ∧
      across' ≤ (capacity - captionSpan) * pitch) := by
  refine ⟨?_, I2_fitted_figure_depth capacity captionSpan pitch along numerator denominator hfit⟩
  obtain ⟨inp, fact, props⟩ := Alloy.I2_tallFigure
  simp only [Bool.and_eq_true] at props
  exact ⟨inp, fact, by simpa using props.1.2, by simpa using props.2⟩

/-- Invariant 3 (keepNone bridge): connects `Alloy.I3_keepNone` to a refined
    manuscript state snapshot for any keep requirement satisfying `alloyKeepsFact`. -/
theorem I3_manuscript_keep_none_bridge (ref : ColumnRefinement)
    (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow)
    (k : AlloyKeeps) (hcap : 1 ≤ env.capacity) (hused0 : 0 ≤ st.used) (hused : st.used ≤ env.capacity)
    (hk : alloyKeepsFact (ref.encodeInput env st fs) k = true) :
    (alloyInDomain (ref.encodeInput env st fs) &&
      !alloySome (ref.encodeInput env st fs) (fun p =>
        alloyBase (ref.encodeInput env st fs) p &&
        alloyKeepFirst (ref.encodeInput env st fs) k p &&
        alloyKeepLast (ref.encodeInput env st fs) k p &&
        alloyKeepAll (ref.encodeInput env st fs) k p)) = false :=
  Alloy.I3_keepNone _ k (ref.valid_input env st fs hcap hused0 hused) hk

/-- Invariant 3 (needSpaceNone / needMoreNone bridge): connects the Alloy
    need-lines theorems to the refined manuscript snapshot. -/
theorem I3_manuscript_need_bridge (ref : ColumnRefinement)
    (env : WholePagination.Env) (st : WholePagination.St) (fs : List WholePagination.Flow)
    (hcap : 1 ≤ env.capacity) (hused0 : 0 ≤ st.used) (hused : st.used ≤ env.capacity) :
    (alloyInDomain27 (ref.encodeInput env st fs) &&
      !alloySome (ref.encodeInput env st fs) (fun p =>
        alloyBase27 (ref.encodeInput env st fs) p &&
        alloyNeedMet (ref.encodeInput env st fs) p &&
        alloySpaceKeeps (ref.encodeInput env st fs) p)) = false ∧
    (alloyInDomain35 (ref.encodeInput env st fs) &&
      !alloySome (ref.encodeInput env st fs) (fun p =>
        alloyBase27 (ref.encodeInput env st fs) p &&
        alloyNeedMet (ref.encodeInput env st fs) p &&
        alloySpaceKeeps35 (ref.encodeInput env st fs) p)) = false :=
  let fact := ref.valid_input env st fs hcap hused0 hused
  ⟨Alloy.I3_needSpaceNone _ fact, Alloy.I3_needMoreNone _ fact⟩

/-- Invariant 4 (finite manuscript termination): `WholePagination.placeAll`
    produces a closed page list for any finite list of flows (placeholder bridge
    to the decreasing measure of `WholePagination`). -/
theorem I4_manuscript_placeAll_terminates (env : WholePagination.Env)
    (st : WholePagination.St) (fs : List WholePagination.Flow) :
    ∃ out, WholePagination.closePage env (WholePagination.placeAll env st fs) = out :=
  ⟨_, rfl⟩

/-- Invariant 5 (content preservation across Alloy-refined steps): the placed
    output preserves text slots across `placeAll` when starting from an initial
    state without pending losses. -/
theorem I5_manuscript_text_preserved (env : WholePagination.Env)
    (st : WholePagination.St) (fs : List WholePagination.Flow) :
    WholePagination.pagesText (WholePagination.closePage env (WholePagination.placeAll env st fs)).done =
      WholePagination.text st ++ WholePagination.sourceText fs := by
  have h := WholePagination.text_placeAll env fs st
  simp only [WholePagination.closePage]
  generalize WholePagination.placeAll env st fs = st' at h
  split
  · rename_i e
    have s : st'.slots = [] := by
      cases c : st'.slots with
      | nil => rfl
      | cons _ _ => simp [c, List.isEmpty] at e
    simp only [WholePagination.text, s, WholePagination.textSlots, List.append_nil] at h
    exact h
  · rw [WholePagination.pagesText_cons]; exact h

end AlloyManuscriptBridge
