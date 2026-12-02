import JobsRunsSide
open JobsRunsSide JobsRunsOwners JobsRunsInputs PhysicalPagination JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of the keys golem-typeset gives the flows of a wrapped figure
in free placement (`sideP`, `rekey`).  The units are given by hand: their
flows, their items and the unit `sd i` that owns the `FContinued` of the
unit `i`.  The expected keys are written by hand from `besideFirsts` and
`itemOwners`: the `FContinued` takes the item of the paragraph beside the
figure that holds its first line, a flow with slot ids keeps its key, and a
bare flow takes the key of the owner before it when the owners before and
after it are of one item.  `caB` checks `CA` on every three flows. -/

def line (z : Nat) : Line := ⟨z, [], 0⟩
def lines (n c : Nat) : List Line := (ids n c).map line

/-- Is a flow between two flows of an item also of that item? -/
def caB (l : List (Option Nat × Flow)) : Bool :=
  let ks := l.map Prod.fst
  let n := ks.length
  (List.range n).all fun a => (List.range n).all fun b => (List.range n).all fun c =>
    !(a < b && b < c) ||
      match ks.get? a, ks.get? b, ks.get? c with
      | some (some x), some kb, some (some z) => x != z || kb == some x
      | _, _, _ => true

def keysOf' (l : List (Option Nat × Flow)) : List (Option Nat) := l.map Prod.fst

/-- A paragraph of no item (unit 0), a wrapped figure of the item 1 with two
    lines beside it, one of them continued (unit 1), the paragraph beside it
    of the item 2 (unit 2, no flows), and a space and a paragraph of the
    item 2 (unit 3).  The figure's `FContinued` is the paragraph's. -/
def emitA (i n c : Nat) : List Flow :=
  match i with
  | 0 => [.paragraph defaultKeep (lines n c)]
  | 1 => [.wrapped n 10 (lines (n + 1) 1), .continued defaultKeep (lines (n + 2) (c - 2))]
  | 2 => []
  | _ => [.space 1, .paragraph defaultKeep (lines n c)]

def keyA (i : Nat) : Option Nat :=
  match i with
  | 0 => none
  | 1 => some 1
  | _ => some 2

def sdA (i : Nat) : Nat := if i = 1 then 2 else i
def countsA : List Nat := [1, 3, 0, 2]

def copyA : List (Option Nat × Flow) := emitFlows emitA keyA 0 0 countsA
def sideA : List (Option Nat × Flow) := (sideP emitA keyA sdA 0 0 countsA).map Prod.snd

/-- `hgap` broken: unit 2, of the item 5, gives a paragraph between the
    figure and the unit 3 that owns the `FContinued`. -/
def emitG (i n c : Nat) : List Flow := if i = 2 then [.paragraph defaultKeep (lines n c)] else emitA i n c
def keyG (i : Nat) : Option Nat := if i = 2 then some 5 else keyA i
def sdG (i : Nat) : Nat := if i = 1 then 3 else i
def sideG : List (Option Nat × Flow) := (sideP emitG keyG sdG 0 0 [1, 3, 1, 2]).map Prod.snd

/-- `hlast` broken: the figure gives a paragraph after its `FContinued`. -/
def emitL (i n c : Nat) : List Flow :=
  if i = 1 then emitA i n c ++ [.paragraph defaultKeep (lines (n + 3) 1)] else emitA i n c
def sideL : List (Option Nat × Flow) := (sideP emitL keyA sdA 0 0 [1, 4, 0, 2]).map Prod.snd

/-- Two wrapped figures of the item 1 (units 0 and 1), the second not a
    figure of the loop; its `FContinued` is the paragraph's of the item 2
    (unit 2, no flows); then a paragraph of the item 3 (unit 3). -/
def emitN (i n c : Nat) : List Flow :=
  match i with
  | 0 => [.wrapped n 10 (lines (n + 1) (c - 1))]
  | 1 => [.wrapped n 10 (lines (n + 1) 1), .continued defaultKeep (lines (n + 2) (c - 2))]
  | 2 => []
  | _ => [.paragraph defaultKeep (lines n c)]

