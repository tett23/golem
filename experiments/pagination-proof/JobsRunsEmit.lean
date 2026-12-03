/- Root ADR 0352: the flows a wrapped figure gives (`numberFigure`) and the
   list item of each unit (`itemOwners`) copied, so that the wrapped figures'
   part of the premise `mok` (`FlowModel.Ok`) and the premise `hcont` of
   `root_adr0352_i5_flow_jobsFromT_units` are theorems. -/
import JobsRunsUnits

namespace JobsRunsEmit
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart JobsRunsOuter JobsRunsAfter JobsRunsGuard
  BesideClassifiedPrefix JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits

/-! ### The flows of a wrapped figure

`numberFigure` numbers a wrapped figure at `nextId` and the lines beside it
from `nextId + 1` on (`numberedLines`, `[nextId .. nextId + length ls - 1]`
for each paragraph), and sets `nuNext` after them.  It splits those lines at
`narrowCount`: the first are beside the figure (`FWrapped`), and the rest,
if any, continue after it (`FContinued`).  A wrapped figure the numbering
gives no id (a figure in the table or skipped) gives no flows. -/

/-- What `numberFigure` reads of a wrapped figure besides its lines: its
    extent, `narrowCount` and the keep of the last paragraph beside it. -/
structure Wrap where
  extent : Int
  narrow : Nat
  keep : Keep

/-- The flows of a wrapped figure at the first id `n` with `c` ids. -/
def wrappedFlows (w : Wrap) (lineAt : Nat → Line) (n : Nat) : Nat → List Flow
  | 0 => []
  | c + 1 =>
    let all := (ids (n + 1) c).map lineAt
    .wrapped n w.extent (all.take w.narrow) ::
      (if (all.drop w.narrow).isEmpty then [] else [.continued w.keep (all.drop w.narrow)])

/-- The flows of the unit `i`: a wrapped figure's as `numberFigure` gives
    them, and those of any other unit as `other` gives them.  A line's id is
    the id the numbering gives it. -/
def unitEmit {α : Type} (units : List UnitClass) (wrap : (Nat → Option α) → Nat → Wrap)
    (notes : (Nat → Option α) → Nat → List Note) (reach : (Nat → Option α) → Nat → Int)
    (other : (Nat → Option α) → Nat → Nat → Nat → List Flow) (t : Nat → Option α) (i n c : Nat) : List Flow :=
  match units.get? i with
  | some .wrapped => wrappedFlows (wrap t i) (fun z => ⟨z, notes t z, reach t z⟩) n c
  | _ => other t i n c

/-- What `FlowModel.Ok` asks of the flows of the units that are not wrapped
    figures: they take the unit's ids (`sourceIds`), do not start with
    `FContinued`, and each places as many ids as it takes (`Placed`). -/
def OtherOk {α : Type} (units : List UnitClass) (other : (Nat → Option α) → Nat → Nat → Nat → List Flow) : Prop :=
  ∀ t i n c, units.get? i ≠ some .wrapped →
    sourceIds (other t i n c) = ids n c ∧ (∀ f fs, other t i n c = f :: fs → isContinued f = false) ∧
      ∀ f, f ∈ other t i n c → Placed f

theorem lineIds_map (notes : Nat → List Note) (reach : Nat → Int) :
    ∀ s c, lineIds ((ids s c).map (fun z => (⟨z, notes z, reach z⟩ : Line))) = ids s c
  | _, 0 => rfl
  | s, c + 1 => by
    show s :: lineIds ((ids (s + 1) c).map _) = s :: ids (s + 1) c
    rw [lineIds_map notes reach (s + 1) c]

theorem lineIds_take_drop (l : List Line) (k : Nat) : lineIds (l.take k) ++ lineIds (l.drop k) = lineIds l := by
  simp only [lineIds]; rw [← List.map_append, List.take_append_drop]

theorem split_text (n : Nat) (x : Int) (k : Nat) (kp : Keep) (L : List Line) :
    sourceText (.wrapped n x (L.take k) :: (if (L.drop k).isEmpty then [] else [.continued kp (L.drop k)])) =
      n :: lineIds L := by
  rw [← lineIds_take_drop L k]
  cases L.drop k with
  | nil => simp [sourceText, flowText, lineIds, List.isEmpty]
  | cons y ys => simp [sourceText, flowText, lineIds, List.isEmpty]

