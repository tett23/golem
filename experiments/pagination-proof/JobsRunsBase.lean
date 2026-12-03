/- Root ADR 0352: the run of a figure (`runJob`) and the call of its
   paragraphs (`paragraph`) as golem-typeset's causalFreeFlow gives them, so
   that the premises of `root_adr0352_i5_flow_jobsFromT_keys` on what the
   run reads besides the table (`htable`, `hident`, `hpre`, `hpos`,
   `controls`, the hold of a stanza) and on the call (`callHold`,
   `callSize`) are theorems. -/
import JobsRunsKeys

namespace JobsRunsBase
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys

/-! ### The controls between two paragraphs beside a figure

`besideControlFlow` gives the flows of a unit between two paragraphs beside a
figure, `controlsBetween` those of the units between two of them, and the
prefix of a paragraph is the controls with its start break (`FSection`).
`UnitKind` is what `besideControlFlow` reads of `uKind`: `other` stands for
the kinds it gives `Nothing`. -/

/-- The kinds of a unit `besideControlFlow` tells apart. -/
inductive UnitKind where
  | gap (n : Int)
  | brk (k : BreakKind)
  | noBreak
  | noBreakLines (n : Nat)
  | needLines (n : Nat)
  | adjustLines (n : Int)
  | blank (n : Nat)
  | keepNext (sp n : Nat)
  | heldNeedLines
  | master (k : Nat)
  | other

/-- `besideControlFlow`. -/
def besideControlFlow : UnitKind → Option (List Flow)
  | .gap n => some [.space n]
  | .brk k => some [.brk k]
  | .noBreak => some [.noBreak]
  | .noBreakLines n => some [.noBreakLines n]
  | .needLines n => some [.needLines n]
  | .adjustLines n => some [.adjustLines n]
  | .blank n => some [.blank n]
  | .keepNext sp n => some [.keepNext n sp]
  | .heldNeedLines => some []
  | .master k => some [.master k]
  | .other => none

/-- `controlsBetween`: the flows `besideControlFlow` gives the units from
    `prior + 1` to `index - 1`. -/
def controlsBetween (unitAt : Nat → Option UnitKind) (prior index : Nat) : List Flow :=
  ((List.range (index - (prior + 1))).map fun k => ((unitAt (prior + 1 + k)).bind besideControlFlow).getD []).join

