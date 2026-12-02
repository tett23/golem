import NarrowCount
namespace ExclusionGeometry
open NarrowCount
set_option autoImplicit false

/-! The inputs of `narrowCount` from the geometry of the figure and the
    paragraphs beside it: the lines the exclusion covers on the grid
    (`areaLines` of Wrap.hs) and, in free placement, whether each line
    overlaps it (`intersects (rowExtent ...)` of FreeGeometry.hs at
    Flow/Build.hs:1178, with the starts of `besideRows`). -/

/-- `areaLines pitch gap depth` with `length = depth + gap`: the grid lines
    the exclusion covers, rounding up. -/
def areaLines (pitch length : Nat) : Nat := (length + pitch - 1) / pitch

/-- The exclusion covers the whole length of the figure and its gap. -/
theorem root_adr0352_i5_area_covers (pitch length : Nat) (hp : 0 < pitch) :
    length ≤ areaLines pitch length * pitch := by
  unfold areaLines
  have h1 := Nat.div_add_mod (length + pitch - 1) pitch
  have h2 := Nat.mod_lt (length + pitch - 1) hp
  generalize (length + pitch - 1) / pitch = q at *
  rw [Nat.mul_comm q pitch]
  generalize pitch * q = m at *
  generalize (length + pitch - 1) % pitch = r at *
  omega

/-- No line more than needed: one line fewer would not cover the length. -/
theorem root_adr0352_i5_area_least (pitch length : Nat) (hp : 0 < pitch) :
    areaLines pitch length * pitch < length + pitch := by
  unfold areaLines
  have h1 := Nat.div_add_mod (length + pitch - 1) pitch
  generalize (length + pitch - 1) / pitch = q at *
  rw [Nat.mul_comm q pitch]
  generalize pitch * q = m at *
  generalize (length + pitch - 1) % pitch = r at *
  omega

/-- `faceOffset`: where the virtual face starts in its line box. -/
def faceOffset (pitch face : Int) : Int := Int.fdiv pitch 2 - Int.fdiv face 2

/-- `rowExtent start pitch face`: the union of the line box and its face. -/
def rowExtent (start pitch face : Int) : Int × Int :=
  (start + min 0 (faceOffset pitch face), start + max pitch (faceOffset pitch face + face))

/-- `intersects`: two extents overlap. -/
def intersects (x y : Int × Int) : Bool := decide (max x.1 y.1 < min x.2 y.2)

/-- A paragraph beside the figure: its lines, its line pitch, its font
    size, and the space before it (`gapBetween`). -/
structure Beside where
  lines : Nat
  pitch : Int
  face : Int
  gap : Int

/-- The starts of `n` lines from `start`, one pitch apart. -/
def lineStarts : Int → Int → Nat → List Int
  | _, _, 0 => []
  | start, pitch, n + 1 => start :: lineStarts (start + pitch) pitch n

/-- Whether each line of the paragraphs overlaps the exclusion `(0, length)`,
    the paragraphs one after the other from `distance` (`besideRows`). -/
def flags (length distance : Int) : List Beside → List Bool
  | [] => []
  | q :: qs =>
    (lineStarts (distance + q.gap) q.pitch q.lines).map (fun start =>
        intersects (rowExtent start q.pitch q.face) (0, length)) ++
      flags length (distance + q.gap + q.lines * q.pitch) qs

/-- A line whose start is not before the top of the exclusion overlaps it
    exactly when its extent starts before the end of the exclusion. -/
theorem root_adr0352_i5_overlap_iff (start pitch face length : Int) (hs : 0 ≤ start) (hp : 0 < pitch)
    (hl : 0 < length) :
    intersects (rowExtent start pitch face) (0, length) = decide (start + min 0 (faceOffset pitch face) < length) := by
  unfold intersects rowExtent
  simp only
  generalize faceOffset pitch face = a
  apply decide_eq_decide.mpr
  constructor <;> intro h <;> omega

/-- Within one paragraph the overlapping lines come first: if a line does not
    overlap, no later line of the paragraph does. -/
theorem root_adr0352_i5_overlap_within (q : Beside) (start length : Int) (j k : Nat)
    (hs : 0 ≤ start) (hp : 0 < q.pitch) (hl : 0 < length) (hjk : j ≤ k)
    (hj : intersects (rowExtent (start + j * q.pitch) q.pitch q.face) (0, length) = false) :
    intersects (rowExtent (start + k * q.pitch) q.pitch q.face) (0, length) = false := by
  have hj0 : 0 ≤ start + (j : Int) * q.pitch := by
    have : (0 : Int) ≤ (j : Int) * q.pitch := Int.mul_nonneg (Int.ofNat_nonneg j) (Int.le_of_lt hp); omega
  have hk0 : 0 ≤ start + (k : Int) * q.pitch := by
    have : (0 : Int) ≤ (k : Int) * q.pitch := Int.mul_nonneg (Int.ofNat_nonneg k) (Int.le_of_lt hp); omega
  rw [root_adr0352_i5_overlap_iff _ _ _ _ hj0 hp hl] at hj
  rw [root_adr0352_i5_overlap_iff _ _ _ _ hk0 hp hl]
  have hmul : (j : Int) * q.pitch ≤ (k : Int) * q.pitch :=
    Int.mul_le_mul_of_nonneg_right (Int.ofNat_le.mpr hjk) (Int.le_of_lt hp)
  simp only [decide_eq_false_iff_not, Int.not_lt] at hj ⊢
  omega

