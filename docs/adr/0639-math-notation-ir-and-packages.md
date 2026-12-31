# ADR 0639: 数式の記法、意味論 IR、パッケージの分け方

Status: superseded [{"part":"データ構造","by":["docs/adr/0700-encode-math-and-theorem-nodes-in-plugin-abi.md"],"kind":"supplement"},{"part":"ディスプレイの数式とマクロ展開","by":["docs/adr/0702-preserve-display-math-rows-and-columns.md"],"kind":"supplement"},{"part":"数式プラグインの有効範囲","by":["docs/adr/0703-port-the-math-parser-and-evaluator.md"],"kind":"supplement"},{"part":"`$` の場所の表","by":["docs/adr/0782-read-tikz-caption-attributes-as-caption-text.md"],"kind":"supplement"},{"part":"数式プラグインの有効範囲、インラインの数式、`$` の場所の表","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"replace"},{"part":"ディスプレイの数式の囲みの書き方、diagnostic の G02800 と G02801、不変条件の I1、I2、I3、I4、I8","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"replace"},{"part":"受け付ける範囲の表、G02803 の命令の一覧、実装しないことのうち \\ce","by":["docs/adr/0806-write-chemical-formulas-with-ce-in-math.md"],"kind":"replace"},{"part":"アルゴリズム（マクロ）のうち、原稿の定義を後の数式に適用する規則","by":["docs/adr/0884-keep-math-definitions-in-their-formula.md"],"kind":"replace"}]

## 文脈

Golem は、TeX の数式の記法と unicode-math と TikZ の一部を、リリースを遅らせても同時に入れると決めている（docs/roadmap.md の「数式と図」、2026-12-01 のメンテナーの決定）。
その記法と組み方を試すために、ブランチ proto-math に捨てる前提の仮実装を作り、見本の本を組んだ。
仮実装で、記法と組版はおおむね通用することがわかった。
しかし、仮実装は IR に制御文字を埋め込むなどの近道を取っており、そのままでは本実装にできない。
この ADR は、数式の原稿の記法、意味論 IR、パッケージの分け方と依存を決める。
組み方は [root ADR 0640](0640-math-layout.md)、定理と番号は [root ADR 0641](0641-theorems-and-number-formats.md)、TikZ は [root ADR 0642](0642-tikz-drawings.md)、出力ごとの書き方は [root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) で決める。

## 調査した事項

確かめたのは、local main のコミット `fde8d3a8a09349fc964e661af696e83e27c65414` と、ローカルのブランチ proto-math のコミット `28082acc86fddec24315b277a596e8e7d7d6511e` である。
proto-math は GitHub に無いので、そのコードは `proto-math 28082acc8 <パス>:<行>` の形で示す。

