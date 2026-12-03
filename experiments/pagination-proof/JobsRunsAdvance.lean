/- Root ADR 0352: the table a paragraph beside a figure hands on in
   golem-typeset's `causalFreeFlow` moves the next paragraph's first id by
   the lines the paragraph placed (the field `next` of
   `JobsRunsAligned.RunCountsT`). -/
import JobsRunsAligned

namespace JobsRunsAdvance
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned

/-! ### `parts` with the breaking it stored

golem-typeset's `parts` stores each composition in the table (`updated`)
and returns the table of the trial that ends it.  `partsK` is `parts` that
returns that trial's cursor, number of committed lines and item (`at'`,
`before`, `start`) with the state; `partsK_parts` shows its state is
`parts`'s.  `partsC` below carries the lines committed themselves, and
`partsC_partsK` shows `partsK` is its count. -/

set_option linter.unusedVariables false in
/-- `parts` returning the cursor, the number of committed lines and the
    item of the trial whose composition it stored last. -/
def partsK (env : Env) (region : Region) (breaker : St → Nat → Nat → List (Line × Nat)) (items lastWanted : Nat)
    (follows : St → Bool) (hold : St → St)
    (limit : Option Nat) (k : Keep) (isStart : Bool) (start before : Nat) (at' : St) :
    Except Failure ((St × Nat × Nat) × St) :=
  match hm : trialWrap env region limit k isStart at' ((breaker at' before start).map (·.1)) with
  | .error e => .error e
  | .ok (.moved moved relaxed) =>
    partsK env region breaker items lastWanted follows hold none relaxed isStart start before moved
  | .ok (.placed count placed relaxed) =>
    if (breaker at' before start).length ≤ count then
      if follows (checkWaits placed) || (breaker at' before start).isEmpty || forcedPrefix limit count then
        .ok ((at', before, start), hold (checkWaits placed))
      else if h1 : minimumFront isStart lastWanted k ≤ count - max lastWanted (max 1 relaxed.last) ∧ relaxed.all = false then
        if h2 : count - max lastWanted (max 1 relaxed.last) < limitRank limit (breaker at' before start).length then
          partsK env region breaker items lastWanted follows hold (some (count - max lastWanted (max 1 relaxed.last)))
            k isStart start before at'
        else .error (.noProgress 0)
      else if h3 : empty at' = false then
        partsK env region breaker items lastWanted follows hold none k isStart start before (moveCursor env region at')
      else .ok ((at', before, start), hold (checkWaits placed))
    else if h4 : start < nextItem (breaker at' before start) count start ∧ start < items then
      if !forcedPrefix limit count && (breaker (moveCursor env region placed) (before + count) (nextItem (breaker at' before start) count start)).length
          < relaxed.last then
        if h5 : minimumFront isStart lastWanted k < count then
          if h6 : count - 1 < limitRank limit (breaker at' before start).length then
            partsK env region breaker items lastWanted follows hold (some (count - 1)) k isStart start before at'
          else .error (.noProgress 0)
        else if h7 : empty at' = false then
          partsK env region breaker items lastWanted follows hold none k isStart start before (moveCursor env region at')
        else
          partsK env region breaker items lastWanted follows hold none relaxed false
            (nextItem (breaker at' before start) count start) (before + count) (moveCursor env region placed)
      else
        partsK env region breaker items lastWanted follows hold none relaxed false
          (nextItem (breaker at' before start) count start) (before + count) (moveCursor env region placed)
    else .error (.noProgress 0)
termination_by (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length)
decreasing_by
  all_goals simp_wf
  · apply Prod.Lex.right
    cases I4_trialWrap_moved env region limit k isStart at' _ moved relaxed hm with
    | inl l => exact Prod.Lex.left _ _ l
    | inr e => rw [e.1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ e.2)
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
    simp only [limitRank] at h2 ⊢; exact h2
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region at' (Or.inl h3)
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
    simp only [limitRank] at h6 ⊢; exact h6
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region at' (Or.inl h7)
  · apply Prod.Lex.left; have a := h4.1; have b := h4.2; omega
  · apply Prod.Lex.left; have a := h4.1; have b := h4.2; omega

/-- The state `partsK` returns is the one of `parts`. -/
theorem partsK_parts (env : Env) (region : Region) (breaker : St → Nat → Nat → List (Line × Nat)) (items lastWanted : Nat)
    (follows : St → Bool) (hold : St → St) :
    ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start before : Nat) (at' : St),
    (partsK env region breaker items lastWanted follows hold limit k isStart start before at').map (·.2) =
      parts env region breaker items lastWanted follows hold limit k isStart start before at' := by
  have key : ∀ m, ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start before : Nat) (at' : St),
      (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length) = m →
      (partsK env region breaker items lastWanted follows hold limit k isStart start before at').map (·.2) =
        parts env region breaker items lastWanted follows hold limit k isStart start before at' := by
    intro m
    induction m using lex4_wf.induction with
    | _ m ih =>
    intro limit k isStart start before at' hm0
    subst hm0
    rw [partsK, parts]
    split
    next e he =>
      split
      next e' he' => rw [he] at he'; injection he' with he'; subst he'; rfl
      next _ _ he' => rw [he] at he'; cases he'
      next _ _ _ he' => rw [he] at he'; cases he'
    next moved relaxed hm =>
      split
      next _ he' => rw [hm] at he'; cases he'
      next moved' relaxed' he' =>
        rw [hm] at he'; injection he' with he'; injection he' with e1 e2; subst e1 e2
        apply ih _ _ none relaxed isStart start before moved rfl
        apply Prod.Lex.right
        cases I4_trialWrap_moved env region limit k isStart at' _ moved relaxed hm with
        | inl l => exact Prod.Lex.left _ _ l
        | inr e => rw [e.1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ e.2)
      next _ _ _ he' => rw [hm] at he'; cases he'
    next count placed relaxed hm =>
      apply Eq.symm
      split
      next _ he' => rw [hm] at he'; cases he'
      next _ _ he' => rw [hm] at he'; cases he'
      next count' placed' relaxed' he' =>
      rw [hm] at he'; injection he' with he'; injection he' with e1 e2 e3; subst e1 e2 e3
      apply Eq.symm
      dsimp only
      split
      · split
        · rfl
        · split
          · split
            · rename_i h2
              apply ih _ _ _ k isStart start before at' rfl
              apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
              simp only [limitRank] at h2 ⊢; exact h2
            · rfl
          · split
            · rename_i h3
              apply ih _ _ none k isStart start before _ rfl
              apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
              exact I4_moveCursor_rank env region at' (Or.inl h3)
            · rfl
      · split
        · rename_i h4
          have go := ih _ (by apply Prod.Lex.left; obtain ⟨_, _⟩ := h4; omega) none relaxed false
            (nextItem (breaker at' before start) count start) (before + count) (moveCursor env region placed) rfl
          split
          · split
            · split
              · rename_i h6
                apply ih _ _ _ k isStart start before at' rfl
                apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
                simp only [limitRank] at h6 ⊢; exact h6
              · rfl
            · split
              · rename_i h7
                apply ih _ _ none k isStart start before _ rfl
                apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
                exact I4_moveCursor_rank env region at' (Or.inl h7)
              · exact go
          · exact go
        · rfl
  intro limit k isStart start before at'
  exact key _ limit k isStart start before at' rfl

/-- What `partsK` places: the lines of the paragraph from the `before`-th
    to the end of the composition it stored last, numbered from `base`
    after `before`, and the stored composition comes after `before`. -/
theorem partsK_lines (env : Env) (region : Region) (breaker : St → Nat → Nat → List (Line × Nat)) (items lastWanted : Nat)
    (follows : St → Bool) (hold : St → St) (base : Nat)
    (hb : ∀ a c t, lineIds ((breaker a c t).map (·.1)) = ids (base + c) (breaker a c t).length)
    (hh : ∀ s, Step s (hold s) [] []) :
    ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start before : Nat) (at' : St) (a : St) (b t : Nat) (s : St),
    partsK env region breaker items lastWanted follows hold limit k isStart start before at' = .ok ((a, b, t), s) →
    before ≤ b ∧ Step at' s (ids (base + before) (b - before + (breaker a b t).length)) [] := by
  have key : ∀ m, ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start before : Nat) (at' : St),
      (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length) = m →
      ∀ (a : St) (b t : Nat) (s : St),
      partsK env region breaker items lastWanted follows hold limit k isStart start before at' = .ok ((a, b, t), s) →
      before ≤ b ∧ Step at' s (ids (base + before) (b - before + (breaker a b t).length)) [] := by
    intro m
    induction m using lex4_wf.induction with
    | _ m ih =>
    intro limit k isStart start before at' hm0 a b t s h
    subst hm0
    rw [partsK] at h
    split at h
    · cases h
    · rename_i moved relaxed hm
      have st := trialWrap_moved_step env region limit k isStart at' _ moved relaxed hm
      have dec : lex4lt (items - start, keepRank relaxed, rank moved, limitRank none (breaker moved before start).length)
          (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length) := by
        apply Prod.Lex.right
        cases I4_trialWrap_moved env region limit k isStart at' _ moved relaxed hm with
        | inl l => exact Prod.Lex.left _ _ l
        | inr e => rw [e.1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ e.2)
      obtain ⟨le, r⟩ := ih _ dec none relaxed isStart start before moved rfl a b t s h
      exact ⟨le, by simpa using st.trans r⟩
    · rename_i count placed relaxed hm
      have st := trialWrap_placed_step env region limit k isStart at' _ count placed relaxed hm
      rw [lineIds_take, hb, ids_take] at st
      have done : ∀ a b t s, .ok ((at', before, start), hold (checkWaits placed)) = (Except.ok ((a, b, t), s) :
            Except Failure ((St × Nat × Nat) × St)) → (breaker at' before start).length ≤ count →
          before ≤ b ∧ Step at' s (ids (base + before) (b - before + (breaker a b t).length)) [] := by
        intro a b t s e full
        injection e with e
        simp only [Prod.mk.injEq] at e
        obtain ⟨⟨e1, e2, e3⟩, e4⟩ := e
        subst e1 e2 e3 e4
        have mc : min count (breaker at' before start).length = (breaker at' before start).length := by omega
        rw [mc] at st
        refine ⟨Nat.le_refl _, ?_⟩
        simpa using (st.trans (step_checkWaits placed)).trans (hh _)
      have movePart : empty at' = false →
          partsK env region breaker items lastWanted follows hold none k isStart start before (moveCursor env region at') =
            .ok ((a, b, t), s) →
          before ≤ b ∧ Step at' s (ids (base + before) (b - before + (breaker a b t).length)) [] := by
        intro e3 e
        have dec : lex4lt (items - start, keepRank k, rank (moveCursor env region at'),
            limitRank none (breaker (moveCursor env region at') before start).length)
            (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length) := by
          apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
          exact I4_moveCursor_rank env region at' (Or.inl e3)
        obtain ⟨le, r⟩ := ih _ dec none k isStart start before _ rfl a b t s e
        exact ⟨le, by simpa using (step_moveCursor env region at').trans r⟩
      have retry : ∀ n, n < limitRank limit (breaker at' before start).length →
          partsK env region breaker items lastWanted follows hold (some n) k isStart start before at' = .ok ((a, b, t), s) →
          before ≤ b ∧ Step at' s (ids (base + before) (b - before + (breaker a b t).length)) [] := by
        intro n hn e
        have dec : lex4lt (items - start, keepRank k, rank at', limitRank (some n) (breaker at' before start).length)
            (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length) := by
          apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right; exact hn
        exact ih _ dec (some n) k isStart start before at' rfl a b t s e
      split at h
      · rename_i full
        split at h
        · exact done a b t s h full
        · split at h
          · split at h
            · rename_i h2; exact retry _ h2 h
            · cases h
          · split at h
            · rename_i h3; exact movePart h3 h
            · exact done a b t s h full
      · rename_i full
        have mc : min count (breaker at' before start).length = count := by omega
        rw [mc] at st
        split at h
        · rename_i h4
          have go : partsK env region breaker items lastWanted follows hold none relaxed false
              (nextItem (breaker at' before start) count start) (before + count) (moveCursor env region placed) =
                .ok ((a, b, t), s) →
              before ≤ b ∧ Step at' s (ids (base + before) (b - before + (breaker a b t).length)) [] := by
            intro e
            have dec : lex4lt (items - nextItem (breaker at' before start) count start, keepRank relaxed,
                rank (moveCursor env region placed), limitRank none (breaker (moveCursor env region placed) (before + count)
                  (nextItem (breaker at' before start) count start)).length)
                (items - start, keepRank k, rank at', limitRank limit (breaker at' before start).length) := by
              apply Prod.Lex.left; obtain ⟨_, _⟩ := h4; omega
            obtain ⟨le, r⟩ := ih _ dec none relaxed false _ (before + count) _ rfl a b t s e
            refine ⟨by omega, ?_⟩
            have c := (st.trans (step_moveCursor env region placed)).trans r
            have eq : b - before + (breaker a b t).length = count + (b - (before + count) + (breaker a b t).length) := by
              omega
            rw [eq, ← ids_append, Nat.add_assoc]; simpa using c
          split at h
          · split at h
            · split at h
              · rename_i h6; exact retry _ h6 h
              · cases h
            · split at h
              · rename_i h7; exact movePart h7 h
              · exact go h
          · exact go h
        · cases h
  intro limit k isStart start before at' a b t s h
  exact key _ limit k isStart start before at' rfl a b t s h

/-! ### `parts` with the lines it committed

golem-typeset's `parts` carries the lines and the breaks it committed
(`committed`, `breaks`).  A part it places appends the first `count` lines
and breaks of the part composed (`committed <> take count (cLines
tailComposed)`), and the number of lines before a part is their number
(`countBefore = length committed`).  The breaker reads the lines
committed, since the table `updated` it numbers from holds `combined`.
`partsC` is `parts` with these, returning the trial that ends it with the
lines and breaks committed; `part at' b start` is the lines and the breaks
of the part composed at the cursor `at'` after `b` lines (`composeAt`). -/

