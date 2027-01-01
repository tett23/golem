/-!
root ADR 0893 (draft): the model of taking a later interval of the round
before. This file holds the definitions that compute; it uses no
`noncomputable`, no `Classical` and no axiom. The statements are in
IntervalReuse.lean. The names follow the Haskell functions of
modules/golem-layout/src/Golem/Layout/Paginate.hs at dfed55830; design.md has
the table of what each stands for and what is left out.
-/

namespace IntervalReuse

/-- Values that are neither an id of a line or block nor a page number, encoded. -/
abbrev Plain := List Int

/-- A flow, a flow left of an interval, or anything placed: its ids in the
order written, and all the rest of it (`shape`). `slot` is the place in `ids`
of the first id that `flowSlotIds` lists, none when it lists none. -/
structure Flow where
  shape : Nat
  slot : Option Nat
  ids : List Int
  deriving DecidableEq, Repr

/-- `moveIds`: a flow with every id in it `k` on. -/
def moveIds (k : Int) (f : Flow) : Flow := { f with ids := f.ids.map (· + k) }

/-- A column closed (`PageOut`): its page, whether it is a figure of a page of
its own, and the rest with its ids. -/
structure PageOut where
  number : Int
  figureOnly : Bool
  shape : Nat
  ids : List Int
  deriving DecidableEq, Repr

/-- `St`, its fields gathered by what they hold (design.md lists the 40 fields). -/
structure St where
  /-- `sPage` -/
  page : Int
  /-- the fields without an id or a page that the key of the search holds -/
  plainKey : Plain
  /-- the fields without an id or a page that the key does not hold -/
  plainRest : Plain
  /-- the ids of `sSlots`, `sDeferred`, `sBox`, `sBoxes` -/
  heldKey : List Int
  /-- the ids of `sTables`, `sRules`, `sJoin` -/
  heldRest : List Int
  /-- `sDeferredOrigins`: the id of a figure sent on and the page it was sent on from -/
  deferredOrigins : List (Int × Int)
  /-- the pages of `sNoBreak` -/
  noBreak : List Int
  /-- the page of `sNeedAt` -/
  needAt : Option Int
  /-- the page of `sBalanceHeight` -/
  balance : Option Int
  /-- `sDone`, the last closed first -/
  done : List PageOut
  /-- the pages of `sSections`; no page placed reads them -/
  sections : List Int
  /-- `sPageShortfall`; set anew for each page placed -/
  shortfalls : List (Int × Nat)
  /-- `sColumnEmpties`; emptied before each page placed -/
  empties : List (Int × Nat)
  /-- `sColumnBodyLines`; emptied before each page placed -/
  bodies : List (Int × Nat)
  /-- the ids of `sUnmet`; emptied before each page placed -/
  unmet : List Int
  deriving DecidableEq, Repr

def movePair (k : Int) (p : Int × Nat) : Int × Nat := (p.1 + k, p.2)

/-- `movePages`: a state with every page number in it `k` on. -/
def movePages (k : Int) (st : St) : St :=
  { st with
    page := st.page + k
    done := st.done.map fun po => { po with number := po.number + k }
    sections := st.sections.map (· + k)
    needAt := st.needAt.map (· + k)
    noBreak := st.noBreak.map (· + k)
    balance := st.balance.map (· + k)
    shortfalls := st.shortfalls.map (movePair k)
    deferredOrigins := st.deferredOrigins.map fun o => (o.1, o.2 + k)
    empties := st.empties.map (movePair k)
    bodies := st.bodies.map (movePair k) }

/-- A state with every id in it `k` on. The Haskell code has no such function:
the states of the round before are taken with their ids as they are. -/
def St.moveIds (k : Int) (st : St) : St :=
  { st with
    heldKey := st.heldKey.map (· + k)
    heldRest := st.heldRest.map (· + k)
    deferredOrigins := st.deferredOrigins.map fun o => (o.1 + k, o.2)
    done := st.done.map fun po => { po with ids := po.ids.map (· + k) }
    unmet := st.unmet.map (· + k) }

