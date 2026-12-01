import HeadingBlock
open HeadingBlock
set_option autoImplicit false

/-! Haskell's round: below, above and exactly at a half, with an even and an odd quotient. -/
example : roundHalfEven 0 4 = 0 := by decide
example : roundHalfEven 1 4 = 0 := by decide
example : roundHalfEven 2 4 = 0 := by decide
example : roundHalfEven 3 4 = 1 := by decide
example : roundHalfEven 6 4 = 2 := by decide
example : roundHalfEven 10 4 = 2 := by decide
example : roundHalfEven 5 2 = 2 := by decide
example : roundHalfEven 7 2 = 4 := by decide
example : roundHalfEven 9 3 = 3 := by decide
example : roundHalfEven 14 4 = 4 := by decide

/-! The block: one line, several lines, a size above and below the grid's, least of 1 to 3. -/
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 0 0 = 1 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 0 1 = 1 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 0 3 = 3 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 1 0 = 1 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 1 1 = 1 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 1 3 = 3 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 3 0 = 1 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 3 1 = 1 := by decide
example : pitchOf 10 15 1 = 2 ∧ span 10 15 1 3 3 = 3 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 0 0 = 1 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 0 1 = 1 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 0 3 = 3 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 1 0 = 1 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 1 1 = 1 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 1 3 = 3 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 3 0 = 3 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 3 1 = 3 := by decide
example : pitchOf 10 15 10 = 15 ∧ span 10 15 10 3 3 = 3 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 0 0 = 2 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 0 1 = 2 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 0 3 = 3 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 1 0 = 2 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 1 1 = 2 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 1 3 = 3 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 3 0 = 4 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 3 1 = 4 := by decide
example : pitchOf 10 15 13 = 20 ∧ span 10 15 13 3 3 = 4 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 0 0 = 3 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 0 1 = 3 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 0 3 = 3 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 1 0 = 3 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 1 1 = 3 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 1 3 = 3 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 3 0 = 9 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 3 1 = 9 := by decide
example : pitchOf 10 15 30 = 45 ∧ span 10 15 30 3 3 = 9 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 0 0 = 1 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 0 1 = 1 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 0 3 = 3 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 1 0 = 1 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 1 1 = 1 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 1 3 = 3 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 3 0 = 2 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 3 1 = 2 := by decide
example : pitchOf 4 6 1 = 2 ∧ span 4 6 1 3 3 = 3 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 0 0 = 1 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 0 1 = 1 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 0 3 = 3 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 1 0 = 1 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 1 1 = 1 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 1 3 = 3 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 3 0 = 3 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 3 1 = 3 := by decide
example : pitchOf 4 6 4 = 6 ∧ span 4 6 4 3 3 = 3 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 0 0 = 2 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 0 1 = 2 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 0 3 = 3 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 1 0 = 2 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 1 1 = 2 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 1 3 = 3 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 3 0 = 5 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 3 1 = 5 := by decide
example : pitchOf 4 6 7 = 10 ∧ span 4 6 7 3 3 = 5 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 0 0 = 3 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 0 1 = 3 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 0 3 = 3 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 1 0 = 3 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 1 1 = 3 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 1 3 = 3 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 3 0 = 9 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 3 1 = 9 := by decide
example : pitchOf 4 6 12 = 18 ∧ span 4 6 12 3 3 = 9 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 0 0 = 1 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 0 1 = 1 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 0 3 = 3 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 1 0 = 1 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 1 1 = 1 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 1 3 = 3 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 3 0 = 1 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 3 1 = 1 := by decide
example : pitchOf 3 3 1 = 1 ∧ span 3 3 1 3 3 = 3 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 0 0 = 1 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 0 1 = 1 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 0 3 = 3 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 1 0 = 1 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 1 1 = 1 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 1 3 = 3 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 3 0 = 3 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 3 1 = 3 := by decide
example : pitchOf 3 3 3 = 3 ∧ span 3 3 3 3 3 = 3 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 0 0 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 0 1 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 0 3 = 3 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 1 0 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 1 1 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 1 3 = 3 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 3 0 = 6 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 3 1 = 6 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 3 3 = 6 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 0 0 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 0 1 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 0 3 = 3 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 1 0 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 1 1 = 2 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 1 3 = 3 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 3 0 = 6 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 3 1 = 6 := by decide
example : pitchOf 3 3 6 = 6 ∧ span 3 3 6 3 3 = 6 := by decide

/-! The offset of each alignment, with room left in the area. -/
example : offset .start 10 15 8 1 1 = 0 := by decide
example : offset .start 10 15 13 2 3 = 0 := by decide
example : offset .start 4 6 2 3 1 = 0 := by decide
example : offset .start 10 15 30 1 1 = 0 := by decide
example : offset .center 10 15 8 1 1 = 1 := by decide
example : offset .center 10 15 13 2 3 = 3 := by decide
example : offset .center 4 6 2 3 1 = 1 := by decide
example : offset .center 10 15 30 1 1 = 5 := by decide
example : offset .finish 10 15 8 1 1 = 2 := by decide
example : offset .finish 10 15 13 2 3 = 7 := by decide
example : offset .finish 4 6 2 3 1 = 2 := by decide
example : offset .finish 10 15 30 1 1 = 10 := by decide

example (fs p s : Nat) (hf : 0 < fs) :
    pitchOf fs p s * fs ≤ p * s + fs / 2 + fs % 2 ∧ p * s ≤ pitchOf fs p s * fs + fs / 2 :=
  root_adr0352_i5_pitch_nearest fs p s hf
example (a b : Nat) (ht : 2 * (a % b) = b) : roundHalfEven a b % 2 = 0 :=
  root_adr0352_i5_pitch_tie_even a b ht
example (fs p s m least : Nat) : 1 ≤ span fs p s m least ∧ least ≤ span fs p s m least :=
  root_adr0352_i5_span_least fs p s m least
example (fs p s m least : Nat) (hp : 0 < p) : extent fs p s m ≤ area fs p (span fs p s m least) :=
  root_adr0352_i5_span_holds fs p s m least hp
example (fs p s m least : Nat) (hp : 0 < p) (hn : max 1 least < span fs p s m least) :
    area fs p (span fs p s m least - 1) < extent fs p s m :=
  root_adr0352_i5_span_fewest fs p s m least hp hn
example (align : Align) (fs p s m least : Nat) (hp : 0 < p) :
    offset align fs p s m least + extent fs p s m ≤ area fs p (span fs p s m least) :=
  root_adr0352_i5_offset_inside align fs p s m least hp
