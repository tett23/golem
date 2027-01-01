import IntervalReuseRounds

/-!
root ADR 0893 (draft): with a third hypothesis, H3, the states after the
intervals are the same by the condition of root ADR 0892 (`samePlacing`).
H3 is not in `WellBehaved`: only the theorems that name it use it, and the d
and the shortfalls of IntervalReuseRounds.lean do not need it.
-/

namespace IntervalReuse

/-- Hypothesis H3: a page placed that ends the interval leaves no no-break waiting. `stepOnePageGrid` empties `sNoBreak`
where it ends an interval (Paginate.hs:1919, 1922). -/
def NoWaitAtEnd (g : Placer) : Prop :=
  ∀ env more v d, (g env more v d).finished = true → (g env more v d).state.noBreak = []

theorem runWith_noWait (g : Placer) (nw : NoWaitAtEnd g) (env : Env) (more : Bool) (n : Node) (d : Nat)
    (h : (runWith g env more n d).1.finished = true) : (runWith g env more n d).2.state.noBreak = [] := by
  exact congrArg (List.map (· + n.state.page)) (nw env more (view env (runStart n.state) n.left) d h)

theorem mem_filterMap' {α β : Type} (f : α → Option β) (xs : List α) (y : β) (h : y ∈ xs.filterMap f) :
    ∃ x, x ∈ xs ∧ f x = some y := by
  induction xs with
  | nil => cases h
  | cons x t ih =>
    simp only [List.filterMap] at h
    cases e : f x with
    | none => rw [e] at h; obtain ⟨z, h1, h2⟩ := ih h; exact ⟨z, List.mem_cons_of_mem _ h1, h2⟩
    | some z =>
      rw [e] at h
      cases h with
      | head => exact ⟨x, List.mem_cons_self _ _, e⟩
      | tail _ h => obtain ⟨z, h1, h2⟩ := ih h; exact ⟨z, List.mem_cons_of_mem _ h1, h2⟩

theorem mem_append' {α : Type} (x : α) (xs ys : List α) (h : x ∈ xs ++ ys) : x ∈ xs ∨ x ∈ ys := by
  induction xs with
  | nil => exact Or.inr h
  | cons y t ih => cases h with
    | head => exact Or.inl (List.mem_cons_self _ _)
    | tail _ h => exact (ih h).imp (List.mem_cons_of_mem _) id

theorem expand_noWait (g : Placer) (nw : NoWaitAtEnd g) (env : Env) (more : Bool) (n x : Node)
    (h : x ∈ (expand g env more n).1) : x.state.noBreak = [] := by
  obtain ⟨⟨f, y⟩, hy, rfl⟩ := mem_map_of h
  have hy := List.mem_filter.1 hy
  have hf : f = true := hy.2
  subst hf
  cases List.mem_cons.1 hy.1 with
  | inl e =>
    simp only [Prod.mk.injEq] at e
    simp only
    rw [e.2]; exact runWith_noWait g nw env more n 0 e.1.symm
  | inr hm =>
    obtain ⟨d, _, hd⟩ := mem_filterMap' _ _ _ hm
    simp only at hd
    split at hd
    · simp only [Option.some.injEq, Prod.mk.injEq] at hd
      rw [← hd.2]; exact runWith_noWait g nw env more n d hd.1
    · cases hd

theorem mem_join' {α : Type} (xs : List (List α)) (x : α) (h : x ∈ xs.join) : ∃ l, l ∈ xs ∧ x ∈ l := by
  induction xs with
  | nil => cases h
  | cons y ys ih =>
    cases mem_append' _ _ _ h with
    | inl h => exact ⟨y, List.mem_cons_self _ _, h⟩
    | inr h => obtain ⟨l, h1, h2⟩ := ih h; exact ⟨l, List.mem_cons_of_mem _ h1, h2⟩

theorem least_mem (rest : List Node) (n : Node) :
    rest.foldl (fun best x => if rankLt (dpRank x) (dpRank best) then x else best) n ∈ n :: rest := by
  induction rest generalizing n with
  | nil => exact List.mem_cons_self _ _
  | cons x xs ih =>
    simp only [List.foldl]
    cases List.mem_cons.1 (ih (if rankLt (dpRank x) (dpRank n) then x else n)) with
    | inl h =>
      rw [h]; split
      · exact List.mem_cons_of_mem _ (List.mem_cons_self _ _)
      · exact List.mem_cons_self _ _
    | inr h => exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ h)

theorem pickWinner_mem (ns : List Node) (w : Node) (h : pickWinner ns = some w) : w ∈ ns := by
  cases ns with
  | nil => cases h
  | cons n rest => simp only [pickWinner, Option.some.injEq] at h; rw [← h]; exact least_mem rest n

