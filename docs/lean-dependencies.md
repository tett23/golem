# Lean の依存関係

この文書は、五つの範囲の Lean の公理、定理、定義と依存関係をまとめる。

- 原稿変換の範囲は、`experiments/manuscript-conversion-proof/Conversion.lean` の名前付き定理 12 個とその前提である（[root ADR 0679](adr/0679-verify-manuscript-conversion.md)、[root ADR 0834](adr/0834-stop-builds-that-keep-unconverted-imports.md)）。調べたのは、コミット `3c31ef311` にこの文書と同じプルリクエストの変更を加えた作業ツリーである。更新日は 2026-12-30 である。
- 行分割の範囲は、`experiments/line-breaking-proof/` の `LineBreakingModel`、`LineBreakingFacts` と `LineBreaking` の三つのモジュールである（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) の第二段）。調べたのは、コミット `a7cd5ed38` にこの文書と同じプルリクエストの変更を加えた作業ツリーである。更新日は 2026-12-15 である。
- パーサーとフォーマッターの往復証明の第 1 マイルストーンの範囲は、`experiments/parser-fmt-proof/grammar/FullRoundTrip.lean` の名前付き定理 7 個である（[root ADR 0351](adr/0351-prove-parser-formatter-round-trips.md) および [root ADR 0354](adr/0354-remove-leading-boms-from-table-files.md)）。調べたのは、コミット `90c4c2ad4` にこの文書と同じプルリクエストの変更を加えた作業ツリーである。更新日は 2026-12-19 である。
- ページ分割の橋渡しの範囲は、`experiments/pagination-proof/` の `CaptionBreakBridge`、`AlloyManuscriptBridge`、`CausalWrapBridge` と `SeparatorFreeHold` の四つのモジュール（定理 28 個）である（[root ADR 0352](adr/0352-prove-pagination-in-lean.md) 第 1 マイルストーン）。調べたのは、コミット `5c232be82` にこの文書と同じプルリクエストの変更を加えた作業ツリーである。更新日は 2026-12-20 である。
- 流れの列の橋渡しの範囲は、`experiments/pagination-proof/` の `FlowSequence`（定理 11 個）である（[root ADR 0352](adr/0352-prove-pagination-in-lean.md)、[root ADR 0882](adr/0882-accumulate-the-flow-in-a-sequence.md)）。調べたのは、コミット `2849415e4` にこの文書と同じプルリクエストの変更を加えた作業ツリーである。更新日は 2027-01-01 である。
- Lean は、すべて 4.7.0 を使った。

## 公理の一覧

恒久的に追加する公理はない。
原稿変換の `Consumes` と `Refines` は一般化した定理の引数で、具体的な走査については `nextConsumes` と `parseRefines` で証明した。
行分割には公理を足さない。
入力の前提は、結論 C1 と C4 と補題 L11 と L12 の仮定 `WellFormed` に置く（「行分割の前提とモデルの根拠」の節）。
ほかの結論は、分割が成功したこと（`breakParagraph = some bs`）を仮定する。

原稿変換（9 個）、行分割（25 個）、`FullRoundTrip`（7 個）、ページ分割の橋渡し 4 モジュール（28 個）と `FlowSequence`（11 個）のすべての定理の公理の閉包は、Lean の `propext`、`Classical.choice` と `Quot.sound` の範囲にあり、追加の公理と `sorryAx` は使わない。
`FullRoundTrip` の `RenderRoundTripWitness` はグローバルな公理ではなく、`I1_I2_render_round_trip` の明示的な引数である。
ページ分割の橋渡しでは、`HsBreakSpec`、`ColumnRefinement`、`CausalWrapSpec`、`FreeHoldSpec` の各構造体を定理の引数として受け取り、大域公理は追加しない。
`FlowSequence` では、`Data.Sequence` の操作の性質を構造体 `Sequence` の引数として受け取る。

## モジュールの依存図

対象は十の証明モジュール（および `FullRoundTrip` と橋渡し 4 モジュールと `FlowSequence` が取り込む既存モジュール）である。
凡例を次に示す。

- 実線は、使う側のモジュールが依存先のモジュールを取り込むことを表す。

```mermaid
flowchart TB
  module1["Conversion"]
  module3["LineBreaking"]
  module2["LineBreakingModel"] --> module4["LineBreakingFacts"]
  module4 --> module3
  cst["CstRender"] --> frt["FullRoundTrip"]
  args["Arguments"] --> frt
  ev["Eval"] --> frt
  tbl["Table"] --> frt
  pBase["Pagination"] --> cbb["CaptionBreakBridge"]
  pBase --> amb["AlloyManuscriptBridge"]
  wBase["Whole"] --> amb
  jrs["JobsRunsStanza"] --> cwb["CausalWrapBridge"]
  cse["CausalStanzaEntries"] --> cwb
  cpe["CausalProbeEntries"] --> cwb
  sep["Separator"] --> sfh["SeparatorFreeHold"]
  nt["NumberTable"] --> fsq["FlowSequence"]
  jrf["JobsRunsFlow"] --> fsq
```

## Conversion

目的は [root ADR 0679](adr/0679-verify-manuscript-conversion.md) の変換で、入力の読み飛ばし、二重消費、未対応記法の改変を防ぐ条件を示すことである。
名前空間は `ManuscriptConversion` で、定理は 12 個、結論は 3 個と補題は 9 個である。
結論と補題はすべて証明を書き、`sorry` は残らない。

