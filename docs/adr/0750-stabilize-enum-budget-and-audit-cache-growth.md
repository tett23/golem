# ADR 0750: 列挙予算計測の安定化、キャッシュ容量点検、test-skips の対象見直し、および PR CI 予算判断基準を定める

Status: superseded [{"part":"3 と I4 の対象のジョブ","by":["docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md"],"kind":"supplement","note":"`build-outputs` を含める"}]

## 文脈

`docs/budgets.md` に並ぶ 4 つの予算違反 issue（`#1518`、`#1576`、`#1651`、`#1721`）を調べた結果、製品や CI の実態改善だけでなく、計測手順と容量監視の歪みが見つかった（[2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)）。
具体的には、単一ランナー性能差による列挙予算の揺らぎ、`dist-` キャッシュの倍増による 10 GB 上限への接近、`test-skips.sh` が途中失敗した実行を選ぶことによる過小計上がある。

加えて、プルリクエストの CI の 300 秒予算（`#1518`）は、調査報告の P0（組版性能の最適化）、P1（[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)）、P2（[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md)）を適用しても、`changes`（32 秒）、`ci`（36.5 秒）、`wasm`（実処理推測約 265 秒）の合計が 300 秒を超える見込みがある。
そのため、予算値や `wasm` の実行頻度を感覚で変えず、適用後の実測に基づく判断基準をあらかじめ決める必要がある。

したがって、この ADR では、列挙計測の多ランナー化と共通化、Actions キャッシュの内訳可視化と `dist-` 増加点検、`test-skips.sh` の対象実行見直し、および PR CI 予算再評価の関門を定める。

## 調査した事項

`budget.yml` 実行 `50423803454`、`50201387140`、`enum.yml` 実行 5 件、およびライブの Actions キャッシュ API から次の事実を確認した（[2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)）。

- **列挙計測の揺らぎ（`#1576`）**: 同一コミット `0846717c1` でも `enum.yml` `50401680522`（Azure）の和は 19.48 秒であるのに対し、`budget.yml` `50423803454`（Azure）の和は 26.73 秒（37% 増）だった。
  前日の `budget.yml` `50201387140`（Azure）は 38.81 秒（最大範囲 9.28 秒）で、`budget-check` 全体時間も 233 秒から 334 秒（1.43 倍）へ延びていた。
  `docs/budgets.md:21-22` は 2 行それぞれで `for i in 1 2 3 4; do sh scripts/ci/enum-timings.sh` を呼ぶため、`budget.yml` は同一の 1 台上で計 8 回実行し、[root ADR 0286](0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) の「4 ジョブの中央値」と乖離している（`docs/budgets.md:27-28`）。
  なお、`50201387140` の範囲別内訳と VM の CPU 型番は、`budget-check` が出力を保存しないため未確認である。
- **Actions キャッシュの膨張（`#1651`）**: 調査時点（`2026-12-19T06:10Z`）のライブ API 集計は 7,056,936,269 バイト（37 件）であり、`refs/heads/main` が 5,066,711,361 バイト（33 件）、マージ直後の `refs/pull/1722/merge` が 1,990,224,908 バイト（4 件）だった。
  `main` の `dist-` キャッシュは [root ADR 0228](0228-keep-the-ci-caches-under-the-10-gb-limit.md) 時点比で約 2 倍（`dist-Linux-ARM64` 546 MB から 1078 MB、`dist-Linux-X64` 343 MB から 782 MB、`dist-wasm` 117 MB から 268 MB）になり、`scripts/ci/pr-caches.sh:36` の上限 9 GB に対する余裕は PR 約 2 本分（3.93 GB）しかない。
  `dist-Linux-ARM64` が倍増した具体的な中身は未確認である。
- **`test-skips.sh` の対象実行**: `scripts/ci/test-skips.sh:57` は `--status completed` のみを絞り込み条件とするため、x86 `tests-rest-b` が `peg-hs` の SSL timeout で途中失敗した `50397557693` を選び、76 件（緑の `50385666897` では 77 件）を報告した。
- **トークン分離**: `.github/workflows/budget.yml:30-168` は、`collect`（`actions: read` と `contents: read`）、`measure`（`contents: read` のみ）、`report`（`contents: read` と `issues: write`）の 3 ジョブ構成で [root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) の分離（`actions: read` を `collect` のみ、`issues: write` を `report` のみに限定）を守っている。

