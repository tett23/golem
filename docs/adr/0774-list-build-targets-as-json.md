# ADR 0774: `golem build --list-targets` でターゲットの一覧を JSON で出す

Status: accepted-pending

## 文脈

`golem build` は、作る出力の種類（ターゲット）を `--target` で選ぶ。
ほかのプログラムが、手元の `golem` で選べるターゲットを知るための出力は無い。

そのため、Aleph は `golem build --help` の文を正規表現で読み、ターゲットの名前を取り出していた。
[root ADR 0689](0689-build-multiple-named-pdf-outputs.md) の実装が `--target` の値の表記を `html|epub|text|pdf|pdf-screen` から `TARGET` に変えると、Aleph はどの出力形式も golem で作れないと判断するようになった（[aleph ADR 0324](https://github.com/tett23/aleph/blob/main/docs/adr/0324-list-golem-targets-without-parsing-build-help.md)）。
ヘルプは人が読む文であり、golem はその形を約束していない。

この aleph の ADR は、ターゲットを機械が読むための golem の出力から得ると決め、golem の側の決定を待っている。
この ADR は、その出力の呼び出し方、形、互換の決まりを決める。

## 調査した事項

`main` の `2479fd9d0` のコードと、`~/.local/bin/golem`（`golem --version` は `golem 0.1.0-rc4`）の動作を確かめた。
このバイナリを作ったコミットは確かめていない。

### ターゲットの名前と既定

- `--target` が受けつける名前は、`targetOpt` の中に書いた `html`、`epub`、`text`、`markdown`、`pdf`、`pdf-screen` の組と、`pdf:` で始まる名前付き PDF である（[`Main.hs:190-198`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L190-L198)）。
- 同じ名前は、ドライバの `targetName` にもある（[`Driver.hs:612-620`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L612-L620)）。
- `--target` を省いたときに必ず作るターゲットは、`allTargets` の `html`、`epub`、`text`、`pdf` である（[`Driver.hs:336-338`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L336-L338)）。
- `markdown` は、マニフェストに `[targets.markdown]` があれば、`--target` を省いたときも作る（[`Driver.hs:729-730`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L729-L730)）。
  `--target markdown` で選べば、この設定が無くても作る（[root ADR 0606](0606-markdown-output-target.md)）。
- `pdf-screen` は、`--target` で選んだときだけ作る（[root ADR 0431](0431-plain-pdf-1-7-target.md)）。
- `pdf:<名前>` の名前は、`manifest.toml` の `[pdf-outputs.<名前>]` で決まる（[root ADR 0689](0689-build-multiple-named-pdf-outputs.md)）。
  定義の無い名前は、引数の解釈ではなくビルドの中で G03001 のエラーになる（[`Driver.hs:738-741`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L738-L741)）。

### 既存の CLI の形

- `golem migrate --list` は、規則の一覧をタブ区切りで出し、ほかのオプションを使わない（[`Main.hs:550`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L550)、[`Migrate.hs:59-64`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/shared/Golem/Cli/Migrate.hs#L59-L64)）。
- `golem specimen --capabilities` は、整数の `version` を持つ JSON を一行で出す（[`Specimen.hs:35-41`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Specimen.hs#L35-L41)）。
- `golem build` は `--format human|json` を持ち、既定は `human` である（[`Main.hs:167-171`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L167-L171)）。
- `golem help build --ai` の `--target` の項目は、`possible_values` が空の配列である（上のバイナリで確かめた）。

### 一覧を持たない golem の応答

上のバイナリで `golem build --list-targets --format json` を動かすと、標準出力は空で、標準エラー出力の最初の行は `未知のオプションです: --list-targets`、終了コードは 2 だった。

### Aleph が使うもの

- Aleph が要るのは、ターゲットの名前の集合である。`formatCliTarget` は `pdf`、`pdf-screen`、`epub-201`、`epub-30`、`epub`、`pptx`、`markdown` が集合にあるかだけを見る（[`publication.ts:141-161`](https://github.com/tett23/aleph/blob/d7cf0a1c663b5dbec24c637d5fa8a935ce129cd5/app/preview/publication.ts#L141-L161)）。
- Aleph は得た集合を golem の実行ファイルのパスごとに一つだけ覚え、別のプロジェクトでも使い回す（[`publication-view.ts:115-128`](https://github.com/tett23/aleph/blob/d7cf0a1c663b5dbec24c637d5fa8a935ce129cd5/app/preview/publication-view.ts#L115-L128)）。

## 実装すること

### 一覧を出すオプション

`golem build` に `--list-targets` を足す。
このオプションがあるときは、ビルドをせずに、`--target` に書ける固定の名前（`pdf:<名前>` を除く名前）の一覧を標準出力に書き、終了コード 0 で終わる。
`--format json` では JSON を一行で書く。
`--format human`（既定）では、名前と、`--target` を省いたときに作るかの説明を、タブで区切って一行ずつ書く。

`--format` のほかの `build` のオプションは、`golem migrate --list` と同じく、一緒に書いても使わない。
ただし、引数の解釈は今と同じなので、未知のオプションや誤った値は、使い方の誤りとして終了コード 2 で終わる。

一覧は golem の実行ファイルだけで決まる。
`--list-targets` は、プロジェクトを探さず、`manifest.toml` を読まない。
そのため、プロジェクトの外でも、`manifest.toml` に誤りがあるプロジェクトの中でも、同じ一覧を出す。

### 名前付き PDF の扱い

`pdf:<名前>` は一覧に入れない。
その名前は golem の機能ではなくプロジェクトの設定であり、入れると、一覧がプロジェクトごとに変わり、設定の誤りで一覧を得られなくなるためである。

### 一つの表

固定のターゲットと、`--target` を省いたときに作るかを、ドライバの一つの表 `targetCatalog` に書く。
次の三つは、この表から作る。

- `--target` が受けつける固定の名前と、未知の名前を拒む文に並べる名前
- `--list-targets` の一覧
- `allTargets`

名前の文字列は `targetName` だけに書き、`targetOpt` の中の組を消す。

### JSON の互換

`version` は一覧の形の版で、1 から始める。
次の変更では `version` を変えない。

- ターゲットを足す、またはやめる
- 一番外のオブジェクトか、`targets` の要素に、項目を足す

次の変更では `version` を 1 増やす。

- 項目を消す、名前を変える、型か意味を変える
- `default` の値の種類を足す

読む側は、知らない項目と知らないターゲットの名前を無視し、知らない `version` の一覧を使わない。

### 一覧を持たない golem との見分け方

読む側は `golem build --list-targets --format json` を動かし、終了コードで見分ける。
終了コードが 0 なら、標準出力を JSON として読む。
0 でなければ、その golem からは一覧を得られない。
この ADR より前の golem は、このオプションを知らないので、標準出力に何も書かずに終了コード 2 で終わる。

### 仕様書

`docs/specifications.md` の「CLI」の節に、呼び出し、JSON の形、互換の決まりを書き、この ADR へリンクする。

## 実装しないこと

- 名前付き PDF の一覧を出すこと。
- 出力先、ファイルの形式の版、適合宣言など、ターゲットの名前と既定のほかの情報を一覧に入れること。
- `golem build --help` の文と `golem help build --ai` の JSON を、`--list-targets` の項目が増えることのほかに変えること。
- 新しいターゲットを足すことと、`--target` を省いたときに作るターゲットを変えること。

## 型とデータ構造

`golem-driver` の `Golem.Driver` に、次の型と表を足す。

```haskell
-- | --target を省いたビルドが、そのターゲットを作るか。
data TargetDefault
  = DefaultAlways   -- 必ず作る
  | DefaultDeclared -- マニフェストに [targets.<名前>] があれば作る
  | DefaultNever    -- 作らない

targetCatalog :: [(Target, TargetDefault)]
targetCatalog =
  [ (TargetHtml, DefaultAlways),
    (TargetEpub, DefaultAlways),
    (TargetText, DefaultAlways),
    (TargetMarkdown, DefaultDeclared),
    (TargetPdf, DefaultAlways),
    (TargetPdfScreen, DefaultNever)
  ]
```

JSON の項目は次のとおりである。
要素は `targetCatalog` の順に並べる。

| 項目 | 型 | 内容 |
| --- | --- | --- |
| `version` | 整数 | 一覧の形の版。`1` |
| `targets` | 配列 | 固定のターゲット |
| `targets[].name` | 文字列 | `--target` にそのまま書ける名前 |
| `targets[].default` | 文字列 | `--target` を省いたビルドが作るか。`always`（必ず作る）、`declared`（マニフェストに `[targets.<名前>]` があれば作る）、`never`（作らない） |

`default` が `declared` や `never` のターゲットも、`--target` で選べば、マニフェストの設定が無くても作る。

## CLI の呼び出しとヘルプ

```console
$ golem build --list-targets --format json
{"version":1,"targets":[{"name":"html","default":"always"},{"name":"epub","default":"always"},{"name":"text","default":"always"},{"name":"markdown","default":"declared"},{"name":"pdf","default":"always"},{"name":"pdf-screen","default":"never"}]}
```

オブジェクトの中の項目の順は約束しない。

`--format json` を付けないときは、次の行を出す。
名前と説明の間はタブである。

```console
$ golem build --list-targets
html	既定で作る
epub	既定で作る
text	既定で作る
markdown	マニフェストに [targets.markdown] があれば既定で作る
pdf	既定で作る
pdf-screen	既定で作らない
```

`golem build --help` には、次の項目を足す。
折り返しは optparse-applicative に任せる。

```text
  --list-targets           ビルドせずに、--target に書ける固定の名前の一覧を表示する（--format のほかのオプションは使わない）
```

## 不変条件

- I1: 一覧の名前の集合は、`--target` が受けつける値のうち `pdf:` で始まらないものの集合と等しい。
- I2: `--target` を省いてエラーなく終わったビルドが作るターゲットの集合は、`default` が `always` のものと、`declared` のうちマニフェストが宣言するものを合わせた集合と等しい。
- I3: 引数の解釈が成功した `--list-targets` は、作業ディレクトリと、`--format` のほかのオプションによらず、同じバイト列を標準出力に書き、標準エラー出力に何も書かず、終了コード 0 で終わる。
- I4: `--list-targets` は、ファイルとディレクトリを作らず、変えず、消さない。
- I5: `--list-targets --format json` の標準出力は、改行で終わる一行の JSON で、`version` は整数の `1` である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 一覧の各名前を `--target` に書く | どれも使い方の誤り（終了コード 2）にならない | I1 |
| 一覧に無い名前（`foo`）を `--target` に書く | 終了コード 2。拒む文に並ぶ名前が一覧と同じ順で一致する | I1 |
| `[targets.markdown]` の無いプロジェクトで `--target` を省く | `html`、`epub`、`text`、`pdf` を作る | I2 |
| `[targets.markdown]` のあるプロジェクトで `--target` を省く | 上の四つと `markdown` を作る | I2 |
| `manifest.toml` が無い空のディレクトリ | 一覧を出し、終了コード 0。ディレクトリは空のまま | I3, I4, I5 |
| TOML として読めない `manifest.toml` があるディレクトリ | 空のディレクトリと同じ一覧 | I3 |
| `[pdf-outputs.press]` のあるプロジェクト | 空のディレクトリと同じ一覧。`pdf:press` は無い | I3 |
| `--list-targets --target pdf --timings t.json` | 空のディレクトリと同じ一覧。`build/` も `t.json` も作らない | I3, I4 |

## 受けいれ条件

- A1: `manifest.toml` の無いディレクトリで `golem build --list-targets --format json` を動かすと、終了コード 0 で、`targets` の名前が `html`、`epub`、`text`、`markdown`、`pdf`、`pdf-screen` である。

## テスト設計

golem-cli のテストは、作った実行ファイルを一時ディレクトリで動かす。

- `root ADR 0774 I1`: 一覧の各名前を `manifest.toml` の無いディレクトリで `--target` に渡し、終了コードが 2 でないことを確かめる。`foo` を渡し、終了コード 2 と、拒む文に並ぶ名前を一覧と比べる。
- `root ADR 0774 I3, I4`: 表の下の四行のディレクトリと引数で、`human` と `json` の標準出力を空のディレクトリのものとバイトで比べ、前後のファイルの一覧が同じことを確かめる。
- `root ADR 0774 I5`: `--format json` の標準出力を読み、改行が末尾の一つだけで、`version` が整数の `1` であることを確かめる。
- `root ADR 0774 A1`: 名前と `default` の組を、この ADR の例と比べる。
- `--help` の golden などのテストが `golem build --help` の全文を持つときは、`--list-targets` の項目を足す。

golem-driver のテストは、`root ADR 0774 I2` で、`[targets.markdown]` の有無の二つのプロジェクトを `--target` なしでビルドし、書いた出力フォルダーの集合を `targetCatalog` から求めた集合と比べる。

## トレードオフ

JSON の形を約束するので、項目の名前や意味は、版を上げずには変えられなくなる。
代わりに、ヘルプの文を変えても、それを読むプログラムは壊れなくなる。

名前付き PDF を選ばせたいプログラムは、この一覧だけでは名前を知れず、`manifest.toml` を読むことになる。

呼び出し方は、次の案と比べた。

- `golem build --capabilities`: `golem specimen --capabilities` と名前がそろう。
  しかし、何の一覧かが名前から分からず、`build` のほかの能力も入れる場所になる。
- `golem targets`: 新しいコマンドにすれば、`build` のほかのオプションを無視する決まりが要らない。
  しかし、`--target` の値の一覧のためだけに、一番上のコマンドが一つ増える。
- `golem help build --ai` の `possible_values` を埋める: 新しいオプションが要らない。
  しかし、`--target` は `pdf:<名前>` も受けつけるので、固定の名前だけを並べると値のすべてではなくなる。既定で作るかを書く場所も無い。

`golem build --list-targets` は、一覧の対象が名前から分かり、`golem migrate --list` と `--format json` の今の形に合うので、これを選ぶ。

## 参考文献

- [root ADR 0431](0431-plain-pdf-1-7-target.md)
- [root ADR 0606](0606-markdown-output-target.md)
- [root ADR 0657](0657-migrate-notation-with-named-rules.md)
- [root ADR 0688](0688-isolate-typesetting-for-font-specimens.md)
- [root ADR 0689](0689-build-multiple-named-pdf-outputs.md)
- [root ADR 0737](0737-cli-help-human-and-ai-json.md)
- [golem-cli ADR 0002](../golem-cli/adr/0002-build-all-targets-by-default.md)
- [aleph ADR 0324](https://github.com/tett23/aleph/blob/main/docs/adr/0324-list-golem-targets-without-parsing-build-help.md)