### 定義

`Recognizer` は peg-hs が生成する認識器の一回の結果を種別と長さで表す。
入力の残りと消費した原文は `next` が同じバイト列から切り出す。
`scan` の残り回数は入力バイト数から始まり、有効な一歩で一つ減る。
`Trace` は最後まで読み切った証拠で、`Consumes` が各遷移の条件、`Refines` が成功した解析と遷移列の対応を表す。
`emit` は未知の部分とプリアンブルを、原文を値に持つ未変換の印（`mark`）で出し、対応部分を `Encoder` に渡す（[root ADR 0834](adr/0834-stop-builds-that-keep-unconverted-imports.md)）。
`lf` は改行を LF にそろえ、`escape` は印の文字列リテラルの逆斜線を足し、`unescape` と `readMark` は印の値を読み戻す。
モデルの印は文の中の印から `source` を省いた形である。
コードブロックに原文を置くブロックの印は、モデルに含めず、golem-markdown のテストで読み戻す。

```lean
import Lean

namespace ManuscriptConversion

abbrev Bytes := List UInt8

inductive Dialect where
  | gfm | zenn | latex | tikz
  deriving DecidableEq, Repr

inductive Kind where
  | paragraph | heading | items | table | code | math | figure | raw | preamble
  deriving DecidableEq, Repr

structure Piece where
  kind : Kind
  source : Bytes
  deriving DecidableEq, Repr

abbrev Parser := Dialect → Bytes → Except String (List Piece)
abbrev Encoder := Dialect → Piece → Bytes

def sourceOf (ps : List Piece) : Bytes :=
  ps.bind Piece.source

-- The newlines as LF: CRLF (13 10) and a lone CR (13).
def lf : Bytes → Bytes
  | [] => []
  | b :: r =>
    if b = 13 then
      match r with
      | [] => [10]
      | c :: r' => if c = 10 then 10 :: lf r' else 10 :: lf (c :: r')
    else b :: lf r

-- The bytes a string literal writes after a backslash: \ " ] | and LF.
def special (b : UInt8) : Bool :=
  b == 92 || b == 34 || b == 93 || b == 124 || b == 10

def escape : Bytes → Bytes
  | [] => []
  | b :: r => if special b then 92 :: b :: escape r else b :: escape r

-- The bytes of a literal up to its closing quote, and what follows it; the
-- flag says whether a backslash is before the first byte.
def unescape : Bool → Bytes → Option (Bytes × Bytes)
  | _, [] => none
  | true, b :: r => (unescape false r).map fun v => (b :: v.1, v.2)
  | false, b :: r =>
    if b = 34 then some ([], r)
    else if b = 92 then unescape true r
    else (unescape false r).map fun v => (b :: v.1, v.2)

-- [unconverted "
def markOpen : Bytes := "[unconverted \"".toUTF8.data.toList

-- ]
def markClose : Bytes := [93]

-- What is not converted is a mark that has its source as a value (root ADR 0834).
def mark (source : Bytes) : Bytes :=
  markOpen ++ (escape (lf source) ++ 34 :: markClose)

-- The value of the mark at the start of the bytes, and what follows its literal.
def readMark (s : Bytes) : Option (Bytes × Bytes) :=
  unescape false (s.drop markOpen.length)

def emit (encode : Encoder) (d : Dialect) (p : Piece) : Bytes :=
  match p.kind with
  | .raw => mark p.source
  | .preamble => mark p.source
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
| preambleOnlyInLatex | 消費条件を満たす完走列に preamble があれば方言は latex である | プリアンブルという分類を LaTeX に限る | 120 |
| conversionContract | 消費と対応の仮定の下で、未変換部分を含む成功列は入力を復元し、個数は入力長以下で、その部分を前後の変換の間に印として一度出し、印の値を読み戻すと改行をそろえた原文に等しい | 未変換部分の出力位置と内容を保証する | 172 |
| sourcePreserved | 任意の認識器と方言で、具体的な走査の原文を連結すると入力に等しい | 成功を仮定せず具体的な走査の欠落を排除する | 287 |

#### 補題

| 補題 | 命題 | 使われる先 | 行 |
| --- | --- | --- | --- |
| progress | 消費条件から残りの長さが厳密に減る | partition、scanTrace | 95 |
| partition | 完走列の原文は入力を復元し、要素数は入力長以下である | conversionContract、sourcePreserved | 105 |
| escapeReadsBack | 逆斜線を足した値と閉じる引用符を読むと、値と残りに戻る | markReadsBack | 131 |
| dropPrefix | 前の列の長さだけ落とすと後の列が残る | markReadsBack | 144 |
| markReadsBack | 印の値を読み戻すと、改行を LF にそろえた原文に等しい | conversionContract | 149 |
| rawAtOffset | 未変換の記法とプリアンブルの印は前半の出力の直後と後半の出力の直前にある | conversionContract | 158 |
| nextConsumes | 空でない入力に対する具体的な一歩は消費条件を満たす | scanTrace、sourcePreserved | 215 |
| scanTrace | 入力長以上の残り回数があれば走査は完走する | parseRefines | 255 |
| parseRefines | 具体的な解析の成功結果には完走列がある | sourcePreserved | 280 |

#### 定理の図

実線は依存先から使う側へ引く、証明項から取り出した実際の依存である。
Lean の組み込みの `propext`、`Classical.choice` と `Quot.sound` のほかに公理を使わないので、公理の subgraph は置かない。

```mermaid
flowchart TB
  progress["progress"]
  partition["partition"]
  preambleOnlyInLatex["preambleOnlyInLatex"]
  escapeReadsBack["escapeReadsBack"]
  dropPrefix["dropPrefix"]
  markReadsBack["markReadsBack"]
  rawAtOffset["rawAtOffset"]
  conversionContract["conversionContract"]
  nextConsumes["nextConsumes"]
  scanTrace["scanTrace"]
  parseRefines["parseRefines"]
  sourcePreserved["sourcePreserved"]
  progress --> partition
  progress --> scanTrace
  nextConsumes --> scanTrace
  scanTrace --> parseRefines
  parseRefines --> sourcePreserved
  nextConsumes --> sourcePreserved
  partition --> sourcePreserved
  partition --> conversionContract
  rawAtOffset --> conversionContract
  escapeReadsBack --> markReadsBack
  dropPrefix --> markReadsBack
  markReadsBack --> conversionContract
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
各段階の `run` は、候補を順に消費する `goAux` を fuel `fuel`（項目の数に 1 を足した数の二乗に 1 を足した数）で動かす。
fuel が尽きたときは `none` を返すので、fuel が尽きて `none` を返さないことは補題 `L10_go_terminates` で、いずれかの段階が結果を返すことは結論 `C1_total` で示す。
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

