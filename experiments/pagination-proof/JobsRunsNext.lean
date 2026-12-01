/- Root ADR 0352: the paragraphs beside a figure in golem-typeset's
   `causalFreeFlow`, with the table they hand on, under an invariant of the
   table instead of `JobsRunsAligned.Aligned`; for golem-typeset's paragraph
   the fields `paragraph` and `next` follow from `JobsRunsAdvance`. -/
import JobsRunsAdvance

namespace JobsRunsNext
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance

/-! ### The loop under an invariant of the table

`I5_paragraphsT_counts` carries `Aligned`: the table gives the next index
the length of the text.  golem-typeset's table does so only while its keys
are those the run started with, so the loop here carries any `A t n l` of
the table `t`, the length `n` of the text and the indices `l` left. -/

/-- `I5_paragraphsT_counts` with the invariant `A` in place of `Aligned`. -/
theorem I5_paragraphsT_inv {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (A : σ → Nat → List Nat → Prop)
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
    (h : paragraphsT env region p prior t cursor indices = .ok (t', s)) : Counts cursor s := by
  match indices with
  | [] =>
    simp only [paragraphsT, Except.ok.injEq, Prod.mk.injEq] at h
    rw [← h.2]; exact Counts.refl _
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
              exact ((Counts.ofStep sr).trans ⟨n, sn⟩).trans
                (I5_paragraphsT_inv env region p A hP hf hh hr hp hn hs _ _ next _ t' s an h)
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
            exact ((Counts.ofStep sr).trans ⟨n, sn⟩).trans
              (I5_paragraphsT_inv env region p A hP hf hh hr hp hn hs index _ next later t' s an h)
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-- The premises of `I5_paragraphsT_inv` for the paragraphs beside the
    figure, as `RunCountsT` with `A` in place of `Aligned`. -/
structure RunInvT {σ : Type} (e : Env) (r : RunAtT σ) (A : σ → Nat → List Nat → Prop) : Prop where
  compose : ∀ region origin t c i,
    lineIds ((r.beside region origin t).compose c i) = ids (text c).length ((r.beside region origin t).compose c i).length
  fallback : ∀ region origin t i later c s, (r.stanza region origin t).fallback i later c = .ok s → Counts c s
  hold : ∀ region origin t i req l s, Step s ((r.beside region origin t).hold i req l s) [] []
  paragraph : ∀ region origin t index later c s, A t (text c).length (index :: later) →
    r.paragraph region origin t index later c = .ok s → Counts c s
  next : ∀ region origin t index later c s n, A t (text c).length (index :: later) →
    r.paragraph region origin t index later c = .ok s → Step c s (ids (text c).length n) [] →
    A (r.next region origin t index later c) (text s).length later
  stanzaNext : ∀ region origin t index later c s n, A t (text c).length (index :: later) →
    stanza e region (r.beside region origin t) (r.stanza region origin t)
      (verseSpan (r.beside region origin t) index later).2 ((r.beside region origin t).keepOf index) true c
      (verseSpan (r.beside region origin t) index later).1 = .ok s →
    Step c s (ids (text c).length n) [] →
    A (r.next region origin t index later c) (text s).length (verseSpan (r.beside region origin t) index later).2
  controls : ∀ t prior index, sourceText (r.controls t prior index) = [] ∧ sourceFigs (r.controls t prior index) = []

/-- `Aligned` as an invariant: the table gives the next index the length. -/
def alignedInv {σ : Type} (first : σ → Nat → Nat) (t : σ) (n : Nat) (l : List Nat) : Prop :=
  ∀ j, l.head? = some j → first t j = n

/-- `RunCountsT` is `RunInvT` for `Aligned`, so `RunInvT` only weakens it. -/
theorem runCountsT_inv {σ : Type} (e : Env) (r : RunAtT σ) (hc : RunCountsT e r) : RunInvT e r (alignedInv r.first) :=
  { compose := hc.compose, fallback := hc.fallback, hold := hc.hold,
    paragraph := fun region origin t index later c s ha => hc.paragraph region origin t index later c s (ha index rfl),
    next := fun region origin t index later c s n ha => hc.next region origin t index later c s n (ha index rfl),
    stanzaNext := fun region origin t index later c s n ha =>
      hc.stanzaNext region origin t index later c s n (ha index rfl),
    controls := hc.controls }

/-- `I5_runAtT_steps` under the invariant `A`: where the figure's id is the
    number of lines and figures' ids placed before it (`ha`) and `A` holds
    of the table the run starts from, the id after the figure's and the
    positions (`h0`), a run places the lines and figures of the prefix in
    order, the figure's id, then lines numbered on from the text placed. -/
theorem I5_runAtT_inv_steps {σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env) (r : RunAtT σ)
    (A : σ → Nat → List Nat → Prop) (hc : RunInvT e r A) (job : Nat) (c : St) (t : σ) (s : St)
    (ha : r.ident = (text c).length + (sourceText r.pre).length)
    (h0 : A r.table (r.ident + 1) r.positions)
    (h : runAtT inner e r job c = .ok (t, s)) : ∃ u, runPlacedT r c u ∧ Step c s u.1 u.2 := by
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
        injection h with h; injection h with h1 h2; subst h2
        have s1 := step_prefixStep inner hi e _ _ c ready hready
        have s2 := CausalBoundary.step_beginWrap e ready _ _ _ hbw
        have la : (text anchored).length = (text c).length + (sourceText r.pre).length + 1 := by
          rw [s2.1, s1.1]; simp only [List.length_append, List.length_cons, List.length_nil]
        have al : A r.table (text anchored).length r.positions := by rw [la, ← ha]; exact h0
        have hr : ∀ t prior index c rows s,
            (engineParasT inner e r region (r.origin anchored region)).ready t prior index c rows = .ok s →
            Step c s [] [] := by
          intro t prior index c rows s h
          have st := step_prefixStep inner hi e _ _ c s h
          rw [(hc.controls t prior index).1, (hc.controls t prior index).2] at st
          exact st
        obtain ⟨n, s3⟩ := I5_paragraphsT_inv e region (engineParasT inner e r region (r.origin anchored region)) A
          (hc.compose region _) (hc.fallback region _) (hc.hold region _) hr (hc.paragraph region _)
          (hc.next region _) (hc.stanzaNext region _) job r.table anchored _ t1 placed al hpl
        have s4 := step_endWrap region placed
        rw [la] at s3
        exact ⟨_, ⟨n, rfl⟩, by simpa using ((s1.trans s2).trans s3).trans s4⟩

/-! ### The keys before and after a key

golem-typeset reads a paragraph's first id from the table (`bUnitFirsts`),
which `besideFirst` gives from the keys the owner selects before and after
it.  `keysBefore` and `keysAfter` split the selected keys at the key; the
selected keys do not repeat, so the split is the one `Owned.selected` asks
for. -/

/-- The keys before `j`. -/
def keysBefore (keys : List Nat) (j : Nat) : List Nat := keys.takeWhile (· != j)

/-- The keys after `j`. -/
def keysAfter (keys : List Nat) (j : Nat) : List Nat := (keys.dropWhile (· != j)).drop 1

/-- Keys that do not repeat split at `j` into those before and after it. -/
theorem keys_split (before after : List Nat) (j : Nat) (u : NoRepeat (before ++ j :: after)) :
    keysBefore (before ++ j :: after) j = before ∧ keysAfter (before ++ j :: after) j = after := by
  induction before with
  | nil => simp [keysBefore, keysAfter, List.takeWhile, List.dropWhile]
  | cons b rest ih =>
    have hb : b ≠ j := by
      intro e; subst e; exact u.1 (List.mem_append_of_mem_right rest (List.mem_cons_self b after))
    have ⟨h1, h2⟩ := ih u.2
    have hne : (b != j) = true := bne_iff_ne b j |>.mpr hb
    simp only [keysBefore, keysAfter, List.cons_append, List.takeWhile, List.dropWhile, hne] at h1 h2 ⊢
    exact ⟨congrArg (List.cons b) h1, h2⟩

/-! ### golem-typeset's paragraph beside a figure, with its table

The table is `Nat → Option α`, the paragraphs' values in `cuBesides`.  What
`EngineRun` fixes is the owner and what the first ids read besides the table;
what a call of `paragraph` reads may change with the region, the origin, the
table and the indices (`call`).  The paragraph is `PartsArgs.run` of the
table's arguments, and the table it hands on is the table with the
composition of the trial that ends it stored at the paragraph
(`adjustBeside`), as `updated` in `parts`. -/

/-- What one call of `paragraph` reads besides the table and the keys. -/
structure PartsCall (α : Type) where
  compose : St → Nat → Nat → List (Line × Nat)
  combine : St → Nat → Nat → α → α
  afterUnits : St → Nat → Nat → List Nat
  items : Nat
  lastWanted : Nat
  follows : St → Bool
  hold : St → St
  keep : Keep

/-- What the paragraphs beside the figure `owner` read besides the table. -/
structure EngineRun (α : Type) where
  current : Nat → Option Kind
  count : Nat
  owner : Nat
  size : α → Nat
  units : List (Nat × Option Nat)
  next : Nat
  call : Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α

/-- The keys the owner selects in the table `t`. -/
def EngineRun.keys {α : Type} (r : EngineRun α) (t : Nat → Option α) : List Nat :=
  candidateKeys t r.current r.owner r.count

/-- The arguments of `paragraph` for the key `index` at the table `t`. -/
def EngineRun.args {α : Type} (r : EngineRun α) (region : Region) (origin : Int) (t : Nat → Option α) (index : Nat)
    (later : List Nat) : PartsArgs α :=
  { compose := (r.call region origin t index later).compose, combine := (r.call region origin t index later).combine,
    body := t, current := r.current, count := r.count, owner := r.owner, size := r.size, units := r.units,
    afterUnits := (r.call region origin t index later).afterUnits, before := keysBefore (r.keys t) index,
    after := keysAfter (r.keys t) index, next := r.next, items := (r.call region origin t index later).items,
    lastWanted := (r.call region origin t index later).lastWanted, follows := (r.call region origin t index later).follows,
    hold := (r.call region origin t index later).hold, keep := (r.call region origin t index later).keep }

/-- The first id of the key `j` in the table `t` (`bUnitFirsts t ! j`). -/
def EngineRun.first {α : Type} (r : EngineRun α) (t : Nat → Option α) (j : Nat) : Nat :=
  (besideFirst t r.current r.count r.size r.units [] (keysBefore (r.keys t) j) (keysAfter (r.keys t) j) j r.next).getD 0

/-- `partsK` of the call: the state and the trial that ends the paragraph. -/
def EngineRun.trial {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int) (t : Nat → Option α)
    (index : Nat) (later : List Nat) (c : St) : Except Failure ((St × Nat × Nat) × St) :=
  let a := r.args region origin t index later
  partsK env region (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits
    a.before a.after index a.next) a.items a.lastWanted a.follows a.hold none a.keep true 0 0 c

/-- golem-typeset's `paragraph`. -/
def EngineRun.paragraph {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) : Except Failure St :=
  (r.args region origin t index later).run env region index c

/-- The table `paragraph` hands on: the composition of the trial that ends
    it, stored at the paragraph. -/
def EngineRun.table {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) : Nat → Option α :=
  match r.trial env region origin t index later c with
  | .ok ((at', b, start), _) => adjustBeside ((r.call region origin t index later).combine at' b start) index t
  | .error _ => t

/-- The invariant of golem-typeset's table: its keys are paragraphs, the
    keys the owner selects end with the indices left, and the first of
    those has the length of the text as its first id. -/
def EngineRun.Inv {α : Type} (r : EngineRun α) (t : Nat → Option α) (n : Nat) (l : List Nat) : Prop :=
  (∀ k, (t k).isSome = true → r.current k = some .paragraph) ∧
    ∃ before, r.keys t = before ++ l ∧ ∀ j, l.head? = some j → r.first t j = n

/-- `RunAtT` with golem-typeset's paragraph, its first ids and the table it
    hands on; the other fields are those of `base`. -/
def EngineRun.runAtT {α : Type} (r : EngineRun α) (env : Env) (base : RunAtT (Nat → Option α)) :
    RunAtT (Nat → Option α) :=
  { base with first := r.first, paragraph := r.paragraph env, next := r.table env }

/-- The premises golem-typeset's owner and calls keep. -/
structure EngineRun.Ok {α : Type} (r : EngineRun α) : Prop where
  figure : r.current r.owner = some .figure
  earlier : ∀ fixed prior, (fixed, some prior) ∈ r.units → prior < r.owner
  hold : ∀ region origin t index later s, Step s ((r.call region origin t index later).hold s) [] []
  size : ∀ region origin t index later at' b start v,
    r.size ((r.call region origin t index later).combine at' b start v) =
      b + ((r.call region origin t index later).compose at' b start).length

/-- Under the invariant, the arguments of `paragraph` keep `Owned`, the keys
    after the paragraph are the indices left, and the paragraph has a value. -/
theorem engine_inv_owned {α : Type} (r : EngineRun α) (ok : r.Ok) (region : Region) (origin : Int)
    (t : Nat → Option α) (n index : Nat) (later : List Nat) (hi : r.Inv t n (index :: later)) :
    Owned (r.args region origin t index later) index ∧ (r.args region origin t index later).after = later ∧
      (t index).isSome = true ∧ r.first t index = n := by
  obtain ⟨typed, before, keys, head⟩ := hi
  have u : NoRepeat (before ++ index :: later) := by
    rw [← keys]; exact root_adr0352_i5_beside_keys_unique _ _
  obtain ⟨sb, sa⟩ := keys_split before later index u
  refine ⟨⟨typed, ok.figure, ok.earlier, ?_, ok.hold region origin t index later⟩, ?_, ?_, head index rfl⟩
  · show r.keys t = keysBefore (r.keys t) index ++ index :: keysAfter (r.keys t) index
    rw [keys, sb, sa]
  · show keysAfter (r.keys t) index = later
    rw [keys, sa]
  · have member : index ∈ candidateKeys t r.current r.owner r.count := by
      show index ∈ r.keys t
      rw [keys]; exact List.mem_append_of_mem_right before (List.mem_cons_self index later)
    exact root_adr0352_i5_candidate_keys_exist t _ _ _ index member

/-- The field `paragraph` of `RunInvT` for golem-typeset's paragraph. -/
theorem root_adr0352_i5_engine_paragraph_inv {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region)
    (origin : Int) (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (hi : r.Inv t (text c).length (index :: later)) (h : r.paragraph env region origin t index later c = .ok s) :
    Counts c s := by
  obtain ⟨ho, _, _, hf⟩ := engine_inv_owned r ok region origin t _ index later hi
  exact engine_paragraph_counts env region _ index ho c s hf h

/-- The field `next` of `RunInvT` for golem-typeset's paragraph: the table
    it hands on keeps the invariant at the text it leaves and the indices
    after it. -/
theorem root_adr0352_i5_engine_next_inv {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region)
    (origin : Int) (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (hi : r.Inv t (text c).length (index :: later)) (h : r.paragraph env region origin t index later c = .ok s) :
    r.Inv (r.table env region origin t index later c) (text s).length later := by
  obtain ⟨ho, hafter, hbody, hf⟩ := engine_inv_owned r ok region origin t _ index later hi
  obtain ⟨typed, before, keys, _⟩ := hi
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
    rw [e] at hk
    have htab : r.table env region origin t index later c =
        adjustBeside ((r.call region origin t index later).combine at' b start) index t := by
      simp only [EngineRun.table, hk]
    rw [htab]
    have kept : r.keys (adjustBeside ((r.call region origin t index later).combine at' b start) index t) =
        (before ++ [index]) ++ later := by
      simp only [EngineRun.keys, candidateKeys]
      rw [root_adr0352_i5_rebreak_preserves_selected_keys]
      show r.keys t = _
      rw [keys, List.append_assoc]; rfl
    refine ⟨fun k hk' => typed k (by rw [← root_adr0352_i5_adjust_preserves_domain]; exact hk'),
      before ++ [index], kept, ?_⟩
    intro j hj
    cases later with
    | nil => cases hj
    | cons j after =>
      cases hj
      have u : NoRepeat ((before ++ [index]) ++ j :: after) := by
        rw [← kept]; exact root_adr0352_i5_beside_keys_unique _ _
      obtain ⟨sb, sa⟩ := keys_split (before ++ [index]) after j u
      have hb : (r.args region origin t index (j :: after)).before = before := by
        show keysBefore (r.keys t) index = before
        have u' : NoRepeat (before ++ index :: j :: after) := by
          rw [← keys]; exact root_adr0352_i5_beside_keys_unique _ _
        rw [keys]; exact (keys_split before (j :: after) index u').1
      have nx := root_adr0352_i5_engine_paragraph_next env region (r.args region origin t index (j :: after)) index j
        after ho hafter hbody (ok.size region origin t index (j :: after)) c at' b start s hf hk
      rw [hb] at nx
      simp only [EngineRun.first, kept, sb, sa]
      exact nx

/-- `I5_runAtT_inv_steps` for golem-typeset's paragraph: the fields
    `paragraph` and `next` are theorems, and the premises left are those of
    the stanza, `compose`, the hold and the controls, with the invariant of
    the table the run starts from (`h0`) and the figure's id (`ha`). -/
theorem root_adr0352_i5_engine_runAtT_steps {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (compose : ∀ region origin t c i,
      lineIds ((base.beside region origin t).compose c i) = ids (text c).length ((base.beside region origin t).compose c i).length)
    (fallback : ∀ region origin t i later c s, (base.stanza region origin t).fallback i later c = .ok s → Counts c s)
    (hold : ∀ region origin t i req l s, Step s ((base.beside region origin t).hold i req l s) [] [])
    (stanzaNext : ∀ region origin t index later c s n, r.Inv t (text c).length (index :: later) →
      stanza e region (base.beside region origin t) (base.stanza region origin t)
        (verseSpan (base.beside region origin t) index later).2 ((base.beside region origin t).keepOf index) true c
        (verseSpan (base.beside region origin t) index later).1 = .ok s →
      Step c s (ids (text c).length n) [] →
      r.Inv (r.table e region origin t index later c) (text s).length (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = [])
    (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (ha : base.ident = (text c).length + (sourceText base.pre).length)
    (h0 : r.Inv base.table (base.ident + 1) base.positions)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) :
    ∃ u, runPlacedT (r.runAtT e base) c u ∧ Step c s u.1 u.2 :=
  I5_runAtT_inv_steps inner hi e (r.runAtT e base) r.Inv
    { compose := compose, fallback := fallback, hold := hold,
      paragraph := fun region origin t index later c s ha h =>
        root_adr0352_i5_engine_paragraph_inv r ok e region origin t index later c s ha h,
      next := fun region origin t index later c s _ ha h _ =>
        root_adr0352_i5_engine_next_inv r ok e region origin t index later c s ha h,
      stanzaNext := stanzaNext, controls := controls } job c t s ha h0 h

end JobsRunsNext
