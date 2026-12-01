import PageArea
namespace RunningHead
open PageArea HeadingBlock
set_option autoImplicit false

/-! The running heads and folios of master pages (`masterGeometry`,
    `runningHeadBaselines` and `runningHeadFits` of Golem.LayoutSpec): the
    anchor beside the type area of each page, the baselines of the lines of
    a running head, and G07052 for lines out of the trimmed page, in sp
    after the dimensions of style.toml are read. -/

/-- The part of a position after `top-` or `bottom-`. -/
inductive Horiz where
  | left
  | right
  | outside
  | inside
  | center

inductive Align where
  | start
  | finish
  | center
  deriving DecidableEq

/-- `ay`: the middle of the head margin, or of the foot margin, rounded down. -/
def anchorY (top : Bool) (ph : Nat) (r : Rect) : Int := if top then (r.y + r.h + ph) / 2 else r.y / 2

/-- `(ax, al)`: outside is the edge of the type area away from the gutter,
    inside the edge at it. -/
def anchorX (hz : Horiz) (bindingRight : Bool) (p : Nat) (r : Rect) : Int × Align :=
  let gutterLeft := !gutterRight bindingRight p
  match hz with
  | .left => (r.x, .start)
  | .right => (r.x + r.w, .finish)
  | .outside => if gutterLeft then (r.x + r.w, .finish) else (r.x, .start)
  | .inside => if gutterLeft then (r.x, .start) else (r.x + r.w, .finish)
  | .center => (r.x + r.w / 2, .center)

/-- `anchorAtHead`: the anchor is above the middle of the page. -/
def atHead (ph : Nat) (ay : Int) : Bool := decide (2 * ay > ph)

/-- Line `i` of `n` in their order: in the head margin the last is on the
    anchor and the others go up; in the foot margin the first is on the
    anchor and the others go down. -/
def line (head : Bool) (ay : Int) (pitch n i : Nat) : Int :=
  if head then ay + ((n - 1 - i) * pitch : Nat) else ay - (i * pitch : Nat)

def baselines (head : Bool) (ay : Int) (pitch n : Nat) : List Int :=
  (List.range n).map (line head ay pitch n)

/-- The em box of the first (highest) and the last (lowest) line on the
    trimmed page: `above` of the size above the baseline, the rest below. -/
def fits (head : Bool) (ay : Int) (pitch n ph size above : Nat) : Bool :=
  decide (line head ay pitch n 0 + above ≤ ph) && decide (line head ay pitch n (n - 1) - ((size : Int) - above) ≥ 0)

/-- `round (size * 88 / 100)`. -/
def aboveOf (size : Nat) : Nat := roundHalfEven (88 * size) 100

/-- A top anchor is in the head margin, a bottom anchor in the foot margin. -/
theorem root_adr0352_i5_anchor_in_margin (ph : Nat) (r : Rect) :
    (r.y + r.h ≤ ph → r.y + r.h ≤ anchorY true ph r ∧ anchorY true ph r ≤ ph) ∧
      (0 ≤ r.y → 0 ≤ anchorY false ph r ∧ anchorY false ph r ≤ r.y) := by
  simp only [anchorY, if_true, if_false]
  constructor <;> intro h <;> constructor <;> omega

/-- The anchor is the middle of its margin, rounded down. -/
theorem root_adr0352_i5_anchor_middle (ph : Nat) (r : Rect) :
    2 * anchorY true ph r ≤ r.y + r.h + ph ∧ r.y + r.h + ph < 2 * anchorY true ph r + 2 ∧
      2 * anchorY false ph r ≤ r.y ∧ r.y < 2 * anchorY false ph r + 2 := by
  simp only [anchorY, if_true, if_false]
  omega

/-- An outside anchor is at the edge of the type area away from the
    gutter, an inside anchor at the edge at the gutter. -/
theorem root_adr0352_i5_anchor_sides (bindingRight : Bool) (p : Nat) (r : Rect) :
    (gutterRight bindingRight p = true →
        anchorX .outside bindingRight p r = (r.x, .start) ∧ anchorX .inside bindingRight p r = (r.x + r.w, .finish)) ∧
      (gutterRight bindingRight p = false →
        anchorX .outside bindingRight p r = (r.x + r.w, .finish) ∧ anchorX .inside bindingRight p r = (r.x, .start)) := by
  constructor <;> intro h <;> simp [anchorX, h]

