# ADR 0732: 通常組版の Emet 評価経路を tett23/emet へ切り替える

Status: accepted-pending

## 文脈

[root ADR 0659](0659-embed-tett23-emet.md) は `Golem.Emet.Embed` を導入したものの、通常組版（`golem build`）の `.gm` から呼ぶ Emet 関数の評価は依然として Haskell 側の `Golem.Emet`（`golem-evaluate`）が受け持っている。
[通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md) の Phase 2 として、[root ADR 0730](0730-update-emet-pin-and-embed-export-conventions.md) と [root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) の前提が満たされた段階で、通常組版の評価窓口を `Golem.Emet.Embed` へ一本化する必要がある。

## 調査した事項

- `modules/golem-evaluate` は `Evaluate.hs:72-73`、`Functions.hs:33`、`Bundled.hs:16-18` で `Golem.Emet` の `loadProgram`、`callFunction`、`programExports`、`programRequirements`、`bookFilterOf`、`filterOf`、`functionNamespaces`、および `runBundled*` を直接参照している。
- `modules/golem-emet/src/Golem/Emet/Embed.hs` は現状 `Golem.Emet.Eval (Result)` に一部依存しており、Haskell 側評価器と切り離されていない。
- `docs/roadmap.md:65-67` には「`tett23/emet` への評価経路の切り替え」に加えて、旧 Haskell 評価器の二次時間問題および [root ADR 0612](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md) の戻り値展開サイズ上限の計測が残っている。

## 実装すること

### 1. `golem-evaluate` の呼び出し窓口の切り替え

- `golem-evaluate`（`Evaluate.hs`、`Functions.hs`、`Bundled.hs`）と `golem-driver` の統合テスト（`FunctionsSpec.hs`、`BookFiltersSpec.hs`、`SugarFiltersSpec.hs`、`KaomojiAaEmojiSpec.hs`、`CallsSpec.hs`）が、旧 `Golem.Emet.loadProgram`/`callFunction` ではなく `Golem.Emet.Embed` ベースの新ファサードを呼ぶように切り替える。
- `Golem.Emet.Gm`、`Golem.Emet.Prim`、および `Golem.Emet.Host` を `EmbedValue` と `EmbedEntry` を直接扱う構成へ再編し、`Embed.hs` から `Golem.Emet.Eval (Result)` への依存を切り離す。

### 2. ステップ上限と展開サイズ上限（[root ADR 0612](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)）の接続

- 旧 `Golem.Emet.Eval` が担っていたステップ上限（`stepLimit`）と戻り値展開サイズ上限を、`tett23/emet` の `step_limit`/fuel 設定および `Embed.hs` の CBOR デコードサイズ検査へ接続し、超過時は `E04103` を含む規定の diagnostic を返す。

### 3. ロードマップの更新

- 本 ADR の実装完了時に `docs/roadmap.md:65` の「`tett23/emet` への評価経路の切り替え」項目を更新し、旧 Haskell 評価器固有の課題を切り離して `tett23/emet` 上での [root ADR 0612](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md) A2 計測結果を記録する。

## 実装しないこと

- `golem-lsp`、`golem-cli` REPL、および `golem-evaluate` lint の切り替え（[root ADR 0733](0733-switch-lsp-repl-and-lint-to-tett23-emet.md) で扱う）。
- `modules/golem-emet/` 内の旧 Haskell ソース群の削除（[root ADR 0734](0734-remove-legacy-haskell-emet-interpreter.md) で扱う）。

## 不変条件

- I1: `golem-driver` の既存 golden テスト（`BundledGoldenSpec`、`FunctionsSpec`、`BookFiltersSpec`、`SugarFiltersSpec`）が、`Golem.Emet.Embed` 経路へ切り替え後もすべて一致して通過する。
- I2: `tett23/emet` の `step_limit` または `Embed.hs` の展開サイズ上限を超える評価は、無限ループやメモリ枯渇を起こさず決定的な diagnostic で停止する。
- I3: 同一の入力原稿および `.emet` プロジェクトを並列評価しても、出力 IR と diagnostic 列が逐次実行と一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 既存の組版 golden プロジェクト群（`BundledGoldenSpec` 等） | 切り替え前と同一の出力 PDF/IR を生成する | I1 |
| 巨大値生成またはステップ上限超過する `.emet` 関数 | 上限エラーで停止し、プロセスが終了しない | I2 |
| 複数ファイルから同一関数を並列呼び出し | 逐次実行と同じ結果と diagnostic 列を返す | I3 |

## 受けいれ条件

- A1: `golem-evaluate` と `golem-driver` の全テストが `Golem.Emet.Embed` 経由で通過する。
- A2: [root ADR 0612](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md) の A2 を含む性能予算計測が `tett23/emet` 経路で通過し、従来の組版性能予算から後退しない。

## テスト設計

- 既存の `golem-driver` テストスイート（`BundledGoldenSpec`、`FunctionsSpec`、`BookFiltersSpec`、`SugarFiltersSpec`、`KaomojiAaEmojiSpec`、`CallsSpec`）をそのまま `Embed` 経路で実行する（`root_adr0732_i1_driver_golden_suites`）。
- ステップ上限と展開サイズ上限超過の境界テスト `root_adr0732_i2_step_and_expanded_size_limits` を追加する。

## トレードオフ

- Phase 3（LSP/REPL）や Phase 4（削除）と同時に行わず通常組版の評価経路だけを先に切り替えることで、組版出力と性能予算の回帰原因を評価経路のみに限定して切り分けられる。

## 参考文献

- [root ADR 0612: Emet が .gm に返す値の延べの大きさの上限](0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)
- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替える](0659-embed-tett23-emet.md)
- [root ADR 0730: tett23/emet の固定版更新と公開関数種別および名前付き引数の規約を定める](0730-update-emet-pin-and-embed-export-conventions.md)
- [root ADR 0731: golem migrate への .emet 移行規則追加と旧 Golem.Emet diagnostic コードの対応と廃止計画](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md)
- [通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画](../research/2026-12-18-golem-emet-removal-plan.md)
