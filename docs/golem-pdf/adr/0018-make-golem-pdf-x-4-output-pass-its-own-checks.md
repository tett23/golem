# ADR 0018: Golem の PDF/X-4 の出力を、ISO 15930-7 の検査に通す

```text
Status: superseded-pending [{"part":"実装しないこと の フォントに無い字が .notdef を描く場合の扱い","by":["docs/golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md"],"kind":"supplement"}]
```

## 文脈

[golem-pdf ADR 0016](0016-check-generated-pdf-x-4-against-iso-15930-7.md) は、Golem が書いた印刷用の PDF を、ISO 15930-7:2010 の要件に照らして検査すると決めた。
その実装を手元の main に取り込むと、Golem の出力そのものが、二つの要件で検査に落ちた。
さらに、PDF/X-4 の要件を洗い出す調査で、検査器がまだ見ていないフォントの要件にも、Golem の出力が一つ当たることが分かった。

一つめは、ページの画像に付ける sRGB の ICC プロファイルである。
Golem が内蔵する sRGB のプロファイルは ICC の v4.3 で書かれている。
ISO 15930-7 は、ICCBased の色空間のプロファイルに、ISO 15076-1:2005（v4.2）までの版を求める。

二つめは、出力インテントの `RegistryName` と `Info` である。
Golem は、出力インテントに `OutputConditionIdentifier` と `DestOutputProfile` だけを書く。
そのため、登録簿にある印刷条件でも `RegistryName` が無く、登録簿に無い印刷条件でも `Info` が無い。

三つめは、埋め込んだ TrueType のフォントのストリームの `Length1` である。
PDF Reference 1.6 は、TrueType のフォントのストリームに `Length1` を求める。
Golem は、文字を運ぶための内部のフォントのほかには `Length1` を書かない。

フォントの要件には、もう一つ候補があった。
PDF Reference 1.6 の 5.8 節は、埋め込む TrueType のフォントに `cvt `、`prep`、`fpgm` のテーブルを常に求める。
ヒントを持たないフォントでは、Golem の出力にこの三つが無い。
しかし、InDesign も Acrobat のプリフライトも、この三つが無いことを違反にしない（調査した事項）。
PDF/X-4 の検査は、規格の文面か Acrobat のプリフライトのどちらかが違反とするものを違反とする方針である（2026-12-08 にメンテナーが決めた）。
この三つは、その例外として求めないとメンテナーが決めたので、直さない。

一つめと二つめのため、root [ADR 0596](../../adr/0596-draw-colr-glyphs-in-pdf.md) の A3（色のグリフを含む PDF が PDF/X-4 の検査を通る）のテストが落ちる。
印刷用の PDF は PDF/X-4 に適合することを売りにしているので、テストを緩めずに、出力を直す。

## 調査した事項

手元のブランチ（a598823d8、origin/main を手元の main にマージしたもの）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。
この節のリンクは、push した後に辿れる。

- ISO 15930-7:2010 の 6.4.3.3 は、ICCBased の色空間のプロファイルを、ISO 15076-1:2005、ICC.1:1998-09、ICC.1:2001-12、ICC.1:2003-09 のどれかに適合するものに限る。6.4.2.1 は、出力インテントのプロファイルにも同じ版を求める。
- ISO 15930-7:2010 の 6.4.2.1 は、次のことを決めている。
  - 印刷条件が ICC の登録簿にあるときは、`RegistryName` の値を `http://www.color.org` にする。
  - `RegistryName` は、印刷条件が登録簿にあるときだけ使う。
  - `OutputConditionIdentifier` は、PDF のテキスト文字列で書く。
  - `OutputCondition` は、常に置くことを勧める（勧告）。
  - NOTE 7 は、登録簿に無い印刷条件には、PDF Reference が `Info` を求めることを記している。
