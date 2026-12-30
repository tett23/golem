# ADR 0871: 対応表の位置の数え方と書き出し、段落のスレッド、フォントの圧縮を変えない

Status: proposed

## 文脈

描く字を連続した配列に置く試作の後にも、描画と書き出しにはむだが残っていた。
対応表（`layout-map.json`）は、字のまとまりごとに原稿の行と桁を行の頭から数え、全体をメモリに作ってから書く。
段落の組版は、段落ごとに一つのスレッドを起こす。
PDF のフォントは、一番重いレベル 9 で圧縮する。

これらを一つずつ変えれば、プレビューが速くなるかを試した。

ページの内容の圧縮のレベルを 1 に下げる案は、この ADR の範囲外とする。
この案はプレビュー用の設定として別に扱う。

## 調査した事項

マシンは Apple M1 Max（10 コア）、GHC は 9.10.3 である。
入力はユーザーマニュアル（576 ページ）で、`golem build --target pdf --no-notices --source-map` を測った。
計測の間は、ほかのビルドが CPU を使っていた。
G は 10 億を表す。

### 試した内容

- 行と桁: 前に求めた位置から 256 バイト以内なら、そこから続けて数える（[`da6c2f9ac`](https://github.com/tett23/golem/commit/da6c2f9ace9c9f6a74dd608ea56d3c7e945733cc)、[`placeFrom`](https://github.com/tett23/golem/blob/da6c2f9ace9c9f6a74dd608ea56d3c7e945733cc/modules/golem-driver/src/Golem/Driver/LayoutMap.hs#L145)）。
- 段落のスレッド: CPU の数だけスレッドを起こし、段落を順に受け取らせる（[`60fde59d7`](https://github.com/tett23/golem/commit/60fde59d7785e792b1cfe63ca9ce2075349e4d97)、[`Workers.hs`](https://github.com/tett23/golem/blob/60fde59d7785e792b1cfe63ca9ce2075349e4d97/modules/golem-typeset/src/Golem/Typeset/Workers.hs#L12)）。
- 対応表の書き出し: 全体を一つのバイト列にせず、作った部分から順に書く（[`f75ed59d6`](https://github.com/tett23/golem/commit/f75ed59d681df5e32b45d48524a3cc021f379421)、[`LayoutMap.hs`](https://github.com/tett23/golem/blob/f75ed59d681df5e32b45d48524a3cc021f379421/modules/golem-driver/src/Golem/Driver/LayoutMap.hs#L47)）。
- フォントの圧縮: 圧縮のレベルを環境変数 `GOLEM_POC_FLATE_FONT` で 9 から 1 に下げる（[`cb773b981`](https://github.com/tett23/golem/commit/cb773b9818c2a18b16185ce16401e191e7ba79a1)、[`Image.hs`](https://github.com/tett23/golem/blob/cb773b9818c2a18b16185ce16401e191e7ba79a1/modules/golem-pdf/src/Golem/Pdf/Image.hs#L315)）。

### 測った値

初めの三つは、命令数の差が計測の揺れの中にあり、割り当てもほとんど減らなかった。
値は [調査（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md) による。
「`-I0`」は、仕事の切れ目の GC を止めるオプションを前後の両方に付けた計測を表す。

| 試作 | 命令数 前 → 後（G） | 割り当て 前 → 後（GB） |
| --- | --- | --- |
| 行と桁を前の位置から数える | 203.9、209.2 → 203.1、212.7 | 45.90 → 45.9 |
| 段落を CPU の数のスレッドで組む（`-I0`） | 197.7、198.0 → 193.0、199.9 | 45.91 → 45.7 |
| 対応表を作りながら書き出す（`-I0`） | 199.4、200.8 → 198.3、198.2 | 45.7 → 45.6 |

対応表を作りながら書き出しても、最大 RSS は減らなかった。

フォントの圧縮のレベルを下げても、減る命令数は 0.08 G だった。
これは、約 200 G のビルド全体の 0.1% に満たない。

| 値 | レベル 9 | レベル 1 |
| --- | ---: | ---: |
| 圧縮だけの命令数（G） | 0.37 | 0.29 |
| PDF の大きさ（バイト） | 8,938,890 | 8,946,809 |
| `shem render` の命令数（G） | 約 45.0 | 約 45.0 |

## 決定

四つの案を `main` に入れない。
対応表の位置の数え方と書き出し、段落ごとのスレッド、フォントの圧縮のレベル 9 を、今のまま保つ。

四つの試作は、枝 `poc/glyph-buffer` では取り消していない。
この枝のほかの試作を `main` へ移すときは、この四つを除く。

## 見直す条件

なし。
どの案も、減らせる量が計測の揺れより小さい。

## 不変条件

なし。
この ADR は試作を採らないことを決めるだけで、Golem の振る舞いを変えない。

## トレードオフ

対応表は、書き出す前に全体がメモリに載ったままになる。
段落の多い本では、段落の数だけスレッドが起きる。

## 参考文献

- [中間表現を減らしてプレビューを速くする試行（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)
