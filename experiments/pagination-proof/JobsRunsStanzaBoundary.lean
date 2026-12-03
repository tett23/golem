import JobsRunsStanza
open JobsRunsStanza JobsRunsEmit JobsRunsFlow PhysicalPagination
set_option autoImplicit false

/-! Boundaries of the copy of `flow'` of `numberText` (`joinStanzas`).  Each
unit's flows are tagged with the unit; `cont` holds the verse lines after the
first.  The expected values are written from `flow'` by hand: a verse line
after the first adds its lines to the `FStanza` the flows end with, or to the
`FStanza` alone in an `FBoxed` they end with, keeps that flow's keep, box and
key, and gives a new `FStanza` (in an `FBoxed` when it has a box) when they
end with neither. -/

def line (z : Nat) : Line := ⟨z, [], 0⟩

def kp : Keep := defaultKeep

/-- A stanza of verses whose lines are the ids `vs`. -/
def st (vs : List (List Nat)) : Flow := .stanza kp (vs.map (·.map line))

/-- A box of the flows `body`. -/
def bx (b : Nat) (body : List Flow) : Flow := .boxed b 0 0 body

/-- Each flow as its constructor, its verses or ids, and its key. -/
def shape : Option Nat × Flow → String × List (List Nat) × Option Nat
  | (k, .stanza _ vs) => ("stanza", vs.map lineIds, k)
  | (k, .boxed b _ _ [.stanza _ vs]) => (s!"boxed {b} stanza", vs.map lineIds, k)
  | (k, .paragraph _ ls) => ("paragraph", [lineIds ls], k)
  | (k, .wrapped i _ ls) => ("wrapped", [i :: lineIds ls], k)
  | (k, .continued _ ls) => ("continued", [lineIds ls], k)
  | (k, .keepNext _ _) => ("keepNext", [], k)
  | (k, _) => ("other", [], k)

def joined (cont : Nat → Bool) (P : List Tagged) : List (String × List (List Nat) × Option Nat) :=
  (joinStanzas cont P).map (shape ·.2)

/-- The verse lines after the first are the units 2, 3, 6, 8, 10 and 12. -/
def cont (u : Nat) : Bool := [2, 3, 6, 8, 10, 12].contains u

def cases : List (String × List (String × List (List Nat) × Option Nat) × List (String × List (List Nat) × Option Nat)) :=
  [("no flows", joined cont [], []),
   ("a stanza of one line", joined cont [(1, (some 7, st [[10]]))], [("stanza", [[10]], some 7)]),
   ("a stanza of three lines", joined cont [(1, (some 7, st [[10]])), (2, (some 7, st [[11]])), (3, (some 7, st [[12, 13]]))],
     [("stanza", [[10], [11], [12, 13]], some 7)]),
   ("a paragraph, then a stanza of two lines", joined cont [(0, (none, .paragraph kp [line 9])), (1, (none, st [[10]])),
       (2, (none, st [[11]]))],
     [("paragraph", [[9]], none), ("stanza", [[10], [11]], none)]),
   ("a new stanza after a stanza", joined cont [(1, (none, st [[10]])), (4, (none, st [[11]]))],
     [("stanza", [[10]], none), ("stanza", [[11]], none)]),
   ("a verse line after the first after a paragraph", joined cont [(0, (none, .paragraph kp [line 9])), (2, (none, st [[10]]))],
     [("paragraph", [[9]], none), ("stanza", [[10]], none)]),
   ("a verse line after the first after an FKeepNext", joined cont [(1, (none, st [[10]])), (1, (none, .keepNext 0 1)),
       (2, (none, st [[11]]))],
     [("stanza", [[10]], none), ("keepNext", [], none), ("stanza", [[11]], none)]),
   ("a verse line after the first after an FWrapped", joined cont [(5, (none, .wrapped 9 1 [line 10])), (6, (none, st [[11]]))],
     [("wrapped", [[9, 10]], none), ("stanza", [[11]], none)]),
   ("a verse line after the first after an FContinued", joined cont [(5, (none, .wrapped 9 1 [line 10])),
       (5, (none, .continued kp [line 11])), (6, (none, st [[12]]))],
     [("wrapped", [[9, 10]], none), ("continued", [[11]], none), ("stanza", [[12]], none)]),
   ("a boxed stanza takes the next line", joined cont [(7, (none, bx 20 [st [[10]]])), (8, (none, st [[11]]))],
     [("boxed 20 stanza", [[10], [11]], none)]),
   ("a boxed line joins the stanza before it, out of its box", joined cont [(9, (none, st [[10]])),
       (10, (none, bx 21 [st [[11]]]))],
     [("stanza", [[10], [11]], none)]),
   ("a boxed line after the first gives its box when no stanza is before it", joined cont
       [(0, (none, .paragraph kp [line 9])), (10, (none, bx 21 [st [[10]]])), (12, (none, st [[11]]))],
     [("paragraph", [[9]], none), ("boxed 21 stanza", [[10], [11]], none)]),
   ("a box of two flows takes no line", joined cont [(7, (none, bx 20 [st [[10]], .paragraph kp [line 11]])),
       (8, (none, st [[12]]))],
     [("other", [], none), ("stanza", [[12]], none)])]

