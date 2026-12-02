/- Root ADR 0352: the figures of the loop of `causalFreeFlow`.
   First, golem-typeset's `jobs` are the figures `numberFigure` gives an
   `FWrapped`, so every wrapped figure of the copy is a figure of the loop
   (`hall`).  Second, the flows `itemJobs` passes to the run of a later
   figure of a list item: golem-typeset passes all the flows `break` leaves
   between the figure before and the figure (`map flowOf before`), while
   the copy's loop passes the flows of the item at the end of them
   (`inside`, as for the first figure of an item).  The flows between two
   figures of one item are all of the item, both in the copy and on the
   keys golem-typeset gives the flows in free placement
   (`rekey (sideFlow ...)`), so the two are the same list. -/
import JobsRunsSideLoop

namespace JobsRunsItemJobs
open PhysicalPagination CausalFirstIds JobsRunsFlow JobsRunsOwners JobsRunsInputs JobsRunsSide JobsRunsSideLoop

/-- golem-typeset's flows before a later figure `next` of an item after the
    figure `prior`: all that `break` leaves (Flow.hs, `itemJobs`). -/
def itemPre (M : List (Option Nat × Flow)) (first : Nat → Nat) (prior next : Nat) : List Flow :=
  (beforeOn M first (some prior) none next).map Prod.snd

theorem split_of_mem {β : Type} {x : β} : ∀ {l : List β}, x ∈ l → ∃ s r, l = s ++ x :: r
  | [], h => by cases h
  | y :: l, h => by
    rcases List.mem_cons.mp h with e | e
    · exact ⟨[], l, by rw [e]; rfl⟩
    · obtain ⟨s, r, hl⟩ := split_of_mem e
      exact ⟨y :: s, r, by rw [hl]; rfl⟩

theorem mem_map' {β γ : Type} {f : β → γ} {b : γ} : ∀ {l : List β}, b ∈ l.map f → ∃ a, a ∈ l ∧ f a = b
  | [], h => by cases h
  | a :: l, h => by
    rcases List.mem_cons.mp h with e | e
    · exact ⟨a, List.mem_cons_self _ _, e.symm⟩
    · obtain ⟨x, hx, hf⟩ := mem_map' e
      exact ⟨x, List.mem_cons_of_mem _ hx, hf⟩

theorem dropWhile_all {β : Type} (p : β → Bool) : ∀ l : List β, (∀ x, x ∈ l → p x = true) → l.dropWhile p = []
  | [], _ => rfl
  | x :: l, h => by
    simp only [List.dropWhile, h x (List.mem_cons_self _ _)]
    exact dropWhile_all p l (fun y hy => h y (List.mem_cons_of_mem _ hy))

/-- A flow with slot ids of the second list has a flow of the first with
    its key. -/
