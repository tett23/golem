# Lean の依存関係

この文書は、二つの範囲の Lean の公理、定理、定義と依存関係をまとめる。

- 原稿変換の範囲は、設計レビュー用の `experiments/manuscript-conversion-proof/Conversion.lean`（未収録）の名前付き定理とその前提である。調べたコミットは `13acde28325dbef6dd5eee5c1cbf37f41bff2909` で、骨組みは未コミットである。更新日は 2026-12-13 である。
- 行分割の範囲は、`experiments/line-breaking-proof/` の `LineBreakingModel`、`LineBreakingFacts` と `LineBreaking` の三つのモジュールである（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) の第二段）。調べたのは、コミット `1bb7a0451` にこの文書と同じプルリクエストの変更を加えた作業ツリーである。更新日は 2026-12-15 である。
- Lean は、どちらも 4.7.0 を使った。

## 公理の一覧

恒久的に追加する公理はない。
原稿変換の `Consumes` と `Refines` は一般化した定理の引数で、具体的な走査については別途証明する。
行分割には公理を足さない。
入力の前提は、結論 C1 と C4 と補題 L11 と L12 の仮定 `WellFormed` に置く（「行分割の前提とモデルの根拠」の節）。
ほかの結論は、分割が成功したこと（`breakParagraph = some bs`）を仮定する。

| 公理 | 概要 | なぜ必要か | 由来 | 依存する定理の数 |
| --- | --- | --- | --- | --- |
| `sorryAx` | 任意の型の項を仮定する | まだ書いていない証明の仮置きに限る | Lean の組み込み | 18（原稿変換の 9、行分割の 9） |

## モジュールの依存図

対象は四つのモジュールである。
凡例を次に示す。

- 点線は、型検査した骨組みから検出した公理依存を表す。
- 実線は、使う側のモジュールが依存先のモジュールを取り込むことを表す。
- `(sorry)` は、`sorryAx` に依存する定理を含むモジュールを表す。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    hole["sorryAx"]
  end
  hole -.-> module1["Conversion (sorry)"]
  hole -.-> module3["LineBreaking (sorry)"]
  module2["LineBreakingModel"] --> module4["LineBreakingFacts"]
  module4 --> module3
  classDef sorry fill:#fde2e2,stroke:#c0392b,color:#7b1d1d
  class module1,module3 sorry
```

## Conversion

目的は [root ADR 0679](adr/0679-verify-manuscript-conversion.md) の変換で、入力の読み飛ばし、二重消費、未対応記法の改変を防ぐ条件を示すことである。
名前空間は `ManuscriptConversion` で、定理は 9 個、予定する結論は 3 個と補題は 6 個である。
現在の証明項はすべて仮置きなので、実測では 9 個ともほかの定理から参照されていない。

### 定義

`Recognizer` は peg-hs が生成する認識器の一回の結果を種別と長さで表す。
入力の残りと消費した原文は `next` が同じバイト列から切り出す。
`scan` の残り回数は入力バイト数から始まり、有効な一歩で一つ減る。
`Trace` は最後まで読み切った証拠で、`Consumes` が各遷移の条件、`Refines` が成功した解析と遷移列の対応を表す。
`emit` は未知の部分とプリアンブルを原文で出し、対応部分を `Encoder` に渡す。

```lean
import Lean

namespace ManuscriptConversion

abbrev Bytes := List UInt8

inductive Dialect where
  | gfm | zenn | latex | tikz
  deriving DecidableEq

inductive Kind where
  | paragraph | heading | items | table | code | math | figure | raw | preamble
  deriving DecidableEq

structure Piece where
  kind : Kind
  source : Bytes
  deriving DecidableEq

abbrev Parser := Dialect → Bytes → Except String (List Piece)
abbrev Encoder := Dialect → Piece → Bytes

def sourceOf (ps : List Piece) : Bytes :=
  ps.bind Piece.source

def emit (encode : Encoder) (d : Dialect) (p : Piece) : Bytes :=
  match p.kind with
  | .raw => p.source
  | .preamble => p.source
  | _ => encode d p

def output (encode : Encoder) (d : Dialect) (ps : List Piece) : Bytes :=
  ps.bind (emit encode d)

def convert (parse : Parser) (encode : Encoder) (d : Dialect) (input : Bytes) :=
  (parse d input).map (output encode d)