## 実装すること

### 1. `budget.yml` での `enum-timings.sh` の 4 ランナー並列化と結果共有

[root ADR 0286](0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) に合わせ、`budget.yml` の列挙計測を単一ランナー 8 回から 4 ランナー各 1 回へ変更する。

- `.github/workflows/budget.yml` に、トークンを持たない（`permissions: {contents: read}`）4 並列 matrix ジョブ `measure-enum`（`ubuntu-24.04`）を追加し、各ジョブがキャッシュ復元と `cabal build golem-layout-test` の後に `scripts/ci/enum-timings.sh` を 1 回だけ実行して、表とランナー環境メタデータ（`ImageOS`、`nproc`）をアーティファクトへ保存する。
- `measure` ジョブは `measure-enum` の 4 表をダウンロードし、`sh scripts/ci/enum-timings.sh --median` を 1 回だけ実行して、範囲別の中央値表を `budget-results` アーティファクトと `$GITHUB_STEP_SUMMARY` に記録し、同じ集計ファイルを `GOLEM_ENUM_MEDIAN_FILE` として `bin/budget-check` に渡す。
- `scripts/ci/enum-timings.sh` に `--max-area` と `--sum` を追加し、`GOLEM_ENUM_MEDIAN_FILE` が指定されたときは `cabal` やテストを実行せずに該当する単一の数値を標準出力の最後の行へ出すようにする。
- `docs/budgets.md:21-22` の計測コマンドを、`sh scripts/ci/enum-timings.sh --max-area` と `sh scripts/ci/enum-timings.sh --sum` へ簡略化し、重複した 4 回ループの awk ワンライナーを解消する。

`GOLEM_ENUM_MEDIAN_FILE` が未設定の手元実行では、指定されたワークフローに対して従来どおり `enum-timings.sh` を実行して同じ形式の表と数値を出す。

### 2. キャッシュ内訳の可視化と `dist-*` 容量点検

`scripts/ci/pr-caches.sh:36` の 9 GB 上限を維持しつつ、容量膨張と PR マージ直後の削除ラグを切り分けられるようにする。

- `scripts/ci/cache-breakdown.sh` を追加し、`repos/$GH_REPO/actions/caches?per_page=100` の応答 JSON を `refs/heads/main` とそれ以外の ref、およびキー接頭辞（`dist-`、`ghc-wasm-`、`cabal-store-`、`downloads-` など）別に集計した表を出力する。
- `.github/workflows/budget.yml` の `collect` ジョブでキャッシュ一覧 JSON を取得して `cache-breakdown.sh` を実行し、集計結果を `$GITHUB_STEP_SUMMARY` と `budget-inputs` に保存する。
  あわせて `refs/heads/main` の合計が 5.5 GB を超えた場合、または `ghc-wasm-` のキーが複数存在した場合に、警告行を出力する。
- `dist-Linux-ARM64`、`dist-Linux-X64`、`dist-wasm` の増加要因（不要なビルド生成物や依存増）を調査し、結果を `docs/research/` または `docs/audits/` に記録する。
  削減可能な不要物が見つかった場合のみ、別 ADR で `dist-newstyle` 保存対象を絞る。

### 3. `scripts/ci/test-skips.sh` の対象実行見直し

`scripts/ci/test-skips.sh:57` の実行選択条件を見直し、途中失敗によるスキップ件数の過小計上を防ぐ。

- `build` を省いていない完了済み `main` の `ci.yml` 実行のうち、対象ジョブ（`build (` で始まる非スキップジョブ、`scripts-linux`、`scripts-macos`）のいずれかが `failure` または `cancelled` で終了した実行は除外し、最新の全対象ジョブ成功実行を選ぶ。
- 最新の成功実行より新しい実行を除外した場合は、除外した run ID を標準エラー出力に記して、鮮度の遅れを可視化する。
- 直近 50 実行に対象条件を満たす実行が存在しない場合は、非ゼロで終了する。