#eval show IO Unit from do
  let bad := cases.filterMap fun (name, got, want) => if got == want then none else some (name, got, want)
  unless bad.isEmpty do throw (IO.userError s!"the joined flows differ from flow': {repr bad}")

/-- A verse line's own flows, as the copy's `other` gives them: the
    `FStanza` of its lines. -/
def verseOther (_ : Nat → Option Nat) (_ n c : Nat) : List Flow := [.stanza kp [(ids n c).map line]]

/-- The flow `verseOther` gives the verse line at `n` with `c` ids. -/
def verseFlow (n c : Nat) : Flow := .stanza kp [(ids n c).map line]

/-- The verse line's own flow meets `OtherOk`: it takes the unit's ids, it
    is not an `FContinued`, and it places as many ids as it takes. -/
theorem root_adr0352_i5_stanza_other_ok : OtherOk [.para 1, .para 1, .para 1] verseOther := by
  intro t i n c _
  refine ⟨?_, ?_, ?_⟩
  · simp only [verseOther, sourceIds, flowIds, List.append_nil, List.join, List.append_nil]
    exact lineIds_map (fun _ => []) (fun _ => 0) n c
  · intro f fs h; injection h with h; rw [← h]; rfl
  · intro f hf
    rcases List.mem_cons.mp hf with e | hf
    · rw [e]; simp only [Placed, flowIds, flowText, flowFigs, List.length_nil, Nat.add_zero]
    · cases hf

#eval show IO Unit from do
  -- three verse lines of one stanza at the ids 0, 1 and 2..3: the copy gives
  -- each its own stanza, and the join gives golem-typeset's one stanza
  let P : List Tagged := [(0, (none, verseFlow 0 1)), (1, (none, verseFlow 1 1)), (2, (none, verseFlow 2 2))]
  let got := joined (fun u => u > 0) P
  unless got == [("stanza", [[0], [1], [2, 3]], none)] do
    throw (IO.userError s!"the verse lines do not join: {repr got}")
  unless textOf ((joinStanzas (fun u => u > 0) P).map Prod.snd) == textOf (P.map Prod.snd) do
    throw (IO.userError "the join changes the lines")

#print axioms joinStanzas_joined
#print axioms joined_CA
#print axioms root_adr0352_i5_stanza_at
#print axioms root_adr0352_i5_stanza_remaining
#print axioms root_adr0352_i5_stanza_before
#print axioms root_adr0352_i5_stanza_jobsFrom
#print axioms root_adr0352_i5_stanza_keys
#print axioms root_adr0352_i5_stanza_values_inputs
#print axioms root_adr0352_i5_stanza_other_ok
#print axioms itemKey_some
#print axioms root_adr0352_i5_stanza_joinKeys
#print axioms root_adr0352_i5_stanza_raw_values_inputs
