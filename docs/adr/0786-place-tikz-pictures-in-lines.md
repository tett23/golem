# ADR 0786: 行の中に TikZ の図を置く

Status: superseded [{"part":"`caption` の値の中での `alt` の引用符と図の原文","by":["docs/adr/0787-read-quoted-arguments-in-tikz-captions.md"],"kind":"supplement"}]

## 文脈

[root ADR 0784](0784-write-math-with-explicit-commands.md) は、行の中の数式を `[math: 式]` と書き、行の中の TikZ の図を G02823 のエラーにすると決めた。
図のベースラインと行の高さの決まりが要るためである。

しかし、文の中で小さな図を使いたいことがある。
「矢印 → で示す」の矢印や、凡例の線の見本や、一行の可換図式がそれに当たる。
メンテナーは、`[math …]` の中では TeX と TikZ の両方の記法が使えるようにすると決めている。

この ADR は、行の中の図の書き方と、図を行に置く位置と、各出力での形を決める。

## 調査した事項

Golem のソースは、`main` の `603c15789` で確かめた。
TikZ の仕様は、PGF の `f7bdae8df` と tikz-cd の `ca0b856c0` の、マニュアルとソースで確かめた。
TeX は手元に無いので、TikZ の出力とは見比べていない。

### TikZ のベースライン

