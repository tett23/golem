# ADR 0787: `tikz` の `caption` の中で、引数の文字列を `\"…\"` で書く

Status: accepted-pending

## 文脈

`tikz` の囲みの `caption="…"` には、文字列の引数を持つコマンドを書けない。
行の中の図の `[math alt="…": 図]` も、`[link "https://…": 例]` も書けない。
値の中の引用符は `\"` と書くしかなく、`\"` はコマンドの引用符として読まれないためである。

この振る舞いは、[root ADR 0782](0782-read-tikz-caption-attributes-as-caption-text.md) の決定から生じている。
0782 は、値の中の `\"` を必ず字の `"` にすると決めた。
`caption="\"引用\" の例"` の引用符を、出力から消さないためである。
そのとき、コマンドの引数の引用符は考えていなかった。

しかし、後の決定がこの制限と食い違う。
[root ADR 0786](0786-place-tikz-pictures-in-lines.md) は、行の中の図を数式と同じ場所に書けると決め、図に `alt="…"` を必須とした。
`caption` の値は数式を書ける場所なので、図も書けるはずである。

そこで、この ADR は、文法が文字列リテラルを読む場所では `\"…\"` を引用符として読むと決める。
地の文、コマンドの中身、数式の中の `\"` は、字の `"` のままとする。

## 調査した事項

確かめたのは、main のコミット `ef4aa20d2aea781ec1c8ad9087375a5d33518a92` のソースと、手元のビルドの出力である。

### 今の出力

`@math` を付けた `tikz` の囲みの `caption` の値ごとの結果は、次のとおりである。

| 値 | 今の結果 |
| --- | --- |
| `矢印 [math alt=\"右向き\": \tikz \draw (0,0) -- (0.3,0);] の図` | G01017 |
| `出典は [link \"https://example.com\": 例]` | G01017 |
| `出典は [link https://example.com: 例]` | G02176。メッセージは URL を引用符で囲むように求める |
| `[= \"値\"]` | G01020 |
| `[strong: \"引用\"] と [math: \"x\"]` | エラーなし。`\"` は字の `"` |

