# ADR 0657: 記法の移行を `golem migrate` の名前付きの規則にまとめ、`golem fmt` は原稿の意味を変えない

Status: superseded-pending [{"part":"移行先を決められない旧記法と書き込み条件","by":["docs/adr/0691-stop-migration-when-a-legacy-form-has-no-mapping.md"],"kind":"replace"}]

## 文脈

記法を変えるたびに、書き手は今ある原稿を新しい記法に書き直す必要がある。
今の Golem は、この書き直しの一部を `golem fmt` の中で行っている。
旧記法のルビ、`*` の無い `@import`、同じ名前の別名、旧 `@table-style`、索引の語の `\/` がそれに当たる。
そのため、整形が原稿の意味（AST）を変える場合があり、どの書き換えが当たったかを書き手が選べない。
索引の裸の `/` を段に移す書き換えは、`golem fmt` から外したので、今は古いバイナリを使うしか手が無い。
この ADR は、記法の移行を名前付きの規則にまとめ、プロジェクトの原稿にまとめて当てる `golem migrate` を足す。
あわせて、`golem fmt` を、意味を変えない整形だけに戻す。

## 調査した事項

確かめたコミットは、local main の `edeb55c4ec4168fcb7b068ba87dc868bd58a6bd9` である。

### 今の `golem fmt` の、AST を変える書き換え

