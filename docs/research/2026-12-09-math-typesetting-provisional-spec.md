# 数式の組版の仮仕様

この文書は、Golem の数式の組版の仮の仕様である。
数式を v1.0.0 に入れることは、メンテナーが 2026-12-07 に決めた（[docs/roadmap.md の「数式と図」](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/docs/roadmap.md#数式と図)）。
モジュールの分け方と実装の順序の案は、[数式と TikZ の組版のモジュール分割と実装の進め方](math-and-tikz-plan.md) にある。
この文書は、その案が「段 0 で決めること」とした事柄に、使い手から見た振る舞いの案を与える。

ここに書く振る舞いは、どれも仮である。
着手するときに、項目ごとに ADR で決め直す。
TikZ の図は、この文書の範囲の外とする。

## 読み方

この文書は、確かめた事実と、仮の案を分けて書く。

- **事実**：今の Golem、sofel、HarfBuzz のファイルを読んで確かめたこと。根拠のファイルと行を添える。
- **仮**：この文書が案として置く振る舞い。見出しか文の頭に「仮」と書く。
- **未確認**：外部の仕様（TeXbook、OpenType の MATH の仕様、MathML Core、PDF の規格）について、この文書のために原典を読んでいないこと。ADR を書くときに原典で確かめる。

調べた版は、Golem の local main の `62a2d10d9d4ce35c7bd6fcc63589d9bec683b273` である。
sofel は、Golem が使う `v1.0.0-rc1`（コミット `e07b6b9906723a46490c7dde8c38f5f8a0b9b75d`、`scripts/fetch-sofel.sh:8`）と、手元の `fd98015e8fb2399c91abb00666a9c2ee04f02b70` を読んだ。
HarfBuzz は、手元の `4cbeba18e1b71bc843b9dd2568378e886218af77` の `src/hb-ot-math.h` を読んだ。

## これまでに決まっていること

数式について、メンテナーが決めたことは次のとおりである。

- **v1.0.0 に入れる**：雑誌に投稿する論文には数式が要るからである（2026-12-07 のチャット。ロードマップの v1.0.0 の目標に書いてある、`docs/roadmap.md:24`）。
- **記法は TeX の数式**：新しい記法を覚えようとする使い手はほとんどいない、という理由による（`docs/roadmap.md:87`）。
- **TikZ の部分集合を同時に入れる**（`docs/roadmap.md:88`）。
- **エンジンは Haskell で書く**：リポジトリを独立させるかは、着手するときに決める（`docs/roadmap.md:86`）。
- **MATH 表は sofel で読む**（`docs/roadmap.md:89`）。
- **組版 IR の位置付きのグループを数式でも使う**：IPA の補助記号のために作ったグループは、数式の添字やアクセントにも使える形にしてある（[root ADR 0597](../adr/0597-typeset-complex-ipa-in-pdf.md) の「数式でグループを使うときの境界」）。

ADR に無く、チャットだけで決めたことは、TikZ を数式と同時に入れること（2026-12-01）と、sofel を数式より先に仕上げること（2026-12-01）である。
どちらも、ロードマップと [math-and-tikz-plan.md](math-and-tikz-plan.md) には書いてあるが、ADR は無い。

## 今の Golem にあるものと無いもの

### 使える部品（事実）

数式のために新しく読まなくてよい部品が、すでにある。

- **MATH 表の問い合わせ**：sofel の C ABI は、`sofel_math_has_data`、`sofel_math_constant`、`sofel_math_italics_correction`、`sofel_math_top_accent_attachment`、`sofel_math_is_extended_shape`、`sofel_math_kerning`、`sofel_math_kernings`、`sofel_math_variants`、`sofel_math_min_connector_overlap`、`sofel_math_assembly` の十の関数を持つ（`sofel/crates/sofel-capi/src/layout_query.rs:153-155`、`:163`、`:199`、`:219`、`:246`、`:312`、`:362`、`:409`）。Golem が使う `v1.0.0-rc1` にも、この十の関数がある。sofel の文書は、値が HarfBuzz の `hb_ot_math_*` と同じであると書く（`sofel/docs/api.md:125`）。
- **MATH の定数の一覧**：HarfBuzz の `hb_ot_math_constant_t` は、`scriptPercentScaleDown` から `radicalDegreeBottomRaisePercent` までの定数を並べる（`harfbuzz/src/hb-ot-math.h:70-125`）。分数、添字、上下の極限、根号、上線と下線、積み重ねのそれぞれに、間の最小値と位置の定数がある。
- **字形の角のカーン**：右上、左上、右下、左下の四つの角ごとにカーンを引ける（`hb-ot-math.h:194-208`）。
- **字形の組み立て**：伸びる記号の部品は、伸ばす部品の印（`HB_OT_MATH_GLYPH_PART_FLAG_EXTENDER`）を持つ（`hb-ot-math.h:241-249`）。
- **位置付きのグループ**：golem-typeset の `PositionedGroup` は、基底の配置、補助要素の配置、寸法、抽出のための原文を持つ（`modules/golem-typeset/src/Golem/Typeset/Positioned.hs:38-44`）。子は、字形の並びか、入れ子のグループである（`Positioned.hs:49-52`）。外側のグループの原文は、PDF の `ActualText` になる（`Positioned.hs:58-76`）。
- **字形を CID で描く経路**：`[cid]` の字は、前後のシェイピングを分けて描く（`docs/specifications.md` の「原稿中の字形とフォント機能」）。

### 足りない部品（事実）

一方で、数式のために足さなければならない部品もある。

- **Golem は MATH 表を引いていない**：`modules` の下に `sofel_math` の文字列は無い。
- **生の文字列を受け取るインラインの記法が無い**：インラインの命令の散文スロットは、中の `[`、`]`、`|` をインラインの記法として読み、`\` をエスケープとして読む（`docs/markup.md:133-150`、`:1448-1457`）。TeX の数式は `\`、`[`、`]`、`|` を多く使うので、散文スロットには書けない。
- **数式の IR が無い**：`InlineF` の構成子に数式は無い（`modules/golem-doc/src/Golem/Doc/IR.hs:552-586`）。
- **行分割の箱は幅だけを持つ**：`Box` は幅と中身だけを持ち、高さと深さを持たない（`modules/golem-layout/src/Golem/Layout/KnuthPlass.hs:202-203`）。
- **位置付きのグループに罫線が無い**：`PositionedChild` は字形の並びと入れ子のグループだけで、分数の線や根号の上の線を描く子が無い（`Positioned.hs:49-52`）。
- **`$` は予約していない**：[root ADR 0174](../adr/0174-compatibility-promises-for-1-0.md) は、`$` を数式のために予約するかを決めず、予約しないまま 1.0.0 を出すと、`$` に意味を与えるのは major の版になるとした（`docs/adr/0174-compatibility-promises-for-1-0.md:175`）。
- **MathML の出力が無い**：`modules` の下に MathML を出す箇所は無い（[math-and-tikz-plan.md](math-and-tikz-plan.md) の「足りないもの」）。

## v1 で受け付ける範囲（仮）

v1 では、論文と技術書の本文に出る数式を、LaTeX の原稿から写して組めることを目標にする。
範囲の外の命令は、黙って落とさず、命令ごとにエラーにする。
LaTeX の原稿を貼った使い手が、どの命令が足りないかを一度のビルドで知れるようにするためである。

受け付ける命令は、次のとおりとする（仮）。

| 種類 | 命令 |
| --- | --- |
| 字と記号 | ギリシャ文字（`\alpha` など）、関係、二項演算、矢印、区切り、`\infty`、`\partial`、`\nabla`、`\ell`、`\hbar` などの記号。Unicode の字を直に書いてもよい（`α`、`→`） |
| 添字 | `^`、`_`、`'`（プライム） |
| 分数 | `\frac`、`\dfrac`、`\tfrac`、`\binom`、`\dbinom`、`\tbinom` |
| 根号 | `\sqrt`、`\sqrt[n]` |
| 大型演算子 | `\sum`、`\prod`、`\coprod`、`\int`、`\iint`、`\iiint`、`\oint`、`\bigcup`、`\bigcap`、`\bigoplus`、`\bigotimes`、`\lim`、`\limits`、`\nolimits` |
| 関数名 | `\sin`、`\log`、`\max`、`\det` などと、`\operatorname`、`\operatorname*` |
| 伸びる区切り | `\left`、`\right`、`\middle`、`\big`、`\Big`、`\bigg`、`\Bigg` とその `l`、`r`、`m` の形 |
| アクセント | `\hat`、`\check`、`\tilde`、`\acute`、`\grave`、`\dot`、`\ddot`、`\breve`、`\bar`、`\vec`、`\widehat`、`\widetilde`、`\overline`、`\underline`、`\overbrace`、`\underbrace`、`\overrightarrow`、`\overleftarrow` |
| 積み重ね | `\overset`、`\underset`、`\stackrel`、`\substack` |
| 書体 | `\mathrm`、`\mathit`、`\mathbf`、`\mathsf`、`\mathtt`、`\mathbb`、`\mathcal`、`\mathscr`、`\mathfrak`、`\boldsymbol` と、unicode-math の `\symbf`、`\symbb`、`\symcal` など |
| 地の文 | `\text`、`\mbox` |
| 空き | `\,`、`\:`、`\;`、`\!`、`\quad`、`\qquad`、`\ `、`\hspace`、`\phantom`、`\hphantom`、`\vphantom` |
| 様式 | `\displaystyle`、`\textstyle`、`\scriptstyle`、`\scriptscriptstyle` |
| 点 | `\cdots`、`\ldots`、`\dots`、`\vdots`、`\ddots` |
| 否定 | `\not`、`\neq` などの否定の記号 |
| 行列 | `matrix`、`pmatrix`、`bmatrix`、`Bmatrix`、`vmatrix`、`Vmatrix`、`smallmatrix`、`cases`、`array` |
| 揃え（ディスプレイだけ） | `equation`、`equation*`、`align`、`align*`、`gather`、`gather*`、`multline`、`multline*`、`split`、`aligned`、`gathered` |
| 番号 | `\tag`、`\tag*`、`\notag`、`\nonumber`、`\label` |
| 定義 | `\newcommand`、`\renewcommand`、`\DeclareMathOperator`（「マクロ」の節） |

次のものは v1 で受け付けない（仮）。

- `\def`、`\catcode`、`\let` などの TeX の素の命令。
- `\color` と `\textcolor`。色は Golem のスウォッチの仕組みと合わせて別に決める。
- `\hbox`、`\vbox`、`\raisebox` などの箱の命令。
- `\begin{tikzpicture}` などの図。TikZ は別の文書で扱う。
- 化学式の `\ce`（mhchem）。

## 原稿の記法（仮）

### インラインの数式

インラインの数式は、`$` で囲んで書く（仮）。

```
半径 $r$ の円の面積は $\pi r^2$ である。
```

`$` から次の `$` までは、Golem のインラインの記法として読まず、TeX の数式として読む。
中では、`[`、`]`、`|`、`%%` も、TeX の数式の字である。
`\$` は数式を閉じず、TeX の数式の中のドル記号になる。

本文に `$` を字として書くときは、`\$` と書く。
閉じる `$` が段落の中に無ければ、エラーとする（コードは未定）。

`$` を選ぶのは、TeX の数式を書く使い手が最も慣れた記法だからである。
命令文脈（`[math: ...]`）の散文スロットは、中の `\`、`[`、`]`、`|` をエスケープしなければならず、TeX の数式を写せない。
文字列リテラルを引数にする形（`[math "..."]`）も、中の `\` を `\\` と書く必要があり、写せない。

一方、`$` に意味を与えると、今の原稿の `$` の字（値段の `$5` など）の読み方が変わる。
1.0.0 の前に変えるので、[root ADR 0174](../adr/0174-compatibility-promises-for-1-0.md) の major の約束には触れない。
ただし、今の原稿を移すために、`golem fmt` か移行の診断で、本文の `$` を `\$` に書き換えられるようにする（仮）。

### ディスプレイの数式

ディスプレイの数式は、言語の名前を `math` にしたコードブロックの囲みで書く（仮）。

````
@label eq-euler
```math
e^{i\pi} + 1 = 0
```
````

囲みの中は、コードブロックと同じく、書いたままの文字列として読み、TeX の数式（ディスプレイの様式）として組む。
中に `\begin{align}` などの揃えの環境を書ける。
揃えの環境を書かなければ、`equation` と同じ一つの式とする。
`@label`、`@nonumber`、`@style` などの属性は、ほかのブロックと同じく前の行に書く。

コードブロックの囲みを使うのは、Golem で中身を解釈しないブロックがコードブロックだけであり、その読み方をそのまま使えるからである（`docs/markup.md:580-592`）。
ただし、今は ```` ```math ```` は言語 `math` の色分けのコードブロックである。
この読み方を変えることになる（「メンテナーに決めてもらうこと」の 2）。

### マクロ

本全体で使うマクロは、`style.toml` の `[math.macros]` に書く（仮）。

```toml
[math.macros]
RR = '\mathbb{R}'
norm = { args = 1, body = '\left\lVert #1 \right\rVert' }

[math.operators]
Hom = "Hom"
```

TOML のリテラル文字列（`'...'`）を使えば、`\` をエスケープせずに書ける。
原稿の中の `\newcommand` は、そのファイルの中だけで使える定義とする（仮）。
マクロの展開の深さには上限を設け、超えたらエラーにする（コードは未定）。

## IR（仮）

### 意味論 IR

意味論 IR には、数式の原文と構文木の両方を持たせる（仮）。

- `InlineF` に、インラインの数式の構成子を足す。原文の位置、原文、構文木を持つ。
- `BlockBody` に、ディスプレイの数式の構成子を足す。原文の位置、原文、行の並びを持つ。行ごとに、構文木、揃えの位置、番号の有無、`\tag` の文字、`\label` のラベルを持つ。

原文を持たせるのは、プレーンテキスト、PDF の代替の文字列、HTML の `alttext` に原文を出すためである。
構文木を持たせるのは、PDF と MathML を同じ木から作り、二つの出力の解釈を食い違わせないためである。
構文木の型は golem-math-syntax（[math-and-tikz-plan.md](math-and-tikz-plan.md) の「新しいパッケージ」）が持つ。
IR の CDDL と、プラグインと Emet の ABI に、この構成子をどう出すかは、「メンテナーに決めてもらうこと」の 6 で決める。

### 構文木

構文木は、TeX の数式の原子（atom）の並びを基にする（仮）。

- 原子は、核、上付き、下付きを持つ。核は、字、入れ子の数式、分数、根号、アクセント、大型演算子、伸びる区切りのどれかである。
- 原子は、空きを決める種類を持つ。種類は TeX の Ord、Op、Bin、Rel、Open、Close、Punct、Inner とする（未確認：TeXbook の第 17 章と付録 G で確かめる）。
- 字の種類は、記号の表で決める。記号の表の出どころは、[math-and-tikz-plan.md](math-and-tikz-plan.md) の「段 0 で決めること」の「記号の表の出どころ」で決める。

### 組版 IR

組版 IR には、[root ADR 0597](../adr/0597-typeset-complex-ipa-in-pdf.md) の位置付きのグループを使い、子に罫線を足す（仮）。
罫線は、分数の線、根号の上の線、`\overline` と `\underline` の線に使う。
数式の箱は、送り、高さ、深さを持つ。
外側のグループの原文は、PDF の抽出の文字になる（「PDF」の節）。

## 組み方（仮）

### 規則の拠りどころ

組み方の規則は、TeX の付録 G の規則を、OpenType の MATH 表の定数に当てはめた形にする（仮）。
LuaTeX が同じことをしているので、LuaTeX で組んだ箱の寸法を参照の値にする（[math-and-tikz-plan.md](math-and-tikz-plan.md) の「テストの方針」）。
付録 G の規則と、LuaTeX の MATH の定数の解釈は、この文書のために読み直していない（未確認）。

以下の各項は、規則がどの MATH の定数を使うかの見込みである。
定数の名前は HarfBuzz の一覧（`hb-ot-math.h:70-125`）で確かめたが、どの規則がどう使うかは未確認である。

### 様式と大きさ

数式は、ディスプレイ（D）、テキスト（T）、スクリプト（S）、スクリプトスクリプト（SS）の四つの様式と、それぞれの詰めた（cramped）形を持つ（仮。未確認：付録 G）。
インラインの数式は T で、ディスプレイの数式は D で始める。
上付きと下付きは一段小さい様式にし、分母と根号の中と下付きは詰めた形にする。

S と SS の字の大きさは、`scriptPercentScaleDown` と `scriptScriptPercentScaleDown` の割合で決める（仮）。
S と SS の字は、シェイピングに OpenType の `ssty` の機能を渡して、小さい大きさ向けの字形を選ぶ（仮。sofel のシェイピングに機能を渡す経路は今もある）。

### 分数

分子と分母の位置は、`fractionNumeratorShiftUp`、`fractionDenominatorShiftDown` とそのディスプレイの形、線との間は `fractionNumeratorGapMin` などの最小値、線の太さは `fractionRuleThickness`、線の高さは `axisHeight` で決める（仮）。
`\binom` は線の無い分数とし、`stackTopShiftUp` などの積み重ねの定数を使う（仮）。

### 添字

上付きと下付きの位置は、`superscriptShiftUp`、`superscriptShiftUpCramped`、`subscriptShiftDown`、`subSuperscriptGapMin` などで決める（仮）。
核と添字の間は、字形の角のカーン（`sofel_math_kerning`）とイタリック補正（`sofel_math_italics_correction`）で詰める（仮）。
添字の後には `spaceAfterScript` を足す（仮）。

### 根号

根号の記号は、中身の高さに `radicalVerticalGap`（ディスプレイでは `radicalDisplayStyleVerticalGap`）と線の太さを足した高さを覆う大きさの字形を、大きさの異なる字形か組み立てで選ぶ（仮）。
`\sqrt[n]` の指数の位置は、`radicalKernBeforeDegree`、`radicalKernAfterDegree`、`radicalDegreeBottomRaisePercent` で決める（仮）。

### 伸びる区切りと組み立て

`\left` と `\right` の区切りは、中身の高さと深さを覆う大きさにする（仮）。
字形は、まず `sofel_math_variants` が返す大きさの異なる字形から選び、足りなければ `sofel_math_assembly` の部品を組み立てる（仮）。
部品の重なりは、`sofel_math_min_connector_overlap` より小さくしない（仮）。
覆う大きさの下限は `delimitedSubFormulaMinHeight` で決める（仮）。

### 大型演算子と極限

ディスプレイの様式の大型演算子は、`displayOperatorMinHeight` 以上の大きさの字形を選ぶ（仮）。
`\sum` などの極限は、ディスプレイの様式では上下に、テキストの様式では添字の位置に置く（仮。`\limits` と `\nolimits` で変えられる）。
上下の極限の位置は、`upperLimitGapMin`、`upperLimitBaselineRiseMin`、`lowerLimitGapMin`、`lowerLimitBaselineDropMin` で決める（仮）。
積分記号の極限の位置は、イタリック補正で左右にずらす（仮）。

### アクセント

アクセントは、核の字形の上のアクセントの付く位置（`sofel_math_top_accent_attachment`）にそろえる（仮）。
核が `accentBaseHeight` より高ければ、アクセントを持ち上げる（仮）。
`\widehat` などの伸びるアクセントは、核の幅を覆う大きさの字形を選ぶ（仮）。

### 行列と揃え

行列の列の間と行の間は、Golem の設定で決める（仮。既定の値は LuaTeX と amsmath の既定に合わせ、ADR で確かめる）。
`align` の揃えは、`&` の位置で行どうしの横の位置をそろえる。
奇数番めの `&` の左を右寄せ、右を左寄せにする（仮。amsmath の振る舞いとして記憶しているもので、未確認）。

### 原子のあいだの空き

原子のあいだの空きは、二つの原子の種類と様式で、TeX の表に従って、なし、細い空き、中くらいの空き、太い空きのどれかにする（仮。未確認：TeXbook の第 18 章の表）。
空きの量は、数式の大きさの em を基にする（仮）。

## 行の中の数式（仮）

### 和文との空き

インラインの数式は、和文から見て一つの欧文の語として扱う（仮）。
和文の字と数式のあいだには、和欧間の空きを入れる。
既定のアキ量のセットでは、和欧間の空きは最小が八分、最適が四分、最大が二分である（`docs/specifications.md:5150-5152`）。
数式と句読点や括弧のあいだは、欧文の語と同じ規則に従う。

### 行分割

インラインの数式の中で改行してよいのは、数式の最も外の層の、関係（Rel）の原子と二項演算（Bin）の原子の後だけとする（仮）。
分数、根号、括弧、添字の中では改行しない。
改行の罰点は、`[composition]` に `math-relation-penalty` と `math-binary-penalty` を設けて決める（仮。既定値は plain TeX の `\relpenalty` と `\binoppenalty` に合わせる。値は未確認）。
二項演算の後で改行したとき、次の行の頭に同じ演算子を繰り返すかは、「メンテナーに決めてもらうこと」の 5 で決める。

数式は Knuth-Plass の行分割では一つの箱か、改行の候補で区切った箱の並びになる。
そのためには、行分割の箱が高さと深さを持つ必要がある。

### 行送り

行の中の数式の高さと深さが行送りに入らないとき、その行の行送りを広げる（仮）。

- 自由な配置（`alignment = "free"`）では、入らない分だけ行送りを広げる。
- 格子への配置（`alignment = "grid"`）では、行を次の格子の行に送り、その行が二行分（以上）を占めるようにする。

格子を保って字面の重なりを許す組み方もある。
しかし、数式の字面が前後の行と重なると、読み手は式を読めない。
そのため、行送りを広げる案を置き、重なりを許すかは「メンテナーに決めてもらうこと」の 3 で決める。

どちらの配置でも、行送りを広げたことを notice で知らせる（コードは未定）。
入るかどうかの判定には、数式の箱の高さと深さを使い、行の和文の字の仮想ボディと比べる（仮）。

### 縦組み

縦組みのインラインの数式は、欧文の語と同じく時計回りに 90 度回して組む（仮）。
縦組みの中の欧文は、すでに回転して組んでいる（`docs/specifications.md:3675`）。
一字の数式（`$x$` など）を正立させるかは、使い手が `[upright]` か `[tcy]` で選ぶ（仮。今の命令を数式に当てられるかは未確認）。
縦組みのディスプレイの数式も、横組みで組んだ塊を 90 度回して置く（仮）。

## ディスプレイの数式（仮）

### 置き方

ディスプレイの数式は、段落と同じくページに分けて置くブロックとする（仮）。
既定では行の中央に置き、`style.toml` の `[math]` の `display-align` で左寄せと字下げを選べる（仮）。
前後のアキは、`[math]` の `display-space-before` と `display-space-after` で決め、格子への配置では行の数で書く（仮）。

`align` などの複数の行の式は、行のあいだでページを分けてよい（仮）。
一つの行の式は、ページを分けない。
行長に入らない一つの行の式は、警告にする（コードは未定）。

### 番号

ディスプレイの数式には、既定で番号を振る（仮）。
`@nonumber` を付けた数式と、`*` の付いた環境（`align*` など）は数えない。
`align` の行ごとに番号を振り、`\notag` と `\nonumber` の行は数えない。
`\tag{...}` の行は、数えずにその文字を番号の代わりに出す。

数え方は、図番号と同じく、階層 1 の見出しで数え直す（仮。図番号は `docs/specifications.md` の「図番号」）。
表記は `[math]` の `number`（既定 `({chapter}.{n})`）で決める（仮）。
番号は、横組みでは行の右端、縦組みでは行の下端に置く（仮。左に置く設定を設けるかは ADR で決める）。

### 参照

数式のラベルは、ほかのラベルと同じ名前空間に置く（仮）。
一つの式は、前の行の `@label` で名付ける。
`align` の行は、行の中の `\label{名前}` で名付ける（仮）。
`[ref-number 名前]` は、番号の文字（`(3.2)` なら `3.2`）を返す（仮）。
括弧まで含めるかは ADR で決める。

番号の無い数式を `[ref-number]` で指すのは、番号を持たない要素を指すのと同じくエラーにする（`docs/markup.md:1783-1795`）。
`[ref-title]` で数式を指すのも、題を持たない要素を指すのと同じくエラーにする。

## フォント（仮）

数式のフォントは、`[fonts.<役割>]` に `math` のキーで書く（仮）。

```toml
[fonts.body]
ja = "fonts/NotoSerifJP-Regular.otf"
latin = "fonts/SourceSerif4-Regular.otf"
math = "fonts/STIXTwoMath-Regular.otf"
```

役割に `ipa` のフォントを書けるのと同じ形である（`docs/specifications.md` の「役割と OpenType の機能」）。
数式は、その位置の役割の `math` のフォントで組む。
役割に `math` が無ければ、`body` の役割の `math` を使い、それも無ければエラーにする（コードは未定）。
MATH 表を持たないフォントを `math` に書くのもエラーにする（コードは未定）。

`\text{...}` の中は、その位置の役割の `ja` と `latin` のフォントで組む（仮）。
そのため、`\text{}` の中に日本語を書ける。

Golem はフォントをプロジェクトの中のファイルからだけ読む（`docs/specifications.md` の「フォント」）。
そのため、数式のフォントも使い手が置く。
`golem new` のひな形に、自由なライセンスの数式のフォントを含めるかは、「メンテナーに決めてもらうこと」の 7 で決める。

## 出力（仮）

### PDF

PDF では、数式を自前のエンジンで組み、字形と罫線で描く（仮）。
タグ付き PDF の構造の要素は `Formula` とし、`/Alt` に数式の原文を書く（仮。`Formula` が ISO 32000-1 の標準の構造の型であることは未確認）。
インラインの数式は、段落の `P` の中の `Formula` にする。
ディスプレイの数式は、番号を含めて一つの `Formula` にするか、番号を `Lbl` に分けるかを ADR で決める。

数式の字形の抽出の文字は、外側のグループの原文（TeX の数式）を `ActualText` に入れる（仮）。
グループの原文を `ActualText` にする仕組みは、すでにある（`Positioned.hs:58-76`）。
数式の字の Unicode の文字を抽出させるか、原文を抽出させるかは、「メンテナーに決めてもらうこと」の 8 で決める。

PDF/UA で数式に要るもの（代替の文字列、MathML の添付など）は未確認である。

### HTML と EPUB

HTML と EPUB では、数式を MathML の `math` 要素にする（仮）。
インラインの数式は `display="inline"`、ディスプレイの数式は `display="block"` とする。
`alttext` 属性に原文を書く（仮）。
MathML Core と EPUB のリーダーが、どこまでの要素（`mtable` の揃えなど）を表示できるかは未確認である。

番号は、MathML の外に置く（仮）。
`align` の行ごとの番号を MathML の中でどう表すかは、ADR で決める。

### プレーンテキスト

プレーンテキストでは、インラインの数式を `$` で囲んだ原文で、ディスプレイの数式を原文の行の並びで出す（仮）。
番号は、行の後に表記のとおりの文字で出す（仮）。

## 診断（仮）

診断は、原因ごとに一つのコードを振る。
次の表のコードは、どれも未定である。
数式の原文の中の位置は、原稿の行と列に直して出す。

| 原因 | 重大度 |
| --- | --- |
| 閉じる `$` が段落の中に無い | エラー |
| 数式の原文が空（`$$` と書いた、中身の無い ```` ```math ````） | エラー |
| 知らない命令 | エラー |
| 範囲の外の命令（「受け付けない」と決めた命令） | エラー |
| 命令の引数の数が足りない | エラー |
| `{` と `}` の対が合わない | エラー |
| `\left` に対の `\right` が無い、`\right` に対の `\left` が無い | エラー |
| 知らない環境 | エラー |
| `\begin` と `\end` の環境の名前が合わない | エラー |
| インラインの数式の中の揃えの環境（`align` など） | エラー |
| 揃えの環境の外の `&` と `\\` | エラー |
| 一つの数式の中で、`\label` を二度書いた | エラー |
| 番号の無い行の `\label` | エラー |
| マクロの展開の深さが上限を超えた | エラー |
| `[math.macros]` の値の形の誤り | エラー |
| 数式の位置の役割にも `body` にも `math` のフォントが無い | エラー |
| `math` のフォントが MATH 表を持たない | エラー |
| 数式のフォントに字の字形が無い | エラー |
| 行長に入らない一つの行のディスプレイの数式 | 警告 |
| 行の中の数式のために行送りを広げた | notice |

「知らない命令」と「範囲の外の命令」を分けるのは、使い手がする直しが違うからである。
知らない命令は綴りの誤りであることが多く、範囲の外の命令は書き換えが要る。

## メンテナーに決めてもらうこと

次の事柄は、着手の前に決める。
どれにも推奨の答えを添える。

1. **インラインの数式の記法**：`$...$` にするか、ほかの記法にするか。推奨は `$...$`。TeX の数式を写せる記法がほかに無く、1.0.0 の前なら major の約束に触れないからである。今の原稿の `$` は、`golem fmt` で `\$` に書き換える。
2. **ディスプレイの数式の記法**：```` ```math ```` の囲みにするか、`@math` のブロックコマンドに囲みを続ける形にするか、`$$...$$` にするか。推奨は ```` ```math ````。中身を解釈しない読み方をコードブロックと共有でき、Markdown の使い手にも見慣れた形だからである。言語 `math` の色分けのコードブロックは書けなくなる。
3. **行送りより高い行の中の数式**：行送りを広げるか、格子を保って重なりを許し警告にするか。推奨は広げる（格子への配置では格子の行を足す）。重なった数式は読めないからである。
4. **縦組みの数式**：欧文と同じく 90 度回すか、ほかの組み方にするか。推奨は 90 度回す。今の欧文の扱いと同じ規則で済むからである。
5. **二項演算の後での改行**：次の行の頭に演算子を繰り返すか。推奨は繰り返さない。TeX の既定と同じで、繰り返す慣習は分野ごとに違うからである。設定で選べるようにするかは、要望が出てから決める。
6. **プラグインと Emet に渡す形**：原文だけを渡すか、構文木も渡すか。推奨は原文と構文木の両方。原文だけでは、プラグインが数式を調べるために TeX の読み取りを自分で持つことになるからである。ただし、構文木を ABI に出すと、構文木の型を変えるたびに ABI が変わる。
7. **数式のフォントの同梱**：`golem new` のひな形に数式のフォントを含めるか。推奨は含める。数式のフォントを探して置く手間が、最初の論文を組むまでの最も大きな障害になるからである。候補のフォントとそのライセンスは未確認である。
8. **PDF の抽出の文字**：数式の字の Unicode の文字を抽出させるか、TeX の原文を抽出させるか。推奨は原文。論文の著者が PDF から式を写すとき、原文のほうが使えるからである。ただし、PDF/UA の要件と合うかは未確認である。
9. **原稿の中の `\newcommand`**：受け付けるか、`style.toml` の `[math.macros]` だけにするか。推奨は両方を受け付け、原稿の中の定義はそのファイルの中だけで使えるようにする。LaTeX の原稿を写すとき、定義も一緒に写せるからである。
10. **数式の番号の表記と位置**：`({chapter}.{n})` を既定にし、右端に置くか。推奨はそのとおり。日本の理工系の論文誌で多い形と考えるが、確かめていない。

## 確かめていないこと

次のことは、ADR を書くときに原典か実物で確かめる。

- TeXbook の第 17 章、第 18 章、付録 G の規則と、原子の種類の空きの表。
- LuaTeX が MATH の定数をどの規則に当てるか。
- `\relpenalty` と `\binoppenalty` の plain TeX の既定の値。
- amsmath の `align` の揃えの規則と、行列の既定の間隔。
- MathML Core が表せる要素と、EPUB のリーダーの表示。
- `Formula` が ISO 32000-1 の標準の構造の型か、PDF/UA で数式に要るもの。
- 数式のフォントの候補（STIX Two Math、Latin Modern Math、New Computer Modern Math など）のライセンス。
- 日本の理工系の論文誌の数式の番号の表記と位置。
- `[upright]` と `[tcy]` を数式に当てられるか。

## 参考文献

- [数式と TikZ の組版のモジュール分割と実装の進め方](math-and-tikz-plan.md)
- [root ADR 0174](../adr/0174-compatibility-promises-for-1-0.md)（1.0 の互換の約束）
- [root ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md)（sofel）
- [root ADR 0597](../adr/0597-typeset-complex-ipa-in-pdf.md)（位置付きの組版 IR）
- sofel の `docs/api.md` と `crates/sofel-capi/src/layout_query.rs`（<https://github.com/tett23/sofel/tree/fd98015e8fb2399c91abb00666a9c2ee04f02b70>）
- HarfBuzz の `src/hb-ot-math.h`（<https://github.com/harfbuzz/harfbuzz/blob/4cbeba18e1b71bc843b9dd2568378e886218af77/src/hb-ot-math.h>）
- Donald E. Knuth, *The TeXbook*（この文書のために読み直していない）
- OpenType の仕様の MATH 表（この文書のために読み直していない）
- MathML Core（W3C、この文書のために読み直していない）
