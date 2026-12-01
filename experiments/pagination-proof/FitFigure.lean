import HeadingBlock
namespace FitFigure
open HeadingBlock
set_option autoImplicit false

/-! The size of a figure that does not wrap (`fitFigure` of Flow.hs) and
    the width written for a figure (`figureWidthSp` of
    Golem.Doc.FigureWidth), on integer sp. The image's ratio across for
    each along is `num / den`, both positive. -/

/-- `acrossMax`: the room across the lines: the `l` grid lines less the
    caption's `s`, or with no caption the depth of the column; never
    negative. -/
def acrossMax (l p fs : Nat) (caption : Option Nat) : Nat :=
  match caption with
  | some s => (((l : Int) - s) * p).toNat
  | none => (((l : Int) - 1) * p + fs).toNat

/-- `fitFigure`: the size along and across and whether it was fitted. -/
def fit (num den along0 room : Nat) : Nat × Nat × Bool :=
  let across0 := along0 * num / den
  if across0 ≤ room then (along0, across0, false) else (room * den / num, room, true)

/-- The figure never goes past its room across the lines. -/
theorem root_adr0352_i5_fit_room (num den along0 room : Nat) :
    (fit num den along0 room).2.1 ≤ room := by
  unfold fit
  dsimp only
  split
  · assumption
  · exact Nat.le_refl _

/-- A figure that fits keeps the width it was given. -/
theorem root_adr0352_i5_fit_keeps (num den along0 room : Nat) (h : along0 * num / den ≤ room) :
    fit num den along0 room = (along0, along0 * num / den, false) := by
  unfold fit
  simp [h]

private theorem div_le_of_le_mul (a b c : Nat) (hc : 0 < c) (h : a ≤ b * c) : a / c ≤ b := by
  apply Nat.le_of_not_lt
  intro hlt
  have := (Nat.le_div_iff_mul_le hc).mp hlt
  rw [Nat.succ_mul] at this
  generalize b * c = t at *
  omega

/-- A fitted figure becomes narrower than it was given. -/
theorem root_adr0352_i5_fit_narrower (num den along0 room : Nat) (hd : 0 < den)
    (h : room < along0 * num / den) :
    (fit num den along0 room).1 < along0 := by
  unfold fit
  simp only [show ¬ along0 * num / den ≤ room by omega, if_false]
  have h1 : (along0 * num / den) * den ≤ along0 * num := Nat.div_mul_le_self _ _
  have h2 : room * den < along0 * num := by
    have : room * den < (along0 * num / den) * den := Nat.mul_lt_mul_of_pos_right h hd
    omega
  have h3 := Nat.div_mul_le_self (room * den) num
  apply Nat.lt_of_not_le
  intro hc
  have h4 : along0 * num ≤ (room * den / num) * num := Nat.mul_le_mul_right num hc
  omega

/-- A fitted figure keeps its proportions to the sp: its width is the
    largest whose scaled length stays within the room. -/
theorem root_adr0352_i5_fit_proportion (num den along0 room : Nat) (hn : 0 < num)
    (h : room < along0 * num / den) :
    (fit num den along0 room).1 * num ≤ room * den ∧ room * den < ((fit num den along0 room).1 + 1) * num := by
  unfold fit
  simp only [show ¬ along0 * num / den ≤ room by omega, if_false]
  have h1 := Nat.div_add_mod (room * den) num
  have h2 := Nat.mod_lt (room * den) hn
  generalize room * den / num = q at *
  generalize (room * den) % num = r at *
  rw [Nat.mul_comm num q] at h1
  rw [Nat.add_mul, Nat.one_mul]
  generalize q * num = m at *
  constructor <;> omega

/-- More room never makes a figure smaller. -/
theorem root_adr0352_i5_fit_mono (num den along0 room room' : Nat) (hn : 0 < num) (hd : 0 < den)
    (hr : room ≤ room') :
    (fit num den along0 room).1 ≤ (fit num den along0 room').1 := by
  have hdiv : ∀ a b, a ≤ b → a * den / num ≤ b * den / num := by
    intro a b hab
    apply (Nat.le_div_iff_mul_le hn).mpr
    have := Nat.div_mul_le_self (a * den) num
    have : a * den ≤ b * den := Nat.mul_le_mul_right den hab
    omega
  by_cases h' : along0 * num / den ≤ room'
  · by_cases h : along0 * num / den ≤ room
    · simp [fit, h, h']
    · have hl := root_adr0352_i5_fit_narrower num den along0 room hd (by omega)
      simp only [fit, h, if_false] at hl
      simp only [fit, h, h', if_false, if_true]
      exact Nat.le_of_lt hl
  · have h : ¬ along0 * num / den ≤ room := by omega
    simp only [fit, h, h', if_false]
    exact hdiv room room' hr

/-- `WidthPercent r`: `floor (measure * r / 100)` with `r = pn / pd`. -/
def percentWidth (measure pn pd : Nat) : Nat := measure * pn / (100 * pd)

/-- `WidthZw r`: `round (r * size)` with `r = zn / zd`, a half to the even neighbour. -/
def zwWidth (size zn zd : Nat) : Nat := roundHalfEven (zn * size) zd

/-- A percentage of 100 or less is never wider than the measure. -/
theorem root_adr0352_i5_percent_within (measure pn pd : Nat) (hd : 0 < pd) (h : pn ≤ 100 * pd) :
    percentWidth measure pn pd ≤ measure := by
  unfold percentWidth
  apply div_le_of_le_mul _ _ _ (by omega)
  have : measure * pn ≤ measure * (100 * pd) := Nat.mul_le_mul_left measure h
  omega

end FitFigure
