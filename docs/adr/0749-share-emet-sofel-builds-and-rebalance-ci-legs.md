# ADR 0749: emet と arm 版 sofel のビルドを共有し、CI の build 脚と outputs 成果物を再編成する

Status: superseded [{"part":"「3. `outputs` 成果物の先出し」と I4 の、待機先の名前","by":["docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md"],"kind":"replace"},{"part":"「実装すること」の 1 の、共有する sofel を arm 版に限ることと、成果物を使う側を `build` の各脚に限ること","by":["docs/adr/0815-share-emet-and-sofel-with-every-job-that-builds-golem.md"],"kind":"replace"}]

## 文脈

プルリクエストの CI の時間予算（`#1518`、300 秒以下）に対し、`budget.yml` 実行 `50423803454` の `ci-critical-path.sh` 中央値は 975 秒に達している（[2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)）。
20 実行のうち 16 回は `changes`、`build`、`parser-fmt-manuscripts`、`ci` を通り、4 回は `changes`、`wasm`、`ci` を通っている。

組版性能の修正（調査報告の推奨ロードマップ P0 である `Paginate` と `parser-fmt-manuscripts (arguments)` の性能最適化）および `scripts-macos` 分離（[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)）を進めても、`build` と後続ジョブには構造的な重複と偏りが残る。
具体的には、全レッグでの `emet` 再ビルド、arm 全レッグでの `sofel` 再ビルド、`tests-driver-a` と `tests-rest-b` へのテスト集中、および `outputs` の成果物待ちがクリティカルパスを押し上げている。

したがって、この ADR では [root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) の I6（展開済み `third_party/` ツリーの `actions/cache` 禁止）を守りながら、`emet` と arm 版 `sofel` の 1 回ビルドと配布化、`tests-driver` と `tests-rest-b` の再分割、および `outputs` 成果物の先出しを定める。

## 調査した事項

`budget.yml` 実行 `50423803454` の成果物と `ci.yml` 実行 `50397557693`、および現行リポジトリのファイルは次の事実を示している（[2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)）。

| ボトルネック | 計測値（中央値または実測） | 根拠となる箇所 |
| --- | --- | --- |
| `emet C API` の毎レッグ Rust ビルド | 14 レッグすべてで 69.5 から 88.0 秒 | `scripts/fetch-emet.sh:198-200`（`cargo +"$RUST_VERSION" rustc --offline --locked --release` を毎回実行） |
| arm 版 `sofel C API` の毎レッグ Rust ビルド | arm 6 レッグで各 36.0 秒 | `scripts/fetch-sofel.sh:40,112-113`（`aarch64-unknown-linux-gnu` の `ASSET_SHA` が空） |
| `tests-driver-a` の負荷集中 | x86 582.0 秒、arm 551.5 秒（`50397557693`: `golem-driver-pdf-test` x86 477s / arm 352s、`golem-driver-cli-test` x86 351s / arm 240s、`global` x86 55s / arm 33s） | `scripts/ci/test-suites.sh:46`（`DRIVER_A` に 3 スイート同居） |
| `tests-rest-b` の負荷集中 | arm 622.0 秒、x86 504.5 秒（`50397557693` arm: `golem-cli-test` 151s、`golem-lsp-test` 37s） | `scripts/ci/test-suites.sh:47-48`、`scripts/ci/build-targets.sh:71-75` |
| `outputs` 成果物待ち | `wasm` 待機中央値 78s（最大 1744s）、`visual` 429s、`verapdf` 370s、`editors-lsp` 277s（実処理は `visual` 約 25s、`verapdf` 約 68s、`editors-lsp` 約 14s） | `.github/workflows/ci.yml:240-247,1197,1301,1573,1627` |
| `parser-fmt-proofs / eval` | 中央値 339.0 秒 | コミット `d6d0ee657` で `.github/workflows/parser-fmt-proofs.yml:28` の matrix から既に除去済み |

あわせて、既存 ADR との制約を次のとおり確認した。

