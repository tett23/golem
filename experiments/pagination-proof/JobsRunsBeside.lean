/- Root ADR 0352: the loop of `causalFreeFlow` with golem-typeset's `jobs`
   and with the paragraphs beside a figure that `besideParagraphs` takes.
   First, the loop's figures are `jobs`, the entries of `figures` with no
   errors and an exclusion, so `hall` and `hinc` come from the entries
   (`root_adr0352_i5_jobs_hall`).  Second, the unit `sd t i` that owns the
   `FContinued` of a wrapped figure `i` is one of its paragraphs beside, so
   the units between them are paragraphs beside the figure or the controls
   `besideParagraphs` passes over, and `numberOther` gives those no flows:
   `hsd`, `hgap` and `hsdW` come from these. -/
import JobsRunsItemJobs

namespace JobsRunsBeside
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners JobsRunsDecide JobsRunsValues JobsRunsSide JobsRunsSideLoop JobsRunsItemJobs

/-! ### The paragraphs beside a figure

`besideParagraphs units beside i` (`besideGo`) takes, from the unit after
the figure, the units of `beside` and passes over the units
`besideControlFlow` gives flows, and ends at anything else.  So each unit
between the figure and a unit it takes is one of the two. -/

theorem besideGo_lower (member control : Nat → Bool) :
    ∀ (fuel j x : Nat), x ∈ besideGo member control j fuel → j ≤ x
  | 0, _, _, h => by cases h
  | fuel + 1, j, x, h => by
    simp only [besideGo] at h
    split at h
    · rcases List.mem_cons.mp h with e | e
      · omega
      · have := besideGo_lower member control fuel (j + 1) x e; omega
    · split at h
      · have := besideGo_lower member control fuel (j + 1) x h; omega
      · cases h

theorem besideGo_between (member control : Nat → Bool) :
    ∀ (fuel j x u : Nat), x ∈ besideGo member control j fuel → j ≤ u → u < x →
      member u = true ∨ control u = true
  | 0, _, _, _, h, _, _ => by cases h
  | fuel + 1, j, x, u, h, hju, hux => by
    simp only [besideGo] at h
    split at h
    · next hm =>
      rcases List.mem_cons.mp h with e | e
      · omega
      · by_cases hu : u = j
        · subst hu; exact Or.inl hm
        · exact besideGo_between member control fuel (j + 1) x u e (by omega) hux
    · split at h
      · next hc =>
        by_cases hu : u = j
        · subst hu; exact Or.inr hc
        · exact besideGo_between member control fuel (j + 1) x u h (by omega) hux
      · cases h

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α) (free : Bool)

/-- The paragraphs `besideParagraphs` takes beside the figure `i`, on the
    keys of the table `t`. -/
def besidesOf (t : Nat → Option α) (i : Nat) : List Nat :=
  besideGo (fun k => (t k).isSome) (controlAt m.current) (i + 1) (m.count - (i + 1))

/-- The units `numberOther` gives no flows of the units between a wrapped
    figure and its paragraphs: a paragraph beside a figure (a key of the
    table, `cuBesides`), and in free placement a control between a wrapped
    figure and a paragraph beside it (`cuBesideControls`, which golem-typeset
    builds for its `jobs`). -/
def Quiet (t : Nat → Option α) (u : Nat) : Prop :=
  (t u).isSome = true ∨
    (free = true ∧ ∃ i x, m.Wr i ∧ x ∈ besidesOf m t i ∧ i < u ∧ u < x ∧ controlAt m.current u = true)

/-- The unit `sd t i` that owns the `FContinued` of the unit `i` is `i`, or
    in free placement a paragraph beside the wrapped figure `i`. -/
def SideOf (sd : (Nat → Option α) → Nat → Nat) : Prop :=
  ∀ t i, sd t i ≠ i → free = true ∧ m.Wr i ∧ sd t i ∈ besidesOf m t i

/-- `hsd`, `hgap` and `hsdW` of `sideFlow`: when `sd t i` is `i` or a
    paragraph beside the wrapped figure `i`, and the units `numberOther`
    gives no flows have none in the copy. -/
theorem root_adr0352_i5_beside_side (sd : (Nat → Option α) → Nat → Nat) (hside : SideOf m free sd)
    (hquiet : ∀ t u n c, Quiet m free t u → m.emit t u n c = []) :
    (∀ t u, u ≤ sd t u) ∧ (∀ t i u n c, i < u → u < sd t i → m.emit t u n c = []) ∧
      (∀ t i, sd t i ≠ i → m.Wr i) := by
  refine ⟨fun t u => ?_, fun t i u n c hiu hus => ?_, fun t i h => (hside t i h).2.1⟩
  · by_cases h : sd t u = u
    · omega
    · have := besideGo_lower _ _ _ _ _ (hside t u h).2.2; omega
  · have hne : sd t i ≠ i := by omega
    obtain ⟨hf, hw, hx⟩ := hside t i hne
    apply hquiet
    rcases besideGo_between _ _ _ _ _ u hx (by omega) hus with hm | hc
    · exact Or.inl hm
    · exact Or.inr ⟨hf, i, sd t i, hw, hx, hiu, hus, hc⟩

