/- Root ADR 0352: the premise `hb` of `I5_parts_lines` for the breaker of
   golem-typeset's `causalFreeFlow`, from the two-pass numbering of
   `numberComposedFlow` and `besideFirsts`. -/
import PriorUnitCounts
import PartsNumberedOutput

namespace PartsFirstIds
open PhysicalPagination BesideReuse BesideOwnership BesideProducer CausalFirstIds

/-- `numberedLines`: the lines given the ids `first`, `first + 1`, ...,
    keeping their content and the item after each break. -/
def renumber : List (Line × Nat) → Nat → List (Line × Nat)
  | [], _ => []
  | (l, item) :: rest, n => ({ l with id := n }, item) :: renumber rest (n + 1)

theorem renumber_length (ls : List (Line × Nat)) (n : Nat) : (renumber ls n).length = ls.length := by
  induction ls generalizing n with
  | nil => rfl
  | cons head rest ih => rcases head with ⟨_, _⟩; simp [renumber, ih]

theorem renumber_ids (ls : List (Line × Nat)) (n : Nat) :
    lineIds ((renumber ls n).map (·.1)) = ids n (renumber ls n).length := by
  induction ls generalizing n with
  | nil => rfl
  | cons head rest ih =>
    rcases head with ⟨_, _⟩
    show n :: lineIds ((renumber rest (n + 1)).map (·.1)) = n :: ids (n + 1) (renumber rest (n + 1)).length
    rw [ih]

/-- `bUnitFirsts` of a paragraph beside a figure in free alignment: the
    outer scan of `numberComposedFlow` over the units' contributions, the
    owner's including the rows of its paragraphs, then the inner scan of
    `besideFirsts` from the owner's first id plus one over the rows of the
    paragraphs before `target`.  `before ++ target :: after` are the keys
    the owner selects. -/
def besideFirst (body : Nat → Option α) (current : Nat → Option Kind) (count : Nat) (size : α → Nat)
    (units : List (Nat × Option Nat)) (afterUnits : List Nat) (before after : List Nat) (target next : Nat) : Option Nat :=
  besideFromTwoPass (unitContributions body current count size units) afterUnits
    (countsFor before (rowCount size body)) (countsFor after (rowCount size body)) (rowCount size body target) next

/-- The breaker of `parts` in `causalFreeFlow`: at the cursor `at'`, the
    paragraph is composed again from the item `start` (`compose`); the
    composition, joined to the committed lines, replaces the paragraph's
    value (`combine`, `rebuild` after `Map.adjust`); the lines are
    numbered from the paragraph's first id in that rebuilt table plus the
    `before` committed lines (`firstId = bUnitFirsts updated ! index +
    countBefore`).  Later units may change with the cursor (`afterUnits`). -/
def engineBreaker (compose : St → Nat → Nat → List (Line × Nat)) (combine : St → Nat → Nat → α → α)
    (body : Nat → Option α) (current : Nat → Option Kind) (count : Nat) (size : α → Nat)
    (units : List (Nat × Option Nat)) (afterUnits : St → Nat → Nat → List Nat) (before after : List Nat)
    (target next : Nat) : St → Nat → Nat → List (Line × Nat) :=
  fun at' b start =>
    renumber (compose at' b start)
      ((besideFirst (adjustBeside (combine at' b start) target body) current count size units
        (afterUnits at' b start) before after target next).getD 0 + b)

/-- Re-breaking does not move the paragraph's first id: whatever the
    composition at a cursor stores for the paragraph, its first id is the
    one of the table before, so the premise `hb` of `I5_parts_lines` holds
    with that id as `base`. -/
theorem root_adr0352_i5_engine_breaker_hb (compose : St → Nat → Nat → List (Line × Nat))
    (combine : St → Nat → Nat → α → α) (body : Nat → Option α) (current : Nat → Option Kind)
    (count owner : Nat) (size : α → Nat) (units : List (Nat × Option Nat))
    (afterUnits : St → Nat → Nat → List Nat) (before after : List Nat) (target next : Nat)
    (typed : ∀ k, (body k).isSome = true → current k = some .paragraph)
    (figure : current owner = some .figure)
    (earlier : ∀ fixed prior, (fixed, some prior) ∈ units → prior < owner)
    (selected : candidateKeys body current owner count = before ++ target :: after) :
    ∀ a c t,
      lineIds ((engineBreaker compose combine body current count size units afterUnits before after target next a c t).map (·.1)) =
        ids ((besideFirst body current count size units [] before after target next).getD 0 + c)
          (engineBreaker compose combine body current count size units afterUnits before after target next a c t).length := by
  intro a c t
  have same := root_adr0352_i5_two_pass_derived_outer_prefix body current count owner target next size (combine a c t)
    before after [] (afterUnits a c t) units typed figure earlier selected
  simp only [engineBreaker, besideFirst] at same ⊢
  rw [same, renumber_ids]

/-- `I5_parts_lines` for the breaker of `causalFreeFlow`, without the
    premise `hb`: the lines `parts` places are the paragraph's from the
    `before`-th on, numbered from its first id, each once and in order.
    What remains assumed is the ownership of the keys (`typed`, `figure`,
    `earlier`, `selected`) and the empty hold step (`hh`). -/
theorem root_adr0352_i5_engine_parts_lines (env : Env) (region : Region)
    (compose : St → Nat → Nat → List (Line × Nat)) (combine : St → Nat → Nat → α → α)
    (body : Nat → Option α) (current : Nat → Option Kind) (count owner : Nat) (size : α → Nat)
    (units : List (Nat × Option Nat)) (afterUnits : St → Nat → Nat → List Nat) (before after : List Nat)
    (target next : Nat) (items lastWanted : Nat) (follows : St → Bool) (hold : St → St)
    (typed : ∀ k, (body k).isSome = true → current k = some .paragraph)
    (figure : current owner = some .figure)
    (earlier : ∀ fixed prior, (fixed, some prior) ∈ units → prior < owner)
    (selected : candidateKeys body current owner count = before ++ target :: after)
    (hh : ∀ s, Step s (hold s) [] []) :
    ∀ (limit : Option Nat) (k : Keep) (isStart : Bool) (start committed : Nat) (at' : St) (s : St),
    parts env region (engineBreaker compose combine body current count size units afterUnits before after target next)
      items lastWanted follows hold limit k isStart start committed at' = .ok s →
    ∃ n, Step at' s (ids ((besideFirst body current count size units [] before after target next).getD 0 + committed) n) [] :=
  I5_parts_lines env region _ items lastWanted follows hold _
    (root_adr0352_i5_engine_breaker_hb compose combine body current count owner size units afterUnits before after
      target next typed figure earlier selected) hh

end PartsFirstIds
