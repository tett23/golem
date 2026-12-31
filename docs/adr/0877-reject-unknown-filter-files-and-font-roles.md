# ADR 0877: フィルタの `files` と、絵と顔文字のフォントの役割の、名前の誤りをエラーにする

Status: accepted-pending

## 文脈

設定や命令に書いた名前が何も指さなくても、次の二つは黙って通る。

- `manifest.toml` の `[[filters]]` の `files` に書いた、本の章でないパス。
- 顔文字の命令と `@aa` の `font` に書いた、`style.toml` に無いフォントの役割。

前の誤りではフィルタが働かず、後の誤りではほかの役割の書体で組まれる。
この ADR は、二つの名前の誤りをエラーにする。

## 調査した事項

### `files`

章 `chapters/01.gm` だけの本で、段落「印」を足す `.emet` のフィルタに、いろいろな `files` を書いた（コミット `3534e1ad8`）。
どれも終了コード 0 で、diagnostic は無かった。

| `files` | フィルタ |
| --- | --- |
| `["chapters/01.gm"]` | 働く |
| `["./chapters/01.gm"]` | 働かない |
| `["chapters/02.gm"]`（無いファイル） | 働かない |
| `["../x.gm"]`、`["chapters/*.gm"]`、`[]` | 働かない |
| `["chapters/01.gm", "chapters/03.gm"]`（03 はあるが章でない） | 01 だけ働く |

働かないのは、章のパスと `files` の字を、[そのまま比べる](https://github.com/tett23/golem/blob/112e76df6aee81514809c920aced4a8ba0ea5bc7/modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs#L79) ためである。
同じ項目の `function` は、無ければ G03002、ルートの外なら G03003 になり、フィルタの名前の誤りも G06107 か G03141 のエラーになる。
`[[filters]]` を持つリポジトリの `manifest.toml` 7 個では、`files` のパスはすべて章だった。

### フォントの役割

[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) は、顔文字などの一塊のインライン（`Unit`）と、文字で描いた絵（`TextArt`）に `font` の欄を作ったが、役割そのものが無い場合は決めていない。
`font="nosuch"` の `[kaomoji …]` と `@aa`、フィルタが作った同じ `TextArt` は、どれも終了コード 0 で、diagnostic は無かった。
同じ誤りを `[cid 1234 font="nosuch" …]` に書くと、三つの出力のどれでも G03008 のエラーになる。
関数とフィルタの出力の、文字スタイル、スウォッチ、段落スタイルの名前は、[すでに検査している](https://github.com/tett23/golem/blob/112e76df6aee81514809c920aced4a8ba0ea5bc7/modules/golem-eval/src/Golem/Eval/File/Functions.hs#L62-L75)。
フォントの役割だけが、この検査に無い。

## 比べた案

| 案 | 欠点 |
| --- | --- |
| 1. どちらもエラー | 原稿を外した後に `files` を直し忘れると、ビルドが止まる |
| 2. どちらも警告 | フィルタの掛かっていない本や、書体の違う本が、入稿用の出力になる |
| 3. `files` は警告、役割はエラー | 同じ `[[filters]]` の中で、`filter` の誤りはエラー、`files` の誤りは警告になる |

どちらも、同じ重さの名前の誤りがすでにエラーになっているので、案 1 を採る。

## 実装すること

### `files` の検査

`files` の各パスを、章のパスと同じ規則で正規化してから比べる。
正規化したパスが章でなければ、`manifest.toml` のその要素の値の始まりに、一つずつエラーを出す。

| 原因 | コード | 文言 |
| --- | --- | --- |
| プロジェクトのルートの外、絶対パス、URL | G03003 | 今の文言 |
| ファイルが無い | G03002 | `ファイルがありません: <パス>` |
| ファイルはあるが、`chapters` に無い | G03444（新しい） | `[[filters]] の files のファイルが、本の章にありません: <パス>` |

開いているシートだけを組むとき（[root ADR 0830](0830-build-only-the-open-sheet-in-the-language-server.md)）も、組む範囲ではなく、`chapters` に宣言した全体と比べる。
検査は、プラグインと `.emet` のどちらのフィルタにも当てるが、`files = []` は、指す名前が無いので誤りにしない。

### フォントの役割の検査

`Unit` と `TextArt` の `font` が、`[fonts]` に無い役割を指せば、G03008 のエラーにする。
文言は今と同じで、`cid` と同じく、出力の種類によらずに出す。
`.emet` の関数とプラグインの命令の出力では、その命令の位置に、役割の名前ごとに一つ出す。
フィルタ（プラグインのものを含む）と本のフィルタの出力では、要素ごとに、その要素の位置に出す。
`font` を省いたときの選び方は変えない。

仕様書の `[[filters]]` の説明と、フィルタの名前の検査の説明、G03002、G03003、G03008、G03444 の文書を直す。

## 実装しないこと

- `files` でワイルドカードやディレクトリを使えるようにすること。`chapters/*.gm` は G03002 になる。
- フィルタが何も書き換えなかったことを知らせること。

## 不変条件

- I1: エラーの無いビルドでは、`files` の要素のそれぞれについて、フィルタの当たる章が一つある。
- I2: `files` のパスを、同じファイルを指す別の書き方に替えても、出力は等しい。
- I3: エラーの無いビルドでは、`Unit` と `TextArt` の `font` は、`[fonts]` にある役割か、省略である。
- I4: 章だけを指す正規形の `files` と、宣言した役割だけを使う本の出力は、この ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `files = []` | diagnostic は無い | I1, I4 |
| `["./chapters/01.gm"]` | フィルタが働く | I1, I2 |
| 章、無いファイル、章でない `.gm`、`../x.gm` | 二つめから順に G03002、G03444、G03003 | I1 |
| 章の二つのうち一つだけを開いて組み、`files` はもう一方を指す | diagnostic は無い | I1 |
| `[kaomoji font="nosuch" …]` | 命令の位置に G03008 が一つ | I3 |
| フィルタが作った、`nosuch` の `TextArt` が二つ | G03008 が二つ | I3 |
| `font` を省き、`[fonts.code]` が無い `@aa` | 本文の役割で組み、G03008 は無い | I3, I4 |

## 受けいれ条件

- A1: リポジトリの見本、例、マニュアル、リファレンスの本が、新しいエラーを出さない。
- A2: `files` の誤りは、エディタでも `manifest.toml` のその値の位置に出る。

## テスト設計

- I1、I2: golem-driver のテストで、パスの書き方、ファイルの有無、章かどうかを組み合わせる。
- I3: golem-driver のテストで、関数、フィルタ、本のフィルタ、プラグインの出どころと、`Unit` と `TextArt` を組み合わせる。
- I4、A1: 今ある golden と見本のビルドで確かめる。
- A2 と、シートだけを組む場合: golem-lsp のテストで、diagnostic とその範囲を比べる。

## トレードオフ

章を `chapters` から外した本は、`files` からも外すまで組めない。
HTML だけを作る本でも、`cid` と同じく、`font` に書いた役割を `[fonts]` に宣言しなければならない。

## 参考文献

- [root ADR 0162](0162-calling-emet-functions-from-gm.md)、[root ADR 0330](0330-undeclared-plugin-and-missing-filter.md)、[root ADR 0582](0582-inline-glyph-and-font-controls.md)
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0610](0610-emet-book-filters-over-the-whole-document.md)