- [root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) の I6 は、`actions/cache`、`actions/cache/restore`、`actions/cache/save` の `path` に、`third_party/downloads`、`third_party/ghc-wasm`、`third_party/hosttools` 以外の `third_party/` 配下を指定することを禁じている。
- [root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md) の I3 は、`cache-dist` を `ci` ジョブの `needs` に入れないことを求めている（`.github/workflows/ci.yml:187-189`）。
- `scripts/fetch-sofel.sh:38,94-101` は、`x86_64-unknown-linux-gnu` についてリリース成果物の SHA-256（`ASSET_SHA`）を `scripts/ci/fetch-url.sh` で照合して展開している。

本 ADR による期待削減秒数（`emet` 70 から 88 秒、arm `sofel` 36 秒、テスト再分割 120 から 200 秒、待機 60 から 150 秒）は調査報告に基づく推測値であり、実測は実装後に確認する。

## 実装すること

### 1. `emet` と arm 版 `sofel` の 1 回ビルドと配布化

[root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) I6 に触れずに毎レッグの Rust コンパイルを排除するため、次の 2 経路を採る。

- **arm 版 `sofel` の配布経路**: `tett23/sofel` のリリースに `aarch64-unknown-linux-gnu` 向けアーカイブを公開し、`scripts/fetch-sofel.sh:40` にその `ASSET_SHA` を固定する。
  これにより、arm 6 レッグは `x86_64-unknown-linux-gnu` と同じ `scripts/ci/fetch-url.sh` の SHA-256 検証経路を使う。
- **`emet`（および `ASSET_SHA` 未固定期間の arm 版 `sofel`）のラン単位アーティファクト共有**: `.github/workflows/ci.yml` に、アーキテクチャ別（`ubuntu-24.04` および `ubuntu-24.04-arm`）の `native-deps` ジョブを追加する。
  `native-deps` は `libemet.a`、`emet.h`、`LICENSE`、`mimoid-LICENSE`、`VERSION`（および `ASSET_SHA` が空のターゲット向けの `sofel` 成果物一式）を 1 回だけビルドし、`SHA256SUMS` を添えて `actions/upload-artifact` でアップロードする。
  後続の `build` 各脚は `actions/cache` ではなく `actions/download-artifact` でこれを受け取り、展開前に `SHA256SUMS` を照合して一致したときだけ `third_party/emet/<target>`（または `third_party/sofel/<target>`）へ配置し、`fetch-emet.sh` または `fetch-sofel.sh` は `cabal.project.local` の書き出しだけを行う。

`tett23/emet` が将来リリースアーカイブと `ASSET_SHA` を提供するようになったときは、`fetch-sofel.sh` と同じ `fetch-url.sh` 経路へ置き換え、`native-deps` から `emet` を外せる。

### 2. `tests-driver` と `tests-rest-b` の再分割

`scripts/ci/test-suites.sh` と `scripts/ci/build-targets.sh`、および `.github/workflows/ci.yml` の `build` matrix を更新し、重いスイートを独立脚へ分離する。
各アーキテクチャ（`ubuntu-24.04` および `ubuntu-24.04-arm`）の分割構成を次の表に定める。

| 脚 | 対象スイート（`test-suites.sh`） | 追加で組む実行ファイル（`build-targets.sh`） |
| --- | --- | --- |
| `tests-driver-a` | `golem-driver-pdf-test` | なし |
| `tests-driver-c` | `golem-driver-cli-test` | なし |
| `tests-driver-b` | 上記以外の `golem-driver` のスイート（既存の `golem-driver-page-test`、`golem-driver-output-test`、`golem-driver-parallel-test` に加え、`golem-driver-global-test` および今後の新規スイート） | なし |
| `tests-rest-a` | `golem-emet-test`、`golem-parser-test`、`golem-typeset-test` | `peg-cli:exe:peg-hs` |
| `tests-rest-c` | `golem-layout-test`、`golem-pdf-test`、`golem-test-support-test` | なし |
| `tests-rest-d` | `golem-cli-test`、`golem-lsp-test` | なし |
| `tests-rest-b` | 上記以外の rest スイート（今後の新規スイートを含む） | `golem` 以外の実行可能ファイル |

