import BesideDisk

open BesideProducer BesideReuse BesideStore BesidePayload BesideDisk

private def kinds : Nat → Option Kind
  | 0 => some .figure
  | 1 => some .paragraph
  | 2 => some .paragraph
  | 3 => some .figure
  | 4 => some .paragraph
  | 5 => some .control
  | 6 => some .paragraph
  | _ => none
private def stops (key : Nat) : Bool := match kinds key with
  | some .paragraph => false
  | _ => true
private def body : Nat → Option Nat
  | 1 => some 111
  | 2 => some 222
  | _ => none
private def full : Nat → Option Nat
  | 1 => some 11
  | 2 => some 22
  | 4 => some 44
  | _ => none
private def part : Nat → Option Nat
  | 1 => some 11
  | 4 => some 44
  | _ => none
private def nothing (_ : Nat) : Option Nat := none
private def yes (_ : Nat) : Bool := true
private def no (_ : Nat) : Bool := false
private def allowed (_ _ : Nat) : Bool := true
private def step (_ state : Nat) : Nat := state + 1
private def payload (key state : Nat) : Nat := 1000 + key + state
private def jobs : List (ReuseJob Nat) := [⟨0, 7, 5⟩, ⟨3, 7, 9⟩]
private def result (disk : Nat → Option Nat) (available : Bool) : List (Nat × Nat) :=
  collectStored stops disk available true 7 7 body kinds kinds yes false no allowed step step payload jobs

example : diskRun stops 1 7 = [1, 2] := by decide
example : diskRun stops 4 7 = [4] := by decide
example : diskRun stops 7 7 = [] := by decide
-- the disk holds every paragraph after each figure
example : result full false = [(1, 11), (2, 22), (4, 44)] := by decide
-- one is missing after the first figure: it is composed, the second still read
example : result part false = [(1, 1006), (2, 1008), (4, 44)] := by decide
example : result nothing false = [(1, 1006), (2, 1008), (4, 1013)] := by decide
-- the round before comes first
example : result full true = [(1, 111), (2, 222)] := by decide
-- nothing after the figure: not read from the disk
example : diskReady (diskRun stops 7 7) full = false := by decide
example : collectPayloads false true 7 7 body kinds kinds yes false (liftHalt no) (liftAllowed full allowed) (liftStep step)
    (liftStep step) (liftPayload full payload) (liftJobs stops full jobs) = result full false := by decide
