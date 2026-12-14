# 図版 Form の配置で丸め誤差が出る箇所

## 概要

図版の `BBox` の四隅がずれるのは、writer が有理数を桁数の決まった PDF の十進小数に変換するためである。
幅 14,400 pt の図版を幅 2,000 pt に置く例では、書き出す前の有理数計算の右端は新旧とも 2,000 pt である。
書き出した値から得た右端は、旧 writer が 1999.99872 pt、[golem-pdf ADR 0022](../adr/0022-draw-figure-forms-at-their-own-size.md) の試作が 2000.00000016 pt だった。
差の大半は旧 writer の `Matrix` に入っている。
PDF リーダー内部での丸めは調査対象外とした。

## 範囲と方法

旧 writer は `7240b09ec`、試作は `630c563f2` を調べた。
両コミットの `Writer.hs`、長さを扱う `Decimal.hs`、試作の `FormMatrixSpec.hs` を読み、図版一つを置いた PDF から `BBox`、`Matrix`、`cm` の数値を取り出して有理数として比較した。
PDF の数値構文、変換行列、Form の辞書と読み手の精度の根拠は、`ISO 32000-1 7.3.3 real numbers` と `PDF Form Matrix BBox` で探し、Adobe が公開する ISO 32000-1:2008 の本文で照合した（P1–P4）。

## 詳細

| 段階 | 確認した処理 | 根拠 |
| --- | --- | --- |
| 図版と配置先の寸法 | 図版の寸法は `Rational`。読み込んだ PDF の枠は十進小数から `Rational` に変換する。配置先の `Sp` は整数で、`fromSp Pt` は `Rational` を返す | P2、P3 |
| 旧 writer | 図版を単位の正方形に縮める `Matrix` の係数を最大 10 桁、配置先の寸法と原点を `cm` に最大 4 桁、Form の `BBox` を最大 6 桁で書く | P2 |
| [golem-pdf ADR 0022](../adr/0022-draw-figure-forms-at-their-own-size.md) の試作 | `Matrix` の線形部は描いた図版で単位行列、読み込んだ PDF で 90 度単位の回転。`cm` の倍率 `W / w` を正確な有理数で求めた後、最大 10 桁で書く。`cm` の原点は最大 4 桁、`BBox` は最大 6 桁のまま | P3 |
| 共通の小数化 | `showRationalDigits` は `10^n` 倍した有理数を `Integer` の商と余りを使って最近接偶数に丸める。追跡した配置経路に `Float` や `Double` の変換はない | P2、P3 |
| 現行のテストの比較先 | 旧方式の行列を 10 桁、配置の寸法と原点を 4 桁に丸め直し、新出力から読み戻した `BBox` を両方の式に渡す。旧 writer の丸めを基準に取り込み、入力時の枠と書いた枠との差は独立に測らない | P4 |

幅 14,400 pt の例では、旧方式は `1 / 14400` を `0.0000694444` と書き、配置時に 2,000 倍する。
試作は `2000 / 14400 = 5 / 36` を `0.1388888889` と書く。
右端の誤差は目標の 2,000 pt に対して、旧方式が −0.00128 pt、試作が +0.00000016 pt である。
試作の右端の誤差を 0 にしても、旧出力との差は 0.00128 pt であり、[golem-pdf ADR 0022](../adr/0022-draw-figure-forms-at-their-own-size.md) の I2 の 0.001 pt を超える（P2–P4）。

有理数の演算はこの入力について正確だった。
問題は、固定の小数桁で書き出す方針と、旧出力の丸めを含む I2 の比較先にある。
`BBox` と `cm` の原点にも別の丸めがあり、たとえば正の幅 0.0000004 pt は 6 桁で 0、1 sp は 4 桁で 0 になる。
前者はクリップに使う枠にも影響する。
係数の桁数だけを増やしても、この二つの丸めは残る（P1–P4）。

### どこまで誤差をゼロにできるか

有理数を既約分数にしたとき、分母が `2^a × 5^b` なら有限十進小数に直せる。
PDF 由来の枠の座標と sp を pt に換算した位置はこの条件を満たす。
倍率が `5 / 36` のように分母に 3 を含む場合、PDF の `cm` の数値一つに正確に書くことはできない。
PDF 1.7 の数値構文は有限の十進表記を使い、分数や指数表記を数値トークンとして使えない。
附属書 C には読み手の典型的な精度制限もある（P1–P3）。

誤差を抑えるには、有限十進小数をそのまま書き、循環小数だけを配置先で許す誤差から逆算して丸める。
丸めて書いた倍率を `q`、回転後の枠の幅を `b`、配置先の幅を `W` とすると、出力枠の遠い端での誤差は `|q × b - W|` である。
幅 14,400 pt の例では、9 桁に丸めても端の誤差は 0.0000016 pt で、半 sp より小さい。
試作の 10 桁ではさらに一桁小さい 0.00000016 pt になる。
[golem-pdf ADR 0023](../adr/0023-bound-figure-form-placement-rounding.md) では循環小数の倍率に 10 桁以上を使い、倍率による端の誤差が半 sp を超えるときは桁を増やす。

