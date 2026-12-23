# ADR 0742: 上書きできない基礎的な命令の用語と基準を定め、`root ADR 0471` の二区分を再定義する

Status: superseded-pending [{"part":"プリミティブ命令の一覧","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"supplement"}]

## 文脈

[docs/roadmap.md](../roadmap.md) の「記法と設定の値」は、上書きできない基礎的な命令の用語と基準を v1.0.0 で決め、[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) の二つの種類をその基準で決め直すと記している。
2026-11-26 のメンテナーの決定（`root ADR 0471` の文脈）は、「上書きすると基礎的なことができなくなる命令のほかは上書きできてよい」と定めた。
同 ADR は暫定的に、上書きできないコマンドを「Golem の仕組みを決めるもの」と「無いと組版そのものができないもの（`frame`）」の二区分とした。

しかし、[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) の二区分は例示中心であり、新しく組み込み命令を追加したときにどちらへ入れるかを客観的に判定する基準が欠けている。
実際に [root ADR 0589](0589-hide-manuscript-and-pdf-content.md) で追加された `hide` はブロック側（`fixedBlockCommands`）とインライン側（`BHide`）の双方で上書き禁止とされている一方、`BuiltinInline` のコメントや `fixedBlockCommands` の分類基準には反映されていない。
本 ADR は、上書きできない命令を表す正式用語と判定基準を定義し、現在の全組み込みコマンド（インラインとブロック）をその基準で再分類する。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を直接確認した。

- `modules/golem-eval/src/Golem/Eval/Builtin.hs:48-103` の `BuiltinInline` は全 40 種のインライン組み込みコマンドを定義する。コメント（48-49 行）はすべて上書き可能と書くが、実際には `BHide`（`hide`、100 行）だけが上書き禁止として扱われており、`modules/golem-eval/test/OverrideImportSpec.hs:25` は `BHide` を除いた 39 種を `overridableInline` としている。
- `modules/golem-eval/src/Golem/Eval/Builtin.hs:309-337` の `OverridableBlock` は全 21 種のブロック組み込みコマンド（`toc`、`index`、`bibliography`、`printings`、`separator`、`page-break`、`column-break`、`no-page-break`、`need-lines`、`page-lines`、`blank-line`、`figure`、`table`、`listing`、`style`、`lang`、`note`、`endnote`、`path`、`master`、`columns`）を定義する。
- `modules/golem-eval/src/Golem/Eval/Builtin.hs:386-407` の `fixedBlockCommands` は全 15 種を定義する。内訳は、`import`、`set`、`channel`、`manifest`、`style-def`、`hyphenation-exceptions`、`label`、`toc-title`、`number`、`nonumber`、`notoc`、`caption`、`column-widths`、`frame`、`hide` である。
- [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) が列挙した `fixedBlockCommands` には 14 種が挙げられており、`hide` は同 ADR の採択後に [root ADR 0589](0589-hide-manuscript-and-pdf-content.md) で追加された。
- `modules/golem-eval/src/Golem/Eval/File/Block.hs:1033-1037` の `builtinNamesIn` は、`InlineSpace` に `["hide"]`、`BlockSpace` に `fixedBlockCommands` を返し、`G02270`（`@import` での上書き禁止）を判定している。
- `modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs:173,196,200` は、`overrides` での `BHide` 指定と `block-overrides` での固定ブロック命令指定に `G06008`、未宣言の固定ブロック命令提供に `G06108`、未宣言のインライン `hide` および上書き可能命令提供に `G06007` を出している。
- [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) は、組み込みコマンドを上書きできるかどうかはそのコマンドの役割と名前で決まり、実装言語（Haskell か同梱 Emet か）には依存しないと定めている。

## 実装すること

### 1. 用語の定義

上書きできない基礎的な組み込み命令を、日本語文書では「**プリミティブ命令**」、英語表記では **primitive command** と呼ぶ。
本 ADR は [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) の暫定表現（「Golem の仕組みを決めるもの」および「無いと組版そのものができないもの」）を廃止し、以下で定義する 2 つの判定基準によってプリミティブ命令を定義する。
プリミティブ命令以外の組み込みコマンドは「**上書き可能組み込み命令**（overridable built-in command）」と呼ぶ。

なお、プリミティブ命令であっても [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) に従って Golem が同梱 Emet で内部実装することは許される。
すなわち、「プリミティブ命令であるか」は利用者が名前を奪えるかどうかの言語境界の区分であり、実装言語による区分ではない。

### 2. プリミティブ命令の 2 つの判定基準

組み込みコマンド `c` は、次の **基準 P1（言語意味論の前提）** または **基準 P2（組版表現の不可代替プリミティブ）** の少なくとも一方を満たすとき、かつそのときに限りプリミティブ命令とする。

- **基準 P1（言語意味論の前提）**: `c` を上書きすると、評価器がほかのすべてのコマンド、式、属性、ファイル設定、または名前解決を読むための前提が失われ、同一ファイル内で元の言語機能を実現する代替手段（別のコマンド名や Emet 関数）が存在しない。
  - 例: 名前取り込み（`import`）、束縛（`set`）、チャネル宣言（`channel`）、ファイル設定（`manifest`）、スタイル定義（`style-def`）、ハイフネーション例外宣言（`hyphenation-exceptions`）、および属性まとまりの修飾子（`label`、`toc-title`、`number`、`nonumber`、`notoc`、`caption`、`column-widths`）。
- **基準 P2（組版表現の不可代替プリミティブ）**: `c` がページ上の配置領域、描画抑制、または組版エンジンが意味論 IR 上で直接消費する基礎構造を表し、`c` を失うとほかの組み込みコマンドや Emet の純粋出力だけで同じ組版目的を一切構成できない。
  - 例: `frame`（ページ上に任意の配置領域を作る基礎構造）、およびブロックとインラインの `hide`（出力から指定領域や内容を不可逆に取り除く機密保護プリミティブ）。

逆に、次の条件を満たす命令は、どれほど重要であっても上書き可能組み込み命令とする。

- あるファイルで上書きしても、評価器による他コマンドの構文解釈と名前解決が壊れない。
- その命令の仕組みを使いたいファイルでは、上書きせず（または別名 `as` で取り込み）、そのまま組み込みを呼び出せる。
- 注、見出し補助、改ページ、表、図版、スタイル適用、装飾など、文書内の特定機能だけを担う。

### 3. 全組み込みコマンドの再分類結果

最新 `main`（`90c4c2ad4`）の組み込みコマンドを基準 P1 と P2 で再分類した結果を以下に示す。
既存の `fixedBlockCommands`（15 種）、`OverridableBlock`（21 種）、およびインライン側（上書き禁止 1 種、上書き可能 39 種）の実装境界との差分は無く、新たにブロックとインライン双方の `hide` の根拠が基準 P2 として明文化される。

| 区分 | 該当コマンド | 根拠 |
| --- | --- | --- |
| プリミティブ命令（基準 P1: 13 種） | `import`、`set`、`channel`、`manifest`、`style-def`、`hyphenation-exceptions`、`label`、`toc-title`、`number`、`nonumber`、`notoc`、`caption`、`column-widths` | 取り込み、変数、チャネル、ファイル設定、スタイル定義、および属性まとまりは評価全体の前提 |
| プリミティブ命令（基準 P2: 3 種） | `frame`、ブロック `hide`、インライン `hide`（`BHide`） | 任意配置領域の基礎構造および不可逆遮蔽の基礎操作であり、他命令で代替不能 |
| 上書き可能組み込み命令（ブロック 21 種） | `OverridableBlock` の全 21 種 | 他コマンドの評価を壊さず、必要に応じてファイル単位で別名回避可能 |
| 上書き可能組み込み命令（インライン 39 種） | `BuiltinInline` から `BHide` を除いた 39 種 | インラインの機密遮蔽以外は属性まとまりやファイル設定に干渉しない |

### 4. `root ADR 0471` との整合と運用規則

本 ADR を採択した後、[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) のステータスの行に、二つの種類の用語と基準を本 ADR が再定義し置き換えた旨（`part: "上書きできないコマンド"`、`kind: "replace"`）を記録する。
今後、新しい組み込みコマンドを追加する ADR は、「実装すること」の中で基準 P1 と基準 P2 のどちらに該当するかを必ず 1 文で明記する。
`Golem.Eval.Builtin` の `BuiltinInline` と `fixedBlockCommands` のコメント、`OverrideImportSpec.hs:23` のコメント、および `docs/specifications.md` の用語も、実態と「プリミティブ命令」の定義に合わせて更新する。

## 実装しないこと

- 既存の `fixedBlockCommands`（15 種）、`OverridableBlock`（21 種）、インライン `hide` の上書き禁止、および上書き可能インライン（39 種）の要素を追加または削除しない。
- 名前を並べた `@import` やプラグインによる上書きの検索順、および diagnostic コード（`G02270`、`G02271`、`G06007`、`G06008`、`G06108`）を変更しない。
- プリミティブ命令を同梱 Emet へ移行する実装作業そのものは行わない（[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) の範囲）。

## 型とデータ構造

`Golem.Eval.Builtin` の既存型は維持し、基準 P1 と P2 の分類をテストおよびコメントで検証可能にする。
インラインの `hide`（`BHide`）もブロックの `fixedBlockCommands` と並ぶプリミティブ命令として扱い、将来インライン側へプリミティブ命令が増えたときに備えて `Builtin.hs` のコメントと仕様書の定義を「プリミティブ命令の集合」として一般化して書く。

## 不変条件

- I1: すべての組み込みブロックコマンド（`builtinBlockCommands`、36 種）は `fixedBlockCommands`（ブロックのプリミティブ命令、15 種）と `overridableBlockCommands`（21 種）のちょうど一方に属し、すべての組み込みインラインコマンド（40 種）はプリミティブ命令（`hide`、1 種）と上書き可能命令（39 種）のちょうど一方に属する。
- I2: プリミティブ命令全 16 種の各要素は、基準 P1（13 種）または基準 P2（3 種）のちょうどいずれか一方に分類され、ブロック側が `fixedBlockCommands`、インライン側が `hide` と一致する。
- I3: プリミティブ命令の名前 `n` に対する名前付き `@import` は必ず `G02270` を出し、プラグインの `overrides` または `block-overrides` 指定は必ず `G06008` を出し、未宣言での提供はブロック側が `G06108`、インライン `hide` が `G06007` を出す。
- I4: 上書き可能組み込み命令の名前 `n`（ブロック 21 種、インライン 39 種）は、`@import` による上書きで `G02270` を出さず、プラグインによる上書きで `G06008` や `G06108` を出さない。
- I5: コマンドがプリミティブ命令に属するか否かは、実装言語（Haskell か同梱 Emet か）の変更によって変わらない（[root ADR 0611 I2](0611-rewrite-built-in-commands-only-as-bundled-emet.md)）。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `fixedBlockCommands` と `overridableBlockCommands` の共通部分 | 空集合 | I1 |
| `fixedBlockCommands` と `overridableBlockCommands` の和集合 | `builtinBlockCommands`（36 種）と一致 | I1 |
| 基準 P1 集合（13 種）と基準 P2 集合（3 種）の和集合 | ブロック `fixedBlockCommands`（15 種）とインライン `hide`（1 種）の計 16 種と一致 | I2 |
| `import`、`frame`、ブロック `hide`、インライン `hide` を並べた `@import` | それぞれ `G02270` が 1 件出る | I3 |
| ブロック `hide` または `frame` を `block-overrides`、`hide` を `overrides` したプラグイン | `G06008` が出る | I3 |
| ブロック `frame` を未宣言で提供したプラグイン | `G06108` が出る | I3 |
| `note`、`style`、`page-break`、`columns` を並べた `@import` | `G02270` が出ず上書きが成立する | I4 |
| `BHide` を除くインライン 39 種を並べた `@import` | `G02270` が出ず上書きが成立する | I4 |

## 受けいれ条件

- A1: `docs/specifications.md` と `docs/glossary.md` に「プリミティブ命令（primitive command）」の定義および基準 P1 と P2 が追加され、[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) の暫定表現と置き換わる。
- A2: `Golem.Eval.Builtin` のコメントと `docs/diagnostics/` の `G02270`、`G06007`、`G06008`、`G06108` の説明が、基準 P1 と P2 および全 16 種のプリミティブ命令と一致する。
- A3: 新規組み込みコマンド追加時に基準 P1 または P2 の判定を明記する決まりを、`CONTRIBUTING.md` または ADR の確認観点へ反映する。

## テスト設計

- `root ADR 0742 I1, I2: fixed commands partition built-in block and inline commands into P1 and P2`: `golem-eval` のテストで、`builtinBlockCommands`（36 種）が `overridableBlockCommands`（21 種）と `fixedBlockCommands`（15 種）の排他的分割であること、およびインライン 40 種が `hide`（1 種）と `overridableInline`（39 種）に分かれ、合計 16 種が P1（13 種）と P2（3 種）の和集合と一致することを確かめる。
- `root ADR 0742 I3: every primitive command triggers G02270, G06008, and G06108 or G06007`: `golem-eval` と `golem-evaluate` で 16 種すべて（ブロックとインラインの `hide` を含む）が上書き拒否されることを総当たりで確認する。
- `root ADR 0742 I4: every overridable built-in command accepts overrides`: ブロック 21 種とインライン 39 種のすべてで `G02270` が出ないことを総当たりで確認する（既存の [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) テストを継続または拡張する）。
- `root ADR 0742 I5: primitive classification is independent of bundled Emet implementation`: [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) I2 のテストが同じ集合で通ることを確認する。

## トレードオフ

インラインの `hide`（`BHide`）は `@import` で `G02270`、`overrides` で `G06008` とすでに上書き禁止になっている一方、プラグインが未宣言で `hide` を提供した場合の diagnostic コードはブロック側の `G06108` ではなく `G06007` のまま残っている。
しかし、既存の diagnostic コード互換性を保つため本 ADR ではこのコード差を変更せず、将来のインライン固定コマンド共通化時に必要なら独立した ADR で扱う。

また、基準 P1 と P2 は定性的な判定基準を含むため、自動の検査だけでは新命令の所属を決定できない。
その代わり、新命令の ADR に該当基準の根拠 1 文を必須化することで、曖昧なまま `fixedBlockCommands` が肥大化することを防ぐ。

## 参考文献

- [docs/roadmap.md](../roadmap.md)（「記法と設定の値」）
- [root ADR 0453](0453-override-built-in-commands-by-listed-imports-and-plugins.md)（名前を並べた取り込みとプラグインによる上書き）
- [root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)（組版と Golem の仕組みに要るもののほかの上書き許可）
- [root ADR 0589](0589-hide-manuscript-and-pdf-content.md)（`hide` で原稿の範囲や PDF の任意の矩形を隠す）
- [root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md)（同梱 Emet のみによる書き換え）
- `modules/golem-eval/src/Golem/Eval/Builtin.hs`、`modules/golem-eval/src/Golem/Eval/File/Block.hs`、`modules/golem-eval/test/OverrideImportSpec.hs`、`modules/golem-evaluate/src-plugins/Golem/Evaluate/Plugins.hs`（コミット `90c4c2ad4`）
