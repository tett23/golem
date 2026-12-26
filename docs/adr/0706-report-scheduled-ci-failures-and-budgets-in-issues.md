# ADR 0706: 定期の CI の失敗と予算の違反を issue に記録し、CI で確かめる受けいれ条件を待たずに採択する

Status: superseded [{"part":"不変条件 I4 の書き込みジョブの集合","by":["docs/adr/0824-run-typesetting-comparison-benchmarks-in-ci.md"],"kind":"supplement"}]

## 文脈

2026-12-14 に、指示者は、CI やベンチマークで確かめる受けいれ条件を待たずに ADR を採択し、条件を満たさなかったら issue を自動で立てると決めた。
リポジトリを横断する決まりは [dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) が定める。
数の条件は、予算の一覧 (`docs/budgets.md`) の行にして、`bin/budget-check` が `budget-violation` の issue で追う。
成否の条件は、定期のワークフローの完了ごとに動く報告のワークフローが、dotfiles の `bin/report-ci-failure --run` で `ci-failure` の issue にする。

Golem では、二つの root ADR が、CI の結果だけを待って `accepted-pending` のまま残っている。
[root ADR 0705](0705-lift-the-suite-stop-of-the-debug-rts-nightly.md) は夜間の debug RTS のスイートが通ることを、[root ADR 0536](0536-shorten-the-rest-b-ci-critical-path.md) は PR の CI の時間の中央値が 300 秒以下になることを待つ。
[root ADR 0485](0485-run-the-pagination-proof-at-night.md) も夜間の実行を待つが、残る A1 は実行の時間を集めて書く記録の作業である。

ところが、Golem の定期のワークフローは、どれも失敗を issue にしない。
予算の一覧も、CI で確かめていない。
[root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md) は、`bin/budget-check` を CI で動かすジョブを「実装しないこと」に置き、どのイベントで動かすかを別の ADR に任せた。
この ADR が、その別の ADR である。

## 調査した事項

### 定期のワークフロー

`origin/main` (6a432b0b7) で `schedule` を持つワークフローは 11 個ある。
どれもワークフロー全体の権限は `contents: read` で、`issues: write` も `gh issue` も無い (`git grep -E 'issues: write|gh issue' origin/main -- .github scripts` が空)。

| ファイル | 名前 | cron |
| --- | --- | --- |
| `advisories.yml` | `Advisories` | `41 21 * * *` |
| `browser.yml` | `Browser` | `17 20 * * *` |
| `debug-rts-nightly.yml` | `Debug RTS nightly` | `41 20 * * *` |
| `enum.yml` | `Enum` | `47 18 * * *` |
| `models-nightly.yml` | `Models nightly` | `53 19 * * *` |
| `models.yml` | `Models` | `23 4 * * 1` |
| `pagination-proof.yml` | `Pagination proof` | `47 18 * * *` |
| `parser-fmt-proofs.yml` | `Parser and formatter proofs` | `17 18 * * *` |
| `race.yml` | `Race` | `17 18 * * *` |
| `wasm-tests.yml` | `wasm tests` | `47 19 * * *` |
| `windows.yml` | `Windows` | `41 17 * * *` |

`models.yml` と `windows.yml` は、`push` と `pull_request` でも動く。
`debug-rts-nightly.yml` などは、前の実行から `main` が変わっていない日にはジョブを省く (`debug-rts-nightly.yml` の 65 行の `race-needed.sh`)。
`enum.yml` の列挙の予算は、`scripts/ci/enum-budget.sh judge` がジョブを落として知らせる (`enum-budget.sh` の 57〜59 行、`enum.yml` の 238〜243 行)。

### 予算の一覧

予算の一覧の「計測のコマンドで確かめる予算」の表は 4 行である。

| 名前 | 計測のコマンド | 計測に要るもの |
| --- | --- | --- |
| 列挙の範囲ごとの時間 | `cabal build -v0 golem-layout-test && ...enum-timings.sh...` | Golem のビルド |
| 列挙の範囲の和の時間 | 同上 | Golem のビルド |
| Actions のキャッシュの合計 | `gh api repos/tett23/golem/actions/cache/usage --jq '.active_caches_size_in_bytes'` | `actions: read` のトークン |
| プルリクエストの CI の時間 | `sh scripts/ci/ci-critical-path.sh` | `actions: read` のトークン (`gh` で直近の実行を読む) |

`scripts/ci/ci-critical-path.sh` は、`gh` で実行を読む形のほかに、ジョブの API の応答 (`JOBS.json`) のファイルを引数に取る形を持つ (`ci-critical-path.sh` の 6〜7 行、24〜27 行)。
`origin/main` で `sh scripts/ci/ci-critical-path.sh` を動かすと、最後の行は 486.5 だった。
ただし、直近の 20 回には [root ADR 0536](0536-shorten-the-rest-b-ci-critical-path.md) の変更の前の実行が含まれる。

