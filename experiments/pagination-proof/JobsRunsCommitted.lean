/- Root ADR 0352: the loop of `causalFreeFlow` with the paragraph's value
   golem-typeset's.  The paragraph carries the lines and breaks it committed
   (`JobsRunsAdvance.partsC`) and stores `combined` of them and the part
   composed after them (`JobsRunsValues.bodyCombine`); the rows of a call
   are `numberedLines` of the part (`JobsRunsBase.CallArgs.compose`); and the
   numbering reads of a value its lines, `length (cLines c)`
   (`composedModel`).  So the premises `hb`, `hrows` and `hsize` of
   `JobsRunsValues.root_adr0352_i5_values_inputs` before are theorems:
   `root_adr0352_i5_parts_committed_count`, `root_adr0352_i5_call_rows` and
   `root_adr0352_i5_committed_size`. -/
import JobsRunsBeside

namespace JobsRunsCommitted
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners JobsRunsDecide JobsRunsValues JobsRunsSide JobsRunsSideLoop JobsRunsItemJobs
  JobsRunsBeside

/-! ### The lines committed

`partsC` hands the breaker and `combine` the lines committed; the number of
the lines before a part is their number, as `countBefore = length
committed`.  So the trial a paragraph ends with has as many lines committed
as `partsK` counts, and those lines begin with the ones it started with. -/

/-- The lines committed are `countBefore`: the trial `partsC` ends with is
    `partsK`'s with the number of its lines committed. -/
theorem root_adr0352_i5_parts_committed_count (env : Env) (region : Region)
    (breaker : St → List Line → List Nat → Nat → List (Line × Nat)) (part : St → Nat → Nat → List Line × List Nat)
    (items lastWanted : Nat) (follows : St → Bool) (hold : St → St) (nb : St → Nat → Nat → List (Line × Nat))
    (hnb : ∀ a cl br t, breaker a cl br t = nb a cl.length t)
    (hlen : ∀ a b t, (nb a b t).length ≤ (part a b t).1.length)
    (limit : Option Nat) (k : Keep) (isStart : Bool) (start : Nat) (committed : List Line) (breaks : List Nat)
    (at' a : St) (cl : List Line) (br : List Nat) (t : Nat) (s : St)
    (h : partsC env region breaker part items lastWanted follows hold limit k isStart start committed breaks at' =
      .ok ((a, (cl, br), t), s)) :
    partsK env region nb items lastWanted follows hold limit k isStart start committed.length at' =
      .ok ((a, cl.length, t), s) := by
  rw [← partsC_partsK env region breaker part items lastWanted follows hold nb hnb hlen, h]
  rfl

/-! ### The numbering of a value

`besideFirsts` and `numberComposedFlow` move the id by `length (cLines c)`
for a paragraph's value `c`; `composedModel` is the model whose numbering
reads that (`sizeC`).  It is the number of rows `numberedLines` gives the
value. -/

/-- The model of the flow whose numbering reads of a value its lines. -/
def composedModel (m : JobsRunsFlow.FlowModel Composed) : JobsRunsFlow.FlowModel Composed := { m with size := sizeC }

/-- The numbering reads of a value the rows `numberedLines` gives it, from
    any id. -/
theorem root_adr0352_i5_committed_size (m : JobsRunsFlow.FlowModel Composed) (n : Nat) (c : Composed) :
    (composedModel m).size c = (numberedRows n c).length := by
  show c.lines.length = _
  have := root_adr0352_i5_inputs_combined_size c c [] [] n
  simp only [sizeC, combined, List.nil_append, List.length_nil, Nat.zero_add] at this
  exact this

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_beside_values_inputs` on `composedModel m`: the value
    a paragraph stores is `combined` of the lines it committed, its rows are
    `numberedLines` of the part, and the numbering reads `length (cLines c)`,
    with no premise on the lines committed (`hb`), the rows (`hrows`) or the
    numbering (`hsize`). -/
theorem root_adr0352_i5_committed_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, (composedModel m).keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (callArgs : (Nat → Option Composed) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option Composed) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option Composed) → Option Nat → Option Nat → Nat → (Nat → Option Composed) → BaseArgs)
    (units : List UnitClass) (hc : (composedModel m).Classified units)
    (wrap : (Nat → Option Composed) → Nat → Wrap) (notes : (Nat → Option Composed) → Nat → List Note)
    (reach : (Nat → Option Composed) → Nat → Int) (other : (Nat → Option Composed) → Nat → Nat → Nat → List Flow)
    (hemit : (composedModel m).emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys (composedModel m).shape free halt allowed paraStep controlStep (composedModel m).current fresh)
    (sd : (Nat → Option Composed) → Nat → Nat) (hside : SideOf (composedModel m) free sd)
    (hquiet : ∀ t u n c, Quiet (composedModel m) free t u → (composedModel m).emit t u n c = [])
    (cursor : St) (figures : List Fig) (t' : Nat → Option Composed) (s : St)
    (hunits : ∀ i, units.get? i = some .wrapped → ∃ f, f ∈ figures ∧ f.index = i ∧ wrappedBy f = true)
    (hsorted : Ascending (figures.map Fig.index)) (hjobs : ∀ j, j ∈ jobsOf figures → (composedModel m).Wr j)
    (h0 : (text cursor).length = (composedModel m).next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining (composedModel m).keyOf)
      (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
        (rekey (sideFlow (composedModel m) sd t)) ((composedModel m).firstOf t))
      (fun t => restK (rekey (sideFlow (composedModel m) sd t)) ((composedModel m).firstOf t)) after
      (fun t prior done job c => runAtT inner e ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
        (engineBaseK (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
          unitAt startBreak keepAfter spanOf args
          (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM (composedModel m) (fun t => rekey (sideFlow (composedModel m) sd t)) retaining) (nextM (composedModel m) (fun t => rekey (sideFlow (composedModel m) sd t)))
      none none (composedModel m).shape cursor (jobsOf figures) = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT
        (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow (composedModel m) sd t)) ((composedModel m).firstOf t))
        (fun t => restK (rekey (sideFlow (composedModel m) sd t)) ((composedModel m).firstOf t)) after
        (fun t prior done job c u' => runPlacedT ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseK (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining (composedModel m).keyOf)
        (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow (composedModel m) sd t)) ((composedModel m).firstOf t))
        (fun t => restK (rekey (sideFlow (composedModel m) sd t)) ((composedModel m).firstOf t)) after
        (fun t prior done job c => runAtT inner e ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseK (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none (jobsOf figures)) ts s := root_adr0352_i5_beside_values_inputs inner hi e (composedModel m) rfl retaining raw hkeys hr u slotIds defKey paths
    fuel owner after part callArgs unitAt startBreak keepAfter spanOf args units hc wrap notes reach other hemit hother
    free halt allowed paraStep controlStep fresh hfirst sd hside hquiet cursor figures t' s hunits hsorted hjobs h0 h

end JobsRunsCommitted