/-- A top anchor is at the head once the type area's top is 2sp above the
    bottom edge; a bottom anchor of a type area on the page is not. -/
theorem root_adr0352_i5_anchor_at_head (ph : Nat) (r : Rect) :
    (2 ≤ r.y + r.h → atHead ph (anchorY true ph r) = true) ∧
      (r.y ≤ ph → atHead ph (anchorY false ph r) = false) := by
  simp only [atHead, anchorY, if_true, if_false, decide_eq_true_eq, decide_eq_false_iff_not]
  constructor <;> intro h <;> omega

/-- In their order, the lines of a running head go down one pitch at a
    time, and the line nearest the type area is on the anchor. -/
theorem root_adr0352_i5_baselines_step (head : Bool) (ay : Int) (pitch n i : Nat) (hi : i + 1 < n) :
    line head ay pitch n i - line head ay pitch n (i + 1) = pitch := by
  have h1 : (n - 1 - i) = (n - 1 - (i + 1)) + 1 := by omega
  cases head
  · simp only [line, if_false, Nat.succ_mul]
    push_cast; omega
  · simp only [line, if_true]
    rw [h1, Nat.succ_mul]
    push_cast; omega

theorem root_adr0352_i5_baselines_anchor (ay : Int) (pitch n : Nat) :
    line true ay pitch n (n - 1) = ay ∧ line false ay pitch n 0 = ay := by
  simp [line]

private theorem line_between (head : Bool) (ay : Int) (pitch n i : Nat) (hi : i < n) :
    line head ay pitch n (n - 1) ≤ line head ay pitch n i ∧ line head ay pitch n i ≤ line head ay pitch n 0 := by
  have a := Nat.mul_le_mul_right pitch (show n - 1 - i ≤ n - 1 by omega)
  have b := Nat.mul_le_mul_right pitch (show i ≤ n - 1 by omega)
  cases head
  · simp only [line, if_false, Nat.zero_mul, Nat.sub_self, Nat.sub_zero]
    generalize i * pitch = c at *
    generalize (n - 1) * pitch = e at *
    constructor <;> omega
  · simp only [line, if_true, Nat.sub_self, Nat.zero_mul, Nat.sub_zero]
    generalize (n - 1 - i) * pitch = c at *
    generalize (n - 1) * pitch = e at *
    constructor <;> omega

/-- Checking the highest and the lowest line is checking every line: the
    running head fits exactly when every line's em box is on the page. -/
theorem root_adr0352_i5_fits_every_line (head : Bool) (ay : Int) (pitch n ph size above : Nat) (hn : 0 < n) :
    fits head ay pitch n ph size above = true ↔
      ∀ i, i < n → line head ay pitch n i + above ≤ ph ∧ line head ay pitch n i - ((size : Int) - above) ≥ 0 := by
  simp only [fits, Bool.and_eq_true, decide_eq_true_eq]
  constructor
  · intro ⟨h1, h2⟩ i hi
    have := line_between head ay pitch n i hi
    constructor <;> omega
  · intro h
    exact ⟨(h 0 hn).1, (h (n - 1) (by omega)).2⟩

/-- On facing pages whose type areas mirror at the gutter, outside and
    inside anchors mirror too: their positions add up to the page width,
    and the alignment turns over. -/
theorem root_adr0352_i5_anchor_mirror (pw : Nat) (bindingRight : Bool) (r1 r2 : Rect)
    (hm : r1.x + r2.x + r1.w = pw) (hw : r1.w = r2.w) :
    (anchorX .outside bindingRight 1 r1).1 + (anchorX .outside bindingRight 2 r2).1 = pw ∧
      (anchorX .inside bindingRight 1 r1).1 + (anchorX .inside bindingRight 2 r2).1 = pw ∧
      (anchorX .outside bindingRight 1 r1).2 ≠ (anchorX .outside bindingRight 2 r2).2 := by
  cases bindingRight <;> simp [anchorX, gutterRight] <;> omega

/-- The baseline sits within the em box. -/
theorem root_adr0352_i5_above_le (size : Nat) : aboveOf size ≤ size := by
  unfold aboveOf roundHalfEven
  have hm := Nat.mod_lt (88 * size) (by decide : 0 < 100)
  have hd := Nat.div_add_mod (88 * size) 100
  generalize 88 * size / 100 = q at *
  generalize 88 * size % 100 = r at *
  split
  · omega
  · split
    · omega
    · split <;> omega

end RunningHead
