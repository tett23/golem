namespace RuleCheck
set_option autoImplicit false

/-! The check of one paragraph or heading rule in `ruleChecks` of
    Golem.LayoutSpec (golem-driver ADR 0027): along the line, the rule
    from its start indent for its length, out of the column by `outStart`
    and `outEnd`; across the lines, its inner space and weight against the
    margin when it may leave its column. In sp after the dimensions of
    style.toml are read. -/

inductive Problem where
  | trim
  | halfGap
  deriving DecidableEq

/-- The length: as written, or the measure less the indents. -/
def lengthOf (measure start : Int) (length endIndent : Option Int) : Int :=
  match length with
  | some l => l
  | none => measure - start - endIndent.getD 0

def outStart (start : Int) : Int := max 0 (-start)

def outEnd (measure start len : Int) : Int := max 0 (start + len - measure)

/-- `check`: out of the trim first, then over half the column gap. -/
def check (measure startRoom endRoom room gap : Int) (columned keepIn : Bool) (start len across : Int) :
    Option Problem :=
  if outStart start > startRoom ∨ outEnd measure start len > endRoom ∨ (keepIn = false ∧ across > room) then some .trim
  else if columned = true ∧ 2 * max (outStart start) (outEnd measure start len) > gap then some .halfGap
  else none

/-- A rule within its column, across the lines within its margin or kept
    in its column, passes. -/
theorem root_adr0352_i5_rule_inside (measure startRoom endRoom room gap : Int) (columned keepIn : Bool)
    (start len across : Int) (hs : 0 ≤ start) (he : start + len ≤ measure) (hr : 0 ≤ startRoom) (hr' : 0 ≤ endRoom)
    (hg : 0 ≤ gap) (ha : keepIn = true ∨ across ≤ room) :
    check measure startRoom endRoom room gap columned keepIn start len across = none := by
  unfold check outStart outEnd
  have h1 : max 0 (-start) = 0 := Int.max_eq_left (by omega)
  have h2 : max 0 (start + len - measure) = 0 := Int.max_eq_left (by omega)
  rw [h1, h2]
  rw [if_neg (by rcases ha with ha | ha <;> simp [ha] <;> omega)]
  rw [if_neg (by simp; omega)]

/-- With margins of zero or more, a rule leaves the trim exactly when it
    starts more than the start margin before its column, ends more than
    the end margin after it, or, free of its column, needs more room across
    than the margin. -/
theorem root_adr0352_i5_rule_trim (measure startRoom endRoom room gap : Int) (columned keepIn : Bool)
    (start len across : Int) (hr : 0 ≤ startRoom) (hr' : 0 ≤ endRoom) :
    check measure startRoom endRoom room gap columned keepIn start len across = some .trim ↔
      (start < -startRoom ∨ start + len > measure + endRoom ∨ (keepIn = false ∧ across > room)) := by
  unfold check outStart outEnd
  by_cases h : max 0 (-start) > startRoom ∨ max 0 (start + len - measure) > endRoom ∨ (keepIn = false ∧ across > room)
  · rw [if_pos h]
    simp only [true_iff]
    rcases h with h | h | h
    · left; omega
    · right; left; omega
    · right; right; exact h
  · rw [if_neg h]
    constructor
    · intro e; split at e <;> cases e
    · intro h'
      exfalso; apply h
      rcases h' with h' | h' | h'
      · left; omega
      · right; left; omega
      · right; right; exact h'

/-- On a page of columns, a rule that passes leaves its column by at most
    half the gap on either side. -/
theorem root_adr0352_i5_rule_half_gap (measure startRoom endRoom room gap : Int) (keepIn : Bool)
    (start len across : Int)
    (h : check measure startRoom endRoom room gap true keepIn start len across = none) :
    2 * (-start) ≤ gap ∧ 2 * (start + len - measure) ≤ gap := by
  unfold check outStart outEnd at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i h2
      simp only [true_and, Int.not_lt] at h2
      constructor <;> omega

/-- Without a length, a rule ends `endIndent` before the end of its column,
    and leaves it at the end only for a negative end indent. -/
theorem root_adr0352_i5_rule_default_length (measure start : Int) (endIndent : Option Int) :
    start + lengthOf measure start none endIndent = measure - endIndent.getD 0 ∧
      outEnd measure start (lengthOf measure start none endIndent) = max 0 (-(endIndent.getD 0)) := by
  simp only [lengthOf, outEnd]
  constructor
  · omega
  · congr 1; omega

end RuleCheck
