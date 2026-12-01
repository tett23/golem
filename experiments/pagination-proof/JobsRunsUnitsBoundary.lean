import JobsRunsUnits
open JobsRunsUnits BesideProducer BesideClassifiedPrefix
set_option autoImplicit false

/-! Boundaries of the copy of the units.  `owners` lists the units the
numbering counts with an owner (`FlowModel.Wr`) and the kind the copy gives
each; `keys` lists the keys `composeBeside` gives a wrapped figure, the
first table.  The expected values are written from `numberUnit`,
`numberFigure` and `composeBeside` by hand: only a wrapped figure with no
key of its own in the table and not skipped owns ids, and `composeBeside`
takes the paragraphs right after the figure, passing over controls only in
free placement. -/

def kindName : Option Kind → String
  | some .paragraph => "paragraph"
  | some .control => "control"
  | some .figure => "figure"
  | some .other => "other"
  | none => "none"

/-- The units the numbering counts with an owner, with their kinds. -/
def owners (body : Nat → Option Nat) (skip : Nat → Bool) (units : List UnitClass) : List (Nat × String) :=
  ((classifiedParts body skip 0 (units.map UnitClass.slot)).enum.filter fun (j, p) => p == (1, some j)).map
    fun (j, _) => (j, kindName ((units.get? j).map UnitClass.kind))

def noBody : Nat → Option Nat := fun _ => none
def noSkip : Nat → Bool := fun _ => false

def ownerCases : List (String × List (Nat × String) × List (Nat × String)) :=
  [("no unit", owners noBody noSkip [], []),
   ("one wrapped figure", owners noBody noSkip [.wrapped], [(0, "figure")]),
   ("a figure not wrapped", owners noBody noSkip [.figure 3], []),
   ("a table and a paragraph", owners noBody noSkip [.table 1, .para 2], []),
   ("wrapped after a table", owners noBody noSkip [.table 4, .para 1, .wrapped, .para 1], [(2, "figure")]),
   ("wrapped with a key in the table", owners (fun k => if k == 0 then some 1 else none) noSkip [.wrapped], []),
   ("wrapped and skipped", owners noBody (fun k => k == 1) [.para 1, .wrapped, .wrapped], [(2, "figure")])]

/-- The keys `composeBeside` gives the figure `i` of `units`. -/
def keys (free : Bool) (units : List UnitClass) (i : Nat) : List Nat :=
  gather free (fun (_ : Unit) => false) (fun _ _ => true) (fun _ s => s) (fun _ s => s)
    (fun k => (units.get? k).map UnitClass.kind) [{ start := i + 1, fuel := units.length, state := () }]

def mixed : List UnitClass := [.wrapped, .para 1, .control 0, .para 2, .figure 1, .para 1]

def keyCases : List (String × List Nat × List Nat) :=
  [("nothing after the figure", keys true [.wrapped] 0, []),
   ("one paragraph", keys true [.wrapped, .para 1] 0, [1]),
   ("free: over the control to the figure", keys true mixed 0, [1, 3]),
   ("grid: stops at the control", keys false mixed 0, [1]),
   ("a table stops it", keys true [.wrapped, .table 2, .para 1] 0, []),
   ("a figure stops it", keys true [.wrapped, .wrapped, .para 1] 0, [])]

#eval show IO Unit from do
  let bad := ownerCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the owners differ from numberUnit and numberFigure: {repr bad}")

#eval show IO Unit from do
  let bad := keyCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the keys differ from composeBeside: {repr bad}")
  -- every key is a paragraph, as `root_adr0352_i5_first_typed` gives
  for free in [true, false] do
    for k in keys free mixed 0 do
      unless kindName ((mixed.get? k).map UnitClass.kind) == "paragraph" do
        throw (IO.userError s!"the key {k} is not a paragraph")
