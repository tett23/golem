/- Root ADR 0352: the list item of a figure that `jobsFrom` and `itemJobs`
   read, the retention `retain` (`markBookParts`) and the value `combined`
   that `paragraph` stores, copied from `causalFreeFlow`, so that the
   premises `hkey` and `hret` of `root_adr0352_i5_flow_jobsFromT_emit` are
   theorems, and the number of lines of `combined` is the one `callSize`
   asks for. -/
import JobsRunsEmit

namespace JobsRunsInputs
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits JobsRunsEmit

/-! ### The list item of a figure

`jobsFrom` breaks the flows `remainingKeyed` leaves at the figure's
`FWrapped` (`(before, atJob) = break (isWrapped ident . flowOf) ...`) and
reads the item of the first flow there, only when it retains
(`[key | retaining, (Just key, _, _) <- take 1 atJob]`).  `itemJobs` takes the
next figure into the item when the first flow at its `FWrapped` is under the
item (`(before, (Just k, _, _) : _) <- break ...`, `k == key`). -/

/-- `atJob` of `break (isWrapped ident . flowOf)`. -/
def atJob (ident : Nat) (keyed : List (Option Nat × Flow)) : List (Option Nat × Flow) :=
  keyed.dropWhile (fun e => !isWrappedAt ident e.2)

