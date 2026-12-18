# 未解決 issue 16 件の原因と現状の調査 (2026-12-18)

## 概要

2026-12-18 時点で `tett23/golem` に開いている issue は 16 件であり、内訳は `ci-failure` が 13 件、`budget-violation` が 3 件である。
このうち `#1576`（列挙の範囲の和の時間）と `#1651`（Actions のキャッシュの合計）の 2 件はすでに予算を満たしており、`bin/budget-check` が issue を自動で閉じない仕様のために開いたまま残っている。
さらに `#1650`（`debug-rts-nightly.yml/suites`）は一過性の blackhole 停滞であり、次回の定期実行では同じテストが通っている。
残る 13 件は `origin/main`（`1192f0e5c`）でも継続しており、原因は `fetch-emet.sh` 呼び出しの欠如、Wasm テスト一覧と基盤の不整合、HTML ブラウザテストのフォント設定不足、文法と新レイアウトと夜間サンプルの未追従、Action と Wasmtime の更新遅れ、および PR CI のクリティカルパス超過の 6 群に分かれる。

## 範囲と方法

調査対象は 2026-12-18 08:48 (JST) 時点で開いていた `tett23/golem` の issue 全 16 件である。
基準コミットはローカル `main` と一致する `1192f0e5cdc73141d79e21f3dadd1ff0689bb3e5` とし、各 issue の本文とコメント、対応する GitHub Actions の失敗ログ、および該当するワークフローとソースコードを一次資料として照合した。
調査時点で未完了だった `browser.yml/safari` の見込みや次回実行への影響など、ログから直接確認できていない推論には「推測」と明記して事実と区別した。

## 原因の全体像

```mermaid
flowchart TD
  Open["開いている issue 16 件"] --> Resolved["解消済み 2 件: #1576, #1651"]
  Open --> Transient["一過性 1 件: #1650"]
  Open --> Active["継続中 13 件"]

  Active --> EmetFetch["fetch-emet.sh 欠如: #1649, #1696, #1699"]
  EmetFetch -.二次波及.-> WasmSkips["#1618, #1617 にも波及"]
  Active --> WasmCfg["Wasm テスト一覧と基盤: #1618, #1617"]
  Active --> Browser["ブラウザ HTML フォント設定: #1622, #1621"]
  Active --> Feature["文法、レイアウト、夜間サンプル: #1616, #1698, #1669"]
  Active --> Advisories["Action と Wasmtime 更新遅れ: #1620, #1619"]
  Active --> Perf["PR CI 予算超過: #1518"]
```

## issue 一覧

