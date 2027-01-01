import IntervalReuseModel
open IntervalReuse
def st0 : St := ⟨3, [0], [], [], [], [], [], none, none, [⟨2, false, 7, [40]⟩], [], [], [], [], []⟩
def g0 : Placer := fun _ _ v d => ⟨true, { v.st with page := 1, done := [⟨0, false, 1, (v.left.map (·.ids)).join⟩] }, [], [], [], [], 0, some 0, [(0, d)], [(0, 5)], true⟩
def env0 : Env := ⟨true, 2, 64, true, 1, []⟩
def iv (b : Int) : Interval := ⟨[⟨1, some 0, [b, b + 1]⟩], true⟩
def old0 : Option GridInterval := (solveWith g0 env0 8 st0 (iv 10)).map fun r => ⟨iv 10, st0, r⟩
#eval old0.map (·.solved.ds)
#eval (old0.bind (solvedBefore env0 (movePages 2 st0) (iv 11))).map (·.ds)
#eval (solveWith g0 env0 8 (movePages 2 st0) (iv 11)).map (·.ds)
#eval (old0.bind (solvedBefore env0 (movePages 1 st0) (iv 11))).map (·.ds)
