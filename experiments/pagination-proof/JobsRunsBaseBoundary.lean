import JobsRunsBase
open JobsRunsBase PhysicalPagination JobsRunsNext
set_option autoImplicit false

/-! The units 3 to 8 between two paragraphs beside a figure: a gap of 3, a
no-break, a unit that is not a control (5), a keep-next of 2 lines with the
span 6, a held need-lines, which gives no flow, and a paragraph (8).  The
paragraph 9 starts on a page.  `controlsBetween` takes the units after
`prior` and before `index`, so from 2 to 9 it gives the flows of 3, 4, 6
and 7 in order, and the units 5 and 8 give none; between neighbours, or
where `index` is not after `prior`, it gives none.  The unit 10 is a master
of 4 lines, which gives its flow from 9 to 11.  The expected flows are
written from `besideControlFlow` by hand. -/

def unitAt : Nat → Option UnitKind
  | 3 => some (.gap 3)
  | 4 => some .noBreak
  | 5 => some .other
  | 6 => some (.keepNext 6 2)
  | 7 => some .heldNeedLines
  | 8 => some .other
  | 10 => some (.master 4)
  | _ => none

def startBreak : Nat → Option BreakKind
  | 9 => some .page
  | _ => none

def show' (fs : List Flow) : String := toString (repr fs)

def cases : List (String × List Flow × List Flow) :=
  [("2 to 9: the controls of 3, 4, 6 and 7, then the start", controlPrefix unitAt startBreak 2 9,
      [.space 3, .noBreak, .keepNext 2 6, .start .page]),
   ("2 to 4: the gap of the one unit between", controlPrefix unitAt startBreak 2 4, [.space 3]),
   ("8 to 9: neighbours, the start only", controlPrefix unitAt startBreak 8 9, [.start .page]),
   ("3 to 3: no unit between", controlPrefix unitAt startBreak 3 3, []),
   ("5 to 3: the index before the prior", controlPrefix unitAt startBreak 5 3, []),
   ("6 to 8: the held need-lines gives no flow", controlPrefix unitAt startBreak 6 8, []),
   ("9 to 11: the master of 10", controlPrefix unitAt startBreak 9 11, [.master 4])]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if show' got == show' want then none else some name
  unless bad.isEmpty do throw (IO.userError s!"the controls differ: {bad}")

/-! The line counts of the paragraph's value: `combined` has the lines
committed before the part and those the part composes.  The part composed
after `b` lines has `b + 1` lines. -/

def args : CallArgs :=
  { part := fun _ b _ => ((List.range (b + 1)).map fun k => ⟨k, [], 0⟩, []), firstId := fun _ _ _ => 0,
    itemAfter := fun _ _ _ _ => 0, afterUnits := fun _ _ _ => [],
    items := 0, lastWanted := 0, follows := fun _ => true, keepAfter := 0, span := 0, probe := fun _ => (0, true),
    keep := defaultKeep }

def lines (n : Nat) : List Line := (List.range n).map fun k => ⟨k, [], 0⟩

def sizes : List (String × Nat × Nat) :=
  [("no line committed, one composed", (args.call (setCombine fun _ n => n)).combine (initial (CausalBoundary.env 4)) [] [] 0 7, 1),
   ("two lines committed, three composed", (args.call (setCombine fun _ n => n)).combine (initial (CausalBoundary.env 4)) (lines 2) [] 0 7, 5),
   ("the rows of the call: one for each line of the part", (args.compose (initial (CausalBoundary.env 4)) 2 0).length, 3)]

#eval show IO Unit from do
  let bad := sizes.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the line counts differ: {repr bad}")

-- a style that keeps no lines with what follows leaves the cursor as it is
example (sp : Nat) (probe : St → Nat × Bool) (s : St) : held 0 sp probe s = s := rfl
-- one that keeps a line waits for the lines the probe asks, at least one
example (sp : Nat) (probe : St → Nat × Bool) (s : St) :
    held 1 sp probe s = waitForPrior (.keepNext sp) (max 1 (probe s).1, (probe s).2) s := rfl
