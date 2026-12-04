namespace HeadingBlock
set_option autoImplicit false

/-! `headingBlockAligned` of Golem.Layout.Paginate: a block of `m` lines
    of size `s` on a grid of font size `fs` and pitch `p` (headings, the
    captions of figures and code blocks), on integer sp. -/

/-- Haskell's `round` of the fraction `a / b`: to the nearest, a half to
    the even neighbour. -/
def roundHalfEven (a b : Nat) : Nat :=
  if 2 * (a % b) < b then a / b
  else if b < 2 * (a % b) then a / b + 1
  else if (a / b) % 2 = 0 then a / b else a / b + 1

/-- `hp = round (p * s % fs)`: the pitch of the block, the grid's pitch in
    its ratio to the font size. -/
def pitchOf (fs p s : Nat) : Nat := roundHalfEven (p * s) fs

/-- The extent of the lines: `m - 1` pitches and one line of size `s`. -/
def extent (fs p s m : Nat) : Nat := (max 1 m - 1) * pitchOf fs p s + s

/-- `n`: the grid lines of the block, the fewest whose area holds the
    lines, and at least `least` and 1. -/
def span (fs p s m least : Nat) : Nat :=
  max (max 1 least) ((extent fs p s m + p + p - 1 - fs) / p)

/-- The area of `n` grid lines: `n - 1` pitches and one line of the grid's size. -/
def area (fs p n : Nat) : Nat := (n - 1) * p + fs

inductive Align where
  | start | center | finish

/-- `offset`: where the first line starts in the area. -/
def offset (align : Align) (fs p s m least : Nat) : Nat :=
  let avail := area fs p (span fs p s m least) - extent fs p s m
  match align with
  | .start => 0
  | .center => avail / 2
  | .finish => avail

/-- The pitch is the nearest whole sp to the exact ratio: within half of `fs`. -/
theorem root_adr0352_i5_pitch_nearest (fs p s : Nat) (hf : 0 < fs) :
    pitchOf fs p s * fs ≤ p * s + fs / 2 + fs % 2 ∧ p * s ≤ pitchOf fs p s * fs + fs / 2 := by
  unfold pitchOf roundHalfEven
  have h1 := Nat.div_add_mod (p * s) fs
  have h2 := Nat.mod_lt (p * s) hf
  have h3 := Nat.div_add_mod fs 2
  have h4 := Nat.mod_lt fs (by decide : 0 < 2)
  generalize p * s / fs = q at *
  generalize (p * s) % fs = r at *
  generalize fs / 2 = h at *
  generalize fs % 2 = e at *
  rw [Nat.mul_comm fs q] at h1
  split
  · constructor <;> (rw [Nat.mul_comm q fs] at *; generalize fs * q = t at *; omega)
  · split
    · constructor <;> (rw [Nat.add_mul, Nat.one_mul, Nat.mul_comm q fs] at *; generalize fs * q = t at *; omega)
    · split <;> (first
        | (constructor <;> (rw [Nat.mul_comm q fs] at *; generalize fs * q = t at *; omega))
        | (constructor <;> (rw [Nat.add_mul, Nat.one_mul, Nat.mul_comm q fs] at *; generalize fs * q = t at *; omega)))

/-- At exactly a half, the pitch goes to the even neighbour, as Haskell's
    `round` does. -/
theorem root_adr0352_i5_pitch_tie_even (a b : Nat) (ht : 2 * (a % b) = b) :
    roundHalfEven a b % 2 = 0 := by
  unfold roundHalfEven
  have h1 : ¬ 2 * (a % b) < b := by omega
  have h2 : ¬ b < 2 * (a % b) := by omega
  simp only [h1, h2, if_false]
  split
  · assumption
  · omega

/-- The block takes at least one grid line and at least `least`. -/
theorem root_adr0352_i5_span_least (fs p s m least : Nat) :
    1 ≤ span fs p s m least ∧ least ≤ span fs p s m least := by
  unfold span
  constructor <;> omega

