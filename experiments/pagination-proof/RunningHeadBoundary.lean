import RunningHead
open RunningHead PageArea
set_option autoImplicit false

/-! Anchors in both margins and at every side, baselines in both margins, and the fit of the outermost lines. -/
example : anchorY false 300 ⟨20, 40, 100, 200⟩ = 20 := by decide
example : anchorY true 300 ⟨20, 40, 100, 200⟩ = 270 := by decide
example : anchorX .left false 1 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .left false 2 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .left true 1 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .left true 2 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .right false 1 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .right false 2 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .right true 1 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .right true 2 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .outside false 1 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .outside false 2 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .outside true 1 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .outside true 2 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .inside false 1 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .inside false 2 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .inside true 1 ⟨20, 40, 100, 200⟩ = (120, .finish) := by decide
example : anchorX .inside true 2 ⟨20, 40, 100, 200⟩ = (20, .start) := by decide
example : anchorX .center false 1 ⟨20, 40, 100, 200⟩ = (70, .center) := by decide
example : anchorX .center false 2 ⟨20, 40, 100, 200⟩ = (70, .center) := by decide
example : anchorX .center true 1 ⟨20, 40, 100, 200⟩ = (70, .center) := by decide
example : anchorX .center true 2 ⟨20, 40, 100, 200⟩ = (70, .center) := by decide
example : anchorY false 300 ⟨0, 0, 7, 300⟩ = 0 := by decide
example : anchorY true 300 ⟨0, 0, 7, 300⟩ = 300 := by decide
example : anchorX .left false 1 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .left false 2 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .left true 1 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .left true 2 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .right false 1 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .right false 2 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .right true 1 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .right true 2 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .outside false 1 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .outside false 2 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .outside true 1 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .outside true 2 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .inside false 1 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .inside false 2 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .inside true 1 ⟨0, 0, 7, 300⟩ = (7, .finish) := by decide
example : anchorX .inside true 2 ⟨0, 0, 7, 300⟩ = (0, .start) := by decide
example : anchorX .center false 1 ⟨0, 0, 7, 300⟩ = (3, .center) := by decide
example : anchorX .center false 2 ⟨0, 0, 7, 300⟩ = (3, .center) := by decide
example : anchorX .center true 1 ⟨0, 0, 7, 300⟩ = (3, .center) := by decide
example : anchorX .center true 2 ⟨0, 0, 7, 300⟩ = (3, .center) := by decide
example : anchorY false 300 ⟨5, 1, 9, 0⟩ = 0 := by decide
example : anchorY true 300 ⟨5, 1, 9, 0⟩ = 150 := by decide
example : anchorX .left false 1 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .left false 2 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .left true 1 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .left true 2 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .right false 1 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .right false 2 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .right true 1 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .right true 2 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .outside false 1 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .outside false 2 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .outside true 1 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .outside true 2 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .inside false 1 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .inside false 2 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .inside true 1 ⟨5, 1, 9, 0⟩ = (14, .finish) := by decide
example : anchorX .inside true 2 ⟨5, 1, 9, 0⟩ = (5, .start) := by decide
example : anchorX .center false 1 ⟨5, 1, 9, 0⟩ = (9, .center) := by decide
example : anchorX .center false 2 ⟨5, 1, 9, 0⟩ = (9, .center) := by decide
example : anchorX .center true 1 ⟨5, 1, 9, 0⟩ = (9, .center) := by decide
example : anchorX .center true 2 ⟨5, 1, 9, 0⟩ = (9, .center) := by decide
example : anchorY false 300 ⟨-4, -3, 11, 5⟩ = -2 := by decide
example : anchorY true 300 ⟨-4, -3, 11, 5⟩ = 151 := by decide
example : anchorX .left false 1 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .left false 2 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .left true 1 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .left true 2 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .right false 1 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .right false 2 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .right true 1 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .right true 2 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .outside false 1 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .outside false 2 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .outside true 1 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .outside true 2 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .inside false 1 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .inside false 2 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .inside true 1 ⟨-4, -3, 11, 5⟩ = (7, .finish) := by decide
example : anchorX .inside true 2 ⟨-4, -3, 11, 5⟩ = (-4, .start) := by decide
example : anchorX .center false 1 ⟨-4, -3, 11, 5⟩ = (1, .center) := by decide
example : anchorX .center false 2 ⟨-4, -3, 11, 5⟩ = (1, .center) := by decide
example : anchorX .center true 1 ⟨-4, -3, 11, 5⟩ = (1, .center) := by decide
example : anchorX .center true 2 ⟨-4, -3, 11, 5⟩ = (1, .center) := by decide
example : atHead 300 0 = false := by decide
example : atHead 300 1 = false := by decide
example : atHead 300 150 = false := by decide
example : atHead 300 151 = true := by decide
example : atHead 300 299 = true := by decide
example : baselines false 100 16 1 = [100] := by decide
example : fits false 100 16 1 300 9 8 = true := by decide
example : fits false 100 16 1 300 9 0 = true := by decide
example : fits false 100 16 1 300 10 9 = true := by decide
example : baselines false 100 16 3 = [100, 84, 68] := by decide
example : fits false 100 16 3 300 9 8 = true := by decide
example : fits false 100 16 3 300 9 0 = true := by decide
example : fits false 100 16 3 300 10 9 = true := by decide
example : baselines false 5 0 4 = [5, 5, 5, 5] := by decide
example : fits false 5 0 4 300 9 8 = true := by decide
example : fits false 5 0 4 300 9 0 = false := by decide
example : fits false 5 0 4 300 10 9 = true := by decide
example : baselines false 250 7 6 = [250, 243, 236, 229, 222, 215] := by decide
example : fits false 250 7 6 300 9 8 = true := by decide
example : fits false 250 7 6 300 9 0 = true := by decide
example : fits false 250 7 6 300 10 9 = true := by decide
example : baselines true 100 16 1 = [100] := by decide
example : fits true 100 16 1 300 9 8 = true := by decide
example : fits true 100 16 1 300 9 0 = true := by decide
example : fits true 100 16 1 300 10 9 = true := by decide
example : baselines true 100 16 3 = [132, 116, 100] := by decide
example : fits true 100 16 3 300 9 8 = true := by decide
example : fits true 100 16 3 300 9 0 = true := by decide
example : fits true 100 16 3 300 10 9 = true := by decide
example : baselines true 5 0 4 = [5, 5, 5, 5] := by decide
example : fits true 5 0 4 300 9 8 = true := by decide
example : fits true 5 0 4 300 9 0 = false := by decide
example : fits true 5 0 4 300 10 9 = true := by decide
example : baselines true 250 7 6 = [285, 278, 271, 264, 257, 250] := by decide
example : fits true 250 7 6 300 9 8 = true := by decide
example : fits true 250 7 6 300 9 0 = true := by decide
example : fits true 250 7 6 300 10 9 = true := by decide
example : fits false 0 8 1 300 9 8 = false := by decide
example : fits true 0 8 1 300 9 8 = false := by decide
example : fits false 1 8 1 300 9 8 = true := by decide
example : fits true 1 8 1 300 9 8 = true := by decide
example : fits false 2 8 1 300 9 8 = true := by decide
example : fits true 2 8 1 300 9 8 = true := by decide
example : fits false 8 8 2 300 9 8 = false := by decide
example : fits true 8 8 2 300 9 8 = true := by decide
example : fits false 292 8 1 300 9 8 = true := by decide
example : fits true 292 8 1 300 9 8 = true := by decide
example : fits false 293 8 1 300 9 8 = false := by decide
example : fits true 293 8 1 300 9 8 = false := by decide
example : fits false 284 8 2 300 9 8 = true := by decide
example : fits true 284 8 2 300 9 8 = true := by decide
example : aboveOf 1 = 1 := by decide
example : aboveOf 3 = 3 := by decide
example : aboveOf 9 = 8 := by decide
example : aboveOf 10 = 9 := by decide
example : aboveOf 100 = 88 := by decide
example : aboveOf 589824 = 519045 := by decide
example : aboveOf 655360 = 576717 := by decide

example (head : Bool) (ay : Int) (pitch n ph size above : Nat) (hn : 0 < n) :
    fits head ay pitch n ph size above = true ↔
      ∀ i, i < n → line head ay pitch n i + above ≤ ph ∧ line head ay pitch n i - ((size : Int) - above) ≥ 0 :=
  root_adr0352_i5_fits_every_line head ay pitch n ph size above hn
example (pw : Nat) (bindingRight : Bool) (r1 r2 : Rect) (hm : r1.x + r2.x + r1.w = pw) (hw : r1.w = r2.w) :
    (anchorX .outside bindingRight 1 r1).1 + (anchorX .outside bindingRight 2 r2).1 = pw :=
  (root_adr0352_i5_anchor_mirror pw bindingRight r1 r2 hm hw).1
