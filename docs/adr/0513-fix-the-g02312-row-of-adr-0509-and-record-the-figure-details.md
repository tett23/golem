# ADR 0513: 0509 の G02312 の数の食い違いを直し、実装で決めた図版の細部を記録する

Status: accepted-pending

## 文脈

[root ADR 0509](0509-details-of-figure-extent-and-captions.md) は、両立しない二つの引数の組ごとに、G02312 を一つずつ出すと決めた。
組は、`split` と、`wrap`、`rotate`、`spread`、`extent` のどれかの組と、`spread` か `extent` と、`wrap`、`rotate`、`width` のどれかの組である。
ところが、0509 の I6 の境界の表は、`split=2 spread=true wrap=start` に G02312 が二つ出ると書く。
本文の定義では、この入力の組は `split` と `spread`、`split` と `wrap`、`spread` と `wrap` の三つなので、G02312 は三つ出る。

0509 の実装（PR #1395）は、この食い違いのために、`extent` と `spread` の実装に進めなかった。
同じ実装で、0509 が書いていない細部を、実装者が仮に決めた。
メンテナーは、2026-12-03 に、本文を正とし、仮に決めた細部をそのまま採ると決めた。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。

- 0509 の本文は、G02312 を組ごとに一つずつ出すと書く（0509 の「diagnostic」の節の表の後の段落）。
- 0509 の I6 の境界の表の `split=2 spread=true wrap=start` の行は、G02312 が二つと書く。
- 0509 の実装者は、次の細部を仮に決めて実装した（PR #1395 の報告）。
  - `side` のキャプションの一行目は、画像の始まりの辺が載る格子の線に置いた。
  - G02312 の位置は、組の二つの引数のうち、後に書いたほうとした。
    値によらず、二つを書いたことで組になるとした。
  - `caption-gap` の `zw` は、版面の文字の大きさを一字とした。
- 仕様書は、`zw` を版面の文字の大きさ（`[page.grid]` の `font-size`）の一字と書く（`docs/specifications.md` の「寸法」の節）。
  - HTML の題の `span` は、[root ADR 0506](0506-caption-and-sidenote-paragraphs-in-html-and-epub.md) がまだ実装されていなかったので、`figcaption` の直下に置いた。

## 実装すること

- 0509 の本文を正とする。
  `split=2 spread=true wrap=start` は、G02312 を三つ出す。
- 次の細部を、0509 の決定に加える。
  - `side` のキャプションの一行目は、画像の始まりの辺（横組みで上の辺、縦組みで右の辺）が載る格子の線に置く。
  - G02312 の位置は、組の二つの引数のうち、原稿で後に書いた引数とする。
    二つの引数を書けば、値によらず組とする。
  - `caption-gap` の `zw` は、仕様書のほかの寸法と同じく、版面の文字の大きさを一字とする。
  - HTML の題の `span` は、0509 のとおり、0506 のキャプションの段落の要素の中に置く。
    0506 の実装がまだ main に無い間だけ、`figcaption` の直下に置いてよい。
    0506 を実装したら、0509 のとおりに移す。
- 仕様書の図版の節に、上の細部を書く。

### ステータスの記録

採択したら、[root ADR 0509](0509-details-of-figure-extent-and-captions.md) のステータスを、`accepted-pending` から次にする。

```text
superseded-pending [{"part":"不変条件の I6 の境界の表の split=2 spread=true wrap=start の行","by":["docs/adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md"],"kind":"replace"},{"part":"実装すること","by":["docs/adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md"],"kind":"supplement"},{"part":"テスト設計","by":["docs/adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md"],"kind":"supplement"}]
```

## 実装しないこと

- 0509 のほかの決定を変えること。
  HTML の題の `span` の置き場所は、0506 の実装までの間の扱いを足すだけで、0509 の決定は変えない。

## 不変条件

- I1: 一つの図版に両立しない組が k 個あれば、G02312 はちょうど k 個出る。
- I2: G02312 の位置は、組の二つの引数のうち原稿で後に書いた引数の位置である。
- I3: `side` のキャプションの一行目は、画像の始まりの辺が載る格子の線にある。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `split=2 spread=true` | G02312 が一つ、位置は `spread` | I1, I2 |
| `split=2 spread=true wrap=start` | G02312 が三つ | I1 |
| `spread=true split=2` | G02312 が一つ、位置は `split` | I2 |
| 横組みの `side` のキャプションの図版 | キャプションの一行目が画像の上の辺の格子の線 | I3 |
| 縦組みの `side` のキャプションの図版 | キャプションの一行目が画像の右の辺の格子の線 | I3 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

0509 の実装のテストに、`root ADR 0513 I1` から `I3` を名前に入れたテストを足す。
0509 の I6 のテストのうち、`split=2 spread=true wrap=start` の行は、`root ADR 0513 I1` の名前で三つを確かめる形に置き換える。

## トレードオフ

なし。
本文と表の食い違いを、本文に合わせて直すだけである。

## 参考文献

- [root ADR 0506](0506-caption-and-sidenote-paragraphs-in-html-and-epub.md)
- [root ADR 0509](0509-details-of-figure-extent-and-captions.md)