G02176 の求めるとおりに引用符を付けると、G01017 になる。
同じ本文を `@caption` に `\` なしで書けば、図もリンクも正しく読む。

### 今の実装

- `readCaptions` は、値の字を `@caption` の行に置き、原稿と同じ文法で読み直す（[Parser.hs の 193 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-parser/src/Golem/Parser.hs#L193-L260)）。
  前に同じ長さの段落を置くので、読み直した範囲は原稿の範囲と一致する。
- 数式の中の `\"` は、読み直した後で `"` に置き換える（[Parser.hs の 264 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-parser/src/Golem/Parser.hs#L264-L274)）。
  この置き換えは、行の中の図の原文と、引数の値に書いたコマンドの中を通らない。
- 文字列リテラルの規則は `StringLit` の一つだけであり、引数、`:"…"` のシンボル、式、`[math` の `alt` がどれもこの規則を使う（[Golem.hpeg の 640 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-parser/grammar/Golem.hpeg#L640-L641)）。
- 引用符の無い語は、`"` と `\` を含めない（[Golem.hpeg の 628 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-parser/grammar/Golem.hpeg#L628-L632)）。
  式にも、`\` で始まる形は無い。
  そのため、文字列リテラルを読む場所の `\"` は、今は必ず構文のエラーになる。
- 値の中の `"` は、外側の文字列リテラルの規則により、必ず `\` の後にある。
- `@caption` の行だけは、前後を空白で区切った `"…"` を文字列リテラルとして読む規則 `LineTextQuoted` を持つ（[Golem.hpeg の 931 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-parser/grammar/Golem.hpeg#L931-L932)）。

### 仮実装での確かめ

コミットの写しの中で、`StringLit` を切り替える仮実装を作った。
文法の生成は `peg-hs gen … --Werror` を通り、ラベルの検査に新しい指摘は出なかった。

次の 11 の断片を 0 個から 5 個まで並べた 177156 の値を、今のパーサーと仮実装で読んで比べた。
断片は `\"`、`[x `、`[= `、`[math `、`alt=`、`:`、`]`、`a`、`\\`、空白、`%%` である。

| 調べたもの | 件数 |
| --- | --- |
| 今、構文のエラーが無い値 | 30375 |
| そのうち、仮実装で構文木か範囲が変わる値 | 0 |
| 今はエラーで、仮実装ではエラーが無い値 | 87 |

引数の文字列の書き方は、`a`、`"`、`\`、`]`、`:`、`%`、空白からなる長さ 4 までの 2801 の文字列で確かめた。
後の「引数の文字列の中の字」の表のとおりに書くと、どれも元の文字列に戻った。

仮実装の `golem` では、`caption` に書いた図、リンク、式がエラー無しで読まれ、意味論 IR に `TikzInline`、`Link`、字の `値` が入った。
`golem fmt` は、その原稿を変えなかった。
`samples/math` の 81 の `.gm` では、`golem inspect --as ir` の出力が今のビルドと一致した。
`\` と改行の扱い、LSP、G01102 の修正の候補は、仮実装に入れていない。

### 今ある原稿への影響

`samples`、`manual`、`examples` の `.gm` を、次のコマンドで数えた。

```bash
git grep -ohE 'caption="([^"\\]|\\.)*"' ef4aa20d2 -- 'samples/*.gm' 'manual/*.gm' 'examples/*.gm' > caps
wc -l < caps; grep -cF '\"' caps; grep -cF '\' caps
```

| 調べたもの | 件数 |
| --- | --- |
| `caption="…"` の全体（samples 237、manual 1、examples 0） | 238 |
| `\"` を含む値 | 0 |
| `\` を含む値 | 96 |

### ほかの道具

- エディタの文法は、`caption` の値の全体を一つの文字列にする。
  tree-sitter の `_string` と TextMate の規則は、どちらも `\` と次の一字を組にして読む（[grammar.js の 179 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/tools/editors/tree-sitter-golem/grammar.js#L179)、[golem.tmLanguage.json の 292 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/tools/editors/textmate/golem.tmLanguage.json#L292)）。
- `golem fmt` が使う構文木では、値の全体が一つの文字列のトークンである。
- `golem import` は、`caption="…"` を書き出さない。
  TikZ の図には `options` と `alt` だけを書く（[Convert.hs の 245 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-markdown/src/Golem/Markdown/Convert.hs#L245-L251)）。
- `golem migrate` のルビと索引の規則は、コードブロックの引数の中を書き換えない（[Migrate.hs の 309 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-fmt/src/Golem/Fmt/Migrate.hs#L309-L320)）。
- LSP の改名は、引用符が 1 バイトであると決めて名前の範囲を求める（[Features.hs の 354 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-lsp/src/Golem/Lsp/Features.hs#L354)、[716 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-lsp/src/Golem/Lsp/Features.hs#L716-L732)）。
  引用符を足すときは `"` を書く（[938 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-lsp/src/Golem/Lsp/Features.hs#L933-L943)）。
  `caption` の中での改名の結果は、動かしていないので未確認である。
