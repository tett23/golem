# ADR 0804: TikZ の字の指定を、図に描くかエラーにする

Status: superseded [{"part":"エラーにするもののうち、\\textbf、\\textit、\\bfseries、\\itshape、text width、align=justify","by":["docs/adr/0805-set-tikz-text-with-paragraph-machinery.md"],"kind":"replace"},{"part":"型の LabelRun","by":["docs/adr/0805-set-tikz-text-with-paragraph-machinery.md"],"kind":"supplement"},{"part":"「ノードの字の書き方」の行送りと、不変条件の I6 の間隔","by":["docs/adr/0820-widen-tikz-lines-around-tall-formulas.md"],"kind":"replace"}]

## 文脈

TikZ の図のノードに書いた字の指定が、無視されたまま組み上がる。
色、大きさ、回転を指定した字は、黒で、本文の大きさで、水平に出る。
`\textbf{…}` や `\\` は、命令の綴りのまま字として刷られる。
どれも diagnostic は出ず、ビルドは成功する。
化学の見本の本で見つかった。

原因の一つは、図の IR の字が、位置と文字列しか持たないことである。
[root ADR 0642](0642-tikz-drawings.md) は、色名、`rotate`、`scale`、不透明度を受理すると決めた。
一方で、同じ ADR の IR の `Label` は、それらを持つ欄を定めていない。
そのため、受理した指定が字に届かない。

もう一つの原因は、ノードの字の読み方が決まっていないことである。
0642 が決めたのは、`$…$` を数式とすることだけである。
波括弧、`\%`、`\\` をどう読むかは、どの ADR にも無い。

メンテナーは、Golem が黙って変なことをしないことを重んじると決めている。
そこで、この ADR は、ノードの字に届く指定を一つずつ「描く」と「エラーにする」に分ける。

## 調査した事項

Golem のソースは、main の `862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b` で読んだ。
出力は、`3422a7ce4` からビルドした `golem 0.1.0-rc4` で組み、PDF を画像にして見た。
この二つのあいだで、golem-tikz と golem-typeset の `Tikz.hs` に差は無い。
TikZ の仕様は、PGF の `f7bdae8df` のマニュアルとソースで確かめた。
TeX は手元に無いので、TikZ の出力とは見比べていない。

### 今の出力

| 書いたもの | 今の出力 |
| --- | --- |
| `\node[red]`、`\node[text=red]`、`\draw[red] … node{…}` | 字は黒 |
| `\node[draw,rotate=45]` | 枠だけが回り、字は水平のまま枠からはみ出す |
| `\node[draw,scale=2]` | 枠も字も元の大きさ |
| `\node[draw,shift={(3,1)}]` | 動かない。`xshift` と `yshift` では動く |
| `\node[opacity=0.3]`、`text opacity=0.3` | 字は不透明 |
| `\node[draw,font=\Large]` | 枠だけが大きくなり、字は元の大きさ |
| `every node/.style={draw,red}` | 枠は赤くなり、字は赤くならない |
| `\node[draw] {A\\Bbbbbbb\\C}` | 枠は三行の高さになり、字は一行で `A\\Bbbbbbb\\C` と出る |
| `{\Large Large}`、`\textbf{bold}`、`50\%` | 綴りのまま出る |
| `\foreach \x/\l in {1/{34}}` の `\l` | `{34}` と出る |
| `text width=2cm`、`transform shape` | 何も変わらない |
| `\clip` の外にかかるノードの字 | 切られずに出る |
| `axis` の枠つきのグラフの `ylabel` | 水平に出て、軸と目盛りの字に重なる |

HTML に書き出した SVG でも、`red`、`rotate=90`、`font=\small` を書いた字は、すべて `rgb(0,0,0)` で、回転を持たない。

