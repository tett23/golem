# ADR 0507: 縦中横の中と、ルビの親文字と読みの中の字間を決められるようにする

Status: accepted-pending

## 文脈

[root ADR 0370](0370-tracking-inline-boxes.md) は、縦中横とルビを外から見て一つの箱とし、トラッキングを箱の後ろに一度だけ足すと決めた。
箱の中の字の間には、トラッキングを足さない。
そのため、書き手は、縦中横の中の字の間と、ルビの親文字の字の間と、読みの字の間を決められない。

仕様書の「組版の自由」は、書き手が見た目を決められることを原則とする。
[root ADR 0177](0177-note-mark-style-and-numerals.md) は、この原則に反する箇所の一つとして、縦中横とルビの箱を挙げた。
箱の外側は 0370 が扱い、箱の中は残っている。
ロードマップの「縦中横とルビの内部の字間」は、この残りを扱う項目である。

## 調査した事項

origin/main（[8479903](https://github.com/tett23/golem/commit/84799037385f733d1d94a4cf5567d4baf5871c28)）で、次のことを確かめた。

### トラッキングの指定

- キーは `tracking` で、値は整数、単位は文字の大きさの 1/1000、範囲は -1000 から 10000 である（`docs/specifications.md` の 3396 行、[Types.hs#L2232-L2236](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-project/src/Golem/Project/Style/Types.hs#L2232-L2236)）。
  段落スタイルと文字スタイルに書ける。

### PDF

- 縦中横の箱は、幅に `tracking lk` を一度だけ足す（[Japanese.hs#L1978-L1982](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1978-L1982)）。
  中の字は、送りの和が一字の大きさを超えると、水平の比率で縮めて一字分に収める（仕様書の 5416-5419 行）。
- ルビの箱も、幅に外側のトラッキングを一度だけ足す（[Japanese.hs#L2034-L2036](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2034-L2036)）。
- 親文字の送りは `baseAdvances` が、読みの送りは `readingAdvances` が求める（[Japanese.hs#L1837-L1838](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1837-L1838)、[#L1932-L1933](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1932-L1933)）。
  どちらも字の送りだけを並べ、トラッキングを足さない。
  読みの送りは、読みの見た目（`readingLook`）で測る。
  読みの見た目は外の見た目を引き継ぐので、`reading-style` が無くても外の `tracking` を持つ（[Look.hs#L53-L61](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Look.hs#L53-L61)）。

### ルビの設定

- `[composition.ruby]` の欄は、`mono-align`、`group-align`、`base-spacing`、`overhang`、`overhang-onto`、`reading-style` である（[Types.hs#L2450-L2468](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-project/src/Golem/Project/Style/Types.hs#L2450-L2468)、仕様書の 5268-5276 行）。
  親文字と読みの中の字間を決める欄は無い。
- `base-spacing` は、読みが親文字より長いときに、親文字の字間を空ける規則である（[root ADR 0379](0379-extended-ruby-placement.md)）。
- `reading-style` は、読みだけに文字スタイルを当てる（[root ADR 0369](0369-ruby-reading-style.md)）。
  その文字スタイルの `tracking` は、PDF の読みの中の字の間に足されない。
- 縦中横の設定の表（`[composition.tate-chu-yoko]` のようなもの）は無い。

### HTML と EPUB

- `tracking` は `letter-spacing` に書く（仕様書の 3435 行）。
  `letter-spacing` は子の要素に受け継がれるので、ルビの読みの中と縦中横の中の字の間にも空きが入りうる。
  仕様書の 3444 行は、これを PDF との差として受け入れると書く（[root ADR 0414](0414-record-what-the-implementations-of-adr-0370-and-0395-decided.md)）。
- ルビは `ruby` の要素に、読みを `rt` に書く（[Html.hs#L1167](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L1167)）。
  縦中横は `span.tcy` に書く（[Html.hs#L2207](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L2207)）。

## 実装すること

### 決め方

箱の中の字間は、箱の外のトラッキングと別に決める。
外のトラッキングは、今のとおり箱の後ろに一度だけ足す。

- ルビの親文字の中：`[composition.ruby]` に欄 `base-tracking` を足す。
- ルビの読みの中：`reading-style` の文字スタイルに書いた `tracking` を足す。
  `reading-style` が無いか、その文字スタイルが `tracking` を書かなければ、0 とする。
  読みの見た目は外の見た目を引き継ぐが、外の `tracking` は、0370 のとおり読みの中に配らない。
  `reading-style` は、すでに読みの大きさと書体を決めているので、字間も同じ文字スタイルで決める。
- 縦中横の中：`[composition.tate-chu-yoko]` の表を足し、欄 `tracking` を置く。
  当てるのは、`[tcy]` で書いた縦中横、数字の自動の縦中横（[root ADR 0479](0479-treat-tate-chu-yoko-as-a-japanese-character.md)）、注の印の縦中横のすべてである。
  `[upright]` には当てない。

`base-tracking` と `[composition.tate-chu-yoko]` の `tracking` は、`tracking` と同じく整数で、単位は文字の大きさの 1/1000、範囲は -1000 から 10000、既定値は 0 とする。
範囲の外の値と、整数でない値は、今の `tracking` と同じ diagnostic で拒む。

### 足す場所

- 中の字間は、箱の中の隣り合う二字のあいだに足し、最後の字の後ろには足さない。
  字は、今のトラッキングと同じく、書記素のまとまりで数える。
- 熟語ルビとモノルビでは、親文字の字間を、一つのルビのコマンドの中のセグメントをまたいで足す。
  読みの字間は、一つのセグメントの読みの中だけに足す。
- ルビの幅は、中の字間を足した親文字の送りの和と、中の字間を足した読みの送りの和を比べて決める。
  `base-spacing`、`mono-align`、`group-align` は、中の字間を足した後の送りに当てる。
- 縦中横では、中の字間を足した送りの和を `W` として、一字分に収める今の縮めの規則（仕様書の 5418 行）に当てる。

### HTML と EPUB

- 親文字は、`base-tracking` が 0 でないとき、セグメントごとに `span` に包み、その `letter-spacing` に書く。
  モノルビの `ruby` の要素はセグメントごとに分かれるので、セグメントをまたぐ親文字の字間は CSS で作れない。
  これは PDF との差として受け入れる。
- 読みの `rt` には、`letter-spacing` を、読みの中の字間（`reading-style` の `tracking`、無ければ 0）で書く。
  外の `letter-spacing` を受け継がないよう、値が 0 でも、外のトラッキングが 0 でないときは `letter-spacing: 0` を書く。
- `span.tcy` にも、同じ考えで `letter-spacing` を書く。
- `letter-spacing` は最後の字の後ろにも空きを足すが、PDF との差として受け入れる（今の仕様書の 3442 行と同じ扱い）。

### 文書

- 仕様書のトラッキングの節（3418 行あたり）と、ルビの設定の表（5268 行あたり）、縦中横の節（5420 行）に、この ADR の決まりを書く。
- 仕様書の 3444 行の、ルビの読みの中と縦中横の中にも空きが入りうるという差は、この ADR の CSS で除かれるので書き直す。
- ロードマップの「縦中横とルビの内部の字間」の項目を消す。
- 利用者向けのマニュアルのルビと縦中横の章に、欄の使い方を一つずつ書く。

### ステータスの記録

採択したら、次の二つの ADR のステータスの配列に、今の要素を残したまま、この ADR の要素を足す。

[root ADR 0370](0370-tracking-inline-boxes.md) には、箱の中の字間を足すので、補足として足す。

```text
{"part":"実装すること","by":["docs/adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md"],"kind":"supplement"}
```

[root ADR 0414](0414-record-what-the-implementations-of-adr-0370-and-0395-decided.md) の 2 は、HTML と EPUB を今の `letter-spacing` のままとし、読みの中と縦中横の中に空きが入る差を受け入れた。
この ADR は、その差を CSS で除くので、置換として足す。
ステータスを `accepted` から次にする。

```text
superseded [{"part":"HTML と EPUB のトラッキング","by":["docs/adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md"],"kind":"replace"}]
```

## 実装しないこと

- コマンドの引数（`[ruby base-tracking=...]` や `[tcy tracking=...]`）で、一つのルビや縦中横だけに字間を決めること。
  要れば、別の ADR で決める。
- 割注、`[upright]`、圏点の中の字間。
- ルビの読みが親文字の外へはみ出す量（`overhang`）を、中の字間に合わせて変えること。

## 不変条件

- I1: 欄を書かないとき（`base-tracking` と縦中横の `tracking` が 0、`reading-style` が `tracking` を書かない）、PDF の出力は今と同じバイト列である。
- I2: 字が n 個の親文字に `base-tracking = t` を書くと、親文字の送りの和は、`t` が 0 のときより `(n − 1) × t × 大きさ / 1000` だけ長い（n が 0 か 1 なら等しい）。
- I3: 字が n 個のセグメントの読みに、`tracking = t` を書いた `reading-style` を当てると、その読みの送りの和は、`t` が 0 のときより `(n − 1) × t × 読みの大きさ / 1000` だけ長い（n が 0 か 1 なら等しい）。外の見た目の `tracking` は、この和を変えない。
- I4: 縦中横の箱の幅と、箱の後ろに足す外のトラッキングは、中の `tracking` によらない。
- I5: 縦中横の中の字間を足した送りの和が一字の大きさを超えるとき、中の字は一字分に収まる。
- I6: 範囲の外の `base-tracking` と縦中横の `tracking` は、今の `tracking` と同じ diagnostic を一つ出す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 欄を書かない本 | PDF が今と同じ | I1 |
| 一字の親文字に `base-tracking = 100` | 送りの和が変わらない | I2 |
| 二字の親文字に `base-tracking = 100` | 送りの和が 0.1 字長い | I2 |
| モノルビの二つのセグメントに `base-tracking = 100` | 二字のあいだに 0.1 字 | I2 |
| 三字の読みに `tracking = 200` の `reading-style` | 読みの送りの和が 0.4 読みの字長い | I3 |
| 段落の `tracking = 100` と、`reading-style` の無い三字の読み | 読みの送りの和が変わらない | I3 |
| 送りの和が一字に満たない二字の縦中横に `tracking = 100` | 箱の幅は一字のまま、縮めない | I4 |
| 送りの和に字間を足すと一字を超える二字の縦中横 | 箱の幅は一字のまま、中を縮める | I4, I5 |
| `base-tracking = 10001` | 範囲の diagnostic が一つ | I6 |
| `base-tracking = -1000` | 受け付ける | I6 |

## 受けいれ条件

- A1: 縦中横と、モノルビ、グループルビ、熟語ルビに中の字間を書いた見本を PDF で組み、字間が指定のとおり空くことを、メンテナーが目で確かめる。

## テスト設計

golem-layout のテストに、`root ADR 0507 I2` から `I5` を名前に入れたテストを足す。
入力は、固定の送りを持つ字の列と、欄の値の組であり、0 から 3 字の親文字、0 から 3 字の読み、`t` を -1000、0、100、10000 にした組をすべて列挙する。
I1 は、golem-driver の既存の PDF の出力のテストが今のまま通ることで確かめる。
I6 は、golem-project の設定の読み込みのテストに、`root ADR 0507 I6` を名前に入れて足す。
テストを先に書き、今の実装で I2、I3、I6 が落ちることを確かめてから実装する。

## トレードオフ

読みの中の字間を `reading-style` で決めるので、読みの字間だけを変えたい書き手も、文字スタイルを一つ定義する。
その代わりに、読みの大きさ、書体、字間を一か所で決められる。
親文字の中の字間には新しい欄を足す。
親文字の見た目のトラッキングは、すでに箱の外の空きを決めているためである。

## 参考文献

- [root ADR 0177](0177-note-mark-style-and-numerals.md)
- [root ADR 0369](0369-ruby-reading-style.md)
- [root ADR 0370](0370-tracking-inline-boxes.md)
- [root ADR 0379](0379-extended-ruby-placement.md)
- [root ADR 0414](0414-record-what-the-implementations-of-adr-0370-and-0395-decided.md)
- [golem-driver ADR 0045](../golem-driver/adr/0045-draw-tate-chu-yoko-horizontally-in-pdf.md)
