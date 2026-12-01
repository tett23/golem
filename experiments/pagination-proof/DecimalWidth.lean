import UnitsFrame
namespace DecimalWidth
open HeadingBlock UnitsFrame
set_option autoImplicit false

/-! The decimals of a written width (`decimal` of Golem.Doc.FigureWidth):
    an integer part and an optional fraction, each a non-empty list of
    digits, read as the exact rational `value (i ++ f) / 10 ^ length f`. -/

/-- The digits as a number. -/
def value (ds : List Nat) : Nat := ds.foldl (fun acc d => acc * 10 + d) 0

/-- `decimal`: the numerator and the denominator, or nothing for an empty
    integer part or an empty fraction after the point. -/
def decimal (i : List Nat) (f : Option (List Nat)) : Option (Nat × Nat) :=
  match i with
  | [] => none
  | a :: as =>
    match f with
    | none => some (value (a :: as), 1)
    | some [] => none
    | some (d :: ds) => some (value (a :: as ++ d :: ds), 10 ^ (d :: ds).length)

private theorem foldl_from (ds : List Nat) (a : Nat) :
    ds.foldl (fun acc d => acc * 10 + d) a = a * 10 ^ ds.length + value ds := by
  induction ds generalizing a with
  | nil => simp [value]
  | cons d rest ih =>
    simp only [List.foldl, value, List.length_cons]
    rw [ih, ih (0 * 10 + d)]
    simp [Nat.pow_succ, Nat.add_mul, Nat.mul_assoc, Nat.add_assoc]
    rw [Nat.mul_comm 10 (10 ^ _)]

/-- The digits after others shift them by the length of the later ones. -/
theorem root_adr0352_i5_value_append (i f : List Nat) :
    value (i ++ f) = value i * 10 ^ f.length + value f := by
  unfold value
  rw [List.foldl_append]
  exact foldl_from f _

/-- Zeros before the integer part change nothing. -/
theorem root_adr0352_i5_value_leading_zero (ds : List Nat) : value (0 :: ds) = value ds := by
  have := root_adr0352_i5_value_append [0] ds
  simp [value] at this ⊢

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

/-- A trailing zero of the fraction never changes the length in sp, in any unit. -/
theorem root_adr0352_i5_trailing_zero (u : UnitsFrame.Unit) (i f : List Nat) (hi : i ≠ []) (hf : f ≠ []) :
    (decimal i (some (f ++ [0]))).map (fun (n, d) => toSp u n d) =
      (decimal i (some f)).map (fun (n, d) => toSp u n d) := by
  cases i with
  | nil => exact absurd rfl hi
  | cons a as =>
    cases f with
    | nil => exact absurd rfl hf
    | cons b bs =>
      have hd1 : decimal (a :: as) (some (b :: bs ++ [0])) =
          some (value (a :: as ++ (b :: bs ++ [0])), 10 ^ (b :: bs ++ [0]).length) := by
        show decimal (a :: as) (some (b :: (bs ++ [0]))) = _
        rfl
      have hd2 : decimal (a :: as) (some (b :: bs)) =
          some (value (a :: as ++ b :: bs), 10 ^ (b :: bs).length) := rfl
      rw [hd1, hd2]
      simp only [Option.map]
      have hlen : (b :: bs ++ [0]).length = (b :: bs).length + 1 := by simp
      have hv : value (a :: as ++ (b :: bs ++ [0])) = value (a :: as ++ b :: bs) * 10 := by
        rw [← List.append_assoc, root_adr0352_i5_value_append]
        simp [value]
      rw [hv, hlen, Nat.pow_succ]
      congr 1
      unfold toSp
      rw [show value (a :: as ++ b :: bs) * 10 * (spPer u).1 = (value (a :: as ++ b :: bs) * (spPer u).1) * 10 by
            rw [Nat.mul_right_comm],
        show 10 ^ (b :: bs).length * 10 * (spPer u).2 = (10 ^ (b :: bs).length * (spPer u).2) * 10 by
            rw [Nat.mul_right_comm],
        roundHalfEven_scale _ _ 10 (by decide)]

/-- An integer and the same integer with a fraction of zeros are the same length. -/
theorem root_adr0352_i5_zero_fraction (u : UnitsFrame.Unit) (i : List Nat) (hi : i ≠ []) :
    (decimal i (some [0])).map (fun (n, d) => toSp u n d) =
      (decimal i none).map (fun (n, d) => toSp u n d) := by
  cases i with
  | nil => exact absurd rfl hi
  | cons a as =>
    have hd1 : decimal (a :: as) (some [0]) = some (value (a :: as ++ [0]), 10 ^ [0].length) := rfl
    have hd2 : decimal (a :: as) none = some (value (a :: as), 1) := rfl
    rw [hd1, hd2]
    simp only [Option.map]
    have hv : value (a :: as ++ [0]) = value (a :: as) * 10 := by
      rw [root_adr0352_i5_value_append]; simp [value]
    rw [hv]
    congr 1
    unfold toSp
    rw [show value (a :: as) * 10 * (spPer u).1 = (value (a :: as) * (spPer u).1) * 10 by
          rw [Nat.mul_right_comm],
      show 10 ^ [0].length * (spPer u).2 = (1 * (spPer u).2) * 10 by simp [Nat.mul_comm],
      roundHalfEven_scale _ _ 10 (by decide)]

/-- An empty integer part or an empty fraction is not a number. -/
theorem root_adr0352_i5_decimal_rejects (f : Option (List Nat)) (i : List Nat) :
    decimal [] f = none ∧ decimal i (some []) = none := by
  constructor
  · cases f <;> rfl
  · cases i <;> rfl

end DecimalWidth
