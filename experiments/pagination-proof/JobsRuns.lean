/- Root ADR 0352: the premise `hr` of `root_adr0352_i5_engine_jobs_steps`,
   what the run of a figure places, for golem-typeset's `runJob` whatever
   flows, figures and tables come before the figure. -/
import JobsSteps

namespace JobsRuns
open PhysicalPagination JobsSteps

/-- `stepPhysicalPrefix` with the settings `inner`: each flow of the prefix
    placed with the rest of the prefix and the following flows ahead.
    `checkPhysicalNotes`, which only fails, is left out. -/
def prefixStep (inner : Inner) (e : Env) (st : St) (following : List Flow) : List Flow → Except Failure St
  | [] => .ok st
  | f :: rest =>
    match placeNext inner e st f (rest ++ following) with
    | .error x => .error x
    | .ok s => prefixStep inner e s following rest

theorem step_prefixStep (inner : Inner) (hi : InnerOk inner) (e : Env) (following : List Flow) :
    ∀ (flows : List Flow) (st s : St), prefixStep inner e st following flows = .ok s →
    Step st s (sourceText flows) (sourceFigs flows)
  | [], st, s, h => by simp only [prefixStep, Except.ok.injEq] at h; subst h; exact Step.refl _
  | f :: rest, st, s, h => by
    simp only [prefixStep] at h
    split at h
    · cases h
    · rename_i s1 e1
      have := (step_placeNext inner hi e st f _ s1 e1).trans (step_prefixStep inner hi e following rest s1 s h)
      simpa [sourceText, sourceFigs] using this

/-- The copy of `CausalBoundary` is `prefixStep` at its settings. -/
theorem prefixStep_causal (e : Env) (following : List Flow) :
    ∀ (flows : List Flow) (st : St),
    prefixStep CausalBoundary.inner e st following flows = CausalBoundary.stepPrefix e st following flows
  | [], _ => rfl
  | f :: rest, st => by
    simp only [prefixStep, CausalBoundary.stepPrefix]
    cases placeNext CausalBoundary.inner e st f (rest ++ following) with
    | error x => rfl
    | ok s => exact prefixStep_causal e following rest s

/-- The flows `besideControlFlow` gives (`FSpace`, `FBreak`, `FNoBreak`,
    `FNoBreakLines`, `FNeedLines`, `FAdjustLines`, `FBlank`, `FKeepNext`,
    `FMaster`) and the start break a paragraph beside a figure begins with
    (`FSection`). -/
def isControl : Flow → Bool
  | .space _ | .brk _ | .noBreak | .noBreakLines _ | .needLines _ | .adjustLines _ | .blank _
  | .keepNext _ _ | .master _ | .start _ => true
  | _ => false

/-- Controls place no lines and no figures. -/
theorem control_text : ∀ (fs : List Flow), fs.all isControl = true → sourceText fs = [] ∧ sourceFigs fs = []
  | [], _ => ⟨rfl, rfl⟩
  | f :: fs, h => by
    simp only [List.all_cons, Bool.and_eq_true] at h
    have ih := control_text fs h.2
    cases f <;> simp_all [isControl, sourceText, sourceFigs, flowText, flowFigs]

/-- What `runJob` reads for one figure, as golem-typeset computes it from
    the table `built` when the run starts: the flows before the figure
    (`prefix`, any flows), the figure's id (`bUnitFirsts built ! job`) and
    exclusion length, the origin of the paragraphs beside it (from the
    anchored cursor), their indices (`besideParagraphs`), and what the loop
    over them reads: `Beside` and `StanzaArgs` for the exclusion, the
    controls between two of them with the start break of the second
    (`controlsBetween` and `FSection`), the flow the rows of a paragraph or
    a stanza make ahead of the controls (`FParagraph` or `FStanza`), the
    rows of the verse lines not tried, and `paragraph`. -/
