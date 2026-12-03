# ADR 0524: `spread` の誤った値に専用のコードを与え、G02087 の二つの原因を分ける

Status: accepted-pending

## 文脈

[root ADR 0509](0509-details-of-figure-extent-and-captions.md) は、`@figure` に真偽値の引数 `spread`（既定は `false`）を足すと決めた。
しかし、`spread=yes` のように真偽値でない値を書いたときの diagnostic を、0509 も [root ADR 0513](0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md) も決めていない。
0509 の実装の途中で、このことが分かった。

同じ `@figure` の真偽値の引数 `rotate` は、値の誤りに G02087 を使う。
G02087 は、`rotate=true` と `wrap` を両方書いたときにも使われ、二つの原因を一つのコードで表している。
Golem は、原因ごとに一つのコードを使う（`docs/specifications.md` の「一つのコードに一つの原因」、431 行）。
G02087 を `spread` にも流用すると、一つのコードの原因が三つになる。

メンテナーは、2026-12-03 に、`spread` の誤った値に新しいコードを足すと決めた。
この ADR は、あわせて G02087 の二つの原因を分ける。

## 調査した事項

origin/main（[bd177d1](https://github.com/tett23/golem/commit/bd177d1b210913180efb866a6df27249a458a529)）で、次のことを確かめた。

- 評価は、`rotate` が `true` でも `false` でもないとき、G02087 を出す（[Block.hs#L1810-L1816](https://github.com/tett23/golem/blob/bd177d1b210913180efb866a6df27249a458a529/modules/golem-eval/src/Golem/Eval/File/Block.hs#L1810-L1816)）。
- 評価は、`rotate=true` と `wrap` を両方書いたときも、G02087 を出す（[Block.hs#L1721-L1730](https://github.com/tett23/golem/blob/bd177d1b210913180efb866a6df27249a458a529/modules/golem-eval/src/Golem/Eval/File/Block.hs#L1721-L1730)）。
  この二つは、[golem-driver ADR 0034](../golem-driver/adr/0034-fit-figures-to-column.md) の「図版を回して置く」の「書き方」が決めた。
- `wrap` の値の誤り（G02030）と `rotate` の値の誤り（G02087）は、一つの `case` で調べられ、`wrap` が誤っていると `rotate` の誤りを出さない（[Block.hs#L1803-L1818](https://github.com/tett23/golem/blob/bd177d1b210913180efb866a6df27249a458a529/modules/golem-eval/src/Golem/Eval/File/Block.hs#L1803-L1818)）。
- `docs/diagnostics.md` の G02087 の節は、二つの原因とメッセージを並べている（4224 行から）。
- 0509 の「diagnostic」の節は G02305 から G02313 を予約した。
  G02314 は、`docs/diagnostics.md` にも `docs/specifications.md` にも無い（`rg -n 'G02314' docs modules` の出力が空）。
- 0509 の G02312 は「両立しない二つの引数を一つの図版に書いた」を原因とし、メッセージに組の二つの名前を書く。
  その組には、`rotate` と `wrap` の組は入っていない。

## 実装すること

### `spread` の値の誤り

- `spread` の値が `true` でも `false` でもないとき、G02314（エラー）を出す。
  メッセージは `spread は true か false です: <値>` とし、位置は `@figure` のブロックとする。
- G02314 を出した図版は、置かない（`rotate` の値の誤りと同じ扱い）。

### G02087 を分ける

- G02087 の原因を、「`rotate` の値が `true` でも `false` でもない」の一つにする。
  メッセージは今と同じ `rotate は true か false です: <値>` とする。
- `rotate=true` と `wrap` を両方書いたときは、G02087 ではなく、0509 の G02312 を出す。
  0509 の両立しない組に、`rotate` と `wrap` の組を足す。
  メッセージは、0509 のとおり組の二つの名前を書く。
- `rotate=false` と `wrap` は、今と同じく両立する。

### 値の誤りをすべて出す

- `wrap`（G02030）、`rotate`（G02087）、`spread`（G02314）の値の誤りは、引数ごとに調べ、誤った引数のそれぞれに一つずつ出す。
  一つの誤りで、ほかの引数の誤りを隠さない。
- 値の誤りがある図版では、両立しない組の検査（G02312）をしない。
  誤った値の引数は、真偽値か位置として読めないので、組を決められないためである。

### 文書

- `docs/diagnostics.md` に G02314 の節を足し、G02087 の節から `rotate` と `wrap` の組の原因とメッセージを除き、G02312 の節（0509 の実装で足すもの）に `rotate` と `wrap` の組を足す。
- `docs/specifications.md` の `@figure` の節と、使い手のマニュアルの付録の `@figure` の引数とエラーの一覧を、同じく直す。

### ステータスの記録

採択したら、次の二つのステータスに、今の要素を残したまま要素を足す。

[root ADR 0509](0509-details-of-figure-extent-and-captions.md) には、次の要素を足し、`superseded-pending` のままとする。

```text
{"part":"diagnostic","by":["docs/adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md"],"kind":"supplement"}
```

[golem-driver ADR 0034](../golem-driver/adr/0034-fit-figures-to-column.md) には、次の要素を足し、`superseded` のままとする。

```text
{"part":"図版を回して置く の 書き方 の 回り込みとの組み合わせ","by":["docs/adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md"],"kind":"replace"}
```

## 実装しないこと

- 真偽値の引数の値の誤りを、引数をまたいで一つのコードにまとめること。
  今の `@figure` は、`wrap` の G02030 と `rotate` の G02087 のように、値を読む引数ごとにコードを持つので、それに合わせる。
- `true` と `false` のほかの書き方（`yes`、`1` など）を受け入れること。
- `@figure` のほかのコマンドの真偽値の引数を見直すこと。

## 不変条件

- I1: `spread` の値が `true` でも `false` でもない `@figure` は、G02314 をちょうど一つ出し、G02087 を出さない。
- I2: G02087 は、`rotate` の値が `true` でも `false` でもないときにだけ出る。
- I3: `rotate=true` と `wrap` を両方書いた `@figure` は、値の誤りが無ければ、二つの名前を含む G02312 をちょうど一つ出し、G02087 を出さない。
- I4: `wrap`、`rotate`、`spread` のうち値が誤っている引数の数を n とすると、G02030、G02087、G02314 の合計はちょうど n である。
- I5: 値の誤りがある `@figure` は、G02312 を出さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `spread=true`、`spread=false`、`spread` なし | G02314 なし | I1 |
| `spread=yes` | G02314 が一つ | I1, I4 |
| `rotate=yes` | G02087 が一つ | I2, I4 |
| `rotate=true wrap=end width=4zw` | G02312 が一つ、G02087 なし | I2, I3 |
| `rotate=false wrap=end width=4zw` | G02312 なし、G02087 なし | I2, I3 |
| `wrap=up rotate=yes` | G02030 と G02087 が一つずつ | I4, I5 |
| `wrap=up rotate=yes spread=no` | G02030、G02087、G02314 が一つずつ、G02312 なし | I4, I5 |
| `rotate=yes wrap=end width=4zw` | G02087 が一つ、G02312 なし | I4, I5 |

## 受けいれ条件

なし。
振る舞いはすべて自動のテストで確かめる。

## テスト設計

golem-eval の `FileSpec` に、`root ADR 0524 I1` から `I5` を名前に入れたテストを足す。
境界の表の各行を一つの入力にし、出た diagnostic のコードと数を比べる。
今ある `rotate=true wrap=end width=4zw` が G02087 になることを確かめるテストは、I3 のテストに名前と期待を付け替える（後の ADR が前の ADR の不変条件を変えたときの決まり）。
`golem explain` の埋め込みの文書（`Golem.Evaluate.Explain.Embedded`）が `docs/diagnostics.md` と一致することは、今の検査で確かめる。

## トレードオフ

`rotate=true` と `wrap` を両方書いた文書のコードが、G02087 から G02312 に変わる。
コードで出力を選り分けている使い手は、選り分けを直す必要がある。
その代わりに、一つのコードが一つの原因を表すので、コードから原因と直し方が一つに決まる。

## 参考文献

- [golem-driver ADR 0034](../golem-driver/adr/0034-fit-figures-to-column.md)
- [root ADR 0509](0509-details-of-figure-extent-and-captions.md)
- [root ADR 0513](0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md)