/-- `closed` of `samePlacing`: the column closed last is on a page before. -/
def closed (st : St) : Bool := (st.done.take 1).all fun po => po.number < st.page

/-- `afterPageFigure` -/
def afterPageFigure (st : St) : Bool :=
  match st.done with
  | po :: _ => po.number == st.page - 1 && po.figureOnly
  | [] => false

/-- `bare` of `samePlacing` -/
def bare (st : St) : St := { st with done := [], unmet := [], shortfalls := [], empties := [], bodies := [] }

/-- `samePlacing` -/
def samePlacing (a b : St) : Bool :=
  bare a == bare b && afterPageFigure a == afterPageFigure b
    && ((a.noBreak.isEmpty && closed a && closed b) || a.done.take 1 == b.done.take 1)

/-- `unsectioned` of `movedBy` -/
def unsectioned (st : St) : St := { st with sections := [] }

/-- Two states that the search does not tell apart: `movedBy a b == Just 0`. -/
def sameState (a b : St) : Bool := samePlacing (unsectioned a) (unsectioned b)

/-- `movedBy` -/
def movedBy (guess st : St) : Option Int :=
  let k := st.page - guess.page
  if k % 2 == 0 && (k == 0 || (guess.page > 1 && st.page > 1))
      && samePlacing (unsectioned (movePages k guess)) (unsectioned st) then some k else none

/-- `holdsNoId` -/
def holdsNoId (st : St) : Bool :=
  st.heldKey.isEmpty && st.heldRest.isEmpty && st.deferredOrigins.isEmpty && st.noBreak.isEmpty && closed st

/-- `GridSolved`: the state after an interval, and the d of each of its pages, the last first. -/
structure GridSolved where
  st : St
  ds : List (Int × Nat)
  deriving DecidableEq, Repr

/-- `moveSolved` -/
def moveSolved (k : Int) (guess st : St) (solved : GridSolved) : GridSolved :=
  let moved := movePages k solved.st
  let closedIn := (solved.st.done.take 1).any fun po => po.number >= guess.page
  { st := { moved with done := if closedIn then moved.done else st.done.take 1 }
    ds := solved.ds.map (movePair k) }

/-- An interval: its flows and whether more intervals follow. -/
structure Interval where
  flows : List Flow
  more : Bool
  deriving DecidableEq, Repr

/-- `GridInterval`, without the shortfalls of the pages up to its end. -/
structure GridInterval where
  input : Interval
  start : St
  solved : GridSolved
  deriving DecidableEq, Repr

/-- `firstId` of `solvedBefore` -/
def firstId : List Flow → Int
  | [] => 0
  | f :: rest =>
    match f.slot with
    | some i => (f.ids.drop i).headD 0
    | none => firstId rest

/-- `sameFlows` of `solvedBefore` -/
def sameFlows (k : Int) (old new : List Flow) : Bool := old.map (moveIds k) == new

/-- What stays the same through a round (`Env` and `PageOptConfig`, both held by
`GridRoundKey`): whether there is no hard prefix, and what the search reads of
the rest. -/
structure Env where
  hardEmpty : Bool
  shortfall : Nat
  maxStates : Nat
  balanceSpreads : Bool
  spreadWeight : Nat
  rest : Plain
  deriving DecidableEq, Repr

/-- `solvedBefore` -/
def solvedBefore (env : Env) (st : St) (input : Interval) (old : GridInterval) : Option GridSolved :=
  let k := firstId input.flows - firstId old.input.flows
  if input.more == old.input.more
      && (k == 0 || (env.hardEmpty && holdsNoId old.start && holdsNoId old.solved.st)) then
    match movedBy old.start st with
    | some pages => if sameFlows k old.input.flows input.flows then some (moveSolved pages old.start st old.solved) else none
    | none => none
  else none

