# ADR 0730: tett23/emet の固定版更新と公開関数種別および名前付き引数の規約を定める

Status: accepted-pending

## 文脈

[root ADR 0659](0659-embed-tett23-emet.md) は `tett23/emet` の静的ライブラリ（`libemet.a`）と `Golem.Emet.Embed` を導入し、[root ADR 0669](0669-emet-recipes.md) はレシピ集と検証基盤を整備した。
しかし、現在の通常組版（`golem build`）は依然として Haskell 側の `Golem.Emet` を呼び出しており、[通常組版への組み込みと削除計画](../research/2026-12-18-golem-emet-removal-plan.md) が整理した Phase 0 の前提を解消する必要がある。

具体的には、`scripts/fetch-emet.sh` が古い `a5cea48c4512cdc4ce19bc9b9af5bea9197f40e8` を固定しており、`native_target` も Windows を扱えない。
さらに、`tett23/emet` へ通常組版を切り替える前に、公開関数が `inline`、`block`、`filter` のいずれであるかを判定する規約と、名前付き引数および既定値を `EmbedArg` へ写像する規約を確定する必要がある。

## 調査した事項

- [scripts/fetch-emet.sh](../../scripts/fetch-emet.sh#L20-L38) は `EMET_COMMIT=a5cea48c4512cdc4ce19bc9b9af5bea9197f40e8` を固定し、`native_target()` は `Darwin-arm64` と `Linux-x86_64|Linux-aarch64` のみを受け付け、`Windows` では `unsupported platform` で終了する。
- `tett23/emet` の最新 `origin/main`（`70069e6`）は、`ADR 0033`〜`0037`（[root ADR 0659](0659-embed-tett23-emet.md) P1〜P9）に加えて、`ADR 0095`（`root ADR 0557` 向けエントリ閉包抽出、制約検査、および 0-import Wasm 出力）と `ADR 0096`（`peg-hs 5d4e8fc` およびハイライト生成）を備えている。
- 一方で、`tett23/emet` の Windows ネイティブ `staticlib` ビルド対応は `tett23/emet` 側の新規 ADR（`0097` 提案中）での対応待ちであり、`modules/golem-emet/golem-emet.cabal` と `modules/golem-emet/test/Main.hs` は `!os(windows)` により `EmbedSpec` と `RecipesSpec` を除外している。

## 実装すること

### 1. `scripts/fetch-emet.sh` の固定版更新と Windows ターゲット対応

- `tett23/emet` 側の Windows `staticlib` 対応（`tett23/emet` 提案中 `ADR 0097`）および `70069e6` 以降の統合版が揃った時点で、[scripts/fetch-emet.sh](../../scripts/fetch-emet.sh) の `EMET_COMMIT`、`EMET_SHA`、`MIMOID_COMMIT`、`MIMOID_SHA` を更新する。
- `scripts/fetch-emet.sh` の `native_target()` に MinGW/Windows 環境（`MINGW*`/`MSYS*`/`Windows_NT` での `x86_64-pc-windows-gnu`）を追加し、`README.md` と第三者ライセンス一覧を更新する。
- `modules/golem-emet/golem-emet.cabal` と `modules/golem-emet/test/Main.hs` から `!os(windows)` による `EmbedSpec` と `RecipesSpec` の除外を外し、Windows CI（[root ADR 0668](0668-native-windows-ci.md)）で実行する。

### 2. 公開関数の種別（`inline`、`block`、および `filter`）判定規約

- `Golem.Emet.Embed` が `emet_ide_query_cbor` の `"annotations"` と `"exports"`（`tett23/emet ADR 0033`）を用いて、公開関数の種別を決定する規約を定める。
- 宣言に `@inline`、`@block`、`@filter`（または引用符付き別名 `@inline("name")`）の注釈がある場合はその種別と公開名を採用する。
- 注釈が無い場合は、戻り値型が `golem::types::Inline` または `List golem::types::Inline` なら `inline`、`golem::types::Block` または `List golem::types::Block` なら `block` として扱う。

### 3. 名前付き引数と既定値の `EmbedArg` 接続

- `tett23/emet` の `@default(...)` 注釈または `FunEq` の既定値情報を `emet_ide_query_cbor` の構造化データから読み取り、`.gm` からの位置引数、名前付き引数、および省略された引数を `EmbedArg` 列へ正規化して `callEntry` へ渡す。
- 必須引数の不足、未知の引数名、または注釈の書式誤りは、Golem 側の境界 diagnostic（`G03xxx` 系）として呼び出し元のソース位置で報告する。

## 実装しないこと

- `golem-evaluate` における通常組版の評価経路切り替え（[root ADR 0732](0732-switch-normal-typesetting-to-tett23-emet.md) で扱う）。
- `golem migrate` による `.emet` 書き換え規則の追加（[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) で扱う）。

## 不変条件

- I1: `Golem.Emet.Embed` の種別判定は、同一の公開シグネチャと `@inline`/`@block`/`@filter` 注釈に対して常に一意の公開種別と公開名を返す。
- I2: 名前付き引数と既定値解決は、省略された任意引数へ宣言順と型一致で既定値を補い、未知の引数名と必須引数不足を必ず diagnostic として拒否する。
- I3: Windows（`x86_64-pc-windows-gnu`）で `scripts/fetch-emet.sh` が `libemet.a` を用意し、`EmbedSpec` と `RecipesSpec` が Linux/macOS と同じ結果を返す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@inline("em-note")` 注釈付きの `String -> List Inline` 関数 | 公開名 `em-note` の `inline` 命令として登録される | I1 |
| 既定値注釈を持つ引数 2 個の関数へ 1 引数のみ名前付きで渡す | 残り 1 引数に既定値が補われて `callEntry` が成功する | I2 |
| 未知の引数名を指定して呼び出す | diagnostic を返してエラー終了する | I2 |
| Windows 環境で `EmbedSpec` と `RecipesSpec` を実行 | 全ケースが通過する | I3 |

## 受けいれ条件

- A1: `scripts/fetch-emet.sh` が新リビジョンと Windows を支援し、`EmbedSpec` と `RecipesSpec` が Windows を含む全ターゲットで通過する。
- A2: `Golem.Emet.Embed` の種別判定および名前付き引数と既定値解決を検証する単体テストと結合テストが通過する。

## テスト設計

- `modules/golem-emet/test/Golem/Emet/EmbedSpec.hs` に、`root_adr0730_i1_export_kind_and_alias_resolution` および `root_adr0730_i2_named_args_and_default_values` を追加する。
- CI（Linux、macOS、`windows.yml`）上で `EmbedSpec` と `RecipesSpec` が通過することを `root_adr0730_i3_windows_fetch_and_embed_specs` として確認する。

## トレードオフ

- `tett23/emet` 側に Golem 固有キーワード（`pub inline` 等）を再導入せず汎用注釈と型情報で種別を判定するため、`tett23/emet` の言語核を汚さずに済み、既存の `@name(...)` 基盤（`ADR 0033`）をそのまま活用できる。

## 参考文献

- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す](0659-embed-tett23-emet.md)
- [root ADR 0668: Windows ネイティブ環境での CI 検証](0668-native-windows-ci.md)
- [root ADR 0669: Emet レシピ集と検証基盤](0669-emet-recipes.md)
- [通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md)
