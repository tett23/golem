namespace HeadingLines
set_option autoImplicit false

/-! The least grid lines of a heading (`headingLines` and
    `headingDefaults` of Fonts.hs) and the block of a heading whose
    paragraph style gives its own line pitch (`hb` of `numberText`,
    Flow.hs), on non-negative integer sp. -/

/-- `headingDefaults`: the least lines by level, fewer for a Japanese book. -/
def headingDefault (ja : Bool) (level : Nat) : Nat :=
  match level with
  | 1 => if ja then 5 else 6
  | 2 => if ja then 3 else 4
  | 3 => 2
  | _ => 1

/-- `headingLines`: the lines the style gives, else the default within the capacity. -/
def headingLines (given : Option Nat) (ja : Bool) (capacity level : Nat) : Nat :=
  match given with
  | some l => l
  | none => min capacity (headingDefault ja level)

/-- A Japanese book never takes more default lines than another. -/
theorem root_adr0352_i5_default_ja_fewer (level : Nat) :
    headingDefault true level ≤ headingDefault false level := by
  unfold headingDefault
  split <;> simp

/-- The defaults are between 1 and 6, and never grow with the level. -/
theorem root_adr0352_i5_default_range (ja : Bool) (level : Nat) :
    1 ≤ headingDefault ja level ∧ headingDefault ja level ≤ 6 ∧
      headingDefault ja (level + 1) ≤ headingDefault ja level ∨ level = 0 := by
  by_cases h0 : level = 0
  · exact Or.inr h0
  · left
    unfold headingDefault
    match level, h0 with
    | 1, _ => cases ja <;> simp
    | 2, _ => cases ja <;> simp
    | 3, _ => simp
    | n + 4, _ => simp

/-- Without lines in the style, a heading takes at most the capacity, and
    at least one line when the column has one. -/
theorem root_adr0352_i5_lines_default (ja : Bool) (capacity level : Nat) (hc : 1 ≤ capacity) :
    1 ≤ headingLines none ja capacity level ∧ headingLines none ja capacity level ≤ capacity := by
  show 1 ≤ min capacity (headingDefault ja level) ∧ min capacity (headingDefault ja level) ≤ capacity
  have := (headingDefault_pos ja level)
  constructor <;> omega
where
  headingDefault_pos (ja : Bool) (level : Nat) : 1 ≤ headingDefault ja level := by
    unfold headingDefault
    split <;> (try cases ja) <;> simp

/-- The lines the style gives are taken as they are, even past the capacity. -/
theorem root_adr0352_i5_lines_given (l : Nat) (ja : Bool) (capacity level : Nat) :
    headingLines (some l) ja capacity level = l := rfl

/-- The extent of `m` lines at the paragraph style's pitch `hp`, the last
    of the heading's size `s`. -/
def extent (hp s m : Nat) : Nat := (m - 1) * hp + s

/-- `count`: the fewest grid lines whose area holds the lines, and at least `least`. -/
def count (fs p hp s m least : Nat) : Nat := max least ((extent hp s m + p + p - 1 - fs) / p)

def area (fs p n : Nat) : Nat := (n - 1) * p + fs

inductive Align where
  | start | center | finish

def offset (align : Align) (fs p hp s m least : Nat) : Nat :=
  let room := area fs p (count fs p hp s m least) - extent hp s m
  match align with
  | .start => 0
  | .center => room / 2
  | .finish => room

/-- The block takes at least the least lines. -/
theorem root_adr0352_i5_count_least (fs p hp s m least : Nat) : least ≤ count fs p hp s m least := by
  unfold count; omega

/-- With at least one line, the block's area holds the heading's lines. -/
theorem root_adr0352_i5_count_holds (fs p hp s m least : Nat) (hp' : 0 < p) (hl : 1 ≤ least) :
    extent hp s m ≤ area fs p (count fs p hp s m least) := by
  unfold area count
  generalize extent hp s m = x
  have h1 := Nat.div_add_mod (x + p + p - 1 - fs) p
  have h2 := Nat.mod_lt (x + p + p - 1 - fs) hp'
  generalize (x + p + p - 1 - fs) / p = q at *
  generalize (x + p + p - 1 - fs) % p = r at *
  have hmono : (q - 1) * p ≤ (max least q - 1) * p := Nat.mul_le_mul_right p (by omega)
  have hn1 : 1 ≤ max least q := by omega
  generalize max least q = n at *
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

/-- Above the least lines, one line fewer would not hold the heading. -/
theorem root_adr0352_i5_count_fewest (fs p hp s m least : Nat) (hp' : 0 < p) (hl : 1 ≤ least)
    (hn : least < count fs p hp s m least) :
    area fs p (count fs p hp s m least - 1) < extent hp s m := by
  unfold area count at *
  generalize extent hp s m = x at *
  have h1 := Nat.div_add_mod (x + p + p - 1 - fs) p
  generalize (x + p + p - 1 - fs) / p = q at *
  generalize (x + p + p - 1 - fs) % p = r at *
  have hqn : max least q = q := by omega
  rw [hqn] at hn ⊢
  rw [Nat.mul_comm p q] at h1
  have hq2 : (q - 1 - 1) * p + p + p = q * p := by
    obtain ⟨k, rfl⟩ : ∃ k, q = k + 2 := ⟨q - 2, by omega⟩
    simp [Nat.add_mul, Nat.add_sub_cancel]; omega
  generalize (q - 1 - 1) * p = a at *
  generalize q * p = c at *
  omega

/-- The offset leaves the heading inside its block, whichever the alignment. -/
theorem root_adr0352_i5_heading_offset_inside (align : Align) (fs p hp s m least : Nat) (hp' : 0 < p)
    (hl : 1 ≤ least) :
    offset align fs p hp s m least + extent hp s m ≤ area fs p (count fs p hp s m least) := by
  have h := root_adr0352_i5_count_holds fs p hp s m least hp' hl
  unfold offset
  generalize area fs p (count fs p hp s m least) = a at *
  generalize extent hp s m = x at *
  cases align <;> simp only <;> omega

end HeadingLines
