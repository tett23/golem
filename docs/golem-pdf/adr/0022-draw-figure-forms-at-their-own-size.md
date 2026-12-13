# ADR 0022: 図版の Form XObject を、単位の正方形に縮めずに元の大きさで書く

Status: superseded-pending [{"part":"固定の小数桁数と I2 および対応するテスト","by":["docs/golem-pdf/adr/0023-bound-figure-form-placement-rounding.md"],"kind":"replace"}]

## 文脈

golem-pdf は、PDF の図版（[golem-pdf ADR 0008](0008-pdf-figures.md)）と、SVG や TikZ から描いた図版（[golem-pdf ADR 0009](0009-svg-figures.md)）を、Form XObject として書く。
今の書き手は、どちらの Form の `Matrix` も、図版の枠を 1 × 1 の単位の正方形に写す行列にしている。
置く側の `cm` は、その単位の正方形を、ページの上の矩形の大きさに引き伸ばす。
画像の XObject と同じ置き方であり、合わせた変換は [golem-pdf ADR 0008](0008-pdf-figures.md) のとおり、枠を矩形に合わせる。

しかし、macOS のプレビューで開くと、この形の図版の細い線が崩れる。
指示者（tett23）は 2026-12-10 に、数学の見本の本（category）の図 2.4 で、次の崩れを見つけた。

- tikz-cd の等号の二重線が、細い 2 本の線ではなく、1 本の太い黒の帯になる。
- 細い矢印の軸が太い帯になり、矢じりが欠ける。

同じ PDF を PDFKit で高い解像度に描いた画像では、崩れは出ない。
そのため、内容のストリームは正しく、プレビューの描き方と、単位の正方形の `Matrix` の組み合わせで崩れると見られる。
この ADR は、図版の Form を元の大きさで書き、縮める量を置く側の `cm` に移すことを決める。

## 調査した事項

- 下のコードの位置は、local main の 7240b09ec のファイルと関数の名前で書く。
  7240b09ec はまだ GitHub に push していないので、コミットのハッシュを含む URL では書けない。
- 今の書き手は、描いた図版の Form の `Matrix` を `[1/w 0 0 1/h 0 0]`（`w` と `h` は図版の大きさ）にし、置く `cm` を `[W 0 0 H x y]`（`W` と `H` は置く矩形の大きさ）にしている（`modules/golem-pdf/src/Golem/Pdf/Writer.hs` の `drawnObject` と、`Mark` の `Form` を書く節）。
  PDF の図版の Form も、`Rotate` で回した切り抜きの枠を単位の正方形に写す（同じファイルの `formObject`）。
  テストは、この行列を固定している（`modules/golem-pdf/test/DrawingSpec.hs` の「the Form XObject of a drawing has its size as BBox and a Matrix to the unit square」、`modules/golem-pdf/test/ImportSpec.hs` の「the Matrix of a PDF figure maps its crop box, turned by Rotate, to the unit square」）。
- 崩れた図 2.4 の内容のストリームでは、二重線は太さ 2.7 pt の黒の線と、その上の太さ 1.9 pt の白（CMYK 0 0 0 0）の線で描かれている。
  矢印の軸は太さ 0.4 pt の線で、どの線も `q` と `Q` で囲まれ、太さと色を自分で指定している。
  オーバープリントの指定と、出力インテントは無い。
  Form の `Matrix` は `[0.0154679041 0 0 0.0186807644 0 0]` だった。
- 試作の proto-math のブランチで、Form の `Matrix` に 100 を掛け、置く `cm` の後ろに `0.01 0 0 0.01 0 0 cm` を足した（Form が 100 pt 四方に写る形）。
  PDF の図版の `Matrix` では、平行移動の成分にも 100 を掛けた。
  このコミットは使い捨てのブランチだけにあるので、ハッシュは書かない。
  組み直した PDF をプレビューで開くと、二重線は細い 2 本になり、矢印の軸は細く、矢じりも欠けなかった。
  PDFKit で描いた画像は、変える前も後も崩れなかった。
- 推測：プレビューは、Form XObject を `Matrix` が写す大きさで一度画素にしてから、引き伸ばして重ねている。
  1 pt 四方では、どの線も 1 画素ほどになり、白い線が黒い線と同じ画素に重なって消え、細い線が引き伸ばされて太くなる。
  プレビューの中の処理は確かめていない。
- 大きさが 0 の図版は、読み込みの側が拒む。
  PDF の図版は golem-pdf の `importPage` が、SVG は golem-svg の `rootGeometry` が、ページや図の大きさの誤りとする。
  書き手の `drawnObject` と `formObject` は、0 を確かめずに `1 / w` を計算している。
