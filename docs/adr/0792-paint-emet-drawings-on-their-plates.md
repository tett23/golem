# ADR 0792: Emet の図版の塗りと線を、スウォッチの版で描く

Status: superseded [{"part":"実装しないことのうち、[figures].color を代替色で描く部分","by":["docs/adr/0837-paint-figures-on-their-plates.md"],"kind":"replace"}]

## 文脈

Emet の図版の塗りと線は、特色のスウォッチを指定しても、その特色の版に出ない。
図版は `Layout.Drawing`（[root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md)）か `Pdf.Program`（[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md)）で作り、色をスウォッチの名前で指定する。
Golem はその名前を、版ではなく代替色の CMYK に置き換えて描く。

一方、文字、段落の背景、罫線、パスの線では、同じスウォッチが特色の版に出る。
版の宣言とオーバープリントは [root ADR 0660](0660-print-plate-contract.md) が決めた。
0660 は、図版の扱いを書いていない。

このため、分版すると、同じ名前の色が図版だけ別の版に出る。
特色で刷るつもりの図形は、プロセス 4 色の掛け合わせになる。
オーバープリントの指定も働かず、下の版が抜ける。
diagnostic は出ないので、分版を見るまで気づけない。

そこで、この ADR は、Emet の図版の塗りと線を、文字や罫線と同じ版とオーバープリントで描くと決める。
グラデーションは [root ADR 0793](0793-shade-gradients-on-their-plates.md) で決める。

## 調査した事項

調べたのは、main のコミット `9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605` のソースと、そのビルドの出力である。

### 今の出力

fixture は、版 `Leaf`（代替色はシアン 60%、イエロー 90%）と `Moss 深` を宣言した本である。
同じ図形を `Layout.Drawing` と `Pdf.Program` で描き、PDF を `shem separate --dpi 144` で分版して、図形の中の濃度を読んだ。
結果は、二つの型で同じである。

| 図形のスウォッチ | 期待する版 | 今の版 |
| --- | --- | --- |
| `Leaf` 100% | Leaf 100% | シアン 60%、イエロー 90% |
| `Moss 深` 50% | Moss 深 50% | シアン 43%、マゼンタ 15%、イエロー 48%、ブラック 20% |
| `Leaf` 50% と `Moss 深` 100% | その二つの版 | シアン 100%、マゼンタ 30%、イエロー 100%、ブラック 40% |
| マゼンタ 50% の上に、オーバープリントの `Leaf` | Leaf 100%、マゼンタ 50% | シアン 60%、イエロー 90% |
| マゼンタ 50% の上に、オーバープリントのブラック（`overprint-mode = 1`） | マゼンタ 50%、ブラック 100% | ブラック 100% |

最後の行のとおり、特色を使わない `cmyk` のスウォッチでも、図版ではオーバープリントが働かない。

### 今の実装