structure RunAt where
  pre : List Flow
  ident : Nat
  extent : Int
  origin : St → Region → Int
  positions : List Nat
  beside : Region → Int → Beside
  stanza : Region → Int → StanzaArgs
  controls : Nat → Nat → List Flow
  ahead : Nat → List (List Line) → List Flow
  orig : Nat → List Line
  paragraph : Region → Int → Nat → List Nat → St → Except Failure St

/-- The loop's `preliminary` (`stepPhysicalCursor` of the controls) and
    `ready` (`stepPhysicalPrefix` of the controls with the rows ahead). -/
def engineParas (inner : Inner) (e : Env) (r : RunAt) (region : Region) (origin : Int) : Paras :=
  { preliminary := fun prior index at' => placeAll inner e at' (r.controls prior index),
    ready := fun prior index at' rows => prefixStep inner e at' (r.ahead index rows) (r.controls prior index),
    orig := r.orig,
    paragraph := r.paragraph region origin }

/-- `runJob` of `causalFreeFlow`: the prefix placed with the wrapped figure
    ahead and the figure begun (`beginPhysicalWrapAfter`), the paragraphs
    beside it (`paragraphs`, after the figure `job`), and the wrap ended
    (`endPhysicalWrap`). -/
def runAt (inner : Inner) (e : Env) (r : RunAt) (job : Nat) (at' : St) : Except Failure St :=
  match prefixStep inner e at' [.wrapped r.ident r.extent []] r.pre with
  | .error f => .error f
  | .ok ready =>
    match beginWrap e ready r.ident r.extent with
    | .error f => .error f
    | .ok (anchored, region) =>
      match paragraphs e region (r.beside region (r.origin anchored region)) (r.stanza region (r.origin anchored region))
          (engineParas inner e r region (r.origin anchored region)) job anchored r.positions with
      | .error f => .error f
      | .ok placed => .ok (endWrap region placed)

/-- The run of `engineJobs`: what `runJob` reads for the figure `job` after
    `prior` (and the list item `done`) at the cursor `at'`. -/
def engineRun (inner : Inner) (e : Env) (args : Option Nat → Option Nat → Nat → St → RunAt) :
    Option Nat → Option Nat → Nat → St → Except Failure St :=
  fun prior done job at' => runAt inner e (args prior done job at') job at'

/-- The premises of `I5_paragraphs_counts` for the paragraphs beside the
    figure, but `ready`, which the controls give: `compose` numbers the
    rows from the text at its cursor, the fallback of a verse line and
    `paragraph` add lines numbered on from the text at their cursor, the
    hold places nothing, and the controls place no lines and no figures. -/
structure RunCounts (r : RunAt) : Prop where
  compose : ∀ region origin c i,
    lineIds ((r.beside region origin).compose c i) = ids (text c).length ((r.beside region origin).compose c i).length
  fallback : ∀ region origin i later c s, (r.stanza region origin).fallback i later c = .ok s → Counts c s
  hold : ∀ region origin i req l s, Step s ((r.beside region origin).hold i req l s) [] []
  paragraph : ∀ region origin index later c s, r.paragraph region origin index later c = .ok s → Counts c s
  controls : ∀ prior index, sourceText (r.controls prior index) = [] ∧ sourceFigs (r.controls prior index) = []

/-- What a run from `c` places: the lines and figures of the prefix, the
    figure's id, and lines numbered on from the text then placed. -/
def runPlaced (r : RunAt) (c : St) (t : List Nat × List Nat) : Prop :=
  ∃ n, t = (sourceText r.pre ++ [r.ident] ++ ids ((text c).length + (sourceText r.pre).length + 1) n, sourceFigs r.pre)

/-- The controls give `ready` its premise in `I5_paragraphs_counts`. -/
theorem engineParas_ready (inner : Inner) (hi : InnerOk inner) (e : Env) (r : RunAt) (hc : RunCounts r)
    (region : Region) (origin : Int) :
    ∀ prior index c rows s, (engineParas inner e r region origin).ready prior index c rows = .ok s → Counts c s := by
  intro prior index c rows s h
  have st := step_prefixStep inner hi e _ _ c s h
  rw [(hc.controls prior index).1, (hc.controls prior index).2] at st
  exact Counts.ofStep st

