# ADR 0832: オンラインのリファレンスを `.gm` で書き、このリポジトリで管理する

Status: accepted-pending

## 文脈

Golem suite には、引くための文書がウェブに無い。
[使い手のマニュアル](../../manual/) と [開発者のマニュアル](../../manual-dev/) は、順に読む本として書いてあり、PDF と HTML をリリースに添えている。
メンテナーは、マニュアルとは別に、オンラインのリファレンスを作ると決めた。

メンテナーは、2026-12-30 に次のことを決めた。

- リファレンスは `.gm` で書き、このリポジトリで管理する。
- マニュアルとは書く項目が違う。
  項目は、ソフトウェアとしての使いかた、API リファレンス、組みこみ命令のリファレンス、Golem suite が提供しているプラグインの使いかたなどである。
- 利用者は Aleph を通して操作する。
  CI の設定、イメージの取得、CLI の引数は、利用者に見せない。
- 紹介のページ（LP）は、tett23.github.io のリポジトリで管理する。

この ADR は、リファレンスの置き場所、項目、一覧を生成して取り込む方法、検査、リリースへの添え方を決める。
サイトの側の表示は、tett23.github.io の ADR で決める。

この ADR では、次の語を使う。

- **組みこみ命令**：Golem が原稿の記法として持つコマンド。[仕様書](../specifications.md) の「組み込みのコマンド」と同じものである。
- **生成ファイル**：実装から書き出し、リファレンスの原稿が取り込む `.gm` のファイル。
- **ページ**：HTML の出力の一つのファイル。原稿の `.gm` 一つが、一つのページになる。

## 調査した事項

