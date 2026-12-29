# ADR 0643: 数式の PDF、HTML、EPUB、テキストへの出し方

Status: superseded [{"part":"段落の中のディスプレイの数式の要素","by":["docs/adr/0783-keep-a-paragraph-through-display-math.md"],"kind":"supplement"},{"part":"各出力の形","by":["docs/adr/0786-place-tikz-pictures-in-lines.md"],"kind":"supplement"},{"part":"PDF の Formula 構造要素の代替テキスト","by":["docs/adr/0828-extract-math-and-figure-labels-from-pdf.md"],"kind":"supplement"}]

## 文脈

[root ADR 0639](0639-math-notation-ir-and-packages.md) は数式の記法と意味論 IR を、[root ADR 0640](0640-math-layout.md) は頁での組み方を提案している。
Golem は、一つの原稿から PDF（入稿用の PDF/X-4 と、画面用の pdf-screen）、HTML、EPUB、プレーンテキスト、Markdown を出す。
この ADR は、数式をそれぞれの出力にどう書くかを決める。
PDF では、数式の字形は数学の記号の字形であり、そのままでは抽出した文字列から数式を読み取れない。
HTML と EPUB では、閲覧ソフトが数式を組むので、組み方ではなく構造を渡す。

## 調査した事項

確かめたのは、local main のコミット `fde8d3a8a09349fc964e661af696e83e27c65414` と、ローカルのブランチ proto-math のコミット `28082acc86fddec24315b277a596e8e7d7d6511e` である。
proto-math は GitHub に無いので、そのコードは `proto-math 28082acc8 <パス>:<行>` の形で示す。

- main の PDF の出力は、入稿用の PDF/X-4 と、PDF 1.7 の pdf-screen の二つである（docs/specifications.md の出力の表、[root ADR 0431](0431-plain-pdf-1-7-target.md)）。
  main は、`manifest.toml` で宣言したとき、PDF に PDF/UA-1 の宣言を書き、veraPDF で検査する（docs/specifications.md の「PDF/A と PDF/UA の宣言」）。
  main は Markdown も出す（`root ADR 0606`、ローカルの `13acde283` の `docs/adr/0606-markdown-output-target.md`）。
- 仮実装は、PDF のインラインの数式とディスプレイの数式の行に、TeX の原文を ActualText として付ける（proto-math 28082acc8 modules/golem-typeset/src/Golem/Typeset/Draw.hs:1111）。
- 仮実装は、PDF の構造に要素 `Formula` を置き、`/Alt` に TeX の原文を入れる。
- 仮実装は、HTML と EPUB の数式を MathML Core で書き、`alttext` に TeX の原文を入れる。
  ディスプレイの数式は `div.equation` に入れ、番号を `span.equation-number` に出す。
- 仮実装の HTML の書き出しは、`[math.macros]` を渡さずに数式を読み直している。
- 仮実装は、プレーンテキストと Markdown に `$原文$` の形で数式を出す。
- 手元の epubcheck 5.4.0 で、最小の EPUB を三つ検査した。
  MathML があってパッケージ文書の項目に `properties="mathml"` が無いと OPF-014 のエラー、両方あると誤りなし、`properties="mathml"` があって MathML が無いと OPF-015 のエラーだった。
  EPUB 3.3 の本文（D.6.2）には、この両方向を MUST とする文は無く、両方向を強制しているのは epubcheck である。
- caniuse の "mathml" の表は、Chrome 109 以降、Firefox、Safari を対応としている。
  この表は MathML Core を区別していない。

## 実装すること

この ADR では、書き手が原稿に書いた数式の文字列を「書き手の原文」と呼ぶ。
意味論 IR の展開した後の `MathExpr` を TeX の記法に書き戻した文字列を「展開した TeX の文字列」と呼ぶ。
展開した TeX の文字列を作る関数は golem-math に置き、どの出力も同じ関数を使う。

### PDF と pdf-screen

- インラインの数式とディスプレイの数式の行ごとに、構造の要素 `Formula` を置く。
- `Formula` の `/Alt` と、字形の ActualText には、展開した TeX の文字列を入れる。
- 数式の番号は、`Formula` の外の文字として書き、抽出した文字列に現れるようにする。
- 見出しの中の数式は、しおりには `$` を除いた書き手の原文を入れる。
- PDF/X-4 と pdf-screen で、同じ構造と代替の文字列を書く。

### HTML と EPUB

- 数式は MathML Core の `math` 要素で書く。
  インラインの数式は `display="inline"` の `math` 要素一つにする。
  ディスプレイの数式は、CSS のグリッドの要素にまとめ、行をグリッドの行とする。
  一つの行は、`&` で区切った部分ごとに `display="block"` の `math` 要素一つにして、グリッドのセルに置く。
  `&` の無い行は、`math` 要素一つである。
  番号は、行の最後のセルに、`math` 要素の外の要素として書く。
