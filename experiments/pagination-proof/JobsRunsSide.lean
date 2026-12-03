/- Root ADR 0352: the keys golem-typeset gives the flows of a wrapped figure
   in free placement.  There the paragraphs beside a figure have first ids
   of their own (`besideFirsts`), so the owner of an `FContinued` is the
   paragraph beside the figure that holds its first line, not the figure.
   This file states the theorems of `JobsRunsOwners` on any keyed flows
   whose items keep together (`CA`), shows that the decisions of the loop
   read only the keys of the `FWrapped` flows (`SameW`), and keys the copy's
   flows with the owner of each `FContinued` (`sideFlow`), whose items keep
   together by `hcont`. -/
import JobsRunsValues

namespace JobsRunsSide
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners JobsRunsDecide JobsRunsValues

/-! ### The theorems of `JobsRunsOwners` on any keyed flows

`M` is any list of keyed flows whose items keep together (`CA M`).  Keyed
by `itemOwners` (`rekey M`), the flows the loop reads have the lines and
figures they have in `M`. -/

/-- `remainingKeyed` keyed by `itemOwners` over `M` has the lines and
    figures it has in `M`, when a finished item is that of a flow with slot
    ids at the figure `prior` (`hanc`). -/
theorem root_adr0352_i5_side_ca_remaining (M : List (Option Nat × Flow)) (first : Nat → Nat) (hca : CA M)
    (prior done : Option Nat)
    (hanc : ∀ key, done = some key → ∃ p y more, prior = some p ∧
      M.dropWhile (fun e => !isWrappedAt (first p) e.2) = y :: more ∧ bare y.2 = false ∧ y.1 = some key) :
    textOf (remainingOn (rekey M) first prior done) = textOf (remainingOn M first prior done) ∧
      sourceFigs ((remainingOn (rekey M) first prior done).map Prod.snd) =
        sourceFigs ((remainingOn M first prior done).map Prod.snd) :=
  content_of_core _ _ (rel_core _ _ (rel_remaining_of M first hca prior done hanc)).symm

/-- The rest of the item `key` after a flow with slot ids of it at `x` has
    the lines and figures it has in `M`. -/
theorem root_adr0352_i5_side_ca_rest (M : List (Option Nat × Flow)) (hca : CA M) (key x : Nat)
    (y : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hy : M.dropWhile (fun e => !isWrappedAt x e.2) = y :: more) (hyb : bare y.2 = false) (hyk : y.1 = some key) :
    textOf ((afterWrapped x (rekey M)).takeWhile (Q key)) = textOf ((afterWrapped x M).takeWhile (Q key)) ∧
      sourceFigs (((afterWrapped x (rekey M)).takeWhile (Q key)).map Prod.snd) =
        sourceFigs (((afterWrapped x M).takeWhile (Q key)).map Prod.snd) :=
  content_of_core _ _ (core_rest_of M hca key x y more hy hyb hyk).symm

/-- Before the figure `job`, whose first flow is of the item `key`: the
    flows before it, their `inside` and their `outside` have the lines they
    have in `M`. -/
theorem root_adr0352_i5_side_ca_before (M : List (Option Nat × Flow)) (first : Nat → Nat) (hca : CA M)
    (prior done : Option Nat)
    (hanc : ∀ key, done = some key → ∃ p y more, prior = some p ∧
      M.dropWhile (fun e => !isWrappedAt (first p) e.2) = y :: more ∧ bare y.2 = false ∧ y.1 = some key)
    (job key : Nat) (w : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hw : atOn M first prior done job = w :: more) (hwk : w.1 = some key) :
    textOf (beforeOn (rekey M) first prior done job) = textOf (beforeOn M first prior done job) ∧
      sourceFigs ((beforeOn (rekey M) first prior done job).map Prod.snd) =
        sourceFigs ((beforeOn M first prior done job).map Prod.snd) ∧
      textOf (inside key (beforeOn (rekey M) first prior done job)) = textOf (inside key (beforeOn M first prior done job)) ∧
      textOf (outside key (beforeOn (rekey M) first prior done job)) =
        textOf (outside key (beforeOn M first prior done job)) ∧
      sourceFigs ((inside key (beforeOn (rekey M) first prior done job)).map Prod.snd) =
        sourceFigs ((inside key (beforeOn M first prior done job)).map Prod.snd) ∧
      sourceFigs ((outside key (beforeOn (rekey M) first prior done job)).map Prod.snd) =
        sourceFigs ((outside key (beforeOn M first prior done job)).map Prod.snd) := by
  obtain ⟨hx, hi, ho⟩ := core_inside_of M first hca prior done hanc (first job) key w more hw hwk
  obtain ⟨h1, h2⟩ := content_of_core _ _ hx.symm
  exact ⟨h1, h2, (content_of_core _ _ hi.symm).1, (content_of_core _ _ ho.symm).1, (content_of_core _ _ hi.symm).2,
    (content_of_core _ _ ho.symm).2⟩

/-! ### The decisions read only the keys of the `FWrapped` flows

`SameW l l'`: the same flows, with the same key at each `FWrapped`.  Both
decisions of the loop read the key of the first flow at a figure's
`FWrapped`, and the flows before it are dropped by `break` whatever their
keys; a finished item drops only flows before the figure, whose item is not
the finished one.  So any keys that agree with the copy's at the `FWrapped`
flows give the decisions of the copy. -/

/-- `FWrapped`. -/
def isW : Flow → Bool
  | .wrapped _ _ _ => true
  | _ => false