/-- `[key | retaining, (Just key, _, _) <- take 1 atJob]` and its `case`. -/
def keyAt (retaining : Bool) (at' : List (Option Nat × Flow)) : Option Nat :=
  match (if retaining then at'.take 1 else []) with
  | (some key, _) :: _ => some key
  | _ => none

/-- The guard of `itemJobs`: `(Just k, _, _) : _` and `k == key`. -/
def nextIn (key : Nat) : List (Option Nat × Flow) → Bool
  | (some k, _) :: _ => k == key
  | _ => false

/-- The item the loop reads of the figure `j`: the item of its unit when
    it retains, none otherwise. -/
def itemOfC (retaining : Bool) (keyOf : Nat → Option Nat) (j : Nat) : Option Nat :=
  if retaining then keyOf j else none

/-- The premise `hkey` for `itemOfC`. -/
theorem root_adr0352_i5_inputs_hkey (retaining : Bool) (keyOf : Nat → Option Nat) :
    (∀ j, itemOfC retaining keyOf j = none) ∨ (∀ j, itemOfC retaining keyOf j = keyOf j) := by
  cases retaining
  · exact .inl fun _ => rfl
  · exact .inr fun _ => rfl

theorem mem_takeWhile_imp {β : Type} (p : β → Bool) : ∀ (l : List β) (x : β), x ∈ l.takeWhile p → p x = true
  | [], _, h => by cases h
  | y :: ys, x, h => by
    by_cases hy : p y = true
    · simp only [List.takeWhile, hy] at h
      rcases List.mem_cons.mp h with e | e
      · rw [e]; exact hy
      · exact mem_takeWhile_imp p ys x e
    · simp only [List.takeWhile, Bool.not_eq_true] at hy
      simp only [List.takeWhile, hy] at h
      cases h

/-- Dropping by `p` and then by `q` a list whose start keeps `q` and whose
    next element keeps neither leaves that element on. -/
theorem dropWhile_twice {β : Type} (p q : β → Bool) (y : β) (more : List β) (hp : p y = false) (hq : q y = false) :
    ∀ (T : List β), (∀ x, x ∈ T → q x = true) → ((T ++ y :: more).dropWhile p).dropWhile q = y :: more
  | [], _ => by
    simp only [List.nil_append, List.dropWhile, hp, hq]
  | x :: T, hT => by
    rw [List.cons_append, List.dropWhile_cons]
    by_cases hx : p x = true
    · rw [if_pos hx]; exact dropWhile_twice p q y more hp hq T (fun z hz => hT z (List.mem_cons_of_mem x hz))
    · rw [if_neg hx, ← List.cons_append, dropWhile_append_all q _ _ hT]
      simp only [List.dropWhile, hq]

namespace FlowModel
open JobsRunsFlow.FlowModel
variable {α : Type} (m : JobsRunsFlow.FlowModel α)

/-- After `prior`, the first flow at the wrapped figure `job` is its own,
    under its item. -/
theorem head_afterPrior (ok : m.Ok) (t : Nat → Option α) (prior : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) :
    ∃ y more, atJob (m.firstOf t job) (m.afterPrior t prior) = y :: more ∧ y.1 = m.keyOf job := by
  cases prior with
  | none =>
    have hd := (m.locate_flow ok t job hj).2
    obtain ⟨y, more, hy, _, hk⟩ := m.wrapped_head ok t job hj (m.firstOf t job) ((m.counts t).drop job)
      (drop_ne_nil _ _ (m.lt_counts job hj t)) (m.counts_pos job hj t)
    exact ⟨y, more, by show (m.flow t).dropWhile _ = _; rw [hd, hy], hk⟩
  | some p =>
    obtain ⟨hwp, hlt⟩ := hp p rfl
    have hd := (m.locate_after ok t p job hwp hj hlt).2
    obtain ⟨y, more, hy, _, hk⟩ := m.wrapped_head ok t job hj (m.firstOf t job)
      (((m.counts t).drop (p + 1)).drop (job - (p + 1)))
      (drop_ne_nil _ _ (by have := m.lt_counts job hj t; rw [List.length_drop]; omega))
      (by rw [drop_drop_add, show p + 1 + (job - (p + 1)) = job by omega]; exact m.counts_pos job hj t)
    exact ⟨y, more, by unfold atJob; rw [hd, hy], hk⟩

/-- In the flows `remainingKeyed prior done` leaves, the first flow at the
    wrapped figure `job` is its own, under its item, when `job` comes after
    `prior` and outside the item `done`. -/
theorem head_remaining (ok : m.Ok) (t : Nat → Option α) (prior done : Option Nat) (job : Nat) (hj : m.Wr job)
    (hp : ∀ p, prior = some p → m.Wr p ∧ p < job) (hd : ∀ key, done = some key → m.keyOf job ≠ some key) :
    ∃ y more, atJob (m.firstOf t job) (m.remaining t prior done) = y :: more ∧ y.1 = m.keyOf job := by
  obtain ⟨y, more, hy, hk⟩ := head_afterPrior m ok t prior job hj hp
  cases done with
  | none => exact ⟨y, more, hy, hk⟩
  | some key =>
    refine ⟨y, more, ?_, hk⟩
    have hs := JobsRunsFlow.takeWhile_dropWhile (fun e : Option Nat × Flow => !isWrappedAt (m.firstOf t job) e.2) (m.afterPrior t prior)
    unfold atJob at hy
    rw [hy] at hs
    have hw : isWrappedAt (m.firstOf t job) y.2 = true := by
      simpa using dropWhile_head _ (m.afterPrior t prior) y more hy
    show ((m.afterPrior t prior).dropWhile (fun e => e.1 == some key)).dropWhile _ = y :: more
    rw [← hs]
    refine dropWhile_twice _ _ y more ?_ (by simp [hw]) _ (mem_takeWhile_imp _ _)
    cases h : (y.1 == some key) with
    | false => rfl
    | true => exact absurd (hk ▸ (beq_iff_eq _ _).mp h) (hd key rfl)

/-- `jobsFrom` reads of the figure `job` the item `itemOfC`: where the loop
    stands (`G`), the first flow at the figure is under the item of its unit. -/
theorem root_adr0352_i5_inputs_keyAt (ok : m.Ok) (retaining : Bool) (t : Nat → Option α) (prior done : Option Nat)
    (job : Nat) (later : List Nat) (g : m.G prior done (job :: later)) :
    keyAt retaining (atJob (m.firstOf t job) (m.remaining t prior done)) = itemOfC retaining m.keyOf job := by
  obtain ⟨_, hwp, hj⟩ := g
  obtain ⟨hw, hlt, hd⟩ := hj job (List.mem_cons_self _ _)
  obtain ⟨y, more, hy, hk⟩ := head_remaining m ok t prior done job hw
    (fun p hp' => ⟨hwp p hp', hlt p hp'⟩) hd
  rw [hy]
  rcases y with ⟨k, f⟩
  simp only at hk
  subst hk
  cases retaining <;> cases h : m.keyOf job <;> simp [keyAt, itemOfC, h]

/-- `itemJobs` takes the figure `next` into the item `key` exactly when
    `itemOfC` gives it that item: after the figure `prior`, the first flow
    at `next` is under the item of its unit. -/
theorem root_adr0352_i5_inputs_nextIn (ok : m.Ok) (t : Nat → Option α) (key prior next : Nat)
    (hp : m.Wr prior) (hn : m.Wr next) (hlt : prior < next) :
    nextIn key (atJob (m.firstOf t next) (m.remaining t (some prior) none)) = true ↔
      itemOfC true m.keyOf next = some key := by
  obtain ⟨y, more, hy, hk⟩ := head_remaining m ok t (some prior) none next hn
    (fun p hp' => by cases hp'; exact ⟨hp, hlt⟩) (fun _ h => by cases h)
  rw [hy]
  rcases y with ⟨k, f⟩
  simp only at hk
  subst hk
  cases h : m.keyOf next <;> simp [nextIn, itemOfC, h]

end FlowModel

/-! ### The retention `markBookParts`

`retain built = if retaining then markBookParts keepUnit units (bUnitFirsts
built) else id`.  `markBookParts` wraps each run of flows of one list item
in a book part (`wrapLists`), the items inside it again one level deeper,
and then a definition term with its description and a table with its
first row (`special`).  The copy reads a flow's ids (`flowSlotIds`) and the
item of a definition (`defKey`) as given functions; neither changes the
lines and figures of the flows.  Each recursive call takes one step of a
given fuel, at the end of which the flows are left as they are: with fuel
at least the number of calls golem-typeset makes, the copy is
`markBookParts`.  The theorems hold for any fuel. -/

/-- `isTerm`. -/
def isTerm : Flow → Bool
  | .defTerm _ => true
  | _ => false

/-- `(description0, rest)` of `special`. -/
def splitDescription (same : Flow → Bool) : List Flow → List Flow × List Flow
  | next :: more => if !isTerm next && same next then ([next], more) else ([], next :: more)
  | [] => ([], [])

/-- `firstIds` of `special`. -/
def firstIds (slotIds : Flow → List Nat) : List Flow → List Nat
  | [.bookPart _ keptIds _] => keptIds
  | description => (description.bind slotIds).take 1

/-- `special` of `markBookParts`. -/
def special {δ : Type} [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) :
    Nat → List Flow → List Flow
  | 0, fs => fs
  | _ + 1, [] => []
  | n + 1, f :: more =>
    match f with
    | .defTerm ls =>
      let leading := Flow.defTerm ls
      let allFlows := leading :: more
      let same := fun g => defKey g == defKey leading
      let terms := allFlows.takeWhile (fun g => isTerm g && same g)
      let following := allFlows.dropWhile (fun g => isTerm g && same g)
      let controls := following.takeWhile (fun g => (slotIds g).isEmpty)
      let material := following.dropWhile (fun g => (slotIds g).isEmpty)
      let description := special u slotIds defKey n (splitDescription same material).1
      let body := terms ++ controls ++ description
      .bookPart u (terms.bind slotIds ++ firstIds slotIds description) body ::
        special u slotIds defKey n (splitDescription same material).2
    | .table i b header rows caption below =>
      .bookPart u (((if below then [] else caption) ++ header ++ (rows.take 1).join).map (·.id))
        [.table i b header rows caption below] :: special u slotIds defKey n more
    | .boxed i b a body => .boxed i b a (special u slotIds defKey n body) :: special u slotIds defKey n more
    | g => g :: special u slotIds defKey n more

/-- `key depth (u, _) = u >>= (listToMaybe . drop depth . paths)`. -/
def key {U P : Type} (paths : U → List P) (depth : Nat) (u : Option U) : Option P :=
  u.bind (fun x => ((paths x).drop depth).head?)

/-- `wrapLists` of `markBookParts`. -/
def wrapLists {U P δ : Type} [DecidableEq P] [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat)
    (defKey : Flow → Option δ) (paths : U → List P) : Nat → Nat → List (Option U × Flow) → List Flow
  | 0, _, all => all.map Prod.snd
  | _ + 1, _, [] => []
  | n + 1, depth, leading :: more =>
    match key paths depth leading.1 with
    | some wanted =>
      let inside := (leading :: more).takeWhile (fun e => key paths depth e.1 == some wanted)
      let rest := (leading :: more).dropWhile (fun e => key paths depth e.1 == some wanted)
      let body := special u slotIds defKey n (wrapLists u slotIds defKey paths n (depth + 1) inside)
      .bookPart u (body.bind slotIds) body :: wrapLists u slotIds defKey paths n depth rest
    | none =>
      let plain := (leading :: more).takeWhile (fun e => (key paths depth e.1).isNone)
      let rest := (leading :: more).dropWhile (fun e => (key paths depth e.1).isNone)
      plain.map Prod.snd ++ wrapLists u slotIds defKey paths n depth rest

/-- `markBookParts`, on the flows with their owners (`itemOwners`). -/
def markBookParts {U P δ : Type} [DecidableEq P] [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat)
    (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat) (annotated : List (Option U × Flow)) : List Flow :=
  special u slotIds defKey fuel (wrapLists u slotIds defKey paths fuel 0 annotated)

/-- `retain`: `markBookParts` on `itemOwners` of the flows when it retains,
    the flows otherwise.  `owners` gives the owner `itemOwners` finds of
    each flow at the table. -/
def retainC {α U P δ : Type} [DecidableEq P] [DecidableEq δ] (retaining : Bool) (u : PartUnit)
    (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owners : (Nat → Option α) → List Flow → List (Option U)) (t : Nat → Option α) (fs : List Flow) : List Flow :=
  if retaining then markBookParts u slotIds defKey paths fuel ((owners t fs).zip fs) else fs

theorem sourceText_cons (f : Flow) (fs : List Flow) : sourceText (f :: fs) = flowText f ++ sourceText fs := by
  rw [sourceText]

theorem splitDescription_append (same : Flow → Bool) (l : List Flow) :
    (splitDescription same l).1 ++ (splitDescription same l).2 = l := by
  cases l with
  | nil => rfl
  | cons g more =>
    simp only [splitDescription]
    by_cases h : (!isTerm g && same g) = true <;> simp [h]

/-- `special` keeps the lines of the flows, in order. -/
theorem special_text {δ : Type} [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) :
    ∀ n fs, sourceText (special u slotIds defKey n fs) = sourceText fs
  | 0, fs => rfl
  | _ + 1, [] => rfl
  | n + 1, f :: more => by
    have ih := special_text u slotIds defKey n
    cases f with
    | defTerm ls =>
      simp only [special, Nat.add_eq, Nat.add_zero]
      rw [sourceText_cons, flowText, sourceText_append, sourceText_append, ih, ih]
      simp only [← sourceText_append, List.append_assoc]
      rw [splitDescription_append, JobsRunsFlow.takeWhile_dropWhile, JobsRunsFlow.takeWhile_dropWhile]
    | table i b header rows caption below =>
      simp only [special, Nat.add_eq, Nat.add_zero]
      rw [sourceText_cons, flowText, ih, sourceText_cons, sourceText_cons, sourceText]
      simp
    | boxed i b a body =>
      simp only [special, Nat.add_eq, Nat.add_zero]
      rw [sourceText_cons, sourceText_cons, flowText, flowText, ih, ih]
    | _ => simp only [special, Nat.add_eq, Nat.add_zero]; rw [sourceText_cons, sourceText_cons, ih]

theorem sourceText_map_append {U : Type} (a b : List (Option U × Flow)) :
    sourceText ((a ++ b).map Prod.snd) = sourceText (a.map Prod.snd) ++ sourceText (b.map Prod.snd) := by
  rw [List.map_append, sourceText_append]

/-- `wrapLists` keeps the lines of the flows, in order. -/
theorem wrapLists_text {U P δ : Type} [DecidableEq P] [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat)
    (defKey : Flow → Option δ) (paths : U → List P) :
    ∀ n depth l, sourceText (wrapLists u slotIds defKey paths n depth l) = sourceText (l.map Prod.snd)
  | 0, _, l => rfl
  | _ + 1, _, [] => rfl
  | n + 1, depth, leading :: more => by
    have ih := wrapLists_text u slotIds defKey paths n
    cases h : key paths depth leading.1 with
    | some wanted =>
      simp only [wrapLists, h, Nat.add_eq, Nat.add_zero]
      rw [sourceText_cons, flowText, special_text, ih, ih, ← sourceText_map_append, JobsRunsFlow.takeWhile_dropWhile]
    | none =>
      simp only [wrapLists, h, Nat.add_eq, Nat.add_zero]
      rw [sourceText_append, ih, ← sourceText_map_append, JobsRunsFlow.takeWhile_dropWhile]

theorem map_snd_zip {β γ : Type} : ∀ (a : List β) (b : List γ), a.length = b.length → (a.zip b).map Prod.snd = b
  | [], [], _ => rfl
  | _ :: as, _ :: bs, h => by
    simp only [List.zip_cons_cons, List.map_cons, List.cons.injEq, true_and]
    exact map_snd_zip as bs (by simpa using h)

/-- The premise `hret`: the retention keeps the lines of the flows, when
    `itemOwners` gives one owner for each flow. -/
theorem root_adr0352_i5_inputs_hret {α U P δ : Type} [DecidableEq P] [DecidableEq δ] (retaining : Bool) (u : PartUnit)
    (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owners : (Nat → Option α) → List Flow → List (Option U)) (hlen : ∀ t fs, (owners t fs).length = fs.length) :
    ∀ t fs, sourceText (retainC retaining u slotIds defKey paths fuel owners t fs) = sourceText fs := by
  intro t fs
  unfold retainC
  cases retaining
  · rfl
  · show sourceText (special u slotIds defKey fuel _) = _
    rw [special_text, wrapLists_text, map_snd_zip _ _ (hlen t fs)]

theorem sourceFigs_cons (f : Flow) (fs : List Flow) : sourceFigs (f :: fs) = flowFigs f ++ sourceFigs fs := by
  rw [sourceFigs]

/-- `special` keeps the figures of the flows, in order. -/
theorem special_figs {δ : Type} [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) :
    ∀ n fs, sourceFigs (special u slotIds defKey n fs) = sourceFigs fs
  | 0, fs => rfl
  | _ + 1, [] => rfl
  | n + 1, f :: more => by
    have ih := special_figs u slotIds defKey n
    cases f with
    | defTerm ls =>
      simp only [special, Nat.add_eq, Nat.add_zero]
      rw [sourceFigs_cons, flowFigs, JobsRunsFlow.sourceFigs_append, JobsRunsFlow.sourceFigs_append, ih, ih]
      simp only [← JobsRunsFlow.sourceFigs_append, List.append_assoc]
      rw [splitDescription_append, JobsRunsFlow.takeWhile_dropWhile, JobsRunsFlow.takeWhile_dropWhile]
    | table i b header rows caption below =>
      simp only [special, Nat.add_eq, Nat.add_zero]
      rw [sourceFigs_cons, flowFigs, ih, sourceFigs_cons, sourceFigs_cons, sourceFigs]
      simp [flowFigs, sourceFigs]
    | boxed i b a body =>
      simp only [special, Nat.add_eq, Nat.add_zero]
      rw [sourceFigs_cons, sourceFigs_cons, flowFigs, flowFigs, ih, ih]
    | _ => simp only [special, Nat.add_eq, Nat.add_zero]; rw [sourceFigs_cons, sourceFigs_cons, ih]

theorem sourceFigs_map_append {U : Type} (a b : List (Option U × Flow)) :
    sourceFigs ((a ++ b).map Prod.snd) = sourceFigs (a.map Prod.snd) ++ sourceFigs (b.map Prod.snd) := by
  rw [List.map_append, JobsRunsFlow.sourceFigs_append]

/-- `wrapLists` keeps the figures of the flows, in order. -/
theorem wrapLists_figs {U P δ : Type} [DecidableEq P] [DecidableEq δ] (u : PartUnit) (slotIds : Flow → List Nat)
    (defKey : Flow → Option δ) (paths : U → List P) :
    ∀ n depth l, sourceFigs (wrapLists u slotIds defKey paths n depth l) = sourceFigs (l.map Prod.snd)
  | 0, _, l => rfl
  | _ + 1, _, [] => rfl
  | n + 1, depth, leading :: more => by
    have ih := wrapLists_figs u slotIds defKey paths n
    cases h : key paths depth leading.1 with
    | some wanted =>
      simp only [wrapLists, h, Nat.add_eq, Nat.add_zero]
      rw [sourceFigs_cons, flowFigs, special_figs, ih, ih, ← sourceFigs_map_append, JobsRunsFlow.takeWhile_dropWhile]
    | none =>
      simp only [wrapLists, h, Nat.add_eq, Nat.add_zero]
      rw [JobsRunsFlow.sourceFigs_append, ih, ← sourceFigs_map_append, JobsRunsFlow.takeWhile_dropWhile]

/-- The premise `hretF`: the retention keeps the figures of the flows, when
    `itemOwners` gives one owner for each flow. -/
theorem root_adr0352_i5_inputs_hretF {α U P δ : Type} [DecidableEq P] [DecidableEq δ] (retaining : Bool) (u : PartUnit)
    (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owners : (Nat → Option α) → List Flow → List (Option U)) (hlen : ∀ t fs, (owners t fs).length = fs.length) :
    ∀ t fs, sourceFigs (retainC retaining u slotIds defKey paths fuel owners t fs) = sourceFigs fs := by
  intro t fs
  unfold retainC
  cases retaining
  · rfl
  · show sourceFigs (special u slotIds defKey fuel _) = _
    rw [special_figs, wrapLists_figs, map_snd_zip _ _ (hlen t fs)]

/-! `itemOwners` gives one owner for each flow: `owners` above is
`itemOwners` on the owners `owner f` of the flows. -/

theorem length_mapAccumL {σ β γ : Type} (f : σ → β → σ × γ) : ∀ (s : σ) (l : List β), (mapAccumL f s l).2.length = l.length
  | _, [] => rfl
  | s, x :: xs => by
    simp only [mapAccumL]
    rw [List.length_cons, List.length_cons, length_mapAccumL f _ xs]

theorem length_zipNext {U : Type} : ∀ (l : List (Option U)), (zipNext l).length = l.length
  | [] => rfl
  | _ :: us => by simp only [zipNext, List.length_cons, length_zipNext us]

theorem root_adr0352_i5_inputs_owners_length {U P : Type} [BEq P] (paths : U → Option P) (owner : Flow → Option U)
    (fs : List Flow) : (itemOwners paths (fs.map owner)).length = fs.length := by
  unfold itemOwners
  rw [mapAccumR_future, length_mapAccumL, length_zipNext, List.length_map]

/-- The owners `itemOwners` gives the flows at the table `t`: the owner
    `owner t f` of each flow, the outermost item of a unit the first of its
    paths (`listToMaybe . itemPaths`). -/
def ownersC {α U P : Type} [DecidableEq P] (paths : U → List P) (owner : (Nat → Option α) → Flow → Option U)
    (t : Nat → Option α) (fs : List Flow) : List (Option U) :=
  itemOwners (fun x => (paths x).head?) (fs.map (owner t))

/-! ### The value `combined`

`paragraph` stores the source with the lines committed before the part
and those composed for it (`combined = source {cLines = committed <> cLines
tailComposed, ...}`), and the numbering reads a value's number of lines
(`length (cLines c)`).  `countBefore = length committed` is the `b` of the
call, and `numberedLines` gives one row for each line it numbers
(`zip [0 ..] (zip ids ls)`, `ids = [nextId .. nextId + length ls - 1]`). -/

/-- The fields of `Composed` that `combined` and the numbering read. -/
structure Composed where
  lines : List Line
  breaks : List Nat

/-- `combined`. -/
def combined (source tail : Composed) (committed : List Line) (breaks : List Nat) : Composed :=
  { source with lines := committed ++ tail.lines, breaks := breaks ++ tail.breaks }

/-- `length (cLines c)`. -/
def sizeC (c : Composed) : Nat := c.lines.length

/-- `zip [0 ..] (zip ids ls)` of `numberedLines`, `[0 ..]` cut at the
    number of lines. -/
def numberedRows (nextId : Nat) (c : Composed) : List (Nat × Nat × Line) :=
  (ids 0 c.lines.length).zip ((ids nextId c.lines.length).zip c.lines)

theorem length_zip_same {β γ : Type} : ∀ (a : List β) (b : List γ), a.length = b.length → (a.zip b).length = a.length
  | [], _, _ => rfl
  | _ :: _, [], h => by cases h
  | _ :: as, _ :: bs, h => by
    simp only [List.zip_cons_cons, List.length_cons]
    rw [length_zip_same as bs (by simpa using h)]

theorem length_ids (n : Nat) : ∀ c, (ids n c).length = c := by
  intro c
  induction c generalizing n with
  | zero => rfl
  | succ c ih => simp [ids, ih]

/-- What `callSize` asks of the value `paragraph` stores: its lines are the
    `countBefore` committed and one for each row the part numbers. -/
theorem root_adr0352_i5_inputs_combined_size (source tail : Composed) (committed : List Line) (breaks : List Nat)
    (firstId : Nat) :
    sizeC (combined source tail committed breaks) = committed.length + (numberedRows firstId tail).length := by
  have hi : ((ids firstId tail.lines.length).zip tail.lines).length = tail.lines.length := by
    rw [length_zip_same _ _ (length_ids _ _), length_ids]
  simp only [sizeC, combined, numberedRows, List.length_append]
  rw [length_zip_same _ _ (by rw [length_ids, hi]), length_ids]

/-! ### The loop with the copies -/

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_emit` with the item of a figure and the
    retention copied from `causalFreeFlow` and `markBookParts`, the owners
    of the flows those of `itemOwners`: the premises `hkey` and `hret` are
    theorems. -/
theorem root_adr0352_i5_flow_jobsFromT_inputs {α σ U P δ : Type} [DecidableEq P] [DecidableEq δ]
    (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α) (retaining : Bool)
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (u : PartUnit) (slotIds : Flow → List Nat) (defKey : Flow → Option δ) (paths : U → List P) (fuel : Nat)
    (owner : (Nat → Option α) → Flow → Option U)
    (after : (Nat → Option α) → Option Nat → Option Nat → List Flow) (part : Option PartUnit)
    (combine : CallArgs → St → List Line → List Nat → Nat → α → α) (hcomb : CombineSize m.size combine)
    (callArgs : (Nat → Option α) → Option Nat → Option Nat → Nat →
      Region → Int → (Nat → Option α) → Nat → List Nat → CallArgs)
    (unitAt : Nat → Option UnitKind) (startBreak : Nat → Option BreakKind) (keepAfter spanOf : Nat → Nat)
    (args : (Nat → Option α) → Option Nat → Option Nat → Nat → (Nat → Option α) → BaseArgs)
    (units : List UnitClass) (hc : m.Classified units)
    (wrap : (Nat → Option α) → Nat → Wrap) (notes : (Nat → Option α) → Nat → List Note)
    (reach : (Nat → Option α) → Nat → Int) (other : (Nat → Option α) → Nat → Nat → Nat → List Flow)
    (hemit : m.emit = unitEmit units wrap notes reach other) (hother : OtherOk units other)
    (free : Bool) (halt : σ → Bool) (allowed : Nat → σ → Bool) (paraStep controlStep : Nat → σ → σ)
    (fresh : List (Job σ)) (hfirst : FirstKeys m.shape free halt allowed paraStep controlStep m.current fresh)
    (cursor : St) (jobs : List Nat) (t' : Nat → Option α) (s : St)
    (hinc : Ascending jobs) (hjobs : ∀ j, j ∈ jobs → m.Wr j) (h0 : idCount cursor = m.next)
    (h : jobsFromT (engineJobsT inner e (itemOfC retaining m.keyOf)
      (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
        (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
        (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
          unitAt startBreak keepAfter spanOf args
          (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u' => runPlacedTN (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) c u'))
      cursor (jobPieces (engineJobsT inner e (itemOfC retaining m.keyOf)
        (fun t => (m.withShape t).before (itemOfC retaining m.keyOf)
          (retainC retaining u slotIds defKey paths fuel (ownersC paths owner)) t)
        (fun t => (m.withShape t).rest t) after
        (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
          (engineBase m (itemOfC retaining m.keyOf) (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
            unitAt startBreak keepAfter spanOf args
            (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
        part).shape none none jobs) ts s :=
  root_adr0352_i5_flow_jobsFromT_emit inner hi e m (itemOfC retaining m.keyOf)
    (root_adr0352_i5_inputs_hkey retaining m.keyOf) raw hkeys hr
    (retainC retaining u slotIds defKey paths fuel (ownersC paths owner))
    (root_adr0352_i5_inputs_hret retaining u slotIds defKey paths fuel (ownersC paths owner)
      (fun t fs => root_adr0352_i5_inputs_owners_length (fun x => (paths x).head?) (owner t) fs))
    (root_adr0352_i5_inputs_hretF retaining u slotIds defKey paths fuel (ownersC paths owner)
      (fun t fs => root_adr0352_i5_inputs_owners_length (fun x => (paths x).head?) (owner t) fs))
    after part combine hcomb callArgs unitAt startBreak keepAfter spanOf args units hc wrap notes reach other
    hemit hother free halt allowed paraStep controlStep fresh hfirst cursor jobs t' s hinc hjobs h0 h

end JobsRunsInputs