/-- The flows of a wrapped figure hold its ids. -/
theorem wrappedFlows_text (w : Wrap) (notes : Nat → List Note) (reach : Nat → Int) (n : Nat) :
    ∀ c, sourceText (wrappedFlows w (fun z => ⟨z, notes z, reach z⟩) n c) = ids n c
  | 0 => rfl
  | c + 1 => (split_text n w.extent w.narrow w.keep _).trans (by rw [lineIds_map]; rfl)

/-- A unit the numbering counts as a wrapped figure is `UnitClass.wrapped`. -/
theorem wr_wrapped {α : Type} (m : FlowModel α) (units : List UnitClass) (hc : m.Classified units) (i : Nat)
    (hi : m.Wr i) : units.get? i = some .wrapped := by
  have hw := parts_wrapped m.shape m.skip m.slots 0 i 1 i hi
  rw [hc.slots, get?_map] at hw
  cases hu : units.get? i with
  | none => rw [hu] at hw; cases hw
  | some u => rw [hu] at hw; cases u <;> first | rfl | cases hw

/-- `mok`: with the flows of the wrapped figures copied from `numberFigure`,
    `FlowModel.Ok` asks only of the other units' flows (`OtherOk`). -/
theorem root_adr0352_i5_units_ok {α : Type} (m : FlowModel α) (units : List UnitClass) (hc : m.Classified units)
    (wrap : (Nat → Option α) → Nat → Wrap) (notes : (Nat → Option α) → Nat → List Note)
    (reach : (Nat → Option α) → Nat → Int) (other : (Nat → Option α) → Nat → Nat → Nat → List Flow)
    (hemit : m.emit = unitEmit units wrap notes reach other) (hother : OtherOk units other) : m.Ok := by
  have plainW : ∀ t i n c f, f ∈ wrappedFlows (wrap t i) (fun z => ⟨z, notes t z, reach t z⟩) n c →
      flowIds f = flowText f := by
    intro t i n c f hf
    cases c with
    | zero => cases hf
    | succ c =>
      simp only [wrappedFlows] at hf
      rcases List.mem_cons.mp hf with e | hf
      · rw [e]; simp only [flowIds, flowText]
      · split at hf
        · cases hf
        · rcases List.mem_cons.mp hf with e | hf
          · rw [e]; simp only [flowIds, flowText]
          · cases hf
  have placedW : ∀ t i n c f, f ∈ wrappedFlows (wrap t i) (fun z => ⟨z, notes t z, reach t z⟩) n c → Placed f := by
    intro t i n c f hf
    cases c with
    | zero => cases hf
    | succ c =>
      simp only [wrappedFlows] at hf
      rcases List.mem_cons.mp hf with e | hf
      · rw [e]; simp only [Placed, flowIds, flowText, flowFigs, List.length_nil, Nat.add_zero]
      · split at hf
        · cases hf
        · rcases List.mem_cons.mp hf with e | hf
          · rw [e]; simp only [Placed, flowIds, flowText, flowFigs, List.length_nil, Nat.add_zero]
          · cases hf
  refine ⟨?_, ?_, ?_, ?_⟩
  · intro t i n c
    rw [hemit]; unfold unitEmit
    split
    · rw [sourceIds_plain _ (plainW t i n c)]
      exact wrappedFlows_text (wrap t i) (notes t) (reach t) n c
    · next h => exact (hother t i n c h).1
  · intro t i n c f hf
    rw [hemit] at hf; unfold unitEmit at hf
    split at hf
    · exact placedW t i n c f hf
    · next h => exact (hother t i n c h).2.2 f hf
  · intro t i n c f fs hf
    rw [hemit] at hf; unfold unitEmit at hf
    split at hf
    · cases c with
      | zero => cases hf
      | succ c => simp only [wrappedFlows] at hf; injection hf with hf; rw [← hf]; rfl
    · next h => exact (hother t i n c h).2.1 f fs hf
  · intro t i n c hi hpos
    rw [hemit]; unfold unitEmit
    rw [wr_wrapped m units hc i hi]
    cases c with
    | zero => cases hpos
    | succ c =>
      simp only [wrappedFlows]
      split
      · exact ⟨_, _, .inl rfl⟩
      · exact ⟨_, _, .inr ⟨_, _, rfl⟩⟩

