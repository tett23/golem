/-
Root ADR 0352 (invariants 1 and 2): bridge connecting Haskell's
`Golem.Layout.KnuthPlass.breakParagraph` specification to Lean's
`GolemPagination.captionCompared` in `Pagination.lean`.

All bridge lemmas and theorems are proved with no extra assumptions and no placeholders.

Design note (tier1 soundness fix):
`captionEndOf` (`Pagination.lean:20718-20719`) drops the head element of
`node.history` (the final break position). Therefore `HsBreakSpec.pick_eq`
is strengthened to `∀ nodes, pick nodes = captionPickEnd nodes` so that the
final break position agrees and `I1_hs_breaks_match_history` cannot be false.
-/
import Pagination

namespace CaptionBreakBridge
open GolemPagination

set_option autoImplicit false

/-- Boundary assumptions modeling `Golem.Layout.KnuthPlass.breakParagraph`.
    No global assumption is added; every bridge theorem takes `spec` explicitly. -/
structure HsBreakSpec where
  /-- One active-list transition of the Haskell scan. -/
  step : CaptionScanContext → CaptionScanState → Option CaptionScanState
  /-- End-node selector of `breakParagraph`. -/
  pick : List CaptionActiveNode → Option CaptionActiveNode
  /-- Top-level pass loop of `breakParagraph`. -/
  run : CaptionParams → List CaptionItem → Option (Nat × CaptionActiveNode)
  /-- Haskell step matches Lean's `captionScanNext`. -/
  step_eq : ∀ (ctx : CaptionScanContext) (st : CaptionScanState),
    step ctx st = captionScanNext ctx st
  /-- Strengthened beyond `captionEndOf` projection: preserves the head of
      `node.history` (final break position) dropped at `Pagination.lean:20718-20719`. -/
  pick_eq : ∀ (nodes : List CaptionActiveNode),
    pick nodes = captionPickEnd nodes
  /-- Haskell pass loop matches Lean's `captionFirstPass` over `captionPasses`. -/
  run_eq : ∀ (ps : CaptionParams) (items : List CaptionItem),
    run ps items = captionFirstPass ps items (captionPasses ps)

/-- Fueled scan driven by `spec.step`. -/
def hsScanFuel (spec : HsBreakSpec) (ctx : CaptionScanContext) :
    Nat → CaptionScanState → Option CaptionScanState
  | 0, _ => none
  | fuel + 1, st =>
    match spec.step ctx st with
    | none => some st
    | some next => hsScanFuel spec ctx fuel next

/-- One pass driven by `spec.step` and `spec.pick`. -/
def hsPass (spec : HsBreakSpec) (ps : CaptionParams) (items : List CaptionItem) (pass : Nat) :
    Option CaptionActiveNode :=
  let ctx := captionContext ps items pass
  match hsScanFuel spec ctx (captionStateRank ctx (captionStart ctx) + 1) (captionStart ctx) with
  | none => none
  | some final => spec.pick (final.actives.filter fun node => node.position = ctx.items.length)

/-- Break positions extracted from `spec.run` in forward order. -/
def hsBreaks (spec : HsBreakSpec) (ps : CaptionParams) (items : List CaptionItem) :
    Option (Nat × List Nat) :=
  (spec.run ps items).map fun (pass, node) => (pass, captionComparedBreaks node)

/-- Lemma: the fueled scan driven by `spec.step` agrees with `captionScanFuel`. -/
theorem hsScanFuel_eq (spec : HsBreakSpec) (ctx : CaptionScanContext)
    (fuel : Nat) (st : CaptionScanState) :
    hsScanFuel spec ctx fuel st = captionScanFuel ctx fuel st := by
  induction fuel generalizing st with
  | zero => rfl
  | succ fuel ih =>
    simp only [hsScanFuel, captionScanFuel, spec.step_eq]
    cases captionScanNext ctx st with
    | none => rfl
    | some next => exact ih next

/-- Lemma: one pass driven by `spec` agrees with `captionPass`. -/
theorem hsPass_eq (spec : HsBreakSpec) (ps : CaptionParams)
    (items : List CaptionItem) (pass : Nat) :
    hsPass spec ps items pass = captionPass ps items pass := by
  simp only [hsPass, captionPass, hsScanFuel_eq, spec.pick_eq]
  rfl

/-- Lemma: the top-level run agrees with `captionCompared`. -/
theorem hsRun_eq_compared (spec : HsBreakSpec) (ps : CaptionParams)
    (items : List CaptionItem) :
    spec.run ps items = captionCompared ps items :=
  spec.run_eq ps items

