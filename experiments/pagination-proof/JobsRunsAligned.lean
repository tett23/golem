/- Root ADR 0352: the field `paragraph` of `JobsRuns.RunCounts` for the
   paragraphs beside a figure in golem-typeset's `causalFreeFlow`, whose
   lines are numbered from the table `built` the loop `paragraphs` hands on,
   not from the cursor. -/
import JobsRuns
import PartsFirstIds

namespace JobsRunsAligned
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds

/-! ### The loop over the paragraphs, with the table it hands on

golem-typeset's `paragraphs` takes the table `built` and hands the next
paragraph the table `paragraph` or `stanza` returns (`nextBuilt`).  `ParasT`
gives what the loop reads as functions of that table `σ`; `table t index
later at` is the table the paragraph starting at `index` returns from the
cursor `at`, and `verses t index later at` the table and the cursor the
stanza starting at `index` returns (`stanza` hands on the table of the
verse lines it placed, `chosenBuilt`). -/

/-- What `paragraphs` reads, at each table. -/
structure ParasT (σ : Type) where
  preliminary : σ → Nat → Nat → St → Except Failure St
  ready : σ → Nat → Nat → St → List (List Line) → Except Failure St
  orig : σ → Nat → List Line
  paragraph : σ → Nat → List Nat → St → Except Failure St
  beside : σ → Beside
  verses : σ → Nat → List Nat → St → Except Failure (σ × St)
  table : σ → Nat → List Nat → St → σ

/-- What `paragraphs` reads at the table `t`, as `Paras`. -/
def ParasT.at {σ : Type} (p : ParasT σ) (t : σ) : Paras :=
  { preliminary := p.preliminary t, ready := p.ready t, orig := p.orig t, paragraph := p.paragraph t }

/-- `paragraphs` of `causalFreeFlow` with the table: each paragraph or stanza
    reads the table the one before it returned (`nextBuilt`), and the loop
    returns the last table with the cursor. -/
