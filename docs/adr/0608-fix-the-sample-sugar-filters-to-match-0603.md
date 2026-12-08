# ADR 0608: 見本の糖衣構文のフィルタを、糖衣構文を外した ADR に合わせる

Status: superseded-pending [{"part":"実装すること の フィルタからコマンドを呼ぶ組み込み","by":["docs/adr/0610-emet-book-filters-over-the-whole-document.md"],"kind":"supplement"}]

## 文脈

[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) は、数の糖衣構文 `##…##` を本体から外し、数、ルビ、絵文字の三つの糖衣構文を、`extensions/` の Emet のフィルタの見本として書くと決めた。
その実装には、0603 とずれたところが三つと、見本の不具合が一つある。
三つのずれは、今の Emet とフィルタの仕組みでは 0603 のとおりに書けないために、実装の担当が狭めたものである。

一つめのずれは、数の表記名である。
0603 は、表記名の形を外す前の本体と同じ「英小文字で始まる表記名」にすると決めた。
実装は、表記名を `kanji`、`kanji-digits`、`tcy` の三つに限り、ほかの名前と範囲を超える数を G02350 の警告にしている。
外す前の本体は、ほかの名前を G02019、範囲を超える数を G02091 のエラーにしていた。
そのため、今の実装は、二つの違う原因を G02350 の一つのコードにまとめ、エラーだったものを警告に弱めている。

二つめのずれは、文字スタイルの中である。
外す前の本体は、`[code: …]` と `[style code: …]` の中だけを文字のまま残し、ほかの文字スタイルの中の糖衣構文は数にしていた。
実装は、どの文字スタイルの中も書き換えない。

三つめのずれは、`number-text` の上書きである。
外す前の本体は、糖衣構文を `[number-text …]` の呼び出しとして名前解決に通していたので、`@import` の関数とプラグインによる上書き（[root ADR 0453](0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)）が効いた。
実装のフィルタが作る数には、上書きが効かない。

見本の不具合は、隠れた欄が落ちることである。
フィルタが書き換えたブロックと注は、ラベル、原稿の位置、表スタイルの名前などを失う。
ラベルを付けた見出しの中の糖衣構文を書き換えると、そのラベルへの参照が G04003 になる。
0603 はこれを決めておらず、見本のフィルタを使う原稿を壊す。

加えて、フィルタが出す diagnostic の位置は、多くがファイルの先頭になる。
外す前の本体は、糖衣構文を書いた位置に出していた。
位置の無い diagnostic では、利用者は原稿のどこを直せばよいかを探さなければならない。

メンテナーは、2026-12-08 に、この四つを直す ADR を書くと決めた。
そのとき、次のことも決めた。

- フィルタが作る数にも、`number-text` の上書きを効かせる。そのための実装が大きくなってもよい。
- フィルタが出す diagnostic は、ファイルの先頭ではなく、糖衣構文を書いた位置に出す。
- フィルタの位置の仕組みは、この ADR から分けて [root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) で決める。

この ADR は、0609 の `Span`、`Inline.spanOf`、`Inline.at`、`Block.at` と、出どころの表を前提にする。

## 調査した事項

手元の main（97feb26ea）と、origin/main をそれにマージしたブランチ（a598823d8）で、次のことを確かめた。
リンクのハッシュが、どちらで確かめたかを示す。
どちらのコミットも、まだ GitHub に push していない。
数の糖衣構文を本体から外したコミットは a5cc5e63e である。

### 表記名と範囲を超える数

