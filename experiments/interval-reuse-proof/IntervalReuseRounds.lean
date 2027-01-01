import IntervalReuse

/-!
root ADR 0893 (draft): what is taken of the round before is what solving
again gives, with H1 and H2 alone. `ValidHead` is no hypothesis on the placing
of a page: every interval that `solveIntervals` gives has it
(`root_adr0893_i1_solveIntervals_valid`), and the first round has no round
before. So `root_adr0893_i1_rounds` has no hypothesis but H1 and H2.
-/

namespace IntervalReuse

/-- An interval kept whose result is that of solving it from its start, the column closed last closed in the interval in
both or in neither: `moveSolved` reads that. -/
def ValidHead (g : Placer) (env : Env) (fuel : Nat) (i : GridInterval) : Prop :=
  ∃ r, solveWith g env fuel i.start i.input = some r ∧ SolvedSame i.solved r
    ∧ closedIn i.start.page i.solved.st = closedIn i.start.page r.st

/-- The same d, and states that a page placed reads the same. -/
def ReadSame (a b : GridSolved) : Prop := a.ds = b.ds ∧ readPart a.st = readPart b.st

def IntervalRead (a b : GridInterval) : Prop :=
  a.input = b.input ∧ readPart a.start = readPart b.start ∧ ReadSame a.solved b.solved

theorem tied_of_same {p : Int} {a b : GridSolved} (h : SolvedSame a b) (hc : closedIn p a.st = closedIn p b.st) : Tied p a b :=
  ⟨h.1, read_of_sameState _ _ h.2, hc⟩

theorem solvedBefore_validHead (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St)
    (input : Interval) (old : GridInterval) (r : GridSolved) (valid : ValidHead g env fuel old)
    (taken : solvedBefore env st input old = some r) : ValidHead g env fuel ⟨input, st, r⟩ := by
  obtain ⟨m, h1, h2, h3, h4, h5⟩ := solvedBefore_eq_some env st input old r taken
  obtain ⟨r0, s1, s2, s3⟩ := valid
  obtain ⟨r', t1, t2, t3⟩ := moveSolved_tied g wb env fuel old.start st old.input.flows old.input.more _ m old.solved r0 h3 h2
    s1 (tied_of_same s2 s3)
  rw [← h4, ← h1] at t1
  subst h5
  exact ⟨r', t1, t3 s2, t2.2.2⟩

