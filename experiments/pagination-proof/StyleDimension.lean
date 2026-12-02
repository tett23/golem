import DecimalWidth
namespace StyleDimension
open HeadingBlock UnitsFrame DecimalWidth
set_option autoImplicit false

/-! The dimensions of style.toml (`parseDim` and `parseSignedDim` of
    Golem.Project.Style.Types) on the characters of the written text: the text
    without its surrounding spaces, a number of digits and points, and a
    unit of `pt`, `in`, `mm`, `Q`, `H` or `zw`. -/

/-- `Data.Char.isSpace`: the ASCII controls 9 to 13, the space, and the
    Unicode spaces (general category Zs). -/
def isSpace (c : Char) : Bool :=
  let n := c.toNat
  n == 32 || (9 ≤ n && n ≤ 13) || n == 0xa0 || n == 0x1680 ||
    (0x2000 ≤ n && n ≤ 0x200a) || n == 0x202f || n == 0x205f || n == 0x3000

/-- `Data.Char.isDigit`: the ASCII digits only. -/
def isDigit (c : Char) : Bool := 48 ≤ c.toNat && c.toNat ≤ 57

def digitVal (c : Char) : Nat := c.toNat - 48

/-- `T.strip`. -/
def strip (s : List Char) : List Char :=
  ((s.dropWhile isSpace).reverse.dropWhile isSpace).reverse

/-- `T.span`. -/
def span (p : Char → Bool) : List Char → List Char × List Char
  | [] => ([], [])
  | c :: cs => if p c then ((c :: (span p cs).1), (span p cs).2) else ([], c :: cs)

/-- `T.splitOn "."`. -/
def splitDot : List Char → List (List Char)
  | [] => [[]]
  | c :: cs =>
    if c = '.' then [] :: splitDot cs
    else match splitDot cs with
      | g :: gs => (c :: g) :: gs
      | [] => [[c]]

/-- The number of `parseDim`, as the earlier increment's `decimal`. -/
def decimalC (num : List Char) : Option (Nat × Nat) :=
  match splitDot num with
  | [i] => decimal (i.map digitVal) none
  | [i, f] => decimal (i.map digitVal) (some (f.map digitVal))
  | _ => none

inductive DUnit where
  | len (u : UnitsFrame.Unit)
  | zw

def unitText : DUnit → List Char
  | .len .pt => ['p', 't']
  | .len .inch => ['i', 'n']
  | .len .mm => ['m', 'm']
  | .len .q => ['Q']
  | .len .h => ['H']
  | .zw => ['z', 'w']

def unitOf : List Char → Option DUnit
  | ['p', 't'] => some (.len .pt)
  | ['i', 'n'] => some (.len .inch)
  | ['m', 'm'] => some (.len .mm)
  | ['Q'] => some (.len .q)
  | ['H'] => some (.len .h)
  | ['z', 'w'] => some .zw
  | _ => none

/-- `Dim`: an absolute length in sp, or `n / d` zw. -/
inductive Dim where
  | abs (s : Int)
  | zw (n : Int) (d : Nat)
  deriving DecidableEq

def numeric (c : Char) : Bool := isDigit c || c == '.'

/-- `parseDim` after `T.strip`. -/
def core (s : List Char) : Option Dim :=
  if s = ['0'] ∨ s = ['-', '0'] then some (.abs 0) else
  match decimalC (span numeric s).1, unitOf (span numeric s).2 with
  | some (n, d), some (.len u) => some (.abs (toSp u n d))
  | some (n, d), some .zw => some (.zw n d)
  | _, _ => none

def parseDim (s : List Char) : Option Dim := core (strip s)

def neg : Dim → Dim
  | .abs x => .abs (-x)
  | .zw n d => .zw (-n) d

/-- `parseSignedDim`: one leading `-` right before the number; a second `-`
    or a space after it is not a dimension (root ADR 0486). -/
def parseSignedDim (s : List Char) : Option Dim :=
  match strip s with
  | '-' :: rest => if rest.head? = some '-' ∨ rest.head?.any isSpace = true then none else (parseDim rest).map neg
  | _ => parseDim s

/-- `zwToSp`: Haskell's `round`, half to even and symmetric about zero. -/
def zwSp (fs : Nat) (n : Int) (d : Nat) : Int :=
  if 0 ≤ n then (roundHalfEven (n.toNat * fs) d : Int) else -(roundHalfEven ((-n).toNat * fs) d : Int)

/-- `dimToSp`. -/
def dimToSp (fs : Nat) : Dim → Int
  | .abs s => s
  | .zw n d => zwSp fs n d

