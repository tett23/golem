# ADR 0019: Golem の PDF/X-4 の出力を、0017 の判定の決定に合わせる

Status: superseded-pending [{"part":"実装すること の CID キーの CFF","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"},{"part":"実装すること の diagnostic","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"},{"part":"不変条件 の I8","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"},{"part":"テスト設計 の I8","by":["docs/golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md"],"kind":"replace"}]

## 文脈

[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) は、PDF/X-4 のファイルの要件を、規格の本文か Acrobat のプリフライトが違反とする形を違反とし、決まらない事柄は厳しく読む方針で判定すると決めた。
その方針で決めた 86 項目の判定の決定のうち、3 項目は、Golem 0.1.0-rc4 の今の書き出しを不適合にする（[最終の決定](../research/pdf-x-4-final-decisions.md) の「Golem の今の出力を落とす決定」）。
D-043（名前キーの CFF）は x4-ss4 の出力に、D-034（幅の丸め）は x4-georgia の出力に当たる。
D-044（.notdef の描画）は、この 3 本には当たらず、フォントにグリフの無い文字を G08100 の警告にして PDF を書く振る舞いに当たる。
Acrobat の検証では、3 本の出力はどれもエラーが 0 件だった。
しかし、方針では、Acrobat が通したことは適合の根拠にならない。

メンテナーは、2026-12-08 に、この 3 項目を、表の「Golem が変えること」のとおりに直すと決めた。
また、送りが有限の小数で書けないグリフを使う PDF は PDF/X-4 にできない、という D-034 の帰結を受け入れた。

この決定は、三つの ADR の決めたことを改める。

- [golem-pdf ADR 0011](0011-cff-fontfile3-subtype.md) は、名前キーの CFF も `CIDFontType0C` で書く形を、ISO 32000-1 の 9.7.4.2 の二つ目の場合に当たる、規格が定める形と読んだ。
  D-043 は、PDF Reference 1.6 の表 5.23 が `CIDFontType0C` を Type 0 の CIDFont のプログラムに限ることから、名前キーの CFF は `OpenType` でだけ埋め込めると厳しく読んだ。
  0017 の方針では、読みが割れるときは厳しい読みを採るので、0011 の「埋め込みの形」をこの ADR で改める。
- [root ADR 0081](../../adr/0081-missing-glyphs-warn-in-build.md) は、G08100 を dev では警告にし、PDF を書くと決めた。
  D-044 は、PDF/X-4 の出力ではこれをエラーにするので、0081 の「重大度と出力」に、PDF/X-4 の出力の場合を足す。
- [golem-pdf ADR 0018](0018-make-golem-pdf-x-4-output-pass-its-own-checks.md) は、フォントに無い字が `.notdef` を描く場合の扱いを、実装しないことに挙げて先送りした。
  この ADR は、その扱いを PDF/X-4 の出力について決める。

縦組みの出力は、3 本のどれにも無く、判定の決定 D-041（`W2` と `DW2` を、VORG の縦の原点と vmtx の縦の送りと比べる）を満たすかを確かめていない。
今の書き出しは、縦の位置のベクトルと `DW2` を決め打ちの値で書いているので、この ADR で合わせて直す。

## 調査した事項

- 名前キーの CFF：Golem は、CFF のフォントプログラムを、`FontFile3` の `CIDFontType0C` として書き、`CIDFontType0` の CIDFont から指す（[Writer.hs の 1395–1439 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1395-L1439)）。
  Golem 0.1.0-rc4 が SourceSerif4 で組んだ PDF の obj 13 の CFF は、Top DICT に ROS の演算子（12 30）を持たない、名前キーの CFF だった（[最終の決定](../research/pdf-x-4-final-decisions.md) の D-043）。
  判定の決定 D-043 は、名前キーの CFF を `CIDFontType0C` に入れる形を違反とした。
