import IntervalReuseModel

/-!
root ADR 0893 (draft): what is proved of the model in IntervalReuseModel.lean.
design.md gives the dependencies, the two hypotheses on the placing of a page,
and what the model leaves to the comparison with the Haskell code. The last
five statements are false as designed and have no proof; the counterexamples
are in IntervalReuseExamples.lean, and what holds in their place is in
IntervalReuseRounds.lean.
-/

namespace IntervalReuse

/-! ## Relations -/

def AllRel {α β : Type} (R : α → β → Prop) : List α → List β → Prop
  | [], [] => True
  | a :: as, b :: bs => R a b ∧ AllRel R as bs
  | _, _ => False

def OptRel {α β : Type} (R : α → β → Prop) : Option α → Option β → Prop
  | some a, some b => R a b
  | none, none => True
  | _, _ => False

/-- The ids of what `view` gives. -/
def View.ids (v : View) : List Int :=
  (v.left.map (·.ids)).join ++ v.st.heldKey ++ v.st.heldRest ++ v.st.deferredOrigins.map (·.1)
    ++ (v.st.done.map (·.ids)).join

/-- The ids of a page placed. -/
def PageRun.ids (r : PageRun) : List Int :=
  r.state.heldKey ++ r.state.heldRest ++ r.state.deferredOrigins.map (·.1) ++ (r.state.done.map (·.ids)).join
    ++ r.state.unmet ++ (r.left.map (·.ids)).join ++ (r.unmets.map (·.ids)).join ++ (r.drawn.map (·.ids)).join
    ++ r.leftRuled

/-- Hypothesis H1: a page placed does not go back. Counted from the page of
the state, its pages are not negative; a no-break that waits from a page
before was waiting already. -/
def Forward (g : Placer) : Prop :=
  ∀ env more v d,
    0 ≤ (g env more v d).state.page
      ∧ (∀ po, po ∈ (g env more v d).state.done → 0 ≤ po.number)
      ∧ (∀ b, b ∈ (g env more v d).bodies → 0 ≤ b.1)
      ∧ (∀ e, e ∈ (g env more v d).empties → 0 ≤ e.1)
      ∧ (∀ l, (g env more v d).lastFilled = some l → 0 ≤ l)
      ∧ (∀ p, p ∈ (g env more v d).state.noBreak → 0 ≤ p ∨ p ∈ v.st.noBreak)

/-- Hypothesis H2: a page placed from flows and a state without an id holds no id. -/
def NoNewIds (g : Placer) : Prop :=
  ∀ env more v d, v.ids = [] → (g env more v d).ids = []

/-- The two hypotheses on the placing of a page. -/
structure WellBehaved (g : Placer) : Prop where
  forward : Forward g
  noNewIds : NoNewIds g

/-- A state and the flows left, and the same `k` ids and `m` pages on: all
that a page placed reads of the second is that of the first moved. `m` is
even, and with `m` not 0 neither state is on page 1; with `k` not 0 there is
no hard prefix. -/
def Moved (env : Env) (k m : Int) (st : St) (left : List Flow) (st' : St) (left' : List Flow) : Prop :=
  readPart st' = movePages m ((readPart st).moveIds k)
    ∧ left' = left.map (moveIds k)
    ∧ st'.page = st.page + m
    ∧ m % 2 = 0
    ∧ (m = 0 ∨ (1 < st.page ∧ 1 < st'.page))
    ∧ (k = 0 ∨ env.hardEmpty = true)

def movePageOut (k m : Int) (po : PageOut) : PageOut :=
  { po with number := po.number + m, ids := po.ids.map (· + k) }

/-- Two states of the search, the second that of the first moved. The column
closed last is the same moved, or in both it is on a page before. -/
def NodeMoved (env : Env) (k m : Int) (n n' : Node) : Prop :=
  Moved env k m n.state n.left n'.state n'.left
    ∧ n'.leftSpread = n.leftSpread.map (movePair m)
    ∧ n'.pages = n.pages
    ∧ n'.cost = n.cost
    ∧ n'.pending = (n.pending.1.map (· + m), n.pending.2)
    ∧ n'.dRev = n.dRev
    ∧ n'.shortfallsRev = n.shortfallsRev.map (movePair m)
    ∧ n'.greedy = n.greedy
    ∧ (n'.state.done.take 1 = (n.state.done.take 1).map (movePageOut k m)
        ∨ (closed n.state = true ∧ closed n'.state = true))

/-- Two results that the search does not tell apart: the same d of each page,
and states that place the same. -/
def SolvedSame (a b : GridSolved) : Prop := a.ds = b.ds ∧ sameState a.st b.st = true

/-- An interval kept whose result is that of solving it from its start. -/
def Valid (g : Placer) (env : Env) (fuel : Nat) (i : GridInterval) : Prop :=
  ∃ r, solveWith g env fuel i.start i.input = some r ∧ SolvedSame i.solved r

def IntervalSame (a b : GridInterval) : Prop :=
  a.input = b.input ∧ sameState a.start b.start = true ∧ SolvedSame a.solved b.solved

/-! ## Moving ids and pages -/

theorem comp_eq {α β γ : Type} (f : β → γ) (g : α → β) : f ∘ g = fun x => f (g x) := rfl

theorem movePair_eq (k : Int) : movePair k = fun p => (p.1 + k, p.2) := rfl

theorem isEmpty_iff {α : Type} (xs : List α) : xs.isEmpty = true ↔ xs = [] := by
  cases xs <;> simp [List.isEmpty]

theorem map_add_map (k l : Int) (xs : List Int) : (xs.map (· + l)).map (· + k) = xs.map (· + (l + k)) := by
  simp [List.map_map, comp_eq, Int.add_assoc]

theorem map_add_zero (xs : List Int) : xs.map (· + 0) = xs := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [ih]

theorem map_id_of {α : Type} (f : α → α) (h : ∀ x, f x = x) (xs : List α) : xs.map f = xs := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp [h, ih]

theorem root_adr0893_i2_moveIds_ids (k : Int) (f : Flow) :
    (moveIds k f).ids = f.ids.map (· + k) ∧ (moveIds k f).shape = f.shape ∧ (moveIds k f).slot = f.slot :=
  ⟨rfl, rfl, rfl⟩

theorem root_adr0893_i2_moveIds_add (k l : Int) (f : Flow) : moveIds k (moveIds l f) = moveIds (l + k) f := by
  simp only [moveIds, map_add_map]

theorem moveIds_zero (f : Flow) : moveIds 0 f = f := by
  simp only [moveIds, map_add_zero]

theorem root_adr0893_i2_moveIds_back (k : Int) (f : Flow) : moveIds (-k) (moveIds k f) = f := by
  rw [root_adr0893_i2_moveIds_add, Int.add_right_neg, moveIds_zero]

theorem root_adr0892_i5_movePages_add (k l : Int) (st : St) : movePages k (movePages l st) = movePages (l + k) st := by
  simp [movePages, movePair_eq, List.map_map, comp_eq, Int.add_assoc, Option.map_map]

theorem root_adr0893_i2_sameFlows_iff (k : Int) (old new : List Flow) :
    sameFlows k old new = true ↔ new = old.map (moveIds k) := by
  simp only [sameFlows, beq_iff_eq]
  exact eq_comm

theorem movePages_zero (st : St) : movePages 0 st = st := by
  have hp : movePair 0 = id := by funext p; simp [movePair]
  simp [movePages, hp]

/-- Ids `k` on and pages `m` on. -/
def mv (k m : Int) (st : St) : St := movePages m (st.moveIds k)

theorem mv_mv (k m l n : Int) (st : St) : mv k m (mv l n st) = mv (l + k) (n + m) st := by
  simp [mv, movePages, St.moveIds, movePair_eq, List.map_map, comp_eq, Int.add_assoc, Option.map_map]

theorem mv_zero (m : Int) (st : St) : mv 0 m st = movePages m st := by
  simp [mv, movePages, St.moveIds]

/-! ## States that place the same -/

theorem samePlacing_iff (a b : St) : samePlacing a b = true ↔
    (bare a = bare b ∧ afterPageFigure a = afterPageFigure b)
      ∧ ((a.noBreak = [] ∧ closed a = true ∧ closed b = true) ∨ a.done.take 1 = b.done.take 1) := by
  simp [samePlacing, and_assoc, isEmpty_iff]

theorem afterPageFigure_unsectioned (a : St) : afterPageFigure (unsectioned a) = afterPageFigure a := rfl

theorem closed_unsectioned (a : St) : closed (unsectioned a) = closed a := rfl

/-- The state without its columns closed, its sections and what each page placed sets anew. -/
def core (st : St) : St := bare (unsectioned st)

theorem sameState_iff (a b : St) : sameState a b = true ↔
    (core a = core b ∧ afterPageFigure a = afterPageFigure b)
      ∧ ((a.noBreak = [] ∧ closed a = true ∧ closed b = true) ∨ a.done.take 1 = b.done.take 1) :=
  samePlacing_iff _ _

theorem core_noBreak {a b : St} (h : core a = core b) : a.noBreak = b.noBreak :=
  show (core a).noBreak = (core b).noBreak from congrArg _ h
theorem core_page {a b : St} (h : core a = core b) : a.page = b.page :=
  show (core a).page = (core b).page from congrArg _ h

theorem sameState_refl (a : St) : sameState a a = true :=
  (sameState_iff a a).2 ⟨⟨rfl, rfl⟩, Or.inr rfl⟩

theorem sameState_symm (a b : St) (h : sameState a b = true) : sameState b a = true := by
  rw [sameState_iff] at h ⊢
  obtain ⟨⟨hc, hf⟩, h⟩ := h
  refine ⟨⟨hc.symm, hf.symm⟩, ?_⟩
  cases h with
  | inl h => exact Or.inl ⟨(core_noBreak hc).symm.trans h.1, h.2.2, h.2.1⟩
  | inr h => exact Or.inr h.symm

theorem closed_of_take (a b : St) (hp : a.page = b.page) (h : a.done.take 1 = b.done.take 1) : closed a = closed b := by
  simp only [closed, hp, h]

theorem sameState_trans (a b c : St) (ab : sameState a b = true) (bc : sameState b c = true) :
    sameState a c = true := by
  rw [sameState_iff] at ab bc ⊢
  obtain ⟨⟨hc, hf⟩, h⟩ := ab
  obtain ⟨⟨hc', hf'⟩, h'⟩ := bc
  refine ⟨⟨hc.trans hc', hf.trans hf'⟩, ?_⟩
  cases h with
  | inl h =>
    cases h' with
    | inl h' => exact Or.inl ⟨h.1, h.2.1, h'.2.2⟩
    | inr h' => exact Or.inl ⟨h.1, h.2.1, (closed_of_take b c (core_page hc') h').symm.trans h.2.2⟩
  | inr h =>
    cases h' with
    | inl h' => exact Or.inl ⟨(core_noBreak hc).trans h'.1, (closed_of_take a b (core_page hc) h).trans h'.2.1, h'.2.2⟩
    | inr h' => exact Or.inr (h.trans h')

theorem closed_of_sameState (a b : St) (h : sameState a b = true) : closed a = closed b := by
  rw [sameState_iff] at h
  cases h.2 with
  | inl g => exact g.2.1.trans g.2.2.symm
  | inr g => exact closed_of_take a b (core_page h.1.1) g

theorem holdsNoId_of_core (a b : St) (hc : core a = core b) (cl : closed a = closed b) : holdsNoId a = holdsNoId b := by
  have h1 : a.heldKey = b.heldKey :=
    show (core a).heldKey = (core b).heldKey from congrArg _ hc
  have h2 : a.heldRest = b.heldRest :=
    show (core a).heldRest = (core b).heldRest from congrArg _ hc
  have h3 : a.deferredOrigins = b.deferredOrigins :=
    show (core a).deferredOrigins = (core b).deferredOrigins from congrArg _ hc
  have h4 : a.noBreak = b.noBreak :=
    show (core a).noBreak = (core b).noBreak from congrArg _ hc
  simp only [holdsNoId, h1, h2, h3, h4, cl]

theorem holdsNoId_of_sameState (a b : St) (h : sameState a b = true) : holdsNoId a = holdsNoId b :=
  holdsNoId_of_core a b ((sameState_iff a b).1 h).1.1 (closed_of_sameState a b h)

theorem movedBy_eq_some (a b : St) (m : Int) : movedBy a b = some m ↔
    m = b.page - a.page ∧ m % 2 = 0 ∧ (m = 0 ∨ (1 < a.page ∧ 1 < b.page))
      ∧ samePlacing (unsectioned (movePages m a)) (unsectioned b) = true := by
  simp only [movedBy]
  constructor
  · intro h
    split at h
    · rename_i hc
      cases h
      simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq] at hc
      exact ⟨rfl, hc.1.1, hc.1.2, hc.2⟩
    · cases h
  · rintro ⟨rfl, h1, h2, h3⟩
    rw [if_pos]
    simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq]
    exact ⟨⟨h1, h2⟩, h3⟩

theorem movedBy_zero_iff (a b : St) : movedBy a b = some 0 ↔ sameState a b = true := by
  rw [movedBy_eq_some, movePages_zero]
  constructor
  · intro h; exact h.2.2.2
  · intro h
    have hp : a.page = b.page := core_page ((sameState_iff a b).1 h).1.1
    exact ⟨by omega, rfl, Or.inl rfl, h⟩

/-- `whole` of `readPart`: a page placed reads all of the column closed last. -/
def whole (st : St) : Bool :=
  (st.done.take 1).any fun po => !(po.number < st.page) || st.noBreak.any (· ≤ po.number)

theorem readPart_eq (st : St) : readPart st = { core st with
    done := if whole st then st.done.take 1 else if afterPageFigure st then [⟨st.page - 1, true, 0, []⟩] else [] } := rfl

theorem readPart_ext {a b : St} (hc : core a = core b) (hd : (readPart a).done = (readPart b).done) :
    readPart a = readPart b := by
  rw [readPart_eq, readPart_eq] at *
  simp only at hd
  rw [hd, hc]

theorem core_readPart (st : St) : core (readPart st) = core st := rfl

theorem core_mv (k m : Int) (st : St) : core (mv k m st) = mv k m (core st) := rfl

theorem take_one_map {α β : Type} (f : α → β) (xs : List α) : (xs.map f).take 1 = (xs.take 1).map f := by
  cases xs <;> rfl

theorem mv_done (k m : Int) (st : St) : (mv k m st).done = st.done.map (movePageOut k m) := by
  simp only [mv, movePages, St.moveIds, List.map_map, comp_eq]
  rfl

theorem afterPageFigure_mv (k m : Int) (st : St) : afterPageFigure (mv k m st) = afterPageFigure st := by
  have hp : (mv k m st).page = st.page + m := rfl
  simp only [afterPageFigure, mv_done, hp]
  cases st.done with
  | nil => rfl
  | cons po _ =>
    simp only [List.map, movePageOut]
    congr 1
    rw [Bool.eq_iff_iff]
    simp only [beq_iff_eq]
    omega

theorem any_le_shift (m n : Int) (xs : List Int) : (xs.map (· + m)).any (· ≤ n + m) = xs.any (· ≤ n) := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.map, List.any, ih]
    congr 1
    simp only [decide_eq_decide]
    omega