/-- The area of the block's grid lines holds its lines. -/
theorem root_adr0352_i5_span_holds (fs p s m least : Nat) (hp : 0 < p) :
    extent fs p s m ≤ area fs p (span fs p s m least) := by
  unfold area span
  generalize extent fs p s m = x
  have h1 := Nat.div_add_mod (x + p + p - 1 - fs) p
  have h2 := Nat.mod_lt (x + p + p - 1 - fs) hp
  generalize (x + p + p - 1 - fs) / p = q at *
  generalize (x + p + p - 1 - fs) % p = r at *
  have hq : q ≤ max (max 1 least) q := Nat.le_max_right _ _
  have hmono : (q - 1) * p ≤ (max (max 1 least) q - 1) * p := Nat.mul_le_mul_right p (by omega)
  generalize max (max 1 least) q = n at *
  rw [Nat.mul_comm p q] at h1
  have hq1 : (q - 1) * p + p = q * p ∨ q = 0 := by
    cases q with
    | zero => exact Or.inr rfl
    | succ k => left; simp [Nat.succ_sub_one, Nat.succ_mul]
  generalize (q - 1) * p = a at *
  generalize (n - 1) * p = b at *
  rcases hq1 with hq1 | hq1
  · generalize q * p = c at *; omega
  · subst hq1; simp at h1; omega

/-- With more grid lines than `least` asks, one fewer would not hold the lines. -/
theorem root_adr0352_i5_span_fewest (fs p s m least : Nat) (hp : 0 < p)
    (hn : max 1 least < span fs p s m least) :
    area fs p (span fs p s m least - 1) < extent fs p s m := by
  unfold area span at *
  generalize extent fs p s m = x at *
  have h1 := Nat.div_add_mod (x + p + p - 1 - fs) p
  generalize (x + p + p - 1 - fs) / p = q at *
  generalize (x + p + p - 1 - fs) % p = r at *
  have hqn : max (max 1 least) q = q := by omega
  rw [hqn] at hn ⊢
  rw [Nat.mul_comm p q] at h1
  have hq2 : (q - 1 - 1) * p + p + p = q * p := by
    have : 2 ≤ q := by omega
    obtain ⟨k, rfl⟩ : ∃ k, q = k + 2 := ⟨q - 2, by omega⟩
    simp [Nat.add_mul, Nat.add_sub_cancel]; omega
  generalize (q - 1 - 1) * p = a at *
  generalize q * p = c at *
  omega

/-- The offset leaves the lines inside the area, whichever the alignment. -/
theorem root_adr0352_i5_offset_inside (align : Align) (fs p s m least : Nat) (hp : 0 < p) :
    offset align fs p s m least + extent fs p s m ≤ area fs p (span fs p s m least) := by
  have h := root_adr0352_i5_span_holds fs p s m least hp
  unfold offset
  generalize area fs p (span fs p s m least) = a at *
  generalize extent fs p s m = x at *
  cases align <;> simp only <;> omega

/-- The least span fits the lines; either the lower bound prevents removal
    of a grid line, or removing one would make the area too small. -/
theorem root_adr0538_i2_minimal_span (fs p s m least : Nat) (hp : 0 < p) :
    let n := span fs p s m least
    max 1 least ≤ n ∧ extent fs p s m ≤ area fs p n ∧
      (n - 1 < max 1 least ∨ area fs p (n - 1) < extent fs p s m) := by
  dsimp only
  have ⟨h1, h2⟩ := root_adr0352_i5_span_least fs p s m least
  refine ⟨by omega, root_adr0352_i5_span_holds fs p s m least hp, ?_⟩
  by_cases h : max 1 least < span fs p s m least
  · exact Or.inr (root_adr0352_i5_span_fewest fs p s m least hp h)
  · exact Or.inl (by omega)

/-- Leading and trailing whitespace are natural numbers and account for
    exactly the area left over by the heading. -/
theorem root_adr0538_i3_whitespace (align : Align) (fs p s m least : Nat) (hp : 0 < p) :
    let before := offset align fs p s m least
    let block := extent fs p s m
    let whole := area fs p (span fs p s m least)
    before + block + (whole - (before + block)) = whole := by
  have fits := root_adr0352_i5_offset_inside align fs p s m least hp
  omega

end HeadingBlock