-- One consuming transition of the grammar, including recovery.
abbrev Step := Dialect → Bytes → Piece → Bytes → Prop

inductive Trace (step : Step) (d : Dialect) : Bytes → List Piece → Prop where
  | done : Trace step d [] []
  | more {s p rest ps} : step d s p rest → Trace step d rest ps →
      Trace step d s (p :: ps)

def Consumes (step : Step) : Prop :=
  ∀ d s p rest, step d s p rest →
    p.source ≠ [] ∧ s = p.source ++ rest ∧ (p.kind = .preamble → d = .latex)

def Refines (parse : Parser) (step : Step) : Prop :=
  ∀ d s ps, parse d s = .ok ps → Trace step d s ps

-- The recognizer reports a kind and a byte count. The driver owns all slicing.
abbrev Recognizer := Dialect → Bytes → Option (Kind × Nat)

def next (recognize : Recognizer) (d : Dialect) (s : Bytes) : Piece × Bytes :=
  match recognize d s with
  | some (k, n) =>
    if 0 < n ∧ n ≤ s.length ∧ (k ≠ .preamble ∨ d = .latex) then
      (⟨k, s.take n⟩, s.drop n)
    else (⟨.raw, s⟩, [])
  | none => (⟨.raw, s⟩, [])

def stepOf (recognize : Recognizer) : Step :=
  fun d s p rest => s ≠ [] ∧ next recognize d s = (p, rest)

def scan (recognize : Recognizer) (d : Dialect) : Nat → Bytes → List Piece
  | 0, _ => []
  | _ + 1, [] => []
  | fuel + 1, b :: bs =>
    let (p, rest) := next recognize d (b :: bs)
    p :: scan recognize d fuel rest

def parseWith (recognize : Recognizer) : Parser :=
  fun d s => .ok (scan recognize d s.length s)

end ManuscriptConversion
```

#### 結論の定理

| 定理 | 命題 | なぜ必要か | 行 |
| --- | --- | --- | --- |
| preambleOnlyInLatex (sorry) | 消費条件を満たす完走列に preamble があれば方言は latex である | プリアンブルという分類を LaTeX に限る | 60 |
| conversionContract (sorry) | 消費と対応の仮定の下で、未変換部分を含む成功列は入力を復元し、個数は入力長以下で、その部分を前後の変換の間にそのまま出す | 未変換部分の出力位置と内容を保証する | 69 |
| sourcePreserved (sorry) | 任意の認識器と方言で、具体的な走査の原文を連結すると入力に等しい | 成功を仮定せず具体的な走査の欠落を排除する | 109 |

#### 補題

| 補題 | 命題 | 使われる予定の先 | 行 |
| --- | --- | --- | --- |
| progress (sorry) | 消費条件から残りの長さが厳密に減る | partition、scanTrace | 53 |
| partition (sorry) | 完走列の原文は入力を復元し、要素数は入力長以下である | conversionContract、sourcePreserved | 56 |
| rawAtOffset (sorry) | 未変換の記法とプリアンブルのバイト列は前半の出力の直後と後半の出力の直前にある | conversionContract | 64 |
| nextConsumes (sorry) | 空でない入力に対する具体的な一歩は消費条件を満たす | scanTrace、sourcePreserved と一般定理の適用 | 102 |
| scanTrace (sorry) | 入力長以上の残り回数があれば走査は完走する | parseRefines | 104 |
| parseRefines (sorry) | 具体的な解析の成功結果には完走列がある | sourcePreserved と一般定理の適用 | 107 |

#### 定理の図

実線は承認を求める予定の依存関係で、点線は現在の公理への直接依存である。
`(sorry)` は証明の穴に依存する宣言を表す。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    ax["sorryAx"]
  end
  ax -.-> progress["progress (sorry)"]
  ax -.-> partition["partition (sorry)"]
  ax -.-> preambleOnlyInLatex["preambleOnlyInLatex (sorry)"]
  ax -.-> rawAtOffset["rawAtOffset (sorry)"]
  ax -.-> conversionContract["conversionContract (sorry)"]
  ax -.-> nextConsumes["nextConsumes (sorry)"]
  ax -.-> scanTrace["scanTrace (sorry)"]
  ax -.-> parseRefines["parseRefines (sorry)"]
  ax -.-> sourcePreserved["sourcePreserved (sorry)"]
  progress --> partition
  progress --> scanTrace
  nextConsumes --> scanTrace
  scanTrace --> parseRefines
  parseRefines --> sourcePreserved
  nextConsumes --> sourcePreserved
  partition --> sourcePreserved
  partition --> conversionContract
  rawAtOffset --> conversionContract
  classDef sorry fill:#fde2e2,stroke:#c0392b,color:#7b1d1d
  class progress,partition,preambleOnlyInLatex,rawAtOffset,conversionContract,nextConsumes,scanTrace,parseRefines,sourcePreserved sorry
```

