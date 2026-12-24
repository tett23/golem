# ADR 0782: `tikz` の囲みの `caption` をキャプションの本文として読む

Status: superseded [{"part":"値の読み方のうち数式の書き方、不変条件の I2 と I6、実装しないことのうち [ の扱い","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"replace"},{"part":"値の読み方のうち、引数と式の中の `\\\"`、不変条件の I3","by":["docs/adr/0787-read-quoted-arguments-in-tikz-captions.md"],"kind":"replace"}]

## 文脈

`tikz` の囲みの開始の行に書いた `caption="…"` の中の `$…$` は、数式にならない。
書いた `$` がそのまま出力に出て、`\cap` のような TeX の命令は `\` を失う。
見本の本 [samples/math/logic の 112 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/samples/math/logic/04-sets.gm#L112) は `caption="共通部分 $A \cap B$（左）と差 $A \setminus B$（右）"` と書き、出力は「共通部分 $A cap B$（左）と差 $A setminus B$（右）」になる。

この振る舞いは、決まりの食い違いから生じている。
[root ADR 0639](0639-math-notation-ir-and-packages.md) の表は、キャプションでは `$` を数式の区切りとして読み、コマンドの文字列の引数と属性の値では字として読むと決めている。
`caption="…"` はキャプションであり、属性の値でもあるので、表のどちらの行にも当たる。
実装は属性の値の側を採っている。

しかし、書き手は `caption="…"` の中の `$…$` が数式になると考えて書いている。
見本の本には、この形で数式を書いた箇所が 142 ある。
誤りも警告も出ないので、書き手は組んだ紙面を見るまで気づかない。

そこで、この ADR は `caption` の値をキャプションの本文として読むと決める。

## 調査した事項

確かめたのは、main のコミット `f37221aad7433b93ff40e3ca79986046b1f1ae8b` のソースと、手元の `golem 0.1.0-rc4`（2026-12-23 に入れたもの）の出力である。

### 今の実装

- `tikzFigureBlock` は、`caption` の値を一つの `Text` にして図版のキャプションに入れる（[Block.hs の 3490 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/modules/golem-eval/src/Golem/Eval/File/Block.hs#L3490-L3492)）。
- 文字列リテラルの `\` は、次の一字を残して消える（[Lower.hs の 547 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/modules/golem-parser/src/Golem/Parser/Lower.hs#L547-L556)）。
  `\cap` が `cap` になるのは、このためである。
- `$…$` を数式にする処理は、段落、見出し、リスト、表などを読み、コードブロックの引数を読まない（[Parser.hs の 195 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/modules/golem-parser/src/Golem/Parser.hs#L195-L226)）。
- `tikz` の囲みは、`[syntax] math = true` のときだけ図になる（[Block.hs の 720 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/modules/golem-eval/src/Golem/Eval/File/Block.hs#L720-L724)）。
- 前の行の `@caption` は、図版のキャプションを置き換える（[Block.hs の 2238 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/modules/golem-eval/src/Golem/Eval/File/Block.hs#L2238-L2242)）。
  `@caption` と `caption="…"` の両方を書くと `@caption` の本文だけが出て、diagnostic は出ない。

`caption` の値の書き方ごとの今の出力は、次のとおりである。
プレーンテキストの出力で確かめた。

| 書き方 | 今の出力 |
| --- | --- |
| `caption="前の \"引用\" \\ 字 [strong: 太字]"` | `前の "引用" \ 字 [strong: 太字]` |
| `caption=""` | 図番号だけ |
| `caption=語` | `語` |
| `caption=[= "式の値"]` | 図番号だけ。値は消える |
| `caption=[strong: 太字]` | 図番号だけ。値は消える |
| `**[{caption: "展開"}]` | `展開` |

### `@caption` の本文の読み方

- `@caption` の本文は行の残りである。
  式文脈、インラインのコマンド、`\` のエスケープ、コメントを読み、`=` と `:` は字である（[Golem.hpeg の 737 行めから](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/modules/golem-parser/grammar/Golem.hpeg#L737-L766)）。
- 前後を空白で区切った `"…"` は文字列リテラルとして読み、引用符は出力に出ない。
- 本文のない `@caption` は G02170 である。
- 上のコミットでは、`@caption` の本文の `$…$` も数式にならない。
  こちらは [root ADR 0639](0639-math-notation-ir-and-packages.md) に反する不具合なので、この ADR とは別に直す。
  この ADR は、直した後の `@caption` を前提とする。

### 仮実装と前の決定

- [root ADR 0642](0642-tikz-drawings.md) の調査は、仮実装が囲みの引数の文字列を「`\"` のほかはエスケープを解かずに読む」と記している。
  見本の本の `caption="… $A \cap B$ …"` は、`\` を重ねずに書いてあり、この読み方と合う。
- [root ADR 0642](0642-tikz-drawings.md) は、キャプションを「ほかの図版と同じ属性で決める」と決めている。
  値の中の `$` と `\` の読み方は決めていない。

### 今ある原稿への影響

main の `.gm` にある `caption="…"` を正規表現 `caption="([^"\\]|\\.)*"` で数えた。

