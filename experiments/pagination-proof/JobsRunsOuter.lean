/- Root ADR 0352: golem-typeset's `jobsFrom` with the table `built` it hands
   from one run of a figure to the next, and the premise `ha` of
   `JobsRunsStart.root_adr0352_i5_engine_runAtT_start` from an invariant of
   the table that the loop carries. -/
import JobsRunsStart

namespace JobsRunsOuter
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart

/-! ### The loop over the figures, with the table it hands on

golem-typeset's `jobsFrom` and `itemJobs` hand the next run the table
`built` the run before it returned (`placedBuilt`, `firstBuilt`,
`nextBuilt`), and the rest of a list item returns the table it was given.
A retained list item runs its trial from the table the item started with.
`JobsT` gives the pieces of `Jobs` as functions of that table `σ`; a run
returns the table with the cursor. -/

/-- What `jobsFrom` reads, at each table. -/
structure JobsT (σ : Type) where
  itemOf : Nat → Option Nat
  outside : σ → Option Nat → Option Nat → Nat → St → Except Failure St
  run : σ → Option Nat → Option Nat → Nat → St → Except Failure (σ × St)
  itemRest : σ → Nat → Nat → St → Except Failure St
  finish : σ → Option Nat → Option Nat → St → Except Failure St
  retain : {α : Type} → σ → (St → Except Failure (α × St)) → St → Except Failure (α × St)

/-- The end of `itemJobs` with the table: the rest of the item after the
    figure `prior` returns the table it was given. -/
