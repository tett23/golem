import IntervalReuseModel

/-!
root ADR 0893 (draft): what is to be proved of the model in
IntervalReuseModel.lean. This is the design: every proof is `by sorry`.
design.md gives the planned dependencies, the two hypotheses on the placing of
a page, and what the model leaves to the comparison with the Haskell code.
-/

namespace IntervalReuse

/-! ## Relations -/

def AllRel {α β : Type} (R : α → β → Prop) : List α → List β → Prop
  | [], [] => True
  | a :: as, b :: bs => R a b ∧ AllRel R as bs
  | _, _ => False

def OptRel {α β : Type} (R : α → β → Prop) : Option α → Option β → Prop
  | some a, some b => R a b
  | none, none => True
  | _, _ => False

/-- The ids of what `view` gives. -/
def View.ids (v : View) : List Int :=
  (v.left.map (·.ids)).join ++ v.st.heldKey ++ v.st.heldRest ++ v.st.deferredOrigins.map (·.1)
    ++ (v.st.done.map (·.ids)).join

/-- The ids of a page placed. -/
def PageRun.ids (r : PageRun) : List Int :=
  r.state.heldKey ++ r.state.heldRest ++ r.state.deferredOrigins.map (·.1) ++ (r.state.done.map (·.ids)).join
    ++ r.state.unmet ++ (r.left.map (·.ids)).join ++ (r.unmets.map (·.ids)).join ++ (r.drawn.map (·.ids)).join
    ++ r.leftRuled

/-- Hypothesis H1: a page placed does not go back. Counted from the page of
the state, its pages are not negative; a no-break that waits from a page
before was waiting already. -/
def Forward (g : Placer) : Prop :=
  ∀ env more v d,
    0 ≤ (g env more v d).state.page
      ∧ (∀ po, po ∈ (g env more v d).state.done → 0 ≤ po.number)
      ∧ (∀ b, b ∈ (g env more v d).bodies → 0 ≤ b.1)
      ∧ (∀ e, e ∈ (g env more v d).empties → 0 ≤ e.1)
      ∧ (∀ l, (g env more v d).lastFilled = some l → 0 ≤ l)
      ∧ (∀ p, p ∈ (g env more v d).state.noBreak → 0 ≤ p ∨ p ∈ v.st.noBreak)

/-- Hypothesis H2: a page placed from flows and a state without an id holds no id. -/
def NoNewIds (g : Placer) : Prop :=
  ∀ env more v d, v.ids = [] → (g env more v d).ids = []

/-- The two hypotheses on the placing of a page. -/
structure WellBehaved (g : Placer) : Prop where
  forward : Forward g
  noNewIds : NoNewIds g

