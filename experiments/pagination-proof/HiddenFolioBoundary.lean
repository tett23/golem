import HiddenFolio
open HiddenFolio PageArea
set_option autoImplicit false

/-! Centre lines on both pages, columns just touching, just overlapping and clear, and lists of areas. -/
example : centre false 200 0 1 = 0 := by decide
example : centre false 200 5 1 = 5 := by decide
example : centre false 200 30 1 = 30 := by decide
example : centre false 200 0 2 = 200 := by decide
example : centre false 200 5 2 = 195 := by decide
example : centre false 200 30 2 = 170 := by decide
example : centre false 200 0 3 = 0 := by decide
example : centre false 200 5 3 = 5 := by decide
example : centre false 200 30 3 = 30 := by decide
example : centre true 200 0 1 = 200 := by decide
example : centre true 200 5 1 = 195 := by decide
example : centre true 200 30 1 = 170 := by decide
example : centre true 200 0 2 = 0 := by decide
example : centre true 200 5 2 = 5 := by decide
example : centre true 200 30 2 = 30 := by decide
example : centre true 200 0 3 = 200 := by decide
example : centre true 200 5 3 = 195 := by decide
example : centre true 200 30 3 = 170 := by decide
example : overlaps 10 0 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 10 0 ⟨11, 0, 50, 9⟩ = false := by decide
example : overlaps 10 0 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 10 0 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 10 0 ⟨130, 0, 59, 9⟩ = false := by decide
example : overlaps 10 0 ⟨130, 0, 60, 9⟩ = false := by decide
example : overlaps 10 0 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 10 0 ⟨0, 0, 9, 9⟩ = false := by decide
example : overlaps 10 0 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 10 1 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 10 1 ⟨11, 0, 50, 9⟩ = false := by decide
example : overlaps 10 1 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 10 1 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 10 1 ⟨130, 0, 59, 9⟩ = false := by decide
example : overlaps 10 1 ⟨130, 0, 60, 9⟩ = false := by decide
example : overlaps 10 1 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 10 1 ⟨0, 0, 9, 9⟩ = false := by decide
example : overlaps 10 1 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 10 4 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 10 4 ⟨11, 0, 50, 9⟩ = true := by decide
example : overlaps 10 4 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 10 4 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 10 4 ⟨130, 0, 59, 9⟩ = false := by decide
example : overlaps 10 4 ⟨130, 0, 60, 9⟩ = false := by decide
example : overlaps 10 4 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 10 4 ⟨0, 0, 9, 9⟩ = true := by decide
example : overlaps 10 4 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 10 5 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 10 5 ⟨11, 0, 50, 9⟩ = true := by decide
example : overlaps 10 5 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 10 5 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 10 5 ⟨130, 0, 59, 9⟩ = false := by decide
example : overlaps 10 5 ⟨130, 0, 60, 9⟩ = false := by decide
example : overlaps 10 5 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 10 5 ⟨0, 0, 9, 9⟩ = true := by decide
example : overlaps 10 5 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 190 0 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 190 0 ⟨11, 0, 50, 9⟩ = false := by decide
example : overlaps 190 0 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 190 0 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 190 0 ⟨130, 0, 59, 9⟩ = false := by decide
example : overlaps 190 0 ⟨130, 0, 60, 9⟩ = false := by decide
example : overlaps 190 0 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 190 0 ⟨0, 0, 9, 9⟩ = false := by decide
example : overlaps 190 0 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 190 1 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 190 1 ⟨11, 0, 50, 9⟩ = false := by decide
example : overlaps 190 1 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 190 1 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 190 1 ⟨130, 0, 59, 9⟩ = false := by decide
example : overlaps 190 1 ⟨130, 0, 60, 9⟩ = false := by decide
example : overlaps 190 1 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 190 1 ⟨0, 0, 9, 9⟩ = false := by decide
example : overlaps 190 1 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 190 4 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 190 4 ⟨11, 0, 50, 9⟩ = false := by decide
example : overlaps 190 4 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 190 4 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 190 4 ⟨130, 0, 59, 9⟩ = true := by decide
example : overlaps 190 4 ⟨130, 0, 60, 9⟩ = true := by decide
example : overlaps 190 4 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 190 4 ⟨0, 0, 9, 9⟩ = false := by decide
example : overlaps 190 4 ⟨-3, 0, 5, 9⟩ = false := by decide
example : overlaps 190 5 ⟨12, 0, 50, 9⟩ = false := by decide
example : overlaps 190 5 ⟨11, 0, 50, 9⟩ = false := by decide
example : overlaps 190 5 ⟨13, 0, 50, 9⟩ = false := by decide
example : overlaps 190 5 ⟨130, 0, 58, 9⟩ = false := by decide
example : overlaps 190 5 ⟨130, 0, 59, 9⟩ = true := by decide
example : overlaps 190 5 ⟨130, 0, 60, 9⟩ = true := by decide
example : overlaps 190 5 ⟨0, 0, 8, 9⟩ = false := by decide
example : overlaps 190 5 ⟨0, 0, 9, 9⟩ = false := by decide
example : overlaps 190 5 ⟨-3, 0, 5, 9⟩ = false := by decide
example : clear false 200 4 5 [] = true := by decide
example : clear false 200 4 5 [(1, [⟨20, 0, 100, 9⟩]), (2, [⟨80, 0, 100, 9⟩])] = true := by decide
example : clear false 200 4 5 [(1, [⟨8, 0, 100, 9⟩]), (2, [⟨92, 0, 100, 9⟩])] = true := by decide
example : clear false 200 4 5 [(1, [⟨30, 0, 100, 9⟩, ⟨135, 0, 60, 9⟩]), (2, [⟨70, 0, 100, 9⟩])] = true := by decide
example : clear false 200 10 5 [] = true := by decide
example : clear false 200 10 5 [(1, [⟨20, 0, 100, 9⟩]), (2, [⟨80, 0, 100, 9⟩])] = true := by decide
example : clear false 200 10 5 [(1, [⟨8, 0, 100, 9⟩]), (2, [⟨92, 0, 100, 9⟩])] = false := by decide
example : clear false 200 10 5 [(1, [⟨30, 0, 100, 9⟩, ⟨135, 0, 60, 9⟩]), (2, [⟨70, 0, 100, 9⟩])] = true := by decide
example : clear false 200 4 20 [] = true := by decide
example : clear false 200 4 20 [(1, [⟨20, 0, 100, 9⟩]), (2, [⟨80, 0, 100, 9⟩])] = false := by decide
example : clear false 200 4 20 [(1, [⟨8, 0, 100, 9⟩]), (2, [⟨92, 0, 100, 9⟩])] = false := by decide
example : clear false 200 4 20 [(1, [⟨30, 0, 100, 9⟩, ⟨135, 0, 60, 9⟩]), (2, [⟨70, 0, 100, 9⟩])] = true := by decide
example : clear true 200 4 5 [] = true := by decide
example : clear true 200 4 5 [(1, [⟨20, 0, 100, 9⟩]), (2, [⟨80, 0, 100, 9⟩])] = true := by decide
example : clear true 200 4 5 [(1, [⟨8, 0, 100, 9⟩]), (2, [⟨92, 0, 100, 9⟩])] = true := by decide
example : clear true 200 4 5 [(1, [⟨30, 0, 100, 9⟩, ⟨135, 0, 60, 9⟩]), (2, [⟨70, 0, 100, 9⟩])] = false := by decide
example : clear true 200 10 5 [] = true := by decide
example : clear true 200 10 5 [(1, [⟨20, 0, 100, 9⟩]), (2, [⟨80, 0, 100, 9⟩])] = true := by decide
example : clear true 200 10 5 [(1, [⟨8, 0, 100, 9⟩]), (2, [⟨92, 0, 100, 9⟩])] = true := by decide
example : clear true 200 10 5 [(1, [⟨30, 0, 100, 9⟩, ⟨135, 0, 60, 9⟩]), (2, [⟨70, 0, 100, 9⟩])] = false := by decide
example : clear true 200 4 20 [] = true := by decide
example : clear true 200 4 20 [(1, [⟨20, 0, 100, 9⟩]), (2, [⟨80, 0, 100, 9⟩])] = true := by decide
example : clear true 200 4 20 [(1, [⟨8, 0, 100, 9⟩]), (2, [⟨92, 0, 100, 9⟩])] = true := by decide
example : clear true 200 4 20 [(1, [⟨30, 0, 100, 9⟩, ⟨135, 0, 60, 9⟩]), (2, [⟨70, 0, 100, 9⟩])] = false := by decide

example (bindingRight : Bool) (pw size gutter : Nat) (r1 r2 : Rect) (hm : r1.x + r2.x + r1.w = pw) (hw : r1.w = r2.w) :
    overlaps (centre bindingRight pw gutter 1) size r1 = overlaps (centre bindingRight pw gutter 2) size r2 :=
  root_adr0352_i5_overlap_mirror bindingRight pw size gutter r1 r2 hm hw
example (bindingRight : Bool) (pw gutter : Nat) :
    centre bindingRight pw gutter 1 + centre bindingRight pw gutter 2 = pw :=
  (root_adr0352_i5_centre_gutter bindingRight pw gutter 1).2.2
