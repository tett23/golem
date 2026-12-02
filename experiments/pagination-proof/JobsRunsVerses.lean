/- Root ADR 0352: the stanza beside a figure as golem-typeset's
   causalFreeFlow gives it, with the table it hands on.  `tryVerses`
   numbers each verse line from its first id in the table the verse lines
   before it left (`bUnitFirsts updated`), and `stanza` returns the table of
   the verse lines it placed (`chosenBuilt`).  So the stanza adds lines
   numbered on from the text at its cursor only where its table agrees with
   the cursor, and the premise `verses` of
   `root_adr0352_i5_flow_jobsFromT_base` is a theorem. -/
import JobsRunsBase

namespace JobsRunsVerses
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase

/-! ### The stanza with the table

`VerseArgs` is what `tryVerses` and `stanza` read as functions of the table
`σ`: `beside t` the verse lines composed at the table `t`, `follows t` the
probe `probeNext` at `t`, `update t at i` the table `updated` after the verse
line `i` composed at the cursor `at`, and `fallback t i later at` the table
and the cursor `paragraph` returns for the verse line `i`. -/

/-- What `tryVerses` and `stanza` read, at each table. -/
structure VerseArgs (σ : Type) where
  beside : σ → Beside
  follows : σ → Nat → List Nat → St → Nat → Except Failure (Nat × Bool × Bool)
  update : σ → St → Nat → σ
  fallback : σ → Nat → List Nat → St → Except Failure (σ × St)

/-- `tryVerses` of `causalFreeFlow` with the table: each verse line is
    composed at the table the verse lines before it left, and each trial
    keeps that table updated with the verse line (`(updated, placed)`). -/
