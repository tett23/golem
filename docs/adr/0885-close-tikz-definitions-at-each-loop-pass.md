# ADR 0885: TikZ の `\foreach` の中の定義を、一回ごとに閉じる

Status: accepted-pending

## 文脈

TikZ の図の中では、`\tikzset` でスタイルを、`\foreach` で変数を定義できる。
`scope` 環境で書いたスタイルは環境の終わりで元に戻るが、`\foreach` の中で書いたスタイルは、ループの後の線にも適用される。
内側と外側で同じ変数の名前を使うと、内側の値が外側の値に書き換わる。
どちらもエラーが出ず、本来の TikZ と違う図になる。

メンテナーは、TikZ の定義を、書いた `.gm` のスコープか、式やブロックに閉じると決めた。
この ADR は、図、`scope`、`\foreach` の一回という三つの範囲を決める。
図の中の数式の定義は、[root ADR 0884](0884-keep-math-definitions-in-their-formula.md) が決める。

## 調査した事項

ソースは `865b4b8a4` で読んだ。
今の動きは、2026-12-31 に、golem-tikz の `compileTikz` に図の原文を渡し、返った線の太さと座標で確かめた。
本来の動きは、TikZ を動かした結果ではなく、pgf のコミット `f7bdae8df` のマニュアルとソースで確かめた。

### 今の範囲

| 定義 | 今の範囲 | 本来の TikZ |
| --- | --- | --- |
| `scope` の中の `\tikzset` | `scope` の終わりまで | 同じ |
| `scope` や `\draw` の引数のスタイル | その `scope` か、その文 | 同じ |
| `\foreach` の中の `\tikzset` と `\tikzstyle` | **ループの後まで続く** | その一回だけ |
| `\foreach` の変数 | その一回。ただし、**内側の同じ名前を書き換える** | 内側の値が優先する |
| `\foreach` の中の `\clip` | **その一回だけ** | 囲む `scope` の終わりまで |
| ノードと座標の名前 | `scope` と `\foreach` の外でも、図の終わりまで | 外でも使える |
| 別の図 | どの定義も届かない | 文書の側で書いた定義は届く |

三つの太字が、本来の動きと違う。
たとえば次の図では、最後の線も 3pt になった。

```tex
\foreach \x in {1,2} { \tikzset{edge/.style={line width=3pt}} \draw[edge] (\x,0) -- (\x,1); }
\draw[edge] (3,0) -- (3,1);
```

