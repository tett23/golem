/- Root ADR 0352: golem-typeset's `jobsFrom` and `itemJobs` decide whether a
   figure is in a list item by reading the table they are given: the item
   of the first flow at the figure's `FWrapped` (`keyAt`) and, for the next
   figure, whether that flow is under the item (`nextIn`).  The copies
   `jobsFromT` and `itemJobsT` read `itemOf` instead.  This file copies the
   loop with the decisions read at the table (`jobsFromK`, `itemJobsK`),
   proves that it returns what `jobsFromT` returns where the decisions agree
   with `itemOf` at the figures the loop reaches, carrying as an invariant
   that a finished item is the item of the figure before it (`hdone`), and
   discharges the agreement with the keys of `itemOwners` (`rekey`). -/
import JobsRunsOwners

namespace JobsRunsDecide
open JobsRunsFlow.FlowModel PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners

/-! ### The loop with the decisions read at the table

`keyAtT t prior done job` is the item `jobsFrom` reads of the figure `job`
at the table `t`; `nextT t key prior next` is the guard of `itemJobs` at
`t`.  Everything else is `jobsFromT` and `itemJobsT`. -/

/-- `itemJobs` with the guard read at the table. -/
def itemJobsK {σ : Type} (j : JobsT σ) (nextT : σ → Nat → Nat → Nat → Bool) (key prior : Nat) (t : σ) (cursor : St) :
    (later : List Nat) → Except Failure ((σ × Nat × {l : List Nat // l.length ≤ later.length}) × St)
  | next :: more =>
    if nextT t key prior next then
      match j.run t (some prior) none next cursor with
      | .error e => .error e
      | .ok (t', nextCursor) =>
        match itemJobsK j nextT key next t' nextCursor more with
        | .error e => .error e
        | .ok ((t'', last, ⟨left, hl⟩), placed) =>
          .ok ((t'', last, ⟨left, by simp only [List.length_cons]; omega⟩), placed)
    else itemEndT j key prior t cursor (next :: more)
  | [] => itemEndT j key prior t cursor []

set_option linter.unusedVariables false in
/-- `jobsFrom` with the item of a figure read at the table. -/
def jobsFromK {σ : Type} (j : JobsT σ) (keyAtT : σ → Option Nat → Option Nat → Nat → Option Nat)
    (nextT : σ → Nat → Nat → Nat → Bool) (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat) :
    Except Failure (σ × St) :=
  match jobs with
  | [] =>
    match j.finish t prior done cursor with
    | .error e => .error e
    | .ok s => .ok (t, s)
  | job :: rest =>
    match keyAtT t prior done job with
    | some key =>
      match j.outside t prior done job cursor with
      | .error e => .error e
      | .ok ready =>
        let trial : St → Except Failure ((σ × Nat × {l : List Nat // l.length ≤ rest.length}) × St) := fun at' =>
          match j.run t prior done job at' with
          | .error e => .error e
          | .ok (first, firstCursor) => itemJobsK j nextT key job first firstCursor rest
        match j.retain t trial ready with
        | .error e => .error e
        | .ok ((placedT, lastJob, ⟨left, hl⟩), placedCursor) =>
          jobsFromK j keyAtT nextT (some lastJob) (some key) placedT placedCursor left
    | none =>
      match j.run t prior done job cursor with
      | .error e => .error e
      | .ok (placedT, placed) => jobsFromK j keyAtT nextT (some job) none placedT placed rest
termination_by jobs.length
decreasing_by
  all_goals simp_wf
  all_goals omega

/-! ### The same results, with `hdone` carried by the loop

`G` is the guard of the loop (as in `JobsRunsGuard`), kept by `gnext` and
`gend`.  `Done itemOf prior done` is `hdone`: a finished item is the item of
the figure before it.  `jobsFrom` starts with neither, a figure outside an
item finishes none, and an item ends at its last figure, whose item it is
(`itemJobsT_last`). -/

/-- `hdone`: a finished item is the item of the figure before it. -/
def Done (itemOf : Nat → Option Nat) (prior done : Option Nat) : Prop :=
  ∀ k, done = some k → ∃ p, prior = some p ∧ itemOf p = some k

section
variable {σ : Type} (j : JobsT σ) (keyAtT : σ → Option Nat → Option Nat → Nat → Option Nat)
  (nextT : σ → Nat → Nat → Nat → Bool) (G : Option Nat → Option Nat → List Nat → Prop)
  (gnext : ∀ prior done job later, G prior done (job :: later) → G (some job) none later)
  (gend : ∀ prior key later, j.itemOf prior = some key → (∀ x, later.head? = some x → j.itemOf x ≠ some key) →
    G (some prior) none later → G (some prior) (some key) later)
  (hK : ∀ t prior done job later, G prior done (job :: later) → Done j.itemOf prior done →
    keyAtT t prior done job = j.itemOf job)
  (hN : ∀ t key prior next more, G (some prior) none (next :: more) → j.itemOf prior = some key →
    (nextT t key prior next = true ↔ j.itemOf next = some key))
  (hretain : ∀ {α : Type} (t : σ) (trial : St → Except Failure (α × St)) (at' : St) (r : α × St),
    j.retain t trial at' = .ok r → ∃ s r', trial s = .ok r' ∧ r'.1 = r.1)

/-- `itemJobsK` is `itemJobsT` where the guard read at the table agrees
    with `itemOf`. -/
theorem itemJobsK_eq (key : Nat) :
    ∀ (later : List Nat) (prior : Nat) (t : σ) (cursor : St), G (some prior) none later → j.itemOf prior = some key →
      itemJobsK j nextT key prior t cursor later = itemJobsT j key prior t cursor later
  | [], prior, t, cursor, _, _ => by
    rw [itemJobsK, itemJobsT]
  | next :: more, prior, t, cursor, g, hp => by
    rw [itemJobsK, itemJobsT]
    by_cases hk : j.itemOf next = some key
    · have hn : nextT t key prior next = true := (hN t key prior next more g hp).mpr hk
      rw [if_pos hn, if_pos hk]
      have e : ∀ t' c, itemJobsK j nextT key next t' c more = itemJobsT j key next t' c more :=
        fun t' c => itemJobsK_eq key more next t' c (gnext _ _ _ _ g) hk
      simp only [e]
      rfl
    · have hn : ¬ nextT t key prior next = true := fun h => hk ((hN t key prior next more g hp).mp h)
      rw [if_neg hn, if_neg hk]

/-- An item that `itemJobsT` ends leaves the guard after its last figure,
    whose item it is. -/
theorem itemJobsT_last (key : Nat) :
    ∀ (later : List Nat) (prior : Nat) (t : σ) (cursor : St)
      (r : (σ × Nat × {l : List Nat // l.length ≤ later.length}) × St),
      G (some prior) none later → j.itemOf prior = some key → itemJobsT j key prior t cursor later = .ok r →
      G (some r.1.2.1) (some key) r.1.2.2.val ∧ j.itemOf r.1.2.1 = some key
  | [], prior, t, cursor, r, g, hp, h => by
    unfold itemJobsT itemEndT at h
    split at h
    · cases h
    · injection h with h; subst h
      exact ⟨gend prior key [] hp (fun x hx => by cases hx) g, hp⟩
  | next :: more, prior, t, cursor, r, g, hp, h => by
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
          exact itemJobsT_last key more next t' c _ (gnext _ _ _ _ g) hk e
    · rw [if_neg hk] at h
      unfold itemEndT at h
      split at h
      · cases h
      · injection h with h; subst h
        refine ⟨gend prior key (next :: more) hp (fun x hx => ?_) g, hp⟩
        cases hx; exact hk

/-- The trial of an item reads the guard at the table as `itemOf`. -/
theorem trial_eq (key job : Nat) (rest : List Nat) (t : σ) (prior done : Option Nat)
    (g1 : G (some job) none rest) (hkey : j.itemOf job = some key) (x : St) :
    (match j.run t prior done job x with
      | .error e => .error e
      | .ok (first, fc) => itemJobsK j nextT key job first fc rest :
        Except Failure ((σ × Nat × {l : List Nat // l.length ≤ rest.length}) × St)) =
      (match j.run t prior done job x with
      | .error e => .error e
      | .ok (first, fc) => itemJobsT j key job first fc rest) := by
  cases j.run t prior done job x with
  | error e => rfl
  | ok p =>
    rcases p with ⟨first, fc⟩
    exact itemJobsK_eq j nextT G gnext hN key rest job first fc g1 hkey

theorem retain_eq {β : Type} (t : σ) (f g : St → Except Failure (β × St)) (ready : St) (h : ∀ x, f x = g x) :
    j.retain t f ready = j.retain t g ready := by
  have e : f = g := funext h
  rw [e]

/-- `jobsFromK` returns what `jobsFromT` returns, from where the guard and
    `hdone` hold. -/
theorem jobsFromK_eq (prior done : Option Nat) (t : σ) (cursor : St) (jobs : List Nat)
    (g : G prior done jobs) (hd : Done j.itemOf prior done) :
    jobsFromK j keyAtT nextT prior done t cursor jobs = jobsFromT j prior done t cursor jobs := by
  match jobs with
  | [] =>
    rw [jobsFromK, jobsFromT]
    cases j.finish t prior done cursor <;> rfl
  | job :: rest =>
    rw [jobsFromK, jobsFromT, hK t prior done job rest g hd]
    have g1 := gnext _ _ _ _ g
    cases hkey : j.itemOf job with
    | some key =>
      simp only
      cases j.outside t prior done job cursor with
      | error e => rfl
      | ok ready =>
        simp only
        split
        next x1 h1 =>
          split
          next x2 h2 =>
            have e := h1.symm.trans ((retain_eq j t _ _ ready (trial_eq j nextT G gnext hN key job rest t prior done g1 hkey)).trans h2)
            injection e with e
            rw [e]
          next h2 =>
            cases h1.symm.trans ((retain_eq j t _ _ ready (trial_eq j nextT G gnext hN key job rest t prior done g1 hkey)).trans h2)
        next p1 l1 lf1 hl1 c1 h1 =>
          split
          next x2 h2 =>
            cases h1.symm.trans ((retain_eq j t _ _ ready (trial_eq j nextT G gnext hN key job rest t prior done g1 hkey)).trans h2)
          next placedT lastJob left hl placedCursor h2 =>
            have e := h1.symm.trans ((retain_eq j t _ _ ready (trial_eq j nextT G gnext hN key job rest t prior done g1 hkey)).trans h2)
            simp only [Except.ok.injEq, Prod.mk.injEq, Subtype.mk.injEq] at e
            obtain ⟨⟨rfl, rfl, rfl⟩, rfl⟩ := e
            obtain ⟨s0, r', ht, hv⟩ := hretain _ _ _ _ h2
            try simp only at ht
            split at ht
            · cases ht
            · rename_i first firstCursor _
              obtain ⟨gl, hl'⟩ := itemJobsT_last j G gnext gend key rest job first firstCursor r' g1 hkey ht
              rw [hv] at gl hl'
              exact jobsFromK_eq (some l1) (some key) p1 c1 lf1 gl
                (fun k hk' => by cases hk'; exact ⟨l1, rfl, hl'⟩)
    | none =>
      simp only
      cases j.run t prior done job cursor with
      | error e => rfl
      | ok p =>
        rcases p with ⟨placedT, placed⟩
        exact jobsFromK_eq (some job) none placedT placed rest g1 (fun k hk' => by cases hk')
termination_by jobs.length
decreasing_by
  all_goals simp_wf
  all_goals omega

end

/-! ### The decisions of golem-typeset's loop

`jobsFrom` reads the item of the first flow at the figure's `FWrapped` in
`remainingKeyed prior done built`, keyed by `itemOwners` (`rekey`), only
when it retains; `itemJobs` reads the first flow at the next figure's
`FWrapped` in `remainingKeyed (Just prior) Nothing built`. -/

/-- `[key | retaining, (Just key, _, _) <- take 1 atJob]` at the table `t`. -/
def keyAtR {α : Type} (m : JobsRunsFlow.FlowModel α) (retaining : Bool) (t : Nat → Option α)
    (prior done : Option Nat) (job : Nat) : Option Nat :=
  keyAt retaining (atOn (rekey (m.flow t)) (m.firstOf t) prior done job)

/-- The guard of `itemJobs` at the table `t`. -/
def nextR {α : Type} (m : JobsRunsFlow.FlowModel α) (t : Nat → Option α) (key prior next : Nat) : Bool :=
  nextIn key (atOn (rekey (m.flow t)) (m.firstOf t) (some prior) none next)

theorem itemOfC_some (retaining : Bool) (keyOf : Nat → Option Nat) (p k : Nat) (h : itemOfC retaining keyOf p = some k) :
    retaining = true ∧ keyOf p = some k := by
  cases retaining
  · cases h
  · exact ⟨rfl, h⟩

/-- golem-typeset's loop, whose decisions read the keys of `itemOwners` at
    the table it is given, returns what `jobsFromT` with `itemOfC` returns,
    for the wrapped figures in order. -/
theorem root_adr0352_i5_decide_jobsFrom {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retaining : Bool) (j : JobsT (Nat → Option α)) (hj : j.itemOf = itemOfC retaining m.keyOf)
    (hretain : ∀ {β : Type} (t : Nat → Option α) (trial : St → Except Failure (β × St)) (at' : St) (r : β × St),
      j.retain t trial at' = .ok r → ∃ s r', trial s = .ok r' ∧ r'.1 = r.1)
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (hinc : Ascending jobs) (hjobs : ∀ x, x ∈ jobs → m.Wr x) :
    jobsFromK j (keyAtR m retaining) (nextR m) none none t cursor jobs = jobsFromT j none none t cursor jobs := by
  have hkey : (∀ x, itemOfC retaining m.keyOf x = none) ∨ (∀ x, itemOfC retaining m.keyOf x = m.keyOf x) :=
    root_adr0352_i5_inputs_hkey retaining m.keyOf
  have g0 : m.G none none jobs := by
    refine ⟨hinc, ?_, ?_⟩
    · intro p hp; cases hp
    · intro x hx
      exact ⟨hjobs x hx, fun p hp => (by cases hp), fun k hk => (by cases hk)⟩
  refine jobsFromK_eq (j := j) (keyAtT := keyAtR m retaining) (nextT := nextR m) (G := m.G) (gnext := m.gnext)
    (gend := ?_) (hK := ?_) (hN := ?_) (hretain := hretain) none none t cursor jobs
    g0 (fun k hk => by cases hk)
  · intro prior key later hp hh g
    rw [hj] at hp hh
    exact m.gend (itemOfC retaining m.keyOf) hkey hcont prior key later hp hh g
  · intro t prior done job later g hd
    rw [hj]
    refine JobsRunsOwners.root_adr0352_i5_owners_keyAt m ok hcont t retaining prior done job later g ?_
    intro k hk
    obtain ⟨p, hp, hpk⟩ := hd k hk
    rw [hj] at hpk
    exact ⟨p, hp, (itemOfC_some retaining m.keyOf p k hpk).2⟩
  · intro t key prior next more g hp
    rw [hj] at hp ⊢
    obtain ⟨hr, _⟩ := itemOfC_some retaining m.keyOf prior key hp
    subst hr
    obtain ⟨_, hwp, hjs⟩ := g
    obtain ⟨hn, hlt, _⟩ := hjs next (List.mem_cons_self _ _)
    exact JobsRunsOwners.root_adr0352_i5_owners_nextIn m ok hcont t key prior next (hwp prior rfl) hn (hlt prior rfl)

/-- `engineJobsT` keeps what its trial returns (`retainPart_retains`). -/
theorem engine_retain {σ : Type} (inner : Inner) (e : Env) (itemOf : Nat → Option Nat)
    (before : σ → Option Nat → Option Nat → Nat → List Flow) (rest : σ → Nat → Nat → List Flow)
    (after : σ → Option Nat → Option Nat → List Flow)
    (run : σ → Option Nat → Option Nat → Nat → St → Except Failure (σ × St)) (part : Option PartUnit)
    {β : Type} (t : σ) (trial : St → Except Failure (β × St)) (at' : St) (r : β × St)
    (h : (engineJobsT inner e itemOf before rest after run part).retain t trial at' = .ok r) :
    ∃ s r', trial s = .ok r' ∧ r'.1 = r.1 := by
  simp only [engineJobsT] at h
  split at h
  · rename_i u
    obtain ⟨s, r', ht, hv, _, _⟩ := CausalBoundary.retainPart_retains e u trial at' r h
    exact ⟨s, r', ht, hv⟩
  · exact ⟨at', r, h, rfl⟩

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_inputs` for golem-typeset's loop, whose
    decisions read the keys of `itemOwners` at the table it is given
    (`keyAtR`, `nextR`): it places the same lines and figures. -/
theorem root_adr0352_i5_decide_inputs {α σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option α) → Flow → Option U)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (combine : CallArgs → St → List Line → List Nat → Nat → α → α) (hcomb : CombineSize m.size combine)
    (callArgs : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (units : List UnitClass) (hc : m.Classified units)
    (wrap : (Nat → Option α) → Nat → Wrap) (notes : (Nat → Option α) → Nat → List Note)
    (reach : (Nat → Option α) → Nat → Int) (other : (Nat → Option α) → Nat → Nat → Nat → List Flow)
    (hemit : m.emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys m.shape free halt allowed paraStep controlStep m.current fresh)
    (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : (text cursor).length = m.next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
        (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
        (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
          unitAt startBreak keepAfter spanOf args
          (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtR m retaining) (nextR m) none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u' => runPlacedT (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key :=
    fun a b c key hab hbc ha hc' => by
      rw [hkeys] at ha hc' ⊢; exact root_adr0352_i5_items_hcont raw hr a b c key hab hbc ha hc'
  rw [root_adr0352_i5_decide_jobsFrom m (root_adr0352_i5_units_ok m units hc wrap notes reach other hemit hother) hcont
    retaining _ ?_ ?_ m.shape cursor jobs hinc hjobs] at h
  rotate_left
  · rfl
  · intro β t trial at' r hr; exact engine_retain _ _ _ _ _ _ _ _ t trial at' r hr
  exact root_adr0352_i5_flow_jobsFromT_inputs inner hi e m retaining raw hkeys hr u slotIds defKey paths fuel owner
    after part combine hcomb callArgs unitAt startBreak keepAfter spanOf args units hc wrap notes reach other
    hemit hother free halt allowed paraStep controlStep fresh hfirst cursor jobs t' s hinc hjobs h0 h

end JobsRunsDecide
