import JobsRunsInputs
open JobsRunsInputs PhysicalPagination JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of the copies of the item a figure is read in, of
`markBookParts` and of `combined`.  The expected values are written from
`causalFreeFlow`, `markBookParts` and `paragraph` by hand: the loop reads
the item of the first flow at the figure only when it retains; a run of
flows of one item is a book part, the items inside it again; a definition
term holds the terms after it, the flows of no ids, and one description; a
table holds its caption above, its header and its first row; a box is
kept with its flows marked; and the lines of `combined` are the committed
ones and those composed for the part. -/

def line (z : Nat) : Line := ⟨z, [], 0⟩
def para (z : Nat) : Flow := .paragraph defaultKeep [line z]
def wr (z : Nat) : Flow := .wrapped z 0 []

mutual
def shape : Flow → String
  | .bookPart _ ids body => s!"part{ids}[" ++ shapes body ++ "]"
  | .boxed _ _ _ body => "box[" ++ shapes body ++ "]"
  | .paragraph _ ls => s!"p{lineIds ls}"
  | .defTerm ls => s!"term{lineIds ls}"
  | .table i _ _ _ _ _ => s!"table{i}"
  | .wrapped i _ _ => s!"wrapped{i}"
  | .space _ => "space"
  | _ => "other"
def shapes : List Flow → String
  | [] => ""
  | [f] => shape f
  | f :: fs => shape f ++ "," ++ shapes fs
end

/-- `keyAt` at the figure `ident` of the keyed flows. -/
def keyCases : List (String × Option Nat × Option Nat) :=
  [("not retaining", keyAt false (atJob 5 [(some 1, wr 5)]), none),
   ("no FWrapped of the figure", keyAt true (atJob 5 [(some 1, wr 4)]), none),
   ("the figure in no item", keyAt true (atJob 5 [(some 1, para 3), (none, wr 5), (some 2, para 6)]), none),
   ("the figure in an item", keyAt true (atJob 5 [(none, para 3), (some 2, wr 5)]), some 2),
   ("only the first flow at the figure", keyAt true (atJob 5 [(none, wr 5), (some 2, para 6)]), none)]

def nextCases : List (String × Bool × Bool) :=
  [("no FWrapped of the figure", nextIn 2 (atJob 5 [(some 2, wr 4)]), false),
   ("the figure in no item", nextIn 2 (atJob 5 [(none, wr 5)]), false),
   ("the figure in the item", nextIn 2 (atJob 5 [(some 1, para 3), (some 2, wr 5)]), true),
   ("the figure in another item", nextIn 2 (atJob 5 [(some 3, wr 5)]), false)]

/-- `markBookParts` with the ids of a flow its lines and one definition. -/
def marked (annotated : List (Option (List Nat) × Flow)) : List Flow :=
  markBookParts .page flowText (fun _ => some 0) id 20 annotated

def plain (fs : List Flow) : List (Option (List Nat) × Flow) := fs.map (fun f => (none, f))

def table7 : Flow := .table 7 0 [line 8] [[line 9], [line 10]] [line 6] false

def partCases : List (String × List (Option (List Nat) × Flow) × String) :=
  [("no flow", [], ""),
   ("flows of no item", plain [para 1, para 2], "p[1],p[2]"),
   ("one item, then a flow of none", [(some [1], para 1), (some [1], para 2), (none, para 3)],
     "part[1, 2][p[1],p[2]],p[3]"),
   ("two items one after the other", [(some [1], para 1), (some [2], para 2)],
     "part[1][p[1]],part[2][p[2]]"),
   ("an item inside an item", [(some [1, 2], para 1), (some [1, 2], para 2), (some [1], para 3)],
     "part[1, 2, 3][part[1, 2][p[1],p[2]],p[3]]"),
   ("terms, a control and a description", plain [.defTerm [line 1], .defTerm [line 2], .space 0, para 3, para 4],
     "part[1, 2, 3][term[1],term[2],space,p[3]],p[4]"),
   ("a term alone", plain [.defTerm [line 1]], "part[1][term[1]]"),
   ("a term before a term of no description", plain [.defTerm [line 1], .space 0],
     "part[1][term[1],space]"),
   ("a table", plain [table7], "part[6, 8, 9][table7]"),
   ("a box", plain [.boxed 0 0 0 [.defTerm [line 1], para 2]], "box[part[1, 2][term[1],p[2]]]")]

#eval show IO Unit from do
  let bad := keyCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the item differs from jobsFrom: {repr bad}")
  let bad := nextCases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the guard differs from itemJobs: {repr bad}")

#eval show IO Unit from do
  let bad := partCases.filterMap fun (name, input, want) =>
    let got := shapes (marked input)
    if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the book parts differ from markBookParts: {repr bad}")
  -- each case keeps the lines in order (`root_adr0352_i5_inputs_hret`)
  for (name, input, _) in partCases do
    unless sourceText (marked input) == sourceText (input.map Prod.snd) do
      throw (IO.userError s!"the book parts of {name} change the lines")
  -- not retaining keeps the flows as they are
  let fs := [para 1, para 2]
  unless shapes (retainC false .page flowText (fun _ => some 0) (id : List Nat → List Nat) 20
      (fun (_ : Nat → Option Nat) fs => fs.map (fun _ => some [1])) (fun _ => none) fs) == "p[1],p[2]" do
    throw (IO.userError "the flows change without retaining")
  unless shapes (retainC true .page flowText (fun _ => some 0) (id : List Nat → List Nat) 20
      (fun (_ : Nat → Option Nat) fs => fs.map (fun _ => some [1])) (fun _ => none) fs) == "part[1, 2][p[1],p[2]]" do
    throw (IO.userError "the flows are not retained")

#eval show IO Unit from do
  -- `combined`: no committed line, some, and no line composed
  let src : Composed := ⟨[line 0], [0]⟩
  for (committed, tail, want) in [([], [line 5, line 6], 2), ([line 1, line 2], [line 5], 3), ([line 1], [], 1)] do
    let c := combined src ⟨tail, []⟩ committed []
    unless sizeC c == want && sizeC c == committed.length + (numberedRows 9 ⟨tail, []⟩).length do
      throw (IO.userError s!"combined of {committed.length} and {tail.length} lines has {sizeC c}")
