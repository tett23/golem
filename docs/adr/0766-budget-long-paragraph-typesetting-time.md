# ADR 0766: 長い段落の組版時間と線形増加比を予算化する

Status: proposed

## 文脈

[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の実装により、残存していたレイアウト補助関数の二乗計算が線形化され、受けいれ条件 A2 の再計測が [2026-12-20 のベンチマーク記録](../benchmarks/2026-12-20-linearize-layout-helpers-perf.md) として保存された。
この計測で、`n=50` から `n=100` への `pdf.prepare` 時間比は **2.23 倍**、最大常駐セット（RSS）比は **1.13 倍**、GHC 最大常駐メモリ比は **1.73 倍**となり、[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の不変条件 I8（上限 2.5 倍）を達成した。

[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) の A3 は、I8 の達成を受けて `docs/budgets.md` へ長い段落の時間上限を追加する後続 ADR を起案することを定めている。
したがって、本 ADR は、CI 負荷を抑えつつ二乗回帰と組版時間の悪化を自動検出できる定量予算、計測スクリプト、および `.github/workflows/budget.yml` でのトークン分離運用を定める。

## 調査した事項

`main` の `312e6ac32` における計測結果、予算運用、およびワークフロー構成を直接確認した。

### [2026-12-20 のベンチマーク記録](../benchmarks/2026-12-20-linearize-layout-helpers-perf.md) の実測値

macOS（arm64）、GHC 9.10.3（`-O1`）における、`examples/driver/languages` 形式の 1024 文字（`abcdefg ` × 128）× `n` 行単一段落の変更後データ（[生データ TSV](../benchmarks/2026-12-20-linearize-layout-helpers-perf.tsv)）は次のとおりである。

| `n` | `pdf.prepare` | `pdf.layout` | ヒープ総割当（`heap_alloc_bytes`） | RSS（`rss_bytes`） | GHC 最大常駐（`max_residency_bytes`） | GC 回数（major） |
| ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 25 | 0.206s | 0.117s | 754,610,176 B | 797,540,352 B | 210,352 B | 1 (0) |
| 50 | 0.484s | 0.287s | 1,487,943,120 B | 852,180,992 B | 40,922,432 B | 2 (1) |
| 100 | 1.078s | 0.723s | 3,007,850,456 B | 959,725,568 B | 70,597,544 B | 4 (2) |

`n=50` から `n=100` への増加比は、`pdf.prepare` が **2.23 倍**（`1.078 / 0.484`）、`rss_bytes` が **1.13 倍**、`max_residency_bytes` が **1.73 倍**、`heap_alloc_bytes` が **2.02 倍**（`3,007,850,456 / 1,487,943,120`）である。
参考として、線形化前の `n=100` は `pdf.prepare` が `155.171s`、`heap_alloc_bytes` が `31,812,817,704 B`、`rss_bytes` が `7,324,418,048 B`、`max_residency_bytes` が `5,881,715,272 B` であった。

なお、`ubuntu-24.04`（CI ランナー）上での実測値は未計測である。
また、`max_residency_bytes` は GC 発生タイミングの標本数に強く左右される（`n=25` では 1 サンプルで 210,352 B にとどまった）。

### 既存の予算一覧と `budget.yml` の制約

- `docs/budgets.md:19-25` は、見出し `| 名前 | 指標と単位 | 比較 | 値 | 計測のコマンド | ADR |` の 6 列の表であり、dotfiles の `bin/budget-check`（`num_re='^-?[0-9]+(\.[0-9]+)?$'`）が標準出力の最後の空でない行を数値として読み取り、違反時に `budget-violation` issue を作成または更新する（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)、[root ADR 0735](0735-budget-zero-test-skips.md)、[dotfiles ADR 0132](https://github.com/tett23/dotfiles/blob/master/docs/adr/0132-budget-check-separate-measure-and-report.md)）。
- `.github/workflows/budget.yml:30-263` は、`collect`、`measure-enum`、`measure`、`report` の 4 ジョブで構成され、`measure`（142-238 行）と `measure-enum`（62-138 行）は `permissions: {contents: read}` のみでトークンを持たず、`report`（241-263 行）のみが `issues: write` を持つ（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) I4、[root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) I5）。
- 現行の `.github/workflows/budget.yml:123-124, 206-207, 210-211` は `golem-layout-test` のみをビルドしており、`exe:golem` のビルドは行っていない。
  さらに、復元する `dist-` キャッシュのキーには `scripts/fetch-emet.sh` が含まれておらず、`downloads-build-*` キャッシュの復元および `scripts/fetch-wasmtime.sh`、`scripts/fetch-sofel.sh`、`scripts/fetch-emet.sh` の実行（`.github/workflows/ci.yml:529-568`）も持っていない。
- 計測に使う `examples/driver/languages/` の最小構成は、`manifest.toml`、`style.toml`、および `examples/prepare.sh:30-34` がコピーする 2 フォント（`samples/kanikosen/fonts/NotoSerifJP-Regular.otf` と `modules/golem-font/test/fonts/SourceSansPro-Regular.otf`）のみで完結し、どちらもリポジトリに存在する。
- `docs/roadmap.md:36` には「一つの長い段落のレイアウトの二乗」の項目がまだ残っている。

## 実装すること

### 1. `docs/budgets.md` への 3 行追加

採択実装の PR において（本提案段階では編集しない）、`docs/budgets.md` の「計測のコマンドで確かめる予算」の表に次の 3 行を追加する。
リンク先は `docs/budgets.md` から見た相対パス `adr/0766-budget-long-paragraph-typesetting-time.md` とする。

| 名前 | 指標と単位 | 比較 | 値 | 計測のコマンド | ADR |
| --- | --- | --- | --- | --- | --- |
| 長い段落の組版時間（n=100） | 1024 文字 × 100 行の単一段落（`examples/driver/languages` 形式）の `pdf.prepare` 壁時計秒（ウォーム 3 回の中央値） | `<=` | 5.0 | `sh scripts/ci/long-paragraph-timings.sh --prepare-n100` | [root ADR 0766](0766-budget-long-paragraph-typesetting-time.md) A1 |
| 長い段落の組版時間比（n=100 / n=50） | 1024 文字 × `n` 行の単一段落における `n=100` と `n=50` の `pdf.prepare` 壁時計秒の中央値比 | `<=` | 2.5 | `sh scripts/ci/long-paragraph-timings.sh --prepare-ratio` | [root ADR 0766](0766-budget-long-paragraph-typesetting-time.md) A2 |
| 長い段落のヒープ割当比（n=100 / n=50） | 1024 文字 × `n` 行の単一段落における `n=100` と `n=50` の `+RTS -s` ヒープ総割当バイト中央値比 | `<=` | 2.5 | `sh scripts/ci/long-paragraph-timings.sh --alloc-ratio` | [root ADR 0766](0766-budget-long-paragraph-typesetting-time.md) A3 |

あわせて、`docs/budgets.md:37` のトークン分離を説明する段落（`GOLEM_CACHE_USAGE`、`GOLEM_CI_JOBS_DIR`、`GOLEM_CI_SKIPS_FILE` の記述）に `GOLEM_LONG_PARAGRAPH_FILE` を追記する（`GOLEM_ENUM_MEDIAN_FILE` の記述は `docs/budgets.md:29`）。

`長い段落の組版時間（n=100）` の初期上限 `5.0` 秒は、Apple M1 Max 実測（`1.078s`）の約 4.6 倍、かつ変更前の二乗状態（`155.171s`）の約 1/31 とした保守的な仮置きである。
`budget.yml` の初回実行で `ubuntu-24.04` 上の実測中央値を得た後、必要であれば別 ADR で上限を引き締める。

2 つの比率予算（`2.5` 倍）はマシン速度への依存が小さく、`pdf.prepare` 時間比は [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) I8 と同一の上限である。
`max_residency_bytes` の代わりに `heap_alloc_bytes` の比率を予算とするのは、GC サンプリングタイミングによる揺らぎを避けて二乗回帰を決定論的に検出するためである。

### 2. 計測スクリプト `scripts/ci/long-paragraph-timings.sh`

`scripts/ci/long-paragraph-timings.sh` を追加する。
このスクリプトは `scripts/ci/enum-timings.sh`（[root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md)）と同じく、環境変数で事前計測ファイルを受け取れる形式にする。

- 入力フィクスチャ生成: リポジトリ外の一時ディレクトリに `examples/driver/languages/manifest.toml`、`style.toml`、`samples/kanikosen/fonts/NotoSerifJP-Regular.otf`（`fonts/ja.otf`）、および `modules/golem-font/test/fonts/SourceSansPro-Regular.otf`（`fonts/latin.otf`）をコピーし、`abcdefg ` を 128 回繰り返した 1024 文字の行を `n` 行連結した `languages.gm` を `n=50` と `n=100` の 2 ケースで生成する。
- ウォーム計測手順: バイナリは `GOLEM_BIN`（未設定なら `cabal list-bin exe:golem`）を使う。
  空の一時 `XDG_CACHE_HOME` で各 `n` を 1 回だけウォームアップ実行して破棄した後、`.golem/cache` と `build` を消した状態で 3 回ずつ `<golem> build --target pdf --timings <out.json> +RTS -T -s -RTS` を実行し、`pdf.prepare` 秒（`--timings` JSON）と `bytes allocated in the heap`（`+RTS -s` stderr）の中央値を算出する。
- 出力形式:
  - `--collect-file FILE`: `n` ごとの試行値と中央値を TSV で `FILE` に書き出す。
  - `--prepare-n100`: `n=100` の `pdf.prepare` 秒の中央値（小数 3 桁）を標準出力の最後の行に出す。
  - `--prepare-ratio`: `median(prepare_n100) / median(prepare_n50)`（小数 2 桁）を標準出力の最後の行に出す。
  - `--alloc-ratio`: `median(alloc_n100) / median(alloc_n50)`（小数 2 桁）を標準出力の最後の行に出す。
- `GOLEM_LONG_PARAGRAPH_FILE` が空でない値で設定されているとき、3 つの出力モードは `cabal` や `golem` を呼ばずに指定ファイルを読み、欠損、不正形式、または分母 0 の場合は非ゼロ終了する。

### 3. `.github/workflows/budget.yml` への `measure-long-paragraph` ジョブ追加

`measure-enum`（[root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md)）と同じ並列構成で、トークンを持たないジョブ `measure-long-paragraph` を `.github/workflows/budget.yml` に追加する。

- `runs-on: ubuntu-24.04`、`timeout-minutes: 30`、`permissions: {contents: read}`、`persist-credentials: false`。
- `ci.yml:529-568` と揃えて `fetch-emet.sh` を含む `dist-` キャッシュキーおよび `downloads-build-*` キャッシュを復元し、`scripts/fetch-wasmtime.sh`、`sh scripts/fetch-sofel.sh`、`sh scripts/fetch-emet.sh` を実行して `cabal build exe:golem` を行う。
- `sh scripts/ci/long-paragraph-timings.sh --collect-file "$RUNNER_TEMP/long-paragraph/metrics.tsv"` を実行し、アーティファクト `long-paragraph-timings` に上げる。
- `measure` ジョブは `needs: [collect, measure-enum, measure-long-paragraph]` とし、`long-paragraph-timings` をダウンロードして `export GOLEM_LONG_PARAGRAPH_FILE="$RUNNER_TEMP/long-paragraph/metrics.tsv"` を設定したうえで `bin/budget-check --measure-to` を実行する。
- `report` ジョブは変更せず、予算超過があれば `budget-violation` issue へ、ジョブ失敗があれば既存の `ci-failure.yml` 経由で `ci-failure` issue へ自動連携される。

### 4. `docs/roadmap.md` の更新

本 ADR の実装 PR と同じ変更で、`docs/roadmap.md:36` の「一つの長い段落のレイアウトの二乗」から線形化未完了と予算検討中の記述を整理し、予算監視へ移行したことを反映（または項目を削除）する。

## CLI の呼び出しとヘルプ

`scripts/ci/long-paragraph-timings.sh` の呼び出し構文と実行例は次のとおりである。

```sh
sh scripts/ci/long-paragraph-timings.sh --collect-file "$RUNNER_TEMP/long-paragraph/metrics.tsv"
GOLEM_LONG_PARAGRAPH_FILE="$RUNNER_TEMP/long-paragraph/metrics.tsv" sh scripts/ci/long-paragraph-timings.sh --prepare-n100
GOLEM_LONG_PARAGRAPH_FILE="$RUNNER_TEMP/long-paragraph/metrics.tsv" sh scripts/ci/long-paragraph-timings.sh --prepare-ratio
GOLEM_LONG_PARAGRAPH_FILE="$RUNNER_TEMP/long-paragraph/metrics.tsv" sh scripts/ci/long-paragraph-timings.sh --alloc-ratio
sh scripts/ci/long-paragraph-timings.sh --help
```

`--help` 指定時は標準出力に次の文面を出して終了コード 0 で終わる。

```text
usage: long-paragraph-timings.sh --collect-file FILE | --prepare-n100 | --prepare-ratio | --alloc-ratio | --help
```

## 実装しないこと

- 本提案段階での `docs/budgets.md`、`docs/roadmap.md`、`.github/workflows/budget.yml` の編集（採択後の実装 PR で同時に行う）。
- `pull_request` ごとの `ci.yml` に長い段落ベンチマークを追加すること（`budget.yml` の日次 `schedule` と `workflow_dispatch` のみで実行し、PR CI の 300 秒予算に影響させない）。
- `max_residency_bytes` の比率や `rss_bytes` の絶対値を CI の予算表に載せること（GC 標本タイミングやランナー構成差で誤報が増えるため）。
- `ubuntu-24.04` での初回計測前に `長い段落の組版時間（n=100）` の上限を 2 秒台などへ厳しく設定すること。

## 不変条件

- `I1`: `scripts/ci/long-paragraph-timings.sh` は、`GOLEM_LONG_PARAGRAPH_FILE` が空でない値で与えられたとき、`cabal` や `golem` を呼ばずに `--prepare-n100`、`--prepare-ratio`、`--alloc-ratio` の各指標を単一の非負の小数として標準出力の最後の行に出力し、欠損、不正形式、または分母 0 の場合は非ゼロ終了する。
- `I2`: `scripts/ci/long-paragraph-timings.sh --collect-file FILE` は、1 回のウォームアップ後に `n=50` と `n=100` をそれぞれ 3 回計測し、`n=50` と `n=100` の `pdf.prepare` 中央値と `heap_alloc_bytes` 中央値を含む TSV を `FILE` に書き出す。
- `I3`: `.github/workflows/budget.yml` の `measure-long-paragraph` と `measure` は `permissions: {contents: read}` のみを持ち、`env` と `run` に `GH_TOKEN` と `github.token` を含まず、`measure` は `GOLEM_LONG_PARAGRAPH_FILE` 経由でのみ長い段落予算を評価する。
- `I4`: `docs/budgets.md` の長い段落の 3 行は `| 名前 | 指標と単位 | 比較 | 値 | 計測のコマンド | ADR |` の 6 列形式に適合し、`bin/budget-check --dry-run`（またはパース検査）でエラーなく認識される。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `GOLEM_LONG_PARAGRAPH_FILE` に `n=50`（`0.484s`, `1487943120 B`）、`n=100`（`1.078s`, `3007850456 B`）の正常 TSV | `--prepare-n100` が `1.078`、`--prepare-ratio` が `2.23`、`--alloc-ratio` が `2.02` を出力し終了コード 0 | `I1` |
| `GOLEM_LONG_PARAGRAPH_FILE` が欠損、非数値、または `n=50` の分母が `0` | `cabal` や `golem` を呼ばずに終了コード非 0 で失敗する | `I1` |
| 偽の `GOLEM_BIN` を指定した `--collect-file FILE` | `n=50` と `n=100` でウォームアップ 1 回 + 計測 3 回（計 8 回）実行し、中央値 TSV を書く | `I2` |
| 更新後の `.github/workflows/budget.yml` | トークン分離検査（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) I4、[root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) I5）および `measure-long-paragraph` 権限検査を通る | `I3` |
| 更新後の `docs/budgets.md` | 6 列形式を満たし、`bin/budget-check` のヘッダーと行パースを通る | `I4` |

