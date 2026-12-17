# ADR 0734: Haskell 製 Emet インタプリタ（modules/golem-emet/ 旧処理系）を撤去する

Status: accepted-pending

## 文脈

[root ADR 0732](0732-switch-normal-typesetting-to-tett23-emet.md) と [root ADR 0733](0733-switch-lsp-repl-and-lint-to-tett23-emet.md) により、通常組版、LSP、REPL、Lint、およびドライバテストのすべてが `Golem.Emet.Embed`（`libemet.a`）経由へ移行すると、Haskell 側の Emet 処理系はどの本番経路からも呼ばれなくなる。
[通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md) の Phase 4 として、旧処理系のソースとテストを削除し、`modules/golem-emet/` を組み込みアダプタ層（FFI、Prelude、Recipes、IR、Gm、Prim、Host、Path）のみへ整理する必要がある。

## 調査した事項

- `modules/golem-emet/` の削除対象ソースは 18 ファイル（計 14,214 行）である。
  - 構文解析、型検査、および評価（12 ファイル、12,709 行）: `Generated.hs`（7,099）、`Check.hs`（2,053）、`Eval.hs`（904）、`Emet.hs`（667）、`Builtins.hs`（544）、`Syntax.hs`（367）、`Solve.hs`（365）、`Types.hs`（258）、`Parse.hs`（170）、`Core.hs`（101）、`Exhaust.hs`（97）、`Literal.hs`（84）。
  - 整形、Lint、および LSP 補助（6 ファイル、1,505 行）: `Rename.hs`（429）、`Ide.hs`（368）、`Lint.hs`（231）、`Fmt.hs`（171）、`Highlight.hs`（155）、`Outline.hs`（151）。
- 旧処理系のみをテストする 17 ファイル（4,370 行）が `modules/golem-emet/test/` に存在する一方、`EmbedSpec.hs`、`RecipesSpec.hs`、およびテストエントリ `Main.hs` は存続対象である。
- `cabal.project.wasm:19,66` および `scripts/ci/test-only-code-allow.tsv` にも移行過渡期の設定が残る。

## 実装すること

### 1. 旧 Haskell 処理系ソース 18 ファイルと旧テスト 17 ファイルの削除

- 上記 18 個の旧ソースファイルと 17 個の旧テストファイルを削除し、`modules/golem-emet/golem-emet.cabal` の `exposed-modules` および `test-suite` 定義を更新する。
- 存続するモジュールを `cbits/golem_emet.{h,c}`、`Golem.Emet.Embed`、`Golem.Emet.Embed.Prelude`、`Golem.Emet.Recipes`、`Golem.Emet.IR`、`Golem.Emet.Gm`、`Golem.Emet.Prim`、`Golem.Emet.Host`、および `Golem.Emet.Path` のみとする。

### 2. ビルド設定、許可表、文書、および ADR 状態の整理

- `cabal.project.wasm` を縮小後の `golem-emet` 構成へ追従させ、`scripts/ci/test-only-code-allow.tsv` から [root ADR 0659](0659-embed-tett23-emet.md) 過渡期に登録していた公開名を削除する。
- `modules/golem-emet/golem-emet.cabal` の `Generated.hs` 等に伴う `NumThreads 1` 回避設定（GHC #28001 対策）の要否を見直す。
- `docs/golem-emet/specifications.md` と関連 README およびロードマップを更新し、旧 `Golem.Emet` 固有 diagnostic コードの廃止を記録する。

## 実装しないこと

- `Golem.Emet.IR` および `Golem.Emet.Embed` 層の削除（`libemet.a` との CBOR 変換、prelude 注入、およびレシピ検証に引き続き必要）。
- `tett23/emet` 側のライブラリ API や仕様の変更。

## 不変条件

- I1: 削除後の `modules/golem-emet/` には旧処理系 18 ファイルおよび旧テスト 17 ファイルが存在せず、全ターゲット（ネイティブ、Wasm、および Windows）で警告ゼロでビルドできる。
- I2: `scripts/ci/test-only-code-allow.tsv` に `Golem.Emet.Embed` の過渡的許可エントリが残らず、`adr-guard` および全 CI スイートが通過する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 削除後の `modules/golem-emet` のファイル一覧検査 | 旧 18 ソースと旧 17 テストが存在しない | I1 |
| `cabal build all` と `cabal.project.wasm` ビルド | 警告やエラーなしで完了する | I1 |
| `golem-emet`、`golem-driver`、`golem-lsp`、および `golem-cli` の全テスト | 全テストが通過する | I1, I2 |

## 受けいれ条件

- A1: `modules/golem-emet/` から旧 Haskell 処理系（18 ファイルと 17 テスト）が削除され、全パッケージのビルドと全 CI テスト（ネイティブ、Wasm、および Windows）が通過する。

## テスト設計

- 存続する `EmbedSpec.hs`、`RecipesSpec.hs`、および `golem-driver`/`golem-lsp`/`golem-cli` テストスイート全体の通過を CI で検証する（`root_adr0734_a1_lean_golem_emet_all_suites`）。

## トレードオフ

- `Generated.hs`（7,099 行）を含む 18,584 行（ソース 14,214 行 + テスト 4,370 行）の Haskell コードを削除することで、`golem-emet` のビルド時間、バイナリサイズ、および二重保守コストを 18,584 行分削減する。

## 参考文献

- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替える](0659-embed-tett23-emet.md)
- [root ADR 0732: 通常組版の Emet 評価経路を tett23/emet へ切り替える](0732-switch-normal-typesetting-to-tett23-emet.md)
- [root ADR 0733: golem-lsp、REPL、および Lint を tett23/emet の API へ切り替える](0733-switch-lsp-repl-and-lint-to-tett23-emet.md)
- [通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md)
