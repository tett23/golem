import FlowSequence
open PhysicalPagination NumberTextDispatch FlowSequence
set_option autoImplicit false

/- The values of `numberText` and `numberTable` on the sequence of the
   elements from the last to the first, against those of Flow/Build.hs. -/
namespace FlowSequenceBoundary

abbrev Q : Sequence Flow := reversed Flow
def line (i : Nat) : Line := ⟨i, [], 0⟩
def kp : Keep := defaultKeep
def verse (i : Nat) (box : Option (Nat × Int × Int)) (rows : List Line) : Call :=
  ⟨some i, .paragraph kp, kp, box, true, true, none, 0, 0, rows⟩

def flowsOf (calls : List Call) : List Flow := Q.toList (calls.foldl (fun s c => step Q c s) Q.empty)

-- the items come after those of the sequence, in their order
example : Q.toList (Q.append (Q.append Q.empty [.space 1, .space 2]) [.space 3, .space 4]) =
    [.space 1, .space 2, .space 3, .space 4] := rfl
-- a verse after the first joins the stanza, and the one in a box that of the box
example : flowsOf [verse 0 none [line 1], verse 1 none [line 2]] = [.stanza kp [[line 1], [line 2]]] := rfl
example : flowsOf [verse 0 (some (1, 5, 6)) [line 1], verse 1 (some (2, 5, 6)) [line 2]] =
    [.boxed 1 5 6 [.stanza kp [[line 1], [line 2]]]] := rfl
-- the first verse, and one with no stanza before it, start a stanza
example : flowsOf [verse 0 none [line 1], verse 0 none [line 2]] = [.stanza kp [[line 1]], .stanza kp [[line 2]]] := rfl
example : flowsOf [verse 1 none [line 1]] = [.stanza kp [[line 1]]] := rfl

def spaceAfter (flows : List Flow) : Int := FlowSequence.spaceBefore Q 15 (Q.append Q.empty flows)
def table : Flow := .table 1 0 [] [] [] false

-- no space before a table at a heading and after a table and its space
example : spaceAfter [] = 15 := rfl
example : spaceAfter [.space 15, .heading false 30 [line 1]] = 0 := rfl
example : spaceAfter [table, .space 15] = 0 := rfl
example : spaceAfter [table] = 15 := rfl
example : spaceAfter [.heading false 30 [line 1], .space 15] = 15 := rfl

end FlowSequenceBoundary

#print axioms FlowSequence.root_adr0352_i5_append_toList
#print axioms FlowSequence.root_adr0352_i5_step_toList
#print axioms FlowSequence.root_adr0352_i5_space_toList
#print axioms FlowSequence.root_adr0352_i5_numbered_toList