| issue | ラベル | ワークフロー / 予算名 | 状態 | 原因の要約 | 根拠 |
| --- | --- | --- | --- | --- | --- |
| `#1518` | `budget-violation` | プルリクエストの CI の時間 | 継続中 | 中央値 747.5s（最新記録 1019s）で上限 300s を超過 | P1、P2 |
| `#1576` | `budget-violation` | 列挙の範囲の和の時間 | 解消済み | 24.65s〜25.625s で上限 30s 以内に回復（未クローズ） | P1、P3 |
| `#1651` | `budget-violation` | Actions のキャッシュの合計 | 解消済み | 7.82 GB〜8.47 GB で上限 9.99 GB 以内に回復（未クローズ） | P1、P4 |
| `#1699` | `ci-failure` | `wasm-tests.yml/native` | 継続中 | `fetch-emet.sh` 欠如で `Missing C library: emet` | P5 |
| `#1618` | `ci-failure` | `wasm-tests.yml/skips` | 継続中 | `test-failures.tsv` の旧名 5 件不一致（直近は `#1699` 波及） | P6 |
| `#1617` | `ci-failure` | `wasm-tests.yml/wasm` | 継続中 | `watchdogResourceTests` 5 件未登録と `fetch-emet.sh --wasm` 欠如など | P7 |
| `#1696` | `ci-failure` | `race.yml/race` | 継続中 | `fetch-emet.sh` 欠如で `emet.h: No such file or directory` | P8 |
| `#1649` | `ci-failure` | `pagination-proof.yml/check` | 継続中 | `fetch-emet.sh` 欠如で `emet.h: No such file or directory` | P9 |
| `#1622` | `ci-failure` | `browser.yml/chromium` | 継続中 | `horizontal/manifest.toml` に `fonts` 指定がなく `golem-code-latin` 不在 | P10 |
| `#1621` | `ci-failure` | `browser.yml/safari` | 継続中 | `#1622` と同一原因（`fonts = "embed"` 未指定） | P11 |
| `#1616` | `ci-failure` | `parser-fmt-proofs.yml/prove (grammar)` | 継続中 | `generate.mjs` が `Golem.hpeg` の `\r\n` 規則等に未追従 | P12 |
| `#1698` | `ci-failure` | `enum.yml/enum (1)` | 継続中 | `GOLEM_ENUM_DEPTH=5` で [root ADR 0654](../adr/0654-balance-column-heights-before-page-breaks.md)、[root ADR 0655](../adr/0655-choose-page-breaks-by-dynamic-programming.md)、[root ADR 0656](../adr/0656-optimise-page-breaks-per-spread.md) が不変条件 P3、P4、P5 に違反 | P13 |
| `#1669` | `ci-failure` | `samples-nightly.yml/books` | 継続中 | `gh run download` の展開先パスと `find` 対象の不一致 | P14 |
| `#1620` | `ci-failure` | `advisories.yml/actions` | 継続中 | 固定済み Action 4 件の SHA が最新タグより古い | P15 |
| `#1619` | `ci-failure` | `advisories.yml/wasmtime` | 継続中 | `wasmtime` `50.0.1` に 28 件の GHSA アドバイザリが該当 | P16 |
| `#1650` | `ci-failure` | `debug-rts-nightly.yml/suites (ubuntu-24.04)` | 一過性 | `golem-driver-page-test` が blackhole 停滞で 300s 停止（次回は通過） | P17 |

## 詳細と再現

### 1. 解消済みの予算違反 (`#1576`, `#1651`)

`#1576` と `#1651` は `budget.yml` の直近実行で予算を満たしているため、問題自体は解消している。
外部リポジトリ `tett23/dotfiles` の `bin/budget-check`（`274-286` 行）は予算回復時に一度だけコメントを残し、issue を自動では閉じない仕様であるため、両 issue とも開いたまま残っている（P1）。

`#1576`（列挙の範囲の和の時間、予算 `<= 30` 秒）は、run `49583282773` で `24.65` 秒と記録されて予算内に回復し、その後の `49767878953` では `23.335` 秒、最新の `49958214515` でも `25.625` 秒と 3 回連続で基準を満たした（P3）。
ただし上限に対する余裕は 4〜7 秒と小さいため、ランナーの揺らぎで再び超過する余地はある。

`#1651`（Actions のキャッシュの合計、予算 `<= 9999999999` バイト）は、run `49958214515` で `8470988054` バイトまで下がり、2026-12-18 の手元計測 `sh scripts/ci/cache-usage.sh` でも `7823588825` バイトであった（P4）。
また、`pr-caches.yml` の直近 4 回の `main` 実行もすべて成功している（P4）。

以上の実績から、両 issue とも確認のうえで閉じられる状態である。

### 2. `fetch-emet.sh` の欠如によるビルド失敗 (`#1649`, `#1696`, `#1699`)

[root ADR 0659](../adr/0659-embed-tett23-emet.md) の実装（コミット `f665c3548`）で `modules/golem-emet/cbits/golem_emet.c` の `#include <emet.h>` と `golem-emet.cabal` の `extra-libraries: emet` が入った後、`scripts/fetch-emet.sh` を呼んでいない 3 つのワークフローが一斉に失敗した（P5、P8、P9）。