目的は、[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) が第一段で固定した命題を、`LineBreakingModel` の上で述べることである。
名前空間は `LineBreaking` で、承認した定理は 25 個、結論は 9 個、補題は 16 個である。
ほかに、承認した補題を使う補助の定理が 6 個ある（「補助の定理」の節）。
命題、定義と予定の依存関係は、指示者が 2026-12-15 に承認した（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md) の I1）。
承認した設計は `experiments/line-breaking-proof/approved.txt` に記録し、`check.sh` が命題と定義の変更と予定にない依存を検出する。
結論と補題はすべて証明を書き、`sorry` は残らない。
表の「行」は、定理の宣言の行である。
補題の「使われる先」は、`check.sh` の `uses` の行から取り出した実際の依存である。
実際の依存 32 本は、`approved.txt` の予定の辺と一致する。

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
| C1_total | `WellFormed` の入力では、どこかの段階が必ず結果を返す | 候補を順に消費して停止し、Haskell の `error` に達しないことを示す | 601 |
| C2_positions_ordered | 分割点列は狭義に増え、段落の終わりで終わる | 候補を順に消費することを示す | 624 |
| C3_breaks_legal | 分割点はすべて成功した段階の候補で、第一段階ではパターンの分綴で分けない | 禁止点を選ばないことを示す | 638 |
| C4_forced_kept | `WellFormed` の入力では、強制の分割はすべて分割点になる | 強制点を越えないことを示す | 645 |
| C5_normal_fits | はみ出しでない行は行長に収まり、追い出しは第四段階だけで起きる | 通常の幅制約を、はみ出しから分けて示す | 653 |
| C6_overfull_without_fitting_candidate | はみ出しの行は第四段階だけで作られ、その行の始まりから分割点までのどの候補で終えても収まらない | 合法候補のない行を通常の幅制約から分ける | 665 |
| C7_lone_box_overfull | 箱が一つだけの行が収まらなければ、その行ははみ出しである | 収まらない単独の箱を分ける | 680 |
| C8_boxes_preserved | 各行の範囲の箱をつなぐと、入力の箱の列に等しい | 入力の箱を順序どおり一度ずつ保存することを示す | 689 |
| C9_marks_and_drops_apart | 末尾の記号は分割点の罰点から作り、分割点と落とした項目は箱ではない | 分綴記号と落とす空白を元の箱と別に記録することを示す | 697 |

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
| L10_go_terminates | fuel `fuel` で `goAux` は `none` を返さない | L11 | 218 |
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
| go_ne_none_measure | fuelが `(n - m) * (n + 1) + 残りの候補の数` より多ければ `goAux` は `none` を返さない。`m` は追い出しのたびに増える下限 | L1、L6 | L10 | 155 |
| go_reaches_end | はみ出しを許す段階では節点が空にならず、段落の終わりの候補を消費するまで残りの候補にある | L5、L8 | L11 | 233 |
| go_forced | 残りの候補が `t` 以上の候補のすべてなら、`t` より前の強制の分割はどの節点の分割点列にもある | L5 | L12 | 338 |
| chain_lines_length | `ChainOK` の鎖の行の数は、終わりの節点の `lines` である | なし | L13 | 435 |
| chain_boxes_upto | 鎖の行の箱をつなぐと、段落の頭から終わりの節点の後の行の始まりまでの箱になる | L1、L2、L3 | L14 | 474 |
| run_chain | 一つの段階の結果は、その段階の `goAux` が残した、段落の終わりで分ける `ChainOK` の鎖から作る | L9 | L16 | 552 |

#### 定理の図

実線は依存先から使う側へ引く。
実線は、`check.sh` の `uses` の行から取り出した実際の依存で、補助の定理を通るものを含む。

Lean の組み込みの `propext`、`Classical.choice` と `Quot.sound` のほかに公理を使わないので、公理の subgraph は置かない。

