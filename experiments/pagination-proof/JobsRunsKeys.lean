/- Root ADR 0352: the keys of the table the loop over the figures hands on.
   A run stores compositions only at keys the table has (`adjustBeside`), so
   every table the loop reaches has the keys of the table it started from.
   The loop carries this, so `typed` is needed only of the first table, and
   the classification of the units, which golem-typeset reads from the table
   it holds, is that of the first table wherever the loop reads it. -/
import JobsRunsFlow

namespace JobsRunsKeys
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow

/-! ### A run keeps the keys of the table -/

/-- Two tables with the same keys. -/
def SameKeys {α : Type} (a b : Nat → Option α) : Prop := ∀ k, (a k).isSome = (b k).isSome

theorem SameKeys.trans {α : Type} {a b c : Nat → Option α} (h : SameKeys a b) (h' : SameKeys b c) : SameKeys a c :=
  fun k => (h k).trans (h' k)

/-- Where each paragraph hands on a table that keeps `Q`, so does the loop. -/
theorem paragraphsT_keeps {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (Q : σ → Prop)
    (hq : ∀ t index later c, Q t → Q (p.table t index later c))
    (prior : Nat) (t : σ) (cursor : St) (indices : List Nat) (t' : σ) (s : St) (ht : Q t)
    (h : paragraphsT env region p prior t cursor indices = .ok (t', s)) : Q t' := by
  match indices with
  | [] =>
    simp only [paragraphsT, Except.ok.injEq, Prod.mk.injEq] at h
    rw [← h.1]; exact ht
  | index :: later =>
    rw [paragraphsT] at h
    split at h
    · cases h
    · split at h
      · split at h
        · cases h
        · split at h
          · cases h
          · split at h
            · cases h
            · exact paragraphsT_keeps env region p Q hq _ _ _ _ t' s (hq t index later _ ht) h
      · split at h
        · cases h
        · split at h
          · cases h
          · exact paragraphsT_keeps env region p Q hq index _ _ later t' s (hq t index later _ ht) h
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-- golem-typeset's paragraph hands on a table with the keys it was given. -/
theorem table_keys {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) :
    SameKeys (r.table env region origin t index later c) t := by
  intro k
  cases hk : r.trial env region origin t index later c with
  | error f => simp only [EngineRun.table, hk]
  | ok v =>
    obtain ⟨⟨at', b, start⟩, s'⟩ := v
    simp only [EngineRun.table, hk]
    exact root_adr0352_i5_adjust_preserves_domain _ _ _ _

/-- The table a run of golem-typeset returns has the keys of the table it
    starts from. -/
theorem root_adr0352_i5_engine_runAtT_keys {α : Type} (inner : Inner) (e : Env) (r : EngineRun α)
    (base : RunAtT (Nat → Option α)) (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) : SameKeys t base.table := by
  unfold runAtT at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · rename_i t1 placed hpl
        injection h with h; injection h with h1 _; subst h1
        refine paragraphsT_keeps e _ _ (fun t => SameKeys t base.table) ?_ job base.table _ _ _ placed
          (fun _ => rfl) hpl
        intro t index later c ht k
        dsimp only [engineParasT, EngineRun.runAtT]
        exact (table_keys r e _ _ t index later c k).trans (ht k)

/-! ### The loop carries the keys

`K` is what the loop knows of the table it holds; a run keeps it where the
table it returns has the keys of the table it started from (`hK`).  The
premises that read the table are needed only where `K` holds. -/

/-- `root_adr0352_i5_engine_jobsFromT_afterG` with the invariant `K` of the
    table: `typed`, `hid`, the owners of each run and the equations of the
    table are needed only of tables that keep `K`. -/
theorem root_adr0352_i5_engine_jobsFromT_keysG {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (itemOf : Nat → Option Nat) (before : (Nat → Option α) → Option Nat → Option Nat → Nat → List Flow)
    (rest : (Nat → Option α) → Nat → Nat → List Flow) (after : (Nat → Option α) → Option Nat → Option Nat → List Flow)
    (part : Option PartUnit)
    (r : (Nat → Option α) → Option Nat → Option Nat → Nat → EngineRun α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (K : (Nat → Option α) → Prop)
    (hK : ∀ t prior done job t₁, K t → SameKeys t₁ (base t prior done job).table → K t₁)
    (compose : ∀ t prior done job region origin t₁ c i,
      lineIds (((base t prior done job).beside region origin t₁).compose c i) =
        ids (text c).length (((base t prior done job).beside region origin t₁).compose c i).length)
    (fallback : ∀ t prior done job region origin t₁ i later c s,
      ((base t prior done job).stanza region origin t₁).fallback i later c = .ok s → Counts c s)
    (hold : ∀ t prior done job region origin t₁ i req l s,
      Step s (((base t prior done job).beside region origin t₁).hold i req l s) [] [])
    (stanzaNext : ∀ t prior done job region origin t₁ index later c s n,
      (r t prior done job).InvAfter t₁ (text c).length (index :: later) →
      stanza e region ((base t prior done job).beside region origin t₁) ((base t prior done job).stanza region origin t₁)
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2
        (((base t prior done job).beside region origin t₁).keepOf index) true c
        (verseSpan ((base t prior done job).beside region origin t₁) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      (r t prior done job).InvAfter ((r t prior done job).table e region origin t₁ index later c) (text s).length
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2)
    (controls : ∀ t prior done job t₁ p index,
      sourceText ((base t prior done job).controls t₁ p index) = [] ∧
        sourceFigs ((base t prior done job).controls t₁ p index) = [])
    (typed : ∀ t prior done job k, K t → ((base t prior done job).table k).isSome = true →
      (r t prior done job).current k = some .paragraph)
    (hpos : ∀ t prior done job, (base t prior done job).positions =
      besideGo (fun k => ((base t prior done job).table k).isSome) (controlAt (r t prior done job).current)
        ((r t prior done job).owner + 1) ((r t prior done job).count - ((r t prior done job).owner + 1)))
    (hid : ∀ t prior done job, K t →
      (base t prior done job).ident = (r t prior done job).ownerFirst (base t prior done job).table)
    (nextFirst : (Nat → Option α) → Option Nat → Option Nat → Nat)
    (G : Option Nat → Option Nat → List Nat → Prop)
    (ok : ∀ t prior done job later, K t → G prior done (job :: later) → (r t prior done job).Ok)
    (gnext : ∀ prior done job later, G prior done (job :: later) → G (some job) none later)
    (gend : ∀ prior key later, itemOf prior = some key → (∀ x, later.head? = some x → itemOf x ≠ some key) →
      G (some prior) none later → G (some prior) (some key) later)
    (hstart : ∀ t prior done job later, K t → G prior done (job :: later) → itemOf job = none →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (base t prior done job).pre).length)
    (hitem : ∀ t prior next more key, K t → G (some prior) none (next :: more) → itemOf prior = some key →
      itemOf next = some key →
      (base t (some prior) none next).ident =
        nextFirst t (some prior) none + (sourceText (base t (some prior) none next).pre).length)
    (houtside : ∀ t prior done job later key, K t → G prior done (job :: later) → itemOf job = some key →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (before t prior done job)).length +
        (sourceText (base t prior done job).pre).length)
    (hrest : ∀ t key prior later, K t → G (some prior) none later → itemOf prior = some key →
      nextFirst t (some prior) (some key) = nextFirst t (some prior) none + (sourceText (rest t key prior)).length)
    (hafter : ∀ t prior done job later t₁, K t → K t₁ → G prior done (job :: later) →
      nextFirst t₁ (some job) none = (r t prior done job).after t₁)
    (prior done : Option Nat) (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (k0 : K t) (g0 : G prior done jobs) (h0 : nextFirst t prior done = (text cursor).length)
    (h : jobsFromT (engineJobsT inner e itemOf before rest after
      (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c) part)
      prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT before rest after
        (fun t prior done job c u => runPlacedT ((r t prior done job).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf before rest after
        (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c)
        part).shape prior done jobs) ts s := by
  refine I5_jobsFromT_stepsG _ _ (fun t prior done jobs n => (nextFirst t prior done = n ∧ G prior done jobs) ∧ K t)
    (fun t prior done job later n =>
      ((base t prior done job).ident = n + (sourceText (base t prior done job).pre).length ∧
        G prior done (job :: later)) ∧ K t)
    ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ prior done t cursor jobs t' s ⟨⟨h0, g0⟩, k0⟩ h
  · intro t prior done job later n hk ⟨⟨ha, g⟩, kt⟩
    exact ⟨⟨by rw [hstart t prior done job later kt g hk, ha], g⟩, kt⟩
  · intro t prior next more key n hp hk ⟨⟨ha, g⟩, kt⟩
    exact ⟨⟨by rw [hitem t prior next more key kt g hp hk, ha], g⟩, kt⟩
  · intro t prior done job later key c s hk ⟨⟨ha, g⟩, kt⟩ ho
    have st := step_placeAll inner hi e c _ s ho
    refine ⟨_, ⟨t, rfl⟩, st, ⟨?_, g⟩, kt⟩
    rw [houtside t prior done job later key kt g hk, ha, st.1, List.length_append]
  · intro t prior done job later c t' s ⟨⟨ha, g⟩, kt⟩ hrun
    have kt' := hK t prior done job t' kt (root_adr0352_i5_engine_runAtT_keys inner e _ _ job c t' s hrun)
    obtain ⟨⟨u, pl, st⟩, n⟩ := root_adr0352_i5_engine_runAtT_after inner hi e (r t prior done job)
      (ok t prior done job later kt g) (base t prior done job) (compose t prior done job) (fallback t prior done job)
      (hold t prior done job) (stanzaNext t prior done job) (controls t prior done job)
      (fun k => typed t prior done job k kt) (hpos t prior done job) (hid t prior done job kt) job c t' s ha hrun
    exact ⟨u, ⟨t, pl⟩, st, ⟨by rw [hafter t prior done job later t' kt kt' g, n], gnext prior done job later g⟩, kt'⟩
  · intro t key prior later c s hp hh ⟨⟨ha, g⟩, kt⟩ ho
    have st := step_placeAll inner hi e c _ s ho
    refine ⟨_, ⟨t, rfl⟩, st, ⟨?_, gend prior key later hp hh g⟩, kt⟩
    rw [hrest t key prior later kt g hp, ha, st.1, List.length_append]
  · intro t prior done c s _ ho
    exact ⟨_, ⟨t, rfl⟩, step_placeAll inner hi e c _ s ho⟩
  · intro α t trial at' r h
    cases part with
    | some u => exact CausalBoundary.retainPart_retains e u trial at' r h
    | none => exact ⟨at', r, h, rfl, Step.refl _, Step.refl _⟩

/-! ### The classification of the units at the table the loop holds

golem-typeset classifies the units (`classifiedParts`) at the table it
holds, `FlowModel` at the fixed table `shape`.  The classification reads
only the keys, so at every table with the keys of `shape` the two agree. -/

/-- The classification reads only the keys of the table. -/
theorem classifiedParts_keys {α : Type} (a b : Nat → Option α) (h : SameKeys a b) (skip : Nat → Bool) :
    ∀ (slots : List CountSlot) start, classifiedParts a skip start slots = classifiedParts b skip start slots := by
  intro slots
  induction slots with
  | nil => intro _; rfl
  | cons slot later ih =>
    intro start
    simp only [classifiedParts, ih]
    congr 1
    cases slot with
    | table n => rfl
    | ordinary n =>
      show (if skip start || (a start).isSome then ((0 : Nat), (none : Option Nat)) else (n, none)) =
        (if skip start || (b start).isSome then ((0 : Nat), (none : Option Nat)) else (n, none))
      rw [h start]
    | wrapped =>
      show (if skip start || (a start).isSome then ((0 : Nat), (none : Option Nat)) else (1, some start)) =
        (if skip start || (b start).isSome then ((0 : Nat), (none : Option Nat)) else (1, some start))
      rw [h start]

end JobsRunsKeys

namespace JobsRunsFlow.FlowModel
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsKeys
variable {α : Type} (m : FlowModel α)

/-- The copy that classifies the units at the table `t`, as golem-typeset
    does at the table it holds. -/
def withShape (t : Nat → Option α) : FlowModel α := { m with shape := t }

theorem withShape_parts (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).parts = m.parts :=
  classifiedParts_keys t m.shape h m.skip m.slots 0

theorem withShape_counts (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).counts = m.counts := by
  funext u
  show unitContributions u m.current m.count m.size (m.withShape t).parts = _
  rw [m.withShape_parts t h]; rfl

theorem withShape_flow (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).flow = m.flow := by
  funext u
  show emitFlows (m.emit u) m.keyOf 0 m.next ((m.withShape t).counts u) = _
  rw [m.withShape_counts t h]; rfl

theorem withShape_firstOf (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).firstOf = m.firstOf := by
  funext u j
  show m.next + ownedRows (((m.withShape t).counts u).take j) = _
  rw [m.withShape_counts t h]; rfl

theorem withShape_remaining (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).remaining = m.remaining := by
  funext u prior done
  cases prior <;> cases done <;>
    simp only [remaining, afterPrior, m.withShape_flow t h, m.withShape_firstOf t h]

theorem withShape_nextFirst (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).nextFirst = m.nextFirst := by
  funext u prior done
  show (m.withShape t).next + (textOf ((m.withShape t).flow u)).length - (textOf ((m.withShape t).remaining u prior done)).length = _
  rw [m.withShape_flow t h, m.withShape_remaining t h]; rfl

theorem withShape_beforeJob (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).beforeJob = m.beforeJob := by
  funext u prior done job
  show ((m.withShape t).remaining u prior done).takeWhile (fun e => !isWrappedAt ((m.withShape t).firstOf u job) e.2) = _
  rw [m.withShape_remaining t h, m.withShape_firstOf t h]; rfl

theorem withShape_rest (t : Nat → Option α) (h : SameKeys t m.shape) : (m.withShape t).rest = m.rest := by
  funext u key prior
  show (((m.withShape t).remaining u (some prior) none).takeWhile (fun e => e.1 == some key)).map Prod.snd = _
  rw [m.withShape_remaining t h]; rfl

theorem withShape_pre (t : Nat → Option α) (h : SameKeys t m.shape) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) : (m.withShape t).pre itemOf retain = m.pre itemOf retain := by
  funext u prior done job
  simp only [pre, m.withShape_beforeJob t h]

theorem withShape_before (t : Nat → Option α) (h : SameKeys t m.shape) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) : (m.withShape t).before itemOf retain = m.before itemOf retain := by
  funext u prior done job
  simp only [before, m.withShape_beforeJob t h]

theorem withShape_run (t : Nat → Option α) (h : SameKeys t m.shape) (job : Nat)
    (call : Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α) : (m.withShape t).run job call = m.run job call := by
  unfold run withShape
  rw [classifiedParts_keys t m.shape h m.skip]

end JobsRunsFlow.FlowModel

namespace JobsRunsKeys
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow

/-! ### The loop over the figures at the table it holds -/

open FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT` with the units classified at the table
    the loop holds, as golem-typeset classifies them, and `typed` only of
    the keys of `shape`: the first table has the keys of `shape`, and every
    table the loop reaches keeps them. -/
theorem root_adr0352_i5_flow_jobsFromT_keys {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (mok : m.Ok)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (call : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (htable : ∀ t prior done job, (base t prior done job).table = t)
    (hident : ∀ t prior done job, (base t prior done job).ident = (m.withShape t).firstOf t job)
    (hpre : ∀ t prior done job, (base t prior done job).pre = (m.withShape t).pre itemOf retain t prior done job)
    (hfig : ∀ j, m.Wr j → m.current j = some .figure)
    (callHold : ∀ t prior done job region origin t₁ index later s,
      Step s ((call t prior done job region origin t₁ index later).hold s) [] [])
    (callSize : ∀ t prior done job region origin t₁ index later at' b start v,
      m.size ((call t prior done job region origin t₁ index later).combine at' b start v) =
        b + ((call t prior done job region origin t₁ index later).compose at' b start).length)
    (compose : ∀ t prior done job region origin t₁ c i,
      lineIds (((base t prior done job).beside region origin t₁).compose c i) =
        ids (text c).length (((base t prior done job).beside region origin t₁).compose c i).length)
    (fallback : ∀ t prior done job region origin t₁ i later c s,
      ((base t prior done job).stanza region origin t₁).fallback i later c = .ok s → Counts c s)
    (hold : ∀ t prior done job region origin t₁ i req l s,
      Step s (((base t prior done job).beside region origin t₁).hold i req l s) [] [])
    (stanzaNext : ∀ t prior done job region origin t₁ index later c s n,
      ((m.withShape t).run job (call t prior done job)).InvAfter t₁ (text c).length (index :: later) →
      stanza e region ((base t prior done job).beside region origin t₁) ((base t prior done job).stanza region origin t₁)
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2
        (((base t prior done job).beside region origin t₁).keepOf index) true c
        (verseSpan ((base t prior done job).beside region origin t₁) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      ((m.withShape t).run job (call t prior done job)).InvAfter
        (((m.withShape t).run job (call t prior done job)).table e region origin t₁ index later c) (text s).length
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2)
    (controls : ∀ t prior done job t₁ p index,
      sourceText ((base t prior done job).controls t₁ p index) = [] ∧
        sourceFigs ((base t prior done job).controls t₁ p index) = [])
    (typed : ∀ k, (m.shape k).isSome = true → m.current k = some .paragraph)
    (hpos : ∀ t prior done job, (base t prior done job).positions =
      besideGo (fun k => ((base t prior done job).table k).isSome) (controlAt m.current) (job + 1) (m.count - (job + 1)))
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hshape : SameKeys t m.shape)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : (text cursor).length = m.next)
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) job c)
      part) none none t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before itemOf retain t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u => runPlacedT (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have facts : ∀ prior done job later, m.G prior done (job :: later) →
      m.Wr job ∧ (∀ p, prior = some p → m.Wr p ∧ p < job) ∧ (∀ key, done = some key → m.keyOf job ≠ some key) :=
    fun prior done job later g =>
      let hj := g.2.2 job (List.mem_cons_self _ _)
      ⟨hj.1, fun p hp => ⟨g.2.1 p hp, hj.2.1 p hp⟩, hj.2.2⟩
  have keyed : ∀ key j, itemOf j = some key → (∀ i, itemOf i = some key → m.keyOf i = some key) := by
    intro key j hj i hi
    rcases hkey with hk | hk
    · rw [hk j] at hj; cases hj
    · rw [← hk]; exact hi
  have g0 : m.G none none jobs := by
    refine ⟨hinc, ?_, ?_⟩
    · intro p hp; cases hp
    · intro j hj
      refine ⟨hjobs j hj, ?_, ?_⟩
      · intro p hp; cases hp
      · intro k hk; cases hk
  exact root_adr0352_i5_engine_jobsFromT_keysG inner hi e itemOf (fun t => (m.withShape t).before itemOf retain t)
    (fun t => (m.withShape t).rest t) after part
    (fun t prior done job => (m.withShape t).run job (call t prior done job)) base (fun t => SameKeys t m.shape)
    (fun t prior done job t₁ _ h₁ => by dsimp only; rw [htable] at h₁; exact h₁.trans ‹SameKeys t m.shape›)
    compose fallback hold stanzaNext controls
    (fun t prior done job k kt hk => by dsimp only; rw [htable] at hk; exact typed k ((kt k).symm.trans hk))
    hpos
    (fun t prior done job kt => by dsimp only; rw [hident, htable, m.withShape_firstOf t kt, m.withShape_run t kt, ownerFirst_run])
    (fun t => (m.withShape t).nextFirst t) m.G
    (fun t prior done job later kt g => by
      dsimp only
      rw [m.withShape_run t kt]
      exact m.run_ok job _ (hfig job (facts prior done job later g).1) (callHold t prior done job) (callSize t prior done job))
    m.gnext (m.gend itemOf hkey hcont)
    (fun t prior done job later kt g hk => by
      dsimp only
      obtain ⟨hj, hp, hd⟩ := facts prior done job later g
      rw [hident, hpre, m.withShape_firstOf t kt, m.withShape_pre t kt, m.withShape_nextFirst t kt]
      exact m.root_adr0352_i5_flow_start mok itemOf retain hret t prior done job hj hp hd hk)
    (fun t prior next more key kt g hip hin => by
      dsimp only
      obtain ⟨hj, hp, _⟩ := facts (some prior) none next more g
      obtain ⟨hwp, hlt⟩ := hp prior rfl
      rw [hident, hpre, m.withShape_firstOf t kt, m.withShape_pre t kt, m.withShape_nextFirst t kt]
      exact m.root_adr0352_i5_flow_item mok itemOf retain key (keyed key prior hip) hcont t prior next hwp hj hlt hip hin)
    (fun t prior done job later key kt g hk => by
      dsimp only
      obtain ⟨hj, hp, hd⟩ := facts prior done job later g
      rw [hident, hpre, m.withShape_firstOf t kt, m.withShape_pre t kt, m.withShape_nextFirst t kt, m.withShape_before t kt]
      exact m.root_adr0352_i5_flow_outside mok itemOf retain hret t prior done job key hj hp hd hk)
    (fun t key prior _ kt _ _ => by
      dsimp only
      rw [m.withShape_nextFirst t kt, m.withShape_rest t kt]; exact m.root_adr0352_i5_flow_rest t key prior)
    (fun t prior done job later t₁ kt k₁ g => by
      dsimp only
      rw [m.withShape_nextFirst t₁ k₁, m.withShape_run t kt]
      exact m.root_adr0352_i5_flow_after mok t₁ job (facts prior done job later g).1 (call t prior done job))
    none none t cursor jobs t' s hshape g0
    (by dsimp only; rw [m.withShape_nextFirst t hshape, m.root_adr0352_i5_flow_h0, h0]) h

end JobsRunsKeys
