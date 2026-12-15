/-
root ADR 0670 の第一段: 行分割のモデルの定義。

golem-layout の `Golem.Layout.KnuthPlass.breakParagraph` を、命題を述べるのに
要る範囲で書き写す。突き出し、行頭と行末の箱の端、字幅の伸縮は含めない
(README の「モデルに含めないもの」)。定義は `sorry` を使わない。
-/
namespace LineBreaking

/-- 狭義に増える列。Lean 4.7.0 の core に `List.Pairwise` がないので定義する。 -/
def ascending : List Nat → Prop
  | [] => True
  | [_] => True
  | a :: b :: rest => a < b ∧ ascending (b :: rest)

/-- TeX の無限大の罰点。`infPenalty` と同じ 10000。 -/
def infPenalty : Int := 10000

/-- 罰点の種類。Haskell の `Hyphen`。 -/
inductive Hyphen where
  | none
  | pattern (protrude : Int)
  | explicit
  | wrapMark
  | soft (protrude : Int)
  deriving Repr, DecidableEq

/-- 分けた行の末尾にハイフンを描くか。Haskell の `endsWithHyphen`。 -/
def Hyphen.endsWithHyphen : Hyphen → Bool
  | .pattern _ => true
  | .soft _ => true
  | _ => false

/-- 分けた行の末尾に記号を描くか。ハイフンと、コードの折り返しの記号。 -/
def Hyphen.drawsMark : Hyphen → Bool
  | .wrapMark => true
  | h => h.endsWithHyphen

def Hyphen.isPattern : Hyphen → Bool
  | .pattern _ => true
  | _ => false

/-- 二つ続くと罰点を足す分割。Haskell の `itemFlagged`。 -/
def Hyphen.flagged : Hyphen → Bool
  | .pattern _ => true
  | .explicit => true
  | .soft _ => true
  | _ => false

/-- グルーの種類のうち、分割に関わるもの。`[fill]` とそれ以外。 -/
inductive GlueKind where
  | fill
  | other
  deriving Repr, DecidableEq

/-- 箱、グルー、罰点。箱は入力での番号 `id` を持つ。 -/
inductive Item where
  | box (id : Nat) (width : Int)
  | glue (width stretch shrink : Int) (kind : GlueKind)
  | penalty (width cost : Int) (hyphen : Hyphen)
  deriving Repr, DecidableEq

/-- 行の自然な幅に数える量。罰点の幅は、その位置で分けた行だけが持つ。 -/
def Item.natural : Item → Int
  | .box _ w => w
  | .glue w _ _ _ => w
  | .penalty _ _ _ => 0

def Item.stretch : Item → Int
  | .glue _ y _ _ => y
  | _ => 0

def Item.shrink : Item → Int
  | .glue _ _ z _ => z
  | _ => 0

def Item.isBox : Item → Bool
  | .box _ _ => true
  | _ => false

/-- 分割の段階の値。Haskell の `Params` のうち、分割を決めるもの。 -/
structure Params where
  pretolerance : Int
  tolerance : Int
  emergencyStretch : Int
  linePenalty : Int
  doubleHyphenDemerits : Int
  adjDemerits : Int
  endStretch : Int
  pullInFirst : Bool

/-- 入力: 段階の値、行長 (行の番号ごと)、箱とグルーと罰点の並び。 -/
structure Input where
  params : Params
  lineWidth : Nat → Int
  items : List Item

namespace Input

variable (inp : Input)

def n : Nat := inp.items.length

def itemAt (i : Nat) : Option Item := inp.items.get? i

def isBoxAt (i : Nat) : Bool :=
  match inp.itemAt i with
  | some it => it.isBox
  | none => false

/-- 分割の候補。Haskell の `isBreak`。 -/
def isBreak (i : Nat) : Bool :=
  match inp.itemAt i with
  | some (.penalty _ p _) => decide (p < infPenalty)
  | some (.glue _ _ _ .fill) => false
  | some (.glue _ _ _ .other) => i > 0 && inp.isBoxAt (i - 1)
  | _ => false

/-- 強制の分割。Haskell の `forced`。 -/
def isForced (i : Nat) : Bool :=
  match inp.itemAt i with
  | some (.penalty _ p _) => decide (p ≤ -infPenalty)
  | _ => false

def patternAt (i : Nat) : Bool :=
  match inp.itemAt i with
  | some (.penalty _ _ h) => h.isPattern
  | _ => false

def flaggedAt (i : Nat) : Bool :=
  match inp.itemAt i with
  | some (.penalty _ _ h) => h.flagged
  | _ => false

def penaltyWidth (i : Nat) : Int :=
  match inp.itemAt i with
  | some (.penalty w _ _) => w
  | _ => 0

