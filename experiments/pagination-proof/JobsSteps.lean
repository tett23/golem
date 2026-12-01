/- Root ADR 0352: the premise `JobsLines` of `I5_jobsFrom_lines`, with the
   figures the pieces place, derived for the flows between the figures. -/
import CausalBoundary

namespace JobsSteps
open PhysicalPagination

/-- `JobsLines` with the figures each piece places: `outside`, `run`,
    `itemRest` and `finish` each place lines and figures `t` with
    `P piece at t`, and `retain` returns the value of one run of its trial. -/
structure JobsSteps (j : Jobs) (P : JobPiece → St → List Nat × List Nat → Prop) : Prop where
  outside : ∀ prior done job c s, j.outside prior done job c = .ok s →
    ∃ t, P (.outside prior done job) c t ∧ Step c s t.1 t.2
  run : ∀ prior done job c s, j.run prior done job c = .ok s → ∃ t, P (.run prior done job) c t ∧ Step c s t.1 t.2
  itemRest : ∀ key prior c s, j.itemRest key prior c = .ok s → ∃ t, P (.rest key prior) c t ∧ Step c s t.1 t.2
  finish : ∀ prior done c s, j.finish prior done c = .ok s → ∃ t, P (.finish prior done) c t ∧ Step c s t.1 t.2
  retain : ∀ {α : Type} (trial : St → Except Failure (α × St)) (at' : St) (r : α × St), j.retain trial at' = .ok r →
    ∃ s r', trial s = .ok r' ∧ r'.1 = r.1 ∧ Step at' s [] [] ∧ Step r'.2 r.2 [] []

/-- `PieceChain` with the figures of each piece. -/
def PieceSteps (P : JobPiece → St → List Nat × List Nat → Prop) :
    St → List JobPiece → List (List Nat × List Nat) → St → Prop
  | c, [], [], s => Step c s [] []
  | c, p :: ps, t :: ts, s => ∃ a b, Step c a [] [] ∧ P p a t ∧ Step a b t.1 t.2 ∧ PieceSteps P b ps ts s
  | _, _, _, _ => False

theorem PieceSteps.step {P : JobPiece → St → List Nat × List Nat → Prop} :
    ∀ {c s : St} {ps : List JobPiece} {ts : List (List Nat × List Nat)},
    PieceSteps P c ps ts s → Step c s (ts.map (·.1)).join (ts.map (·.2)).join
  | _, _, [], [], h => h
  | _, _, _ :: _, _ :: _, ⟨_, _, m, _, st, r⟩ => by
    simpa using (m.trans st).trans (PieceSteps.step r)
  | _, _, [], _ :: _, h => h.elim
  | _, _, _ :: _, [], h => h.elim

theorem PieceSteps.pre {P : JobPiece → St → List Nat × List Nat → Prop} {c a : St} (m : Step c a [] []) :
    ∀ {s : St} {ps : List JobPiece} {ts : List (List Nat × List Nat)}, PieceSteps P a ps ts s → PieceSteps P c ps ts s
  | _, [], [], h => by simpa using m.trans h
  | _, _ :: _, _ :: _, ⟨a', b, m', p, st, r⟩ => ⟨a', b, by simpa using m.trans m', p, st, r⟩
  | _, [], _ :: _, h => h.elim
  | _, _ :: _, [], h => h.elim

theorem PieceSteps.append {P : JobPiece → St → List Nat × List Nat → Prop} :
    ∀ {c s t : St} {ps qs : List JobPiece} {ts us : List (List Nat × List Nat)},
    PieceSteps P c ps ts s → PieceSteps P s qs us t → PieceSteps P c (ps ++ qs) (ts ++ us) t
  | _, _, _, [], _, [], _, h, h' => PieceSteps.pre h h'
  | _, _, _, _ :: _, _, _ :: _, _, ⟨a, b, m, p, st, r⟩, h' => ⟨a, b, m, p, st, PieceSteps.append r h'⟩
  | _, _, _, [], _, _ :: _, _, h, _ => h.elim
  | _, _, _, _ :: _, _, [], _, h, _ => h.elim

theorem PieceSteps.single {P : JobPiece → St → List Nat × List Nat → Prop} {p : JobPiece} {c s : St}
    {t : List Nat × List Nat} (hp : P p c t) (st : Step c s t.1 t.2) : PieceSteps P c [p] [t] s :=
  ⟨c, s, Step.refl c, hp, st, Step.refl s⟩

/-- `itemJobs` places the lines and figures of its pieces, each once and in order. -/
theorem I5_itemJobs_steps (j : Jobs) (P : JobPiece → St → List Nat × List Nat → Prop) (hj : JobsSteps j P) (key : Nat) :
    ∀ (later : List Nat) (prior : Nat) (cursor : St) (r : (Nat × {l : List Nat // l.length ≤ later.length}) × St),
    itemJobs j key prior cursor later = .ok r → ∃ ts, PieceSteps P cursor (itemPieces j key prior later) ts r.2
  | [], prior, cursor, r, h => by
    unfold itemJobs itemEnd at h
    split at h
    · cases h
    · rename_i final e
      injection h with h; subst h
      obtain ⟨t, p, st⟩ := hj.itemRest _ _ _ _ e
      exact ⟨[t], PieceSteps.single p st⟩
  | next :: more, prior, cursor, r, h => by
    unfold itemJobs at h
    by_cases hk : j.itemOf next = some key
    · rw [if_pos hk] at h
      split at h
      · cases h
      · rename_i c e
        split at h
        · cases h
        · rename_i last' left' hl' placed e'
          injection h with h; subst h
          obtain ⟨t, p, st⟩ := hj.run _ _ _ _ _ e
          obtain ⟨ts, ch⟩ := I5_itemJobs_steps j P hj key more next c _ e'
          refine ⟨t :: ts, ?_⟩
          simp only [itemPieces, hk, if_true]
          exact ⟨cursor, c, Step.refl _, p, st, ch⟩
    · rw [if_neg hk] at h
      unfold itemEnd at h
      split at h
      · cases h
      · rename_i final e
        injection h with h; subst h
        obtain ⟨t, p, st⟩ := hj.itemRest _ _ _ _ e
        refine ⟨[t], ?_⟩
        simp only [itemPieces, hk, if_false]
        exact PieceSteps.single p st

/-- `jobsFrom` places the lines and figures of its pieces (`jobPieces`),
    each piece once and in order, under the premises `JobsSteps`. -/
theorem I5_jobsFrom_steps (j : Jobs) (P : JobPiece → St → List Nat × List Nat → Prop) (hj : JobsSteps j P)
    (prior done : Option Nat) (cursor s : St) (jobs : List Nat) (h : jobsFrom j prior done cursor jobs = .ok s) :
    ∃ ts, PieceSteps P cursor (jobPieces j prior done jobs) ts s := by
  match jobs with
  | [] =>
    rw [jobsFrom] at h
    obtain ⟨t, p, st⟩ := hj.finish _ _ _ _ h
    rw [jobPieces]
    exact ⟨[t], PieceSteps.single p st⟩
  | job :: rest =>
    rw [jobsFrom] at h
    rw [jobPieces]
    split at h
    · rename_i key _
      split at h
      · cases h
      · rename_i ready ho
        dsimp only at h
        split at h
        · cases h
        · rename_i lastJob left hl pc hr
          obtain ⟨to, po, so⟩ := hj.outside _ _ _ _ _ ho
          obtain ⟨s0, r', ht, hv, m0, m1⟩ := hj.retain _ _ _ hr
          try simp only at ht
          split at ht
          · cases ht
          · rename_i first hrun
            obtain ⟨tr, pr, sr⟩ := hj.run _ _ _ _ _ hrun
            obtain ⟨ti, ci⟩ := I5_itemJobs_steps j P hj key rest job first r' ht
            have fig := I5_itemJobs_figures j key job first rest r' ht
            rw [hv] at fig
            obtain ⟨tj, cj⟩ := I5_jobsFrom_steps j P hj (some lastJob) (some key) pc s left h
            simp only at fig
            rw [fig.1, fig.2] at cj
            refine ⟨to :: tr :: (ti ++ tj), ?_⟩
            refine ⟨cursor, ready, Step.refl _, po, so, s0, first, m0, pr, sr, ?_⟩
            exact PieceSteps.append ci (PieceSteps.pre m1 cj)
    · split at h
      · cases h
      · rename_i placed hrun
        obtain ⟨tr, pr, sr⟩ := hj.run _ _ _ _ _ hrun
        obtain ⟨tj, cj⟩ := I5_jobsFrom_steps j P hj (some job) none placed s rest h
        exact ⟨tr :: tj, cursor, placed, Step.refl _, pr, sr, cj⟩
termination_by jobs.length
decreasing_by
  all_goals simp_wf
  all_goals omega

/-- `JobsLines` is `JobsSteps` with no figures. -/
theorem jobsSteps_of_jobsLines (j : Jobs) (P : JobPiece → St → List Nat → Prop) (hj : JobsLines j P) :
    JobsSteps j (fun p c t => P p c t.1 ∧ t.2 = []) where
  outside := fun prior done job c s h => by
    obtain ⟨ls, p, st⟩ := hj.outside prior done job c s h; exact ⟨(ls, []), ⟨p, rfl⟩, st⟩
  run := fun prior done job c s h => by
    obtain ⟨ls, p, st⟩ := hj.run prior done job c s h; exact ⟨(ls, []), ⟨p, rfl⟩, st⟩
  itemRest := fun key prior c s h => by
    obtain ⟨ls, p, st⟩ := hj.itemRest key prior c s h; exact ⟨(ls, []), ⟨p, rfl⟩, st⟩
  finish := fun prior done c s h => by
    obtain ⟨ls, p, st⟩ := hj.finish prior done c s h; exact ⟨(ls, []), ⟨p, rfl⟩, st⟩
  retain := hj.retain

/-- The jobs of `causalFreeFlow` as golem-typeset builds them: the flows
    before a figure, the rest of a list item and the flows after the last
    figure stepped through with `stepPhysicalCursor` (`placeAll` with the
    settings `inner`) — any flows, figures and tables among them — and a
    list item retained by `retainPhysicalPart` (`retainPart`) when the
    composition keeps parts, else the trial run once.  `run` is the run of
    a figure (`runJob`), given. -/
def engineJobs (inner : Inner) (e : Env) (itemOf : Nat → Option Nat)
    (before : Option Nat → Option Nat → Nat → St → List Flow) (rest : Nat → Nat → St → List Flow)
    (after : Option Nat → Option Nat → St → List Flow)
    (run : Option Nat → Option Nat → Nat → St → Except Failure St) (part : Option PartUnit) : Jobs :=
  { itemOf := itemOf,
    outside := fun prior done job at' => placeAll inner e at' (before prior done job at'),
    run := run,
    itemRest := fun key prior at' => placeAll inner e at' (rest key prior at'),
    finish := fun prior done at' => placeAll inner e at' (after prior done at'),
    retain := fun trial at' => match part with
      | some u => CausalBoundary.retainPart e u trial at'
      | none => trial at' }

/-- What each piece of `engineJobs` places: the lines and figures of its
    flows, in their order; a run what `R` says. -/
def engineP (before : Option Nat → Option Nat → Nat → St → List Flow) (rest : Nat → Nat → St → List Flow)
    (after : Option Nat → Option Nat → St → List Flow)
    (R : Option Nat → Option Nat → Nat → St → List Nat × List Nat → Prop) : JobPiece → St → List Nat × List Nat → Prop
  | .outside prior done job, c, t => t = (sourceText (before prior done job c), sourceFigs (before prior done job c))
  | .run prior done job, c, t => R prior done job c t
  | .rest key prior, c, t => t = (sourceText (rest key prior c), sourceFigs (rest key prior c))
  | .finish prior done, c, t => t = (sourceText (after prior done c), sourceFigs (after prior done c))

/-- The premise `JobsSteps` holds for the jobs of `causalFreeFlow` but for
    the run of a figure: whatever the flows between the figures, the
    pieces outside the runs place the lines and figures of their flows, and
    the retention returns one run of its trial. -/
theorem root_adr0352_i5_engine_jobs_steps (inner : Inner) (hi : InnerOk inner) (e : Env) (itemOf : Nat → Option Nat)
    (before : Option Nat → Option Nat → Nat → St → List Flow) (rest : Nat → Nat → St → List Flow)
    (after : Option Nat → Option Nat → St → List Flow)
    (run : Option Nat → Option Nat → Nat → St → Except Failure St) (part : Option PartUnit)
    (R : Option Nat → Option Nat → Nat → St → List Nat × List Nat → Prop)
    (hr : ∀ prior done job c s, run prior done job c = .ok s → ∃ t, R prior done job c t ∧ Step c s t.1 t.2) :
    JobsSteps (engineJobs inner e itemOf before rest after run part) (engineP before rest after R) where
  outside := fun prior done job c s h => ⟨_, rfl, step_placeAll inner hi e c _ s h⟩
  run := fun prior done job c s h => hr prior done job c s h
  itemRest := fun key prior c s h => ⟨_, rfl, step_placeAll inner hi e c _ s h⟩
  finish := fun prior done c s h => ⟨_, rfl, step_placeAll inner hi e c _ s h⟩
  retain := by
    intro α trial at' r h
    cases part with
    | some u => exact CausalBoundary.retainPart_retains e u trial at' r h
    | none => exact ⟨at', r, h, rfl, Step.refl _, Step.refl _⟩

/-- `jobsFrom` on the jobs of `causalFreeFlow` places the lines and figures
    of the flows between the figures and of the runs, each piece once and
    in order, given only what a run places. -/
theorem root_adr0352_i5_engine_jobsFrom_steps (inner : Inner) (hi : InnerOk inner) (e : Env) (itemOf : Nat → Option Nat)
    (before : Option Nat → Option Nat → Nat → St → List Flow) (rest : Nat → Nat → St → List Flow)
    (after : Option Nat → Option Nat → St → List Flow)
    (run : Option Nat → Option Nat → Nat → St → Except Failure St) (part : Option PartUnit)
    (R : Option Nat → Option Nat → Nat → St → List Nat × List Nat → Prop)
    (hr : ∀ prior done job c s, run prior done job c = .ok s → ∃ t, R prior done job c t ∧ Step c s t.1 t.2)
    (prior done : Option Nat) (cursor s : St) (jobs : List Nat)
    (h : jobsFrom (engineJobs inner e itemOf before rest after run part) prior done cursor jobs = .ok s) :
    ∃ ts, PieceSteps (engineP before rest after R) cursor
      (jobPieces (engineJobs inner e itemOf before rest after run part) prior done jobs) ts s :=
  I5_jobsFrom_steps _ _ (root_adr0352_i5_engine_jobs_steps inner hi e itemOf before rest after run part R hr) _ _ _ _ _ h

end JobsSteps
