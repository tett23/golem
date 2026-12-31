# extensions

このディレクトリは、Golem の見本の Emet の関数、Emet のフィルタ、Rust で書いたプラグイン、コードの色分けの文法を、一か所にまとめて置く（[root ADR 0604](../docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)、[root ADR 0887](../docs/adr/0887-share-colouring-grammars-in-extensions.md)）。
英語の同じ文書は [README.en.md](./README.en.md) にある。

## このディレクトリについて

ここの見本は、Golem に組み込まれていない。
利用者が、必要な見本を選んで、自分のプロジェクトに足す。
Golem の本体の命令と文法は、見本が無くても変わらない。

見本には、Emet の関数、プラグイン、コードの色分けの文法の三種類がある。
Emet の関数（拡張子 `.emet`）は、出版社や編集部で本を作る人と組版のオペレーターが、自分たちの本のために書くものである（使い手のマニュアルの付録 J「関数を書く言語 Emet」）。
関数には配布の仕組みが無いので、使うときはファイルをプロジェクトに写す。
一方、プラグイン（拡張子 `.wasm`）は、プログラムを書く技術者が作り、ほかの人に配って使ってもらうものである。
プラグインは、`manifest.toml` で URL かパスを宣言して読み込む（使い手のマニュアルの第 10 章「プラグイン」）。
色分けの文法（拡張子 `.hpeg`）は、Golem に色分けの無い言語のコードブロックに色を付けるもので、ファイルをプロジェクトに写して使う（[root ADR 0887](../docs/adr/0887-share-colouring-grammars-in-extensions.md)）。

Emet は、Golem の 1.x のあいだ実験的な機能である。
二つ目の数が上がったバージョンで、ここの関数が動かなくなることがある。

ディレクトリの中は、次のように並ぶ。

- 直下に、すべての Emet の見本（`.emet`）と、作ったプラグイン（`<名前>.wasm`）を置く。
- Rust のプラグインのクレート、共有のクレート `ruby-common`、プラグインを書く補助のクレート `golem-plugin-sdk` は、`<名前>/` のディレクトリに置く。
- 色分けの文法は `grammars/` に、そのテストの見本は `grammars/test/` に置く。
- Cargo のワークスペースの `Cargo.toml`、`Cargo.lock`、`rust-toolchain.toml`、プラグインを作るスクリプト `build.sh`、`rustc-wrapper.sh`、`rustc-wrapper-test.sh`、絵文字の短縮名の表を作るスクリプト `gen-emoji-names.sh` は直下に置く。
- ライセンス文は、見本ごとのファイル名で直下に置く（`gemoji-LICENSE`）。

本を作る見本のプロジェクトは、[`samples/emet-generative-art/`](../samples/emet-generative-art/) にある。
Emet の関数で描いた図を使う本で、関数をプロジェクトの中に置く例になる。

## 見本の一覧

### Emet の関数

原稿から命令として呼ぶ関数である。
どの関数も、ファイルの読み込み（`<file …>`）とドライバの作用を使わないので、`manifest.toml` の `[functions.requires]` は要らない。
ライセンスは、どれもリポジトリのコードと同じ [MIT License](../LICENSE) である。