/-- A state and the flows left, and the same `k` ids and `m` pages on: all
that a page placed reads of the second is that of the first moved. `m` is
even, and with `m` not 0 neither state is on page 1; with `k` not 0 there is
no hard prefix. -/
def Moved (env : Env) (k m : Int) (st : St) (left : List Flow) (st' : St) (left' : List Flow) : Prop :=
  readPart st' = movePages m ((readPart st).moveIds k)
    ∧ left' = left.map (moveIds k)
    ∧ st'.page = st.page + m
    ∧ m % 2 = 0
    ∧ (m = 0 ∨ (1 < st.page ∧ 1 < st'.page))
    ∧ (k = 0 ∨ env.hardEmpty = true)

def movePageOut (k m : Int) (po : PageOut) : PageOut :=
  { po with number := po.number + m, ids := po.ids.map (· + k) }

/-- Two states of the search, the second that of the first moved. The column
closed last is the same moved, or in both it is on a page before. -/
def NodeMoved (env : Env) (k m : Int) (n n' : Node) : Prop :=
  Moved env k m n.state n.left n'.state n'.left
    ∧ n'.leftSpread = n.leftSpread.map (movePair m)
    ∧ n'.pages = n.pages
    ∧ n'.cost = n.cost
    ∧ n'.pending = (n.pending.1.map (· + m), n.pending.2)
    ∧ n'.dRev = n.dRev
    ∧ n'.shortfallsRev = n.shortfallsRev.map (movePair m)
    ∧ n'.greedy = n.greedy
    ∧ (n'.state.done.take 1 = (n.state.done.take 1).map (movePageOut k m)
        ∨ (closed n.state = true ∧ closed n'.state = true))

/-- Two results that the search does not tell apart: the same d of each page,
and states that place the same. -/
def SolvedSame (a b : GridSolved) : Prop := a.ds = b.ds ∧ sameState a.st b.st = true

/-- An interval kept whose result is that of solving it from its start. -/
def Valid (g : Placer) (env : Env) (fuel : Nat) (i : GridInterval) : Prop :=
  ∃ r, solveWith g env fuel i.start i.input = some r ∧ SolvedSame i.solved r

def IntervalSame (a b : GridInterval) : Prop :=
  a.input = b.input ∧ sameState a.start b.start = true ∧ SolvedSame a.solved b.solved

/-! ## Moving ids and pages -/

theorem root_adr0893_i2_moveIds_ids (k : Int) (f : Flow) :
    (moveIds k f).ids = f.ids.map (· + k) ∧ (moveIds k f).shape = f.shape ∧ (moveIds k f).slot = f.slot := by
  sorry

theorem root_adr0893_i2_moveIds_add (k l : Int) (f : Flow) : moveIds k (moveIds l f) = moveIds (l + k) f := by
  sorry

theorem root_adr0893_i2_moveIds_back (k : Int) (f : Flow) : moveIds (-k) (moveIds k f) = f := by
  sorry

theorem root_adr0892_i5_movePages_add (k l : Int) (st : St) : movePages k (movePages l st) = movePages (l + k) st := by
  sorry

theorem root_adr0893_i2_sameFlows_iff (k : Int) (old new : List Flow) :
    sameFlows k old new = true ↔ new = old.map (moveIds k) := by
  sorry

/-! ## States that place the same -/

theorem sameState_refl (a : St) : sameState a a = true := by
  sorry

theorem sameState_symm (a b : St) (h : sameState a b = true) : sameState b a = true := by
  sorry

theorem sameState_trans (a b c : St) (ab : sameState a b = true) (bc : sameState b c = true) :
    sameState a c = true := by
  sorry

theorem holdsNoId_of_sameState (a b : St) (h : sameState a b = true) : holdsNoId a = holdsNoId b := by
  sorry

theorem movedBy_zero_iff (a b : St) : movedBy a b = some 0 ↔ sameState a b = true := by
  sorry

/-! ## What a page placed reads -/

theorem moved_of_sameState (env : Env) (a b : St) (left : List Flow) (h : sameState a b = true) :
    Moved env 0 0 a left b left := by
  sorry

theorem moved_of_movedBy (env : Env) (guess st : St) (left : List Flow) (m : Int) (h : movedBy guess st = some m) :
    Moved env 0 m guess left st left := by
  sorry

/-- Conditions 2 to 5 of the ADR give `Moved`. -/
theorem moved_of_holdsNoId (env : Env) (old st : St) (left : List Flow) (k m : Int)
    (pages : movedBy old st = some m) (ids : k = 0 ∨ (env.hardEmpty = true ∧ holdsNoId old = true)) :
    Moved env k m old left st (left.map (moveIds k)) := by
  sorry

theorem view_of_moved (env : Env) (k m : Int) (st st' : St) (left left' : List Flow)
    (h : Moved env k m st left st' left') : view env st' left' = view env st left := by
  sorry

theorem baseOf_of_moved (env : Env) (k m : Int) (st st' : St) (left left' : List Flow)
    (h : Moved env k m st left st' left') (some : reachIds st left ≠ []) : baseOf st' left' = baseOf st left + k := by
  sorry

theorem placePage_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (st st' : St)
    (left left' : List Flow) (d : Nat) (h : Moved env k m st left st' left') :
    placePage g env more st' left' d = (placePage g env more st left d).move k m := by
  sorry

/-! ## Costs -/

theorem accountSpreadMismatch_moved (env : Env) (m : Int) (even : m % 2 = 0) (prevLeft : Option (Int × Nat))
    (bodies : List (Int × Nat)) :
    accountSpreadMismatch env (prevLeft.map (movePair m)) (bodies.map (movePair m))
      = ((accountSpreadMismatch env prevLeft bodies).1.map (movePair m), (accountSpreadMismatch env prevLeft bodies).2) := by
  sorry

theorem accountClosedPageCosts_moved (env : Env) (m : Int) (even : m % 2 = 0) (finished : Bool)
    (lastFilled : Option Int) (pending : Option Int × Nat) (prevLeft : Option (Int × Nat))
    (empties bodies : List (Int × Nat)) :
    accountClosedPageCosts env finished (lastFilled.map (· + m)) (pending.1.map (· + m), pending.2)
        (prevLeft.map (movePair m)) (empties.map (movePair m)) (bodies.map (movePair m))
      = let c := accountClosedPageCosts env finished lastFilled pending prevLeft empties bodies
        (c.1.map (movePair m), c.2.1, (c.2.2.1.map (· + m), c.2.2.2)) := by
  sorry

/-! ## The search of one interval -/

theorem dpRank_moved (env : Env) (k m : Int) (n n' : Node) (h : NodeMoved env k m n n') : dpRank n' = dpRank n := by
  sorry

theorem dpKey_moved (env : Env) (spreads : Bool) (k m : Int) (a a' b b' : Node) (ha : NodeMoved env k m a a')
    (hb : NodeMoved env k m b b') : dpKey spreads a' = dpKey spreads b' ↔ dpKey spreads a = dpKey spreads b := by
  sorry

theorem runWith_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (n n' : Node) (d : Nat)
    (h : NodeMoved env k m n n') :
    (runWith g env more n' d).1 = ((runWith g env more n d).1).move k m
      ∧ NodeMoved env k m (runWith g env more n d).2 (runWith g env more n' d).2 := by
  sorry

theorem expand_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (n n' : Node)
    (h : NodeMoved env k m n n') :
    AllRel (NodeMoved env k m) (expand g env more n).1 (expand g env more n').1
      ∧ AllRel (NodeMoved env k m) (expand g env more n).2 (expand g env more n').2 := by
  sorry

theorem pruneLayer_moved (env : Env) (spreads : Bool) (k m : Int) (maxStates : Nat) (ns ns' : List Node)
    (h : AllRel (NodeMoved env k m) ns ns') :
    AllRel (NodeMoved env k m) (pruneLayer spreads maxStates ns) (pruneLayer spreads maxStates ns') := by
  sorry

theorem pickWinner_moved (env : Env) (k m : Int) (ns ns' : List Node) (h : AllRel (NodeMoved env k m) ns ns') :
    OptRel (NodeMoved env k m) (pickWinner ns) (pickWinner ns') := by
  sorry

theorem solveLayers_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (fuel : Nat)
    (fin fin' active active' : List Node) (best : Option Rank) (hf : AllRel (NodeMoved env k m) fin fin')
    (ha : AllRel (NodeMoved env k m) active active') :
    OptRel (NodeMoved env k m) (solveLayers g env more fuel fin best active)
      (solveLayers g env more fuel fin' best active') := by
  sorry

/-- The search of an interval from a state and flows moved gives the result moved. -/
theorem solveGridInterval_moved (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (more : Bool) (k m : Int)
    (st st' : St) (flows flows' : List Flow) (h : Moved env k m st flows st' flows') :
    OptRel (NodeMoved env k m) (solveGridInterval g env fuel more st flows)
      (solveGridInterval g env fuel more st' flows') := by
  sorry

/-! ## Results taken over -/

/-- root ADR 0892 I1, for states that place the same. -/
theorem root_adr0892_i1_solveWith_sameState (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (a b : St)
    (input : Interval) (h : sameState a b = true) :
    OptRel SolvedSame (solveWith g env fuel a input) (solveWith g env fuel b input) := by
  sorry

/-- root ADR 0892 I5: a result moved is that of solving from the state moved. -/
theorem root_adr0892_i5_moveSolved (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (guess st : St)
    (input : Interval) (m : Int) (r : GridSolved) (pages : movedBy guess st = some m)
    (solved : solveWith g env fuel guess input = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame (moveSolved m guess st r) r' := by
  sorry

/-- root ADR 0893 I1, one interval: what `solvedBefore` gives is what solving the interval again gives. -/
theorem root_adr0893_i1_solvedBefore (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St)
    (input : Interval) (old : GridInterval) (r : GridSolved) (valid : Valid g env fuel old)
    (taken : solvedBefore env st input old = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  sorry

/-- root ADR 0893 I2 -/
theorem root_adr0893_i2_solvedBefore_flows (env : Env) (st : St) (input : Interval) (old : GridInterval)
    (r : GridSolved) (taken : solvedBefore env st input old = some r) :
    ∃ k m, old.input.flows.map (moveIds k) = input.flows ∧ input.more = old.input.more
      ∧ movedBy old.start st = some m := by
  sorry

/-- root ADR 0893 I3 -/
theorem root_adr0893_i3_solvedBefore_ids (env : Env) (st : St) (input : Interval) (old : GridInterval)
    (r : GridSolved) (taken : solvedBefore env st input old = some r)
    (ids : firstId input.flows ≠ firstId old.input.flows) :
    env.hardEmpty = true ∧ holdsNoId old.start = true ∧ holdsNoId old.solved.st = true := by
  sorry

/-- root ADR 0893 I4 -/
theorem root_adr0893_i4_solvedBefore_pages (env : Env) (st : St) (input : Interval) (old : GridInterval)
    (r : GridSolved) (taken : solvedBefore env st input old = some r) :
    (st.page - old.start.page) % 2 = 0 ∧ (st.page = old.start.page ∨ (1 < old.start.page ∧ 1 < st.page)) := by
  sorry

theorem solveFrom_sound (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St) (input : Interval)
    (old : Option GridInterval) (r : GridSolved) (valid : ∀ i, old = some i → Valid g env fuel i)
    (taken : solveFrom g env fuel st old input = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  sorry

/-- root ADR 0893 I1, all the intervals: with the round before and any guesses,
the intervals, the d of every page and the shortfalls are those of solving each
interval in turn without them. -/
theorem root_adr0893_i1_solveIntervals (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st st' : St) (intervals : List Interval)
    (out : List GridInterval) (valid : ∀ i, i ∈ before → Valid g env fuel i) (same : sameState st st' = true)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalSame out out'
      ∧ shortfallsOf out = shortfallsOf out' := by
  sorry

/-- The intervals kept for the next round are results of solving them: the hypothesis of the theorem above holds round after round. -/
theorem root_adr0893_i1_solveIntervals_valid (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval)
    (valid : ∀ i, i ∈ before → Valid g env fuel i)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∀ i, i ∈ out → Valid g env fuel i := by
  sorry

end IntervalReuse