- 名前の解決は、CMYK の四つ組だけを取り出す（[Drawing.hs の 38 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-eval/src/Golem/Eval/File/Drawing.hs#L38-L40)）。
  `Pdf.Program` も同じ関数で解決する。
- 文字や罫線は、版の濃度とオーバープリントを持つ型で解決する（[RuleShape.hs の 153 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/RuleShape.hs#L153-L160)）。
- 図版の Form XObject のリソースには、`GolemSRGB` とシェーディングだけがある（[Writer.hs の 1495 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1495-L1507)）。
- 使う版は、ページのマークからだけ集める（[Writer.hs の 1680 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1680-L1713)）。
- 評価の結果は、ゲラのビルドでファイルに残して使い回す。
  図版の色も、四つ組の形でそのファイルに入る（[Cache.hs の 962 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-evaluate/src/Golem/Evaluate/Cache.hs#L962-L966)）。

### PDF の決まり

オーバープリントは、グラフィックス状態の `OP`（線）、`op`（塗り）、`OPM` で決まる。
`OPM` は一つしかなく、塗りと線が共有する。
`OPM` が有効なのは、DeviceCMYK で直接指定した色でオーバープリントするときに限る。
グラフィックス状態を変える `gs` は、パスを作る演算子と塗る演算子の間に書けない（ISO 32000-1 の 8.2 と 8.6.7）。

## 実装すること

### 塗りと線の色

`Layout.Drawing` の `SolidFill` と `Stroke`、`Pdf.Program` の `FillColor` と `StrokeColor` は、スウォッチの版と濃度で描く。
色空間は 0660 の規則に従い、版が一つなら `Separation`、二つ以上なら `DeviceN` とする。
版を持たない `cmyk` のスウォッチは、これまでどおり DeviceCMYK で描く。

`overprint-stroke`、`overprint-fill`、`overprint-mode` も、文字や罫線と同じ意味で使う。
版を持たない `cmyk` のスウォッチに書いた指定にも従う。

版もオーバープリントも持たないスウォッチだけを使う図版では、PDF のバイト列を変えない。

### 塗りと線を持つパス

`Layout.Path` の塗りと線は、それぞれ自分のスウォッチのオーバープリントで描く。
どちらかがオーバープリントするときは、塗りと線を別々のパスとして、塗り、線の順に描く。

### `Pdf.Program` の描画命令

`Pdf.Program` の描画命令は、その時点の塗りの色と線の色のオーバープリントで描く。

| 命令 | `op` | `OP` | `OPM` |
| --- | --- | --- | --- |
| `Fill`、`FillEvenOdd` | 塗りのスウォッチ | 使わない | 塗りのスウォッチ |
| `Stroke` | 使わない | 線のスウォッチ | 線のスウォッチ |
| `FillStroke`、`FillStrokeEvenOdd` | 塗りのスウォッチ | 線のスウォッチ | 必要とするほうのスウォッチ |

`OPM` を必要とするのは、版を持たず、かつオーバープリントするスウォッチである。
塗りと線の両方が必要とし、値が違うときは、同じパスを `Fill`、`Stroke` の順に二度描く。

Golem は、必要な `gs` を、パスの最初の演算子の前に置く。
`SaveState` と `RestoreState` は、色と一緒にオーバープリントも保存し、戻す。
`FillColorSpace` と `StrokeColorSpace` で色空間だけを変えた後の色は、オーバープリントしない。

### リソースと版の宣言

図版の Form XObject のリソースには、その図版が使う色空間とグラフィックス状態だけを置く。
名前は、ページのリソースと同じ規則で付ける。
版ごとの `Separation` と、`DeviceN` の濃度変換の関数は、一つのオブジェクトをページと図版で共有する。

### 画面用 PDF と SVG

画面用 PDF と `golem svg` は、これまでどおりスウォッチの代替色で描く。

### 評価の結果のファイル

ゲラのビルドで残す評価の結果には、版と濃度とオーバープリントを加える。
形式の版を `GOLEM_GALLEY_EVAL_V3` に上げ、前の版のファイルは読まずに評価し直す。

### 仕様書

仕様書の「特色と加工版」の節で、色材を使えるものに Emet の図版の塗りと線を加える。

## 実装しないこと

- SVG と PDF のファイルの図版の色は変えない。
- `[figures].color` による単色化は、これまでどおり代替色で描く。
- `golem preflight` の G09008（図版の色空間）、G09015（総インキ量）、G09018（細すぎる線）が Emet の図版の色と線を読まないことは、[root ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md) で扱う。
- 二つ以上の版を使う図版は、`golem preflight` で G09014 になる。
  `DeviceN` の色材と印刷条件の整合を検査できないためで、本文の `DeviceN` でも同じである。
  この扱いは変えない。

## 型とデータ構造

解決した図版の色を、CMYK の四つ組から次の型に変える。
`plates` は版名の順に並べる。

```text
Paint     = {process: (Percent × 4), print: PrintInks?}
PrintInks = {plates: List<(name: Text, alternate: UInt16 × 4, tint: UInt16)>,
             overprintStroke: Bool, overprintFill: Bool, overprintMode: 0 | 1}
```

`process` は代替色であり、画面用 PDF と SVG が使う。
`print` が無い色は、版もオーバープリントも持たない。

## 不変条件

- I1: 印刷用 PDF で図版を塗る演算子と線を引く演算子は、どれも、指定したスウォッチの版と濃度を色として使う。
- I2: 図版の塗りは塗りのスウォッチの `overprint-fill` に、線は線のスウォッチの `overprint-stroke` に従い、`OPM` を必要とする色はそのスウォッチの `overprint-mode` に従う。
- I3: 版もオーバープリントも持たないスウォッチだけを使う本では、PDF のバイト列がこの変更の前と一致する。
- I4: Golem が図版の content stream に加える `gs` は、パスを作る演算子と、そのパスを使い終える演算子の間に無い。
- I5: 図版の Form XObject のリソースにある版の色空間とグラフィックス状態の名前の集合は、その content stream が使う名前の集合と一致する。
- I6: 画面用 PDF の図版は、どのスウォッチも代替色の `cmyk` のスウォッチに置き換えた図版と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の命令列 | 版のリソースなし | I3, I5 |
| `cmyk` のスウォッチだけの図版 | バイト列が変わらない | I3 |
| 濃度 0 の版 | その版の `Separation` に濃度 0 で描く | I1 |
| 版が一つ | `Separation` | I1, I5 |
| 版が二つ | 版名の順の `DeviceN` | I1, I5 |
| 塗りだけ、線だけがオーバープリントする `FillStroke` | `op` と `OP` が違う一つの `B` | I2 |
| 塗りと線が違う `OPM` を必要とする `FillStroke` | `f` と `S` の二つ | I2, I4 |
| オーバープリントの色の後に、普通の色で塗る | 下の版を抜く | I2 |
| 図版だけで使い、本文では使わない版 | 図版のリソースにその版がある | I5 |

## 受けいれ条件

- A1:「調査した事項」の表の五つの図形を分版すると、`Layout.Drawing` と `Pdf.Program` のどちらでも、期待する版にだけ、期待する濃度で出る。
- A2: Acrobat Pro の出力プレビューで、図版の特色が、本文の同じスウォッチと同じ版に出る。

## テスト設計

I1、I2、I4 は、golem-pdf のテストで content stream を読んで確かめる。
塗りの色と線の色を、次の六つから総当たりで選ぶ。

- 普通の CMYK
- `overprint-mode` が 0 の、オーバープリントの CMYK
- `overprint-mode` が 1 の、オーバープリントの CMYK
- 版一つ
- オーバープリントの版一つ
- 版二つ

それぞれを `Layout.Path` と、`Pdf.Program` の五つの描画命令で描き、描く時点の色とオーバープリントを期待値と比べる。
パスの途中に `gs` があれば失敗とする。

I3 は、変更の前の演算子の列を固定値として比べる。
I5 は、同じ総当たりの図版を PDF に書き、リソースの名前と content stream の名前を比べる。
I6 は、画面用に変えた図版どうしを比べる。

A1 は、golem-driver のテストで、fixture の本を組み、PDF から読んだ色空間と濃度を比べる。
分版した画像の濃度は、fixture の本を Shem にかけて手で確かめる。
A2 はメンテナーが手で確かめる。

## トレードオフ

塗りと線を持つパスは、オーバープリントするときに、同じパスを二度書く。
その分だけ content stream が大きくなる。
代わりに、`Layout.Path` では `OPM` の食い違いを場合分けせずに済む。

`OPM` が食い違う `FillStroke` をエラーにする案もある。
しかし、二度描けば書き手の指定どおりの版になるので、エラーにしない。

## 参考文献

- ISO 32000-1:2008, 8.2 Graphics Objects, 8.6.7 Overprint Control, 11.7.4 Overprinting and Transparency