- **`#1649` (`pagination-proof.yml/check`)**: run `50173648851` で `cabal build all` が `cbits/golem_emet.c:4:10: fatal error: emet.h: No such file or directory` により失敗した（P9）。`.github/workflows/pagination-proof.yml`（`39-44` 行）は `fetch-wasmtime.sh` と `fetch-sofel.sh` のみを実行しているため、`fetch-emet.sh` の追加が必要である（P9）。
- **`#1696` (`race.yml/race`)**: run `50168686487` で `Build golem` と `The race tests, 40 times` が同じ `emet.h` 欠如で失敗し、空の `$GOLEM` のまま後続ステップが走って `EACCES` と `ENOENT` を連鎖させた（P8）。`.github/workflows/race.yml`（`111-117` 行）への `fetch-emet.sh` 呼び出しとキャッシュキーへの追加、および後続ステップの `success()` ガードが必要である（P8）。
- **`#1699` (`wasm-tests.yml/native`)**: run `50179283255` で `Error: [Cabal-4345] Missing dependency on a foreign library: * Missing (or bad) C library: emet` により失敗した（P5）。`.github/workflows/wasm-tests.yml` の `native`（`115-121` 行）と `wasm`（`233` 行）の両方に `scripts/fetch-emet.sh`（wasm 側は `--wasm`）を追加すれば解消する（P5）。

### 3. Wasm テスト基盤の定義ずれ (`#1618`, `#1617`)

Wasm テストでは `fetch-emet.sh` 欠如に加え、`scripts/wasm/test-failures.tsv` と実テストのずれが失敗の原因になっている。

`#1618`（`wasm-tests.yml/skips`）の直近 run `50179283255` は `#1699` の二次障害で `wasm-tests-native` が見つからず落ちたが、その前の run `49947088700` では `scripts/wasm/check-skips.sh`（`45-57` 行）が A3 違反 5 件で終了コード 1 を返した（P6）。
具体的には、`scripts/wasm/test-failures.tsv` の `166` 行目（`R5: a manuscript call and its REPL expression share the last available step`）はテスト自体が廃止済みであり、残る 4 件（`176`、`232`、`233`、`290` 行目）も ADR 番号の追記などで現在のテスト名と一致していない（P6）。

`#1617`（`wasm-tests.yml/wasm`）は run `49947088700` と `50179283255` の両方で `A2 golem-test-support-test: the tests not in test-failures.tsv exited 1`（OK 122、FAIL 5）により失敗している（P7）。
失敗した 5 件は `modules/golem-test-support/test/Main.hs`（`525-542` 行）の `watchdogResourceTests`（[root ADR 0528](../adr/0528-let-the-watchdog-watch-the-acquisition-of-resources.md)）であり、WASI が `runInteractiveProcess` に非対応なため失敗するにもかかわらず `test-failures.tsv`（`300-303` 行）へ登録されていなかった（P7）。
また run `50179283255` では、`fetch-emet.sh --wasm` 欠如による `golem-emet` 依存 8 スイート（`golem-driver` 6 スイート、`golem-emet-test`、`golem-evaluate-test`）と、`modules/golem-font/test/CffSpec.hs:488` の `[-Woverflowed-literals]` エラーによる `golem-font-test` の計 9 スイートが `not built` となった（P7）。

### 4. ブラウザ HTML テストのフォント設定不足 (`#1622`, `#1621`)

`#1622`（`browser.yml/chromium`）と `#1621`（`browser.yml/safari`）は同一の原因で継続して失敗している。
`scripts/browser/html-checks.mjs`（`50-66` 行）は、`pre 1..3` の先頭 `font-family` と `document.fonts` に `golem-code-latin` があることを要求する（P10）。
しかし `scripts/browser/fixtures/horizontal/manifest.toml`（`16` 行）の `[targets.html]` に `fonts` 指定がなく、既定値 `WebFontsGeneric`（`hcEmbedFonts = False`）のまま生成されるため `monospace` のみとなり `FAIL: pre and code` になる（P10、P11）。
基準コミット `1192f0e5c` で走った run `50185272058` でも `chromium` ジョブは同一エラーで失敗済みであり、`safari` ジョブも同一の `browser-inputs` を使うため同様に失敗する見込みである（`safari` は調査時点で開始前の `queued` 状態のため推測）（P10、P11）。

### 5. 文法変更、新レイアウト、夜間サンプルの未追従 (`#1616`, `#1698`, `#1669`)

