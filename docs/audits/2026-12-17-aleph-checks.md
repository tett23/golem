# Aleph 連携と関連 ADR の受けいれ条件の監査記録 (2026-12-17)

この記録は、`origin/main`（`2689cbd3f`）の Golem と Aleph（`4e3239b`）を用いた実動作・結合検証により、Aleph 連携に関わる ADR の受けいれ条件を確かめた結果である。
対象は、[root ADR 0662](../adr/0662-galley-output.md)、[root ADR 0664](../adr/0664-publication-profiles.md)、[root ADR 0665](../adr/0665-suite-lock.md)、[root ADR 0671](../adr/0671-aleph-first-manual.md)、[root ADR 0672](../adr/0672-versioned-public-examples.md)、[root ADR 0678](../adr/0678-redline-preflight.md)、[root ADR 0687](../adr/0687-version-complete-workspace-rename-plans.md)、[root ADR 0711](../adr/0711-read-redline-events-in-the-shape-golem-implements.md)、[root ADR 0718](../adr/0718-carry-the-requested-font-in-missing-font-diagnostics.md) である。
この記録で用いた一時ファイルは `/private/tmp/claude/aleph-check-2026-12-17/` に置き、リポジトリには含めない。

## 環境と方法

Golem は、`origin/main`（`2689cbd3f`）からビルドした `golem` 実行ファイル、および公開バイナリ `golem 0.1.0-rc4`（Aleph の `tools.versions` 固定版）を用いた。
Aleph は `/Users/tett23/repositories/src/github.com/tett23/aleph`（`4e3239b`）を用いた。
同リポジトリで `cargo test --lib` は 642 passed、0 failed、7 ignored で通過した。
また、`app/preview/layout-map.ts`（`parseLayoutMap`）を Node.js から直接呼び出して、Golem が出力したゲラ対応表を検証した。

## 1. 標準ゲラと Aleph の対応表（root [ADR 0662](../adr/0662-galley-output.md) A1）

本組 PDF（`build/pdf/urn-uuid-22222222-3333-4444-8555-666666666666.pdf`、SHA-256: `fc44bd6293fecaaa1033eb0a912efecef1cacc52e1cd8241b8aa02c1ead01d87`）を生成した後、同じ行（`chapters/01.gm` の `[11, 17)` と `[20, 26)`）に 2 件の赤字を付けた `review.json` を用意し、`golem build --galley --show-redlines --galley-redlines review.json` を実行した。

| 確認項目 | 実測結果 |
| --- | --- |
| 本組 PDF の不変性 | 実行前後の SHA-256 が `fc44bd6293fecaaa1033eb0a912efecef1cacc52e1cd8241b8aa02c1ead01d87` で一致 |
| ゲラ PDF 出力 | `build/galley/urn-uuid-22222222-3333-4444-8555-666666666666.pdf`（95,168 B、SHA-256: `2df698a35ac2cab9a4d70749d59886b65cb5f9bd00e97f5551ee86ab929ca618`） |
| 対応表と Aleph 読み込み | `build/galley/layout-map.json`（9,370 B）を Aleph の `parseLayoutMap` で読み込み、`mode: "galley"`、`pdfSha256` 一致、`pages: 1`、`runs: 38` を確認 |

テスト設計の 5 種のテスト（`root_adr0662_a1_help`、`root_adr0662_i1_margin`、`root_adr0662_i2_redlines`、`root_adr0662_i2_cache`、`root_adr0662_a1_isolation`）も実装済みであり、A1 を満たすため [root ADR 0662](../adr/0662-galley-output.md) を `accepted` に更新する。

## 2. 出版プロファイルの再現性（root [ADR 0664](../adr/0664-publication-profiles.md) A1）

異なる 2 つの作業ディレクトリ（`pub_a`、`pub_b`）にプロジェクトを複製し、`publication.toml`（`label`、`book`、`author` と `locked = ["trim"]`）を指定して `golem build --target pdf --publication publication.toml` と `golem preflight --publication publication.toml` を実行した。