本 ADR 採択時には、[root ADR 0735](0735-budget-zero-test-skips.md) のステータス行に、この実行選択条件の `supplement` を追記する。

### 4. PR CI 300 秒予算の見直し判断基準（調査報告の案 A7 ゲート）

本 ADR では `docs/budgets.md` の 300 秒予算を変更しない。
P0（組版性能の最適化）、[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)、[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) のすべてが `main` にマージされた後に、予算見直し判断 ADR（調査報告の案 A7）の起案要否を次の基準で決める。

- `build` を省かなかった直近 20 回の `ci.yml` 実行について、`scripts/ci/ci-critical-path.sh` で中央値と臨界経路の内訳（`build`、`wasm`、`scripts-macos`、`visual`、`verapdf`、`editors-lsp`）を記録する。
- 中央値が 300 秒以下であれば、現行予算を維持する。
- 中央値が 300 秒を超える場合は、実測値を根拠として見直し判断 ADR を起案し、（案 a）`wasm` の毎晩実行化などによる 300 秒維持（[root ADR 0219](0219-frequency-of-the-wasm-job-and-its-uncached-runs.md) 改定）か、（案 b）持続可能な上限（`ceil(中央値 / 60) * 60` 秒など）への予算値改定（[root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md) 改定）かの決定をメンテナーに求める。

## CLI の呼び出しとヘルプ

`scripts/ci/enum-timings.sh` に追加する呼び出し構文と `scripts/ci/cache-breakdown.sh` の呼び出し構文は次のとおりである。

```sh
GOLEM_ENUM_MEDIAN_FILE="$RUNNER_TEMP/budget-inputs/enum-median.md" sh scripts/ci/enum-timings.sh --max-area
GOLEM_ENUM_MEDIAN_FILE="$RUNNER_TEMP/budget-inputs/enum-median.md" sh scripts/ci/enum-timings.sh --sum
sh scripts/ci/enum-timings.sh --help
sh scripts/ci/cache-breakdown.sh < caches.json
sh scripts/ci/cache-breakdown.sh --help
```

`--help` 指定時の標準出力は次の文面とし、終了コード 0 で終わる。

```text
usage: enum-timings.sh [--list] [WORKFLOW] | --median TABLE... | --max-area | --sum | --help
```

```text
usage: cache-breakdown.sh [--help] < caches.json
```

## 実装しないこと

- 本 ADR での PR CI 時間予算（300 秒）および列挙予算（10 秒、30 秒）の数値変更。
- `scripts/ci/pr-caches.sh:36` の 9 GB しきい値の変更、または `refs/heads/main` のキャッシュ自動削除。
- `budget.yml` のトークン分離モデル（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)）や `dotfiles/bin/budget-check` の変更。
- `docs/budgets.md` 単独での予算数値変更（必ず ADR と同時に変更する）。

## 不変条件

- `I1`: `.github/workflows/budget.yml` の `measure-enum` は 4 並列ジョブで各 1 回 `enum-timings.sh` を実行し、`measure` は 4 表が揃ったときだけ `enum-timings.sh --median` の結果を `budget-results` と step summary に出力する。
- `I2`: `GOLEM_ENUM_MEDIAN_FILE` を指定して `enum-timings.sh --max-area` または `--sum` を実行したとき、`cabal` を呼ばずに該当する非負の小数 1 行を標準出力の最後に書き出し、欠損または不正形式では非ゼロ終了する。
- `I3`: `scripts/ci/cache-breakdown.sh` の出力における ref 別合計の総和および接頭辞別合計の総和は、いずれも入力 JSON の全キャッシュ要素の `size_in_bytes` 総和と等しい。
- `I4`: `scripts/ci/test-skips.sh` は、対象ジョブのいずれかが `failure` または `cancelled` で終了した実行をスキップし、より新しい除外実行がある場合はその run ID を標準エラー出力に記す。
- `I5`: `.github/workflows/budget.yml` の `measure-enum` と `measure` は `permissions: {contents: read}` のみを持ち、`collect` のみが `actions: read`、`report` のみが `issues: write` を持つ。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `measure-enum` の 4 表（領域一覧一致） | 中央値表が `budget-results` と step summary に出力される | `I1` |
| `GOLEM_ENUM_MEDIAN_FILE` に正常な `--median` 表を指定し `--max-area` / `--sum` | `cabal` を呼ばずに最大の範囲中央値 / 和の中央値を 1 行出力し終了コード 0 | `I2` |
| `GOLEM_ENUM_MEDIAN_FILE` が存在しないか `和` 行を欠く | `cabal` を呼ばずに非ゼロ終了する | `I2` |
| 空のキャッシュ一覧 `{"actions_caches": []}` | 合計 0 バイトの表を出力し終了コード 0 | `I3` |
| `main` 3 件と `refs/pull/1/merge` 2 件のキャッシュ一覧 | ref 別合計の和と接頭辞別合計の和がともに 5 件の `size_in_bytes` 総和と一致する | `I3` |
| 最新完了 `ci.yml` の対象ジョブが `failure` で、2 番目が全成功 | 2 番目の実行から件数を算出し、1 番目の run ID を標準エラー出力に記す | `I4` |
| 更新後の `.github/workflows/budget.yml` | トークン分離検査（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) I4）を通る | `I5` |