def penaltyCost (i : Nat) : Int :=
  match inp.itemAt i with
  | some (.penalty _ p _) => p
  | _ => 0

/-- `i` で分けた行の末尾に描く記号。元の箱とは別に記録する。 -/
def markAt (i : Nat) : Option Hyphen :=
  match inp.itemAt i with
  | some (.penalty _ _ h) => if h.drawsMark then some h else none
  | _ => none

/-- 段階 `pass` で使う候補。第一段階は分綴のパターンの罰点を使わない。 -/
def isCandidate (pass i : Nat) : Bool :=
  inp.isBreak i && (pass != 1 || !inp.patternAt i)

def candidates (pass : Nat) : List Nat :=
  (List.range inp.n).filter (inp.isCandidate pass)

/-- 行頭で落とす項目を飛ばす。Haskell の `after` の `skip`。 -/
def skipAux : Nat → Nat → Nat
  | 0, j => j
  | fuel + 1, j =>
    match inp.itemAt j with
    | none => j
    | some (.box _ _) => j
    | some (.penalty _ p _) => if p ≤ -infPenalty then j else skipAux fuel (j + 1)
    | some (.glue _ _ _ .fill) => j
    | some (.glue _ _ _ .other) => skipAux fuel (j + 1)

/-- `i` で分けた後の行の始まり。Haskell の `after`。 -/
def after (i : Nat) : Nat := inp.skipAux inp.n (i + 1)

/-- 最初の `k` 個の項目の量の和。Haskell の `prefix`。 -/
def prefixSum (f : Item → Int) (k : Nat) : Int :=
  (inp.items.take k).foldl (fun acc it => acc + f it) 0

/-- `[s, b)` の項目の量の和。Haskell と同じく前からの和の差で、`s > b` なら負になりうる。 -/
def sumOver (f : Item → Int) (s b : Nat) : Int :=
  inp.prefixSum f b - inp.prefixSum f s

/-- `[s, b)` の箱の番号。入力での位置の順。 -/
def boxesIn (s b : Nat) : List Nat :=
  ((List.range (b - s)).map (· + s)).filter inp.isBoxAt

/-- `s` から `b` で分けた行の自然な幅。`b` の罰点の幅を含む。 -/
def natural (s b : Nat) : Int := inp.sumOver Item.natural s b + inp.penaltyWidth b

/-- `s` から `b` で分けた、番号 `k` の行が、そのままか縮みを使い切って行長に収まる。
`evaluate` の「はみ出さない」と同じ条件である。 -/
def fitsLine (s b k : Nat) : Prop :=
  inp.natural s b ≤ inp.lineWidth k ∨ inp.natural s b - inp.sumOver Item.shrink s b ≤ inp.lineWidth k

end Input

/-- TeX の badness。Haskell の `badness`。 -/
def badness (t s : Int) : Int :=
  if t = 0 then 0
  else if s ≤ 0 then 10000
  else
    let r :=
      if t ≤ 7230584 then t * 297 / s
      else if s ≥ 1663497 then t / (s / 297)
      else t
    if r > 1290 then 10000 else (r * r * r + 0x20000) / 0x40000

/-- 0 はとても緩い、1 は緩い、2 は適度、3 はきつい。 -/
def fitnessOf (shrinking : Bool) (b : Int) : Nat :=
  if shrinking then (if b > 12 then 3 else 2)
  else if b ≥ 100 then 0
  else if b > 12 then 1
  else 2

def lineDemerits (ps : Params) (b p : Int) : Int :=
  let l := ps.linePenalty + b
  let base := if l.natAbs ≥ 10000 then 100000000 else l * l
  if p ≥ 0 then base + p * p
  else if p > -infPenalty then base - p * p
  else base

/-- 行を置いた理由。通常、追い出し、はみ出し。 -/
inductive Reason where
  | normal
  | pushedOut
  | overfull
  deriving Repr, DecidableEq

/-- 分割の節点。`start` は段落の始まり。 -/
inductive Node where
  | start
  | brk (pos lines fit : Nat) (flagged : Bool) (dem : Int) (reason : Reason) (prev : Node)

namespace Node

def lines : Node → Nat
  | .start => 0
  | .brk _ l _ _ _ _ _ => l

def fit : Node → Nat
  | .start => 2
  | .brk _ _ f _ _ _ _ => f

def flagged : Node → Bool
  | .start => false
  | .brk _ _ _ g _ _ _ => g

def dem : Node → Int
  | .start => 0
  | .brk _ _ _ _ d _ _ => d

def pos? : Node → Option Nat
  | .start => none
  | .brk p _ _ _ _ _ _ => some p

