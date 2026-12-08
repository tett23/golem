# golem-svg 仕様書

golem-svg は、`@figure` の SVG の図版を、PDF に描ける形（パス、塗りと線、行列とクリップを持つグループ）に読むパッケージである（[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)）。
依存は `base`、`bytestring`、`containers`、`text` と、golem の `golem-color`、`golem-geometry` だけである。
塗りの規則、線の端、線の角は golem-geometry の `FillRule`、`LineCap`、`LineJoin` で、色は golem-color の `Rgb8` で表す（[root ADR 0496](../adr/0496-share-the-paint-types-of-paths.md)）。
点と線分は、有理数の座標を保つため、golem-svg の `Point` と `Segment` のままにする。
読める範囲と、範囲の外を G08011 にすることは、[仕様書](../specifications.md) の図版の節に書く。
この文書には、図の大きさにかかわらず読み終えるための上限と、その判定の場所を書く。

## モジュール

- `Golem.Svg`：図を読む `readSvg`。要素、スタイル、図形、`marker` を扱う。
- `Golem.Svg.Active`：HTML と EPUB に写す SVG の動的なコンテンツを、文書の順に返す `activeContent`（[docs/adr/0039](../adr/0039-svg-active-content-in-html-and-epub.md)）。拒むものの表は [仕様書](../specifications.md) の図版の節に書く。処理命令は対象が `xml-stylesheet` のものを拾い、XHTML の名前空間の要素と、`attributeName` の局所名が `href` か `on` で始まる `set` と `animate` を拾う。`style` の要素の中身とすべての属性の値の CSS は（[docs/adr/0158](../adr/0158-svg-external-references-beyond-href.md)）、CSS の字句解析（CSS Syntax Level 3）と同じく読んでから、`@import`、`url(`、`image-set(` を探す。逆斜線（エスケープ）も `/`（注釈）も含まず、`@import`、`url(`、`image-set(` のどれも大文字と小文字を問わず含まない属性の値は、字句として読まずに通す。`path` の `d` のような長い値を読まないためで、読んだときと結果は変わらない。文字列の外の注釈は除き、文字列の中の `/*` は注釈の始まりとしない。エスケープ（`\75 rl(` や `@\69mport`）は文字に戻す。見つけたものの位置は、元の CSS の中の位置（エスケープなら逆斜線の位置）で報告する。手間は文書の長さを n として n log n である。
- `Golem.Svg.Xml`：SVG が使う XML の読み手。`parseXmlDocument` はルートの要素（`docRoot`）と、その前と後の処理命令の対象の名前と `<?` の位置（`docInstructions`、文書の順）を返し、`parseXml` はルートの要素だけを返す。要素の中の処理命令は、子の `NInstruction`（対象の名前と位置）として残す。XML の宣言は処理命令に含めない。`Golem.Svg` の描画は `NInstruction` を読み飛ばすので、処理命令の有無で PDF は変わらない（[docs/adr/0158](../adr/0158-svg-external-references-beyond-href.md)）。
- `Golem.Svg.Css`：`<style>` と `style` の属性の CSS の読み手。
- `Golem.Svg.Number`：数の読み手と、有理数の三角関数と平方根。
- `Golem.Svg.Colors`：色の名前の表。

## 数の範囲

数の読み手（`Golem.Svg.Number` の `numberPrefix` と `parseNumber`）は、0 か、絶対値が 10^-9 以上 10^9（`numberLimit`）以下の数だけを返す（[docs/adr/0041](../adr/0041-svg-marker-and-number-limits.md)、[docs/adr/0083](../adr/0083-svg-number-lower-limit.md)）。
数の形は、仮数が 60 桁まで、指数が 4 桁までである。
形を読んだ後に値を判定し、範囲の外の数は読めない数とする。
判定は、仮数の整数と 10 の指数のまま行う。
上限は、指数が 9 を超えれば 10 の累乗を計算せずに超えたとする。
下限は、指数が -69 より小さければ 10 の累乗を計算せずに下回ったとする。
仮数は 60 桁までなので 10^60 より小さく、指数が -69 より小さい数は 10^-9 より小さい。
`1e9999` や `1e-9999` のような数から大きな整数を作らないためである。
`0`、`-0`、`0e-9999` のような 0 は読める。