def tryVersesT {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (t : σ) (cursor : St) :
    List Nat → Except Failure (List (σ × St))
  | [] => .ok []
  | index :: later =>
    match trialWrap env region none ⟨1, 1, false⟩ true cursor ((v.beside t).compose cursor index) with
    | .error e => .error e
    | .ok (.placed count placed _) =>
      if count = ((v.beside t).compose cursor index).length ∧ placed.page = cursor.page ∧
          placed.column = cursor.column then
        match tryVersesT env region v (v.update t cursor index) placed later with
        | .error e => .error e
        | .ok rest => .ok ((v.update t cursor index, placed) :: rest)
      else .ok []
    | .ok (.moved _ _) => .ok []

/- `stanza` of `causalFreeFlow` and its `accept`, with the table: the
   stanza starts from the table `t` (`built`), `accept count` returns the
   table of the `count`-th trial (`chosenBuilt`) or hands it to the stanza
   of the verse lines left, a move keeps the table, and the fallback hands
   on the table `paragraph` returns.  They stop as `stanza` and `accept` of
   `PhysicalPagination` do. -/
set_option linter.unusedVariables false in
mutual
def stanzaT {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (later : List Nat) (keep : Keep)
    (isStart : Bool) (t : σ) (cursor : St) (indices : List Nat) : Except Failure (σ × St) :=
  match indices with
  | [] => .ok (t, checkWaits cursor)
  | firstIndex :: rest =>
    match tryVersesT env region v t cursor (firstIndex :: rest) with
    | .error e => .error e
    | .ok trials =>
      let whole := trials.length
      let total := rest.length + 1
      let selected := splitAtBreak keep isStart total whole
      if keep.all ∧ isStart ∧ whole < total then
        if empty cursor then
          stanzaT env region v later { keep with all := false } isStart t
            (addUnmet (.splitKept ((v.beside t).ident cursor firstIndex)) cursor) (firstIndex :: rest)
        else if h : empty cursor = false then
          stanzaT env region v later keep isStart t (moveCursor env region cursor) (firstIndex :: rest)
        else .ok (t, cursor)
      else if 0 < selected then
        acceptT env region v later keep isStart t cursor (firstIndex :: rest) trials selected []
      else if h : empty cursor = false then
        stanzaT env region v later keep isStart t (moveCursor env region cursor) (firstIndex :: rest)
      else if 0 < whole then
        acceptT env region v later keep isStart t cursor (firstIndex :: rest) trials whole
          ((if isStart ∧ whole < keep.first then
              [Unmet.shortPart true ((v.beside t).ident cursor firstIndex) keep.first whole] else []) ++
            (if total - whole < keep.last then
              [Unmet.shortPart false ((v.beside t).ident cursor firstIndex) keep.last (total - whole)] else []))
      else
        match v.fallback t firstIndex (rest ++ later) cursor with
        | .error e => .error e
        | .ok tn => stanzaT env region v later keep false tn.1 tn.2 rest
termination_by (indices.length, keepRank keep, rank cursor, 1, 0)
decreasing_by
  all_goals simp_wf
  · rename_i c _; apply Prod.Lex.right; apply Prod.Lex.left; simp [keepRank, c.1]
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region cursor (Or.inl h)
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left; omega
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region cursor (Or.inl h)
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left; omega
  · apply Prod.Lex.left; omega

def acceptT {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (later : List Nat) (keep : Keep)
    (isStart : Bool) (t : σ) (cursor : St) (indices : List Nat) (trials : List (σ × St)) (count : Nat)
    (problems : List Unmet) : Except Failure (σ × St) :=
  if h0 : count = 0 then .error (.noProgress ((v.beside t).ident cursor (indices.headD 0)))
  else
    match trials[count - 1]? with
    | none => .error (.noProgress ((v.beside t).ident cursor (indices.headD 0)))
    | some chosen =>
      let warned := { chosen.2 with unmet := chosen.2.unmet ++ problems }
      if hr : (indices.drop count).isEmpty then
        let settled := checkWaits warned
        let lastIndex := indices.getLast?.getD 0
        let lastWanted := ((v.beside chosen.1).binding lastIndex).1
        let wanted := ((v.beside chosen.1).binding lastIndex).2
        let probed : Except Failure (Nat × Bool × Bool) :=
          if 0 < wanted ∨ 0 < lastWanted then v.follows chosen.1 lastIndex later settled wanted
          else .ok (0, true, true)
        match probed with
        | .error e => .error e
        | .ok (required, linesOnly, fits) =>
          let held := if (v.beside chosen.1).holds lastIndex then
              (v.beside chosen.1).hold lastIndex required linesOnly settled else settled
          let front := count - max lastWanted (max 1 keep.last)
          if fits then .ok (chosen.1, held)
          else if (if isStart then max 1 keep.first else 1) ≤ front ∧ keep.all = false then
            acceptT env region v later keep isStart t cursor indices trials front []
          else if h : empty cursor = false then
            stanzaT env region v later keep isStart t (moveCursor env region cursor) indices
          else .ok (chosen.1, held)
      else
        stanzaT env region v later keep false chosen.1 (moveCursor env region warned) (indices.drop count)
termination_by (indices.length, keepRank keep, rank cursor, 0, count)
decreasing_by
  all_goals simp_wf
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; omega
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region cursor (Or.inl h)
  · apply Prod.Lex.left
    have : indices.length ≠ 0 := by
      intro e; rw [List.length_eq_zero.mp e] at hr; simp [List.isEmpty] at hr
    omega
end

/-! ### Lines numbered from the table

`A t n l` is what the stanza knows of the table `t` at a cursor whose text
has the length `n`, with the indices `l` left.  A verse line composed at a
cursor its table agrees with is numbered on from the text there (`hP`),
updating the table with it moves the agreement past it (`hu`), and the
fallback adds lines so and returns a table that agrees with the cursor it
leaves (`hf`). -/

/-- Each trial adds lines numbered on from the text at the cursor, and its
    table agrees with the cursor it leaves. -/
def TrialsOk {σ : Type} (A : σ → Nat → List Nat → Prop) (cursor : St) (indices later : List Nat)
    (trials : List (σ × St)) : Prop :=
  ∀ n tc, trials.get? n = some tc → Counts cursor tc.2 ∧ A tc.1 (text tc.2).length (indices.drop (n + 1) ++ later)

theorem getElem?_getT {β : Type} (l : List β) (n : Nat) : l[n]? = l.get? n := by
  unfold getElem?
  split
  · rename_i h; simp [List.get?_eq_get h]; rfl
  · rename_i h; rw [List.get?_len_le (by omega)]

theorem tryVersesT_ok {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (A : σ → Nat → List Nat → Prop)
    (hP : ∀ t c i l, A t (text c).length (i :: l) →
      lineIds ((v.beside t).compose c i) = ids (text c).length ((v.beside t).compose c i).length)
    (hu : ∀ t c i l, A t (text c).length (i :: l) →
      A (v.update t c i) ((text c).length + ((v.beside t).compose c i).length) l)
    (later : List Nat) :
    ∀ (indices : List Nat) (t : σ) (cursor : St) (trials : List (σ × St)),
      A t (text cursor).length (indices ++ later) →
      tryVersesT env region v t cursor indices = .ok trials → TrialsOk A cursor indices later trials
  | [], t, cursor, trials, _, h => by
    unfold tryVersesT at h
    injection h with h; subst h
    intro n tc e; simp at e
  | index :: rest, t, cursor, trials, ha, h => by
    unfold tryVersesT at h
    split at h
    · cases h
    · rename_i count placed relaxed hm
      split at h
      · rename_i hc
        split at h
        · cases h
        · rename_i more e
          injection h with h; subst h
          have a := trialWrap_placed_step env region none ⟨1, 1, false⟩ true cursor _ count placed relaxed hm
          rw [hc.1, List.take_length, hP t cursor index _ ha] at a
          have c0 : Counts cursor placed := ⟨_, a⟩
          have a0 : A (v.update t cursor index) (text placed).length (rest ++ later) := by
            rw [a.1, List.length_append, ids_length]; exact hu t cursor index _ ha
          have ih := tryVersesT_ok env region v A hP hu later rest _ placed more a0 e
          intro n tc en
          cases n with
          | zero =>
            simp only [List.get?, Option.some.injEq] at en; subst en
            exact ⟨c0, a0⟩
          | succ n =>
            simp only [List.get?] at en
            obtain ⟨cn, an⟩ := ih n tc en
            exact ⟨c0.trans cn, an⟩
      · injection h with h; subst h; intro n tc e; simp at e
    · injection h with h; subst h; intro n tc e; simp at e

/-- `stanza` and `accept` with the table add lines numbered on from the text
    at their cursor and return a table that agrees with the cursor they
    leave, when the table agrees with the cursor at the start. -/
theorem stanzaT_inv {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (A : σ → Nat → List Nat → Prop)
    (hP : ∀ t c i l, A t (text c).length (i :: l) →
      lineIds ((v.beside t).compose c i) = ids (text c).length ((v.beside t).compose c i).length)
    (hu : ∀ t c i l, A t (text c).length (i :: l) →
      A (v.update t c i) ((text c).length + ((v.beside t).compose c i).length) l)
    (hf : ∀ t i l c t' s, A t (text c).length (i :: l) → v.fallback t i l c = .ok (t', s) →
      Counts c s ∧ A t' (text s).length l)
    (hh : ∀ t i r l s, Step s ((v.beside t).hold i r l s) [] []) : ∀ m,
    (∀ later keep isStart t cursor indices t' s, (indices.length, keepRank keep, rank cursor, 1, 0) = m →
      A t (text cursor).length (indices ++ later) →
      stanzaT env region v later keep isStart t cursor indices = .ok (t', s) →
      Counts cursor s ∧ A t' (text s).length later) ∧
    (∀ later keep isStart t cursor indices trials count problems t' s,
      (indices.length, keepRank keep, rank cursor, 0, count) = m →
      A t (text cursor).length (indices ++ later) → TrialsOk A cursor indices later trials →
      acceptT env region v later keep isStart t cursor indices trials count problems = .ok (t', s) →
      Counts cursor s ∧ A t' (text s).length later) := by
  intro m
  induction m using lex5_wf.induction with
  | _ m ih =>
  constructor
  · intro later keep isStart t cursor indices t' s hm ha h
    subst hm
    cases indices with
    | nil =>
      simp only [stanzaT, Except.ok.injEq, Prod.mk.injEq] at h
      obtain ⟨e1, e2⟩ := h; subst e1; subst e2
      exact ⟨Counts.ofStep (step_checkWaits cursor), by rw [text_of_step (step_checkWaits cursor)]; exact ha⟩
    | cons firstIndex rest =>
      rw [stanzaT] at h
      split at h
      · cases h
      · rename_i trials ht
        have hc := tryVersesT_ok env region v A hP hu later _ t cursor trials ha ht
        have again : ∀ keep' cursor', Step cursor cursor' [] [] →
            lex5lt ((firstIndex :: rest).length, keepRank keep', rank cursor', 1, 0)
              ((firstIndex :: rest).length, keepRank keep, rank cursor, 1, 0) →
            stanzaT env region v later keep' isStart t cursor' (firstIndex :: rest) = .ok (t', s) →
            Counts cursor s ∧ A t' (text s).length later := by
          intro keep' cursor' st dec e
          obtain ⟨c1, a1⟩ := (ih _ dec).1 later keep' isStart t cursor' _ t' s rfl
            (by rw [text_of_step st]; exact ha) e
          exact ⟨(Counts.ofStep st).trans c1, a1⟩
        have moved : empty cursor = false →
            stanzaT env region v later keep isStart t (moveCursor env region cursor) (firstIndex :: rest) = .ok (t', s) →
            Counts cursor s ∧ A t' (text s).length later := fun e =>
          again keep _ (step_moveCursor env region cursor) (by
            apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
            exact I4_moveCursor_rank env region cursor (Or.inl e))
        have accepted : ∀ count problems,
            acceptT env region v later keep isStart t cursor (firstIndex :: rest) trials count problems = .ok (t', s) →
            Counts cursor s ∧ A t' (text s).length later := fun count problems e =>
          (ih _ (by apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left; omega)).2
            later keep isStart t cursor _ trials count problems t' s rfl ha hc e
        dsimp only at h
        split at h
        · rename_i c
          split at h
          · exact again _ _ (step_addUnmet _ _) (by
              apply Prod.Lex.right; apply Prod.Lex.left; simp [keepRank, c.1]) h
          · split at h
            · rename_i e; exact moved e h
            · rename_i e1 e2; simp_all
        · split at h
          · exact accepted _ _ h
          · split at h
            · rename_i e; exact moved e h
            · split at h
              · exact accepted _ _ h
              · split at h
                · cases h
                · rename_i tn hn
                  obtain ⟨cf, af⟩ := hf t firstIndex (rest ++ later) cursor tn.1 tn.2 ha hn
                  obtain ⟨c1, a1⟩ := (ih _ (by apply Prod.Lex.left; simp)).1 later keep false tn.1 tn.2 rest t' s rfl
                    af h
                  exact ⟨cf.trans c1, a1⟩
  · intro later keep isStart t cursor indices trials count problems t' s hm ha hc h
    subst hm
    rw [acceptT] at h
    split at h
    · cases h
    · rename_i h0
      split at h
      · cases h
      · rename_i chosen hp
        obtain ⟨cp, ap⟩ := hc (count - 1) chosen (by rw [← getElem?_getT]; exact hp)
        have hd : indices.drop (count - 1 + 1) = indices.drop count := by
          congr 1; omega
        rw [hd] at ap
        have sw : Counts cursor { chosen.2 with unmet := chosen.2.unmet ++ problems } :=
          cp.trans (Counts.ofStep (step_unmet chosen.2 _))
        have tw : (text { chosen.2 with unmet := chosen.2.unmet ++ problems }).length = (text chosen.2).length :=
          text_of_step (step_unmet chosen.2 _)
        dsimp only at h
        split at h
        · rename_i hr
          have hnil : indices.drop count = [] := by
            cases e : indices.drop count with
            | nil => rfl
            | cons x xs => rw [e] at hr; simp [List.isEmpty] at hr
          rw [hnil, List.nil_append] at ap
          have held : ∀ (r : Nat) (l : Bool),
              Counts cursor
                (if (v.beside chosen.1).holds (indices.getLast?.getD 0) then
                  (v.beside chosen.1).hold (indices.getLast?.getD 0) r l
                    (checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems })
                 else checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems }) ∧
              A chosen.1 (text (if (v.beside chosen.1).holds (indices.getLast?.getD 0) then
                  (v.beside chosen.1).hold (indices.getLast?.getD 0) r l
                    (checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems })
                 else checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems })).length later := by
            intro r l
            have sc := Counts.ofStep (step_checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems })
            have tc := text_of_step (step_checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems })
            split
            · have hs := hh chosen.1 (indices.getLast?.getD 0) r l
                (checkWaits { chosen.2 with unmet := chosen.2.unmet ++ problems })
              refine ⟨(sw.trans sc).trans (Counts.ofStep hs), ?_⟩
              rw [text_of_step hs, tc, tw]; exact ap
            · exact ⟨sw.trans sc, by rw [tc, tw]; exact ap⟩
          split at h
          · cases h
          · rename_i required linesOnly fits _
            split at h
            · injection h with h; injection h with e1 e2; subst e1; subst e2; exact held _ _
            · generalize (if isStart = true then max 1 keep.first else 1) = q at h
              split at h
              · exact (ih _ (by
                  apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; omega)).2
                  later keep isStart t cursor indices trials _ [] t' s rfl ha hc h
              · split at h
                · rename_i e
                  obtain ⟨c1, a1⟩ := (ih _ (by
                    apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
                    exact I4_moveCursor_rank env region cursor (Or.inl e))).1
                    later keep isStart t _ indices t' s rfl
                    (by rw [text_of_step (step_moveCursor env region cursor)]; exact ha) h
                  exact ⟨(Counts.ofStep (step_moveCursor env region cursor)).trans c1, a1⟩
                · injection h with h; injection h with e1 e2; subst e1; subst e2; exact held _ _
        · rename_i hr
          have hne : indices.length ≠ 0 := by
            intro e; rw [List.length_eq_zero.mp e] at hr; simp [List.isEmpty] at hr
          have sm := step_moveCursor env region { chosen.2 with unmet := chosen.2.unmet ++ problems }
          obtain ⟨c1, a1⟩ := (ih _ (by apply Prod.Lex.left; simp; omega)).1 later keep false chosen.1 _
            (indices.drop count) t' s rfl (by rw [text_of_step sm, tw]; exact ap) h
          exact ⟨(sw.trans (Counts.ofStep sm)).trans c1, a1⟩

/-! ### The keys the stanza hands on

The tables of the trials and of the fallback keep a property `Q` of the
table, such as having the keys of another, so the table the stanza returns
keeps it. -/

theorem tryVersesT_keeps {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (Q : σ → Prop)
    (hu : ∀ t c i, Q t → Q (v.update t c i)) :
    ∀ (indices : List Nat) (t : σ) (cursor : St) (trials : List (σ × St)), Q t →
      tryVersesT env region v t cursor indices = .ok trials → ∀ n tc, trials.get? n = some tc → Q tc.1
  | [], t, cursor, trials, _, h => by
    unfold tryVersesT at h
    injection h with h; subst h
    intro n tc e; simp at e
  | index :: rest, t, cursor, trials, hq, h => by
    unfold tryVersesT at h
    split at h
    · cases h
    · split at h
      · split at h
        · cases h
        · rename_i more e
          injection h with h; subst h
          have q0 := hu t cursor index hq
          intro n tc en
          cases n with
          | zero => simp only [List.get?, Option.some.injEq] at en; subst en; exact q0
          | succ n =>
            simp only [List.get?] at en
            exact tryVersesT_keeps env region v Q hu rest _ _ more q0 e n tc en
      · injection h with h; subst h; intro n tc e; simp at e
    · injection h with h; subst h; intro n tc e; simp at e

/-- `stanza` and `accept` with the table keep `Q` where the update and the
    fallback keep it. -/
theorem stanzaT_keeps {σ : Type} (env : Env) (region : Region) (v : VerseArgs σ) (Q : σ → Prop)
    (hu : ∀ t c i, Q t → Q (v.update t c i))
    (hf : ∀ t i l c t' s, Q t → v.fallback t i l c = .ok (t', s) → Q t') : ∀ m,
    (∀ later keep isStart t cursor indices t' s, (indices.length, keepRank keep, rank cursor, 1, 0) = m → Q t →
      stanzaT env region v later keep isStart t cursor indices = .ok (t', s) → Q t') ∧
    (∀ later keep isStart t cursor indices trials count problems t' s,
      (indices.length, keepRank keep, rank cursor, 0, count) = m → Q t →
      (∀ n tc, trials.get? n = some tc → Q tc.1) →
      acceptT env region v later keep isStart t cursor indices trials count problems = .ok (t', s) → Q t') := by
  intro m
  induction m using lex5_wf.induction with
  | _ m ih =>
  constructor
  · intro later keep isStart t cursor indices t' s hm hq h
    subst hm
    cases indices with
    | nil =>
      simp only [stanzaT, Except.ok.injEq, Prod.mk.injEq] at h
      rw [← h.1]; exact hq
    | cons firstIndex rest =>
      rw [stanzaT] at h
      split at h
      · cases h
      · rename_i trials ht
        have hc := tryVersesT_keeps env region v Q hu _ t cursor trials hq ht
        have moved : empty cursor = false →
            stanzaT env region v later keep isStart t (moveCursor env region cursor) (firstIndex :: rest) = .ok (t', s) →
            Q t' := fun e h =>
          (ih _ (by
            apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
            exact I4_moveCursor_rank env region cursor (Or.inl e))).1 later keep isStart t _ _ t' s rfl hq h
        have accepted : ∀ count problems,
            acceptT env region v later keep isStart t cursor (firstIndex :: rest) trials count problems = .ok (t', s) →
            Q t' := fun count problems e =>
          (ih _ (by apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left; omega)).2
            later keep isStart t cursor _ trials count problems t' s rfl hq hc e
        dsimp only at h
        split at h
        · rename_i c
          split at h
          · exact (ih _ (by apply Prod.Lex.right; apply Prod.Lex.left; simp [keepRank, c.1])).1
              later _ isStart t _ _ t' s rfl hq h
          · split at h
            · rename_i e; exact moved e h
            · rename_i e1 e2; simp_all
        · split at h
          · exact accepted _ _ h
          · split at h
            · rename_i e; exact moved e h
            · split at h
              · exact accepted _ _ h
              · split at h
                · cases h
                · rename_i tn hn
                  exact (ih _ (by apply Prod.Lex.left; simp)).1 later keep false tn.1 tn.2 rest t' s rfl
                    (hf t firstIndex (rest ++ later) cursor tn.1 tn.2 hq hn) h
  · intro later keep isStart t cursor indices trials count problems t' s hm hq hc h
    subst hm
    rw [acceptT] at h
    split at h
    · cases h
    · rename_i h0
      split at h
      · cases h
      · rename_i chosen hp
        have qc : Q chosen.1 := hc (count - 1) chosen (by rw [← getElem?_getT]; exact hp)
        dsimp only at h
        split at h
        · split at h
          · cases h
          · split at h
            · injection h with h; injection h with e1 _; subst e1; exact qc
            · generalize (if isStart = true then max 1 keep.first else 1) = q at h
              split at h
              · exact (ih _ (by
                  apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; omega)).2
                  later keep isStart t cursor indices trials _ [] t' s rfl hq hc h
              · split at h
                · rename_i e
                  exact (ih _ (by
                    apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
                    exact I4_moveCursor_rank env region cursor (Or.inl e))).1
                    later keep isStart t _ indices t' s rfl hq h
                · injection h with h; injection h with e1 _; subst e1; exact qc
        · rename_i hr
          have hne : indices.length ≠ 0 := by
            intro e; rw [List.length_eq_zero.mp e] at hr; simp [List.isEmpty] at hr
          exact (ih _ (by apply Prod.Lex.left; simp; omega)).1 later keep false chosen.1 _
            (indices.drop count) t' s rfl qc h

/-! ### The stanza of golem-typeset

The verse line `i` at the table `t` is the composition of the call at the
cursor from the item 0 with no line committed (`composeAt ... cursor 0 0`),
numbered from `i`'s first id in the table updated with it
(`bUnitFirsts updated ! index`); this is `engineBreaker` at `(at, 0, 0)`.
The table after it is `updated`, the table with that composition stored at
`i`.  The fallback is `paragraph` with its own call (`defaultKeep`, no lines
wanted after it), and the table it hands on is that of `paragraph`. -/

variable {α : Type}

/-- The call `tryVerses` composes the verse line `i` at the table `t` with. -/
def verseCall (r : EngineRun α) (region : Region) (origin : Int) (t : Nat → Option α) (i : Nat) : PartsCall α :=
  r.call region origin t i []

/-- The verse line `i` at the table `t` and the cursor `c`, numbered from its
    first id in the table updated with it. -/
def verseLines (r : EngineRun α) (region : Region) (origin : Int) (t : Nat → Option α) (c : St) (i : Nat) :
    List Line :=
  ((engineBreaker (verseCall r region origin t i).compose (fun _ _ _ => (verseCall r region origin t i).combine c [] [] 0)
    t r.current r.count r.size r.units (verseCall r region origin t i).afterUnits (keysBefore (r.keys t) i) (keysAfter (r.keys t) i) i
    r.next) c 0 0).map (·.1)

/-- The arguments of `tryVerses` and `stanza` for golem-typeset: `b t` is
    what the run reads of the verse lines at the table `t` but their
    composition, `follows` the probe, and `fb` the run whose `paragraph` is
    the fallback. -/
def engineVerseArgs (r fb : EngineRun α) (e : Env) (region : Region) (origin : Int)
    (b : (Nat → Option α) → Beside)
    (follows : (Nat → Option α) → Nat → List Nat → St → Nat → Except Failure (Nat × Bool × Bool)) :
    VerseArgs (Nat → Option α) :=
  { beside := fun t => { b t with compose := verseLines r region origin t },
    follows := follows,
    update := fun t c i => adjustBeside ((verseCall r region origin t i).combine c [] [] 0) i t,
    fallback := fun t i l c =>
      match fb.paragraph e region origin t i l c with
      | .ok s => .ok (fb.table e region origin t i l c, s)
      | .error f => .error f }

/-- The stanza from the verse line `index` at the table `t` and the cursor
    `c`, as `paragraphs` calls it. -/
def engineStanza (r fb : EngineRun α) (e : Env) (region : Region) (origin : Int)
    (b : (Nat → Option α) → Beside)
    (follows : (Nat → Option α) → Nat → List Nat → St → Nat → Except Failure (Nat × Bool × Bool))
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) : Except Failure ((Nat → Option α) × St) :=
  stanzaT e region (engineVerseArgs r fb e region origin b follows) (verseSpan (b t) index later).2
    ((b t).keepOf index) true t c (verseSpan (b t) index later).1

theorem verseSpan_append (b : Beside) (i : Nat) (more : List Nat) :
    (verseSpan b i more).1 ++ (verseSpan b i more).2 = i :: more := by
  simp only [verseSpan, List.cons_append]
  rw [JobsRunsFlow.takeWhile_dropWhile]

/-- Storing a value of `k` rows at the first index left moves `InvAfter` past
    it by `k`. -/
theorem invAfter_adjust (r : EngineRun α) (ok : r.Ok) (region : Region) (origin : Int) (t : Nat → Option α)
    (change : α → α) (n k i : Nat) (l : List Nat) (hsize : ∀ v, r.size (change v) = k)
    (hi : r.InvAfter t n (i :: l)) : r.InvAfter (adjustBeside change i t) (n + k) l := by
  obtain ⟨_, _, hbody, hf⟩ := engine_inv_owned r ok region origin t n i l hi.1
  obtain ⟨⟨typed, before, keys, _⟩, _⟩ := hi
  have rows : rowCount r.size (adjustBeside change i t) i = k := by
    obtain ⟨v, hv⟩ := Option.isSome_iff_exists.mp hbody
    simp only [rowCount, adjustBeside, if_pos rfl, hv, Option.map_some', hsize]
  have kept : r.keys (adjustBeside change i t) = (before ++ [i]) ++ l := by
    simp only [EngineRun.keys, candidateKeys]
    rw [root_adr0352_i5_rebreak_preserves_selected_keys]
    show r.keys t = _
    rw [keys, List.append_assoc]; rfl
  refine ⟨⟨fun k' hk' => typed k' (by rw [← root_adr0352_i5_adjust_preserves_domain]; exact hk'),
    before ++ [i], kept, ?_⟩, ?_⟩
  · intro j hj
    cases l with
    | nil => cases hj
    | cons j after =>
      cases hj
      have u : NoRepeat ((before ++ [i]) ++ j :: after) := by
        rw [← kept]; exact root_adr0352_i5_beside_keys_unique _ _
      obtain ⟨sb, sa⟩ := keys_split (before ++ [i]) after j u
      have u' : NoRepeat (before ++ i :: j :: after) := by
        rw [← keys]; exact root_adr0352_i5_beside_keys_unique _ _
      obtain ⟨sb', sa'⟩ := keys_split before (j :: after) i u'
      have sel : candidateKeys t r.current r.owner r.count = before ++ i :: j :: after := keys
      have adv := root_adr0352_i5_first_advance t r.current r.count r.owner r.size change r.units [] []
        before after i j r.next typed ok.figure ok.earlier sel
      have h1 : r.first (adjustBeside change i t) j =
          (besideFirst (adjustBeside change i t) r.current r.count r.size r.units [] (before ++ [i]) after j
            r.next).getD 0 := by
        simp only [EngineRun.first, kept, sb, sa]
      have h2 : r.first t i = (besideFirst t r.current r.count r.size r.units [] before (j :: after) i r.next).getD 0 := by
        simp only [EngineRun.first]; rw [show r.keys t = before ++ i :: j :: after from keys, sb', sa']
      rw [h1, adv, ← h2, hf, rows]
  · intro hl
    subst hl
    rw [after_advance r ok t change before i typed keys, rows, hf]

/-- The premises of `stanzaT_inv` for golem-typeset: the verse line is
    numbered on from the text at a cursor its table agrees with, the update
    moves `InvAfter` past it, the fallback keeps it, and the hold places
    nothing. -/
theorem root_adr0352_i5_engine_verses (r fb : EngineRun α) (ok : r.Ok) (fok : fb.Ok)
    (same : fb = { r with call := fb.call }) (e : Env) (region : Region) (origin : Int)
    (b : (Nat → Option α) → Beside)
    (follows : (Nat → Option α) → Nat → List Nat → St → Nat → Except Failure (Nat × Bool × Bool))
    (hh : ∀ t i req l s, Step s ((b t).hold i req l s) [] [])
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) (t' : Nat → Option α) (s : St)
    (hi : r.InvAfter t (text c).length (index :: later))
    (h : engineStanza r fb e region origin b follows t index later c = .ok (t', s)) :
    Counts c s ∧ r.InvAfter t' (text s).length (verseSpan (b t) index later).2 := by
  have hP : ∀ t c i l, r.InvAfter t (text c).length (i :: l) →
      lineIds (verseLines r region origin t c i) = ids (text c).length (verseLines r region origin t c i).length := by
    intro t c i l hi
    obtain ⟨ho, _, _, hf⟩ := engine_inv_owned r ok region origin t _ i l hi.1
    have hb := root_adr0352_i5_engine_breaker_hb (verseCall r region origin t i).compose
      (fun _ _ _ => (verseCall r region origin t i).combine c [] [] 0) t r.current r.count r.owner r.size r.units
      (verseCall r region origin t i).afterUnits (keysBefore (r.keys t) i) (keysAfter (r.keys t) i) i r.next
      ho.typed ho.figure ho.earlier ho.selected c 0 0
    simp only [verseLines, List.length_map]
    rw [hb, Nat.add_zero]
    exact congrArg (fun x => ids x _) hf
  have hu : ∀ t c i l, r.InvAfter t (text c).length (i :: l) →
      r.InvAfter (adjustBeside ((verseCall r region origin t i).combine c [] [] 0) i t)
        ((text c).length + (verseLines r region origin t c i).length) l := by
    intro t c i l hi
    refine invAfter_adjust r ok region origin t _ _ _ i l (fun v => ?_) hi
    simp only [verseLines, List.length_map, engineBreaker, renumber_length]
    exact ((ok.size region origin t i []).1 c [] [] 0 v).trans (Nat.zero_add _)
  have hf : ∀ t i l c t' s, r.InvAfter t (text c).length (i :: l) →
      (engineVerseArgs r fb e region origin b follows).fallback t i l c = .ok (t', s) →
      Counts c s ∧ r.InvAfter t' (text s).length l := by
    intro t i l c t' s hi h
    have eqInv : ∀ x n l, fb.InvAfter x n l = r.InvAfter x n l := by intro x n l; rw [same]; rfl
    have hi' : fb.InvAfter t (text c).length (i :: l) := by rw [eqInv]; exact hi
    simp only [engineVerseArgs] at h
    split at h
    · rename_i s' hp
      injection h with h; injection h with e1 e2; subst e1; subst e2
      have an := root_adr0352_i5_engine_next_after fb fok e region origin t i l c s' hi' hp
      refine ⟨root_adr0352_i5_engine_paragraph_inv fb fok e region origin t i l c s' hi'.1 hp, ?_⟩
      rw [eqInv] at an; exact an
    · cases h
  have hi2 : r.InvAfter t (text c).length ((verseSpan (b t) index later).1 ++ (verseSpan (b t) index later).2) := by
    rw [verseSpan_append]; exact hi
  exact (stanzaT_inv e region (engineVerseArgs r fb e region origin b follows) r.InvAfter hP hu hf
    (fun t => hh t) _).1 _ _ true t c _ t' s rfl hi2 h

/-- The stanza of golem-typeset hands on a table with the keys it was given. -/
theorem root_adr0352_i5_engine_verses_keys (r fb : EngineRun α) (e : Env) (region : Region) (origin : Int)
    (b : (Nat → Option α) → Beside)
    (follows : (Nat → Option α) → Nat → List Nat → St → Nat → Except Failure (Nat × Bool × Bool))
    (t : Nat → Option α) (index : Nat) (later : List Nat) (c : St) (t' : Nat → Option α) (s : St)
    (h : engineStanza r fb e region origin b follows t index later c = .ok (t', s)) : SameKeys t' t := by
  refine (stanzaT_keeps e region (engineVerseArgs r fb e region origin b follows) (fun t₁ => SameKeys t₁ t)
    ?_ ?_ _).1 _ _ true t c _ t' s rfl (fun _ => rfl) h
  · intro t₁ c i hq k
    exact (root_adr0352_i5_adjust_preserves_domain _ _ _ _).trans (hq k)
  · intro t₁ i l c t₂ s hq hf k
    simp only [engineVerseArgs] at hf
    split at hf
    · injection hf with hf; injection hf with e1 _; subst e1
      exact (table_keys fb e region origin t₁ i l c k).trans (hq k)
    · cases hf

/-! ### The stanza `runJob` hands `paragraphs`

`baseVerses` is `engineStanza` for the run of `root_adr0352_i5_flow_jobsFromT_base`:
the verse lines are read of `baseBeside`, the probe of `BaseArgs.follows`, and
the fallback is `paragraph` with the call of the paragraph but `defaultKeep`
and no lines wanted before what follows (`paragraph ... defaultKeep 0 0`). -/

/-- The call of the fallback: `defaultKeep` and no lines wanted. -/
def fallbackArgs (a : CallArgs) : CallArgs := { a with keep := defaultKeep, lastWanted := 0 }

/-- The stanza of the figure `job` at the table `t`, as `runJob` hands it to
    `paragraphs`. -/
def baseVerses (m : JobsRunsFlow.FlowModel α) (combine : CallArgs → St → List Line → List Nat → Nat → α → α)
    (callArgs : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → CallArgs)
    (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs) (e : Env)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (region : Region) (origin : Int)
    (t₁ : Nat → Option α) (index : Nat) (later : List Nat) (c : St) : Except Failure ((Nat → Option α) × St) :=
  engineStanza ((m.withShape t).run job (fun region origin t₁ index later =>
      (callArgs t prior done job region origin t₁ index later).call combine))
    ((m.withShape t).run job (fun region origin t₁ index later =>
      (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call combine))
    e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
    (fun t₁ => (args t prior done job t₁).follows region origin) t₁ index later c

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_base` with the stanza `baseVerses`: the
    premises `verses` and `vkeys` (the stanza's `compose`, `fallback` and
    `stanzaNext` before) are theorems.  Left are `hfig`, the conditions of
    the copy and of the first table, and `hcomb`. -/
theorem root_adr0352_i5_flow_jobsFromT_verses (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (mok : m.Ok)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (combine : CallArgs → St → List Line → List Nat → Nat → α → α) (hcomb : CombineSize m.size combine)
    (callArgs : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (hfig : ∀ j, m.Wr j → m.current j = some .figure)
    (typed : ∀ k, (m.shape k).isSome = true → m.current k = some .paragraph)
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hshape : SameKeys t m.shape)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : (text cursor).length = m.next)
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
        (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
          (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) none none t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before itemOf retain t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u => runPlacedT (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s :=
  root_adr0352_i5_flow_jobsFromT_base inner hi e m mok itemOf hkey hcont retain hret after part combine hcomb
    callArgs unitAt startBreak keepAfter spanOf args hfig (baseVerses m combine callArgs keepAfter spanOf args e)
    (fun t prior done job rok region origin t₁ index later c t' s hi h =>
      root_adr0352_i5_engine_verses _ ((m.withShape t).run job (fun region origin t₁ index later =>
          (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call combine)) rok
        { figure := rok.figure, earlier := rok.earlier,
          hold := fun _ _ _ _ _ s => root_adr0352_i5_call_hold combine _ s,
          size := fun _ _ _ _ _ => root_adr0352_i5_call_size m.size combine hcomb _ }
        rfl e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
          (fun t₁ => (args t prior done job t₁).follows region origin)
          (fun _ _ _ _ s => step_waitForPrior _ _ s) t₁ index later c t' s hi h)
    (fun t prior done job region origin t₁ index later c t' s h =>
      root_adr0352_i5_engine_verses_keys _ ((m.withShape t).run job (fun region origin t₁ index later =>
          (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call combine)) e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
          (fun t₁ => (args t prior done job t₁).follows region origin)
          t₁ index later c t' s h)
    typed t cursor jobs t' s hshape hinc hjobs h0 h

end JobsRunsVerses
