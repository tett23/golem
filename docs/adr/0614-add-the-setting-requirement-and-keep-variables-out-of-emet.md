# ADR 0614: Emet の要求に本の設定を読む `setting` を足し、`@set` と `[vars]` を読む要求は足さない

Status: superseded-pending [{"part":"実装すること の 組み込みのモジュール `Setting`","by":["docs/adr/0616-import-the-golem-library-of-emet-explicitly.md"],"kind":"supplement"}]

## 文脈

ロードマップの未決事項には、Emet の要求について二つの項目がある（[docs/roadmap.md](../roadmap.md) の「未決事項」）。

- **Emet の要求の種類**：利用者の Emet の関数が求められる要求は、ファイルを読む `file` だけである（[root ADR 0161](0161-emet-requirements-and-driver-handlers.md)）。
  書字方向や数の表記のような本の文脈を読む要求を足すかと、利用者がハンドラを書けるようにするかが決まっていない。
- **Emet の関数から `@set` の変数を読むこと**：Emet の関数は `.gm` の `@set` の変数を直接読めず、引数として受け取る（[root ADR 0162](0162-calling-emet-functions-from-gm.md)）。
  読めるようにすると、関数の結果が呼び出しの位置の変数の状態に依存する。
  `manifest.toml` の `[vars]` は呼び出しの位置によらないが、読む要求を足すかは、前の項目とあわせて決めることになっている（[root ADR 0185](0185-project-wide-variables.md)）。

二つの項目は、どちらも「利用者の Emet の関数に、引数のほかに何を読ませるか」という一つの問いである。
この ADR は、二つの項目をまとめて決める。

0161 は、本の文脈を読む要求を v1 に入れず、要望が出たときに修正の ADR で足すとした。
0161 のトレードオフは、その結果として、縦組みかどうかで漢数字にするような関数を書けないことを挙げている。
プラグインは同じ情報を、宣言した本の文脈として受け取れる（[root ADR 0121](0121-host-context-in-plugin-requests.md)）。
0121 の動機は、見本のプラグイン `kansuji` と `auto-tcy` が書字方向を知らずに横組みの本を壊したことだった。
[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) で数の糖衣構文を Emet のフィルタに移したので、同じ必要は Emet のフィルタにも生じる。
フィルタは引数を持たず、文書だけを受け取るので、引数で渡す道もない。

[root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md) は、フィルタからインラインのコマンドを呼ぶ要求 `command` を足した。
`command` は、フィルタと種類の語の無い関数だけが持てる要求で、`manifest.toml` での許可を要しない。
この ADR は `command` を変えない。

## 調査した事項

コードは手元の main の `d1c48f0b6` で読んだ。
このコミットは、まだ GitHub に push していない。

### 要求の種類と範囲

