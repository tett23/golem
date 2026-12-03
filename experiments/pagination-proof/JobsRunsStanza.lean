/- Root ADR 0352: the verse lines after the first of a stanza.  golem-typeset's
   `numberText` gives a verse line after the first no flow of its own: it adds
   the line to the `FStanza` the flows end with (or the `FStanza` alone in an
   `FBoxed` they end with), and gives a new `FStanza` only when they end with
   neither.  The copy keeps a flow for each unit (`emitFlows`) and joins the
   stanzas after it (`joinStanzas`); the joined flows have the lines, the
   figures and the `FWrapped` flows of the copy's, so the loop on the keys
   golem-typeset gives the joined flows holds as it holds on the copy's. -/
import JobsRunsCommitted

namespace JobsRunsStanza
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit
  JobsRunsInputs JobsRunsOwners JobsRunsDecide JobsRunsValues JobsRunsSide JobsRunsSideLoop JobsRunsItemJobs
  JobsRunsBeside JobsRunsCommitted

/-! ### The join of the stanzas

`flow'` of `numberText` (Build.hs) adds the lines `boxes` of a verse line after
the first (`uStanza u = Just i`, `i > 0`) to the `FStanza k' vs` the flows end
with, or to the `FStanza k' vs` alone in an `FBoxed` they end with.  The copy
gives that unit its own flow, the `FStanza` of its lines (in an `FBoxed` when
the unit has a box), and `joinStanzas` adds its verses to the stanza before it.
The flows are tagged with their units (`sideP`), so that `cont` reads whether
a flow's unit is a verse line after the first. -/

/-- The verses of an `FStanza`, alone or alone in an `FBoxed`. -/
def stanzaRows : Flow → Option (List (List Line))
  | .stanza _ vs => some vs
  | .boxed _ _ _ [.stanza _ vs] => some vs
  | _ => none

/-- Add the verses `r` to an `FStanza`, alone or alone in an `FBoxed`. -/
def addRows (r : List (List Line)) : Flow → Flow
  | .stanza kp vs => .stanza kp (vs ++ r)
  | .boxed b kb ka [.stanza kp vs] => .boxed b kb ka [.stanza kp (vs ++ r)]
  | f => f

/-- A keyed flow tagged with its unit. -/
abbrev Tagged := Nat × (Option Nat × Flow)

/-- The flow `x` takes the verses of the flow `y` after it: both are
    stanzas and `y`'s unit is a verse line after the first. -/
def joins (cont : Nat → Bool) (x y : Tagged) : Bool :=
  (stanzaRows x.2.2).isSome && (stanzaRows y.2.2).isSome && cont y.1

/-- The flows with each verse line after the first in the stanza before it. -/
def joinStanzas (cont : Nat → Bool) : List Tagged → List Tagged
  | [] => []
  | e :: rest =>
    match joinStanzas cont rest with
    | [] => [e]
    | h :: tl =>
      if joins cont e h then (e.1, (e.2.1, addRows ((stanzaRows h.2.2).getD []) e.2.2)) :: tl else e :: h :: tl

/-- Two flows next to each other that the join joins are under one item. -/
def JoinKeys (cont : Nat → Bool) : List Tagged → Prop
  | [] => True
  | [_] => True
  | a :: b :: rest => (joins cont a b = true → a.2.1 = b.2.1) ∧ JoinKeys cont (b :: rest)

theorem stanzaRows_addRows (r : List (List Line)) (f : Flow) :
    (stanzaRows (addRows r f)).isSome = (stanzaRows f).isSome := by
  unfold addRows
  split
  · rfl
  · rfl
  · rfl

theorem stanza_not_wrapped (x : Nat) (f : Flow) (h : (stanzaRows f).isSome = true) : isWrappedAt x f = false := by
  unfold stanzaRows at h
  split at h
  · rfl
  · rfl
  · cases h

theorem stanza_not_continued (f : Flow) (h : (stanzaRows f).isSome = true) : isContinued f = false := by
  unfold stanzaRows at h
  split at h
  · rfl
  · rfl
  · cases h

theorem stanza_text (f : Flow) (r : List (List Line)) (h : stanzaRows f = some r) : flowText f = lineIds r.join := by
  unfold stanzaRows at h
  split at h
  · cases h; simp only [flowText]
  · cases h; simp only [flowText, sourceText, List.append_nil]
  · cases h

theorem stanza_figs (f : Flow) (h : (stanzaRows f).isSome = true) : flowFigs f = [] := by
  unfold stanzaRows at h
  split at h
  · simp only [flowFigs]
  · simp only [flowFigs, sourceFigs, List.append_nil]
  · cases h

theorem join_app (a b : List (List Line)) : (a ++ b).join = a.join ++ b.join := by
  induction a with
  | nil => rfl
  | cons x xs ih => show x ++ (xs ++ b).join = x ++ xs.join ++ b.join; rw [ih, List.append_assoc]

theorem lineIds_append (a b : List Line) : lineIds (a ++ b) = lineIds a ++ lineIds b := by
  simp only [lineIds, List.map_append]

theorem addRows_text (r : List (List Line)) (f : Flow) (h : (stanzaRows f).isSome = true) :
    flowText (addRows r f) = flowText f ++ lineIds r.join := by
  unfold stanzaRows at h
  split at h
  · simp only [addRows, flowText, join_app, lineIds_append]
  · simp only [addRows, flowText, sourceText, List.append_nil, join_app, lineIds_append]
  · cases h

theorem addRows_figs (r : List (List Line)) (f : Flow) (h : (stanzaRows f).isSome = true) :
    flowFigs (addRows r f) = [] :=
  stanza_figs _ (by rw [stanzaRows_addRows]; exact h)

/-- The first flow of the joined flows is the first flow, perhaps with
    verses added: of its unit, under its key and a stanza when it is. -/
theorem joinStanzas_head (cont : Nat → Bool) (x : Tagged) (r : List Tagged) (h : Tagged) (tl : List Tagged)
    (hj : joinStanzas cont (x :: r) = h :: tl) :
    h.1 = x.1 ∧ h.2.1 = x.2.1 ∧ (stanzaRows h.2.2).isSome = (stanzaRows x.2.2).isSome := by
  simp only [joinStanzas] at hj
  split at hj
  · cases hj; exact ⟨rfl, rfl, rfl⟩
  · split at hj
    · cases hj; exact ⟨rfl, rfl, stanzaRows_addRows _ _⟩
    · cases hj; exact ⟨rfl, rfl, rfl⟩

theorem joinStanzas_nil (cont : Nat → Bool) : ∀ (r : List Tagged), joinStanzas cont r = [] → r = []
  | [], _ => rfl
  | _ :: _, h => by
    simp only [joinStanzas] at h
    split at h
    · cases h
    · split at h <;> cases h

/-! ### Joined flows

`Joined L M`: the keyed flows `M` are `L` with some stanzas taking the
verses of a stanza after them under the same key.  The lists the loop reads
(`remainingKeyed`, the flows before a figure, their `inside` and `outside`,
the first flow at a figure) of `M` are those of `L` joined, so they have the
lines and figures of `L`'s. -/

inductive Joined : List (Option Nat × Flow) → List (Option Nat × Flow) → Prop
  | nil : Joined [] []
  | keep (e : Option Nat × Flow) {L M : List (Option Nat × Flow)} : Joined L M → Joined (e :: L) (e :: M)
  | join (e h : Option Nat × Flow) {L tl : List (Option Nat × Flow)} (r : List (List Line)) :
      Joined L (h :: tl) → (stanzaRows e.2).isSome = true → stanzaRows h.2 = some r → h.1 = e.1 →
      Joined (e :: L) ((e.1, addRows r e.2) :: tl)

/-- The tagged flows joined are joined. -/
theorem joinStanzas_joined (cont : Nat → Bool) :
    ∀ (P : List Tagged), JoinKeys cont P → Joined (P.map Prod.snd) ((joinStanzas cont P).map Prod.snd)
  | [], _ => .nil
  | e :: rest, hk => by
    have hkr : JoinKeys cont rest := by
      cases rest with
      | nil => trivial
      | cons b more => exact hk.2
    have ih := joinStanzas_joined cont rest hkr
    simp only [joinStanzas]
    split
    · next hn =>
      rw [joinStanzas_nil cont rest hn]
      exact .keep _ .nil
    · next h tl hr =>
      rw [hr] at ih
      split
      · next hjo =>
        cases rest with
        | nil => cases hr
        | cons b more =>
          obtain ⟨h1, h2, h3⟩ := joinStanzas_head cont b more h tl hr
          have hjb : joins cont e b = true := by
            unfold joins at hjo ⊢; rw [← h1, ← h3]; exact hjo
          have hkey : e.2.1 = b.2.1 := hk.1 hjb
          unfold joins at hjo
          simp only [Bool.and_eq_true] at hjo
          obtain ⟨⟨he, hh⟩, _⟩ := hjo
          simp only [List.map_cons]
          refine .join e.2 h.2 ((stanzaRows h.2.2).getD []) ih he ?_ (by rw [h2, ← hkey])
          cases hs : stanzaRows h.2.2 with
          | none => rw [hs] at hh; cases hh
          | some v => rfl
      · simp only [List.map_cons]
        exact .keep _ ih

