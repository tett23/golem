# ADR 0733: golem-lsp、REPL、および Lint を tett23/emet の API へ切り替える

Status: accepted-pending

## 文脈

[root ADR 0732](0732-switch-normal-typesetting-to-tett23-emet.md) により通常組版の評価経路が `tett23/emet` へ移行した後も、`golem-lsp`、`golem-cli` の REPL、および `golem-evaluate` の lint は Haskell 側の `Golem.Emet`（`Ide.hs`、`Fmt.hs`、`Rename.hs`、`Lint.hs`、`Highlight.hs`、`Outline.hs`）を参照している。
[通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md) の Phase 3 として、これら周辺ツールの窓口をすべて `libemet.a` の C ABI（`emet_ide_query_cbor` 等）へ切り替え、旧 Haskell 処理系への参照をゼロにする必要がある。

## 調査した事項

- `modules/golem-lsp` は `Server.hs:46-48`、`Features.hs:63-70`、`FileRename.hs:19-21`、`Workspace.hs:41` で `loadProgram`、`parseModule`、`formatEmet`、`emetHighlights`、`emetCompletions`、`emetDefinition`、`emetHover`、`emetOutline`、`unusedPatternVariables`、および `Rename` を参照している。
- `modules/golem-cli/app/Repl.hs:16-18` は `evaluateExpression`、`loadProgram`、`parseModule`、`readEmet`、および `emetCompletions` を参照している。
- `modules/golem-evaluate` の `Lint.hs:15` は `lintProgram` を参照している。
- `tett23/emet` の `include/emet.h` と `src/ffi.rs:679-980` は、`format`、`lint`、`semantic_tokens`、`document_symbols`、`hover`、`completion`、`definition`、`references`、`rename`、`code_actions`、`annotations`、`exports`、`imports` の構造化 CBOR クエリをすでに提供している。

## 実装すること

### 1. `golem-lsp` の `emet_ide_query_cbor` 統合

- `Golem.Emet.Embed` に `emet_ide_query_cbor` 用の薄い Haskell ラッパ（`format`、`lint`、`semantic_tokens`、`document_symbols`、`hover`、`completion`、`definition`、`references`、`rename`）を追加する。
- `golem-lsp`（`Server.hs`、`Features.hs`、`FileRename.hs`、`Workspace.hs`）の `.emet` 向け LSP 機能（補完、ホバー、定義ジャンプ、ハイライト、アウトライン、リネーム、整形、未使用 diagnostic）を `Golem.Emet.Embed` 経由へ切り替える。
- prelude を自動注入するファイルでは、diagnostic やハイライト位置が利用者の元ファイル位置へ正しく写像されることを保つ（[root ADR 0659](0659-embed-tett23-emet.md) I3, I4）。

### 2. `golem-cli` REPL と `golem-evaluate` Lint の切り替え

- `modules/golem-cli/app/Repl.hs` の `:emet` 式評価、モジュール読み込み、および補完を `Golem.Emet.Embed` 経由のセッション評価と補完 API へ切り替える。
- `modules/golem-evaluate` の `Lint.hs` を `emet_ide_query_cbor` の `"lint"` クエリ結果に基づく diagnostic 変換へ切り替える。

## 実装しないこと

- `tett23/emet` 側の LSP 応答時間予算（16 ms）自体の変更。
- `modules/golem-emet/` 内の旧 Haskell ファイルの削除（本 ADR で他モジュールからの参照をすべて切った後、[root ADR 0734](0734-remove-legacy-haskell-emet-interpreter.md) で削除する）。

## 不変条件

- I1: `modules/golem-lsp`、`modules/golem-cli`、および `modules/golem-evaluate` のソースコードに旧 `Golem.Emet`（`Ide`、`Fmt`、`Rename`、`Lint`、`Highlight`、`Outline`、`Eval`、`Check`、`Parse`、`Syntax`）への `import` が残らない。
- I2: `golem-lsp` が返す `.emet` の diagnostic、ホバー、補完、定義ジャンプ、および整形位置は、prelude 自動注入の有無にかかわらず利用者の元ファイルの行と列に一致する。
- I3: `golem repl` の式評価と `golem lint` の `.emet` 検査が、旧実装と同等の diagnostic および評価結果を返す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `rg -n "^import .*Golem\\.Emet" modules/ --glob "!modules/golem-emet/**"` | 旧処理系モジュールへの参照が 0 件である | I1 |
| prelude なし `.emet` ファイルへの LSP ホバー、補完、diagnostic | 元ファイルの正確な行と列で応答を返す | I2 |
| `golem repl` で標準ライブラリ関数を含む式を評価 | 期待値を返し、状態エラーを起こさない | I3 |

## 受けいれ条件

- A1: `golem-lsp`、`golem-cli`、および `golem-evaluate` の全単体テストと結合テストが `libemet.a` 経路で通過する。
- A2: `modules/golem-emet/` 以外の全モジュールから旧 `Golem.Emet` 処理系モジュールへの参照が存在しない。

## テスト設計

- `modules/golem-lsp/test/` に `root_adr0733_i2_lsp_emet_embed_queries`（ホバー、補完、定義ジャンプ、整形、リネーム、diagnostic 位置写像）を追加する。
- `modules/golem-cli/test/` に `root_adr0733_i3_repl_and_lint_via_embed` を追加する。
- `root_adr0733_i1_no_legacy_golem_emet_imports_outside_package` で他モジュールからの旧 `Golem.Emet` 参照ゼロを検証する。

## トレードオフ

- `golem-lsp` の全機能を 1 つの ADR で一括切り替えすることで、LSP と通常組版の間でパーサーや型チェッカの挙動が食い違う過渡期を最小化できる。

## 参考文献

- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替える](0659-embed-tett23-emet.md)
- [root ADR 0732: 通常組版の Emet 評価経路を tett23/emet へ切り替える](0732-switch-normal-typesetting-to-tett23-emet.md)
- [通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md)
