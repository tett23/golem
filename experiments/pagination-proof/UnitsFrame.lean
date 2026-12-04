import HeadingBlock
namespace UnitsFrame
open HeadingBlock
set_option autoImplicit false

/-! A written length in sp (`toSp` of Golem.Length) and the frame of a
    figure turned onto a page of its own (`figurePageFrame` of Flow.hs),
    on non-negative integers. -/

/-- The units of a written length. -/
inductive Unit where
  | pt | mm | inch | q | h

/-- `spPer` as a fraction `numerator / denominator`: 1pt = 65536sp,
    1in = 72pt, 1mm = 1in / 25.4, 1Q = 1H = 0.25mm. -/
def spPer : Unit → Nat × Nat
  | .pt => (65536, 1)
  | .inch => (4718592, 1)
  | .mm => (47185920, 254)
  | .q => (47185920, 1016)
  | .h => (47185920, 1016)

/-- `toSp u (n / d)`: the exact amount in sp, rounded once, half to even. -/
def toSp (u : Unit) (n d : Nat) : Nat := roundHalfEven (n * (spPer u).1) (d * (spPer u).2)

/-- Haskell's `round` is within half of the divisor of the exact amount. -/
theorem root_adr0352_i5_round_nearest (a b : Nat) (hb : 0 < b) :
    roundHalfEven a b * b ≤ a + b / 2 + b % 2 ∧ a ≤ roundHalfEven a b * b + b / 2 := by
  have h := root_adr0352_i5_pitch_nearest b a 1 hb
  simp only [pitchOf, Nat.mul_one] at h
  exact h

/-- Signed rounding, with Euclidean division by the positive denominator. -/
def roundSigned (a b : Int) : Int :=
  if 2 * (a % b) < b then a / b
  else if b < 2 * (a % b) then a / b + 1
  else if (a / b) % 2 = 0 then a / b else a / b + 1

/-- The signed rounding error is within half of the divisor. -/
theorem root_adr0538_i1_signed_distance (a b : Int) (hb : 0 < b) :
    2 * (roundSigned a b * b - a) ≤ b ∧
    2 * (a - roundSigned a b * b) ≤ b := by
  unfold roundSigned
  have hq := Int.emod_add_ediv' a b
  have h0 := Int.emod_nonneg a (by omega : b ≠ 0)
  have hlt := Int.emod_lt_of_pos a hb
  split
  · omega
  · split
    · rw [Int.add_mul, Int.one_mul]
      omega
    · split
      · omega
      · rw [Int.add_mul, Int.one_mul]
        omega

/-- At a half, signed rounding chooses the even neighbour. -/
theorem root_adr0538_i1_signed_tie (a b : Int) (tie : 2 * (a % b) = b) :
    roundSigned a b % 2 = 0 := by
  unfold roundSigned
  have lower : ¬ 2 * (a % b) < b := by omega
  have upper : ¬ b < 2 * (a % b) := by omega
  simp only [lower, upper, if_false]
  split <;> omega

/-- The conversion multiplies the numerator and denominator by the positive
    unit scale before applying signed rounding. -/
def toSignedSp (u : Unit) (n d : Int) : Int :=
  roundSigned (n * (spPer u).1) (d * (spPer u).2)

theorem root_adr0538_i1_signed_unit_distance (u : Unit) (n d : Int) (hd : 0 < d) :
    let a : Int := n * (spPer u).1
    let b : Int := d * (spPer u).2
    2 * (toSignedSp u n d * b - a) ≤ b ∧ 2 * (a - toSignedSp u n d * b) ≤ b := by
  apply root_adr0538_i1_signed_distance
  cases u <;> simp [spPer] <;> omega

/-- A written length is the nearest sp to its exact value. -/
theorem root_adr0352_i5_to_sp_nearest (u : Unit) (n d : Nat) (hd : 0 < d) :
    toSp u n d * (d * (spPer u).2) ≤ n * (spPer u).1 + (d * (spPer u).2) / 2 + (d * (spPer u).2) % 2 ∧
      n * (spPer u).1 ≤ toSp u n d * (d * (spPer u).2) + (d * (spPer u).2) / 2 := by
  apply root_adr0352_i5_round_nearest
  cases u <;> simp [spPer] <;> omega

/-- Whole points and whole inches are exact. -/
theorem root_adr0352_i5_to_sp_exact (n : Nat) :
    toSp .pt n 1 = n * 65536 ∧ toSp .inch n 1 = n * 4718592 := by
  have exact : ∀ a, roundHalfEven a 1 = a := by
    intro a
    unfold roundHalfEven
    simp [Nat.mod_one]
  simp [toSp, spPer, exact]

/-- 1Q and 1H are the same length. -/
theorem root_adr0352_i5_q_is_h (n d : Nat) : toSp .q n d = toSp .h n d := rfl

private theorem roundHalfEven_scale (a b k : Nat) (hk : 0 < k) :
    roundHalfEven (a * k) (b * k) = roundHalfEven a b := by
  unfold roundHalfEven
  have hm : (a * k) % (b * k) = (a % b) * k := Nat.mul_mod_mul_right k a b
  have hdv : (a * k) / (b * k) = a / b := Nat.mul_div_mul_right a b hk
  rw [hm, hdv]
  have h1 : (2 * (a % b * k) < b * k) ↔ (2 * (a % b) < b) := by
    rw [← Nat.mul_assoc]; exact Nat.mul_lt_mul_right hk
  have h2 : (b * k < 2 * (a % b * k)) ↔ (b < 2 * (a % b)) := by
    rw [← Nat.mul_assoc]; exact Nat.mul_lt_mul_right hk
  simp only [h1, h2]

/-- Four Q are a millimetre: `n / d` mm and `4n / d` Q round to the same sp. -/
theorem root_adr0352_i5_mm_is_four_q (n d : Nat) : toSp .mm n d = toSp .q (4 * n) d := by
  unfold toSp spPer
  simp only
  have : 4 * n * 47185920 = n * 47185920 * 4 := by omega
  rw [this, show d * 1016 = d * 254 * 4 by omega, roundHalfEven_scale _ _ 4 (by decide)]

/-- `figurePageFrame`: the grid lines across a turned page, from the
    type area's length across `across`, the font size and the pitch. -/
def frameLines (across fs pitch : Nat) : Nat := (across - fs) / pitch + 1

/-- A turned page has at least one grid line. -/
theorem root_adr0352_i5_frame_one (across fs pitch : Nat) : 1 ≤ frameLines across fs pitch := by
  unfold frameLines
  exact Nat.le_add_left 1 _

/-- Its grid lines fit across the type area when the area holds one line,
    and one more line would not fit. -/
theorem root_adr0352_i5_frame_fits (across fs pitch : Nat) (hp : 0 < pitch) (ha : fs ≤ across) :
    (frameLines across fs pitch - 1) * pitch + fs ≤ across ∧
      across < frameLines across fs pitch * pitch + fs := by
  unfold frameLines
  have h1 := Nat.div_add_mod (across - fs) pitch
  have h2 := Nat.mod_lt (across - fs) hp
  generalize (across - fs) / pitch = q at *
  generalize (across - fs) % pitch = r at *
  rw [Nat.add_sub_cancel, Nat.add_mul, Nat.one_mul, Nat.mul_comm q pitch]
  generalize pitch * q = m at *
  constructor <;> omega

end UnitsFrame
