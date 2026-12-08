# ADR 0616: Emet の Golem の API を Golem ライブラリとして明示して取り込む

Status: accepted-pending

## 文脈

Emet の `.emet` には、組み込みのモジュールが七つ、`import` なしで見えている。
`List`、`String`、`File`、`Inline`、`Block`、`Layout`、`Symbol` である。
`List` と `String` は [root ADR 0160](0160-emet-function-language-core.md) が、`Inline` と `Block` は [root ADR 0162](0162-calling-emet-functions-from-gm.md) が、`File.read` は [root ADR 0161](0161-emet-requirements-and-driver-handlers.md) が、`Layout` は [root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md) が決めた。

七つのうち、`Inline`、`Block`、`Layout`、`File` は Golem の API である。
`Inline` と `Block` は Golem の意味論 IR を表し、`Layout` は Golem の図版を表し、`File.read` はプロジェクトのファイルと `manifest.toml` の要求に結び付く。
一方で、`List` と `String` は、言語の一般の道具である。

メンテナーは、Emet を Golem から独立した言語にすると決めている。
Emet のコンパイラはすでに動き始めていて、一般の標準ライブラリは Emet の側で作る。
そのため、Golem に固有の API は Golem のライブラリにまとめ、使うファイルが明示して取り込む形にする。
暗黙に見える名前は、どのファイルがどの Golem の API に依るかを、ファイルの頭から読めなくする。

メンテナーは、次の三つを決めた。

- Golem のライブラリにするのは、Golem に固有のものだけにする。
- 取り込みの書き方は `import Golem.Inline` とする。
- REPL は、Golem のライブラリをすべて取り込んだ状態で始める。

## 調査した事項

ローカルの main（`dfa398987aa533c400e53de44ca35c23c9e0149e`）のコードと、`e49dfb20d46cacf700af580d4463f20676e01701` の文書で確かめた。
二つのコミットで、`modules/golem-emet` と `modules/golem-cli` は同じである。

### 組み込みのモジュールの今の形