## 受けいれ条件

- `A1`: `budget.yml` で `measure-enum` 4 並列実行と `GOLEM_ENUM_MEDIAN_FILE` 共有が稼働し、`docs/budgets.md` の列挙 2 行が `bin/budget-check --dry-run` を通る。
- `A2`: `budget.yml` の `collect` で `cache-breakdown.sh` の出力が生成され、`dist-Linux-ARM64`、`dist-Linux-X64`、`dist-wasm` の増加要因の調査記録が `docs/research/` または `docs/audits/` に追加される。
- `A3`: `I1` から `I5` の単体テストおよびワークフロー構造検査がすべて通る。
- `A4`: P0（組版性能の最適化）、[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)、[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) のマージ後に直近 20 回 `ci.yml` 実行の `ci-critical-path.sh` を再計測し、300 秒維持または見直し判断 ADR 起案の判断記録が残る。

## テスト設計

- `scripts/ci/test.sh` に次のテストを追加する。
  - `root ADR 0750 I1: budget.yml runs measure-enum in 4 parallel jobs and aggregates via --median`
  - `root ADR 0750 I2: enum-timings.sh --max-area and --sum read GOLEM_ENUM_MEDIAN_FILE without cabal and fail on invalid input`
  - `root ADR 0750 I3: cache-breakdown.sh sums by ref and prefix to match total size_in_bytes`
  - `root ADR 0750 I4: test-skips.sh skips runs with failed or cancelled target jobs and logs skipped run IDs`
  - `root ADR 0750 I5: budget.yml preserves token separation across collect, measure-enum, measure, and report`
- `A1` と `A2` の実稼働確認は実装 PR マージ後に `budget.yml` を `workflow_dispatch` で実行して確かめ、`A4` は P0 から P2 完了後の計測ログで確かめる。

## トレードオフ

- `measure-enum` を 4 並列ランナーに分けると、Actions のランナー起動とキャッシュ復元の回数が 1 回から 4 回へ増える。
  しかし、単一 VM の CPU 性能差による誤違反（`38.81s` など）を抑え、[root ADR 0286](0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) の本来の基準へ戻る効果が大きい。
- `test-skips.sh` が途中失敗の実行を除外すると、`main` が連続で失敗している間は古い成功実行の件数を参照することになる。
  ただし、途中終了による過小計上を予算値として報告する方が誤解を招くため、除外した run ID を標準エラー出力に示すことで鮮度低下を補う。
- 予算見直し判断 ADR（調査報告の案 A7）の起案を P0 から P2 の完了後に遅らせることで、一時的には `#1518` のオープン状態が続く。
  一方で、不要な予算緩和や性急な `wasm` 夜間実行化を避け、改善後の実測値で判断できる。

## 参考文献

- [2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)
- [root ADR 0219](0219-frequency-of-the-wasm-job-and-its-uncached-runs.md)
- [root ADR 0228](0228-keep-the-ci-caches-under-the-10-gb-limit.md)
- [root ADR 0286](0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md)
- [root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)
- [root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)
- [root ADR 0735](0735-budget-zero-test-skips.md)
- [root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)
- [root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md)
