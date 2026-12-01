import RuleCheck
open RuleCheck
set_option autoImplicit false

/-! Rules inside, at and over the trim margins and half the gap, kept in or free of the column. -/
example : check 100 10 20 6 8 false false (0) 100 0 = none := by decide
example : check 100 10 20 6 8 false false (0) 100 6 = none := by decide
example : check 100 10 20 6 8 false false (0) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (-4) 104 0 = none := by decide
example : check 100 10 20 6 8 false false (-4) 104 6 = none := by decide
example : check 100 10 20 6 8 false false (-4) 104 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (-5) 105 0 = none := by decide
example : check 100 10 20 6 8 false false (-5) 105 6 = none := by decide
example : check 100 10 20 6 8 false false (-5) 105 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (-10) 100 0 = none := by decide
example : check 100 10 20 6 8 false false (-10) 100 6 = none := by decide
example : check 100 10 20 6 8 false false (-10) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (-11) 100 0 = some .trim := by decide
example : check 100 10 20 6 8 false false (-11) 100 6 = some .trim := by decide
example : check 100 10 20 6 8 false false (-11) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (0) 104 0 = none := by decide
example : check 100 10 20 6 8 false false (0) 104 6 = none := by decide
example : check 100 10 20 6 8 false false (0) 104 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (0) 105 0 = none := by decide
example : check 100 10 20 6 8 false false (0) 105 6 = none := by decide
example : check 100 10 20 6 8 false false (0) 105 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (0) 120 0 = none := by decide
example : check 100 10 20 6 8 false false (0) 120 6 = none := by decide
example : check 100 10 20 6 8 false false (0) 120 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (0) 121 0 = some .trim := by decide
example : check 100 10 20 6 8 false false (0) 121 6 = some .trim := by decide
example : check 100 10 20 6 8 false false (0) 121 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (20) 30 0 = none := by decide
example : check 100 10 20 6 8 false false (20) 30 6 = none := by decide
example : check 100 10 20 6 8 false false (20) 30 7 = some .trim := by decide
example : check 100 10 20 6 8 false false (-4) 108 0 = none := by decide
example : check 100 10 20 6 8 false false (-4) 108 6 = none := by decide
example : check 100 10 20 6 8 false false (-4) 108 7 = some .trim := by decide
example : check 100 10 20 6 8 false true (0) 100 0 = none := by decide
example : check 100 10 20 6 8 false true (0) 100 6 = none := by decide
example : check 100 10 20 6 8 false true (0) 100 7 = none := by decide
example : check 100 10 20 6 8 false true (-4) 104 0 = none := by decide
example : check 100 10 20 6 8 false true (-4) 104 6 = none := by decide
example : check 100 10 20 6 8 false true (-4) 104 7 = none := by decide
example : check 100 10 20 6 8 false true (-5) 105 0 = none := by decide
example : check 100 10 20 6 8 false true (-5) 105 6 = none := by decide
example : check 100 10 20 6 8 false true (-5) 105 7 = none := by decide
example : check 100 10 20 6 8 false true (-10) 100 0 = none := by decide
example : check 100 10 20 6 8 false true (-10) 100 6 = none := by decide
example : check 100 10 20 6 8 false true (-10) 100 7 = none := by decide
example : check 100 10 20 6 8 false true (-11) 100 0 = some .trim := by decide
example : check 100 10 20 6 8 false true (-11) 100 6 = some .trim := by decide
example : check 100 10 20 6 8 false true (-11) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 false true (0) 104 0 = none := by decide
example : check 100 10 20 6 8 false true (0) 104 6 = none := by decide
example : check 100 10 20 6 8 false true (0) 104 7 = none := by decide
example : check 100 10 20 6 8 false true (0) 105 0 = none := by decide
example : check 100 10 20 6 8 false true (0) 105 6 = none := by decide
example : check 100 10 20 6 8 false true (0) 105 7 = none := by decide
example : check 100 10 20 6 8 false true (0) 120 0 = none := by decide
example : check 100 10 20 6 8 false true (0) 120 6 = none := by decide
example : check 100 10 20 6 8 false true (0) 120 7 = none := by decide
example : check 100 10 20 6 8 false true (0) 121 0 = some .trim := by decide
example : check 100 10 20 6 8 false true (0) 121 6 = some .trim := by decide
example : check 100 10 20 6 8 false true (0) 121 7 = some .trim := by decide
example : check 100 10 20 6 8 false true (20) 30 0 = none := by decide
example : check 100 10 20 6 8 false true (20) 30 6 = none := by decide
example : check 100 10 20 6 8 false true (20) 30 7 = none := by decide
example : check 100 10 20 6 8 false true (-4) 108 0 = none := by decide
example : check 100 10 20 6 8 false true (-4) 108 6 = none := by decide
example : check 100 10 20 6 8 false true (-4) 108 7 = none := by decide
example : check 100 10 20 6 8 true false (0) 100 0 = none := by decide
example : check 100 10 20 6 8 true false (0) 100 6 = none := by decide
example : check 100 10 20 6 8 true false (0) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (-4) 104 0 = none := by decide
example : check 100 10 20 6 8 true false (-4) 104 6 = none := by decide
example : check 100 10 20 6 8 true false (-4) 104 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (-5) 105 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (-5) 105 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (-5) 105 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (-10) 100 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (-10) 100 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (-10) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (-11) 100 0 = some .trim := by decide
example : check 100 10 20 6 8 true false (-11) 100 6 = some .trim := by decide
example : check 100 10 20 6 8 true false (-11) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (0) 104 0 = none := by decide
example : check 100 10 20 6 8 true false (0) 104 6 = none := by decide
example : check 100 10 20 6 8 true false (0) 104 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (0) 105 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (0) 105 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (0) 105 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (0) 120 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (0) 120 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true false (0) 120 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (0) 121 0 = some .trim := by decide
example : check 100 10 20 6 8 true false (0) 121 6 = some .trim := by decide
example : check 100 10 20 6 8 true false (0) 121 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (20) 30 0 = none := by decide
example : check 100 10 20 6 8 true false (20) 30 6 = none := by decide
example : check 100 10 20 6 8 true false (20) 30 7 = some .trim := by decide
example : check 100 10 20 6 8 true false (-4) 108 0 = none := by decide
example : check 100 10 20 6 8 true false (-4) 108 6 = none := by decide
example : check 100 10 20 6 8 true false (-4) 108 7 = some .trim := by decide
example : check 100 10 20 6 8 true true (0) 100 0 = none := by decide
example : check 100 10 20 6 8 true true (0) 100 6 = none := by decide
example : check 100 10 20 6 8 true true (0) 100 7 = none := by decide
example : check 100 10 20 6 8 true true (-4) 104 0 = none := by decide
example : check 100 10 20 6 8 true true (-4) 104 6 = none := by decide
example : check 100 10 20 6 8 true true (-4) 104 7 = none := by decide
example : check 100 10 20 6 8 true true (-5) 105 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (-5) 105 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (-5) 105 7 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (-10) 100 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (-10) 100 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (-10) 100 7 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (-11) 100 0 = some .trim := by decide
example : check 100 10 20 6 8 true true (-11) 100 6 = some .trim := by decide
example : check 100 10 20 6 8 true true (-11) 100 7 = some .trim := by decide
example : check 100 10 20 6 8 true true (0) 104 0 = none := by decide
example : check 100 10 20 6 8 true true (0) 104 6 = none := by decide
example : check 100 10 20 6 8 true true (0) 104 7 = none := by decide
example : check 100 10 20 6 8 true true (0) 105 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (0) 105 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (0) 105 7 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (0) 120 0 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (0) 120 6 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (0) 120 7 = some .halfGap := by decide
example : check 100 10 20 6 8 true true (0) 121 0 = some .trim := by decide
example : check 100 10 20 6 8 true true (0) 121 6 = some .trim := by decide
example : check 100 10 20 6 8 true true (0) 121 7 = some .trim := by decide
example : check 100 10 20 6 8 true true (20) 30 0 = none := by decide
example : check 100 10 20 6 8 true true (20) 30 6 = none := by decide
example : check 100 10 20 6 8 true true (20) 30 7 = none := by decide
example : check 100 10 20 6 8 true true (-4) 108 0 = none := by decide
example : check 100 10 20 6 8 true true (-4) 108 6 = none := by decide
example : check 100 10 20 6 8 true true (-4) 108 7 = none := by decide
example : lengthOf 100 (0) none none = (100) := by decide
example : lengthOf 100 (-3) none none = (103) := by decide
example : lengthOf 100 (12) none none = (88) := by decide
example : lengthOf 100 (0) none (some 5) = (95) := by decide
example : lengthOf 100 (-3) none (some 5) = (98) := by decide
example : lengthOf 100 (12) none (some 5) = (83) := by decide
example : lengthOf 100 (0) none (some (-7)) = (107) := by decide
example : lengthOf 100 (-3) none (some (-7)) = (110) := by decide
example : lengthOf 100 (12) none (some (-7)) = (95) := by decide
example : lengthOf 100 (0) (some 30) none = (30) := by decide
example : lengthOf 100 (-3) (some 30) none = (30) := by decide
example : lengthOf 100 (12) (some 30) none = (30) := by decide
example : lengthOf 100 (0) (some 30) (some 5) = (30) := by decide
example : lengthOf 100 (-3) (some 30) (some 5) = (30) := by decide
example : lengthOf 100 (12) (some 30) (some 5) = (30) := by decide

example (measure startRoom endRoom room gap : Int) (keepIn : Bool) (start len across : Int)
    (h : check measure startRoom endRoom room gap true keepIn start len across = none) :
    2 * (-start) ≤ gap ∧ 2 * (start + len - measure) ≤ gap :=
  root_adr0352_i5_rule_half_gap measure startRoom endRoom room gap keepIn start len across h
example (measure start : Int) (endIndent : Option Int) :
    start + lengthOf measure start none endIndent = measure - endIndent.getD 0 :=
  (root_adr0352_i5_rule_default_length measure start endIndent).1
