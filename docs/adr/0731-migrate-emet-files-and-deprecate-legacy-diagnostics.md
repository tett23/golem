# ADR 0731: golem migrate への .emet 移行規則追加と旧 Golem.Emet diagnostic コードの対応と廃止計画

Status: superseded [{"part":"実装すること 1 の三項演算子、import、拒む構文と、I1 と A2 の確かめ方","by":["docs/adr/0802-keep-migrated-emet-loadable.md"]}]

## 文脈

[通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md) によれば、リポジトリ内には `extensions/`、`examples/`、`manual/examples/emet/` など計 194 個の `.emet` ファイルが存在する。
現在の `golem migrate`（`modules/golem-cli/shared/Golem/Cli/Migrate.hs`）は `.gm` 原稿のみを対象としており、`.emet` ファイルの構文や修飾子（`pub inline` 等）を `tett23/emet` 互換へ書き換える規則を持たない。
また、Haskell 側 `Golem.Emet` が出す diagnostic コードと `tett23/emet` 側の `emet/E0xxxx` 体系（[root ADR 0659](0659-embed-tett23-emet.md)）の対応および旧コードの廃止時期が未確定である。

そこで本 ADR は、Phase 1 として `golem migrate` へ `.emet` 移行規則を追加し、全 194 個の `.emet` ファイルを `tett23/emet` 互換へ移行するとともに、旧 diagnostic コードの正規化と廃止計画を定める。

## 調査した事項

- `modules/golem-cli/shared/Golem/Cli/Migrate.hs:3-8,31` は `Golem.Fmt.Migrate` を用いて `.gm` 原稿のみを収集し、変換している。
- リポジトリ内の `.emet` ファイルは `find . -name '*.emet'` で 194 件存在し、`pub inline`/`pub block`/`pub filter` 修飾、旧演算子と prelude 呼び出し、および `Nat`/`Int` の混在が移行対象となる。
- `modules/golem-emet/src/Golem/Emet.hs:332-373,522-605` は `E01105`、`E02103`、`E05104`、`E05109`、`E06130`〜`E06134`、および `G03003` を出力する一方、`tett23/emet` は `emet/E0xxxx` を出力する。

## 実装すること

### 1. `golem migrate` への `.emet` 移行規則追加

- `Golem.Cli.Migrate` の収集対象を `.gm` に加えて `.emet` ファイルへ拡張し、[root ADR 0657](0657-migrate-notation-with-named-rules.md) の名前付き規則として `.emet` 移行規則を追加する。
- 主な変換規則として、`pub inline`/`pub block`/`pub filter` の [root ADR 0730](0730-update-emet-pin-and-embed-export-conventions.md) 準拠の汎用注釈（`@inline`/`@block`/`@filter`）への書き換え、旧三項演算子や非互換演算子の書き換え、および明示的 `import` の補完を実装する。
- 自動書き換えできない構文（型や効果の手動調整が要る箇所）は、位置付きの diagnostic を出力して安全に中断する。

### 2. リポジトリ内 194 個の `.emet` ファイル一括移行と検証

- リポジトリ内の全 `.emet` ファイル（194 件）に対して `golem migrate` を適用し、`Golem.Emet.Embed` の `loadEntry` と型検査がすべてエラーなく通過する状態へ更新する。

### 3. 旧 `Golem.Emet` diagnostic コードの正規化と廃止表の確定

- `Golem.Emet.Embed` と Golem 境界（`G03xxx` および `E0613x`）で受け取る `tett23/emet` の diagnostic について、既存の `emet/E0xxxx` 接頭辞（[root ADR 0659](0659-embed-tett23-emet.md)）と旧コード `E01105`、`E02103`、`E05104`、`E05109`、`E06130`〜`E06134`、`G03003` の対応表を `docs/specifications.md` に記録する。
- 旧 `Golem.Emet` 固有コードは Phase 2 の評価切り替え後に新規送出を停止し、Phase 4（[root ADR 0734](0734-remove-legacy-haskell-emet-interpreter.md)）の Haskell 実装撤去をもって廃止し、番号の再利用を禁止する。

## 実装しないこと

- 移行しない古い書き方の `.emet` ファイルをそのまま読み込む互換パーサーの維持。
- `tett23/emet` 側の diagnostic コード番号の付け替え（[root ADR 0659](0659-embed-tett23-emet.md) に従い `emet/` 接頭辞で区別する）。

## 不変条件

- I1: `golem migrate` による `.emet` 書き換えは冪等であり、変換後の全 `.emet` ファイルは `Golem.Emet.Embed` の `loadEntry` と型検査を通過する。
- I2: 自動変換できない `.emet` 構文を含む入力ではファイルを書き換えず、ソース位置付きの diagnostic を返して終了コード `1` で停止する。
- I3: `emet/` 接頭辞付き diagnostic コードと Golem 境界 diagnostic コード（`G03xxx`/`E0613x`）の集合は互いに重複しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `pub inline` を含む旧 `.emet` ファイルへの `golem migrate` 実行 | `@inline` 注釈付き構文へ変換され、`loadEntry` を通過する | I1 |
| 変換済みファイルへの再度の `golem migrate` 実行 | 差分が発生しない | I1 |
| 自動変換不能な非互換構文を含むファイル | ファイルを変更せず diagnostic と終了コード `1` を返す | I2 |
| diagnostic コード対応表の全コード検査 | `emet/E0xxxx` と `G03xxx`/`E0613x` に重複がない | I3 |

## 受けいれ条件

- A1: `golem migrate` の `.emet` 移行テストと、自動変換できない入力の拒否テストが通過する。
- A2: リポジトリ内の全 `.emet` ファイルが `Golem.Emet.Embed` による一括検証テストを通過する。

## テスト設計

- `modules/golem-cli/test/` に `root_adr0731_i1_i2_migrate_emet_rules_and_idempotence` を追加する。
- `modules/golem-emet/test/` にリポジトリ内全 `.emet` ファイル（194 件）の `loadEntry` 通過を検証する `root_adr0731_a2_all_repo_emet_files_load_via_embed` を追加する。
- `root_adr0731_i3_diagnostic_code_table_disjoint` で旧コード、境界コード、および `emet/` コードの非重複を検証する。

## トレードオフ

- 互換パーサーを残さず `golem migrate` による事前書き換えを選ぶことで、移行後の `tett23/emet` 側仕様を単純に保てる一方、利用者の既存 `.emet` は一度移行コマンドを通す必要がある。

## 参考文献

- [root ADR 0657: 名前付き規則による記法移行](0657-migrate-notation-with-named-rules.md)
- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替える](0659-embed-tett23-emet.md)
- [root ADR 0730: tett23/emet の固定版更新と公開関数種別および名前付き引数の規約を定める](0730-update-emet-pin-and-embed-export-conventions.md)
- [通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md)
