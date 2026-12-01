import HeadingBlock
namespace PageArea
open HeadingBlock
set_option autoImplicit false

/-! The type area of `pageGeometry` (Golem.LayoutSpec): its size from the
    grid, its position on odd and even pages, its columns and its line
    grid, in sp after the dimensions of style.toml are read. The font
    size, the pitch, the cell advance and the column gap are lengths of
    zero or more; the page size, the top and the distance from the side
    are integers, since a single page takes negative distances. -/

structure Rect where
  x : Int
  y : Int
  w : Int
  h : Int
  deriving DecidableEq

/-- The depth of the lines across: `lines - 1` pitches and one em. -/
def lineDepth (fs pitch lines : Nat) : Nat := pitch * (lines - 1) + fs

/-- The length of a column along: `n - 1` cell advances and one em
    (root ADR 0380). -/
def columnLength (fs adv n : Nat) : Nat := adv * (n - 1) + fs

/-- The columns and their gaps along the lines. -/
def extent (len gap cols : Nat) : Nat := cols * len + (cols - 1) * gap

/-- `(taW, taH)`. -/
def size (vertical : Bool) (fs pitch adv gap n lines cols : Nat) : Nat × Nat :=
  if vertical then (lineDepth fs pitch lines, extent (columnLength fs adv n) gap cols)
  else (extent (columnLength fs adv n) gap cols, lineDepth fs pitch lines)

/-- `GridPosition` after `dimToSp`. -/
inductive Pos where
  | gutter (d : Int)
  | left (d : Int)
  | right (d : Int)

/-- `gutterSide`: the gutter is on the right of page `p` when the binding is
    on the right and `p` is odd, or on the left and `p` is even. -/
def gutterRight (bindingRight : Bool) (p : Nat) : Bool := bindingRight == (p % 2 == 1)