### 残る受けいれ条件

- [root ADR 0485](0485-run-the-pagination-proof-at-night.md) A1: マージの後の夜間の実行 5 回の時間を、実行の記録から集めて、ロードマップに書く (92 行)。A2: マージの後に `workflow_dispatch` を一度動かし、`check.sh` が終了コード 0 で終わる (93 行)。95 行は、A1 と A2 を確かめた後に `accepted` にすると書く。
- [root ADR 0536](0536-shorten-the-rest-b-ci-critical-path.md) A1: 変更の後に、`build` を省かなかった PR の CI の直近 20 回の中央値が 300 秒以下になる (42 行)。予算の一覧の「プルリクエストの CI の時間」と同じ指標である。
- [root ADR 0705](0705-lift-the-suite-stop-of-the-debug-rts-nightly.md) A1: マージの後の `debug-rts-nightly.yml` の実行で、x86_64 と aarch64 の両方の脚が、打ち切りで落ちずに通る (55 行)。マージの後の実行は、まだ無い。

## 実装すること

### 定期の CI の報告

`.github/workflows/ci-failure.yml` を足す。
このワークフローは、`on.workflow_run` で、上の表の 11 個の名前と、下の `budget.yml` の名前 `Budget` の `completed` を受ける。
ジョブ `report` は一つで、次の式が真のときだけ動く。

```yaml
if: >-
  ${{ (github.event.workflow_run.event == 'schedule' || github.event.workflow_run.event == 'workflow_dispatch')
      && github.event.workflow_run.head_branch == 'main'
      && github.event.workflow_run.conclusion != 'cancelled' }}
```

この式により、`models.yml` と `windows.yml` の `push` と `pull_request` の実行は報告しない。
ジョブの権限は `actions: read`、`contents: read`、`issues: write` だけとし、`timeout-minutes` は 5 とする。
ジョブは、dotfiles を固定したコミットで `.ci-tools` にチェックアウトし (`persist-credentials: false`)、`GH_TOKEN` と `GH_REPO` を渡して `sh .ci-tools/bin/report-ci-failure --run <実行の番号> scheduled` を動かす。
Golem のリポジトリはチェックアウトせず、ビルド、テスト、`cabal` は動かさない。
固定する dotfiles のコミットは、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) の `bin/report-ci-failure` を含む最初のコミット以降とする。

失敗したジョブは、`定期の CI の失敗: <ファイル名>/<ジョブの名前>` の `ci-failure` の issue になる。
たとえば、[root ADR 0705](0705-lift-the-suite-stop-of-the-debug-rts-nightly.md) の x86_64 の脚が落ちれば、`定期の CI の失敗: debug-rts-nightly.yml/suites (ubuntu-24.04)` になる。
省いたジョブの結論は `skipped` なので、issue にならない。

### 予算の確かめ

`.github/workflows/budget.yml` (名前 `Budget`) を足し、予算の一覧を毎日一回の `schedule` と `workflow_dispatch` で確かめる。
ジョブは三つに分け、[dotfiles ADR 0132](https://github.com/tett23/dotfiles/blob/master/docs/adr/0132-budget-check-separate-measure-and-report.md) のとおり、書き込みのトークンを計測のジョブに置かない。

1. `collect`: 権限は `actions: read` と `contents: read`。Golem をチェックアウトし (`persist-credentials: false`)、`gh` で、直近の PR の `ci.yml` の実行のジョブの応答と、キャッシュの使用量の応答をファイルに書き、アーティファクトに上げる。ビルドとテストは動かさない。
2. `measure`: 権限は `contents: read` だけで、トークンを渡さない。`enum.yml` と同じキャッシュで Golem のビルドを用意し、`collect` のアーティファクトを置いて、`sh .ci-tools/bin/budget-check --measure-to <結果のファイル>` を動かす。
3. `report`: 権限は `contents: read` と `issues: write` だけ。`sh .ci-tools/bin/budget-check --report-from <結果のファイル>` を動かす。

`measure` と `report` のジョブは、dotfiles を固定したコミットで `.ci-tools` にチェックアウトする (`persist-credentials: false`)。
`measure` のジョブはトークンを持たないので、`gh` で読む二つの予算を、ファイルから読めるようにする。
「Actions のキャッシュの合計」の行は計測のコマンドを変え、「プルリクエストの CI の時間」の行はコマンドを変えずにスクリプトが環境変数で切り替える。

- `scripts/ci/ci-critical-path.sh` に `--collect DIR` を足す。これは、今の `gh` で読む形と同じ実行を選び、各実行のジョブの応答を `DIR/<実行の番号>.json` に書く。計測はしない。
- `scripts/ci/ci-critical-path.sh` は、環境変数 `GOLEM_CI_JOBS_DIR` が空でないとき、ファイルを引数に取らない呼び出しでも `gh` を呼ばず、`$GOLEM_CI_JOBS_DIR/*.json` を引数に取った形と同じに動く。
- `scripts/ci/cache-usage.sh` を足す。環境変数 `GOLEM_CACHE_USAGE` が空でなければ、そのファイルの `.active_caches_size_in_bytes` を、空なら今の `gh api` の値を出す。
- 予算の一覧の「Actions のキャッシュの合計」の行の計測のコマンドを `sh scripts/ci/cache-usage.sh` に変える。「プルリクエストの CI の時間」の行は、コマンドを変えない。

手元で計測のコマンドを動かすときは、環境変数を置かないので、今のとおり `gh` で読む。

### 受けいれ条件の扱い

二つの root ADR は、この ADR の実装と同じ PR で `accepted` に変える。

- [root ADR 0705](0705-lift-the-suite-stop-of-the-debug-rts-nightly.md): A1 は `ci-failure.yml` が見張る。
- [root ADR 0536](0536-shorten-the-rest-b-ci-critical-path.md): A1 は、予算の一覧の「プルリクエストの CI の時間」の行と `budget.yml` に任せる。今の値は条件を満たしていないので、実装をマージした後に、エージェントが `budget.yml` を `workflow_dispatch` で動かし、`bin/budget-check` に issue を立てさせる。

[root ADR 0485](0485-run-the-pagination-proof-at-night.md) は、`accepted-pending` のまま残す。
A1 は記録の作業で、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) の自動で確かめる条件ではないからである。
夜間の実行が通らなかったときは、`ci-failure.yml` が `定期の CI の失敗: pagination-proof.yml/check` の issue にする。
夜間の実行が 5 回通ったら、エージェントが時間を集めて A1 のとおりに書き、`accepted` にする。