## LineBreakingModel

目的は、golem-layout の行分割 `breakParagraph` を、命題を述べるのに要る範囲で Lean に書き写すことである。
名前空間は `LineBreaking` で、定義だけを持ち、定理と `sorry` はない。
各定義と Haskell の行の対応は、[行分割の証明の README](../experiments/line-breaking-proof/README.md) の「Haskell の実装との対応」の節に、コミットを固定したリンクで示す。
モデルに含めない部分（突き出し、箱の端、字幅の伸縮、同点の選び方）は、同じ README の「モデルに含めないもの」の節に挙げる。

### 定義

入力は、段階の値 `Params`、行の番号ごとの行長 `lineWidth`、項目の並び `items` である。
項目は箱、グルー、罰点で、箱は入力での番号を持つ。

```lean
inductive Item where
  | box (id : Nat) (width : Int)
  | glue (width stretch shrink : Int) (kind : GlueKind)
  | penalty (width cost : Int) (hyphen : Hyphen)
```

分割の候補 `isBreak` は、無限大より小さい罰点と、箱の直後の `[fill]` でないグルーである。
`isCandidate pass` は、第一段階で分綴のパターンの罰点を除く。

```lean
def isBreak (i : Nat) : Bool :=
  match inp.itemAt i with
  | some (.penalty _ p _) => decide (p < infPenalty)
  | some (.glue _ _ _ .fill) => false
  | some (.glue _ _ _ .other) => i > 0 && inp.isBoxAt (i - 1)
  | _ => false

def isCandidate (pass i : Nat) : Bool :=
  inp.isBreak i && (pass != 1 || !inp.patternAt i)
```

`after i` は、`i` で分けた後の行の始まりで、箱、強制の罰点、`[fill]` か終わりに達するまで項目を飛ばす。
飛ばした項目が、行末で落とす空白である。
`fitsLine s b k` は、`s` から `b` で分けた番号 `k` の行が、そのままか縮みを使い切って行長に収まることで、`evaluate` の「はみ出さない」と同じ条件である。

```lean
def fitsLine (s b k : Nat) : Prop :=
  inp.natural s b ≤ inp.lineWidth k ∨ inp.natural s b - inp.sumOver Item.shrink s b ≤ inp.lineWidth k
```

出力 `Breaks` は、行、分割点列、罰点の和、成功した段階である。
各行は、元の項目の範囲 `[start, stop)`、行を置いた理由、末尾に描く記号、次の行の頭で落とした項目を持つ。
末尾の記号と落とした項目は、元の箱と別の欄に記録する。

```lean
inductive Reason where
  | normal
  | pushedOut
  | overfull

structure Line where
  start : Nat
  stop : Nat
  reason : Reason
  mark : Option Hyphen
  dropped : List Nat

structure Breaks where
  lines : List Line
  positions : List Nat
  demerits : Int
  pass : Nat
```

`Input.breakParagraph` は、段階を順に試し、最初に成功した段階の結果を返す。
各段階の `run` は、候補を順に消費する `goAux` を燃料 `fuel`（項目の数に 1 を足した数の二乗に 1 を足した数）で動かす。
燃料が尽きたときは `none` を返すので、燃料で停止することは補題 `L10_go_terminates` で、いずれかの段階が結果を返すことは結論 `C1_total` で示す。
`WellFormed` は、結論が仮定する入力の前提である。

```lean
structure WellFormed (inp : Input) : Prop where
  endsForced : ∃ w p h, inp.items.getLast? = some (.penalty w p h) ∧ p ≤ -infPenalty
  forcedNotPattern : ∀ i, inp.isForced i = true → inp.patternAt i = false
```

### 行分割の前提とモデルの根拠

