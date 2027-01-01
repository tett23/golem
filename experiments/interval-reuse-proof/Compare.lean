import IntervalReuseModel

/-!
What the definitions of IntervalReuseModel.lean give for the inputs that
Compare.hs writes (K4 and K5 of design.md), a line each, to be the same as what
the functions of golem-layout give. This file is evaluated, not proved.
-/

open IntervalReuse

/-- Reads the integers of a line in order. -/
abbrev Read := StateM (List Int)

def int : Read Int := modifyGet fun
  | [] => (0, [])
  | x :: rest => (x, rest)

def nat : Read Nat := Int.toNat <$> int
def flag : Read Bool := (· == 1) <$> int

def times {α : Type} (one : Read α) : Nat → Read (List α)
  | 0 => pure []
  | n + 1 => do
    let x ← one
    let rest ← times one n
    pure (x :: rest)

def list {α : Type} (one : Read α) : Read (List α) := do times one (← nat)
def ints : Read (List Int) := list int
def pair : Read (Int × Nat) := do pure (← int, ← nat)

/-- A state: how many ids each field holds is kept among the plain values. -/
def state : Read St := do
  let page ← int
  let used ← int
  let labels ← int
  let slots ← ints
  let deferred ← ints
  let box ← ints
  let boxes ← ints
  let tables ← ints
  let rules ← ints
  let join ← ints
  let origins ← list (do pure (← int, ← int))
  let noBreak ← ints
  let needAt ← ints
  let balance ← ints
  let done ← list (do
    let number ← int
    let figureOnly ← flag
    pure (⟨number, figureOnly, 0, ← ints⟩ : PageOut))
  let sections ← ints
  let shortfalls ← list pair
  let empties ← list pair
  let bodies ← list pair
  let unmet ← ints
  let count (ids : List Int) : Int := ids.length
  pure {
    page := page
    plainKey := [used, count slots, count deferred, count box, count boxes]
    plainRest := [labels, count tables, count rules, count join]
    heldKey := slots ++ deferred ++ box ++ boxes
    heldRest := tables ++ rules ++ join
    deferredOrigins := origins
    noBreak := noBreak
    needAt := needAt.head?
    balance := balance.head?
    done := done
    sections := sections
    shortfalls := shortfalls
    empties := empties
    bodies := bodies
    unmet := unmet }

/-- A flow of Compare.hs: its ids in the order written and the place of the first that `flowSlotIds` lists. -/
def flow : Read Flow := do
  let kind ← nat
  let size ← nat
  let ids ← ints
  -- the size of the others is in their ids alone
  let shape := kind * 1000 + if kind ∈ [1, 2, 4, 5, 8, 11] then size else 0
  let first (i : Nat) : Option Nat := if i < ids.length then some i else none
  pure <| match kind with
    | 1 | 5 | 11 => ⟨shape, none, []⟩
    | 10 => ⟨shape, none, ids⟩ -- `flowSlotIds` does not list a figure over a spread
    -- a table, a ruled block and a box have an id of their own that `flowSlotIds` does not list
    | 3 | 7 | 9 => ⟨shape, first 1, ids⟩
    -- the ids kept with a book part come before those of its body
    | 6 => let kept := ids.take 2; ⟨shape, some kept.length, kept ++ ids⟩
    | _ => ⟨shape, first 0, ids⟩

def showList {α : Type} (one : α → List Int) (xs : List α) : List Int := (xs.length : Int) :: (xs.map one).join
def showInts : List Int → List Int := showList fun x => [x]
def showPairs : List (Int × Nat) → List Int := showList fun p => [p.1, p.2]
def showBool (b : Bool) : Int := if b then 1 else 0

/-- The ids of a field again, by how many each holds. -/
def splitBy : List Int → List Int → List (List Int)
  | [], _ => []
  | n :: rest, ids => ids.take n.toNat :: splitBy rest (ids.drop n.toNat)

def showState (st : St) : List Int :=
  [st.page, st.plainKey.headD 0, st.plainRest.headD 0]
    ++ ((splitBy (st.plainKey.drop 1) st.heldKey).map showInts).join
    ++ ((splitBy (st.plainRest.drop 1) st.heldRest).map showInts).join
    ++ showList (fun o => [o.1, o.2]) st.deferredOrigins
    ++ showInts st.noBreak ++ showInts st.needAt.toList ++ showInts st.balance.toList
    ++ showList (fun po => [po.number, showBool po.figureOnly] ++ showInts po.ids) st.done
    ++ showInts st.sections
    ++ showPairs st.shortfalls ++ showPairs st.empties ++ showPairs st.bodies
    ++ showInts st.unmet

def showSolved : Option GridSolved → List Int
  | none => [0]
  | some solved => 1 :: showState solved.st ++ showPairs solved.ds

def envOf (hardEmpty : Bool) (spreads : Bool) (weight : Nat) : Env := ⟨hardEmpty, 2, 64, spreads, weight, []⟩

/-- 0 is no page in golem-layout (K5). -/
def pageOf (p : Int) : Option Int := if p == 0 then none else some p

def node (i : Nat) : Read Node := do
  let st ← state
  let left ← list flow
  let spread ← list pair
  let pages ← nat
  let cost ← nat
  let pendingPage ← int
  let pending ← nat
  let dRev ← list nat
  let greedy ← flag
  pure ⟨st, left, spread.head?, pages, cost, (pageOf pendingPage, pending), dRev, [(i, 0)], greedy⟩

def nodes : Nat → Nat → Read (List Node)
  | _, 0 => pure []
  | i, n + 1 => do
    let x ← node i
    let rest ← nodes (i + 1) n
    pure (x :: rest)

def answer (name : String) : Read (List Int) := do
  match name with
  | "movedBy" =>
    let a ← state
    let b ← state
    pure (showBool (samePlacing a b) :: showInts (movedBy a b).toList)
  | "holdsNoId" => pure [showBool (holdsNoId (← state))]
  | "moveSolved" =>
    let k ← int
    let guess ← state
    let st ← state
    let out ← state
    pure (showSolved (some (moveSolved k guess st ⟨out, ← list pair⟩)))
  | "solvedBefore" =>
    let hardEmpty ← flag
    let st ← state
    let new ← list flow
    let more ← flag
    let old ← list flow
    let oldMore ← flag
    let start ← state
    let out ← state
    let ds ← list pair
    pure (showSolved (solvedBefore (envOf hardEmpty true 1) st ⟨new, more⟩ ⟨⟨old, oldMore⟩, start, ⟨out, ds⟩⟩))
  | "accountClosedPageCosts" =>
    let spreads ← flag
    let weight ← nat
    let finished ← flag
    let lastFilled ← int
    let pendingPage ← int
    let pending ← nat
    let left ← list pair
    let empties ← list pair
    let bodies ← list pair
    let (left', cost, pending') := accountClosedPageCosts (envOf true spreads weight) finished (pageOf lastFilled) (pageOf pendingPage, pending) left.head? empties bodies
    pure (showPairs left'.toList ++ [(cost : Int), pending'.1.getD 0, pending'.2])
  | "pruneLayer" =>
    let spreads ← flag
    let most ← nat
    let all ← nodes 0 (← nat)
    pure (showList (fun n => n.shortfallsRev.map (·.1) ++ [showBool n.greedy]) (pruneLayer spreads most all))
  | _ => pure []

def main (args : List String) : IO Unit := do
  for line in ← IO.FS.lines (args.headD "") do
    match line.splitOn " " with
    | name :: numbers =>
      let found := (answer name).run' (numbers.filterMap String.toInt?)
      IO.println (" ".intercalate (name :: found.map toString))
    | [] => pure ()
