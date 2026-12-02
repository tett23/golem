import JobsRunsBeside
open JobsRunsBeside JobsRunsStart BesideProducer
set_option autoImplicit false

/-! Boundaries of the paragraphs `besideParagraphs` takes beside a wrapped
figure and of the units `numberOther` gives no flows.  The units are given
by hand: their kinds and the keys of the table.  The expected values are
written by hand from `besideParagraphs` (a key of `beside` is taken, a unit
`besideControlFlow` gives flows is passed over, anything else ends the
list) and from `ownedControls` (the controls between a figure of `jobs`
and its last paragraph, in free placement). -/

/-- Units: 0 a wrapped figure, 1 a paragraph beside it, 2 a control, 3 a
    paragraph beside it, 4 a control, 5 another unit, 6 a paragraph that is
    not a key of the table. -/
def kindA (k : Nat) : Option Kind :=
  match k with
  | 0 => some .figure
  | 1 => some .paragraph
  | 2 => some .control
  | 3 => some .paragraph
  | 4 => some .control
  | 5 => some .other
  | 6 => some .paragraph
  | _ => none

def countA : Nat := 7
def keyA (k : Nat) : Bool := k == 1 || k == 3
def wrA (k : Nat) : Bool := k == 0

/-- A copy with the kinds and the count of the units; `besidesOf` reads
    nothing else of it. -/
def modelA : JobsRunsFlow.FlowModel Unit :=
  { current := kindA, count := countA, size := fun _ => 0, shape := fun _ => none, skip := fun _ => false,
    slots := [], next := 0, keyOf := fun _ => none, emit := fun _ _ _ _ => [] }

def tableA (k : Nat) : Option Unit := if keyA k then some () else none

def besidesA (i : Nat) : List Nat := besidesOf modelA tableA i

/-- `Quiet` with its figures and paragraphs bounded by the units. -/
def quietA (free : Bool) (u : Nat) : Bool :=
  keyA u || (free && (List.range countA).any fun i =>
    wrA i && (besidesA i).any fun x => i < u && u < x && controlAt kindA u)

/-- The units between `i` and `x` are all `Quiet`. -/
def gapQuiet (free : Bool) (i x : Nat) : Bool :=
  ((List.range countA).filter fun u => i < u && u < x).all (quietA free)

#eval show IO Unit from do
  -- besideParagraphs takes 1 and 3, passes over the controls 2 and 4, and
  -- ends at the other unit 5
  unless besidesA 0 == [1, 3] do
    throw (IO.userError s!"besides: {besidesA 0}")
  -- no paragraph: from the unit after 4 the other unit 5 ends the list, and
  -- after the last unit 6 there is none
  unless besidesA 4 == [] && besidesA 6 == [] do
    throw (IO.userError "besides of none")
  -- numberOther gives no flows to the paragraphs 1 and 3 and, in free
  -- placement, to the control 2 before the last paragraph; the control 4
  -- after it has its flow
  unless (List.range countA).map (quietA true) == [false, true, true, true, false, false, false] do
    throw (IO.userError s!"quiet: {(List.range countA).map (quietA true)}")
  unless (List.range countA).map (quietA false) == [false, true, false, true, false, false, false] do
    throw (IO.userError s!"quiet, not free: {(List.range countA).map (quietA false)}")
  -- hgap: up to a paragraph beside the figure, every unit between is Quiet
  unless (besidesA 0).all (gapQuiet true 0) do
    throw (IO.userError "gap to a paragraph beside")
  -- not so up to the paragraph 6, which is not beside the figure (SideOf
  -- does not hold): the control 4 and the unit 5 have flows
  unless gapQuiet true 0 6 == false && gapQuiet false 0 3 == false do
    throw (IO.userError "gap past the paragraphs beside")

#print axioms root_adr0352_i5_beside_side
#print axioms root_adr0352_i5_jobs_values_inputs
#print axioms root_adr0352_i5_beside_values_inputs