## 受けいれ条件

- `A1`: 長い段落（`n=100`、`examples/driver/languages` 形式）の `pdf.prepare` 時間中央値が `5.0` 秒以下である（`docs/budgets.md` の予算として `budget.yml` が `budget-violation` issue で監視する）。
- `A2`: 長い段落の `pdf.prepare` 時間中央値比（`n=100 / n=50`）が `2.5` 以下である（`docs/budgets.md` の予算として `budget.yml` が監視する）。
- `A3`: 長い段落の `heap_alloc_bytes` 中央値比（`n=100 / n=50`）が `2.5` 以下である（`docs/budgets.md` の予算として `budget.yml` が監視する）。
- `A4`: `I1` から `I4` の単体テストおよびワークフロー構造検査がすべて通り、実装 PR マージ後に `budget.yml` を `workflow_dispatch` で実行して 3 予算が計測される（[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) に従い、マージ後の計測結果は issue 連携に委ねる）。

## テスト設計

- `scripts/ci/test.sh` に次のテストを追加する。
  - `root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem and fails on invalid input`
  - `root ADR 0766 I2: long-paragraph-timings.sh --collect-file runs warmup plus 3 trials for n=50 and n=100 and writes medians`（偽 `GOLEM_BIN` で呼び出し回数と中央値計算を検証する）
  - `root ADR 0766 I3: budget.yml runs measure-long-paragraph without token and passes GOLEM_LONG_PARAGRAPH_FILE to measure`
