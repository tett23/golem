import DecimalWidth
open DecimalWidth UnitsFrame
set_option autoImplicit false

/-! Decimals: empty parts, leading zeros, fractions of one to four digits. -/
example : decimal [] none = none := by decide
example : decimal [] (some []) = none := by decide
example : decimal [] (some [0]) = none := by decide
example : decimal [] (some [5]) = none := by decide
example : decimal [] (some [5, 0]) = none := by decide
example : decimal [] (some [1, 2, 5]) = none := by decide
example : decimal [] (some [0, 0, 0, 1]) = none := by decide
example : decimal [0] none = (some (0, 1)) := by decide
example : decimal [0] (some []) = none := by decide
example : decimal [0] (some [0]) = (some (0, 10)) := by decide
example : decimal [0] (some [5]) = (some (5, 10)) := by decide
example : decimal [0] (some [5, 0]) = (some (50, 100)) := by decide
example : decimal [0] (some [1, 2, 5]) = (some (125, 1000)) := by decide
example : decimal [0] (some [0, 0, 0, 1]) = (some (1, 10000)) := by decide
example : decimal [1] none = (some (1, 1)) := by decide
example : decimal [1] (some []) = none := by decide
example : decimal [1] (some [0]) = (some (10, 10)) := by decide
example : decimal [1] (some [5]) = (some (15, 10)) := by decide
example : decimal [1] (some [5, 0]) = (some (150, 100)) := by decide
example : decimal [1] (some [1, 2, 5]) = (some (1125, 1000)) := by decide
example : decimal [1] (some [0, 0, 0, 1]) = (some (10001, 10000)) := by decide
example : decimal [0, 0, 7] none = (some (7, 1)) := by decide
example : decimal [0, 0, 7] (some []) = none := by decide
example : decimal [0, 0, 7] (some [0]) = (some (70, 10)) := by decide
example : decimal [0, 0, 7] (some [5]) = (some (75, 10)) := by decide
example : decimal [0, 0, 7] (some [5, 0]) = (some (750, 100)) := by decide
example : decimal [0, 0, 7] (some [1, 2, 5]) = (some (7125, 1000)) := by decide
example : decimal [0, 0, 7] (some [0, 0, 0, 1]) = (some (70001, 10000)) := by decide
example : decimal [2, 5, 0] none = (some (250, 1)) := by decide
example : decimal [2, 5, 0] (some []) = none := by decide
example : decimal [2, 5, 0] (some [0]) = (some (2500, 10)) := by decide
example : decimal [2, 5, 0] (some [5]) = (some (2505, 10)) := by decide
example : decimal [2, 5, 0] (some [5, 0]) = (some (25050, 100)) := by decide
example : decimal [2, 5, 0] (some [1, 2, 5]) = (some (250125, 1000)) := by decide
example : decimal [2, 5, 0] (some [0, 0, 0, 1]) = (some (2500001, 10000)) := by decide

example (i f : List Nat) : value (i ++ f) = value i * 10 ^ f.length + value f :=
  root_adr0352_i5_value_append i f
example (ds : List Nat) : value (0 :: ds) = value ds := root_adr0352_i5_value_leading_zero ds
example (u : UnitsFrame.Unit) (i f : List Nat) (hi : i ≠ []) (hf : f ≠ []) :
    (decimal i (some (f ++ [0]))).map (fun (n, d) => toSp u n d) = (decimal i (some f)).map (fun (n, d) => toSp u n d) :=
  root_adr0352_i5_trailing_zero u i f hi hf
example (u : UnitsFrame.Unit) (i : List Nat) (hi : i ≠ []) :
    (decimal i (some [0])).map (fun (n, d) => toSp u n d) = (decimal i none).map (fun (n, d) => toSp u n d) :=
  root_adr0352_i5_zero_fraction u i hi
example (f : Option (List Nat)) (i : List Nat) : decimal [] f = none ∧ decimal i (some []) = none :=
  root_adr0352_i5_decimal_rejects f i