```mermaid
flowchart TB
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
  C1["C1_total"]
  C2["C2_positions_ordered"]
  C3["C3_breaks_legal"]
  C4["C4_forced_kept"]
  C5["C5_normal_fits"]
  C6["C6_overfull_without_fitting_candidate"]
  C7["C7_lone_box_overfull"]
  C8["C8_boxes_preserved"]
  C9["C9_marks_and_drops_apart"]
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
```

## FullRoundTrip

目的は、[root ADR 0351](adr/0351-prove-parser-formatter-round-trips.md) の第 1 マイルストーンとして、`experiments/parser-fmt-proof/` 内の既存具象モジュール（`CstRender`、`Arguments`、`Eval`、`Table`）を一つの入口モジュールへ接続し、7 個の定理を `sorry` ゼロと新規公理ゼロで証明することである。
ファイルは `experiments/parser-fmt-proof/grammar/FullRoundTrip.lean`、名前空間は `FullRoundTrip` である。
結論は 7 個、補題は 0 個である。
`verify-full-round-trip.mjs` を `experiments/parser-fmt-proof/grammar/test.mjs` に組み込み、夜間検証で 7 定理のコンパイルと公理閉包を検査する。

### 定義と設計境界

- 具象関数ラッパー（`parseWithGrammar`、`renderCst`、`checkArguments`、`formatSourceExpr`、`evalSourceExpr`、`formatTableBytes`、`readCheckedTable`）はそれぞれ `PegModel.recognizeEnv`、`CstRender.render`、`ArgumentDiagnostics.check`、`GolemEval.format`、`GolemEval.eval`、`TableFormat.formatTable`、`TableFormat.checkedTableRows` に直接委譲する。
- `RenderRoundTripWitness` は `hl`（可逆描画）と `parseSound`（再パース健全性）を束ねた構造体であり、この二つだけで証明できる境界を `I1_I2_render_round_trip` のみに限定している。
- `I9_I10_table_round_trip` について、設計スケルトンの元のシグネチャには [root ADR 0354](adr/0354-remove-leading-boms-from-table-files.md) の前提 `first : canonical.head? ≠ some TableFormat.bom` が抜けており、`csv = false`、`canonical = bytes = [TableFormat.bom, TableFormat.bom]` が反例になる（`stripBOM` は先頭の連続 BOM をすべて除くのに対し、`skipFileMarker` は一つだけ除くため、整形後は `.error "G02085"`、整形前は `.ok [[[bom]]]` になることを Lean 4.7.0 で `propext` と `Quot.sound` のみで検証済み）。本モジュールでは `TableFormat.I9_checkedRowsAfterFormat` と同じ `first` 前提を明示的に追加して証明した。

#### 結論の定理

| 定理 | 命題と役割 | 依存先（定理） | 公理閉包 | 行 |
| --- | --- | --- | --- | --- |
| I1_I2_render_round_trip | `RenderRoundTripWitness` の下での CST 描画往復と再パース健全性 | なし（引数 `w.hl`, `w.parseSound`） | `propext`, `Classical.choice`, `Quot.sound` | 87 |
| I2_expr_comment_preserved | `GolemEval.format` が `withoutWhitespace` を保存する | `GolemEval.I2_expressionCommentPlacement` | `propext` | 98 |
| I3_expr_format_idempotent | `GolemEval.format` の冪等性 | `GolemEval.I3_expressionFormatIdempotent` | `propext` | 105 |
| I3_table_format_idempotent | `TableFormat.formatTable` の冪等性 | `TableFormat.tableIdempotent` | `propext`, `Classical.choice`, `Quot.sound` | 111 |
| I5_expr_eval_preserved | 同じ上限と環境の下での `GolemEval.format` 前後の評価結果一致 | `GolemEval.I5_eval_format` | `propext` | 118 |
| I6_I8_argument_diagnostics_ordered | `ArgumentDiagnostics.check` の原稿順と不足引数の宣言順 | `ArgumentDiagnostics.checkInSourceOrder`, `ArgumentDiagnostics.I8_checkedMissingInDeclarationOrder` | `propext`, `Quot.sound`, `Classical.choice` | 127 |
| I9_I10_table_round_trip | 先頭が BOM でない正当な符号化表（`root ADR 0354`）での整形前後の表読み込み一致 | `TableFormat.I9_checkedRowsAfterFormat` | `propext`, `Quot.sound` | 138 |

#### 補題

該当なし（すべて既存モジュールの証明済み定理または `RenderRoundTripWitness` フィールドへ直接接続した）。

#### 定理の図

実線は、`Lean.CollectAxioms` および宣言の定数参照から取り出した実際の依存関係である（依存先から使う側へ向ける）。
点線は、定理の引数として渡す境界仮定の `RenderRoundTripWitness` からの依存である。
Lean の組み込みの `propext`、`Classical.choice`、`Quot.sound` 以外の公理は使わず、`sorryAx` に依存する定理はない。