/-! ## One page placed: what it may read -/

/-- What placing a page reads of a state. Of the column closed last: all of it
when it is on the page of the state or a no-break waits from its page or
one before, else only whether it
is a figure on the page before (`afterPageFigure`). -/
def readPart (st : St) : St :=
  let head := st.done.take 1
  let whole := head.any fun po => !(po.number < st.page) || st.noBreak.any (· ≤ po.number)
  { bare st with
    sections := []
    done := if whole then head else if afterPageFigure st then [⟨st.page - 1, true, 0, []⟩] else [] }

/-- The ids that placing a page can reach: of the flows left, then of the state. -/
def reachIds (st : St) (left : List Flow) : List Int :=
  let r := readPart st
  (left.map (·.ids)).join ++ r.heldKey ++ r.heldRest ++ r.deferredOrigins.map (·.1) ++ (r.done.map (·.ids)).join

/-- The id that the others are counted from. -/
def baseOf (st : St) (left : List Flow) : Int := (reachIds st left).headD 0

/-- All that placing a page learns: the ids counted from `baseOf`, the pages
from the page of the state; of that page, whether it is odd and whether it is
page 1. With hard prefixes, which are found by id, the base itself too. -/
structure View where
  startOdd : Bool
  startFirst : Bool
  base : Option Int
  st : St
  left : List Flow
  deriving DecidableEq, Repr

def view (env : Env) (st : St) (left : List Flow) : View :=
  let b := baseOf st left
  { startOdd := st.page % 2 == 1
    startFirst := st.page == 1
    base := if env.hardEmpty then none else some b
    st := movePages (-st.page) ((readPart st).moveIds (-b))
    left := left.map (moveIds (-b)) }

/-- `PageRun`: a page placed from a state with a shortfall d. `state.done`
holds the columns closed by this step alone. -/
structure PageRun where
  finished : Bool
  state : St
  left : List Flow
  unmets : List Flow
  drawn : List Flow
  leftRuled : List Int
  figureCost : Nat
  /-- `prLastFilled`; none for the 0 of `lastFilledPage` -/
  lastFilled : Option Int
  empties : List (Int × Nat)
  bodies : List (Int × Nat)
  /-- `holdsPlaced d` of `expand` -/
  holds : Bool
  deriving DecidableEq, Repr

/-- A page placed with its ids `k` on and its pages `m` on. -/
def PageRun.move (k m : Int) (r : PageRun) : PageRun :=
  { r with
    state := movePages m (r.state.moveIds k)
    left := r.left.map (moveIds k)
    unmets := r.unmets.map (moveIds k)
    drawn := r.drawn.map (moveIds k)
    leftRuled := r.leftRuled.map (· + k)
    lastFilled := r.lastFilled.map (· + m)
    empties := r.empties.map (movePair m)
    bodies := r.bodies.map (movePair m) }

/-- How a page is placed (`stepOnePageGrid` and what `placePage` takes of it):
any function of what `view` gives, whether more intervals follow and d. Its
answer counts ids from the base and pages from the page of the state. -/
abbrev Placer := Env → Bool → View → Nat → PageRun

/-- `placePage` -/
def placePage (g : Placer) (env : Env) (more : Bool) (st : St) (left : List Flow) (d : Nat) : PageRun :=
  (g env more (view env st left) d).move (baseOf st left) st.page

/-! ## The search of one interval -/

/-- `DPNode`, with `dpState` spread out; `pending.1` is none for the page 0. -/
structure Node where
  state : St
  left : List Flow
  leftSpread : Option (Int × Nat)
  pages : Nat
  cost : Nat
  pending : Option Int × Nat
  dRev : List Nat
  shortfallsRev : List (Int × Nat)
  greedy : Bool
  deriving DecidableEq, Repr