theorem solveFrom_validHead (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St) (input : Interval)
    (old : Option GridInterval) (r : GridSolved) (valid : ∀ i, old = some i → ValidHead g env fuel i)
    (taken : solveFrom g env fuel st old input = some r) : ValidHead g env fuel ⟨input, st, r⟩ := by
  simp only [solveFrom] at taken
  cases old with
  | none => exact ⟨r, taken, solvedSame_refl r, rfl⟩
  | some i =>
    cases h : solvedBefore env st input i with
    | none =>
      have h : (some i).bind (solvedBefore env st input) = none := h
      rw [h] at taken; exact ⟨r, taken, solvedSame_refl r, rfl⟩
    | some s =>
      have h' : (some i).bind (solvedBefore env st input) = some s := h
      rw [h'] at taken
      cases taken
      exact solvedBefore_validHead g wb env fuel st input i _ (valid i rfl) h

/-- root ADR 0893 I1, one interval: what `solvedBefore` gives is what solving the interval again gives. -/
theorem root_adr0893_i1_solvedBefore (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St)
    (input : Interval) (old : GridInterval) (r : GridSolved) (valid : ValidHead g env fuel old)
    (taken : solvedBefore env st input old = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  obtain ⟨r', h1, h2, _⟩ := solvedBefore_validHead g wb env fuel st input old r valid taken
  exact ⟨r', h1, h2⟩

theorem solveFrom_sound (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St) (input : Interval)
    (old : Option GridInterval) (r : GridSolved) (valid : ∀ i, old = some i → ValidHead g env fuel i)
    (taken : solveFrom g env fuel st old input = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  obtain ⟨r', h1, h2, _⟩ := solveFrom_validHead g wb env fuel st input old r valid taken
  exact ⟨r', h1, h2⟩

/-- `viaGuess` of `solveIntervals`. -/
def solveStep (g : Placer) (env : Env) (fuel : Nat) (guess : Option St) (st : St) (old : Option GridInterval) (input : Interval) :
    Option GridSolved :=
  match guess with
  | some guess =>
    match movedBy guess st with
    | some k => (solveFrom g env fuel guess old input).map (moveSolved k guess st)
    | none => solveFrom g env fuel st old input
  | none => solveFrom g env fuel st old input

theorem solveIntervals_cons (g : Placer) (env : Env) (fuel : Nat) (before : List GridInterval) (guesses : List St) (st : St)
    (input : Interval) (rest : List Interval) (out : List GridInterval)
    (h : solveIntervals g env fuel before guesses st (input :: rest) = some out) :
    ∃ solved more, solveStep g env fuel guesses.head? st before.head? input = some solved
      ∧ solveIntervals g env fuel (before.drop 1) (guesses.drop 1) solved.st rest = some more
      ∧ out = ⟨input, st, solved⟩ :: more := by
  have e : solveIntervals g env fuel before guesses st (input :: rest)
      = match solveStep g env fuel guesses.head? st before.head? input with
        | some solved => (solveIntervals g env fuel (before.drop 1) (guesses.drop 1) solved.st rest).map fun more =>
            { input := input, start := st, solved := solved } :: more
        | none => none := by
    simp only [solveIntervals, solveStep]; rfl
  rw [e] at h
  cases hs : solveStep g env fuel guesses.head? st before.head? input with
  | none => rw [hs] at h; cases h
  | some solved =>
    rw [hs] at h
    simp only at h
    cases hm : solveIntervals g env fuel (before.drop 1) (guesses.drop 1) solved.st rest with
    | none => rw [hm] at h; cases h
    | some more => rw [hm] at h; cases h; exact ⟨solved, more, rfl, hm, rfl⟩

theorem solveStep_validHead (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (guess : Option St) (st : St)
    (old : Option GridInterval) (input : Interval) (r : GridSolved) (valid : ∀ i, old = some i → ValidHead g env fuel i)
    (taken : solveStep g env fuel guess st old input = some r) : ValidHead g env fuel ⟨input, st, r⟩ := by
  cases guess with
  | none => exact solveFrom_validHead g wb env fuel st input old r valid taken
  | some guess =>
    simp only [solveStep] at taken
    cases hm : movedBy guess st with
    | none => rw [hm] at taken; exact solveFrom_validHead g wb env fuel st input old r valid taken
    | some m =>
      rw [hm] at taken
      simp only at taken
      cases hs : solveFrom g env fuel guess old input with
      | none => rw [hs] at taken; cases taken
      | some x =>
        rw [hs] at taken
        cases taken
        obtain ⟨r0, s1, s2, s3⟩ := solveFrom_validHead g wb env fuel guess input old x valid hs
        obtain ⟨r', t1, t2, t3⟩ := moveSolved_tied g wb env fuel guess st input.flows input.more 0 m x r0 hm (Or.inl rfl)
          s1 (tied_of_same s2 s3)
        rw [flows_moveIds_zero] at t1
        exact ⟨r', t1, t3 s2, t2.2.2⟩

theorem head_mem {α : Type} (xs : List α) (x : α) (h : xs.head? = some x) : x ∈ xs := by
  cases xs with
  | nil => cases h
  | cons y ys => cases h; exact List.mem_cons_self _ _

theorem drop_one_mem {α : Type} (xs : List α) (x : α) (h : x ∈ xs.drop 1) : x ∈ xs := by
  cases xs with
  | nil => exact h
  | cons y ys => exact List.mem_cons_of_mem _ h

/-- The intervals kept for the next round are results of solving them, round after round. -/
theorem root_adr0893_i1_solveIntervals_valid (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval)
    (valid : ∀ i, i ∈ before → ValidHead g env fuel i)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∀ i, i ∈ out → ValidHead g env fuel i := by
  induction intervals generalizing before guesses st out with
  | nil => simp only [solveIntervals] at solved; cases solved; intro i hi; cases hi
  | cons input rest ih =>
    obtain ⟨r, more, h1, h2, h3⟩ := solveIntervals_cons g env fuel before guesses st input rest out solved
    subst h3
    intro i hi
    cases hi with
    | head => exact solveStep_validHead g wb env fuel _ st _ input r (fun i h => valid i (head_mem _ _ h)) h1
    | tail _ hi => exact ih _ _ _ _ (fun i h => valid i (drop_one_mem _ _ h)) h2 i hi

theorem solveWith_read (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (a b : St) (input : Interval)
    (h : readPart a = readPart b) : OptRel ReadSame (solveWith g env fuel a input) (solveWith g env fuel b input) := by
  have hm : Moved env 0 0 a input.flows b input.flows := by
    refine ⟨?_, (flows_moveIds_zero _).symm, ?_, rfl, Or.inl rfl, Or.inl rfl⟩
    · show _ = mv 0 0 _
      rw [mv_zero_zero, h]
    · have : a.page = b.page := show (readPart a).page = (readPart b).page by rw [h]
      omega
  have s := solveGridInterval_moved g wb env fuel input.more 0 0 a b _ _ hm
  simp only [solveWith]
  cases hw : solveGridInterval g env fuel input.more a input.flows <;>
    cases hw' : solveGridInterval g env fuel input.more b input.flows <;> rw [hw, hw'] at s
  · trivial
  · cases s
  · cases s
  · rename_i w w'
    have e : readPart w'.state = mv 0 0 (readPart w.state) := s.1.1
    have d := s.2.2.2.2.2.2.1
    refine ⟨?_, by rw [mv_zero_zero] at e; exact e.symm⟩
    show w.shortfallsRev = w'.shortfallsRev
    rw [d, map_id_of (movePair 0) (fun p => by simp [movePair])]

theorem shortfallsOf_read {a b : List GridInterval} (h : AllRel IntervalRead a b) : shortfallsOf a = shortfallsOf b := by
  simp only [shortfallsOf]
  induction a generalizing b with
  | nil => cases b with
    | nil => rfl
    | cons y t => cases h
  | cons x s ih => cases b with
    | nil => cases h
    | cons y t => simp only [List.map, List.join, h.1.2.2.1, ih h.2]

/-- With the round before and any guesses, the d of every page and the shortfalls are those of solving each interval in
turn without them, and every state is read the same. -/
theorem root_adr0893_i1_solveIntervals_read (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st st' : St) (intervals : List Interval)
    (out : List GridInterval) (valid : ∀ i, i ∈ before → ValidHead g env fuel i) (same : readPart st = readPart st')
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalRead out out'
      ∧ shortfallsOf out = shortfallsOf out' := by
  suffices h : ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalRead out out' by
    obtain ⟨out', h1, h2⟩ := h
    exact ⟨out', h1, h2, shortfallsOf_read h2⟩
  induction intervals generalizing before guesses st st' out with
  | nil => simp only [solveIntervals] at solved; cases solved; exact ⟨[], rfl, trivial⟩
  | cons input rest ih =>
    obtain ⟨r, more, h1, h2, h3⟩ := solveIntervals_cons g env fuel before guesses st input rest out solved
    subst h3
    obtain ⟨r0, s1, s2, _⟩ := solveStep_validHead g wb env fuel _ st _ input r (fun i h => valid i (head_mem _ _ h)) h1
    have s := solveWith_read g wb env fuel st st' input same
    rw [show solveWith g env fuel st input = some r0 from s1] at s
    cases hr : solveWith g env fuel st' input with
    | none => rw [hr] at s; cases s
    | some r' =>
      rw [hr] at s
      have hread : readPart r.st = readPart r'.st := (read_of_sameState _ _ s2.2).trans s.2
      obtain ⟨out', t1, t2⟩ := ih _ _ _ r'.st _ (fun i h => valid i (drop_one_mem _ _ h)) hread h2
      refine ⟨⟨input, st', r'⟩ :: out', ?_, ⟨rfl, same, s2.1.trans s.1, hread⟩, t2⟩
      have hf : solveFrom g env fuel st' none input = some r' := hr
      simp only [solveIntervals, List.head?, hf, List.drop, t1]
      rfl

/-- The intervals that some number of rounds leave: none before the first, then those of a round given them. The guesses,
the state at the start and the intervals of each round are any. -/
inductive Rounds (g : Placer) (env : Env) (fuel : Nat) : List GridInterval → Prop
  | first : Rounds g env fuel []
  | next (before : List GridInterval) (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval) :
      Rounds g env fuel before → solveIntervals g env fuel before guesses st intervals = some out → Rounds g env fuel out

theorem rounds_validHead (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (before : List GridInterval)
    (h : Rounds g env fuel before) : ∀ i, i ∈ before → ValidHead g env fuel i := by
  induction h with
  | first => intro i hi; cases hi
  | next before guesses st intervals out _ solved ih => exact root_adr0893_i1_solveIntervals_valid g wb env fuel before guesses st intervals out ih solved

/-- root ADR 0893 I1, all the intervals. After any number of rounds, taking the intervals of the round before gives the d of every page and the shortfalls of
solving each interval in turn. -/
theorem root_adr0893_i1_rounds (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (before : List GridInterval)
    (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval) (rounds : Rounds g env fuel before)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∃ out', solveIntervals g env fuel [] [] st intervals = some out' ∧ AllRel IntervalRead out out'
      ∧ shortfallsOf out = shortfallsOf out' :=
  root_adr0893_i1_solveIntervals_read g wb env fuel before guesses st st intervals out (rounds_validHead g wb env fuel before rounds) rfl solved

end IntervalReuse
