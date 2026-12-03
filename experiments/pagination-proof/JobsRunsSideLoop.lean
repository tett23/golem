/- Root ADR 0352: the loop of `causalFreeFlow` with the flows before a
   figure, the rest of a list item and the first id it reads computed on the
   keys golem-typeset gives the flows in free placement
   (`rekey (sideFlow ...)`).  golem-typeset's `jobs` are all the wrapped
   figures, so the loop's guard carries that every wrapped figure after the
   figure before is a figure left (`GW`); with it, the copy's keys and the
   keys of the owners of the `FContinued` flows give the same flows before
   a figure and the same lines left. -/
import JobsRunsSide

namespace JobsRunsSideLoop
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners JobsRunsDecide JobsRunsValues JobsRunsSide

/-! ### Flows tagged with their units

`emitFlows emit some` tags each flow with its unit.  The copy's flows and
`sideFlow` are this list with the tag read as a key: the copy reads the item
of the unit, `sideFlow` the item of the unit at the flow's position. -/

/-- Key a flow tagged with its unit `u` by `g u f`. -/
def tagKey (g : Nat → Flow → Option Nat) (e : Option Nat × Flow) : Option Nat × Flow :=
  (e.1.bind (fun u => g u e.2), e.2)

theorem tag_emit (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) :
    ∀ (cs : List Nat) (i n : Nat),
      (emitFlows emit some i n cs).map (tagKey (fun u _ => keyOf u)) = emitFlows emit keyOf i n cs
  | [], _, _ => rfl
  | c :: cs, i, n => by
    rw [emitFlows, emitFlows, List.map_append, List.map_map, tag_emit emit keyOf cs (i + 1) (n + c)]
    rfl

theorem tag_side (emit : Nat → Nat → Nat → List Flow) (keyOf : Nat → Option Nat) (sd : Nat → Nat) :
    ∀ (cs : List Nat) (i n : Nat),
      (emitFlows emit some i n cs).map (tagKey (fun u f => keyOf (posOf sd u f))) =
        (sideP emit keyOf sd i n cs).map Prod.snd
  | [], _, _ => rfl
  | c :: cs, i, n => by
    rw [emitFlows, sideP, List.map_append, List.map_append, List.map_map, List.map_map,
      tag_side emit keyOf sd cs (i + 1) (n + c)]
    rfl

/-! ### Lists read through a map that keeps the flows -/

theorem dropWhile_map {β γ : Type} (p : γ → Bool) (φ : β → γ) :
    ∀ l : List β, (l.map φ).dropWhile p = (l.dropWhile (fun e => p (φ e))).map φ
  | [] => rfl
  | e :: l => by
    simp only [List.map_cons, List.dropWhile]
    cases p (φ e)
    · rfl
    · exact dropWhile_map p φ l

theorem takeWhile_map {β γ : Type} (p : γ → Bool) (φ : β → γ) :
    ∀ l : List β, (l.map φ).takeWhile p = (l.takeWhile (fun e => p (φ e))).map φ
  | [] => rfl
  | e :: l => by
    simp only [List.map_cons, List.takeWhile]
    cases p (φ e)
    · rfl
    · rw [takeWhile_map p φ l]; rfl

section
variable (φ : Option Nat × Flow → Option Nat × Flow) (hφ : ∀ e, (φ e).2 = e.2)

theorem afterWrapped_map (x : Nat) (l : List (Option Nat × Flow)) :
    afterWrapped x (l.map φ) = (afterWrapped x l).map φ := by
  unfold afterWrapped
  rw [dropWhile_map]
  have hp : (fun e => (fun e : Option Nat × Flow => !isWrappedAt x e.2) (φ e)) =
      (fun e : Option Nat × Flow => !isWrappedAt x e.2) := by
    funext e; simp only [hφ]
  rw [hp]
  generalize l.dropWhile (fun e => !isWrappedAt x e.2) = D
  match D with
  | [] => rfl
  | [_] => rfl
  | _ :: e :: more =>
    simp only [List.map_cons, hφ]
    cases isContinued e.2 <;> rfl

theorem afterOn_map (first : Nat → Nat) (l : List (Option Nat × Flow)) (prior : Option Nat) :
    afterOn (l.map φ) first prior = (afterOn l first prior).map φ := by
  cases prior with
  | none => rfl
  | some p => exact afterWrapped_map φ hφ (first p) l

/-- The flows `remainingKeyed` leaves of `l` keyed by `φ`, before the keys. -/
def leftOf (l : List (Option Nat × Flow)) (first : Nat → Nat) (prior done : Option Nat) : List (Option Nat × Flow) :=
  match done with
  | none => afterOn l first prior
  | some k => (afterOn l first prior).dropWhile (fun e => Q k (φ e))

theorem remainingOn_map (first : Nat → Nat) (l : List (Option Nat × Flow)) (prior done : Option Nat) :
    remainingOn (l.map φ) first prior done = (leftOf φ l first prior done).map φ := by
  cases done with
  | none => exact afterOn_map φ hφ first l prior
  | some k =>
    show (afterOn (l.map φ) first prior).dropWhile (Q k) = _
    rw [afterOn_map φ hφ, dropWhile_map]; rfl

theorem textOf_map : ∀ l : List (Option Nat × Flow), textOf (l.map φ) = textOf l
  | [] => rfl
  | e :: l => by rw [List.map_cons, textOf_cons, textOf_cons, hφ, textOf_map l]

theorem map_snd_map : ∀ l : List (Option Nat × Flow), (l.map φ).map Prod.snd = l.map Prod.snd
  | [] => rfl
  | e :: l => by rw [List.map_cons, List.map_cons, List.map_cons, hφ, map_snd_map l]