theorem whole_mv (k m : Int) (st : St) : whole (mv k m st) = whole st := by
  have hp : (mv k m st).page = st.page + m := rfl
  have hn : (mv k m st).noBreak = st.noBreak.map (· + m) := rfl
  simp only [whole, mv_done, hp, hn]
  cases st.done with
  | nil => rfl
  | cons po _ =>
    simp only [List.map, List.take, List.any, movePageOut, any_le_shift]
    have : decide (po.number + m < st.page + m) = decide (po.number < st.page) := by
      simp only [decide_eq_decide]; omega
    rw [this]

theorem readPart_mv (k m : Int) (st : St) : readPart (mv k m st) = mv k m (readPart st) := by
  rw [readPart_eq, readPart_eq, whole_mv, afterPageFigure_mv, core_mv]
  have hp : (mv k m st).page = st.page + m := rfl
  have key : (if whole st = true then List.take 1 (mv k m st).done
        else if afterPageFigure st = true then [⟨(mv k m st).page - 1, true, 0, []⟩] else [])
      = (if whole st = true then st.done.take 1 else if afterPageFigure st then [⟨st.page - 1, true, 0, []⟩] else []).map
          (movePageOut k m) := by
    rw [mv_done, take_one_map, hp]
    split
    · rfl
    · split
      · simp only [List.map, movePageOut]
        have : st.page + m - 1 = st.page - 1 + m := by omega
        rw [this]
      · rfl
  rw [key]
  generalize (if whole st = true then st.done.take 1 else if afterPageFigure st then [(⟨st.page - 1, true, 0, []⟩ : PageOut)] else []) = d
  have := mv_done k m { core st with done := d }
  rw [← this]
  rfl

theorem not_whole (st : St) (h : whole st = false) : closed st = true := by
  simp only [whole, closed] at *
  cases hd : st.done.take 1 with
  | nil => rfl
  | cons po t =>
    have ht : t = [] := by
      cases hs : st.done with
      | nil => rw [hs] at hd; cases hd
      | cons x y => rw [hs] at hd; simp only [List.take] at hd; cases hd; rfl
    subst ht
    rw [hd] at h
    simp only [List.any, Bool.or_false, Bool.or_eq_false_iff] at h
    simp only [List.all, Bool.and_true]
    simpa using h.1

theorem whole_of_not_closed (st : St) (h : closed st = false) : whole st = true := by
  cases hw : whole st with
  | true => rfl
  | false => rw [not_whole st hw] at h; cases h

theorem not_whole_of (st : St) (hn : st.noBreak = []) (hc : closed st = true) : whole st = false := by
  simp only [whole, closed, hn] at *
  cases hd : st.done with
  | nil => rfl
  | cons po t =>
    rw [hd] at hc
    simp only [List.take, List.all, Bool.and_true] at hc
    simp [List.take, List.any]
    simpa using hc

theorem afterPageFigure_readPart (st : St) : afterPageFigure (readPart st) = afterPageFigure st := by
  rw [readPart_eq]
  split
  · simp only [afterPageFigure]
    cases st.done <;> rfl
  · split
    · rename_i h
      rw [h]
      simp [afterPageFigure, core, bare, unsectioned]
    · rename_i h
      simp only [Bool.not_eq_true] at h
      rw [h]; rfl

