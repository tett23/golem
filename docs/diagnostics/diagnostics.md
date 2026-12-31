# diagnostic のコード

Golem が出す diagnostic のコード（`G01001` など）は、`docs/diagnostics/` の文書が一つずつ説明する。
diagnostic は、コードと一行のメッセージだけを出す。
コードが何を表し、どう直せばよいかを、ここで引けるようにする。
この文書は、すべてのコードに共通する決まり（節の形、番号の区分、お知らせ、情報、使っていない番号）を書く。
各コードの節は、上 2 桁の段階ごとの文書に置く。

| 文書 | コード |
| --- | --- |
| [e01.md](e01.md) から [e07.md](e07.md) | `E01` から `E07` で始まる Emet のコード |
| [01.md](01.md) から [10.md](10.md) | `G01` から `G10` で始まるコード |

`golem explain <コード>` は、そのコードの節をそのまま表示する（[golem-cli ADR 0005](../golem-cli/adr/0005-explain-diagnostic-codes.md)）。
LSP の diagnostic の `codeDescription` は、GitHub の上のその節を指す。

プラグインが出す diagnostic のコードは、これらの文書の対象外である。
プラグインのコードは `<プラグインの宣言の名前>/<英小文字で始まり、英小文字、数字、- だけからなる列>` の形で（[docs/adr/0108](../adr/0108-plugin-diagnostic-codes-and-spans.md)、[docs/adr/0139](../adr/0139-plugin-diagnostic-code-starts-with-letter.md)）、後ろの部分はプラグインが決めるので、プラグインの文書を参照する。

コードは、以前は `G` と 4 桁の数字だった（[docs/adr/0061](../adr/0061-five-digit-diagnostic-codes.md)）。
4 桁のコードは廃止したので、`golem explain` も `silence-notices` と `silence-info` も受け付けない。
監査の記録（`docs/audits/`）など、コミットの後に書き換えない文書には、4 桁のコードが残っている。
4 桁のコードは、段階の 2 桁と番号の 2 桁のあいだに `0` を一つ足して読み替える（`G0258` は `G02058`、`G0910` は `G09010`）。

## 節の形

各コードの節は、`## G01001` の見出しから始まる。
節は、コードの上 2 桁の段階の文書に置く。
`G` のコードは `G` を除いた 2 桁の名前の文書（`G02003` は `02.md`）に、`E` のコードは `e` と 2 桁の名前の文書（`E05108` は `e05.md`）に置く。
見出しにはコードだけを書くので、節の URL は `docs/diagnostics/01.md#g01001` になる。
段階の文書は、段階を名指す `# ` の題と、この文書へのリンクで始まり、その後にコードの節を並べる。
節は次のものを、この順に持つ。

- **題**：見出しの次の段落。一行で書き、`golem explain` の一覧に使う。
- **重大度**：`- 重大度:` の行。エラー、警告、dev では警告、prod ではエラー、お知らせ、情報、プリフライトの設定による、のいずれかを書く。プリフライトの設定によるコードには、括弧で組み込みの設定 `print` の既定を添える（[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)）。エラーが一つでもあれば、ビルドは失敗し、終了コードは 1 になる。お知らせは終了コードに影響せず、`manifest.toml` の `[diagnostics]` の `silence-notices` と、コマンドの `--no-notices` で抑制できる（[golem-syntax ADR 0002](../golem-syntax/adr/0002-notice-severity.md)）。情報は、コマンドに `--verbose`（`-v`）を付けたときだけ出す。終了コードと出力に影響せず、`[diagnostics]` の `silence-info` で止められ、`silence-notices` と `--no-notices` の対象ではない（[docs/adr/0104](../adr/0104-info-severity.md)）。
- **状態**：`- 状態:` の行。使用中か廃止を書く。
- **意味**：`### 意味` の小見出し。いつ出るかを書き、メッセージの文言、段階とモジュール、ADR を添える。メッセージの引数を埋める部分は `<名前>` のように書く。番号を書いた ADR が見つからないコードは「ADR なし」とし、番号に触れているだけの ADR があれば併記する。
- **主な原因**：`### 主な原因` の小見出し。よくある原因を書く。廃止したコードでは省ける。
- **直し方**：`### 直し方` の小見出し。廃止したコードでは、代わりの書き方を書く。