/-- `DPRank` -/
abbrev Rank := Nat × Nat × List Nat

/-- `dpRank` -/
def dpRank (n : Node) : Rank := (n.pages, n.cost, n.dRev.reverse)

def listLt : List Nat → List Nat → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | a :: as, b :: bs => a < b || (a == b && listLt as bs)

def rankLt (a b : Rank) : Bool :=
  a.1 < b.1 || (a.1 == b.1 && (a.2.1 < b.2.1 || (a.2.1 == b.2.1 && listLt a.2.2 b.2.2)))

/-- `dpKeyGrid` with the cost held against the last page, as `pruneLayer` keys its map: with
`spreads`, the spread of the page a figure was sent on from. -/
def dpKey (spreads : Bool) (n : Node) :=
  (n.state.page, n.state.plainKey, n.state.heldKey,
    n.state.deferredOrigins.map (fun o => (o.1, if spreads then o.2 / 2 else o.2)), n.state.noBreak, n.state.needAt,
    afterPageFigure n.state, n.left, n.leftSpread, n.pending)

/-- `accountSpreadMismatch` -/
def accountSpreadMismatch (env : Env) (prevLeft : Option (Int × Nat)) (bodies : List (Int × Nat)) :
    Option (Int × Nat) × Nat :=
  if !env.balanceSpreads then (none, 0)
  else
    bodies.foldl
      (fun acc body =>
        if body.1 % 2 == 0 then (some body, acc.2)
        else
          match acc.1 with
          | some left =>
            if left.1 == body.1 - 1 then
              let d : Int := (left.2 : Int) - (body.2 : Int)
              (none, acc.2 + env.spreadWeight * (d * d).toNat)
            else (none, acc.2)
          | none => (none, acc.2))
      (prevLeft, 0)

def ltOpt (p : Int) : Option Int → Bool
  | some q => p < q
  | none => false

def gtOpt (p : Int) : Option Int → Bool
  | some q => p > q
  | none => true

def leOpt (p : Int) : Option Int → Bool
  | some q => p ≤ q
  | none => false

def maxOpt : Option Int → Option Int → Option Int
  | some a, some b => some (if a < b then b else a)
  | some a, none => some a
  | none, b => b

def sumSquares (xs : List (Int × Nat)) : Nat := xs.foldl (fun acc x => acc + x.2 * x.2) 0

/-- `accountClosedPageCosts` -/
def accountClosedPageCosts (env : Env) (finished : Bool) (lastFilled : Option Int) (pending : Option Int × Nat)
    (prevLeft : Option (Int × Nat)) (empties bodies : List (Int × Nat)) :
    Option (Int × Nat) × Nat × (Option Int × Nat) :=
  let beforeLast := bodies.takeWhile fun b => ltOpt b.1 lastFilled
  let fromLast := bodies.dropWhile fun b => ltOpt b.1 lastFilled
  let earlier := accountSpreadMismatch env prevLeft beforeLast
  let last := accountSpreadMismatch env earlier.1 fromLast
  let earlierEmpty := sumSquares (empties.filter fun e => ltOpt e.1 lastFilled)
  let lastEmpty := sumSquares (empties.filter fun e => !ltOpt e.1 lastFilled)
  let settles := match lastFilled with
    | some l => gtOpt l pending.1
    | none => false
  let settled := if settles then pending.2 else 0
  let unsettled := pending.2 - settled
  let newPending := if finished then (none, 0) else (maxOpt pending.1 lastFilled, unsettled + lastEmpty + last.2)
  (last.1, settled + earlierEmpty + earlier.2, newPending)

/-- `shortfallsToTry` -/
def shortfallsToTry (shortfall : Nat) (before : Node) (ended : Bool) (after : Node) : List Nat :=
  if ended && after.pages ≤ before.pages + 1 then [] else (List.range shortfall).map (· + 1)