- `math` 要素の `alttext` には、展開した TeX の文字列を入れる。
- MathML の書き出しは、意味論 IR の構文木を使い、書き手の原文を読み直さない。
- 見出しの中の数式は、本文の見出しでは MathML で書く。
  EPUB の nav 文書、HTML の目次、`title` 要素には、`$` を除いた書き手の原文を書く。
- EPUB では、数式を含む内容文書のパッケージ文書の項目にだけ `properties="mathml"` を付ける。
- 図の中の数式は、[root ADR 0642](0642-tikz-drawings.md) のとおり SVG のパスにする。

### プレーンテキストと Markdown

- インラインの数式は、`$` と書き手の原文と `$` とする。
  見出しの中の数式も同じとする。
- ディスプレイの数式は、行ごとに書き手の原文を一行で出し、番号があれば行の後に空白を挟んで書く。
- Markdown では、コードのスパンとコードブロックの外の、数式でない字の `$` を `\$` と書く。
  コードのスパンとコードブロックの中の `$` は、そのまま書く。
  GitHub などの表示が、字の `$` を数式の区切りとして読まないようにするためである。

## 実装しないこと

- PDF 2.0 の関連ファイルとして MathML を埋め込むこと。
- HTML と EPUB で、図の外の数式を画像や SVG にして出すこと。
- 閲覧ソフトの MathML の表示の差を埋めるための CSS と JavaScript。

## 型とデータ構造

原文と展開後の式から、出力する内容を選ぶ。

```text
Formula = {source: Text, expanded: MathExpr, display: Bool}
Content = PdfFormula(List<Glyph>) | MathML(Text) | SourceText(Text)
DocumentFlags = {hasMathML: Bool}
```

## 不変条件

- I1: PDF の図の外のどの数式の字形も、ちょうど一つの `Formula` の要素に属する。
- I2: PDF から抽出した数式の ActualText は、展開した TeX の文字列に等しい。
- I3: HTML と EPUB の図の外のインラインの数式は一つの `math` 要素に、ディスプレイの数式の一つの行は `&` で区切った部分の数の `math` 要素になる。
- I4: 数式を含む EPUB の内容文書だけが、パッケージ文書で `properties="mathml"` を持つ。
- I5: プレーンテキストと Markdown の出力の数式は、書き手の原文をそのまま含む。
- I6: Markdown の出力の、コードのスパンとコードブロックの外の、数式でない字の `$` は、どれも `\$` と書かれる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 数式の無い本 | `Formula` も `math` も無い、`properties="mathml"` も無い | I1, I3, I4 |
| `$x$` が一つ | `Formula` 一つ、`math` 一つ | I1, I3 |
| マクロ `\R` を使う `$\R$` | ActualText は `\mathbb{R}`、プレーンテキストは `$\R$` | I2, I5 |
| `&` を一つずつ持つ三行の `align` | `Formula` 三つ、`math` 六つ、番号は外の文字 | I1, I3 |
| 原稿の `\$5` | Markdown では `\$5` | I6 |
| 原稿の `[code: $TAG]` | Markdown では `` `$TAG` `` | I6 |
| 数式が一つの章だけにある EPUB | その章の内容文書だけが `properties="mathml"` | I4 |

## 受けいれ条件

- A1: I1 から I6 のテストが通る。
- A2: 数式を含む EPUB が epubcheck を通る。
- A3: 数式を含む PDF が veraPDF の PDF/UA-1 の検査を通る。
- A4: 数式を含む HTML を Chromium、Firefox、Safari で開き、数式が表示されることをメンテナーが目で確かめる。
- A5: 仕様書とマニュアルに、出力ごとの数式の書き方を書く。

## テスト設計

A1 は全不変条件の結果を照合する。
A4 は同じ HTML を対象の各ブラウザで開いて表示を比べ、A5 は各出力の見本とマニュアルを照合する。

- I1, I2: golem-driver の PDF のテストで、構造の木と抽出した文字列を確かめる。
- I3, I4: golem-driver の HTML と EPUB のテストで確かめる。
- I5, I6: golem-driver のプレーンテキストと Markdown のテストで確かめる。
- A2: 手元の epubcheck 5.4.0 で確かめる。
- A3: 今の veraPDF の検査の手順で確かめる。
- テストの名前は `root ADR 0643 I1: …` の形にする。

## トレードオフ

- PDF の代替の文字列を TeX の原文にすると、読み上げのソフトは TeX の記法を読み上げる。
  自然な読み上げの文字列を作る規則は、規範となる資料が無い。
- HTML と EPUB を MathML にすると、閲覧ソフトの組み方の差が出る。
  画像にすると、拡大、検索、読み上げができない。
- プレーンテキストに展開する前の原文を出すと、`[math.macros]` の命令は読み手に通じない。
  展開した TeX の文字列を出すと、書き手の原稿と比べにくくなる。
  校正と差分に使う出力なので、書き手の原文を選ぶ。

## 参考文献

- W3C, MathML Core.
- W3C, EPUB 3.3, D.6.2.
- ISO 32000-1:2008, 14.8.4 Standard Structure Types, 14.9.4 Replacement Text.
- ISO 14289-1:2014 (PDF/UA-1).