/-- この節点の後の行の始まり。 -/
def lineStart (inp : Input) : Node → Nat
  | .start => 0
  | .brk p _ _ _ _ _ _ => inp.after p

/-- 節点が `p` より前で分ける (始まりは常に前)。 -/
def before (p : Nat) : Node → Bool
  | .start => true
  | .brk q _ _ _ _ _ _ => q < p

def positions : Node → List Nat
  | .start => []
  | .brk p _ _ _ _ _ prev => prev.positions ++ [p]

end Node

/-- 行の評価。Haskell の `Eval`。 -/
structure Eval where
  bad : Int
  fit : Nat
  dem : Int
  feasible : Bool
  fits : Bool
  alive : Bool

/-- 一つの段階の設定。 -/
structure Pass where
  number : Nat
  tolerance : Int
  emergency : Int
  allowOverfull : Bool

namespace Input

variable (inp : Input)

/-- 節点 `a` の後から `b` で分けた行の評価。Haskell の `evaluate`。 -/
def evaluate (ps : Pass) (a : Node) (b : Nat) : Eval :=
  let s := a.lineStart inp
  let natural := inp.natural s b
  let stretch := inp.sumOver Item.stretch s b + ps.emergency + inp.params.endStretch
  let shrink := inp.sumOver Item.shrink s b
  let shortfall := inp.lineWidth a.lines - natural
  let (bad, shrinking, overfull) :=
    if shortfall > 0 then (badness shortfall stretch, false, false)
    else if shortfall = 0 then ((0 : Int), false, false)
    else if -shortfall > shrink then ((10000 : Int), true, true)
    else if inp.params.pullInFirst then ((0 : Int), true, false)
    else (badness (-shortfall) shrink, true, false)
  let fit := fitnessOf shrinking bad
  let d :=
    lineDemerits inp.params bad (inp.penaltyCost b)
      + (if a.flagged && inp.flaggedAt b then inp.params.doubleHyphenDemerits else 0)
      + (if (Int.ofNat fit - Int.ofNat a.fit).natAbs > 1 then inp.params.adjDemerits else 0)
  { bad := bad, fit := fit, dem := d,
    feasible := !overfull && decide (bad ≤ ps.tolerance),
    fits := !overfull,
    alive := decide (-(shortfall + inp.penaltyWidth b) ≤ shrink) }

/-- 行数と適合度が同じ節点は、罰点の和の小さい方 (同じなら新しい方) を残す。 -/
def insertNode (acc : List Node) (node : Node) : List Node :=
  if acc.any (fun m => m.lines == node.lines && m.fit == node.fit) then
    acc.map (fun m =>
      if m.lines == node.lines && m.fit == node.fit && decide (node.dem ≤ m.dem) then node else m)
  else acc ++ [node]

/-- 候補 `b` を一つ消費する。Haskell の `step`。 -/
def step (ps : Pass) (actives : List Node) (b : Nat) : List Node :=
  let evals := actives.map (fun a => (a, inp.evaluate ps a b))
  let survivors :=
    if inp.isForced b then [] else (evals.filter (fun e => e.2.alive)).map (·.1)
  let newNodes :=
    (evals.filter (fun e => e.2.feasible)).foldl
      (fun acc e =>
        insertNode acc
          (.brk b (e.1.lines + 1) e.2.fit (inp.flaggedAt b) (e.1.dem + e.2.dem) .normal e.1))
      []
  survivors ++ newNodes

/-- 節点 `a` から、`b` より前でいちばん遅く、はみ出さずに終えられる候補。 -/
def latestFitting (ps : Pass) (cands : List Nat) (a : Node) (b : Nat) : Option Nat :=
  ((cands.filter (fun p => decide (p < b) && decide (p > a.lineStart inp))).reverse.filter
      (fun p => (inp.evaluate ps a p).fits)).head?

/-- 収まらないものを次の行へ送る (JLReq の追い出し)。Haskell の `pushOut`。
いちばん遅い候補、罰点の和の小さいもの、遅い節点の順に選ぶ。 -/
def pushOut (ps : Pass) (cands : List Nat) (actives : List Node) (b : Nat) : Option Node :=
  let options := actives.filterMap (fun a =>
    (inp.latestFitting ps cands a b).map (fun p =>
      let e := inp.evaluate ps a p
      Node.brk p (a.lines + 1) e.fit (inp.flaggedAt p) (a.dem + e.dem) .pushedOut a))
  let better (x y : Node) : Bool :=
    match x, y with
    | .brk p _ _ _ d _ a, .brk q _ _ _ e _ c =>
      decide (p > q) || (p == q && (decide (d < e) ||
        (d == e && decide ((a.pos?.getD 0) > (c.pos?.getD 0)))))
    | _, _ => false
  options.foldl (fun best x =>
    match best with
    | none => some x
    | some y => if better x y then some x else some y) none