theorem joined_nil_left : ∀ {M : List (Option Nat × Flow)}, Joined [] M → M = []
  | _, .nil => rfl

theorem joined_nil_right : ∀ {L : List (Option Nat × Flow)}, Joined L [] → L = []
  | _, .nil => rfl

/-- A flow that is not a stanza starts the joined flows as it is. -/
theorem joined_plain {y : Option Nat × Flow} {L M : List (Option Nat × Flow)} (h : Joined (y :: L) M)
    (hy : (stanzaRows y.2).isSome = false) : ∃ M', M = y :: M' ∧ Joined L M' := by
  cases h with
  | keep _ h => exact ⟨_, rfl, h⟩
  | join _ _ _ _ he _ _ => rw [hy] at he; cases he

theorem joined_text : ∀ {L M : List (Option Nat × Flow)}, Joined L M → textOf M = textOf L
  | _, _, .nil => rfl
  | _, _, .keep e h => by rw [textOf_cons, textOf_cons, joined_text h]
  | _, _, .join e h' r h he hr _ => by
    have ih := joined_text h
    rw [textOf_cons] at ih
    rw [textOf_cons, textOf_cons, ← ih, addRows_text r e.2 he, stanza_text h'.2 r hr, List.append_assoc]

theorem joined_figs : ∀ {L M : List (Option Nat × Flow)}, Joined L M →
    sourceFigs (M.map Prod.snd) = sourceFigs (L.map Prod.snd)
  | _, _, .nil => rfl
  | _, _, .keep e h => by simp only [List.map_cons, JobsRunsOwners.sourceFigs_cons, joined_figs h]
  | _, _, .join e h' r h he hr _ => by
    have ih := joined_figs h
    simp only [List.map_cons, JobsRunsOwners.sourceFigs_cons] at ih ⊢
    rw [← ih, addRows_figs r e.2 he, stanza_figs h'.2 (by rw [hr]; rfl)]
    simp only [stanza_figs e.2 he, List.nil_append]

theorem joined_placed {L M : List (Option Nat × Flow)} (h : Joined L M) :
    placedCount (M.map Prod.snd) = placedCount (L.map Prod.snd) :=
  placedCount_eq _ _ (joined_text h) (joined_figs h)

/-- A test the join keeps: the same on a stanza and the stanza after it
    under its key, and on a stanza with verses added. -/
def Stable (p : Option Nat × Flow → Bool) : Prop :=
  (∀ e r, (stanzaRows e.2).isSome = true → p (e.1, addRows r e.2) = p e) ∧
    ∀ e h, (stanzaRows e.2).isSome = true → (stanzaRows h.2).isSome = true → h.1 = e.1 → p h = p e

theorem stable_key (k : Nat) : Stable (Q k) :=
  ⟨fun _ _ _ => rfl, fun e h _ _ hk => by unfold Q; rw [hk]⟩

theorem stable_wrapped (x : Nat) : Stable (fun e => !isWrappedAt x e.2) :=
  ⟨fun e r he => by
      simp only [stanza_not_wrapped x _ he, stanza_not_wrapped x (addRows r e.2) (by rw [stanzaRows_addRows]; exact he)],
    fun e h he hh _ => by simp only [stanza_not_wrapped x _ he, stanza_not_wrapped x _ hh]⟩

theorem joined_takeWhile (p : Option Nat × Flow → Bool) (hp : Stable p) :
    ∀ {L M : List (Option Nat × Flow)}, Joined L M → Joined (L.takeWhile p) (M.takeWhile p)
  | _, _, .nil => .nil
  | _, _, .keep e h => by
    simp only [List.takeWhile]
    cases p e
    · exact .nil
    · exact .keep e (joined_takeWhile p hp h)
  | _, _, .join e h' r h he hr hk => by
    have ih := joined_takeWhile p hp h
    have hh : p h' = p e := hp.2 e h' he (by rw [hr]; rfl) hk
    simp only [List.takeWhile, hp.1 e r he]
    cases hpe : p e
    · exact .nil
    · simp only [List.takeWhile, hh, hpe] at ih
      exact .join e h' r ih he hr hk

theorem joined_dropWhile (p : Option Nat × Flow → Bool) (hp : Stable p) :
    ∀ {L M : List (Option Nat × Flow)}, Joined L M → Joined (L.dropWhile p) (M.dropWhile p)
  | _, _, .nil => .nil
  | _, _, .keep e h => by
    simp only [List.dropWhile]
    cases p e
    · exact .keep e h
    · exact joined_dropWhile p hp h
  | _, _, .join e h' r h he hr hk => by
    have ih := joined_dropWhile p hp h
    have hh : p h' = p e := hp.2 e h' he (by rw [hr]; rfl) hk
    simp only [List.dropWhile, hp.1 e r he]
    cases hpe : p e
    · exact .join e h' r h he hr hk
    · simp only [List.dropWhile, hh, hpe] at ih
      exact ih

theorem joined_afterWrapped (x : Nat) {L M : List (Option Nat × Flow)} (h : Joined L M) :
    Joined (afterWrapped x L) (afterWrapped x M) := by
  have hd := joined_dropWhile _ (stable_wrapped x) h
  unfold afterWrapped
  generalize hD : L.dropWhile (fun e => !isWrappedAt x e.2) = D at hd
  generalize M.dropWhile (fun e => !isWrappedAt x e.2) = D' at hd
  match D, hd with
  | [], hd => rw [joined_nil_left hd]; exact .nil
  | y :: rest, hd =>
    have hyw : isWrappedAt x y.2 = true := by
      simpa using JobsRunsFlow.FlowModel.dropWhile_head _ _ y rest hD
    have hys : (stanzaRows y.2).isSome = false := by
      cases hs : (stanzaRows y.2).isSome
      · rfl
      · rw [stanza_not_wrapped x _ hs] at hyw; cases hyw
    obtain ⟨R', rfl, hR⟩ := joined_plain hd hys
    match rest, hR with
    | [], hR => rw [joined_nil_left hR]; exact .nil
    | c :: more, hR =>
      cases hc : (stanzaRows c.2).isSome
      · obtain ⟨M2, rfl, hM⟩ := joined_plain hR hc
        show Joined (if isContinued c.2 then more else c :: more) (if isContinued c.2 then M2 else c :: M2)
        cases isContinued c.2
        · exact .keep c hM
        · exact hM
      · have hcn : isContinued c.2 = false := stanza_not_continued _ hc
        cases hR with
        | keep _ hM =>
          show Joined (if isContinued c.2 then more else c :: more) (if isContinued c.2 then _ else c :: _)
          rw [hcn]; exact .keep c hM
        | join _ h' r hM he hr hk =>
          show Joined (if isContinued c.2 then more else c :: more)
            (if isContinued (addRows r c.2) then _ else _ :: _)
          rw [hcn, stanza_not_continued _ (by rw [stanzaRows_addRows]; exact hc)]
          exact .join c h' r hM he hr hk

theorem joined_afterOn (first : Nat → Nat) {L M : List (Option Nat × Flow)} (h : Joined L M) (prior : Option Nat) :
    Joined (afterOn L first prior) (afterOn M first prior) := by
  cases prior with
  | none => exact h
  | some p => exact joined_afterWrapped (first p) h

theorem joined_remainingOn (first : Nat → Nat) {L M : List (Option Nat × Flow)} (h : Joined L M)
    (prior done : Option Nat) : Joined (remainingOn L first prior done) (remainingOn M first prior done) := by
  cases done with
  | none => exact joined_afterOn first h prior
  | some k => exact joined_dropWhile (Q k) (stable_key k) (joined_afterOn first h prior)

theorem joined_beforeOn (first : Nat → Nat) {L M : List (Option Nat × Flow)} (h : Joined L M)
    (prior done : Option Nat) (job : Nat) : Joined (beforeOn L first prior done job) (beforeOn M first prior done job) :=
  joined_takeWhile _ (stable_wrapped (first job)) (joined_remainingOn first h prior done)

theorem joined_atOn (first : Nat → Nat) {L M : List (Option Nat × Flow)} (h : Joined L M)
    (prior done : Option Nat) (job : Nat) : Joined (atOn L first prior done job) (atOn M first prior done job) :=
  joined_dropWhile _ (stable_wrapped (first job)) (joined_remainingOn first h prior done)

/-! ### The flows of an item at the end -/

theorem takeWhile_stop {β : Type} (p : β → Bool) (b : List β) :
    ∀ (a : List β), a.all p = false → (a ++ b).takeWhile p = a.takeWhile p
  | [], h => by cases h
  | x :: xs, h => by
    cases hx : p x
    · simp only [List.cons_append, List.takeWhile, hx]
    · simp only [List.all_cons, hx, Bool.true_and] at h
      have := takeWhile_stop p b xs h
      simp only [List.cons_append, List.takeWhile, hx]
      exact congrArg (x :: ·) this

theorem all_app {β : Type} (p : β → Bool) (b : List β) : ∀ (a : List β), (a ++ b).all p = (a.all p && b.all p)
  | [] => by simp only [List.nil_append, List.all_nil, Bool.true_and]
  | x :: xs => by simp only [List.cons_append, List.all_cons, all_app p b xs, Bool.and_assoc]

theorem all_reverse {β : Type} (p : β → Bool) (l : List β) : l.reverse.all p = l.all p := by
  induction l with
  | nil => rfl
  | cons x xs ih =>
    rw [List.reverse_cons, all_app, ih]
    simp only [List.all_cons, List.all_nil]
    cases p x <;> cases List.all xs p <;> rfl

theorem all_mem {β : Type} (p : β → Bool) : ∀ (l : List β), l.all p = true → ∀ x, x ∈ l → p x = true
  | [], _, _, h => by cases h
  | y :: ys, h, x, hx => by
    simp only [List.all_cons, Bool.and_eq_true] at h
    rcases List.mem_cons.mp hx with e | e
    · rw [e]; exact h.1
    · exact all_mem p ys h.2 x e

theorem inside_cons (k : Nat) (e : Option Nat × Flow) (l : List (Option Nat × Flow)) :
    inside k (e :: l) = if (Q k e && l.all (Q k)) = true then e :: l else inside k l := by
  have hdef : ∀ l' : List (Option Nat × Flow), inside k l' = (l'.reverse.takeWhile (Q k)).reverse := fun _ => rfl
  rw [hdef, hdef, List.reverse_cons]
  cases hl : l.all (Q k)
  · simp only [Bool.and_false]
    rw [takeWhile_stop (Q k) [e] l.reverse (by rw [all_reverse]; exact hl)]
    rfl
  · have hin : (l.reverse.takeWhile (Q k)).reverse = l := by
      rw [← hdef]
      exact JobsRunsFlow.FlowModel.inside_all k l (fun x hx => by
        have := all_mem (Q k) l hl x hx; unfold Q at this; exact (beq_iff_eq _ _).mp this)
    rw [takeWhile_append_all (Q k) l.reverse [e] (all_mem (Q k) _ (by rw [all_reverse]; exact hl))]
    cases hq : Q k e
    · rw [if_neg (by simp)]
      simp only [List.takeWhile, hq, List.append_nil]
      rw [List.reverse_reverse, hin]
    · rw [if_pos (by simp)]
      simp only [List.takeWhile, hq, List.reverse_append, List.reverse_reverse]
      rfl

theorem joined_all (k : Nat) : ∀ {L M : List (Option Nat × Flow)}, Joined L M → M.all (Q k) = L.all (Q k)
  | _, _, .nil => rfl
  | _, _, .keep e h => by simp only [List.all_cons, joined_all k h]
  | _, _, .join e h' (tl := tl) r h _ _ hk => by
    have ih := joined_all k h
    simp only [List.all_cons] at ih ⊢
    rw [← ih]
    have h1 : Q k (e.1, addRows r e.2) = Q k e := rfl
    have h2 : Q k h' = Q k e := by unfold Q; rw [hk]
    rw [h1, h2]
    cases Q k e <;> rfl

/-- The flows of an item at the end of joined flows are those of the item
    joined. -/
theorem joined_inside (k : Nat) : ∀ {L M : List (Option Nat × Flow)}, Joined L M → Joined (inside k L) (inside k M)
  | _, _, .nil => .nil
  | _, _, .keep e h => by
    rw [inside_cons, inside_cons, joined_all k h]
    split
    · exact .keep e h
    · exact joined_inside k h
  | _, _, .join e h' (tl := tl) r h he hr hk => by
    have ih := joined_inside k h
    have ha := joined_all k h
    have h1 : Q k (e.1, addRows r e.2) = Q k e := rfl
    have h2 : Q k h' = Q k e := by unfold Q; rw [hk]
    rw [inside_cons] at ih
    rw [inside_cons, inside_cons, h1]
    simp only [List.all_cons, h2] at ha
    rw [h2] at ih
    rw [← ha]
    cases hq : Q k e
    · simp only [hq, Bool.false_and] at ih ⊢
      exact ih
    · cases ht : tl.all (Q k)
      · simp only [hq, ht, Bool.and_false] at ih ⊢
        exact ih
      · simp only [Bool.and_self]
        exact .join e h' r h he hr hk

theorem append_cancel {β : Type} {a b c d : List β} (h : a ++ b = c ++ d) (hb : b = d) : a = c := by
  subst hb; exact List.append_cancel_right h

theorem joined_outside (k : Nat) {L M : List (Option Nat × Flow)} (h : Joined L M) :
    textOf (outside k M) = textOf (outside k L) ∧
      sourceFigs ((outside k M).map Prod.snd) = sourceFigs ((outside k L).map Prod.snd) := by
  have hi := joined_inside k h
  have tM : textOf (outside k M) ++ textOf (inside k M) = textOf (outside k L) ++ textOf (inside k L) := by
    rw [← textOf_append, ← textOf_append, JobsRunsFlow.FlowModel.outside_inside, JobsRunsFlow.FlowModel.outside_inside, joined_text h]
  have fM : sourceFigs ((outside k M).map Prod.snd) ++ sourceFigs ((inside k M).map Prod.snd) =
      sourceFigs ((outside k L).map Prod.snd) ++ sourceFigs ((inside k L).map Prod.snd) := by
    rw [← sourceFigs_append, ← sourceFigs_append, ← List.map_append, ← List.map_append,
      JobsRunsFlow.FlowModel.outside_inside, JobsRunsFlow.FlowModel.outside_inside, joined_figs h]
  exact ⟨append_cancel tM (joined_text hi), append_cancel fM (joined_figs hi)⟩

/-! ### The items keep together in the joined flows -/

theorem joined_mem : ∀ {L M : List (Option Nat × Flow)}, Joined L M → ∀ y, y ∈ M → ∃ y', y' ∈ L ∧ y'.1 = y.1
  | _, _, .nil, _, hy => by cases hy
  | _, _, .keep e h, y, hy => by
    rcases List.mem_cons.mp hy with hy | hy
    · exact ⟨e, List.mem_cons_self _ _, by rw [hy]⟩
    · obtain ⟨y', h1, h2⟩ := joined_mem h y hy
      exact ⟨y', List.mem_cons_of_mem _ h1, h2⟩
  | _, _, .join e h' r h _ _ _, y, hy => by
    rcases List.mem_cons.mp hy with hy | hy
    · exact ⟨e, List.mem_cons_self _ _, by rw [hy]⟩
    · obtain ⟨y', h1, h2⟩ := joined_mem h y (List.mem_cons_of_mem _ hy)
      exact ⟨y', List.mem_cons_of_mem _ h1, h2⟩

/-- Each flow of joined flows is under the key of a flow at its place, with
    the flows before and after it under keys of flows before and after it. -/
theorem joined_split : ∀ {L M : List (Option Nat × Flow)}, Joined L M →
    ∀ (U : List (Option Nat × Flow)) x V, M = U ++ x :: V → ∃ U' x' V', L = U' ++ x' :: V' ∧ x'.1 = x.1 ∧
      (∀ a, a ∈ U → ∃ a', a' ∈ U' ∧ a'.1 = a.1) ∧ (∀ y, y ∈ V → ∃ y', y' ∈ V' ∧ y'.1 = y.1)
  | _, _, .nil, U, _, _, hM => by cases U <;> cases hM
  | _, _, .keep e (L := L) h, U, x, V, hM => by
    cases U with
    | nil =>
      cases hM
      exact ⟨[], e, L, rfl, rfl, (fun a ha => by cases ha), joined_mem h⟩
    | cons u U =>
      injection hM with hu hM
      subst hu
      obtain ⟨U', x', V', hL, hx, hU, hV⟩ := joined_split h U x V hM
      refine ⟨e :: U', x', V', by rw [hL]; rfl, hx, fun a ha => ?_, hV⟩
      rcases List.mem_cons.mp ha with ha | ha
      · exact ⟨e, List.mem_cons_self _ _, by rw [ha]⟩
      · obtain ⟨a', h1, h2⟩ := hU a ha
        exact ⟨a', List.mem_cons_of_mem _ h1, h2⟩
  | _, _, .join e h' (L := L) (tl := tl) r h _ _ _, U, x, V, hM => by
    cases U with
    | nil =>
      injection hM with hx hM
      subst hx; subst hM
      exact ⟨[], e, L, rfl, rfl, (fun a ha => by cases ha),
        fun y hy => joined_mem h y (List.mem_cons_of_mem _ hy)⟩
    | cons u U =>
      injection hM with hu hM
      subst hu
      obtain ⟨U', x', V', hL, hx, hU, hV⟩ := joined_split h (h' :: U) x V (by rw [hM]; rfl)
      refine ⟨e :: U', x', V', by rw [hL]; rfl, hx, fun a ha => ?_, hV⟩
      rcases List.mem_cons.mp ha with ha | ha
      · exact ⟨e, List.mem_cons_self _ _, by rw [ha]⟩
      · obtain ⟨a', h1, h2⟩ := hU a (List.mem_cons_of_mem _ ha)
        exact ⟨a', List.mem_cons_of_mem _ h1, h2⟩

theorem joined_CA {L M : List (Option Nat × Flow)} (h : Joined L M) (hc : CA L) : CA M := by
  intro U x V k hM ⟨a, ha, hak⟩ ⟨y, hy, hyk⟩
  obtain ⟨U', x', V', hL, hx, hU, hV⟩ := joined_split h U x V hM
  obtain ⟨a', ha', ha'k⟩ := hU a ha
  obtain ⟨y', hy', hy'k⟩ := hV y hy
  rw [← hx]
  exact hc U' x' V' k hL ⟨a', ha', by rw [ha'k, hak]⟩ ⟨y', hy', by rw [hy'k, hyk]⟩

/-! ### The first flow at a figure -/

theorem wrapped_not_stanza (x : Nat) (f : Flow) (h : isWrappedAt x f = true) : (stanzaRows f).isSome = false := by
  cases hs : (stanzaRows f).isSome
  · rfl
  · rw [stanza_not_wrapped x f hs] at h; cases h

/-- The `FWrapped` a flow list reaches is where the joined flows reach it. -/
theorem joined_anchor {L M : List (Option Nat × Flow)} (hJ : Joined L M) (x : Nat) (y : Option Nat × Flow)
    (more : List (Option Nat × Flow)) (hy : L.dropWhile (fun e => !isWrappedAt x e.2) = y :: more) :
    ∃ more', M.dropWhile (fun e => !isWrappedAt x e.2) = y :: more' := by
  have hd := joined_dropWhile _ (stable_wrapped x) hJ
  rw [hy] at hd
  have hyw : isWrappedAt x y.2 = true := by simpa using JobsRunsFlow.FlowModel.dropWhile_head _ _ y more hy
  obtain ⟨M', hM, _⟩ := joined_plain hd (wrapped_not_stanza x _ hyw)
  exact ⟨M', hM⟩

theorem agree_afterOn (first : Nat → Nat) {X Y : List (Option Nat × Flow)} (h : Agree X Y) (prior : Option Nat) :
    Agree (afterOn X first prior) (afterOn Y first prior) := by
  cases prior with
  | none => exact h
  | some p => exact agree_afterWrapped (first p) X Y h

/-- `break` after `remainingKeyed` reaches the `FWrapped` the flows after
    the figure before reach, when its key is not the finished item's. -/
theorem at_of_drop (N : List (Option Nat × Flow)) (first : Nat → Nat) (prior done : Option Nat) (job : Nat)
    (w : Option Nat × Flow) (more : List (Option Nat × Flow))
    (hD : (afterOn N first prior).dropWhile (fun e => !isWrappedAt (first job) e.2) = w :: more)
    (hd : ∀ k, done = some k → w.1 ≠ some k) : atOn N first prior done job = w :: more := by
  have hyw : isWrappedAt (first job) w.2 = true := by
    simpa using JobsRunsFlow.FlowModel.dropWhile_head _ _ w more hD
  have hsplit := (JobsRunsFlow.takeWhile_dropWhile (fun e : Option Nat × Flow => !isWrappedAt (first job) e.2)
    (afterOn N first prior)).symm
  have hU : ∀ e, e ∈ (afterOn N first prior).takeWhile (fun e => !isWrappedAt (first job) e.2) →
      isWrappedAt (first job) e.2 = false := by
    intro e he; simpa using mem_takeWhile_imp _ _ e he
  generalize (afterOn N first prior).takeWhile (fun e => !isWrappedAt (first job) e.2) = T at hsplit hU
  rw [hD] at hsplit
  cases done with
  | none =>
    show atJob _ (afterOn N first prior) = _
    rw [hsplit]; exact atJob_split _ _ _ _ hU hyw
  | some d =>
    show atJob _ ((afterOn N first prior).dropWhile (Q d)) = _
    rw [hsplit]
    exact atJob_drop _ d more w hyw (hd d rfl) _ hU

/-! ### golem-typeset's flows with the stanzas joined -/

section
variable {α : Type} (m : JobsRunsFlow.FlowModel α) (sd : (Nat → Option α) → Nat → Nat) (cont : Nat → Bool)

/-- The copy's flows, each tagged with the unit at its position (`sideP`). -/
def tags (t : Nat → Option α) : List Tagged := sideP (m.emit t) m.keyOf (sd t) 0 m.next (m.counts t)

/-- golem-typeset's flows in free placement: `sideFlow` with each verse line
    after the first in the stanza before it. -/
def stanzaFlow (t : Nat → Option α) : List (Option Nat × Flow) := (joinStanzas cont (tags m sd t)).map Prod.snd

/-- golem-typeset's flows are `sideFlow` joined. -/
theorem root_adr0352_i5_stanza_joined (t : Nat → Option α) (hjk : JoinKeys cont (tags m sd t)) :
    Joined (sideFlow m sd t) (stanzaFlow m sd cont t) :=
  joinStanzas_joined cont _ hjk

variable (ok : m.Ok)
  (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
  (hsd : ∀ t u, u ≤ sd t u)
  (hgap : ∀ t i u n c, i < u → u < sd t i → m.emit t u n c = [])
  (hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, m.emit t i n c = U ++ f :: V → isContinued f = true → g ∈ V →
    isContinued g = true)
  (hsdW : ∀ t i, sd t i ≠ i → m.Wr i)
  (hjk : ∀ t, JoinKeys cont (tags m sd t))

/-- The items of golem-typeset's flows keep together. -/
theorem root_adr0352_i5_stanza_ca (t : Nat → Option α) : CA (stanzaFlow m sd cont t) :=
  joined_CA (root_adr0352_i5_stanza_joined m sd cont t (hjk t)) (root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t)

theorem stanza_anchors (t : Nat → Option α) (prior done : Option Nat) (hp : ∀ p, prior = some p → m.Wr p)
    (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    ∀ key, done = some key → ∃ p y more, prior = some p ∧
      (stanzaFlow m sd cont t).dropWhile (fun e => !isWrappedAt (m.firstOf t p) e.2) = y :: more ∧
        bare y.2 = false ∧ y.1 = some key := by
  intro key hk
  obtain ⟨p, y, more, hpr, hy, hyb, hyk⟩ := side_anchors m sd t ok prior done hp hd key hk
  obtain ⟨more', hm⟩ := joined_anchor (root_adr0352_i5_stanza_joined m sd cont t (hjk t)) _ y more hy
  exact ⟨p, y, more', hpr, hm, hyb, hyk⟩

/-- The `FWrapped` of the figure `job` after the figure `prior` in
    golem-typeset's flows and keyed by `itemOwners`: under the item of its
    unit. -/
theorem stanza_drop (t : Nat → Option α) (prior : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) :
    (∃ w more, (afterOn (stanzaFlow m sd cont t) (m.firstOf t) prior).dropWhile
      (fun e => !isWrappedAt (m.firstOf t job) e.2) = w :: more ∧ w.1 = m.keyOf job) ∧
    ∃ w more, (afterOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior).dropWhile
      (fun e => !isWrappedAt (m.firstOf t job) e.2) = w :: more ∧ w.1 = m.keyOf job := by
  obtain ⟨y, more, hy, hyk⟩ := JobsRunsInputs.FlowModel.head_afterPrior m ok t prior job hj hp
  rw [afterPrior_on] at hy
  have hA := sameW_afterOn (m.flow t) (sideFlow m sd t) (m.firstOf t) prior (root_adr0352_i5_side_sameW m sd t).1
  have hD := (sameW_flowWhile (fun f => !isWrappedAt (m.firstOf t job) f) _ _ hA).2
  unfold atJob at hy
  rw [hy] at hD
  have hyw : isWrappedAt (m.firstOf t job) y.2 = true := by
    simpa using JobsRunsFlow.FlowModel.dropWhile_head _ _ y more hy
  generalize hE : (afterOn (sideFlow m sd t) (m.firstOf t) prior).dropWhile
    (fun e => !isWrappedAt (m.firstOf t job) e.2) = D at hD
  match D, hD, hE with
  | y' :: more', ⟨h2, h1, _⟩, hE =>
    have hy'k : y'.1 = m.keyOf job := by rw [← h1 (isW_at _ _ hyw), hyk]
    have hy'w : isWrappedAt (m.firstOf t job) y'.2 = true := by rw [← h2]; exact hyw
    have hJ := joined_afterOn (m.firstOf t) (root_adr0352_i5_stanza_joined m sd cont t (hjk t)) prior
    obtain ⟨M', hM⟩ := joined_anchor hJ _ y' more' hE
    refine ⟨⟨y', M', hM, hy'k⟩, ?_⟩
    have hag := (agree_flowWhile (fun f => !isWrappedAt (m.firstOf t job) f) _ _
      (agree_afterOn (m.firstOf t) (agree_rekey (stanzaFlow m sd cont t)) prior)).2
    rw [hM] at hag
    generalize (afterOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior).dropWhile
      (fun e => !isWrappedAt (m.firstOf t job) e.2) = D' at hag ⊢
    match D', hag with
    | w :: more'', ⟨_, g1, _⟩ =>
      exact ⟨w, more'', rfl, by rw [← g1 (wrapped_not_bare _ _ hy'w), hy'k]⟩

/-- In golem-typeset's flows keyed by `itemOwners`, the first flow at a
    figure the loop reaches is its `FWrapped`, under the item of its unit. -/
theorem root_adr0352_i5_stanza_at (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k) :
    (∃ w more, atOn (stanzaFlow m sd cont t) (m.firstOf t) prior done job = w :: more ∧ w.1 = m.keyOf job) ∧
      ∃ w more, atOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job = w :: more ∧ w.1 = m.keyOf job := by
  obtain ⟨⟨w, more, hw, hwk⟩, ⟨w', more', hw', hwk'⟩⟩ := stanza_drop m sd cont ok hjk t prior job hj hp
  exact ⟨⟨w, more, at_of_drop _ _ prior done job w more hw (fun k h => by rw [hwk]; exact hd k h), hwk⟩,
    ⟨w', more', at_of_drop _ _ prior done job w' more' hw' (fun k h => by rw [hwk']; exact hd k h), hwk'⟩⟩

theorem rekey_placed (X : List (Option Nat × Flow)) : placedCount ((rekey X).map Prod.snd) = placedCount (X.map Prod.snd) := by
  rw [← agree_flows _ _ (agree_rekey X)]

/-- `remainingKeyed` of golem-typeset's flows keyed by `itemOwners` has the
    lines and figures of `sideFlow`'s. -/
theorem root_adr0352_i5_stanza_remaining (t : Nat → Option α) (prior done : Option Nat)
    (hp : ∀ p, prior = some p → m.Wr p) (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    textOf (remainingOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done) =
        textOf (remainingOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done) ∧
      sourceFigs ((remainingOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done).map Prod.snd) =
        sourceFigs ((remainingOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done).map Prod.snd) := by
  have h1 := root_adr0352_i5_side_ca_remaining _ (m.firstOf t) (root_adr0352_i5_stanza_ca m sd cont hcont hsd hgap hlast hjk t)
    prior done (stanza_anchors m sd cont ok hjk t prior done hp hd)
  have h2 := root_adr0352_i5_side_remaining m hcont sd hsd hgap hlast t ok prior done hp hd
  have h3 := joined_remainingOn (m.firstOf t) (root_adr0352_i5_stanza_joined m sd cont t (hjk t)) prior done
  exact ⟨by rw [h1.1, h2.1, joined_text h3], by rw [h1.2, h2.2, joined_figs h3]⟩

/-- The flows before a figure in golem-typeset's flows keyed by
    `itemOwners` have the lines and figures of `sideFlow`'s. -/
theorem stanza_before_content (t : Nat → Option α) (prior done : Option Nat) (job : Nat)
    (hp : ∀ p, prior = some p → m.Wr p) (hd : ∀ key, done = some key → ∃ p, prior = some p ∧ m.keyOf p = some key) :
    textOf (beforeOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job) =
        textOf (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job) ∧
      sourceFigs ((beforeOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job).map Prod.snd) =
        sourceFigs ((beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job).map Prod.snd) := by
  have hrS := rel_before (m.firstOf t job) _ _ (rel_remaining_of _ (m.firstOf t)
    (root_adr0352_i5_stanza_ca m sd cont hcont hsd hgap hlast hjk t) prior done (stanza_anchors m sd cont ok hjk t prior done hp hd))
  have hrL := rel_before (m.firstOf t job) _ _ (rel_remaining_of _ (m.firstOf t)
    (root_adr0352_i5_side_ca m hcont sd hsd hgap hlast t) prior done (side_anchors m sd t ok prior done hp hd))
  have cS := content_of_core _ _ (rel_core _ _ hrS).symm
  have cL := content_of_core _ _ (rel_core _ _ hrL).symm
  have hB := joined_beforeOn (m.firstOf t) (root_adr0352_i5_stanza_joined m sd cont t (hjk t)) prior done job
  exact ⟨by unfold beforeOn; rw [cS.1, cL.1]; exact joined_text hB, by unfold beforeOn; rw [cS.2, cL.2]; exact joined_figs hB⟩

/-- Before a figure of the item `key`, the `inside` and `outside` of the
    flows before it in golem-typeset's flows keyed by `itemOwners` have the
    lines and figures of `sideFlow`'s. -/
theorem root_adr0352_i5_stanza_before (t : Nat → Option α) (prior done : Option Nat) (job key : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ k, done = some k → m.keyOf job ≠ some k)
    (hdone : ∀ k, done = some k → ∃ p, prior = some p ∧ m.keyOf p = some k) (hk : m.keyOf job = some key) :
    textOf (inside key (beforeOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job)) =
        textOf (inside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)) ∧
      textOf (outside key (beforeOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job)) =
        textOf (outside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)) ∧
      sourceFigs ((inside key (beforeOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job)).map Prod.snd) =
        sourceFigs ((inside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)).map Prod.snd) ∧
      sourceFigs ((outside key (beforeOn (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job)).map Prod.snd) =
        sourceFigs ((outside key (beforeOn (rekey (sideFlow m sd t)) (m.firstOf t) prior done job)).map Prod.snd) := by
  obtain ⟨⟨w, more, hat, hwk⟩, _⟩ := root_adr0352_i5_stanza_at m sd cont ok hjk t prior done job hj hp hd
  have sS := root_adr0352_i5_side_ca_before _ (m.firstOf t) (root_adr0352_i5_stanza_ca m sd cont hcont hsd hgap hlast hjk t)
    prior done (stanza_anchors m sd cont ok hjk t prior done (fun p h => (hp p h).1) hdone) job key w more hat
    (by rw [hwk, hk])
  have sL := root_adr0352_i5_side_before m hcont sd hsd hgap hlast t ok prior done job key hj hp hd hdone hk
  have hB := joined_beforeOn (m.firstOf t) (root_adr0352_i5_stanza_joined m sd cont t (hjk t)) prior done job
  have hI := joined_inside key hB
  have hO := joined_outside key hB
  exact ⟨by rw [sS.2.2.1, sL.2.2.1, joined_text hI], by rw [sS.2.2.2.1, sL.2.2.2.1, hO.1],
    by rw [sS.2.2.2.2.1, sL.2.2.2.2.1, joined_figs hI], by rw [sS.2.2.2.2.2, sL.2.2.2.2.2, hO.2]⟩

/-- The first id the loop reads on golem-typeset's flows is the copy's. -/
theorem stanza_next (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    nextK (rekey (stanzaFlow m sd cont t)) m.next (m.firstOf t) prior done = m.nextFirst t prior done := by
  rw [← next_side m ok hcont sd hsd hgap hlast hsdW t prior done job later g]
  have hr := root_adr0352_i5_stanza_remaining m sd cont ok hcont hsd hgap hlast hjk t prior done g.1.2.1 g.2.2
  simp only [nextK]
  rw [rekey_placed, rekey_placed, joined_placed (root_adr0352_i5_stanza_joined m sd cont t (hjk t)),
    placedCount_eq _ _ hr.1 hr.2]

/-- With no finished item, the first id the loop reads on golem-typeset's
    flows is the copy's. -/
theorem stanza_next_none (t : Nat → Option α) (prior : Option Nat) :
    nextK (rekey (stanzaFlow m sd cont t)) m.next (m.firstOf t) prior none = m.nextFirst t prior none := by
  rw [← next_none m ok t _ (root_adr0352_i5_side_sameW m sd t).2 prior]
  have hJ := root_adr0352_i5_stanza_joined m sd cont t (hjk t)
  have hA : ∀ X : List (Option Nat × Flow), (remainingOn (rekey X) (m.firstOf t) prior none).map Prod.snd =
      (remainingOn X (m.firstOf t) prior none).map Prod.snd := fun X =>
    (agree_flows _ _ (agree_afterOn (m.firstOf t) (agree_rekey X) prior)).symm
  simp only [nextK]
  rw [rekey_placed, rekey_placed, joined_placed hJ, hA, hA, joined_placed (joined_remainingOn (m.firstOf t) hJ prior none)]

/-- `pre` on golem-typeset's flows places as many ids as the copy's. -/
theorem stanza_pre_count (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    placedCount (preK itemOf (retain t) (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job) =
      placedCount (m.pre itemOf retain t prior done job) := by
  rw [← pre_count m ok hcont sd hsd hgap hlast hsdW itemOf hkey retain hret hretF t prior done job later g]
  obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
  unfold preK
  cases hk : itemOf job with
  | none =>
    have hb := stanza_before_content m sd cont ok hcont hsd hgap hlast hjk t prior done job g.1.2.1 g.2.2
    rw [placedCount_retain _ (hret t) (hretF t), placedCount_retain _ (hret t) (hretF t)]
    exact placedCount_eq _ _ hb.1 hb.2
  | some key =>
    have hkk : m.keyOf job = some key := by
      rcases hkey with h | h
      · rw [h job] at hk; cases hk
      · rw [← h]; exact hk
    have sb := root_adr0352_i5_stanza_before m sd cont ok hcont hsd hgap hlast hjk t prior done job key hj hp hd g.2.2 hkk
    exact placedCount_eq _ _ sb.1 sb.2.2.1

/-- `before` on golem-typeset's flows places as many ids as the copy's. -/
theorem stanza_outside_count (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (later : List Nat)
    (g : GW m prior done (job :: later)) :
    placedCount (beforeK itemOf (retain t) (rekey (stanzaFlow m sd cont t)) (m.firstOf t) prior done job) =
      placedCount (m.before itemOf retain t prior done job) := by
  rw [← outside_count m ok hcont sd hsd hgap hlast hsdW itemOf hkey retain hret hretF t prior done job later g]
  obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
  unfold beforeK
  cases hk : itemOf job with
  | none => rfl
  | some key =>
    have hkk : m.keyOf job = some key := by
      rcases hkey with h | h
      · rw [h job] at hk; cases hk
      · rw [← h]; exact hk
    have sb := root_adr0352_i5_stanza_before m sd cont ok hcont hsd hgap hlast hjk t prior done job key hj hp hd g.2.2 hkk
    rw [placedCount_retain _ (hret t) (hretF t), placedCount_retain _ (hret t) (hretF t)]
    exact placedCount_eq _ _ sb.2.1 sb.2.2.2

end

/-! ### The loop on any keyed flows -/

/-- golem-typeset's loop, whose decisions read keyed flows whose first flow
    at a figure the loop reaches is under the item of its unit, returns what
    `jobsFromT` with `itemOfC` returns. -/
theorem root_adr0352_i5_stanza_jobsFrom {α : Type} (m : JobsRunsFlow.FlowModel α)
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retaining : Bool) (j : JobsT (Nat → Option α)) (hj : j.itemOf = itemOfC retaining m.keyOf)
    (hretain : ∀ {β : Type} (t : Nat → Option α) (trial : St → Except Failure (β × St)) (at' : St) (r : β × St),
      j.retain t trial at' = .ok r → ∃ s r', trial s = .ok r' ∧ r'.1 = r.1)
    (M : (Nat → Option α) → List (Option Nat × Flow))
    (hat : ∀ t prior done job, m.Wr job → (∀ p, prior = some p → m.Wr p ∧ p < job) →
      (∀ k, done = some k → m.keyOf job ≠ some k) →
      ∃ w more, atOn (M t) (m.firstOf t) prior done job = w :: more ∧ w.1 = m.keyOf job)
    (t : Nat → Option α) (cursor : St) (jobs : List Nat) (hinc : JobsRunsFlow.FlowModel.Ascending jobs)
    (hjobs : ∀ x, x ∈ jobs → m.Wr x) :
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
    obtain ⟨_, hwp, hjs⟩ := g
    obtain ⟨hw, hlt, hd⟩ := hjs job (List.mem_cons_self _ _)
    obtain ⟨w, more, hat', hwk⟩ := hat t prior done job hw (fun p hp' => ⟨hwp p hp', hlt p hp'⟩) hd
    show keyAt retaining (atOn (M t) (m.firstOf t) prior done job) = _
    rw [hat']
    rcases w with ⟨k, f⟩
    simp only at hwk
    subst hwk
    cases retaining <;> cases h : m.keyOf job <;> simp [keyAt, itemOfC, h]
  · intro t key prior next more g hp
    rw [hj] at hp ⊢
    obtain ⟨hr, _⟩ := itemOfC_some retaining m.keyOf prior key hp
    subst hr
    obtain ⟨_, hwp, hjs⟩ := g
    obtain ⟨hn, hlt, _⟩ := hjs next (List.mem_cons_self _ _)
    obtain ⟨w, more', hat', hwk⟩ := hat t (some prior) none next hn
      (fun p hp' => by cases hp'; exact ⟨hwp prior rfl, hlt prior rfl⟩) (fun _ h => by cases h)
    show nextIn key (atOn (M t) (m.firstOf t) (some prior) none next) = true ↔ _
    rw [hat']
    rcases w with ⟨k, f⟩
    simp only at hwk
    subst hwk
    cases h : m.keyOf next <;> simp [nextIn, itemOfC, h]

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_sideloop_keys` on any keyed flows `M`: the flows
    before a figure, those before a list item, the rest of an item and the
    first id the loop reads computed on `M`, when on `M` the first id is the
    copy's (`hnext`, `hnone`) and the flows before a figure and before a
    list item place as many ids as the copy's (`hpreC`, `houtC`). -/
theorem root_adr0352_i5_stanza_keys {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (mok : m.Ok)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (hcont : ∀ a b c key, a < b → b < c → m.keyOf a = some key → m.keyOf c = some key → m.keyOf b = some key)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
    (M : (Nat → Option α) → List (Option Nat × Flow))
    (hnext : ∀ t prior done job later, GW m prior done (job :: later) →
      nextK (M t) m.next (m.firstOf t) prior done = m.nextFirst t prior done)
    (hnone : ∀ t prior, nextK (M t) m.next (m.firstOf t) prior none = m.nextFirst t prior none)
    (hpreC : ∀ t prior done job later, GW m prior done (job :: later) →
      placedCount (preK itemOf (retain t) (M t) (m.firstOf t) prior done job) = placedCount (m.pre itemOf retain t prior done job))
    (houtC : ∀ t prior done job later, GW m prior done (job :: later) →
      placedCount (beforeK itemOf (retain t) (M t) (m.firstOf t) prior done job) =
        placedCount (m.before itemOf retain t prior done job))
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (call : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → PartsCall α)
    (base : (Nat → Option α) → Option Nat → Option Nat → Nat → RunAtT (Nat → Option α))
    (htable : ∀ t prior done job, (base t prior done job).table = t)
    (hident : ∀ t prior done job, (base t prior done job).ident = (m.withShape t).firstOf t job)
    (hpre : ∀ t prior done job, (base t prior done job).pre = preK itemOf (retain t) (M t) (m.firstOf t) prior done job)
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
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => beforeK itemOf (retain t) (M t) (m.firstOf t))
      (fun t => restK (M t) (m.firstOf t)) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) job c)
      part) none none t cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => beforeK itemOf (retain t) (M t) (m.firstOf t))
        (fun t => restK (M t) (m.firstOf t)) after
        (fun t prior done job c u => runPlacedT (((m.withShape t).run job (call t prior done job)).runAtT e (base t prior done job)) c u))
      cursor (jobPieces (engineJobsT inner e itemOf (fun t => beforeK itemOf (retain t) (M t) (m.firstOf t))
        (fun t => restK (M t) (m.firstOf t)) after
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
  exact root_adr0352_i5_engine_jobsFromT_keysG inner hi e itemOf
    (fun t => beforeK itemOf (retain t) (M t) (m.firstOf t))
    (fun t => restK (M t) (m.firstOf t)) after part
    (fun t prior done job => (m.withShape t).run job (call t prior done job)) base (fun t => SameKeys t m.shape)
    (fun t prior done job t₁ _ h₁ => by dsimp only; rw [htable] at h₁; exact h₁.trans ‹SameKeys t m.shape›)
    verses vkeys controls
    (fun t prior done job k kt hk => by dsimp only; rw [htable] at hk; exact typed k ((kt k).symm.trans hk))
    hpos
    (fun t prior done job kt => by dsimp only; rw [hident, htable, m.withShape_firstOf t kt, m.withShape_run t kt, ownerFirst_run])
    (fun t => nextK (M t) m.next (m.firstOf t)) (GW m)
    (fun t prior done job later kt g => by
      dsimp only
      rw [m.withShape_run t kt]
      exact m.run_ok job _ (hfig job (facts_of m prior done job later g).1) (callHold t prior done job) (callSize t prior done job))
    (gwnext m) (gwend m itemOf hkey hcont)
    (fun t prior done job later kt g hk => by
      dsimp only
      obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
      rw [hident, hpre, m.withShape_firstOf t kt, hpreC t prior done job later g, hnext t prior done job later g]
      exact m.root_adr0352_i5_flow_start mok itemOf retain hret hretF t prior done job hj hp hd hk)
    (fun t prior next more key kt g hip hin => by
      dsimp only
      obtain ⟨hj, hp, _⟩ := facts_of m (some prior) none next more g
      obtain ⟨hwp, hlt⟩ := hp prior rfl
      rw [hident, hpre, m.withShape_firstOf t kt, hpreC t (some prior) none next more g, hnone t]
      exact m.root_adr0352_i5_flow_item mok itemOf retain key (keyed key prior hip) hcont t prior next hwp hj hlt hip hin)
    (fun t prior done job later key kt g hk => by
      dsimp only
      obtain ⟨hj, hp, hd⟩ := facts_of m prior done job later g
      rw [hident, hpre, m.withShape_firstOf t kt, hpreC t prior done job later g, houtC t prior done job later g,
        hnext t prior done job later g]
      exact m.root_adr0352_i5_flow_outside mok itemOf retain hret hretF t prior done job key hj hp hd hk)
    (fun t key prior _ _ _ _ => rest_next _ _ _ key prior)
    (fun t prior done job later t₁ kt _ g => by
      dsimp only
      rw [hnone t₁, m.withShape_run t kt]
      exact m.root_adr0352_i5_flow_after mok t₁ job (facts_of m prior done job later g).1 (call t prior done job))
    none none t cursor jobs t' s hshape g0
    (by dsimp only; rw [hnone t, m.root_adr0352_i5_flow_h0, h0]) h

/-- `engineBase` with the flows a run places before its figure computed on
    the keyed flows `M`. -/
def engineBaseS {α : Type} (m : JobsRunsFlow.FlowModel α) (itemOf : Nat → Option Nat)
    (retain : (Nat → Option α) → List Flow → List Flow) (M : (Nat → Option α) → List (Option Nat × Flow))
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (verses : (Nat → Option α) → Option Nat → Option Nat → Nat → Region → Int → (Nat → Option α) → Nat →
      List Nat → St → Except Failure ((Nat → Option α) × St))
    (t : Nat → Option α) (prior done : Option Nat) (job : Nat) : RunAtT (Nat → Option α) :=
  { engineBase m itemOf retain unitAt startBreak keepAfter spanOf args verses t prior done job with
    pre := preK itemOf (retain t) (M t) (m.firstOf t) prior done job }

/-! ### The loop on golem-typeset's flows with the stanzas joined -/

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_committed_values_inputs` with the whole loop on
    golem-typeset's flows in free placement with each verse line after the
    first in the stanza before it (`stanzaFlow`), keyed by `itemOwners`: its
    decisions, the flows before a figure, those before a list item, the rest
    of an item and the first id it reads.  The copy gives a verse line after
    the first a flow of its own, so `OtherOk` asks of it what it asks of a
    paragraph; two flows next to each other that the join joins are under
    one item (`hjoin`). -/
theorem root_adr0352_i5_stanza_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, (composedModel m).keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (callArgs : (Nat → Option Composed) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option Composed) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option Composed) → Option Nat → Option Nat → Nat → (Nat → Option Composed) → BaseArgs)
    (units : List UnitClass) (hc : (composedModel m).Classified units)
    (wrap : (Nat → Option Composed) → Nat → Wrap) (notes : (Nat → Option Composed) → Nat → List Note)
    (reach : (Nat → Option Composed) → Nat → Int) (other : (Nat → Option Composed) → Nat → Nat → Nat → List Flow)
    (hemit : (composedModel m).emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys (composedModel m).shape free halt allowed paraStep controlStep (composedModel m).current fresh)
    (sd : (Nat → Option Composed) → Nat → Nat) (hside : SideOf (composedModel m) free sd)
    (hquiet : ∀ t u n c, Quiet (composedModel m) free t u → (composedModel m).emit t u n c = [])
    (cont : Nat → Bool) (hjoin : ∀ t, JoinKeys cont (tags (composedModel m) sd t))
    (cursor : St) (figures : List Fig) (t' : Nat → Option Composed) (s : St)
    (hunits : ∀ i, units.get? i = some .wrapped → ∃ f, f ∈ figures ∧ f.index = i ∧ wrappedBy f = true)
    (hsorted : Ascending (figures.map Fig.index)) (hjobs : ∀ j, j ∈ jobsOf figures → (composedModel m).Wr j)
    (h0 : idCount cursor = (composedModel m).next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining (composedModel m).keyOf)
      (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
        (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t))
      (fun t => restK (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t)) after
      (fun t prior done job c => runAtT inner e ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
        (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
          (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
          (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM (composedModel m) (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) retaining)
      (nextM (composedModel m) (fun t => rekey (stanzaFlow (composedModel m) sd cont t)))
      none none (composedModel m).shape cursor (jobsOf figures) = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT
        (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t))
        (fun t => restK (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t)) after
        (fun t prior done job c u' => runPlacedT ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
            (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining (composedModel m).keyOf)
        (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t))
        (fun t => restK (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t)) after
        (fun t prior done job c => runAtT inner e ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
            (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none (jobsOf figures)) ts s := by
  obtain ⟨hsd, hgap, hsdW⟩ := root_adr0352_i5_beside_side (composedModel m) free sd hside hquiet
  obtain ⟨hall, hinc⟩ := root_adr0352_i5_jobs_hall (composedModel m) units hc figures hunits hsorted
  have hcont : ∀ a b c key, a < b → b < c → (composedModel m).keyOf a = some key → (composedModel m).keyOf c = some key →
      (composedModel m).keyOf b = some key :=
    fun a b c key hab hbc ha hc' => by
      rw [hkeys] at ha hc' ⊢; exact root_adr0352_i5_items_hcont raw hr a b c key hab hbc ha hc'
  have ok := root_adr0352_i5_units_ok (composedModel m) units hc wrap notes reach other hemit hother
  have hcomb : CombineSize (composedModel m).size bodyCombine := root_adr0352_i5_values_combine_size
  have hsdU : ∀ t i, units.get? i ≠ some .wrapped → sd t i = i := by
    intro t i hu
    cases Nat.decEq (sd t i) i with
    | isTrue e => exact e
    | isFalse ne => exact absurd (wr_wrapped (composedModel m) units hc i (hsdW t i ne)) hu
  have hlast : ∀ t i n c, sd t i ≠ i → ∀ U f V g, (composedModel m).emit t i n c = U ++ f :: V → isContinued f = true →
      g ∈ V → isContinued g = true := by
    rw [hemit]; exact root_adr0352_i5_side_last units wrap notes reach other sd hsdU
  have hret := root_adr0352_i5_inputs_hret retaining u slotIds defKey paths fuel (ownersC paths owner)
    (fun t fs => root_adr0352_i5_inputs_owners_length (fun x => (paths x).head?) (owner t) fs)
  have hretF := root_adr0352_i5_inputs_hretF retaining u slotIds defKey paths fuel (ownersC paths owner)
    (fun t fs => root_adr0352_i5_inputs_owners_length (fun x => (paths x).head?) (owner t) fs)
  have hkey := root_adr0352_i5_inputs_hkey retaining (composedModel m).keyOf
  rw [root_adr0352_i5_stanza_jobsFrom (composedModel m) hcont retaining _ ?_ ?_
    (fun t => rekey (stanzaFlow (composedModel m) sd cont t))
    (fun t prior done job hj hp hd => (root_adr0352_i5_stanza_at (composedModel m) sd cont ok hjoin t prior done job hj hp hd).2)
    (composedModel m).shape cursor (jobsOf figures) hinc hjobs] at h
  rotate_left
  · rfl
  · intro β t trial at' r hr; exact engine_retain _ _ _ _ _ _ _ _ t trial at' r hr
  exact root_adr0352_i5_stanza_keys inner hi e (composedModel m) ok (itemOfC retaining (composedModel m).keyOf) hkey hcont
    (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) hret hretF
    (fun t => rekey (stanzaFlow (composedModel m) sd cont t))
    (fun t prior done job later g =>
      stanza_next (composedModel m) sd cont ok hcont hsd hgap hlast hsdW hjoin t prior done job later g)
    (fun t prior => stanza_next_none (composedModel m) sd cont ok hjoin t prior)
    (fun t prior done job later g =>
      stanza_pre_count (composedModel m) sd cont ok hcont hsd hgap hlast hsdW hjoin _ hkey _ hret hretF t prior done job later g)
    (fun t prior done job later g =>
      stanza_outside_count (composedModel m) sd cont ok hcont hsd hgap hlast hsdW hjoin _ hkey _ hret hretF t prior done job later g)
    after part
    (fun t prior done job region origin t₁ index later =>
      (callArgs t prior done job region origin t₁ index later).call bodyCombine)
    (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
      (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
      (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e))
    (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) (root_adr0352_i5_units_hfig (composedModel m) units hc)
    (fun _ _ _ _ _ _ _ _ _ s => root_adr0352_i5_call_hold bodyCombine _ s)
    (fun _ _ _ _ _ _ _ _ _ => root_adr0352_i5_call_size (composedModel m).size bodyCombine hcomb _)
    (fun t prior done job rok region origin t₁ index later c t' s hi h =>
      root_adr0352_i5_engine_verses _ (((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call bodyCombine)) rok
        { figure := rok.figure, earlier := rok.earlier,
          hold := fun _ _ _ _ _ s => root_adr0352_i5_call_hold bodyCombine _ s,
          size := fun _ _ _ _ _ => root_adr0352_i5_call_size (composedModel m).size bodyCombine hcomb _ }
        rfl e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
          (fun t₁ => (args t prior done job t₁).follows region origin)
          (fun _ _ _ _ s => step_waitForPrior _ _ s) t₁ index later c t' s hi h)
    (fun t prior done job region origin t₁ index later c t' s h =>
      root_adr0352_i5_engine_verses_keys _ (((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (fallbackArgs (callArgs t prior done job region origin t₁ index later)).call bodyCombine))
          e region origin (baseBeside keepAfter spanOf (args t prior done job) region origin)
          (fun t₁ => (args t prior done job t₁).follows region origin)
          t₁ index later c t' s h)
    (fun _ _ _ _ _ p index => root_adr0352_i5_base_controls unitAt startBreak p index)
    (root_adr0352_i5_first_typed (composedModel m).shape free halt allowed paraStep controlStep (composedModel m).current fresh hfirst)
    (fun _ _ _ _ => rfl) (composedModel m).shape cursor (jobsOf figures) t' s
    (root_adr0352_i5_first_shape (composedModel m).shape) hinc hjobs hall h0 h


/-! ### The keys of the flows the join joins, from the owners

The two flows `joinStanzas` joins are under one key when the verse line after
the first has the owner of the line before it (`StanzaRaw`, H1) and the stanza
before a verse line after the first is of the line before it (`NextStanzas`,
H2): the units between two flows next to each other give no flows, so the
stanza is of the line before or of the line itself. -/

theorem joinKeys_of (cont : Nat → Bool) : ∀ (P : List Tagged),
    (∀ U a b V, P = U ++ a :: b :: V → joins cont a b = true → a.2.1 = b.2.1) → JoinKeys cont P
  | [], _ => trivial
  | [_], _ => trivial
  | a :: b :: rest, h => ⟨fun hj => h [] a b rest rfl hj,
      joinKeys_of cont (b :: rest) (fun U x y V hP hj => h (a :: U) x y V (by rw [hP]; rfl) hj)⟩

/-- A unit with an owner has its owner's item as its key. -/
theorem itemKey_some (raw : List (Option (Option Nat))) (i : Nat) (lead : Option Nat)
    (h : raw.get? i = some (some lead)) : itemKey raw i = lead := by
  obtain ⟨u, pv, nx, hu, ho, _, _⟩ := owners_spec (id : Option Nat → Option Nat) raw none i (lt_of_get?_some raw i _ h)
  rw [h] at hu
  injection hu with hu
  subst hu
  have e : (itemOwners id raw).get? i = some (fill id pv (some lead, nx)).2 := by
    simp only [itemOwners, mapAccumR_future]; exact ho
  simp only [itemKey, e, Option.bind]
  exact fill_own lead pv nx

/-- H1: a verse line after the first has an owner, the owner of the line
    before it. -/
def StanzaRaw (cont : Nat → Bool) (raw : List (Option (Option Nat))) : Prop :=
  ∀ i, cont i = true → 0 < i ∧ ∃ lead, raw.get? i = some (some lead) ∧ raw.get? (i - 1) = some (some lead)

/-- H2: a stanza next to the stanza of a verse line after the first is of
    that line or of the line before it. -/
def NextStanzas (cont : Nat → Bool) (P : List Tagged) : Prop :=
  ∀ U a b V, P = U ++ a :: b :: V → joins cont a b = true → a.1 = b.1 ∨ a.1 + 1 = b.1

/-- `hjoin` from H1 and H2. -/
theorem root_adr0352_i5_stanza_joinKeys {α : Type} (m : JobsRunsFlow.FlowModel α) (sd : (Nat → Option α) → Nat → Nat)
    (cont : Nat → Bool) (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i)
    (h1 : StanzaRaw cont raw) (t : Nat → Option α) (h2 : NextStanzas cont (tags m sd t)) :
    JoinKeys cont (tags m sd t) :=
  joinKeys_of cont _ (fun U a b V hP hj => by
    have ha : a ∈ tags m sd t := by rw [hP]; exact JobsRunsOwners.mem_append_right' U (List.mem_cons_self a _)
    have hb : b ∈ tags m sd t := by
      rw [hP]; exact JobsRunsOwners.mem_append_right' U (List.mem_cons_of_mem a (List.mem_cons_self b V))
    rw [sideP_keys (m.emit t) m.keyOf (sd t) (m.counts t) 0 m.next a ha,
      sideP_keys (m.emit t) m.keyOf (sd t) (m.counts t) 0 m.next b hb]
    have hc : cont b.1 = true := by
      unfold joins at hj; simp only [Bool.and_eq_true] at hj; exact hj.2
    obtain ⟨hpos, lead, hi, hp⟩ := h1 b.1 hc
    rcases h2 U a b V hP hj with e | e
    · rw [e]
    · have e' : a.1 = b.1 - 1 := by omega
      rw [e', hkeys, hkeys, itemKey_some raw _ lead hi, itemKey_some raw _ lead hp])

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_stanza_values_inputs` with `hjoin` from the owners of
    the verse lines (`StanzaRaw`, H1) and the stanza next to a verse line
    after the first (`NextStanzas`, H2). -/
theorem root_adr0352_i5_stanza_raw_values_inputs {σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel Composed) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, (composedModel m).keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option Composed) → Flow → Option U)
    (after : (Nat → Option Composed) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (callArgs : (Nat → Option Composed) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option Composed) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option Composed) → Option Nat → Option Nat → Nat → (Nat → Option Composed) → BaseArgs)
    (units : List UnitClass) (hc : (composedModel m).Classified units)
    (wrap : (Nat → Option Composed) → Nat → Wrap) (notes : (Nat → Option Composed) → Nat → List Note)
    (reach : (Nat → Option Composed) → Nat → Int) (other : (Nat → Option Composed) → Nat → Nat → Nat → List Flow)
    (hemit : (composedModel m).emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys (composedModel m).shape free halt allowed paraStep controlStep (composedModel m).current fresh)
    (sd : (Nat → Option Composed) → Nat → Nat) (hside : SideOf (composedModel m) free sd)
    (hquiet : ∀ t u n c, Quiet (composedModel m) free t u → (composedModel m).emit t u n c = [])
    (cont : Nat → Bool) (h1 : StanzaRaw cont raw) (h2 : ∀ t, NextStanzas cont (tags (composedModel m) sd t))
    (cursor : St) (figures : List Fig) (t' : Nat → Option Composed) (s : St)
    (hunits : ∀ i, units.get? i = some .wrapped → ∃ f, f ∈ figures ∧ f.index = i ∧ wrappedBy f = true)
    (hsorted : Ascending (figures.map Fig.index)) (hjobs : ∀ j, j ∈ jobsOf figures → (composedModel m).Wr j)
    (h0 : idCount cursor = (composedModel m).next)
    (h : jobsFromK (engineJobsT inner e (itemOfC retaining (composedModel m).keyOf)
      (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
        (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t))
      (fun t => restK (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t)) after
      (fun t prior done job c => runAtT inner e ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
        (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
          (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
          (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) (keyAtM (composedModel m) (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) retaining)
      (nextM (composedModel m) (fun t => rekey (stanzaFlow (composedModel m) sd cont t)))
      none none (composedModel m).shape cursor (jobsOf figures) = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT
        (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t))
        (fun t => restK (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t)) after
        (fun t prior done job c u' => runPlacedT ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
            (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining (composedModel m).keyOf)
        (fun t => beforeK (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner) t)
          (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t))
        (fun t => restK (rekey (stanzaFlow (composedModel m) sd cont t)) ((composedModel m).firstOf t)) after
        (fun t prior done job c => runAtT inner e ((((composedModel m).withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call bodyCombine)).runAtT e
          (engineBaseS (composedModel m) (itemOfC retaining (composedModel m).keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            (fun t => rekey (stanzaFlow (composedModel m) sd cont t)) unitAt startBreak keepAfter spanOf args
            (baseVerses (composedModel m) bodyCombine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none (jobsOf figures)) ts s :=
  root_adr0352_i5_stanza_values_inputs inner hi e m retaining raw hkeys hr u slotIds defKey paths fuel owner after part
    callArgs unitAt startBreak keepAfter spanOf args units hc wrap notes reach other hemit hother free halt allowed
    paraStep controlStep fresh hfirst sd hside hquiet cont
    (fun t => root_adr0352_i5_stanza_joinKeys (composedModel m) sd cont raw hkeys h1 t (h2 t))
    cursor figures t' s hunits hsorted hjobs h0 h

end JobsRunsStanza
