import ExclusionGeometry
namespace FigureDepth
open ExclusionGeometry
set_option autoImplicit false

/-! The length across the lines of a wrapped figure (`placeFigure`,
    Flow.hs): the image scaled to its width along the lines, then its
    caption, and the gap after it. Lengths are in sp; the image's ratio
    is `num / den` (height over width in horizontal writing, width over
    height in vertical writing). -/

/-- `across`: the image across the lines, `floor (along * ratio)`. -/
def across (along num den : Nat) : Nat := along * num / den

/-- `m`: the grid lines the image takes, rounding up. -/
def imageLines (pitch across : Nat) : Nat := areaLines pitch across

/-- `depth`: the image alone, or its grid lines then the caption of `n`
    rows at the caption's pitch `cp`, the last row of its size `cs`. -/
def depth (pitch across n cp cs : Nat) : Nat :=
  if n = 0 then across else imageLines pitch across * pitch + (n - 1) * cp + cs

/-- The exclusion: the depth and the gap, `pfExclusionLength`. -/
def exclusionLength (pitch across n cp cs gap : Nat) : Nat := depth pitch across n cp cs + gap

/-- `across` is the image's length rounded down to sp: within one sp of the
    exact scaled length, never over it. -/
theorem root_adr0352_i5_across_floor (along num den : Nat) (hd : 0 < den) :
    across along num den * den ≤ along * num ∧ along * num < (across along num den + 1) * den := by
  unfold across
  have h1 := Nat.div_add_mod (along * num) den
  have h2 := Nat.mod_lt (along * num) hd
  generalize along * num / den = q at *
  generalize (along * num) % den = r at *
  rw [Nat.mul_comm q den, Nat.add_mul, Nat.one_mul, Nat.mul_comm q den]
  generalize den * q = m at *
  omega

/-- The image's grid lines hold the image, and one fewer would not. -/
theorem root_adr0352_i5_image_lines (pitch across : Nat) (hp : 0 < pitch) :
    across ≤ imageLines pitch across * pitch ∧ imageLines pitch across * pitch < across + pitch :=
  ⟨root_adr0352_i5_area_covers pitch across hp, root_adr0352_i5_area_least pitch across hp⟩

/-- The depth holds the image, and with a caption also the caption's size
    after the image's grid lines. -/
theorem root_adr0352_i5_depth_holds (pitch across n cp cs : Nat) (hp : 0 < pitch) :
    across ≤ depth pitch across n cp cs ∧ (0 < n → across + cs ≤ depth pitch across n cp cs) := by
  have hm := (root_adr0352_i5_image_lines pitch across hp).1
  unfold depth
  by_cases hn : n = 0
  · simp only [hn, if_true]; exact ⟨Nat.le_refl _, fun h => absurd h (by omega)⟩
  · simp only [hn, if_false]
    generalize imageLines pitch across * pitch = i at *
    generalize (n - 1) * cp = c
    exact ⟨by omega, fun _ => by omega⟩

/-- A longer caption never shortens the figure. -/
theorem root_adr0352_i5_depth_caption_mono (pitch across n n' cp cs : Nat) (hp : 0 < pitch) (hn : n ≤ n') :
    depth pitch across n cp cs ≤ depth pitch across n' cp cs := by
  have hm := (root_adr0352_i5_image_lines pitch across hp).1
  unfold depth
  by_cases h0 : n = 0
  · by_cases h0' : n' = 0
    · simp [h0, h0']
    · simp only [h0, h0', if_true, if_false]
      generalize imageLines pitch across * pitch = i at *
      generalize (n' - 1) * cp = c
      omega
  · have h0' : ¬ n' = 0 := by omega
    simp only [h0, h0', if_false]
    have : (n - 1) * cp ≤ (n' - 1) * cp := Nat.mul_le_mul_right cp (by omega)
    generalize (n - 1) * cp = c at *
    generalize (n' - 1) * cp = c' at *
    omega

private theorem areaLines_mono (pitch a b : Nat) (hab : a ≤ b) : areaLines pitch a ≤ areaLines pitch b := by
  unfold areaLines
  by_cases hp : pitch = 0
  · simp [hp]
  · apply (Nat.le_div_iff_mul_le (by omega)).mpr
    have := Nat.div_mul_le_self (a + pitch - 1) pitch
    omega

/-- The exclusion covers at least the image's grid lines: a wrapped figure
    never lets the paragraphs beside it run into its image on the grid. -/
theorem root_adr0352_i5_exclusion_holds_image (pitch across n cp cs gap : Nat) (hp : 0 < pitch) :
    imageLines pitch across ≤ areaLines pitch (exclusionLength pitch across n cp cs gap) := by
  apply areaLines_mono
  unfold exclusionLength
  have := (root_adr0352_i5_depth_holds pitch across n cp cs hp).1
  omega

end FigureDepth