## 再現と残る問い

macOS 27.0 arm64 の GHC 9.10.3 で、両コミットの `Writer.hs` をモジュール名だけ変えてコンパイルした。
`FormMatrixSpec.hs` の `formsDoc`、`written` と有理数の行列適用を使い、0 度で幅 14,400 pt、高さ 100 pt の Form を原点から幅 2,000 pt、高さ 100 pt の矩形に置いた。
PDF のページストリームを展開し、書いた数値を読み戻した（P2–P4）。

```text
                         BBox                Matrix                       cm                           右端 (pt)
旧 writer                [0 0 14400 100]     [0.0000694444 0 0 0.01 0 0]  [2000 0 0 100 0 0]           1999.99872
golem-pdf ADR 0022 試作    [0 0 14400 100]     [1 0 0 1 0 0]                [0.1388888889 0 0 1 0 0]      2000.00000016
```

同じ数値は次の計算でも再現できる。
表示には `Rational` の値をそのまま使う。

```sh
ruby -e '
  w = 14400
  target = 2000
  decimal = ->(r, d) { Rational((r * 10**d).round(half: :even), 10**d) }
  old = decimal.call(Rational(1, w), 10) * w * target
  trial = decimal.call(Rational(target, w), 10) * w
  nine_digits = decimal.call(Rational(target, w), 9) * w
  puts [old - target, trial - target, trial - old, nine_digits - target]
'
```

出力は順に `-4/3125`、`1/6250000`、`8001/6250000`、`1/625000` pt となる。
変更案で PDF を書いて全回転、極小の枠、繰り返しの配置、PDFKit の画素を確かめる作業は実装時に行う。

### プレビューの細線

2026 年 12 月 13 日に、macOS 27.0（26A428）のプレビュー 11.0（1147）で、同じ原稿とフォントを使って組んだ `examples/driver/figures` の PDF を開いた。
単一ページ表示の「ウインドウに合わせる」で 2 ページ目を見ると、旧 writer の出力では SVG の二重線と矢印の細い軸が見えた。
図版を元の大きさで書く実装の `5b118887b` では、SVG の二重線が黒い帯に見え、矢印の軸も太くなった。
取り込んだ PDF の図版では細線が見えた。

pypdf で 2 ページ目を複製し、SVG の Form のストリームだけを変えて比較した。
線分を表す `l` を、同じ直線上で同じ両端を結ぶ三次ベジェ曲線の `c` に置き換えると、二重線と矢印の細い軸が見えた。
黒と白の線の順番、線幅、Form の `BBox` と `Matrix`、ページの `cm` はそろえた。
同じ倍率のキャプチャで、線の中央付近を横切る黒い画素の連続は、置き換え前の二つの帯が各 11 画素、置き換え後の二重線と軸が各 1 画素だった。
同じ線分を塗りの矩形に置き換えた場合も細線が見えた。
色空間を変え、描画の状態を設定し直し、ごく小さな傾きを付けた場合は、いずれも黒い帯が残った。

旧 writer と `5b118887b` で同じ三つの作例を組み、PDFKit で 300 dpi に描いた比較では、54 ページすべてで、どれかの色チャンネルの差が 64 以上の画素が 0 だった。
この比較とプレビューの画面では、同じ出力に対して異なる結果を得た。
プレビュー内部で線を処理する手順は確かめていない。

修正後の実行ファイルで三冊を組み直した結果も、PDFKit の同じ比較で 54 ページとも差が 64 以上の画素は 0 だった。
プレビューの「ウインドウに合わせる」で作例の 2 ページ目を開き、SVG の二重線が二本に分かれ、矢印の細い軸と矢じり、および PDF の図版の細線が見えることを確かめた。

## 参考文献

- P1。ISO 32000-1:2008, [PDF 32000-1:2008](https://opensource.adobe.com/dc-acrobat-sdk-docs/standards/pdfstandards/pdf/PDF32000_2008.pdf), §7.3.3、§8.3.4、§8.10.2 表 95、附属書 C 表 C.1。2026-12-13 参照。
- P2。Golem `7240b09ec`。`modules/golem-pdf/src/Golem/Pdf/Writer.hs` の `markWithCarrier`、`drawnObject`、`formObject`、`Import.hs` の `numberOf` と `boxOf`、`modules/golem-length/src/Golem/Length.hs` と `Decimal.hs`。
- P3。Golem `630c563f2`。`modules/golem-pdf/src/Golem/Pdf/Writer.hs` の `markWithCarrier`、`formSize`、`drawnObject`、`formObject`。
- P4。Golem `630c563f2`。`modules/golem-pdf/test/FormMatrixSpec.hs` の `written`、`oldTransform`、`i2Holds` と [golem-pdf ADR 0022](../adr/0022-draw-figure-forms-at-their-own-size.md) の I2。
