# ADR 0496: パスの塗りと線の種類の型を golem-geometry と golem-color で共有する

Status: accepted-pending

## 文脈

パッケージの分け方を見直したとき（[docs/research/package-structure-review.md](../research/package-structure-review.md)）、パスの塗りと線を表す型が、golem-svg、golem-geometry、golem-pdf に別々にあることが分かった。
同じ値を三つの型で表すと、写すたびに対応を書き、構成子の名前の違いを覚える必要がある。
名前の同じ別の型（`Anchor`）も、一つのモジュールから両方が見えている。

メンテナーは、2026-12-02 に、見直しの案をすべて採ると決めた。
この ADR は、その案 4（描画と幾何の型を一つにする）を決める。
[root ADR 0437](0437-paths-and-the-box-model.md) は、SVG の図版の表し方を変えないと決めているので、この ADR はその決定のうち、座標に関わらない部分だけを変える。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、次のことを確かめた。

### 三つの型

| 値 | golem-svg | golem-geometry | golem-pdf の SVG の描画 |
| --- | --- | --- | --- |
| 塗りの規則 | `FillRule = NonZero \| EvenOdd` | `FillRule = NonZero \| EvenOdd` | `ppEvenOdd :: Bool` |
| 線の端 | `LineCap = CapButt \| CapRound \| CapSquare` | `LineCap = ButtCap \| RoundCap \| SquareCap` | `psCap :: Int`（0、1、2） |
| 線の角 | `LineJoin = JoinMiter \| JoinRound \| JoinBevel` | `LineJoin = MiterJoin \| RoundJoin \| BevelJoin` | `psJoin :: Int`（0、1、2） |
| 色 | `Color = Color Int Int Int`（sRGB の 0 から 255） | 無し | `(Int, Int, Int)` |
| 点 | `(Rational, Rational)`、y は下向き | `(Sp, Sp)`、原点は左下 | `(Rational, Rational)` |
| 線分 | `MoveTo`、`LineTo`、`CurveTo`、`ClosePath` | `SubPath` の始点と閉じたかと、`LineTo`、`CurveTo` | `SegMove`、`SegLine`、`SegCurve`、`SegClose` |

根拠は次のとおりである。

