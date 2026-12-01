import FitFigure
import UnitsFrame
namespace TurnedFigure
open FitFigure UnitsFrame
set_option autoImplicit false

/-! A figure turned onto a page of its own (`placeFigure` with `rotate`,
    Flow.hs): `fitFigure` against the frame of the turned type area
    (`figurePageFrame`), with the measure the frame's length along and the
    grid lines the frame's lines. -/

/-- The size of a turned figure: its width within the frame's length along,
    fitted to the room the frame's lines leave across. -/
def turned (num den along0 frameAlong frameAcross fs p : Nat) (caption : Option Nat) : Nat × Nat × Bool :=
  fit num den (min along0 frameAlong) (acrossMax (frameLines frameAcross fs p) p fs caption)

/-- A turned figure is never wider than the turned page's length along. -/
theorem root_adr0352_i5_turned_along (num den along0 frameAlong frameAcross fs p : Nat) (caption : Option Nat)
    (hd : 0 < den) :
    (turned num den along0 frameAlong frameAcross fs p caption).1 ≤ frameAlong := by
  unfold turned
  generalize acrossMax (frameLines frameAcross fs p) p fs caption = room
  by_cases h : min along0 frameAlong * num / den ≤ room
  · rw [root_adr0352_i5_fit_keeps num den _ room h]; exact Nat.min_le_right _ _
  · have := root_adr0352_i5_fit_narrower num den (min along0 frameAlong) room hd (by omega)
    have := Nat.min_le_right along0 frameAlong
    omega

private theorem room_none (l p fs : Nat) (hl : 1 ≤ l) : acrossMax l p fs none = (l - 1) * p + fs := by
  show (((l : Int) - 1) * p + fs).toNat = _
  have : ((l : Int) - 1) * p + fs = (((l - 1) * p + fs : Nat) : Int) := by
    rw [Int.ofNat_add, Int.ofNat_mul, Int.ofNat_sub hl]; rfl
  rw [this, Int.toNat_ofNat]

private theorem room_some (l p fs s : Nat) (hs : s ≤ l) : acrossMax l p fs (some s) = (l - s) * p := by
  show (((l : Int) - s) * p).toNat = _
  have : ((l : Int) - s) * p = (((l - s) * p : Nat) : Int) := by
    rw [Int.ofNat_mul, Int.ofNat_sub hs]
  rw [this, Int.toNat_ofNat]

/-- Without a caption, the turned image fits across the turned type area. -/
theorem root_adr0352_i5_turned_fits (num den along0 frameAlong frameAcross fs p : Nat)
    (hp : 0 < p) (ha : fs ≤ frameAcross) :
    (turned num den along0 frameAlong frameAcross fs p none).2.1 ≤ frameAcross := by
  have hf := (root_adr0352_i5_frame_fits frameAcross fs p hp ha).1
  have h1 := root_adr0352_i5_frame_one frameAcross fs p
  unfold turned
  generalize frameLines frameAcross fs p = l at *
  rw [room_none l p fs h1]
  have hr := root_adr0352_i5_fit_room num den (min along0 frameAlong) ((l - 1) * p + fs)
  omega

/-- With a caption of `s` grid lines, fewer than the frame's (else G07038),
    the turned image and its caption fit across the turned type area. -/
theorem root_adr0352_i5_turned_caption_fits (num den along0 frameAlong frameAcross fs p s : Nat)
    (hp : 0 < p) (ha : fs ≤ frameAcross) (hs : 1 ≤ s) (hsl : s < frameLines frameAcross fs p) :
    (turned num den along0 frameAlong frameAcross fs p (some s)).2.1 + (s - 1) * p + fs ≤ frameAcross := by
  have hf := (root_adr0352_i5_frame_fits frameAcross fs p hp ha).1
  unfold turned
  generalize frameLines frameAcross fs p = l at *
  rw [room_some l p fs s (by omega)]
  have hr := root_adr0352_i5_fit_room num den (min along0 frameAlong) ((l - s) * p)
  have hsum : (l - s) * p + (s - 1) * p = (l - 1) * p := by
    rw [← Nat.add_mul]; congr 1; omega
  generalize (fit num den (min along0 frameAlong) ((l - s) * p)).2.1 = a at *
  omega

end TurnedFigure