`\foreach \x in {1,2} { \foreach \x in {5,6} { \draw (\x,0) -- (\x,1); } }` は、x が 5、6、5、6 の線ではなく、1、1、2、2 の線になった。
外側の変数を本体の文字列の中で置き換えるときに、内側の宣言まで `\foreach 1 in {5,6}` に変えてしまうためである（[Tikz.hs](https://github.com/tett23/golem/blob/865b4b8a4878491455ed682d65ec8bc8a1fe4a46/modules/golem-tikz/src/Golem/Tikz.hs#L959-L971)）。

### 本来の動きの出典

- `\foreach` は、本体を一回ごとに TeX のグループに入れる（[マニュアル](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-pgffor.tex#L57-L63)、[pgffor.code.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/tex/generic/pgf/utilities/pgffor.code.tex#L209-L237)）。
- スタイルの定義は局所的な代入なので、グループの終わりで元に戻る（[pgfkeys.code.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/tex/generic/pgf/utilities/pgfkeys.code.tex#L101-L103)）。
- ノードの名前は `\xdef` と `\gdef` で全体に定義する（[pgfmoduleshapes.code.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/tex/generic/pgf/modules/pgfmoduleshapes.code.tex#L69-L72)）。
- 切り抜きは `scope` の終わりまで続き、重ねると共通部分になる。広げるには `scope` を終えるしかない（[マニュアル](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-tikz-actions.tex#L1202-L1206)）。

### 使っている原稿

`865b4b8a4` の `.gm` 563 個に、`tikz` の囲みは 363 個、`\foreach` は 119 個ある。
`\foreach` の本体に `\tikzset`、`\tikzstyle`、`\clip` を書いたものは、どれも 0 個だった。
内側と外側で同じ変数の名前を使うものも、0 個だった。

### ほかの定義

色は `style.toml` のスウォッチだけで、図の中では定義できない。
図の中の `\newcommand`、`\def`、`\pgfmathsetmacro` は G08811 のエラーになった。
[root ADR 0642](0642-tikz-drawings.md) は `\pgfmathsetmacro` を受け付けると決めているが、実装されていない。
カウンターは `\foreach` の `count` だけで、変数と同じ範囲を持つ。
`axis` 環境の中のスタイルは、環境の終わりで元に戻った。

## 比べた案

図の外側の境には、図ごとに閉じる案と、`.gm` で共有する案がある。

| 案 | 得ること | 失うこと | 薦める確信度 |
| --- | --- | --- | --- |
| A. 図ごとに閉じる（今と同じ） | 図を動かしても、別に評価しても変わらない | 章だけのスタイルも `[tikz.styles]` に書く | 90% |
| B. `.gm` で共有する | 章の最初の図のスタイルを使い回せる | 前の図を消すと、後の図が変わる | 10% |

A を選ぶ。

`\foreach` の中の `\clip` には、本来の TikZ に合わせる案と、エラーにする案がある。
エラーを選ぶ（確信度 75%）。
合わせると、二回めからは共通部分だけが残り、離れた形で切り抜くループでは何も描かれない。
書き手が望むのは一回ごとの切り抜きである可能性が高く、`scope` で囲めば、どちらの処理系でもその図になる。

## 実装すること

### 範囲

| 定義 | 範囲 |
| --- | --- |
| `\tikzset`、`\tikzstyle` | 書いた所から、囲む `\foreach` の一回、`scope`、`axis`、図のうち、最も内側のものの終わりまで |
| `scope` などの環境の引数のスタイル | その環境 |
| 文の引数のスタイル | その文 |
| `\foreach` の変数、`count`、`evaluate`、`remember` の名前 | その一回。内側が同じ名前を宣言すれば、内側の本体では内側の値 |
| `remember` の値 | 同じループの次の一回 |
| ノードと座標の名前 | 図の終わりまで。`scope` と `\foreach` の外でも使える |
| `[tikz.styles]` | 本のすべての図 |

図の中に書いた定義は、どれも図の外へは出ない。
図の範囲は、`@math` の `tikz` の囲み一つか、行の中の `\tikz` 一つである。

### アルゴリズム（変数の置き換え）

外側の変数を置き換えるとき、内側の `\foreach` では次のようにする。

1. 内側が宣言する名前を集める。変数、`count` の名前、`evaluate` と `remember` の `as` の名前である。
2. 外側の変数のうち、内側が宣言する名前と重ならないものは、内側の全体で置き換える。
3. 重なるものは、値の並び、`remember` の初めの値、`evaluate` の `using` の式の中でだけ置き換える。宣言、ほかの引数、本体では置き換えない。
4. 手順 3 の `using` の式では、その式より前に値の決まる内側の名前を除く。値は、変数、`count`、`remember`、`evaluate` を書いた順に決まる。

たとえば外側の `\y` が 3 のとき、内側の `[evaluate=\x as \y using \x+\y]` の式は `\x+3` になる。

内側の `\foreach` がさらに内側に `\foreach` を持つときも、同じ手順を繰り返す。

### エラー

`\foreach` の本体に、`scope` で囲まずに `\clip` か `clip` の引数を書いたら、新しいエラー G08823 とする。
メッセージは `\foreach の中の \clip は、一回ごとに \begin{scope} と \end{scope} で囲みます` である。
番号は、実装するときに空きを確かめて決める。

範囲の終わったスタイルの名前を使うと、今ある知らない引数のエラー G08812 になる。
`append style` で足そうとしたときは、今ある未定義のスタイルのエラー G08813 になる。
どちらにも、同じ図の中で前にその名前を定義した所があれば、最も近い定義の位置を関連情報に付ける。
関連情報の文は `この定義は、書いた \foreach の一回、scope、axis の中だけで適用されます` とする。

### 文書

実装と同じ変更で、次の文書を直す。

- `docs/specifications.md` の TikZ の節に、上の「範囲」の表と、G08823 の例と、範囲の外で使って G08812 になる例を書く。[root ADR 0884](0884-keep-math-definitions-in-their-formula.md) が足す「定義の適用される範囲」の節からリンクする。
- `docs/diagnostics/08.md` に G08823 を足し、G08812 と G08813 の直し方に範囲の説明を足す。
- `manual/` の「数式と図版を書く」に、ループの前で定義する例、ループの中だけで適用される例、適用されない例とそのエラー、本の全体で使う `[tikz.styles]` の例を書く。
- `reference/` の `@math` の TikZ の説明に、範囲と `[tikz.styles]` への案内を書く。

### 前の ADR との関係

採択したときに、[root ADR 0642](0642-tikz-drawings.md) の「`\tikzset` と `\tikzstyle` のスタイルは、図の中で適用される」を補ったと記録する。
同じ ADR が `\clip` と `\foreach` を条件なしで受け付ける部分は、`\foreach` の本体の `\clip` に限って置き換える。

## 実装しないこと

- 図をまたぐノードの参照（`remember picture`）。
- `{ … }` だけの文でスタイルを閉じる書き方。今と同じく G08811 とする。
- 図の中の `\newcommand` と `\def`。
- `\pgfmathsetmacro` の実装。実装するときは、値の範囲を `\tikzset` と同じにする。
- `\tikzset{line width=3pt}` のような、スタイルの定義でない引数の扱い。今は黙って捨てるので、別に直す。

## 不変条件

- I1: 図の結果は、図の原文、囲みの引数、`style.toml` だけで決まる。ほかの図と本文の定義では変わらない。
- I2: `\foreach` の後の文に適用されるスタイルは、`\foreach` の前の文に適用されるスタイルと同じである。
- I3: `\foreach` の各回は、始まるときに同じスタイルを持つ。
- I4: 内側の `\foreach` の変数の名前を、どの外側の変数とも重ならない名前に変えても、図は変わらない。内側の値の並び、`remember` の初めの値、`using` の式が、重なる名前を使わないときに限る。
- I5: `\foreach` と `scope` の中で名付けたノードと座標は、図の終わりまで使える。
- I6: 受け付けた図では、`\foreach` の本体の `\clip` は、その本体の中の `scope` の内側にある。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 値の並びが空の `\foreach` | 後の文のスタイルは前と同じ | I2 |
| 一回のループの中で `edge` を 3pt と定義し、後で `\draw[edge]` | 後の文に G08812 が一つ、関連情報に定義の位置 | I2 |
| 前で 1pt、二回のループの中で描いた後に 3pt と定義し、後で描く | 三本とも 1pt | I2, I3 |
| 前で `edge` を定義し、三回のループの中で `edge/.append style={xshift=1cm}` | どの線も 1cm だけずれる | I3 |
| 外側と内側がどちらも `\x` で、内側が `{5,6}` | x は 5、6、5、6 | I4 |
| 外側の `\y` が 3、内側が `[evaluate=\x as \y using \x+\y]` で x は 1、2 | 内側の `\y` は 4、5 | I4 の条件の外 |
| 外側と内側の `count` がどちらも `\i` | 内側の番号になる | I4 |
| ループの中の `\coordinate (p\x)` を後で結ぶ | 結べる | I5 |
| ループの中の `\clip` | G08823 が一つ | I6 |
| ループの中の `scope` の `\clip` | 一回ごとに切り抜く | I6 |
| 同じ図を、ほかの図の前と後に置く | 同じ結果 | I1 |

## 受けいれ条件

- A1: I1 から I6 のテストが通る。
- A2: リポジトリの 363 個の図の結果が、この ADR の前と後で同じである。
- A3: 上の「文書」の一覧の文書が直っていて、例が書いたとおりの結果かエラーになる。

## テスト設計

- I2、I3、I5、I6: golem-tikz で、表の入力の線の太さ、座標、diagnostic を比べる。
- I4: 二重の `\foreach` を作り、内側の名前を変えた図と比べる。
- I1: 二つの図を順に変換した結果と、逆の順に変換した結果を比べる。
- テストの名前は `root ADR 0885 I1: …` の形にする。

## トレードオフ

- 本来の TikZ が受け付ける `\foreach` の中の `\clip` は、エラーになる。`scope` を足す手間と引き換えに、黙って何も描かれない図を避ける。
- 関連情報のために、図の中で定義した名前と位置を、範囲が終わった後も覚えておく。描く結果には使わない。
- ループごとに少しずつスタイルを変える書き方は、元に戻るので使えない。本来の TikZ でも同じである。

## 参考文献

- [pgf-tikz/pgf `f7bdae8df`](https://github.com/pgf-tikz/pgf/tree/f7bdae8df96bf809cc5f402f7c34b82aa174d83e) のマニュアルとソース