[root ADR 0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md) と後続の変更をたどり、前提とモデルの各部分に根拠を付ける。

| 前提またはモデルの部分 | Lean | 根拠 |
| --- | --- | --- |
| 段落は強制の罰点で終わる | `WellFormed.endsForced` | 組版が段落の末尾に足す [`lineEnd`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1066) と [golem-layout ADR 0001](golem-layout/adr/0001-knuth-plass-line-breaking.md) |
| 強制の罰点は分綴のパターンの罰点ではない | `WellFormed.forcedNotPattern` | コミット `6afbee312` の `modules/*/src` で強制の罰点（`negate infPenalty`）を作るのは `lineEnd` だけで、その罰点は `NoHyphen` である。ほかの場所で強制の罰点を作らないことを前提としてよいかは、指示者に確かめたい |
| 分割の候補と `[fill]` の除外 | `isBreak` | [golem-layout ADR 0001](golem-layout/adr/0001-knuth-plass-line-breaking.md)、[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md) |
| 第一段階はパターンの分綴を使わず、ソフトハイフンは使う | `isCandidate` | [golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)、[root ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md) |
| 行頭で落とす項目と、行頭に残る `[fill]` | `after` | [golem-layout ADR 0001](golem-layout/adr/0001-knuth-plass-line-breaking.md)、[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md) |
| はみ出した節点を捨てる | `evaluate` の `alive` | [golem-layout ADR 0036](golem-layout/adr/0036-record-what-the-implementation-of-0034-decided.md) |
| 追い出しと、収まる候補がないときだけのはみ出し | `pushOut`、`overfullRescue` | [root ADR 0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md) の 5、コミット [32f8ea5ea](https://github.com/tett23/golem/commit/32f8ea5ea) |
| はみ出しの知らせ | `Reason.overfull` | [root ADR 0210](adr/0210-warn-overfull-lines-in-build.md) の G07105 |
| 先に縮める行と、揃えない段落の行末の伸び | `Params.pullInFirst`、`Params.endStretch` | [root ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)、[root ADR 0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md) |
| 箱の保存、分綴の行末、行の端の空白 | `C8`、`C9` | [root ADR 0209](adr/0209-line-breaking-invariants-by-exhaustive-small-inputs.md) の L1、L9、L10 と、[root ADR 0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md) の 6 の読み方 |

## LineBreakingFacts

目的は、`LineBreaking` の補題と結論の証明が使う補助の事実を、承認した命題の外に置くことである。
名前空間は `LineBreaking` と `LineBreaking.Input` で、定理だけを持ち、定義と `sorry` はない。
承認した補題と結論を使わないので、[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) の I1 の検査では、承認した命題のあいだの辺に数えない。
定理は次の四つの組に分かれる。

- リストと狭義に増える列の事実：Lean 4.7.0 の core にない `mem_append_iff`、`mem_range_iff`、`range_succ`、`filter_append'` と、`ascending` を一つずつ分ける `ascending_cons_iff`、`ascending_filter`、`ascending_length_le` などである。`foldl_pick` と `foldl_pick_some` は、追い出し、はみ出しの救済と終わりの節点の選び方に共通する、一つずつ見て一つを残す畳み込みの事実である。
- 入力の項目の事実：`isBreak_lt`、`isBreak_not_box`、`mem_candidates`、`isCandidate_of_forced`（`WellFormed.forcedNotPattern` を使う）、`skipAux_ge`、`skipAux_not_box`、`after_gt`、`after_last` と `last_forced`（`WellFormed.endsForced` を使う）である。
- 一つの候補の消費の事実：`fits_eq`（`evaluate` の「はみ出さない」の欄を開く）、`step_mem`、`pushOut_mem`、`pushOut_none`、`rescue_mem`、`rescue_ne_nil` である。補題 L5 から L8 は、これらの事実をそのまま述べ直したものである。
- 箱の番号と段階の並びの事実：`boxesIn_split`、`boxesIn_no_box`、`foldl_first_some`、`foldl_first_some_ne_none`、`best_ne_none`、`mem_passes_last` と `pass_four` である。

## LineBreaking

目的は、[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) が第一段で固定する命題を、`LineBreakingModel` の上で述べることである。
名前空間は `LineBreaking` で、承認した定理は 25 個、結論は 9 個、補題は 16 個である。
ほかに、承認した補題を使う補助の定理が 6 個ある（「補助の定理」の節）。
命題、定義と予定の依存関係は、指示者が 2026-12-15 に承認した（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) の I1）。
承認した設計は `experiments/line-breaking-proof/approved.txt` に記録し、`check.sh` が命題と定義の変更と予定にない依存を検出する。
補題 16 個は証明を書き、結論 9 個は `by sorry` の仮置きのままである。
表の「行」は、定理の宣言の行である。
補題の「使われる先」は、使う側の証明を書いたものは実際の依存で、`(sorry)` の定理へのものは予定の依存である。
証明を書いた範囲では、実際の依存は予定と一致する。

