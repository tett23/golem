import PageArea
open PageArea
set_option autoImplicit false

/-! Type areas: horizontal and vertical, facing and single pages, one and three columns, one line, a pitch below the font size, overflows. -/
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.gutter (20)) 2 = ⟨170, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) = true := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2 = ⟨170, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (15) 91 186 false (.gutter (20)) 1 = ⟨20, 99, 91, 186⟩ ∧ areaOn 200 300 (15) 91 186 false (.gutter (20)) 2 = ⟨89, 99, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 186 false (.gutter (20)) 1) 91 0 1 = [⟨20, 99, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 186 false (.gutter (20)) 2) 91 0 1 = [⟨89, 99, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 91 186 false (.gutter (20)) 1) (areaOn 200 300 (15) 91 186 false (.gutter (20)) 2) = true := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (-5) 91 186 false (.gutter (20)) 1 = ⟨20, 119, 91, 186⟩ ∧ areaOn 200 300 (-5) 91 186 false (.gutter (20)) 2 = ⟨89, 119, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 186 false (.gutter (20)) 1) 91 0 1 = [⟨20, 119, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 186 false (.gutter (20)) 2) 91 0 1 = [⟨89, 119, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 91 186 false (.gutter (20)) 1) (areaOn 200 300 (-5) 91 186 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (15) 190 58 false (.gutter (20)) 1 = ⟨20, 227, 190, 58⟩ ∧ areaOn 200 300 (15) 190 58 false (.gutter (20)) 2 = ⟨-10, 227, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 58 false (.gutter (20)) 1) 50 20 3 = [⟨20, 227, 50, 58⟩, ⟨90, 227, 50, 58⟩, ⟨160, 227, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 58 false (.gutter (20)) 2) 50 20 3 = [⟨-10, 227, 50, 58⟩, ⟨60, 227, 50, 58⟩, ⟨130, 227, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 190 58 false (.gutter (20)) 1) (areaOn 200 300 (15) 190 58 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (-5) 190 58 false (.gutter (20)) 1 = ⟨20, 247, 190, 58⟩ ∧ areaOn 200 300 (-5) 190 58 false (.gutter (20)) 2 = ⟨-10, 247, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 58 false (.gutter (20)) 1) 50 20 3 = [⟨20, 247, 50, 58⟩, ⟨90, 247, 50, 58⟩, ⟨160, 247, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 58 false (.gutter (20)) 2) 50 20 3 = [⟨-10, 247, 50, 58⟩, ⟨60, 247, 50, 58⟩, ⟨130, 247, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 190 58 false (.gutter (20)) 1) (areaOn 200 300 (-5) 190 58 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.gutter (20)) 2 = ⟨170, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2 = ⟨170, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (15) 91 98 false (.gutter (20)) 1 = ⟨20, 187, 91, 98⟩ ∧ areaOn 200 300 (15) 91 98 false (.gutter (20)) 2 = ⟨89, 187, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 98 false (.gutter (20)) 1) 91 0 1 = [⟨20, 187, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 98 false (.gutter (20)) 2) 91 0 1 = [⟨89, 187, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 91 98 false (.gutter (20)) 1) (areaOn 200 300 (15) 91 98 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (-5) 91 98 false (.gutter (20)) 1 = ⟨20, 207, 91, 98⟩ ∧ areaOn 200 300 (-5) 91 98 false (.gutter (20)) 2 = ⟨89, 207, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 98 false (.gutter (20)) 1) 91 0 1 = [⟨20, 207, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 98 false (.gutter (20)) 2) 91 0 1 = [⟨89, 207, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 91 98 false (.gutter (20)) 1) (areaOn 200 300 (-5) 91 98 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (15) 190 34 false (.gutter (20)) 1 = ⟨20, 251, 190, 34⟩ ∧ areaOn 200 300 (15) 190 34 false (.gutter (20)) 2 = ⟨-10, 251, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 34 false (.gutter (20)) 1) 50 20 3 = [⟨20, 251, 50, 34⟩, ⟨90, 251, 50, 34⟩, ⟨160, 251, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 34 false (.gutter (20)) 2) 50 20 3 = [⟨-10, 251, 50, 34⟩, ⟨60, 251, 50, 34⟩, ⟨130, 251, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 190 34 false (.gutter (20)) 1) (areaOn 200 300 (15) 190 34 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (-5) 190 34 false (.gutter (20)) 1 = ⟨20, 271, 190, 34⟩ ∧ areaOn 200 300 (-5) 190 34 false (.gutter (20)) 2 = ⟨-10, 271, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 34 false (.gutter (20)) 1) 50 20 3 = [⟨20, 271, 50, 34⟩, ⟨90, 271, 50, 34⟩, ⟨160, 271, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 34 false (.gutter (20)) 2) 50 20 3 = [⟨-10, 271, 50, 34⟩, ⟨60, 271, 50, 34⟩, ⟨130, 271, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 190 34 false (.gutter (20)) 1) (areaOn 200 300 (-5) 190 34 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 true (.gutter (20)) 1 = ⟨170, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) = true := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1 = ⟨170, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (15) 91 186 true (.gutter (20)) 1 = ⟨89, 99, 91, 186⟩ ∧ areaOn 200 300 (15) 91 186 true (.gutter (20)) 2 = ⟨20, 99, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 186 true (.gutter (20)) 1) 91 0 1 = [⟨89, 99, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 186 true (.gutter (20)) 2) 91 0 1 = [⟨20, 99, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 91 186 true (.gutter (20)) 1) (areaOn 200 300 (15) 91 186 true (.gutter (20)) 2) = true := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (-5) 91 186 true (.gutter (20)) 1 = ⟨89, 119, 91, 186⟩ ∧ areaOn 200 300 (-5) 91 186 true (.gutter (20)) 2 = ⟨20, 119, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 186 true (.gutter (20)) 1) 91 0 1 = [⟨89, 119, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 186 true (.gutter (20)) 2) 91 0 1 = [⟨20, 119, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 91 186 true (.gutter (20)) 1) (areaOn 200 300 (-5) 91 186 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (15) 190 58 true (.gutter (20)) 1 = ⟨-10, 227, 190, 58⟩ ∧ areaOn 200 300 (15) 190 58 true (.gutter (20)) 2 = ⟨20, 227, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 58 true (.gutter (20)) 1) 50 20 3 = [⟨-10, 227, 50, 58⟩, ⟨60, 227, 50, 58⟩, ⟨130, 227, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 58 true (.gutter (20)) 2) 50 20 3 = [⟨20, 227, 50, 58⟩, ⟨90, 227, 50, 58⟩, ⟨160, 227, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 190 58 true (.gutter (20)) 1) (areaOn 200 300 (15) 190 58 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (-5) 190 58 true (.gutter (20)) 1 = ⟨-10, 247, 190, 58⟩ ∧ areaOn 200 300 (-5) 190 58 true (.gutter (20)) 2 = ⟨20, 247, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 58 true (.gutter (20)) 1) 50 20 3 = [⟨-10, 247, 50, 58⟩, ⟨60, 247, 50, 58⟩, ⟨130, 247, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 58 true (.gutter (20)) 2) 50 20 3 = [⟨20, 247, 50, 58⟩, ⟨90, 247, 50, 58⟩, ⟨160, 247, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 190 58 true (.gutter (20)) 1) (areaOn 200 300 (-5) 190 58 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 true (.gutter (20)) 1 = ⟨170, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1 = ⟨170, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (15) 91 98 true (.gutter (20)) 1 = ⟨89, 187, 91, 98⟩ ∧ areaOn 200 300 (15) 91 98 true (.gutter (20)) 2 = ⟨20, 187, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 98 true (.gutter (20)) 1) 91 0 1 = [⟨89, 187, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 98 true (.gutter (20)) 2) 91 0 1 = [⟨20, 187, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 91 98 true (.gutter (20)) 1) (areaOn 200 300 (15) 91 98 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (-5) 91 98 true (.gutter (20)) 1 = ⟨89, 207, 91, 98⟩ ∧ areaOn 200 300 (-5) 91 98 true (.gutter (20)) 2 = ⟨20, 207, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 98 true (.gutter (20)) 1) 91 0 1 = [⟨89, 207, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 98 true (.gutter (20)) 2) 91 0 1 = [⟨20, 207, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 91 98 true (.gutter (20)) 1) (areaOn 200 300 (-5) 91 98 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (15) 190 34 true (.gutter (20)) 1 = ⟨-10, 251, 190, 34⟩ ∧ areaOn 200 300 (15) 190 34 true (.gutter (20)) 2 = ⟨20, 251, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 34 true (.gutter (20)) 1) 50 20 3 = [⟨-10, 251, 50, 34⟩, ⟨60, 251, 50, 34⟩, ⟨130, 251, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 34 true (.gutter (20)) 2) 50 20 3 = [⟨20, 251, 50, 34⟩, ⟨90, 251, 50, 34⟩, ⟨160, 251, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 190 34 true (.gutter (20)) 1) (areaOn 200 300 (15) 190 34 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (-5) 190 34 true (.gutter (20)) 1 = ⟨-10, 271, 190, 34⟩ ∧ areaOn 200 300 (-5) 190 34 true (.gutter (20)) 2 = ⟨20, 271, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 34 true (.gutter (20)) 1) 50 20 3 = [⟨-10, 271, 50, 34⟩, ⟨60, 271, 50, 34⟩, ⟨130, 271, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 34 true (.gutter (20)) 2) 50 20 3 = [⟨20, 271, 50, 34⟩, ⟨90, 271, 50, 34⟩, ⟨160, 271, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 190 34 true (.gutter (20)) 1) (areaOn 200 300 (-5) 190 34 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (15) 91 186 false (.left (-3)) 1 = ⟨-3, 99, 91, 186⟩ ∧ areaOn 200 300 (15) 91 186 false (.left (-3)) 2 = ⟨-3, 99, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 186 false (.left (-3)) 1) 91 0 1 = [⟨-3, 99, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 186 false (.left (-3)) 2) 91 0 1 = [⟨-3, 99, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 91 186 false (.left (-3)) 1) (areaOn 200 300 (15) 91 186 false (.left (-3)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (-5) 91 186 false (.left (-3)) 1 = ⟨-3, 119, 91, 186⟩ ∧ areaOn 200 300 (-5) 91 186 false (.left (-3)) 2 = ⟨-3, 119, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 186 false (.left (-3)) 1) 91 0 1 = [⟨-3, 119, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 186 false (.left (-3)) 2) 91 0 1 = [⟨-3, 119, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 91 186 false (.left (-3)) 1) (areaOn 200 300 (-5) 91 186 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (15) 190 58 false (.left (-3)) 1 = ⟨-3, 227, 190, 58⟩ ∧ areaOn 200 300 (15) 190 58 false (.left (-3)) 2 = ⟨-3, 227, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 58 false (.left (-3)) 1) 50 20 3 = [⟨-3, 227, 50, 58⟩, ⟨67, 227, 50, 58⟩, ⟨137, 227, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 58 false (.left (-3)) 2) 50 20 3 = [⟨-3, 227, 50, 58⟩, ⟨67, 227, 50, 58⟩, ⟨137, 227, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 190 58 false (.left (-3)) 1) (areaOn 200 300 (15) 190 58 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (-5) 190 58 false (.left (-3)) 1 = ⟨-3, 247, 190, 58⟩ ∧ areaOn 200 300 (-5) 190 58 false (.left (-3)) 2 = ⟨-3, 247, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 58 false (.left (-3)) 1) 50 20 3 = [⟨-3, 247, 50, 58⟩, ⟨67, 247, 50, 58⟩, ⟨137, 247, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 58 false (.left (-3)) 2) 50 20 3 = [⟨-3, 247, 50, 58⟩, ⟨67, 247, 50, 58⟩, ⟨137, 247, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 190 58 false (.left (-3)) 1) (areaOn 200 300 (-5) 190 58 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (15) 91 98 false (.left (-3)) 1 = ⟨-3, 187, 91, 98⟩ ∧ areaOn 200 300 (15) 91 98 false (.left (-3)) 2 = ⟨-3, 187, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 98 false (.left (-3)) 1) 91 0 1 = [⟨-3, 187, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 98 false (.left (-3)) 2) 91 0 1 = [⟨-3, 187, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 91 98 false (.left (-3)) 1) (areaOn 200 300 (15) 91 98 false (.left (-3)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (-5) 91 98 false (.left (-3)) 1 = ⟨-3, 207, 91, 98⟩ ∧ areaOn 200 300 (-5) 91 98 false (.left (-3)) 2 = ⟨-3, 207, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 98 false (.left (-3)) 1) 91 0 1 = [⟨-3, 207, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 98 false (.left (-3)) 2) 91 0 1 = [⟨-3, 207, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 91 98 false (.left (-3)) 1) (areaOn 200 300 (-5) 91 98 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (15) 190 34 false (.left (-3)) 1 = ⟨-3, 251, 190, 34⟩ ∧ areaOn 200 300 (15) 190 34 false (.left (-3)) 2 = ⟨-3, 251, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 34 false (.left (-3)) 1) 50 20 3 = [⟨-3, 251, 50, 34⟩, ⟨67, 251, 50, 34⟩, ⟨137, 251, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 34 false (.left (-3)) 2) 50 20 3 = [⟨-3, 251, 50, 34⟩, ⟨67, 251, 50, 34⟩, ⟨137, 251, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 190 34 false (.left (-3)) 1) (areaOn 200 300 (15) 190 34 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (-5) 190 34 false (.left (-3)) 1 = ⟨-3, 271, 190, 34⟩ ∧ areaOn 200 300 (-5) 190 34 false (.left (-3)) 2 = ⟨-3, 271, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 34 false (.left (-3)) 1) 50 20 3 = [⟨-3, 271, 50, 34⟩, ⟨67, 271, 50, 34⟩, ⟨137, 271, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 34 false (.left (-3)) 2) 50 20 3 = [⟨-3, 271, 50, 34⟩, ⟨67, 271, 50, 34⟩, ⟨137, 271, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 190 34 false (.left (-3)) 1) (areaOn 200 300 (-5) 190 34 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.right (15)) 1 = ⟨175, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.right (15)) 2 = ⟨175, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 false (.right (15)) 1) (areaOn 200 300 (15) 10 10 false (.right (15)) 2) = true := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.right (15)) 1 = ⟨175, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.right (15)) 2 = ⟨175, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (15) 91 186 false (.right (15)) 1 = ⟨94, 99, 91, 186⟩ ∧ areaOn 200 300 (15) 91 186 false (.right (15)) 2 = ⟨94, 99, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 186 false (.right (15)) 1) 91 0 1 = [⟨94, 99, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 186 false (.right (15)) 2) 91 0 1 = [⟨94, 99, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 91 186 false (.right (15)) 1) (areaOn 200 300 (15) 91 186 false (.right (15)) 2) = true := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 200 300 (-5) 91 186 false (.right (15)) 1 = ⟨94, 119, 91, 186⟩ ∧ areaOn 200 300 (-5) 91 186 false (.right (15)) 2 = ⟨94, 119, 91, 186⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 186 false (.right (15)) 1) 91 0 1 = [⟨94, 119, 91, 186⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 186 false (.right (15)) 2) 91 0 1 = [⟨94, 119, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 91 186 false (.right (15)) 1) (areaOn 200 300 (-5) 91 186 false (.right (15)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (15) 190 58 false (.right (15)) 1 = ⟨-5, 227, 190, 58⟩ ∧ areaOn 200 300 (15) 190 58 false (.right (15)) 2 = ⟨-5, 227, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 58 false (.right (15)) 1) 50 20 3 = [⟨-5, 227, 50, 58⟩, ⟨65, 227, 50, 58⟩, ⟨135, 227, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 58 false (.right (15)) 2) 50 20 3 = [⟨-5, 227, 50, 58⟩, ⟨65, 227, 50, 58⟩, ⟨135, 227, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 190 58 false (.right (15)) 1) (areaOn 200 300 (15) 190 58 false (.right (15)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 200 300 (-5) 190 58 false (.right (15)) 1 = ⟨-5, 247, 190, 58⟩ ∧ areaOn 200 300 (-5) 190 58 false (.right (15)) 2 = ⟨-5, 247, 190, 58⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 58 false (.right (15)) 1) 50 20 3 = [⟨-5, 247, 50, 58⟩, ⟨65, 247, 50, 58⟩, ⟨135, 247, 50, 58⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 58 false (.right (15)) 2) 50 20 3 = [⟨-5, 247, 50, 58⟩, ⟨65, 247, 50, 58⟩, ⟨135, 247, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 190 58 false (.right (15)) 1) (areaOn 200 300 (-5) 190 58 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.right (15)) 1 = ⟨175, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.right (15)) 2 = ⟨175, 275, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 false (.right (15)) 1) (areaOn 200 300 (15) 10 10 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.right (15)) 1 = ⟨175, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.right (15)) 2 = ⟨175, 295, 10, 10⟩ := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : columns false (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (15) 91 98 false (.right (15)) 1 = ⟨94, 187, 91, 98⟩ ∧ areaOn 200 300 (15) 91 98 false (.right (15)) 2 = ⟨94, 187, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (15) 91 98 false (.right (15)) 1) 91 0 1 = [⟨94, 187, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (15) 91 98 false (.right (15)) 2) 91 0 1 = [⟨94, 187, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 91 98 false (.right (15)) 1) (areaOn 200 300 (15) 91 98 false (.right (15)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 200 300 (-5) 91 98 false (.right (15)) 1 = ⟨94, 207, 91, 98⟩ ∧ areaOn 200 300 (-5) 91 98 false (.right (15)) 2 = ⟨94, 207, 91, 98⟩ := by decide
example : columns false (areaOn 200 300 (-5) 91 98 false (.right (15)) 1) 91 0 1 = [⟨94, 207, 91, 98⟩] := by decide
example : columns false (areaOn 200 300 (-5) 91 98 false (.right (15)) 2) 91 0 1 = [⟨94, 207, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 91 98 false (.right (15)) 1) (areaOn 200 300 (-5) 91 98 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (15) 190 34 false (.right (15)) 1 = ⟨-5, 251, 190, 34⟩ ∧ areaOn 200 300 (15) 190 34 false (.right (15)) 2 = ⟨-5, 251, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (15) 190 34 false (.right (15)) 1) 50 20 3 = [⟨-5, 251, 50, 34⟩, ⟨65, 251, 50, 34⟩, ⟨135, 251, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (15) 190 34 false (.right (15)) 2) 50 20 3 = [⟨-5, 251, 50, 34⟩, ⟨65, 251, 50, 34⟩, ⟨135, 251, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 190 34 false (.right (15)) 1) (areaOn 200 300 (15) 190 34 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 200 300 (-5) 190 34 false (.right (15)) 1 = ⟨-5, 271, 190, 34⟩ ∧ areaOn 200 300 (-5) 190 34 false (.right (15)) 2 = ⟨-5, 271, 190, 34⟩ := by decide
example : columns false (areaOn 200 300 (-5) 190 34 false (.right (15)) 1) 50 20 3 = [⟨-5, 271, 50, 34⟩, ⟨65, 271, 50, 34⟩, ⟨135, 271, 50, 34⟩] := by decide
example : columns false (areaOn 200 300 (-5) 190 34 false (.right (15)) 2) 50 20 3 = [⟨-5, 271, 50, 34⟩, ⟨65, 271, 50, 34⟩, ⟨135, 271, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 190 34 false (.right (15)) 1) (areaOn 200 300 (-5) 190 34 false (.right (15)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.gutter (20)) 2 = ⟨170, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) = true := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2 = ⟨170, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (15) 186 91 false (.gutter (20)) 1 = ⟨20, 194, 186, 91⟩ ∧ areaOn 200 300 (15) 186 91 false (.gutter (20)) 2 = ⟨-6, 194, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 186 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, 194, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 186 91 false (.gutter (20)) 2) 91 0 1 = [⟨-6, 194, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 186 91 false (.gutter (20)) 1) (areaOn 200 300 (15) 186 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (-5) 186 91 false (.gutter (20)) 1 = ⟨20, 214, 186, 91⟩ ∧ areaOn 200 300 (-5) 186 91 false (.gutter (20)) 2 = ⟨-6, 214, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 186 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, 214, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 186 91 false (.gutter (20)) 2) 91 0 1 = [⟨-6, 214, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 186 91 false (.gutter (20)) 1) (areaOn 200 300 (-5) 186 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (15) 58 190 false (.gutter (20)) 1 = ⟨20, 95, 58, 190⟩ ∧ areaOn 200 300 (15) 58 190 false (.gutter (20)) 2 = ⟨122, 95, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 58 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 235, 58, 50⟩, ⟨20, 165, 58, 50⟩, ⟨20, 95, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 58 190 false (.gutter (20)) 2) 50 20 3 = [⟨122, 235, 58, 50⟩, ⟨122, 165, 58, 50⟩, ⟨122, 95, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 58 190 false (.gutter (20)) 1) (areaOn 200 300 (15) 58 190 false (.gutter (20)) 2) = true := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (-5) 58 190 false (.gutter (20)) 1 = ⟨20, 115, 58, 190⟩ ∧ areaOn 200 300 (-5) 58 190 false (.gutter (20)) 2 = ⟨122, 115, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 58 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 255, 58, 50⟩, ⟨20, 185, 58, 50⟩, ⟨20, 115, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 58 190 false (.gutter (20)) 2) 50 20 3 = [⟨122, 255, 58, 50⟩, ⟨122, 185, 58, 50⟩, ⟨122, 115, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 58 190 false (.gutter (20)) 1) (areaOn 200 300 (-5) 58 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.gutter (20)) 2 = ⟨170, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2 = ⟨170, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (15) 98 91 false (.gutter (20)) 1 = ⟨20, 194, 98, 91⟩ ∧ areaOn 200 300 (15) 98 91 false (.gutter (20)) 2 = ⟨82, 194, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 98 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, 194, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 98 91 false (.gutter (20)) 2) 91 0 1 = [⟨82, 194, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 98 91 false (.gutter (20)) 1) (areaOn 200 300 (15) 98 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (-5) 98 91 false (.gutter (20)) 1 = ⟨20, 214, 98, 91⟩ ∧ areaOn 200 300 (-5) 98 91 false (.gutter (20)) 2 = ⟨82, 214, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 98 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, 214, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 98 91 false (.gutter (20)) 2) 91 0 1 = [⟨82, 214, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 98 91 false (.gutter (20)) 1) (areaOn 200 300 (-5) 98 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (15) 34 190 false (.gutter (20)) 1 = ⟨20, 95, 34, 190⟩ ∧ areaOn 200 300 (15) 34 190 false (.gutter (20)) 2 = ⟨146, 95, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 34 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 235, 34, 50⟩, ⟨20, 165, 34, 50⟩, ⟨20, 95, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 34 190 false (.gutter (20)) 2) 50 20 3 = [⟨146, 235, 34, 50⟩, ⟨146, 165, 34, 50⟩, ⟨146, 95, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 34 190 false (.gutter (20)) 1) (areaOn 200 300 (15) 34 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (-5) 34 190 false (.gutter (20)) 1 = ⟨20, 115, 34, 190⟩ ∧ areaOn 200 300 (-5) 34 190 false (.gutter (20)) 2 = ⟨146, 115, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 34 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 255, 34, 50⟩, ⟨20, 185, 34, 50⟩, ⟨20, 115, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 34 190 false (.gutter (20)) 2) 50 20 3 = [⟨146, 255, 34, 50⟩, ⟨146, 185, 34, 50⟩, ⟨146, 115, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 34 190 false (.gutter (20)) 1) (areaOn 200 300 (-5) 34 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 true (.gutter (20)) 1 = ⟨170, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) = true := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1 = ⟨170, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (15) 186 91 true (.gutter (20)) 1 = ⟨-6, 194, 186, 91⟩ ∧ areaOn 200 300 (15) 186 91 true (.gutter (20)) 2 = ⟨20, 194, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 186 91 true (.gutter (20)) 1) 91 0 1 = [⟨-6, 194, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 186 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, 194, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 186 91 true (.gutter (20)) 1) (areaOn 200 300 (15) 186 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (-5) 186 91 true (.gutter (20)) 1 = ⟨-6, 214, 186, 91⟩ ∧ areaOn 200 300 (-5) 186 91 true (.gutter (20)) 2 = ⟨20, 214, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 186 91 true (.gutter (20)) 1) 91 0 1 = [⟨-6, 214, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 186 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, 214, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 186 91 true (.gutter (20)) 1) (areaOn 200 300 (-5) 186 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (15) 58 190 true (.gutter (20)) 1 = ⟨122, 95, 58, 190⟩ ∧ areaOn 200 300 (15) 58 190 true (.gutter (20)) 2 = ⟨20, 95, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 58 190 true (.gutter (20)) 1) 50 20 3 = [⟨122, 235, 58, 50⟩, ⟨122, 165, 58, 50⟩, ⟨122, 95, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 58 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 235, 58, 50⟩, ⟨20, 165, 58, 50⟩, ⟨20, 95, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 58 190 true (.gutter (20)) 1) (areaOn 200 300 (15) 58 190 true (.gutter (20)) 2) = true := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (-5) 58 190 true (.gutter (20)) 1 = ⟨122, 115, 58, 190⟩ ∧ areaOn 200 300 (-5) 58 190 true (.gutter (20)) 2 = ⟨20, 115, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 58 190 true (.gutter (20)) 1) 50 20 3 = [⟨122, 255, 58, 50⟩, ⟨122, 185, 58, 50⟩, ⟨122, 115, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 58 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 255, 58, 50⟩, ⟨20, 185, 58, 50⟩, ⟨20, 115, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 58 190 true (.gutter (20)) 1) (areaOn 200 300 (-5) 58 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 true (.gutter (20)) 1 = ⟨170, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 275, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (15) 10 10 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1 = ⟨170, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨170, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 295, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 1) (areaOn 200 300 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (15) 98 91 true (.gutter (20)) 1 = ⟨82, 194, 98, 91⟩ ∧ areaOn 200 300 (15) 98 91 true (.gutter (20)) 2 = ⟨20, 194, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 98 91 true (.gutter (20)) 1) 91 0 1 = [⟨82, 194, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 98 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, 194, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 98 91 true (.gutter (20)) 1) (areaOn 200 300 (15) 98 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (-5) 98 91 true (.gutter (20)) 1 = ⟨82, 214, 98, 91⟩ ∧ areaOn 200 300 (-5) 98 91 true (.gutter (20)) 2 = ⟨20, 214, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 98 91 true (.gutter (20)) 1) 91 0 1 = [⟨82, 214, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 98 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, 214, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 98 91 true (.gutter (20)) 1) (areaOn 200 300 (-5) 98 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (15) 34 190 true (.gutter (20)) 1 = ⟨146, 95, 34, 190⟩ ∧ areaOn 200 300 (15) 34 190 true (.gutter (20)) 2 = ⟨20, 95, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 34 190 true (.gutter (20)) 1) 50 20 3 = [⟨146, 235, 34, 50⟩, ⟨146, 165, 34, 50⟩, ⟨146, 95, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 34 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 235, 34, 50⟩, ⟨20, 165, 34, 50⟩, ⟨20, 95, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 34 190 true (.gutter (20)) 1) (areaOn 200 300 (15) 34 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (-5) 34 190 true (.gutter (20)) 1 = ⟨146, 115, 34, 190⟩ ∧ areaOn 200 300 (-5) 34 190 true (.gutter (20)) 2 = ⟨20, 115, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 34 190 true (.gutter (20)) 1) 50 20 3 = [⟨146, 255, 34, 50⟩, ⟨146, 185, 34, 50⟩, ⟨146, 115, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 34 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 255, 34, 50⟩, ⟨20, 185, 34, 50⟩, ⟨20, 115, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 34 190 true (.gutter (20)) 1) (areaOn 200 300 (-5) 34 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (15) 186 91 false (.left (-3)) 1 = ⟨-3, 194, 186, 91⟩ ∧ areaOn 200 300 (15) 186 91 false (.left (-3)) 2 = ⟨-3, 194, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 186 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, 194, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 186 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, 194, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 186 91 false (.left (-3)) 1) (areaOn 200 300 (15) 186 91 false (.left (-3)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (-5) 186 91 false (.left (-3)) 1 = ⟨-3, 214, 186, 91⟩ ∧ areaOn 200 300 (-5) 186 91 false (.left (-3)) 2 = ⟨-3, 214, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 186 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, 214, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 186 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, 214, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 186 91 false (.left (-3)) 1) (areaOn 200 300 (-5) 186 91 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (15) 58 190 false (.left (-3)) 1 = ⟨-3, 95, 58, 190⟩ ∧ areaOn 200 300 (15) 58 190 false (.left (-3)) 2 = ⟨-3, 95, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 58 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 235, 58, 50⟩, ⟨-3, 165, 58, 50⟩, ⟨-3, 95, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 58 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 235, 58, 50⟩, ⟨-3, 165, 58, 50⟩, ⟨-3, 95, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 58 190 false (.left (-3)) 1) (areaOn 200 300 (15) 58 190 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (-5) 58 190 false (.left (-3)) 1 = ⟨-3, 115, 58, 190⟩ ∧ areaOn 200 300 (-5) 58 190 false (.left (-3)) 2 = ⟨-3, 115, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 58 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 255, 58, 50⟩, ⟨-3, 185, 58, 50⟩, ⟨-3, 115, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 58 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 255, 58, 50⟩, ⟨-3, 185, 58, 50⟩, ⟨-3, 115, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 58 190 false (.left (-3)) 1) (areaOn 200 300 (-5) 58 190 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 275, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 false (.left (-3)) 1) (areaOn 200 300 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 295, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 false (.left (-3)) 1) (areaOn 200 300 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (15) 98 91 false (.left (-3)) 1 = ⟨-3, 194, 98, 91⟩ ∧ areaOn 200 300 (15) 98 91 false (.left (-3)) 2 = ⟨-3, 194, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 98 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, 194, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 98 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, 194, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 98 91 false (.left (-3)) 1) (areaOn 200 300 (15) 98 91 false (.left (-3)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (-5) 98 91 false (.left (-3)) 1 = ⟨-3, 214, 98, 91⟩ ∧ areaOn 200 300 (-5) 98 91 false (.left (-3)) 2 = ⟨-3, 214, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 98 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, 214, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 98 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, 214, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 98 91 false (.left (-3)) 1) (areaOn 200 300 (-5) 98 91 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (15) 34 190 false (.left (-3)) 1 = ⟨-3, 95, 34, 190⟩ ∧ areaOn 200 300 (15) 34 190 false (.left (-3)) 2 = ⟨-3, 95, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 34 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 235, 34, 50⟩, ⟨-3, 165, 34, 50⟩, ⟨-3, 95, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 34 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 235, 34, 50⟩, ⟨-3, 165, 34, 50⟩, ⟨-3, 95, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 34 190 false (.left (-3)) 1) (areaOn 200 300 (15) 34 190 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (-5) 34 190 false (.left (-3)) 1 = ⟨-3, 115, 34, 190⟩ ∧ areaOn 200 300 (-5) 34 190 false (.left (-3)) 2 = ⟨-3, 115, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 34 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 255, 34, 50⟩, ⟨-3, 185, 34, 50⟩, ⟨-3, 115, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 34 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 255, 34, 50⟩, ⟨-3, 185, 34, 50⟩, ⟨-3, 115, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 34 190 false (.left (-3)) 1) (areaOn 200 300 (-5) 34 190 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.right (15)) 1 = ⟨175, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.right (15)) 2 = ⟨175, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (15) 10 10 false (.right (15)) 1) (areaOn 200 300 (15) 10 10 false (.right (15)) 2) = true := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.right (15)) 1 = ⟨175, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.right (15)) 2 = ⟨175, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 200 300 10 16 1 1 1 (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (15) 186 91 false (.right (15)) 1 = ⟨-1, 194, 186, 91⟩ ∧ areaOn 200 300 (15) 186 91 false (.right (15)) 2 = ⟨-1, 194, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 186 91 false (.right (15)) 1) 91 0 1 = [⟨-1, 194, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 186 91 false (.right (15)) 2) 91 0 1 = [⟨-1, 194, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (15) 186 91 false (.right (15)) 1) (areaOn 200 300 (15) 186 91 false (.right (15)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 200 300 (-5) 186 91 false (.right (15)) 1 = ⟨-1, 214, 186, 91⟩ ∧ areaOn 200 300 (-5) 186 91 false (.right (15)) 2 = ⟨-1, 214, 186, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 186 91 false (.right (15)) 1) 91 0 1 = [⟨-1, 214, 186, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 186 91 false (.right (15)) 2) 91 0 1 = [⟨-1, 214, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 200 300 10 16 10 12 1 (areaOn 200 300 (-5) 186 91 false (.right (15)) 1) (areaOn 200 300 (-5) 186 91 false (.right (15)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (15) 58 190 false (.right (15)) 1 = ⟨127, 95, 58, 190⟩ ∧ areaOn 200 300 (15) 58 190 false (.right (15)) 2 = ⟨127, 95, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 58 190 false (.right (15)) 1) 50 20 3 = [⟨127, 235, 58, 50⟩, ⟨127, 165, 58, 50⟩, ⟨127, 95, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 58 190 false (.right (15)) 2) 50 20 3 = [⟨127, 235, 58, 50⟩, ⟨127, 165, 58, 50⟩, ⟨127, 95, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (15) 58 190 false (.right (15)) 1) (areaOn 200 300 (15) 58 190 false (.right (15)) 2) = true := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 200 300 (-5) 58 190 false (.right (15)) 1 = ⟨127, 115, 58, 190⟩ ∧ areaOn 200 300 (-5) 58 190 false (.right (15)) 2 = ⟨127, 115, 58, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 58 190 false (.right (15)) 1) 50 20 3 = [⟨127, 255, 58, 50⟩, ⟨127, 185, 58, 50⟩, ⟨127, 115, 58, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 58 190 false (.right (15)) 2) 50 20 3 = [⟨127, 255, 58, 50⟩, ⟨127, 185, 58, 50⟩, ⟨127, 115, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 200 300 10 16 5 4 3 (areaOn 200 300 (-5) 58 190 false (.right (15)) 1) (areaOn 200 300 (-5) 58 190 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (15) 10 10 false (.right (15)) 1 = ⟨175, 275, 10, 10⟩ ∧ areaOn 200 300 (15) 10 10 false (.right (15)) 2 = ⟨175, 275, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 275, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (15) 10 10 false (.right (15)) 1) (areaOn 200 300 (15) 10 10 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 200 300 (-5) 10 10 false (.right (15)) 1 = ⟨175, 295, 10, 10⟩ ∧ areaOn 200 300 (-5) 10 10 false (.right (15)) 2 = ⟨175, 295, 10, 10⟩ := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : columns true (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨175, 295, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 200 300 10 8 1 1 1 (areaOn 200 300 (-5) 10 10 false (.right (15)) 1) (areaOn 200 300 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (15) 98 91 false (.right (15)) 1 = ⟨87, 194, 98, 91⟩ ∧ areaOn 200 300 (15) 98 91 false (.right (15)) 2 = ⟨87, 194, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (15) 98 91 false (.right (15)) 1) 91 0 1 = [⟨87, 194, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (15) 98 91 false (.right (15)) 2) 91 0 1 = [⟨87, 194, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (15) 98 91 false (.right (15)) 1) (areaOn 200 300 (15) 98 91 false (.right (15)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 200 300 (-5) 98 91 false (.right (15)) 1 = ⟨87, 214, 98, 91⟩ ∧ areaOn 200 300 (-5) 98 91 false (.right (15)) 2 = ⟨87, 214, 98, 91⟩ := by decide
example : columns true (areaOn 200 300 (-5) 98 91 false (.right (15)) 1) 91 0 1 = [⟨87, 214, 98, 91⟩] := by decide
example : columns true (areaOn 200 300 (-5) 98 91 false (.right (15)) 2) 91 0 1 = [⟨87, 214, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 200 300 10 8 10 12 1 (areaOn 200 300 (-5) 98 91 false (.right (15)) 1) (areaOn 200 300 (-5) 98 91 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (15) 34 190 false (.right (15)) 1 = ⟨151, 95, 34, 190⟩ ∧ areaOn 200 300 (15) 34 190 false (.right (15)) 2 = ⟨151, 95, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (15) 34 190 false (.right (15)) 1) 50 20 3 = [⟨151, 235, 34, 50⟩, ⟨151, 165, 34, 50⟩, ⟨151, 95, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (15) 34 190 false (.right (15)) 2) 50 20 3 = [⟨151, 235, 34, 50⟩, ⟨151, 165, 34, 50⟩, ⟨151, 95, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (15) 34 190 false (.right (15)) 1) (areaOn 200 300 (15) 34 190 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 200 300 (-5) 34 190 false (.right (15)) 1 = ⟨151, 115, 34, 190⟩ ∧ areaOn 200 300 (-5) 34 190 false (.right (15)) 2 = ⟨151, 115, 34, 190⟩ := by decide
example : columns true (areaOn 200 300 (-5) 34 190 false (.right (15)) 1) 50 20 3 = [⟨151, 255, 34, 50⟩, ⟨151, 185, 34, 50⟩, ⟨151, 115, 34, 50⟩] := by decide
example : columns true (areaOn 200 300 (-5) 34 190 false (.right (15)) 2) 50 20 3 = [⟨151, 255, 34, 50⟩, ⟨151, 185, 34, 50⟩, ⟨151, 115, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 200 300 10 8 5 4 3 (areaOn 200 300 (-5) 34 190 false (.right (15)) 1) (areaOn 200 300 (-5) 34 190 false (.right (15)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.gutter (20)) 2 = ⟨30, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) = true := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2 = ⟨30, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (15) 91 186 false (.gutter (20)) 1 = ⟨20, -121, 91, 186⟩ ∧ areaOn 60 80 (15) 91 186 false (.gutter (20)) 2 = ⟨-51, -121, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 186 false (.gutter (20)) 1) 91 0 1 = [⟨20, -121, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 186 false (.gutter (20)) 2) 91 0 1 = [⟨-51, -121, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 91 186 false (.gutter (20)) 1) (areaOn 60 80 (15) 91 186 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (-5) 91 186 false (.gutter (20)) 1 = ⟨20, -101, 91, 186⟩ ∧ areaOn 60 80 (-5) 91 186 false (.gutter (20)) 2 = ⟨-51, -101, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 186 false (.gutter (20)) 1) 91 0 1 = [⟨20, -101, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 186 false (.gutter (20)) 2) 91 0 1 = [⟨-51, -101, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 91 186 false (.gutter (20)) 1) (areaOn 60 80 (-5) 91 186 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (15) 190 58 false (.gutter (20)) 1 = ⟨20, 7, 190, 58⟩ ∧ areaOn 60 80 (15) 190 58 false (.gutter (20)) 2 = ⟨-150, 7, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 58 false (.gutter (20)) 1) 50 20 3 = [⟨20, 7, 50, 58⟩, ⟨90, 7, 50, 58⟩, ⟨160, 7, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 58 false (.gutter (20)) 2) 50 20 3 = [⟨-150, 7, 50, 58⟩, ⟨-80, 7, 50, 58⟩, ⟨-10, 7, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 190 58 false (.gutter (20)) 1) (areaOn 60 80 (15) 190 58 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (-5) 190 58 false (.gutter (20)) 1 = ⟨20, 27, 190, 58⟩ ∧ areaOn 60 80 (-5) 190 58 false (.gutter (20)) 2 = ⟨-150, 27, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 58 false (.gutter (20)) 1) 50 20 3 = [⟨20, 27, 50, 58⟩, ⟨90, 27, 50, 58⟩, ⟨160, 27, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 58 false (.gutter (20)) 2) 50 20 3 = [⟨-150, 27, 50, 58⟩, ⟨-80, 27, 50, 58⟩, ⟨-10, 27, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 190 58 false (.gutter (20)) 1) (areaOn 60 80 (-5) 190 58 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.gutter (20)) 2 = ⟨30, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2 = ⟨30, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (15) 91 98 false (.gutter (20)) 1 = ⟨20, -33, 91, 98⟩ ∧ areaOn 60 80 (15) 91 98 false (.gutter (20)) 2 = ⟨-51, -33, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 98 false (.gutter (20)) 1) 91 0 1 = [⟨20, -33, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 98 false (.gutter (20)) 2) 91 0 1 = [⟨-51, -33, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 91 98 false (.gutter (20)) 1) (areaOn 60 80 (15) 91 98 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (-5) 91 98 false (.gutter (20)) 1 = ⟨20, -13, 91, 98⟩ ∧ areaOn 60 80 (-5) 91 98 false (.gutter (20)) 2 = ⟨-51, -13, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 98 false (.gutter (20)) 1) 91 0 1 = [⟨20, -13, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 98 false (.gutter (20)) 2) 91 0 1 = [⟨-51, -13, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 91 98 false (.gutter (20)) 1) (areaOn 60 80 (-5) 91 98 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (15) 190 34 false (.gutter (20)) 1 = ⟨20, 31, 190, 34⟩ ∧ areaOn 60 80 (15) 190 34 false (.gutter (20)) 2 = ⟨-150, 31, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 34 false (.gutter (20)) 1) 50 20 3 = [⟨20, 31, 50, 34⟩, ⟨90, 31, 50, 34⟩, ⟨160, 31, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 34 false (.gutter (20)) 2) 50 20 3 = [⟨-150, 31, 50, 34⟩, ⟨-80, 31, 50, 34⟩, ⟨-10, 31, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 190 34 false (.gutter (20)) 1) (areaOn 60 80 (15) 190 34 false (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (-5) 190 34 false (.gutter (20)) 1 = ⟨20, 51, 190, 34⟩ ∧ areaOn 60 80 (-5) 190 34 false (.gutter (20)) 2 = ⟨-150, 51, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 34 false (.gutter (20)) 1) 50 20 3 = [⟨20, 51, 50, 34⟩, ⟨90, 51, 50, 34⟩, ⟨160, 51, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 34 false (.gutter (20)) 2) 50 20 3 = [⟨-150, 51, 50, 34⟩, ⟨-80, 51, 50, 34⟩, ⟨-10, 51, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 190 34 false (.gutter (20)) 1) (areaOn 60 80 (-5) 190 34 false (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 true (.gutter (20)) 1 = ⟨30, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) = true := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1 = ⟨30, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (15) 91 186 true (.gutter (20)) 1 = ⟨-51, -121, 91, 186⟩ ∧ areaOn 60 80 (15) 91 186 true (.gutter (20)) 2 = ⟨20, -121, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 186 true (.gutter (20)) 1) 91 0 1 = [⟨-51, -121, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 186 true (.gutter (20)) 2) 91 0 1 = [⟨20, -121, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 91 186 true (.gutter (20)) 1) (areaOn 60 80 (15) 91 186 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (-5) 91 186 true (.gutter (20)) 1 = ⟨-51, -101, 91, 186⟩ ∧ areaOn 60 80 (-5) 91 186 true (.gutter (20)) 2 = ⟨20, -101, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 186 true (.gutter (20)) 1) 91 0 1 = [⟨-51, -101, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 186 true (.gutter (20)) 2) 91 0 1 = [⟨20, -101, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 91 186 true (.gutter (20)) 1) (areaOn 60 80 (-5) 91 186 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (15) 190 58 true (.gutter (20)) 1 = ⟨-150, 7, 190, 58⟩ ∧ areaOn 60 80 (15) 190 58 true (.gutter (20)) 2 = ⟨20, 7, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 58 true (.gutter (20)) 1) 50 20 3 = [⟨-150, 7, 50, 58⟩, ⟨-80, 7, 50, 58⟩, ⟨-10, 7, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 58 true (.gutter (20)) 2) 50 20 3 = [⟨20, 7, 50, 58⟩, ⟨90, 7, 50, 58⟩, ⟨160, 7, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 190 58 true (.gutter (20)) 1) (areaOn 60 80 (15) 190 58 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (-5) 190 58 true (.gutter (20)) 1 = ⟨-150, 27, 190, 58⟩ ∧ areaOn 60 80 (-5) 190 58 true (.gutter (20)) 2 = ⟨20, 27, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 58 true (.gutter (20)) 1) 50 20 3 = [⟨-150, 27, 50, 58⟩, ⟨-80, 27, 50, 58⟩, ⟨-10, 27, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 58 true (.gutter (20)) 2) 50 20 3 = [⟨20, 27, 50, 58⟩, ⟨90, 27, 50, 58⟩, ⟨160, 27, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 190 58 true (.gutter (20)) 1) (areaOn 60 80 (-5) 190 58 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 true (.gutter (20)) 1 = ⟨30, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1 = ⟨30, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (15) 91 98 true (.gutter (20)) 1 = ⟨-51, -33, 91, 98⟩ ∧ areaOn 60 80 (15) 91 98 true (.gutter (20)) 2 = ⟨20, -33, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 98 true (.gutter (20)) 1) 91 0 1 = [⟨-51, -33, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 98 true (.gutter (20)) 2) 91 0 1 = [⟨20, -33, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 91 98 true (.gutter (20)) 1) (areaOn 60 80 (15) 91 98 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (-5) 91 98 true (.gutter (20)) 1 = ⟨-51, -13, 91, 98⟩ ∧ areaOn 60 80 (-5) 91 98 true (.gutter (20)) 2 = ⟨20, -13, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 98 true (.gutter (20)) 1) 91 0 1 = [⟨-51, -13, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 98 true (.gutter (20)) 2) 91 0 1 = [⟨20, -13, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 91 98 true (.gutter (20)) 1) (areaOn 60 80 (-5) 91 98 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (15) 190 34 true (.gutter (20)) 1 = ⟨-150, 31, 190, 34⟩ ∧ areaOn 60 80 (15) 190 34 true (.gutter (20)) 2 = ⟨20, 31, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 34 true (.gutter (20)) 1) 50 20 3 = [⟨-150, 31, 50, 34⟩, ⟨-80, 31, 50, 34⟩, ⟨-10, 31, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 34 true (.gutter (20)) 2) 50 20 3 = [⟨20, 31, 50, 34⟩, ⟨90, 31, 50, 34⟩, ⟨160, 31, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 190 34 true (.gutter (20)) 1) (areaOn 60 80 (15) 190 34 true (.gutter (20)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (-5) 190 34 true (.gutter (20)) 1 = ⟨-150, 51, 190, 34⟩ ∧ areaOn 60 80 (-5) 190 34 true (.gutter (20)) 2 = ⟨20, 51, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 34 true (.gutter (20)) 1) 50 20 3 = [⟨-150, 51, 50, 34⟩, ⟨-80, 51, 50, 34⟩, ⟨-10, 51, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 34 true (.gutter (20)) 2) 50 20 3 = [⟨20, 51, 50, 34⟩, ⟨90, 51, 50, 34⟩, ⟨160, 51, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 190 34 true (.gutter (20)) 1) (areaOn 60 80 (-5) 190 34 true (.gutter (20)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (15) 91 186 false (.left (-3)) 1 = ⟨-3, -121, 91, 186⟩ ∧ areaOn 60 80 (15) 91 186 false (.left (-3)) 2 = ⟨-3, -121, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 186 false (.left (-3)) 1) 91 0 1 = [⟨-3, -121, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 186 false (.left (-3)) 2) 91 0 1 = [⟨-3, -121, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 91 186 false (.left (-3)) 1) (areaOn 60 80 (15) 91 186 false (.left (-3)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (-5) 91 186 false (.left (-3)) 1 = ⟨-3, -101, 91, 186⟩ ∧ areaOn 60 80 (-5) 91 186 false (.left (-3)) 2 = ⟨-3, -101, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 186 false (.left (-3)) 1) 91 0 1 = [⟨-3, -101, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 186 false (.left (-3)) 2) 91 0 1 = [⟨-3, -101, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 91 186 false (.left (-3)) 1) (areaOn 60 80 (-5) 91 186 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (15) 190 58 false (.left (-3)) 1 = ⟨-3, 7, 190, 58⟩ ∧ areaOn 60 80 (15) 190 58 false (.left (-3)) 2 = ⟨-3, 7, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 58 false (.left (-3)) 1) 50 20 3 = [⟨-3, 7, 50, 58⟩, ⟨67, 7, 50, 58⟩, ⟨137, 7, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 58 false (.left (-3)) 2) 50 20 3 = [⟨-3, 7, 50, 58⟩, ⟨67, 7, 50, 58⟩, ⟨137, 7, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 190 58 false (.left (-3)) 1) (areaOn 60 80 (15) 190 58 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (-5) 190 58 false (.left (-3)) 1 = ⟨-3, 27, 190, 58⟩ ∧ areaOn 60 80 (-5) 190 58 false (.left (-3)) 2 = ⟨-3, 27, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 58 false (.left (-3)) 1) 50 20 3 = [⟨-3, 27, 50, 58⟩, ⟨67, 27, 50, 58⟩, ⟨137, 27, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 58 false (.left (-3)) 2) 50 20 3 = [⟨-3, 27, 50, 58⟩, ⟨67, 27, 50, 58⟩, ⟨137, 27, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 190 58 false (.left (-3)) 1) (areaOn 60 80 (-5) 190 58 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (15) 91 98 false (.left (-3)) 1 = ⟨-3, -33, 91, 98⟩ ∧ areaOn 60 80 (15) 91 98 false (.left (-3)) 2 = ⟨-3, -33, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 98 false (.left (-3)) 1) 91 0 1 = [⟨-3, -33, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 98 false (.left (-3)) 2) 91 0 1 = [⟨-3, -33, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 91 98 false (.left (-3)) 1) (areaOn 60 80 (15) 91 98 false (.left (-3)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (-5) 91 98 false (.left (-3)) 1 = ⟨-3, -13, 91, 98⟩ ∧ areaOn 60 80 (-5) 91 98 false (.left (-3)) 2 = ⟨-3, -13, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 98 false (.left (-3)) 1) 91 0 1 = [⟨-3, -13, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 98 false (.left (-3)) 2) 91 0 1 = [⟨-3, -13, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 91 98 false (.left (-3)) 1) (areaOn 60 80 (-5) 91 98 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (15) 190 34 false (.left (-3)) 1 = ⟨-3, 31, 190, 34⟩ ∧ areaOn 60 80 (15) 190 34 false (.left (-3)) 2 = ⟨-3, 31, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 34 false (.left (-3)) 1) 50 20 3 = [⟨-3, 31, 50, 34⟩, ⟨67, 31, 50, 34⟩, ⟨137, 31, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 34 false (.left (-3)) 2) 50 20 3 = [⟨-3, 31, 50, 34⟩, ⟨67, 31, 50, 34⟩, ⟨137, 31, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 190 34 false (.left (-3)) 1) (areaOn 60 80 (15) 190 34 false (.left (-3)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (-5) 190 34 false (.left (-3)) 1 = ⟨-3, 51, 190, 34⟩ ∧ areaOn 60 80 (-5) 190 34 false (.left (-3)) 2 = ⟨-3, 51, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 34 false (.left (-3)) 1) 50 20 3 = [⟨-3, 51, 50, 34⟩, ⟨67, 51, 50, 34⟩, ⟨137, 51, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 34 false (.left (-3)) 2) 50 20 3 = [⟨-3, 51, 50, 34⟩, ⟨67, 51, 50, 34⟩, ⟨137, 51, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 190 34 false (.left (-3)) 1) (areaOn 60 80 (-5) 190 34 false (.left (-3)) 2) = false := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.right (15)) 1 = ⟨35, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.right (15)) 2 = ⟨35, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 false (.right (15)) 1) (areaOn 60 80 (15) 10 10 false (.right (15)) 2) = true := by decide
example : size false 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.right (15)) 1 = ⟨35, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.right (15)) 2 = ⟨35, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : lineGrid false 10 16 1 = [9] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (15) 91 186 false (.right (15)) 1 = ⟨-46, -121, 91, 186⟩ ∧ areaOn 60 80 (15) 91 186 false (.right (15)) 2 = ⟨-46, -121, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 186 false (.right (15)) 1) 91 0 1 = [⟨-46, -121, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 186 false (.right (15)) 2) 91 0 1 = [⟨-46, -121, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 91 186 false (.right (15)) 1) (areaOn 60 80 (15) 91 186 false (.right (15)) 2) = false := by decide
example : size false 10 16 9 0 10 12 1 = (91, 186) := by decide
example : areaOn 60 80 (-5) 91 186 false (.right (15)) 1 = ⟨-46, -101, 91, 186⟩ ∧ areaOn 60 80 (-5) 91 186 false (.right (15)) 2 = ⟨-46, -101, 91, 186⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 186 false (.right (15)) 1) 91 0 1 = [⟨-46, -101, 91, 186⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 186 false (.right (15)) 2) 91 0 1 = [⟨-46, -101, 91, 186⟩] := by decide
example : lineGrid false 10 16 12 = [9, 25, 41, 57, 73, 89, 105, 121, 137, 153, 169, 185] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 91 186 false (.right (15)) 1) (areaOn 60 80 (-5) 91 186 false (.right (15)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (15) 190 58 false (.right (15)) 1 = ⟨-145, 7, 190, 58⟩ ∧ areaOn 60 80 (15) 190 58 false (.right (15)) 2 = ⟨-145, 7, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 58 false (.right (15)) 1) 50 20 3 = [⟨-145, 7, 50, 58⟩, ⟨-75, 7, 50, 58⟩, ⟨-5, 7, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 58 false (.right (15)) 2) 50 20 3 = [⟨-145, 7, 50, 58⟩, ⟨-75, 7, 50, 58⟩, ⟨-5, 7, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 190 58 false (.right (15)) 1) (areaOn 60 80 (15) 190 58 false (.right (15)) 2) = false := by decide
example : size false 10 16 10 20 5 4 3 = (190, 58) := by decide
example : areaOn 60 80 (-5) 190 58 false (.right (15)) 1 = ⟨-145, 27, 190, 58⟩ ∧ areaOn 60 80 (-5) 190 58 false (.right (15)) 2 = ⟨-145, 27, 190, 58⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 58 false (.right (15)) 1) 50 20 3 = [⟨-145, 27, 50, 58⟩, ⟨-75, 27, 50, 58⟩, ⟨-5, 27, 50, 58⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 58 false (.right (15)) 2) 50 20 3 = [⟨-145, 27, 50, 58⟩, ⟨-75, 27, 50, 58⟩, ⟨-5, 27, 50, 58⟩] := by decide
example : lineGrid false 10 16 4 = [9, 25, 41, 57] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 190 58 false (.right (15)) 1) (areaOn 60 80 (-5) 190 58 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.right (15)) 1 = ⟨35, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.right (15)) 2 = ⟨35, 55, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 false (.right (15)) 1) (areaOn 60 80 (15) 10 10 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.right (15)) 1 = ⟨35, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.right (15)) 2 = ⟨35, 75, 10, 10⟩ := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : columns false (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : lineGrid false 10 8 1 = [9] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (15) 91 98 false (.right (15)) 1 = ⟨-46, -33, 91, 98⟩ ∧ areaOn 60 80 (15) 91 98 false (.right (15)) 2 = ⟨-46, -33, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (15) 91 98 false (.right (15)) 1) 91 0 1 = [⟨-46, -33, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (15) 91 98 false (.right (15)) 2) 91 0 1 = [⟨-46, -33, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 91 98 false (.right (15)) 1) (areaOn 60 80 (15) 91 98 false (.right (15)) 2) = false := by decide
example : size false 10 8 9 0 10 12 1 = (91, 98) := by decide
example : areaOn 60 80 (-5) 91 98 false (.right (15)) 1 = ⟨-46, -13, 91, 98⟩ ∧ areaOn 60 80 (-5) 91 98 false (.right (15)) 2 = ⟨-46, -13, 91, 98⟩ := by decide
example : columns false (areaOn 60 80 (-5) 91 98 false (.right (15)) 1) 91 0 1 = [⟨-46, -13, 91, 98⟩] := by decide
example : columns false (areaOn 60 80 (-5) 91 98 false (.right (15)) 2) 91 0 1 = [⟨-46, -13, 91, 98⟩] := by decide
example : lineGrid false 10 8 12 = [9, 17, 25, 33, 41, 49, 57, 65, 73, 81, 89, 97] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 91 98 false (.right (15)) 1) (areaOn 60 80 (-5) 91 98 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (15) 190 34 false (.right (15)) 1 = ⟨-145, 31, 190, 34⟩ ∧ areaOn 60 80 (15) 190 34 false (.right (15)) 2 = ⟨-145, 31, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (15) 190 34 false (.right (15)) 1) 50 20 3 = [⟨-145, 31, 50, 34⟩, ⟨-75, 31, 50, 34⟩, ⟨-5, 31, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (15) 190 34 false (.right (15)) 2) 50 20 3 = [⟨-145, 31, 50, 34⟩, ⟨-75, 31, 50, 34⟩, ⟨-5, 31, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 190 34 false (.right (15)) 1) (areaOn 60 80 (15) 190 34 false (.right (15)) 2) = false := by decide
example : size false 10 8 10 20 5 4 3 = (190, 34) := by decide
example : areaOn 60 80 (-5) 190 34 false (.right (15)) 1 = ⟨-145, 51, 190, 34⟩ ∧ areaOn 60 80 (-5) 190 34 false (.right (15)) 2 = ⟨-145, 51, 190, 34⟩ := by decide
example : columns false (areaOn 60 80 (-5) 190 34 false (.right (15)) 1) 50 20 3 = [⟨-145, 51, 50, 34⟩, ⟨-75, 51, 50, 34⟩, ⟨-5, 51, 50, 34⟩] := by decide
example : columns false (areaOn 60 80 (-5) 190 34 false (.right (15)) 2) 50 20 3 = [⟨-145, 51, 50, 34⟩, ⟨-75, 51, 50, 34⟩, ⟨-5, 51, 50, 34⟩] := by decide
example : lineGrid false 10 8 4 = [9, 17, 25, 33] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 190 34 false (.right (15)) 1) (areaOn 60 80 (-5) 190 34 false (.right (15)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.gutter (20)) 2 = ⟨30, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) = true := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2 = ⟨30, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (15) 186 91 false (.gutter (20)) 1 = ⟨20, -26, 186, 91⟩ ∧ areaOn 60 80 (15) 186 91 false (.gutter (20)) 2 = ⟨-146, -26, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 186 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, -26, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 186 91 false (.gutter (20)) 2) 91 0 1 = [⟨-146, -26, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 186 91 false (.gutter (20)) 1) (areaOn 60 80 (15) 186 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (-5) 186 91 false (.gutter (20)) 1 = ⟨20, -6, 186, 91⟩ ∧ areaOn 60 80 (-5) 186 91 false (.gutter (20)) 2 = ⟨-146, -6, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 186 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, -6, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 186 91 false (.gutter (20)) 2) 91 0 1 = [⟨-146, -6, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 186 91 false (.gutter (20)) 1) (areaOn 60 80 (-5) 186 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (15) 58 190 false (.gutter (20)) 1 = ⟨20, -125, 58, 190⟩ ∧ areaOn 60 80 (15) 58 190 false (.gutter (20)) 2 = ⟨-18, -125, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 58 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 15, 58, 50⟩, ⟨20, -55, 58, 50⟩, ⟨20, -125, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 58 190 false (.gutter (20)) 2) 50 20 3 = [⟨-18, 15, 58, 50⟩, ⟨-18, -55, 58, 50⟩, ⟨-18, -125, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 58 190 false (.gutter (20)) 1) (areaOn 60 80 (15) 58 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (-5) 58 190 false (.gutter (20)) 1 = ⟨20, -105, 58, 190⟩ ∧ areaOn 60 80 (-5) 58 190 false (.gutter (20)) 2 = ⟨-18, -105, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 58 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 35, 58, 50⟩, ⟨20, -35, 58, 50⟩, ⟨20, -105, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 58 190 false (.gutter (20)) 2) 50 20 3 = [⟨-18, 35, 58, 50⟩, ⟨-18, -35, 58, 50⟩, ⟨-18, -105, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 58 190 false (.gutter (20)) 1) (areaOn 60 80 (-5) 58 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.gutter (20)) 1 = ⟨20, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.gutter (20)) 2 = ⟨30, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1 = ⟨20, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2 = ⟨30, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (15) 98 91 false (.gutter (20)) 1 = ⟨20, -26, 98, 91⟩ ∧ areaOn 60 80 (15) 98 91 false (.gutter (20)) 2 = ⟨-58, -26, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 98 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, -26, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 98 91 false (.gutter (20)) 2) 91 0 1 = [⟨-58, -26, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 98 91 false (.gutter (20)) 1) (areaOn 60 80 (15) 98 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (-5) 98 91 false (.gutter (20)) 1 = ⟨20, -6, 98, 91⟩ ∧ areaOn 60 80 (-5) 98 91 false (.gutter (20)) 2 = ⟨-58, -6, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 98 91 false (.gutter (20)) 1) 91 0 1 = [⟨20, -6, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 98 91 false (.gutter (20)) 2) 91 0 1 = [⟨-58, -6, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 98 91 false (.gutter (20)) 1) (areaOn 60 80 (-5) 98 91 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (15) 34 190 false (.gutter (20)) 1 = ⟨20, -125, 34, 190⟩ ∧ areaOn 60 80 (15) 34 190 false (.gutter (20)) 2 = ⟨6, -125, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 34 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 15, 34, 50⟩, ⟨20, -55, 34, 50⟩, ⟨20, -125, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 34 190 false (.gutter (20)) 2) 50 20 3 = [⟨6, 15, 34, 50⟩, ⟨6, -55, 34, 50⟩, ⟨6, -125, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 34 190 false (.gutter (20)) 1) (areaOn 60 80 (15) 34 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (-5) 34 190 false (.gutter (20)) 1 = ⟨20, -105, 34, 190⟩ ∧ areaOn 60 80 (-5) 34 190 false (.gutter (20)) 2 = ⟨6, -105, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 34 190 false (.gutter (20)) 1) 50 20 3 = [⟨20, 35, 34, 50⟩, ⟨20, -35, 34, 50⟩, ⟨20, -105, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 34 190 false (.gutter (20)) 2) 50 20 3 = [⟨6, 35, 34, 50⟩, ⟨6, -35, 34, 50⟩, ⟨6, -105, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 34 190 false (.gutter (20)) 1) (areaOn 60 80 (-5) 34 190 false (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 true (.gutter (20)) 1 = ⟨30, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) = true := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1 = ⟨30, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (15) 186 91 true (.gutter (20)) 1 = ⟨-146, -26, 186, 91⟩ ∧ areaOn 60 80 (15) 186 91 true (.gutter (20)) 2 = ⟨20, -26, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 186 91 true (.gutter (20)) 1) 91 0 1 = [⟨-146, -26, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 186 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, -26, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 186 91 true (.gutter (20)) 1) (areaOn 60 80 (15) 186 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (-5) 186 91 true (.gutter (20)) 1 = ⟨-146, -6, 186, 91⟩ ∧ areaOn 60 80 (-5) 186 91 true (.gutter (20)) 2 = ⟨20, -6, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 186 91 true (.gutter (20)) 1) 91 0 1 = [⟨-146, -6, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 186 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, -6, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 186 91 true (.gutter (20)) 1) (areaOn 60 80 (-5) 186 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (15) 58 190 true (.gutter (20)) 1 = ⟨-18, -125, 58, 190⟩ ∧ areaOn 60 80 (15) 58 190 true (.gutter (20)) 2 = ⟨20, -125, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 58 190 true (.gutter (20)) 1) 50 20 3 = [⟨-18, 15, 58, 50⟩, ⟨-18, -55, 58, 50⟩, ⟨-18, -125, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 58 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 15, 58, 50⟩, ⟨20, -55, 58, 50⟩, ⟨20, -125, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 58 190 true (.gutter (20)) 1) (areaOn 60 80 (15) 58 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (-5) 58 190 true (.gutter (20)) 1 = ⟨-18, -105, 58, 190⟩ ∧ areaOn 60 80 (-5) 58 190 true (.gutter (20)) 2 = ⟨20, -105, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 58 190 true (.gutter (20)) 1) 50 20 3 = [⟨-18, 35, 58, 50⟩, ⟨-18, -35, 58, 50⟩, ⟨-18, -105, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 58 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 35, 58, 50⟩, ⟨20, -35, 58, 50⟩, ⟨20, -105, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 58 190 true (.gutter (20)) 1) (areaOn 60 80 (-5) 58 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 true (.gutter (20)) 1 = ⟨30, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 true (.gutter (20)) 2 = ⟨20, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 55, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (15) 10 10 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1 = ⟨30, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2 = ⟨20, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) 10 0 1 = [⟨30, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) 10 0 1 = [⟨20, 75, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 1) (areaOn 60 80 (-5) 10 10 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (15) 98 91 true (.gutter (20)) 1 = ⟨-58, -26, 98, 91⟩ ∧ areaOn 60 80 (15) 98 91 true (.gutter (20)) 2 = ⟨20, -26, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 98 91 true (.gutter (20)) 1) 91 0 1 = [⟨-58, -26, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 98 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, -26, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 98 91 true (.gutter (20)) 1) (areaOn 60 80 (15) 98 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (-5) 98 91 true (.gutter (20)) 1 = ⟨-58, -6, 98, 91⟩ ∧ areaOn 60 80 (-5) 98 91 true (.gutter (20)) 2 = ⟨20, -6, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 98 91 true (.gutter (20)) 1) 91 0 1 = [⟨-58, -6, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 98 91 true (.gutter (20)) 2) 91 0 1 = [⟨20, -6, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 98 91 true (.gutter (20)) 1) (areaOn 60 80 (-5) 98 91 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (15) 34 190 true (.gutter (20)) 1 = ⟨6, -125, 34, 190⟩ ∧ areaOn 60 80 (15) 34 190 true (.gutter (20)) 2 = ⟨20, -125, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 34 190 true (.gutter (20)) 1) 50 20 3 = [⟨6, 15, 34, 50⟩, ⟨6, -55, 34, 50⟩, ⟨6, -125, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 34 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 15, 34, 50⟩, ⟨20, -55, 34, 50⟩, ⟨20, -125, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 34 190 true (.gutter (20)) 1) (areaOn 60 80 (15) 34 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (-5) 34 190 true (.gutter (20)) 1 = ⟨6, -105, 34, 190⟩ ∧ areaOn 60 80 (-5) 34 190 true (.gutter (20)) 2 = ⟨20, -105, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 34 190 true (.gutter (20)) 1) 50 20 3 = [⟨6, 35, 34, 50⟩, ⟨6, -35, 34, 50⟩, ⟨6, -105, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 34 190 true (.gutter (20)) 2) 50 20 3 = [⟨20, 35, 34, 50⟩, ⟨20, -35, 34, 50⟩, ⟨20, -105, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 34 190 true (.gutter (20)) 1) (areaOn 60 80 (-5) 34 190 true (.gutter (20)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (15) 186 91 false (.left (-3)) 1 = ⟨-3, -26, 186, 91⟩ ∧ areaOn 60 80 (15) 186 91 false (.left (-3)) 2 = ⟨-3, -26, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 186 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, -26, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 186 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, -26, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 186 91 false (.left (-3)) 1) (areaOn 60 80 (15) 186 91 false (.left (-3)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (-5) 186 91 false (.left (-3)) 1 = ⟨-3, -6, 186, 91⟩ ∧ areaOn 60 80 (-5) 186 91 false (.left (-3)) 2 = ⟨-3, -6, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 186 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, -6, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 186 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, -6, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 186 91 false (.left (-3)) 1) (areaOn 60 80 (-5) 186 91 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (15) 58 190 false (.left (-3)) 1 = ⟨-3, -125, 58, 190⟩ ∧ areaOn 60 80 (15) 58 190 false (.left (-3)) 2 = ⟨-3, -125, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 58 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 15, 58, 50⟩, ⟨-3, -55, 58, 50⟩, ⟨-3, -125, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 58 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 15, 58, 50⟩, ⟨-3, -55, 58, 50⟩, ⟨-3, -125, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 58 190 false (.left (-3)) 1) (areaOn 60 80 (15) 58 190 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (-5) 58 190 false (.left (-3)) 1 = ⟨-3, -105, 58, 190⟩ ∧ areaOn 60 80 (-5) 58 190 false (.left (-3)) 2 = ⟨-3, -105, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 58 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 35, 58, 50⟩, ⟨-3, -35, 58, 50⟩, ⟨-3, -105, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 58 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 35, 58, 50⟩, ⟨-3, -35, 58, 50⟩, ⟨-3, -105, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 58 190 false (.left (-3)) 1) (areaOn 60 80 (-5) 58 190 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.left (-3)) 1 = ⟨-3, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.left (-3)) 2 = ⟨-3, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 55, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 false (.left (-3)) 1) (areaOn 60 80 (15) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.left (-3)) 1 = ⟨-3, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.left (-3)) 2 = ⟨-3, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) 10 0 1 = [⟨-3, 75, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 false (.left (-3)) 1) (areaOn 60 80 (-5) 10 10 false (.left (-3)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (15) 98 91 false (.left (-3)) 1 = ⟨-3, -26, 98, 91⟩ ∧ areaOn 60 80 (15) 98 91 false (.left (-3)) 2 = ⟨-3, -26, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 98 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, -26, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 98 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, -26, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 98 91 false (.left (-3)) 1) (areaOn 60 80 (15) 98 91 false (.left (-3)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (-5) 98 91 false (.left (-3)) 1 = ⟨-3, -6, 98, 91⟩ ∧ areaOn 60 80 (-5) 98 91 false (.left (-3)) 2 = ⟨-3, -6, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 98 91 false (.left (-3)) 1) 91 0 1 = [⟨-3, -6, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 98 91 false (.left (-3)) 2) 91 0 1 = [⟨-3, -6, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 98 91 false (.left (-3)) 1) (areaOn 60 80 (-5) 98 91 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (15) 34 190 false (.left (-3)) 1 = ⟨-3, -125, 34, 190⟩ ∧ areaOn 60 80 (15) 34 190 false (.left (-3)) 2 = ⟨-3, -125, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 34 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 15, 34, 50⟩, ⟨-3, -55, 34, 50⟩, ⟨-3, -125, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 34 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 15, 34, 50⟩, ⟨-3, -55, 34, 50⟩, ⟨-3, -125, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 34 190 false (.left (-3)) 1) (areaOn 60 80 (15) 34 190 false (.left (-3)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (-5) 34 190 false (.left (-3)) 1 = ⟨-3, -105, 34, 190⟩ ∧ areaOn 60 80 (-5) 34 190 false (.left (-3)) 2 = ⟨-3, -105, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 34 190 false (.left (-3)) 1) 50 20 3 = [⟨-3, 35, 34, 50⟩, ⟨-3, -35, 34, 50⟩, ⟨-3, -105, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 34 190 false (.left (-3)) 2) 50 20 3 = [⟨-3, 35, 34, 50⟩, ⟨-3, -35, 34, 50⟩, ⟨-3, -105, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 34 190 false (.left (-3)) 1) (areaOn 60 80 (-5) 34 190 false (.left (-3)) 2) = false := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.right (15)) 1 = ⟨35, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.right (15)) 2 = ⟨35, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (15) 10 10 false (.right (15)) 1) (areaOn 60 80 (15) 10 10 false (.right (15)) 2) = true := by decide
example : size true 10 16 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.right (15)) 1 = ⟨35, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.right (15)) 2 = ⟨35, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : lineGrid true 10 16 1 = [5] := by decide
example : accepted 60 80 10 16 1 1 1 (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (15) 186 91 false (.right (15)) 1 = ⟨-141, -26, 186, 91⟩ ∧ areaOn 60 80 (15) 186 91 false (.right (15)) 2 = ⟨-141, -26, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 186 91 false (.right (15)) 1) 91 0 1 = [⟨-141, -26, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 186 91 false (.right (15)) 2) 91 0 1 = [⟨-141, -26, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (15) 186 91 false (.right (15)) 1) (areaOn 60 80 (15) 186 91 false (.right (15)) 2) = false := by decide
example : size true 10 16 9 0 10 12 1 = (186, 91) := by decide
example : areaOn 60 80 (-5) 186 91 false (.right (15)) 1 = ⟨-141, -6, 186, 91⟩ ∧ areaOn 60 80 (-5) 186 91 false (.right (15)) 2 = ⟨-141, -6, 186, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 186 91 false (.right (15)) 1) 91 0 1 = [⟨-141, -6, 186, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 186 91 false (.right (15)) 2) 91 0 1 = [⟨-141, -6, 186, 91⟩] := by decide
example : lineGrid true 10 16 12 = [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181] := by decide
example : accepted 60 80 10 16 10 12 1 (areaOn 60 80 (-5) 186 91 false (.right (15)) 1) (areaOn 60 80 (-5) 186 91 false (.right (15)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (15) 58 190 false (.right (15)) 1 = ⟨-13, -125, 58, 190⟩ ∧ areaOn 60 80 (15) 58 190 false (.right (15)) 2 = ⟨-13, -125, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 58 190 false (.right (15)) 1) 50 20 3 = [⟨-13, 15, 58, 50⟩, ⟨-13, -55, 58, 50⟩, ⟨-13, -125, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 58 190 false (.right (15)) 2) 50 20 3 = [⟨-13, 15, 58, 50⟩, ⟨-13, -55, 58, 50⟩, ⟨-13, -125, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (15) 58 190 false (.right (15)) 1) (areaOn 60 80 (15) 58 190 false (.right (15)) 2) = false := by decide
example : size true 10 16 10 20 5 4 3 = (58, 190) := by decide
example : areaOn 60 80 (-5) 58 190 false (.right (15)) 1 = ⟨-13, -105, 58, 190⟩ ∧ areaOn 60 80 (-5) 58 190 false (.right (15)) 2 = ⟨-13, -105, 58, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 58 190 false (.right (15)) 1) 50 20 3 = [⟨-13, 35, 58, 50⟩, ⟨-13, -35, 58, 50⟩, ⟨-13, -105, 58, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 58 190 false (.right (15)) 2) 50 20 3 = [⟨-13, 35, 58, 50⟩, ⟨-13, -35, 58, 50⟩, ⟨-13, -105, 58, 50⟩] := by decide
example : lineGrid true 10 16 4 = [5, 21, 37, 53] := by decide
example : accepted 60 80 10 16 5 4 3 (areaOn 60 80 (-5) 58 190 false (.right (15)) 1) (areaOn 60 80 (-5) 58 190 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (15) 10 10 false (.right (15)) 1 = ⟨35, 55, 10, 10⟩ ∧ areaOn 60 80 (15) 10 10 false (.right (15)) 2 = ⟨35, 55, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (15) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 55, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (15) 10 10 false (.right (15)) 1) (areaOn 60 80 (15) 10 10 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 0 1 1 1 = (10, 10) := by decide
example : areaOn 60 80 (-5) 10 10 false (.right (15)) 1 = ⟨35, 75, 10, 10⟩ ∧ areaOn 60 80 (-5) 10 10 false (.right (15)) 2 = ⟨35, 75, 10, 10⟩ := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : columns true (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) 10 0 1 = [⟨35, 75, 10, 10⟩] := by decide
example : lineGrid true 10 8 1 = [5] := by decide
example : accepted 60 80 10 8 1 1 1 (areaOn 60 80 (-5) 10 10 false (.right (15)) 1) (areaOn 60 80 (-5) 10 10 false (.right (15)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (15) 98 91 false (.right (15)) 1 = ⟨-53, -26, 98, 91⟩ ∧ areaOn 60 80 (15) 98 91 false (.right (15)) 2 = ⟨-53, -26, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (15) 98 91 false (.right (15)) 1) 91 0 1 = [⟨-53, -26, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (15) 98 91 false (.right (15)) 2) 91 0 1 = [⟨-53, -26, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (15) 98 91 false (.right (15)) 1) (areaOn 60 80 (15) 98 91 false (.right (15)) 2) = false := by decide
example : size true 10 8 9 0 10 12 1 = (98, 91) := by decide
example : areaOn 60 80 (-5) 98 91 false (.right (15)) 1 = ⟨-53, -6, 98, 91⟩ ∧ areaOn 60 80 (-5) 98 91 false (.right (15)) 2 = ⟨-53, -6, 98, 91⟩ := by decide
example : columns true (areaOn 60 80 (-5) 98 91 false (.right (15)) 1) 91 0 1 = [⟨-53, -6, 98, 91⟩] := by decide
example : columns true (areaOn 60 80 (-5) 98 91 false (.right (15)) 2) 91 0 1 = [⟨-53, -6, 98, 91⟩] := by decide
example : lineGrid true 10 8 12 = [5, 13, 21, 29, 37, 45, 53, 61, 69, 77, 85, 93] := by decide
example : accepted 60 80 10 8 10 12 1 (areaOn 60 80 (-5) 98 91 false (.right (15)) 1) (areaOn 60 80 (-5) 98 91 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (15) 34 190 false (.right (15)) 1 = ⟨11, -125, 34, 190⟩ ∧ areaOn 60 80 (15) 34 190 false (.right (15)) 2 = ⟨11, -125, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (15) 34 190 false (.right (15)) 1) 50 20 3 = [⟨11, 15, 34, 50⟩, ⟨11, -55, 34, 50⟩, ⟨11, -125, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (15) 34 190 false (.right (15)) 2) 50 20 3 = [⟨11, 15, 34, 50⟩, ⟨11, -55, 34, 50⟩, ⟨11, -125, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (15) 34 190 false (.right (15)) 1) (areaOn 60 80 (15) 34 190 false (.right (15)) 2) = false := by decide
example : size true 10 8 10 20 5 4 3 = (34, 190) := by decide
example : areaOn 60 80 (-5) 34 190 false (.right (15)) 1 = ⟨11, -105, 34, 190⟩ ∧ areaOn 60 80 (-5) 34 190 false (.right (15)) 2 = ⟨11, -105, 34, 190⟩ := by decide
example : columns true (areaOn 60 80 (-5) 34 190 false (.right (15)) 1) 50 20 3 = [⟨11, 35, 34, 50⟩, ⟨11, -35, 34, 50⟩, ⟨11, -105, 34, 50⟩] := by decide
example : columns true (areaOn 60 80 (-5) 34 190 false (.right (15)) 2) 50 20 3 = [⟨11, 35, 34, 50⟩, ⟨11, -35, 34, 50⟩, ⟨11, -105, 34, 50⟩] := by decide
example : lineGrid true 10 8 4 = [5, 13, 21, 29] := by decide
example : accepted 60 80 10 8 5 4 3 (areaOn 60 80 (-5) 34 190 false (.right (15)) 1) (areaOn 60 80 (-5) 34 190 false (.right (15)) 2) = false := by decide
example : lineGrid false 1 6 2 = [1, 7] := by decide
example : lineGrid true 1 6 2 = [0, 6] := by decide
example : lineGrid false 3 8 2 = [3, 11] := by decide
example : lineGrid true 3 8 2 = [1, 9] := by decide
example : lineGrid false 7 12 2 = [6, 18] := by decide
example : lineGrid true 7 12 2 = [3, 15] := by decide
example : lineGrid false 9 14 2 = [8, 22] := by decide
example : lineGrid true 9 14 2 = [4, 18] := by decide
example : lineGrid false 13 18 2 = [11, 29] := by decide
example : lineGrid true 13 18 2 = [6, 24] := by decide
example : lineGrid false 25 30 2 = [22, 52] := by decide
example : lineGrid true 25 30 2 = [12, 42] := by decide
example : lineGrid false 100 105 2 = [88, 193] := by decide
example : lineGrid true 100 105 2 = [50, 155] := by decide
example : lineGrid false 589824 589829 2 = [519045, 1108874] := by decide
example : lineGrid true 589824 589829 2 = [294912, 884741] := by decide
example : lineGrid false 655360 655365 2 = [576717, 1232082] := by decide
example : lineGrid true 655360 655365 2 = [327680, 983045] := by decide
example : lineGrid false 851968 851973 2 = [749732, 1601705] := by decide
example : lineGrid true 851968 851973 2 = [425984, 1277957] := by decide

example (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (d : Int) :
    (areaOn pw ph top w h bindingRight (.gutter d) 1).x + (areaOn pw ph top w h bindingRight (.gutter d) 2).x + w = pw ∧
      (areaOn pw ph top w h bindingRight (.gutter d) 1).y = (areaOn pw ph top w h bindingRight (.gutter d) 2).y :=
  root_adr0352_i5_area_mirror pw ph top w h bindingRight d
example (r : Rect) (len gap cols i : Nat) (hw : r.w = extent len gap cols) (hi : i < cols) :
    (column false r len gap (cols - 1)).x + len = r.x + r.w :=
  (root_adr0352_i5_columns_horizontal r len gap cols i hw hi).2.2.2
example (r : Rect) (len gap cols i : Nat) (hh : r.h = extent len gap cols) (hi : i < cols) :
    (column true r len gap (cols - 1)).y = r.y :=
  (root_adr0352_i5_columns_vertical r len gap cols i hh hi).2.2.2
example (vertical : Bool) (fs pitch lines i : Nat) (hi : i < lines) :
    line vertical fs pitch i - lead vertical fs + fs ≤ lineDepth fs pitch lines :=
  (root_adr0352_i5_grid_inside vertical fs pitch lines i hi).2