| 調べたもの | 件数 |
| --- | --- |
| `caption="…"` の全体 | 233 |
| `$` を含む値（48 ファイル） | 142 |
| `\` を含む値 | 96 |
| `$…$` の外に `\`、`[`、`]`、`%%`、対のない `$` のどれかを含む値 | 0 |
| `\"` か `\\` を含む値 | 0 |
| 空の値、二つ続く空白か端の空白を含む値 | 0 |
| `$…$` の中に `[` を含む値 | 1 |

最後の一つは [samples/math/elliptic/11-torus.gm の 94 行め](https://github.com/tett23/golem/blob/f37221aad7433b93ff40e3ca79986046b1f1ae8b/samples/math/elliptic/11-torus.gm#L94) の `$E[3]$` である。
段落に `$E[3]$` と書くと、`[` が G01021、`$` が G02800 になる。
同じ本の段落は `$E\lbrack 3]$` と書いている。

## 実装すること

### 値の読み方

`tikz` の囲みの `caption` の値を、`@caption` の本文と同じ規則でインラインの列にし、図版のキャプションの一つの段落にする。
数式、式文脈、インラインのコマンド、エスケープ、コメントを読み、空白の並びは一つの空白にし、端の空白は除く。
閉じない `$` の G02800 や `[` の G01021 など、diagnostic も `@caption` と同じにする。

文字列リテラルの値は、エスケープを解く前の、書いたままの字を読む。
ただし、`\` と次の一字を左から順に組にして、次のとおり扱う。

| 書いた字 | 読む字 |
| --- | --- |
| `\"` | 字の `"`。数式の中でも `"` |
| `\` と改行 | 空白 |
| ほかの `\` と一字の組 | そのまま残し、`@caption` の本文の `\` として読む |

そのため、`caption="$A \cap B$"` の `\cap` は TeX の命令になる。
数式の外の `\\`、`\$`、`\[` は、それぞれ字の `\`、`$`、`[` になる。
数式の中の `\\` は、TeX の `\\` のままである。

`@caption` の本文と違うのは引用符だけである。
値の中の `"` は、前後を空白で区切ってあっても字とし、文字列リテラルとして読まない。
今の `caption="\"引用\" の例"` の引用符を、出力から消さないためである。

### 文字列リテラルのほかの値

- 語（`caption=語`）は、文字列リテラルと同じに読む。
- 式文脈（`caption=[= 式]`）とインラインのコマンド（`caption=[strong: 太字]`）は、`@caption` の本文にそれだけを書いたのと同じに読む。
- `**[…]` で展開した `caption` の文字列は、今と同じく字として組む。
  展開した文字列は計算した値であり、`@caption [= 値]` の値の中の `$` を読まないのと同じ扱いにする。

### 空の値と `@caption` との重なり

- 読む字が空か空白だけの `caption` は、G02170 とする。
  位置は値であり、メッセージは `caption には本文を書きます` とする。
  図版は、`caption` を書かないときと同じに組む。
- `@caption` と `caption` の両方があるときは、今と同じく `@caption` の本文を使う。
  `caption` の値の diagnostic は、使わないときも出す。

### 位置

値から作るインラインと diagnostic は、原稿の中のそのインラインの範囲を指す。
`\"` から作った `"` は、`\"` の 2 バイトを指す。

### 数式の書体の検査

PDF に数式があり `[fonts.math]` が無いときの G08800 は、`caption` の数式だけを持つ本にも出す。

### 文書と見本

- 仕様書の数式の節で、`$` を数式の区切りとして読む場所に `tikz` の囲みの `caption` を足し、属性値の例外と分かるように書く。
  TikZ の図の節に、値の読み方を書く。
- docs/markup.md の TikZ の図の節に、`caption` に数式を書く例を足す。
- G02170 の説明に、`tikz` の囲みの `caption` を足す。
- samples/math/elliptic/11-torus.gm の `$E[3]$` を `$E\lbrack 3]$` に直す。
  ほかの見本は直さない。
- 採択するときに、[root ADR 0639](0639-math-notation-ir-and-packages.md) の「`$` の場所の表」と [root ADR 0642](0642-tikz-drawings.md) の「記法」のステータスの行に、この ADR を足す。

## 実装しないこと

- `alt`、`options`、`width` など、`caption` のほかの属性の値の読み方を変えること。
  `alt` は代替の文字列なので、字のままにする。
- 囲みの中身の読み方を変えること。
- `[syntax] math` が無いときの振る舞いを変えること。
  このとき `tikz` の囲みはふつうのコードブロックである。
- ほかの言語のコードブロックに `caption` の属性を足すこと。
- `@caption` と `caption` を両方書いたときの diagnostic を足すこと。
- `caption` の中の数式に限って `[` を字として読むこと。
  段落、`@caption` と違う数式の書き方を作らないためである。

## 型とデータ構造

golem-parser の AST の `ArgValue` に、読み終えた本文を持つ構築子を足す。

```haskell
data ArgValue
  = Word Text
  | StringLit Text
  | ExprArg (Located Expr)
  | CommandArg (Located Inline)
  | -- | the text of caption= of a tikz fence, read as that of @caption
    CaptionArg [Located Inline]
```

`parseAstWith` は、数式が有効のとき、言語が `tikz` のコードブロックの `caption` の値が語か文字列リテラルなら、`CaptionArg` にする。
CST は変えないので、整形（`golem fmt`）は値の字を変えない。
意味論 IR、CBOR、プラグインの ABI の型は変えない。
図版のキャプションには、すでに数式を含むインラインを置けるからである。

## 不変条件

- I1: `\`、`[`、`"`、`$`、`%%`、続く空白、端の空白を含まない空でない値 T について、`caption="T"` の意味論 IR は、範囲を除いて、この ADR の前と同じである。
- I2: `"` を含まず、空でも空白だけでもない一行の値 T で、T の中の `[` がどれも T の中で閉じるものについて、`caption="T"` のキャプションと diagnostic のコードの列は、範囲を除いて、`@caption T` のものと同じである。
- I3: 値の中の `\"` は、前後の字によらず、一つの字の `"` になる。
- I4: `alt` と `options` の値は、どの字を含んでも、この ADR の前と同じである。
- I5: 値から作ったインラインと diagnostic の範囲は、値の範囲に含まれる。
- I6: `[syntax] math` が無いとき、AST と意味論 IR はこの ADR の前と同じである。
- I7: `@caption` を付けた図版のキャプションは、`caption` の値によらず `@caption` の本文である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `caption="図の説明"` | `Text` が一つ | I1 |
| `caption="共通部分 $A \cap B$（左）"` | `Text`、原文が `A \cap B` の `Math`、`Text` | I2, I5 |
| `caption="値は \$5"` | 字の `値は $5`、diagnostic なし | I2 |
| `caption="\\"` | 字の `\` | I2 |
| `caption="閉じない $a"` | G02800 が一つ、`$` は字 | I2, I5 |
| `caption="$$"` | G02801 | I2 |
| `caption="[strong: 太字] と ]"` | 強調と、字の ` と ]` | I2 |
| `caption="$E[3]$"` | G01021 と G02800 | I2 |
| `caption="\"引用\" の例"` | 字の `"引用" の例` | I3 |
| `caption=""`、`caption=" "` | G02170 が一つ、`caption` の無い図版と同じ組み | I2 の範囲の外 |
| `alt="$x$ \cap"` | `$x$ cap` | I4 |
| `@caption 後` と `caption="前"` | `後` | I7 |

## 受けいれ条件

- A1: samples/math/logic/04-sets.gm の図 4-1 のキャプションで、`$A \cap B$` と `$A \setminus B$` が、PDF では数式として組まれ、HTML と EPUB では MathML になる。
- A2: samples/math の本を `golem check` にかけて、`caption` の値を位置とするエラーが出ない。
- A3: `caption` のほかに数式の無い本を、`[fonts.math]` なしで PDF にすると、G08800 が出る。
- A4: 仕様書、docs/markup.md、G02170 の説明を、この ADR と同じ変更で直す。

## テスト設計

テストの名前は `root ADR 0782 I1: …` の形にする。

- I1、I2、I3、I4、I7: golem-eval の `MathSpec` で、上の表の入力を評価して確かめる。
  I2 は、値の字を `a`、空白、`$`、`\`、`[`、`]`、`=`、`:` から選び、長さ 4 までの全部で `@caption` と比べる。
  I2 の条件に当たらない値と、文字列リテラルとして閉じない値は除く。
- I5: 同じ入力で、インラインと diagnostic の範囲を値の範囲と比べる。
  日本語の字の後ろに `$` を置いた入力を含める。
- I6: golem-parser のテストで、数式が無効のときの AST に `CaptionArg` が無いことを確かめる。
- 語、式文脈、インラインのコマンド、`**[…]` の値は、書き方ごとに一つのテストで確かめる。
- A1: golem-driver のテストで、`caption` に数式を持つ図を一つ持つ本を PDF と HTML と EPUB にして確かめる。
  見本の本は、手で組んで紙面を見る。
- A3: golem-driver の `MathPdfSpec` に、G08800 の一つのテストを足す。
- A2: 手で `golem check` を動かし、出力を PR に書く。

## トレードオフ

### この案の代償

- 同じ囲みの行で、`caption` と `alt` の `\` と `$` の読み方が違う。
  `alt="\cap"` は `cap` になり、`caption="$\cap$"` は数式になる。
- `caption` の値に字の `$` や `[` を書いていた原稿は、`\$` や `\[` に直す必要がある。
  main の `.gm` では、`[` の一箇所だけが当たる。

### 比べた案

| 案 | 採らない理由 |
| --- | --- |
| `caption` を字のまま残し、`$` に警告を出して `@caption` を勧める | 文字列の属性の読み方が一つにそろう利点はある。しかし、見本の 142 箇所を書き換えることになり、キャプションなのに数式を書けない場所が残る |
| `caption` の属性を廃止し、`@caption` だけにする | キャプションの書き方が一つになる利点はある。しかし、数式の無いものも含めて 233 箇所を書き換え、仕様書と docs/markup.md に載せた記法をなくすことになる |
| 文字列リテラルのエスケープを解いた後の字を読む | 文字列リテラルの規則を変えずに済む利点はある。しかし、`$A \\cap B$` と書かせることになり、`\` を含む 96 箇所は書き換えるまで直らない。段落から数式を写すたびに `\` を重ねる必要もある |

## 参考文献

なし