### 仕様書

仕様書の「CI の時間」の節に、`budget.yml` と予算の確かめを足す。
ページ分割の証明 (585 行) と debug RTS (943〜947 行) の段落の近くに、失敗が `ci-failure` の issue になることを書く。
どれにも、この ADR と [dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) へのリンクを付ける。

## 実装しないこと

- 定期のワークフローに、書き込みの権限や報告の段を足すこと。
- 通常 CI (`ci.yml`) の失敗を issue にすること。PR で見えるためである。
- `enum.yml` の列挙の予算の判定 (ジョブを落とす形) を変えること。落ちたジョブは `ci-failure.yml` が issue にする。
- 予算の値を変えること。
- issue を自動で閉じること。

## 不変条件

- I1: `ci-failure.yml` の `on.workflow_run.workflows` の集合は、`.github/workflows/` の中で `on.schedule` を持つワークフローの `name` の集合に等しい。
- I2: `ci-failure.yml` の唯一のジョブの `permissions` は `{actions: read, contents: read, issues: write}` に等しく、`if` は「定期の CI の報告」の式に等しい。
- I3: `ci-failure.yml` のジョブと、`budget.yml` の `measure` と `report` のジョブの dotfiles のチェックアウトは `tett23/dotfiles` を 40 桁のコミットで固定した一つだけで、`persist-credentials` は `false` である。`ci-failure.yml` と `budget.yml` の `report` は、dotfiles のほかをチェックアウトせず、`run` に `cabal` が無い。
- I4: `.github/workflows/` の中で `issues: write` を持つジョブの集合は、`{ci-failure.yml の report, budget.yml の report}` に等しい。`budget.yml` の `measure` は `permissions` が `{contents: read}` に等しく、`env` と `run` に `GH_TOKEN` と `github.token` が無い。
- I5: `GOLEM_CI_JOBS_DIR` を置いた `ci-critical-path.sh` の出力は、同じファイルを引数に渡した `ci-critical-path.sh` の出力に等しく、`gh` を呼ばない。
- I6: `--collect DIR` は、`gh` で読む形が数える実行と同じ実行の番号のファイルを、`DIR` に書く。
- I7: `GOLEM_CACHE_USAGE` を置いた `cache-usage.sh` は、`gh` を呼ばず、そのファイルの `.active_caches_size_in_bytes` を最後の行に出す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 実装の後の `.github/workflows/` | 見張る集合が上の表の 11 個と `Budget` | I1 |
| `schedule` を持つワークフローを一つ足し、`ci-failure.yml` を変えない | テストが落ちる | I1 |
| `ci-failure.yml` のジョブの権限に `contents: write` を足す | テストが落ちる | I2 |
| `if` から `head_branch` の条件を消す | テストが落ちる | I2 |
| dotfiles の `ref` を `master` にする | テストが落ちる | I3 |
| `budget.yml` の `measure` に `GH_TOKEN` を渡す | テストが落ちる | I4 |
| `GOLEM_CI_JOBS_DIR` に、今のテストの `JOBS.json` を 20 個置く | 引数で渡したときと同じ中央値 | I5 |
| `GOLEM_CI_JOBS_DIR` に、ファイルが 0 個 | 引数の形で 0 個を渡したときと同じ終了コード | I5 |
| 偽の `gh` が 25 回の実行を返し、うち 5 回が文書だけ | `DIR` に 20 個のファイル | I6 |
| `GOLEM_CACHE_USAGE` に `{"active_caches_size_in_bytes": 0}` | 最後の行が `0` | I7 |
| `GOLEM_CACHE_USAGE` に `{"active_caches_size_in_bytes": 9999999999}` | 最後の行が `9999999999` | I7 |