- G01102 の修正の候補は、語を `"` で囲む（[Parser.hs の 132 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/modules/golem-parser/src/Golem/Parser.hs#L132)）。
  `caption` の値の中では、この `"` が外側の文字列リテラルを閉じてしまう。

## 実装すること

### `\"` の読み方

`caption` の文字列リテラルの値の中では、`\"` を場所によって次のとおり読む。

| 場所 | `\"` の読み方 |
| --- | --- |
| コマンドの引数（名前の後から、中身を始める `:` か閉じる `]` まで） | 文字列リテラルの引用符 |
| 引数の `:\"…\"` | 引用符で囲んだシンボルの引用符 |
| 式文脈 `[= …]` と、`*[…]`、`**[…]` の式 | 文字列リテラルの引用符 |
| 地の文、コマンドの中身 | 字の `"` |
| 数式と行の中の図の原文 | 原文の字の `"` |

場所は、文法が `StringLit` を読むかどうかで決まる。
引数や式を中身に持つコマンドを入れ子にしても、同じ決まりを当てる。
`[strong: [link \"u\": \"v\"]]` では、`u` の前後が引用符であり、`v` の前後は字である。

ただし、空白で区切った `\"引用\"` は、地の文では文字列リテラルとして読まない。
0782 と同じく、引用符を出力に残す。

行の中の図の原文と、引数の値に書いたコマンドの中の数式でも、`\"` を `"` にする。
`caption="[math alt=\"射\": \begin{tikzcd} A \arrow[r, \"f\"] & B \end{tikzcd}]"` のラベルを読むためである。

### 引数の文字列の中の字

`\"…\"` の中では、外側の文字列リテラルのエスケープを解き、その結果を内側の文字列リテラルとしてもう一度解く。
字は左から順に、次の表の上の行から当てる。

| 書いた字 | 値 |
| --- | --- |
| `\\` と `\"` の並び（`\\\"`） | 字の `"` |
| `\\` と `\\` の並び（`\\\\`） | 字の `\` |
| `\\` と、ほかの一字か `\` と一字の組 | その一字 |
| `\"` | 文字列の終わり |
| `\` と改行（LF か CRLF） | 空白一つ |
| `\` とほかの一字 | その一字 |
| ほかの字 | その字 |

3 行めの「一字」が、`\` と改行の組のときは、空白一つとする。
値の中の `]`、`:`、`%%`、`[` は、ふつうの文字列リテラルと同じく字である。

### 閉じない引用符と diagnostic

- `\"` が値の終わりまでに閉じなければ、文字列リテラルとして読まない。
  今と同じく、引数では G01017、式では G01020 などの構文のエラーになる。
- 新しい diagnostic のコードは足さない。
- 引数と diagnostic の範囲は、原稿の中の範囲とする。
  文字列の引数の範囲は、両端の `\"` を含む。
- 数式と行の中の図の中のエラーは、その原文の範囲の中を指す。
  同じ行の前に `\"` があると、位置はその数だけ前にずれる。
  今の数式と同じである。
- G01102 の修正の候補は、`caption` の値の中では `\"` で囲む。

### LSP の改名

`caption` の値の中の改名では、名前の範囲から両端の `\"` を 2 バイトずつ除く。
新しい名前に引用符を足すときは `\"` を書き、名前の中の `"` と `\` は上の表の形で書く。

### 文書

- docs/specifications.md の、`caption` の値の `\"` を説明する文を、この ADR の表に合わせて直す（[14386 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/docs/specifications.md?plain=1#L14384-L14386)）。
- docs/markup.md の `caption` の説明に、`[math alt=\"…\": 図]` と `[link \"…\": …]` の例を足す（[443 行め](https://github.com/tett23/golem/blob/ef4aa20d2aea781ec1c8ad9087375a5d33518a92/docs/markup.md?plain=1#L443-L444)）。
- 見本は直さない。

### ステータスの記録

採択するときに、次の ADR のステータスの行の配列に、この ADR を足す。

| ADR | part | kind |
| --- | --- | --- |
| [root ADR 0782](0782-read-tikz-caption-attributes-as-caption-text.md) | 値の読み方のうち、引数と式の中の `\"`、不変条件の I3 | replace |
| [root ADR 0784](0784-write-math-with-explicit-commands.md) | 不変条件の I3 のうち、`tikz` の囲みの `caption` の値の例外 | supplement |
| [root ADR 0786](0786-place-tikz-pictures-in-lines.md) | `caption` の値の中での `alt` の引用符と図の原文 | supplement |

`by` は、どれも `docs/adr/0787-read-quoted-arguments-in-tikz-captions.md` である。
0784 の I3 は、原文 `s` の `"` を `\"` と書けば、この ADR の I3 の範囲で `caption` の値でも成り立つ。

## 実装しないこと

- `caption` のほかの属性（`alt`、`options` など）の値の読み方を変えること。
- `caption=[…]` のように引用符で囲まない値と、`@caption` の本文の読み方を変えること。
  どちらも、今の `"…"` のままで引数を書ける。
- 単引用符など、新しい引用符を足すこと。
- 数式の中で TeX の命令 `\"` を書けるようにすること。
  今と同じく、`caption` の値の中では書けない。
- LSP の補完が `caption` の値の中で足す引用符を変えること。
  今の候補の振る舞いは未確認である。
- 閉じない `\"` のための、専用のメッセージを足すこと。

## 型とデータ構造

AST、意味論 IR、CBOR、プラグインの ABI の型は変えない。
`CaptionArg` は今も、文字列の引数を持つコマンドをそのまま持てる。

文法では、パーサーの環境に「`caption` の値を読み直しているか」の真偽を一つ足す。
次の `nested _env` は、その値を返す関数である。

```text
StringLit      <- &{ not (nested _env) } '"' ('\\' ('\r\n' / .) / !["\n] !'\r\n' .)* '"'
                / &{ nested _env } '\\"' ('\\\\' NestedChar / !'\\"' NestedChar)* '\\"'
NestedChar     <- '\\' . / !["\\\n] !'\r\n' .
LineTextQuoted <- &{ not (nested _env) } StringLit &([ \t] / Nl / !.)
```

- 規則の引数ではなく環境に置くのは、式の規則が引数 `ind` を受け取らないためである。
- 真偽を立てるのは、`readCaptions` の読み直しだけとする。
  公開の `ParserOptions` には足さない。
- `Lower` は、トークンが `\` で始まれば、上の表で値と字ごとの範囲を求める。
  `:\"…\"` も同じに扱う。
- `\` と改行は、今は読み直しの前に、同じバイト数の空白へ置き換えられる。
  引数の文字列の値では、改行の種類によらず空白一つになるように、もとの原稿の字から値を作る。

## 不変条件と境界の表

- I1: この ADR の前に構文のエラーが無い `caption` の値について、AST と diagnostic は、引数の値に書いた数式の中の `\"` を除いて、この ADR の前と同じである。
- I2: 地の文とコマンドの中身の `\"` は、前後の字によらず、一つの字の `"` になる。
- I3: `\"` を含まない一行の原文 `s` について、`"` を `\"` と書いた `s` の `[math: s]` と `[math alt=\"a\": s]` は、`caption` の値の中でも、位置を除いて、`@caption` に `s` のまま書いたものと同じになる。
- I4: 改行を含まない文字列 `v` について、`v` の `"` を `\\\"`、`\` を `\\\\` と書いて `\"` で囲んだ引数の値は、`v` に等しい。
- I5: 値から作った引数、インライン、diagnostic の範囲は、`caption` の値の範囲に含まれる。
- I6: `golem fmt` は、`caption` の値の字を変えない。

| 入力（`caption` の値） | 期待 | 不変条件 |
| --- | --- | --- |
| `[math: A \cap B]` | 原文 `A \cap B` の数式。今と同じ | I1 |
| `\"引用\" の例`、`\"引用\"` | 字の `"` を残す | I1, I2 |
| `[strong: \"引用\"] と [math: \"x\"]` | 字の `"引用"` と、原文 `"x"` の数式 | I1, I2 |
| `[math alt=\"右向き\": \tikz \draw (0,0) -- (0.3,0);]` | 代替文字列が `右向き` の図 | I3, I5 |
| `[math alt=\"射\": \begin{tikzcd} A \arrow[r, \"f\"] & B \end{tikzcd}]` | ラベル `f` を持つ図 | I3 |
| `[link \"https://example.com\": 例]` | リンク | I4, I5 |
| `[link \"\": 例]` | 空の文字列の引数。評価は `@caption` と同じ | I4 |
| `[math alt=\"\\\"A\\\" と \\\\\": \tikz{}]` | 代替文字列が `"A" と \` の図 | I4 |
| `[strong: [link \"u\": \"v\"]]` | リンク先 `u`、中身は字の `"v"` | I2, I4 |
| `[note x=[math: \"q\"]: a]` | 構文木で、引数の中の数式の原文が `"q"` | I3 |
| `[= \"値\"]` | 値が `値` の式 | I4 |
| `[link \"a\` 改行 `b\": 例]` | 引数は `a b`。CRLF でも同じ | I4 の範囲の外 |
| `[link \"https: 例]` | 今と同じ範囲の G01017 が一つ | I5 |
| `[link \\\"u\\\": 例]` | G01017。`\\` は引数の始まりではない | I5 |

## 受けいれ条件

- A1: I1 から I6 のテストと、境界の表のテストが通る。
- A2: 文脈の二つの例（`[math alt=\"…\": 図]` と `[link \"…\": …]`）を持つ本が、`golem check` でエラーにならず、PDF と HTML で図とリンクになる。
- A3: `samples/math` の七つの本の `golem inspect --as ir` の出力が、この ADR の前と同じである。
- A4: LSP で、`caption` の値の中の `[style :\"旧い名\": 字]` のスタイルを改名しても、構文のエラーが出ない。
- A5: 仕様書と docs/markup.md を同じ変更で直し、ステータスの記録の表の三つの ADR がこの ADR を指し、`adr-guard check-status` が通る。

## テスト設計

テストの名前は `root ADR 0787 I1: …` の形にする。

- I1: golem-parser のテストで、「仮実装での確かめ」の断片を 4 個まで並べた値を読む。
  期待は、`StringLit` を切り替えない読み直しの結果とし、エラーの無い値だけを比べる。
- I2、I3、境界の表: golem-eval の `MathSpec` で、`@caption` に書いたものと比べる。
  [root ADR 0782](0782-read-tikz-caption-attributes-as-caption-text.md) I3 を確かめる今のテストの名前は、この ADR の I2 に付け直す。
- I4: `a`、`"`、`\`、`]`、`:`、`%`、空白からなる長さ 4 までの `v` の全部で確かめる。
- I5: 日本語の字の後ろに引数を置いた値と、閉じない値で確かめる。
- I6: golem-fmt のテストに、境界の表の値を足す。
- 文法のラベルの安全性は、今の `LabelSafetySpec` を、環境の真偽を立てた場合でも動かして確かめる。
- A2: golem-driver のテストで確かめる。
- A3: 手でコマンドを動かし、結果を PR に書く。
- A4: golem-lsp のテストで確かめる。

## トレードオフ

### この案の代償

- 同じ値の中で、`\"` の意味が場所によって変わる。
  字の `"` と引用符の見分けは、`@caption` に書くときの `\"` と `"` の見分けより難しい。
- 引数の文字列の中の `"` は `\\\"` になり、読みにくい。
  こうした本文は、`@caption` に書くほうが短い。
- 地の文の字の `\` は `\\` と書くが、引数の文字列の中では `\\\\` と書く。
- 文法の `StringLit` を読むたびに、環境を一度調べる。
  速さへの影響は未確認である。

### 比べた案

| 案 | 採らない理由 |
| --- | --- |
| (a) 読み方を変えず、`@caption` を案内する diagnostic にする | 文法を変えずに済み、書き方も一つにそろう。しかし、0786 が図を書けるとした場所に書けないままになる |
| (b) `alt='…'` のような単引用符を足す | `\` が減って読みやすい。しかし、`'` は今は語の字なので、`[x 'a']` の意味が変わる。文字列リテラルの書き方も、原稿の全体で二つになる |
| (c) 値の全体のエスケープを一段解いてから、`@caption` として読む | 決まりは最も短い。しかし、`\cap` が `cap` になり、`\` を含む 96 の値を書き換えることになる |
| (d) コマンドの引数だけで引用符とし、式の中では今のままにする | 変える範囲は狭い。しかし、式の中の文字列リテラルは書けないまま残る。同じ `StringLit` を場所で分ける規則も要る |
| (e) 引数の文字列の中のエスケープを一度だけ解く | `\` を `\\` と書ける。しかし、字の `"` を書く形が無くなる |

## 参考文献

なし
