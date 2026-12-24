# ADR 0793: グラデーションを、停止点のスウォッチの版で描く

Status: accepted-pending

## 文脈

グラデーションは、停止点に特色のスウォッチを書いても、その特色の版に出ない。
停止点の代替色を CMYK で補間して描くためである。
これは不具合ではなく、[root ADR 0576](0576-fill-paths-with-linear-and-radial-gradients.md) の「スウォッチの CMYK 成分を補間」するという決定による。
仕様書も、[特色と加工版](../specifications.md#特色と加工版) の節で、グラデーションでは代替色を使うと書く。

0576 を決めたとき、版の宣言はまだ無かった。
版は、後の [root ADR 0660](0660-print-plate-contract.md) が加えた。
0660 は、グラデーションの扱いを決めていない。

[root ADR 0792](0792-paint-emet-drawings-on-their-plates.md) を実装すると、図版の単色の塗りと線は特色の版に出る。
グラデーションだけを代替色のままにすると、同じ図版の中で、同じ特色が二通りの版に分かれる。
特色の濃淡をグラデーションで作る図版は、特色で刷れない。

そこで、この ADR は、グラデーションを停止点のスウォッチの版で描くと決める。
対象は、`Layout.Drawing`、`Pdf.Program`、`@path`、`[paths]` のグラデーションである。

## 調査した事項

調べたのは、main のコミット `9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605` のソースと、そのビルドの出力である。

### 今の出力

`Leaf`（代替色はシアン 60%、イエロー 90%）を停止点に持つグラデーションを `@path`、`Layout.Drawing`、`Pdf.Program` で描き、PDF のシェーディングの関数を中点で評価した。
三つの経路は同じ値になった。

| 停止点 | 期待する中点 | 今の中点 |
| --- | --- | --- |
| `Leaf` 100% から `Leaf` 0% | Leaf 50% | シアン 30%、イエロー 45% |
| `Leaf` 100% からマゼンタ 50% | Leaf 50%、マゼンタ 25% | シアン 30%、マゼンタ 25%、イエロー 45% |

`@path` で確かめたのは、二つめの行だけである。
どのシェーディングも、色空間は DeviceCMYK だった。

### 今の実装

- `@path` と `[paths]` のグラデーションは、停止点のスウォッチから CMYK の四つ組だけを取り出す（[RuleShape.hs の 267 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/RuleShape.hs#L267-L281)）。
- 図版のグラデーションは、図版の色と同じ関数で停止点を解決する（[Drawing.hs の 38 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-eval/src/Golem/Eval/File/Drawing.hs#L38-L46)）。
- 版の名前には、`Cyan`、`Magenta`、`Yellow`、`Black` を使えない（[Types.hs の 4145 行め](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-project/src/Golem/Project/Style/Types.hs#L4145-L4146)）。

### PDF の決まり

- シェーディングは一つの色空間を持ち、`Separation` と `DeviceN` も使える（ISO 32000-1 の 8.7.4.3）。
- `DeviceN` は、プロセス色の版を `Cyan`、`Magenta`、`Yellow`、`Black` の名前で含められる。
  そのときは、属性の `Process` にプロセス色の色空間と版の名前を書く（同 8.6.6.5）。
- `DeviceN` の版は 32 までである（同附属書 C）。
- `sh` は塗りの演算子なので、オーバープリントは `op` に従う。
  `OPM` は、DeviceCMYK で直接指定した色だけに適用され、シェーディングには適用されない（同 8.6.7）。

### Shem の対応

Shem 0.1.0-rc13 の `shem separate` は、`sh` のあるページを分版できない。
色空間が DeviceCMYK でも、`unsupported in page separations: shading` のエラーになる（[render.rs の 2747 行め](https://github.com/tett23/shem/blob/8dda40d/src/render.rs#L2746-L2749)）。
この版の Shem では、グラデーションの版ごとの濃度を確かめられない。
対応は [shem ADR 0142](https://github.com/tett23/shem/blob/main/docs/adr/0142-paint-axial-and-radial-shadings-on-plates.md) で決める。

この ADR と 0142 を試作した Golem と Shem で、特色のグラデーションを持つ一ページを分版した。
濃度を期待値と比べた点は、すべて 1% 以内で一致した。

## 実装すること

### 色空間と補間

グラデーションの色空間は、停止点のスウォッチから次のとおり決める。

| 停止点のスウォッチ | 色空間 |
| --- | --- |
| すべて `cmyk` | DeviceCMYK |
| すべて `plates` で、版の和集合が一つ | その版の `Separation` |
| すべて `plates` で、版の和集合が二つ以上 | 版名の順の `DeviceN` |
| `cmyk` と `plates` が混ざる | シアン、マゼンタ、イエロー、ブラックに、版名の順の版を続けた `DeviceN` |

停止点に無い版の濃度は 0 とする。
濃度は、版ごとに、隣り合う停止点の間で線形に補間する。

最後の行の `DeviceN` では、`cmyk` の停止点は、版を 0 にして 4 色の値を持つ。
`plates` の停止点は、4 色を 0 にして版の濃度を持つ。
どの停止点も代替色に置き換えない。
属性の `Process` には、DeviceCMYK と 4 色の名前を書く。

この規則は、`plates` のスウォッチから紙の白へ消えるグラデーションにも当てはまる。
白を `cmyk = [0, 0, 0, 0]` で書けば混ざる場合になり、濃度 0 の `plates` で書けば特色だけの色空間になる。

### オーバープリント

グラデーションは、停止点のスウォッチの `overprint-fill` と `overprint-mode` で描く。
一つのシェーディングは一つのオーバープリントしか持てないので、停止点の値が食い違えば誤りとする。
`overprint-fill` が偽の停止点どうしでは、`overprint-mode` の違いを問わない。
`overprint-stroke` は、塗りには使わないので比べない。

`cmyk` だけのグラデーションでは、オーバープリントしても、下のプロセス 4 色は抜ける。
`OPM` がシェーディングには適用されないので、濃度 0 の版にも 0 を描くためである。
下の特色の版は残る。
`overprint-mode = 1` の墨の文字とは結果が違うので、仕様書に書く。

### 定義の検査

次の定義を、新しいエラー G03435 とする。

- 停止点のオーバープリントが、前の節の規則で食い違う。
- 色空間の版が 32 を超える。
  `cmyk` と `plates` が混ざるときは、4 色を数に入れる。

位置は、`style.toml` では `[gradients.<名前>]` の `stops`、原稿では `@style-def gradient` の `stops` とする。
参照の無い定義も検査する。
diagnostics の文書とマニュアルの一覧に、G03435 を加える。

### 画面用 PDF と SVG

画面用 PDF と `golem svg` は、これまでどおり停止点の代替色を sRGB で補間する。

### 変わる出力

停止点がすべてオーバープリントの無い `cmyk` のスウォッチなら、PDF のバイト列を変えない。
`plates` の停止点を持つグラデーションは、印刷用 PDF の版が変わる。

この決定は、[root ADR 0576](0576-fill-paths-with-linear-and-radial-gradients.md) の「印刷用 PDF ではスウォッチの CMYK 成分を補間し」を、`plates` かオーバープリントのスウォッチを含むグラデーションについて置き換える。
仕様書の「図版の単色化とグラデーションでは、スウォッチの代替色を使う」は、図版の単色化だけの文に改める。

## 実装しないこと

- SVG と PDF のファイルの図版のグラデーションは変えない。
- `golem preflight` は、`DeviceN` を使う PDF を、検査できない要件（G09014）として報告する。
  本文の `DeviceN` でも同じなので、この扱いは変えない。
- 版ごとに違う停止点の位置や、線形でない補間は扱わない。
- Shem の `separate` をシェーディングに対応させることは、Shem の ADR で決める。

## 型とデータ構造

グラデーションの色に、版を持つものを加える。

```text
GradientColors = Rgb(List<(offset, sRGB)>)
               | Cmyk(List<(offset, Percent × 4)>)
               | Plate(overprint: Overprint,
                       inks: List<(name: Text, alternate: UInt16 × 4)>,
                       stops: List<(offset, process: Percent × 4, tints: List<Rational>)>)
```

`tints` の長さは `inks` の長さと等しく、値は 0 以上 1 以下とする。
`process` は、画面用 PDF と SVG が使う代替色である。

## 不変条件

- I1: 印刷用 PDF のシェーディングの関数を停止点の位置で評価すると、色空間の各版の値は、その停止点のスウォッチがその版に持つ濃度に等しく、スウォッチが持たない版では 0 である。
- I2: シェーディングの色空間の版の集合は、停止点の版の和集合に、`cmyk` の停止点があるときの 4 色を加えた集合に等しい。
- I3: グラデーションを描く `sh` の時点の `op` は、停止点の `overprint-fill` に等しい。
- I4: 停止点がすべてオーバープリントの無い `cmyk` のスウォッチなら、PDF のバイト列がこの変更の前と一致する。
- I5: 画面用 PDF のシェーディングは、停止点を代替色の `cmyk` のスウォッチに置き換えたものと一致する。
- I6: 停止点のオーバープリントが食い違う定義と、版が 32 を超える定義からは、PDF を書かない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 停止点が二つとも同じ版 | `Separation` | I1, I2 |
| 濃度 100% から 0% の同じ版 | `Separation`。終点は 0 | I1 |
| 版の違う二つの停止点 | 二つの版の `DeviceN` | I1, I2 |
| 三つの停止点の、中央だけにある版 | 両端で 0 | I1 |
| `cmyk` と版一つ | 五つの版の `DeviceN` | I1, I2 |
| 版が 32 | 描く | I2, I6 |
| 版が 33 | G03435 | I6 |
| 版が 28 と `cmyk` | 描く | I2, I6 |
| 版が 29 と `cmyk` | G03435 | I6 |
| `overprint-fill` が真と偽 | G03435 | I6 |
| `overprint-fill` がどちらも偽で、`overprint-mode` が違う | 描く | I3, I6 |
| すべて `cmyk` | バイト列が変わらない | I4 |

## 受けいれ条件

- A1: `@path`、`Layout.Drawing`、`Pdf.Program` のどれでも、`Leaf` 100% からマゼンタ 50% へのグラデーションの中点が、Leaf 50% とマゼンタ 25% だけになる。
- A2: Acrobat Pro の出力プレビューで、特色だけのグラデーションがプロセスの版に出ない。
- A3: 停止点が `cmyk` と `plates` の両方のグラデーションを持つ PDF/X-4 が、Acrobat Pro のプリフライトに合格する。

## テスト設計

I1 と I2 は、golem-pdf のテストで確かめる。
停止点を次の五つから二つまたは三つ選ぶ、すべての列について、書いた関数を停止点で評価して比べる。

- 普通の CMYK
- 版一つ
- 同じ版の濃度 0
- 別の版
- 版二つ

I3 は content stream の `gs` と `sh` の順を読んで確かめる。
I4 は既存のグラデーションのテストの固定値が変わらないことで確かめる。
I5 は画面用に変えたグラデーションどうしを比べる。
I6 は golem-project と golem-eval のテストで、表の境界の定義を読ませて確かめる。

A1 は、golem-driver のテストで、三つの経路の PDF を読んで確かめる。
A2 と A3 は、メンテナーが手で確かめる。

## トレードオフ

`cmyk` と `plates` が混ざるグラデーションを、エラーにする案がある。
色空間が単純になり、`Process` を持つ `DeviceN` を書かずに済む。
しかし、特色から墨やプロセス色へ移るグラデーションは、印刷の表現としてふつうに使う。
版の濃度も一意に決まるので、エラーにする理由は無い。

一方、この `DeviceN` を、すべての RIP が同じように扱うかは確かめていない。
A3 で合格しなければ、混ざる場合をエラーにする案に戻す。

混ざる場合を代替色で描く案は採らない。
書き手が特色を指定したのに、別の版に黙って出るためである。

## 参考文献

- ISO 32000-1:2008, 8.6.6.5 DeviceN Colour Spaces, 8.6.7 Overprint Control, 8.7.4.3 Shading Dictionaries, Annex C
