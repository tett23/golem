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
    (hr : ∀ t prior index c rows s, p.ready t prior index c rows = .ok s → Step c s [] [])
    (hp : ∀ t index later c s, A t (text c).length (index :: later) → p.paragraph t index later c = .ok s →
      Counts c s)
    (hn : ∀ t index later c s n, A t (text c).length (index :: later) → p.paragraph t index later c = .ok s →
      Step c s (ids (text c).length n) [] → A (p.table t index later c) (text s).length later)
    (hs : ∀ t index later c t' s, A t (text c).length (index :: later) → p.verses t index later c = .ok (t', s) →
      Counts c s ∧ A t' (text s).length (verseSpan (p.beside t) index later).2)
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
            · rename_i t1 next es
              obtain ⟨cn, an⟩ := hs t index later ready t1 next hi' es
              exact ((Counts.ofStep sr).trans cn).trans
                (I5_paragraphsT_inv env region p A hr hp hn hs _ _ next _ t' s an h)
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
              (I5_paragraphsT_inv env region p A hr hp hn hs index _ next later t' s an h)
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-- The premises of `I5_paragraphsT_inv` for the paragraphs beside the
    figure, as `RunCountsT` with `A` in place of `Aligned`. -/
structure RunInvT {σ : Type} (e : Env) (r : RunAtT σ) (A : σ → Nat → List Nat → Prop) : Prop where
  paragraph : ∀ region origin t index later c s, A t (text c).length (index :: later) →
    r.paragraph region origin t index later c = .ok s → Counts c s
  next : ∀ region origin t index later c s n, A t (text c).length (index :: later) →
    r.paragraph region origin t index later c = .ok s → Step c s (ids (text c).length n) [] →
    A (r.next region origin t index later c) (text s).length later
  verses : ∀ region origin t index later c t' s, A t (text c).length (index :: later) →
    r.verses region origin t index later c = .ok (t', s) →
    Counts c s ∧ A t' (text s).length (verseSpan (r.beside region origin t) index later).2
  controls : ∀ t prior index, sourceText (r.controls t prior index) = [] ∧ sourceFigs (r.controls t prior index) = []

/-- `Aligned` as an invariant: the table gives the next index the length. -/
def alignedInv {σ : Type} (first : σ → Nat → Nat) (t : σ) (n : Nat) (l : List Nat) : Prop :=
  ∀ j, l.head? = some j → first t j = n

/-- `RunCountsT` is `RunInvT` for `Aligned`, so `RunInvT` only weakens it. -/
theorem runCountsT_inv {σ : Type} (e : Env) (r : RunAtT σ) (hc : RunCountsT e r) : RunInvT e r (alignedInv r.first) :=
  { paragraph := fun region origin t index later c s ha => hc.paragraph region origin t index later c s (ha index rfl),
    next := fun region origin t index later c s n ha => hc.next region origin t index later c s n (ha index rfl),
    verses := fun region origin t index later c t' s ha => hc.verses region origin t index later c t' s (ha index rfl),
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
          hr (hc.paragraph region _) (hc.next region _) (hc.verses region _) job r.table anchored _ t1 placed al hpl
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
table and the indices (`call`).  The paragraph is `partsC` with the breaker
of `causalFreeFlow`, carrying the lines and breaks it committed, and the
table it hands on is the table with the value `combine` makes of the trial
that ends it (its cursor, the lines and breaks committed before its part and
its item) stored at the paragraph (`adjustBeside`), as `updated` in
`parts`. -/

/-- What one call of `paragraph` reads besides the table and the keys:
    `part at' b start` is the lines and the breaks of the part composed at
    the cursor `at'` after `b` lines from the item `start`, `compose` its
    rows, and `combine at' committed breaks start` the value stored for the
    trial with the lines and breaks `committed` and `breaks` before it. -/
structure PartsCall (α : Type) where
  compose : St → Nat → Nat → List (Line × Nat)
  part : St → Nat → Nat → List Line × List Nat
  combine : St → List Line → List Nat → Nat → α → α
  afterUnits : St → Nat → Nat → List Nat
  items : Nat
  lastWanted : Nat
  follows : St → Bool
  hold : St → St
  keep : Keep

/-- What a call's values and rows have: the value stored has the lines
    committed and the rows of the part (`combined`), and the part has a line
    for each row. -/
def PartsCall.Sized {α : Type} (size : α → Nat) (p : PartsCall α) : Prop :=
  (∀ at' cl br start v, size (p.combine at' cl br start v) = cl.length + (p.compose at' cl.length start).length) ∧
    ∀ at' b start, (p.compose at' b start).length ≤ (p.part at' b start).1.length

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

/-- The arguments of `parts` for the key `index` at the table `t`, with the
    breaker reading the table as it is: `engineBreaker_change` shows the
    breaker gives the same lines whatever value it stores for the
    paragraph. -/
def EngineRun.args {α : Type} (r : EngineRun α) (region : Region) (origin : Int) (t : Nat → Option α) (index : Nat)
    (later : List Nat) : PartsArgs α :=
  { compose := (r.call region origin t index later).compose, combine := fun _ _ _ v => v,
    body := t, current := r.current, count := r.count, owner := r.owner, size := r.size, units := r.units,
    afterUnits := (r.call region origin t index later).afterUnits, before := keysBefore (r.keys t) index,
    after := keysAfter (r.keys t) index, next := r.next, items := (r.call region origin t index later).items,
    lastWanted := (r.call region origin t index later).lastWanted, follows := (r.call region origin t index later).follows,
    hold := (r.call region origin t index later).hold, keep := (r.call region origin t index later).keep }

/-- The first id of the key `j` in the table `t` (`bUnitFirsts t ! j`). -/
def EngineRun.first {α : Type} (r : EngineRun α) (t : Nat → Option α) (j : Nat) : Nat :=
  (besideFirst t r.current r.count r.size r.units [] (keysBefore (r.keys t) j) (keysAfter (r.keys t) j) j r.next).getD 0

/-- The breaker of `parts` in `causalFreeFlow` for the key `index`: the
    rows of the part, numbered from the paragraph's first id in the table
    with `combined` of the lines committed stored (`updated`) plus their
    number (`countBefore`). -/
def EngineRun.breaker {α : Type} (r : EngineRun α) (region : Region) (origin : Int) (t : Nat → Option α)
    (index : Nat) (later : List Nat) : St → List Line → List Nat → Nat → List (Line × Nat) :=
  fun at' cl br start =>
    engineBreaker (r.call region origin t index later).compose
      (fun _ _ _ => (r.call region origin t index later).combine at' cl br start) t r.current r.count r.size r.units
      (r.call region origin t index later).afterUnits (keysBefore (r.keys t) index) (keysAfter (r.keys t) index) index
      r.next at' cl.length start

/-- `partsC` of the call from the item 0 with no line committed (`parts
    Nothing initialKeep True 0 [] [] []`): the state and the trial that ends
    the paragraph. -/
def EngineRun.trial {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int) (t : Nat → Option α)
    (index : Nat) (later : List Nat) (c : St) : Except Failure ((St × (List Line × List Nat) × Nat) × St) :=
  partsC env region (r.breaker region origin t index later) (r.call region origin t index later).part
    (r.call region origin t index later).items (r.call region origin t index later).lastWanted
    (r.call region origin t index later).follows (r.call region origin t index later).hold none
    (r.call region origin t index later).keep true 0 [] [] c

/-- golem-typeset's `paragraph`. -/
def EngineRun.paragraph {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) : Except Failure St :=
  (r.trial env region origin t index later c).map (·.2)

/-- The table `paragraph` hands on: the value of the trial that ends it,
    with the lines and breaks committed before its part, stored at the
    paragraph. -/
def EngineRun.table {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) : Nat → Option α :=
  match r.trial env region origin t index later c with
  | .ok ((at', (cl, br), start), _) => adjustBeside ((r.call region origin t index later).combine at' cl br start) index t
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
  size : ∀ region origin t index later, (r.call region origin t index later).Sized r.size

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

/-- The `partsK` of the arguments: `parts` with the breaker reading the
    table as it is, returning the number of the lines committed. -/
def EngineRun.trialK {α : Type} (r : EngineRun α) (env : Env) (region : Region) (origin : Int) (t : Nat → Option α)
    (index : Nat) (later : List Nat) (c : St) : Except Failure ((St × Nat × Nat) × St) :=
  let a := r.args region origin t index later
  partsK env region (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits
    a.before a.after index a.next) a.items a.lastWanted a.follows a.hold none a.keep true 0 0 c

/-- Where the arguments keep `Owned`, the trial carrying the lines committed
    is `partsK` with their number: the breaker reads the lines committed only
    through their number, and the part has a line for each row. -/
theorem engine_trial_partsK {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (ho : Owned (r.args region origin t index later) index)
    (c : St) : (r.trial env region origin t index later c).map projC = r.trialK env region origin t index later c :=
  partsC_partsK env region _ _ _ _ _ _ _
    (fun a cl br st => engineBreaker_change _ _ _ _ _ _ _ _ _ _ _ _ _ _ ho.typed ho.figure ho.earlier ho.selected
      a cl.length st)
    (fun a b st => by
      simp only [engineBreaker]
      rw [renumber_length]
      exact (ok.size region origin t index later).2 a b st)
    none _ true 0 [] [] c

/-- Where the arguments keep `Owned`, golem-typeset's paragraph is
    `PartsArgs.run` of them. -/
theorem engine_paragraph_run {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (ho : Owned (r.args region origin t index later) index)
    (c : St) : r.paragraph env region origin t index later c = (r.args region origin t index later).run env region index c := by
  have hp := partsK_parts env region (engineBreaker (r.args region origin t index later).compose
    (r.args region origin t index later).combine t r.current r.count r.size r.units
    (r.args region origin t index later).afterUnits (keysBefore (r.keys t) index) (keysAfter (r.keys t) index) index
    r.next) (r.args region origin t index later).items (r.args region origin t index later).lastWanted
    (r.args region origin t index later).follows (r.args region origin t index later).hold none
    (r.args region origin t index later).keep true 0 0 c
  have hk := engine_trial_partsK r ok env region origin t index later ho c
  show (r.trial env region origin t index later c).map (·.2) = _
  rw [show PartsArgs.run (r.args region origin t index later) env region index c = _ from (Eq.symm hp)]
  show _ = Except.map (·.2) (r.trialK env region origin t index later c)
  rw [← hk]
  cases r.trial env region origin t index later c <;> rfl

/-- A paragraph that ends ends a trial, whose lines committed are as many as
    `partsK` gives, and the table it hands on stores the value of that
    trial. -/
theorem engine_trial {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region) (origin : Int)
    (t : Nat → Option α) (index : Nat) (later : List Nat) (ho : Owned (r.args region origin t index later) index)
    (c s : St) (h : r.paragraph env region origin t index later c = .ok s) :
    ∃ at' cl br start, r.trial env region origin t index later c = .ok ((at', (cl, br), start), s) ∧
      r.trialK env region origin t index later c = .ok ((at', cl.length, start), s) ∧
      r.table env region origin t index later c =
        adjustBeside ((r.call region origin t index later).combine at' cl br start) index t := by
  have hk := engine_trial_partsK r ok env region origin t index later ho c
  cases ht : r.trial env region origin t index later c with
  | error f => simp only [EngineRun.paragraph, ht] at h; cases h
  | ok v =>
    obtain ⟨⟨at', ⟨cl, br⟩, start⟩, s'⟩ := v
    have e : s' = s := by simp only [EngineRun.paragraph, ht] at h; injection h
    subst e
    refine ⟨at', cl, br, start, rfl, ?_, ?_⟩
    · rw [← hk, ht]; rfl
    · simp only [EngineRun.table, ht]

/-- The field `paragraph` of `RunInvT` for golem-typeset's paragraph. -/
theorem root_adr0352_i5_engine_paragraph_inv {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region)
    (origin : Int) (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (hi : r.Inv t (text c).length (index :: later)) (h : r.paragraph env region origin t index later c = .ok s) :
    Counts c s := by
  obtain ⟨ho, _, _, hf⟩ := engine_inv_owned r ok region origin t _ index later hi
  rw [engine_paragraph_run r ok env region origin t index later ho c] at h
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
  obtain ⟨at', cl, br, start, _, hk, htab⟩ := engine_trial r ok env region origin t index later ho c s h
  rw [htab]
  have kept : r.keys (adjustBeside ((r.call region origin t index later).combine at' cl br start) index t) =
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
      after ho hafter hbody c at' cl.length start s
      ((r.call region origin t index (j :: after)).combine at' cl br start)
      (fun v => (ok.size region origin t index (j :: after)).1 at' cl br start v) hf hk
    rw [hb] at nx
    simp only [EngineRun.first, kept, sb, sa]
    exact nx

/-- `I5_runAtT_inv_steps` for golem-typeset's paragraph: the fields
    `paragraph` and `next` are theorems, and the premises left are those of
    the stanza (`verses`) and the controls, with the invariant of
    the table the run starts from (`h0`) and the figure's id (`ha`). -/
theorem root_adr0352_i5_engine_runAtT_steps {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (verses : ∀ region origin t index later c t' s, r.Inv t (text c).length (index :: later) →
      base.verses region origin t index later c = .ok (t', s) →
      Counts c s ∧ r.Inv t' (text s).length (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = [])
    (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (ha : base.ident = (text c).length + (sourceText base.pre).length)
    (h0 : r.Inv base.table (base.ident + 1) base.positions)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) :
    ∃ u, runPlacedT (r.runAtT e base) c u ∧ Step c s u.1 u.2 :=
  I5_runAtT_inv_steps inner hi e (r.runAtT e base) r.Inv
    { paragraph := fun region origin t index later c s ha h =>
        root_adr0352_i5_engine_paragraph_inv r ok e region origin t index later c s ha h,
      next := fun region origin t index later c s _ ha h _ =>
        root_adr0352_i5_engine_next_inv r ok e region origin t index later c s ha h,
      verses := verses, controls := controls } job c t s ha h0 h

/-! ### The loop and golem-typeset's paragraph, counting the ids placed

The theorems above with `idCount` in place of the length of the text. -/

/-- `I5_paragraphsT_inv` with `idCount`. -/
theorem I5_paragraphsT_invN {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (A : σ → Nat → List Nat → Prop)
    (hr : ∀ t prior index c rows s, p.ready t prior index c rows = .ok s → Step c s [] [])
    (hp : ∀ t index later c s, A t (idCount c) (index :: later) → p.paragraph t index later c = .ok s →
      CountsN c s)
    (hn : ∀ t index later c s n, A t (idCount c) (index :: later) → p.paragraph t index later c = .ok s →
      Step c s (ids (idCount c) n) [] → A (p.table t index later c) (idCount s) later)
    (hs : ∀ t index later c t' s, A t (idCount c) (index :: later) → p.verses t index later c = .ok (t', s) →
      CountsN c s ∧ A t' (idCount s) (verseSpan (p.beside t) index later).2)
    (prior : Nat) (t : σ) (cursor : St) (indices : List Nat) (t' : σ) (s : St)
    (ha : A t (idCount cursor) indices)
    (h : paragraphsT env region p prior t cursor indices = .ok (t', s)) : CountsN cursor s := by
  match indices with
  | [] =>
    simp only [paragraphsT, Except.ok.injEq, Prod.mk.injEq] at h
    rw [← h.2]; exact CountsN.refl _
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
            have hi' : A t (idCount ready) (index :: later) := by rw [idCount_of_step sr]; exact ha
            split at h
            · cases h
            · rename_i t1 next es
              obtain ⟨cn, an⟩ := hs t index later ready t1 next hi' es
              exact ((CountsN.ofStep sr).trans cn).trans
                (I5_paragraphsT_invN env region p A hr hp hn hs _ _ next _ t' s an h)
      · split at h
        · cases h
        · rename_i ready er
          have sr := hr _ _ _ _ _ _ er
          have hi' : A t (idCount ready) (index :: later) := by rw [idCount_of_step sr]; exact ha
          split at h
          · cases h
          · rename_i next en
            obtain ⟨n, sn⟩ := hp t index later ready next hi' en
            have an := hn t index later ready next n hi' en sn
            exact ((CountsN.ofStep sr).trans ⟨n, sn⟩).trans
              (I5_paragraphsT_invN env region p A hr hp hn hs index _ next later t' s an h)
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-- `RunInvT` with `idCount`. -/
structure RunInvTN {σ : Type} (e : Env) (r : RunAtT σ) (A : σ → Nat → List Nat → Prop) : Prop where
  paragraph : ∀ region origin t index later c s, A t (idCount c) (index :: later) →
    r.paragraph region origin t index later c = .ok s → CountsN c s
  next : ∀ region origin t index later c s n, A t (idCount c) (index :: later) →
    r.paragraph region origin t index later c = .ok s → Step c s (ids (idCount c) n) [] →
    A (r.next region origin t index later c) (idCount s) later
  verses : ∀ region origin t index later c t' s, A t (idCount c) (index :: later) →
    r.verses region origin t index later c = .ok (t', s) →
    CountsN c s ∧ A t' (idCount s) (verseSpan (r.beside region origin t) index later).2
  controls : ∀ t prior index, sourceText (r.controls t prior index) = [] ∧ sourceFigs (r.controls t prior index) = []

/-- `RunCountsTN` is `RunInvTN` for `AlignedN`. -/
theorem runCountsTN_inv {σ : Type} (e : Env) (r : RunAtT σ) (hc : RunCountsTN e r) :
    RunInvTN e r (alignedInv r.first) :=
  { paragraph := fun region origin t index later c s ha => hc.paragraph region origin t index later c s (ha index rfl),
    next := fun region origin t index later c s n ha => hc.next region origin t index later c s n (ha index rfl),
    verses := fun region origin t index later c t' s ha => hc.verses region origin t index later c t' s (ha index rfl),
    controls := hc.controls }

/-- `I5_runAtT_inv_steps` with `idCount`. -/
theorem I5_runAtT_inv_stepsN {σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env) (r : RunAtT σ)
    (A : σ → Nat → List Nat → Prop) (hc : RunInvTN e r A) (job : Nat) (c : St) (t : σ) (s : St)
    (ha : r.ident = idCount c + placedCount r.pre)
    (h0 : A r.table (r.ident + 1) r.positions)
    (h : runAtT inner e r job c = .ok (t, s)) : ∃ u, runPlacedTN r c u ∧ Step c s u.1 u.2 := by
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
        obtain ⟨s1, s2, la⟩ := idCount_anchored inner hi e r.pre r.ident r.extent c ready anchored region hready hbw
        have al : A r.table (idCount anchored) r.positions := by rw [la, ← ha]; exact h0
        have hr : ∀ t prior index c rows s,
            (engineParasT inner e r region (r.origin anchored region)).ready t prior index c rows = .ok s →
            Step c s [] [] := by
          intro t prior index c rows s h
          have st := step_prefixStep inner hi e _ _ c s h
          rw [(hc.controls t prior index).1, (hc.controls t prior index).2] at st
          exact st
        obtain ⟨n, s3⟩ := I5_paragraphsT_invN e region (engineParasT inner e r region (r.origin anchored region)) A
          hr (hc.paragraph region _) (hc.next region _) (hc.verses region _) job r.table anchored _ t1 placed al hpl
        have s4 := step_endWrap region placed
        rw [la] at s3
        exact ⟨_, ⟨n, rfl⟩, by simpa using ((s1.trans s2).trans s3).trans s4⟩

/-- `root_adr0352_i5_engine_paragraph_inv` with `idCount`. -/
theorem root_adr0352_i5_engine_paragraph_invN {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region)
    (origin : Int) (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (hi : r.Inv t (idCount c) (index :: later)) (h : r.paragraph env region origin t index later c = .ok s) :
    CountsN c s := by
  obtain ⟨ho, _, _, hf⟩ := engine_inv_owned r ok region origin t _ index later hi
  rw [engine_paragraph_run r ok env region origin t index later ho c] at h
  exact engine_paragraph_countsN env region _ index ho c s hf h

/-- `root_adr0352_i5_engine_next_inv` with `idCount`. -/
theorem root_adr0352_i5_engine_next_invN {α : Type} (r : EngineRun α) (ok : r.Ok) (env : Env) (region : Region)
    (origin : Int) (t : Nat → Option α) (index : Nat) (later : List Nat) (c s : St)
    (hi : r.Inv t (idCount c) (index :: later)) (h : r.paragraph env region origin t index later c = .ok s) :
    r.Inv (r.table env region origin t index later c) (idCount s) later := by
  obtain ⟨ho, hafter, hbody, hf⟩ := engine_inv_owned r ok region origin t _ index later hi
  obtain ⟨typed, before, keys, _⟩ := hi
  obtain ⟨at', cl, br, start, _, hk, htab⟩ := engine_trial r ok env region origin t index later ho c s h
  rw [htab]
  have kept : r.keys (adjustBeside ((r.call region origin t index later).combine at' cl br start) index t) =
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
    have nx := root_adr0352_i5_engine_paragraph_nextN env region (r.args region origin t index (j :: after)) index j
      after ho hafter hbody c at' cl.length start s
      ((r.call region origin t index (j :: after)).combine at' cl br start)
      (fun v => (ok.size region origin t index (j :: after)).1 at' cl br start v) hf hk
    rw [hb] at nx
    simp only [EngineRun.first, kept, sb, sa]
    exact nx

/-- `root_adr0352_i5_engine_runAtT_steps` with `idCount`. -/
theorem root_adr0352_i5_engine_runAtT_stepsN {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (verses : ∀ region origin t index later c t' s, r.Inv t (idCount c) (index :: later) →
      base.verses region origin t index later c = .ok (t', s) →
      CountsN c s ∧ r.Inv t' (idCount s) (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = [])
    (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (ha : base.ident = idCount c + placedCount base.pre)
    (h0 : r.Inv base.table (base.ident + 1) base.positions)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) :
    ∃ u, runPlacedTN (r.runAtT e base) c u ∧ Step c s u.1 u.2 :=
  I5_runAtT_inv_stepsN inner hi e (r.runAtT e base) r.Inv
    { paragraph := fun region origin t index later c s ha h =>
        root_adr0352_i5_engine_paragraph_invN r ok e region origin t index later c s ha h,
      next := fun region origin t index later c s _ ha h _ =>
        root_adr0352_i5_engine_next_invN r ok e region origin t index later c s ha h,
      verses := verses, controls := controls } job c t s ha h0 h

end JobsRunsNext