private theorem span_append (p : Char → Bool) (a b : List Char) (ha : ∀ c ∈ a, p c = true)
    (hb : ∀ c, b.head? = some c → p c = false) : span p (a ++ b) = (a, b) := by
  induction a with
  | nil =>
    cases b with
    | nil => rfl
    | cons c cs => simp [span, hb c rfl]
  | cons c cs ih =>
    have hc := ha c (List.mem_cons_self c cs)
    have ih' := ih (fun x hx => ha x (List.mem_cons_of_mem c hx))
    simp only [List.cons_append, span, hc, ite_true]
    rw [show List.append cs b = cs ++ b from rfl, ih']

private theorem splitDot_plain (a : List Char) (ha : ∀ c ∈ a, c ≠ '.') : splitDot a = [a] := by
  induction a with
  | nil => rfl
  | cons c cs ih =>
    have hc := ha c (List.mem_cons_self c cs)
    rw [splitDot, if_neg hc, ih (fun x hx => ha x (List.mem_cons_of_mem c hx))]

private theorem splitDot_point (a b : List Char) (ha : ∀ c ∈ a, c ≠ '.') :
    splitDot (a ++ '.' :: b) = a :: splitDot b := by
  induction a with
  | nil => simp [splitDot]
  | cons c cs ih =>
    have hc := ha c (List.mem_cons_self c cs)
    rw [List.cons_append, splitDot, if_neg hc, ih (fun x hx => ha x (List.mem_cons_of_mem c hx))]

private theorem mem_app (a b : List Char) (c : Char) (h : c ∈ a ++ b) : c ∈ a ∨ c ∈ b := by
  induction a with
  | nil => exact Or.inr h
  | cons x xs ih =>
    cases h with
    | head => exact Or.inl (List.Mem.head _)
    | tail _ h' =>
      rcases ih h' with h'' | h''
      · exact Or.inl (List.Mem.tail _ h'')
      · exact Or.inr h''

private theorem mem_app_right (a b : List Char) (c : Char) (h : c ∈ b) : c ∈ a ++ b := by
  induction a with
  | nil => exact h
  | cons x xs ih => exact List.Mem.tail _ ih

private theorem digit_not_point (c : Char) (h : isDigit c = true) : c ≠ '.' := by
  intro hc; subst hc; simp [isDigit] at h

/-- Digits and digits after a point are the earlier increment's `decimal`. -/
theorem root_adr0352_i5_dim_decimal (i f : List Char) (hi : ∀ c ∈ i, isDigit c = true)
    (hf : ∀ c ∈ f, isDigit c = true) :
    decimalC i = decimal (i.map digitVal) none ∧
      decimalC (i ++ '.' :: f) = decimal (i.map digitVal) (some (f.map digitVal)) := by
  have pi : ∀ c ∈ i, c ≠ '.' := fun c h => digit_not_point c (hi c h)
  have pf : ∀ c ∈ f, c ≠ '.' := fun c h => digit_not_point c (hf c h)
  constructor
  · unfold decimalC; rw [splitDot_plain i pi]
  · unfold decimalC; rw [splitDot_point i f pi, splitDot_plain f pf]

private theorem dropWhile_keep (p : Char → Bool) (c : Char) (cs : List Char) (h : p c = false) :
    (c :: cs).dropWhile p = c :: cs := by
  simp [List.dropWhile, h]

private theorem strip_keep (a b : Char) (m : List Char) (ha : isSpace a = false) (hb : isSpace b = false) :
    strip (a :: m ++ [b]) = a :: m ++ [b] := by
  unfold strip
  rw [List.cons_append, dropWhile_keep isSpace a (m ++ [b]) ha]
  rw [show (a :: (m ++ [b])).reverse = b :: (a :: m).reverse by simp]
  rw [dropWhile_keep isSpace b _ hb]
  simp

private theorem unit_split (k : DUnit) : ∃ m b, unitText k = m ++ [b] ∧ isSpace b = false ∧
    (∀ c, (unitText k).head? = some c → numeric c = false) ∧ unitOf (unitText k) = some k := by
  cases k with
  | len u =>
    cases u
    · exact ⟨['p'], 't', rfl, by decide, by decide, rfl⟩
    · exact ⟨['m'], 'm', rfl, by decide, by decide, rfl⟩
    · exact ⟨['i'], 'n', rfl, by decide, by decide, rfl⟩
    · exact ⟨[], 'Q', rfl, by decide, by decide, rfl⟩
    · exact ⟨[], 'H', rfl, by decide, by decide, rfl⟩
  | zw => exact ⟨['z'], 'w', rfl, by decide, by decide, rfl⟩

private theorem not_zero_text (a : Char) (m : List Char) (b : Char) (hm : '.' ∈ m) :
    ¬ (a :: m ++ [b] = ['0'] ∨ a :: m ++ [b] = ['-', '0']) := by
  intro h
  rcases h with h | h
  · have := congrArg List.length h; simp at this
  · cases m with
    | nil => simp at hm
    | cons x xs =>
      cases xs with
      | nil => have := congrArg List.length h; simp at this
      | cons y ys => have := congrArg List.length h; simp at this

/-- A written decimal with its unit, read from the characters: the exact
    rational in the unit, as `toSp`, or as zw. -/
private theorem parse_decimal (k : DUnit) (a : Char) (as f : List Char)
    (hi : ∀ c ∈ a :: as, isDigit c = true) (hf : ∀ c ∈ f, isDigit c = true) :
    parseDim (a :: as ++ '.' :: f ++ unitText k) =
      match decimal ((a :: as).map digitVal) (some (f.map digitVal)), k with
      | some (n, d), .len u => some (.abs (toSp u n d))
      | some (n, d), .zw => some (.zw n d)
      | none, _ => none := by
  obtain ⟨m, b, hk, hb, hh, hu⟩ := unit_split k
  have ha : isSpace a = false := by
    have := hi a (List.mem_cons_self a as)
    revert this; simp only [isDigit, isSpace]
    generalize a.toNat = n
    intro h; simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    have : n = 48 ∨ n = 49 ∨ n = 50 ∨ n = 51 ∨ n = 52 ∨ n = 53 ∨ n = 54 ∨ n = 55 ∨ n = 56 ∨ n = 57 := by omega
    rcases this with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl
  have hs : a :: as ++ '.' :: f ++ unitText k = a :: (as ++ '.' :: f ++ m) ++ [b] := by
    rw [hk]; simp
  unfold parseDim
  rw [hs, strip_keep a b _ ha hb, ← hs]
  unfold core
  have hdot : '.' ∈ as ++ '.' :: f ++ m := by
    rw [List.append_assoc]; exact mem_app_right as _ _ (List.Mem.head _)
  rw [hs, if_neg (not_zero_text a _ b hdot), ← hs]
  have hnum : ∀ c ∈ a :: as ++ '.' :: f, numeric c = true := by
    intro c hc
    simp only [numeric, Bool.or_eq_true, beq_iff_eq]
    rcases mem_app (a :: as) _ c hc with hc | hc
    · exact Or.inl (hi c hc)
    · cases hc with
      | head => exact Or.inr rfl
      | tail _ hc => exact Or.inl (hf c hc)
  rw [List.append_assoc, ← List.append_assoc, span_append numeric _ _ hnum hh]
  simp only
  rw [hu, (root_adr0352_i5_dim_decimal (a :: as) f hi hf).2]
  cases decimal ((a :: as).map digitVal) (some (f.map digitVal)) with
  | none => cases k <;> rfl
  | some p => cases k <;> rfl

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

/-- A trailing zero of the fraction never changes a dimension in sp, in any
    unit and at any size of type. -/
theorem root_adr0352_i5_dim_trailing_zero (fs : Nat) (k : DUnit) (i f : List Char) (hi0 : i ≠ [])
    (hf0 : f ≠ []) (hi : ∀ c ∈ i, isDigit c = true) (hf : ∀ c ∈ f, isDigit c = true) :
    (parseDim (i ++ '.' :: (f ++ ['0']) ++ unitText k)).map (dimToSp fs) =
      (parseDim (i ++ '.' :: f ++ unitText k)).map (dimToSp fs) := by
  cases i with
  | nil => exact absurd rfl hi0
  | cons a as =>
    have hf' : ∀ c ∈ f ++ ['0'], isDigit c = true := by
      intro c hc
      rcases mem_app _ _ c hc with hc | hc
      · exact hf c hc
      · cases hc with
        | head => decide
        | tail _ hc => cases hc
    rw [parse_decimal k a as _ hi hf', parse_decimal k a as f hi hf]
    cases f with
    | nil => exact absurd rfl hf0
    | cons b bs =>
      have hd1 : decimal ((a :: as).map digitVal) (some ((b :: bs ++ ['0']).map digitVal)) =
          some (value ((a :: as).map digitVal ++ (b :: bs).map digitVal ++ [0]),
            10 ^ ((b :: bs).length + 1)) := by
        have h0 : digitVal '0' = 0 := rfl
        simp [decimal, List.map_append, List.append_assoc, h0]
      have hd2 : decimal ((a :: as).map digitVal) (some ((b :: bs).map digitVal)) =
          some (value ((a :: as).map digitVal ++ (b :: bs).map digitVal),
            10 ^ (b :: bs).length) := by
        simp [decimal]
      rw [hd1, hd2]
      have hv : value ((a :: as).map digitVal ++ (b :: bs).map digitVal ++ [0]) =
          value ((a :: as).map digitVal ++ (b :: bs).map digitVal) * 10 := by
        rw [root_adr0352_i5_value_append]; simp [value]
      rw [hv, Nat.pow_succ]
      generalize value ((a :: as).map digitVal ++ (b :: bs).map digitVal) = n
      generalize 10 ^ (b :: bs).length = d
      cases k with
      | len u =>
        simp only [Option.map, dimToSp]
        congr 2
        unfold toSp
        rw [show n * 10 * (spPer u).1 = (n * (spPer u).1) * 10 by rw [Nat.mul_right_comm],
          show d * 10 * (spPer u).2 = (d * (spPer u).2) * 10 by rw [Nat.mul_right_comm],
          roundHalfEven_scale _ _ 10 (by decide)]
      | zw =>
        simp only [Option.map, dimToSp, zwSp]
        have h1 : (0 : Int) ≤ ((n * 10 : Nat) : Int) := Int.ofNat_nonneg _
        have h2 : (0 : Int) ≤ ((n : Nat) : Int) := Int.ofNat_nonneg _
        rw [if_pos h1, if_pos h2, Int.toNat_ofNat, Int.toNat_ofNat]
        congr 2
        rw [show n * 10 * fs = (n * fs) * 10 by rw [Nat.mul_right_comm],
          roundHalfEven_scale _ _ 10 (by decide)]

private theorem zwSp_neg (fs : Nat) (n : Int) (d : Nat) : zwSp fs (-n) d = -zwSp fs n d := by
  unfold zwSp
  by_cases h : 0 ≤ n
  · by_cases h' : 0 ≤ -n
    · have : n = 0 := by omega
      subst this
      have h0 : roundHalfEven 0 d = 0 := by
        unfold roundHalfEven; simp only [Nat.zero_div, Nat.zero_mod]; split <;> (try split) <;> simp_all
      simp [h0]
    · rw [if_neg h', if_pos h, Int.neg_neg]
  · rw [if_pos (by omega : (0 : Int) ≤ -n), if_neg h, Int.neg_neg]

/-- A leading minus right before the number negates the dimension, and
    Haskell's `round` keeps the negated length in sp the negation of the
    length, at any size of type. -/
theorem root_adr0352_i5_dim_signed (fs : Nat) (s : List Char) (hs : strip ('-' :: s) = '-' :: s)
    (hm : s.head? ≠ some '-') (hw : s.head?.any isSpace = false) :
    (parseSignedDim ('-' :: s)).map (dimToSp fs) = (parseDim s).map (fun x => -dimToSp fs x) := by
  unfold parseSignedDim
  rw [hs]
  simp only [if_neg (show ¬(s.head? = some '-' ∨ s.head?.any isSpace = true) by simp [hm, hw])]
  cases parseDim s with
  | none => rfl
  | some x =>
    cases x with
    | abs v => rfl
    | zw n d => simp only [Option.map, neg, dimToSp, zwSp_neg]

/-- Two leading minuses are not a dimension. -/
theorem root_adr0352_i5_dim_double_minus (s rest : List Char) (hs : strip s = '-' :: '-' :: rest) :
    parseSignedDim s = none := by
  unfold parseSignedDim
  rw [hs]
  rfl

/-- An unsigned dimension is never negative in sp, at any size of type. -/
theorem root_adr0352_i5_dim_nonneg (fs : Nat) (s : List Char) (x : Dim) (h : parseDim s = some x) :
    0 ≤ dimToSp fs x := by
  unfold parseDim core at h
  split at h
  · cases h; exact Int.le_refl 0
  · split at h
    · cases h; exact Int.ofNat_nonneg _
    · cases h
      simp only [dimToSp, zwSp, if_pos (Int.ofNat_nonneg _)]
      exact Int.ofNat_nonneg _
    · cases h

/-- A number followed by anything but the six units is not a dimension. -/
theorem root_adr0352_i5_dim_unknown_unit (num u : List Char) (hn : ∀ c ∈ num, numeric c = true)
    (hh : ∀ c, u.head? = some c → numeric c = false) (hu : unitOf u = none)
    (hz : ¬ (num ++ u = ['0'] ∨ num ++ u = ['-', '0'])) :
    core (num ++ u) = none := by
  unfold core
  rw [if_neg hz, span_append numeric num u hn hh, hu]
  cases decimalC num with
  | none => rfl
  | some p => rfl

end StyleDimension
