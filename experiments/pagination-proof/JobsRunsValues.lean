/- Root ADR 0352: the value `paragraph` stores in the table is `combined`,
   the source with the lines committed before the part and those composed
   for it, and the numbering reads its number of lines.  The loop's copies
   take the combination as an argument `combine` and ask only that it has
   those lines (`CombineSize`), so the value type of the table is
   golem-typeset's: this file states the theorem of the loop on the copy
   `Composed` of the value, with `combine` the copy `combined` of the lines
   and breaks the paragraph committed and the part composed after them, and
   no function that sets a number of lines on a value. -/
import JobsRunsDecide

namespace JobsRunsValues
open JobsRunsFlow.FlowModel PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners JobsRunsDecide

/-! ### The value `combined`

`paragraph` computes `countBefore = length committed`, composes the part
(`tailComposed`), numbers its lines (`rows = numberedLines fe firstId unit
tailComposed ...`) and stores `combined = source {cLines = committed <>
cLines tailComposed, cBreakPositions = breaks <> cBreakPositions
tailComposed, ...}`.  The copy's paragraph carries the lines and breaks
committed (`partsC`) and hands them to `combine`; the part composed is the
call's `part` at `countBefore`, and the call's rows are `numberedLines` of
it (`CallArgs.compose`). -/

/-- `combined` of a call, with the lines and breaks committed: the source
    with those, then the lines and breaks of the part composed after
    them. -/
def bodyCombine (a : CallArgs) (at' : St) (committed : List Line) (breaks : List Nat) (start : Nat)
    (v : Composed) : Composed :=
  combined v { lines := (a.part at' committed.length start).1, breaks := (a.part at' committed.length start).2 }
    committed breaks

/-- `combined` has the lines `CombineSize` asks for: the lines committed,
    then a line for each row of the part. -/
theorem root_adr0352_i5_values_combine_size : CombineSize sizeC bodyCombine := by
  intro a at' cl br start v
  simp only [bodyCombine, combined, sizeC, List.length_append]
  rw [root_adr0352_i5_call_rows]

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_decide_inputs` with the table's values golem-typeset's
    (`Composed`, whose number of lines `sizeC` reads, `hsize`) and the value
    stored `combined`: no function sets a number of lines on a value. -/
theorem root_adr0352_i5_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (hsize : m.size = sizeC) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (callArgs : (Nat → Option Composed) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option Composed) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option Composed) → Option Nat → Option Nat → Nat → (Nat → Option Composed) → BaseArgs)
    (units : List UnitClass) (hc : m.Classified units)
    (wrap : (Nat → Option Composed) → Nat → Wrap) (notes : (Nat → Option Composed) → Nat → List Note)
    (reach : (Nat → Option Composed) → Nat → Int) (other : (Nat → Option Composed) → Nat → Nat → Nat → List Flow)
    (hemit : m.emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys m.shape free halt allowed paraStep controlStep m.current fresh)
    (cursor : St) (jobs : List Nat) (t' : Nat → Option Composed) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : (text cursor).length = m.next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
        (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
        (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
          unitAt startBreak keepAfter spanOf args
          (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtR m retaining) (nextR m) none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u' => runPlacedT (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have hcomb : CombineSize m.size bodyCombine := by
    rw [hsize]; exact root_adr0352_i5_values_combine_size
  exact root_adr0352_i5_decide_inputs inner hi e m retaining raw hkeys hr u slotIds defKey paths fuel owner
    after part bodyCombine hcomb callArgs unitAt startBreak keepAfter spanOf args units hc
    wrap notes reach other hemit hother free halt allowed paraStep controlStep fresh hfirst cursor jobs t' s
    hinc hjobs h0 h

end JobsRunsValues