end

theorem map_congr' {β γ : Type} (f g : β → γ) : ∀ l : List β, (∀ x, x ∈ l → f x = g x) → l.map f = l.map g
  | [], _ => rfl
  | x :: l, h => by
    rw [List.map_cons, List.map_cons, h x (List.mem_cons_self _ _),
      map_congr' f g l (fun y hy => h y (List.mem_cons_of_mem _ hy))]

theorem dropWhile_stop {β : Type} (p : β → Bool) (w : β) (V : List β) (hw : p w = false) :
    ∀ U : List β, (U ++ w :: V).dropWhile p = U.dropWhile p ++ w :: V
  | [] => by simp only [List.nil_append, List.dropWhile, hw]
  | u :: U => by
    simp only [List.cons_append, List.dropWhile]
    cases p u
    · rfl
    · exact dropWhile_stop p w V hw U

theorem dropWhile_congr {β : Type} (p q : β → Bool) :
    ∀ U : List β, (∀ x, x ∈ U → p x = q x) → U.dropWhile p = U.dropWhile q
  | [], _ => rfl
  | u :: U, h => by
    simp only [List.dropWhile, h u (List.mem_cons_self _ _)]
    cases q u
    · rfl
    · exact dropWhile_congr p q U (fun x hx => h x (List.mem_cons_of_mem _ hx))

/-- Two keys `φ₁` and `φ₂` that agree up to the wrapped figure `x`, which
    is outside the item `done`: the flows `remainingKeyed` leaves are the
    same before the keys, and so are the flows before the figure. -/
theorem left_same (φ₁ φ₂ : Option Nat × Flow → Option Nat × Flow) (first : Nat → Nat)
    (l : List (Option Nat × Flow)) (prior done : Option Nat) (x : Nat)
    (U V : List (Option Nat × Flow)) (w : Option Nat × Flow) (hR : afterOn l first prior = U ++ w :: V)
    (hU : ∀ e, e ∈ U → φ₁ e = φ₂ e ∧ isWrappedAt x e.2 = false) (hw : φ₁ w = φ₂ w)
    (hd : ∀ k, done = some k → (φ₁ w).1 ≠ some k) :
    ∃ U', leftOf φ₁ l first prior done = U' ++ w :: V ∧ leftOf φ₂ l first prior done = U' ++ w :: V ∧
      ∀ e, e ∈ U' → φ₁ e = φ₂ e ∧ isWrappedAt x e.2 = false := by
  cases done with
  | none => exact ⟨U, hR, hR, hU⟩
  | some k =>
    have hq : Q k (φ₁ w) = false := by
      unfold Q
      cases h : ((φ₁ w).1 == some k)
      · rfl
      · exact absurd ((beq_iff_eq _ _).mp h) (hd k rfl)
    have hq2 : Q k (φ₂ w) = false := by rw [← hw]; exact hq
    refine ⟨U.dropWhile (fun e => Q k (φ₁ e)), ?_, ?_, ?_⟩
    · show (afterOn l first prior).dropWhile _ = _
      rw [hR, dropWhile_stop _ w V hq]
    · show (afterOn l first prior).dropWhile _ = _
      rw [hR, dropWhile_stop _ w V hq2,
        dropWhile_congr (fun e => Q k (φ₁ e)) (fun e => Q k (φ₂ e)) U (fun e he => by show Q k (φ₁ e) = Q k (φ₂ e); rw [(hU e he).1])]
    · intro e he
      exact hU e (JobsRunsFlow.FlowModel.mem_of_mem_dropWhile _ U e he)

theorem before_of_left (φ : Option Nat × Flow → Option Nat × Flow) (hφ : ∀ e, (φ e).2 = e.2)
    (first : Nat → Nat) (l : List (Option Nat × Flow)) (prior done : Option Nat) (job : Nat)
    (U' V : List (Option Nat × Flow)) (w : Option Nat × Flow)
    (hL : leftOf φ l first prior done = U' ++ w :: V)
    (hU : ∀ e, e ∈ U' → isWrappedAt (first job) e.2 = false) (hwx : isWrappedAt (first job) w.2 = true) :
    beforeOn (l.map φ) first prior done job = U'.map φ := by
  unfold beforeOn
  rw [remainingOn_map φ hφ, hL, takeWhile_map,
    takeWhile_append_all _ _ _ (fun e he => by simp [hφ, hU e he])]
  simp [List.takeWhile, hφ, hwx]

/-! ### The guard: every wrapped figure is a figure of the loop

golem-typeset's `jobs` are the figures with an exclusion and no error, the
figures `numberFigure` gives an `FWrapped`.  So every wrapped figure after
the figure before is a figure left, and a finished item is the item of the
figure before (`Done`). -/

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α)

/-- The copy with each flow keyed by its unit. -/
def tagged : JobsRunsFlow.FlowModel α := { m with keyOf := some }

/-- The guard of the loop with golem-typeset's figures: `G`, every wrapped
    figure after `prior` is left, and the item `done` is that of `prior`. -/
def GW (prior done : Option Nat) (jobs : List Nat) : Prop :=
  m.G prior done jobs ∧ (∀ x, m.Wr x → (∀ p, prior = some p → p < x) → x ∈ jobs) ∧
    (∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key)

theorem gwnext (prior done : Option Nat) (job : Nat) (later : List Nat) (g : GW m prior done (job :: later)) :
    GW m (some job) none later := by
  obtain ⟨g1, hall, _⟩ := g
  refine ⟨m.gnext prior done job later g1, ?_, fun k hk => by cases hk⟩
  intro x hx hlt
  have hjx : job < x := hlt job rfl
  have hpx : ∀ p, prior = some p → p < x := fun p hp => Nat.lt_trans ((g1.2.2 job (List.mem_cons_self _ _)).2.1 p hp) hjx
  rcases List.mem_cons.mp (hall x hx hpx) with e | e
  · omega
  · exact e

theorem gwend (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (prior key : Nat) (later : List Nat) (hp : itemOf prior = some key)
    (hh : ∀ x, later.head? = some x → itemOf x ≠ some key) (g : GW m (some prior) none later) :
    GW m (some prior) (some key) later := by
  obtain ⟨g1, hall, _⟩ := g
  refine ⟨m.gend itemOf hkey hcont prior key later hp hh g1, hall, fun k hk => ?_⟩
  cases hk
  rcases hkey with h | h
  · rw [h prior] at hp; cases hp
  · exact ⟨prior, rfl, by rw [← h]; exact hp⟩

theorem tagged_ok (ok : m.Ok) : (tagged m).Ok := ⟨ok.takes, ok.plain, ok.head, ok.wrapped⟩

/-- The copy's flows are the tagged flows keyed by the item of the unit. -/
theorem flow_tagged (t : Nat → Option α) : m.flow t = ((tagged m).flow t).map (tagKey (fun u _ => m.keyOf u)) :=
  (tag_emit _ _ _ _ _).symm

/-- `sideFlow` is the tagged flows keyed by the item of the unit at the
    flow's position. -/
theorem side_tagged (sd : (Nat → Option α) → Nat → Nat) (t : Nat → Option α) :
    sideFlow m sd t = ((tagged m).flow t).map (tagKey (fun u f => m.keyOf (posOf (sd t) u f))) :=
  (tag_side _ _ _ _ _ _).symm

/-- The tagged flows after `prior` are the units' before the figure `job`,
    then the figure's `FWrapped` tagged `job`. -/
theorem tag_split (ok : m.Ok) (t : Nat → Option α) (prior : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) :
    ∃ U w V, afterOn ((tagged m).flow t) (m.firstOf t) prior = U ++ w :: V ∧ w.1 = some job ∧
      isWrappedAt (m.firstOf t job) w.2 = true ∧
      ∀ e, e ∈ U → isWrappedAt (m.firstOf t job) e.2 = false ∧
        ∃ u, e.1 = some u ∧ u < job ∧ ∀ p, prior = some p → p < u := by
  have okT := tagged_ok m ok
  have hsplit := (JobsRunsFlow.takeWhile_dropWhile (fun e : Option Nat × Flow => !isWrappedAt (m.firstOf t job) e.2)
    (afterOn ((tagged m).flow t) (m.firstOf t) prior)).symm
  have hU : ∀ e, e ∈ (afterOn ((tagged m).flow t) (m.firstOf t) prior).takeWhile
      (fun e => !isWrappedAt (m.firstOf t job) e.2) → isWrappedAt (m.firstOf t job) e.2 = false := by
    intro e he; simpa using mem_takeWhile_imp _ _ e he
  cases prior with
  | none =>
    have l := (tagged m).locate_flow okT t job hj
    obtain ⟨y, more, hy, hw, hk⟩ := (tagged m).wrapped_head okT t job hj ((tagged m).firstOf t job)
      (((tagged m).counts t).drop job) (JobsRunsFlow.FlowModel.drop_ne_nil _ _ ((tagged m).lt_counts job hj t))
      ((tagged m).counts_pos job hj t)
    have hd : (afterOn ((tagged m).flow t) (m.firstOf t) none).dropWhile
        (fun e => !isWrappedAt (m.firstOf t job) e.2) = y :: more := by
      rw [← hy]; exact l.2
    rw [hd] at hsplit
    refine ⟨_, y, more, hsplit, hk, hw, fun e he => ⟨hU e he, ?_⟩⟩
    have he' : e ∈ emitFlows ((tagged m).emit t) (tagged m).keyOf 0 (tagged m).next (((tagged m).counts t).take job) := by
      rw [← l.1]; exact he
    obtain ⟨u, _, hu, heu⟩ := emitFlows_keys _ some _ 0 m.next e he'
    have := JobsRunsFlow.FlowModel.length_take_le ((tagged m).counts t) job
    exact ⟨u, heu, by omega, fun p hp' => by cases hp'⟩
  | some p =>
    obtain ⟨hwp, hlt⟩ := hp p rfl
    have l := (tagged m).locate_after okT t p job hwp hj hlt
    obtain ⟨y, more, hy, hw, hk⟩ := (tagged m).wrapped_head okT t job hj ((tagged m).firstOf t job)
      ((((tagged m).counts t).drop (p + 1)).drop (job - (p + 1)))
      (JobsRunsFlow.FlowModel.drop_ne_nil _ _ (by have := (tagged m).lt_counts job hj t; rw [List.length_drop]; omega))
      (by rw [JobsRunsFlow.FlowModel.drop_drop_add, show p + 1 + (job - (p + 1)) = job by omega];
          exact (tagged m).counts_pos job hj t)
    have hd : (afterOn ((tagged m).flow t) (m.firstOf t) (some p)).dropWhile
        (fun e => !isWrappedAt (m.firstOf t job) e.2) = y :: more := by
      rw [← hy]; exact l.2
    rw [hd] at hsplit
    refine ⟨_, y, more, hsplit, hk, hw, fun e he => ⟨hU e he, ?_⟩⟩
    have he' : e ∈ emitFlows ((tagged m).emit t) (tagged m).keyOf (p + 1)
        ((tagged m).next + ownedRows (((tagged m).counts t).take (p + 1)))
        ((((tagged m).counts t).drop (p + 1)).take (job - (p + 1))) := by
      rw [← l.1]; exact he
    obtain ⟨u, hu1, hu, heu⟩ := emitFlows_keys _ some _ _ _ e he'
    have := JobsRunsFlow.FlowModel.length_take_le (((tagged m).counts t).drop (p + 1)) (job - (p + 1))
    exact ⟨u, heu, by omega, fun p' hp' => by cases hp'; omega⟩

/-- The model defect of `JobsRunsSide` fixed: under `GW`, `sideFlow` and the
    copy's flows give the same flows before the figure `job`, and the same
    lines left. -/
theorem root_adr0352_i5_sideloop_left (ok : m.Ok) (sd : (Nat → Option α) → Nat → Nat) (t : Nat → Option α)
    (hsdW : ∀ i, sd t i ≠ i → m.Wr i) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    beforeOn (sideFlow m sd t) (m.firstOf t) prior done job = beforeOn (m.flow t) (m.firstOf t) prior done job ∧
      textOf (remainingOn (sideFlow m sd t) (m.firstOf t) prior done) =
        textOf (remainingOn (m.flow t) (m.firstOf t) prior done) ∧
      sourceFigs ((remainingOn (sideFlow m sd t) (m.firstOf t) prior done).map Prod.snd) =
        sourceFigs ((remainingOn (m.flow t) (m.firstOf t) prior done).map Prod.snd) := by
  obtain ⟨⟨hinc, hwp, hjs⟩, hall, _⟩ := g
  obtain ⟨hj, hlt, hd⟩ := hjs job (List.mem_cons_self _ _)
  obtain ⟨U, w, V, hR, hwk, hwx, hU⟩ := tag_split m ok t prior job hj (fun p hp => ⟨hwp p hp, hlt p hp⟩)
  have hφs : ∀ e, (tagKey (fun u f => m.keyOf (posOf (sd t) u f)) e).2 = e.2 := fun _ => rfl
  have hφc : ∀ e, (tagKey (fun u _ => m.keyOf u) e).2 = e.2 := fun _ => rfl
  have hsame : ∀ e, e ∈ U → tagKey (fun u _ => m.keyOf u) e = tagKey (fun u f => m.keyOf (posOf (sd t) u f)) e ∧
      isWrappedAt (m.firstOf t job) e.2 = false := by
    intro e he
    obtain ⟨hx, u, heu, hu, hpu⟩ := hU e he
    refine ⟨?_, hx⟩
    rcases e with ⟨k, f⟩
    simp only at heu
    subst heu
    show (m.keyOf u, f) = (m.keyOf (posOf (sd t) u f), f)
    by_cases hs : sd t u = u
    · unfold posOf; cases isContinued f <;> simp [hs]
    · rcases List.mem_cons.mp (hall u (hsdW u hs) hpu) with e | e
      · omega
      · have := hinc.1 u e; omega
  have hw : tagKey (fun u _ => m.keyOf u) w = tagKey (fun u f => m.keyOf (posOf (sd t) u f)) w := by
    rcases w with ⟨k, f⟩
    simp only at hwk
    subst hwk
    show (m.keyOf job, f) = (m.keyOf (posOf (sd t) job f), f)
    rw [posOf_not _ _ _ (isW_not_continued _ (isW_at _ _ hwx))]
  have hdw : ∀ k, done = some k → (tagKey (fun u _ => m.keyOf u) w).1 ≠ some k := by
    intro k hk
    rcases w with ⟨k', f⟩
    simp only at hwk
    subst hwk
    exact hd k hk
  obtain ⟨U', h1, h2, hU'⟩ := left_same _ _ (m.firstOf t) ((tagged m).flow t) prior done (m.firstOf t job) U V w hR
    hsame hw hdw
  rw [side_tagged m sd t, flow_tagged m t]
  refine ⟨?_, ?_, ?_⟩
  · rw [before_of_left (tagKey (fun u f => m.keyOf (posOf (sd t) u f))) hφs _ _ prior done job U' V w h2
        (fun e he => (hU' e he).2) hwx,
      before_of_left (tagKey (fun u _ => m.keyOf u)) hφc _ _ prior done job U' V w h1 (fun e he => (hU' e he).2) hwx]
    exact map_congr' _ _ U' (fun e he => (hU' e he).1.symm)
  · rw [remainingOn_map (tagKey (fun u f => m.keyOf (posOf (sd t) u f))) hφs,
      remainingOn_map (tagKey (fun u _ => m.keyOf u)) hφc, textOf_map _ hφs, textOf_map _ hφc, h1, h2]
  · rw [remainingOn_map (tagKey (fun u f => m.keyOf (posOf (sd t) u f))) hφs,
      remainingOn_map (tagKey (fun u _ => m.keyOf u)) hφc, map_snd_map _ hφs, map_snd_map _ hφc, h1, h2]

end

/-! ### The pieces of the loop on keyed flows

`causalFreeFlow` computes the first id it reads (`nextFirst`), the flows a
run places before its figure (`pre`), those placed before a list item
(`before`) and the rest of an item (`rest`) on the keyed flows
`remainingKeyed`.  These are those functions on any keyed flows `M`. -/

/-- The first id after the flows `remainingKeyed` leaves of `M`. -/
def nextK (M : List (Option Nat × Flow)) (n : Nat) (first : Nat → Nat) (prior done : Option Nat) : Nat :=
  n + placedCount (M.map Prod.snd) - placedCount ((remainingOn M first prior done).map Prod.snd)

/-- The flows a run places before its figure. -/
def preK (itemOf : Nat → Option Nat) (retain : List Flow → List Flow) (M : List (Option Nat × Flow))
    (first : Nat → Nat) (prior done : Option Nat) (job : Nat) : List Flow :=
  match itemOf job with
  | some key => (inside key (beforeOn M first prior done job)).map Prod.snd
  | none => retain ((beforeOn M first prior done job).map Prod.snd)

/-- The flows placed before a list item, retained. -/
def beforeK (itemOf : Nat → Option Nat) (retain : List Flow → List Flow) (M : List (Option Nat × Flow))
    (first : Nat → Nat) (prior done : Option Nat) (job : Nat) : List Flow :=
  match itemOf job with
  | some key => retain ((outside key (beforeOn M first prior done job)).map Prod.snd)
  | none => []

/-- The rest of the item `key` after the figure `prior`. -/
def restK (M : List (Option Nat × Flow)) (first : Nat → Nat) (key prior : Nat) : List Flow :=
  ((remainingOn M first (some prior) none).takeWhile (Q key)).map Prod.snd

/-- Keyed flows with the same flows have the same flows without the keys. -/
theorem sameW_map : ∀ (l l' : List (Option Nat × Flow)), SameW l l' → l.map Prod.snd = l'.map Prod.snd
  | [], [], _ => rfl
  | e :: l, e' :: l', ⟨h2, _, h⟩ => by rw [List.map_cons, List.map_cons, h2, sameW_map l l' h]
  | [], _ :: _, h => h.elim
  | _ :: _, [], h => h.elim

/-- Keyed flows with the same lines and figures place as many ids. -/
theorem placedCount_eq (S S' : List (Option Nat × Flow)) (h1 : textOf S = textOf S')
    (h2 : sourceFigs (S.map Prod.snd) = sourceFigs (S'.map Prod.snd)) :
    placedCount (S.map Prod.snd) = placedCount (S'.map Prod.snd) := by
  simp only [placedCount]
  rw [show sourceText (S.map Prod.snd) = sourceText (S'.map Prod.snd) from h1, h2]

/-- `hrest` on any keyed flows. -/
theorem rest_next (M : List (Option Nat × Flow)) (n : Nat) (first : Nat → Nat) (key prior : Nat) :
    nextK M n first (some prior) (some key) =
      nextK M n first (some prior) none + placedCount (restK M first key prior) := by
  obtain ⟨P, hP⟩ := remainingOn_suffix M first (some prior) none
  have hs := JobsRunsFlow.takeWhile_dropWhile (Q key) (afterOn M first (some prior))
  have hn : remainingOn M first (some prior) none = afterOn M first (some prior) := rfl
  have hk : remainingOn M first (some prior) (some key) = (afterOn M first (some prior)).dropWhile (Q key) := rfl
  have hr : restK M first key prior = ((afterOn M first (some prior)).takeWhile (Q key)).map Prod.snd := rfl
  simp only [nextK]
  rw [hk, hn, hr]
  rw [hn] at hP
  have hF : placedCount (M.map Prod.snd) =
      placedCount (P.map Prod.snd) + placedCount ((afterOn M first (some prior)).map Prod.snd) := by
    conv => lhs; rw [hP]
    rw [List.map_append, JobsRunsFlow.FlowModel.placedCount_append]
  have hA : placedCount ((afterOn M first (some prior)).map Prod.snd) =
      placedCount (((afterOn M first (some prior)).takeWhile (Q key)).map Prod.snd) +
      placedCount (((afterOn M first (some prior)).dropWhile (Q key)).map Prod.snd) := by
    conv => lhs; rw [← hs]
    rw [List.map_append, JobsRunsFlow.FlowModel.placedCount_append]
  omega

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α)

theorem beforeJob_on (t : Nat → Option α) (prior done : Option Nat) (job : Nat) :
    m.beforeJob t prior done job = beforeOn (m.flow t) (m.firstOf t) prior done job := by
  unfold JobsRunsFlow.FlowModel.beforeJob beforeOn; rw [remaining_on]

/-- With `done` none, the first id the loop reads is the copy's on any keys
    that agree with the copy's at the `FWrapped` flows. -/
theorem next_none (ok : m.Ok) (t : Nat → Option α) (M : List (Option Nat × Flow)) (hM : SameW (m.flow t) M)
    (prior : Option Nat) : nextK M m.next (m.firstOf t) prior none = m.nextFirst t prior none := by
  obtain ⟨P, hP⟩ := m.remaining_suffix t prior none
  have e1 : M.map Prod.snd = (m.flow t).map Prod.snd := (sameW_map _ _ hM).symm
  have e2 : (remainingOn M (m.firstOf t) prior none).map Prod.snd = (m.remaining t prior none).map Prod.snd := by
    rw [remaining_on]; exact (sameW_map _ _ (sameW_afterOn _ _ (m.firstOf t) prior hM)).symm
  rw [m.nextFirst_placed ok t prior none P hP]
  simp only [nextK]
  rw [e1, e2, hP, List.map_append, JobsRunsFlow.FlowModel.placedCount_append]
  omega

variable (ok : m.Ok)
  (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
  (sd : (Nat → Option α) → Nat → Nat) (hsd : ∀ t u, u ≤ sd t u)
  (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
  (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
    isContinued g = true)
  (hsdW : ∀ t i, sd t i ≠ i → m.Wr i)

/-- The first id the loop reads on golem-typeset's keys is the copy's. -/
theorem next_side (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    nextK (rekey (sideFlow m sd t)) m.next (m.firstOf t) prior done = m.nextFirst t prior done := by
  have hs := (root_adr0352_i5_side_sameW m sd t).2
  have hr := root_adr0352_i5_side_remaining m hcont sd hsd hgap hlast t ok prior done g.1.2.1 g.2.2
  have hl := (root_adr0352_i5_sideloop_left m ok sd t (hsdW t) prior done job later g).2
  obtain ⟨P, hP⟩ := m.remaining_suffix t prior done
  rw [m.nextFirst_placed ok t prior done P hP]
  simp only [nextK]
  rw [← sameW_map _ _ hs, placedCount_eq _ _ hr.1 hr.2, placedCount_eq _ _ hl.1 hl.2, ← remaining_on, hP,
    List.map_append, JobsRunsFlow.FlowModel.placedCount_append]
  omega

theorem facts_of (prior done : Option Nat) (job : Nat) (later : List Nat) (g : GW m prior done (job :: later)) :
    m.Wr job ∧ (∀ p, prior = some p → m.Wr p ∧ p < job) ∧ (∀ k, done = some k → m.keyOf job ≠ some k) :=
  let hj := g.1.2.2 job (List.mem_cons_self _ _)
  ⟨hj.1, fun p hp => ⟨g.1.2.1 p hp, hj.2.1 p hp⟩, hj.2.2⟩

/-- The flows before the figure on golem-typeset's keys have the copy's
    lines and figures. -/
theorem before_content (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    textOf (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job) =
        textOf (beforeOn (m.flow t) (m.firstOf t) prior done job) ∧
      sourceFigs ((beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job).map Prod.snd) =
        sourceFigs ((beforeOn (m.flow t) (m.firstOf t) prior done job).map Prod.snd) := by
  have hrel := rel_before (m.firstOf t job) _ _ (rel_remaining_of _ (m.firstOf t)
    (root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t) prior done (side_anchors m sd t ok prior done g.1.2.1 g.2.2))
  rw [← (root_adr0352_i5_sideloop_left m ok sd t (hsdW t) prior done job later g).1]
  exact content_of_core _ _ (rel_core _ _ hrel).symm

theorem placedCount_retain (retain : List Flow → List Flow) (hret : ∀ fs, sourceText (retain fs) = sourceText fs)
    (hretF : ∀ fs, sourceFigs (retain fs) = sourceFigs fs) (fs : List Flow) :
    placedCount (retain fs) = placedCount fs := by
  simp only [placedCount, hret, hretF]

/-- `pre` on golem-typeset's keys places as many ids as the copy's. -/
theorem pre_count (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    placedCount (preK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t) prior done job) =
      placedCount (m.pre itemOf retain t prior done job) := by
  obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
  unfold preK JobsRunsFlow.FlowModel.pre
  rw [beforeJob_on]
  cases hk : itemOf job with
  | none =>
    have hb := before_content m ok hcont sd hsd hgap hlast hsdW t prior done job later g
    rw [placedCount_retain _ (hret t) (hretF t), placedCount_retain _ (hret t) (hretF t)]
    exact placedCount_eq _ _ hb.1 hb.2
  | some key =>
    have hkk : m.keyOf job = some key := by
      rcases hkey with h | h
      · rw [h job] at hk; cases hk
      · rw [← h]; exact hk
    have sb := root_adr0352_i5_side_before m hcont sd hsd hgap hlast t ok prior done job key hj hp hd g.2.2 hkk
    show placedCount ((inside key _).map Prod.snd) = placedCount ((inside key _).map Prod.snd)
    rw [placedCount_eq _ _ sb.2.2.1 sb.2.2.2.2.1, (root_adr0352_i5_sideloop_left m ok sd t (hsdW t) prior done job later g).1]

/-- `before` on golem-typeset's keys places as many ids as the copy's. -/
theorem outside_count (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    placedCount (beforeK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t) prior done job) =
      placedCount (m.before itemOf retain t prior done job) := by
  obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
  unfold beforeK JobsRunsFlow.FlowModel.before
  rw [beforeJob_on]
  cases hk : itemOf job with
  | none => rfl
  | some key =>
    have hkk : m.keyOf job = some key := by
      rcases hkey with h | h
      · rw [h job] at hk; cases hk
      · rw [← h]; exact hk
    have sb := root_adr0352_i5_side_before m hcont sd hsd hgap hlast t ok prior done job key hj hp hd g.2.2 hkk
    rw [placedCount_retain _ (hret t) (hretF t), placedCount_retain _ (hret t) (hretF t)]
    rw [placedCount_eq _ _ sb.2.2.2.1 sb.2.2.2.2.2, (root_adr0352_i5_sideloop_left m ok sd t (hsdW t) prior done job later g).1]

end

/-! ### The loop on golem-typeset's keys -/

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_keys` with the flows before a figure,
    those before a list item, the rest of an item and the first id the loop
    reads computed on the keys golem-typeset gives the flows in free
    placement (`rekey (sideFlow m sd t)`), and every wrapped figure a figure
    of the loop (`hall`). -/
theorem root_adr0352_i5_sideloop_keys {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (mok : m.Ok)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (sd : (Nat → Option α) → Nat → Nat) (hsd : ∀ t u, u ≤ sd t u)
    (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
    (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
      isContinued g = true)
    (hsdW : ∀ t i, sd t i ≠ i → m.Wr i)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (call : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (htable : ∀ t prior done job, (base t prior done job).table = t)
    (hident : ∀ t prior done job, (base t prior done job).ident = (m.withShape t).firstOf t job)
    (hpre : ∀ t prior done job, (base t prior done job).pre =
      preK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)
    (hfig : ∀ j, m.Wr j → m.current j = some .figure)
    (callHold : ∀ t prior done job region origin t₁ index later s,
      Step s ((call t prior done job region origin t₁ index later).hold s) [] [])
    (callSize : ∀ t prior done job region origin t₁ index later,
      (call t prior done job region origin t₁ index later).Sized m.size)
    (verses : ∀ t prior done job, ((m.withShape t).run job (call t prior done job)).Ok → ∀ region origin t₁ index later c t' s,
      ((m.withShape t).run job (call t prior done job)).InvAfter t₁ (idCount c) (index :: later) →
      (base t prior done job).verses region origin t₁ index later c = .ok (t', s) →
      CountsN c s ∧ ((m.withShape t).run job (call t prior done job)).InvAfter t' (idCount s) (verseSpan ((base t prior done job).beside region origin t₁) index later).2)
    (vkeys : ∀ t prior done job region origin t₁ index later c t' s,
      (base t prior done job).verses region origin t₁ index later c = .ok (t', s) → SameKeys t' t₁)
    (controls : ∀ t prior done job t₁ p index,
      sourceText ((base t prior done job).controls t₁ p index) = [] ∧
        sourceFigs ((base t prior done job).controls t₁ p index) = [])
    (typed : ∀ k, (m.shape k).isSome = true → m.current k = some .paragraph)
    (hpos : ∀ t prior done job, (base t prior done job).positions =
      besideGo (fun k => ((base t prior done job).table k).isSome) (controlAt m.current) (job + 1) (m.count - (job + 1)))
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hshape : SameKeys t m.shape)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (hall : ∀ x, m.Wr x → x ∈ jobs)
    (h0 : idCount cursor = m.next)
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => beforeK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t))
      (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) job c)
      part) none none t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => beforeK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c u => runPlacedTN (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (fun t => beforeK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have keyed : ∀ key j, itemOf j = some key → (∀ i, itemOf i = some key → m.keyOf i = some key) := by
    intro key j hj i hi
    rcases hkey with hk | hk
    · rw [hk j] at hj; cases hj
    · rw [← hk]; exact hi
  have g0 : GW m none none jobs := by
    refine ⟨⟨hinc, ?_, ?_⟩, fun x hx _ => hall x hx, fun k hk => by cases hk⟩
    · intro p hp; cases hp
    · intro j hj
      refine ⟨hjobs j hj, ?_, ?_⟩
      · intro p hp; cases hp
      · intro k hk; cases hk
  have hside : ∀ t, SameW (m.flow t) (rekey (sideFlow m sd t)) := fun t => (root_adr0352_i5_side_sameW m sd t).2
  exact root_adr0352_i5_engine_jobsFromT_keysG inner hi e itemOf
    (fun t => beforeK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t))
    (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after part
    (fun t prior done job => (m.withShape t).run job (call t prior done job)) base (fun t => SameKeys t m.shape)
    (fun t prior done job t₁ _ h₁ => by dsimp only; rw [htable] at h₁; exact h₁.trans ‹SameKeys t m.shape›)
    verses vkeys controls
    (fun t prior done job k kt hk => by dsimp only; rw [htable] at hk; exact typed k ((kt k).symm.trans hk))
    hpos
    (fun t prior done job kt => by dsimp only; rw [hident, htable, m.withShape_firstOf t kt, m.withShape_run t kt, ownerFirst_run])
    (fun t => nextK (rekey (sideFlow m sd t)) m.next (m.firstOf t)) (GW m)
    (fun t prior done job later kt g => by
      dsimp only
      rw [m.withShape_run t kt]
      exact m.run_ok job _ (hfig job (facts_of m prior done job later g).1) (callHold t prior done job) (callSize t prior done job))
    (gwnext m) (gwend m itemOf hkey hcont)
    (fun t prior done job later kt g hk => by
      dsimp only
      obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
      rw [hident, hpre, m.withShape_firstOf t kt, pre_count m mok hcont sd hsd hgap hlast hsdW itemOf hkey retain hret hretF t prior done job later g,
        next_side m mok hcont sd hsd hgap hlast hsdW t prior done job later g]
      exact m.root_adr0352_i5_flow_start mok itemOf retain hret hretF t prior done job hj hp hd hk)
    (fun t prior next more key kt g hip hin => by
      dsimp only
      obtain ⟨hj, hp, _⟩ := facts_of m (some prior) none next more g
      obtain ⟨hwp, hlt⟩ := hp prior rfl
      rw [hident, hpre, m.withShape_firstOf t kt, pre_count m mok hcont sd hsd hgap hlast hsdW itemOf hkey retain hret hretF t (some prior) none next more g,
        next_none m mok t _ (hside t)]
      exact m.root_adr0352_i5_flow_item mok itemOf retain key (keyed key prior hip) hcont t prior next hwp hj hlt hip hin)
    (fun t prior done job later key kt g hk => by
      dsimp only
      obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
      rw [hident, hpre, m.withShape_firstOf t kt, pre_count m mok hcont sd hsd hgap hlast hsdW itemOf hkey retain hret hretF t prior done job later g,
        outside_count m mok hcont sd hsd hgap hlast hsdW itemOf hkey retain hret hretF t prior done job later g,
        next_side m mok hcont sd hsd hgap hlast hsdW t prior done job later g]
      exact m.root_adr0352_i5_flow_outside mok itemOf retain hret hretF t prior done job key hj hp hd hk)
    (fun t key prior _ _ _ _ => rest_next _ _ _ key prior)
    (fun t prior done job later t₁ kt _ g => by
      dsimp only
      rw [next_none m mok t₁ _ (hside t₁), m.withShape_run t kt]
      exact m.root_adr0352_i5_flow_after mok t₁ job (facts_of m prior done job later g).1 (call t prior done job))
    none none t cursor jobs t' s hshape g0
    (by dsimp only; rw [next_none m mok t _ (hside t), m.root_adr0352_i5_flow_h0, h0]) h

/-- `engineBase` with the flows a run places before its figure computed on
    golem-typeset's keys. -/
def engineBaseK {α : Type} (m : JobsRunsFlow.FlowModel α) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) (sd : (Nat → Option α) → Nat → Nat)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (verses : (Nat → Option α) → Option Nat → Option Nat → Nat → Region → Int → (Nat → Option α) → Nat →
      List Nat → St → Except Failure ((Nat → Option α) × St))
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : RunAtT (Nat → Option α) :=
  { engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses t prior done job with
    pre := preK itemOf (retain t) (rekey (sideFlow m sd t)) (m.firstOf t) prior done job }

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_side_values_inputs` with the whole loop on the keys
    golem-typeset gives the flows in free placement: its decisions, the
    flows before a figure (with the bare flows `inside` takes on those
    keys), those before a list item, the rest of an item and the first id
    it reads.  Every wrapped figure is a figure of the loop (`hall`); the
    paragraphs beside a figure are those of a wrapped figure (`hsdW`). -/
theorem root_adr0352_i5_sideloop_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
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
    (sd : (Nat → Option Composed) → Nat → Nat) (hsd : ∀ t u, u ≤ sd t u)
    (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = []) (hsdW : ∀ t i, sd t i ≠ i → m.Wr i)
    (cursor : St) (jobs : List Nat) (t' : Nat → Option Composed) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (hall : ∀ x, m.Wr x → x ∈ jobs)
    (h0 : idCount cursor = m.next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
        (rekey (sideFlow m sd t)) (m.firstOf t))
      (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
        (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
          unitAt startBreak keepAfter spanOf args
          (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM m (fun t => rekey (sideFlow m sd t)) retaining) (nextM m (fun t => rekey (sideFlow m sd t)))
      none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT
        (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c u' => runPlacedTN (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses m bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s := by
  have hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key :=
    fun a b c key hab hbc ha hc' => by
      rw [hkeys] at ha hc' ⊢; exact root_adr0352_i5_items_hcont raw hr a b c key hab hbc ha hc'
  have ok := root_adr0352_i5_units_ok m units hc wrap notes reach other hemit hother
  have hcomb : CombineSize m.size bodyCombine := by
    rw [hsize]; exact root_adr0352_i5_values_combine_size
  have hsdU : ∀ t i, units.get? i ≠ some .wrapped → sd t i = i := by
    intro t i hu
    cases Nat.decEq (sd t i) i with
    | isTrue e => exact e
    | isFalse ne => exact absurd (wr_wrapped m units hc i (hsdW t i ne)) hu
  have hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
      isContinued g = true := by
    rw [hemit]; exact root_adr0352_i5_side_last units wrap notes reach other sd hsdU
  rw [root_adr0352_i5_side_jobsFrom m ok hcont retaining _ ?_ ?_ (fun t => rekey (sideFlow m sd t))
    (fun t => (root_adr0352_i5_side_sameW m sd t).2) m.shape cursor jobs hinc hjobs] at h
  rotate_left
  · rfl
  · intro β t trial at' r hr; exact engine_retain _ _ _ _ _ _ _ _ t trial at' r hr
  exact root_adr0352_i5_sideloop_keys inner hi e m ok (itemOfC retaining m.keyOf)
    (root_adr0352_i5_inputs_hkey retaining m.keyOf) hcont sd hsd hgap hlast hsdW
    (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
    (root_adr0352_i5_inputs_hret retaining u slotIds defKey paths fuel (ownersC paths owner)
      (fun t fs => root_adr0352_i5_inputs_owners_length (fun x => (paths x).head?) (owner t) fs))
    (root_adr0352_i5_inputs_hretF retaining u slotIds defKey paths fuel (ownersC paths owner)
      (fun t fs => root_adr0352_i5_inputs_owners_length (fun x => (paths x).head?) (owner t) fs))
    after part
    (fun t prior done job region origin t₁ index later =>
      (callArgs t prior done job region origin t₁ index later).call bodyCombine)
    (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
      unitAt startBreak keepAfter spanOf args (baseVerses m bodyCombine callArgs keepAfter spanOf args e))
    (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) (root_adr0352_i5_units_hfig m units hc)
    (fun _ _ _ _ _ _ _ _ _ s => root_adr0352_i5_call_hold bodyCombine _ s)
    (fun _ _ _ _ _ _ _ _ _ => root_adr0352_i5_call_size m.size bodyCombine hcomb _)
    (fun t prior done job rok region origin t₁ index later c t' s hi h =>
      root_adr0352_i5_engine_verses _ ((m.withShape t).run job (fun region origin t₁ index later =>
          (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call bodyCombine)) rok
        { figure := rok.figure, earlier := rok.earlier,
          hold := fun _ _ _ _ _ s => root_adr0352_i5_call_hold bodyCombine _ s,
          size := fun _ _ _ _ _ => root_adr0352_i5_call_size m.size bodyCombine hcomb _ }
        rfl e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
          (fun t₁ => (args t prior done job t₁).follows region origin)
          (fun _ _ _ _ s => step_waitForPrior _ _ s) t₁ index later c t' s hi h)
    (fun t prior done job region origin t₁ index later c t' s h =>
      root_adr0352_i5_engine_verses_keys _ ((m.withShape t).run job (fun region origin t₁ index later =>
          (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call bodyCombine))
          e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
          (fun t₁ => (args t prior done job t₁).follows region origin)
          t₁ index later c t' s h)
    (fun _ _ _ _ _ p index => root_adr0352_i5_base_controls unitAt startBreak p index)
    (root_adr0352_i5_first_typed m.shape free halt allowed paraStep controlStep m.current fresh hfirst)
    (fun _ _ _ _ => rfl) m.shape cursor jobs t' s (root_adr0352_i5_first_shape m.shape) hinc hjobs hall h0 h

end JobsRunsSideLoop