/-- A run places the lines and figures of the flows before the figure, in
    their order, then the figure's id, then lines numbered on from the text
    placed, whatever the prefix holds. -/
theorem I5_runAt_steps (inner : Inner) (hi : InnerOk inner) (e : Env) (r : RunAt) (hc : RunCounts r) (job : Nat)
    (c s : St) (h : runAt inner e r job c = .ok s) : ∃ t, runPlaced r c t ∧ Step c s t.1 t.2 := by
  unfold runAt at h
  split at h
  · cases h
  · rename_i ready hready
    split at h
    · cases h
    · rename_i anchored region hbw
      split at h
      · cases h
      · rename_i placed hpl
        injection h with h; subst h
        have s1 := step_prefixStep inner hi e _ _ c ready hready
        have s2 := CausalBoundary.step_beginWrap e ready _ _ _ hbw
        obtain ⟨n, s3⟩ := I5_paragraphs_counts e region _ _ _ (hc.compose region _)
          (fun i later c s h => hc.fallback region _ i later c s h) (fun i req l s => hc.hold region _ i req l s)
          (engineParas_ready inner hi e r hc region _)
          (fun index later c s h => hc.paragraph region _ index later c s h) job anchored _ placed hpl
        have s4 := step_endWrap region placed
        have la : (text anchored).length = (text c).length + (sourceText r.pre).length + 1 := by
          rw [s2.1, s1.1]; simp only [List.length_append, List.length_cons, List.length_nil]
        rw [la] at s3
        exact ⟨_, ⟨n, rfl⟩, by simpa using ((s1.trans s2).trans s3).trans s4⟩

/-- Where the figure's id is the number of lines and figures' ids placed
    before it (`bUnitFirsts` agrees with the cursor) and the prefix is
    numbered on from the text at the cursor, a run continues the numbering
    of the text: it places the ids from `(text c).length` on. -/
theorem runPlaced_numbered (r : RunAt) (c : St) (t : List Nat × List Nat) (h : runPlaced r c t)
    (hp : sourceText r.pre = ids (text c).length (sourceText r.pre).length)
    (ha : r.ident = (text c).length + (sourceText r.pre).length) :
    ∃ m, t.1 = ids (text c).length m := by
  obtain ⟨n, rfl⟩ := h
  refine ⟨(sourceText r.pre).length + (n + 1), ?_⟩
  show sourceText r.pre ++ [r.ident] ++ ids ((text c).length + (sourceText r.pre).length + 1) n = _
  rw [← ids_append, ← hp, ha]
  simp [ids]

/-- `jobsFrom` on the jobs of `causalFreeFlow`, the runs those of
    `runJob`, places the lines and figures of each piece once and in order:
    a run the prefix before its figure, the figure's id and lines numbered
    on from the text placed, given only the premises of the paragraphs
    beside each figure (`RunCounts`). -/
theorem root_adr0352_i5_engine_runs_steps (inner : Inner) (hi : InnerOk inner) (e : Env) (itemOf : Nat → Option Nat)
    (before : Option Nat → Option Nat → Nat → St → List Flow) (rest : Nat → Nat → St → List Flow)
    (after : Option Nat → Option Nat → St → List Flow)
    (args : Option Nat → Option Nat → Nat → St → RunAt) (part : Option PartUnit)
    (hc : ∀ prior done job c, RunCounts (args prior done job c))
    (prior done : Option Nat) (cursor s : St) (jobs : List Nat)
    (h : jobsFrom (engineJobs inner e itemOf before rest after (engineRun inner e args) part) prior done cursor jobs = .ok s) :
    ∃ ts, PieceSteps (engineP before rest after (fun prior done job c t => runPlaced (args prior done job c) c t)) cursor
      (jobPieces (engineJobs inner e itemOf before rest after (engineRun inner e args) part) prior done jobs) ts s :=
  root_adr0352_i5_engine_jobsFrom_steps inner hi e itemOf before rest after (engineRun inner e args) part _
    (fun prior done job c s h => I5_runAt_steps inner hi e (args prior done job c) (hc prior done job c) job c s h)
    prior done cursor s jobs h