- main では、`$` はふつうの文字である（[該当箇所](https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-parser/grammar/Golem.hpeg#L319)）。
  コードブロックの外の `$` は、main の `.gm` の 5 ファイルの 15 行にあり、どれも `[code: …]` の中にある。
  たとえば manual/chapters/01-first-book.gm の 71 行めは、一行に `[code: $TAG]` と `[code: $]` を持つ。
  `[code: …]` の中の `$` は字なので、これらを書き換える必要は無い。
- main では、```` ```math ```` と ```` ```tikz ```` は、言語の名前を持つコードブロックである（docs/research/2026-12-09-math-typesetting-provisional-spec.md の「ディスプレイの数式」）。
- 仮実装は、インラインの数式を `$…$` で書く（proto-math 28082acc8 modules/golem-parser/grammar/Golem.hpeg:335）。
  閉じない `$` は仮のコード G02988 になり、字の `$` は `\$` と書く。
- 仮実装は、ディスプレイの数式を ```` ```math ```` の囲みで書き、IR では言語が `math` の CodeBlock にしている。
  行の番号は、キャプションの欄に U+001F で区切って入れている（proto-math 28082acc8 modules/golem-assemble/src/Golem/Assemble.hs:620）。
- 仮実装は、インラインの数式を `InlineF` の `Math !SrcSpan !Text` として持つ。
  中身は原文に、有効なマクロの定義を U+001E で区切って前に付けたものである（proto-math 28082acc8 modules/golem-math/src/Golem/Math/Syntax.hs:134）。
- 仮実装は、マクロを style.toml の `[math.macros]` と、原稿の `\newcommand`、`\renewcommand`、`\DeclareMathOperator` で定義できる。
  原稿の定義は、同じファイルの後の数式すべてに適用される。
- 仮実装は、記法の誤りに仮のコードを十二使う（閉じない `$` の G02988 は proto-math 28082acc8 modules/golem-eval/src/Golem/Eval/File/Inline.hs:591、ほかの十一は同じファイルの 2327-2337 行）。
  閉じない `$`、区切りに使えない字、知らない命令、範囲の外の命令、引数の不足、`{` と `}` の不一致、`\right` の無い `\left`、`\left` の無い `\right`、知らない環境、`\begin` と `\end` の名前の不一致、揃えの外の `&` と `\\`、マクロの展開の深さである。
  diagnostic の位置は数式の全体で、数式の中の位置を出さない。
- 仮実装は、CBOR にタグを足したが、CDDL とプラグインの ABI のバージョンを変えていない。
  main の CBOR のタグの最大は 30 である（[該当箇所](https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-doc/src/Golem/Doc/Cbor.hs)）。
  main の ABI のバージョンは 9 で、9 はまだどのリリースにも含まれていない（https://github.com/tett23/golem/blob/fde8d3a8a09349fc964e661af696e83e27c65414/modules/golem-doc/src/Golem/Doc/IR.hs#L136-L140、[root ADR 0052](0052-plugin-abi-version-bump-rule.md)）。
- 仮実装は、新しいパッケージ golem-math（golem-* に依存しない）と golem-tikz（golem-doc に依存する）を作り、golem-* の依存の辺を六つ足した。
  golem-tikz から golem-doc、golem-eval、golem-assemble、golem-html、golem-typeset から golem-math、golem-typeset から golem-tikz である。
  テストだけの依存は無い。
- 計画（docs/research/math-and-tikz-plan.md の「新しいパッケージ」）は、読む側と組む側を六つのパッケージに分ける案だった。
  仮実装は二つで足りた。
- sofel v1.0.0-rc4 の C の API は、OpenType MATH の表を読む `sofel_math_*` の関数を十持つ（docs/research/2026-12-09-math-typesetting-provisional-spec.md の「使える部品」）。
  `root ADR 0633`（ローカルの `13acde283`、`docs/adr/0633-update-sofel-to-v1.0.0-rc4.md`）は、これらの関数を使うかを数式の ADR に回している。
  main の golem-font は、まだこの関数を呼んでいない。
  呼ぶ FFI は proto-math にだけある。

## 実装すること

### 数式プラグインの有効範囲

プロジェクトが数式プラグインを明示的に有効にしたときだけ、`$…$` と言語名が `math` の囲みを解釈する。
無効時は地の文の `$5` や `$x$` をそのまま読み、言語名が `math` の囲みを通常のコードブロックとして残す。
マクロ設定や拡張子から有効化を推測しない。
有効化を指定したプラグインをロードできなければ設定の位置で失敗する。
プラグインの版と有効状態を解析のキャッシュキーに含める。
以下の数式の規則、不変条件と例は、有効時に適用する。

数式と図を別リポジトリに分けるかは保留する。
記法の認識と組版の間は原稿位置を持つ構文木で接続し、配置先の変更で記法や diagnostic を変えない。

### インラインの数式

- インラインの数式は `$…$` で書く。
  一つの段落の中なら行をまたいでよく、空行で終わる。
- 地の文の字の `$` は `\$` と書く。
  閉じない `$` はエラーとし、その `$` を字として組む。
- 数式の中の `\` は TeX の命令の始まりであり、Golem のエスケープではない。
- `$` を数式の区切りとして読む場所と、字として読む場所は、次の表のとおりとする。

  | 場所 | `$` の扱い |
  | --- | --- |
  | 段落、リストの項目、表のセル、キャプション、見出しの文字 | 数式の区切り |
  | インラインのコマンドの散文スロット（`[note: …]`、`[q: …]` の本文、ルビの親文字など。 `[code: …]` を除く） | 数式の区切り |
  | `[code: …]` と、コマンドの文字列の引数 | 字 |
  | ルビの読み、索引の語と読み、`@figure` の `alt` などの引数と属性の値 | 字 |
  | コードブロックの中（言語が `math` と `tikz` のものを除く） | 字 |
  | 言語が `tikz` のコードブロックの中 | [root ADR 0642](0642-tikz-drawings.md) に従う |

- 見出しの中の数式は、PDF の目次、柱、`[ref-title]` では数式として組む。
  PDF のしおり、HTML と EPUB の目次と `title` 要素、プレーンテキストと Markdown への書き方は、[root ADR 0643](0643-math-in-pdf-html-epub-and-text-outputs.md) で決める。

### ディスプレイの数式

- ディスプレイの数式は ```` ```math ```` の囲みで書く。
  囲みの中は TeX の数式の記法で、`align`、`gather`、`equation`、`multline` とその `*` の環境を書ける。
- 言語が `math` と `tikz` のコードブロックは、この ADR と [root ADR 0642](0642-tikz-drawings.md) の後は、色分けのコードブロックではなくなる。
- 番号は `align` などの行ごとに振り、`\notag`、`\nonumber`、`\tag` で変える。
  ブロックの全体の番号は、属性 `@nonumber` で消せる。
- `\label{名前}` は、Golem の `@label` と同じ名前の空間に入る。
  `[ref-number 名前]` は、その行の番号を返し、`\tag` の行では `\tag` の値を返す。
  名前の重なりは、今ある `@label` の重なりと同じ diagnostic にする。

### アルゴリズム（マクロ）

- 本の全体のマクロは style.toml の `[math.macros]` に書く。
- 原稿の `\newcommand`、`\renewcommand`、`\DeclareMathOperator` は、同じファイルの後の数式に適用される。
- マクロは評価の段で展開し、意味論 IR には展開した後の構文木と、書き手の原文を持たせる。
  原文の前にマクロの定義を付けることはしない。
- 展開の深さの上限は 64 とし、超えたらエラーにする。

### 受け付ける範囲

v1.0.0 では、次の表と定義済みのマクロだけを受け付ける。
名前は大文字と小文字を区別する。
文字、数字、句読点、数学記号は Unicode で直接書ける。
`{…}` は群を作り、`\begin` と `\end` は表の環境を囲む。
行列と揃えでは `&` で列を、`\\` で行を分ける。

| 種類 | 命令と環境 |
| --- | --- |
| ギリシャ文字 | `\alpha` から `\omega` までの英語名（小文字の 24 字、ξ は `\xi`、ο は `\omicron`）、`\Gamma`、`\Delta`、`\Theta`、`\Lambda`、`\Xi`、`\Pi`、`\Sigma`、`\Upsilon`、`\Phi`、`\Psi`、`\Omega`、`\varepsilon`、`\vartheta`、`\varphi`、`\varpi`、`\varrho`、`\varsigma` |
| 記号 | `\infty \partial \nabla \ell \hbar \forall \exists \neg \land \lor \vdash \models \bot \top \in \notin \subset \subseteq \supset \supseteq \cup \cap \emptyset \times \div \pm \mp \cdot \circ \oplus \otimes \le \ge \leq \geq \ne \approx \sim \equiv \to \mapsto \rightarrow \leftarrow \leftrightarrow \Rightarrow \Leftarrow \Leftrightarrow` |
| 区切りと字面 | `\{ \} \langle \rangle \vert \Vert \lvert \rvert \lVert \rVert \lfloor \rfloor \lceil \rceil \% \# \& \_ \$` |
| 添字 | `^`、`_`、`'`（プライム） |
| 分数 | `\frac`、`\dfrac`、`\tfrac`、`\binom`、`\dbinom`、`\tbinom` |
| 根号 | `\sqrt`、`\sqrt[n]` |
| 大型演算子 | `\sum`、`\prod`、`\coprod`、`\int`、`\iint`、`\iiint`、`\oint`、`\bigcup`、`\bigcap`、`\bigoplus`、`\bigotimes`、`\lim`、`\limits`、`\nolimits` |
| 関数名 | `\sin`、`\cos`、`\tan`、`\exp`、`\ln`、`\log`、`\max`、`\min`、`\det`、`\gcd`、`\sup`、`\inf`、`\operatorname`、`\operatorname*` |
| 伸びる区切り | `\left`、`\right`、`\middle`、`\big`、`\Big`、`\bigg`、`\Bigg` とその `l`、`r`、`m` の形 |
| アクセント | `\hat`、`\check`、`\tilde`、`\acute`、`\grave`、`\dot`、`\ddot`、`\breve`、`\bar`、`\vec`、`\widehat`、`\widetilde`、`\overline`、`\underline`、`\overbrace`、`\underbrace`、`\overrightarrow`、`\overleftarrow` |
| 積み重ね | `\overset`、`\underset`、`\stackrel`、`\substack` |
| 書体 | `\mathrm`、`\mathit`、`\mathbf`、`\mathsf`、`\mathtt`、`\mathbb`、`\mathcal`、`\mathscr`、`\mathfrak`、`\boldsymbol` と、unicode-math の `\symbf`、`\symbb`、`\symcal`、`\symit`、`\symrm`、`\symsf`、`\symtt`、`\symfrak` |
| 地の文 | `\text`、`\mbox` |
| 空き | `\,`、`\:`、`\;`、`\!`、`\quad`、`\qquad`、`\ `、`\hspace`、`\phantom`、`\hphantom`、`\vphantom` |
| 様式 | `\displaystyle`、`\textstyle`、`\scriptstyle`、`\scriptscriptstyle` |
| 点 | `\cdots`、`\ldots`、`\dots`、`\vdots`、`\ddots` |
| 否定 | `\not`、`\neq` |
| 行列 | `matrix`、`pmatrix`、`bmatrix`、`Bmatrix`、`vmatrix`、`Vmatrix`、`smallmatrix`、`cases`、`array` |
| 揃え（ディスプレイだけ） | `equation`、`equation*`、`align`、`align*`、`gather`、`gather*`、`multline`、`multline*`、`split`、`aligned`、`gathered` |
| 番号 | `\tag`、`\tag*`、`\notag`、`\nonumber`、`\label` |

書体の命令は、Unicode 17.0.0 の Mathematical Alphanumeric Symbols と Letterlike Symbols の対応で英数字とギリシャ文字を写す。
`\symbf` は太字立体、`\symbb` は二重線、`\symcal` は筆記体とする。
たとえば `\symbb{R}`、`\mathbb{R}`、`ℝ` は同じ原子になる。
対応のない字はそのまま保ち、字形の欠落は [root ADR 0640](0640-math-layout.md) に従う。

推論規則は `\frac{A\quad A\to B}{B}` のような分数と積み重ねまでとする。
証明木の自動配置と規則名の自動採番は含めない。

### データ構造

- golem-math に、数式の構文木の型 `MathExpr` を置く。
- golem-doc の意味論 IR に、次の二つを足す。

  | 型 | 欄 |
  | --- | --- |
  | インラインの `Math` | 位置、書き手の原文、展開した後の `MathExpr` |
  | ブロックの `MathBlock` | 位置、書き手の原文、環境の名前、行の並び。 行は、展開した後の `MathExpr`、番号を付けるか、`\tag` の値、`\label` の名前を持つ |

- CBOR には、main で空いている次の二つのタグ（この ADR を書いた時点で 31 と 32）を当て、CDDL に書く。
  プラグインの ABI のバージョンは 9 のまま変えない。
  9 はまだどのリリースにも含まれておらず、リリースのあいだに上げるのは一度までと決めているためである（[root ADR 0052](0052-plugin-abi-version-bump-rule.md)）。
- Emet とプラグインには、原文と構文木の両方を渡す。
- 意味論 IR の文字列に、U+001E と U+001F を入れない。

### diagnostic

次の番号を v1 用に提案する。
表の各行は左から番号順に原因を一つずつ対応させる。

| エラー | 原因 |
| --- | --- |
| G02800〜G02804 | 閉じないドル記号、空の式、未知の命令、明示的な対象外命令、引数不足 |
| G02805〜G02809 | 閉じない波括弧、余分な閉じ波括弧、対応する `\right` がない、対応する `\left` がない、不正な区切り字 |
| G02810〜G02813 | 未知の環境、環境の終端不一致、列区切りの場所違い、行区切りの場所違い |
| G02814〜G02817 | 展開の深さが 64 を超える、原稿のマクロ定義の誤り、設定のマクロ定義の誤り、インラインの揃え環境 |

G02803 は `\def \let \catcode \expandafter \ce \color \textcolor \setmathfont \infer \inferrule \AxiomC` に限る。
ほかの未登録命令は G02802 とする。
命令はバックスラッシュから名前の末尾までを指し、マクロ由来なら呼び出し位置と定義位置の両方を返す。

未知の命令は一語だけ消費してエラー原子を置き、引数を推測しない。
対応の崩れた式は同じ段落の閉じドル記号か囲みの終端までを回復範囲とし、派生する終端エラーを重ねない。
失敗した式の定義は破棄し、後続の式を検査する。
エラーを含む本の完成物は公開しない。

### パッケージと依存

- golem-math を足す。
  数式の構文木、読み取り、記号の表、組版、MathML の書き出しを持ち、golem-* に依存しない。
  フォントのデータは、関数の記録として受け取る。
- golem-tikz を足す（[root ADR 0642](0642-tikz-drawings.md)）。
- golem-* の依存の辺を、次の八つだけ足す。
  - golem-doc から golem-math（IR が `MathExpr` を持つため）
  - golem-eval、golem-assemble、golem-html、golem-typeset から golem-math
  - golem-tikz から golem-doc と golem-math
  - golem-typeset から golem-tikz
- golem-text は golem-math に直に依存せず、要る小さな関数を写して持つ。
- golem-font に、sofel の `sofel_math_*` を呼ぶ FFI を足す。

## 実装しないこと

- TeX のマクロの言語（`\def`、`\let`、`\catcode`、`\expandafter` など）。
- 化学式の `\ce` と、色の命令（`\color`、`\textcolor`）。
- 原稿の中で数式のフォントを切り替える命令。
- `\(…\)` と `\[…\]` の区切り。

## 型とデータ構造

原稿位置を持つ数式と展開後の木を分ける。
次の定義は主要な節点と行の入れ子を示し、受理する演算は上の表に限る。
疑似コードの `?` は省略可能な値を表す。

```text
MathExpr = Atom(Text) | Sequence(List<MathExpr>) | Apply(Text, List<MathExpr>)
         | Scripts(MathExpr, sub: MathExpr?, sup: MathExpr?)
         | Grid(Text, List<List<MathExpr>>)
Math = {span: Span, source: Text, expr: MathExpr}
Row = {expr: MathExpr, numbered: Bool, tag: Text?, label: Text?}
MathBlock = {span: Span, source: Text, environment: Text, rows: List<Row>}
```

## 不変条件

- I1: `$` を含まず、言語が `math` と `tikz` のコードブロックを含まない原稿の意味論 IR は、この ADR の前と同じである。
- I2: 数式の区切りとして読む場所の閉じた `$…$` は、ちょうど一つの `Math` になる。
- I3: 閉じない `$` は、エラーを一つ出し、その `$` を字として残す。
- I4: 字として読む場所の `$` は、数式にならず、エラーも出さない。
- I5: 有効なマクロでも一覧の命令でもない命令は、G02802 か G02803 のエラーを一つ出し、位置はその命令の `\` から名前の終わりまでである。
- I6: マクロを展開した後の構文木は、同じマクロの定義と同じ原文から、いつも同じになる。
- I7: 意味論 IR の文字列に、U+001E と U+001F は入らない。
- I8: 数式の区切りとして読む場所の `\$` は、字の `$` になり、エラーを出さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `$` の無い段落 | 今と同じ IR | I1 |
| `$x$` | `Math` が一つ | I2 |
| `$` が一つだけの段落 | エラー一つ、`$` を字で組む | I3 |
| `\$5` | 字の `$5`、エラーなし | I8 |
| `[code: $TAG]` | 字の `$TAG`、エラーなし | I4 |
| 二行にまたがる `$a +` と `b$` | `Math` が一つ | I2 |
| 空行をまたぐ `$a` と `b$` | エラー二つ、どちらの `$` も字で組む | I3 |
| `$\foo$` | エラー一つ、位置は `\foo` | I5 |
| `[math.macros] R = "\\mathbb{R}"` と `$\R$` | `\mathbb{R}` と同じ構文木 | I6 |
| 自分を呼ぶマクロ | 展開の深さのエラー一つ | I6 |
| `align` の三行のディスプレイの数式 | `MathBlock` の行が三つ、制御文字なし | I7 |

## 受けいれ条件

- A1: I1 から I8 のテストが通る。
- A2: 仕様書、マニュアル、diagnostics の一覧に、記法、`$` の場所の表、受け付ける命令の表、diagnostic のコードを書く。
- A3: 数式プラグインを有効にしたテストの原稿（`.gm` のフィクスチャと、テストのコードの中の原稿の文字列）のうち、数式の区切りとして読む場所の字の `$` を `\$` に直し、golden の出力が変わらないことを確かめる。
- A4: リリースノートに、`$` の意味と、言語が `math` と `tikz` のコードブロックの意味と、数式プラグインの有効範囲を書く。
- A5: CDDL を変え、ABI のバージョンを 9 のまま `scripts/ci/abi-version.sh` を通す。

## テスト設計

同じ原稿に通貨、閉じないドル記号と math の囲みを置き、無効、有効、再び無効の順で解析し、初回と最後の IR と diagnostic の一致を確かめる。

A1 は I1, I2, I3, I4, I5, I6, I7, I8 の結果を照合する。
A2、A3、A4 はメンテナーが受理表を仕様書、例、diagnostic 一覧とリリースノートに突き合わせる。
`root ADR 0639 A5: ABI round trip` では CDDL と往復結果を照合する。

- `root ADR 0639 I5: command boundaries` で全登録名、`\infer`、`\foo` の直後に正常な式を置き、コード、範囲、後続の木を比較する。
- `root ADR 0639 I6: expansion` で深さ 64 と 65、二重線の R の三表記を検査する。
  `\symbb{あ}` の字が変わらないことと、字形の欠落が G08100 になることを別々に検査する。

- I1, I2, I3, I4, I5, I7, I8: golem-parser と golem-eval のテストで、境界の入力の IR と diagnostic を確かめる。
- I6: golem-math のテストで、マクロの展開を確かめる。
- テストの名前は `root ADR 0639 I1: …` の形にする。

## トレードオフ

- 数式プラグインを有効にすると、地の文の `$` を書き換える必要がある。
  `\(…\)` だけにする案は互換を保つが、TeX の書き手の多くが使う `$` を使えない。
- 原稿の `\newcommand` を受け付けると、ファイルの中の順に意味が変わる。
  `[math.macros]` だけにする案は単純だが、一つの章だけで使う記号を本の全体に置くことになる。
- IR に構文木を持たせると、golem-doc が golem-math に依存する。
  原文だけを持たせる案は依存を増やさないが、出力ごとに原文を読み直すことになり、仮実装ではマクロを渡し忘れる誤りが出た。
- パッケージを計画の六つに分けず二つにすると、読む側と組む側が一つのパッケージに入る。
  仮実装で二つで足りたので、分ける理由が出るまでは分けない。

## 参考文献

- docs/research/math-and-tikz-plan.md
- docs/research/2026-12-09-math-typesetting-provisional-spec.md
- Unicode Technical Report #25: Unicode Support for Mathematics
- unicode-math パッケージの説明書（Will Robertson）