各文書の中で、節はコードの昇順に並べる。
golem をビルドするときに `docs/diagnostics/` の文書を埋め込み、節の形と、節がコードの段階の文書にあることを検査する。
この文書には、コードの節を置かない。
形の崩れた文書では、golem をビルドできない。

ソースで使っているコードがすべて状態「使用中」で載っていること、状態「使用中」のコードがすべてソースで使われていること、重大度が `profileDependentCodes` と `noticeCodes` と `infoCodes` と `preflightCodes` に合うことは、golem-driver のテスト（`modules/golem-driver/test/Main.hs`）が確かめる。
新しいコードを足すときは、同じ変更でその段階の文書に節を足す。
使わなくなったコードは、節を消さずに状態を「廃止」にする。

## 番号の区分

コードは `G` と 5 桁の数字からなる。
上 2 桁が diagnostic を出す段階を表し（[golem-syntax ADR 0001](../golem-syntax/adr/0001-source-spans-and-diagnostics.md)）、下 3 桁がその段階の中の番号である（[docs/adr/0061](../adr/0061-five-digit-diagnostic-codes.md)）。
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
| 08 | 出力（フォント、出力インテント、ページの差し替え） | golem-typeset、golem-driver、golem-cli |
| 09 | プリフライト | golem-preflight |
| 10 | Markdown の読み込み（`golem import markdown`） | golem-markdown |

Markdown の読み込みのコードは、[root ADR 0607](../adr/0607-import-markdown-as-golem-source.md) が決めたとおり、G10001 から G10010 の番号を使う。
Zenn Markdown、LaTeX、TikZ の読み込みで追加されたコードは、通常の区分に従い G10100 から割り当てる（[root ADR 0666](../adr/0666-manuscript-conversion.md)）。
これは、新しいコードに 100 から 999 の番号を割り当てる上の決まりの例外である。

G01031 は既存の番号を保ち、本体の束縛後に評価（golem-eval）で判定する（[root ADR 0473](../adr/0473-normalize-paragraph-blocks-before-body-binding.md)）。

関数を書く言語 Emet（`.emet`）のコードは、`E` と 5 桁の数字からなる（[docs/adr/0160](../adr/0160-emet-function-language-core.md)）。
形は `G` のコードと同じで、上 2 桁が段階、下 3 桁が段階の中の番号であり、番号は 100 から使う。
`E` の節は、`e01.md` から `e07.md` に置く。

| 上 2 桁 | 段階 | 主なモジュール |
| --- | --- | --- |
| 01 | 構文 | golem-emet |
| 02 | 名前と型 | golem-emet |
| 03 | パターンマッチの網羅性 | golem-emet |
| 04 | 評価の上限と循環 | golem-emet |
| 05 | 要求（[docs/adr/0161](../adr/0161-emet-requirements-and-driver-handlers.md)） | golem-emet、golem-evaluate |
| 06 | `.gm` から使う関数の宣言と出力（[docs/adr/0162](../adr/0162-calling-emet-functions-from-gm.md)） | golem-emet |
| 07 | lint（[docs/adr/0162](../adr/0162-calling-emet-functions-from-gm.md)） | golem-emet、golem-evaluate |

