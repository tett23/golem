# ADR 0805: TikZ の字を、本文の文字スタイルと行分割で組む

Status: superseded [{"part":"「折り返し」の行送り","by":["docs/adr/0820-widen-tikz-lines-around-tall-formulas.md"],"kind":"replace"}]

## 文脈

[root ADR 0804](0804-draw-or-reject-what-tikz-nodes-say.md) は、TikZ のノードの `\textbf` と `text width` をエラーにする。
どちらも、黙って無視しないための止め方であり、描き方は決めていない。

図の中の太字と折り返しは、説明の多い図でよく使う。
ところが、どちらも図の中だけでは決められない。
太字は、Golem の書体の設定に結び付ける必要がある。
折り返しは、禁則と、欧文の語の区切りに従う必要がある。

本文には、両方の仕組みがすでにある。
そこで、この ADR は、図のための仕組みを新しく作らず、本文の文字スタイルと行分割を使うと決める。

この ADR は、0804 の後に実装する。
ノードの字の書き方と、行ごとに `Label` を作る形を、0804 が決めるためである。

## 調査した事項

Golem のソースは、main の `862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b` で読んだ。
TikZ の仕様は、PGF の `f7bdae8df` のマニュアルで確かめた。
TeX は手元に無いので、TikZ の出力とは見比べていない。

### 今の Golem

