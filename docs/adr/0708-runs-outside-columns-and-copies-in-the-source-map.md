# ADR 0708: 対応表の段の外の run と、もう一度描いた run の役割を決める

Status: accepted-pending

## 文脈

[root ADR 0663](0663-layout-source-map.md) は、`layout-map.json` の run の型を `Run = {id: Nat, page: Nat, column: Nat, lineId: Nat | null, rect: Rect, …}` と書いた（0663 の 90 行目）。
`column` は自然数で、段に属さない run を考えていない。
しかし、柱、ノンブル、傍注、テキストフレームの行は、どの段にも属さない。

0663 は、run の役割を `body`、`ruby`、`copy`、`generated` のどれかとする（同 42 行目）が、どれがどの役割になるかは書いていない。
「再掲」という語は、起点にしない run を並べた 59 行目に一度だけ出て、定義が無い。

0663 の実装（PR #1579）は、この二点を実装の側で決めた。
この ADR は、その決定を 0663 の修正として記録する。

## 調査した事項

- `column` は、段の添字が無い run で `null` になる（[`LayoutMap.hs` の 84 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-driver/src/Golem/Driver/LayoutMap.hs#L84)）。段の添字が無い行は、ページの run の並びの最後に置く（[`Draw.hs` の 2789〜2790 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2789-L2790)）。
- 役割は [`Draw.hs` の 2805〜2810 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2805-L2810) で決まる。柱とノンブルは `generated`、ルビと圏点は `ruby`、もう一度描いたものと目次の行は `copy`、原稿の出典が無いものは `generated`、それ以外は `body` である。
- もう一度描いたものの印（`lrCopy`）が立つのは、表の見出し行を後のページにもう一度描くときだけである（同 2072 行目）。
- 仕様書は、段の外の run の `column` を `null` とし（docs/specifications.md の 8298 行目）、表の見出し行の再描画と目次の行を `copy` とする（同 8299 行目）。
- `column` が `null` の run と、`copy` の run を直接に確かめるテストは無い。`modules/golem-cli/test/LayoutMapSpec.hs` の検査（306〜327 行目）は `null` を受け付けるだけである。

## 実装すること

### 段の外の run

`column` の型を `Nat | null` に改める。
段に属さない run（柱、ノンブル、傍注、テキストフレームの行）は `null` とする。
ページの run の並びでは、段に属す run の後に、段に属さない run を置く。

### 役割

run の役割を、次の表で決める。
上の行から順に当てはめ、最初に当たった役割にする。

| run | 役割 |
| --- | --- |
| 柱、ノンブル | `generated` |
| ルビの読み、圏点 | `ruby` |
| 表の見出し行を後のページにもう一度描いたもの、目次の行 | `copy` |
| 原稿の出典を持たないもの | `generated` |
| それ以外 | `body` |

0663 の 46 行目の「繰り返す見出し」と、59 行目と 135 行目の「再掲」は、この表の `copy` を指す。
繰り返す見出しの run は、0663 の 46 行目のとおり、元の run と同じ範囲を別の id で指す。
`copy` の run は、原稿の位置を持つが、段の最初の run（`firstRunByColumn`）にも、位置の起点（`starts` と `pageStart`）にもしない。

## 実装しないこと

- テキストフレームの行に、フレームの中での段の番号を付けること。
- 役割を増やすこと。

## 型とデータ構造

```text
Run = {id: Nat, page: Nat, column: Nat | null, lineId: Nat | null, rect: Rect,
       role: body | ruby | copy | generated, …}
```

`…` の欄は 0663 のとおりである。

## 不変条件

- I1: 柱、ノンブル、傍注、テキストフレームの行の run は、`column` が `null` で、ほかの run は `column` が自然数である。
- I2: 各ページで、`column` が `null` の run は、`column` が自然数の run より後に並ぶ。
- I3: 表の見出し行を二ページ目以降にもう一度描いた run と、目次の行の run は `copy` で、`copy` の run の id は `firstRunByColumn` に現れず、`starts` と `pageStart` は `copy` の run の位置を指さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 柱とノンブルのある一ページ | 柱とノンブルの `column` は `null`、本文は自然数 | I1, I2 |
| 段の無い傍注 | `column` は `null` | I1 |
| 二ページにまたがる表 | 二ページ目の見出し行は `copy` | I3 |
| 目次のある本 | 目次の行は `copy`、起点に出ない | I3 |

## 受けいれ条件

- A1: 仕様書の `layout-map.json` の節が、この ADR へのリンクとともに、上の型と表を書いている。

## テスト設計

`LayoutMapSpec.hs` に `root_adr0708_i1_i2_outside_columns` と `root_adr0708_i3_copies` を足す。
I3 は、二ページにまたがる表と目次を持つ原稿を組み、`copy` の run の id が `firstRunByColumn` に無く、`starts` と `pageStart` が `copy` の run の位置を指さないことを確かめる。
A1 は、仕様書の差分で確かめる。

## トレードオフ

`column` を省くのではなく `null` にすると、読む側は欄の有無を確かめずに済むが、型が自然数だけではなくなる。
目次の行を `copy` にすると、目次から本文へは飛べるが、目次の行そのものを原稿の起点として引けない。

## 参考文献

- [root ADR 0663](0663-layout-source-map.md)