theorem isW_at (x : Nat) (f : Flow) (h : isWrappedAt x f = true) : isW f = true := by
  cases f <;> first | rfl | cases h

theorem isW_not_continued (f : Flow) (h : isW f = true) : isContinued f = false := by
  cases f <;> first | rfl | cases h

theorem isW_not_bare (f : Flow) (h : isW f = true) : bare f = false := by
  cases f <;> simp_all [isW, bare, flowText, List.isEmpty]

/-- The same flows, with the same key at each `FWrapped`. -/
def SameW : List (Option Nat × Flow) → List (Option Nat × Flow) → Prop
  | [], [] => True
  | e :: l, e' :: l' => e.2 = e'.2 ∧ (isW e.2 = true → e.1 = e'.1) ∧ SameW l l'
  | _, _ => False

theorem sameW_append : ∀ (a a' b b' : List (Option Nat × Flow)), SameW a a' → SameW b b' → SameW (a ++ b) (a' ++ b')
  | [], [], _, _, _, hb => hb
  | _ :: a, _ :: a', b, b', ⟨h2, h1, h⟩, hb => ⟨h2, h1, sameW_append a a' b b' h hb⟩
  | [], _ :: _, _, _, h, _ => h.elim
  | _ :: _, [], _, _, h, _ => h.elim

/-- A list `SameW` agrees with, `Agree` with a third: `SameW` with it. -/
theorem sameW_agree : ∀ (a b c : List (Option Nat × Flow)), SameW a b → Agree b c → SameW a c
  | [], [], [], _, _ => trivial
  | _ :: a, _ :: b, _ :: c, ⟨h2, h1, h⟩, ⟨g2, g1, g⟩ =>
    ⟨h2.trans g2, fun hw => (h1 hw).trans (g1 (by rw [← h2]; exact isW_not_bare _ hw)), sameW_agree a b c h g⟩
  | [], _ :: _, _, h, _ => h.elim
  | _ :: _, [], _, h, _ => h.elim
  | [], [], _ :: _, _, h => h.elim
  | _ :: _, _ :: _, [], _, h => h.elim