- Form XObject を含む golden は、`modules/golem-driver/test/golden/` の `pdf-figures.txt`、`pdf-complex-horizontal.txt`、`pdf-complex-vertical.txt` の三つである。
  視覚の回帰の検査（`scripts/visual/check.sh`）は、各ページを描いた画素の SHA-256 を、しきい値なしで比べる。
- X4 の検査器とプリフライトは、Form の `Matrix` を読まない。
  golem-driver のテストで、`Do` の前の `cm` を単位の正方形として読むものは、画像の検査だけである。
- [golem-pdf ADR 0009](0009-svg-figures.md) は、`preserveAspectRatio` と上下の反転を Form の `Matrix` で表すと書いている。
  今のコードは、その行列を描く項目に掛け、Form の `Matrix` には大きさの変更だけを残している。
- PDF の仕様（ISO 32000-1 の 8.10.1）は、Form の `Matrix` の大きさを決めていない。
  `Matrix` が単位行列でも、`cm` で縮めても、描く結果は同じ変換で表せる。

## 実装すること

- 描いた図版（[golem-pdf ADR 0009](0009-svg-figures.md)）の Form の `Matrix` は、単位行列にする。
  `BBox` は今のまま、図版の大きさ `[0 0 w h]` とする。
- PDF の図版（[golem-pdf ADR 0008](0008-pdf-figures.md)）の Form の `Matrix` は、`Rotate` の回転と、切り抜きの枠の原点を `(0, 0)` に動かす平行移動だけにし、大きさを変えない。
  切り抜きの枠を `(x0, y0)` から `(x1, y1)` とし、`w = x1 - x0`、`h = y1 - y0` とすると、`Matrix` は `Rotate` が 0 で `[1 0 0 1 -x0 -y0]`、90 で `[0 -1 1 0 -y0 x1]`、180 で `[-1 0 0 -1 x1 y1]`、270 で `[0 1 -1 0 y1 -x0]` である。
  今の行列から、大きさの変更だけを除いた形である。
  回した後の枠の幅と高さ `w'` と `h'` は、0 と 180 では `w` と `h`、90 と 270 では `h` と `w` である。
- 図版を置く `cm` は、`[W/w' 0 0 H/h' x y]`（描いた図版では `w' = w`、`h' = h`）にする。
  置く矩形の大きさで縦横を別々に伸ばすことは、今と同じである（[golem-pdf ADR 0008](0008-pdf-figures.md) の「縦横の比を保たずに合わせる」）。
- `cm` の拡大の二つの数は、`Matrix` と同じく小数 10 桁で書く。
  平行移動の二つの数は、今のとおり `num`（小数 4 桁）で書く。
  拡大を `num` の 4 桁で書くと、たとえば 300 pt の図版を 153.0709 pt に置くときに約 0.011 pt ずれるので、使わない。
- `Matrix` も小数 10 桁で書く（今と同じ）。
- 大きさが 0 の図版は読み込みの側が拒むので、書き手には来ない。
  書き手は 0 を確かめない。
  置く矩形の幅か高さが 0 のときは、`cm` の拡大が 0 になり、図版は見えない。
  今と同じ振る舞いである。
- 上の二つのテストを、この ADR の形に書き直す。
  PDF の出力を固定している golden は、作り直す。
- `scripts/visual/check.sh` で視覚の回帰を確かめ、ページの画素のハッシュが変わったら、`--accept` で参照（`scripts/visual/pages/`）を書き直し、変わったページと理由をコミットに書く。
- 作例 `examples/driver/figures` に、細い線の図版を二つ足す。
  一つは、太さ 2.7 pt の黒の線に太さ 1.9 pt の白の線を重ねた二重線と、太さ 0.4 pt の矢印を描く SVG である。
  もう一つは、太さ 0.4 pt と 0.1 pt の線を描く小さな PDF の図版である。
  この PDF は、視覚の回帰の検査が読める範囲（`scripts/visual/pdf-subset.txt`）の演算子とフォントだけで手で書く。
  既存の `modules/golem-driver/test/fixtures/figures-external/libreoffice-draw.pdf` は、範囲の外の TrueType のフォントと演算子（`W*`、`f*`、`gs`）を含むので使わない。
  A2 はこの作例で確かめる。
- 採択のときに、[golem-pdf ADR 0009](0009-svg-figures.md) のステータスの行に、Form の `Matrix` の部分をこの ADR が置き換えることを記録する。
- `docs/golem-pdf/specifications.md` に、Form の `Matrix` と置く `cm` の形を書く。

## 実装しないこと

- 画像の XObject の置き方。
  画像は 1 × 1 の単位の正方形に描かれるもので、PDF の仕様の決まりである。
- [root ADR 0051](../../adr/0051-reuse-repeated-pdf-content-streams.md) の内側の Form（`Matrix` はすでに単位行列）。
- HTML と EPUB の SVG。
  Form XObject を使わない。
- プレビューの描き方を確かめること。
  Apple の実装は読めない。