def paragraphsT {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (prior : Nat) (t : σ) (cursor : St)
    (indices : List Nat) : Except Failure (σ × St) :=
  match indices with
  | [] => .ok (t, cursor)
  | index :: later =>
    match p.preliminary t prior index cursor with
    | .error e => .error e
    | .ok pre =>
      if (p.beside t).isStanza index then
        match tryVerses env region (p.beside t) pre (verseSpan (p.beside t) index later).1 with
        | .error e => .error e
        | .ok trials =>
          match p.ready t prior index cursor
              (verseRows (p.beside t) (p.at t) (pre :: trials).dropLast (verseSpan (p.beside t) index later).1) with
          | .error e => .error e
          | .ok ready =>
            match p.verses t index later ready with
            | .error e => .error e
            | .ok (t', next) =>
              paragraphsT env region p (((verseSpan (p.beside t) index later).1.getLast?).getD index)
                t' next (verseSpan (p.beside t) index later).2
      else
        match p.ready t prior index cursor [(p.beside t).compose pre index] with
        | .error e => .error e
        | .ok ready =>
          match p.paragraph t index later ready with
          | .error e => .error e
          | .ok next => paragraphsT env region p index (p.table t index later ready) next later
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-! ### Lines numbered from the table

golem-typeset numbers the lines of a paragraph beside a figure from its first
id in the table (`bUnitFirsts`), whatever the cursor.  So a paragraph adds
lines numbered on from the text at its cursor only where the table agrees
with the cursor there (`Aligned`): the first id of the next paragraph is the
number of lines and figures' ids placed. -/

/-- The table `t` gives the next of `indices` the first id the text at `c`
    numbers on from. -/
def Aligned {σ : Type} (first : σ → Nat → Nat) (t : σ) (c : St) (indices : List Nat) : Prop :=
  ∀ j, indices.head? = some j → first t j = (text c).length

theorem text_of_step {c s : St} (h : Step c s [] []) : (text s).length = (text c).length := by
  rw [h.1, List.append_nil]

/-- `paragraphs` with the table adds lines numbered on from the text at its
    cursor, when the table agrees with the cursor at the start (`Aligned`),
    a paragraph adds lines so from a cursor its table agrees with, and each
    paragraph or stanza returns a table that agrees with the cursor it
    leaves for the next one (`hn`, `hs`); a stanza adds lines so from a
    cursor its table agrees with (`hs`). -/
theorem I5_paragraphsT_counts {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (first : σ → Nat → Nat)
    (hr : ∀ t prior index c rows s, p.ready t prior index c rows = .ok s → Step c s [] [])
    (hp : ∀ t index later c s, first t index = (text c).length → p.paragraph t index later c = .ok s → Counts c s)
    (hn : ∀ t index later c s n, first t index = (text c).length → p.paragraph t index later c = .ok s →
      Step c s (ids (text c).length n) [] → Aligned first (p.table t index later c) s later)
    (hs : ∀ t index later c t' s, first t index = (text c).length → p.verses t index later c = .ok (t', s) →
      Counts c s ∧ Aligned first t' s (verseSpan (p.beside t) index later).2)
    (prior : Nat) (t : σ) (cursor : St) (indices : List Nat) (t' : σ) (s : St)
    (ha : Aligned first t cursor indices)
    (h : paragraphsT env region p prior t cursor indices = .ok (t', s)) : Counts cursor s := by
  match indices with
  | [] =>
    simp only [paragraphsT, Except.ok.injEq, Prod.mk.injEq] at h
    rw [← h.2]; exact Counts.refl _
  | index :: later =>
    have hi : first t index = (text cursor).length := ha index rfl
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
            have hi' : first t index = (text ready).length := by rw [text_of_step sr]; exact hi
            split at h
            · cases h
            · rename_i t1 next es
              obtain ⟨cn, an⟩ := hs t index later ready t1 next hi' es
              exact ((Counts.ofStep sr).trans cn).trans
                (I5_paragraphsT_counts env region p first hr hp hn hs _ _ next _ t' s an h)
      · split at h
        · cases h
        · rename_i ready er
          have sr := hr _ _ _ _ _ _ er
          have hi' : first t index = (text ready).length := by rw [text_of_step sr]; exact hi
          split at h
          · cases h
          · rename_i next en
            obtain ⟨n, sn⟩ := hp t index later ready next hi' en
            have an := hn t index later ready next n hi' en sn
            exact ((Counts.ofStep sr).trans ⟨n, sn⟩).trans
              (I5_paragraphsT_counts env region p first hr hp hn hs index _ next later t' s an h)
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-! ### The paragraph of golem-typeset, numbered from the table

`paragraph` of `causalFreeFlow` is `parts` from the item 0 with no line
committed, its breaker `engineBreaker` numbering from the paragraph's first
id in the table.  Where that id is the length of the text at the cursor, it
adds lines numbered on from that text. -/

/-- What `paragraph` reads for one paragraph `target` at one table: the
    arguments of `engineBreaker` and of `parts`. -/
structure PartsArgs (α : Type) where
  compose : St → Nat → Nat → List (Line × Nat)
  combine : St → Nat → Nat → α → α
  body : Nat → Option α
  current : Nat → Option Kind
  count : Nat
  owner : Nat
  size : α → Nat
  units : List (Nat × Option Nat)
  afterUnits : St → Nat → Nat → List Nat
  before : List Nat
  after : List Nat
  next : Nat
  items : Nat
  lastWanted : Nat
  follows : St → Bool
  hold : St → St
  keep : Keep

/-- `paragraph`: `parts Nothing initialKeep True 0 [] ...` with the breaker
    of `causalFreeFlow`. -/
def PartsArgs.run {α : Type} (a : PartsArgs α) (env : Env) (region : Region) (target : Nat) (c : St) :
    Except Failure St :=
  parts env region (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits
    a.before a.after target a.next) a.items a.lastWanted a.follows a.hold none a.keep true 0 0 c

/-- The paragraph's first id in the table the breaker reads
    (`bUnitFirsts built ! index`). -/
def PartsArgs.first {α : Type} (a : PartsArgs α) (target : Nat) : Nat :=
  (besideFirst a.body a.current a.count a.size a.units [] a.before a.after target a.next).getD 0

/-- The premises `root_adr0352_i5_engine_parts_lines` keeps: the ownership
    of the keys and the empty hold. -/
structure Owned {α : Type} (a : PartsArgs α) (target : Nat) : Prop where
  typed : ∀ k, (a.body k).isSome = true → a.current k = some .paragraph
  figure : a.current a.owner = some .figure
  earlier : ∀ fixed prior, (fixed, some prior) ∈ a.units → prior < a.owner
  selected : candidateKeys a.body a.current a.owner a.count = a.before ++ target :: a.after
  hold : ∀ s, Step s (a.hold s) [] []

/-- The paragraph of golem-typeset adds lines numbered on from the text at a
    cursor whose text is as long as its first id in the table. -/
theorem engine_paragraph_counts {α : Type} (env : Env) (region : Region) (a : PartsArgs α) (target : Nat)
    (ho : Owned a target) (c s : St) (hf : a.first target = (text c).length)
    (h : a.run env region target c = .ok s) : Counts c s := by
  obtain ⟨n, st⟩ := root_adr0352_i5_engine_parts_lines env region a.compose a.combine a.body a.current a.count
    a.owner a.size a.units a.afterUnits a.before a.after target a.next a.items a.lastWanted a.follows a.hold
    ho.typed ho.figure ho.earlier ho.selected ho.hold none a.keep true 0 0 c s h
  refine ⟨n, ?_⟩
  simp only [PartsArgs.first] at hf
  rw [Nat.add_zero, hf] at st
  exact st

/-! ### The run of a figure, with the table

`RunAtT` is `JobsRuns.RunAt` with the table: `table` is `built` when the run
starts, `first` the first ids it gives (`bUnitFirsts`), `next` the table a
paragraph returns, and `verses` the table and the cursor a stanza returns. -/

structure RunAtT (σ : Type) where
  pre : List Flow
  ident : Nat
  extent : Int
  origin : St → Region → Int
  positions : List Nat
  table : σ
  first : σ → Nat → Nat
  beside : Region → Int → σ → Beside
  verses : Region → Int → σ → Nat → List Nat → St → Except Failure (σ × St)
  controls : σ → Nat → Nat → List Flow
  ahead : σ → Nat → List (List Line) → List Flow
  orig : σ → Nat → List Line
  paragraph : Region → Int → σ → Nat → List Nat → St → Except Failure St
  next : Region → Int → σ → Nat → List Nat → St → σ

/-- `engineParas` with the table. -/
def engineParasT {σ : Type} (inner : Inner) (e : Env) (r : RunAtT σ) (region : Region) (origin : Int) : ParasT σ :=
  { preliminary := fun t prior index at' => placeAll inner e at' (r.controls t prior index),
    ready := fun t prior index at' rows => prefixStep inner e at' (r.ahead t index rows) (r.controls t prior index),
    orig := r.orig,
    paragraph := r.paragraph region origin,
    beside := r.beside region origin,
    verses := r.verses region origin,
    table := r.next region origin }

/-- `runJob` of `causalFreeFlow` with the table: the paragraphs beside the
    figure start from `built` (`table`), and the run returns the table the
    last of them returned (`placedBuilt`). -/
def runAtT {σ : Type} (inner : Inner) (e : Env) (r : RunAtT σ) (job : Nat) (at' : St) : Except Failure (σ × St) :=
  match prefixStep inner e at' [.wrapped r.ident r.extent []] r.pre with
  | .error f => .error f
  | .ok ready =>
    match beginWrap e ready r.ident r.extent with
    | .error f => .error f
    | .ok (anchored, region) =>
      match paragraphsT e region (engineParasT inner e r region (r.origin anchored region)) job r.table anchored
          r.positions with
      | .error f => .error f
      | .ok (t, placed) => .ok (t, endWrap region placed)

/-- The premises of `I5_paragraphsT_counts` for the paragraphs beside the
    figure.  `paragraph` asks only for a cursor its table agrees with;
    `next` asks that the table a paragraph returns agree with the cursor it
    leaves, and `verses` that a stanza from a cursor its table agrees with
    add lines numbered on from it and return a table that agrees with the
    cursor it leaves.  `controls` is that of `RunCounts`. -/
structure RunCountsT {σ : Type} (e : Env) (r : RunAtT σ) : Prop where
  paragraph : ∀ region origin t index later c s, r.first t index = (text c).length →
    r.paragraph region origin t index later c = .ok s → Counts c s
  next : ∀ region origin t index later c s n, r.first t index = (text c).length →
    r.paragraph region origin t index later c = .ok s → Step c s (ids (text c).length n) [] →
    Aligned r.first (r.next region origin t index later c) s later
  verses : ∀ region origin t index later c t' s, r.first t index = (text c).length →
    r.verses region origin t index later c = .ok (t', s) →
    Counts c s ∧ Aligned r.first t' s (verseSpan (r.beside region origin t) index later).2
  controls : ∀ t prior index, sourceText (r.controls t prior index) = [] ∧ sourceFigs (r.controls t prior index) = []

/-- What a run from `c` places, as `runPlaced`. -/
def runPlacedT {σ : Type} (r : RunAtT σ) (c : St) (u : List Nat × List Nat) : Prop :=
  ∃ n, u = (sourceText r.pre ++ [r.ident] ++ ids ((text c).length + (sourceText r.pre).length + 1) n, sourceFigs r.pre)

/-- `I5_runAt_steps` with the table: where the figure's id is the number of
    lines and figures' ids placed before it (`ha`) and the table gives the
    first paragraph beside it the next id (`h0`), a run places the lines and
    figures of the prefix in order, the figure's id, then lines numbered on
    from the text placed. -/
theorem I5_runAtT_steps {σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env) (r : RunAtT σ)
    (hc : RunCountsT e r) (job : Nat) (c : St) (t : σ) (s : St)
    (ha : r.ident = (text c).length + (sourceText r.pre).length)
    (h0 : ∀ j, r.positions.head? = some j → r.first r.table j = r.ident + 1)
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
        have al : Aligned r.first r.table anchored r.positions := by
          intro j hj; rw [h0 j hj, la, ha]
        have hr : ∀ t prior index c rows s,
            (engineParasT inner e r region (r.origin anchored region)).ready t prior index c rows = .ok s →
            Step c s [] [] := by
          intro t prior index c rows s h
          have st := step_prefixStep inner hi e _ _ c s h
          rw [(hc.controls t prior index).1, (hc.controls t prior index).2] at st
          exact st
        obtain ⟨n, s3⟩ := I5_paragraphsT_counts e region (engineParasT inner e r region (r.origin anchored region)) r.first
          hr (hc.paragraph region _) (hc.next region _) (hc.verses region _)
          job r.table anchored _ t1 placed al hpl
        have s4 := step_endWrap region placed
        rw [la] at s3
        exact ⟨_, ⟨n, rfl⟩, by simpa using ((s1.trans s2).trans s3).trans s4⟩

/-- The field `paragraph` of `RunCountsT` for golem-typeset's paragraph: the
    run of `parts` with `engineBreaker`, whose first id is the table's,
    under the premises `root_adr0352_i5_engine_parts_lines` keeps. -/
theorem engine_paragraph_field {σ α : Type} (env : Env) (first : σ → Nat → Nat)
    (args : Region → Int → σ → Nat → List Nat → PartsArgs α)
    (ho : ∀ region origin t index later, Owned (args region origin t index later) index)
    (hfirst : ∀ region origin t index later, (args region origin t index later).first index = first t index) :
    ∀ region origin t index later c s, first t index = (text c).length →
      (args region origin t index later).run env region index c = .ok s → Counts c s := by
  intro region origin t index later c s hf h
  exact engine_paragraph_counts env region _ index (ho region origin t index later) c s
    (by rw [hfirst]; exact hf) h

/-! ### Counting the ids placed

golem-typeset gives each unit its ids from the next id `nuNext`, which
counts every id a unit takes: those of its lines, and that of a figure that
is not wrapped.  A cursor has the ids of the lines in its text and those of
the figures in its figures, so the number of ids placed at a cursor is the
length of the two together (`idCount`), not of the text alone.  The ids of a
heading's lines after the first are in neither.  The theorems below are
those above with `idCount` in place of the length of the text. -/

/-- The number of ids placed at a cursor: its lines' and its figures'. -/
def idCount (st : St) : Nat := (text st).length + (figs st).length

/-- The number of ids the flows place: their lines' and their figures'. -/
def placedCount (l : List Flow) : Nat := (sourceText l).length + (sourceFigs l).length

theorem idCount_step {c s : St} {t g : List Nat} (h : Step c s t g) :
    idCount s = idCount c + t.length + g.length := by
  simp only [idCount, h.1, h.2, List.length_append]; omega

theorem idCount_of_step {c s : St} (h : Step c s [] []) : idCount s = idCount c := by
  rw [idCount_step h]; rfl

/-- From `c` to `s`, lines numbered on from the ids placed at `c` are added,
    and no figures. -/
def CountsN (c s : St) : Prop := ∃ n, Step c s (ids (idCount c) n) []

theorem CountsN.ofStep {c s : St} (h : Step c s [] []) : CountsN c s := ⟨0, by simpa [ids] using h⟩

theorem CountsN.refl (c : St) : CountsN c c := CountsN.ofStep (Step.refl c)

theorem CountsN.trans {a b c : St} (h : CountsN a b) (h' : CountsN b c) : CountsN a c := by
  obtain ⟨n, s⟩ := h
  obtain ⟨n', s'⟩ := h'
  have lb : idCount b = idCount a + n := by rw [idCount_step s, ids_length]; rfl
  rw [lb] at s'
  exact ⟨n + n', by simpa [ids_append] using s.trans s'⟩

/-- `Aligned` with `idCount`. -/
def AlignedN {σ : Type} (first : σ → Nat → Nat) (t : σ) (c : St) (indices : List Nat) : Prop :=
  ∀ j, indices.head? = some j → first t j = idCount c

/-- `I5_paragraphsT_counts` with `idCount`. -/
theorem I5_paragraphsT_countsN {σ : Type} (env : Env) (region : Region) (p : ParasT σ) (first : σ → Nat → Nat)
    (hr : ∀ t prior index c rows s, p.ready t prior index c rows = .ok s → Step c s [] [])
    (hp : ∀ t index later c s, first t index = idCount c → p.paragraph t index later c = .ok s → CountsN c s)
    (hn : ∀ t index later c s n, first t index = idCount c → p.paragraph t index later c = .ok s →
      Step c s (ids (idCount c) n) [] → AlignedN first (p.table t index later c) s later)
    (hs : ∀ t index later c t' s, first t index = idCount c → p.verses t index later c = .ok (t', s) →
      CountsN c s ∧ AlignedN first t' s (verseSpan (p.beside t) index later).2)
    (prior : Nat) (t : σ) (cursor : St) (indices : List Nat) (t' : σ) (s : St)
    (ha : AlignedN first t cursor indices)
    (h : paragraphsT env region p prior t cursor indices = .ok (t', s)) : CountsN cursor s := by
  match indices with
  | [] =>
    simp only [paragraphsT, Except.ok.injEq, Prod.mk.injEq] at h
    rw [← h.2]; exact CountsN.refl _
  | index :: later =>
    have hi : first t index = idCount cursor := ha index rfl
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
            have hi' : first t index = idCount ready := by rw [idCount_of_step sr]; exact hi
            split at h
            · cases h
            · rename_i t1 next es
              obtain ⟨cn, an⟩ := hs t index later ready t1 next hi' es
              exact ((CountsN.ofStep sr).trans cn).trans
                (I5_paragraphsT_countsN env region p first hr hp hn hs _ _ next _ t' s an h)
      · split at h
        · cases h
        · rename_i ready er
          have sr := hr _ _ _ _ _ _ er
          have hi' : first t index = idCount ready := by rw [idCount_of_step sr]; exact hi
          split at h
          · cases h
          · rename_i next en
            obtain ⟨n, sn⟩ := hp t index later ready next hi' en
            have an := hn t index later ready next n hi' en sn
            exact ((CountsN.ofStep sr).trans ⟨n, sn⟩).trans
              (I5_paragraphsT_countsN env region p first hr hp hn hs index _ next later t' s an h)
termination_by indices.length
decreasing_by
  all_goals simp_wf
  all_goals (have := verseSpan_after (p.beside t) index later; omega)

/-- `engine_paragraph_counts` with `idCount`: the paragraph adds lines
    numbered on from the ids placed at a cursor where as many ids are placed
    as its first id in the table. -/
theorem engine_paragraph_countsN {α : Type} (env : Env) (region : Region) (a : PartsArgs α) (target : Nat)
    (ho : Owned a target) (c s : St) (hf : a.first target = idCount c)
    (h : a.run env region target c = .ok s) : CountsN c s := by
  obtain ⟨n, st⟩ := root_adr0352_i5_engine_parts_lines env region a.compose a.combine a.body a.current a.count
    a.owner a.size a.units a.afterUnits a.before a.after target a.next a.items a.lastWanted a.follows a.hold
    ho.typed ho.figure ho.earlier ho.selected ho.hold none a.keep true 0 0 c s h
  refine ⟨n, ?_⟩
  simp only [PartsArgs.first] at hf
  rw [Nat.add_zero, hf] at st
  exact st

/-- `RunCountsT` with `idCount`. -/
structure RunCountsTN {σ : Type} (e : Env) (r : RunAtT σ) : Prop where
  paragraph : ∀ region origin t index later c s, r.first t index = idCount c →
    r.paragraph region origin t index later c = .ok s → CountsN c s
  next : ∀ region origin t index later c s n, r.first t index = idCount c →
    r.paragraph region origin t index later c = .ok s → Step c s (ids (idCount c) n) [] →
    AlignedN r.first (r.next region origin t index later c) s later
  verses : ∀ region origin t index later c t' s, r.first t index = idCount c →
    r.verses region origin t index later c = .ok (t', s) →
    CountsN c s ∧ AlignedN r.first t' s (verseSpan (r.beside region origin t) index later).2
  controls : ∀ t prior index, sourceText (r.controls t prior index) = [] ∧ sourceFigs (r.controls t prior index) = []

/-- `runPlacedT` with `idCount`: the lines beside the figure are numbered on
    from the ids placed at `c`, those of the prefix and the figure's. -/
def runPlacedTN {σ : Type} (r : RunAtT σ) (c : St) (u : List Nat × List Nat) : Prop :=
  ∃ n, u = (sourceText r.pre ++ [r.ident] ++ ids (idCount c + placedCount r.pre + 1) n, sourceFigs r.pre)

/-- The ids placed after the prefix and the figure: from `c`, the prefix
    places its lines and figures and the figure its id. -/
theorem idCount_anchored (inner : Inner) (hi : InnerOk inner) (e : Env) (pre : List Flow) (ident : Nat) (extent : Int)
    (c ready : St) (anchored : St) (region : Region)
    (hready : prefixStep inner e c [.wrapped ident extent []] pre = .ok ready)
    (hbw : beginWrap e ready ident extent = .ok (anchored, region)) :
    Step c ready (sourceText pre) (sourceFigs pre) ∧ Step ready anchored [ident] [] ∧
      idCount anchored = idCount c + placedCount pre + 1 := by
  have s1 := step_prefixStep inner hi e _ _ c ready hready
  have s2 := CausalBoundary.step_beginWrap e ready _ _ _ hbw
  refine ⟨s1, s2, ?_⟩
  rw [idCount_step s2, idCount_step s1]
  simp only [placedCount, List.length_cons, List.length_nil]
  omega

/-- `I5_runAtT_steps` with `idCount`: where the figure's id is the number of
    ids placed before it (`ha`) and the table gives the first paragraph
    beside it the next id (`h0`), a run places the lines and figures of the
    prefix in order, the figure's id, then lines numbered on from the ids
    placed. -/
theorem I5_runAtT_stepsN {σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env) (r : RunAtT σ)
    (hc : RunCountsTN e r) (job : Nat) (c : St) (t : σ) (s : St)
    (ha : r.ident = idCount c + placedCount r.pre)
    (h0 : ∀ j, r.positions.head? = some j → r.first r.table j = r.ident + 1)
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
        have al : AlignedN r.first r.table anchored r.positions := by
          intro j hj; rw [h0 j hj, la, ha]
        have hr : ∀ t prior index c rows s,
            (engineParasT inner e r region (r.origin anchored region)).ready t prior index c rows = .ok s →
            Step c s [] [] := by
          intro t prior index c rows s h
          have st := step_prefixStep inner hi e _ _ c s h
          rw [(hc.controls t prior index).1, (hc.controls t prior index).2] at st
          exact st
        obtain ⟨n, s3⟩ := I5_paragraphsT_countsN e region (engineParasT inner e r region (r.origin anchored region))
          r.first hr (hc.paragraph region _) (hc.next region _) (hc.verses region _)
          job r.table anchored _ t1 placed al hpl
        have s4 := step_endWrap region placed
        rw [la] at s3
        exact ⟨_, ⟨n, rfl⟩, by simpa using ((s1.trans s2).trans s3).trans s4⟩

/-- `engine_paragraph_field` with `idCount`. -/
theorem engine_paragraph_fieldN {σ α : Type} (env : Env) (first : σ → Nat → Nat)
    (args : Region → Int → σ → Nat → List Nat → PartsArgs α)
    (ho : ∀ region origin t index later, Owned (args region origin t index later) index)
    (hfirst : ∀ region origin t index later, (args region origin t index later).first index = first t index) :
    ∀ region origin t index later c s, first t index = idCount c →
      (args region origin t index later).run env region index c = .ok s → CountsN c s := by
  intro region origin t index later c s hf h
  exact engine_paragraph_countsN env region _ index (ho region origin t index later) c s
    (by rw [hfirst]; exact hf) h

end JobsRunsAligned
