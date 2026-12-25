# ADR 0735: テストのスキップを 0 件の予算にする

Status: superseded [{"part":"test-skips.sh の対象実行選択","by":["docs/adr/0750-stabilize-enum-budget-and-audit-cache-growth.md"],"kind":"supplement","note":"failure または cancelled の対象ジョブを含む実行を除外し、除外した run ID を stderr に出す"},{"part":"skip を数えるジョブ","by":["docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md"],"kind":"supplement","note":"`build-outputs` を含める"}]

## 文脈

テストのスキップは、検査が実際には動いていない状態を成功として通してしまう（[root ADR 0058](0058-run-skipped-checks-in-ci.md)、[root ADR 0074](0074-test-switches-by-environment-variables.md)、[root ADR 0077](0077-shell-test-assertions-that-pass-vacuously.md)）。
これまで個別に `GOLEM_REQUIRE_EXTERNAL_TOOLS=1` や `GOLEM_PD_BOOKS=1` を CI へ導入してきたが、スキップの総数を継続して監視する予算は置いていない。

そのため、メンテナーの指示により、テストのスキップ 0 件を `docs/budgets.md` の予算に追加し、残っているスキップを可視化して減らせるようにする。

## 調査した事項

`origin/main` の `1192f0e5c` 時点で完了している直近の `ci.yml`（run `50163133636`、コミット `8841078cf`）の各ジョブログを確認したところ、合計 77 件のスキップが出ている。

1. `build` ジョブ群（`build (ubuntu-24.04, tests-rest-b)`（`154691522150`）および `build (ubuntu-24.04-arm, tests-rest-b)`（`154691522170`））: `GOLEM_REQUIRE_LOCALES=1` が付いておらず日本語ロケールが無いため、それぞれ `1 tests skipped: no Japanese locale is installed` が出ている（計 2 件）。他の `build` ジョブではスキップが出ていない。
2. `scripts-linux` ジョブ（`154691521472`）: `scripts/ci/test.sh` で `SKIP 3 safari-versions: plutil is of macOS` が出ており、末尾の集計は `1672 tests, 0 failures, 3 skipped`（3 件）である。同じジョブの他のスクリプトテストおよび `release-scripts` ジョブではスキップが出ていない。
3. `scripts-macos` ジョブ（`154691521617`）: `scripts/ci/test.sh` で `1607 tests, 0 failures, 70 skipped`（`suite-timeout` 23、`apt-install` 16、`pdf-fonts.sh` 4、`pdf-text.sh` 5、`legacy-eh` 7、`run-tests` 5、`fetch-chromium.sh` 2、`fetch-deno.sh` 2、`fetch-chromium, fetch-deno` 6）が出ている。加えて、同じジョブ内の `scripts/release/test.sh` で `skip: Claude Code 2.1.322 is not installed; claude --help is not checked` と `SKIP build-linux: the check of the bootstrap script of ghcup in Alpine (no Docker)` の 2 件が出ている（`scripts/release/test.sh` は末尾に `skipped` の集計を出さない）。

一方、`wasm-tests.yml` の wasm32 上の `SKIP` は、WASI 環境で外部ツールを起動できない制約によるものであり、すでに `scripts/wasm/check-skips.sh` でネイティブ実行との整合を検査している（[root ADR 0293](0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)）。

## 実装すること

### 1. 予算の一覧への追加

`docs/budgets.md` の「計測のコマンドで確かめる予算」の表に次の行を追加する（`docs/budgets.md` 上では ADR 列のリンク先を `adr/0735-budget-zero-test-skips.md` とする）。

| 名前 | 指標と単位 | 比較 | 値 | 計測のコマンド | ADR |
| --- | --- | --- | --- | --- | --- |
| テストの skip | `build` を省かなかった直近の完了済み `ci.yml`（`main`）における `build` ジョブ群、`scripts-linux`、および `scripts-macos` のテストスキップ件数の合計 | `<=` | 0 | `sh scripts/ci/test-skips.sh` | [root ADR 0735](0735-budget-zero-test-skips.md) A1 |

