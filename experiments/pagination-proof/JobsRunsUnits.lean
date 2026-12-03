/- Root ADR 0352: the classes of the units (`slots`) and their kinds
   (`current`) read of one copy of the units, and the first table read of
   the keys `composeBeside` gives the wrapped figures, so that the premises
   `hfig`, `typed` and `hshape` of
   `root_adr0352_i5_flow_jobsFromT_verses` are theorems. -/
import JobsRunsVerses

namespace JobsRunsUnits
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses

/-! ### One copy of the units

`numberUnit` numbers a table by its rows (`numberTable`), and `numberOther`
numbers a figure through `numberFigure`, which counts a wrapped figure (one
with an exclusion and no errors) with the paragraphs beside it; every other
unit adds a fixed number of ids.  `composeBeside` takes a paragraph with no
rules and no box beside a figure, passes over a control (`besideControlFlow`)
in free placement, and stops at anything else.  `UnitClass` is what these
read of a unit, `slot` the class `numberUnit` gives it (`CountSlot`) and
`kind` the kind `composeBeside` and `besideParagraphs` read (`Kind`). -/

/-- What the numbering and `composeBeside` read of a unit. -/
inductive UnitClass where
  /-- `UTable`, with the ids `numberTable` gives it. -/
  | table (ids : Nat)
  /-- `UFigure` with an exclusion and no errors: a wrapped figure. -/
  | wrapped
  /-- Any other `UFigure`. -/
  | figure (ids : Nat)
  /-- `UPara` with no rules and no box. -/
  | para (ids : Nat)
  /-- A unit `besideControlFlow` gives flows. -/
  | control (ids : Nat)
  /-- Any other unit. -/
  | other (ids : Nat)

/-- The class `numberUnit` gives the unit. -/
def UnitClass.slot : UnitClass → CountSlot
  | .table n => .table n
  | .wrapped => .wrapped
  | .figure n => .ordinary n
  | .para n => .ordinary n
  | .control n => .ordinary n
  | .other n => .ordinary n

/-- The kind `composeBeside` and `besideParagraphs` read of the unit. -/
def UnitClass.kind : UnitClass → Kind
  | .table _ => .other
  | .wrapped => .figure
  | .figure _ => .figure
  | .para _ => .paragraph
  | .control _ => .control
  | .other _ => .other

/-- The copy reads its classes and its kinds of the units `units`. -/
structure _root_.JobsRunsFlow.FlowModel.Classified {α : Type} (m : FlowModel α) (units : List UnitClass) : Prop where
  slots : m.slots = units.map UnitClass.slot
  current : ∀ k, m.current k = (units.get? k).map UnitClass.kind

theorem get?_map {β γ : Type} (f : β → γ) : ∀ (l : List β) (k : Nat), (l.map f).get? k = (l.get? k).map f
  | [], _ => rfl
  | _ :: _, 0 => rfl
  | _ :: l, k + 1 => get?_map f l k

/-- A unit the numbering counts with an owner is a wrapped figure. -/
theorem parts_wrapped {α : Type} (body : Nat → Option α) (skip : Nat → Bool) :
    ∀ (slots : List CountSlot) (i j f o : Nat),
      (classifiedParts body skip i slots).get? j = some (f, some o) → slots.get? j = some .wrapped
  | [], _, _, _, _, h => by cases h
  | .table n :: l, i, 0, f, o, h => by
    have e : (classifiedParts body skip i (.table n :: l)).get? 0 = some (n, none) := rfl
    rw [e] at h; cases h
  | .ordinary n :: l, i, 0, f, o, h => by
    have e : (classifiedParts body skip i (.ordinary n :: l)).get? 0 =
        some (if skip i || (body i).isSome then (0, none) else (n, none)) := rfl
    rw [e] at h; split at h <;> cases h
  | .wrapped :: _, _, 0, _, _, _ => rfl
  | s :: l, i, j + 1, f, o, h =>
    parts_wrapped body skip l (i + 1) j f o (by
      have e : (classifiedParts body skip i (s :: l)).get? (j + 1) = (classifiedParts body skip (i + 1) l).get? j := rfl
      rw [← e]; exact h)

/-- `hfig`: a unit the numbering counts as a wrapped figure is a figure. -/
theorem root_adr0352_i5_units_hfig {α : Type} (m : FlowModel α) (units : List UnitClass) (hc : m.Classified units) :
    ∀ j, m.Wr j → m.current j = some .figure := by
  intro j hj
  have hw := parts_wrapped m.shape m.skip m.slots 0 j 1 j hj
  rw [hc.slots, get?_map] at hw
  rw [hc.current]
  cases hu : units.get? j with
  | none => rw [hu] at hw; cases hw
  | some u =>
    rw [hu] at hw
    cases u <;> first | rfl | cases hw

/-! ### The first table

`buildFlow` gives each wrapped figure (`jobs`) the paragraphs `composeBeside`
composes after it, and the table of `numberComposedFlow` (`cuBesides`) is the
map of all of them; the loop starts at the same table (`bComposed`).  So the
keys of the first table are those `gather` gives the jobs, with the kinds of
the copy, and they are paragraphs. -/

/-- The keys of the table `t` are those `composeBeside` gives the jobs. -/
def FirstKeys {α σ : Type} (t : Nat → Option α) (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool)
    (paraStep controlStep : Nat → σ → σ) (kindAt : Nat → Option Kind) (jobs : List (Job σ)) : Prop :=
  ∀ k, (t k).isSome = true ↔ k ∈ gather free halt allowed paraStep controlStep kindAt jobs

/-- `typed` for the first table: its keys are paragraphs. -/
theorem root_adr0352_i5_first_typed {α σ : Type} (t : Nat → Option α) (free : Bool) (halt : σ → Bool)
    (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ) (current : Nat → Option Kind)
    (jobs : List (Job σ)) (hfirst : FirstKeys t free halt allowed paraStep controlStep current jobs) :
    ∀ k, (t k).isSome = true → current k = some .paragraph := fun k hk =>
  root_adr0352_i5_gathered_keys_are_paragraphs free halt allowed paraStep controlStep current jobs k
    ((hfirst k).mp hk)

/-- `hshape`: the loop starts at the table the numbering classifies by. -/
theorem root_adr0352_i5_first_shape {α : Type} (t : Nat → Option α) : SameKeys t t := fun _ => rfl

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_verses` with the classes and the kinds
    of one copy of the units, starting at the first table, whose keys are
    those `composeBeside` gives the jobs: the premises `hfig`, `typed` and
    `hshape` are theorems. -/
theorem root_adr0352_i5_flow_jobsFromT_units {α σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (mok : m.Ok)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (combine : CallArgs → St → List Line → List Nat → Nat → α → α) (hcomb : CombineSize m.size combine)
    (callArgs : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (units : List UnitClass) (hc : m.Classified units)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys m.shape free halt allowed paraStep controlStep m.current fresh)
    (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : idCount cursor = m.next)
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
        (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
          (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before itemOf retain t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u => runPlacedTN (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s :=
  root_adr0352_i5_flow_jobsFromT_verses inner hi e m mok itemOf hkey hcont retain hret hretF after part combine hcomb
    callArgs unitAt startBreak keepAfter spanOf args (root_adr0352_i5_units_hfig m units hc)
    (root_adr0352_i5_first_typed m.shape free halt allowed paraStep controlStep m.current fresh hfirst)
    m.shape cursor jobs t' s (root_adr0352_i5_first_shape m.shape) hinc hjobs h0 h

end JobsRunsUnits