```mermaid
flowchart TB
  subgraph axioms["公理と境界仮定"]
    RRW["RenderRoundTripWitness (引数: hl, parseSound)"]
  end
  ext_i2["GolemEval.I2_expressionCommentPlacement"]
  ext_i3e["GolemEval.I3_expressionFormatIdempotent"]
  ext_i3t["TableFormat.tableIdempotent"]
  ext_i5["GolemEval.I5_eval_format"]
  ext_i6["ArgumentDiagnostics.checkInSourceOrder"]
  ext_i8["ArgumentDiagnostics.I8_checkedMissingInDeclarationOrder"]
  ext_i9["TableFormat.I9_checkedRowsAfterFormat"]
  i12["I1_I2_render_round_trip"]
  i2e["I2_expr_comment_preserved"]
  i3e["I3_expr_format_idempotent"]
  i3t["I3_table_format_idempotent"]
  i5["I5_expr_eval_preserved"]
  i68["I6_I8_argument_diagnostics_ordered"]
  i910["I9_I10_table_round_trip"]
  RRW -.-> i12
  ext_i2 --> i2e
  ext_i3e --> i3e
  ext_i3t --> i3t
  ext_i5 --> i5
  ext_i6 --> i68
  ext_i8 --> i68
  ext_i9 --> i910
```

## CaptionBreakBridge

目的は [root ADR 0352](adr/0352-prove-pagination-in-lean.md) の不変条件 1 と 2 について、Haskell の `Golem.Layout.KnuthPlass.breakParagraph` の仕様を表す `HsBreakSpec` を、`Pagination.lean` の `GolemPagination.captionCompared` へ橋渡しすることである。
定理は 8 個で、結論は 6 個、補題は 2 個である。
`hsPass_eq` は `funext` 経由で `Quot.sound` を使い、`I1_hs_breaks_match_history`、`I1_hs_compared_total`、`I2_hs_caption_diagnostic_bridge`、`I2_hs_caption_figure_bridge` は `Pagination.lean` の各定理経由で `propext`、`Classical.choice`、`Quot.sound` を使う。

### 結論の定理

- `hsPass_eq`（76 行）: `spec.step` と `spec.pick` で駆動する 1 パス `hsPass` が `captionPass` と一致することを示す（不変条件 1 のパス単位の対応）。
- `I1_hs_breaks_match_history`（91 行）: `spec.run` が返した分割結果が `captionCompared` および最終分割位置を含む履歴全体と一致し、元の箱を順序通りに `node.lineCount` 行へ組めることを示す（不変条件 1）。
- `I1_hs_breaks_deterministic`（108 行）: 等しい引数と項目列に対して `spec.run` が等しい結果を返すことを示す（不変条件 1）。
- `I1_hs_compared_total`（115 行）: 強制改行ペナルティで終わる項目列で `spec.run` が必ず `some (pass, node)` を返すことを示す（不変条件 1）。
- `I2_hs_caption_diagnostic_bridge`（125 行）: `spec.run` の分割結果が組む行数で、空きグリッド行数の超過と診断 G07038 が同値になることを示す（不変条件 2）。
- `I2_hs_caption_figure_bridge`（140 行）: キャプションのグリッド行数が容量以上なら `fitCaptionedFigure` が `none`（G07038）、未満なら残りの高さに収まる図の奥行きを返すことを示す（不変条件 2）。

### 補題

| 名前 | 役割 | 使われる先 | 行 | 公理閉包 |
| --- | --- | --- | --- | --- |
| `hsScanFuel_eq` | fuel 付き走査が `captionScanFuel` と一致する | `hsPass_eq` | 64 | なし |
| `hsRun_eq_compared` | `spec.run` が `captionCompared` と一致する | `I1_hs_breaks_match_history`, `I1_hs_compared_total`, `I2_hs_caption_diagnostic_bridge`, `I2_hs_caption_figure_bridge` | 83 | なし |

### 定理の図

凡例: 点線は公理を最初に持ち込む定理への依存、実線は定理間の直接の参照を表す。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    a_prop["propext"]
    a_choice["Classical.choice"]
    a_quot["Quot.sound"]
  end
  scan["hsScanFuel_eq"]
  run["hsRun_eq_compared"]
  pass["hsPass_eq"]
  det["I1_hs_breaks_deterministic"]
  hist["I1_hs_breaks_match_history"]
  tot["I1_hs_compared_total"]
  diag["I2_hs_caption_diagnostic_bridge"]
  fig["I2_hs_caption_figure_bridge"]
  scan --> pass
  a_quot -.-> pass
  run --> hist
  run --> tot
  run --> diag
  run --> fig
  a_prop -.-> hist
  a_choice -.-> hist
  a_quot -.-> hist
  a_prop -.-> tot
  a_choice -.-> tot
  a_quot -.-> tot
  a_prop -.-> diag
  a_choice -.-> diag
  a_quot -.-> diag
  a_prop -.-> fig
  a_choice -.-> fig
  a_quot -.-> fig
