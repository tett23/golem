import RuleOrder
open RuleOrder
set_option autoImplicit false

/-! Problems in paragraph rule-before, rule-after and heading rules, alone and together. -/
example : firstProblem (ordered ([] : List (Option Nat)) [] []) = none := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [] [(none, none)]) = none := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [] [(some 5, none)]) = some 5 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [] [(none, some 6)]) = some 6 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [] [(some 7, some 8)]) = some 7 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [] [(none, none), (some 9, none)]) = some 9 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [] [(none, some 10), (some 11, none)]) = some 10 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] []) = none := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] [(none, none)]) = none := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] [(some 5, none)]) = some 5 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] [(none, some 6)]) = some 6 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] [(some 7, some 8)]) = some 7 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] [(none, none), (some 9, none)]) = some 9 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [none] [(none, some 10), (some 11, none)]) = some 10 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] []) = some 4 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] [(none, none)]) = some 4 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] [(some 5, none)]) = some 4 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] [(none, some 6)]) = some 4 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] [(some 7, some 8)]) = some 4 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] [(none, none), (some 9, none)]) = some 4 := by decide
example : firstProblem (ordered ([] : List (Option Nat)) [some 4] [(none, some 10), (some 11, none)]) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] []) = none := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] [(none, none)]) = none := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] [(some 5, none)]) = some 5 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] [(none, some 6)]) = some 6 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] [(some 7, some 8)]) = some 7 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] [(none, none), (some 9, none)]) = some 9 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [] [(none, some 10), (some 11, none)]) = some 10 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] []) = none := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] [(none, none)]) = none := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] [(some 5, none)]) = some 5 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] [(none, some 6)]) = some 6 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] [(some 7, some 8)]) = some 7 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] [(none, none), (some 9, none)]) = some 9 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [none] [(none, some 10), (some 11, none)]) = some 10 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] []) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] [(none, none)]) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] [(some 5, none)]) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] [(none, some 6)]) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] [(some 7, some 8)]) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] [(none, none), (some 9, none)]) = some 4 := by decide
example : firstProblem (ordered ([none] : List (Option Nat)) [some 4] [(none, some 10), (some 11, none)]) = some 4 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] []) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] [(none, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] [(some 5, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] [(none, some 6)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] [(some 7, some 8)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] [(none, none), (some 9, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [] [(none, some 10), (some 11, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] []) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] [(none, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] [(some 5, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] [(none, some 6)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] [(some 7, some 8)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] [(none, none), (some 9, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [none] [(none, some 10), (some 11, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] []) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] [(none, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] [(some 5, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] [(none, some 6)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] [(some 7, some 8)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] [(none, none), (some 9, none)]) = some 2 := by decide
example : firstProblem (ordered ([some 2] : List (Option Nat)) [some 4] [(none, some 10), (some 11, none)]) = some 2 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] []) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] [(none, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] [(some 5, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] [(none, some 6)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] [(some 7, some 8)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] [(none, none), (some 9, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [] [(none, some 10), (some 11, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] []) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] [(none, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] [(some 5, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] [(none, some 6)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] [(some 7, some 8)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] [(none, none), (some 9, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [none] [(none, some 10), (some 11, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] []) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] [(none, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] [(some 5, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] [(none, some 6)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] [(some 7, some 8)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] [(none, none), (some 9, none)]) = some 3 := by decide
example : firstProblem (ordered ([none, some 3] : List (Option Nat)) [some 4] [(none, some 10), (some 11, none)]) = some 3 := by decide

example (xs : List (Option Nat)) : firstProblem xs = none ↔ ∀ x, x ∈ xs → x = none :=
  root_adr0352_i5_first_none xs
example (paraBefore paraAfter : List (Option Nat)) (headings : List (Option Nat × Option Nat))
    (h : firstProblem paraBefore ≠ none) :
    firstProblem (ordered paraBefore paraAfter headings) = firstProblem paraBefore :=
  (root_adr0352_i5_order_paragraphs_first paraBefore paraAfter headings).1 h