/-- 行長からのはみ出し。Haskell の `overflow`。 -/
def overflow (a : Node) (b : Nat) : Int :=
  inp.sumOver Item.natural (a.lineStart inp) b - inp.lineWidth a.lines

/-- 追い出せないとき、はみ出しのいちばん小さい行を作る。Haskell の `overfullRescue`。 -/
def overfullRescue (actives : List Node) (b : Nat) : List Node :=
  let best := actives.foldl (fun best a =>
    match best with
    | none => some a
    | some c => if decide (inp.overflow a b < inp.overflow c b) then some a else some c) none
  match best with
  | none => []
  | some a =>
    [.brk b (a.lines + 1) 3 (inp.flaggedAt b) (a.dem + 100000000) .overfull a]

/-- 候補を順に消費する。燃料が尽きたら `none`。Haskell の `go`。 -/
def goAux (ps : Pass) (cands : List Nat) : Nat → List Node → List Nat → Option (List Node)
  | 0, _, _ => none
  | _ + 1, actives, [] => some actives
  | fuel + 1, actives, b :: rest =>
    match inp.step ps actives b with
    | [] =>
      if ps.allowOverfull then
        match inp.pushOut ps cands actives b with
        | some node => goAux ps cands fuel [node] (cands.filter (fun c => node.before c))
        | none => goAux ps cands fuel (inp.overfullRescue actives b) rest
      else goAux ps cands fuel [] rest
    | next => goAux ps cands fuel next rest

/-- 停止に足りる燃料。追い出しは始まりを前へ進めるので、候補の数の二乗で足りる。 -/
def fuel : Nat := (inp.n + 1) * (inp.n + 1) + 1

/-- 出力の一行。`[start, stop)` が元の項目、`stop` が分けた位置、
`mark` が末尾に描く記号、`dropped` が次の行の頭で落とした項目。 -/
structure Line where
  start : Nat
  stop : Nat
  reason : Reason
  mark : Option Hyphen
  dropped : List Nat
  deriving Repr

def toLines : Node → List Line
  | .start => []
  | .brk b _ _ _ _ r prev =>
    toLines prev ++
      [{ start := prev.lineStart inp, stop := b, reason := r, mark := inp.markAt b,
         dropped := (List.range (inp.after b - (b + 1))).map (· + (b + 1)) }]

/-- 出力: 行、分割点列、罰点の和、成功した段階。 -/
structure Breaks where
  lines : List Line
  positions : List Nat
  demerits : Int
  pass : Nat

/-- 罰点の和のいちばん小さい終わりの節点。同じなら先のもの。 -/
def best (ends : List Node) : Option Node :=
  ends.foldl (fun best a =>
    match best with
    | none => some a
    | some c => if decide (a.dem < c.dem) then some a else some c) none

/-- 一つの段階。Haskell の `run`。 -/
def run (ps : Pass) : Option Breaks :=
  let cands := inp.candidates ps.number
  match inp.goAux ps cands inp.fuel [.start] cands with
  | none => none
  | some finals =>
    let ends := finals.filter (fun a => a.pos? == some (inp.n - 1))
    (best ends).map (fun e =>
      { lines := inp.toLines e, positions := e.positions, demerits := e.dem, pass := ps.number })

def passes : List Pass :=
  (if inp.params.pretolerance ≥ 0 then [⟨1, inp.params.pretolerance, 0, false⟩] else [])
    ++ [⟨2, inp.params.tolerance, 0, false⟩]
    ++ (if inp.params.emergencyStretch > 0
        then [⟨3, inp.params.tolerance, inp.params.emergencyStretch, false⟩] else [])
    ++ [⟨4, infPenalty - 1, inp.params.emergencyStretch, true⟩]

/-- 段落を分ける。Haskell の `breakParagraph`。最初に成功した段階の結果。 -/
def breakParagraph : Option Breaks :=
  inp.passes.foldl (fun r ps => match r with
    | some x => some x
    | none => inp.run ps) none

end Input

/-- 入力の前提。各前提の根拠は docs/lean-dependencies.md に書く。 -/
structure WellFormed (inp : Input) : Prop where
  /-- 段落は強制の罰点で終わる (Japanese.hs の `lineEnd`)。 -/
  endsForced : ∃ w p h, inp.items.getLast? = some (.penalty w p h) ∧ p ≤ -infPenalty
  /-- 強制の罰点は分綴のパターンの罰点ではない。 -/
  forcedNotPattern : ∀ i, inp.isForced i = true → inp.patternAt i = false

end LineBreaking
