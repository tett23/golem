import RuleCheck
namespace RuleOrder
open RuleCheck
set_option autoImplicit false

/-! The order of `ruleChecks` (Golem.LayoutSpec): the rule-before of
    every paragraph style by name, then their rule-after, then the rules
    of the headings by level, each level's rule-before before its
    rule-after; G07001 reports the first problem only. A rule is checked
    by the earlier increment's `RuleCheck.check`, along the line at the
    size of its own style and across the lines at the size of the body. -/

/-- `take 1` of the problems: the first rule that has one. -/
def firstProblem {α : Type} : List (Option α) → Option α
  | [] => none
  | none :: xs => firstProblem xs
  | some a :: _ => some a

/-- The results in the order of `ruleChecks`. -/
def ordered {α : Type} (paraBefore paraAfter : List (Option α)) (headings : List (Option α × Option α)) :
    List (Option α) :=
  paraBefore ++ paraAfter ++ headings.foldr (fun h acc => h.1 :: h.2 :: acc) []

theorem root_adr0352_i5_first_append {α : Type} (xs ys : List (Option α)) :
    firstProblem (xs ++ ys) = (match firstProblem xs with
      | some a => some a
      | none => firstProblem ys) := by
  induction xs with
  | nil => rfl
  | cons x xs ih =>
    cases x with
    | none => simpa [firstProblem] using ih
    | some a => rfl

/-- Nothing is reported exactly when every rule passes. -/
theorem root_adr0352_i5_first_none {α : Type} (xs : List (Option α)) :
    firstProblem xs = none ↔ ∀ x, x ∈ xs → x = none := by
  induction xs with
  | nil => simp [firstProblem]
  | cons x xs ih =>
    cases x with
    | none => simp [firstProblem, ih]
    | some a => simp [firstProblem]

/-- The reported problem is one of the rules' problems. -/
theorem root_adr0352_i5_first_mem {α : Type} (xs : List (Option α)) (a : α) (h : firstProblem xs = some a) :
    some a ∈ xs := by
  induction xs with
  | nil => cases h
  | cons x xs ih =>
    cases x with
    | none => exact List.mem_cons_of_mem _ (ih h)
    | some b =>
      simp only [firstProblem, Option.some.injEq] at h
      subst h
      exact List.mem_cons_self _ _

/-- A heading's rule is reported only when every paragraph rule passes,
    and a paragraph's rule-after only when every rule-before passes. -/
theorem root_adr0352_i5_order_paragraphs_first {α : Type} (paraBefore paraAfter : List (Option α))
    (headings : List (Option α × Option α)) :
    (firstProblem paraBefore ≠ none →
        firstProblem (ordered paraBefore paraAfter headings) = firstProblem paraBefore) ∧
      (firstProblem paraBefore = none → firstProblem paraAfter ≠ none →
        firstProblem (ordered paraBefore paraAfter headings) = firstProblem paraAfter) := by
  unfold ordered
  constructor
  · intro h
    rw [root_adr0352_i5_first_append, root_adr0352_i5_first_append]
    cases e : firstProblem paraBefore with
    | none => exact absurd e h
    | some a => rfl
  · intro h1 h2
    rw [root_adr0352_i5_first_append, root_adr0352_i5_first_append, h1]
    cases e : firstProblem paraAfter with
    | none => exact absurd e h2
    | some a => rfl

/-- Within the headings, a level's rule-before is reported before its
    rule-after, and a lower level before a higher one. -/
theorem root_adr0352_i5_order_heading {α : Type} (b a : Option α) (rest : List (Option α × Option α)) :
    (b ≠ none → firstProblem (ordered [] [] ((b, a) :: rest)) = b) ∧
      (b = none → a ≠ none → firstProblem (ordered [] [] ((b, a) :: rest)) = a) := by
  constructor
  · intro h
    cases b with
    | none => exact absurd rfl h
    | some x => rfl
  · intro h1 h2
    subst h1
    cases a with
    | none => exact absurd rfl h2
    | some x => rfl

end RuleOrder