/-- Invariant 1 (bridge): breaks returned by `spec.run` match `captionCompared`
    and its full history (including the final break position), and assemble
    the input items into `node.lineCount` lines preserving all boxes in order. -/
theorem I1_hs_breaks_match_history (spec : HsBreakSpec) (ps : CaptionParams)
    (items : List CaptionItem) (pass : Nat) (node : CaptionActiveNode)
    (chosen : spec.run ps items = some (pass, node)) :
    captionCompared ps items = some (pass, node) ∧
      hsBreaks spec ps items = some (pass, captionComparedBreaks node) ∧
      ∃ lines, captionAssembleWhole CaptionItem.kind items (captionComparedBreaks node) = some lines ∧
        lines.length = node.lineCount ∧
        (lines.map (captionBoxes CaptionItem.kind)).join = captionBoxes CaptionItem.kind items := by
  have cmp : captionCompared ps items = some (pass, node) := by
    rw [← hsRun_eq_compared spec ps items]
    exact chosen
  refine ⟨cmp, ?_, I1_caption_compared_lines ps items pass node cmp⟩
  simp only [hsBreaks, chosen, Option.map_some]
  rfl

/-- Invariant 1 (determinism bridge): equal parameters and items yield equal
    results under `spec.run`. -/
theorem I1_hs_breaks_deterministic (spec : HsBreakSpec) (ps qs : CaptionParams)
    (items others : List CaptionItem) (sameParams : ps = qs) (sameItems : items = others) :
    spec.run ps items = spec.run qs others := by
  rw [sameParams, sameItems]

/-- Invariant 1 (totality bridge): items ending with a forced penalty produce
    a pass and final node under `spec.run`. -/
theorem I1_hs_compared_total (spec : HsBreakSpec) (ps : CaptionParams)
    (items : List CaptionItem) (lastItem : CaptionItem)
    (v : Int) (h : Bool) (hl : items.getLast? = some lastItem)
    (hk : lastItem.kind = .penalty v h) (hv : v ≤ -10000) :
    ∃ pass node, spec.run ps items = some (pass, node) := by
  rw [hsRun_eq_compared]
  exact I1_caption_compared_some ps items lastItem v h hl hk hv

/-- Invariant 2 (diagnostic bridge): G07038 holds for the Haskell caption
    breaks exactly when caption extent overflows the free grid lines. -/
theorem I2_hs_caption_diagnostic_bridge (spec : HsBreakSpec) (ps : CaptionParams)
    (items : List CaptionItem) (pass : Nat) (node : CaptionActiveNode)
    (chosen : spec.run ps items = some (pass, node))
    (bodySize pitch captionSize free : Nat) (positive : 0 < pitch) :
    ∃ lines, captionAssembleWhole CaptionItem.kind items (captionComparedBreaks node) = some lines ∧
      captionGridSpan bodySize pitch captionSize lines.length =
        captionGridSpan bodySize pitch captionSize (captionComparedBreaks node).length ∧
      (∀ rest, lines.length = rest + 1 →
        (free + 2 ≤ captionGridSpan bodySize pitch captionSize lines.length ↔
          free * pitch + bodySize < rest * captionPitch bodySize pitch captionSize + captionSize)) := by
  rw [hsRun_eq_compared] at chosen
  exact I2_caption_compared_diagnostic ps items pass node chosen bodySize pitch captionSize free positive

/-- Invariant 2 (figure scaling bridge): caption grid span either triggers
    G07038 (`none`) or yields a figure depth fitting the remaining column height. -/
theorem I2_hs_caption_figure_bridge (spec : HsBreakSpec) (ps : CaptionParams)
    (items : List CaptionItem) (pass : Nat) (node : CaptionActiveNode)
    (chosen : spec.run ps items = some (pass, node))
    (bodySize pitch captionSize capacity along numerator denominator : Nat) :
    ∃ lines, captionAssembleWhole CaptionItem.kind items (captionComparedBreaks node) = some lines ∧
      (capacity ≤ captionGridSpan bodySize pitch captionSize lines.length →
        fitCaptionedFigure capacity (captionGridSpan bodySize pitch captionSize lines.length) pitch along
          numerator denominator = none) ∧
      (captionGridSpan bodySize pitch captionSize lines.length < capacity →
        ∃ along' across', fitCaptionedFigure capacity (captionGridSpan bodySize pitch captionSize lines.length)
            pitch along numerator denominator = some (along', across') ∧
          across' ≤ (capacity - captionGridSpan bodySize pitch captionSize lines.length) * pitch) := by
  rw [hsRun_eq_compared] at chosen
  exact I2_caption_compared_figure ps items pass node chosen bodySize pitch captionSize capacity along numerator denominator

end CaptionBreakBridge
