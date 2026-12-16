# ADR 0658: Emet の Golem のライブラリを prelude として自動で取り込み、空の取り込み `import M ()` で外す

Status: discarded

## 文脈

Emet のファイルは、Golem のライブラリのモジュールを使うたびに、`import Golem.Inline` などの行をファイルごとに書いている。
[root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md) が、Golem の API を言語の核から分け、取り込んだファイルでだけ見えるように決めたためである。
言語の核を Golem から切り離すことは、今も要る。
一方で、Golem のプロジェクトの `.emet` はほとんどが Golem の API を使うので、取り込みの行は書き手の手間になっている。

この ADR は、Golem のプロジェクトの `.emet` では、Golem のライブラリのモジュールをすべて、prelude として自動で取り込む。
言語の核と Golem のライブラリの区別は残し、取り込みの行を省けるようにするだけである。
あわせて、取り込みの後に空の括弧を書く形 `import M ()` を足し、その取り込みを「何も取り込まない」意味にする。
prelude で見えているモジュールも、この形で外せる。
`import Golem.Prelude ()` は prelude の全体を外し、`import Golem.Inline ()` は `Golem.Inline` だけを外す。

## 調査した事項

確かめたコミットは、local main の `17c15be2d482920300b0b3e437e83270010fd0c0` である。

### 今の取り込み

- Golem のライブラリのモジュールは、`Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting` の六つである（docs/golem-emet/specifications.md の「組み込みのモジュール」）。
  取り込んだモジュールの名前は、名前の最後の語で修飾して使う（`Inline.text`）。
  `Golem.Inline` を取り込むと型の別名 `Inlines` が、`Golem.Block` を取り込むと `Blocks` が見える。
- 取り込みの誤りは次のとおりである。
  - E02100：知らないモジュールの名前（`import Golem`、`import Golem.Foo`、`import List`）。
  - E02108：同じ Golem のモジュールを二度取り込んだ行ごとに一つ（[root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md) I9）。パスの取り込みでは、取り込んだ公開の名前が重なるときに、名前ごとに出す（`Golem.Emet.Check` の `importCollisions`）。
  - E02110：取り込んでいないモジュールの修飾名か別名を書いた箇所ごとに一つ。
  - lint の E07101：使っていない取り込み。