`.emet` の原因が `.gm` と同じ誤りは、`G` のコードを使う。
読み込みの誤りは [G01001](01.md#g01001)、[G01002](01.md#g01002)、[G01003](01.md#g01003)、`import` のパスの誤りは [G03002](03.md#g03002)、[G03003](03.md#g03003) である。
要求 `file` のパスの誤りも [G03003](03.md#g03003) と [G03004](03.md#g03004) である（[docs/adr/0161](../adr/0161-emet-requirements-and-driver-handlers.md)）。
数の演算の誤りは式文脈と同じ 02 のコード（[G02003](02.md#g02003) など）で、位置は `.emet` の中である。
`.gm` から関数を呼ぶときの `.gm` の側の誤り（引数の数と型、散文スロットと本体）は、`G` のコード（[G02119](02.md#g02119) から [G02123](02.md#g02123)）である（[docs/adr/0162](../adr/0162-calling-emet-functions-from-gm.md)）。

重大度がプロファイルで変わるコードは `Golem.Syntax.Diagnostic.profileDependentCodes` にまとめてあり、dev では警告、prod ではエラーになる。
今は [G01105](01.md#g01105)、[G02827](02.md#g02827)、[G03010](03.md#g03010)、[G05004](05.md#g05004)、[G07127](07.md#g07127)、[G07128](07.md#g07128)、[G07139](07.md#g07139)、[G08100](08.md#g08100)、[G08103](08.md#g08103) の九つである。
ただし、[G08100](08.md#g08100) は、PDF/X-4 の出力（`style.toml` の `[color] intent` があるときの `pdf` のターゲット）では、プロファイルによらずエラーになる（[golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）。
[G02005](02.md#g02005) は、prod でだけ出る警告である。

09 のコードは、`golem preflight` だけが出す（[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)）。
[G09002](09.md#g09002) から [G09021](09.md#g09021) と、[G09107](09.md#g09107) から [G09109](09.md#g09109) と、[G09112](09.md#g09112)、[G09113](09.md#g09113)、[G09114](09.md#g09114)、[G09115](09.md#g09115)、[G09116](09.md#g09116)、[G09117](09.md#g09117)、[G09118](09.md#g09118) から [G09121](09.md#g09121)、[G09123](09.md#g09123)、[G09124](09.md#g09124) の重大度は、プリフライトの設定（`preflight.toml`）で決まり、`Golem.Syntax.Diagnostic.preflightCodes` にまとめてある。
設定で選べるのはエラー、警告、off で、お知らせと情報は選べない。
[G09122](09.md#g09122) はお知らせであり、規則 `finishing-limits` を `off` にすると出ない。
[G09001](09.md#g09001) は設定のファイルの誤りで、常にエラーである。
09 のコードのメッセージと事実（JSON の `facts`）に書く長さは mm で、小数点以下 2 桁に、等距離なら偶数の側へ丸めて書く。
末尾の 0 は残し、単位の前に空白を入れない（`0.06mm`、`3.00mm`。[docs/adr/0103](../adr/0103-single-place-for-unit-conversions.md)）。
[G09013](09.md#g09013) のはみ出しの量だけは、小数点以下 2 桁に切り上げて書く（[docs/adr/0210](../adr/0210-warn-overfull-lines-in-build.md)）。

## お知らせ

お知らせは、誤りではないが書き手が知っておいたほうがよいことを伝える重大度である（[golem-syntax ADR 0002](../golem-syntax/adr/0002-notice-severity.md)）。
直すべきものは警告にし、直さなくてよいものをお知らせにする。
お知らせは終了コードに影響せず、プロファイルで重大度が変わらず、出力も変えない。
人が読む形式と JSON の形式では、エラーと警告の後、情報の前に並ぶ。

お知らせのコードは `Golem.Syntax.Diagnostic.noticeCodes` にまとめてある。
今は次の三十一である。

| コード | 種類 | 段階 |
| --- | --- | --- |
| [G02062](02.md#g02062) | 上書き | 評価 |
| [G02063](02.md#g02063) | 一般的でない書き方 | 静的パス、評価 |
| [G02064](02.md#g02064) | 効果のない書き方 | 静的パス、評価 |
| [G02079](02.md#g02079) | 効果のない書き方 | 静的パス、評価 |
| [G02094](02.md#g02094) | 一般的でない書き方 | 静的パス、評価 |
| [G03023](03.md#g03023) | 既定の使用 | プロジェクト |
| [G03100](03.md#g03100) | 効果のない書き方 | プロジェクト、評価 |
| [G03120](03.md#g03120) | 既定の使用 | プロジェクト |
| [G03134](03.md#g03134) | 処理系による調整 | プロジェクト |
| [G03440](03.md#g03440) | エディションの違い | プロジェクト |
| [G03441](03.md#g03441) | エディションの違い | 評価 |
| [G04007](04.md#g04007) | 効果のない書き方 | 文書の組み立て |
| [G04008](04.md#g04008) | 効果のない書き方 | 文書の組み立て |
| [G04009](04.md#g04009) | 効果のない書き方 | 文書の組み立て |
| [G04011](04.md#g04011) | 処理系による調整 | 文書の組み立て |
| [G05101](05.md#g05101) | 一般的でない書き方 | lint |
| [G07030](07.md#g07030) | 処理系による調整 | レイアウト |
| [G07039](07.md#g07039) | 処理系による調整 | レイアウト |
| [G07045](07.md#g07045) | 処理系による調整 | 出力 |
| [G07046](07.md#g07046) | 処理系による調整 | レイアウト |
| [G07100](07.md#g07100) | 一般的でない書き方 | レイアウト |
| [G07101](07.md#g07101) | 処理系による調整 | 出力 |
| [G07112](07.md#g07112) | 処理系による調整 | レイアウト |
| [G07113](07.md#g07113) | 処理系による調整 | レイアウト |
| [G07123](07.md#g07123) | 効果のない書き方 | レイアウト |
| [G07124](07.md#g07124) | 効果のない書き方 | レイアウト |
| [G07126](07.md#g07126) | 処理系による調整 | 出力 |
| [G07171](07.md#g07171) | 処理系による調整 | レイアウト |
| [G08008](08.md#g08008) | 既定の使用 | 出力 |
| [G08139](08.md#g08139) | 処理系による調整 | 出力 |
| [E02109](e02.md#e02109) | 効果のない書き方 | Emet の型の検査 |

抑制できるのはお知らせと情報だけであり、エラーと警告を抑制する手段はない。
`manifest.toml` の `[diagnostics]` の `silence-notices` に並べたコードのお知らせは、`golem build`、`golem check`、`golem lint`、LSP のどれにも出ない。
`golem build`、`golem check`、`golem lint` に `--no-notices` を付けると、その実行に限り、すべてのお知らせを出さない。

```toml
[diagnostics]
silence-notices = ["G02062", "G04007"]
```

### 廃止予定の手順

記法と設定のキーを廃止するときは、次の順に進める（[docs/adr/0174](../adr/0174-compatibility-promises-for-1-0.md)）。
いつ予告し、いつエラーにしてよいかは、互換性の文書 [docs/compatibility.md](../compatibility.md) の「廃止の手順」に従う。

1. 廃止を決める ADR で、廃止予定のお知らせのコードを決める。メッセージは「〜は廃止予定です」で始め、代わりの書き方を続ける。そのコードの節の「直し方」に、書き換えの前と後の例を置く。
2. 1.0.0 の後は、そのお知らせを minor のバージョンで出し始めることで、廃止を予告する。予告した書き方は、1.x のあいだ受け付け続ける。リリースノートの「変更」の項と、互換性の文書の廃止予定の一覧に挙げる。1.0.0 より前は、プレリリースを含むリリースで一度お知らせを出せば、次のリリースでエラーにしてよい。
3. 1.0.0 の後は次の major のバージョンで、ADR を作ってその書き方をエラーにする。エラーには新しいコードを割り当て、お知らせのコードは状態を「廃止」にする。番号は使い回さない。`silence-notices` にそのコードを書いたプロジェクトは [G03024](03.md#g03024) になるので、リリースノートに、その行を消すよう書く。

## 情報

情報は、お知らせより下の重大度である（[docs/adr/0104](../adr/0104-info-severity.md)）。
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
| [G01031](01.md#g01031) | 効果のない書き方 | 評価 |
| [G02254](02.md#g02254) | 効果のない書き方 | 静的パス、評価 |
| [G05100](05.md#g05100) | 書き方の揺れ | lint |
| [G07047](07.md#g07047) | 処理系による調整 | レイアウト |
| [E05108](e05.md#e05108) | 効果のない書き方 | Emet の型の検査 |

`manifest.toml` の `[diagnostics]` の `silence-info` に並べたコードの情報は、`--verbose` を付けても出ず、LSP でも公開しない。
`--verbose` を付けて、ほかの情報は見たいが特定のコードは見たくない、という場合に使う。
すべての情報を止める値はなく、止めるものをコードで書く。
`silence-notices` には情報のコードを、`silence-info` にはお知らせのコードを書けず、どちらも [G03159](03.md#g03159) になる。
`--no-notices` は情報を止めず、`--verbose` と一緒に付けると、お知らせを出さずに情報を出す。

```toml
[diagnostics]
silence-notices = ["G02062"]
silence-info = ["G07047"]
```

## 使っていない番号

次の番号は、ソースで使っていない。

- **廃止**：G02045。[docs/adr/0003](../adr/0003-verse-line-breaks.md) と [docs/adr/0005](../adr/0005-character-and-paragraph-styles.md) が `@style` の本体の段落でないブロックに定めたが、[root ADR 0460](../adr/0460-let-style-take-any-blocks-as-its-body.md) で使わなくなった。段階の文書に節を置く。
- **廃止**：G02044。[docs/adr/0003](../adr/0003-verse-line-breaks.md) が `@verse` の引数の誤りに定めたが、[docs/adr/0005](../adr/0005-character-and-paragraph-styles.md) で使わなくなった。段階の文書に節を置く。
- **廃止**：G02035。[golem-eval ADR 0003](../golem-eval/adr/0003-evaluation-diagnostic-codes.md) が `@table` のコマンドを指す CSV の誤りに定めたが、[golem-eval ADR 0004](../golem-eval/adr/0004-tsv-tables.md) で表のファイルの中を指す G02085 に置き換えた。段階の文書に節を置く。
- **廃止**：G02048。[docs/adr/0005](../adr/0005-character-and-paragraph-styles.md) が廃止した `@verse` に定めたが、[golem-fmt ADR 0002](../golem-fmt/adr/0002-remove-verse-migration.md) で使わなくなった。段階の文書に節を置く。
- **廃止**：G02004 と G02095。浮動小数点数の値と、倍精度に丸める累乗に定めたが、[docs/adr/0101](../adr/0101-rational-numbers-in-expressions.md) で式の言語から浮動小数点数をなくし、使わなくなった。段階の文書に節を置く。
- **廃止**：G09005。[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) がプリフライトの読めない図版に定めたが、[golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md) で `golem build` の [G08010](08.md#g08010) に置き換えた。段階の文書に節を置く。
- **写しの空き**：G01004 から G01009、G01025 から G01028、G06001、G07003 から G07020、G07031、G07036、G07040、G07048、G07049、G08012。各区分の 099 までの、最後に使った番号より後も空いている。000 から 099 は 4 桁のコードの写しに取っておくので、ここに新しいコードを割り当てない。
- **空き**：G03103 から G03107。取り下げた [docs/adr/0149](../adr/0149-gmx-requirements-and-driver-handlers.md) の実装が `[functions]` の誤りに使った番号で、[docs/adr/0161](../adr/0161-emet-requirements-and-driver-handlers.md) は同じ意味の G03101 と G03102 だけを使い直した。ほかの意味にも使い回さない。
- **空き**：G02109。[docs/adr/0113](../adr/0113-closed-range-literal.md) が範囲のコードの番号を詰め直したときに使わなかった番号で、空けておく。
- **新しいコードの番号**：各区分の 100 から 999。
- **使わない区分**：G10。取り下げた [docs/adr/0148](../adr/0148-gmx-function-language-core.md) の実装が関数の誤りに使ったが、関数の言語のコードは `E` にしたので（[docs/adr/0160](../adr/0160-emet-function-language-core.md)）、G10 の番号はどれも使わず、ほかの意味にも使い回さない。
