import HeadingLines
open HeadingLines
set_option autoImplicit false

/-! The least lines: given, or the default of each level within capacities of 1, 3 and 20. -/
example : headingLines none true 1 0 = 1 := by decide
example : headingLines (some 2) true 1 0 = 2 := by decide
example : headingLines none true 3 0 = 1 := by decide
example : headingLines (some 2) true 3 0 = 2 := by decide
example : headingLines none true 20 0 = 1 := by decide
example : headingLines (some 2) true 20 0 = 2 := by decide
example : headingLines none true 1 1 = 1 := by decide
example : headingLines (some 2) true 1 1 = 2 := by decide
example : headingLines none true 3 1 = 3 := by decide
example : headingLines (some 2) true 3 1 = 2 := by decide
example : headingLines none true 20 1 = 5 := by decide
example : headingLines (some 2) true 20 1 = 2 := by decide
example : headingLines none true 1 2 = 1 := by decide
example : headingLines (some 2) true 1 2 = 2 := by decide
example : headingLines none true 3 2 = 3 := by decide
example : headingLines (some 2) true 3 2 = 2 := by decide
example : headingLines none true 20 2 = 3 := by decide
example : headingLines (some 2) true 20 2 = 2 := by decide
example : headingLines none true 1 3 = 1 := by decide
example : headingLines (some 2) true 1 3 = 2 := by decide
example : headingLines none true 3 3 = 2 := by decide
example : headingLines (some 2) true 3 3 = 2 := by decide
example : headingLines none true 20 3 = 2 := by decide
example : headingLines (some 2) true 20 3 = 2 := by decide
example : headingLines none true 1 4 = 1 := by decide
example : headingLines (some 2) true 1 4 = 2 := by decide
example : headingLines none true 3 4 = 1 := by decide
example : headingLines (some 2) true 3 4 = 2 := by decide
example : headingLines none true 20 4 = 1 := by decide
example : headingLines (some 2) true 20 4 = 2 := by decide
example : headingLines none false 1 0 = 1 := by decide
example : headingLines (some 2) false 1 0 = 2 := by decide
example : headingLines none false 3 0 = 1 := by decide
example : headingLines (some 2) false 3 0 = 2 := by decide
example : headingLines none false 20 0 = 1 := by decide
example : headingLines (some 2) false 20 0 = 2 := by decide
example : headingLines none false 1 1 = 1 := by decide
example : headingLines (some 2) false 1 1 = 2 := by decide
example : headingLines none false 3 1 = 3 := by decide
example : headingLines (some 2) false 3 1 = 2 := by decide
example : headingLines none false 20 1 = 6 := by decide
example : headingLines (some 2) false 20 1 = 2 := by decide
example : headingLines none false 1 2 = 1 := by decide
example : headingLines (some 2) false 1 2 = 2 := by decide
example : headingLines none false 3 2 = 3 := by decide
example : headingLines (some 2) false 3 2 = 2 := by decide
example : headingLines none false 20 2 = 4 := by decide
example : headingLines (some 2) false 20 2 = 2 := by decide
example : headingLines none false 1 3 = 1 := by decide
example : headingLines (some 2) false 1 3 = 2 := by decide
example : headingLines none false 3 3 = 2 := by decide
example : headingLines (some 2) false 3 3 = 2 := by decide
example : headingLines none false 20 3 = 2 := by decide
example : headingLines (some 2) false 20 3 = 2 := by decide
example : headingLines none false 1 4 = 1 := by decide
example : headingLines (some 2) false 1 4 = 2 := by decide
example : headingLines none false 3 4 = 1 := by decide
example : headingLines (some 2) false 3 4 = 2 := by decide
example : headingLines none false 20 4 = 1 := by decide
example : headingLines (some 2) false 20 4 = 2 := by decide

