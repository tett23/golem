import IntervalReuseNoWait

/-!
root ADR 0893 (draft): a placer that reads ids and pages and has H1, H2 and
H3, and the counterexamples to five statements of the first design.
-/

namespace IntervalReuse

/-! ## H1, H2 and H3 can be had -/

/-- Places one flow on a page. On an odd page the page after is blank. It reads the ids, the pages and d:
the column closed holds the ids of the flow; the state keeps the last of them, one on, as `i + 1` of a table part does;
a flow of shape 1 is a figure sent on, with the page it was sent on from; the page costs the distance of each figure
waiting; and a no-break waits after a flow of shape 2 until the next page. -/
def oneByOne : Placer := fun _ more v d =>
  match v.left with
  | [] => { finished := true, state := { v.st with page := 0, noBreak := [], unmet := [], done := [] }, left := [], unmets := [],
            drawn := [], leftRuled := [], figureCost := 0, lastFilled := none, empties := [], bodies := [], holds := true }
  | f :: rest =>
    let next : Int := if v.startOdd then 2 else 1
    { finished := rest.isEmpty
      state := { v.st with
        page := next
        heldKey := (f.ids.reverse.take 1).map (· + 1)
        deferredOrigins := if f.shape == 1 then f.ids.map fun i => (i, 0) else v.st.deferredOrigins
        noBreak := if f.shape == 2 && !rest.isEmpty then [0] else []
        done := [⟨0, f.shape == 3, d, f.ids⟩]
        unmet := [] }
      left := rest
      unmets := if v.st.heldKey.any f.ids.contains then [f] else []
      drawn := [f]
      leftRuled := (rest.map (·.ids)).join
      figureCost := (v.st.deferredOrigins.map fun o => o.2.natAbs).foldl (· + ·) 0
      lastFilled := some 0
      empties := [(0, d)]
      bodies := [(0, f.ids.length + if more then 1 else 0)]
      holds := d ≤ f.ids.length }

theorem oneByOne_wellBehaved : WellBehaved oneByOne := by
  constructor
  · intro env more v d
    simp only [oneByOne]
    cases v.left with
    | nil =>
      exact ⟨Int.le_refl _, fun _ h => absurd h (List.not_mem_nil _), fun _ h => absurd h (List.not_mem_nil _),
        fun _ h => absurd h (List.not_mem_nil _), fun _ h => (by cases h), fun _ h => absurd h (List.not_mem_nil _)⟩
    | cons f rest =>
      refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
      · show (0 : Int) ≤ if v.startOdd then 2 else 1
        split <;> decide
      · intro po h; cases h with
        | head => exact Int.le_refl _
        | tail _ h => cases h
      · intro b h; cases h with
        | head => exact Int.le_refl _
        | tail _ h => cases h
      · intro b h; cases h with
        | head => exact Int.le_refl _
        | tail _ h => cases h
      · intro l h; cases h; exact Int.le_refl _
      · intro p h
        simp only at h
        split at h
        · cases h with
          | head => exact Or.inl (Int.le_refl _)
          | tail _ h => cases h
        · cases h
  · intro env more v d h
    simp only [View.ids, List.append_eq_nil] at h
    obtain ⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, _⟩ := h
    simp only [oneByOne]
    cases hl : v.left with
    | nil => simp [PageRun.ids, h2, h3, h4]
    | cons f rest =>
      rw [hl] at h1
      simp only [List.map, List.join, List.append_eq_nil] at h1
      have hd : (if f.shape == 1 then f.ids.map fun i => (i, (0 : Int)) else v.st.deferredOrigins).map (·.1) = [] := by
        rw [h1.1]; split
        · rfl
        · exact h4
      simp [PageRun.ids, h1.1, h1.2, h3] at hd ⊢
      exact hd

def env0 : Env := ⟨true, 2, 64, true, 1, []⟩

def startOn (page : Int) (done : List PageOut) : St := ⟨page, [], [], [], [], [], [], none, none, done, [], [], [], [], []⟩

