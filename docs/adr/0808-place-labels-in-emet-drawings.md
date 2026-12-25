# ADR 0808: Emet の図版に、字を置くラベルを足す

Status: accepted-pending

## 文脈

Emet の関数が返す図版 `Layout.Drawing` には、字を置く手段が無い。
図版の描画項目 `DrawingItem` は、パスの `Path` と、変換を掛けるまとまりの `Group` だけである（[root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md)）。
このため、軸の名前、状態の名前、記号を図の中に書けない。

書き手は今、字を諦めて、キャプションで補っている。
見本の `samples/regex-engine` は、状態遷移図の円と矢印だけを描き、状態の名前と遷移の字をキャプションに書く。

字を足すには、字の幅の扱いを決める必要がある。
字を円の中央や軸の右端にそろえるには、字の幅が要る。
しかし、Emet の関数は、フォントを読まない評価の段階で動く。

そこで、この ADR は、Emet が位置とそろえ方を書き、Golem が字の幅を測って置くラベルを、描画項目に足すと決める。

## 調査した事項

ソースは、main のコミット `862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b` を読んだ。
出力は、`golem 0.1.0-rc4`（コミット `3422a7ce4` のビルド）で小さな本を組んで調べた。

### Emet の図版

- `DrawingItem` の構成子は `Path` と `Group` だけである（[Prelude.hs の 410 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs#L409-L413)）。
  この宣言は Golem のソースにあり、Emet の値から図版への変換も Golem にある（[IR.hs の 1107 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-emet/src/Golem/Emet/IR.hs#L1107-L1135)）。
- 図版の解決は、スタイルだけを受け取り、フォントを受け取らない（[Drawing.hs の 17 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-eval/src/Golem/Eval/File/Drawing.hs#L17-L22)）。
  スウォッチの名前が無ければ、呼び出しの位置に E06104 を出す。
- 意味論 IR の CDDL（`modules/golem-doc/schema/golem-doc.cddl`）に、`Layout.Drawing` は無い。
- PDF では、図版を一つの Form XObject にし、その `BBox` を図版の寸法とする（[Writer.hs の 1482 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L1482-L1502)）。
  Form のリソースに、フォントは無い。
  幅 100、高さ 50 の図版に、右と下へはみ出す四角形を描くと、はみ出した部分は黙って切れた。
- `@figure` の `width` を省くと、図版は行長まで拡大される。
  幅 100 の図版に `width=100pt` を書くと、寸法のとおりの大きさになった。
- HTML と EPUB は、`Layout.Drawing` を G08118 のエラーで断る（[Driver.hs の 1231 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-driver/src/Golem/Driver.hs#L1230-L1239)）。

### 図の中の字の前例

- TikZ のノードの字は、PDF では本文と同じフォントの文字として、SVG では輪郭のパスとして書く（[root ADR 0642](0642-tikz-drawings.md)）。
  TikZ の字の IR は、位置、役割と、字と数式の並びを持つ。
- 文字で描いた絵（`TextArt`）は、PDF でも字を輪郭のパスにする（[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)）。
- `Pdf.Program` は、テキストの命令とフォントの選択を持たない（[root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md)）。

どちらの前例も、フォントに無い字を黙って描く。
本文に U+13000 を書くと G08100 の警告が出る。
同じ字を TikZ のノードか `TextArt` に書くと、`golem build` は何も出さず、図に豆腐を描いた。
TikZ では、字の使用をフォントの埋め込みにだけ渡し、検査が読む字の一覧には渡さないためである（[Draw.hs の 1205 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1205)、[同 2954 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2954)）。
この一覧は、G08100、G09002（字形の無い字）、G09004（小さすぎる字）の元になる。

TikZ のノードの数式も、誤りを黙って描く。
`$\nosuch x$` は、本文の `[math: …]` なら G02802 のエラーだが、ノードでは `?x` と描かれた。
数式のフォントに無い U+13000 は、ノードから消えた。

### Emet の名前と網羅性

- `import golem::layout::*` を書いたファイルが同じ名前を宣言すると、E03012 のエラーになる。
  関数 `path`、構成子 `Group`、型 `Transform` で確かめた。
  `import golem_host` を書いたファイルでも、構成子 `Group` を宣言すると E02104 になる。
- `DrawingItem` を `case` で分けるコードは、構成子が足りないと E02103 のエラーになる。
- `Text` は、`golem::types` がインラインの構成子の名前に使っている。
- 欄の名前を書いて `data` の値を作ることと、`s.size` で欄を読むことはできる。
  `{ s | size = 30 }` で欄を替えることは、`data` で宣言した型では E02101 のエラーになった。

## 実装すること

この ADR は、[root ADR 0792](0792-paint-emet-drawings-on-their-plates.md) と [root ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md) の後に実装する。

### ラベル

`golem::layout` の `DrawingItem` に、構成子 `Label` を足す。
この ADR では、`Label` で置く字の並びを「ラベル」と呼ぶ。

```haskell
pub data DrawingItem = Path … | Group … | Label LabelStyle Rat Rat (List LabelPart)
pub data LabelStyle = LabelStyle { font :: Maybe Symbol, size :: Rat, fill :: Symbol, anchor :: LabelAnchor }
pub data LabelAnchor = AnchorStart | AnchorMiddle | AnchorEnd
pub data LabelPart = LabelText String | LabelMath String
```

状態の名前 q₀ を円の中央に置き、軸の名前を右端にそろえる例を示す。

```haskell
name :: LabelStyle
name = LabelStyle { font = Nothing, size = 9, fill = :"ink", anchor = AnchorMiddle }

axis :: LabelStyle
axis = LabelStyle { font = Just (:"sans"), size = 7, fill = :"ink", anchor = AnchorEnd }

items :: List DrawingItem
items = [Label name 85 88 [LabelMath "q_0"], Label axis 165 160 [LabelText "距離 ", LabelMath "r/a_0"]]
```

| 値 | 意味 |
| --- | --- |
| `font` | `style.toml` の `[fonts.<役割>]` の役割の名前。`Nothing` は本文の役割 |
| `size` | 字の大きさ。図版の座標と同じポイント |
| `fill` | 字の色のスウォッチ |
| `anchor` | 二つの `Rat` が示す点に、ラベルの左端、中央、右端のどれを合わせるか |
| 二つの `Rat` | 点の x と、欧文のベースラインの y。図版の左上が原点で、右と下が正 |
| `LabelText` | 字 |
| `LabelMath` | `[math: …]` の中身と同じ書き方の数式 |

縦の位置は、ベースラインだけで決める。
縦の中央や上端にそろえる y は、`size` からの足し算で求まり、字の幅を要しない。

`golem::layout` に、小文字の関数は足さない。
`label` のような名前の関数を足すと、同じ名前を宣言した今のファイルが E03012 になるためである。

### 組み方

ラベルの部分は、左から順に隙間を空けずに並べる。
`LabelText` は、TikZ のノードの字と同じく、役割のフォントで横組みにシェイピングする。
和文と欧文のフォントの選び方、`unicode-fonts`、役割の OpenType の機能は、本文と同じ規則に従う。
改行、JLReq の字間、和欧間のアキ、`regex-styles` は当てない。
縦組みの本でも、ラベルは横に組む。

`LabelMath` は、`[math: …]` と同じ文法と `style.toml` のマクロで読み、行の中の数式として `size` の大きさで組む。
字も数式の罫も `fill` で塗る。

ラベルの幅は、`LabelText` では送り幅の和、`LabelMath` では数式の箱の幅とし、その合計とする。
Golem は、この幅と `anchor` から左端を決める。

`Group` の変換と図版の拡大縮小は、パスと同じく、ラベルの位置と字の形の両方に掛ける。
字を回すには、`Group` の `Rotate` を使う。

### PDF

ラベルは、フォントの文字として書く。
使うフォントは、本文と同じ許可の検査を通し、使った字形だけを埋め込む。

描く順序は、描画項目の列の順とする。
図版をラベルの所で区切り、ラベルの間の項目はそれぞれ Form XObject に、ラベルはページの内容に書く。
Form に掛かる `Group` の変換は、区切った後のどの Form にも残す。

印刷用 PDF では、ラベルの塗りは、`fill` のスウォッチの版、濃度、`overprint-fill`、`overprint-mode` に従う（[root ADR 0792](0792-paint-emet-drawings-on-their-plates.md)）。
画面用 PDF では、代替色を sRGB で書く。

タグつき PDF では、ラベルは図版の `Figure` の中身とし、`Formula` などの要素を足さない。
`/Alt` は、これまでどおり図版の代替テキストだけとする。
ラベルの字を代替テキストへ自動で足さない。
マニュアルには、ラベルが伝える内容を代替テキストに書くことを説明する。

### ほかの出力

| 出力 | ラベル |
| --- | --- |
| プロジェクトを渡した `golem svg` | 字形と数式の罫を、代替色で塗った輪郭のパスにする |
| `.gm` か `.emet` を一つ渡した `golem svg` | フォントを読まないので、G08122 のエラー |
| テキスト、Markdown | 出さない。これまでどおり図版の代替テキストを使う |
| HTML、EPUB | 図版の全体が、これまでどおり G08118 のエラー |

`golem svg` は、書き出す図版にラベルがあるときだけフォントを読む。

### 誤りと検査

返り値の誤りは、呼び出しの位置に E06104 を出し、図版を描かない。
対象は次のとおりである。

- `font` の役割が `style.toml` に無い。
- `fill` のスウォッチが無い。
- `size` が範囲内の正の値でないか、座標が範囲の外にある。
- `LabelText` に、改行、タブ、そのほかの制御文字がある。

ほかの誤りと検査は、本文の字と同じコードで知らせる。
位置は、どれも図版の呼び出しとする。
一つの図版にラベルがいくつもあるので、数式の誤りのメッセージには、その `LabelMath` の原文を添える。

| 起きたこと | 知らせ方 |
| --- | --- |
| 数式の誤り | `[math: …]` と同じコードのエラー（G02802 など） |
| 数式があり、`[fonts.math]` が無い | PDF と `golem svg` で G08800 |
| フォントに字形が無い | `golem build` で G08100、`golem preflight` で G09002。数式の字も数える |
| 同じことが `golem svg` で起きた | G08122 のエラー |
| カラーかビットマップの字形しか無い | PDF と `golem svg` で G08127 のエラー |
| ラベルが図版の外に出る | G08159 の警告 |
| 字が小さい | `golem preflight` で G09004 |

G08159 は、新しいコードである。
`LabelText` の範囲は、幅と、ベースラインの上 0.88、下 0.12 に `size` を掛けた高さの矩形とする。
`LabelMath` の範囲は、数式の箱とする。
比べるときに値を丸めない。
変換を掛けた範囲が図版の矩形の外に出たら、ラベルごとに一つ出す。
ラベルは切らずに描く。

```text
図版のラベルが図版の外に出ています: 「距離 r/a_0」（右に 3.2pt）
```

G09004 では、紙面での字の大きさを調べる。
紙面での大きさは、`size` に、[root ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md) の線の太さと同じ倍率を掛けた値とする。
数式では、添え字を含む字ごとの大きさを使う。
大きさの出どころは、`style.toml` の定義の代わりに「図版の字」とし、図版ごとにまとめる。

色の検査では、ラベルの `fill` を、0794 の「描画で実際に使う色」に加える。
字形を持つ字を一つも描かないラベルの色は数えない。

### 評価の結果のファイル

ゲラのビルドで残す評価の結果に、ラベルを加える。
形式の版（今は `GOLEM_GALLEY_EVAL_V5`）を一つ上げる。

プラグインの ABI の版は変えない。
`Layout.Drawing` は、プラグインに渡す意味論 IR に入らないためである。

### 文書と見本

- 仕様書の「Emet が返すレイアウト IR の図版」と「図版の検査」、使い手のマニュアルの Emet の章と付録に、ラベルを書く。
- `docs/diagnostics/` に G08159 を加え、G08100、G08122、G08127、G09002、G09004 の説明を改める。
- `samples/regex-engine` の状態遷移図に、状態の名前と遷移の字を入れる。

### ステータスの記録

採択したら、次の ADR のステータスの配列に要素を足す。

[root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md):

```text
{"part":"レイアウト IR の図版の描画項目","by":["docs/adr/0808-place-labels-in-emet-drawings.md"],"kind":"supplement"}
```

[root ADR 0584](0584-export-standalone-svg-drawings.md) と [root ADR 0586](0586-place-emet-drawings-and-export-figure-svgs.md):

```text
{"part":"ラベルを持つ図版の SVG","by":["docs/adr/0808-place-labels-in-emet-drawings.md"],"kind":"supplement"}
```

[root ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md):

```text
{"part":"調べる色と線 の ラベルの色","by":["docs/adr/0808-place-labels-in-emet-drawings.md"],"kind":"supplement"}
```

[golem-cli ADR 0008](../golem-cli/adr/0008-g0904-by-size-source-and-colour.md):

```text
{"part":"大きさの出どころ の 図版の字","by":["docs/adr/0808-place-labels-in-emet-drawings.md"],"kind":"supplement"}
```

## 実装しないこと

- 字の幅や高さを Emet に返す関数。
- 折り返し、複数行、ルビ、圏点、縦書き、文字スタイル、相互参照、注。
- 字の縁取りと、グラデーションの塗り。
- `Pdf.Program` への字の命令。
- HTML と EPUB への `Layout.Drawing` の出力。
- TikZ と `TextArt` の字の、今の振る舞いの変更。
  フォントに無い字と数式の誤りを知らせないことは、別に決める。

## 型とデータ構造

図版の描画項目 `Item` に、ラベルを足す。
解決した後の `LabelMath` は、原文と、読んだ数式の構文木を持つ。

```text
Item  += Label {style: LabelStyle, at: (Rational, Rational), parts: List<LabelPart>}
LabelStyle  = {font: Text?, size: Rational, fill: Paint, anchor: Start | Middle | End}
LabelPart   = Literal(Text) | Formula(source: Text, MathExpr)
```

`Paint` は 0792 の型である。

字と数式を測って置く処理は、TikZ のラベルと共有する。
共有する処理は、部分の列、役割、大きさを受け取り、置いた字形と罫、幅、見つけた誤りを返す。
TikZ の図の IR と `Item` は、座標の向きと数の型が違うので、一つにしない。

## 不変条件

- I1: ラベルを持たない図版だけの本では、PDF と SVG のバイト列がこの変更の前と一致する。
- I2: PDF と SVG で、パスとラベルを描く順序は、`Group` を展開した描画項目の順序と一致する。
- I3: 変換を掛ける前のラベルの左端は、幅を `w` として、`AnchorStart` では `x`、`AnchorMiddle` では `x − w/2`、`AnchorEnd` では `x − w` であり、ベースラインは `y` である。
- I4: 印刷用 PDF のラベルの字と罫は、どれも `fill` のスウォッチの版、濃度、オーバープリントで塗られる。
- I5: PDF から抽出した文字列に、`LabelText` の字が描画項目の順に現れ、図版の `/Alt` はラベルの有無で変わらない。
- I6: ラベルにフォントに無い字があるとき、かつそのときに限り、その字の G08100 が `golem build` で、G09002 が `golem preflight` で出る。
- I7: E06104、数式の誤り、G08127 のどれかになるラベルがあれば、その出力を書かない。
- I8: G08159 は、範囲が図版の矩形の外に出るラベルごとに一つだけ出て、字はどれも切れない。
- I9: ラベルの G09004 は、紙面での大きさが `min-size` 未満の字があるときに限り出る。
- I10: プロジェクトから書いた SVG と PDF で、図版の寸法に対する字形の位置と大きさが一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| ラベルの無い図版 | バイト列が変わらない | I1 |
| 部分の列が空か、`LabelText ""` | 何も描かず、diagnostic なし | I2, I8 |
| パス、ラベル、パスの順で重ねる | 後のパスがラベルを隠す | I2 |
| `Group` の中のパス、ラベル、パス | 三つに同じ変換が掛かる | I2, I3 |
| 同じ点に三つの `anchor` | 左端が `w/2` ずつ違う | I3 |
| 特色のスウォッチの字と分数の罫 | どちらも特色の版だけに出る | I4 |
| `LabelText "A"` と `LabelText "B"` | 抽出した文字列に A、B の順 | I5 |
| 本文に無く、ラベルだけにある U+13000 | G08100 が一つ | I6 |
| 数式の中の U+13000 | G08100 が一つ | I6 |
| `LabelMath "\\nosuch x"` | G02802 が一つで、PDF なし | I7 |
| 宣言の無い役割、`size` が 0、改行を含む字 | それぞれ E06104 | I7 |
| 範囲の右端が図版の右端とちょうど同じ | G08159 なし | I8 |
| 範囲の右端が図版の右端を 0.01pt 超える | G08159 が一つ | I8 |
| 紙面でちょうど `min-size` の字と、1sp 小さい字 | 後だけ G09004 | I9 |
| `min-size` の字を持つ図版を 0.5 倍で置く | G09004 が一つ | I9 |
| ラベルを持つ `.emet` を一つだけ渡した `golem svg` | G08122 で、SVG なし | I7 |

## 受けいれ条件

- A1: `samples/regex-engine` の状態遷移図で、状態の名前が円の中に、遷移の字が矢印のそばに出て、diagnostic が増えない。
- A2: A1 の PDF をビューアで開き、状態の名前を検索できる。

## テスト設計

I2 から I4 と I10 は、golem-typeset のテストで確かめる。
`Path` と `Label` を並べた長さ 3 までの列と、それを `Group` に入れた列を総当たりし、描く順序、位置、色を期待値と比べる。
変換は、移動、30 度の回転、0.5 倍とする。

I1 は、今ある図版のテストの出力を、変更の前の固定値と比べる。

I5 から I9 は、golem-driver と golem-preflight のテストで、表の入力を一つずつ組んで確かめる。
I6 では、同じ字を本文に書いたときの diagnostic と、コードと字を比べる。
I7 では、前の成果物の代わりに新しい PDF や SVG が書かれないことも確かめる。

A1 の diagnostic は golem-driver のテストで、字の位置は、PDF を画像にしてメンテナーが目で確かめる。
A2 は、メンテナーが手で確かめる。

## トレードオフ

字を輪郭のパスにする案は、Form を分けずに済み、色の検査もパスとして働く。
しかし、PDF で字を検索できず、G08100 と G09004 からも漏れる。
同じ図の中の字を文字として書くと決めた TikZ とも食い違うので、採らない。

ラベルの中身を `Inline` の列にする案は、文字スタイルや上付きをそのまま使える。
しかし、注、相互参照、改行など、図の中で意味を持たない要素が多く、型が許すものの大半を実行時に断ることになる。
添え字と斜体は数式で書けるので、字と数式だけの型にする。
代わりに、本文のフォントの上付きと下付きは、フォントが U+2080 などの字を持つときに限って書ける。

書体、大きさ、色を文字スタイルの名前でまとめて引く案もある。
その `size` は紙面の大きさなので、図版と一緒に拡大縮小する線や座標と釣り合わない。
色も、パスはスウォッチで指定する。
そこで、大きさは図版の座標で、色はスウォッチで書き、`style.toml` からは書体の役割だけを引く。

字の幅を Emet に返す案は、枠を字に合わせて伸ばせる。
しかし、評価の段階でフォントを読むことになり、フォントを替えるたびに評価をやり直す。
そろえる用途は `anchor` で足りるので、採らない。

字の大きさは、図版の拡大縮小に従う。
`@figure` の `width` を省くと図版は行長まで拡大されるので、書いた大きさのまま出すには、図版の幅を `width` に書く必要がある。

G08159 をエラーにする案もある。
範囲は字の墨ではなく送り幅と高さで決まるので、紙面では収まって見えるラベルもエラーになる。
切らずに描けば結果は紙面で見えるので、警告とする。

構成子を足すと、今ある Emet のファイルの一部がエラーになる。
`DrawingItem` を `case` で分けて `_` の枝を持たないファイルは E02103 に、`Label` などの名前を自分で宣言して `golem::layout` を取り込むファイルは E03012 か E02104 になる。
どちらも黙って意味を変えず、直す場所を示す。

## 参考文献

- ISO 32000-1:2008, 8.10 Form XObjects, 9.4 Text Objects, 14.9.3 Alternate Descriptions