- 内蔵の sRGB のプロファイルは、ヘッダーの版を `0x04 0x30`（v4.3）と書く（[Srgb.hs の 72 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Srgb.hs#L72)）。
  プロファイルは、表示装置のクラス、RGB、XYZ の接続空間で、コードの定数から組み立てる。
  プロファイルの ID（ヘッダーの MD5）は計算せず、0 を書く（[Srgb.hs の 88 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Srgb.hs#L88)）。
  使っているタグの型は、どれも v4.2 にある。
- 出力インテントの辞書は、`Type`、`S`、`OutputConditionIdentifier`、`DestOutputProfile` だけを持ち、識別子は UTF-8 のバイト列をそのまま文字列に入れる（[Writer.hs の 865–872 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L865-L872)）。
- 印刷条件の識別子は、`style.toml` の出力インテントのパスに `JapanColor2001Coated` を含めば `JC200103`、含まなければファイルの名前の拡張子を除いた部分である（[Figures.hs の 1260 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L1260)）。
- 検査器は、`RegistryName` も `Info` も無い出力インテントを `output-condition-info` の違反にする（[X4/Color.hs の 66–70 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/X4/Color.hs#L66-L70)）。
- 検査器は、版が v4.2 より新しいプロファイルを読まず（[X4/Color.hs の 136–138 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/X4/Color.hs#L136-L138)）、描画に使うプロファイルなら `print-icc-profile` の違反にする（[X4/Draw.hs の 277 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/X4/Draw.hs#L277)）。
- `GOLEM_PD_BOOKS=1 TASTY_NO_CREATE=true cabal test all` で、43 のスイートのうち `golem-driver-pdf-test` だけが落ちた。
  落ちたのは root [ADR 0596](../../adr/0596-draw-colr-glyphs-in-pdf.md) の A3 のテストで、G09014 が 3 件出た。
- PDF Reference 1.6 の表 5.24 は、`Length1` を Type 1 と TrueType のフォントのストリームに必須とする。
- フォントのストリームの辞書は、`Length1` を内部のフォント `GolemTextCarrier` のときだけ書く（[Writer.hs の 1441–1442 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1441-L1442)）。
- Source Serif（`SourceSerifVariable-Roman.ttf`）で組んだ印刷用の PDF の `FontFile2` は、`cvt `、`prep`、`fpgm` を持たなかった。
  元のフォントも、この三つを持たない。
- InDesign 2027（22.0.0.104）は、ヒントを持たない Optima を `cvt `、`prep`、`fpgm` の無い TrueType として埋め込み、PDF/X-4 の表示を付けた。
  Acrobat 26.003 のプリフライトの「PDF/X-4 への準拠を確認」は、この PDF をエラー無しで通した（`docs/golem-pdf/research/pdf-x-4-acrobat-on-indesign.md`、未コミットの調査）。
- 今の検査器は、`Length1` を見ない。
- 次のテストは、今の出力が二つの違反を持つことを前提にしている。
  - golem-pdf のテストの `Main.hs` の 1204 行、`DrawingSpec.hs` の 153 行、`ImportSpec.hs` の 587 行、`X4ConformanceSpec.hs` の 62–64 行。
  - [docs/golem-pdf/specifications.md](../specifications.md) の 12 行は、fixture に残る `Info` の欠落と v4.3 のプロファイルを、検出の回帰テストに使うと書いている。

## 実装すること

### sRGB のプロファイルの版

内蔵の sRGB のプロファイルのヘッダーの版を、v4.2（`0x04 0x20 0x00 0x00`）にする。
タグの並びと中身は変えない。
プロファイルの ID は、今と同じく 0（計算しない）のままにする。

### 出力インテントの辞書

出力インテントの辞書に、次の項目を足す。

| 印刷条件 | `RegistryName` | `OutputCondition` | `Info` |
| --- | --- | --- | --- |
| ICC の登録簿にある（今は `JC200103` だけ） | `http://www.color.org` | 印刷条件の名前（`JC200103` なら `Japan Color 2001 Coated`） | 書かない |
| 登録簿に無い（プロジェクトが渡した ICC プロファイル） | 書かない | 識別子と同じ文字列 | 識別子と同じ文字列 |

表の「識別子」は、印刷条件の識別子（`OutputConditionIdentifier` に書く値）である。
`OutputConditionIdentifier`、`OutputCondition`、`Info` は、PDF のテキスト文字列（ASCII なら PDFDocEncoding、それ以外は BOM を付けた UTF-16BE）で書く。
書く側が登録簿にあると扱う印刷条件は、`JC200103` だけである。
検査器の一覧（`knownRegistered`）は変えない。

この項目は、Golem が書くどの出力インテントにも書く。
PDF/A を重ねた出力では、`GTS_PDFX` と `GTS_PDFA1` の二つの出力インテントの両方に、同じ項目を書く。

### TrueType のフォントのストリーム

埋め込む TrueType のフォント（`FontFile2`）のストリームの辞書には、どのフォントでも `Length1` に、圧縮する前のフォントのプログラムのバイト数を書く。

### テストと参照

PDF のバイト列が変わるので、PDF の golden、決定性のハッシュ、ビジュアルリグレッションテストの参照のうち、変わったものを作り直す。
画面用の PDF も、sRGB のプロファイルとフォントのストリームを持つので、その golden も変わる。
作り直す前と後で、ページの見た目が変わらないことを確かめる。
sRGB のプロファイルの中身（白色点、原色、応答曲線）は変えないので、色の変換の結果は変わらない。

### 仕様書

`docs/golem-pdf/specifications.md` と `docs/specifications.md` の PDF/X-4 の出力の節に、出力インテントの項目と、sRGB のプロファイルの版を書く。
`docs/specifications.md` の 206 行（PDF/A の出力インテント）にも、同じ項目を書く。
`docs/golem-pdf/specifications.md` の 12 行は、回帰テストが自分で違反の fixture を作ると書き直す。

違反を前提にしたテスト（「調査した事項」の四つ）は、違反を持つ PDF をテストの中で組み立てて、検出を確かめる形に直す。

## 実装しないこと

- ICC の登録簿の一覧を外から読み込むこと。登録簿にあると扱う印刷条件は、コードの一覧に限る。
- 利用者が渡す ICC プロファイルの版を変えること。v4.2 より新しいプロファイルは、そのまま埋め込み、プリフライトが `print-icc-profile`（G09014）で知らせる。
- 利用者が `style.toml` で `RegistryName` や `OutputCondition` を指定する仕組み。必要になったら、別の ADR で決める。
- 検査器に、`Length1` の検査を足すこと。PDF/X-4 の要件をすべて判定する検査器を決める、別の ADR で決める。
- 埋め込む TrueType のフォントに、長さ 0 の `cvt `、`prep`、`fpgm` を足すこと。InDesign も Acrobat のプリフライトも、この三つを求めない。
- フォントに無い字が `.notdef` を描く場合の扱い。
  今は、組版が警告（G08100）を出して PDF を書き、プリフライトがエラー（G09014）にする。

## 不変条件

- I1: Golem が内蔵する sRGB のプロファイルは、ヘッダーの版が v4.2 で、版のほかのバイトは今と同じである。
- I2: どの出力インテントでも、`OutputConditionIdentifier` が登録簿の一覧にあるとき、`RegistryName` は `http://www.color.org` で、`Info` は無い。
- I3: どの出力インテントでも、`OutputConditionIdentifier` が登録簿の一覧に無いとき、`RegistryName` は無く、`Info` がある。
- I4: どの出力インテントでも、`OutputConditionIdentifier` を PDF のテキスト文字列として読むと印刷条件の識別子と等しく、`OutputCondition` と `Info` は「出力インテントの辞書」の表の値と等しい。
- I5: Golem が書く印刷用の PDF の、どの `FontFile2` のストリームの辞書も `Length1` を持ち、その値は圧縮する前のフォントのプログラムのバイト数と等しい。
- I6: Golem が書く印刷用の PDF は、[golem-pdf ADR 0016](0016-check-generated-pdf-x-4-against-iso-15930-7.md) の検査で、`print-icc-profile` と `output-condition-info` の違反を出さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| Japan Color 2001 Coated の出力インテントで、画像の無い本 | `RegistryName` が `http://www.color.org`、`OutputCondition` が `Japan Color 2001 Coated`、`Info` 無し、違反なし | I2, I4, I6 |
| 同じ出力インテントで、色のグリフの画像を含む本（root [ADR 0596](../../adr/0596-draw-colr-glyphs-in-pdf.md) A3 のfixture） | sRGB のプロファイルの版が v4.2、違反なし | I1, I6 |
| ファイルの名前が ASCII の、登録簿に無いプロファイル | `RegistryName` 無し、`Info` と `OutputCondition` がファイルの名前、違反なし | I3, I4, I6 |
| ファイルの名前に日本語を含む、登録簿に無いプロファイル | 識別子、`OutputCondition`、`Info` が UTF-16BE のテキスト文字列、違反なし | I3, I4, I6 |
| PDF/A を重ねた出力（`GTS_PDFA1` の出力インテントも書く） | 二つの出力インテントの両方に同じ項目 | I2, I3, I4 |
| ヒントを持たない TrueType のフォント（Source Serif）で組んだ本 | `Length1` がある | I5 |
| ヒントを持つ TrueType のフォント（Georgia）で組んだ本 | `Length1` がある | I5 |
| 縦組みの和文の TrueType のフォントで組んだ本 | `Length1` がある | I5 |
| 文字を運ぶ内部のフォント（`GolemTextCarrier`） | `Length1` は今と同じ値 | I5 |
| CFF のフォント（`FontFile3`）で組んだ本 | `Length1` を書かない | I5 |

## 受けいれ条件

- A1: root [ADR 0596](../../adr/0596-draw-colr-glyphs-in-pdf.md) A3 のテストが、期待を変えずに通る。
- A2: 青空文庫の見本（`haru-to-shura` と `ushiyama-hotel`）と、マニュアルのビジュアルリグレッションテストで、ページの見た目が変わらない。

## テスト設計

- I5: golem-pdf のテストで、境界の表のフォントで PDF を書き、フォントのストリームの辞書と、圧縮を解いたフォントのプログラムの長さを読んで確かめる。
- I1、I2、I3、I4: golem-pdf のテストで、境界の表の入力の PDF を書き、出力インテントの辞書とプロファイルのヘッダーを読んで確かめる。
- I6、A1: golem-driver のテストで、境界の表の入力の本を組み、[golem-pdf ADR 0016](0016-check-generated-pdf-x-4-against-iso-15930-7.md) の検査に通す。
- A2: ビジュアルリグレッションテストを動かし、差が無いことを確かめる。
  PDF のバイト列の変わった参照は、差が無いことを確かめた後に作り直す。

## トレードオフ

プロファイルの版を下げると、ICC v4.3 で足された機能は使えない。
内蔵の sRGB のプロファイルは v4.2 の型だけで書いているので、失うものは無い。

書く側の登録簿の一覧をコードに持つので、登録簿に後から足された印刷条件は、一覧を直すまで登録簿に無いものとして扱われる。
その場合も `Info` を書くので、出力は ISO 15930-7 に適合する。

`cvt `、`prep`、`fpgm` を足さないので、PDF Reference 1.6 の 5.8 節の字義には反したままになる。
字義に従う検証器があれば、Golem の出力はそこで落ちる。
InDesign の出力も同じく落ちるので、印刷の受け手がその検証器を使うことは考えにくい（推測）。

## 参考文献

- Adobe Systems, PDF Reference, fifth edition, Version 1.6, 2004（表 5.24 と 5.8 節）
- Adobe Acrobat のプリフライト、「PDF/X-4 への準拠を確認」（Acrobat 26.003、プロファイルの変更日 2021-03-16）
- `ISO 15930-7:2010, Graphic technology — Prepress digital data exchange using PDF — Part 7: Complete exchange of printing data (PDF/X-4) and partial exchange of printing data with external profile reference (PDF/X-4p) using PDF 1.6`
- `ISO 15076-1:2005, Image technology colour management — Architecture, profile format and data structure — Part 1: Based on ICC.1:2004-10`
- [golem-pdf ADR 0016](0016-check-generated-pdf-x-4-against-iso-15930-7.md)
- root [ADR 0596](../../adr/0596-draw-colr-glyphs-in-pdf.md)