- **`#1616` (`parser-fmt-proofs.yml/prove (grammar)`)**: run `50168984234` で `experiments/parser-fmt-proof/grammar/test.mjs`（`54` 行）が `StringLit` や `Nl` 等を `unsupported` として失敗した（P12）。`modules/golem-parser/grammar/Golem.hpeg`（`282`、`465` 行）が `\r\n` 対応（[root ADR 0685](../adr/0685-read-manuscripts-with-crlf.md)）などで更新された一方、`generate.mjs`（`133-142`、`351-357` 行）が旧規則のまま一致判定しているためである（P12）。
- **`#1698` (`enum.yml/enum (1)`)**: run `50173761375` の `GOLEM_ENUM_DEPTH=5` で `modules/golem-layout/test/PaginateInvariantsSpec.hs`（`862`、`867`、`872` 行）の 3 件が失敗した（P13）。PR CI の `prDepth=3` では見つけられなかった 5 要素列で、[root ADR 0654](../adr/0654-balance-column-heights-before-page-breaks.md)（`balance-columns = true`）が不変条件 P3 と P4 の違反、[root ADR 0655](../adr/0655-choose-page-breaks-by-dynamic-programming.md)（`page-breaking = optimal`）と [root ADR 0656](../adr/0656-optimise-page-breaks-per-spread.md)（`balance-spreads = true`）が不変条件 P5 の違反を起こしている（P13）。
- **`#1669` (`samples-nightly.yml/books`)**: 導入以来 run `49947819732` と `50180016071` の 2 回とも終了コード 1 で失敗している（P14）。`.github/workflows/samples-nightly.yml` の `62` 行目は `gh run download "$RUN" -n golem-linux-x86_64 -D "$RUNNER_TEMP/ci"` により `$RUNNER_TEMP/ci` 直下へバイナリを展開するが、`68` 行目が `$RUNNER_TEMP/ci/golem-linux-x86_64` 配下で `find` しているため見つからない（P14）。

### 6. Action と Wasmtime の更新遅れ (`#1620`, `#1619`)

- **`#1620` (`advisories.yml/actions`)**: run `49954672740` で `scripts/ci/actions-pins.sh latest` が 4 つの Action（`actions/setup-node` `v7.1.0`→`v7.2.0`、`haskell-actions/setup` `v2.12.1`→`v2.13.1`、`jdx/mise-action` `v5.2.9`→`v5.6.2`、`cachix/install-nix-action` `v31.11.5`→`v32.1.1`）の SHA 遅れを検出した（P15）。`sh scripts/ci/actions-pins.sh update` で一括更新できる（P15）。
- **`#1619` (`advisories.yml/wasmtime`)**: run `49954672740` で `scripts/wasmtime-advisories.sh` が `scripts/fetch-wasmtime.sh`（`23` 行）の `VERSION=50.0.1` に対し critical 2 件と high 3 件を含む 28 件の GHSA アドバイザリを検出した（P16）。影響範囲の上限は `< 50.0.4` であるため、`50.0.4` 以上の最新安定版へ更新し、`scripts/wasmtime-licenses.sh` で `licenses/wasmtime-v<VERSION>/MANIFEST.tsv` を用意する必要がある（P16）。

### 7. PR CI の時間予算超過 (`#1518`)

`#1518`（プルリクエストの CI の時間、予算 `<= 300` 秒）は `budget.yml` 最新 run `49958214515` の実測で `747.5` 秒（issue コメント上の最大記録 `1019` 秒）であり、手元実行の `sh scripts/ci/ci-critical-path.sh` でも直近 3 回が `888` 秒、`560` 秒、`910` 秒であった（P2）。
`50168646653`（`888` 秒）の内訳は `changes` (`30s`) → `build (ubuntu-24.04-arm, tests-rest-a)` (`792s`) → `parser-fmt-manuscripts (tables)` (`39s`) → `ci` (`27s`) であり、`arm` ランナー上のテストジョブ分割またはキャッシュ改善、あるいは予算値の再設定が必要である（P2）。

### 8. 一過性停止 (`#1650`)

`#1650`（`debug-rts-nightly.yml/suites (ubuntu-24.04)`）は run `49762664604` で `golem-driver-page-test` が blackhole と MVar 待ちにより 300 秒の `watchdog` に捕捉されたが、直後の run `49951930166` では同テストが `0.09` 秒（スイート全体 `491` 秒）で成功した（P17）。
ただし、`debug-rts-nightly.yml` も `fetch-emet.sh` を呼んでいないため、次回の実行では `#1699` 等と同様のビルド失敗が起きる可能性がある（推測）（P17）。

## 再現と残る問い

