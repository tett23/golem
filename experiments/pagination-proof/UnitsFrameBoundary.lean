import UnitsFrame
open UnitsFrame HeadingBlock
set_option autoImplicit false

/-! Lengths: zero, whole, halves, and decimals of each unit. -/
example : toSp .pt 0 1 = 0 := by decide
example : toSp .pt 1 1 = 65536 := by decide
example : toSp .pt 10 1 = 655360 := by decide
example : toSp .pt 1 2 = 32768 := by decide
example : toSp .pt 3 2 = 98304 := by decide
example : toSp .pt 25 10 = 163840 := by decide
example : toSp .pt 1 1000 = 66 := by decide
example : toSp .pt 127 10 = 832307 := by decide
example : toSp .inch 0 1 = 0 := by decide
example : toSp .inch 1 1 = 4718592 := by decide
example : toSp .inch 10 1 = 47185920 := by decide
example : toSp .inch 1 2 = 2359296 := by decide
example : toSp .inch 3 2 = 7077888 := by decide
example : toSp .inch 25 10 = 11796480 := by decide
example : toSp .inch 1 1000 = 4719 := by decide
example : toSp .inch 127 10 = 59926118 := by decide
example : toSp .mm 0 1 = 0 := by decide
example : toSp .mm 1 1 = 185771 := by decide
example : toSp .mm 10 1 = 1857713 := by decide
example : toSp .mm 1 2 = 92886 := by decide
example : toSp .mm 3 2 = 278657 := by decide
example : toSp .mm 25 10 = 464428 := by decide
example : toSp .mm 1 1000 = 186 := by decide
example : toSp .mm 127 10 = 2359296 := by decide
example : toSp .q 0 1 = 0 := by decide
example : toSp .q 1 1 = 46443 := by decide
example : toSp .q 10 1 = 464428 := by decide
example : toSp .q 1 2 = 23221 := by decide
example : toSp .q 3 2 = 69664 := by decide
example : toSp .q 25 10 = 116107 := by decide
example : toSp .q 1 1000 = 46 := by decide
example : toSp .q 127 10 = 589824 := by decide
example : toSp .h 0 1 = 0 := by decide
example : toSp .h 1 1 = 46443 := by decide
example : toSp .h 10 1 = 464428 := by decide
example : toSp .h 1 2 = 23221 := by decide
example : toSp .h 3 2 = 69664 := by decide
example : toSp .h 25 10 = 116107 := by decide
example : toSp .h 1 1000 = 46 := by decide
example : toSp .h 127 10 = 589824 := by decide

/-! Frames: less than one line across, exactly one, one pitch more, and between. -/
example : frameLines 0 10 15 = 1 := by decide
example : frameLines 9 10 15 = 1 := by decide
example : frameLines 10 10 15 = 1 := by decide
example : frameLines 24 10 15 = 1 := by decide
example : frameLines 25 10 15 = 2 := by decide
example : frameLines 56 10 15 = 4 := by decide
example : frameLines 0 9 9 = 1 := by decide
example : frameLines 8 9 9 = 1 := by decide
example : frameLines 9 9 9 = 1 := by decide
example : frameLines 17 9 9 = 1 := by decide
example : frameLines 18 9 9 = 2 := by decide
example : frameLines 37 9 9 = 4 := by decide
example : frameLines 0 13 20 = 1 := by decide
example : frameLines 12 13 20 = 1 := by decide
example : frameLines 13 13 20 = 1 := by decide
example : frameLines 32 13 20 = 1 := by decide
example : frameLines 33 13 20 = 2 := by decide
example : frameLines 74 13 20 = 4 := by decide

example (a b : Nat) (hb : 0 < b) :
    roundHalfEven a b * b ≤ a + b / 2 + b % 2 ∧ a ≤ roundHalfEven a b * b + b / 2 :=
  root_adr0352_i5_round_nearest a b hb
example (u : UnitsFrame.Unit) (n d : Nat) (hd : 0 < d) :
    toSp u n d * (d * (spPer u).2) ≤ n * (spPer u).1 + (d * (spPer u).2) / 2 + (d * (spPer u).2) % 2 ∧
      n * (spPer u).1 ≤ toSp u n d * (d * (spPer u).2) + (d * (spPer u).2) / 2 :=
  root_adr0352_i5_to_sp_nearest u n d hd
example (n : Nat) : toSp .pt n 1 = n * 65536 ∧ toSp .inch n 1 = n * 4718592 :=
  root_adr0352_i5_to_sp_exact n
example (n d : Nat) : toSp .q n d = toSp .h n d := root_adr0352_i5_q_is_h n d
example (n d : Nat) : toSp .mm n d = toSp .q (4 * n) d := root_adr0352_i5_mm_is_four_q n d
example (across fs pitch : Nat) : 1 ≤ frameLines across fs pitch := root_adr0352_i5_frame_one across fs pitch
example (across fs pitch : Nat) (hp : 0 < pitch) (ha : fs ≤ across) :
    (frameLines across fs pitch - 1) * pitch + fs ≤ across ∧ across < frameLines across fs pitch * pitch + fs :=
  root_adr0352_i5_frame_fits across fs pitch hp ha
