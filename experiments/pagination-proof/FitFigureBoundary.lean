import FitFigure
open FitFigure HeadingBlock
set_option autoImplicit false

/-! The room: no lines, one line, a caption as tall as the lines and taller. -/
example : acrossMax 0 3 2 none = 0 := by decide
example : acrossMax 0 3 2 (some 0) = 0 := by decide
example : acrossMax 0 3 2 (some 1) = 0 := by decide
example : acrossMax 0 3 2 (some 3) = 0 := by decide
example : acrossMax 0 3 2 (some 4) = 0 := by decide
example : acrossMax 0 5 5 none = 0 := by decide
example : acrossMax 0 5 5 (some 0) = 0 := by decide
example : acrossMax 0 5 5 (some 1) = 0 := by decide
example : acrossMax 0 5 5 (some 3) = 0 := by decide
example : acrossMax 0 5 5 (some 4) = 0 := by decide
example : acrossMax 1 3 2 none = 2 := by decide
example : acrossMax 1 3 2 (some 0) = 3 := by decide
example : acrossMax 1 3 2 (some 1) = 0 := by decide
example : acrossMax 1 3 2 (some 3) = 0 := by decide
example : acrossMax 1 3 2 (some 4) = 0 := by decide
example : acrossMax 1 5 5 none = 5 := by decide
example : acrossMax 1 5 5 (some 0) = 5 := by decide
example : acrossMax 1 5 5 (some 1) = 0 := by decide
example : acrossMax 1 5 5 (some 3) = 0 := by decide
example : acrossMax 1 5 5 (some 4) = 0 := by decide
example : acrossMax 3 3 2 none = 8 := by decide
example : acrossMax 3 3 2 (some 0) = 9 := by decide
example : acrossMax 3 3 2 (some 1) = 6 := by decide
example : acrossMax 3 3 2 (some 3) = 0 := by decide
example : acrossMax 3 3 2 (some 4) = 0 := by decide
example : acrossMax 3 5 5 none = 15 := by decide
example : acrossMax 3 5 5 (some 0) = 15 := by decide
example : acrossMax 3 5 5 (some 1) = 10 := by decide
example : acrossMax 3 5 5 (some 3) = 0 := by decide
example : acrossMax 3 5 5 (some 4) = 0 := by decide

/-! The fit: under, exactly at and over the room, ratios above and below 1. -/
example : fit 1 1 0 0 = (0, 0, false) := by decide
example : fit 1 1 0 4 = (0, 0, false) := by decide
example : fit 1 1 0 6 = (0, 0, false) := by decide
example : fit 1 1 0 9 = (0, 0, false) := by decide
example : fit 1 1 3 0 = (0, 0, true) := by decide
example : fit 1 1 3 4 = (3, 3, false) := by decide
example : fit 1 1 3 6 = (3, 3, false) := by decide
example : fit 1 1 3 9 = (3, 3, false) := by decide
example : fit 1 1 6 0 = (0, 0, true) := by decide
example : fit 1 1 6 4 = (4, 4, true) := by decide
example : fit 1 1 6 6 = (6, 6, false) := by decide
example : fit 1 1 6 9 = (6, 6, false) := by decide
example : fit 1 1 10 0 = (0, 0, true) := by decide
example : fit 1 1 10 4 = (4, 4, true) := by decide
example : fit 1 1 10 6 = (6, 6, true) := by decide
example : fit 1 1 10 9 = (9, 9, true) := by decide
example : fit 2 3 0 0 = (0, 0, false) := by decide
example : fit 2 3 0 4 = (0, 0, false) := by decide
example : fit 2 3 0 6 = (0, 0, false) := by decide
example : fit 2 3 0 9 = (0, 0, false) := by decide
example : fit 2 3 3 0 = (0, 0, true) := by decide
example : fit 2 3 3 4 = (3, 2, false) := by decide
example : fit 2 3 3 6 = (3, 2, false) := by decide
example : fit 2 3 3 9 = (3, 2, false) := by decide
example : fit 2 3 6 0 = (0, 0, true) := by decide
example : fit 2 3 6 4 = (6, 4, false) := by decide
example : fit 2 3 6 6 = (6, 4, false) := by decide
example : fit 2 3 6 9 = (6, 4, false) := by decide
example : fit 2 3 10 0 = (0, 0, true) := by decide
example : fit 2 3 10 4 = (6, 4, true) := by decide
example : fit 2 3 10 6 = (10, 6, false) := by decide
example : fit 2 3 10 9 = (10, 6, false) := by decide
example : fit 3 2 0 0 = (0, 0, false) := by decide
example : fit 3 2 0 4 = (0, 0, false) := by decide
example : fit 3 2 0 6 = (0, 0, false) := by decide
example : fit 3 2 0 9 = (0, 0, false) := by decide
example : fit 3 2 3 0 = (0, 0, true) := by decide
example : fit 3 2 3 4 = (3, 4, false) := by decide
example : fit 3 2 3 6 = (3, 4, false) := by decide
example : fit 3 2 3 9 = (3, 4, false) := by decide
example : fit 3 2 6 0 = (0, 0, true) := by decide
example : fit 3 2 6 4 = (2, 4, true) := by decide
example : fit 3 2 6 6 = (4, 6, true) := by decide
example : fit 3 2 6 9 = (6, 9, false) := by decide
example : fit 3 2 10 0 = (0, 0, true) := by decide
example : fit 3 2 10 4 = (2, 4, true) := by decide
example : fit 3 2 10 6 = (4, 6, true) := by decide
example : fit 3 2 10 9 = (6, 9, true) := by decide