### 定義

`ChainOK` は、節点の鎖が段階 `ps` の候補の上で正しく組まれていることを表す。
各節点の分割点は段階の候補で、前の節点より後にある。
通常と追い出しの行は収まり、はみ出しの行はその始まりから分割点までに収まる候補を持たない。

```lean
def ChainOK (inp : Input) (ps : Pass) : Node → Prop
  | .start => True
  | .brk b k _ _ _ r prev =>
    ChainOK inp ps prev
      ∧ inp.isCandidate ps.number b = true
      ∧ prev.before b = true
      ∧ k = prev.lines + 1
      ∧ (r ≠ .overfull → inp.fitsLine (prev.lineStart inp) b prev.lines)
      ∧ (r = .pushedOut → ps.allowOverfull = true)
      ∧ (r = .overfull → ps.allowOverfull = true
          ∧ ∀ c, inp.isCandidate ps.number c = true → prev.lineStart inp < c → c < b →
              ¬ inp.fitsLine (prev.lineStart inp) c prev.lines)
```

#### 結論の定理

| 定理 | 命題 | なぜ必要か | 行 |
| --- | --- | --- | --- |
| C1_total (sorry) | `WellFormed` の入力では、どこかの段階が必ず結果を返す | 候補を順に消費して停止し、Haskell の `error` に達しないことを示す | 601 |
| C2_positions_ordered (sorry) | 分割点列は狭義に増え、段落の終わりで終わる | 候補を順に消費することを示す | 605 |
| C3_breaks_legal (sorry) | 分割点はすべて成功した段階の候補で、第一段階ではパターンの分綴で分けない | 禁止点を選ばないことを示す | 610 |
| C4_forced_kept (sorry) | `WellFormed` の入力では、強制の分割はすべて分割点になる | 強制点を越えないことを示す | 614 |
| C5_normal_fits (sorry) | はみ出しでない行は行長に収まり、追い出しは第四段階だけで起きる | 通常の幅制約を、はみ出しから分けて示す | 619 |
| C6_overfull_without_fitting_candidate (sorry) | はみ出しの行は第四段階だけで作られ、その行の始まりから分割点までのどの候補で終えても収まらない | 合法候補のない行を通常の幅制約から分ける | 626 |
| C7_lone_box_overfull (sorry) | 箱が一つだけの行が収まらなければ、その行ははみ出しである | 収まらない単独の箱を分ける | 634 |
| C8_boxes_preserved (sorry) | 各行の範囲の箱をつなぐと、入力の箱の列に等しい | 入力の箱を順序どおり一度ずつ保存することを示す | 639 |
| C9_marks_and_drops_apart (sorry) | 末尾の記号は分割点の罰点から作り、分割点と落とした項目は箱ではない | 分綴記号と落とす空白を元の箱と別に記録することを示す | 644 |

#### 補題