/-! Blocks at a paragraph style's pitch: smaller and larger than the grid's, one and several lines. -/
example : count 10 15 6 10 1 1 = 1 := by decide
example : count 10 15 6 10 1 3 = 3 := by decide
example : count 10 15 6 10 2 1 = 2 := by decide
example : count 10 15 6 10 2 3 = 3 := by decide
example : count 10 15 6 10 4 1 = 3 := by decide
example : count 10 15 6 10 4 3 = 3 := by decide
example : count 10 15 6 15 1 1 = 2 := by decide
example : count 10 15 6 15 1 3 = 3 := by decide
example : count 10 15 6 15 2 1 = 2 := by decide
example : count 10 15 6 15 2 3 = 3 := by decide
example : count 10 15 6 15 4 1 = 3 := by decide
example : count 10 15 6 15 4 3 = 3 := by decide
example : count 10 15 15 10 1 1 = 1 := by decide
example : count 10 15 15 10 1 3 = 3 := by decide
example : count 10 15 15 10 2 1 = 2 := by decide
example : count 10 15 15 10 2 3 = 3 := by decide
example : count 10 15 15 10 4 1 = 4 := by decide
example : count 10 15 15 10 4 3 = 4 := by decide
example : count 10 15 15 15 1 1 = 2 := by decide
example : count 10 15 15 15 1 3 = 3 := by decide
example : count 10 15 15 15 2 1 = 3 := by decide
example : count 10 15 15 15 2 3 = 3 := by decide
example : count 10 15 15 15 4 1 = 5 := by decide
example : count 10 15 15 15 4 3 = 5 := by decide
example : count 10 15 21 10 1 1 = 1 := by decide
example : count 10 15 21 10 1 3 = 3 := by decide
example : count 10 15 21 10 2 1 = 3 := by decide
example : count 10 15 21 10 2 3 = 3 := by decide
example : count 10 15 21 10 4 1 = 6 := by decide
example : count 10 15 21 10 4 3 = 6 := by decide
example : count 10 15 21 15 1 1 = 2 := by decide
example : count 10 15 21 15 1 3 = 3 := by decide
example : count 10 15 21 15 2 1 = 3 := by decide
example : count 10 15 21 15 2 3 = 3 := by decide
example : count 10 15 21 15 4 1 = 6 := by decide
example : count 10 15 21 15 4 3 = 6 := by decide
example : count 4 6 6 4 1 1 = 1 := by decide
example : count 4 6 6 4 1 3 = 3 := by decide
example : count 4 6 6 4 2 1 = 2 := by decide
example : count 4 6 6 4 2 3 = 3 := by decide
example : count 4 6 6 4 4 1 = 4 := by decide
example : count 4 6 6 4 4 3 = 4 := by decide
example : count 4 6 6 9 1 1 = 2 := by decide
example : count 4 6 6 9 1 3 = 3 := by decide
example : count 4 6 6 9 2 1 = 3 := by decide
example : count 4 6 6 9 2 3 = 3 := by decide
example : count 4 6 6 9 4 1 = 5 := by decide
example : count 4 6 6 9 4 3 = 5 := by decide
example : count 4 6 15 4 1 1 = 1 := by decide
example : count 4 6 15 4 1 3 = 3 := by decide
example : count 4 6 15 4 2 1 = 4 := by decide
example : count 4 6 15 4 2 3 = 4 := by decide
example : count 4 6 15 4 4 1 = 9 := by decide
example : count 4 6 15 4 4 3 = 9 := by decide
example : count 4 6 15 9 1 1 = 2 := by decide
example : count 4 6 15 9 1 3 = 3 := by decide
example : count 4 6 15 9 2 1 = 5 := by decide
example : count 4 6 15 9 2 3 = 5 := by decide
example : count 4 6 15 9 4 1 = 10 := by decide
example : count 4 6 15 9 4 3 = 10 := by decide
example : count 4 6 21 4 1 1 = 1 := by decide
example : count 4 6 21 4 1 3 = 3 := by decide
example : count 4 6 21 4 2 1 = 5 := by decide
example : count 4 6 21 4 2 3 = 5 := by decide
example : count 4 6 21 4 4 1 = 12 := by decide
example : count 4 6 21 4 4 3 = 12 := by decide
example : count 4 6 21 9 1 1 = 2 := by decide
example : count 4 6 21 9 1 3 = 3 := by decide
example : count 4 6 21 9 2 1 = 6 := by decide
example : count 4 6 21 9 2 3 = 6 := by decide
example : count 4 6 21 9 4 1 = 13 := by decide
example : count 4 6 21 9 4 3 = 13 := by decide
example : offset .start 10 15 21 15 2 1 = 0 := by decide
example : offset .start 10 15 6 10 1 3 = 0 := by decide
example : offset .start 4 6 15 9 4 1 = 0 := by decide
example : offset .center 10 15 21 15 2 1 = 2 := by decide
example : offset .center 10 15 6 10 1 3 = 15 := by decide
example : offset .center 4 6 15 9 4 1 = 2 := by decide
example : offset .finish 10 15 21 15 2 1 = 4 := by decide
example : offset .finish 10 15 6 10 1 3 = 30 := by decide
example : offset .finish 4 6 15 9 4 1 = 4 := by decide

example (level : Nat) : headingDefault true level ≤ headingDefault false level :=
  root_adr0352_i5_default_ja_fewer level
example (ja : Bool) (level : Nat) :
    1 ≤ headingDefault ja level ∧ headingDefault ja level ≤ 6 ∧
      headingDefault ja (level + 1) ≤ headingDefault ja level ∨ level = 0 :=
  root_adr0352_i5_default_range ja level
example (ja : Bool) (capacity level : Nat) (hc : 1 ≤ capacity) :
    1 ≤ headingLines none ja capacity level ∧ headingLines none ja capacity level ≤ capacity :=
  root_adr0352_i5_lines_default ja capacity level hc
example (l : Nat) (ja : Bool) (capacity level : Nat) : headingLines (some l) ja capacity level = l :=
  root_adr0352_i5_lines_given l ja capacity level
example (fs p hp s m least : Nat) : least ≤ count fs p hp s m least :=
  root_adr0352_i5_count_least fs p hp s m least
example (fs p hp s m least : Nat) (hp' : 0 < p) (hl : 1 ≤ least) :
    extent hp s m ≤ area fs p (count fs p hp s m least) :=
  root_adr0352_i5_count_holds fs p hp s m least hp' hl
example (fs p hp s m least : Nat) (hp' : 0 < p) (hl : 1 ≤ least) (hn : least < count fs p hp s m least) :
    area fs p (count fs p hp s m least - 1) < extent hp s m :=
  root_adr0352_i5_count_fewest fs p hp s m least hp' hl hn
example (align : Align) (fs p hp s m least : Nat) (hp' : 0 < p) (hl : 1 ≤ least) :
    offset align fs p hp s m least + extent hp s m ≤ area fs p (count fs p hp s m least) :=
  root_adr0352_i5_heading_offset_inside align fs p hp s m least hp' hl
