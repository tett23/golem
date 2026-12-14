# ADR 0610: 文書の全体を書き換える Emet の本のフィルタ

Status: superseded [{"part":"実装すること","by":[],"kind":"note","note":"golem-lsp の .emet の補完は、種類の語（inline、block、filter、fn）をまだどれも出していないので、book も足さなかった。代わりに、pub book の名前を変えたときに manifest.toml の [[book-filters]] の filter の値を書き換えることと、.emet のファイルの名前を変えたときに [[book-filters]] の function のパスを追うことを足した"}]

## 文脈

Emet の関数は、`.gm` から、インラインのコマンド、ブロックコマンド、式の関数、フィルタとして使える（[root ADR 0162](0162-calling-emet-functions-from-gm.md)）。
このうちフィルタ（`pub filter`）は、プラグインのフィルタと同じく、一つのソースファイルの評価済みの文書を受け取り、書き換えた文書を返す。
フィルタは、ファイル内評価（S0）の中で、ファイルごとに動く。
そのため、フィルタはほかのファイルの文書を見られない。

しかし、本の全体を見なければ書けない書き換えがある。
たとえば、本の全体で最初に出た語にだけルビを振ること、すべての章の用語を集めて巻末に用語の一覧を作ること、章をまたいで表記の揺れを揃えることである。
ファイルのフィルタは、ほかのファイルで語がすでに出たかを知らないので、これらを書けない。

[root ADR 0162](0162-calling-emet-functions-from-gm.md) は、この種類の関数を足さず、足すときの形だけを決めた。
「評価の段階」の節は、文書の全体を書き換える関数を足すときも、意味論 IR のデータ型を使い、種類の語を一つ足すと書いている。
ロードマップの未決事項「Emet の関数で IR を書き換えること」は、どの段階で動かすかと、評価の階層との関係をどう保つかが決まっていないとしている（[docs/roadmap.md](../roadmap.md)）。

この ADR は、その未決事項を決める案である。
メンテナーはまだどの点も決めていない。
本文は推奨の案で書き、決めることを「メンテナーが決めること」に挙げる。

### 用語

この ADR では、次の語を使う。

- **本のフィルタ**：この ADR で足す、文書の全体を受け取って書き換える Emet の関数。`pub book` で宣言する。
- **ファイルのフィルタ**：今の `pub filter` の関数と、プラグインのフィルタ。一つのファイルの文書だけを受け取る。
- **章の並び**：章のファイルの S0 の結果を、`manifest.toml` の章の項目を入れ子の配列を平らにして並べた順に並べたもの。本のフィルタが無ければ、これがそのまま S1 に渡る。
- **S0 の結果**：一つの章のファイルについて、評価、ファイルのフィルタ、パスの宣言の取り出し、正規表現のスタイル、先頭の文字のスタイルを終えた文書。

## 調査した事項

手元の main（d1c48f0b6469225ad47fc21ae5baec72c272a783）で、ソースを読んで確かめた。
このコミットは、まだ GitHub に push していない（`git branch -r --contains d1c48f0b6` の出力が空）。
この節のリンクは、push した後に辿れる。
どれもソースを読んで確かめたもので、ビルドして動かしてはいない。

### ファイルのフィルタを当てる場所