/-- Before the change of `FlowModel.Ok.wrapped` to ask only of a positive
    number of ids, `Ok` asked a wrapped figure of no ids to give the flow of
    the figure, whose text is not empty; so no model with a wrapped figure
    met it. -/
theorem root_adr0352_i5_wrapped_needs_ids (n : Nat) (x : Int) (bs : List Line) :
    sourceText [.wrapped n x bs] ≠ ids n 0 := by
  simp [sourceText, flowText, ids]

/-! ### A model that meets `Ok` and has a wrapped figure -/

/-- A paragraph's flows: its lines. -/
def paragraphOther (_ : Nat → Option Nat) (_ n c : Nat) : List Flow :=
  [.paragraph defaultKeep ((ids n c).map (fun z => (⟨z, [], 0⟩ : Line)))]

/-- The units of the model: a wrapped figure and a paragraph of two lines. -/
def sampleUnits : List UnitClass := [.wrapped, .para 2]

/-- The model of `sampleUnits`, its figure with `narrowCount` 1. -/
def sample : FlowModel Nat :=
  { current := fun k => (sampleUnits.get? k).map UnitClass.kind, count := 0, size := id,
    shape := fun _ => none, skip := fun _ => false, slots := sampleUnits.map UnitClass.slot, next := 0,
    keyOf := fun _ => none,
    emit := unitEmit sampleUnits (fun _ _ => ⟨10, 1, defaultKeep⟩) (fun _ _ => []) (fun _ _ => 0) paragraphOther }

theorem sample_classified : sample.Classified sampleUnits := ⟨rfl, fun _ => rfl⟩

theorem paragraphOther_ok : OtherOk sampleUnits paragraphOther := by
  intro t i n c _
  refine ⟨?_, ?_, ?_⟩
  · simp only [paragraphOther, sourceIds, flowIds, List.append_nil]
    exact lineIds_map (fun _ => []) (fun _ => 0) n c
  · intro f fs h; injection h with h; rw [← h]; rfl
  · intro f hf
    rcases List.mem_cons.mp hf with e | hf
    · rw [e]; simp only [Placed, flowIds, flowText, flowFigs, List.length_nil, Nat.add_zero]
    · cases hf

/-- `FlowModel.Ok` is met by a model with a wrapped figure. -/
theorem root_adr0352_i5_units_ok_wrapped : sample.Ok ∧ sample.Wr 0 :=
  ⟨root_adr0352_i5_units_ok sample sampleUnits sample_classified _ _ _ _ rfl paragraphOther_ok, rfl⟩

/-! ### The list item of each unit

`itemOwners` gives each flow the unit whose first id is the greatest at or
before the flow's first id, and a flow with no ids (a control) the unit
before it when the units with ids before and after it are in the same
outermost list item.  At the units of `FlowModel`, `raw` holds, for each
unit, `some lead` when it has ids (`lead` its outermost item, `itemPaths`)
and `none` when it has none; `itemOwners` reads a unit only through
`paths`, here `id` on the lead. -/