/-- H3 too: the no-break of a flow of shape 2 waits only when the interval goes on. -/
theorem oneByOne_noWait : NoWaitAtEnd oneByOne := by
  intro env more v d h
  simp only [oneByOne] at h ⊢
  cases hl : v.left with
  | nil => rfl
  | cons f rest =>
    rw [hl] at h
    have h : rest.isEmpty = true := h
    simp [h]

/-- Three lines from the id `i`, a figure sent on and a paragraph before a break. -/
def three (i : Int) : Interval := ⟨[⟨0, some 0, [i, i + 1]⟩, ⟨1, some 0, [i + 2]⟩, ⟨2, some 0, [i + 3, i + 4]⟩], false⟩

/-- The search with `oneByOne` goes through three pages, and its result holds the ids and the pages of the interval: solved
again with ids 7 on and pages 4 on, the result differs, and its pages are those 4 on. -/
theorem oneByOne_solves :
    (solveWith oneByOne env0 9 (startOn 3 []) (three 1)).map (fun r => (r.st.page, r.st.heldKey, r.ds))
        = some (9, [6], [(7, 0), (5, 0), (3, 0)])
      ∧ (solveWith oneByOne env0 9 (startOn 7 []) (three 8)).map (fun r => (r.st.page, r.st.heldKey, r.ds))
        = some (13, [13], [(11, 0), (9, 0), (7, 0)]) := by
  constructor
  · rfl
  · rfl

/-! ## Counterexamples

Two things made five statements of the first design false. Neither changes a d: `root_adr0893_i1_rounds` holds with H1
and H2 alone. Each theorem `not_…` here is the negation of the statement as it was.

The first is a placer that ends an interval with a no-break waiting and no column closed. `samePlacing` then compares the
column closed last, which it let differ before. H3 rules it out (`waits_waits`).

The second is an interval kept for which `Valid` holds but whose column closed last was closed before the interval, where that
of solving it was closed in it. `ValidHead` rules it out. -/

/-- `ValidHead` as the first design had it, without the column closed last. -/
def Valid (g : Placer) (env : Env) (fuel : Nat) (i : GridInterval) : Prop :=
  ∃ r, solveWith g env fuel i.start i.input = some r ∧ SolvedSame i.solved r

/-- A flow of shape 0 closes a column and turns the page; any other ends the interval on its page with a no-break waiting. -/
def waits : Placer := fun _ _ v _ =>
  let closes := (v.left.take 1).any (·.shape == 0)
  { finished := true
    state :=
      { page := if closes then 1 else 0, plainKey := [], plainRest := [], heldKey := [], heldRest := [], deferredOrigins := []
        noBreak := if closes then [] else [0], needAt := none, balance := none
        done := if closes then [⟨0, false, 0, (v.left.map (·.ids)).join⟩] else []
        sections := [], shortfalls := [], empties := [], bodies := [], unmet := [] }
    left := [], unmets := [], drawn := [], leftRuled := [], figureCost := 0, lastFilled := none, empties := [], bodies := []
    holds := true }

theorem waits_wellBehaved : WellBehaved waits := by
  constructor
  · intro env more v d
    simp only [waits]
    cases (v.left.take 1).any (·.shape == 0) with
    | true =>
      refine ⟨by decide, ?_, fun _ h => absurd h (List.not_mem_nil _), fun _ h => absurd h (List.not_mem_nil _),
        fun _ h => (by cases h), fun _ h => absurd h (List.not_mem_nil _)⟩
      intro po h; cases h with
      | head => exact Int.le_refl _
      | tail _ h => cases h
    | false =>
      refine ⟨Int.le_refl _, fun _ h => absurd h (List.not_mem_nil _), fun _ h => absurd h (List.not_mem_nil _),
        fun _ h => absurd h (List.not_mem_nil _), fun _ h => (by cases h), ?_⟩
      intro p h; cases h with
      | head => exact Or.inl (Int.le_refl _)
      | tail _ h => cases h
  · intro env more v d h
    simp only [View.ids, List.append_eq_nil] at h
    simp only [waits, PageRun.ids, h.1.1.1.1]
    cases (v.left.take 1).any (·.shape == 0) <;> rfl

