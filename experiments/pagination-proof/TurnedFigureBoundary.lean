import TurnedFigure
open TurnedFigure FitFigure UnitsFrame
set_option autoImplicit false

/-! Turned figures: widths under and over the frame, ratios above and below 1, captions of 0 to 3 lines. -/
example : turned 1 1 5 40 30 3 5 none = (5, 5, false) := by decide
example : turned 1 1 5 40 30 3 5 (some 1) = (5, 5, false) := by decide
example : turned 1 1 5 40 30 3 5 (some 3) = (5, 5, false) := by decide
example : turned 1 1 40 40 30 3 5 none = (28, 28, true) := by decide
example : turned 1 1 40 40 30 3 5 (some 1) = (25, 25, true) := by decide
example : turned 1 1 40 40 30 3 5 (some 3) = (15, 15, true) := by decide
example : turned 1 1 80 40 30 3 5 none = (28, 28, true) := by decide
example : turned 1 1 80 40 30 3 5 (some 1) = (25, 25, true) := by decide
example : turned 1 1 80 40 30 3 5 (some 3) = (15, 15, true) := by decide
example : turned 3 2 5 40 30 3 5 none = (5, 7, false) := by decide
example : turned 3 2 5 40 30 3 5 (some 1) = (5, 7, false) := by decide
example : turned 3 2 5 40 30 3 5 (some 3) = (5, 7, false) := by decide
example : turned 3 2 40 40 30 3 5 none = (18, 28, true) := by decide
example : turned 3 2 40 40 30 3 5 (some 1) = (16, 25, true) := by decide
example : turned 3 2 40 40 30 3 5 (some 3) = (10, 15, true) := by decide
example : turned 3 2 80 40 30 3 5 none = (18, 28, true) := by decide
example : turned 3 2 80 40 30 3 5 (some 1) = (16, 25, true) := by decide
example : turned 3 2 80 40 30 3 5 (some 3) = (10, 15, true) := by decide
example : turned 1 3 5 40 30 3 5 none = (5, 1, false) := by decide
example : turned 1 3 5 40 30 3 5 (some 1) = (5, 1, false) := by decide
example : turned 1 3 5 40 30 3 5 (some 3) = (5, 1, false) := by decide
example : turned 1 3 40 40 30 3 5 none = (40, 13, false) := by decide
example : turned 1 3 40 40 30 3 5 (some 1) = (40, 13, false) := by decide
example : turned 1 3 40 40 30 3 5 (some 3) = (40, 13, false) := by decide
example : turned 1 3 80 40 30 3 5 none = (40, 13, false) := by decide
example : turned 1 3 80 40 30 3 5 (some 1) = (40, 13, false) := by decide
example : turned 1 3 80 40 30 3 5 (some 3) = (40, 13, false) := by decide
example : turned 1 1 5 20 13 2 4 none = (5, 5, false) := by decide
example : turned 1 1 5 20 13 2 4 (some 1) = (5, 5, false) := by decide
example : turned 1 1 5 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 1 1 20 20 13 2 4 none = (10, 10, true) := by decide
example : turned 1 1 20 20 13 2 4 (some 1) = (8, 8, true) := by decide
example : turned 1 1 20 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 1 1 40 20 13 2 4 none = (10, 10, true) := by decide
example : turned 1 1 40 20 13 2 4 (some 1) = (8, 8, true) := by decide
example : turned 1 1 40 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 3 2 5 20 13 2 4 none = (5, 7, false) := by decide
example : turned 3 2 5 20 13 2 4 (some 1) = (5, 7, false) := by decide
example : turned 3 2 5 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 3 2 20 20 13 2 4 none = (6, 10, true) := by decide
example : turned 3 2 20 20 13 2 4 (some 1) = (5, 8, true) := by decide
example : turned 3 2 20 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 3 2 40 20 13 2 4 none = (6, 10, true) := by decide
example : turned 3 2 40 20 13 2 4 (some 1) = (5, 8, true) := by decide
example : turned 3 2 40 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 1 3 5 20 13 2 4 none = (5, 1, false) := by decide
example : turned 1 3 5 20 13 2 4 (some 1) = (5, 1, false) := by decide
example : turned 1 3 5 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 1 3 20 20 13 2 4 none = (20, 6, false) := by decide
example : turned 1 3 20 20 13 2 4 (some 1) = (20, 6, false) := by decide
example : turned 1 3 20 20 13 2 4 (some 3) = (0, 0, true) := by decide
example : turned 1 3 40 20 13 2 4 none = (20, 6, false) := by decide
example : turned 1 3 40 20 13 2 4 (some 1) = (20, 6, false) := by decide
example : turned 1 3 40 20 13 2 4 (some 3) = (0, 0, true) := by decide

example (num den along0 frameAlong frameAcross fs p : Nat) (caption : Option Nat) (hd : 0 < den) :
    (turned num den along0 frameAlong frameAcross fs p caption).1 ≤ frameAlong :=
  root_adr0352_i5_turned_along num den along0 frameAlong frameAcross fs p caption hd
example (num den along0 frameAlong frameAcross fs p : Nat) (hp : 0 < p) (ha : fs ≤ frameAcross) :
    (turned num den along0 frameAlong frameAcross fs p none).2.1 ≤ frameAcross :=
  root_adr0352_i5_turned_fits num den along0 frameAlong frameAcross fs p hp ha
example (num den along0 frameAlong frameAcross fs p s : Nat) (hp : 0 < p) (ha : fs ≤ frameAcross) (hs : 1 ≤ s)
    (hsl : s < frameLines frameAcross fs p) :
    (turned num den along0 frameAlong frameAcross fs p (some s)).2.1 + (s - 1) * p + fs ≤ frameAcross :=
  root_adr0352_i5_turned_caption_fits num den along0 frameAlong frameAcross fs p s hp ha hs hsl