/-- `areaOn`: the type area of page `p`, `top` below the top edge. -/
def areaOn (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (pos : Pos) (p : Nat) : Rect :=
  let x : Int := match pos with
    | .left d => d
    | .right d => (pw : Int) - d - w
    | .gutter d => if gutterRight bindingRight p then (pw : Int) - d - w else d
  ⟨x, (ph : Int) - top - h, w, h⟩

/-- `columnsOf`: column `i` in reading order. Horizontal columns run left
    to right; vertical columns run top to bottom. -/
def column (vertical : Bool) (r : Rect) (len gap i : Nat) : Rect :=
  if vertical then ⟨r.x, r.y + r.h - ((i + 1) * len + i * gap : Nat), r.w, len⟩
  else ⟨r.x + (i * (len + gap) : Nat), r.y, len, r.h⟩

def columns (vertical : Bool) (r : Rect) (len gap cols : Nat) : List Rect :=
  (List.range cols).map (column vertical r len gap)

/-- The em box starts this far before a line's position: the baseline sits
    `round (fs * 88 / 100)` down the em box, the centre line half an em
    (rounded down) in. -/
def lead (vertical : Bool) (fs : Nat) : Nat := if vertical then fs / 2 else roundHalfEven (88 * fs) 100

/-- `pgLineGrid`: line `i` from the type area's top or right edge. -/
def line (vertical : Bool) (fs pitch i : Nat) : Nat := i * pitch + lead vertical fs

def lineGrid (vertical : Bool) (fs pitch lines : Nat) : List Nat :=
  (List.range lines).map (line vertical fs pitch)

def overflow (pw ph : Nat) (r : Rect) : Bool :=
  decide (r.x < 0) || decide (r.y < 0) || decide (r.x + r.w > pw) || decide (r.y + r.h > ph)

/-- The conditions of G07001 that the geometry checks itself. -/
def accepted (pw ph fs pitch n lines cols : Nat) (odd even : Rect) : Bool :=
  decide (0 < fs) && decide (0 < n) && decide (0 < lines) && decide (0 < cols) && decide (fs ≤ pitch) &&
    !overflow pw ph odd && !overflow pw ph even

/-- On facing pages, the type areas of an odd and an even page are mirror
    images: the same distance from the gutter, the same height. -/
theorem root_adr0352_i5_area_mirror (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (d : Int) :
    (areaOn pw ph top w h bindingRight (.gutter d) 1).x + (areaOn pw ph top w h bindingRight (.gutter d) 2).x + w = pw ∧
      (areaOn pw ph top w h bindingRight (.gutter d) 1).y = (areaOn pw ph top w h bindingRight (.gutter d) 2).y := by
  cases bindingRight <;> simp [areaOn, gutterRight] <;> omega

/-- On single pages, the type area is at the same place on every page. -/
theorem root_adr0352_i5_area_fixed (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (d : Int) (p q : Nat) :
    areaOn pw ph top w h bindingRight (.left d) p = areaOn pw ph top w h bindingRight (.left d) q ∧
      areaOn pw ph top w h bindingRight (.right d) p = areaOn pw ph top w h bindingRight (.right d) q := by
  exact ⟨rfl, rfl⟩

/-- The type area is `top` below the top edge of the page. -/
theorem root_adr0352_i5_area_top (pw ph : Nat) (top : Int) (w h : Nat) (bindingRight : Bool) (pos : Pos) (p : Nat) :
    (ph : Int) - ((areaOn pw ph top w h bindingRight pos p).y + h) = top := by
  simp only [areaOn]; omega

private theorem step_le (i k a : Nat) (h : i ≤ k) : i * a ≤ k * a := Nat.mul_le_mul_right a h

/-- Horizontal columns: each column is one gap after the previous one, and
    the columns lie in the type area, the last one ending at its edge. -/
theorem root_adr0352_i5_columns_horizontal (r : Rect) (len gap cols i : Nat)
    (hw : r.w = extent len gap cols) (hi : i < cols) :
    (column false r len gap (i + 1)).x = (column false r len gap i).x + len + gap ∧
      r.x ≤ (column false r len gap i).x ∧
      (column false r len gap i).x + len ≤ r.x + r.w ∧
      (column false r len gap (cols - 1)).x + len = r.x + r.w := by
  simp only [column, if_false, hw, extent]
  have h1 : (i + 1) * (len + gap) = i * (len + gap) + (len + gap) := Nat.succ_mul i (len + gap)
  have h2 := step_le i (cols - 1) (len + gap) (by omega)
  have h3 : (cols - 1) * (len + gap) = (cols - 1) * len + (cols - 1) * gap := Nat.mul_add _ _ _
  have h4 : cols * len = (cols - 1) * len + len := by
    have : cols = (cols - 1) + 1 := by omega
    conv => lhs; rw [this]
    rw [Nat.succ_mul]
  generalize i * (len + gap) = a at *
  generalize (cols - 1) * (len + gap) = b at *
  generalize (cols - 1) * len = c at *
  generalize (cols - 1) * gap = e at *
  generalize cols * len = f at *
  refine ⟨by rw [h1]; push_cast; omega, by omega, by push_cast; omega, by rw [h3]; push_cast; omega⟩

/-- Vertical columns: the first starts at the top of the type area, each
    column is one gap below the previous one, and the last ends at its
    bottom. -/
theorem root_adr0352_i5_columns_vertical (r : Rect) (len gap cols i : Nat)
    (hh : r.h = extent len gap cols) (hi : i < cols) :
    (column true r len gap 0).y + len = r.y + r.h ∧
      (column true r len gap (i + 1)).y + len + gap = (column true r len gap i).y ∧
      r.y ≤ (column true r len gap i).y ∧
      (column true r len gap (cols - 1)).y = r.y := by
  simp only [column, if_true, hh, extent]
  have hc : cols - 1 + 1 = cols := by omega
  have h1 : (i + 1 + 1) * len + (i + 1) * gap = ((i + 1) * len + i * gap) + (len + gap) := by
    rw [Nat.succ_mul (i + 1), Nat.succ_mul i gap]; omega
  have h2 := step_le (i + 1) cols len (by omega)
  have h3 := step_le i (cols - 1) gap (by omega)
  have h0 : (0 + 1) * len + 0 * gap = len := by simp
  rw [hc, h1, h0]
  generalize (i + 1) * len = b at *
  generalize i * gap = c at *
  generalize cols * len = f at *
  generalize (cols - 1) * gap = e at *
  refine ⟨?_, ?_, ?_, ?_⟩
  · push_cast; omega
  · push_cast; omega
  · push_cast; omega
  · push_cast; omega

private theorem lead_le (vertical : Bool) (fs : Nat) : lead vertical fs ≤ fs := by
  cases vertical with
  | true => simp only [lead, if_true]; exact Nat.div_le_self fs 2
  | false =>
    simp only [lead]
    unfold roundHalfEven
    have hm := Nat.mod_lt (88 * fs) (by decide : 0 < 100)
    have hd := Nat.div_add_mod (88 * fs) 100
    generalize 88 * fs / 100 = q at *
    generalize 88 * fs % 100 = r at *
    split
    · omega
    · split
      · omega
      · split <;> omega

/-- Every line's em box lies across the lines' depth, and the next line's
    em box starts no earlier than the end of this one's when the pitch is
    at least the font size. -/
theorem root_adr0352_i5_grid_inside (vertical : Bool) (fs pitch lines i : Nat) (hi : i < lines) :
    lead vertical fs ≤ line vertical fs pitch i ∧
      line vertical fs pitch i - lead vertical fs + fs ≤ lineDepth fs pitch lines := by
  simp only [line, lineDepth]
  have h := step_le i (lines - 1) pitch (by omega)
  have hl := lead_le vertical fs
  rw [Nat.mul_comm pitch (lines - 1)]
  generalize i * pitch = a at *
  generalize (lines - 1) * pitch = b at *
  generalize lead vertical fs = l at *
  constructor <;> omega

theorem root_adr0352_i5_grid_apart (vertical : Bool) (fs pitch i : Nat) (hp : fs ≤ pitch) :
    line vertical fs pitch i + fs ≤ line vertical fs pitch (i + 1) := by
  simp only [line, Nat.succ_mul]
  omega

/-- An accepted geometry puts both type areas, and so every column, on the
    page. -/
theorem root_adr0352_i5_accepted_on_page (pw ph fs pitch n lines cols : Nat) (odd even : Rect)
    (h : accepted pw ph fs pitch n lines cols odd even = true) :
    0 ≤ odd.x ∧ odd.x + odd.w ≤ pw ∧ 0 ≤ odd.y ∧ odd.y + odd.h ≤ ph ∧
      0 ≤ even.x ∧ even.x + even.w ≤ pw ∧ 0 ≤ even.y ∧ even.y + even.h ≤ ph := by
  simp only [accepted, overflow, Bool.and_eq_true, Bool.not_eq_true', Bool.or_eq_false_iff,
    decide_eq_true_eq, decide_eq_false_iff_not] at h
  omega

end PageArea
