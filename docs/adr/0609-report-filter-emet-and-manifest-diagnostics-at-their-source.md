# ADR 0609: フィルタ、Emet、マニフェストの diagnostic を、原因を書いた位置に出す

Status: superseded [{"part":"実装すること の プラグインのフィルタ","by":[],"kind":"note","note":"プラグインの ABI の版は、docs/adr/0052-plugin-abi-version-bump-rule.md の規則により 9 のままとした。版 9 は v0.1.0-rc4 の後に上げた、まだどのリリースにも入っていない版であり、その規則はその版を上げないと決めている"},{"part":"実装すること の フィルタが作ったノードの位置","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"},{"part":"実装すること の Emet の実行の誤り","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"},{"part":"実装すること の フィルタが作ったノードの位置","by":["docs/adr/0810-tell-nodes-at-the-same-place-apart.md"],"kind":"supplement"}]

## 文脈

フィルタ（Emet の `pub filter` とプラグインのフィルタ）を通った文書について出る diagnostic の多くは、原稿のファイルの先頭（1 行 1 桁）を位置に持つ。
Emet の実行の上限を超えたときと、マニフェスト（`manifest.toml`）の値の誤りの多くも、ファイルの先頭に出る。
位置の無い diagnostic では、利用者は原稿、`.emet`、`manifest.toml` のどこを直せばよいかを探さなければならない。

[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) で糖衣構文をフィルタに移したので、本体の記法の誤りとして書いた位置に出ていた diagnostic が、ファイルの先頭に出るようになった。
メンテナーは、2026-12-08 に、フィルタから出るエラーの位置がファイルの先頭になるのは認めないと決めた。
同じ日に、フィルタの位置の仕組みを [root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md) から分け、この ADR で決めることにした。

この ADR は、位置の仕組み（出どころの表、`Span`、`spanOf`、`at`、フィルタが作ったノードの位置、Emet の実行とマニフェストの diagnostic の位置）を決める。
見本の糖衣構文のフィルタの直しと、隠れた欄を受け継ぐ `inherit`、警告の組み込みの位置は 0608 で決める。
この ADR は 0608 に依らずに実装でき、0608 はこの ADR の後に実装する。

## 調査した事項

手元のブランチ（a598823d8、origin/main を手元の main にマージしたもの）で、ソースを読んで確かめた。
このコミットは、まだ GitHub に push していない。
この節のリンクは、push した後に辿れる。
どれもソースを読んで確かめたもので、ビルドして動かしてはいない。

### diagnostic の位置の型

