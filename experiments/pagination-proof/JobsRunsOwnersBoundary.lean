import JobsRunsOwners
open JobsRunsOwners JobsRunsInputs PhysicalPagination JobsRunsFlow
set_option autoImplicit false

/-! Boundaries of the keys `itemOwners` gives the copy's flows (`rekey`) and
of the lists the loop reads under either key.  The expected keys are
written from `itemOwners` by hand: a flow with slot ids keeps the key of
its unit; a bare flow takes the key of the owner before it when the owners
before and after it are of one item, and none otherwise.  The bare flows
are those `flowSlotIds` gives no id. -/

def line (z : Nat) : Line := ⟨z, [], 0⟩
def para (z : Nat) : Flow := .paragraph defaultKeep [line z]
def wr (z : Nat) : Flow := .wrapped z 0 []
def space : Flow := .space 0
def sect : Flow := .start .page
def keepN : Flow := .keepNext 1 0
def ruledOf (ls : List Line) (heading : Option (Bool × Int)) : Ruled := ⟨0, none, none, false, 0, defaultKeep, ls, heading⟩

def keys (l : List (Option Nat × Flow)) : List (Option Nat) := (rekey l).map Prod.fst

/-- `itemOwners` on the copy's flows. -/
def keyCases : List (String × List (Option Nat × Flow) × List (Option Nat)) :=
  [("no flow", [], []),
   ("a space after a table of the item, then another item",
     [(some 1, para 1), (some 1, space), (some 2, para 2)], [some 1, none, some 2]),
   ("a section start between two paragraphs of the item",
     [(some 1, para 1), (some 1, sect), (some 1, para 2)], [some 1, some 1, some 1]),
   ("a section start first", [(some 1, sect), (some 1, para 1)], [none, some 1]),
   ("a keep after the last paragraph", [(some 1, para 1), (some 1, keepN)], [some 1, none]),
   ("a space after a paragraph of no item", [(none, para 1), (some 1, space), (some 1, para 2)],
     [none, none, some 1]),
   ("a section start of the item after another item", [(some 2, para 1), (some 1, sect), (some 1, para 2)],
     [some 2, none, some 1]),
   ("two bare flows between two items", [(some 1, para 1), (some 1, space), (some 2, sect), (some 2, para 2)],
     [some 1, none, none, some 2]),
   ("a figure and a wrapped figure keep their keys", [(some 1, .figure 4 0), (some 2, wr 5), (some 2, space)],
     [some 1, some 2, none])]

/-- `bare` against `null . flowSlotIds`, flow by flow. -/
def bareCases : List (String × Flow × Bool) :=
  [("a paragraph", para 1, false), ("a paragraph of no line", .paragraph defaultKeep [], true),
   ("a continued paragraph", .continued defaultKeep [line 1], false), ("a figure", .figure 3 0, false),
   ("a page figure", .pageFigure 3, false), ("a wrapped figure", wr 3, false),
   ("a definition term", .defTerm [line 1], false), ("a stanza", .stanza defaultKeep [[line 1]], false),
   ("a table", .table 0 0 [line 1] [] [] false, false), ("a code block", .code 0 0 false [] [line 1], false),
   ("a box of a paragraph", .boxed 0 0 0 [para 1], false), ("a box of a space", .boxed 0 0 0 [space], true),
   ("a book part", .bookPart .page [1] [para 1], false), ("a space", space, true), ("a section start", sect, true),
   ("a keep", keepN, true), ("a break", .brk .column, true), ("a blank", .blank 1, true),
   ("a need", .needLines 2, true), ("an adjustment", .adjustLines 1, true), ("a master", .master 4, true), ("no break", .noBreak, true),
   ("no break of lines", .noBreakLines 2, true), ("a switch of columns", .switchColumns 2, true),
   ("a restore of columns", .restoreColumns, true), ("a heading", .heading false 0 [line 1, line 2], false),
   ("a ruled block", .ruled (ruledOf [line 1] none), false),
   ("a ruled heading", .ruled (ruledOf [line 1, line 2] (some (false, 0))), false),
   -- flowSlotIds gives a heading of no line no id (`take 1`)
   ("root ADR 0352 I5: a heading of no line", .heading false 0 [], true),
   ("root ADR 0352 I5: a ruled heading of no line", .ruled (ruledOf [] (some (false, 0))), true)]