## 型とデータ構造

Form の内部変換と配置時の変換を別々に持つ。

```text
Matrix = [Rational; 6]
Placement = {bbox: [Rational; 4], formMatrix: Matrix, placementMatrix: Matrix}
```

## 不変条件

- I1: 図版の Form XObject の `Matrix` の線形の部分は、描いた図版では `[1 0 0 1]`、PDF の図版では `Rotate` の 0、90、180、270 に応じて `[1 0 0 1]`、`[0 -1 1 0]`、`[-1 0 0 -1]`、`[0 1 -1 0]` である。
- I2: 置く `cm` と Form の `Matrix` を合わせた変換は、今の書き手（単位の正方形に写す `Matrix` と、`[W 0 0 H x y]` の `cm`）を合わせた変換と、`BBox` の四隅の写り先が 0.001 pt 以内で一致する。
- I3: 同じ入力からは、同じバイト列の PDF が出る（[golem-pdf ADR 0001](0001-deterministic-pdf-writer.md)）。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 20 × 10 の描いた図版を 20 × 10 に置く | `Matrix` は単位行列、`cm` の拡大は 1 と 1 | I1, I2 |
| 20 × 10 の描いた図版を 40 × 5 に置く | `cm` の拡大は 2 と 0.5 | I1, I2 |
| 1 × 1 の描いた図版を 1 × 1 に置く | `Matrix` は単位行列、`cm` の拡大は 1 と 1 | I1, I2 |
| 300 × 180 の描いた図版を 153.0709 × 91.8425 に置く | 四隅の写り先が今と 0.001 pt 以内で一致する | I2 |
| 2384 × 3370 の PDF の図版を 10 × 10 に置く | 四隅の写り先が今と 0.001 pt 以内で一致する | I2 |
| 1000 × 1000 の描いた図版を 10 × 10 に置く | `cm` の拡大は 0.01 | I1, I2 |
| 枠 (10, 20)-(110, 70) で `Rotate` が 0、90、180、270 の PDF の図版を 50 × 40 に置く | 四つとも I1 の行列で、四隅の写り先が今と一致する | I1, I2 |
| 同じ文書を二度書く | 同じバイト列 | I3 |

## 受けいれ条件

- A1: I1 から I3 を確かめるテストが通る。
- A2: 手で確かめる。
  作例 `examples/driver/figures` の PDF を macOS のプレビューで開き、二重線が細い 2 本に、矢印の軸が細い線に見え、矢じりが欠けないこと、PDF の図版の細い線が太らないことを確かめる。
- A3: 作例 `examples/driver/figures`、`complex-horizontal`、`complex-vertical` を、変える前の main と変えた後で組んだ PDF を、PDFKit で 300 dpi に描いて比べる。
  どのページでも、どれかのチャンネルの差が 64 以上の画素が、ページの画素の 0.01% 以下である。

## テスト設計

A1 は `golem-pdf ADR 0022 I1, I2, I3: form placement` の結果を境界の表と照合する。

- I1, I2: golem-pdf のテストで、上の表の入力ごとに文書を書き、Form の `Matrix` と、置く `cm` を読み出して、`Matrix` の線形の部分と、四隅の写り先を今の式で計算した値と比べる。
  テストの名前の先頭に `golem-pdf ADR 0022 I1: ` などを置く。
- I3: 同じ文書を二度書いて、バイト列を比べる。
- A2: 作例 `examples/driver/figures` を `golem build` で組み、出た PDF をプレビューで開く。
  「ウィンドウに合わせる」の大きさで、足した二つの図版を見る。
  メンテナーか実装の担当が確かめ、結果を実装のコミットに書く。
  確かめるまでは、ロードマップの「手で確かめる項目」に載せる。
- A3: 使い捨ての Swift のスクリプト（リポジトリにはコミットしない）で、三つの作例の変える前と後の PDF を描き、ページごとに差のある画素の割合を数え、最大の値を実装のコミットに書く。

## トレードオフ

- PDF の出力のバイト列が変わり、図版を含む golden を作り直す。
  描く結果は、PDF の仕様の上では変わらない。
- 崩れの原因がプレビューにあることは推測である。
  ほかのビューアーで同じ崩れが出るかは確かめていない。
  それでも、Form を元の大きさで書く形は、どのビューアーにとっても画素にする大きさが実際に近くなる。
- `Matrix` を 100 倍などの決まった倍率にする形も、試作で崩れが消えた。
  しかし倍率を選ぶ根拠が無く、とても大きな図版を小さく置くときには同じ崩れが残りうるので、選ばなかった。

## 参考文献

- ISO 32000-1:2008, 8.10 Form XObjects
- [golem-pdf ADR 0008](0008-pdf-figures.md)
- [golem-pdf ADR 0009](0009-svg-figures.md)
