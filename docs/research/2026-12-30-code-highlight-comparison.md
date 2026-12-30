# コードの色分けを替えた前後の比較（2026-12-30）

## 概要

コードの色分けを skylighting から golem-highlight に替え、前後の字句の種類を一文字ごとに比べた（[root ADR 0856](../adr/0856-colour-code-with-peg-hs-grammars.md) の A3）。
リポジトリの `.gm` のコードでは、空白を除く 84,689 字のうち 76,873 字（90.8%）の種類が変わらなかった。
変わった字の 76% は Rust にあり、文書の注釈、区切りの記号、パスの色が違う。
違いの理由は、言語ごとに下の表に書く。

## 方法

変更の前は、[`dcadec2a4`](https://github.com/tett23/golem/tree/dcadec2a448ad08a360984bcf36de21a65635907) と同じ skylighting 0.15.0.1 の字句を使った。
変更の後は、golem-highlight の `tokenize` の字句を使った。
どちらも同じコードを渡し、空白を除く一文字ごとに種類を比べた。
前後の字句をつないだ文字列は、すべての言語で同じだった。

入力は二組ある。

- **本のコード**: リポジトリの `.gm` にあるコードブロックと `@listing` のうち、第一段の言語のもの。
- **ほかのコード**: 本のコードに少ない言語を見るための、この Mac にあったファイル。golem のスクリプトとワークフロー、Python の標準ライブラリなど。

言語の仕様の節は、文法のファイル（`modules/golem-highlight/grammar/`）の注釈にある。

## 一致した字数

| 言語 | 本のコードの数 | 同じ字 / 全部の字 | ほかのコードの数 | 同じ字 / 全部の字 |
| --- | ---: | ---: | ---: | ---: |
| Haskell（Emet を含む） | 188 | 27,017 / 27,960 | | |
| TOML | 163 | 13,475 / 13,987 | | |
| シェル | 157 | 10,721 / 10,773 | 150 | 1,188,309 / 1,193,212 |
| Rust | 52 | 19,239 / 25,149 | 40 | 482,191 / 592,432 |
| TypeScript | 18 | 3,967 / 4,028 | | |
| JSON | 4 | 704 / 707 | | |
| Lua | 4 | 977 / 1,227 | | |
| TeX | 3 | 90 / 90 | | |
| Markdown | 3 | 123 / 189 | 54 | 391,659 / 430,374 |
| YAML | 2 | 503 / 503 | 19 | 216,979 / 221,924 |
| 差分 | 1 | 57 / 76 | | |
| JavaScript | | | 60 | 213,654 / 219,206 |
| Python | | | 17 | 465,111 / 639,772 |

C、C++、C#、CSS、Go、HTML、Java、Kotlin、PHP、PowerShell、Ruby、SQL、XML は、本のコードに無い。

## 本のコードの違い

### Haskell

Emet のコードも `haskell` と書いてあるので、この組に入る。

| 前の種類 | 後の種類 | 字数 | 例 | 理由 |
| --- | --- | ---: | --- | --- |
| data-type、function、operator | 色なし | 624 | `String.fromInt`、`List.map` | 修飾された名前は一つの字句であり、変数の名前である（Haskell 2010 の 2.4）。前は `String` を型、`.` を演算子と見ていた |
| 色なし、operator | other | 261 | `import std::Text` | `::` の前の名前を、型を宣言した名前と見る（4.4.1）。`import std::` は Emet の構文で、Haskell には無い |
| function | other | 12 | `lookup :: …` | 型を宣言した名前は、Prelude の関数と同じ名前でも宣言した名前とする（4.4.1） |
| 色なし、operator | string | 24 | `"functions/numbers.emet"` | `import` の行の文字列も文字列とする（2.6） |
| string | special-char | 6 | `\t` | 文字列の中のエスケープ（2.6） |
| 色なし | function | 6 | `filter` | `pub filter` は Emet の構文であり、Haskell では Prelude の関数の名前（9 章） |
| char | 色なし、dec-val、operator | 10 | `'\u{3042}'` | Haskell の文字のリテラルに `\u{…}` は無い（2.6）。Emet の構文である |

### TOML

| 前の種類 | 後の種類 | 字数 | 例 | 理由 |
| --- | --- | ---: | --- | --- |
| operator | 色なし | 341 | `[`、`,`、`}` | 配列とインライン表の区切りであり、演算子ではない（TOML 1.1.0 の Array、Inline Table） |
| data-type、error | 色なし | 161 | `%% ^^^^` | TOML ではないコードに `toml` と書いてある例。文法に合わない字は色なしにする |
| string | verbatim-string | 10 | `'[0-9]+'` | リテラル文字列はエスケープを読まない（String） |

### Rust

| 前の種類 | 後の種類 | 字数 | 例 | 理由 |
| --- | --- | ---: | --- | --- |
| comment | documentation | 2,442 | `/// …` | 文書の注釈は注釈と別の字句である（The Rust Reference の Comments） |
| operator | 色なし | 1,504 | `{`、`,`、`;` | 区切りと句読点であり、演算子ではない（Operators and punctuation、Delimiters） |
| preprocessor | 色なし、operator、data-type、keyword、built-in | 1,311 | `std::fs`、`Vec`、`crate` | `use` の行も、ほかの行と同じ字句に分ける（Paths、Keywords）。前は行の全体をプリプロセッサと見ていた |
| string | verbatim-string | 386 | `r#"…"#` | 生の文字列（Raw string literals） |
| built-in、色なし、operator | attribute | 204 | `#[derive(Debug)]` | 属性は括弧の中まで属性とする（Attributes） |
| built-in、constant、keyword | 色なし | 42 | `UNIX_EPOCH`、`Read` | 前置きの名前（`std::prelude`）に無い名前は、字句だけでは決まらない |
| dec-val | base-n | 21 | `0x2545_f491` | 下線を含む十六進の数（Integer literals） |

### Lua

| 前の種類 | 後の種類 | 字数 | 例 | 理由 |
| --- | --- | ---: | --- | --- |
| 色なし | variable | 124 | `vim.api.nvim_create_autocmd` | `.` の後の名前は表の欄である（Lua 5.4 の 3.2） |
| operator | 色なし | 117 | `{`、`,` | 表と引数の区切りであり、演算子ではない（3.4） |
| keyword | control-flow | 9 | `end` | `end` は、それが閉じる `if` や `for` と同じ種類にする |

### シェル

| 前の種類 | 後の種類 | 字数 | 例 | 理由 |
| --- | --- | ---: | --- | --- |
| data-type | special-char | 23 | `\"` | 引用のエスケープ（POSIX.1-2024 XCU 2.2.1） |
| function | extension | 8 | `git`、`tar` | シェルの外の命令（XCU 2.9.1） |
| extension、attribute | 色なし | 8 | `8.75s`、` - ` | 命令の位置に無い語（XCU 2.10） |
| error | keyword、extension | 5 | `(`、`}`、`in` | 文法に合う語であり、誤りではない（XCU 2.4、2.9.4） |
| preprocessor | special-string | 7 | `[optimized]` | パス名の展開の角括弧の式（XCU 2.14） |
| 色なし | variable | 1 | `t` | `read` などに渡す変数の名前（XCU 3） |

### そのほか

| 言語 | 前の種類 | 後の種類 | 字数 | 例 | 理由 |
| --- | --- | --- | ---: | --- | --- |
| TypeScript | keyword | operator | 26 | `=>` | 句読点の字句である（ECMA-262 の 12.8） |
| TypeScript | keyword、色なし、data-type | constant | 22 | `true`、`null` | 値のリテラル（ECMA-262 の 12.9.1、12.9.2） |
| TypeScript | 色なし | built-in | 10 | `Capitalize` | 組み込みの型（Handbook の Utility Types） |
| TypeScript | constant | attribute、色なし | 3 | `Math.PI`、`E` | 大文字だけの名前を、定数と決めない。`.` の後ならプロパティの名前とする（13.3） |
| JSON | error | 色なし | 3 | `...` | 省略を示す点。文法に合わない字は色なしにする |
| Markdown | comment | other、色なし | 59 | `Status: superseded [{"part":…}]` | 注釈ではない。角括弧の中は参照のリンクの形なので other、残りは段落の文である（CommonMark 0.31.2 の 6.3、4.8） |
| Markdown | annotation | 色なし | 7 | `Status:` | 段落の中の語（4.8） |
| 差分 | keyword | data-type | 19 | `--- a/chapters/01.gm` | unified の形の前のファイルの見出し（GNU diffutils の Detailed Unified） |

## ほかのコードの違い

本のコードに少ない言語では、違いの多くを次の組が占めた。

| 言語 | 前の種類 | 後の種類 | 字数 | 理由 |
| --- | --- | --- | ---: | --- |
| Python | comment | documentation | 138,095 | 文書の文字列（Language Reference の 3.2、8.7） |
| Python | variable | 色なし | 10,144 | `self` は予約語ではなく、普通の引数の名前（Language Reference の 2.3） |
| Python | variable | constant | 7,238 | `None`、`True`（Library の Built-in Constants） |
| Python | preprocessor | built-in | 6,795 | 組み込みの例外（Library の Built-in Exceptions） |
| Markdown | other、data-type、operator、色なし | information | 17,552 | 同じ場所と箇条書きの中のコードスパン（CommonMark の 6.1） |
| Markdown | other | 色なし | 9,742 | コードブロックの後にある箇条書きの文。普通の段落の文である（5.2、4.8） |
| JavaScript | keyword | operator | 1,588 | `=>`（ECMA-262 の 12.8） |
| JavaScript | special-char | special-string | 1,382 | 正規表現の中（12.9.5） |
| JavaScript | built-in | 色なし | 1,371 | `process`、`Buffer` は Node.js の名前であり、言語の名前ではない |
| YAML | comment ほか | attribute | 4,028 | ブロックスカラーの中は、`#` や引用符も含めて値である（YAML 1.2.2 の 8.1） |
| YAML | char | constant | 917 | `true`、`false`（10.2.1.2） |
| シェル | 色なし | variable | 1,256 | `for` や `read` の変数の名前（XCU 2.9.4、3） |

YAML と Markdown の前後を並べると、次のようになる。
色はこの図のために付けたもので、黄色の地は種類の変わった字を示す。

![YAML と Markdown の色分けの前後](2026-12-30-code-highlight-comparison/yaml-markdown.png)

## 三つの本の組み直し

`[code.colors]` に色のあるリファレンス、『Emet プログラミング入門』、スライドを、前後の `golem` で組んで比べた（A2、A4、A6）。
前は [`1d6056a27`](https://github.com/tett23/golem/tree/1d6056a27) を、後はその上に golem-highlight を載せたものを、どちらも同じ設定で macOS（Apple シリコン）でビルドした。

リファレンスだけは、そのままでは色分けの警告が出た。
`csv`、`emet`、`golem`、`tsv` の色分けが無いためである。
この四つを `plain-languages` に足すと、三つの本とも色分けの警告は出ない。

折り返しとページの割り付けは、どの本でも変わらない。
PDF の二つの本では、描く字形とその位置、ページごとの原稿の位置（`pages.json`）、折り返しの通知が、前後で同じだった。
リファレンスの HTML では、`span` のタグを除いた中身が、66 のファイルのすべてで同じだった。

| 本 | 見た目の変わったページ | 命令数の前（10 億） | 命令数の後（10 億） | 増減 |
| --- | --- | ---: | ---: | ---: |
| リファレンス（HTML） | 66 ファイルのうち 30 | 9.24 | 5.48 | −41% |
| 『Emet プログラミング入門』（PDF） | 257 ページのうち 26 | 72.44 | 66.12 | −9% |
| スライド（PDF） | 33 ページのうち 1 | 8.86 | 5.69 | −36% |

命令数は、`/usr/bin/time -l` の `instructions retired` を 3 回ずつ測った中央値である。
変わったページの違いは色だけで、理由は「本のコードの違い」の表にある。
たとえば『Emet プログラミング入門』では、`String.fromInt` の `String` が型の色から本文の色になり、スライドでは TOML の角括弧が本文の色になった。

`[code.colors]` の無いマニュアルの PDF は、前後でバイト単位で同じだった（I6）。
