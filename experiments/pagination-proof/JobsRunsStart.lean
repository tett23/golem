/- Root ADR 0352: the premise `h0` of `JobsRunsNext.I5_runAtT_inv_steps` for
   golem-typeset's run of a figure, from the indices `besideParagraphs`
   selects and the figure's first id in the table. -/
import JobsRunsNext

namespace JobsRunsStart
open PhysicalPagination JobsSteps JobsRuns PartsFirstIds BesideReuse BesideOwnership BesideProducer CausalFirstIds
  JobsRunsAligned JobsRunsAdvance JobsRunsNext

/-! ### The indices of the run

golem-typeset's `runJob` places the paragraphs `besideParagraphs` selects
after the figure: from the key after it, a key with a value in the table is
taken, a control is passed over, and anything else ends the list.
`besideGo` is its `go`, with the units left as fuel; it is the scan of the
selected keys, so the indices of the run are the keys the owner selects. -/

/-- `go` of `besideParagraphs`, over `fuel` keys from `j`. -/
def besideGo (member control : Nat → Bool) (j : Nat) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    if member j then j :: besideGo member control (j + 1) fuel
    else if control j then besideGo member control (j + 1) fuel
    else []

/-- `besideGo` over the keys with a value is the scan of their classes. -/
theorem besideGo_scan {α : Type} (body : Nat → Option α) (control : Nat → Bool) (j n : Nat) :
    besideGo (fun k => (body k).isSome) control j n = scan j (classes body control j n) := by
  induction n generalizing j with
  | zero => rfl
  | succ n ih =>
    simp only [besideGo, classes, scan, ih]

/-- The indices of the run are the keys the owner selects. -/
theorem besideGo_keys {α : Type} (r : EngineRun α) (t : Nat → Option α) :
    besideGo (fun k => (t k).isSome) (controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1)) = r.keys t :=
  besideGo_scan t _ _ _

/-! ### The figure's first id

The outer scan of `numberComposedFlow` gives each unit before the figure its
contribution (`unitContributions`), and the figure's first id is their sum
from the first id of the flow (`ownerFirst`); `besideFirsts` numbers the
first paragraph beside it from the next id. -/

/-- The figure's first id in the table `t`. -/
def _root_.JobsRunsNext.EngineRun.ownerFirst {α : Type} (r : EngineRun α) (t : Nat → Option α) : Nat :=
  (unitContributions t r.current r.count r.size r.units).foldl Nat.add r.next

/-- `ownerFirst` is what the outer scan gives the figure, whatever its own
    contribution and the units after it. -/
theorem ownerFirst_scan {α : Type} (r : EngineRun α) (t : Nat → Option α) (own : Nat) (rest : List Nat) :
    (scanFirsts (unitContributions t r.current r.count r.size r.units ++ own :: rest) r.next).get?
      (unitContributions t r.current r.count r.size r.units).length = some (r.ownerFirst t) := by
  rw [root_adr0352_i5_scan_firstId _ _ _
    (by simp only [List.length_append, List.length_cons]; exact Nat.lt_add_of_pos_right (Nat.succ_pos _)),
    root_adr0352_i5_firstId_after_prefix]
  rfl

/-- The first key the owner selects has the id after the figure's. -/
theorem first_of_first_key {α : Type} (r : EngineRun α) (t : Nat → Option α) (j : Nat) (after : List Nat)
    (hk : r.keys t = j :: after) : r.first t j = r.ownerFirst t + 1 := by
  have u : NoRepeat ([] ++ j :: after) := by
    rw [List.nil_append, ← hk]; exact root_adr0352_i5_beside_keys_unique _ _
  have sb := (keys_split [] after j u).1
  rw [List.nil_append] at sb
  simp only [EngineRun.first, hk, sb, besideFirst_value, Option.getD_some]
  rfl

/-- The premise `h0` for golem-typeset's run: where the table's keys are
    paragraphs, the indices are those `besideParagraphs` selects and the
    figure's id is its first id in the table, the invariant holds of the
    table, the id after the figure's and the indices. -/
theorem root_adr0352_i5_engine_h0 {α : Type} (r : EngineRun α) (t : Nat → Option α) (positions : List Nat)
    (ident : Nat) (typed : ∀ k, (t k).isSome = true → r.current k = some .paragraph)
    (hpos : positions = besideGo (fun k => (t k).isSome) (controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1)))
    (hid : ident = r.ownerFirst t) : r.Inv t (ident + 1) positions := by
  rw [besideGo_keys] at hpos
  refine ⟨typed, [], by rw [hpos, List.nil_append], ?_⟩
  intro j hj
  cases positions with
  | nil => cases hj
  | cons j' after =>
    cases hj
    rw [first_of_first_key r t j after hpos.symm, hid]

/-- `root_adr0352_i5_engine_runAtT_steps` with `h0` from the table: the
    run's indices are those `besideParagraphs` selects and the figure's id
    is its first id in the table the run starts from. -/
theorem root_adr0352_i5_engine_runAtT_start {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (verses : ∀ region origin t index later c t' s,
      r.Inv t (text c).length (index :: later) →
      base.verses region origin t index later c = .ok (t', s) →
      Counts c s ∧ r.Inv t' (text s).length (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = [])
    (typed : ∀ k, (base.table k).isSome = true → r.current k = some .paragraph)
    (hpos : base.positions =
      besideGo (fun k => (base.table k).isSome) (controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1)))
    (hid : base.ident = r.ownerFirst base.table)
    (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (ha : base.ident = (text c).length + (sourceText base.pre).length)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) :
    ∃ u, runPlacedT (r.runAtT e base) c u ∧ Step c s u.1 u.2 :=
  root_adr0352_i5_engine_runAtT_steps inner hi e r ok base verses controls job c t s ha
    (root_adr0352_i5_engine_h0 r base.table base.positions base.ident typed hpos hid) h

/-- `root_adr0352_i5_engine_runAtT_start` with `idCount`: the figure's id is
    the number of ids placed before it. -/
theorem root_adr0352_i5_engine_runAtT_startN {α : Type} (inner : Inner) (hi : InnerOk inner) (e : Env)
    (r : EngineRun α) (ok : r.Ok) (base : RunAtT (Nat → Option α))
    (verses : ∀ region origin t index later c t' s,
      r.Inv t (idCount c) (index :: later) →
      base.verses region origin t index later c = .ok (t', s) →
      CountsN c s ∧ r.Inv t' (idCount s) (verseSpan (base.beside region origin t) index later).2)
    (controls : ∀ t prior index, sourceText (base.controls t prior index) = [] ∧ sourceFigs (base.controls t prior index) = [])
    (typed : ∀ k, (base.table k).isSome = true → r.current k = some .paragraph)
    (hpos : base.positions =
      besideGo (fun k => (base.table k).isSome) (controlAt r.current) (r.owner + 1) (r.count - (r.owner + 1)))
    (hid : base.ident = r.ownerFirst base.table)
    (job : Nat) (c : St) (t : Nat → Option α) (s : St)
    (ha : base.ident = idCount c + placedCount base.pre)
    (h : runAtT inner e (r.runAtT e base) job c = .ok (t, s)) :
    ∃ u, runPlacedTN (r.runAtT e base) c u ∧ Step c s u.1 u.2 :=
  root_adr0352_i5_engine_runAtT_stepsN inner hi e r ok base verses controls job c t s ha
    (root_adr0352_i5_engine_h0 r base.table base.positions base.ident typed hpos hid) h

end JobsRunsStart