def keyN (i : Nat) : Option Nat :=
  match i with
  | 0 => some 1
  | 1 => some 1
  | 2 => some 2
  | _ => some 3

def copyN : List (Option Nat × Flow) := emitFlows emitN keyN 0 0 [2, 3, 0, 1]
def sideN : List (Option Nat × Flow) := (sideP emitN keyN sdA 0 0 [2, 3, 0, 1]).map Prod.snd

def firstN (j : Nat) : Nat := if j = 0 then 0 else 2

#eval show IO Unit from do
  -- the copy keys the `FContinued` by the figure; golem-typeset by the paragraph beside it
  unless keysOf' copyA == [none, some 1, some 1, some 2, some 2] do
    throw (IO.userError s!"copy keys: {repr (keysOf' copyA)}")
  unless keysOf' sideA == [none, some 1, some 2, some 2, some 2] do
    throw (IO.userError s!"side keys: {repr (keysOf' sideA)}")
  -- itemOwners: the space after the `FContinued` inherits the item 2 under its owner, none under the copy's
  unless keysOf' (rekey sideA) == [none, some 1, some 2, some 2, some 2] do
    throw (IO.userError s!"rekey side: {repr (keysOf' (rekey sideA))}")
  unless keysOf' (rekey copyA) == [none, some 1, some 1, none, some 2] do
    throw (IO.userError s!"rekey copy: {repr (keysOf' (rekey copyA))}")
  -- the flows and their lines are the copy's
  unless textOf sideA == textOf copyA && textOf sideA == [0, 1, 2, 3, 4, 5] do
    throw (IO.userError s!"side lines: {repr (textOf sideA)}")
  -- the items keep together, and stop doing so without `hgap` or `hlast`
  unless caB sideA && caB (rekey sideA) && caB copyA do throw (IO.userError "CA of the side keys")
  unless keysOf' sideG == [none, some 1, some 2, some 5, some 2, some 2] && !caB sideG do
    throw (IO.userError s!"hgap: {repr (keysOf' sideG)}")
  unless keysOf' sideL == [none, some 1, some 2, some 1, some 2, some 2] && !caB sideL do
    throw (IO.userError s!"hlast: {repr (keysOf' sideL)}")
  -- the decisions: the first flow at the figure keeps its key
  unless (atJob 1 (rekey sideA)).head?.map Prod.fst == some (some 1) &&
      (atJob 1 (rekey copyA)).head?.map Prod.fst == some (some 1) do
    throw (IO.userError "the key at the figure")
  -- after the figure 0 finished the item 1: the copy drops the second figure's
  -- `FContinued` with the item, golem-typeset's keys keep it
  unless textOf (remainingOn copyN firstN (some 0) (some 1)) == [5] do
    throw (IO.userError s!"copy remaining: {repr (textOf (remainingOn copyN firstN (some 0) (some 1)))}")
  unless textOf (remainingOn sideN firstN (some 0) (some 1)) == [4, 5] &&
      textOf (remainingOn (rekey sideN) firstN (some 0) (some 1)) == [4, 5] do
    throw (IO.userError s!"side remaining: {repr (textOf (remainingOn sideN firstN (some 0) (some 1)))}")

example : SameW copyA sideA := sameW_sideP emitA keyA sdA countsA 0 0

#print axioms root_adr0352_i5_side_ca_remaining
#print axioms root_adr0352_i5_side_ca_rest
#print axioms root_adr0352_i5_side_ca_before
#print axioms root_adr0352_i5_side_keyAt
#print axioms root_adr0352_i5_side_nextIn
#print axioms root_adr0352_i5_side_jobsFrom
#print axioms root_adr0352_i5_side_sameW
#print axioms root_adr0352_i5_side_ca
#print axioms root_adr0352_i5_side_remaining
#print axioms root_adr0352_i5_side_rest
#print axioms root_adr0352_i5_side_before
#print axioms root_adr0352_i5_side_last
#print axioms root_adr0352_i5_side_values_inputs