/-- The lines committed after a part of `count` lines: `committed <> take
    count (cLines tailComposed)`. -/
def commitLines (part : St → Nat → Nat → List Line × List Nat) (at' : St) (committed : List Line)
    (start count : Nat) : List Line :=
  committed ++ (part at' committed.length start).1.take count

/-- The breaks committed after a part of `count` lines: `breaks <>
    consumedBreaks`. -/
def commitBreaks (part : St → Nat → Nat → List Line × List Nat) (at' : St) (committed : List Line)
    (breaks : List Nat) (start count : Nat) : List Nat :=
  breaks ++ (part at' committed.length start).2.take count

set_option linter.unusedVariables false in
/-- `parts` carrying the lines and the breaks committed, returning the
    cursor, the lines and breaks committed and the item of the trial whose
    composition it stored last. -/
def partsC (env : Env) (region : Region) (breaker : St → List Line → List Nat → Nat → List (Line × Nat))
    (part : St → Nat → Nat → List Line × List Nat) (items lastWanted : Nat)
    (follows : St → Bool) (hold : St → St)
    (limit : Option Nat) (k : Keep) (isStart : Bool) (start : Nat) (committed : List Line) (breaks : List Nat)
    (at' : St) : Except Failure ((St × (List Line × List Nat) × Nat) × St) :=
  match hm : trialWrap env region limit k isStart at' ((breaker at' committed breaks start).map (·.1)) with
  | .error e => .error e
  | .ok (.moved moved relaxed) =>
    partsC env region breaker part items lastWanted follows hold none relaxed isStart start committed breaks moved
  | .ok (.placed count placed relaxed) =>
    if (breaker at' committed breaks start).length ≤ count then
      if follows (checkWaits placed) || (breaker at' committed breaks start).isEmpty || forcedPrefix limit count then
        .ok ((at', (committed, breaks), start), hold (checkWaits placed))
      else if h1 : minimumFront isStart lastWanted k ≤ count - max lastWanted (max 1 relaxed.last) ∧ relaxed.all = false then
        if h2 : count - max lastWanted (max 1 relaxed.last) < limitRank limit (breaker at' committed breaks start).length then
          partsC env region breaker part items lastWanted follows hold (some (count - max lastWanted (max 1 relaxed.last)))
            k isStart start committed breaks at'
        else .error (.noProgress 0)
      else if h3 : empty at' = false then
        partsC env region breaker part items lastWanted follows hold none k isStart start committed breaks
          (moveCursor env region at')
      else .ok ((at', (committed, breaks), start), hold (checkWaits placed))
    else if h4 : start < nextItem (breaker at' committed breaks start) count start ∧ start < items then
      if !forcedPrefix limit count && (breaker (moveCursor env region placed) (commitLines part at' committed start count)
          (commitBreaks part at' committed breaks start count)
          (nextItem (breaker at' committed breaks start) count start)).length < relaxed.last then
        if h5 : minimumFront isStart lastWanted k < count then
          if h6 : count - 1 < limitRank limit (breaker at' committed breaks start).length then
            partsC env region breaker part items lastWanted follows hold (some (count - 1)) k isStart start committed breaks at'
          else .error (.noProgress 0)
        else if h7 : empty at' = false then
          partsC env region breaker part items lastWanted follows hold none k isStart start committed breaks
            (moveCursor env region at')
        else
          partsC env region breaker part items lastWanted follows hold none relaxed false
            (nextItem (breaker at' committed breaks start) count start) (commitLines part at' committed start count)
            (commitBreaks part at' committed breaks start count) (moveCursor env region placed)
      else
        partsC env region breaker part items lastWanted follows hold none relaxed false
          (nextItem (breaker at' committed breaks start) count start) (commitLines part at' committed start count)
          (commitBreaks part at' committed breaks start count) (moveCursor env region placed)
    else .error (.noProgress 0)
termination_by (items - start, keepRank k, rank at', limitRank limit (breaker at' committed breaks start).length)
decreasing_by
  all_goals simp_wf
  · apply Prod.Lex.right
    cases I4_trialWrap_moved env region limit k isStart at' _ moved relaxed hm with
    | inl l => exact Prod.Lex.left _ _ l
    | inr e => rw [e.1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ e.2)
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
    simp only [limitRank] at h2 ⊢; exact h2
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region at' (Or.inl h3)
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
    simp only [limitRank] at h6 ⊢; exact h6
  · apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
    exact I4_moveCursor_rank env region at' (Or.inl h7)
  · apply Prod.Lex.left; have a := h4.1; have b := h4.2; omega
  · apply Prod.Lex.left; have a := h4.1; have b := h4.2; omega

/-- The trial `partsC` returns, read as `partsK`'s: the number of the lines
    committed in place of the lines. -/
def projC (r : (St × (List Line × List Nat) × Nat) × St) : (St × Nat × Nat) × St :=
  ((r.1.1, r.1.2.1.1.length, r.1.2.2), r.2)

theorem take_length_of_le {β : Type} : ∀ (l : List β) (k : Nat), k ≤ l.length → (l.take k).length = k
  | _, 0, _ => rfl
  | [], _ + 1, h => by cases h
  | _ :: xs, k + 1, h => by
    show (xs.take k).length + 1 = k + 1
    rw [take_length_of_le xs k (by simp only [List.length_cons] at h; omega)]

theorem commitLines_length (part : St → Nat → Nat → List Line × List Nat) (at' : St) (committed : List Line)
    (start count : Nat) (h : count ≤ (part at' committed.length start).1.length) :
    (commitLines part at' committed start count).length = committed.length + count := by
  simp only [commitLines, List.length_append]
  rw [take_length_of_le _ _ h]

/-- `partsC` is `partsK` with the number of the lines committed, where the
    breaker reads the lines committed only through their number (`hnb`)
    and the part composed has a line for each line of the breaker
    (`hlen`). -/
theorem partsC_partsK (env : Env) (region : Region) (breaker : St → List Line → List Nat → Nat → List (Line × Nat))
    (part : St → Nat → Nat → List Line × List Nat) (items lastWanted : Nat)
    (follows : St → Bool) (hold : St → St) (nb : St → Nat → Nat → List (Line × Nat))
    (hnb : ∀ a cl br t, breaker a cl br t = nb a cl.length t)
    (hlen : ∀ a b t, (nb a b t).length ≤ (part a b t).1.length) :
    ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start : Nat) (committed : List Line) (breaks : List Nat)
      (at' : St),
    (partsC env region breaker part items lastWanted follows hold limit k isStart start committed breaks at').map projC =
      partsK env region nb items lastWanted follows hold limit k isStart start committed.length at' := by
  have key : ∀ m, ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start : Nat) (committed : List Line)
      (breaks : List Nat) (at' : St),
      (items - start, keepRank k, rank at', limitRank limit (nb at' committed.length start).length) = m →
      (partsC env region breaker part items lastWanted follows hold limit k isStart start committed breaks at').map projC =
        partsK env region nb items lastWanted follows hold limit k isStart start committed.length at' := by
    intro m
    induction m using lex4_wf.induction with
    | _ m ih =>
    intro limit k isStart start committed breaks at' hm0
    subst hm0
    have eb := hnb at' committed breaks start
    rw [partsC, partsK]
    split
    next e he =>
      rw [eb] at he
      split
      next e' he' => rw [he] at he'; injection he' with he'; subst he'; rfl
      next _ _ he' => rw [he] at he'; cases he'
      next _ _ _ he' => rw [he] at he'; cases he'
    next moved relaxed hm =>
      rw [eb] at hm
      split
      next _ he' => rw [hm] at he'; cases he'
      next moved' relaxed' he' =>
        rw [hm] at he'; injection he' with he'; injection he' with e1 e2; subst e1 e2
        apply ih _ _ none relaxed isStart start committed breaks moved rfl
        apply Prod.Lex.right
        cases I4_trialWrap_moved env region limit k isStart at' _ moved relaxed hm with
        | inl l => exact Prod.Lex.left _ _ l
        | inr e => rw [e.1]; exact Prod.Lex.right _ (Prod.Lex.left _ _ e.2)
      next _ _ _ he' => rw [hm] at he'; cases he'
    next count placed relaxed hm =>
      rw [eb] at hm
      apply Eq.symm
      split
      next _ he' => rw [hm] at he'; cases he'
      next _ _ he' => rw [hm] at he'; cases he'
      next count' placed' relaxed' he' =>
      rw [hm] at he'; injection he' with he'; injection he' with e1 e2 e3; subst e1 e2 e3
      apply Eq.symm
      dsimp only
      simp only [eb]
      split
      · split
        · rfl
        · split
          · split
            · rename_i h2
              apply ih _ _ _ k isStart start committed breaks at' rfl
              apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
              simp only [limitRank] at h2 ⊢; exact h2
            · rfl
          · split
            · rename_i h3
              apply ih _ _ none k isStart start committed breaks _ rfl
              apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
              exact I4_moveCursor_rank env region at' (Or.inl h3)
            · rfl
      · rename_i full
        have cl : (commitLines part at' committed start count).length = committed.length + count :=
          commitLines_length part at' committed start count
            (Nat.le_trans (Nat.le_of_lt (Nat.lt_of_not_le full)) (hlen at' committed.length start))
        simp only [hnb, cl]
        split
        · rename_i h4
          have go := ih _ (by apply Prod.Lex.left; obtain ⟨_, _⟩ := h4; omega) none relaxed false
            (nextItem (nb at' committed.length start) count start) (commitLines part at' committed start count)
            (commitBreaks part at' committed breaks start count) (moveCursor env region placed) rfl
          rw [cl] at go
          split
          · split
            · split
              · rename_i h6
                apply ih _ _ _ k isStart start committed breaks at' rfl
                apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.right
                simp only [limitRank] at h6 ⊢; exact h6
              · rfl
            · split
              · rename_i h7
                apply ih _ _ none k isStart start committed breaks _ rfl
                apply Prod.Lex.right; apply Prod.Lex.right; apply Prod.Lex.left
                exact I4_moveCursor_rank env region at' (Or.inl h7)
              · exact go
          · exact go
        · rfl
  intro limit k isStart start committed breaks at'
  exact key _ limit k isStart start committed breaks at' rfl

/-! ### The next paragraph's first id

The first id `besideFirsts` gives a paragraph is the owner's first id plus
one plus the rows of the paragraphs before it among the keys its owner
selects (`root_adr0352_i5_two_pass_first_value`).  Storing a composition
for the paragraph `i` changes only its own rows (`adjustBeside`), so the
first id of the key `j` after it moves to `i`'s first id plus `i`'s rows in
the new table. -/

theorem countsFor_append (a b : List Nat) (f : Nat → Nat) : countsFor (a ++ b) f = countsFor a f ++ countsFor b f := by
  induction a with
  | nil => rfl
  | cons x xs ih => show f x :: countsFor (xs ++ b) f = f x :: (countsFor xs f ++ countsFor b f); rw [ih]

theorem besideFirst_value {α : Type} (body : Nat → Option α) (current : Nat → Option Kind) (count : Nat) (size : α → Nat)
    (units : List (Nat × Option Nat)) (afterUnits before after : List Nat) (target next : Nat) :
    besideFirst body current count size units afterUnits before after target next =
      some ((countsFor before (rowCount size body)).foldl Nat.add
        ((unitContributions body current count size units).foldl Nat.add next + 1)) := by
  simp only [besideFirst]
  exact root_adr0352_i5_two_pass_first_value _ _ _ _ _ _

/-- After the paragraph `i` stores a composition (`adjustBeside change i`),
    the first id of the key `j` after it is `i`'s first id plus `i`'s rows
    in the new table. -/
theorem root_adr0352_i5_first_advance {α : Type} (body : Nat → Option α) (current : Nat → Option Kind)
    (count owner : Nat) (size : α → Nat) (change : α → α) (units : List (Nat × Option Nat))
    (afterUnits afterUnits' before after : List Nat) (i j next : Nat)
    (typed : ∀ k, (body k).isSome = true → current k = some .paragraph)
    (figure : current owner = some .figure)
    (earlier : ∀ fixed prior, (fixed, some prior) ∈ units → prior < owner)
    (selected : candidateKeys body current owner count = before ++ i :: j :: after) :
    (besideFirst (adjustBeside change i body) current count size units afterUnits' (before ++ [i]) after j next).getD 0 =
      (besideFirst body current count size units afterUnits before (j :: after) i next).getD 0 +
        rowCount size (adjustBeside change i body) i := by
  have member : i ∈ candidateKeys body current owner count := by
    rw [selected]; exact List.mem_append_of_mem_right before (List.mem_cons_self i _)
  have outer := root_adr0352_i5_prior_unit_contributions_unchanged body current count owner i size change
    units typed figure earlier member
  have inner := root_adr0352_i5_selected_count_prefix
    (classes body (BesideProducer.controlAt current) (owner + 1) (count - (owner + 1))) (owner + 1)
    i before (j :: after) size body change selected
  rw [besideFirst_value, besideFirst_value, outer, countsFor_append, inner]
  simp only [Option.getD_some, List.foldl_append, countsFor, List.foldl_cons, List.foldl_nil]
  rfl

/-- The breaker of `causalFreeFlow` gives the same lines whatever value it
    stores for the paragraph: the paragraph's first id does not read the
    paragraph's own value (`root_adr0352_i5_two_pass_derived_outer_prefix`). -/
theorem engineBreaker_change {α : Type} (compose : St → Nat → Nat → List (Line × Nat))
    (c₁ c₂ : St → Nat → Nat → α → α) (body : Nat → Option α) (current : Nat → Option Kind)
    (count owner : Nat) (size : α → Nat) (units : List (Nat × Option Nat))
    (afterUnits : St → Nat → Nat → List Nat) (before after : List Nat) (target next : Nat)
    (typed : ∀ k, (body k).isSome = true → current k = some .paragraph)
    (figure : current owner = some .figure)
    (earlier : ∀ fixed prior, (fixed, some prior) ∈ units → prior < owner)
    (selected : candidateKeys body current owner count = before ++ target :: after) (a : St) (b t : Nat) :
    engineBreaker compose c₁ body current count size units afterUnits before after target next a b t =
      engineBreaker compose c₂ body current count size units afterUnits before after target next a b t := by
  have e₁ := root_adr0352_i5_two_pass_derived_outer_prefix body current count owner target next size (c₁ a b t)
    before after [] (afterUnits a b t) units typed figure earlier selected
  have e₂ := root_adr0352_i5_two_pass_derived_outer_prefix body current count owner target next size (c₂ a b t)
    before after [] (afterUnits a b t) units typed figure earlier selected
  simp only [engineBreaker, besideFirst]
  rw [e₁, e₂]

/-- `paragraph` of golem-typeset from a cursor its table agrees with: the
    lines it places are numbered from the paragraph's first id, as many as
    the composition it stored, and the table it hands on, with a value
    `change` of that many lines stored at the paragraph (`combined`, `hsize`),
    gives the next key the first id after them. -/
theorem root_adr0352_i5_engine_paragraph_advance {α : Type} (env : Env) (region : Region) (a : PartsArgs α)
    (i j : Nat) (after : List Nat) (ho : Owned a i) (hafter : a.after = j :: after)
    (hbody : (a.body i).isSome = true)
    (c : St) (at' : St) (b t : Nat) (s : St) (change : α → α)
    (hsize : ∀ v, a.size (change v) = b + (a.compose at' b t).length)
    (h : partsK env region (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits
      a.before a.after i a.next) a.items a.lastWanted a.follows a.hold none a.keep true 0 0 c = .ok ((at', b, t), s)) :
    Step c s (ids (a.first i) (b + (a.compose at' b t).length)) [] ∧
      (besideFirst (adjustBeside change i a.body) a.current a.count a.size a.units [] (a.before ++ [i])
        after j a.next).getD 0 = a.first i + (b + (a.compose at' b t).length) := by
  have hb := root_adr0352_i5_engine_breaker_hb a.compose a.combine a.body a.current a.count a.owner a.size a.units
    a.afterUnits a.before a.after i a.next ho.typed ho.figure ho.earlier ho.selected
  obtain ⟨_, st⟩ := partsK_lines env region _ a.items a.lastWanted a.follows a.hold _ hb ho.hold
    none a.keep true 0 0 c at' b t s h
  have len : (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits a.before a.after
      i a.next at' b t).length = (a.compose at' b t).length := renumber_length _ _
  rw [len, Nat.sub_zero, Nat.add_zero] at st
  refine ⟨st, ?_⟩
  have sel := ho.selected
  rw [hafter] at sel
  rw [root_adr0352_i5_first_advance a.body a.current a.count a.owner a.size change a.units []
    [] a.before after i j a.next ho.typed ho.figure ho.earlier sel]
  obtain ⟨v, hv⟩ := Option.isSome_iff_exists.mp hbody
  simp only [PartsArgs.first, hafter, rowCount, adjustBeside, if_pos rfl, hv, Option.map_some', hsize]

/-- The field `next` for golem-typeset's paragraph: from a cursor whose
    text is as long as the paragraph's first id, the table it hands on
    gives the next key the length of the text it leaves. -/
theorem root_adr0352_i5_engine_paragraph_next {α : Type} (env : Env) (region : Region) (a : PartsArgs α)
    (i j : Nat) (after : List Nat) (ho : Owned a i) (hafter : a.after = j :: after)
    (hbody : (a.body i).isSome = true)
    (c : St) (at' : St) (b t : Nat) (s : St) (change : α → α)
    (hsize : ∀ v, a.size (change v) = b + (a.compose at' b t).length) (hf : a.first i = (text c).length)
    (h : partsK env region (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits
      a.before a.after i a.next) a.items a.lastWanted a.follows a.hold none a.keep true 0 0 c = .ok ((at', b, t), s)) :
    (besideFirst (adjustBeside change i a.body) a.current a.count a.size a.units [] (a.before ++ [i])
      after j a.next).getD 0 = (text s).length := by
  obtain ⟨st, adv⟩ := root_adr0352_i5_engine_paragraph_advance env region a i j after ho hafter hbody c at' b t s
    change hsize h
  rw [adv, st.1, List.length_append, ids_length, hf]

/-- `root_adr0352_i5_engine_paragraph_next` with `idCount`: from a cursor
    where as many ids are placed as the paragraph's first id, the table it
    hands on gives the next key the number of ids placed at the cursor it
    leaves. -/
theorem root_adr0352_i5_engine_paragraph_nextN {α : Type} (env : Env) (region : Region) (a : PartsArgs α)
    (i j : Nat) (after : List Nat) (ho : Owned a i) (hafter : a.after = j :: after)
    (hbody : (a.body i).isSome = true)
    (c : St) (at' : St) (b t : Nat) (s : St) (change : α → α)
    (hsize : ∀ v, a.size (change v) = b + (a.compose at' b t).length) (hf : a.first i = idCount c)
    (h : partsK env region (engineBreaker a.compose a.combine a.body a.current a.count a.size a.units a.afterUnits
      a.before a.after i a.next) a.items a.lastWanted a.follows a.hold none a.keep true 0 0 c = .ok ((at', b, t), s)) :
    (besideFirst (adjustBeside change i a.body) a.current a.count a.size a.units [] (a.before ++ [i])
      after j a.next).getD 0 = idCount s := by
  obtain ⟨st, adv⟩ := root_adr0352_i5_engine_paragraph_advance env region a i j after ho hafter hbody c at' b t s
    change hsize h
  rw [adv, idCount_step st, ids_length, hf]
  rfl

end JobsRunsAdvance
