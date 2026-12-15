# ADR 0707: 禁則の試し組みの版 2 の出力と終了コードを決める

Status: accepted-pending

## 文脈

[root ADR 0675](0675-custom-kinsoku.md) は、`golem kinsoku --schema 2` が集合と段落ごとの選択、解決した追加と解除を返すと決めた。
しかし、選択を JSON でどう表すか、出力のキーの順、拒んだときの終了コードと出力の先は決めていない。
0675 の型は `Choice = Inherit | Reset | Named(Text)` と書くだけで、JSON の表記を持たない（0675 の 68 行目）。

0675 の実装（PR #1565）は、この空白を実装の側で埋めた。
Aleph はこの出力を読む側なので、形が決まっていないと、Golem の版が変わるたびに Aleph が壊れうる。
この ADR は、実装が選んだ形を契約として決める。

## 調査した事項

- 選択の JSON は [`Main.hs` の 620〜623 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-cli/app/Main.hs#L620-L623) で作る。形は `{"kind":"inherit"}`、`{"kind":"none"}`、`{"kind":"named","name":"<名前>"}` である。
- 版 2 の出力のキーの順は [`Main.hs` の 633〜641 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-cli/app/Main.hs#L633-L641) で決まる。順は `schema`、`revision`、`project`、`composition`（`kinsoku`、`hangingPunctuation`、`kinsokuSet`、`effective`）、`sets`、`paragraphs` である。段落ごとの値は `{choice, effective}` で、`revision` は無ければ `null` である。
- `--snapshot-stdin` を `--schema 2` なしで使うと、終了コード 2 で拒む（[`Main.hs` の 591 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-cli/app/Main.hs#L591)）。
- 標準入力を読めないときと、パスを拒んだときは、終了コード 1 で拒む（同 595 行目）。拒むときは標準エラー出力に `golem kinsoku: <理由>` を一行書き、diagnostic のコードを付けず、標準出力には何も書かない（同 613 行目）。
- `style.toml` の誤りは、diagnostic を出して終了コード 1 になる（同 604 行目）。
- 仕様書は、この形を [docs/specifications.md の 13145〜13162 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/docs/specifications.md#L13145-L13162) に書いている。
- テストは `modules/golem-cli/test/KinsokuSetsSpec.hs` の `root_adr0675_a1_help`（57 行目）、`--schema 2 .` の出力（65 行目、`inherit` の JSON は 141 行目）、拒む入力（99 行目、104 行目で終了コード 1、空の標準出力、空でない標準エラー出力を検査）にある。diagnostic のコードが無いことを直接に確かめるテストは無い。

## 実装すること

### 選択の表記

段落ごとの選択と、プロジェクトの既定の選択は、`kind` を持つ JSON のオブジェクトで表す。
`kind` は `inherit`（上から引き継ぐ）、`none`（集合を使わない）、`named`（名前の集合を使う）のどれかである。
`named` のときだけ、集合の名前を `name` に持つ。
ほかのキーは持たない。

### 出力の形

版 2 の出力のキーは、上の調査の順に並べる。
`revision` は、`--snapshot-stdin` で渡した版の番号であり、渡さないときは `null` である。
Aleph が差分を比べられるよう、同じ入力から同じバイト列を出す。

### 拒むときの出力と終了コード

拒むときは、理由を標準エラー出力に一行で書き、標準出力には何も書かない。
この一行には diagnostic のコードを付けない。
入力が `style.toml` や原稿ではなく、コマンドの使い方と標準入力の誤りなので、原稿の位置を持つ diagnostic にならないからである。

| 場合 | 終了コード |
| --- | --- |
| 試し組みを返せた | 0 |
| `style.toml` の誤り（diagnostic を出す） | 1 |
| 標準入力を読めない、パスを拒んだ | 1 |
| `--schema 2` なしの `--snapshot-stdin` | 2 |

## 実装しないこと

- 版 1 の出力を変えること。
- 拒む理由の一行の文言を固定すること。文言は変えてよく、Aleph は終了コードで分ける。

## 型とデータ構造

```text
Choice = {kind: "inherit"} | {kind: "none"} | {kind: "named", name: Text}
```

ほかの欄の中身は、0675 の `Resolved` と仕様書の記述に従う。
この ADR が決めるのは、`Choice` の表記とキーの順だけである。

## 不変条件

- I1: 版 2 の出力のどの `choice` も、`kind` が三つのどれかで、`named` のときに限って `name` を持つ。
- I2: 同じ入力から二度出した版 2 の出力は、バイト列が等しい。
- I3: 標準入力を読めないとき、パスを拒んだとき、`--schema 2` なしの `--snapshot-stdin` のときは、標準出力が空で、標準エラー出力がちょうど一行で、その行は `G[0-9]{5}` に当たる文字列を含まない。
- I4: 終了コードは、上の表のとおりである。
表に無い使い方の誤り（`--schema` の値の欠け、知らない版、知らないオプション）の終了コードは、この ADR では決めない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 選択を書かない段落 | `{"kind":"inherit"}` | I1 |
| 集合を使わないと選んだ段落 | `{"kind":"none"}` | I1 |
| 名前の集合 | `{"kind":"named","name":…}` | I1 |
| 同じ入力を二度 | 同じバイト列 | I2 |
| 空の標準入力 | 終了コード 1、標準出力は空、一行 | I3, I4 |
| `--schema 1 --snapshot-stdin` | 終了コード 2 | I3, I4 |

## 受けいれ条件

- A1: 仕様書の `golem kinsoku` の節が、この ADR へのリンクとともに、上の形と終了コードを書いている。

## テスト設計

`KinsokuSetsSpec.hs` に、`root_adr0707_i1_choice_kinds`、`root_adr0707_i2_same_bytes`、`root_adr0707_i3_i4_refusals` を足す。
I3 は、拒んだときの標準エラー出力が一行で、`G[0-9]{5}` に当たらないことを確かめる。
既存のテストのうち、同じことを確かめるものは、この ADR の番号に付け直す。
A1 は、仕様書の差分で確かめる。

## トレードオフ

形を契約にすると、Aleph は安心して読めるが、Golem は形を変えるたびに ADR と版の番号の更新が要る。
拒む理由に diagnostic のコードを付けないので、Aleph はプログラムで理由を分けられず、終了コードで分ける。

## 参考文献

- [root ADR 0675](0675-custom-kinsoku.md)