- ファイルの評価は、ブロックを評価した後に、ファイルのフィルタの並びを当てる（[Block.hs の 133–135 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Block.hs#L133-L135)）。
  フィルタが失敗したときは、フィルタを当てる前の文書を使い、失敗の diagnostic を出す（同じ 134 行）。
- フィルタの後に、パスの宣言を取り出し（[137 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Block.hs#L137)）、正規表現のスタイルと先頭の文字のスタイルを当てる（[143 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Block.hs#L143)）。
- ファイルのフィルタの並びは、`[[filters]]` の項目を順にたどる `foldl` であり、失敗した項目から後の項目は当てない（[Plugins.hs の 68–90 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs#L68-L90)）。
  項目の `files` にないファイルは飛ばす。
- `[[filters]]` の項目は、出どころ（プラグインか `.emet`）、フィルタの名前、`files`、値の位置を持つ（[Manifest.hs の 339–347 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-project/src/Golem/Project/Manifest.hs#L339-L347)）。
- Emet のフィルタの手数の上限は、`stepLimit` に、`.gm` の 1 バイトあたり 10000 を足した値である（[Gm.hs の 267–268 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L267-L268)）。
  `stepLimit` は 1 億である（[Eval.hs の 79–80 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L79-L80)）。
- ファイルのフィルタの後に、表スタイルの名前の検査と書き換え（`knownTableStyles`）と、Emet のフィルタを当てたファイルの圏点の補い（`fillFilterKenten`）を当てる（[Block.hs の 135 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Block.hs#L135)）。
  `knownTableStyles` は `Golem.Eval.File.Block` から公開されていない（[Block.hs の 8–16 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Block.hs#L8-L16)）。
- Emet のフィルタの出力は、受け取っていない図版を拒み、`validateDocument` とパスの検査で調べる（[Gm.hs の 296–302 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L296-L302)）。

### S0 の後、S1 の前

- 文書を組み立てる `assembleResults` は、S0 の diagnostic とプロジェクトの diagnostic にエラーがあれば、本を作らない（[Evaluate.hs の 536 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L536)）。
- エラーがなければ、章の並びを作り（[540 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L540)）、区切りの名前を解決し（[541 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L541)）、マスターページの名前を調べ（[543 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L543)）、S1 の `assemble` を呼ぶ（[553 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L553)）。
- 区切りの名前の解決は、フィルタを当てた後に行う（[630 行のコメント](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L630)、[root ADR 0398](0398-styled-separators-in-manuscripts.md)）。
  区切りが Emet の関数のときは、この段で、ドライバのハンドラを渡して Emet の関数を呼ぶ（[655–658 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L655-L658)）。
  つまり、S0 の後、S1 の前に Emet の関数を呼ぶ経路は、今すでにある。
- 言語サーバーが使う `evReassemble` は、ファイルを評価し直した結果から、組み立てを繰り返す（[Evaluate.hs の 150–151 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L150-L151)）。
- ラベルの重複（G04001）は、S1 の `assemble` が、本の全体について調べる（[Assemble.hs の 842 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-assemble/src/Golem/Assemble.hs#L842)）。

### Emet の種類の語

- 関数の種類は `KindInline`、`KindBlock`、`KindFilter`、`KindFn` の四つである（[Syntax.hs の 88–95 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Syntax.hs#L88-L95)）。
- 予約語の一覧は、`pub`、`inline`、`block`、`filter`、`fn` などを持ち、`book` を持たない（[Generated.hs の 28–31 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Generated.hs#L28-L31)）。
- `pub filter` の型が `Blocks -> Blocks` でなければ E06101 とし、フィルタのキーワード引数を E06103、可変長引数を E06105 とする（[Check.hs の 1696–1708 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L1696-L1708)）。
- 要求を許す表は `[functions.requires]` であり、`file` のほかのキーは G03101 になる（[Manifest.hs の 615 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-project/src/Golem/Project/Manifest.hs#L615)）。
- 同じ名前の検査（E06106）は、種類ごとに名前空間を分ける（[Check.hs の 1579–1583 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L1579-L1583)）。
- リポジトリの `.emet`（58 個）に、`book` を名前に使うものは無い（`fd -e emet . | xargs rg -n -w book` は、コメントの中の 3 件と、文字列 `"book"` の 1 件だけを出した）。

### 関係する ADR

- [root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md)（`accepted-pending`）は、フィルタから原稿のコマンドを呼ぶ組み込み `Inline.call` と要求 `command` を足し、`pub inline`、`pub block`、`pub fn` の型の `command` を E05110 とする。
  `command` のハンドラは、ファイルのフィルタを当てるときにだけドライバが渡す。
- [root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)（実装済み）は、フィルタが作ったノードの位置（借りた位置と構成の位置）と、Emet の実行の誤りの位置を決めた。
- [root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)（`accepted-pending`）の改番案（[docs/research/0547-syntax-diagnostic-number-mapping.md](../research/0547-syntax-diagnostic-number-mapping.md)）は、E06107 から E06111 を新しい番号の候補に挙げている。

## 実装すること

### 本のフィルタの種類

Emet の関数の種類に、本のフィルタを足す。
種類の語は `book` とし、予約語に足す（[root ADR 0162](0162-calling-emet-functions-from-gm.md) の「関数の種類」の表に行を足す）。

| 宣言 | 種類 | `.gm` からの使い方 |
| --- | --- | --- |
| `pub book` | 本のフィルタ | `manifest.toml` の `[[book-filters]]` |

```haskell
pub book "first-ruby-in-book" firstRuby :: List Blocks -> List Blocks
pub book "glossary" glossary :: List Blocks -> <file "data/terms.tsv"> List Blocks
```

- `pub book` の型は、`List Blocks -> List Blocks` か、要求の列を付けた `List Blocks -> <...> List Blocks` でなければならない。違えば、今のフィルタと同じく E06101 とする。
- キーワード引数を書けば E06103、可変長引数を書けば E06105 とする。ファイルのフィルタと同じ扱いである。
- 名前は、ファイルのフィルタと同じく、宣言の文字列の名前か、省いたときは関数の名前である。名前の規則は E06100、同じ名前は E06106 で調べる。本のフィルタは、ファイルのフィルタとは別の名前空間を持つ。
- `pub book` の関数も、ほかの `.emet` からは普通の関数として呼べる。
- `pub book` の関数は、`command` のほかのどの要求も持てる。要求のハンドラは、`assembleResults` の段で、S0 のハンドラと同じ値を返すものを渡す。[root ADR 0614](0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md) の要求 `setting` を採るときは、この段のハンドラも、S0 と同じ本の設定の値を渡す。
- `pub book` の関数の型が要求 `command` を持つときは、E05110 とする（[root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md) の「フィルタからコマンドを呼ぶ組み込み」）。本のフィルタを呼ぶ段には、ファイルの評価の文脈が無いので、`command` のハンドラも無いからである。
- `pub` の付いた関数なので、使われていなくても lint（E07100）の対象にしない。

`book` を予約語にするので、`book` を名前に使う利用者の `.emet` は E01102 になる。
v1.0.0 の前の変更として、リリースノートの互換を壊す変更に書く。

### 入力と出力

本のフィルタは、章の並びをブロックの並びの一覧として受け取り、同じ長さの一覧を返す。

- 入力の `k` 番めの要素は、章の並びの `k` 番めのファイルの S0 の結果のブロックの並びである。
- 出力の `k` 番めの要素を、`k` 番めのファイルの文書とする。
- 出力の要素の数が入力と違えば、新しい E06120（エラー）とする。
- ブロックをほかのファイルの要素へ移してよい。移したノードは、自分の原稿の位置を保つ。移した先のファイルの文書として、下の「出力の検査」を受ける。
- 要素を空のブロックの並びにしてよい。

入力と出力の型は [root ADR 0162](0162-calling-emet-functions-from-gm.md) の「意味論 IR を表すデータ型」の `Blocks` であり、新しいデータ型を足さない。
ファイルのパスやメタデータは入力に含めない。

### 動かす段階

本のフィルタは、すべての章のファイルの S0 を終えた後、S1 の前に動かす。
`assembleResults` の中で、章の並びを作った後、区切りの名前の解決の前に、本のフィルタの並びを当てる。

- 本のフィルタは、`manifest.toml` の `[[book-filters]]` の項目の順に、一つずつ当てる。`i` 番めの本のフィルタの入力は、`i - 1` 番めの出力である。
- 一回のビルドで、項目ごとにちょうど一回呼ぶ。
- 本のフィルタは、S0 にエラーがあるときは呼ばない。`assembleResults` が本を作らないので、本のフィルタの出力を使う段が無いからである。
- 本のフィルタの後に、今のとおり、区切りの名前の解決、マスターページの名前の検査、S1 の `assemble` を行う。本のフィルタが作った区切りとマスターページは、その後の段で名前を解決する。本のフィルタが作った見出し、ラベル、注は、S1 で番号と値を得る。
- 本のフィルタが失敗したとき（Emet の実行の誤り、E06120、E06104）は、その diagnostic を出し、その後の本のフィルタを当てず、前の本のフィルタの出力も捨てて、S0 の結果の章の並びで S1 を続ける。ファイルのフィルタが失敗したときに、当てる前の文書を使うのと同じ扱いである。
- 名前とスタイルの検査（下の「出力の検査」の G02017 などの名前の検査）の diagnostic は、失敗として扱わず、出力を使い続ける。ファイルのフィルタの後の同じ検査と同じ扱いである。

本のフィルタは S1 の前に動くので、S1 と S2 の値を読めない。
章番号、ラベルから引く題と番号、ページ番号は、まだ決まっていない。
遅延した値（DeferredRef）は、今のとおり中身の読めない `Inline.Deferred` として渡り、本のフィルタはそれを返すか、別の位置に置くことしかできない。
S1 は本のフィルタの出力から決まり、本のフィルタは S1 の値を読まないので、評価の階層に循環は生じない。

### 出力の検査

本のフィルタの出力の各要素は、ファイルのフィルタの出力と同じ検査を、その要素のファイルの文書として受ける。

- 意味論 IR の不変条件（`validateDocument`）。違反は E06104 とし、誤りのノードごとに一つ、そのノードの位置に出す。
- 入力になかった図版は E06104 とする。図版の画像は S0 で読むので、本のフィルタが作った図版の画像は読まれていないからである。
- パスの宣言（`PathBlock`）は E06104 とする。パスの宣言は S0 でファイルごとに取り出し、番号を付けるので、S0 の後には受け付けられないからである。
- 名前の検査（G02017、G02018、G02021、G02039）と、段落スタイルと表のスタイルの検査（G02047、G02288、G02318）は、その要素のファイルのスタイルで、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の「フィルタの出力の検査」と同じ位置に出す。

- ファイルのフィルタの後と同じく、表スタイルの名前の検査と書き換え（`knownTableStyles`、G02318）と、圏点の補い（`fillFilterKenten`）を、その要素のファイルの評価の文脈で当てる。ファイルのフィルタの出力と本のフィルタの出力が、同じ書き換えを受けるようにするためである。そのために、golem-eval は `knownTableStyles` を定義したモジュールから公開する（製品の経路で使うので、[root ADR 0495](0495-no-src-code-only-for-tests.md) に反しない）。

ラベルの重複（G04001）は、今のとおり S1 が本の全体について調べる。
本のフィルタがラベルを持つブロックを複製すれば、S1 が G04001 を出す。

正規表現のスタイルと先頭の文字のスタイルは、本のフィルタの出力に当て直さない。
入力はすでにそれらを当てた S0 の結果なので、受け取ったまま返したノードは、スタイルを保つ。
本のフィルタが新しく作った地の文には、これらのスタイルは当たらない（「メンテナーが決めること」の 5）。

### 手数と上限

本のフィルタの手数の上限は、`1 億 + 10000 × 章の並びのファイルのバイト数の和` とする。
ファイルのフィルタの上限（[root ADR 0162](0162-calling-emet-functions-from-gm.md)、[root ADR 0124](0124-filter-fuel-by-document-size.md)）の、文書のバイト数を本の全体に広げたものである。
上限は入力だけで決まるので、超えるかどうかは実行の環境によらない。
本のフィルタごとに、上限を一つずつ持つ。
呼び出しの深さの上限は、ほかの Emet の関数と同じである。

### diagnostic の位置

本のフィルタの diagnostic は、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の規則に、次のとおり従う。

- 本のフィルタが作ったノードの位置は、0609 の「フィルタが作ったノードの位置」の規則 1 から 3 を、出力の要素ごとに当てて決める。規則 1 と 2 の「文書」はその要素のファイルの文書であり、規則 3 の「ファイルの先頭」はその要素のファイルの先頭である。
- 本のフィルタを続けて当てるときの借りた位置と構成の位置は、0609 のファイルのフィルタを続けて当てるときと同じに扱う。
- E04100、E04101、E04102 は、0609 の「Emet の実行の誤り」のとおり主の位置を `.emet` に置き、副の位置に、`[[book-filters]]` の項目の `filter` の値の位置を一つ置く。
- E06120 は、主の位置を `[[book-filters]]` の項目の `filter` の値の位置とし、副の位置に `pub book` の宣言の `.emet` の範囲を一つ置く。文言には、入力と出力の要素の数を書く。
- 本のフィルタが呼んだ警告の組み込み（G02348、G02350、G02351）は、[root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md) の「位置を取る警告の組み込み」のとおり、渡された範囲か、組み込みを呼んだ式の `.emet` の範囲に出す。

### マニフェストでの宣言

本のフィルタは、`manifest.toml` の `[[book-filters]]` で当てる。

```toml
[[book-filters]]
function = "functions/glossary.emet"
filter = "glossary"
```

- 項目は `function`（`.emet` のパス）と `filter`（本のフィルタの名前）だけを持つ。どちらも必ず書く。欠けていれば G03001 とする。
- `files` と `plugin` を含め、ほかのキーは、マニフェストのほかの未知のキーと同じく G03001 とする。
- `function` の `.emet` が無ければ G03002、ルートの外なら G03003 とし、位置は `function` の値の始まりとする（0609 の「マニフェストの値の位置」）。
- `.emet` に、その名前の `pub book` の関数が無ければ G03001 とし、位置は `filter` の値の始まりとする。名前が `pub filter` の関数を指すときは、文言に、それがファイルのフィルタであり `[[filters]]` に書くことを添える。
- 逆に、`[[filters]]` の `filter` が `pub book` の関数を指すときも、今の「`.emet` にないフィルタ」の G03001 とし、文言に、それが本のフィルタであり `[[book-filters]]` に書くことを添える。
- 本のフィルタの要求は、ほかの関数と同じく `[functions.requires]` で許す（[root ADR 0161](0161-emet-requirements-and-driver-handlers.md)）。
- `[[book-filters]]` の `.emet` は、`[[filters]]` の `.emet` と同じく、ビルドで読み込み、型を検査する関数の根に加える。

### 決定性

本のフィルタは純粋であり、要求の値も一回のビルドで一つに決まる（[root ADR 0161](0161-emet-requirements-and-driver-handlers.md)）。
本のフィルタは `[[book-filters]]` の宣言の順に一つずつ呼び、並列にしない。
そのため、同じ入力からは、同じ出力のバイト列と同じ diagnostics を得る。
ファイルごとの S0 は、今のとおり並列に評価してよい。

決定性の検査の fixture に、二つの本のフィルタを宣言の順に当てるプロジェクトを加える。

### モジュール

- **golem-emet**：文法（`grammar/Emet.hpeg`）と予約語の一覧に `book` を、`Kind` に `KindBook` を足す。`pub book` の型の検査、`E05110` の対象への `pub book` の追加、本のフィルタを呼ぶ関数（`filterOf` と同じ形で、`List Blocks` を受け取り返すもの）、出力の検査を持つ。整形と色付けに `book` を足す。
- **golem-project**：`manifest.toml` の `[[book-filters]]` を読み、値の位置を集める。
- **golem-eval**：`knownTableStyles` を公開する。
- **golem-evaluate**：`assembleResults` で、章の並びに本のフィルタの並びを当て、要素ごとにそのファイルの評価の文脈（`projectEvalContext`）で出力を検査し、書き換える。`[[book-filters]]` の `.emet` を関数の根に加える。`[[book-filters]]` の名前の検査（G03001）を足す。
- **golem-lsp**：`.emet` の補完に、種類の語 `book` を足す。

golem-* のパッケージのあいだの build-depends は変えない。
golem-evaluate は、今すでに golem-emet と golem-project に依存している。

### 仕様書と diagnostic の一覧

実装のときに、次の文書を変える。

- [docs/specifications.md](../specifications.md)：「.gm から関数を使う」の種類の表に `pub book` を、「フィルタ」の節の後に「本のフィルタ」の節を足す。「実行の範囲」に、本のフィルタが S0 の後、S1 の前に動くことを書く。「評価の階層」に、S0 と S1 のあいだに本のフィルタの段があることを書く。
- [docs/golem-emet/specifications.md](../golem-emet/specifications.md)：予約語と種類の語に `book` を足す。
- [docs/diagnostics.md](../diagnostics/diagnostics.md)：E06120 の節を足す。E06101、E06103、E06104、E06105、E05110、G03001 の節に、本のフィルタの場合を書く。
- [docs/roadmap.md](../roadmap.md)：未決事項の「Emet の関数で IR を書き換えること」を消す（`roadmap` スキルの手順）。

### 新しい diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| E06120 | エラー | 本のフィルタが返した一覧の要素の数が、章の並びのファイルの数と違う |

E06120 は新しいコードであり、`git grep -n "E0612[0-9]"` は何も出さない。
E06107 から E06111 は、[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md) の改番案が候補に挙げているので、避けた。
0547 の改番で、この ADR が使う E06101、E06103、E06105 の原因が別の番号に移ったときは、本のフィルタも同じ原因の新しい番号に従う。

### ステータスの記録

採択したら、次のステータスの配列に要素を足す。

[root ADR 0162](0162-calling-emet-functions-from-gm.md) は、関数を S0 でだけ呼ぶとし、文書の全体を書き換える関数を足さないとした。
この ADR は種類と段階を足し、E06120 を足して E06101、E06103、E06105 を本のフィルタに当てるので、三つの節の補い（`supplement`）とする。

```text
{"part":"関数の種類","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}
{"part":"評価の段階","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}
{"part":"誤りのコード","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}
```

[root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md) は、E05110 の対象を `pub inline`、`pub block`、`pub fn` とした。
この ADR は `pub book` を加えるので、補いとする。
0608 は `accepted-pending` なので、ステータスは `superseded-pending [...]` になる。

```text
{"part":"実装すること の フィルタからコマンドを呼ぶ組み込み","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}
```

[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の位置の規則は、ファイルのフィルタについて書いてある。
この ADR はそれを本のフィルタに広げるので、補いとする。

```text
{"part":"実装すること の フィルタが作ったノードの位置","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}
{"part":"実装すること の Emet の実行の誤り","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}
```

この ADR は、[root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md) の E05110 と位置を取る警告の組み込みに依るので、0608 の後に実装する。

## 実装しないこと

- S1 の後に動く関数と、S1 と S2 の値（章番号、ラベルから引く題と番号、ページ番号）を読む関数。
- プラグインの本のフィルタ。プラグインの ABI を変える別の ADR で決める。
- 章のファイルを足すこと、消すこと、並びを変えること。出力の要素の数は入力と同じでなければならない。
- 本のフィルタの入力に、ファイルのパス、章の項目の設定、メタデータを含めること。
- 本のフィルタの中での `Inline.call`（要求 `command`）。
- 本のフィルタが図版とパスの宣言を作ること。
- 本のフィルタの出力に、正規表現のスタイルと先頭の文字のスタイルを当て直すこと。
- 本のフィルタが `manifest.toml` とスタイルの値を変えること。
- 本のフィルタが返す値の延べの大きさの上限。[root ADR 0612](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md) が、値を返す経路の一つとして、この ADR の手数の上限を使って決める。

## 不変条件

- I1: `[[book-filters]]` が無く、`book` を名前に使う `.emet` も無いプロジェクトでは、S1 に渡る章の並びと diagnostics の並びは、この ADR を実装する前と同じである。
- I2: S0 にエラーが無いビルドでは、`[[book-filters]]` の各項目の本のフィルタがちょうど一回、宣言の順に呼ばれ、`i` 番め（`i ≥ 2`）の入力は `i - 1` 番めの出力に等しい。
- I3: 最初の本のフィルタの入力の要素の数は章の並びのファイルの数に等しく、`k` 番めの要素は `k` 番めのファイルの S0 の結果のブロックの並びに等しい。
- I4: 出力の要素の数が入力と違うとき、E06120 がちょうど一つ出て、S1 に渡る章の並びは S0 の結果の章の並びに等しい。
- I5: S0 にエラーがあるビルドでは、本のフィルタは一度も呼ばれない。
- I6: 同じ入力で二度ビルドすると、成果物のバイト列と diagnostics の並びが一致する。S0 を並列に評価しても逐次に評価しても一致する。
- I7: 本のフィルタの出力の `Inline.Deferred` の値は、どれも入力の `Inline.Deferred` の値のどれかに等しい。
- I8: `pub book` の型が `List Blocks -> List Blocks` でも、要求の列を付けた `List Blocks -> <...> List Blocks` でもなければ、E06101 が出る。
- I9: `pub book` の関数の型が要求 `command` を持てば、E05110 が出る。
- I10: 本のフィルタの手数が `1 億 + 10000 × 章の並びのファイルのバイト数の和` 以下なら E04100 は出ず、それを超えれば E04100 が出る。
- I11: 本のフィルタの出力の要素に、入力に無かった図版か、パスの宣言があれば、そのノードごとに E06104 が出る。
- I12: 本のフィルタについて出る E04100、E04101、E04102、E06104、E06120 の主の位置は、ファイルの先頭でない。0609 の規則 3 に当たる E06104 も、主の位置は構成の位置であり、ファイルの先頭でない。
- I13: `pub book` がキーワード引数を持てば E06103、可変長引数を持てば E06105 が出る。一つの `.emet` の二つの `pub book` が同じ名前を出せば E06106 が出て、同じ名前の `pub filter` と `pub book` には E06106 は出ない。
- I14: `book` を名前に使う `.emet` の宣言、束縛、パターンの変数には、E01102 が出る。
- I15: `[[book-filters]]` の項目が `function` か `filter` を欠くか、ほかのキーを持つか、`filter` が `.emet` の `pub book` を指さないときは、G03001 が出る。`[[filters]]` の `filter` が `pub book` を指すときも G03001 が出る。
- I16: 本のフィルタの出力の要素は、その要素のファイルのスタイルで検査される。移した先のファイルに無い段落スタイルの名前は G02047 になり、ラベルを持つブロックを複製すれば S1 が G04001 を出す。
- I17: `command` のほかの要求を持つ `pub book` は型の検査を通り、その要求に、同じビルドの S0 のハンドラが返すのと同じ値を受け取る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[[book-filters]]` が空 | 今と同じ本と diagnostics | I1 |
| 章のファイルが一つ、本のフィルタが恒等の関数 | 要素の数が 1 の入力を受ける | I3 |
| 章のファイルが三つ、本のフィルタが二つ | 二つめの入力が一つめの出力に等しい | I2, I3 |
| 出力の要素が入力と同じ数 | E06120 は出ない | I4 |
| 出力の要素が一つ多い | E06120 が一つ、S1 は S0 の結果で続く | I4 |
| 出力の要素が一つ少ない | E06120 が一つ、S1 は S0 の結果で続く | I4 |
| 出力の要素の一つが空のブロックの並び | 誤りにならず、そのファイルは空の文書になる | I3, I4 |
| S0 にエラーのある章が一つ | 本のフィルタを呼ばない | I5 |
| 手数がちょうど上限 | E04100 は出ない | I10 |
| 手数が上限を一つ超える | E04100 が `.emet` の位置に出て、副の位置が `filter` の値 | I10, I12 |
| 新しい図版を作る | E06104 がその図版の位置に一つ | I11, I12 |
| `List Blocks -> Blocks` の `pub book` | E06101 | I8 |
| `<command>` を持つ `pub book` | E05110 | I9 |
| 遅延した値を別のファイルの要素へ移す | 移した値は入力の値に等しく、S1 で解決される | I7 |
| 呼び出しの深さが上限を一つ超える | E04101 が `.emet` の位置に出て、副の位置が `filter` の値 | I12 |
| `where` の束縛が自分の値を求める | E04102 が `.emet` の位置に出る | I12 |
| キーワード引数か可変長引数を持つ `pub book` | E06103 か E06105 | I13 |
| 同じ名前の `pub book` が二つ、同じ名前の `pub filter` と `pub book` | 前は E06106、後は誤りにならない | I13 |
| `book` という名前の関数 | E01102 | I14 |
| `[[book-filters]]` に `files` を書く、`filter` が `pub filter` を指す | G03001 | I15 |
| 段落を、その段落スタイルが無いファイルへ移す | G02047 | I16 |
| ラベルを持つブロックを複製する | S1 が G04001 を出す | I16 |
| `<file "x">` を持つ `pub book` | 型の検査を通り、S0 と同じ内容を読む | I17 |

## 受けいれ条件

- A1: 全ての章の用語を集めて最後の章の末尾に一覧を足す本のフィルタを、`extensions/` の外の fixture として書き、PDF の出力に一覧が現れる。
- A2: 本の全体で最初に出た語にだけルビを振る本のフィルタの fixture で、二つめの章の二度めの語にルビが振られない。
- A3: `golem build` を同じ fixture で二度走らせ、成果物のバイト列と diagnostics が一致する。

## テスト設計

テストを先に書き、`pub book` と `[[book-filters]]` が無いためにコンパイルできないか失敗することを確かめてから実装する。

golem-emet のテストでは、次のことを確かめる。

- `root ADR 0610 I8: a pub book of another type is E06101`：`List Blocks -> Blocks`、`Blocks -> Blocks`、`List Blocks -> List Inlines` が E06101 になり、`List Blocks -> List Blocks` と `List Blocks -> <file "x"> List Blocks` が通る。
- `root ADR 0610 I9: a pub book that requires command is E05110`。
- `root ADR 0610 I13: keyword arguments, varargs and names of pub book`：`pub book` のキーワード引数が E06103、可変長引数が E06105、同じ名前の二つの `pub book` が E06106 になり、同じ名前の `pub filter` と `pub book` は誤りにならない。
- `root ADR 0610 I14: book is a reserved word`：`book` を関数、束縛、パターンの変数の名前に使うと E01102 になる。
- `root ADR 0610 I17: a pub book may require anything but command`：`<file "x">` を持つ `pub book` が型の検査を通る。
- `root ADR 0610 I10: the limit of a book filter is the sum of the bytes of the chapters`：上限ちょうどの手数で止まらず、一つ超えれば E04100 になる。
- `root ADR 0610 I11: a figure or a path a book filter makes is E06104`。
- `root ADR 0610 I7: a deferred value a book filter returns is one it received`：任意の章の並びと、遅延した値を並べ替える本のフィルタで確かめる（プロパティテスト）。

golem-project のテストでは、`root ADR 0610 I15: the keys of book-filters` の名前で、`[[book-filters]]` の `function` と `filter` を読み、値の位置を集めること、`files`、`plugin`、未知のキー、欠けたキーが G03001 になることを確かめる。

golem-evaluate のテストでは、次のことを確かめる。

- `root ADR 0610 I1: without book filters the book is unchanged`：今ある決定性の fixture を、`[[book-filters]]` を足さずに組み、本と diagnostics が実装の前の期待と一致する。
- `root ADR 0610 I2: book filters apply once each in their order`：それぞれが最後の章の末尾に自分の名前の段落を一つ足す二つの本のフィルタで、段落がちょうど二つ、宣言の順に並ぶことを確かめる。
- `root ADR 0610 I3: the input of a book filter is the chapters after S0`：ファイルのフィルタと正規表現のスタイルを当てた章を含む。
- `root ADR 0610 I4: a book filter that changes the number of files is E06120`：一つ多い、一つ少ない、同じ数の三つ。
- `root ADR 0610 I5: book filters do not run after an error of S0`。
- `root ADR 0610 I6: book filters are deterministic`：二度組み、並列と逐次でも組み、成果物のバイト列と diagnostics を比べる。
- `root ADR 0610 I12: the diagnostics of a book filter are not at the top of a file`：E04100、E04101、E04102、E06104、E06120 の主の位置と副の位置を確かめる。
- `root ADR 0610 I15: a filter of the other kind is G03001`：`[[book-filters]]` が `pub filter` を指すときと、`[[filters]]` が `pub book` を指すときに、G03001 が `filter` の値の位置に出る。
- `root ADR 0610 I16: the output is checked with the styles of its file`：本のフィルタが別のファイルへ移した段落の段落スタイルが、移した先のファイルにない名前なら G02047 になり、ラベルを持つブロックを複製すると S1 が G04001 を出す。未知の表スタイルの表が G02318 になり、表スタイルの名前が外れる。
- `root ADR 0610 I17: the handlers of book filters return what those of S0 return`：`<file "data/x.tsv">` を読む本のフィルタと、同じファイルを読む `pub filter` が、同じ内容を受け取る。

受けいれ条件 A1 から A3 は、golem-driver の fixture のテスト（`root ADR 0610 A1: …` から `A3`）で確かめる。

## トレードオフ

本のフィルタを S1 の前に置いたので、本のフィルタは章番号やページ番号を読めない。
その代わり、本のフィルタが足した見出し、ラベル、注は S1 で番号を得て、評価の階層は S0、本のフィルタ、S1、S2 の一方向のままである。
S1 の後に置けば番号を読めるが、本のフィルタが見出しやラベルを変えると S1 の値が古くなる。
S1 をやり直すと、本のフィルタが S1 の値を読み、その出力が S1 を変えるという循環が生じる。
見出しとラベルを変えることを禁じて S1 の後に置く案もあるが、何を変えたかを調べる検査が要り、禁じる範囲の境目が利用者に見えにくい。

入力を `List Blocks` にしたので、新しいデータ型は要らず、ファイルのフィルタの関数を本のフィルタから呼べる（`List.map firstRuby` など）。
その代わり、本のフィルタは、どの要素がどのファイルかをパスで知ることはできず、章の順でだけ知る。
パスやメタデータを持つ記録の型を入力にすれば、特定の章だけを書き換えやすくなるが、その型は利用者の関数が依存する面になり、プラグインの ABI と同じく互換を保つ必要がある。
要るとわかったときに、別の種類の語で足せる。

本のフィルタを `[[filters]]` と別の表 `[[book-filters]]` に置いたので、宣言の場所が二つに分かれる。
`[[filters]]` に混ぜると、宣言の順が当てる順に見えるが、ファイルのフィルタはすべての本のフィルタより前に当たるので、書いた順と当てる順が食い違う。
別の表にすれば、表の中の順が当てる順と一致する。

本のフィルタの出力に正規表現のスタイルを当て直さないので、本のフィルタが作った地の文には、正規表現のスタイルが当たらない。
当て直すと、入力にすでに当たったスタイルにもう一度当て、文字スタイルが入れ子になるおそれがある（当て直しが冪等かは未確認）。
正規表現のスタイルを S0 から本のフィルタの後へ移せば一度で済むが、言語サーバーがファイルごとに評価し直す経路で、S0 の結果の文書が今と変わる。

本のフィルタが失敗したときに S0 の結果で S1 を続けるので、本のフィルタが作るはずだったラベルへの参照が、未定義のラベルの誤りとして続けて出ることがある。
S1 を止めれば続く誤りは出ないが、一回のビルドで報告できる S1 の誤りが減る。
ファイルのフィルタの失敗と同じ扱いにそろえた。

本のフィルタは、ファイルを一つ直すたびに、言語サーバーの組み立て直しで本の全体について動く。
手数の上限は本の全体のバイト数に比例するので、大きな本では、編集のたびの待ち時間が延びるおそれがある。
どれだけ延びるかは測っていない。

`book` を予約語に足すので、`book` を名前に使う利用者の `.emet` は動かなくなる。
リポジトリの中には使う `.emet` が無いことを確かめたが、利用者の `.emet` は確かめられない。

## メンテナーが決めること

採択の前に、次のことを決めてほしい。
本文は推奨の案で書いてある。

1. **種類の語**：推奨は `book`。golem-doc の本の全体の型 `Book` と、スタイルの番号の範囲の値 `book` と同じ語で、ファイルの `filter` との違いが読める。ほかの案は `document`（golem-doc の `Document` は一つのファイルの文書なので紛らわしい）である。
2. **動かす段階**：推奨は S0 の後、区切りの名前の解決と S1 の前。S1 の後に置く案は、「トレードオフ」の循環の理由で採らない。
3. **入力の形**：推奨は `List Blocks`。パスやメタデータを持つ記録の型は、要るとわかったときに別の種類で足す。
4. **マニフェストの宣言**：推奨は別の表 `[[book-filters]]`。`[[filters]]` に `scope` のようなキーを足して混ぜる案は、書いた順と当てる順が食い違うので採らない。
5. **正規表現のスタイルと先頭の文字のスタイル**：推奨は当て直さない。当て直す案と、S0 から本のフィルタの後へ移す案がある。
6. **失敗したとき**：推奨は S0 の結果で S1 を続ける。S1 を止める案もある。
7. **手数の上限**：推奨は `1 億 + 10000 × 章の並びのファイルのバイト数の和`。ファイルのフィルタの係数を変えたときは、こちらも同じ係数にする。

## 参考文献

- [root ADR 0162](0162-calling-emet-functions-from-gm.md)：関数の種類、フィルタ、意味論 IR を表すデータ型、評価の段階。
- [root ADR 0161](0161-emet-requirements-and-driver-handlers.md)：関数の要求と driver のハンドラ。
- [root ADR 0124](0124-filter-fuel-by-document-size.md)：フィルタの手数を文書の大きさで決めること。
- [root ADR 0398](0398-styled-separators-in-manuscripts.md)：フィルタの後に区切りの名前を解決すること。
- [root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md)：糖衣構文を Emet のフィルタへ移したこと。
- [root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md)：`Inline.call`、要求 `command`、E05110、位置を取る警告の組み込み。
- [root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)：フィルタ、Emet、マニフェストの diagnostic の位置。
- [root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)：原因ごとに diagnostic を分ける改番。
- [root ADR 0612](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)：Emet が返す値の延べの大きさの上限。
- [root ADR 0614](0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)：要求 `setting`。
- [root ADR 0495](0495-no-src-code-only-for-tests.md)：製品の経路に無いコードを `src` に置かないこと。
- [docs/specifications.md の「評価の階層」](../specifications.md#評価の階層) と [「実行の範囲」](../specifications.md#実行の範囲)。