| ファイル | 何ができるか | 原稿での書き方の例 | 必要な設定 |
| --- | --- | --- | --- |
| `kaomoji.emet` | 顔文字を一塊のインラインにする `kaomoji`。塊の中では行を分けない | `` [kaomoji: (´・ω・`)] `` | `@import functions/kaomoji.emet { kaomoji }` |
| `aa.emet` | 本体の行を、文字で描いた絵（AA）にする `aa`。絵は折り返さず、収まらなければ縮める | `@aa alt="こちらを見る猫"` と本体 | `@import functions/aa.emet { aa }` |
| `emoji.emet` | `:tada:` のような短縮名を絵文字に置き換える `emoji` | `[emoji: 完成しました :tada:]` | `@import functions/emoji.emet { emoji }`。`emoji-names.emet` も写す |
| `emoji-names.emet` | `emoji` が引く短縮名と絵文字の表。`gen-emoji-names.sh` で作る | 原稿からは呼ばない | `emoji.emet` と一緒に写す。表は gemoji の MIT License（`gemoji-LICENSE`） |
| `kunoji.emet` | くの字点の二字を返す `kunoji`。引数が無ければ `〳〵`、`voiced` なら濁点の付いた `〴〵` | `いよいよ[kunoji]`、`さまざま[kunoji voiced]` | `@import functions/kunoji.emet { kunoji }` |
| `numbers.emet` | `commas`（3 桁ごとのカンマ）、`withUnits`（「1億2345万6789」の書き方）、`yen`（金額）。ほかのファイルが使う `kanji`（位取りの漢数字） | `[numbers.yen 1980]` | `@import functions/numbers.emet * as numbers` |
| `dates.emet` | `wareki`（和暦）、`year-both`（「2026（令和8）年」）、`isoDate`（ISO 8601 の日付を「2026年11月8日」に）、`isoWareki`（ISO 8601 の日付を和暦に） | `[dates.wareki 2026]` | `@import functions/dates.emet * as dates`。`numbers.emet` も写す |
| `colophon.emet` | `isbn`（検査数字を計算し、確かめる ISBN）、`price`（「定価1,980円（本体1,800円＋税10%）」）、`edition`（「初版第3刷」）、`issued`（発行の行）、`printings`（刷の履歴の段落） | `[colophon.price 1800]` | `@import functions/colophon.emet * as colophon`。`numbers.emet` と `dates.emet` も写す |
| `text.emet` | `zenkaku`（半角の英数字を全角に）、`mama`（「ママ」のルビ）、`epigraph`（題辞の段落） | `[text.mama: 云う]` | `@import functions/text.emet * as text`。`epigraph` には `style.toml` の段落スタイルが要る（下の「使い方」） |

`numbers.emet`、`dates.emet`、`colophon.emet`、`text.emet` の各関数の使い方と結果の例は、ファイルの中の関数の前のコメントにある。
`kaomoji`、`aa`、`emoji`、`kunoji` の引数と振る舞いは、仕様書の「[一塊のインラインと文字で描いた絵](../docs/specifications.md#一塊のインラインと文字で描いた絵)」と「[extensions の関数](../docs/specifications.md#extensions-の関数)」の節にある。
数を漢数字で組む命令は見本のプラグイン `kansuji` に、初出の語にルビを振るフィルタは `first-ruby` にあるので、関数の見本には置かない。

### Emet のフィルタ

原稿を評価した後の文書の地の文を書き換えるフィルタである。
`auto-tcy-digits.emet` のほかの三つは糖衣構文を足すフィルタで、Golem の本体の文法は、これらの記法を知らない。
ライセンスは、どれも [MIT License](../LICENSE) である。

| ファイル | 何ができるか | 原稿での書き方の例 | 書き換えずに残し、警告を出すもの |
| --- | --- | --- | --- |
| `number-sugar.emet` | `number-sugar`。`##N##` を `[number-text N]` の、`##N:S##` を `[number-text N style=S]` の呼び出しにする。`S` は英小文字で始まり、英小文字、数字、`-` が続く名前。知らない表記名（G02162）と範囲を超える数（G02091）は `number-text` のエラーになる | `令和##6##年` | `##` の直後に数字が続くのに、数か表記名の形が合わないもの（G02350） |
| `ruby-sugar.emet` | `ruby-sugar`。`親文字((よみ))` をルビにする。親文字は `((` の直前に続く漢字の連なりのうち最も長いもの | `東京((とうきょう))` | 直前に漢字が無いもの、読みが空のもの（G02351） |
| `emoji-sugar.emet` | `emoji-sugar`。地の文の `:名前:` を `emoji` と同じく絵文字にする。`emoji.emet` と `emoji-names.emet` を使う | `完成しました :tada:` | 表に無い名前（G02348） |
| `auto-tcy-digits.emet` | `auto-tcy-digits`。縦組みの書式を含まない段落で、独立した半角数字二桁を縦中横にする。横組みでは何もしない | `第12回、09巻` | なし |

フィルタを使うには、`manifest.toml` の `[[filters]]` に、ファイル、フィルタの名前、当てる原稿を書く（下の「使い方」）。

### プラグイン

Rust で書いたプラグインで、作った `.wasm` を直下に置く。
Golem のリリースにも、同じ `.wasm` が添えてある。
ライセンスは、どれも [MIT License](../LICENSE) である。
`.wasm` に入る crates.io のクレートと Rust の標準ライブラリの著作権の表示とライセンスの文書は、[`licenses/plugins/`](../licenses/plugins/) にあり、リリースには `golem-plugins-licenses-<タグ>.tar.gz` として添える。
`.wasm` をほかの人に配るときは、これらも一緒に配る。

| ファイル | 何ができるか | 原稿での書き方の例 | 必要な設定 |
| --- | --- | --- | --- |
| `kansuji.wasm` | `number-text` を置き換え、縦組みの本の数を漢数字で組む。小数と分数も書ける | `[number-text 123]` | `overrides = ["number-text"]` |
| `tsv-table.wasm` | ブロックコマンド `@tsv-table`。データで渡した TSV を `@table` と同じ表にする | `@tsv-table sales align=left,right` | `data = { sales = "data/sales.tsv" }` |
| `glossary.wasm` | `[term: 語]` の語を、TSV から引いた読みと定義とともに、用語集のチャネル `glossary` に送る | `[term: 組版]` と `@channel glossary` | `data = { terms = "data/terms.tsv" }` |
| `auto-tcy.wasm` | フィルタ `auto-tcy`。縦組みの地の文の 2 桁の数字と `!?` などを縦中横にする | `第12回!?` | `[[filters]]` の `plugin` と `filter`。`data = { config = "auto-tcy.conf" }` は省ける |
| `first-ruby.wasm` | フィルタ `first-ruby`。`words` の語の、ファイルごとの最初の出現にだけルビを振る | 地の文の語 | `[[filters]]` と `data = { words = "data/words.tsv" }` |
| `sou-ruby.wasm` | フィルタ `sou-ruby`。本文の漢字にすべてルビを振る（総ルビ）。読みは `words` と Lindera の辞書で引く | 地の文の漢字 | `[[filters]]` と、`words` と辞書の `data`。辞書は使う人が用意する |
| `lookup.wasm` | `[lookup: キー]` で、データ `table` の TSV（キー、タブ、値の行）からキーの値を返す | `[lookup: 組版]` | `data = { table = "data/words.tsv" }` |
| `bar-chart.wasm` | ブロックコマンド `@bar-chart`。TSV の一つの列の 0 以上の整数を、SVG の棒グラフの図版にする | `@bar-chart sales column=2 alt="売上"` | `data = { sales = "data/sales.tsv" }` |
| `dollar-math.wasm` | 数式を `$…$` と `$$…$$` で書けるようにする | `半開区間 $[0,1)$` | `[plugins.dollar-math]` だけ |

各プラグインの引数、データの形、出す diagnostic は、仕様書の「[見本のプラグイン](../docs/specifications.md#見本のプラグイン)」の節と、使い手のマニュアルの第 10 章にある。

### 色分けの文法

Golem に組み込んでいない言語の文法である。
ライセンスは、どれも [MIT License](../LICENSE) である。
Golem のリリースのアーカイブの `share/golem/grammars/` にも、同じファイルとライセンス文が入っている。

| ファイル | 言語 | もとにした文書 |
| --- | --- | --- |
| `grammars/nim.hpeg` | Nim | [Nim Manual](https://nim-lang.org/docs/manual.html) 2.4.4 の字句の章 |

## 使い方

### Emet の関数とフィルタを使う

使う `.emet` を、プロジェクトのフォルダの直下の `functions/` に写す。
`import` のパスは、`import` を書いたファイルのあるフォルダからの相対パスで、ファイルどうしは `./numbers.emet` のように互いを指す。
そのため、一緒に使うファイルを同じフォルダに置けば、どのフォルダでも `import` の行を書き換えずに使える。
`import` されているファイル（`emoji-names.emet`、`numbers.emet`、`dates.emet`、`emoji.emet`）は、使うファイルと一緒に写す。

原稿からは `@import` で取り込む。
次の原稿は、名前空間なしで取り込む例である。

```text
@import functions/kaomoji.emet { kaomoji }
@import functions/aa.emet { aa }
@import functions/emoji.emet { emoji }
@import functions/kunoji.emet { kunoji }

[kaomoji: (´・ω・`)]
[kaomoji vertical=upright alt="喜ぶ顔": ヽ(°∀°)ノ]
[emoji: 完成しました :tada:]
いよいよ[kunoji]、さまざま[kunoji voiced]

@aa alt="こちらを見る猫"
:::
　　∧＿∧
　 （　´∀｀）
:::
```

`aa` は、本体の段落を強制改行で分けた行と、本体のコードブロックの行を、絵の行にする。
改行の様式の原稿では、本体の一行が一つの段落なので、一行が絵の一行になる。
空の行を残すときと、空行の様式の原稿では、本体をコードブロック（```）で書く。

名前空間を付けて取り込むときは、`as` の後の名前を前に付けて呼ぶ。
次の原稿は、空行で段落を区切るプロジェクト（`paragraph-separator = "blank-line"`）のものである。

```text
@import functions/colophon.emet * as colophon

[colophon.issued "2026-11-08"]

[colophon.isbn 978-4-00-310101]

[colophon.price 1800]
```

三つの段落は、次のように組まれる（どれも `colophon.emet` の例にある）。

```text
2026年11月8日　初版第1刷発行

ISBN978-4-00-310101-8

定価1,980円（本体1,800円＋税10%）
```

`text.emet` の `epigraph` は、段落スタイル `epigraph` と `epigraph-source` を使うので、`style.toml` に二つを定義する。

```toml
[paragraph-styles.epigraph]
indent = "2zw"

[paragraph-styles.epigraph-source]
align = "right"
```

フィルタは、`.emet` を `functions/` に写したうえで、`manifest.toml` の `[[filters]]` に、当てる原稿と一緒に書く。
二つ以上書くと、書いた順に当てる。
`emoji-sugar.emet` は `emoji.emet` を `import` するので、`emoji.emet` と `emoji-names.emet` も一緒に写す。

```toml
[[filters]]
function = "functions/number-sugar.emet"
filter = "number-sugar"
files = ["chapters/01.gm"]

[[filters]]
function = "functions/ruby-sugar.emet"
filter = "ruby-sugar"
files = ["chapters/01.gm"]

[[filters]]
function = "functions/emoji-sugar.emet"
filter = "emoji-sugar"
files = ["chapters/01.gm"]
```

フィルタには、次の限りがある。

- 書き換えるのは地の文で、文字スタイルの中の地の文も書き換える。ただし、`[code: …]` と `[style code: …]` の中と、ルビ、縦中横、コードブロックの中は書き換えない。
- 一つの記法は、一つの文字列の中で閉じていなければならない。記法の途中に命令があると、書き換えない。
- パーサーが先に読む記号（`[`、`]`、`@`、`%`、`\` など）を使う記法は作れない。
- `golem fmt` と LSP は、フィルタの記法を知らない。
- `number-sugar` は、`Inline.call` で `number-text` を呼ぶので、Emet の要求 `command` を持ち、wasm のプラグインとしてはそのまま配れない。

書き換えた段落、見出し、注は、元のラベルと原稿の位置を受け継ぐので、ラベルへの参照はそのまま元のノードを指す。
警告とエラーの位置は、その記法を書いた範囲である。
`number-sugar` の数は `[number-text]` の命令と同じく名前解決を通るので、`number-text` を上書きしたプラグインや `@import` の関数が当たる。

写したファイルには、[MIT License](../LICENSE) の条件により、著作権の表示と許諾の文（[`LICENSE`](../LICENSE)）を添える。
マニュアルの原稿（`manual/`）は CC0 1.0 だが、ここの関数はプロジェクトに写して動かすプログラムなので、コードと同じ扱いにした。

### プラグインを使う

プラグインの `.wasm` は、二通りに指定できる。
一つは、Golem のリリースに添えた `.wasm` を、`manifest.toml` の `url` で指定する方法である。
`golem plugin lock` が `plugins.lock` に SHA-256 を書き、`golem plugin fetch` がキャッシュに置く。

```toml
[plugins.kansuji]
url = "https://github.com/tett23/golem/releases/download/<版>/kansuji.wasm"
overrides = ["number-text"]
```

もう一つは、`.wasm` をプロジェクトの中に写し、`path` で指定する方法である。
この方法では、`plugins.lock` もキャッシュも要らない。

```toml
[plugins.kansuji]
path = "plugins/kansuji.wasm"
overrides = ["number-text"]
```

フィルタのプラグインは、加えて `[[filters]]` に `plugin` と `filter` を書く。

```toml
[[filters]]
plugin = "auto-tcy"
filter = "auto-tcy"
files = ["chapters/01.gm"]
```

### 数式の区切りを使う

`dollar-math.wasm` は、`[plugins]` に書くだけで働く。
`[[filters]]` は要らない。

```toml
[plugins.dollar-math]
path = "plugins/dollar-math.wasm"
```

原稿では、行の中の数式を `$…$`、独立した行の数式を `$$…$$` で書ける。

```text
半開区間 $[0,1)$ の長さは $1$ で、値段は \$5 である。

$$
\int_0^1 f(x)\,dx
$$
```

この拡張を使う本では、地の文の字の `$` を `\$` と書く。
`値は $5 と $6` と書くと、二つの金額の間を数式として読む。
コードの中の `$` は、そのまま書ける。
`math` と `tikz` の囲みには、この拡張を使う本でも `@math` を前に置く。

### 色分けの文法を使う

1. 使っている golem と同じ版の文法を、プロジェクトに写す。アーカイブの `share/golem/grammars/` か、GitHub の同じタグの `extensions/grammars/` から取る。
2. `style.toml` の `[code.grammars]` に、コードブロックに書く言語の名前と、写したファイルのパスを書く。

```toml
[code.grammars]
nim = "grammars/nim.hpeg"
```

色は、ほかの言語と同じく `[code.colors]` で決める。
golem を別の版に替えて、文法が読めないというエラー（G03447）が出たら、その版の文法に写し替える。
プロジェクトを人に渡すときは、文法のライセンス文（[LICENSE](../LICENSE)）も一緒に入れる。

## 自分で作るときの案内

### Emet のインラインとブロックの命令

原稿から呼ぶ関数は、シグネチャの `pub` の後ろに、インラインの命令なら `inline`、ブロックの命令なら `block` を書く。
引数の種類（位置引数、可変長引数 `Varargs`、キーワード引数、散文スロット、本体）は、シグネチャの型から決まる。

```haskell
import Golem.Inline
import Golem.Block

-- 散文スロットの中身を【】で囲む
pub inline boxed :: Inlines -> Inlines
boxed xs = Inline.text "【" ++ xs ++ Inline.text "】"

-- 確かめる項目の一覧
pub block checklist :: Varargs String -> Blocks
checklist items = Block.bullets (List.map item items)

item :: String -> Blocks
item s = Block.paragraph (Inline.text ("□ " ++ s))
```

`Inline`、`Block`、`Inlines`、`Blocks` のような Golem に固有の名前は、Golem のライブラリにあり、`import Golem.Inline` のような行で取り込んだときにだけ使える。
取り込みの行はファイルの頭に書くのが慣例である（[root ADR 0616](../docs/adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
取り込まずに使うと E02110 になる。

詳しい書き方は、使い手のマニュアルの第 11 章「Emet 入門」と付録 J「関数を書く言語 Emet」にある。
言語の規則は、[docs/golem-emet/specifications.md](../docs/golem-emet/specifications.md) にある。
`kunoji.emet` は、位置引数を `Varargs String` で受け取る短い例である。

### Emet のフィルタ

フィルタは、シグネチャに `pub filter` と書き、当てた原稿のファイル一つを評価した後の文書（`Blocks`）を受け取り、書き換えた文書を返す関数である。
書き方は、使い手のマニュアルの第 11 章の「糖衣構文を足す」の節にある。
`number-sugar.emet`、`ruby-sugar.emet`、`emoji-sugar.emet` は、地の文の文字列から記法を探して置き換える例である。

### Rust と SDK でプラグインを作る

Rust では、補助のクレート `golem-plugin-sdk` でプラグインを書く。
`golem-plugin-sdk` は、CBOR の読み書き、意味論 IR の型、要求と応答の型、関数を公開するマクロ `export_plugin!` を持ち、ほかのクレートに依存しない。
見本のプラグインを足す手順は、次のとおりである。

1. `extensions/<名前>/` にクレートを作り、`Cargo.toml` の `crate-type` に `"cdylib"` を書く。パッケージの名前は、ディレクトリの名前と同じにする。
2. `extensions/Cargo.toml` の `members` にディレクトリの名前を加える。
3. `sh extensions/build.sh` で `extensions/<名前>.wasm` を作り、`Cargo.lock` と一緒にコミットする。
4. 依存（`Cargo.lock`）かツールチェーンの版を変えたら、`sh scripts/plugin-licenses.sh` で `licenses/plugins/` を作り直し、一緒にコミットする。

プラグインの呼び出し規約、CBOR の形、作り方と確かめ方は、開発者のマニュアルの第 5 章「プラグインを書く」にある。
使い方は、使い手のマニュアルの第 10 章「プラグイン」にある。

### 見本の関数のテスト

`numbers.emet`、`dates.emet`、`colophon.emet`、`text.emet` の関数の前のコメントの `-- >>> ` の行が呼び出しの例で、その後ろのコメントの行が、その例を組んだプレーンテキストである。
golem-driver のテスト（[`modules/golem-driver/test/FunctionLibrarySpec.hs`](../modules/golem-driver/test/FunctionLibrarySpec.hs)）は、例を一つずつ章にして組み、プレーンテキストが例のとおりになることを確かめる。
原稿から呼べる関数（`pub inline`、`pub block`、`pub fn`）には、例が一つ以上なければならない。
ほかに、どのファイルも `golem fmt` の整形のとおりであること、`golem lint` が何も報告しないことも確かめる。

```sh
cabal test golem-driver:test:golem-driver-cli-test --test-option=-p --test-option='/functions of the repository/'
```

ほかの見本は、それぞれ golem-driver のテストが確かめる（`KaomojiAaEmojiSpec.hs`、`SugarFiltersSpec.hs`、`KunojiSpec.hs`、`PluginsSpec.hs`）。

### 色分けの文法を書く

足りない言語の文法は、プルリクエストで寄せられる。
書き方は、仕様書の「[足した言語の色分け](../docs/specifications.md#足した言語の色分け)」の節にある。

1. `extensions/grammars/<名前>.hpeg` に文法を書く。`<名前>` は、「[資料の一覧](../docs/research/highlight-language-sources.md)」にある名前とする。初めの三行には、次のコメントを書く。

   ```text
   # SPDX-License-Identifier: MIT
   # Copyright (c) <年> <書いた人>
   # Source: <公式の文書の名前、版、URL>
   ```

2. `extensions/grammars/test/<名前>.txt` に見本のコードを、`extensions/grammars/test/<名前>.tokens` にその字句を書く。`.tokens` には、一つの字句を一行として、種類、タブ、文字を書く。種類の無い字句は種類を `-` とし、見本の一行が終わるごとに空の行を置く。`.tokens` を空のファイルにしてテストを走らせると、実際の字句がこの形で出る。一つずつ確かめてから写し、各行の頭に付いた字下げを除き、落ちた終わりの空の行を足す。
3. この文書と `README.en.md` の表に足す。
4. 下のテストを走らせる。

```sh
cabal test golem-highlight:test:golem-highlight-extensions-test
sh scripts/ci/grammar-headers.sh extensions/grammars/*.hpeg
```

文法は、その言語の公式の仕様と文書だけから書く（[root ADR 0856](../docs/adr/0856-colour-code-with-peg-hs-grammars.md)）。
ほかの道具の色分けの定義や文法は、ライセンスを問わず、見ることも写すこともしない。
プルリクエストには、参照した文書の一覧と、ほかの道具の定義を見ていないことを書く。
これを言えない文法は受け入れない。

## 作り直し

### 短縮名の表を作り直す

表は、GitHub の [gemoji](https://github.com/github/gemoji) の `db/emoji.json` から作る。
今の表は、コミット fadaeaf1f1a9be82b321316a6c5502e43138b2f6 の `db/emoji.json` から作った。
作り直しには、`jq` と GitHub CLI（`gh`）を使う。

1. 使うコミットの `db/emoji.json` と `LICENSE` を取得する。

   ```sh
   commit=fadaeaf1f1a9be82b321316a6c5502e43138b2f6
   gh api -H "Accept: application/vnd.github.raw" "repos/github/gemoji/contents/db/emoji.json?ref=$commit" > /tmp/emoji.json
   gh api -H "Accept: application/vnd.github.raw" "repos/github/gemoji/contents/LICENSE?ref=$commit" > extensions/gemoji-LICENSE
   ```

2. コミットを変えたときは、`gen-emoji-names.sh` の `COMMIT` の値と、この文書のコミットを同じ値に直す。
3. 表を書き出す。

   ```sh
   sh extensions/gen-emoji-names.sh /tmp/emoji.json > extensions/emoji-names.emet
   ```

スクリプトは、別名に英小文字、数字、`_`、`+`、`-` のほかの字があるとき、同じ別名が二つあるとき、絵文字の文字列に `"` か `\` があるときに、標準エラー出力に理由を書いて、終了コード 1 で終わる。

### プラグインの .wasm を作り直す

`.wasm` は、`rust-toolchain.toml` で固定した版のツールチェーンで作る。
rustup があれば、最初の `cargo` の実行で、その版と `wasm32-unknown-unknown` のターゲットが入る。

```sh
sh extensions/build.sh          # すべてのプラグインを作り、<名前>.wasm に写す
sh extensions/build.sh --check  # 作ったものがコミットした .wasm と違えば失敗する
```

`build.sh` は、ソースのパスを固定の文字列に置き換えて作るので、どこで作っても同じバイト列になる。
置き換え先は、ワークスペースが `plugins/` にあったときの `/golem/plugins` のままである。
そのため、`extensions/` に移した後も、`.wasm` のバイト列は変わらない。
CI の `plugins` ジョブは、クレートのテスト、`rustc-wrapper-test.sh`、`build.sh --check`、`scripts/plugin-licenses.sh --check` を動かす。