theorem agree_mem : ∀ (l l' : List (Option Nat × Flow)), Agree l l' → ∀ e', e' ∈ l' → bare e'.2 = false →
    ∃ e, e ∈ l ∧ e.1 = e'.1
  | [], [], _, _, he', _ => by cases he'
  | e :: l, x :: l', ⟨h2, h1, h⟩, e', he', hb => by
    rcases List.mem_cons.mp he' with r | r
    · rw [r] at hb ⊢
      exact ⟨e, List.mem_cons_self _ _, h1 (by rw [h2]; exact hb)⟩
    · obtain ⟨y, hy, hk⟩ := agree_mem l l' h e' r hb
      exact ⟨y, List.mem_cons_of_mem _ hy, hk⟩
  | [], _ :: _, h, _, _, _ => h.elim
  | _ :: _, [], h, _, _, _ => h.elim

/-! ### golem-typeset's `jobs`

`figures` maps each figure unit to its placed figure and its errors
(`cuFigures` is the same map); `jobs` keeps those with an exclusion and no
errors, in the order of `Map.toList`.  `numberUnit` numbers a figure unit by
`numberFigure` on its entry of `figures`, and `numberFigure` gives an
`FWrapped` only past its first guard, which needs errors, to `Just ex | null
ferrs`.  `Fig` is what these read of an entry. -/

/-- An entry `(i, (pf, ferrs, _, _))` of `figures`. -/
structure Fig where
  /-- The unit `i`. -/
  index : Nat
  /-- `isJust (pfExclusion pf)`. -/
  exclusion : Bool
  /-- `ferrs`, each read as whether its code is `G07135`. -/
  errors : List Bool
  /-- `isNothing (pfTurn pf) && pfImageLines pf + pfCaptionSpan pf == 0`. -/
  noRows : Bool

/-- `keepsOffPages`: some error has the code `G07135`. -/
def keepsOffPages (errs : List Bool) : Bool := errs.any id

/-- `numberFigure` gives the figure an `FWrapped`. -/
def wrappedBy (f : Fig) : Bool :=
  if keepsOffPages f.errors || (!f.errors.isEmpty && f.noRows) then false
  else f.exclusion && f.errors.isEmpty

/-- `map fst jobs`: the units of the entries with no errors and an
    exclusion. -/
def jobsOf (figures : List Fig) : List Nat :=
  (figures.filter (fun f => f.errors.isEmpty && f.exclusion)).map Fig.index

theorem mem_jobsOf (figures : List Fig) (f : Fig) (hf : f ∈ figures) (hw : wrappedBy f = true) :
    f.index ∈ jobsOf figures := by
  have hk : (f.errors.isEmpty && f.exclusion) = true := by
    unfold wrappedBy at hw
    cases hx : f.exclusion <;> cases he : f.errors.isEmpty <;> simp_all
  exact List.mem_map_of_mem _ (List.mem_filter.mpr ⟨hf, hk⟩)

theorem ascending_jobs : ∀ figures : List Fig, JobsRunsFlow.FlowModel.Ascending (figures.map Fig.index) → JobsRunsFlow.FlowModel.Ascending (jobsOf figures)
  | [], _ => trivial
  | f :: fs, ⟨hf, hs⟩ => by
    have ih := ascending_jobs fs hs
    unfold jobsOf at ih ⊢
    simp only [List.filter]
    cases (f.errors.isEmpty && f.exclusion)
    · exact ih
    · refine ⟨fun b hb => ?_, ih⟩
      obtain ⟨g, hg, hgb⟩ := mem_map' hb
      rw [← hgb]
      exact hf g.index (List.mem_map_of_mem _ (List.mem_filter.mp hg).1)

/-- `hall` and `hinc`: when the units the copy classes as wrapped figures
    are those `numberFigure` gives an `FWrapped` on their entries of
    `figures`, every wrapped figure of the copy is in `jobs`, and `jobs` is
    in increasing order as `Map.toList` gives the entries. -/
theorem root_adr0352_i5_jobs_hall {α : Type} (m : JobsRunsFlow.FlowModel α) (units : List JobsRunsUnits.UnitClass)
    (hc : m.Classified units) (figures : List Fig)
    (hunits : ∀ i, units.get? i = some .wrapped → ∃ f, f ∈ figures ∧ f.index = i ∧ wrappedBy f = true)
    (hsorted : JobsRunsFlow.FlowModel.Ascending (figures.map Fig.index)) :
    (∀ x, m.Wr x → x ∈ jobsOf figures) ∧ JobsRunsFlow.FlowModel.Ascending (jobsOf figures) := by
  refine ⟨fun x hx => ?_, ascending_jobs figures hsorted⟩
  obtain ⟨f, hf, hi, hw⟩ := hunits x (JobsRunsEmit.wr_wrapped m units hc x hx)
  rw [← hi]
  exact mem_jobsOf figures f hf hw

/-! ### `itemJobs` -/

/-- In the copy, a run of a later figure of an item reads the flows between
    the two figures: `inside` keeps them all. -/
theorem root_adr0352_i5_itemjobs_copy {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok)
    (itemOf : Nat → Option Nat) (retain : (Nat → Option α) → List Flow → List Flow) (key : Nat)
    (hkey : ∀ j, itemOf j = some key → m.keyOf j = some key)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (t : Nat → Option α) (prior next : Nat) (hp : m.Wr prior) (hj : m.Wr next) (hlt : prior < next)
    (hip : itemOf prior = some key) (hin : itemOf next = some key) :
    m.pre itemOf retain t (some prior) none next = (m.beforeJob t (some prior) none next).map Prod.snd := by
  have hb : m.beforeJob t (some prior) none next = emitFlows (m.emit t) m.keyOf (prior + 1)
      (m.next + ownedRows ((m.counts t).take (prior + 1))) (((m.counts t).drop (prior + 1)).take (next - (prior + 1))) :=
    (m.locate_after ok t prior next hp hj hlt).1
  have hall : ∀ e, e ∈ m.beforeJob t (some prior) none next → e.1 = some key := by
    intro e he
    rw [hb] at he
    obtain ⟨k, h1, h2, h3⟩ := emitFlows_keys _ _ _ _ _ e he
    have := JobsRunsFlow.FlowModel.length_take_le ((m.counts t).drop (prior + 1)) (next - (prior + 1))
    rw [h3]
    exact hcont prior k next key (by omega) (by omega) (hkey prior hip) (hkey next hin)
  simp only [JobsRunsFlow.FlowModel.pre, hin]
  rw [JobsRunsFlow.FlowModel.inside_all key _ hall]

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α) (ok : m.Ok)
  (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
  (sd : (Nat → Option α) → Nat → Nat) (hsd : ∀ t u, u ≤ sd t u)
  (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
  (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
    isContinued g = true)
  (hsdW : ∀ t i, sd t i ≠ i → m.Wr i) (t : Nat → Option α)

/-- In `sideFlow`, after the figure `prior` the flows before the figure
    `next` of the same item, the first figure left, are all of the item,
    and the `FWrapped` of `next` follows them. -/
theorem side_between (prior next key : Nat) (more : List Nat) (g : GW m (some prior) none (next :: more))
    (hp : m.keyOf prior = some key) (hn : m.keyOf next = some key) :
    ∃ U w V, afterOn (sideFlow m sd t) (m.firstOf t) (some prior) = U ++ w :: V ∧
      beforeOn (sideFlow m sd t) (m.firstOf t) (some prior) none next = U ∧
      w.1 = some key ∧ isWrappedAt (m.firstOf t next) w.2 = true ∧ (∀ e, e ∈ U → e.1 = some key) := by
  obtain ⟨⟨hinc, hwp, hjs⟩, hall, _⟩ := g
  obtain ⟨hj, hlt, _⟩ := hjs next (List.mem_cons_self _ _)
  obtain ⟨U, w, V, hR, hwk, hwx, hU⟩ := tag_split m ok t (some prior) next hj (fun p hp' => ⟨hwp p hp', hlt p hp'⟩)
  have hφ : ∀ e, (tagKey (fun u f => m.keyOf (posOf (sd t) u f)) e).2 = e.2 := fun _ => rfl
  have hA : afterOn (sideFlow m sd t) (m.firstOf t) (some prior) =
      U.map (tagKey (fun u f => m.keyOf (posOf (sd t) u f))) ++
        tagKey (fun u f => m.keyOf (posOf (sd t) u f)) w :: V.map (tagKey (fun u f => m.keyOf (posOf (sd t) u f))) := by
    rw [side_tagged m sd t, afterOn_map _ hφ, hR, List.map_append, List.map_cons]
  refine ⟨_, _, _, hA, ?_, ?_, hwx, ?_⟩
  · show (afterOn (sideFlow m sd t) (m.firstOf t) (some prior)).takeWhile _ = _
    rw [hA, takeWhile_append_all]
    · simp [List.takeWhile, hφ, hwx]
    · intro e he
      obtain ⟨u0, hu0, he0⟩ := mem_map' he
      rw [← he0]
      simp [hφ, (hU u0 hu0).1]
  · rcases w with ⟨k, f⟩
    simp only at hwk
    subst hwk
    show m.keyOf (posOf (sd t) next f) = some key
    rw [posOf_not _ _ _ (isW_not_continued _ (isW_at _ _ hwx))]
    exact hn
  · intro e he
    obtain ⟨u0, hu0, he0⟩ := mem_map' he
    rw [← he0]
    obtain ⟨_, u, heu, hu, hpu⟩ := hU u0 hu0
    rcases u0 with ⟨k, f⟩
    simp only at heu
    subst heu
    show m.keyOf (posOf (sd t) u f) = some key
    by_cases hs : sd t u = u
    · have hpos : posOf (sd t) u f = u := by unfold posOf; cases isContinued f <;> simp [hs]
      rw [hpos]
      exact hcont prior u next key (hpu prior rfl) hu hp hn
    · rcases List.mem_cons.mp (hall u (hsdW t u hs) hpu) with e | e
      · omega
      · have := hinc.1 u e; omega

/-- On golem-typeset's keys in free placement, the flows `break` leaves
    between two figures of one item are all of the item. -/
theorem root_adr0352_i5_itemjobs_keys (prior next key : Nat) (more : List Nat) (g : GW m (some prior) none (next :: more))
    (hp : m.keyOf prior = some key) (hn : m.keyOf next = some key) :
    ∀ e, e ∈ beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) none next → e.1 = some key := by
  have hca := root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t
  obtain ⟨U, w, V, hA, hB, hwk, hwx, hU⟩ := side_between m ok hcont sd hsdW t prior next key more g hp hn
  have hwb : bare w.2 = false := wrapped_not_bare _ _ hwx
  have hag : Agree (afterOn (sideFlow m sd t) (m.firstOf t) (some prior))
      (afterOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior)) :=
    agree_afterWrapped _ _ _ (agree_rekey _)
  have hpU : ∀ e, e ∈ U → (fun e : Option Nat × Flow => !isWrappedAt (m.firstOf t next) e.2) e = true := by
    intro e he
    rw [← hB] at he
    exact mem_takeWhile_imp _ _ e he
  have hdM : (afterOn (sideFlow m sd t) (m.firstOf t) (some prior)).dropWhile
      (fun e => !isWrappedAt (m.firstOf t next) e.2) = w :: V := by
    rw [hA, dropWhile_stop _ w V (by simp [hwx]), dropWhile_all _ U hpU]
    rfl
  obtain ⟨w', V', hdR, hw2, hw1, _⟩ := anchor_agree _ _ _ hag w V hdM hwb
  have hT := (agree_flowWhile (fun f => !isWrappedAt (m.firstOf t next) f) _ _ hag).1
  have hTM : (afterOn (sideFlow m sd t) (m.firstOf t) (some prior)).takeWhile
      (fun e => !isWrappedAt (m.firstOf t next) e.2) = U := hB
  rw [hTM] at hT
  have hBR : beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) none next =
      (afterOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior)).takeWhile
        (fun e => !isWrappedAt (m.firstOf t next) e.2) := rfl
  have hsplit : afterOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) =
      beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) none next ++ w' :: V' := by
    rw [hBR, ← hdR, JobsRunsFlow.takeWhile_dropWhile]
  -- the figure before: its `FWrapped` keyed `key` with slot ids, under `itemOwners`
  obtain ⟨p, y, more', hpr, hy, hyb, hyk⟩ := side_anchors m sd t ok (some prior) (some key)
    (fun p h => by cases h; exact g.1.2.1 prior rfl) (fun k h => by cases h; exact ⟨prior, rfl, hp⟩) key rfl
  cases hpr
  obtain ⟨y', more'', hy', h2, h1, _⟩ := anchor_agree _ _ _ (agree_rekey (sideFlow m sd t)) y more' hy hyb
  have hH : H key (afterOn (rekey (sideFlow m sd t)) (m.firstOf t) (some prior)) :=
    H_after key _ _ y' more'' (K2_rekey _ hca) hy' (by rw [h2]; exact hyb) (by rw [h1, hyk])
  intro e he
  cases hbe : bare e.2
  · obtain ⟨e0, he0, hk⟩ := agree_mem _ _ hT e he hbe
    rw [← hk]; exact hU e0 he0
  · obtain ⟨s, r, hsr⟩ := split_of_mem he
    refine hH s e (r ++ w' :: V') ?_ hbe ⟨w', JobsRunsOwners.mem_append_right' r (List.mem_cons_self _ _),
      by rw [hw2]; exact hwb, by rw [hw1]; exact hwk⟩
    rw [hsplit, hsr, List.append_assoc]
    rfl

/-- On golem-typeset's keys in free placement, the copy's flows before a
    later figure of an item (`inside`) are golem-typeset's (`map flowOf
    before`). -/
theorem root_adr0352_i5_itemjobs_pre (itemOf : Nat → Option Nat) (retain : List Flow → List Flow)
    (hkey : ∀ j, itemOf j = m.keyOf j) (prior next key : Nat) (more : List Nat)
    (g : GW m (some prior) none (next :: more)) (hip : itemOf prior = some key) (hin : itemOf next = some key) :
    preK itemOf retain (rekey (sideFlow m sd t)) (m.firstOf t) (some prior) none next =
      itemPre (rekey (sideFlow m sd t)) (m.firstOf t) prior next := by
  have hall := root_adr0352_i5_itemjobs_keys m ok hcont sd hsd hgap hlast hsdW t prior next key more g
    (by rw [← hkey prior]; exact hip) (by rw [← hkey next]; exact hin)
  unfold preK itemPre
  rw [hin]
  simp only
  rw [JobsRunsFlow.FlowModel.inside_all key _ hall]

end

end JobsRunsItemJobs
