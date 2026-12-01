import PageArea
namespace HiddenFolio
open PageArea
set_option autoImplicit false

/-! The hidden folios of a PDF with crop marks (`hiddenFolioGeometry` of
    Golem.LayoutSpec): a column of digits `size` wide, its centre line
    `gutter` from the trim line of the gutter, and G07050 when it overlaps,
    across the page, the type area or the sidenote column of an odd or an
    even page; in sp after the dimensions of style.toml are read. -/

/-- The centre line of the column on page `p`, from the left edge. -/
def centre (bindingRight : Bool) (pw gutter p : Nat) : Int :=
  if gutterRight bindingRight p then (pw : Int) - gutter else gutter

/-- The column, half the size on each side of its centre line (rounded
    down), overlaps the rectangle across the page. -/
def overlaps (c : Int) (size : Nat) (r : Rect) : Bool :=
  decide (c - (size / 2 : Nat) < r.x + r.w) && decide (c + (size / 2 : Nat) > r.x)

/-- No column on any page overlaps any of the page's rectangles. -/
def clear (bindingRight : Bool) (pw size gutter : Nat) (areas : List (Nat × List Rect)) : Bool :=
  !(areas.any (fun a => a.2.any (overlaps (centre bindingRight pw gutter a.1) size)))

/-- The centre line is `gutter` from the trim line of the gutter, and the
    centre lines of an odd and an even page mirror each other. -/
theorem root_adr0352_i5_centre_gutter (bindingRight : Bool) (pw gutter p : Nat) :
    (gutterRight bindingRight p = true → (pw : Int) - centre bindingRight pw gutter p = gutter) ∧
      (gutterRight bindingRight p = false → centre bindingRight pw gutter p = gutter) ∧
      centre bindingRight pw gutter 1 + centre bindingRight pw gutter 2 = pw := by
  refine ⟨fun h => ?_, fun h => ?_, ?_⟩
  · simp only [centre, h, if_true]; omega
  · simp only [centre, h]; rfl
  · cases bindingRight <;> simp [centre, gutterRight] <;> omega

/-- The column misses a rectangle exactly when it lies wholly on one side. -/
theorem root_adr0352_i5_overlap_sides (c : Int) (size : Nat) (r : Rect) :
    overlaps c size r = false ↔ (c + (size / 2 : Nat) ≤ r.x ∨ r.x + r.w ≤ c - (size / 2 : Nat)) := by
  simp only [overlaps, Bool.and_eq_false_iff, decide_eq_false_iff_not]
  omega

/-- When an odd and an even type area mirror at the gutter, the column
    overlaps the one exactly when it overlaps the other. -/
theorem root_adr0352_i5_overlap_mirror (bindingRight : Bool) (pw size gutter : Nat) (r1 r2 : Rect)
    (hm : r1.x + r2.x + r1.w = pw) (hw : r1.w = r2.w) :
    overlaps (centre bindingRight pw gutter 1) size r1 = overlaps (centre bindingRight pw gutter 2) size r2 := by
  cases bindingRight <;> simp only [overlaps, centre, gutterRight] <;> simp <;> rw [Bool.eq_iff_iff] <;>
    simp only [Bool.and_eq_true, decide_eq_true_eq] <;> constructor <;> intro h <;> constructor <;> omega

/-- A gutter margin of at least `gutter` and half the size holds the
    column: it misses a type area that keeps that far from the gutter. -/
theorem root_adr0352_i5_margin_clears (bindingRight : Bool) (pw size gutter p : Nat) (r : Rect) :
    (gutterRight bindingRight p = false → (gutter : Int) + (size / 2 : Nat) ≤ r.x →
        overlaps (centre bindingRight pw gutter p) size r = false) ∧
      (gutterRight bindingRight p = true → r.x + r.w ≤ (pw : Int) - gutter - (size / 2 : Nat) →
        overlaps (centre bindingRight pw gutter p) size r = false) := by
  refine ⟨fun hg h => ?_, fun hg h => ?_⟩
  · rw [root_adr0352_i5_overlap_sides]; simp [centre, hg]; omega
  · rw [root_adr0352_i5_overlap_sides]; simp only [centre, hg, if_true]; omega

/-- Without rectangles nothing overlaps; one overlapping rectangle on any
    page makes G07050. -/
theorem root_adr0352_i5_clear_all (bindingRight : Bool) (pw size gutter : Nat) (areas : List (Nat × List Rect)) :
    clear bindingRight pw size gutter areas = true ↔
      ∀ a, a ∈ areas → ∀ r, r ∈ a.2 → overlaps (centre bindingRight pw gutter a.1) size r = false := by
  simp only [clear, Bool.not_eq_true', Bool.eq_false_iff, ne_eq, List.any_eq_true, not_exists, not_and]

end HiddenFolio