/-- `losesRule` -/
def losesRule (atFull drawn : List Flow) (leftRuled : List Int) : Bool :=
  atFull.any fun r => !drawn.contains r && !(r.ids.all leftRuled.contains)

/-- `runWith d` of `expand`: the page and the state after it. -/
def runWith (g : Placer) (env : Env) (more : Bool) (node : Node) (d : Nat) : PageRun × Node :=
  let st0 := node.state
  let prevHead := st0.done.take 1
  let stRun := { st0 with shortfalls := [], done := prevHead, empties := [], bodies := [], unmet := [] }
  let run := placePage g env more stRun node.left d
  let costs := accountClosedPageCosts env run.finished run.lastFilled node.pending node.leftSpread run.empties run.bodies
  let lastClosed := prevHead.head?.map (·.number)
  let added := (run.bodies.filter fun b => gtOpt b.1 lastClosed && (!run.finished || leOpt b.1 run.lastFilled)).length
  (run,
    { state := { run.state with done := run.state.done ++ prevHead }
      left := run.left
      leftSpread := costs.1
      pages := node.pages + added
      cost := node.cost + run.figureCost + costs.2.1
      pending := costs.2.2
      dRev := d :: node.dRev
      shortfallsRev := (st0.page, d) :: node.shortfallsRev
      greedy := node.greedy && d == 0 })

/-- `expand`: the states that finish the interval and those that go on. -/
def expand (g : Placer) (env : Env) (more : Bool) (node : Node) : List Node × List Node :=
  let first := runWith g env more node 0
  let others := (shortfallsToTry env.shortfall node first.1.finished first.2).filterMap fun d =>
    let other := runWith g env more node d
    if other.1.holds && other.2.pages > node.pages && other.1.unmets.all first.1.unmets.contains
        && !losesRule first.1.drawn other.1.drawn other.1.leftRuled then some (other.1.finished, other.2) else none
  let candidates := (first.1.finished, first.2) :: others
  ((candidates.filter (·.1)).map (·.2), (candidates.filter (!·.1)).map (·.2))

/-- An entry of the map of `pruneLayer`: the index of the first node of its key, and the best node. -/
abbrev Entry := Nat × Node

def mergeEntry (spreads : Bool) (idx : Nat) (n : Node) : List Entry → List Entry
  | [] => [(idx, n)]
  | (i, old) :: rest =>
    if dpKey spreads old == dpKey spreads n then
      let greedy := n.greedy || old.greedy
      (i, if rankLt (dpRank n) (dpRank old) then { n with greedy := greedy } else { old with greedy := greedy }) :: rest
    else (i, old) :: mergeEntry spreads idx n rest

def mergeAll (spreads : Bool) : Nat → List Node → List Entry → List Entry
  | _, [], acc => acc
  | idx, n :: rest, acc => mergeAll spreads (idx + 1) rest (mergeEntry spreads idx n acc)

/-- The order of `pruneLayer`: by rank, then the later index first. -/
def entryBefore (a b : Entry) : Bool :=
  rankLt (dpRank a.2) (dpRank b.2) || (!rankLt (dpRank b.2) (dpRank a.2) && a.1 > b.1)

def insertEntry (e : Entry) : List Entry → List Entry
  | [] => [e]
  | x :: rest => if entryBefore e x then e :: x :: rest else x :: insertEntry e rest

/-- `pruneLayer` -/
def pruneLayer (spreads : Bool) (maxStates : Nat) (nodes : List Node) : List Node :=
  let sorted := ((mergeAll spreads 0 nodes []).foldr insertEntry []).map (·.2)
  if sorted.length ≤ maxStates then sorted
  else
    let top := sorted.take maxStates
    if top.any (·.greedy) then top
    else
      match sorted.find? (·.greedy) with
      | some g => sorted.take (maxStates - 1) ++ [g]
      | none => top

