/- Root ADR 0352: the loop over the figures with the figures left to run.
   The equations of the table that `JobsRunsOuter` and `JobsRunsAfter` take
   for every figure hold of golem-typeset's flow only for the figures the
   loop can still reach: those after the last figure it ran, outside the
   list item it left.  Here the invariants of the loop see the figures left,
   so the equations are needed only under a guard on them. -/
import JobsRunsAfter

namespace JobsRunsGuard
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter

/-! ### The loop with the figures left

`A t prior done jobs n` holds at the start of `jobsFromT` (or of
`itemJobsT`) with the figures `jobs` left; `H t prior done job rest n` at
the start of the run of `job` with `rest` left after it.  The rest of a list
item is placed where the next figure, if any, is outside the item. -/

/-- `JobsStepsT` whose invariants see the figures left. -/
structure JobsStepsG {σ : Type} (j : JobsT σ) (P : JobPiece → St → List Nat × List Nat → Prop)
    (A : σ → Option Nat → Option Nat → List Nat → Nat → Prop)
    (H : σ → Option Nat → Option Nat → Nat → List Nat → Nat → Prop) : Prop where
  start : ∀ t prior done job rest n, j.itemOf job = none → A t prior done (job :: rest) n → H t prior done job rest n
  inItem : ∀ t prior next more key n, j.itemOf prior = some key → j.itemOf next = some key →
    A t (some prior) none (next :: more) n →
    H t (some prior) none next more n
  outside : ∀ t prior done job rest key c s, j.itemOf job = some key → A t prior done (job :: rest) (text c).length →
    j.outside t prior done job c = .ok s →
    ∃ u, P (.outside prior done job) c u ∧ Step c s u.1 u.2 ∧ H t prior done job rest (text s).length
  run : ∀ t prior done job rest c t' s, H t prior done job rest (text c).length →
    j.run t prior done job c = .ok (t', s) →
    ∃ u, P (.run prior done job) c u ∧ Step c s u.1 u.2 ∧ A t' (some job) none rest (text s).length
  itemRest : ∀ t key prior later c s, j.itemOf prior = some key →
    (∀ x, later.head? = some x → j.itemOf x ≠ some key) →
    A t (some prior) none later (text c).length → j.itemRest t key prior c = .ok s →
    ∃ u, P (.rest key prior) c u ∧ Step c s u.1 u.2 ∧ A t (some prior) (some key) later (text s).length
  finish : ∀ t prior done c s, A t prior done [] (text c).length → j.finish t prior done c = .ok s →
    ∃ u, P (.finish prior done) c u ∧ Step c s u.1 u.2
  retain : ∀ {α : Type} (t : σ) (trial : St → Except Failure (α × St)) (at' : St) (r : α × St),
    j.retain t trial at' = .ok r → ∃ s r', trial s = .ok r' ∧ r'.1 = r.1 ∧ Step at' s [] [] ∧ Step r'.2 r.2 [] []

/-- `I5_itemJobsT_steps` with the figures left: the item `key` holds the
    figure `prior`, and `itemJobsT` leaves `A` with the figures it returns. -/
theorem I5_itemJobsT_stepsG {σ : Type} (j : JobsT σ) (P : JobPiece → St → List Nat × List Nat → Prop)
    (A : σ → Option Nat → Option Nat → List Nat → Nat → Prop)
    (H : σ → Option Nat → Option Nat → Nat → List Nat → Nat → Prop)
    (hj : JobsStepsG j P A H) (key : Nat) :
    ∀ (later : List Nat) (prior : Nat) (t : σ) (cursor : St) (r : (σ × Nat × {l : List Nat // l.length ≤ later.length}) × St),
    j.itemOf prior = some key → A t (some prior) none later (text cursor).length →
    itemJobsT j key prior t cursor later = .ok r →
    (∃ ts, PieceSteps P cursor (itemPieces j.shape key prior later) ts r.2) ∧
      A r.1.1 (some r.1.2.1) (some key) r.1.2.2.val (text r.2).length
  | [], prior, t, cursor, r, hp, ha, h => by
    unfold itemJobsT itemEndT at h
    split at h
    · cases h
    · rename_i final e
      injection h with h; subst h
      obtain ⟨u, p, st, a⟩ := hj.itemRest _ _ _ [] _ _ hp (fun x hx => by cases hx) ha e
      exact ⟨⟨[u], PieceSteps.single p st⟩, a⟩
  | next :: more, prior, t, cursor, r, hp, ha, h => by
    unfold itemJobsT at h
    by_cases hk : j.itemOf next = some key
    · rw [if_pos hk] at h
      split at h
      · cases h
      · rename_i t' c e
        split at h
        · cases h
        · rename_i t'' last' left' hl' placed e'
          injection h with h; subst h
          obtain ⟨u, p, st, a⟩ := hj.run _ _ _ _ _ _ _ _ (hj.inItem _ _ _ _ _ _ hp hk ha) e
          obtain ⟨⟨ts, ch⟩, a'⟩ := I5_itemJobsT_stepsG j P A H hj key more next t' c _ hk a e'
          refine ⟨⟨u :: ts, ?_⟩, a'⟩
          show PieceSteps P cursor (itemPieces j.shape key prior (next :: more)) (u :: ts) placed
          simp only [itemPieces, JobsT.shape, hk, if_true]
          exact ⟨cursor, c, Step.refl _, p, st, ch⟩
    · rw [if_neg hk] at h
      unfold itemEndT at h
      split at h
      · cases h
      · rename_i final e
        injection h with h; subst h
        obtain ⟨u, p, st, a⟩ := hj.itemRest _ _ _ (next :: more) _ _ hp
          (fun x hx => by cases hx; exact hk) ha e
        refine ⟨⟨[u], ?_⟩, a⟩
        show PieceSteps P cursor (itemPieces j.shape key prior (next :: more)) [u] final
        simp only [itemPieces, JobsT.shape, hk, if_false]
        exact PieceSteps.single p st

/-- `I5_jobsFromT_steps` with the figures left. -/
theorem I5_jobsFromT_stepsG {σ : Type} (j : JobsT σ) (P : JobPiece → St → List Nat × List Nat → Prop)
    (A : σ → Option Nat → Option Nat → List Nat → Nat → Prop)
    (H : σ → Option Nat → Option Nat → Nat → List Nat → Nat → Prop)
    (hj : JobsStepsG j P A H) (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat) (t' : σ) (s : St)
    (ha : A t prior done jobs (text cursor).length) (h : jobsFromT j prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps P cursor (jobPieces j.shape prior done jobs) ts s := by
  match jobs with
  | [] =>
    rw [jobsFromT] at h
    split at h
    · cases h
    · rename_i final e
      injection h with h; injection h with _ h; subst h
      obtain ⟨u, p, st⟩ := hj.finish _ _ _ _ _ ha e
      rw [jobPieces]
      exact ⟨[u], PieceSteps.single p st⟩
  | job :: rest =>
    rw [jobsFromT] at h
    rw [jobPieces]
    split at h
    · rename_i key hkey
      have hkey' : j.shape.itemOf job = some key := hkey
      simp only [hkey']
      split at h
      · cases h
      · rename_i ready ho
        dsimp only at h
        split at h
        · cases h
        · rename_i placedT lastJob left hl pc hr
          obtain ⟨uo, po, so, hh⟩ := hj.outside _ _ _ _ _ _ _ _ hkey ha ho
          obtain ⟨s0, r', ht, hv, m0, m1⟩ := hj.retain _ _ _ _ hr
          try simp only at ht
          split at ht
          · cases ht
          · rename_i first firstCursor hrun
            have hh0 : H t prior done job rest (text s0).length := by rw [text_of_step m0]; exact hh
            obtain ⟨ur, pr, sr, ar⟩ := hj.run _ _ _ _ _ _ _ _ hh0 hrun
            obtain ⟨⟨ti, ci⟩, ai⟩ := I5_itemJobsT_stepsG j P A H hj key rest job first firstCursor r' hkey ar ht
            have fig := itemJobsT_figures j key job first firstCursor rest r' ht
            rw [hv] at fig ai
            have ai' : A placedT (some lastJob) (some key) left (text pc).length := by
              have e1 := text_of_step m1
              simp only at e1 ai
              rw [← e1] at ai; exact ai
            obtain ⟨tj, cj⟩ := I5_jobsFromT_stepsG j P A H hj (some lastJob) (some key) placedT pc left t' s ai' h
            simp only at fig
            rw [fig.1, fig.2] at cj
            refine ⟨uo :: ur :: (ti ++ tj), ?_⟩
            refine ⟨cursor, ready, Step.refl _, po, so, s0, firstCursor, m0, pr, sr, ?_⟩
            exact PieceSteps.append ci (PieceSteps.pre m1 cj)
    · rename_i hkey
      have hkey' : j.shape.itemOf job = none := hkey
      simp only [hkey']
      split at h
      · cases h
      · rename_i placedT placed hrun
        obtain ⟨ur, pr, sr, ar⟩ := hj.run _ _ _ _ _ _ _ _ (hj.start _ _ _ _ _ _ hkey ha) hrun
        obtain ⟨tj, cj⟩ := I5_jobsFromT_stepsG j P A H hj (some job) none placedT placed rest t' s ar h
        exact ⟨ur :: tj, cursor, placed, Step.refl _, pr, sr, cj⟩
termination_by jobs.length
decreasing_by
  all_goals simp_wf
  all_goals omega

/-! ### golem-typeset's loop under a guard

`G prior done jobs` is what the loop knows of the figures `jobs` left after
`prior` and the item `done`.  It passes from a figure to the figures after
it (`gnext`), and to the figures after a list item once the next figure is
outside the item (`gend`).  The equations of the table and the runs are
needed only where `G` holds. -/

/-- `root_adr0352_i5_engine_jobsFromT_steps` with the equations of the table
    and the runs needed only under the guard `G`. -/
theorem root_adr0352_i5_engine_jobsFromT_stepsG {σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (itemOf : Nat → Option Nat) (before : σ → Option Nat → Option Nat → Nat → List Flow)
    (rest : σ → Nat → Nat → List Flow) (after : σ → Option Nat → Option Nat → List Flow)
    (run : σ → Option Nat → Option Nat → Nat → St → Except Failure (σ × St)) (part : Option PartUnit)
    (R : σ → Option Nat → Option Nat → Nat → St → List Nat × List Nat → Prop)
    (nextFirst : σ → Option Nat → Option Nat → Nat) (ident : σ → Option Nat → Option Nat → Nat → Nat)
    (pre : σ → Option Nat → Option Nat → Nat → List Flow)
    (G : Option Nat → Option Nat → List Nat → Prop)
    (gnext : ∀ prior done job later, G prior done (job :: later) → G (some job) none later)
    (gend : ∀ prior key later, itemOf prior = some key → (∀ x, later.head? = some x → itemOf x ≠ some key) →
      G (some prior) none later → G (some prior) (some key) later)
    (hstart : ∀ t prior done job later, G prior done (job :: later) → itemOf job = none →
      ident t prior done job = nextFirst t prior done + (sourceText (pre t prior done job)).length)
    (hitem : ∀ t prior next more key, G (some prior) none (next :: more) → itemOf prior = some key →
      itemOf next = some key →
      ident t (some prior) none next = nextFirst t (some prior) none + (sourceText (pre t (some prior) none next)).length)
    (houtside : ∀ t prior done job later key, G prior done (job :: later) → itemOf job = some key →
      ident t prior done job = nextFirst t prior done + (sourceText (before t prior done job)).length +
        (sourceText (pre t prior done job)).length)
    (hrest : ∀ t key prior later, G (some prior) none later → itemOf prior = some key →
      nextFirst t (some prior) (some key) = nextFirst t (some prior) none + (sourceText (rest t key prior)).length)
    (hr : ∀ t prior done job later c t' s, G prior done (job :: later) →
      ident t prior done job = (text c).length + (sourceText (pre t prior done job)).length →
      run t prior done job c = .ok (t', s) →
      ∃ u, R t prior done job c u ∧ Step c s u.1 u.2 ∧ nextFirst t' (some job) none = (text s).length)
    (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat) (t' : σ) (s : St)
    (g0 : G prior done jobs) (h0 : nextFirst t prior done = (text cursor).length)
    (h : jobsFromT (engineJobsT inner e itemOf before rest after run part) prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT before rest after R) cursor
      (jobPieces (engineJobsT inner e itemOf before rest after run part).shape prior done jobs) ts s := by
  refine I5_jobsFromT_stepsG _ _ (fun t prior done jobs n => nextFirst t prior done = n ∧ G prior done jobs)
    (fun t prior done job later n => ident t prior done job = n + (sourceText (pre t prior done job)).length ∧
      G prior done (job :: later))
    ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ prior done t cursor jobs t' s ⟨h0, g0⟩ h
  · intro t prior done job later n hk ⟨ha, g⟩
    exact ⟨by rw [hstart t prior done job later g hk, ha], g⟩
  · intro t prior next more key n hp hk ⟨ha, g⟩
    exact ⟨by rw [hitem t prior next more key g hp hk, ha], g⟩
  · intro t prior done job later key c s hk ⟨ha, g⟩ ho
    have st := step_placeAll inner hi e c _ s ho
    refine ⟨_, ⟨t, rfl⟩, st, ?_, g⟩
    rw [houtside t prior done job later key g hk, ha, st.1, List.length_append]
  · intro t prior done job later c t' s ⟨ha, g⟩ hrun
    obtain ⟨u, p, st, n⟩ := hr t prior done job later c t' s g ha hrun
    exact ⟨u, ⟨t, p⟩, st, n, gnext prior done job later g⟩
  · intro t key prior later c s hp hh ⟨ha, g⟩ ho
    have st := step_placeAll inner hi e c _ s ho
    refine ⟨_, ⟨t, rfl⟩, st, ?_, gend prior key later hp hh g⟩
    rw [hrest t key prior later g hp, ha, st.1, List.length_append]
  · intro t prior done c s _ ho
    exact ⟨_, ⟨t, rfl⟩, step_placeAll inner hi e c _ s ho⟩
  · intro α t trial at' r h
    cases part with
    | some u => exact CausalBoundary.retainPart_retains e u trial at' r h
    | none => exact ⟨at', r, h, rfl, Step.refl _, Step.refl _⟩

/-- `root_adr0352_i5_engine_jobsFromT_after` with the equations of the table
    (`hstart`, `hitem`, `houtside`, `hrest`, `hafter`) needed only under the
    guard `G`. -/
theorem root_adr0352_i5_engine_jobsFromT_afterG {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (itemOf : Nat → Option Nat) (before : (Nat → Option α) → Option Nat → Option Nat → Nat → List Flow)
    (rest : (Nat → Option α) → Nat → Nat → List Flow) (after : (Nat → Option α) → Option Nat → Option Nat → List Flow)
    (part : Option PartUnit)
    (r : (Nat → Option α) → Option Nat → Option Nat → Nat → EngineRun α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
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
    (typed : ∀ t prior done job k, ((base t prior done job).table k).isSome = true →
      (r t prior done job).current k = some .paragraph)
    (hpos : ∀ t prior done job, (base t prior done job).positions =
      besideGo (fun k => ((base t prior done job).table k).isSome) (controlAt (r t prior done job).current)
        ((r t prior done job).owner + 1) ((r t prior done job).count - ((r t prior done job).owner + 1)))
    (hid : ∀ t prior done job, (base t prior done job).ident = (r t prior done job).ownerFirst (base t prior done job).table)
    (nextFirst : (Nat → Option α) → Option Nat → Option Nat → Nat)
    (G : Option Nat → Option Nat → List Nat → Prop)
    (ok : ∀ t prior done job later, G prior done (job :: later) → (r t prior done job).Ok)
    (gnext : ∀ prior done job later, G prior done (job :: later) → G (some job) none later)
    (gend : ∀ prior key later, itemOf prior = some key → (∀ x, later.head? = some x → itemOf x ≠ some key) →
      G (some prior) none later → G (some prior) (some key) later)
    (hstart : ∀ t prior done job later, G prior done (job :: later) → itemOf job = none →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (base t prior done job).pre).length)
    (hitem : ∀ t prior next more key, G (some prior) none (next :: more) → itemOf prior = some key →
      itemOf next = some key →
      (base t (some prior) none next).ident =
        nextFirst t (some prior) none + (sourceText (base t (some prior) none next).pre).length)
    (houtside : ∀ t prior done job later key, G prior done (job :: later) → itemOf job = some key →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (before t prior done job)).length +
        (sourceText (base t prior done job).pre).length)
    (hrest : ∀ t key prior later, G (some prior) none later → itemOf prior = some key →
      nextFirst t (some prior) (some key) = nextFirst t (some prior) none + (sourceText (rest t key prior)).length)
    (hafter : ∀ t prior done job later t₁, G prior done (job :: later) →
      nextFirst t₁ (some job) none = (r t prior done job).after t₁)
    (prior done : Option Nat) (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (g0 : G prior done jobs) (h0 : nextFirst t prior done = (text cursor).length)
    (h : jobsFromT (engineJobsT inner e itemOf before rest after
      (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c) part)
      prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT before rest after
        (fun t prior done job c u => runPlacedT ((r t prior done job).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf before rest after
        (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c)
        part).shape prior done jobs) ts s :=
  root_adr0352_i5_engine_jobsFromT_stepsG inner hi e itemOf before rest after _ part _ nextFirst
    (fun t prior done job => (base t prior done job).ident) (fun t prior done job => (base t prior done job).pre)
    G gnext gend hstart hitem houtside hrest
    (fun t prior done job later c t' s g ha hrun =>
      let ⟨p, n⟩ := root_adr0352_i5_engine_runAtT_after inner hi e (r t prior done job) (ok t prior done job later g)
        (base t prior done job) (compose t prior done job) (fallback t prior done job) (hold t prior done job)
        (stanzaNext t prior done job) (controls t prior done job) (typed t prior done job) (hpos t prior done job)
        (hid t prior done job) job c t' s ha hrun
      let ⟨u, pl, st⟩ := p
      ⟨u, pl, st, by rw [hafter t prior done job later t' g, n]⟩)
    prior done t cursor jobs t' s g0 h0 h

end JobsRunsGuard