- 手元再現できた数値は次のとおりである。`sh scripts/ci/ci-critical-path.sh` は `888` 秒（`50168646653`）、`sh scripts/ci/cache-usage.sh` は `7823588825` バイト（2026-12-18 確認）。
- 残る問いは次の 2 点である。`#1698` の 5 要素反例に対するレイアウト実装側の修正範囲、および `#1518` に対して `tests-rest-a` の分割と予算値 `300` 秒見直しのどちらを採るかは、個別の実装と ADR で決める必要がある。

## 参考文献

- **P1**: `tett23/dotfiles`, `bin/budget-check`（`255-286` 行）, 2026-12-18 確認
- **P2**: `tett23/golem`, issue `#1518`、budget run `49958214515`（`docs/budgets.md:24`, `scripts/ci/ci-critical-path.sh`）, https://github.com/tett23/golem/issues/1518
- **P3**: `tett23/golem`, issue `#1576`、budget run `49583282773` と `49958214515`（`docs/budgets.md:22`）, https://github.com/tett23/golem/issues/1576
- **P4**: `tett23/golem`, issue `#1651`、budget run `49958214515`（`docs/budgets.md:23`, `scripts/ci/cache-usage.sh`）, https://github.com/tett23/golem/issues/1651
- **P5**: `tett23/golem`, issue `#1699`、run `50179283255` job `154747788021`（`.github/workflows/wasm-tests.yml:115-121,233`）, https://github.com/tett23/golem/issues/1699
- **P6**: `tett23/golem`, issue `#1618`、run `49947088700` job `153963324439` と `50179283255`（`scripts/wasm/check-skips.sh:45-57`, `scripts/wasm/test-failures.tsv`）, https://github.com/tett23/golem/issues/1618
- **P7**: `tett23/golem`, issue `#1617`、run `49947088700` と `50179283255`（`modules/golem-test-support/test/Main.hs:525-542`, `scripts/wasm/test-failures.tsv:300-303`, `modules/golem-font/test/CffSpec.hs:488`）, https://github.com/tett23/golem/issues/1617
- **P8**: `tett23/golem`, issue `#1696`、run `50168686487` job `154710619870`（`.github/workflows/race.yml:111-117`）, https://github.com/tett23/golem/issues/1696
- **P9**: `tett23/golem`, issue `#1649`、run `50173648851` job `154727977321`（`.github/workflows/pagination-proof.yml:39-44`）, https://github.com/tett23/golem/issues/1649
- **P10**: `tett23/golem`, issue `#1622`、run `49950747600` と `50185272058`（`scripts/browser/fixtures/horizontal/manifest.toml:16`, `scripts/browser/html-checks.mjs:50-66`）, https://github.com/tett23/golem/issues/1622
- **P11**: `tett23/golem`, issue `#1621`、run `49950747600`（`.github/workflows/browser.yml:271-275`）, https://github.com/tett23/golem/issues/1621
- **P12**: `tett23/golem`, issue `#1616`、run `50168984234`（`experiments/parser-fmt-proof/grammar/generate.mjs`, `modules/golem-parser/grammar/Golem.hpeg:282,465`）, https://github.com/tett23/golem/issues/1616
- **P13**: `tett23/golem`, issue `#1698`、run `50173761375` job `154728369101`（`modules/golem-layout/test/PaginateInvariantsSpec.hs:862,867,872`）, https://github.com/tett23/golem/issues/1698
- **P14**: `tett23/golem`, issue `#1669`、run `50180016071` job `154750126283`（`.github/workflows/samples-nightly.yml:62,68`）, https://github.com/tett23/golem/issues/1669
- **P15**: `tett23/golem`, issue `#1620`、run `49954672740` job `153974803567`（`scripts/ci/actions-pins.sh:206-228`）, https://github.com/tett23/golem/issues/1620
- **P16**: `tett23/golem`, issue `#1619`、run `49954672740` job `153974803235`（`scripts/fetch-wasmtime.sh:23`）, https://github.com/tett23/golem/issues/1619
- **P17**: `tett23/golem`, issue `#1650`、run `49762664604` と `49951930166`（`docs/research/2026-12-03-watchdog-hang-haskell-threads.md`）, https://github.com/tett23/golem/issues/1650