/-- `pickWinner`: the first of the least rank. -/
def pickWinner : List Node → Option Node
  | [] => none
  | n :: rest => some (rest.foldl (fun best x => if rankLt (dpRank x) (dpRank best) then x else best) n)

/-- `leastRank`; none for `noRank`. -/
def leastRank (best : Option Rank) (nodes : List Node) : Option Rank :=
  nodes.foldl
    (fun acc n =>
      match acc with
      | some r => some (if rankLt (dpRank n) r then dpRank n else r)
      | none => some (dpRank n))
    best

/-- `mayRankBefore` -/
def mayRankBefore (best : Option Rank) (n : Node) : Bool :=
  match best with
  | some r => rankLt (dpRank n) r
  | none => true

/-- `solveLayers`, at most `fuel` pages deep; none when the fuel runs out. -/
def solveLayers (g : Placer) (env : Env) (more : Bool) :
    Nat → List Node → Option Rank → List Node → Option Node
  | _, finished, _, [] => pickWinner finished
  | 0, _, _, _ :: _ => none
  | fuel + 1, finished, best, active =>
    let expanded := active.map (expand g env more)
    let newFinished := (expanded.map (·.1)).join
    let best' := leastRank best newFinished
    let continued := pruneLayer env.balanceSpreads env.maxStates (((expanded.map (·.2)).join).filter (mayRankBefore best'))
    solveLayers g env more fuel (finished ++ newFinished) best' continued

/-- `initNode` of `solveGridInterval` -/
def initNode (st : St) (flows : List Flow) : Node :=
  { state := st, left := flows, leftSpread := none, pages := 0, cost := 0, pending := (none, 0), dRev := [],
    shortfallsRev := [], greedy := true }

/-- `solveGridInterval` -/
def solveGridInterval (g : Placer) (env : Env) (fuel : Nat) (more : Bool) (st : St) (flows : List Flow) : Option Node :=
  solveLayers g env more fuel [] none [initNode st flows]

/-- `solveWith` of `solveIntervals` -/
def solveWith (g : Placer) (env : Env) (fuel : Nat) (st : St) (input : Interval) : Option GridSolved :=
  (solveGridInterval g env fuel input.more st input.flows).map fun w => ⟨w.state, w.shortfallsRev⟩

/-- `solveFrom` of `solveIntervals` -/
def solveFrom (g : Placer) (env : Env) (fuel : Nat) (st : St) (old : Option GridInterval) (input : Interval) :
    Option GridSolved :=
  match old.bind (solvedBefore env st input) with
  | some solved => some solved
  | none => solveWith g env fuel st input

/-- `chained` of `solveIntervals`: the intervals in turn, each with the interval
of the round before at its place (`before`) and a state guessed for its start
(`guesses`); a list that ends early gives none from there on. How the guesses
are found (the pages of d = 0 alone, in parallel) is left out: any guess does. -/
def solveIntervals (g : Placer) (env : Env) (fuel : Nat) :
    List GridInterval → List St → St → List Interval → Option (List GridInterval)
  | _, _, _, [] => some []
  | before, guesses, st, input :: rest =>
    let old := before.head?
    let viaGuess :=
      match guesses.head? with
      | some guess =>
        match movedBy guess st with
        | some k => (solveFrom g env fuel guess old input).map (moveSolved k guess st)
        | none => solveFrom g env fuel st old input
      | none => solveFrom g env fuel st old input
    match viaGuess with
    | some solved =>
      (solveIntervals g env fuel (before.drop 1) (guesses.drop 1) solved.st rest).map fun more =>
        { input := input, start := st, solved := solved } :: more
    | none => none

/-- The shortfalls of the pages, as `chained` folds them: the d above 0 of each page, a later one over an earlier. -/
def shortfallsOf (intervals : List GridInterval) : List (Int × Nat) :=
  (intervals.map fun i => i.solved.ds.reverse.filter (·.2 > 0)).join

end IntervalReuse