```

## AlloyManuscriptBridge

目的は [root ADR 0352](adr/0352-prove-pagination-in-lean.md) の不変条件 3、4、5 について、`Pagination.lean` の転写済み Alloy 命題（`GolemPagination.Alloy`）と `Whole.lean` の原稿状態遷移モデル（`WholePagination`）を `ColumnRefinement` を介して橋渡しすることである。
定理は 8 個で、すべて結論の定理である（モジュール内での相互参照はない）。
全定理が `Pagination.lean` または `Whole.lean` の既存定理を経由して `propext`、`Classical.choice`、`Quot.sound` に依存し、`sorryAx` は使わない。

### 結論の定理

- `refinement_input_bounds`（36 行）: `ref.valid_input` が返す `AlloyInput` が `1 ≤ cap` と `used ≤ cap` を満たすことを示す（不変条件 3）。
- `I3_manuscript_figure_order_bridge`（45 行）: 正の容量の下で `alloyConflict inp alloyFigure alloyOrder = false` を示す（不変条件 3）。
- `I3_manuscript_recto_kept_bridge`（53 行）: 奇数ページ指定見出しが `Alloy.I3_rectoKept` を満たすことを示す（不変条件 3）。
- `I2_manuscript_tall_figure_distinguished`（69 行）: 縮小前の反例 `Alloy.I2_tallFigure` と縮小後の `fitCaptionedFigure` による収まりを対比して示す（不変条件 2 と 3）。
- `I3_manuscript_keep_none_bridge`（87 行）: `alloyKeepsFact` を満たす保持指定に対して `Alloy.I3_keepNone` を接続する（不変条件 3）。
- `I3_manuscript_need_bridge`（101 行）: `Alloy.I3_needSpaceNone` と `Alloy.I3_needMoreNone` を同時に接続する（不変条件 3）。
- `I4_manuscript_placeAll_terminates`（120 行）: 有限の `fs` に対して `closePage env (placeAll env st fs)` が結果を持つことを示す（不変条件 4）。
- `I5_manuscript_text_preserved`（128 行）: `closePage env (placeAll env st fs)` の出力テキストが `text st ++ sourceText fs` に一致することを示す（不変条件 5）。

### 補題

モジュール内にほかの定理から参照される補題はない。

### 定理の図

凡例: 点線は公理を最初に持ち込む定理への依存を表す。
モジュール内の定理間の実線参照はない。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    a_prop["propext"]
    a_choice["Classical.choice"]
    a_quot["Quot.sound"]
  end
  b["refinement_input_bounds"]
  fo["I3_manuscript_figure_order_bridge"]
  rk["I3_manuscript_recto_kept_bridge"]
  tf["I2_manuscript_tall_figure_distinguished"]
  kn["I3_manuscript_keep_none_bridge"]
  nb["I3_manuscript_need_bridge"]
  tm["I4_manuscript_placeAll_terminates"]
  tp["I5_manuscript_text_preserved"]
  a_prop -.-> b
  a_choice -.-> b
  a_quot -.-> b
  a_prop -.-> fo
  a_choice -.-> fo
  a_quot -.-> fo
  a_prop -.-> rk
  a_choice -.-> rk
  a_quot -.-> rk
  a_prop -.-> tf
  a_choice -.-> tf
  a_quot -.-> tf
  a_prop -.-> kn
  a_choice -.-> kn
  a_quot -.-> kn
  a_prop -.-> nb
  a_choice -.-> nb
  a_quot -.-> nb
  a_prop -.-> tm
  a_choice -.-> tm
  a_quot -.-> tm
  a_prop -.-> tp
  a_choice -.-> tp
  a_quot -.-> tp
```

## CausalWrapBridge

目的は [root ADR 0352](adr/0352-prove-pagination-in-lean.md) の不変条件 3 と 5 について、`JobsRunsStanza`（連の結合と `CA` 保存）、`CausalStanzaEntries`（連と受理処理の回り込み安全性）、`CausalProbeEntries`（探索処理の回り込み安全性）を `CausalWrapSpec` で統合することである。
定理は 5 個で、結論は 1 個、補題は 4 個である。
全定理が `propext`、`Classical.choice`、`Quot.sound` の範囲にあり、`sorryAx` は使わない。

### 結論の定理

- `I3_I5_causal_wrap_bridge`（94 行）: `spec.cursor` からの `stanzaEntriesSafe` と `probeEntriesSafe`、および連結合後のフロー列に対する `Joined` と `CA` を同時に示す（不変条件 3 と 5）。

### 補題

| 名前 | 役割 | 使われる先 | 行 | 公理閉包 |
| --- | --- | --- | --- | --- |
| `spec_cursor_ready` | `beginWrap` 直後の `spec.cursor` が `WrapReady` を満たす | `I3_causal_wrap_stanza_safe`, `I3_causal_wrap_probe_safe` | 45 | `propext`, `Classical.choice`, `Quot.sound` |
| `I3_causal_wrap_stanza_safe` | 再帰的な連と受理の入口が `WrapReady` を保つ | `I3_I5_causal_wrap_bridge` | 52 | `propext`, `Classical.choice`, `Quot.sound` |
| `I3_causal_wrap_probe_safe` | 探索と探索鎖の入口が `WrapReady` を保つ | `I3_I5_causal_wrap_bridge` | 63 | `propext`, `Classical.choice`, `Quot.sound` |
| `I5_stanza_join_keeps_wrapped` | 継続行の連結合が `Joined` と `CA` を保つ | `I3_I5_causal_wrap_bridge` | 75 | `propext`, `Classical.choice`, `Quot.sound` |

### 定理の図

凡例: 点線は公理を最初に持ち込む定理への依存、実線は定理間の直接の参照を表す。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    a_prop["propext"]
    a_choice["Classical.choice"]
    a_quot["Quot.sound"]
  end
  cr["spec_cursor_ready"]
  ss["I3_causal_wrap_stanza_safe"]
  ps["I3_causal_wrap_probe_safe"]
  sj["I5_stanza_join_keeps_wrapped"]
  br["I3_I5_causal_wrap_bridge"]
  a_prop -.-> cr
  a_choice -.-> cr
  a_quot -.-> cr
  a_prop -.-> sj
  a_choice -.-> sj
  a_quot -.-> sj
  cr --> ss
  cr --> ps
  ss --> br
  ps --> br
  sj --> br