利用者の `.emet` が書ける要求の種類は `file` だけである。
型の検査は、種類の一覧を `requirementKinds = ["file"]` で持ち、一覧にない種類を E05100 にする（[`requirementKinds`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L510-L511)、[`reqOf`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L524-L534)）。
`reqOf` は、同梱の命令の範囲（`scBundled`）でだけ、driver のエフェクトの名前を要求として読む。
`file` に引数が一つでないときは E02101 である（[golem-emet の仕様書の「要求」](../golem-emet/specifications.md#要求)）。
`manifest.toml` の `[functions.requires]` では、`file` のほかのキーがどれも G03101 になる（[`manifestCode`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-project/src/Golem/Project/Manifest.hs#L615)）。

同梱の命令のエフェクトは八つあり、その中に `bindings` と `context` がある（[`HostEffect`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Host.hs#L86-L106)）。
[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md) の表では、`bindings` の `lookupValue` が現在の位置で見える値を返し、`@set` の実装が使う。
`context` は、書誌情報、引用キー、チャネル、適用中の体裁などを返す。
どちらも、同梱の命令の入口ごとに許したものだけが使える（[`permits`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet.hs#L209-L224)）。
利用者の `.emet` に `<bindings>` や `<context>` を書くと、`reqOf` の分岐から E05100 になる。

### ハンドラ

評価器のハンドラは、ファイルの中身を返す `handleFile` と、ノードと呼び出しの位置を返す二つの欄を持つ（[`Handlers`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L177-L185)）。
`File.read` は `handleFile` を引き、無ければ E05104 にする（[`File.read`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L520-L523)）。
golem-evaluate は、`[functions.requires]` のファイルから作ったハンドラを、コマンド、式、フィルタの関数の表に渡す（[`requirementHandlers` の使用](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L265-L267)）。
`golem svg` の図形の評価は、ハンドラを何も渡さない（[`drawingHandlers`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L846-L847)）。
`golem repl emet` の式の評価も、ハンドラを何も渡さない（[`evalExpressionLimited`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L214-L217)）。
図形の評価は、`golem build` が読むプロジェクトの入力を使わない（[root ADR 0584](0584-export-standalone-svg-drawings.md)、[`evaluateDrawingManuscript`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L792-L796)）。

### 本の文脈の値

プラグインに渡す本の文脈は、`writing-mode` と `vertical-numbers` の二つである（[`contextNames`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-plugin/src/Golem/Plugin.hs#L170-L171)）。
golem-evaluate は、二つの値を `style.toml` から `hostContext` で作る（[`hostContext`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L202-L207)）。
`[page]` が無ければ `horizontal`、`[numbers]` の `vertical` が無ければ `kanji` で、レイアウトが使う値と同じである（0121 の「要求」）。
`vertical-numbers` の値は、`kanji`、`kanji-digits`、`tcy`、`auto`、`auto-digits` の五つである（[仕様書の「本の文脈」](../specifications.md#本の文脈)）。
プラグインが文脈を宣言したときだけ、LSP が監視するファイルに `style.toml` を加える（[`contextFiles`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L282-L283)）。

`.gm` の式からも、書字方向は読めない。
式文脈の予約された名前空間は `meta`、`vars`、`doc` の三つで、どれも書字方向と数の表記を持たない（[docs/markup.md](../markup.md) の「数の規則」の節の、予約された名前空間の一覧）。
そのため、コマンドの関数にも、書字方向を引数で渡す手段が無い。

### `@set` の変数

`@set` の変数はファイル単位で有効で、ほかのファイルからは `@import` を通してだけ見える（[仕様書](../specifications.md) の「定義の取り込み」の節の名前のスコープ）。
同じ名前を二度 `@set` すると G02024 である。
手元の `golem`（0.1.0-rc4）の `golem check` で、`@set x = 1` の行より前の `[= x]` が G02002（未定義の名前）になり、後の `[= x]` が通ることを確かめた。
したがって、同じ名前の値は、ファイルと位置によって、未定義か、ファイルごとに違う値になる。

`@set` の変数の参照は、LSP の名前の変更（[root ADR 0454](0454-rename-set-variables-in-the-language-server.md)）と、使われていない変数の検査（G05002）が数える。
どちらも、原稿の中に書いた参照を数える（[仕様書](../specifications.md#set-の変数の名前の変更) と、[仕様書](../specifications.md#lint) の G05002）。

### 組み込みのモジュールの名前

組み込みのモジュールは `List`、`String`、`File`、`Inline`、`Block`、`Layout` の六つである（[`builtinModuleNames`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L165-L166)）。
利用者の型やコンストラクタがこの名前と重なると E02104 である（[型の検査](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L446)）。
マニュアルの見本 `manual/functions/intro/records.emet` は `data Book` を定義している。
リポジトリの `.emet` に、`Setting` という名前の型やコンストラクタは無い（`rg '\bSetting\b' -g '*.emet'` が何も返さない）。

### 使っていないコード

E05111 は、`git grep E05111` が何も返さず、使われていない。
E05109 は 0570 が、E05110 は 0608 が使う。
`<set "x">` や `<vars "x">` のような一覧にない種類は、今も E05100 である（[`reqOf`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L524-L534)、[docs/diagnostics.md](../diagnostics.md#e05100)）。
[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)（`accepted-pending`）は、監査したコードを原因ごとに分け、段階ごとに番号を割り当て直す。

## 実装すること

### 要求 `setting`

利用者の Emet に、本の設定を読む要求の種類 `setting` を足す。
`setting` は、`file` と同じく、読む設定の名前を文字列のリテラルで一つ持つ（`setting "writing-mode"`）。
名前は、プラグインの本の文脈と同じ `writing-mode` と `vertical-numbers` の二つとする。

```haskell
pub filter "auto-numbers" autoNumbers :: Blocks -> <setting "writing-mode", command> Blocks
digitsFor :: Nat -> <setting "writing-mode"> String
```

- 二つの要求は、種類と名前がどちらも等しいときに同じとする。
  0161 の集合、合成、伝わり方、使わない要求の info（E05108）は、`file` と同じに当てる。
- 名前が二つのどちらでもなければ、新しい E05111 をその要求の位置に出す。
  種類は分かっているので、E05100 は出さない。
- 名前が一つでない（`<setting>`、`<setting "a" "b">`）ものは、`file` と同じく E02101 とする。
- 種類の語の有無と種類（`pub inline`、`pub block`、`pub fn`、`pub filter`、種類の語の無い関数）によらず、どの関数も `setting` を持てる。
  値は本の全体で一つに決まり、どの入口でも渡せるためである。
- `setting` は `manifest.toml` の `[functions.requires]` に書かず、E05104 の対象にしない。
  読むのは本が自身で決めた設定で、プロジェクトの外の入力を増やさないためである。
  `[functions.requires]` に `setting` のキーを書けば、今のとおり G03101 である。

名前に要求を持たせるのは、メンテナーが `file` で選んだ形（0161 の「決めたことの記録」の「ファイルの名前を要求にすること」）に合わせるためである。
シグネチャを読めば、関数がどの設定に依存するかが分かる。

### 組み込みのモジュール `Setting`

組み込みのモジュール `Setting` を足し、次の型と値を置く。

```haskell
pub data WritingMode = Horizontal | Vertical
pub data VerticalNumbers = Kanji | KanjiDigits | Tcy | Auto | AutoDigits
pub writingMode :: <setting "writing-mode"> WritingMode
pub verticalNumbers :: <setting "vertical-numbers"> VerticalNumbers
```

- `Setting.writingMode` と `Setting.verticalNumbers` は引数の無い関数で、参照したときに要求が生じる（0161 の「引数のない関数」）。
- 値は、プラグインに渡す文脈と同じく、`hostContext` が `style.toml` から作る値を写す。
  `horizontal` は `Setting.Horizontal`、`kanji-digits` は `Setting.KanjiDigits` のように、`-` で区切った語の頭を大文字にしてつなぐ。
- 型を文字列にしないのは、値の綴りの誤りを型の検査で見つけるためである。
  文字列なら、`"vertcal"` との比較が常に偽になるだけで、誤りが出ない。
- `Setting` は組み込みのモジュールの名前の一覧と、エディタの補完の一覧に入る。
  要求の列の中の補完には `setting` を足す（[`emetCompletions`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Ide.hs#L96-L98)）。
- 利用者の型とコンストラクタの名前に `Setting` を使うと、今の規則のとおり E02104 になる。

### ハンドラ

`Handlers` に、二つの設定の値を持つ欄を足す。
評価のどの入口も、この欄に本の設定の値を渡す。
値の無いハンドラで `setting` の関数を評価する経路は作らない。

- `golem build`、`golem check`、LSP の評価は、`hostContext` と同じ `style.toml` の値で欄を埋める。
  コマンド、式、フィルタ、区切りの関数のどの入口にも同じ値を渡す。
- `golem svg` の図形の評価は、`--style` で渡したファイルの値で、省いたときは組み込みの既定（`horizontal` と `kanji`）で欄を埋める。
  `golem svg` は、`--style` が無ければ組み込みの設定を読み込む（0584、[`golem svg` の体裁の読み込み](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-driver/src/Golem/Driver.hs#L194-L198)）。
- `golem repl emet` の式の評価は、組み込みの既定（`horizontal` と `kanji`）で欄を埋める。
  REPL は今も `[functions.requires]` のファイルを読まず、プロジェクトの入力を使わない。
  REPL の結果を、起動したディレクトリの `style.toml` の有無で変えないためである。
- [root ADR 0610](0610-emet-book-filters-over-the-whole-document.md) の本のフィルタ（`pub book`）を採るときは、本のフィルタを呼ぶ段にも、ほかの入口と同じ `style.toml` の値を渡す。
- 同梱の命令の範囲の `context` エフェクトとは別の要求である。
  利用者の `setting` は、同梱の命令のハンドラも IR の受け入れの権限も受け取らない（0570 の I6 のまま）。

### 決定性と再評価

`setting` の値は、評価の前に `style.toml` から決まり、ファイルと呼び出しの位置によらない。
同じ原稿、同じ `.emet`、同じ `[functions.requires]` のファイル、同じ `style.toml` からは、同じ出力と同じ diagnostics を得る。
並列の評価と逐次の評価でも同じである。

LSP は、読み込んだ `.emet` のどれかのシグネチャが `setting` を要求しているとき、`style.toml` を監視するファイルに加える。
プラグインのための集合 `contextFiles`（0121）に、プラグインの宣言かシグネチャの要求のどちらかがあれば加える形にする。
`style.toml` が変われば、プロジェクトを評価し直す。
エディタの未保存の `style.toml` を使わないことは、0121 と同じである。

### `@set` の変数を読む要求を足さない

利用者の Emet に、`@set` の変数を読む要求を足さない。
関数は、今のとおり変数を引数で受け取る（`[= book.total(prices)]`）。
理由は次の三つである。

- 同じ引数の呼び出しが、ファイルと位置によって違う値を返すことになる。
  調査した事項のとおり、同じ名前が位置によって未定義になり、ファイルごとに違う値を持つ。
  [root ADR 0160](0160-emet-function-language-core.md) は Emet の関数を純粋なものとした。
  `file` と `setting` は本の全体で一つに決まる値を読むので、関数の結果は引数とその値で決まるが、`@set` を読めば呼び出しの位置でも変わる。
- フィルタには呼び出しの位置が無い。
  フィルタはファイル一つの評価を終えた文書を受け取るので、どの位置の変数の状態を見せるかを別に決めることになる。
  ファイルの末尾の状態を見せれば、コマンドの関数とフィルタで同じ要求の意味が違う。
- 名前の変更（0454）と使われていない変数の検査（G05002）は、原稿の中の参照の字句を数える。
  関数が名前の文字列で変数を読むと、この二つは参照を見落とし、使っている変数を G05002 にするか、名前の変更で読みを壊す。

同梱の命令が `bindings` で `@set` の値を読むことは、0570 のまま変えない。
`bindings` を利用者の範囲で使えないことも変えない。

### `[vars]` を読む要求を足さない

利用者の Emet に、`[vars]` を読む要求も足さない。
`[vars]` は呼び出しの位置によらないので、上の一つめの理由は当たらない。
足さない理由は次の二つである。

- 値の型が `.emet` だけでは決まらない。
  `[vars]` の値は文字列、整数、真偽値、日付、配列、表のどれでもよい（0185 の「値に書ける型」）。
  読む要求の型は `manifest.toml` を読まないと決まらず、`.emet` の型の検査が `manifest.toml` に依存する。
  `setting` は値の型を Golem が決めるので、この問題が無い。
- 今ある手段で足りる。
  コマンドと式の関数には `vars.<名前>` を引数で渡せる。
  フィルタに渡したい値は、`[functions.requires]` に並べたファイルに書き、`File.read` で読める。

0185 は、`vars` を Emet の組み込みの値として見せる案を、同じ `.emet` を別のプロジェクトで使うと結果が変わるという理由で退けた。
この ADR は、その理由に加えて、型の検査の閉じ方を理由にする。

### 利用者のハンドラ

利用者がハンドラを書けるようにはしない。
0161 と 0570 が「実装しないこと」に挙げた利用者のハンドラを、この ADR でも入れない。

利用者の範囲の要求（`file`、`setting`、`command`）は、どれも driver に値を求める操作で、関数の中で制御を移す操作（例外、生成）を持たない。
読む操作のハンドラを利用者が書くことは、関数に値を引数で渡すことと同じ表現力しか足さない。
`setting` を使う関数を試したいときは、値を引数に取る純粋な関数と、`Setting.writingMode` を渡す薄い関数に分ければよい。
ハンドラを書けるようにするには、評価器に継続の捕捉を足し、手数の数え方と決定性の検査を広げることになる。
その費用に見合う使い道が、今は無い。

### 誤りのコード

| コード | 重大度 | 原因 |
| --- | --- | --- |
| E05111 | エラー | 要求 `setting` の名前が、読める設定の名前でない |

メッセージは `知らない設定の名前です: <名前>（読める設定: vertical-numbers、writing-mode）` とする。
位置は、シグネチャのその要求である。
シグネチャに知らない名前が二つあれば、要求ごとに一つずつ出す。
[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md) は段階ごとに番号を割り当て直すので、この ADR と 0547 のどちらかを実装するときに、E05111 の番号を 0547 の対応表と突き合わせ、使用中の番号として扱うか割り当て直すかを決める。

E05111 を E05100 と分けるのは、原因と直し方が違うからである。
E05100 は種類が一覧に無いことを、E05111 は種類は正しく名前が一覧に無いことを表す。
`file` のパスが誤っているときに G03003 を出して E05100 を出さないのと同じ扱いである。

ほかの誤りは今のコードを使う。

- `setting` の名前が一つでないものは E02101。
- シグネチャに無い `setting` の要求を使うと E05101。
- 一つの列に同じ `setting` の要求を二度書くと E05102。
- 閉じた列で使わない `setting` の要求は E05108（info）。

### 仕様書、マニュアル、ロードマップ

- `docs/specifications.md` の「関数の要求」に、`setting` の要求、二つの名前、`Setting` のモジュール、`[functions.requires]` に書かないこと、LSP が `style.toml` を監視することを書く。
  `@set` と `[vars]` を読む要求を持たないことと、その理由を一文ずつ書き、この ADR へのリンクを付ける。
- `docs/golem-emet/specifications.md` の「要求」と「組み込みのモジュール」に、`setting` の検査、E05111、`Setting` の型と値を書く。
- `docs/diagnostics.md` に E05111 の節を足す。
- 利用者のマニュアルの Emet の要求の節に、`setting` の使い方を書く。
- `docs/roadmap.md` の「未決事項」から、「Emet の要求の種類」と「Emet の関数から `@set` の変数を読むこと」の二つを消す（`roadmap` スキルの手順）。

### ステータスの記録

採択したら、[root ADR 0161](0161-emet-requirements-and-driver-handlers.md) のステータスの配列に、次の二つの要素を足す。
0161 は本の文脈を読む要求を「実装しないこと」に挙げ、修正の ADR で一覧に足すとしていたので、どちらも補足とする。

```text
{"part":"要求の一覧","by":["docs/adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md"],"kind":"supplement"}
{"part":"実装しないこと","by":["docs/adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md"],"kind":"supplement"}
```

[root ADR 0185](0185-project-wide-variables.md) は、`vars` を読む要求を足すかを要求の種類の未決事項に残したので、次の要素を足す。

```text
{"part":"実装すること の Emet","by":["docs/adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md"],"kind":"supplement"}
```

## 実装しないこと

- `writing-mode` と `vertical-numbers` のほかの設定を `setting` で読むこと。
  `language` と出力の媒体は、0121 の「候補の名前」と同じ理由で入れない。
  足すときは、この ADR の修正の ADR で足す。
- `style.toml` の全体や任意のキーを読むこと。
- `@set` の変数、`[vars]`、`meta`、`doc` を読む要求。
- 利用者が書くハンドラ。
- `setting` の値を関数ごとや章ごとに変えること。
  Golem は本ごとに一つの書字方向を持つ（0121 の「実装しないこと」）。
- 同梱の命令の `context` エフェクトを、利用者の範囲に開くこと。
- 要求 `command`（0608）の範囲を変えること。

## 不変条件

- I1: `Setting.writingMode` と `Setting.verticalNumbers` の値は、どのプロジェクトでも、同じ `style.toml` からプラグインに渡す `writing-mode` と `vertical-numbers` の値に対応する。
- I2: `setting` を要求する関数を同じ引数で呼んだ結果と diagnostics は、呼び出したファイルと位置によらず等しい。
- I3: シグネチャの `setting "<名前>"` は、名前が `writing-mode` か `vertical-numbers` のときは E05111 を出さず、そのほかの名前では、要求ごとに E05111 をちょうど一つ出し、E05100 を出さない。
- I4: `setting` の要求は、`[functions.requires]` の有無と中身によらず、E05104 を出さない。
- I5: 利用者の `.emet` のシグネチャに書いた `<bindings>`、`<context>`、`<set "x">`、`<vars "x">` は、どれも E05100 になる。
- I6: `setting` を要求する関数が無く、`Setting` という名前の型もコンストラクタも定義しないプロジェクトの出力と diagnostics は、この ADR の前と等しく、LSP が監視するファイルは、この ADR で増えない。
- I7: `setting` を要求する関数があるプロジェクトでは、LSP は `style.toml` の変更で評価し直し、新しい値で diagnostics を公開し直す。
- I8: 並列の評価と逐次の評価は、`setting` を使うプロジェクトで、同じ出力と diagnostics を返す。
- I9: `setting` の要求は、0161 の検査に `file` と同じく従う。
  列の無い関数で使えば E05101、一つの列に二度書けば E05102、閉じた列で使わなければ E05108 になる。
- I10: `golem repl emet` の式の評価では、`setting` の値は、起動したディレクトリによらず組み込みの既定（`Setting.Horizontal` と `Setting.Kanji`）である。

境界の入力は次のとおりである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `style.toml` に `[page]` も `[numbers]` も無い本で `Setting.writingMode` と `Setting.verticalNumbers` を読む | `Setting.Horizontal` と `Setting.Kanji` | I1 |
| `[page]` の `writing-mode = "vertical"` と、`[numbers]` の `vertical` の五つの値のそれぞれ | `Setting.Vertical` と、五つのコンストラクタのそれぞれ | I1 |
| 同じ `setting` の関数を、二つの章と、`@set` の前後と、フィルタから呼ぶ | どの呼び出しも同じ値と diagnostics | I2 |
| `<setting "writing-mode">`、`<setting "vertical-numbers">` | 誤りなし | I3 |
| `<setting "language">` | E05111 を一つ。E05100 なし | I3 |
| `<setting "language", setting "medium">` | E05111 を二つ | I3 |
| `<setting>`、`<setting "writing-mode" "x">` | E02101 | I3 |
| `[functions.requires]` が無い本で `setting` を要求する関数を呼ぶ | E05104 なし | I4 |
| `[functions.requires]` に `setting = ["writing-mode"]` を書く | G03101 | I4 |
| 利用者の `.emet` の `<bindings>`、`<context>`、`<set "x">`、`<vars "x">` | それぞれ E05100 | I5 |
| `setting` を使わない今の fixture のすべて | この ADR の前と同じ出力と diagnostics | I6 |
| LSP で、`setting` を使う関数がある本の `style.toml` を横組みから縦組みに書き換える | 評価し直し、縦組みの値で diagnostics を公開し直す | I7 |
| LSP で、`setting` を使う関数が無い本の `style.toml` を書き換える | この ADR の前と同じ振る舞い | I6 |
| `setting` を使うフィルタを当てた三つの章を並列と逐次で組む | 出力と diagnostics が一致する | I8 |
| `golem repl emet` で `Setting.writingMode` と `Setting.verticalNumbers` を評価する。縦組みの `style.toml` があるディレクトリで起動しても同じ | `Setting.Horizontal` と `Setting.Kanji` | I10 |
| 列の無い関数で `Setting.writingMode` を参照する。`<setting "writing-mode", setting "writing-mode">`。閉じた列の `<setting "vertical-numbers">` を使わない | E05101、E05102、E05108（info） | I9 |

## 受けいれ条件

- A1: 縦組みで漢数字、横組みで算用数字を返すフィルタを `Setting.writingMode` で書き、同じ原稿を `style.toml` の書字方向だけ変えて `golem build` で組むと、縦組みの本に漢数字が、横組みの本に算用数字が出る。
- A2: `golem svg` で `setting` を使う図形の関数を書き出すと、`--style` を省けば横組みの値で、`--style` に縦組みの `style.toml` を渡せば縦組みの値で評価される。
- A3: 仕様書、golem-emet の仕様書、diagnostic の一覧、マニュアルが `setting`、`Setting`、E05111 を書き、ロードマップの二つの未決事項が消えている。

## テスト設計

テストを先に書き、`setting` と `Setting` が無いために失敗することを確かめてから実装する。
テストの名前は `root ADR 0614 I<番号>: ` か `root ADR 0614 A<番号>: ` で始める。

golem-emet のテストでは、次のことを確かめる。

- `root ADR 0614 I3: …`：境界の表の `setting` の記法の行を、型の検査に通す。
  E05111 の数、位置、メッセージに読める名前の一覧が出ること、E05100 が出ないことを確かめる。
- `root ADR 0614 I5: …`：利用者の範囲の `<bindings>`、`<context>`、`<set "x">`、`<vars "x">` が、それぞれ E05100 になることを確かめる。
- `root ADR 0614 I9: …`：境界の表の I9 の行を型の検査に通し、E05101、E05102、E05108 がそれぞれ一つ出ることを確かめる。
- `root ADR 0614 I2: …`：`Setting.writingMode` を読む関数を、二つの設定の値を持つハンドラで評価し、ハンドラの値だけで結果が決まることを確かめる。
- `root ADR 0614 I10: …`：`golem repl emet` の式の評価で、`Setting.writingMode` と `Setting.verticalNumbers` が `Setting.Horizontal` と `Setting.Kanji` を返すことを確かめる。

golem-evaluate のテストでは、次のことを確かめる。

- `root ADR 0614 I1: …`：境界の表の `style.toml` の七つの組（既定、縦組み、`vertical` の五つの値）で、`Setting` の値と `hostContext` の値が対応することを確かめる。
- `root ADR 0614 I2: …`：二つの章、`@set` の前後、フィルタから同じ関数を呼び、結果と diagnostics が等しいことを確かめる。
- `root ADR 0614 I4: …`：`[functions.requires]` の無い本で E05104 が出ないことと、`setting` のキーが G03101 になることを確かめる。
- `root ADR 0614 I6: …`：`setting` を使わない本の監視するファイルの集合に `style.toml` が入らないことを確かめる。
  今ある fixture の出力が変わらないことは、今あるテストで確かめる。
- `root ADR 0614 I8: …`：`setting` を使うフィルタの fixture を決定性の検査に加え、二度組んだ結果と、並列と逐次の結果が一致することを確かめる。

golem-lsp のテストでは、`root ADR 0614 I7: …` として、`setting` を使う関数がある本の `style.toml` を書き換えると、diagnostics が公開し直されることを確かめる。

golem-driver のテストでは、`root ADR 0614 A1: …` と `root ADR 0614 A2: …` として、上の受けいれ条件の二つの CLI の振る舞いを確かめる。
A3 は、文書の差分を読んで手で確かめる。

## トレードオフ

`setting` を足すと、Emet の関数とフィルタは書字方向と数の表記に応じて振る舞いを変えられる。
プラグインと同じ情報を同じ値で受け取るので、プラグインと Emet の関数は同じ本で同じ分岐をする。
その代わり、`setting` を使う関数の結果は `style.toml` に依存し、同じ `.emet` を別の本で使うと結果が変わる。
依存はシグネチャの要求に現れるので、関数を読めば分かる。

`setting` を `[functions.requires]` で許可させないので、本を作る側の責任者は、関数が書字方向を読むかを `manifest.toml` だけでは確かめられない。
`file` は外のファイルを読ませるので許可を要するが、`setting` は本が自身で決めた値を読むだけなので、許可の手間を省いた。
許可を求める案は「メンテナーが決めること」に挙げた。

`@set` と `[vars]` を読む要求を足さないので、変数を使う関数の呼び出しは引数を書く分だけ長くなる。
フィルタは、`[vars]` の値を直接読めず、同じ値をファイルに書くことになる。
その代わり、関数の結果は引数と本の全体で一つの値だけで決まり、名前の変更と使われていない変数の検査が今のまま正しく働く。

`Setting` という組み込みのモジュールの名前を一つ予約するので、利用者は `Setting` という型やコンストラクタを作れなくなる。
リポジトリの中にこの名前を使う `.emet` は無い。

## メンテナーが決めること

本文は推奨の案で書いてある。
違う案を採れば書き換える。

1. **足す要求**：推奨は、`setting` を足し、名前を `writing-mode` と `vertical-numbers` の二つにすることである。
   退けた案の一つは、`.gm` の式に書字方向を読む名前空間を足し、引数で渡すことである。
   フィルタには引数が無いので、フィルタの必要を満たせない。
   もう一つは、名前を持たない要求 `<setting>` で二つの値を読ませることである。
   記法は短いが、関数がどちらの値に依存するかをシグネチャから読めなくなり、`file` の形とそろわない。
2. **値の型**：推奨は、`Setting.WritingMode` と `Setting.VerticalNumbers` の閉じた型にすることである。
   退けた案は、`style.toml` に書く字の文字列を返すことである。
   綴りの誤りが誤りにならない。
3. **モジュールと種類の名前**：推奨は、モジュールを `Setting`、要求の種類を `setting` とすることである。
   退けた案は `Book` と `book` である。
   マニュアルの見本が `data Book` を定義しており、E02104 で壊れる。
   `Context` と `context` は、同梱の命令のエフェクト `context` と名前が重なり、意味が違う。
4. **`[functions.requires]` での許可**：推奨は、許可を要しないことである。
   退けた案は、`[functions.requires]` に `setting = ["writing-mode"]` を書かせることである。
   依存が `manifest.toml` にも現れるが、外の入力を読まない要求に、`file` と同じ手間を課す。
5. **`golem svg` と `golem repl emet` での値**：推奨は、`--style` の値、省けば組み込みの既定を使うことである。
   退けた案は、`golem svg` では `setting` を使う関数を誤りにすることである。
   図形が書字方向で形を変えることは少ないが、同じ関数を本と単体の書き出しで共有できなくなる。
   `golem repl emet` も、推奨は組み込みの既定である。
   退けた案は、起動したディレクトリのプロジェクトの `style.toml` を読むことである。
   同じ式の結果が起動した場所で変わり、REPL が `[functions.requires]` のファイルを読まないこととそろわない。
6. **`@set` の変数を読む要求**：推奨は、足さないことである。
   退けた案は、`set "名前"` の要求を足し、呼び出しの位置で見える値を返すことである。
   その案では、フィルタにはファイルの末尾の状態を見せ、呼び出しの位置への依存を、シグネチャの要求と LSP のホバーで示すことになる。
   それでも、同じ引数で結果が変わることと、名前の変更と G05002 が参照を見落とすことは残る。
7. **`[vars]` を読む要求**：推奨は、足さないことである。
   退けた案は、`vars "名前"` の要求を足し、値を Emet の値に写すことである。
   値の型が `manifest.toml` で決まり、`.emet` の型の検査が `.emet` の中で閉じなくなる。
8. **利用者のハンドラ**：推奨は、持たないことである。
   退けた案は、Koka のようにハンドラで要求を処理して消せるようにすることである。
   読む操作だけの要求では引数で渡すのと同じ表現力しか足さず、評価器に継続の捕捉が要る。

## 参考文献

- [root ADR 0121](0121-host-context-in-plugin-requests.md)：プラグインが本の文脈を宣言して受け取る。
- [root ADR 0160](0160-emet-function-language-core.md)：Emet の関数の言語の核。
- [root ADR 0161](0161-emet-requirements-and-driver-handlers.md)：Emet の関数の要求と driver のハンドラ。
- [root ADR 0162](0162-calling-emet-functions-from-gm.md)：`.gm` から Emet の関数を使う。
- [root ADR 0185](0185-project-wide-variables.md)：プロジェクト全体の変数。
- [root ADR 0454](0454-rename-set-variables-in-the-language-server.md)：`@set` の変数の名前の変更。
- [root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)：同梱の命令の型付きエフェクト。
- [root ADR 0584](0584-export-standalone-svg-drawings.md)：図形を単体の SVG に書き出す。
- [root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md)：糖衣構文を Emet のフィルタで書く。
- [root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md)：要求 `command`。
- Daan Leijen, "Koka: Programming with Row Polymorphic Effect Types", *MSFP 2014*, EPTCS 153, pp. 100–126.
- Gordon Plotkin and Matija Pretnar, "Handlers of Algebraic Effects", *ESOP 2009*, LNCS 5502, pp. 80–94.