あわせて、`docs/budgets.md` のトークン分離を説明する段落（`GOLEM_CACHE_USAGE` と `GOLEM_CI_JOBS_DIR` の記述）に `GOLEM_CI_SKIPS_FILE` を追記する。
なお、現状では上記のとおり 0 件を超えているため、予算追加後に `budget.yml` が `budget-violation` issue を作成し、以後はその issue で解消を追う（[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。

### 2. 計測スクリプト `scripts/ci/test-skips.sh`

`scripts/ci/test-skips.sh` を追加する。
このスクリプトは、引数なしで実行するとスキップ件数の合計を標準出力の最後の行に非負整数として 1 行で出力し、`--collect <FILE>` で実行すると同じ値を 1 行の非負整数として `<FILE>` へ書き出す。

環境変数 `GOLEM_CI_SKIPS_FILE` に空でないパスが指定されている場合（引数なし実行時）、`scripts/ci/test-skips.sh` は `gh` やネットワークを呼ばずにそのファイルの末尾行にある非負整数を読み取って出力する。
`GOLEM_CI_SKIPS_FILE` が未設定または空のときは、`gh`（および `scripts/ci/github-api-read.sh`）で `GH_REPO`（既定値 `tett23/golem`）の `main` ブランチで完了した直近の `ci.yml` 実行（`status == "completed"` かつ `build` ジョブ群のすべてが `skipped` ではない最新 1 件）を取得する。

取得した実行から、`build` ジョブ群（ジョブ名が `build (` で始まるジョブ）、`scripts-linux`、および `scripts-macos` のログを取得し、次の規則でスキップ件数を合算する。

- `build` ジョブ群: `<N> tests skipped:` で始まる行の `<N>` をすべて合算する（`Golem.TestSupport.Skipped` の出力形式）。
- `scripts-linux` ジョブと `scripts-macos` ジョブ: ログ内の各スクリプト実行出力単位（`==> <script>: ...` の区間、または単一スクリプトのログ）ごとに、`<total> tests, <failures> failures, <N> skipped` の行があればその `<N>` だけを加算し、集計行が存在しないスクリプト出力に限り `skip: ` または `SKIP ` で始まる行を 1 行につき 1 件として加算する。

### 3. `budget.yml` の拡張

[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) のトークン分離（[dotfiles ADR 0132](https://github.com/tett23/dotfiles/blob/master/docs/adr/0132-budget-check-separate-measure-and-report.md)）を保ったまま、`.github/workflows/budget.yml` にスキップ件数の受け渡しを足す。
`collect` ジョブ（`actions: read` トークンあり）では `sh scripts/ci/test-skips.sh --collect "$RUNNER_TEMP/budget-inputs/ci-skips.txt"` を実行し、`budget-inputs` アーティファクトに含める。
`measure` ジョブ（トークンなし、`permissions: {contents: read}`）では `export GOLEM_CI_SKIPS_FILE="$RUNNER_TEMP/budget-inputs/ci-skips.txt"` を設定して `bin/budget-check` を実行する。

## CLI の呼び出しとヘルプ

`scripts/ci/test-skips.sh` の呼び出し構文と実行例は次のとおりである。

```sh
sh scripts/ci/test-skips.sh
sh scripts/ci/test-skips.sh --collect "$RUNNER_TEMP/budget-inputs/ci-skips.txt"
GOLEM_CI_SKIPS_FILE="$RUNNER_TEMP/budget-inputs/ci-skips.txt" sh scripts/ci/test-skips.sh
sh scripts/ci/test-skips.sh --help
```

`--help` を指定したときは標準出力に次の文面を出して終了コード 0 で終わる。

```text
usage: test-skips.sh [--collect FILE] [--help]
```

## 実装しないこと

- 既存のスキップ箇所（`tests-rest-b` への日本語ロケール導入、および `scripts-linux` と `scripts-macos` の OS 固有チェック分離）をこの ADR の実装と同一 PR で解消すること（予算違反 issue を起点に段階的に解消する）。
- `wasm-tests.yml` の wasm32 上の `SKIP` をこの予算の件数に含めること（WASI 非対応ツールの扱いは `scripts/wasm/check-skips.sh` に委ねる）。
- PR の CI をスキップ 1 件以上で即座に失敗させること（まずは予算計測で可視化し、0 件達成後に強制ジョブへの昇格を別 ADR で検討する）。

## 不変条件

- `I1`: `scripts/ci/test-skips.sh` は、`build` ジョブ群の `<N> tests skipped:`、スクリプトテストの集計行 `<N> skipped`、および集計行を持たないスクリプト出力の `skip: ` と `SKIP ` 行を重複なく合算し、標準出力の最後の行に非負整数を 1 行出力する。
- `I2`: `GOLEM_CI_SKIPS_FILE` が空でない値で与えられたとき、`scripts/ci/test-skips.sh` は `gh` やネットワークを呼ばずにそのファイルの非負整数を出力し、不正な内容または欠損ファイルのときは非ゼロで終了する。
- `I3`: `.github/workflows/budget.yml` の `collect` ジョブは `test-skips.sh --collect` で `ci-skips.txt` を `budget-inputs` に書き出し、`measure` ジョブはトークンを持たず `GOLEM_CI_SKIPS_FILE` 経由でのみ `test-skips.sh` を評価する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| スキップ 0 件のログ（全対象ジョブ空または `0 skipped`） | `0` を出力し終了コード 0 | `I1` |
| `build (` ジョブで `1 tests skipped:` が 2 件、`scripts-linux` で `SKIP 3` かつ集計 `3 skipped`、`scripts-macos` で `skip:` と `SKIP` の計 2 件 | `7`（`2 + 3 + 2`、重複計上なし）を出力し終了コード 0 | `I1` |
| `GOLEM_CI_SKIPS_FILE` に `5` を指定し、`PATH` に `gh` が無い | `gh` を呼ばずに `5` を出力し終了コード 0 | `I2` |
| `GOLEM_CI_SKIPS_FILE` に非整数または存在しないパスを指定 | `gh` を呼ばずに終了コード非 0 で失敗する | `I2` |
| 実装後の `.github/workflows/budget.yml`（`collect` と `measure`） | `collect` に `--collect`、かつ `measure` に `GOLEM_CI_SKIPS_FILE` があり、トークン分離の検査を通る | `I3` |

## 受けいれ条件

- `A1`: `build` を省かなかった直近の完了済み `ci.yml`（`main`）における `build` ジョブ群、`scripts-linux`、および `scripts-macos` のテストスキップ件数の合計が `0` 以下である（`docs/budgets.md` の `テストの skip` の予算。現状は 0 件を超えているため、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) に従い `budget.yml` の `budget-violation` issue で解消を追い、この ADR の `accepted` への移行を待たせない）。
- `A2`: `docs/budgets.md` に `テストの skip` が記載されて `bin/budget-check --dry-run` がこの予算を認識でき、`scripts/ci/test.sh` に追加した `I1` と `I2` のテストがすべて通る。
- `A3`: `.github/workflows/budget.yml` の `collect` と `measure` の連携を確かめる `I3` のテストが通り、実装 PR のマージ後に `budget.yml` を `workflow_dispatch` または `schedule` で実行して `テストの skip` が計測される。

## テスト設計

- `scripts/ci/test.sh` に、偽の `gh` と偽ログ、および偽 `GOLEM_CI_SKIPS_FILE` を使った単体テスト（`root ADR 0735 I1: ...` と `root ADR 0735 I2: ...`）を追加する。
- `scripts/ci/test.sh`（または `scripts/ci/test-ci-failure-workflow.sh`）に、`.github/workflows/budget.yml` の `collect` の `--collect` 呼び出しと `measure` の `GOLEM_CI_SKIPS_FILE` 受け渡しを検証するテスト（`root ADR 0735 I3: ...`）を追加し、既存のトークン分離検査（`root ADR 0706 I4`）も引き続き通ることを確かめる。
- `A2` の `docs/budgets.md` 形式と `bin/budget-check --dry-run` による認識は実装 PR で実行して確認し、`A1` と `A3` の実装後確認は実装 PR マージ後に `budget.yml` を `workflow_dispatch` で実行して `budget-violation` issue 作成を確認する。

## トレードオフ

- `budget.yml` の `collect` が `ci.yml` の完了済みジョブログを毎回取得するため、API 呼び出しが増える。
  ただし、対象は直近 1 回の完了済み実行のみであるため、API レート制限への影響は小さい。
- `ci.yml` 自体を落とさずに `budget-violation` issue で追うため、既存の PR フローを止めずにスキップ削減を進められる。

## 参考文献

- [root ADR 0058](0058-run-skipped-checks-in-ci.md)
- [root ADR 0074](0074-test-switches-by-environment-variables.md)
- [root ADR 0077](0077-shell-test-assertions-that-pass-vacuously.md)
- [root ADR 0293](0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)
- [root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)
- [dotfiles ADR 0132](https://github.com/tett23/dotfiles/blob/master/docs/adr/0132-budget-check-separate-measure-and-report.md)
- [dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)