```

## SeparatorFreeHold

目的は [root ADR 0352](adr/0352-prove-pagination-in-lean.md) の不変条件 3 と 5 について、`Separator.lean` の分割保持の定理と `settleHolds` および `settleNeed` の性質を、自由配置向けの境界構造体 `FreeHoldSpec` を介して接続することである。
`free_hold_uniq_of_chain` と `I3_free_separator_hold_no_error` の 4 箇所の `Separator.slotIds` は明示修飾し、`WholePagination.slotIds`（`Whole.lean:1431`）との衝突を防いで `WholePagination.Separator.slotIds`（`Separator.lean:999`）へ解決させる。
定理は 7 個で、すべて結論の定理である（モジュール内での相互参照はない）。
`I5_free_separator_post_preserves_pages` は公理に依存せず、残りの 6 個は `propext`、`Classical.choice`、`Quot.sound` の範囲にあり、`sorryAx` は使わない。

### 結論の定理

- `I3_hold_need_settled_fits`（47 行）: すべての単位が `inHold u = true` を満たす保持区間で、`settleHolds` 後に残るすべての `needLines` 要求が `capacity` に収まることを示す（不変条件 3）。
- `settleNeed_fits`（102 行）: 保持区間内の単一の `needLines` 要求が `settleNeed` によって除去されるか、`pos + k ≤ capacity` を満たして残ることを示す（不変条件 3）。
- `I3_free_separator_hold_together`（114 行）: `Separator.I3_separator_chain_together` を `spec.freeEnv` に適用し、可視区切り連鎖と後続段落の先頭行が `TogetherAll` を保つことを示す（不変条件 3）。
- `I3_free_separator_hold_one_column`（138 行）: `Separator.I3_separator_chain_one_column` を `spec.freeEnv` に適用し、区切り連鎖と後続段落の先頭行が同一段に配置されることを示す（不変条件 3）。
- `free_hold_uniq_of_chain`（164 行）: `Separator.once_of_uniq` を用い、元の識別子の一意性と未収録スロットの除外から各識別子の段一意性を示す（不変条件 3）。
- `I3_free_separator_hold_no_error`（178 行）: `Separator.I3_separator_chain_no_error` を `spec.freeEnv` に適用し、自由配置でも G07134 診断が発生しないことを示す（不変条件 3）。
- `I5_free_separator_post_preserves_pages`（210 行）: `Separator.I5_separator_post_keeps_pages` により、後処理がページ出力を変えず診断の追記のみを行うことを示す（不変条件 5）。

### 補題

モジュール内にほかの定理から参照される補題はない。

### 定理の図

凡例: 点線は公理を最初に持ち込む定理への依存を表す。
モジュール内の定理間の実線参照はなく、`I5_free_separator_post_preserves_pages` は公理に依存しない。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    a_prop["propext"]
    a_choice["Classical.choice"]
    a_quot["Quot.sound"]
  end
  nf["I3_hold_need_settled_fits"]
  sn["settleNeed_fits"]
  tg["I3_free_separator_hold_together"]
  oc["I3_free_separator_hold_one_column"]
  uq["free_hold_uniq_of_chain"]
  ne["I3_free_separator_hold_no_error"]
  pp["I5_free_separator_post_preserves_pages"]
  a_prop -.-> nf
  a_choice -.-> nf
  a_quot -.-> nf
  a_prop -.-> sn
  a_choice -.-> sn
  a_quot -.-> sn
  a_prop -.-> tg
  a_choice -.-> tg
  a_quot -.-> tg
  a_prop -.-> oc
  a_choice -.-> oc
  a_quot -.-> oc
  a_prop -.-> uq
  a_choice -.-> uq
  a_quot -.-> uq
  a_prop -.-> ne
  a_choice -.-> ne
  a_quot -.-> ne
```

## FlowSequence

目的は、本体が流れを集める `Data.Sequence` の列（[root ADR 0882](adr/0882-accumulate-the-flow-in-a-sequence.md)）と、ほかのモジュールがモデルに使うリストが、同じ流れを与えることを示すことである。
定理は 11 個で、結論は 4 個、補題は 7 個である。
`sorry` は残らない。

### 定義と前提

構造体 `Sequence`（18 行）は、`Seq.empty`、`Seq.|>`、`Seq.viewr` と `toList` にあたる操作と、その性質を三つ持つ。
性質は、空の列の `toList` が空のリストであること、`push` が最後に一つ足すこと、`viewr` がリストの `unsnoc` と同じ分けかたをすることである。
これは containers の `Data.Sequence` についての前提で、大域の公理ではなく定理の引数で受け取る。
`reversed`（39 行）は、逆順のリストがこの性質を満たすことを示す実例である。
`append`（54 行）は本体の `|<>`、`step`（77 行）は `numberText` の `flow'`、`spaceBefore`（123 行）は `numberTable` の前のアキ、`numbered`（175 行）は単位の列の畳み込みを、列の上に書き写す。

### 結論の定理

- `root_adr0352_i5_append_toList`（57 行）: `|<>` の結果の `toList` は、元の列の `toList` の後ろに足したリストをつないだものである。
- `root_adr0352_i5_step_toList`（91 行）: `numberText` の一回の呼び出しの結果は、どの分岐でも `NumberTextDispatch.step` と一致する。
- `root_adr0352_i5_space_toList`（152 行）: 表の前のアキは `NumberTable.spaceBefore` と一致する。
- `root_adr0352_i5_numbered_toList`（196 行）: 空の列から単位の流れを足した結果の `toList` は、`JobsRunsFlow.emitFlows` の流れと一致する。