def textCore (l : List (Option Nat × Flow)) : List Nat := textOf l

#eval show IO Unit from do
  let bad := keyCases.filterMap fun (name, l, want) => if keys l == want then none else some (name, keys l, want)
  unless bad.isEmpty do throw (IO.userError s!"the keys differ from itemOwners: {repr bad}")
  let bad := bareCases.filterMap fun (name, f, want) => if bare f == want then none else some name
  unless bad.isEmpty do throw (IO.userError s!"bare differs from flowSlotIds: {bad}")
  -- the keys of flows with slot ids are the copy's
  for (name, l, _) in keyCases do
    for (e, k) in l.zip (keys l) do
      unless bare e.2 || e.1 == k do throw (IO.userError s!"{name}: a flow with slot ids changes its key")

#eval show IO Unit from do
  -- before a figure of item 2: a space of item 1 and a section start of item 2
  let l := [(some 1, para 1), (some 1, space), (some 2, sect), (some 2, para 2), (some 2, wr 3)]
  let before (m : List (Option Nat × Flow)) := m.takeWhile (fun e => !isWrappedAt 3 e.2)
  unless (inside 2 (before l)).length == 2 && (inside 2 (before (rekey l))).length == 1 do
    throw (IO.userError "the section start should be inside the item only in the copy")
  unless textCore (inside 2 (before l)) == textCore (inside 2 (before (rekey l))) &&
      textCore (inside 2 (before l)) == [2] do
    throw (IO.userError "inside differs in its lines")
  unless textCore (outside 2 (before l)) == textCore (outside 2 (before (rekey l))) &&
      textCore (outside 2 (before l)) == [1] do
    throw (IO.userError "outside differs in its lines")

#eval show IO Unit from do
  -- after a figure of item 1: a paragraph and a space of item 1, then item 2
  let l := [(some 1, wr 1), (some 1, para 2), (some 1, space), (some 2, para 3)]
  let after (m : List (Option Nat × Flow)) := afterWrapped 1 m
  unless ((after l).takeWhile (Q 1)).length == 2 && ((after (rekey l)).takeWhile (Q 1)).length == 1 do
    throw (IO.userError "the space should be in the rest only in the copy")
  unless textCore ((after l).takeWhile (Q 1)) == [2] && textCore ((after (rekey l)).takeWhile (Q 1)) == [2] do
    throw (IO.userError "the rest differs in its lines")
  unless textCore ((after l).dropWhile (Q 1)) == [3] && textCore ((after (rekey l)).dropWhile (Q 1)) == [3] do
    throw (IO.userError "remainingKeyed differs in its lines")
  -- the first flow at a figure: the same key
  let l2 := [(some 1, para 1), (some 1, space), (some 2, wr 5), (some 2, para 6)]
  unless keyAt true (atJob 5 l2) == keyAt true (atJob 5 (rekey l2)) && keyAt true (atJob 5 l2) == some 2 do
    throw (IO.userError "the item of the figure differs")

#eval show IO Unit from do
  -- without contiguous items (`CA`): a section start of item 2 between two
  -- flows of item 1 ends the copy's rest, not that of itemOwners
  let l := [(some 1, wr 1), (some 2, sect), (some 1, para 2)]
  let rest (m : List (Option Nat × Flow)) := (afterWrapped 1 m).takeWhile (Q 1)
  unless textCore (rest l) == [] && textCore (rest (rekey l)) == [2] do
    throw (IO.userError "the rest should differ without contiguous items")

#print axioms JobsRunsOwners.root_adr0352_i5_owners_remaining
#print axioms JobsRunsOwners.root_adr0352_i5_owners_rest
#print axioms JobsRunsOwners.root_adr0352_i5_owners_before
#print axioms JobsRunsOwners.root_adr0352_i5_owners_keyAt
#print axioms JobsRunsOwners.root_adr0352_i5_owners_nextIn
