import PageArea
namespace SidenoteArea
open PageArea
set_option autoImplicit false

/-! The sidenote column and the footnote separator of `pageGeometry`
    (Golem.LayoutSpec): the column beside the type area of each page, and
    the grid lines the rule before the footnotes takes (`separatorLines`),
    in sp after the dimensions of style.toml are read. -/

/-- `snSide`. -/
inductive Side where
  | outside
  | left
  | right

/-- `placeOn`: the sidenote column of width `w`, `g` beside the type area
    `r` of page `p`. Outside sidenotes go to the fore-edge: to the right of
    the area when the gutter is on its left, to the left otherwise. -/
def placeOn (side : Side) (bindingRight : Bool) (w g : Nat) (p : Nat) (r : Rect) : Rect :=
  let leftOf : Rect := ⟨r.x - g - w, r.y, w, r.h⟩
  let rightOf : Rect := ⟨r.x + r.w + g, r.y, w, r.h⟩
  match side with
  | .left => leftOf
  | .right => rightOf
  | .outside => if gutterRight bindingRight p then leftOf else rightOf

/-- `separatorLines`: one grid line without spaces; otherwise the fewest
    lines, at least one, whose pitches hold the spaces and the weight
    beyond the line's own room `pitch - fs`. -/
def need (fs pitch weight : Nat) (before after : Option Nat) : Int :=
  (before.getD 0 : Int) + weight + (after.getD 0 : Int) - ((pitch : Int) - fs)

def separatorLines (fs pitch : Nat) (weight : Nat) (before after : Option Nat) : Int :=
  match before, after with
  | none, none => 1
  | _, _ => max 1 (-((-need fs pitch weight before after) / (pitch : Int)))

/-- The column is the gap away from the type area, as high as it and at
    its height, on the side it names; outside, on the side away from the
    gutter. -/
theorem root_adr0352_i5_sidenote_beside (side : Side) (bindingRight : Bool) (w g p : Nat) (r : Rect) :
    (placeOn side bindingRight w g p r).y = r.y ∧ (placeOn side bindingRight w g p r).h = r.h ∧
      (placeOn side bindingRight w g p r).w = w ∧
      ((placeOn side bindingRight w g p r).x + w + g = r.x ∨ (placeOn side bindingRight w g p r).x = r.x + r.w + g) ∧
      (side = .outside → gutterRight bindingRight p = true → (placeOn side bindingRight w g p r).x + w + g = r.x) ∧
      (side = .outside → gutterRight bindingRight p = false → (placeOn side bindingRight w g p r).x = r.x + r.w + g) := by
  cases side with
  | left => simp [placeOn]; try omega
  | right => simp [placeOn]
  | outside =>
    cases h : gutterRight bindingRight p
    · simp [placeOn, h]
    · simp [placeOn, h]; try omega

/-- On facing pages with the type area at the gutter, the outside sidenote
    columns of an odd and an even page are mirror images. -/
theorem root_adr0352_i5_sidenote_mirror (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (d : Int)
    (sw g : Nat) :
    (placeOn .outside bindingRight sw g 1 (areaOn pw ph top w h bindingRight (.gutter d) 1)).x +
        (placeOn .outside bindingRight sw g 2 (areaOn pw ph top w h bindingRight (.gutter d) 2)).x + sw = pw ∧
      (placeOn .outside bindingRight sw g 1 (areaOn pw ph top w h bindingRight (.gutter d) 1)).y =
        (placeOn .outside bindingRight sw g 2 (areaOn pw ph top w h bindingRight (.gutter d) 2)).y := by
  cases bindingRight <;> simp [placeOn, areaOn, gutterRight] <;> omega

/-- The separator takes at least one grid line, its lines hold what it
    needs, and one line fewer would not. -/
theorem root_adr0352_i5_separator_fewest (fs pitch weight : Nat) (before after : Option Nat) (hp : 0 < pitch)
    (hs : before.isSome ∨ after.isSome) :
    1 ≤ separatorLines fs pitch weight before after ∧
      need fs pitch weight before after ≤ separatorLines fs pitch weight before after * pitch ∧
      (separatorLines fs pitch weight before after = 1 ∨
        (separatorLines fs pitch weight before after - 1) * pitch < need fs pitch weight before after) := by
  have hsep : separatorLines fs pitch weight before after =
      max 1 (-((-need fs pitch weight before after) / (pitch : Int))) := by
    cases before <;> cases after <;> simp_all [separatorLines]
  rw [hsep]
  generalize need fs pitch weight before after = need
  have hp' : (0 : Int) < pitch := Int.ofNat_lt.mpr hp
  have hdm := Int.emod_add_ediv (-need) (pitch : Int)
  have hr0 := Int.emod_nonneg (-need) (Int.ne_of_gt hp')
  have hr1 := Int.emod_lt_of_pos (-need) hp'
  have hq : ∀ q : Int, 0 ≤ q → 0 ≤ (pitch : Int) * q := fun q h => Int.mul_nonneg (Int.le_of_lt hp') h
  have hq' := hq ((-need) / (pitch : Int))
  generalize (-need) / (pitch : Int) = q at *
  generalize (-need) % (pitch : Int) = r at *
  have e1 : (-q) * (pitch : Int) = -((pitch : Int) * q) := by rw [Int.neg_mul, Int.mul_comm]
  have e2 : (-q - 1) * (pitch : Int) = -((pitch : Int) * q) - pitch := by
    rw [Int.sub_mul, Int.neg_mul, Int.one_mul, Int.mul_comm]
  generalize (pitch : Int) * q = pq at *
  by_cases hc : 1 ≤ -q
  · rw [Int.max_eq_right hc]
    refine ⟨hc, by omega, Or.inr (by omega)⟩
  · rw [Int.max_eq_left (by omega)]
    refine ⟨Int.le_refl 1, ?_, Or.inl rfl⟩
    have : (1 : Int) * pitch = pitch := Int.one_mul _
    omega

/-- Without spaces, the separator takes one grid line. -/
theorem root_adr0352_i5_separator_plain (fs pitch weight : Nat) : separatorLines fs pitch weight none none = 1 := rfl

/-- The conditions of G07001 on the sidenote column: none in vertical
    writing or on a page of columns, and both columns on the page. -/
def sidenoteAccepted (vertical : Bool) (cols pw ph : Nat) (so se : Rect) : Bool :=
  !vertical && decide (cols ≤ 1) && !overflow pw ph so && !overflow pw ph se

/-- An accepted sidenote column lies on the page, beside a horizontal type
    area of one column. -/
theorem root_adr0352_i5_sidenote_on_page (vertical : Bool) (cols pw ph : Nat) (so se : Rect)
    (h : sidenoteAccepted vertical cols pw ph so se = true) :
    vertical = false ∧ cols ≤ 1 ∧ 0 ≤ so.x ∧ so.x + so.w ≤ pw ∧ 0 ≤ so.y ∧ so.y + so.h ≤ ph ∧
      0 ≤ se.x ∧ se.x + se.w ≤ pw ∧ 0 ≤ se.y ∧ se.y + se.h ≤ ph := by
  simp only [sidenoteAccepted, overflow, Bool.and_eq_true, Bool.not_eq_true', Bool.or_eq_false_iff,
    decide_eq_true_eq, decide_eq_false_iff_not] at h
  refine ⟨by simp_all, ?_⟩
  omega

end SidenoteArea