| 補題 | 命題 | 使われる先 | 行 |
| --- | --- | --- | --- |
| L1_after_gt | 分けた後の行は分割点より後から始まる | L10、L14 | 33 |
| L2_skipped_not_box | 分割点と次の行の始まりのあいだの項目は箱ではない | L14、C9 | 36 |
| L3_candidate_not_box | 分割の候補は箱ではない | L14、C9 | 41 |
| L4_fits_iff | `evaluate` の「はみ出さない」は `fitsLine` と同じ | L9 | 46 |
| L5_step_spec | `step` の結果は生き残った節点か、`b` で分けた通常の節点で、強制の分割の後に生き残りはない | L9、L11、L12 | 57 |
| L6_pushOut_spec | 追い出しは `b` より前の、はみ出さない候補で行を終える | L9、L10 | 65 |
| L7_pushOut_none | 追い出せないのは、どの節点からも `b` より前の候補がはみ出すときだけである | L9 | 73 |
| L8_rescue_spec | はみ出しの救済は `b` で分けたはみ出しの節点を一つ作る | L9、L11 | 80 |
| L9_go_chain | 候補を順に消費するあいだ、すべての節点の鎖が `ChainOK` である | L16 | 86 |
| L10_go_terminates | 燃料 `fuel` で `goAux` は `none` を返さない | L11 | 218 |
| L11_last_pass_reaches_end | はみ出しを許す段階（`passes` では第四段階）は、段落の終わりで分けた節点を必ず残す | C1 | 319 |
| L12_forced_cut | 段落の終わりで分けた鎖は強制の分割をすべて通る | C4 | 424 |
| L13_chain_lines | `ChainOK` の鎖の行は、通常と追い出しなら収まり、はみ出しなら収まる候補がない | C5、C6 | 445 |
| L14_chain_boxes | 段落の終わりで分けた `ChainOK` の鎖の行は、入力の箱を順に一度ずつ持つ | C8 | 508 |
| L15_chain_positions | `ChainOK` の鎖の分割点列は狭義に増え、各点は段階の候補である | C2、C3 | 523 |
| L16_result_chain | 結果は、ある段階の `goAux` が残した、段落の終わりで分ける `ChainOK` の鎖から作る | C2、C3、C4、C5、C6、C8、C9 | 586 |

#### 補助の定理

補助の定理は、承認した補題の証明を分けたもので、承認した命題ではない。
`check.sh` は、補助の定理を通る依存も、使う側と使われる側の承認した定理のあいだの辺として数える。

| 定理 | 命題 | 使う補題 | 使われる先 | 行 |
| --- | --- | --- | --- | --- |
| go_ne_none_measure | 燃料が `(n - m) * (n + 1) + 残りの候補の数` より多ければ `goAux` は `none` を返さない。`m` は追い出しのたびに増える下限 | L1、L6 | L10 | 155 |
| go_reaches_end | はみ出しを許す段階では節点が空にならず、段落の終わりの候補を消費するまで残りの候補にある | L5、L8 | L11 | 233 |
| go_forced | 残りの候補が `t` 以上の候補のすべてなら、`t` より前の強制の分割はどの節点の分割点列にもある | L5 | L12 | 338 |
| chain_lines_length | `ChainOK` の鎖の行の数は、終わりの節点の `lines` である | なし | L13 | 435 |
| chain_boxes_upto | 鎖の行の箱をつなぐと、段落の頭から終わりの節点の後の行の始まりまでの箱になる | L1、L2、L3 | L14 | 474 |
| run_chain | 一つの段階の結果は、その段階の `goAux` が残した、段落の終わりで分ける `ChainOK` の鎖から作る | L9 | L16 | 552 |

#### 定理の図

実線は依存先から使う側へ引く。
使う側の証明を書いた実線は、`check.sh` の `uses` の行から取り出した実際の依存で、補助の定理を通るものを含む。
使う側が `(sorry)` の実線は、裸の `by sorry` から参照先を読み取れないので、承認した予定の依存である。
点線は、型検査した定理から検出した `sorryAx` への直接の依存である。
`(sorry)` は証明の穴に依存する定理を表す。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    ax["sorryAx"]
  end
  L1["L1_after_gt"]
  L2["L2_skipped_not_box"]
  L3["L3_candidate_not_box"]
  L4["L4_fits_iff"]
  L5["L5_step_spec"]
  L6["L6_pushOut_spec"]
  L7["L7_pushOut_none"]
  L8["L8_rescue_spec"]
  L9["L9_go_chain"]
  L10["L10_go_terminates"]
  L11["L11_last_pass_reaches_end"]
  L12["L12_forced_cut"]
  L13["L13_chain_lines"]
  L14["L14_chain_boxes"]
  L15["L15_chain_positions"]
  L16["L16_result_chain"]
  ax -.-> C1["C1_total (sorry)"]
  ax -.-> C2["C2_positions_ordered (sorry)"]
  ax -.-> C3["C3_breaks_legal (sorry)"]
  ax -.-> C4["C4_forced_kept (sorry)"]
  ax -.-> C5["C5_normal_fits (sorry)"]
  ax -.-> C6["C6_overfull_without_fitting_candidate (sorry)"]
  ax -.-> C7["C7_lone_box_overfull (sorry)"]
  ax -.-> C8["C8_boxes_preserved (sorry)"]
  ax -.-> C9["C9_marks_and_drops_apart (sorry)"]
  L4 --> L9
  L5 --> L9
  L6 --> L9
  L7 --> L9
  L8 --> L9
  L1 --> L10
  L6 --> L10
  L5 --> L11
  L8 --> L11
  L10 --> L11
  L5 --> L12
  L1 --> L14
  L2 --> L14
  L3 --> L14
  L9 --> L16
  L11 --> C1
  L15 --> C2
  L16 --> C2
  L15 --> C3
  L16 --> C3
  L12 --> C4
  L16 --> C4
  L13 --> C5
  L16 --> C5
  L13 --> C6
  L16 --> C6
  C5 --> C7
  L14 --> C8
  L16 --> C8
  L2 --> C9
  L3 --> C9
  L16 --> C9
  classDef sorry fill:#fde2e2,stroke:#c0392b,color:#7b1d1d
  class C1,C2,C3,C4,C5,C6,C7,C8,C9 sorry
