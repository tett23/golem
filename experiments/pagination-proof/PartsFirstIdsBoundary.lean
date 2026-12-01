import PartsFirstIds
open PartsFirstIds PhysicalPagination BesideProducer BesideOwnership
set_option autoImplicit false

/-! Renumbered lines of no, one and several lines, and the first ids of the paragraphs beside a figure
    before and after one of them is composed again. -/

example : lineIds ((renumber ([] : List (Line × Nat)) 0).map (·.1)) = [] := by decide
example : lineIds ((renumber ([] : List (Line × Nat)) 5).map (·.1)) = [] := by decide
example : lineIds ((renumber ([(⟨9, [], 0⟩, 9)] : List (Line × Nat)) 0).map (·.1)) = [0] := by decide
example : lineIds ((renumber ([(⟨9, [], 0⟩, 9)] : List (Line × Nat)) 5).map (·.1)) = [5] := by decide
example : lineIds ((renumber ([(⟨9, [], 0⟩, 9), (⟨9, [], 0⟩, 9), (⟨9, [], 0⟩, 9)] : List (Line × Nat)) 0).map (·.1)) = [0, 1, 2] := by decide
example : lineIds ((renumber ([(⟨9, [], 0⟩, 9), (⟨9, [], 0⟩, 9), (⟨9, [], 0⟩, 9)] : List (Line × Nat)) 5).map (·.1)) = [5, 6, 7] := by decide
def kinds : Nat → Option Kind
  | 0 => some .other
  | 1 => some .figure
  | 2 => some .paragraph
  | 3 => some .paragraph
  | 4 => some .paragraph
  | 5 => some .figure
  | 6 => some .paragraph
  | _ => none

example : besideFirst (fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [] [3, 4] 2 10 = some 12 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 2 (fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [] [3, 4] 2 10 = some 12 := by decide
example : besideFirst (fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 14 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 3 (fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 14 := by decide
example : besideFirst (fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [2, 3] [] 4 10 = some 14 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 4 (fun k => match k with | 2 => some 2 | 3 => some 0 | 4 => some 5 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2, 3] [] 4 10 = some 14 := by decide
example : besideFirst (fun k => match k with | 2 => some 1 | 3 => some 3 | 4 => some 0 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [] [3, 4] 2 10 = some 12 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 2 (fun k => match k with | 2 => some 1 | 3 => some 3 | 4 => some 0 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [] [3, 4] 2 10 = some 12 := by decide
example : besideFirst (fun k => match k with | 2 => some 1 | 3 => some 3 | 4 => some 0 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 13 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 3 (fun k => match k with | 2 => some 1 | 3 => some 3 | 4 => some 0 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 13 := by decide
example : besideFirst (fun k => match k with | 2 => some 1 | 3 => some 3 | 4 => some 0 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [2, 3] [] 4 10 = some 16 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 4 (fun k => match k with | 2 => some 1 | 3 => some 3 | 4 => some 0 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2, 3] [] 4 10 = some 16 := by decide
example : besideFirst (fun k => match k with | 2 => some 4 | 3 => some 4 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [] [3, 4] 2 10 = some 12 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 2 (fun k => match k with | 2 => some 4 | 3 => some 4 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [] [3, 4] 2 10 = some 12 := by decide
example : besideFirst (fun k => match k with | 2 => some 4 | 3 => some 4 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 16 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 3 (fun k => match k with | 2 => some 4 | 3 => some 4 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 16 := by decide
example : besideFirst (fun k => match k with | 2 => some 4 | 3 => some 4 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 7 id [(1, none)] [] [2, 3] [] 4 10 = some 20 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 7) 4 (fun k => match k with | 2 => some 4 | 3 => some 4 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2, 3] [] 4 10 = some 20 := by decide
example : besideFirst (BesideOwnership.adjustBeside (fun _ => 9) 2 (fun k => match k with | 2 => some 2 | 3 => some 3 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat)) kinds 7 id [(1, none)] [] [2] [4] 3 10 = some 21 := by decide
example : BesideReuse.candidateKeys (fun k => match k with | 2 => some 2 | 3 => some 3 | 4 => some 4 | 6 => some 1 | _ => none : Nat → Option Nat) kinds 1 7 = [2, 3, 4] := by decide

example (ls : List (Line × Nat)) (n : Nat) : lineIds ((renumber ls n).map (·.1)) = ids n (renumber ls n).length :=
  renumber_ids ls n
