# ADR 0642: TikZ の図

Status: superseded [{"part":"範囲","by":["docs/adr/0690-draw-tikz-double-lines.md"],"kind":"supplement"},{"part":"範囲","by":["docs/adr/0692-connect-tikz-cd-arrows-to-named-labels.md"],"kind":"supplement"},{"part":"図版の意味論 IR","by":["docs/adr/0701-carry-tikz-source-in-the-figure-ir.md"],"kind":"supplement"},{"part":"TikZ の有効化","by":["docs/adr/0703-port-the-math-parser-and-evaluator.md"],"kind":"supplement"},{"part":"記法","by":["docs/adr/0782-read-tikz-caption-attributes-as-caption-text.md"],"kind":"supplement"},{"part":"記法のうち、図を tikz の囲みで書く決まり","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"supplement"},{"part":"記法、PDF、HTML と EPUB","by":["docs/adr/0786-place-tikz-pictures-in-lines.md"],"kind":"supplement"},{"part":"不変条件の I2","by":["docs/adr/0804-draw-or-reject-what-tikz-nodes-say.md"],"kind":"replace"},{"part":"範囲の表、型の Label、ノードの字の読み方","by":["docs/adr/0804-draw-or-reject-what-tikz-nodes-say.md"],"kind":"supplement"},{"part":"範囲のうちグラフの行と、二次元の関数の既定の区間と標本の引数","by":["docs/adr/0807-plot-axes-on-logarithmic-scales.md"],"kind":"supplement"},{"part":"PDF の DeviceCMYK で書く決まり、不変条件の I7、混色の計算のうち、版を持つスウォッチの部分","by":["docs/adr/0837-paint-figures-on-their-plates.md"],"kind":"replace"},{"part":"範囲のうち `\\foreach` の本体の `\\clip`","by":["docs/adr/0885-close-tikz-definitions-at-each-loop-pass.md"],"kind":"replace"},{"part":"範囲のうち `\\tikzset` と `\\tikzstyle` のスタイルの範囲","by":["docs/adr/0885-close-tikz-definitions-at-each-loop-pass.md"],"kind":"supplement"}]

## 文脈

数学の本は、可換図式、関数のグラフ、ベン図、ハッセ図などの図を持つ。
Golem は、これらの図を TikZ の記法で書けるようにすると決めている。

2026-12-09 にメンテナーが選んだ範囲は、TikZ の言語の核の全体と、選んだライブラリである。
本案では v1 の受理範囲を下表に限定する変更を提案する。
TeX のマクロの展開は実装しない。
ただし、足りなければ TeX を部分的に再実装することもあるので、拡張できる形にする。

ブランチ proto-math の捨てる前提の仮実装で、図の多い見本の本を組めることを確かめた。
この ADR は、TikZ の記法の範囲、図の数と色の扱い、図の IR、PDF と HTML と EPUB への出し方を決める。

## 調査した事項

確かめたのは、local main のコミット `fde8d3a8a09349fc964e661af696e83e27c65414` と、ローカルのブランチ proto-math のコミット `28082acc86fddec24315b277a596e8e7d7d6511e` である。
proto-math は GitHub に無いので、そのコードは `proto-math 28082acc8 <パス>:<行>` の形で示す。

- 仮実装は、図を ```` ```tikz caption="…" alt="…" ```` の囲みで書き、意味論 IR の FigureBlock にする。
  囲みの引数の文字列は、`\"` のほかはエスケープを解かずに読む（proto-math 28082acc8 modules/golem-parser/src/Golem/Parser/Lower.hs:273）。
- 仮実装の範囲（proto-math 28082acc8 modules/golem-tikz/src/Golem/Tikz.hs の頭の注釈）:
  - 文: `\draw`、`\fill`、`\filldraw`、`\path`、`\clip`、`\node`、`\coordinate`、`\matrix`、`\useasboundingbox`、`\foreach`、`scope`、`\tikzset`、`\tikzstyle`。
  - パスの操作: `--`、`-|`、`|-`、`to`（`bend`、`in`、`out`、`looseness`）、`edge`、`controls`、`rectangle`、`circle`、`ellipse`、`arc`、`grid`、`plot`、`cycle`。
  - ライブラリ: arrows.meta の一部、positioning、calc、decorations の brace と zigzag と snake、tikz-cd、pgfplots の基本。
  - シェーディングは無い。
- 仮実装は、図の数を Double で持つ。
- 仮実装は、図を [root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) の描画の命令にして PDF に書く。
  [root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) は、テキストの命令とフォントの選択を実装しないことに入れ、描画の命令を PDF と pdf-screen にだけ使うと決めている。
  main の SVG の書き出しは、この描画の命令を空の文字列にする（[該当箇所](https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-typeset/src/Golem/Typeset/Svg.hs#L359)）。
  そのため、仮実装の HTML と EPUB の図は空である。
- 仮実装は、ノードの中の文字を字形の輪郭のパスにして描く。
  PDF の中で文字にならず、抽出も検索もできない。
- 仮実装は、TikZ の色の名前を CMYK に変えて描く。
  [root ADR 0408](0408-preserve-rgb-and-distinguish-explicit-figure-recoloring.md) は、RGB の入力を CMYK に自動で変えないと決めている。
  その後、[root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) は、呼び出す側が選んだときに限り、golem-color の固定の近似で RGB を CMYK に変えることを認めた。
  xcolor の色の名前は RGB で定義されている。
- 仮実装は、不透明度を ExtGState の `ca` と `CA` で出し、ページに透明のグループを付けていない（proto-math 28082acc8 modules/golem-pdf/src/Golem/Pdf/Drawing.hs:176）。
- [golem-pdf ADR 0002](../golem-pdf/adr/0002-pdf-x-4.md) は、PDF/X-4 は透明を許すが v1 のレイアウトは透明を使わない、と書いている。
  その透明の扱いのうち、取り込んだ PDF の図版の部分は、[golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md) が置き換えている。
  main は、PNG の図版のアルファと色の絵文字の画像に SMask を使い、そのページにも透明のグループを付けていない（`root ADR 0594`（ローカルの `13acde283`、`docs/adr/0594-draw-bitmap-emoji-in-pdf.md`）、`root ADR 0596`、ローカルの `13acde283` の `docs/adr/0596-draw-colr-glyphs-in-pdf.md`）。
- ISO 15930-7 の 6.20 は、ページに透明のグループが無いときは、出力インテントの色空間を合成の色空間とすると定めている（docs/golem-pdf/research/pdf-x-4-clause-rule-index.tsv）。
  グループを付けることは求めていない。
  main の PDF/X-4 の検査器は、SMask、BM、CA、ca、透明のグループを見つけると、透明の述語を当てる（[該当箇所](https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-pdf/src/Golem/Pdf/X4/Validate.hs#L237)）。
- 仮実装は、描けない図をまとめて仮のコード G08990 にしている。

## 実装すること

### 記法

- 図は ```` ```tikz ```` の囲みで書き、意味論 IR の図版にする。
  囲みの中には、`tikzpicture` の環境の中身だけを書き、`\begin{tikzpicture}` と `\end{tikzpicture}` は書かない。
  ただし、tikz-cd の図式は、囲みの中身の全体を `\begin{tikzcd}…\end{tikzcd}` で書く。
  `tikzpicture` の環境の引数は、囲みの引数 `options` に書く。
  `\usetikzlibrary` は受け付けず、範囲のライブラリはいつも使える。
- 代替の文字列は、囲みの引数 `alt` に書き、必須とする。
  `alt` の無い図は、ほかの図版の `alt` の無いときと同じ diagnostic にする。
  キャプション、ラベル、番号は、ほかの図版と同じ属性で決める。
- 囲みの中は TikZ の記法とし、TeX のマクロの言語は読まない。
  `\tikzset` と `\tikzstyle` のスタイルは、図の中で適用される。
- 本の全体で使うスタイルは、style.toml の `[tikz.styles]` に書ける。
- 図の中で数式として読む場所は、次の表のとおりとする。
  数式は [root ADR 0639](0639-math-notation-ir-and-packages.md) の数式として組む。

  | 場所 | 扱い |
  | --- | --- |
  | ノードの文字と、`label` や `pin` などの文字を受けるキーの値の中の `$…$` | 数式 |
  | tikz-cd のセルと、矢印のラベル（`"f"` など） | `$` を書かずに数式 |
  | 座標の中の `($…$)` | calc の座標の式。 数式にしない |

### 範囲

v1.0.0 は次の表を受理する。
表にあるライブラリの機能だけを暗黙に有効にする。

| 対象 | 受け付ける構文 |
| --- | --- |
| 文 | `\draw \fill \filldraw \path \clip \node \coordinate \matrix \useasboundingbox \tikzset \tikzstyle`、`scope` 環境、列挙した有限の値に対する `\foreach` |
| 座標 | 直交座標、極座標、名前とアンカー、相対座標 `+` と `++`、calc の加減算と内分 |
| パス | 線分、水平と垂直の折れ線、`to edge controls rectangle circle ellipse arc grid plot cycle` |
| 描画キー | `draw fill color line width dashed dotted opacity draw opacity fill opacity scale rotate xshift yshift bend left bend right in out looseness domain samples`、色名、矢印 `-> <- <->` と `Stealth Latex` |
| ノードとスタイル | `at anchor above below left right label pin inner sep outer sep minimum size rectangle circle ellipse diamond row sep column sep .style` と定義したスタイル名 |
| 可換図式 | `tikzcd` の矩形のセル、`&` と `\\`、`\arrow` と `\ar`、`r l u d` の連結、引用符で囲むラベル、`'` による反対側への配置、曲げ |
| グラフ | `axis` 環境、`\addplot coordinates` の点列、`\addplot` の一変数式、`\addlegendentry`、`xmin xmax ymin ymax xlabel ylabel xtick ytick domain samples` |
| 式 | 十進数、`x`、括弧、四則、整数べき、`sin cos sqrt exp ln`、`\pgfmathsetmacro` と `\pgfmathparse` |

図式の矢印は始点のセルから指定順に隣のセルへ進み、終点が表外なら未定義のノードとする。
二次元の関数は既定の区間[−5, 5]を両端込みで 101 点に等分して評価する。
`samples=n` は 2 以上 65535 以下の整数とし、点 i の引数を `a+(b−a)i/(n−1)` とする。
範囲外の点数は G08821 とする。
三角関数は度を使う。
三次元、外部データ、シェーディング、パターン、装飾、交点の自動計算、`\pic` と `let` は範囲外とする。

### アルゴリズム（数）

- 図の数は IEEE 754 の倍精度で持つ。
- 三角関数、指数、対数などの超越関数は、Golem の中で実装し、ネイティブと wasm で同じ値を返すようにする。
  プラットフォームの libm は使わない。

### 色

- `draw`、`fill` と `color` では、名前に加えて `{cmyk:cyan,1;magenta,0;yellow,0;black,0.25}` の形も受ける。
  この順で四成分を一度ずつ書き、各値は 0 以上 1 以下の十進小数または整数とする。
  有理数で読み、スウォッチと同じ精度へ一度だけ丸める。
  成分の不足、重複と範囲外は色指定の位置で diagnostic を出す。
  印刷用 PDF では線に `K`、塗りに `k` を使い、RGB を経由しない。

- TikZ の色の名前は、Golem のスウォッチの名前として引く。
- Golem は、xcolor の基本の色の名前（`red`、`green`、`blue`、`cyan`、`magenta`、`yellow`、`black`、`gray`、`white`、`darkgray`、`lightgray`、`brown`、`lime`、`olive`、`orange`、`pink`、`purple`、`teal`、`violet`）を、Golem が CMYK で定めた既定のスウォッチとして持つ。
  書き手は、同じ名前のスウォッチを style.toml に書いて上書きできる。
  既定のスウォッチは TikZ の図の中だけで引け、地の文の `[color …]` からは引けない。
- `色!p` は、そのスウォッチの CMYK の各成分に p % を掛けた色とする。
  `色1!p!色2` は、色 1 の CMYK の成分を p %、色 2 の成分を (100 − p) % で足した色とする。
- RGB、HTML、HSB の色の模型で書いた色は、エラーにする。
  [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の固定の近似で CMYK に変えることはしない。
  TikZ の図の色は印刷の版に出る色であり、書き手が CMYK の値を知らないまま近似の色で刷られるのを避けるためである。
- pdf-screen、HTML、EPUB では、スウォッチを今の決まりのとおり sRGB で書く。

### 図の IR

- golem-tikz は、図を、パスと文字の並びからなる図の IR にして返す。
  パスは、形、線と塗りの色、線の太さと形、不透明度、クリップを持つ。
  文字は、位置、役割、文字列、数式の構文木を持つ。
- 図の IR は、[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) の描画の命令とは別のものとし、[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) は変えない。
- PDF の書き出しと SVG の書き出しは、どちらも図の IR を読む。
- SVG は golem-typeset が書く。
  golem-typeset は、golem-tikz の図の IR と、golem-math の組んだ数式と、golem-font の字形の輪郭を持っている。
  golem-driver が SVG を受け取り、図版の画像として golem-html に渡す。
  そのため、golem-html から golem-tikz と golem-typeset への辺は足さない。

### PDF

- パスは PDF のパスの命令で、色は DeviceCMYK で書く。
- 不透明度は ExtGState の `ca` と `CA` で出す。
  ページに透明のグループは付けない。
  出力インテントを持つ PDF では、ISO 15930-7 の 6.20 のとおり、出力インテントの色空間が合成の色空間になる。
  出力インテントを持たない pdf と pdf-screen では、合成の色空間はページの既定のとおりとし、この ADR は決めない。
  これは、今の PNG の図版の SMask と同じ扱いである。
- ノードの中の文字は、本文と同じくフォントの文字として書き、抽出と検索ができるようにする。
- 図の全体に、構造の要素 `Figure` と、`alt` の代替の文字列を付ける。
  ノードの中の数式は、`Figure` の中身とし、`Formula` の要素を置かない。
- [golem-pdf ADR 0002](../golem-pdf/adr/0002-pdf-x-4.md) の「v1 のレイアウトは透明を使わない」に、TikZ の図の不透明度を例外として補う。

### HTML と EPUB

- 図は SVG の画像として書く。
  ノードの字形の輪郭を取るので、ノードに数式を持つ図を含む本は、ターゲットによらず役割 `math` を要する（[root ADR 0640](0640-math-layout.md)）。
- ノードの中の文字と数式は、SVG の中でパスにし、図の全体に `alt` の代替の文字列を付ける。
  [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) の、数式を MathML で書く決まりの例外とする。

### diagnostic

G08810 は構文、G08811 は未対応命令、G08812 は未対応キー、G08813 は未定義スタイル、G08814 は未定義色、G08815 は色模型、G08816 は計算、G08817 は未定義ノードのエラーとする。
未対応環境は G08818、外部データは G08819、三次元プロットは G08820 とする。
専用のコードを優先し、原因のトークンごとに一つだけ報告する。
不正なキーは同じ深さのコンマか閉じ角括弧まで、命令は同じ深さのセミコロンまで読み飛ばす。
回復は囲みの終端で止め、失敗した図を出力せずに次のブロックの検査を続ける。
エラーがあれば完成物を公開しない。

## 実装しないこと

- TeX のマクロの言語（`\def`、`\newcommand`、`\let` など）。
- `\pgfmathsetmacro` と `\pgfmathparse` のほかの PGF の基本層の命令。
- pgfplots の三次元の描画と、外部のファイルからのデータの読み込み。
- 図の外部化（externalize）。
- 透明のグループと、`normal` のほかの合成のモード（`blend mode`）。

## 型とデータ構造

PDF と SVG の共通の描画順を次の列で表す。
疑似コードの `?` は省略可能な値を表す。

```text
Figure = List<Path | Label>
Path = {shape: List<Segment>, stroke: Color?, fill: Color?, width: Length,
        lineStyle: LineStyle, opacity: Rational, clip: List<Segment>}
Segment = Move(Point) | Line(Point) | Curve(Point, Point, Point) | Close
Label = {at: Point, role: Text, content: List<Literal(Text) | Formula(MathExpr)>}
```

## 不変条件

- I1: 同じ図の原文と同じスタイルからは、ネイティブと wasm で、同じ図の IR が得られる。
- I2: 範囲の表に無い命令とキーは、それぞれちょうど一つのエラーになる。
- I3: 不透明度が 1 より小さい図を持たないページには、`ca` と `CA` が 1 より小さい ExtGState が無い。
- I4: 不透明度を使う図を持つページは、PDF/X-4 の検査器の透明の述語を満たす。
- I5: ノードの文字は、PDF から抽出した文字列に、原文の順に現れる。
- I6: HTML と EPUB の図の SVG は、文字のパスを除いて、PDF の図と同じ数のパスを持つ。
- I7: 図の色は、PDF/X-4 の出力ではすべて DeviceCMYK である。
- I8: RGB、HTML、HSB の色の模型で書いた色は、それぞれちょうど一つのエラーになる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 中身のない `tikz` の囲み（`alt` あり） | 大きさ 0 の図、エラーなし | I1 |
| 線が一本の図 | パスが一つ | I1, I6 |
| `\foo` を含む図 | エラー一つ | I2 |
| `opacity=0.5` の図 | `ca` が 0.5、検査器を通る | I4 |
| `opacity=1` だけの図 | 1 より小さい `ca` が無い | I3 |
| ノード `$x$` と `A` | 抽出した文字列に `x` と `A` | I5 |
| `red!50` | `red` のスウォッチの半分の CMYK | I7 |
| `{rgb:red,1}` | エラー一つ | I8 |
| `samples` が 1、2、65535、65536 | 両端は G08821、内側は指定点数 | I1 |
| `sin` を使う `plot` | ネイティブと wasm で同じ座標 | I1 |

## 受けいれ条件

- A1: I1 から I8 のテストが通る。
- A2: 仕様書に、範囲の表、既定のスウォッチの CMYK の値、diagnostic のコードを書く。
- A3: 不透明度を使う図を持つ PDF を Acrobat の PDF/X-4 のプリフライトにかけ、結果を記録する。
- A4: [golem-pdf ADR 0002](../golem-pdf/adr/0002-pdf-x-4.md) のステータスに、この ADR による補足を記録する。

## テスト設計

明示した CMYK と同値のスウォッチを線と塗りで入れ替え、PDF の四成分と各版の濃度を照合する。
黒一色では C、M、Y がすべて 0 になることも確かめる。

A1 は全不変条件の結果を照合する。
A2 は受理表と仕様書の色指定を、A4 は PDF の既存の決定と透明の扱いを照合する。
`root ADR 0642 I8: unsupported colour models` は三つの色模型を一つずつ指定して diagnostic を数える。

- `root ADR 0642 I1, I2: plots and arrows` で二点の直線、表外への矢印、三次元、未登録キーの後の正常な文を検査する。
  座標、G08817、G08820、G08812 と次の文の開始位置を照合する。

- I1, I2: golem-tikz のテストで、図の IR と diagnostic を確かめる。
  I1 の wasm の側は、golem-tikz を wasm32 でビルドして同じテストを動かす。
- I3, I4, I5, I7: golem-driver の PDF のテストで、リソースの辞書、検査器、抽出した文字列、色空間を確かめる。
- I6: golem-driver の HTML のテストで、SVG のパスを数える。
- A3: Acrobat のプリフライトを手で動かし、結果を記録する。
- テストの名前は `root ADR 0642 I1: …` の形にする。

## トレードオフ

- 受理表を固定すれば、投稿前に未対応の命令を検出できる。
  部分集合にとどめると、書き手は手元の TikZ の図を書き直すことになる。
- 超越関数を自前で実装すると、精度の検証が要る。
  libm を使うと、ネイティブと wasm で値がずれうる。
- xcolor の色の名前を CMYK の既定のスウォッチにすると、TeX で組んだ図と色が少し違う。
  RGB のまま受けると、RGB を CMYK に自動で変えない決まりに反する。
  [root ADR 0474](0474-centralize-color-conversions-with-a-fixed-approximation.md) の固定の近似で CMYK にすると、書き手の知らない色で刷られる。
- 透明を許すと、印刷所によっては透明の分割を求められる。
  透明を拒むと、TikZ の図でよく使う半透明の塗りを書けない。

## 参考文献

- Till Tantau, The TikZ and PGF Packages, Manual for version 3.1.
- tikz-cd パッケージの説明書（Augusto Stoffel）
- pgfplots パッケージの説明書（Christian Feuersänger）
- xcolor パッケージの説明書（Uwe Kern）
- ISO 15930-7:2010, Graphic technology, Prepress digital data exchange using PDF, Part 7, 6.20.