- `scripts/ci/test-ci-failure-workflow.sh` が引き続き通過することを確認し、`I4` は実装 PR で `docs/budgets.md` に対し `bin/budget-check --dry-run`（環境変数 `GOLEM_LONG_PARAGRAPH_FILE` 等にダミーファイルを与えた状態）で確認する。
- `A1`、`A2`、`A3` および `A4` の実稼働確認は、実装 PR マージ後に `budget.yml` を `workflow_dispatch` で実行して確認する。

## トレードオフ

- `budget.yml` に `measure-long-paragraph` ジョブを追加すると、日次実行で `exe:golem` ビルド用のランナー時間と `downloads-build-*` 復元が増える。
  ただし、`measure-enum` と並列実行するため全体の待ち時間増は小さく、`ci.yml` の PR 経路には一切負担をかけない。
- `measure-long-paragraph` が `ci.yml:529-568` と同じ `dist-` キャッシュキーと native 依存取得手順を使うため、ワークフローの記述が一部重複する。
  しかし、`measure` ジョブに `exe:golem` ビルドと native 依存取得を混ぜないことで、既存の列挙計測との干渉を避けられる。
- `長い段落の組版時間（n=100）` の初期値 `5.0` 秒は緩めであるため、軽微な定数倍劣化は見逃す可能性がある。
  それでも、二乗回帰（変更前 `155.171s`、比率 ≈ 4 倍）は `5.0s` と `2.5` 倍の双方で即座に検出でき、`ubuntu-24.04` での実測蓄積後に引き締められる。

## 参考文献

- [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md)（残存するレイアウト補助関数の二乗計算を線形化し、長い段落の予算追加方針を定める）
- [2026-12-20 のベンチマーク記録](../benchmarks/2026-12-20-linearize-layout-helpers-perf.md)
- [2026-12-20 のベンチマーク生データ TSV](../benchmarks/2026-12-20-linearize-layout-helpers-perf.tsv)
- [root ADR 0617](0617-join-neighbouring-texts-in-one-pass.md)（長い単一段落ベンチマークの形式）
- [root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)（`budget.yml` と `ci-failure.yml` のトークン分離）
- [root ADR 0735](0735-budget-zero-test-skips.md)（テストのスキップ 0 件予算の前例）
- [root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md)（`measure-enum` 並列分離と環境変数による事前計測ファイル受け渡し）
- [dotfiles ADR 0132](https://github.com/tett23/dotfiles/blob/master/docs/adr/0132-budget-check-separate-measure-and-report.md)
- [dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)
- `docs/budgets.md`、`.github/workflows/budget.yml`、`.github/workflows/ci.yml`（525〜570 行）、`docs/roadmap.md`（36 行）、`examples/prepare.sh`（30〜34 行）（`main` の `312e6ac32`）