- `*` の無い `@import パス as 名前空間`（G03295）を、`@import パス * as 名前空間` に書き換える（[root ADR 0451](0451-import-listed-names-without-a-namespace.md)）。
- 元の名前と同じ別名を書いた項目を、`元の名前` に書き換える（[root ADR 0458](0458-rename-listed-imports-with-as.md)）。
  この別名は正しい原稿で、diagnostic は出ない。
  この二つと名前の並びの空白を整えることは、一つの関数で行っている（[`importForms`](https://github.com/tett23/golem/blob/edeb55c4ec4168fcb7b068ba87dc868bd58a6bd9/modules/golem-fmt/src/Golem/Fmt.hs#L165-L216)）。
- 旧記法のルビを、親文字一つと読み一つの形に書き換える（[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
  旧記法のルビは、G02304 と G02038 を一つずつ出す（[root ADR 0534](0534-report-both-codes-for-the-old-ruby-notation.md)）。
- 上書きされていない `@table-style` が表一つに付く箇所を、`@style` に書き換える（[root ADR 0542](0542-unify-block-styles-by-target-kind.md)、[root ADR 0573](0573-switch-style-and-index-syntax-on-main-before-v1.md)）。
  同じ表に `@style` もあれば、G02012 を出してそのファイルを整形しない（[`Fmt.hs`](https://github.com/tett23/golem/blob/edeb55c4ec4168fcb7b068ba87dc868bd58a6bd9/modules/golem-fmt/src/Golem/Fmt.hs#L144-L146)）。
  G02012 は、評価では「同じ属性を二度書いた」原因のコードである。
  旧 `@table-style` は、ビルドでは G02009（知らないブロックコマンド）になる。
- 組み込みの索引の語の `\/` を `/` に整える（[root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md)、[`indexSlashes`](https://github.com/tett23/golem/blob/edeb55c4ec4168fcb7b068ba87dc868bd58a6bd9/modules/golem-fmt/src/Golem/Fmt/RubyNotation.hs#L178-L191)）。
  仕様の「fmt」の節は、AST を変える書き換えに、これを挙げていない。
- 書き換えた後の原稿に構文の誤りがあれば、書き換える前の原稿に黙って戻す（[`Fmt.hs`](https://github.com/tett23/golem/blob/edeb55c4ec4168fcb7b068ba87dc868bd58a6bd9/modules/golem-fmt/src/Golem/Fmt.hs#L101)）。
- 上書きは、カレントフォルダーのプロジェクトから一度だけ読み、読めなければ上書きを空とする。
- LSP の文書の整形も、同じ整形の関数を使う。

### 索引の段の旧記法

- 旧記法では、索引の語の裸の `/` が段の区切りで、`\/` は字の `/` だった。
  旧記法の索引を名前付きの段に移す書き換えは、[root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装（コミット `92758f187`）で `golem fmt` から外した。
  外す前の書き換えは [`RubyNotation.hs` の `index`](https://github.com/tett23/golem/blob/2d17a6aab591b7d3478e8fb027c48a8fc65a12c1/modules/golem-fmt/src/Golem/Fmt/RubyNotation.hs) にあり、テストは [`modules/golem-fmt/test/Main.hs` の root ADR 0511 I9](https://github.com/tett23/golem/blob/2d17a6aab591b7d3478e8fb027c48a8fc65a12c1/modules/golem-fmt/test/Main.hs#L207-L211) にある。
  仕様は、二段の語と読みを `sub` と `sub-reading` に、二段の参照先を `see` と `see-sub` に写すと書いていた。
- 今の `golem fmt` を一度でも通した旧記法の原稿は、`\/` が `/` になり、字の `/` と段の区切りを見分けられない。

### 前例と下書き

- 移行を整形から外した前例として、[golem-fmt ADR 0002](../golem-fmt/adr/0002-remove-verse-migration.md) がある。
- Codex が、ローカルのブランチ `codex/resumes-wasm-migration` に、明示したファイルに一つの規則を当てる `golem migrate --rule ruby-index-0511` の下書き（コミットしていない ADR 0558 と `Migrate.hs`）を残している。
  この ADR は、その下書きの「規則を名前で指定する」「すべてを読んで確かめてから書き換える」の二点を引き継ぐ。

## 実装すること

### コマンド

```
golem migrate [--rule 名前]... [--check] [パス]...
golem migrate --list
```

- パスを書かなければ、引数なしの `golem fmt` と同じく、プロジェクトの章と `@import` で読む `.gm` のファイルを対象にする。
  このときの順は、プロジェクトのルートからの相対パスのバイト列の順とする。
- パスを書けば、書いた `.gm` のファイルだけを、書いた順に対象にする。
  パスは実際のパス（`realpath`）にそろえてから比べ、同じファイルを二度書いたときは、最初の一度だけ処理する。
- `--rule` を書かなければ、既定で当てる規則をすべて、下の表の順に当てる。
  `--rule` を書けば、書いた規則だけを、下の表の順に当てる。
- `--check` は、書き換えずに、変わるファイルのパスを出し、一つでもあれば終了コード 1 で終わる。
- `--list` は、規則の名前、既定で当てるか、一行の説明、根拠の ADR を、表の順に出す。
- 上書きは、今の `golem fmt` と同じく、カレントフォルダーのプロジェクトから読み、読めなければ上書きを空とする。

### 規則

規則の名前は、一度出したら意味を変えない。
規則を足すときは新しい名前を付け、表の終わりに加える。
規則を消すときは、ADR で決める。

| 順 | 名前 | 書き換え | 既定で当てるか |
| --- | --- | --- | --- |
| 1 | `index-levels-0511` | 旧記法の索引の段を、名前付きの段に | 当てない |
| 2 | `import-star-0451` | `*` の無い `@import パス as 名前空間` を `@import パス * as 名前空間` に | 当てる |
| 3 | `import-alias-0458` | 元の名前と同じ別名の項目を `元の名前` に | 当てる |
| 4 | `ruby-0511` | 旧記法のルビを、親文字一つと読み一つの形に | 当てる |
| 5 | `table-style-0542` | 表一つに付く、上書きされていない `@table-style` を `@style` に | 当てる |
| 6 | `index-escape-0544` | 組み込みの索引の語の `\/` を `/` に | 当てる |

- 2 から 6 の書き換えの中身と、書き換えない場合は、今の `golem fmt` の書き換えと同じとする。
  ただし、次の三点を変える。
  - 規則は、名前の並びの空白を含めて、対象のほかを整えない。空白は `golem fmt` が整える。
  - 書き換えた後の原稿に構文の誤りがあれば、黙って戻さず、下の diagnostic で止める。
  - `table-style-0542` は、同じ表に `@style` もある箇所を書き換えず、新しい notice のコードを一つ当てて箇所ごとに出す。G02012 は使わない。
- `index-levels-0511` は、外す前の書き換え（コミット `2d17a6aab` の `RubyNotation.hs` の `index`）と同じ中身とする。
  二段の語と読みを `sub` と `sub-reading` に、二段の参照先を `see` と `see-sub` に写す。
  三段以上、語と読みの段の数の違うもの、外す前の書き換えが書き換えなかったものは、書き換えない。
- `index-levels-0511` は、今の記法では `/` が索引の語の字なので、`--rule` で書いたときだけ当てる。
  また、`index-escape-0544` か今の `golem fmt` を通した原稿には、字の `/` と段の区切りを見分けられないので、使えない。
  そのため、表の順で `index-escape-0544` より前に当てる。
- どの規則も、プラグインの `overrides` とファイルの取り込みで同じ名前のコマンドを上書きした箇所は書き換えない。

### 手順

1. 対象のすべてのファイルを読み、構文を検査する。
2. 各ファイルに規則を当て、書き換えた後の構文を検査する。
3. 1 と 2 のどれかが失敗したら、どのファイルも書き換えずに、終了コード 1 で終わる。
4. 変わるファイルを、対象の順に一つずつ、同じフォルダーの一時ファイルに書いてから置き換える。
   置き換える前にファイルが 1 で読んだときから変わっていたら、そのファイルと後のファイルを書き換えずに、終了コード 1 で終わる。
   すでに置き換えたファイルは、そのまま残す。
5. 置き換えたファイルのパスを、置き換えた順に一行ずつ標準出力に出す。

### diagnostic

次の原因ごとに、コードを一つずつ当てる。
今のコードがその原因だけを表すときは、それを使い、無ければ新しいコードを当てる。

| 原因 | コード | 重大度 |
| --- | --- | --- |
| 知らない規則の名前 | 新しいコード | エラー |
| `.gm` でないパス | 新しいコード | エラー |
| 無いパス | G03002 | エラー |
| 権限などで読めないパス | 新しいコード | エラー |
| UTF-8 として読めないファイル | 新しいコード | エラー |
| シンボリックリンクのパス | 新しいコード | エラー |
| 書き換えた後の原稿の構文の誤り（規則の不具合を示す） | 新しいコード | エラー |
| 同じ表に `@table-style` と `@style` がある（`table-style-0542`） | 新しいコード | notice |
| 置き換える前に、ファイルが変わっていた | 新しいコード | エラー |
| 一時ファイルへの書き込みか、置き換えに失敗した | 新しいコード | エラー |

原稿の構文の誤りは、今の構文の diagnostic で示す。

### `golem fmt` と、移行を案内する文

- `golem fmt` から、上の表の 2 から 6 の書き換えを外す。
  `golem fmt` は、`@import` の名前の並びの空白を整えることを続ける。
- LSP の文書の整形も、同じく移行をしなくなる。
- 今の diagnostic と文書のうち、`golem fmt` で旧記法を書き換えられると案内している文を、`golem migrate` で書き換えられるという文に置き換える。
  G03295、G02304 と G02038 の旧記法のルビの説明がこれに当たる。
  diagnostic のコードと重大度は変えない。
  G02009 は旧 `@table-style` のほかの原因でも出るので、案内を足さない。
- LSP のコードアクションは、この ADR では足さない。

### 仕様、README、マニュアルの書き直し

- 仕様の「fmt」から五つの書き換えを除き、`golem migrate` の節を足す。
  仕様の索引の節の「`golem fmt` は、組み込みの索引の語の `\/` を `/` に整える」も、`index-escape-0544` の説明に書き直す。
- README、docs/markup.md、docs/diagnostics.md、マニュアルの、`golem fmt` による移行と古いバイナリの案内を、`golem migrate` の案内に書き直す。

### 置き換える ADR

この決定で、次の部分を置き換える。

- [root ADR 0451](0451-import-listed-names-without-a-namespace.md) の、`golem fmt` の書き換えと、その不変条件（I5）と境界の表の行。
- [root ADR 0458](0458-rename-listed-imports-with-as.md) の、`golem fmt` の書き換えと、その不変条件（I6）と境界の表の行。
- [root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) の、`golem fmt` によるルビと索引の書き換え。
- [root ADR 0542](0542-unify-block-styles-by-target-kind.md) と [root ADR 0573](0573-switch-style-and-index-syntax-on-main-before-v1.md) の、`golem fmt` による `@table-style` の書き換えと、0573 の I2 と境界の表の行。
- [root ADR 0573](0573-switch-style-and-index-syntax-on-main-before-v1.md) の「索引の旧記法は、その実装を含まないバイナリの `golem fmt` で先に移す」。
- [root ADR 0544](0544-retire-index-slash-migration-diagnostics-at-v1.md) の、`golem fmt` による `\/` の正規化。

## 実装しないこと

- `style.toml`、`manifest.toml`、Emet のファイルの移行。
- フォルダーを書いて、その中を探すこと。
- 複数のファイルを一度に置き換えるトランザクション。
- 原稿の版を記録して、当てる規則を自動で選ぶこと。
- LSP のコードアクション。

## 不変条件

ここで、ある規則が「書き換えた箇所」とは、その規則が書き換えたコマンドかブロックの、元の原稿でのソースの範囲である。
二つの AST が「書き換えた箇所のほかで等しい」とは、両方の AST で、書き換えた箇所に当たる部分木を一つの印に置き換えたものが等しいことである。

- I1: どの規則も、二度目に当てても原稿のバイト列を変えない。
- I2: 規則を当てた原稿の AST は、書き換えた箇所のほかで、当てる前の AST と等しい。
- I3: `.gm` の原稿で、`golem fmt` の出力の AST は、仕様の「fmt」の比べ方（エスケープを外せる字を地の文に戻した形）で、入力の AST と等しい。
- I4: `--check` の実行と、手順 1 か 2 で失敗した実行と、diagnostic の表のエラーで止めた実行は、どのファイルのバイト列も変えない。ただし、手順 4 で止めた実行は除く。
- I5: 標準出力のパスは、変わったファイルごとにちょうど一度、対象の順に出る。
- I6: `--rule` を書かない実行は、`index-levels-0511` を当てない。
- I7: 同じ入力からは、同じ書き換えと同じ出力を得る。
- I8: `import-star-0451`、`import-alias-0458`、`table-style-0542`、`index-escape-0544` を当てた本は、当てる前の本と同じ PDF を出し、diagnostic のコードの集まりは、規則が直した旧記法のコード（G03295 と、旧 `@table-style` の G02009）を除いて同じである。
- I9: `ruby-0511` で書き換えたルビの親文字と読みの並びは、[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) の境界の表と、外す前のテストの期待と同じである。`index-levels-0511` で書き換えた索引の段は、コミット `2d17a6aab` のテスト（[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) I9）の期待と同じである。
- I10: 上書きされたコマンドの箇所は、どの規則も書き換えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 旧記法の無いプロジェクト | 何も変えず、何も出さず、終了コード 0 | I2, I5 |
| 二つの章に旧ルビ、一つの取り込みに `*` の無い `@import` | 三つを書き換え、パスを三つ出す | I2, I5, I9 |
| 同じ実行をもう一度 | 何も変えない | I1 |
| 二つめのファイルに構文の誤り | どのファイルも変えず、終了コード 1 | I4 |
| `--check` で旧記法のあるファイルが一つ | パスを一つ出し、終了コード 1、変えない | I4, I5 |
| 同じファイルを `a.gm` と `./a.gm` で書く | 一度だけ処理する | I5 |
| `--rule nope` | 知らない規則の diagnostic、終了コード 1、変えない | I4 |
| `.gm` でないパス、シンボリックリンク、無いパス | それぞれのコード、変えない | I4 |
| 置き換える前に二つめのファイルが変わった | 一つめは置き換え、二つめから止める | I5 |
| 索引に裸の `/` があり、`--rule` を書かない | 段に移さない | I6 |
| `--rule index-levels-0511` で二段の索引 | `sub` に移す | I9 |
| `{ total as total }` | `{ total }` にし、同じ PDF | I8 |
| 同じ表に `@table-style` と `@style` | 書き換えず、notice を一つ | I2 |
| プラグインが `ruby` を上書きしたプロジェクト | ルビを書き換えない | I10 |
| 旧ルビのある原稿に `golem fmt` | ルビを書き換えない | I3 |
| 同じ入力を二度 `--check` | 同じ出力 | I7 |

## 受けいれ条件

- A1: I1 から I10 のテストが通る。
- A2: 仕様書、README、docs/markup.md、マニュアル、診断の一覧、`golem --help` の golden に、`golem migrate` と新しいコードを書き、`golem fmt` による移行の案内を直す。
- A3: 採択のときに、[root ADR 0451](0451-import-listed-names-without-a-namespace.md)、[0458](0458-rename-listed-imports-with-as.md)、[0511](0511-ruby-with-one-reading-and-index-levels-by-name.md)、[0542](0542-unify-block-styles-by-target-kind.md)、[0544](0544-retire-index-slash-migration-diagnostics-at-v1.md)、[0573](0573-switch-style-and-index-syntax-on-main-before-v1.md) のステータスに、置き換える部分を記録する。
- A4: マニュアルの原稿と、samples の原稿に `golem migrate --check` を当て、終了コード 0 であることを確かめる。

## テスト設計

- I1、I2、I4 から I7、I10：golem-cli のテストで、一時フォルダーにプロジェクトを作り、終了コード、標準出力、原稿のバイト列を比べる。
- I1、I2、I9 の規則ごとの性質は、規則を置くモジュール（golem-fmt）のテストで、規則ごとの小さな入力を網羅して確かめる。
  I9 の期待は、[root ADR 0511](0511-ruby-with-one-reading-and-index-levels-by-name.md) の境界の表と、コミット `2d17a6aab` のテストから写す。
- I3：golem-fmt の整形のテストに、五つの書き換えの対象を含む入力を足し、仕様の比べ方で AST が等しいことを確かめる。
- I8：golem-driver のテストで、規則を当てる前と後の本を組んで、PDF と diagnostic のコードを比べる。
- テストの名前は `root ADR 0657 I1: …` の形にする。

## トレードオフ

- `golem fmt` が旧記法を直さなくなるので、書き手は `golem migrate` を一度走らせる必要がある。
  今の案内の文を `golem migrate` に向けて、その手間を減らす。
- 規則を名前で残すので、規則は増えていく。
  一方で、どの版の原稿でも、同じ名前の規則で同じ結果を得られる。
- `index-levels-0511` は、今の `golem fmt` を通した原稿には使えない。
  0544 の実装の後に `golem fmt` を通した旧記法の原稿は、字の `/` と段の区切りの区別を失っており、どの規則でも戻せない。
- 複数のファイルの置き換えはトランザクションにしない。
  途中で失敗したときは、どこまで置き換えたかを標準出力のパスで示す。
  原稿はふつう Git で管理しているので、戻すことは書き手ができる。

## 参考文献

- [golem-fmt ADR 0002](../golem-fmt/adr/0002-remove-verse-migration.md)