theorem waits_waits : ¬ NoWaitAtEnd waits := by
  intro h
  have := h ⟨true, 0, 64, true, 1, []⟩ true ⟨true, false, none, ⟨0, [], [], [], [], [], [], none, none, [], [], [], [], [], []⟩, []⟩ 0 rfl
  cases this

def turn (i : Int) : Interval := ⟨[⟨0, some 0, [i]⟩], true⟩
def wait (i : Int) : Interval := ⟨[⟨1, some 0, [i]⟩], true⟩

/-- On page 5, the column closed last on page 3 with one id or with another. -/
def stA : St := startOn 5 [⟨3, false, 0, [1]⟩]
def stB : St := startOn 5 [⟨3, false, 0, [5]⟩]

theorem not_solveWith_sameState : ¬ ∀ (g : Placer) (_ : WellBehaved g) (env : Env) (fuel : Nat) (a b : St) (input : Interval)
    (_ : sameState a b = true), OptRel SolvedSame (solveWith g env fuel a input) (solveWith g env fuel b input) := by
  intro h
  have := h waits waits_wellBehaved env0 9 stA stB (wait 1) rfl
  exact absurd (show sameState { stA with noBreak := [5] } { stB with noBreak := [5] } = true from this.2) (by decide)

/-- The first round, from page 5: an interval that closes a column, then one that ends with a no-break waiting. -/
def round1 : List GridInterval :=
  [⟨turn 1, startOn 5 [], ⟨startOn 6 [⟨5, false, 0, [1]⟩], [(5, 0)]⟩⟩,
    ⟨wait 2, startOn 6 [⟨5, false, 0, [1]⟩], ⟨{ startOn 6 [⟨5, false, 0, [1]⟩] with noBreak := [6] }, [(6, 0)]⟩⟩]

/-- The second round, with every id 4 on: the first interval is taken with the column closed in the first round. -/
def round2 : List GridInterval :=
  [⟨turn 5, startOn 5 [], ⟨startOn 6 [⟨5, false, 0, [1]⟩], [(5, 0)]⟩⟩,
    ⟨wait 6, startOn 6 [⟨5, false, 0, [1]⟩], ⟨{ startOn 6 [⟨5, false, 0, [1]⟩] with noBreak := [6] }, [(6, 0)]⟩⟩]

theorem round1_solved : solveIntervals waits env0 9 [] [] (startOn 5 []) [turn 1, wait 2] = some round1 := rfl

theorem round2_solved : solveIntervals waits env0 9 round1 [] (startOn 5 []) [turn 5, wait 6] = some round2 := rfl

theorem round1_valid : ∀ i, i ∈ round1 → Valid waits env0 9 i := by
  intro i h
  cases h with
  | head => exact ⟨_, rfl, rfl, rfl⟩
  | tail _ h => cases h with
    | head => exact ⟨_, rfl, rfl, rfl⟩
    | tail _ h => cases h