## 受けいれ条件

- A1: I1〜I7 のテストが、PR の CI で通る。
- A2: 実装をマージした後に、`pagination-proof.yml` を `workflow_dispatch` で一度動かし、`ci-failure.yml` の実行が終了コード 0 で終わる。
- A3: 実装をマージした後に、`budget.yml` を `workflow_dispatch` で一度動かし、`report` のジョブが終了コード 0 で終わる。

A2 と A3 は、この ADR が決める扱いにより、採択を待たせない。

## テスト設計

- I1〜I4: `scripts/ci/test-ci-failure-workflow.sh` で、`yq` (mikefarah 版) で `.github/workflows/*.yml` を読み、上の性質を確かめる。境界の表の「テストが落ちる」の行は、一時ディレクトリに写したワークフローを書き換えて確かめる。GitHub の Ubuntu ランナーに `yq` があるかは確かめていないので、無ければ実装で入れる段を足す。
- I5 と I6: `ci-critical-path.sh` の今のテストに、`GOLEM_CI_JOBS_DIR` と `--collect` の場合を足す。`PATH` の先頭に、呼ばれたら落ちる `gh` (I5) か、決めた応答を返す `gh` (I6) を置く。
- I7: `scripts/ci/test-cache-usage.sh` で、`PATH` の先頭に呼ばれたら落ちる `gh` を置いて確かめる。
- テストの名前は `root ADR 0706 I1: ...` の形にする。
- A1: 上のテストを、PR の CI の、今の `scripts/ci` のテストを動かすジョブから動かす。
- A2 と A3: エージェントが `gh workflow run` と `gh run list` で確かめ、実行の番号を実装の PR に書く。

## トレードオフ

- 列挙の予算の違反には、issue が二つ立つ。`enum.yml` の判定がジョブを落とすと `ci-failure.yml` が `定期の CI の失敗: enum.yml/...` を、`budget.yml` が予算の一覧の列挙の行の `予算違反: ...` を立てるためである。二つの issue は同じ違反を指すが、前者は CI の x86-64 の 4 つのジョブの判定、後者は一台で 4 回測った値で、測り方が違う。どちらかに寄せることは、この ADR では決めない。
- `budget.yml` の `measure` は、列挙の予算のために Golem をビルドする。`enum.yml` と同じキャッシュを使っても、毎日一回のビルドの時間が増える。列挙の予算は `enum.yml` もジョブを落として見張るので、二重に見張ることになる。代わりに、予算の一覧のどの行も、同じ仕組みで issue になる。
- `collect` のジョブは、`actions: read` のトークンで Golem のスクリプト (`ci-critical-path.sh --collect`) を動かす。侵された依存のコードは動かないが、Golem のスクリプトを変える PR が `main` に入れば、そのスクリプトは読み出しのトークンを使える。書き込みのトークンは無いので、できるのは公開のリポジトリの Actions の情報を読むことだけである。
- `workflow_run` は、既定のブランチにあるワークフローの定義で動く。そのため、`ci-failure.yml` を変える PR は、マージするまで報告のワークフローを試せない。
- [root ADR 0485](0485-run-the-pagination-proof-at-night.md) の夜間の実行は、12-03〜12-13 の `schedule` の 10 回が失敗し、12-14 に通った (2026-12-14 に `gh run list --workflow pagination-proof.yml --limit 15` で読んだ)。この ADR を実装した後に失敗が続けば、最初の失敗で issue が立ち、後の失敗はその issue へのコメントになる。

## 参考文献

- [dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)
- [dotfiles ADR 0132](https://github.com/tett23/dotfiles/blob/master/docs/adr/0132-budget-check-separate-measure-and-report.md)
- [tett23/ktav ADR 0068](https://github.com/tett23/ktav/blob/b7291c462fc0ff33f37f1adf91bf8407c784d40a/docs/adr/0068-accept-ci-checked-conditions-and-report-failures-in-issues.md)
- [root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)
- [GitHub Docs: Events that trigger workflows (workflow_run)](https://docs.github.com/en/actions/writing-workflows/choosing-when-your-workflow-runs/events-that-trigger-workflows#workflow_run)
