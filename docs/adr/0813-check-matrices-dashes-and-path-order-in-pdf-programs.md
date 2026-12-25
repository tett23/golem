# ADR 0813: PDF の描画命令列の行列、破線の位相、パスの途中の命令を検査する

Status: accepted-pending

## 文脈

`.emet` の公開ブロック関数は、`Pdf.Program` を返して、PDF の描画命令の列を図版として置ける。
[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) は、無効なオペランドと無効なパスを呼び出し位置の E06104 とし、図版を置かないと決めた。
同じ ADR の I3 は、無効な返り値から PDF の演算子を一つも書かないことである。
しかし、[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) は、何が無効かを並べていない。

今の検査は、次の三つを通す。

1. 逆行列を持たない行列の `ConcatMatrix`
2. 負の位相の `Dash`
3. パスを作り始めてから使い終えるまでの間にある、線の属性、色、変換、状態の保存と復元、シェーディングの命令

仕様書は、以前この三つを E06104 と書いていた。
コードは検査していなかったので、[root ADR 0803](0803-give-pdf-operators-distinct-names.md) の実装で、仕様書をコードに合わせて消した（[PR 1843](https://github.com/tett23/golem/pull/1843)）。

本 ADR は、1 と 3 を E06104 にする。
2 は誤りにせず、同じ破線になる 0 以上の位相に直して書く。

この ADR では、`PdfMoveTo` か `Rect` から、描画の命令、`EndPath`、`Clip`、`ClipEvenOdd` のどれかまでの間を「パスの途中」と呼ぶ。

## 調査した事項

コードは golem の `fb8f2e435` で読んだ。
振る舞いは `3422a7ce4` のビルドで調べた。
検査のファイルは、この二つのコミットで同じである。
書き出しのファイルの違いは、SVG の図版かを見分ける関数が足されたことだけで、演算子の書き方は同じである。

### PDF の仕様

ISO 32000-1:2008 の本文を、Adobe が公開する PDF で読んだ。
Golem が書く PDF は、印刷用が 1.6、画面用が 1.7 である。

| 事柄 | ISO 32000-1 の定め | 箇所 |
| --- | --- | --- |
| パスの途中の命令 | 図 9 が、パスオブジェクトの中で許す演算子をパスの構築だけとする。例の文は、クリップの `W` と `W*` も許し、`w` や `J` のような一般のグラフィックス状態の演算子は許さないと書く | 8.2 |
| 色、`q`、`Q`、`cm`、`sh` | 図 9 は、色をページ記述の段とテキストオブジェクトで、`q`、`Q`、`cm`（特別なグラフィックス状態）をページ記述の段で許し、`sh` をページ記述の段から始まる別のオブジェクトとする。パスオブジェクトの中では、どれも許していない | 8.2、表 51 |
| 規則を破った列 | 読み手は処理してよいが、予測できない振る舞いになりうる（注記） | 8.2 |
| 逆行列を持たない行列 | 禁じてはいない。たいていは 0 倍の拡大のような意図しない操作から生じ、描画に使うと予測できない振る舞いになりうる | 8.3.4 |
| 破線の配列 | 長さは 0 以上で、すべてが 0 ではいけない | 8.4.3.6 |
| 破線の位相 | 破線のどこから始めるかの距離とする。長さを順に足し、和が位相に等しくなった所から描くと定めるので、負の位相には当てはまらない。負の値を禁じる文は無い | 8.4.3.6 |

ISO 32000-2（PDF 2.0）の本文は読んでいない。
ただし、Apache PDFBox は、PDF 2.0 の 8.4.3.6 からの引用として、次の文をコードの注釈に書いている。

> If the dash phase is negative, it shall be incremented by twice the sum of all lengths in the dash array until it is positive

この引用のとおりなら、PDF 2.0 では負の位相は正しい値で、意味も一つに決まる。

### 今の検査

- [PdfProgram.hs](https://github.com/tett23/golem/blob/fb8f2e43565aafa45375c07eba40e3cb178690a6/modules/golem-eval/src/Golem/Eval/File/PdfProgram.hs) の `resolvePdfProgram` は、命令を先頭から見て、最初の誤りの理由を一つ返す。`ConcatMatrix` の値と `Dash` の位相は見ない。パスの途中かどうかを状態に持つが、状態、線、色、シェーディングの命令では見ない。
- [Drawing.hs](https://github.com/tett23/golem/blob/fb8f2e43565aafa45375c07eba40e3cb178690a6/modules/golem-eval/src/Golem/Eval/File/Drawing.hs) の `resolveDrawing` は、`Pdf.Program` だけを `resolvePdfProgram` に渡す。`Layout.Drawing` は別の枝で検査し、その `transformOk` は、`ad = bc` の行列を既に E06104 にしている。SVG の図版は、どちらも通らない。
- 書き出しの [Drawing.hs](https://github.com/tett23/golem/blob/fb8f2e43565aafa45375c07eba40e3cb178690a6/modules/golem-pdf/src/Golem/Pdf/Drawing.hs) は、数を 1/65536 に丸めて書く。`Clip` は `W n` と書くので、`Clip` の後はパスの途中ではない。

### 今の出力

それぞれの命令列を一つの図版にした本を、`golem build` で印刷用と画面用に組んだ。
どれも終了コード 0 で、diagnostic は無く、命令をそのまま書いた。

| 命令列 | 印刷用 PDF に書いた演算子 |
| --- | --- |
| `[ConcatMatrix 0 0 0 0 0 0, Rect 5 5 40 30, FillStroke]` | `0 0 0 0 0 0 cm`、`5 5 40 30 re`、`B` |
| `[ConcatMatrix 1 2 2 4 0 0, Rect 5 5 40 30, FillStroke]` | `1 2 2 4 0 0 cm`、`5 5 40 30 re`、`B` |
| `[LineWidth 2, Dash [6, 3] (0 - 2), Rect 5 5 40 30, FillStroke]` | `2 w`、`[6 3] -2 d`、`5 5 40 30 re`、`B` |
| `[Rect 5 5 40 30, SaveState, FillStroke, RestoreState]` | `5 5 40 30 re`、`q`、`B`、`Q` |
| `[Rect 5 5 40 30, ConcatMatrix 0.5 0 0 0.5 0 0, FillStroke]` | `5 5 40 30 re`、`0.5 0 0 0.5 0 0 cm`、`B` |
| `[Rect 5 5 40 30, LineWidth 4, FillStroke]` | `5 5 40 30 re`、`4 w`、`B` |
| `[Rect 5 5 40 30, FillColor "mag", FillStroke]` | `5 5 40 30 re`、`/DeviceCMYK cs 0 0.5 0 0 sc`、`B` |
| `[Rect 5 5 40 30, Shading "wash", FillStroke]` | `5 5 40 30 re`、`/Sh1 sh`、`B` |

`golem validate pdf-x4` の結果は、行列、位相、`SaveState`、`LineWidth`、`FillColorSpace` の例で、誤りの無い図版の結果と一字も違わなかった。
この検査は、三つの抜けを補わない。

### 描画の結果

線だけを引く図版を画面用 PDF に組み、PDFium 161.0.8216.0 と MuPDF 1.28.7 で 288 dpi に描いて比べた。

- 逆行列を持たない行列（`0 0 0 0 0 0` と `1 0 0 0 0 20`）の図版は、どちらでも何も描かれなかった。
- パスの途中の `LineWidth` と `ConcatMatrix` は、どちらでも、パスの前に置いたときと同じ範囲に、同じ数の画素が描かれた。
- `Dash [6, 3]` の位相 `-2` と `16`（`-2 + 2 × 9`）は、PDFium では同じ絵、MuPDF では違う絵になった。MuPDF は `-2` のとき、2 ポイントの空きから始めず、最初の線を長く描いた。`16` の絵は、二つの読み手で画素の数と範囲が一致した。

つまり、確かめた二つの命令では、パスの途中に置いた害は見た目に出ない。
負の位相は、そのまま書くと読み手で絵が変わる。

### 使われかた

`fb8f2e435` で追跡している `.emet` と `.gm` を調べた。

| 場所 | `.emet` | `.gm` | `Program` を返す関数 | PDF の命令を使うファイル |
| --- | --- | --- | --- | --- |
| `samples` | 137 | 254 | 0 | 0 |
| `manual` | 26 | 27 | 0 | 0 |
| `extensions`（同梱のプラグイン） | 21 | 4 | 0 | 0 |
| `examples` | 13 | 100 | 0 | 0 |

`.emet` には、`Program` と `Operator` の語も無い。
`.gm` では `Program` の語が `manual` の二か所にあるが、どちらも説明の文である。

golem のテストでは、`PathDrawingSpec.hs`、`DrawingSpec.hs`、`DrawnFigureSpec.hs` に直に書いた命令の列のうち、三つに当たるものは一つだった。
`DrawingSpec.hs` の [root ADR 0792](0792-paint-emet-drawings-on-their-plates.md) のテストが、パスの途中で塗りの色を変える。
このテストは PDF を書く関数を直に呼ぶので、`resolvePdfProgram` を通らない。

## 実装すること

### 1. 逆行列を持たない行列を E06104 にする

`ConcatMatrix a b c d e f` は、`ad = bc` なら誤りとする。
値は、Emet が返した有理数のまま、丸めずに比べる。
`Layout.Drawing` の行列と同じ条件である。

行列は一つずつ調べ、掛け合わせた結果は調べない。
逆行列を持つ行列だけを掛け合わせると、結果も必ず逆行列を持つためである。

### 2. パスの途中のほかの命令を E06104 にする

パスの途中には、次の命令だけを許す。

- パスの構築: `PdfMoveTo`、`PdfLineTo`、`PdfCurveTo`、`PdfClosePath`、`Rect`
- パスを使い終える命令: `PdfStroke`、`PdfFill`、`FillEvenOdd`、`FillStroke`、`FillStrokeEvenOdd`、`EndPath`、`Clip`、`ClipEvenOdd`

残りの命令は、どれもパスの途中では誤りとする。

### 3. 負の位相を 0 以上に直す

`Dash` の位相が負なら、破線の長さの和の 2 倍を、0 以上になるまで足す。
足す回数は、0 以上になる最小の回数とする。
長さの列が空なら実線なので、負の位相は 0 にする。
0 以上の位相は変えない。

直すのは `resolvePdfProgram` とし、PDF を書く処理は変えない。

### 4. 理由の文

E06104 の理由は、今の文にそろえて演算子の名前で書く。

| 誤り | 理由の文 |
| --- | --- |
| 逆行列を持たない行列 | `PDF の cm の行列は逆行列を持つものにします` |
| パスの途中の命令 | `PDF の <演算子> をパスの途中に置けません` |

`<演算子>` は、命令に応じて `q`、`Q`、`cm`、`w`、`J`、`j`、`M`、`d`、`cs`、`CS`、`sc`、`SC`、`sh` のどれかとする。
`FillColor` は `sc`、`StrokeColor` は `SC` とする。

一つの図版に誤りがいくつあっても、今と同じく、E06104 は一つだけ出す。
理由は、列の先頭に最も近い誤りのものとする。
一つの命令に誤りが二つあるときは、パスの途中であることを、値の誤りより先に出す。

### 5. キャッシュと文書

- 評価のキャッシュの版 `evalMagic`（`fb8f2e435` では `GOLEM_GALLEY_EVAL_V5`）を、実装の時点の値から一つ上げる。キャッシュのキーに Golem の版は入らない（[Evaluate.hs](https://github.com/tett23/golem/blob/fb8f2e43565aafa45375c07eba40e3cb178690a6/modules/golem-evaluate/src/Golem/Evaluate.hs#L410-L421)）ので、上げなければ、前の版が受け付けた図版をゲラのビルドが使い続ける。
- `docs/specifications.md` の「Emet が返す PDF の描画命令」の節に、二つの誤りと、負の位相の直し方を書く。

## 実装しないこと

- 丸めた後の値は検査しない。たとえば `ConcatMatrix 0.000001 0 0 1 0 0` は逆行列を持つが、`0 0 0 1 0 0 cm` と書かれる。丸めは座標や線幅にも及ぶ書き出しの精度の問題であり、`Layout.Drawing` の行列も丸める前の値で調べているので、ここでは分けて扱わない。
- 破線の長さが丸めですべて 0 になる場合も、同じ理由で検査しない。
- SVG と `Layout.Drawing` の図版の検査と出力は変えない。SVG の `stroke-dashoffset` の負の値も、この ADR では扱わない。
- PDF を書く側（`golem-pdf`）には検査を足さない。
- 警告の段階は設けない。

## 不変条件

- I1: `ad = bc` の `ConcatMatrix` を含む命令列は、E06104 になり、図版を置かない。
- I2: パスの途中に、「実装すること」の 2 で許した命令のほかの命令がある命令列は、E06104 になり、図版を置かない。
- I3: 受け付けた命令列の `Dash` の位相は 0 以上であり、元の位相との差は、長さの和の 2 倍の整数倍である。長さの列が空のときは、元の位相が負なら 0 である。
- I4: 今の検査を通り、`ad = bc` の行列、パスの途中のほかの命令、負の位相のどれも含まない命令列は、この変更の前と同じ命令列に解決される。
- I5: 誤りがいくつあっても、一つの図版の E06104 は一つで、理由は列の先頭に最も近い誤りのものである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の列 | 変わらない | I4 |
| `[ConcatMatrix 0 0 0 0 0 0]` | E06104 | I1 |
| `[ConcatMatrix 1 2 2 4 0 0]` | E06104 | I1 |
| `[ConcatMatrix 1 2 2 5 0 0]` | 変わらない | I4 |
| `[ConcatMatrix (0 - 1) 0 0 1 0 0]`（裏返し） | 変わらない | I4 |
| `[Rect 0 0 5 5, LineWidth 1, PdfStroke]` | E06104 | I2 |
| `[PdfMoveTo 0 0, FillColor "mag", PdfLineTo 5 5, PdfFill]` | E06104 | I2 |
| `[Rect 0 0 5 5, LineWidth 1, EndPath]` | E06104 | I2 |
| `[LineWidth 1, Rect 0 0 5 5, PdfStroke, LineWidth 2]` | 変わらない | I4 |
| `[SaveState, Rect 0 0 5 5, Clip, Shading "wash", RestoreState]` | 変わらない | I4 |
| `[Rect 0 0 5 5, PdfMoveTo 1 1, PdfLineTo 2 2, PdfFill]`（二つの部分パス） | 変わらない | I4 |
| `[Dash [6, 3] (0 - 2)]` | 位相 16 | I3 |
| `[Dash [6, 3] (0 - 18)]` | 位相 0 | I3 |
| `[Dash [6, 3] (0 - 19)]` | 位相 17 | I3 |
| `[Dash [6] (0 - 2)]` | 位相 10 | I3 |
| `[Dash [] (0 - 2)]` | 位相 0 | I3 |
| `[Dash [6, 3] 20]` | 位相 20 のまま | I3, I4 |
| `[Rect 0 0 5 5, LineWidth (0 - 1), ConcatMatrix 0 0 0 0 0 0, PdfStroke]` | `w` がパスの途中にあるという E06104 が一つ | I5 |

## 受けいれ条件

- A1: `samples` と `manual` のどの本も、変更の前と後で、組版の結果（PDF の識別子と日時を除く）と diagnostics が変わらない。
- A2: 上の「今の出力」の表の命令列のうち、位相の行を除く七つは、終了コード 1 と、呼び出し位置の E06104 一つになる。
- A3: 位相の行の命令列は、印刷用と画面用の PDF に `[6 3] 16 d` と書かれる。
- A4: 今ある `Pdf.Program` のテストは、期待する値を変えずに通る。

## テスト設計

- I1、I2、I3、I5、A2、A3 は、`modules/golem-driver/test/PathDrawingSpec.hs` に足す。E06104 の位置と理由の文、図版が無いこと、content stream の `d` を確かめる。
- I2 は、パスの途中に置けない命令の 13 種類すべてを、`Rect` と `PdfStroke` の間に一つずつ置いて確かめる。
- I4 は、同じファイルの [root ADR 0803](0803-give-pdf-operators-distinct-names.md) I3 のテスト（命令ごとの content stream）が、期待する値を変えずに通ることと、上の表の「変わらない」の行で確かめる。
- A1 は、実装の PR で一度、変更の前後の出力を比べて記録する。
- テストの名前は、`root ADR 0813 I1: ` のように番号で始める。

## トレードオフ

### 負の位相

| 案 | 利点 | 欠点 |
| --- | --- | --- |
| a. 0 以上に直して書く（採る） | 正しい PDF 2.0 の値を断らない。確かめた二つの読み手で、`[6, 3]` の絵がそろう | 書いた数と PDF の数が違う |
| b. E06104 にする | 検査が一行で済む。前の仕様書の文と同じになる | ISO 32000-1 が禁じていない値を断る。破線を後ろへずらす計算を、書き手が直すことになる |
| c. そのまま書く（今のまま） | 変更が無い | ISO 32000-1 に意味の定めが無く、読み手で絵が変わる |

案 a の意味の根拠は、PDFBox が引用する PDF 2.0 の文であり、規格の本文では確かめていない。
ただし、長さの和の 2 倍は、長さの個数が奇数でも偶数でも破線の周期の整数倍である。
そのため、位相を周期の中の位置と読むかぎり、この直し方は破線を変えない。

案 a でも、長さの個数が奇数のときは、読み手の違いが残りうる。
MuPDF は `Dash [6]` の位相 `10` を、PDFium と違って位相 `4` と同じ絵に描いた。
これは正の位相でも起きる読み手の側の違いなので、Golem では直さない。

### パスの途中の命令

| 案 | 利点 | 欠点 |
| --- | --- | --- |
| a. E06104 にする（採る） | 仕様に反する PDF を書かない。書き手は命令の順序を直せば済む | PDFium と MuPDF で描けていた列も断る |
| b. 命令をパスの前へ動かす | 書き手が直さなくてよい | 命令を列の順に書くという [root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) の決まりに反する。`SaveState` と `RestoreState` は、動かすと意味が変わりうる |
| c. 警告にして書く | 今の原稿が通り続ける | 仕様に反する PDF が残り、[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md) の I3 を満たさない |

色と線の属性だけを許す案は採らない。
図 9 は、色もパスオブジェクトの中に許していないためである。

### 逆行列を持たない行列

ISO 32000-1 は、この行列を禁じてはいない。
それでも誤りにするのは、確かめた読み手で図版が黙って消え、`Layout.Drawing` では既に同じ行列が E06104 だからである。
倍率を 0 にして図形を隠す書き方はできなくなるので、書き手は命令を列から除く。

### 今入れる理由

数えた範囲では、この変更で壊れる見本とマニュアルは無い。
手元に無い利用者の `.emet` は数えていない。
壊れる場合は、呼び出し位置の E06104 になり、黙って絵が変わることはない。

## 参考文献

- [root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md)
- [root ADR 0792](0792-paint-emet-drawings-on-their-plates.md)
- [root ADR 0803](0803-give-pdf-operators-distinct-names.md)
- ISO 32000-1:2008, Document management, Portable document format, Part 1: PDF 1.7. 8.2 Graphics Objects（表 51、図 9）、8.3.4 Transformation Matrices、8.4.3.6 Line Dash Pattern。 <https://opensource.adobe.com/dc-acrobat-sdk-docs/pdfstandards/PDF32000_2008.pdf>
- Apache PDFBox, `PDLineDashPattern.java`（2024-02-13 の `73a98dbfe`）。ISO 32000-2 の 8.4.3.6 を引用する二次情報。 <https://github.com/apache/pdfbox/blob/73a98dbfe02d6ef466079c475e759d88c1d1f72d/pdfbox/src/main/java/org/apache/pdfbox/pdmodel/graphics/PDLineDashPattern.java>
