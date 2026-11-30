import NarrowCount
open NarrowCount
set_option autoImplicit false

/-! The grid cut: exclusions of 0 to 4 lines, with and without drop caps that start before or at its end. -/
example : gridCut 0 [] = 0 := by decide
example : gridCut 0 [⟨1, none⟩] = 0 := by decide
example : gridCut 0 [⟨3, some 2⟩] = 0 := by decide
example : gridCut 0 [⟨2, none⟩, ⟨3, some 4⟩] = 0 := by decide
example : gridCut 0 [⟨4, some 3⟩] = 0 := by decide
example : gridCut 0 [⟨1, some 2⟩, ⟨1, some 2⟩, ⟨5, some 3⟩] = 0 := by decide
example : gridCut 0 [⟨0, some 3⟩] = 0 := by decide
example : gridCut 0 [⟨2, some 1⟩, ⟨6, some 6⟩] = 0 := by decide
example : gridCut 1 [] = 1 := by decide
example : gridCut 1 [⟨1, none⟩] = 1 := by decide
example : gridCut 1 [⟨3, some 2⟩] = 2 := by decide
example : gridCut 1 [⟨2, none⟩, ⟨3, some 4⟩] = 1 := by decide
example : gridCut 1 [⟨4, some 3⟩] = 3 := by decide
example : gridCut 1 [⟨1, some 2⟩, ⟨1, some 2⟩, ⟨5, some 3⟩] = 2 := by decide
example : gridCut 1 [⟨0, some 3⟩] = 3 := by decide
example : gridCut 1 [⟨2, some 1⟩, ⟨6, some 6⟩] = 1 := by decide
example : gridCut 2 [] = 2 := by decide
example : gridCut 2 [⟨1, none⟩] = 2 := by decide
example : gridCut 2 [⟨3, some 2⟩] = 2 := by decide
example : gridCut 2 [⟨2, none⟩, ⟨3, some 4⟩] = 2 := by decide
example : gridCut 2 [⟨4, some 3⟩] = 3 := by decide
example : gridCut 2 [⟨1, some 2⟩, ⟨1, some 2⟩, ⟨5, some 3⟩] = 3 := by decide
example : gridCut 2 [⟨0, some 3⟩] = 3 := by decide
example : gridCut 2 [⟨2, some 1⟩, ⟨6, some 6⟩] = 2 := by decide
example : gridCut 3 [] = 3 := by decide
example : gridCut 3 [⟨1, none⟩] = 3 := by decide
example : gridCut 3 [⟨3, some 2⟩] = 3 := by decide
example : gridCut 3 [⟨2, none⟩, ⟨3, some 4⟩] = 6 := by decide
example : gridCut 3 [⟨4, some 3⟩] = 3 := by decide
example : gridCut 3 [⟨1, some 2⟩, ⟨1, some 2⟩, ⟨5, some 3⟩] = 5 := by decide
example : gridCut 3 [⟨0, some 3⟩] = 3 := by decide
example : gridCut 3 [⟨2, some 1⟩, ⟨6, some 6⟩] = 8 := by decide
example : gridCut 4 [] = 4 := by decide
example : gridCut 4 [⟨1, none⟩] = 4 := by decide
example : gridCut 4 [⟨3, some 2⟩] = 4 := by decide
example : gridCut 4 [⟨2, none⟩, ⟨3, some 4⟩] = 6 := by decide
example : gridCut 4 [⟨4, some 3⟩] = 4 := by decide
example : gridCut 4 [⟨1, some 2⟩, ⟨1, some 2⟩, ⟨5, some 3⟩] = 5 := by decide
example : gridCut 4 [⟨0, some 3⟩] = 4 := by decide
example : gridCut 4 [⟨2, some 1⟩, ⟨6, some 6⟩] = 8 := by decide

/-! The free cut: every list of up to four narrowed flags. -/
example : freeCut [] = 0 := by decide
example : freeCut [false] = 0 := by decide
example : freeCut [true] = 1 := by decide
example : freeCut [false, false] = 0 := by decide
example : freeCut [false, true] = 0 := by decide
example : freeCut [true, false] = 1 := by decide
example : freeCut [true, true] = 2 := by decide
example : freeCut [false, false, false] = 0 := by decide
example : freeCut [false, false, true] = 0 := by decide
example : freeCut [false, true, false] = 0 := by decide
example : freeCut [false, true, true] = 0 := by decide
example : freeCut [true, false, false] = 1 := by decide
example : freeCut [true, false, true] = 1 := by decide
example : freeCut [true, true, false] = 2 := by decide
example : freeCut [true, true, true] = 3 := by decide
example : freeCut [false, false, false, false] = 0 := by decide
example : freeCut [false, false, false, true] = 0 := by decide
example : freeCut [false, false, true, false] = 0 := by decide
example : freeCut [false, false, true, true] = 0 := by decide
example : freeCut [false, true, false, false] = 0 := by decide
example : freeCut [false, true, false, true] = 0 := by decide
example : freeCut [false, true, true, false] = 0 := by decide
example : freeCut [false, true, true, true] = 0 := by decide
example : freeCut [true, false, false, false] = 1 := by decide
example : freeCut [true, false, false, true] = 1 := by decide
example : freeCut [true, false, true, false] = 1 := by decide
example : freeCut [true, false, true, true] = 1 := by decide
example : freeCut [true, true, false, false] = 2 := by decide
example : freeCut [true, true, false, true] = 2 := by decide
example : freeCut [true, true, true, false] = 3 := by decide
example : freeCut [true, true, true, true] = 4 := by decide

example (exLines : Nat) (paras : List Para) : exLines ≤ gridCut exLines paras :=
  root_adr0352_i5_grid_cut_covers exLines paras
example (exLines : Nat) (paras : List Para) (e : Nat) (h : e ∈ dropEnds exLines 0 paras) :
    e ≤ gridCut exLines paras :=
  root_adr0352_i5_grid_cut_drops exLines paras e h
example (exLines : Nat) (paras : List Para) (m : Nat) (hc : exLines ≤ m)
    (hd : ∀ e ∈ dropEnds exLines 0 paras, e ≤ m) : gridCut exLines paras ≤ m :=
  root_adr0352_i5_grid_cut_least exLines paras m hc hd
example (natural pos : Nat) (paras : List Para) (e : Nat) (h : e ∈ dropEnds natural pos paras) :
    ∃ s n, s < natural ∧ e = s + n :=
  root_adr0352_i5_grid_cut_drop_source natural pos paras e h
example (exLines : Nat) (paras : List Para) (h : ∀ p ∈ paras, p.drop = none) :
    gridCut exLines paras = exLines :=
  root_adr0352_i5_grid_cut_plain exLines paras h
example (narrowed : List Bool) : freeCut narrowed ≤ narrowed.length :=
  root_adr0352_i5_free_cut_bound narrowed
example (narrowed : List Bool) (k : Nat) (hk : k < freeCut narrowed) : narrowed.get? k = some true :=
  root_adr0352_i5_free_cut_prefix narrowed k hk
example (narrowed : List Bool) (hk : freeCut narrowed < narrowed.length) :
    narrowed.get? (freeCut narrowed) = some false :=
  root_adr0352_i5_free_cut_maximal narrowed hk