`outOfRange` は、値の文字列に範囲の外の数があるかを返す。
`tooLarge` は 10^9 を超える数が、`tooSmall` は 0 でなく絶対値が 10^-9 より小さい数があるかを返す。
`Golem.Svg` は、範囲の外の値の名前を決めるときに `outOfRange` を使い、範囲の外の数があれば名前に `（読めない数）` を添える。
色の値は `rgb()` の中の数だけを見る。
16 進数の色の数字を数として読まないためである。
`marker` の `markerWidth`、`markerHeight`、`refX`、`refY`、`viewBox`、`orient` は、読めなければ既定の値を使うが、範囲の外の数があれば G08011 にする。
ルートの `width`、`height`、`viewBox` に 10^9 を超える数があれば、`rootGeometry` が `SvgBadSize "大きさの数が大きすぎます"`（G08137）を返す。
超える数がなく、下限より小さい 0 でない数があれば、`SvgBadSize "大きさの数が小さすぎます"`（G08137）を返す。
大きさがなければ、`SvgBadSize "SVG の大きさがありません"`（G08137）を返す。
`SvgBadSize` は、XML として読めないことを表す `SvgMalformed`（G08010）から分けた構成子である（[root ADR 0547](../adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

値を丸めることはしない。
下限があるので、ルートと `marker` の `viewBox` の倍率は 10^18 までになり、円弧の半径を広げる比 `lambda` も約 10^36 までになる。
計算は有理数のままで、浮動小数点数は使わない。

## `marker` の深さと循環と延べ数

図が置く `marker` を 1 段目とし、`marker` の中身が置く `marker` を 1 段深いとする。
9 段（`markerDepthLimit`）まで描く（[docs/adr/0041](../adr/0041-svg-marker-and-number-limits.md)）。
循環の中の参照を G08016、深さ 9 以上の `marker` の中の参照を G08017 にする（[docs/adr/0054](../adr/0054-svg-marker-cycle-and-depth-codes.md)）。
`marker` が描くパスの区間の延べ数が 1,000,000（`markerSegmentLimit`）を超えれば、G08101 にする（[docs/adr/0084](../adr/0084-svg-marker-drawn-segment-limit.md)）。
`readSvg` は、範囲の外のもの（G08011）、循環の参照（G08016）、深すぎる参照（G08017）を、`SvgProblems` の三つの列に分けて返し、上限を超えた延べ数（G08101）を `spMarkerSegments` に入れて返す。
参照は `MarkerRef`（参照を持つ図形の行と桁、置く `marker` の id）で表す。
四つのどれかが空でなければ `SvgUnsupported` とする。

判定は、描く前に `marker` の参照のグラフで行う（`markerEdges`）。

1. 要素を読む走査（`elementOps`）は、問題と描画のほかに、置く `marker` の id を返す。図の本体が置く `marker` と、各 `marker` の中身が置く `marker` から、グラフを作る。
2. 強連結成分が同じ二つの `marker` のあいだの参照（自分自身への参照を含む）を、循環の参照とする。
3. 図の本体から届く `marker` だけを数える。`marker` の深さは、循環の参照を除いて、図の本体からその `marker` に至る最も長い参照の列の長さである。
4. 図の本体から届く `marker` の中身にある参照のうち、循環の参照を G08016、深さ 9 以上の `marker` からの参照を G08017 とする。範囲の外の参照も深さに数える。両方に当たる参照は G08016 とする。循環を切らなければ、段の数を減らしても直らないためである。

問題は、`marker` の中身を文書の中で読むときに、参照を持つ図形の位置で出す。
各 `marker` の中身は一度だけ読み、置くたびに読み直さない。
そのため、問題を集める手間は、`marker` を置く回数ではなく文書の大きさに比例する。
`marker` の描画も、`marker` ごとに一度だけ作り、置く場所で共有する。
ただし、共有するのはメモリの上の値だけであり、PDF に書くときは置く場所ごとに中身を書き出す。

グラフで判定するのは、問題を集める手間を、置く回数の指数ではなく文書の大きさに比例させるためである。
循環の中の参照はすべて出し、深すぎる列では深さ 9 以上のすべての `marker` の中の参照を出す。

延べ数も、描画を展開せずに、同じグラフの上で `marker` ごとに一度だけ計算する。

1. 要素を読む走査は、自分が描くパスの区間の数（`wSegs`、置いた `marker` の区間を含まない）と、`marker` を置く場所ごとの id（`wPlaced`、同じ id を置く回数だけ並べる）も返す。区間は、図形とパスを変換した後のパスの区間（`MoveTo`、`LineTo`、`CurveTo`、`ClosePath`）の一つずつであり、円弧は変換した後の曲線の数で数える。描かない要素（`display: none` など）は数えない。
2. 一つの `marker` の区間の数は、その中身の区間の数と、中身が置く `marker` の区間の数を置く回数だけ足したものとする。循環の参照と深すぎる参照は描かないので、足さない。これを除けば、図の本体から届く参照のグラフは循環を持たず深さも 9 までなので、数は有限の整数になる。
3. 図版の延べ数は、図の本体が置く `marker` の区間の数を、置く回数だけ足したものとする。図の本体が直接描く区間は数えない。本体の手間はファイルの大きさに比例するためである。
4. 延べ数が 1,000,000 を超えれば、描画を作る前に `Left` を返す。1,000,000 ちょうどは描く。

数は多倍長の整数で持ち、丸めない。
手間は文書の大きさに比例する。

## 読む手間

XML と CSS の読み手は、入力の長さに比例する手間で読む。

- 実体参照と文字参照は、置き換えた断片を集め、最後に一度だけつなぐ。
- 隣り合う文字列（コメントで分かれた文字列や CDATA）は、断片を集め、終わりのタグで一度だけつなぐ。
- CSS のコメントを空白に置き換えるときも、断片を集めて一度だけつなぐ。
- 属性の重なりは、読んだ名前の集合で調べる。

これらは 2026-10-18 のセキュリティの監査（[docs/audits/2026-10-18-security-audit.md](../audits/2026-10-18-security-audit.md)）の C9 と C10 の修正であり、仕様を変えない。