- `text width` は、読んだうえで何もしない（[Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz.hs#L577)）。
  長い文は一行のまま、枠ごと横に伸びる。
- `font=\bfseries` と `font=\itshape` は、G08810 のエラーになる。
- 図の字は、本文の書体の役割で、文字スタイルを持たずに組む（[Typeset/Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-typeset/src/Golem/Typeset/Tikz.hs#L290)）。
- 図の字には、和文と欧文のあいだのアキが入らない。
  文字列の全体を一度に字形にするためである。
- 組み込みの文字スタイル `bold` は `synthetic-bold = true` で、書き手が `[character-styles.bold]` の `font` で書体を選べる（[docs/adr/0005](0005-character-and-paragraph-styles.md)）。
- 脚注は、本文と同じ `composeInlines` と `breakParagraph` を、自分の行長で呼んで行を割る（[Notes.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-typeset/src/Golem/Typeset/Flow/Notes.hs#L433)）。
- golem-tikz は golem-layout に依存しない。
  字の寸法は、golem-typeset が渡す関数 `teNode` で測る（[Tikz.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz.hs#L82-L91)）。
- 作業中の化学の見本を除くと、リポジトリの `tikz` の囲み 238 個に、`text width` と `\textbf` を使うものは無い。

### TikZ の仕様

- `text width` を書くと、字がその幅に届かなくても、字の箱の幅はその値になる。
  超える字は折り返す（[shapes.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-shapes.tex#L923-L942)）。
- そろえ方の既定は `align=left` である。
- 値を空にすると、折り返しをやめる。
- `text width` のある所でも、`\\` で行を分けられる（[shapes.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-shapes.tex#L911-L919)）。

## 実装すること

### 太字と斜体

次の書き方を、本文の文字スタイルに結び付ける。

| 書いたもの | 文字スタイル | 適用する範囲 |
| --- | --- | --- |
| `\textbf{…}` | `bold` | 波括弧の中 |
| `\bfseries` | `bold` | まとまりの終わりまで |
| `\textit{…}` | `italic` | 波括弧の中 |
| `\itshape` | `italic` | まとまりの終わりまで |

- `font=` にも、`\bfseries` と `\itshape` を書ける。
  大きさの命令と並べて書ける（`font=\bfseries\small`）。
- 見た目は、本文の `[bold: …]` と `[italic: …]` と同じ規則で決める。
  `[character-styles.bold]` に `font`、`size`、`color` があれば、図の字でも使う。
- スタイルの `color` は、ノードの色より優先する。
  `size` は、その場所の字の大きさに掛ける。
- `$…$` の中の数式は変えない。
  太字の数式は、`$\mathbf{…}$` と書く。
- ほかの書体の命令（`\sffamily`、`\ttfamily`、`\rmfamily` など）は、0804 のとおりエラーのままとする。

### 折り返し

`text width=<寸法>` を書いたノードは、字を本文の段落と同じ行分割で折り返す。

- 行を割れる位置、禁則、ハイフネーション、約物の詰めと、和文と欧文のアキは、本文の段落と同じとする。
  段落の字下げと、段落の前後の空きは付けない。
- 字の箱の幅は、行の長さによらず `text width` とする。
- `align` の既定は `left` とする。
  `align=justify` は、最後の行のほかを両端にそろえる。
- 行送りは、0804 と同じく、字の大きさの 1.2 倍とする。
- `\\` では、必ず行を分ける。
- 縦組みの本でも、図の中では横に組む。
- 数式は、本文の行の中の数式と同じ位置でだけ割る。
- `text width={}` は、折り返さないことを表す。
  0 以下の値は G08816 とする。

一行に収まらない語や数式は、はみ出させて組み、本文と同じ G07105 の警告を出す。

`text width` の無いノードは、今のとおりアキを入れずに組む。

### ステータスの記録

採択するときに、次の ADR のステータスの行に、この ADR を足す。

| ADR | part | kind |
| --- | --- | --- |
| [root ADR 0804](0804-draw-or-reject-what-tikz-nodes-say.md) | エラーにするもののうち、`\textbf`、`\textit`、`\bfseries`、`\itshape`、`text width`、`align=justify` | replace |
| [root ADR 0804](0804-draw-or-reject-what-tikz-nodes-say.md) | 型の `LabelRun` | supplement |
| [docs/adr/0210](0210-warn-overfull-lines-in-build.md) | 報告する行（`text width` のある TikZ のノードの行） | supplement |

## 実装しないこと

- `text width` の無いノードの字に、和文と欧文のアキを入れること。
- `text height`、`text depth`、`node font`。
- 図の字の中での、ルビ、圏点、注などの Golem のインラインのコマンド。
- 書体の役割を選ぶ、新しいキー。

## 型とデータ構造

0804 の `LabelRun` に、行頭からの位置と、文字スタイルの名前を足す。

```text
LabelRun = {x: Length, scale: Rational, style: List<Text>, part: Literal(Text) | Formula(MathExpr)}
```

- `x` は、行頭から並びの始まりまでの長さである。
  アキと、両端にそろえるための伸びは、この値に入れる。
- `style` は、外側から順に並べた文字スタイルの名前である。

golem-tikz に渡す環境には、行を割る関数を足す。

```text
teLines : (width: Length, align: Align, content: List<LabelRun>) -> List<Line>
Line = {width: Length, height: Length, depth: Length, runs: List<LabelRun>}
```

golem-typeset がこの関数を実装し、`composeInlines` と `breakParagraph` を呼ぶ。
golem-tikz から golem-layout への依存は足さない。

## 不変条件

- I1: `text width=w` のノードの字の箱の幅は、字の長さによらず `w` である。
- I2: G07105 の出ないノードでは、どの行の幅も `w` 以下である。
- I3: 同じ字、同じ大きさ、同じ幅で、字下げの無い左ぞろえの本文の段落に組んだときと、行の分かれ目が一致する。
- I4: 行の字を順につなぐと、行末で消える空白と、足したハイフンを除いて、原文の字に一致する。
- I5: `\textbf{s}` の字形と合成の太字の線幅は、同じ大きさの本文の `[bold: s]` と一致する。
- I6: `text width` と、太字と斜体の命令を持たない図の描画は、この変更の前と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `text width=2cm` で中身が空 | 幅 2cm の枠。字は無い | I1 |
| 字の長さがちょうど `w` | 一行 | I1, I2 |
| 字の長さが `w` を一字だけ超える | 二行 | I2, I3 |
| 行末に始め括弧、行頭に句点が来る幅 | 禁則のとおりに送る | I3 |
| `w` より長い英単語一つ | 一行ではみ出し、G07105 が一つ | I1, I4 |
| `{A\\B}` に `text width` | 二行。左にそろう | I1 |
| `text width=0pt` | G08816 | I1 |
| `\textbf{太字 bold}` | 本文の `[bold: 太字 bold]` と同じ字形 | I5 |
| `\textbf{$x$}` | `x` は太くならない | I5 |

## 受けいれ条件

- A1: I1 から I6 のテストが通る。
- A2: 和文、欧文、数式の混ざった文を `text width` で折り返した図を PDF と HTML に組み、同じ所で行が分かれることを画像で確かめて記録する。
- A3: 仕様書と [docs/markup.md](../markup.md) の TikZ の節に、太字と折り返しの書き方を書き、0804 のエラーの説明を直す。

## テスト設計

- I1、I2、I4: golem-tikz のテストで、決まった幅の字を返す `teLines` を渡し、箱と行を確かめる。
- I3、I5、I6: golem-driver のテストで、同じ字の本文の段落と図を並べて組み、行の分かれ目と字形を比べる。
- A2 は手で確かめる。

## トレードオフ

- 本文の行分割を使うと、golem-tikz に渡す環境が大きくなる。
  golem-tikz に簡単な行分割を書く案は退けた。
  禁則の表を二つ持つことになり、本文と図で行の分かれ方が食い違うためである。
- `text width` のあるノードにだけアキが入るので、無いノードと字間が異なる。
  すべてのノードにアキを入れれば揃うが、これまでの図の寸法が変わる。
- 0804 のエラーのままにして、この ADR を採らない案もある。
  折り返しは `\\` で代えられるが、太字には代わりの書き方が無い。
- 太字を `[fonts.heading]` の書体に結び付ける案は退けた。
  見出しの書体を変えると、図の太字も変わるためである。

## 参考文献

- Till Tantau, The TikZ and PGF Packages, Manual for version 3.1（pgf `f7bdae8df`）。
  Nodes and Edges の、Text Parameters: Font と Alignment and Width for Multi-Line Text。