### 補題

| 名前 | 役割 | 使われる先 | 行 | 公理閉包 |
| --- | --- | --- | --- | --- |
| `unsnoc_reverse` | 逆順のリストの `viewr` が `unsnoc` と一致する | `reversed`（定義） | 30 | `propext` |
| `viewr_none` | 空の列の `viewr` を `unsnoc` へ移す | `root_adr0352_i5_step_toList`、`root_adr0352_i5_space_toList` | 67 | なし |
| `viewr_some` | 空でない列の `viewr` を `unsnoc` へ移す | `root_adr0352_i5_step_toList`、`root_adr0352_i5_space_toList` | 70 | なし |
| `unsnoc_none` | `unsnoc` が値を返さないリストは空である | `unsnoc_some`、`root_adr0352_i5_space_toList` | 133 | なし |
| `unsnoc_some` | `unsnoc` の結果をつなぐと元のリストに戻る | `root_adr0352_i5_space_toList` | 139 | なし |
| `reverse_snoc` | 最後の要素は逆順のリストの先頭になる | `root_adr0352_i5_space_toList` | 147 | `propext` |
| `numbered_from` | 任意の列から始めた畳み込みの結果 | `root_adr0352_i5_numbered_toList` | 179 | `propext` |

### 定理の図

凡例: 点線は公理を最初に持ち込む定理への依存、実線は定理間の直接の参照を表す。
`unsnoc_reverse` は定義 `reversed` だけが使うので、ほかの定理への線はない。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    a_prop["propext"]
    a_choice["Classical.choice"]
    a_quot["Quot.sound"]
  end
  ur["unsnoc_reverse"]
  vn["viewr_none"]
  vs["viewr_some"]
  un["unsnoc_none"]
  us["unsnoc_some"]
  rs["reverse_snoc"]
  nf["numbered_from"]
  ap["root_adr0352_i5_append_toList"]
  st["root_adr0352_i5_step_toList"]
  sp["root_adr0352_i5_space_toList"]
  nu["root_adr0352_i5_numbered_toList"]
  a_prop -.-> ur
  a_prop -.-> rs
  a_prop -.-> ap
  a_choice -.-> st
  a_quot -.-> st
  ap --> st
  vn --> st
  vs --> st
  un --> us
  vn --> sp
  vs --> sp
  un --> sp
  us --> sp
  rs --> sp
  ap --> nf
  nf --> nu
```

## `sorry` の位置と感染

`experiments/line-breaking-proof/check.sh --complete` と `experiments/pagination-proof/check.sh`（および `#print axioms` 検査）の出力から、行分割の三つのモジュール、原稿変換の `Conversion`、ページ分割の橋渡しの四つのモジュール（`CaptionBreakBridge`、`AlloyManuscriptBridge`、`CausalWrapBridge`、`SeparatorFreeHold`）と `FlowSequence` に `sorry`、`admit` と `sorryAx` はなく、`sorryAx` に依存する定理もない。
承認した行分割の 25 個の定理、原稿変換の 9 個の定理、`FullRoundTrip` の 7 個の定理、ページ分割の橋渡しの 28 個の定理、`FlowSequence` の 11 個の定理の公理の閉包は、Lean の `propext`、`Classical.choice` と `Quot.sound` の範囲にある。
`experiments/parser-fmt-proof/grammar/FullRoundTrip.lean` の 7 個の定理についても、Lean 4.7.0 でのコンパイルと `CollectAxioms.collect` による抽出で `sorry`、`admit`、`sorryAx` が 0 件であり、公理の閉包が `propext`、`Classical.choice`、`Quot.sound` の範囲にあることを確かめた。

## 未確認の範囲

原稿変換では、認識器による種別と UTF-8 境界の選択、実際の Haskell とこのモデルの対応（[root ADR 0679](adr/0679-verify-manuscript-conversion.md) の四つの入力種別の照合テストで確認する範囲）、対応構文の意味保存はこの型検査からは導けない。
行分割では、Haskell の `breakParagraph` とモデルの対応はこの型検査からは導けない。
対応は書き写しによるもので、`root_adr0670_a1_model`（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md)）が `experiments/line-breaking-proof/model-cases.txt` の段落（空段落、行長ちょうど、禁則、強制の分割、単独の長い箱）で実装とモデルの分割点と段階を比べるだけである。
モデルに含めない部分（突き出し、箱の端、字幅の伸縮、同点の選び方）を使う入力には、結論は及ばない。
`FullRoundTrip`（[root ADR 0351](adr/0351-prove-parser-formatter-round-trips.md) 第 1 マイルストーン）は既存具象モジュールへの接続を証明した段階であり、未 Lean 化の Haskell 側処理（`golem fmt` 本体の全原稿整形、CST コメント射影、全診断のソース位置、`RenderRoundTripWitness` の `Golem.hpeg` 全体に対する具象構成）および I10 の単独 CR 修復の入口接続は次マイルストーンの課題である。
`FlowSequence` では、containers の `Data.Sequence` が構造体 `Sequence` の性質を満たすことは証明せず、ライブラリの仕様として仮定する。