- 七つのモジュールの本体は `builtinSources` にあり、それぞれ `<builtin>/X.emet` のパスを持つ（[Builtins.hs#L31-L40](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Builtins.hs#L31-L40)）。
  組み込みのソースは互いの名前を使う。
  `<builtin>/Inline.emet` は `Blocks` を、`<builtin>/Block.emet` は `Inline.Span` と `Inlines` を使う（[Builtins.hs#L157](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Builtins.hs#L157)、[Builtins.hs#L345-L351](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Builtins.hs#L345-L351)）。
- 検査器の scope は、取り込んだファイル（`scImports`）と組み込みのモジュール（`scBuiltins`）を別に持つ（[Check.hs#L144-L149](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L144-L149)）。
  どのファイルの scope にも、組み込みのモジュールがすべて入る（[Emet.hs#L456](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet.hs#L456)）。
- `M.x` の修飾名は、値の位置（[Check.hs#L963-L969](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L963-L969)）、型の位置（[Check.hs#L499](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L499)）、コンストラクタの位置（[Check.hs#L992](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L992)）で、それぞれ `scBuiltins` を引く。
  値の位置では、無いモジュールは E02100（「未定義のモジュール M です」）、無い名前は E02100、公開されていない名前は E02105 である。
- `File.read` は、`scBuiltins` を引く前に名前で特別に扱われ、値として使うと E05107 になる（[Check.hs#L951](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L951)、[Check.hs#L1032-L1041](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L1032-L1041)）。
- 型の別名 `Inlines` と `Blocks` は、`Inline` と `Block` のモジュールの型を指し、どのファイルでも見える（[Check.hs#L185-L186](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L185-L186)）。
- IR の型は、`<builtin>/Inline.emet#Inline` のようなパスのキーで見分ける（[Check.hs#L169-L171](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L169-L171)）。
- 組み込みのモジュールの名前の一覧は、検査器と補完の二か所に別々に書いてあり、名前の変更は検査器の一覧を使う（[Check.hs#L165-L166](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L165-L166)、[Ide.hs#L87-L88](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Ide.hs#L87-L88)）。
  別名の一覧（`Inlines`、`Blocks`、`Varargs`）は、検査器、補完、名前の変更の三か所にある（[Ide.hs#L106](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Ide.hs#L106)、[Rename.hs#L224-L225](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Rename.hs#L224-L225)）。
- 同梱の `<bundled>/Host.emet` は組み込みのモジュールの scope で、`<bundled>/Commands.emet` はそれに `Host` を足した scope で検査する（[Emet.hs#L179-L180](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet.hs#L179-L180)）。

### 今の import

- 文法は `import "パス"` だけである（[Emet.hpeg#L131-L132](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/grammar/Emet.hpeg#L131-L132)）。
  `Import` は宣言の一つで、書く位置の制限は無い。
  AST の `DImport` はパスの文字列を持つ（[Syntax.hs#L73](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Syntax.hs#L73)）。
- 取り込んだ公開の名前は、名前空間を付けずに見える（[root ADR 0160](0160-emet-function-language-core.md) の「実装すること の 宣言」）。
- 取り込みは推移しない（[root ADR 0160](0160-emet-function-language-core.md)）。
- 同じパスを二度取り込むと、公開された名前ごとに E02108 が出る（[Check.hs#L406-L427](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L406-L427)）。
- 使っていない `import "パス"` は、lint の E07101（エラー）である（[Lint.hs#L66-L72](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Lint.hs#L66-L72)）。
- REPL は `golem repl emet` で、式に許す要求の集合は空である（`docs/specifications.md` の REPL の節）。
  そのため、REPL で `File.read "x"` は E05101 になる。

### 書き直しの量

`git ls-files '*.emet'` の 58 本のうち、`Inline`、`Block`、`Layout`、`File` のどれかを修飾名で使うファイルを `rg` で数えた。
`Inline` は 25 本、`Block` は 13 本、`Layout` は 7 本、`File` は 7 本である。
別名の `Blocks` だけを使うファイルが、ほかに 2 本ある（`examples/driver/emet-samples/fn/filters.emet`、`tools/editors/test/sample.emet`）。
Haskell のテストの文字列に埋めた Emet にも、修飾名を使うものが golem-driver、golem-emet、golem-lsp、golem-cli にある。
`docs/audits/2026-11-06-evidence/range.emet` は記録なので変えられず、それを読むテストとスクリプトは無い（`rg -n 'range\.emet|2026-11-06-evidence' --glob '!docs/audits/**'` が 0 件）。

### 文書の食い違い

`docs/golem-emet/specifications.md` の E02104 の対象の一覧（63 行）は、組み込みのモジュールに `Layout` を挙げていない。
コードの一覧（[Check.hs#L166](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-emet/src/Golem/Emet/Check.hs#L166)）は `Layout` を含む。

## 実装すること

### Golem のライブラリと言語の核

組み込みのモジュールを、Golem のライブラリと言語の核に分ける。

| 分け | 中身 | 見え方 |
| --- | --- | --- |
| Golem のライブラリ | `Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.File` | 取り込んだファイルでだけ見える |
| 言語の核 | モジュール `List`、`String`、`Symbol`、組み込みの型、コンストラクタ `True`、`False`、`Nothing`、`Just`、関数 `div`、型の別名 `Varargs` | 今のまま、どのファイルでも見える |

[root ADR 0614](0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md) の `Setting` は、0614 を実装するときに `Golem.Setting` として Golem のライブラリに足す。
それまでは、Golem のライブラリは上の四つである。
この ADR で「Golem のライブラリのモジュール」と書くときは、その時点でコードにあるモジュールのすべてを指す。

`Symbol` のモジュールは、言語の核に置く。
`Symbol` の型が言語の核にあり、`Symbol.name` はその型の値を文字列にするからである。

言語の核は、Emet の一般の標準ライブラリができたときに、Emet の側の ADR で取り込みの形を決め直す。
この ADR は言語の核の見え方を変えない。

### 取り込みの書き方

`import` の後に、`Golem.` で始まるモジュールの名前を書ける。

```text
import Golem.Inline
import Golem.Block
import "functions/emoji-names.emet"
```

- 文法は、`import` の後に、今の文字列のパスか、大文字で始まる語を `.` でつないだモジュールの名前を取る。
  小文字で始まる語（`import golem.inline`）は、今の構文の誤りと同じに扱う。
  書く位置の制限は、今の `import "パス"` と同じく設けない。
- AST の `DImport` は、パスとモジュールの名前のどちらかを持つ形にする。
- 受け付けるモジュールの名前は、Golem のライブラリのモジュールだけである。
  ほかの名前（`import Golem`、`import Golem.Foo`、`import Golem.Inline.Text`、`import Inline`、`import List`）は、どれも E02100 とし、メッセージは「取り込めるモジュール <名前> はありません」とする。
- 取り込んだモジュールは、名前の最後の語（`Inline`）を修飾に使って参照する（`Inline.call`、`Inline.Inline`、`Inline.Text`）。
  今の `.emet` の修飾名は変えずに済む。
- `Golem.Inline` を取り込むと、型の別名 `Inlines` が見える。
  `Golem.Block` を取り込むと、型の別名 `Blocks` が見える。
  別名は今の別名と同じ型を指す。
- 同じモジュールを一つのファイルで二度取り込むと、二度めの `import` の行に E02108 を一つ出す。
  メッセージは「Golem.Inline を二度取り込んでいます」の形とする。
  パスの取り込みのように名前ごとに出すと、一つの誤りが公開の名前の数だけ出るからである。
- 取り込みは推移しない。
  取り込んだファイルが `Golem.Inline` を取り込んでいても、取り込む側で `Inline.x` を書くには、取り込む側でも `Golem.Inline` を取り込む。
  取り込んだ関数が `Inlines` を返すとき、その値を受け渡すだけなら取り込みは要らない。
  型の名前を書くか、モジュールの関数かコンストラクタを書くときに取り込みが要る。
- 使っていない `import Golem.X` は、`import "パス"` と同じく lint の E07101 とする。

### 取り込まずに使ったときの誤り

Golem のライブラリのモジュール `Golem.X` を取り込んでいないファイルで、`X.名前` か `X` の別名を書くと、書いた箇所ごとに新しい E02110（エラー）を一つ出す。

- 値の位置、型の位置、コンストラクタとパターンの位置のどれでも同じに出す。
- メッセージは「Golem.Inline を取り込んでいません（import Golem.Inline を書いてください）」の形で、モジュールの名前を入れる。
- 位置は、その修飾名か別名の位置である。
- E02100 と分けるのは、原因が違うからである。
  E02100 は名前がどこにも無いことを、E02110 は名前はあるが取り込みが無いことを表す。
- 取り込んだモジュールに無い名前（`Inline.cal`）は、今のまま E02100 とする。
- 取り込まずに書いた `File.read` は、E02110 だけを出し、E05107 と E05101 を出さない。
  取り込みが無いことが先の原因で、要求と値としての使い方は、取り込んだ後に初めて意味を持つからである。
- シグネチャの型に E02110 があるときは、そのシグネチャについて、種類の検査（E06101 など）を出さない。
  型が決まらないまま種類を判定すると、派生の誤りになるからである。

[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md) は段階ごとに番号を割り当て直すので、この ADR と 0547 のどちらかを実装するときに、E02110 の番号を 0547 の対応表と突き合わせ、使用中の番号として扱うか割り当て直すかを決める。

### 名前の重なり

`Inline`、`Block`、`Layout`、`File`、`Setting` は、取り込むかどうかによらず、利用者の型とコンストラクタの名前に使えない（E02104）。
後から取り込みを足したときに、名前の意味が変わらないようにするためである。
`Inlines` と `Blocks` も、今のまま E02104 の対象とする。

### 組み込みのソースと同梱の命令

- `<builtin>/` の組み込みのソースは、取り込みの規則の対象にしない。
  今のまま、前に検査したモジュールと別名が見える scope で検査する。
  組み込みのソースどうしが互いの型を使うので、取り込みにすると循環（E02103）になりうるからである。
- 同梱の `<bundled>/Host.emet` と `<bundled>/Commands.emet` は、使う Golem のライブラリを `import Golem.X` で取り込む。
  `Host` は今のまま `Commands.emet` だけに見え、取り込みの対象にしない。

### REPL と図の入り口

- REPL（`golem repl emet`）は、Golem のライブラリのモジュールをすべて取り込んだ状態で始める。
  対話で式を試す場所で、取り込みの行を書く手間を省くためである。
  - REPL の式に許す要求の集合は空のままなので、`File.read` は今のまま E05101 になる。
  - REPL で明示して `import Golem.Inline` を書いたときは、誤りにしない。始めの取り込みは書いた行ではないからである。
  - REPL で `import "lib.emet"` したファイルの中は、ほかのファイルと同じく取り込みが要る。
- `golem svg --entry` などで入り口に渡す `.emet` は、ほかのファイルと同じく取り込みが要る。

### 内部の形

- IR の型のキー（`<builtin>/Inline.emet#Inline` など）は変えない。
  値と IR の変換とシリアライズの形は変わらないので、プラグインの ABI の版は上げない（[root ADR 0052](0052-plugin-abi-version-bump-rule.md)）。
- Golem のライブラリのモジュールの名前、言語の核のモジュールの名前、別名の一覧を、検査器の一か所に置く。
  補完と名前の変更は、その一覧を使い、自分では文字列のリテラルで持たない。

### エディタ

- 補完：`import Golem.` の後に、Golem のライブラリのモジュールの名前を出す。
  `.` の無い位置では、言語の核のモジュールの名前と、そのファイルが取り込んだ Golem のライブラリのモジュールの名前と別名だけを出す。
  `Inline.` の後の補完は、そのファイルが `Golem.Inline` を取り込んでいるときだけ出す。
- アウトライン：`import Golem.X` を、`import "パス"` と同じくモジュールの項目として出す。
- ファイルの名前の変更：`import Golem.X` は書き換えない。
- 色付け：`import Golem.X` の `Golem.X` を、修飾名と同じ `namespace` として色付けする。
- tree-sitter の文法（`tools/editors/tree-sitter-emet/grammar.js`）に、モジュールの名前の取り込みを足す。

### 移行

取り込みの規則は、一度に入れる。
警告の期間は置かない。
Golem は v1.0.0 より前で、Emet の利用者はまだ少ないからである。

- リポジトリの `.emet`（`extensions/`、`examples/`、`manual/`、`scripts/`、`tools/`）と、テストの文字列に埋めた Emet に、使う Golem のライブラリの `import` の行を足す。
- `docs/audits/` の記録は変えない。
- 次のリリースのリリースノートの「互換を壊す変更」に、取り込みが要るようになったことと、足す行の例を書く。

### 文書

- `docs/golem-emet/specifications.md` の「組み込みのモジュール」の節を、Golem のライブラリと言語の核に分けて書き直し、取り込みの書き方、E02110、二度の取り込みの E02108、E07101 の扱いを書く。
  E02104 の対象の一覧に、抜けている `Layout` を足す。
- `docs/golem-emet/grammar.md` の `Import` の規則を、文法に合わせて直す。
- `docs/specifications.md` の Emet の節（`import "パス"` の記述、REPL、補完と色付けの記述）を同じく直す。
- `docs/diagnostics.md` に E02110 の節を足し、E02100 と E02108 の節に、この ADR で足した原因を書く。
  `modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs` を作り直す。
- `manual/appendices/e-errors.gm` に E02110 の項を足す。
- マニュアルの Emet の章（`manual/chapters/11-emet.gm`、`manual/appendices/j-emet.gm`）と `manual-dev` の Emet の章、`extensions/README.md`、`extensions/README.en.md` の例に、取り込みの行を足す。
- `docs/roadmap.md` に、この ADR の項目（未実装）を足す。

### ステータスの記録

採択したら、次の要素を足す。

[root ADR 0160](0160-emet-function-language-core.md) は、型の表で `Inline`、`Block`、`Inlines`、`Blocks` をどのファイルでも見える組み込みの型とした部分を、この ADR で置き換える。
`List` と `String` を `import` なしで使う決まりは変えない。

```text
{"part":"実装すること の 型","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"replace"}
{"part":"実装すること の 宣言","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"}
```

[root ADR 0162](0162-calling-emet-functions-from-gm.md) の `Inline` と `Block`、[root ADR 0161](0161-emet-requirements-and-driver-handlers.md) の `File.read`、[root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md) の `Layout` は、取り込みが要ることを補足する。

```text
0162: {"part":"意味論 IR を表すデータ型","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"}
0161: {"part":"要求の一覧","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"}
0579: {"part":"レイアウト IR の図版","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"}
```

[root ADR 0614](0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md) は、`Setting` を組み込みのモジュールとして足すと決めたので、それを `Golem.Setting` にすることを補足する。

```text
{"part":"実装すること の 組み込みのモジュール `Setting`","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"}
```

## 実装しないこと

- 言語の核（`List`、`String`、`Symbol`、`div` など）を取り込みの対象にすること。
  Emet の一般の標準ライブラリは、Emet の側で作る。
- `import "lib.emet" as X` のような、利用者のファイルを修飾名で取り込む仕組み。
- 取り込みの漏れを自動で直すエディタのコードアクション。
- IR の型のキーと、プラグインの ABI を変えること。

## 不変条件

- I1: Golem のライブラリのモジュール `Golem.X` を取り込んでいないファイルで、`X.名前` か `X` の別名を書くと、書いた箇所ごとに E02110 が一つ、その位置に出る。それ以外の箇所には E02110 は出ない。
- I2: `import Golem.X` を書いたファイルでは、`X.名前` の参照の結果（型、評価の値、誤りのコード）が、この ADR の前の同じ参照の結果と等しい。
- I3: 言語の核の名前の見え方は、取り込みの有無によらず、この ADR の前と同じである。
- I4: 取り込みは推移しない。`Golem.X` を取り込んだファイルを取り込んでも、取り込む側で `X.名前` を書くと E02110 になる。
- I5: Golem のライブラリのモジュールのどれでもない名前を `import` すると、E02100 が一つ出る。
- I6: REPL では、取り込みの行なしで、Golem のライブラリのモジュールの修飾名と別名が E02110 にならない。
- I7: `Inline`、`Block`、`Layout`、`File`、`Setting` を利用者の型かコンストラクタの名前にすると、取り込みの有無によらず E02104 になる。
- I8: 取り込みの規則を入れた後も、同梱の命令で実装した組み込みのコマンドの出力と diagnostics は、入れる前と等しい。
- I9: 同じ Golem のライブラリのモジュールを一つのファイルで二度取り込むと、二度めの行に E02108 がちょうど一つ出る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 取り込みが無く、Golem のライブラリを使わないファイル | 誤り無し | I1, I3 |
| 取り込みが無く、`Inline.text "a"` を一つ書いたファイル | E02110 が一つ | I1 |
| 取り込みが無く、`Inline.text "a"` を二か所に書いたファイル | E02110 が二つ | I1 |
| 取り込みが無く、型の注釈に `Inlines` を書いたファイル | E02110 が一つ | I1 |
| 取り込みが無く、型の注釈に `Inline.Inline` を書いたファイル | E02110 が一つ | I1 |
| 取り込みが無く、パターンに `Inline.Text s` を書いたファイル | E02110 が一つ | I1 |
| 取り込みが無く、`File.read x` を書いたファイル | E02110 が一つ、E05107 と E05101 は無い | I1 |
| 取り込みが無く、`pub filter` のシグネチャに `Blocks` を書いたファイル | E02110 が一つ、E06101 は無い | I1 |
| `import Golem.Inline` と `Inline.text "a"` | 誤り無し、前と同じ値 | I2 |
| `import Golem.Inline` を二度書く | 二度めの行に E02108 が一つ | I9 |
| `import Golem.Inline` と `Inline.cal` | E02100 | I2 |
| `import Golem.Inline` だけで `Block.paragraph` を書く | E02110 | I1 |
| 宣言の後ろに `import Golem.Inline` を書き、`Inline.text "a"` | 誤り無し | I2 |
| `import Golem.Foo` | E02100 が一つ | I5 |
| `import Golem` | E02100 が一つ | I5 |
| `import Golem.Inline.Text` | E02100 が一つ | I5 |
| `import Inline` | E02100 が一つ | I5 |
| `import List` | E02100 が一つ | I5 |
| `List.map` と `String.length` だけを使い、取り込みが無い | 誤り無し | I3 |
| `Golem.Inline` を取り込んだファイルを取り込み、`Inline.text` を書く | E02110 | I4 |
| REPL で `Inline.text "a"` | 値が返る | I6 |
| REPL で `import Golem.Inline` を書いてから `Inline.text "a"` | 誤り無し、値が返る | I6 |
| REPL で `File.read "x"` | E05101（E02110 は無い） | I6 |
| 取り込みの無いファイルで `data Inline = A` | E02104 | I7 |
| 同梱の命令を使う今の golden の入力 | 出力と diagnostics が前と同じ | I8 |

## 受けいれ条件

- A1: I1 から I9 のテストが通る。
- A2: リポジトリの `.emet` と、テストの文字列に埋めた Emet に取り込みの行を足した後、golden と visual の参照の差分が、足した行でずれた `.emet` の中の位置のほかに無い。
- A3: `modules/golem-emet/src/Golem/Emet/Ide.hs` と `Rename.hs` が、モジュールの名前と別名の一覧を文字列のリテラルで持たない（`rg -n '"Inline"|"Inlines"' modules/golem-emet/src/Golem/Emet/Ide.hs modules/golem-emet/src/Golem/Emet/Rename.hs` が 0 件）。

## テスト設計

- テストの名前は `root ADR 0616 I<番号>: …` とする。
- I1、I2、I4、I5、I7、I9 は、golem-emet のテストで、表の入力の `.emet` を検査し、diagnostics のコードと位置を比べる。I2 は、取り込みの前の結果を今の実装の出力から固定した期待値と比べる。
- I3 は、言語の核だけを使う今の golem-emet のテストを、取り込みの行を足さずに通す。
- I6 は、golem-cli の REPL のテストで確かめる。
- I8 と A2 は、今の golem-driver の golden と visual の参照を作り直し、差分を確かめる。
- A3 は、上の `rg` を CI の検査に足さず、実装の PR に出力を記録する。

## トレードオフ

- Golem のライブラリを使うファイルは、取り込みの行が増える。
  代わりに、どのファイルがどの Golem の API に依るかを、ファイルの頭で読める。
- `import Golem.Inline` の修飾に最後の語を使うので、名前の付け替えができない。
  付け替えが要る場面はまだ無いので、仕組みを足さない。
  Golem のライブラリにモジュールを足すたびに、その最後の語は利用者の型とコンストラクタの名前に使えなくなる（E02104）。
  Emet の標準ライブラリが同じ最後の語のモジュールを持ったときの扱いは、Emet の標準ライブラリを入れる ADR で決める。
- 言語の核を今のまま暗黙に残すので、取り込みの規則は二種類になる。
  言語の核は Emet の標準ライブラリに移るときに決め直すので、Golem の側で先に決めない。
- 一度に移すので、利用者の `.emet` は、取り込みの行を足すまで E02110 で止まる。
  E02110 のメッセージが足す行を示すので、直し方は機械的である。
- 二度の取り込みを、パスの取り込みと違って一つの E02108 にするので、二つの取り込みの扱いが分かれる。
  パスの取り込みの扱いはこの ADR では変えない。

## 参考文献

- [root ADR 0160](0160-emet-function-language-core.md)
- [root ADR 0161](0161-emet-requirements-and-driver-handlers.md)
- [root ADR 0162](0162-calling-emet-functions-from-gm.md)
- [root ADR 0052](0052-plugin-abi-version-bump-rule.md)
- [root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)
- [root ADR 0579](0579-draw-emet-gradient-paths-from-ir.md)
- [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md)
- [root ADR 0614](0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)
