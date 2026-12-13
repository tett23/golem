# ADR 0602: 顔文字、AA、絵文字の短縮名の命令を、利用者が足せる Emet の関数として配る

Status: superseded-pending [{"part":"実装すること の Emet の関数として配る三つの命令 の置き場所","by":["docs/adr/0603-move-sugar-syntax-into-emet-filters.md"],"kind":"replace"},{"part":"実装すること の 新しい diagnostic","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"},{"part":"実装すること の Emet の関数として配る三つの命令 の 絵文字の短縮名（`extras/emet/emoji.emet` の `emoji`）","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}]

## 文脈

日本語の原稿には、顔文字、AA（文字で描いた絵）、`:tada:` のような絵文字の短縮名が出てくる。
今の Golem でこれらを組むと、次のように崩れる。

- 顔文字は和文と欧文の文字が混ざるので、文字の途中で行が分かれ、和欧間のアキが入り、文字ごとに和文と欧文のフォントが切り替わる。縦組みでは文字ごとに回転と正立が混ざる。
- AA はコードブロックに入れても、行が長いと折り返され、縦組みでは欧文が一字ずつ回転する。
- 絵文字の短縮名を絵文字に変える仕組みは無い。

メンテナーは、2026-12-07 に、次の三つを、本体に組み込まず、使う利用者がプロジェクトに足す命令として作ると決めた。
命令の本体は Emet で書き、あとで Emet を wasm にコンパイルできるようになったときに、プラグインとして再配布できる形にする。

1. 顔文字を崩さないインライン命令。縦組みでは、横に倒すかどうかを選べる。
2. AA を崩さないブロック命令。
3. `:tada:` のような短縮名を絵文字に変えるインライン命令。

ただし、Emet の命令は、既存の組版 IR を組み合わせることしかできない。
三つの命令に要る組み方のうち、いくつかは今の IR に無い。
そこで、この ADR は、Emet の命令の土台になる一般の組版の要素を Golem の本体に足し、三つの命令をその上の Emet の関数として配る。

## 調査した事項

手元の main（9d3d45aa6f73e0893ef39727501af81e30a8cfb2）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。

- Emet の命令は、`pub inline` と `pub block` で宣言し、原稿から `@import` で読み込む（[root ADR 0162](0162-calling-emet-functions-from-gm.md)、[root ADR 0451](0451-import-listed-names-without-a-namespace.md)）。
  命令は、組み込みのモジュール `Inline` と `Block` の構成子で IR を返す。構成子の範囲は、プラグインの ABI と同じである（`docs/golem-emet/specifications.md` の 169 行から 190 行）。
- Emet の関数には、配布の仕組みが無い。ファイルを写すことは配布として扱わない（[root ADR 0162](0162-calling-emet-functions-from-gm.md) の 31 行から 37 行）。
  再配布するのは wasm のプラグインで、取得と固定は [golem-plugin ADR 0002](../golem-plugin/adr/0002-distribution-and-lock.md) が決めている。
  Emet を wasm にコンパイルする作業は、ロードマップの v1.0.0 の項目にあり、まだ ADR が無い（`docs/roadmap.md` の 36 行）。
- 分割を禁じるには、組み込みの文字スタイル `no-break` を使う（[root ADR 0272](0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
- 文字スタイルの `font` は、和文か欧文の片方の役割だけを変え、もう片方は外側のフォントのままになる（`docs/specifications.md` の 3408 行）。
  そのため、和文と欧文が混ざる顔文字を一つのフォントにそろえることはできない。
- 一つの範囲で、JLReq の字間と文字クラスの規則を切る命令は無い。
- 縦組みで、和文と欧文が混ざる連なりを一つの塊として 90 度回す仕組みは無い。
  あるのは、UAX #50 による文字ごとの回転、`[tcy: …]`（一つの全角の枠に収める縦中横）、`[upright: …]`（文字ごとに正立）、図版の `rotate` である。
- コードブロックは、本全体で一つの段落スタイル `code` を使い、行が長いと最後に収まる文字の後で折り返し、G07030 を出す。縮めて収める仕組みは無い。縦組みの本では、欧文を UAX #50 で回す（`docs/specifications.md` の 4344 行から 4411 行）。
- 絵文字のフォントは、`unicode-fonts` の `emoji` の条件で選べる（PDF のみ。[root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)）。
  短縮名から絵文字への表は、リポジトリに無い。
- Emet の図（`Layout.Drawing`）は、パス（`Path`）と変換つきのまとまり（`Group`）だけを持ち、文字を置く要素を持たない（`modules/golem-doc/src/Golem/Doc/Drawing.hs`）。
  Emet の図は `@figure` で図版として置け、図版ごとに SVG に書き出せる（[root ADR 0586](0586-place-emet-drawings-and-export-figure-svgs.md)）。
- 図版の `alt` は、PDF の構造の `Figure` の `/Alt` と、HTML の `<img>` の `alt` になる（`docs/specifications.md` の「図版」の節）。
- 字形を輪郭のパスにして PDF に描く仕組みは、[root ADR 0588](0588-outline-inline-text-in-pdf.md) が決めている。
- GitHub の [gemoji](https://github.com/github/gemoji) は MIT ライセンスで、`db/emoji.json` に絵文字ごとの別名（`aliases`）を持つ。
  コミット fadaeaf1f1a9be82b321316a6c5502e43138b2f6 の `db/emoji.json` には 1870 の項目があり、🎉 の別名に `tada` がある。
- diagnostic のコードは、手元の main で G02347 と G07166 までが使われている。

## 実装すること

### 本体に足す組版の要素

三つの命令の土台として、次の二つを組版 IR に足す。
どちらも Emet の `Inline` と `Block` の構成子として使えるようにし、プラグインの ABI にも同じ形で足す。
ABI のバージョンは、[root ADR 0052](0052-plugin-abi-version-bump-rule.md) の決まりに従う。

#### 一塊のインライン（`Unit`）

`Unit` は、中の文字列を一つの塊として組むインラインである。
次の欄を持つ。

- `font`: 中の文字すべてに使うフォントの役割の名前。和文と欧文の両方にこの役割のフォントを使う。役割にその側のフォントが無ければ、ある側のフォントを使う。
- `class`: 塊の外から見た文字の種類。`ideograph`（和文の一字と同じ）か `western`（欧文の一語と同じ）。既定は `ideograph`。
- `vertical`: 縦組みでの向き。`sideways`（塊を横組みで組み、時計回りに 90 度回す）か `upright`（今の文字ごとの規則に従う）。既定は `sideways`。
- `alt`: 塊の読み。省いてよい。

塊の中では、改行を禁じる。
どの場合も塊の途中で行を分けず、分綴もしない。
塊の中には、JLReq の字間と和欧間のアキを入れず、`regex-styles` を当てない。
塊の中の文字は、フォントの送り幅とカーニングだけで並べる。
塊が行に収まらないときは、塊の前で行を分ける。
行の先頭でも収まらないときも、塊を分けずに行からはみ出させ、G07167 の警告を出す。

`alt` があるときは、塊の読みとして出力に残す。
PDF では、塊を構造の `Span` で囲み、`/Alt` に `alt` を入れる。
文字の層は塊の文字のままにするので、抽出やコピーでは顔文字の文字が得られる。
HTML と EPUB では、塊を `role="img"` と `aria-label` を持つ要素で囲み、`aria-label` に `alt` を入れる。
顔文字の文字はそれ自体が読めるので、`alt` が無くても警告は出さない。

#### 文字で描いた絵のブロック（`TextArt`）

AA は、文ではなく絵である。
そこで、AA は文字の段落として組まず、文字の字形を輪郭にした図として描く。
`TextArt` は、そのための図のブロックである。
次の欄を持つ。

- `lines`: 絵の行の並び。原稿の一行が一つの要素になる。
- `font`: 字形を取るフォントの役割の名前。和文と欧文の両方にこの役割のフォントを使う。既定は `code`。`code` も無ければ本文の役割を使う。
- `alt`: 絵の読み。PDF の構造の `/Alt`、HTML と EPUB の代替テキストに使う。
- `min-scale`: 縮める倍率の下限の目安。0 より大きく 1 以下の有理数。既定は 1/2。

本体は、`lines` の各行を `font` のフォントで横組みにシェイピングし、字形を輪郭のパスにして、一つの図を作る。
行の中は、フォントの送り幅だけで並べ、JLReq の規則、カーニング、合字、`regex-styles` を当てない。
空白（U+0020 と U+3000）は、原稿のとおりの数と幅で残す。
タブは、既存のコードブロックと同じく、空白二つの幅として扱う。
行送りは、フォントの大きさの 1 倍とする。
原稿の一行は、図のちょうど一行になる。

絵は折り返さない。
折り返す代わりに、絵全体を同じ倍率で縮めて、置く場所に収める。
倍率は、1、置く場所の幅を絵の自然な幅で割った値、置く場所の高さを絵の自然な高さで割った値のうち、最も小さい値とする。
置く場所は、横組みでも縦組みでも、図版と同じ規則で決める。
縦組みの本でも、絵は回さずに横組みのまま描く。
倍率が `min-scale` より小さくなっても縮めて収め、G07167 の警告を出す。
はみ出させることはしない。

PDF では、図を内容ストリームのパスとして描き、構造の `Figure` に `alt` を付ける。
PDF の文字の層は作らないので、絵の文字は選択や抽出の対象にならない。
HTML と EPUB では、図を SVG として書き出し、`alt` を代替テキストにする。
SVG の書き出しは、Emet の図版の書き出し（[root ADR 0586](0586-place-emet-drawings-and-export-figure-svgs.md)）と同じ形にする。
`alt` が無いときは、代替テキストを空にし、G02349 の警告を出す。

### Emet の関数として配る三つの命令

三つの命令は、リポジトリの `extras/emet/` に Emet のファイルとして置く。
利用者は、必要なファイルをプロジェクトに写し、`@import` で読み込む。
Golem は、これらを組み込みの命令にしない。

#### 顔文字（`extras/emet/kaomoji.emet` の `kaomoji`）

```text
[kaomoji: (´・ω・`)]
[kaomoji vertical=upright: ヽ(°∀°)ノ]
[kaomoji alt="喜ぶ顔": ヽ(°∀°)ノ]
```

`kaomoji` は、本文を `Unit` で包んで返す。
`font` の既定は本文の役割で、引数 `font` で変えられる。
`class` は `ideograph`、`vertical` の既定は `sideways` で、引数 `vertical=upright` で文字ごとの向きにできる。
引数 `alt` は、そのまま `Unit` の `alt` に渡す。

#### AA（`extras/emet/aa.emet` の `aa`）

```text
@aa font=aa alt="こちらを見る猫"
:::
　　∧＿∧
　 （　´∀｀）
:::
```

`aa` は、本文の各行を `lines` に入れた `TextArt` を返す。
引数 `font`、`alt`、`min-scale` は、そのまま `TextArt` の欄に渡す。

#### 絵文字の短縮名（`extras/emet/emoji.emet` の `emoji`）

```text
[emoji: 完成しました :tada:]
```

`emoji` は、本文の中の `:名前:` を、表にある絵文字に置き換えて返す。
名前は gemoji の `aliases` と同じで、英小文字、数字、`_`、`+`、`-` からなる。
表は、gemoji の `db/emoji.json` から作った Emet のモジュール `extras/emet/emoji-names.emet` に持ち、gemoji の MIT のライセンス文を同じディレクトリに置く。
表を作り直す手順は、`extras/emet/README.md` に書く。
表に無い名前は、`:名前:` のまま残し、G02348 の警告を出す。
絵文字のフォントは、今の `unicode-fonts` の規則（PDF）と、閲覧環境のフォント（HTML と EPUB）に任せる。

Emet の関数から警告を出す仕組みが無ければ、この ADR の実装で、警告を返す Emet の組み込みを足す。

### 新しい diagnostic

- G07167（警告）: `Unit` が行の先頭でも収まらない。または、`TextArt` を収めるための倍率が `min-scale` より小さい。
- G02348（警告）: `emoji` の本文に、表に無い短縮名がある。
- G02349（警告）: `TextArt` に `alt` が無い。

### wasm での再配布

`extras/emet/` の三つのファイルは、Emet を wasm にコンパイルする ADR が採択された後、プラグインとして配る対象にする。
そのために、三つのファイルは、ファイルの読み込み（`<file …>`）とドライバの作用（[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)）を使わずに書く。
短縮名の表も、ファイルではなく Emet のモジュールとして持つ。

## 実装しないこと

- 顔文字や AA を、原稿から自動で見つけて命令をかけること。
- 短縮名の表を利用者が足したり上書きしたりする仕組み。必要なら、利用者は `emoji-names.emet` を写して直す。
- 絵文字のフォントを HTML と EPUB に埋め込むこと。
- Emet を wasm にコンパイルすること。別の ADR で決める。
- `TextArt` を、今のコードブロック（`@listing` とフェンス）の置き換えにすること。
- `TextArt` の絵の文字を、PDF で選択や抽出ができるようにすること。読みは `alt` で与える。

## 不変条件

- I1: `Unit` の中のどの位置にも、改行の機会、分綴の位置、JLReq の字間、和欧間のアキは無い。
- I2: `Unit` の中のすべての字形は、`font` の役割のフォント（無い側は、ある側のフォント）で描かれる。
- I3: 縦組みで `vertical=sideways` の `Unit` は、横組みで組んだ同じ `Unit` を時計回りに 90 度回したものと同じ字形と相対位置を持ち、行方向の送りは横組みの幅に等しい。
- I9: `alt` を持つ `Unit` は、PDF では `/Alt` にその値を持つ `Span` に、HTML と EPUB では `aria-label` にその値を持つ要素に囲まれ、文字の層の文字は `alt` の無いときと同じである。
- I4: `TextArt` の図の行数は `lines` の数に等しく、各行の字形の水平位置は、空白を含む原稿の文字の送り幅の和から決まる。
- I5: `TextArt` の倍率は `min(1, 置く場所の幅 / 自然な幅, 置く場所の高さ / 自然な高さ)` に等しく、描いた図は置く場所からはみ出さず、図の中の字形の相対位置は倍率 1 のときと比例する。
- I6: `emoji` の出力では、表にある `:名前:` はすべてその絵文字に置き換わり、ほかの文字は変わらない。表に無い `:名前:` は一つごとに G02348 を一つ出す。
- I7: `TextArt` に `alt` が無いときは、`TextArt` 一つごとに G02349 を一つ出す。
- I8: `Unit` と `TextArt` を含まない原稿の PDF、HTML、EPUB の出力は、この ADR の実装の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 行末にかかる `[kaomoji: (´・ω・`)]` | 顔文字の前で改行し、途中で分けない | I1 |
| 行の先頭でも収まらない長い顔文字 | 一行にはみ出して組み、G07167 が一つ | I1 |
| 和文と欧文が混ざる顔文字、`font=heading` | すべての字形が `heading` のフォント | I2 |
| 縦組みの `[kaomoji: (^_^)]` | 横組みの同じ顔文字を 90 度回した形 | I3 |
| 縦組みの `[kaomoji vertical=upright: (^_^)]` | 今の文字ごとの規則と同じ | I3 |
| `[kaomoji alt="喜ぶ顔": ヽ(°∀°)ノ]` | PDF の `Span` の `/Alt` と HTML の `aria-label` が「喜ぶ顔」。抽出した文字は `ヽ(°∀°)ノ` | I9 |
| `alt` の無い `[kaomoji: (^_^)]` | `Span` と `aria-label` を付けず、警告も出ない | I9 |
| 空白を三つ含む行を二行持つ `@aa` | 二行で、空白は三つのまま | I4 |
| 置く場所にちょうど収まる `@aa` | 倍率 1 | I5 |
| 置く場所の 1.5 倍の幅の `@aa`、`min-scale` が 1/2 | 倍率 2/3。警告は出ない | I5 |
| 置く場所の 3 倍の幅の `@aa`、`min-scale` が 1/2 | 倍率 1/3 で収め、G07167 が一つ | I5 |
| 幅は収まり、置く場所の 2 倍の高さの `@aa` | 倍率 1/2 | I5 |
| 縦組みの本の `@aa` | 回さずに横組みの図として、同じ規則で縮める | I5 |
| `alt` の無い `@aa` | 代替テキストは空で、G02349 が一つ | I7 |
| `[emoji: :tada: と :nosuchname:]` | 🎉 と `:nosuchname:`、G02348 が一つ | I6 |
| `[emoji: 時刻は 12:30:00]` | 変わらず、G02348 も出ない | I6 |
| 三つの命令を使わない既存の見本と golden | 実装の前と同じ出力 | I8 |

注: `:名前:` は、前後が英数字でない位置にある `:` で囲まれた名前に限る。
`12:30:00` の `:30:` は、前後が数字なので短縮名として扱わず、G02348 も出さない。

## 受けいれ条件

- A1: 横組みと縦組みの見本で、顔文字、AA、絵文字の短縮名を PDF と HTML に組み、崩れていないことを目で確かめる。

## テスト設計

- I1、I2: golem-layout と golem-typeset のテストで、`Unit` を含む段落を短い行長で組み、改行の位置と字形のフォントを確かめる。
- I3: golem-driver の PDF のテストで、縦組みと横組みの同じ `Unit` の字形と位置を比べる。
- I9: golem-driver の PDF と HTML のテストで、`alt` を持つ `Unit` と持たない `Unit` の構造、`aria-label`、抽出した文字を確かめる。
- I4、I5: golem-typeset のテストで、境界の表の幅と高さの `TextArt` を描き、行数、字形の位置、倍率、置く場所に収まることを確かめる。縦組みの本の場合も含める。
- I4: golem-driver の HTML のテストで、`TextArt` が SVG として書き出され、`alt` が代替テキストになることを確かめる。
- I7: golem-eval か golem-driver のテストで、`alt` の無い `TextArt` が G02349 を一つ出すことを確かめる。
- I6: `extras/emet/emoji.emet` を読み込む golem-driver のテストで、置き換えと G02348 を確かめる。`12:30:00` の場合も含める。
- I8: 既存の golden、見た目の参照、決定性のハッシュが変わらないことを、既存のテストで確かめる。
- 三つの Emet のファイルが、`<file …>` とドライバの作用を使っていないことを、Emet の型検査のテストで確かめる。
- A1: 手で確かめる。

## トレードオフ

本体に `Unit` と `TextArt` の二つの要素が増え、プラグインの ABI も広がる。
その代わりに、顔文字と AA のほかにも、塊で組みたい文字列や、文字で描いた図を、利用者が Emet やプラグインで組めるようになる。

AA を図として描くので、PDF では絵の文字を選んだりコピーしたりできない。
その代わりに、折り返しで絵が崩れることがなく、読みは `alt` で正しく伝えられる。

三つの命令を組み込みにしないので、使う人はファイルを写して `@import` する手間がかかる。
その代わりに、使わない人の原稿と本体の命令の名前を増やさず、wasm で配る対象にもできる。

## 参考文献

- [root ADR 0052](0052-plugin-abi-version-bump-rule.md)
- [root ADR 0160](0160-emet-function-language-core.md)
- [root ADR 0162](0162-calling-emet-functions-from-gm.md)
- [root ADR 0187](0187-inline-language-switch.md)
- [root ADR 0272](0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)
- [root ADR 0451](0451-import-listed-names-without-a-namespace.md)
- [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)
- [root ADR 0586](0586-place-emet-drawings-and-export-figure-svgs.md)
- [root ADR 0588](0588-outline-inline-text-in-pdf.md)
- [root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)
- [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)
- [golem-plugin ADR 0002](../golem-plugin/adr/0002-distribution-and-lock.md)
- [golem-driver ADR 0017](../golem-driver/adr/0017-pdf-code-blocks.md)
- [golem-driver ADR 0023](../golem-driver/adr/0023-code-block-book-features.md)
- [gemoji](https://github.com/github/gemoji)
- [UAX #50: Unicode Vertical Text Layout](https://www.unicode.org/reports/tr50/)
