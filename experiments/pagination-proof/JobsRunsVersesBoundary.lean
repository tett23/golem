import JobsRunsVerses
open JobsRunsVerses JobsRunsAligned JobsRuns JobsSteps PhysicalPagination
set_option autoImplicit false

/-! Boundaries of `stanzaT` in a column of 4 grid lines (`CausalBoundary.env 4`),
the table a number: the first id it gives the next verse line.  Each verse
line is one line numbered from the table, as `tryVerses` numbers from
`bUnitFirsts updated`, and the update adds the line it composed, as the
table `updated` does.  The stanza returns the table of the trials it
accepted (`chosenBuilt`).  The expected text and table are written from the
branches of `stanza` and `accept` by hand: the column holds 4 lines, and the
keep of 2 first and 2 last lines splits 5 verse lines after the third. -/

def e4 : Env := CausalBoundary.env 4

def rowsFrom (first n : Nat) : List Line := (List.range n).map fun k => ⟨first + k, [], 0⟩

def oneLine (t : Nat) : Beside :=
  { compose := fun _ _ => rowsFrom t 1, binding := fun _ => (0, 0), keepOf := fun _ => defaultKeep,
    holds := fun _ => false, hold := fun _ _ _ s => s, ident := fun _ _ => t,
    isStanza := fun _ => true, sameVerse := fun _ _ => true }

/-- The verse lines with the update `step`: `t + 1` agrees with the cursor. -/
def verses (step : Nat → Nat) : VerseArgs Nat :=
  { beside := oneLine, follows := fun _ _ _ _ _ => .ok (0, true, true),
    update := fun t _ _ => step t,
    fallback := fun t _ _ c =>
      (placeAll CausalBoundary.inner e4 c [.paragraph defaultKeep (rowsFrom t 1)]).map fun s => (step t, s) }

/-- The text and the table of a stanza from the start at the table `t`. -/
def placed (step : Nat → Nat) (t : Nat) (indices : List Nat) : Option (List Nat × Nat) :=
  match stanzaT e4 none (verses step) [] defaultKeep true t (initial e4) indices with
  | .ok (t', s) => some (text s, t')
  | .error _ => none

def cases : List (String × Option (List Nat × Nat) × Option (List Nat × Nat)) :=
  [("no verse line", placed (· + 1) 0 [], some ([], 0)),
   ("one verse line", placed (· + 1) 0 [5], some ([0], 1)),
   ("three verse lines", placed (· + 1) 0 [5, 6, 7], some ([0, 1, 2], 3)),
   ("four fill the column", placed (· + 1) 0 [5, 6, 7, 8], some ([0, 1, 2, 3], 4)),
   ("five, one over the column", placed (· + 1) 0 [5, 6, 7, 8, 9], some ([0, 1, 2, 3, 4], 5)),
   ("table off the cursor", placed (· + 1) 7 [5, 6], some ([7, 8], 9)),
   ("table not updated", placed id 0 [5, 6, 7], some ([0, 0, 0], 0))]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"stanzaT differs from the branches of stanza: {repr bad}")
