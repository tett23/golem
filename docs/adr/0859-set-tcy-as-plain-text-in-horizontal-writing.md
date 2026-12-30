# ADR 0859: 横組みの `[tcy]` を普通の本文として組む

Status: accepted-pending

## 文脈

横組みの PDF で `あ[tcy: ABCDEFGH]い` と書くと、「い」が文字列の上に重なる。
縦中横の箱は一字分の長さしか取らず、中の文字列は縮めずに描くためである。
警告は出ないので、書き手は紙面を見るまで気づかない。

この重なりは、採択済みの決定のとおりの振る舞いである。
[golem-layout ADR 0002](../golem-layout/adr/0002-japanese-composition.md) は、組み方向によらず、縦中横の文字列を全角一字分の箱とした。
[golem-driver ADR 0045](../golem-driver/adr/0045-draw-tate-chu-yoko-horizontally-in-pdf.md) は、一字分を超える文字列を縮める規則を縦組みに限り、横組みの描き方を変えないとした。
[root ADR 0479](0479-treat-tate-chu-yoko-as-a-japanese-character.md) も、横組みの文字列の縦中横の箱を保つとした。
[root ADR 0507](0507-tracking-inside-tate-chu-yoko-and-ruby.md) は、`[tcy]` で書いた縦中横のすべてに `[composition.tate-chu-yoko]` の `tracking` を当てるとした。
[golem-html ADR 0001](../golem-html/adr/0001-xhtml-serializer.md) は、組み方向によらず、縦中横を `span` に書くとした。
重なりをなくすには、これらの決定を変える ADR が要る。

縦中横は縦組みのための組み方である。
[docs/markup.md](../markup.md) は、縦中横を「縦書きの中で、短い文字列を横向きのまま一字分の幅に組む」と説明する。
横組みでは文字列がもともと横を向いているので、一字分の箱に入れる理由がない。

## 調査した事項

横組みの本を golem 0.1.0-rc4 で組み、PDF のページの内容から字の位置を読んだ。
本文は 10pt で、`[tcy]` の文字列は「あ」の 10pt 後ろから始まる。

| 原稿 | 文字列の始まり | 文字列の終わりの字の始まり | 次の和文の字の始まり |
| --- | --- | --- | --- |
| `あ[tcy: ABCDEFGH]い` | 49.685pt | 97.7751pt（H） | 59.685pt（い） |
| `あABCDEFGHい` | 52.185pt | 100.275pt（H） | 111.305pt（い） |
| `あ[tcy: 12]月` | 99.685pt | 104.3951pt（2） | 109.685pt（月） |

同じ原稿のほかの出力では、重なりは起きない。
HTML は `<span class="tcy">ABCDEFGH</span>` を書く。
プレーンテキストは中の文字列をそのまま書く。