従来の `driver` の catch-all（`tests-driver-b`）と `rest` の catch-all（`tests-rest-b`）の性質はそのまま維持し、新規スイートが一覧漏れなく実行されるようにする。
`scripts/ci/suite-limits.tsv` の既存上限はスイート単位（アーキテクチャとクラウドの組ごと）のため、分割で上限値を緩めることはしない。

### 3. `outputs` 成果物の先出し

`.github/workflows/ci.yml` の `build (ubuntu-24.04, outputs)`（`.github/workflows/ci.yml:240-247`）から、依存ジョブの待ち時間を伸ばしている生成物を次のように切り離して先出しする。

- `cabal build golem` の完了直後に `golem-linux-x86_64` をアップロードし、`editors-lsp` が `visual` PDF や PDF/A の生成を待たずに進めるようにする。
- `wasm-native-list` を `visual` 用 PDF 生成より前に生成して即座にアップロードし、`wasm` の `Wait native list` 待機を短縮する。
- `conformance-pdfs`（veraPDF 用 PDF/A 11 秒）も、`visual` 用 PDF 生成（62 秒）より前のステップで生成してアップロードするか、`outputs-visual` 脚を分離して `visual` PDF 生成完了を待たずに `verapdf` へ渡す。
- `wasm`、`visual`、`editors-lsp`、`verapdf` の `scripts/visual/wait-pdfs.sh` 呼び出し（`.github/workflows/ci.yml:1197,1301,1573,1627`）の待機先ジョブ名を、先出し先のジョブ名に合わせる。

`cache-dist` は `ci` ジョブの `needs` に加えず、[root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md) の I3 を維持する。
本 ADR 採択時には、[root ADR 0395](0395-bring-the-pull-request-ci-under-five-minutes.md)、[root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md)、[root ADR 0457](0457-split-the-tests-rest-runner-in-two.md)、[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)、[root ADR 0659](0659-embed-tett23-emet.md) の該当箇所へ `supplement` を追記する。

## 実装しないこと

- [root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) の I6 を緩和し、展開済み `third_party/` ツリーを `actions/cache` で保存すること。
- テストスイートの削除、夜間実行への移動、または `suite-limits.tsv` の緩和。
- `wasm` ジョブの夜間実行化、または `docs/budgets.md` の 300 秒予算の引き上げ（本 ADR と P0、`root ADR 0748` の適用後に [root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) の基準で判断する）。
- `Paginate` や `parser-fmt-manuscripts (arguments)` 自体の性能最適化（調査報告の P0 で扱う）。

## 不変条件

- `I1`: `.github/workflows/*.yml` の `actions/cache`、`actions/cache/restore`、`actions/cache/save` の `path` において、`third_party/` 配下は `third_party/downloads`、`third_party/ghc-wasm`、`third_party/hosttools` に限られる。
- `I2`: `native-deps` から受け取った `emet`（および `ASSET_SHA` 未設定時の `sofel`）のアーティファクトは、`build` の利用脚で展開前に `SHA256SUMS` を照合し、不一致または欠落時は展開せず非ゼロ終了する。
- `I3`: `scripts/ci/test-suites.sh` の `driver-a`、`driver-b`、`driver-c` は `golem-driver` の全スイートを排他的かつ網羅的に分割し、`rest-a`、`rest-b`、`rest-c`、`rest-d` は rest の全スイートを排他的かつ網羅的に分割し、一覧外のスイートは `driver-b` または `rest-b` に入る。
- `I4`: `.github/workflows/ci.yml` は `golem-linux-x86_64`、`wasm-native-list`、および `conformance-pdfs` を `visual` 用 PDF 生成完了より前のステップまたは別脚でアップロードし、`wasm`、`visual`、`editors-lsp`、`verapdf` の待機先が実在するジョブ名と一致する。
- `I5`: `.github/workflows/ci.yml` の `cache-dist` は `ci` ジョブの `needs` に含まれない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 更新後の `.github/workflows/*.yml` のキャッシュ手順 | `third_party/` 配下の対象が許可された 3 パスのみ | `I1` |
| `SHA256SUMS` が一致する `native-deps` アーティファクト | `third_party/emet/<target>`（または `sofel`）へ展開され終了コード 0 | `I2` |
| 1 バイト改変された `native-deps` アーティファクトまたは欠落した `SHA256SUMS` | 展開せず非ゼロ終了する | `I2` |
| 既存全モジュールに対する `test-suites.sh driver-*` および `rest-*` | 各スイートがちょうど 1 つの脚に出現する | `I3` |
| 一覧に無い新規 `golem-driver` スイートと新規 rest スイート | それぞれ `driver-b` と `rest-b` にのみ出現する | `I3` |
| 更新後の `ci.yml` の `outputs` 関連ジョブと `wait-pdfs.sh` | `golem-linux-x86_64`、`wasm-native-list`、および `conformance-pdfs` が `visual` PDF 生成完了を待たずにアップロードされ、待機先名が一致する | `I4` |
| `cache-dist` を `ci` の `needs` に追加したワークフロー | 構造検査が失敗する | `I5` |

