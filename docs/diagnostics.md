# diagnostic のコード

この文書は、Golem が出す diagnostic のコード（`G01001` など）を一つずつ説明する。
diagnostic は、コードと一行のメッセージだけを出す。
コードが何を表し、どう直せばよいかを、ここで引けるようにする。
`golem explain <コード>` は、この文書の節をそのまま表示する（[golem-cli ADR 0005](golem-cli/adr/0005-explain-diagnostic-codes.md)）。
LSP の diagnostic の `codeDescription` は、GitHub の上のこの文書の節を指す。

プラグインが出す diagnostic のコードは、この文書の対象外である。
プラグインのコードは `<プラグインの宣言の名前>/<英小文字で始まり、英小文字、数字、- だけからなる列>` の形で（[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md)、[docs/adr/0139](adr/0139-plugin-diagnostic-code-starts-with-letter.md)）、後ろの部分はプラグインが決めるので、プラグインの文書を参照する。

コードは、以前は `G` と 4 桁の数字だった（[docs/adr/0061](adr/0061-five-digit-diagnostic-codes.md)）。
4 桁のコードは廃止したので、`golem explain` も `silence-notices` と `silence-info` も受け付けない。
監査の記録（`docs/audits/`）など、コミットの後に書き換えない文書には、4 桁のコードが残っている。
4 桁のコードは、段階の 2 桁と番号の 2 桁のあいだに `0` を一つ足して読み替える（`G0258` は `G02058`、`G0910` は `G09010`）。

## 節の形

各コードの節は、`## G01001` の見出しから始まる。
見出しにはコードだけを書くので、節の URL は `diagnostics.md#g01001` になる。
節は次のものを、この順に持つ。

- **題**：見出しの次の段落。一行で書き、`golem explain` の一覧に使う。
- **重大度**：`- 重大度:` の行。エラー、警告、dev では警告、prod ではエラー、お知らせ、情報、プリフライトの設定による、のいずれかを書く。プリフライトの設定によるコードには、括弧で組み込みの設定 `print` の既定を添える（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。エラーが一つでもあれば、ビルドは失敗し、終了コードは 1 になる。お知らせは終了コードに影響せず、`manifest.toml` の `[diagnostics]` の `silence-notices` と、コマンドの `--no-notices` で抑制できる（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。情報は、コマンドに `--verbose`（`-v`）を付けたときだけ出す。終了コードと出力に影響せず、`[diagnostics]` の `silence-info` で止められ、`silence-notices` と `--no-notices` の対象ではない（[docs/adr/0104](adr/0104-info-severity.md)）。
- **状態**：`- 状態:` の行。使用中か廃止を書く。
- **意味**：`### 意味` の小見出し。いつ出るかを書き、メッセージの文言、段階とモジュール、ADR を添える。メッセージの引数を埋める部分は `<名前>` のように書く。番号を書いた ADR が見つからないコードは「ADR なし」とし、番号に触れているだけの ADR があれば併記する。
- **主な原因**：`### 主な原因` の小見出し。よくある原因を書く。廃止したコードでは省ける。
- **直し方**：`### 直し方` の小見出し。廃止したコードでは、代わりの書き方を書く。

節はコードの昇順に並べる。
golem をビルドするときにこの文書を埋め込み、節の形を検査する。
形の崩れた文書では、golem をビルドできない。

ソースで使っているコードがすべて状態「使用中」で載っていること、状態「使用中」のコードがすべてソースで使われていること、重大度が `profileDependentCodes` と `noticeCodes` と `infoCodes` と `preflightCodes` に合うことは、golem-driver のテスト（`modules/golem-driver/test/Main.hs`）が確かめる。
新しいコードを足すときは、同じ変更でこの文書に節を足す。
使わなくなったコードは、節を消さずに状態を「廃止」にする。

## 番号の区分

コードは `G` と 5 桁の数字からなる。
上 2 桁が diagnostic を出す段階を表し（[golem-syntax ADR 0001](golem-syntax/adr/0001-source-spans-and-diagnostics.md)）、下 3 桁がその段階の中の番号である（[docs/adr/0061](adr/0061-five-digit-diagnostic-codes.md)）。
番号の 000 から 099 は、4 桁のコードを写したものに取っておく。
新しいコードには、100 から 999 の番号を割り当てる（評価なら G02100 から）。
一度使った番号は、ほかの意味に使い回さない。

| 上 2 桁 | 段階 | 主なモジュール |
| --- | --- | --- |
| 01 | 構文（読み込みと解析） | golem-parser |
| 02 | 評価 | golem-eval（プラグインのコマンドは golem-evaluate） |
| 03 | プロジェクト（`manifest.toml`、`style.toml`、import） | golem-project、golem-evaluate、golem-driver、golem-eval |
| 04 | 文書の組み立て（ラベル、相互参照、目次） | golem-assemble |
| 05 | lint | golem-lint |
| 06 | プラグイン | golem-plugin、golem-evaluate |
| 07 | レイアウト（版面、改ページ、傍注、表） | golem-layout-spec、golem-layout、golem-typeset、golem-assemble、golem-driver |
| 08 | 出力（フォント、出力インテント） | golem-typeset、golem-driver |
| 09 | プリフライト | golem-preflight |
| 10 | Markdown の読み込み（`golem import markdown`） | golem-markdown |

Markdown の読み込みのコードは、[root ADR 0607](adr/0607-import-markdown-as-golem-source.md) が決めたとおり、G10001 から G10010 の番号を使う。
これは、新しいコードに 100 から 999 の番号を割り当てる上の決まりの例外である。

G01031 は既存の番号を保ち、本体の束縛後に評価（golem-eval）で判定する（[root ADR 0473](adr/0473-normalize-paragraph-blocks-before-body-binding.md)）。

関数を書く言語 Emet（`.emet`）のコードは、`E` と 5 桁の数字からなる（[docs/adr/0160](adr/0160-emet-function-language-core.md)）。
形は `G` のコードと同じで、上 2 桁が段階、下 3 桁が段階の中の番号であり、番号は 100 から使う。
`E` の節は、コードの昇順に従って `G` の節より前に並ぶ。

| 上 2 桁 | 段階 | 主なモジュール |
| --- | --- | --- |
| 01 | 構文 | golem-emet |
| 02 | 名前と型 | golem-emet |
| 03 | パターンマッチの網羅性 | golem-emet |
| 04 | 評価の上限と循環 | golem-emet |
| 05 | 要求（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)） | golem-emet、golem-evaluate |
| 06 | `.gm` から使う関数の宣言と出力（[docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)） | golem-emet |
| 07 | lint（[docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)） | golem-emet、golem-evaluate |

`.emet` の原因が `.gm` と同じ誤りは、`G` のコードを使う。
読み込みの誤りは [G01001](#g01001)、[G01002](#g01002)、[G01003](#g01003)、`import` のパスの誤りは [G03002](#g03002)、[G03003](#g03003) である。
要求 `file` のパスの誤りも [G03003](#g03003) と [G03004](#g03004) である（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)）。
数の演算の誤りは式文脈と同じ 02 のコード（[G02003](#g02003) など）で、位置は `.emet` の中である。
`.gm` から関数を呼ぶときの `.gm` の側の誤り（引数の数と型、散文スロットと本体）は、`G` のコード（[G02119](#g02119) から [G02123](#g02123)）である（[docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)）。

重大度がプロファイルで変わるコードは `Golem.Syntax.Diagnostic.profileDependentCodes` にまとめてあり、dev では警告、prod ではエラーになる。
今は [G03010](#g03010)、[G05004](#g05004)、[G07127](#g07127)、[G07128](#g07128)、[G08100](#g08100)、[G08103](#g08103) の六つである。
ただし、[G08100](#g08100) は、PDF/X-4 の出力（`style.toml` の `[color] intent` があるときの `pdf` のターゲット）では、プロファイルによらずエラーになる（[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）。
[G02005](#g02005) は、prod でだけ出る警告である。

09 のコードは、`golem preflight` だけが出す（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。
[G09002](#g09002) から [G09021](#g09021) と、[G09107](#g09107) から [G09109](#g09109) の重大度は、プリフライトの設定（`preflight.toml`）で決まり、`Golem.Syntax.Diagnostic.preflightCodes` にまとめてある。
設定で選べるのはエラー、警告、off で、お知らせと情報は選べない。
[G09001](#g09001) は設定のファイルの誤りで、常にエラーである。
09 のコードのメッセージと事実（JSON の `facts`）に書く長さは mm で、小数点以下 2 桁に、等距離なら偶数の側へ丸めて書く。
末尾の 0 は残し、単位の前に空白を入れない（`0.06mm`、`3.00mm`。[docs/adr/0103](adr/0103-single-place-for-unit-conversions.md)）。
[G09013](#g09013) のはみ出しの量だけは、小数点以下 2 桁に切り上げて書く（[docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)）。

## お知らせ

お知らせは、誤りではないが書き手が知っておいたほうがよいことを伝える重大度である（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。
直すべきものは警告にし、直さなくてよいものをお知らせにする。
お知らせは終了コードに影響せず、プロファイルで重大度が変わらず、出力も変えない。
人が読む形式と JSON の形式では、エラーと警告の後、情報の前に並ぶ。

お知らせのコードは `Golem.Syntax.Diagnostic.noticeCodes` にまとめてある。
今は次の二十七である。

| コード | 種類 | 段階 |
| --- | --- | --- |
| [G02062](#g02062) | 上書き | 評価 |
| [G02063](#g02063) | 一般的でない書き方 | 静的パス、評価 |
| [G02064](#g02064) | 効果のない書き方 | 静的パス、評価 |
| [G02079](#g02079) | 効果のない書き方 | 静的パス、評価 |
| [G02094](#g02094) | 一般的でない書き方 | 静的パス、評価 |
| [G03023](#g03023) | 既定の使用 | プロジェクト |
| [G03100](#g03100) | 効果のない書き方 | プロジェクト、評価 |
| [G03120](#g03120) | 既定の使用 | プロジェクト |
| [G03134](#g03134) | 処理系による調整 | プロジェクト |
| [G04007](#g04007) | 効果のない書き方 | 文書の組み立て |
| [G04008](#g04008) | 効果のない書き方 | 文書の組み立て |
| [G04009](#g04009) | 効果のない書き方 | 文書の組み立て |
| [G04011](#g04011) | 処理系による調整 | 文書の組み立て |
| [G07030](#g07030) | 処理系による調整 | レイアウト |
| [G07039](#g07039) | 処理系による調整 | レイアウト |
| [G07045](#g07045) | 処理系による調整 | 出力 |
| [G07046](#g07046) | 処理系による調整 | レイアウト |
| [G07100](#g07100) | 一般的でない書き方 | レイアウト |
| [G07101](#g07101) | 処理系による調整 | 出力 |
| [G07112](#g07112) | 処理系による調整 | レイアウト |
| [G07113](#g07113) | 処理系による調整 | レイアウト |
| [G07123](#g07123) | 効果のない書き方 | レイアウト |
| [G07124](#g07124) | 効果のない書き方 | レイアウト |
| [G07126](#g07126) | 処理系による調整 | 出力 |
| [G08008](#g08008) | 既定の使用 | 出力 |
| [G08139](#g08139) | 処理系による調整 | 出力 |
| [E02109](#e02109) | 効果のない書き方 | Emet の型の検査 |

抑制できるのはお知らせと情報だけであり、エラーと警告を抑制する手段はない。
`manifest.toml` の `[diagnostics]` の `silence-notices` に並べたコードのお知らせは、`golem build`、`golem check`、`golem lint`、LSP のどれにも出ない。
`golem build`、`golem check`、`golem lint` に `--no-notices` を付けると、その実行に限り、すべてのお知らせを出さない。

```toml
[diagnostics]
silence-notices = ["G02062", "G04007"]
```

### 廃止予定の手順

記法と設定のキーを廃止するときは、次の順に進める（[docs/adr/0174](adr/0174-compatibility-promises-for-1-0.md)）。
いつ予告し、いつエラーにしてよいかは、互換性の文書 [docs/compatibility.md](compatibility.md) の「廃止の手順」に従う。

1. 廃止を決める ADR で、廃止予定のお知らせのコードを決める。メッセージは「〜は廃止予定です」で始め、代わりの書き方を続ける。この文書の節の「直し方」に、書き換えの前と後の例を置く。
2. 1.0.0 の後は、そのお知らせを minor のバージョンで出し始めることで、廃止を予告する。予告した書き方は、1.x のあいだ受け付け続ける。リリースノートの「変更」の項と、互換性の文書の廃止予定の一覧に挙げる。1.0.0 より前は、プレリリースを含むリリースで一度お知らせを出せば、次のリリースでエラーにしてよい。
3. 1.0.0 の後は次の major のバージョンで、ADR を作ってその書き方をエラーにする。エラーには新しいコードを割り当て、お知らせのコードは状態を「廃止」にする。番号は使い回さない。`silence-notices` にそのコードを書いたプロジェクトは [G03024](#g03024) になるので、リリースノートに、その行を消すよう書く。

## 情報

情報は、お知らせより下の重大度である（[docs/adr/0104](adr/0104-info-severity.md)）。
組版の規則どおりに処理系が行ったことの記録で、書き手が知らなくても困らないものを伝える。
`golem build`、`golem check`、`golem lint` に `--verbose`（短い形は `-v`）を付けたときにだけ出し、付けなければ出さない。
人が読む形式でも JSON の形式でも同じである。
情報は終了コードに影響せず、プロファイルで重大度が変わらず、出力も変えない。
`--verbose` を付けても付けなくても、出力のバイト列は同じである。
人が読む形式と JSON の形式では、お知らせの後、最後に並ぶ。
LSP では、目立たない表示の `Hint` として、つねに公開する。

お知らせと情報を分ける基準は、書き手がそれを知る必要があるかどうかである。
原稿か設定に理由があり、書き手が知っておいたほうがよいものはお知らせにする。
処理系が組版の規則どおりに行ったことで、見落としても困らないものを情報にする。
迷うものはお知らせにする。
一つのコードの重大度は一つに決まり、同じコードが場合によってお知らせになったり情報になったりすることはない。

情報のコードは `Golem.Syntax.Diagnostic.infoCodes` にまとめてある。
今は次のものがある。

| コード | 種類 | 段階 |
| --- | --- | --- |
| [G01031](#g01031) | 効果のない書き方 | 評価 |
| [G02254](#g02254) | 効果のない書き方 | 静的パス、評価 |
| [G05100](#g05100) | 書き方の揺れ | lint |
| [G07047](#g07047) | 処理系による調整 | レイアウト |
| [E05108](#e05108) | 効果のない書き方 | Emet の型の検査 |

`manifest.toml` の `[diagnostics]` の `silence-info` に並べたコードの情報は、`--verbose` を付けても出ず、LSP でも公開しない。
`--verbose` を付けて、ほかの情報は見たいが特定のコードは見たくない、という場合に使う。
すべての情報を止める値はなく、止めるものをコードで書く。
`silence-notices` には情報のコードを、`silence-info` にはお知らせのコードを書けず、どちらも [G03159](#g03159) になる。
`--no-notices` は情報を止めず、`--verbose` と一緒に付けると、お知らせを出さずに情報を出す。

```toml
[diagnostics]
silence-notices = ["G02062"]
silence-info = ["G07047"]
```

## 使っていない番号

次の番号は、ソースで使っていない。

- **廃止**：G02045。[docs/adr/0003](adr/0003-verse-line-breaks.md) と [docs/adr/0005](adr/0005-character-and-paragraph-styles.md) が `@style` の本体の段落でないブロックに定めたが、[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md) で使わなくなった。下に節を置く。
- **廃止**：G02044。[docs/adr/0003](adr/0003-verse-line-breaks.md) が `@verse` の引数の誤りに定めたが、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md) で使わなくなった。下に節を置く。
- **廃止**：G02035。[golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md) が `@table` のコマンドを指す CSV の誤りに定めたが、[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md) で表のファイルの中を指す G02085 に置き換えた。下に節を置く。
- **廃止**：G02048。[docs/adr/0005](adr/0005-character-and-paragraph-styles.md) が廃止した `@verse` に定めたが、[golem-fmt ADR 0002](golem-fmt/adr/0002-remove-verse-migration.md) で使わなくなった。下に節を置く。
- **廃止**：G02004 と G02095。浮動小数点数の値と、倍精度に丸める累乗に定めたが、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md) で式の言語から浮動小数点数をなくし、使わなくなった。下に節を置く。
- **廃止**：G09005。[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md) がプリフライトの読めない図版に定めたが、[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md) で `golem build` の [G08010](#g08010) に置き換えた。下に節を置く。
- **写しの空き**：G01004 から G01009、G01025 から G01028、G06001、G07003 から G07020、G07031、G07036、G07040、G07048、G07049、G08012。各区分の 099 までの、最後に使った番号より後も空いている。000 から 099 は 4 桁のコードの写しに取っておくので、ここに新しいコードを割り当てない。
- **空き**：G03103 から G03107。取り下げた [docs/adr/0149](adr/0149-gmx-requirements-and-driver-handlers.md) の実装が `[functions]` の誤りに使った番号で、[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md) は同じ意味の G03101 と G03102 だけを使い直した。ほかの意味にも使い回さない。
- **空き**：G02109。[docs/adr/0113](adr/0113-closed-range-literal.md) が範囲のコードの番号を詰め直したときに使わなかった番号で、空けておく。
- **新しいコードの番号**：各区分の 100 から 999。
- **使わない区分**：G10。取り下げた [docs/adr/0148](adr/0148-gmx-function-language-core.md) の実装が関数の誤りに使ったが、関数の言語のコードは `E` にしたので（[docs/adr/0160](adr/0160-emet-function-language-core.md)）、G10 の番号はどれも使わず、ほかの意味にも使い回さない。

## E01100

.emet の構文の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

関数のファイル（`.emet`）を文法どおりに読めない。
位置は、読めなくなった字句である。
メッセージには、そこで要る字句を添える。
`.emet` の文法は回復をしないので、一つのファイルに出すのは最初の一つだけである。
文字列と文字のリテラルの `\u{...}` が Unicode のスカラー値でないときは [E01104](#e01104) を、REPL の入力が式一つでないときは [E01105](#e01105) を出し、このコードを出さない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `構文の誤りです。<要る字句> が要ります`
- 段階とモジュール: Emet の構文（golem-emet の `Golem.Emet.Parse`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `;` で区切った。`.emet` は宣言、`where` の束縛、`case` の選択肢を改行で区切り、`;` を持たない。
- 二つの束縛や選択肢を一行に書いた。
- 式を次の行に続けるのに、続きの行であることを字句で示さなかった。行の最後に演算子、`=`、`->`、`::`、`,`、`?`、`:` を置くか、次の行を `|`、`-` を除く二項演算子、`?`、`:`、`where`、`->` で始めるか、括弧で囲む。
- 引き算を次の行の行頭の `-` で続けた。行頭の `-` は新しい項目の始まりである。
- 三項演算子の真の枝に、括弧のない `?` を書いた。
- 知らないエスケープ（`\q` など）を書いた。

### 直し方

メッセージの要る字句を書き足すか、改行の位置を直す。
続きの行にするときは、行の最後に演算子を置くか、括弧で囲む。

## E01101

.emet に閉じていない括弧か引用符があります

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の `{`、`(`、`[`、文字列の `"`、文字の `'` が閉じていない。
`{` はファイルの終わりまで閉じないとき、`(` と `[` は閉じる前に `}` かファイルの終わりが来たとき、文字列と文字は行の終わりかファイルの終わりまで閉じないときに、このコードとする。
位置は、閉じる記号が要るところである。

- メッセージ: `閉じていない { があります。} が要ります`（`(`、`[`、文字列、文字のリテラルも同じ形）
- 段階とモジュール: Emet の構文（golem-emet の `Golem.Emet.Parse`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- `case ... of {` や `where {` の `}` を書き忘れた。
- 文字列の中に改行を入れた。文字列の改行は `\n` と書く。

### 直し方

閉じる記号を書き足す。

## E01102

.emet で使えない予約語です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` が予約しているが使えない語（`if`、`then`、`else`、`for`、`while`、`let`、`in`、`lazy`、`class`、`instance`、`deriving`、`default`）を書いた。
名前の誤りではなく、使えない構文であることを伝えるためのコードである。
位置はその語である。

- メッセージ: `<語> は .emet で使えない予約語です。<代わりの書き方>`
- 段階とモジュール: Emet の構文（golem-emet の `Golem.Emet.Parse`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- ほかの言語の癖で `if` や `for` を書いた。
- `where` の束縛に `lazy` を付けた。`where` の束縛はどれも、使ったときに一度だけ評価する。
- 型クラスの宣言を書いた。v1 は型クラスを持たない。

### 直し方

分岐はガード、`case`、三項演算子で、繰り返しは再帰で、局所の定義は関数の末尾の `where` で書く。

## E01103

関数の末尾にない where です

- 重大度: エラー
- 状態: 使用中

### 意味

`where` を、関数の最後の等式（ガードがあれば最後のガード）の後ろ以外に書いた。
最後でない等式の後ろ、二つめの `where`、`case` の選択肢とガードの後ろ、`where` の中の `where` が当たる。
位置はその `where` である。

- メッセージ: `where は関数の最後の等式（ガードがあれば最後のガード）の後ろに一つだけ書けます: <関数の名前>`、`where の中には where を書けません: <関数の名前>`、`case の選択肢の後ろには where を書けません: <関数の名前>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- Haskell のように、等式ごとに `where` を書いた。

### 直し方

`where` を一つにまとめ、最後の等式の後ろに置く。
入れ子にした局所の定義は、同じ `where` の中に並べる。

## E01104

Unicode のスカラー値でない \u{...} です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の文字列か文字のリテラルの `\u{...}` が、Unicode のスカラー値（サロゲートを除く U+10FFFF まで）でない。
文字列はスカラー値でない文字を持てず、文字を黙って置き換えることもしないので、誤りとする。
位置は、そのエスケープである。
同じファイルの構文の誤りは [E01100](#e01100) である。

- メッセージ: `\u{<16 進数>} は Unicode のスカラー値ではありません`
- 段階とモジュール: Emet の構文（golem-emet の `Golem.Emet.Parse`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- サロゲートの番号（`\u{D800}` から `\u{DFFF}`）を書いた。`\u{...}` には符号位置をそのまま書く。
- 桁を多く書き、U+10FFFF を超えた。

### 直し方

`\u{...}` に、サロゲートでない U+10FFFF までの符号位置を書く（`\u{1F600}` など）。

## E01105

REPL の入力が式一つではありません

- 重大度: エラー
- 状態: 使用中

### 意味

REPL（`golem repl emet`）に入力した行を、Emet の式一つとして読めない。
REPL は入力を `entry = <入力>` の等式として読むので、`where` を付けた入力のように、等式としては読めても式一つでない入力が当たる。
位置は入力の先頭である。
式として読めない入力は [E01100](#e01100) である。

- メッセージ: `REPL には Emet の式を一つ入力してください`
- 段階とモジュール: Emet の構文（golem-emet の `Golem.Emet`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- REPL の入力に `where` を付けた（`x where { x = 2 }`）。

### 直し方

式一つを入力する。
局所の定義が要るときは、関数の宣言として REPL に入力してから、その関数を呼ぶ式を入力する。

## E02100

.emet の未定義の名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` で、定義していない名前、型、型変数、コンストラクタ、組み込みのモジュール、レコードの欄を参照した。
シグネチャだけがあって等式のない関数と束縛は、このコードではなく [E02111](#e02111) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`import` の後に、Golem のライブラリのモジュール（`Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting`）でない名前を書いたときも、このコードとする（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
位置はその名前である。

- メッセージ: `未定義の名前 <名前> です`（型、コンストラクタ、モジュール、欄も同じ形）、`取り込めるモジュール <名前> はありません`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)

### 主な原因

- `where` の中から、等式の引数のパターンの変数を参照した。`where` の中からは見えない。
- 取り込んだファイルがさらに取り込んだ名前を使った。取り込みは推移しない。
- 組み込みのモジュールの関数を、モジュールの名前を付けずに書いた（`length` ではなく `List.length`）。
- `import Golem.Inline` の綴りを誤った（`import Golem.Inlines`）か、言語の核のモジュールを取り込もうとした（`import List`）。言語の核は取り込まずに使う。

### 直し方

名前を定義するか、綴りを直す。
引数の値を使う局所の関数は、その値を引数として受け取る形で書く。

## E02101

.emet の型が合いません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の式の型が、その位置で求める型と合わない。
数は自然数から整数へ、整数から有理数へ暗に広がるが、逆には狭まらない。
比較の演算子は数、`Bool`、`Char`、`String` に、算術の演算子は数に、`++` は `String` と `List` にだけ使える。
型の別名の循環は、このコードではなく [E02116](#e02116) とする。
位置は型の合わない式である。
型とコンストラクタの引数の数の誤りは [E02112](#e02112)、レコードの構文の誤りは [E02113](#e02113)、要求の列の形の誤りは [E02114](#e02114) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `型が合いません: <求める型> を求める位置に <実際の型> があります`、`<演算子> は <使える型> にだけ使えます（<型> があります）`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`、`Golem.Emet.Solve`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `Char` と `String` を比べた（`'a' == "a"`）。
- 利用者のデータ型の値を `==` で比べた。v1 では、データ型の値はパターンマッチで比べる。
- シグネチャの型変数に算術の演算子を使った。

### 直し方

型を揃える。
データ型の値は `case` かパターンで比べる。

## E02102

シグネチャのない最上位の関数です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の最上位の関数に、シグネチャ（`name :: 型`）がない。
位置は最初の等式の名前である。

- メッセージ: `最上位の関数 <名前> にシグネチャがありません`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- シグネチャを書き忘れた。

### 直し方

等式の前にシグネチャを書く。

## E02103

.emet の import が循環しています

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の `import` が、自分自身か、自分を取り込むファイルを取り込んだ。
位置は循環を閉じる `import` のパスである。

- メッセージ: `import が循環しています: <パス> → … → <パス>`
- 段階とモジュール: Emet の読み込み（golem-emet の `Golem.Emet`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- 二つのファイルが互いの関数を使っている。

### 直し方

共通の関数を三つめのファイルに移し、両方からそれを取り込む。

## E02104

.emet で同じ名前を二度定義しています

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の一つのファイルで、型、コンストラクタ、関数のシグネチャ、`where` の束縛のシグネチャ、レコードの欄、一つのパターンの中の変数を二度定義した。
組み込みの型、コンストラクタ、関数、モジュールの名前と重なる定義と、`where` の束縛と同じ名前のパターンの変数も、このコードとする。
Golem のライブラリのモジュールの修飾の語（`Inline`、`Block`、`Layout`、`Pdf`、`File`、`Setting`）も、そのファイルが取り込むかどうかによらず、このコードとする。
位置は二度めの定義である。

- メッセージ: `型 <名前> を二度定義しています`、`型 <名前> は組み込みのモジュールの名前と重なります`、`変数 <名前> を一つのパターンに二度書いています`、`変数 <名前> は where の束縛と同じ名前です` など
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- データ型を `String` や `List` と名付けた。

### 直し方

どちらかの名前を変える。

## E02105

公開されていない名前です

- 重大度: エラー
- 状態: 使用中

### 意味

取り込んだ `.emet` の、`pub` の付いていない名前を参照した。
位置はその名前である。

- メッセージ: `<名前> は公開されていません（取り込んだファイルで pub がありません）`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- 取り込むファイルの関数やデータ型に `pub` を付け忘れた。

### 直し方

取り込まれるファイルの宣言に `pub` を付ける。

## E02106

等式どうしで引数の数が違います

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数か `where` の束縛の等式どうしで、引数の数が違う。
位置は、最初の等式と数の違う等式の名前である。
等式どうしの数が揃っていて、シグネチャの矢印の数より多いときは [E02115](#e02115) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `等式どうしで引数の数が違います: <名前> の最初の等式は <数> 個の引数を取ります`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 一部の等式にだけ引数を足した。

### 直し方

すべての等式の引数の数を揃える。

## E02107

同じ関数の等式が離れています

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の同じ関数（または同じ `where` の束縛）の等式のあいだに、ほかの宣言を挟んだ。
位置は離れた等式の名前である。

- メッセージ: `関数 <名前> の等式が離れています。同じ関数の等式は続けて書きます`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- 等式を足すときに、ほかの関数の後ろに書いた。

### 直し方

同じ関数の等式を続けて並べる。

## E02108

取り込んだ名前が重なります

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の `import` で取り込んだ公開された名前（関数、データ型、コンストラクタ、型の別名）が、ほかの取り込みの名前か、そのファイルで定義した名前と重なる。
取り込みは名前空間を付けないので、どちらを指すかが決まらない。
名前を参照したかどうかによらず、取り込んだ時点で誤りにする。
位置は後の `import` のパスで、メッセージに両方の出どころを書く。

同じ Golem のライブラリのモジュールを一つのファイルで二度取り込んだときも、このコードとする（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
このときは公開された名前ごとにではなく、二度めの `import` の行のモジュールの名前の位置に一つだけ出す。

- メッセージ: `取り込んだ<種類> <名前> が重なります（<パス> と <パス>）`、`取り込んだ<種類> <名前> が、このファイルの定義と重なります（<パス> と <パス>）`、`<モジュール> を二度取り込んでいます`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)

### 主な原因

- 二つのファイルが同じ名前の関数を公開している。
- 取り込んだ関数と同じ名前の関数を、そのファイルで定義した。
- `import Golem.Inline` を二度書いた。

### 直し方

どちらかの名前を変えるか、`pub` を外す。
同じモジュールの二度めの `import` の行は消す。

## E02109

使われていない where の束縛です

- 重大度: お知らせ
- 状態: 使用中

### 意味

`.emet` の `where` の束縛が、どの等式からも、ほかの束縛からも使われていない。
束縛は使ったときにだけ評価するので出力には影響しないが、書き手の思い違いを示すことが多い。
位置は束縛の名前である。

- メッセージ: `使われていない where の束縛です: <名前>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- 書き換えの後に、使わなくなった束縛が残った。
- 束縛を使うつもりの式で、別の名前を書いた。

### 直し方

要らない束縛を消す。
残しておきたいときは、`manifest.toml` の `silence-notices` に `E02109` を書く。

## E02110

Golem のライブラリのモジュールを取り込んでいません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` で、Golem のライブラリのモジュールの修飾名（`Inline.text`、`Block.Paragraph`、`Layout.Drawing`、`File.read`）か型の別名（`Inlines`、`Blocks`）を、そのモジュールを `import` で取り込まずに書いた（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
Golem のライブラリは `Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting` で、取り込んだファイルでだけ見える。
値の位置、型の位置、コンストラクタとパターンの位置のどれでも、書いた箇所ごとに一つ出す。
位置はその修飾名か別名で、パターンや型の適用の引数を含めない。

名前はあるが取り込みが無いことを表すので、どこにも無い名前の E02100 と分ける。
取り込まずに書いた `File.read` は、このコードだけを出し、E05107 と E05101 を出さない。
このコードのあるシグネチャには、種類の検査（E06101 など）を出さない。
REPL（`golem repl emet`）は、Golem のライブラリのモジュールをすべて取り込んだ状態で始めるので、REPL の式と宣言には出ない。

- メッセージ: `Golem.<モジュール> を取り込んでいません（import Golem.<モジュール> を書いてください）`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)

### 主な原因

- Golem のライブラリを使うファイルに、`import Golem.Inline` などの行が無い。取り込みの規則が入る前に書いた `.emet` は、取り込みなしで Golem のライブラリを使えた。
- 取り込んだファイルが `Golem.Inline` を取り込んでいる。取り込みは推移しないので、取り込む側にも行が要る。

### 直し方

メッセージの示す `import Golem.<モジュール>` の行を、そのファイルに足す。

## E02111

シグネチャに等式がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の最上位の関数か `where` の束縛に、シグネチャだけがあり、等式がない。
名前の参照の誤りではなく、定義を書き忘れたことを表すので、未定義の名前の [E02100](#e02100) と分ける。
位置は、シグネチャの名前である。

- メッセージ: `関数 <名前> の等式がありません`、`束縛 <名前> の等式がありません`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- シグネチャを書いた後、等式を書き忘れた。
- 等式の名前の綴りがシグネチャと違う。

### 直し方

シグネチャの後ろに、同じ名前の等式を書く。
使わない関数は、シグネチャも消す。

## E02112

型かコンストラクタに渡した引数の数が違います

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の型の適用か、パターンのコンストラクタに渡した引数の数が、その型かコンストラクタの取る数と違う。
位置は、その型かコンストラクタの名前である。

- メッセージ: `型 <型> の引数の数が合いません（<数> 個を取ります）`、`コンストラクタ <名前> は <数> 個の引数を取ります`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `List` や `Maybe` に要素の型を書き忘れた（`List` ではなく `List Nat`）。
- パターンで、コンストラクタの引数を多く書いたか、書き忘れた。

### 直し方

型とコンストラクタの宣言の引数の数に揃える。

## E02113

レコードの構文の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` で、レコードでないコンストラクタにレコードの構文（`P { x = 1 }`）を使ったか、レコードの構築に欄が欠けている。
式とパターンのどちらのレコードの構文も当たる。
パターンでは欄を省けるので、欄の欠けは構築のときだけである。
位置は、そのコンストラクタである。
コンストラクタに無い欄の名前は [E02100](#e02100) である。

- メッセージ: `コンストラクタ <名前> はレコードではありません`、`欄 <名前> がありません`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 欄の名前のないデータ型（`data P = P Nat`）に、レコードの構文を使った。
- レコードを作るときに、欄の一つを書き忘れた。

### 直し方

レコードでないコンストラクタには、引数を並べて書く（`P 1`）。
レコードを作るときは、すべての欄を書く。

## E02114

要求の列の形の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` のシグネチャ、型の別名、データ型に書いた要求の列（`<file "a.tsv">` など）の形が誤っている（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)）。
次のどれかに当たる。

- `file` に読むファイルのパスが一つでない。
- `setting` に読む設定の名前が一つでない（[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。
- 引数を取らない要求（`command` など）に引数を書いた。
- 一つの変数を、型の変数と要求の変数の両方に使った。
- 型の別名とデータ型に、要求の変数を書いた。

位置は、その要求か変数である。
知らない要求の種類は [E05100](#e05100)、知らない設定の名前は [E05111](#e05111) である。

- メッセージ: `file には読むファイルのパスを一つだけ書きます`、`setting には読む設定の名前を一つだけ書きます`、`<種類> に引数はありません`、`変数 <名前> を型の変数と要求の変数の両方に使っています`、`型の別名とデータ型には要求の変数を書けません`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)、[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `<file>` のように、パスを書き忘れた。
- 関数の引数の型の変数と同じ名前を、要求の変数に使った。

### 直し方

`file` と `setting` には、引数を一つだけ書く。
要求の変数には、型の変数と違う名前を付ける。

## E02115

等式の引数がシグネチャの矢印より多くあります

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数か `where` の束縛の等式の引数が、シグネチャの矢印の数より多い。
少ない場合は、残りの矢印が返す関数の型であり、誤りではない。
位置は、その等式の名前である。
等式どうしで引数の数が違うときは [E02106](#e02106) である。

- メッセージ: `等式の引数がシグネチャの矢印の数より多くあります: <名前> は <数> 個までの引数を取ります`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- シグネチャに引数を足し忘れた。

### 直し方

シグネチャに引数の型を足すか、等式の引数を減らす。

## E02116

.emet の型の別名が循環しています

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の型の別名が、自分自身か、同じファイルのほかの別名を経て自分自身を指す（[root ADR 0627](adr/0627-report-cycles-of-type-aliases-where-they-are-written.md)）。
別名の本体の型（型の引数とキーワード引数の型の中を含む）に、同じファイルの別名の修飾の無い名前が現れることを、別名の参照と呼ぶ。
別名の参照をたどって同じ別名へ戻れる別名を、循環に入る別名とする。
修飾名（`M.Q`）は参照に数えない。
データ型（`data`）は展開しないので、データ型を経た再帰は循環にならない。
二度定義された名前（E02104）の別名は、参照のグラフに入れない。

循環に入る別名の宣言ごとに、このコードを一つ出す。
位置はその別名の宣言である。
メッセージの括弧の中は、その別名から始めて自分に戻る参照の列のうち、同じ別名を二度通らない最短のものである。
最短の列が二つ以上あるときは、参照を本体に現れる順にたどる幅優先で、最初に見つけた列を書く。

循環に入る別名は展開せず、その名前だけの型として検査を続ける。
そのため、循環に入る別名を書いた型は、同じ別名の型とだけ一致し、展開した形の型とは一致しない。
そうした使い方には、このコードに加えて E02101 も出る。
循環の宣言を直せば、両方が消える。

- メッセージ: `型の別名 <名前> が循環しています（<名前> → … → <名前>）`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [root ADR 0627](adr/0627-report-cycles-of-type-aliases-where-they-are-written.md)

### 主な原因

- 別名を自分自身で定義した（`type C = C`）。
- 二つ以上の別名が互いを指している（`type A = List B` と `type B = List A`）。

### 直し方

再帰する型は、別名ではなくデータ型で書く（`data W = W (List W)`）。
再帰の要らない別名は、循環を断つように本体を書き直す。

## E03100

網羅していないパターンマッチです

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数の等式の並びか `case` の選択肢が、すべての値を網羅していない。
メッセージに、どれにも当たらない値の形の例を一つ添える。
`otherwise` で終わるガードの並びを持つ等式は、ガードのない等式として数える。
位置は等式の並びの全体か `case` である。

- メッセージ: `網羅していないパターンマッチです。<値の形> に当たる等式がありません（関数 <名前> の等式）`（`case` では「選択肢」）
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`、`Golem.Emet.Exhaust`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- `Maybe` の `Nothing` や、リストの `[]` の等式を書き忘れた。
- 数や文字列のリテラルだけを並べた。リテラルは、変数か `_` の等式がなければ網羅しない。

### 直し方

メッセージの形の等式か選択肢を足す。

## E03101

選ばれない選択肢です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の等式、`case` の選択肢、ガードが、前のものがすべて覆っているので決して選ばれない。
`otherwise` の後ろのガードも、このコードとする。
位置はその等式、選択肢、ガードである。

- メッセージ: `選ばれない等式です: <名前>`（`case` では「選択肢」）、`otherwise の後ろのガードは選ばれません: <名前>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- `_` の等式を、ほかの等式より前に書いた。

### 直し方

選ばれない等式を消すか、順を直す。

## E03102

ガードの並びの最後が otherwise ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` のガードの並びの最後が `otherwise` でない。
網羅は条件の意味を解析せず構文で検査するので、`True` やつねに真になる式でも `otherwise` と見なさない。
関数の最後の等式（`case` なら最後の選択肢）がガードを持たず、パターンがすべて変数か `_` であれば、このコードにしない。
位置は並びの最後のガード（縦線から右辺の終わりまで）である。

- メッセージ: `ガードの並びの最後が otherwise ではありません: <関数の名前>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)

### 主な原因

- 最後のガードに `n <= 1` のような条件を書いた。

### 直し方

最後のガードを `otherwise` にする。

## E04100

関数の評価の手数が上限を超えました

- 重大度: エラー
- 状態: 使用中

### 意味

`.gm` からの一つの呼び出しが始めた `.emet` の評価が、手数の上限（100,000,000 手）を超えた。
手数は言語の意味で数えるので、止まる位置はマシンによらない。
組み込みの関数と `++` が作る値の長さは、作る前に数える。
値を作る前に上限を超えることがわかれば、その値を作らずに止める（[docs/adr/0223](adr/0223-emet-sizes-before-building-values.md)）。
上限を超えた呼び出しは、出力を何も返さない。
位置は、上限を超えたときのスタックで位置を持つ最も内側の段の式の `.emet` の範囲で、位置を持つ段が無いときは実行中の関数の宣言の `.emet` の範囲である。
副の位置には呼び出しの元を一つ置き、文言を「呼び出しの元」とする。
原稿の中の呼び出しではその呼び出しの原稿の位置、フィルタではそのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置、本のフィルタでは `[[book-filters]]` の項目の `filter` の値の位置である（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。

- メッセージ: `関数の評価の手数が上限（<上限> 手）を超えました: <関数の名前>（<.emet のパス>:<行>）`
- 段階とモジュール: Emet の評価（golem-emet の `Golem.Emet.Eval`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[docs/adr/0223](adr/0223-emet-sizes-before-building-values.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- 再帰が止まらない。
- 仕事の量が多すぎる。

### 直し方

再帰が止まることを確かめる。
重い仕事はプラグインで書く。

## E04101

末尾でない呼び出しの深さが上限を超えました

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の末尾でない呼び出しの深さが、上限（10000）を超えた。
末尾呼び出しは深さを増やさない。
位置は、上限を超えたときのスタックで位置を持つ最も内側の段の式の `.emet` の範囲で、位置を持つ段が無いときは実行中の関数の宣言の `.emet` の範囲である。
副の位置には呼び出しの元を一つ置き、文言を「呼び出しの元」とする。
原稿の中の呼び出しではその呼び出しの原稿の位置、フィルタではそのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置、本のフィルタでは `[[book-filters]]` の項目の `filter` の値の位置である（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。

- メッセージ: `末尾でない呼び出しの深さが上限（10000）を超えました: <関数の名前>（<.emet のパス>:<行>）`
- 段階とモジュール: Emet の評価（golem-emet の `Golem.Emet.Eval`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- `n + sum (n - 1)` のように、再帰の結果に演算をする形で書いた。

### 直し方

結果を引数で持ち回る形にして、末尾再帰に書き直す。

## E04102

where の束縛が自分自身の値を求めました

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の `where` の束縛を評価している途中で、同じ束縛の値を求めた。
決して終わらないので、手数の上限を待たずに止める。
メッセージに、値を求めた束縛の並びと、束縛を持つ関数を書く。
位置は、循環を見つけたときのスタックで位置を持つ最も内側の段の式の `.emet` の範囲で、位置を持つ段が無いときは実行中の関数の宣言の `.emet` の範囲である。
副の位置には呼び出しの元を一つ置き、文言を「呼び出しの元」とする。
原稿の中の呼び出しではその呼び出しの原稿の位置、フィルタではそのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置、本のフィルタでは `[[book-filters]]` の項目の `filter` の値の位置である（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。

- メッセージ: `where の束縛が評価の途中で自分自身の値を求めました: <束縛> → … → <束縛>（<関数の名前>、<.emet のパス>:<行>）`
- 段階とモジュール: Emet の評価（golem-emet の `Golem.Emet.Eval`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- `a = a + 1` のように、束縛が自分を使った。
- 二つの束縛が互いを使った。

### 直し方

束縛の定義から循環を取り除く。

## E04103

関数が返した値の延べの大きさが上限を超えました

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数が `.gm` に返した値の延べの大きさが、その呼び出しの上限を超えた。
延べの大きさは、値の共有をほどいた木として数えた大きさで、文字列は 1 + 字数、ほかの原子の値と文字は 1、リスト、組、構成子の値は 1 + 中身の延べの大きさの和である。
上限は、その呼び出しの手数の上限で、コマンド、式の関数、区切りの定義では 100,000,000、フィルタでは `1 億 + 10000 × .gm のバイト数` である。
Golem に同梱した組み込み命令の中から呼んだコマンドと、フィルタが `Inline.call` で呼んだコマンドでは、呼ぶ時点の呼び出し元の残りの手数が上限になる。
評価を終えた後、値を読み戻す前に延べの大きさを上限と比べ、超えたらその呼び出しは何も出力しない。
ほかの呼び出しとほかのファイルの評価は続ける。
位置は、値を返した関数の宣言の `.emet` の範囲である。
副の位置には呼び出しの元を一つ置き、文言を「呼び出しの元」とする。
原稿の中の呼び出しではその呼び出しの原稿の位置、フィルタではそのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置、区切りの定義では `style.toml` の区切りスタイルの `command` の値の位置、本のフィルタでは `[[book-filters]]` の項目の `filter` の値の位置である（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。
宣言の位置が引けないときは、位置も呼び出しの元とする。
評価の手数の上限を超えた E04100 とは原因が違い、E04103 では評価そのものは上限の中で終わっている。

- メッセージ: `関数が返した値の延べの大きさが上限（<上限>）を超えました: <関数の名前>（<.emet のパス>:<行>）`
- 段階とモジュール: Emet の評価（golem-emet の `Golem.Emet.Gm`）
- ADR: [root ADR 0612](adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)

### 主な原因

- 同じ値を指す要素をリストに並べ、手数の上限の手前で、共有をほどけば上限より大きな値を返した。
- 同じ部分木を二つ持つノードを k 段入れ子にし、k に比例する手数で、2^k に比例する大きさの値を返した。

### 直し方

同じ値を並べる代わりに、`.gm` の側で呼び出しを繰り返すか、値の作り方を変えて、返す値を小さくする。

## E05100

知らない要求の種類です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` のシグネチャの要求の列に、要求の一覧にない種類を書いた。
利用者の要求の種類は `file`、`command`、`setting` の三つである（`command` は [root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)、`setting` は [root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。
同梱の命令のエフェクト `bindings` と `context` も、利用者の `.emet` ではこのコードになる。
`setting` の名前の誤りは [E05111](#e05111) である。
一つのシグネチャの知らない種類は、すべて一つの diagnostic に並べ、使える種類の一覧を添える。
位置は、知らない種類の最初の要求である。
`manifest.toml` の `[functions.requires]` に知らない種類のキーを書いたときは [G03101](#g03101) である。

- メッセージ: `知らない要求の種類です: <種類>、…（使える種類: file、command、setting）`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- `<net>` のように、一覧にない要求を書いた。
- `file` の綴りを誤った。

### 直し方

要求を一覧にある種類で書く。
ファイルを読むときは `file "data/words.tsv"` のように、`file` とファイルのパスを書く。

## E05101

シグネチャにない要求を使っています

- 重大度: エラー
- 状態: 使用中

### 意味

関数の本体の呼び出しが、シグネチャの本体の列にない要求を持つ。
`File.read`、要求を持つ関数の呼び出し、要求を持つ引数のない関数の参照、要求を持つ関数を渡した高階の関数の呼び出しが、要求を持つ。
本体の列は、等式の引数の数を n として、n 個目の矢印の列（引数がなければ `::` の直後の列）である。
開いた列なら、変数が残りの要求を受け取るので、この誤りにならない。
位置はその呼び出しで、メッセージには足りない要求を書く。
`where` の中のシグネチャのない関数の要求は推論し、それを呼んだ位置で外の関数のシグネチャと突き合わせる。

- メッセージ: `シグネチャにない要求を使っています: <要求>、…`（例: `シグネチャにない要求を使っています: file "a.tsv"`）
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`、`Golem.Emet.Solve`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 列のない関数の中で `File.read` を呼んだ。
- 要求を持つ関数を、その要求を書いていない関数から呼んだ。

### 直し方

関数のシグネチャの本体の矢印に、足りない要求を書く（`String -> <file "a.tsv"> String`）。
高階の関数なら、開いた列（`<file "a.tsv"|e>`）や変数だけの列（`e String`）で、渡された関数の要求を受け取る。

## E05102

同じ要求を二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

一つの要求の列に、同じ要求を二度書いた。
要求の列は集合であり、二つの要求は種類と引数（`file` のパス、`setting` の名前）がどちらも等しいときに同じである。
パスは正規化してから比べるので、`data/./a.tsv` と `data/a.tsv` は同じ要求である。
位置は後の要求である。

- メッセージ: `同じ要求を二度書いています: <要求>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 列を書き足したときに、同じファイルを重ねた。

### 直し方

後の要求を消す。

## E05103

要求したファイルが UTF-8 として読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[functions.requires]` の `file` に書いたファイルに、UTF-8 として読めないバイト列がある。
ファイルは、関数を呼ぶかどうかによらず、プロジェクトを読み込む時点で読む。
先頭の BOM は読み飛ばし、CRLF は LF として読む。
位置は `manifest.toml` の先頭である。

- メッセージ: `要求したファイルが UTF-8 として読めません: <パス>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.Functions`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- Shift_JIS など、UTF-8 でない符号化で保存した。

### 直し方

ファイルを UTF-8 で保存し直す。

## E05104

要求が manifest.toml の [functions.requires] にありません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` のシグネチャに書いた要求が、`manifest.toml` の `[functions.requires]` にない。
`import` でたどれるすべての `.emet` の、最上位と `where` のすべてのシグネチャを検査する。
位置はその要求で、メッセージには `manifest.toml` に足す行を書く。
評価の途中で、driver が読んでいないファイルを `File.read` が求めたときも、このコードとし、位置は `.gm` の呼び出しである。

- メッセージ: `<要求> が manifest.toml の [functions.requires] にありません。[functions.requires] に file = ["<パス>"] と書きます`、`<要求> が manifest.toml の [functions.requires] にありません。[functions.requires] の file に "<パス>" を足します`、`manifest.toml の [functions.requires] の file にないファイルです: <パス>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.Functions`）、Emet の評価（golem-emet の `Golem.Emet.Eval`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 関数が新しいファイルを読むようにしたが、`manifest.toml` に足していない。

### 直し方

メッセージの行を `manifest.toml` に足す。

```toml
[functions.requires]
file = ["data/words.tsv"]
```

## E05105

要求したファイルが大きすぎます

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[functions.requires]` の `file` に書いたファイルが、64 MiB（67,108,864 バイト）を超える。
上限はプラグインのデータと同じである。
位置は `manifest.toml` の先頭である。

- メッセージ: `要求したファイルが上限（67108864 バイト）を超えています: <パス>（<大きさ> バイト）`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.Functions`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 関数が使わない部分を含む大きなファイルを指した。

### 直し方

ファイルを分け、関数が使う部分だけを読ませる。

## E05106

本体を評価する前の矢印に要求の列があります

- 重大度: エラー
- 状態: 使用中

### 意味

関数のシグネチャで、本体を評価する矢印より前に要求の列を書いた。
等式の引数の数を n とすると、本体を評価するのは n 個目の矢印である。
それより前の矢印と、n が 1 以上のときの `::` の直後では何も評価しないので、列を書けない。
n 個目より後ろの矢印の列は、関数が返す関数の要求であり、誤りではない。
型の別名から来た列も同じに扱い、そのときの位置はシグネチャの型である。

- メッセージ: `本体を評価する前の矢印に要求の列があります: <関数の名前> の本体は <n> 個目の矢印で評価します`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 引数が二つの関数に、`String -> <file "a.tsv"> String -> String` のように一つ目の矢印の列を書いた。

### 直し方

列を n 個目の矢印に移す（`String -> String -> <file "a.tsv"> String`）。

## E05107

File.read の引数が文字列のリテラルではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`File.read` に、文字列のリテラルでない引数を渡した。
要求にファイルの名前を含めるので、読むファイルは型の検査の時点で決まっていなければならない。
`File.read` を値として関数に渡したときも、このコードとする。

- メッセージ: `File.read の引数は文字列のリテラルに限ります。読むファイルは型の検査の時点で決まっていなければなりません`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 変数や式で組み立てたパスを渡した。
- `List.map File.read paths` のように、`File.read` を渡した。

### 直し方

読むファイルごとに `File.read "data/words.tsv"` と書き、シグネチャと `manifest.toml` にそのファイルを並べる。

## E05108

本体が使わない要求です

- 重大度: 情報
- 状態: 使用中

### 意味

最上位の関数のシグネチャの本体の列が閉じていて、本体のどの呼び出しも使わない要求を持つ。
将来使う予定の要求を先に書くことを妨げないので、誤りにしない。
開いた列の変数は、使わなくても知らせない。
位置はその要求である。
情報なので、コマンドに `--verbose`（`-v`）を付けたときと LSP にだけ出る（[docs/adr/0104](adr/0104-info-severity.md)）。

- メッセージ: `関数 <関数の名前> の本体が使わない要求です: <要求>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- 本体から `File.read` を消したが、シグネチャの要求を残した。

### 直し方

使わない要求をシグネチャから消す。
先に書いておく要求なら、そのままでよい。
`silence-info` に `"E05108"` を加えると、この情報を出さなくなる。


## E05109

その段階で組み込み命令が使えない要求です

- 重大度: エラー
- 状態: 使用中

### 意味

組み込み命令が宣言した要求の中に、その命令を呼ぶ段階で処理できないものがある。
位置は原稿に書いた命令である。
処理できない要求を一つの diagnostic に並べ、命令の評価を始める前に止める。

Emet の組み込み `Inline.call` を、フィルタを当てるとき以外の文脈（要求 `command` のハンドラが無い文脈）で評価したときも、このコードとし、評価を止める。
位置は `Inline.call` を呼んだ式の `.emet` の範囲である。
`command` を持つ `pub inline`、`pub block`、`pub fn` の関数は型の検査で E05110 になるので、ふつうはここに至らない。

- メッセージ: `この段階では使えない組み込み命令の要求です: <要求>`（`Inline.call` では `この段階では使えない組み込みの要求です: command`）
- 段階とモジュール: Emet の組み込み命令の呼び出し前の検査、Emet の評価（`Inline.call`）
- ADR: [root ADR 0570](adr/0570-use-typed-driver-effects-for-emet-commands.md)、[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

Golem が同梱する組み込み命令の要求を、登録先の処理段階のハンドラが満たしていない。

### 直し方

原稿の命令の位置と、メッセージに並ぶ要求を Golem のメンテナーに伝える。
メンテナーは命令のシグネチャを、その命令を登録した入口のハンドラと照合する。

## E05110

この種類の関数には要求 command を書けません

- 重大度: エラー
- 状態: 使用中

### 意味

`pub inline`、`pub block`、`pub fn`、`pub book` の関数の型が、要求 `command` を持つ（`pub book` は [root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。
`command` は、フィルタからインラインのコマンドを呼ぶ組み込み `Inline.call` の要求で、そのハンドラはフィルタを当てるときにだけ golem-driver が渡す。
これらの関数は `.gm` から呼ばれるか、本のフィルタとして S0 の後に呼ばれ、そこには `command` のハンドラが無い。
位置はシグネチャのその要求である。
`pub filter` の関数と、種類の語の無い関数には出さない。

- メッセージ: `要求 command は pub filter の関数と種類の語の無い関数にだけ書けます: <種類の語> <関数の名前>`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

- `.gm` から呼ぶ関数で `Inline.call` を使った。
- `Inline.call` を使う関数を `.gm` から呼ぶ関数から呼び、E05101 を消すために、そのシグネチャに `command` を足した。

### 直し方

`Inline.call` は `pub filter` の関数か、そこから呼ぶ関数でだけ使う。
`.gm` から呼ぶ関数でほかのコマンドの結果が要るときは、原稿にそのコマンドを書く。

## E05111

知らない設定の名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` のシグネチャの要求 `setting` に、読める設定の名前でないものを書いた。
読める設定は、プラグインに渡す本の文脈と同じ `writing-mode` と `vertical-numbers` の二つである。
位置はシグネチャのその要求で、知らない名前が二つあれば、要求ごとに一つずつ出す。
種類 `setting` は分かっているので、[E05100](#e05100) は出さない。
名前が一つでない `<setting>` と `<setting "a" "b">` は [E02114](#e02114) である。

- メッセージ: `知らない設定の名前です: <名前>（読める設定: vertical-numbers、writing-mode）`
- 段階とモジュール: Emet の型の検査（golem-emet の `Golem.Emet.Check`）
- ADR: [root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)

### 主な原因

- `setting "writing_mode"` のように、名前の綴りを誤った。
- `setting "language"` のように、`setting` で読めない設定を読もうとした。

### 直し方

名前を `writing-mode` か `vertical-numbers` に直す。
ほかの設定に依る値は、関数の引数で渡す。

## E06100

.gm の名前の規則に従わない名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`.gm` に出すコマンド、フィルタ、キーワード引数の名前が、`.gm` のコマンドの名前の規則（英小文字で始まり、英小文字、数字、`-` だけ）に従わない。
宣言に文字列の名前を書かず、関数の名前（`taxIncluded` のように英大文字や `_` を含むもの）をそのまま使うときも、このコードとし、メッセージに文字列で書く形を添える。
`pub fn` のキーワード引数の名前は、式文脈から `.emet` の名前のまま呼ぶので `[a-z][a-z0-9]*` の識別子に限り、この規則に合わない名前もこのコードとする（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
`pub fn` の関数とキーワード引数の名前を文字列で書いたときは、規則に合う文字列でも [E06107](#e06107) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は、その名前である。

- メッセージ: `コマンドとフィルタの名前は、英小文字で始まり、英小文字、数字、- だけで書きます: "<名前>"`、`関数の名前 <名前> は .gm のコマンドの名前になりません。pub <種類> "<候補>" <名前> のように、名前を文字列で書きます`、`キーワード引数の名前は、英小文字で始まり、英小文字、数字、- だけで書きます: <名前>`、`pub fn のキーワード引数の名前は、英小文字で始まり、英小文字と数字だけで書きます: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `pub inline taxIncluded` のように、`-` を使えない `.emet` の名前をそのままコマンドにした。
- 文字列の名前に英大文字か `_` を書いた。

### 直し方

`.gm` に出す名前を、種類の語の後ろに文字列で書く。

```haskell
pub inline "tax-included" taxIncluded :: Nat -> Inlines
```

## E06101

種類に合わない戻り値の型です

- 重大度: エラー
- 状態: 使用中

### 意味

`pub inline` の戻り値が `Inlines` でない、`pub block` の戻り値が `Blocks`、`Layout.Drawing`、`Pdf.Program` のどれでもない、`pub filter` の型が `Blocks -> Blocks`（要求の列を付けたものを含む）でない、`pub book` の型が `List Blocks -> List Blocks`（要求の列を付けたものを含む）でない（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）、`pub fn` の戻り値が `.gm` の値に写せない（`Nat`、`Int`、`Rat`、`String`、`Bool`、それらの `List` でない）。
位置は戻り値の型か、フィルタと本のフィルタではシグネチャの型である。
呼び出しのときに出るものは、呼び出しの位置に出し、副の位置に `pub fn` の宣言の `.emet` の範囲を一つ置き、文言を「pub fn の宣言」とする（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `pub <種類> の戻り値は <型> です: <名前> :: <書いた型>`、`pub block の戻り値は Blocks、Layout.Drawing または Pdf.Program です: <名前> :: <書いた型>`、`pub filter の型は Blocks -> Blocks か、要求の列を付けた Blocks -> <...> Blocks です: <名前>`、`pub book の型は List Blocks -> List Blocks か、要求の列を付けた List Blocks -> <...> List Blocks です: <名前>`、`pub fn の戻り値は Nat、Int、Rat、String、Symbol、Bool か、それらの List です: <名前> :: <書いた型>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)

### 主な原因

- インラインのコマンドが文字列を返した。`Inline.text` で包む。
- 式文脈から呼ぶ関数を `pub inline` で宣言した。

### 直し方

戻り値の型を種類に合わせるか、種類の語を変える。

## E06102

.gm から渡せない引数の型です

- 重大度: エラー
- 状態: 使用中

### 意味

`pub inline`、`pub block`、`pub fn` の引数かキーワード引数の型が、`.gm` から渡せない（関数の型、すべての欄を渡せる公開データ型でない利用者のデータ型、`Maybe a`、`Char`、組、`Inline`、`Block`）。
位置は、その引数の型である。
引数の並びの誤りは [E06108](#e06108)、種類に合わない `Inlines` と `Blocks` は [E06109](#e06109) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `.gm から渡せない型の引数です（渡せるのは Nat、Int、Rat、String、Symbol、Bool とそれらの List）: <名前> の <型>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `Maybe` の引数で、省ける引数を表そうとした。省ける引数はキーワード引数で書く。

### 直し方

引数を `.gm` から渡せる型にする。

## E06103

キーワード引数を持てない宣言です

- 重大度: エラー
- 状態: 使用中

### 意味

キーワード引数（シグネチャの `(名前 :: 型 = 既定の値)`）を、持てない宣言に書いた。
持てないのは、`.gm` から呼ぶコマンドと `pub fn` でない関数（`pub filter`、`pub book`、種類の語のない関数、`where` の束縛）、データ型の欄、型の別名である。
位置は、そのキーワード引数である。
既定の値の欠けと誤りは [E06110](#e06110)、キーワード引数の位置の誤りは [E06108](#e06108) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `キーワード引数は、.gm から呼ぶインラインのコマンド、ブロックコマンド、pub fn の関数の引数にだけ書けます`（種類の語のない関数では、後ろに `: <名前>` を付ける）、`フィルタはキーワード引数を持てません: <名前>`、`本のフィルタはキーワード引数を持てません: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)（本のフィルタ）、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- フィルタに、`.gm` から値を渡すつもりでキーワード引数を書いた。フィルタは引数を受け取らない。
- `.emet` の中だけで使う関数に、キーワード引数を書いた。

### 直し方

キーワード引数を消し、位置引数にする。
`.gm` から値を受け取るときは、`pub inline`、`pub block`、`pub fn` で宣言する。

## E06104

関数の出力が意味論 IR の規則に反しています

- 重大度: エラー
- 状態: 使用中

### 意味

`.gm` から呼んだ関数かフィルタが返した値が、意味論 IR の不変条件（`Golem.Doc.Validate`）に反する。
ルビの中のルビ、整数の欄の範囲の外の値（int64）、レイアウト IR の図版の寸法や描画項目の誤り、`Pdf.Program` の寸法、オペランド、パスの誤りと見えないスウォッチやグラデーションの名前（[root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)）、ブロックコマンドが返した見出し、一覧の出力、改ページ、改ページの制御、行アキ、フィルタが作った図版などである。
ブロックコマンドが作った図版のうち、出力の最上位にあり、`web` を持たず、`source` が `data:image/svg+xml,` で始まるものは、SVG の図版として受け付ける（[root ADR 0439](adr/0439-benchmark-path-drawing.md)）。
それ以外の図版（プロジェクトのファイルを指すもの、PNG や JPEG の `data:` のもの、`web` を持つもの、箇条書きと定義リストの中のもの、区切りの定義が返すもの）は、このエラーになる。
ブロックコマンドの出力は、プラグインのブロックコマンドと同じく、文書の最上位でないブロックとして検査する。
関数の出力は使わない。
Golem が同梱の `.emet` で実装した組み込みのコマンドの出力の誤りは、このコードではなく [E06132](#e06132) になり、同梱の命令からはこのコードは出ない（[root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)）。
位置は、コマンドと式では呼び出しである。
フィルタでは、誤りのノードごとに一つ、そのノードの位置に出す。
フィルタが作ったノードの位置は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
本のフィルタ（`pub book`）の出力は、要素ごとにその章のファイルの文書として同じ検査を受け、入力に無かった図版、パスの宣言、そのファイルの形の表に無いパスの番号、同じ番号の二つめのパスもこのエラーにする（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。

- メッセージ: `関数の出力が意味論 IR の規則に反しています（<.emet のパス> の <関数>）: <理由>`
- 段階とモジュール: 評価（golem-emet の `Golem.Emet.Gm`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)

### 主な原因

- `Inline.ruby` が返したルビを、別のルビの親文字に入れた。
- ブロックコマンドから `Block.Heading` を返した。見出しは原稿に書く。
- ブロックコマンドから、`source` が `images/a.svg` の図版を返した。プロジェクトのファイルの図版は、原稿の `@figure` で書く。

### 直し方

メッセージの理由に従って、関数が返す値を直す。

## E06105

可変長引数を書けない位置です

- 重大度: エラー
- 状態: 使用中

### 意味

`Varargs` を、書けない位置（`pub inline`、`pub block`、`pub fn` でない関数のシグネチャ、戻り値、ほかの型の中、データ型の欄、型の別名）に書いた。
`Varargs a` は `List a` と同じ型であり、`.gm` から呼ぶときにだけ意味を持つので、ほかの位置には書かせない。
位置は、その `Varargs` である。
一つの関数の二つめの `Varargs` は [E06111](#e06111)、位置引数の最後にない `Varargs` は [E06108](#e06108) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `Varargs は引数の型にだけ書けます: <名前>`、`Varargs は、pub inline、pub block、pub fn の引数にだけ書けます`、`フィルタは可変長引数を持てません: <名前>`、`本のフィルタは可変長引数を持てません: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)（本のフィルタ）、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `.emet` の中だけで使う関数に `Varargs` を書いた。`List a` と書く。

### 直し方

`Varargs` を、`.gm` から呼ぶ関数の位置引数の最後に一つだけ書く。

## E06106

同じ名前を二度出しています

- 重大度: エラー
- 状態: 使用中

### 意味

一つの `.emet` の中で、二つの関数が同じ名前のインラインのコマンド、ブロックコマンド、フィルタ、本のフィルタを出す。
インラインのコマンド、ブロックコマンド、フィルタ、本のフィルタ（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）は別の名前の空間にあるので、`pub inline` と `pub block` が同じ名前を出しても誤りではない。
位置は、後の関数の名前である。

- メッセージ: `同じ名前の<種類>を二度出しています: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)

### 主な原因

- 関数をコピーして、文字列の名前を変え忘れた。

### 直し方

どちらかの名前を変える。

## E06107

pub fn の名前を文字列で書いています

- 重大度: エラー
- 状態: 使用中

### 意味

`pub fn` の関数か、そのキーワード引数の名前を、文字列で書いた。
`pub fn` は式文脈から `.emet` の名前のまま呼ぶので、`.gm` の名前を文字列で付けられない（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
文字列が `.gm` の名前の規則に合っていても、このコードとする。
位置は、その文字列である。
規則に合わない名前は [E06100](#e06100) である。

- メッセージ: `pub fn は .emet の名前のまま式から呼ぶので、名前の文字列を書けません: <名前>`、`pub fn のキーワード引数の名前は、文字列で書けません: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `pub inline` を `pub fn` に書き換えたとき、名前の文字列を残した。

### 直し方

文字列を消し、`.emet` の名前だけを書く。

```haskell
pub fn taxed :: Nat -> (rate :: Nat = 10) -> Nat
```

## E06108

引数の並びの誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`.gm` から呼ぶ関数の引数が、「位置引数、可変長引数、キーワード引数、散文スロットか本体」の順に並んでいない。
次のどれかに当たる。

- 位置引数を、可変長引数、キーワード引数、散文スロットか本体の後ろに置いた。
- 可変長引数を、キーワード引数か散文スロットか本体の後ろに置いた。
- キーワード引数を、散文スロットか本体の後ろに置いた。
- ブロックコマンドの本体の `Blocks` を、最後の引数に置かなかった。

並べ替えるという一つの直し方で直るので、一つのコードとする。
位置は、順を外れた引数である。

- メッセージ: `可変長引数の後ろに位置引数は置けません: <名前>`、`キーワード引数は位置引数と可変長引数の後ろに置きます: <名前>`、`Inlines と Blocks の引数は、ほかの型の引数の後ろに置きます: <名前>`、`可変長引数は位置引数の最後に置きます: <名前>`、`キーワード引数は散文スロットと本体の前に置きます: <名前>`、`本体の Blocks はブロックコマンドの最後の引数に置きます: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 散文スロットの `Inlines` を、数の引数の前に書いた。
- キーワード引数を、位置引数の前に書いた。

### 直し方

引数を「位置引数、可変長引数、キーワード引数、散文スロットか本体」の順に並べる。

## E06109

種類に合わない Inlines か Blocks の引数です

- 重大度: エラー
- 状態: 使用中

### 意味

`Inlines` の引数を `pub inline` でない関数に、`Blocks` の引数を `pub block` でない関数に書いた。
`Inlines` の引数はインラインのコマンドの散文スロットであり、`Blocks` の引数はブロックコマンドの本体であるから、ほかの種類では受け取れない。
`pub fn` の `Inlines` と `Blocks` の引数も当たる。
位置は、その引数の型である。

- メッセージ: `Inlines を受け取れるのはインラインのコマンドの散文スロットだけです: <名前>`、`Blocks を受け取れるのはブロックコマンドの本体だけです: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- ブロックコマンドの本体を `Inlines` と書いた。
- インラインのコマンドを `pub block` で宣言した。

### 直し方

種類の語を引数に合わせるか、引数の型を種類に合わせる。

## E06110

キーワード引数の既定の値がないか、その型のリテラルでありません

- 重大度: エラー
- 状態: 使用中

### 意味

キーワード引数（シグネチャの `(名前 :: 型 = 既定の値)`）に既定の値がないか、既定の値がその型のリテラルでない。
どちらも既定の値を正しいリテラルにすれば直るので、一つのコードとする。
位置は、既定の値がないときはそのキーワード引数、あるときは既定の値である。

- メッセージ: `キーワード引数には既定の値を書きます: <名前>`、`キーワード引数の既定の値は <型> のリテラルに限ります: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 既定の値を書き忘れた。
- 既定の値に式（`1 + 1`）か、別の型のリテラル（`Bool` に `1`）を書いた。

### 直し方

```haskell
pub inline price :: Nat -> (tax :: Bool = True) -> Inlines
```

## E06111

可変長引数が二つあります

- 重大度: エラー
- 状態: 使用中

### 意味

一つの関数のシグネチャに、`Varargs` の引数が二つ以上ある。
`.gm` の位置引数をどこで分けるかが決まらないので、可変長引数は一つの関数に一つだけである。
位置は、二つめの `Varargs` である。

- メッセージ: `可変長引数は一つの関数に一つだけです: <名前>`
- 段階とモジュール: `.gm` から使う関数の宣言（golem-emet の `Golem.Emet.Check`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 二種類の値を、それぞれ可変長で受け取ろうとした。

### 直し方

一つを `List` のキーワード引数か位置引数にする。

## E06120

本のフィルタが返した一覧の要素の数が、章のファイルの数と違います

- 重大度: エラー
- 状態: 使用中

### 意味

本のフィルタ（`pub book`）が返した一覧の要素の数が、受け取った章の並びのファイルの数と違う。
本のフィルタは、出力の `k` 番めの要素を `k` 番めのファイルの文書とするので、要素の数を変えられない。
このときは、その後の本のフィルタを当てず、前の本のフィルタの出力も捨てて、S0 の結果の章の並びで S1 を続ける。
位置は `manifest.toml` の `[[book-filters]]` の項目の `filter` の値の始まりで、副の位置に `pub book` の宣言の `.emet` の範囲を一つ置き、文言を「pub book の宣言」とする。

- メッセージ: `本のフィルタが返した一覧の要素の数（<返した数>）が、章のファイルの数（<章のファイルの数>）と違います: <フィルタの名前>`
- 段階とモジュール: 本のフィルタ（golem-emet の `Golem.Emet.Gm`、golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)

### 主な原因

- 章を足すつもりで、一覧に要素を足した。
- `[List.concat chapters]` のように、すべての章を一つの要素にまとめた一覧を返した。

### 直し方

受け取った一覧と同じ数の要素を返す。
ブロックをほかの章へ移すときは、元の章の要素を空のブロックの並び `[]` にして、要素の数を保つ。

## E06130

同梱の .emet が検査を通りません

- 重大度: エラー
- 状態: 使用中

### 意味

Golem が組み込みのコマンドの一部を実装する同梱の `.emet` が、構文の検査か型の検査を通らない。
同梱の `.emet` は Golem の一つのビルドで一つに決まり、プロジェクトのファイルでは取り替えられないので、原稿では起こせない。
Golem のテストは、同梱の `.emet` が検査を通ることを確かめるので、テストを通った Golem では出ない。
位置は、原稿に書いた命令である。

- メッセージ: `同梱の .emet が検査を通りません（<入口>）: <理由>。Golem の誤りです。この入力を添えて報告してください`。`<入口>` は、呼ぼうとした同梱の関数の名前である
- 段階とモジュール: 評価（golem-emet の `Golem.Emet`）
- ADR: [root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)

### 主な原因

- Golem の誤り。同梱の `.emet` を、検査を通らない形に書き換えた。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## E06131

同梱の .emet に入口がありません

- 重大度: エラー
- 状態: 使用中

### 意味

組み込みのコマンドが呼ぶ同梱の関数（入口）が、同梱の `.emet` に無い。
原稿では起こせず、テストを通った Golem では出ない。
位置は、原稿に書いた命令である。

- メッセージ: `同梱の .emet に入口がありません（<入口>）。Golem の誤りです。この入力を添えて報告してください`
- 段階とモジュール: 評価（golem-emet の `Golem.Emet`）
- ADR: [root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)

### 主な原因

- Golem の誤り。同梱の `.emet` から入口の関数を消したか、名前を変えた。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## E06132

同梱の命令の出力が意味論 IR の規則に反しています

- 重大度: エラー
- 状態: 使用中

### 意味

同梱の `.emet` で実装した組み込みのコマンドが返した値が、意味論 IR の不変条件（`Golem.Doc.Validate`）か、そのコマンドのシグネチャで許されるブロックの種類に反する。
同梱の命令の出力は書き手が変えられないので、Golem の誤りである。
利用者の `.emet` の関数とフィルタの出力の誤りは、このコードではなく [E06104](#e06104) になる。
命令の出力は使わない。
位置は、原稿に書いた命令である。

- メッセージ: `同梱の命令の出力が意味論 IR の規則に反しています（<入口>）: <理由>。Golem の誤りです。この入力を添えて報告してください`
- 段階とモジュール: 評価（golem-emet の `Golem.Emet`）
- ADR: [root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)

### 主な原因

- Golem の誤り。同梱の命令か、その命令に値を渡す driver の処理が、意味論 IR の規則に反する値を作った。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## E06133

同梱の命令のハンドラが負の評価の手数を返しました

- 重大度: エラー
- 状態: 使用中

### 意味

同梱の命令が driver に求めた操作のハンドラが、使った評価の手数として負の数を返した。
手数は減らせないので、その命令の評価を止める。
原稿では起こせない。
位置は、原稿に書いた命令である。

- メッセージ: `同梱の命令のハンドラが負の評価の手数を返しました（<入口> の <操作>）。Golem の誤りです。この入力を添えて報告してください`。`<操作>` は、同梱の命令が driver に求めた操作の名前（`Host.bindVariable` など）である。入口を持たない評価器の側の検査で見つけたときは、`（<操作>）` の形になる
- 段階とモジュール: 評価（golem-emet の `Golem.Emet` と `Golem.Emet.Eval`）
- ADR: [root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)

### 主な原因

- Golem の誤り。driver のハンドラが手数を数え誤った。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## E06134

同梱の入口を違う種類の命令として呼びました

- 重大度: エラー
- 状態: 使用中

### 意味

インラインを返す同梱の入口をブロックの命令として呼んだか、ブロックを返す入口をインラインの命令として呼んだ。
入口は同梱の `.emet` にあるが、評価がそれを違う種類の命令の経路で呼んでいる。
原稿では起こせず、テストを通った Golem では出ない。
位置は、原稿に書いた命令である。

- メッセージ: `同梱の入口を違う種類の命令として呼びました（<入口>）: <種類>の命令として呼びました。Golem の誤りです。この入力を添えて報告してください`
- 段階とモジュール: 評価（golem-emet の `Golem.Emet`）
- ADR: [root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)

### 主な原因

- Golem の誤り。評価の呼び分けが、入口の種類と合っていない。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## E07100

使われていない、pub のない最上位の宣言です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の `pub` のない最上位の関数、データ型、型の別名を、同じファイルのどこも使わない（`.emet` の lint）。
関数が自分自身を呼ぶだけなら、使われていないとする。
データ型は、型の名前かコンストラクタのどれかを使えば、使われているとする。
`pub` の付いた宣言は、どこからも使われていなくても対象にしない。
位置は、関数ではシグネチャの名前、データ型と型の別名では宣言である。

- メッセージ: `使われていない関数です: <名前>`、`使われていないデータ型です: <名前>`、`使われていない型の別名です: <名前>`
- 段階とモジュール: lint（golem-emet の `Golem.Emet.Lint`、golem-evaluate の `Golem.Evaluate.Lint`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)

### 主な原因

- 使わなくなった補助の関数を残した。
- 関数をほかの `.emet` から使うつもりで、`pub` を付け忘れた。

### 直し方

使わない宣言を消すか、ほかのファイルから使うなら `pub` を付ける。

## E07101

使われていない import です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の `import` で取り込んだファイルの公開された名前（関数、型、コンストラクタ）を、一つも使わない（`.emet` の lint）。
位置は、`import` のパスである。

- メッセージ: `使われていない import です: <パス>`
- 段階とモジュール: lint（golem-emet の `Golem.Emet.Lint`、golem-evaluate の `Golem.Evaluate.Lint`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)

### 主な原因

- 使っていた関数を消したが、`import` を残した。

### 直し方

`import` の行を消す。

## E07102

使われていないパターンの変数です

- 重大度: エラー
- 状態: 使用中

### 意味

等式か `case` の選択肢のパターンの変数を、その右辺（ガードを含む）が使わない（`.emet` の lint）。
`_` で始まる名前は、使わないことを示すので対象にしない。
位置は、その変数である。

- メッセージ: `使われていないパターンの変数です: <名前>（使わない変数は _ で始めます）`
- 段階とモジュール: lint（golem-emet の `Golem.Emet.Lint`、golem-evaluate の `Golem.Evaluate.Lint`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)

### 主な原因

- 引数の名前を書き誤り、右辺で別の名前を使った。
- 使わない引数に名前を付けた。

### 直し方

使わない変数は `_` か、`_` で始まる名前にする。

## G01001

UTF-8 として不正なバイト列があります

- 重大度: エラー
- 状態: 使用中

### 意味

原稿のファイル（章と import したファイル）、`manifest.toml`、`style.toml`、`@table` の表のファイル（CSV と TSV）のどれかに、UTF-8 として読めないバイト列がある。
位置は最初の不正なバイトである。
表のファイルの誤りは、そのファイルの位置で表示し、そのファイルからは表を作らない。

- メッセージ: `UTF-8 として不正なバイト列があります`
- 段階とモジュール: 構文（golem-syntax の `Golem.Syntax.Read`、golem-parser の `Golem.Parser.Read`）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)、[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)（表のファイル）

### 主な原因

- Shift_JIS など、UTF-8 でない文字コードでファイルを保存した。

### 直し方

UTF-8 で保存し直す。

## G01002

ファイルの先頭に BOM があります

- 重大度: エラー
- 状態: 使用中

### 意味

原稿のファイル（章と import したファイル）、`manifest.toml`、`style.toml` のどれかが UTF-8 の BOM で始まる。
位置はバイト 0 から 3 である。
先頭以外の BOM（U+FEFF）は拒まない。
LSP では、エディタで開いているファイルにも出す。
`@table` の表のファイル（CSV と TSV）の先頭の BOM は読み飛ばすので、このコードにならない（[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)）。

- メッセージ: `ファイルの先頭に BOM があります。BOM を取り除いてください`
- 段階とモジュール: 構文（golem-syntax の `Golem.Syntax.Read`、golem-parser の `Golem.Parser.Read`）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- エディタが BOM 付きの UTF-8 で保存している。

### 直し方

BOM なしの UTF-8 で保存し直す。
原稿のファイルなら、`golem fmt` でも取り除ける。

## G01003

改行に CR が含まれています

- 重大度: エラー
- 状態: 使用中

### 意味

原稿のファイル（章と import したファイル）、`manifest.toml`、`style.toml` のどれかに CR がある。
CRLF の改行の CR も、単独の CR も含む。
位置は最初の CR である。
原稿のファイルの診断には、修正案「golem fmt で LF に直す」が付く。
`golem fmt` は `style.toml` を整形しないので、`style.toml` の診断には付かない。
LSP では、エディタで開いているファイルにも出す。

- メッセージ: `改行に CR が含まれています。改行は LF に限ります`
- 段階とモジュール: 構文（golem-syntax の `Golem.Syntax.Read`、golem-parser の `Golem.Parser.Read`）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- Windows の改行（CRLF）で保存した。

### 直し方

原稿のファイルは `golem fmt` で LF に直す。
引数なしの `golem fmt` でも直せる（[golem-fmt ADR 0004](golem-fmt/adr/0004-fmt-without-arguments-fixes-cr.md)）。
`manifest.toml` と `style.toml` は `golem fmt` が整形しないので、エディタで直す。
エディタの改行の設定を LF にする。

## G01010

このブロックを解釈できません

- 重大度: エラー
- 状態: 使用中

### 意味

ブロックの文法のどれにも当てはまらない行がある。

- メッセージ: `このブロックを解釈できません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- ブロックの記法（見出し、箇条書き、表、ブロックコマンドなど）を書き誤った。

### 直し方

[記法](markup.md) と照らして直す。

## G01011

インデントが不正です

- 重大度: エラー
- 状態: 使用中

### 意味

行頭で、そのブロックの深さの空白の後に、さらに空白かタブがある。
たとえば、本文の段落の行頭に空白を置くとこのコードになる。
箇条書きの項目の続きの行は、深さより多い空白で始めてもよい。
位置は、余分な空白かタブから始まる。

- メッセージ: `インデントが不正です（タブ、またはブロックの深さより多い空白）`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- インデントにタブを使った。
- ブロックの深さより多い空白で行を始めた。

### 直し方

インデントは空白 2 個を単位とする。
タブを空白に替え、深さを 2 の倍数にそろえる。

## G01012

見出しの階層は 6 までです

- 重大度: エラー
- 状態: 使用中

### 意味

`#######` 以上の見出しがある。
位置は 7 つ目の `#` から始まる。

- メッセージ: `見出しの階層は 6 までです`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)。上限を 6 にしたのは [ADR 0188](adr/0188-headings-beyond-level-3.md) である

### 主な原因

- `#######` 以上の見出しを書いた。

### 直し方

見出しは `#` から `######` までである。
構成を 6 階層に収める。

## G01013

用語のない =: があります

- 重大度: エラー
- 状態: 使用中

### 意味

定義リストの説明（`=:`）の前に、用語（`=`）の行がない。
位置は `=:` から始まる。

- メッセージ: `用語のない =: があります`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- 定義リストの用語の行を書き忘れた。

### 直し方

説明の前に `= 用語` の行を置く。

## G01014

表の 2 行目が区切りの行ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

表の見出しの行の次の行が、`|---|` の形の区切りの行でない。

- メッセージ: `表の 2 行目は区切りの行でなければなりません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- 表の見出しの行の直後に、区切りの行（`|---|`）を書き忘れた。

### 直し方

見出しの行の直後に区切りの行を書く。

## G01015

表のセルの数が見出しの行と一致しません

- 重大度: エラー
- 状態: 使用中

### 意味

表の行のセルの数が、見出しの行のセルの数と違う。
位置は、その行の終わりである。

- メッセージ: `表のセルの数が見出しの行と一致しません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- 行の `|` の数が見出しの行と違う。
- 空のセルを省いた。

### 直し方

`|` の数を見出しの行にそろえる。
空のセルも `| |` と書く。

## G01016

コードブロックが閉じていません

- 重大度: エラー
- 状態: 使用中

### 意味

コードブロックの開始の行に対応する終わりの行がない。
位置はファイルの終わりである。

- メッセージ: `コードブロックが閉じていません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- コードブロックの終わりの行を書き忘れた。

### 直し方

コードブロックの終わりの行を書く。

## G01017

ここに閉じ括弧 ] が必要です

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンド、式（`[= ...]`）、展開する引数（`*[...]`、`**[...]`）の後に、`]` が来ない。
`]` がない場合は、段落の終わりを指す。
式やコマンドの後に余計なものがある場合は、その余計なものの始まりを指す。
たとえば `[= 1 ? 2]` では、`?` の位置に出る。

- メッセージ: `ここに閉じ括弧 ] が必要です`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- `]` を書き忘れた。
- 式の中に、演算子でない記号を書いた。
- 本文の中の `]` が、意図より早く括弧を閉じている。

### 直し方

括弧の対応を直す。
本文に `]` を書きたいなら `\]` とエスケープする。

## G01018

コメントが段落の中で閉じていません

- 重大度: エラー
- 状態: 使用中

### 意味

`%%` で始めたコメントが、段落の終わりまでに `%%` で閉じていない。
位置は段落の終わりである。
引数列や式の中では、コメントの開始から段落末またはファイル末までを指す（[Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)）。

- メッセージ: `コメントが段落の中で閉じていません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- `%%` で始めたコメントを閉じ忘れた。
- コメントの途中に空行を入れた。コメントは空行を越えられない。

### 直し方

段落の中で `%%` を閉じる。

## G01019

位置引数と *[...] は、key=value と **[...] より前に書きます

- 重大度: エラー
- 状態: 使用中

### 意味

コマンドの引数で、キーワード引数の並びの後に、位置引数の並びの要素がある。
`*[式]` は位置引数として、`**[式]` はキーワード引数として数える。
位置引数の並びは位置引数と `*[式]` からなり、キーワード引数の並びは `key=value` と `**[式]` からなる。
式文脈の関数の呼び出し（`f(式, 名前=式)`）で、キーワード引数の後に位置引数があるときもこのコードとする（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
このときは呼び出しについて一つだけ出し、位置は最初の誤った位置引数の前の `,` から、読み飛ばした最後の引数の終わりまでである。
読み飛ばした引数は使わず、関数は呼ばない。

- メッセージ: `位置引数と *[...] は、key=value と **[...] より前に書きます`。式文脈の呼び出しでは `位置引数は、key=value より前に書きます`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)、[golem-parser ADR 0013](golem-parser/adr/0013-splat-after-keyword-arguments.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)

### 主な原因

- コマンドの引数で、`key=value` の後に位置引数を書いた。
- 式文脈の呼び出しで、`名前=式` の後に位置引数を書いた（`[= book.yen(tax=false, 1000)]`）。
- `**[式]` の後に、位置引数か `*[式]` を書いた。

### 直し方

位置引数と `*[式]` を、`key=value` と `**[式]` より前に並べる。

## G01020

式を解釈できません

- 重大度: エラー
- 状態: 使用中

### 意味

`[= ...]`、展開する引数（`*[...]`、`**[...]`）、`@set 名前 = 式` の `=` の後で、式が一つも読めない。
式を読んだ後に `]` 以外が来た場合は、[G01017](#g01017) になる。

- メッセージ: `式を解釈できません`
- 段階とモジュール: 構文（golem-parser）。式の評価（golem-eval の `Golem.Eval.Expr`）も、解析できなかった式に同じコードを出す。ただし構文エラーのあるファイルの評価の診断は表示しないので、golem-eval の G01020 は表示されない。
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- `[= ...]` の式か、展開する引数（`*[...]`、`**[...]`）の式で、演算子や括弧を書き誤った。

### 直し方

式の文法と照らして直す。

## G01021

[ の後にコマンド名も = もありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[` の後に、コマンド名も `=` も続かない。
位置は `[` から始まる。
`[!` は予約された記法であり、このコードではなく [G01100](#g01100) になる。

- メッセージ: `[ の後にはコマンド名か = が必要です。本文の [ は \[ と書きます`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- 本文に `[` を書こうとした。

### 直し方

本文の `[` は `\[` とエスケープする。

## G01022

解釈できない入力が残っています

- 重大度: エラー
- 状態: 使用中

### 意味

ラベルを持たない構文エラーである。
開始の規則の後に入力が残る場合と、開始の規則が失敗する場合に当たる。
今の文法では、どちらも起こらない。

- メッセージ: `解釈できない入力が残っています`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- 直前の構文の誤りに引きずられて、後ろの入力を解釈できなくなった。

### 直し方

先に出たほかの構文エラーを直す。

## G01023

表の行が | で始まらないか、| で終わりません

- 重大度: エラー
- 状態: 使用中

### 意味

表の中の行が `|` で始まらないか、`|` で終わらない。

- メッセージ: `表の行は | で始まり | で終わります`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0007](golem-parser/adr/0007-grammar-label-safety.md)

### 主な原因

- 表の中の行の端の `|` を書き忘れた。

### 直し方

行の両端に `|` を書く。

## G01024

行末の \ の次の行に段落の続きがありません

- 重大度: エラー
- 状態: 使用中

### 意味

行末の `\`（強制改行）の次の行が、同じ段落の続きの行ではない。
空行、ファイルの末尾、ブロックの始まりの文字（`#`、`- ` など）で始まる行が続いた。
見出しと定義リストの用語の行末の `\` も、このコードになる。
表の行の閉じる `|` の後に書いた `\` も、このコードになる（[golem-parser ADR 0010](golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md)）。
これらは一行で書く記法なので、強制改行を書けない。

- メッセージ: `行末の \ は段落の中の強制改行です。次の行に段落の続きが要ります。本文の \ は \\ と書きます`
- 段階とモジュール: 構文（golem-parser）
- ADR: [docs/adr/0016](adr/0016-hard-line-breaks.md)、[golem-parser ADR 0010](golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md)

### 主な原因

- 段落の最後の行の末尾に `\` を書いた。
- 本文の文字として、行末に `\` を置こうとした。
- 見出しや定義リストの用語の中で、行を改めようとした。
- 表の行の末尾に `\` を書いた。

### 直し方

段落の最後の行の `\` を消す。
本文の `\` を行末に置くときは、`\\` と書く。
見出し、用語、表の行は一行で書く。

## G01029

構文エラー

- 重大度: エラー
- 状態: 使用中

### 意味

コードを割り当てていない文法のラベルで解析が失敗した。
G01010 から G01023 に当たらない構文エラーの既定のコードである。

- メッセージ: `構文エラー（<ラベル>）`
- 段階とモジュール: 構文（golem-parser）
- ADR: [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md)

### 主な原因

- G01010 から G01023 に当たらない構文の誤り。メッセージのラベルが、失敗した文法の部分を示す。

### 直し方

ラベルの示す位置の記法を、[記法](markup.md) と照らして直す。

## G01030

::: を閉じる行がありません

- 重大度: エラー
- 状態: 使用中

### 意味

ブロックコマンドの本体を開いた `:::` の行に、閉じる `:::` の行が無いまま、ファイルか外側の本体が終わった。
開いた中は、ファイルか外側の本体の終わりまでを本体として読む。
位置は、開いた `:::` の行である。
閉じない囲みごとに一つ出る。

- メッセージ: `::: を閉じる行がありません。ブロックコマンドの直後で閉じるときは、閉じる行の前に空行を置きます`
- 段階とモジュール: 構文（golem-parser）
- ADR: [root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)

### 主な原因

- 閉じる `:::` の行を書き忘れた。
- 本体の最後のブロックがブロックコマンドの行で、そのすぐ次に `:::` を書いた。その `:::` は、入れ子の本体を開く行になる。
- 閉じる `:::` の行の字下げが、開いた行と違う。

### 直し方

開いた行と同じ字下げで、閉じる `:::` の行を書く。
本体の最後がブロックコマンドの行なら、閉じる行の前に空行を一つ置く。

## G01031

::: で囲まなくても、直後の一つのブロックは本体になります

- 重大度: 情報
- 状態: 使用中

### 意味

ブロックコマンドが受け取った本体が、段落の正規化と評価の後にも一ブロックだけであり、囲みを除いても同じ一ブロックを渡せる。
受け手の検査に誤りがある場合、複数の段落や生成ブロックがある場合、未知の名前、設定、本体を受け取らないコマンドには出さない。
`@figure` のキャプションは囲みを除くと暗黙の本体にならないため、一段落でも出さない。
位置は、開いた `:::` の行である。
出力は変えず、本体を数えるために二度評価しない。

- メッセージ: `::: で囲まなくても、直後の一つのブロックは本体になります`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0473](adr/0473-normalize-paragraph-blocks-before-body-binding.md)

### 主な原因

- 一つの段落や見出しを `:::` の行で囲んだ。

### 直し方

`:::` の二つの行を消し、ブロックをコマンドの行のすぐ次の行に書く。
そのままでもよい。

## G01100

予約された記法です

- 重大度: エラー
- 状態: 使用中

### 意味

将来のために予約された記法を書いた。
予約された記法は次のとおりである（[予約された記法](markup.md#予約された記法)）。

- `[!`：インラインのマクロのための記法。インラインのコマンドを書けるところで使えない。
- `@!`：ブロックのマクロのための記法。ブロックコマンドを書ける行頭で使えない。段落の二行め以降の行頭も含む。

範囲の区切りの `..` も予約された記法だが、直し方が違うので [G01103](#g01103) とし、このコードを出さない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

位置は、予約された記法の最初の字から始まる。
範囲は記法ごとに次のとおりである（[docs/adr/0116](adr/0116-narrow-reserved-syntax-recovery.md)）。

- `[!`：同じ行の対応する `]` まで。`[` と `]` の入れ子を数え、エスケープ（`\]`）とコメント（`%% ] %%`）の中の `]` は数えない。対応する `]` が同じ行になければ `[!` の二字だけである。
- `@!`：行の終わりまで。

予約された記法の後ろは、そのまま読まれる。
後ろに別の誤りがあれば、それも報告される。
たとえば `[strong: [!x]]` の外の `]` は `strong` を閉じる。
`@!` は本体を持たないので、次の行から `@!` より深く字下げした行は、それぞれ字下げの誤り（[G01011](#g01011)）になる。
記法によらず、メッセージは一つである。
どの記法を書いたかは位置で分かる。

- メッセージ: `予約された記法です。今のバージョンでは使えません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [docs/adr/0115](adr/0115-reserved-syntax-code.md)、[docs/adr/0116](adr/0116-narrow-reserved-syntax-recovery.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 本文に `[!` を書こうとした。
- 本文の行頭に `@!` を書こうとした。

### 直し方

本文の `[!` は `\[!` と書く。
本文の行頭の `@!` は `\@!` と書く。
行の途中の `@!` は記法ではないので、そのまま書ける。

## G01101

引数列または式では校正コメントを使えません

- 重大度: エラー
- 状態: 使用中

### 意味

命令の引数列か原稿内の式で `%%=` の校正コメントを使った。
範囲はコメントの開始から閉じ記号までであり、閉じていなければ段落末かファイル末までである。

- メッセージ: `引数列では校正コメントを使えません`、`式では校正コメントを使えません`
- 段階とモジュール: 構文（golem-parser）
- ADR: [Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)

### 主な原因

通常コメントのつもりで `%%=` を書いた。

### 直し方

原稿の説明には通常コメント `%%` を使う。

## G01102

引用符なしの値に %% が含まれています

- 重大度: エラー
- 状態: 使用中

### 意味

位置引数かキーワード引数の引用符なしの値に `%%` が含まれている。
範囲は値全体であり、値を保てる場合に引用符を付ける修正候補を示す。

- メッセージ: `引用符なしの値に %% が含まれています。値全体を引用符で囲みます`
- 段階とモジュール: 構文（golem-parser）
- ADR: [Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)

### 主な原因

既存の原稿で `%%` を含む値に引用符を付けていない。

### 直し方

`key=x%%注%%` は `key="x%%注%%"` に書き換える。

## G01103

範囲の区切りの .. は予約された記法です

- 重大度: エラー
- 状態: 使用中

### 意味

範囲の区切りに `..` を書いた。
`..` は、端を省いた範囲と、終わりを含まない範囲のために予約した記法であり、式の中と、`@listing` の `lines` とコードブロックの `highlight` の語と文字列で使えない（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
`[!` と `@!` の予約された記法（[G01100](#g01100)）とは直し方が違うので、このコードに分ける（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

式の中では、位置は `..` の二字だけである（[docs/adr/0116](adr/0116-narrow-reserved-syntax-recovery.md)）。
`..` の後ろは、そのまま読まれる。
たとえば `[= [1..3]]` の `3` と閉じ括弧は、式として読まれる。
語と文字列の中の `..` は評価の段階で見つかり、位置はその引数である。

- メッセージ: `範囲の区切りの .. は予約された記法です。両端を含む範囲は ... で区切ります`
- 段階とモジュール: 構文（golem-parser）。語と文字列の中の `..` は評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)、[docs/adr/0115](adr/0115-reserved-syntax-code.md)、[docs/adr/0116](adr/0116-narrow-reserved-syntax-recovery.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[= 1..3]` や `lines=1..3` のように、範囲を `..` で書いた。

### 直し方

両端を含む範囲は `...` で書く（`1..3` ではなく `1...3`）。

## G02001

型が合いません

- 重大度: エラー
- 状態: 使用中

### 意味

式の演算や関数に、使えない型の値を渡した。

- メッセージ: 型の誤りを述べる文言。たとえば `- は <型> に使えません`、`<型> と <型> にこの演算子は使えません`、`<型> は数ではありません`、`<型> の要素は参照できません`、`% は整数にだけ使えます`、`div は整数にだけ使えます`、`join の配列には文字列だけを並べます`、`join は文字列の配列と区切りの文字列に使えます`。
`<型>` は値の型の名前であり、数では `自然数`、`整数`、`有理数` のどれかである（[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)）。
`%` と `div` は、整数の値を持つ数にだけ使える。
有理数の型でも、値が整数なら使える（`div(4.0, 2)`）。

- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)。[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md) が `join` の誤りを加えた。[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md) が数の型の名前を改めた

### 主な原因

- 文字列と数の演算など、型の合わない値を演算子や関数に渡した。
- `(1...2) < (1...3)` や `(1...2) + 1` のように、範囲を大小の比較や算術の演算子に使った。範囲に使える演算子は `==` と `!=` だけである（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
- `join` に、文字列でない要素を持つ配列か、配列でない値を渡した。区切りに文字列でない値を渡した。

### 直し方

値の型をそろえる。

## G02002

未定義の名前です

- 重大度: エラー
- 状態: 使用中

### 意味

式が、定義されていない変数、名前空間、要素を参照した。
プロジェクトの外のファイル（マニフェストの届かないファイル）の評価では、変数のファイルの取り込みを解かないので、変数のファイルから取り込んだ名前の式での参照（名前を並べた名前と、名前空間を通した名前）は、このコードでなく [G02281](#g02281) になる（[root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
その参照を含む式で `@set` した変数は定義されないので、その変数の参照はこのコードになる。
`pub fn` でない関数を式から呼んだときは [G02100](#g02100)、`.gm` の変数の取り込みの名前空間で関数を呼んだときは [G02160](#g02160) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `未定義の名前 <名前> です`、`未定義の名前空間 <名前空間> です`、`名前がありません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)。[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md) が `meta.roles` などの例を加えた

### 主な原因

- 名前の綴りを誤った。
- `@set` や `@import` を書き忘れた。
- マニフェストにない値を `meta` で引いた。その役割の項目がない `meta.roles.binder`、`printings` のない本の `meta.printing`、`publisher-person` のない本の `meta.publisher_person` などである。

### 直し方

定義を確かめ、綴りを直すか定義を書く。

## G02003

0 で割っています

- 重大度: エラー
- 状態: 使用中

### 意味

`/`、`%`、`div`、または 0 の負の冪で、0 で割った。

- メッセージ: `0 で割っています`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- 割る数が 0 になった。

### 直し方

割る数が 0 にならないように式を直す。

## G02004

結果が NaN か無限大になります

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
浮動小数点の計算の結果が NaN か無限大になった場合と、浮動小数点数に変換する整数が大きすぎる場合に定めたが、式の言語の数を自然数、整数、有理数にし、浮動小数点数をなくしたので、このコードは出なくなった（[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)）。

- メッセージ: `結果が NaN か無限大になる演算です`、`負の数の平方根です`、`整数が大きすぎて浮動小数点数に変換できません`
- 段階とモジュール: 評価（golem-eval）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[golem-eval ADR 0005](golem-eval/adr/0005-float-overflow.md)（定めた）、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)（使わなくした）

### 直し方

数の演算はすべて正確に行うので、NaN と無限大にはならない。
負の数の平方根は [G02101](#g02101) になる。
値が大きすぎる数は [G02086](#g02086) になる。

## G02005

校正用のコメントが残っています

- 重大度: 警告
- 状態: 使用中

### 意味

prod でビルドした原稿に、校正用のコメント（`%%=` で始まるコメント）がある。
prod では、このコメントを出力から落とす。
dev では出力に残し、診断は出さない。

- メッセージ: `校正用のコメントが残っています`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md) が触れる）、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- prod でビルドする原稿に、校正用のコメント（`%%=`）を残した。

### 直し方

校正の済んだコメントを消す。

## G02006

** の指数は整数に限ります

- 重大度: エラー
- 状態: 使用中

### 意味

`**` の指数の値が整数でない。
有理数の型でも、値が整数なら指数に使える（`2 ** 2.0` は 4）。

- メッセージ: `** の指数は整数に限ります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)

### 主な原因

- `2 ** 0.5` のように、指数に整数でない数を書いた。

### 直し方

指数を整数にする。
平方根なら `sqrt` を使う。

## G02007

関数の引数が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

組み込みの関数に、誤った数か型の引数を渡した。
引数のない `min()` と `max()` も、このコードになる。
存在しない関数の呼び出しは [G02061](#g02061) である。
`round` と `fixed` の桁数の負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。

- メッセージ: `<関数> の引数が不正です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- 引数の数か型が違う。

### 直し方

関数の引数の数と型を確かめる。

## G02008

本文に埋め込めない値です

- 重大度: エラー
- 状態: 使用中

### 意味

`[= ...]` の式の値が、本文に埋め込めない型（配列、連想配列、範囲など）である。
位置は `[= ...]` のインラインである。
`doc` を参照する式は文書の組み立て（S1）で評価するが、その場合も位置は同じである。

- メッセージ: `<型> は本文に埋め込めません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- 配列やハッシュなど、本文に埋め込めない型の値を `[= ...]` で埋め込もうとした。
- `[= 1...3]` のように、範囲を埋め込もうとした（`範囲 は本文に埋め込めません`、[docs/adr/0113](adr/0113-closed-range-literal.md)）。

### 直し方

埋め込めるのは数（自然数、整数、有理数）と文字列である。
要素を取り出すか、文字列にする。

## G02009

未知のブロックコマンドです

- 重大度: エラー
- 状態: 使用中

### 意味

ブロックコマンドが、組み込みにもプラグインのブロックコマンドにもない（[docs/adr/0122](adr/0122-block-commands-in-plugins.md)）。
名前空間つきの名前では、名前空間の `.emet` にそのブロックコマンドがない。
`.gm` の変数の取り込みの名前空間でブロックコマンドを呼んだときは [G02160](#g02160) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
変数の名前を一つ書かない `@set` も、このコードではなく [G02183](#g02183) である。
プラグインの読み込みか検査に誤りがあるときは、プラグインがその名前のコマンドを持つかを決められないので、このコードでなく [G02282](#g02282) を出す（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

- メッセージ: `未知のブロックコマンドです: @<名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[docs/adr/0122](adr/0122-block-commands-in-plugins.md)、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)、[root ADR 0514](adr/0514-static-pass-and-unknown-command-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- ブロックコマンドの名前の綴りを誤った。
- プラグインのブロックコマンドを使ったが、`manifest.toml` にプラグインを宣言していない。
- プラグインのインラインのコマンドを `@name` で呼んだ。ブロックコマンドとインラインのコマンドの名前は別である。

### 直し方

コマンド名の綴りを確かめる。

## G02010

属性の後にブロックがありません

- 重大度: エラー
- 状態: 使用中

### 意味

属性のブロックコマンド（`@label`、`@number` など）の後に、属性を付ける対象のブロックがない。
本体を受け取る `@style` と `@lang` の後に、本体が無いときも同じである。

- メッセージ: `属性の後にブロックがありません`、`@<名前> の後にブロックがありません`、`@style の後にブロックがありません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md) が `@style` の条件を加えた。[docs/adr/0003](adr/0003-verse-line-breaks.md) も触れる）

### 主な原因

- 属性の行（`@label`、`@number`、`@style` など）の後に、空行かファイルの終わりが来た。

### 直し方

属性の行の直後に、対象の段落かブロックを置く。

## G02011

属性のまとまりに属性でないコマンドがあります

- 重大度: エラー
- 状態: 使用中

### 意味

続けて書いたブロックコマンド（まとまり）の中で、出すだけのコマンド（本体を受け取らず、属性でもない `@set`、`@toc` など）の置き方が誤っている。
次のどちらかに当たるとき、まとまりごとに一つ出る（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。

- 出すだけのコマンドを一番内側（最後）でない位置に置き、その外側（前）に属性がある。
- 最後のコマンドが出すだけのコマンドで、その次の行にブロックを続けた。

一番内側でない出すだけのコマンドは、書いた位置で評価して出力を前に置く。
次の行に続けたブロックは、ふつうのブロックとして組む。
呼び出しを解いた先の分からない名前（読み込めない `.emet` の名前、[G02272](#g02272) の名前、プラグインの誤りで未知になった名前）は、出すだけのコマンドとして数える。
入れ子のまとまりにも、同じ規則を当てる（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

- メッセージ: `属性のまとまりに属性でないコマンドがあります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[docs/adr/0013](adr/0013-paragraph-separator.md)、[docs/adr/0014](adr/0014-in-file-settings.md) が触れる。[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md) が条件を決め直し、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md) が呼ぶ先の分からない名前の扱いを決めた）

### 主な原因

- 続けて書いた属性の行のあいだに、出すだけのコマンドを書いた。
- 出すだけのコマンドの次の行に、空行を挟まずに段落などを書いた。

### 直し方

出すだけのコマンドとまとまりのあいだに空行を入れるか、そのコマンドを属性より前に置く。

## G02012

同じ属性を二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

一つのブロックに、同じ属性を二度付けた。
続けて書いたブロックコマンドのまとまりに、`@style` か `@lang` を二度書いたときも同じである（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。
エラーの後の評価では、`@style` も含めて、どのコマンドも最後に書いたものを使う（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
位置は、重複した属性の二つ目以降の行である。
重複した行のそれぞれに一つずつ出る。

- メッセージ: `同じ属性を二度書いています`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)

### 主な原因

- 一つのブロックに、同じ属性の行を二度書いた。
- 続けて書いたブロックコマンドのまとまりに、`@style` か `@lang` を二度書いた。

### 直し方

重複した属性、`@style`、`@lang` の行を消す。

## G02013

このブロックには付けられない属性です

- 重大度: エラー
- 状態: 使用中

### 意味

その種類のブロックに付けられない属性を付けた。
たとえば、見出しでないブロックへの `@notoc`、図版のキャプションの中の `@style`、`@note` と `@endnote` の外側に続けて書いた属性と `@style` と `@lang`（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）、`@note` の本体の段落への `@style`（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）、`@frame` の本体の段落への `@style`（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)）、コードブロックと表のほかのブロックへの `@caption`、見出しと図版とコードブロックと表のほかのブロック（段落、リストなど）への `@nonumber`、表でないブロックへの `@column-widths` である（表は [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
キャプションのないコードブロックと表への `@nonumber` は、付けられる種類のブロックに付けたが意味がないので、このコードではなく [G02134](#g02134) である。
`@style` の本体で表やパスをほかのブロックと混ぜたとき（[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)）と、`:::` で囲んだ `@style` の本体の `.emet` の関数かプラグインのブロックコマンドが、表とほかのブロック、または表二つ以上を返したとき（[root ADR 0635](adr/0635-apply-table-styles-to-tables-from-block-commands.md)）も、このコードである。

- メッセージ: `@<名前> はこのブロックには付けられません`、`@style は図版のキャプションには付けられません`、`@<名前> は @note には付けられません`、`@style は注の本文には付けられません`、`@style の本体では表やパスをほかのブロックと混ぜられません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md) が `@style` の条件を加えた。[golem-driver ADR 0010](golem-driver/adr/0010-caption-style.md) も触れる。[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md) が `@nonumber` を図版とコードブロックに広げた。[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md) が `@caption`、`@nonumber`、`@style` を表に広げ、`@column-widths` を加えた。[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md) が `@note` への属性と本体の段落への `@style` を加えた）

### 主な原因

- 見出しでないブロックに `@notoc` を付けた。
- `@note` に属性を付けたか、`@note` の本体の段落に `@style` を付けた。
- 図版のキャプションに `@style` を付けた。
- 段落やリストに `@nonumber` を付けた。
- 表でないブロックに `@column-widths` を付けた。

### 直し方

属性を外すか、付けられるブロックに移す。
キャプションの見た目は `style.toml` の `[paragraph-styles.caption]` で決める。

## G02014

見出しの中では doc も相互参照も使えません

- 重大度: エラー
- 状態: 使用中

### 意味

見出しの中で、`doc` を使う式か、相互参照（`ref-number`、`ref-title`、`ref-page`）を使った。

- メッセージ: `見出しの中では doc を参照できません`、`見出しの中では相互参照を使えません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- 見出しの中で、`doc` を使う式か、相互参照（`ref-number`、`ref-title`、`ref-page`）を使った。

### 直し方

参照を見出しの外の本文に移す。

## G02015

ルビの対象と読みの数が一致しません

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
`/` で区切ったルビの対象と読みのセグメントの数が合わない場合に定めたが、ルビを親文字一つと読み一つのコマンドにし、`/` で分けなくしたので、このコードは出なくなった（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。

- メッセージ: `モノルビの対象と読みのセグメントの数が一致しません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[golem-parser ADR 0010](golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md)（定めた）、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)（使わなくした）

### 直し方

字ごとに振るルビは、字ごとに一つのルビを書く（`[ruby とう: 東][ruby きょう: 京]`）。
旧記法の `[ruby: 東/京|とう/きょう]` は [G02304](#g02304) と [G02038](#g02038) を一つずつ出し（[root ADR 0534](adr/0534-report-both-codes-for-the-old-ruby-notation.md)）、`golem migrate` の規則 `ruby-0511` で書き換えられる（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。

## G02016

ルビの中にルビは入れられません

- 重大度: エラー
- 状態: 使用中

### 意味

ルビの対象の中に、さらにルビがある。

- メッセージ: `ルビの中にルビは入れられません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- ルビの対象の中に、さらにルビを書いた。

### 直し方

入れ子のルビを外す。

## G02017

style.toml にないスウォッチです

- 重大度: エラー
- 状態: 使用中

### 意味

`[color ...]` に、`style.toml` の `[color.swatches]` にない名前を書いた。
名前を一つ書かなかった場合と、名前の代わりに `[= ...]` やコマンドを書いた場合は [G02161](#g02161) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

Emet のフィルタを当てた後の名前の検査では、名前を使ったノードごとに一つ、そのノードの位置に出す。
フィルタが作ったノードの位置は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `style.toml にないスウォッチです: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、評価（golem-eval の `Golem.Eval.File.Functions`、`Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[color ...]` の色の名前の綴りを誤った。
- `style.toml` の `[color.swatches]` に色を定義していない。

### 直し方

`[color.swatches]` に色を定義するか、名前の綴りを直す。

## G02018

定義されていない文字スタイルです

- 重大度: エラー
- 状態: 使用中

### 意味

`[style ...]` に、`style.toml` にもそのファイルの `@style-def` にもない文字スタイルの名前を書いた。
名前を一つ書かなかった場合と、名前の代わりに `[= ...]` やコマンドを書いた場合は [G02161](#g02161) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

Emet のフィルタを当てた後の名前の検査では、名前を使ったノードごとに一つ、そのノードの位置に出す。
フィルタが作ったノードの位置は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `定義されていない文字スタイルです: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、評価（golem-eval の `Golem.Eval.File.Functions`、`Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（メッセージは [docs/adr/0014](adr/0014-in-file-settings.md) が改めた）、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[style ...]` の名前の綴りを誤った。
- `style.toml` の `[character-styles]` にも、ファイルの先頭の `@style-def character` にも定義していない。

### 直し方

`style.toml` の `[character-styles]` か、ファイルの先頭の `@style-def character` に定義するか、名前の綴りを直す。

## G02019

number-text の引数が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`[number-text ...]` の数の引数が、数一つでない。
`style` の値が `kanji`、`kanji-digits`、`tcy` のどれでもないときは [G02162](#g02162) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
数は、語で書いても式で書いても、同じ値なら同じコードになる（`[number-text "abc"]` と `[number-text [= "abc"]]`、[docs/adr/0111](adr/0111-argument-words-as-number-literals.md)）。
範囲（`[number-text 1...3]`、`[number-text [= 1...3]]`）は、このコードではなく [G02113](#g02113) である。

- メッセージ: `number-text に渡せるのは数値だけです`、`number-text には数値を一つ書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[number-text ...]` に数値以外の値を渡したか、数値を一つ書かなかった。

### 直し方

自然数、整数、有理数のいずれかの値を一つ渡す。

## G02020

索引には reading が必要です

- 重大度: エラー
- 状態: 使用中

### 意味

`[index ...]` に読み（`reading`）がない。

- メッセージ: `索引には reading が必要です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- `[index ...]` に読みを書き忘れた。

### 直し方

`reading=` で語の読みを書く。

## G02021

書誌データにないキーです

- 重大度: エラー
- 状態: 使用中

### 意味

`[cite ...]` のキーが書誌データにない。
一つの引用に知らないキーが二つ以上あれば、書いた順に一つずつ報告する。
報告した引用は、出力に何も置かない。
キーを書かないこと（[G02151](#g02151)）と、キーとして読めない引数（[G02150](#g02150)）は、このコードではない（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。

Emet のフィルタを当てた後の名前の検査では、名前を使ったノードごとに一つ、そのノードの位置に出す。
フィルタが作ったノードの位置は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `書誌データにないキーです: <キー>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Functions`、`Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md) がキーを一つ書くことを求める側を G02150 と G02151 に分けた）、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- `[cite ...]` のキーの綴りを誤った。
- 書誌データに項目がない。

### 直し方

書誌データのキーの綴りを確かめる。

## G02022

未知のコマンドです

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンドが、組み込みにもプラグインにもない。
名前空間つきの名前では、名前空間の `.emet` にそのインラインのコマンドがない。
`.gm` の変数の取り込みの名前空間でインラインのコマンドを呼んだときは [G02160](#g02160) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置はコマンドの名前である。
プラグインの読み込みか検査に誤りがあるときは、プラグインがその名前のコマンドを持つかを決められないので、このコードでなく [G02282](#g02282) を出す（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

- メッセージ: `未知のコマンドです: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[ADR 0027](adr/0027-exhaustive-command-dispatch-by-types.md)、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)、[root ADR 0514](adr/0514-static-pass-and-unknown-command-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- インラインのコマンドの名前の綴りを誤った。
- プラグインのコマンドを使ったが、`manifest.toml` にプラグインを宣言していない。

### 直し方

コマンド名の綴りを確かめる。
プラグインのコマンドなら、`manifest.toml` にプラグインを宣言する。

## G02023

予約語は名前に使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`@set` の変数か `@import` の名前空間に、予約語を使った。
予約語は `doc`、`meta`、`vars`、`true`、`false`、`nil` である（`vars` は [docs/adr/0185](adr/0185-project-wide-variables.md)）。
位置は、変数の名前か名前空間の語である。

- メッセージ: `予約語は変数の名前に使えません: <名前>`、`予約語は名前空間に使えません: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0519](adr/0519-static-checks-of-declarations-and-imports.md)

### 主な原因

- `@set` の変数か `@import` の名前空間に、予約語を使った。

### 直し方

ほかの名前に替える。

## G02024

変数を二度定義しています

- 重大度: エラー
- 状態: 使用中

### 意味

同じファイルで、同じ変数を `@set` で二度定義した。

- メッセージ: `変数を二度定義しています: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- 同じファイルで、同じ変数を `@set` で二度定義した。

### 直し方

変数は一度だけ定義する。
片方を消すか、名前を変える。

## G02025

@toc の depth は 1 から 6 の整数です

- 重大度: エラー
- 状態: 使用中

### 意味

`@toc` の `depth` が 1 から 6 の整数でない。
`depth` は語か式で書く。
負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。

- メッセージ: `@toc の depth は 1 から 6 の整数です`
- 段階とモジュール: 静的パス、評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)。上限を 6 にしたのは [ADR 0188](adr/0188-headings-beyond-level-3.md) である。静的パスは [root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md) が定める

### 主な原因

- `@toc` の `depth` に、1 から 6 の整数でない値を書いた。

### 直し方

`depth` を 1 から 6 にする。

## G02026

ラベルの名前を一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@label`、相互参照のコマンド、注のコマンドの `label` に、ラベルの名前として使える語を一つ書かなかった。
注の `label` の誤りでは、注はラベルのないまま残る。

- メッセージ: `@label にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます`、`参照にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます`、`注の label にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0422](adr/0422-references-to-notes.md)（注の `label`）

### 主な原因

- `@label`、相互参照のコマンド、注の `label` に、ラベルの名前を書かなかったか、名前として使えない値を書いた。
- 名前に英大文字など、英小文字、数字、`-`、`_` 以外の文字を使った。

### 直し方

ラベルの名前を一つ、英小文字、数字、`-`、`_` で書く。

## G02027

@number には整数を一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@number` の引数が整数一つでない。
番号は語か式で書く。
負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。

- メッセージ: `@number には整数を一つ書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `@number` の引数に、整数でない値を書いたか、引数の数が違う。

### 直し方

番号を整数で一つ書く。

## G02028

図版には alt の代替テキストが必要です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` に `alt` がない。

- メッセージ: `図版には alt の代替テキストが必要です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- `@figure` に `alt` を書き忘れた。

### 直し方

`alt=` で画像の代替テキストを書く。

## G02029

PDF の図版には web の代替画像が必要です

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の画像を `@figure` に使い、HTML と EPUB のための `web` の代替画像を書かなかった。

- メッセージ: `PDF の図版には web の代替画像が必要です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- PDF の画像を `@figure` に使い、HTML と EPUB のための代替画像を書かなかった。

### 直し方

`web=` で PNG などの代替画像を指す。

## G02030

wrap は start か end です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `wrap` の値が `start` でも `end` でもない。

- メッセージ: `wrap は start か end です: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- `@figure` の `wrap` に、`start` でも `end` でもない値を書いた。

### 直し方

`wrap=start` か `wrap=end` にする。

## G02031

回り込む図版には width が必要です

- 重大度: エラー
- 状態: 使用中

### 意味

`wrap` を書いた図版に `width` がない。

- メッセージ: `回り込む図版には width が必要です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- `wrap` を書いた図版に `width` を書き忘れた。

### 直し方

`width=` で図版の幅を書く。

## G02032

@figure には画像のパスを一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` で複数の位置引数を書いたか、位置引数を省いたときに本体の先頭で Emet の図を得られない。

- メッセージ: `@figure には画像のパスを一つ書きます`、または `図版の本体の先頭には Layout.Drawing を返す Emet のブロックコマンドを書きます`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)

### 主な原因

- `@figure` の本体が空で、位置引数も書かなかった。
- 位置引数を二つ以上書いた。
- 本体の先頭の命令がレイアウト図版を返さなかった。

### 直し方

画像のパスを一つ書くか、本体の先頭に `Layout.Drawing` か `Pdf.Program`（[root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)）を返す Emet の公開ブロックコマンドを書く。

## G02033

ファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure`、`@table`、`@listing` が指すファイルがない。
`style.toml` の `[frames.<名前>]` の `image` が指すファイルがないときも、その値の位置に、このコードを出す（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。
パスが絶対パス、URL、プロジェクトのルートの外を指す場合は、このコードでなく [G02060](#g02060) である。

- メッセージ: `ファイルがありません: <パス>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`。`style.toml` の `image` は golem-evaluate の `Golem.Evaluate`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- `@figure`、`@table`、`@listing` のパスの綴りを誤った。
- ファイルを置いていない。

### 直し方

パスはプロジェクトのルートからの相対パスである。
綴りとファイルの置き場所を確かめる。

## G02034

@table にはファイルのパスが必要です

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` に表のファイルのパスがない。
パスは最初の引数に書く。
`src=` だけでパスを書いたときは、このコードでなく [G02252](#g02252) を出す（[ADR 0343](adr/0343-revise-retire-table-src.md)）。

- メッセージ: `@table にはファイルのパスが必要です`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（定めた）。[docs/adr/0184](adr/0184-table-positional-path.md) がメッセージを改め、位置引数のパスを受け付けた、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `@table` に表のファイルのパスを書き忘れた。

### 直し方

最初の引数に CSV か TSV のファイルのパスを書く。

```
@table data/sizes.tsv
```

## G02035

CSV が空か、行ごとのセルの数が一致しません

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
`@table` の CSV が空か、行ごとのセルの数がそろっていないことを、`@table` のコマンドの位置で報告するコードだった。
今は空の表を [G02085](#g02085)、行のセルの数が違う表を [G02154](#g02154) として、表のファイルの中の位置で報告する。

- メッセージ: `CSV が空です`、`CSV の行ごとのセルの数が一致しません`
- 段階とモジュール: 評価（golem-eval）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（定めた）、[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)（廃止した）

### 直し方

空の表は [G02085](#g02085)、行のセルの数が違う表は [G02154](#g02154) の直し方に従う。

## G02036

@listing にはファイルのパスが必要です

- 重大度: エラー
- 状態: 使用中

### 意味

`@listing` にファイルのパスがない。

- メッセージ: `@listing にはファイルのパスが必要です`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `@listing` にファイルのパスを書き忘れた。

### 直し方

最初の位置引数でファイルを指す。

## G02037

lines の範囲がファイルの行を外れています

- 重大度: エラー
- 状態: 使用中

### 意味

`@listing` の `lines` の範囲が、ファイルの行（1 から行数まで）を外れる。
始めが 0 の範囲も、このコードになる。
位置は `lines` の引数である。

`lines` のほかの誤りは、原因ごとのコードになる（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
行の番号でも範囲でもない値は [G02105](#g02105)、始めが終わりより大きい範囲は [G02106](#g02106)、`-` で区切った範囲は [G02251](#g02251)、端のない範囲か端の読めない範囲は [G02110](#g02110) である。
端が負の数なら [G02103](#g02103)、整数でない数なら [G02104](#g02104)、式の評価の上限を超える数なら [G02086](#g02086) になり、語、文字列、式のどれで書いても同じである（[docs/adr/0102](adr/0102-natural-number-type.md)、[ADR 0419](adr/0419-report-a-negative-end-of-a-range-as-a-negative-natural.md)）。

- メッセージ: `@listing の lines の範囲がファイルの行（1〜<行数>）を外れています: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[docs/adr/0113](adr/0113-closed-range-literal.md)

### 主な原因

- 範囲の終わりが、ファイルの行数より大きい。ファイルが短くなった。
- `lines=0...5` のように、行の番号を 0 から数えた。

### 直し方

`lines=3...10` のように、1 以上でファイルの行数以下の範囲を書く。

## G02038

散文スロットの数が違います

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンドの散文スロット（`: ` の後の本文）の数が違う。
`number-text`、`ref-number`、`ref-title`、`ref-page`、`cite` は散文スロットを取らないので、書くとこのコードになり、コマンドは出力しない。
`link` の散文スロットは一つまでで、二つ以上書くとこのコードになる（[docs/adr/0182](adr/0182-external-links.md)）。
`[note 名前: 本文]` のように、名前と散文スロットを両方書いた `note` もこのコードになり、何も出力しない（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
`cites` に引数がある、スロットがない、各スロットの単一キーの `cite` が一つでない場合もこのコードになる（[root ADR 0385](adr/0385-bibliography-and-citation-styles.md)）。
`ruby` は親文字の散文スロットをちょうど一つ取り、0 か 2 以上ならこのコードになり、そのルビを組まない（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
`[aki]` は散文スロットを取らないので、書くとこのコードになり、何も置かない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置引数の数も誤っていれば、[G02304](#g02304) も出す。
`[q]` は散文スロットをちょうど一つ取り、違えばこのコードになり、引用符を置かずにすべてのスロットの散文を並べて組む（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。

- メッセージ: `<名前> には散文スロットが一つ必要です`、`index には散文スロットが一つ必要です`、`ruby には散文スロットが一つ必要です`、`<名前> は散文スロットを取りません`、`link の散文スロットは一つまでです`、`note は名前を書くと散文スロットを取りません`、`cites は引数を取らず、各スロットに単一キーの cite を一つずつ書きます`、`aki は散文スロットを取りません`
- 段階とモジュール: 静的パス。引数の展開で確定する場合と散文スロットの内容の検査は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- インラインのコマンドの `: ` の後の本文（散文スロット）の数を誤った。

### 直し方

コマンドの書き方を確かめ、スロットの数をそろえる。
ルビは親文字だけを散文スロットに書き、読みは位置引数に書く（`[ruby とうきょう: 東京]`）。
反対側の読みは `other=` に書く。
散文スロットを取らないコマンドからは、`: ` の後の本文を消す。
名前を書いた `note` の本文は、`@note 名前` の本体に書く。

## G02039

未知の圏点の形です

- 重大度: エラー
- 状態: 使用中

### 意味

`[kenten ...]` の `shape` が定義された形でない。

Emet のフィルタを当てた後の名前の検査では、名前を使ったノードごとに一つ、そのノードの位置に出す。
フィルタが作ったノードの位置は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `未知の圏点の形です: <形>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、評価（golem-eval の `Golem.Eval.File.Functions`、`Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- `[kenten ...]` の `shape` に、定義されていない形を書いた。

### 直し方

`sesame`、`open-sesame`、`dot`、`open-dot`、`circle`、`open-circle`、`double-circle`、`open-double-circle`、`triangle`、`open-triangle` のどれかにする。
形の一覧は [docs/markup.md](markup.md) の「圏点」にある（[golem-driver ADR 0019](golem-driver/adr/0019-pdf-kenten-shapes.md)）。

## G02040

コマンドの中身は地の文に限ります

- 重大度: エラー
- 状態: 使用中

### 意味

`[tcy ...]`、`[warichu ...]`、`[upright ...]` の中に、地の文でないもの（コマンドなど）がある（[root ADR 0380](adr/0380-extended-japanese-composition.md)）。

- メッセージ: `縦中横の中身は地の文に限ります`、`warichu の中身は地の文に限ります`、`upright の中身は地の文に限ります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[docs/adr/0003](adr/0003-verse-line-breaks.md) が触れる）

### 主な原因

- `[tcy ...]`、`[warichu ...]`、`[upright ...]` の中にコマンドなどを書いた。

### 直し方

コマンドの中は文字だけにする。

## G02041

索引の語は地の文に限ります

- 重大度: エラー
- 状態: 使用中

### 意味

`[index ...]` の語か副項目の `sub` に、地の文でないものがある（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。

- メッセージ: `索引の語は地の文に限ります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- `[index ...]` の語の中にコマンドなどを書いた。

### 直し方

索引の語は文字だけにする。

## G02042

索引の副項目、語、読みが不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`[index]` の `sub` と `sub-reading` の片方だけを書いた（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
主項目か副項目の語か読みが空か、読みが地の文でないときは [G02163](#g02163) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
印は出力に何も置かない。

- メッセージ: `索引の sub と sub-reading は両方を書くか、両方を書きません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 副項目の語を `sub` に書き、読みの `sub-reading` を書き忘れた（その逆も）。

### 直し方

副項目は、`[index reading=くみはん sub=和文組版 sub-reading=わぶんくみはん: 組版]` のように、`sub` と `sub-reading` を両方書く。

## G02043

ルビの読みは地の文に限ります

- 重大度: エラー
- 状態: 使用中

### 意味

ルビの読みか `other=` に、地の文とその圏点以外の要素がある（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。

- メッセージ: `ルビの読みは地の文に限ります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)（[docs/adr/0003](adr/0003-verse-line-breaks.md) が触れる）

### 主な原因

- ルビの読みの中に `[strong]` などの文字スタイルを書いた。

### 直し方

読みは地の文と、その文字に付ける `[kenten]` だけにする（[Golem ADR 0379](adr/0379-extended-ruby-placement.md)）。

## G02044

@verse は引数を取りません

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
`@verse` の引数の誤りに定めたが、`@verse` は `@style verse` に変わり、このコードは出なくなった。

- メッセージ: `@verse は引数を取りません`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0003](adr/0003-verse-line-breaks.md)（定めた）、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（使わなくした）

### 直し方

`@verse` は `@style verse` に変わった（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)）。
行を保つ段落は `@style verse` と書く。
今 `@verse` を書くと、ほかの未知のブロックコマンドと同じ [G02009](#g02009) になる。

## G02045

@style の本体には段落だけを置けます

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
`@style` の本体の段落でないブロックに定めたが、[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md) で `@style` の本体にどのブロックも置けるようにし、このコードは出なくなった。

- メッセージ: `@style の本体には段落だけを置けます。段落は空行で区切ります`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0003](adr/0003-verse-line-breaks.md)（`@verse` に定めた）、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（`@style` に一般化した）、[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)（使わなくした）

### 直し方

`@style` の本体には、箇条書きやコードブロックなどのどのブロックも置ける。
段落と、箇条書きなどの中の段落に段落スタイルが当たり、段落も表も持たないブロックはそのまま組む。

## G02046

@style の本体に段落がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@style` の本体を組んだ結果に、段落も表も一つもない。
本体がコメントだけのときと、コードブロック、図版、見出しなどの段落も表も持たないブロックだけのときに当たる（[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)）。
本体のブロックは、そのまま出力する。

- メッセージ: `@style の本体に段落がありません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0003](adr/0003-verse-line-breaks.md)（`@verse` に定めた）、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（`@style` に一般化した）、[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)

### 主な原因

- `@style` の本体がコメントだけである。
- `@style` の本体に、コードブロックや見出しなどの段落を持たないブロックだけを書いた。段落スタイルは当たらない。

### 直し方

本体の段落を、`@style` の次の行に書くか、2 つ深くインデントするか、`:::` の行で囲んで書く（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。

## G02047

定義されていない段落スタイルです

- 重大度: エラー
- 状態: 使用中

### 意味

`@style` の段落スタイルが、`style.toml` にもそのファイルの `@style-def` にもない。
`@style` に名前を一つ書かなかった場合（`@style line-pitch="16pt"` のように名前付き引数だけを書いた場合を含む）と、`@path` の前の `@style` に名前を一つ書かなかった場合は [G02161](#g02161) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`@import` したファイルの `@style-def` は、取り込む側では使えない。
フィルタのプラグインが、定義されていない段落スタイルの段落を返した場合も出る。

フィルタの後の検査では、そのブロックの範囲に出す。
フィルタが作ったブロックの範囲は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `定義されていない段落スタイルです: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、評価（golem-eval の `Golem.Eval.File.Functions`、`Golem.Eval.File.Block`）
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（メッセージは [docs/adr/0014](adr/0014-in-file-settings.md) が改めた）、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@style` の段落スタイルの名前の綴りを誤った。
- `style.toml` の `[paragraph-styles]` にも、ファイルの先頭の `@style-def paragraph` にも定義していない。
- フィルタのプラグインが、定義されていない段落スタイルの段落を返した。

### 直し方

`style.toml` の `[paragraph-styles]` か、ファイルの先頭の `@style-def paragraph` に定義するか、名前の綴りを直す。

## G02048

@verse は @style verse に変わりました

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
廃止した `@verse` に定めたが、`@verse` はほかの未知のブロックコマンドと同じ [G02009](#g02009) になり、このコードは出なくなった。
`golem fmt` も `@verse` を書き換えなくなった。

- メッセージ: `@verse は @style verse に変わりました。golem fmt で書き換えられます`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（定めた）、[golem-fmt ADR 0002](golem-fmt/adr/0002-remove-verse-migration.md)（使わなくした）

### 直し方

`@verse` を `@style verse` に書き換える。

## G02049

@manifest、@style-def、@hyphenation-exceptions はファイルの最初に置きます

- 重大度: エラー
- 状態: 使用中

### 意味

ファイルの設定の並びの外に、`@manifest`、`@style-def`、`@hyphenation-exceptions`（[docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）のどれかがある。
属性のまとまりの途中（`@label` の後など）に書いた場合も出る。
その行は、上書きと定義としては扱わない。

- メッセージ: `@manifest、@style-def、@hyphenation-exceptions はファイルの最初に置きます`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)、[docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)、[root ADR 0519](adr/0519-static-checks-of-declarations-and-imports.md)

### 主な原因

- 本文の途中や末尾に `@manifest`、`@style-def`、`@hyphenation-exceptions` を書いた。
- `@label` などの属性の後に書いた。

### 直し方

`@manifest` と `@style-def` をファイルの先頭に集める。
前に置いてよいのは、コメントと空行だけである。

## G02050

ファイルの中で上書きできない設定です

- 重大度: エラー
- 状態: 使用中

### 意味

`@manifest` のキーが、`manifest.toml` のどのキーでもない。
`manifest.toml` のキーは、表の中のキーも含めた、すべてのキーの末尾の名前である（`title`、`isbn`、`silence-notices` など）。
書き手が名前を決めるキー（`[vars]` の変数の名前、`[plugins]` のプラグインの名前など）は含まない。
`manifest.toml` にはあるが上書きできないキーは [G02164](#g02164) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
そのキーは無視し、同じ `@manifest` のほかのキーの上書きは適用する。

- メッセージ: `ファイルの中で上書きできない設定です: <キー>。上書きできるのは paragraph-separator です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- キーの綴りを誤った（`paragraph-separater` など）。

### 直し方

キーの綴りを直す。
ファイルの中で変えられるのは `[source]` のキー（`paragraph-separator`）だけである。

## G02051

@manifest の値が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`@manifest` の `[source]` のキーの値が、受け付ける値でない。
そのキーの上書きは適用されない。

- メッセージ: `paragraph-separator は "blank-line" か "line" です: <値>`（`[source]` のキーの表が返すメッセージ）
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)

### 主な原因

- 値の綴りを誤った（`lines` など）。

### 直し方

`paragraph-separator` には `blank-line` か `line` を書く。

## G02052

@manifest か @style-def の位置引数の数が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`@manifest` か `@style-def` に書いた位置引数の数が、コマンドの取る数と違う（[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)）。
`@manifest` は位置引数を取らず、`@style-def` は二つ（種類と名前）を取り、`@hyphenation-exceptions`（[docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）は二つ以上（言語のタグと一つ以上の語）を取る。
位置は、余分な位置引数のそれぞれである。
足りないときは、コマンドの行である。
誤りのある `@manifest` の引数はその引数だけを無視し、誤りのある `@style-def` は定義の全体を、位置引数の足りない `@hyphenation-exceptions` は行の全体を捨てる。

ほかの誤りは、原因ごとのコードになる。
未知の種類は [G02117](#g02117)、展開する引数は [G02114](#g02114)、本体は [G02097](#g02097)、引数のない `@manifest` は [G02115](#g02115)、同じキーは [G02077](#g02077)、語と文字列のほかで書いた値か位置引数は [G02116](#g02116) である。

- メッセージ: `@manifest には key=value だけを書きます`、`@style-def には種類（character、paragraph、regex、gradient）と名前を書きます`、`@hyphenation-exceptions には言語のタグと一つ以上の語を書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)、[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)

### 主な原因

- `@style-def` の種類か名前を書き忘れた。
- `@style-def` の名前の後に、もう一つ語を書いた。
- `@manifest` に、`key=value` の形でない語を書いた。

### 直し方

`@manifest` には `key=value` だけを書き、`@style-def` には種類と名前を一つずつ書く。

## G02053

同じ名前のスタイルを二度定義しています

- 重大度: エラー
- 状態: 使用中

### 意味

同じファイルの中で、同じ種類の同じ名前のスタイルまたはグラデーションを `@style-def` で二度定義した。
二つ目以降の定義は捨てる。
`style.toml` と組み込みのスタイルと同じ名前は、上書きとして受け付けるので、このコードにならない。

- メッセージ: `同じ名前のスタイルを二度定義しています: <名前>`、`同じ名前のグラデーションを二度定義しています: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

### 主な原因

- 一つのスタイルの欄を、二つの `@style-def` に分けて書いた。

### 直し方

定義を一つの `@style-def` にまとめる。

## G02054

正規表現スタイルはまだ実装していません

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
正規表現スタイルを実装するまでの暫定のコードとして `@style-def regex` に定めたが、正規表現スタイルを実装し、このコードは出なくなった。
番号は再利用しない。

- メッセージ: `正規表現スタイルはまだ実装していません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)（定めた）、[docs/adr/0015](adr/0015-regex-styles.md)（使わなくした）

### 直し方

`@style-def regex 段落スタイル pattern="..." style=文字スタイル` と書く（[docs/adr/0015](adr/0015-regex-styles.md)）。

## G02055

アキの量が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[aki 量]` の量を、アキの量として読めない。
`[aki]` は位置引数を一つだけ取り、散文スロットを取らない。
量は、アキの量の名前、`zw` の小数、百分率、絶対の寸法のどれかを語で書く。
ただ一つの量を式で書いたときも、このコードとする。
量を書かない場合、二つ以上書いた場合、キーワード引数を書いた場合は [G02165](#g02165)、散文スロットを書いた場合は [G02038](#g02038) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
誤った `[aki]` は何も置かない。

- メッセージ: `<理由>。量には、ベタ、全角、二分、三分、四分、五分、六分、八分、二分四分のどれか、0.2zw のような zw、25% のような百分率、1mm のような寸法のどれかを書きます`。理由は `アキの量を読めません: <値>` か、量を式で書いたときの `aki には量を一つ書きます` である。
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 量の名前を誤った（`十分` など）か、負の量を書いた。
- `[aki [= x]]` のように、量を式で書いた。

### 直し方

`[aki 四分]`、`[aki 0.2zw]`、`[aki 25%]`、`[aki 1mm]` のように、量を一つだけ書く。
空きを入れたい二つの文字の間に `[aki]` を置き、文字は `[aki]` の外に書く。

## G02056

コマンドの中に強制改行があります

- 重大度: エラー
- 状態: 使用中

### 意味

散文スロットの中（`[note: a\` の後に改行など）に、行末の `\` による強制改行がある。
強制改行は、段落の最上位にだけ書ける。
強制改行は無視され、前後の行はそのままつながる。

- メッセージ: `強制改行は段落の中にだけ書けます。コマンドの中では使えません`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0016](adr/0016-hard-line-breaks.md)

### 主な原因

- 注や文字スタイルの本文の中で、行を改めようとした。
- 行をまたぐ斜体などのコマンドの中で、行末に `\` を書いた。

### 直し方

コマンドの中の行末の `\` を消す。
行をまたいで斜体などを続けたいときは、行ごとにコマンドを閉じて開き直し、`\` をコマンドの外に書く。

## G02057

強制改行で中身のない行ができます

- 重大度: エラー
- 状態: 使用中

### 意味

強制改行で、中身のない行ができる。
段落の最初の行が `\` だけの場合、`\` だけの行が続く場合、`\` の次の行がコメントだけの場合に出る。
中身のない行は捨てられる。
表のセルの中の改行 `[br]` でも、セルの始まりか終わりの `[br]` と、続けて書いた `[br]` の二つ目以降は中身のない行を作り、このコードとして、その `[br]` を捨てる（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
空白だけの行も、中身のない行として数える。

- メッセージ: `強制改行の前後に文字がありません`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0016](adr/0016-hard-line-breaks.md)、[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)

### 主な原因

- 空の行で、行のあいだに空きを作ろうとした。
- `\` を二つの行に続けて書いた。
- 表のセルの始まりか終わりに `[br]` を書いたか、`[br]` を続けて書いた。

### 直し方

中身のない行と、その前の `\` か `[br]` を消す。
行のあいだの空きは、強制改行では作れない。

## G02058

@page-break の引数が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`@page-break` のただ一つの位置引数が、`recto` か `verso` でない。
`@page-break` は位置引数を一つまで取り、それは `recto` か `verso` である。
引数を二つ以上書いた場合と、キーワード引数を書いた場合は [G02165](#g02165) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
誤ったコマンドは捨て、改ページしない。
位置はコマンドの行である。
本体も書いていれば、G02097 も出る。

- メッセージ: `@page-break の引数は recto か verso です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0017](adr/0017-forced-page-breaks.md)、[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@page-break page` のように、`recto` と `verso` のほかの語を書いた。

### 直し方

ただの改ページは `@page-break` とだけ書き、奇数ページから始めるなら `@page-break recto`、偶数ページから始めるなら `@page-break verso` と書く。

## G02059

改ページのコマンドは文書の最上位にだけ置けます

- 重大度: エラー
- 状態: 使用中

### 意味

`@page-break` か `@column-break` を、リストの項目、定義リストの説明、図版のキャプションの中に置いた。
`@style`、`@lang`、`.emet` のブロック関数、プラグインのブロックコマンドの本体に書いた改ページは、結果の同じ位置に残る（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
その位置がリストの項目の中などのときに、このコードになる。
`@frame`、`@note`、`@endnote` の本体に書いたものは、このコードではなく、それぞれ [G02256](#g02256) と [G02141](#g02141) である。
改ページは本文の流れの中の一点を表すので、文書の最上位のブロックの間にだけ置ける。
その位置のコマンドは捨て、改ページしない。
フィルタのプラグインが最上位でない位置に改ページを置いた場合は、このコードではなく、プラグインの出力の誤りになる。

- メッセージ: `@page-break と @column-break は文書の最上位にだけ置けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0017](adr/0017-forced-page-breaks.md)

### 主な原因

- リストの項目や定義リストの説明の中に、字下げして `@page-break` を書いた。
- `@figure` の次の行を字下げして `@page-break` を書き、キャプションの中に入れた。
- リストの項目の中に置いた `@lang` の本体に `@page-break` を書いた。

### 直し方

字下げをやめて、リストや図版の前か後ろに、文書の最上位のブロックとして書く。
`@style` と `@lang` は本体を包むブロックを作らないので、本体の中に書いたものは、コマンドの外に書いたときと同じに扱う（[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)、[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。

## G02060

使えないパスです

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure`、`@table`、`@listing` のパスが、絶対パス、URL、またはプロジェクトのルートの外を指す。
ルートの外を指すのは、`..` で外に出るパスと、外を指すシンボリックリンクである。
その図版、表、ソースコードのリストは作らない。
`style.toml` の `[frames.<名前>]` の `image` のパスも同じに調べ、その値の位置に、このコードを出す（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。

- メッセージ: `絶対パスは使えません: <パス>`、`URL は使えません: <パス>`、`プロジェクトルートの外を指しています: <パス>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Table`。語か文字列で書いたパスの形は `normalizeRelative` で調べる。シンボリックリンクはファイルの読み込み時に調べる。`style.toml` の `image` は golem-evaluate の `Golem.Evaluate`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- `/` から始まる絶対パスを書いた。
- `https://` などの URL を書いた。`://` を含むパスと、`data:`（大文字と小文字を区別しない）で始まるパスは URL である（[root ADR 0439](adr/0439-benchmark-path-drawing.md)）。
- `../` でプロジェクトの外のファイルを指したか、外を指すシンボリックリンクを指した。

### 直し方

ファイルをプロジェクトの中に置き、プロジェクトのルートからの相対パスで書く。
章と `@import` のパスの同じ誤りは [G03003](#g03003) である。

## G02061

未定義の関数です

- 重大度: エラー
- 状態: 使用中

### 意味

式の中で、組み込みにない名前の関数を呼んだ。

- メッセージ: `未定義の関数 <関数> です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)

### 主な原因

- 関数名の綴りを誤った。
- 組み込みにない関数を使おうとした。

### 直し方

関数名の綴りを確かめる。
使える関数は `sqrt`、`floor`、`ceil`、`round`、`fixed`、`abs`、`min`、`max`、`len`、`div`、`join` である。
`@set` で関数は定義できない。

## G02062

ファイルの中の定義がスタイルを上書きしています

- 重大度: お知らせ
- 状態: 使用中

### 意味

ファイルの先頭の `@style-def character` か `@style-def paragraph` が、`style.toml` か組み込みのスタイルと同じ名前のスタイルを定義した。
ファイルの中の上書きは仕様どおりの使い方だが、`style.toml` を読んでも見えない体裁の差を作るので知らせる。
上書きでない新しい名前の定義には出ない。
一つの `@style-def` に一つ出し、位置は `@style-def` の行である。

- メッセージ: `ファイルの中の定義が<種類>の <名前> を上書きしています`（種類は文字スタイルか段落スタイル）
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[docs/adr/0014](adr/0014-in-file-settings.md)

### 主な原因

- その章だけ字下げや書体を変えるために、`body` などのスタイルを上書きした。
- 新しいスタイルを定義するつもりで、既存のスタイルと同じ名前を付けた。

### 直し方

意図した上書きなら、直す必要はない。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G02062"` を加えると、このお知らせを出さなくなる。
新しいスタイルのつもりだったなら、ほかの名前を付け、`based-on` で元のスタイルを継ぐ。

```
@style-def paragraph letter based-on=body indent=1zw
```

## G02063

数の縦中横は number-text でも書けます

- 重大度: お知らせ
- 状態: 使用中

### 意味

`[tcy: ...]` の中身が ASCII の数字だけからなる。
縦組みの PDF では、`[tcy: 10]` と `[number-text 10 style=tcy]` は同じ見た目になる。
後者は数として扱われるので、書字方向に合わせて表記が決まり、プレーンテキストの縦書きと横書きでもそれぞれの表記で出る。
数字以外を含む中身（`!?` など）には出ない。
位置は `[tcy ...]` の全体である。

- メッセージ: `数の縦中横は [number-text <数> style=tcy] でも書けます`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- 日付や数量の数字を、縦中横の `[tcy: ...]` で書いた。

### 直し方

数なら `[number-text ...]` で書く。

```
[tcy: 10]月
```

は次のように書き換えられる。

```
[number-text 10 style=tcy]月
```

数でなく記号として扱いたい場合は、そのままでよい。
`silence-notices` に `"G02063"` を加えると、このお知らせを出さなくなる。

## G02064

行頭のエスケープした空白は無視されます

- 重大度: お知らせ
- 状態: 使用中

### 意味

`line-breaks = "keep"` の段落スタイル（`verse` など）の段落で、行頭にエスケープした空白（`\ `）を書いた。
`keep` の段落は、行頭の空白とタブを、エスケープしたものも含めて無視する。
書き手は字下げのつもりで書くことが多く、黙って無視されると意図が落ちるので知らせる。
位置はエスケープの `\` である。

- メッセージ: `行頭のエスケープした空白は無視されます。字下げには全角の空白を使います`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)

### 主な原因

- 詩の行を字下げするつもりで、行頭に `\ ` を書いた。

### 直し方

字下げには全角の空白（`　`）を使う。
全角の空白は文字として残る。
字下げが要らないなら、`\` と空白を消す。

## G02065

@listing の src= は廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`@listing` のファイルのパスを `src=` で書いた。
このコードは廃止され、`src=` だけなら [G02250](#g02250)、位置引数と併記すれば [G02253](#g02253) を出す。

- メッセージ: `@listing の src= は廃止予定です。パスを最初の引数に書きます`
- 段階とモジュール: 評価（golem-eval）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)

### 主な原因

- 以前の文書の例に合わせて、`src=` でパスを書いた。

### 直し方

パスを最初の位置引数に書く。
ほかの引数はそのままでよい。

書き換える前：

```
@listing src=src/Main.hs lines=10...20
```

書き換えた後：

```
@listing src/Main.hs lines=10...20
```
## G02066

code はコードブロックの段落スタイルです

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の `@style` に、組み込みの段落スタイル `code` を書いた。
`code` はコードブロックだけを組む段落スタイルであり、段落には付けられない。
段落は本文の段落スタイルで組む。

- メッセージ: `code はコードブロックの段落スタイルです。コードは ``` か @listing で書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)

### 主な原因

- コードを段落として書き、`@style code` で等幅の書体にしようとした。

### 直し方

コードは ```` ``` ```` で囲んだコードブロックか、`@listing` で書く。
本文の中のコードの名前は `[code: ...]` で書く。

## G02067

柱が参照する変数がファイルにありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のマスターページの柱の書式の `{set.<名前>}`（`?` なし）が参照する変数が、そのマスターページを使う章のファイルで定義されていない。
`{set.<名前空間>.<名前>}` では、名前空間の `@import` がないか、取り込んだファイルにその変数がない。
柱の `set` の変数は、そのページのファイルの変数であり、`@set` の変数がファイルの単位で定義されるという規則を変えない。
S0 の評価の後に、マニフェストの章のファイルごとに検査する。
PDF をターゲットに含むビルドと `golem check`（四つのターゲットを検査するので、つねに PDF を含む）で出し、HTML、EPUB、プレーンテキストだけのビルドでは出さない。
同じファイルと同じ変数の組には一つだけ出す。
位置はそのファイルの先頭であり、`style.toml` の先頭を関連する位置として添える。

- メッセージ: `柱が参照する変数 <名前> が、このファイルにありません（マスターページ <マスターページの名前>）`
- 段階とモジュール: 評価（golem-evaluate の `Golem.Evaluate`）
- ADR: [golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)

### 主な原因

- 柱で使う変数を、一部の章のファイルでだけ `@set` した。
- 変数を共通のファイルに置いたが、章のファイルで `@import` していないか、名前空間の名前が違う。
- 変数の名前の綴りを誤った。

### 直し方

その章のファイルで `@set` するか、変数を置いたファイルを `@import ... * as <名前空間>` で取り込み、柱の書式で `{set.<名前空間>.<名前>}` と書く。
変数のない章では柱の行を描かなくてよい場合は、`{set.<名前>?}` と `?` を付ける。

## G02068

柱に出せるのは文字列と数です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のマスターページの柱の書式が参照する変数の値が、文字列でも数でもない（真偽値、`nil`、配列、連想配列）。
文字列はそのまま、数は式文脈 `[= ...]` で本文に埋め込んだときと同じ文字列にして柱に出す。
S0 の評価の後に、マニフェストの章のファイルごとに検査する。
PDF をターゲットに含むビルドと `golem check`（四つのターゲットを検査するので、つねに PDF を含む）で出す。
位置はそのファイルの先頭であり、`style.toml` の先頭を関連する位置として添える。

- メッセージ: `柱に出せるのは文字列と数です: <名前> は <型>`
- 段階とモジュール: 評価（golem-evaluate の `Golem.Evaluate`）
- ADR: [golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)

### 主な原因

- `@set revision = true` のように、真偽値や配列の変数を柱に使った。

### 直し方

柱に出す値を、文字列か数の変数にする。
## G02069

コードブロックに書けないキーか位置引数です

- 重大度: エラー
- 状態: 使用中

### 意味

コードブロックの開始の行か `@listing` に、書けないキーか位置引数を書いた。
キーの値の誤りは [G02166](#g02166)、コードにない `highlight` の行は [G02167](#g02167)、`diff=true` のコードの行頭の誤りは [G02168](#g02168)、範囲の外の注釈の印は [G02169](#g02169)、本文のない `@caption` は [G02170](#g02170) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
コードブロックに書けるキーは `numbers`、`file`、`highlight`、`diff`、`callouts` であり、`@listing` ではこれに `lang` が加わる。
開始の行には、言語の名前のほかに位置引数を書けない。
位置は、誤った引数である。

- メッセージ: `コードブロックに書けないキーです: <キー>。numbers、file、highlight、diff、callouts（@listing では lang も）を書けます`、`コードブロックの開始の行には、言語の名前とキーワード引数だけを書けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Code`）
- ADR: [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- キーの綴りを誤った。`lang` を ```` ``` ```` の開始の行に書いた（開始の行では、言語の名前を ```` ``` ```` のすぐ後に書く）。
- 言語の名前の後に、キーワードでない語を書いた。

### 直し方

キーの綴りを直すか、書けないキーと位置引数を消す。

## G02070

@need-lines の引数が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`@need-lines` のただ一つの位置引数が、1 以上の整数でない。
負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。
引数がない場合、二つ以上書いた場合、キーワード引数を書いた場合は [G02165](#g02165) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
誤ったコマンドは捨て、改ページを変えない。
位置はコマンドの行である。
本体も書いていれば、G02097 も出る。

- メッセージ: `@need-lines の引数は 1 以上の整数です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)、[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@need-lines 0` や `@need-lines x` のように、1 以上の整数でない値を書いた。

### 直し方

`@need-lines 5` の形で、1 以上の整数を一つだけ書く。

## G02071

改ページの制御は文書の最上位にだけ置けます

- 重大度: エラー
- 状態: 使用中

### 意味

`@no-page-break`、`@need-lines`、`@page-lines` を、リストの項目、定義リストの説明、図版のキャプションの中に置いた。
`@style`、`@lang`、`.emet` のブロック関数、プラグインのブロックコマンドの本体に書いた三つのコマンドは、結果の同じ位置に残る（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
その位置がリストの項目の中などのときに、このコードになる。
`@frame`、`@note`、`@endnote` の本体に書いたものは、このコードではなく、それぞれ [G02256](#g02256) と [G02141](#g02141) である。
三つのコマンドはブロックとブロックのあいだの一点を表すので、文書の最上位にだけ置ける。
その位置のコマンドは捨てる。
フィルタのプラグインが最上位でない位置に置いた場合は、このコードではなく、プラグインの出力の誤りになる。

- メッセージ: `@no-page-break、@need-lines、@page-lines は文書の最上位にだけ置けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)

### 主な原因

- リストの項目の中に、字下げしてコマンドを書いた。

### 直し方

字下げをやめて、リストの前か後ろに、文書の最上位のブロックとして書く。
`@style` と `@lang` は本体を包むブロックを作らないので、本体の中に書いたものは、コマンドの外に書いたときと同じに扱う（[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)、[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。

## G02072

改ページと改ページの禁止が同じ位置にあります

- 重大度: エラー
- 状態: 使用中

### 意味

`@no-page-break` の直前か直後に、ほかのブロックを挟まずに `@page-break` か `@column-break` を書いた。
間に `@need-lines` か `@page-lines` があっても、同じ位置とみなす。
改めることと改めないことを同じ位置に指定しているので、どちらの意図か分からない。

- メッセージ: `@no-page-break と @page-break が同じ位置にあります`、`@no-page-break と @column-break が同じ位置にあります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)

### 主な原因

- 改ページを入れた位置に、改ページを止める指定も書いた。

### 直し方

どちらか一方を消す。

## G02073

web の代替画像の形式が使えません

- 重大度: エラー
- 状態: 使用中

### 意味

レイアウト図版に `web` を書いた場合に出る。
`@figure` の `web` に、PNG、JPEG、SVG のほかの形式のファイルを書いた。
形式は拡張子で決める（`.png`、`.jpg`、`.jpeg`、`.svg` を、大文字と小文字を区別せずに受け付ける）。
どの出力を組むときも同じ規則で調べるので、HTML だけを組むときにも出る。
位置は、画像ファイルを置く場合は `@figure` のブロック、レイアウト図版を置く場合は引数である。

- メッセージ: `web の代替画像は PNG、JPEG、SVG です: <パス>`、または `レイアウト図版には web を指定できません`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)、[root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)

### 主な原因

- `web` に PDF のファイルを書いた。

### 直し方

レイアウト図版からは `web` を外す。
`web` の画像を PNG、JPEG、SVG のどれかに書き出し、そのファイルを指す。

## G02074

図版の形式が使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の画像に、PDF、PNG、JPEG、SVG のほかの形式のファイルを書いた。
形式は拡張子で決める（`.pdf`、`.png`、`.jpg`、`.jpeg`、`.svg` を、大文字と小文字を区別せずに受け付ける）。
中身は見ないので、拡張子と中身が食い違うファイルは、PDF を組むときに [G08010](#g08010) になる。
位置は、その `@figure` のブロックである。
`style.toml` の `[frames.<名前>]` の `image` も同じ形式に限り、違えばその値の位置に、このコードを出す（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。

- メッセージ: `図版の形式は PDF、PNG、JPEG、SVG です: <パス>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`。`style.toml` の `image` は golem-evaluate の `Golem.Evaluate`）
- ADR: [golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- GIF や TIFF などの画像を `@figure` に書いた。
- 拡張子のないファイルを書いた。

### 直し方

図を PDF、PNG、JPEG、SVG のどれかに書き出し、そのファイルを指す。

## G02075

page の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `page` に、1 以上の整数でない値を書いた。
PDF でない図版とレイアウト図版に `page` を書いたときは [G02171](#g02171) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
PDF の図版の `page` の負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。
`page` は、PDF の図版の何ページ目を置くかを 1 から数えた整数で表す。
ページの数を超える値は、評価の段階ではファイルを読まないので、PDF を組むときに [G08010](#g08010) になる。
位置は `@figure` のブロックである。

- メッセージ: `page は PDF の図版のページを 1 から数えた整数で書きます: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)、[root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `page=0` や `page=x` と書いた。

### 直し方

`page` を 1 以上の整数にする。

## G02076

@printings は日本語の本でだけ使えます

- 重大度: エラー
- 状態: 使用中

### 意味

`@printings` を、`style.toml` の `[printings]` に `format` を書かずに、日本語でない本（`[metadata] language` の主の副タグが `ja` でない本）に書いた。
`@printings` は何も組まない。
位置は `@printings` の行である。
`@printings` のほかの誤り（引数の G02096、本体の G02097、`[[metadata.printings]]` の欠けの G02098）も当たれば、それらと一緒に出る。

- メッセージ: `@printings は日本語の本（language の主の副タグが ja）でだけ使えます`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)、[docs/adr/0056](adr/0056-printings-diagnostic-codes-by-cause.md)、[ADR 0308](adr/0308-tell-a-japanese-book-by-the-primary-subtag-of-its-language.md)、[ADR 0375](adr/0375-printings-format.md)（書式を書いた本には出さない）、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `[metadata] language` の主の副タグが `ja` でない本に、`[printings]` の `format` を書かずに `@printings` を書いた。書式を省いたときの発行の履歴は、日本語の一つの書式である。

### 直し方

日本語の本なら、`[metadata] language` の主の副タグを `ja` にする。
日本語でない本では、`style.toml` の `[printings]` に `format = "{date}  Edition {edition}, printing {printing}"` のように書式を書く（[ADR 0375](adr/0375-printings-format.md)）。

## G02077

同じキーを二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

コマンドのキーワード引数の並びで、同じキーが二度以上出た。
二度めから後の引数はどれも捨て、最初に書いたものだけを使う。
検査は、インラインのコマンド（組み込みとプラグイン）、ブロックコマンド、コードブロックの開始の行と `@listing` に当てる。
`@manifest` と `@style-def` にも当てる（[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)）。
`@manifest` では重なったキーを一つも適用せず、`@style-def` では定義の全体を捨てる。
`@style` の名前付き引数では、重なったキーを、最初に書いたものも含めて使わず、ほかの名前付き引数は使う（[root ADR 0467](adr/0467-override-paragraph-style-keys-with-style-arguments.md)）。
位置は、二度めから後のそれぞれの引数の全体である。
`**[式]` を展開したキーが、前のキーワード引数か前の展開のキーと重なるときもこの誤りとする（[docs/adr/0112](adr/0112-spread-arguments.md)）。
展開したキーの位置は、その `**[...]` である。
式文脈の関数の呼び出しのキーワード引数にも当てる（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
そのときは関数を呼ばず、位置は二度めから後のそれぞれのキーワード引数の全体である。

- メッセージ: `同じキーを二度書いています: <キー>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Table`、`Golem.Eval.File.Block`、`Golem.Eval.Expr`）
- ADR: [golem-parser ADR 0013](golem-parser/adr/0013-splat-after-keyword-arguments.md)、[docs/adr/0112](adr/0112-spread-arguments.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)

### 主な原因

- `[number-text 10 style=kanji style=tcy]` のように、同じキーを二度書いた。

### 直し方

どちらか片方を消す。

## G02078

`##` と `##` のあいだには算用数字、または算用数字:表記名を書きます

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
本体の数の糖衣構文 `##…##` の中身が、算用数字か小数、またはそれに `:表記名` を付けた形でない場合に定めたが、数の糖衣構文を本体の文法から外したので、このコードは出なくなった（[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)）。
今は、行の途中の `##6##` は地の文としてそのまま組まれる。

- メッセージ: `## と ## のあいだには算用数字か小数、またはその後に :表記名を書きます。本文の ## は \## と書きます`
- 段階とモジュール: 静的パスと評価（golem-eval）
- ADR: [golem-parser ADR 0011](golem-parser/adr/0011-number-shorthand.md)、[golem-parser ADR 0014](golem-parser/adr/0014-number-shorthand-with-an-explicit-style.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)（定めた）、[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)（使わなくした）

### 直し方

本文の数は `[number-text 6]` や `[number-text 17 style=tcy]` のように書く。
`##6##` の記法を使い続けるときは、`extensions/number-sugar.emet` のフィルタをプロジェクトに足す。

## G02079

行末のエスケープした空白は無視されます

- 重大度: お知らせ
- 状態: 使用中

### 意味

`line-breaks = "keep"` の段落スタイル（`verse` など）の段落で、行末の空白とタブの並びに、エスケープした空白かタブ（`\ `）がある。
`keep` の段落は、行末の空白とタブを、エスケープしたものも含めて無視する。
書き手が残したつもりの空白が残らないので知らせる。
一行に一つだけ出し、位置はその並びの中の最初のエスケープの `\` である。
行の途中のエスケープした空白（`a\ b`）は空白として残り、このお知らせは出ない。

- メッセージ: `行末のエスケープした空白は無視されます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-parser ADR 0012](golem-parser/adr/0012-keep-trailing-escaped-space.md)

### 主な原因

- `verse` の段落の行末に空白を残すつもりで、`\ ` を書いた。

### 直し方

`\ ` を消す。
見える空きが要るなら、全角の空白（`　`）を使う。

## G02080

@table の format の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の `format` の値が `csv` でも `tsv` でもない。
表は作らない。
位置は `format` の引数の全体である。

- メッセージ: `format は csv か tsv です: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)

### 主な原因

- `format=xlsx` のように、ほかの形式の名前を書いた。
- `format=TSV` のように、大文字で書いた。

### 直し方

`format=csv` か `format=tsv` と書く。
拡張子が `.tsv` のファイルは TSV、それ以外は CSV として読むので、拡張子どおりの形式なら `format` を省ける。

## G02081

@table の align の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の `align` の値が、`left`、`center`、`right`、`default` のどれでもない。
値の数が表の列の数と違うときは [G02172](#g02172) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
表は作らない。
位置は `align` の引数の全体である。

- メッセージ: `align の値は left、center、right、default のどれかです: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `align=left,,right` のように、空の値を書いた。
- `align=Left` や `align=middle` のように、ほかの名前を書いた。
- `align=[= ...]` のように、式で書いた。

### 直し方

列の揃えを `left`、`center`、`right`、`default` で、左の列から順にカンマで区切って書く。
すべての列を同じ揃えにするなら、値を一つだけ書く（`align=right`）。

## G02082

表のファイルに単独の CR があります

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の表のファイル（CSV と TSV）に、LF の前にない CR（単独の CR）がある。
CRLF は誤りにしない。
表は作らない。
位置は表のファイルの最初の単独の CR である。
同じファイルを複数の `@table` から参照しても、一度だけ出す。

- メッセージ: `単独の CR があります。表のファイルの改行は LF か CRLF に限ります`
- 段階とモジュール: 読み込み（golem-evaluate の `Golem.Evaluate`、golem-parser の `Golem.Parser.Read`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)

### 主な原因

- 古い Mac の改行（CR だけ）でファイルを書き出した。
- セルの中に CR が紛れ込んだ。

### 直し方

表のファイルの改行を LF か CRLF にして保存し直す。
引数なしの `golem fmt` で、`@table` が読む表のファイルの単独の CR と CRLF を LF に直せる（[ADR 0186](adr/0186-fmt-table-files.md)）。
拡張子が `.csv` か `.tsv` のファイルは、`golem fmt` の引数に渡しても直せる。

## G02083

CSV の引用符が閉じていません

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の CSV のファイルで、`"` で始めたセルの引用符を閉じずにファイルが終わる。
表は作らない。
位置は開いた引用符である。

- メッセージ: `CSV の引用符が閉じていません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)

### 主な原因

- セルの中の `"` を `""` と二つ重ねていない。
- 書き出しの途中でファイルが切れた。

### 直し方

引用符を閉じる。
セルの中の `"` は `""` と書く。

## G02084

@table の cells の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の `cells` が `text` でない。
`cells=markup` は将来セルをインラインの記法として読むために予約した値であり、まだ実装していない。
表は作らない。
位置は `cells` の引数の全体である。

- メッセージ: `cells=markup はまだ実装していません`、`cells は text です: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)

### 主な原因

- セルの中の記法を解釈させようとして `cells=markup` を書いた。
- `cells` をほかの意味で書いた。

### 直し方

`cells` を消すか、`cells=text` と書く。
セルの中身は地の文として扱われる。

## G02085

表のファイルが表になりません

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の表のファイル（CSV と TSV）が空である。
表は作らない。
位置は表のファイルのバイト 0 から 0 である。
空とは、最後の行の終わりを捨てた後（CSV では空の行を除いた後）に行が一つもないことである。

- メッセージ: `CSV が空です`、`TSV が空です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)

### 主な原因

- 表のファイルが空である。

### 直し方

少なくとも見出しの行を書き足す。

## G02086

数が大きすぎます

- 重大度: エラー
- 状態: 使用中

### 意味

式の数のリテラルか演算の結果が、上限を超えた。
コマンドの引数に語で書いた数も、式で書いた同じ数と同じくこのエラーになる。
自然数を求める箇所（[G02103](#g02103)）の語（`@blank-line 1e1301`）、`[number-text ...]` と `##…##` の数字、プラグインのコマンドの引数の数字の語が当たる。
位置はコマンドである。
上限は、自然数と整数では絶対値が、有理数では既約の分数の分子の絶対値と分母が、それぞれ 2 の 4096 乗未満であることである。
`round` か `fixed` の小数の桁数に 1000 を超える数を書いたときは [G02173](#g02173) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
上限を超える値を作る前に止めるので、大きな冪で評価が終わらなくなることはない。
累乗は、底の分子か分母の絶対値を `a` として、`(a のビットの数 - 1) × |指数|` が 4096 以上なら計算せずにこのエラーにする。
指数の絶対値が 1300 を超える数のリテラル（`1e1301`）は、仮数によらずこのエラーになる。

- メッセージ: `数が大きすぎます（整数と、分数の分子と分母の絶対値は 2 の 4096 乗未満に限ります）`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.Expr` と `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0035](adr/0035-security-hardening.md)、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `10 ** 100000` のような、大きな冪を書いた。
- `1 / 2 ** 4095 / 2` のように、分母が大きくなる割り算を重ねた。
- `@blank-line 1e1301` のように、自然数を求める箇所の語に大きな数を書いた。
- `[number-text ...]` か `##…##` に、2 の 4096 乗以上の数字を並べた。

### 直し方

式か語を直し、値を上限の内に収める。

## G02087

@figure の rotate の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `rotate` の値が `true` でも `false` でもない。
位置は `@figure` のブロックである。
`wrap`（[G02030](#g02030)）と `spread`（[G02314](#g02314)）の値の誤りも、それぞれ出す。
値の誤りがある図版には、両立しない引数の組の [G02312](#g02312) を出さない。
`rotate=true` と `wrap` を両方書いたときは、このコードではなく G02312 になる。

- メッセージ: `rotate は true か false です: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)、[root ADR 0524](adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- `rotate=yes` のように、`true` と `false` 以外の値を書いた。

### 直し方

`rotate` には `true` か `false` を書く。

## G02088

表のファイルが上限を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の表のファイル（CSV と TSV）が上限を超えた。
上限は三つあり、ファイルの大きさが 16 MiB（16,777,216 バイト）以下、行の数が見出しの行を含めて 10,000 以下、1 行のセルの数が 256 以下である。
大きさはファイルを読む前に調べ、超えていればファイルの中身を読まない。
行の数とセルの数は読みながら数え、超えた時点で読むのを止める。
行の数は表の行の数であり、CSV では捨てる空の行を数えない。
表は作らない。
dev でも prod でもエラーであり、LSP も同じく出す。
位置は `@table` のブロックである。

- メッセージ: `表のファイルが大きさの上限を超えます: <パス>（<n> バイト、上限は 16777216 バイト）`、`表のファイルが行の数の上限を超えます: <パス>（<r> 行目、上限は 10000 行）`、`表のファイルがセルの数の上限を超えます: <パス>（<r> 行目、上限は 1 行に 256 個）`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）。大きさは golem-evaluate の `Golem.Evaluate` がファイルを読む前に調べる
- ADR: [docs/adr/0043](adr/0043-table-file-size-limits.md)

### 主な原因

- データの一覧をそのまま表にしようとした。
- 区切りの文字を間違え、1 行のセルの数が増えた。
- 表のファイルではないファイルを `src` に書いた。

### 直し方

表を分け、一つのファイルを上限の内に収める。
上限は設定では変えられない。
PDF に組む表には、表の出所によらず、セルの総数にも上限がある（[G07108](#g07108)）。

## G02089

出力に書けない文字があります

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の本文、見出し、表のファイルのセル、`@listing` のファイル、`@import` で取り込んだ値などの文字列に、出力に書けない文字がある。
出力に書けない文字とは、XML 1.0 の `Char` に当たらない文字であり、U+0000 から U+001F のうちタブ、改行、復帰以外と、U+FFFE、U+FFFF、サロゲートの符号位置である。
U+007F と C1 制御文字（U+0080 から U+009F）は含めない。
出力の側で別の文字に置き換えると入力と出力が黙って食い違うので、評価の段階で拒む。
ターゲットを問わず、プレーンテキストと PDF でも出す。
一つの文字列に複数あれば最初の一つを述べ、文字列ごとに一つ出す。
位置は、その文字を含む文字列である。
表のセルとコードブロックの文字列は、`@table` と `@listing` のブロックの位置を指し、コードブロックの行はまとめて一つの文字列として数える。
dev と prod の両方でエラーであり、LSP も同じく出す。
`manifest.toml` の文字列は [G03028](#g03028)、参考文献の CSL-JSON のファイルは [G03108](#g03108) とする。

- メッセージ: `出力に書けない文字（U+0001）があります`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Text`）
- ADR: [docs/adr/0042](adr/0042-control-characters-and-glob-metacharacters.md)

### 主な原因

- ほかのアプリケーションから貼り付けた文章に、制御文字が混ざっている。
- 表のファイルや `@listing` のファイルに、制御文字が含まれている。

### 直し方

メッセージの符号位置の文字を消す。
エディタによっては制御文字が見えないので、符号位置で検索する。

## G02090

宣言されていないチャネルです

- 重大度: エラー
- 状態: 使用中

### 意味

`@channel` の名前を、読み込んだプラグインのどれも宣言していない。
`@channel` にチャネルの名前を一つだけ書いていないときは [G02174](#g02174) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
一覧は出さない。
位置は `@channel` のブロックコマンドである。
プラグインの読み込みか検査に誤りがあるときは、プラグインがそのチャネルを宣言するかを決められないので、宣言されていないチャネルはこのコードでなく [G02282](#g02282) になる（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

- メッセージ: `宣言されていないチャネルです: <チャネル>`
- 段階とモジュール: 静的パス、評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- チャネルの名前を書き誤った。
- チャネルを宣言するプラグインを `manifest.toml` に書いていない。

### 直し方

プラグインが宣言するチャネルの名前を書く。
プラグインを `manifest.toml` の `[plugins]` に書く。

## G02091

数が意味論 IR に書ける範囲を超えています

- 重大度: エラー
- 状態: 使用中

### 意味

意味論 IR の数の欄に、-2 の 63 乗以上、2 の 63 乗未満の範囲の外の整数を入れようとした。
`number-text` を含む有理数の欄では、既約の分数の分子と分母のどちらかが範囲の外なら、このエラーになる（[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)）。
IR の整数の欄は 64 ビットの符号付き整数に限るので、その要素を IR に入れない。
重大度はプロファイルによって変わらない。
位置と、出したあとの扱いは欄ごとに次のとおりである。

- `[number-text ...]` の数：位置はコマンドで、何も出さない。式の評価の上限（2 の 4096 乗）を超える数は、語で書いても `##…##` で書いても [G02086](#g02086) になる。
- `@number N`：位置は `@number` の行で、`@number` がないものとして番号を振る。式の評価の上限（2 の 4096 乗）を超える数は、語で書いても [G02086](#g02086) になる。
- `@no-page-break N` の行数：位置はコマンドで、改ページの制御を置かない。
- `@blank-line N` の行数：位置は合計が初めて範囲の外になった引数で、続く行アキを置かない。
- コードブロックの行番号（`numbers=N`）：位置はブロックで、`numbers` を書かなかったものとして番号を振る。最初の番号に行の数を足して範囲の外になる場合も含む。
- `[aki ...]` の量と `[ruby]` の `size`：位置はコマンドで、何も出さない。
- `[distribute]` の幅：位置はコマンドで、語句をそのまま出す。
- `doc` を使う `[= ...]`：位置は `[= ...]` で、何も出さない。変数を置き換えた後の式に、範囲の外の数が一つでもあれば出る。式の評価の上限（2 の 4096 乗）を超える数があれば、このコードではなく [G02086](#g02086) になる。
- プラグインのコマンドの引数：位置はコマンドで、プラグインを呼ばない。式の評価の上限を超える数字の語は [G02086](#g02086) になる。

`doc` を使わない `[= ...]` の値は本文の文字列になるので、この範囲とは関係しない。

- メッセージ: `数が意味論 IR に書ける範囲を超えています（整数と、分数の分子と分母は -2 の 63 乗以上、2 の 63 乗未満に限ります）`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`、`Golem.Eval.File.Code`）
- ADR: [golem-doc ADR 0006](golem-doc/adr/0006-integer-range-in-ir.md)、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)

### 主な原因

- `[number-text [= 2 ** 70]]` のように、大きな値を数として渡した。
- `@number` に 2 の 63 乗以上の番号を書いた。
- `@set` で大きな値を作り、`doc` と組み合わせた式で使った。

### 直し方

値を範囲の内に収める。
数として扱う必要がなければ、`[= ...]` で本文の文字列として埋め込む。

## G02092

`@blank-line` の引数が数ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@blank-line` のただ一つの位置引数が、数でない。
`@blank-line` は、引数を取らないか、0 以上の整数の位置引数を一つだけ取る。
整数は語か式で書く。
引数を二つ以上書いた場合とキーワード引数を書いた場合は [G02165](#g02165)、本体を書いた場合は [G02097](#g02097) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。
語は、式の数のリテラルの形のときだけ数として読み、`.5` と `5.` は数でない語としてこのコードになる（[docs/adr/0111](adr/0111-argument-words-as-number-literals.md)）。
範囲（`1...3`、`[= 1...3]`）は [G02113](#g02113) である。
そのコマンドは捨て、行アキを入れない。
2 の 63 乗以上の整数は [G02091](#g02091) である。

- メッセージ: `@blank-line の引数は 0 以上の整数を一つだけ書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0046](adr/0046-blank-line-command.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@blank-line x` のように、数でない語を書いた。

### 直し方

`@blank-line` か `@blank-line 2` の形で書く。

## G02093

`@blank-line` は文書の最上位にだけ置けます

- 重大度: エラー
- 状態: 使用中

### 意味

`@blank-line` を、リストの項目、定義リストの説明、図版のキャプションの中に置いた。
行アキは文書の最上位のブロックのあいだにだけ入れられる。
そのコマンドは捨てる。
`@style`、`@lang`、`.emet` のブロック関数、プラグインのブロックコマンドは本体を包むブロックを作らないので、本体の中に書いたものは、コマンドの外に書いたときと同じに扱う（[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)、[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
`@frame`、`@note`、`@endnote` の本体に書いたものは、このコードではなく、それぞれ [G02256](#g02256) と [G02141](#g02141) である。

- メッセージ: `@blank-line は文書の最上位にだけ置けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0046](adr/0046-blank-line-command.md)

### 主な原因

- リストの項目のあいだを空けるつもりで、項目の中に `@blank-line` を書いた。

### 直し方

`@blank-line` を、字下げせずに文書の最上位に書く。
リストの項目のあいだは、行アキでは空けられない。

## G02094

続けて書いた `@blank-line` はまとめて書けます

- 重大度: お知らせ
- 状態: 使用中

### 意味

`@blank-line` を、ほかのブロックを挟まずに続けて書いた。
間に `@need-lines`、`@page-lines`、`@no-page-break` しかない場合も、続けて書いたものとみなす。
行アキの量は足し合わせるので、組んだ結果は一つにまとめた場合と変わらない。
判定はファイルごとに行い、ファイルの境界をまたぐものは数えない。
位置は、二つ目以降の `@blank-line` の行である。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `続けて書いた @blank-line は @blank-line <N> にまとめて書けます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0046](adr/0046-blank-line-command.md)

### 主な原因

- 二行の行アキのつもりで、`@blank-line` を二行書いた。

### 直し方

`@blank-line 2` のように、足し合わせた行数を一つの `@blank-line` に書く。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G02094"` を加えると、このお知らせを出さなくなる。

## G02095

累乗の正確な計算に要るビットの数が上限を超えます

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
浮動小数点数の底か、整数の底と負の指数の `**` を、正確に計算してから倍精度に丸めるときの計算の量の上限に定めた。
式の言語から浮動小数点数をなくし、累乗の結果を丸めなくなったので、このコードは出なくなった（[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)）。

- メッセージ: `累乗の正確な計算に要るビットの数 <n> が、上限の 1048576（2 の 20 乗）を超えます（結果の大きさによらない上限です）`
- 段階とモジュール: 評価（golem-eval）
- ADR: [golem-eval ADR 0005](golem-eval/adr/0005-float-overflow.md)、[golem-eval ADR 0006](golem-eval/adr/0006-exact-power-limit-before-range.md)、[golem-eval ADR 0007](golem-eval/adr/0007-power-limit-message.md)（定めた）、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)（使わなくした）

### 直し方

累乗の大きさは、分子と分母の上限で決まり、[G02086](#g02086) になる。

## G02096

引数を取らないコマンドに引数を書きました

- 重大度: エラー
- 状態: 使用中

### 意味

引数を取らないブロックコマンドに、引数を書いた。
位置引数、キーワード引数、展開した引数のどれでも、この誤りになる。
コマンドは何も組まない。
位置はコマンドの行である。
対象は `@column-break` と `@printings` である。
`@no-page-break` にキーワード引数か余分な位置引数を書いたときも、このコードを出す。

- メッセージ: `<名前> は引数を取りません`。行数を取る場合は `@no-page-break の引数には行数を一つだけ指定できます`。`<名前>` は `@` を付けたコマンドの名前である。
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0056](adr/0056-printings-diagnostic-codes-by-cause.md)、[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)、[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `@column-break recto` や `@printings 1` のように、引数を取らないコマンドの後に値を書いた。

### 直し方

コマンドの行から引数を消す。

## G02097

本体を持てないコマンドに本体を書きました

- 重大度: エラー
- 状態: 使用中

### 意味

本体を持てないブロックコマンドの次の行を字下げし、本体を書いた。
コマンドは何も組まない。
位置は本体の最初のブロックである。
対象は `@page-break`、`@column-break`、`@no-page-break`、`@need-lines`、`@page-lines`、`@blank-line`、`@printings`、`@manifest`、`@style-def` である（`@manifest` と `@style-def` は [docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)、`@blank-line` は [root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`@blank-line` だけは、位置がコマンドの行であり、引数の誤りのコードを出さず、このコードだけを出す。
`@manifest` はその `@manifest` を無視し、`@style-def` は定義の全体を捨てる。
引数も誤っていれば（[G02052](#g02052)、[G02077](#g02077)、[G02114](#g02114)、[G02116](#g02116) など）、引数の誤りのコードの後に出る。
無視した `@manifest` のキーは上書きに使わないので、[G02050](#g02050)、[G02051](#g02051)、[G02164](#g02164) は出さない。

- メッセージ: `<名前> は本体を持てません`。`<名前>` は `@` を付けたコマンドの名前である。
- 段階とモジュール: 静的パス。ファイル設定の本体は前読み（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0056](adr/0056-printings-diagnostic-codes-by-cause.md)、[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- コマンドの次の行を、続きのつもりで字下げした。

### 直し方

コマンドの次の行の字下げをやめ、別の段落として書く。
本体のつもりで書いた行が要らなければ消す。

## G02098

マニフェストに [[metadata.printings]] がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@printings` を、`manifest.toml` に `[[metadata.printings]]` のない本に書いた。
`@printings` は何も組まない。
位置は `@printings` の行である。

- メッセージ: `マニフェストに [[metadata.printings]] がありません`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)、[docs/adr/0056](adr/0056-printings-diagnostic-codes-by-cause.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `manifest.toml` に `[[metadata.printings]]` を書いていない。

### 直し方

`manifest.toml` に `[[metadata.printings]]` を足し、版、刷、日付を書く。
発行の履歴を組まないなら、`@printings` を消す。

## G02099

@page-lines の引数が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`@page-lines` のただ一つの位置引数が、`+` か `-` の符号を付けた 0 でない整数でない。
引数がない場合、二つ以上書いた場合、キーワード引数を書いた場合は [G02165](#g02165) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
誤ったコマンドは捨て、ページの行数を変えない。
位置はコマンドの行である。
本体も書いていれば、G02097 も出る。

- メッセージ: `@page-lines の引数は +1 や -1 のように符号を付けた 0 でない整数です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)、[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@page-lines 1` のように、符号を付けずに書いた。
- `@page-lines +0` のように、0 を書いた。

### 直し方

`@page-lines +1` か `@page-lines -1` の形で、符号を付けた 0 でない整数を一つだけ書く。

## G02100

pub fn でない関数は式から呼べません

- 重大度: エラー
- 状態: 使用中

### 意味

式（`[= ...]`）が、名前空間の `.emet` にある `pub fn` でない関数を呼んだ（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
式から呼べる `.emet` の関数は `pub fn` だけであり、`pub inline` と `pub block` の関数や公開していない関数は呼べない。
名前空間にその名前の関数が無いときは [G02002](#g02002) である。
位置はその呼び出しの式である。

- メッセージ: `<名前空間>.<名前> は pub fn ではないので、式からは呼べません（<理由>）`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [docs/adr/0160](adr/0160-emet-function-language-core.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `pub inline` の関数を `[= ex.f 1]` のように式から呼んだ。
- `.emet` の関数に `pub` を付け忘れた。

### 直し方

式から呼ぶ関数を `pub fn` で宣言する。
`pub inline` の関数は、`[ex.f ...]` のようにインラインのコマンドとして呼ぶ。

## G02101

負の数の平方根は求められません

- 重大度: エラー
- 状態: 使用中

### 意味

`sqrt` の引数が負の数である。
式の言語の数は自然数、整数、有理数であり、負の数の平方根を表せない。
位置は `sqrt` の呼び出しである。

- メッセージ: `負の数の平方根は求められません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)

### 主な原因

- `sqrt(a - b)` のように、負になりうる式の平方根を書いた。

### 直し方

引数が 0 以上になるように式を直す。
絶対値の平方根でよければ `sqrt(abs(x))` と書く。

## G02102

小数点以下が 1000 桁を超える数は本文に埋め込めません

- 重大度: エラー
- 状態: 使用中

### 意味

`[= ...]` で本文に埋め込む数の表記が、小数点以下 1000 桁を超える。
数は値で書き、有限小数になる有理数は正確な値を、循環小数になる有理数は有効数字 17 桁に丸めた値を書く（[docs/markup.md](markup.md) の「数の規則」）。
どちらの場合も、書く表記の小数点以下の桁数が 1000 を超えれば、このエラーになる。
位置は `[= ...]` である。

- メッセージ: `小数点以下が 1000 桁を超える数は本文に埋め込めません。round か fixed で桁数を決めます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)

### 主な原因

- `[= 2 ** -1001]` のように、分母の大きい有限小数を埋め込んだ。
- `[= 1 / (3 * 10 ** 990)]` のように、絶対値のとても小さい数を埋め込んだ。

### 直し方

`round(x, n)` か `fixed(x, n)` で、小数点以下の桁数を決めてから埋め込む。

## G02103

自然数を求める箇所に負の数があります

- 重大度: エラー
- 状態: 使用中

### 意味

0 以上の整数（自然数）だけを受け取る箇所に、負の数を書いた（[docs/adr/0102](adr/0102-natural-number-type.md)）。
原稿と設定のファイルの両方に出る。

原稿で自然数を求める箇所は、`@toc` の `depth`、`@need-lines`、`@blank-line`、`@number`、図版の `page`、`[cite]` の `page`（範囲では小さい方の端）、`@listing` の `lines` の両端、コードブロックの `numbers` と `highlight` の両端、`round` と `fixed` の桁数である。
語で書いても式で書いても、同じコードとメッセージになる。
`@listing` の `lines` とコードブロックの `highlight` の範囲の端も、語と文字列で書いても式で書いても同じである（[ADR 0419](adr/0419-report-a-negative-end-of-a-range-as-a-negative-natural.md)）。
範囲の一つの項目には、始めの端から読んで最初に見つけた誤りのコードだけを出すので、`-1...a` はこのコードだけになる。
`-0` は 0 と読み、このコードにしない。
`doc` を参照しない式の値は、評価の前の解析で調べる。
`doc` を参照する式の値は、文書構造（S1）で評価するときに調べ、同じ位置に出す。
位置は、コマンドの引数ならコマンド、`lines` と `highlight` の範囲の端なら引数、`round` と `fixed` の桁数なら桁数の式、`[cite]` の `page` ならその値である。
`[cite]` の `page` に頁として読めない値（空の文字列、真偽値など）を書いた誤りは [G02148](#g02148) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

設定のファイルで自然数を読むキーは、`style.toml` の `[page.grid]` の `characters`、`lines`、`columns`、見出しの `lines`、`[index]` の `columns`、`manifest.toml` の `printings` の `edition` と `printing`、`preflight.toml` のしきい値と数のキーである。
負の数は、ファイルごとのコード（[G03006](#g03006)、[G03001](#g03001)、[G09001](#g09001)）ではなく、このコードになる。
原因が原稿の負の数と同じなので、コードの上 2 桁が段階を表す規則の例外として、設定のファイルを読む段階でもこのコードを出す。
位置は、そのキーの値である。
0 や 1 以上を求める範囲の検査と、小数を書いた型の誤りは、ファイルごとのコードのままである。

- メッセージ: 原稿では `<何>には 0 以上の整数を書きます（書かれた値は <値>）`、設定のファイルでは `<キー> には 0 以上の整数を書きます`（キーは `page.grid.lines` のような経路で、値は位置で示す）。`<何>` は箇所の名前（`@blank-line の引数`、`round の桁数`、`@listing の lines` など）で、名前がラテン文字で終わるときは「には」の前に空白を置く（`@listing の lines には`）。`<値>` は書かれた値を正確に書いたもので、循環小数になる値は分数（`7/3`）で書く。
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`、`Golem.Eval.Expr`、`Golem.Eval.Analysis`）、プロジェクト（golem-project の `Golem.Project.Manifest`、`Golem.Project.Style.Local`、golem-preflight の `Golem.Preflight.Rules`）
- ADR: [docs/adr/0102](adr/0102-natural-number-type.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@blank-line -1` のように、負の数を書いた。
- `@listing` の `lines=3...-1` のように、範囲の端に負の数を書いた。
- `style.toml` の `lines = -1` のように、設定のファイルに負の数を書いた。
- `[= round(x, n - 3)]` のように、負になりうる式を書いた。

### 直し方

0 以上の整数を書く。
式なら、値が負にならないように直す。

## G02104

自然数を求める箇所に整数でない数があります

- 重大度: エラー
- 状態: 使用中

### 意味

0 以上の整数（自然数）だけを受け取る箇所に、整数でない数を書いた（[docs/adr/0102](adr/0102-natural-number-type.md)）。
箇所と調べる時期は [G02103](#g02103) と同じである。
値が整数の有理数（`2.0`、`[= 4 / 2]`）は、整数として受け取る。
負の数で整数でもない数は、[G02103](#g02103) になる。

範囲の端に整数でない数を書いたときも、語でも式でもこのコードになる（`lines=1...1.5`、`[= 1...7 / 2]`、`@set r = 1.5...3`、[docs/adr/0113](adr/0113-closed-range-literal.md)）。
範囲を受け取らない引数の語（`[number-text -1...1.5]`、`@blank-line 1...1.5`）も、同じ字の式と同じく、範囲を受け取らない引数の範囲（[G02113](#g02113)）ではなくこのコードになる（[docs/adr/0135](adr/0135-range-words-read-as-range-expressions.md)）。
原因は「整数が要るところに整数でない数を書いた」で同じだからである。
範囲の値を作るときは、範囲の端は負でもよいので、負で整数でない数もこのコードになる。
位置は、範囲の値を作るときはその範囲の式である。

- メッセージ: `<何>には 0 以上の整数を書きます（書かれた値 <値> は整数ではありません）`。`<何>` と `<値>` は [G02103](#g02103) と同じである。範囲の値を作るときは `範囲の端には整数を書きます（書かれた値 <値> は整数ではありません）`。
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`、`Golem.Eval.Expr`、`Golem.Eval.Analysis`）
- ADR: [docs/adr/0102](adr/0102-natural-number-type.md)、[docs/adr/0113](adr/0113-closed-range-literal.md)、[docs/adr/0135](adr/0135-range-words-read-as-range-expressions.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@blank-line 1.5` のように、小数を書いた。
- `@set r = 1.5...3` のように、範囲の端に小数を書いた。
- `[= round(x, n / 2)]` のように、割り切れない割り算を書いた。

### 直し方

整数を書く。
式なら、`floor`、`ceil`、`round`、`div` で整数にする。

## G02105

行の番号でも範囲でもない値です

- 重大度: エラー
- 状態: 使用中

### 意味

`@listing` の `lines` かコードブロックの `highlight` の値（配列なら要素、語と文字列ならカンマで区切った項目）が、行の番号でも範囲でもない（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
語と文字列では、数でも `a...b` でもない項目と、空の項目である。
`a-b` の旧記法は [G02251](#g02251) になる。
式では、数でも範囲でも文字列でも（`highlight` では配列でも）ない値（真偽値、`nil`、連想配列）と、`highlight` の配列の数でも範囲でもない要素である。
位置は引数である。

- メッセージ: `<何> には行の番号か範囲を書きます: <値>`。`<何>` は `@listing の lines` か `コードブロックの highlight` である。
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `lines=abc` のように、数でない語を書いた。
- `highlight=3,,5` のように、カンマを続けて空の項目を書いた。
- `lines=[= true]`、`highlight=[= [nil]]` のように、数でも範囲でもない値の式を書いた。

### 直し方

行の番号（`5`）か範囲（`3...5`）を書く。
`highlight` では、カンマで区切って並べる（`3,5...7`）。

## G02106

範囲の始めが終わりより大きくなっています

- 重大度: エラー
- 状態: 使用中

### 意味

範囲の始めの端が、終わりの端より大きい（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
範囲は両端を含むので、始めが終わり以下なら空にならない。
逆順の範囲を空の範囲とせずにこのエラーにするので、空の範囲は作れない。
式の範囲の値（`[= 7...3]`、`@set r = 7...3`）と、`lines` と `highlight` の語と文字列の範囲（`7...3`）の両方に出る。
範囲を受け取らない引数の語（`[number-text 7...3]`、`@blank-line 7...3`、コードブロックの `numbers=7...3`）も、同じ字の式と同じく、範囲を受け取らない引数の範囲（[G02113](#g02113)）ではなくこのコードになる（[docs/adr/0135](adr/0135-range-words-read-as-range-expressions.md)）。
位置は、式ならその範囲の式、語と文字列なら引数である。

`lines` と `highlight` の引数に直接書いた範囲の式（`lines=[= 3...0 - 1]`）は、端を自然数として調べてから向きを調べるので、負の端は [G02103](#g02103) になる。
ライブラリ API `validateCitationLocatorValue` へ逆順の範囲の値を直接渡した場合も、その値の位置で報告する。

- メッセージ: `範囲の始め <a> が終わり <b> より大きくなっています`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.Expr`、`Golem.Eval.File.Inline`、`Golem.Eval.CitationArgument`）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)、[docs/adr/0135](adr/0135-range-words-read-as-range-expressions.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `lines=7...3` のように、範囲の両端を逆に書いた。
- 端を式で書き、始めの値が終わりの値より大きくなった。

### 直し方

小さいほうの端を先に書く（`3...7`）。

## G02107

@listing の lines には範囲を一つだけ書きます

- 重大度: エラー
- 状態: 廃止

### 意味

以前は、`@listing` の `lines` にカンマで区切った二つ以上の項目か配列を書くと、このコードを出した。
[ADR 0342](adr/0342-revise-retire-dash-line-ranges.md) により廃止され、現在はどちらも受け付ける。

- メッセージ: `@listing の lines には範囲を一つだけ書きます: <値>`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)

### 主な原因

- `lines=1,3` のように、離れた行を一度に取り込もうとした。
- `lines=[= [1...2]]`、`lines=[= [1, 2]]` のように、配列を書いた。

### 直し方

範囲をカンマで並べる（`lines=1...3,5...7`）。

## G02108

範囲の - の区切りは廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`@listing` の `lines` かコードブロックの `highlight` の語か文字列に、両端を `-` で区切った範囲（`3-5`）を書いた（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
範囲は `...` で区切る（`3...5`）。
このコードは [ADR 0342](adr/0342-revise-retire-dash-line-ranges.md) により廃止され、現在は [G02251](#g02251) を出す。

- メッセージ: `- で区切った範囲は廃止予定です。<a>...<b> のように ... で区切ります`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)

### 主な原因

- 以前の文書の例に合わせて、範囲を `-` で区切った。

### 直し方

`-` を `...` に書き換える。
`-` の範囲も両端を含むので、意味は変わらない。

書き換える前：

```
@listing src/Main.hs lines=10-20 highlight=12,14-15
```

書き換えた後：

```
@listing src/Main.hs lines=10...20 highlight=12,14...15
```

## G02110

範囲の端には数を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

範囲の端がない、または端が数として読めない（[docs/adr/0113](adr/0113-closed-range-literal.md)）。
式の構文では、端のない範囲（`[= 5...]`、`[= ...5]`）、端の読めない範囲（`[= 1....2]`）、端の後に点が続く範囲（`[= 1...2...3]`、`[= 1...2..3]`）である。
`lines` と `highlight` の語と文字列では、端が空の項目（`1...`、`...3`）と、端が数のリテラルとして読めない項目（`a...3`、`1-2...3`、`1....2`、`1...2...3`、`1...2..3`）である。
`-a` のように `-` の後が数でない項目も、このコードになる。
位置は、式の構文ではその誤りの位置、語と文字列では引数である。
式の評価で端の値が数でない範囲（`[= "a"...3]`、`[= true...3]`）は [G02175](#g02175) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `範囲の端には数を書きます: <値>`。式の構文の誤りでは `範囲の端には数を書きます`。
- 段階とモジュール: 構文（golem-parser）、評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 範囲の片方の端を書き忘れた。
- 点を四つ以上続けたか、範囲を二つ続けた。

### 直し方

両端に数を書く（`1...3`）。
範囲は連ねられないので、一つの範囲にする。

## G02111

*[式] の値は配列でなければなりません

- 重大度: エラー
- 状態: 使用中

### 意味

コマンドの引数の `*[式]` の値が配列でない（[docs/adr/0112](adr/0112-spread-arguments.md)）。
`*[式]` は配列の要素を位置引数に展開する。
インラインのコマンド、ブロックのコマンド、属性、コードブロックの開始の行、プラグインのコマンドのどれでも同じである。
そのコマンドは実行しない。
インラインのコマンドは何も出さず、ブロックのコマンドとコードブロックはブロックを作らず、属性はその属性がないものとする。
位置は `*[...]` の引数である。

- メッセージ: `*[式] の値は配列でなければなりません: <型>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0112](adr/0112-spread-arguments.md)

### 主な原因

- `*[12]` のように、配列でない値を展開した。
- 連想配列を `*[...]` で展開した（連想配列は `**[...]` で展開する）。

### 直し方

`*[[12]]` のように、配列を展開する。

## G02112

**[式] の値は連想配列でなければなりません

- 重大度: エラー
- 状態: 使用中

### 意味

コマンドの引数の `**[式]` の値が連想配列でない（[docs/adr/0112](adr/0112-spread-arguments.md)）。
`**[式]` は連想配列の要素を、キーのコードポイントの順にキーワード引数に展開する。
そのコマンドは、[G02111](#g02111) と同じく実行しない。
位置は `**[...]` の引数である。

- メッセージ: `**[式] の値は連想配列でなければなりません: <型>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0112](adr/0112-spread-arguments.md)

### 主な原因

- `**[[1]]` のように、配列を `**[...]` で展開した。

### 直し方

`**[{style: "kanji"}]` のように、連想配列を展開する。

## G02113

範囲を受け取らない引数に範囲を書いています

- 重大度: エラー
- 状態: 使用中

### 意味

範囲を受け取らない引数に、範囲を書いた（[docs/adr/0111](adr/0111-argument-words-as-number-literals.md)）。
範囲を受け取らない引数は、`[number-text ...]` の数、自然数を求める箇所（`@blank-line`、`@need-lines`、`@number`、`@toc` の `depth`、`@figure` の `page`、コードブロックの `numbers`）、コードブロックのほかのキー（`file`、`diff`、`callouts`、`lang`）である。
コードブロックのほかのキーは値を字のまま読むので、語の `file=1...3` は字の `1...3` であり、このコードになるのは式（`file=[= 1...3]`）だけである。
このとき、キーの値の誤り（[G02166](#g02166)）は重ねて出さない。
語では、`<数のリテラル>...<数のリテラル>` の形のうち、範囲として成り立つ語（`3...5`）がこのコードになる（[docs/adr/0135](adr/0135-range-words-read-as-range-expressions.md)）。
範囲の形の語は、同じ字の式（`[= <語>]`）と同じく、まず範囲の値として作る。
作れない語は、同じ字の式と同じく、端が整数でなければ [G02104](#g02104)（`-1...1.5`）、始めが終わりより大きければ [G02106](#g02106)（`7...3`）、端が評価の上限を超えれば [G02086](#g02086)（`1e1301...2`）になり、このコードにならない。
式では、値が範囲になる式（`[= 1...3]`）がこのコードになる。
ほかの `...` を含む語（`1...`、`a...3`、`1...2...3`）は、このコードにならず、各箇所の数でない値のコードになる。
`@listing` の `lines`、コードブロックの `highlight`、プラグインのコマンドの引数は、範囲を受け取るので、このコードを出さない。
位置は、どの箇所でもその引数である（位置引数ならその値、キーワード引数なら `キー=値` の全体）。
`[number-text ...]` と自然数を求めるブロックコマンドでも、コマンドではなく引数を指す。

- メッセージ: `範囲を受け取らない引数に範囲を書いています: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0111](adr/0111-argument-words-as-number-literals.md)、[docs/adr/0134](adr/0134-numbers-range-code-is-g02113.md)、[docs/adr/0135](adr/0135-range-words-read-as-range-expressions.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `[number-text 1...3]` のように、一つの数を書く引数に範囲を書いた。
- `@set r = 1...3` の変数 `r` を、数を求める引数に渡した。

### 直し方

範囲ではなく一つの数を書く。

## G02114

評価の前に読むコマンドに展開を書いています

- 重大度: エラー
- 状態: 使用中

### 意味

引数を評価の前に読むコマンドに、`*[式]` か `**[式]` を書いた（[docs/adr/0112](adr/0112-spread-arguments.md)）。
展開の値は式を評価しないと分からないので、評価の前に読むコマンドは展開を受け付けない。
対象は、ファイルの設定を決める `@manifest`、文字スタイルと段落スタイルを定義する `@style-def`、本体の行を保つかどうかを名前で決める `@style` である。
`@manifest` はその引数だけを無視し、`@style-def` は定義の全体を捨て、`@style` は段落スタイルを当てずに本体を出力する（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。
`@import` の展開は、このコードではなく形の誤り（[G03009](#g03009)）である。
位置は展開の引数である。
展開の引数ごとに一つ出し、並びは引数を書いた順である（`@style` も同じ、[docs/adr/0143](adr/0143-style-spread-diagnostic-per-argument.md)）。

- メッセージ: `<コマンド> は評価の前に読むので、*[式] と **[式] を書けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`、`Golem.Eval.File.Inline`）
- ADR: [docs/adr/0112](adr/0112-spread-arguments.md)、[docs/adr/0142](adr/0142-import-arguments-are-not-spread.md)、[docs/adr/0143](adr/0143-style-spread-diagnostic-per-argument.md)

### 主な原因

- `@manifest **[{...}]` のように、設定を式で選ぼうとした。
- `@style *[["note"]]` のように、段落スタイルの名前を式で選ぼうとした。

### 直し方

引数を展開せずに、そのまま書く（`@style note`）。

## G02115

@manifest に引数がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@manifest` にキーワード引数が一つもない（[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)）。
その `@manifest` は無視する。
位置はコマンドの行である。

- メッセージ: `@manifest には key=value を一つ以上書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)

### 主な原因

- 上書きする設定を書き忘れた。

### 直し方

`@manifest paragraph-separator=line` のように、上書きする設定を書くか、`@manifest` の行を消す。

## G02116

値は語か文字列で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

評価の前に読む値に、式かコマンドを書いた（[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
そうした値は式を評価する前に読むので、式を受け取らない。
`@manifest` か `@style-def` の値か位置引数を、語と文字列のほか（`[= ...]` など）で書いたときは、このコードである。
`@style-def` の種類を式で書いたときも、未知の種類（[G02117](#g02117)）ではなくこのコードである。
位置引数の数の誤りになる引数（`@manifest` の位置引数と、`@style-def` の三つめから後の位置引数）は、式で書いても [G02052](#g02052) だけになり、このコードは出さない。
誤りのある `@manifest` の引数はその引数だけを無視し、誤りのある `@style-def` は定義の全体を捨てる。
`@style` の名前付き引数の値を語と文字列のほかで書いたときも、このコードとし、その引数だけを使わない（[root ADR 0467](adr/0467-override-paragraph-style-keys-with-style-arguments.md)）。
次の値を式かコマンドで書いたときも、このコードとする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- `[lang]` と `@lang` の言語のタグ。コマンドの位置引数がその一つだけのときに限り、`[lang]` は散文を区間なしで残し、`@lang` はブロックに言語を付けない。位置はコマンドである。
- 表の `@column-widths` の値。その `@column-widths` を捨てて、すべての列を `auto` として組む。位置はその値である。
- `[note]`、`[endnote]`、`@note` の注の名前。名前の位置引数がその一つだけのときに限る。`[note]` は何も出力せず、`@note` は使われない。位置はコマンドである。
- `[q]` の引用符。引用符の位置引数がその一つだけのときに限る。`[q]` は引用符を置かずに散文だけを組む。位置はコマンドである（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。

ほかの位置は、その引数である。

- メッセージ: `値は語か文字列で書きます`、`lang の言語のタグは語か文字列で書きます`、`@column-widths の値は語か文字列で書きます`、`注の名前は語か文字列で書きます`、`q の引用符は語か文字列で書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.Settings`、`Golem.Eval.File.Inline`、`Golem.Eval.File.Block`）
- ADR: [docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@style-def paragraph a font=[= "x"]` のように、値を式で書いた。
- `[lang [= "en"]: ...]` のように、言語のタグを式で書いた。
- `[note [= "a"]]` のように、注の名前を式で書いた。

### 直し方

値を語か文字列で書く（`font="x"`）。

## G02117

未知のスタイルの種類です

- 重大度: エラー
- 状態: 使用中

### 意味

`@style-def` の種類が `character`、`paragraph`、`regex`、`gradient` のどれでもない（[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)）。
その定義の全体を捨てる。
位置は種類の引数である。

- メッセージ: `未知のスタイルの種類です: <種類>。character、paragraph、regex、gradient のどれかを書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

### 主な原因

- 種類の綴りを誤った。
- 種類を書かずに、名前から書いた。

### 直し方

種類に `character`、`paragraph`、`regex`、`gradient` のどれかを書く。

## G02118

図版のキャプションには段落だけを書けます

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` のキャプション（字下げした本体）を評価した結果に、段落でないブロックがある（[docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)）。
どの出力もキャプションの段落だけを組むので、ほかのブロックは出力から消えてしまう。
段落でないブロックごとに一つ出し、そのブロックをキャプションから除く。
図版は残すので、図版のラベルと図番号は誤りのないときと同じである。
除いたブロックの中の図版は、図番号を取らない。
位置は、その段落でないブロックである。
`@blank-line`（G02093）、`@page-break`（G02059）、`@no-page-break`（G02071）のように、既存のコードが先に拒むブロックには、このコードを重ねない。

- メッセージ: `図版のキャプションには段落だけを書けます: <種類>`。種類は、図版、箇条書き、番号付きリスト、定義リスト、表、コードブロック、見出し、一覧の出力のどれかである
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)

### 主な原因

- 図版のキャプションの中に、別の `@figure` を字下げして書いた。
- キャプションに箇条書き、表、コードブロックを書いた。

### 直し方

キャプションは段落だけで書く。
箇条書きや表は、図版の後の本文に置く。
図版を並べたいときは、`@figure` を字下げせずに続けて書く。

## G02119

シグネチャにないキーワード引数です

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数のコマンドに、そのシグネチャにないキーワード引数を書いた。
式文脈の呼び出しで、`pub fn` のシグネチャにないキーワード引数を書いたときと、組み込みの関数かデータ型の構成子にキーワード引数を書いたときもこのコードとする（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
関数は呼ばない。
位置は、コマンドではそのキーワード引数、式文脈の呼び出しではそのキーワード引数の名前である。

- メッセージ: `シグネチャにないキーワード引数です: <名前>（<コマンド> のキーワード引数: <名前の一覧>）`、`シグネチャにないキーワード引数です: <名前>（<コマンド> はキーワード引数を取りません）`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`、`Golem.Eval.Expr`）。式文脈の呼び出しでは、`<コマンド>` の位置に関数の名前を書く
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)

### 主な原因

- キーワード引数の名前を書き誤った。

### 直し方

メッセージの一覧にある名前を使う。

## G02120

位置引数の数が合いません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数のコマンドか `pub fn` に渡した位置引数の数が、シグネチャと合わない。
可変長引数（`Varargs`）を持つ関数では、可変長引数の前の引数の数より少ないときに出す。
関数は呼ばない。
原稿のコマンドで引数が不足すると、不足した位置引数ごとに一件ずつ、宣言順に報告する。
メッセージの末尾に「<番号> 番目の位置引数がありません」と表示する。
位置引数が多すぎる場合は、原稿のコマンドの呼び出しごとに一件出す。
コマンドの引数の個数に関するエラーは、呼び出しの末尾を指す。
式から `pub fn` を呼んだ場合は呼び出しを指す。

- メッセージ: `位置引数の数が合いません: <関数> は <数> 個の位置引数を取りますが、<数> 個あります`。可変長引数を持つ関数では `位置引数の数が合いません: <関数> は <数> 個以上の位置引数を取りますが、<数> 個あります`
- 段階とモジュール: 原稿のコマンドに引数の展開がなければ静的パス。展開があれば展開後の評価。式からの呼び出しは評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`、`Golem.Eval.Expr`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[Golem ADR 0351](adr/0351-prove-parser-formatter-round-trips.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0565](adr/0565-preserve-missing-positional-argument-diagnostics.md)

### 主な原因

- 引数を書き忘れたか、空白を含む値を `"..."` で囲み忘れて二つの引数にした。

### 直し方

シグネチャの位置引数の数だけ値を書く。

## G02121

値の型が引数の型に写せません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数のコマンドか `pub fn` に渡した値が、引数の型に写せない。
狭い数は広い数に写せるが、逆は写せない（`Int` の値を `Nat` の引数に渡せない）。
語の `true` と `false` は真偽値として写す。
メッセージには、何番目の値か（キーワード引数ならその名前）と、求めた型と、渡した値の型を書く。
関数は呼ばない。
位置は、呼び出しである。
ただし、式文脈の呼び出しのキーワード引数では、その値である（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。

- メッセージ: `引数の型が合いません: <関数> の <番号> 番目の値は <型> を求めますが、<値の型>です`。キーワード引数では `引数の型が合いません: <関数> のキーワード引数 <名前> は <型> を求めますが、<値の型>です`
- 段階とモジュール: 静的パスでは位置と値が確定する語や文字列を検査。式と展開から決まる引数は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`、`Golem.Eval.Expr`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)

### 主な原因

- 数を求める引数に語を書いた。
- 可変長引数の文字列の並びに数を書いた。数を文字列として渡すには `"1"` と書く。

### 直し方

求める型の値を書く。

## G02122

散文スロットの数が合いません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の関数のインラインのコマンドに書いた散文スロットの数が、シグネチャの `Inlines` の引数の数と合わない。
関数は呼ばない。
位置は、呼び出しである。

- メッセージ: `散文スロットの数が合いません: <コマンド> は <数> 個の散文スロットを取りますが、<数> 個あります`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `:` の後ろの散文を書き忘れた。
- `|` で散文スロットを分け過ぎた。

### 直し方

シグネチャの `Inlines` の数だけ散文スロットを書く。

## G02123

本体を受け取らないコマンドに本体があります

- 重大度: エラー
- 状態: 使用中

### 意味

本体を受け取らないブロックコマンドに、本体を書いた。
次の二つの場合に出る。

- 最後の引数が `Blocks` でない `.emet` の関数のブロックコマンドに、字下げした本体を書いた。関数は呼ばない。位置は、呼び出しである（[docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)）。
- 続けて書いたブロックコマンドの最後が出すだけのコマンド（本体を受け取らず、属性でもない `@toc` など）で、その次に `:::` で囲んだブロックを書いた。設定と改ページの仲間を抜いた後にコマンドが残らないまとまりも同じである。囲んだ中は、ふつうのブロックとして順に組む。位置は、まとまりである（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。呼び出しを解いた先の分からない名前は、出すだけのコマンドとして数える（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

- メッセージ: `本体を受け取らない関数のブロックコマンドに本体があります: @<コマンド>`、`本体を受け取らないコマンドに ::: で囲んだ本体があります`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- 次の段落を、本体を受け取らない関数のブロックコマンドの行の下に字下げして書いた。
- 出すだけのコマンドの次の行に `:::` を書いた。

### 直し方

関数のブロックコマンドの本体なら、字下げをやめてコマンドとのあいだに空行を入れるか、関数の最後の引数を `Blocks` にする。
`:::` で囲んだブロックなら、`:::` の二つの行を消し、コマンドとのあいだに空行を入れる。

## G02124

link の引数が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`[link]` の引数が、URL の位置引数の一つだけでない。
URL がない、位置引数が二つ以上ある、キーワード引数を書いた場合である。
ただ一つの URL が文字列でないときは [G02176](#g02176) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
コマンドは実行せず、リンクを作らない。
位置は、コマンドである。

- メッセージ: `link の引数が誤っています`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0182](adr/0182-external-links.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- URL を書き忘れた。
- 表示の文字を、二つ目の位置引数に書いた。

### 直し方

URL を一つだけ、`[link "https://example.com/": 例]` のように書く。
表示の文字は、`:` の後の散文スロットに書く。

## G02125

URL の形が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`[link]` の URL が、RFC 3986 の絶対 URI の形でない。
空白と制御文字を含む、`%` の後に 16 進の数字が二つ続かない、`#` が二つ以上ある、`http` と `https` の URL に `//` とホストがない、ホストが空である、といった場合である。
パス、クエリ、フラグメント、ホストの ASCII でない文字は、RFC 3987 の IRI の文字としてこの検査を通る（ホストの ASCII でない文字は [G02127](#g02127)）。
リンクは作らない。
位置は、コマンドである。
プラグインと `.emet` の関数が返したリンクの URL の誤りは、プラグインでは [G06009](#g06009)、関数では [E06104](#e06104) になる。

- メッセージ: `URL の形が誤っています: <URL>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、golem-doc の `Golem.Doc.Url`）
- ADR: [docs/adr/0182](adr/0182-external-links.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- URL に空白を書いた。
- `https:///a` のように、ホストを書き忘れた。
- `%` を、符号化の印でなく文字として書いた。

### 直し方

空白と `%` は `%20` と `%25` に符号化して書く。
`https://` の後にホストを書く。

## G02126

リンクにできる URL は http と https だけです

- 重大度: エラー
- 状態: 使用中

### 意味

`[link]` の URL の scheme が、`http` と `https` のどちらでもない。
scheme の大文字と小文字は区別しない。
scheme のない URL（`example.com` など）も、これに当たる。
`javascript:` のような URL をリンクにしないためである。
リンクは作らない。
位置は、コマンドである。

- メッセージ: `リンクにできる URL は http と https だけです: <URL>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、golem-doc の `Golem.Doc.Url`）
- ADR: [docs/adr/0182](adr/0182-external-links.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `https://` を書き忘れた。
- `mailto:` や `tel:` の URL をリンクにしようとした。

### 直し方

`https://` から書く。
`mailto:` などの URL は、リンクにせず、文字として書く。

## G02127

URL のホストは ASCII で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[link]` の URL のホストに、ASCII でない文字がある。
国際化ドメイン名は、利用者が Punycode（`xn--` で始まる形）で書く。
パス、クエリ、フラグメントの ASCII でない文字は、この検査に当たらない。
リンクは作らない。
位置は、コマンドである。

- メッセージ: `URL のホストは ASCII で書きます: <URL>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、golem-doc の `Golem.Doc.Url`）
- ADR: [docs/adr/0182](adr/0182-external-links.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `https://例え.jp/` のように、日本語のドメイン名をそのまま書いた。

### 直し方

ホストを Punycode で書く（`https://xn--r8jz45g.jp/`）。

## G02128

リンクの中にリンクになる要素は置けません

- 重大度: エラー
- 状態: 使用中

### 意味

`[link]` の散文スロットの中に、リンク、相互参照（`[ref-number]`、`[ref-title]`、`[ref-page]`）、脚注、傍注、引用を書いた。
どれも HTML では `a` 要素になる要素であり、`a` 要素の中に `a` 要素は置けない。
文字スタイル、色、圏点、ルビの親文字の中に書いたものも数える。
見つけた要素ごとに一つ出す。
リンクは作らない。
位置は、外側の `[link]` である。

- メッセージ: `リンクの中にリンクになる要素は置けません: <要素>`。要素は `link`、`ref-number`、`ref-title`、`ref-page`、`note`、`sidenote`、`cite` のどれかである
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`、golem-doc の `Golem.Doc.Url`）
- ADR: [docs/adr/0182](adr/0182-external-links.md)

### 主な原因

- リンクの文字に脚注を付けた。

### 直し方

脚注、相互参照、引用は、リンクの外に書く。
## G02129

@table の src= は廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`@table` の表のファイルのパスを `src=` で書いた。
このコードは廃止され、`src=` だけなら [G02252](#g02252)、位置引数と併記すれば [G02130](#g02130) だけを出す（[ADR 0343](adr/0343-revise-retire-table-src.md)）。

- メッセージ: `@table の src= は廃止予定です。パスを最初の引数に書きます`
- 段階とモジュール: 評価（golem-eval）
- ADR: [docs/adr/0184](adr/0184-table-positional-path.md)

### 主な原因

- v0.1.0-rc3 までの書き方に合わせて、`src=` でパスを書いた。

### 直し方

パスを最初の引数に書く。
ほかの引数はそのままでよい。

書き換える前：

```
@table src=data/sizes.tsv align=left,right,right
```

書き換えた後：

```
@table data/sizes.tsv align=left,right,right
```

## G02130

@table にはファイルのパスを一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` に表のファイルのパスを二つ以上書いた。
位置引数のパスが二つ以上あるときと、位置引数のパスと `src=` の両方があるときである。
どちらのパスが正しいかは処理系には分からないので、表を組まない。
`src=` を併記した場合も、このコードだけを出す（[ADR 0343](adr/0343-revise-retire-table-src.md)）。
位置はコマンドの行である。

- メッセージ: `@table にはファイルのパスを一つ書きます`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Table`）
- ADR: [docs/adr/0184](adr/0184-table-positional-path.md)（定めた）、[ADR 0343](adr/0343-revise-retire-table-src.md)（`src=` との併記をこのコードだけにした）、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- 最初の引数にパスを書き足したが、前からある `src=` を消し忘れた。
- 二つの表を一つの `@table` に書いた。

### 直し方

組みたい表のファイルのパスを一つだけ、最初の引数に書く。
二つの表を組むときは、`@table` を二つ書く。

## G02131

lang には言語のタグを一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンド `[lang]` かブロックコマンド `@lang` の引数が、言語のタグ一つではない。
位置引数は、語か文字列で書いた言語のタグちょうど一つである。
位置引数がない、二つ以上ある、キーワード引数がある、のどれかである。
ただ一つの位置引数を式やコマンドで書いたときは [G02116](#g02116) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`[lang]` は散文を区間なしで残し、`@lang` はブロックに言語を付けない。
位置はコマンドである。

- メッセージ: `lang には言語のタグを一つ書きます`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [docs/adr/0187](adr/0187-inline-language-switch.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[lang: ...]` のように、タグを書き忘れた。
- `[lang en fr: ...]` のように、二つの言語を書いた。

### 直し方

言語のタグを一つ書く（`[lang en: ...]`、`@lang fr`）。
二つの言語の部分は、`[lang]` を二つに分けて書く。

## G02132

言語のタグの形が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`[lang]` か `@lang` に書いた言語のタグが、BCP 47（RFC 5646）の形ではない。
検査するのは形だけで、IANA の登録簿に載っているかは調べない。
`[lang]` は散文を区間なしで残し、`@lang` はブロックに言語を付けない。
位置はコマンドである。

- メッセージ: `言語のタグの形が誤っています: <タグ>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0187](adr/0187-inline-language-switch.md)

### 主な原因

- `e_n` のように、区切りに `-` でない文字を使った。
- `en-` のように、タグが `-` で終わる。
- `123` のように、言語の副タグが英字ではない。

### 直し方

`ja`、`en-US`、`zh-Hant-TW` のように、BCP 47 の形で書く。

## G02133

図版の width が読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `width` が、寸法としても行長の割合としても読めない。
値が 0 の `width` は [G02177](#g02177) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
回り込ませる図版も、回り込ませない図版も、回した図版（`rotate=true`）も対象である。
図版は置かない。
位置は `width` の引数で、プラグインが作った図版ではコマンドの呼び出しである。
評価で報告するので、PDF、HTML、EPUB、プレーンテキストのどれを組んでも、`golem check` でも出る。
dev と prod の両方でエラーである。

- メッセージ: `図版の width が読めません。寸法（10zw、50mm など）か行長の割合（50% など）で書きます: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0190](adr/0190-non-wrapping-figure-width.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 単位を書いていない（`width=50`）か、`mm`、`pt`、`Q`、`H`、`in`、`zw`、`%` のほかの単位（`em` など）を書いた。
- 負の値（`width=-3zw`）を書いた。

### 直し方

`width` を、`12zw`、`40mm` のような寸法か、`50%` のような行長の割合で書く。
割合は、回り込ませない図版と回り込ませる図版では段の行長、回した図版では枠の行長に対する割合である。

## G02134

キャプションのないコードブロックと表への @nonumber は要りません

- 重大度: エラー
- 状態: 使用中

### 意味

キャプション（`@caption`）のないコードブロック（```` ``` ```` か `@listing`）か表（`|` の表か `@table`）に `@nonumber` を付けた。
リスト番号と表番号を持つのはキャプションのあるコードブロックと表だけなので、キャプションのないものには、振らないでおく番号がない（表は [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
`@caption` と `@nonumber` のどちらを先に書いても同じく、そのブロックの属性をすべて当てた後で判定する。
コードブロックと表は、`@nonumber` がないものとして組む。
位置は `@nonumber` の行である。

- メッセージ: `キャプションのないコードブロックは番号を持たないので、@nonumber は要りません`、`キャプションのない表は番号を持たないので、@nonumber は要りません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)（表）

### 主な原因

- キャプションを付けるつもりで、`@caption` を書き忘れた。
- 番号のない図版にならって、キャプションのないコードブロックか表にも `@nonumber` を書いた。

### 直し方

キャプションを付けるなら `@caption` を書く。
キャプションが要らないなら `@nonumber` を消す。

## G02135

@column-widths の値が読めません

- 重大度: エラー
- 状態: 使用中

### 意味

表の `@column-widths` の値が、`auto`、寸法（`mm`、`pt`、`Q`、`H`、`in`、`zw`）、割合（`%`）のどれとしても読めない（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
0 の幅は [G02177](#g02177)、式かコマンドで書いた値は [G02116](#g02116) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
数の書き方は図版の `width` と同じである。
読めない値ごとに一つ報告し、その `@column-widths` を捨てて、すべての列を `auto` として組む。
位置は読めない引数の全体である。

- メッセージ: `@column-widths の値が読めません。auto、寸法（10zw、30mm など）、割合（50% など）で書きます: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 単位を書かなかったか、知らない単位を書いた。

### 直し方

値を `auto`、`10zw` や `30mm` のような寸法、`25%` のような割合で書く。

## G02136

@column-widths の値の数が表の列の数と違います

- 重大度: エラー
- 状態: 使用中

### 意味

表の `@column-widths` の値の数が、一つでも表の列の数でもない（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
値を一つだけ書けばすべての列に当て、二つ以上書くときは列の数と同じ数を書く。
`@column-widths` を捨てて、すべての列を `auto` として組む。
位置は `@column-widths` の行である。

- メッセージ: `@column-widths の値の数が表の列の数と違います。値を一つか列の数（<列の数>）だけ書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)

### 主な原因

- 列を足すか除いたのに、`@column-widths` を直さなかった。

### 直し方

値を一つにするか、列の数と同じ数にする。
幅を決めない列は `auto` と書く。
## G02137

定義されていない注の名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`[note 名前]` の名前の `@note` が、同じファイルにない（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
注の名前はファイルごとに閉じている。
`[note 名前]` は何も出力しない。
位置は `[note 名前]` である。

- メッセージ: `定義されていない注の名前です: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)

### 主な原因

- `@note` の名前と `[note]` の名前の綴りが違う。
- `@note` を別のファイルに書いた。
- `@note` を書き忘れた。

### 直し方

同じファイルに `@note 名前` を書くか、`[note]` の名前を `@note` の名前に合わせる。

## G02138

使われない注の本文です

- 重大度: エラー
- 状態: 使用中

### 意味

`@note 名前` を指す `[note 名前]` が、同じファイルにない（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
原稿に書いた本文がどの出力にも出ないことを黙って許さないため、エラーとする。
位置は `@note` の行である。

- メッセージ: `使われない注の本文です: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)

### 主な原因

- 本文の `[note 名前]` を消したが、`@note` を残した。
- `[note]` の名前の綴りが違う。

### 直し方

本文に `[note 名前]` を書くか、`@note` を消す。
書きかけの本文を残すときは、コメント（`%`）にする。

## G02139

一つの注の本文を二つ以上の [note] が指しています

- 重大度: エラー
- 状態: 使用中

### 意味

一つの `@note` を、二つ以上の `[note 名前]` が指している（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
一つの本文には一つの印だけを付けられる。
二つめ以降の `[note]` ごとに報告し、二つめ以降は何も出力しない。

- メッセージ: `一つの注の本文を二つ以上の [note] が指しています: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)

### 主な原因

- 同じ注を二か所から参照しようとした。
- 別の注に付けるつもりの名前を写し間違えた。

### 直し方

二つめ以降の `[note]` に別の名前を付けて `@note` を書くか、`[note]` を消す。

## G02140

同じ名前の注の本文を二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

同じファイルに、同じ名前の `@note` が二つ以上ある（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
二つめ以降の `@note` ごとに報告し、最初の `@note` を使う。

- メッセージ: `同じ名前の注の本文を二度書いています: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)

### 主な原因

- `@note` を写して名前を変え忘れた。

### 直し方

二つめ以降の `@note` に別の名前を付けるか、消す。

## G02141

注の本文には段落だけを書けます

- 重大度: エラー
- 状態: 使用中

### 意味

`@note` か `@endnote` の本体に、段落でないブロック（リスト、表、コード、図版、`@note` など）がある（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
そのブロックごとに報告し、そのブロックを除く。
改ページ、改ページの制御、`@blank-line`、区切りも、段落の前に置いて同じまとまりにしたものを含め、一つごとに報告して除く（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
除いた結果として段落が一つも残らなければ、その名前を指す `[note]` は何も出力しない。
このとき、本体がないこと（[G02143](#g02143)）は報告しない。

- メッセージ: `注の本文には段落だけを書けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)

### 主な原因

- `@note` の本体に箇条書きやコードブロックを書いた。
- `@note` の本体の中に別の `@note` を書いた。
- `@note` か `@endnote` の本体に、`@page-break` や `@separator` を書いた。

### 直し方

注の本文を段落だけで書く。
リストやコードは本文に置き、注から参照する。

## G02142

注の名前を一つの語で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[note]` か `@note` に、名前を一つの語で書かなかった（名前がない、二つある）（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
名前は英小文字、数字、`-`、`_` で書く。
名前に使えない字を含めたときは [G02178](#g02178)、名前を式で書いたときは [G02116](#g02116) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`[note]` は何も出力せず、`@note` は使われない。
名前の欠けと未定義（[G02137](#g02137)）は直し方が違うので、コードを分ける。

- メッセージ: `注の名前を一つの語で書きます。名前は英小文字、数字、-、_ で書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[note]` や `@note` に名前を書き忘れた。
- 名前を二つ書いた。

### 直し方

名前を英小文字、数字、`-`、`_` の一つの語で書く。
一つの段落の注は、`[note: 本文]` と書く。

## G02143

@note に本文がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@note 名前` に、字下げした本体がない（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
本体の段落でないブロックを除いた結果として段落が残らないときは、このコードを出さない（原因は [G02141](#g02141) だけである）。
その名前を指す `[note]` は何も出力しない。

- メッセージ: `@note に本文がありません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)

### 主な原因

- `@note` の次の行を字下げしなかった。
- 本文を書き忘れた。

### 直し方

`@note` の次の行から、本文を字下げして書く。

## G02144

range は begin か end です

- 重大度: エラー
- 状態: 使用中

### 意味

`[index]` の `range` の値が、`begin` でも `end` でもない（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
`range=begin` は索引の範囲の始め、`range=end` は終わりの印である。
印は出力に何も置かない。

- メッセージ: `range は begin か end です: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- `range=start` や `range=from` のように、ほかの語を書いた。
- `range=""` のように、空の値を書いた。

### 直し方

範囲の始めの印に `range=begin`、終わりの印に `range=end` を書く。
一つのページの印には `range` を書かない。

## G02145

一つの索引の印に see と range は書けません

- 重大度: エラー
- 状態: 使用中

### 意味

一つの `[index]` に、`see` と `range` の両方を書いた（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
`see` の印は項目のページを作らないので、範囲の端にならない。
印は出力に何も置かない。

- メッセージ: `一つの索引の印に see と range は書けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 範囲の始めの印に、参照も書こうとした。

### 直し方

参照と範囲を、別の `[index]` に分けて書く。

## G02146

see の参照先の語が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`[index]` の `see-sub` を `see` なしで書いたか、`see` か `see-sub` の参照先の語が空か地の文でない（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
印は出力に何も置かない。

- メッセージ: `see-sub は see と一緒に書きます`、`see と see-sub の参照先の語は、空でない地の文です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)

### 主な原因

- 副項目を指す `see-sub` を書き、主項目の `see` を書き忘れた。
- `see=""` のように、空の値を書いた。

### 直し方

参照先の主項目の語を `see` に書き、副項目を指すときは `see-sub` にその語を書く（`see=組版 see-sub=和文組版`）。

## G02147

一つの引用に同じキーを二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

一つの `[cite ...]` に、同じキーを二度以上書いた（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
二度めからの一つごとに報告し、引用は出力に何も置かない。

- メッセージ: `一つの引用に同じキーを二度書いています: <キー>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)

### 主な原因

- キーを写して、消し忘れた。
- `*[式]` で展開した配列に、書いたキーと同じキーがあった。

### 直し方

二度めのキーを消す。

## G02148

page には頁の数、範囲、文字列を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[cite ...]` の `page` の値が、頁として読めない（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
頁は、0 以上の整数（`page=5`）、0 以上の端を持つ範囲（`page=5...7`）、空でない文字列（`page=xii`、`page="5f."`）である。
空の文字列、真偽値、`nil`、配列、連想配列はこのコードになり、引用は出力に何も置かない。
負の数と負の端を持つ範囲は [G02103](#g02103)、整数でない数は [G02104](#g02104) であり、このコードではない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
ライブラリ API `validateCitationLocatorValue` でも同じ値を検査し、その値の位置で報告する。

- メッセージ: `page には頁の数、範囲、文字列を書きます: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `page=""` のように空の文字列を書いた。
- `[= ...]` の式の値が、数でも範囲でも文字列でもなかった。

### 直し方

頁を、`5`、`5...7`、`xii` のように書く。

## G02149

page は文献を一つだけ引く cite に書きます

- 重大度: エラー
- 状態: 使用中

### 意味

キーを二つ以上書いた `[cite ...]` に、`page` を書いた（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
どのキーの頁かを記法から決められないので、引用は出力に何も置かない。

- メッセージ: `page は文献を一つだけ引く cite に書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)

### 主な原因

- 複数の文献を引く `[cite a b]` に、頁を書いた。

### 直し方

文献ごとに頁が要るときは、`[cite a page=5][cite b page=7]` のように、文献ごとに `[cite]` を分ける。

## G02150

cite のキーは名前か文字列で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[cite ...]` の位置引数が、キーとして読めない（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
キーは名前（`knuth1981`）か文字列（`"knuth1981"`）で書き、`[= ...]` で書くときは値が文字列でなければならない。
数、真偽値、配列などの値はこのコードになり、引用は出力に何も置かない。

- メッセージ: `cite のキーは名前か文字列で書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)

### 主な原因

- `[cite [= 1]]` のように、文字列でない値をキーに書いた。

### 直し方

キーを名前か文字列で書く。
配列のキーをまとめて書くときは、`*[式]` で展開する。

## G02151

cite には書誌データのキーを書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[cite]` にキーを一つも書かなかった（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
引用は出力に何も置かない。

- メッセージ: `cite には書誌データのキーを書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)

### 主な原因

- `[cite]` や `[cite page=5]` のように、キーを書き忘れた。

### 直し方

引く文献のキーを書く。
## G02152

[shy] は引数を取りません

- 重大度: エラー
- 状態: 使用中

### 意味

ソフトハイフンのコマンド `[shy]` に、位置引数かキーワード引数を書いた。
`[shy]` は引数を取らず、U+00AD（ソフトハイフン）の一字になる。
誤りのある `[shy]` は何も出力しない。
散文スロットを書いたときは、このコードではなく [G02038](#g02038) になる。
位置は `[shy]` のコマンドである。

- メッセージ: `shy は引数を取りません。[shy] とだけ書きます`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- 分ける位置を引数で指定できると考えて、`[shy 3]` のように書いた。

### 直し方

語を分けてよい位置に `[shy]` だけを書く（`in[shy]com[shy]pre`）。

## G02153

@hyphenation-exceptions にはキーワード引数を書けません

- 重大度: エラー
- 状態: 使用中

### 意味

ファイルの設定の `@hyphenation-exceptions` に、キーワード引数を書いた。
`@hyphenation-exceptions` は、言語のタグと例外の語を位置引数だけで取る。
キーワード引数は捨て、ほかの引数はそのまま読む。
位置は、キーワード引数のそれぞれである。

- メッセージ: `@hyphenation-exceptions にはキーワード引数を書けません。言語のタグと語だけを書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- `@hyphenation-exceptions lang=en ta-ble` のように、言語をキーワードで書いた。

### 直し方

`@hyphenation-exceptions en ta-ble` のように、言語のタグを最初の位置引数に書く。

## G02154

表の行のセルの数が見出しと違います

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` で読む CSV または TSV の最初のデータ行のセルの数が見出しの行と違う。
表は作らない。
位置は最初に列数が違うレコードの全体である。
CSV では引用符の中の改行をまたぐ。

- メッセージ: `CSV の行のセルの数が見出しの行と違います（見出しの行は <m>、この行は <n>）`、`TSV の行のセルの数が見出しの行と違います（見出しの行は <m>、この行は <n>）`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [ADR 0328](adr/0328-table-file-shape-diagnostics.md)

### 主な原因

- データ行の区切りの数が見出しの行と違う。
- TSV の途中に空の行がある。
- CSV のセルの中のカンマを `"` で囲んでいない。

### 直し方

各行のセルの数を見出しの行にそろえる。
TSV の途中の空の行は消す。

## G02155

@set の @ のお知らせは廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

原稿の変数を `@set 名前 = 式` で宣言した。
このコードは廃止され、出さない（[ADR 0391](adr/0391-keep-the-at-sign-on-variable-declarations.md)）。
`@set 名前 = 式` は、原稿の変数を宣言する書き方である。
`silence-notices` にこのコードを書くと [G03024](#g03024) になる。

- メッセージ: `@set の @ は廃止予定です。set で変数を宣言します`
- 段階とモジュール: 評価（golem-eval）
- ADR: [ADR 0336](adr/0336-unprefixed-variable-declarations.md)、[ADR 0391](adr/0391-keep-the-at-sign-on-variable-declarations.md)

### 主な原因

- `silence-notices` に、開発中の版で出していたこのコードを書いている。

### 直し方

`silence-notices` から G02155 を消す。
`@set 名前 = 式` の宣言は、そのままでよい。

## G02156

@no-page-break の行数が数ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@no-page-break` の位置引数が数ではない。

- メッセージ: `@no-page-break の行数には 0 以上の整数を書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [Golem ADR 0376](adr/0376-no-page-break-lines.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `@no-page-break x` のように、行数に名前を書いた。

### 直し方

`@no-page-break 3` のように 0 以上の整数を書く。

## G02157

ルビの個別指定が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`[ruby]` のキー、側、かける側、配置、読みの寸法が許された値ではない。
`side` は `before` か `after` であり、`side=both` もこのエラーになる（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
反対側の読みは `other=` に書く。

- メッセージ: `ruby の未知の指定です: キー`、`ruby の side の値が不正です: 値` など、指定した欄と値に応じた説明
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [Golem ADR 0379](adr/0379-extended-ruby-placement.md)、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)

### 主な原因

- `side=left` や `overhang-side=left` と書いた。
- 旧記法の `side=both` を書いた。
- `size=0pt` のように、正でない寸法を書いた。
- 未定義のキーや配置を書いた。

### 直し方

`side` には `before` か `after` を書き、反対側の読みは `other=` に書く（`[ruby とうきょう other=Tokyo: 東京]`）。
`overhang-side` には `none`、`start`、`end`、`both` を書く。
`align` には `start`、`center`、`1-2-1`、`0-1-0` を書く。
`size` には `6pt` や `0.75zw` のような正の寸法を書く。

## G02158

@separator の名前または本体が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`@separator` には区切りスタイルの名前を位置引数として一つだけ書く。
本体とほかの引数は書けない。
位置はその命令である（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。

- メッセージ: `@separator には名前を一つ書き、本体は付けません`
- 段階とモジュール: 静的パス。展開して決まる名前は評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

名前を省くか、余分な引数か本体を付けた。

### 直し方

`@separator 名前` と書く。

## G02159

区切りを入れ子に置けません

- 重大度: エラー
- 状態: 使用中

### 意味

`---` と `@separator` は文書の最上位にだけ置く。
位置は区切りを置いた命令または行である（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。
`@style`、`@lang`、`.emet` のブロック関数、プラグインのブロックコマンドの本体に書いた区切りは、結果の同じ位置に残り、その位置が最上位でないときにこのコードになる（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
`@frame`、`@note`、`@endnote` の本体に書いた区切りは、このコードではなく、それぞれ [G02256](#g02256) と [G02141](#g02141) である。

- メッセージ: `区切りは文書の最上位にだけ置けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)

### 主な原因

リストの項目、説明、キャプションなどに区切りを書いた。

### 直し方

区切りを文書の最上位へ移す。

## G02160

.gm の変数の取り込みの名前空間は関数とコマンドを持ちません

- 重大度: エラー
- 状態: 使用中

### 意味

`.gm` を変数として取り込んだ名前空間を通して、関数かコマンドを呼んだ（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`.gm` の変数の取り込みの名前空間は変数だけを持ち、関数もインラインのコマンドもブロックコマンドも持たない。
式の関数の呼び出し（`[= ns.f 1]`）、インラインのコマンド（`[ns.x]`）、ブロックコマンド（`@ns.x`）のどれでも、このコードになる。
名前空間が無いときは、式では [G02002](#g02002)、コマンドでは [G02009](#g02009) か [G02022](#g02022) である。
プラグインの読み込みか検査に誤りがあるときは、コマンドのこの誤りを [G02282](#g02282) とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
位置は、式では呼び出しの式、コマンドではコマンドの名前である。

- メッセージ: `名前空間 <名前空間> は .gm の変数の取り込みで、関数を持ちません: <名前空間>.<名前>`、`名前空間 <名前空間> は .gm の変数の取り込みで、コマンドを持ちません: <名前>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.Expr`、`Golem.Eval.File.Functions`、`Golem.Eval.File.Block`）
- ADR: [root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 関数を持つ `.emet` の代わりに、変数を持つ `.gm` を取り込んだ。
- 同じ名前空間の名前を、`.gm` の取り込みと `.emet` の取り込みの両方に使うつもりだった。

### 直し方

関数とコマンドは、`.emet` を取り込んだ名前空間を通して呼ぶ。
`.gm` の取り込みの名前空間は、`[= ns.x]` のように変数の参照にだけ使う。

## G02161

スタイルかスウォッチの名前を一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

スタイルかスウォッチの名前を取るコマンドに、名前を語で一つ書かなかった（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
対象は、スウォッチの名前を取る `[color ...]`、文字スタイルの名前を取る `[style ...]`、段落スタイルの名前を取る `@style`、線のスタイルの名前を取る `@path` の前の `@style` である。
名前がない場合、二つ以上ある場合、名前の代わりに値がシンボルでない `[= ...]` かコマンドを書いた場合が当たる。
`@style line-pitch="16pt"` のように、名前付き引数だけを書いて名前を書かなかった場合も、このコードである（[root ADR 0467](adr/0467-override-paragraph-style-keys-with-style-arguments.md)）。
`@path` の前の `@style` の誤りでは、そのパスは置くが、線を描かない（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。
名前が定義されていないときは、[G02017](#g02017)（スウォッチ）、[G02018](#g02018)（文字スタイル）、[G02047](#g02047)（段落スタイル）である。
位置はコマンドである。

- メッセージ: `color にはスウォッチの名前を一つ書きます`、`style には文字スタイルの名前を一つ書きます`、`@style には段落スタイルの名前を一つ書きます`、`@path に当てる @style には線のスタイルの名前を一つ書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[color accent red: 文]` のように、名前を二つ書いた。
- 名前を書き忘れた。名前付き引数だけを書いた。
- 名前を `[= ...]` の式で書いた。

### 直し方

名前を語で一つだけ書く（`[color accent: 文]`、`@style body`）。
名前付き引数を書くときは、名前の位置引数と一緒に書く。

## G02162

number-text の style の値が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`[number-text ...]` の `style` の値が、`kanji`、`kanji-digits`、`tcy` のどれでもない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
コマンドは何も出力しない。
数の値も誤っていれば、[G02019](#g02019) もあわせて出す。
数を一つ書いていないときは、[G02019](#g02019) だけを出す。
位置はコマンドである。

- メッセージ: `style は kanji、kanji-digits、tcy のいずれかです: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `style` の値の綴りを誤った（`style=kanj` など）。

### 直し方

`style` に `kanji`、`kanji-digits`、`tcy` のどれかを書く。

## G02163

索引の語と読みは空にできません

- 重大度: エラー
- 状態: 使用中

### 意味

`[index]` の主項目か副項目の語か読みが空か、読みが地の文でない（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
印は出力に何も置かない。
`sub` と `sub-reading` の片方だけを書いたときは [G02042](#g02042) であり、そちらを先に調べる。
位置はコマンドである。

- メッセージ: `索引の語と読みは空にできません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md)、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `reading=""` のように、空の読みを書いた。
- `sub=""` のように、空の副項目を書いた。

### 直し方

語と読みには、空でない地の文を書く。

## G02164

manifest.toml のキーはファイルの中で上書きできません

- 重大度: エラー
- 状態: 使用中

### 意味

`@manifest` のキーが、`manifest.toml` にあるが、ファイルの中で上書きできる `[source]` のキーでない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`manifest.toml` のキーは、表の中のキーも含めた、すべてのキーの末尾の名前である。
`@manifest` は `key=value` の平らな形で書くので、`[targets.pdf]` の `isbn` のような表の中のキーも、書き手には `manifest.toml` のキーに見えるためである。
`manifest.toml` のどのキーでもないキーは [G02050](#g02050) であり、このコードではない。
そのキーは無視し、同じ `@manifest` のほかのキーの上書きは適用する。
位置はそのキーと値（`key=value`）である。

- メッセージ: `manifest.toml のキーはファイルの中で上書きできません: <キー>。上書きできるのは paragraph-separator です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0014](adr/0014-in-file-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 書名や出力ターゲットのように、本の全体で一つの値を `@manifest` で変えようとした。

### 直し方

本の全体の設定は `manifest.toml` に書き、`@manifest` からそのキーを消す。
ファイルの中で変えられるのは `[source]` のキー（`paragraph-separator`）だけである。

## G02165

引数の数が違います

- 重大度: エラー
- 状態: 使用中

### 意味

引数を一つまでか一つだけ取る次のコマンドに、引数を違う数だけ書いたか、キーワード引数を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
コマンドと、数える引数は次のとおりである。

- `[aki]`: 量。一つだけ書く。
- `@page-break`: `recto` か `verso`。一つまで書く。
- `@need-lines`: 行数。一つだけ書く。
- `@page-lines`: `+1` や `-1` のような行数。一つだけ書く。
- `@blank-line`: 行数。一つまで書く。

メッセージは、何を数えるかを書く。
誤ったコマンドは捨て、`[aki]` は何も置かず、ブロックコマンドは改ページ、ページの行数、行アキを変えない。
位置はコマンドである。
`@page-break`、`@need-lines`、`@page-lines` に本体も書いていれば、[G02097](#g02097) も出る。
`@blank-line` に本体を書いたときは、このコードを出さず、[G02097](#g02097) だけを出す。
引数の値の誤りは、[G02055](#g02055)、[G02058](#g02058)、[G02070](#g02070)、[G02099](#g02099)、[G02092](#g02092) である。

- メッセージ: `aki に書く量の数が違います。量を一つだけ書き、キーワード引数は書きません`、`@page-break に書く引数の数が違います。recto か verso を一つまで書きます`、`@need-lines に書く引数の数が違います。行数を一つだけ書きます`、`@page-lines に書く引数の数が違います。+1 や -1 のような行数を一つだけ書きます`、`@blank-line に書く引数の数が違います。行数を一つまで書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`）
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)、[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)、[docs/adr/0046](adr/0046-blank-line-command.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[aki 二分 四分]` や `@page-break recto verso` のように、引数を二つ以上書いた。
- `[aki]` や `@need-lines` のように、要る引数を書かなかった。
- `@blank-line lines=2` のように、キーワード引数で書いた。

### 直し方

メッセージの示す数だけ、位置引数で書く（`[aki 四分]`、`@page-break recto`、`@need-lines 5`、`@page-lines +1`、`@blank-line 2`）。

## G02166

コードブロックのキーの値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

コードブロックの開始の行か `@listing` に書いたキーの値が、そのキーの値として読めない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`numbers` の値は `true`、`false`、自然数のどれかであり、`-` で区切った範囲（`5-5`）はこのコードになる。
`diff` と `callouts` の値は `true` か `false` である。
`numbers` の負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104)、式の評価の上限を超える数は [G02086](#g02086) である（[docs/adr/0102](adr/0102-natural-number-type.md)）。
`...` の範囲（`5...5`、`[= 1...3]`）は、範囲を受け取らない引数の範囲として [G02113](#g02113) になる（[docs/adr/0111](adr/0111-argument-words-as-number-literals.md)）。
`file`、`diff`、`callouts`、`lang` の値を式で書き、値が範囲になるか式に誤りがあるときは、[G02113](#g02113) か式の誤りのコードだけを出し、このコードを重ねない。
書けないキーは [G02069](#g02069) である。
位置は、その引数である。

- メッセージ: `<キー> の値が正しくありません: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Code`）
- ADR: [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[docs/adr/0134](adr/0134-numbers-range-code-is-g02113.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `numbers` に `-` で区切った範囲か数でない語を書いた。
- `diff` と `callouts` に `true` と `false` のほかの値を書いた。

### 直し方

`numbers` には `true`、`false`、行番号の始めの数を、`diff` と `callouts` には `true` か `false` を書く。

## G02167

highlight の行がコードにありません

- 重大度: エラー
- 状態: 使用中

### 意味

`highlight` の行番号が、そのコードブロックにない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
行番号は、そのコードブロックの数え方（`numbers` の値か `@listing` の `lines` の最初の行から数え、`diff=true` の削除した行は数えない）で数える。
範囲ごとに、コードにない最初の番号を一つ報告する。
`highlight` の値の形の誤りと逆順の範囲は、[G02105](#g02105)、[G02106](#g02106)、[G02110](#g02110) である。
位置は `highlight` の引数である。

- メッセージ: `highlight の行 <番号> はこのコードにありません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Code`）
- ADR: [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- コードの行の外の番号を書いた。`@listing` の `lines=20...48` のコードの行番号は 20 から始まる。
- 削除した行（`-` の行）の番号を書いた。

### 直し方

コードブロックの数え方で、コードにある行の番号を書く。

## G02168

diff の行の始めが誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`diff=true` のコードの行が、`+`、`-`、空白のどれでも始まらない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
誤った行ごとに一つ報告し、その行は変わらない行として組む。
位置は誤った行で、`@listing` ではそのコマンドである。

- メッセージ: `diff=true のコードの行は +、-、空白のどれかで始めます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Code`）
- ADR: [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `diff=true` のコードに、差分の印のない行を書いた。

### 直し方

差分のコードの変わらない行は、行頭に空白を一つ置く。

## G02169

注釈の印の番号が範囲の外です

- 重大度: エラー
- 状態: 使用中

### 意味

`callouts=true` のコードの行末の注釈の印 `<N>` の番号が、1 から 50 まで（丸数字が Unicode にある範囲）にない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は誤った行で、`@listing` ではそのコマンドである。

- メッセージ: `注釈の印の番号は 1 から 50 までです: <番号>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Code`）
- ADR: [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 注釈の印に 0 か 51 以上の番号を書いた。
- `<数>` で終わるコードを、`callouts=true` で書いた。

### 直し方

注釈の印が 50 を超えるときは、コードブロックを分ける。
`<数>` で終わるコードは、`callouts=true` を外す。

## G02170

@caption に本文がありません

- 重大度: エラー
- 状態: 使用中

### 意味

コードブロックか表に付けた `@caption` に、本文を書かなかった（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は `@caption` の行である。

- メッセージ: `@caption には本文を書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@caption` の後に本文を書かなかった。

### 直し方

`@caption` の後にキャプションの本文を書くか、`@caption` を消す。

## G02171

page は PDF の図版にだけ書けます

- 重大度: エラー
- 状態: 使用中

### 意味

PDF でない図版（PNG、JPEG、SVG）か、レイアウト図版に、`page` を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`page` は、PDF の図版の何ページ目を置くかを表すので、ほかの図版には書けない。
PDF の図版の `page` の値の誤りは [G02075](#g02075) である。
位置は、画像ファイルを置く場合は `@figure` のブロック、レイアウト図版を置く場合は引数である。

- メッセージ: `page は PDF の図版にだけ書けます: <値>`、`レイアウト図版には page を指定できません`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)、[root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- PNG、JPEG、SVG の図版に `page` を書いた。
- レイアウト図版に `page` を書いた。

### 直し方

その図版から `page` を消す。

## G02172

align の値の数が表の列の数と違います

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` の `align` の値の数が、表の列の数と違う（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
値の数の検査は、表のファイルを読んで見出しの行を得た後に行う。
表は作らない。
位置は `align` の引数の全体である。
`align` の値の誤りは [G02081](#g02081) である。

- メッセージ: `align の値の数が表の列の数と違います（列は <m>、align は <n>）`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Table`）
- ADR: [golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 表に列を足したが、`align` に値を足していない。

### 直し方

`align` の値を、左の列から順に列の数だけ書く。

## G02173

小数の桁数が多すぎます

- 重大度: エラー
- 状態: 使用中

### 意味

`round` か `fixed` の小数の桁数（二つめの引数）に、1000 を超える数を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
丸めた値を作る前に止めるので、大きな桁数で評価が終わらなくなることはない。
桁数の負の数は [G02103](#g02103)、整数でない数は [G02104](#g02104) である。
位置はその呼び出しの式である。

- メッセージ: `小数の桁数が多すぎます（1000 桁までです）`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`）
- ADR: [docs/adr/0035](adr/0035-security-hardening.md)、[docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `round` か `fixed` の二つめの引数に、大きな桁数を書いた。

### 直し方

桁数を 1000 以下にする。

## G02174

@channel にはチャネルの名前を一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@channel` に、チャネルの名前を一つだけ書いていない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
名前がない場合と、二つ以上ある場合が当たる。
プラグインによらない誤りなので、プラグインの読み込みに誤りがあっても、このコードを出す。
名前を一つ書いたが、どのプラグインも宣言していないときは [G02090](#g02090) である。
位置は `@channel` のブロックコマンドである。

- メッセージ: `@channel にはチャネルの名前を一つ書きます`
- 段階とモジュール: 静的パス、評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@channel` にチャネルの名前を書き忘れた。
- 二つのチャネルの名前を書いた。

### 直し方

チャネルの名前を一つ書く。
二つのチャネルに出す内容は、`@channel` を二つに分けて書く。

## G02175

範囲の端の値が数ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

式の評価で、範囲の端の値が数でない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`[= "a"...3]` や `[= true...3]` のように、端の式が文字列や真偽値の値になる範囲が当たる。
`@listing` の `lines` を式で書いた範囲（`lines=[= "a"...3]`）も同じである。
端がない範囲と、端が数として読めない範囲は [G02110](#g02110) である。
位置はその範囲の式である。

- メッセージ: `範囲の端の値が数ではありません: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Expr`、`Golem.Eval.Analysis`、`Golem.Eval.File.Inline`）
- ADR: [docs/adr/0113](adr/0113-closed-range-literal.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 範囲の端に、文字列や真偽値の値になる式を書いた。

### 直し方

範囲の両端に、数の値になる式を書く（`[= 1...n]`）。

## G02176

link の URL は文字列で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[link]` のただ一つの位置引数の URL が、文字列でない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
URL は、文字列リテラル（`"..."`）か、文字列を値に持つ式文脈（`[= ...]`）で書く。
語や数は文字列ではない。
コマンドは実行せず、リンクを作らない。
URL がない場合、位置引数が二つ以上ある場合、キーワード引数を書いた場合は [G02124](#g02124) である。
位置は、コマンドである。

- メッセージ: `link の URL は文字列で書きます`。URL の位置引数が語で、散文スロットが `//` で始まるときは `link の URL は文字列で書きます。URL は "https://..." のように引用符で囲みます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [docs/adr/0182](adr/0182-external-links.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[link https://example.com/: 例]` のように、URL を引用符で囲まずに書いた。命令文脈の `:` は散文スロットの始まりなので、位置引数は語 `https` だけになる。

### 直し方

URL を引用符で囲み、`[link "https://example.com/": 例]` と書く。

## G02177

幅が 0 です

- 重大度: エラー
- 状態: 使用中

### 意味

図版の `width` か、表の `@column-widths` の幅が 0 である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`0zw`、`0%`、`0mm` のように、寸法か割合としては読めるが値が 0 の幅が当たる。
図版は置かない。
`@column-widths` はその `@column-widths` を捨てて、すべての列を `auto` として組む。
寸法としても割合としても読めない幅は、図版では [G02133](#g02133)、`@column-widths` では [G02135](#g02135) である。
位置は、図版では `width` の引数、`@column-widths` ではその値である。

- メッセージ: `図版の width は 0 より大きくします: <値>`、`@column-widths の幅は 0 より大きくします: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0190](adr/0190-non-wrapping-figure-width.md)、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `width=0zw` や `width=0%` のように、幅を 0 にした。
- `@column-widths` の値に `0zw` を書いた。

### 直し方

幅を 0 より大きくする。
列の幅を決めないなら、`auto` と書く。

## G02178

注の名前に使えない字があります

- 重大度: エラー
- 状態: 使用中

### 意味

`[note]`、`[endnote]`、`@note` の注の名前に、英小文字、数字、`-`、`_` のほかの字を含めた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`[note]` は何も出力せず、`@note` は使われない。
名前がない場合と二つある場合は [G02142](#g02142)、名前を式で書いた場合は [G02116](#g02116) である。
位置はコマンドである。

- メッセージ: `注の名前に使えない字があります。名前は英小文字、数字、-、_ で書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`、`Golem.Eval.File.Block`）
- ADR: [docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 名前に大文字や空白を使った。

### 直し方

名前を英小文字、数字、`-`、`_` で書く。

## G02181

q には引用符の文字列を一つだけ書き、キーワード引数は書きません

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンド `[q]` に、位置引数を二つ以上書いたか、キーワード引数を書いた（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。
`[q]` の引数は、引用符の文字列を一つ書くか、何も書かないかのどちらかである。
`[q]` は引用符を置かずに散文だけを組む。
位置はコマンドである。

- メッセージ: `q には引用符の文字列を一つだけ書き、キーワード引数は書きません`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)

### 主な原因

- `[q "❝" "❞": 東京]` のように、開きと閉じを別の引数に書いた。
- `[q kind="❝❞": 東京]` のように、キーワード引数で書いた。

### 直し方

開きと閉じの二つの字を一つの文字列にして書く（`[q "❝❞": 東京]`）。

## G02182

q の引用符は開きと閉じの二つの字で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンド `[q]` に書いた引用符の文字列の書記素が、ちょうど二つではない（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。
一つめの書記素が開きの引用符、二つめが閉じの引用符である。
書記素は一つの字に限らず、`❤️` のように字と異体字セレクタの組でもよい。
`[q]` は引用符を置かずに散文だけを組む。
位置はコマンドである。

- メッセージ: `q の引用符は開きと閉じの二つの字で書きます: <文字列>`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)

### 主な原因

- `[q "❝": 東京]` のように、開きの字だけを書いた。
- `[q "❝ ❞": 東京]` のように、二つの字のあいだに空白を書いた。

### 直し方

開きと閉じの二つの字だけを、続けて書く（`[q "❝❞": 東京]`）。

## G02183

@set には変数の名前を一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

行頭の `@set` の後に、変数の名前が無いか、二つ以上の語がある（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
その `@set` は何も宣言しない。
`@set` は組み込みのコマンドなので、プラグインの読み込みか検査に誤りがあるときも [G02282](#g02282) にしない。
位置は `set` の名前である。
名前の無い `@set` は、2026-12-09 より前は未知のブロックコマンドの [G02009](#g02009) だった。

- メッセージ: `@set には変数の名前を一つ書きます`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0531](adr/0531-content-variables-declared-by-set.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 式の変数の `@set 名前 = 式` から、名前を書き落とした。
- 内容の変数の `@set 名前` に、名前を二つ書いた。

### 直し方

`@set` の後に変数の名前を一つ書く（`@set title = "本"`、`@set title` と本体）。

## G02184

結合の印は表のセルにただ一つの中身として書きます

- 重大度: エラー
- 状態: 使用中

### 意味

セルの結合の印 `[join-left]` か `[join-up]` を、表のセルの外に書いたか、セルの中でほかの中身と一緒に書いた（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
空白は中身に数えない。
そのコマンドを捨て、ほかの中身はそのまま組む。
位置はコマンドである。

- メッセージ: `[join-left] は表のセルにただ一つの中身として書きます`（`[join-up]` では `[join-up] は表のセルにただ一つの中身として書きます`）
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)

### 主な原因

- 段落の中に `[join-left]` か `[join-up]` を書いた。
- `| x[join-left] |` のように、結合の印の横に文字を書いた。

### 直し方

結合するセルには、結合の印だけを書く（`| [join-left] |`）。
段落の中の印は消す。

## G02185

表の結合の領域が長方形ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の `|` の表のセルの結合が、長方形の領域を作らない（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
次のどれかに当たる表に、表ごとに一つ出す。

- 最初の列に `[join-left]` がある。
- 見出しの行か、本体の最初の行に `[join-up]` がある。見出しの行と本体をまたいで結合しない。
- 結合で作った領域が長方形にならない（L 字の形、二つの領域の重なりなど）。

その表の結合をすべて捨て、結合の印を書いたセルを空のセルとして、結合の無い表を組む。
位置は表である。

- メッセージ: `表の結合の領域が長方形ではありません。結合の無い表として組みます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)

### 主な原因

- 一つの行の二つの列にまたがるセルの下で、一つの列だけを `[join-up]` で結合した。
- 最初の列のセルに `[join-left]` を書いた。

### 直し方

結合で作る領域が長方形になるように、`[join-left]` と `[join-up]` を書き直す。
長方形の領域では、起点のセルのほかのセルのすべてに、左のセルとの結合なら `[join-left]` を、上のセルとの結合なら `[join-up]` を書く。

## G02186

[br] は表のセルの最上位にだけ書けます

- 重大度: エラー
- 状態: 使用中

### 意味

インラインのコマンド `[br]` を、表のセルの外か、セルの中の入れ子のインライン（`[lang en: a[br]b]`、ルビの中など）に書いた（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
`[br]` を捨て、ほかの中身はそのまま組む。
位置はコマンドである。

- メッセージ: `[br] は表のセルの最上位にだけ書けます。段落の中の改行は行末の \ で書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)

### 主な原因

- 段落の中で、行を改めるために `[br]` を書いた。
- セルの中の文字スタイルやルビのコマンドの中に `[br]` を書いた。

### 直し方

段落の中の改行は、行末に `\` を書く（強制改行）。
セルの中では、入れ子のコマンドを `[br]` の前後で二つに分け、`[br]` をセルの最上位に置く。

## G02250

@listing のパスは最初の位置引数に書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@listing` に位置引数のパスがなく、`src=` にパスを書いた。
ファイルの内容を読まず、このブロックの評価を終える。
位置は `src=` の引数である。

- メッセージ: `@listing の src= は使えません。パスを最初の引数に移します`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Table`）
- ADR: [ADR 0341](adr/0341-revise-retire-listing-src.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

以前の `@listing src=...` の書き方を残している。

### 直し方

`@listing src=src/Main.hs` を `@listing src/Main.hs` に書き換える。

## G02251

行の範囲は三つのピリオドで区切ります

- 重大度: エラー
- 状態: 使用中

### 意味

`@listing` の `lines` かコードブロックの `highlight` に、`-` で区切った範囲を書いた。
ほかの項目がすべて読める引数に、引数全体で一つだけ出す。
`@listing` はコードブロックを作らず、コードブロックは強調せずに組む。
エラーなので、ビルドは失敗する。
位置は引数である。

- メッセージ: `- で区切った範囲は使えません。<始め>...<終わり> のように両端を残して ... で区切ります`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [ADR 0342](adr/0342-revise-retire-dash-line-ranges.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `@listing` の `lines` またはコードブロックの `highlight` に `1-3` のような範囲を書いた。

### 直し方

`lines=1-3` を `lines=1...3` に書き換える。

## G02252

@table のパスは最初の位置引数に書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@table` のパスを `src=` だけで書いた。
表のファイルの内容を読まず、そのブロックの評価を終える。
位置は `src=` の引数である。

- メッセージ: `@table の src= は使えません。パスを最初の引数に移します`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Table`）
- ADR: [ADR 0343](adr/0343-revise-retire-table-src.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `@table src=data/sizes.tsv` のように、パスをキーワードで書いた。

### 直し方

`@table src=data/sizes.tsv` を `@table data/sizes.tsv` に書き換える。

## G02253

@listing のパスを二つ書いています

- 重大度: エラー
- 状態: 使用中

### 意味

`@listing` に位置引数を二つ書いたか、位置引数と `src=` を併記した。
同じパスを二度書いた場合もエラーにする。
ファイルの内容を読まず、このブロックの評価を終える。
位置は二つ目の位置引数か `src=` の引数である。

- メッセージ: `@listing のパスを二つ書いています: <最初のパス>、<二つ目のパス>。採用する一方だけを位置引数に残します`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Table`）
- ADR: [ADR 0341](adr/0341-revise-retire-listing-src.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

位置引数を二つ書いたか、位置引数と `src=` を併記した。

### 直し方

掲載する一方のパスだけを最初の位置引数に残す。

## G02254

行アキは 0 行です

- 重大度: 情報
- 状態: 使用中

### 意味

連続する `@blank-line` の行数の合計が 0 であり、意味論 IR に行アキを出さない。
まとまりの最初の `@blank-line` に一件出す。

- メッセージ: `行アキは 0 行です`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [Golem ADR 0345](adr/0345-revise-unitless-zero-in-length-fields.md)

### 主な原因

- `@blank-line 0` を一つ、または続けて書いた。

### 直し方

行アキが不要なら、この `@blank-line` を消す。

## G02255

@frame にはフレームの名前と、必要なら内容の変数の名前を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

ブロックコマンド `@frame` の引数が、フレームの名前か、フレームと内容の変数の名前の組になっていない。
名前は、`style.toml` のスタイルの名前と同じく、英小文字で始まり、英小文字、数字、`-` だけからなる語で書く。
名前のない `@frame`、三つ以上の引数、キーワード引数、名前の字の誤りは、このコードである。
その `@frame` は、意味論 IR に何も出さない。

- メッセージ: `@frame にはフレームの名前と、必要なら内容の変数の名前を書きます`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0531](adr/0531-content-variables-declared-by-set.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `@frame` とだけ書き、名前を書かなかった。
- `@frame quote note extra` のように、名前を三つ書いた。
- `@frame Quote` のように、名前に英大文字を使った。

### 直し方

`@frame quote` のように、`style.toml` の `[frames.<名前>]` の名前を書く。
内容の変数を使うときは、二つ目の引数に変数の名前を書く。

## G02256

中身には段落か図版一つだけを書けます

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` か内容の変数を宣言する `@set` の本体に、段落でも図版でもないブロック（リスト、表、見出しなど）を書いた。
フレームと内容の変数の中身は、段落の列か、図版一つである（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。
段落でも図版でもないブロックは、ブロックごとに一件出し、本体から除く。
除いたブロックは、図版と段落を混ぜたこと（[G02329](#g02329)）と、図版を二つ以上書いたこと（[G02330](#g02330)）の数に入れない。
改ページ、改ページの制御、`@blank-line`、区切りも、段落の前に置いて同じまとまりにしたものを含め、一つごとに一件出して除く（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。

- メッセージ: `中身には段落か図版一つだけを書けます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- `@frame` の本体に、箇条書きやコードブロックを書いた。
- `@frame` の本体に、`@page-break` や `@blank-line` を書いた。

### 直し方

中身を段落に書き直すか、段落でないブロックを本体の外に出す。

## G02270

上書きできない組み込みのコマンドと同じ名前は取り込めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた名前が、ブロックコマンドとして使う場所の、上書きできない組み込みのコマンドの名前と同じである。
上書きできない組み込みのコマンドは、Golem の仕組みを決めるもの（`@import`、`@set`、`@channel`、`@manifest`、`@style-def`、`@hyphenation-exceptions` と属性の `@label`、`@toc-title`、`@number`、`@nonumber`、`@notoc`、`@caption`、`@column-widths`）と `@frame` で、一覧は仕様書の「プラグイン」の節の「種類」の表にある（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
インラインのコマンドはすべて上書きできるので、インラインの名前はこのコードにならない。
上書きできる組み込みのコマンド（`@toc`、`@note`、`[strong]`、`[link]` など）と同じ名前は、このコードにならず、取り込んだ関数がそのファイルの中で組み込みのコマンドを上書きする（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
このコードになった名前はその場所には取り込まず、名前空間なしの参照は組み込みのコマンドを指す。
位置は、`@import` の行のその名前である。

- メッセージ: `上書きできない組み込みのコマンドと同じ名前は取り込めません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)

### 主な原因

- `.emet` の `pub block "set"` や `pub block "frame"` などを、名前を並べて取り込んだ。
- インラインとブロックの両方で公開された名前（`pub inline "label"` と `pub block "label"` など）を並べ、ブロックで上書きできない名前だった。インラインには取り込まれる。

### 直し方

名前空間つきの取り込み（`@import パス * as 名前空間`）で取り込み、名前空間を通して呼ぶ。
`.emet` の名前を変えてもよい。

## G02271

プラグインのコマンドと同じ名前は取り込めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた名前が、その名前を使う場所（インラインのコマンドかブロックコマンド）の、プロジェクトが宣言したプラグインのコマンドの名前と同じである。
プラグインが `overrides` か `block-overrides` で上書きを宣言した組み込みのコマンドも、プラグインのコマンドとして数える（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。
同じ組み込みのコマンドを、プラグインと名前を並べた取り込みの両方が上書きしたとき、どちらを呼ぶかを評価が探す順で決めないためである。
その名前はその場所には取り込まず、名前空間なしの参照はプラグインのコマンドを指す。
位置は、`@import` の行のその名前である。

- メッセージ: `プラグインのコマンドと同じ名前は取り込めません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)

### 主な原因

- プラグインのコマンドと同じ名前の `.emet` の関数を、名前を並べて取り込んだ。
- プラグインが上書きを宣言した組み込みのコマンド（`overrides = ["ruby"]` の `ruby` など）と同じ名前を、名前を並べて取り込んだ。

### 直し方

名前空間つきの取り込みで取り込み、名前空間を通して呼ぶ。

## G02272

ほかの @import が並べた名前と同じです

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた名前を、同じファイルのほかの `@import` も並べていて、二つが同じ使う場所（インラインのコマンド、ブロックコマンド、式）を持つ。
重なる名前を並べたどちらの `@import` にも出すので、`@import` の行の順を入れ替えても diagnostic の集合は変わらない。
どちらの定義を呼ぶかが行の順で変わらないように、その場所の名前空間なしの呼び出しと参照は何も出力せず、それぞれ [G02280](#g02280) になる（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
別名を付けた項目（`{ total as sum }`）では、別名で比べる（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
G02275、G02276、G02278 になった項目は、ほかの `@import` の項目と重ならない。
位置は、`@import` の行のその名前（別名を付けた項目では別名）である。

- メッセージ: `ほかの @import が並べた名前と同じです: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)、[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)

### 主な原因

- 二つのファイルから、同じ名前を名前空間なしで取り込んだ。
- ほかの `@import` が並べた名前と同じ別名を付けた。

### 直し方

片方の項目に別名を付けるか、片方の `@import` から名前を消し、そのファイルは名前空間つきの取り込みで取り込む。

## G02273

同じ並びに二度書いた名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` の並びに、前に書いた名前をもう一度書いた。
別名を付けた項目では別名で比べるので、二つの項目の別名が同じならこの誤りである（`{ total as sum, price as sum }`）。
同じ元の名前に別々の別名を付けた項目（`{ total as sum, total as amount }`）は、この誤りではない（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
G02275、G02276、G02278 になった前の項目は数えない。
位置は、二度目以降のその名前（別名を付けた項目では別名）である。

- メッセージ: `同じ並びに二度書いた名前です: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)

### 主な原因

- 名前の並びに同じ名前を二度書いた。
- 二つの項目に同じ別名を付けた。

### 直し方

二度目の名前を消すか、別の別名を付ける。

## G02274

@set の変数と同じ名前は取り込めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた式の名前（式の関数か変数）が、同じファイルで `@set` した変数の名前と同じである。
`@set` と `@import` のどちらが先に書かれていても出す。
その名前は式には取り込まず、名前空間なしの参照は `@set` の変数を指す。
位置は、`@import` の行のその名前である。

- メッセージ: `@set の変数と同じ名前は取り込めません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)

### 主な原因

- ほかのファイルの変数と同じ名前の変数を、そのファイルでも `@set` した。

### 直し方

`@set` の変数の名前を変えるか、名前空間つきの取り込みで取り込む。

## G02275

予約語は取り込む名前に使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた名前が予約語（`doc`、`meta`、`vars`、`true`、`false`、`nil`）である。
別名を付けた項目では、別名だけを調べる（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
そのため、`{ total as meta }` はこの誤りで、取り込む先が公開する `meta` に予約語でない別名を付けた `{ meta as m }` は、この誤りではない。
この名前には、ほかの検査をしない。
位置は、`@import` の行のその名前（別名を付けた項目では別名）である。

- メッセージ: `予約語は取り込む名前に使えません: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)、[root ADR 0519](adr/0519-static-checks-of-declarations-and-imports.md)

### 主な原因

- 予約語の名前を並べた。
- 予約語を別名にした。

### 直し方

その名前を並びから消すか、予約語でない別名を付ける。

## G02276

取り込む先が公開していない名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた名前を、取り込む先が公開していない。
`.emet` では、`pub inline` と `pub block` のコマンドの名前（文字列で名前を書いたものはその名前）と `pub fn` の関数の名前が公開された名前で、変数のファイルでは `@set` の変数の名前である。
この名前の重なりは調べない。
`.emet` のどれかの読み込みか型の検査に誤りがあるときは、`.emet` の公開する名前が分からないので、`.emet` から並べた名前にこのコードを出さない。
その名前の呼び出しは [G02279](#g02279) になる（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
プロジェクトの外のファイル（マニフェストの届かないファイル）の評価では、変数のファイルの取り込みを解かないので、変数のファイルから並べた名前にもこのコードを出さない（[root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)）。
別名を付けた項目（`{ nothing as x }`）では、元の名前を調べる（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
別名が予約語なら、このコードでなく G02275 だけを出す。
位置は、`@import` の行のその名前（別名を付けた項目でも元の名前）である。

- メッセージ: `<パス> が公開していない名前です: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)

### 主な原因

- 名前を書き間違えた。
- `pub` だけの関数や `pub filter` の関数を並べた。
- `.emet` の関数の名前（文字列で書いた `.gm` の名前でなく）を並べた。

### 直し方

取り込む先の公開された名前を並べる。

## G02277

組み込みの式の名前と同じ名前は取り込めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { … }` で並べた式の名前（式の関数か変数）が、組み込みの式の名前（関数の `join` と定数の `pi`、`e` など）と同じである。
`@set` の変数は組み込みの式の名前を隠せるが、名前を並べた取り込みでは重なりをエラーにする。
取り込んだ名前の定義は別のファイルにあり、組み込みの名前を隠していることに書き手が気づきにくいためである。
その名前は式には取り込まず、名前空間なしの参照は組み込みの名前を指す。
位置は、`@import` の行のその名前である。

- メッセージ: `組み込みの式の名前と同じ名前は取り込めません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)

### 主な原因

- `pub fn join` などを、名前を並べて取り込んだ。

### 直し方

名前空間つきの取り込みで取り込み、名前空間を通して呼ぶ。

## G02278

別名の形が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`@import パス { 元の名前 as 別名 }` の別名が、元の名前の定義を使う場所の名前の規則に従わない（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
インラインのコマンドとブロックコマンドでは `.gm` のコマンドの名前の規則（英小文字で始まり、英小文字、数字、`-` だけからなる）、式（式の関数と変数）では式の名前の規則（英字か `_` で始まり、英字、数字、`_` だけからなる）である。
元の名前が二つ以上の使う場所で公開されていれば、そのすべての規則に従わなければならない。
たとえば、インラインのコマンドと式の関数の両方で公開された `x` には、`my-x` も `my_x` も別名にできず、`myx` は別名にできる。
この別名にはほかの検査をせず、取り込まない。
別名が予約語なら G02275 を、元の名前を取り込む先が公開していなければ G02276 を、このコードより先に調べ、そのときはこのコードを出さない。
取り込む先を読み込めないとき（読み込めなかった `.emet` と、プロジェクトの外のファイルの評価での変数のファイル）は、使う場所が分からないので、このコードを出さない。
位置は、`@import` の行の別名である。

- メッセージ: `別名の形が不正です: <別名>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0458](adr/0458-rename-listed-imports-with-as.md)

### 主な原因

- 式の関数か変数に、`-` を含む別名を付けた。
- コマンドに、`_` や英大文字を含む別名を付けた。
- 別名に `.` を書いた。

### 直し方

元の名前の使う場所のすべての規則に合う別名を付ける。

## G02279

.emet の誤りのため、この名前を呼べません

- 重大度: エラー
- 状態: 使用中

### 意味

`.emet` の誤りのため読み込めない `.emet` から取り込んだ名前（並べた名前、別名、名前空間つきの名前）を、呼び出すか参照した。
`.emet` のどれか一つの読み込みか型の検査に誤りがあれば、すべての `.emet` を読み込めないものとして扱うので、誤りの無い `.emet` から取り込んだ名前にも出る。
式、インラインのコマンド、ブロックコマンドの一つごとに一つ出る。
式の評価は最初の誤りで止まるので、一つの式に二つの呼び出しがあっても一つだけ出る。
呼び出しは何も出力しない。
位置は、式では呼び出し、コマンドではコマンドの名前である。
`.emet` の誤りの diagnostic は、別に `.emet` の側に出る。
メッセージの `<名前>` は原稿に書いた名前で、別名で取り込んだときは別名、名前空間つきのときは `<名前空間>.<名前>` を、ブロックコマンドでは `@` を付けて書く。

- メッセージ: `.emet の誤りのため、この名前を呼べません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Context` と `Golem.Eval.Expr`）
- ADR: [root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)

### 主な原因

- 取り込んだ `.emet` のどれかに、構文か型の誤りがある。
- `.emet` が `[functions.requires]` に無いファイルを読む。

### 直し方

`.emet` の誤りを直す。
直せば、このコードも消える。

## G02280

ほかの @import と重なった名前を呼んでいます

- 重大度: エラー
- 状態: 使用中

### 意味

[G02272](#g02272) になった名前（二つの `@import` が並べた同じ名前）を、名前空間なしで呼び出すか参照した。
どちらの定義を呼ぶかが行の順で変わらないように、呼び出しは何も出力しない。
式、インラインのコマンド、ブロックコマンドの一つごとに一つ出る。
位置は、式では呼び出し、コマンドではコマンドの名前である。

- メッセージ: `ほかの @import と重なった名前を呼んでいます: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Context`、`Golem.Eval.File.Block` と `Golem.Eval.Expr`）
- ADR: [root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)

### 主な原因

- 二つのファイルから同じ名前を名前空間なしで取り込み、その名前を呼んだ。

### 直し方

[G02272](#g02272) を直す。
片方の項目に別名を付けるか、片方を名前空間つきの取り込みにする。

## G02281

マニフェストの無いファイルでは、取り込んだ名前を解きません

- 重大度: エラー
- 状態: 使用中

### 意味

プロジェクトの外のファイル（マニフェストの届かないファイル）の評価で、`@import` で取り込んだ名前を呼び出すか参照した。
この評価は、変数のファイルの取り込みも `.emet` も解かない（[root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)）。
並べた名前、別名、名前空間を通した名前のどれにも出る。
式、インラインのコマンド、ブロックコマンドの一つごとに一つ出る。
その参照を含む式は評価しないので、その式で `@set` した変数は定義されず、その変数の参照は [G02002](#g02002) になる。

- メッセージ: `マニフェストの無いファイルでは、取り込んだ名前を解きません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Context`、`Golem.Eval.File.Block` と `Golem.Eval.Expr`）
- ADR: [root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)

### 主な原因

- `manifest.toml` の届かないファイルを、エディタで開くか `golem inspect --as ir` で見た。

### 直し方

ファイルをプロジェクトの章に加え、プロジェクトとして評価する。

## G02282

プラグインの誤りのため、この名前のコマンドがあるかを決められません

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインの読み込みか検査に誤りがあるときに、どのコマンドにもない名前を書いた。
プラグインがその名前を持つかを決められないので、未知のインラインのコマンド（[G02022](#g02022)）、未知のブロックコマンド（[G02009](#g02009)）、宣言されていないチャネル（[G02090](#g02090)）、`.gm` の変数の取り込みの名前空間を通したコマンド（[G02160](#g02160)）の代わりに出す。
箇所ごとに一つ出る。
位置は、それぞれのコードと同じである。
プラグインの誤りの diagnostic は、別に出る。
メッセージの `<名前>` は原稿に書いた名前で、ブロックコマンドでは `@` を付けて書き、チャネルではチャネルの名前を書く。

- メッセージ: `プラグインの誤りのため、この名前のコマンドがあるかを決められません: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Context`）
- ADR: [root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)

### 主な原因

- プラグインを読み込めないか、プラグインのデータの検査に誤りがある。
- プラグインのコマンドではない名前を、綴り違いで書いた。

### 直し方

プラグインの誤りを直す。
直した後のビルドで、この名前がどのコマンドにもなければ [G02022](#g02022)、[G02009](#g02009)、[G02090](#g02090) になる。

## G02283

題の書式が参照する変数がファイルにありません

- 重大度: エラー
- 状態: 使用中

### 意味

番号のある見出しかキャプションの `title-format` に書いた `{set.<名前>}`（`?` なし）が参照する変数が、その見出しかキャプションのあるファイルにない。
`{set.<名前空間>.<名前>}` では、名前空間の `@import` がないか、取り込んだファイルにその変数がない。
S0 の評価の後に、どのターゲットのビルドと `golem check` でも検査する。
書式を組む見出しとキャプションの一つごと、名前ごとに一つ出す。
目次や柱が同じ見出しを組み直しても、同じ見出しについて重ねて出さない。
差し込みは空の文字列として組み、題は残す。
柱の [G02067](#g02067) とは、参照する場所が別の原因なので、コードを分ける。
位置はその見出しかキャプションである。

- メッセージ: `題の書式が参照する変数 <名前> が、このファイルにありません`
- 段階とモジュール: 評価（golem-evaluate の `Golem.Evaluate.TitleFormats`）
- ADR: [root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)

### 主な原因

- 書式で使う変数を、一部のファイルでだけ `@set` した。
- 変数を共通のファイルに置いたが、`@import` していないか、名前空間の名前が違う。
- 変数の名前の綴りを誤った。

### 直し方

そのファイルで `@set` するか、変数を置いたファイルを `@import` で取り込む。
変数のないファイルでは空でよい場合は、`{set.<名前>?}` と `?` を付ける。

## G02284

題の書式に出せるのは文字列と数です

- 重大度: エラー
- 状態: 使用中

### 意味

番号のある見出しかキャプションの `title-format` に書いた `{set.<名前>}` か `{set.<名前空間>.<名前>}` が参照する変数の値が、文字列でも数でもない（真偽値、`nil`、配列、連想配列）。
`?` を付けても、値があればこのコードになる。
検査の段階、出る数、位置は [G02283](#g02283) と同じである。
差し込みは空の文字列として組む。
柱の [G02068](#g02068) とは、参照する場所が別の原因なので、コードを分ける。

- メッセージ: `題の書式に出せるのは文字列と数です: <名前> は <型>`
- 段階とモジュール: 評価（golem-evaluate の `Golem.Evaluate.TitleFormats`）
- ADR: [root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)

### 主な原因

- `@set part = [1, 2]` のように、配列や真偽値の変数を題の書式に使った。

### 直し方

題に出す値を、文字列か数の変数にする。

## G02285

輪郭がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `outline` に、`style.toml` の `[outlines]` にない名前を書いた。
書いた `@figure` の一つごとに、`outline` の引数の位置に出す。
図版は、輪郭を使わず、画像とキャプションを含む矩形の除外領域で組む。
`[outlines.<名前>]` があってもパスが読めないときは、このコードでなく `style.toml` の [G03300](#g03300) になる。

- メッセージ: `輪郭 <名前> がありません`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- 輪郭の名前を書き誤った。
- `[outlines.<名前>]` を消したが、原稿に名前が残っている。

### 直し方

名前を `[outlines]` にある名前に直すか、`style.toml` に `[outlines.<名前>]` を足す。

## G02286

outline は wrap のある図版にだけ使います

- 重大度: 警告
- 状態: 使用中

### 意味

`wrap` の無い `@figure` に `outline` を書いた。
輪郭は、本文を回り込ませる図版の除外領域にだけ使うので、この図版の `outline` は使わない。
書いた `@figure` の一つごとに、`outline` の引数の位置に出す。
輪郭が `[outlines]` にもなければ、[G02285](#g02285) も出す。

- メッセージ: `outline は wrap のある図版にだけ使います`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md)、[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)

### 主な原因

- `wrap` を消したが、`outline` が残っている。
- `wrap` を書き忘れた。

### 直し方

本文を回り込ませるなら `wrap=start` か `wrap=end` と `width` を書く。
回り込ませないなら `outline` を消す。

## G02288

@style の名前付き引数に書けない名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`@style` の名前付き引数に、`based-on` か、段落スタイルのキーでない名前を書いた。
`@style` の名前付き引数に書けるのは、`@style-def paragraph` に書ける段落スタイルのキーから `based-on` を除いたものである。
段落を組む段落スタイルの名前は `@style` の位置引数で決まるので、`based-on` は書けない。
書けない名前の名前付き引数の一つごとに、その引数の位置に出す。
その引数は使わず、ほかの名前付き引数は段落スタイルのキーとして使う。
フィルタのプラグインと Emet のフィルタが返した段落スタイルのキーに、書けない名前があった場合も、その段落に出す。
`@style-def` の未知のキーは [G03136](#g03136) である。

フィルタの後の検査では、そのブロックの範囲に出す。
フィルタが作ったブロックの範囲は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `@style の名前付き引数に書けない名前です: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0467](adr/0467-override-paragraph-style-keys-with-style-arguments.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- キーの名前の綴りを誤った。
- `@style body based-on=caption` のように、`based-on` で段落スタイルを変えようとした。

### 直し方

キーの名前を、`@style-def paragraph` に書けるキーの名前に直す。
段落スタイルを変えるときは、`@style caption` のように、位置引数の名前を変える。

## G02289

cite の form は year だけを書けます

- 重大度: エラー
- 状態: 使用中

### 意味

`cite` の `form` に、文字列の `year` 以外の値を書いた。
値の位置に出し、`form` を省いたときと同じ引用を残す。
ほかの引数にエラーがある場合は、そのエラーの規則に従う。
ビルドはエラーで止まり、成果物を書かない。

- メッセージ: `cite の form は year だけを書けます: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `form=author` のように、`year` 以外の名前を書いた。
- 数、真偽値、配列などを値に書いた。

### 直し方

著者と年を使うスタイルで、年だけを引くときは `form=year` と書く。
番号と注のスタイルでは、`form=year` も通常の引用と同じになる。
通常の引用では `form` を省く。

## G02290

複数のブロックを本体にするには ::: で囲みます

- 重大度: エラー
- 状態: 使用中

### 意味

字下げした本体が段落の正規化後に複数ブロックになったか、一ブロックの本体に渡す関数やプラグインが複数ブロックを生成した。
本体の範囲に一つ出し、対象媒体の成果物を生成しない。

- メッセージ: `複数のブロックを本体にするには ::: で囲みます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Context`）
- ADR: [root ADR 0473](adr/0473-normalize-paragraph-blocks-before-body-binding.md)

### 主な原因

- 複数の段落を字下げして一つのコマンドの本体にした。
- 二段落以上を生成する関数を暗黙の本体にした。

### 直し方

複数の段落やブロックを渡す範囲を `:::` で囲む。
一段落の内部で行を改める場合は、行末に `\` を書く。
## G02295

cite には位置の種類を一つだけ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

一つの引用に、`page` と `chapter` など、異なる位置の種類を二つ以上指定した。
最初とは異なる種類を指定した引数の名前の位置に、一つずつ出す。
通常の CLI の `cite` とライブラリ API に適用する。

- メッセージ: `cite には位置の種類を一つだけ書きます: <名前>`
- 段階とモジュール: 引用の引数値の検証（golem-eval の `Golem.Eval.CitationArgument`）
- ADR: [root ADR 0385](adr/0385-bibliography-and-citation-styles.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

- `page=5 chapter=2` のように、位置の種類を併記した。

### 直し方

その引用に必要な位置の種類を一つだけ残す。

## G02296

cite に同じ位置の種類を二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

一つの引用に、同じ位置の種類を二度以上指定した。
二度目からの引数の名前の位置に、一つずつ出す。
通常の CLI の `cite` とライブラリ API に適用する。

- メッセージ: `cite に同じ位置の種類を二度書いています: <名前>`
- 段階とモジュール: 引用の引数値の検証（golem-eval の `Golem.Eval.CitationArgument`）
- ADR: [root ADR 0385](adr/0385-bibliography-and-citation-styles.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

- `chapter=2 chapter=3` のように、同じ位置の種類を繰り返した。

### 直し方

位置の種類は一度だけ書く。
範囲を指定するなら、`chapter=2...3` のように書く。

## G02297

cite の名前付き引数に書けない名前です

- 重大度: エラー
- 状態: 使用中

### 意味

引用の名前付き引数に、CSL の 26 種類の位置と `prefix`、`suffix`、`form` のどれでもない名前を渡した。
未知の名前の引数ごとに、その名前の位置に出す。
通常の CLI の `cite` とライブラリ API に適用する。

- メッセージ: `cite の名前付き引数に書けない名前です: <名前>`
- 段階とモジュール: 引用の引数値の検証（golem-eval の `Golem.Eval.CitationArgument`）
- ADR: [root ADR 0385](adr/0385-bibliography-and-citation-styles.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

- `page` を `pages` と書くなど、引数名の綴りを誤った。

### 直し方

位置の種類は `page`、`chapter` などの CSL の名前で書く。

## G02298

位置には数、範囲、文字列を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`page` 以外の位置の値が、0 以上の整数、0 以上の端を持つ範囲、空でない文字列のどれでもない。
不正な値ごとに、その値の位置に出す。
`page` の不正な値は従来の [G02148](#g02148) になる。
範囲の式の逆順は、引数を検査する前に [G02106](#g02106) になる。
ライブラリへ直接渡した範囲は、端が負ならこのコード、端が非負で逆順なら G02106 になる。
通常の CLI の `cite` とライブラリ API に適用する。

- メッセージ: `<名前> には位置の数、範囲、文字列を書きます: <値>`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.CitationArgument`）
- ADR: [root ADR 0385](adr/0385-bibliography-and-citation-styles.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `chapter=-1`、`chapter=""` などの値を渡した。

### 直し方

位置の値を、`2`、`2...3`、`xii` のように書く。

## G02299

引用の前置きと後置きには文字列を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`cite` の `prefix` か `suffix` の値が文字列でない。
不正な値ごとに、その値の位置に出す。
この引用の IR は作らない。
文字列は原稿として再パースせず、前置きと後置きのテキストとして保持する。

- メッセージ: `cite の <名前> には文字列を書きます`
- 段階とモジュール: 静的パスと評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- `prefix=3`、`suffix=[= true]` などの値を渡した。

### 直し方

`prefix="参照: "`、`suffix="!"` のように、文字列で書く。

## G02300

位置を指定する引用には文献を一つだけ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`page` 以外の位置を指定した `cite` に、二つ以上の文献キーを書いた。
どの文献の位置か決められないため、この引用を作らない。
位置の種類を指定した名前の位置に出す。
`page` の場合は従来の [G02149](#g02149) になる。

- メッセージ: `位置を指定する cite には文献を一つだけ書きます`
- 段階とモジュール: 引用の引数の検証（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0385](adr/0385-bibliography-and-citation-styles.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

- `[cite a b chapter=2]` のように書いた。

### 直し方

`[cites: [cite a chapter=2]|[cite b chapter=3]]` のように、文献ごとに位置を書く。

## G02301

fill は引数を取りません

- 重大度: エラー
- 状態: 使用中

### 意味

`[fill]` に位置引数か名前付き引数を書いた。
`[fill]` は引数も散文スロットも取らない。
誤った `[fill]` は何も置かない。
散文スロットを書いたときは、ほかの組み込みの命令と同じく [G02038](#g02038) になる。

- メッセージ: `fill は引数を取りません`
- 段階とモジュール: 静的パス、引数を展開する場合は評価（golem-eval の `Golem.Eval.File.Block`、`Golem.Eval.File.Inline`）
- ADR: [root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)、[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)

### 主な原因

- `[fill 1zw]` のように、空きの量を書いた。

### 直し方

`[fill]` とだけ書く。
決まった幅の空きは `[aki 量]` で書く。

## G02302

distribute の書き方が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[distribute 幅: 語句]` の書き方が正しくない。
`[distribute]` は、0 より大きい幅の寸法を位置引数に一つと、空でない語句の散文スロットを一つ取る。
誤った `[distribute]` は、散文スロットが一つなら語句を割り付けずに自然な長さで置き、散文スロットが無いか二つ以上なら何も置かない。

- メッセージ: `<理由>。[distribute 5zw: 語句] のように、幅を一つと語句を書きます`
- 理由: `distribute には幅を一つ書きます`、`幅を読めません: <値>`、`幅は 0 より大きくします: <値>`、`distribute には語句を書きます` のどれか
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)

### 主な原因

- 幅を書かなかったか、二つ以上書いたか、`w=5zw` のように名前付き引数で書いた。
- 幅に `全角` のようなアキの量の名前や、`0zw`、`-1zw` を書いた。
- `[distribute 5zw]` のように語句を書かなかったか、`|` で散文スロットを二つ書いた。

### 直し方

`[distribute 5zw: 東京都]`、`[distribute 30mm: 東京都]` のように、幅を一つと語句を書く。
幅の `zw` は、その位置の文字の大きさを一字とする。

## G02303

<位置>には fill を置けません

- 重大度: エラー
- 状態: 使用中

### 意味

`[fill]` か `[distribute]` を置けない位置に書いた。
ルビの親文字と読み、割注、縦中横、`[distribute]` の語句の中には、`[fill]` も `[distribute]` も置けない。
`[distribute]` の語句の中には、強制改行も置けない。
置けない `[fill]` と強制改行は何も置かず、置けない `[distribute]` は語句を割り付けずに置く。
位置は、置けない `[fill]`、`[distribute]`、強制改行で、すべての発生に出す。
原稿のコマンドの中の強制改行は、評価の前に [G02056](#g02056) になるので、強制改行の G02303 は、関数とプラグインが返した語句にだけ出る。

- メッセージ: `<位置>には fill を置けません`、`<位置>には distribute を置けません`、`distribute の語句には強制改行を置けません` のどれか
- 位置: `ルビの親文字`、`ルビの読み`、`割注`、`縦中横`、`distribute の語句` のどれか
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)

### 主な原因

- `[ruby とうきょう: 東[fill]京]` のように、ルビの親文字に `[fill]` を書いた。
- `[distribute 5zw: 東[distribute 2zw: 京]]` のように、`[distribute]` を入れ子にした。

### 直し方

`[fill]` と `[distribute]` を、ルビ、割注、縦中横、`[distribute]` の外に書く。
ルビの親文字を割り付けるときは、`[distribute 3zw: [ruby とうきょう: 東京]]` のように、ルビを `[distribute]` の語句に書く。

## G02304

ruby には読みを位置引数に一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[ruby]` の位置引数（読み）が 0 か 2 以上である（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
一つのルビのコマンドは、読みを位置引数にちょうど一つ、親文字を `:` の後の散文スロットにちょうど一つ書く。
旧記法の `[ruby: 東/京|とう/きょう]` は、位置引数が無いのでこのコードになり、`|` で散文スロットが二つになるので [G02038](#g02038) も出す（[root ADR 0534](adr/0534-report-both-codes-for-the-old-ruby-notation.md)）。
散文スロットの数も誤っていれば、[G02038](#g02038) も出す。
どちらかを出したルビは組まない。

- メッセージ: `ruby には読みを位置引数に一つ書き、親文字を : の後に書きます（[ruby よみ: 親文字]）。旧記法は golem migrate で書き換えられます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)

### 主な原因

- 旧記法で、読みを散文スロットに書いた（`[ruby: 東京|とうきょう]`）。
- 空白を含む読みを引用符で囲まずに書いた（`[ruby Tokyo Tower: 東京タワー]`）。

### 直し方

読みを位置引数に、親文字を `:` の後に書く（`[ruby とうきょう: 東京]`）。
空白を含む読みは文字列で書く（`[ruby "Tokyo Tower": 東京タワー]`）。
字ごとに振るときは、字ごとに一つのルビを書く（`[ruby とう: 東][ruby きょう: 京]`）。
旧記法の原稿は、`golem migrate` の規則 `ruby-0511` で新しい記法に書き換えられる（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。

## G02305

caption-position は above、below、side のどれかです

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `caption-position` に、`above`、`below`、`side` のどれでもない値を書いた。
書いた `@figure` の一つごとに、`caption-position` の引数の位置に一つ出す。
その図版は出力に置かない。
同じ図版のほかの引数の誤り（[G02306](#g02306)、[G02307](#g02307)、[G02308](#g02308)）も、それぞれ出す。

- メッセージ: `caption-position は above、below、side のどれかです: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- `caption-position=top` や `caption-position=left` のように、ほかの名前で書いた。

### 直し方

キャプションを画像の前に置くなら `above`、後に置くなら `below`、行の方向の終わりの側に置くなら `side` を書く。

## G02306

caption-align は start、center、end のどれかです

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `caption-align` に、`start`、`center`、`end` のどれでもない値を書いた。
書いた `@figure` の一つごとに、`caption-align` の引数の位置に一つ出す。
その図版は出力に置かない。

- メッセージ: `caption-align は start、center、end のどれかです: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- `caption-align=left` や `caption-align=middle` のように、ほかの名前で書いた。

### 直し方

`start`、`center`、`end` のどれかを書く。
`start` は行の始まり（横組みの左、縦組みの天）、`end` は行の終わりの側である。

## G02307

caption-gap が読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `caption-gap` を、寸法として読めない。
`caption-gap` は、`mm`、`pt`、`Q`、`H`、`in`、`zw` の寸法か、単位の無い `0` で書く。
行長の割合（`%`）は書けない。
書いた `@figure` の一つごとに、`caption-gap` の引数の位置に一つ出す。
その図版は出力に置かない。
負の寸法は、このコードでなく [G02308](#g02308) になる。

- メッセージ: `caption-gap が読めません。寸法（1zw、3mm など）で書きます: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- 単位を書き忘れた、または `10%` のように割合で書いた。

### 直し方

`caption-gap=1zw` や `caption-gap=3mm` のように、単位のある寸法で書く。

## G02308

caption-gap は 0 以上の寸法です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `caption-gap` に、負の寸法を書いた。
画像とキャプションのあいだの空きは、重ねられないので、0 以上である。
書いた `@figure` の一つごとに、`caption-gap` の引数の位置に一つ出す。
その図版は出力に置かない。

- メッセージ: `caption-gap は 0 以上の寸法です: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- キャプションを画像に寄せようとして、負の値を書いた。

### 直し方

`0` 以上の寸法を書く。
`caption-gap=0` で、キャプションは画像の後の最初の格子の線から始まる。

## G02309

split は整数です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `split` を、整数として読めない。
`split` は、画像を行の送りの方向に等分する数で、2 以上の整数で書く。
書いた `@figure` の一つごとに、`split` の引数の位置に一つ出す。
その図版は出力に置かない。
整数だが 2 より小さい値は、このコードでなく [G02310](#g02310) になる。

- メッセージ: `split は整数です: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- `split=2.5` のように小数を書いた。
- `split=two` のように語で書いた。

### 直し方

`split=2` のように、2 以上の整数を書く。

## G02310

split は 2 以上です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `split` に、2 より小さい整数を書いた。
一つに分けることは分けないことと同じなので、`split` は 2 以上である。
書いた `@figure` の一つごとに、`split` の引数の位置に一つ出す。
その図版は出力に置かない。

- メッセージ: `split は 2 以上です: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- `split=1` や `split=0` を書いた。

### 直し方

分けるなら 2 以上の整数を書き、分けないなら `split` を消す。

## G02311

extent は trim か bleed です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `extent` に、`trim` と `bleed` のどちらでもない値を書いた。
書いた `@figure` の一つごとに、`extent` の引数の位置に一つ出す。
その図版は出力に置かない。

- メッセージ: `extent は trim か bleed です: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- `extent=page` のように、ほかの名前で書いた。

### 直し方

ページの仕上がりの寸法を覆うなら `trim`、塗り足しまで覆うなら `bleed` を書く。

## G02312

<引数> と <引数> は一緒に書けません

- 重大度: エラー
- 状態: 使用中

### 意味

一つの `@figure` に、一緒に書けない二つの引数を書いた。
一緒に書けない組は、`split` と、`wrap`、`rotate`、`spread`、`extent` のどれかの組、`spread` か `extent` と、`wrap`、`rotate`、`width` のどれかの組、`rotate=true` と `wrap` の組である。
`rotate` と `wrap` の組のほかは、引数の値によらず、書いたことで組になる。
`wrap`、`rotate`、`spread` の値の誤り（[G02030](#g02030)、[G02087](#g02087)、[G02314](#g02314)）がある図版には、このコードを出さない。
一緒に書けない組が二つ以上あれば、組ごとに一つずつ出す。
位置は、組の二つの引数のうち後に書いたほうである。
その図版は出力に置かない。

- メッセージ: `<引数> と <引数> は一緒に書けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)、[root ADR 0513](adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md)、[root ADR 0524](adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md)

### 主な原因

- 分けて置く図版や一ページを占める図版に、回り込みや回転を書いた。
- 回り込ませていた図版に `rotate=true` を足した。

### 直し方

組のどちらかの引数を消す。

## G02313

extent か spread の図版のキャプションは横に置けません

- 重大度: エラー
- 状態: 使用中

### 意味

`extent` を書いた図版か `spread=true` の図版に、`caption-position=side` を書いた。
一ページを占める図版のキャプションは、画像に重ねて版面の始まりか終わりに置くので、横には置けない。
位置は `caption-position` の引数である。
その図版は出力に置かない。
`[figures]` の `caption-position` が `side` のときは、このコードを出さず、その図版のキャプションを `below` で置く。

- メッセージ: `extent か spread の図版のキャプションは横に置けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- 一ページを占める図版に、ほかの図版の `caption-position=side` を写した。

### 直し方

`caption-position` を `above` か `below` にするか、消す。

## G02314

spread は true か false です

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の `spread` の値が `true` でも `false` でもない。
位置は `@figure` のブロックである。
その図版は出力に置かない。
`wrap`（[G02030](#g02030)）と `rotate`（[G02087](#g02087)）の値の誤りも、それぞれ出す。

- メッセージ: `spread は true か false です: <値>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0524](adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md)

### 主な原因

- `spread=yes` のように、`true` と `false` 以外の値を書いた。

### 直し方

見開きに置くなら `spread=true` を書き、置かないなら `spread` を消す。

## G02315

索引の語は「/」で段に分けません

- 重大度: エラー
- 状態: 廃止

### 意味

索引でスラッシュを文字の一つとして扱う変更で廃止した（[root ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md)、[root ADR 0573](adr/0573-switch-style-and-index-syntax-on-main-before-v1.md)）。
索引の `/` は文字の一つとして扱う。

- メッセージ: `索引の語は「/」で段に分けません。副項目は sub= と sub-reading= に書き、「/」は「\/」と書きます。旧記法は golem fmt で書き換えられます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md)

### 直し方

旧記法で段を区切った原稿は、`golem migrate --rule index-levels-0511` で名前付きの指定へ変換する（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
この規則は、`golem migrate` の規則 `index-escape-0544` か、root [ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装から root [ADR 0657](adr/0657-migrate-notation-with-named-rules.md) の実装までの `golem fmt` を通した原稿には使えない。
それらは `\/` を `/` に書き換えているので、字の `/` と段の区切りを見分けられないためである。

## G02316

索引の読みと参照先は「/」で段に分けません

- 重大度: エラー
- 状態: 廃止

### 意味

索引でスラッシュを文字の一つとして扱う変更で廃止した（[root ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md)、[root ADR 0573](adr/0573-switch-style-and-index-syntax-on-main-before-v1.md)）。
索引の `/` は文字の一つとして扱う。

- メッセージ: `索引の読みと参照先は「/」で段に分けません。副項目は sub-reading= と see-sub= に書きます。旧記法は golem fmt で書き換えられます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md)

### 直し方

旧記法で段を区切った原稿は、`golem migrate --rule index-levels-0511` で名前付きの指定へ変換する（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
この規則は、`golem migrate` の規則 `index-escape-0544` か、root [ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装から root [ADR 0657](adr/0657-migrate-notation-with-named-rules.md) の実装までの `golem fmt` を通した原稿には使えない。
それらは `\/` を `/` に書き換えているので、字の `/` と段の区切りを見分けられないためである。

## G02317

ruby の other には空でない読みを書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`[ruby]` の `other=`（反対側の読み）が空である（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
そのルビを組まない。

- メッセージ: `ruby の other には空でない読みを書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Inline`）
- ADR: [root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)

### 主な原因

- `other=""` と書いた。

### 直し方

反対側の読みを書くか、反対側に読みを置かないなら `other=` を消す。

## G02318

定義されていない表のスタイルです

- 重大度: エラー
- 状態: 使用中

### 意味

`@style` の名前の表のスタイルが無い（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
名前は、組み込みの `default` か、`style.toml` の `[table-styles]` のキーでなければならない。
その表は、`[tables]` の `table-style` の表のスタイルで組む。
`.emet` の関数かプラグインのブロックコマンドが返した表一つに当てた `@style` の名前が無いときも、このコードとする（[root ADR 0635](adr/0635-apply-table-styles-to-tables-from-block-commands.md)）。
その表は、出力が持っていた名前で、無ければ `[tables]` の `table-style` で組む。
プラグインが返した表の名前（意味論 IR の `tableStyleName`）が無いときも、このコードとし、同じく `[tables]` の `table-style` で組む。
表ごとに一つ出す。
位置は、`@style` に書いた名前が無いときは `@style` の行、プラグインかフィルタが返した表の名前が無いときはその表の範囲である。
フィルタが作った表の範囲は、仕様書の「[フィルタが作ったノードの位置](specifications.md#フィルタが作ったノードの位置)」の規則で決まる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `定義されていない表のスタイルです: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0635](adr/0635-apply-table-styles-to-tables-from-block-commands.md)

### 主な原因

- 表のスタイルの名前を書き誤った。
- `[table-styles.<名前>]` を定義していない。

### 直し方

名前を `default` か `[table-styles]` にある名前に直すか、`style.toml` に `[table-styles.<名前>]` を足す。

## G02319

表に当てる @style には表のスタイルの名前を一つ書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@style` の引数が、名前一つでない（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
引数が無い、二つ以上ある、名前付き引数である、式である、のどれかである。
その `@style` を捨てる。

- メッセージ: `表に当てる @style には表のスタイルの名前を一つ書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)

### 主な原因

- `@style` の後に名前を書き忘れた。
- 名前を二つ書いた。

### 直し方

`@style <名前>` のように、名前を一つだけ書く。

## G02320

一つの表に @table-style を二つ以上書けません

- 重大度: エラー
- 状態: 廃止

### 意味

旧 `@table-style` を廃止した。
表への `@style` の重複には [G02012](#g02012) を使う（[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)）。

一つの表に、名前一つの `@table-style` を二つ以上書いた（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
二つ目からの `@table-style` の一つごとに出し、表は最初の `@table-style` を使う。
最初の名前が無いとき（[G02318](#g02318)）は、表は `[tables]` の `table-style` で組む。
重複した属性の [G02012](#g02012) は、`@table-style` には出さない。
位置は、二つ目からの `@table-style` の行である。

- メッセージ: `一つの表に @table-style を二つ以上書けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)

### 主な原因

- 表の属性に `@table-style` の行を二度書いた。

### 直し方

使う `@table-style` の行を一つだけ残す。

## G02321

[line-styles] にない線のスタイルの名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` に当てた `@style` の名前が、`style.toml` の `[line-styles]` に無い。
プラグインと Emet が宣言の形で返したパスの線のスタイルの名前が無い場合も出る。
そのパスは置くが、線を描かない。
`@style` を書いているので、G02322 は重ねない。
位置は `@style` の行であり、プラグインと Emet が返したパスでは、そのブロックの位置（ブロックコマンドでは呼び出しの位置）である。

- メッセージ: `[line-styles] にない線のスタイルの名前です: <名前>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Paths`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- `@path` の前の `@style` に、段落スタイルの名前を書いた。
- 線のスタイルの名前の綴りを誤った。

### 直し方

`style.toml` に `[line-styles.<名前>]` を定義するか、名前の綴りを直す。

## G02322

@path に @style が無いので、パスは何も描きません

- 重大度: 警告
- 状態: 使用中

### 意味

`@path` の前に `@style` がなく、`@path` に `fill` が無い。
線のスタイルも塗りも無いパスは何も描かないので、書いた入力が出力に表れないことを知らせる。
パスは置き、出力は変えない。
プラグインと Emet が宣言の形で返したパスが線のスタイルの名前を持たない場合も出る。
その場合も、メッセージの `@path` と `@style` は、宣言したパスとその線のスタイルの名前を指す。

- メッセージ: `@path に @style が無いので、パスは何も描きません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Paths`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

### 主な原因

- `@path` の前に `@style <線のスタイル>` を書き忘れた。

### 直し方

`@path` の直前の行に `@style <線のスタイル>` を書くか、パスを閉じて `@path` に `fill="gradient:<名前>"` を書く。

## G02323

@path には d でパスのデータを書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` に名前付き引数 `d` が無い。
そのパスを置かない。

- メッセージ: `@path には d でパスのデータを書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- `d=` を書き忘れた。
- パスのデータを位置引数で書いた（その引数は G02324 になる）。

### 直し方

`@path d="M 20 40 L 190 40"` のように、`d` にパスのデータを書く。

## G02324

@path に書ける引数は d、unit、x-from、fill です

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` に、名前付き引数の `d`、`unit`、`x-from`、`fill` のほかの引数がある。
引数ごとに一つ出し、その引数を捨てる。
ほかの引数に誤りが無ければ、パスは置く。

- メッセージ: `@path に書ける引数は d、unit、x-from、fill です`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

### 主な原因

- 位置引数を書いた。
- 引数の名前の綴りを誤った。

### 直し方

その引数を消すか、`d`、`unit`、`x-from`、`fill` のどれかに直す。

## G02325

@path の d がパスのデータとして読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` の `d` が、パスの記法（絶対座標の `M`、`L`、`C`、`Z`）として読めないか、パスを一つも持たない。
プラグインと Emet が宣言の形で返したパスの `d` が読めない場合も出る。
そのパスを置かない。

- メッセージ: `@path の d がパスのデータとして読めません: <理由>`、`@path の d にパスがありません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Paths`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- 相対座標のコマンド（`m`、`l` など）や、`Q`、`A` などのコマンドを書いた。
- 点の数が足りないコマンドを書いた。
- `d` を空にした。

### 直し方

`d` を、仕様書の「パスの記法」のとおりに直す。

## G02326

@path の unit、x-from、fill のいずれかの値が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` の `unit` が `mm`、`pt`、`Q` のどれでもないか、`x-from` が `left`、`inside`、`outside` のどれでもない。
`fill` が `gradient:<名前>` の形でない場合、名前のグラデーションが見つからない場合、塗るパスに開いた部分パスがある場合も出る。
プラグインと Emet が宣言の形で返したパスの値が誤っている場合も出る。
値ごとに一つ出し、そのパスを置かない。

- メッセージ: `@path の unit は mm、pt、Q のどれかです: <値>`、`@path の x-from は left、inside、outside のどれかです: <値>`、`@path の fill は gradient:<名前> と書きます`、`グラデーションの名前がありません: <名前>`、`グラデーションで塗るパスはすべての部分パスを Z で閉じます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Paths`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

### 主な原因

- `unit=cm` のように、使えない単位を書いた。
- `x-from` の値の綴りを誤った。

### 直し方

使える値を指定する。
グラデーションで塗るときは、定義された名前を指定し、すべての部分パスを `Z` で閉じる。

## G02327

@path のパスに長さが 0 の部分パスがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` のパスに、すべての点（制御点を含む）が同じ位置にある部分パスがある。
部分パスごとに一つ出し、そのパスを置かない。
プラグインと Emet が宣言の形で返したパスの場合も出る。

- メッセージ: `@path のパスに長さが 0 の部分パスがあります（<番号> 番目の部分パス）`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.Paths`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- `M 0 0 L 0 0` のように、同じ点だけを書いた。

### 直し方

部分パスの点を直すか、その部分パスを消す。

## G02328

@path に当てる @style には名前付き引数を書けません

- 重大度: エラー
- 状態: 使用中

### 意味

`@path` の前の `@style` に、名前付き引数がある。
`@path` への `@style` は線のスタイルの名前だけを指し、段落スタイルのキーを持たない。
引数ごとに一つ出し、その引数を捨てる。

- メッセージ: `@path に当てる @style には名前付き引数を書けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- 線の太さなどを `@style` の名前付き引数で変えようとした。

### 直し方

引数を消し、線の見た目は `[line-styles.<名前>]` に書く。

## G02329

フレームの中身には、図版と段落を混ぜられません

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` か内容の変数を宣言する `@set` の本体に、図版と段落の両方を書いた。
フレームの中身は、文字か画像のどちらか一方である。
フレームごとに一件、`@frame` の位置に出し、そのフレームを置かない。
段落でも図版でもないブロック（[G02256](#g02256)）は、段落に数えない。

- メッセージ: `中身には、図版と段落を混ぜられません。文字か画像のどちらか一方を書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- 写真の欄のフレームに、写真の説明の段落も書いた。

### 直し方

段落か図版の一方を `@frame` の外に出し、残りを別のフレームに置く。

## G02330

中身に書ける図版は一つだけです

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` か内容の変数を宣言する `@set` の本体に、図版を二つ以上書いた。
二つ目からの図版ごとに一件、その図版の位置に出し、そのフレームを置かない。

- メッセージ: `中身に書ける図版は一つだけです`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- 二枚の写真を一つのフレームに置こうとした。

### 直し方

フレームを図版の数だけ `style.toml` に定義し、図版ごとに `@frame` を書く。

## G02331

フレームの中の図版には、キャプションを付けられません

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` の本体の図版に、キャプション（図版の本体）がある。
フレームの中の図版は、キャプションも図番号も持たない。
図版ごとに一件、キャプションの最初のブロックの位置に出し、キャプションを捨てる。

- メッセージ: `フレームの中の図版には、キャプションを付けられません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- 図版の次の行を字下げして、図版の本体にした。

### 直し方

キャプションを消すか、説明の文を別のフレームの段落にする。

## G02332

フレームの中の図版には、配置の引数を書けません

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` の本体の図版に、図版を置く引数（`width`、`wrap`、`rotate`、`outline`、`split`、`spread`、`extent`、`caption-position`、`caption-align`、`caption-gap`）がある。
フレームの中の図版の大きさと位置は、`[frames.<名前>]` の `fit` と `fit-anchor` で決める。
引数ごとに一件、その引数の位置に出し、その引数を捨てる。

- メッセージ: `フレームの中の図版には、配置の引数を書けません: <キー>`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- 本文の図版を、引数を残したまま `@frame` の中に移した。

### 直し方

引数を消し、合わせ方は `[frames.<名前>]` の `fit` と `fit-anchor` に書く。

## G02333

@master にはマスターページの名前を一つ書き、本体は付けません

- 重大度: エラー
- 状態: 使用中

### 意味

ブロックコマンド `@master` の引数が、マスターページの名前の位置引数一つでないか、`@master` に本体がある。
名前のない `@master`、二つ以上の引数、キーワード引数、本体のある `@master` は、このコードである。
その `@master` は捨て、意味論 IR に何も出さない。

- メッセージ: `@master にはマスターページの名前を一つ書き、本体は付けません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- `@master` とだけ書き、名前を書かなかった。
- `@master a b` のように、名前を二つ書いた。
- 次の行を字下げして、`@master` の本体にした。

### 直し方

`@master second-page` のように、`style.toml` の `[masters.<名前>]` の名前を一つだけ書き、次の段落を字下げしない。

## G02334

[masters] にないマスターページです

- 重大度: エラー
- 状態: 使用中

### 意味

`@master` の名前か、プラグインや Emet が作った `MasterBlock` の名前が、`style.toml` の `[masters]` にない。
その `@master` と `MasterBlock` は捨てる。
原稿の `@master` は評価の段階で、プラグインと Emet のものはフィルターの後に、それぞれの位置に一つずつ出す。

- メッセージ: `[masters] にないマスターページです: <名前>`
- 段階とモジュール: 評価（原稿は golem-eval の `Golem.Eval.File.Block`、プラグインと Emet のものは golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- マスターページの名前を書き誤った。
- `[masters.<名前>]` を消したが、原稿に `@master` が残っている。

### 直し方

名前を `[masters]` にある名前に直すか、`[masters.<名前>]` を足す。

## G02335

内容の変数の段落にはラベル、注の印、索引の印を付けられません

- 重大度: エラー
- 状態: 使用中

### 意味

内容の変数の段落に、ラベル、注の印、索引の印を書いた。

- メッセージ: `内容の変数の段落にはラベル、注の印、索引の印を付けられません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0531](adr/0531-content-variables-declared-by-set.md)

### 主な原因

- 複数のフレームで使う段落に、参照先のラベルや脚注を付けた。

### 直し方

印のある段落を `@set` の本体から出すか、印を除く。

## G02336

内容の変数を宣言する @set には本体を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@set 名前` に本体が無い。

- メッセージ: `内容の変数を宣言する @set には本体を書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0531](adr/0531-content-variables-declared-by-set.md)

### 主な原因

- 内容の変数の名前を書き、その行で宣言を終えた。

### 直し方

`@set 名前` の本体に段落か図版一つを書く。

## G02337

内容の変数を渡した @frame に本体は付けられません

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` の二つ目の引数に内容の変数の名前を書き、同じコマンドに本体も付けた。

- メッセージ: `内容の変数を渡した @frame に本体は付けられません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0531](adr/0531-content-variables-declared-by-set.md)

### 主な原因

- 本体のある `@frame` に変数名を足した。

### 直し方

内容の変数を使うときは `@frame` の本体を除く。

## G02338

@frame の二つ目の引数には内容の変数の名前を書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`@frame` の二つ目の引数が、文字列などの式の変数を指している。

- メッセージ: `@frame の二つ目の引数には内容の変数の名前を書きます`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.File.Block`）
- ADR: [root ADR 0531](adr/0531-content-variables-declared-by-set.md)

### 主な原因

- `@set name = "山田"` のように宣言した名前を `@frame` の二つ目に書いた。

### 直し方

段落か図版一つを `@set 名前` の本体で宣言し、その名前を書く。

## G02339

組み込み命令に指定できないキーワード引数です

- 重大度: エラー
- 状態: 使用中

### 意味

組み込みに解決したコマンドに、そのシグネチャにないキーワード引数がある。
同じ原因を専用のコードが扱う場合は、そのコードを使う。
未知のキーの出現ごとに一件出す。
明示したキーは名前の範囲を指し、展開から生まれたキーは展開の範囲を指す。

- メッセージ: `<コマンド> に指定できないキーワード引数です: <キー>`
- 段階とモジュール: 明示したキーは静的パス、展開から生まれたキーは評価（golem-eval）
- ADR: [root ADR 0545](adr/0545-reject-unknown-built-in-keyword-arguments.md)、[root ADR 0551](adr/0551-set-inline-pair-kerning.md)、[root ADR 0567](adr/0567-preserve-dedicated-keyword-diagnostics.md)

### 主な原因

- キーワードの名前を書き誤った。
- `A[kern amount=-0.05zw]V` のように、位置引数として指定する値をキーワード引数で書いた。

### 直し方

シグネチャにある名前に直すか、不要なキーワード引数を消す。
`[kern]` の量は `A[kern -0.05zw]V` のように位置引数で一つ書く。

## G02340

kern の引数か散文スロットが正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[kern]` の位置引数の個数が一つでないか、その長さが不正か、散文スロットがある。
誤りのある命令の位置に一つ出し、その命令の境界は検査しない。

- メッセージ: `kern には符号付きの zw の十進数か単位のない 0 を一つ書きます。散文スロットは使えません`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0551](adr/0551-set-inline-pair-kerning.md)

### 主な原因

- `[kern]` とだけ書いた。
- `[kern -5]` のように、0 以外の量の単位を省いた。
- `[kern 0: 語]` のように、散文スロットを書いた。

### 直し方

`A[kern -0.05zw]V` または `A[kern 0]V` のように、量を一つ書き、前後の文字は命令の外に書く。

## G02341

kern の位置が正しくないか、同じ境界への指定が重複しています

- 重大度: エラー
- 状態: 使用中

### 意味

`[kern]` の直前と直後に、同じ段落の隣り合う二文字がないか、同じ境界にすでに `[kern]` がある。
一文字は Unicode の拡張書記素クラスタを指す。
誤りのある命令の位置に一つ出す。
重複では最初の命令を使う。

- メッセージ: `kern は同じ段落で隣り合う二文字の境界に書きます`、`同じ文字の境界に kern が複数あります`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0551](adr/0551-set-inline-pair-kerning.md)

### 主な原因

- 段落の先頭か末尾、明示の改行の前後、または空白やルビに接する位置に書いた。
- 結合文字や絵文字を構成する文字列の途中に書いた。
- `A[kern 0][kern 0]V` のように、同じ境界に二回書いた。

### 直し方

命令を二文字の間に移すか、重複する指定を一つにまとめる。

## G02342

字形またはフォントのインライン指定が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`ivs`、`cid`、`ot-features`、`font-axes` の引数か散文スロットが記法に合わない。
位置は該当する引数か命令である。

- メッセージ: `<命令> の指定が不正です。 <理由>`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)

### 主な原因

- `font-axes` の軸に `wght` とだけ書き、値を省いた。

### 直し方

散文スロットは一つ書く。
記法に合った引数を使う。

## G02343

インライン指定の境界が書記素クラスタを分断しています

- 重大度: エラー
- 状態: 使用中

### 意味

字形またはフォントを指定するインライン命令の境界が、結合文字などを含む一つの拡張書記素クラスタの途中にある。

- メッセージ: `字形やフォントの指定の境界が書記素クラスタを分断しています`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)

### 主な原因

- 一つの字を表す基底文字と結合文字の間に、命令の範囲の境界を置いた。

### 直し方

結合する文字をすべて同じ範囲に入れる。

## G02346

インラインの黒塗りの指定が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

非公開の本文を入れるスロットが空か、幅の指定が不正である。

- メッセージ: `hide には空でないスロットと、必要に応じて正の width を書きます`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)

### 主な原因

- `[hide]` のスロットが空である。
- `width` に正の長さを書いていない。

### 直し方

スロット一つに伏せたい範囲を書き、幅を指定する場合は `width=6zw` のように正の長さを書く。

## G02347

ブロックの黒塗りの指定が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の本体を隠す指定か、PDF のページ上の範囲を隠す指定のどちらにも読めない。

- メッセージ: `@hide には空でない本体と正の height を書くか、本体なしで page、x、y、width、height を絶対座標で書きます`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)

### 主な原因

- 本体のある `@hide` で、本体が空か、正の `height` がない。
- 本体のない `@hide` で、`page`、`x`、`y`、`width`、`height` のどれかがないか、絶対長さで書いていない。

### 直し方

原稿の範囲なら正の `height` と本体を、ページ上の範囲なら正のページ番号と絶対長さの座標と寸法を書く。

## G02348

表に無い絵文字の短縮名です

- 重大度: 警告
- 状態: 使用中

### 意味

`extensions/emoji.emet` の `emoji` の本文か、`extensions/emoji-sugar.emet` の `emoji-sugar` のフィルタを当てたファイルの地の文に、`:名前:` の形で、絵文字の短縮名の表（`emoji-names.emet`）に無い名前を書いた。
その `:名前:` は置き換えずに、書いたとおり残す。
表に無い名前の一つごとに、この警告を一つ出す。
前の `:` の前か後ろの `:` の後ろが英数字のもの（`12:30:00` の `:30:`）は短縮名として扱わないので、この警告も出さない。
警告は、`emoji` の命令では Emet の組み込み `Inline.unknownEmojiShortcode` が出し、位置は命令を呼んだところである。
`emoji-sugar` のフィルタでは組み込み `Inline.unknownEmojiShortcodeAt` が出し、位置は `:名前:` を書いた範囲である（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。

- メッセージ: `表に無い絵文字の短縮名です: <:名前:>`
- 段階とモジュール: 評価（golem-emet の評価器を、命令では golem-eval から、フィルタでは golem-evaluate から呼ぶ）
- ADR: [root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)、[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)、[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

- 短縮名を書き誤った。
- gemoji の表に無い名前を使った。

### 直し方

gemoji の `aliases` にある名前を書くか、絵文字そのものを書く。
表に足したいときは、`emoji-names.emet` を写して直す。

## G02349

文字で描いた絵に alt がありません

- 重大度: 警告
- 状態: 使用中

### 意味

文字で描いた絵のブロック（`TextArt`、`extensions/aa.emet` の `aa` が返すもの）に、読み（`alt`）が無い。
絵は PDF で文字の層を持たず、HTML と EPUB でも画像になるので、読みが無ければ支援技術は内容を伝えられない。
代替テキストを空にして組み、絵の一つごとにこの警告を一つ出す。

- メッセージ: `文字で描いた絵に alt がないので、代替テキストを空にします`
- 段階とモジュール: 評価（golem-eval）
- ADR: [root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)

### 主な原因

- `@aa` に `alt` を書いていない。

### 直し方

`@aa alt="…"` のように、絵が何を表すかを書く。

## G02350

数の糖衣構文の形が合いません

- 重大度: 警告
- 状態: 使用中

### 意味

見本のフィルタ `extensions/number-sugar.emet` の `number-sugar` が、地の文の中で `##` の直後に ASCII の数字が続くのに、`##N##` か `##N:S##` の形に合わないものを見つけた。
`N` は、`0` か、`1` から `9` で始まる ASCII の数字の並びで、その後に `.` と一文字以上の数字を一回だけ続けて小数にできる。
`S` は、英小文字で始まり、英小文字、数字、`-` が続く名前である。
その文字列は書き換えずに、書いたとおり残す。
形が合わないものの一つごとに、この警告を一つ出す。
警告は、Emet の組み込み `Inline.malformedNumberSugar` が出し、位置はその記法を書いた範囲である。
形の合う記法は `number-text` の呼び出しになるので、知らない表記名は G02019、IR の数の範囲を超える数は G02091 のエラーになり、この警告にはならない（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。

- メッセージ: `数の糖衣構文の形が合いません: <書いた文字列>`
- 段階とモジュール: 評価のフィルタ（golem-emet の評価器を golem-evaluate から呼ぶ）
- ADR: [root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)、[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

- 整数部の先頭に 0 を付けた（`##012##`）か、小数点を二つ書いた（`##1.2.3##`）。
- 閉じの `##` を書き忘れた（`##12年`）。
- 表記名が空か、英小文字で始まらない名前や、英大文字を含む名前を書いた（`##17:##`、`##17:Tcy##`）。

### 直し方

`##12##` や `##17:tcy##` の形に直すか、`[number-text …]` で書く。
本文に `##` と数字を続けて書きたいときは、そのファイルにこのフィルタを当てない。

## G02351

ルビの糖衣構文に親文字か読みがありません

- 重大度: 警告
- 状態: 使用中

### 意味

見本のフィルタ `extensions/ruby-sugar.emet` の `ruby-sugar` が、地の文の中の `((読み))` について、直前に漢字の親文字が無いか、読みが空（`(())`）であるのを見つけた。
親文字は、`((` の直前に続く漢字（Unicode の Han の文字と、`々`、`〆`、`ヶ`）の連なりである。
その文字列は書き換えずに、書いたとおり残す。
一つごとに、この警告を一つ出す。
警告は、Emet の組み込み `Inline.malformedRubySugar` が出し、位置はその `((読み))` を書いた範囲である。

- メッセージ: `ルビの糖衣構文に親文字か読みがありません: <書いた文字列>`
- 段階とモジュール: 評価のフィルタ（golem-emet の評価器を golem-evaluate から呼ぶ）
- ADR: [root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)、[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

- かなや英字にルビを付けようとした（`かな((よみ))`）。
- 読みを書き忘れた（`漢字(())`）。

### 直し方

漢字でない親文字には `[ruby よみ: かな]` のようにルビの命令を使う。
読みを書く。

## G02352

kunoji の位置引数は voiced だけです

- 重大度: エラー
- 状態: 使用中

### 意味

見本の関数 `extensions/kunoji.emet` の `kunoji` に、`voiced` でない位置引数を書いた。
`voiced` と一緒にほかの位置引数を書いたときと、`voiced` を二つ書いたときも、これに当たる。
その呼び出しは、くの字点を何も返さない。
呼び出しの一つごとに、このエラーを一つ出す。
エラーは、Emet の組み込み `Inline.unknownKunojiArgument` が出し、位置は命令を呼んだところである。

- メッセージ: `kunoji の位置引数は voiced だけです: <書いた位置引数を空白でつないだもの>`
- 段階とモジュール: 評価（golem-emet の評価器を golem-eval から呼ぶ）
- ADR: [root ADR 0604](adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)

### 主な原因

- 濁点の付いたくの字点のつもりで、`voiced` の綴りを誤った（`[kunoji voice]`、`[kunoji Voiced]`）。
- 位置引数を二つ以上書いた（`[kunoji voiced voiced]`）。

### 直し方

濁点の無いくの字点（〳〵）は `[kunoji]` と、濁点の付いたくの字点（〴〵）は `[kunoji voiced]` と書く。

## G02353

inherit の二つのノードの構成子が違います

- 重大度: エラー
- 状態: 使用中

### 意味

Emet の組み込み `Inline.inherit old new` か `Block.inherit old new` で、原稿の位置を持つ `old` と、`new` のコンストラクタが違う。
ラベルが別の種類のノードに移ると参照の先の意味が変わるので、隠れた欄を受け継がずに `new` をそのまま返す。
位置は `old` の原稿の位置である。
`old` が原稿の位置を持たないとき（フィルタが作ったノードと、借りた位置だけを持つノード）は、コンストラクタが違っても出さない。

- メッセージ: `<Inline.inherit か Block.inherit> の二つのノードの構成子が違います: <old の構成子> と <new の構成子>`
- 段階とモジュール: 評価（golem-emet の `Golem.Emet.Eval`）
- ADR: [root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

- 段落を見出しに作り替えたように、別の種類のノードに `inherit` を当てた。

### 直し方

`inherit` は、同じコンストラクタのノードを作り直すときにだけ使う。
別の種類のノードを作るときは `inherit` を使わず、必要なら `Block.at` か `Inline.at` で位置だけを付ける。

## G02354

Inline.call で呼んだコマンドが評価の状態を変えました

- 重大度: エラー
- 状態: 使用中

### 意味

フィルタから Emet の組み込み `Inline.call` で呼んだインラインのコマンドが、注を含む結果を返したか、名前の使用の記録と diagnostic のほかの評価の状態（注の番号と本体、注の参照、図版の画像、図形の表など）を変えた。
これらはフィルタの前に確定したものとして後の段が読むので、変化とその呼び出しの diagnostic を捨て、空の一覧を返す。
位置は `Inline.call` に渡した範囲で、空の Span のときは `Inline.call` を呼んだ式の `.emet` の範囲である。

- メッセージ: `Inline.call で呼んだコマンドが、注を返したか、フィルタの前に決まった評価の状態を変えました: <コマンドの名前>`
- 段階とモジュール: 評価のフィルタ（golem-eval のハンドラを golem-emet の評価器から呼ぶ）
- ADR: [root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)

### 主な原因

- `note`、`sidenote`、`endnote` のように注を作るコマンドを `Inline.call` で呼んだ。
- 上書きした関数やプラグインのコマンドが、注や図版を作った。

### 直し方

注を作るコマンドはフィルタから呼ばず、原稿に書く。

## G02355

Inline.spanOf の範囲が地の文の外です

- 重大度: エラー
- 状態: 使用中

### 意味

Emet の組み込み `Inline.spanOf t s e` に、地の文 `t` の外を指す範囲を渡した。
`s` が `e` より大きいときと、`e` が `t` の文字の数を超えるときに出し、その評価を止める。
主の位置は `spanOf` を呼んだ式の `.emet` の範囲である。
`t` が原稿の位置を持つときは、その位置を副の位置に一つ置き、文言を「地の文の原稿の位置」とする。

- メッセージ: `Inline.spanOf の範囲が地の文の外です: <s> から <e>（地の文の長さ <文字の数>）`
- 段階とモジュール: 評価（golem-emet の `Golem.Emet.Eval`）
- ADR: [root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- 文字の数をバイトの数で数えた。
- 前の書き換えで短くなった地の文に、元の地の文の範囲を渡した。

### 直し方

`s` が `e` 以下で、`e` が地の文の文字列の長さ（`String.length` と同じく Unicode のスカラー値の数）以下になるように直す。

## G03001

manifest.toml の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` が TOML として読めないか、Golem が値を読むときに独自の文言で拒む誤りがある。
`[source]` と章の項目の `[source]` のキー（`paragraph-separator` など）の不正な値も、この誤りとする。
`[targets.pdf]` の `pdfua` が `"1"` でない文字列の場合も、この誤りとする（[docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)）。
`[targets.html]` と `[targets.epub]` の `fonts` の値の誤りには使わない（[G03280](#g03280)）。
`[metadata]` の `name` が空の文字列の場合、`publisher-person` が空の文字列か改行を含む場合、`printings` の版か刷が 0 の場合（負の数は [G02103](#g02103)、[docs/adr/0102](adr/0102-natural-number-type.md)）も、この誤りとする。
次の原因は、このコードではなく別のコードになる（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
必須のキーの欠け（`function` か `filter` を欠く `[[book-filters]]` の項目を含む）は [G03135](#g03135)、知らないキー（`[[book-filters]]` の `files` と `plugin` を含む）は [G03136](#g03136)、値の型の誤り、役割の表にない `role`、`"2a"` でない `pdfa` は [G03137](#g03137) である。
出力ターゲットが一つもない場合は [G03138](#g03138)、同じファイルを `[source]` の設定を変えて章に二度並べた場合は [G03139](#g03139)、`printings` の順と日付の誤りは [G03140](#g03140)、`.emet` にないフィルタの名前は [G03141](#g03141) である。

- メッセージ: `TOML の誤りです: <詳細>`、`@style-def の値が不正です: <詳細>`、`章は、ファイルのパス、表、配列のどれかで書きます`、`name に空の文字列は書けません`、`publisher-person に空の文字列は書けません`、`publisher-person に改行は書けません`、`版と刷の番号は 1 以上の整数です`、`pdfua に書けるのは "1" だけです: <値>`、または `[source]` の不正な値などの文言。TOML の誤りの詳細は、`文字列が閉じていません`、`閉じた表にキーを足しています: <キー>` などの日本語の文言である。経路は `metadata.title` や `chapters[0]` の形で書く。Golem の検査の文言には、`(chapters[0])` のように経路を後ろに添える。経路が空のとき（ファイルの最上位の誤り）は添えない。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）。位置は、スキーマの誤りと Golem が値の読み込みで調べる誤り（章の項目、`[source]` の値など）では誤った値の位置、TOML の構文の誤りではその誤りの位置、それ以外では `manifest.toml` の先頭である
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)（定めた）。[golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md) が触れ、[docs/adr/0013](adr/0013-paragraph-separator.md) が `[source]` の誤りの条件を加えた。[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md) が TOML の誤りの文言を日本語にした。[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md) が役割、名前、発行人、刷の検査を加えた。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定め、値の位置に出す誤りを [root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) が広げた。[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md) が原因ごとのコードに分けた

### 主な原因

- TOML の文法を誤った。
- `[source]` の値を誤った。`paragraph-separator` は `"blank-line"` か `"line"` と書く。
- `name` か `publisher-person` を空にした。
- `printings` の版か刷に 0 を書いた。

### 直し方

メッセージの示すキーと値を直す。

## G03002

ファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

章や `@import` が指すファイルがない。
`golem inspect` と `golem fmt` の引数のファイルがないか、通常のファイルでない（ディレクトリなど）ときも、この誤りとする（[golem-cli ADR 0007](golem-cli/adr/0007-inspect-output.md)）。
`golem migrate` の対象のファイルがないか、通常のファイルでないときも、この誤りとする（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
このときの位置は引数のファイルの先頭である。
プロジェクトのルートに `manifest.toml` がないときは、この誤りではなく [G03016](#g03016) とする。

- メッセージ: `ファイルがありません: <パス>`、区切りでは `区切りの function のファイルがありません: <パス>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`。区切りとフィルタの `.emet` は golem-evaluate の `Golem.Evaluate`）。位置は、章なら `manifest.toml` のその章の項目の値（表の項目なら `file` の値）の始まり、`@import` ならその `@import` のブロック全体、フィルタの `function` の `.emet` が無いときは `[[filters]]` の項目の `function` の値の始まり（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）、区切りの `function` の `.emet` が無いときは `style.toml` の `[separators.<名前>]` の `function` の値の始まりである（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 章や `@import` のパスの綴りを誤ったか、ファイルを置いていない。
- 区切りの `function` に、無い `.emet` を書いた（以前は [G03006](#g03006) だった）。
- `golem inspect`、`golem fmt`、`golem migrate` に渡したパスの綴りを誤った。

### 直し方

パスの綴りとファイルの置き場所を確かめる。

## G03003

使えないパスです

- 重大度: エラー
- 状態: 使用中

### 意味

章や `@import` のパス、`manifest.toml` の `bibliography` のファイル、プラグインの `path`（[docs/adr/0109](adr/0109-local-plugin-path.md)）とデータ（`data`、[docs/adr/0105](adr/0105-plugin-data.md)）のパス、`[functions.requires]` の `file` のパスと `.emet` の要求 `file` と `File.read` のパス（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)）が、絶対パス、URL、またはプロジェクトのルートの外を指すパスである。
`.emet` の中のパスは字面で検査し、位置はそのパスである。
シンボリックリンクを解決した実体がルートの外にあるときも、この誤りとする。
`manifest.toml` の値のパスの誤りは、その値の始まりに出す。
`bibliography` ではその値（配列なら、その要素）、プラグインでは `[plugins.<名前>]` のその値（`data` のパスなら `data` のその値）、フィルタでは `function` の値、`[functions] requires` ではその要素である（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
`style.toml` の区切りの `function` のパスが、シンボリックリンクを解決してルートの外にあるときも対象であり、位置は `[separators.<名前>]` の `function` の値の始まりである。
以前は [G03006](#g03006) だった。
`..` や絶対パスで書いた区切りの `function` は、`style.toml` を読むときに、このコードで拒む（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `絶対パスは使えません: <パス>`、`URL は使えません: <パス>`、`プロジェクトルートの外を指しています: <パス>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`）。章と `@import` の位置は [G03002](#g03002) と同じである
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[docs/adr/0105](adr/0105-plugin-data.md)、[docs/adr/0109](adr/0109-local-plugin-path.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 章、`@import`、`bibliography`、プラグインの `path` や `data` のパスに、絶対パスか URL を書いた。
- `..` でプロジェクトのルートの外を指した。

### 直し方

プロジェクトのルートからの相対パスで書き、ファイルをプロジェクトの中に置く。

## G03004

大文字と小文字だけが異なるパスです

- 重大度: エラー
- 状態: 使用中

### 意味

大文字と小文字だけが違う二つのパスを使った。
大文字と小文字を区別しないファイルシステムで、結果が変わるためである。
`.emet` の一つの要求の列の二つの `file`、`[functions.requires]` の `file` の二つのパス、シグネチャの `file` と `[functions.requires]` のパスも比べる（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)）。
書いたパスで比べるので、どのファイルシステムでも同じ誤りになる。
シンボリックリンクを解決した後のパスも比べる。

- メッセージ: `大文字と小文字だけが異なるパスです: <後のパス> と <先のパス>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`）。位置は、章なら `manifest.toml` のその章の項目の値（表の項目なら `file` の値）の始まり、`@import` ならその `@import` のブロック全体である（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。`[functions] requires` の `file` の要素では、その要素の始まりである
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- 同じファイルを、大文字と小文字の違う二つの綴りで指した。

### 直し方

どちらかのパスに綴りをそろえる。

## G03005

import が循環しています

- 重大度: エラー
- 状態: 使用中

### 意味

`@import` が循環している。
自分自身の import も含む。

- メッセージ: `import が循環しています: <ファイル> → <ファイル> → ... → <最初のファイル>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`）。位置は循環の最初のファイルの `@import` で、循環に含まれる各 `@import` を関連位置に載せる
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)

### 主な原因

- `@import` が循環している。自分自身の import も含む。

### 直し方

共通の定義を別のファイルに切り出し、循環を断つ。

## G03006

style.toml の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` が TOML として読めないか、Golem が値を読むときと読んだ後の検査で値を拒む。
次の原因は、このコードではなく別のコードになる（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
知らないキーは [G03136](#g03136)、値の型の誤りは [G03142](#g03142)、範囲の外の値は読み込みのときに見つけても読み込んだ後の検査で見つけても [G03143](#g03143)、二つのキーの組み合わせの誤りとそのスタイルや表に書けないキーは [G03144](#g03144)、廃止した欄は [G03145](#g03145)、スタイルとグラデーションの名前の形の誤りは [G03146](#g03146)、必須の項目の欠落は [G03166](#g03166) である。
パスのハンドルの誤りは、その向きに区間が無ければ [G03167](#g03167)、一つの節点の一つの向きに二つ以上あれば [G03168](#g03168) である。
グラデーションで塗るパスを `Z` で閉じていない誤りは [G03169](#g03169) である。
区切りの Emet 関数の誤りは、`.emet` が無ければ [G03002](#g03002)、関数が `.emet` に無ければ [G03141](#g03141)、関数が引数を取れば [G03170](#g03170) である。
パスがルートの外なら [G03003](#g03003) であり、`..` か絶対パスなら `style.toml` を読むときに、シンボリックリンクの実体が外ならビルドのときに見つける。
参考文献の書式で、差し込みの数を指定した数の表記で書けない誤り（確定した最初の注番号、書誌データの数、並びの番号）は [G03171](#g03171) である。
このコードに残るのは、値の書き方の誤りのうち、より詳しいコードの無いものである。
書き方の誤りとは、表にない語、寸法として読めない文字列、`zw` を使えないキーの `zw`、空の配列、同じ値の重複、書式の誤りなどである。
区切りの `character-style` と罫線の `color`、グラデーションの停止点のスウォッチ、`[paths]` の `fill` のグラデーションの名前が無い場合は [G03013](#g03013) である。
フォントのファイルの欠落には使わない（[G03010](#g03010)、[G08002](#g08002)）。
フォントと出力インテントのパスがプロジェクトの外を指すときにも使わない（[G03279](#g03279)）。
判型（`[page]` の `size`）の誤りには使わない（[G03017](#g03017)）。
自然数を読むキー（`[page.grid]` の `characters`、`lines`、`columns`、見出しの `lines`、`[index]` の `columns`）の負の数には使わない（[G02103](#g02103)、[docs/adr/0102](adr/0102-natural-number-type.md)）。
マスターページの柱の内容の誤りには使わない（[G03014](#g03014)）。
見出しの `running-head` には使わない（[G03019](#g03019)）。
文字スタイルと段落スタイルの `kerning`、`tracking`、`proportional-metrics`、`baseline-shift` の誤りには使わない（[G03021](#g03021)）。
フォントの役割、文字スタイル、段落スタイルの `features` の要素の誤りには使わない（[G03124](#g03124)）。
フォントの役割の `instance` と `axes` の誤りには使わない（[G03260](#g03260) から [G03263](#g03263)）。
`[printings]` の `format` の誤りには使わない（[G03264](#g03264) から [G03271](#g03271)、[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。
`title-format` が書式として読めない誤りには使わない（[G03296](#g03296)、[root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)）。
値が文字列でない `title-format` は、値の型の誤りの [G03142](#g03142) になる。
フォントの役割の `generic-family` の値の誤りには使わない（[G03281](#g03281)）。
隠しノンブルの `gutter` と `size` の関係の誤りには使わない（[G03029](#g03029)）。
`@style-def` の欄の値の誤りにも出る。
誤りのある定義は捨てる。
グラデーションの宣言の値の誤り（停止点の書き方など）にも出る。
`@style-def gradient` では、誤った引数の位置を報告する。
[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

- メッセージ: `TOML の誤りです: <詳細>`、TOML のスキーマの誤りの文言、または値の検査の文言（`番号の書式が不正です: <書式>`、`塗り足しには zw を使えません`、`<キー> に使えない値です: <値>（<許す値> のどれか）`、`長さの書き方が不正です: <値>（13Q や 20mm のように書きます）`、`長さは文字列で書きます`、`見出しの番号の書式の {<k>} は上の階層の番号です。階層 <段> の見出しには書けません: <書式>`、`罫線の <キー> を寸法として読めません: <値>`、`罫線の weight には zw を使えません`、`罫線の style に使えない値です: <値>（<許す値> のどれか）`、`罫線の <キー> には zw を使えません`、`[notes] の mark-format が正しくありません（<理由>）: <書式>`、`区切りの kind は blank、rule、text のどれかです: <値>`、`罫線には表か false を書きます。true は書けません`、`[tables] の number には {n} などの差し込みを書きます: <書式>` など）。TOML のスキーマの誤りの文言は、文言の中に経路を書く。Golem の検査の文言には、`(page.grid.font-size)` のように経路を後ろに添え、経路が空のときは添えない。TOML の誤りの詳細も、`文字列が閉じていません`、`閉じた表にキーを足しています: page` などの日本語の文言である。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。位置は、スキーマの誤りと Golem が値の読み込みで調べる誤りでは誤った値の位置、TOML の構文の誤りではその誤りの位置である。読み込んだ後の検査では、直すべき値の位置であり、その値が書かれていなければそのスタイルなどの表の見出しの位置、それもなければ `style.toml` の先頭である。ファイルの中の定義（`@style-def`）は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置は原則としてその `@style-def` の行になる
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)（定めた）。条件を加えた ADR は [golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[docs/adr/0006](adr/0006-paragraph-indent.md)、[golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md)、[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)、[golem-layout ADR 0009](golem-layout/adr/0009-ruby-placement.md)、[golem-driver ADR 0009](golem-driver/adr/0009-pdf-toc-page-numbers.md)、[golem-driver ADR 0010](golem-driver/adr/0010-caption-style.md)、[golem-driver ADR 0011](golem-driver/adr/0011-sidenote-font.md)、[docs/adr/0014](adr/0014-in-file-settings.md)、[golem-driver ADR 0021](golem-driver/adr/0021-hidden-folios.md)、[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)、[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)、[golem-driver ADR 0025](golem-driver/adr/0025-note-mark-size-and-format.md)、[golem-driver ADR 0032](golem-driver/adr/0032-default-heading-styles.md)、[golem-driver ADR 0043](golem-driver/adr/0043-caption-sidenote-do-not-inherit-indent.md)、[docs/adr/0118](adr/0118-ref-page-numerals-in-vertical-text.md)（`[numbers]` の `ref-page`）、[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)（`caption` と `sidenote` の字下げを外した）、[ADR 0188](adr/0188-headings-beyond-level-3.md)（`[headings.N]` の階層と見出しの番号の書式の `{k}`）、[ADR 0375](adr/0375-printings-format.md)（`[printings]` の `format`）、[ADR 0373](adr/0373-heading-block-alignment.md)（`[headings.N]` の `block-align`）である。[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md) が TOML の誤りの文言を日本語にした。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた。[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md) が原因ごとのコードに分けた

### 主な原因

- TOML の文法を誤った。
- 単位か列挙の値を誤った。
- `[separators.名前]` の `kind` に `blank`、`rule`、`text` のほかの値を書いたか、`align` に `start`、`center`、`end` のほかの値を書いたか、`text` を空か二行以上にした。
  `function` が `.emet` で終わらないか、`command` が空である（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。
  `kind` に合わないキーと、`kind` と `function` の併用は [G03144](#g03144)、`kind` か `function` の欠落、種類に要るキーの欠落、`function` に添える `command` の欠落は [G03166](#g03166)、負のアキと 0 以下の `lines` は [G03143](#g03143) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 文字スタイルの `position` に `"normal"`、`"superscript"`、`"subscript"` のほかの値を書いた（[ADR 0269](adr/0269-superscript-and-subscript.md)）。
- 文字スタイルの `underline` か `strikethrough` に、`true`、`false`、表のほかの値を書いた。`weight`、`dash`、`gap`、`offset` が寸法として読めない。0 以下の `weight`、`dash`、`gap` は [G03143](#g03143)、文字列でない値は [G03142](#g03142) である。表に罫線の長さと位置のキーか未知のキーを書いた誤りは [G03136](#g03136)、`dash` と `gap` を使わない線の種類に書いた誤りは [G03144](#g03144) である（[ADR 0270](adr/0270-underline-and-strikethrough.md)）。
- 段落スタイルの `background` か `border` に `true` を書いた（[docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
- 段落スタイルの `align` に九つのほかの値を書いた。`space-before` か `space-after` の負の数と、`end-indent` の負の長さは [G03143](#g03143) である（[docs/adr/0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md)）。
- 段落スタイルの `border-width` を zw で書いた（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。
- 段落スタイルの `border-style` に `solid`、`dashed`、`dotted` のほかの値を書いた。`border-sides` が空の配列か、同じ辺を二度含むか、`before`、`after`、`start`、`end` のほかの値を含む（[docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
- 段落スタイルの `page-break` に `"any"`、`"column"`、`"page"`、`"recto"`、`"verso"` のほかの値を書いた。`keep-with-next` の 5 を超える整数と、`keep-first-lines` か `keep-last-lines` の 0 は [G03143](#g03143)、真偽値でない `keep-all-lines` は [G03142](#g03142) である。段落スタイル `code` にこれらのキーを書いた場合は [G03144](#g03144) である。負の整数は [G02103](#g02103) とする（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）。
- 段落スタイルの `line-adjustment` に `"pull-in-first"` と `"balanced"` のほかの値を書いた。負の `stretch-limit` は [G03143](#g03143)、整数でない `stretch-limit` は [G03142](#g03142) である。段落スタイル `code` にこれらのキーを書いた場合は [G03144](#g03144) である（[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)）。
- 段落スタイルの `shrink-order` か `stretch-order` に、空の内側の配列、内側の配列の中の配列、`word-space`、`middle-dot`、`brackets`、`comma`、`full-stop`、`paragraph-start`、`japanese-western`、`between-characters` のほかの名前を書いたか、同じキーに同じ名前を二度書いた（二度めの位置）。配列でない値と、文字列でも文字列の配列でもない要素は [G03142](#g03142) である。段落スタイル `code` にこれらのキーを書いた場合は [G03144](#g03144) である（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
- 文字スタイルの `background` に `true` を書いた（[golem-driver ADR 0029](golem-driver/adr/0029-inline-code-background.md)）。
- `[code]` の `number` が `{n}` などの差し込みを含まない。`[code.colors]` の未知の字句の種類は [G03136](#g03136) である。
- `[hidden-folio]` の `size` か `gutter` を `zw` で書いたか、寸法として読めない値にした。0 以下の値は [G03143](#g03143) である。`pages` に `unnumbered` と `all` のほかの値を書いた（[golem-driver ADR 0021](golem-driver/adr/0021-hidden-folios.md)）。`gutter` が `size` の半分より小さい誤りは [G03029](#g03029) である。
- 罫線の指定（`[notes.rule]`）で、`length`、`weight`、`space-before`、`space-after` が寸法として読めないか、`weight` が `zw` である。0 以下の `length` と `weight`、負の `space-before` と `space-after` は [G03143](#g03143) である（[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。
- 罫線の指定で、`style` に線の種類の表にない値を書いた。`dash` か `gap` が寸法として読めないか、`zw` である。0 以下の `dash` と `gap` は [G03143](#g03143)、文字列でない `color` は [G03142](#g03142) である（[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。
- 段落スタイルか `[headings.N]` の `rule-before`、`rule-after` に `true` を書いた。表と `false` のほかの型の値は [G03142](#g03142) である（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。
- 見出しの番号の書式に、その見出しの階層より小さくない `{k}` を書いた（`[headings.2]` の `{2}`、`[headings.1]` の `{1}` など）。図版、コードブロック、ノンブルの番号の書式に `{3}` から `{5}` を書いた（[ADR 0188](adr/0188-headings-beyond-level-3.md)）。
- `[headings.N]` の `block-align` に `start`、`center`、`end` のほかの値を書いた（[ADR 0373](adr/0373-heading-block-alignment.md)）。
- `[notes]` の `mark-format` に数の差し込みを書かなかったか、二つ以上書いたか、表にない差し込みか表記の名前を書いたか、`{{`、閉じていない `{`、対応のない `}`、誤ったエスケープ（`\a`、末尾の `\`）を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
- 見出し、図版、コードブロック、ノンブルの番号の書式に、表にない差し込みか表記の名前、閉じていない `{`、対応のない `}`、誤ったエスケープを書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。

### 直し方

メッセージの示すキーと値を直す。

## G03007

style.toml にないマスターページです

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の章の項目の `master` が、`style.toml` にないマスターページを指す。
`style.toml` がないときは、`master` を書いた項目がすべて該当する。
名前ごとに一つだけ出し、順序は章の順で名前が最初に現れた順である。
原稿に構文の誤りがあるときは調べない。

- メッセージ: `style.toml にないマスターページです: <名前>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate`）。位置は `manifest.toml` の先頭である
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)（定めた）。[golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md) が使用済みの番号として触れる

### 主な原因

- `manifest.toml` の章の `master` の綴りを誤った。
- `style.toml` にマスターページを定義していない。

### 直し方

`style.toml` にマスターページを定義するか、名前の綴りを直す。

## G03008

style.toml にないフォントの役割です

- 重大度: エラー
- 状態: 使用中

### 意味

見出し、文字スタイル、段落スタイルの `font` が、`[fonts]` にない役割を指す。
`@style-def` の `font` にも出る。
原稿の `cid` では、評価時に指定された役割を調べ、`font` 引数の値を指す。 [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)
誤りのある定義は捨てる。
組み込みの段落スタイル `code` と文字スタイル `code` の `font` が既定の役割 `code` を指し、`[fonts.code]` がない場合は、この誤りとせず、本文の役割で組む（[G08008](#g08008)、[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。

- メッセージ: `style.toml にないフォントの役割です: <役割>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。`style.toml` の検査の位置は、直すべき値（`font`、`size`、`first-line-indent`、`based-on`、`color`、`kerning` など）の位置であり、その値が書かれていなければそのスタイルなどの表の見出しの位置である。ファイルの中の定義（`@style-def`）は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその `@style-def` の行になる
- ADR: [golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)（定めた）、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（段落スタイルに広げた）、[docs/adr/0014](adr/0014-in-file-settings.md)（ファイルの中の定義に広げた）。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- 見出し、文字スタイル、段落スタイルの `font` に、`[fonts]` にない役割を書いた。

### 直し方

`[fonts.<役割>]` を定義するか、役割の名前を直す。

## G03009

@import の形が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`@import` の引数が、`パス * as 名前空間` と `パス { 名前, … }` のどちらの形でもない（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。
名前空間つきの形は、ちょうど四つの位置引数「語か文字列」「語 `*`」「語 `as`」「語」の並びである。
名前を並べた形は、パスの後ろの語を語の境目と語の中の `{`、`}`、`,` で区切った字句が、`{`、項目、（`,`、項目）の繰り返し、`}` の順に並ぶものである。
名前のない並び（`{ }`）、最後の名前の後の `,`、`,` のない名前の並び（`{ a b }`）、二つの形を混ぜたもの（`* { a }`、`{ a } as ns`）、`*` だけのものも、この誤りである。
並びの各項目は、名前一つか `元の名前 as 別名` で、字句を位置で読む（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
項目の一つ目の字句は `as` であっても元の名前で、二つ目の字句が `as` なら三つ目の字句が `as` であっても別名であり、その後には `,` か `}` が来なければならない。
そのため、別名の無い `{ a as }`、別名の後に字句の続く `{ a as b as c }`、`{ as as }` もこの誤りである。
キーワード引数、式やコマンドの引数、引数の数の違いは、すべてこの誤りである。
`*` のない `パス as 名前空間` は、この誤りではなく [G03295](#g03295) である。
展開（`*[式]`、`**[式]`）を書いた `@import` もこの誤りである。
プロジェクトの外のファイルを評価するときも、展開せずに書いたままの引数を調べるので、同じくこのコードになる（[docs/adr/0142](adr/0142-import-arguments-are-not-spread.md)）。
展開の式は評価しないので、式の中の誤りは出さない。

- メッセージ: `@import は「@import パス * as 名前空間」か「@import パス { 名前, 名前 as 別名, … }」の形で書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Imports`）。プロジェクトの外のファイルを評価するときは、golem-eval の `Golem.Eval.File.Block` が同じ関数で調べる。位置はその `@import` のブロック全体である
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)（定めた）、[docs/adr/0142](adr/0142-import-arguments-are-not-spread.md)、[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)（二つの形にした）、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)（別名を足した）。[golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md) と [golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md) が使用済みの番号として触れる

### 主な原因

- `@import` の引数を二つの形のどちらでも書かなかった。
- 名前の並びの `,` を落としたか、最後の名前の後に `,` を書いた。

### 直し方

`@import vars.gm * as v` か `@import vars.gm { price, rate }` のように書く。

## G03010

フォントのファイルがないので、HTML と EPUB に同梱しません

- 重大度: dev では警告、prod ではエラー
- 状態: 使用中

### 意味

`fonts = "embed"` の HTML か EPUB を作るときに、`[fonts]` が指すフォントのファイルがない。
既定の `fonts = "generic"` の HTML と EPUB はフォントを同梱しないので、ファイルの有無を調べず、このコードを出さない（[docs/adr/0423](adr/0423-generic-font-families-for-html-and-epub.md)）。
パスがプロジェクトの外を指すときは、このコードではなく [G03279](#g03279) である。
そのフォントを同梱せず、`@font-face` も書かずに出力する。
prod では HTML と EPUB を書かない。
LSP は出さない。

- メッセージ: `フォントのファイルがないので、HTML と EPUB に同梱しません: <パス>`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver`）
- ADR: [golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)。[docs/adr/0423](adr/0423-generic-font-families-for-html-and-epub.md) は、このコードを `fonts = "embed"` の出力だけに限った

### 主な原因

- `style.toml` の `[fonts]` のパスの綴りを誤った。
- フォントのファイルを置いていない。`golem new --no-fonts` で作ったプロジェクトで起きる。

### 直し方

フォントのファイルを置くか、`[fonts]` のパスを直す。
フォントを同梱しなくてよければ、`manifest.toml` のその出力の `fonts` を消すか `"generic"` にする。

## G03011

段落スタイルの文字の大きさが版面の文字の大きさを超えます

- 重大度: エラー
- 状態: 使用中

### 意味

段落スタイルの解決した `size` が、`[page.grid]` の文字の大きさを超える。

- メッセージ: `段落スタイルの文字の大きさが版面の文字の大きさを超えます: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。`style.toml` の検査の位置は、直すべき値（`font`、`size`、`first-line-indent`、`based-on`、`color`、`kerning` など）の位置であり、その値が書かれていなければそのスタイルなどの表の見出しの位置である。ファイルの中の定義（`@style-def`）は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその `@style-def` の行になる
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- 段落スタイルの `size` を、`[page.grid]` の文字の大きさより大きくした。`based-on` で継いだ値も含む。

### 直し方

段落スタイルの `size` を版面の文字の大きさ以下にする。

## G03012

段落の最初の行が版面の外に出ます

- 重大度: エラー
- 状態: 使用中

### 意味

段落スタイルの `indent` と `first-line-indent` の和が負になる。

- メッセージ: `段落の最初の行が版面の外に出ます。indent と first-line-indent の和を 0 以上にしてください: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。`style.toml` の検査の位置は、直すべき値（`font`、`size`、`first-line-indent`、`based-on`、`color`、`kerning` など）の位置であり、その値が書かれていなければそのスタイルなどの表の見出しの位置である。ファイルの中の定義（`@style-def`）は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその `@style-def` の行になる
- ADR: [docs/adr/0006](adr/0006-paragraph-indent.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- ぶら下げのために負の `first-line-indent` を書いたが、`indent` が足りない。

### 直し方

ぶら下げの分だけ `indent` を大きくし、`indent` と `first-line-indent` の和を 0 以上にする。

## G03013

style.toml のスタイルの参照が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`based-on` が存在しないスタイルを指すか、文字スタイルの `color` が `[color.swatches]` にない。
`based-on` の循環は [G03147](#g03147)、`body` の `based-on` と `based-on` の `code` は [G03148](#g03148) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
罫線の指定の `color` が `[color.swatches]` にない場合も、この誤りとする。
区切りの `character-style` が文字スタイルにないか、区切りの罫線の `color` が `[color.swatches]` にない場合、グラデーションの停止点のスウォッチが `[color.swatches]` にない場合、`[paths]` の `fill` のグラデーションが宣言にない場合も、この誤りとする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md) が [G03006](#g03006) から移した）。
正規表現スタイルの `style` が文字スタイルにないか、`@style-def regex` の段落スタイルがない場合も、この誤りとする。
`[notes]` の `mark-style` か `body-mark-style` が文字スタイルにない場合も、この誤りとする（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
`[notes]` の `body-style` か `heading-style` が段落スタイルにない場合も、この誤りとする（[ADR 0366](adr/0366-note-body-styles.md)）。
`[lists]` の `marker-style` が存在しない文字スタイルを指す場合も、このエラーを出す（[Golem ADR 0363](adr/0363-list-marker-style.md)）。
段落スタイルの `next-style` が段落スタイルにないか、`initial-style` が文字スタイルにない場合も、この誤りとする（[Golem ADR 0374](adr/0374-paragraph-style-controls.md)）。
`[sidenotes]` の `marker-style` が存在しない文字スタイルを指す場合も、このエラーを出す（[Golem ADR 0371](adr/0371-sidenote-marker-style.md)）。
`[composition.ruby]` の `reading-style` が存在しない文字スタイルを指す場合も、このエラーを出す（[Golem ADR 0369](adr/0369-ruby-reading-style.md)）。
マスターページの `running-head` か `folio` の `character-style` が存在しない文字スタイルを指す場合も、このエラーを出す（[Golem ADR 0364](adr/0364-running-head-folio-style.md)）。
`[figures]` の `number-style` か `title-style` が存在しない文字スタイルを指す場合も、このエラーを出す。
理由は `[figures] の number-style の文字スタイルがありません: <名前>` か `[figures] の title-style の文字スタイルがありません: <名前>` である（[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)）。
段落スタイルの `aki-set` と、アキ量のセットの `based-on` が存在しないセットを指す場合も、この誤りとする。

- メッセージ: `style.toml のスタイルの参照が不正です: <理由>`（ファイルの中の定義では `@style-def のスタイルの参照が不正です: <理由>`）。正規表現スタイルの理由は `正規表現スタイルの文字スタイルがありません: <名前>` か `正規表現スタイルの段落スタイルがありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`style.toml` の検査の位置は、直すべき値（`font`、`size`、`first-line-indent`、`based-on`、`color`、`kerning` など）の位置であり、その値が書かれていなければそのスタイルなどの表の見出しの位置である。ファイルの中の定義（`@style-def`）は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその `@style-def` の行になる
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（正規表現スタイルの参照は [docs/adr/0015](adr/0015-regex-styles.md)、アキ量のセットの参照は [docs/adr/0019](adr/0019-aki-settings.md)）。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた。[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md) が循環と禁じられた `based-on` を分け、区切り、グラデーション、パスの参照をここに移した

### 主な原因

- `based-on` が存在しないスタイルを指す。
- 文字スタイルの `color` が `[color.swatches]` にない。
- 文字スタイルの `background` が `[color.swatches]` にない（[golem-driver ADR 0029](golem-driver/adr/0029-inline-code-background.md)）。
- 文字スタイルの `underline` か `strikethrough` の `color` が `[color.swatches]` にない（[ADR 0270](adr/0270-underline-and-strikethrough.md)）。
- 正規表現スタイルの `style` に、組み込みにも `style.toml` にも同じファイルの `@style-def character` にもない文字スタイルを書いた。
- `@style-def regex` の二つ目の引数に、ない段落スタイルを書いた。
- `[notes]` の `mark-style` か `body-mark-style` に、組み込みにも `style.toml` にもない文字スタイルを書いた。理由は `[notes] の mark-style の文字スタイルがありません: <名前>` か `[notes] の body-mark-style の文字スタイルがありません: <名前>` である。`[notes]` は本に一つなので、`@style-def` の文字スタイルは指せない。
- `[notes]` の `body-style` か `heading-style` に、組み込みにも `style.toml` にもない段落スタイルを書いた。理由は `[notes] の body-style の段落スタイルがありません: <名前>` か `[notes] の heading-style の段落スタイルがありません: <名前>` である。`[notes]` は本に一つなので、`@style-def` の段落スタイルは指せない。
- 段落スタイルの `aki-set` か、`[aki-sets.<名前>]` の `based-on` が、存在しないセットを指す。
- 段落スタイルの `next-style` に、組み込みにも `style.toml` にも同じファイルの `@style-def paragraph` にもない段落スタイルを書いたか、`initial-style` に、同じくどこにもない文字スタイルを書いた。理由は `段落スタイル <名前> の next-style の段落スタイルがありません: <名前>` か `段落スタイル <名前> の initial-style の文字スタイルがありません: <名前>` である。
- マスターページの `running-head` か `folio` の `character-style` に、組み込みにも `style.toml` にもない文字スタイルを書いた。理由は `マスター <名前> の running-head の文字スタイルがありません: <名前>` か `マスター <名前> の folio の文字スタイルがありません: <名前>` である。マスターページは本に共通なので、`@style-def` の文字スタイルは指せない。
- 段落スタイルの `background` が `[color.swatches]` にない（[docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
- 段落スタイルの `border`、`[code]` の `line-number-color`、`highlight`、`added`、`removed`、`[code.colors]` の値が `[color.swatches]` にない（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。
- 罫線の指定（`[notes.rule]`）の `color` が `[color.swatches]` にない。メッセージの理由は `[notes.rule] の color のスウォッチがありません: <名前>` である（[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。
- 区切りの `character-style` に無い文字スタイルを、区切りの罫線の `color` に無いスウォッチを書いた。理由は `区切りの文字スタイルがありません: <名前>` か `区切りの罫線のスウォッチがありません: <名前>` である。
- グラデーションの停止点に無いスウォッチを書いたか、`[paths]` の `fill` に宣言の無いグラデーションを書いた。理由は `停止点のスウォッチがありません: <名前>` か `グラデーションの名前がありません: <名前>` である（[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)）。
- 段落スタイルか見出しの罫線の `color` が `[color.swatches]` にない。理由は `段落スタイル <名前> の罫線の color のスウォッチがありません: <名前>` か `見出し <階層> の罫線の color のスウォッチがありません: <名前>` である（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)、[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。

### 直し方

理由の示すスタイルの `based-on`、`color`、`aki-set`、`next-style`、`initial-style`、マスターページの `character-style`、正規表現スタイルの `style` か段落スタイルの名前、アキ量のセットの `based-on` を直す。
誤りのある正規表現スタイルの組だけを捨て、ほかの組は適用する。

## G03014

柱の内容が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のマスターページの `running-head` の内容が、決まった語彙のどれでもないか、書式が正しくない。
`content`、`even`、`odd` の書き方の組み合わせの誤りは、このコードではなく [G03149](#g03149) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
値は語彙の文字列か、書式の文字列の配列である。
位置は誤った値の位置である。

- メッセージ: 語彙の誤りは `柱の内容が正しくありません: <値>。heading.<階層>.short か heading.<階層>.numbered（末尾に .last を付けられます）、title、none のどれかを、content に一つ、または even と odd の両方に書いてください`。書式の誤りは `柱の書式が正しくありません: <理由>`。どちらも誤った箇所の経路を添える。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-driver ADR 0014](golem-driver/adr/0014-running-heads.md)、[golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)、[ADR 0188](adr/0188-headings-beyond-level-3.md)（見出しの階層を 1 から 6 に限った）

### 主な原因

- 内容の値の綴りを誤った（`heading.1.long`、`chapter` など）。
- 見出しの階層に 0、7 以上、数でないものを書いた。階層は 1 から 6 である（[ADR 0188](adr/0188-headings-beyond-level-3.md)）。
- 書式を配列でなく文字列で書いた（`"{meta.title}　{heading.1.short}"`）。
- 書式の `{` を閉じていないか、文字の `}` を `\}` と書いていないか、`{}` を書いたか、`\` の後に `{`、`}`、`\` のほかの字を書いたか、行の末尾に `\` を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
- 差し込みに表記を書いた（`{heading.1.short:kanji}`）。
- 表にない差し込み（`{heading.1.long}`、`{meta.author}`、`{chapter}` など）か、配列の `{meta.creators}` を書いた。
- 空の配列、空の文字列の行、改行を含む行、文字列でない行を書いた。

### 直し方

`content = "heading.1.short"` のように、内容を語彙のとおりに書く。
書式は `content = ["{meta.title}　{heading.1.short}"]` のように文字列の配列で書き、配列の要素ごとに一行とする。
柱を出さないページには `none` を書くか、`running-head` のないマスターページを使う。

## G03015

正規表現を解釈できません

- 重大度: エラー
- 状態: 使用中

### 意味

正規表現スタイルの `pattern` が、Golem の正規表現の方言（InDesign の方言の部分集合）にない構文を含むか、正規表現として誤っている。
部分集合の外の構文は、黙って別の意味に読まずにこの誤りとする。
照合器の上限（10000 命令と、65535 回の繰り返し）を超える正規表現は、このコードではなく [G03151](#g03151) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `正規表現を解釈できません: <理由>（<段落スタイル> の <n> 番目の正規表現の <位置> 字目）`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、照合器は golem-regex の `Golem.Regex`）。`style.toml` の検査の位置は、その正規表現スタイルの `pattern` の値の位置である。ファイルの中の `@style-def regex` は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその行になる
- ADR: [docs/adr/0015](adr/0015-regex-styles.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- 後方参照（`\1`、`\k<...>`）、名前付きの群、アトミックな群、所有的な量指定子（`*+` など）、条件、コメントの群を書いた。
- 先頭でない位置に `(?i)` を書いたか、ほかのフラグ（`(?s)`、`(?m)`、`(?x)`、`(?-i)`）を書いた。
- 方言の表にない英字のエスケープ（`\h`、`\Q`、`\A` など）か、文字体系の `\p{Han}` を書いた。
- 長さが一つに決まらない後読み（`(?<=a+)` など）を書いた。
- InDesign の `~` のメタ文字（`~m` など）を写した。
- 括弧が閉じていないか、範囲の両端が逆か、`{n,m}` の `n` が `m` より大きい。

### 直し方

理由と位置の示す箇所を直す。
文字の `~` は `\~` と書く。
和文の文字体系は `[\x{4E00}-\x{9FFF}]` のように符号位置の範囲で書く。
長さの異なる候補を持つ後読みは、候補ごとの後読みに分けて並べる（`(?<=ab|c)x` は `(?:(?<=ab)|(?<=c))x` と書く）。
`@style-def regex` の文字列の中では、正規表現の `\` を `\\` と書く。

## G03016

manifest.toml がありません

- 重大度: エラー
- 状態: 使用中

### 意味

プロジェクトのルートに `manifest.toml` がない。
章や `@import` が指すファイルがないときは [G03002](#g03002) とする。

- メッセージ: `manifest.toml がありません`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`）。ファイルがないので、位置は表示されない
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)

### 主な原因

- プロジェクトのルートでない場所で `golem` を実行した。
- `manifest.toml` を置いていないか、名前の綴りを誤った。

### 直し方

`golem` をプロジェクトのルートで実行しているかを確かめる。
新しいプロジェクトは `golem new` で作る。

## G03017

判型が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[page]` の `size` が、判型の表の名前でもなく、寸法として読める `{ width, height }` でもない。
`width` か `height` の欠けは [G03152](#g03152)、0 以下か `zw` の寸法は [G03153](#g03153)、`size` の表の知らないキーは [G03136](#g03136) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は `size` の値の位置である。

- メッセージ: `未知の判型です: <名前>。表にない判型は size = { width = "…", height = "…" } で書きます`、`長さの書き方が不正です: <値>（13Q や 20mm のように書きます）`、または寸法の型の誤りの TOML のスキーマの文言。どれも誤った箇所の経路を添える。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-project ADR 0005](golem-project/adr/0005-page-size-by-dimensions.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- 判型の表にない名前を書いたか、名前の綴りを誤った。
- 寸法に単位を書き忘れた（`width = "148"`）。

### 直し方

表の名前（`"A4"`、`"A5"`、`"A6"`、`"B5"`、`"B6"`、`"四六判"`、`"菊判"`、`"新書判"`、`"mass-market"`）を書くか、`size = { width = "148mm", height = "210mm" }` のように寸法で書く。
単位は `mm`、`pt`、`Q`、`H`、`in` とし、`zw` は使わない。

## G03018

マスターページの位置が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[masters.<名前>]` の `running-head` か `folio` の `position` が、`top-` または `bottom-` に `outside`、`inside`、`center`、`left`、`right` を続けた位置でない。
左右固定モードでは `inside` と `outside` を含む位置も、このコードで拒む（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
未使用のマスターも対象である。
`style.toml` を読むときに検査するので、ターゲットにかかわらず、`golem check` と LSP も報告する。
位置は `position` の値の位置である。

- メッセージ: `未知の位置です: <位置>`。誤った箇所の経路を添える。左右固定モードの禁止値は `左右固定モードでは柱とノンブルの inside と outside を使えません。left、right、center を使います（masters.<名前>.<running-head または folio>.position）`。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- `position` の綴りを誤った。
- `middle` や `top` のように、表にない位置を書いた。

### 直し方

`position` に上の値を書く。
左右固定モードでは、`top-left`、`bottom-right` のように `left`、`right`、`center` を使う。

## G03019

見出しの running-head は廃止しました

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[headings.<階層>]` に `running-head` を書いた。
柱に使う見出しは、マスターページの `running-head` の内容で決める。

- メッセージ: `[headings.<l>] の running-head は廃止しました。柱に使う見出しは [masters.<名前>] の running-head の content で指定してください`。誤った箇所の経路を添える。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-driver ADR 0014](golem-driver/adr/0014-running-heads.md)

### 主な原因

- 以前の `style.toml` の `[headings.1]` の `running-head = true` が残っている。

### 直し方

`[headings.<階層>]` の `running-head` の行を消し、マスターページの `running-head` に `content = "heading.1.short"` のように柱に出す見出しの階層を書く。

## G03020

アキの量の指定が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[aki-sets.<名前>]` に書いたアキの量が読めないか負であるか、`[aki-sets]` の中の値の型が正しくない。
次の原因は、このコードではなく別のコードになる（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
量の順序の誤りは [G03154](#g03154)、クラスの誤りは [G03155](#g03155)、組み込みのセットと同じ名前は [G03156](#g03156)、寸法の欄のアキの量の名前は [G03157](#g03157)、`[aki-sets]` の知らないキーは [G03136](#g03136) である。

- メッセージ: `アキの量の指定が正しくありません: <理由>`。理由は `アキの量として読めません: <値>`、`アキの量は "四分" や "25%" のように文字列で書きます` などである。誤った箇所の経路を添える。`[aki-sets]` の中の型の誤りは、TOML のスキーマの文言になる。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。位置は誤った値の位置である
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- 規則の `optimum`、`minimum`、`maximum` に、読めない量や負の量を書いた。
- 量を数で書いた。

### 直し方

量は `"四分"`、`"0.25zw"`、`"25%"` のように書く。

## G03021

文字の送りの欄の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

文字スタイルか段落スタイルの `kerning`、`tracking`、`proportional-metrics`、`baseline-shift`、`punctuation-width` の値が正しくない。
`[composition.ruby]` の `base-tracking` と `[composition.tate-chu-yoko]` の `tracking` の値が正しくないときも、`tracking` と同じくこのコードになる（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。
`style.toml` の `[character-styles.<名前>]` と `[paragraph-styles.<名前>]` にも、ファイルの中の定義（`@style-def`）にも出る。
`kerning = "optical"` もこのコードになる。
オプティカルカーニングは v2 以降に回した。

- メッセージ: `<欄> の値が正しくありません: <値>`。`tracking` と `base-tracking` の範囲の外では `（-1000 から 10000 までです）` を添える。`kerning = "optical"` は `v1 ではオプティカルカーニングを使えません（<文字スタイル|段落スタイル> <名前> の kerning）`。値の型の誤りは、`character-styles.<名前>.kerning には文字列を書きます（整数が書かれています）` のように文言の中に経路を書く（`@style-def` では経路は `kerning` だけになる）。そのほかの文言には誤った箇所の経路を添える。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`style.toml` の検査の位置は、直すべき値（`font`、`size`、`first-line-indent`、`based-on`、`color`、`kerning` など）の位置であり、その値が書かれていなければそのスタイルなどの表の見出しの位置である。ファイルの中の定義は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその `@style-def` の行になる
- ADR: [docs/adr/0020](adr/0020-indesign-character-features.md)、`punctuation-width` は [ADR 0302](adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)。[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md) が値の型の誤りの文言を日本語にした。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- `kerning` に `metrics`、`japanese-equal-width`、`none` のほかの値を書いた。
- `kerning = "optical"` と書いた。
- `tracking` が -1000 から 10000 までの整数でない。
- `[composition.ruby]` の `base-tracking` か `[composition.tate-chu-yoko]` の `tracking` が -1000 から 10000 までの整数でない。
- `proportional-metrics` が真偽値でない。
- `baseline-shift` が `"1pt"` や `"-0.25zw"` のような寸法として読めない。
- `punctuation-width` が `"full-width"` でも `"font"` でもない。

### 直し方

`kerning` は `metrics`、`japanese-equal-width`、`none` のどれかにする。
オプティカルカーニングの代わりには `metrics` を使う。
`tracking` は -1000 から 10000 までの整数（文字の大きさの 1/1000 が単位）で、`proportional-metrics` は `true` か `false` で、`baseline-shift` は符号付きの寸法で、`punctuation-width` は `"full-width"` か `"font"` で書く。

## G03022

リストの書式が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[lists]` の `bullets`、`numbers`、`gap` のどれかが正しくない。
メッセージがどの欄の誤りかを示す。
`[lists]` の知らないキーは、このコードではなく [G03136](#g03136) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `[lists] の <欄> が正しくありません: <理由>`。理由は `空の配列です`、`空の文字列があります`、`番号の差し込みがありません`、`番号の差し込みが二つ以上あります`、`表にない差し込みです: {x}`、`表にない表記です: {n:x}。…`、`閉じていない { があります。文字の { は \{ と書きます`、`寸法として読めません`、`負の寸法です` など。誤った箇所の経路を添える。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。位置は誤ったキーの値の位置である
- ADR: [golem-driver ADR 0013](golem-driver/adr/0013-list-indents.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- `bullets` か `numbers` を空の配列にしたか、空の文字列を書いた。
- `numbers` の書式に番号の差し込みを書かなかったか、二つ以上書いたか、表にない差し込みか表記の名前を書いた。
- 文字の `{` と `}` を、`\{` と `\}` と書かなかったか、`\` の後に `{`、`}`、`\` のほかの字を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
- `gap` が寸法として読めないか、負である。

### 直し方

`bullets` には印の文字列を、`numbers` には `"{n}."` や `"({n:lower-alpha})"` のように差し込みをちょうど一つ含む書式を、一つ以上書く。
差し込みは `{n}` か `{n:<表記>}` にし、表記は docs/specifications.md の表記の表の名前（`arabic`、`kanji`、`circled` など）にする。
`gap` は `"0.5zw"` のように 0 以上の寸法で書く。

## G03023

style.toml がないので、既定の体裁で組みます

- 重大度: お知らせ
- 状態: 使用中

### 意味

プロジェクトルートに `style.toml` がない。
`style.toml` がなくても HTML、EPUB、プレーンテキストは組めるので、既定の体裁で組まれていることに気づきにくい。
PDF はフォントの設定がないので [G08007](#g08007) で止まるが、そのときもこのお知らせを出す。
位置は `manifest.toml` の先頭である。

- メッセージ: `style.toml がないので、既定の体裁で組みます`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)

### 主な原因

- `style.toml` を置かずにプロジェクトを作った。
- `style.toml` を別の名前で保存した、または別のディレクトリに置いた。

### 直し方

既定の体裁でよいなら、直す必要はない。
`silence-notices` に `"G03023"` を加えると、このお知らせを出さなくなる。
体裁を決めるなら、プロジェクトルートに `style.toml` を置く。
`golem new` で作ったプロジェクトの `style.toml` が雛形になる。

## G03024

抑制の一覧に抑制できないコードがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[diagnostics]` の抑制の一覧（`silence-notices` か `silence-info`）に、その一覧では抑制できないコードを書いた。
`silence-notices` に書けるのはお知らせのコードだけであり、`silence-info` に書けるのは情報のコードだけである。
エラーと警告のコード、廃止したコード、存在しないコードはこのエラーになる。
もう一方の一覧に書くコードは [G03159](#g03159)、コードの形でない文字列（`"g262"`、`"all"`、4 桁の古い形の `"G0262"` など）と文字列でない値は [G03158](#g03158) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
抑制できないことを、黙って無視せずに伝える。
位置は一覧の値の中のそのコードである。
誤った要素が複数あれば、それぞれに出す。

- メッセージ: `抑制できるのはお知らせのコードだけです: <コード>`（`silence-notices` の誤り）、`silence-info に書けるのは情報のコードだけです: <コード>`（`silence-info` の誤り）。どのメッセージにも、[G03001](#g03001) と同じく ` (diagnostics.silence-notices[0])` のように経路を後ろに添える（[golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md)）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[docs/adr/0061](adr/0061-five-digit-diagnostic-codes.md)（コードの形）、[docs/adr/0104](adr/0104-info-severity.md)（`silence-info`）、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（コードの形の誤りと一覧の取り違えを分けた）

### 主な原因

- 警告やエラーを止めるつもりで、そのコードを書いた。
- Golem のバージョンを上げて、書いてあったお知らせのコードが廃止になった。

### 直し方

そのコードを一覧から消す。
エラーと警告は抑制できないので、原因を直す。
一覧の値そのものが配列でない場合（`silence-notices = "all"` など）は [G03137](#g03137) になる。
すべてのお知らせを一度だけ止めたい場合は、コマンドに `--no-notices` を付ける。

## G03025

[index] の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[index]` の `columns` が 1 以上の整数でないか、`column-gap` が寸法として読めないか負であるか、`section-headings` が真偽値でない（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
位置はその値である。
`[index]` の未知のキーは [G03136](#g03136) である。

- メッセージ: `[index] の columns は 1 以上の整数です`、`[index] の column-gap が正しくありません`、`[index] の section-headings は真偽値です` のいずれか。誤った箇所の経路を添える。
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [docs/adr/0025](adr/0025-index-columns.md)。位置は [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md) が定めた

### 主な原因

- `columns` に 0 や負の数、小数、文字列（`"2"`）を書いた。
- `column-gap` に負の寸法か、単位のない値を書いた。
- `section-headings` に `"false"` のような文字列を書いた。

### 直し方

`columns` は `2` のように 1 以上の整数で、`column-gap` は `"2zw"` のように 0 以上の寸法で、`section-headings` は `true` か `false` で書く。

## G03026

参考文献のファイルを読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `bibliography` に並べたファイルがない。
JSON として読めないファイルは [G03160](#g03160)、最上位が配列でないファイルは [G03161](#g03161) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
重大度はプロファイルで変わらない。
位置は `manifest.toml` の `bibliography` のそのファイルの値（配列なら、その要素）の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
パスの形の誤り（URL、絶対パス、ルートの外）は [G03003](#g03003) とする。
読めなかったファイルの項目はないものとして評価を続けるので、そのファイルの文献を引く `[cite ...]` には [G02021](#g02021) も出る。
G03026 はそれらの後に並ぶ。

- メッセージ: `参考文献のファイルがありません: <パス>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.loadBibliography`）。`golem check` とどのターゲットのビルドも出す
- ADR: [golem-doc ADR 0004](golem-doc/adr/0004-bibliography-formatting.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- `bibliography` のパスの綴りを誤ったか、ファイルを置いていない。

### 直し方

パスとファイルの置き場所を確かめる。

## G03027

章末の注の番号が章の中で重なります

- 重大度: 警告
- 状態: 使用中

### 意味

注を章の末尾にまとめる出力で、章の注の一覧の中に同じ番号が二度現れる。
`[notes]` の `numbering` が `"file"` で、マニフェストの二つ以上のファイルからなる章の、二つ以上のファイルに注があるときに出る。
注を章の末尾にまとめる出力は、`placement = "chapter-end"` の PDF と、`placement` によらず HTML、EPUB、プレーンテキストである。
ターゲットが PDF だけで `placement` が `"page-foot"` なら出さない。
出力は止めず、重なった番号のまま組む。
HTML と EPUB では、注の id に章の中のファイルの順番を入れて（`note-2-1` など）、一つの文書の中で id が重ならないようにする。

章末の注（`[endnote]`）も、同じ規則で出す（[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
`[endnotes]` の `numbering` が `"file"` で、二つ以上のファイルからなる章の、二つ以上のファイルに章末の注があるときに出る。
章末の注はどの出力でも章の末尾にまとめるので、ターゲットによらず出す。
HTML と EPUB の id は `endnote-2-1` などになる。
脚注と章末の注の両方が重なる章では、それぞれに一度ずつ出す。

- メッセージ: `章末の注の番号が章の中で重なります（<章の最初のファイル>）。[notes] の numbering を "chapter" にしてください`（章末の注では `[endnotes] の numbering`）
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver.chapterNoteDiagnostics`）。位置は、その章で注を持つ二つ目のファイルの最初の注である。`golem check` とビルドが出す
- ADR: [golem-driver ADR 0026](golem-driver/adr/0026-chapter-end-notes.md)、[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)

### 主な原因

- 一つの章を複数のファイルに分け、`[notes]` か `[endnotes]` の `numbering` を `"file"` にした。

### 直し方

メッセージが示す表の `numbering` を `"chapter"`（既定）か `"book"` にする。

## G03028

manifest.toml に出力に書けない文字があります

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の文字列の値（`[metadata]` の `title`、`publisher`、`creators` の `name` など、どのテーブルの文字列も）に、出力に書けない文字がある。
出力に書けない文字は、U+0000 から U+001F のうちタブ、改行、復帰以外と、U+FFFE、U+FFFF、サロゲートの符号位置である（[G02089](#g02089) と同じ）。
TOML の文字列に生の制御文字は書けないので、これに当たるのは `\u0001` のようなエスケープである。
スキーマの検査の前に検査し、一つでもあればマニフェストを読まない。
一つの文字列に複数あれば最初の一つを述べ、文字列ごとに一つ出す。
位置は、その値の TOML の位置である。
dev と prod の両方でエラーであり、LSP も同じく出す。
原稿の文字列は [G02089](#g02089)、参考文献の CSL-JSON のファイルは [G03108](#g03108) とする。

- メッセージ: `<キーの経路> に出力に書けない文字（<符号位置>）があります`（例: `metadata.title に出力に書けない文字（U+0001）があります`）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0042](adr/0042-control-characters-and-glob-metacharacters.md)

### 主な原因

- 書名や著者名に、`\u0001` のような制御文字のエスケープを書いた。

### 直し方

メッセージの経路の値から、その文字のエスケープを消す。

## G03029

隠しノンブルが仕上がりの線を越えます

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[hidden-folio]` の `gutter` が `size` の半分より小さい（`2 × gutter < size`）。
隠しノンブルの数字の列は、ノドの仕上がりの線から `gutter` の距離にある中心線から、左右に `size` の半分ずつの幅を持つとして測るので、列がノドの仕上がりの線を越える。
フォントの字の送りは使わず、実際の数字の幅より広い `size` で測る（[G07050](#g07050) と同じ）。
`style.toml` をスキーマのとおりに読めた後の検査であり、ほかの検査の誤り（[G03011](#g03011) など）と一緒に出す。
TOML として読めないか、スキーマに合わない（[G03006](#g03006) などで読み込みが止まる）ときは検査しない。
`enabled`、`--marks`、ターゲットによらず検査する。
位置は `gutter` の値で、`gutter` を書かず `size` だけを書いた場合は `size` の値である。
値はどれも mm で、小数第 2 位まで、等距離なら偶数の側へ丸めて書く（[docs/adr/0103](adr/0103-single-place-for-unit-conversions.md)）。
`<下限>` は、検査を通る `gutter` のうち 0.01mm の倍数で最も小さい値、`<上限>` は、検査を通る `size` のうち 0.01mm の倍数で最も大きい値であり、どちらも `style.toml` の寸法と同じ丸めで sp に直して求める。
二つは 0.01mm の倍数なので、丸めずに書かれる。
diagnostic の事実（JSON の `facts`）に、`gutter`、`size`、`min-gutter`、`max-size` を sp の整数で持つ。

- メッセージ: `[hidden-folio] の gutter（<gutter>）が size（<size>）の半分（<半分>）より小さいため、隠しノンブルの数字が仕上がりの線を越えます（gutter を <下限> 以上にするか、size を <上限> 以下にします）`（例: `size = "6pt"`、`gutter = "2pt"` では `[hidden-folio] の gutter（0.71mm）が size（2.12mm）の半分（1.06mm）より小さいため、隠しノンブルの数字が仕上がりの線を越えます（gutter を 1.06mm 以上にするか、size を 1.41mm 以下にします）`）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-driver ADR 0041](golem-driver/adr/0041-hidden-folio-overlap-check-by-size.md)

### 主な原因

- `[hidden-folio]` の `gutter` を小さくしすぎた。
- `[hidden-folio]` の `size` を大きくしすぎた。

### 直し方

`[hidden-folio]` の `gutter` を大きくするか、`size` を小さくする。
メッセージの下限か上限の値をそのまま `"1.06mm"` のように書けば、検査を通る。

## G03100

表のセルは字下げを掛けないので、`<スタイル>.<キー> = <値>` は効果がありません

- 重大度: お知らせ
- 状態: 使用中

### 意味

組み込みの段落スタイル `table` に、値が 0 の `indent`、`first-line-indent`、`end-indent`（`"0zw"`、`"0mm"`、`"-0pt"` など）を書いた。
表のセルは字下げをしない（組み込みの定義が字下げ 0 を持つ）ので、書いた値は組版を変えない（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
`caption` と `sidenote` の字下げはキャプションと傍注の本文に掛かるので、値が 0 でもこのお知らせは出さない（[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)）。
0 でない値は [G03006](#g03006) のエラーである。
`style.toml` では位置は値で、`style.toml` を読めた後に出す。
ファイルの中の定義（`@style-def`）では、位置はそのキーの引数で、評価（golem-eval の `Golem.Eval.Settings`）が出す。
`<値>` は書いたとおりの値である（`style.toml` では `"0zw"` のように引用符を付ける）。

- メッセージ: `表のセルは字下げを掛けないので、<スタイル>.<キー> = <値> は効果がありません`（例: `表のセルは字下げを掛けないので、table.indent = "0zw" は効果がありません`）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、golem-evaluate の `Golem.Evaluate`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [golem-driver ADR 0043](golem-driver/adr/0043-caption-sidenote-do-not-inherit-indent.md)、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)。お知らせにしたのは実装のときのメンテナーの判断である

### 主な原因

- `body` の字下げを打ち消すつもりで、`table` に字下げ 0 を書いた。

### 直し方

そのキーを消す。
`silence-notices` に `"G03100"` を加えると、このお知らせを出さなくなる。

## G03101

[functions.requires] に知らない要求の種類があります

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[functions.requires]` に、要求の一覧にない種類のキーを書いた。
v1 の要求の種類は `file` だけである。
`.emet` のシグネチャに知らない種類を書いたときは [E05100](#e05100) である。
二つは原因が同じ種類の誤りだが、直す人とファイルが違うので、コードを分ける。
位置はそのキーである。

- メッセージ: `[functions.requires] に知らない要求の種類があります: <キー>（使える種類: file）`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)

### 主な原因

- `net` のように、一覧にない要求を許そうとした。
- `file` の綴りを誤った（`files` など）。

### 直し方

キーを `file` にするか、消す。

## G03102

[functions.requires] の file のファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[functions.requires]` の `file` に書いたファイルがない。
ファイルは、関数を呼ぶかどうかによらず、プロジェクトを読み込む時点で読むので、関数を一つも呼ばない本でもこの誤りになる。
位置は `manifest.toml` の `[functions] requires` の `file` の配列のその要素の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
パスの形の誤り（URL、絶対パス、プロジェクトのルートの外）は [G03003](#g03003)、大文字と小文字だけが違う二つのパスは [G03004](#g03004) である。

- メッセージ: `[functions.requires] の file のファイルがありません: <パス>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.Functions`）
- ADR: [docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- パスを誤った。
- ファイルを移したか、消した。

### 直し方

ファイルを置くか、パスを直す。

## G03108

参考文献のファイルに出力に書けない文字があります

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `bibliography` に並べた CSL-JSON のファイルの文字列かオブジェクトのキーに、出力に書けない文字（[G02089](#g02089) と同じ）がある。
ファイルを JSON として読めた後、値の全体をたどって検査する。
引用されている項目かどうか、Golem が読むフィールドかどうかを問わない。
引用する項目を変えても結果が変わらないように、ファイル全体を検査する。
一つでもあれば、そのファイルの項目を一つも使わない。
読めないファイル（[G03026](#g03026)）と同じ扱いで、そのファイルの文献を引く `[cite ...]` には [G02021](#g02021) も出る。
たどる順は、配列は添字の小さい順、オブジェクトはキーの符号位置の順で、キーはその値より先に検査する。
この順で最初に見つかった文字列の、最初の文字を述べる。
一つのファイルに一つ出し、ほかにも書けない文字を持つ文字列があれば、その数を添える。
位置は [G03026](#g03026) と同じく、`manifest.toml` の `bibliography` のそのファイルの値（配列なら、その要素）の始まりである。
（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
ファイルの中の場所は、メッセージの JSON Pointer（RFC 6901。`/3/title` は 4 番めの項目の `title`、キーの `/` と `~` は `~1` と `~0`）で示す。
dev と prod の両方でエラーであり、ターゲットを問わず出す。
LSP も同じく出す。

- メッセージ: `参考文献のファイルに出力に書けない文字（<符号位置>）があります: <パス>（<JSON Pointer>）、ほか <n> 件`（例: `参考文献のファイルに出力に書けない文字（U+0001）があります: refs.json（/0/title）`）。ほかになければ `、ほか <n> 件` を書かない
- 段階とモジュール: プロジェクト（golem-bibliography の `Golem.Bibliography.Csl.decodeCslRecords`、golem-evaluate の `Golem.Evaluate.loadBibliography`）。`golem check` とどのターゲットのビルドも出す
- ADR: [docs/adr/0159](adr/0159-unwritable-characters-in-csl-json.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- 文献管理ソフトに貼り付けた書名や抄録に、制御文字が混ざっていた。
- CSL-JSON に、`\u0001` や ESC（`\u001b`）のエスケープが書き出された。

### 直し方

メッセージの JSON Pointer の文字列から、その符号位置の文字を消す。
引用しない項目でも、ファイルにあれば消す。

## G03109

[vars] に書けない値です

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[vars]` に、浮動小数点数（`1.5`）、時刻（`12:30:00`）、日時（`2026-11-06T12:30:00`、時差つきの日時を含む）を書いた。
配列の要素と表の中の値も同じである。
`[vars]` の値は、文字列、整数、真偽値、ローカルの日付、配列、表のどれかである。
TOML の浮動小数点数は `Double` を経て読むので、Golem の数（正確な有理数）に写すと書いた値と違う数になりうる。
時刻と日時には、`meta` に当たる値がなく、文字列の形を決める理由がない。
位置はその値である。

- メッセージ: `<キーの経路> に浮動小数点数は書けません。[vars] の値は文字列、整数、真偽値、日付、配列、表のどれかです`（`浮動小数点数` は `時刻`、`日時` にもなる）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0185](adr/0185-project-wide-variables.md)

### 主な原因

- 比率や寸法を `ratio = 1.5` のように小数で書いた。
- 日付に時刻を付けた。

### 直し方

整数でない数は文字列で書いて使う側で読むか、`@set` の式で作る。
日付は時刻を付けずに `2026-11-06` と書く。

## G03110

[vars] のキーが式の名前の形ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[vars]` か、その中の表のキーが、式の識別子の形（英字か `_` で始まり、英数字と `_` が続く。`[a-zA-Z_][a-zA-Z0-9_]*`）ではない。
`edition-count` のような `-` を含むキー、`2nd` のような数字で始まるキー、`"日本語"` のような引用符で囲んだキーが当たる。
`meta` はマニフェストのキーの `-` を `_` に直すが、`[vars]` のキーは書き手が決めるので、直さずに書いたとおりの名前で引く。
位置はそのキーである。

- メッセージ: `<表の経路> のキー <キー> は式の名前の形（英字か _ で始まり、英数字と _ が続く）で書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0185](adr/0185-project-wide-variables.md)

### 主な原因

- `[metadata]` のキーにならって、`-` で語をつないだ。

### 直し方

`edition_count` のように、`-` を `_` に替えるか、英字で始まる名前にする。

## G03111

柱が参照する [vars] の変数がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の柱の書式に書いた `{vars.<名前>}`（`?` なし）の名前が、`manifest.toml` の `[vars]` にない。
表の中の値（`{vars.author.short}`）では、途中の表がない場合と、途中の値が表でない場合も当たる。
`manifest.toml` と `style.toml` を読んだところで検査するので、章の数によらず、書式の行と名前ごとに一度だけ出す。
`{set.<名前>}` の [G02067](#g02067) とは、変数の出どころ（`manifest.toml`）と検査の段階が違うので、コードを分ける。
`{vars.<名前>?}` は、値がないときに空の文字列になり、このコードを出さない。
位置は `style.toml` の書式の行の値である。

- メッセージ: `柱が参照する変数 vars.<名前> が、manifest.toml の [vars] にありません（マスターページ <名前>）`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.ProjectVars`）。`golem check`、どのターゲットのビルド、LSP も出す
- ADR: [docs/adr/0185](adr/0185-project-wide-variables.md)

### 主な原因

- 名前の綴りを誤った。
- `[vars]` から変数を消した。

### 直し方

`[vars]` に変数を書くか、名前を直す。
値がなくてもよい差し込みなら、`{vars.<名前>?}` と書く。

## G03112

柱に出せない [vars] の値です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の柱の書式に書いた `{vars.<名前>}` の値が、文字列でも数でもない（真偽値、配列、表）。
日付は文字列なので出せる。
`?` を付けても、値があればこのコードになる。
`{set.<名前>}` の [G02068](#g02068) とは、変数の出どころと検査の段階が違うので、コードを分ける。
位置は `style.toml` の書式の行の値である。

- メッセージ: `柱に出せるのは文字列と数です: vars.<名前> は <型>（マスターページ <名前>）`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.ProjectVars`）。`golem check`、どのターゲットのビルド、LSP も出す
- ADR: [docs/adr/0185](adr/0185-project-wide-variables.md)

### 主な原因

- 配列や表の全体を柱に出そうとした。

### 直し方

表の中の値なら `{vars.author.short}` のように値まで書く。
配列は、`[vars]` に柱に出す文字列を別に書く。

## G03113

PDF/A には [color] の intent が要ります

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.pdf]` に `pdfa` を書いたのに、`style.toml` に `[color]` の `intent` がない。
PDF/A は PDF/X-4 の上にだけ書くので、出力インテントの ICC プロファイルが要る。
PDF は書かず、HTML、EPUB、プレーンテキストは書く。
dev と prod の両方でエラーである。
位置は `pdfa` の値である。

- メッセージ: `PDF/A には [color] の intent が要ります`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate`）
- ADR: [docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- PDF/A を宣言したが、出力インテントを用意していない。
- 支援技術のための宣言のつもりで `pdfa` を書いた。PDF/UA だけなら `pdfua` を書く。

### 直し方

`style.toml` の `[color]` に `intent` を書き、CMYK の ICC プロファイルを置く。
PDF/A が要らなければ、`pdfa` を消す。
## G03114

[lists] の numbers の {{ と }} は廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`style.toml` の `[lists]` の `numbers` の書式に、括弧そのものを表す `{{` か `}}` を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
書式の括弧そのものは、原稿と同じくバックスラッシュのエスケープ（`\{` と `\}`）で書く。
このコードは [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md) により廃止され、現在は [G03250](#g03250) を出す。

- メッセージ: `[lists] の numbers の {{ と }} は廃止予定です。\{ と \} と書きます: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.styleNotices`）
- ADR: [docs/adr/0177](adr/0177-note-mark-style-and-numerals.md)

### 主な原因

- 以前の書き方に合わせて、括弧を `{{` と `}}` と書いた。

### 直し方

`{{` を `\{` に、`}}` を `\}` に書き換える。
TOML の基本の文字列（`"..."`）では `\` を `\\` と書くので、リテラル文字列（`'...'`）を使う。

書き換える前：

```toml
[lists]
numbers = ["{{{n}}}"]
```

書き換えた後：

```toml
[lists]
numbers = ['\{{n}\}']
```

## G03115

[lists] の numbers の一字の見本の差し込みは廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`style.toml` の `[lists]` の `numbers` の書式に、表記を一字の見本で選ぶ差し込み（`{1}`、`{一}`、`{①}`、`{a}`、`{A}`、`{i}`、`{I}`、`{イ}`、`{ア}`）を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
表記は、表記の表の名前で `{n:<名前>}` と選ぶ。
このコードは [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md) により廃止され、現在は [G03251](#g03251) を出す。

- メッセージ: `[lists] の numbers の {<見本>} は廃止予定です。{n:<名前>} と書きます: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.styleNotices`）
- ADR: [docs/adr/0177](adr/0177-note-mark-style-and-numerals.md)

### 主な原因

- 以前の書き方に合わせて、表記を一字の見本で選んだ。

### 直し方

見本の差し込みを、メッセージの `{n:<名前>}` に書き換える。
`{1}` は `{n:arabic}`、`{一}` は `{n:kanji}`、`{①}` は `{n:circled}`、`{a}` と `{A}` は `{n:lower-alpha}` と `{n:upper-alpha}`、`{i}` と `{I}` は `{n:lower-roman}` と `{n:upper-roman}`、`{イ}` は `{n:iroha}`、`{ア}` は `{n:aiueo}` である。

書き換える前：

```toml
[lists]
numbers = ["{n}.", "({a})", "{一}、"]
```

書き換えた後：

```toml
[lists]
numbers = ["{n}.", "({n:lower-alpha})", "{n:kanji}、"]
```

## G03116

柱の書式の {{ と }} は廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`style.toml` のマスターページの柱の書式の行に、括弧そのものを表す `{{` か `}}` を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
書式の括弧そのものは、バックスラッシュのエスケープ（`\{` と `\}`）で書く。
このコードは [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md) により廃止され、現在は [G03252](#g03252) を出す。

- メッセージ: `柱の書式の {{ と }} は廃止予定です。\{ と \} と書きます: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.styleNotices`）
- ADR: [docs/adr/0177](adr/0177-note-mark-style-and-numerals.md)

### 主な原因

- 以前の書き方に合わせて、柱の書式の括弧を `{{` と `}}` と書いた。

### 直し方

`{{` を `\{` に、`}}` を `\}` に書き換え、リテラル文字列（`'...'`）で書く。

書き換える前：

```toml
[masters.body]
running-head = { position = "top-outside", content = ["{{{meta.title}}}"] }
```

書き換えた後：

```toml
[masters.body]
running-head = { position = "top-outside", content = ['\{{meta.title}\}'] }
```

## G03117

[notes] の mark-size は廃止されました

- 重大度: お知らせ
- 状態: 廃止

### 意味

`style.toml` の `[notes]` に `mark-size` を書いた（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
注の印の大きさは、印の文字スタイル（`[notes]` の `mark-style`、既定は組み込みの `note-mark`）の `size` で決める。
このコードは [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md) により廃止され、現在は [G03253](#g03253) を出す。

- メッセージ: `[notes] の mark-size は廃止予定です。[character-styles.note-mark] の size に書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.styleNotices`）
- ADR: [docs/adr/0177](adr/0177-note-mark-style-and-numerals.md)

### 主な原因

- 以前の書き方に合わせて、印の大きさを `mark-size` で書いた。

### 直し方

`mark-size` を消し、同じ値を `[character-styles.note-mark]` の `size` に書く。
`mark-style` で別の文字スタイルを指す本では、その文字スタイルの `size` に書く。
絶対の寸法が印の位置の文字の大きさを超えるとその大きさで組む規則は `mark-size` だけのものなので、文字スタイルの `size` では、印の位置の文字より大きい値もそのまま組む。

書き換える前：

```toml
[notes]
mark-size = "0.65zw"
```

書き換えた後：

```toml
[character-styles.note-mark]
size = "0.65zw"
```

## G03118

縦組みの本では、段落スタイルの align にノドと小口の揃えを書けません

- 重大度: エラー
- 状態: 使用中

### 意味

見開きモードで `[page]` の `writing-mode` が `"vertical"` の本で、段落スタイルの `align` に `"towards-spine"` か `"away-from-spine"` を書いた。
左右固定モードでは書字方向によらず [G03006](#g03006) とし、このコードを重ねない（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
二つは、行をページのノドの側か小口の側に寄せる値である。
縦組みの行は天から地へ進むので、ノドと小口は行の方向に交わらず、行をノドの側に寄せることが意味を持たない。
InDesign は縦組みのフレームではこの二つを適用しないが、Golem は書いた値を黙って適用しない出力を作らずに止める。
値そのものは正しく、書字方向との組み合わせが原因なので、値の書き間違い（[G03006](#g03006)）とはコードを分ける。
`style.toml` では位置は `align` の値である。
ファイルの中の定義（`@style-def`）では、位置は `align` の引数であり、その定義を使わない。

- メッセージ: `縦組みの本では、段落スタイル <名前> の align に <値> を書けません。ノドと小口は横組みの本でだけ使えます`（例: `縦組みの本では、段落スタイル quote の align に towards-spine を書けません。ノドと小口は横組みの本でだけ使えます`）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md)

### 主な原因

- 横組みの本の `style.toml` を、縦組みの本に写した。
- 本を横組みから縦組みに切り替えた。

### 直し方

縦組みの本なら、`align` を `"left"`（天付き）か `"right"`（地付き）などの値に変える。
横組みの本にするなら、`writing-mode` を `"horizontal"` にする。

## G03119

language を言語のタグの形で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

マニフェストの `[metadata]` の `language` が言語のタグの形に合わない。
すべての出力ターゲットと `check` で、マニフェストを読むときに形を調べる。
dev と prod の両方でエラーである。
位置は `language` の値である。

- メッセージ: `language を言語のタグの形で書きます: <値>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [Golem ADR 0324](adr/0324-manifest-language-form.md)

### 主な原因

- `language` に言語の名前（`日本語` など）を書いた。
- 区切りに `_` を使った（`ja_JP`）。

### 直し方

`language` を `ja`、`en-US` のような言語のタグで書く。
## G03120

段落の区切り方を書いていないので、改行の様式（paragraph-separator = "line"）で読みます

- 重大度: お知らせ
- 状態: 使用中

### 意味

`manifest.toml` の `[source]` に `paragraph-separator` を書いていない。
段落の区切り方の既定は、改行ひとつで段落を区切る改行の様式である。
空行の様式で書いた原稿で一つの段落を複数の行に折り返していると、行ごとに別の段落になる。
既定が空行の様式から改行の様式に変わったことを知らない書き手に、原稿の読み方が既定に依ることを知らせる。
章の項目かファイルの中の上書き（`@manifest`）で、すべての原稿の値が決まっていても、`[source]` に書いていなければ出す。
判定を `manifest.toml` だけで決めるためである。
位置は `manifest.toml` の先頭である。

- メッセージ: `段落の区切り方を書いていないので、改行の様式（paragraph-separator = "line"）で読みます`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate`）
- ADR: [docs/adr/0193](adr/0193-line-paragraph-separator-by-default.md)

### 主な原因

- 段落の区切り方の既定が空行の様式だったころに作ったプロジェクトで、`[source]` を書いていない。
- `golem new` を使わずに `manifest.toml` を書いた。

### 直し方

空行で段落を区切って書いた原稿なら、`[source]` に `paragraph-separator = "blank-line"` と書く。
原稿は書き換えなくてよい。
改行で段落を区切って書いた原稿なら、`[source]` に `paragraph-separator = "line"` と書く。
既定に任せるなら、`silence-notices` に `"G03120"` を加えると、このお知らせを出さなくなる。

## G03121

page-numbering の style が数の表記の名前ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の章の項目の `page-numbering` の `style` に、数の表記の名前でない文字列を書いた（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
書ける名前は、`style.toml` の番号の書式に書ける表記の名前（`arabic`、`kanji`、`kanji-digits`、`circled`、`lower-alpha`、`upper-alpha`、`lower-roman`、`upper-roman`、`iroha`、`aiueo`、`asterisks`、`note-symbols`）と同じである。
マニフェストを読むときの誤りなので、どのターゲットでも出る。
位置は `style` の値である。
文字列でない値は [G03137](#g03137) とする。

- メッセージ: `page-numbering の style <値> は数の表記の名前ではありません（書ける名前: <名前の一覧>）`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）。スキーマの検査の前に調べる
- ADR: [docs/adr/0260](adr/0260-front-matter-folios-and-page-labels.md)

### 主な原因

- 名前を綴り違えた（`roman`、`lower_roman` など）。
- CSS や LaTeX の名前（`lower-latin`、`roman`）を書いた。

### 直し方

`style` を、書ける名前のどれか（前付けなら `lower-roman` など）に直す。

## G03122

page-numbering の start が 0 です

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の章の項目の `page-numbering` の `start` に 0 を書いた（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
`start` はセクションの最初のページの番号であり、1 以上の整数で書く。
負の数は、ほかの自然数と同じく [G02103](#g02103) とし、整数でない値は [G03137](#g03137) とする。
マニフェストを読むときの誤りなので、どのターゲットでも出る。
位置は `start` の値である。

- メッセージ: `page-numbering の start には 1 以上の整数を書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）。スキーマの検査の前に調べる
- ADR: [docs/adr/0260](adr/0260-front-matter-folios-and-page-labels.md)

### 主な原因

- ページの番号を 0 から数えると考えて、`start = 0` と書いた。

### 直し方

`start` を 1 以上の整数にする。
前のページの番号を続けるなら、`start` を書かない。

## G03123

同じファイルを page-numbering の設定を変えて章に二度並べています

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の章の配列に同じファイルを二度並べ、二つの項目の `page-numbering` が異なる（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
ページとファイルの対応はファイルごとなので、どちらの値を使うかが決まらない。
`page-numbering` を片方にだけ書いた場合も異なるとする。
`style` の `arabic` と省いた `style` は同じとする。
マニフェストを読むときの誤りなので、どのターゲットでも出る。
位置は二つ目の項目の `page-numbering` の値であり、一つ目の値を関連する位置として添える。
二つ目の項目が `page-numbering` を持たなければ、位置は一つ目の値である。

- メッセージ: `同じファイルを page-numbering の設定を変えて章に二度並べています: <パス>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`）
- ADR: [docs/adr/0260](adr/0260-front-matter-folios-and-page-labels.md)

### 主な原因

- 同じファイルを前付けと本文の両方に並べ、片方にだけ `page-numbering` を書いた。

### 直し方

二つの項目の `page-numbering` をそろえるか、どちらかの項目を別のファイルにする。

## G03124

OpenType の機能の書き方が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

フォントの役割（`[fonts.<役割>]`）、文字スタイル、段落スタイルの `features` の要素が、受け付ける四つの形（`tag`、`+tag`、`-tag`、`tag=N`）のどれでもない。
`tag` は英字と数字の 4 字であり、`N` は 0 から 65535 までの十進の整数である。
HarfBuzz が読めるほかの形（`kern[3:5]` のような範囲、`aalt=on` のような語の値）も受け付けない。
誤りのある要素ごとに一つ出し、要素の順に並べる。
誤りのある定義は捨てる。
`@style-def` では `features="smcp,-liga"` のように `,` で区切った一つの文字列で書き、空の要素もこのエラーになる。
`features` に配列でない値を書いた誤りは [G03006](#g03006) である。

- メッセージ: `OpenType の機能の書き方が正しくありません: <文字列>（smcp、-liga、salt=2 のように書きます）`。後ろに `(character-styles.<名前>.features[<番号>])` のように経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。位置は、`style.toml` ではその要素の値、`@style-def` ではその行である
- ADR: [ADR 0268](adr/0268-opentype-features-on-character-styles.md)

### 主な原因

- タグを 4 字でなく書いた（`smc`、`smcpx`）。
- 値を `=` の後に書いていないか、負の数や 65536 以上の数、語を書いた（`smcp=`、`smcp=-1`、`aalt=on`）。
- HarfBuzz の範囲の書き方（`kern[3:5]`）を書いた。範囲は文字スタイルで当てる。
- 空白や ASCII でない字を含めた。
- 役割の `features` に、これまで黙って捨てられていた文字列が残っていた。

### 直し方

`smcp`、`-liga`、`salt=2` のように、四つの形のどれかで書き直す。
役割の `features` の読めない文字列は今も組版に適用されていないので、消しても PDF は変わらない。
## G03125

注の印の文字スタイルの position は "normal" だけを書けます

- 重大度: エラー
- 状態: 使用中

### 意味

本文の注の印の文字スタイル（`[notes]` の `mark-style`、書かなければ `note-mark`）の `based-on` の鎖で、`position` が `"normal"` でない値（`"superscript"` か `"subscript"`）に解決する。
本文の印の位置は `[notes]` と印の配置の規則で決まり、`position` の上げ下げを重ねると、どちらの位置で組むかが決まらない。
注の本文の先頭の印（`body-mark-style`）には出さない。
誤りのある定義は捨てる。

- メッセージ: `注の印の文字スタイル <名前> の position は "normal" だけを書けます（印の位置は [notes] で決まります）`。`<名前>` は印の文字スタイルの名前である
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。位置は、`position` を書いた定義の値である。組み込みの `superscript` か `subscript` に行き着き、`style.toml` に値がなければ `style.toml` の先頭である。ファイルの中の定義（`@style-def`）では、その行である
- ADR: [ADR 0269](adr/0269-superscript-and-subscript.md)

### 主な原因

- `[notes]` の `mark-style` に、組み込みの `superscript` か、それを `based-on` にした文字スタイルを書いた。
- `[character-styles.note-mark]` に `position` を書いた。

### 直し方

印の文字スタイルから `position` を消すか、`based-on` を `superscript` でないスタイルにする。
印に書体の上付きの字形を使いたいときは、印の文字スタイルに `features = ["sups"]` を書く。

## G03126

分綴の例外の一覧のキーが言語のタグの形ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

分綴の例外の一覧の言語のタグが、BCP 47 の言語のタグの形ではない。
形だけを検査し、IANA の登録簿は見ない（`[lang]` の [G02132](#g02132) と同じ規則）。
ファイルの設定では、その行の全体を捨てる。
誤りは `style.toml` の `[composition.hyphenation-exceptions]` と、ファイルの設定の `@hyphenation-exceptions` の両方に出す。
位置は、`style.toml` ではその値、ファイルの設定ではその引数である。
エラーなので、ビルドは止まる。

- メッセージ: `分綴の例外の一覧のキーが言語のタグの形ではありません: <タグ>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- `en_US` のように `_` で区切ったタグや、`123` のように主の副タグが英字でないタグを書いた。

### 直し方

`en`、`en-US`、`fr` のように BCP 47 の形で書く。

## G03127

分綴の例外の語には字と - だけを書きます

- 重大度: エラー
- 状態: 使用中

### 意味

分綴の例外の語に、字（一般カテゴリが L の字）と `-` のほかの文字がある。
空の語と、結合文字を含む語もこれにあたる。
一つの語に二つ以上の誤りがあれば、このコードを [G03128](#g03128) と [G03129](#g03129) より先に出し、ほかは出さない。
その語だけを捨てる。
誤りは `style.toml` の `[composition.hyphenation-exceptions]` と、ファイルの設定の `@hyphenation-exceptions` の両方に出す。
位置は、`style.toml` ではその値、ファイルの設定ではその引数である。
エラーなので、ビルドは止まる。

- メッセージ: `分綴の例外の語には字と - だけを書きます: <語>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- 数字、空白、アポストロフィを含む語を書いた。
- 分ける位置を `-` ではなく `·` などで書いた。

### 直し方

分けてよい位置に `-` を書いた、字だけの語にする。

## G03128

分綴の例外の語の - が端にあるか、二つ続いています

- 重大度: エラー
- 状態: 使用中

### 意味

分綴の例外の語の最初か最後に `-` があるか、`-` が二つ続いている。
`-` だけの語もこれにあたる。
その語だけを捨てる。
誤りは `style.toml` の `[composition.hyphenation-exceptions]` と、ファイルの設定の `@hyphenation-exceptions` の両方に出す。
位置は、`style.toml` ではその値、ファイルの設定ではその引数である。
エラーなので、ビルドは止まる。

- メッセージ: `分綴の例外の語の - が端にあるか、二つ続いています: <語>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- `-ble` や `ta--ble` のように書き誤った。

### 直し方

`-` は字と字のあいだに一つずつ書く。

## G03129

同じ語を二度書いています

- 重大度: エラー
- 状態: 使用中

### 意味

一つの言語の分綴の例外の一覧に、同じ語を二度書いた。
小文字にして `-` を除いた語が同じなら、`-` の位置が同じでも違っても同じ語とする。
二つ目からの語を捨てる。
誤りは `style.toml` の `[composition.hyphenation-exceptions]` と、ファイルの設定の `@hyphenation-exceptions` の両方に出す。
位置は、`style.toml` ではその値、ファイルの設定ではその引数である。
エラーなので、ビルドは止まる。

- メッセージ: `同じ語を二度書いています: <語>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- `ta-ble` と `tab-le` のように、同じ語の分け方を二つ書いた。
- 大文字の語と小文字の語を両方書いた。

### 直し方

一つの語に一つの分け方だけを残す。

## G03130

大文字と小文字だけが違う言語のタグの一覧が二つあります

- 重大度: エラー
- 状態: 使用中

### 意味

分綴の例外の一覧に、大文字と小文字だけが違う言語のタグ（`en` と `EN` など）が二つある。
`style.toml` では後のキーに、ファイルの設定では後の行に出し、ファイルの設定ではその行の全体を捨てる。
誤りは `style.toml` の `[composition.hyphenation-exceptions]` と、ファイルの設定の `@hyphenation-exceptions` の両方に出す。
位置は、`style.toml` ではその値、ファイルの設定ではその引数である。
エラーなので、ビルドは止まる。

- メッセージ: `大文字と小文字だけが違う言語のタグの一覧が二つあります: <タグ>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）、評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- 同じ言語の一覧を、二か所に分けて書いた。

### 直し方

一つの言語の語を一つの一覧（一つの行）にまとめる。
## G03131

プロジェクトのファイルがすでにあります

- 重大度: エラー
- 状態: 使用中

### 意味

`golem new` に渡したディレクトリに、`manifest.toml` か `style.toml` がすでにある。
ファイルでなくても、ディレクトリやシンボリックリンク（辿れないものも含む）があれば、この誤りとする。
二つともあれば、それぞれに一つずつ出す。
このときは、ほかの雛形のファイルとの衝突（[G03132](#g03132)）を報告しない。
同じディレクトリで `golem new` を二度実行すると、雛形のパスがすべてぶつかり、原因が埋もれるからである。
`golem new` は何も書かず、フォントも取得せず、終了コード 1 で終える。
位置は、そのパスの先頭である。

- メッセージ: `プロジェクトのファイルがすでにあります: <パス>`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver.New`）
- ADR: [docs/adr/0273](adr/0273-golem-new-in-a-directory-without-a-project.md)

### 主な原因

- すでにある Golem のプロジェクトの中で `golem new` を実行した。
- 別の道具の設定のファイルが、同じ名前でディレクトリにある。

### 直し方

新しいプロジェクトを作るなら、別のディレクトリを指定する。
すでにあるプロジェクトをそのまま使うなら、`golem new` を実行する必要はない。

## G03132

雛形のファイルを書くパスに、すでにエントリがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`golem new` が雛形のファイルを書くパスに、すでにファイル、ディレクトリ、シンボリックリンクのどれかがある。
検査するパスは、`chapters/01.gm`、`preflight.toml`、フォントとそのライセンスの文書である。
`--no-fonts` を付けたときは、フォントのパスと `fonts` を検査しない。
途中の要素（`chapters`、`fonts`）が、シンボリックリンクでないディレクトリでないときも、この誤りとする。
そのときは、その要素のパスで一つだけ出し、その下のパスには出さない。
シンボリックリンクを衝突とみなすのは、雛形のファイルをリンクの先、つまり指定したディレクトリの外に書かないためである。
衝突をすべて一度に、パスのバイト列の昇順に報告する。
`golem new` は何も書かず、フォントも取得せず、終了コード 1 で終える。
位置は、そのパスの先頭である。

`manifest.toml` か `style.toml` があるときは、この誤りではなく [G03131](#g03131) とする。
`.gitignore` があるときは、誤りとせず、書かずに残す（[G03134](#g03134)）。

- メッセージ: `雛形のファイルを書くパスに、すでにエントリがあります: <パス>`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver.New`）
- ADR: [docs/adr/0273](adr/0273-golem-new-in-a-directory-without-a-project.md)

### 主な原因

- 移そうとしている原稿のディレクトリに、`chapters/01.gm` や `preflight.toml` がすでにある。
- `fonts` や `chapters` が、共有のディレクトリへのシンボリックリンクである。
- `fonts` や `chapters` という名前のファイルがある。

### 直し方

報告されたパスのものを別の場所へ移してから、`golem new` を実行し直す。
`fonts` がフォントのディレクトリへのシンボリックリンクなら、`--no-fonts` を付けて作るか、リンクを外す。

## G03133

ディレクトリではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem new` に渡したパスが、ディレクトリでなく、ディレクトリを作ることもできない。
通常のファイル、ファイルへのシンボリックリンク、辿れないシンボリックリンク、途中の要素がディレクトリでないパス（`afile/book` の `afile` が通常のファイルなど）がこれに当たる。
ディレクトリへのシンボリックリンクは辿り、その先に雛形を作る。
このときは、ほかの検査をせず、何も作らずに終了コード 1 で終える。
位置は、渡したパスの先頭である。

- メッセージ: `ディレクトリではありません: <パス>`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver.New`）
- ADR: [docs/adr/0273](adr/0273-golem-new-in-a-directory-without-a-project.md)

### 主な原因

- ディレクトリの名前を、すでにあるファイルの名前と取り違えた。
- パスの途中の名前を綴り誤り、ファイルを指した。

### 直し方

ディレクトリのパスか、まだないパスを渡す。

## G03134

.gitignore がすでにあるので書きませんでした

- 重大度: お知らせ
- 状態: 使用中

### 意味

`golem new` に渡したディレクトリに `.gitignore` がすでにあったので、雛形の `.gitignore`（`build/` の一行）を書かずに残した。
ほかの雛形のファイルは書き、終了コードは 0 である。
すでにある `.gitignore` の中身は読まないので、`build/` がすでに書いてあっても出す。
`golem new` が誤りで何も書かなかったときは、出さない。
位置は `.gitignore` の先頭である。

- メッセージ: `.gitignore がすでにあるので書きませんでした。build/ を除外してください: <パス>`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver.New`）
- ADR: [docs/adr/0273](adr/0273-golem-new-in-a-directory-without-a-project.md)

### 主な原因

- git のリポジトリになっている原稿のディレクトリで `golem new` を実行した。

### 直し方

出力のディレクトリ `build/` を git で管理しないなら、すでにある `.gitignore` に `build/` の行を足す。
すでに書いてあれば、直す必要はない。
`golem new` は `--no-notices` を受け付けないので、このお知らせは消せない。

## G03135

manifest.toml に必須のキーがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の表に、必須のキーがない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03001](#g03001) だった。
欠けたキーごとに一つ出す。
位置は、そのキーを持つはずの表の位置である。

- メッセージ: `必須のキーがありません: <経路>.<キー>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 必須のキー（`[metadata]` の `title` など）を書き忘れたか、綴りを誤った。

### 直し方

メッセージの示す表に、そのキーを書く。

## G03136

知らないキーです

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` か `style.toml` に、その表が受け付けないキーを書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
未知のキーは、黙って無視せずにこの誤りとする。
以前は、`manifest.toml` では [G03001](#g03001)、`style.toml` では [G03006](#g03006)、`[page.size]` では [G03017](#g03017)、`[aki-sets]` では [G03020](#g03020)、`[lists]` では [G03022](#g03022) だった。
ファイルの中の定義（`@style-def`）の知らない欄も、このコードになる。
位置はそのキーの位置である。

- メッセージ: `知らないキーです: <経路>.<キー>`。`@style-def` では `@style-def の値が不正です: 知らないキーです: <キー>` の形になる
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`、`Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md)、[golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- キーの綴りを誤った（`binding` を `bindng` と書くなど）。
- 別の表のキーを書いた（`[notes.rule]` に `start-indent` を書くなど）。
- 古い版の Golem のキーを書いた。

### 直し方

キーの綴りを直すか、そのキーを受け付ける表に移す。
要らないキーなら消す。

## G03137

manifest.toml の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の値の型が、そのキーの型と違うか、値が語彙の外にある（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03001](#g03001) だった。
`[metadata]` の `creators` と `contributors` の `role` が役割の表の語でない場合、`[targets.pdf]` の `pdfa` が `"2a"` でない文字列の場合、`[targets.pdf]` の `color-glyphs` が `"keep"` と `"flatten"` のほかの文字列の場合も、この誤りとする（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
空の `name`、空か改行を含む `publisher-person`、0 の版か刷、`"1"` でない文字列の `pdfua` は、[G03001](#g03001) のままである。
位置は誤った値の位置である。

- メッセージ: `<経路> には<型>を書きます（<型>が書かれています）`、`役割は語で書きます。"<符号>" は "<語>" です`、`役割は <語の一覧> のどれかです: <値>`、`発行所は [metadata] の publisher に、発行人は publisher-person に書きます`、`pdfa に書けるのは "2a" だけです: <値>`、`color-glyphs に書けるのは "keep" か "flatten" です: <値>`。Golem の検査の文言には、`(metadata.creators[0])` のように経路を後ろに添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)、[docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- 文字列のキーに数を書いたなど、値の型を誤った。
- `role` に MARC relator の符号（`aut` など）を書いた。役割は `author` のような語で書く。
- `role = "publisher"` と書いた。発行所は `[metadata]` の `publisher` に、発行人は `publisher-person` に書く。
- `pdfa` に `"2a"` のほかの値を書いた。
- `color-glyphs` に `"keep"` と `"flatten"` のほかの値を書いた。

### 直し方

メッセージの示す型か語で、値を書き直す。

## G03138

出力ターゲットが一つもありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` に、出力ターゲット（`[targets.*]`）が一つもない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03001](#g03001) だった。
位置は `manifest.toml` の先頭である。

- メッセージ: `出力ターゲットが一つもありません`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)、[golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[targets]` を空にしたか、`[targets.pdf]` などを書き忘れた。

### 直し方

`[targets.pdf]` のように、ターゲットを一つ以上書く。

## G03139

同じファイルを [source] の設定を変えて章に二度並べています

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の章の配列に同じファイルを二度並べ、適用される `[source]` の値が二つの項目で違う（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
一つのファイルは一つの設定でしか読めないので、この誤りとする。
以前は [G03001](#g03001) だった。
位置は二度めの項目の値の始まりである。

- メッセージ: `同じファイルを [source] の設定を変えて章に二度並べています: <パス>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project`）
- ADR: [docs/adr/0013](adr/0013-paragraph-separator.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 章の項目ごとに `[source]` の `paragraph-separator` などを変えて、同じファイルを二度並べた。

### 直し方

二つの項目の `[source]` をそろえるか、どちらかの項目を消す。

## G03140

printings の順が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[metadata]` の `printings` が、版と刷の順に狭義に増えていないか、`date` が前の項目より前である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03001](#g03001) だった。
版か刷が 0 の場合は、[G03001](#g03001) のままである。
位置は誤った項目の値の位置である。

- メッセージ: `printings は版と刷の順に、同じ版と刷を二度書かずに並べます`、`printings の date が前の項目の date より前です`。どちらも `(metadata.printings[1])` のように経路を後ろに添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `printings` の項目の順を誤ったか、同じ版と刷を二度書いた。
- 刷の日付を逆に並べた。

### 直し方

`printings` を、版と刷の小さい順に、日付が後へ進むように並べる。

## G03141

.emet にないフィルタです

- 重大度: エラー
- 状態: 使用中

### 意味

`[[filters]]` の `filter` が `.emet` のフィルタ（`pub filter`）を指さないか、`[[book-filters]]` の `filter` が `.emet` の本のフィルタ（`pub book`）を指さない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03001](#g03001) だった。
名前が別の種類のフィルタを指すとき、つまり `[[filters]]` の名前が本のフィルタを、`[[book-filters]]` の名前がファイルのフィルタを指すときは、文言に、書くべき表の名前を添える（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。
位置は、その項目の `filter` の値の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
`style.toml` の区切りの `command` が、`function` の `.emet` の公開したコマンドを指さないときも、このコードとする（以前は [G03006](#g03006)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
その位置は `[separators.<名前>]` の `command` の値の始まりである。
関数はあるが引数を取るときは、このコードではなく [G03170](#g03170) である。

- メッセージ: `区切りの Emet 関数が .emet にありません: <名前>`、`function の .emet にないフィルタです: <.emet のパス> の <名前>`（本のフィルタを指すときは `。本のフィルタなので、[[book-filters]] に書きます` を続ける）、`function の .emet にない本のフィルタです: <.emet のパス> の <名前>`（ファイルのフィルタを指すときは `。ファイルのフィルタなので、[[filters]] に書きます` を続ける）
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `filter` の名前の綴りを誤ったか、`.emet` で `pub` を付け忘れた。
- 本のフィルタを `[[filters]]` に、ファイルのフィルタを `[[book-filters]]` に書いた。
- 区切りの `command` の綴りを誤ったか、`.emet` で `pub` を付け忘れた。

### 直し方

`filter` に `.emet` の公開したフィルタの名前を書き、メッセージが別の表を示していれば、その表に移す。
区切りでは、`command` に `.emet` の公開したコマンドの名前を書く。

## G03142

style.toml の値の型が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の値の型が、そのキーの型と違う（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03006](#g03006) だった。
ファイルの中の定義（`@style-def`）の値の型の誤りも、このコードになる。
Golem が値を読むときに独自の文言で拒む誤り（`長さは文字列で書きます` など）は、[G03006](#g03006) のままである。
位置は誤った値の位置である。

- メッセージ: `<経路> には<型>を書きます（<型>が書かれています）`。`@style-def` では `@style-def の値が不正です: <キー> には<型>を書きます（<型>が書かれています）` の形になる
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md)、[golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 数の欄に文字列を、文字列の欄に数を書いた（`lines = "3"` でなく `lines = 1.5` など）。
- 表を書く欄に文字列を書いた。

### 直し方

メッセージの示す型で、値を書き直す。

## G03143

style.toml の値が範囲の外です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の数の値が、そのキーの範囲の外にある（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
対象は次のとおりである。
以前はどれも [G03006](#g03006) だった。

- `[color.swatches]` の `cmyk` の値と、`[composition]` の罰則の値（`explicit-hyphen-penalty`、`number-unit-penalty` など）。
- 正でない `line-pitch`。sp に変えて 0 以下になる値を含む。
- 段落スタイルの負の `padding` と `border-radius`、文字スタイルの負の `padding`。
- `start-indent` と `end-indent` を引くと長さが 0 以下になる段落の罫線と、版面の行長より長い区切りの罫線。
- `[paths]` の `anchors` のハンドルの変位か制御点の座標が、範囲の外にあるものと、有限でない数。
- 読み込みのときに調べる範囲の外の値。0 以下の寸法（罫線の `length`、`weight`、`dash`、`gap`、`[hidden-folio]` の `size` と `gutter`、フレームの `width` と `height`、グラデーションの `radius`、`character-advance` など）、負の寸法（`space-before`、`space-after`、`end-indent`、`indent`、`border-width`、`wrap-gap` など）、0 以下の整数（`lines`、`keep-first-lines`、`keep-last-lines`、`drop-lines`、`fit-characters`、`line-number-interval` など）、5 を超える `keep-with-next`、1 から 6 のほかの見出しの階層、0 から 1 の外のグラデーションの停止点、網点の範囲の外の値、2147483647 を超える自然数、参考文献の名前の表の範囲の外の数、区切りの負のアキと 0 以下の `lines`。
- ルビの負の `overhang`。

`border-width` を zw で書いた誤りは値の書き方の誤りであり、[G03006](#g03006) のままである。
自然数を読むキーの負の数は、このコードではなく [G02103](#g02103) である。
位置は誤った値の位置である。

- メッセージ: `cmyk は 0 から 100 までの整数四つです`、`長さには 0 以上の寸法を書きます: <値>`、`罫線の length は 0 より大きい寸法です`、`見出しの段は 1 から 6 のどれかです: <段>`、`lines は 1 以上の整数です: <値>`、`名前の数は0以上の整数です`、`<キー> は -9999 から 10000 までです: <値>`、`line-pitch は正の寸法か auto です: <値>`、`line-pitch は sp に変換した後も正の値が必要です`、`padding は 0 以上の寸法です`、`border-radius は 0 以上の寸法です`、`段落スタイル <名前> の罫線の長さが 0 以下です。start-indent と end-indent を狭めてください`、`区切りの罫線の長さが版面の行長を超えます`、`ハンドルの変位か制御点の座標が範囲外です` など。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Types`、`Golem.Project.Style.PathAnchors`、`Golem.Project.Bibliography`、`Golem.Project.BibliographyRequirements`）。`@style-def` では評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をする
- ADR: [golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)、[ADR 0275](adr/0275-keep-numbers-with-the-units-after-them.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)、[root ADR 0571](adr/0571-name-path-anchor-points.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `cmyk` に 100 を超える値か負の値を書いた。
- 罰則に −9999 より小さい値か 10000 を超える値を書いた。
- `line-pitch` に 0 か負の寸法を書いた。
- `padding` か `border-radius` に負の寸法を書いた。
- 罫線の字下げが大きすぎるか、区切りの罫線の `length` が行長より長い。
- 0 より大きいはずの寸法か整数に 0 以下の値を、0 以上のはずの値に負の値を書いた。

### 直し方

メッセージの示す範囲に値を収める。

## G03144

style.toml のキーの組み合わせが正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` か `@style-def` の二つのキーが一緒には成り立たないか、そのスタイルや表に書けないキーを書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
対象は次のとおりである。
以前はどれも [G03006](#g03006) だった。

- `[page.grid]` の `columns` が 2 以上なのに `column-gap` がない。
- 格子モードで、段落スタイルの `line-pitch`、`space-between`、`space-before`、`space-after` に寸法を書いた。
- 段落スタイル `code` に、`font`、`size`、`background`、`padding`、`border`、`border-width`、`border-style`、`border-sides`、`border-radius` のほかのキー（`based-on`、`line-pitch`、`align`、`space-before`、`space-after`、`end-indent`、`keep-with-next` などの段落の組み方のキーを含む）を書いた（[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。
- 組み込みの段落スタイル `table` に、0 でない `indent`、`first-line-indent`、`end-indent` を書いた。表のセルは字下げをしないためである。値が 0 なら誤りとせず、お知らせ [G03100](#g03100) を出す（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)）。
- 組み込みの段落スタイル `caption`、`sidenote`、`code` に `rule-before` か `rule-after` を、`caption`、`sidenote`、`table`、`toc-1` から `toc-6` に囲みの七つのキー（`background`、`padding`、`border`、`border-width`、`border-style`、`border-sides`、`border-radius`）を書いた（[docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
- `caption` と `sidenote` の `space-between` を、整数の行でなく寸法で書いた。この検査は PDF の組版（golem-typeset の `Golem.Typeset.Flow.Build`）で、その段落を組むときに行う。
- 囲み（`background` か `border`）を持つ段落スタイルに `rule-before` か `rule-after` を書いた。`based-on` で引き継いだ場合を含む。
- 文字スタイルの `background`、`padding`、`wrap-mark` を、`code` と `based-on` で `code` に行き着く文字スタイルのほかに書いた（[golem-driver ADR 0029](golem-driver/adr/0029-inline-code-background.md)、[golem-layout ADR 0034](golem-layout/adr/0034-line-breaks-between-japanese-characters-in-inline-code.md)）。
- 罫線に `length` と `end-indent` を一緒に書いた。`dash` を `"dashed"` のほかの線の種類に、`gap` を `"dashed"`、`"dotted"`、`"japanese-dots"` のほかの線の種類に書いた。`[notes.rule]` に `start-indent`、`end-indent`、`keep-in-column` を書いた（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)、[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。
- `position-anchor` を `path` のフレームに書いたか、`x-from` と一緒に書いた（[root ADR 0571](adr/0571-name-path-anchor-points.md)）。
- 左右固定モードと見開きモードの禁止値（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。`single` に書いた `binding` と `gutter`、`facing` に書いた版面の `left` と `right`、左右固定モードの `left` と `right` の重複と不足を拒む。左右固定モードでは、傍注の `side` の省略と `outside`、段落のノド基準の揃え、隠しノンブルの明示有効化も拒む。ノド基準の揃えは、未使用の段落スタイルと原稿内の定義も対象とする。継承した禁止値は、その値を書いた継承元の位置で一度だけ報告する。
- 参考文献のスタイルの名前の表で、`max` のない表に省略の指定（`use-first`、`use-last`、`et-al`）を書いたか、`use-first` と `use-last` の合計が `max` を超える（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)、[root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)）。

見開きモードで `gutter` が無い誤りは、必須の項目の欠落であり、[G03166](#g03166) である。
範囲の外の値は [G03143](#g03143) である。
位置は、文言が直すよう求めているキーの値の位置（`columns` と `column-gap` では `columns`）であり、その値が書かれていなければそのスタイルなどの表の見出しの位置である。

- メッセージ: `columns が 2 以上のときは column-gap が要ります`、`code に line-pitch は指定できません`、`格子モードでは <キー> に寸法を指定できません。page.grid.alignment = "free" を選んでください`、`段落スタイル table には 0 でない indent、first-line-indent、end-indent を書けません。表のセルは字下げをしません: <キー>`、`段落スタイル <名前> には rule-before と rule-after を書けません`、`段落スタイル <名前> には囲みと罫線を一緒に書けません`、`キャプション内部の space-between には整数行を指定してください`、`罫線の length と end-indent は一緒に書けません`、`罫線の <キー> は style が <線の種類> のときには書けません`、`[notes.rule] には <キー> を書けません。段落スタイルと見出しの罫線だけのキーです`、`左右固定モードでは binding を書けません`、`max のない名前の表に省略の指定は書けません` など。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`、`Golem.Project.Style.Checks`、`Golem.Project.BibliographyRequirements`）。`@style-def` では評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をする。`caption` と `sidenote` の `space-between` は組版（golem-typeset の `Golem.Typeset.Flow.Build`）である
- ADR: [golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md)、[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 段組みにして、段間を書き忘れた。
- 格子モードのまま、段落スタイルの行送りを寸法で変えようとした。
- 段落スタイル `code` や組み込みの段落スタイルに、そのスタイルが取らないキーを書いた。
- 左右固定モードに、見開きのためのキーを残した。

### 直し方

足りないキーを書くか、一緒に書けないキーの片方を消す。
格子モードで行送りを変えたいときは、`[page.grid]` の `alignment` を `"free"` にする。

## G03145

廃止した欄です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` に、廃止した欄（`[emphasis]`、`[verse]`、`[sidenotes]` の `font` と `size`）を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03006](#g03006) だった。
文言は書き換え先を示す。
位置は、その欄の位置である。

- メッセージ: `[emphasis] は廃止しました。…`、`[verse] は廃止しました。…`、`[sidenotes] の font と size は廃止しました。[paragraph-styles.sidenote] の font と size に書き換えます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[golem-driver ADR 0011](golem-driver/adr/0011-sidenote-font.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 古い版の Golem の `style.toml` を、そのまま使っている。

### 直し方

メッセージの示す文字スタイルか段落スタイルに、値を移す。

## G03146

スタイルの名前が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

文字スタイル、段落スタイル、区切り、フレーム、線のスタイル、パス、表のスタイル、グラデーションの名前が、英小文字で始まり、英小文字、数字、`-` だけからなる形でない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03006](#g03006) だった。
`style.toml` とファイルの中の定義（`@style-def`）の両方が対象である。
誤りのある `@style-def` の定義は捨てる。
位置は、`style.toml` ではその表の見出し、`@style-def` ではその行である。

- メッセージ: `スタイルの名前は英小文字で始まり、英小文字、数字、- だけからなります: <名前>`、`グラデーションの名前は英小文字で始まり、英小文字、数字、- だけからなります: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 名前に大文字、空白、`_` を使った（`Letter`、`my_style` など）。

### 直し方

名前を英小文字、数字、`-` で書き直し、その名前を参照する箇所もそろえる。

## G03147

based-on が循環しています

- 重大度: エラー
- 状態: 使用中

### 意味

文字スタイル、段落スタイル、アキ量のセットの `based-on` をたどると、元のスタイルかセットに戻る（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03013](#g03013) だった。
ファイルの中の定義（`@style-def`）が `style.toml` のスタイルを通して循環する場合も、この誤りとする。
誤りのある `@style-def` の定義は捨てる。
位置は循環に加わる `based-on` の値の位置である。

- メッセージ: `style.toml のスタイルの参照が不正です: 文字スタイルの based-on が循環しています: <名前の並び>`、`…: 段落スタイルの based-on が循環しています: <名前の並び>`、`…: アキ量のセットの based-on が循環しています: <名前の並び>`。`@style-def` では `@style-def のスタイルの参照が不正です: …` の形になる
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[docs/adr/0019](adr/0019-aki-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 二つのスタイルが、互いを `based-on` に書いている。
- スタイルが、自分を `based-on` に書いている。

### 直し方

循環のどこか一つの `based-on` を消すか、別のスタイルに向ける。

## G03148

この段落スタイルには based-on を書けません

- 重大度: エラー
- 状態: 使用中

### 意味

段落スタイル `body` に `based-on` を書いたか、段落スタイルの `based-on` に `code` を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`body` はすべての段落スタイルの元であり、`code` はコードブロックの段落スタイルなので、ほかの段落スタイルの元にならない（[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。
以前は [G03013](#g03013) だった。
位置はその `based-on` の値の位置である。

- メッセージ: `style.toml のスタイルの参照が不正です: 段落スタイル body には based-on を書けません`、`style.toml のスタイルの参照が不正です: 段落スタイル code は based-on に書けません。コードブロックの段落スタイルです: <名前>`。`@style-def` では `@style-def のスタイルの参照が不正です: …` の形になる
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、`Golem.Project.Style.Local`）。`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `body` を別のスタイルから引き継がせようとした。
- コードブロックの書式を、ほかの段落スタイルに引き継がせようとした。

### 直し方

`body` の `based-on` を消す。
`code` の代わりに、共通の値を持つ別の段落スタイルを作り、それを `based-on` に書く。

## G03149

柱の内容の書き方の組み合わせが正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

マスターページの `running-head` に、`content` と `even` か `odd` を一緒に書いたか、`even` と `odd` の片方だけを書いたか、どれも書いていない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
内容は `content` に一つ書くか、`even` と `odd` の両方に書く。
以前は [G03014](#g03014) だった。
値の語彙と書式の誤りは、[G03014](#g03014) のままである。
位置は直すべきキーの値の位置であり、そのキーが書かれていなければ `running-head` の位置である。

- メッセージ: `柱の内容が正しくありません: <書いた欄と値>。heading.<階層>.short か heading.<階層>.numbered（末尾に .last を付けられます）、title、none のどれかを、content に一つ、または even と odd の両方に書いてください`。どれも書いていなければ、書いた欄と値は `（なし）` とする
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-driver ADR 0014](golem-driver/adr/0014-running-heads.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `content` と `even` または `odd` を一緒に書いた。
- `even` と `odd` の片方だけを書いた。
- 位置だけを書き、内容を書かなかった。

### 直し方

`content` に一つ書くか、`even` と `odd` の両方を書く。

## G03151

正規表現が照合の上限を超えています

- 重大度: エラー
- 状態: 使用中

### 意味

正規表現スタイルの `pattern` が、照合器の上限を超える（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
量指定子の展開を含めて照合のプログラムが 10000 命令を超えた場合と、繰り返しの回数に 65535 を超える数を書いた場合が対象である。
以前は [G03015](#g03015) だった。
方言の外の構文と、正規表現としての誤りは、[G03015](#g03015) のままである。

- メッセージ: `正規表現を解釈できません: <理由>（<段落スタイル> の <n> 番目の正規表現の <位置> 字目）`。理由は `繰り返しの回数が上限の 65535 回を超えています` などである
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`、照合器は golem-regex の `Golem.Regex`）。`style.toml` の検査の位置は、その正規表現スタイルの `pattern` の値の位置である。ファイルの中の `@style-def regex` は評価（golem-eval の `Golem.Eval.Settings`）が同じ検査をし、位置はその行になる
- ADR: [docs/adr/0015](adr/0015-regex-styles.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `a{65536}` のように、繰り返しの回数に大きすぎる数を書いた。
- 大きな繰り返しを入れ子にして、照合のプログラムが大きくなりすぎた。

### 直し方

繰り返しの回数を減らすか、正規表現を短い複数の正規表現スタイルに分ける。

## G03152

判型の width か height がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[page]` の `size` を `{ width, height }` の表で書き、`width` か `height` を書いていない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03017](#g03017) だった。
位置は `size` の値の位置である。

- メッセージ: `判型の width と height はどちらも必須です`。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-project ADR 0005](golem-project/adr/0005-page-size-by-dimensions.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `{ width, height }` の片方を書き忘れた。

### 直し方

`size = { width = "148mm", height = "210mm" }` のように、両方を書く。

## G03153

判型の寸法が範囲の外です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[page]` の `size` の `width` か `height` が、0 以下か、`zw` で書いた寸法である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03017](#g03017) だった。
寸法として読めない値は、[G03017](#g03017) のままである。
位置は `size` の値の位置である。

- メッセージ: `判型には zw を使えません`、`判型の幅と高さは 0 より大きい寸法です`。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [golem-project ADR 0005](golem-project/adr/0005-page-size-by-dimensions.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 寸法に `zw` を使ったか、0 以下の値を書いた。

### 直し方

単位を `mm`、`pt`、`Q`、`H`、`in` にし、0 より大きい値を書く。

## G03154

アキの量の順序が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[aki-sets.<名前>]` の規則で、`minimum` が `optimum` より大きいか、`optimum` が `maximum` より大きい（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03020](#g03020) だった。
位置は、順序を崩している `minimum` か `maximum` の値の位置である。

- メッセージ: `アキの量の指定が正しくありません: minimum、optimum、maximum の順に小さくない値を書きます`。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `minimum` と `maximum` を取り違えた。

### 直し方

`minimum <= optimum <= maximum` になるように量を書く。

## G03155

アキのクラスが正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[aki-sets.<名前>]` の規則の `before` か `after` に、未知のクラスの名前を書いたか、その側に書けないクラスを書いたか、クラスを名前の文字列でもその配列でもない値で書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03020](#g03020) だった。
位置は誤った `before` か `after` の値の位置である。

- メッセージ: `アキの量の指定が正しくありません: <理由>`。理由は `未知のクラスの名前です: <名前>`、`line-end は after にだけ書けます`、`<名前> は before にだけ書けます`、`クラスは名前の文字列か、その配列で書きます` である。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- クラスの名前の綴りを誤った（`kanji` など）。
- `line-end` を `before` に、`line-start` か `paragraph-start` を `after` に書いた。

### 直し方

クラスの名前は仕様書の表のとおりに書き、書ける側に書く。

## G03156

組み込みのアキ量のセットと同じ名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` に、組み込みのセット（`gyomatsu-yakumono-hankaku`、`gyomatsu-yakumono-zenkaku`）と同じ名前の `[aki-sets.<名前>]` を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03020](#g03020) だった。
位置はそのセットの表の見出しの位置である。

- メッセージ: `アキの量の指定が正しくありません: 組み込みのアキ量のセットと同じ名前です。based-on で引き継いだ別の名前のセットを作ります: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 組み込みのセットを書き換えようとして、同じ名前の節を書いた。

### 直し方

`based-on` で組み込みのセットを引き継いだ、別の名前のセットを作る。

## G03157

寸法の欄にアキの量の名前は書けません

- 重大度: エラー
- 状態: 使用中

### 意味

寸法を書く欄に、アキの量の名前か百分率を書いた（`indent = "二分"` など、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
アキの量の名前と百分率は、アキの量を書く欄でだけ使える。
以前は [G03020](#g03020) だった。
`style.toml` とファイルの中の定義（`@style-def`）の両方が対象である。
位置は、`style.toml` ではその値の位置、`@style-def` ではその行である。

- メッセージ: `アキの量の指定が正しくありません: アキの量の名前と百分率は、アキの量を書く欄でだけ使えます。寸法は 0.5zw や 2mm のように書きます: <値>`。`@style-def` では `@style-def の値が不正です: …` の形になる
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）。`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [docs/adr/0019](adr/0019-aki-settings.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `indent = "二分"` のように、寸法の欄にアキの量の名前を書いた。

### 直し方

寸法の欄には `"0.5zw"` や `"2mm"` のように寸法を書く。

## G03158

診断のコードの書き方が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[diagnostics]` の抑制の一覧（`silence-notices` か `silence-info`）に、コードの形でない文字列か、文字列でない値を書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
コードの形は、大文字の `G` か `E` の後に 5 桁の数字を続けたものである（[docs/adr/0061](adr/0061-five-digit-diagnostic-codes.md)）。
以前は [G03024](#g03024) だった。
位置は一覧の値の中のその要素である。
誤った要素が複数あれば、それぞれに出す。

- メッセージ: `診断のコードは大文字の G か E の後に 5 桁の数字を続けて書きます: <文字列>`、`診断のコードは文字列で書きます`。どちらも ` (diagnostics.silence-notices[0])` のように経路を後ろに添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0061](adr/0061-five-digit-diagnostic-codes.md)、[docs/adr/0104](adr/0104-info-severity.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- コードを小文字で書いた（`"g02062"`）。
- コードを 4 桁の古い形で書いた（`"G0262"`）。
- `"all"` のような語か、数を書いた。

### 直し方

コードは大文字の `G` か `E` の後に 5 桁の数字を続けて書く。
4 桁の古いコードは、段階の 2 桁の後に `0` を一つ足して 5 桁にする（`G0262` は `G02062`）。
すべてのお知らせを一度だけ止めたい場合は、コマンドに `--no-notices` を付ける。

## G03159

このコードはもう一方の抑制の一覧に書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[diagnostics]` の `silence-notices` に情報のコードを、`silence-info` にお知らせのコードを書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03024](#g03024) だった。
位置は一覧の値の中のそのコードである。

- メッセージ: `抑制できるのはお知らせのコードだけです: <コード>（情報のコードは silence-info に書きます）`、`silence-info に書けるのは情報のコードだけです: <コード>（お知らせのコードは silence-notices に書きます）`。どちらも経路を後ろに添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0104](adr/0104-info-severity.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- お知らせのコードと情報のコードを取り違えた。
- Golem のバージョンを上げて、書いてあったお知らせのコードが情報に移った（G07047 など）。

### 直し方

そのコードを、メッセージの示す一覧に移す。

## G03160

参考文献のファイルを JSON として読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `bibliography` に並べたファイルが、JSON として読めない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03026](#g03026) だった。
読めなかったファイルの項目はないものとして評価を続けるので、そのファイルの文献を引く `[cite ...]` には [G02021](#g02021) も出る。
位置は `manifest.toml` の `bibliography` のそのファイルの値の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `参考文献のファイルを JSON として読めません: <パス>（<aeson の文言>）`。aeson の文言は英語のままである
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.loadBibliography`）。`golem check` とどのターゲットのビルドも出す
- ADR: [golem-doc ADR 0004](golem-doc/adr/0004-bibliography-formatting.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 文献管理ソフトから書き出したファイルが途中で切れているか、JSON でない形式（BibTeX など）で書き出した。

### 直し方

ファイルを CSL-JSON で書き出し直す。

## G03161

参考文献のファイルは CSL-JSON の配列で書きます

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `bibliography` に並べたファイルは JSON として読めるが、最上位が配列でない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03026](#g03026) だった。
読めなかったファイルの項目はないものとして評価を続けるので、そのファイルの文献を引く `[cite ...]` には [G02021](#g02021) も出る。
位置は `manifest.toml` の `bibliography` のそのファイルの値の始まりである。

- メッセージ: `参考文献のファイルは CSL-JSON の配列で書きます: <パス>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.loadBibliography`）。`golem check` とどのターゲットのビルドも出す
- ADR: [golem-doc ADR 0004](golem-doc/adr/0004-bibliography-formatting.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 項目を一つだけ書くつもりで、`[` と `]` で囲まずにオブジェクトを書いた。

### 直し方

ファイルを CSL-JSON の配列（`[{"id": ...}, ...]`）で書く。

## G03162

値の宣言が循環しています

- 重大度: エラー
- 状態: 使用中

### 意味

組版用の値の宣言（`[values]`）の右辺をたどると、元の宣言に戻る（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03256](#g03256) だった。
位置は循環に戻る宣言の値である。

- メッセージ: `値の宣言が循環しています: <名前> → <名前> → …`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 二つの宣言が、互いの名前を右辺に書いている。

### 直し方

循環のどこか一つの宣言を、名前でなく値で書く。

## G03163

values の表の形が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `values` が表でないか、`values` の下の `length`、`aki`、`count` が表でない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03256](#g03256) だった。
位置は誤った値の位置である。

- メッセージ: `values には length、aki、count の表を書きます`、`values.<種類> は length、aki、count の表にします`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `values = "x"` のように、表でない値を書いた。
- `[values]` の下に、`length = 1` のように表でない値を書いた。

### 直し方

`[values.length]` のように、種類ごとの表を書く。

## G03164

[quotes] の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[quotes]` が、主言語のタグをキーにして引用符の文字列の配列を値にした表ではない（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。
次のどれかである。

- `[quotes]` が表でない。
- キーが言語のタグとして読めないか、`ja-JP` のように副タグを含む。キーは `ja` や `fr` のような主言語のタグである。
- 値が配列でないか、空の配列である。
- 配列に、文字列でない値か、書記素がちょうど二つでない文字列がある。

`style.toml` は読めず、本を組まない。
位置は誤った値かキーの位置である。

- メッセージ: `[quotes] は言語のタグをキーにした表で書きます`、`[quotes] のキーは ja や fr のような主言語のタグで書きます: <キー>`、`[quotes] の <キー> に空の配列は書けません`、`[quotes] の <キー> は引用符の文字列の配列で書きます`、`[quotes] の <キー> の引用符は開きと閉じの二つの字で書きます: <文字列>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)

### 主な原因

- `ja = []` のように、空の配列を書いた。
- `ja = "「」"` のように、配列でなく文字列を書いた。
- `ja = ["「"]` のように、閉じの字を書き忘れた。

### 直し方

`ja = ["「」", "『』"]` のように、開きと閉じの二つの字の文字列を、外側の深さから順に配列に書く。

## G03165

[quotes] のキーが大文字と小文字だけ違います

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[quotes]` に、英小文字にすると同じになるキーが二つ以上ある（[root ADR 0634](adr/0634-reject-quotes-keys-that-differ-only-in-case.md)）。
TOML は大文字と小文字を区別するので `ja` と `JA` は別のキーとして読めるが、Golem は `[quotes]` のキーを英小文字にして持つので、一方の配列が使われない。
どのキーもそれだけでは正しいので、形の誤りの [G03164](#g03164) とは別のコードにする。
言語のタグとして読めないキーと、`ja-JP` のように副タグを含むキーは G03164 であり、比べる対象に含めない。
値が誤っているキーは比べる対象に含める。

参考文献のスタイルの `[bibliography.styles.<名前>.languages]` に、ASCII の英小文字にすると同じになるキーが二つ以上あるときも G03165 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
Golem は言語のタグを英小文字にして重ねるので、どちらの宣言を重ねるかが決まらない。
このときは副タグを含むキーも比べ、同じになるキーのすべてに一件ずつ出す。
位置は、それぞれのキーの位置である。

`style.toml` は読めず、本を組まない。
`[quotes]` では、位置は `style.toml` の中で後に書かれたキーの位置である。
`[quotes]` で三つ以上のキーが同じになるときは、二つ目以降のキーごとに一件ずつ出し、どれも最初のキーを先のキーとして示す。
同じ `style.toml` の値の検査のエラー（[G03164](#g03164) など）があれば、それと一緒に位置の順に出す。

- メッセージ: `[quotes] のキーが大文字と小文字だけ違います: <後のキー> と <先のキー>`、参考文献のスタイルでは `参考文献のスタイル <名前> の languages.<キー>: 大文字小文字を区別しない言語タグが重複しています`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.parseStyle`、参考文献のスタイルは `Golem.Project.BibliographyRequirements.bibliographyAllRequiredChecks`）
- ADR: [root ADR 0634](adr/0634-reject-quotes-keys-that-differ-only-in-case.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `ja = ["「」"]` と `JA = ["『』"]` のように、同じ言語を大文字と小文字で二度書いた。
- `[bibliography.styles.mine.languages.en]` と `[bibliography.styles.mine.languages.EN]` の二つの表を書いた。

### 直し方

キーを一つにまとめる。
使う配列を残し、ほかのキーの行を消す。
キーは `ja` のように英小文字で書く。
参考文献のスタイルでは、二つの表の中身を一つの表にまとめる。

## G03166

必須の項目がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` か参考文献のスタイルの宣言に、書かなければならない項目が無い（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
以前は [G03006](#g03006) だった。
対象は次のとおりである。

- TOML のスキーマが求めるキーが無い（`必須のキーがありません` の文言）。正規表現スタイル（`regex-styles` と `@style-def regex`）の `pattern` と `style`、`[paths]` の `anchors` の表の `at`、フレームの `position-anchor` の `point` などである。
- 見開きモードの `[page.grid]` の `position` に `gutter` が無い。
- `[notes.rule]` に `length` が無い。
- 参考文献のスタイルの宣言に、種類ごとのテンプレートや名前の表など、その宣言が求める項目が無い。`max` のある名前の表に `use-first` か `et-al` が無い場合を含む（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)、[root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)）。
- 同梱の参考文献スタイルに、名前の表が無い。
- 引用の位置の `chapter=` などのロケーターに、ラベルが無い。参考文献のスタイルを宣言していない場合と、宣言したスタイルの `locator-labels` にその種類が無い場合である。
- 書誌データの文献の種別に、宣言の書式（`types.<種別>`）も `types.default` も無い。
- `@style-def gradient` に必須の引数が無い。位置はその `@style-def` の行である（[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)）。

位置は、無い項目を持つはずの表か値の位置である。
参考文献のスタイルを宣言していない引用のロケーターのラベルでは、その引用の位置である。
評価で書誌データを書式に当てたときに見つけた欠け（宣言したスタイルのロケーターのラベル、文献の種別の書式）では、`style.toml` の先頭である。
注の中の引用では、その注の引用の位置である。

- メッセージ: `必須のキーがありません: <経路>`、`必須項目がありません`、`[notes.rule] には length が要ります`、`同梱の参考文献スタイルに名前の表がありません: <名前>`、`引用の位置 <ラベル> のラベルがありません。参考文献のスタイルを宣言して指定します`、`文献種別の書式がありません`、`locator-labels.<種類> がありません` など
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`、`Golem.Project.Style.Types`、`Golem.Project.BibliographyRequirements`、`Golem.Project.Bibliography.Builtin`）と評価（golem-eval の `Golem.Eval.Settings`、golem-evaluate の `Golem.Evaluate`、golem-assemble の `Golem.Assemble.BibliographyRecords`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)、[root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 表を書いたが、その表に要るキーを書き忘れた。
- 参考文献のスタイルを宣言せずに、ロケーターを書いた。

### 直し方

メッセージの示す項目を書く。

## G03167

この方向にパスの区間がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[paths]` の `anchors` で、節点のハンドル（`incoming` か `outgoing`）を、その向きに区間の無い節点に書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0571](adr/0571-name-path-anchor-points.md)）。
部分パスの最初の節点の `incoming` と、閉じていない部分パスの最後の節点の `outgoing` がこれにあたる。
以前は [G03006](#g03006) だった。
位置は、そのアンカーのハンドルのキーである。

- メッセージ: `この方向にパスの区間がないため、ハンドルを指定できません`。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.PathAnchors`）
- ADR: [root ADR 0571](adr/0571-name-path-anchor-points.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 部分パスの端の節点に、外側へのハンドルを書いた。

### 直し方

ハンドルを消すか、区間のある向きに書く。

## G03168

一つの節点の一つの向きにハンドルが二つあります

- 重大度: エラー
- 状態: 使用中

### 意味

`[paths]` の `anchors` で、二つ以上のアンカーが、同じ節点の同じ向きにハンドルを書いた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0571](adr/0571-name-path-anchor-points.md)）。
以前は [G03006](#g03006) だった。
重なったアンカーのそれぞれに一つずつ報告し、位置はそれぞれのハンドルのキーである。

- メッセージ: `同じ節点の同じ方向にハンドルを複数指定できません`。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.PathAnchors`）
- ADR: [root ADR 0571](adr/0571-name-path-anchor-points.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 同じ節点に名前の違うアンカーを二つ置き、両方にハンドルを書いた。

### 直し方

一つの節点の一つの向きには、ハンドルを一つだけ書く。

## G03169

グラデーションで塗るパスを閉じていません

- 重大度: エラー
- 状態: 使用中

### 意味

`[paths]` の `fill` にグラデーションを指定したパスに、`Z` で閉じていない部分パスがあるか、部分パスが無い（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)）。
以前は [G03006](#g03006) だった。
位置は、そのパスの `path` の値である。

- メッセージ: `グラデーションで塗るパスはすべての部分パスを Z で閉じます`。誤った箇所の経路を添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 塗るつもりのパスの最後に `Z` を書き忘れた。

### 直し方

部分パスをすべて `Z` で閉じるか、`fill` を外す。

## G03170

区切りの Emet 関数には引数を書けません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の区切りの `function` の `.emet` にある `command` のコマンドが、引数を取る（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。
区切りの関数は引数を取らない。
以前は [G03006](#g03006) だった。
コマンドが `.emet` に無いときは、このコードではなく [G03141](#g03141) である。
位置は、`[separators.<名前>]` の `command` の値の始まりである。

- メッセージ: `区切りの Emet 関数には引数を書けません: <名前>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 区切りのコマンドに、引数を取る関数を指定した。

### 直し方

引数を取らないコマンドを `.emet` に定義して、`command` に書く。

## G03171

参考文献の差し込みの数を表記で書けません

- 重大度: エラー
- 状態: 使用中

### 意味

参考文献の書式の差し込みの数が、その差し込みに指定した数の表記（丸数字、`ordinal-en` など）で書ける範囲の外にある（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
以前は [G03006](#g03006) だった。
数は、ページ別脚注の引用で確定した最初の注番号（`{first-note}`）、書誌データの欄の数（`{edition:ordinal-en}` の 0 と負数など）、並びの番号（`{number}`）である。
ページ別脚注の注番号はページが確定してから決まるので、PDF の組版（golem-typeset の `Golem.Typeset.Flow.Notes`）で調べ、このとき PDF の生成を中止する。
ほかの数は、評価で書式に当てるときに調べる。
エラーなので、ビルドは失敗する。
位置は `style.toml` の先頭である。
注の中の引用の評価では、その注の引用の位置である。

- メッセージ: `差し込み {<欄>} の数を <表記> で表せません: <数>`
- 段階とモジュール: 組版（golem-typeset の `Golem.Typeset.Flow.Notes`）と評価（golem-evaluate の `Golem.Evaluate`、golem-assemble の `Golem.Assemble.BibliographyRecords`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 丸数字のように書ける数の少ない表記を、注の多い章の `{first-note}` か、文献の多い並びの `{number}` に指定した。
- 書誌データの `edition` などに 0 か負の数があり、その欄に `ordinal-en` を指定した。

### 直し方

書ける数の多い表記に変えるか、書誌データの数を直す。

## G03250

[lists] の numbers の {{ と }} は使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[lists]` の `numbers` の書式に、括弧そのものを表す `{{` か `}}` を書いた。
書式の括弧そのものは、原稿と同じくバックスラッシュのエスケープ（`\{` と `\}`）で書く。
エラーは書式ごとに一つであり、同じ書式に一字の見本の差し込みもあれば、[G03251](#g03251) も出す。
エラーなので、ビルドは `--no-notices` を付けても失敗する。
位置はその書式の値である。

- メッセージ: `[lists] の numbers の {{ と }} は使えません。\{ と \} と書きます: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.parseStyle`）
- ADR: [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)

### 主な原因

- 以前の書き方に合わせて、括弧を `{{` と `}}` と書いた。

### 直し方

`{{` を `\{` に、`}}` を `\}` に書き換える。
TOML の基本の文字列（`"..."`）では `\` を `\\` と書くので、リテラル文字列（`'...'`）を使う。

書き換える前：

```toml
[lists]
numbers = ["{{{n}}}"]
```

書き換えた後：

```toml
[lists]
numbers = ['\{{n}\}']
```

## G03251

[lists] の numbers の一字の見本の差し込みは使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[lists]` の `numbers` の書式に、表記を一字の見本で選ぶ差し込み（`{1}`、`{一}`、`{①}`、`{a}`、`{A}`、`{i}`、`{I}`、`{イ}`、`{ア}`）を書いた。
表記は、`{n:<名前>}` と名前で選ぶ（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
見本と名前の対応は「直し方」にある。
エラーは書式ごとに一つであり、メッセージは書式の最初の見本の書き換え先を示す。
同じ書式に `{{` か `}}` もあれば、[G03250](#g03250) も出す。
エラーなので、ビルドは `--no-notices` を付けても失敗する。
位置はその書式の値である。

- メッセージ: `[lists] の numbers の {<見本>} は使えません。{n:<名前>} と書きます: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.parseStyle`）
- ADR: [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)

### 主な原因

- 以前の書き方に合わせて、表記を一字の見本で選んだ。

### 直し方

見本の差し込みを、メッセージの `{n:<名前>}` に書き換える。
`{1}` は `{n:arabic}`、`{一}` は `{n:kanji}`、`{①}` は `{n:circled}`、`{a}` と `{A}` は `{n:lower-alpha}` と `{n:upper-alpha}`、`{i}` と `{I}` は `{n:lower-roman}` と `{n:upper-roman}`、`{イ}` は `{n:iroha}`、`{ア}` は `{n:aiueo}` である。

書き換える前：

```toml
[lists]
numbers = ["{n}.", "({a})", "{一}、"]
```

書き換えた後：

```toml
[lists]
numbers = ["{n}.", "({n:lower-alpha})", "{n:kanji}、"]
```

## G03252

柱の書式の {{ と }} は使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のマスターページの柱の書式の行に、括弧そのものを表す `{{` か `}}` を書いた。
書式の括弧そのものは、バックスラッシュのエスケープ（`\{` と `\}`）で書く。
エラーは行ごとに一つである。
エラーなので、ビルドは `--no-notices` を付けても失敗する。
位置はその行の値である。

- メッセージ: `柱の書式の {{ と }} は使えません。\{ と \} と書きます: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.parseStyle`）
- ADR: [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)

### 主な原因

- 以前の書き方に合わせて、柱の書式の括弧を `{{` と `}}` と書いた。

### 直し方

`{{` を `\{` に、`}}` を `\}` に書き換え、リテラル文字列（`'...'`）で書く。

書き換える前：

```toml
[masters.body]
running-head = { position = "top-outside", content = ["{{{meta.title}}}"] }
```

書き換えた後：

```toml
[masters.body]
running-head = { position = "top-outside", content = ['\{{meta.title}\}'] }
```

## G03253

[notes] の mark-size は使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[notes]` に `mark-size` を書いた。
注の印の大きさは、印の文字スタイル（`[notes]` の `mark-style`、既定は組み込みの `note-mark`）の `size` で決める。
メッセージは、`mark-style` を書いた本ではその文字スタイルを、書いていない本では `note-mark` を移す先として示す。
`mark-size` と印の文字スタイルの `size` を両方書いた本でも、このエラーだけを出し、以前の競合の [G03006](#g03006)（[docs/adr/0214](adr/0214-mark-size-conflict-names-the-style-that-writes-the-size.md)）は出さない。
四つの旧記法（[G03250](#g03250) から [G03253](#g03253)）のどれかがある `style.toml` は、ほかの検査をせずに旧記法のエラーだけを報告する。
エラーなので、ビルドは `--no-notices` を付けても失敗する。
位置は `mark-size` の値である。

- メッセージ: `[notes] の mark-size は使えません。[character-styles.<印の文字スタイル>] の size に移します`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.parseStyle`）
- ADR: [ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)

### 主な原因

- 以前の書き方に合わせて、印の大きさを `mark-size` で書いた。

### 直し方

`mark-size` を消し、同じ値を印の文字スタイルの `size` に書く。
`mark-style` を書いていない本では `[character-styles.note-mark]` の `size` に書く。
`mark-style` で別の文字スタイルを指す本では、その文字スタイルの `size` に書く。
`mark-size` は、絶対の寸法が印の位置の文字の大きさを超えると、その文字の大きさで組んだ。
文字スタイルの `size` にはこの上限がなく、印の位置の文字より大きい値もそのまま組む。

書き換える前：

```toml
[notes]
mark-size = "0.65zw"
```

書き換えた後：

```toml
[character-styles.note-mark]
size = "0.65zw"
```

## G03254

組版用の値の名前が重複しています

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[values.length]`、`[values.aki]`、`[values.count]` に同じ名前を二度宣言した。
種類が違っても重複とする。
位置は後の宣言のキーである。

- メッセージ: `値の名前を重複して登録しています: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)

### 主な原因

- 同じ名前を二つの表に書いた。

### 直し方

一方の宣言とその参照に別の名前を付ける。

## G03255

組版用の値の名前が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

宣言のキーが英小文字で始まる英小文字、数字、ハイフンの名前ではない。
または単位名かアキ量の組み込み名を宣言した。
未参照の宣言も検査する。
位置は宣言のキーである。

- メッセージ: `値の名前が正しくありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)

### 主な原因

- 単位と同じ名前を宣言した。
- 大文字や日本語のキーを使った。

### 直し方

規則に合う、予約されていない名前へ変える。

## G03256

組版用の値の宣言が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

宣言の値が種類に合わないか、行数が 0 から 2147483647 の範囲を外れる。
宣言の循環は [G03162](#g03162)、`values` の表の形の誤りは [G03163](#g03163) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は宣言の値である。
宣言の右辺に書いた名前の宣言がない場合と、種類が違う場合は、このコードではなく G03257 と G03258 である（[docs/adr/0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)）。

- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`、`Golem.Project.Style.Local`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)、[docs/adr/0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)

### 主な原因

- 行数の加算結果が上限を超えた。

### 直し方

宣言値を種類と範囲に合わせる。

## G03257

組版用の値の参照先がありません

- 重大度: エラー
- 状態: 使用中

### 意味

長さ、アキ量、行数の欄、または値の宣言の右辺に書いた名前の宣言が `style.toml` にない。
位置は参照した値である。

- メッセージ: `値の名前がありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`、`Golem.Project.Style.Local`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)、[docs/adr/0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)

### 主な原因

- 名前の綴りが宣言と違う。
- 値の宣言の右辺に、宣言していない名前を書いた。

### 直し方

名前の綴りを直すか、対応する宣言を `style.toml` に足す。

## G03258

組版用の値の種類が違います

- 重大度: エラー
- 状態: 使用中

### 意味

参照先の宣言の種類（長さ、アキ量、行数）が、値を使う欄、または参照する側の宣言の種類と合わない。
位置は参照した値である。

- メッセージ: `値 <名前> の種類が違います: 要求 <種類>、実際 <種類>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Resolve`、`Golem.Project.Style.Local`）
- ADR: [docs/adr/0346](adr/0346-revise-named-layout-values.md)、[docs/adr/0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)

### 主な原因

- 長さの欄にアキ量や行数の名前を書いた。
- 長さの宣言の右辺に、アキ量や行数の宣言の名前を書いた。

### 直し方

欄と同じ種類の宣言を参照する。

## G03259

ページを持たない出力では、注にページごとの番号を振れません

- 重大度: 警告
- 状態: 使用中

### 意味

`style.toml` の `[notes]` の `numbering` が `"page"` の本を、HTML、EPUB、プレーンテキストのいずれかに組む（[ADR 0383](adr/0383-page-local-note-numbers.md)）。
これらの出力は固定したページを持たないので、注の番号をページごとに振れない。
出力は止めず、文書の組み立て（S1）の仮の番号、つまり本の全体の通し番号で、脚注と傍注を組む。
PDF だけのビルドでは出さない。
`golem check` は四つのターゲットを検査するので、注のある本では出る。
注も傍注もない本では出さない。
一つのビルドに一度だけ出し、位置は本の最初の注（脚注か傍注）である。

必要な条件が評価前に確定する場合は、本の静的な検査で報告する（[root ADR 0546](adr/0546-check-book-wide-conditions-before-evaluation.md)）。

- メッセージ: `[notes] の numbering = "page" は、ページを持たない出力（HTML、EPUB、プレーンテキスト）では使えないので、注に本の通し番号を振ります`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver.pageNumberingDiagnostics`）。`golem check` とビルドが出す
- ADR: [docs/adr/0383](adr/0383-page-local-note-numbers.md)

### 主な原因

- `numbering = "page"` の本のターゲットに、HTML、EPUB、プレーンテキストを含めた。

### 直し方

PDF でだけページごとの番号が要るなら、直さなくてよい。
HTML、EPUB、プレーンテキストの注は本の通し番号になる。
どの出力でも同じ番号が要るなら、`numbering` を `"chapter"`（既定）か `"book"` にする。

## G03260

フォントの役割の instance が文字列ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のフォントの役割（`[fonts.<役割>]`）の `instance` に、文字列でない値を書いた（[docs/adr/0358](adr/0358-font-instance-selection.md)）。
位置は `instance` の値である。

- メッセージ: `fonts.<役割>.instance には文字列を書きます（<型>が書かれています）`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0358](adr/0358-font-instance-selection.md)

### 主な原因

- `instance = 1` のように、名前付きインスタンスの名前を引用符で囲まなかった。
- `instance = ["Bold"]` のように、配列で書いた。

### 直し方

名前付きインスタンスの名前を、`instance = "Bold"` のように文字列で書く。

## G03261

フォントの役割の axes が表ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のフォントの役割（`[fonts.<役割>]`）の `axes` に、表でない値を書いた（[docs/adr/0358](adr/0358-font-instance-selection.md)）。
位置は `axes` の値である。

- メッセージ: `axes には軸のタグと数の表を書きます（{ wght = 650 } のように書きます） (fonts.<役割>.axes)`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0358](adr/0358-font-instance-selection.md)

### 主な原因

- `axes = 650` のように、軸のタグを書かずに数だけを書いた。
- `axes = [650]` のように、配列で書いた。

### 直し方

`axes = { wght = 650 }` のように、軸のタグと数の表を書く。

## G03262

軸の値が数ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のフォントの役割（`[fonts.<役割>]`）の `axes` の軸の値に、数でない値を書いた（[docs/adr/0358](adr/0358-font-instance-selection.md)）。
位置はその軸の値である。

- メッセージ: `軸の値には数を書きます (fonts.<役割>.axes.<タグ>)`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0358](adr/0358-font-instance-selection.md)

### 主な原因

- `axes = { wght = "650" }` のように、数を引用符で囲んだ。
- 軸の値に真偽値や表を書いた。

### 直し方

`axes = { wght = 650 }` のように、軸の値を数で書く。

## G03263

軸の値が有限の数ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のフォントの役割（`[fonts.<役割>]`）の `axes` の軸の値に、無限大か NaN（`inf`、`-inf`、`nan`）を書いた（[docs/adr/0358](adr/0358-font-instance-selection.md)）。
位置はその軸の値である。

- メッセージ: `軸の値には有限の数を書きます (fonts.<役割>.axes.<タグ>)`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0358](adr/0358-font-instance-selection.md)

### 主な原因

- 軸の値に `inf` か `nan` を書いた。

### 直し方

軸の値を有限の数で書く。
フォントの軸の範囲は、フォントを読むときに確かめる（[G08112](#g08112)）。

## G03264

[printings] の format に改行があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に改行を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。
刷は一行に一つなので、書式に改行は書けない。

- メッセージ: `[printings] の format が正しくありません（改行は書けません） (printings.format)`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- `format` に `\n` を書いたか、複数行の文字列で書いた。

### 直し方

改行を消し、書式を一行にする。

## G03265

[printings] の format に表にない欄があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、欄の表（`printing`、`year`、`month`、`day`、`date`、`edition`）にない名前の欄を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。

- メッセージ: `[printings] の format が正しくありません（表にない欄です: {<名前>}）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- `{volume}` のように、表にない名前を書いた。
- `{Year}` のように、名前の大文字と小文字を誤った。
- `{:kanji}` のように、名前を書かずに表記だけを書いた。

### 直し方

欄の名前を、表の名前に直す。
文字の `{` は `\{` か `{{` と書く。

## G03266

[printings] の format の欄に表記を書いています

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、欄に表記を付けた（`{edition:kanji}` や `{year:}`）（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。
刷の書式の欄は、どれも文字の欄なので、表記を書けない。

- メッセージ: `[printings] の format が正しくありません（数でない差し込みには表記を書けません: {<欄>}）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- `{edition:kanji}` のように、ほかの書式の数の差し込みと同じく表記を書いた。
- `{year:}` のように、空の表記を書いた。

### 直し方

`:` と表記を消す。
欄はいつも算用数字で書く。

## G03267

[printings] の format に閉じていない { があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、閉じていない `{` を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。

- メッセージ: `[printings] の format が正しくありません（閉じていない { があります。文字の { は {{ と書きます）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)（文言）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- `{year` のように、欄の `}` を書き忘れた。
- 文字の `{` を `{{` と書かなかった。

### 直し方

欄を `}` で閉じるか、文字の `{` を `{{` と書く。

## G03268

[printings] の format に対応する { のない } があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、対応する `{` のない `}` を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。

- メッセージ: `[printings] の format が正しくありません（対応する { のない } があります。文字の } は }} と書きます）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)（文言）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- `year}` のように、欄の `{` を書き忘れた。
- 文字の `}` を `}}` と書かなかった。

### 直し方

欄の `{` を足すか、文字の `}` を `}}` と書く。

## G03269

[printings] の format に空の欄 {} があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、空の欄 `{}` を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。

- メッセージ: `[printings] の format が正しくありません（空の差し込み {} があります）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0428](adr/0428-recommend-doubled-braces-for-the-empty-printings-field.md)（直し方）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- 欄の名前を書き忘れた。
- 文字の `{}` を `{{}}` と書かなかった。

### 直し方

欄の名前を書くか、文字の `{` と `}` を `{{` と `}}` と書く。

## G03270

[printings] の format の \ の後の字が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、`\` の後に `{`、`}`、`\` のどれでもない字を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。

- メッセージ: `[printings] の format が正しくありません（\ の後には {、}、\ のどれかを書きます: \<字>）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- `\a` のように、エスケープできない字の前に `\` を書いた。
- 文字の `\` を一つだけ書いた。

### 直し方

文字の `\` は `\\` と書く。
`\` の後に書けるのは `{`、`}`、`\` だけである。

## G03271

[printings] の format の末尾に \ があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[printings]` の `format` に、書式の末尾に `\` を書いた（[docs/adr/0375](adr/0375-printings-format.md)）。
位置は `format` の値である。
書式に二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す（[docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。

- メッセージ: `[printings] の format が正しくありません（書式の末尾に \ があります。文字の \ は \\ と書きます）: <書式>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）
- ADR: [docs/adr/0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)（定めた）、[docs/adr/0375](adr/0375-printings-format.md)

### 主な原因

- 書式の最後の文字の `\` を一つだけ書いた。

### 直し方

文字の `\` は `\\` と書く。

## G03272

ページ対応表がありません

- 重大度: エラー
- 状態: 使用中

### 意味

EPUB のページ一覧に使う対応表を解決できないので、EPUB 生成を止める。
page-map のファイルが存在しない。

- メッセージ: `EPUB の page-map を読み込めません: ...`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver.writeEpubTarget`）。EPUB のビルドが出す
- ADR: [docs/adr/0386](adr/0386-page-list-and-page-colors.md)

### 主な原因

page-map のファイルが存在しない。

### 直し方

page-map のパスを直すか、対応表を置く。

## G03273

ページ対応表を読み込めません

- 重大度: エラー
- 状態: 使用中

### 意味

EPUB のページ一覧に使う対応表を解決できないので、EPUB 生成を止める。
ページ対応表の読み取りに失敗した。

- メッセージ: `EPUB の page-map を読み込めません: ...`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver.writeEpubTarget`）。EPUB のビルドが出す
- ADR: [docs/adr/0386](adr/0386-page-list-and-page-colors.md)

### 主な原因

ページ対応表の読み取りに失敗した。

### 直し方

ファイルの権限と読み取り先を確かめる。

## G03274

ページ対応表の JSON が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

EPUB のページ一覧に使う対応表を解決できないので、EPUB 生成を止める。
対応表を JSON として読み取れない。

- メッセージ: `EPUB の page-map を読み込めません: ...`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver.writeEpubTarget`）。EPUB のビルドが出す
- ADR: [docs/adr/0386](adr/0386-page-list-and-page-colors.md)

### 主な原因

対応表を JSON として読み取れない。

### 直し方

JSON の構文を直す。

## G03275

ページ対応表の項目が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

EPUB のページ一覧に使う対応表を解決できないので、EPUB 生成を止める。
必要な項目がないか、型、表示ノンブル、物理ページ順が不正である。

- メッセージ: `EPUB の page-map を読み込めません: ...`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver.writeEpubTarget`）。EPUB のビルドが出す
- ADR: [docs/adr/0386](adr/0386-page-list-and-page-colors.md)

### 主な原因

必要な項目がないか、型、表示ノンブル、物理ページ順が不正である。

### 直し方

sources と pages の項目と型を確かめ、物理ページを正の整数の昇順にする。

## G03276

ページ対応表が古い原稿を指しています

- 重大度: エラー
- 状態: 使用中

### 意味

EPUB のページ一覧に使う対応表を解決できないので、EPUB 生成を止める。
sources の SHA-256 が今の原稿と一致しないか、原稿にないファイルを含む。

- メッセージ: `EPUB の page-map を読み込めません: ...`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver.writeEpubTarget`）。EPUB のビルドが出す
- ADR: [docs/adr/0386](adr/0386-page-list-and-page-colors.md)

### 主な原因

sources の SHA-256 が今の原稿と一致しないか、原稿にないファイルを含む。

### 直し方

今の固定ページ版と原稿から対応表を作り直す。

## G03277

ページ対応表の本文位置が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

EPUB のページ一覧に使う対応表を解決できないので、EPUB 生成を止める。
本文位置が原稿の範囲外か、原稿の文書順に並んでいない。

- メッセージ: `EPUB の page-map を読み込めません: ...`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver.writeEpubTarget`）。EPUB のビルドが出す
- ADR: [docs/adr/0386](adr/0386-page-list-and-page-colors.md)

### 主な原因

本文位置が原稿の範囲外か、原稿の文書順に並んでいない。

### 直し方

file、line、character と原稿の文書順を確かめる。

## G03278

章末の注にはページごとの番号を使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[endnotes]` の `numbering` に `"page"` を書いた（[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
章末の注（`[endnote]`）は、どの出力でも章の末尾の一覧にまとめるので、印を置いた物理ページの番号を振る意味がない。
`style.toml` を読む段階で誤りとし、ビルドを止める。
`[notes]` の `numbering = "page"`（[ADR 0383](adr/0383-page-local-note-numbers.md)）は、この誤りにならない。

- メッセージ: `章末の注にはページごとの番号を使えません。[endnotes] の numbering には "chapter"、"file"、"book" のどれかを書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.endnoteChecks`）。位置は `numbering` の値である
- ADR: [docs/adr/0412](adr/0412-a-separate-channel-for-endnotes.md)

### 主な原因

- `[notes]` の設定を写して、`[endnotes]` にも `numbering = "page"` を書いた。

### 直し方

`[endnotes]` の `numbering` を `"chapter"`（既定）、`"file"`、`"book"` のどれかにする。

## G03279

style.toml のファイルのパスがプロジェクトの外を指しています

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[fonts]` のフォントとそのライセンスの文書（`ja-license`、`latin-license`、`ipa-license`、[root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)）か、`[color]` の `intent` の ICC プロファイルのパスが、プロジェクトの外を指している。
プロジェクトの外とは、絶対パス、URL、プロジェクトルートの外に出るパス、プロジェクトの外のファイルを指すシンボリックリンクである。
先のファイルがないシンボリックリンクは、ないファイルとして [G03010](#g03010)、[G03283](#g03283)、[G08002](#g08002)、[G08006](#g08006) になる。
どのターゲットでも、どのプロファイルでもエラーであり、ターゲットを一つも書かない。
プレーンテキストのビルドと `golem check` も報告する。
同じパスについては一つだけ出し、位置は `style.toml` の先頭である。
LSP は出さない。

- メッセージ: パスの誤りの文言とパス（`プロジェクトルートの外を指しています: <パス>`、`絶対パスは使えません: <パス>`、`URL は使えません: <パス>`）
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset.FontProvider` と `Golem.Typeset.Flow.Figures`）
- ADR: [docs/adr/0421](adr/0421-epub-determinism-per-version-and-fonts-outside-the-project.md)

### 主な原因

- `[fonts]` に、ほかのプロジェクトやシステムのフォントのパスを書いた。
- `fonts/` に、プロジェクトの外のフォントを指すシンボリックリンクを置いた。

### 直し方

ファイルをプロジェクトの中に写し、`style.toml` のパスをプロジェクトルートからの相対パスに直す。

## G03280

manifest.toml の fonts の値の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.html]` か `[targets.epub]` の `fonts` に、`"generic"` と `"embed"` のどちらでもない値を書いた。
文字列でない値もこの誤りとする。
`manifest.toml` のほかの誤りと同じく、位置は誤った値であり、出力を一つも書かない。

- メッセージ: `fonts に書けるのは "generic" か "embed" です: <値>`、または文字列でない値について TOML のスキーマの誤りの文言（`<経路> には文字列を書きます（<型>が書かれています）`）。前者には ` (targets.html.fonts)` のように経路を後ろに添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Manifest`）
- ADR: [docs/adr/0423](adr/0423-generic-font-families-for-html-and-epub.md)

### 主な原因

- 総称の書体の名前（`"serif"` など）を `fonts` に書いた。総称の書体は、`style.toml` の役割の `generic-family` に書く。
- 大文字で書いた（`"Embed"`）。

### 直し方

フォントを同梱しないなら `fonts` を消すか `"generic"` に、同梱するなら `"embed"` にする。

## G03281

フォントの役割の generic-family の値の誤りです

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[fonts.<役割>]` の `generic-family` に、`"serif"`、`"sans-serif"`、`"monospace"` のどれでもない値を書いた。
文字列でない値もこの誤りとする。
`style.toml` のほかの誤りと同じく、位置は誤った値である。

- メッセージ: `generic-family に使えない値です: <値>（serif, sans-serif, monospace のどれか）`、または文字列でない値について TOML のスキーマの誤りの文言（`<経路> には文字列を書きます（<型>が書かれています）`）。前者には ` (fonts.body.generic-family)` のように経路を後ろに添える
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [docs/adr/0423](adr/0423-generic-font-families-for-html-and-epub.md)

### 主な原因

- 書体の名前（`"mincho"`、`"Noto Serif JP"` など）を書いた。
- CSS のほかの総称（`"system-ui"`、`"ui-serif"` など）を書いた。どのフォントにも当たらないことがあるので、受け付けない。

### 直し方

明朝の系統なら `"serif"`、ゴシックの系統なら `"sans-serif"`、等幅なら `"monospace"` にする。

## G03282

フォントのライセンスの文書を指定していません

- 重大度: エラー
- 状態: 使用中

### 意味

`fonts = "embed"` の HTML か EPUB が写すフォントのうち、ライセンスの文書のキー（`ja` のフォントなら `ja-license`、`latin` のフォントなら `latin-license`、`ipa` のフォントなら `ipa-license`）を書いていないものがある。
写すフォントとは、`[fonts]` のフォントのうち、ファイルがあるものである（ファイルがないフォントは [G03010](#g03010) になり、写さない）。
dev と prod のどちらでも、フォントを同梱する該当のターゲットを書かない。
`fonts = "generic"` のターゲットと PDF とプレーンテキストは、このコードを出さず、書く。
LSP は、フォントのファイルを調べずに `style.toml` に警告を出す。

- メッセージ: `フォントのライセンスの文書を指定していません: [fonts.<役割>] の <ja か latin>-license（<フォントのパス>）`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)、[root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)

### 主な原因

- `fonts = "embed"` を書いた本の `style.toml` に、ライセンスの文書のキーを書いていない。[root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md) より前に作った本で起きる。

### 直し方

`style.toml` のその役割に、フォントのライセンスの文書のパスを書く（`ja-license = "fonts/LICENSE-NotoSerifJP.txt"` など）。
フォントを同梱しなくてよければ、`manifest.toml` のその出力の `fonts` を消すか `"generic"` にする。

## G03283

フォントのライセンスの文書のファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`fonts = "embed"` の HTML か EPUB が写すフォントの `ja-license`、`latin-license`、`ipa-license` のどれかが指すファイルがない。
ファイルがないフォントのライセンスの文書は写さないので、調べない。
dev と prod のどちらでも、フォントを同梱する該当のターゲットを書かない。
パスがプロジェクトの外を指すときは、このコードではなく [G03279](#g03279) である。
LSP は出さない。

- メッセージ: `フォントのライセンスの文書のファイルがありません: <パス>`
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)、[root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)

### 主な原因

- `ja-license`、`latin-license`、`ipa-license` のパスの綴りを誤った。
- ライセンスの文書を置いていない。

### 直し方

ライセンスの文書を置くか、パスを直す。

## G03284

fonts に写す同じ名前のファイルの中身が違います

- 重大度: エラー
- 状態: 使用中

### 意味

`fonts = "embed"` の HTML か EPUB が `fonts/` に写すファイル（フォントとそのライセンスの文書）のうち、二つ以上が同じ出力の名前（`fonts/<ファイル名>`）になり、中身のバイト列が違う。
フォントどうし、ライセンスの文書どうし、フォントとライセンスの文書のどの組でも起きる。
中身が同じなら、一つだけ写し、このコードを出さない。
dev でも prod でも、フォントを同梱するそのターゲットを書かない。
片方を黙って落とすと、別のフォントで組んだ出力や、別のフォントのライセンスを添えた出力ができるためである。
同じ名前ごとに一つ出し、位置は `style.toml` の先頭である。
LSP は出さない。

- メッセージ: `fonts に写す同じ名前のファイルの中身が違います: fonts/<ファイル名>（<パス>、<パス>、…）`。その名前になるパスをすべて、バイト列の昇順に並べる
- 段階とモジュール: プロジェクト（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)

### 主な原因

- 別のフォントのライセンスの文書が、同じ名前（`OFL.txt` など）で別のフォルダにある。
- 別のフォルダに、同じ名前の別のフォントがある。

### 直し方

ファイルの名前を付け替えて、`style.toml` のパスを直す。
Golem は、名前を付け替えてぶつかりを避けることはしない。

## G03285

フレームの形が一つに決まりません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[frames.<名前>]` が、矩形のキー（`x`、`y`、`width`、`height`）と `path` を両方持つか、どちらも持たない。
フレームの形は、矩形か閉じたパスのどちらか一方で決める。
両方を持つときは `path` の値の位置に、どちらも持たないときはフレームの表の位置に出す。
`style.toml` を読むときに出すので、`golem check` と LSP でも出る。

- メッセージ: `フレーム <名前> は矩形のキー（x、y、width、height）と path の両方を持っています。どちらか一方を書きます`、`フレーム <名前> は矩形のキー（x、y、width、height）も path も持っていません。どちらか一方を書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- 矩形のフレームを円の `path` に書き換え、`x`、`y`、`width`、`height` を消し忘れた。
- 段落スタイルや `text` だけを書き、形を書かなかった。

### 直し方

矩形のキーを四つとも書くか、`path` を書くか、どちらか一方にする。

## G03286

フレームの矩形のキーが足りません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[frames.<名前>]` が、`path` を持たず、矩形のキー（`x`、`y`、`width`、`height`）の一部だけを持つ。
矩形のフレームは、四つのキーをすべて持つ。
位置はフレームの表である。

- メッセージ: `フレーム <名前> の矩形のキーが足りません: <足りないキー>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- `width` と `height` だけを書き、位置（`x`、`y`）を書かなかった。

### 直し方

メッセージに挙げたキーを足す。

## G03287

フレームのパスに閉じていない部分パスがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[frames.<名前>]` の `path` が、`Z` で閉じていない部分パスを持つ。
テキストフレームは閉じたパスの内側に文字を置くので、どの部分パスも閉じる。
位置は `path` の値である。

- メッセージ: `フレーム <名前> の path に閉じていない部分パスがあります。部分パスを Z で閉じます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- パスのデータの最後の `Z` を書き忘れた。
- 二つめの部分パス（`M` で始まる部分）を閉じていない。

### 直し方

各部分パスの終わりに `Z` を書く。

## G03288

左右固定モードではフレームとパスの x-from に inside と outside を使えません

- 重大度: エラー
- 状態: 使用中

### 意味

左右固定モード（`[page]` の `layout = "single"`）で、`[frames.<名前>]` か `[paths.<名前>]` の `x-from` に `inside` か `outside` を書いた。
パスは、フレームと同じ原因なので、同じコードにする（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。
左右固定モードでは、ページの偶奇で左右を反転しないので、のどと小口が決まらない。
位置は `x-from` の値である。

- メッセージ: `左右固定モードではフレームの x-from に inside と outside を使えません。left を使います（frames.<名前>.x-from）`（フレーム）、`左右固定モードではパスの x-from に inside と outside を使えません。left を使います（paths.<名前>.x-from）`（パス）
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- 見開きの本のスタイルを、左右固定モードの本に流用した。

### 直し方

`x-from = "left"` にするか、`x-from` を消す。

## G03289

[frames] にないフレームの名前です

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の `@frame` や生成されたフレームの名前、または `[masters.<名前>]` の `frames` の名前が、`style.toml` の `[frames]` にない。
原稿ではコマンド全体、関数やプラグインの出力ではフレーム、マスターページでは `frames` の値の位置を指す。
`golem check` と LSP でも出る。

- メッセージ: `[frames] にないフレームの名前です: <名前>`（`@frame`）、`マスター <マスター> の frames に、[frames] にないフレームの名前があります: <名前>`（マスターページ）
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、文書の組み立て（golem-evaluate の `Golem.Evaluate`）、マスターページの検査はプロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

- フレームの名前を書き誤った。
- `[frames.<名前>]` を消したが、原稿かマスターページに名前が残っている。

### 直し方

名前を `[frames]` にある名前に直すか、`[frames.<名前>]` を足す。

## G03295

@import に * がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`@import` を、`*` のない `パス as 名前空間` の形で書いた。
名前空間つきの取り込みは `パス * as 名前空間` と書く（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。
`golem migrate` の規則 `import-star-0451` は、この形を `パス * as 名前空間` に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
プロジェクトの外のファイルを評価するときも、同じ関数で調べるので、このコードになる。
位置はその `@import` のブロック全体である。

- メッセージ: `「@import パス as 名前空間」の形は使えません。「@import <パス> * as <名前空間>」と書きます`。パスは書いたとおり（文字列なら引用符を含めて）示す
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Imports`）。プロジェクトの外のファイルを評価するときは、golem-eval の `Golem.Eval.File.Block` が同じ関数で調べる
- ADR: [docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)

### 主な原因

- `*` を足す前の書き方の原稿を使っている。

### 直し方

`golem migrate` を動かすか、`as` の前に `*` を書く。

## G03296

title-format を書式として読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`[headings.<階層>]`、段落スタイル、`@style-def` の `title-format` の文字列が、題の書式として読めない。
未知の差し込み、差し込みの後の表記（`{number:kanji}`）、閉じない `{`、対応のない `}`、空の差し込み `{}`、`\` の後の誤った文字、`{{` と `}}`、改行が当たる。
`title-format` は新しいキーなので、旧記法の `{{` と `}}` を波括弧として読まない。
書式は前から読み、最初の誤りで止まるので、値ごとに一つ出す。
値が文字列でないときは [G03142](#g03142) である。
位置は `style.toml` の値か、`@style-def` の行である。

- メッセージ: `title-format を書式として読めません: <理由>`。`style.toml` では、末尾にキーの道筋（`(headings.1.title-format)` など）を添える。`@style-def` では、`@style-def の値が不正です: ` の後に続く
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Types`）、`@style-def` は評価（golem-eval の `Golem.Eval.Settings`）
- ADR: [root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)

### 主な原因

- 差し込みの名前の綴りを誤った（`{nmber}`）。
- 柱の書式の旧記法にならって、波括弧を `{{` と `}}` で書いた。

### 直し方

差し込みを `{number}`、`{title}`、`{separator}`、`{meta.<キー>}`、`{set.<名前>}`、`{set.<名前空間>.<名前>}`、`{vars.<名前>}` のどれかにする。
文字の波括弧は `\{` と `\}` と書く。

## G03297

題の書式が参照する [vars] の変数がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`title-format` の `{vars.<名前>}`（`?` なし）の名前が、`manifest.toml` の `[vars]` にない。
表の中の値（`{vars.author.short}`）では、途中の表がない場合と、途中の値が表でない場合も当たる。
`style.toml` と `@style-def` を読んだところで検査し、書いた値の差し込みごとに一つ出す。
柱の [G03111](#g03111) とは、参照する場所が別の原因なので、コードを分ける。
位置は `style.toml` の値か、`@style-def` の行である。

- メッセージ: `題の書式が参照する変数 <名前> が [vars] にありません`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.TitleFormats`）。`@style-def` のものは評価の後に出す
- ADR: [root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)

### 主な原因

- 名前の綴りを誤った。
- `[vars]` から変数を消した。

### 直し方

`[vars]` に変数を書くか、名前を直す。
値がなくてもよい差し込みなら、`{vars.<名前>?}` と書く。

## G03298

題の書式に出せない [vars] の値です

- 重大度: エラー
- 状態: 使用中

### 意味

`title-format` の `{vars.<名前>}` の値が、文字列でも数でもない（真偽値、配列、表）。
`?` を付けても、値があればこのコードになる。
検査の段階、出る数、位置は [G03297](#g03297) と同じである。
柱の [G03112](#g03112) とは、参照する場所が別の原因なので、コードを分ける。

- メッセージ: `題の書式に出せるのは文字列と数です: vars.<名前> は <型>`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.TitleFormats`）。`@style-def` のものは評価の後に出す
- ADR: [root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)

### 主な原因

- 配列や表の全体を題に出そうとした。

### 直し方

表の中の値なら `{vars.author.short}` のように値まで書く。
配列は、`[vars]` に題に出す文字列を別に書く。

## G03299

題の書式が参照する [metadata] のキーがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`title-format` の `{meta.<キー>}`（`?` なし）のキーが、`manifest.toml` の `[metadata]` にない。
書けるキーは柱の書式と同じ（`title`、`title_reading`、`edition`、`publisher`、`date`、`language`、`id`）であり、`title`、`date`、`language`、`id` はつねにある。
検査の段階、出る数、位置は [G03297](#g03297) と同じである。

- メッセージ: `題の書式が参照する [metadata] の <キー> がありません`
- 段階とモジュール: プロジェクト（golem-evaluate の `Golem.Evaluate.TitleFormats`）。`@style-def` のものは評価の後に出す
- ADR: [root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)

### 主な原因

- `[metadata]` に `publisher` や `edition` を書いていない。

### 直し方

`[metadata]` にキーを書く。
値がなくてもよい差し込みなら、`{meta.<キー>?}` と書く。

## G03300

輪郭のパスを読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[outlines.<名前>]` の `path` が、輪郭として使えない。
`path` が無いとき、文字列でないとき、パスのデータとして読めないとき、空のとき、閉じていない部分パスがあるときに出す。
読めない輪郭の一つごとに、`path` の値の位置（`path` が無いときは表の位置）に出す。
`golem check` と LSP でも出る。
この輪郭を指す図版は、矩形の除外領域で組み、[G02285](#g02285) は出さない。

- メッセージ: `輪郭 <名前> のパスを読めません: <理由>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md)

### 主な原因

- `M`、`L`、`C`、`Z` の絶対座標のほかのコマンド（`Q`、`A`、相対座標の `m` など）を書いた。
- 部分パスを `Z` で閉じていない。

### 直し方

パスを、`M`、`L`、`C`、`Z` の絶対座標で書き、部分パスをすべて `Z` で閉じる。
座標は単位を書かない数で、画像の固有の座標（ピクセル、SVG の `viewBox` の単位、PDF のページの pt）で書く。

## G03301

段落スタイル <名前> は drop-lines と fit-characters の両方を持っています

- 重大度: エラー
- 状態: 使用中

### 意味

`based-on` をたどって決まった段落スタイルが、`drop-lines`（ドロップキャップ）と `fit-characters`（字取り）の両方を持つ。
ドロップキャップは段落の始めの字を大きく組み、字取りは一行の段落を指定の幅に組むので、一つの段落に両方は当たらない。
継いだキーも数えるので、`drop-lines` を持つ段落スタイルを `based-on` で継ぎ、自分で `fit-characters` を書いた段落スタイルもこのエラーになる。
両方を持つ段落スタイルごとに一つ出す。
位置は、その段落スタイルの定義（`style.toml` では `[paragraph-styles.<名前>]` の見出しの表の名前、原稿では `@style-def`）である。
エラーの後は、その段落スタイルの段落を、二つのキーが無いものとして組む。

- メッセージ: `段落スタイル <名前> は drop-lines と fit-characters の両方を持っています。どちらか一方を書きます`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0466](adr/0466-fit-characters.md)

### 主な原因

- ドロップキャップの段落スタイルを `based-on` で継いで、字取りの段落スタイルを作った。
- 一つの段落スタイルに、両方のキーを書いた。

### 直し方

どちらか一方のキーを消す。
継いだ `drop-lines` が要らないなら、`based-on` を `drop-lines` を持たない段落スタイルに変える。

## G03302

見出しの paragraph-style が指す段落スタイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[headings.<階層>]` の `paragraph-style` が、無い段落スタイルを指す。
当てはまる値ごとに一つ出し、位置はその値とする。
エラーの後は、`paragraph-style` を省いたものとして見出しを組む。

- メッセージ: `見出しの paragraph-style が指す段落スタイル <名前> がありません`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0468](adr/0468-paragraph-styles-for-headings-and-lists.md)

### 主な原因

- `paragraph-style` に書いた名前に誤りがある。
- 段落スタイルの定義を消した後、見出しの参照を残した。

### 直し方

`[paragraph-styles.<名前>]` を定義するか、`paragraph-style` を存在する名前に直す。
段落スタイルを当てないなら、そのキーを消す。
## G03303

参考文献のスタイル <名前> がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[bibliography]` の `style` が、決まった名前でも、`[bibliography.styles.<名前>]` に宣言した名前でもない。
位置は `style` の値である。

- メッセージ: `参考文献のスタイル <名前> がありません`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Bibliography`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

スタイルの名前を書き違えたか、宣言を書いていない。

### 直し方

決まった名前か、宣言したスタイルの名前を書く。

## G03304

参考文献のスタイル <名前> の <キー> を書式として読めません

- 重大度: エラー
- 状態: 使用中

### 意味

宣言の差し込み片、項目の頭の書式、名前の頭文字の書式を読めない。
未知の差し込み、閉じない括弧、未知の数の表記などが対象である。
書いた値ごとに一つ出し、位置はその値である。
配列の二つの値が同じ誤りでも、それぞれに出す。

- メッセージ: `参考文献のスタイル <名前> の <キー> を書式として読めません: <理由>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Bibliography`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

- 差し込みの名前か数の表記を書き違えた。
- `{` を `}` で閉じていない。
- 名前の頭文字の書式に `{i}` のほかの差し込みを書いた。

### 直し方

メッセージの示す値を直す。
文字としての `{` と `}` は、書式のエスケープで書く。

## G03305

<名前> は決まったスタイルの名前なので、宣言できません

- 重大度: エラー
- 状態: 使用中

### 意味

`[bibliography.styles.<名前>]` の名前が、処理系の持つ決まったスタイルの名前と同じである。
宣言ごとに一つ出し、位置はその宣言の表である。

- メッセージ: `<名前> は決まったスタイルの名前なので、宣言できません`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Bibliography`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

同梱の宣言を、元と同じ名前で写した。

### 直し方

宣言に別の名前を付け、`style` にその名前を書く。

## G03306

著者名の並べ替えのキーがありません

- 重大度: 警告
- 状態: 使用中

### 意味

参考文献の一覧を著者順に並べる宣言で、第一著者の漢字かかなを含む姓に `golem-sort-key` が無い。
キーの値が空文字列か空白だけの場合も、読みが無いものとして扱う。
当てはまる著者名ごとに一度出し、その名前は符号位置の順で並べる。
一覧を組まない本と、`sort` に `author` が無い宣言では出さない。
位置は `style.toml` の先頭である。

- メッセージ: `著者名 <名前> に並べ替えのキー（golem-sort-key）がありません。符号位置の順で並べます`
- 段階とモジュール: 文献の一覧の解決（golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)

### 主な原因

- 著者の姓の読みを CSL-JSON の `golem-sort-key` に書いていない。

### 直し方

著者の名前に `golem-sort-key` を書き、空白以外の文字を含む読みを指定する。

## G03307

文献の欄の値の後にピリオドが重なります

- 重大度: 警告
- 状態: 使用中

### 意味

参考文献の一覧の項目か、注に出す文献の書式で、欄の値が `.` で終わり、その直後の書式の文字列が `.` で始まる。
出力には `..` がそのまま出る。
処理系は `..` を一つにまとめず、出力を変えない。
差し込みの無い欄の文字列を省いた後の並びで調べる。
欄どうし、書式の文字列どうし、書式の文字列の後の欄の重なりと、本文の引用の印は調べない。
当てはまる箇所ごとに一つ出す。
一覧の項目ごとと、注に出す文献の出現ごとに数え、出力の形式の数では増やさない。
同じ文献を三つの注で引けば、注について三つ出る。
位置は `style.toml` の先頭である。
文献のデータの項目には、ファイルの中の位置が無いためである。

- メッセージ: `文献 <キー> の <欄> が「.」で終わり、続く書式の文字列が「.」で始まるので、「..」と出力します`
- 段階とモジュール: 文献の一覧と注の解決（golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0487](adr/0487-warn-of-a-doubled-period-in-bibliography-entries.md)

### 主な原因

- 名を `J.` のように頭文字とピリオドで書いた著者を、著者の後の区切りを `'. {year}'` のように書く書式（同梱の chicago-author-date、unified-linguistics、sist02 など）で組んだ。
- 書名などの欄の値が `.` で終わり、書式の次の文字列が `.` で始まる。

### 直し方

次のどちらかで直す。

- 文献の欄の値から、末尾の `.` を除く。名なら `"given": "J"` のように書く。
- 名の書式で `initials = true` を使い、`initial-format` を `.` で終わらない値（`'{i}'` など）にする。

## G03308

行送りが文字の大きさより小さいので、行の字面が重なります

- 重大度: 警告
- 状態: 使用中

### 意味

自由な配置（`[page.grid]` の `alignment = "free"`）で、行送りが、その行送りで組む文字の大きさより小さい。
同じ段落で続く行は、字面が行送りと文字の大きさの差だけ離れるので、行送りが文字の大きさより小さいと、行の字面が重なる。
段落スタイルでは、その段落スタイルの行送りと文字の大きさを比べる。
見出しでは、`paragraph-style` で結び付けた段落スタイルの行送りと、`[headings.<階層>]` の文字の大きさを比べる。
どちらも組版で使う値で比べ、`based-on` で継いだ値も含める。
`line-pitch = "auto"` は版面の行送りに、`zw` はその段落の文字の大きさ（見出しでは見出しの文字の大きさ）に換算する。
当てはまる段落スタイルと見出しの階層ごとに一つ出し、本文で使わない段落スタイルと階層にも出す。
格子への配置、`[page.grid]` が無い `style.toml`、[G03006](#g03006) か [G03144](#g03144) になる行送りでは出さない。
位置は、`based-on` の鎖で `line-pitch` を書いた最も近い段落スタイルの `line-pitch` の値である。
`line-pitch` を書いた段落スタイルが無いときは出さない。
出力は変えず、字面が重なるまま組む。

- メッセージ: 段落スタイルでは `段落スタイル <名前> の行送り（line-pitch）が文字の大きさ（size）より小さいので、この段落スタイルの段落は行の字面が重なります`、見出しでは `見出し <階層> の行送り（段落スタイル <名前> の line-pitch）が文字の大きさ（size）より小さいので、二行以上の見出しは行の字面が重なります`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Fonts`）
- ADR: [root ADR 0489](adr/0489-warn-when-a-line-pitch-is-smaller-than-the-size.md)

### 主な原因

- 段落スタイルの `line-pitch` を、`size` より小さく書いた。
- `size` を大きくした段落スタイルが、小さい `line-pitch` を `based-on` で継いだ。
- 見出しの `size` を、結び付けた段落スタイルの `line-pitch` より大きくした。

### 直し方

`line-pitch` を `size` 以上にする。
見出しでは、結び付けた段落スタイルの `line-pitch` を見出しの `size` 以上にするか、見出しの `size` を小さくする。
字面の重なりを意図したときは、そのまま組める。

## G03309

[paths] のパスに path がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[paths.<名前>]` に、パスのデータの `path` のキーが無い。
`path` の無いパスは、置く形が決まらない。
位置は `[paths.<名前>]` の表である。

- メッセージ: `パス <名前> に path がありません`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- `[paths.<名前>]` に `unit` や `line-style` だけを書き、`path` を書き忘れた。

### 直し方

`path = "M 20 40 L 190 40"` のように、パスのデータを書く。

## G03310

マスターページの paths に、[paths] にないパスの名前があります

- 重大度: エラー
- 状態: 使用中

### 意味

`[masters.<名前>]` の `paths` に挙げた名前が、`style.toml` の `[paths]` に無い。
名前ごとに一つ出す。
位置は `paths` の値である。

- メッセージ: `マスター <マスター> の paths に、[paths] にないパスの名前があります: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- パスの名前を書き誤った。
- `[paths.<名前>]` を消したが、マスターページに名前が残っている。

### 直し方

名前を `[paths]` にある名前に直すか、`[paths.<名前>]` を足す。

## G03311

[line-styles] にない線のスタイルの名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`[frames.<名前>]` か `[paths.<名前>]` の `line-style` の名前が、`style.toml` の `[line-styles]` に無い。
`[table-styles.<名前>]` の罫（`frame-before` など）に書いた線のスタイルの名前が `[line-styles]` に無いときも、このコードとする（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
`line-style` と罫の値の位置ごとに一つ出す。
位置はその値である。

- メッセージ: `[line-styles] にない線のスタイルの名前です: <線のスタイル>（<frames か paths>.<名前>.line-style）`、`[line-styles] にない線のスタイルの名前です: <線のスタイル>（table-styles.<名前>.<罫>）`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)

### 主な原因

- 線のスタイルの名前を書き誤った。
- `[line-styles.<名前>]` を定義していない。

### 直し方

名前を `[line-styles]` にある名前に直すか、`[line-styles.<名前>]` を足す。

## G03312

パスに長さが 0 の部分パスがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`[paths.<名前>]` か `[frames.<名前>]` の `path` に、すべての点（曲線の制御点を含む）が同じ位置にある部分パスがある。
長さが 0 の部分パスは、線を引けない。
部分パスごとに一つ出す。
位置は `path` の値である。

- メッセージ: `パスに長さが 0 の部分パスがあります（<frames か paths>.<名前>.path の <番号> 番目の部分パス）`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)

### 主な原因

- `M 20 40 L 20 40` のように、始点と同じ点へ線分を引いた。

### 直し方

部分パスの点を直すか、その部分パスを消す。

## G03313

マスターページの paths のパスに line-style がなく、何も描きません

- 重大度: 警告
- 状態: 使用中

### 意味

`[masters.<名前>]` の `paths` に挙げたパスが `line-style` も `fill` も持たない。
線のスタイルも塗りも無いパスは何も描かないので、書いた設定が出力に表れないことを知らせる。
マスターページと名前ごとに一つ出す。
出力は変えない。
位置は `paths` の値である。

- メッセージ: `マスター <マスター> の paths のパスに line-style がなく、何も描きません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.pathStyleWarnings`、golem-evaluate の `Golem.Evaluate` が出す）
- ADR: [root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、[root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

### 主な原因

- `[paths.<名前>]` に描画の指定を書き忘れた。

### 直し方

`[paths.<名前>]` に `line-style = "<線のスタイル>"` を書く。
閉じたパスは `fill = "gradient:<名前>"` で塗ることもできる。
パスを描かない場合は、マスターページの `paths` から名前を消す。

## G03314

[tables] の table-style の表のスタイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[tables]` の `table-style` の名前が、組み込みの `default` でも `[table-styles]` のキーでもない（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
表の数によらず一度だけ出し、`@style` を書かない表の既定の表のスタイルを `default` とする。
位置は `table-style` の値である。

- メッセージ: `[tables] の table-style の表のスタイルがありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)

### 主な原因

- 表のスタイルの名前を書き誤った。
- `[table-styles.<名前>]` を定義していない。

### 直し方

名前を `default` か `[table-styles]` にある名前に直すか、`[table-styles.<名前>]` を足す。

## G03315

フレームに text と image の両方があります

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[frames.<名前>]` に、`text` と `image` の両方がある。
フレームの中身は、文字か画像のどちらか一方である。
フレームごとに一件、`image` の値の位置に出す。

- メッセージ: `フレーム <名前> は text と image の両方を持っています。中身は文字か画像のどちらか一方です`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- 文字のフレームを写真の欄に変えたが、`text` を残した。

### 直し方

`text` か `image` の一方を消す。
両方を置くには、フレームを二つ定義する。

## G03316

based-on のマスターページがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[masters.<名前>]` の `based-on` が、`[masters]` にないマスターページを指す。
そのマスターページは、親を持たないものとして扱う。
位置は `based-on` の値である。

- メッセージ: `マスター <マスター> の based-on のマスターページがありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- 親のマスターページの名前を書き誤った。
- 親の `[masters.<名前>]` を消したが、`based-on` が残っている。

### 直し方

`based-on` を `[masters]` にある名前に直すか、消す。

## G03317

based-on をたどると自分に戻ります

- 重大度: エラー
- 状態: 使用中

### 意味

`based-on` をたどると、そのマスターページに戻る。
輪の各マスターページの `based-on` の位置に一つずつ出し、輪の長さが k なら k 個出る。
輪の `based-on` は、無いものとして扱う。

- メッセージ: `マスター <マスター> の based-on をたどると、マスター <マスター> に戻ります`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- `a` を `b` に、`b` を `a` に基づけた。
- マスターページを自分自身に基づけた。

### 直し方

輪のどれかの `based-on` を消し、親から子へ一方向にたどれるようにする。

## G03318

body-frame が、そのマスターページの frames にありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[masters.<名前>]` の `body-frame` が、そのマスターページの `frames`（親から引き継いだものを含む）にない。
位置は `body-frame` の値である。

- メッセージ: `マスター <マスター> の body-frame が、そのマスターページの frames にありません: <フレーム>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- `frames` にフレームを挙げ忘れた。
- フレームの名前を書き誤った。

### 直し方

フレームを `frames` に挙げるか、`body-frame` を `frames` にある名前に直す。

## G03319

マニフェストの body-frame が、そのファイルのマスターページの frames にありません

- 重大度: エラー
- 状態: 使用中

### 意味

マニフェストの章の項目の `body-frame` が、そのファイルのマスターページ（項目の `master`、無ければ `body`、それも無ければ名前の順で最初のマスターページ）の `frames` にない。
`@master` で切り替えていないページのマスターページと照らす。
位置はマニフェストの先頭で、章の項目ごとに一つ出す。

- メッセージ: `章 <パス> の body-frame が、そのファイルのマスターページ <マスター> の frames にありません: <フレーム>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks.manifestBodyFrameDiagnostics`、golem-evaluate の `Golem.Evaluate` が出す）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- マスターページの `frames` にフレームを挙げ忘れた。
- 項目の `master` と `body-frame` の組み合わせを誤った。

### 直し方

そのファイルのマスターページの `frames` にフレームを挙げるか、`body-frame` を直す。

## G03320

マスターフレームが矩形ではありません

- 重大度: エラー
- 状態: 使用中

### 意味

`body-frame` に挙げたフレームが、`path` で書いたフレームである。
マスターフレームは、`x`、`y`、`width`、`height` で書く矩形でなければならない。

- メッセージ: `マスター <マスター> の body-frame <フレーム> は、矩形のフレームではありません。マスターフレームには x、y、width、height で矩形を書きます`（`style.toml`）、`章 <パス> の body-frame <フレーム> は、矩形のフレームではありません。マスターフレームには x、y、width、height で矩形を書きます`（マニフェスト）
- 段階とモジュール: プロジェクト（`style.toml` は golem-project の `Golem.Project.Style.Checks`、マニフェストは同じモジュールの `manifestBodyFrameDiagnostics` を golem-evaluate の `Golem.Evaluate` が呼ぶ）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- パスで書いたフレームを `body-frame` に挙げた。

### 直し方

フレームを矩形で書くか、別の矩形のフレームを `body-frame` にする。

## G03321

マスターフレームの行長の向きの長さが、版面の行長と違います

- 重大度: エラー
- 状態: 使用中

### 意味

マスターフレームの行長の向きの長さ（横組みでは `width`、縦組みでは `height`）が、版面の行長の向きの長さ（段組みでは段の幅と段間の和）と違う。
行の分け方はページを決める前に行うので、ページごとに行長を変えられない。

- メッセージ: `マスター <マスター> の body-frame <フレーム> は、行長の向きの長さ（<長さ>）が、版面の行長（<長さ>）と違います`（`style.toml`）、`章 <パス> の body-frame <フレーム> は、行長の向きの長さ（<長さ>）が、版面の行長（<長さ>）と違います`（マニフェスト）
- 段階とモジュール: プロジェクト（`style.toml` は golem-project の `Golem.Project.Style.Checks`、マニフェストは同じモジュールの `manifestBodyFrameDiagnostics` を golem-evaluate の `Golem.Evaluate` が呼ぶ）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- フレームの幅を版面の行長と違う値にした。
- `[page.grid]` の字数や段数を変えたが、フレームを直していない。

### 直し方

フレームの行長の向きの長さを、版面の行長と同じにする。

## G03322

マスターフレームには text も image も書けません

- 重大度: エラー
- 状態: 使用中

### 意味

マスターフレームのフレームに `text` か `image` がある。
マスターフレームには本文だけを流し、枠の線だけを描く。
`image` は [root ADR 0527](adr/0527-images-as-the-content-of-frames.md) の画像の中身である。

- メッセージ: `マスター <マスター> の body-frame <フレーム> は、マスターフレームには本文だけを流すので、text も image も書けません`（`style.toml`）、`章 <パス> の body-frame <フレーム> は、マスターフレームには本文だけを流すので、text も image も書けません`（マニフェスト）
- 段階とモジュール: プロジェクト（`style.toml` は golem-project の `Golem.Project.Style.Checks`、マニフェストは同じモジュールの `manifestBodyFrameDiagnostics` を golem-evaluate の `Golem.Evaluate` が呼ぶ）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)

### 主な原因

- 普通のフレームとして使っていたフレームを `body-frame` に挙げた。

### 直し方

`text` と `image` を消すか、別のフレームを `body-frame` にする。

## G03323

マスターフレームの行の進む向きの長さが、文字の大きさより短くなっています

- 重大度: エラー
- 状態: 使用中

### 意味

マスターフレームの行の進む向きの長さ（横組みでは `height`、縦組みでは `width`）が、`[page.grid]` の文字の大きさより短く、一行も置けない。

- メッセージ: `マスター <マスター> の body-frame <フレーム> は、行の進む向きの長さ（<長さ>）が、文字の大きさ（<長さ>）より短くなっています`（`style.toml`）、`章 <パス> の body-frame <フレーム> は、行の進む向きの長さ（<長さ>）が、文字の大きさ（<長さ>）より短くなっています`（マニフェスト）
- 段階とモジュール: プロジェクト（`style.toml` は golem-project の `Golem.Project.Style.Checks`、マニフェストは同じモジュールの `manifestBodyFrameDiagnostics` を golem-evaluate の `Golem.Evaluate` が呼ぶ）
- ADR: [root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)

### 主な原因

- フレームの高さ（縦組みでは幅）を小さくしすぎた。

### 直し方

行の進む向きの長さを、文字の大きさ以上にする。

## G03324

アンカーポイントの番号が範囲外です

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のアンカーポイントに書いた部分パス番号か節点番号が、そのパスの範囲に入らない。

- メッセージ: `アンカーポイントの部分パス番号が範囲外です: <番号>` または `アンカーポイントの節点番号が範囲外です: <番号>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0571](adr/0571-name-path-anchor-points.md)

### 主な原因

- 部分パスや節点を 0 から数えた。
- 曲線の制御点や、`Z` で暗黙に戻る始点を節点として数えた。

### 直し方

部分パスを 1 から数える。
各部分パスの始点を 1 とし、線分とベジェ曲線の終点を 2 から数える。

## G03325

フレームが参照するパスが見つかりません

- 重大度: エラー
- 状態: 使用中

### 意味

矩形フレームの `position-anchor.path` に指定した名前のパスが、`[paths]` に無い。

- メッセージ: `フレームの position-anchor が参照するパスがありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0571](adr/0571-name-path-anchor-points.md)

### 主な原因

- パスの名前を変更した。

### 直し方

`position-anchor.path` に、`[paths]` に定義したパスの名前を書く。

## G03326

フレームが参照するアンカーポイントが見つかりません

- 重大度: エラー
- 状態: 使用中

### 意味

矩形フレームの `position-anchor.point` に指定した名前が、参照先のパスの `anchors` に無い。

- メッセージ: `フレームの position-anchor が参照するアンカーポイントがありません: <名前>`
- 段階とモジュール: プロジェクト（golem-project の `Golem.Project.Style.Checks`）
- ADR: [root ADR 0571](adr/0571-name-path-anchor-points.md)

### 主な原因

- 同じ名前のアンカーポイントを別のパスに定義した。

### 直し方

`position-anchor.point` に、そのパスの `anchors` で定義した名前を書く。

## G03327

知らない移行の規則です

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の `--rule` に、規則の一覧に無い名前を書いた。
このときは、どのファイルも書き換えない。
位置は持たず、パスの代わりに `--rule` を示す。

- メッセージ: `知らない移行の規則です（golem migrate --list で一覧できます）: <名前>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- 規則の名前の綴りを誤った。
- 規則の名前から、根拠の ADR の番号を落とした（`ruby` と書いた、など）。

### 直し方

`golem migrate --list` で規則の名前を確かめ、その名前を `--rule` に書く。

## G03328

.gm でないファイルは移行しません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の対象のファイルの拡張子が `.gm` でない。
`golem migrate` は原稿だけを書き換え、`style.toml`、`manifest.toml`、`.emet`、表のファイルは対象にしない。
このときは、どのファイルも書き換えない。
位置は、そのファイルの先頭である。

- メッセージ: `.gm でないファイルは移行しません: <パス>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- `golem migrate` の引数に、原稿でないファイルを渡した。
- プロジェクトの章に、拡張子が `.gm` でないファイルがある。

### 直し方

引数から、`.gm` でないファイルを除く。
章のファイルなら、拡張子を `.gm` にする。

## G03329

ファイルを読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の対象のファイルが、権限などで読めない。
このときは、どのファイルも書き換えない。
位置は、そのファイルの先頭である。

- メッセージ: `ファイルを読めません: <パス>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- ファイルに読む権限が無い。

### 直し方

ファイルの権限を確かめ、読めるようにする。

## G03330

UTF-8 として読めないため移行しません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の対象のファイルに、UTF-8 として読めないバイト列がある。
このときは、どのファイルも書き換えない。
位置は、そのファイルの先頭である。
ビルドで同じファイルを読むときは、[G01001](#g01001) になる。

- メッセージ: `UTF-8 として読めないため移行しません: <パス>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- Shift_JIS など、UTF-8 でない符号化でファイルを保存した。

### 直し方

ファイルを UTF-8 で保存し直す。

## G03331

シンボリックリンクのパスは移行しません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の対象のパスが、シンボリックリンクである。
`golem migrate` はファイルを一時ファイルと置き換えるので、リンクを書き換えるとリンクがふつうのファイルになる。
そのため、リンクを対象にしない。
このときは、どのファイルも書き換えない。
位置は、そのパスの先頭である。

- メッセージ: `シンボリックリンクのパスは移行しません: <パス>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- `golem migrate` の引数か、プロジェクトの章に、シンボリックリンクを書いた。

### 直し方

リンクの指す先のファイルのパスを、`golem migrate` の引数に書く。

## G03332

規則で書き換えた原稿に構文の誤りがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の規則で書き換えた原稿に、構文の誤りがある。
書き換える前の原稿に構文の誤りが無いときにだけ出すので、規則の不具合を示す。
このときは、どのファイルも書き換えない。
位置は、そのファイルの先頭である。

- メッセージ: `規則 <規則の名前> で書き換えた原稿に構文の誤りがあります（規則の不具合です）: <構文の誤りのコード。複数なら「、」で区切る>`
- 段階とモジュール: プロジェクト（golem-fmt の `Golem.Fmt.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- 規則の不具合。

### 直し方

不具合として報告する。
それまでは、その規則のほかの規則を `--rule` で一つずつ並べて移行し、残った旧記法を手で書き直す。

## G03333

同じ表に @table-style と @style があります

- 重大度: お知らせ
- 状態: 使用中

### 意味

`golem migrate` の規則 `table-style-0542` が、旧 `@table-style` と `@style` の両方が付いた表を見つけた。
`@table-style` を `@style` に書き換えると、同じ表に `@style` が二つになるので、規則はその箇所を書き換えない。
ほかの箇所は書き換える。
位置は、その `@table-style` の名前である。

- メッセージ: `同じ表に @style もあるので、@table-style を @style に書き換えません。どちらか一つにしてください`
- 段階とモジュール: プロジェクト（golem-fmt の `Golem.Fmt.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- 旧 `@table-style` を残したまま、同じ表に `@style` を足した。

### 直し方

表に使う表のスタイルを決め、`@style` 一つにする。

## G03334

読んだ後にファイルが変わりました

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` がファイルを置き換える前に、そのファイルが読んだときから変わっていた。
このときは、そのファイルとその後のファイルを書き換えない。
すでに置き換えたファイルは、そのまま残る。
置き換えたファイルのパスは、標準出力に出ている。
位置は、そのファイルの先頭である。

- メッセージ: `読んだ後にファイルが変わったので、このファイルとこの後のファイルを書き換えません: <パス>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- `golem migrate` が動いているあいだに、エディタなどでファイルを保存した。

### 直し方

ファイルを保存し終えてから、`golem migrate` をもう一度動かす。
すでに置き換えたファイルは、二度目に書き換わらない。

## G03335

ファイルを書き換えられませんでした

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` が、一時ファイルへの書き込みか、一時ファイルとの置き換えに失敗した。
このときは、そのファイルとその後のファイルを書き換えない。
すでに置き換えたファイルは、そのまま残る。
位置は、そのファイルの先頭である。

- メッセージ: `ファイルを書き換えられませんでした: <パス>`
- 段階とモジュール: プロジェクト（golem-cli の `Golem.Cli.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- ファイルのあるフォルダに書く権限が無い。
- ディスクの空きが無い。

### 直し方

フォルダの権限とディスクの空きを確かめ、`golem migrate` をもう一度動かす。

## G03336

一つの表に @table-style が二つ以上あります

- 重大度: エラー
- 状態: 使用中

### 意味

`golem migrate` の規則 `table-style-0542` が、`@style` の無い表に旧 `@table-style` が二つ以上付いているのを見つけた。
どれを `@style` にするかを決められないので、規則はその表を書き換えない。
エラーなので、`golem migrate` はどのファイルも書き換えず、`--check` でも終了コード 1 で終わる。
二つ目からの `@table-style` の一つごとに出す。
位置は、その `@table-style` のコマンドの名前である。

- メッセージ: `一つの表に @table-style が二つ以上あるので、どれを @style にするか決められず、書き換えません。一つにしてください`
- 段階とモジュール: プロジェクト（golem-fmt の `Golem.Fmt.Migrate`）
- ADR: [root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)

### 主な原因

- 旧記法で、一つの表に `@table-style` を二つ以上書いていた。旧記法のビルドでは、表は最初の `@table-style` を使っていた（[G02320](#g02320)）。

### 直し方

表に使う表のスタイルを一つ決め、ほかの `@table-style` を消してから、`golem migrate` をもう一度動かす。

## G04001

ラベルが重複しています

- 重大度: エラー
- 状態: 使用中

### 意味

同じラベルを二つ以上の要素に付けた。
注の `label` のラベルも、`@label` のラベルと同じ名前の集まりに入る（[root ADR 0422](adr/0422-references-to-notes.md)）。
マニフェストの章の順、ファイルの中の順で、二つ目以降のそれぞれに一つ出る。
位置はラベルを付けたブロックか注であり、関連情報に最初の定義の位置を示す。

- メッセージ: `ラベルが重複しています: <ラベル>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)

### 主な原因

- 同じラベルを二つの要素に付けた。関連情報に最初の定義の位置を示す。

### 直し方

どちらかのラベルを別の名前にする。

## G04002

@toc は文書に一つだけ置けます

- 重大度: エラー
- 状態: 使用中

### 意味

文書（すべての章のファイル）に `@toc` が二つ以上ある。
二つ目以降の `@toc` のそれぞれに一つ出る。
関連情報に、一つ目の `@toc` の位置を示す。

- メッセージ: `@toc は文書に一つだけ置けます`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)

### 主な原因

- 文書に `@toc` を二つ以上書いた。

### 直し方

`@toc` を一つにする。
関連情報が示す一つ目の `@toc` を残すなら、この診断が出た `@toc` をすべて消す。

## G04003

存在しないラベルへの参照です

- 重大度: エラー
- 状態: 使用中

### 意味

相互参照（`ref-number`、`ref-title`、`ref-page`）が、どこにも付いていないラベルを指す。
参照の種類を問わない。
位置は参照であり、参照は何も出力しない。

- メッセージ: `存在しないラベルへの参照です: <ラベル>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)（[golem-lsp ADR 0002](golem-lsp/adr/0002-utf8-position-encoding.md) がテストの例として触れる）

### 主な原因

- 相互参照のラベルの綴りを誤った。
- 参照先に `@label` を付けていない。
- `@note` と `@endnote` の名前を参照に書いた。この名前はファイルの中の名前で、ラベルではない（[root ADR 0422](adr/0422-references-to-notes.md)）。

### 直し方

ラベルの綴りを確かめ、参照先に `@label` か、注の `label` を付ける。

## G04004

章の外にある図版、表、コードに、章番号を使う番号を振れません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の図番号の書式（`figures.number`）が `{chapter}` を使うのに、章の番号を持たない図版がある。
リスト番号の書式（`[code]` の `number`、既定 `リスト{chapter}-{n}`）が `{chapter}` を使うのに、章の番号を持たない、キャプションのあるコードブロックがある場合も、この誤りとする。
表番号の書式（`[tables]` の `number`、既定 `表{chapter}-{n}`）が `{chapter}` を使うのに、章の番号を持たない、キャプションのある表がある場合も同じである（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
章は、番号を持つ階層 1 の見出しから、次の階層 1 の見出しまでである。
最初の章の見出しより前の図版とコードブロックと表と、`@nonumber` の階層 1 の見出し（あとがきなど）の後のものが、章の外になる。
キャプションのないコードブロックと表と、`@nonumber` を付けた図版とコードブロックと表は番号を持たないので、この誤りにならない（[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)）。
位置は図版かコードブロックか表のブロックである。

- メッセージ: `章の外にある図版、表、コードには、章番号を使う番号を振れません。章は番号を持つ階層 1 の見出しから始まります。番号を振らないなら @nonumber を付けます`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)（コードブロックの条件は [golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md) が加えた。メッセージの `@nonumber` の案内は [docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md) が足した。表とメッセージの「図版、表、コード」は [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md) が足した）

### 主な原因

- 図番号、リスト番号、表番号の書式が `{chapter}` を使うのに、最初の章の見出しより前に図版か、キャプションのあるコードブロックか表を置いた。
- 図番号、リスト番号、表番号の書式が `{chapter}` を使うのに、`@nonumber` の階層 1 の見出し（あとがきなど）の後に図版か、キャプションのあるコードブロックか表を置いた。

### 直し方

図版とコードブロックと表を章の中に移すか、番号の書式から `{chapter}` を外す。
番号の要らない図版とコードブロックと表（前付けや後書きの図など）なら、`@nonumber` を付ける。

## G04005

番号を持たない要素への参照です

- 重大度: エラー
- 状態: 使用中

### 意味

`ref-number` が、番号を持たない要素を指す。
番号を持つのは、`@nonumber` のない見出し、`@nonumber` のない図版、`@nonumber` のない、キャプションを付けたコードブロックと表である。
ラベルを付けた脚注、傍注、章末の注も番号を持つ（[root ADR 0422](adr/0422-references-to-notes.md)）。
位置は参照であり、参照は何も出力しない。

- メッセージ: `番号を持たない要素への参照です: <ラベル>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)、[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)（コードブロック）、[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)（`@nonumber` の図版とコードブロック）、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)（表）

### 主な原因

- `ref-number` で、番号のない見出しや `@nonumber` の図版、キャプションのない表など、番号を持たない要素を指した。

### 直し方

題を参照するなら `ref-title` を使う。
番号を参照するなら、番号の付く要素にラベルを移す。

## G04006

題を持たない要素への参照です

- 重大度: エラー
- 状態: 使用中

### 意味

`ref-title` が、題を持たない要素を指す。
題を持つのは、見出し（`@toc-title` があればそれ）、図版（代替テキスト）、キャプションを付けたコードブロックと表（キャプション）である。
段落、リスト、キャプションのないコードブロックと表などに付けたラベルは、`ref-title` で参照できない。
注（`[note]`、`[sidenote]`、`[endnote]`）も題を持たないので、注の `label` のラベルは `ref-title` で参照できない（[root ADR 0422](adr/0422-references-to-notes.md)）。
位置は参照であり、参照は何も出力しない。

- メッセージ: `題を持たない要素への参照です: <ラベル>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)、[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)（コードブロック）、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)（表）

### 主な原因

- 段落、リスト、キャプションのない表などに付けたラベルを `ref-title` で指した。
- 注の `label` のラベルを `ref-title` で指した。注の番号は `ref-number` で参照する。
- 題を参照するつもりで、見出しではなく、見出しの次の段落にラベルを付けた。

### 直し方

題を参照するなら、見出しか図版にラベルを移す。
その箇所のページを参照するなら `ref-page` を使う。

## G04007

@number が自動で振られる番号と同じです

- 重大度: お知らせ
- 状態: 使用中

### 意味

見出しか番号付きリストの項目の `@number N` が、`@number` がなくても振られる番号と同じである。
今は効果がないが、項目を入れ替えたときに番号を固定してしまう。
見出しの番号は文書の組み立てで求めた番号と比べ、`@nonumber` の見出しが番号を消費しないことも含めて判定する。
リストの項目の前に `@number` を置くと、その項目から別のリストになる。
その場合は、直前のリストの続きとして振られる番号と比べる。
位置は `@number` の行である。

- メッセージ: `@number <N> は自動で振られる番号と同じです`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)

### 主な原因

- 番号を確かめるつもりで、自動の番号と同じ `@number` を書いた。
- 前の項目を消して、`@number` の番号が自動の番号と一致した。

### 直し方

`@number` の行を消す。
番号は自動で振られる。

## G04008

本の最後の改ページは効果がありません

- 重大度: お知らせ
- 状態: 使用中

### 意味

本の最後のファイルで、最後のブロックの後に改ページ（`@page-break`、`@column-break`）しかない。
本の最後の改ページは捨てられるので、白ページは作られない。
ファイルの末尾の改ページは次のファイルに適用されるので、本の最後のファイルのものだけを対象にする。
改ページが続く場合は、一つずつ出す。
位置は改ページのコマンドの行である。

- メッセージ: `本の最後の改ページは効果がありません`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[docs/adr/0017](adr/0017-forced-page-breaks.md)

### 主な原因

- 白ページを作るつもりで、本の最後に `@page-break` を書いた。
- 章ごとに末尾へ改ページを書く習慣で、最後の章にも書いた。

### 直し方

本の最後の改ページを消す。

## G04009

本の最後の `@blank-line` は効果がありません

- 重大度: お知らせ
- 状態: 使用中

### 意味

本の最後のブロックの後に、`@blank-line` しかない。
`kind = "blank"` の区切りは解決後に行アキになるため、同じ診断を受ける。
メッセージの `@blank-line` は内部の行アキを指す。
間とその後に改ページ（`@page-break`、`@column-break`）、`@need-lines`、`@page-lines`、`@no-page-break` があっても同じである。
本の最後の行アキは、すべての出力で捨てる。
ファイルの末尾の `@blank-line` は次のファイルの最初のブロックの前に置かれるので、本の全体で後にブロックがないものだけを対象にする。
`@blank-line` が続く場合は、一つずつ出す。
位置は `@blank-line` の行である。

- メッセージ: `本の最後の @blank-line は効果がありません`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0046](adr/0046-blank-line-command.md)

### 主な原因

- 最後の章の末尾に、空きを残すつもりで `@blank-line` を書いた。
- 最後の章の末尾に、`kind = "blank"` の区切りを置いた。

### 直し方

本の最後の `@blank-line` を消す。
末尾の blank 区切りも、空きが不要なら消す。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G04009"` を加えると、このお知らせを出さなくなる。

## G04010

`@blank-line` の直後に改ページがあります

- 重大度: 警告
- 状態: 使用中

### 意味

`@blank-line` の直後に、ほかのブロックを挟まずに `@page-break` か `@column-break` がある。
`kind = "blank"` の区切りが改ページの直前にある場合も同じで、メッセージの `@blank-line` は内部の行アキを指す。
間に `@need-lines`、`@page-lines`、ほかの `@blank-line` があっても同じ位置とみなす。
ファイルの末尾の `@blank-line` と、次のファイルの先頭の改ページの組み合わせも対象にする。
行アキは次のブロックの前に置くので、改ページの前の行アキは、PDF では必ず改ページの後の段の先頭に移って捨てられる。
HTML、EPUB、プレーンテキストで空きが出ると媒体のあいだで結果が食い違うので、その行アキをすべての出力で捨てる。
位置は `@blank-line` の行である。
本の最後では [G04009](#g04009) も出る。

- メッセージ: `@blank-line の直後に @page-break があります`、`@blank-line の直後に @column-break があります`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0046](adr/0046-blank-line-command.md)

### 主な原因

- 章の終わりに空きを入れてから改ページした。
- `kind = "blank"` の区切りの直後に明示的な改ページを書いた。
- 改ページの後の本文を下げるつもりで、改ページの前に `@blank-line` を書いた。

### 直し方

改ページの前の `@blank-line` を消す。
blank 区切りも、改ページの直前では効果がなければ消す。
改ページの後の段の先頭の行アキも捨てられるので、改ページの後の本文を下げる用途には使えない。

## G04011

`@blank-line` の行数がページの行数以上なので捨てます

- 重大度: お知らせ
- 状態: 使用中

### 意味

`@blank-line` の行数が、`style.toml` の `[page.grid]` の `lines`（ページの行数）以上である。
続けて書いた `@blank-line`（間に `@need-lines`、`@page-lines`、`@no-page-break` しかないもの）は、行数の和で判定する。
ファイルの末尾の `@blank-line` と、次のファイルの先頭の `@blank-line` も続けて書いたものとみなす。
PDF では、ページの行数以上の行アキは次のブロックの最初の行とともに一つの段に入らないので、必ず段の先頭で捨てられる。
HTML、EPUB、プレーンテキストに残ると、媒体のあいだで結果が食い違い、出力が行数に比例して膨らむので、その行アキをすべての出力で捨てる。
`@blank-line` が続く場合は、一つずつ出す。
位置は `@blank-line` の行である。
`@page-lines` による段の行数の増減は、判定に含めない。
`[page.grid]` のない本では判定しない。
[G04009](#g04009) か [G04010](#g04010) で捨てる行アキには出さない。

必要な条件が評価前に確定する場合は、本の静的な検査で報告する（[root ADR 0546](adr/0546-check-book-wide-conditions-before-evaluation.md)）。

- メッセージ: `@blank-line の行数 <n> がページの行数 <L> 以上なので捨てます`。`<n>` は続けて書いた `@blank-line` の行数の和、`<L>` はページの行数である。
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0047](adr/0047-blank-line-limit.md)

### 主な原因

- 段やページの全体を空けるつもりで、ページの行数以上の `@blank-line` を書いた。
- 判型を変えて、ページの行数が減った。

### 直し方

ページを改めたいなら、`@blank-line` を `@page-break` に書き換える。
空きを残したいなら、行数をページの行数より少なくする。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G04011"` を加えると、このお知らせを出さなくなる。

## G04012

見出しの番号を書式の表記で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

見出しの番号を、`style.toml` の `[headings.<階層>]` の `number` の書式の表記で表せない（[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
`circled` は 1 から 50 まで、ローマ数字は 1 から 3999 まで、`iroha` は 47 まで、`aiueo` は 46 まで、`note-symbols` は 7 までを表せ、ラテン文字とローマ数字と丸数字は 0 を表せない。
上の階層の差し込み（`{1}` など）も、飛ばした階層の値 0 を含めて調べる。
算用数字やほかの表記に替えては書かない。
見出しの番号の文字は、目次、柱、`[ref-number]` にも写るので、文書の組み立てで報告し、PDF、HTML、EPUB、プレーンテキストのどれも書かない。
同じ入力から同じ diagnostics が出るようにするためである。
一つの書式に表せない差し込みが二つあるときは、書式の左から最初の差し込みについて一つだけ出す。
位置はその見出しのブロックである。
`@nonumber` の見出しは番号を持たないので、報告しない。

- メッセージ: `[headings.<階層>] の number <書式> の {<差し込み>} では、<番号> を表せません`。`<書式>` は `style.toml` に書いた形、`<差し込み>` は `n:circled` のように差し込みの中身である
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0213](adr/0213-numbers-the-number-formats-cannot-write.md)

### 主な原因

- `circled` や `note-symbols` のように表せる範囲の小さい表記の書式で、見出しが多すぎる。
- `@number 0` を、0 を表せない表記の見出しに書いた。

### 直し方

`[headings.<階層>]` の `number` を、算用数字（`{n}`）などの表せる表記に替えるか、原稿の `@number` を直す。

## G04013

図番号を書式の表記で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

図版の番号を、`style.toml` の `[figures]` の `number` の書式の表記で表せない（[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
表せる範囲と、すべてのターゲットを書かないことは [G04012](#g04012) と同じである。
一つの書式に表せない差し込みが二つあるときは、書式の左から最初の差し込みについて一つだけ出す。
位置はその図版のブロックである。

- メッセージ: `[figures] の number <書式> の {<差し込み>} では、<番号> を表せません`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0213](adr/0213-numbers-the-number-formats-cannot-write.md)

### 主な原因

- 表せる範囲の小さい表記の書式で、一つの章の図版が多すぎる。
- `{chapter}` に表せる範囲の小さい表記を使い、章が多すぎる。

### 直し方

`[figures]` の `number` を、算用数字などの表せる表記に替える。

## G04014

リスト番号を書式の表記で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

キャプションを付けたコードブロックの番号を、`style.toml` の `[code]` の `number` の書式の表記で表せない（[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
表せる範囲と、すべてのターゲットを書かないことは [G04012](#g04012) と同じである。
一つの書式に表せない差し込みが二つあるときは、書式の左から最初の差し込みについて一つだけ出す。
位置はそのコードブロックのブロックである。

- メッセージ: `[code] の number <書式> の {<差し込み>} では、<番号> を表せません`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0213](adr/0213-numbers-the-number-formats-cannot-write.md)

### 主な原因

- 表せる範囲の小さい表記の書式で、一つの章のコードブロックが多すぎる。
- `{chapter}` に表せる範囲の小さい表記を使い、章が多すぎる。

### 直し方

`[code]` の `number` を、算用数字などの表せる表記に替える。

## G04100

表番号を書式の表記で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

キャプションを付けた表の番号を、`style.toml` の `[tables]` の `number` の書式の表記で表せない（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
表せる範囲と、すべてのターゲットを書かないことは [G04012](#g04012) と同じである。
その表は、番号の文字列なしで組む。
一つの書式に表せない差し込みが二つあるときは、書式の左から最初の差し込みについて一つだけ出す。
位置はその表のブロックである。

- メッセージ: `[tables] の number <書式> の {<差し込み>} では、<番号> を表せません`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)

### 主な原因

- 表せる範囲の小さい表記の書式で、一つの章の表が多すぎる。
- `{chapter}` に表せる範囲の小さい表記を使い、章が多すぎる。

### 直し方

`[tables]` の `number` を、算用数字などの表せる表記に替える。

## G04101

索引の参照先の項目がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`[index]` の `see` の参照先の語が、同じ `@index` の一覧のどの項目の語とも一致しない（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
読みは比べない。
副項目だけを持つ主項目も、一覧に行が出るので項目に数える。
位置は参照を書いた印である。

- メッセージ: `索引の参照先の項目がありません: <参照先の語>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 参照先の語を書き間違えた。
- 参照先の項目の印が、別の `@index` の一覧の範囲にある。
- 参照先の項目の印を消した。

### 直し方

参照先の語を、項目の語と同じに書く。
項目がなければ、参照先の項目の印を置くか、参照を消す。

## G04102

索引の「を見よ」の参照が輪になります

- 重大度: エラー
- 状態: 使用中

### 意味

ページを持たない項目どうしの「を見よ」の参照が輪になる（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
自分自身を指す参照も輪である。
読者が項目のあいだを回り続け、どの項目でもページにたどり着けないので、エラーにする。
副項目を持つ主項目は、ページを持たなくても輪に数えない。
輪ごとに一つ出し、位置は輪の参照を書いた印のうち、文書の順で最初の印である。

- メッセージ: `索引の「を見よ」の参照が輪になります: <語>, <語>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 二つの同義語の項目を、互いに参照させた。
- 参照先の項目の印を消し、参照だけが残った。

### 直し方

輪の中のどれか一つの項目に、ページの印を置く。
そのうえで、その項目からの参照を消す。

## G04103

索引の範囲の始めに、対になる終わりがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`range=begin` の印に、対になる `range=end` の印がない（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
始めと終わりは、語と読みの組が等しい印どうしで、同じ `@index` の一覧に載る印の中だけで対にする。
対の作り方は括弧の対応と同じで、終わりの印を、まだ閉じていない最も近い始めの印と対にする。
範囲が二つの `@index` の一覧の境をまたぐと、始めはこのコードに、終わりは [G04104](#g04104) になる。
位置は対のない始めの印である。

- メッセージ: `索引の範囲の始めに、対になる終わりがありません: <語>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 範囲の終わりの印を書き忘れた。
- 終わりの印の語か読みが、始めの印と違う。
- 範囲の途中に `@index` を置いた。

### 直し方

範囲の終わりに、始めと同じ語と読みで `range=end` の印を置く。

## G04104

索引の範囲の終わりに、対になる始めがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`range=end` の印に、対になる `range=begin` の印がない（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
対の作り方は [G04103](#g04103) と同じである。
位置は対のない終わりの印である。

- メッセージ: `索引の範囲の終わりに、対になる始めがありません: <語>`
- 段階とモジュール: 文書の組み立て（golem-assemble の `Golem.Assemble`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 範囲の始めの印を書き忘れたか、始めの印を終わりの印より後に置いた。
- 始めの印の語か読みが、終わりの印と違う。
- 範囲の途中に `@index` を置いた。

### 直し方

範囲の始めに、終わりと同じ語と読みで `range=begin` の印を置く。

## G04105

参照した区切りスタイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

区切りスタイル名が、`style.toml` の `[separators.名前]` に定義されていない。
`default` だけは定義を省ける。
位置は原稿のコマンド全体か、関数やプラグインが生成した区切りの位置である。

- メッセージ: `区切りスタイルがありません: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.File.Block`）、文書の組み立て（golem-evaluate の `Golem.Evaluate`）
- ADR: [root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)、[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)

### 主な原因

名前の綴りが違うか、設定の表を書いていない。

### 直し方

名前の綴りを合わせ、`style.toml` に `[separators.名前]` を書く。

## G05001

改行の前後が欧文なので、単語が空白なしにつながります

- 重大度: エラー
- 状態: 使用中

### 意味

段落の中の改行の前後が、ともに欧文の文字である。
段落の中の改行は文字を生まないので、単語が空白なしにつながる。
`line-breaks = "keep"` の段落スタイルの段落の行の区切りには当てない。
改行の様式（`[source]` の `paragraph-separator = "line"`）のファイルの段落とリストの項目の改行は段落の区切りなので当てず、散文スロットの中の改行にだけ当てる。

- メッセージ: `改行の前後が欧文なので、単語が空白なしにつながります。一行で書いてください`
- 段階とモジュール: lint（golem-lint の `Golem.Lint`）
- ADR: [golem-lint ADR 0001](golem-lint/adr/0001-lint-rules.md)（定めた）、[docs/adr/0003](adr/0003-verse-line-breaks.md) と [docs/adr/0005](adr/0005-character-and-paragraph-styles.md)（例外を定めた）、[docs/adr/0013](adr/0013-paragraph-separator.md)（改行の様式の扱いを定めた）、[golem-lint ADR 0002](golem-lint/adr/0002-latin-join-after-trailing-spaces.md)（行末の空白の扱いを定めた）

### 主な原因

- 欧文の文を、段落の中で改行して書いた。段落の中の改行は文字を生まない。
- 改行の前に半角の空白を置けば単語が分かれると考えて、行末に空白を置いた。言語の仕様は行末の半角の空白とタブを無視するので、単語はやはりつながる（[golem-lint ADR 0002](golem-lint/adr/0002-latin-join-after-trailing-spaces.md)）。

### 直し方

欧文の文は一行で書く。
行末の半角の空白では単語は分かれない。
行を保ちたい段落には、`line-breaks = "keep"` の段落スタイル（`verse` など）を付ける。

## G05002

使われていない変数です

- 重大度: エラー
- 状態: 使用中

### 意味

`@set` の変数が、そのファイルの中でも、そのファイルを import するどのファイルからも参照されていない。

- メッセージ: `使われていない変数です: <名前>`
- 段階とモジュール: lint（golem-lint の `Golem.Lint`）
- ADR: [golem-lint ADR 0001](golem-lint/adr/0001-lint-rules.md)

### 主な原因

- `@set` で定義した変数を、どこからも参照していない。

### 直し方

変数を消すか、使う。

## G05003

使われていない import です

- 重大度: エラー
- 状態: 使用中

### 意味

名前空間つきの取り込み（`@import パス * as 名前空間`）の名前空間が一度も参照されていないか、名前を並べた取り込み（`@import パス { … }`）で並べた名前が一度も使われていない。
名前を並べた取り込みでは、使われていない名前ごとに一つ、その名前の位置で報告する（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。
別名を付けた項目（`{ total as sum }`）は、別名で使われたかを数え、別名の位置で報告する（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
名前空間つきの取り込みの位置は、その `@import` の行である。

- メッセージ: `使われていない import です: <名前空間>`、`使われていない import の名前です: <名前>`
- 段階とモジュール: lint（golem-lint の `Golem.Lint`）
- ADR: [golem-lint ADR 0001](golem-lint/adr/0001-lint-rules.md)、[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)

### 主な原因

- `@import` の名前空間を一度も参照していない。
- 名前の並びに、使わない名前を書いた。

### 直し方

`@import` か、使わない名前を消すか、使う。

## G05004

参照されていないラベルです

- 重大度: dev では警告、prod ではエラー
- 状態: 使用中

### 意味

`@label` で付けたラベルを、どこからも参照していない。

- メッセージ: `参照されていないラベルです: <ラベル>`
- 段階とモジュール: lint（golem-lint の `Golem.Lint`）
- ADR: [golem-lint ADR 0001](golem-lint/adr/0001-lint-rules.md)

### 主な原因

- `@label` で付けたラベルを、どこからも参照していない。

### 直し方

参照を書くか、ラベルを消す。

## G05100

コメントとの間に半角スペースを入れます

- 重大度: 情報
- 状態: 使用中

### 意味

引数列か式で、コメントと隣の引数、トークン、コメントとの間に区切りがない。
境界一つにつき一件を出し、`golem lint` では `--verbose` がなくても表示する。
`silence-info` に G05100 を指定すると表示しない。

- メッセージ: `コメントとの間に半角スペースを入れます`
- 段階とモジュール: lint（golem-parser、golem-driver）
- ADR: [Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)

### 主な原因

コメントの前後の区切りを省いた。

### 直し方

`golem fmt` で半角スペース一つに整える。

## G06002

plugins.lock にないプラグインです

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` で宣言したプラグインの名前が `plugins.lock` にないか、`plugins.lock` の項目の `url` が宣言の `url` と違う。
`plugins.lock` がなければ、空の `plugins.lock` として扱う。
位置は `manifest.toml` の先頭である。

- メッセージ: `plugins.lock にないプラグインです。golem plugin lock を実行してください: <名前>`、`plugins.lock の URL が manifest.toml と違います。golem plugin lock を実行してください: <名前>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)

### 主な原因

- `manifest.toml` にプラグインを足したが、`golem plugin lock` を実行していない。
- `manifest.toml` のプラグインの `url` を変えたが、`golem plugin lock` を実行していない。

### 直し方

`golem plugin lock` を実行して `plugins.lock` を作り直す。

## G06003

キャッシュにないプラグインです

- 重大度: エラー
- 状態: 使用中

### 意味

`plugins.lock` の項目のハッシュを名前とする配布物が、キャッシュにない。
ビルドはネットワークに接続しないので、自分では取得しない。
位置は `manifest.toml` の先頭である。

- メッセージ: `キャッシュにないプラグインです。golem plugin fetch を実行してください: <名前>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)

### 主な原因

- `golem plugin fetch` を実行していない。

### 直し方

`golem plugin fetch` を実行する。

## G06004

キャッシュの配布物のハッシュが plugins.lock と一致しません

- 重大度: エラー
- 状態: 使用中

### 意味

キャッシュにある配布物の SHA-256 が、`plugins.lock` の項目のハッシュと一致しない。
位置は `manifest.toml` の先頭である。

- メッセージ: `キャッシュの配布物のハッシュが plugins.lock と一致しません: <名前>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)

### 主な原因

- キャッシュが壊れた。
- 配布物が差し替えられた。

### 直し方

キャッシュを消して `golem plugin fetch` をやり直し、配布物を確かめる。

## G06005

プラグインを読み込めません

- 重大度: エラー
- 状態: 使用中

### 意味

配布物を wasm のモジュールとして読み込めない。
コンパイルの失敗、import の要求、ABI のバージョンの違い、必要な関数の欠け、起動の失敗、`golem_describe` の不正な出力を含む。
位置は `manifest.toml` の先頭である。
理由の文言は次のいずれかで、[G06009](#g06009) と共有する。
`プラグインを読み込めません: <詳細>`、`プラグインが import を要求しています: <import の一覧>`、`プラグインの ABI のバージョンが異なります: <バージョン>`、`プラグインが関数を公開していません: <関数>`、`プラグインの実行が命令数の上限を超えました`、`プラグインの実行が失敗しました（メモリの上限を超えた場合を含む）: <詳細>`、`プラグインを起動できません: <詳細>`（テーブルの要素の数の上限 100 万を超えるモジュールを含む）、`プラグインの出力が不正です: <詳細>`（`<関数名> の戻り値の型が不正です` を含む。[docs/adr/0035](adr/0035-security-hardening.md)）
`golem_describe` の応答は、欄の名前（`commands`、`filters`、`channels`、`data`、`context`、`blocks`）から配列へのマップである（[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)、[docs/adr/0105](adr/0105-plugin-data.md)、[docs/adr/0107](adr/0107-named-describe-fields.md)、[docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)、[docs/adr/0122](adr/0122-block-commands-in-plugins.md)）。
マップでない応答、長さの決まっていないマップ、テキスト文字列でないキーは `golem_describe の形が不正です`、未知の欄は `golem_describe に未知の欄があります: <名前>`、二度書いた欄は `golem_describe の欄が重複しています: <名前>`、配列でない欄の値は `golem_describe の欄の形が不正です: <名前>` になる。
チャネルの宣言の形の誤りは `チャネルの宣言の形が不正です`、データの名前の誤りは `データの名前が不正です: <名前>` と `データの名前が重複しています: <名前>` になる。
文脈の名前を二度書いた宣言は `文脈の名前が重複しています: <名前>` になる。
Golem が渡せない文脈の名前は、このコードではなく [G06105](#g06105) になる。
ブロックコマンドの名前の誤りは、形の誤りが `ブロックコマンドの名前が不正です: <名前>`、二度書いた名前が `ブロックコマンドの名前が重複しています: <名前>` になる。
組み込みのブロックコマンドと同じ名前は、このコードではなく [G06007](#g06007) になる（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。

- メッセージ: `<名前>: <理由>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)、[docs/adr/0107](adr/0107-named-describe-fields.md)、[docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)、[docs/adr/0122](adr/0122-block-commands-in-plugins.md)、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)

### 主な原因

- プラグインの wasm のモジュールが壊れているか、Golem の求める形でない。

### 直し方

理由の示す誤りを、プラグインの作者に報告する。

## G06006

複数のプラグインが同じコマンドを提供しています

- 重大度: エラー
- 状態: 使用中

### 意味

二つ以上のプラグインが、同じ名前のコマンドか、同じ名前のブロックコマンド（[docs/adr/0122](adr/0122-block-commands-in-plugins.md)）を提供している。
コマンドの名前ごとに一つ出し、提供するプラグインを名前の順に並べる。
ブロックコマンドとインラインのコマンドの名前は別なので、同じ名前のインラインのコマンドとブロックコマンドは衝突しない。
位置は `manifest.toml` の先頭である。

- メッセージ: `複数のプラグインが同じコマンドを提供しています: <コマンド>（<プラグイン>、<プラグイン>）`、`複数のプラグインが同じブロックコマンドを提供しています: @<名前>（<プラグイン>、<プラグイン>）`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)

### 主な原因

- 二つ以上のプラグインが、同じ名前のコマンドを提供している。

### 直し方

どちらかのプラグインを外す。

## G06007

組み込みのコマンドと衝突しています

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインが組み込みのコマンドと同じ名前のコマンドを提供し、そのプラグインの `overrides` にその名前がない。
ブロックコマンドでは、プラグインが組み込みのブロックコマンドと同じ名前のブロックコマンドを提供し、`block-overrides` にその名前がない（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。
インラインの組み込みのコマンドはすべて上書きできるので、インラインでは一つ目の文言になる（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
ブロックでは、上書きできるもの（`@separator`、`@note` など）との衝突が、二つ目の文言になる。
上書きできない組み込みのブロックコマンド（Golem の仕組みを決めるものと `@frame`）との衝突は、宣言を足しても直らないので、このコードではなく [G06108](#g06108) になる（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
提供した名前ごとに一つ出す。
`overrides` か `block-overrides` に書いた名前は、上書きできない名前でも、このコードではなく [G06008](#g06008) になる。
位置は `manifest.toml` の先頭である。

- メッセージ: `組み込みのコマンドと衝突しています（overrides で宣言してください）: <プラグイン>.<コマンド>`、`組み込みのブロックコマンドと衝突しています（block-overrides で宣言してください）: <プラグイン>.@<名前>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- プラグインのコマンドが組み込みのコマンドと同じ名前で、上書きを宣言していない。
- プラグインのブロックコマンドが、組み込みのブロックコマンド（`@separator`、`@note` など）と同じ名前である。

### 直し方

上書きするなら、`manifest.toml` のプラグインの `overrides`（ブロックコマンドなら `block-overrides`）にその名前を書く。

## G06008

overrides に書けない名前です

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインの `overrides` に、そのプラグインが提供していないコマンドか、上書きできる組み込みのコマンドでない名前がある。
ブロックコマンドの `block-overrides` も同じく、そのプラグインが提供していないブロックコマンドか、上書きできる組み込みのブロックコマンド（Golem の仕組みを決めるものと `frame` のほかの十八。仕様書の「プラグイン」の節の「種類」の表）でない名前を書くと、このコードになる（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
`overrides` と `block-overrides` の一つの名前について、高々一つ出す。
提供していなければ一つ目の文言、提供していても上書きできる組み込みのコマンドでなければ二つ目の文言になる。
`overrides` では、インラインの組み込みのコマンドはすべて上書きできるので、二つ目の文言は組み込みでない名前のときに出る。
`block-overrides` では、組み込みでない名前か、上書きできない組み込みのブロックコマンド（`frame` など）のときに出る。
位置は `manifest.toml` の先頭である。

- メッセージ: `プラグインが提供していないコマンドを overrides に書いています: <プラグイン>.<コマンド>`、`上書きできる組み込みのコマンドではありません: <プラグイン>.<コマンド>`、`プラグインが提供していないブロックコマンドを block-overrides に書いています: <プラグイン>.@<名前>`、`上書きできる組み込みのブロックコマンドではありません: <プラグイン>.@<名前>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)

### 主な原因

- `overrides` か `block-overrides` に、そのプラグインが提供していないコマンドを書いた。
- `overrides` に組み込みでない名前を書いたか、`block-overrides` に組み込みでない名前か上書きできない組み込みのブロックコマンドを書いた。

### 直し方

`overrides` か `block-overrides` からその名前を外す。

## G06009

プラグインの実行が失敗しました

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインのコマンド、ブロックコマンド（[docs/adr/0122](adr/0122-block-commands-in-plugins.md)）かフィルタの実行、またはデータの検査（`golem_check_data`、[docs/adr/0120](adr/0120-plugin-data-check-at-load.md)）が失敗した。
命令数の上限、メモリの上限を含むトラップ、不正な出力を含む。
位置は、コマンドならコマンドを呼んだ箇所、フィルタならそのフィルタを並べた `manifest.toml` の `[[filters]]` の項目の `plugin` の値の始まり、データの検査なら `manifest.toml` の先頭である（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
ただし、フィルタの出力のノードが意味論 IR の規則に反するときは、誤りのノードごとに一つ、そのノードの位置に出す。
wasm のトラップでは、文言の末尾に `（関数 <番号> のオフセット <オフセット>）` を足す。
データの検査の不正な出力の詳細には、`渡していないデータの名前です: <データの名前>`、`データの行がありません: <データの名前>: <行>`、`name` が null で `line` を持つ応答の `データの名前のない診断に行があります`（[docs/adr/0136](adr/0136-missing-plugin-data-at-load.md)）がある。
理由の文言は [G06005](#g06005) と同じである。
遅延した式に有限でない浮動小数点数を書いた出力は、このコードではなく [G06100](#g06100) になる。
チャネルの項目（[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)）の不正な出力の詳細は、`宣言していないチャネルです: <チャネル>`、`読みの順のチャネルの項目には読みが要ります: <チャネル>`、`チャネルの項目の本文に置けない要素があります` である。
プラグインが返す diagnostic（[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md)）の不正な出力の詳細は、コードが英小文字で始まり、英小文字、数字、`-` だけからなる列でないとき（[docs/adr/0139](adr/0139-plugin-diagnostic-code-starts-with-letter.md)）の `診断のコードの形が不正です: <コード>` と、位置が呼び出しの位置でも要求のノードの位置でもない（フィルタではファイルの先頭でも、要求の地の文の出どころの表から作れる範囲でもない）ときの `診断が要求にないソース位置を指しています` である。
ブロックコマンドの不正な出力の詳細は、`ブロックコマンドの出力は [ブロックの列, 画像の列] です`、`ブロックコマンドが返せないブロックです: <種類>`（見出し、一覧の出力、改ページ、改ページの制御、行アキ）、`ブロックコマンドの出力はラベルを持てません` である。
プラグインが作った画像の図版（[docs/adr/0123](adr/0123-figures-from-plugins.md)）の不正な出力の詳細は、`画像の形が不正です`、`画像の名前が不正です: <名前>`、`画像の名前が重複しています: <名前>`、`画像の大きさの合計が上限（67108864 バイト）を超えています`、`どの図版も使っていない画像があります: <名前>`、`画像の形式は svg、png、jpeg のどれかです: <形式>`、`プラグインの図版は web を持てません`、`応答にない画像です: <src>`、`プラグインの図版は plugin:<名前> で画像を指します: <src>`、`図版は出力の最上位にだけ置けます` である。
図版のキャプションに段落でないブロックを置いた出力（ブロックコマンドとフィルタ）の詳細は、`図版のキャプションには段落だけを置けます` である（[docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)）。
`nonumber` が真で `caption` が null のコードブロックを返した出力の詳細は、`キャプションのないコードブロックは番号を持たないので、@nonumber は要りません` である（[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)）。

- メッセージ: `<プラグイン>.<コマンド>: <理由>`、`<プラグイン>.<ブロックコマンド>: <理由>`、`<プラグイン>.<フィルタ>: <理由>`、`<プラグイン>.golem_check_data: <理由>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)、[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md)、[docs/adr/0120](adr/0120-plugin-data-check-at-load.md)、[docs/adr/0122](adr/0122-block-commands-in-plugins.md)、[docs/adr/0123](adr/0123-figures-from-plugins.md)、[docs/adr/0136](adr/0136-missing-plugin-data-at-load.md)、[docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- プラグインのコマンドかフィルタが、命令数の上限かメモリの上限に達した。
- プラグインの中で誤りが起きたか、プラグインが不正な出力を返した。

### 直し方

理由の示す誤りを確かめる。
プラグインの誤りなら作者に報告する。

## G06010

フィルタの設定が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

`[[filters]]` の項目が、宣言されていないプラグインを指す。
位置は `manifest.toml` の `[[filters]]` の `plugin` の値である。

- メッセージ: `宣言されていないプラグインです: <プラグイン>（フィルタ <プラグイン>.<フィルタ>）`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)、[ADR 0330](adr/0330-undeclared-plugin-and-missing-filter.md)

### 主な原因

- `[[filters]]` の項目が、宣言されていないプラグインを指す。

### 直し方

プラグインを宣言するか、`[[filters]]` の `plugin` の名前を直す。

## G06011

plugins.lock を読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`plugins.lock` が TOML として読めないか、項目の形（`url` と `sha256` の文字列）に合わない。
`sha256` は 64 文字の小文字の 16 進数でなければならない（キャッシュのファイルの名前になるので、パスを書けない）。
位置は、`plugins.lock` の中の誤りの位置である。

- メッセージ: `TOML の誤りです: <詳細>`、または TOML のスキーマの誤りの文言（`知らないキーです: plugins.<名前>.<キー>`、`必須のキーがありません: plugins.<名前>.sha256`、`plugins.<名前>.url には文字列を書きます（整数が書かれています）` など）、`plugins.<名前>.sha256 は 64 文字の小文字の 16 進数で書きます`（[docs/adr/0035](adr/0035-security-hardening.md)。位置は `plugins.lock` の先頭）
- 段階とモジュール: プラグイン（golem-plugin の `Golem.Plugin.Lock`、golem-evaluate の `Golem.Evaluate.Plugins`、`golem plugin fetch`）
- ADR: [golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)。[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md) が TOML の誤りの文言を日本語にした

### 主な原因

- `plugins.lock` を手で編集した。
- `plugins.lock` のマージで衝突が残った。

### 直し方

`plugins.lock` は処理系が書くファイルなので、手で直さない。
`plugins.lock` を消して `golem plugin lock` を実行する。


## G06012

複数のプラグインが同じチャネルを宣言しています

- 重大度: エラー
- 状態: 使用中

### 意味

二つのプラグインが同じ名前のチャネルを宣言した。
チャネルの名前ごとに一つ出す。
予約した名前か形の誤った名前のチャネルは、このコードではなく [G06109](#g06109) になる（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は `manifest.toml` の先頭である。

- メッセージ: `複数のプラグインが同じチャネルを宣言しています: <チャネル>（<プラグイン>、<プラグイン>）`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

同じチャネルを宣言する二つのプラグインを、同じ本で使っている。

### 直し方

どちらかのプラグインを外す。
## G06100

プラグインが遅延した式に有限でない浮動小数点数を書きました

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインのコマンドかフィルタが返した遅延した式に、NaN か、正か負の無限大の浮動小数点数があった。
プラグインが式に書いた浮動小数点数は、その値の正確な有理数として読む。
NaN と無限大は有理数を持たないので、このエラーにする。
どの値だったかは、メッセージの値（`NaN`、`Infinity`、`-Infinity`）で示す。
位置は [G06009](#g06009) と同じく、コマンドならコマンドを呼んだ箇所、フィルタならそのフィルタを並べた `[[filters]]` の項目の `plugin` の値の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

- メッセージ: `<プラグイン>.<コマンド>: 遅延した式に有限でない浮動小数点数（<値>）があります`、`<プラグイン>.<フィルタ>: 遅延した式に有限でない浮動小数点数（<値>）があります`
- 段階とモジュール: プラグイン（golem-plugin、golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [docs/adr/0101](adr/0101-rational-numbers-in-expressions.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- プラグインが、計算の誤りで NaN か無限大になった値を、遅延した式に書いた。

### 直し方

プラグインの作者に報告する。
プラグインは、遅延した式に有限の数を書く。

## G06101

プラグインのデータのファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[plugins.<名前>.data]` に書いたファイルがない。
位置は `manifest.toml` の先頭である。
パスの形の誤り（URL、絶対パス、プロジェクトのルートの外）は [G03003](#g03003) である。

- メッセージ: `プラグインのデータのファイルがありません: <プラグイン>.<データの名前>: <パス>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [docs/adr/0105](adr/0105-plugin-data.md)

### 主な原因

- パスを書き誤った。
- データのファイルをリポジトリに入れていない。

### 直し方

パスを直すか、ファイルを置く。

## G06102

プラグインが受け取らないデータの名前です

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[plugins.<名前>.data]` のキーが、プラグインが `golem_describe` で宣言したデータの名前にない。
データの名前を `*` と宣言したプラグイン（[docs/adr/0119](adr/0119-plugin-data-of-any-name.md)）では、キーが名前の形（英小文字で始まり、英小文字、数字、`-` だけ）に合わない。
位置は `manifest.toml` の先頭である。

- メッセージ: `プラグインが受け取らないデータの名前です: <プラグイン>.<データの名前>（受け取る名前: <名前>、…）`。受け取る名前がなければ `なし`、`*` のプラグインでは `英小文字で始まる任意の名前` と書く
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [docs/adr/0105](adr/0105-plugin-data.md)

### 主な原因

- データの名前を書き誤った。
- プラグインの版を変えて、データの名前が変わった。

### 直し方

メッセージの「受け取る名前」のどれかに直す。

## G06103

プラグインのデータが上限を超えています

- 重大度: エラー
- 状態: 使用中

### 意味

一つのプラグインに渡すデータのファイルの大きさの合計が、上限の 64 MiB（67108864 バイト）を超えた。
位置は `manifest.toml` の先頭である。

- メッセージ: `プラグインのデータが上限（67108864 バイト）を超えています: <プラグイン>（<合計> バイト）`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [docs/adr/0105](adr/0105-plugin-data.md)

### 主な原因

- 大きな辞書を、データとして渡している。

### 直し方

プラグインが使う部分だけにデータを減らす。
減らせない辞書は、プラグインの作者に、wasm のモジュールに埋め込んで配布するよう頼む。

## G06104

プラグインのファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[plugins.<名前>]` の `path` に書いたプラグインの `.wasm` のファイルがない。
位置は `manifest.toml` の `[plugins.<名前>]` の `path` の値の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
パスの形の誤り（URL、絶対パス、プロジェクトのルートの外）は [G03003](#g03003) である。

- メッセージ: `プラグインのファイルがありません: <プラグイン>: <パス>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [docs/adr/0109](adr/0109-local-plugin-path.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)

### 主な原因

- パスを書き誤った。
- プラグインの `.wasm` を作っていないか、リポジトリに入れていない。

### 直し方

パスを直すか、`.wasm` のファイルを置く。

## G06105

Golem が渡せない文脈を求めています

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインが `golem_describe` の `context` の欄で、この Golem が渡せない本の文脈の名前を宣言した。
渡せる文脈は `vertical-numbers` と `writing-mode` である。
プラグインは読み込まれない。
宣言にある知らない名前は、すべて一つの diagnostic に並べる。
位置は `manifest.toml` の先頭である。
同じ名前を二度書いた宣言は、このコードではなく [G06005](#g06005) になる。

- メッセージ: `<プラグイン>: Golem が渡せない文脈を求めています: <名前>、…（渡せる文脈: vertical-numbers、writing-mode）`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)

### 主な原因

- プラグインが、この Golem より新しい Golem のために作られている。

### 直し方

Golem を新しい版に上げるか、この Golem に合う版のプラグインを使う。

## G06106

このビルドの Golem にはプラグインの機能がありません

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインの機能を外して組んだ Golem（wasm の版）で、`manifest.toml` に `[plugins]` か、プラグインのフィルタの `[[filters]]` があるプロジェクトを組んだ。
プラグインは読み込まれず、PDF は作られない。
位置は `manifest.toml` の先頭で、プロジェクトに一つだけ出す。
`.emet` の関数のフィルタだけの `[[filters]]` は、このコードにならない。

- メッセージ: `このビルドの Golem にはプラグインの機能がありません`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins` のうち、フラグ `plugins` を外したときの `src-no-plugins/` のもの）
- ADR: [docs/adr/0199](adr/0199-pdf-typesetting-as-wasm-reactor.md)

### 主な原因

- プラグインを使うプロジェクトを、wasm の Golem に渡した。

### 直し方

プラグインを使うプロジェクトは、ネイティブの `golem` で組む。
wasm の Golem で組むときは、`[plugins]` とプラグインのフィルタの `[[filters]]` を外す。

## G06107

プラグインがフィルタを提供していません

- 重大度: エラー
- 状態: 使用中

### 意味

`[[filters]]` に書いたプラグインは読み込めたが、指定した `filter` を提供していない。
位置は `manifest.toml` の `[[filters]]` の `filter` の値である。

- メッセージ: `プラグインが提供していないフィルタです: <プラグイン>.<フィルタ>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [ADR 0330](adr/0330-undeclared-plugin-and-missing-filter.md)

### 主な原因

`[[filters]]` の `filter` に、プラグインが提供しない名前を書いた。

### 直し方

`[[filters]]` の `filter` に、プラグインが提供する名前を書く。

## G06108

上書きできない組み込みのブロックコマンドと衝突しています

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインが、上書きできない組み込みのブロックコマンド（Golem の仕組みを決めるものと `@frame`）と同じ名前のブロックコマンドを提供し、そのプラグインの `block-overrides` にその名前がない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`block-overrides` に宣言を足しても直らない。
提供した名前ごとに一つ出す。
`block-overrides` に書いた名前は、このコードではなく [G06008](#g06008) になる。
上書きできる組み込みのブロックコマンドとの衝突は [G06007](#g06007) である。
位置は `manifest.toml` の先頭である。

- メッセージ: `上書きできない組み込みのブロックコマンドと衝突しています: <プラグイン>.@<名前>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

プラグインが、`@frame` のような上書きできない組み込みのブロックコマンドと同じ名前のブロックコマンドを提供している。

### 直し方

そのプラグインを外すか、プラグインの作者にブロックコマンドの名前を変えるよう頼む。

## G06109

このチャネルの名前は使えません

- 重大度: エラー
- 状態: 使用中

### 意味

プラグインが、予約した名前か形の誤った名前のチャネルを宣言した（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
名前は英小文字で始まり、英小文字、数字、`-` だけからなる。
`toc`、`index`、`bibliography`、`note`、`notes`、`sidenote`、`cite` は予約した名前である。
名前ごとに一つ出す。
二つのプラグインが同じ名前を宣言したことは [G06012](#g06012) である。
位置は `manifest.toml` の先頭である。

- メッセージ: `<プラグイン>: このチャネルの名前は使えません: <チャネル>`
- 段階とモジュール: プラグイン（golem-evaluate の `Golem.Evaluate.Plugins`）
- ADR: [golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

プラグインが、`index` のような予約した名前か、`Glossary` のような形の誤った名前のチャネルを宣言している。

### 直し方

そのプラグインを外すか、プラグインの作者に報告する。

## G07001

版面を計算できません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` に `[page]` か `[page.grid]` がないため、PDF の版面を計算できない。
`style.toml` がない場合も含む。
版面の検査は次の順に行い、最初に当てはまったもの一つだけを、その原因のコードで報告する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

1. `[page]` がない。このコードである。
2. `[page.grid]` がない。このコードである。
3. `[page.grid]` の `font-size` が正の絶対的な寸法でない。[G07155](#g07155) である。
4. 字数か行数か段数が 0 以下か、行送りが文字の大きさより小さい。[G07155](#g07155) である。
5. 版面が判型からはみ出す。[G07156](#g07156) である。
6. 縦組みの版面に `[sidenotes]` がある。[G07157](#g07157) である。
7. 段組みの版面に `[sidenotes]` がある。[G07157](#g07157) である。
8. 版面と傍注の領域の合計が判型からはみ出す。[G07156](#g07156) である。
9. `[notes.rule]` の `length` が行長（段組みでは段の行長）より長い。[G07158](#g07158) である。
10. 段落スタイルか見出しの罫線が、仕上がりの線を超えるか、段組みの版面で段間の半分を超える。[G07159](#g07159) である。

PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
未知の判型は [G03017](#g03017)、マスターページの未知の位置は [G03018](#g03018) である。

- メッセージ: `style.toml に [page] がないため、版面を計算できません`、`style.toml に [page.grid] がないため、版面を計算できません`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)（[golem-cli ADR 0003](golem-cli/adr/0003-new-project-page-and-fonts.md) も触れる）、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

`style.toml` に `[page]` か `[page.grid]` がない。

### 直し方

`[page]` と `[page.grid]` を書く。

## G07002

日本式のトンボには塗り足しが要ります

- 重大度: エラー
- 状態: 使用中

### 意味

`--marks japanese` で PDF を作るか検査するときに、`[page]` の `bleed` が 0 である。
PDF をターゲットに含まないビルドと LSP では出さない。
`golem check` は四つのターゲットを検査するので、マニフェストのターゲットによらず出す。

- メッセージ: `日本式のトンボには塗り足しが要ります。style.toml の [page] の bleed に 0 より大きい長さを書いてください`
- 段階とモジュール: レイアウト（golem-driver の `Golem.Driver`）
- ADR: [golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md)、[golem-pdf ADR 0010](golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)

### 主な原因

- `--marks japanese` で PDF を作ったが、`[page]` の `bleed` が 0 である。

### 直し方

`[page]` に `bleed = "3mm"` のように塗り足しを書く。

## G07021

ページ番号の参照が収束しません

- 重大度: エラー
- 状態: 使用中

### 意味

ページ番号の参照（`ref-page`、索引）を解決するためにレイアウトを繰り返したが、上限の 5 回までに収束しなかった。
メッセージは、最後の二回のレイアウトでページの変わったラベルを名前の順に並べ、続けて、ページの変わった索引の印の語を印の位置の順に並べる。
目次のページ番号は繰り返しの外で決めるので、見出しは並ばない。
繰り返しの途中のレイアウトがほかのエラーを出した場合は、そのエラーを報告し、このコードは出さない。
PDF を書かない。
位置は並びの最初のもの（ラベルならそのラベルを付けたブロック、索引の語ならその印）で、二つ目以降のものの位置を関連情報に `ページが定まりません` として載せる。

- メッセージ: `ページ番号の参照が収束しません: <ラベルと索引の語>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)（[golem-driver ADR 0007](golem-driver/adr/0007-pdf-index-and-bibliography.md) がメッセージに索引の語を加えた。[golem-driver ADR 0009](golem-driver/adr/0009-pdf-toc-page-numbers.md) も触れる）

### 主な原因

- 参照の解決でページ番号の文字列が変わると組版が変わり、それがまたページ番号を変える。

### 直し方

メッセージの示す参照の位置か、その付近の文言を変える。

## G07022

回り込む図版の幅が不正です

- 重大度: エラー
- 状態: 使用中

### 意味

回り込む図版の脇の行の長さが、本文の文字の大きさの 8 字分に満たない。
`width` が読めない場合は、評価の [G02133](#g02133) であり、このコードではない（[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)）。
脇の行は、`wrap = "around"` のフレームの下ではフレームでも短くなるが、このコードは図版の除外だけで 8 字に満たないときに出し、そのときその脇の段落に [G07138](#g07138) は出さない（[root ADR 0456](adr/0456-keep-every-block-off-around-frames.md)）。

- メッセージ: `回り込む図版の幅が不正です。行の残りを本文の 8 字分以上にしてください: <幅>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0005](golem-driver/adr/0005-pdf-wrapped-figures.md)、[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)

### 主な原因

- 図版が広く、脇の行の長さが本文の文字の大きさの 8 字分に満たない。
- `width` を行長と同じか行長より大きく書いた（`width=100%` など）。

### 直し方

`width` を、版面の行長より 8 字分以上小さくする。

## G07023

回り込む図版が一ページに収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

格子モードでは、回り込む図版とキャプションの占める行数が、一ページの行数を超える。

自由な配置では、図版とキャプション、回り込みの間隔を含む除外領域の長さが、段の長さを超える。

- メッセージ: `回り込む図版の除外領域が一ページの行数を超えます（<行数> 行）`。自由な配置では `回り込む図版の除外領域（長さ <長さ>pt）が段の長さ <段長>pt を超えます`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0005](golem-driver/adr/0005-pdf-wrapped-figures.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- 回り込む図版とキャプションの占める行数が、一ページの行数を超える。

### 直し方

図版を小さくするか、キャプションを短くする。

## G07024

見出しが版面に入りません

- 重大度: エラー
- 状態: 使用中

### 意味

見出しの占める行数が、一ページの行数を超える。
自由な配置では、占有行数に版面の行送りを掛けた長さが、調整前の段の長さを超える場合にも、このエラーになる。
見出しはページをまたいで分けない。
一ページには入るが、`@page-lines` で行数を減らした段に入らない見出しは、このエラーではなく、お知らせの [G07100](#g07100) である。

- メッセージ: `見出しが版面に入りません（<階層> の見出し: <題>）`。自由な配置の実寸検査では `見出しが版面に入りません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- 見出しが長いか、文字が大きく、占める行数が一ページの行数を超える。見出しはページをまたいで分けない。

### 直し方

見出しを短くするか、`[headings.<階層>]` の文字の大きさを小さくする。

## G07025

段落スタイルの字下げが大きすぎます

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` か原稿のファイルが定める段落スタイルについて、版面の段の行長から `indent` と `first-line-indent`（負なら 0）と `end-indent` を引いた値が、その段落スタイルの文字の大きさの 8 字分に満たない。
囲みを持つ段落スタイルでは、左右の `padding` も引く（[docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
段の行長でなく部品の内幅で組む `caption` と `sidenote`、[G07043](#g07043) が検査する `code` は検査しない（[golem-driver ADR 0043](golem-driver/adr/0043-caption-sidenote-do-not-inherit-indent.md)、[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)）。
字下げが大きすぎる段落スタイルを `based-on` で引き継ぐほかの段落スタイルにも出る。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
回り込む図版の脇で行が残らない場合は [G07028](#g07028) である。

- メッセージ: `段落スタイルの字下げが大きすぎます。行長を段落の文字の大きさの 8 字分以上残してください: <名前>`
- 段階とモジュール: レイアウト（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0006](adr/0006-paragraph-indent.md)、[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)、[golem-driver ADR 0043](golem-driver/adr/0043-caption-sidenote-do-not-inherit-indent.md)

### 主な原因

- 段落スタイルの `indent` と `first-line-indent` が大きく、行長が段落の文字の大きさの 8 字分に満たない。
- 版面の一行の字数が少ない。

### 直し方

段落スタイルの `indent` と `first-line-indent` を小さくするか、`[page.grid]` の `characters` を増やす。

## G07026

段組みの版面では図版を回り込ませられません

- 重大度: エラー
- 状態: 使用中

### 意味

`[page.grid]` の `columns` が 2 以上の版面で、図版に `wrap` を指定した。
段組みの版面での回り込みの形は決まっていないので、黙って一段組みの形で組まずに止める。

- メッセージ: `段組みの版面では図版を回り込ませられません。wrap を外すか、columns を 1 にしてください`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0018](adr/0018-multi-column-layout.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- 2 段以上の版面の原稿に、`wrap=start` か `wrap=end` の図版がある。
- 一段組みで書いた原稿の版面を、後から段組みにした。

### 直し方

図版の `wrap` を外す。
回り込みが要るなら、`style.toml` の `columns` を 1 にする。

## G07027

リストの入れ子が深く、項目の本文の行長が足りません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF で、入れ子のリストの字下げの後に残る項目の本文の行長が、版面の文字の大きさの 8 字分に満たない。
回り込む図版の脇で、リストの字下げを引いた行の長さが 0 以下になることは、このコードではなく [G07028](#g07028) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置はその項目の段落である。

- メッセージ: `リストの入れ子が深く、項目の本文の行長が足りません。行長を本文の文字の大きさの 8 字分以上残してください`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0013](golem-driver/adr/0013-list-indents.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- リストの入れ子が深く、各段の印の幅の和が行長の大部分を占める。
- 版面の一行の字数が少ない。

### 直し方

リストの入れ子を浅くする。
印の幅を狭くするために、`[lists]` の `bullets` と `numbers` に短い印を書くか、`gap` を小さくする。

## G07028

回り込む図版の脇で、字下げを引くと行が残りません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF で、回り込む図版の脇の段落に、図版の脇の行の長さから字下げを引いた値が 0 以下になる行がある。
リストの項目の段落も、このコードで報告する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
段落一つにつき一つ報告し、位置はその段落である。

- メッセージ: `回り込む図版の脇で、字下げを引くと行が残りません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 回り込む図版が広く、脇の行の長さが段落の字下げより短い。
- 回り込む図版の脇にリストを置き、脇の行の長さがリストの字下げより短い。

### 直し方

図版の `width` を小さくするか、その段落の字下げを小さくする。

## G07029

リストの番号を書式で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

番号付きリストの項目の番号を、その深さの `[lists]` の `numbers` の書式で表せない。
丸数字は 1 から 50 まで、ローマ数字は 1 から 3999 まで、ラテン文字は 1 から、片仮名はアイウエオ順で 46 まで、イロハ順で 47 までを表せる。
PDF、HTML、EPUB、プレーンテキストのどれを組んでも報告し、どれも書かない。
位置はその項目の最初のブロックであり、ブロックのない項目ではそのリストである。

- メッセージ: `リストの番号 <番号> は、書式 <書式> で表せません`
- 段階とモジュール: 出力（golem-assemble の `Golem.Assemble.ListMarkers`、golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0013](golem-driver/adr/0013-list-indents.md)

### 主な原因

- 丸数字や片仮名の書式のリストの項目が多すぎる。
- `@number` で 0 や大きすぎる番号を指定した。

### 直し方

項目を減らすか、`@number` を直すか、その深さの書式を算用数字（`{n}` や `{n:arabic}`）などの表せる書式に替える。

## G07030

コードの行を折り返しました

- 重大度: お知らせ
- 状態: 使用中

### 意味

PDF のコードブロックに、行長から左右の `padding` を引いた幅に収まらない行があり、シェイピングのクラスタの境界で折り返した。
折り返した続きの行は、元の行の行頭の空白とタブの幅に空白の送りの 2 倍を足した位置から始まる。
折り返した印は描かない。
コードブロックごとに一つ出し、位置はコードブロックの始まりである。
PDF は書く。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `コードの行を折り返しました（<n> 行）`。`<n>` は折り返した元の行の数
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-layout の `Golem.Layout.Code`）
- ADR: [golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)

### 主な原因

- コードの行が版面の行長より長い。
- `@listing` で取り込んだファイルの行が長い。

### 直し方

行を短く書き直すか、`[paragraph-styles.code]` の `size` か `padding` を小さくする。
`@listing` で取り込むファイルの行を直せない場合は、折り返しを受け入れてよい。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07030"` を加えると、このお知らせを出さなくなる。


## G07032

縦組みの版面では傍注を使えません

- 重大度: エラー
- 状態: 使用中

### 意味

縦組みの版面で傍注を使った。
縦組みでは傍注の領域を設けない。
段落、見出し、リストの項目、定義リスト、表のセル、図版のキャプションの傍注と、圏点、色、文字スタイル、脚注の本文の中の傍注を、一つにつき一つ報告する。
縦組みのときは、[G07034](#g07034) と [G07035](#g07035) を出さない。
PDF を書かない。
位置は傍注の位置である。

- メッセージ: `縦組みの版面では傍注を使えません。脚注に替えてください`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、レイアウト（golem-layout の `Golem.Layout.Japanese`、golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)（[golem-layout ADR 0006](golem-layout/adr/0006-sidenotes.md) と [golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md) が条件を定めた）、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- 縦組みの版面で傍注を使った。縦組みでは傍注の領域を設けない。

### 直し方

傍注を脚注（`[note: ...]`）に替える。

## G07033

傍注が傍注の領域に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

一つの傍注が傍注の領域より高いか、一ページの傍注を上に詰めても傍注の領域に収まらない。
ページごとに最初の一つだけを報告する。

- メッセージ: `傍注が傍注の領域より高く、収まりません`、`このページの傍注が傍注の領域に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)

### 主な原因

- 一つの傍注が傍注の領域より高い。
- 一ページの傍注が多く、上に詰めても傍注の領域に収まらない。

### 直し方

傍注を短くするか、ページの傍注を減らす。

## G07034

傍注の領域のない版面では傍注を使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`[sidenotes]` のない横組みの版面で傍注を使った。

- メッセージ: `傍注の領域（style.toml の [sidenotes]）のない版面では傍注を使えません`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- `[sidenotes]` のない横組みの版面で傍注を使った。

### 直し方

`style.toml` に `[sidenotes]` を書くか、傍注を脚注に替える。

## G07035

脚注の本文と図版のキャプションの中に傍注を置けません

- 重大度: エラー
- 状態: 使用中

### 意味

脚注の本文か図版のキャプションの中に傍注を置いた。
これらの行は本文の流れの外にあるので、傍注の高さを決められない。

- メッセージ: `PDF では、脚注の本文と図版のキャプションの中に傍注を置けません`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- 脚注の本文か図版のキャプションの中に傍注を書いた。これらの行は本文の流れの外にあるので、傍注の高さを決められない。

### 直し方

傍注を本文の段落に移す。

## G07037

ここで改ページを止められませんでした

- 重大度: 警告
- 状態: 使用中

### 意味

PDF の改ページで、`@no-page-break` の指定を守れなかった。
前のブロックの最後の部分と、後のブロックの最初の部分を、同じ段に置けなかった。
本の先頭か末尾に書いた場合、前のブロックが次の段に送られた図版の場合、二つを合わせると段に入らない場合に起きる。
指定が守れなくても PDF は組める。
位置は、守れなかったコマンドである。
`@need-lines` が段に収まらないことは [G07160](#g07160)、`@page-lines` の増減を切り詰めたことは [G07161](#g07161) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- メッセージ: `ここで改ページを止められませんでした`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-layout の `Golem.Layout.Paginate`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

長い段落の後に `@no-page-break` を書き、後の段落と合わせて段に入らない。

### 直し方

組んだ PDF を見て、指定の位置を直すか、指定を消す。

## G07038

図版のキャプションが段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

回り込ませない図版のキャプションが占める格子の行の数が、段の行の数に達し、画像を置く行が残らない。
`rotate=true` の図版では、回した図版を組む枠の行の数に達した場合である。
位置は `@figure` のブロックである。
dev と prod の両方でエラーになる。

- メッセージ: `図版のキャプションが段の行数に達します（<s> 行。段は <L> 行）`、`図版のキャプションがページの行数に達します（<s> 行。ページは <L> 行）`。`<s>` はキャプションが占める格子の行の数、`<L>` は段か枠の行の数
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)

### 主な原因

- キャプションが長い。
- `style.toml` の `[page.grid]` の `lines` が少ない。
- `rotate=true` の図版で、版面の幅（縦組みでは高さ）が狭い。

### 直し方

キャプションを短くするか、段の行の数を増やす。
回した図版では、回さずに置くことも考える。

## G07039

図版を段に収めるため縮めました

- 重大度: お知らせ
- 状態: 使用中

### 意味

回り込ませない図版を行長（`width` があればその長さ）にそろえると、段の行の送りの方向の長さを超えるので、縦横の比を保って縮めた。
`width` を段の行長より大きく書いた図版を、行長に縮めた場合も、このコードである（[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)）。
縮めた図版は、行の方向に余りができ、仕上がりの紙の端に近いほうの段の端に寄せた。
`rotate=true` の図版では、回した図版を組む枠に収めるために縮めた。
図版ごとに一つ出し、位置は `@figure` のブロックである。
PDF は書く。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `図版を段に収めるため <r>% に縮めました`、回した図版では `図版をページに収めるため <r>% に縮めました`。`<r>` は縮めた後の行の方向の長さを、`width` の長さ（なければ行長）で割った百分率の切り捨て。回さずに置いた図版が、回せばより大きく置ける場合は、`。rotate=true で回して一ページに置くと、より大きく置けます` が続く
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)、[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)

### 主な原因

- 縦組みの版面に、横長の図版を置いた。
- 横組みの版面に、縦長の図版を置いた。
- キャプションが長く、画像を置ける行が少ない。
- `width` を段の行長より大きく書いた（`width=150%` など）。

### 直し方

縮めてよい図版なら、そのままでよい。
大きく置きたい図版は、図版の縦横の比を変えて作り直すか、`rotate=true` を書いて回して一ページに置く。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07039"` を加えると、このお知らせを出さなくなる。
抑制は本の全体の単位であり、図版ごとには抑制できない。

## G07041

表の列が版面の行長に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

表の各列の最小の幅（改行できる位置のあいだの最も広い部分）の合計が、版面の行長を超える。
`@column-widths` を書いた表では、`auto` の列の最小の幅の合計が、列が分け合う幅から指定した幅の和を引いた残りを超える（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
[G07114](#g07114) か [G07115](#g07115) の出た表には、このコードを出さない。
セルの最後の二つの和文の字は、一つの区間として数える（[golem-driver ADR 0037](golem-driver/adr/0037-table-column-widths.md)）。

- メッセージ: `表の列の最小の幅の合計（<幅>）が使える幅（<幅>）に収まりません`。幅は mm で、小数点以下 2 桁に、等距離なら偶数の側へ丸めて書く（例: `表の列の最小の幅の合計（42.33mm）が使える幅（24.69mm）に収まりません`。[docs/adr/0103](adr/0103-single-place-for-unit-conversions.md)）
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0008](golem-driver/adr/0008-pdf-tables.md)、[golem-driver ADR 0037](golem-driver/adr/0037-table-column-widths.md)

### 主な原因

- 表の列が多い。
- 改行できる位置のない長い語が列の最小の幅を広げている。

### 直し方

列を減らすか、長い語に改行できる位置を作る。

## G07042

表の行が一ページに収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

表の見出しの行とある本体の行の高さの和が、一ページの行数を超える。
自由な配置では、見出しの行と本体の一行を版面の行送りで長さに直し、段の長さと比べる。
表の行の途中では改ページしない。
二つ以上の行にまたがる結合したセルの領域の中でも改ページしないので、領域の行は、高さを足して一つの行として比べ、メッセージの番号は領域の最初の行とする（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
キャプションの行を加えて初めて収まらなくなる場合は、このコードではなく [G07116](#g07116) である（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。

- メッセージ: `表の <番号> 行目が見出しの行とともに一ページに収まりません`。番号は表を書いた順に数え、[G07163](#g07163) と同じ数え方である（[root ADR 0637](adr/0637-number-table-rows-in-diagnostics-as-written.md)）。`|` の表では見出しの行を 1 行目、区切りの行を 2 行目、本体の最初の行を 3 行目とし、`@table` の表では見出しの行を 1 行目、本体の最初の行を 2 行目とする。関数とプラグインが返す表では、見出しの行があれば、中身がすべて空でも 1 行目とし、無ければ本体の最初の行を 1 行目とする。Emet の関数かプラグインのフィルタが作り直した表は、`|` の表から作ったものでも、関数とプラグインが返す表として数える。自由な配置の実寸検査では `表の最小部分が段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0008](golem-driver/adr/0008-pdf-tables.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)、[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)、[root ADR 0637](adr/0637-number-table-rows-in-diagnostics-as-written.md)

### 主な原因

- 表の見出しの行とある本体の行の高さの和が、一ページの行数を超える。表の行の途中では改ページしない。
- 行にまたがる結合したセルの領域が、多くの行にまたがる。

### 直し方

その行のセルの文を短くするか、列の幅が広がるように表を組み直す。
行にまたがる領域では、領域の行を減らす。

## G07043

コードブロックの行長が足りません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF のコードブロックについて、行長から左右の `padding` を引いた幅が、コードの文字の大きさの 8 字分に満たない。
行番号、差分の印、`[code]` の `wrap-mark` を付けたコードブロックでは、それらの列と空きと印の幅も行長から引く。
`style.toml` とファイルの中の定義だけで決まる最上位のコードブロックの行長の不足は、PDF をターゲットに含むときに、ビルドと `golem check` の両方でレイアウトの前に報告し、位置は `style.toml` の先頭（なければ `manifest.toml` の先頭）である。
リストの深い入れ子の中の行長の不足は、レイアウトで報告し、位置はコードブロックの始まりである。
コードの一行が一ページか段に収まらないことは、このコードではなく [G07162](#g07162) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
PDF を書かない。

- メッセージ: `コードブロックの行長が足りません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `[paragraph-styles.code]` の `padding` が大きい。
- コードブロックをリストの深い入れ子の中に置いた。
- 行番号の桁が多いか、行番号と差分の印と `wrap-mark` を合わせた幅が大きい。

### 直し方

`padding` か `size` を小さくするか、コードブロックをリストの浅いところに移す。

## G07044

索引の段の行長が足りません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` の `[index]` の `columns` が版面の段数と異なり、索引の段の行長（版面の文字の領域の幅を `columns` の段と `column-gap` の段間に分けた値）が、版面の文字の大きさの 8 字分に満たない。
`style.toml` だけで決まるので、PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
位置は `[index]` の `columns` の値である。

- メッセージ: `索引の段の行長が足りません。columns を減らすか column-gap を狭めてください`
- 段階とモジュール: レイアウト（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0025](adr/0025-index-columns.md)

### 主な原因

- 版面の一行の字数に対して、`[index]` の `columns` が多い。
- `column-gap` が広い。

### 直し方

`[index]` の `columns` を減らすか、`column-gap` を狭める。

## G07045

ルビの親文字の圏点を PDF で描きません

- 重大度: お知らせ
- 状態: 使用中

### 意味

ルビの親文字の中に圏点がある。
圏点とルビは親文字の同じ側に置くので、PDF は、ルビの親文字に圏点を描かない。
HTML と EPUB は圏点とルビの両方を出すので、PDF をターゲットに含むときだけ出す。
PDF は書く。
位置は、ルビの親文字の中の圏点の位置である。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `ルビの親文字の圏点は PDF では描きません`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0019](golem-driver/adr/0019-pdf-kenten-shapes.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- `[ruby かん: [kenten: 漢]]` のように、ルビの親文字に圏点を付けた。
ルビ全体を `[kenten]` で囲む場合は、各読みの外側に圏点を置き、このお知らせは出さない（[Golem ADR 0379](adr/0379-extended-ruby-placement.md)）。

### 直し方

PDF で読みの外側に圏点を描くには、ルビ全体か読みを `[kenten]` で囲む。
PDF で圏点がなくてよければ、そのままでよい。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07045"` を加えると、このお知らせを出さなくなる。

## G07046

罫線を持つ段落か見出しが版面に入りません

- 重大度: お知らせ
- 状態: 使用中

### 意味

罫線を持つ段落か見出し（段落スタイルか `[headings.N]` の `rule-before`、`rule-after`）が、前の罫線の領域、行、後の罫線の領域を合わせて、空の段にも入らない。
罫線を持つ段落は、罫線を持たない段落と同じく、孤立行と泣き別れの規則で行を段に分けて組む。
分けて組んだ段落には、前の罫線も後の罫線も引かず、罫線の領域の行も取らない（[golem-driver ADR 0035](golem-driver/adr/0035-paragraph-rules-split-and-space-units.md)）。
後の罫線の領域が最後の部分の後に入る場合も引かない。
罫線を持つ見出しは、行を分けず、後の罫線を省き、それでも入らなければ前の罫線も省く。
PDF は書く。
見出しの行だけで空の段に入らない場合は、[G07024](#g07024) である。
位置は、段落か見出しの位置である。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `罫線を持つ段落が版面に入らないため、罫線を省いて分けて組みました（段落スタイル <名前>）`、`罫線を持つ見出しが版面に入らないため、罫線を省きました（見出し <階層>）`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)、[golem-driver ADR 0035](golem-driver/adr/0035-paragraph-rules-split-and-space-units.md)（分けて組んだ段落の罫線）

### 主な原因

- 罫線を持つ段落スタイルを、一ページ（段）より長い段落に当てた。
- 見出しの罫線の間隔が大きく、見出しの行と罫線の領域が一ページ（段）に入らない。

### 直し方

罫線を持つ段落を短くするか、罫線を持たない段落スタイルにする。
見出しの罫線の間隔を狭める。
分けて組んでよければ、そのままでよい。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07046"` を加えると、このお知らせを出さなくなる。

## G07047

段の先頭に来た `@blank-line` の空きを捨てました

- 重大度: 情報
- 状態: 使用中

### 意味

PDF で、行アキが段の先頭に来たので、空きを取らずに捨てた。
段の先頭の空きは前の段の終わりの余白と見分けられず、前後のブロックの区切りにならないためである。
どのようにして段の先頭に来たかによらず捨てる。
前のブロックが段の最後の行で終わった場合、行アキと次のブロックの最初の部分が今の段に入らずに次の段へ送った場合、改ページか改丁する見出しか `@need-lines` で段を改めた直後、本の最初のブロックの前のどれでも同じである。
送った図版が待っているあいだに書いた図版（待つ図版）の前の行アキの後に、本の終わりまで待つ図版しか続かなければ、行アキは待つ図版を置く段の先頭に来るものとして捨てる（[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md)）。
行アキを途中で切り詰めることはしない。
続けて書いた `@blank-line` を捨てた場合は、それぞれの行に出す。
位置は、捨てた `@blank-line` の行である。
情報なので、コマンドに `--verbose`（`-v`）を付けたときにだけ出し、ビルドの成否と出力に影響しない（[docs/adr/0104](adr/0104-info-severity.md)）。

- メッセージ: `段の先頭に来た @blank-line の空きを捨てました`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-layout の `Golem.Layout.Paginate`）
- ADR: [docs/adr/0046](adr/0046-blank-line-command.md)、[docs/adr/0104](adr/0104-info-severity.md)（重大度）、[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md)（本の終わりの待つ図版の前の行アキ）

### 主な原因

- 場面の区切りの `@blank-line` が、組んだ結果でページか段の境目に来た。
- 改ページの直後に `@blank-line` を書いた。

### 直し方

捨ててよければ、そのままでよい。
区切りを必ず見せたい場合は、原稿の `---` または `@separator 名前` に `kind = "text"` か `kind = "rule"` の可視の区切りを定義する。
＊などの印を原稿に書くか、`@page-lines` などで改ページの位置を変えてもよい。
`--verbose` を付けたときにこの情報を出したくなければ、`manifest.toml` の `[diagnostics]` の `silence-info` に `"G07047"` を加える。
`silence-notices` に書くと [G03024](#g03024) になる。

## G07050

隠しノンブルが版面に重なります

- 重大度: エラー
- 状態: 使用中

### 意味

トンボを付けた PDF に入れる隠しノンブルの数字の列の左右の範囲（ノドの仕上がりの線から `[hidden-folio]` の `gutter` の距離にある中心線から、`size` の半分ずつ）が、そのページの版面か傍注の領域に、左右の方向で重なる。
`style.toml` と `--marks` だけで決まるので、PDF をターゲットに含み、`--marks` が `japanese` か `western` のときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
`[hidden-folio]` の `enabled` が `false` のときと、`--marks none` のときは検査しない。
PDF を書かない。
位置は `style.toml` の先頭である。

- メッセージ: `隠しノンブルが版面に重なります。[hidden-folio] の gutter を小さくするか、ノドの余白を広げてください`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0021](golem-driver/adr/0021-hidden-folios.md)、[golem-driver ADR 0041](golem-driver/adr/0041-hidden-folio-overlap-check-by-size.md)（数字の列の幅を `size` で測ること）

### 主な原因

- `[page.grid]` の `position` の `gutter`（ノドの余白）が数ミリしかない。
- `[hidden-folio]` の `gutter` か `size` が大きい。

### 直し方

`[hidden-folio]` の `gutter` を小さくするか、`[page.grid]` の `position` の `gutter` を広げる。
中綴じの本のように隠しノンブルが要らない場合は、`[hidden-folio]` に `enabled = false` を書く。

## G07051

柱の行が版面の幅を超えています

- 重大度: 警告
- 状態: 使用中

### 意味

PDF に描く柱の行の幅が、そのページの版面の幅を超える。
柱は版面の幅で折り返さないので、行は小口かノドの余白へ伸びるが、PDF は組める。
行の幅は、柱の文字スタイル（マスターページの `running-head` の `character-style`）を当てた書体、文字の大きさ、OpenType の機能、トラッキングで測る。
同じ行の文字列には一つだけ出し、ページの番号は最初に現れたページとする。
位置は `style.toml` の先頭である。

- メッセージ: `柱の行が版面の幅を超えています（<ページ> ページ）: <行の文字列>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)、[Golem ADR 0364](adr/0364-running-head-folio-style.md)

### 主な原因

- 柱の書式の一行に、書名と章の題など長い値を並べた。
- 固定の文言が長い。
- 柱の文字スタイルの文字が大きい、または幅の広い書体を使う。

### 直し方

柱の書式の行を二行に分けるか、`@toc-title` で短い題を付ける。
固定の文言を短くする。
柱の文字スタイルの文字を小さくする。

## G07052

柱の行がページからはみ出しています

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のマスターページの柱の書式の行が多く、最も外側の行の字の外枠が、仕上がりの判型の外に出る。
柱の行は、版面に最も近い行を一行の柱の位置に置き、ほかの行を行送りずつ天（または地）の側へ重ねるので、行を増やすと柱はページの端へ伸びる。
字の外枠は、ベースラインから天の側へ文字の大きさの 0.88 倍、地の側へ残りとする。
文字の大きさは、柱の文字スタイル（`running-head` の `character-style`）の大きさとし、文字スタイルを指定しないか、指定した文字スタイルが `based-on` をたどっても `size` を持たなければ、版面の文字の大きさとする。
行の数は `style.toml` だけで決まるので、PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
位置は `style.toml` の先頭である。

- メッセージ: `柱の行がページからはみ出しています。行の数を減らすか、天（または地）の余白を広げてください`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`）
- ADR: [golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)、[Golem ADR 0364](adr/0364-running-head-folio-style.md)

### 主な原因

- 柱の書式の配列の行が、天（または地）の余白に対して多い。
- 天（または地）の余白が狭い。
- 柱の文字スタイルの文字が大きい。

### 直し方

柱の書式の行の数を減らすか、`[page.grid]` の `position` で天（または地）の余白を広げる。

## G07100

見出しが段に入りません

- 重大度: お知らせ
- 状態: 使用中

### 意味

PDF の格子モードで、見出しが占める格子の行が、見出しを置いた空の段に残る行より多い。
自由な配置では、見出しの占める長さが、縮めた段の残りの長さを超える。
見出しはページをまたいで分けず、空の段には入らなくても置くので、見出しは段の頭から書いたとおりの行取りで組まれ、段の残りの外にはみ出す。
置き方は変えない。
見出しは一ページの行数には収まるので（収まらなければ [G07024](#g07024)）、この場面は `@page-lines` で段の行数を減らしたときに起きる。
段を減らして高い見出しを置く組み方は、特殊な組版で意図して使うことがあるので、エラーにも警告にもしない。
位置は見出しである。
段を減らした `@page-lines` の位置ではない。
改ページの繰り返し（S2）の最後の回の結果から求める。
`golem check` はページ分けを行わないので、このお知らせを出さない。
お知らせなので、ビルドの成否と出力に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `見出しが段に入りません（<階層> の見出し: <題>。見出しは <n> 行、段の残りは <m> 行）`。自由な配置では、長さの部分を `見出しの長さ <長さ>pt、段の残り <残り>pt` とする。注の一覧の見出しでは、括弧の中の前半を `注の一覧の見出し: <題>` とする。
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-layout の `Golem.Layout.Paginate`）
- ADR: [golem-layout ADR 0020](golem-layout/adr/0020-heading-taller-than-column.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- `@page-lines` の負の値で段の行数を減らし、その段の先頭に見出しが来た。

### 直し方

意図した組み方なら、そのままでよい。
意図していなければ、`@page-lines` で減らす行を少なくするか、`@page-lines` を見出しの後に移すか、`[headings.<階層>]` の `lines` を減らす。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07100"` を加えると、このお知らせを出さなくなる。

## G07101

ダッシュの字形に線がないので、二倍ダッシュの線をつながずに描きます

- 重大度: お知らせ
- 状態: 使用中

### 意味

PDF で、和文の中の全角のダッシュの連なり（二倍ダッシュ）に、フォントの字形が線（字面の枠）を持たないダッシュがある。
二倍ダッシュは、各ダッシュの字形を送りの方向に拡大縮小し、線を箱の端から端までつなげて描く。
線のない字形は拡大縮小できないので、そのダッシュは拡大縮小せず、箱の中の一字分の区画の始まりに描く。
連なりの一つにつき一度出す。
位置は、連なりの最初のダッシュである。
メッセージのコードポイントとフォントは、連なりの中で最初の、線のないダッシュのものである。
フォントを読まない `golem check` は、このお知らせを出さない。
お知らせなので、ビルドの成否と出力に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `ダッシュの字形に線がないので、二倍ダッシュの線をつながずに描きます: <コードポイント>（<フォントのパス>）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0172](adr/0172-continuous-double-dashes.md)

### 主な原因

- 和文のフォントの `U+2014` か `U+2015` の字形が、線を持たない空の字形である。

### 直し方

ダッシュの字形が線を持つフォントを `[fonts]` の役割の `ja` に指定する。
線のないダッシュのままでよければ、そのままでよい。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07101"` を加えると、このお知らせを出さなくなる。

## G07102

注の番号を mark-format の表記で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

注の番号を、`style.toml` の `[notes]` の `mark-format` の表記で表せない（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
`note-symbols` は 1 から 7 まで、`circled` は 1 から 50 まで、ローマ数字は 1 から 3999 まで、`aiueo` は 46 まで、`iroha` は 47 までを表せる。
記号の連なりが尽きた後に記号を重ねること、算用数字に戻ること、最初に戻ることはしない。
番号は文書の組み立て（S1）で決まるので、[G07029](#g07029) と同じく出力の段階で報告する。
PDF、HTML、EPUB、プレーンテキストのどれを組んでも報告し、どれも書かない。
ただし、`[notes]` の `numbering` が `"page"` のとき、PDF はページごとの番号を、改ページの後で調べる（[ADR 0383](adr/0383-page-local-note-numbers.md)）。
このとき、S1 の仮の番号（本の全体の通し番号）は、HTML、EPUB、プレーンテキストのいずれかをターゲットに含むビルドでだけ調べる。
同じ入力から同じ diagnostics が出るようにするためである。
位置はその注である。
リストの番号の [G07029](#g07029) とは、直すキーが違うのでコードを分ける。

- メッセージ: `注の番号 <番号> は、[notes] の mark-format <書式> で表せません`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0177](adr/0177-note-mark-style-and-numerals.md)

### 主な原因

- `note-symbols` や `circled` の書式で、番号を振る範囲（`[notes]` の `numbering`）の注が多すぎる。

### 直し方

`[notes]` の `numbering` で番号を振り直す範囲を狭めるか、`mark-format` の表記を算用数字（`{n}`）などの表せる表記に替える。
## G07103

PDF/UA では見出しの段を飛ばせません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.pdf]` に `pdfua` を書いた本で、見出しの段が飛んでいる。
最初の見出しが 1 の段でないか、ある見出しが前の見出しより二つ以上深い。
PDF/UA-1 は、見出しの構造の要素（`H1` から）が段を飛ばさないことを求める。
浅くなる向きには、いくつ段を戻ってもよい。
最初の見出しでは、前の段を 0（文書）として述べる。
`pdfua` を書かない本では調べない。
PDF は書かず、HTML、EPUB、プレーンテキストは書く。
dev と prod の両方でエラーである。
位置はその見出しである。

必要な条件が評価前に確定する場合は、本の静的な検査で報告する（[root ADR 0546](adr/0546-check-book-wide-conditions-before-evaluation.md)）。

- メッセージ: `PDF/UA では見出しの段を飛ばせません: <前の段> から <この段>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）。PDF を書くときに、組む前に調べる
- ADR: [docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)

### 主な原因

- 文字の大きさを変えるために、`#` の次に `###` を置いた。
- 章の最初の見出しを `##` で始めた。

### 直し方

見出しの段を一つずつ深くする。
見た目を変えたいだけなら、`style.toml` の `[headings]` で段の体裁を変える。

## G07104

PDF/A-2a の PDF に私用領域の字は書けません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.pdf]` に `pdfa` を書いた本で、PDF に描く字が Unicode の私用領域（U+E000 から U+F8FF、U+F0000 から U+FFFFD、U+100000 から U+10FFFD）の字に対応づけられる。
PDF/A-2a は、私用領域の字に、意味を表す代わりの文字（`ActualText`）を求める。
Golem には私用領域の字の意味が分からないので、書かない。
原稿の一つの位置につき、字ごとに一度出す。
柱、ノンブルなど、Golem が描くすべての字を調べる。
PDF は書かず、HTML、EPUB、プレーンテキストは書く。
dev と prod の両方でエラーである。
位置はその字を含む原稿の位置である。

- メッセージ: `PDF/A-2a の PDF に私用領域の字は書けません: U+<符号位置>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）。組んだ後、フォントを埋め込む前に調べる
- ADR: [docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)

### 主な原因

- 外字や記号を、フォントの私用領域の符号位置で書いた。

### 直し方

Unicode に符号位置のある字で書く。
字形が要るなら、図版にして `alt` で意味を書く。

## G07105

行が行長からはみ出しています

- 重大度: 警告
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、行分割が、行長に収められなかった行を残した。
行分割の最後の段は、改行の位置のあいだの箱の並びだけで行長を超えるときに限り、行長を超える行を作る。
行の自然な幅から縮みの合計（字形の圧縮を含む）と行長を引いた量が正の行を報告し、1sp でもはみ出せば出す。
本文、見出し、表のセル、キャプション、脚注、傍注、目次の題のすべての行を対象とする。
描いた行ごとに一つ出し、別のページにもう一度描く行（表の見出しの行）は、描いたページごとに出す。
位置は、行の箱を行頭から順に見て、終わりが行長を超える最初の箱の、最初の字（長さ 0）である。
その箱が原稿にない字（見出しの番号、目次の題など）なら、その行を含む原稿のブロックの位置とする。
終わりが行長を超える箱がない行も、その行を含む原稿のブロックの位置とする。
dev と prod の両方で警告で、PDF を書き、終了コードを変えない。
お知らせではないので、`silence-notices` と `--no-notices` では抑制できない。
HTML、EPUB、プレーンテキストのターゲットと、`golem check`、LSP では出さない。
`golem preflight` は、同じ行を、同じ位置、同じメッセージ、同じ事実の [G09013](#g09013) とともに出す。
はみ出しを測る位置の箱が改行しない範囲（文字スタイルの `no-break` が真の文字）の箱なら、このコードではなく [G07122](#g07122) を出す（[docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
引用の印の頁の文言（`p.`、`pp.`）と値のあいだでは改行しないので、文言と値を合わせた幅が行長より長い行も、このコードで報告する（[docs/adr/0277](adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)）。
書き手が改行しない範囲を付けたのではないので、印が改行しない範囲の中になければ、G07122 ではなくこのコードを出す。
キャプションの字下げが行の幅を使い切るときは、そのキャプションに [G07127](#g07127) を出し、溢れた行ごとのこのコードも重ねて出す（[ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)）。

- メッセージ: `行が行長から <量> はみ出しています（PDF の <ページ> ページ目）`（例: `行が行長から 1.24mm はみ出しています（PDF の 1 ページ目）`）。`<量>` は mm で、小数点以下 2 桁に切り上げて書く（1sp のはみ出しは `0.01mm`）。事実の `overfull` は、メッセージと同じ表記の `<量>` で、`pdf-pages` はそのページである
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-preflight の `Golem.Preflight`）
- ADR: [docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)

### 主な原因

- 分割できない長い語や URL がある。
- 長い識別子を本文の中のコード（`[code: …]`）に書いた。コードの欧文の並びは、空白、`/` の後、`_` の連なりの後、`-` と `.` の連なりの後（数字のあいだを除く）でしか改行しない。
- 行長が短い。
- 行長の短い組版（表のセルなど）に、頁を指定した引用の印（`[cite knuth1981 page=5...7]`）を書いた。

### 直し方

語を分けられるようにするか、文を書き換える。
URL の文字スタイルの `tracking` を負にして、字の送りを詰める方法もある。

## G07106

ノンブルを書式の表記で表せません

- 重大度: エラー
- 状態: 使用中

### 意味

ページのノンブルを、`style.toml` の `[masters.<名前>]` の `folio` の `format` の表記で表せない（[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
ノンブルの番号は、ページラベルの番号である（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
G07106 は、`format` に書いた表記（`{n:circled}` など）で書けない場合に限る。
表記を書かない `{n}` がページのセクションの表記で書けない場合は、[G07110](#g07110) だけを出し、G07106 は出さない。
表せる範囲は [G04012](#g04012) と同じである。
算用数字やほかの表記に替えては書かない。
ノンブルは PDF だけが描くので、PDF をターゲットに含むときだけ報告し、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
ページを決めた後、ノンブルを描く前に調べる。
マスターページごとに一つだけ出し、番号は、そのマスターページを使うページのうち、表せない最初のページのノンブルである。
白ページのようにノンブルを描かないページは調べない。
位置は `[masters.<名前>]` の `folio` の `format` の値である。

- メッセージ: `[masters.<名前>] の folio の format <書式> の {<差し込み>} では、ノンブル <番号> を表せません`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0213](adr/0213-numbers-the-number-formats-cannot-write.md)

### 主な原因

- 丸数字のように表せる範囲の小さい表記をノンブルに使い、本のページが多すぎる。

### 直し方

`[masters.<名前>]` の `folio` の `format` を、算用数字（`{n}`）などの表せる表記に替える。

## G07107

構造の木にない内容を描きました

- 重大度: エラー
- 状態: 使用中

### 意味

PDF のページに描いた印付きの内容のうち、構造の木にないもの（孤立した葉）がある。
構造の木を作る処理と、描く箱に葉の番号を振る処理が食い違ったときにだけ起き、原稿では起こせない。
孤立した葉を PDF に書くと、読む順では文書の最後になり、本来の構造の型を失うので、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
孤立した葉の数にかかわらず、PDF ごとに一つだけ出す。
dev と prod の両方で、`pdfa` と `pdfua` の宣言によらずエラーである。
位置は、最初に描いた孤立した葉の原稿の位置である。
本文の葉はそのブロックの位置、脚注と傍注の葉はその注の位置で、引けないときは `manifest.toml` の先頭である。

- メッセージ: `構造の木にない内容を描きました（<n> か所）。Golem の誤りです。この入力を添えて報告してください`。`<n>` は孤立した葉の異なるものの数である
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）。すべてのページを描いた後、PDF を書く前に調べる
- ADR: [docs/adr/0216](adr/0216-drawn-content-missing-from-the-structure-tree-is-an-error.md)

### 主な原因

- Golem の誤り。構造の木を作る処理に、単位の種類か場所を足し忘れた。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## G07108

表のセルが多すぎて PDF に組めません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に組む表のセルの数が、一つの表で 100,000 を超えた。
セルの数は、見出しの行と本体の行のセルの数の合計である。
見出しの行がすべて空のセル（見出しのない表）でも、そのセルを数える。
上限は表の出所によらず、`@table` の CSV と TSV、`.gm` の `|` の表、Emet の `Block.table`、プラグインのブロックの表のどれにも当たる。
セルを一つも組む前に数え、超えていればその表を組まない。
この表には [G07041](#g07041) と [G07042](#g07042) を出さない。
PDF は書かない。
HTML、EPUB、プレーンテキストには、この上限はない。
PDF を組まない `golem check` と LSP は、このコードを出さない。
dev でも prod でもエラーである。
位置は表のブロックである。

- メッセージ: `表のセルが多すぎて PDF に組めません（<n> 個、上限は 100000 個）`。n はその表のセルの数である
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0224](adr/0224-limit-the-cells-of-a-table-set-in-pdf.md)

### 主な原因

- データの一覧をそのまま表にしようとした。
- Emet の関数が、意図より多くの行を作った。

### 直し方

表を分け、一つの表のセルを 100,000 以下にする。
10,000 行の表なら 10 列まで、2,000 行の表なら 50 列までである。
上限は設定では変えられない。

## G07109

page-numbering のセクションにページがありません

- 重大度: 警告
- 状態: 使用中

### 意味

`manifest.toml` の章の項目の `page-numbering` で始めたセクションが、ページを一つも持たない（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
後の項目のセクションが同じページから始まった場合と、本がそのセクションの改ページの後に何も置かずに終わった場合である。
ページを持たないセクションは何も変えないので出力は正しいが、書いた設定が働いていないことを知らせる。
ページを持たないセクションごとにちょうど一つ出し、出す順はマニフェストのセクションの順である。
ページは PDF だけが持つので、PDF をターゲットに含むときだけ、収束した最終回のページから求める。
位置はそのセクションの `page-numbering` の値である。

- メッセージ: `page-numbering のセクションにページがありません。後の項目のセクションが同じページから始まるか、本がこのセクションの改ページの後に終わっています`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0260](adr/0260-front-matter-folios-and-page-labels.md)

### 主な原因

- `page-numbering` を書いたファイルが空で、次の項目も `page-numbering` を書いている。
- 本の最後のファイルが空で、`page-numbering` を書いている。

### 直し方

働いていない `page-numbering` を消すか、空のファイルに内容を書く。

## G07110

page-numbering の style ではノンブルを表せません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の章の項目の `page-numbering` の `style` の表記で、そのセクションのページの番号を書けない（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)、[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
表せる範囲は [G04012](#g04012) と同じである（`circled` は 50 まで、`upper-roman` と `lower-roman` は 3999 まで）。
ノンブルを描かないページも、PDF のページラベルとして書くので調べる。
セクションごとに、書けない最初のページについて一つだけ出し、出す順はマニフェストのセクションの順である。
PDF をターゲットに含むときだけ報告し、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
マスターページの `folio` の `format` の表記を書かない `{n}` がこの理由で書けないときは、G07110 だけを出し、[G07106](#g07106) は出さない。
位置はそのセクションの `page-numbering` の `style` の値である。

- メッセージ: `page-numbering の style <表記> では、ノンブル <番号> を表せません（<通し番号> ページ）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）。ページを決めた後、ノンブルを描く前に調べる
- ADR: [docs/adr/0260](adr/0260-front-matter-folios-and-page-labels.md)

### 主な原因

- 丸数字のように表せる範囲の小さい表記をセクションに使い、セクションのページが多すぎる。

### 直し方

`style` を、そのセクションのページの数を表せる表記（`lower-roman`、`arabic` など）に替える。

## G07111

段落スタイルの keep-with-next を守れませんでした

- 重大度: 警告
- 状態: 使用中

### 意味

`keep-with-next` を書いた段落スタイルの段落の最後の行と、後に続くものの最初の部分を、同じ段に置けなかった（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）。
後が送った図版の場合、後が `page-break` の段落か改丁の見出しで段を改めた場合、本の末尾の場合、合わせて段に入らない場合である。
`@no-page-break` の [G07037](#g07037) と同じく、指定を守らずに組んだ結果なので警告とする。
同じ位置に `@no-page-break` があれば、両方を報告する。
PDF をターゲットに含むときだけ、改ページの繰り返しの最後の回の結果から求める。
位置は段落の範囲である。

- メッセージ: `段落スタイル <名前> の keep-with-next を守れませんでした`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Paginate`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0261](adr/0261-keep-options-of-paragraph-styles.md)

### 主な原因

- 連動の連なりが長く、段に入らない。
- 連動する段落の後に、図版や `page-break` の段落を置いた。

### 直し方

`keep-with-next` の行の数を減らすか、段落を短くする。
連動させない段落には `keep-with-next = 0` を書く。

## G07112

段落スタイルの段落が段に入らないので、keep-all-lines を外して分けました

- 重大度: お知らせ
- 状態: 使用中

### 意味

`keep-all-lines = true` の段落スタイルの段落が、空の段（見出しだけの段を含む）にも入らないので、`keep-first-lines` と `keep-last-lines` で分けて組んだ（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）。
段落は次の段から置いてから分けるので、前の段の残りが空く。
罫線を持つ段落の [G07046](#g07046) と同じく、版面に入らないものを組むための唯一の置き方なので、お知らせとする。
位置は、段落の最初の行の段落の範囲である。

- メッセージ: `段落スタイル <名前> の段落が段に入らないので、keep-all-lines を外して分けました`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Paginate`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0261](adr/0261-keep-options-of-paragraph-styles.md)

### 主な原因

- 段の行の数より長い段落に `keep-all-lines` を当てた。

### 直し方

段落を分けるか、その段落には `keep-all-lines` を当てない。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07112"` を加えると、このお知らせを出さなくなる。

## G07113

段の行が足りないので、段落の部分を短くしました

- 重大度: お知らせ
- 状態: 使用中

### 意味

空の段か見出しだけの段で、段落の行を一行も置けなくなるので入るだけの行を置いた結果、段落の最初の部分か最後の部分の行の数が、`keep-first-lines` か `keep-last-lines` より少なくなった（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）。
連では、行の数は韻文の行の数である。
書いた値でも、既定の値（2）でも出す。
置き方は変わらず、規則を守れなかった置き方を知らせる。
位置は、段落の最初の行の段落の範囲である。

- メッセージ: `段の行が足りないので、段落の <最初か最後> の部分を <置いた数> 行にしました（keep-<first か last>-lines = <求めた数>）`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Paginate`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0261](adr/0261-keep-options-of-paragraph-styles.md)

### 主な原因

- 段の行の数が少ない。`@page-lines` で段を短くした。
- 見出しが段の大半を取り、続く段落の行を一行しか置けない。

### 直し方

段の行の数を増やすか、段落の前で改ページする。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07113"` を加えると、このお知らせを出さなくなる。

## G07114

表の列に指定した幅の合計が行長を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

表の `@column-widths` で `auto` でない列に指定した幅の合計が、列が分け合う幅（行長から列の間隔の和を引いた幅）を超える（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
`zw` はセルの段落スタイルの文字の大きさに、`%` は列が分け合う幅に掛け、どちらも sp の未満を切り捨ててから足す。
表を組まない。
PDF を組むときにだけ出す。
位置は表のブロックである。

- メッセージ: `表の列に指定した幅の合計（<幅>）が、列の間隔を除いた行長（<幅>）を超えます`。幅は [G07041](#g07041) と同じく mm で書く
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)

### 主な原因

- 割合の和が 100% を超える。
- 寸法で指定した幅が、版面の行長に比べて広すぎる。

### 直し方

指定した幅を狭めるか、`auto` にする。

## G07115

表の列に指定した幅がセルの最小の幅より狭くなっています

- 重大度: エラー
- 状態: 使用中

### 意味

表の `@column-widths` で指定した列の幅が、その列のセルの最小の幅（改行できる位置のあいだの最も広い部分）より狭い（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
はみ出した出力を作らないので、表を組まない。
狭い列ごとに一つ報告する。
PDF を組むときにだけ出す。
位置は表のブロックである。

- メッセージ: `表の <n> 列目に指定した幅（<幅>）が、列のセルの最小の幅（<幅>）より狭くなっています`。n は左の列からの番号である
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)

### 主な原因

- 改行できる位置のない長い語が、指定した幅より広い。

### 直し方

列の幅を広げるか、長い語に改行できる位置を作る。

## G07116

表のキャプションが、接する行とともに一つの段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

表のキャプションと、キャプションと同じ段に置く行が、空の段に収まらない（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
`[tables]` の `caption-position` が `"above"` ならキャプション、見出しの行、本体の最初の行であり、`"below"` なら見出しの行、本体の最後の行、キャプションである。
キャプションのない同じ表なら収まる場合だけをこのコードとし、キャプションがなくても収まらない行は [G07042](#g07042) である。
自由な配置では、これらの占有行数を版面の行送りで長さに直し、段の長さと比べる。
この保持組の寸法の検査は、`[composition].keep-parts` が `"column"`（既定）のときに使う。
`"page"` と `"spread"` では、キャプション単体が空の段にも収まらないときにこのコードを使い、キャプションと接する行の保持組だけが単位を超える場合は [G07133](#g07133) で通常の分割へ戻す（[root ADR 0401](adr/0401-select-book-part-retention-units.md)）。
表を組まない。
位置は表のブロックである。

- メッセージ: `表のキャプションが、見出しの行と本体の最初の行とともに一つの段に収まりません`、`表のキャプションが、見出しの行と本体の最後の行とともに一つの段に収まりません`。自由な配置の実寸検査では `表とキャプションの最小部分が段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- キャプションが長い。
- 表の最初の行（`"below"` では最後の行）が高い。

### 直し方

キャプションを短くするか、表の行を分ける。

## G07117

目次の項目の行の長さが、段落スタイルの一字に足りません

- 重大度: エラー
- 状態: 使用中

### 意味

目次の階層 l の項目の行の長さ（段の行長から、最も大きい行の字下げ、`end-indent`、ページ番号の予約の幅 R を引いた長さ）が、段落スタイル `toc-<l>` の文字の大きさの一字に満たない（[ADR 0264](adr/0264-paragraph-styles-for-toc-entries.md)）。
字下げを大きく書いた設定で、題が一字も置けない行を黙って組まないためである。
`@toc` の `depth` 以下の階層で、その階層の項目が目次にあるときだけ、階層ごとに一つ出す。
PDF をターゲットに含むときだけ報告し、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
位置は、`style.toml` に `toc-<l>` の表を書いていればその表、書いていなければ `@toc` の位置である。

- メッセージ: `目次の階層 <l> の項目の行の長さが、段落スタイル toc-<l> の一字に足りません。indent、first-line-indent、end-indent を狭めてください`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0264](adr/0264-paragraph-styles-for-toc-entries.md)

### 主な原因

- `toc-<l>` の `indent` か `end-indent` を、段の行長に比べて大きく書いた。
- 段の行長の短い版面で、深い階層の項目の字下げが残る行を食いつぶした。

### 直し方

`toc-<l>` の `indent`、`first-line-indent`、`end-indent` を狭めるか、`@toc` の `depth` を浅くする。

## G07118

索引の範囲の終わりのページが、始めのページより前にあります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF で、索引の範囲の終わりの印のページが、始めの印のページより前にある（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
ページは通し番号（PDF のページの位置）で比べる。
読者に逆向きの範囲を示さないため、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
位置は範囲の始めの印である。

- メッセージ: `索引の範囲の終わりのページが、始めのページより前にあります: <語>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 図版のキャプションに始めの印を置き、図版が次のページに送られた。図版のキャプションの中の印のページは、図版を置いたページである。

### 直し方

始めの印を、図版の前の本文に移す。

## G07119

索引の範囲の始めと終わりが、ノンブルの別のセクションにあります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF で、索引の範囲の始めと終わりの印が、マニフェストの `page-numbering` の別のセクションのページにある（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)、[docs/adr/0260](adr/0260-front-matter-folios-and-page-labels.md)）。
前付けの「xii」と本文の「3」のように、様式の違うページ番号をつないだ範囲は読者に意味が通らないので、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
位置は範囲の始めの印である。

- メッセージ: `索引の範囲の始めと終わりが、ノンブルの別のセクションにあります: <語>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)

### 主な原因

- 前付けから本文にかけて、一つの範囲を書いた。

### 直し方

範囲をセクションごとに分け、それぞれに始めと終わりの印を置く。

## G07120

リンクの元かしおりの項目の行先が、描いたページにありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の文書の中のリンクの元（相互参照、注の印、目次の項目、索引のページ番号、引用の番号）か、しおりの項目の行先が、描いたページにない（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。
行先を集める処理とリンクの元を作る処理が食い違ったときにだけ起き、原稿では起こせない。
行先のないリンクを黙って落とすと出力を黙って変えることになるので、PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
行先のないリンクの元としおりの項目の数にかかわらず、PDF ごとに一つだけ出す。
dev と prod の両方でエラーである。
位置は、最初に描いたリンクの元の原稿の位置で、しおりの項目なら見出しのブロックである。

- メッセージ: `リンクの元かしおりの項目の行先が、描いたページにありません（<n> か所）。Golem の誤りです。この入力を添えて報告してください`。`<n>` は、行先のないリンクの元としおりの項目の、原稿の位置の異なるものの数である
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）。すべてのページを描いた後、PDF を書く前に調べる
- ADR: [docs/adr/0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)

### 主な原因

- Golem の誤り。行先を集める処理に、リンクの元の種類か行先の種類を足し忘れた。

### 直し方

利用者が直すことはない。
このコードが出たら、Golem の誤りとして、その入力を添えて報告する。

## G07121

段落スタイルの囲みの一行と上下の padding が段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、囲みを持つ段落スタイル（`background` か `border` を持つ段落スタイル）の段落について、空の段に、囲みの前の k 行、一行、囲みの後の k 行が入らない。
k は、`padding` を収めるために囲みが最初の行の前と最後の行の後に足す格子の行の数であり、行送りを p、格子の字面の高さを h、`padding` を d として、`(p − h)/2 + k × p ≥ d` を満たす最も小さい 0 以上の整数である。
2k + 1 が段の行の数を超えると、どの段にも囲みの部分を置けない。
自由な配置では、段落の一行の行ボックスと、先頭と末尾の字面から求めた padding の追加量の和を、段の長さと比べる。
格子への配置では版面と `padding` だけで決まり、自由な配置では段落の行送りと文字の大きさも使い、組む前に検査する。
位置は、その段落スタイルの最初の段落であり、同じ段落スタイルには一度だけ出す。
PDF を書かない。

- メッセージ: `段落スタイル <名前> の囲みの一行と上下の padding が段に収まりません`。自由な配置の配置検査では `囲みの一行と padding が段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- 段落スタイルの `padding` が、段の高さに比べて大きい。
- `[page.grid]` の `lines` が少ない。

### 直し方

段落スタイルの `padding` を小さくするか、`[page.grid]` の `lines` を増やす。

## G07122

改行しない範囲が行に収まりません

- 重大度: 警告
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、改行しない範囲（文字スタイルの `no-break` が真の文字）が行に収まらず、行が行長からはみ出した。
改行しない範囲の中では分割の候補を置かないので、範囲が行長より長ければ、範囲を分けずにはみ出す行を作る。
はみ出しを測る位置（行の箱を行頭から見て、終わりが行長を超える最初の箱）が範囲の中の箱なら、[G07105](#g07105) の代わりにこのコードを出す。
一つの行には、G07105 かこのコードのどちらか一つだけを出す。
重大度、位置、量の書き方、事実、描いたページごとに出すこと、dev と prod の扱い、`golem check` と LSP で出さないことは G07105 と同じである。
`golem preflight` は、同じ行を [G09013](#g09013) でも報告する。

- メッセージ: `改行しない範囲が行に収まりません。行が行長から <量> はみ出しています（PDF の <ページ> ページ目）`。`<量>` と事実は G07105 と同じである
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)

### 主な原因

- `[style no-break: …]` に、行に収まらない長さの文字列を入れた。
- `no-break = true` の文字スタイルを、長い範囲に当てた。

### 直し方

改行しない範囲を短くするか、範囲を外す。
範囲の中で改行してよい位置があれば、そこで範囲を二つに分ける。

## G07123

前後が語の字でないソフトハイフンを、分割の候補にしませんでした

- 重大度: お知らせ
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、ソフトハイフン（U+00AD か `[shy]`）の前か後ろが、同じ欧文の語の要素の字（一般カテゴリが L の字）でなかった。
そのソフトハイフンは分割の候補にならず、何も描かない。
句読点の前（`a[shy].`）、語の終わり、和文の字のあいだのソフトハイフンがこれにあたる。
要素の最初の字より前のソフトハイフン（`[shy]table`）は、その要素を分けない指定なので、このコードを出さない。
語が文字スタイルなどのインラインの境目で分かれていても、語の字は境目の両側の字をつないだ語で数える（[ADR 0285](adr/0285-read-soft-hyphens-at-inline-boundaries-in-the-joined-word.md)）。
`a[shy][strong: b]` のソフトハイフンは分割の候補になり、このコードを出さない。
位置はソフトハイフンで、`[shy]` で書いたものは `[shy]` である。
一つの文字列に複数あれば、それぞれに出す。
HTML、EPUB、プレーンテキストだけのビルドと、`golem check`、LSP では出さない。

- メッセージ: `ソフトハイフンの前か後ろが語の字でないので、分割の候補にしません`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Japanese`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)、[ADR 0285](adr/0285-read-soft-hyphens-at-inline-boundaries-in-the-joined-word.md)

### 主な原因

- `[shy]` を書く位置が一字ずれた。
- 和文の文章に、U+00AD を含む文字列を貼り付けた。

### 直し方

語を分けたい位置（字と字のあいだ）に書き直すか、ソフトハイフンを消す。

## G07124

改行しない文字の中か隣のソフトハイフンを、分割の候補にしませんでした

- 重大度: お知らせ
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、改行しない文字の中か隣にソフトハイフン（U+00AD か `[shy]`）があった。
改行しない文字は、本文の中のコード、文字スタイル `url` の文字、リンクの語、改行しない範囲（文字スタイルの `no-break` が真の文字）である。
そのソフトハイフンは分割の候補にならず、何も描かない。
前か後ろが語の字でないソフトハイフンでも、改行しない文字の中にあれば、[G07123](#g07123) ではなくこのコードを出す。
ソフトハイフンが改行しない文字の外にあっても、インラインの境目の両側の字をつないだ語で前の字と後の字がどちらも語の字であり、そのどちらかが改行しない文字なら、このコードを出す（`[link "https://example.com/": abc][shy]def`）。
後の字が語の字でないもの（`[link "https://example.com/": abc][shy].`）は、[G07123](#g07123) である。
要素の最初の字より前のソフトハイフンには出さない（コードと `url` の文字の中を除く）。
位置はソフトハイフンで、`[shy]` で書いたものは `[shy]` である。
HTML、EPUB、プレーンテキストだけのビルドと、`golem check`、LSP では出さない。

- メッセージ: `改行しない文字（コード、URL、リンク、改行しない範囲）の中か隣のソフトハイフンなので、分割の候補にしません`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Japanese`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)、[ADR 0285](adr/0285-read-soft-hyphens-at-inline-boundaries-in-the-joined-word.md)、[ADR 0297](adr/0297-report-soft-hyphens-next-to-unbreakable-characters-as-g07124.md)

### 主な原因

- コードやリンクの語の中か隣に `[shy]` を書いた。
- 改行しない範囲の中で、語を分けられると考えた。

### 直し方

ソフトハイフンを消す。
分けたい位置があるなら、その位置が改行しない範囲の外になるように範囲を分ける。

## G07125

脚注の印、区切りの領域と脚注本文の一行が段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、脚注を空の段へ送っても、印のある本文の行、区切りの領域と脚注本文の最初の一行が同じ段に収まらない。
位置は脚注の印である。
PDF を書かない。

- メッセージ: `脚注の印、区切りの領域と脚注本文の一行が <N> 行の段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [Golem ADR 0353](adr/0353-reject-footnotes-in-too-short-columns.md)

### 主な原因

`[page.grid]` の `lines` が脚注の最初の一行を置けないほど少ない。

### 直し方

`[page.grid]` の `lines` を増やすか、`[notes]` の `placement` を `chapter-end` に変える。

## G07126

約物の字面が隣の字にかかります

- 重大度: お知らせ
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、JLReq の規則で前後の空きを決める約物（始め括弧類、終わり括弧類、句点類、読点類、中点類）の一字の字面が、同じ行の隣の字にかかった。
字面は、フォントの字形の外接矩形の、行の方向の範囲である。
字面がトラッキングを除いた箱の端から出た量が、その側の隣の箱とのあいだの空き（グルーとカーンを置いた幅）より大きいときに出す。
隣に箱がない行の端と、ぶら下げた句読点には出さない。
負のトラッキングで詰めたことだけによる重なりにも出さない。
欧文の語の中の字の重なりは、このコードの対象ではない。
フォントのファイルとコードポイントの組ごとに一度出す。
位置は、その組の、原稿の順で最初の約物である。
HTML、EPUB、プレーンテキストだけのビルドと、`golem check`、LSP では出さない。
お知らせなので、ビルドの成否と出力に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `約物の字面が隣の字にかかります: <コードポイント>（<フォントのパス>）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）
- ADR: [ADR 0302](adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)

### 主な原因

- 約物の字形の字面が、フォントの送りの外まで描かれている（斜体の引用符など）。
- 文字スタイルの `features` か `punctuation-width = "font"` で、字面の広い字形を選んだ。

### 直し方

約物の字面が送りの中にあるフォントを、`[fonts]` の役割に指定する。
重なりが目立たなければ、そのままでよい。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G07126"` を加えると、このお知らせを出さなくなる。

## G07127

キャプションの字下げが行の幅を使い切ります

- 重大度: dev では警告、prod ではエラー
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、図版、表、コードブロックのキャプションの段落スタイル `caption` の字下げが、キャプションの行の幅を使い切った。
部品の内幅を `w`、`caption` の `indent`、`first-line-indent`、`end-indent` を `s`、`f`、`e`、文字の大きさを `z` とする。
字下げと文字の大きさは、そのキャプションを含むファイルのスタイルから引き、ファイルのスタイルが無ければ本の全体のスタイルから引く。
行の最も狭い幅 `m` を `w` − `s` − max(0, `f`) − `e` とし、`w` が `z` 以上で `m` が `z` に満たないときに出す。
1 字分に満たない行には、全角の字が一字も収まらないためである。
負の `first-line-indent`（ぶら下げ）は最初の行を広げるだけなので、`m` に入れない。
`w` が `z` に満たないときは、字下げではなく部品そのものが 1 字分より狭いので、出さない。
内幅は、回り込む図版では図版の幅、一ページに回した図版では枠の長さ、ほかの図版と表では段の行長、コードブロックではブロックの始まりから段の終わりまでの長さである。
組む行が一つ以上あるキャプション（番号だけのものを含む）を検査し、置くキャプションごとに一度出す。
行の割り付けは変えないので、同じキャプションの溢れた行ごとに [G07105](#g07105) も出る。
図版のキャプションが段の行数を超えれば [G07038](#g07038) も出る。
レイアウトの中で検査するので、`golem check` と LSP では出さない。
dev では警告で、PDF を書き、終了コードを変えない。
prod ではエラーなので PDF を書かず（前のビルドの PDF も消す）、終了コードは 1 になる。
位置は、そのキャプションを持つブロック（`@figure`、表、コードブロック）である。

- メッセージ: `キャプションの字下げが行の幅を使い切ります。段落スタイル caption の字下げを小さくしてください`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-driver の `Golem.Driver`）
- ADR: [ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)

### 主な原因

- `caption` の `indent` と `end-indent` が、図版や表の幅に比べて大きい。
- 回り込む図版の `width` が狭く、キャプションの字下げを引くと 1 字分も残らない。
- リストの中のコードブロックで、リストの字下げと `caption` の字下げを合わせると 1 字分も残らない。

### 直し方

`style.toml` か `@style-def` の段落スタイル `caption` の `indent`、`first-line-indent`、`end-indent` を小さくする。

## G07128

傍注の字下げが傍注の領域の幅を使い切ります

- 重大度: dev では警告、prod ではエラー
- 状態: 使用中

### 意味

段落スタイル `sidenote` の字下げが、傍注の領域の幅を使い切った。
傍注の領域の幅を `w`、`sidenote` の `indent`、`first-line-indent`、`end-indent` を `s`、`f`、`e`、文字の大きさを `z` とする。
行の最も狭い幅 `m` を `w` − `s` − max(0, `f`) − `e` とし、`w` が `z` 以上で `m` が `z` に満たないときに出す。
負の `first-line-indent` は `m` に入れず、`w` が `z` に満たないときは出さない（[G07127](#g07127) と同じ）。
傍注の領域の幅は `style.toml` の `[sidenotes]` の `width` だけで決まるので、`style.toml` と各ファイルのスタイルの `sidenote` を検査する。
`[sidenotes]` の無い版面と、縦組みの版面では検査しない。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で報告する。
LSP は出さない。
一回のビルドで高々一度出す。
[G07025](#g07025) と違い、レイアウトを止めない。
prod でも、ほかにレイアウトを止める diagnostic が無ければレイアウトを行い、[G07127](#g07127) などのレイアウトの diagnostic を dev と同じに出す。
dev では警告で、PDF を書き、終了コードを変えない。
prod ではエラーなので PDF を書かず（前のビルドの PDF も消す）、終了コードは 1 になる。
`golem check` での重大度は、`--profile` に従う。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `傍注の字下げが傍注の領域の幅を使い切ります。字下げを小さくするか、[sidenotes] の width を広げてください`
- 段階とモジュール: レイアウト（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)

### 主な原因

- `sidenote` の `indent` と `end-indent` が、`[sidenotes]` の `width` に比べて大きい。
- `[sidenotes]` の `width` が狭い。

### 直し方

段落スタイル `sidenote` の `indent`、`first-line-indent`、`end-indent` を小さくするか、`[sidenotes]` の `width` を広げる。

## G07129

段落の一行が段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

自由な配置で、通常の段落の一行の行ボックスが、調整前の空の段より長い。
位置はその段落である。
PDF の組版を止める。
格子への配置には適用しない。

- メッセージ: `段落スタイル <名前> の一行が段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- 段落の `line-pitch` が段の長さを超えている。

### 直し方

段落の `line-pitch` を短くするか、版面の行数を増やして段を長くする。

## G07130

脚注の最小のまとまりが段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

自由な配置で、本文の最小のまとまり、脚注の区切り、注の最初の一行が、調整前の空の段にも収まらない。
囲みでは必要な padding も含む。
注の続きだけを置く段でも、区切りと注一行が調整前の空の段に収まらなければ、このエラーになる。
位置は注の参照印である。
PDF の組版を止める。
格子への配置には適用しない。

- メッセージ: `脚注の最初の一行を段に配置できません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- 本文、囲みの padding、脚注の区切り、注一行の合計が段の長さを超えている。

### 直し方

本文の行送りや囲みの padding、脚注の区切りを小さくするか、段を長くする。

## G07131

図版の一行分の領域が段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

自由な配置で、段の長さが版面の行送りより短く、図版の配置に一行分も使えない。
位置は図版である。
PDF の組版を止める。
格子への配置には適用しない。

- メッセージ: `図版の一行分の領域が段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Figures`、`Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)

### 主な原因

- 版面の行数が少なく、段の長さが版面の行送りに満たない。

### 直し方

版面の行数を増やすなどして、段に版面の行送り一つ分以上を確保する。

## G07132

章末の注の一覧でページ別の番号が重なります

- 重大度: 警告
- 状態: 使用中

### 意味

PDF の注にページごとの番号と章末の配置を選び、同じ章末一覧の中で番号が重なった。
最初に番号が重なる注の原稿位置に、その章で一度だけ出す。
PDF はページ別番号のまま生成する。
HTML、EPUB、プレーンテキストには、この警告を出さない。

- メッセージ: `ページごとの注番号のため、章末の注の一覧に同じ番号が重なります。[notes] の numbering を "chapter" か "book" にすると、一覧の番号を区別できます`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Notes.chapterPageNoteWarnings`）
- ADR: [root ADR 0402](adr/0402-define-page-local-note-fallback-diagnostics.md)

### 主な原因

- `numbering = "page"` と `placement = "chapter-end"` を組み合わせ、同じ章の異なるページから注を呼び出した。

### 直し方

章末一覧の番号を区別したい場合は、`[notes]` の `numbering` を `"chapter"` か `"book"` にする。
ページ別の番号が必要なら、警告があっても生成した PDF を使える。

## G07133

部品を空の保持単位にも収められないため、通常の位置で分けました

- 重大度: お知らせ
- 状態: 使用中

### 意味

`[composition]` の `keep-parts` で選んだ保持単位にも、本の部品を収められないため、通常の分割位置を使った。
保持単位は `column`、`page`、`spread` のいずれかであり、省略時は `column` である。
`page` と `spread` では次の保持単位への移動を一度だけ試す。
`column` の配置は指定前と同じに保つ。
部品ごとに一度出し、PDF の生成を続ける。
位置はリスト項目の最初のブロック、定義用語の先頭、または表のブロックである。
図や表の一行自体が空の領域に入らない場合は、既存の寸法エラーを使う。

- メッセージ: `<種類>が空の保持単位にも収まらないため、<単位> の保持を外して通常の位置で分けました`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Paginate`、golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0377](adr/0377-keep-book-parts.md)、[root ADR 0401](adr/0401-select-book-part-retention-units.md)

### 主な原因

- 一つのリスト項目が、空のページや見開きにも収まらない。
- 部品の行数と、段落スタイルの保持条件を、選んだ単位の中で両立できない。

### 直し方

部品を短くするか、版面または保持単位を広げる。
`silence-notices` または `--no-notices` で、このお知らせを抑制できる。

## G07134

可視の区切りを段に配置できません

- 重大度: エラー
- 状態: 使用中

### 意味

約物が折り返されるか行長からはみ出す、文字サイズが版面の行送りを超える、または罫線の太さが一行の領域を超える。
空の段へ送っても、区切りの連続と後ろのアキ、後続ブロックの最初の部分を同じ段に置けない場合も、このエラーになる。
段落の最初の部分は `keep-first-lines` と `keep-last-lines` で分けたときの最初の部分であり、`keep-all-lines` の段落と二つの和より短い段落は全体である。
位置は区切りの原稿の位置である。
PDF を書かない。
`style.toml` の `[separators.名前]` の文字、文字スタイル、罫線指定を小さくする（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。

罫線の長さが版面の行長を超える設定は、組版の前に [G03006](#g03006) で拒む。

- メッセージ: `区切りの約物が一行に収まりません`、`区切りの文字サイズが行送りを超えます`、`区切りの罫線が行長または行送りを超えます`、`区切りと後続ブロックの最初の行を同じ段に配置できません`
- 段階とモジュール: PDF 組版（golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)

### 主な原因

約物、文字サイズ、罫線の長さか太さが版面に対して大きい。
または、区切りと後続の行を保持するための長さが空の段にも収まらない。

### 直し方

`[separators.名前]` の値を一行に収まるように小さくする。
保持できない場合は、区切りの後ろのアキや連続する区切りの数を減らすか、版面の行数を増やす。

## G07135

図版の行の送りの方向の長さが 0 になります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、図版の行の方向の長さ（`width`、なければ段か枠の行長）に画像の縦横の比を掛けた行の送りの方向の長さが、sp に切り捨てて 0 になった。
長さは、段に収めるために縮める前のもので判定する。
番号とキャプションの有無、回り込み、回転、格子への配置と自由な配置によらない。
同じ図版が [G07038](#g07038) か [G07131](#g07131) になるときは、このコードを出さない。
位置は図版である。
その図版をページに置かず、PDF の組版を止める。
PDF をターゲットに含む `golem build` だけで出し、`golem check` と LSP では出さない。
HTML、EPUB、プレーンテキストは、今までどおり書く。

- メッセージ: `図版の行の方向の長さと画像の縦横の比から求めた、行の送りの方向の長さが 0 になります`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Figures`）
- ADR: [root ADR 0440](adr/0440-reject-figures-of-zero-extent-across-the-lines.md)

### 主な原因

- `width` が極めて小さい（`0.00001pt` など）。
- 画像の画素の比が、行の方向に極端に長い。

### 直し方

`width` を大きくするか、画像を見直す。
0 sp の画像は何も描かないので、要らない図版なら原稿から除く。

## G07136

回り込むフレームが段の辺に接していません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、`wrap = "around"` のフレームの外接矩形が段と重なり、その重なりが段の始まりの辺も終わりの辺も含まない（行の途中を切る）。
回り込みは、段の始まりか終わりの側から行を短くするだけで、行を二つに分けない。
位置は `style.toml` の `[frames.<名前>]` である。
同じフレームの誤りは一件だけ出す。
PDF をターゲットに含む `golem build` だけで出す。

- メッセージ: `回り込むフレームが段の始まりの辺にも終わりの辺にも接していません: <名前>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Frames`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- 段の中ほどに置いたフレームに `wrap = "around"` を書いた。
- `x-from` の `inside` と `outside` を取り違え、鏡に映ったページで段の中ほどに来た。

### 直し方

フレームを段の始まりか終わりの辺にかかる位置に移すか、`wrap = "none"` にする。

## G07137

@frame のフレームには wrap = "around" を使えません

- 重大度: エラー
- 状態: 使用中

### 意味

`wrap = "around"` のフレームを、`@frame` で置いた。
回り込むフレームは、マスターページが置くフレームだけである。
ページを組み終えた後に置く `@frame` のフレームで本文を組み直すと、ページの割り付けが前後してしまうためである。
位置は `@frame` である。
PDF を対象とするビルド、`golem check`、PDF ターゲットがあるプロジェクトの LSP で出す。

- メッセージ: `@frame のフレームには wrap = "around" を使えません: <名前>`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、レイアウト（golem-typeset の `Golem.Typeset.Flow.Frames`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- マスターページ用に作った回り込むフレームを、原稿の `@frame` で使った。

### 直し方

`@frame` には `wrap = "none"`（既定）のフレームを使う。
回り込ませたいときは、マスターページの `frames` に挙げる。

## G07138

回り込みで短くした本文の行が 8 字に満たなくなります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、`wrap = "around"` のフレームが短くした本文の行の長さが、本文の文字の大きさ（版面の格子の文字の大きさ）の 8 字に満たない。
回り込む図版の [G07022](#g07022) とは原因が違うので、別のコードにする。
回り込む図版の脇の行では、図版の除外だけなら 8 字以上だが、行の各側で図版の除外とフレームの切る量の大きいほうを引くと 8 字に満たないときに出す（[root ADR 0456](adr/0456-keep-every-block-off-around-frames.md)）。
図版の除外だけで 8 字に満たないときは [G07022](#g07022) であり、このコードは出さない。
表の行はフレームを越えた位置に送るので、このコードの対象にしない。
位置は、その行の段落である。
同じ段落の行は一件にまとめる。
PDF をターゲットに含む `golem build` だけで出す。

- メッセージ: `回り込むフレームで短くした本文の行が、本文の文字の大きさの 8 字に満たなくなります`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Frames`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0456](adr/0456-keep-every-block-off-around-frames.md)

### 主な原因

- フレームが段の行長の大部分にかかっている。
- 回り込む図版の脇の行に、反対の側からフレームがかかっている。

### 直し方

フレームの幅を狭めるか、段との重なりを減らす。

## G07139

フレームの中身がフレームの形に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、テキストフレームの中身が、フレームの形に収まらない。
行の数がフレームの行の数を超えるとき、区間より長い行があるとき、中身があるのに使える区間が一つも無い形（幅が段落スタイルの文字の大きさの 8 字に満たない形など）のときである。
そのフレームには中身を置かず、ほかのページの組版は続けて diagnostic を集める。
位置は、`@frame` のフレームでは `@frame`、マスターページが置くフレームでは `style.toml` の `[frames.<名前>]` である。
マスターページが置くフレームは、フレームごとに一件だけ出す。
フレームに文字を流す規則は、[root ADR 0437](adr/0437-paths-and-the-box-model.md) と [root ADR 0447](adr/0447-find-the-strip-intervals-by-pieces-between-vertices-and-crossings.md) による。
PDF をターゲットに含む `golem build` だけで出す。

- メッセージ: `フレームの中身がフレームの形に収まりません: <名前>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Frames`、golem-layout の `Golem.Layout.BoxModel`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- フレームの高さ（縦組みでは幅）に対して、中身が長い。
- フレームの幅が、段落スタイルの文字の大きさの 8 字に満たない。

### 直し方

中身を短くするか、フレームを大きくするか、段落スタイルの文字を小さくする。
ほかのフレームへ続きを流すことはできない。

## G07140

一つのページに同じ名前のフレームが二つ置かれます

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、一つのページに、同じ名前のフレームが二つ以上置かれる。
ページには、マスターページが置くフレームを先に、`@frame` のフレームを本の順に置き、二つめ以降の同じ名前のフレームを置かない。
位置は、二つめ以降のフレームの `@frame`（マスターページが置くものは `style.toml` の `[frames.<名前>]`）である。
PDF をターゲットに含む `golem build` だけで出す。

- メッセージ: `一つのページに同じ名前のフレームが二つ置かれます: <名前>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Frames`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- 同じページに収まる近さに、同じ名前の `@frame` を二つ書いた。
- マスターページの `frames` に挙げたフレームを、そのマスターページのページで `@frame` にも使った。

### 直し方

フレームを位置ごとに別の名前で定義するか、`@frame` を離して別のページに置く。

## G07141

回り込むフレームで短くする本文の行が定まりません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、`wrap = "around"` のフレームの下の本文の行を短くして組み直しても、短くする行が定まらない。
行を短くすると段落の行が増え、後の行が別のページやフレームの下に移るので、組版は、短くする行が前の組み直しと同じになるまで組み直す。
ページ番号の参照と同じ回数（[G07021](#g07021)）を組み直しても定まらないときに出す。
位置は、本の始まりである。
PDF をターゲットに含む `golem build` だけで出す。

- メッセージ: `回り込むフレームで短くする本文の行が定まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)

### 主な原因

- 回り込むフレームのある段の境目で、行の増減がページの割り付けを行き来させている。

### 直し方

フレームの高さか位置を変えるか、`@need-lines` などでページの割り付けを決める。

## G07142

回り込むフレームのまわりに、このブロックを置ける空きがありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、行を短くできないブロック（表、コードブロック、図版）を、`wrap = "around"` のフレームと重ならない位置に置けない。
フレームと重なる範囲を持つ空の段で、フレームが無ければその段に収まるブロックの、分けられない最小の部分（図版の全体、表の見出しの行と最初の行、コードブロックの最初の部分）を、フレームと重ならずに置ける位置がその段に一つも無いときに出す。
そのブロックは置かず、ほかのブロックは組んで diagnostic を集める。
フレームが無くても空の段に収まらないブロックは、フレームが無いときと同じく置き、このコードを出さない。
位置は、そのブロックである。
PDF をターゲットに含む `golem build` だけで出す。

- メッセージ: `回り込むフレームのまわりに、このブロックを置ける空きがありません`
- 段階とモジュール: レイアウト（golem-layout の `Golem.Layout.Paginate`、golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0456](adr/0456-keep-every-block-off-around-frames.md)

### 主な原因

- 図版が、段のうちフレームの前と後のどちらの空きよりも長い。
- 段の長さいっぱいの図版を、回り込むフレームのあるページに置こうとした。図版は段に収まるように縮めるが、フレームの外の空きに合わせては縮めない。

### 直し方

図版の `width` を小さくするか、フレームの位置か高さを変えて、フレームの前か後に十分な空きを作る。

## G07143

段落の先頭がテキストでないので、ドロップキャップを組みません

- 重大度: 警告
- 状態: 使用中

### 意味

`drop-lines` を持つ段落スタイルの段落が、ルビや縦中横など、テキストでないインラインで始まる。
その段落はドロップキャップを組まずに生成する。
段落ごとに一つ出し、位置は段落である。
空の段落と、ドロップキャップを当てないリストの項目、表のセル、キャプション、注と、見出しには出さない。
`@frame` の本体の段落には、フレームの段落スタイルが `drop-lines` を持てば出す（[root ADR 0510](adr/0510-drop-caps-in-text-frames.md)）。

- メッセージ: `段落の先頭がテキストでないので、ドロップキャップを組みません`
- 段階とモジュール: 評価（golem-eval の `Golem.Eval.RegexStyle`）
- ADR: [root ADR 0465](adr/0465-drop-caps.md)

### 主な原因

- ドロップキャップの段落をルビや縦中横で始めた。

### 直し方

段落の先頭をテキストにするか、その段落の段落スタイルから `drop-lines` を外す。

## G07144

段落の字が fit-characters の <n> 字分の幅に収まらないので、字取りをしません

- 重大度: 警告
- 状態: 使用中

### 意味

PDF の組版で、段落スタイルの `fit-characters` を持つ段落を、字取りの幅（段落の文字の大きさの `fit-characters` 字分）に組めない。
段落の書記素の送り幅の和が字取りの幅より大きいときと、段落の中に改行（行末の `\` か、`line-breaks = "keep"` の段落の二つ以上の行）があるときに出す。
その段落は、字取りをせず、字間を詰めずに `fit-characters` が無いときと同じく組む。
改行のある段落にも、同じメッセージで出す。
段落ごとに一つ出し、位置は段落である。
字の送り幅は組版でしか分からないので、レイアウトの段階で出す。
PDF をターゲットに含む `golem build` と `golem check` で出す。
`golem check` はページを組まないので、`fit-characters` を持つ段落スタイルがあり、評価のエラーと PDF のレイアウトを止める diagnostic（G07001 など）が無いときだけ、フォントを読み、段落を組んで決める。
リストの項目、表のセル、キャプション、注、フレームの中の段落と、見出しには字取りを当てないので、このコードも出さない。

- メッセージ: `段落の字が fit-characters の <n> 字分の幅に収まらないので、字取りをしません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Units`）
- ADR: [root ADR 0466](adr/0466-fit-characters.md)

### 主な原因

- 段落の字数が `fit-characters` より多い。
- 欧文や約物の送り幅の和が、字数で見積もった幅より大きい。
- 字取りの段落に、行末の `\` で改行を書いた。

### 直し方

段落の字数を減らすか、`fit-characters` を大きくする。
二行に組む段落なら、行ごとに段落を分ける。


## G07145

ドロップキャップの先頭 <n> 行を空の段にも配置できません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF のドロップキャップの先頭の指定行数を、同じ段に置けない。
本文が短くて補った空行も、指定行数に含める。
現在の段と同じページの残りの段に置けず、次のページの空の段にも置けない場合に出す。
次のページでは、既に置いた本文と持ち越した注を除き、`@page-lines` の一時的な調整を 0 にした状態で判定する。
段落自身の行送り、必要な脚注と区切り、囲みの余白は配置の判定に含める。
一時的に縮めた段から次の段かページへ送れば置ける場合や、合法な拡張をした現在の段に置ける場合は出さない。
脚注自体が配置できない場合の G07125 と G07130 など、保持とは独立した失敗のコードは変えない。

対象の PDF の生成は失敗し、同じ出力先の古い PDF とページ情報も消す。
印刷用と画面用は、生成する対象に選ばれた出力先を片付ける。
ほかの媒体の成果物は、この失敗だけでは消さない。
HTML と EPUB だけを生成する場合は出さない。
同じ段落の同じ失敗は、ページ分割の試行回数によらず一つだけ報告する。
位置は、その段落の原稿の位置である。

- メッセージ: `ドロップキャップの先頭 <n> 行を空の段にも配置できません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Build`）
- ADR: [root ADR 0476](adr/0476-reject-drop-caps-that-cannot-fit-an-empty-column.md)

### 主な原因

- `drop-lines` の指定行数が段の容量を超える。
- 段落の行送り、必要な脚注や囲みの余白を含めると、先頭の指定行数を配置できない。

### 直し方

`drop-lines` を小さくするか、版面の行数を増やす。
段落の行送りや囲みの余白を小さくしてもよい。

## G07146

語句が distribute の幅 <幅> に収まらないので、割り付けません

- 重大度: 警告
- 状態: 使用中

### 意味

PDF の組版で、`[distribute 幅: 語句]` の語句の自然な長さが幅を超える。
語句は割り付けず、自然な長さで組む。
位置は `[distribute]` で、同じ命令には一つだけ出す。
幅は、`zw` で書いた幅を `zw` で、絶対の寸法で書いた幅を `pt` で書く。
語句の長さは組版でしか分からないので、レイアウトの段階で出す。
PDF をターゲットに含む `golem build` と `golem check` で出す。
`golem check` はページを組まないので、本に `[distribute]` があり、評価のエラーと PDF のレイアウトを止める diagnostic（G07001 など）が無いときに、フォントを読み、段落を組んで決める。
段落、見出し、定義リストの用語のように、組版の単位になる段落の `[distribute]` に出す。

- メッセージ: `語句が distribute の幅 <幅> に収まらないので、割り付けません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Units`）
- ADR: [root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)

### 主な原因

- 語句の字数が幅の字数より多い。
- 欧文や約物の送り幅の和が、字数で見積もった幅より大きい。

### 直し方

幅を語句の長さ以上にするか、語句を短くする。

## G07147

fit-characters の段落には fill を置けません

- 重大度: エラー
- 状態: 使用中

### 意味

段落スタイルの `fit-characters` を持つ段落（字取りの段落）に `[fill]` を書いた。
字取りの段落は書記素のあいだに均等に空きを配るので、`[fill]` は置けない。
`[fill]` は幅 0 で置く。
原稿に書いた箇所は、静的パスが段落スタイルを解いて検査する。
PDF を対象とするビルド、`golem check`、PDF ターゲットがあるプロジェクトの LSP で出す。
位置は `[fill]` である。

- メッセージ: `fit-characters の段落には fill を置けません`
- 段階とモジュール: 静的パス（golem-eval の `Golem.Eval.PdfStatic`）、レイアウト（golem-typeset の `Golem.Typeset.Flow.Units`）
- ADR: [root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)、[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)

### 主な原因

- 字取りの段落の中で、語句を寄せようとした。

### 直し方

字取りの段落から `[fill]` を外す。
行の一部を寄せたいときは、その段落の段落スタイルから `fit-characters` を外す。

## G07148

キャプションを横に置く行の長さが 4 字に満たないので、画像の下に置きました

- 重大度: 警告
- 状態: 使用中

### 意味

`caption-position` が `side` の図版で、キャプションの行の長さが、キャプションの文字の大きさの 4 字に満たない。
キャプションの行の長さは、段の行の長さから、画像の行の方向の長さと `caption-gap` を引いた長さである。
その図版のキャプションは、`below` と同じく画像の後に置く。
番号もキャプションも無い図版には出さない。
`caption-position` を `[figures]` の既定値から取った図版にも出す。
PDF をターゲットに含む `golem build` で、図版の一つごとに一つ出し、位置は `@figure` である。

- メッセージ: `キャプションを横に置く行の長さが 4 字に満たないので、画像の下に置きました（<長さ>pt）`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Figures`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- `width` を書かない図版や、段の幅に近い `width` の図版を、`side` にした。
- 回り込ませる図版を `side` にした。回り込ませる図版のキャプションの行の長さは、画像の幅と同じなので、横には置けない。

### 直し方

`width` を小さくして、横に 4 字以上を残す。
`caption-gap` を小さくしてもよい。
横に置かなくてよいなら、`caption-position` を `below` か `above` にする。

## G07149

単ページの本の見開きの図版を、一ページの図版として置きました

- 重大度: 警告
- 状態: 使用中

### 意味

`[page]` の `layout` が `single` の本で、`spread=true` の図版を書いた。
単ページの本には見開きが無いので、その図版を `extent` の一ページの図版として置く。
`extent` を書かなければ `trim` である。
PDF をターゲットに含む `golem build` で、図版の一つごとに一つ出し、位置は `@figure` である。

- メッセージ: `単ページの本の見開きの図版を、一ページの図版として置きました`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Figures`）
- ADR: [root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)

### 主な原因

- 見開きの本のために書いた原稿を、単ページの本として組んだ。

### 直し方

一ページで足りるなら、`spread=true` を `extent=trim` か `extent=bleed` にする。
見開きに置くなら、`[page]` の `layout` を見開きにする。

## G07150

フレームのドロップキャップの脇の行の長さが 0 以下になります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、テキストフレームの中のドロップキャップの段落の 1 行目から `drop-lines` 行目までに、長さが 0 以下になる行がある。
脇の行は、1 行目から `drop-lines` 行目のフレームの行の始まりのうち最も内側のものに、段落スタイルの `indent`、ドロップキャップの字の送り幅、`drop-gap` を足した位置から始まり、フレームのその行の終わりまでを長さとする（[root ADR 0512](adr/0512-align-drop-caps-in-path-frames-to-the-innermost-start.md)）。
そのフレームには中身を置かず、ほかのページの組版は続けて diagnostic を集める。
マスターページが置くフレームでは、フレームごとに一度だけ出す。
位置は、`@frame` のフレームでは `@frame`、マスターページが置くフレームでは `style.toml` の `[frames.<名前>]` である。

- メッセージ: `フレームのドロップキャップの脇の行の長さが 0 以下になります: <フレームの名前>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Flow.Frames`）
- ADR: [root ADR 0510](adr/0510-drop-caps-in-text-frames.md)

### 主な原因

- フレームの幅が、ドロップキャップの字の送り幅と `drop-gap` と `indent` の和に満たない。
- パスの形のフレームで、1 行目から `drop-lines` 行目までの行の始まりが大きくずれ、内側の始まりにそろえると、外側の行の終わりを越える（斜めの平行四辺形など）。

### 直し方

フレームを広くするか、`drop-lines`、`drop-gap`、`indent` を小さくする。

## G07151

印刷用の画像の実効解像度が足りません

- 重大度: お知らせ
- 状態: 使用中

### 意味

印刷用 PDF に置いた PNG または JPEG の実効解像度がしきい値を下回った（[root ADR 0548](adr/0548-report-low-image-resolution-in-print-pdf-builds.md)）。
しきい値は、カラーが 300 ppi、グレースケールが 600 ppi、二値が 1200 ppi である。
画像を置いた箇所を指し、一度の配置を複数のページに描く場合も一つだけ出す。

- メッセージ: `印刷用の画像の実効解像度が足りません: <パス>（<種類>、<実効値>ppi、<しきい値>ppi 未満）`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Draw`、golem-preflight の `Golem.Preflight`）
- ADR: [root ADR 0548](adr/0548-report-low-image-resolution-in-print-pdf-builds.md)

### 主な原因

- 画像の画素数に対して、印刷用 PDF の配置が大きい。

### 直し方

画素数の多い画像に取り替えるか、配置を小さくする。

## G07152

kern を適用すると次の文字への送りが負になります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の組版で、`[kern]` の量を足すと次の文字への送りが 0 を下回る。
命令の位置に一つ出し、手動の量は使わない。
送りがちょうど 0 になる指定は有効である。

- メッセージ: `kern を適用すると次の文字への送りが負になります`
- 段階とモジュール: レイアウト（golem-typeset）
- ADR: [root ADR 0551](adr/0551-set-inline-pair-kerning.md)

### 主な原因

- `[kern]` に、文字の送りを超える量を負の値で指定した。

### 直し方

負の値の絶対値を小さくするか、`[kern 0]` にする。

## G07153

図版の網点にモアレが生じる可能性があります

- 重大度: お知らせ
- 状態: 使用中

### 意味

印刷用 PDF の図版の中で、複数の色版の中間の濃さが重なっている。
網点の空間周波数を組み合わせた結果、10 周期/インチ以下の繰り返しが重なりの範囲に 2 周期以上入る。
PDF の出力は続ける。

- メッセージ: `図版の網点にモアレが生じる可能性があります: <設定名>（<色版> 版、<合成周波数> 周期/インチ）`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Halftone`）
- ADR: [root ADR 0574](adr/0574-convert-figures-to-halftones.md)

### 主な原因

- 重なった色版の網点の線数や角度の組み合わせが、繰り返しの間隔が広い模様を生む。

### 直し方

印刷結果を確かめ、必要なら該当する色版の `angle` または `lpi` を変える。

## G07154

図版をハーフトーンに変換できません

- 重大度: エラー
- 状態: 使用中

### 意味

印刷用 PDF で、ハーフトーンに指定した図版、配置、設定のいずれかが変換の条件を満たしていない。

- メッセージ: `図版をハーフトーンに変換できません: <理由>`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset.Halftone`）
- ADR: [root ADR 0574](adr/0574-convert-figures-to-halftones.md)

### 主な原因

- 指定した設定や、入力に必要な色版の設定が無い。
- 配置で図版を回転または切り抜くか、図版が複数のページにまたがる。
- 入力の画像形式、画素数、透過、ICC プロファイルが網点変換の条件に合わない。

### 直し方

メッセージに示す項目を直す。
ハーフトーンに対応する形式や設定は仕様書の「図版のハーフトーン変換」を参照できる。

## G07155

版面の格子の値が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

`[page.grid]` の値から、PDF の版面を計算できない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`font-size` が正の絶対的な寸法でないか、字数か行数か段数が 0 以下か、行送りが文字の大きさより小さい。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
版面の検査は [G07001](#g07001) の節に書いた順に行い、最初に当てはまったもの一つだけを報告する。

- メッセージ: `文字の大きさは絶対的な寸法で書いてください`、`字数、行数、段数は 1 以上、行送りは文字の大きさ以上にしてください`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 文字の大きさを絶対的な寸法で書いていない（`font-size = "1zw"` など）。
- 字数、行数、段数が 0 以下か、行送りが文字の大きさより小さい。

### 直し方

`font-size` を `pt` や `mm` で書き、字数、行数、段数を 1 以上に、行送りを文字の大きさ以上にする。

## G07156

版面がページからはみ出しています

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の版面か、版面と傍注の領域の合計が、判型からはみ出す（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
左右固定モードの負の余白も含み、ちょうど収まる版面は許す（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
版面の検査は [G07001](#g07001) の節に書いた順に行い、最初に当てはまったもの一つだけを報告する。

- メッセージ: `版面がページからはみ出しています`、`版面と傍注の領域の合計がページからはみ出しています`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)、[golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)、[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 字数、行数、文字の大きさ、行送り、余白の和が判型より大きい。
- 傍注の領域の幅と版面との間隔が、余白より大きい。

### 直し方

字数、行数、文字の大きさ、余白、傍注の領域の幅を、判型に収まる値にする。

## G07157

この版面には傍注の領域を設けられません

- 重大度: エラー
- 状態: 使用中

### 意味

縦組みの版面か、段組みの版面に、傍注の領域（`[sidenotes]`）がある（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[docs/adr/0018](adr/0018-multi-column-layout.md)）。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
版面の検査は [G07001](#g07001) の節に書いた順に行い、最初に当てはまったもの一つだけを報告する。

- メッセージ: `縦組みの版面には傍注の領域を設けられません`、`段組みの版面には傍注の領域を設けられません`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)、[golem-driver ADR 0011](golem-driver/adr/0011-sidenote-font.md)、[docs/adr/0018](adr/0018-multi-column-layout.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 縦組みの版面に傍注の領域を設けた。
- `[page.grid]` の `columns` が 2 以上の版面に傍注の領域を設けた。

### 直し方

`[sidenotes]` を消すか、横組みで一段の版面にする。

## G07158

脚注の区切り線の length が行長を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

`[notes.rule]` の `length` が、行長（段組みでは段の行長）より長い（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
版面の検査は [G07001](#g07001) の節に書いた順に行い、最初に当てはまったもの一つだけを報告する。

- メッセージ: `脚注の区切り線の length が行長を超えます`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

脚注の区切り線（`[notes.rule]`）の `length` が、一行の長さ（段組みでは一段の行長）より長い。

### 直し方

区切り線の `length` を行長以下にする。

## G07159

罫線が仕上がりの線か段間の半分を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

段落スタイル（名前の順）と見出し（階層の順）の罫線が、仕上がりの線を超えるか、段組みの版面で段間の半分を超える（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)、[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。
行の方向では、`start-indent`、`end-indent`、`length` で段の外に出る量を、左右（縦組みでは天地）の余白と比べる。
行に直交する方向では、`keep-in-column = false` の罫線の内側の間隔と太さを、天地（縦組みでは左右）の余白と比べる。
余白は奇数ページと偶数ページの狭いほうである。
段間の半分と比べるのは行の方向だけで、行に直交する方向の罫線は段間と比べない（[golem-driver ADR 0040](golem-driver/adr/0040-rules-outside-column-only-at-type-area-edge.md)）。
PDF をターゲットに含むときは、ビルドと `golem check` の両方で、レイアウトの前に報告する。
PDF を書かない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
版面の検査は [G07001](#g07001) の節に書いた順に行い、最初に当てはまったもの一つだけを報告する。

- メッセージ: `段落スタイル <名前> の罫線が仕上がりの線を超えます`、`段落スタイル <名前> の罫線が段間の半分を超えます`、`見出し <階層> の罫線が仕上がりの線を超えます`、`見出し <階層> の罫線が段間の半分を超えます`
- 段階とモジュール: レイアウト（golem-layout-spec の `Golem.LayoutSpec`、golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)、[golem-driver ADR 0040](golem-driver/adr/0040-rules-outside-column-only-at-type-area-edge.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 段落スタイルか見出しの罫線を、`start-indent`、`end-indent`、`length` で、余白の幅か段間の半分を超えて段の外に出した。
- 段落スタイルか見出しの罫線を、`keep-in-column = false` で、天地（縦組みでは左右）の余白を超えて段の外に出した。

### 直し方

段落と見出しの罫線は、段の外に出す量を余白の幅と段間の半分以下にする。

## G07160

@need-lines が段の行数を超えます

- 重大度: 警告
- 状態: 使用中

### 意味

PDF の改ページで、`@need-lines` が求めた行数が、段の行の格子の数を超える（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
段の格子の数として扱い、今の段が空でなければ次の段から続けた。
可視の区切りと後続ブロックの間に書いた `@need-lines` は、区切りから数えた行と求めた行数の和が段の行の格子の数を超えると守れない。
このときは、区切りと後続ブロックの最初の部分を同じ段に置き、`@need-lines` は何も送らない（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。
自由な配置では、`@need-lines` の行数を版面の行送りで長さへ直し、段の長さと比べる。
指定が守れなくても PDF は組める。
位置は、その `@need-lines` である。

- メッセージ: `@need-lines <N> は段の行数 <M> を超えます`（自由な配置では `@need-lines <N> の長さ <要求長>pt は段の長さ <段長>pt を超えます`）、`区切りからの <K> 行と合わせると、@need-lines <N> は段の行数 <M> を超えます`（`<K>` は、区切りの連続と後ろのアキのうち `@need-lines` より前にある行の数）
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-layout の `Golem.Layout.Paginate`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)、[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- `@need-lines` に、段の行数より大きい数を書いた。
- 区切りの後に書いた `@need-lines` が、区切りの行と合わせて段に入らない。

### 直し方

`@need-lines` の行数を段の行数以下にするか、指定を消す。

## G07161

@page-lines の増減を切り詰めました

- 重大度: 警告
- 状態: 使用中

### 意味

PDF の改ページで、`@page-lines` の増減の結果の行数が、裁ち落としを除いたページの内側に収まる行数を超えるか、その段にすでに置いた行の数より少ない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
収まる数に切り詰めた。
自由な配置では、増減を版面の行送り単位で行い、すでに配置した本文と脚注を収める範囲へ切り詰める。
指定が守れなくても PDF は組める。
位置は、その `@page-lines` である。

- メッセージ: `<理由>@page-lines の増減を <K> 行に切り詰めました`。`<理由>` は、切り詰めた理由で、`段に余りがないため、`（ページの内側にそれ以上の行が入らない）、`段にすでに行を置いているため、`（置いた行より少なくできない）、`段には少なくとも 1 行を残すため、` のどれかである
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`、golem-layout の `Golem.Layout.Paginate`）
- ADR: [docs/adr/0030](adr/0030-manual-page-break-control.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

版面の下の余白が狭いページで `@page-lines +1` を書いた。

### 直し方

組んだ PDF を見て、`@page-lines` の量を直すか、指定を消す。

## G07162

コードブロックの一行が一ページに収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF のコードブロックについて、コードの一行と上下の `padding` が一ページの行数に収まらない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`[code]` の `continued` を書いた本では、コードの一行、続きの表示の行、上下の `padding` が一ページに収まらない場合も、この誤りとする（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。
自由な配置では、先頭に必要なコードの行、キャプション、続きの表示、上下の `padding` を含む最小部分を、版面の行送りで長さに直して段と比べる（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
行長の不足は [G07043](#g07043) である。
行長が足りず、一行も一ページに収まらないコードブロックは、[G07043](#g07043) だけを報告する。
レイアウトで報告し、位置はコードブロックの始まりである。
PDF を書かない。

- メッセージ: `コードブロックの一行が一ページに収まりません`。自由な配置の実寸検査では `コードの最小部分が段に収まりません`
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)、[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)

### 主な原因

- 版面の行数が少なく、コードの文字の大きさと `padding` が大きい。
- 段落スタイル `code` の `line-pitch` が段より長い。

### 直し方

`padding` か `size` か `line-pitch` を小さくするか、版面の行数を増やす。

## G07163

表の結合したセルが、またがる列の幅に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の表で、二つ以上の列にまたがる結合したセルの領域の最小の幅が、領域の幅（領域の列の幅と、そのあいだの列の間隔の和）より広く、領域の列がどれも `@column-widths` で幅を指定した列である（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
`auto` の列を持つ領域では、差をその列に足して組むので、このコードは出ない。
領域ごとに出し、表を組まない。
位置は表である。

- メッセージ: `表の結合したセルが、またがる列の幅に収まりません（<行> 行目の <列> 列目から）`。行と列は領域の起点のセルのものである。行は表を書いた順に、[G07042](#g07042) と同じ数え方で数える（[root ADR 0637](adr/0637-number-table-rows-in-diagnostics-as-written.md)）。見出しの行の中の領域の行は 1 である
- 段階とモジュール: レイアウト（golem-typeset の `Golem.Typeset`）
- ADR: [root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)、[root ADR 0637](adr/0637-number-table-rows-in-diagnostics-as-written.md)

### 主な原因

- `@column-widths` で指定した列の幅が、結合したセルの中の改行できない語より狭い。

### 直し方

領域の列のどれかを `auto` にするか、指定した幅を広げる。
結合したセルの文に、改行できる位置を作ってもよい。

## G07165

黒塗りのブロックの寸法が段に収まりません

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の本体を隠す矩形の幅が段より広いか、組版で用いる寸法が正にならない。

- メッセージ: `黒塗りの幅は段の幅以内の正の寸法で指定します`
- 段階とモジュール: 組版（golem-typeset）
- ADR: [root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)

### 主な原因

- `width` に段の幅より大きい長さを指定した。
- 指定した寸法が、組版の単位で正の値にならない。

### 直し方

その段に収まる長さを指定するか、既定の段の幅を使うために `width` を省く。

## G07166

PDF のページ座標で指定した範囲を隠せません

- 重大度: エラー
- 状態: 使用中

### 意味

ページや矩形が仕上がり範囲に収まらない。
描画項目の範囲を確定できないか、対象と同じリソースをほかの配置でも使う場合にも出す。

- メッセージ: 検査で確かめられなかった理由と、PDF を更新しないことを示す
- 段階とモジュール: 組版（golem-typeset）
- ADR: [root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)

### 主な原因

- 指定したページが文書にないか、矩形が仕上がり範囲からはみ出す。
- 矩形にかかる描画項目の範囲を確定できない。
- 隠す対象のリソースを、ほかの配置でも使っている。

### 直し方

ページ番号と矩形を確認する。
リソースを共有している場合は、そのリソースの全配置を隠すか、原稿の範囲として隠す。

## G07167

一塊のインラインか文字で描いた絵が置く場所に収まりません

- 重大度: 警告
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、次のどちらかが起きた。

- 一塊のインライン（`Unit`、`extensions/kaomoji.emet` の `kaomoji` が返すもの）が、行の先頭に置いても行に収まらない。塊は分けずに、行からはみ出させて組む。はみ出しを測る位置（行の箱を行頭から見て、終わりが行長を超える最初の箱）が塊の箱なら、[G07105](#g07105) の代わりにこのコードを出す。量、事実、描いたページごとに出すことは G07105 と同じである。
- 文字で描いた絵（`TextArt`、`extensions/aa.emet` の `aa` が返すもの）を置く場所に収めるための倍率が、絵の `min-scale` より小さい。絵ははみ出させずに、その倍率まで縮めて組む。倍率が `min-scale` 以上なら、縮めても何も出さない（図版の [G07039](#g07039) も出さない）。

- メッセージ: `一塊のインラインが行の先頭でも収まらないので、行からはみ出させました。<G07105 のメッセージ>`、`文字で描いた絵を置く場所に収めるため、min-scale より小さい <百分率>% に縮めました`
- 段階とモジュール: レイアウト（golem-typeset）
- ADR: [root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)

### 主な原因

- 行長より長い顔文字を `kaomoji` で組んだ。
- 段の幅か高さに比べて、大きな AA を `aa` で組んだ。

### 直し方

顔文字を短くするか、小さい文字の大きさの文字スタイルで囲む。
AA は、置く場所に収まる大きさにするか、`min-scale` を小さくする。

## G07168

画面用 PDF では特色と加工版を代替色で表示する

- 重大度: お知らせ
- 状態: 使用中

### 意味

画面用 PDF に、宣言した版の代替色を使う。

- メッセージ: `画面用 PDF では、特色と加工版を代替色で表示します`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0660](adr/0660-print-plate-contract.md)

### 主な原因

`style.toml` に `[[plate]]` を宣言したプロジェクトで画面用 PDF を出力した。

### 直し方

色材と加工指示には、印刷用 PDF の隣にある `plates.json` を使う。

## G08001

フォントを読まずに PDF を作ろうとしました

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
フォントを読まないテストのための設定で PDF を作ろうとしたときに出したが、その設定を消したので、このコードは出なくなった（[docs/adr/0503](adr/0503-retire-g08001-and-the-font-provider-for-tests.md)）。

- メッセージ: `フォントを読まない設定（noFontProvider）では PDF を出力できません`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)、[docs/adr/0503](adr/0503-retire-g08001-and-the-font-provider-for-tests.md)（廃止した）

### 直し方

利用者が直すことはない。
`golem` のコマンドでこのコードが出たら、Golem の誤りとして報告する。

## G08002

PDF のフォントのファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF が使う役割のフォントのファイルがない。
パスがプロジェクトの外を指すときは、このコードではなく [G03279](#g03279) である。
PDF を書かない。
`golem check` も報告する。
LSP は出さない。
位置は `style.toml` の先頭である。
本文のフォントの設定がない場合は [G08007](#g08007) である。

- メッセージ: `フォントのファイルがありません: <パス>`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset.FontProvider`）
- ADR: [golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)（ターゲットごとの検査を定めた）、[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)（本文のフォントの設定の欠けを G08007 に分けた。[golem-cli ADR 0003](golem-cli/adr/0003-new-project-page-and-fonts.md) も触れる）

### 主な原因

- `style.toml` の `[fonts]` のパスの綴りを誤ったか、ファイルを置いていない。
- `golem new --no-fonts` で作ったプロジェクトに、まだフォントを置いていない。

### 直し方

`style.toml` の `[fonts]` のパスを直すか、指すファイルを置く。

## G08003

フォントを読み込めません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF が使う役割のフォントのファイルを、OpenType（TrueType の輪郭か CFF の輪郭）のフォントとして開けない。
読み込めないファイルをすべて、パスごとに一つずつ報告する。
PDF を書かない。
位置は `style.toml` の先頭である。

- メッセージ: `フォントを読み込めません: <パス>`。パスは `style.toml` に書いたとおりである。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)

### 主な原因

- フォントのファイルが壊れている。
- OpenType として読めない、対応しない形式である。
- 輪郭の表（`CFF ` も `glyf` も）がない。

### 直し方

別のファイルを指す。

## G08004

ライセンスが埋め込みを禁じているフォントです

- 重大度: エラー
- 状態: 使用中

### 意味

フォントの OS/2 の `fsType` が、PDF への埋め込みを禁じている。
OpenType の仕様に従い、次のどれかに当てはまれば埋め込まない。
ビット 1（`0x0002`、制限付きのライセンス）が立ち、ビット 2（`0x0004`）とビット 3（`0x0008`）が立っていない。
ビット 8（`0x0100`、サブセット化の禁止）が立っている。
Golem はサブセットしか埋め込まないためである。
ビット 9（`0x0200`、ビットマップの埋め込みだけを許す）が立っている。
読み込めないファイルをすべて、パスごとに一つずつ報告する。
PDF を書かない。
位置は `style.toml` の先頭である。

- メッセージ: `ライセンスが埋め込みを禁じているフォントです（fsType <値>）: <パス>`。値は `0x0102` のように `0x` と 4 桁の大文字の 16 進数で書く。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)（[golem-font ADR 0001](golem-font/adr/0001-shaping-and-metrics.md) がエラーにすると定めた）

### 主な原因

- フォントの OS/2 の `fsType` が、PDF への埋め込みかサブセット化を禁じている。

### 直し方

埋め込みとサブセット化を許すフォントに替える。

## G08005

PostScript 名が同じ異なるフォントがあります

- 重大度: エラー
- 状態: 使用中

### 意味

バイト列の異なる二つのフォントのファイルが、同じ PostScript 名を持つ。
[G08003](#g08003) と [G08004](#g08004) がないときだけ検査する。
位置は `style.toml` の先頭である。

- メッセージ: `PostScript 名が同じ異なるフォントがあります: <名前>（<パス>、<パス>）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`）
- ADR: [golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)（位置は [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）

### 主な原因

- 同じフォントの別のバージョンを混ぜている。

### 直し方

どちらか一方のファイルにそろえる。

## G08006

出力インテントの ICC プロファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF を作るときに、`[color]` の `intent` が指す ICC プロファイルのファイルがない。
パスがプロジェクトの外を指すときは、このコードではなく [G03279](#g03279) である。
PDF を書かない。
LSP は出さない。

- メッセージ: `出力インテントの ICC プロファイルがありません: <パス>`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)

### 主な原因

- `[color]` の `intent` のパスの綴りを誤ったか、ファイルを置いていない。

### 直し方

ICC プロファイルのファイルを置くか、パスを直す。

## G08007

PDF の本文のフォントの設定がありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF をターゲットに含むのに、`style.toml` の `[fonts]` に役割が一つもないか、本文の役割に `ja` も `latin` もない。
本文の役割は `body` で、`[fonts]` に `body` がなければ名前の順で最初の役割である。
`golem check` も報告し、PDF のレイアウトに進まない。
LSP は出さない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `style.toml に本文のフォントがありません。[fonts.body] を書いてください`、`[fonts.<役割>] にフォントのファイルがありません`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)

### 主な原因

- `style.toml` に `[fonts.body]` を書いていない。
- 本文の役割に `features` だけを書き、`ja` と `latin` を書いていない。

### 直し方

`style.toml` に `[fonts.body]` を書き、`ja` か `latin` にフォントのファイルのパスを書く。

## G08008

コードの書体の役割がありません

- 重大度: お知らせ
- 状態: 使用中

### 意味

本にコードブロックかコードの文字スタイル（`code` と、`based-on` で `code` に行き着く文字スタイル）の文字があるのに、`style.toml` に `[fonts.code]` がない。
PDF はコードを本文の役割で組む。
一回のビルドで一つだけ出し、PDF は書く。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
`code` の段落スタイルか文字スタイルの `font` を別の役割に変え、その役割が `[fonts]` にない場合は [G03008](#g03008) である。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

必要な条件が評価前に確定する場合は、本の静的な検査で報告する（[root ADR 0546](adr/0546-check-book-wide-conditions-before-evaluation.md)）。

- メッセージ: `コードの書体の役割 code がないので、本文の書体で組みます`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)

### 主な原因

- `style.toml` に、コード用の書体の役割 `[fonts.code]` を書いていない。`golem new` の雛形は書かない。

### 直し方

`style.toml` に `[fonts.code]` を書き、等幅の書体のファイルを `latin`（和文も載せるなら `ja`）に書く。
本文の書体で組んでよければ、そのままでよい。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G08008"` を加えると、このお知らせを出さなくなる。

## G08009

圏点の字が書体にありません

- 重大度: エラー
- 状態: 使用中

### 意味

圏点を付けた字の役割の和文の書体に、圏点の形の字（`sesame` なら U+FE45 の `﹅`）がない。
書体にない字は `.notdef` の箱で描かれるので、PDF を書く前に止める。
役割と形の組ごとに一つだけ出す。
PDF を書かない。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `役割 <役割> の和文の書体に圏点の形 <形> の字（U+<符号位置>）がありません`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`）
- ADR: [golem-driver ADR 0019](golem-driver/adr/0019-pdf-kenten-shapes.md)

### 主な原因

- 和文の役割に、圏点の字を持たない書体（欧文の書体など）を指定した。
- `[kenten ...]` の `shape` か `style.toml` の `[composition]` の `kenten` に、書体にない形を書いた。

### 直し方

`shape`（または `[composition]` の `kenten`）を、書体にある形に替える。
あるいは、圏点の字を持つ書体を、その役割の `ja` に指定する。
## G08010

図版を PDF に置けません

- 重大度: エラー
- 状態: 使用中

### 意味

`@figure` の画像のファイルはあるが、PDF に置ける形で読めない。
PNG と JPEG の図版は画像として読めないとき、PDF の図版は Golem が取り込めないときに出す。
PNG の tRNS のチャンクが PNG の仕様に反するときも、画像として読めないものとして出す（[golem-pdf ADR 0014](golem-pdf/adr/0014-png-trns-transparency.md)）。
理由は次のとおりである。

- tRNS が二つ以上ある：`PNG に tRNS が二つ以上あります`
- 色の種類 4 か 6（アルファのチャンネルを持つ PNG）に tRNS がある：`アルファのある PNG に tRNS があります`
- パレットの PNG の tRNS が、パレットの色の数より長い：`PNG の tRNS がパレットより長いです`
- グレーの PNG の tRNS が 2 バイトでない、RGB の PNG の tRNS が 6 バイトでない：`PNG の tRNS の長さが色の種類に合いません`

tRNS を持つ PNG の画素の数（幅 × 高さ）が 2^29 を超えるときは、理由を `tRNS を持つ PNG の画素が多すぎます` として出す。
透過を表すアルファの面が画素ごとに 1 バイトを使うためで、フィルタの前の画素のデータの上限（`PNG の画像が大きすぎます`）とは別の上限である。
SVG の図版は、XML として読めないとき、UTF-8 でないとき、内部サブセットを持つ `DOCTYPE` があるときに出す（[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)）。
大きさのない SVG と、大きさの数が範囲の外の SVG は [G08137](#g08137) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
SVG の範囲の外のものは [G08011](#g08011) である。
読めない画像、インターレースの PNG、読めない SVG は、図版の色の変換（`[figures].color`）を決めていても、PDF、HTML、EPUB のどれでもこのコードとする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
大きさのない SVG と Golem が扱わない要素を持つ SVG も、色の変換によらず、それぞれ [G08137](#g08137) と [G08011](#g08011) である。
marker の誤り（[G08016](#g08016)、[G08017](#g08017)、[G08101](#g08101)）も、色の変換によらない。
色の変換を決めているときは、色の変換で出すどのエラー（G08010、G08011、G08137、G08014、G08016、G08017、G08101）でも、[G08113](#g08113) と同じく、その図版を使う PDF、HTML、EPUB の出力を作らず、すでにある出力を削除する（[root ADR 0406](adr/0406-limit-jpeg-figure-color-decoding.md)、[root ADR 0407](adr/0407-reject-svg-figures-that-cannot-be-recolored.md)）。
PDF の図版を取り込めないのは、次のどれかの場合である。
暗号化された PDF は [G08105](#g08105)、指定したページがない PDF は [G08106](#g08106) で報告する。
扱わない圧縮、埋め込んでいないフォント、特色、RGB のインライン画像、レイヤー、1 でない `UserUnit` を使う PDF は、Golem が取り込まない機能を使う PDF として [G08123](#g08123) で報告する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- 相互参照などが壊れている。
- 展開した大きさの合計が 256 MiB を超える。理由は `PDF として読めません（展開した大きさが上限を超えました）` である。
- ページの木で、一つのノードを二度指している（同じ `Page` を二つの `Kids` から指すなど）。理由は `PDF として読めません（ページの木）` である。
- 相互参照の項目の数が、すべての改訂を合わせて 8,388,607 を超える。理由は `PDF として読めません（相互参照）` である。
- Flate の予測子の `Colors`、`BitsPerComponent`、`Columns` が範囲の外にある。理由は `PDF として読めません（予測子）` である。

最後の四つは、取り込みのリソースの上限である（[docs/adr/0040](adr/0040-pdf-import-resource-limits.md)）。
ページの `Contents` をつないだ内容が 256 MiB を超える場合は、このコードではなく [G08015](#g08015) である。
ページが二度以上名指すストリームの番号が 2147483647 を超える場合も、このコードではなく [G08020](#g08020) である。
壊れている PDF の理由は `PDF として読めません（<箇所>）` の形であり、`ページの木` と `相互参照` の箇所は、上限を超えた場合とそのほかの壊れ方で同じ文言になる。
上限の値と数え方は [golem-pdf の仕様書](golem-pdf/specifications.md) にある。

`@figure` ごとに一つ出し、PDF を書かない。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出す。
HTML と EPUB を組むときは、写す SVG が XML として読めないとき、UTF-8 でないとき、内部サブセットを持つ `DOCTYPE` があるときにも出し、HTML と EPUB を書かない。
同じファイルを PDF に組んだときと同じコードにするためである（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
プレーンテキストでは出さない。
位置は、その `@figure` のブロックである。

- メッセージ: `図版を PDF に置けません: <パス>（<理由>）`。HTML と EPUB の読めない SVG は `SVG の図版を読めません: <パス>（<理由>）`、HTML と EPUB の色の変換で読めない図版は `図版を読めません: <パス>（<理由>）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset`、golem-pdf の `Golem.Pdf.Image` と `Golem.Pdf.Import`、golem-svg の `Golem.Svg`、golem-driver の `Golem.Driver`）
- ADR: [golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[docs/adr/0040](adr/0040-pdf-import-resource-limits.md)、[golem-pdf ADR 0014](golem-pdf/adr/0014-png-trns-transparency.md)（PNG の tRNS）、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（取り込まない機能の PDF を G08123 に、大きさの誤った SVG を G08137 に、HTML と EPUB の読めない SVG をこのコードに移した）

### 主な原因

- 画像のファイルが壊れている。
- インターレースの PNG を使った。
- PNG の tRNS のチャンクが壊れている（二つある、アルファのある PNG に付いている、長さが合わない）か、tRNS を持つ PNG の画素が多すぎる。
- 拡張子と中身の形式が食い違っている（中身が PDF の `.png` など）。
- PDF の図版が仕様に反している（ページの木の重なりなど）か、展開すると大きすぎる。

### 直し方

理由に合わせて図版を書き出し直す。
PNG はインターレースを外して書き出す。
tRNS が理由なら、画像を編集するツールで PNG を書き出し直す。
透過を残すなら、アルファのチャンネルを持つ PNG にしてもよい。
画素が多すぎるなら、画像を小さくするか、アルファのチャンネルを持つ PNG に書き出す。
ページの木や相互参照が理由なら、PDF を作り直す道具で書き出し直す。
展開した大きさが理由なら、図版を必要なページだけの PDF に分けて書き出す。

## G08011

SVG の図版に扱えないものがあります

- 重大度: エラー
- 状態: 使用中

### 意味

SVG の図版に、Golem が PDF に描ける範囲の外の要素、属性、プロパティの値がある。
範囲は [golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md) の表のとおりで、パス、基本の図形、変換、塗りと線、マーカーなどである。
輪郭にしていない文字（`text`、`tspan`、`textPath` の要素と `@font-face`）も範囲の外である。
絶対値が 10^9 を超える数と、0 でなく絶対値が 10^-9 より小さい数も範囲の外であり、その属性かプロパティの名前に `（読めない数）` を添える（[docs/adr/0041](adr/0041-svg-marker-and-number-limits.md)、[docs/adr/0083](adr/0083-svg-number-lower-limit.md)）。
`marker` の循環は [G08016](#g08016)、深すぎる `marker` の入れ子は [G08017](#g08017)、`marker` が描く区間の延べ数の超過は [G08101](#g08101) であり、このコードには入れない。
範囲の外のものを黙って無視せず、文書の順にすべて集め、最初のものの名前と位置（SVG のファイルの中の行と桁）を書き、残りの件数を添える。
最初のものが文字なら、輪郭にして書き出すよう案内する。
`@figure` ごとに一つ出し、PDF を書かない。
同じ `@figure` に G08016、G08017、G08101 も当たれば、このコードの後に続けて出す（[docs/adr/0084](adr/0084-svg-marker-drawn-segment-limit.md)）。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出す。
HTML と EPUB は、図版の色の変換（`[figures].color`）を決めたときだけ SVG を読んで色を変えるので、そのときだけこのコードを出す（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
色を決めなければ、HTML と EPUB は SVG を PDF の部分集合では検査せず、動的なコンテンツを [G08014](#g08014) で、読めない SVG を [G08010](#g08010) で検査する。
プレーンテキストでは出さない。
位置は、その `@figure` のブロックである。

- メッセージ: `SVG の図版に扱えないものがあります: <パス>:<行>:<桁>（<名前>）ほか <n> 件`。文字なら `（<名前>: 文字は輪郭にして書き出してください）`。ほかになければ `ほか <n> 件` を書かない。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset` と `Golem.Typeset.Svg`、golem-svg の `Golem.Svg`）
- ADR: [golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)、[docs/adr/0041](adr/0041-svg-marker-and-number-limits.md)（読めない数）、[docs/adr/0054](adr/0054-svg-marker-cycle-and-depth-codes.md)（`marker` の循環と入れ子を G08016 と G08017 に分けた）、[docs/adr/0083](adr/0083-svg-number-lower-limit.md)（小さすぎる読めない数）

### 主な原因

- 文字を輪郭にせずに書き出した。
- グラデーション、`use`、クリップ、フィルター、1 でない不透明度などを使った。
- 子孫の結合子などの、扱わない CSS のセレクターを使った。
- 地図のタイルなどの、大きな座標を使う図を書き出した。
- 浮動小数点数の誤差（`6.123233995736766e-17` など）を、座標や行列の値として書き出した。

### 直し方

図の作成ツールで、文字を輪郭（アウトライン）にして書き出す。
範囲の外の機能は、ツールの側で範囲の中に収めて書き出し直す。
読めない数は、座標を縮めて書き出し直す。
小さすぎる読めない数は、座標と行列の値を丸めて書き出し直す。
SVG で収まらない図は、PDF で書き出して PDF の図版として置く。

## G08013

出力先がシンボリックリンクです

- 重大度: エラー
- 状態: 使用中

### 意味

`build`、または出力するターゲットのディレクトリ（`build/html`、`build/epub`、`build/text`、`build/pdf`）が、シンボリックリンクである。
`golem build` は出力の前にこれらのディレクトリを消すので、リンクの先のファイルを消さないように、どのターゲットも消さず、書かずに止める。
該当するパスごとに一つ出す。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `出力先がシンボリックリンクです: <パス>`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [docs/adr/0035](adr/0035-security-hardening.md)、[ADR 0329](adr/0329-output-path-file-diagnostic.md)

### 主な原因

- 原稿のリポジトリに、`build` という名前のシンボリックリンクが置かれている。
- `build` を別のディスクに向けるために、シンボリックリンクにした。

### 直し方

リンクの先を確かめてから、`build` のリンク（またはファイル）を消す。
出力を別の場所に置きたいときは、リンクにせず、ディレクトリをマウントする。

## G08014

SVG の図版に、HTML と EPUB に写せない動的なコンテンツがあります

- 重大度: エラー
- 状態: 使用中

### 意味

HTML と EPUB に写す SVG のファイルに、ブラウザーが SVG を文書として開いたときに動かすか読むもの（動的なコンテンツ）がある。
写す SVG は、`@figure` の図版か `web` のうち、拡張子が `.svg` のものと、プラグインが作った SVG の図版（[docs/adr/0123](adr/0123-figures-from-plugins.md)）である。
HTML と EPUB は SVG をそのまま写すので、読者が SVG を直接開けば、そのスクリプトが動く。
拒むのは、`script` の要素、`foreignObject`、`iframe`、`embed`、`object`、`handler`、`listener` の要素、名前空間が XHTML の要素、名前が `on` で始まる属性、`#` で始まらない `href` と `xlink:href`、`href` かイベントの属性を書き換える `set` と `animate`（`attributeName` の接頭辞を問わない）、CSS の `@import` と `#` で始まらない `url()` と `image-set()`、対象が `xml-stylesheet` の処理命令である。
CSS は、`style` の要素の中身と、すべての属性の値（`fill`、`filter` などの表現の属性や、`set` の `to` を含む）から探す（[docs/adr/0158](adr/0158-svg-external-references-beyond-href.md)）。
XML として読めない SVG、UTF-8 でない SVG、内部サブセットを持つ `DOCTYPE` を持つ SVG は、このコードではなく [G08010](#g08010) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
見つかったものを文書の順に集め、最初のものの名前と位置（SVG のファイルの中の行と桁）を書き、残りの件数を添える。
`@figure` ごとに一つ出し、HTML と EPUB を書かない。
PDF とプレーンテキストは書く。
dev と prod の両方でエラーである。
HTML か EPUB を組むとき（`golem build`）にだけ出す。
位置は、その `@figure` のブロックである。

- メッセージ: `SVG の図版に、HTML と EPUB に写せない動的なコンテンツがあります: <パス>:<行>:<桁>（<名前>）ほか <n> 件`。`<名前>` は要素の名前、属性の名前、`url()`、`@import`、`image-set()`、`xml-stylesheet` のどれかである。ほかになければ `ほか <n> 件` を書かない。
- 段階とモジュール: 出力（golem-driver の `Golem.Driver` と `Golem.Driver.Svg`、golem-svg の `Golem.Svg.Active`）
- ADR: [docs/adr/0039](adr/0039-svg-active-content-in-html-and-epub.md)、[docs/adr/0057](adr/0057-g0814-says-dynamic-content.md)（文言）、[docs/adr/0158](adr/0158-svg-external-references-beyond-href.md)（属性の値の CSS、処理命令、XHTML の要素）、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（読めない SVG を G08010 に移した）

### 主な原因

- Web 用に作ったインタラクティブな SVG を、図版にした。
- 図の作成ツールが、外部の画像やフォントへの参照を書き出した。
- 他人から受け取った原稿のリポジトリに、スクリプトを持つ SVG が置かれている。

### 直し方

図の作成ツールで、スクリプト、イベント、外部への参照を使わずに書き出し直す。
外部の画像を参照する図は、画像を埋め込むか、`web` に PNG を置く。
他人から受け取った SVG でこのコードが出たら、中身を確かめてから使う。

## G08015

図版の PDF のページの内容をつなぐと 256 MiB を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の図版のページの `Contents` の配列のストリームを改行でつないだ内容が、256 MiB（2^28 バイト）を超える。
Golem は、同じストリームを何度も名指しするページでも、そのストリームを出力に一度だけ書き、名指しの位置から呼ぶ。
ただし、そのストリームが `q` と `Q` の外でグラフィックスの状態やテキストの状態を変える場合や、ストリームの境目で演算子の被演算子やテキストオブジェクトがまたがる場合は、呼び出しに置き換えると描画が変わるので、ストリームをつないで写す。
つないだ内容は名指しの回数に比例して大きくなるので、上限を設けている。
つないだ内容の長さには、隣り合うストリームのあいだの改行を 1 バイトずつ数える（[Golem ADR 0359](adr/0359-imported-content-separators.md)）。
展開の合計の上限（G08010）とは別の上限であり、二つのストリームの展開の合計がちょうど 256 MiB のページも、つなぐと 256 MiB と 1 バイトになるので、このコードになる。
展開の合計が上限を超えれば、ページのリソースの展開で超える場合も、つないだ内容の長さにかかわらず G08010 である。
呼び出しに置き換えたページでも、外側の内容（呼び出しの `/GolemC<番号> Do` の行、呼び出しにしないストリーム、あいだの改行）をつないだ長さが 256 MiB を超えれば、このコードである（[root ADR 0409](adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)）。
`@figure` ごとに一つ出し、PDF を書かない。
PDF を組むとき（`golem build` の PDF と `golem preflight`）にだけ出し、dev と prod の両方でエラーである。
位置は、その `@figure` のブロックである。

- メッセージ: `図版の PDF のページの内容をつなぐと 256 MiB を超えます: <パス>`
- 段階とモジュール: 出力（golem-pdf の `Golem.Pdf.Import`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0051](adr/0051-reuse-repeated-pdf-content-streams.md)、[Golem ADR 0359](adr/0359-imported-content-separators.md)、[root ADR 0409](adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)

### 主な原因

- 同じ内容のストリームを何度も名指しし、そのストリームが最上位で色や線の太さなどの状態を変えている PDF を、図版にした。
- `Contents` が二つ以上のストリームで、展開の合計がちょうど 256 MiB か、それに近い PDF を、図版にした。
- 同じストリームを何度も名指しし、ほかのストリームの展開がちょうど 256 MiB か、それに近い PDF を、図版にした。

### 直し方

図版を作ったツールで PDF を書き出し直すか、図版を SVG か PNG にする。

## G08016

SVG の図版の marker が循環しています

- 重大度: エラー
- 状態: 使用中

### 意味

SVG の図版の `marker` が、自分自身を、ほかの `marker` を経てでも置く。
循環する `marker` は描き終わらない図なので、Golem の範囲によらず描かない。
判定は `marker` の参照のグラフで行い、図の本体から届く `marker` のあいだの参照のうち、両端が同じ強連結成分にあるもの（自分自身への参照を含む）を循環の参照とする（[docs/adr/0054](adr/0054-svg-marker-cycle-and-depth-codes.md)）。
循環の中の参照をすべて数える。
図の本体が置かない `marker` は数えない。
循環の参照を文書の順に集め、最初のものの位置（参照を持つ図形の、SVG のファイルの中の行と桁）と置く `marker` の id を書き、残りの件数を添える。
`@figure` ごとに一つ出し、PDF を書かない。
同じ `@figure` に [G08011](#g08011) も当たれば、その後に、[G08017](#g08017) か [G08101](#g08101) も当たれば、その前に出す。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出す。
HTML と EPUB では、図版の色の変換（`[figures].color`）を決めて SVG を読むときだけ出し、HTML と EPUB を書かない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は、その `@figure` のブロックである。

- メッセージ: `SVG の図版の marker が循環しています: <パス>:<行>:<桁>（<id>）ほか <n> 件`。ほかになければ `ほか <n> 件` を書かない。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset` と `Golem.Typeset.Svg`、golem-svg の `Golem.Svg`）
- ADR: [docs/adr/0054](adr/0054-svg-marker-cycle-and-depth-codes.md)

### 主な原因

- `marker` が自分自身を参照する SVG を生成した。
- 二つ以上の `marker` が互いを置く SVG を生成した。

### 直し方

循環の中の参照を一つ切る。

## G08017

SVG の図版の marker の入れ子が 9 段を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

SVG の図版の `marker` の中の `marker` が、9 段を超えて入れ子になる。
図が置く `marker` を 1 段目とし、描く手間を限るために 9 段まで描く。
`marker` の深さは、循環の参照を除いた、図の本体からの最も長い参照の列の長さとする（[docs/adr/0054](adr/0054-svg-marker-cycle-and-depth-codes.md)）。
深さ 9 以上の `marker` の中の参照を、すべて数える。
循環の参照でもある参照は、[G08016](#g08016) として数える。
参照を文書の順に集め、最初のものの位置（参照を持つ図形の、SVG のファイルの中の行と桁）と置く `marker` の id を書き、残りの件数を添える。
`@figure` ごとに一つ出し、PDF を書かない。
同じ `@figure` に [G08011](#g08011) か G08016 も当たれば、その後に、[G08101](#g08101) も当たれば、その前に出す。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出す。
HTML と EPUB では、図版の色の変換（`[figures].color`）を決めて SVG を読むときだけ出し、HTML と EPUB を書かない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は、その `@figure` のブロックである。

- メッセージ: `SVG の図版の marker の入れ子が 9 段を超えます: <パス>:<行>:<桁>（<id>）ほか <n> 件`。ほかになければ `ほか <n> 件` を書かない。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset` と `Golem.Typeset.Svg`、golem-svg の `Golem.Svg`）
- ADR: [docs/adr/0054](adr/0054-svg-marker-cycle-and-depth-codes.md)

### 主な原因

- `marker` を深く入れ子にした SVG を生成した。

### 直し方

`marker` の入れ子を 9 段までにする。

## G08018

フォントから CFF の表を取り出せません

- 重大度: エラー
- 状態: 使用中

### 意味

輪郭が CFF のフォントを PDF に埋め込むとき、埋め込むフォント（サブセット、作れなければ元のフォント）から `CFF ` の表を取り出せない。
Golem は CFF のフォントを、CFF の表だけを `FontFile3` に `/Subtype /CIDFontType0C` で埋め込む。
OpenType のままの埋め込み（`/Subtype /OpenType`）は、Chromium の PDF のビューアー（PDFium）が CID-keyed の CFF の和文を描かないので、代わりに使わない。
PDF を書かない。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出し、dev と prod の両方でエラーとする。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
フォントとして開けないファイル（輪郭の表がない、表の目録が壊れているなど）は、埋め込みより前に [G08003](#g08003) になる。
このエラーは、開けたフォントの埋め込みの処理（サブセットや表の取り出し）が `CFF ` の表を失ったとき、OpenType のまま黙って埋め込むのを防ぐ。

- メッセージ: `フォントから CFF の表を取り出せません: <パス>`。パスは `style.toml` に書いたとおりである。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、`Golem.Typeset`）
- ADR: [golem-pdf ADR 0011](golem-pdf/adr/0011-cff-fontfile3-subtype.md)、[golem-pdf ADR 0013](golem-pdf/adr/0013-renamed-cff-table-is-g08003.md)

### 主な原因

- プロジェクトのフォントからは通常は起きない。埋め込みの処理の不具合を防ぐためのエラーである。`CFF ` の表の目録を壊したフォントも、CFF のフォントを含むフォントのコレクション（`.ttc`）も、試したかぎりでは G08018 にならなかった（[golem-pdf ADR 0013](golem-pdf/adr/0013-renamed-cff-table-is-g08003.md)）。

### 直し方

Golem の不具合として報告する。
フォントの配布元から取り直したファイルで同じエラーが出るかを確かめると、報告の手がかりになる。

## G08019

CFF2 の輪郭のフォントは PDF に埋め込めません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF が使う役割のフォントが、CFF2 の輪郭（`CFF2` の表）を持つ。
CFF2 の輪郭は、可変の OpenType/CFF2 のフォントが使う。
PDF の埋め込みフォントの入れ物は CFF2 の輪郭を受けず、TrueType の入れ物に入れた PDF はビューアーで字が描かれない。
フォントのファイルごとに一つ出す。
PDF を書かない。
`golem build` の PDF、`golem check`、`golem preflight` が報告する。
HTML と EPUB はフォントのファイルをそのまま同梱し、ブラウザーと読書環境が CFF2 を描くので、出さない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。

- メッセージ: `CFF2 の輪郭のフォントは PDF に埋め込めません: <パス>。CFF か TrueType の輪郭のフォントを使ってください`。パスは `style.toml` に書いたとおりである。
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font`）
- ADR: [golem-font ADR 0003](golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)

### 主な原因

- 可変フォントの `.otf`（たとえば `SourceSerif4Variable-Roman.otf`）を、本の役割に指定した。

### 直し方

同じ書体の、CFF の輪郭の版（静的な `.otf`）か TrueType の輪郭の版（`.ttf`）を使う。
Source Serif 4 なら、`SourceSerif4-Regular.otf` か `SourceSerif4Variable-Roman.ttf` である。

## G08020

図版の PDF のページが二度以上名指すストリームのオブジェクトの番号が 2147483647 を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の図版のページの `Contents` の配列が二度以上名指すストリームのオブジェクトの番号が、2147483647（2^31 − 1）を超える。
Golem は、そのようなストリームを出力に一度だけ書き、名指しの位置から呼ぶ（[G08015](#g08015) を見る）。
呼ぶ先の Form XObject を区別するキーは、ストリームの番号とページの番号から作り、2147483647 を超える番号ではキーが重なりうるので、取り込まない。
ISO 32000-1 の Annex C が定めるオブジェクトの番号の最大は 8,388,607 であり、ふつうのツールが書き出す PDF では起きない。
一度だけ名指すストリームと、呼び出しに置き換えられずにつなぐストリームは、番号によらず取り込む。
`@figure` ごとに一つ出し、PDF を書かない。
PDF を組むとき（`golem build` の PDF と `golem preflight`）にだけ出し、dev と prod の両方でエラーである。
位置は、その `@figure` のブロックである。

- メッセージ: `図版の PDF のページが二度以上名指すストリームのオブジェクトの番号が 2147483647 を超えます: <パス>（<番号>）`
- 段階とモジュール: 出力（golem-pdf の `Golem.Pdf.Import`、golem-typeset の `Golem.Typeset`）
- ADR: [docs/adr/0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)、[docs/adr/0247](adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)

### 主な原因

- オブジェクトの番号を 2147483647 より大きく付けるツールで書き出した PDF を、図版にした。

### 直し方

図版を作ったツールで PDF を書き出し直すか、図版を SVG か PNG にする。

## G08100

フォントにグリフのない文字があります

- 重大度: dev では警告、prod ではエラー
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、シェイピングの結果のグリフ番号が 0（.notdef）になった文字がある。
その文字は、PDF では空の箱（豆腐）などで表示される。
原稿の文字、番号の文字列、柱、ノンブル、目次と索引の文字列、ルビ、圏点のすべてを対象とする。
符号位置とフォントのファイルの組ごとに一つにまとめ、JSON の `facts` に `code-point`、`font`、`pdf-pages`、`count` を書く。
位置は、その文字を含む行のブロックの位置である。
dev では PDF を書き、終了コードを変えない。
prod ではエラーなので PDF を書かず（前のビルドの PDF も消す）、終了コードは 1 になる。
PDF/X-4 の出力（`style.toml` の `[color] intent` があるときの `pdf` のターゲット）では、dev でもエラーとし、PDF を書かない。
PDF/X-4 は、フォントに無い字を .notdef で描くことを許さないためである。
ほかのターゲットは書く。
HTML、EPUB、プレーンテキストのターゲットと、`golem check`、LSP では出さない。
`golem preflight` はビルドを prod で走らせるので、同じ文字を [G09002](#g09002) とともにエラーで出す。
プリフライトの設定の `glyph-missing` は、このコードに当たらない。

- メッセージ: `フォントにグリフのない文字です: U+<16 進数>「<文字>」（<フォントのパス>、PDF の <ページ> ページ目）`。結合文字と制御文字は「」の字を省く。ページは 10 ページまで並べ、残りを「ほか <n> ページ」とする
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-preflight の `Golem.Preflight`）
- ADR: [docs/adr/0081](adr/0081-missing-glyphs-warn-in-build.md)、[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)

### 主な原因

- 本文のフォントが、その文字（外字、絵文字、私用領域の文字など）を持っていない。
- 和文の文字を、欧文だけのフォントの役割で組んでいる。

### 直し方

その文字を持つフォントを `style.toml` の `[fonts]` の役割に書くか、原稿の文字を替える。

## G08101

SVG の図版の marker が描くパスの区間が 1000000 を超えます

- 重大度: エラー
- 状態: 使用中

### 意味

SVG の図版の `marker` が描くパスの区間の延べ数が、1,000,000 を超える。
区間は、図形とパスを変換した後のパスの区間（`MoveTo`、`LineTo`、`CurveTo`、`ClosePath`）の一つずつであり、円弧は変換した後の曲線の数で数える。
一つの `marker` の区間の数は、その中身の図形の区間の数と、中身が置く `marker` の区間の数を置く回数だけ足したものとする。
図版の延べ数は、図の本体が置く `marker` の区間の数を、置く回数だけ足したものとする（[docs/adr/0084](adr/0084-svg-marker-drawn-segment-limit.md)）。
図の本体が直接描く区間は数えない。
描かない参照（[G08016](#g08016) の循環の参照、[G08017](#g08017) の深すぎる参照、[G08011](#g08011) の範囲の外の要素の中の区間）も数えない。
1,000,000 ちょうどは描く。
入れ子の深さが 2 でも、置く回数が多ければこの上限に当たる。
`@figure` ごとに一つ出し、PDF を書かない。
同じ `@figure` に G08011、G08016、G08017 も当たれば、その後に出す。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出す。
HTML と EPUB は、ふだんは SVG を写すだけで `marker` を展開しないので出さず、図版の色の変換（`[figures].color`）を決めて SVG を読むときだけ出し、HTML と EPUB を書かない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
プレーンテキストでは出さない。
位置は、その `@figure` のブロックである。

- メッセージ: `SVG の図版の marker が描くパスの区間が 1000000 を超えます: <パス>（<n>）`。`<n>` は延べ数である。延べ数は図版の全体の数であり、一つの図形の位置に帰せないので、SVG のファイルの中の行と桁は書かない。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset` と `Golem.Typeset.Svg`、golem-svg の `Golem.Svg`）
- ADR: [docs/adr/0084](adr/0084-svg-marker-drawn-segment-limit.md)

### 主な原因

- 点の多い散布図の各点や、矢印の多い図の各線に、`marker` を置いた。
- `marker` の中身に、さらに多くの `marker` を置く SVG を生成した。

### 直し方

メッセージの延べ数を見て、`marker` を置く回数か中身の区間を減らす。
図の作成ツールで `marker` を図形に展開して書き出すか、PDF で書き出して PDF の図版として置く。
展開した図形は図の本体の区間になるので、数えない。

## G08102

図版の画像の出力のパスが、プラグインの画像を置くフォルダ images/golem-plugin と重なります

- 重大度: エラー
- 状態: 使用中

### 意味

原稿の `@figure` の図版で、HTML と EPUB に写す画像（`web` があれば `web`、なければ図版そのもの）のパスが `images/golem-plugin/` の下にある。
HTML と EPUB は、プラグインが作った画像を `images/golem-plugin/<SHA-256>.<拡張子>` に置く（[docs/adr/0123](adr/0123-figures-from-plugins.md)）。
原稿の画像を同じ場所に写すと、プラグインの画像と取り違えるおそれがあるので、プラグインを使っていない本でも拒む。
パスは `./` や `..` を正規化してから比べる。
`@figure` ごとに一つ出し、HTML と EPUB を書かない。
PDF とプレーンテキストは書く。
HTML か EPUB を組むとき（`golem build`）にだけ出す。
位置は、その `@figure` のブロックである。

- メッセージ: `図版の画像の出力のパスが、プラグインの画像を置くフォルダ images/golem-plugin と重なります: <パス>`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [docs/adr/0123](adr/0123-figures-from-plugins.md)、[docs/adr/0137](adr/0137-plugin-image-folder-collision-g08102.md)

### 主な原因

- 画像を `images/golem-plugin/` というフォルダに置いた。

### 直し方

画像を別のフォルダに移し、`@figure` のパスを直す。

## G08103

フォントに OpenType の機能がありません

- 重大度: dev では警告、prod ではエラー
- 状態: 使用中

### 意味

PDF をターゲットに含む `golem build` で、フォントの役割、段落スタイル、文字スタイルの `features`、または `ot-features` が有効にした機能を、その字を組む書体が持たない。
書体が機能を持つとは、その書体の GSUB か GPOS の機能の一覧にそのタグがあることであり、用字系と言語系を問わない。
同じ見た目の字の連なり（ラン）ごとに調べ、ランの字が使う書体（和文の字は和文の書体、欧文の字は欧文の書体）のどれもがその機能を持たないときに出す。
和文と欧文が混じったランで、欧文の書体だけが機能を持つ場合は出さない。
止める機能（値 0）と、Golem が足す機能（カーニングの方式、`proportional-metrics`、約物の打ち消し）には出さない。
フォントのファイルと機能のタグの組ごとに一つにまとめ、フォントのパス、タグの順に並べる。
JSON の `facts` に `font`、`feature`、`pdf-pages`（その機能のランが現れたページ）を書く。
位置は、その機能を有効にした `style.toml` の値のうちファイルの中で最初のものであり、`@style-def` だけが書いた場合はその行である。
`ot-features` が有効にした機能にはその引数の位置を使う。
書体が機能を持たなければ字形は変わらず、元の字形で組む。
合成のスモールキャップは作らない。
dev では PDF を書き、終了コードを変えない。
prod ではエラーなので PDF を書かず（前のビルドの PDF も消す）、終了コードは 1 になる。
ほかのターゲットは書く。
HTML、EPUB、プレーンテキストのターゲットと、`golem check`、LSP では出さない。

- メッセージ: `フォント <パス> に OpenType の機能 <tag> がありません`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Draw`、golem-driver の `Golem.Driver`）
- ADR: [ADR 0268](adr/0268-opentype-features-on-character-styles.md)

### 主な原因

- スモールキャップを持たない書体の範囲に `smcp` を当てた。
- 和文の書体だけで組む範囲に、欧文の書体の機能を当てた。
- タグを書き誤った（`smpc` など）。

### 直し方

その機能を持つ書体を役割に書くか、その範囲に当てる文字スタイルから機能を消す。
書体の機能は、フォントの仕様書か、フォントの編集ソフトの機能の一覧で確かめる。

## G08104

出力先に通常のファイルがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`build`、または今回選んだターゲットの出力フォルダと同じパスに通常のファイルがある。
`golem build` はファイルを上書きせず、出力を止める。
親の `build` が使えない場合は、その子を調べない。

- メッセージ: `出力先に通常のファイルがあります: <プロジェクトからの相対パス>`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [ADR 0329](adr/0329-output-path-file-diagnostic.md)

### 主な原因

出力フォルダと同じ名前の通常のファイルをプロジェクトに置いた。

### 直し方

該当するファイルを別の場所に移してからビルドする。

## G08105

図版の PDF が暗号化されています

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の図版が暗号化されているため、ページを取り込めない。
PDF のビルドとプリフライトで `@figure` の位置に一度出す。

- メッセージ: `暗号化された PDF の図版は使えません: <パス>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Flow.Figures`、golem-pdf の `Golem.Pdf.Import`）
- ADR: [ADR 0331](adr/0331-encrypted-figure-and-missing-page.md)

### 主な原因

暗号化された PDF を図版に指定した。

### 直し方

暗号化していない PDF を用意する。

## G08106

図版の PDF に指定したページがありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の図版で指定したページ番号が、読み取った総ページ数を超える。
PDF のビルドとプリフライトで `@figure` の位置に一度出す。

- メッセージ: `図版の PDF に <要求したページ番号> ページ目がありません（全 <総ページ数> ページ）: <パス>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Flow.Figures`、golem-pdf の `Golem.Pdf.Import`）
- ADR: [ADR 0331](adr/0331-encrypted-figure-and-missing-page.md)

### 主な原因

`@figure` の `page` に PDF の総ページ数より大きい番号を書いた。

### 直し方

`@figure` の `page` に存在するページ番号を書く。

## G08107

CFF の内部参照が表の範囲を外れています

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に埋め込む CFF の輪郭のフォントで、CFF の表の中の参照が、テーブルディレクトリが宣言する表の長さを超える。
INDEX の終端、Top DICT と Private DICT が指すデータ、使う字のグリフの CharString とそれが呼ぶサブルーチンを確かめる。
使う字のグリフが seac で合成する形なら、部品のグリフの CharString とそれが呼ぶサブルーチンも確かめる（[root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)）。
グリフ、サブルーチン、Font DICT の番号の項目が INDEX にない場合も、このエラーになる。
PDF のビルドとプリフライトで出し、PDF を書かない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。

- メッセージ: `CFF の内部参照が表の範囲を外れています: <パス>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.Cff`）
- ADR: [Golem ADR 0357](adr/0357-validate-embedded-cff.md)

### 主な原因

フォントのファイルが途中で切れているか、CFF の表の長さや参照の値が壊れている。

### 直し方

表示されたパスのフォントを完全なファイルに差し替えてから、PDF を組み直す。

## G08108

CFF の参照を確かめきれません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に埋め込む CFF の輪郭のフォントで、使う字のグリフの CharString が参照するサブルーチンを、確かめきれない。
seac の部品のグリフの CharString も、使う字のグリフの一部として確かめる（[root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)）。
CharString の演算子 `random` がとりうる値すべてでたどり、たどる枝の実行の数（数と演算子を一つずつ数え、すべての枝を足す）が 100000 を超えた場合に、このエラーになる。
`random` を含まないグリフでも、実行の数が上限を超えればこのエラーになる。
`random` から作った値で 0 を割りうる場合、負の数の平方根をとりうる場合、スタックの外を指しうる場合と、無限大になりうる値を掛け算、割り算、位置に使う場合も、このエラーになる。
seac の基底の字かアクセントの字のコードが、`random` から作った値で無限大になりうる場合も、このエラーになる。
フォントとグリフの番号の組ごとに一度、PDF のビルドとプリフライトで出し、PDF を書かない。
G08107 とは独立に出す。
表の構造の確かめで G08107 になったフォントでは、このエラーは出ない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
同じコードのものは、メッセージの文字列の順に並ぶので、同じフォントのグリフ 10 はグリフ 9 より先に出る。

名前キーの CFF を CID キーの CFF に直すとき（[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）に、seac の形の `endchar` を持つグリフか、その部品の輪郭を、ちょうどの値で読めない場合も、このエラーになる。
輪郭が `div`、`mul`、`sqrt`、`random` を使う場合と、表の構造を読めない場合である。
このときのメッセージは `CFF の seac を CID キーの CFF に直せません: <パス> のグリフ <番号>` か `CFF の表を CID キーの CFF に直せません: <パス>` である。

- メッセージ: `CFF の参照を確かめきれません: <パス> のグリフ <番号>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.Cff`、`Golem.Font.CidKeyed`）
- ADR: [Golem ADR 0390](adr/0390-deterministic-and-exhaustive-cff-random.md)、[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)

### 主な原因

グリフの輪郭が、とても長い命令の列を持っているか、`random` から作った値で 0 を割りうるなど、値によっては結果が定まらない計算をしている。
仕様に合っていても、Golem が確かめきれないフォントはこのエラーになる。

### 直し方

メッセージの番号は、フォントの中のグリフの番号である。
そのグリフの字を使わないように文字を替えるか、別のフォントに替えてから、PDF を組み直す。

## G08109

フォントのグリフの寸法を読めません

- 重大度: エラー
- 状態: 使用中

### 意味

組版に使うグリフの寸法を sofel が読めない。
フォントの種類によらない。
寸法の無いグリフを `/FontBBox` と幅の表から黙って除くと、出力が黙って変わるので、エラーにする。
フォントとグリフの番号の組ごとに一度、PDF のビルドとプリフライトで出し、PDF を書かない。
G08107 と G08108 とは独立に出す。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
同じコードのものは、メッセージの文字列の順に並ぶので、同じフォントのグリフ 10 はグリフ 9 より先に出る。

- メッセージ: `フォントのグリフの寸法を読めません: <パス> のグリフ <番号>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font`）
- ADR: [Golem ADR 0390](adr/0390-deterministic-and-exhaustive-cff-random.md)、[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)

### 主な原因

グリフの輪郭が壊れている。
CFF のグリフのプログラムが、輪郭を読む処理が扱えないサブルーチンの参照を使っている。

### 直し方

メッセージの番号は、フォントの中のグリフの番号である。
そのグリフの字を使わないように文字を替えるか、別のフォントに替えてから、PDF を組み直す。

## G08110

可変フォントに名前付きインスタンスがありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF が使う役割の `instance` に書いた名前の名前付きインスタンスが、その役割のフォントにない。
名前は、フォントの `fvar` の表の各インスタンスのサブファミリー名を英語で引いたものと、大文字と小文字を区別して比べる。
可変でないフォントには名前付きインスタンスがないので、`instance` を書けば必ずこのエラーになる。
役割とフォントのファイルの組ごとに一つ出し、PDF を書かない。
`golem build` の PDF、`golem check`、`golem preflight` が報告する。
HTML と EPUB は `instance` を使わないので、出さない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
原稿の `font-axes` を使ったときは、PDF、HTML、EPUB で実際に選ぶ書体ごとに調べ、誤りのある引数の位置に出す。

- メッセージ: `可変フォントに名前付きインスタンスがありません: [fonts.<役割>] の instance = "<名前>"（<パス>）`。パスは `style.toml` に書いたとおりである。
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font`）
- ADR: [Golem ADR 0358](adr/0358-font-instance-selection.md)

### 主な原因

- インスタンスの名前の綴りか、大文字と小文字が違う（`bold` と `Bold` など）。
- 役割の和文と欧文のフォントの片方だけが可変フォントで、もう片方にその名前がない。`instance` は両方のフォントに当たる。

### 直し方

フォントの名前付きインスタンスの名前を書く。
フォントにその太さのインスタンスがなければ、`instance` の代わりに `axes` で座標を書く。

## G08111

フォントにない軸です

- 重大度: エラー
- 状態: 使用中

### 意味

PDF が使う役割の `axes` に書いた軸のタグが、その役割のフォントの `fvar` の表にない。
可変でないフォントには軸がないので、`axes` に軸を書けば必ずこのエラーになる。
役割とフォントのファイルと軸の組ごとに一つ出し、PDF を書かない。
`golem build` の PDF、`golem check`、`golem preflight` が報告する。
HTML と EPUB は `axes` を使わないので、出さない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
原稿の `font-axes` を使ったときは、PDF、HTML、EPUB で実際に選ぶ書体ごとに調べ、誤りのある引数の位置に出す。

- メッセージ: `フォントにない軸です: [fonts.<役割>] の axes の <タグ>（<パス>）`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font`）
- ADR: [Golem ADR 0358](adr/0358-font-instance-selection.md)

### 主な原因

- 軸のタグの綴りが違う。タグは `wght`、`wdth` のように、大文字と小文字を区別する四文字である。
- 役割のフォントがその軸を持たない。

### 直し方

フォントが持つ軸のタグを書くか、その軸の行を消す。

## G08112

軸の値がフォントの範囲の外にあります

- 重大度: エラー
- 状態: 使用中

### 意味

PDF が使う役割の `axes` に書いた値が、フォントの `fvar` の表のその軸の最小より小さいか、最大より大きい。
範囲は、値を 16.16 の固定小数点数に丸める前に比べる。
最小と最大の値そのものは受け付ける。
役割とフォントのファイルと軸の組ごとに一つ出し、PDF を書かない。
`golem build` の PDF、`golem check`、`golem preflight` が報告する。
HTML と EPUB は `axes` を使わないので、出さない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
原稿の `font-axes` を使ったときは、PDF、HTML、EPUB で実際に選ぶ書体ごとに調べ、誤りのある引数の位置に出す。

- メッセージ: `軸の値がフォントの範囲の外にあります: [fonts.<役割>] の axes の <タグ> = <値>（<パス> の <タグ> は <最小> から <最大>）`。整数の値は小数点なしで書く。
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`、golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font`）
- ADR: [Golem ADR 0358](adr/0358-font-instance-selection.md)

### 主な原因

- フォントの軸の範囲を越える値を書いた。
  たとえば、`wght` が 200 から 900 のフォントに `wght = 1000` を書いた。

### 直し方

メッセージの最小と最大のあいだの値を書く。

## G08113

図版の色を変換できません

- 重大度: エラー
- 状態: 使用中

### 意味

`[figures].color` を指定した、読める図版を、選んだスウォッチの色に変換できない。
画像の宣言と実際の寸法が違う場合、安全に変換できるサイズを超える場合、色の変換で扱えない JPEG の符号化方式を使う場合などに出す。
読めない画像、インターレースの PNG、読めない SVG は、色の指定によらず、PDF、HTML、EPUB のどれでも [G08010](#g08010) である。
大きさのない SVG は [G08137](#g08137)、Golem が扱わない要素を持つ SVG は [G08011](#g08011) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
HTML と EPUB の色の変換でも、これらの図版は対象媒体を止め、すでにある出力を削除する（[root ADR 0407](adr/0407-reject-svg-figures-that-cannot-be-recolored.md)）。
図版の原稿位置ごとに一つ出し、その図版を使う出力を作らない。
すでにある同じターゲットの出力も削除する。

- メッセージ: `図版の色を変換できません: <パス>（<理由>）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Flow.Figures`、golem-driver の `Golem.Driver`）
- ADR: [root ADR 0403](adr/0403-include-grayscale-tones-in-single-color-figures.md)、[root ADR 0406](adr/0406-limit-jpeg-figure-color-decoding.md)、[root ADR 0407](adr/0407-reject-svg-figures-that-cannot-be-recolored.md)、[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)

### 主な原因

- 色の変換で扱えない JPEG の符号化方式を使っている。
- 変換後の画素が、画像の展開サイズの上限を超える。
- HTML と EPUB で、色を指定した読める SVG を、指定色に置き換えられない。
- 取り込んだ PDF の図版が、色を判定できないか、指定色に置き換えられない構成を使っている。次の構成がこれにあたる。
  - ExtGState の BM が Normal か Compatible でないもの。配列は、空でなく、要素がすべて Normal か Compatible のときだけ扱う。
  - ExtGState の TR と TR2 が Identity か Default でないもの。
  - OPM が 1 で、線を描くときは線の、塗りを描くときは塗りのオーバープリントが true のもの。
  - PostScript の計算機の関数（FunctionType 4）で色を決めるシェーディング。
  - 値がすべて濃淡でも、値か関数の Range が色空間の範囲の外にあるか、灰色の値が一つの値の一次式で決まらないシェーディングを、ほかの色がすべて濃淡の図版で使うもの。
  - 1 出力の関数の配列で、関数ごとの値の数が違うシェーディング。
  - DeviceGray でないソフトマスクと、Matte を持ち、画像と大きさが違うか、Interpolate が true のソフトマスク。
  - Matte を持つソフトマスクで、濃淡の図版の可視の画素の元の色か Matte が濃淡でないものと、Indexed の画像のもの（仕様書で決めた構成）。
  - ICCBased で、プロファイルのデータの色空間が Gray、RGB、CMYK、Lab のどれでもないか、N と合わないもの。
  - データが途中で切れているか、定義を読めないメッシュのシェーディング。
  - リソースに無いパターンと、PaintType と色空間の合わないパターン。
- 取り込んだ PDF の図版の画像かマスクのデータを、色の判定のために復号できない。壊れた CCITTFaxDecode のデータなどがこれにあたる。

### 直し方

メッセージの理由に従って、図版を対応する画像形式とサイズで書き直す。
PDF の図版は、描画色の指定を外すか、挙げた構成を使わない形に書き出し直す。

## G08114

CFF の seac の引数が誤っています

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に埋め込む CFF の輪郭のフォントで、使う字のグリフか、その seac の部品のグリフの `endchar` の引数が誤っている。
`endchar` は、引数で別の二つのグリフ（基底の字とアクセント）を合成する形（seac）をとれる。
幅の引数を除いた引数が 0 個でも 4 個でもない場合と、seac の基底の字かアクセントの字のコード（`bchar`、`achar`）が 0 から 255 までの整数でない場合に、このエラーになる。
コードが `random` から作った値なら、とりうる値すべてで確かめる。
フォントとグリフの番号の組ごとに一度、PDF のビルドとプリフライトで出し、PDF を書かない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
同じコードのものは、メッセージの文字列の順に並ぶので、同じフォントのグリフ 10 はグリフ 9 より先に出る。

- メッセージ: `CFF の seac の引数が誤っています: <パス> のグリフ <番号>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.Cff`）
- ADR: [root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)、[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)

### 主な原因

グリフの輪郭が壊れているか、`endchar` の前にスタックに値が残っている。

### 直し方

メッセージの番号は、フォントの中の使う字のグリフの番号であり、部品のグリフの番号ではない。
そのグリフの字を使わないように文字を替えるか、別のフォントに替えてから、PDF を組み直す。

## G08115

CFF の seac の部品のグリフがフォントにありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に埋め込む CFF の輪郭のフォントで、使う字のグリフの seac が、フォントにない字を部品に指す。
seac の基底の字とアクセントの字のコードを StandardEncoding の文字のコードとして読み、その字の名前をフォントの charset で引いて、部品のグリフを求める。
StandardEncoding のそのコードに字がない（`.notdef` に当たる）場合と、その字の名前がフォントの charset にない場合に、このエラーになる。
フォントとグリフの番号の組ごとに一度、PDF のビルドとプリフライトで出し、PDF を書かない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
同じコードのものは、メッセージの文字列の順に並ぶので、同じフォントのグリフ 10 はグリフ 9 より先に出る。
名前キーの CFF を CID キーの CFF に直す処理が、使う字のグリフで同じ原因を見つけたときも、同じメッセージと位置でこのコードを出す（[golem-pdf ADR 0020](golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md)）。

- メッセージ: `CFF の seac の部品のグリフがフォントにありません: <パス> のグリフ <番号>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.Cff` と `Golem.Font.CidKeyed`）
- ADR: [root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)、[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)、[golem-pdf ADR 0020](golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md)

### 主な原因

フォントから部品の字のグリフを除いたか、グリフの輪郭が壊れている。

### 直し方

メッセージの番号は、フォントの中の使う字のグリフの番号であり、部品のグリフの番号ではない。
そのグリフの字を使わないように文字を替えるか、別のフォントに替えてから、PDF を組み直す。

## G08116

CFF の seac の部品がまた seac を含みます

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に埋め込む CFF の輪郭のフォントで、使う字のグリフの seac の部品のグリフが、また seac で合成する形である（入れ子）。
FreeType は入れ子の seac を読まないので、このエラーにする。
フォントとグリフの番号の組ごとに一度、PDF のビルドとプリフライトで出し、PDF を書かない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
同じコードのものは、メッセージの文字列の順に並ぶので、同じフォントのグリフ 10 はグリフ 9 より先に出る。

- メッセージ: `CFF の seac の部品がまた seac を含みます: <パス> のグリフ <番号>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.Cff`）
- ADR: [root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)、[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)

### 主な原因

フォントの部品のグリフが、ほかの字を合成する形で作られている。

### 直し方

メッセージの番号は、フォントの中の使う字のグリフの番号であり、部品のグリフの番号ではない。
そのグリフの字を使わないように文字を替えるか、別のフォントに替えてから、PDF を組み直す。

## G08117

CID-keyed の CFF で seac を使っています

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に埋め込む CID-keyed の CFF の輪郭のフォントで、使う字のグリフが seac で合成する形である。
CID-keyed のフォントの charset は字の名前ではなく CID を並べるので、部品のグリフを字の名前で引けない。
FreeType も、CID-keyed のフォントの seac を誤りとして扱い、読まない。
フォントとグリフの番号の組ごとに一度、PDF のビルドとプリフライトで出し、PDF を書かない。
位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）である。
同じコードのものは、メッセージの文字列の順に並ぶので、同じフォントのグリフ 10 はグリフ 9 より先に出る。

- メッセージ: `CID-keyed の CFF で seac を使っています: <パス> のグリフ <番号>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.Cff`）
- ADR: [root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)、[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)

### 主な原因

フォントの変換で、名前で引くフォントの seac が CID-keyed のフォントに残った。

### 直し方

メッセージの番号は、フォントの中の使う字のグリフの番号であり、部品のグリフの番号ではない。
そのグリフの字を使わないように文字を替えるか、別のフォントに替えてから、PDF を組み直す。

## G08118

レイアウト IR の図版は HTML と EPUB に出力できません

- 重大度: エラー
- 状態: 使用中

### 意味

HTML または EPUB の出力に、Emet のブロックコマンドが返した `Layout.Drawing` か `Pdf.Program` の図版がある。
位置は、図版を返したブロックコマンドの呼び出し位置である。

- メッセージ: `レイアウト IR の図版は HTML と EPUB に出力できません`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0579](adr/0579-draw-emet-gradient-paths-from-ir.md)、[root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)

### 主な原因

- PDF で組むレイアウト IR の図版か PDF の描画命令の図版がある原稿を、HTML や EPUB に出力した。

### 直し方

PDF に組むときは `golem build --target pdf` を使う。
HTML と EPUB に載せる図版には、その出力形式で扱える図版を指定する。

## G08119

フォントに指定した異体字の並びがありません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF で `ivs` が選んだ書体の `cmap` format 14 に、基底文字とセレクタの組が収録されていない。
位置は命令である。

- メッセージ: `フォントに指定した異体字シーケンスがありません: <文字列>`
- 段階とモジュール: PDF のフォント検査（golem-typeset）
- ADR: [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)

### 主な原因

- 書体にない異体字セレクタを `ivs` で指定した。

### 直し方

収録されている組を使うか、その組を収録する書体を選ぶ。

## G08120

フォントの CID の集合が指定と一致しません

- 重大度: エラー
- 状態: 使用中

### 意味

`cid` が選んだ書体に CID キーの CFF がないか、収録する集合と `collection` が一致しない。

- メッセージ: `指定したフォントの CID 集合が一致しません: <集合>`
- 段階とモジュール: PDF のフォント検査（golem-typeset）
- ADR: [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)

### 主な原因

- 別の文字集合を持つ書体に、ほかの集合の CID を指定した。

### 直し方

書体が持つ集合とその書体の役割を指定する。

## G08121

フォントに指定した CID がありません

- 重大度: エラー
- 状態: 使用中

### 意味

`cid` が選んだ書体で、指定の番号に一つのグリフが対応していない。

- メッセージ: `指定した CID がフォントにありません: <番号>`
- 段階とモジュール: PDF のフォント検査（golem-typeset）
- ADR: [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)

### 主な原因

- 収録されていない番号を `cid` に指定した。

### 直し方

その書体に収録されている番号を指定する。

## G08122

単体の SVG を書き出せません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem svg` の入力や出力の指定に誤りがあるか、原稿の指定から SVG を作れない。
原稿で使えないブロックには、その位置に出す。
失敗した SVG は出力しない。

- メッセージ: 問題のある指定と理由を示す
- 段階とモジュール: 単体出力（golem-cli、golem-driver、golem-evaluate）
- ADR: [root ADR 0584](adr/0584-export-standalone-svg-drawings.md)、[root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)、[root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)

### 主な原因

- `.gm` に組版する本文を書いたか、キャンバスの寸法を省いた。
- `.emet` の公開ブロック関数が引数を取るか、返り値の型が異なる。

- `--figure` に書いたラベルが対象の図版にないか、一括出力のファイル名が重なっている。
- SVG にする図版が `Pdf.Program` を返した。PDF の描画命令の図版は SVG に書き出さず、図版の位置にこのエラーを出す。

### 直し方

`.gm` には図形を書き、正のキャンバス寸法を指定する。
`.emet` の公開ブロック関数は引数を取らずに `Layout.Drawing` を返すものを選ぶ。
プロジェクトを渡すときはレイアウト図版のラベルを確認し、ファイル名が重なる図版には異なるラベルを付ける。
出力先のエラーでは、メッセージに示したパスを確認する。

## G08123

図版を PDF に置けません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF の図版が、Golem が取り込まない機能を使っている。
取り込まない機能は、次のとおりである（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)）。

- 扱わない圧縮（`LZWDecode`、`JBIG2Decode`、`JPXDecode` など）
- 埋め込んでいないフォント
- 特色（Separation か DeviceN）
- RGB のインライン画像
- レイヤー（オプショナルコンテンツ）
- 1 でない `UserUnit`

壊れている PDF と、取り込みのリソースの上限を超える PDF は、このコードではなく [G08010](#g08010) である。
図版の色の変換（`[figures].color`）を決めていても、このコードである。
`@figure` ごとに一つ出し、PDF を書かない。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）にだけ出し、HTML、EPUB、プレーンテキストでは出さない。
位置は、その `@figure` のブロックである。

- メッセージ: `図版を PDF に置けません: <パス>（<理由>）`。理由は `<名前> で圧縮された PDF は使えません`、`特色（Separation か DeviceN）があります` などの、取り込まない機能である。
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Flow.Figures`、golem-pdf の `Golem.Pdf.Import`）
- ADR: [golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（G08010 から分けた）

### 主な原因

- PDF の図版の書き出しの設定で、フォントを埋め込んでいないか、特色やレイヤーを残している。
- PDF の図版を、JPEG 2000 や JBIG2 の圧縮で書き出した。

### 直し方

PDF の図版を、フォントを埋め込み、特色をプロセスカラーに直し、レイヤーを統合して書き出し直す。
圧縮は、Flate か DCT（JPEG）を使う設定にする。

## G08124

指定した出力先に埋め込めるフォントがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`style.toml` のフォントの埋め込み設定に誤りがあるか、許可されたフォントを使えない。
原稿で代替先を指定した範囲の問題ならその引数、設定の問題なら `style.toml` の該当箇所を指す。
フォントの選択で失敗した出力先は、どちらのプロファイルでも書かない。

- メッセージ: 出力先、元のフォント、試した役割と使えない理由を示す
- 段階とモジュール: 体裁ファイル検査と埋め込みフォントの選択（golem-project、golem-driver）
- ADR: [root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)

### 主な原因

- 元のフォントにも代替のファイルにも、出力先に埋め込む許可がない。
- 設定を共有するファイルに複数の異なる許可を書いたか、代替先が未定義か循環している。
- 使用する代替フォントに添えるライセンス文書を読めない。

### 直し方

出力先への埋め込みが許可されたフォントを用意し、その役割を代替先に指定する。
HTML と EPUB でフォントを同梱する場合は、対応するライセンスの文書も用意する。

## G08125

HTML または EPUB で指定の字形を確認できません

- 重大度: 警告
- 状態: 使用中

### 意味

`ivs` または `ot-features` が指定した字形を出力先のフェイスで表示できないか、表示できるかどうかを確認できなかった。
代替文字の指定がなかったため、異体字シーケンスまたはスロットの本文を出した。

- メッセージ: 出力先、命令、字形を確かめられなかった理由を示す
- 段階とモジュール: Web 出力（golem-html）
- ADR: [root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)

### 主な原因

- 選んだフェイスに異体字シーケンスや、指定した文字に適用できる置換がない。
- 汎用ファミリーを使っている。

### 直し方

命令の `fallback` に代替文字を指定する。
同梱するフォントで指定の字形を表示したい場合は、その字形を持つ書体を指定する。

## G08126

フォント検査付きビルドを続けられません

- 重大度: エラー
- 状態: 使用中

### 意味

フォント検査付きビルドで出力計画を確定できないか、その計画でビルドを完了できなかった。

- メッセージ: 作業先、計画の応答、入力ファイル、または許諾判定の問題を示す
- 段階とモジュール: フォント検査付きビルド（golem-driver、golem-cli）
- ADR: [root ADR 0591](adr/0591-build-with-externally-approved-font-inputs.md)、[root ADR 0592](adr/0592-use-ktav-font-permissions-in-standalone-builds.md)

### 主な原因

- 既存の空の作業先を指定していない。
- 呼び出し側が出力計画を許可しなかったか、応答が計画に一致しなかった。
- 計画の準備後に設定、フォント、またはライセンス文書が変わった。
- ktav が選択不可と判定したか、用途別の許諾を確認できなかった。

### 直し方

出力に使う設定とファイルを確認する。
ktav を使うビルドでは、診断に従って対象のフォント、許可、またはライセンス文書を確認する。

## G08127

グリフの輪郭を読み取れません

- 重大度: エラー
- 状態: 使用中

### 意味

`outline` の範囲で選ばれたグリフの輪郭の取得に失敗した。
または、文字で描いた絵（`TextArt`）のグリフの輪郭を得られなかった。
絵は輪郭だけで描くので、カラーかビットマップのグリフで輪郭を持たないときも、このコードを出す（[root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)）。
対象の PDF、HTML、EPUB を更新しない。

- メッセージ: グリフの輪郭を読み取れなかったことを示す。文字で描いた絵では `グリフの輪郭を読み取れません: <字>`、`カラーのグリフは輪郭を持ちません: <字>`、`ビットマップのグリフは輪郭を持ちません: <字>`
- 段階とモジュール: PDF 出力（golem-typeset）。文字で描いた絵の HTML と EPUB の SVG も golem-typeset が作る
- ADR: [root ADR 0588](adr/0588-outline-inline-text-in-pdf.md)、[root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)

### 主な原因

- フォントから有効な輪郭を読み出せない。
- 文字で描いた絵に、カラーかビットマップのグリフしか持たない文字（絵文字など）を書いた。

### 直し方

フォントを読み取れるファイルに交換するか、該当する範囲のアウトライン指定を外す。

## G08128

カラーまたはビットマップのグリフは通常の文字として描画します

- 重大度: 警告
- 状態: 使用中

### 意味

`outline` の範囲で選ばれたグリフの表示を、単色の輪郭で再現できない。
そのグリフは通常の PDF 描画に渡す。

- メッセージ: ビットマップまたはカラーのグリフに通常の文字描画を使ったことを示す
- 段階とモジュール: PDF 出力（golem-typeset）
- ADR: [root ADR 0598](adr/0598-warn-and-preserve-non-outline-glyphs.md)

### 主な原因

- 書体が、そのグリフにカラーの描画命令やビットマップを持つ。

### 直し方

アウトラインが必要なら、単色の輪郭を持つ書体を指定する。

## G08129

カラーグリフのペイントを描けないため、通常の文字として描きます

- 重大度: 警告
- 状態: 使用中

### 意味

印刷用 PDF と画面で読む PDF で、COLR のカラーグリフのペイントを読めなかった。
そのグリフのクラスタは、カラーで描かず、通常の文字として描く。

- メッセージ: 描けなかった理由を括弧の中に示す
- 段階とモジュール: PDF 出力（golem-typeset）
- ADR: [root ADR 0596](adr/0596-draw-colr-glyphs-in-pdf.md)

### 主な原因

- フォントのペイントが、グリフを循環して参照する。
- 変形、クリップまたはグループが閉じていない。
- 座標が有限でない。
- Golem の知らないペイントの命令や、グリフの中の画像を使う。
- 同じクラスタのほかのグリフの輪郭を読み取れない。glyf、CFF、CFF2 のどれも持たないフォント（CBDT や sbix だけのフォント）のビットマップの無いグリフは、輪郭を空として扱うので、この原因に当たらない（[root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)）。

### 直し方

フォントを直すか、別のカラーフォントを指定する。

## G08130

ページ座標の黒塗りは PDF の出力だけに使えます

- 重大度: エラー
- 状態: 使用中

### 意味

ページ座標で黒塗りを指定した原稿から、HTML、EPUB、プレーンテキストまたは図版 SVG を出力しようとした。

- メッセージ: 出力先と、その成果物を更新しないことを示す
- 段階とモジュール: 出力（golem-driver）
- ADR: [root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)

### 主な原因

- ページ座標の `@hide` を書いた原稿から、PDF 以外の出力先を作ろうとした。

### 直し方

PDF を出力するか、原稿の範囲を指定して黒塗りにする。

## G08131

ビットマップのグリフの画像を読めないため、通常の文字として描きます

- 重大度: 警告
- 状態: 使用中

### 意味

印刷用 PDF と画面で読む PDF で、CBDT または sbix のビットマップのグリフの PNG か JPEG を読めなかった。
そのグリフのクラスタは、カラーで描かず、通常の文字として描く。

- メッセージ: 読めなかった理由を括弧の中に示す
- 段階とモジュール: PDF 出力（golem-typeset）
- ADR: [root ADR 0594](adr/0594-draw-bitmap-emoji-in-pdf.md)

### 主な原因

- フォントに収録された画像のデータが壊れている。
- 画像が、Golem の読めない形式（インターレースの PNG など）である。

### 直し方

フォントを直すか、別のカラーフォントを指定する。

## G08132

フォント検査付きビルドの計画は、カラーグリフを画像として描くフォントを表せません

- 重大度: エラー
- 状態: 使用中

### 意味

フォント検査付きビルド（`golem build --font-approval`）で、印刷用 PDF または画面で読む PDF が、カラーグリフをフォントから作った画像か、フォントに収録された画像として描く。
計画のフォント項目は、PDF へのサブセットの埋め込み、フォント全体の埋め込み、HTML と EPUB への同梱だけを表し、フォントから作った画像を表せない。
そのため、計画を出さずに書き出しを止める。
ベクトルで描くカラーグリフは、`[outline: …]` でパスに変換したグリフと同じく、計画に載せずに書き出す。

- メッセージ: 画像として描くフォントのパスを示す
- 段階とモジュール: 出力（golem-driver）
- ADR: [root ADR 0596](adr/0596-draw-colr-glyphs-in-pdf.md)、[root ADR 0594](adr/0594-draw-bitmap-emoji-in-pdf.md)

### 主な原因

- ベクトルで描けない COLR のカラーグリフ（半透明の色、円周方向のグラデーション、合成モードなど）を原稿に使った。
- CBDT または sbix のビットマップの絵文字を原稿に使った。

### 直し方

フォント検査を使わずにビルドするか、ベクトルで描けるカラーフォントか、カラーでないフォントを指定する。

## G08133

カラーグリフの画像が大きすぎるため、PDF に描けません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF に描くカラーグリフを一枚の画像にする場合に、展開した画素のデータが 2^29 バイト（PDF に置く画像に許す上限で、PNG の読み込みと同じ値）を超えた。
対象の PDF は更新しない。

- メッセージ: 画像が大きすぎることを示す
- 段階とモジュール: PDF 出力（golem-typeset）
- ADR: [root ADR 0596](adr/0596-draw-colr-glyphs-in-pdf.md)

### 主な原因

- ベクトルで描けないカラーグリフを、非常に大きな文字の大きさで組んだ。

### 直し方

文字を小さくするか、ベクトルで描けるカラーフォントを指定する。

## G08134

フォントの寸法をちょうどの値で書けません

- 重大度: エラー
- 状態: 使用中

### 意味

PDF/X-4 の出力（`style.toml` の `[color] intent` があるときの `pdf` のターゲット）で、フォントの `W`、`W2` または `DW2` に書く値が、有限の小数にならない。
書く値は、グリフの送り、縦の送り、縦の原点のそれぞれを 1000/unitsPerEm 倍した有理数である。
PDF/X-4 の出力では、この値を丸めずに書くので、有限の小数にならない値は書けない。
フォントとグリフごとに一つ出し、`DW2` の値はグリフ 0 として数える。
位置は、そのグリフを使った最初の文字で、`DW2` のときは、そのフォントを縦組みで使った最初の文字である。
対象の PDF は書かない。
PDF/X-4 でない出力では出さず、値を小数点以下 6 桁に、等距離なら偶数の側へ丸め、末尾の 0 を省いて書く。

- メッセージ: `フォントの寸法をちょうどの値で書けません: <フォントのパス> のグリフ <グリフ番号>`
- 段階とモジュール: PDF 出力（golem-typeset）
- ADR: [golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)

### 主な原因

- フォントの unitsPerEm が 2 と 5 のほかの素因数を持ち（1536 は 3 を持つ）、グリフの送りなどの値を 1000/unitsPerEm 倍すると、分母にその素因数が残る。

### 直し方

unitsPerEm が 1000 や 2048 などのフォントを指定するか、PDF/X-4 でない PDF を出力する。

## G08135

CFF の合成のグリフの部品がフォントにありません

- 重大度: エラー
- 状態: 廃止

### 意味

廃止した。
名前キーの CFF のフォントを CID キーの CFF に直すとき、seac の形の `endchar` が指す部品のグリフが元のフォントに無い場合に定めたが、同じ原因はサブセットを作る前の検査の [G08115](#g08115) としても出ていたので、G08115 に寄せた（[golem-pdf ADR 0020](golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md)）。
原稿が使わないグリフの部品の無い seac は、長さ 0 の CharString にして書き、diagnostic を出さない。

- メッセージ: `CFF の合成のグリフの部品がフォントにありません: <パス> のグリフ <番号>`
- 段階とモジュール: PDF 出力（golem-typeset の `Golem.Typeset.FontProvider`、golem-font の `Golem.Font.CidKeyed`）
- ADR: [golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)（定めた）、[golem-pdf ADR 0020](golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md)（使わなくした）

### 直し方

部品の無い seac は [G08115](#g08115) になる。
G08115 の直し方を見る。

## G08136

頼んだ形式の出力を書きませんでした

- 重大度: エラー
- 状態: 使用中

### 意味

`golem build` が、エラーの diagnostic を一つも出さずに組み終えたのに、頼んだ形式の出力を一つも書かなかった。
出力を書いたかは、その形式の出力のディレクトリ（`build/pdf-screen/` など）の下に、書いたファイルがあるかで決める。
`--font-approval` のビルドでは、`--staging-dir` で指定した作業先の下の同じディレクトリで決める。
`pdf` と一緒に頼んだ `pdf-screen` は、`pdf` の書き出しが `build/pdf-screen/` に書いた PDF で数える。
書かなかった形式ごとに一つ出す。
ほかのエラーがあるときと、`--check` と、メモリーの中だけで組む `golem preflight` では出さない。
位置は、マニフェストである。
このコードで、終了コードは 1 になる。

- メッセージ: `頼んだ形式 <形式> の出力を書きませんでした`
- 段階とモジュール: 出力（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0620](adr/0620-report-a-requested-target-left-unwritten.md)

### 主な原因

- Golem の不具合で、書き出しの経路が、エラーを出さずに出力を書かずに終わった。
  原因は、このコードからは分からない。

### 直し方

同じビルドをもう一度動かし、出力ができるかを確かめる。
直らないときは、原稿と `--format json` の出力を添えて、不具合として報告する。

## G08137

SVG の図版の大きさを決められません

- 重大度: エラー
- 状態: 使用中

### 意味

SVG の図版のルートに大きさ（`width` と `height` か `viewBox`）がないか、大きさの数が範囲の外にある（[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)）。
大きさの数の絶対値が 10^9 を超えるときは、理由を `大きさの数が大きすぎます` とする（[docs/adr/0041](adr/0041-svg-marker-and-number-limits.md)）。
大きさの数が 0 でなく、絶対値が 10^-9 より小さいときは、理由を `大きさの数が小さすぎます` とする（[docs/adr/0083](adr/0083-svg-number-lower-limit.md)）。
大きすぎる数と小さすぎる数の両方があれば、理由は `大きさの数が大きすぎます` である。
大きさがないときの理由は `SVG の大きさがありません` である。
図版の色の変換（`[figures].color`）を決めていても、このコードである（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`@figure` ごとに一つ出し、PDF を書かない。
dev と prod の両方でエラーである。
PDF を組むとき（`golem build` の PDF と `golem preflight`）に出す。
HTML と EPUB では、図版の色の変換を決めたときだけ出し、その図版を使う出力を作らない。
プレーンテキストでは出さない。
位置は、その `@figure` のブロックである。

- メッセージ: `図版を PDF に置けません: <パス>（<理由>）`。HTML と EPUB の色の変換では `図版を読めません: <パス>（<理由>）`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Flow.Figures`、golem-svg の `Golem.Svg`、golem-driver の `Golem.Driver`）
- ADR: [golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)、[docs/adr/0041](adr/0041-svg-marker-and-number-limits.md)（大きさの数）、[docs/adr/0083](adr/0083-svg-number-lower-limit.md)（大きさの小さすぎる数）、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（G08010 から分けた）

### 主な原因

- SVG のルートの `width`、`height`、`viewBox` を書かずに書き出した。
- SVG の図版の大きさに、10^9 を超える数か、0 でなく絶対値が 10^-9 より小さい数を書いた。

### 直し方

図の作成ツールで、大きさを持つ SVG として書き出し直す。
手で書いた SVG なら、ルートに `viewBox` を書く。
大きさの数が範囲の外なら、図の座標を縮めるか丸めて書き出し直す。

## G08138

フォントに小かぎの字形がないため、かぎ括弧を普通の字形で組みます

- 重大度: 警告
- 状態: 使用中

### 意味

`style.toml` の `[composition]` に `nested-kagi = "short"` を書いた本で、入れ子のかぎ括弧を組むフェイスが小かぎの字形を持たない（[root ADR 0632](adr/0632-set-nested-kagi-brackets-in-short-glyphs.md)）。
小かぎを持たないフェイスとは、CID キーの CFF を持たないフェイス、CID 集合が Adobe-Japan1 でないか Supplement が 4 より小さいフェイス、小かぎの CID（横組みは 12123 から 12126、縦組みは 12133 から 12136）の字形を収録していないフェイスである。
そのかぎ括弧は、普通の字形で組む。
小かぎになるかぎ括弧の一つずつに出し、同じコードが続いても省かない。
PDF は書く。
PDF を組むとき（`golem build` の PDF と `golem check`）にだけ出し、HTML、EPUB、プレーンテキストでは出さない。
位置は、そのかぎ括弧の字である。

- メッセージ: `フォントに小かぎの字形がありません: <字>`
- 段階とモジュール: PDF 出力（golem-typeset の `Golem.Typeset.FontProvider`）
- ADR: [root ADR 0632](adr/0632-set-nested-kagi-brackets-in-short-glyphs.md)

### 主な原因

- 本文の和文のフォントが、Noto Serif JP や Source Han Serif のような Adobe-Identity の集合のフォントである。
- 本文の和文のフォントが、TrueType の輪郭のフォントか、Adobe-Japan1-3 以前の集合のフォントである。

### 直し方

小かぎで組みたいなら、本文の和文のフォントを、Adobe-Japan1-4 以降の CID キーのフォント（名前に Pr6N や Pro を含む OpenType のフォントの多く）に替える。
フォントを替えないなら、`nested-kagi` を消すか `"normal"` にする。

## G08139

U+FE0E で文字の表示を選んだ字を、フォントに文字の字形が無いため、カラーで描きます

- 重大度: お知らせ
- 状態: 使用中

### 意味

印刷用 PDF と画面で読む PDF で、U+FE0E（VS15）を含むクラスタを、カラーで描いた。
U+FE0E は字を文字の表示（単色の字形）で描くことを求めるが、そのクラスタのフォントがシェイピングで選んだグリフはカラーのグリフであり、文字の字形を持たなかった。
Golem は、字が消えないことを優先し、そのクラスタをカラーで描く。
書き手が選んだ表示と違うことを、このお知らせで知らせる。
カラーで描いた出力は誤りではなく、書き手が直す必要は無い。

カラーで描いた U+FE0E のクラスタの一つずつに出し、同じフォントや同じ字が続いても省かない。
位置は、そのクラスタの字である。
OpenType SVG のグリフはカラーで描かないので、このお知らせは出ない。
印刷用 PDF と画面で読む PDF を組むときにだけ出し、HTML、EPUB、プレーンテキストでは出さない。
お知らせなので、エラーにも警告にもならず、ビルドの成否に影響しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。

- メッセージ: `U+FE0E で文字の表示を選んだ字を、フォントに文字の字形が無いため、カラーで描きます: U+2764「❤」（fonts/NotoColorEmoji.ttf）` のように、クラスタの先頭の符号位置と字、フォントのプロジェクト相対パスを示す
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Draw`）
- ADR: [root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)

### 主な原因

- `unicode-fonts` の符号位置などの条件で、`❤︎` や `©︎` のような U+FE0E の字を、Noto Color Emoji のようなカラーの絵文字のフォントに当てた。
- 役割の `ja` や `latin` のフォントが、カラーの絵文字のグリフを持つ合成フォントである。

### 直し方

カラーで描いてよければ、そのままでよい。
単色の字形で描きたいなら、その字を、単色の字形を持つフォント（Noto Emoji など）に当てる。
フォントが cmap の format 14 で（基底の字、U+FE0E）の組に単色の字形を指していれば、カラーのフォントでも単色で描かれる。
これはフォントを作る人が満たす条件である。
`manifest.toml` の `[diagnostics]` の `silence-notices` に `"G08139"` を加えると、このお知らせを出さなくなる。
## G08140

絵文字のカラーグリフの箱に背景の端がかかるため、平らにできません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.pdf]` に `color-glyphs = "flatten"` を書いた本で、絵文字のカラーグリフの地の CMYK を一つに決められない（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
プロセスカラーの塗りか線が、絵文字のグリフの箱（送りの幅と、和文の字の仮想ボディの高さの矩形）の一部にだけかかる。
グリフごとに一つ出し、同じコードが続いても省かない。
組版は最後まで進めてほかの診断も集め、PDF は書き出さない。
印刷用 PDF を組むとき（`golem build` の PDF、`golem preflight`、ページを隠す命令がある本の `golem check`）に出し、HTML、EPUB、画面で読む PDF では出さない。
位置は、その絵文字の字である。

- メッセージ: `絵文字のカラーグリフの箱に背景の端がかかるため、平らにできません: <絵文字>`
- 段階とモジュール: PDF 出力（golem-typeset の `Golem.Typeset.Flatten` と `Golem.Typeset.Draw`）
- ADR: [root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- 段落の囲みの背景や行の中のコードの背景の端が、絵文字の途中にある。
- マスターページのパスの線が、絵文字を横切る。

### 直し方

背景か線が絵文字の箱の全体を覆うか、箱にかからないように、背景の範囲、線の位置、絵文字の位置を直す。
直せないなら、`color-glyphs` を消すか `"keep"` にする。

## G08141

絵文字のカラーグリフの箱に図版、グラデーションかほかの字が重なるため、平らにできません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.pdf]` に `color-glyphs = "flatten"` を書いた本で、絵文字のカラーグリフの地の CMYK を一つに決められない（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
絵文字のグリフの箱の下に、図版、グラデーションの塗り、ほかのグリフの描画が重なる。
ほかのグリフは、描いた字のインクの範囲で判定し、インクの範囲が分からない字のランは、どこにでもあるものとして重なるとする。
グリフごとに一つ出し、同じコードが続いても省かない。
組版は最後まで進めてほかの診断も集め、PDF は書き出さない。
印刷用 PDF を組むとき（`golem build` の PDF、`golem preflight`、ページを隠す命令がある本の `golem check`）に出し、HTML、EPUB、画面で読む PDF では出さない。
位置は、その絵文字の字である。

- メッセージ: `絵文字のカラーグリフの箱に図版、グラデーションかほかの字が重なるため、平らにできません: <絵文字>`
- 段階とモジュール: PDF 出力（golem-typeset の `Golem.Typeset.Flatten` と `Golem.Typeset.Draw`）
- ADR: [root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- 絵文字を、図版の上か、グラデーションで塗ったパスの上に置いた。
- 字詰めや負のアキで、絵文字が隣の字に重なる。

### 直し方

絵文字を図版、グラデーション、ほかの字から離す。
直せないなら、`color-glyphs` を消すか `"keep"` にする。

## G08142

絵文字のカラーグリフの下がトンボのレジストレーションの色のため、平らにできません

- 重大度: エラー
- 状態: 使用中

### 意味

`manifest.toml` の `[targets.pdf]` に `color-glyphs = "flatten"` を書いた本で、絵文字のカラーグリフの地の CMYK を一つに決められない（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
絵文字のグリフの箱の下で、最も後に塗ったものがトンボのレジストレーションの色（`Separation All`）である。
平坦化は地をプロセスカラーの CMYK として合成するので、この地とは合成できない。
グリフごとに一つ出し、同じコードが続いても省かない。
組版は最後まで進めてほかの診断も集め、PDF は書き出さない。
印刷用 PDF を組むとき（`golem build` の PDF、`golem preflight`、ページを隠す命令がある本の `golem check`）に出し、HTML、EPUB、画面で読む PDF では出さない。
位置は、その絵文字の字である。

- メッセージ: `絵文字のカラーグリフの下がトンボのレジストレーションの色のため、平らにできません: <絵文字>`
- 段階とモジュール: PDF 出力（golem-typeset の `Golem.Typeset.Flatten` と `Golem.Typeset.Draw`）
- ADR: [root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- 絵文字を、トンボの線の上に置いた。

### 直し方

絵文字をトンボの線から離す。
直せないなら、`color-glyphs` を消すか `"keep"` にする。

## G08143

名前付き PDF を書き出せません

- 重大度: エラー
- 状態: 使用中

### 意味

名前付き PDF の生成や、PDF とその対応表の公開中にファイルシステムの処理が失敗した。
診断には失敗したターゲットを記録する。
同じビルドで選んだほかの名前付き PDF の書き出しは続ける。
生成中の診断の位置はスタイルの先頭であり、公開中の診断の位置はマニフェストの該当する出力の `from` である。

- メッセージ: `pdf:<名前>: PDF を書き出せません: <理由>`
- 段階とモジュール: 出力（golem-typeset の `Golem.Typeset.Draw`、golem-driver の `Golem.Driver`）
- ADR: [root ADR 0689](adr/0689-build-multiple-named-pdf-outputs.md)

### 主な原因

- 出力先の親ディレクトリに書き込む権限がない。
- ファイルシステムの空き容量が足りない。

### 直し方

メッセージに示されたファイルシステムの状態を直して、もう一度ビルドする。

## G09001

プリフライトの設定に誤りがあります

- 重大度: エラー
- 状態: 使用中

### 意味

`golem preflight` が読むプリフライトの設定のファイルが TOML の文法に合わない。
ファイルは `--rules` で指したもの、指さなければプロジェクトのルートの `preflight.toml` である。
終わりを識別できる項目の後は解析を続け、ほかの構文エラー、未知のキー、値の誤りも報告する。
複数行の値の終わりを識別できない範囲は未検査として示す。
以前このコードで報告したファイル不在は [G09100](#g09100)、UTF-8 の誤りは [G09101](#g09101)、値の誤りは [G09102](#g09102)、未知のキーは [G09103](#g09103)、定義の衝突は [G09104](#g09104) に移る。
位置は、そのファイルの中の誤りの位置である。
このコードが出ると、PDF を組まずに終える。
重大度は、プリフライトの設定で変えられない。

- メッセージ: `TOML の誤りです: <理由>`。終わりを識別できない範囲には `未検査範囲` と検出済み件数も示す
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight.Rules`、golem-driver の `Golem.Driver`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)、[Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)

### 主な原因

- 引用符や括弧を閉じ忘れた。

### 直し方

メッセージが示す行の TOML の記法を直す。
未検査範囲があれば、閉じていない値を直してからもう一度検査する。

## G09002

フォントにグリフのない文字があります

- 重大度: プリフライトの設定による（print の既定はエラー）
- 状態: 使用中

### 意味

シェイピングの結果のグリフ番号が 0（.notdef）になった文字がある。
その文字は、PDF では空の箱などで表示される。
原稿の文字、番号の文字列、柱、ノンブル、目次と索引の文字列のすべてを対象とする。
符号位置とフォントのファイルの組ごとに一つにまとめ、JSON の `facts` に `code-point`、`font`、`pdf-pages`、`count` を書く。
位置は、その文字を含む原稿のブロックの位置である。

- メッセージ: `フォントにグリフのない文字です: U+<16 進数>「<文字>」（<フォントのパス>、PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 本文のフォントが、その文字（外字、絵文字、私用領域の文字など）を持っていない。
- 和文の文字を、欧文だけのフォントの役割で組んでいる。

### 直し方

その文字を持つフォントを `style.toml` の `[fonts]` の役割に書くか、原稿の文字を替える。
検査を外すときは、プリフライトの設定の `[glyph-missing]` の `severity` を `off` にする。
`warning` または `off` でほかにエラーがなければ、プリフライトの終了コードは 0 である。
入稿用の PDF を書く `golem build --profile prod` は、欠けた字を [G08100](#g08100) で報告して終了する。

## G09003

この設定では使えない形式のフォントです

- 重大度: プリフライトの設定による（print の既定は off）
- 状態: 使用中

### 意味

PDF に埋め込んだフォントの形式が、プリフライトの設定の `[font-formats]` の `allowed` にない。
形式は、`CFF ` の表を持つ OpenType を `cff`、`CFF2` の表を持つ OpenType を `cff2`、そのどちらでもないものを `truetype` とする（[golem-font ADR 0003](golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)）。
`cff2` のフォントは [G08019](#g08019) で PDF を組めないので、`allowed` に書けるが、この検査には現れない。
フォントのファイルごとに一つ出す。
位置は `style.toml` の先頭である。

- メッセージ: `この設定では使えない形式のフォントです: <パス>（<形式>）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 印刷所が、TrueType のフォントの入稿を受けない。

### 直し方

印刷所が受ける形式のフォントに替える。

## G09004

文字が小さすぎます

- 重大度: プリフライトの設定による（print の既定は警告）
- 状態: 使用中

### 意味

文字の大きさが、プリフライトの設定の `[type-size]` の `min-size` より小さい。
`multi-ink-only` が真なら、色が二つ以上の版を使う文字だけを対象とする。
版のずれで、小さな文字がにじむからである。
ルビと圏点も文字に含める。
大きさの出どころ、字の種類、色の組ごとに一つにまとめる。
大きさの出どころは、その文字の大きさを決めた `style.toml` の定義であり、段落スタイルか文字スタイルか見出しの `size`、`[page.grid]` の `font-size`（どの定義も `size` を書かずに組んだ文字。文字スタイルを `character-style` に指定しないか、`based-on` をたどっても `size` のない文字スタイルを指定した柱とノンブルを含む）、`[hidden-folio]` の `size` のどれかである。
`based-on` で `size` を引き継ぐスタイルの文字は、`size` を書いた引き継ぎ元の定義にまとめる。
字の種類は、親文字、ルビ、圏点のどれかである。
色は、スウォッチの名前である。
スウォッチを持たない文字は一つの組とする。
位置は、組の中で原稿の順に最初の文字を含む、原稿のテキストの位置である。
原稿のテキストを持たない文字は、それを生んだ要素の位置とする。
見出しの番号は見出し、目次の項目とリーダーはその見出し、リストの印はその段落、柱とノンブルは `style.toml` の先頭である。
diagnostics は、位置の原稿の順に並べる。
まとまりと位置は原稿と `style.toml` だけで決まり、改ページの位置では変わらない。
改ページで変わるのは、メッセージのページの列だけである。
diagnostic の事実（JSON の `facts`）に、大きさの出どころの `style.toml` のキー（`source`、`paragraph-styles.a.size` など）と字の種類（`part`、`base`、`ruby`、`kenten` のどれか）と、メッセージと同じ表記の大きさ（`size`、`1.41mm` など）を持つ。

- メッセージ: `文字が小さすぎます: <大きさ>（<min-size> 未満、<出どころ>、色 <スウォッチの名前>、PDF の <ページ> ページ目）`（例: `文字が小さすぎます: 1.41mm（1.76mm 未満、段落スタイル a の size、色 rich、PDF の 1 ページ目）`）。`<出どころ>` は `段落スタイル a の size`、`文字スタイル b の size のルビ`、`[headings.1] の size の圏点`、`[page.grid] の font-size` のように書く。スウォッチを持たない文字の色は `なし` と書く
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)、[golem-cli ADR 0008](golem-cli/adr/0008-g0904-by-size-source-and-colour.md)（まとめの単位と位置）

### 主な原因

- 小さなルビや注を、複数の版を使う色（リッチブラックなど）で組んでいる。

### 直し方

メッセージが示す出どころの定義の `size` を大きくするか、色を一つの版（K だけなど）にする。

## G09005

図版を PDF に置けません

- 重大度: プリフライトの設定による（print の既定はエラー）
- 状態: 廃止

### 意味

廃止した。
`@figure` の画像のファイルはあるが、JPEG か PNG として読めない図版を `golem preflight` が報告するコードだった。
置けない図版は `golem build` と `golem preflight` のどちらでも [G08010](#g08010) のエラーになり、PDF を作れなければプリフライトは何も検査しないので、このコードは出なくなった。
`preflight.toml` の `image-unplaceable` は、知らないキー（[G09103](#g09103)）になった。

- メッセージ: `図版を PDF に置けません: <パス>（<理由>）`
- 段階とモジュール: プリフライト（golem-preflight）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)（定めた）、[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)（使わなくした）

### 直し方

[G08010](#g08010) を見る。
`preflight.toml` に `image-unplaceable` を書いていれば消す。

## G09006

図版の実効の解像度が足りません

- 重大度: プリフライトの設定による（print では 150ppi 未満がエラー、300ppi 未満が警告）
- 状態: 使用中

### 意味

画像の実効の解像度が、その画像の種類の `warning-below` か `error-below` を下回る。
実効の解像度は、画素数を紙面に置いた大きさ（インチ）で割った値で、縦と横の小さいほうを、小数点以下を切り捨てて使う。
画像の種類は、一ビットのグレーを `bitmap`、ほかのグレーを `gray`、RGB と CMYK とパレットを `color` とする。
`error-below` を下回ればエラー、そうでなく `warning-below` を下回れば警告である。
`@figure` ごとに一つ出し、JSON の `facts` に `ppi`、`limit`、`pixels`、`pdf-pages` を書く。

- メッセージ: `図版の実効の解像度が足りません: <パス>（<ppi>ppi、<しきい値>ppi 未満、PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 画面用の小さな画像を、紙面に大きく置いた。

### 直し方

画素数の多い画像に替えるか、紙面に置く大きさを小さくする。

## G09007

図版の実効の解像度が高すぎます

- 重大度: プリフライトの設定による（print の既定は off）
- 状態: 使用中

### 意味

画像の実効の解像度が、その画像の種類の上限（`[image-resolution-max]` の `color-max`、`gray-max`、`bitmap-max`）を超える。
PDF の大きさを抑えたい入稿先のための検査である。
`@figure` ごとに一つ出す。

- メッセージ: `図版の実効の解像度が高すぎます: <パス>（<ppi>ppi、<しきい値>ppi 超）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 撮影したままの大きな画像を、紙面に小さく置いた。

### 直し方

Golem は画像を縮小しないので、画像のファイルを小さく作り直す。

## G09008

この設定では使えない色空間の図版です

- 重大度: プリフライトの設定による（print の既定は警告）
- 状態: 使用中

### 意味

画像の色空間が、プリフライトの設定の `[image-color-space]` の `allowed` にない。
色空間は、グレーを `gray`、RGB とパレットを `rgb`、CMYK を `cmyk` とする。
PDF の図版では、ICC プロファイルの色空間を成分の数で `gray`（1）、`rgb`（3）、`cmyk`（4）とし、それ以外の成分の数のものを `icc`、Lab を `lab` とする。
SVG の図版は `rgb` である。
`@figure` ごとに一つ出す。
PDF の図版で許さない色空間が二つ以上あれば、一つの diagnostic に `、` で並べる。

- メッセージ: `この設定では使えない色空間の図版です: <パス>（<色空間>）。Golem は画像の色を変換しないので、CMYK に変換した画像に替えます`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- RGB の画像を使った。PDF/X-4 は RGB の画像を許すが、日本の印刷所の多くは CMYK の入稿を求める。

### 直し方

画像を、印刷所の求める条件で CMYK に変換して置き換える。

## G09009

出力インテントと違う ICC プロファイルを持つ CMYK の図版です

- 重大度: プリフライトの設定による（print の既定は警告）
- 状態: 使用中

### 意味

CMYK の画像が ICC プロファイルを埋め込んでおり、そのバイト列が `style.toml` の `[color] intent` のファイルのバイト列と違う。
同じ特性の別のバージョンのプロファイルも、違うとみなす。
`[color] intent` がなければ、何も出さない。
`@figure` ごとに一つ出す。

- メッセージ: `出力インテントと違う ICC プロファイルを持つ CMYK の図版です: <パス>。印刷の工程で色が変換されることがあります`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 出力インテントと違う条件で、画像を CMYK に変換した。

### 直し方

出力インテントと同じプロファイルで画像を変換し直す。

## G09010

塗り足しの幅が足りません

- 重大度: プリフライトの設定による（print の既定はエラー、3mm 未満）
- 状態: 使用中

### 意味

`style.toml` の `[page] bleed` が、プリフライトの設定の `[bleed-size]` の `min` より小さい。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `塗り足しの幅が足りません: <bleed>（<min> 以上にします）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- `style.toml` の `[page]` に `bleed` を書いていない。`golem new` の雛形は書かない。

### 直し方

`style.toml` の `[page]` に `bleed = "3mm"` のように書く。

## G09011

図版が仕上がりの線の近くにあり、塗り足しまで届いていません

- 重大度: プリフライトの設定による（print の既定はエラー、3mm）
- 状態: 使用中

### 意味

画像のどれかの辺が、仕上がりの線の内側に `[bleed-trim-hazard]` の `distance` 未満まで近づいているか、仕上がりの線を越えているが塗り足しの線まで届いていない。
辺から仕上がりの線までの距離を、内側を正として e とすると、`-<bleed> < e < <distance>` のときである。
仕上がりの線ちょうど（e = 0）の辺は、塗り足しが 0 でも対象とする。
`@figure` ごとに一つ出す。
v1 の図版は版面の中に置くので、版面の余白が `distance` 以上ある本では何も出さない。

左右固定モードでは、横方向の辺を「左」「右」と表示する。
検査順は天、地、左、右であり、距離、しきい値、重大度は変えない（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。

- メッセージ: `図版が仕上がりの線の近くにあり、塗り足しまで届いていません: <パス>（<辺>、仕上がりの線から <e>、PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 版面の余白が狭い。

### 直し方

版面の余白を広げるか、図版を小さくする。

## G09012

文字が仕上がりの線に近すぎます

- 重大度: プリフライトの設定による（print の既定は警告、3mm）
- 状態: 使用中

### 意味

文字の行の範囲か線の範囲が、仕上がりの線から `[live-area]` の `distance` だけ内側の矩形（安全域）からはみ出す。
文字の行の範囲は、行頭から行末まで、文字の大きさの高さである。
トンボは対象にしない。
要素の種類と辺の組ごとに一つにまとめるので、柱とノンブルは一つになる。
位置は、本文の行では原稿のブロック、柱とノンブルでは `style.toml` の先頭である。

左右固定モードでは、横方向の辺を「左」「右」と表示する。
検査順は天、地、左、右であり、距離、しきい値、重大度は変えない（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。

テキストフレームの行がのどを越え、そのページに見開きの相手のページがあるときは、その行と、その行の下線と打ち消し線について、のどの辺を測らない（[root ADR 0492](adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md)）。
行の範囲の一部がのどの辺より外にあれば、行はのどを越える。
のどを越えた行は相手のページにも描かれ、相手のページに描いた行は、そのページの天、地、小口の辺で測る。
のどを越えないフレームの行、相手のページの無いページ（1 ページ目、相手の無い最後のページ、左右固定モードのページ）の行、フレームの行でない行は、今のとおりのどの辺も測る。

- メッセージ: `文字が仕上がりの線に近すぎます: <要素>（<辺>、仕上がりの線から <距離>、PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)、[root ADR 0492](adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md)

### 主な原因

- `[masters]` の柱かノンブルの位置が、仕上がりの線に近い。
- 版面の余白が狭い。
- 段落スタイルか見出しの罫線を、`start-indent`、`end-indent`、`keep-in-column = false` で仕上がりの線の近くまで出した（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。
- テキストフレームを、1 ページ目か相手の無い最後のページで、のどの外へはみ出させた。

### 直し方

版面の位置か、柱とノンブルの位置を仕上がりの線から離す。

## G09013

行が行長からはみ出しています

- 重大度: プリフライトの設定による（print の既定は警告）
- 状態: 使用中

### 意味

行分割が、行長に収められなかった行を残した。
Knuth-Plass の行分割は、最後の段で行長を超える行を許す。
描いた行ごとに一つ出す。
量と位置は [G07105](#g07105) と同じである。
量は、行の自然な幅から縮みの合計（字形の圧縮を含む）と行長を引いた量で、mm で小数点以下 2 桁に切り上げて書く。
位置は、終わりが行長を超える最初の箱の最初の字で、その箱が原稿にない字なら、その行を含む原稿のブロックである。
同じ行を、`golem build` と `golem preflight` が [G07105](#g07105) の警告で報告する。
`golem preflight` では、二つが同じ位置、同じメッセージ、同じ事実で並ぶ。

- メッセージ: `行が行長から <量> はみ出しています（PDF の <ページ> ページ目）`（例: `行が行長から 1.24mm はみ出しています（PDF の 1 ページ目）`）。事実の `overfull` は、メッセージと同じ表記の `<量>` である
- 段階とモジュール: プリフライト（golem-typeset の `Golem.Typeset`、golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)、[docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)

### 主な原因

- 分割できない長い語や URL がある。
- 行長が短い。

### 直し方

語を分けられるようにするか、文を書き換える。
検査を外すときは、プリフライトの設定の `[overfull-lines]` の `severity` を `off` にする。
ただし、同じ行は [G07105](#g07105) の警告で報告される。

## G09014

PDF/X-4 の要件を満たしていません

- 重大度: プリフライトの設定による（print の既定はエラー）
- 状態: 使用中

### 意味

組んだ PDF に ISO 15930-7:2010 の要件に対する違反があるか、特定の要件を検査できない箇所がある。
対応する条項と、分かる範囲で PDF のオブジェクト番号とページ番号を示す。
フォントの埋め込み違反は [G09019](#g09019) が出す（[root ADR 0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。

`style.toml` に `[color] intent` がないときは、設定の不足を一つだけ出す。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
検査の範囲は [golem-pdf の仕様](golem-pdf/specifications.md#pdfx-4-の検査) に記す。

- メッセージ: `PDF/X-4 の要件を満たしていません: <要件>（<詳細>）` または `PDF/X-4 の要件を検査できませんでした: <要件>（<詳細>）`。条項や PDF 内の位置が分かれば末尾に示す
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.X4`、golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)、[golem-pdf ADR 0016](golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md)

### 主な原因

- `style.toml` の `[color]` に `intent` を書いていない。`golem new` の雛形は書かない。

### 直し方

印刷所が指定する ICC プロファイルを置き、`style.toml` の `[color]` に `intent` を書く。
入稿の前には、商用のプリフライトでも確かめる。

## G09015

色の総インキ量が多すぎます

- 重大度: プリフライトの設定による（print の既定は警告、350%）
- 状態: 使用中

### 意味

紙面で使った色（文字と地の色）のスウォッチの C、M、Y、K の値の和が、`[ink-coverage]` の `max` を超える。
スウォッチごとに一つ出す。
画像の画素は検査しない。
位置は `style.toml` の先頭である。

- メッセージ: `色の総インキ量が多すぎます: <スウォッチの名前>（<和>%、<max>% 超）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- リッチブラック（C、M、Y、K をすべて重ねた黒）のスウォッチを使った。

### 直し方

スウォッチの値を下げる。

## G09016

ページ数が指定の倍数ではありません

- 重大度: プリフライトの設定による（print の既定は off）
- 状態: 使用中

### 意味

PDF のページ数が、`[page-count]` の `multiple-of` の倍数でない。
折の単位（16 ページなど）で台割を組む印刷所のための検査である。
位置は `manifest.toml` の先頭である。

- メッセージ: `ページ数が <multiple-of> の倍数ではありません: <ページ数>（あと <差> ページ）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- 原稿の量が、折の単位にそろっていない。

### 直し方

白ページや奥付の位置を調整して、ページ数をそろえる。

## G09017

空白のページがあります

- 重大度: プリフライトの設定による（print の既定は off）
- 状態: 使用中

### 意味

マスターページの要素（柱、ノンブル）のほかに、何も描かないページがある。
すべての空白のページを一つにまとめる。
Golem は右起こしの改ページで空白のページを意図して作るので、既定では検査しない。
位置は `manifest.toml` の先頭である。

- メッセージ: `空白のページです（PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-typeset の `Golem.Typeset`、golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- `page-break = "recto"` の見出しの前のページが空いた。
- 改ページを重ねた。

### 直し方

意図した空白なら、そのままでよい。
そうでなければ、改ページを見直す。

## G09018

線が細すぎます

- 重大度: プリフライトの設定による（print の既定は警告、0.1mm 未満）
- 状態: 使用中

### 意味

Golem が描く線（表の罫線と、脚注の前の罫線）の太さが、`[stroke-weight]` の `min` より細い。
トンボの線は対象にしない。
線の種類ごとに一つ出す。
v1 の表の罫線（0.6pt と 0.3pt）は、既定の 0.1mm より太い。
脚注の前の罫線の太さは `[notes.rule]` の `weight` で決まり、既定の 0.3pt は 0.1mm より太い（[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。
位置は `style.toml` の先頭である。

- メッセージ: `線が細すぎます: <線の種類>（<太さ>、<min> 未満、PDF の <ページ> ページ目）`（例: 0.06mm の表の罫線は `線が細すぎます: 表の罫線（0.06mm、0.10mm 未満、PDF の 1 ページ目）`）
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight`）
- ADR: [golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)

### 主な原因

- プリフライトの設定の `min` を、Golem の罫線より太くした。
- `[notes.rule]` の `weight` を、`min` より細くした。

### 直し方

印刷所の求める太さを確かめる。

## G09019

フォントを埋め込んでいません

- 重大度: プリフライトの設定による（basic と print の既定はエラー）
- 状態: 使用中

### 意味

フォントを埋め込まずに使用した。
出力インテントの指定があるときは、ISO 15930-7:2010 の 6.5.1 に従い、印刷要素で使うフォントを調べる。
テキスト描画モード 3 だけで使うフォントには埋め込み違反を出さない。
出力インテントの指定がなければ、フォントの記述子が `FontFile`、`FontFile2`、`FontFile3` のどれも持たない場合に出す。
フォント名ごとに一つ出す。

位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
JSON はフォント名を `font` に出す。
PDF/X-4 の埋め込み違反なら、G09014 と同じく条項と分かる範囲の PDF 内の位置も出す。

- メッセージ: `フォントを埋め込んでいません: <フォント名>`。条項や PDF 内の位置が分かれば末尾に示す
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.Paint` と `Golem.Pdf.X4`、golem-preflight の `Golem.Preflight`）
- ADR: [root ADR 0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)、[golem-pdf ADR 0016](golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md)

### 主な原因

- Golem の誤り。

### 直し方

再現する原稿とともに、Golem の誤りとして報告する。

## G09020

特色の色空間があります

- 重大度: プリフライトの設定による（print の既定はエラー、basic の既定は off）
- 状態: 使用中

### 意味

組んだ PDF のオブジェクトに、特色の色材を持つ `Separation` か `DeviceN` の色空間がある。
色材の名前が `All`、`None`、`Cyan`、`Magenta`、`Yellow`、`Black` のものは数えない。
ページで使われているかは問わない。
golem-pdf の `Golem.Pdf.spotColorants` が、書く前の PDF のすべてのオブジェクトを検査する。
色材の名前ごとに一つ、見つけた順に出す。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
事実は `colorant`（色材の名前）である。
`[spot-colors].allowed` に色材名と用途の両方が一致する組があれば、その色材は許可する。
許可リストの既定は空である。

- メッセージ: `特色の色空間があります: <色材の名前>`
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.Paint`、golem-preflight の `Golem.Preflight`）
- ADR: [docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)、[root ADR 0660](adr/0660-print-plate-contract.md)

### 主な原因

- 印刷用 PDF に書いた色材の名前と用途が、入稿先と合意した許可リストにない。

### 直し方

発注先に色材名と用途を確かめる。
使用できる組はプリフライト設定の `[spot-colors].allowed` に `{name = "版名", role = "用途"}` の配列で書く。

## G09021

C、M、Y の版に出る色があります

- 重大度: プリフライトの設定による（basic と print の既定は off）
- 状態: 使用中

### 意味

墨一色で刷る本のための検査である。
ページの内容のストリームの塗りか線の色に、C、M、Y の版に出るものがある。
golem-pdf の `Golem.Pdf.paintsOf` が、書く前の PDF のページの内容のストリームの色の演算子と色空間を読む。
次の色を数える。

- `DeviceCMYK` で、C、M、Y の成分のどれかが 0 でない色。
- `ICCBased` の 4 成分で、初めの三つの成分のどれかが 0 でない色。
- `DeviceRGB`、`ICCBased` の 3 成分、`Lab`、`Pattern`、`Indexed`、`DeviceN`、`All` でない `Separation` の色。成分の値によらない。

`DeviceGray`、`ICCBased` の 1 成分、`Separation` の `All` は数えない。
Form XObject の中の色（PDF と SVG の図版）と画像も数えない。
図版の色空間は [G09008](#g09008) が受け持つので、墨一色の本では `[image-color-space]` の `allowed` を `["gray"]` にする。
色空間と成分の組ごとに一つ、最初に現れた順に出す。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。
事実は `color`（メッセージの色の文字列）と `pdf-pages` である。

- メッセージ: `C、M、Y の版に出る色があります: <色>（PDF の <ページ> ページ目）`。`<色>` は `DeviceCMYK 0.2 0 0 1` のように色空間と成分を空白でつなぐ。値の等しいスウォッチが紙面で使われていれば、`accent、DeviceCMYK 0.2 0 0 1` のようにスウォッチの名前を前に付ける
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.Paint`、golem-preflight の `Golem.Preflight`）
- ADR: [docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)

### 主な原因

- 墨一色の本で、C、M、Y の成分を持つスウォッチを文字、罫線、地の色に使った。

### 直し方

スウォッチを墨だけの値（`cmyk = [0, 0, 0, 100]` など）に直す。

## G09100

明示したプリフライトの設定ファイルがありません

- 重大度: エラー
- 状態: 使用中

### 意味

`--rules` に渡したファイルが存在しない。
引数を省略してプロジェクトの `preflight.toml` がない場合は、組み込みの設定を使う。
このエラーが出た実行では PDF を組まない。

- メッセージ: `プリフライトの設定のファイルがありません: <パス>`
- 段階とモジュール: プリフライト（golem-driver の `Golem.Driver`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)

### 主な原因

`--rules` のパスを書き違えた。

### 直し方

ファイルの場所を確認し、`--rules` のパスを直す。

## G09101

プリフライトの設定ファイルを UTF-8 で読めません

- 重大度: エラー
- 状態: 使用中

### 意味

設定のファイルに UTF-8 として読めないバイトがある。
このエラーが出た実行では PDF を組まない。

- メッセージ: `プリフライトの設定のファイルが UTF-8 として読めません: <パス>`
- 段階とモジュール: プリフライト（golem-driver の `Golem.Driver`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)

### 主な原因

設定のファイルが UTF-8 以外の符号化で保存されている。

### 直し方

設定のファイルを UTF-8 で保存し直す。

## G09102

プリフライトの設定の値が正しくありません

- 重大度: エラー
- 状態: 使用中

### 意味

知っているキーの値がスキーマの型や語彙に合わないか、長さの書き方が誤っている。
負の自然数は [G02103](#g02103) を優先する。
範囲の外の整数は [G09105](#g09105)、`warning-below` より大きい `error-below` は [G09106](#g09106) である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
位置は値の位置である。
このエラーが出た実行では PDF を組まない。

- メッセージ: `<キー> の値が正しくありません: <値>（<理由>）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight.Rules`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（範囲の外の整数を G09105 に、`error-below` と `warning-below` の大小を G09106 に移した）

### 主な原因

`severity` に `notice` を書いたか、長さに `zw` を使った。

### 直し方

メッセージが示すキーの値を直す。

## G09103

プリフライトの設定に知らないキーがあります

- 重大度: エラー
- 状態: 使用中

### 意味

設定のファイルにスキーマが知らないキーがある。
位置はそのキーの位置である。
このエラーが出た実行では PDF を組まない。

- メッセージ: `知らないキーです: <キー>`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight.Rules`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)

### 主な原因

キーの名前を書き違えた。

### 直し方

利用者のマニュアルの付録 D にあるキーの名前に直す。

## G09104

プリフライトの設定の定義が衝突しています

- 重大度: エラー
- 状態: 使用中

### 意味

TOML のキーかテーブルを二度定義した。
位置は再定義した箇所である。
このエラーが出た実行では PDF を組まない。

- メッセージ: `TOML の定義が衝突しています: <理由>`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight.Rules`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)

### 主な原因

同じキーかテーブルを繰り返し書いた。

### 直し方

重複した定義を一つにまとめる。

## G09105

プリフライトの設定の整数が範囲の外です

- 重大度: エラー
- 状態: 使用中

### 意味

プリフライトの設定の整数のしきい値が、許す範囲の外にある。
整数は、キーごとの下限（0 か 1）以上、1,000,000 以下である。
下限は、`page-count.multiple-of` で 1、ほかのキーで 0 である。
負の数は、このコードではなく [G02103](#g02103) である。
位置は値の位置である。
このエラーが出た実行では PDF を組まない。

- メッセージ: `<キー> の値が正しくありません: <値>（<下限> 以上の整数にします）`。1,000,000 を超えれば、理由は `大きすぎます` である。
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight.Rules`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（G09102 から分けた）

### 主な原因

`page-count.multiple-of` に 0 を書いたか、しきい値に 1,000,000 を超える数を書いた。

### 直し方

メッセージが示すキーの値を、範囲の中の整数に直す。

## G09106

プリフライトの設定の error-below が warning-below より大きいです

- 重大度: エラー
- 状態: 使用中

### 意味

`image-resolution` の表の `error-below` が、0 でない `warning-below` より大きい。
`warning-below` が 0 なら、警告を出さないので、このコードにはしない。
書かなかったほうの値は、`based-on` の設定から引き継いだ値で比べる。
位置は、その表の位置である。
このエラーが出た実行では PDF を組まない。

- メッセージ: `<キー>.error-below の値が正しくありません: <値>（warning-below の <値> より大きくできません）`
- 段階とモジュール: プリフライト（golem-preflight の `Golem.Preflight.Rules`）
- ADR: [Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)（G09102 から分けた）

### 主な原因

エラーにする解像度と警告にする解像度を、取り違えて書いた。

### 直し方

`error-below` を `warning-below` 以下にする。

## G09107

この設定では使えない色空間の画像がページにあります

- 重大度: プリフライトの設定による（basic の既定は off、print の既定は warning）
- 状態: 使用中

### 意味

ページの内容のストリームが直に描く画像（図版の一覧に無いもの）の色空間が、`preflight.toml` の `[image-color-space]` の `allowed` に無い（`page-image-color-space` の検査）。
画像で描く絵文字のカラーグリフ（`color-glyphs = "keep"`）がこれに当たる。
Indexed の画像は、基底の色空間で判定する。
色空間ごとに一つ、最初に現れた順に出す。
事実は `color-space` と `pdf-pages` である。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `この設定では使えない色空間の画像がページにあります: <色空間>（PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.Paint`、golem-preflight の `Golem.Preflight`）
- ADR: [root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- 画像で描く絵文字を、`color-glyphs` を書かずに印刷用 PDF に組んだ。

### 直し方

`manifest.toml` の `[targets.pdf]` に `color-glyphs = "flatten"` を書く。
画面で読むための本なら、`screen` の設定で検査する。

## G09108

ページに RGB の色があります

- 重大度: プリフライトの設定による（basic の既定は off、print の既定は warning）
- 状態: 使用中

### 意味

ページの内容のストリームの塗りか線が、DeviceRGB、CalRGB、3 成分の ICCBased の色空間を使う（`page-rgb-paint` の検査）。
ベクトルで描く絵文字のカラーグリフ（`color-glyphs = "keep"`）がこれに当たる。
Form XObject の中（図版）は [G09008](#g09008) が受け持つので、読まない。
[G09021](#g09021) とは原因が違うので、同じ塗りで両方が出る。
色空間ごとに一つ、最初に現れた順に出す。
事実は `color-space` と `pdf-pages` である。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `ページに RGB の色があります: <色空間>（PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.Paint`、golem-preflight の `Golem.Preflight`）
- ADR: [root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- ベクトルで描く絵文字を、`color-glyphs` を書かずに印刷用 PDF に組んだ。

### 直し方

`manifest.toml` の `[targets.pdf]` に `color-glyphs = "flatten"` を書く。

## G09109

透明を使っています

- 重大度: プリフライトの設定による（basic と print の既定は off）
- 状態: 使用中

### 意味

図版かページの内容に、画像かグラフィックス状態の soft mask、1 より小さい `ca` か `CA`、`Normal` と `Compatible` のほかの描画モードがある（`transparency` の検査）。
透明の種類ごとに一つ、最初に現れた順に出す。
`basic` と `print` のどちらでも既定は off なので、透明を拒む印刷所に入稿するときに `preflight.toml` で `warning` か `error` にする。
事実は `transparency` と `pdf-pages` である。
位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。

- メッセージ: `透明を使っています: <種類>（PDF の <ページ> ページ目）`
- 段階とモジュール: プリフライト（golem-pdf の `Golem.Pdf.Paint`、golem-preflight の `Golem.Preflight`）
- ADR: [root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)

### 主な原因

- アルファを持つ PNG の図版や、不透明度を指定した図版を置いた。
- 絵文字のカラーグリフを `color-glyphs = "keep"` で描いた。

### 直し方

絵文字は `color-glyphs = "flatten"` で平坦にする。
図版は、透明を含まない形に書き出し直す。

## G09110

名前付き PDF の出力形式を確認できません

- 重大度: エラー
- 状態: 使用中

### 意味

名前付き PDF のプリフライトで、書き出した PDF の版と適合宣言を解決した出力設定と照合できなかった。
位置はマニフェストの該当する出力の `from` である。

- メッセージ: `pdf:<名前>: 書き出した PDF の版または適合宣言が解決した出力形式に一致しません: <形式>` など
- 段階とモジュール: プリフライト（golem-driver の `Golem.Driver`）
- ADR: [root ADR 0689](adr/0689-build-multiple-named-pdf-outputs.md)

### 主な原因

- PDF の構造や文書メタデータを読み戻せない。
- PDF の版、出力インテント、または文書メタデータの適合宣言が解決した設定と異なる。

### 直し方

出力設定と診断を添えてメンテナーに報告する。

## G10001

Markdown の入力を UTF-8 として読めません

- 重大度: エラー
- 状態: 使用中

### 意味

`golem import markdown` の入力に、UTF-8 として読めないバイトがあった。
位置は、読めない最初のバイトである。
このエラーが出た実行では、出力のファイルを書かない。

- メッセージ: `入力を UTF-8 として読めません`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

Shift_JIS など、UTF-8 でない文字コードで保存した Markdown を渡した。

### 直し方

Markdown を UTF-8 で保存し直してから、もう一度変換する。

## G10002

取り消し線を、中身の文字だけにしました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、Markdown の取り消し線（`~~文字~~`）を、中身の文字だけにした。
Golem には取り消し線が無いためである。
位置は、取り消し線の始まりの `~` である。

- メッセージ: `取り消し線を、中身の文字だけにしました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

Markdown に取り消し線があった。

### 直し方

取り消した文字を残すかどうかを決め、変換した原稿を直す。
残さないなら、その文字を消す。

## G10003

段落の中の画像を、代替テキストにしました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、`@figure` にしない画像を、その代替テキストにした。
`@figure` になるのは、段落にただ一つ置いた画像だけである。
文の中、見出し、表のセル、リンクの文字の中の画像と、引用と脚注の中の画像は、代替テキストになる。
位置は、画像の `!` である。

- メッセージ: `段落の中の画像を、代替テキストにしました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

アイコンなどの画像を、文の中に置いていた。
引用や脚注の中に、画像を置いていた。

### 直し方

図として残すなら、変換した原稿に `@figure` を書く。
文字のままでよければ、直さなくてよい。

## G10004

HTML を、文字のまま置きました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、Markdown の中の HTML を、エスケープした文字のまま置いた。
`<ruby>` のルビのほかの HTML は、Golem の要素にしない。
インラインの HTML はタグごとに、HTML のブロックはブロックごとに出る。
位置は、タグかブロックの始まりである。

- メッセージ: `HTML を、文字のまま置きました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

Markdown に HTML のタグやコメントを書いていた。

### 直し方

変換した原稿で、タグの文字を消すか、Golem のコマンドに書き換える。

## G10005

引用の中の段落でないブロックを、引用でないブロックにしました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、引用の中の見出し、リスト、コードブロックなどを、引用でないブロックとして置いた。
引用は、段落ごとに `@style quote` を付けて表すためである。
位置は、そのブロックの始まりである。

- メッセージ: `引用の中の段落でないブロックを、引用でないブロックにしました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

引用の中に、段落でないブロックを書いていた。

### 直し方

引用として組みたいなら、変換した原稿でそのブロックの書き方を変える。

## G10006

入れ子の引用を、一段の引用にしました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、引用の中の引用を、外の引用と同じ一段の引用にした。
位置は、内側の引用の始まりである。

- メッセージ: `入れ子の引用を、一段の引用にしました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

`> >` のように、引用を入れ子にしていた。

### 直し方

引用の深さを組みで表したいなら、変換した原稿にスタイルを足す。

## G10007

コードブロックの中の ``` で始まる行の前に、空白を足しました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、コードブロックの中の ```` ``` ```` で始まる行の前に、空白を一つ足した。
その行のままでは、Golem のコードブロックを閉じてしまうためである。
足した行ごとに出る。
位置は、その行の始まりである。

- メッセージ: ``コードブロックの中の ``` で始まる行の前に、空白を足しました``
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

囲みの長いコードブロック（````` ```` ````` で囲んだものなど）の中に、```` ``` ```` で始まる行があった。

### 直し方

空白の足された行でよければ、直さなくてよい。
空白を除きたいなら、その行の書き方を変える。

## G10008

脚注の定義の中の段落でないブロックを落としました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、脚注の定義の中の見出し、リスト、コードブロックなどを落とした。
脚注は、段落だけを持つ `@note` にするためである。
位置は、落としたブロックの始まりである。

- メッセージ: `脚注の定義の中の段落でないブロックを落としました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

脚注の定義の中に、段落でないブロックを書いていた。

### 直し方

落とした中身が要るなら、変換した原稿の `@note` に文で書き足す。

## G10009

どこからも参照されない脚注の定義を落としました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、本文から参照されない脚注の定義を落とした。
同じラベルの二つめ以降の定義も、参照されない定義として落とす。
位置は、定義の始まりである。

- メッセージ: `どこからも参照されない脚注の定義を落としました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

参照を消した後に、脚注の定義が残っていた。
脚注のラベルを書き違えていた。

### 直し方

脚注が要るなら、変換した原稿の本文に `[note fn-<番号>]` を書き、`@note` を足す。

## G10010

同じ脚注の二つめ以降の参照を落としました

- 重大度: 警告
- 状態: 使用中

### 意味

`golem import markdown` が、同じ脚注への二つめ以降の参照を落とした。
Golem の脚注は、一つの参照に一つの本文を持つためである。
位置は、落とした参照の `[` である。

- メッセージ: `同じ脚注の二つめ以降の参照を落としました`
- 段階とモジュール: Markdown の読み込み（golem-markdown の `Golem.Markdown.Import`）
- ADR: [root ADR 0607](adr/0607-import-markdown-as-golem-source.md)

### 主な原因

一つの脚注を、本文の何か所からも参照していた。

### 直し方

二つめ以降の箇所にも注が要るなら、変換した原稿に別の `@note` を足す。