```

## `sorry` の位置と感染

`experiments/line-breaking-proof/check.sh` の出力から、行分割の 9 個の定理が `sorryAx` に直接依存する。
経由だけの定理と `admit` の使用はない。
穴はすべて証明本体の `by sorry` で、位置は次の表のとおりである（`check.sh` の `hole` の行）。
どの穴も、その定理自身にだけ影響する。
証明を書いた補題と補助の定理は、穴に依存しない。
`LineBreakingModel` と `LineBreakingFacts` に穴はない。

| 位置 | 宣言 | 使用箇所 |
| --- | --- | --- |
| LineBreaking.lean:602 | C1_total (sorry) | 証明本体 |
| LineBreaking.lean:606 | C2_positions_ordered (sorry) | 証明本体 |
| LineBreaking.lean:611 | C3_breaks_legal (sorry) | 証明本体 |
| LineBreaking.lean:616 | C4_forced_kept (sorry) | 証明本体 |
| LineBreaking.lean:622 | C5_normal_fits (sorry) | 証明本体 |
| LineBreaking.lean:631 | C6_overfull_without_fitting_candidate (sorry) | 証明本体 |
| LineBreaking.lean:636 | C7_lone_box_overfull (sorry) | 証明本体 |
| LineBreaking.lean:640 | C8_boxes_preserved (sorry) | 証明本体 |
| LineBreaking.lean:648 | C9_marks_and_drops_apart (sorry) | 証明本体 |

原稿変換では、Lean の環境で 9 個すべての公理の閉包に `sorryAx` があり、いずれも直接である。
経由だけの定理と `admit` の使用はない。

| 位置 | 宣言 | 使用箇所 |
| --- | --- | --- |
| Conversion.lean:54 | progress (sorry) | 証明本体 |
| Conversion.lean:58 | partition (sorry) | 証明本体 |
| Conversion.lean:62 | preambleOnlyInLatex (sorry) | 証明本体 |
| Conversion.lean:67 | rawAtOffset (sorry) | 証明本体 |
| Conversion.lean:76 | conversionContract (sorry) | 証明本体 |
| Conversion.lean:102 | nextConsumes (sorry) | 証明本体 |
| Conversion.lean:105 | scanTrace (sorry) | 証明本体 |
| Conversion.lean:107 | parseRefines (sorry) | 証明本体 |
| Conversion.lean:110 | sourcePreserved (sorry) | 証明本体 |

## 未確認の範囲

未確認のモジュールはない。
原稿変換では、証明の完成、認識器による種別と UTF-8 境界の選択、実際の Haskell とこのモデルの対応、対応構文の意味保存はこの型検査からは導けない。
行分割では、`(sorry)` の定理の証明と、Haskell の `breakParagraph` とモデルの対応はこの型検査からは導けない。
対応は書き写しによるもので、実装とモデルの結果を比べるテスト（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) の `root_adr0670_a1_model`）は第二段で書く。
モデルに含めない部分（突き出し、箱の端、字幅の伸縮、同点の選び方）を使う入力には、結論は及ばない。