- 検査器は、取り込みの行なしで見えるモジュールの集合 `scGolem` を scope に持ち、ファイルの取り込みの行の分を和集合で足す（[`checkModuleWith`](https://github.com/tett23/golem/blob/17c15be2d482920300b0b3e437e83270010fd0c0/modules/golem-emet/src/Golem/Emet/Check.hs#L509-L512)）。
  集合の初めの値は呼び出し側が決める。
  `loadProgram` が読むファイルでは空、REPL ではすべてのモジュールである（`Golem.Emet` の `preImported`）。
  同梱の `<bundled>/Host.emet` と `<bundled>/Commands.emet` は、`loadProgram` の外で、空の集合から検査する（`checkBundledSources`）。
  `<builtin>/` の組み込みのソースは、取り込みの規則の対象にしない。
- `loadProgram` で `.emet` を読む入り口は、`.gm` の `@import`、フィルタと本のフィルタ、`style.toml` の区切りの `function`、`golem svg` の原稿と `--entry`、LSP、lint である。
- エディタでは、補完が `Golem.Emet.Ide` の `golemSeen` で、ファイルの取り込みの行だけを見て、見えるモジュールを決める。
  tree-sitter の文法（tools/editors/tree-sitter-emet/grammar.js）と TextMate の文法（emet.tmLanguage.json）も、取り込みの行を読む。

### 文法と名前

- 文法の `Import` は、`import` の後に文字列のパスか、モジュールの名前だけを読む（[`Emet.hpeg`](https://github.com/tett23/golem/blob/17c15be2d482920300b0b3e437e83270010fd0c0/modules/golem-emet/grammar/Emet.hpeg#L132-L134)）。
  取り込む名前の並びは書けない。
- 組み込みのモジュールと同じ名前の型やコンストラクタ（`Inline` など）と、組み込みの型と同じ名前の別名（`Inlines`、`Blocks`）は、取り込みの有無によらず、すでに E02104 である。
  そのため、prelude で見える名前が、書き手の定義した名前と新たにぶつかることは無い。
- リポジトリの `.emet` には、`import Golem.Inline` が 27 行、`import Golem.Block` が 17 行、`import Golem.File` が 8 行、`import Golem.Layout` が 7 行ある（`rg '^\s*import ' -g '*.emet'`）。
- Haskell では、`import Prelude ()` が暗黙の Prelude を外す（Haskell 2010 Language Report, 5.6.1）。
  Haskell は同じモジュールの取り込みを何度書いても誤りにしない。
  Emet は、同じ Golem のモジュールの二度の取り込みを行ごとに E02108 にし、パスの二度の取り込みは公開の名前が重なるときだけ名前ごとに E02108 にしている（公開の名前の無いファイルを二度取り込んでも何も出ない）。
- Emet のコンパイラは、Golem とは別に作られている。
  この ADR の構文の追加は、そのコンパイラにも同じく入れる必要がある。

## 実装すること

### prelude

- `loadProgram` が読む `.emet` のファイルは、検査を始めるときに見える Golem のモジュールの集合を、六つのモジュールすべてにする。
  これを Golem の prelude と呼ぶ。
  `loadProgram` の入り口（上の調査の一覧）は、どれも同じに扱う。
- 同梱の `<bundled>/Host.emet` と `<bundled>/Commands.emet` には prelude を当てず、今の取り込みの行も残す。
  `<builtin>/` の組み込みのソースの扱いは変えない。
- REPL は、今までどおりすべてのモジュールが見える状態から始める。
  REPL に書いた空の取り込みは、ファイルと同じ規則で、見えるモジュールを外す。
- prelude で見える名前と使い方は、六つを `import Golem.X` で取り込んだときと同じである。
  修飾の語、型の別名 `Inlines` と `Blocks`、`File.read` の要求の検査は変わらない。
- 取り込みは今までどおり推移しない。

### 空の取り込み `import M ()`

- 文法の `Import` の二つの形（文字列のパスとモジュールの名前）のどちらにも、後ろに空の括弧 `()` を置く形を足す。
  括弧の中には何も書けず、名前を書けば構文の誤り（E01100）である。
  括弧のあいだの空白とコメントは読む。
- モジュールの名前に書ける名前は、Golem のライブラリの六つと `Golem.Prelude` である。
  `Golem.Prelude` は、六つをまとめて指す名前で、修飾の語（`Prelude.x`）は持たない。
  ほかの名前（`import Golem.Foo ()`、`import List ()`）は、今までどおり E02100 である。
- ファイルで見える Golem のモジュールの集合は、次の順で決める。
  1. ファイルに `import Golem.Prelude ()` があれば空の集合から、無ければ六つのモジュールから始める。
  2. `import Golem.X ()` のモジュールを除く。
  3. 括弧なしの `import Golem.X` のモジュールを足し、括弧なしの `import Golem.Prelude` があれば六つを足す。
  取り込みの行の順は、集合に関わらない。
- `import "パス" ()` は、そのファイルの公開の名前を一つも取り込まない。
  取り込む先のファイルは今までどおり読み込んで検査し、その diagnostic も出す。

### diagnostic

ここで「同じもの」とは、同じ Golem のモジュールか、同じパスである。
`import Golem.Prelude` と `import Golem.Prelude ()` は、`Golem.Prelude` という一つのものの二つの形として数える。

- 同じものを括弧のある形と無い形の両方で取り込んだら、そのものにつき一つ、新しいエラーのコード `取り込みと空の取り込みを両方書いています` を出す。
  位置は、後に現れた形の最初の行である。
  取り込むか外すかが矛盾していて、二度の取り込みとは原因が違うためである。
- 括弧なしの `import Golem.Prelude` と `import Golem.X ()` を両方書いたときも、六つを足す行と X を外す行が矛盾するので、`Golem.X` につき一つ、同じ新しいコードを `import Golem.X ()` の最初の行に出す。
  `import Golem.Prelude ()` と括弧なしの `import Golem.X` の組は、全体を外してから一つを戻す書き方なので、誤りにしない。
- 同じものを同じ形で k 行（k ≥ 2）書いたときの E02108 は、次のとおりである。
  - Golem のモジュール（`Golem.Prelude` を含む）は、形ごとに、その形の二つめより後の行ごとに一つ、合わせて k − 1 個出す。今の規則（[root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md) I9）を、括弧つきの形にも当てたものである。
  - 括弧つきのパスも、同じく k − 1 個出す。
  - 括弧なしのパスは、今までどおり、重なった公開の名前ごとに出す。
- 見えるモジュールの集合は、誤りのあるときも、「空の取り込み」の節の手順のとおりに決める。
- prelude で見えるモジュールを括弧なしで取り込んだ行は、誤りにしない。
  そのモジュールを一つも使っていなければ、今までどおり lint の E07101 とする。
- 空の取り込みの行と `import Golem.Prelude` は、E07101 の対象にしない。
- 見えないモジュールを使ったときは、今までどおり E02110 とする。

### エディタと整形

- 補完、ホバー、名前の変更は、上の集合で見えるモジュールを使う。
  `golemSeen` は、prelude と空の取り込みを含めて集合を求める。
- AST の取り込みの宣言に、空の括弧かどうかの印を足す。
  `golem fmt`、名前の変更、アウトライン、色付けは、この印を保つ。
  LSP のファイル名の変更は、空の取り込みのパスも書き換え、括弧を保つ。
  REPL が宣言を表示するときも、括弧を落とさない。
- `golem fmt` は、空の取り込みを、`import`、名前かパス、`()` のあいだに空白を一つ置き、括弧の中を空にした形に整える。
- tree-sitter の文法と TextMate の文法に、空の括弧を足す。

### 文書

次を書き直す。

- docs/golem-emet/specifications.md の「組み込みのモジュール」「Golem のライブラリの取り込み」「エディタ」、E02100 の一覧。
- docs/golem-emet/grammar.md の `Import`。
- docs/specifications.md の「関数の言語 Emet」、lint（E07101）、補完の節、ファイル名の変更の節。
- docs/diagnostics.md の E02108（行ごとに出る原因を書き足す）、E02110、E07101 と、新しいコード。`golem explain` の埋め込み。
- マニュアルの Emet の章と付録、diagnostic の付録、取り込みの行を載せた例。
- README の Emet の例（あれば）。

samples と examples の `.emet` の `import Golem.X` の行は残す。

### ステータスの記録

採択のときに、[root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md) のステータスに、次の部分を置き換えることを記録する。

- 「Golem のライブラリと言語の核」のうち、Golem のライブラリは取り込んだファイルでだけ見えるという決まり。
- 「取り込みの書き方」の、取り込みの形と E02100 の対象（`Golem.Prelude` と空の括弧を足す）。
- 「REPL と図の入り口」の、`golem svg --entry` の原稿に取り込みが要るという決まり。
- 「エディタ」の、取り込んだときだけ修飾の語を補完するという決まり。
- 不変条件の I1、I4、I5、I6 と、境界の表の「取り込みが無く」で始まる行。I5 は `Golem.Prelude` を受け付けることで、I6 は REPL の空の取り込みで外せることで変わる。

## 実装しないこと

- 取り込む名前を選ぶ並び（`import Golem.Prelude (Inline)`）と、名前を除く形（`hiding`）。
- prelude の中身を `manifest.toml` で変えること。
- 言語の核のモジュール（`List`、`String`、`Symbol` など）の扱いの変更。
- prelude で見えるモジュールの不要な `import Golem.X` を知らせる新しい lint。
- samples と examples の取り込みの行を消すこと。

## 不変条件

- I1: ファイルで見える Golem のモジュール（「空の取り込み」の節の集合）の修飾名と別名は、E02110 を出さない。
- I2: ファイルで見えない Golem のモジュールの修飾名と別名は、書いた箇所ごとに E02110 を一つ出す。
- I3: 取り込みの行の順を入れ替えても、見える Golem のモジュールの集合と、diagnostic のコードの多重集合は変わらない。
- I4: 取り込みは推移しない。prelude を外したファイル A が、prelude を当てたファイル B を取り込んでも、A で見えないモジュールの修飾名は E02110 になる。
- I5: `import "パス" ()` は、そのパスの公開の名前を一つも見せず、取り込む先のファイルの diagnostic は、括弧なしで取り込んだときと同じである。
- I6: 括弧のある形と無い形の両方で取り込んだもの（括弧なしの `Golem.Prelude` と括弧つきの `Golem.X` の組では `Golem.X`）ごとに、新しいコードがちょうど一つ出る。
- I7: Golem のモジュールか括弧つきのパスを、同じ形で k 行書いたとき、その形の行に E02108 がちょうど k − 1 個出る。
- I8: prelude を当てたファイルで、括弧なしで取り込んだモジュールを使わなければ、E07101 がその行に一つ出る。空の取り込みの行には E07101 は出ない。
- I9: 取り込みの行を一つも書かないファイル F の diagnostic のコードの多重集合は、F の前に `import Golem.Prelude ()` と六つの `import Golem.X` を書き足したファイルの diagnostic のコードの多重集合と、E07101 を除いて等しい。位置は、書き足した行の数だけずらすと等しい。
- I10: 同梱の命令の検査の結果と、組み込みのコマンドの出力は、この ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 取り込みの行が無く `Inline.text` を使う | E02110 を出さない | I1, I9 |
| `import Golem.Prelude ()` だけを書き、`Inline.text` を使う | E02110 を一つ | I2 |
| `import Golem.Prelude ()` と `import Golem.Inline` を書き、`Inline.text` を使う | diagnostic なし | I1 |
| 上の二行を逆の順に書く | 同じ結果 | I3 |
| `import Golem.Inline ()` を書き、`Inline.text` と `Block.para` を使う | `Inline.text` にだけ E02110 | I1, I2 |
| prelude を当てたファイルに `import Golem.Inline` を書き、`Inline` を使わない | E07101 を一つ | I8 |
| `import Golem.Prelude ()` を二行 | E02108 を一つ | I7 |
| `import Golem.Inline` を三行 | E02108 を二つ | I7 |
| `import Golem.Inline` と `import Golem.Inline ()` | 新しいコードを一つ、`Inline` は見える | I1, I6 |
| `import Golem.Inline`、`import Golem.Inline ()`、`import Golem.Inline ()` | 新しいコードを一つ、E02108 を一つ | I6, I7 |
| `import Golem.Inline` と `import Golem.Inline ()`、`import Golem.Block` と `import Golem.Block ()` | 新しいコードを二つ | I6 |
| `import Golem.Prelude` と `import Golem.Inline ()` | 新しいコードを一つ、`Inline` は見える | I1, I6 |
| `import "a.emet"` と `import "a.emet" ()` | 新しいコードを一つ | I6 |
| `import "a.emet" ()` で、a の公開の名前を使う | 知らない名前の diagnostic | I5 |
| `import "a.emet" ()` で、a に型の誤り | a の型の誤りを出す | I5 |
| prelude を外した A が、prelude の B を取り込み、`Block.para` を使う | A に E02110 | I4 |
| 同梱の Host.emet と Commands.emet | 前と同じ検査の結果 | I10 |

`import Golem.Foo ()` の行の E02100 と、`import Golem.Prelude (Inline)` の E01100 は、今の規則の続きであり、この ADR の不変条件では確かめない。

## 受けいれ条件

- A1: I1 から I10 のテストが通る。
- A2:「文書」の節に挙げた文書に、prelude と空の取り込みと新しいコードを書く。
- A3: samples と examples のビルドが、この変更の前と同じ PDF を出す（取り込みの行は残すので、変わらない）。マニュアルは、diagnostic を出さずに組めることを確かめる。

## テスト設計

- I1 から I4、I6 から I9：golem-emet のテストで、取り込みの行の組（無い、`Golem.Prelude ()`、`Golem.Prelude`、`Golem.X ()`、`Golem.X`、同じ行の繰り返しとその組み合わせ、行の順の入れ替え）と、六つのモジュールの修飾名を使う式の組を網羅して検査する。
  期待は、「空の取り込み」の節の集合の定義と、diagnostic の節の規則から計算して比べる。
  I9 は、同じファイル F と、F の前に `import Golem.Prelude ()` と六つの取り込みを書き足したファイルを、どちらもこの ADR の規則で検査し、コードの多重集合と、ずらした位置を比べる。
- I5：パスの取り込みの二つの形で、公開の名前の見え方と、取り込む先の diagnostic を比べる。
- I10：golem-emet の同梱の命令の既存のテストが、変わらず通ることを確かめる。
- 文法：`import Golem.Prelude ()`、`import "a.emet" ()`、`( )`、括弧の中のコメント、`(Inline)` の解析のテストを足す。
- 整形：`import Golem.Prelude  (  )` を整えた結果のテストを足す。
- A3：golem-driver の既存の samples のビルドのテストが、変わらず通ることを確かめる。
- テストの名前は `root ADR 0658 I1: …` の形にする。

## トレードオフ

- 書き手は、Golem の API を取り込みの行なしで使えるようになる。
  一方で、[root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md) が挙げた「ファイルの行から依存が読める」性質は弱まる。
  修飾の語（`Inline.`、`Block.`）がモジュールを示し、依存を行で示したいファイルは `import Golem.Prelude ()` と取り込みの行で示せるので、この性質は書き手が選べる。
- prelude を外す手段を、取り込みの一般の形（空の取り込み）にしたので、Emet の文法が変わる。
  別に作っている Emet のコンパイラにも、同じ構文を入れる必要がある。
- Haskell と違い、同じものの二度の取り込みと、取り込みと空の取り込みの矛盾は誤りにする。
  どちらの行が有効かを、書き手に推測させないためである。
- 括弧の中に名前を書く形は足さない。
  足せば、取り込む名前の並びの規則（重なり、知らない名前）を決める必要がある。
  要る場面が出たら、別の ADR で決める。

## 参考文献

- [root ADR 0616](0616-import-the-golem-library-of-emet-explicitly.md)
- Haskell 2010 Language Report, 5.6.1 "The Prelude Module"