theorem solveLayers_noWait (g : Placer) (nw : NoWaitAtEnd g) (env : Env) (more : Bool) (fuel : Nat) (fin active : List Node)
    (best : Option Rank) (w : Node) (hf : ∀ n, n ∈ fin → n.state.noBreak = [])
    (h : solveLayers g env more fuel fin best active = some w) : w.state.noBreak = [] := by
  induction fuel generalizing fin active best with
  | zero => cases active with
    | nil => exact hf w (pickWinner_mem _ _ (by simpa [solveLayers] using h))
    | cons x s => simp [solveLayers] at h
  | succ fuel ih => cases active with
    | nil => exact hf w (pickWinner_mem _ _ (by simpa [solveLayers] using h))
    | cons x s =>
      simp only [solveLayers] at h
      refine ih _ _ _ ?_ h
      intro n hn
      cases mem_append' _ _ _ hn with
      | inl hn => exact hf n hn
      | inr hn =>
        obtain ⟨l, h1, h2⟩ := mem_join' _ _ hn
        obtain ⟨p, h3, rfl⟩ := mem_map_of h1
        obtain ⟨a, _, rfl⟩ := mem_map_of h3
        exact expand_noWait g nw env more a n h2

theorem solveWith_noWait (g : Placer) (nw : NoWaitAtEnd g) (env : Env) (fuel : Nat) (st : St) (input : Interval) (r : GridSolved)
    (h : solveWith g env fuel st input = some r) : r.st.noBreak = [] := by
  simp only [solveWith] at h
  cases hw : solveGridInterval g env fuel input.more st input.flows with
  | none => rw [hw] at h; cases h
  | some w =>
    rw [hw] at h; cases h
    exact solveLayers_noWait g nw env input.more fuel [] _ none w (fun _ h => by cases h) hw

/-- root ADR 0892 I1, for states that place the same. -/
theorem root_adr0892_i1_solveWith_sameState (g : Placer) (wb : WellBehaved g) (nw : NoWaitAtEnd g) (env : Env) (fuel : Nat) (a b : St)
    (input : Interval) (h : sameState a b = true) :
    OptRel SolvedSame (solveWith g env fuel a input) (solveWith g env fuel b input) := by
  have s := solveWith_read g wb env fuel a b input (read_of_sameState _ _ h)
  cases ha : solveWith g env fuel a input <;> cases hb : solveWith g env fuel b input <;> rw [ha, hb] at s
  · trivial
  · cases s
  · cases s
  · exact ⟨s.1, sameState_of_read _ _ s.2 (Or.inl (solveWith_noWait g nw env fuel a input _ ha))⟩

/-- root ADR 0893 I1, all the intervals: with the round before and any guesses, the intervals, the d of every page and the
shortfalls are those of solving each interval in turn without them. -/
theorem root_adr0893_i1_solveIntervals (g : Placer) (wb : WellBehaved g) (nw : NoWaitAtEnd g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st st' : St) (intervals : List Interval)
    (out : List GridInterval) (valid : ∀ i, i ∈ before → ValidHead g env fuel i) (same : sameState st st' = true)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalSame out out'
      ∧ shortfallsOf out = shortfallsOf out' := by
  suffices h : ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalSame out out' by
    obtain ⟨out', h1, h2⟩ := h
    exact ⟨out', h1, h2, shortfallsOf_read (h2.mono fun _ _ h =>
      ⟨h.1, read_of_sameState _ _ h.2.1, h.2.2.1, read_of_sameState _ _ h.2.2.2⟩)⟩
  induction intervals generalizing before guesses st st' out with
  | nil => simp only [solveIntervals] at solved; cases solved; exact ⟨[], rfl, trivial⟩
  | cons input rest ih =>
    obtain ⟨r, more, h1, h2, h3⟩ := solveIntervals_cons g env fuel before guesses st input rest out solved
    subst h3
    obtain ⟨r0, s1, s2, _⟩ := solveStep_validHead g wb env fuel _ st _ input r (fun i h => valid i (head_mem _ _ h)) h1
    have s := root_adr0892_i1_solveWith_sameState g wb nw env fuel st st' input same
    rw [show solveWith g env fuel st input = some r0 from s1] at s
    cases hr : solveWith g env fuel st' input with
    | none => rw [hr] at s; cases s
    | some r' =>
      rw [hr] at s
      have hs : sameState r.st r'.st = true := sameState_trans _ _ _ s2.2 s.2
      obtain ⟨out', t1, t2⟩ := ih _ _ _ r'.st _ (fun i h => valid i (drop_one_mem _ _ h)) hs h2
      refine ⟨⟨input, st', r'⟩ :: out', ?_, ⟨rfl, same, s2.1.trans s.1, hs⟩, t2⟩
      have hf : solveFrom g env fuel st' none input = some r' := hr
      simp only [solveIntervals, List.head?, hf, List.drop, t1]
      rfl

/-- The same after any number of rounds. -/
theorem root_adr0893_i1_rounds_sameState (g : Placer) (wb : WellBehaved g) (nw : NoWaitAtEnd g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval)
    (rounds : Rounds g env fuel before) (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∃ out', solveIntervals g env fuel [] [] st intervals = some out' ∧ AllRel IntervalSame out out'
      ∧ shortfallsOf out = shortfallsOf out' :=
  root_adr0893_i1_solveIntervals g wb nw env fuel before guesses st st intervals out
    (rounds_validHead g wb env fuel before rounds) (sameState_refl st) solved

end IntervalReuse
