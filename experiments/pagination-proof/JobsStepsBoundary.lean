import JobsSteps
open JobsSteps PhysicalPagination
set_option autoImplicit false

def toy (itemOf : Nat → Option Nat) : Jobs :=
  { itemOf := itemOf, outside := fun _ _ _ s => .ok s, run := fun _ _ _ s => .ok s,
    itemRest := fun _ _ s => .ok s, finish := fun _ _ s => .ok s, retain := fun t s => t s }

def code : JobPiece → Nat × Nat
  | .outside _ _ job => (0, job)
  | .run _ _ job => (1, job)
  | .rest key _ => (2, key)
  | .finish _ _ => (3, 0)

/-! The pieces of `jobsFrom`: figures outside list items, in one item, in two items, and an item between others. -/

example : (jobPieces (toy (fun _ => none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 7 then some 2 else if j = 9 then some 2 else none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 2 else none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else if j = 9 then some 1 else if j = 12 then some 1 else none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 9 then some 1 else none)) none none []).map code = [(3, 0)] := by decide
example : (jobPieces (toy (fun _ => none)) none none [4]).map code = [(1, 4), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else none)) none none [4]).map code = [(0, 4), (1, 4), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else none)) none none [4]).map code = [(0, 4), (1, 4), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 7 then some 2 else if j = 9 then some 2 else none)) none none [4]).map code = [(1, 4), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 2 else none)) none none [4]).map code = [(0, 4), (1, 4), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else if j = 9 then some 1 else if j = 12 then some 1 else none)) none none [4]).map code = [(0, 4), (1, 4), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 9 then some 1 else none)) none none [4]).map code = [(0, 4), (1, 4), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun _ => none)) none none [4, 7]).map code = [(1, 4), (1, 7), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else none)) none none [4, 7]).map code = [(0, 4), (1, 4), (2, 1), (1, 7), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else none)) none none [4, 7]).map code = [(0, 4), (1, 4), (1, 7), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 7 then some 2 else if j = 9 then some 2 else none)) none none [4, 7]).map code = [(1, 4), (0, 7), (1, 7), (2, 2), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 2 else none)) none none [4, 7]).map code = [(0, 4), (1, 4), (2, 1), (0, 7), (1, 7), (2, 2), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else if j = 9 then some 1 else if j = 12 then some 1 else none)) none none [4, 7]).map code = [(0, 4), (1, 4), (1, 7), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 9 then some 1 else none)) none none [4, 7]).map code = [(0, 4), (1, 4), (2, 1), (1, 7), (3, 0)] := by decide
example : (jobPieces (toy (fun _ => none)) none none [4, 7, 9]).map code = [(1, 4), (1, 7), (1, 9), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else none)) none none [4, 7, 9]).map code = [(0, 4), (1, 4), (2, 1), (1, 7), (1, 9), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else none)) none none [4, 7, 9]).map code = [(0, 4), (1, 4), (1, 7), (2, 1), (1, 9), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 7 then some 2 else if j = 9 then some 2 else none)) none none [4, 7, 9]).map code = [(1, 4), (0, 7), (1, 7), (1, 9), (2, 2), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 2 else none)) none none [4, 7, 9]).map code = [(0, 4), (1, 4), (2, 1), (0, 7), (1, 7), (2, 2), (1, 9), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else if j = 9 then some 1 else if j = 12 then some 1 else none)) none none [4, 7, 9]).map code = [(0, 4), (1, 4), (1, 7), (1, 9), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 9 then some 1 else none)) none none [4, 7, 9]).map code = [(0, 4), (1, 4), (2, 1), (1, 7), (0, 9), (1, 9), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun _ => none)) none none [4, 7, 9, 12]).map code = [(1, 4), (1, 7), (1, 9), (1, 12), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else none)) none none [4, 7, 9, 12]).map code = [(0, 4), (1, 4), (2, 1), (1, 7), (1, 9), (1, 12), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else none)) none none [4, 7, 9, 12]).map code = [(0, 4), (1, 4), (1, 7), (2, 1), (1, 9), (1, 12), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 7 then some 2 else if j = 9 then some 2 else none)) none none [4, 7, 9, 12]).map code = [(1, 4), (0, 7), (1, 7), (1, 9), (2, 2), (1, 12), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 2 else none)) none none [4, 7, 9, 12]).map code = [(0, 4), (1, 4), (2, 1), (0, 7), (1, 7), (2, 2), (1, 9), (1, 12), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 7 then some 1 else if j = 9 then some 1 else if j = 12 then some 1 else none)) none none [4, 7, 9, 12]).map code = [(0, 4), (1, 4), (1, 7), (1, 9), (1, 12), (2, 1), (3, 0)] := by decide
example : (jobPieces (toy (fun j => if j = 4 then some 1 else if j = 9 then some 1 else none)) none none [4, 7, 9, 12]).map code = [(0, 4), (1, 4), (2, 1), (1, 7), (0, 9), (1, 9), (2, 1), (1, 12), (3, 0)] := by decide

example (j : Jobs) (P : JobPiece → St → List Nat → Prop) (hj : JobsLines j P) :
    JobsSteps j (fun p c t => P p c t.1 ∧ t.2 = []) :=
  jobsSteps_of_jobsLines j P hj