## 受けいれ条件

- `A1`: `native-deps` 導入後（および `sofel` の arm `ASSET_SHA` 固定後）の `ci.yml` ログにおいて、`build` 各脚での `emet` および arm `sofel` の Rust ビルド時間が 0 秒（配布物展開と照合のみ）になっている。
- `A2`: `scripts/ci/test-suites.sh`、`scripts/ci/build-targets.sh`、および `.github/workflows/ci.yml` の `I1` から `I5` を検証するテストがすべて通る。
- `A3`: P0、[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)、および本 ADR の適用後、直近 20 回の `ci.yml` 実行に対して `scripts/ci/ci-critical-path.sh` の中央値と臨界経路内訳を記録し、[root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) の予算見直し判断基準に引き渡す。

## テスト設計

- `scripts/ci/test.sh` に次のテストを追加する。
  - `root ADR 0749 I1: actions/cache paths under third_party remain limited to allowed entries`
  - `root ADR 0749 I2: native-deps artifact extraction verifies SHA256SUMS and rejects tampered or missing checksums`
  - `root ADR 0749 I3: driver and rest splits partition all suites disjointly and route new suites to driver-b and rest-b`
  - `root ADR 0749 I4: outputs uploads golem, wasm-native-list, and conformance-pdfs before visual PDFs and wait-pdfs targets match job names`
  - `root ADR 0749 I5: cache-dist remains excluded from ci.needs`
- `A1` と `A3` は実装 PR マージ後の `ci.yml` 実行ログと `scripts/ci/ci-critical-path.sh` 出力で確かめる。

## トレードオフ

- `build` の matrix 脚が増える（`tests-driver-c` と `tests-rest-d` が各アーキテクチャで 1 脚ずつ、計 4 脚増える）うえ、`native-deps` ジョブが 2 脚増えるため、GitHub Actions の延べランナー消費時間は増える。
  一方で、直列の待ち時間を並列化することでプルリクエストの壁時計時間を縮め、開発者の待機を減らすことを優先する。
- `outputs` と `native-deps` の間でランナー起動の固定費（checkout など）が一部増える。
  しかし、`visual`、`verapdf`、`editors-lsp`、`wasm` の数百秒規模の待機（最大 1744 秒）に比べれば固定費は十分小さい。
- `emet` のリリースアーカイブが整うまでは、`ci.yml` の実行ごとに 1 回ずつ `native-deps` で Rust ビルドが走る。
  それでも 14 回から 2 回への削減であり、ラン単位アーティファクトは `actions/cache` 容量（`#1651`）を圧迫しない。

## 参考文献

- [2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)
- [root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md)
- [root ADR 0395](0395-bring-the-pull-request-ci-under-five-minutes.md)
- [root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md)
- [root ADR 0457](0457-split-the-tests-rest-runner-in-two.md)
- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- [root ADR 0659](0659-embed-tett23-emet.md)
- [root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)
- [root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md)