/-- The column closed last of a state read as another moved: the same moved, or read whole in neither. -/
theorem whole_of_read (k m : Int) (a b : St) (h : readPart b = mv k m (readPart a)) (hw : whole a = true) :
    whole b = true ∧ b.done.take 1 = (a.done.take 1).map (movePageOut k m) := by
  have hc : core b = mv k m (core a) := by rw [← core_readPart b, h, core_mv, core_readPart]
  have hd : (readPart b).done = (a.done.take 1).map (movePageOut k m) := by
    rw [h, mv_done, readPart_eq a, hw]; rfl
  have hp : b.page = a.page + m := by show (core b).page = _; rw [hc]; rfl
  have hn : b.noBreak = a.noBreak.map (· + m) := by show (core b).noBreak = _; rw [hc]; rfl
  cases hwb : whole b with
  | true =>
    rw [readPart_eq b, hwb] at hd
    exact ⟨rfl, hd⟩
  | false =>
    exfalso
    rw [readPart_eq b, hwb] at hd
    simp only [whole] at hw hwb
    cases ha : a.done with
    | nil => rw [ha] at hw; cases hw
    | cons po t =>
      rw [ha] at hd hw
      simp only [List.take, List.map, List.any, Bool.or_false] at hd hw
      cases hf : afterPageFigure b with
      | false => simp [hf] at hd
      | true =>
        simp only [hf, if_true, movePageOut] at hd
        have hnum : b.page - 1 = po.number + m := by
          simp at hd; exact hd.1
        simp only [Bool.or_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at hw
        cases hw with
        | inl hw => omega
        | inr hw =>
          cases hb : b.done with
          | nil => rw [afterPageFigure, hb] at hf; cases hf
          | cons qo s =>
            rw [hb] at hwb
            rw [afterPageFigure, hb] at hf
            simp only [List.take, List.any, Bool.or_false, Bool.or_eq_false_iff] at hwb
            simp only [Bool.and_eq_true, beq_iff_eq] at hf
            have e : qo.number = po.number + m := by omega
            rw [hn, e, any_le_shift, hw] at hwb
            cases hwb.2

theorem read_back (k m : Int) (a b : St) (h : readPart b = mv k m (readPart a)) : readPart a = mv (-k) (-m) (readPart b) := by
  rw [h, mv_mv, Int.add_right_neg, Int.add_right_neg, mv_zero, movePages_zero]

theorem whole_eq_of_read (k m : Int) (a b : St) (h : readPart b = mv k m (readPart a)) : whole b = whole a := by
  cases ha : whole a with
  | true => exact (whole_of_read k m a b h ha).1
  | false =>
    cases hb : whole b with
    | false => rfl
    | true => rw [(whole_of_read _ _ b a (read_back k m a b h) hb).1] at ha; cases ha

theorem heads_of_read (k m : Int) (a b : St) (h : readPart b = mv k m (readPart a)) :
    b.done.take 1 = (a.done.take 1).map (movePageOut k m)
      ∨ (whole a = false ∧ whole b = false ∧ closed a = true ∧ closed b = true) := by
  cases ha : whole a with
  | true => exact Or.inl (whole_of_read k m a b h ha).2
  | false =>
    have hb := (whole_eq_of_read k m a b h).trans ha
    exact Or.inr ⟨rfl, hb, not_whole a ha, not_whole b hb⟩

theorem core_of_read (k m : Int) (a b : St) (h : readPart b = mv k m (readPart a)) : core b = mv k m (core a) := by
  rw [← core_readPart b, h, core_mv, core_readPart]

theorem figure_of_read (k m : Int) (a b : St) (h : readPart b = mv k m (readPart a)) :
    afterPageFigure b = afterPageFigure a := by
  rw [← afterPageFigure_readPart b, h, afterPageFigure_mv, afterPageFigure_readPart]

/-- What is read of a state moved, from its parts. -/
theorem read_of_parts (k m : Int) (a b : St) (hc : core b = mv k m (core a))
    (hf : afterPageFigure b = afterPageFigure a)
    (hd : b.done.take 1 = (a.done.take 1).map (movePageOut k m) ∨ (whole a = false ∧ whole b = false)) :
    readPart b = mv k m (readPart a) := by
  rw [← readPart_mv]
  have hc' : core b = core (mv k m a) := hc
  have hp : b.page = (mv k m a).page := core_page hc'
  have hn : b.noBreak = (mv k m a).noBreak := core_noBreak hc'
  apply readPart_ext hc'
  rw [readPart_eq, readPart_eq]
  simp only
  rw [hf, afterPageFigure_mv, whole_mv, hp]
  cases hd with
  | inl hd =>
    rw [← take_one_map, ← mv_done] at hd
    have : whole b = whole a := by rw [← whole_mv k m a]; simp only [whole, hd, hp, hn]
    rw [this, hd]
  | inr hd => rw [hd.1, hd.2]; rfl

theorem movePageOut_zero : movePageOut 0 0 = id := by
  funext po; simp [movePageOut, map_add_zero]

theorem mv_zero_zero (st : St) : mv 0 0 st = st := by rw [mv_zero, movePages_zero]

theorem read_of_sameState (a b : St) (h : sameState a b = true) : readPart a = readPart b := by
  rw [sameState_iff] at h
  obtain ⟨⟨hc, hf⟩, h⟩ := h
  have := read_of_parts 0 0 b a (by rw [mv_zero_zero]; exact hc) hf (by
    cases h with
    | inl h => exact Or.inr ⟨not_whole_of b ((core_noBreak hc).symm.trans h.1) h.2.2, not_whole_of a h.1 h.2.1⟩
    | inr h => left; rw [h, movePageOut_zero]; simp)
  rwa [mv_zero_zero] at this

/-- Two states read the same place the same when no no-break waits, or the column closed last is the same. -/
theorem sameState_of_read (a b : St) (h : readPart a = readPart b)
    (hn : a.noBreak = [] ∨ a.done.take 1 = b.done.take 1) : sameState a b = true := by
  rw [← mv_zero_zero (readPart b)] at h
  rw [sameState_iff]
  have hc := core_of_read 0 0 b a h
  rw [mv_zero_zero] at hc
  refine ⟨⟨hc, figure_of_read 0 0 b a h⟩, ?_⟩
  cases heads_of_read 0 0 b a h with
  | inl g => right; rw [g, movePageOut_zero]; simp
  | inr g =>
    cases hn with
    | inl hn => exact Or.inl ⟨hn, g.2.2.2, g.2.2.1⟩
    | inr hn => exact Or.inr hn

/-! ## What a page placed reads -/

theorem moved_of_sameState (env : Env) (a b : St) (left : List Flow) (h : sameState a b = true) :
    Moved env 0 0 a left b left := by
  refine ⟨?_, (map_id_of _ moveIds_zero left).symm, ?_, rfl, Or.inl rfl, Or.inl rfl⟩
  · show _ = mv 0 0 _
    rw [mv_zero_zero]; exact (read_of_sameState a b h).symm
  · rw [core_page ((sameState_iff a b).1 h).1.1]; omega

theorem moved_of_movedBy (env : Env) (guess st : St) (left : List Flow) (m : Int) (h : movedBy guess st = some m) :
    Moved env 0 m guess left st left := by
  rw [movedBy_eq_some] at h
  obtain ⟨h1, h2, h3, h4⟩ := h
  refine ⟨?_, (map_id_of _ moveIds_zero left).symm, by omega, h2, h3, Or.inl rfl⟩
  show _ = mv 0 m _
  rw [← readPart_mv, mv_zero]
  exact (read_of_sameState _ _ h4).symm

theorem mv_ids_of_empty (k : Int) (st : St) (h1 : st.heldKey = []) (h2 : st.heldRest = []) (h3 : st.deferredOrigins = [])
    (h4 : ∀ po, po ∈ st.done → po.ids = []) (h5 : st.unmet = []) : st.moveIds k = st := by
  have : st.done.map (fun po => { po with ids := po.ids.map (· + k) }) = st.done := by
    have gen : ∀ xs : List PageOut, (∀ po, po ∈ xs → po.ids = []) →
        xs.map (fun po => { po with ids := po.ids.map (· + k) }) = xs := by
      intro xs
      induction xs with
      | nil => intro _; rfl
      | cons x xs ih =>
        intro h
        have hx := h x (List.mem_cons_self _ _)
        rw [List.map, ih (fun po hp => h po (List.mem_cons_of_mem _ hp)), hx]
        congr 1
        cases x; simp_all
    exact gen _ h4
  cases st
  simp_all [St.moveIds]

/-- Of a state that holds no id, a page placed reads no id. -/
theorem read_noId (k : Int) (st : St) (h : holdsNoId st = true) : (readPart st).moveIds k = readPart st := by
  simp only [holdsNoId, Bool.and_eq_true, isEmpty_iff] at h
  obtain ⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩ := h
  apply mv_ids_of_empty k (readPart st) h1 h2 h3 _ rfl
  rw [readPart_eq, not_whole_of st h4 h5]
  intro po hp
  cases hf : afterPageFigure st <;> simp [hf] at hp
  rw [hp]

/-- Conditions 2 to 5 of the ADR give `Moved`. -/
theorem moved_of_holdsNoId (env : Env) (old st : St) (left : List Flow) (k m : Int)
    (pages : movedBy old st = some m) (ids : k = 0 ∨ (env.hardEmpty = true ∧ holdsNoId old = true)) :
    Moved env k m old left st (left.map (moveIds k)) := by
  have h := moved_of_movedBy env old st left m pages
  cases ids with
  | inl hk => subst hk; exact ⟨h.1, rfl, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, Or.inl rfl⟩
  | inr hk =>
    refine ⟨?_, rfl, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, Or.inr hk.1⟩
    rw [read_noId k old hk.2, ← mv_zero]
    exact h.1

theorem join_ids_map {α : Type} (k : Int) (f : α → List Int) (g : α → α) (hg : ∀ x, f (g x) = (f x).map (· + k)) (xs : List α) :
    ((xs.map g).map f).join = ((xs.map f).join).map (· + k) := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp only [List.map, List.join, ih, hg, List.map_append]

theorem reachIds_moved (k m : Int) (st st' : St) (left : List Flow) (h : readPart st' = mv k m (readPart st)) :
    reachIds st' (left.map (moveIds k)) = (reachIds st left).map (· + k) := by
  simp only [reachIds, h, List.map_append]
  rw [join_ids_map k Flow.ids (moveIds k) (fun _ => rfl), mv_done,
    join_ids_map k PageOut.ids (movePageOut k m) (fun _ => rfl)]
  congr 2
  simp only [mv, movePages, St.moveIds, List.map_map, comp_eq]

theorem headD_map (k : Int) (xs : List Int) (h : xs ≠ []) : (xs.map (· + k)).headD 0 = xs.headD 0 + k := by
  cases xs with
  | nil => exact absurd rfl h
  | cons x xs => rfl

theorem baseOf_of_moved (env : Env) (k m : Int) (st st' : St) (left left' : List Flow)
    (h : Moved env k m st left st' left') (some : reachIds st left ≠ []) : baseOf st' left' = baseOf st left + k := by
  obtain ⟨h1, h2, _⟩ := h
  subst h2
  simp only [baseOf]
  rw [reachIds_moved k m st st' left h1, headD_map k _ some]

theorem nil_of_map_nil {α β : Type} {f : α → β} {xs : List α} (h : xs.map f = []) : xs = [] := by
  cases xs with
  | nil => rfl
  | cons x xs => cases h

theorem false_ne_true : (false = true) = False := by simp

theorem join_nil {α : Type} (f : α → List Int) (xs : List α) (h : (xs.map f).join = []) : ∀ x, x ∈ xs → f x = [] := by
  induction xs with
  | nil => intro x hx; cases hx
  | cons y ys ih =>
    simp only [List.map, List.join, List.append_eq_nil] at h
    intro x hx
    cases hx with
    | head => exact h.1
    | tail _ hx => exact ih h.2 x hx

theorem map_eq_self {α : Type} (f : α → α) (xs : List α) (h : ∀ x, x ∈ xs → f x = x) : xs.map f = xs := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    rw [List.map, h x (List.mem_cons_self _ _), ih fun y hy => h y (List.mem_cons_of_mem _ hy)]

theorem moveIds_noId (k : Int) (f : Flow) (h : f.ids = []) : moveIds k f = f := by
  cases f; simp only at h; subst h; rfl

theorem flows_noId (k : Int) (fs : List Flow) (h : (fs.map (·.ids)).join = []) : fs.map (moveIds k) = fs :=
  map_eq_self _ _ fun f hf => moveIds_noId k f (join_nil _ fs h f hf)

theorem view_of_moved (env : Env) (k m : Int) (st st' : St) (left left' : List Flow)
    (h : Moved env k m st left st' left') : view env st' left' = view env st left := by
  have hb := baseOf_of_moved env k m st st' left left' h
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := h
  have h1 : readPart st' = mv k m (readPart st) := h1
  subst h2
  have hr := reachIds_moved k m st st' left h1
  have first : (st'.page == 1) = (st.page == 1) := by
    rw [Bool.eq_iff_iff]; simp only [beq_iff_eq]; omega
  have odd' : (st'.page % 2 == 1) = (st.page % 2 == 1) := by
    rw [Bool.eq_iff_iff]; simp only [beq_iff_eq]; omega
  -- the three parts that hold ids
  have parts : (if env.hardEmpty then none else some (baseOf st' (left.map (moveIds k))))
        = (if env.hardEmpty then none else some (baseOf st left))
      ∧ mv (-baseOf st' (left.map (moveIds k))) (-st'.page) (readPart st') = mv (-baseOf st left) (-st.page) (readPart st)
      ∧ (left.map (moveIds k)).map (moveIds (-baseOf st' (left.map (moveIds k)))) = left.map (moveIds (-baseOf st left)) := by
    by_cases hn : reachIds st left = []
    · have hn' : reachIds st' (left.map (moveIds k)) = [] := by rw [hr, hn]; rfl
      have b0 : baseOf st left = 0 := by simp only [baseOf, hn]; rfl
      have b0' : baseOf st' (left.map (moveIds k)) = 0 := by simp only [baseOf, hn']; rfl
      rw [b0, b0', h1, mv_mv]
      simp only [reachIds, List.append_eq_nil] at hn
      obtain ⟨⟨⟨⟨i1, i2⟩, i3⟩, i4⟩, i5⟩ := hn
      have hm : ∀ j, (readPart st).moveIds j = readPart st := fun j =>
        mv_ids_of_empty j _ i2 i3 (nil_of_map_nil i4) (join_nil _ _ i5) rfl
      refine ⟨rfl, ?_, ?_⟩
      · simp only [mv, hm]
        congr 1; omega
      · rw [flows_noId k left i1]
    · rw [hb hn, h1, mv_mv]
      refine ⟨?_, ?_, ?_⟩
      · cases h6 with
        | inl h6 => rw [h6, Int.add_zero]
        | inr h6 => rw [h6]; rfl
      · congr 1 <;> omega
      · have e : k + -(baseOf st left + k) = -baseOf st left := by omega
        simp only [List.map_map, comp_eq, root_adr0893_i2_moveIds_add, e]
  show View.mk _ _ _ _ _ = View.mk _ _ _ _ _
  rw [odd', first, parts.1]
  have p2 := parts.2.1
  simp only [mv] at p2
  rw [p2, parts.2.2]

theorem PageRun.move_eq (k m : Int) (r : PageRun) : r.move k m =
    { r with
      state := mv k m r.state
      left := r.left.map (moveIds k)
      unmets := r.unmets.map (moveIds k)
      drawn := r.drawn.map (moveIds k)
      leftRuled := r.leftRuled.map (· + k)
      lastFilled := r.lastFilled.map (· + m)
      empties := r.empties.map (movePair m)
      bodies := r.bodies.map (movePair m) } := rfl

theorem PageRun.move_move (k m l n : Int) (r : PageRun) : (r.move l n).move k m = r.move (l + k) (n + m) := by
  simp only [PageRun.move_eq, mv_mv, List.map_map, comp_eq, root_adr0893_i2_moveIds_add, Int.add_assoc, Option.map_map,
    movePair_eq]

theorem PageRun.move_noId (k l m : Int) (r : PageRun) (h : r.ids = []) : r.move k m = r.move l m := by
  simp only [PageRun.ids, List.append_eq_nil] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨i1, i2⟩, i3⟩, i4⟩, i5⟩, i6⟩, i7⟩, i8⟩, i9⟩ := h
  have hm : ∀ j, r.state.moveIds j = r.state := fun j =>
    mv_ids_of_empty j _ i1 i2 (nil_of_map_nil i3) (join_nil _ _ i4) i5
  simp only [PageRun.move_eq, mv, hm, flows_noId _ _ i6, flows_noId _ _ i7, flows_noId _ _ i8, i9, List.map]

theorem view_noId (env : Env) (st : St) (left : List Flow) (h : reachIds st left = []) : (view env st left).ids = [] := by
  simp only [reachIds, List.append_eq_nil] at h
  obtain ⟨⟨⟨⟨i1, i2⟩, i3⟩, i4⟩, i5⟩ := h
  have hm : ∀ j, (readPart st).moveIds j = readPart st := fun j =>
    mv_ids_of_empty j _ i2 i3 (nil_of_map_nil i4) (join_nil _ _ i5) rfl
  have e : ((movePages (-st.page) (readPart st)).done.map (·.ids)) = (readPart st).done.map (·.ids) := by
    simp only [movePages, List.map_map, comp_eq]
  have e1 : (movePages (-st.page) (readPart st)).heldKey = [] := i2
  have e2 : (movePages (-st.page) (readPart st)).heldRest = [] := i3
  have e3 : (movePages (-st.page) (readPart st)).deferredOrigins = [] := by
    show (readPart st).deferredOrigins.map _ = []
    rw [nil_of_map_nil i4]; rfl
  simp only [view, View.ids, hm, flows_noId _ _ i1, i1, e, i5, e1, e2, e3, List.map, List.append_nil]

theorem placePage_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (st st' : St)
    (left left' : List Flow) (d : Nat) (h : Moved env k m st left st' left') :
    placePage g env more st' left' d = (placePage g env more st left d).move k m := by
  simp only [placePage]
  rw [view_of_moved env k m st st' left left' h, PageRun.move_move, h.2.2.1]
  by_cases hn : reachIds st left = []
  · exact PageRun.move_noId _ _ _ _ (wb.noNewIds env more _ d (view_noId env st left hn))
  · rw [baseOf_of_moved env k m st st' left left' h hn]

/-! ## Costs -/

theorem accountSpreadMismatch_moved (env : Env) (m : Int) (even : m % 2 = 0) (prevLeft : Option (Int × Nat))
    (bodies : List (Int × Nat)) :
    accountSpreadMismatch env (prevLeft.map (movePair m)) (bodies.map (movePair m))
      = ((accountSpreadMismatch env prevLeft bodies).1.map (movePair m), (accountSpreadMismatch env prevLeft bodies).2) := by
  simp only [accountSpreadMismatch]
  cases env.balanceSpreads with
  | false => rfl
  | true =>
    simp only [Bool.not_true, false_ne_true, if_false]
    generalize (0 : Nat) = c
    induction bodies generalizing prevLeft c with
    | nil => rfl
    | cons b bs ih =>
      simp only [List.map, List.foldl]
      have hodd : ((movePair m b).1 % 2 == 0) = (b.1 % 2 == 0) := by
        rw [Bool.eq_iff_iff]; simp only [beq_iff_eq, movePair]; omega
      rw [hodd]
      cases (b.1 % 2 == 0) with
      | true =>
        simp only [if_true]
        exact ih (some b) c
      | false =>
        simp only [false_ne_true, if_false]
        cases prevLeft with
        | none => exact ih none c
        | some l =>
          simp only [Option.map]
          have hl : ((movePair m l).1 == (movePair m b).1 - 1) = (l.1 == b.1 - 1) := by
            rw [Bool.eq_iff_iff]; simp only [beq_iff_eq, movePair]; omega
          rw [hl]
          cases (l.1 == b.1 - 1) with
          | true => exact ih none _
          | false => exact ih none _

theorem ltOpt_moved (m p : Int) (o : Option Int) : ltOpt (p + m) (o.map (· + m)) = ltOpt p o := by
  cases o with
  | none => rfl
  | some q => simp only [Option.map, ltOpt, decide_eq_decide]; omega

theorem gtOpt_moved (m p : Int) (o : Option Int) : gtOpt (p + m) (o.map (· + m)) = gtOpt p o := by
  cases o with
  | none => rfl
  | some q => simp only [Option.map, gtOpt, decide_eq_decide]; omega

theorem leOpt_moved (m p : Int) (o : Option Int) : leOpt (p + m) (o.map (· + m)) = leOpt p o := by
  cases o with
  | none => rfl
  | some q => simp only [Option.map, leOpt, decide_eq_decide]; omega

theorem maxOpt_moved (m : Int) (a b : Option Int) : maxOpt (a.map (· + m)) (b.map (· + m)) = (maxOpt a b).map (· + m) := by
  cases a with
  | none => cases b <;> rfl
  | some a =>
    cases b with
    | none => rfl
    | some b =>
      simp only [Option.map, maxOpt]
      by_cases h : a < b
      · rw [if_pos h, if_pos (by omega)]
      · rw [if_neg h, if_neg (by omega)]

theorem takeWhile_moved (f : Int × Nat → Int × Nat) (p q : Int × Nat → Bool)
    (h : ∀ x, q (f x) = p x) (xs : List (Int × Nat)) :
    (xs.map f).takeWhile q = (xs.takeWhile p).map f := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.map, List.takeWhile, h]
    cases p x with
    | true => simp only [List.map, ih]
    | false => rfl

theorem dropWhile_moved (f : Int × Nat → Int × Nat) (p q : Int × Nat → Bool)
    (h : ∀ x, q (f x) = p x) (xs : List (Int × Nat)) :
    (xs.map f).dropWhile q = (xs.dropWhile p).map f := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.map, List.dropWhile, h]
    cases p x with
    | true => exact ih
    | false => rfl

theorem filter_moved {α β : Type} (f : α → β) (p : α → Bool) (q : β → Bool) (xs : List α)
    (h : ∀ x, x ∈ xs → q (f x) = p x) :
    (xs.map f).filter q = (xs.filter p).map f := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    have ih' := ih fun y hy => h y (List.mem_cons_of_mem _ hy)
    simp only [List.map, List.filter, h x (List.mem_cons_self _ _)]
    cases p x with
    | true => simp only [List.map, ih']
    | false => exact ih'

theorem sumSquares_moved (m : Int) (xs : List (Int × Nat)) : sumSquares (xs.map (movePair m)) = sumSquares xs := by
  simp only [sumSquares]
  generalize (0 : Nat) = c
  induction xs generalizing c with
  | nil => rfl
  | cons x _ ih => exact ih _

theorem accountClosedPageCosts_moved (env : Env) (m : Int) (even : m % 2 = 0) (finished : Bool)
    (lastFilled : Option Int) (pending : Option Int × Nat) (prevLeft : Option (Int × Nat))
    (empties bodies : List (Int × Nat)) :
    accountClosedPageCosts env finished (lastFilled.map (· + m)) (pending.1.map (· + m), pending.2)
        (prevLeft.map (movePair m)) (empties.map (movePair m)) (bodies.map (movePair m))
      = let c := accountClosedPageCosts env finished lastFilled pending prevLeft empties bodies
        (c.1.map (movePair m), c.2.1, (c.2.2.1.map (· + m), c.2.2.2)) := by
  have hlt : ∀ x : Int × Nat, ltOpt (movePair m x).1 (lastFilled.map (· + m)) = ltOpt x.1 lastFilled :=
    fun x => ltOpt_moved m x.1 lastFilled
  have hnlt : ∀ x : Int × Nat, (!ltOpt (movePair m x).1 (lastFilled.map (· + m))) = !ltOpt x.1 lastFilled :=
    fun x => by rw [hlt]
  simp only [accountClosedPageCosts]
  rw [takeWhile_moved (movePair m) _ _ hlt, dropWhile_moved (movePair m) _ _ hlt,
    filter_moved (movePair m) _ _ empties (fun x _ => hlt x), filter_moved (movePair m) _ _ empties (fun x _ => hnlt x),
    sumSquares_moved, sumSquares_moved, accountSpreadMismatch_moved env m even prevLeft]
  simp only
  rw [accountSpreadMismatch_moved env m even, maxOpt_moved]
  cases lastFilled with
  | none => cases finished <;> rfl
  | some l =>
    simp only [Option.map_some', gtOpt_moved]
    cases finished <;> rfl

/-! ## The search of one interval -/

theorem dpRank_moved (env : Env) (k m : Int) (n n' : Node) (h : NodeMoved env k m n n') : dpRank n' = dpRank n := by
  obtain ⟨_, _, h3, h4, _, h6, _⟩ := h
  simp only [dpRank, h3, h4, h6]

/-- The key of a state of the search moved, from the key. -/
def moveKey (spreads : Bool) (k m : Int) (x : Int × Plain × List Int × List (Int × Int) × List Int × Option Int × Bool
    × List Flow × Option (Int × Nat) × Option Int × Nat) : Int × Plain × List Int × List (Int × Int) × List Int × Option Int
    × Bool × List Flow × Option (Int × Nat) × Option Int × Nat :=
  let (page, plain, held, origins, noBreak, needAt, figure, left, leftSpread, pending) := x
  (page + m, plain, held.map (· + k), origins.map (fun o => (o.1 + k, o.2 + if spreads then m / 2 else m)), noBreak.map (· + m),
    needAt.map (· + m), figure, left.map (moveIds k), leftSpread.map (movePair m), pending.1.map (· + m), pending.2)

theorem dpKey_eq_moveKey (env : Env) (spreads : Bool) (k m : Int) (a a' : Node) (h : NodeMoved env k m a a') :
    dpKey spreads a' = moveKey spreads k m (dpKey spreads a) := by
  obtain ⟨⟨h1, h2, h3, h4, _⟩, h5, _, _, h6, _⟩ := h
  have h1 : readPart a'.state = mv k m (readPart a.state) := h1
  have hc := core_of_read k m _ _ h1
  have e1 : a'.state.plainKey = a.state.plainKey := by show (core a'.state).plainKey = _; rw [hc]; rfl
  have e2 : a'.state.heldKey = a.state.heldKey.map (· + k) := by show (core a'.state).heldKey = _; rw [hc]; rfl
  have e3 : a'.state.deferredOrigins = a.state.deferredOrigins.map fun o => (o.1 + k, o.2 + m) := by
    show (core a'.state).deferredOrigins = _; rw [hc]
    show List.map _ (List.map _ _) = _
    simp only [List.map_map, comp_eq]; rfl
  have e4 : a'.state.noBreak = a.state.noBreak.map (· + m) := by show (core a'.state).noBreak = _; rw [hc]; rfl
  have e5 : a'.state.needAt = a.state.needAt.map (· + m) := by show (core a'.state).needAt = _; rw [hc]; rfl
  have half : ∀ x : Int, (x + m) / 2 = x / 2 + m / 2 := by intro x; omega
  simp only [dpKey, moveKey, e1, e2, e3, e4, e5, h2, h3, h5, h6, figure_of_read k m _ _ h1, List.map_map, comp_eq]
  cases spreads with
  | true => simp only [if_true, half]
  | false => rfl

theorem moveKey_back (spreads : Bool) (k m : Int) (x) : moveKey spreads (-k) (if spreads then 2 * (-(m / 2)) else -m)
    (moveKey spreads k (if spreads then 2 * (m / 2) else m) x) = x := by
  obtain ⟨page, plain, held, origins, noBreak, needAt, figure, left, leftSpread, pending⟩ := x
  have hs : ∀ y : Int, 2 * y / 2 = y := by intro y; omega
  have h0 : ∀ y z : Int, y + z + -z = y := by intro y z; omega
  have h1 : ∀ y z : Int, y + 2 * z + 2 * -z = y := by intro y z; omega
  have hm : ∀ l : List Flow, (l.map (moveIds k)).map (moveIds (-k)) = l := by
    intro l; simp only [List.map_map, comp_eq, root_adr0893_i2_moveIds_back]; exact map_id_of _ (fun _ => rfl) l
  have hi : ∀ l : List Int, l.map (fun x => x) = l := map_id_of _ fun _ => rfl
  have hp : ∀ l : List (Int × Int), l.map (fun x => (x.1, x.2)) = l := map_id_of _ fun _ => rfl
  cases spreads with
  | false =>
    simp only [moveKey, false_ne_true, if_false, hm, List.map_map, comp_eq, h0, hi, hp, Option.map_map, movePair_eq]
    cases needAt <;> cases leftSpread <;> obtain ⟨_ | _, _⟩ := pending <;> rfl
  | true =>
    simp only [moveKey, if_true, hm, hs, List.map_map, comp_eq, h0, h1, hi, hp, Option.map_map, movePair_eq]
    cases needAt <;> cases leftSpread <;> obtain ⟨_ | _, _⟩ := pending <;> rfl

theorem dpKey_moved (env : Env) (spreads : Bool) (k m : Int) (a a' b b' : Node) (ha : NodeMoved env k m a a')
    (hb : NodeMoved env k m b b') : dpKey spreads a' = dpKey spreads b' ↔ dpKey spreads a = dpKey spreads b := by
  have even : m % 2 = 0 := ha.1.2.2.2.1
  rw [dpKey_eq_moveKey env spreads k m a a' ha, dpKey_eq_moveKey env spreads k m b b' hb]
  constructor
  · intro h
    have hm : (if spreads then 2 * (m / 2) else m) = m := by cases spreads <;> simp <;> omega
    have := congrArg (moveKey spreads (-k) (if spreads then 2 * (-(m / 2)) else -m)) h
    rw [← hm] at this
    have e : ∀ x, moveKey spreads (-k) (if spreads then 2 * (-((if spreads then 2 * (m / 2) else m) / 2)) else -(if spreads then 2 * (m / 2) else m))
        (moveKey spreads k (if spreads then 2 * (m / 2) else m) x) = x := by
      intro x; rw [hm]
      have := moveKey_back spreads k m x
      rwa [hm] at this
    rwa [e, e] at this
  · intro h; rw [h]

/-! ### A page placed goes on -/

/-- The state that `runWith` places a page from. -/
def runStart (st : St) : St :=
  { st with shortfalls := [], done := st.done.take 1, empties := [], bodies := [], unmet := [] }

theorem take_take_one {α : Type} (xs : List α) : (xs.take 1).take 1 = xs.take 1 := by cases xs <;> rfl

theorem readPart_runStart (st : St) : readPart (runStart st) = readPart st := by
  have ht : (runStart st).done.take 1 = st.done.take 1 := take_take_one _
  have hw : whole (runStart st) = whole st := by simp only [whole, ht]; rfl
  have hf : afterPageFigure (runStart st) = afterPageFigure st := by
    simp only [afterPageFigure, runStart]; cases st.done <;> rfl
  rw [readPart_eq, readPart_eq, ht, hw, hf]; rfl

theorem mem_map_of {α β : Type} {f : α → β} {xs : List α} {y : β} (h : y ∈ xs.map f) : ∃ x, x ∈ xs ∧ f x = y :=
  List.mem_map.1 h

/-- What H1 says of `placePage`. -/
theorem placePage_forward (g : Placer) (fw : Forward g) (env : Env) (more : Bool) (st : St) (left : List Flow) (d : Nat) :
    st.page ≤ (placePage g env more st left d).state.page
      ∧ (∀ po, po ∈ (placePage g env more st left d).state.done → st.page ≤ po.number)
      ∧ (∀ b, b ∈ (placePage g env more st left d).bodies → st.page ≤ b.1)
      ∧ (∀ p, p ∈ (placePage g env more st left d).state.noBreak → st.page ≤ p ∨ p ∈ st.noBreak) := by
  obtain ⟨h1, h2, h3, _, _, h6⟩ := fw env more (view env st left) d
  refine ⟨?_, ?_, ?_, ?_⟩
  · show st.page ≤ (g env more (view env st left) d).state.page + st.page
    omega
  · intro po hp
    have hp : po ∈ (mv (baseOf st left) st.page (g env more (view env st left) d).state).done := hp
    rw [mv_done] at hp
    obtain ⟨x, hx, rfl⟩ := mem_map_of hp
    have := h2 x hx
    show st.page ≤ x.number + st.page
    omega
  · intro b hb
    obtain ⟨x, hx, rfl⟩ := mem_map_of hb
    have := h3 x hx
    show st.page ≤ x.1 + st.page
    omega
  · intro p hp
    obtain ⟨x, hx, rfl⟩ := mem_map_of hp
    cases h6 x hx with
    | inl h => left; omega
    | inr h =>
      obtain ⟨y, hy, e⟩ := mem_map_of h
      have : x + st.page = y := by omega
      right; rw [this]; exact hy

/-- A state after a page placed: the columns it closed are put before the one closed last. -/
def stepped (r st : St) : St := { r with done := r.done ++ st.done.take 1 }

theorem stepped_nil (r st : St) (h : r.done = []) : (stepped r st).done = st.done.take 1 := by simp [stepped, h]

/-- With no column closed, a column not read before the page is not read after it, and the page after a
figure is that only when the page has not changed. -/
theorem stepped_stays (r st : St) (hd : r.done = []) (hw : whole st = false) (hp : st.page ≤ r.page)
    (hn : ∀ p, p ∈ r.noBreak → st.page ≤ p ∨ p ∈ st.noBreak) :
    whole (stepped r st) = false ∧ afterPageFigure (stepped r st) = (r.page == st.page && afterPageFigure st) := by
  have hs := stepped_nil r st hd
  cases h : st.done with
  | nil =>
    rw [h] at hs
    have hs : (stepped r st).done = [] := hs
    constructor
    · simp only [whole, hs]; rfl
    · simp only [afterPageFigure, hs, h, Bool.and_false]
  | cons po t =>
    rw [h] at hs
    have hs : (stepped r st).done = [po] := hs
    simp only [whole, h, List.take, List.any, Bool.or_false, Bool.or_eq_false_iff, Bool.not_eq_false', decide_eq_true_eq] at hw
    obtain ⟨hw1, hw2⟩ := hw
    have e1 : (stepped r st).page = r.page := rfl
    have e2 : (stepped r st).noBreak = r.noBreak := rfl
    constructor
    · simp only [whole, hs, List.take, List.any, Bool.or_false, Bool.or_eq_false_iff, Bool.not_eq_false', decide_eq_true_eq, e1, e2]
      refine ⟨by omega, ?_⟩
      cases ha : r.noBreak.any fun x => decide (x ≤ po.number) with
      | false => rfl
      | true =>
        obtain ⟨q, hq, hle⟩ := List.any_eq_true.1 ha
        simp only [decide_eq_true_eq] at hle
        cases hn q hq with
        | inl h => omega
        | inr h =>
          have : st.noBreak.any (fun x => decide (x ≤ po.number)) = true :=
            List.any_eq_true.2 ⟨q, h, by simp only [decide_eq_true_eq]; exact hle⟩
          rw [this] at hw2; cases hw2
    · simp only [afterPageFigure, hs, h, e1]
      cases po.figureOnly with
      | false => simp only [Bool.and_false]
      | true =>
        rw [Bool.eq_iff_iff]
        simp only [Bool.and_true, Bool.and_eq_true, beq_iff_eq]
        omega

theorem figure_of_heads (k m : Int) (a b : St) (hp : b.page = a.page + m)
    (hd : b.done.take 1 = (a.done.take 1).map (movePageOut k m)) : afterPageFigure b = afterPageFigure a := by
  simp only [afterPageFigure]
  cases ha : a.done with
  | nil =>
    cases hb : b.done with
    | nil => rfl
    | cons y t => rw [ha, hb] at hd; cases hd
  | cons x s =>
    cases hb : b.done with
    | nil => rw [ha, hb] at hd; cases hd
    | cons y t =>
      rw [ha, hb] at hd
      simp only [List.take, List.map, List.cons.injEq, and_true] at hd
      subst hd
      simp only [movePageOut]
      congr 1
      rw [Bool.eq_iff_iff]
      simp only [beq_iff_eq]
      omega

theorem take_append_cons {α : Type} (x : α) (xs ys : List α) : ((x :: xs) ++ ys).take 1 = [x] := rfl

theorem heads_stepped (k m : Int) (r r' a b : St) (hr : r' = mv k m r) :
    (r.done = [] ∧ r'.done = []) ∨ (∃ po, po ∈ r.done ∧ (stepped r a).done.take 1 = [po]
      ∧ (stepped r' b).done.take 1 = [movePageOut k m po]) := by
  have hd : r'.done = r.done.map (movePageOut k m) := by rw [hr, mv_done]
  cases h : r.done with
  | nil => left; rw [h] at hd; exact ⟨rfl, hd⟩
  | cons po t =>
    right
    rw [h] at hd
    refine ⟨po, List.mem_cons_self _ _, ?_, ?_⟩
    · simp only [stepped, h]; rfl
    · simp only [stepped, hd]; rfl

theorem read_stepped (k m : Int) (r r' a b : St) (hr : r' = mv k m r) (h : readPart b = mv k m (readPart a))
    (hp : a.page ≤ r.page) (hpb : b.page = a.page + m)
    (hn : ∀ p, p ∈ r.noBreak → a.page ≤ p ∨ p ∈ a.noBreak) (hn' : ∀ p, p ∈ r'.noBreak → b.page ≤ p ∨ p ∈ b.noBreak) :
    readPart (stepped r' b) = mv k m (readPart (stepped r a)) := by
  have hpr : r'.page = r.page + m := by rw [hr]; rfl
  have hc : core (stepped r' b) = mv k m (core (stepped r a)) := by
    show core r' = mv k m (core r)
    rw [hr, core_mv]
  have moved : (stepped r' b).done.take 1 = ((stepped r a).done.take 1).map (movePageOut k m) →
      readPart (stepped r' b) = mv k m (readPart (stepped r a)) := fun e =>
    read_of_parts k m _ _ hc (figure_of_heads k m _ _ hpr e) (Or.inl e)
  cases heads_stepped k m r r' a b hr with
  | inr g =>
    obtain ⟨po, _, e1, e2⟩ := g
    exact moved (by rw [e1, e2]; rfl)
  | inl g =>
    cases heads_of_read k m a b h with
    | inl e => exact moved (by rw [stepped_nil r a g.1, stepped_nil r' b g.2, take_take_one, take_take_one, e])
    | inr e =>
      have s := stepped_stays r a g.1 e.1 hp hn
      have s' := stepped_stays r' b g.2 e.2.1 (by omega) hn'
      refine read_of_parts k m _ _ hc ?_ (Or.inr ⟨s.1, s'.1⟩)
      rw [s.2, s'.2, figure_of_read k m a b h]
      congr 1
      rw [Bool.eq_iff_iff]
      simp only [beq_iff_eq]
      omega

theorem head_number (st : St) (h : closed st = true) (p : Int) (hp : st.page ≤ p) :
    gtOpt p ((st.done.take 1).head?.map (·.number)) = true := by
  simp only [closed] at h
  cases hd : st.done with
  | nil => rfl
  | cons po t =>
    rw [hd] at h
    simp only [List.take, List.all, Bool.and_true, decide_eq_true_eq] at h
    simp only [List.take, List.head?, Option.map, gtOpt, decide_eq_true_eq]
    omega

theorem runWith_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (n n' : Node) (d : Nat)
    (h : NodeMoved env k m n n') :
    (runWith g env more n' d).1 = ((runWith g env more n d).1).move k m
      ∧ NodeMoved env k m (runWith g env more n d).2 (runWith g env more n' d).2 := by
  obtain ⟨hm, h1, h2, h3, h4, h5, h6, h7, _⟩ := h
  have hread : readPart n'.state = mv k m (readPart n.state) := hm.1
  have hstart : Moved env k m (runStart n.state) n.left (runStart n'.state) n'.left :=
    ⟨by rw [readPart_runStart, readPart_runStart]; exact hm.1, hm.2.1, hm.2.2⟩
  have hrun := placePage_moved g wb env more k m _ _ _ _ d hstart
  have fw := placePage_forward g wb.forward env more (runStart n.state) n.left d
  have fw' := placePage_forward g wb.forward env more (runStart n'.state) n'.left d
  have even : m % 2 = 0 := hm.2.2.2.1
  refine ⟨hrun, ?_⟩
  generalize hR : placePage g env more (runStart n.state) n.left d = R at hrun fw
  rw [hrun] at fw'
  have hread' : readPart (stepped (mv k m R.state) n'.state) = mv k m (readPart (stepped R.state n.state)) :=
    read_stepped k m R.state _ n.state n'.state rfl hread fw.1 hm.2.2.1 fw.2.2.2 fw'.2.2.2
  have costs := accountClosedPageCosts_moved env m even R.finished R.lastFilled n.pending n.leftSpread R.empties R.bodies
  have added : ((R.bodies.map (movePair m)).filter fun b => gtOpt b.1 ((n'.state.done.take 1).head?.map (·.number))
        && (!R.finished || leOpt b.1 (R.lastFilled.map (· + m)))).length
      = (R.bodies.filter fun b => gtOpt b.1 ((n.state.done.take 1).head?.map (·.number))
        && (!R.finished || leOpt b.1 R.lastFilled)).length := by
    rw [filter_moved (movePair m) (fun b => gtOpt b.1 ((n.state.done.take 1).head?.map (·.number))
        && (!R.finished || leOpt b.1 R.lastFilled)), List.length_map]
    intro b hb
    have hl : leOpt (movePair m b).1 (R.lastFilled.map (· + m)) = leOpt b.1 R.lastFilled := leOpt_moved m b.1 _
    rw [hl]
    congr 1
    cases heads_of_read k m _ _ hread with
    | inl e =>
      rw [e]
      have : ((n.state.done.take 1).map (movePageOut k m)).head?.map (·.number)
          = ((n.state.done.take 1).head?.map (·.number)).map (· + m) := by
        cases n.state.done <;> rfl
      rw [this]
      exact gtOpt_moved m b.1 _
    | inr e =>
      have hb1 : n.state.page ≤ b.1 := fw.2.2.1 b hb
      have hb2 : n'.state.page ≤ (movePair m b).1 := by
        have := hm.2.2.1
        show _ ≤ b.1 + m
        omega
      rw [head_number _ e.2.2.1 _ hb1, head_number _ e.2.2.2 _ hb2]
  have hnode : ∀ x, (runWith g env more x d).2 =
      let R := placePage g env more (runStart x.state) x.left d
      let costs := accountClosedPageCosts env R.finished R.lastFilled x.pending x.leftSpread R.empties R.bodies
      { state := stepped R.state x.state
        left := R.left
        leftSpread := costs.1
        pages := x.pages + (R.bodies.filter fun b => gtOpt b.1 ((x.state.done.take 1).head?.map (·.number))
          && (!R.finished || leOpt b.1 R.lastFilled)).length
        cost := x.cost + R.figureCost + costs.2.1
        pending := costs.2.2
        dRev := d :: x.dRev
        shortfallsRev := (x.state.page, d) :: x.shortfallsRev
        greedy := x.greedy && d == 0 } := fun _ => rfl
  rw [hnode n, hnode n', hR, hrun]
  simp only [PageRun.move_eq, h1, h2, h3, h4, h5, h6, h7, added, costs]
  refine ⟨⟨hread', rfl, rfl, hm.2.2.2.1, ?_, hm.2.2.2.2.2⟩, rfl, rfl, rfl, rfl, rfl, ?_, rfl, ?_⟩
  · cases hm.2.2.2.2.1 with
    | inl h => exact Or.inl h
    | inr h =>
      right
      have f1 : n.state.page ≤ R.state.page := fw.1
      have f2 : n'.state.page ≤ (mv k m R.state).page := fw'.1
      exact ⟨Int.lt_of_lt_of_le h.1 f1, Int.lt_of_lt_of_le h.2 f2⟩
  · simp only [List.map, movePair_eq, hm.2.2.1]
  · cases heads_of_read k m _ _ hread' with
    | inl e => exact Or.inl e
    | inr e => exact Or.inr e.2.2

/-! ### Lists of states that go together -/

theorem AllRel.append {α β : Type} {R : α → β → Prop} {xs ys : List α} {xs' ys' : List β} (h : AllRel R xs xs')
    (h' : AllRel R ys ys') : AllRel R (xs ++ ys) (xs' ++ ys') := by
  induction xs generalizing xs' with
  | nil => cases xs' with
    | nil => exact h'
    | cons y t => cases h
  | cons x s ih => cases xs' with
    | nil => cases h
    | cons y t => exact ⟨h.1, ih h.2⟩

theorem AllRel.mono {α β : Type} {R S : α → β → Prop} (hi : ∀ a b, R a b → S a b) {xs : List α} {ys : List β}
    (h : AllRel R xs ys) : AllRel S xs ys := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => trivial
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t => exact ⟨hi _ _ h.1, ih h.2⟩

theorem OptRel.mono {α β : Type} {R S : α → β → Prop} (hi : ∀ a b, R a b → S a b) {x : Option α} {y : Option β}
    (h : OptRel R x y) : OptRel S x y := by
  cases x <;> cases y <;> first | exact hi _ _ h | exact h

theorem AllRel.map {α β γ δ : Type} {R : α → β → Prop} {S : γ → δ → Prop} (f : α → γ) (f' : β → δ)
    (hf : ∀ a b, R a b → S (f a) (f' b)) {xs : List α} {ys : List β} (h : AllRel R xs ys) :
    AllRel S (xs.map f) (ys.map f') := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => trivial
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t => exact ⟨hf _ _ h.1, ih h.2⟩

theorem AllRel.join {α β : Type} {R : α → β → Prop} {xs : List (List α)} {ys : List (List β)} (h : AllRel (AllRel R) xs ys) :
    AllRel R xs.join ys.join := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => trivial
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t => exact h.1.append (ih h.2)

theorem AllRel.filter {α β : Type} {R : α → β → Prop} (p : α → Bool) (q : β → Bool) (hp : ∀ a b, R a b → q b = p a)
    {xs : List α} {ys : List β} (h : AllRel R xs ys) : AllRel R (xs.filter p) (ys.filter q) := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => trivial
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t =>
      simp only [List.filter, hp _ _ h.1]
      cases p x with
      | true => exact ⟨h.1, ih h.2⟩
      | false => exact ih h.2

theorem AllRel.take {α β : Type} {R : α → β → Prop} (i : Nat) {xs : List α} {ys : List β} (h : AllRel R xs ys) :
    AllRel R (xs.take i) (ys.take i) := by
  induction xs generalizing ys i with
  | nil => cases ys with
    | nil => cases i <;> trivial
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t => cases i with
      | zero => trivial
      | succ i => exact ⟨h.1, ih i h.2⟩

theorem AllRel.length {α β : Type} {R : α → β → Prop} {xs : List α} {ys : List β} (h : AllRel R xs ys) :
    ys.length = xs.length := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => rfl
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t => simp only [List.length, ih h.2]

theorem AllRel.any {α β : Type} {R : α → β → Prop} (p : α → Bool) (q : β → Bool) (hp : ∀ a b, R a b → q b = p a)
    {xs : List α} {ys : List β} (h : AllRel R xs ys) : ys.any q = xs.any p := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => rfl
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t => simp only [List.any, hp _ _ h.1, ih h.2]

theorem AllRel.find {α β : Type} {R : α → β → Prop} (p : α → Bool) (q : β → Bool) (hp : ∀ a b, R a b → q b = p a)
    {xs : List α} {ys : List β} (h : AllRel R xs ys) : OptRel R (xs.find? p) (ys.find? q) := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => trivial
    | cons y t => cases h
  | cons x s ih => cases ys with
    | nil => cases h
    | cons y t =>
      simp only [List.find?, hp _ _ h.1]
      cases p x with
      | true => exact h.1
      | false => exact ih h.2

theorem AllRel.filterMap {α β γ : Type} {R : β → γ → Prop} (f : α → Option β) (f' : α → Option γ) (xs : List α)
    (h : ∀ x, OptRel R (f x) (f' x)) : AllRel R (xs.filterMap f) (xs.filterMap f') := by
  induction xs with
  | nil => trivial
  | cons x s ih =>
    have hx := h x
    simp only [List.filterMap]
    cases e : f x with
    | none => cases e' : f' x with
      | none => exact ih
      | some y => rw [e, e'] at hx; cases hx
    | some z => cases e' : f' x with
      | none => rw [e, e'] at hx; cases hx
      | some y => rw [e, e'] at hx; exact ⟨hx, ih⟩

/-! ### A relation that the search keeps -/

/-- A relation within `NodeMoved` that a page placed with any d keeps, and that the choice of the greedy state does not change. -/
structure Kept (g : Placer) (env : Env) (more : Bool) (k m : Int) (R : Node → Node → Prop) : Prop where
  moved : ∀ n n', R n n' → NodeMoved env k m n n'
  greedy : ∀ n n' b, R n n' → R { n with greedy := b } { n' with greedy := b }
  run : ∀ n n' d, R n n' → R (runWith g env more n d).2 (runWith g env more n' d).2

theorem moveIds_inj (k : Int) (a b : Flow) (h : moveIds k a = moveIds k b) : a = b := by
  have := congrArg (moveIds (-k)) h
  rwa [root_adr0893_i2_moveIds_back, root_adr0893_i2_moveIds_back] at this

theorem contains_moved {α : Type} [DecidableEq α] (f : α → α) (inj : ∀ a b, f a = f b → a = b) (x : α) (xs : List α) :
    (xs.map f).contains (f x) = xs.contains x := by
  induction xs with
  | nil => rfl
  | cons y ys ih =>
    have e : (f x == f y) = (x == y) := by
      rw [Bool.eq_iff_iff]; simp only [beq_iff_eq]; exact ⟨inj _ _, congrArg f⟩
    simp only [List.contains, List.map, List.elem] at *
    rw [e, ih]

theorem all_contains_moved {α : Type} [DecidableEq α] (f : α → α) (inj : ∀ a b, f a = f b → a = b) (xs ys : List α) :
    (ys.map f).all (xs.map f).contains = ys.all xs.contains := by
  induction ys with
  | nil => rfl
  | cons y ys ih => simp only [List.map, List.all, ih, contains_moved f inj]

theorem losesRule_moved (k : Int) (atFull drawn : List Flow) (leftRuled : List Int) :
    losesRule (atFull.map (moveIds k)) (drawn.map (moveIds k)) (leftRuled.map (· + k)) = losesRule atFull drawn leftRuled := by
  simp only [losesRule]
  induction atFull with
  | nil => rfl
  | cons r rs ih =>
    have e : (moveIds k r).ids.all (leftRuled.map (· + k)).contains = r.ids.all leftRuled.contains :=
      all_contains_moved (· + k) (fun a b h => by simp only at h; omega) leftRuled r.ids
    simp only [List.map, List.any, ih, contains_moved _ (moveIds_inj k), e]

theorem expand_rel (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (R : Node → Node → Prop)
    (kept : Kept g env more k m R) (n n' : Node) (h : R n n') :
    AllRel R (expand g env more n).1 (expand g env more n').1 ∧ AllRel R (expand g env more n).2 (expand g env more n').2 := by
  have hn := kept.moved _ _ h
  have pages : n'.pages = n.pages := hn.2.2.1
  have r1 := fun d => (runWith_moved g wb env more k m n n' d hn).1
  have r2 := fun d => kept.run n n' d h
  have p2 := fun d => (kept.moved _ _ (r2 d)).2.2.1
  let P : Bool × Node → Bool × Node → Prop := fun a b => b.1 = a.1 ∧ R a.2 b.2
  have cands : AllRel P
      (((runWith g env more n 0).1.finished, (runWith g env more n 0).2) ::
        (shortfallsToTry env.shortfall n (runWith g env more n 0).1.finished (runWith g env more n 0).2).filterMap fun d =>
          if (runWith g env more n d).1.holds && (runWith g env more n d).2.pages > n.pages
              && (runWith g env more n d).1.unmets.all (runWith g env more n 0).1.unmets.contains
              && !losesRule (runWith g env more n 0).1.drawn (runWith g env more n d).1.drawn (runWith g env more n d).1.leftRuled
          then some ((runWith g env more n d).1.finished, (runWith g env more n d).2) else none)
      (((runWith g env more n' 0).1.finished, (runWith g env more n' 0).2) ::
        (shortfallsToTry env.shortfall n' (runWith g env more n' 0).1.finished (runWith g env more n' 0).2).filterMap fun d =>
          if (runWith g env more n' d).1.holds && (runWith g env more n' d).2.pages > n'.pages
              && (runWith g env more n' d).1.unmets.all (runWith g env more n' 0).1.unmets.contains
              && !losesRule (runWith g env more n' 0).1.drawn (runWith g env more n' d).1.drawn (runWith g env more n' d).1.leftRuled
          then some ((runWith g env more n' d).1.finished, (runWith g env more n' d).2) else none) := by
    refine ⟨⟨by rw [r1]; rfl, r2 0⟩, ?_⟩
    have tries : shortfallsToTry env.shortfall n' (runWith g env more n' 0).1.finished (runWith g env more n' 0).2
        = shortfallsToTry env.shortfall n (runWith g env more n 0).1.finished (runWith g env more n 0).2 := by
      simp only [shortfallsToTry, pages, p2, r1]; rfl
    rw [tries]
    apply AllRel.filterMap
    intro d
    have cond : ((runWith g env more n' d).1.holds && (runWith g env more n' d).2.pages > n'.pages
              && (runWith g env more n' d).1.unmets.all (runWith g env more n' 0).1.unmets.contains
              && !losesRule (runWith g env more n' 0).1.drawn (runWith g env more n' d).1.drawn (runWith g env more n' d).1.leftRuled)
        = ((runWith g env more n d).1.holds && (runWith g env more n d).2.pages > n.pages
              && (runWith g env more n d).1.unmets.all (runWith g env more n 0).1.unmets.contains
              && !losesRule (runWith g env more n 0).1.drawn (runWith g env more n d).1.drawn (runWith g env more n d).1.leftRuled) := by
      rw [p2, pages, r1, r1]
      simp only [PageRun.move_eq, all_contains_moved _ (moveIds_inj k), losesRule_moved]
    rw [cond]
    split
    · exact ⟨by rw [r1]; rfl, r2 d⟩
    · trivial
  constructor
  · exact (cands.filter (·.1) (·.1) (fun a b h => h.1)).map (·.2) (·.2) (fun a b h => h.2)
  · exact (cands.filter (!·.1) (!·.1) (fun a b h => congrArg not h.1)).map (·.2) (·.2) (fun a b h => h.2)

def EntryRel (R : Node → Node → Prop) (a b : Entry) : Prop := b.1 = a.1 ∧ R a.2 b.2

section
variable {g : Placer} {env : Env} {more : Bool} {k m : Int} {R : Node → Node → Prop} (kept : Kept g env more k m R)

theorem rank_rel {n n' : Node} (h : R n n') : dpRank n' = dpRank n := dpRank_moved env k m n n' (kept.moved _ _ h)

theorem key_rel (spreads : Bool) {a a' b b' : Node} (ha : R a a') (hb : R b b') :
    (dpKey spreads a' == dpKey spreads b') = (dpKey spreads a == dpKey spreads b) := by
  rw [Bool.eq_iff_iff]
  simp only [beq_iff_eq]
  exact dpKey_moved env spreads k m a a' b b' (kept.moved _ _ ha) (kept.moved _ _ hb)

theorem greedy_rel {n n' : Node} (h : R n n') : n'.greedy = n.greedy := (kept.moved _ _ h).2.2.2.2.2.2.2.1

theorem mergeEntry_rel (spreads : Bool) (idx : Nat) {n n' : Node} (h : R n n') {xs ys : List Entry}
    (hx : AllRel (EntryRel R) xs ys) : AllRel (EntryRel R) (mergeEntry spreads idx n xs) (mergeEntry spreads idx n' ys) := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => exact ⟨⟨rfl, h⟩, trivial⟩
    | cons y t => cases hx
  | cons x s ih => cases ys with
    | nil => cases hx
    | cons y t =>
      obtain ⟨i, old⟩ := x
      obtain ⟨j, old'⟩ := y
      obtain ⟨⟨h1, h2⟩, h3⟩ := hx
      simp only at h1 h2
      subst h1
      simp only [mergeEntry, key_rel kept spreads h2 h]
      split
      · refine ⟨⟨rfl, ?_⟩, h3⟩
        simp only [rank_rel kept h, rank_rel kept h2, greedy_rel kept h, greedy_rel kept h2]
        split
        · exact kept.greedy _ _ _ h
        · exact kept.greedy _ _ _ h2
      · exact ⟨⟨rfl, h2⟩, ih h3⟩

theorem mergeAll_rel (spreads : Bool) (idx : Nat) {ns ns' : List Node} (h : AllRel R ns ns') {xs ys : List Entry}
    (hx : AllRel (EntryRel R) xs ys) : AllRel (EntryRel R) (mergeAll spreads idx ns xs) (mergeAll spreads idx ns' ys) := by
  induction ns generalizing ns' idx xs ys with
  | nil => cases ns' with
    | nil => exact hx
    | cons y t => cases h
  | cons x s ih => cases ns' with
    | nil => cases h
    | cons y t => exact ih (idx + 1) h.2 (mergeEntry_rel kept spreads idx h.1 hx)

theorem insertEntry_rel {e e' : Entry} (h : EntryRel R e e') {xs ys : List Entry} (hx : AllRel (EntryRel R) xs ys) :
    AllRel (EntryRel R) (insertEntry e xs) (insertEntry e' ys) := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => exact ⟨h, trivial⟩
    | cons y t => cases hx
  | cons x s ih => cases ys with
    | nil => cases hx
    | cons y t =>
      have : entryBefore e' y = entryBefore e x := by
        simp only [entryBefore, rank_rel kept h.2, rank_rel kept hx.1.2, h.1, hx.1.1]
      simp only [insertEntry, this]
      split
      · exact ⟨h, hx⟩
      · exact ⟨hx.1, ih hx.2⟩

theorem sort_rel {xs ys : List Entry} (hx : AllRel (EntryRel R) xs ys) :
    AllRel (EntryRel R) (xs.foldr insertEntry []) (ys.foldr insertEntry []) := by
  induction xs generalizing ys with
  | nil => cases ys with
    | nil => trivial
    | cons y t => cases hx
  | cons x s ih => cases ys with
    | nil => cases hx
    | cons y t => exact insertEntry_rel kept hx.1 (ih hx.2)

theorem pruneLayer_rel (spreads : Bool) (maxStates : Nat) {ns ns' : List Node} (h : AllRel R ns ns') :
    AllRel R (pruneLayer spreads maxStates ns) (pruneLayer spreads maxStates ns') := by
  have sorted : AllRel R (((mergeAll spreads 0 ns []).foldr insertEntry []).map (·.2))
      (((mergeAll spreads 0 ns' []).foldr insertEntry []).map (·.2)) :=
    (sort_rel kept (mergeAll_rel kept spreads 0 h (xs := []) (ys := []) trivial)).map (·.2) (·.2) fun _ _ h => h.2
  simp only [pruneLayer]
  generalize ((mergeAll spreads 0 ns []).foldr insertEntry []).map (·.2) = xs at sorted
  generalize ((mergeAll spreads 0 ns' []).foldr insertEntry []).map (·.2) = ys at sorted
  have hg : ∀ a b, R a b → b.greedy = a.greedy := fun _ _ h => greedy_rel kept h
  rw [sorted.length, (sorted.take maxStates).any (·.greedy) (·.greedy) hg]
  split
  · exact sorted
  · split
    · exact sorted.take _
    · have f := sorted.find (·.greedy) (·.greedy) hg
      cases e : xs.find? (·.greedy) with
      | none => cases e' : ys.find? (·.greedy) with
        | none => exact sorted.take _
        | some y => rw [e, e'] at f; cases f
      | some x => cases e' : ys.find? (·.greedy) with
        | none => rw [e, e'] at f; cases f
        | some y => rw [e, e'] at f; exact (sorted.take _).append ⟨f, trivial⟩

theorem pickWinner_rel {ns ns' : List Node} (h : AllRel R ns ns') : OptRel R (pickWinner ns) (pickWinner ns') := by
  cases ns with
  | nil => cases ns' with
    | nil => trivial
    | cons y t => cases h
  | cons x s => cases ns' with
    | nil => cases h
    | cons y t =>
      obtain ⟨h1, h2⟩ := h
      show R _ _
      induction s generalizing t x y with
      | nil => cases t with
        | nil => exact h1
        | cons z u => cases h2
      | cons w s ih => cases t with
        | nil => cases h2
        | cons z u =>
          simp only [List.foldl]
          refine ih _ _ _ ?_ h2.2
          rw [rank_rel kept h1, rank_rel kept h2.1]
          split
          · exact h2.1
          · exact h1

theorem leastRank_rel {ns ns' : List Node} (h : AllRel R ns ns') (best : Option Rank) : leastRank best ns' = leastRank best ns := by
  simp only [leastRank]
  induction ns generalizing ns' best with
  | nil => cases ns' with
    | nil => rfl
    | cons y t => cases h
  | cons x s ih => cases ns' with
    | nil => cases h
    | cons y t =>
      simp only [List.foldl, rank_rel kept h.1]
      exact ih h.2 _

theorem solveLayers_rel (wb : WellBehaved g) (fuel : Nat) {fin fin' active active' : List Node} (best : Option Rank)
    (hf : AllRel R fin fin') (ha : AllRel R active active') :
    OptRel R (solveLayers g env more fuel fin best active) (solveLayers g env more fuel fin' best active') := by
  induction fuel generalizing fin fin' active active' best with
  | zero => cases active with
    | nil => cases active' with
      | nil => exact pickWinner_rel kept hf
      | cons y t => cases ha
    | cons x s => cases active' with
      | nil => cases ha
      | cons y t => trivial
  | succ fuel ih => cases active with
    | nil => cases active' with
      | nil => exact pickWinner_rel kept hf
      | cons y t => cases ha
    | cons x s => cases active' with
      | nil => cases ha
      | cons y t =>
        simp only [solveLayers]
        have ex : AllRel (fun a b => AllRel R a.1 b.1 ∧ AllRel R a.2 b.2) ((x :: s).map (expand g env more))
            ((y :: t).map (expand g env more)) :=
          ha.map _ _ fun a b h => expand_rel g wb env more k m R kept a b h
        have e1 := (ex.map (S := AllRel R) (·.1) (·.1) fun _ _ h => h.1).join
        have e2 := (ex.map (S := AllRel R) (·.2) (·.2) fun _ _ h => h.2).join
        rw [leastRank_rel kept e1]
        have rb : ∀ a b, R a b → mayRankBefore (leastRank best (((x :: s).map (expand g env more)).map (·.1)).join) b
            = mayRankBefore (leastRank best (((x :: s).map (expand g env more)).map (·.1)).join) a := by
          intro a b h
          simp only [mayRankBefore, rank_rel kept h]
        exact ih _ (hf.append e1) (pruneLayer_rel kept _ _ (e2.filter _ _ rb))

end

theorem kept_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) :
    Kept g env more k m (NodeMoved env k m) :=
  ⟨fun _ _ h => h, fun _ _ _ h => ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, h.2.2.2.2.2.1, h.2.2.2.2.2.2.1, rfl, h.2.2.2.2.2.2.2.2⟩,
    fun n n' d h => (runWith_moved g wb env more k m n n' d h).2⟩

theorem expand_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (n n' : Node)
    (h : NodeMoved env k m n n') :
    AllRel (NodeMoved env k m) (expand g env more n).1 (expand g env more n').1
      ∧ AllRel (NodeMoved env k m) (expand g env more n).2 (expand g env more n').2 :=
  expand_rel g wb env more k m _ (kept_moved g wb env more k m) n n' h

/-- A page placed that does nothing: `pruneLayer` and `pickWinner` place no page, so any placer serves for them. -/
def idle : Placer := fun _ _ _ _ =>
  { finished := true, state := ⟨0, [], [], [], [], [], [], none, none, [], [], [], [], [], []⟩, left := [], unmets := [], drawn := [],
    leftRuled := [], figureCost := 0, lastFilled := none, empties := [], bodies := [], holds := true }

theorem idle_wellBehaved : WellBehaved idle :=
  ⟨fun _ _ _ _ => ⟨Int.le_refl _, fun _ h => absurd h (List.not_mem_nil _), fun _ h => absurd h (List.not_mem_nil _),
    fun _ h => absurd h (List.not_mem_nil _), fun _ h => (by cases h),
    fun _ h => (by cases h)⟩, fun _ _ _ _ _ => rfl⟩

theorem pruneLayer_moved (env : Env) (spreads : Bool) (k m : Int) (maxStates : Nat) (ns ns' : List Node)
    (h : AllRel (NodeMoved env k m) ns ns') :
    AllRel (NodeMoved env k m) (pruneLayer spreads maxStates ns) (pruneLayer spreads maxStates ns') :=
  pruneLayer_rel (kept_moved idle idle_wellBehaved env true k m) spreads maxStates h

theorem pickWinner_moved (env : Env) (k m : Int) (ns ns' : List Node) (h : AllRel (NodeMoved env k m) ns ns') :
    OptRel (NodeMoved env k m) (pickWinner ns) (pickWinner ns') :=
  pickWinner_rel (kept_moved idle idle_wellBehaved env true k m) h

theorem solveLayers_moved (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (fuel : Nat)
    (fin fin' active active' : List Node) (best : Option Rank) (hf : AllRel (NodeMoved env k m) fin fin')
    (ha : AllRel (NodeMoved env k m) active active') :
    OptRel (NodeMoved env k m) (solveLayers g env more fuel fin best active)
      (solveLayers g env more fuel fin' best active') :=
  solveLayers_rel (kept_moved g wb env more k m) wb fuel best hf ha

theorem initNode_moved (env : Env) (k m : Int) (st st' : St) (flows flows' : List Flow) (h : Moved env k m st flows st' flows') :
    NodeMoved env k m (initNode st flows) (initNode st' flows') := by
  refine ⟨h, rfl, rfl, rfl, rfl, rfl, rfl, rfl, ?_⟩
  cases heads_of_read k m _ _ h.1 with
  | inl e => exact Or.inl e
  | inr e => exact Or.inr e.2.2

/-- The search of an interval from a state and flows moved gives the result moved. -/
theorem solveGridInterval_moved (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (more : Bool) (k m : Int)
    (st st' : St) (flows flows' : List Flow) (h : Moved env k m st flows st' flows') :
    OptRel (NodeMoved env k m) (solveGridInterval g env fuel more st flows)
      (solveGridInterval g env fuel more st' flows') :=
  solveLayers_moved g wb env more k m fuel [] [] _ _ none trivial ⟨initNode_moved env k m st st' flows flows' h, trivial⟩

/-! ## Results taken over -/

/-- `closedIn` of `moveSolved`, for an interval that starts on page `p`: the column closed last was closed in it. -/
def closedIn (p : Int) (st : St) : Bool := (st.done.take 1).any fun po => po.number >= p

/-- `NodeMoved`, and of the two states that the searches started from: both still have the column closed last
before the search, or both closed one in it. -/
def Tracked (env : Env) (k m : Int) (a a' : St) (n n' : Node) : Prop :=
  NodeMoved env k m n n' ∧ a.page ≤ n.state.page
    ∧ ((n.state.done.take 1 = a.done.take 1 ∧ n'.state.done.take 1 = a'.done.take 1)
      ∨ ∃ po, n.state.done.take 1 = [po] ∧ n'.state.done.take 1 = [movePageOut k m po] ∧ a.page ≤ po.number)

theorem kept_tracked (g : Placer) (wb : WellBehaved g) (env : Env) (more : Bool) (k m : Int) (a a' : St) :
    Kept g env more k m (Tracked env k m a a') := by
  refine ⟨fun _ _ h => h.1, fun n n' b h => ⟨(kept_moved g wb env more k m).greedy n n' b h.1, h.2⟩, ?_⟩
  intro n n' d ⟨h1, h2, h3⟩
  have hr := runWith_moved g wb env more k m n n' d h1
  have fw := placePage_forward g wb.forward env more (runStart n.state) n.left d
  have hstate : (placePage g env more (runStart n'.state) n'.left d).state
      = mv k m (placePage g env more (runStart n.state) n.left d).state := congrArg PageRun.state hr.1
  refine ⟨hr.2, Int.le_trans h2 fw.1, ?_⟩
  cases heads_stepped k m _ _ n.state n'.state hstate with
  | inl e =>
    have e1 : (runWith g env more n d).2.state.done.take 1 = n.state.done.take 1 :=
      (congrArg (List.take 1) (stepped_nil _ n.state e.1)).trans (take_take_one _)
    have e2 : (runWith g env more n' d).2.state.done.take 1 = n'.state.done.take 1 :=
      (congrArg (List.take 1) (stepped_nil _ n'.state e.2)).trans (take_take_one _)
    rw [e1, e2]
    exact h3
  | inr e =>
    obtain ⟨po, hpo, e1, e2⟩ := e
    exact Or.inr ⟨po, e1, e2, Int.le_trans h2 (fw.2.1 po hpo)⟩

theorem solveGridInterval_tracked (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (more : Bool) (k m : Int)
    (st st' : St) (flows flows' : List Flow) (h : Moved env k m st flows st' flows') :
    OptRel (Tracked env k m st st') (solveGridInterval g env fuel more st flows)
      (solveGridInterval g env fuel more st' flows') :=
  solveLayers_rel (kept_tracked g wb env more k m st st') wb fuel none (fin := []) (fin' := []) trivial
    ⟨⟨initNode_moved env k m st st' flows flows' h, Int.le_refl _, Or.inl ⟨rfl, rfl⟩⟩, trivial⟩

/-- Two results of one interval that starts on page `p`: the same d, all that a page placed reads the same, and a
column closed in the interval in both or in neither. -/
def Tied (p : Int) (a b : GridSolved) : Prop :=
  a.ds = b.ds ∧ readPart a.st = readPart b.st ∧ closedIn p a.st = closedIn p b.st

theorem closedIn_moved (k m p : Int) (a b : St) (h : b.done.take 1 = (a.done.take 1).map (movePageOut k m)) :
    closedIn (p + m) b = closedIn p a := by
  simp only [closedIn, h]
  cases a.done with
  | nil => rfl
  | cons po t =>
    simp only [List.take, List.map, List.any, movePageOut, Bool.or_false, decide_eq_decide]
    omega

theorem closedIn_take (p : Int) (a b : St) (h : b.done.take 1 = a.done.take 1) : closedIn p b = closedIn p a := by
  simp only [closedIn, h]

theorem not_closed_of_closedIn (st : St) (h : closedIn st.page st = true) : closed st = false := by
  simp only [closedIn, closed] at *
  cases hd : st.done with
  | nil => rw [hd] at h; cases h
  | cons po t =>
    rw [hd] at h
    simp only [List.take, List.any, Bool.or_false, decide_eq_true_eq] at h
    simp only [List.take, List.all, Bool.and_true, decide_eq_false_iff_not]
    omega

theorem readPart_of_take (a b : St) (hc : core a = core b) (ht : a.done.take 1 = b.done.take 1) : readPart a = readPart b := by
  have hp := core_page hc
  have hw : whole a = whole b := by simp only [whole, ht, hp, core_noBreak hc]
  have hf : afterPageFigure a = afterPageFigure b :=
    figure_of_heads 0 0 b a (by rw [hp, Int.add_zero]) (by rw [ht, movePageOut_zero]; simp)
  rw [readPart_eq, readPart_eq, hc, ht, hw, hf, hp]

theorem holdsNoId_noBreak (st : St) (h : holdsNoId st = true) : st.noBreak = [] := by
  simp only [holdsNoId, Bool.and_eq_true, isEmpty_iff] at h
  exact h.1.2

theorem moveSolved_in (m : Int) (guess st : St) (x : GridSolved) (h : closedIn guess.page x.st = true) :
    (moveSolved m guess st x).st = movePages m x.st := by
  simp only [closedIn] at h
  simp only [moveSolved, h, if_true]

theorem moveSolved_out (m : Int) (guess st : St) (x : GridSolved) (h : closedIn guess.page x.st = false) :
    (moveSolved m guess st x).st = { movePages m x.st with done := st.done.take 1 } := by
  simp only [closedIn] at h
  simp only [moveSolved, h]; rfl

/-- The result of an interval solved from `guess`, or one tied to it, taken for the flows `k` ids on and a
state `m` pages on, is that of solving them. -/
theorem moveSolved_tied (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (guess st : St) (flows : List Flow)
    (more : Bool) (k m : Int) (x r : GridSolved) (pages : movedBy guess st = some m)
    (ids : k = 0 ∨ (env.hardEmpty = true ∧ holdsNoId guess = true ∧ holdsNoId x.st = true))
    (solved : solveWith g env fuel guess ⟨flows, more⟩ = some r) (tied : Tied guess.page x r) :
    ∃ r', solveWith g env fuel st ⟨flows.map (moveIds k), more⟩ = some r' ∧ Tied st.page (moveSolved m guess st x) r'
      ∧ (SolvedSame x r → SolvedSame (moveSolved m guess st x) r') := by
  have hm : Moved env k m guess flows st (flows.map (moveIds k)) := by
    refine moved_of_holdsNoId env guess st flows k m pages ?_
    cases ids with
    | inl h => exact Or.inl h
    | inr h => exact Or.inr ⟨h.1, h.2.1⟩
  have track := solveGridInterval_tracked g wb env fuel more k m guess st flows _ hm
  have hpage : st.page = guess.page + m := hm.2.2.1
  simp only [solveWith] at solved ⊢
  cases hw : solveGridInterval g env fuel more guess flows with
  | none => rw [hw] at solved; cases solved
  | some w =>
    cases hw' : solveGridInterval g env fuel more st (flows.map (moveIds k)) with
    | none => rw [hw, hw'] at track; cases track
    | some w' =>
      rw [hw] at solved
      rw [hw, hw'] at track
      cases solved
      obtain ⟨hn, _, heads⟩ := track
      obtain ⟨tds, tread, tin⟩ := tied
      simp only at tds tread tin
      refine ⟨⟨w'.state, w'.shortfallsRev⟩, rfl, ?_⟩
      have ds : (moveSolved m guess st x).ds = w'.shortfallsRev := by
        show x.ds.map (movePair m) = _
        rw [tds, hn.2.2.2.2.2.2.1]
      have hread : readPart w'.state = mv k m (readPart w.state) := hn.1.1
      -- the state taken is read with its ids as they are
      have hk : mv k m (readPart x.st) = readPart (movePages m x.st) := by
        rw [← mv_zero m x.st, readPart_mv, mv_zero]
        cases ids with
        | inl h => rw [h, mv_zero]
        | inr h => simp only [mv, read_noId k x.st h.2.2]
      have hread' : readPart (movePages m x.st) = readPart w'.state := by rw [hread, ← tread, hk]
      have hnb : SolvedSame x ⟨w.state, w.shortfallsRev⟩ → x.st.noBreak = [] ∨ (k = 0 ∧ x.st.done.take 1 = w.state.done.take 1) := by
        intro h
        cases ids with
        | inr h => exact Or.inl (holdsNoId_noBreak _ h.2.2)
        | inl h0 =>
          cases ((sameState_iff _ _).1 h.2).2 with
          | inl h => exact Or.inl h.1
          | inr h => exact Or.inr ⟨h0, h⟩
      cases hc : closedIn guess.page x.st with
      | true =>
        have e := moveSolved_in m guess st x hc
        have hcw : closedIn guess.page w.state = true := tin.symm.trans hc
        have hd : w'.state.done.take 1 = (w.state.done.take 1).map (movePageOut k m) := by
          cases heads with
          | inr h => obtain ⟨po, e1, e2, _⟩ := h; rw [e1, e2]; rfl
          | inl h =>
            have hcg : closedIn guess.page guess = true := by rw [← closedIn_take _ _ _ h.1]; exact hcw
            have := whole_of_not_closed guess (not_closed_of_closedIn guess hcg)
            rw [h.1, h.2]
            exact (whole_of_read k m guess st hm.1 this).2
        have hdx : (movePages m x.st).done.take 1 = (x.st.done.take 1).map (movePageOut 0 m) := by
          rw [← mv_zero, mv_done, take_one_map]
        constructor
        · refine ⟨ds, by rw [e]; exact hread', ?_⟩
          simp only [e]
          rw [hpage, closedIn_moved k m guess.page _ _ hd, closedIn_moved 0 m guess.page _ _ hdx, tin]
        · intro same
          refine ⟨ds, ?_⟩
          rw [e]
          apply sameState_of_read _ _ hread'
          cases hnb same with
          | inl h => left; show x.st.noBreak.map _ = []; rw [h]; rfl
          | inr h => right; rw [hdx, hd, h.1, h.2]
      | false =>
        have e := moveSolved_out m guess st x hc
        have hcw : closedIn guess.page w.state = false := tin.symm.trans hc
        have hd : w'.state.done.take 1 = st.done.take 1 := by
          cases heads with
          | inl h => exact h.2
          | inr h =>
            obtain ⟨po, e1, _, hle⟩ := h
            simp only [closedIn, e1, List.any, Bool.or_false, decide_eq_false_iff_not] at hcw
            exact absurd hle hcw
        have ht : (moveSolved m guess st x).st.done.take 1 = w'.state.done.take 1 := by
          rw [e, hd]; exact take_take_one _
        have hc' : core (moveSolved m guess st x).st = core w'.state := by
          rw [e, ← core_readPart w'.state, ← hread', core_readPart]; rfl
        have hr := readPart_of_take _ _ hc' ht
        exact ⟨⟨ds, hr, closedIn_take _ _ _ ht⟩, fun _ => ⟨ds, sameState_of_read _ _ hr (Or.inr ht)⟩⟩

theorem solvedSame_refl (r : GridSolved) : SolvedSame r r := ⟨rfl, sameState_refl _⟩

theorem tied_refl (p : Int) (r : GridSolved) : Tied p r r := ⟨rfl, rfl, rfl⟩

theorem flows_moveIds_zero (fs : List Flow) : fs.map (moveIds 0) = fs := map_id_of _ moveIds_zero fs

/-- root ADR 0892 I5: a result moved is that of solving from the state moved. -/
theorem root_adr0892_i5_moveSolved (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (guess st : St)
    (input : Interval) (m : Int) (r : GridSolved) (pages : movedBy guess st = some m)
    (solved : solveWith g env fuel guess input = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame (moveSolved m guess st r) r' := by
  obtain ⟨r', h1, _, h2⟩ := moveSolved_tied g wb env fuel guess st input.flows input.more 0 m r r pages (Or.inl rfl) solved
    (tied_refl _ r)
  rw [flows_moveIds_zero] at h1
  exact ⟨r', h1, h2 (solvedSame_refl r)⟩

theorem solvedBefore_eq_some (env : Env) (st : St) (input : Interval) (old : GridInterval) (r : GridSolved)
    (taken : solvedBefore env st input old = some r) :
    ∃ m, input.more = old.input.more
      ∧ (firstId input.flows - firstId old.input.flows = 0
        ∨ (env.hardEmpty = true ∧ holdsNoId old.start = true ∧ holdsNoId old.solved.st = true))
      ∧ movedBy old.start st = some m
      ∧ input.flows = old.input.flows.map (moveIds (firstId input.flows - firstId old.input.flows))
      ∧ r = moveSolved m old.start st old.solved := by
  simp only [solvedBefore] at taken
  split at taken
  · rename_i h
    simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at h
    split at taken
    · rename_i m hm
      split at taken
      · rename_i hf
        cases taken
        refine ⟨m, h.1, ?_, hm, (root_adr0893_i2_sameFlows_iff _ _ _).1 hf, rfl⟩
        cases h.2 with
        | inl h => exact Or.inl h
        | inr h => exact Or.inr ⟨h.1.1, h.1.2, h.2⟩
      · cases taken
    · cases taken
  · cases taken

/-- root ADR 0893 I2 -/
theorem root_adr0893_i2_solvedBefore_flows (env : Env) (st : St) (input : Interval) (old : GridInterval)
    (r : GridSolved) (taken : solvedBefore env st input old = some r) :
    ∃ k m, old.input.flows.map (moveIds k) = input.flows ∧ input.more = old.input.more
      ∧ movedBy old.start st = some m := by
  obtain ⟨m, h1, _, h3, h4, _⟩ := solvedBefore_eq_some env st input old r taken
  exact ⟨_, m, h4.symm, h1, h3⟩

/-- root ADR 0893 I3 -/
theorem root_adr0893_i3_solvedBefore_ids (env : Env) (st : St) (input : Interval) (old : GridInterval)
    (r : GridSolved) (taken : solvedBefore env st input old = some r)
    (ids : firstId input.flows ≠ firstId old.input.flows) :
    env.hardEmpty = true ∧ holdsNoId old.start = true ∧ holdsNoId old.solved.st = true := by
  obtain ⟨_, _, h, _⟩ := solvedBefore_eq_some env st input old r taken
  cases h with
  | inl h => exact absurd (by omega) ids
  | inr h => exact h

/-- root ADR 0893 I4 -/
theorem root_adr0893_i4_solvedBefore_pages (env : Env) (st : St) (input : Interval) (old : GridInterval)
    (r : GridSolved) (taken : solvedBefore env st input old = some r) :
    (st.page - old.start.page) % 2 = 0 ∧ (st.page = old.start.page ∨ (1 < old.start.page ∧ 1 < st.page)) := by
  obtain ⟨m, _, _, h, _⟩ := solvedBefore_eq_some env st input old r taken
  obtain ⟨h1, h2, h3, _⟩ := (movedBy_eq_some _ _ _).1 h
  subst h1
  exact ⟨h2, h3.imp (fun h => by omega) id⟩

/-! ## Statements of the design that are false

No proof uses these. Each waits for a decision on the statement: see design.md.
-/

/-- False: `not_solveWith_sameState`. -/
theorem root_adr0892_i1_solveWith_sameState (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (a b : St)
    (input : Interval) (h : sameState a b = true) :
    OptRel SolvedSame (solveWith g env fuel a input) (solveWith g env fuel b input) := by
  sorry

/-- False: `not_solvedBefore`. -/
theorem root_adr0893_i1_solvedBefore (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St)
    (input : Interval) (old : GridInterval) (r : GridSolved) (valid : Valid g env fuel old)
    (taken : solvedBefore env st input old = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  sorry

/-- False: `not_solveFrom_sound`. -/
theorem solveFrom_sound (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat) (st : St) (input : Interval)
    (old : Option GridInterval) (r : GridSolved) (valid : ∀ i, old = some i → Valid g env fuel i)
    (taken : solveFrom g env fuel st old input = some r) :
    ∃ r', solveWith g env fuel st input = some r' ∧ SolvedSame r r' := by
  sorry

/-- False: `not_solveIntervals`. -/
theorem root_adr0893_i1_solveIntervals (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st st' : St) (intervals : List Interval)
    (out : List GridInterval) (valid : ∀ i, i ∈ before → Valid g env fuel i) (same : sameState st st' = true)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∃ out', solveIntervals g env fuel [] [] st' intervals = some out' ∧ AllRel IntervalSame out out'
      ∧ shortfallsOf out = shortfallsOf out' := by
  sorry

/-- False: `not_solveIntervals_valid`. -/
theorem root_adr0893_i1_solveIntervals_valid (g : Placer) (wb : WellBehaved g) (env : Env) (fuel : Nat)
    (before : List GridInterval) (guesses : List St) (st : St) (intervals : List Interval) (out : List GridInterval)
    (valid : ∀ i, i ∈ before → Valid g env fuel i)
    (solved : solveIntervals g env fuel before guesses st intervals = some out) :
    ∀ i, i ∈ out → Valid g env fuel i := by
  sorry

end IntervalReuse
