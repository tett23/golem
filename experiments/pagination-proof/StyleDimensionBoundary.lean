import StyleDimension
open StyleDimension
set_option autoImplicit false

/-! Dimensions: numbers with and without a fraction, the six units and others, spaces, signs. -/
example : parseDim "0pt".toList = some (.abs (0)) := by decide
example : parseDim "0in".toList = some (.abs (0)) := by decide
example : parseDim "0mm".toList = some (.abs (0)) := by decide
example : parseDim "0Q".toList = some (.abs (0)) := by decide
example : parseDim "0H".toList = some (.abs (0)) := by decide
example : parseDim "0zw".toList = some (.zw (0) 1) := by decide
example : parseDim "0cm".toList = none := by decide
example : parseDim "0%".toList = none := by decide
example : parseDim "0".toList = some (.abs (0)) := by decide
example : parseDim "00pt".toList = some (.abs (0)) := by decide
example : parseDim "00in".toList = some (.abs (0)) := by decide
example : parseDim "00mm".toList = some (.abs (0)) := by decide
example : parseDim "00Q".toList = some (.abs (0)) := by decide
example : parseDim "00H".toList = some (.abs (0)) := by decide
example : parseDim "00zw".toList = some (.zw (0) 1) := by decide
example : parseDim "00cm".toList = none := by decide
example : parseDim "00%".toList = none := by decide
example : parseDim "00".toList = none := by decide
example : parseDim "1pt".toList = some (.abs (65536)) := by decide
example : parseDim "1in".toList = some (.abs (4718592)) := by decide
example : parseDim "1mm".toList = some (.abs (185771)) := by decide
example : parseDim "1Q".toList = some (.abs (46443)) := by decide
example : parseDim "1H".toList = some (.abs (46443)) := by decide
example : parseDim "1zw".toList = some (.zw (1) 1) := by decide
example : parseDim "1cm".toList = none := by decide
example : parseDim "1%".toList = none := by decide
example : parseDim "1".toList = none := by decide
example : parseDim "007pt".toList = some (.abs (458752)) := by decide
example : parseDim "007in".toList = some (.abs (33030144)) := by decide
example : parseDim "007mm".toList = some (.abs (1300399)) := by decide
example : parseDim "007Q".toList = some (.abs (325100)) := by decide
example : parseDim "007H".toList = some (.abs (325100)) := by decide
example : parseDim "007zw".toList = some (.zw (7) 1) := by decide
example : parseDim "007cm".toList = none := by decide
example : parseDim "007%".toList = none := by decide
example : parseDim "007".toList = none := by decide
example : parseDim "13pt".toList = some (.abs (851968)) := by decide
example : parseDim "13in".toList = some (.abs (61341696)) := by decide
example : parseDim "13mm".toList = some (.abs (2415027)) := by decide
example : parseDim "13Q".toList = some (.abs (603757)) := by decide
example : parseDim "13H".toList = some (.abs (603757)) := by decide
example : parseDim "13zw".toList = some (.zw (13) 1) := by decide
example : parseDim "13cm".toList = none := by decide
example : parseDim "13%".toList = none := by decide
example : parseDim "13".toList = none := by decide
example : parseDim "10.5pt".toList = some (.abs (688128)) := by decide
example : parseDim "10.5in".toList = some (.abs (49545216)) := by decide
example : parseDim "10.5mm".toList = some (.abs (1950599)) := by decide
example : parseDim "10.5Q".toList = some (.abs (487650)) := by decide
example : parseDim "10.5H".toList = some (.abs (487650)) := by decide
example : parseDim "10.5zw".toList = some (.zw (105) 10) := by decide
example : parseDim "10.5cm".toList = none := by decide
example : parseDim "10.5%".toList = none := by decide
example : parseDim "10.5".toList = none := by decide
example : parseDim "10.50pt".toList = some (.abs (688128)) := by decide
example : parseDim "10.50in".toList = some (.abs (49545216)) := by decide
example : parseDim "10.50mm".toList = some (.abs (1950599)) := by decide
example : parseDim "10.50Q".toList = some (.abs (487650)) := by decide
example : parseDim "10.50H".toList = some (.abs (487650)) := by decide
example : parseDim "10.50zw".toList = some (.zw (1050) 100) := by decide
example : parseDim "10.50cm".toList = none := by decide
example : parseDim "10.50%".toList = none := by decide
example : parseDim "10.50".toList = none := by decide
example : parseDim "0.125pt".toList = some (.abs (8192)) := by decide
example : parseDim "0.125in".toList = some (.abs (589824)) := by decide
example : parseDim "0.125mm".toList = some (.abs (23221)) := by decide
example : parseDim "0.125Q".toList = some (.abs (5805)) := by decide
example : parseDim "0.125H".toList = some (.abs (5805)) := by decide
example : parseDim "0.125zw".toList = some (.zw (125) 1000) := by decide
example : parseDim "0.125cm".toList = none := by decide
example : parseDim "0.125%".toList = none := by decide
example : parseDim "0.125".toList = none := by decide
example : parseDim "2.0pt".toList = some (.abs (131072)) := by decide
example : parseDim "2.0in".toList = some (.abs (9437184)) := by decide
example : parseDim "2.0mm".toList = some (.abs (371543)) := by decide
example : parseDim "2.0Q".toList = some (.abs (92886)) := by decide
example : parseDim "2.0H".toList = some (.abs (92886)) := by decide
example : parseDim "2.0zw".toList = some (.zw (20) 10) := by decide
example : parseDim "2.0cm".toList = none := by decide
example : parseDim "2.0%".toList = none := by decide
example : parseDim "2.0".toList = none := by decide
example : parseDim ".5pt".toList = none := by decide
example : parseDim ".5in".toList = none := by decide
example : parseDim ".5mm".toList = none := by decide
example : parseDim ".5Q".toList = none := by decide
example : parseDim ".5H".toList = none := by decide
example : parseDim ".5zw".toList = none := by decide
example : parseDim ".5cm".toList = none := by decide
example : parseDim ".5%".toList = none := by decide
example : parseDim ".5".toList = none := by decide
example : parseDim "5.pt".toList = none := by decide
example : parseDim "5.in".toList = none := by decide
example : parseDim "5.mm".toList = none := by decide
example : parseDim "5.Q".toList = none := by decide
example : parseDim "5.H".toList = none := by decide
example : parseDim "5.zw".toList = none := by decide
example : parseDim "5.cm".toList = none := by decide
example : parseDim "5.%".toList = none := by decide
example : parseDim "5.".toList = none := by decide
example : parseDim "1.2.3pt".toList = none := by decide
example : parseDim "1.2.3in".toList = none := by decide
example : parseDim "1.2.3mm".toList = none := by decide
example : parseDim "1.2.3Q".toList = none := by decide
example : parseDim "1.2.3H".toList = none := by decide
example : parseDim "1.2.3zw".toList = none := by decide
example : parseDim "1.2.3cm".toList = none := by decide
example : parseDim "1.2.3%".toList = none := by decide
example : parseDim "1.2.3".toList = none := by decide
example : parseDim "pt".toList = none := by decide
example : parseDim "in".toList = none := by decide
example : parseDim "mm".toList = none := by decide
example : parseDim "Q".toList = none := by decide
example : parseDim "H".toList = none := by decide
example : parseDim "zw".toList = none := by decide
example : parseDim "cm".toList = none := by decide
example : parseDim "%".toList = none := by decide
example : parseDim "".toList = none := by decide
example : parseDim " 13Q ".toList = some (.abs (603757)) := by decide
example : parseDim "\u300013Q".toList = some (.abs (603757)) := by decide
example : parseDim "13Q\u3000".toList = some (.abs (603757)) := by decide
example : parseDim "\u000920mm\u000a".toList = some (.abs (3715427)) := by decide
example : parseDim "1 3Q".toList = none := by decide
example : parseDim "-0".toList = some (.abs (0)) := by decide
example : parseDim "-5mm".toList = none := by decide
example : parseDim "+5mm".toList = none := by decide
example : parseDim "13q".toList = none := by decide
example : parseDim "13 Q".toList = none := by decide
example : parseSignedDim "-5mm".toList = some (.abs (-928857)) := by decide
example : parseSignedDim "-0".toList = some (.abs (0)) := by decide
example : parseSignedDim "-0.5zw".toList = some (.zw (-5) 10) := by decide
example : parseSignedDim "--5mm".toList = none := by decide
example : parseSignedDim "--0".toList = none := by decide
example : parseSignedDim " --0 ".toList = none := by decide
example : parseSignedDim "- 5mm".toList = none := by decide
example : parseSignedDim " -1.25pt ".toList = some (.abs (-81920)) := by decide
example : parseSignedDim "-".toList = none := by decide
example : parseSignedDim "-zw".toList = none := by decide
example : parseSignedDim "5mm".toList = some (.abs (928857)) := by decide
example : parseSignedDim "-\u300010Q".toList = none := by decide
example : parseSignedDim "-1-2mm".toList = none := by decide
example : (parseSignedDim "-0.5zw".toList).map (dimToSp 1) = some (0) := by decide
example : (parseSignedDim "-0.5zw".toList).map (dimToSp 3) = some (-2) := by decide
example : (parseSignedDim "-0.5zw".toList).map (dimToSp 5) = some (-2) := by decide
example : (parseSignedDim "0.5zw".toList).map (dimToSp 1) = some (0) := by decide
example : (parseSignedDim "0.5zw".toList).map (dimToSp 3) = some (2) := by decide
example : (parseSignedDim "0.5zw".toList).map (dimToSp 5) = some (2) := by decide
example : (parseSignedDim "-1.5zw".toList).map (dimToSp 1) = some (-2) := by decide
example : (parseSignedDim "-1.5zw".toList).map (dimToSp 3) = some (-4) := by decide
example : (parseSignedDim "-1.5zw".toList).map (dimToSp 5) = some (-8) := by decide
example : (parseSignedDim "1.5zw".toList).map (dimToSp 1) = some (2) := by decide
example : (parseSignedDim "1.5zw".toList).map (dimToSp 3) = some (4) := by decide
example : (parseSignedDim "1.5zw".toList).map (dimToSp 5) = some (8) := by decide
example : (parseSignedDim "-0.25zw".toList).map (dimToSp 1) = some (0) := by decide
example : (parseSignedDim "-0.25zw".toList).map (dimToSp 3) = some (-1) := by decide
example : (parseSignedDim "-0.25zw".toList).map (dimToSp 5) = some (-1) := by decide
example : (parseSignedDim "-2.5zw".toList).map (dimToSp 1) = some (-2) := by decide
example : (parseSignedDim "-2.5zw".toList).map (dimToSp 3) = some (-8) := by decide
example : (parseSignedDim "-2.5zw".toList).map (dimToSp 5) = some (-12) := by decide
example : (parseSignedDim "-1zw".toList).map (dimToSp 1) = some (-1) := by decide
example : (parseSignedDim "-1zw".toList).map (dimToSp 3) = some (-3) := by decide
example : (parseSignedDim "-1zw".toList).map (dimToSp 5) = some (-5) := by decide

