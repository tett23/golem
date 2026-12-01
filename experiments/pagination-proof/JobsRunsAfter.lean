/- Root ADR 0352: the premise `hnext` of
   `JobsRunsOuter.root_adr0352_i5_engine_jobsFromT_runs` for golem-typeset's
   run of a figure: the table the run returns gives the unit after the
   figure the length of the text the run leaves. -/
import JobsRunsOuter

namespace JobsRunsAfter
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter

/-! ### The loop leaves the invariant with no indices left

`I5_paragraphsT_inv` concludes only that the loop adds lines.  The invariant
it carries also holds of the table and the text the loop returns, with no
indices left. -/

/-- Under the premises of `I5_paragraphsT_inv`, the invariant holds of the
    table and the text `paragraphsT` returns, with no indices left. -/
theorem I5_paragraphsT_last {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (A : σ → Nat → List Nat → Prop)
    (hP : ∀ t c i, lineIds ((p.beside t).compose c i) = ids (text c).length ((p.beside t).compose c i).length)
    (hf : ∀ t i later c s, (p.stanza t).fallback i later c = .ok s → Counts c s)
    (hh : ∀ t i r l s, Step s ((p.beside t).hold i r l s) [] [])
    (hr : ∀ t prior index c rows s, p.ready t prior index c rows = .ok s → Step c s [] [])
    (hp : ∀ t index later c s, A t (text c).length (index :: later) → p.paragraph t index later c = .ok s →
      Counts c s)
    (hn : ∀ t index later c s n, A t (text c).length (index :: later) → p.paragraph t index later c = .ok s →
      Step c s (ids (text c).length n) [] → A (p.table t index later c) (text s).length later)
    (hs : ∀ t index later c s n, A t (text c).length (index :: later) →
      stanza env region (p.beside t) (p.stanza t) (verseSpan (p.beside t) index later).2 ((p.beside t).keepOf index)
        true c (verseSpan (p.beside t) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      A (p.table t index later c) (text s).length (verseSpan (p.beside t) index later).2)
    (prior : Nat) (t : σ) (cursor : St) (indices : List Nat) (t' : σ) (s : St)
    (ha : A t (text cursor).length indices)
    (h : paragraphsT env region p prior t cursor indices = .ok (t', s)) : A t' (text s).length [] := by
  match indices with
  | [] =>
    simp only [paragraphsT, Except.ok.injEq, Prod.mk.injEq] at h
    rw [← h.1, ← h.2]; exact ha
  | index :: later =>
    rw [paragraphsT] at h
    split at h
    · cases h
    · split at h
      · split at h
        · cases h
        · split at h
          · cases h
          · rename_i ready er
            have sr := hr _ _ _ _ _ _ er
            have hi' : A t (text ready).length (index :: later) := by rw [text_of_step sr]; exact ha
            split at h
            · cases h
            · rename_i next es
              obtain ⟨n, sn⟩ := (stanza_accept_counts env region (p.beside t) (p.stanza t) (hP t) (hf t) (hh t) _).1
                _ _ _ ready _ next rfl es
              have an := hs t index later ready next n hi' es sn
              exact I5_paragraphsT_last env region p A hP hf hh hr hp hn hs _ _ next _ t' s an h
      · split at h
        · cases h
        · rename_i ready er
          have sr := hr _ _ _ _ _ _ er
          have hi' : A t (text ready).length (index :: later) := by rw [text_of_step sr]; exact ha
          split at h
          · cases h
          · rename_i next en
            obtain ⟨n, sn⟩ := hp t index later ready next hi' en
            have an := hn t index later ready next n hi' en sn
            exact I5_paragraphsT_last env region p A hP hf hh hr hp hn hs index _ next later t' s an h
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-! ### The first id after the figure

`numberComposedFlow` gives the figure's unit the contribution of the figure
and the rows of the paragraphs its owner selects, so the unit after the
figure has the figure's first id plus that contribution (`after`).  Storing
a composition for a paragraph beside the figure changes neither the units
before the figure (`root_adr0352_i5_prior_unit_contributions_unchanged`) nor
the keys the owner selects, only that paragraph's rows. -/

/-- The first id the table `t` gives the unit after the figure. -/
def _root_.JobsRunsNext.EngineRun.after {α : Type} (r : EngineRun α) (t : Nat → Option α) : Nat :=
  r.ownerFirst t + (1 + ownedRows (countsFor (r.keys t) (rowCount r.size t)))

theorem foldl_add_ownedRows (rows : List Nat) (n : Nat) : rows.foldl Nat.add n = n + ownedRows rows := by
  induction rows generalizing n with
  | nil => rfl
  | cons x xs ih => rw [List.foldl_cons, ih]; show n + x + ownedRows xs = n + (x + ownedRows xs); omega

theorem ownedRows_append (a b : List Nat) : ownedRows (a ++ b) = ownedRows a + ownedRows b := by
  induction a with
  | nil => simp [ownedRows]
  | cons x xs ih => show x + ownedRows (xs ++ b) = x + ownedRows xs + ownedRows b; rw [ih]; omega

theorem unitContributions_append {α : Type} (body : Nat → Option α) (current : Nat → Option Kind) (count : Nat)
    (size : α → Nat) (a b : List (Nat × Option Nat)) :
    unitContributions body current count size (a ++ b) =
      unitContributions body current count size a ++ unitContributions body current count size b := by
  induction a with
  | nil => rfl
  | cons x xs ih =>
    rcases x with ⟨fixed, source⟩
    cases source <;> exact congrArg _ ih

/-- `after` is the outer scan of `numberComposedFlow` over the units before
    the figure and the figure's own unit. -/
theorem after_scan {α : Type} (r : EngineRun α) (t : Nat → Option α) :
    r.after t = (unitContributions t r.current r.count r.size (r.units ++ [(1, some r.owner)])).foldl Nat.add r.next := by
  rw [unitContributions_append, List.foldl_append]
  rfl

/-- Where the paragraph `i` is the last key the owner selects, storing a
    composition for it moves the first id after the figure to `i`'s first id
    plus `i`'s rows in the new table. -/
theorem after_advance {α : Type} (r : EngineRun α) (ok : r.Ok) (t : Nat → Option α) (change : α → α)
    (before : List Nat) (i : Nat) (typed : ∀ k, (t k).isSome = true → r.current k = some .paragraph)
    (keys : r.keys t = before ++ [i]) :
    r.after (adjustBeside change i t) = r.first t i + rowCount r.size (adjustBeside change i t) i := by
  have member : i ∈ candidateKeys t r.current r.owner r.count := by
    show i ∈ r.keys t
    rw [keys]; exact List.mem_append_of_mem_right before (List.mem_cons_self i [])
  have outer := root_adr0352_i5_prior_unit_contributions_unchanged t r.current r.count r.owner i r.size change
    r.units typed ok.figure ok.earlier member
  have sameKeys : r.keys (adjustBeside change i t) = r.keys t := by
    simp only [EngineRun.keys, candidateKeys]
    rw [root_adr0352_i5_rebreak_preserves_selected_keys]
  have inner := root_adr0352_i5_selected_count_prefix
    (classes t (BesideProducer.controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1))) (r.owner + 1)
    i before [] r.size t change keys
  have u : NoRepeat (before ++ i :: []) := by
    rw [← keys]; exact root_adr0352_i5_beside_keys_unique _ _
  have sb := (keys_split before [] i u).1
  have of : r.ownerFirst (adjustBeside change i t) = r.ownerFirst t := by
    simp only [EngineRun.ownerFirst, outer]
  simp only [EngineRun.after, of, sameKeys, keys, countsFor_append, inner, ownedRows_append, EngineRun.first, sb,
    besideFirst_value, Option.getD_some, foldl_add_ownedRows]
  simp only [countsFor, ownedRows, EngineRun.ownerFirst, foldl_add_ownedRows]
  omega

/-! ### The invariant with the first id after the figure

`EngineRun.Inv` says nothing of the text once no index is left.  `InvAfter`
adds that then the first id after the figure is the length of the text; the
fields `paragraph` and `next` of `RunInvT` hold for it as for `Inv`. -/

/-- `Inv`, and where no index is left, the first id after the figure is `n`. -/
def _root_.JobsRunsNext.EngineRun.InvAfter {α : Type} (r : EngineRun α) (t : Nat → Option α) (n : Nat)
    (l : List Nat) : Prop :=
  r.Inv t n l ∧ (l = [] → r.after t = n)

/-- The trial that ends a paragraph returns the state the paragraph does. -/
theorem engine_trial {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (h : r.paragraph env region origin t index later c = .ok s) :
    ∃ at' b start, r.trial env region origin t index later c = .ok ((at', b, start), s) := by
  have hp := partsK_parts env region (engineBreaker (r.args region origin t index later).compose
    (r.args region origin t index later).combine t r.current r.count r.size r.units
    (r.args region origin t index later).afterUnits (keysBefore (r.keys t) index) (keysAfter (r.keys t) index) index
    r.next) (r.args region origin t index later).items (r.args region origin t index later).lastWanted
    (r.args region origin t index later).follows (r.args region origin t index later).hold none
    (r.args region origin t index later).keep true 0 0 c
  have ht : r.trial env region origin t index later c = partsK env region (engineBreaker
      (r.args region origin t index later).compose (r.args region origin t index later).combine t r.current r.count
      r.size r.units (r.args region origin t index later).afterUnits (keysBefore (r.keys t) index)
      (keysAfter (r.keys t) index) index r.next) (r.args region origin t index later).items
      (r.args region origin t index later).lastWanted (r.args region origin t index later).follows
      (r.args region origin t index later).hold none (r.args region origin t index later).keep true 0 0 c := rfl
  have hrun : r.paragraph env region origin t index later c = parts env region (engineBreaker
      (r.args region origin t index later).compose (r.args region origin t index later).combine t r.current r.count
      r.size r.units (r.args region origin t index later).afterUnits (keysBefore (r.keys t) index)
      (keysAfter (r.keys t) index) index r.next) (r.args region origin t index later).items
      (r.args region origin t index later).lastWanted (r.args region origin t index later).follows
      (r.args region origin t index later).hold none (r.args region origin t index later).keep true 0 0 c := rfl
  rw [← hp, ← ht] at hrun
  rw [hrun] at h
  cases hk : r.trial env region origin t index later c with
  | error f => rw [hk] at h; cases h
  | ok v =>
    obtain ⟨⟨at', b, start⟩, s'⟩ := v
    have e : s' = s := by rw [hk] at h; injection h
    exact ⟨at', b, start, by rw [e]⟩

/-- The field `next` of `RunInvT` for `InvAfter`: after the last index, the
    table the paragraph hands on gives the unit after the figure the length
    of the text the paragraph leaves. -/
theorem root_adr0352_i5_engine_next_after {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region)
    (origin : Int) (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (hi : r.InvAfter t (text c).length (index :: later)) (h : r.paragraph env region origin t index later c = .ok s) :
    r.InvAfter (r.table env region origin t index later c) (text s).length later := by
  refine ⟨root_adr0352_i5_engine_next_inv r ok env region origin t index later c s hi.1 h, ?_⟩
  intro hl
  subst hl
  obtain ⟨ho, _, hbody, hf⟩ := engine_inv_owned r ok region origin t _ index [] hi.1
  obtain ⟨typed, before, keys, _⟩ := hi.1
  obtain ⟨at', b, start, hk⟩ := engine_trial r env region origin t index [] c s h
  have htab : r.table env region origin t index [] c =
      adjustBeside ((r.call region origin t index []).combine at' b start) index t := by
    simp only [EngineRun.table, hk]
  let a := r.args region origin t index []
  have hb := root_adr0352_i5_engine_breaker_hb a.compose a.combine a.body a.current a.count a.owner a.size a.units
    a.afterUnits a.before a.after index a.next ho.typed ho.figure ho.earlier ho.selected
  obtain ⟨_, st⟩ := partsK_lines env region _ a.items a.lastWanted a.follows a.hold _ hb ho.hold
    none a.keep true 0 0 c at' b start s hk
  have len : (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits a.before a.after
      index a.next at' b start).length = (a.compose at' b start).length := renumber_length _ _
  rw [len, Nat.sub_zero, Nat.add_zero] at st
  rw [htab, after_advance r ok t _ before index typed keys, st.1, List.length_append, ids_length]
  obtain ⟨v, hv⟩ := Option.isSome_iff_exists.mp hbody
  simp only [rowCount, adjustBeside, if_pos rfl, hv, Option.map_some', ok.size]
  rw [hf]
  rfl

/-- The fields of `RunInvT` for `InvAfter`: `paragraph` and `next` are
    theorems; the stanza keeps `InvAfter` by the premise `stanzaNext`. -/
theorem engine_runInvAfter {α : Type} (e : Env) (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (compose : ∀ region origin t c i,
      lineIds ((base.beside region origin t).compose c i) = ids (text c).length ((base.beside region origin t).compose c i).length)
    (fallback : ∀ region origin t i later c s, (base.stanza region origin t).fallback i later c = .ok s → Counts c s)
    (hold : ∀ region origin t i req l s, Step s ((base.beside region origin t).hold i req l s) [] [])
    (stanzaNext : ∀ region origin t index later c s n, r.InvAfter t (text c).length (index :: later) →
      stanza e region (base.beside region origin t) (base.stanza region origin t)
        (verseSpan (base.beside region origin t) index later).2 ((base.beside region origin t).keepOf index) true c
        (verseSpan (base.beside region origin t) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      r.InvAfter (r.table e region origin t index later c) (text s).length (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = []) :
    RunInvT e (r.runAtT e base) r.InvAfter :=
  { compose := compose, fallback := fallback, hold := hold,
    paragraph := fun region origin t index later c s ha h =>
      root_adr0352_i5_engine_paragraph_inv r ok e region origin t index later c s ha.1 h,
    next := fun region origin t index later c s _ ha h _ =>
      root_adr0352_i5_engine_next_after r ok e region origin t index later c s ha h,
    stanzaNext := stanzaNext, controls := controls }

/-- `InvAfter` holds where the run starts: `root_adr0352_i5_engine_h0`, and
    with no paragraph beside the figure, the first id after it is the one
    after the figure's. -/
theorem root_adr0352_i5_engine_h0_after {α : Type} (r : EngineRun α) (t : Nat → Option α) (positions : List Nat)
    (ident : Nat) (typed : ∀ k, (t k).isSome = true → r.current k = some .paragraph)
    (hpos : positions = besideGo (fun k => (t k).isSome) (controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1)))
    (hid : ident = r.ownerFirst t) : r.InvAfter t (ident + 1) positions := by
  refine ⟨root_adr0352_i5_engine_h0 r t positions ident typed hpos hid, ?_⟩
  intro hl
  rw [besideGo_keys, hl] at hpos
  simp only [EngineRun.after, ← hpos, countsFor, ownedRows, hid]

/-- A run of golem-typeset places what `root_adr0352_i5_engine_runAtT_start`
    says, and the table it returns gives the unit after the figure the length
    of the text it leaves. -/
theorem root_adr0352_i5_engine_runAtT_after {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (compose : ∀ region origin t c i,
      lineIds ((base.beside region origin t).compose c i) = ids (text c).length ((base.beside region origin t).compose c i).length)
    (fallback : ∀ region origin t i later c s, (base.stanza region origin t).fallback i later c = .ok s → Counts c s)
    (hold : ∀ region origin t i req l s, Step s ((base.beside region origin t).hold i req l s) [] [])
    (stanzaNext : ∀ region origin t index later c s n, r.InvAfter t (text c).length (index :: later) →
      stanza e region (base.beside region origin t) (base.stanza region origin t)
        (verseSpan (base.beside region origin t) index later).2 ((base.beside region origin t).keepOf index) true c
        (verseSpan (base.beside region origin t) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      r.InvAfter (r.table e region origin t index later c) (text s).length (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = [])
    (typed : ∀ k, (base.table k).isSome = true → r.current k = some .paragraph)
    (hpos : base.positions =
      besideGo (fun k => (base.table k).isSome) (controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1)))
    (hid : base.ident = r.ownerFirst base.table)
    (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (ha : base.ident = (text c).length + (sourceText base.pre).length)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) :
    (∃ u, runPlacedT (r.runAtT e base) c u ∧ Step c s u.1 u.2) ∧ r.after t = (text s).length := by
  have hc := engine_runInvAfter e r ok base compose fallback hold stanzaNext controls
  have h0 := root_adr0352_i5_engine_h0_after r base.table base.positions base.ident typed hpos hid
  refine ⟨I5_runAtT_inv_steps inner hi e (r.runAtT e base) r.InvAfter hc job c t s ha h0 h, ?_⟩
  unfold runAtT at h
  split at h
  · cases h
  · rename_i ready hready
    split at h
    · cases h
    · rename_i anchored region hbw
      split at h
      · cases h
      · rename_i t1 placed hpl
        injection h with h; injection h with h1 h2; subst h1; subst h2
        have s1 := step_prefixStep inner hi e _ _ c ready hready
        have s2 := CausalBoundary.step_beginWrap e ready _ _ _ hbw
        have la : (text anchored).length = (text c).length + (sourceText base.pre).length + 1 := by
          rw [s2.1, s1.1]; simp only [List.length_append, List.length_cons, List.length_nil]; rfl
        have al : r.InvAfter base.table (text anchored).length base.positions := by
          rw [la, ← ha]; exact h0
        have hr : ∀ t prior index c rows s,
            (engineParasT inner e (r.runAtT e base) region ((r.runAtT e base).origin anchored region)).ready
              t prior index c rows = .ok s → Step c s [] [] := by
          intro t prior index c rows s h
          have st := step_prefixStep inner hi e _ _ c s h
          rw [(hc.controls t prior index).1, (hc.controls t prior index).2] at st
          exact st
        have last := I5_paragraphsT_last e region
          (engineParasT inner e (r.runAtT e base) region ((r.runAtT e base).origin anchored region)) r.InvAfter
          (hc.compose region _) (hc.fallback region _) (hc.hold region _) hr (hc.paragraph region _)
          (hc.next region _) (hc.stanzaNext region _) job base.table anchored _ _ placed al hpl
        rw [text_of_step (step_endWrap region placed)]
        exact last.2 rfl

/-! ### The loop over the figures without `hnext`

With golem-typeset's runs, the premise `hnext` of
`root_adr0352_i5_engine_jobsFromT_runs` follows from the run
(`root_adr0352_i5_engine_runAtT_after`) and an equation of the table alone:
the first id the table gives the unit after the figure `job` is the one the
outer scan gives it (`hafter`, `after_scan`). -/

/-- `root_adr0352_i5_engine_jobsFromT_runs` with `hnext` replaced by the
    equation of the table `hafter`; the stanza keeps `InvAfter`. -/
theorem root_adr0352_i5_engine_jobsFromT_after {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (itemOf : Nat → Option Nat) (before : (Nat → Option α) → Option Nat → Option Nat → Nat → List Flow)
    (rest : (Nat → Option α) → Nat → Nat → List Flow) (after : (Nat → Option α) → Option Nat → Option Nat → List Flow)
    (part : Option PartUnit)
    (r : (Nat → Option α) → Option Nat → Option Nat → Nat → EngineRun α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (ok : ∀ t prior done job, (r t prior done job).Ok)
    (compose : ∀ t prior done job region origin t₁ c i,
      lineIds (((base t prior done job).beside region origin t₁).compose c i) =
        ids (text c).length (((base t prior done job).beside region origin t₁).compose c i).length)
    (fallback : ∀ t prior done job region origin t₁ i later c s,
      ((base t prior done job).stanza region origin t₁).fallback i later c = .ok s → Counts c s)
    (hold : ∀ t prior done job region origin t₁ i req l s,
      Step s (((base t prior done job).beside region origin t₁).hold i req l s) [] [])
    (stanzaNext : ∀ t prior done job region origin t₁ index later c s n,
      (r t prior done job).InvAfter t₁ (text c).length (index :: later) →
      stanza e region ((base t prior done job).beside region origin t₁) ((base t prior done job).stanza region origin t₁)
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2
        (((base t prior done job).beside region origin t₁).keepOf index) true c
        (verseSpan ((base t prior done job).beside region origin t₁) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      (r t prior done job).InvAfter ((r t prior done job).table e region origin t₁ index later c) (text s).length
        (verseSpan ((base t prior done job).beside region origin t₁) index later).2)
    (controls : ∀ t prior done job t₁ p index,
      sourceText ((base t prior done job).controls t₁ p index) = [] ∧
        sourceFigs ((base t prior done job).controls t₁ p index) = [])
    (typed : ∀ t prior done job k, ((base t prior done job).table k).isSome = true →
      (r t prior done job).current k = some .paragraph)
    (hpos : ∀ t prior done job, (base t prior done job).positions =
      besideGo (fun k => ((base t prior done job).table k).isSome) (controlAt (r t prior done job).current)
        ((r t prior done job).owner + 1) ((r t prior done job).count - ((r t prior done job).owner + 1)))
    (hid : ∀ t prior done job, (base t prior done job).ident = (r t prior done job).ownerFirst (base t prior done job).table)
    (nextFirst : (Nat → Option α) → Option Nat → Option Nat → Nat)
    (hstart : ∀ t prior done job, itemOf job = none →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (base t prior done job).pre).length)
    (hitem : ∀ t prior next key, itemOf next = some key →
      (base t (some prior) none next).ident =
        nextFirst t (some prior) none + (sourceText (base t (some prior) none next).pre).length)
    (houtside : ∀ t prior done job key, itemOf job = some key →
      (base t prior done job).ident = nextFirst t prior done + (sourceText (before t prior done job)).length +
        (sourceText (base t prior done job).pre).length)
    (hrest : ∀ t key prior,
      nextFirst t (some prior) (some key) = nextFirst t (some prior) none + (sourceText (rest t key prior)).length)
    (hafter : ∀ t prior done job t₁, nextFirst t₁ (some job) none = (r t prior done job).after t₁)
    (prior done : Option Nat) (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (h0 : nextFirst t prior done = (text cursor).length)
    (h : jobsFromT (engineJobsT inner e itemOf before rest after
      (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c) part)
      prior done t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT before rest after
        (fun t prior done job c u => runPlacedT ((r t prior done job).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf before rest after
        (fun t prior done job c => runAtT inner e ((r t prior done job).runAtT e (base t prior done job)) job c)
        part).shape prior done jobs) ts s :=
  root_adr0352_i5_engine_jobsFromT_steps inner hi e itemOf before rest after _ part _ nextFirst
    (fun t prior done job => (base t prior done job).ident) (fun t prior done job => (base t prior done job).pre)
    hstart hitem houtside hrest
    (fun t prior done job c t' s ha hrun =>
      let ⟨p, n⟩ := root_adr0352_i5_engine_runAtT_after inner hi e (r t prior done job) (ok t prior done job)
        (base t prior done job) (compose t prior done job) (fallback t prior done job) (hold t prior done job)
        (stanzaNext t prior done job) (controls t prior done job) (typed t prior done job) (hpos t prior done job)
        (hid t prior done job) job c t' s ha hrun
      let ⟨u, pl, st⟩ := p
      ⟨u, pl, st, by rw [hafter t prior done job t', n]⟩)
    prior done t cursor jobs t' s h0 h

end JobsRunsAfter
