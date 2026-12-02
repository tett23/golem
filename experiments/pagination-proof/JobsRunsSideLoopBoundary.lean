import JobsRunsSideLoop
open JobsRunsSideLoop JobsRunsSide JobsRunsOwners JobsRunsInputs PhysicalPagination JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of the loop on the keys golem-typeset gives the flows in free
placement.  The units are given by hand: their flows, their items and the
unit `sd i` that owns the `FContinued` of the unit `i`.  The expected
values are written by hand from `remainingKeyed`, `itemOwners` and
`besideFirsts`: `afterWrapped` drops the figure's `FWrapped` and its
`FContinued`, `dropWhile` drops the flows of the finished item, and a bare
flow takes the key of the owner before it only when the owners before and
after it are of one item. -/

def line (z : Nat) : Line := ⟨z, [], 0⟩
def lines (n c : Nat) : List Line := (ids n c).map line

/-- The kind of a flow and its lines, to compare flows. -/
def kindOf : Flow → Nat
  | .space _ => 0
  | .paragraph _ _ => 1
  | .wrapped _ _ _ => 2
  | .continued _ _ => 3
  | _ => 9

def shape (fs : List Flow) : List (Nat × List Nat) := fs.map fun f => (kindOf f, flowText f)
def shapeK (l : List (Option Nat × Flow)) : List (Option Nat × Nat × List Nat) :=
  l.map fun e => (e.1, kindOf e.2, flowText e.2)

/-- Is every wrapped figure after `prior` among the figures left? -/
def leftB (wrapped : List Nat) (prior : Option Nat) (jobs : List Nat) : Bool :=
  wrapped.all fun x => (match prior with | some p => !(p < x) | none => false) || jobs.contains x

/-- Two wrapped figures of the item 1 (units 0 and 1); the `FContinued` of
    the second is the paragraph's beside it, of the item 2 (unit 2, no
    flows); then a paragraph of the item 3 (unit 3). -/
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

def sdN (i : Nat) : Nat := if i = 1 then 2 else i
def countsN : List Nat := [2, 3, 0, 1]
def copyN : List (Option Nat × Flow) := emitFlows emitN keyN 0 0 countsN
def sideN : List (Option Nat × Flow) := (sideP emitN keyN sdN 0 0 countsN).map Prod.snd
def firstN (j : Nat) : Nat := if j = 0 then 0 else 2

/-- A paragraph of no item (unit 0), a space and a paragraph of the item 1
    (unit 1), and a wrapped figure of the item 1 (unit 2). -/
def emitB (i n c : Nat) : List Flow :=
  match i with
  | 0 => [.paragraph defaultKeep (lines n c)]
  | 1 => [.space 1, .paragraph defaultKeep (lines n c)]
  | _ => [.wrapped n 10 (lines (n + 1) (c - 1))]

def keyB (i : Nat) : Option Nat := if i = 0 then none else some 1
def copyB : List (Option Nat × Flow) := emitFlows emitB keyB 0 0 [1, 1, 1]
def firstB (_ : Nat) : Nat := 2

#eval show IO Unit from do
  -- the defect of `G`: with the figure 1 not a figure of the loop, the copy and
  -- `sideFlow` leave different lines after the item 1; `GW` rules that state out
  unless textOf (remainingOn copyN firstN (some 0) (some 1)) == [5] &&
      textOf (remainingOn sideN firstN (some 0) (some 1)) == [4, 5] do
    throw (IO.userError "the lines left without GW")
  unless !leftB [0, 1] (some 0) [] && leftB [0, 1] none [0, 1] && leftB [0, 1] (some 0) [1] do
    throw (IO.userError "leftB")
  -- golem-typeset's loop: the figure 1 is left, so it is reached with the item 1
  -- open, and the item is finished after it; there the lines left agree
  unless shapeK (beforeOn sideN firstN (some 0) none 1) == shapeK (beforeOn copyN firstN (some 0) none 1) &&
      (beforeOn copyN firstN (some 0) none 1).isEmpty do
    throw (IO.userError "the flows before the figure 1")
  unless textOf (remainingOn sideN firstN (some 1) (some 1)) == [5] &&
      textOf (remainingOn copyN firstN (some 1) (some 1)) == [5] &&
      textOf (remainingOn (rekey sideN) firstN (some 1) (some 1)) == [5] do
    throw (IO.userError "the lines left after the item 1")
  -- the first id read after the item: the copy's, 5
  unless nextK (rekey sideN) 0 firstN (some 1) (some 1) == 5 && nextK copyN 0 firstN (some 1) (some 1) == 5 do
    throw (IO.userError "nextK")
  -- the rest of the item 1 after the figure 1: nothing, on either keys
  unless (restK (rekey sideN) firstN 1 1).isEmpty && (restK copyN firstN 1 1).isEmpty do
    throw (IO.userError "restK")
  -- the bare flow before an item: the copy keys the space by its unit (item 1),
  -- itemOwners leaves it without an owner, so `inside` passes it to the run on
  -- the copy's keys and to `before` on golem-typeset's; the lines are the same
  unless (rekey copyB).map Prod.fst == [none, none, some 1, some 1] &&
      copyB.map Prod.fst == [none, some 1, some 1, some 1] do
    throw (IO.userError s!"keys of B: {repr ((rekey copyB).map Prod.fst)}")
  unless shape (preK keyB id copyB firstB none none 2) == [(0, []), (1, [1])] &&
      shape (preK keyB id (rekey copyB) firstB none none 2) == [(1, [1])] do
    throw (IO.userError "pre of B")
  unless shape (beforeK keyB id copyB firstB none none 2) == [(1, [0])] &&
      shape (beforeK keyB id (rekey copyB) firstB none none 2) == [(1, [0]), (0, [])] do
    throw (IO.userError "before of B")
  unless sourceText (preK keyB id copyB firstB none none 2) == sourceText (preK keyB id (rekey copyB) firstB none none 2) &&
      sourceText (beforeK keyB id copyB firstB none none 2) == sourceText (beforeK keyB id (rekey copyB) firstB none none 2) do
    throw (IO.userError "the lines of B")

#print axioms root_adr0352_i5_sideloop_left
#print axioms root_adr0352_i5_sideloop_keys
#print axioms root_adr0352_i5_sideloop_values_inputs