end

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_sideloop_values_inputs` with golem-typeset's `jobs`
    (`jobsOf figures`) as the figures of the loop: `hall` and `hinc` come
    from the entries of `figures` (`hunits`, `hsorted`). -/
theorem root_adr0352_i5_jobs_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (hsize : m.size = sizeC) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (committed : CallArgs → St → Nat → Nat → Composed → List Line)
    (breaks : CallArgs → St → Nat → Nat → Composed → List Nat) (tail : CallArgs → St → Nat → Nat → Composed)
    (firstId : CallArgs → St → Nat → Nat → Nat)
    (hb : ∀ a at' b start v, (committed a at' b start v).length = b)
    (hrows : ∀ a at' b start, (numberedRows (firstId a at' b start) (tail a at' b start)).length =
      (a.compose at' b start).length)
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
    (cursor : St) (figures : List Fig) (t' : Nat → Option Composed) (s : St)
    (hunits : ∀ i, units.get? i = some .wrapped → ∃ f, f ∈ figures ∧ f.index = i ∧ wrappedBy f = true)
    (hsorted : Ascending (figures.map Fig.index)) (hjobs : ∀ j, j ∈ jobsOf figures → m.Wr j)
    (h0 : (text cursor).length = m.next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
        (rekey (sideFlow m sd t)) (m.firstOf t))
      (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call (bodyCombine committed breaks tail))).runAtT e
        (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
          unitAt startBreak keepAfter spanOf args
          (baseVerses m (bodyCombine committed breaks tail) callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM m (fun t => rekey (sideFlow m sd t)) retaining) (nextM m (fun t => rekey (sideFlow m sd t)))
      none none m.shape cursor (jobsOf figures) = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT
        (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c u' => runPlacedT (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call (bodyCombine committed breaks tail))).runAtT e
          (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses m (bodyCombine committed breaks tail) callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call (bodyCombine committed breaks tail))).runAtT e
          (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses m (bodyCombine committed breaks tail) callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none (jobsOf figures)) ts s := by
  obtain ⟨hall, hinc⟩ := root_adr0352_i5_jobs_hall m units hc figures hunits hsorted
  exact root_adr0352_i5_sideloop_values_inputs inner hi e m hsize retaining raw hkeys hr u slotIds defKey paths fuel
    owner after part committed breaks tail firstId hb hrows callArgs unitAt startBreak keepAfter spanOf args units hc
    wrap notes reach other hemit hother free halt allowed paraStep controlStep fresh hfirst sd hsd hgap hsdW cursor
    (jobsOf figures) t' s hinc hjobs hall h0 h

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_jobs_values_inputs` with the unit that owns the
    `FContinued` of a wrapped figure among the paragraphs `besideParagraphs`
    takes beside it (`SideOf`), and with no flows of the units `numberOther`
    gives none (`Quiet`): `hsd`, `hgap` and `hsdW` leave the premises. -/
theorem root_adr0352_i5_beside_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (hsize : m.size = sizeC) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (committed : CallArgs → St → Nat → Nat → Composed → List Line)
    (breaks : CallArgs → St → Nat → Nat → Composed → List Nat) (tail : CallArgs → St → Nat → Nat → Composed)
    (firstId : CallArgs → St → Nat → Nat → Nat)
    (hb : ∀ a at' b start v, (committed a at' b start v).length = b)
    (hrows : ∀ a at' b start, (numberedRows (firstId a at' b start) (tail a at' b start)).length =
      (a.compose at' b start).length)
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
    (sd : (Nat → Option Composed) → Nat → Nat) (hside : SideOf m free sd)
    (hquiet : ∀ t u n c, Quiet m free t u → m.emit t u n c = [])
    (cursor : St) (figures : List Fig) (t' : Nat → Option Composed) (s : St)
    (hunits : ∀ i, units.get? i = some .wrapped → ∃ f, f ∈ figures ∧ f.index = i ∧ wrappedBy f = true)
    (hsorted : Ascending (figures.map Fig.index)) (hjobs : ∀ j, j ∈ jobsOf figures → m.Wr j)
    (h0 : (text cursor).length = m.next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
        (rekey (sideFlow m sd t)) (m.firstOf t))
      (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call (bodyCombine committed breaks tail))).runAtT e
        (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
          unitAt startBreak keepAfter spanOf args
          (baseVerses m (bodyCombine committed breaks tail) callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM m (fun t => rekey (sideFlow m sd t)) retaining) (nextM m (fun t => rekey (sideFlow m sd t)))
      none none m.shape cursor (jobsOf figures) = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT
        (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c u' => runPlacedT (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call (bodyCombine committed breaks tail))).runAtT e
          (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses m (bodyCombine committed breaks tail) callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => beforeK (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (sideFlow m sd t)) (m.firstOf t))
        (fun t => restK (rekey (sideFlow m sd t)) (m.firstOf t)) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call (bodyCombine committed breaks tail))).runAtT e
          (engineBaseK m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) sd
            unitAt startBreak keepAfter spanOf args
            (baseVerses m (bodyCombine committed breaks tail) callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none (jobsOf figures)) ts s := by
  obtain ⟨hsd, hgap, hsdW⟩ := root_adr0352_i5_beside_side m free sd hside hquiet
  exact root_adr0352_i5_jobs_values_inputs inner hi e m hsize retaining raw hkeys hr u slotIds defKey paths fuel
    owner after part committed breaks tail firstId hb hrows callArgs unitAt startBreak keepAfter spanOf args units hc
    wrap notes reach other hemit hother free halt allowed paraStep controlStep fresh hfirst sd hsd hgap hsdW cursor
    figures t' s hunits hsorted hjobs h0 h

end JobsRunsBeside