- 図の下端が、周りの文のベースラインに載る（[PGF のマニュアル](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-scopes.tex#L114-L121)）。
  下端には、線の太さの半分を含む。
- `baseline=寸法` は、その高さをベースラインに載せる。
  値を省いた `baseline` は `0pt` と同じである。
- `baseline=(座標)` は、図の終わりで座標を読み、その高さをベースラインに載せる。
  マニュアルの例は、`(X.base)` と `(current bounding box.north)` である。
- `baseline=default` は、何も書かないときと同じにする。
- ベースラインの点は、図の引数の scope を閉じた後に計算される（[tikz.code.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/tex/generic/pgf/frontendlayer/tikz/tikz.code.tex#L1738-L1751)）。
  そのため、図の引数の `scale` などは、`baseline` の寸法と数の座標には当たらない。
- `\tikz` の後に波括弧が無ければ、次の `;` までの一文を図にする（[PGF のマニュアル](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-scopes.tex#L228-L244)）。
- `tikzcd` の既定は `baseline=0pt` で、一行の図式だけは行列の `base` に載る（[tikz-cd のソース](https://github.com/astoff/tikz-cd/blob/ca0b856c01c1205abc58985e09c656e944b0b4b1/tikzlibrarycd.code.tex#L540-L544)）。
  一行の図式の決まりは引数を読んだ後に当たるので、書いた `baseline` より優先される。

### 今の Golem の図

- 図の IR は、幅と高さと中身だけを持ち、ベースラインを持たない（[IR.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-tikz/src/Golem/Tikz/IR.hs#L81-L86)）。
- `baseline` は、値を見ずに読み捨てる（[Tikz.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-tikz/src/Golem/Tikz.hs#L587)、[Cd.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-tikz/src/Golem/Tikz/Cd.hs#L104)）。
- 図の四方には、0.5pt の余白が付く（[Tikz.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-tikz/src/Golem/Tikz.hs#L746)）。
- `tikzcd` のほかの図では、`em` は 10pt、`ex` は 4.3pt に固定されている（[Expr.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-tikz/src/Golem/Tikz/Expr.hs#L79)）。
- ノードの字は、本文の字の大きさで組む（[Build.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L124)）。
- `tikz` の囲みの中に `\begin{tikzpicture}` を書くと G08818、`\tikz` を書くと G08811 になる。
- `alt` を書かない図は G02028 になり、`alt=""` はエラーにならない（[Block.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-eval/src/Golem/Eval/File/Block.hs#L3108)）。

### 今の行の中の数式

- 数式は、幅、高さ、深さを持つ箱として行に入る（[Types.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1184-L1196)）。
  箱の型は `MathBox` で、golem-layout が持つ。
  golem-layout は golem-tikz に依存しない。
- 箱の計算は役割 `math` のフォントを要し、無ければ箱を作らない。
- 段落の行は、数式の高さと深さの和が行送りを超えると、格子の行を複数取る（[mathLineRoom](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1198-L1232)）。
  見出し、表のセル、注では広げない（[仕様書](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/docs/specifications.md?plain=1#L14178)）。
- 縦組みでは、横に組んだ数式を時計回りに 90 度回し、ベースラインを行の中央から字の大きさの 0.3 倍だけ左に置く（[Draw.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1431-L1450)）。
- PDF の段落の中に構造要素 `Figure` を置く例は、`[hide: …]` の黒塗りにある（[Structure.hs](https://github.com/tett23/golem/blob/603c15789f6ec2420d00d976d937966f111ed89c/modules/golem-typeset/src/Golem/Typeset/Structure.hs#L303-L304)）。

### 角括弧の検査との衝突

リポジトリの `.gm` にある `tikz` の囲み 233 個の中身を、行の中の書き方に直して数えた。
`tikzcd` でない 162 個は `\begin{tikzpicture}` と `\end{tikzpicture}` で囲み、`tikzcd` の 71 個はそのまま使った。

| 条件 | 個数 |
| --- | --- |
| 角括弧を含む | 223 |
| 角括弧が対応せず、[root ADR 0784](0784-write-math-with-explicit-commands.md) の C1 に当たるか、途中で閉じる | 0 |
| C2 に当たる | 0 |
| C3 に当たる | 0 |
| 空行を含む | 0 |
| ブロックの始まりと読まれる行を含む | 0 |
| `baseline` を使う | 0 |

TikZ の `[->]` や `node[below]` は角括弧が対応しているので、生の文字列の決まりとぶつからない。

## 実装すること

### 書き方

行の中の図は `[math alt="代替文字列": 図]` と書く。
図は、次の三つの形のどれか一つである。

```text
[math alt="右向きの矢印": \tikz[baseline=-0.5ex]{\draw[->] (0,0) -- (0.5,0);}]
[math alt="点": \tikz \fill (0,0) circle (1.5pt);]
[math alt="四角": \begin{tikzpicture}[scale=0.3]\draw (0,0) rectangle (1,1);\end{tikzpicture}]
[math alt="A から B への射 f": \begin{tikzcd} A \arrow[r, "f"] & B \end{tikzcd}]
```

| 形 | 図の中身 | 図の引数 |
| --- | --- | --- |
| `\tikz[引数]{中身}` | 波括弧の中 | 角括弧の中 |
| `\tikz[引数] 文;` | 最初の `;` までの一文 | 角括弧の中 |
| `\begin{tikzpicture}[引数]中身\end{tikzpicture}` | 環境の中 | 角括弧の中 |
| `\begin{tikzcd}[引数]中身\end{tikzcd}` | 環境の全体 | 中身の一部として読む |

- 引数の角括弧は省ける。
  命令と引数と中身のあいだには、空白と改行を書ける。
- 一文の形の `;` は、丸括弧、角括弧、波括弧の外にある最初のものとする。
  `\;` は数えない。
- 引数には、`tikz` の囲みの `options` と同じキーを書ける。
- 中身に書ける TikZ の範囲と、ノードの中の `$…$` を数式とする決まりは、[root ADR 0642](0642-tikz-drawings.md) のままとする。
- 原文の読み方、改行、書ける場所、角括弧の検査は、数式と同じである。
  したがって、図の中に空行は書けない。
- 図はキャプション、番号、`@label` を持たない。

`\tikz` は、後ろに英字の続かないものだけを図の始まりとする。

### `alt`

`[math` の後に書ける引数は `alt="…"` の一つだけとする。
値は、ほかのコマンドの文字列の引数と同じ文字列リテラルである。

| 書き方 | 扱い |
| --- | --- |
| 図に `alt` がある | 図を置く。`alt=""` も、囲みと同じくエラーにしない |
| 図に `alt` が無い | G02028 |
| 式に `alt` がある | G02038。`alt は TikZ の図にだけ書けます` |
| `alt` のほかの引数、二つの `alt`、引用符の無い値、コロンの無い形 | G02038。`数式は [math: 式]、図は [math alt="…": 図] と書きます` |
| 原文が空 | `alt` があっても無くても G02801 だけ |

角括弧の検査の C2 は、`alt="…"` を挟んだ `[math alt="…":` にも当てる。

### 図と式を混ぜたとき

一つの `[math …]` の原文は、図一つだけか、式だけとする。
原文に図の始まりがあり、原文の全体が上の表の形一つに一致しなければ、G02823 とする。
`x + \tikz …` のように式と混ぜた形と、図を二つ並べた形が、これに当たる。

G02823 のメッセージは `TikZ の図は式やほかの図と混ぜて書けません。[math alt="…": 図] に図を一つだけ書きます` に変える。

ただし、原文が図の始まりで始まり、`;`、`}`、`\end{…}` のどれかが足りずに図が終わらないときは、TikZ の構文エラーの G08810 とする。

一つの `[math …]` に出すエラーは、次の順に調べ、最初に当たった段のものだけとする。

1. G02822
2. G02801
3. G02823 と、図が終わらないときの G08810
4. G02028 と G02038
5. 図の中身のエラー、または式の中身のエラー

[root ADR 0785](0785-declare-math-delimiters-in-plugins.md) の `$…$` の中の図は、G02823 のままとする。
`$…$` には `alt` を書く場所が無いためである。

### 大きさ

図は、本文の字の大きさで組んだ後、周りの字の大きさと本文の字の大きさの比で、全体を拡大か縮小する。
段落の本文では比が 1 なので、TikZ に書いた寸法のとおりになる。
見出しと注では、図は字に合わせて大きくなるか小さくなる。

図の箱は、描いた形の外接矩形とし、囲みの図が持つ 0.5pt の余白を付けない。
外接矩形は今の計算と同じで、線の太さの半分を含む。
`\useasboundingbox` があれば、その矩形を使う。

### ベースライン

図の中の一つの高さを、行のベースラインに載せる。

| 図の引数の `baseline` | 行のベースラインに載る高さ |
| --- | --- |
| 無し、または `default` | 図の箱の下端 |
| 値の無い `baseline` | y 座標が 0 の高さ |
| 寸法 | y 座標がその寸法の高さ |
| `(ノード.アンカー)`、`(ノード)` | 描き終えた図での、その点の高さ |
| `(current bounding box.アンカー)` | 図の箱の、`north`、`center`、`south` などの高さ |
| `(x,y)` などの数の座標 | その点の高さ。`(x,y)` の x と y の単位は 1cm |

- 図の引数の `scale`、`rotate`、`xshift`、`yshift`、`x`、`y` は、寸法と数の座標には当てない。
  TikZ と同じである。
- `tikzcd` に `baseline` が無ければ、一行の図式はその行のセルの文字のベースライン、二行以上の図式は y 座標が 0 の高さを載せる。
- `tikzcd` に `baseline` を書けば、一行の図式でも書いた値を使う。
  tikz-cd は一行の図式では書いた値を使わないが、書いた値が無視されると分かりにくいためである。
- 読めない値は G08812、無いノードは G08817 とする。
- 図の引数のほかの場所に書いた `baseline` は、今と同じく読み捨てる。
- `tikz` の囲みの図では、`baseline` を今と同じく値を見ずに読み捨てる。

ベースラインが箱の外にあってもよい。
そのとき、高さか深さは負になる。

### 行に置くときの決まり

図は、インラインの数式と同じ一つの箱として行に入れる。

| 項目 | 決まり |
| --- | --- |
| 行分割 | 図の中では分けない。前後で分けられるかは、数式の箱と同じ |
| 前後の空き | 字のクラス `western` として、段落スタイルの `aki-set` で決める |
| 高さと深さの和が行送りを超える図 | 段落の行を、数式と同じ規則で格子の行の単位に広げ、図と行の文字を取った範囲の中央に置く |
| 見出し、表のセル、注 | 数式と同じく行を広げない |
| 行長より広い図 | 縮めずに置き、数式と同じ G08802 の警告を出す。メッセージは `図が版面の幅または段落の行幅を超えています` |
| 縦組み | 数式と同じく、横に組んだ図を時計回りに 90 度回し、同じ位置にベースラインを置く |

図のために行間が広がっても、warning も notice も出さない。
数式で出る G08803 は、図では出さない。
広がったことは、プレビューを見ればすぐに分かるためである。

本文だけの行は、図のある行の前後でも基本版面の格子に載る。

### 出力

| 出力 | 形 |
| --- | --- |
| PDF | 段落の構造要素の中に `Figure` を置き、`Alt` に代替文字列、`BBox` に図の箱を書く。ノードの字はフォントの文字で書き、`Formula` と `ActualText` は置かない |
| HTML と EPUB | 段落の中に `img` を置く。`src` は囲みの図と同じ `images/golem-tikz/` の下の SVG、`alt` は代替文字列 |
| プレーンテキスト | 代替文字列 |
| Markdown | `![代替文字列](SVG のパス)`。囲みの図の画像と同じ書き方 |
| しおり、柱、HTML の目次、EPUB の nav 文書、`title` 要素など、字だけを書く場所 | 代替文字列 |

PDF の目次のように、見出しのインラインを組む場所では、図を組む。

HTML と EPUB の `img` の大きさと位置は、`style` 属性に `em` で書く。
`em` の値は、本文の字の大きさに対する比である。

- 横組みでは、`height` に高さと深さの和、`vertical-align` に深さの符号を変えた値を書く。
- 縦組みでは、時計回りに 90 度回した SVG を使い、`width` に高さと深さの和を書く。
  ベースラインの位置は PDF と同じにする。
  そのための `vertical-align` の値は、A3 でブラウザーの表示を測って決め、仕様書に書く。

役割 `math` のフォントが要るのは、ノードやラベルに数式を持つ図だけとする。
数式の無い図は、`[fonts.math]` の無い本でも組める。

### 変換

`golem import latex` は変えない。
今は、段落の中の `tikzpicture` を囲みの図として書き出し、`\tikz` を G10100 の警告とともに原文のまま残す。

### ツールと文書

- `golem fmt` は、図の原文を変えない。
- 原稿の言語の補完、強調、ホバーで `[math …]` を扱う場所は、`alt` を受けるようにする。
- docs/specifications.md、docs/markup.md、マニュアルに、行の中の図の節を足す。
- `docs/diagnostics/` の G02028、G02038、G02823、G08802、G08803、G08810 の説明を、この ADR に合わせて直す。
  新しいコードは足さない。

### ステータスの記録

採択するときに、次の ADR のステータスの行に、この ADR を足す。

| ADR | 部分 | 種類 |
| --- | --- | --- |
| [root ADR 0784](0784-write-math-with-explicit-commands.md) | 「空の式とインラインの TikZ」の図の扱いと G02823 の条件とメッセージ、「実装しないこと」の行の中の図、境界の表の `[math: \tikz \draw (0,0);]` の行 | replace |
| [root ADR 0784](0784-write-math-with-explicit-commands.md) | 「コロンの無い形」の引数とメッセージ、角括弧の検査の C2、文法の `MathName` | replace |
| [root ADR 0785](0785-declare-math-delimiters-in-plugins.md) | 「`$` の読み方」のインラインの TikZ | supplement |
| [root ADR 0642](0642-tikz-drawings.md) | 記法、PDF、HTML と EPUB | supplement |
| [root ADR 0701](0701-carry-tikz-source-in-the-figure-ir.md) | TikZ の原文を持つ場所 | supplement |
| [root ADR 0640](0640-math-layout.md) | インラインの数式と縦組みの決まりを当てる範囲 | supplement |
| [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) | 各出力の形 | supplement |

0784 の境界の表の `[math: \tikz \draw (0,0);]` は、`G02823 だけ` から `G02028 だけ` に変わる。
0784 の不変条件 I1 は、図の始まりを含む原文を除いているので変わらない。
0785 の不変条件も変わらない。

採択して実装を待つ ADR のステータスは、`superseded-pending` になる。

この ADR は、0784 を実装した後に実装する。
0784 は、この ADR が無くても成り立つ。

## 実装しないこと

- 式の中に図を混ぜること。
- 図の後で文を回り込ませること。
- 行が広がったことを知らせる diagnostic。
- 見出し、表のセル、注で、高い図のために行を広げること。
- 和が行送り以下の図のために行を広げること。
- 縦組みで図を正立させる指定。
- `trim left` と `trim right`。
- 囲みの図の `baseline`、余白、`em` と `ex` の値を変えること。
- LaTeX の `\tikz` を `[math …]` に変換すること。
- TikZ の `\tikz` の後の、アニメーションの指定。

## 型とデータ構造

文法では、0784 の `MathName` を次の形にする。

```text
MathName <- 'math' ([ \t]+ 'alt' '=' StringLit)? &(Sp ':')
```

これに当たらない `[math …]` は、今の `InlineCommand` の選択肢に落ち、G02038 になる。

図の原文は、意味論 IR に新しいインラインの節として持つ。
`MathInline` は数式の構文木を必ず持つので、図には使えない。

```haskell
data Inline
  = ...
  | TikzInline !SrcSpan !Text ![LocatedText] !(Maybe LocatedText) -- 位置、代替文字列、中身、引数
```

CDDL では、[root ADR 0701](0701-carry-tikz-source-in-the-figure-ir.md) の図版の取得元の形をそのまま使う。
52 は [root ADR 0783](0783-keep-a-paragraph-through-display-math.md) が使うので、インラインのタグは 53 とする。

```cddl
tikz-source = [0, body: [* located-text], options: located-text / null]
figure-source = tstr / tikz-source
tikz-inline = [53, span, alt: tstr, tikz-source]
```

`tikz-inline` は、`math-inline` と同じく `inline-no-ruby` の選択肢にする。
`figure-source` の CBOR のバイト列は変わらない。

中身と引数は、囲みの図と同じ形にそろえてから入れる。
`\tikz` の命令、波括弧、`\begin{tikzpicture}` と `\end{tikzpicture}` は入れない。
一文の形では、`;` まで入れる。

Emet とプラグインの SDK のインラインに、同じ節を足す。
Emet の `plainOf` は、この節では代替文字列を返す。
ABI の版は [root ADR 0052](0052-plugin-abi-version-bump-rule.md) の規則による。
直近の公開タグの版が 8 の間は、9 のままとする。
リポジトリの `extensions/*.wasm` は、同じ変更で作り直す。

golem-tikz の図の IR には、箱の下端からベースラインまでの高さを足す。
箱の下端よりベースラインが上なら正とする。

golem-layout の `MathBox` には、図の箱を一つ足す。

```haskell
data MathBox
  = ...
  | MathBoxPicture !Text !Rational !Rational !Rational -- 図のキー、幅、高さ、深さ（本文の字の大きさに対する比）
```

golem-layout は golem-tikz を知らないままとし、描画のときに golem-typeset がキーから図を引く。
キーは図の中身から作り、原稿での順番を使わない。
行分割のキャッシュに、別の図の箱が当たらないようにするためである。
行分割のキャッシュの形式の名前は、`GOLEM_GALLEY_FLOW_V2` の次の版に上げる。

## アルゴリズム

1. パーサーは、0784 の規則で原文を切り出し、角括弧を検査する。
2. パーサーは、原文を図か式に分け、図なら中身と引数に分ける。
3. 評価は、`alt` を確かめて `TikzInline` を作る。
4. 組版は、文書の中の `TikzInline` を、囲みの図と同じ処理で図の IR にする。
   見出し、表のセル、キャプション、注の中もたどる。
5. 組版は、図の箱の幅、高さ、深さを計算し、`MathBoxPicture` として行に入れる。
   高さは箱の上端からベースラインまで、深さはベースラインから箱の下端までである。
6. 行の高さは、`mathLineRoom` に図の高さと深さを渡して決める。
   このとき、役割 `math` のフォントの有無を見ない。
7. 描画は、図を箱の位置に、周りの字の大きさに合わせた倍率で描く。

## 不変条件

- I1: 囲みに書ける `tikzpicture` の中身 `s` について、`[math alt="a": \begin{tikzpicture}[o]s\end{tikzpicture}]` と、`options` が `o` の囲みは、同じ図の IR になる。
  余白の分の大きさと位置のずれと、ベースラインは比べない。
  `s` は、空行とブロックの始まりと読まれる行を持たず、角括弧の検査に当たらないものに限る。
- I2: 同じ中身と引数を、`\tikz[o]{s}` と `\begin{tikzpicture}[o]s\end{tikzpicture}` で書くと、`body` と `options` の文字列が等しい。
- I3: `[math …]` の一つは、図一つ、数式一つ、エラーのどれか一つになる。
- I4: `alt` の無い図と、`alt` のある式は、必ずエラーになる。
- I5: 段落の図の、`baseline` が指す点は、その行のベースラインの上にある。
  縦組みでは、数式のベースラインと同じ線の上にある。
- I6: 段落のどの図と数式も、高さと深さの和が行送り以下なら、段落の行は格子の行を一つずつ取る。
- I7: 広げた段落の行では、図は、その行が取った格子の行の範囲から出ない。
- I8: 行の中の図は、G08803 を出さない。
- I9: PDF の行の中の図は、`Alt` が代替文字列に等しい `Figure` を一つ持ち、その親は段落、見出し、セルなど、まわりの文の構造要素である。
- I10: HTML と EPUB の行の中の図は、`alt` が代替文字列に等しい `img` 一つである。
- I11: 行の中の図の無い本は、意味論 IR の CBOR と、すべての出力が、この ADR の前と等しい。
- I12: `TikzInline` を意味論 IR の各境界で往復しても、代替文字列、中身、引数、位置が等しい。
- I13: ノードに数式の無い図は、`[fonts.math]` の無い本でエラー無しで組める。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[math alt="線": \tikz \draw (0,0) -- (1,0);]` | 図一つ | I3, I9, I10 |
| 同じ中身の `\tikz{…}` と `tikzpicture` | `body` が等しい | I2 |
| `\draw[->] (0,0) -- (1,0) node[below] {$[0,1]$};` | 囲みと同じ図 | I1 |
| `[math alt="空": \tikz{}]` | 大きさ 0 の図、エラー無し | I3 |
| `[math: \tikz \draw (0,0);]` | G02028 だけ | I4 |
| `[math alt="": \tikz \draw (0,0) -- (1,0);]` | 図一つ、`Alt` は空 | I4, I9 |
| `[math alt="x": x^2]` | G02038 だけ | I4 |
| `[math alt="a": x + \tikz \draw (0,0);]` | G02823 だけ | I3 |
| `[math alt="a": \tikz \draw (0,0); \tikz \draw (1,0);]` | G02823 だけ | I3 |
| `[math alt="a": \tikz \draw (0,0)]` | G08810 だけ | I3 |
| `[math alt="a":]` | G02801 だけ | I3 |
| `[math alt="a" x="b": \tikz{}]` | G02038 だけ | I3 |
| `[math: \tikzset{a}]` | 図の始まりではない。数式の知らない命令のエラー | I3 |
| `baseline` 無しの円 | 線の下端がベースライン | I5 |
| `baseline=0pt` の、原点が中心の円 | 円の中心がベースライン | I5 |
| `scale=2, baseline=1pt` | y 座標が 1pt の高さがベースライン | I5 |
| `baseline=(X.base)` | ノード X の字と本文の字のベースラインがそろう | I5 |
| `baseline=(Y.base)` で Y が無い | G08817 だけ | I3 |
| 一行の `tikzcd` | セルの字と本文の字のベースラインがそろう | I5 |
| 高さと深さの和が行送りに等しい図 | 行を広げない | I6 |
| 高さと深さの和が行送りを 1sp 超える図 | 格子の行を二つ以上取る。diagnostic は無い | I7, I8 |
| 見出しの中の、行送りより高い図 | 行を広げない。diagnostic は無い | I8 |
| 行長より広い図 | G08802 の警告 | I8 |
| 縦組みの矢印 `->` | 下を向く | I5 |
| `[fonts.math]` の無い本の、ノードの無い図 | エラー無し | I13 |
| 図を持つ見出し | しおりは代替文字列 | I9 |

## 受けいれ条件

- A1: 不変条件 I1 から I13 のテストと、境界の表の入力のテストが通る。
- A2: 横組みと縦組みの PDF で、`baseline` の無い図、`baseline=(X.base)` の図、行送りより高い図、一行の `tikzcd` を、画像にして目で確かめる。
- A3: 横組みと縦組みの HTML を Chrome、Firefox、Safari で開き、A2 と同じ図のベースラインの位置を測る。
  PDF の位置との差が、字の大きさの 5% 以下である。
- A4: 行の中の図を持つ PDF が veraPDF の PDF/UA-1 の検査に、EPUB が EPUBCheck に通る。
- A5: ステータスの記録の表のとおりに、六つの ADR のステータスの行がこの ADR を指し、`adr-guard check-status` が通る。
- A6: 仕様書、docs/markup.md、マニュアル、`docs/diagnostics/` を、この ADR と同じ変更で直す。

## テスト設計

| テスト | 対象 | 方法 |
| --- | --- | --- |
| `root ADR 0786 I1, I2: compile an inline picture as its fence` | I1、I2 | 見本の囲みの中身を行の中の形に直し、図の IR を比べる |
| `root ADR 0786 I3, I4: read one picture or one formula` | I3、I4 | 境界の表の入力で、AST と diagnostic の並びを比べる |
| `root ADR 0786 I5: put the baseline of a picture on the line` | I5 | `baseline` の値ごとに、描画の命令の座標と行のベースラインを比べる。横組みと縦組みで行う |
| `root ADR 0786 I6, I7, I8: give a tall picture grid lines` | I6、I7、I8 | 行送りちょうどと 1sp 上の高さで、行の位置と diagnostic を比べる |
| `root ADR 0786 I9: tag an inline picture as a Figure` | I9 | PDF の構造木としおりを読む |
| `root ADR 0786 I10: write an inline picture as an image` | I10 | HTML、EPUB、Markdown、プレーンテキストの字を比べる |
| `root ADR 0786 I11: keep books without inline pictures` | I11 | 今の golden のテストを変えずに通す |
| `root ADR 0786 I12: preserve inline pictures across IR boundaries` | I12 | CDDL、Emet、Rust の SDK で往復する |
| `root ADR 0786 I13: set a picture without a math font` | I13 | `[fonts.math]` の無いプロジェクトで組む |

## トレードオフ

囲みの図と同じ記法と処理を使うので、書き手が新しく覚えるのは `alt` の位置と `baseline` だけになる。

一方で、高い図は行間を広げる。
基本版面の格子の単位で広がるので、行送りを少しだけ超えた図でも、一行分の空きができる。

行を広げるかどうかは、数式と同じく、高さと深さの和だけで決める。
そのため、和が行送り以下でも、ベースラインより上に長い図は、上の行に近づくか、わずかに重なることがある。
下端をベースラインに置く既定では、数式より起きやすい。
書き手は、`baseline` で図を下げるか、図を小さくして避ける。

図の全体を字の大きさに合わせるので、見出しの中では、`1cm` と書いた線が 1cm にならない。
代わりに、PDF と HTML で図の形が同じになり、字と図の釣り合いも保てる。

意味論 IR のインラインに節が一つ増える。
インラインをたどるプラグインは、新しい節を通すようにする必要がある。

### 採らない案

| 案 | 採らない理由 |
| --- | --- |
| 行間が広がったら警告を出す | 広がったことは、プレビューを見ればすぐに分かる。意図して置いた図のたびに警告が出ると、ほかの警告が埋もれる |
| 高い図を行送りに収まるまで縮める | 書いた寸法が守られず、図ごとに線の太さと字の大きさが変わる |
| `[tikz alt="…": …]` を別のコマンドにする | 名前が中身を表すので分かりやすい。しかし、`[math …]` の中で TeX と TikZ の両方を使えるようにするという決定に合わない |
| `alt` を省けるようにし、原文を代替文字列にする | TikZ の原文を読み上げても、図の意味は伝わらない |
| 式に書いた `alt` を、数式の代替文字列に使う | 読み上げを直せる利点はある。しかし、数式の代替文字列は [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) が決めており、行の中の図には要らない |
| 式の中に図を混ぜられるようにする | 数式の構文木が図の節を持つことになり、MathML に書けない |
| ベースラインの既定を図の中央にする | 記号のような図では釣り合いがよい。しかし、TikZ から写した図の位置が変わる |
| HTML に `svg` 要素を直接書く | 図の中の `id` が、同じ文書のほかの図とぶつかる。`img` なら囲みの図と同じファイルの仕組みを使える |
| 図を周りの字の大きさで組み、寸法は変えない | LaTeX に近い。しかし、HTML では周りの字の大きさが決まらないので、PDF と形が変わる |
| `MathInline` の構文木に図の節を足す | 数式を扱うすべての処理が、図を場合分けすることになる |

## 参考文献

- [PGF/TikZ のマニュアル、図の scope の節](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-scopes.tex)。`baseline` と `\tikz` の決まりである。
- [tikz-cd のマニュアル](https://github.com/astoff/tikz-cd/blob/ca0b856c01c1205abc58985e09c656e944b0b4b1/tikz-cd-doc.tex#L584-L599)。`tikzcd` のベースラインの既定である。
- [root ADR 0642](0642-tikz-drawings.md) と [root ADR 0701](0701-carry-tikz-source-in-the-figure-ir.md)。図の記法と、原文を持つ IR である。
- [root ADR 0640](0640-math-layout.md) と [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md)。インラインの数式の組み方と、各出力の形である。
- [root ADR 0784](0784-write-math-with-explicit-commands.md) と [root ADR 0785](0785-declare-math-delimiters-in-plugins.md)。`[math: …]` と `$…$` の読み方である。