example (fs : Nat) (k : DUnit) (i f : List Char) (hi0 : i ≠ []) (hf0 : f ≠ [])
    (hi : ∀ c ∈ i, isDigit c = true) (hf : ∀ c ∈ f, isDigit c = true) :
    (parseDim (i ++ '.' :: (f ++ ['0']) ++ unitText k)).map (dimToSp fs) =
      (parseDim (i ++ '.' :: f ++ unitText k)).map (dimToSp fs) :=
  root_adr0352_i5_dim_trailing_zero fs k i f hi0 hf0 hi hf
example (fs : Nat) (s : List Char) (hs : strip ('-' :: s) = '-' :: s) (hm : s.head? ≠ some '-')
    (hw : s.head?.any isSpace = false) :
    (parseSignedDim ('-' :: s)).map (dimToSp fs) = (parseDim s).map (fun x => -dimToSp fs x) :=
  root_adr0352_i5_dim_signed fs s hs hm hw
example (s rest : List Char) (hs : strip s = '-' :: '-' :: rest) : parseSignedDim s = none :=
  root_adr0352_i5_dim_double_minus s rest hs
example (fs : Nat) (s : List Char) (x : Dim) (h : parseDim s = some x) : 0 ≤ dimToSp fs x :=
  root_adr0352_i5_dim_nonneg fs s x h