/-- The states at the start are equal, and the round before is a round solved: only the ids of the column closed last differ. -/
theorem not_solveIntervals : ¬ ∀ (g : Placer) (_ : WellBehaved g) (env : Env) (fuel : Nat) (before : List GridInterval)
    (guesses : List St) (st st' : St) (intervals : List Interval) (out : List GridInterval)
    (_ : ∀ i, i ∈ before → Valid g env fuel i) (_ : sameState st st' = true)
    (_ : solveIntervals g env fuel before guesses st intervals = some out),
    ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalSame out out'
      ∧ shortfallsOf out = shortfallsOf out' := by
  intro h
  obtain ⟨out', h1, h2, _⟩ := h waits waits_wellBehaved env0 9 round1 [] (startOn 5 []) (startOn 5 []) [turn 5, wait 6] round2
    round1_valid rfl round2_solved
  cases h1
  exact absurd (show sameState { startOn 6 [⟨5, false, 0, [1]⟩] with noBreak := [6] }
    { startOn 6 [⟨5, false, 0, [5]⟩] with noBreak := [6] } = true from h2.2.1.2.2.2) (by decide)

/-- On page 5, a column closed on page 10: no state of the Haskell code is so, as a column is closed on the page of the state. -/
def ahead : St := startOn 5 [⟨10, false, 0, []⟩]

/-- `Valid`, as the column closed last, on page 4 here and on page 5 in the result of solving, is on a page before in both. -/
def loose : GridInterval := ⟨turn 1, ahead, ⟨startOn 6 [⟨4, false, 0, []⟩], [(5, 0)]⟩⟩

theorem loose_valid : Valid waits env0 9 loose := ⟨_, rfl, rfl, rfl⟩

/-- What is taken of `loose`, and what solving its interval gives. -/
def taken : GridSolved := ⟨startOn 6 [⟨10, false, 0, []⟩], [(5, 0)]⟩

/-- The `closedIn` of `loose` is not that of solving it. -/
theorem loose_not_validHead : ¬ ValidHead waits env0 9 loose := by
  intro ⟨r, h1, _, h3⟩
  cases h1
  exact absurd (show closedIn 5 (startOn 6 [⟨4, false, 0, []⟩])
    = closedIn 5 (startOn 6 [⟨5, false, 0, [1]⟩, ⟨10, false, 0, []⟩]) from h3) (by decide)

theorem taken_not_same (r : GridSolved) (h : solveWith waits env0 9 ahead (turn 1) = some r) : ¬ SolvedSame taken r := by
  cases h
  intro h
  exact absurd (show sameState (startOn 6 [⟨10, false, 0, []⟩]) (startOn 6 [⟨5, false, 0, [1]⟩, ⟨10, false, 0, []⟩]) = true from h.2)
    (by decide)

theorem not_solvedBefore : ¬ ∀ (g : Placer) (_ : WellBehaved g) (env : Env) (fuel : Nat) (st : St) (input : Interval)
    (old : GridInterval) (r : GridSolved) (_ : Valid g env fuel old) (_ : solvedBefore env st input old = some r),
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  intro h
  obtain ⟨r', h1, h2⟩ := h waits waits_wellBehaved env0 9 ahead (turn 1) loose taken loose_valid rfl
  exact taken_not_same r' h1 h2

theorem not_solveFrom_sound : ¬ ∀ (g : Placer) (_ : WellBehaved g) (env : Env) (fuel : Nat) (st : St) (input : Interval)
    (old : Option GridInterval) (r : GridSolved) (_ : ∀ i, old = some i → Valid g env fuel i)
    (_ : solveFrom g env fuel st old input = some r), ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  intro h
  obtain ⟨r', h1, h2⟩ := h waits waits_wellBehaved env0 9 ahead (turn 1) (some loose) taken
    (fun i hi => by cases hi; exact loose_valid) rfl
  exact taken_not_same r' h1 h2

theorem not_solveIntervals_valid : ¬ ∀ (g : Placer) (_ : WellBehaved g) (env : Env) (fuel : Nat) (before : List GridInterval)
    (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval)
    (_ : ∀ i, i ∈ before → Valid g env fuel i) (_ : solveIntervals g env fuel before guesses st intervals = some out),
    ∀ i, i ∈ out → Valid g env fuel i := by
  intro h
  obtain ⟨r', h1, h2⟩ := h waits waits_wellBehaved env0 9 [loose] [] ahead [turn 1] [⟨turn 1, ahead, taken⟩]
    (fun i hi => by cases hi with
      | head => exact loose_valid
      | tail _ h => cases h) rfl _ (List.mem_cons_self _ _)
  exact taken_not_same r' h1 h2

#eval (solveWith waits env0 9 stA (wait 1)).bind fun a => (solveWith waits env0 9 stB (wait 1)).map fun b =>
  (sameState stA stB, a.ds == b.ds, sameState a.st b.st)
#eval (solveIntervals waits env0 9 round1 [] (startOn 5 []) [turn 5, wait 6]).bind fun a =>
  (solveIntervals waits env0 9 [] [] (startOn 5 []) [turn 5, wait 6]).map fun b =>
    (a.zip b).map fun p => (p.1.solved.ds == p.2.solved.ds, sameState p.1.solved.st p.2.solved.st)
#eval (solvedBefore env0 ahead (turn 1) loose).bind fun a => (solveWith waits env0 9 ahead (turn 1)).map fun r =>
  (a.ds == r.ds, sameState a.st r.st)

end IntervalReuse