/-- The start of the extent of each line (`fst (rowExtent ...)`), the
    paragraphs one after the other from `distance`. -/
def lows (distance : Int) : List Beside → List Int
  | [] => []
  | q :: qs =>
    (lineStarts (distance + q.gap) q.pitch q.lines).map (fun start =>
        start + min 0 (faceOffset q.pitch q.face)) ++
      lows (distance + q.gap + q.lines * q.pitch) qs

/-- Paragraphs as `besideRows` makes them: positive pitches, no negative space. -/
def Proper : List Beside → Prop
  | [] => True
  | q :: qs => 0 < q.pitch ∧ 0 ≤ q.gap ∧ Proper qs

private theorem map_congr' {α β : Type} (f g : α → β) : ∀ (xs : List α), (∀ x ∈ xs, f x = g x) → xs.map f = xs.map g
  | [], _ => rfl
  | x :: xs, h => by
    simp only [List.map]
    rw [h x (List.Mem.head _), map_congr' f g xs (fun y hy => h y (List.Mem.tail _ hy))]

private theorem map_map' {α β γ : Type} (f : α → β) (g : β → γ) (xs : List α) :
    (xs.map f).map g = xs.map (fun x => g (f x)) := by
  induction xs with
  | nil => rfl
  | cons x xs ih => simp only [List.map, ih]

private theorem starts_ge (start pitch : Int) (n : Nat) (hp : 0 ≤ pitch) :
    ∀ x ∈ lineStarts start pitch n, start ≤ x := by
  induction n generalizing start with
  | zero => intro x hx; cases hx
  | succ n ih =>
    intro x hx
    cases hx with
    | head => exact Int.le_refl _
    | tail _ hx' => have := ih (start + pitch) x hx'; omega

/-- Each flag is whether the extent of its line starts before the end of
    the exclusion. -/
theorem root_adr0352_i5_flags_lows (length distance : Int) (paras : List Beside)
    (hd : 0 ≤ distance) (hp : Proper paras) (hl : 0 < length) :
    flags length distance paras = (lows distance paras).map (fun x => decide (x < length)) := by
  induction paras generalizing distance with
  | nil => rfl
  | cons q qs ih =>
    obtain ⟨hq, hg, hr⟩ := hp
    simp only [flags, lows, List.map_append]
    have hn : (0 : Int) ≤ (q.lines : Int) * q.pitch := Int.mul_nonneg (Int.ofNat_nonneg _) (Int.le_of_lt hq)
    rw [ih _ (by omega) hr, map_map']
    congr 1
    apply map_congr'
    intro st hst
    have := starts_ge (distance + q.gap) q.pitch q.lines (Int.le_of_lt hq) st hst
    exact root_adr0352_i5_overlap_iff _ _ _ _ (by omega) hq hl

/-- Numbers that never decrease. -/
def Mono : List Int → Prop
  | [] => True
  | [_] => True
  | x :: y :: rest => x ≤ y ∧ Mono (y :: rest)

private theorem mono_tail (x : Int) (rest : List Int) (length : Int) (h : Mono (x :: rest))
    (hx : ¬ x < length) : ∀ y ∈ rest, ¬ y < length := by
  induction rest generalizing x with
  | nil => intro y hy; cases hy
  | cons z zs ih =>
    have hxz : x ≤ z := h.1
    have hz : ¬ z < length := by omega
    intro y hy
    cases hy with
    | head => exact hz
    | tail _ hy' => exact ih z h.2 hz y hy'

/-- If the starts of the extents never decrease, the overlapping lines are
    exactly the first ones: the cut counts every overlapping line, and no
    line after it overlaps. -/
theorem root_adr0352_i5_mono_cut (xs : List Int) (length : Int) (h : Mono xs) :
    freeCut (xs.map (fun x => decide (x < length))) = (xs.filter (fun x => decide (x < length))).length := by
  induction xs with
  | nil => rfl
  | cons x rest ih =>
    have hr : Mono rest := by
      cases rest with
      | nil => trivial
      | cons y ys => exact h.2
    by_cases hx : x < length
    · have : freeCut ((x :: rest).map (fun x => decide (x < length))) =
          freeCut (rest.map (fun x => decide (x < length))) + 1 := by
        simp only [freeCut, List.map, hx, decide_True]; rfl
      rw [this, ih hr]
      simp only [List.filter, hx, decide_True, List.length_cons]
    · have hall : ∀ y ∈ rest, ¬ y < length := mono_tail x rest length h hx
      have hf : (rest.filter (fun x => decide (x < length))).length = 0 := by
        clear ih h hr
        induction rest with
        | nil => rfl
        | cons z zs ihz =>
          have hz := hall z (List.Mem.head _)
          simp only [List.filter, hz, decide_False]
          exact ihz (fun y hy => hall y (List.Mem.tail _ hy))
      simp only [freeCut, List.map, hx, decide_False, List.filter, hf]
      rfl

/-- Never decreasing and not below `b`. -/
def MonoFrom : Int → List Int → Prop
  | _, [] => True
  | b, x :: xs => b ≤ x ∧ MonoFrom x xs

private theorem monoFrom_mono (b : Int) (xs : List Int) (h : MonoFrom b xs) : Mono xs := by
  induction xs generalizing b with
  | nil => trivial
  | cons x rest ih =>
    cases rest with
    | nil => trivial
    | cons y ys => exact ⟨h.2.1, ih x h.2⟩

private theorem monoFrom_weaken (a b : Int) (xs : List Int) (hab : a ≤ b) (h : MonoFrom b xs) : MonoFrom a xs := by
  cases xs with
  | nil => trivial
  | cons x rest => exact ⟨Int.le_trans hab h.1, h.2⟩

private theorem monoFrom_append (b m : Int) (xs ys : List Int) (hx : MonoFrom b xs)
    (hb : b ≤ m) (hm : ∀ x ∈ xs, x ≤ m) (hy : MonoFrom m ys) : MonoFrom b (xs ++ ys) := by
  induction xs generalizing b with
  | nil => exact monoFrom_weaken b m ys hb hy
  | cons x rest ih => exact ⟨hx.1, ih x hx.2 (hm x (List.Mem.head _)) (fun z hz => hm z (List.Mem.tail _ hz))⟩

private theorem block_mono (start step c : Int) (n : Nat) (hs : 0 < step) :
    MonoFrom (start + c) ((lineStarts start step n).map (fun x => x + c)) ∧
      ∀ x ∈ (lineStarts start step n).map (fun x => x + c), x ≤ start + (n : Int) * step + c := by
  induction n generalizing start with
  | zero => exact ⟨trivial, fun x hx => by cases hx⟩
  | succ n ih =>
    have ⟨hm, hb⟩ := ih (start + step)
    have hsucc : ((Nat.succ n : Nat) : Int) * step = (n : Int) * step + step := by
      rw [Int.ofNat_succ, Int.add_mul, Int.one_mul]
    refine ⟨⟨Int.le_refl _, monoFrom_weaken (start + c) (start + step + c) _ (by omega) hm⟩, ?_⟩
    intro x hx
    have hn : (0 : Int) ≤ (n : Int) * step := Int.mul_nonneg (Int.ofNat_nonneg _) (Int.le_of_lt hs)
    cases hx with
    | head => dsimp only; omega
    | tail _ hx' => have := hb x hx'; omega

/-- Paragraphs of one pitch and one size, with no negative space between
    them, have extents that start in order: by the theorem above, the free
    cut is then every overlapping line. -/
theorem root_adr0352_i5_uniform_mono (distance pitch face : Int) (paras : List Beside)
    (hp : 0 < pitch) (hq : ∀ q ∈ paras, q.pitch = pitch ∧ q.face = face ∧ 0 ≤ q.gap) :
    Mono (lows distance paras) := by
  apply monoFrom_mono (distance + min 0 (faceOffset pitch face))
  induction paras generalizing distance with
  | nil => trivial
  | cons q qs ih =>
    obtain ⟨hqp, hqf, hqg⟩ := hq q (List.Mem.head _)
    simp only [lows, hqp, hqf]
    have hb := block_mono (distance + q.gap) pitch (min 0 (faceOffset pitch face)) q.lines hp
    have hrest := ih (distance + q.gap + (q.lines : Int) * pitch) (fun r hr => hq r (List.Mem.tail _ hr))
    exact monoFrom_append _ (distance + q.gap + (q.lines : Int) * pitch + min 0 (faceOffset pitch face)) _ _
      (monoFrom_weaken _ _ _ (by omega) hb.1) (by
        have : (0 : Int) ≤ (q.lines : Int) * pitch := Int.mul_nonneg (Int.ofNat_nonneg _) (Int.le_of_lt hp)
        omega) hb.2 hrest

/-- With different sizes and pitches the starts need not be in order: here
    the first line overlaps, the second does not, and the third, of a
    paragraph whose size exceeds its pitch, overlaps again, so the free cut
    of 1 leaves an overlapping line after the figure. -/
theorem root_adr0352_i5_mixed_counterexample :
    flags 5 0 [⟨2, 10, 10, 0⟩, ⟨1, 10, 50, 0⟩] = [true, false, true] ∧
      freeCut (flags 5 0 [⟨2, 10, 10, 0⟩, ⟨1, 10, 50, 0⟩]) = 1 := by
  decide

end ExclusionGeometry