`ylabel` の重なりは、回転が字に届かないことの現れである。
`axis` は、縦軸の名前を `rotate=90` のノードに展開する（[Plot.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz/Plot.hs#L155-L158)）。

### 今の実装

- IR の `TikzLabel` は、位置、役割、中身だけを持つ（[IR.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz/IR.hs#L69-L74)）。
- 字の行列は、IR に下ろすときに平行移動の成分だけを残して捨てる（[Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz.hs#L894-L895)）。
- PDF は字の色を墨 100%、SVG は `rgb(0,0,0)` に固定する（[Typeset/Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-typeset/src/Golem/Typeset/Tikz.hs#L378)）。
- 字の色、不透明度、大きさの倍率は、オプションとしてはすでに読んでいる（[Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz.hs#L422-L423)）。
- `text width` と `transform shape` は、読んだうえで何もしない（[Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz.hs#L577)）。
- PDF の書き出しには、字ごとに行列を持てる `TransformedGlyphRun` がある（[Writer.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L183-L290)）。

### 見本での使われ方

リポジトリの `.gm` にある `tikz` の囲み 238 個（作業中の化学の見本を除く）を調べた。
`ylabel` を持つ `axis` は 74 個あり、そのうち 56 個は、軸を中央に置かないグラフである。
この 56 個では、縦軸の名前に `rotate=90` が付く。
字の大きさを決める `font=` を使う図は 2 個、0642 の受理表に無い `thick` は 130 回使われている。

### TikZ の仕様

- 字の色は、最後に指定した `color=` の色で、外から引き継ぐ。`text=` は字だけの色を決め、後の `color=` がそれを上書きする（[shapes.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-shapes.tex#L779-L801)）。
- `text opacity` は、字の不透明度を `fill opacity` より優先して決める（[transparency.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-transparency.tex#L179-L180)）。
- ノードのオプションに書いた変換は、いつもノードに掛かる。外側の変換は、`transform shape` を書いたときだけノードに掛かる（[shapes.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-shapes.tex#L1770-L1812)）。
- `font` は字だけを変え、ノードの寸法の `em` を変えない（[shapes.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-shapes.tex#L834-L839)）。
- `\\` は、`align` か `text width` を書いたノードで改行になる（[shapes.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-shapes.tex#L944-L958)）。`align` が無ければ、TikZ は `\\` を定義し直さない（[tikz.code.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/tex/generic/pgf/frontendlayer/tikz/tikz.code.tex#L4212-L4230)）。
- `\foreach` の項目は、コンマを含むときに波括弧で囲む（[pgffor.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-pgffor.tex#L165-L171)）。

## 実装すること

### 原則

図に書いた命令とキーは、図に反映されるか、エラーになるかのどちらかとする。
読んだうえで無視することはしない。

[root ADR 0642](0642-tikz-drawings.md) の I2 は、範囲の表に無いキーをすべてエラーにすると定めている。
この ADR は、I2 をこの原則に置き換える。
`thick` や `rounded corners` のように、表に無くても今描けているキーは受理を続け、仕様書の表に書き足す。
I2 をそのまま守ると、見本で使っている `thick` が 130 か所でエラーになるためである。

次のキーは、図を変えなくても受理する。

| キー | 理由 |
| --- | --- |
| `ampersand replacement` | `\&` をいつも区切りとして読む |
| `compat` | pgfplots の版を選ぶだけで、Golem の図は一通りである |
| 囲みの図の `baseline` | [root ADR 0786](0786-place-tikz-pictures-in-lines.md) が、値を見ずに読み捨てると決めている |

`name=` は、`(名前)` と同じく、ノードに名前を付けるキーとして読む。
今は読み捨てていて、`(名前)` で指すと G08817 になる。

今は読み捨てているほかのキーは、エラーにする。
シェーディングの色のキー、`tension`、`relative`、`aspect`、`allow upside down`、知らない `decoration`、`axis` の `legend style`、`tick align`、`minor tick num`、それに `\pgfplotsset` と `\usepgfplotslibrary` がこれに当たる。
命令は G08811、キーは G08812 とする。
どれも 0642 の I2 ですでにエラーと決まっているので、この ADR の採択を待たずに直してよい。

パスの途中に書いた `[…]` も、G08812 のエラーにする。
`\draw (0,0) [red] -- (1,0);` の `[red]` がこれに当たり、今は読み捨てている。
座標の中の `([yshift=1mm]A.east)` は今も有効なので、変えない。

見本の図 238 個に、ここで新しくエラーになるキー、命令、`[…]` を使うものは無い。

### ノードの字に適用されるキー

次のキーを、ノードと、`label` の字と、行列のセルと、tikz-cd の矢印のラベルに適用する。
ノードのオプションのほか、`every node/.style`、スタイル、パスや `scope` から引き継いだものも同じに適用する。

| キー | 適用のしかた |
| --- | --- |
| 色名、`color=` | 字の色。線や塗りの色と同じ規則でスウォッチを引く |
| `text=` | 字だけの色。`color=` と色名とのあいだでは、後に書いたほうが勝つ |
| `opacity`、`fill opacity`、`text opacity` | 字の不透明度。`text opacity` があればその値、無ければ塗りの不透明度 |
| ノードに書いた `rotate`、`scale` | 枠と字を、アンカーの点を中心に同じだけ回し、拡大する |
| ノードに書いた `shift` | `xshift` と `yshift` と同じく、枠と字を動かす |
| `font=` の大きさの命令 | 字の大きさ。枠の `em` は変えない |
| `align` の `left`、`center`、`right`、`flush left`、`flush center`、`flush right` | 複数の行のそろえ方。`flush` の有無で違いは無い |

数式も字と同じに、色、不透明度、回転、大きさを変える。
分数の横線や根号も、字と同じ行列で回す。

`scope` やパスに書いた `scale` と `rotate` は、TikZ と同じく、ノードの位置だけを変え、字と枠は変えない。

`\clip` は、字にも適用する。

### ノードの字の書き方

`$…$` の外の字は、次のとおり読む。

| 書いたもの | 読み方 |
| --- | --- |
| `{…}` | まとまり。波括弧は字にしない |
| `\%`、`\&`、`\#`、`\_`、`\$`、`\{`、`\}` | その一字 |
| `\\` | 改行。`\\[寸法]` は、行の間隔をその寸法だけ足す |
| `\tiny`、`\scriptsize`、`\footnotesize`、`\small`、`\normalsize`、`\large`、`\Large`、`\LARGE`、`\huge`、`\Huge` | そのまとまりの終わりまでの字の大きさ |
| ほかの `\` で始まる命令 | G08811 のエラー |

- 大きさの倍率は、今の `font=` が使う値とする。
  順に 0.5、0.7、0.8、0.9、1、1.2、1.44、1.728、2.074、2.488 である。
  倍率は、`font=` の大きさにではなく、図の基準の大きさに掛ける。
- 命令の後の空白は、命令の終わりの印として読み、字にしない。
- 改行は、`align` が無くても行い、行を中央にそろえる。
- 行送りは、`font=` を掛けた大きさの 1.2 倍とする。
- 波括弧の中の `\\` は G08811 とする。
- 行列の中身では、`\&` と `\\` を今と同じくセルと行の区切りとして読み、この表はセルの中の字に当てる。
- `~` と `--` は、TeX の意味では読まず、書いたとおりの字にする。

`\foreach` の値は、項目と、`/` で区切った各部分の、外側の波括弧を一組だけ外してから代入する。
`{34}` は `34` に、`{(0,0)}` は座標として使える `(0,0)` になる。
`/` は、波括弧の外にあるものだけを区切りとする。

### エラーにするもの

次のものは描かず、エラーにする。

| 書いたもの | コード |
| --- | --- |
| 上の表に無い命令（`\textbf`、`\textcolor`、`\sffamily` など） | G08811 |
| `font=` の、大きさの命令でない値 | G08812（今は G08810） |
| `text width`、`align=justify`、`align=none` | G08812 |
| `transform shape` | G08812 |
| 字のあるノードに書いた、`rotate`、`scale`、`shift`、`xshift`、`yshift` のほかの変換 | G08812 |

メッセージには、直し方を書く。
`text width` には「`\\` で行を分ける」、`\textcolor` には「ノードを分けて色を付ける」と添える。

`\textbf` と `text width` は、[root ADR 0805](0805-set-tikz-text-with-paragraph-machinery.md) を採択して実装すれば描けるようになる。
それまでは、この表のとおりエラーにする。

### フォントに無い字

HTML と EPUB の図でも、フォントに無い字を G08100 で報告する。
[docs/adr/0081](0081-missing-glyphs-warn-in-build.md) がこれらの出力で報告しないのは、字を読書環境が描くからである。
しかし、図の SVG では Golem が字形の輪郭を描くので、その理由が当たらず、豆腐がそのまま出る。
重大度は、0081 と同じく dev で警告、prod でエラーとする。

PDF の囲みの図でも今は G08100 が出ないが、これは 0081 からの逸脱なので、この ADR とは別に直す。

### 実装の順

先にエラーを入れ、次に描く。

1. 字の書き方を読むパーサーを作り、「エラーにするもの」の表と、今は読み捨てているキーを、すべてエラーにする。
   `{…}`、エスケープ、`\foreach` の波括弧は、この段で正しく読む。
   `\\` と大きさの命令は、描けるようになる 2 の段まで G08811 とする。
2. IR に欄を足し、「ノードの字に適用されるキー」と、`\\` と大きさの命令を描く。
3. HTML と EPUB の G08100 を足す。

色、回転、不透明度、`font=` の大きさは、1 の段ではエラーにしない。
エラーにすると、見本のグラフ 56 個が `ylabel` の回転で止まるためである。
そのため、1 の段だけを入れた版はリリースしない。

### ステータスの記録

採択するときに、次の ADR のステータスの行に、この ADR を足す。

| ADR | part | kind |
| --- | --- | --- |
| [root ADR 0642](0642-tikz-drawings.md) | 不変条件の I2 | replace |
| [root ADR 0642](0642-tikz-drawings.md) | 範囲の表、型の `Label`、ノードの字の読み方 | supplement |
| [docs/adr/0081](0081-missing-glyphs-warn-in-build.md) | 報告するターゲット（HTML と EPUB の TikZ の図） | supplement |

## 実装しないこと

- `\textcolor`、`\color` のような、字の途中で色を変える命令。
- `\newcommand` などの TeX のマクロ。0642 の決まりのままとする。
- 字の折り返しと、太字と斜体。0805 で決める。
- 回したノードの縁に線をつなぐ位置の計算。
- `ylabel` や `name` のほかに、字に関わらないキーを新しく描けるようにすること。

## 型とデータ構造

`Label` に、行列、色、不透明度、クリップを足す。
中身は、大きさの倍率を持つ並びに変える。

```text
Label = {at: Point, matrix: (Rational, Rational, Rational, Rational), role: Text,
         color: Color, opacity: Rational, clip: List<Segment>, content: List<LabelRun>}
LabelRun = {scale: Rational, part: Literal(Text) | Formula(MathExpr)}
```

- `at` は、字の行頭のベースラインの点である。
- `matrix` は、`at` を原点として字に掛ける、回転と拡大の行列である。
  何も書かなければ単位行列になる。
- 複数の行のノードは、行ごとに一つの `Label` にする。
  行の位置は、`align` と行送りから golem-tikz が決める。
- `scale` は、図の基準の大きさに対する倍率である。`font=` の倍率は、ここに入れる。

golem-typeset は、PDF では `matrix` を字の行列に、SVG では輪郭の座標に掛ける。

## 不変条件

- I1: 受理するキーのどれにも、上の例外の表を除き、書いた図と書かない図の IR が異なる入力がある。
- I2: `$…$` の外にある、読み方の表に無い命令は、原稿の一か所ごとにちょうど一つの G08811 になる。
- I3: ノードごとに、IR の `Literal` に `\` は現れず、`{` と `}` は、`\foreach` の値を代入した後の `\{` と `\}` の数だけ現れる。
- I4: ノードに色 `c` が届けば、そのノードの字と数式の色は、PDF と SVG のどちらでも `c` である。
- I5: `inner sep` が 0 以上の長方形のノードでは、`rotate` と `scale` によらず、字の箱の四隅が枠の四辺形の中にある。
- I6: `n` 個の `\\` を持つノードは `n + 1` 行になり、隣り合う行のベースラインの間隔は、行送りに `\\[寸法]` の寸法を足した値である。
- I7: この ADR のキーと命令が字に届かない図は、PDF の描画の命令が変更の前と一致する。
- I8: PDF から抽出した文字列に、ノードの字が原文の順に現れる。
- I9: HTML か EPUB に組む図の字がフォントに無ければ、符号位置とフォントの組ごとにちょうど一つの G08100 になる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 中身が空のノード `{}` | `Label` は無く、エラーも無い | I7 |
| `{A}` に色が届かない | 今と同じ墨の字 | I7 |
| `\node[red]{A $x$}` | `A` と `x` がどちらも `red` | I4 |
| `\node[text=red,color=blue]{A}` | 青の字 | I4 |
| `\node[color=blue,text=red]{A}` | 赤の字 | I4 |
| `rotate=0`、`scale=1` | 書かない図と同じ描画 | I7 |
| `\node[draw,rotate=90]{A}` | 枠の中に、90 度回った字 | I5 |
| `{A\\B}` | 二行。中央にそろう | I6 |
| `{A\\}` | 二行。二行めは空 | I6 |
| `{A\\[2pt]B}` | 二行。間隔が 2pt 広い | I6 |
| `{{\Large A}B}` | `A` だけが 1.44 倍 | I3 |
| `{50\%}`、`{\{x\}}` | `50%`、`{x}` | I3 |
| `{\textbf{A}\textbf{B}}` | G08811 が二つ | I2 |
| `{$\mathbf{A}$}` | 太字の数式。エラー無し | I2 |
| `\foreach \l in {{34},b}` の `{\l}` | `34` と `b` | I3 |
| `text width=2cm`、`transform shape` | それぞれ G08812 が一つ | I1 |
| HTML だけに組む図に、フォントに無い字が一つ | G08100 が一つ | I9 |

## 受けいれ条件

- A1: I1 から I9 のテストが通る。
- A2: 枠つきの `axis` で、`ylabel` の字が縦軸の線、目盛り、目盛りの字のどれにも重ならない。
- A3: 化学の見本の、字の試しの図（この ADR の「今の出力」の表の書き方をすべて含むもの）を PDF と HTML に組み、画像で確かめて記録する。
- A4: 仕様書の TikZ の範囲の表と、[docs/markup.md](../markup.md) の TikZ の節に、字の書き方と、受理するキーのすべてを書く。

## テスト設計

- I1 から I3、I5、I6: golem-tikz のテストで、図の IR と diagnostic を確かめる。
- I4、I7 から I9: golem-driver の PDF と HTML のテストで、色の命令、描画の命令、抽出した文字列を確かめる。
- A2: `ylabel` の字の箱と、目盛りの字の箱と、軸の線を、golem-tikz のテストで比べる。
- A3 は手で確かめる。
- 色か回転が字に届く見本の図は、出力が変わる。変わったページを画像で見て、golden を更新する。

## トレードオフ

- エラーを増やすと、今は通っている原稿が止まる。
  止まるのは、指定が無視されているか、命令の綴りが刷られている原稿である。
  直す所が分かるほうを取る。
- 無視される指定を警告にとどめる案は退けた。
  綴りがそのまま刷られた図を持つ PDF が、警告を見落とすと入稿まで進むためである。
- 受理表に無いキーをすべてエラーにする案（0642 の I2 のまま）は退けた。
  描けているキーまで止まり、書き手に利点が無い。
- `align` の無い `\\` は、TikZ では改行にならない。
  Golem は改行にするので、`align` を書き忘れた図の見た目が TikZ と異なる。
  エラーにする案もあるが、書き手の求めるものは改行しか考えにくい。
- 1 の段と 2 の段のあいだは、色と回転が黙って無視される今の状態が残る。
  新しい警告のコードを足せば埋められるが、2 の段で使わなくなるコードが残る。

## 参考文献

- Till Tantau, The TikZ and PGF Packages, Manual for version 3.1（pgf `f7bdae8df`）。
  Nodes and Edges、Transparency、Repeating Things: The Foreach Statement の各章。
- pgf `f7bdae8df` の `tikz.code.tex`。
