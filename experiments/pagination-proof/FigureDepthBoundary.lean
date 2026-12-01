import FigureDepth
open FigureDepth ExclusionGeometry
set_option autoImplicit false

/-! The image across the lines: exact and rounded-down ratios, and zero widths. -/
example : across 0 1 1 = 0 := by decide
example : across 0 2 3 = 0 := by decide
example : across 0 3 2 = 0 := by decide
example : across 0 5 7 = 0 := by decide
example : across 1 1 1 = 1 := by decide
example : across 1 2 3 = 0 := by decide
example : across 1 3 2 = 1 := by decide
example : across 1 5 7 = 0 := by decide
example : across 7 1 1 = 7 := by decide
example : across 7 2 3 = 4 := by decide
example : across 7 3 2 = 10 := by decide
example : across 7 5 7 = 5 := by decide
example : across 30 1 1 = 30 := by decide
example : across 30 2 3 = 20 := by decide
example : across 30 3 2 = 45 := by decide
example : across 30 5 7 = 21 := by decide

/-! The depth: no caption, one row, several rows; images exactly on a grid line and just over one. -/
example : depth 3 0 0 4 2 = 0 := by decide
example : depth 3 0 1 4 2 = 2 := by decide
example : depth 3 0 1 0 0 = 0 := by decide
example : depth 3 0 3 4 2 = 10 := by decide
example : depth 3 0 3 0 0 = 0 := by decide
example : depth 3 1 0 4 2 = 1 := by decide
example : depth 3 1 1 4 2 = 5 := by decide
example : depth 3 1 1 0 0 = 3 := by decide
example : depth 3 1 3 4 2 = 13 := by decide
example : depth 3 1 3 0 0 = 3 := by decide
example : depth 3 3 0 4 2 = 3 := by decide
example : depth 3 3 1 4 2 = 5 := by decide
example : depth 3 3 1 0 0 = 3 := by decide
example : depth 3 3 3 4 2 = 13 := by decide
example : depth 3 3 3 0 0 = 3 := by decide
example : depth 3 4 0 4 2 = 4 := by decide
example : depth 3 4 1 4 2 = 8 := by decide
example : depth 3 4 1 0 0 = 6 := by decide
example : depth 3 4 3 4 2 = 16 := by decide
example : depth 3 4 3 0 0 = 6 := by decide
example : depth 3 6 0 4 2 = 6 := by decide
example : depth 3 6 1 4 2 = 8 := by decide
example : depth 3 6 1 0 0 = 6 := by decide
example : depth 3 6 3 4 2 = 16 := by decide
example : depth 3 6 3 0 0 = 6 := by decide
example : depth 5 0 0 4 2 = 0 := by decide
example : depth 5 0 1 4 2 = 2 := by decide
example : depth 5 0 1 0 0 = 0 := by decide
example : depth 5 0 3 4 2 = 10 := by decide
example : depth 5 0 3 0 0 = 0 := by decide
example : depth 5 1 0 4 2 = 1 := by decide
example : depth 5 1 1 4 2 = 7 := by decide
example : depth 5 1 1 0 0 = 5 := by decide
example : depth 5 1 3 4 2 = 15 := by decide
example : depth 5 1 3 0 0 = 5 := by decide
example : depth 5 5 0 4 2 = 5 := by decide
example : depth 5 5 1 4 2 = 7 := by decide
example : depth 5 5 1 0 0 = 5 := by decide
example : depth 5 5 3 4 2 = 15 := by decide
example : depth 5 5 3 0 0 = 5 := by decide
example : depth 5 6 0 4 2 = 6 := by decide
example : depth 5 6 1 4 2 = 12 := by decide
example : depth 5 6 1 0 0 = 10 := by decide
example : depth 5 6 3 4 2 = 20 := by decide
example : depth 5 6 3 0 0 = 10 := by decide
example : depth 5 10 0 4 2 = 10 := by decide
example : depth 5 10 1 4 2 = 12 := by decide
example : depth 5 10 1 0 0 = 10 := by decide
example : depth 5 10 3 4 2 = 20 := by decide
example : depth 5 10 3 0 0 = 10 := by decide

/-! The exclusion lines with the gap. -/
example : areaLines 3 (exclusionLength 3 1 0 4 2 0) = 1 := by decide
example : areaLines 3 (exclusionLength 3 1 0 4 2 1) = 1 := by decide
example : areaLines 3 (exclusionLength 3 1 0 4 2 3) = 2 := by decide
example : areaLines 3 (exclusionLength 3 1 2 4 2 0) = 3 := by decide
example : areaLines 3 (exclusionLength 3 1 2 4 2 1) = 4 := by decide
example : areaLines 3 (exclusionLength 3 1 2 4 2 3) = 4 := by decide
example : areaLines 3 (exclusionLength 3 4 0 4 2 0) = 2 := by decide
example : areaLines 3 (exclusionLength 3 4 0 4 2 1) = 2 := by decide
example : areaLines 3 (exclusionLength 3 4 0 4 2 3) = 3 := by decide
example : areaLines 3 (exclusionLength 3 4 2 4 2 0) = 4 := by decide
example : areaLines 3 (exclusionLength 3 4 2 4 2 1) = 5 := by decide
example : areaLines 3 (exclusionLength 3 4 2 4 2 3) = 5 := by decide
example : areaLines 5 (exclusionLength 5 1 0 4 2 0) = 1 := by decide
example : areaLines 5 (exclusionLength 5 1 0 4 2 1) = 1 := by decide
example : areaLines 5 (exclusionLength 5 1 0 4 2 5) = 2 := by decide
example : areaLines 5 (exclusionLength 5 1 2 4 2 0) = 3 := by decide
example : areaLines 5 (exclusionLength 5 1 2 4 2 1) = 3 := by decide
example : areaLines 5 (exclusionLength 5 1 2 4 2 5) = 4 := by decide
example : areaLines 5 (exclusionLength 5 6 0 4 2 0) = 2 := by decide
example : areaLines 5 (exclusionLength 5 6 0 4 2 1) = 2 := by decide
example : areaLines 5 (exclusionLength 5 6 0 4 2 5) = 3 := by decide
example : areaLines 5 (exclusionLength 5 6 2 4 2 0) = 4 := by decide
example : areaLines 5 (exclusionLength 5 6 2 4 2 1) = 4 := by decide
example : areaLines 5 (exclusionLength 5 6 2 4 2 5) = 5 := by decide

example (along num den : Nat) (hd : 0 < den) :
    across along num den * den ≤ along * num ∧ along * num < (across along num den + 1) * den :=
  root_adr0352_i5_across_floor along num den hd
example (pitch across : Nat) (hp : 0 < pitch) :
    across ≤ imageLines pitch across * pitch ∧ imageLines pitch across * pitch < across + pitch :=
  root_adr0352_i5_image_lines pitch across hp
example (pitch across n cp cs : Nat) (hp : 0 < pitch) :
    across ≤ depth pitch across n cp cs ∧ (0 < n → across + cs ≤ depth pitch across n cp cs) :=
  root_adr0352_i5_depth_holds pitch across n cp cs hp
example (pitch across n n' cp cs : Nat) (hp : 0 < pitch) (hn : n ≤ n') :
    depth pitch across n cp cs ≤ depth pitch across n' cp cs :=
  root_adr0352_i5_depth_caption_mono pitch across n n' cp cs hp hn
example (pitch across n cp cs gap : Nat) (hp : 0 < pitch) :
    imageLines pitch across ≤ areaLines pitch (exclusionLength pitch across n cp cs gap) :=
  root_adr0352_i5_exclusion_holds_image pitch across n cp cs gap hp
