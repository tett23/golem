# Markdown と TeX の原稿変換の Lean 依存関係

- 調べたコミットは `13acde28325dbef6dd5eee5c1cbf37f41bff2909` で、次の骨組みは未コミットである。
- Lean は 4.7.0 を使った。
- 範囲は 設計レビュー用の `experiments/manuscript-conversion-proof/Conversion.lean`（未収録） の名前付き定理とその前提である。
- 更新日は 2026-12-13 である。

## 公理の一覧

恒久的に追加する公理はない。
`Consumes` と `Refines` は一般化した定理の引数で、具体的な走査については別途証明する。

| 公理 | 概要 | なぜ必要か | 由来 | 依存する定理の数 |
| --- | --- | --- | --- | --- |
| `sorryAx` | 任意の型の項を仮定する | 承認を待つ証明の仮置きに限る | Lean の組み込み | 9 |

## モジュールの依存図

対象は一モジュールである。
点線は型検査した骨組みから検出した公理依存を表す。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    hole["sorryAx"]
  end
  hole -.-> module1["Conversion (sorry)"]
  classDef sorry fill:#fde2e2,stroke:#c0392b,color:#7b1d1d
  class module1 sorry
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

## `sorry` の位置と感染

Lean の環境で 9 個すべての公理の閉包に `sorryAx` があり、いずれも直接である。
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
証明の完成、認識器による種別と UTF-8 境界の選択、実際の Haskell とこのモデルの対応、対応構文の意味保存はこの型検査からは導けない。
