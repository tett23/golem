import JobsRunsItemJobs
open JobsRunsItemJobs JobsRunsSideLoop JobsRunsSide JobsRunsOwners JobsRunsInputs PhysicalPagination JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of the flows `itemJobs` passes to the run of a later figure
of a list item.  The units are given by hand: their flows and their items.
The expected values are written by hand from `itemJobs` (all the flows
`break` leaves after the figure before) and from the copy (`inside`, the
flows of the item at the end of them): `afterWrapped` drops the figure's
`FWrapped`, and a bare flow takes the key of the owner before it only when
the owners before and after it are of one item. -/

def line (z : Nat) : Line := ⟨z, [], 0⟩
def lines (n c : Nat) : List Line := (ids n c).map line

def kindOf : Flow → Nat
  | .space _ => 0
  | .paragraph _ _ => 1
  | .wrapped _ _ _ => 2
  | .continued _ _ => 3
  | _ => 9

def shape (fs : List Flow) : List (Nat × List Nat) := fs.map fun f => (kindOf f, flowText f)

/-- Two wrapped figures (units 0 and 2) with a space and a paragraph
    (unit 1) between them, then a paragraph (unit 3). -/
def emitA (i n c : Nat) : List Flow :=
  match i with
  | 0 => [.wrapped n 10 (lines (n + 1) (c - 1))]
  | 1 => [.space 1, .paragraph defaultKeep (lines n c)]
  | 2 => [.wrapped n 10 (lines (n + 1) (c - 1))]
  | _ => [.paragraph defaultKeep (lines n c)]

def countsA : List Nat := [2, 1, 2, 1]
def firstA (j : Nat) : Nat := if j = 0 then 0 else 3

/-- The items of the units: in `keyIn` the paragraph between the figures is
    in their item 1 (`hcont` holds); in `keyOut` it is in the item 2, which
    `hcont` rules out. -/
def keyIn (i : Nat) : Option Nat := if i = 3 then some 2 else some 1
def keyOut (i : Nat) : Option Nat := if i = 1 ∨ i = 3 then some 2 else some 1

def copyIn : List (Option Nat × Flow) := emitFlows emitA keyIn 0 0 countsA
def sideIn : List (Option Nat × Flow) := (sideP emitA keyIn id 0 0 countsA).map Prod.snd
def copyOut : List (Option Nat × Flow) := emitFlows emitA keyOut 0 0 countsA

#eval show IO Unit from do
  -- golem-typeset passes the space and the paragraph between the figures 0 and 2
  unless shape (itemPre (rekey sideIn) firstA 0 2) == [(0, []), (1, [2])] do
    throw (IO.userError s!"itemPre: {repr (shape (itemPre (rekey sideIn) firstA 0 2))}")
  -- itemOwners keys the bare space by the item 1 of the figure before and the
  -- paragraph after it
  unless (rekey sideIn).map Prod.fst == [some 1, some 1, some 1, some 1, some 2] do
    throw (IO.userError s!"keys: {repr ((rekey sideIn).map Prod.fst)}")
  -- with hcont, the copy's `inside` keeps them all, on either keys
  unless shape (preK keyIn id (rekey sideIn) firstA (some 0) none 2) == shape (itemPre (rekey sideIn) firstA 0 2) &&
      shape (preK keyIn id copyIn firstA (some 0) none 2) == shape (itemPre copyIn firstA 0 2) do
    throw (IO.userError "preK with hcont")
  -- without hcont, `inside` drops the paragraph of the item 2 and the space
  -- before it, and the run would start at another line
  unless shape (preK keyOut id copyOut firstA (some 0) none 2) == [] &&
      shape (itemPre copyOut firstA 0 2) == [(0, []), (1, [2])] do
    throw (IO.userError "preK without hcont")

/-- Figures: 0 with an exclusion and no errors; 1 with no exclusion; 2 with
    an exclusion and an error that is not `G07135`; 3 with an exclusion and
    `G07135`; 4 with an exclusion, an error and no rows; 5 like 0. -/
def figsJ : List Fig :=
  [⟨0, true, [], false⟩, ⟨1, false, [], false⟩, ⟨2, true, [false], false⟩, ⟨3, true, [true], false⟩,
   ⟨4, true, [false], true⟩, ⟨5, true, [], true⟩]

#eval show IO Unit from do
  -- numberFigure gives an FWrapped exactly to the figures with an exclusion
  -- and no errors, and those are jobs
  unless figsJ.map wrappedBy == [true, false, false, false, false, true] do
    throw (IO.userError s!"wrappedBy: {figsJ.map wrappedBy}")
  unless jobsOf figsJ == [0, 5] && jobsOf [] == [] do
    throw (IO.userError s!"jobsOf: {jobsOf figsJ}")

#print axioms root_adr0352_i5_jobs_hall
#print axioms root_adr0352_i5_itemjobs_copy
#print axioms root_adr0352_i5_itemjobs_keys
#print axioms root_adr0352_i5_itemjobs_pre