| 項目 | `pub_a` | `pub_b` |
| --- | --- | --- |
| 出力 PDF の SHA-256 | `86b0f05292d69e2df11e446fdcd2a973b456829cb22dd863ee81b8220191b7bb` | `86b0f05292d69e2df11e446fdcd2a973b456829cb22dd863ee81b8220191b7bb` |
| `publication.lock.json` の SHA-256 | `ac5eed064e78ef72b88dd5c02443354923fb814484e1c8430d007429a3149097` | `ac5eed064e78ef72b88dd5c02443354923fb814484e1c8430d007429a3149097` |
| プリフライト結果 | エラー 9、警告 0（対象 PDF: `414d9aaf...acfe`） | エラー 9、警告 0（対象 PDF: `414d9aaf...acfe`） |

テスト設計の 4 種のテスト（`root_adr0664_a1_help`、`root_adr0664_i1_resolve`、`root_adr0664_i2_lock`、`root_adr0664_a1_replay`）も実装済みであり、A1 を満たすため [root ADR 0664](../adr/0664-publication-profiles.md) を `accepted` に更新する。

## 3. 全参照改名計画の LSP 契約版 2（root [ADR 0687](../adr/0687-version-complete-workspace-rename-plans.md) A1）

2 プロジェクト（`proj_a`、`proj_b`）と通常 Markdown リンク、画像参照、Wiki リンクを含むワークスペースで `golem lsp` の結合検証を行った。
`origin/main` からビルドした `golem lsp` は `initialize` で `capabilities.experimental.golem.planFileMove: 2` を返し、章の改名で `version: 2` の編集計画（`proj_a/manifest.toml` と `proj_b/note.md` の通常リンク・Wiki リンク）を、画像の改名で `proj_b/note.md` の画像リンク編集計画を返した。
Aleph 側も `app/tree-move-flow.ts` と `app/lsp/client.ts` で契約版 2 を要求し、`cargo test --lib` の `adr0265_*` テストが通過している。

しかし、GitHub Releases の公開バイナリは `v0.1.0-rc4` が最新であり、同バイナリの `initialize` は `planFileMove: 1` を返す。
そのため、A1「公開バイナリを使い、二つのプロジェクトにまたがる章と画像の改名で、新しい契約版を照合してからすべての参照の編集を受け取れる」をまだ満たせず、[root ADR 0687](../adr/0687-version-complete-workspace-rename-plans.md) は `accepted-pending` を維持する。

## 4. 今回完了しなかった項目

- **[root ADR 0665](../adr/0665-suite-lock.md)**: Golem リポジトリに `suite.lock.toml` が未配置であり、Aleph 側の `tools.versions` 投影も未実装のため、`accepted-pending` を維持する。
- **[root ADR 0671](../adr/0671-aleph-first-manual.md)**: 初見の編集者による 10 分以内の操作検証（`human-device` による所要時間と OS ごとの記録）が必要なため、`accepted-pending` を維持する。
- **[root ADR 0672](../adr/0672-versioned-public-examples.md)**: 製品ページおよび実例リンクの仕組みとテスト（`root_adr0672_*`）が未実装のため、`accepted-pending` を維持する。
- **[root ADR 0678](../adr/0678-redline-preflight.md)・[root ADR 0711](../adr/0711-read-redline-events-in-the-shape-golem-implements.md)**: Aleph 側で赤字チケット書き出し（`Aleph ADR 0246`、`accepted-pending`）が未実装であり、共通試験データによる照合ができないため、現状のステータスを維持する。
- **[root ADR 0718](../adr/0718-carry-the-requested-font-in-missing-font-diagnostics.md)**: Aleph 側で `G03010`・`G08002` の `facts` を読む「フォントを探す」操作（`Aleph ADR 0239`・`0262`、`accepted-pending`）が未実装のため、`accepted-pending` を維持する。
