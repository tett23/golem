import ExclusionGeometry
open ExclusionGeometry
set_option autoImplicit false

/-! The grid lines of the exclusion: pitches 1 to 3, lengths 0 to 7. -/
example : areaLines 1 0 = 0 := by decide
example : areaLines 1 1 = 1 := by decide
example : areaLines 1 2 = 2 := by decide
example : areaLines 1 3 = 3 := by decide
example : areaLines 1 4 = 4 := by decide
example : areaLines 1 5 = 5 := by decide
example : areaLines 1 6 = 6 := by decide
example : areaLines 1 7 = 7 := by decide
example : areaLines 2 0 = 0 := by decide
example : areaLines 2 1 = 1 := by decide
example : areaLines 2 2 = 1 := by decide
example : areaLines 2 3 = 2 := by decide
example : areaLines 2 4 = 2 := by decide
example : areaLines 2 5 = 3 := by decide
example : areaLines 2 6 = 3 := by decide
example : areaLines 2 7 = 4 := by decide
example : areaLines 3 0 = 0 := by decide
example : areaLines 3 1 = 1 := by decide
example : areaLines 3 2 = 1 := by decide
example : areaLines 3 3 = 1 := by decide
example : areaLines 3 4 = 2 := by decide
example : areaLines 3 5 = 2 := by decide
example : areaLines 3 6 = 2 := by decide
example : areaLines 3 7 = 3 := by decide

/-! Whether a line overlaps the exclusion: starts around both ends, faces smaller and larger than the pitch. -/
example : intersects (rowExtent (0) 10 10) (0, 1) = true := by decide
example : intersects (rowExtent (0) 10 10) (0, 1) = true := by decide
example : intersects (rowExtent (1) 10 10) (0, 1) = false := by decide
example : intersects (rowExtent (2) 10 10) (0, 1) = false := by decide
example : intersects (rowExtent (0) 10 4) (0, 1) = true := by decide
example : intersects (rowExtent (0) 10 4) (0, 1) = true := by decide
example : intersects (rowExtent (1) 10 4) (0, 1) = false := by decide
example : intersects (rowExtent (2) 10 4) (0, 1) = false := by decide
example : intersects (rowExtent (0) 4 10) (0, 1) = true := by decide
example : intersects (rowExtent (0) 4 10) (0, 1) = true := by decide
example : intersects (rowExtent (1) 4 10) (0, 1) = true := by decide
example : intersects (rowExtent (2) 4 10) (0, 1) = true := by decide
example : intersects (rowExtent (0) 15 9) (0, 1) = true := by decide
example : intersects (rowExtent (0) 15 9) (0, 1) = true := by decide
example : intersects (rowExtent (1) 15 9) (0, 1) = false := by decide
example : intersects (rowExtent (2) 15 9) (0, 1) = false := by decide
example : intersects (rowExtent (-5) 10 10) (0, 10) = true := by decide
example : intersects (rowExtent (0) 10 10) (0, 10) = true := by decide
example : intersects (rowExtent (9) 10 10) (0, 10) = true := by decide
example : intersects (rowExtent (10) 10 10) (0, 10) = false := by decide
example : intersects (rowExtent (11) 10 10) (0, 10) = false := by decide
example : intersects (rowExtent (-5) 10 4) (0, 10) = true := by decide
example : intersects (rowExtent (0) 10 4) (0, 10) = true := by decide
example : intersects (rowExtent (9) 10 4) (0, 10) = true := by decide
example : intersects (rowExtent (10) 10 4) (0, 10) = false := by decide
example : intersects (rowExtent (11) 10 4) (0, 10) = false := by decide
example : intersects (rowExtent (-5) 4 10) (0, 10) = true := by decide
example : intersects (rowExtent (0) 4 10) (0, 10) = true := by decide
example : intersects (rowExtent (9) 4 10) (0, 10) = true := by decide
example : intersects (rowExtent (10) 4 10) (0, 10) = true := by decide
example : intersects (rowExtent (11) 4 10) (0, 10) = true := by decide
example : intersects (rowExtent (-5) 15 9) (0, 10) = true := by decide
example : intersects (rowExtent (0) 15 9) (0, 10) = true := by decide
example : intersects (rowExtent (9) 15 9) (0, 10) = true := by decide
example : intersects (rowExtent (10) 15 9) (0, 10) = false := by decide
example : intersects (rowExtent (11) 15 9) (0, 10) = false := by decide

/-! The flags of paragraphs one after the other. -/
example : flags 5 0 [] = [] := by decide
example : flags 5 0 [⟨2, 10, 10, 0⟩] = [true, false] := by decide
example : flags 25 0 [⟨2, 10, 10, 0⟩, ⟨2, 10, 10, 5⟩] = [true, true, false, false] := by decide
example : flags 5 0 [⟨2, 10, 10, 0⟩, ⟨1, 10, 50, 0⟩] = [true, false, true] := by decide
example : flags 30 0 [⟨3, 9, 7, 0⟩, ⟨2, 15, 10, 4⟩] = [true, true, true, false, false] := by decide
example : flags 0 0 [⟨2, 10, 10, 0⟩] = [false, false] := by decide

example (pitch length : Nat) (hp : 0 < pitch) : length ≤ areaLines pitch length * pitch :=
  root_adr0352_i5_area_covers pitch length hp
example (pitch length : Nat) (hp : 0 < pitch) : areaLines pitch length * pitch < length + pitch :=
  root_adr0352_i5_area_least pitch length hp
example (start pitch face length : Int) (hs : 0 ≤ start) (hp : 0 < pitch) (hl : 0 < length) :
    intersects (rowExtent start pitch face) (0, length) = decide (start + min 0 (faceOffset pitch face) < length) :=
  root_adr0352_i5_overlap_iff start pitch face length hs hp hl
example (length distance : Int) (paras : List Beside) (hd : 0 ≤ distance) (hp : Proper paras) (hl : 0 < length) :
    flags length distance paras = (lows distance paras).map (fun x => decide (x < length)) :=
  root_adr0352_i5_flags_lows length distance paras hd hp hl
example (xs : List Int) (length : Int) (h : Mono xs) :
    NarrowCount.freeCut (xs.map (fun x => decide (x < length))) = (xs.filter (fun x => decide (x < length))).length :=
  root_adr0352_i5_mono_cut xs length h
example (distance pitch face : Int) (paras : List Beside) (hp : 0 < pitch)
    (hq : ∀ q ∈ paras, q.pitch = pitch ∧ q.face = face ∧ 0 ≤ q.gap) : Mono (lows distance paras) :=
  root_adr0352_i5_uniform_mono distance pitch face paras hp hq
example (q : Beside) (start length : Int) (j k : Nat) (hs : 0 ≤ start) (hp : 0 < q.pitch) (hl : 0 < length) (hjk : j ≤ k)
    (hj : intersects (rowExtent (start + j * q.pitch) q.pitch q.face) (0, length) = false) :
    intersects (rowExtent (start + k * q.pitch) q.pitch q.face) (0, length) = false :=
  root_adr0352_i5_overlap_within q start length j k hs hp hl hjk hj
example : flags 5 0 [⟨2, 10, 10, 0⟩, ⟨1, 10, 50, 0⟩] = [true, false, true] ∧
    NarrowCount.freeCut (flags 5 0 [⟨2, 10, 10, 0⟩, ⟨1, 10, 50, 0⟩]) = 1 :=
  root_adr0352_i5_mixed_counterexample