/-! The widths: percentages and zw, with exact halves. -/
example : percentWidth 0 50 1 = 0 := by decide
example : percentWidth 0 333 10 = 0 := by decide
example : percentWidth 0 100 1 = 0 := by decide
example : percentWidth 0 125 10 = 0 := by decide
example : percentWidth 7 50 1 = 3 := by decide
example : percentWidth 7 333 10 = 2 := by decide
example : percentWidth 7 100 1 = 7 := by decide
example : percentWidth 7 125 10 = 0 := by decide
example : percentWidth 100 50 1 = 50 := by decide
example : percentWidth 100 333 10 = 33 := by decide
example : percentWidth 100 100 1 = 100 := by decide
example : percentWidth 100 125 10 = 12 := by decide
example : percentWidth 333 50 1 = 166 := by decide
example : percentWidth 333 333 10 = 110 := by decide
example : percentWidth 333 100 1 = 333 := by decide
example : percentWidth 333 125 10 = 41 := by decide
example : zwWidth 1 1 1 = 1 := by decide
example : zwWidth 1 5 2 = 2 := by decide
example : zwWidth 1 13 4 = 3 := by decide
example : zwWidth 1 1 2 = 0 := by decide
example : zwWidth 2 1 1 = 2 := by decide
example : zwWidth 2 5 2 = 5 := by decide
example : zwWidth 2 13 4 = 6 := by decide
example : zwWidth 2 1 2 = 1 := by decide
example : zwWidth 10 1 1 = 10 := by decide
example : zwWidth 10 5 2 = 25 := by decide
example : zwWidth 10 13 4 = 32 := by decide
example : zwWidth 10 1 2 = 5 := by decide
example : zwWidth 11 1 1 = 11 := by decide
example : zwWidth 11 5 2 = 28 := by decide
example : zwWidth 11 13 4 = 36 := by decide
example : zwWidth 11 1 2 = 6 := by decide

example (num den along0 room : Nat) : (fit num den along0 room).2.1 ≤ room :=
  root_adr0352_i5_fit_room num den along0 room
example (num den along0 room : Nat) (h : along0 * num / den ≤ room) :
    fit num den along0 room = (along0, along0 * num / den, false) :=
  root_adr0352_i5_fit_keeps num den along0 room h
example (num den along0 room : Nat) (hd : 0 < den) (h : room < along0 * num / den) :
    (fit num den along0 room).1 < along0 :=
  root_adr0352_i5_fit_narrower num den along0 room hd h
example (num den along0 room : Nat) (hn : 0 < num) (h : room < along0 * num / den) :
    (fit num den along0 room).1 * num ≤ room * den ∧ room * den < ((fit num den along0 room).1 + 1) * num :=
  root_adr0352_i5_fit_proportion num den along0 room hn h
example (num den along0 room room' : Nat) (hn : 0 < num) (hd : 0 < den) (hr : room ≤ room') :
    (fit num den along0 room).1 ≤ (fit num den along0 room').1 :=
  root_adr0352_i5_fit_mono num den along0 room room' hn hd hr
example (measure pn pd : Nat) (hd : 0 < pd) (h : pn ≤ 100 * pd) : percentWidth measure pn pd ≤ measure :=
  root_adr0352_i5_percent_within measure pn pd hd h