- 範囲（`SrcSpan`）は、ファイルと、始まりと終わりのバイトのオフセットの組である（[Span.hs の 25–29 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-syntax/src/Golem/Syntax/Span.hs#L25-L29)）。
- diagnostic は、主の範囲のほかに、副の位置の一覧 `diagRelated :: [(SrcSpan, Text)]` を持つ（[Diagnostic.hs の 76 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs#L76)）。
  CLI の人向けの表示と JSON は、副の位置を別のファイルのものも出す（[Render.hs の 131–137 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-syntax/src/Golem/Syntax/Render.hs#L131-L137)）。
- golem-lsp のソースには、`diagRelated` も LSP の `relatedInformation` も出てこない（`rg -c "diagRelated|relatedInformation" modules/golem-lsp` が 0 件）。

### フィルタ

- Emet のフィルタは、文書全体を一度に受け取り、位置を `mkSpan (docFile doc) 0 0`、つまりファイルの先頭にして呼ばれる（[Gm.hs の 270–276 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Gm.hs#L270-L276)）。
  フィルタの中で出る diagnostic で、位置を指定しないものは、この位置に出る。
- Emet の実行時の誤りは、誤った式の `.emet` の位置に出る（[Eval.hs の 294 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Eval.hs#L294)）。
- 隠れた欄（原稿の位置を含む）を持たないノードは、読み戻すときにファイルの先頭の位置を持つ（[IR.hs の 457–460 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/IR.hs#L457-L460)）。
  仕様書は、関数が作ったノードは、コマンドと式では呼び出しの位置を、フィルタではファイルの先頭の位置を持つと書いている（`docs/specifications.md` の「意味論 IR のデータ型」の節）。
- Emet の構成子を当てた式の位置（`Loc`）は、評価器の中にある（[Eval.hs の 434–435 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Eval.hs#L434-L435)）が、作った値には残らない。
- フィルタの出力の検査 `validateDocument` は、誤りを文言の一覧（`[Text]`）で返し、位置を返さない（[Validate.hs の 39 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-doc/src/Golem/Doc/Validate.hs#L39)）。
  そのため、E06104 はファイルの先頭に出る（[Gm.hs の 279 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Gm.hs#L279)）。
  プラグインの出力の誤り（`BadOutput`）も同じである（[Plugin.hs の 651–653 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-plugin/src/Golem/Plugin.hs#L651-L653)）。
- Emet のフィルタを当てた後の名前の検査（G02017、G02018、G02021、G02039）は、名前ごとに一つの diagnostic を、ファイルの先頭に出す（[Functions.hs の 115–119 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Functions.hs#L115-L119)）。
  名前の誤りを集める関数は段落スタイル（G02047）も集めるが、この検査はそれを除く（[Functions.hs の 56–64 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Functions.hs#L56-L64)）。
- 段落スタイル（G02047、G02288）と表のスタイル（G02318）は、どのフィルタの後でも、ブロックの範囲に出す（[Block.hs の 2682–2696 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Block.hs#L2682-L2696)、[2703–2725 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Block.hs#L2703-L2725)）。
  フィルタが作ったブロックでは、その範囲がファイルの先頭である。
- フィルタの後に、地の文を書き換える段は、正規表現のスタイル（`applyRegexStyles`）と先頭の文字のスタイル（`applyInitialStyles`）の二つである（[Block.hs の 135–146 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Block.hs#L135-L146)）。
- プラグインのフィルタの失敗（wasm のトラップと fuel 切れを含む G06009 と、遅延した式の有限でない数の G06100）は、ファイルの先頭に出る（[Plugins.hs の 77 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs#L77)）。
  二つのコードは `pluginErrorCode` が選ぶ（[Plugins.hs の 346–349 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs#L346-L349)）。
  トラップの文言だけを取り、wasm の関数の番号とオフセットは取っていない（[golem_plugin.c の 33–36 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-plugin/cbits/golem_plugin.c#L33-L36)）。
- プラグインの出力と diagnostic の位置は、要求に含まれていた範囲でなければならない（[golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)、[Plugin.hs の 675–677 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-plugin/src/Golem/Plugin.hs#L675-L677)）。

### 地の文の位置

- 意味論 IR の地の文 `Text` は、ノード全体の範囲を一つだけ持つ（[golem-doc の IR.hs の 553 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-doc/src/Golem/Doc/IR.hs#L553)）。
- 評価は、隣り合う地の文を一つにつなぎ、範囲を最初の始まりから最後の終わりまでにする（[golem-eval の Inline.hs の 422–427 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L422-L427)）。
  つなぐ前に、エスケープを文字に直している（同じ 422 行の `plainEscapes`）。
  そのため、文字列の何文字めが原稿のどのバイトに当たるかは、つないだ後には分からない。
- プラグインの ABI の版は 9 で、地の文は範囲を一つだけ運ぶ（[Plugin.hs の 103–104 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-plugin/src/Golem/Plugin.hs#L103-L104)）。

### Emet の実行の上限

- Emet はプロセスの中の CEK マシンで解釈され、wasm には変換されない（[Eval.hs の 270–275 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Eval.hs#L270-L275)）。
- 手数の上限（E04100）と、末尾でない呼び出しの深さの上限（E04101）は、呼び出し側の位置に出る（同じ 270–272 行）。
  `where` の束縛の循環（E04102）も同じである（[Eval.hs の 340 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Eval.hs#L340)）。
  フィルタでは、その位置がファイルの先頭である。
- 評価器のスタックの段のうち、式の位置を持つのは一部（`KArgs`、`KBinL`、`KMore` など）で、`KCase`、`KList`、`KCall` などは持たない（[Eval.hs の 145–159 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Eval.hs#L145-L159)）。
  実行中の関数の名前と宣言の行は、文言に入る（[Eval.hs の 287–292 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Eval.hs#L287-L292)）。
- E06101（`pub fn` の戻り値を IR に写せない）のうち、呼び出しで出るものは原稿の呼び出しの位置に出る（[Gm.hs の 200 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/Gm.hs#L200)）。

### マニフェスト

- マニフェストの値の位置は、TOML の読み手が返す値の始まりの行と桁から作り、長さ 0 の範囲になる（[Manifest.hs の 1032–1036 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project/Manifest.hs#L1032-L1036)）。
- `[[filters]]` の項目は `plugin` と `filter` の値の位置を持つが、`function` の値の位置は集めていない（[Manifest.hs の 1071 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project/Manifest.hs#L1071)）。
- 値の位置を引く関数は、表のキーをたどれるが、配列の要素をたどれない（[Manifest.hs の 1080–1090 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project/Manifest.hs#L1080-L1090)）。
- 次の diagnostic は、マニフェストの先頭に出る。
  - `.emet` に無いフィルタの名前（G03001、[Evaluate.hs の 1071 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src/Golem/Evaluate.hs#L1071)）。
  - フィルタの `function` のパスの誤り（G03002、G03003、[Evaluate.hs の 1011–1019 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src/Golem/Evaluate.hs#L1011-L1019)）。
  - プラグインのファイルが無いこと（G06104）と、パスの誤り（G03003）（[Plugins.hs の 125–126 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs#L125-L126)）。
  - `[functions] requires` の要素の誤り（G03003、G03004、G03102、[Functions.hs の 67–78 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src/Golem/Evaluate/Functions.hs#L67-L78)）。
  - 参考文献のパスの誤り（G03003、[Evaluate.hs の 1210 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src/Golem/Evaluate.hs#L1210)）と、G03108、G03026（[Evaluate.hs の 1219–1234 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-evaluate/src/Golem/Evaluate.hs#L1219-L1234)）。
  - 章のパスの誤り（G03002、G03003、G03004）と、同じファイルを `[source]` の設定を変えて章に二度並べたこと（G03001）（[Project.hs の 225–241 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project.hs#L225-L241)、[308–314 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project.hs#L308-L314)、[202–203 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project.hs#L202-L203)）。
- 出力のターゲットが一つも無いこと（G03001、[Manifest.hs の 1064 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-project/src/Golem/Project/Manifest.hs#L1064)）と、コマンドラインに渡したファイルが無いこと（G03002、[golem-cli の Main.hs の 664 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-cli/app/Main.hs#L664)）は、指す値が無い。

## 実装すること

### 用語

この ADR では、次の語を使う。

- **主の位置**：diagnostic の範囲（`diagSpan`）。表示の `ファイル:行:桁` になる。
- **副の位置**：`diagRelated` の要素。原因の続きを示す、ほかの範囲である。
- **原稿の位置**：`.gm` のファイルの中の範囲。
- **出どころの表**：地の文の文字列の文字の位置から、原稿の範囲への対応の表。
- **ファイルの先頭**：オフセット 0 から 0 の範囲。
- **構成の位置**：フィルタが作ったノードを作った場所。Emet のフィルタでは、その値を作った構成子の式の `.emet` の範囲である。プラグインのフィルタでは、そのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `plugin` の値の位置である。
- **借りた位置**：「フィルタが作ったノードの位置」の規則 1 と 2 で、ほかのノードから与えた範囲。借りた位置は、原稿の位置ではない。

### 地の文の出どころの表

原稿から作る地の文は、出どころの表を、データ型の欄の外に持つ。
表は、文字列を区間に分け、区間ごとに原稿の範囲を持つ。
文字は Unicode のコードポイントで数える。
区間は、次の三つの種類のどれかである。

- **一対一の区間**：原稿の字句と文字が一対一に対応する。一文字ずつ原稿の一文字に写す。
- **字句の区間**：エスケープ（`\#` など）、文字参照、行をまたぐときの改行のように、一つの字句から一つの文字を作る。その文字を元の字句の全体の範囲に写す。
- **ノードの区間**：字句を持たない文字（評価が足した文字など）。その文字を含むノードの範囲に写す。

地の文をつなぐ評価（`mergeText`）は、二つの表を続けて一つの表にする。
フィルタの後の `applyRegexStyles` と `applyInitialStyles` は、地の文を分けるときに表も同じ位置で分け、文字列を変えない。
どの区間も、ファイルの先頭には写さない。

出どころの表は、意味論 IR の比較と、PDF、HTML、EPUB などの成果物には入らない。
同じ原稿からは、同じ表を作る。

### Emet の位置の値

Emet に、原稿の範囲を表す中身の読めない型 `Span` を足す。
`Span` の値は、原稿の範囲か、**空の Span**（範囲を持たない値）のどちらかである。
`Span` の値は、次の組み込みでだけ作る。

- `Inline.spanOf :: Inline -> Nat -> Nat -> Span`：`Inline.spanOf t s e` は、地の文 `t` の `s` 文字めから `e` 文字めの手前までの文字が写る範囲の、最小の始まりから最大の終わりまでを返す。
  `s` と `e` が等しいときは、長さ 0 の範囲を返す。
  その場所は、`s` が文字列の長さより小さいときは `s` 文字めが写る範囲の始まり、`s` が文字列の長さと等しく 0 より大きいときは最後の文字が写る範囲の終わり、文字列が空のときは `t` の原稿の位置の始まりである。
  `t` が地の文でないときは、`t` の原稿の位置を返す。
  `t` が原稿の位置を持たないとき（借りた位置だけを持つときを含む）は、空の Span を返す。
  `s` が `e` より大きいか、`e` が文字列の長さを超えるときは、新しい G02355（エラー）とし、評価を止める。
  G02355 の主の位置は `spanOf` を呼んだ式の `.emet` の範囲である。`t` が原稿の位置を持つときは、それを副の位置に一つ持つ。
- `Block.spanOf :: Block -> Span`：ブロックの原稿の位置を返す。持たないときは空の Span を返す。

Emet に、組み込みの関数 `Inline.at :: Span -> Inline -> Inline` と `Block.at :: Span -> Block -> Block` を足す。
`at sp x` は、`x` の原稿の位置を `sp` にして返す。
`sp` が空の Span のときは、`x` をそのまま返す。
地の文に `at` を当てたときは、出どころの表を、文字列の全体を `sp` に写す一つのノードの区間に替える。
`at` で付けた範囲は、原稿の位置として扱う。

### フィルタが作ったノードの位置

この節の規則は、フィルタの出力を読み戻すときだけに当てる。
コマンドと式が作ったノードは、今のとおり呼び出しの位置を持つ。

Emet の評価器は、構成子を当てて作った値に、構成の位置を付ける。
プラグインのフィルタの出力では、ホストが、原稿の位置を持たないノードに構成の位置を付ける。
構成の位置は、Emet のプログラムとプラグインからは読めない。

フィルタの出力を意味論 IR に読み戻すとき、原稿の位置を持たないノードの位置は、次のとおりに決める。

1. 文書を前から順にたどる順（祖先は子孫より前）で、そのノードより前にあり、原稿の位置を持つ最も近いノードの範囲を持つ。
2. 前にそのようなノードが無いときは、後ろにある最も近いノードの範囲を持つ。
3. 文書のどのノードも原稿の位置を持たないときは、意味論 IR の範囲はファイルの先頭のままにし、そのノードについての diagnostic の主の位置を構成の位置にする。

1 と 2 で決めた範囲は借りた位置であり、意味論 IR の範囲に入れる。
ノードは、出どころの表と同じくデータ型の欄の外に、借りた位置であることの印と構成の位置を持つ。
1 と 2 のノードについて出る diagnostic は、副の位置に構成の位置を、「フィルタがこのノードを作った」という説明とともに一つ持つ。

フィルタを続けて当てるときは、前のフィルタの出力を読み戻した文書を、次のフィルタに渡す。
借りた位置を持つノードは、次のフィルタには原稿の位置を持たないノードとして渡り、`Inline.spanOf` と `Block.spanOf` は空の Span を返す。
次のフィルタがそのノードを構成子で作り直さずに返したときは、構成の位置を保ち、読み戻すときに 1 から 3 の規則をもう一度当てる。
作り直したときは、構成の位置は次のフィルタのものになる。

次のフィルタがプラグインのときは、ホストは借りた位置を持つノードを、原稿の位置を持たないノードとして、ファイルの先頭の範囲で渡す。
ABI は借りた位置の印と構成の位置を運ばないので、プラグインの出力のうち原稿の位置を持たないノードは、作り直したかどうかによらず、そのプラグインのフィルタの構成の位置を持つ。

### Emet の実行の誤り

E04100、E04101、E04102 は、主の位置を、上限を超えたときのスタックで位置を持つ最も内側の段の式の `.emet` の範囲にする。
位置を持つ段が無いときは、実行中の関数の宣言の `.emet` の範囲にする。
副の位置には、呼び出しの元を一つ置く。

- 原稿の中の呼び出し（`pub fn` のコマンドなど）では、その呼び出しの原稿の位置。
- フィルタでは、そのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置。

E06101 のうち呼び出しで出るものは、副の位置に、`pub fn` の宣言の `.emet` の範囲を一つ足す。

### フィルタの出力の検査

`validateDocument` は、誤りごとに、その誤りのノードの位置（「フィルタが作ったノードの位置」の規則で決めた位置）を返す。
E06104 は、誤りのノードごとに一つ、その位置に出す。
プラグインの出力の誤りも同じにする。

Emet のフィルタを当てた後の名前の検査（G02017、G02018、G02021、G02039）は、名前を使ったノードごとに一つの diagnostic を、そのノードの位置に出す。
この名前の検査は、今のとおり Emet のフィルタを当てたファイルにだけ行い、プラグインのフィルタだけを当てたファイルには行わない。
段落スタイルと表のスタイルの検査（G02047、G02288、G02318）は、今のとおりどのフィルタの後にも行い、ブロックの範囲に出す。
フィルタが作ったブロックの範囲は、「フィルタが作ったノードの位置」の規則で決めた位置になる。

### プラグインのフィルタ

プラグインのフィルタの失敗（G06009、G06100）は、主の位置を、`manifest.toml` の `[[filters]]` の項目の `plugin` の値の位置にする。
wasm のトラップのときは、文言に、トラップした wasm の関数の番号と、関数の中のオフセットを足す（wasmtime の `wasm_trap_trace`）。

プラグインの ABI の版を 10 に上げる。
版 10 は、地の文とともに出どころの表を運ぶ。
ホストは、プラグインの出力と diagnostic の位置として、要求に含まれていた範囲に加えて、要求の地の文の出どころの表から作れる範囲（区間の範囲を覆う最小の範囲）も認める。
プラグインが受け取った地の文を変えずに返したときは、表を保つ。
文字列を変えた地の文は、プラグインが表を付けなければ、「フィルタが作ったノードの位置」の規則に従う。
`extensions/golem-plugin-sdk` は、版 10 に合わせ、Emet の `spanOf` と同じ働きの関数を持つ。
`extensions/` の見本のプラグインの wasm は、版 10 で作り直す。
版 9 のプラグインは、今の版の違うプラグインと同じく読み込まない。

### マニフェストの値の位置

マニフェストに原因のある diagnostic は、原因の値の始まりの位置（長さ 0）に出す。

| diagnostic | 位置 |
| --- | --- |
| `.emet` に無いフィルタの名前（G03001） | `[[filters]]` の項目の `filter` の値 |
| フィルタの `function` のパスの誤り（G03002、G03003） | `function` の値 |
| プラグインのファイルが無いこと（G06104）と、パスとデータの誤り（G03003） | `[plugins.<名前>]` のその値 |
| `[functions] requires` の要素の誤り（G03003、G03004、G03102） | その配列の要素 |
| 参考文献のパスの誤り（G03003）、G03108、G03026 | 原因の値。配列の要素なら、その要素 |
| 章のパスの誤り（G03002、G03003、G03004） | その章の項目の値 |
| 同じファイルを `[source]` の設定を変えて章に二度並べたこと（G03001） | 二度めの項目の値 |

このために、`[[filters]]` の項目は `function` の値の位置も集め、値の位置を引く関数は配列の要素もたどる。

### LSP

golem-lsp は、`diagRelated` の要素を、LSP の `relatedInformation` として送る。

### 仕様書と diagnostic の一覧

`docs/specifications.md` の次の節を直す。

- 「意味論 IR のデータ型」：出どころの表、`Span`、`spanOf`、`at`、構成の位置、借りた位置を書く。フィルタが作ったノードがファイルの先頭の位置を持つと書いた文を、「フィルタが作ったノードの位置」の規則に書き換える。
- 「意味論 IR とプラグインの ABI」と「プラグイン」：ABI の版 10、出どころの表、ホストが認める位置を書く。
- 「出力ターゲットとプラグインの宣言」と「プロジェクトの構成と import」：マニフェストの値の誤りを値の位置に出すことを書く。

`docs/golem-emet/specifications.md` の「組み込みのモジュール」に `Span`、`spanOf`、`at` を書く。
`docs/diagnostics.md` に G02355 の節を足す。
E04100、E04101、E04102、E06101、E06104、G02017、G02018、G02021、G02039、G02047、G02288、G02318、G03001、G03002、G03003、G03004、G03026、G03102、G03108、G06009、G06100、G06104 の節に、主の位置と副の位置を書く。

### ステータスの記録

採択したら、[golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md) のステータスの配列に、次の要素を足す。
0001 は、プラグインが作ったノードに呼び出しの位置を付けると決めている。
この ADR は、その項目だけを「フィルタが作ったノードの位置」の規則と、出どころの表から作れる範囲に置き換えるので、その項目の置き換え（`replace`）とする。
「出力の検証」のほかの項目（スキーマの検査、`DeferredExpr` の同一性、違反をエラーとすること）は変えない。

```text
{"part":"実装すること の 出力の検証 の 出力のノードのソース位置の項目","by":["docs/adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md"],"kind":"replace"}
```

## 実装しないこと

- 出力のターゲットが無いこと（G03001）と、コマンドラインに渡したファイルが無いこと（G03002）の位置。指す値が無いので、今のとおりマニフェストか渡したパスの先頭に出す。
- 見本の糖衣構文のフィルタが使う警告の組み込み（G02348、G02350、G02351）の位置。0608 で決める。
- プラグインの内部のソースの位置。`.wasm` のほかにソースが無いので、関数の番号とオフセットを文言に書くにとどめる。
- 手数の上限を超えたときの、原稿のどのノードを処理していたかの推定。フィルタは文書全体を一度に受けるので、`.emet` の位置だけを正確に出す。
- マニフェストの値の終わりの位置。TOML の読み手は値の始まりだけを返す。
- Emet の文字列（`String`）に出どころを持たせること。`spanOf` で地の文から範囲を取る形で足りる。
- 版 9 のプラグインを読み込み続けること。

## 不変条件

- I1: 次のどれかに当たる diagnostic の主の位置は、ファイルの先頭でない。
  - フィルタを当てているあいだに出る E04100、E04101、E04102。
  - 呼び出しで出る E06101。
  - G02355。
  - フィルタの出力について出る E06104、G02017、G02018、G02021、G02039（Emet のフィルタの後）、G02047、G02288、G02318 のうち、規則 1 か 2 のノードについてのものと、原稿の位置を持つノードについてのもの。
  - プラグインのフィルタの失敗の G06009 と G06100。
  - 「マニフェストの値の位置」の表の diagnostic。
- I2: 原稿から作った地の文 `t` の一対一の区間と字句の区間の中の `s <= e` について、`Inline.spanOf t s e` は、`s` 文字めから `e` 文字めの手前までを書いた原稿の字句の範囲を覆う最小の範囲と等しい。
- I3: ノードの区間の文字だけを覆う `Inline.spanOf t s e`（`s < e`）は、そのノードの範囲と等しい。
- I4: 隣り合う地の文をつないだ地の文の出どころの表は、つなぐ前の二つの表を続けたものと等しい。
- I5: `applyRegexStyles` と `applyInitialStyles` の後の各地の文について、`Inline.spanOf` の結果は、分ける前の地の文の対応する文字の `spanOf` の結果と等しい。
- I6: 空でない `sp` について、`Inline.at sp x` と `Block.at sp x` の原稿の位置は `sp` である。空の Span の `at` は、値を変えない。
- I7: フィルタが作り、原稿の位置を持たないノードの範囲は、規則 1 か 2 で決まる範囲であり、どちらにも当たらないときだけファイルの先頭である。この性質は、Emet のフィルタとプラグインのフィルタの両方で、フィルタを続けて当てたときも成り立つ。
- I8: 規則 1 と 2 のノードについて出る diagnostic は、副の位置に構成の位置を一つ持ち、規則 3 のノードについて出る diagnostic は、主の位置が構成の位置で、副の位置に構成の位置を持たない。
- I9: E04100、E04101、E04102 の主の位置は `.emet` のファイルの中にあり、副の位置に呼び出しの元の位置を一つ持つ。
- I10: 呼び出しで出る E06101 は、副の位置に `pub fn` の宣言の範囲を一つ持つ。
- I11: E06104 は誤りのノードごとに一つ出て、位置はそのノードの位置である。
- I12: Emet のフィルタの後の名前の検査（G02017、G02018、G02021、G02039）の diagnostic は、名前を使ったノードごとに一つ出る。
- I13: マニフェストに原因のある diagnostic の位置は、「マニフェストの値の位置」の表の値の始まりである。
- I14: プラグインが受け取った地の文を変えずに返したとき、その地の文の出どころの表は変わらない。
- I15: プラグインの出力が、要求の地の文の出どころの表から作れる範囲を位置に持つとき、ホストはそれを誤りにしない。
- I16: golem-lsp が送る diagnostic の `relatedInformation` の数は、`diagRelated` の数と等しい。
- I17: 同じ入力からは、同じ主の位置と副の位置を持つ diagnostic が出る。
- I18: `Inline.spanOf t s s` は、長さ 0 の範囲であり、その場所は「Emet の位置の値」の節の三つの場合のとおりである。
- I19: `s` が `e` より大きいか、`e` が文字列の長さを超える `Inline.spanOf t s e` は、G02355 を一つ出して評価を止める。その主の位置は呼んだ式の `.emet` の範囲で、`t` が原稿の位置を持つときは、それを副の位置に一つ持つ。
- I20: 借りた位置を持つノードを受け取ったフィルタの中で、そのノードの `Inline.spanOf` と `Block.spanOf` は空の Span である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の地の文に `spanOf` の 0 から 0 | 地の文の原稿の位置の始まりの長さ 0 の範囲 | I18 |
| 長さ 5 の地の文に `spanOf` の 2 から 2 | 3 文字めの始まりの長さ 0 の範囲 | I18 |
| 長さ 5 の地の文に `spanOf` の 5 から 5 | 5 文字めの終わりの長さ 0 の範囲 | I18 |
| 一文字の地の文に `spanOf` の 0 から 1 | その一文字の範囲 | I2 |
| 長さ 5 の地の文に `spanOf` の 0 から 5 | 地の文の全体の範囲 | I2 |
| 長さ 5 の地の文に `spanOf` の 0 から 6 | G02355 が `.emet` の呼んだ式に一つ、副の位置に地の文、評価が止まる | I1, I19 |
| 長さ 5 の地の文に `spanOf` の 3 から 2 | G02355 が一つ | I1, I19 |
| `\#` を含む地の文の `#` に `spanOf` | `\#` の 2 バイトの範囲 | I2 |
| 行をまたぐ地の文の改行に `spanOf` | 元の改行の字句の範囲 | I2 |
| 3 行めの `[strong: a]b` の `b` に `spanOf` | 3 行めの `b` の範囲 | I2, I4 |
| 評価が足した文字だけに `spanOf` | その文字を含むノードの範囲 | I3 |
| 正規表現のスタイルで分けた地の文に `spanOf` | 分ける前と同じ範囲 | I5 |
| フィルタが作った地の文に `spanOf` | 空の Span、`at` しても変わらない | I6 |
| `at` を当てた地の文に `spanOf` の 0 から 1 | `at` の範囲 | I6 |
| 原稿の段落を変えずに返し、その後ろに、定義されていない文字スタイルを当てた地の文の段落を足すフィルタ | G02018 が一つ、主の位置は前の段落の最後の地の文の範囲、副の位置に構成の位置 | I7, I8, I12 |
| 一つめのフィルタが段落を足し、二つめのフィルタがそれを変えずに返す | 二つめのフィルタの中でその段落の `Block.spanOf` は空の Span、読み戻した段落の範囲は規則 1 の範囲 | I7, I20 |
| プラグインのフィルタが文書の先頭に、表のスタイルが定義されていない表を足す（後ろに原稿の段落がある） | G02318 が後ろの段落の範囲に一つ、副の位置に `plugin` の値 | I7, I8 |
| フィルタが文書の先頭に作った、構成子の誤った段落（後ろに原稿の段落がある） | E06104 が後ろの段落の範囲に一つ、副の位置に構成の位置 | I7, I8, I11 |
| 原稿の位置を持つノードを一つも返さないフィルタの、構成子の誤ったノード | E06104 の主の位置が構成の位置 | I7, I8 |
| 無限に再帰するフィルタ | E04101 が `.emet` の再帰の式に一つ、副の位置に `[[filters]]` の `filter` の値 | I1, I9 |
| 手数を使い切るフィルタ | E04100 が `.emet` の式に一つ | I1, I9 |
| `where` の束縛が循環するフィルタ | E04102 が `.emet` に一つ | I1, I9 |
| `pub fn` の戻り値を IR に写せない呼び出し | E06101 が呼び出しの位置、副の位置に宣言 | I10 |
| 構成子の誤ったノードを二つ返すフィルタ | E06104 が二つ、それぞれのノードの位置 | I11 |
| 同じ未定義の名前を二か所で使うフィルタの出力 | 二つの diagnostic、それぞれの位置 | I12 |
| `[[filters]]` の `filter` が `.emet` に無い名前 | G03001 がその値の位置 | I1, I13 |
| `[functions] requires` の 2 番めの要素のパスが無い | G03003 がその要素の位置 | I1, I13 |
| 受け取った文書を変えずに返すプラグインのフィルタ | 出どころの表が変わらない | I14 |
| 地の文の一部の範囲に diagnostic を出すプラグイン | 誤りにならない | I15 |
| トラップするプラグインのフィルタ | G06009 が `plugin` の値の位置、文言に関数の番号とオフセット | I1 |
| 副の位置を二つ持つ diagnostic を LSP で開く | `relatedInformation` が二つ | I16 |
| 同じプロジェクトを二度組む | 同じ位置の diagnostic の一覧 | I17 |

## 受けいれ条件

なし。
I1 から I20 は、自動のテストで確かめる。

## テスト設計

- I1: golem-driver のテストで、I1 が挙げたコードごとに、そのコードを出す最小のプロジェクトを組み、主の位置がファイルの先頭でないことを確かめる。コードの一覧はテストの中に書き、I1 の一覧と照らす。
- I2 から I6、I18、I19: golem-eval と golem-emet のテストで、境界の表の地の文を原稿から評価して作り、組み込みを直に呼んで確かめる。
- I7、I8、I11、I12、I20: golem-driver のテストで、テストの入力の `.emet` にフィルタを書いて確かめる。I7 と I8 のプラグインのフィルタの場合は、テストのためのプラグインを読み込んで確かめる。
- I9、I10: golem-emet のテストで、手数と深さの上限を小さくした評価と、写せない戻り値の関数を呼んで確かめる。
- I13: golem-project と golem-evaluate のテストで、誤りを含む `manifest.toml` を読んで確かめる。
- I14、I15: golem-plugin のテストで、受け取った文書を返すだけのプラグインと、地の文の一部に diagnostic を出すプラグインを読み込んで確かめる。
- I16: golem-lsp のテストで、副の位置を持つ diagnostic を送って確かめる。
- I17: golem-driver のテストで、同じプロジェクトを二度組み、diagnostic の一覧を比べる。

## トレードオフ

出どころの表を地の文ごとに持つので、評価の後の文書の大きさが増える。
表は区間ごとに持ち、一対一の長い区間は一つの要素で表すので、ふつうの原稿では地の文の数に比例する程度にとどまる見込みである（未確認）。

プラグインの ABI の版を上げるので、今のプラグインは作り直しが要る。
その代わりに、プラグインのフィルタも Emet のフィルタと同じ位置の仕組みを使える。

フィルタが作ったノードに近くのノードの位置を与えると、diagnostic は正確な文字ではなく、近くのノードの範囲を指すことがある。
正確な位置が要るフィルタは、`spanOf` と `at` で範囲を付ける。
近くのノードの位置と構成の位置を両方出すので、利用者は原稿と `.emet` のどちらを直すかを選べる。

## 参考文献

- [root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md)
- [root ADR 0608](0608-fix-the-sample-sugar-filters-to-match-0603.md)
- [golem-plugin ADR 0001](../golem-plugin/adr/0001-wasm-host-and-abi.md)
- Language Server Protocol Specification 3.17, Diagnostic の `relatedInformation`
- wasmtime の C API、`wasm_trap_trace`