/-- `mapAccumL` of Data.List. -/
def mapAccumL {σ β γ : Type} (f : σ → β → σ × γ) : σ → List β → σ × List γ
  | s, [] => (s, [])
  | s, x :: xs =>
    let (s', y) := f s x
    let (s'', ys) := mapAccumL f s' xs
    (s'', y :: ys)

/-- `mapAccumR` of Data.List. -/
def mapAccumR {σ β γ : Type} (f : σ → β → σ × γ) : σ → List β → σ × List γ
  | s, [] => (s, [])
  | s, x :: xs =>
    let (s', ys) := mapAccumR f s xs
    let (s'', y) := f s' x
    (s'', y :: ys)

/-- `fill` of `itemOwners`. -/
def fill {U P : Type} [BEq P] (paths : U → Option P) (previous : Option U) (un : Option U × Option U) :
    Option U × Option U :=
  let inherited : Option U := do
    let before ← previous
    let after ← un.2
    let leading ← paths before
    let following ← paths after
    if leading == following then some before else none
  (un.1 <|> previous, un.1 <|> inherited)

/-- `itemOwners`, of the owners `raw` of the flows. -/
def itemOwners {U P : Type} [BEq P] (paths : U → Option P) (raw : List (Option U)) : List (Option U) :=
  let future := (mapAccumR (fun next u => (u <|> next, (u, next))) none raw).2
  (mapAccumL (fill paths) none future).2

/-- The first owner in `l`. -/
def firstSome {U : Type} : List (Option U) → Option U
  | [] => none
  | u :: us => u <|> firstSome us

def zipNext {U : Type} : List (Option U) → List (Option U × Option U)
  | [] => []
  | u :: us => (u, firstSome us) :: zipNext us

theorem mapAccumR_future {U : Type} (l : List (Option U)) :
    mapAccumR (fun next u => (u <|> next, (u, next))) none l = (firstSome l, zipNext l) := by
  induction l with
  | nil => rfl
  | cons u us ih => simp only [mapAccumR, ih]; rfl


def PrevOK {U : Type} (s : Option U) (l : List (Option U)) (i : Nat) (pv : Option U) : Prop :=
  (∀ x, pv = some x → (∃ p, p < i ∧ l.get? p = some (some x) ∧ ∀ j, p < j → j < i → l.get? j = some none) ∨
    (s = some x ∧ ∀ j, j < i → l.get? j = some none)) ∧
  (pv = none → s = none ∧ ∀ j, j < i → l.get? j = some none)

def NextOK {U : Type} (l : List (Option U)) (i : Nat) (nx : Option U) : Prop :=
  (∀ x, nx = some x → ∃ q, i < q ∧ l.get? q = some (some x) ∧ ∀ j, i < j → j < q → l.get? j = some none) ∧
  (nx = none → ∀ j y, i < j → l.get? j ≠ some (some y))

theorem firstSome_spec {U : Type} : ∀ (l : List (Option U)),
    (∀ x, firstSome l = some x → ∃ q, l.get? q = some (some x) ∧ ∀ j, j < q → l.get? j = some none) ∧
    (firstSome l = none → ∀ j y, l.get? j ≠ some (some y))
  | [] => ⟨fun _ h => (by cases h), fun _ j y h => (by cases j <;> cases h)⟩
  | u :: us => by
    obtain ⟨ih1, ih2⟩ := firstSome_spec us
    cases u with
    | some v =>
      refine ⟨fun x h => ⟨0, (by cases h; rfl), fun j hj => absurd hj (Nat.not_lt_zero j)⟩, fun h => by cases h⟩
    | none =>
      refine ⟨fun x h => ?_, fun h j y => ?_⟩
      · obtain ⟨q, hq, hb⟩ := ih1 x h
        refine ⟨q + 1, hq, fun j hj => ?_⟩
        cases j with
        | zero => rfl
        | succ j => exact hb j (Nat.lt_of_succ_lt_succ hj)
      · cases j with
        | zero => intro e; cases e
        | succ j => exact ih2 h j y

theorem shiftNext {U : Type} (u : Option U) (us : List (Option U)) (k : Nat) (nx : Option U)
    (h : NextOK us k nx) : NextOK (u :: us) (k + 1) nx := by
  refine ⟨fun x hx => ?_, fun hn j y hj => ?_⟩
  · obtain ⟨q, hq, hg, hb⟩ := h.1 x hx
    refine ⟨q + 1, Nat.succ_lt_succ hq, hg, fun j h1 h2 => ?_⟩
    cases j with
    | zero => exact absurd h1 (Nat.not_lt_zero _)
    | succ j => exact hb j (Nat.lt_of_succ_lt_succ h1) (Nat.lt_of_succ_lt_succ h2)
  · cases j with
    | zero => exact absurd hj (Nat.not_lt_zero _)
    | succ j => exact h.2 hn j y (Nat.lt_of_succ_lt_succ hj)

/-- Each owner `itemOwners` gives: the unit's own, or the one it inherits
    from the owners before and after it. -/
theorem owners_spec {U P : Type} [BEq P] (paths : U → Option P) : ∀ (l : List (Option U)) (s : Option U) (i : Nat),
    i < l.length → ∃ u pv nx, l.get? i = some u ∧
      (mapAccumL (fill paths) s (zipNext l)).2.get? i = some (fill paths pv (u, nx)).2 ∧
      PrevOK s l i pv ∧ NextOK l i nx
  | [], _, _, h => absurd h (Nat.not_lt_zero _)
  | u :: us, s, 0, _ => by
    refine ⟨u, s, firstSome us, rfl, rfl, ⟨fun x hx => .inr ⟨hx, fun j hj => absurd hj (Nat.not_lt_zero j)⟩,
      fun hn => ⟨hn, fun j hj => absurd hj (Nat.not_lt_zero j)⟩⟩, ?_⟩
    obtain ⟨f1, f2⟩ := firstSome_spec us
    refine ⟨fun x hx => ?_, fun hn j y hj => ?_⟩
    · obtain ⟨q, hq, hb⟩ := f1 x hx
      refine ⟨q + 1, Nat.succ_pos q, hq, fun j h1 h2 => ?_⟩
      cases j with
      | zero => exact absurd h1 (Nat.lt_irrefl 0)
      | succ j => exact hb j (Nat.lt_of_succ_lt_succ h2)
    · cases j with
      | zero => exact absurd hj (Nat.lt_irrefl 0)
      | succ j => exact f2 hn j y
  | u :: us, s, k + 1, h => by
    obtain ⟨v, pv, nx, hv, ho, hp, hn⟩ := owners_spec paths us (u <|> s) k (Nat.lt_of_succ_lt_succ h)
    refine ⟨v, pv, nx, hv, ho, ⟨fun x hx => ?_, fun hz => ?_⟩, shiftNext u us k nx hn⟩
    · rcases hp.1 x hx with ⟨p, hpk, hg, hb⟩ | ⟨hs, hb⟩
      · refine .inl ⟨p + 1, Nat.succ_lt_succ hpk, hg, fun j h1 h2 => ?_⟩
        cases j with
        | zero => exact absurd h1 (Nat.not_lt_zero _)
        | succ j => exact hb j (Nat.lt_of_succ_lt_succ h1) (Nat.lt_of_succ_lt_succ h2)
      · cases u with
        | some w =>
          cases hs
          refine .inl ⟨0, Nat.succ_pos k, rfl, fun j h1 h2 => ?_⟩
          cases j with
          | zero => exact absurd h1 (Nat.lt_irrefl 0)
          | succ j => exact hb j (Nat.lt_of_succ_lt_succ h2)
        | none =>
          refine .inr ⟨hs, fun j hj => ?_⟩
          cases j with
          | zero => rfl
          | succ j => exact hb j (Nat.lt_of_succ_lt_succ hj)
    · obtain ⟨hs, hb⟩ := hp.2 hz
      cases u with
      | some w => cases hs
      | none =>
        refine ⟨hs, fun j hj => ?_⟩
        cases j with
        | zero => rfl
        | succ j => exact hb j (Nat.lt_of_succ_lt_succ hj)


theorem mapAccumL_length {σ β γ : Type} (f : σ → β → σ × γ) : ∀ (s : σ) (l : List β), (mapAccumL f s l).2.length = l.length
  | _, [] => rfl
  | s, x :: xs => by simp only [mapAccumL]; exact congrArg (· + 1) (mapAccumL_length f _ xs)

theorem zipNext_length {U : Type} : ∀ (l : List (Option U)), (zipNext l).length = l.length
  | [] => rfl
  | _ :: us => congrArg (· + 1) (zipNext_length us)

/-- The key `itemOwners` gives the unit `i`: the outermost item of its owner. -/
def itemKey (raw : List (Option (Option Nat))) (i : Nat) : Option Nat :=
  ((itemOwners id raw).get? i).bind (fun o => o.bind id)

/-- Among the units with ids, those of one outermost item are contiguous. -/
def Contiguous (raw : List (Option (Option Nat))) : Prop :=
  ∀ a b c key u, a < b → b < c → raw.get? a = some (some (some key)) → raw.get? c = some (some (some key)) →
    raw.get? b = some (some u) → u = some key

theorem itemKey_spec (raw : List (Option (Option Nat))) (i : Nat) (key : Nat) (h : itemKey raw i = some key) :
    ∃ u pv nx, raw.get? i = some u ∧ PrevOK none raw i pv ∧ NextOK raw i nx ∧
      ((fill id pv (u, nx)).2).bind id = some key := by
  have hl : i < raw.length := by
    cases Nat.lt_or_ge i raw.length with
    | inl h' => exact h'
    | inr h' =>
      have hlen : (itemOwners id raw).length = raw.length := by
        simp only [itemOwners, mapAccumR_future]
        rw [mapAccumL_length, zipNext_length]
      have : (itemOwners id raw).get? i = none := List.get?_len_le (by rw [hlen]; exact h')
      simp [itemKey, this] at h
  obtain ⟨u, pv, nx, hu, ho, hp, hn⟩ := owners_spec (id : Option Nat → Option Nat) raw none i hl
  refine ⟨u, pv, nx, hu, hp, hn, ?_⟩
  have e : (itemOwners id raw).get? i = some (fill id pv (u, nx)).2 := by
    simp only [itemOwners, mapAccumR_future]; exact ho
  simp only [itemKey, e, Option.bind] at h
  exact h


theorem fill_key (u pv nx : Option (Option Nat)) (key : Nat) (h : ((fill id pv (u, nx)).2).bind id = some key) :
    u = some (some key) ∨ (u = none ∧ pv = some (some key) ∧ nx = some (some key)) := by
  rcases u with _ | _ | w
  · right
    rcases pv with _ | _ | b <;> rcases nx with _ | _ | a <;> simp [fill] at h
    obtain ⟨h1, h2⟩ := h
    subst h1; subst h2
    exact ⟨rfl, rfl, rfl⟩
  · simp [fill] at h
  · simp [fill] at h; subst h; left; rfl

theorem fill_inherit (k : Nat) : ((fill id (some (some k)) (none, some (some k))).2).bind id = some k := by
  simp [fill]


theorem lt_of_get?_some {β : Type} (l : List β) (i : Nat) (x : β) (h : l.get? i = some x) : i < l.length := by
  cases Nat.lt_or_ge i l.length with
  | inl h' => exact h'
  | inr h' => rw [List.get?_len_le h'] at h; cases h

/-- `hcont`: the units of one outermost list item are contiguous, when the
    units with ids of one item are. -/
theorem root_adr0352_i5_items_hcont (raw : List (Option (Option Nat))) (hr : Contiguous raw) :
    ∀ a b c key, a < b → b < c → itemKey raw a = some key → itemKey raw c = some key → itemKey raw b = some key := by
  intro a b c key hab hbc ha hc
  have hA : ∃ a', a' ≤ a ∧ raw.get? a' = some (some (some key)) := by
    obtain ⟨u, pv, nx, hu, hp, _, hk⟩ := itemKey_spec raw a key ha
    rcases fill_key u pv nx key hk with h | ⟨_, hpv, _⟩
    · exact ⟨a, Nat.le_refl a, h ▸ hu⟩
    · rcases hp.1 _ hpv with ⟨p, hpa, hg, _⟩ | ⟨hs, _⟩
      · exact ⟨p, Nat.le_of_lt hpa, hg⟩
      · cases hs
  have hC : ∃ c', c ≤ c' ∧ raw.get? c' = some (some (some key)) := by
    obtain ⟨u, pv, nx, hu, _, hn, hk⟩ := itemKey_spec raw c key hc
    rcases fill_key u pv nx key hk with h | ⟨_, _, hnx⟩
    · exact ⟨c, Nat.le_refl c, h ▸ hu⟩
    · obtain ⟨q, hcq, hg, _⟩ := hn.1 _ hnx
      exact ⟨q, Nat.le_of_lt hcq, hg⟩
  obtain ⟨a', ha', hga⟩ := hA
  obtain ⟨c', hc', hgc⟩ := hC
  have hbl : b < raw.length := by have := lt_of_get?_some raw c' _ hgc; omega
  obtain ⟨u, pv, nx, hu, ho, hp, hn⟩ := owners_spec (id : Option Nat → Option Nat) raw none b hbl
  have e : (itemOwners id raw).get? b = some (fill id pv (u, nx)).2 := by
    simp only [itemOwners, mapAccumR_future]; exact ho
  simp only [itemKey, e, Option.bind]
  rcases u with _ | o
  · have hP : pv = some (some key) := by
      rcases pv with _ | x
      · have := (hp.2 rfl).2 a' (by omega); rw [hga] at this; cases this
      · rcases hp.1 x rfl with ⟨p, hpb, hg, hbt⟩ | ⟨hs, _⟩
        · have hap : a' ≤ p := by
            cases Nat.lt_or_ge p a' with
            | inl hlt => have := hbt a' hlt (by omega); rw [hga] at this; cases this
            | inr h => exact h
          cases Nat.eq_or_lt_of_le hap with
          | inl heq => subst heq; rw [hga] at hg; cases hg; rfl
          | inr hlt => rw [hr a' p c' key x hlt (by omega) hga hgc hg]
        · cases hs
    have hN : nx = some (some key) := by
      rcases nx with _ | y
      · exact absurd hgc (hn.2 rfl c' (some key) (by omega))
      · obtain ⟨q, hbq, hg, hbt⟩ := hn.1 y rfl
        have hqc : q ≤ c' := by
          cases Nat.lt_or_ge c' q with
          | inl hlt => have := hbt c' (by omega) hlt; rw [hgc] at this; cases this
          | inr h => exact h
        cases Nat.eq_or_lt_of_le hqc with
        | inl heq => subst heq; rw [hgc] at hg; cases hg; rfl
        | inr hlt => rw [hr a' q c' key y (by omega) hlt hga hgc hg]
    rw [hP, hN]; exact fill_inherit key
  · rw [hr a' b c' key o (by omega) (by omega) hga hgc hu]
    simp [fill]

open JobsRunsFlow.FlowModel in
/-- `root_adr0352_i5_flow_jobsFromT_units` with the flows of the wrapped
    figures copied from `numberFigure` and the keys of the units copied
    from `itemOwners`: the premise `hcont` is a theorem, and `mok` asks only
    of the flows of the other units (`OtherOk`). -/
theorem root_adr0352_i5_flow_jobsFromT_emit {α σ : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (m : JobsRunsFlow.FlowModel α)
    (itemOf : Nat → Option Nat) (hkey : (∀ j, itemOf j = none) ∨ (∀ j, itemOf j = m.keyOf j))
    (raw : List (Option (Option Nat))) (hkeys : ∀ i, m.keyOf i = itemKey raw i) (hr : Contiguous raw)
    (retain : (Nat → Option α) → List Flow → List Flow) (hret : ∀ t fs, sourceText (retain t fs) = sourceText fs)
    (hretF : ∀ t fs, sourceFigs (retain t fs) = sourceFigs fs)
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
    (h : jobsFromT (engineJobsT inner e itemOf (fun t => (m.withShape t).before itemOf retain t)
      (fun t => (m.withShape t).rest t) after
      (fun t prior done job c => runAtT inner e (((m.withShape t).run job (fun region origin t₁ index later =>
          (callArgs t prior done job region origin t₁ index later).call combine)).runAtT e
        (engineBase m itemOf retain unitAt startBreak keepAfter spanOf args
          (baseVerses m combine callArgs keepAfter spanOf args e) t prior done job)) job c)
      part) none none m.shape cursor jobs = .ok (t', s)) :
    ∃ ts, PieceSteps (enginePT (fun t => (m.withShape t).before itemOf retain t) (fun t => (m.withShape t).rest t) after
        (fun t prior done job c u => runPlacedTN (((m.withShape t).run job (fun region origin t₁ index later =>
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
  JobsRunsUnits.root_adr0352_i5_flow_jobsFromT_units inner hi e m
    (root_adr0352_i5_units_ok m units hc wrap notes reach other hemit hother) itemOf hkey
    (fun a b c key hab hbc ha hc' => by
      rw [hkeys] at ha hc' ⊢; exact root_adr0352_i5_items_hcont raw hr a b c key hab hbc ha hc')
    retain hret hretF after part combine hcomb callArgs unitAt startBreak keepAfter spanOf args units hc
    free halt allowed paraStep controlStep fresh hfirst cursor jobs t' s hinc hjobs h0 h

end JobsRunsEmit
