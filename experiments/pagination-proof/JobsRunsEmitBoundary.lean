import JobsRunsEmit
open JobsRunsEmit PhysicalPagination JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of the copies of `numberFigure`'s flows and of `itemOwners`.
`wrapped` lists the flows of a wrapped figure, each as its constructor and
its ids; `keys` lists the key of each unit.  The expected values are written
from `numberFigure` and `itemOwners` by hand: the lines beside the figure are
the first `narrowCount` of its lines, and the rest, if any, an `FContinued`;
a unit with ids has its own item, and one with none has the item of the
units with ids before and after it when theirs is the same. -/

def flowShape : Flow → String × List Nat
  | .wrapped i _ ls => ("wrapped", i :: lineIds ls)
  | .continued _ ls => ("continued", lineIds ls)
  | _ => ("other", [])

def line (z : Nat) : Line := ⟨z, [], 0⟩

/-- `Placed`, as a test: the flow places as many ids as it takes. -/
def placedB (f : Flow) : Bool := (flowIds f).length == (flowText f).length + (flowFigs f).length

/-- The flows of a wrapped figure at the first id `n` with `c` ids. -/
def wrapped (narrow n c : Nat) : List (String × List Nat) :=
  (wrappedFlows ⟨0, narrow, defaultKeep⟩ line n c).map flowShape

def wrappedCases : List (String × List (String × List Nat) × List (String × List Nat)) :=
  [("no ids", wrapped 1 5 0, []),
   ("the figure alone", wrapped 1 5 1, [("wrapped", [5])]),
   ("all lines beside", wrapped 3 5 3, [("wrapped", [5, 6, 7])]),
   ("exactly narrowCount lines", wrapped 2 5 3, [("wrapped", [5, 6, 7])]),
   ("one line continues", wrapped 1 5 3, [("wrapped", [5, 6]), ("continued", [7])]),
   ("no line beside", wrapped 0 5 3, [("wrapped", [5]), ("continued", [6, 7])])]

/-- The keys of the units whose owners are `raw`. -/
def keys (raw : List (Option (Option Nat))) : List (Option Nat) :=
  (List.range raw.length).map (itemKey raw)

def itemCases : List (String × List (Option Nat) × List (Option Nat)) :=
  [("no unit", keys [], []),
   ("a control between two units of one item", keys [some (some 1), none, some (some 1)], [some 1, some 1, some 1]),
   ("two controls between them", keys [some (some 1), none, none, some (some 1)], [some 1, some 1, some 1, some 1]),
   ("a control between two items", keys [some (some 1), none, some (some 2)], [some 1, none, some 2]),
   ("a control after an item", keys [some (some 1), none, some none], [some 1, none, none]),
   ("a control first", keys [none, some (some 1)], [none, some 1]),
   ("a control last", keys [some (some 1), none], [some 1, none]),
   ("a control between units in no item", keys [some none, none, some none], [none, none, none])]

#eval show IO Unit from do
  let bad := wrappedCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the flows differ from numberFigure: {repr bad}")
  -- each case holds the ids of the figure, as `wrappedFlows_text` gives
  for (narrow, c) in [(0, 0), (0, 3), (1, 1), (1, 3), (2, 3), (3, 3), (4, 3)] do
    unless sourceText (wrappedFlows ⟨0, narrow, defaultKeep⟩ line 5 c) == ids 5 c do
      throw (IO.userError s!"the flows of {narrow} and {c} do not hold the ids")

#eval show IO Unit from do
  let bad := itemCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the keys differ from itemOwners: {repr bad}")

#eval show IO Unit from do
  -- the model with a wrapped figure that meets `FlowModel.Ok`: the figure
  -- with no paragraph beside it (`count` is 0), then a paragraph of two lines
  let got := (sample.flow (fun _ => none)).map (flowShape ·.2)
  let want := [("wrapped", [0]), ("other", [])]
  unless textOf (sample.flow (fun _ => none)) == ids 0 3 do
    throw (IO.userError s!"the flow of the sample does not hold its ids: {repr got}")
  unless got.head? == want.head? do
    throw (IO.userError s!"the flow of the sample does not start with its figure: {repr got}")

#eval show IO Unit from do
  -- the ids units take (`flowIds`): a figure not wrapped takes one id
  -- (`placed`, `nuNext = nextId + 1`), turned or not, and a heading one for
  -- each of its lines (`nuNext = nextId + length ls`); a wrapped figure its
  -- id and the lines beside it
  unless sourceIds [.figure 5 0] == ids 5 1 && sourceIds [.pageFigure 5] == ids 5 1 do
    throw (IO.userError "a figure not wrapped takes its id")
  unless sourceIds [.heading false 0 [line 5, line 6]] == ids 5 2 do
    throw (IO.userError "a heading of two lines takes both ids")
  unless sourceIds [.heading false 0 [line 5, line 6, line 7]] == ids 5 3 do
    throw (IO.userError "a heading of three lines takes the three ids")
  unless sourceIds [.heading false 0 [line 5]] == ids 5 1 do
    throw (IO.userError "a heading of one line takes its id")
  for (narrow, c) in [(0, 0), (0, 3), (1, 1), (1, 3), (2, 3), (3, 3)] do
    unless sourceIds (wrappedFlows ⟨0, narrow, defaultKeep⟩ line 5 c) == ids 5 c do
      throw (IO.userError s!"the flows of {narrow} and {c} do not take the ids")
  -- what `OtherOk` asks last (`Placed`): a flow places as many ids, in its
  -- text and its figures, as it takes.  A figure not wrapped, turned or
  -- not, places its id among the figures, and a box its flows' ids; a
  -- heading of two lines places only its first line's id, so it meets the
  -- ids `OtherOk` asks and not its last part
  for f in [.figure 5 0, .pageFigure 5, .heading false 0 [line 5], .paragraph defaultKeep [line 5, line 6],
      .boxed 4 0 0 [.figure 5 0, .paragraph defaultKeep [line 6]], .wrapped 5 0 [line 6]] do
    unless placedB f do
      throw (IO.userError s!"a flow does not place the ids it takes: {repr (flowShape f)}")
  if placedB (.heading false 0 [line 5, line 6]) then
    throw (IO.userError "a heading of two lines places both ids")
  if sourceText [.figure 5 0] == ids 5 1 then
    throw (IO.userError "a figure not wrapped holds its id in the text")
  -- contrast: a heading of no lines takes no id, but its flow gives one
  if sourceIds [.heading false 0 []] == ids 5 0 then
    throw (IO.userError "a heading of no lines should differ")
  -- contrast: the verse lines after the first of a stanza add to the
  -- stanza before, which `emitFlows` does not copy (stage 3)
  unless sourceIds [.stanza defaultKeep [[line 5], [line 6]]] == ids 5 2 do
    throw (IO.userError "a stanza takes the ids of its verse lines")

#print axioms JobsRunsFlow.sourceIds_placed
#print axioms JobsRunsFlow.FlowModel.root_adr0352_i5_flow_ids
#print axioms JobsRunsFlow.FlowModel.nextFirst_placed
#print axioms JobsRunsEmit.root_adr0352_i5_units_ok