- 外す前の本体は、`##N:S##` の `N` を語の位置引数、`S` を `style` のキーワード引数として、通常の名前解決で `number-text` を呼んでいた（外す前のコミットの [Inline.hs の 458 行](https://github.com/tett23/golem/blob/c3905a71d5d47bb5ef31276af193b0467063c30e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L458)と[504–537 行](https://github.com/tett23/golem/blob/c3905a71d5d47bb5ef31276af193b0467063c30e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L504-L537)）。
  `S` は形だけを見ており、表記名の一覧とは照らしていなかった。
- 組み込みの `number-text` は、数と表記名を別々に検査する（[Inline.hs の 1182–1197 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1182-L1197)）。
  知らない表記名と数でない値は G02019 に、64 ビットの整数で書けない数は G02091 になる。
  どれもエラーである（`docs/diagnostics.md` の G02019 と G02091 の節）。
- 意味論 IR の表記は三つしかない（[golem-doc の IR.hs の 735 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-doc/src/Golem/Doc/IR.hs#L735)）。
- 見本のフィルタは、表記名を三つの文字列と比べ、ほかの名前で `Nothing` を返して G02350 にする（[number-sugar.emet の 60–76 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/extensions/number-sugar.emet#L60-L76)）。
- 97feb26ea からビルドした `golem` で、数のフィルタを当てた `##5:roman##` と `##99999999999999999999##` を組むと、どちらも `a.gm:1:1: warning[G02350]` になった。

### 文字スタイルの中

- Emet の文字スタイルは `CharStyle Symbol (List Inline)` で、`[code: …]` も `[style foo: …]` も同じ構成子になり、違いは `Symbol` の値だけである（[Builtins.hs の 148 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-emet/src/Golem/Emet/Builtins.hs#L148)、[golem-eval の Inline.hs の 721 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L721)）。
- Emet のフィルタは、`Symbol` の値を調べられない。
  `==` が認める型に `Symbol` は無く（[Types.hs の 181 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-emet/src/Golem/Emet/Types.hs#L181)）、パターンに `Symbol` のリテラルは無く、`Symbol` を `String` に直す組み込みも無い。
- `Symbol` は、意味論 IR に保存するときに名前の文字列に写る（`docs/specifications.md` の「意味論 IR のデータ型」の節）。

### `number-text` の上書き

- 本体の名前解決は、プラグインの上書きと、`@import` の関数による上書きを当てる（[golem-eval の Inline.hs の 495–498 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L495-L498)）。
- フィルタは評価の後の文書を受け取る（`docs/specifications.md` の「フィルタ」の節）。
- フィルタは、ファイルの評価の状態が確定した後に呼ばれ、ファイルのパスと文書だけを受け取る（[Block.hs の 117–133 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Block.hs#L117-L133)、[Context.hs の 99 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Context.hs#L99)）。
  評価の状態（注の番号、注の参照と定義、名前の使用の記録、`@import` で列挙した関数の表など）は、フィルタの前に確定している（[Context.hs の 250–296 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Context.hs#L250-L296)）。
  ラベルは評価の状態には無く、ブロックと注の隠れた欄にある（「隠れた欄」の節）。
- 使われていない取り込みの検査に使う使用の記録（`erUsage`）は、フィルタを呼ぶ前に確定した状態から作る（[Block.hs の 147 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Block.hs#L147)）。
- インラインのコマンドの名前解決は `evalCommand` がする（[Inline.hs の 494–515 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L494-L515)）。
  `evalCommand` は golem-eval の外に公開されておらず、確定した後の状態で一つの呼び出しを評価する関数は無い。
  `evalCommand` は、知らない名前の呼び出しを報告せず、空の一覧を返す（[Inline.hs の 501–503 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L501-L503)）。
  知らない名前と引数の数の誤りは、評価の前に、原稿の構文木の全体を `staticCommandChecks` が検査して出す（[Block.hs の 202–207 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Block.hs#L202-L207)）。
  評価の中の呼び出しは、その結果を呼び出しの範囲で引くだけである（[Inline.hs の 156–157 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L156-L157)）。
  見出しの中かどうかは状態ではなく、評価の関数の引数で渡る（[Inline.hs の 422 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L422)）。
- golem-emet は golem-eval に依存しているので、golem-eval の関数を呼ぶのに新しい依存の辺は要らない（[golem-emet.cabal の 58–60 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/golem-emet.cabal#L58-L60)）。
- 意味論 IR には、未評価のコマンドの呼び出しを表す構成子が無い。
  近い `Deferred` は式を持つもので、Emet とプラグインからは作れない（[golem-emet の IR.hs の 12 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-emet/src/Golem/Emet/IR.hs#L12)）。
- 組み込みの `number-text` の結果は、見出しの中か外か、注の番号、言語に依らない（[Inline.hs の 741–753 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L741-L753)）。
- 0603 は、見本のフィルタを、ドライバの作用を使わずに書き、あとで wasm のプラグインとして配れる形にすると決めている（[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) の「見本のフィルタ」）。
- フィルタは `Inline.Number` を直に返し、それが IR の数になる（[number-sugar.emet の 66–75 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/extensions/number-sugar.emet#L66-L75)）。

### 隠れた欄

- ノードの原稿の位置、ブロックと注のラベル、ブロックの言語、注の番号、図版のアウトラインと配置、表スタイルの名前は、データ型の欄の外の `Hidden` に置かれる（[golem-emet の IR.hs の 52–59 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-emet/src/Golem/Emet/IR.hs#L52-L59)）。
  Emet の値には、隠れた欄として付く（[IR.hs の 108–111 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-emet/src/Golem/Emet/IR.hs#L108-L111)）。
- 隠れた欄の無いノードは、新しいノードとして読み戻され、位置はファイルの先頭、ラベルと言語は無しになる（[IR.hs の 457–460 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-emet/src/Golem/Emet/IR.hs#L457-L460)）。
  仕様書も、フィルタが作ったノードはファイルの先頭の位置を持つと書いている（`docs/specifications.md` の「意味論 IR のデータ型」の節）。
- 三つの見本のフィルタは、文書をたどる部分がバイト単位で同じである。
  その部分は、中身が変わったブロックを `Block.Heading n attrs xs` などで、注を `Inline.Note` などで作り直す（[number-sugar.emet の 151–208 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/extensions/number-sugar.emet#L151-L208)）。
  Emet には、元のノードの隠れた欄を保ったまま中身を替える手段が無い。
- 見本のフィルタが警告に使う組み込み（`Inline.unknownEmojiShortcode`、`Inline.malformedNumberSugar`、`Inline.malformedRubySugar`）は、文字列だけを受け取り、位置を受け取らない（[Builtins.hs の 230–234 行](https://github.com/tett23/golem/blob/97feb26ea8d53bc5129540887174bec8254a975e/modules/golem-emet/src/Golem/Emet/Builtins.hs#L230-L234)）。
  `Inline.unknownEmojiShortcode` は、絵文字の命令も使う（[emoji.emet の 51 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/extensions/emoji.emet#L51)）。
  絵文字のフィルタは `emoji.emet` を取り込んでいる（[emoji-sugar.emet の 17 行](https://github.com/tett23/golem/blob/a598823d82ed337b831f8cfb743101434b9b3ec5/extensions/emoji-sugar.emet#L17)）。
- Emet の作用は、関数の型の要求の列に出る（[docs/adr/0161](0161-emet-requirements-and-driver-handlers.md)）。
  要求の一覧は、[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md) の「操作とハンドラの範囲」が、ドライバの操作の要求（`notes`、`diagnostics` など）で補っている。
  要求の名前は、どれも英小文字で始まる。
  シグネチャの要求の検査と `manifest.toml` での許可は、0161 の「要求の合成と伝わり方」と「`manifest.toml` での許可」にある。
  0603 のテスト設計は、三つのフィルタがドライバの作用を使わないことを型検査で確かめるとしている（[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) の「テスト設計」）。
- 数のフィルタを当てたプロジェクトで、`@label sec` を付けた `# 第##1##章` を `[ref-title sec]` で参照すると、`a.gm:4:4: error[G04003]: 存在しないラベルへの参照です: sec` になった。
  見出しを `# 第一章` にした対照では、G04003 は出なかった。

## 実装すること

### 位置を取る警告の組み込み

フィルタだけが使う `Inline.malformedNumberSugar` と `Inline.malformedRubySugar` は、最初の引数に `Span` を取る形に変える（`Span -> String -> List Inline`）。
`Span` は [root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の型である。
警告（G02350、G02351）は、渡された範囲に出す。

`Inline.unknownEmojiShortcode` は、絵文字の命令（`extensions/emoji.emet` の `emoji`）が使うので、型を変えない。
命令から呼んだときの位置は、今のとおり命令の位置で、それが正確な位置である。
フィルタのために、組み込みの関数 `Inline.unknownEmojiShortcodeAt :: Span -> String -> List Inline` を足す。
出す警告は G02348 で、渡された範囲に出す。

`Inline.unknownKunojiArgument`（G02352）は、くの字点の命令だけが使い、命令の位置が正確な位置なので、変えない。

渡された `Span` が空の Span のときは、警告を、組み込みを呼んだ式の `.emet` の範囲に出す。

`Inline.malformedNumberSugar` と `Inline.malformedRubySugar` の型が変わるので、この変更は v1.0.0 の互換を壊す変更としてリリースノートに書く。

### フィルタからコマンドを呼ぶ組み込み

Emet に、組み込みの関数 `Inline.call :: Span -> String -> List Inline.Arg -> <command> List Inline` と、データ型 `Inline.Arg` を足す。
`Inline.Arg` は、語の位置引数 `Inline.Word String` と、語のキーワード引数 `Inline.Keyword String String` の二つの構成子を持つ。
語は、`.gm` の原稿の引数の語と同じく読む。

`Inline.call sp name args` は、そのフィルタを当てているファイルの評価の文脈で、インラインのコマンド `name` をその場で呼び、結果のインラインの一覧を返す。
名前解決は原稿の中の呼び出しと同じで、`@import` の関数とプラグインによる上書きも当たる。
原稿の中の呼び出しなら呼び出しの範囲に出る diagnostic は、`sp` に出す。
`sp` が空の Span のときは、`Inline.call` を呼んだ式の `.emet` の範囲に出す。
呼ばれた Emet の関数の実行時の誤りのように、`.emet` の位置に出る diagnostic は、主の位置をそのままにし、副の位置に `sp` を一つ足す。
結果は意味論 IR のインラインなので、フィルタは結果を調べられる。
意味論 IR に、未評価の呼び出しを表す構成子は足さない。

`Inline.call` はドライバの作用なので、Emet の新しい要求 `command` を持つ。
`command` は、[docs/adr/0161](0161-emet-requirements-and-driver-handlers.md) の「要求の一覧」と、[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md) の「操作とハンドラの範囲」の表に足す要求である。
`Inline.call` を使う関数の型には、0161 の「要求の合成と伝わり方」のとおり、要求 `command` が出る。
`command` のハンドラは、フィルタを当てるときにだけドライバが渡す。
ハンドラは golem-eval が作り、確定した後の評価の文脈と状態で、一つのインラインのコマンドを評価する。
golem-eval の外に `evalCommand` を公開しない。

`command` を要求してよいのは、`pub filter` の関数と、種類の語の無い関数だけである。
`pub inline`、`pub block`、`pub fn` の関数の型が要求 `command` を持つときは、新しい E05110（エラー）を、シグネチャのその要求の位置に出す。
これらの関数は `.gm` から呼ばれ、そこには `command` のハンドラが無いためである。
`command` は `manifest.toml` の `[functions.requires]` には書かず、E05104 の対象にしない。
使える場所を E05110 が型の検査で限るので、本の設定で許す必要が無いためである。

呼び出しの評価は、次のとおりとする。

- 見出しの外の呼び出しとして評価する。
- 呼び出しは、確定した後の評価の状態から始め、同じフィルタの前の呼び出しが足した使用の記録を加えた状態で評価する。
- 呼び出しの後の状態のうち、名前の使用の記録（`stRefs`、`stNsRefs`、`stListedRefs`）の変化は残す。
  `@import` の関数を上書きに使ったことを、使われていない取り込みの検査に数えるためである。
- 呼び出しが状態に足した diagnostic（`stDiags`）は、呼び出しの diagnostic として扱う。
- 手数の欄（`stBuiltinFuel`）は、呼び出しのあいだだけのものとし、呼び出しの後は呼ぶ前の値に戻す。
- それ以外の欄のどれかが変わったとき、または結果が注を含むときは、変化を捨て、新しい G02354（エラー）を `sp` に出し、空の一覧を返す。
  それ以外の欄は、注の番号と本体、注の参照、図版の画像、図形の表などで、フィルタの前に確定したものとして後の段が読む。
  インラインのうち、ラベルを持てるのは注だけなので、結果に注を含めないことで、ラベルも増えない。
- ドライバは、フィルタを当てる関数に確定した状態を渡し、フィルタは文書と diagnostic に加えて、残した使用の記録を返す。
  使用の記録（`erUsage`）は、フィルタの後の使用の記録で作る。
- 呼んだ関数が Emet の関数のときの手数は、フィルタの手数に足し、フィルタの上限で止める。
  上限を超えたときの E04100 の位置は、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の規則に従う。
- ハンドラは、評価の前に、`staticCommandChecks` が原稿の呼び出しにする検査（ブロックのコマンドの名前、知らない名前、引数の数）を、この一つの呼び出しに行う。
  誤りは、原稿の中の呼び出しと同じコードの diagnostic として `sp` に出し、誤りがあればコマンドを評価せずに空の一覧を返す。
- 呼び出しの diagnostic は、フィルタの diagnostic の並びに、呼んだ順に入る。

`Inline.call` を使うフィルタは、wasm のプラグインとしてはそのまま配れない。
wasm のプラグインから呼ぶ仕組み（ホストの関数）は、Emet を wasm にコンパイルする ADR で決める。

### 隠れた欄を受け継ぐ組み込み

Emet に、組み込みの関数 `Block.inherit :: Block -> Block -> Block` と `Inline.inherit :: Inline -> Inline -> Inline` を足す。
`inherit old new` は、次の順に判定する。

1. `old` が原稿の位置を持たないとき（フィルタが作ったノードのとき）は、`new` をそのまま返し、diagnostic を出さない。
2. `old` と `new` の構成子が違うときは、新しい G02353（エラー）を `old` の位置に出し、`new` をそのまま返す。
   ラベルが別の種類のノードに移ると、参照の先の意味が変わるためである。
3. それ以外のときは、`new` に、`old` の隠れた欄のすべて（原稿の位置、ラベル、言語、注の番号、図版のアウトラインと配置、表スタイルの名前）を付けて返す。

規則 1 の「原稿の位置を持たない」は、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の借りた位置だけを持つときを含む。
前のフィルタが作ったノードは、次のフィルタには原稿の位置を持たないノードとして渡るので、規則 1 に当たり、G02353 は出ない。

地の文どうしの `Inline.inherit` は、二つの文字列が等しいときは `old` の出どころの表を保つ。
文字列が違うときは、`new` の文字列の全体を `old` の原稿の位置に写す一つのノードの区間にする（[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) の出どころの表）。

### 記号の名前を読む組み込み

Emet に、組み込みの関数 `Symbol.name :: Symbol -> String` を足す。
`Symbol.name` は、記号を意味論 IR に保存するときの名前の文字列を返す。
`==` が認める型は変えない。

### 見本のフィルタ

三つの見本のフィルタ（`extensions/number-sugar.emet`、`extensions/ruby-sugar.emet`、`extensions/emoji-sugar.emet`）を、次のとおりに直す。

- 中身を書き換えたブロックと注は、`Block.inherit` と `Inline.inherit` で、元のノードの隠れた欄を受け継ぐ。
- 文字スタイルの中は、`Symbol.name` が `code` を返すものだけを書き換えず、ほかの文字スタイルの中は書き換える。
  `[code: …]` と `[style code: …]` は、どちらも名前が `code` の文字スタイルである。
- 書き換えで作るノードには、`Inline.spanOf` で求めた糖衣構文の範囲を `Inline.at` で付け、警告の組み込みにも同じ範囲を渡す。
- 数のフィルタは、表記名の形を、外す前の本体と同じ「英小文字で始まり、英小文字、数字、`-` が続く名前」とする。
  形の合う `##N##` を `Inline.call sp "number-text" [Inline.Word N]` の結果に、`##N:S##` を `Inline.call sp "number-text" [Inline.Word N, Inline.Keyword "style" S]` の結果に置き換える。
  知らない表記名や範囲を超える数の検査は、呼び出した `number-text` がする。
  G02350 は、`##` の直後に ASCII の数字が続くのに、`N` か `S` の形が合わないときだけに使う。
  数のフィルタは要求 `command` を持つ。
- 絵文字のフィルタは、`extensions/emoji.emet` に足す公開の関数 `emojiOf :: String -> Maybe String` を使い、表に無い名前には `Inline.unknownEmojiShortcodeAt` を使う。
  `emojiOf` は、短縮名を名前の表で引き、絵文字の文字列を返す。`.gm` から呼ぶ関数ではないので、種類の語を付けない。
  ルビと絵文字のフィルタは、今のとおり要求を持たない。

### 仕様書と diagnostic の一覧

`docs/specifications.md` の次の節を直す。

- 「意味論 IR のデータ型」：`Inline.call`、`Inline.Arg`、`inherit`、`Symbol.name` を書く。
- 「extensions の糖衣構文のフィルタ」：表記名の三つの限定、G02350 にまとめた扱い、文字スタイルの中に入らないこと、ラベルと位置が落ちること、上書きが当たらないこと、三つともドライバの作用を使わないことを書いた文を、この ADR の振る舞いに書き換える。
  `Inline.call` の評価のしかた、捨てる状態、G02354 もここに書く。

`docs/golem-emet/specifications.md` の次の節を直す。

- 「組み込みのモジュール」：`Inline.call`、`Inline.Arg`、`inherit`、`Symbol.name`、`Inline.unknownEmojiShortcodeAt` を書く。
- 「diagnostic を出す組み込み」：型を変えた二つの組み込みと、足した組み込みを書き、フィルタから呼んだときにファイルの先頭に出すと書いた文を、渡された範囲に出すと書き直す。
- 「要求」：要求 `command`、そのハンドラをフィルタにだけ渡すこと、E05110 を書く。

`docs/diagnostics.md` は、E05110、G02353、G02354 の節を足す。
G02348、G02350、G02351 の節の位置の説明を、フィルタでは糖衣構文を書いた範囲に直す。
G02350 の節の説明から、知らない表記名と範囲を超える数を外す。
利用者のマニュアルの糖衣構文の節と、`extensions/` の二つの README も、同じ振る舞いに直す。

### ステータスの記録

採択したら、[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) のステータスの配列に、次の四つの要素を足す。
数のフィルタは要求 `command` を持ち、0603 の「ドライバの作用を使わず、wasm のプラグインとして配れる形」と、それを確かめる型検査のテストを満たさなくなるので、その二つは置き換え（`replace`）とする。
ルビと絵文字の規則を含む「見本のフィルタ」の節のほかの部分は、補足（`supplement`）とする。

```text
{"part":"実装すること の 見本のフィルタ","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
{"part":"実装すること の 見本のフィルタ の ドライバの作用を使わない形、および テスト設計 の ドライバの作用を使わないことの型検査","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"replace"}
{"part":"実装すること の 新しい diagnostic","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
```

0603 の不変条件 I2 は、出力が等しいことだけを決めている。
この ADR の I8 は、それに diagnostic の等しさと位置を足すので、補足とする。

```text
{"part":"不変条件 の I2","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
```

[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の G02348 の組み込みに範囲を取る組み込みを足し、`emoji.emet` に公開の関数 `emojiOf` を足すので、0602 のステータスの配列にも、次の二つの要素を足す。

```text
{"part":"実装すること の 新しい diagnostic","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
{"part":"実装すること の Emet の関数として配る三つの命令 の 絵文字の短縮名（`extras/emet/emoji.emet` の `emoji`）","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
```

要求 `command` を足し、それを E05104 の対象から外すので、[docs/adr/0161](0161-emet-requirements-and-driver-handlers.md) のステータスの配列に次の二つの要素を、[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md) のステータスの配列に次の一つの要素を足す。

```text
{"part":"要求の一覧","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
{"part":"`manifest.toml` での許可","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
```

```text
{"part":"実装すること の 操作とハンドラの範囲","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"}
```

## 実装しないこと

- ブロックのコマンドを呼ぶこと。必要になったら、別の ADR で決める。
- 意味論 IR に、未評価の呼び出しを表す構成子を足すこと。
- 見出しの中の呼び出しとして評価すること。見本のフィルタが呼ぶ `number-text` は、見出しの中か外かで結果が変わらない。
- `Inline.call` から、注やラベルを作るコマンドを呼ぶこと。
- 呼び出しの引数に、語のほかの値（式、散文、文字列のリテラル）を渡すこと。見本のフィルタには語で足りる。
- `==` で記号を比べること。`Symbol.name` で足りる。
- 意味論 IR の表記を三つより増やすこと。
- パーサーの段で利用者が記法を足す仕組み（0603 の「実装しないこと」のまま）。

## 不変条件

- I1: `inherit old new` の結果は、`old` が原稿の位置を持ち、`old` と `new` の構成子が等しいとき、`new` と同じ欄と、`old` と同じ隠れた欄を持つ。
- I2: `inherit old new` は、`old` が原稿の位置を持たないとき、構成子が等しいかによらず、`new` と等しく、diagnostic を出さない。
- I3: `inherit old new` は、`old` が原稿の位置を持ち、`old` と `new` の構成子が違うとき、G02353 のエラーを `old` の位置に一つ出し、`new` を返す。
- I4: 三つの見本のフィルタのどれかを当てた原稿で、各参照が指すラベルと、そのラベルを持つノードの原稿の位置は、フィルタを当てない原稿と等しく、G04003 は出ない。
- I5: `Symbol.name s` は、`s` を意味論 IR に保存したときの名前の文字列と等しい。
- I6: 三つの見本のフィルタは、名前が `code` の文字スタイルの中を変えず、ほかの文字スタイルの中を、文字スタイルの外と同じく書き換える。
- I7: `Inline.call` の後の評価の状態は、名前の使用の記録（`stRefs`、`stNsRefs`、`stListedRefs`）と diagnostic の一覧のほかの欄で、呼ぶ前と等しい。ほかの欄を変えるか、結果が注を含むコマンドを呼んだときは、G02354 が一つ出て、結果は空の一覧である。
- I8: 数のフィルタを当てた原稿の出力は、`##…##` を同じ中身の `[number-text …]` に書き換えた原稿の出力と等しい。二つの原稿の diagnostic は、コードと重大度の組の多重集合が等しい。フィルタを当てた原稿で、ある記法の `Inline.call` が出す diagnostic のうち、`.emet` の位置に出るもののほかの主の位置は、その `##…##` を書いた範囲である。この性質は、`number-text` を `@import` の関数で上書きした原稿でも成り立つ。
- I9: 見出しの外の位置で、I7 の使用の記録のほかの状態の欄を変えず、注を返さないコマンド `n` について、`Inline.call sp n args` の結果は、原稿の `sp` の位置に `[n args]` を書いて評価した結果と等しく、出る diagnostic のコードと重大度の組の多重集合も等しい。`Inline.call` が出す diagnostic のうち、`.emet` の位置に出るもののほかの主の位置は `sp` である。
- I10: 見本のフィルタが出す警告（G02348、G02350、G02351）の主の位置は、その糖衣構文を書いた原稿の範囲である。
- I11: 数のフィルタが出す G02350 は、`N` か `S` の形が合わない記法だけに出て、一つの記法に一つである。
- I12: 絵文字の命令 `emoji` が出す G02348 の位置は、この ADR の前と同じく命令の位置である。
- I13: `Inline.call` を使う関数の型は、要求 `command` を持つ。
- I14: `pub inline`、`pub block`、`pub fn` の関数の型が要求 `command` を持つとき、E05110 がその要求の位置に一つ出る。`pub filter` と種類の語の無い関数には出ない。
- I15: `Inline.call` で `@import` の関数を呼んだフィルタを当てた原稿では、その取り込みは使われたと数えられ、使われていない取り込みの diagnostic は出ない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@label sec` を付けた `# 第##1##章` と `[ref-title sec]`、数のフィルタあり | G04003 が出ず、参照は元の見出しの位置を指す | I1, I4 |
| `@label p1` を付けた段落の `東京((とうきょう))` と、その参照、ルビのフィルタあり | ラベルと位置が残る | I1, I4 |
| ラベルを付けた注の中の `##6##` と、その参照、数のフィルタあり | ラベルと注の番号が残る | I1, I4 |
| 表スタイルを持つ表のセルの `##6##`、数のフィルタあり | 表スタイルの名前が残る | I1 |
| フィルタが作った段落を `old` に、見出しを `new` にした `Block.inherit` | `new` と等しく、diagnostic なし | I2 |
| 原稿の段落を `old` に、見出しを `new` にした `Block.inherit` | G02353 が一つ | I3 |
| `Symbol.name` に `code` と `emphasis` の記号 | `"code"` と `"emphasis"` | I5 |
| `[code: ##6##]` と `[style code: ##6##]`、数のフィルタあり | 変わらない | I6 |
| `[strong: ##6##]`、数のフィルタあり | `[strong: [number-text 6]]` と同じ出力 | I6, I8 |
| `[style emphasis: 東京((とうきょう))]`、ルビのフィルタあり | 文字スタイルの中にルビ | I6 |
| 注を作るコマンドを `Inline.call` で呼ぶフィルタ | G02354 が一つ、結果は空、注の番号は変わらない | I7 |
| `##17:tcy##`、`##6:kanji##`、`##6:kanji-digits##`、`##6##`、数のフィルタあり | 同じ位置の `[number-text …]` と同じ出力 | I8 |
| `##9223372036854775807##` と `##9223372036854775808##`、数のフィルタあり | 同じ位置の `[number-text …]` と同じ出力と diagnostic | I8 |
| 3 行め 5 桁めの `##5:roman##`、数のフィルタあり | 3 行め 5 桁めから始まる G02019 のエラーが一つ | I8 |
| 1 行に `##5:roman##` を二つ、数のフィルタあり | G02019 が二つ、それぞれの記法の範囲 | I8 |
| `number-text` を `@import` の関数で上書きした原稿の `##6##`、数のフィルタあり | 上書きの関数の結果、G02354 なし、取り込みは使われたと数える | I7, I8, I15 |
| 図版の画像を登録するコマンドを `Inline.call` で呼ぶフィルタ | G02354 が一つ、結果は空 | I7 |
| `Inline.call` で `number-text` を呼び、結果を調べるフィルタ | 結果は数のノード | I9 |
| `Inline.call` で知らない名前を呼ぶフィルタ | 原稿の中と同じコードの diagnostic が `sp` に一つ | I9 |
| 2 行めの `かな((よみ))`、ルビのフィルタあり | 2 行めのその範囲に G02351 が一つ | I10 |
| 4 行めの `:nosuchname:`、絵文字のフィルタあり | 4 行めのその範囲に G02348 が一つ | I10 |
| `##012##` と `##5:Roman##`、数のフィルタあり | そのまま残り、それぞれの範囲に G02350 の警告が一つ | I10, I11 |
| `[emoji nosuchname]` の命令 | 命令の位置に G02348 が一つ | I12 |
| `Inline.call` を使い、シグネチャに `command` を書かない関数 | E05101 が一つ | I13 |
| `pub inline f :: String -> <command> Inlines` | E05110 が一つ | I14 |
| `pub filter "f" f :: Blocks -> <command> Blocks` | E05110 は出ない | I14 |

## 受けいれ条件

なし。
I1 から I15 は、自動のテストで確かめる。

## テスト設計

- I1、I2、I3、I5: golem-emet のテストで、組み込みを直に呼んで確かめる。I1 は、ブロックの構成子と注の構成子のそれぞれで確かめる。
- I7、I9、I15: golem-driver のテストで、テストの入力の `.emet` に `Inline.call` を使うフィルタを書いて確かめる。I7 は、呼ぶ前と後の評価の状態の欄を、使用の記録と diagnostic の一覧を除いて比べる。I9 は、同じ位置に `[n args]` を書いた原稿と、出力と diagnostic のコードと重大度の一覧を比べる。
- I8: golem-driver のテストで、境界の表の入力を、数のフィルタを当てた原稿と、`[number-text …]` に書き換えた原稿の二通りで組み、出力と、diagnostic のコードと重大度の多重集合を比べる。フィルタを当てた原稿の diagnostic の主の位置が記法の範囲であることも確かめる。上書きの関数を `@import` した原稿でも比べる。
- I4、I6、I10、I11、I12: `extensions/` の三つのフィルタと絵文字の命令を読み込む golem-driver のテストで、境界の表の入力を組んで確かめる。I4 は、ラベルを付けた見出し、段落、箇条書き、注のそれぞれで、フィルタを当てた原稿と当てない原稿を組み、参照が指すラベルとノードの位置を比べる。
- I13、I14: golem-emet の型検査のテストで確かめる。
- 0603 の I1 から I7 のテストは、名前を変えずに残し、すべて通ることを確かめる。0603 の I2 のテストは出力の比較のまま残し、diagnostic と位置の比較は、この ADR の I8 のテストで別に行う。0603 の境界の表の警告の行は、位置も比べるように直す。0603 のテスト設計の「ドライバの作用を使っていないことの型検査」は、ルビと絵文字のフィルタだけに当て、数のフィルタは要求 `command` だけを持つことを確かめる形に直す。

## トレードオフ

評価の文脈でコマンドを呼ぶハンドラと、組み込みを足すので、実装は大きくなる。
その代わりに、糖衣構文は、外す前の本体と同じ diagnostic を同じ位置に出し、上書きも当たる。
利用者は、フィルタで足した記法の誤りを、本体の記法の誤りと同じように直せる。

`Inline.call` は、確定した後の状態でコマンドを評価し、注とラベルの変化を認めない。
そのため、注やラベルを作るコマンドはフィルタから呼べない。
糖衣構文で数を書く用途には、状態を変えないコマンドで足りる。

`Inline.call` を使う数のフィルタは、0603 が目指した wasm のプラグインとしての配布に、そのままでは使えない。
上書きを効かせることを、配布の形より優先した。

警告の組み込みの型を二つ変えるので、それを使っていた利用者のフィルタは、型の誤りになる。
二つの組み込みは 0603 で足したばかりで、見本のほかの利用は見込んでいない（見込みは未確認）。
絵文字の組み込みは命令が使うので、型を変えずに新しい組み込みを足した。

## 参考文献

- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)
- [root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md)
- [root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)
- [root ADR 0453](0453-override-built-in-commands-by-listed-imports-and-plugins.md)
- [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)
- [root ADR 0583](0583-type-closed-choices-and-style-symbols.md)
- [docs/adr/0161](0161-emet-requirements-and-driver-handlers.md)
- [root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)