横組みで縦中横に当たる指定を普通の本文として組む規則は、すでに二つある。
数の縦中横（`[number-text 12 style=tcy]`）は、横組みでは普通の数として組む（[`Japanese.hs` L2002-L2005](https://github.com/tett23/golem/blob/3605fb50d498a308680b9ccbec8f34ef9b4c7ee0/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2002-L2005)）。
`[upright]` も、横組みでは普通の本文として組む（[root ADR 0380](0380-extended-japanese-composition.md)）。

`[tcy]` を一字の要素として扱う処理は、箱を作る処理より前にある。
正規表現スタイルの照合と、`initial-style` の一字の数え方は、原稿の評価で決まる（[`Block.hs` L147-L151](https://github.com/tett23/golem/blob/3605fb50d498a308680b9ccbec8f34ef9b4c7ee0/modules/golem-eval/src/Golem/Eval/File/Block.hs#L147-L151)）。
ドロップキャップの字は、組版が箱を作る前に、意味の IR のインラインから切り出す（[`Units.hs` L316](https://github.com/tett23/golem/blob/3605fb50d498a308680b9ccbec8f34ef9b4c7ee0/modules/golem-typeset/src/Golem/Typeset/Flow/Units.hs#L316)）。
そのため、箱を作る段だけを変えれば、これらの扱いは変わらない。

箱を作る段では、`1` と `[tcy: 2]` のように要素が分かれた欧文は、別々の語になる。
隣り合う語をつなぐのは、アウトラインの範囲だけで分かれた語に限る（[`Japanese.hs` L2979-L3006](https://github.com/tett23/golem/blob/3605fb50d498a308680b9ccbec8f34ef9b4c7ee0/modules/golem-layout/src/Golem/Layout/Japanese.hs#L2979-L3006)）。

## 実装すること

横組みの行では、`[tcy: ...]` の文字列を、コマンドの無い同じ文字列と同じに組む。
行分割、前後の空き、禁則、トラッキングも、その文字列を本文に書いたときと同じにする。
`[composition.tate-chu-yoko]` の `tracking` は、箱を作らない横組みの行には当てない。

要素の境も、組んだ結果に表れない。
前後の文字列と見た目が同じなら、境をまたいで一続きの文字列としてシェイピングし、欧文の分綴の位置も続いた語で求める。
`1[tcy: 2]月` は `12月` と同じに組む。

変えるのは箱を作る段であり、意味の IR の `[tcy]` は残す。

組み方向は、本ではなく行で決める。
縦組みの本の中の横組みのフレームでは普通の本文にし、横組みの本の中の縦組みのフレームでは今と同じ箱にする。

HTML と EPUB では、横組みの本の `[tcy: ...]` に `tcy` クラスの `span` を書かない。
横組みの数の縦中横が `span` を書かないことにそろえる。

仕様書の「フォント」、「縦組みの数の表記」、「文字の送り」の節と [docs/markup.md](../markup.md) の「縦中横」の節に、横組みでの組み方を書く。

## 実装しないこと

- 縦組みの縦中横の組み方と描き方を変えること。
- 正規表現スタイルの照合、`initial-style` の一字の数え方、ドロップキャップの可否を変えること。横組みでも、`[tcy]` は今と同じく一字の要素として扱う（[root ADR 0015](0015-regex-styles.md)、[root ADR 0465](0465-drop-caps.md)）。`[0-9]+` は `[tcy: 12]` に一致せず、`[tcy]` で始まる段落はドロップキャップを組まない。
- 横組みの `[tcy]` に diagnostic を出すこと。`[upright]` と同じく、両方の組み方向で同じ原稿を使えるようにする。
- 正規表現スタイルの `box = "tcy"` を変えること。横組みでは、指定した幅に収める `fit` として組む規則（[root ADR 0661](0661-regex-style-boxes.md)）を保つ。

## 不変条件

- I1: 横組みの行では、正規表現スタイルと `initial-style` を当てた後の意味の IR で `[tcy: t]` を文字列 `t` に置き換えたものと、行の箱の並びと字形の位置が等しい。`[tcy]` で始まる、ドロップキャップを指定した段落を除く。
- I2: 横組みの同じ行で、`[tcy]` の次の漢字か仮名は、`[tcy]` の最後の字の始まりにその字の送りを足した位置か、それより後ろから始まる。送りを詰める指定（負の `tracking` と `[aki]`、プロポーショナルメトリクス）とカーニングの無い行に限る。
- I3: 縦組みの行では、`[tcy]` の箱の並びと字形の位置が、この ADR の前後で等しい。
- I4: 横組みの本の HTML と EPUB の本文は、I1 と同じ条件で `[tcy: t]` を文字列 `t` に置き換えた本文と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 横組みの空の文字列の `[tcy]` | 何も置かない | I1 |
| 横組みの `[tcy: 1]` | 本文の `1` と同じ | I1, I2 |
| 横組みの `1[tcy: 2]月` | 本文の `12月` と同じ | I1, I2, I4 |
| `[0-9]+` の正規表現スタイルのある横組みの `[tcy: 12]` | スタイルは当たらず、当たらない `12` と同じ | I1, I4 |
| 横組みの、`[tcy]` で始まるドロップキャップの段落 | 今と同じくドロップキャップを組まず、G07143 を出す | I2 |
| 横組みの `[tcy: !?]` | 本文の `!?` と同じ | I1, I2 |
| 横組みの `[tcy: ABCDEFGH]` | 本文の `ABCDEFGH` と同じで、次の字と重ならない | I1, I2, I4 |
| 縦組みの `[tcy: ABCDEFGH]` | 今と同じく、縮めて一字分に収める | I3 |
| 横組みの本の中の縦組みのフレームの `[tcy: 12]` | 今の縦組みと同じ箱 | I3 |

## 受けいれ条件

- A1: 調査の表に挙げた原稿を PDF に組み、`い` の始まりが、`H` の始まりに `H` の送りを足した位置か、それより後ろにある。

## テスト設計

I1 と I3 は、golem-layout のテストで、長さ 0 から 4 の文字列を、前後に同じ字種の字がある場合とない場合に分けて、箱の並びを比べる。
I2 と A1 は、golem-driver の `TateChuYokoSpec` で、PDF のページの内容から字の位置を読んで確かめる。
I4 は、golem-html のテストで、二つの原稿の本文を比べる。

[golem-driver ADR 0045](../golem-driver/adr/0045-draw-tate-chu-yoko-horizontally-in-pdf.md) の I8 を確かめる `TateChuYokoSpec` のテストは、横組みの `[tcy: 12]` に縦中横の箱があることを前提にしている。
このテストは、I1 を確かめるテストに置き換える。

## トレードオフ

横組みの本の `[tcy]` を含む行は、行分割と改ページが変わりうる。
`[tcy: 12]` の前後には、普通の数字と同じ和欧間の空きが入る。
重なる紙面を黙って作るより、変わるほうを選ぶ。

縦組みと同じく一字分に縮める案は採らない。
行の幅を保てるが、8 字の欧文では字の幅がおよそ 6 分の 1 になり、読めない。
HTML、EPUB、プレーンテキストの見た目とも食い違う。

エラーか警告にする案も採らない。
重なりはなくなるが、縦組みと横組みの両方で組む原稿を書けなくなる。

## 参考文献

- [golem-layout ADR 0002](../golem-layout/adr/0002-japanese-composition.md)
- [golem-driver ADR 0045](../golem-driver/adr/0045-draw-tate-chu-yoko-horizontally-in-pdf.md)
- [golem-html ADR 0001](../golem-html/adr/0001-xhtml-serializer.md)
- [root ADR 0015](0015-regex-styles.md)
- [root ADR 0380](0380-extended-japanese-composition.md)
- [root ADR 0465](0465-drop-caps.md)
- [root ADR 0479](0479-treat-tate-chu-yoko-as-a-japanese-character.md)
- [root ADR 0507](0507-tracking-inside-tate-chu-yoko-and-ruby.md)
- [root ADR 0661](0661-regex-style-boxes.md)
