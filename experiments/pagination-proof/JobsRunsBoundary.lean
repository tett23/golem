import JobsRuns
open JobsRuns JobsSteps PhysicalPagination
set_option autoImplicit false

/-! Boundaries of `runAt` in a column of 4 grid lines (`CausalBoundary.env 4`):
the prefix empty, one paragraph, a paragraph that overflows the column, a
floating figure or a table between paragraphs, a figure too tall, and 0, 1
or 2 paragraphs beside the figure, each of two lines.  The expected text and
figures are written from the branches of golem-typeset's `runJob`: the
prefix's lines and figures in order, the figure's id, then the lines beside
it numbered on from the text placed. -/

def e4 : Env := CausalBoundary.env 4

def rowsFrom (first n : Nat) : List Line := (List.range n).map fun k => ⟨first + k, [], 0⟩

/-- Paragraphs beside the figure of two lines each, numbered on from the
    text at the cursor. -/
def twoLines : Beside :=
  { compose := fun c _ => rowsFrom (text c).length 2, binding := fun _ => (0, 0), keepOf := fun _ => defaultKeep,
    holds := fun _ => false, hold := fun _ _ _ s => s, ident := fun c _ => (text c).length,
    isStanza := fun _ => false, sameVerse := fun _ _ => false }

def toy (pre : List Flow) (ident : Nat) (extent : Int) (positions : List Nat) : RunAt :=
  { pre := pre, ident := ident, extent := extent, origin := fun _ _ => 0, positions := positions,
    beside := fun _ _ => twoLines,
    stanza := fun _ _ => { follows := fun _ _ _ _ => .ok (0, false, false), fallback := fun _ _ c => .ok c },
    controls := fun _ _ => [.noBreak], ahead := fun _ rows => rows.map (.paragraph defaultKeep ·),
    orig := fun _ => [],
    paragraph := fun _ _ _ _ c => placeAll CausalBoundary.inner e4 c [.paragraph defaultKeep (rowsFrom (text c).length 2)] }

/-- The text and the figures a run from the start adds, or none. -/
def placed (r : RunAt) : Option (List Nat × List Nat) :=
  match runAt CausalBoundary.inner e4 r 0 (initial e4) with
  | .ok s => some (text s, figs s)
  | .error _ => none

def para (first n : Nat) : Flow := .paragraph defaultKeep (rowsFrom first n)
def z : Int := CausalBoundary.zw

def cases : List (String × Option (List Nat × List Nat) × Option (List Nat × List Nat)) :=
  [("empty prefix, nothing beside", placed (toy [] 0 (2 * z) []), some ([0], [])),
   ("one paragraph, nothing beside", placed (toy [para 0 2] 2 (2 * z) []), some ([0, 1, 2], [])),
   ("paragraph past the column", placed (toy [para 0 6] 6 (2 * z) []), some ([0, 1, 2, 3, 4, 5, 6], [])),
   ("figure between paragraphs", placed (toy [para 0 1, .figure 50 z, para 1 1] 2 (2 * z) []),
     some ([0, 1, 2], [50])),
   ("table between paragraphs",
     placed (toy [para 0 1, .table 60 0 [] [rowsFrom 1 1, rowsFrom 2 1] [] true, para 3 1] 4 (2 * z) []),
     some ([0, 1, 2, 3, 4], [])),
   ("two figures in the prefix", placed (toy [.figure 50 z, .figure 51 z] 0 (2 * z) []), some ([0], [50, 51])),
   ("one paragraph beside", placed (toy [para 0 1] 1 (2 * z) [5]), some ([0, 1, 2, 3], [])),
   ("two paragraphs beside", placed (toy [para 0 1] 1 (2 * z) [5, 6]), some ([0, 1, 2, 3, 4, 5], [])),
   ("figure, then two beside", placed (toy [.figure 50 z] 0 (2 * z) [5, 6]), some ([0, 1, 2, 3, 4], [50])),
   ("id not the text placed", placed (toy [para 0 1] 7 (2 * z) [5]), some ([0, 7, 2, 3], [])),
   ("figure too tall", placed (toy [para 0 1] 1 (100 * z) []), none)]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"runAt differs from the branches of runJob: {repr bad}")

/-- The general theorem on the manuscripts of `CausalBoundary`. -/
example (e : Env) (m : CausalBoundary.Ms) (prior : Option Nat) (job : Nat) (c s : St)
    (h : CausalBoundary.runJob e m prior job c = .ok s) :
    ∃ t, runPlaced (msRun e m prior job c) c t ∧ Step c s t.1 t.2 :=
  runJob_placed e m prior job c s h