/-- The prefix of the paragraph `index`: the controls and its start break. -/
def controlPrefix (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (prior index : Nat) :
    List Flow :=
  controlsBetween unitAt prior index ++ (startBreak index).toList.map Flow.start

theorem besideControlFlow_controls (u : UnitKind) (fs : List Flow) (h : besideControlFlow u = some fs) :
    fs.all isControl = true := by
  cases u <;> simp only [besideControlFlow, Option.some.injEq] at h <;> subst h <;> rfl

theorem getD_controls (o : Option UnitKind) : ((o.bind besideControlFlow).getD []).all isControl = true := by
  cases o with
  | none => rfl
  | some u =>
    cases hu : besideControlFlow u with
    | none => simp only [Option.some_bind, hu, Option.getD_none, List.all_nil]
    | some fs => simp only [Option.some_bind, hu, Option.getD_some]; exact besideControlFlow_controls u fs hu

theorem all_append (a b : List Flow) : (a ++ b).all isControl = (a.all isControl && b.all isControl) := by
  induction a with
  | nil => rfl
  | cons x xs ih => simp only [List.cons_append, List.all_cons, ih, Bool.and_assoc]

theorem join_controls : ∀ (l : List (List Flow)), (∀ x, x ∈ l → x.all isControl = true) → l.join.all isControl = true
  | [], _ => rfl
  | x :: xs, h => by
    rw [List.join, all_append, h x (List.mem_cons_self x xs),
      join_controls xs (fun y hy => h y (List.mem_cons_of_mem x hy))]
    rfl

/-- The prefix of a paragraph beside a figure is controls only. -/
theorem controlPrefix_controls (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind)
    (prior index : Nat) : (controlPrefix unitAt startBreak prior index).all isControl = true := by
  rw [controlPrefix, all_append]
  have hc : (controlsBetween unitAt prior index).all isControl = true := by
    apply join_controls
    intro x hx
    obtain ⟨i, _, e⟩ := List.mem_map.mp hx
    rw [← e]; exact getD_controls _
  rw [hc]
  cases startBreak index <;> rfl

/-- The field `controls`: the prefix places no lines and no figures. -/
theorem root_adr0352_i5_base_controls (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind)
    (prior index : Nat) :
    sourceText (controlPrefix unitAt startBreak prior index) = [] ∧
      sourceFigs (controlPrefix unitAt startBreak prior index) = [] :=
  control_text _ (controlPrefix_controls unitAt startBreak prior index)

/-! ### The hold after a paragraph or a stanza

`paragraph` and `stanza` hold the cursor they leave for the lines the unit
keeps with what follows (`keepPhysicalNext`), where its style keeps any
(`snd (paraStartAndKeep unit) > 0`). -/

/-- `keepPhysicalNext`. -/
def keepPhysicalNext (sp wanted : Nat) (linesOnly : Bool) (st : St) : St :=
  waitForPrior (.keepNext sp) (max 1 wanted, linesOnly) st

/-- `held` of `paragraph` and `stanza`. -/
def held (keepAfter sp : Nat) (probe : St → Nat × Bool) (s : St) : St :=
  if 0 < keepAfter then keepPhysicalNext sp (probe s).1 (probe s).2 s else s

theorem step_held (keepAfter sp : Nat) (probe : St → Nat × Bool) (s : St) :
    Step s (held keepAfter sp probe s) [] [] := by
  unfold held
  split
  · exact step_waitForPrior _ _ s
  · exact Step.refl s

/-! ### The call of `paragraph`

`paragraph` composes the paragraph `index` again part by part.  The value
it stores in the table is the source with the lines committed before the
part and the lines composed for it (`combined`); the table reads of a value
its number of lines (`size`).  `combine a` is `combined` of the call `a`,
and `CallArgs` is what a call reads besides the hold and the combination:
the part composed (`composeAt`), and what `numberedLines` numbers its rows
from.  The rows of the call (`compose`) are the part's lines numbered as
`numberedLines` numbers them, one row for each line. -/

/-- What one call of `paragraph` reads besides the hold and `combined`:
    `part at' b start` is the lines and the breaks of the part composed at
    the cursor `at'` after `b` lines from the item `start` (`tailComposed`),
    `firstId` the id `numberedLines` numbers its rows from, and `itemAfter
    at' b start k` the item after the break of its line `k`. -/
structure CallArgs where
  part : St → Nat → Nat → List Line × List Nat
  firstId : St → Nat → Nat → Nat
  itemAfter : St → Nat → Nat → Nat → Nat
  afterUnits : St → Nat → Nat → List Nat
  items : Nat
  lastWanted : Nat
  follows : St → Bool
  keepAfter : Nat
  span : Nat
  probe : St → Nat × Bool
  keep : Keep

theorem zip_same_length {β γ : Type} : ∀ (a : List β) (b : List γ), a.length = b.length → (a.zip b).length = a.length
  | [], _, _ => rfl
  | _ :: _, [], h => by cases h
  | _ :: as, _ :: bs, h => by
    simp only [List.zip_cons_cons, List.length_cons]
    rw [zip_same_length as bs (by simpa using h)]

/-- The rows `numberedLines` gives the part (`zip [0 ..] (zip ids ls)`,
    `[0 ..]` cut at the number of lines): the line `k` with the id `firstId
    + k`, and the item after its break. -/
def CallArgs.compose (a : CallArgs) (at' : St) (b start : Nat) : List (Line × Nat) :=
  ((ids 0 (a.part at' b start).1.length).zip
      ((ids (a.firstId at' b start) (a.part at' b start).1.length).zip (a.part at' b start).1)).map
    fun e => ({ e.2.2 with id := e.2.1 }, a.itemAfter at' b start e.1)

/-- A row for each line of the part. -/
theorem root_adr0352_i5_call_rows (a : CallArgs) (at' : St) (b start : Nat) :
    (a.compose at' b start).length = (a.part at' b start).1.length := by
  simp only [CallArgs.compose, List.length_map]
  rw [zip_same_length _ _ (by rw [ids_length, zip_same_length _ _ (by rw [ids_length]), ids_length]), ids_length]

/-- What `combined` has: the lines committed (`countBefore` of them) and
    the rows the part composes. -/
def CombineSize {α : Type} (size : α → Nat) (combine : CallArgs → St → List Line → List Nat → Nat → α → α) : Prop :=
  ∀ a at' cl br start v, size (combine a at' cl br start v) = cl.length + (a.compose at' cl.length start).length

/-- The call: the value stored is `combine a`, and the hold is `held`. -/
def CallArgs.call {α : Type} (combine : CallArgs → St → List Line → List Nat → Nat → α → α) (a : CallArgs) :
    PartsCall α :=
  { compose := a.compose, part := a.part, combine := combine a,
    afterUnits := a.afterUnits, items := a.items, lastWanted := a.lastWanted, follows := a.follows,
    hold := held a.keepAfter a.span a.probe, keep := a.keep }

/-- The premise `callHold`. -/
theorem root_adr0352_i5_call_hold {α : Type} (combine : CallArgs → St → List Line → List Nat → Nat → α → α)
    (a : CallArgs) (s : St) : Step s ((a.call combine).hold s) [] [] :=
  step_held _ _ _ s

/-- The premise `callSize`, where `combine` has the lines `CombineSize` asks
    for: the part has a line for each row by `root_adr0352_i5_call_rows`. -/
theorem root_adr0352_i5_call_size {α : Type} (size : α → Nat)
    (combine : CallArgs → St → List Line → List Nat → Nat → α → α)
    (hcomb : CombineSize size combine) (a : CallArgs) : (a.call combine).Sized size :=
  ⟨hcomb a, fun at' b start => Nat.le_of_eq (root_adr0352_i5_call_rows a at' b start)⟩

/-- `combine` on a value type whose number of lines `setLines v n` sets
    (the number of lines itself, `fun _ n => n`, in
    `JobsRunsBaseBoundary.lean`). -/
def setCombine {α : Type} (setLines : α → Nat → α) (a : CallArgs) (at' : St) (cl : List Line) (_ : List Nat)
    (start : Nat) (v : α) : α :=
  setLines v (cl.length + (a.compose at' cl.length start).length)

theorem root_adr0352_i5_set_combine_size {α : Type} (size : α → Nat) (setLines : α → Nat → α)
    (hset : ∀ v n, size (setLines v n) = n) : CombineSize size (setCombine setLines) :=
  fun _ _ _ _ _ _ => hset _ _

/-! ### The base of the run

`runJob` reads, at the table `built` it starts from, the figure's first id
(`bUnitFirsts built ! job`), the indices `besideParagraphs` selects, and the
prefix of each paragraph; `jobsFrom` gives it the flows before the figure.
`engineBase` is the run with these, and with the hold of a stanza as
`held`; what else it reads (`BaseArgs`) is left as it is. -/

/-- What the run reads besides the table, the figure's id, the flows before
    it, the indices, the controls and the hold. -/
structure BaseArgs where
  extent : Int
  origin : St → Region → Int
  beside : Region → Int → Beside
  follows : Region → Int → Nat → List Nat → St → Nat → Except Failure (Nat × Bool × Bool)
  ahead : Nat → List (List Line) → List Flow
  orig : Nat → List Line

/-- The verse lines and paragraphs beside the figure at the table `t₁`, with
    the hold `held`. -/
def baseBeside {α : Type} (keepAfter spanOf : Nat → Nat) (args : (Nat → Option α) → BaseArgs) (region : Region)
    (origin : Int) (t₁ : Nat → Option α) : Beside :=
  { (args t₁).beside region origin with
    holds := fun i => 0 < keepAfter i,
    hold := fun i required linesOnly s => keepPhysicalNext (spanOf i) required linesOnly s }

/-- The run of the figure `job` after `prior` (and the list item `done`) at
    the table `t`, as `runJob` reads it. -/
def engineBase {α : Type} (m : FlowModel α) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) (unitAt : Nat → Option UnitKind)
    (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (verses : (Nat → Option α) → Option Nat → Option Nat → Nat → Region → Int → (Nat → Option α) → Nat →
      List Nat → St → Except Failure ((Nat → Option α) × St))
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : RunAtT (Nat → Option α) :=
  { pre := (m.withShape t).pre itemOf retain t prior done job,
    ident := (m.withShape t).firstOf t job,
    extent := (args t prior done job t).extent,
    origin := (args t prior done job t).origin,
    positions := besideGo (fun k => (t k).isSome) (controlAt m.current) (job + 1) (m.count - (job + 1)),
    table := t,
    first := fun _ _ => 0,
    beside := baseBeside keepAfter spanOf (args t prior done job),
    verses := verses t prior done job,
    controls := fun _ prior' index => controlPrefix unitAt startBreak prior' index,
    ahead := fun t₁ => (args t prior done job t₁).ahead,
    orig := fun t₁ => (args t prior done job t₁).orig,
    paragraph := fun _ _ _ _ _ _ => .error (.noProgress 0),
    next := fun _ _ t₁ _ _ _ => t₁ }

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_keys` with the run `engineBase` and the
    calls `CallArgs.call`: the premises `htable`, `hident`, `hpre`, `hpos`,
    `controls`, the hold of a stanza (`hold`), `callHold` and `callSize`
    are theorems.  Left are `hfig`, `compose`, `fallback`, `stanzaNext`,
    the conditions of the copy and of the first table, and that `combine`
    has the lines `CombineSize` asks for (`hcomb`). -/
theorem root_adr0352_i5_flow_jobsFromT_base {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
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
    (hfig : ∀ j, m.Wr j → m.current j = some .figure)
    (verses : (Nat → Option α) → Option Nat → Option Nat → Nat → Region → Int → (Nat → Option α) → Nat →
      List Nat → St → Except Failure ((Nat → Option α) × St))
    (hverses : ∀ t prior done job, ((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).Ok →
      ∀ region origin t₁ index later c t' s,
      ((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).InvAfter
        t₁ (idCount c) (index :: later) →
      verses t prior done job region origin t₁ index later c = .ok (t', s) →
      CountsN c s ∧ ((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).InvAfter
        t' (idCount s) (verseSpan ((engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses
          t prior done job).beside region origin t₁) index later).2)
    (vkeys : ∀ t prior done job region origin t₁ index later c t' s,
      verses t prior done job region origin t₁ index later c = .ok (t', s) → SameKeys t' t₁)
    (typed : ∀ k, (m.shape k).isSome = true → m.current k = some .paragraph)
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hshape : SameKeys t m.shape)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : idCount cursor = m.next)
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
        (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses t prior done job)) job c)
      part) none none t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before itemOf retain t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u => runPlacedT (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses t prior done job)) job c)
        part).shape none none jobs) ts s :=
  root_adr0352_i5_flow_jobsFromT_keys inner hi e m mok itemOf hkey hcont retain hret hretF after part
    (fun t prior done job region origin t₁ index later => (callArgs t prior done job region origin t₁ index later).call combine)
    (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses)
    (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) hfig
    (fun _ _ _ _ _ _ _ _ _ s => root_adr0352_i5_call_hold combine _ s)
    (fun _ _ _ _ _ _ _ _ _ => root_adr0352_i5_call_size m.size combine hcomb _)
    hverses vkeys
    (fun _ _ _ _ _ p index => root_adr0352_i5_base_controls unitAt startBreak p index)
    typed (fun _ _ _ _ => rfl) t cursor jobs t' s hshape hinc hjobs h0 h

end JobsRunsBase