theorem sameW_flowWhile (p : Flow → Bool) : ∀ (l l' : List (Option Nat × Flow)), SameW l l' →
    SameW (l.takeWhile (fun e => p e.2)) (l'.takeWhile (fun e => p e.2)) ∧
      SameW (l.dropWhile (fun e => p e.2)) (l'.dropWhile (fun e => p e.2))
  | [], [], _ => ⟨trivial, trivial⟩
  | e :: l, e' :: l', ⟨h2, h1, h⟩ => by
    simp only [List.takeWhile, List.dropWhile, h2]
    cases p e'.2
    · exact ⟨trivial, ⟨h2, h1, h⟩⟩
    · exact ⟨⟨h2, h1, (sameW_flowWhile p l l' h).1⟩, (sameW_flowWhile p l l' h).2⟩
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim

theorem sameW_tail : ∀ (D D' : List (Option Nat × Flow)), SameW D D' →
    SameW (match D with
      | [] => []
      | _ :: rest => match rest with
        | [] => []
        | e :: more => if isContinued e.2 then more else e :: more)
      (match D' with
      | [] => []
      | _ :: rest => match rest with
        | [] => []
        | e :: more => if isContinued e.2 then more else e :: more)
  | [], [], _ => trivial
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim
  | _ :: [], _ :: [], _ => trivial
  | _ :: [], _ :: _ :: _, h => h.2.2.elim
  | _ :: _ :: _, _ :: [], h => h.2.2.elim
  | _ :: e :: more, _ :: e' :: more', ⟨_, _, h2, h1, hm⟩ => by
    show SameW (if isContinued e.2 then more else e :: more) (if isContinued e'.2 then more' else e' :: more')
    rw [← h2]
    cases isContinued e.2
    · exact ⟨h2, h1, hm⟩
    · exact hm

theorem sameW_afterOn (M M' : List (Option Nat × Flow)) (first : Nat → Nat) (prior : Option Nat) (h : SameW M M') :
    SameW (afterOn M first prior) (afterOn M' first prior) := by
  cases prior with
  | none => exact h
  | some p =>
    have hd := (sameW_flowWhile (fun f => !isWrappedAt (first p) f) M M' h).2
    show SameW (afterWrapped _ M) (afterWrapped _ M')
    unfold afterWrapped
    generalize M.dropWhile (fun e => !isWrappedAt (first p) e.2) = D at hd
    generalize M'.dropWhile (fun e => !isWrappedAt (first p) e.2) = D' at hd
    exact sameW_tail D D' hd

/-- `break` at the first `FWrapped` of `x`. -/
theorem atJob_split (x : Nat) (U V : List (Option Nat × Flow)) (w : Option Nat × Flow)
    (hU : ∀ e, e ∈ U → isWrappedAt x e.2 = false) (hw : isWrappedAt x w.2 = true) :
    atJob x (U ++ w :: V) = w :: V := by
  unfold atJob
  rw [dropWhile_append_all _ _ _ (fun e he => by simp [hU e he])]
  simp [List.dropWhile, hw]

/-- After a finished item `d`, `break` finds the first `FWrapped` of `x`
    when its key is not `d`, whatever the keys before it. -/
theorem atJob_drop (x d : Nat) (V : List (Option Nat × Flow)) (w : Option Nat × Flow)
    (hw : isWrappedAt x w.2 = true) (hd : w.1 ≠ some d) :
    ∀ U : List (Option Nat × Flow), (∀ e, e ∈ U → isWrappedAt x e.2 = false) →
      atJob x ((U ++ w :: V).dropWhile (Q d)) = w :: V
  | [], _ => by
    have hq : Q d w = false := by
      unfold Q
      cases h : (w.1 == some d)
      · rfl
      · exact absurd ((beq_iff_eq _ _).mp h) hd
    simp only [List.nil_append, List.dropWhile, hq]
    exact atJob_split x [] V w (fun _ h => by cases h) hw
  | u :: U, hU => by
    rw [List.cons_append]
    cases hq : Q d u
    · simp only [List.dropWhile, hq]
      exact atJob_split x (u :: U) V w hU hw
    · simp only [List.dropWhile, hq]
      exact atJob_drop x d V w hw hd U (fun e he => hU e (List.mem_cons_of_mem _ he))

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok) (t : Nat → Option α)

theorem afterPrior_on (prior : Option Nat) : m.afterPrior t prior = afterOn (m.flow t) (m.firstOf t) prior := by
  cases prior <;> rfl

/-- On keys that agree with the copy's at the `FWrapped` flows, the first
    flow at a figure the loop reaches is its `FWrapped`, under the item of
    its unit. -/
theorem at_same (M : List (Option Nat × Flow)) (hM : SameW (m.flow t) M) (prior done : Option Nat) (job : Nat)
    (hj : m.Wr job) (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k) :
    ∃ w more, atOn M (m.firstOf t) prior done job = w :: more ∧ w.1 = m.keyOf job ∧
      isWrappedAt (m.firstOf t job) w.2 = true := by
  obtain ⟨y, more, hy, hyk⟩ := JobsRunsInputs.FlowModel.head_afterPrior m ok t prior job hj hp
  rw [afterPrior_on] at hy
  have hA := sameW_afterOn (m.flow t) M (m.firstOf t) prior hM
  have hD := (sameW_flowWhile (fun f => !isWrappedAt (m.firstOf t job) f) _ _ hA).2
  unfold atJob at hy
  rw [hy] at hD
  have hyw : isWrappedAt (m.firstOf t job) y.2 = true := by
    simpa using JobsRunsFlow.FlowModel.dropWhile_head _ _ y more hy
  have hsplit := (JobsRunsFlow.takeWhile_dropWhile (fun e : Option Nat × Flow => !isWrappedAt (m.firstOf t job) e.2)
    (afterOn M (m.firstOf t) prior)).symm
  have hU : ∀ e, e ∈ (afterOn M (m.firstOf t) prior).takeWhile (fun e => !isWrappedAt (m.firstOf t job) e.2) →
      isWrappedAt (m.firstOf t job) e.2 = false := by
    intro e he; simpa using mem_takeWhile_imp _ _ e he
  generalize (afterOn M (m.firstOf t) prior).takeWhile (fun e => !isWrappedAt (m.firstOf t job) e.2) = T at hsplit hU
  generalize (afterOn M (m.firstOf t) prior).dropWhile (fun e => !isWrappedAt (m.firstOf t job) e.2) = D at hD hsplit
  match D, hD, hsplit with
  | y' :: more', ⟨h2, h1, _⟩, hsplit =>
    have hy'k : y'.1 = m.keyOf job := by rw [← h1 (isW_at _ _ hyw), hyk]
    have hy'w : isWrappedAt (m.firstOf t job) y'.2 = true := by rw [← h2]; exact hyw
    refine ⟨y', more', ?_, hy'k, hy'w⟩
    cases done with
    | none =>
      show atJob _ (afterOn M (m.firstOf t) prior) = _
      rw [hsplit]; exact atJob_split _ _ _ _ hU hy'w
    | some d =>
      show atJob _ ((afterOn M (m.firstOf t) prior).dropWhile (Q d)) = _
      rw [hsplit]
      exact atJob_drop _ d more' y' hy'w (by rw [hy'k]; exact hd d rfl) _ hU

/-- `jobsFrom` reads of the figure `job` the item `itemOfC`, on any keys
    that agree with the copy's at the `FWrapped` flows. -/
theorem root_adr0352_i5_side_keyAt (M : List (Option Nat × Flow)) (hM : SameW (m.flow t) M) (retaining : Bool)
    (prior done : Option Nat) (job : Nat) (later : List Nat) (g : m.G prior done (job :: later)) :
    keyAt retaining (atOn M (m.firstOf t) prior done job) = itemOfC retaining m.keyOf job := by
  obtain ⟨_, hwp, hjs⟩ := g
  obtain ⟨hw, hlt, hd⟩ := hjs job (List.mem_cons_self _ _)
  obtain ⟨w, more, hat, hwk, _⟩ := at_same m ok t M hM prior done job hw (fun p hp' => ⟨hwp p hp', hlt p hp'⟩) hd
  rw [hat]
  rcases w with ⟨k, f⟩
  simp only at hwk
  subst hwk
  cases retaining <;> cases h : m.keyOf job <;> simp [keyAt, itemOfC, h]

/-- `itemJobs` takes the figure `next` into the item `key` exactly when
    `itemOfC` gives it that item, on any keys that agree with the copy's at
    the `FWrapped` flows. -/
theorem root_adr0352_i5_side_nextIn (M : List (Option Nat × Flow)) (hM : SameW (m.flow t) M) (key prior next : Nat)
    (hp : m.Wr prior) (hn : m.Wr next) (hlt : prior < next) :
    nextIn key (atOn M (m.firstOf t) (some prior) none next) = true ↔ itemOfC true m.keyOf next = some key := by
  obtain ⟨w, more, hat, hwk, _⟩ := at_same m ok t M hM (some prior) none next hn
    (fun p hp' => by cases hp'; exact ⟨hp, hlt⟩) (fun _ h => by cases h)
  rw [hat]
  rcases w with ⟨k, f⟩
  simp only at hwk
  subst hwk
  cases h : m.keyOf next <;> simp [nextIn, itemOfC, h]

end

/-- `[key | retaining, (Just key, _, _) <- take 1 atJob]` on the keys `M t`
    at the table `t`. -/
def keyAtM {α : Type} (m : JobsRunsFlow.FlowModel α) (M : (Nat → Option α) → List (Option Nat × Flow))
    (retaining : Bool) (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : Option Nat :=
  keyAt retaining (atOn (M t) (m.firstOf t) prior done job)

/-- The guard of `itemJobs` on the keys `M t` at the table `t`. -/
def nextM {α : Type} (m : JobsRunsFlow.FlowModel α) (M : (Nat → Option α) → List (Option Nat × Flow))
    (t : Nat → Option α) (key prior next : Nat) : Bool :=
  nextIn key (atOn (M t) (m.firstOf t) (some prior) none next)

/-- golem-typeset's loop, whose decisions read keys that agree with the
    copy's at the `FWrapped` flows, returns what `jobsFromT` with `itemOfC`
    returns. -/
theorem root_adr0352_i5_side_jobsFrom {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retaining : Bool) (j : JobsT (Nat → Option α)) (hj : j.itemOf = itemOfC retaining m.keyOf)
    (hretain : ∀ {β : Type} (t : Nat → Option α) (trial : St → Except Failure (β × St)) (at' : St) (r : β × St),
      j.retain t trial at' = .ok r → ∃ s r', trial s = .ok r' ∧ r'.1 = r.1)
    (M : (Nat → Option α) → List (Option Nat × Flow)) (hM : ∀ t, SameW (m.flow t) (M t))
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (hinc : JobsRunsFlow.FlowModel.Ascending jobs) (hjobs : ∀ x, x ∈ jobs → m.Wr x) :
    jobsFromK j (keyAtM m M retaining) (nextM m M) none none t cursor jobs = jobsFromT j none none t cursor jobs := by
  have hkey : (∀ x, itemOfC retaining m.keyOf x = none) ∨ (∀ x, itemOfC retaining m.keyOf x = m.keyOf x) :=
    root_adr0352_i5_inputs_hkey retaining m.keyOf
  have g0 : m.G none none jobs := by
    refine ⟨hinc, ?_, ?_⟩
    · intro p hp; cases hp
    · intro x hx
      exact ⟨hjobs x hx, fun p hp => (by cases hp), fun k hk => (by cases hk)⟩
  refine jobsFromK_eq (j := j) (keyAtT := keyAtM m M retaining) (nextT := nextM m M) (G := m.G) (gnext := m.gnext)
    (gend := ?_) (hK := ?_) (hN := ?_) (hretain := hretain) none none t cursor jobs
    g0 (fun k hk => by cases hk)
  · intro prior key later hp hh g
    rw [hj] at hp hh
    exact m.gend (itemOfC retaining m.keyOf) hkey hcont prior key later hp hh g
  · intro t prior done job later g _
    rw [hj]
    exact root_adr0352_i5_side_keyAt m ok t (M t) (hM t) retaining prior done job later g
  · intro t key prior next more g hp
    rw [hj] at hp ⊢
    obtain ⟨hr, _⟩ := itemOfC_some retaining m.keyOf prior key hp
    subst hr
    obtain ⟨_, hwp, hjs⟩ := g
    obtain ⟨hn, hlt, _⟩ := hjs next (List.mem_cons_self _ _)
    exact root_adr0352_i5_side_nextIn m ok t (M t) (hM t) key prior next (hwp prior rfl) hn (hlt prior rfl)

/-! ### The owner of an `FContinued` in free placement

`numberFigure` puts the lines beside a figure after its `FWrapped` and, if
any are left, in an `FContinued`.  In free placement the paragraphs beside
the figure have first ids of their own, so `itemOwners` gives the
`FContinued` the paragraph that holds its first line: the unit `sd i` of
the figure `i`.  `sideFlow` keys each `FContinued` of the unit `i` by the
item of the unit `sd i`, and every other flow by the item of its unit.

Each flow has a position: its unit, or `sd i` for an `FContinued` of the
unit `i`, and its key is the item of the unit at its position.  The
positions do not decrease along the flows when `sd i` is not before `i`
(`hsd`), the units between `i` and `sd i` give no flows (`hgap`, the
paragraphs beside the figure and the controls and gaps between them), and
the flows of a unit with `sd i ≠ i` end with its `FContinued` flows
(`hlast`).  Then `hcont`, read at the positions, keeps the items together. -/

/-- The position of a flow of the unit `i`. -/
def posOf (sd : Nat → Nat) (i : Nat) (f : Flow) : Nat :=
  match isContinued f with
  | true => sd i
  | false => i

theorem posOf_cont (sd : Nat → Nat) (i : Nat) (f : Flow) (h : isContinued f = true) : posOf sd i f = sd i := by
  unfold posOf; rw [h]

theorem posOf_not (sd : Nat → Nat) (i : Nat) (f : Flow) (h : isContinued f = false) : posOf sd i f = i := by
  unfold posOf; rw [h]

/-- The flows of the units from `i`, each with its position and keyed by the
    item of the unit at it. -/
def sideP (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (sd : Nat → Nat) :
    Nat → Nat → List Nat → List (Nat × (Option Nat × Flow))
  | _, _, [] => []
  | i, n, c :: cs =>
    (emit i n c).map (fun f => (posOf sd i f, (keyOf (posOf sd i f), f))) ++ sideP emit keyOf sd (i + 1) (n + c) cs

/-- The copy's flows keyed as `itemOwners` keys them in free placement:
    each `FContinued` of the unit `i` by the item of the unit `sd t i`. -/
def sideFlow {α : Type} (m : JobsRunsFlow.FlowModel α) (sd : (Nat → Option α) → Nat → Nat) (t : Nat → Option α) :
    List (Option Nat × Flow) :=
  (sideP (m.emit t) m.keyOf (sd t) 0 m.next (m.counts t)).map Prod.snd

theorem sameW_unit (keyOf : Nat → Option Nat) (sd : Nat → Nat) (i : Nat) : ∀ l : List Flow,
    SameW (l.map (fun f => (keyOf i, f))) ((l.map (fun f => (posOf sd i f, (keyOf (posOf sd i f), f)))).map Prod.snd)
  | [] => trivial
  | f :: l => by
    simp only [List.map_cons]
    exact ⟨rfl, fun h => by show keyOf i = keyOf (posOf sd i f); rw [posOf_not sd i f (isW_not_continued f h)],
      sameW_unit keyOf sd i l⟩

theorem sameW_sideP (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (sd : Nat → Nat) :
    ∀ (cs : List Nat) (i n : Nat), SameW (emitFlows emit keyOf i n cs) ((sideP emit keyOf sd i n cs).map Prod.snd)
  | [], _, _ => trivial
  | c :: cs, i, n => by
    rw [emitFlows, sideP, List.map_append]
    exact sameW_append _ _ _ _ (sameW_unit keyOf sd i (emit i n c)) (sameW_sideP emit keyOf sd cs (i + 1) (n + c))

/-- The flows keyed with the owner of each `FContinued` agree with the
    copy's at the `FWrapped` flows, and so do they keyed by `itemOwners`. -/
theorem root_adr0352_i5_side_sameW {α : Type} (m : JobsRunsFlow.FlowModel α) (sd : (Nat → Option α) → Nat → Nat)
    (t : Nat → Option α) : SameW (m.flow t) (sideFlow m sd t) ∧ SameW (m.flow t) (rekey (sideFlow m sd t)) :=
  ⟨sameW_sideP _ _ _ _ _ _, sameW_agree _ _ _ (sameW_sideP _ _ _ _ _ _) (agree_rekey _)⟩

/-! #### The items keep together -/

/-- Positions that do not decrease along the list. -/
def Mono (P : List (Nat × (Option Nat × Flow))) : Prop :=
  ∀ U x V y, P = U ++ x :: V → y ∈ V → x.1 ≤ y.1

theorem map_split {β γ : Type} (g : β → γ) : ∀ (P : List β) (U : List γ) (x : γ) (V : List γ),
    P.map g = U ++ x :: V → ∃ U0 x0 V0, P = U0 ++ x0 :: V0 ∧ U0.map g = U ∧ g x0 = x ∧ V0.map g = V
  | [], U, _, _, h => by cases U <;> cases h
  | p :: P, [], x, V, h => by
    simp only [List.map_cons, List.nil_append, List.cons.injEq] at h
    exact ⟨[], p, P, rfl, rfl, h.1, h.2⟩
  | p :: P, u :: U, x, V, h => by
    simp only [List.map_cons, List.cons_append, List.cons.injEq] at h
    obtain ⟨U0, x0, V0, hP, hU, hx, hV⟩ := map_split g P U x V h.2
    exact ⟨p :: U0, x0, V0, by rw [hP]; rfl, by rw [List.map_cons, hU, h.1], hx, hV⟩

/-- Keys read at positions that do not decrease keep each item together
    when the items of the units do (`hcont`). -/
theorem ca_of_pos (keyOf : Nat → Option Nat)
    (hcont : ∀ a b c key, a < b → b < c → keyOf a = some key → keyOf c = some key → keyOf b = some key)
    (P : List (Nat × (Option Nat × Flow))) (hm : Mono P) (hk : ∀ x, x ∈ P → x.2.1 = keyOf x.1) :
    CA (P.map Prod.snd) := by
  intro U x V k hM ⟨a, ha, hak⟩ ⟨y, hy, hyk⟩
  obtain ⟨U0, x0, V0, hP, hU, hx, hV⟩ := map_split Prod.snd P U x V hM
  rw [← hU] at ha
  rw [← hV] at hy
  obtain ⟨a0, ha0, hga⟩ := List.mem_map.mp ha
  obtain ⟨y0, hy0, hgy⟩ := List.mem_map.mp hy
  obtain ⟨U1, U2, hU0⟩ := split_of_mem U0 a0 ha0
  have hax : a0.1 ≤ x0.1 := hm U1 a0 (U2 ++ x0 :: V0) x0 (by rw [hP, hU0, List.append_assoc]; rfl)
    (JobsRunsOwners.mem_append_right' U2 (List.mem_cons_self _ _))
  have hxy : x0.1 ≤ y0.1 := hm U0 x0 V0 y0 hP hy0
  have hka : keyOf a0.1 = some k := by
    rw [← hk a0 (by rw [hP]; exact JobsRunsOwners.mem_append_left' _ ha0), hga, hak]
  have hky : keyOf y0.1 = some k := by
    rw [← hk y0 (by rw [hP]; exact JobsRunsOwners.mem_append_right' _ (List.mem_cons_of_mem _ hy0)), hgy, hyk]
  have hkx : x.1 = keyOf x0.1 := by
    rw [← hx]; exact hk x0 (by rw [hP]; exact JobsRunsOwners.mem_append_right' _ (List.mem_cons_self _ _))
  rw [hkx]
  rcases Nat.eq_or_lt_of_le hax with e | lt1
  · rw [← e]; exact hka
  · rcases Nat.eq_or_lt_of_le hxy with e | lt2
    · rw [e]; exact hky
    · exact hcont _ _ _ k lt1 lt2 hka hky

theorem mono_append (A B : List (Nat × (Option Nat × Flow))) (ha : Mono A) (hb : Mono B)
    (hab : ∀ x y, x ∈ A → y ∈ B → x.1 ≤ y.1) : Mono (A ++ B) := by
  intro U x V y hM hy
  rcases split_append x V B A U hM with ⟨V1, hA, hV⟩ | ⟨U2, _, hB⟩
  · rw [hV] at hy
    rcases JobsRunsFlow.mem_app hy with hy | hy
    · exact ha U x V1 y hA hy
    · exact hab x y (by rw [hA]; exact JobsRunsOwners.mem_append_right' U (List.mem_cons_self _ _)) hy
  · exact hb U2 x V y hB hy

/-- The flows of one unit: its `FContinued` flows, at `sd i`, come last
    unless `sd i` is `i`. -/
theorem mono_unit (keyOf : Nat → Option Nat) (sd : Nat → Nat) (i : Nat) (l : List Flow) (hsd : i ≤ sd i)
    (hlast : sd i ≠ i → ∀ U f V g, l = U ++ f :: V → isContinued f = true → g ∈ V → isContinued g = true) :
    Mono (l.map (fun f => (posOf sd i f, (keyOf (posOf sd i f), f)))) := by
  intro U x V y hM hy
  obtain ⟨U0, x0, V0, hl, _, hx, hV⟩ := map_split _ l U x V hM
  rw [← hV] at hy
  obtain ⟨y0, hy0, hgy⟩ := List.mem_map.mp hy
  rw [← hx, ← hgy]
  show posOf sd i x0 ≤ posOf sd i y0
  cases hc : isContinued x0
  · rw [posOf_not sd i x0 hc]
    cases hc' : isContinued y0
    · rw [posOf_not sd i y0 hc']; exact Nat.le_refl _
    · rw [posOf_cont sd i y0 hc']; exact hsd
  · rw [posOf_cont sd i x0 hc]
    cases hc' : isContinued y0
    · rw [posOf_not sd i y0 hc']
      by_cases he : sd i = i
      · rw [he]; exact Nat.le_refl _
      · have := hlast he U0 x0 V0 y0 hl hc hy0
        rw [hc'] at this; cases this
    · rw [posOf_cont sd i y0 hc']; exact Nat.le_refl _

/-- A flow of the units from `i` is at or after a unit, from `i` on, that
    gives flows. -/
theorem sideP_lower (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (sd : Nat → Nat)
    (hsd : ∀ u, u ≤ sd u) : ∀ (cs : List Nat) (i n : Nat) (y : Nat × (Option Nat × Flow)),
      y ∈ sideP emit keyOf sd i n cs → ∃ u n' c', i ≤ u ∧ emit u n' c' ≠ [] ∧ u ≤ y.1
  | [], _, _, _, h => by cases h
  | c :: cs, i, n, y, h => by
    rw [sideP] at h
    rcases JobsRunsFlow.mem_app h with h | h
    · obtain ⟨f, hf, hy⟩ := List.mem_map.mp h
      refine ⟨i, n, c, Nat.le_refl _, (fun he => by rw [he] at hf; cases hf), ?_⟩
      rw [← hy]
      show i ≤ posOf sd i f
      cases hc : isContinued f
      · rw [posOf_not sd i f hc]; exact Nat.le_refl _
      · rw [posOf_cont sd i f hc]; exact hsd i
    · obtain ⟨u, n', c', hu, hne, huy⟩ := sideP_lower emit keyOf sd hsd cs (i + 1) (n + c) y h
      exact ⟨u, n', c', by omega, hne, huy⟩

theorem mono_sideP (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (sd : Nat → Nat)
    (hsd : ∀ u, u ≤ sd u) (hgap : ∀ i u n c, i < u → u < sd i → emit u n c = [])
    (hlast : ∀ i n c, sd i ≠ i → ∀ U f V g, emit i n c = U ++ f :: V → isContinued f = true → g ∈ V →
      isContinued g = true) :
    ∀ (cs : List Nat) (i n : Nat), Mono (sideP emit keyOf sd i n cs)
  | [], _, _ => by
    intro U x V y h _
    cases U <;> cases h
  | c :: cs, i, n => by
    rw [sideP]
    refine mono_append _ _ (mono_unit keyOf sd i _ (hsd i) (hlast i n c))
      (mono_sideP emit keyOf sd hsd hgap hlast cs (i + 1) (n + c)) ?_
    intro x y hx hy
    obtain ⟨f, _, hxf⟩ := List.mem_map.mp hx
    obtain ⟨u, n', c', hu, hne, huy⟩ := sideP_lower emit keyOf sd hsd cs (i + 1) (n + c) y hy
    rw [← hxf]
    show posOf sd i f ≤ y.1
    cases hc : isContinued f
    · rw [posOf_not sd i f hc]; omega
    · rw [posOf_cont sd i f hc]
      have : ¬ u < sd i := fun hlt => hne (hgap i u n' c' (by omega) hlt)
      omega

theorem sideP_keys (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (sd : Nat → Nat) :
    ∀ (cs : List Nat) (i n : Nat) (x : Nat × (Option Nat × Flow)), x ∈ sideP emit keyOf sd i n cs → x.2.1 = keyOf x.1
  | [], _, _, _, h => by cases h
  | c :: cs, i, n, x, h => by
    rw [sideP] at h
    rcases JobsRunsFlow.mem_app h with h | h
    · obtain ⟨f, _, hf⟩ := List.mem_map.mp h
      rw [← hf]
    · exact sideP_keys emit keyOf sd cs (i + 1) (n + c) x h

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α)
  (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
  (sd : (Nat → Option α) → Nat → Nat) (hsd : ∀ t u, u ≤ sd t u)
  (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
  (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
    isContinued g = true)
  (t : Nat → Option α)

/-- `hcont` keeps the items together in the flows keyed with the owner of
    each `FContinued`. -/
theorem root_adr0352_i5_side_ca : CA (sideFlow m sd t) :=
  ca_of_pos m.keyOf hcont _ (mono_sideP _ _ _ (hsd t) (hgap t) (hlast t) _ _ _) (sideP_keys _ _ _ _ _ _)

variable (ok : m.Ok)

/-- The `FWrapped` of a figure, keyed by its unit, in the flows keyed with
    the owner of each `FContinued`. -/
theorem side_anchors (prior done : Option Nat) (hp : ∀ p, prior = some p → m.Wr p)
    (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    ∀ key, done = some key → ∃ p y more, prior = some p ∧
      (sideFlow m sd t).dropWhile (fun e => !isWrappedAt (m.firstOf t p) e.2) = y :: more ∧ bare y.2 = false ∧
        y.1 = some key := by
  intro key hk
  obtain ⟨p, y, more, hpr, hy, hyb, hyk⟩ := anchors m ok t prior done hp hd key hk
  have hD := (sameW_flowWhile (fun f => !isWrappedAt (m.firstOf t p) f) _ _ (root_adr0352_i5_side_sameW m sd t).1).2
  rw [hy] at hD
  have hyw : isWrappedAt (m.firstOf t p) y.2 = true := by
    simpa using JobsRunsFlow.FlowModel.dropWhile_head _ _ y more hy
  generalize hE : (sideFlow m sd t).dropWhile (fun e => !isWrappedAt (m.firstOf t p) e.2) = D at hD
  match D, hD, hE with
  | y' :: more', ⟨h2, h1, _⟩, hE =>
    exact ⟨p, y', more', hpr, hE, by rw [← h2]; exact hyb, by rw [← h1 (isW_at _ _ hyw), hyk]⟩

/-- In free placement, `remainingKeyed` keyed by `itemOwners` has the lines
    and figures of the flows keyed with the owner of each `FContinued`. -/
theorem root_adr0352_i5_side_remaining (prior done : Option Nat) (hp : ∀ p, prior = some p → m.Wr p)
    (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    textOf (remainingOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done) =
        textOf (remainingOn (sideFlow m sd t) (m.firstOf t) prior done) ∧
      sourceFigs ((remainingOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done).map Prod.snd) =
        sourceFigs ((remainingOn (sideFlow m sd t) (m.firstOf t) prior done).map Prod.snd) :=
  root_adr0352_i5_side_ca_remaining _ _ (root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t) prior done
    (side_anchors m sd t ok prior done hp hd)

/-- In free placement, the rest of the item of the figure `prior` keyed by
    `itemOwners` has the lines and figures it has keyed with the owner of
    each `FContinued`. -/
theorem root_adr0352_i5_side_rest (key prior : Nat) (hp : m.Wr prior) (hk : m.keyOf prior = some key) :
    textOf ((remainingOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) none).takeWhile (Q key)) =
        textOf ((remainingOn (sideFlow m sd t) (m.firstOf t) (some prior) none).takeWhile (Q key)) ∧
      sourceFigs (((remainingOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) none).takeWhile (Q key)).map
          Prod.snd) =
        sourceFigs (((remainingOn (sideFlow m sd t) (m.firstOf t) (some prior) none).takeWhile (Q key)).map
          Prod.snd) := by
  obtain ⟨p, y, more, hpr, hy, hyb, hyk⟩ := side_anchors m sd t ok (some prior) (some key) (fun p h => by cases h; exact hp)
    (fun k h => by cases h; exact ⟨prior, rfl, hk⟩) key rfl
  cases hpr
  exact root_adr0352_i5_side_ca_rest _ (root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t) key _ y more hy hyb hyk

/-- In free placement, before a figure of the item `key`, the flows before
    it, their `inside` and their `outside` keyed by `itemOwners` have the
    lines they have keyed with the owner of each `FContinued`. -/
theorem root_adr0352_i5_side_before (prior done : Option Nat) (job key : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k)
    (hdone : ∀ k, done = some k → ∃ p, prior = some p ∧ m.keyOf p = some k) (hk : m.keyOf job = some key) :
    textOf (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job) =
        textOf (beforeOn (sideFlow m sd t) (m.firstOf t) prior done job) ∧
      sourceFigs ((beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job).map Prod.snd) =
        sourceFigs ((beforeOn (sideFlow m sd t) (m.firstOf t) prior done job).map Prod.snd) ∧
      textOf (inside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)) =
        textOf (inside key (beforeOn (sideFlow m sd t) (m.firstOf t) prior done job)) ∧
      textOf (outside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)) =
        textOf (outside key (beforeOn (sideFlow m sd t) (m.firstOf t) prior done job)) ∧
      sourceFigs ((inside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)).map Prod.snd) =
        sourceFigs ((inside key (beforeOn (sideFlow m sd t) (m.firstOf t) prior done job)).map Prod.snd) ∧
      sourceFigs ((outside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)).map Prod.snd) =
        sourceFigs ((outside key (beforeOn (sideFlow m sd t) (m.firstOf t) prior done job)).map Prod.snd) := by
  obtain ⟨w, more, hat, hwk, _⟩ := at_same m ok t (sideFlow m sd t) (root_adr0352_i5_side_sameW m sd t).1
    prior done job hj hp hd
  exact root_adr0352_i5_side_ca_before _ _ (root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t) prior done
    (side_anchors m sd t ok prior done (fun p h => (hp p h).1) hdone) job key w more hat (by rw [hwk, hk])

end

/-! #### `hlast` for the copy's units -/

/-- `hlast` holds of the units `unitEmit` gives, when `sd` moves only the
    `FContinued` of the wrapped figures: a wrapped figure gives its
    `FWrapped` and, after it, at most one `FContinued`. -/
theorem root_adr0352_i5_side_last {α : Type} (units : List UnitClass) (wrap : (Nat → Option α) → Nat → Wrap)
    (notes : (Nat → Option α) → Nat → List Note) (reach : (Nat → Option α) → Nat → Int)
    (other : (Nat → Option α) → Nat → Nat → Nat → List Flow) (sd : (Nat → Option α) → Nat → Nat)
    (hother : ∀ t i, units.get? i ≠ some .wrapped → sd t i = i) :
    ∀ t i n c, sd t i ≠ i → ∀ U f V g, unitEmit units wrap notes reach other t i n c = U ++ f :: V →
      isContinued f = true → g ∈ V → isContinued g = true := by
  intro t i n c hne U f V g h hf hg
  have hw : units.get? i = some .wrapped := by
    cases hu : units.get? i with
    | none => exact absurd (hother t i (by rw [hu]; intro h; cases h)) hne
    | some u =>
      cases u
      case wrapped => rfl
      all_goals exact absurd (hother t i (by rw [hu]; intro h; cases h)) hne
  unfold unitEmit at h
  rw [hw] at h
  cases c with
  | zero => cases U <;> cases h
  | succ c =>
    simp only [wrappedFlows] at h
    split at h
    · rcases U with _ | ⟨u, U⟩
      · simp only [List.nil_append, List.cons.injEq] at h
        rw [← h.1] at hf; cases hf
      · simp only [List.cons_append, List.cons.injEq] at h
        cases U <;> cases h.2
    · rcases U with _ | ⟨u, _ | ⟨u', U⟩⟩
      · simp only [List.nil_append, List.cons.injEq] at h
        rw [← h.1] at hf; cases hf
      · simp only [List.cons_append, List.nil_append, List.cons.injEq] at h
        rw [← h.2.2] at hg; cases hg
      · simp only [List.cons_append, List.cons.injEq] at h
        cases U <;> cases h.2.2

/-! ### The loop with golem-typeset's keys in free placement -/

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_values_inputs` for the loop whose decisions read any
    keys that agree with the copy's at the `FWrapped` flows, such as those
    `itemOwners` gives in free placement (`rekey (sideFlow m sd t)`): it
    places the same lines and figures. -/
theorem root_adr0352_i5_side_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (hsize : m.size = sizeC) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (callArgs : (Nat → Option Composed) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option Composed) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option Composed) → Option Nat → Option Nat → Nat → (Nat → Option Composed) → BaseArgs)
    (units : List UnitClass) (hc : m.Classified units)
    (wrap : (Nat → Option Composed) → Nat → Wrap) (notes : (Nat → Option Composed) → Nat → List Note)
    (reach : (Nat → Option Composed) → Nat → Int) (other : (Nat → Option Composed) → Nat → Nat → Nat → List Flow)
    (hemit : m.emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys m.shape free halt allowed paraStep controlStep m.current fresh)
    (M : (Nat → Option Composed) → List (Option Nat × Flow)) (hM : ∀ t, SameW (m.flow t) (M t))
    (cursor : St) (jobs : List Nat) (t' : Nat → Option Composed) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : idCount cursor = m.next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
        (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
        (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
          unitAt startBreak keepAfter spanOf args
          (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM m M retaining) (nextM m M) none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u' => runPlacedTN (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key :=
    fun a b c key hab hbc ha hc' => by
      rw [hkeys] at ha hc' ⊢; exact root_adr0352_i5_items_hcont raw hr a b c key hab hbc ha hc'
  have ok := root_adr0352_i5_units_ok m units hc wrap notes reach other hemit hother
  rw [root_adr0352_i5_side_jobsFrom m ok hcont retaining _ ?_ ?_ M hM m.shape cursor jobs hinc hjobs] at h
  rotate_left
  · rfl
  · intro β t trial at' r hr; exact engine_retain _ _ _ _ _ _ _ _ t trial at' r hr
  rw [← root_adr0352_i5_decide_jobsFrom m ok hcont retaining _ ?_ ?_ m.shape cursor jobs hinc hjobs] at h
  rotate_left
  · rfl
  · intro β t trial at' r hr; exact engine_retain _ _ _ _ _ _ _ _ t trial at' r hr
  exact root_adr0352_i5_values_inputs inner hi e m hsize retaining raw hkeys hr u slotIds defKey paths fuel owner
    after part callArgs unitAt startBreak keepAfter spanOf args units hc
    wrap notes reach other hemit hother free halt allowed paraStep controlStep fresh hfirst cursor jobs t' s
    hinc hjobs h0 h

end JobsRunsSide