- .notdef の描画：フォントにグリフの無い文字は、G08100 とし、グリフ 0 で描く。
  G08100 は、dev では警告、prod ではエラーで、prod では PDF を書かない（[Driver.hs の 1743–1775 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-driver/src/Golem/Driver.hs#L1743-L1775)、`docs/diagnostics.md` の G08100 の節）。
  `docs/diagnostics.md` の「重大度がプロファイルで変わるコード」の段落は、G08100 を、dev では警告、prod ではエラーになる六つのコードの一つに挙げる。
  判定の決定 D-044 は、.notdef を参照する PDF を PDF/X-4 として書かないとした。
  Acrobat も、.notdef を参照する InDesign の PDF を指摘した。
- 幅：Golem は、グリフの送りを 1000/unitsPerEm 倍して整数に丸め、`W` に書く（[FontProvider.hs の 726 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L726)、[Writer.hs の 1419 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1419)）。
  Georgia の 22 グリフのすべてで、フォントの送りとの差が出て、最大は 0.484375/1000 em だった（[フォントの規則](../research/pdf-x-4-font-rules.md) の F-27）。
  判定の決定 D-034 は、6.5.3 の幅の整合に、単位を換算した後の完全な一致を求めた。
  判定の決定 D-010 は、小数部が 6 桁を超える実数を違反にしない。
- 縦の幅：Golem は、縦組みのフォントの `DW2` を [880 -1000] と書き、`W2` に、縦の送りと、位置のベクトル（500、880）を決め打ちで書く（[Writer.hs の 1422–1426 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1422-L1426)）。
  縦の送りも、1000/unitsPerEm 倍して整数に丸める（[FontProvider.hs の 727 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L727)）。
  Golem の縦組みの出力が D-041 を満たすかは、確かめていない。
- CI の PDF/X-4 の出力：[scripts/ci/conformance-pdfs.sh](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/scripts/ci/conformance-pdfs.sh) は、kanikosen、tempest、figures、conformance、languages の本に出力インテントを足し、`--profile` を付けない dev で組む。
  一部の本は、和文に Noto Serif JP を、欧文に Source Sans Pro（名前キーの CFF）を使う。
  root [ADR 0081](../../adr/0081-missing-glyphs-warn-in-build.md) は、tempest が G08100 の警告を出しうると書いている。
  これらの本が今 G08100 を出すかは、確かめていない。
- G08134 と G08135 は、docs と modules のどこにも使われていない（`git grep -n "G08134\|G08135" a598823d8` が 0 件）。

リンクのハッシュ a598823d8 は、origin/main を手元の main にマージしたコミットで、まだ GitHub に push していない。

## 実装すること

### CID キーの CFF

`CIDFontType0C` として書く CFF は、どれも CID キーの CFF にする。
名前キーの CFF は、書く前に、次の CID キーの CFF に直す。

- Top DICT に ROS（`Adobe`、`Identity`、0）と `CIDCount`（グリフの数）を足し、`Encoding` と `Private` を除く。
- `charset` は、CID とグリフの番号を同じにする。
- `FDArray` は、元の Private DICT を持つ Font DICT を一つ持ち、`FDSelect` は、すべてのグリフをその Font DICT に当てる。
- グリフの番号は変えない。
- 輪郭の charstring は変えない。
  ただし、seac の形の `endchar`（引数が四つの `endchar`）を持つ charstring は、名前キーの CFF の StandardEncoding に依るので、基のグリフの輪郭に、付けるグリフの輪郭を `endchar` の adx と ady だけずらしてつないだ charstring に置き換え、そのグリフのヒントを除く。
  seac の形の `endchar` が指す基のグリフと付けるグリフは、サブセットに残す。

seac の形の `endchar` が指すグリフが元のフォントに無いときは、新しい G08135（エラー）とし、PDF を書かない。

CIDFont の `CIDSystemInfo` は、直した CFF の ROS と同じにする。
元から CID キーの CFF は、今のまま書く。
この直しは、PDF/X-4 の出力に限らず、すべての PDF の出力に当てる。

### .notdef を描く PDF を PDF/X-4 として書かない

PDF/X-4 の出力（`style.toml` の `[color] intent` があるときの `pdf` のターゲット）では、G08100 を、dev でもエラーにし、PDF を書かない。
PDF/X-4 でない出力の G08100 の重大度は、今のまま（dev では警告、prod ではエラー）とする。

### 幅をちょうどの値で書く

`W` には、グリフの送りの 1000/unitsPerEm 倍を、ちょうどの値で書く。
その値は有理数で求め、有限の小数で書ける値は、その小数の最後の桁まで書く。
整数の値は、整数で書く。

送りの 1000/unitsPerEm 倍が有限の小数にならないグリフがあるときは、次のとおりとする。

- PDF/X-4 の出力では、新しい G08134（エラー）を、そのグリフを使った最初の位置に、フォントとグリフごとに一つ出し、PDF を書かない。
- PDF/X-4 でない出力では、小数部を 6 桁に、最も近い値へ丸め（ちょうど中間は偶数の側へ丸める）、小数部の末尾の 0 を除いて書く。
  この丸めを、以下では「6 桁の丸め」と呼ぶ。

### 縦の幅をフォントの値で書く

縦組みのフォントでは、使ったすべてのグリフについて、`W2` に次の三つを書く。

- 縦の送り：vmtx の縦の送りの 1000/unitsPerEm 倍の符号を変えたもの。
- 位置のベクトルの x：横の送りの 1000/unitsPerEm 倍の半分。
- 位置のベクトルの y：VORG があればそのグリフの縦の原点の、無ければ輪郭の yMax と vmtx の上の余白の和の、1000/unitsPerEm 倍。
  輪郭の yMax は、TrueType では glyf の値、CFF では charstring から求めた外接矩形の上端とする。

`DW2` には、グリフ 0（.notdef）の縦の送りと位置のベクトルの y を、`W2` と同じ求め方で書く。
D-041 は `DW2` を vmtx の縦の送りと VORG の縦の原点と比べるので、決め打ちの値でなく、フォントのグリフ 0 の値を既定にする。

`W2` と `DW2` の値は、幅と同じく、ちょうどの値で書く。
有限の小数にならない値は、PDF/X-4 の出力では G08134 とし、PDF/X-4 でない出力では 6 桁の丸めで書く。
`DW2` の値が有限の小数にならないときは、グリフ 0 の G08134 とし、その位置は、そのフォントを縦組みで使った最初の文字とする。

vmtx を持たないフォントを縦組みに使うときの今の扱いは変えない。
そのフォントでは D-041 が比べる vmtx が無いので、その扱いは 0017 の台帳で決める。

### CI の入力

`scripts/ci/conformance-pdfs.sh` の本は PDF/X-4 の出力なので、この変更の後は、G08100 が出るとその本を組めない。
実装の変更で、この本を組み、G08100 が出ないことを確かめる。
出るときは、同じ変更で、その本のフォントを、その字を持つフォントに替える。

名前キーの CFF を直し、幅を変えるので、PDF の golden と決定性の参照の値が変わる。
同じ変更で作り直す。

### diagnostic

`docs/diagnostics.md` に G08134 と G08135 の節を足す。

G08134 の節は次のとおりである。

- **名前**：フォントの寸法をちょうどの値で書けません
- **重大度**：エラー
- **条件**：PDF/X-4 の出力で、`W` か `W2` か `DW2` に書く値（グリフの送り、縦の送り、縦の原点の 1000/unitsPerEm 倍）が有限の小数にならない。
- **位置**：そのグリフを使った最初の文字。`DW2` のときは、そのフォントを縦組みで使った最初の文字。
- **まとめ**：フォントとグリフごとに一つ。`DW2` はグリフ 0 として数える。

G08135 の節は次のとおりである。

- **名前**：CFF の合成のグリフの部品がフォントにありません
- **重大度**：エラー
- **条件**：名前キーの CFF を CID キーに直すとき、seac の形の `endchar` が指す基のグリフか付けるグリフが、元のフォントに無い。
- **位置**：そのグリフを使った最初の文字。
- **まとめ**：フォントとグリフごとに一つ。

G08100 の節には、PDF/X-4 の出力では dev でもエラーにすることを書く。
「重大度がプロファイルで変わるコード」の段落には、G08100 が PDF/X-4 の出力ではプロファイルによらずエラーになることを書く。

### 仕様書

`docs/golem-pdf/specifications.md` のフォントの埋め込みの節に、CID キーの CFF、ちょうどの値の幅、縦の幅を書く。
`docs/specifications.md` の PDF/X-4 の節と、G08100 の重大度を書いた箇所を直す。

### ステータスの記録

この ADR を採択するコミットで、次の ADR のステータスの行に要素を足す。

- [golem-pdf ADR 0011](0011-cff-fontfile3-subtype.md)：`{"part":"実装すること の 埋め込みの形","by":["docs/golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md"],"kind":"replace"}`
- root [ADR 0081](../../adr/0081-missing-glyphs-warn-in-build.md)：`{"part":"実装すること の 重大度と出力","by":["docs/golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md"],"kind":"supplement"}`
- [golem-pdf ADR 0018](0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)：`{"part":"実装しないこと の フォントに無い字が .notdef を描く場合の扱い","by":["docs/golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md"],"kind":"supplement"}`

## 実装しないこと

- 名前キーの CFF を `FontFile3` の `OpenType` に包むこと。CID キーに直すほうが、今の CIDFont の形を保てる。
- 有限の小数にならない寸法を持つフォントを、PDF/X-4 の出力で使えるようにすること。メンテナーは、その帰結を受け入れた。
- TrueType に cvt、prep、fpgm の表を足すこと。[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) の方針 4 の例外により要らない。
- PDF/X-4 でない出力で、名前キーの CFF のままにする選択肢を残すこと。
- `FontDescriptor` の `Ascent`、`Descent`、`CapHeight`、`FontBBox` の書き方を変えること。D-034 と D-041 は、これらを比べない。

## 不変条件

- I1: Golem が書くすべての `CIDFontType0C` の CFF は、Top DICT に ROS を持ち、`Encoding` と `Private` を持たない。
- I2: CID キーに直した CFF で、どの CID の輪郭も、直す前の同じ番号のグリフの輪郭と等しい。
- I3: PDF/X-4 の出力で、グリフ 0 を描く文字があるときは、G08100 のエラーが出て、PDF は書かれない。
- I4: 書いた `W` の各値は、フォントの送りの 1000/unitsPerEm 倍とちょうど等しい。ただし、PDF/X-4 でない出力で有限の小数にならないときは、その値の 6 桁の丸めと等しい。
- I5: PDF/X-4 の出力で、`W`、`W2`、`DW2` に書く値の一つでも有限の小数にならないときは、G08134 がフォントとグリフごとに一つ（`DW2` はグリフ 0 として数える）出て、PDF は書かれない。
- I6: 縦組みのフォントの `W2` は、使ったすべてのグリフを持ち、`W2` と `DW2` の値は「縦の幅をフォントの値で書く」の値とちょうど等しい。ただし、PDF/X-4 でない出力で有限の小数にならないときは、その値の 6 桁の丸めと等しい。
- I7: unitsPerEm が 1000 か 2048 のフォントだけを使う原稿では、PDF/X-4 の出力で G08134 は出ない。
- I8: seac の形の `endchar` が指すグリフが元のフォントに無いときは、G08135 が出て、PDF は書かれない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 名前キーの CFF の OpenType で組んだ PDF | CFF の Top DICT に ROS、`Encoding` と `Private` は無い、輪郭はグリフごとに等しい | I1, I2 |
| CID キーの CFF の OpenType で組んだ PDF | CFF は今のまま | I1 |
| seac の形の `endchar` を持つ名前キーの CFF | 置き換えた charstring の輪郭は、元の合成の輪郭と等しい | I2 |
| seac の形の `endchar` が無いグリフを指す名前キーの CFF | G08135 が一つ、PDF なし | I8 |
| PDF/X-4 の出力、dev、グリフの無い文字が一つ | G08100 のエラーが一つ、PDF なし | I3 |
| PDF/X-4 でない出力、dev、グリフの無い文字が一つ | G08100 の警告が一つ、PDF あり | I3 |
| unitsPerEm 2048、送り 1229 のグリフ | `W` の値 600.09765625 | I4, I7 |
| unitsPerEm 1000、送り 600 のグリフ | `W` の値 600 | I4, I7 |
| unitsPerEm 1536、送り 1 のグリフ、PDF/X-4 の出力 | G08134 が一つ、PDF なし | I5 |
| unitsPerEm 1536、送り 1 のグリフ、PDF/X-4 でない出力 | `W` の値 0.651042 | I4 |
| 同じ有限でないグリフを三度使う、PDF/X-4 の出力 | G08134 は一つ | I5 |
| VORG を持つ縦組みのフォント | `W2` の y はそのグリフの縦の原点の換算値、`DW2` はグリフ 0 の縦の送りと縦の原点の換算値 | I6 |
| グリフ 0 の縦の送りだけが有限の小数にならない縦組みのフォント、PDF/X-4 の出力 | G08134 が一つ、PDF なし | I5 |
| VORG を持たない縦組みの TrueType | `W2` の y は glyf の yMax と上の余白の和の換算値 | I6 |
| VORG を持たない縦組みの CFF | `W2` の y は charstring の外接矩形の上端と上の余白の和の換算値 | I6 |

## 受けいれ条件

- A1: [acrobat-x4-probes/](../research/acrobat-x4-probes/) の x4-ss4、x4-georgia、x4-tag の記録に当たる三つの出力を、この変更の後の Golem で組み直し、Acrobat の「PDF/X-4 への準拠を確認」にかけると、どれもエラーが 0 件である。
  この 3 本は変更の前から 0 件なので、A1 は、この変更が Acrobat の判定を悪くしないことを確かめる。
  x4-georgia と x4-tag の PDF はリポジトリに無いので、メンテナーは、組み直した入力（プロジェクトとフォント）を記録に書く。
  結果は `docs/audits/` に記録する。
- A2: 見た目の回帰テストと青空文庫の見本の見た目が、この変更の前と変わらない。

## テスト設計

- I1、I2 は、golem-pdf のテストで、名前キーの CFF を持つテストのフォントを直し、Top DICT を読み、CID ごとの輪郭を、元のグリフの輪郭と比べて確かめる。seac の形の `endchar` を持つテストのフォントも使う。
- I3、I5、I8 は、golem-cli のテストで、PDF/X-4 と PDF/X-4 でない出力を dev と prod で組み、diagnostic と PDF の有無を確かめる。I5 には、unitsPerEm を 1536 にしたテストのフォントを使う。
- I4、I6、I7 は、golem-pdf のテストで、書いた `W`、`W2`、`DW2` を読み、フォントの hmtx、vmtx、VORG、glyf、CFF から求めた値と、有理数で比べる。
- テストの名前は `golem-pdf ADR 0019 I<番号>: …` とする。
- A1 は、メンテナーが Acrobat で確かめ、手順と結果を記録する。
- A2 は、今の見た目の回帰テストと、青空文庫の見本の比較で確かめる。

## トレードオフ

名前キーの CFF を CID キーに直す処理を、Golem に持つ。
処理は、Top DICT の書き換え、`charset`、`FDArray`、`FDSelect` を足すこと、seac の形の `endchar` の置き換えに限られる。
seac の形の `endchar` を置き換えたグリフは、ヒントを失う。

幅をちょうどの値で書くので、`W` の数字が長くなり、PDF が少し大きくなる。
unitsPerEm が 2048 なら、小数部は 8 桁以内に収まる。

PDF/X-4 の出力では、dev でもグリフの無い文字で PDF が出なくなる。
組む途中で PDF を見たい利用者は、PDF/X-4 でない出力（`style.toml` の `[color] intent` を外す）で組む。

## 参考文献

- [golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) と [最終の決定](../research/pdf-x-4-final-decisions.md)
- [golem-pdf ADR 0011](0011-cff-fontfile3-subtype.md)、[golem-pdf ADR 0018](0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)、[root ADR 0081](../../adr/0081-missing-glyphs-warn-in-build.md)
- Adobe, PDF Reference, sixth edition, version 1.6（2004）、5.6.3、5.8 と表 5.23。
- Adobe, The Compact Font Format Specification, Technical Note #5176。
- Adobe, The Type 2 Charstring Format, Technical Note #5177（`endchar` の seac の形）。
- Microsoft, OpenType specification の VORG と vmtx の表。