def itemEndT {σ : Type} (j : JobsT σ) (key prior : Nat) (t : σ) (cursor : St) (later : List Nat) :
    Except Failure ((σ × Nat × {l : List Nat // l.length ≤ later.length}) × St) :=
  match j.itemRest t key prior cursor with
  | .error e => .error e
  | .ok final => .ok ((t, prior, ⟨later, Nat.le_refl _⟩), final)

/-- `itemJobs` with the table: each later figure of the item runs from the
    table the run before it returned (`nextBuilt`). -/
def itemJobsT {σ : Type} (j : JobsT σ) (key prior : Nat) (t : σ) (cursor : St) :
    (later : List Nat) → Except Failure ((σ × Nat × {l : List Nat // l.length ≤ later.length}) × St)
  | next :: more =>
    if j.itemOf next = some key then
      match j.run t (some prior) none next cursor with
      | .error e => .error e
      | .ok (t', nextCursor) =>
        match itemJobsT j key next t' nextCursor more with
        | .error e => .error e
        | .ok ((t'', last, ⟨left, hl⟩), placed) =>
          .ok ((t'', last, ⟨left, by simp only [List.length_cons]; omega⟩), placed)
    else itemEndT j key prior t cursor (next :: more)
  | [] => itemEndT j key prior t cursor []

set_option linter.unusedVariables false in
/-- `jobsFrom` with the table: each run starts from the table the run
    before it returned, and the loop returns the last table with the cursor. -/
def jobsFromT {σ : Type} (j : JobsT σ) (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat) :
    Except Failure (σ × St) :=
  match jobs with
  | [] =>
    match j.finish t prior done cursor with
    | .error e => .error e
    | .ok s => .ok (t, s)
  | job :: rest =>
    match j.itemOf job with
    | some key =>
      match j.outside t prior done job cursor with
      | .error e => .error e
      | .ok ready =>
        let trial : St → Except Failure ((σ × Nat × {l : List Nat // l.length ≤ rest.length}) × St) := fun at' =>
          match j.run t prior done job at' with
          | .error e => .error e
          | .ok (first, firstCursor) => itemJobsT j key job first firstCursor rest
        match j.retain t trial ready with
        | .error e => .error e
        | .ok ((placedT, lastJob, ⟨left, hl⟩), placedCursor) =>
          jobsFromT j (some lastJob) (some key) placedT placedCursor left
    | none =>
      match j.run t prior done job cursor with
      | .error e => .error e
      | .ok (placedT, placed) => jobsFromT j (some job) none placedT placed rest
termination_by jobs.length
decreasing_by
  all_goals simp_wf
  all_goals omega

/-- The pieces of the loop read only `itemOf`, so `jobPieces` and
    `itemPieces` take them from this `Jobs`, whose other fields are not read. -/
def JobsT.shape {σ : Type} (j : JobsT σ) : Jobs :=
  { itemOf := j.itemOf, outside := fun _ _ _ c => .ok c, run := fun _ _ _ c => .ok c,
    itemRest := fun _ _ c => .ok c, finish := fun _ _ c => .ok c, retain := fun trial c => trial c }

/-- What `itemJobsT` leaves: the figures after the item, and the last figure
    of the item, as `I5_itemJobs_figures`. -/
theorem itemJobsT_figures {σ : Type} (j : JobsT σ) (key prior : Nat) (t : σ) (cursor : St) (later : List Nat)
    (r : (σ × Nat × {l : List Nat // l.length ≤ later.length}) × St) (h : itemJobsT j key prior t cursor later = .ok r) :
    r.1.2.2.val = later.dropWhile (fun x => j.itemOf x = some key) ∧
      r.1.2.1 = (prior :: later.takeWhile (fun x => j.itemOf x = some key)).getLast (by simp) := by
  induction later generalizing prior t cursor with
  | nil =>
    unfold itemJobsT itemEndT at h
    split at h
    · cases h
    · injection h with h; subst h; simp [List.getLast]
  | cons next more ih =>
    unfold itemJobsT at h
    by_cases hk : j.itemOf next = some key
    · rw [if_pos hk] at h
      split at h
      · cases h
      · rename_i t' c _
        split at h
        · cases h
        · rename_i t'' last' left' hl' placed e
          injection h with h; subst h
          have ⟨a, b⟩ := ih next t' c _ e
          refine ⟨by simp only at a ⊢; rw [a]; simp [List.dropWhile, hk], ?_⟩
          simp only at b ⊢; rw [b]; simp [List.takeWhile, hk, List.getLast]
    · rw [if_neg hk] at h
      unfold itemEndT at h
      split at h
      · cases h
      · injection h with h; subst h
        simp [List.dropWhile, List.takeWhile, hk, List.getLast]

/-! ### The invariant the loop carries

`A t prior done n` is what holds at the start of `jobsFrom` after `prior`
(and the item `done`) at the table `t` and a cursor whose text has `n`
lines and figures' ids; `H t prior done job n` is what holds at the start
of the run of `job` at such a cursor.  Each piece takes one to the next:
the flows before a list item from `A` to `H`, a run from `H` to `A` after
its figure at the table it returns, the rest of an item from `A` after its
last figure to `A` after the item.  Where no flows come first, `A` gives
`H` at the same cursor. -/

/-- `JobsSteps` with the table and the invariants `A` and `H`. -/
structure JobsStepsT {σ : Type} (j : JobsT σ) (P : JobPiece → St → List Nat × List Nat → Prop)
    (A : σ → Option Nat → Option Nat → Nat → Prop) (H : σ → Option Nat → Option Nat → Nat → Nat → Prop) : Prop where
  start : ∀ t prior done job n, j.itemOf job = none → A t prior done n → H t prior done job n
  inItem : ∀ t prior next key n, j.itemOf next = some key → A t (some prior) none n → H t (some prior) none next n
  outside : ∀ t prior done job key c s, j.itemOf job = some key → A t prior done (text c).length →
    j.outside t prior done job c = .ok s →
    ∃ u, P (.outside prior done job) c u ∧ Step c s u.1 u.2 ∧ H t prior done job (text s).length
  run : ∀ t prior done job c t' s, H t prior done job (text c).length → j.run t prior done job c = .ok (t', s) →
    ∃ u, P (.run prior done job) c u ∧ Step c s u.1 u.2 ∧ A t' (some job) none (text s).length
  itemRest : ∀ t key prior c s, A t (some prior) none (text c).length → j.itemRest t key prior c = .ok s →
    ∃ u, P (.rest key prior) c u ∧ Step c s u.1 u.2 ∧ A t (some prior) (some key) (text s).length
  finish : ∀ t prior done c s, A t prior done (text c).length → j.finish t prior done c = .ok s →
    ∃ u, P (.finish prior done) c u ∧ Step c s u.1 u.2
  retain : ∀ {α : Type} (t : σ) (trial : St → Except Failure (α × St)) (at' : St) (r : α × St),
    j.retain t trial at' = .ok r → ∃ s r', trial s = .ok r' ∧ r'.1 = r.1 ∧ Step at' s [] [] ∧ Step r'.2 r.2 [] []

/-- `itemJobsT` places the lines and figures of its pieces, each once and in
    order, and leaves `A` after the item at the table it returns. -/
theorem I5_itemJobsT_steps {σ : Type} (j : JobsT σ) (P : JobPiece → St → List Nat × List Nat → Prop)
    (A : σ → Option Nat → Option Nat → Nat → Prop) (H : σ → Option Nat → Option Nat → Nat → Nat → Prop)
    (hj : JobsStepsT j P A H) (key : Nat) :
    ∀ (later : List Nat) (prior : Nat) (t : σ) (cursor : St) (r : (σ × Nat × {l : List Nat // l.length ≤ later.length}) × St),
    A t (some prior) none (text cursor).length → itemJobsT j key prior t cursor later = .ok r →
    (∃ ts, PieceSteps P cursor (itemPieces j.shape key prior later) ts r.2) ∧
      A r.1.1 (some r.1.2.1) (some key) (text r.2).length
  | [], prior, t, cursor, r, ha, h => by
    unfold itemJobsT itemEndT at h
    split at h
    · cases h
    · rename_i final e
      injection h with h; subst h
      obtain ⟨u, p, st, a⟩ := hj.itemRest _ _ _ _ _ ha e
      exact ⟨⟨[u], PieceSteps.single p st⟩, a⟩
  | next :: more, prior, t, cursor, r, ha, h => by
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
          obtain ⟨u, p, st, a⟩ := hj.run _ _ _ _ _ _ _ (hj.inItem _ _ _ _ _ hk ha) e
          obtain ⟨⟨ts, ch⟩, a'⟩ := I5_itemJobsT_steps j P A H hj key more next t' c _ a e'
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
        obtain ⟨u, p, st, a⟩ := hj.itemRest _ _ _ _ _ ha e
        refine ⟨⟨[u], ?_⟩, a⟩
        show PieceSteps P cursor (itemPieces j.shape key prior (next :: more)) [u] final
        simp only [itemPieces, JobsT.shape, hk, if_false]
        exact PieceSteps.single p st

/-- `jobsFromT` places the lines and figures of its pieces (`jobPieces`),
    each piece once and in order, where `A` holds at its start and the
    pieces keep the invariants (`JobsStepsT`); in particular each run starts
    where `H` holds. -/
theorem I5_jobsFromT_steps {σ : Type} (j : JobsT σ) (P : JobPiece → St → List Nat × List Nat → Prop)
    (A : σ → Option Nat → Option Nat → Nat → Prop) (H : σ → Option Nat → Option Nat → Nat → Nat → Prop)
    (hj : JobsStepsT j P A H) (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat) (t' : σ) (s : St)
    (ha : A t prior done (text cursor).length) (h : jobsFromT j prior done t cursor jobs = .ok (t', s)) :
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
          obtain ⟨uo, po, so, hh⟩ := hj.outside _ _ _ _ _ _ _ hkey ha ho
          obtain ⟨s0, r', ht, hv, m0, m1⟩ := hj.retain _ _ _ _ hr
          try simp only at ht
          split at ht
          · cases ht
          · rename_i first firstCursor hrun
            have hh0 : H t prior done job (text s0).length := by rw [text_of_step m0]; exact hh
            obtain ⟨ur, pr, sr, ar⟩ := hj.run _ _ _ _ _ _ _ hh0 hrun
            obtain ⟨⟨ti, ci⟩, ai⟩ := I5_itemJobsT_steps j P A H hj key rest job first firstCursor r' ar ht
            have fig := itemJobsT_figures j key job first firstCursor rest r' ht
            rw [hv] at fig ai
            have ai' : A placedT (some lastJob) (some key) (text pc).length := by
              have e1 := text_of_step m1
              simp only at e1 ai
              rw [← e1] at ai; exact ai
            obtain ⟨tj, cj⟩ := I5_jobsFromT_steps j P A H hj (some lastJob) (some key) placedT pc left t' s ai' h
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
        obtain ⟨ur, pr, sr, ar⟩ := hj.run _ _ _ _ _ _ _ (hj.start _ _ _ _ _ hkey ha) hrun
        obtain ⟨tj, cj⟩ := I5_jobsFromT_steps j P A H hj (some job) none placedT placed rest t' s ar h
        exact ⟨ur :: tj, cursor, placed, Step.refl _, pr, sr, cj⟩
termination_by jobs.length
decreasing_by
  all_goals simp_wf
  all_goals omega

/-! ### golem-typeset's loop: `ha` from the first id of the next unit

golem-typeset computes the flows between the figures from the table
(`remainingKeyed prior done built`), so here they are functions of the
table.  The invariant `A` is that the first id the table `t` gives the next
unit after `prior` and `done` (`nextFirst`) is the length of the text at
the cursor; `H` is the premise `ha` of a run, that the figure's id is the
length of the text and the lines of the flows before it.  So the part of
`ha` that depends on the cursor is carried by the loop, and what is left
are equations of the table alone (`hstart`, `hitem`, `houtside`, `hrest`)
and what a run returns (`hnext`). -/

/-- The jobs of `causalFreeFlow` with the table: the flows before an item,
    the rest of an item and the flows after the last figure stepped through
    with `stepPhysicalCursor` (`placeAll`), a list item retained by
    `retainPhysicalPart` (`retainPart`) when the composition keeps parts,
    and the run of a figure, given. -/
def engineJobsT {σ : Type} (inner : Inner) (e : Env) (itemOf : Nat → Option Nat)
    (before : σ → Option Nat → Option Nat → Nat → List Flow) (rest : σ → Nat → Nat → List Flow)
    (after : σ → Option Nat → Option Nat → List Flow)
    (run : σ → Option Nat → Option Nat → Nat → St → Except Failure (σ × St)) (part : Option PartUnit) : JobsT σ :=
  { itemOf := itemOf,
    outside := fun t prior done job at' => placeAll inner e at' (before t prior done job),
    run := run,
    itemRest := fun t key prior at' => placeAll inner e at' (rest t key prior),
    finish := fun t prior done at' => placeAll inner e at' (after t prior done),
    retain := fun _ trial at' => match part with
      | some u => CausalBoundary.retainPart e u trial at'
      | none => trial at' }

/-- What each piece of `engineJobsT` places at some table: the lines and
    figures of its flows, in their order; a run what `R` says. -/
def enginePT {σ : Type} (before : σ → Option Nat → Option Nat → Nat → List Flow) (rest : σ → Nat → Nat → List Flow)
    (after : σ → Option Nat → Option Nat → List Flow)
    (R : σ → Option Nat → Option Nat → Nat → St → List Nat × List Nat → Prop) :
    JobPiece → St → List Nat × List Nat → Prop
  | .outside prior done job, _, u =>
    ∃ t, u = (sourceText (before t prior done job), sourceFigs (before t prior done job))
  | .run prior done job, c, u => ∃ t, R t prior done job c u
  | .rest key prior, _, u => ∃ t, u = (sourceText (rest t key prior), sourceFigs (rest t key prior))
  | .finish prior done, _, u => ∃ t, u = (sourceText (after t prior done), sourceFigs (after t prior done))

/-- `jobsFromT` on the jobs of `causalFreeFlow` places the lines and figures
    of each piece once and in order, where the first id of the next unit is
    the length of the text at the start.  Each run is given only at a
    cursor where `ha` holds (`hr`): the loop derives `ha` from the first id
    of the next unit, the flows before the figure (`hstart`, `hitem`,
    `houtside`) and the rest of an item (`hrest`), which are equations of
    the table, and from the first id a run leaves (in `hr`). -/
theorem root_adr0352_i5_engine_jobsFromT_steps {σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (itemOf : Nat → Option Nat) (before : σ → Option Nat → Option Nat → Nat → List Flow)
    (rest : σ → Nat → Nat → List Flow) (after : σ → Option Nat → Option Nat → List Flow)
    (run : σ → Option Nat → Option Nat → Nat → St → Except Failure (σ × St)) (part : Option PartUnit)
    (R : σ → Option Nat → Option Nat → Nat → St → List Nat × List Nat → Prop)
    (nextFirst : σ → Option Nat → Option Nat → Nat) (ident : σ → Option Nat → Option Nat → Nat → Nat)
    (pre : σ → Option Nat → Option Nat → Nat → List Flow)
    (hstart : ∀ t prior done job, itemOf job = none →
      ident t prior done job = nextFirst t prior done + (sourceText (pre t prior done job)).length)
    (hitem : ∀ t prior next key, itemOf next = some key →
      ident t (some prior) none next = nextFirst t (some prior) none + (sourceText (pre t (some prior) none next)).length)
    (houtside : ∀ t prior done job key, itemOf job = some key →
      ident t prior done job = nextFirst t prior done + (sourceText (before t prior done job)).length +
        (sourceText (pre t prior done job)).length)
    (hrest : ∀ t key prior,
      nextFirst t (some prior) (some key) = nextFirst t (some prior) none + (sourceText (rest t key prior)).length)
    (hr : ∀ t prior done job c t' s, ident t prior done job = (text c).length + (sourceText (pre t prior done job)).length →
      run t prior done job c = .ok (t', s) →
      ∃ u, R t prior done job c u ∧ Step c s u.1 u.2 ∧ nextFirst t' (some job) none = (text s).length)
    (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat) (t' : σ) (s : St)
    (h0 : nextFirst t prior done = (text cursor).length)
    (h : jobsFromT (engineJobsT inner e itemOf before rest after run part) prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT before rest after R) cursor
      (jobPieces (engineJobsT inner e itemOf before rest after run part).shape prior done jobs) ts s := by
  refine I5_jobsFromT_steps _ _ (fun t prior done n => nextFirst t prior done = n)
    (fun t prior done job n => ident t prior done job = n + (sourceText (pre t prior done job)).length)
    ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ prior done t cursor jobs t' s h0 h
  · intro t prior done job n hk ha
    rw [hstart t prior done job hk, ha]
  · intro t prior next key n hk ha
    rw [hitem t prior next key hk, ha]
  · intro t prior done job key c s hk ha ho
    have st := step_placeAll inner hi e c _ s ho
    refine ⟨_, ⟨t, rfl⟩, st, ?_⟩
    rw [houtside t prior done job key hk, ha, st.1, List.length_append]
  · intro t prior done job c t' s ha hrun
    obtain ⟨u, p, st, n⟩ := hr t prior done job c t' s ha hrun
    exact ⟨u, ⟨t, p⟩, st, n⟩
  · intro t key prior c s ha ho
    have st := step_placeAll inner hi e c _ s ho
    refine ⟨_, ⟨t, rfl⟩, st, ?_⟩
    rw [hrest t key prior, ha, st.1, List.length_append]
  · intro t prior done c s _ ho
    exact ⟨_, ⟨t, rfl⟩, step_placeAll inner hi e c _ s ho⟩
  · intro α t trial at' r h
    cases part with
    | some u => exact CausalBoundary.retainPart_retains e u trial at' r h
    | none => exact ⟨at', r, h, rfl, Step.refl _, Step.refl _⟩

/-- The previous theorem with the runs those of golem-typeset's `runJob`
    (`JobsRunsStart.root_adr0352_i5_engine_runAtT_start`): the premise `ha`
    of each run is gone, and each run places the lines and figures of its
    prefix, the figure's id and lines numbered on from the text.  What is
    left of a run is that the table it returns gives the next unit the
    length of the text it leaves (`hnext`). -/
theorem root_adr0352_i5_engine_jobsFromT_runs {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (itemOf : Nat → Option Nat) (before : (Nat → Option α) → Option Nat → Option Nat → Nat → List Flow)
    (rest : (Nat → Option α) → Nat → Nat → List Flow) (after : (Nat → Option α) → Option Nat → Option Nat → List Flow)
    (part : Option PartUnit)
    (r : (Nat → Option α) → Option Nat → Option Nat → Nat → EngineRun α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (ok : ∀ t prior done job, (r t prior done job).Ok)
    (compose : ∀ t prior done job region origin t₁ c i,
      lineIds (((base t prior done job).beside region origin t₁).compose c i) =
        ids (text c).length (((base t prior done job).beside region origin t₁).compose c i).length)
    (fallback : ∀ t prior done job region origin t₁ i later c s,
      ((base t prior done job).stanza region origin t₁).fallback i later c = .ok s → Counts c s)
    (hold : ∀ t prior done job region origin t₁ i req l s,
      Step s (((base t prior done job).beside region origin t₁).hold i req l s) [] [])
    (stanzaNext : ∀ t prior done job region origin t₁ index later c s n,
      (r t prior done job).Inv t₁ (text c).length (index :: later) →
      stanza e region ((base t prior done job).beside region origin t₁) ((base t prior done job).stanza region origin t₁)
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2
        (((base t prior done job).beside region origin t₁).keepOf index) true c
        (verseSpan ((base t prior done job).beside region origin t₁) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      (r t prior done job).Inv ((r t prior done job).table e region origin t₁ index later c) (text s).length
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
    (hstart : ∀ t prior done job, itemOf job = none →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (base t prior done job).pre).length)
    (hitem : ∀ t prior next key, itemOf next = some key →
      (base t (some prior) none next).ident =
        nextFirst t (some prior) none + (sourceText (base t (some prior) none next).pre).length)
    (houtside : ∀ t prior done job key, itemOf job = some key →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (before t prior done job)).length +
        (sourceText (base t prior done job).pre).length)
    (hrest : ∀ t key prior,
      nextFirst t (some prior) (some key) = nextFirst t (some prior) none + (sourceText (rest t key prior)).length)
    (hnext : ∀ t prior done job c t' s,
      (base t prior done job).ident = (text c).length + (sourceText (base t prior done job).pre).length →
      runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c = .ok (t', s) →
      nextFirst t' (some job) none = (text s).length)
    (prior done : Option Nat) (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (h0 : nextFirst t prior done = (text cursor).length)
    (h : jobsFromT (engineJobsT inner e itemOf before rest after
      (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c) part)
      prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT before rest after
        (fun t prior done job c u => runPlacedT ((r t prior done job).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf before rest after
        (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c)
        part).shape prior done jobs) ts s :=
  root_adr0352_i5_engine_jobsFromT_steps inner hi e itemOf before rest after _ part _ nextFirst
    (fun t prior done job => (base t prior done job).ident) (fun t prior done job => (base t prior done job).pre)
    hstart hitem houtside hrest
    (fun t prior done job c t' s ha hrun =>
      let ⟨u, p, st⟩ := root_adr0352_i5_engine_runAtT_start inner hi e (r t prior done job) (ok t prior done job)
        (base t prior done job) (compose t prior done job) (fallback t prior done job) (hold t prior done job)
        (stanzaNext t prior done job) (controls t prior done job) (typed t prior done job) (hpos t prior done job)
        (hid t prior done job) job c t' s ha hrun
      ⟨u, p, st, hnext t prior done job c t' s ha hrun⟩)
    prior done t cursor jobs t' s h0 h

end JobsRunsOuter