/-! ### The runs of `CausalBoundary` are runs of `runAt`

`CausalBoundary.runJob` reads its prefix, the figure's id and the loop's
arguments from a manuscript `Ms`; it is `runAt` of `msRun`, and the lemmas
of `CausalBoundary` give `RunCounts`.  So the general theorem covers the
copy that check.sh compares with golem-typeset on the 4864 manuscripts. -/

/-- What `CausalBoundary.runJob` reads for the figure `job`. -/
def msRun (e : Env) (m : CausalBoundary.Ms) (prior : Option Nat) (job : Nat) (at' : St) : RunAt :=
  { pre := CausalBoundary.prefixFlows m prior job at',
    ident := CausalBoundary.wrapIdent m prior job at',
    extent := CausalBoundary.extent m.w,
    origin := fun _ region => (region.map (·.2.2)).getD 0 - CausalBoundary.extent m.w,
    positions := (CausalBoundary.besides m job).filter (fun i => 0 < CausalBoundary.chars m i),
    beside := CausalBoundary.beside m,
    stanza := CausalBoundary.stanzaArgs e m job,
    controls := CausalBoundary.controlsBetween m,
    ahead := fun index rows =>
      if CausalBoundary.isVerse m index then [.stanza defaultKeep rows] else rows.map (.paragraph defaultKeep ·),
    orig := CausalBoundary.orig m job,
    paragraph := fun region origin index later at' =>
      let (lastWanted, wanted) := CausalBoundary.binding m index
      CausalBoundary.paragraphAt e m job region origin index later defaultKeep lastWanted wanted at' }

theorem engineParas_ms (e : Env) (m : CausalBoundary.Ms) (prior : Option Nat) (job : Nat) (at' : St)
    (region : Region) (origin : Int) :
    engineParas CausalBoundary.inner e (msRun e m prior job at') region origin = CausalBoundary.paras e m job region origin := by
  simp only [engineParas, CausalBoundary.paras, msRun, prefixStep_causal]

theorem runJob_runAt (e : Env) (m : CausalBoundary.Ms) (prior : Option Nat) (job : Nat) (c : St) :
    CausalBoundary.runJob e m prior job c = runAt CausalBoundary.inner e (msRun e m prior job c) job c := by
  simp only [CausalBoundary.runJob, runAt, engineParas_ms, prefixStep_causal]
  rfl

theorem msRun_counts (e : Env) (m : CausalBoundary.Ms) (prior : Option Nat) (job : Nat) (c : St) :
    RunCounts (msRun e m prior job c) where
  compose := fun region origin a i => CausalBoundary.compose_ids m region origin a i
  fallback := fun region origin i later a s h =>
    CausalBoundary.paragraphAt_counts e m job region origin i later _ _ _ a s h
  hold := fun _ _ _ _ _ s => CausalBoundary.step_holdNext _ _ s
  paragraph := fun region origin index later a s h => by
    simp only [msRun] at h
    exact CausalBoundary.paragraphAt_counts e m job region origin index later _ _ _ a s h
  controls := fun prior index => CausalBoundary.controlsBetween_text m prior index

/-- On the manuscripts of `CausalBoundary`, a run places what the general
    theorem says. -/
theorem runJob_placed (e : Env) (m : CausalBoundary.Ms) (prior : Option Nat) (job : Nat) (c s : St)
    (h : CausalBoundary.runJob e m prior job c = .ok s) :
    ∃ t, runPlaced (msRun e m prior job c) c t ∧ Step c s t.1 t.2 := by
  rw [runJob_runAt] at h
  exact I5_runAt_steps _ (level_ok 1) e _ (msRun_counts e m prior job c) job c s h

end JobsRuns