- golem-svg：[Svg.hs#L65-L116](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-svg/src/Golem/Svg.hs#L65-L116)。
- golem-geometry：[Geometry.hs#L37-L72](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-geometry/src/Golem/Geometry.hs#L37-L72)。
- golem-pdf：[Drawing.hs#L27-L68](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-pdf/src/Golem/Pdf/Drawing.hs#L27-L68)。

塗りの規則、線の端、線の角は、三つのどれでも同じ値（PDF の `J` と `j` の値）を表し、違うのは名前と表し方だけである。
golem-pdf の `Mark` の `FilledPath` と `StrokedPath` は、すでに golem-geometry の `FillRule`、`LineCap`、`LineJoin` を使う（[Writer.hs#L82](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L82)、[#L135-L157](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L135-L157)）。

色は、golem-color に `Rgb8 Int Int Int` があり、golem-svg の `Color` と同じ形である。
ただし、golem-color は `Rgb8` の構成子を公開せず、値は範囲を確かめる `rgb8 :: Int -> Int -> Int -> Maybe Rgb8` で作り、`rgb8Components` で分ける（[Color.hs#L6](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-color/src/Golem/Color.hs#L6)、[#L69-L103](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-color/src/Golem/Color.hs#L69-L103)）。
`Rgb8` は `Eq` と `Show` だけを持ち、`Ord` を持たない。
golem-typeset の `Golem.Typeset.Svg` は、図版の色を `Set` に入れる（[Svg.hs#L132](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Svg.hs#L132)）。
golem-svg と golem-pdf は、どちらもすでに golem-color に依存している。

点と線分は、三つで意味が違う。
golem-svg と golem-pdf の SVG の描画は、有理数で計算し、PDF に書くときに 1/65536 に丸める（[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) の 130 行）。
x86-64 と aarch64 で同じ出力にするためである。
golem-geometry は sp（整数）で、原点が左下である。
[root ADR 0437](0437-paths-and-the-box-model.md) の 73 行が「SVG の図版の表し方（golem-svg の `Segment` と、`Drawing.hs` の `PathSeg`）は、図版の座標系と書き出しの桁数を保つため、変えない」と決めたのは、この点と線分である。

### 写す箇所

golem-typeset の `Golem.Typeset.Svg` が、golem-svg の型を golem-pdf の SVG の描画の型に写す（[Svg.hs#L31-L58](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Svg.hs#L31-L58)）。
線の端と角は、`case` で 0、1、2 に写している。
golem-pdf は golem-svg に依存しない（[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) の 209 行）。

### 依存

golem-svg のライブラリは golem-color だけに依存する。
golem-geometry のライブラリは golem-length だけに依存し、golem-length は golem-* に依存しない。
golem-svg が golem-geometry に依存しても、循環は生じない。
golem-* のあいだの依存を足すには ADR が要る。

### `Anchor`

`Anchor` は二つあり、別のものである。

- golem-layout-spec の `Anchor`：柱とノンブルを置くページの上の点と、その点への揃え（[LayoutSpec.hs#L38-L49](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L38-L49)）。golem-layout-spec と、golem-typeset の `Draw.hs` が使う。
- golem-layout の `Anchor`：組版の項目の位置に付く脚注、傍注、ページ参照、索引の印の種類（[Japanese.hs#L338](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-layout/src/Golem/Layout/Japanese.hs#L338)）。golem-layout と、golem-typeset の `Flow.hs` が使う。

golem-typeset の `Draw.hs` は、`Golem.Layout.Japanese` を丸ごと import し、`Golem.LayoutSpec` から `Anchor (..)` を import するので、二つの `Anchor` が同じモジュールから見える（[Draw.hs#L39-L45](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L39-L45)）。

## 実装すること

### 塗りの規則、線の端、線の角

golem-geometry の `FillRule`、`LineCap`、`LineJoin` を、三つのパッケージで共有する型にする。

- golem-svg は golem-geometry に依存し、自分の `FillRule`、`LineCap`、`LineJoin` を消して、golem-geometry の型を使う。
- golem-pdf の SVG の描画の型（`PathPaint`、`PathStroke`）は、`ppEvenOdd :: Bool`、`psCap :: Int`、`psJoin :: Int` を、golem-geometry の `FillRule`、`LineCap`、`LineJoin` にする。PDF の `J` と `j` の数に直すのは、書き出す関数だけにする。
- golem-typeset の `Golem.Typeset.Svg` の写しは、この三つを写さずにそのまま渡す。

### 色

golem-svg の `Color` と、golem-pdf の SVG の描画の色の `(Int, Int, Int)` を、golem-color の `Rgb8` にする。
`Rgb8` の構成子は公開しないまま、golem-color に、範囲の外の値を 0 と 255 に収めて作る全域の関数と、`Ord` のインスタンスを足す。
golem-svg は、今の範囲を収める処理（`clampRgb8`）の結果をこの関数で `Rgb8` にし、使う側は `rgb8Components` で分ける。
`Golem.Typeset.Svg` の色の写しと、図版の色を差し替える `recolorFigure` も、`Rgb8` を読む。

### 点と線分

点と線分は、[root ADR 0437](0437-paths-and-the-box-model.md) の決定のとおり、今のまま分けておく。
有理数の座標と sp の座標は精度と原点が違い、まとめると SVG の図版の書き出しの桁が変わるためである。
golem-svg と golem-pdf の SVG の描画の点と線分を一つの型にすることは、数式と TikZ の計画（[docs/research/math-and-tikz-plan.md](../research/math-and-tikz-plan.md)）の golem-drawing で決める。
golem-drawing は、塗りの規則、線の端と角に、この ADR の golem-geometry の型を使い、golem-geometry に依存する。
計画の文書の golem-drawing の依存の欄は、この ADR と同じコミットで直した。

### `Anchor`

golem-layout-spec の `Anchor` を、型と構成子の両方で `PageAnchor` に名前を変える（欄の名前は変えない）。
golem-layout の `Anchor` は、使う箇所が多いので、名前を変えない。

### 文書とステータス

仕様書に型の名前が出る箇所を直す。
採択したら、[root ADR 0437](0437-paths-and-the-box-model.md) に `{"part":"実装しないこと の SVG の図版の表し方","by":["docs/adr/0496-share-the-paint-types-of-paths.md"],"kind":"supplement"}` を、[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) に `{"part":"データ構造 の golem-svg の依存","by":["docs/adr/0496-share-the-paint-types-of-paths.md"],"kind":"supplement"}` を記録する。

## 実装しないこと

点と線分の型はまとめない。
golem-pdf を golem-svg に依存させない（[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md) のとおり）。
golem-geometry の `Stroke` に、色、miter の上限、破線を足さない。
golem-layout の `Anchor` の名前は変えない。
出力（PDF、HTML、EPUB、プレーンテキスト）は変えない。

## 不変条件

- I1: golem-svg、golem-geometry、golem-pdf の SVG の描画の型、golem-typeset の `Golem.Typeset.Svg` で、塗りの規則、線の端、線の角を表す型は、golem-geometry の `FillRule`、`LineCap`、`LineJoin` だけである。
- I2: SVG の色と、golem-pdf の SVG の描画の色を表す型は、golem-color の `Rgb8` だけである。
- I3: この ADR の前と後で、すべての SVG の図版の PDF の内容のバイト列は同じである。
- I4: `FillRule`、`LineCap`、`LineJoin` のどの値も、PDF に書くと、この ADR の前と同じ演算子と数（塗りだけなら `f` と `f*`、塗りと線なら `B` と `B*`、`J` の 0、1、2、`j` の 0、1、2）になる。
- I5: golem-typeset のどのモジュールからも、`Anchor` という名前の型は一つだけ見える。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 塗りの規則が `evenodd` の SVG の図版 | `f*`、前と同じバイト列 | I3, I4 |
| 塗りが `nonzero` の SVG の図版 | `f` | I4 |
| 塗りと線の両方を持ち、塗りの規則が `evenodd` の SVG の図版 | `B*` | I4 |
| 塗りと線の両方を持ち、塗りの規則が `nonzero` の SVG の図版 | `B` | I4 |
| 線の端が `butt`、`round`、`square` の SVG の図版 | `J` が 0、1、2 | I4 |
| 線の角が `miter`、`round`、`bevel` の SVG の図版 | `j` が 0、1、2 | I4 |
| 色を差し替える SVG の図版 | 前と同じバイト列 | I2, I3 |
| 既存の SVG の図版のゴールデン | 変わらない | I3 |
| 柱とノンブルのある本 | 前と同じ PDF | I3, I5 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0496 I3 と I4 を名前に入れたテストを、golem-pdf と golem-typeset のテストに足す。
I4 は、三つの型のすべての値を並べ、書き出した演算子と数を確かめる。
I3 は、既存の SVG の図版のゴールデンと visual のテストが変わらないことで確かめる。
I1、I2、I5 は、型の定義と import の検査（`grep` で、消した型の名前と、golem-layout-spec の `Anchor` が残っていないこと）で確かめ、その検査を `scripts/ci/test.sh` に置く。

## トレードオフ

golem-svg が golem-geometry と golem-length に依存するようになり、golem-svg を作るのに要るパッケージが二つ増える。
どちらも小さく、この二つのほかの golem-* に依存しない。

点と線分を分けたままにするので、SVG の図版のパスと、組版のパスは、型が二つのままである。
これは数式と TikZ の計画の golem-drawing で決める。

## 参考文献

- [docs/research/package-structure-review.md](../research/package-structure-review.md)
- [docs/research/math-and-tikz-plan.md](../research/math-and-tikz-plan.md)
- [root ADR 0437](0437-paths-and-the-box-model.md)
- [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md)
- [golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)