2026-12-30 に、main の [a1a98315b](https://github.com/tett23/golem/commit/a1a98315b62eadde12c2da2b1dcf01ae231162b3) から組んだ `golem` で確かめた。

### 今の HTML の出力

二つのマニュアルの写しを `golem build --target html` で組んだ。
どちらも diagnostic を出さずに終わり、CPU 時間（user）は使い手のマニュアルが 5.0 秒、開発者のマニュアルが 0.9 秒だった。

リファレンスに要ることは、次の表のとおりである。

| 要ること | 今の出力 |
| --- | --- |
| 文書ごとの URL | ある。`chapters/03-markup.gm` は `chapters/03-markup.html` になる |
| 節を指す URL | ラベルのある見出しは、ラベルの名前が `id` になる。ラベルの無い見出しは `h-14-394` のような `id` になる |
| ページの間のリンク | ある。`[ref-title]` と `[ref-number]` は、ほかのページの見出しへのリンクになる |
| 目次 | `index.html` に、本の全体の目次がある |
| コードの色付け | `[code.colors]` を書けば付く。`toml` は付き、`golem` と `emet` は字句に分かれない |
| ページから目次、前、次へ行くリンク | 無い |
| 検索 | 無い |
| スマートフォンの幅に合わせる指定（`viewport`） | 無い |
| 本文の行の長さの上限 | 無い |

ラベルの無い見出しの `id` の数は、原稿の位置で決まる。
そのため、前の文を直すと変わり、外からのリンクに使えない。

`golem` と `emet` のコードブロックにも、`language-golem` と `language-emet` のクラスは付く。
サイトの側は、このクラスを手がかりに色を付けられる。

フォントは、`fonts = "embed"` のマニュアルでは 15 MB になる。
既定の `fonts = "generic"` では、フォントを同梱しない。

### 生成ファイルの取り込み

`.gm` には、ほかの `.gm` の変数を取り込む `@import` がある。
小さなプロジェクトを作り、命令の書き方を変数で持つファイルを取り込んだ。

```
@set inline_ruby = "[ruby reading side= other=: 本文]"
```

```
@import generated/commands.gm * as sig

書き方は [code: [= sig.inline_ruby]] です。
```

この形で、書き方の文字列が `<code>` の中に出た。
さらに、二つの過不足が、今ある diagnostics で見つかった。

- 生成ファイルに無い名前を原稿で使うと、`golem lint` と `golem build` が G02002（未定義の名前）で止まる。
- 原稿で使っていない変数があると、`golem lint` が G05002（使われていない変数）を出す。

ただし、どの原稿も取り込まない生成ファイルの変数には、G05002 が出ない。
また、変数の値の文字列には改行を入れられない。

参照の無いラベルには、`golem lint` が G05004 の警告を出した。
`golem build` は、prod のプロファイルでも G05004 を出さなかった。

今の二つのマニュアルでは、`golem lint` は G05003 や G05004 を出す。
マニュアルの組み方（`scripts/manual/build.sh`）は `golem lint` を呼ばない。

### 一覧の元のデータ

- 組みこみ命令の名前と形は、[`Golem.Eval.Builtin`](https://github.com/tett23/golem/blob/a1a98315b62eadde12c2da2b1dcf01ae231162b3/modules/golem-eval/src/Golem/Eval/Builtin.hs) の `inlineSignature`、`blockSignature`、`builtinBlockCommands` が持つ。
  位置引数の役の名前、キーワード引数の名前、散文スロットの数、本体の有無はあるが、説明は無い。
- 原稿の関数から使う Golem のライブラリ（`golem::types` など 7 つのモジュール）は、[`Golem.Emet.Embed.Prelude`](https://github.com/tett23/golem/blob/a1a98315b62eadde12c2da2b1dcf01ae231162b3/modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs) が Emet のソースとして持つ。
  型はあるが、説明のコメントは無い。
- `extensions/` のプラグインは、`golem_describe` の応答に、提供する命令、ブロックコマンド、フィルタ、チャネル、文脈、データ、数式の区切りを持つ。
  `bar-chart` と `tsv-table` のデータの名前は、どんな名前でも受け取ることを表す `*` である。
  引数とその説明は持たない。
- `extensions/` の `.emet` は、公開する関数の型と、説明と例のコメントを持つ。
- Aleph の画面の操作は、別のリポジトリ（aleph）にある。

そのため、`.emet` のコメントのほかは、生成できるのは名前と形だけで、説明は手で書くことになる。

### リリースとサイト

- リリースの workflow は、二つのマニュアルを組み、`golem-manual-<タグ>-html.tar.gz` などをアセットに加える（[release.yml](https://github.com/tett23/golem/blob/a1a98315b62eadde12c2da2b1dcf01ae231162b3/.github/workflows/release.yml#L520-L534)）。
- tett23.github.io は、`site/wasm.lock` に URL と SHA-256 を書いたファイルを取り、GitHub Pages に出している。
  `tar.gz` の中の一つのファイルを取り出せるが、ディレクトリの全体は取り出せない（`scripts/fetch-assets.sh`）。

## 実装すること

### 置き場所と読み手

リファレンスは、リポジトリのルートの二つのプロジェクトにする。

| プロジェクト | 読み手 | 項目 |
| --- | --- | --- |
| `reference/` | Aleph で本を作る人 | Aleph の使いかた、組みこみ命令、付属のプラグイン、Emet の関数 |
| `reference-dev/` | プログラムを書く人 | API、コマンドラインと CI |

二つに分けるのは、目次と検索を読み手ごとに分けるためである。
一つの本にすると、`index.html` の目次に、利用者に見せない CLI の項目が並ぶ。

`reference/` には、CLI の呼び出し、CI の設定、イメージの取得を書かない。
操作は、Aleph の画面での手順で書く。

Aleph の使いかたも、このリポジトリに置く。
同じプロジェクトに置けば、操作の説明から命令の説明へ `[ref-title]` でリンクでき、目次と検索も一つで済むからである。
Aleph の版と説明がずれないように、確かめた Aleph の版を `common/values.gm` の変数に持ち、「使いかた」の各ページの初めに出す。

ファイルは次のように並べる。

```
reference/
  manifest.toml  style.toml  LICENSE
  top.gm                 目的から引く一覧
  usage/*.gm             Aleph の使いかた（画面の一つの作業で 1 ページ）
  commands/*.gm          組みこみ命令（仲間の命令で 1 ページ）
  plugins/*.gm           付属のプラグイン（一つで 1 ページ）
  functions/*.gm         Emet の関数（一つのモジュールで 1 ページ）
  common/values.gm       Aleph の版など
  generated/*.gm         生成ファイル
reference-dev/
  manifest.toml  style.toml  LICENSE
  top.gm
  api/*.gm               Golem のプラグインの ABI と SDK、Aleph のプラグインの API
  cli/*.gm               コマンドの引数、CI、イメージの取得
```

### 項目の書き方

項目（命令、関数、プラグイン、操作の一つ）は、見出し一つで始める。

- 見出しには、必ず `@label` を付ける。
  ラベルが URL の `#` の後になるので、公開した後は変えない。
- 命令と関数の項目は、書き方、引数の表、説明、例、関係する項目の順に書く。
  書き方は、生成ファイルの変数で出す。
- `top.gm` は、すべての項目を `[ref-title]` で並べる。

`top.gm` に並べることを、G05004 で確かめる。
並べ忘れた項目のラベルは、ほかから参照されていなければ警告になる。

### 生成ファイル

生成ファイルは、`reference/generated/` に置き、Git で管理する。

| ファイル | 元のデータ | 変数の名前 | 値 |
| --- | --- | --- | --- |
| `commands.gm` | `Golem.Eval.Builtin` | `inline_<名前>`、`block_<名前>` | 命令の書き方 |
| `functions.gm` | `Golem.Emet.Embed.Prelude` | `<モジュール>_<名前>` | 公開の宣言 |
| `plugins.gm` | `extensions/` の直下の `.wasm` と `.emet` | 下に書く | `.wasm` は提供する名前、`.emet` は公開の宣言 |

変数の名前では、元の名前の `-` を `_` に替える。
インラインとブロックを接頭辞で分けるのは、`hide` のように両方にある名前を分けるためである。

`plugins.gm` の変数の名前は、次のとおりである。
`<ファイル>` は、拡張子を除いたファイルの名前である。

- `.wasm` の命令、ブロックコマンド、フィルタ、チャネル、文脈、データは、`<ファイル>_<種類>_<名前>` とする。
  種類は、順に `inline`、`block`、`filter`、`channel`、`context`、`data` である。
  データの名前が `*` のときは、`<名前>` を `any` とする。
- 数式の区切りは、プラグインごとに一つの `<ファイル>_math` とし、値に区切りを並べる。
- `.emet` の公開の宣言は、`<ファイル>_<名前>` とする。
  `extensions/recipes/` は、写して直す例なので含めない。

公開の宣言の値は、関数と値では `名前 :: 型`、`type` と `data` では宣言の全体とする。
複数の行の宣言は、改行と字下げを一つの空白に替えて、一行につなぐ。

命令の書き方は、`CommandSignature` から次の規則で作る。

- インラインは `[名前 引数: 本文]`、ブロックは `@名前 引数` とする。
- 必須の位置引数は役の名前、省ける位置引数は `名前?`、いくつでも書ける位置引数は `名前…` とする。
- キーワード引数は `名前=` とし、位置引数の後に、表の順で並べる。
- 散文スロットは、無ければ書かず、一つなら `: 本文`、省ける一つなら `: 本文?`、一つ以上なら `: 本文 | …` とする。
  注（`note` と `endnote`）の、名前を書けば省けるスロットは `: 本文?` とする。
- 本体を持つブロックは、末尾に `（本体）` を付ける。
- `@set` と `@import` は、`CommandSignature` が実際の形を表さないので、この規則を使わない。
  `@set` は `@set 名前 = 式`、`@import` は `@import パス * as 名前空間` とし、ほかの形は手で説明する。

生成ファイルは、golem-driver のテスト `ReferenceTablesSpec` が作る。
`.wasm` については、コミットしたファイルを読み込み、`golem_describe` を呼んで名前を得る。
テストは、元のデータから作った文字列と、コミットしたファイルを比べる golden のテストである。
命令を足したときは、ほかの golden と同じく `--accept` で書き直す。

### 組み方と検査

`scripts/reference/build.sh [reference|reference-dev]...` を足す。
引数を省くと、両方を組む。
プロジェクトごとに、次の順に動く。

1. `generated/` のすべてのファイルが、どれかの原稿の `@import` に書かれていることを確かめる。
2. `golem lint` を動かす。
3. `golem build --target html` を動かす。
4. `LICENSE` を `build/html/` に写す。

取り込まれない生成ファイルがあるか、golem が 0 でない終了コードを返すか、一行でも出力したら、失敗とする。
マニフェストに `silence-notices` があれば、動かす前に失敗とする。

CI は、二つのマニュアルを組むステップの後で、このスクリプトを動かす。
組んだ HTML は、成果物 `reference` として上げる。

### リリースへの添え方

リリースの workflow は、組んだ HTML を次の名前でアセットと `SHA256SUMS` に加える。

- `golem-reference-<タグ>-html.tar.gz`
- `golem-reference-dev-<タグ>-html.tar.gz`

tett23.github.io は、このアセットを URL と SHA-256 で固定して取り、サイトに載せる。
固定したリリースから取るので、サイトを組み直しても、同じリファレンスが出る。

HTML に足りないものは、サイトの側で足す。
サイトは、全体のヘッダー、`viewport`、前後のページへのリンク、検索、`golem` と `emet` の色付けを、取ったページに加える。
検索とヘッダーはサイトごとに違うもので、golem-html がすべての本に付けるものではないからである。

### 文書

- [仕様書](../specifications.md) のマニュアルの節の隣に、リファレンスの置き場所、生成ファイル、検査、アセットを書く。
- [マニュアルの方針](../manual-policy.md) に、マニュアルとリファレンスの分担を書く。
  マニュアルは考え方と手順を順に説明し、リファレンスは一つの項目を引いて読めるように書く。
- リファレンスの中身、項目の範囲、検査の変更は、マニュアルと同じく、ADR を要らないものとし、プルリクエストで決める。

### ライセンス

`reference/` と `reference-dev/` は、二つのマニュアルと同じ CC0 1.0 にする。
[root ADR 0082](0082-manuals-under-cc0.md) が CC0 にしたのは `manual/` と `manual-dev/` だけなので、この ADR で範囲を広げる。
生成ファイルも、二つのプロジェクトの中にあるので CC0 に含む。

## 実装しないこと

- マニュアルの直し。
  付録 A（記法）と付録 J（Emet）は、リファレンスと同じ対象を扱う。
  重なりをどう減らすかは、マニュアルを更新するときに決める。
- diagnostics の一覧。
  Aleph は「問題」のタブで `golem explain` の説明を見せている。
  直し方に CLI を挙げる diagnostic もあるので、載せる前に文を直す必要がある。
- `manifest.toml`、`style.toml`、`preflight.toml` のキーの一覧。
  今は、使い手のマニュアルの付録 B、C、D にある。
- sofel、shem、ktav などのライブラリと C ABI の説明。
  元のコードがほかのリポジトリにあり、このリポジトリの検査では過不足に気づけない。
- 各リポジトリの仕様書や README を、サイトで読めるようにすること。
- PDF と EPUB の出力。
- 英語版。
- golem-html の出力の変更。

## 不変条件

- I1: `inlineSignature` を持つすべてのインラインの組みこみ命令と、`builtinBlockCommands` のすべての命令は、`commands.gm` にちょうど一つの変数を持つ。
- I2: 一つの生成ファイルの中で、変数の名前は重ならない。
- I3: 生成ファイルの変数の名前は、式の名前の規則（英字か `_` で始まり、英字、数字、`_` だけからなる）に従う。
- I4: コミットした生成ファイルは、元のデータから作ったものとバイト列が同じである。
- I5: `build.sh` が成功したとき、すべての生成ファイルが原稿に取り込まれ、そのすべての変数が原稿で使われている。
- I6: `build.sh` が成功したとき、原稿のすべてのラベルが参照されている。
- I7: `build.sh` は、golem の失敗か出力が一つでもあれば、0 でない終了コードで終わる。

境界の入力と期待は、次のとおりである。

| # | 入力 | 期待 | 不変条件 |
| --- | --- | --- | --- |
| 1 | 引数もスロットも無い `shy` | `[shy]` | I1 |
| 2 | スロットが省ける `link` | `[link url: 本文?]` | I1 |
| 3 | スロットが一つ以上の `cites` | `[cites: 本文 \| …]` | I1 |
| 4 | 名前を書けばスロットを省ける `note` | `[note name? label=: 本文?]` | I1 |
| 5 | いくつでも書ける位置引数を持つ `cite` | `key` の後に `key…` がある | I1 |
| 6 | インラインとブロックの両方にある `hide` | `inline_hide` と `block_hide` | I2 |
| 7 | `-` を含む `page-break` | `block_page_break` | I3 |
| 8 | `blockSignature` にだけある `table-style` | 変数が無い | I1 |
| 9 | `set` と `import` | `@set 名前 = 式`、`@import パス * as 名前空間` | I1 |
| 10 | データの名前が `*` の `bar-chart` | `bar_chart_data_any` | I3 |
| 11 | 区切りだけを持つ `dollar-math` | `dollar_math_math` がある | I4 |
| 12 | 複数の行の `pub data Inline` | 一行の値 | I4 |
| 13 | 生成ファイルの一行を消した写し | テストが失敗する | I4 |
| 14 | どの原稿も取り込まない生成ファイル | そのファイルの名前を出して失敗する | I5 |
| 15 | 使われていない変数が一つある原稿 | G05002 を出して失敗する | I5、I7 |
| 16 | 生成ファイルに無い名前を使う原稿 | G02002 を含む出力を出して失敗する | I7 |
| 17 | 参照の無いラベルが一つある原稿 | G05004 を出して失敗する | I6、I7 |
| 18 | `silence-notices` のあるマニフェスト | golem を動かさずに失敗する | I7 |
| 19 | 知らないプロジェクトの名前 | 終了コード 2 で終わる | I7 |

## 受けいれ条件

- A1: CI で、その段までに作ったプロジェクトが diagnostic を出さずに組める。
- A2: `commands/` のページに、すべての組みこみ命令の項目がある（I1 と I5 から従う）。
- A3: `reference/` の HTML の `<body>` の文字に、`golem` と空白の後に golem のサブコマンドの名前が続く並びと、空白か行頭の後に `--` と英小文字が続く並びが無い。
- A4: 段 3 では `golem-reference-<タグ>-html.tar.gz`、段 4 では二つの `tar.gz` が、リリースの workflow の `workflow_dispatch` でできる。
- A5: メンテナーが、組んだ HTML をブラウザで開き、命令を一つ選んで、書き方、引数、例がわかることを確かめる。

## テスト設計

- `modules/golem-driver/test/ReferenceTablesSpec.hs`
  - `root ADR 0832 I1: every built-in command has one variable`：表の 1〜5、8、9 行目と、すべての命令。
  - `root ADR 0832 I2, I3: variable names are distinct and valid`：表の 6、7、10 行目と、三つの生成ファイルのすべての変数。
  - `root ADR 0832 I4: generated files match their sources`：golden の比較。表の 11、12 行目を含む。表の 13 行目は、文字列を一行消して比べる。
- `scripts/reference/test.sh`
  - `root ADR 0832 I5-I7`：表の 14〜19 行目。小さなプロジェクトを一時ディレクトリに作って確かめる。
  - `root ADR 0832 A3: the user reference shows no command line`：組んだ `reference/` の HTML を調べる。

## 段取り

1. `reference/` の枠、`commands.gm`、`build.sh`、CI を入れる。
   組みこみ命令の説明は、この段で全部書く。
   I5 が、命令の説明のそろわない状態を許さないからである。
2. 付属のプラグインと、Aleph の使いかたを書く。
3. リリースのアセットに加え、tett23.github.io に載せる。
4. Emet の関数と `reference-dev/` を書き、`reference-dev/` をアセットとサイトに加える。

生成ファイルとそのテストは、その項目を書く段で足す。
CI とリリースは、`reference-dev/` を作るまで、`build.sh reference` を呼ぶ。

## トレードオフ

- 命令を足すプルリクエストは、リファレンスの説明も書くまで CI を通らない。
  漏れに後から気づくより、足すときに書くことを選ぶ。
- Aleph の画面が変わっても、このリポジトリの検査は気づかない。
  Aleph の版をページに出し、版を上げるときに見直す。
- 説明はすべて手で書く。
  生成ファイルが持つのは名前と形だけなので、書く量は多い。
- サイトに出るのは、最後に固定したリリースのリファレンスである。
  メンテナーは 2026-12-09 に、サイトの文書を各リポジトリの HEAD から取ると決めた。
  その決定は、各リポジトリの Markdown をサイトで組む前提だったので、この ADR では従わない。
  説明の誤りを直しても、次のリリースまでサイトには出ない。
- サイトの側で足すものがあるので、`tar.gz` を直接開くと、検索もページの移動のリンクも無い。
- マニュアルの付録 A、J と同じ対象を、二か所で説明する期間ができる。

## 参考文献

- [root ADR 0024](0024-manual-audiences-and-policy.md)
- [root ADR 0082](0082-manuals-under-cc0.md)
- [root ADR 0451](0451-import-listed-names-without-a-namespace.md)
- [マニュアルの方針](../manual-policy.md)
- [tett23.github.io の `scripts/fetch-assets.sh`](https://github.com/tett23/tett23.github.io/blob/06b80dc/scripts/fetch-assets.sh)
