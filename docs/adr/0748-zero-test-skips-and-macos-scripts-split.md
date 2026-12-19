# ADR 0748: テストのスキップを 0 件にし、scripts-macos の検査を OS 固有項目へ分離する

Status: proposed

## 文脈

[root ADR 0735](0735-budget-zero-test-skips.md) は、テストのスキップ 0 件を `docs/budgets.md` の予算に追加し、違反を `budget-violation` issue（`#1721`）で追跡する仕組みを導入した。
しかし、調査時点（`2026-12-19`）の完了済み `ci.yml` 実行では、`tests-rest-b` の日本語ロケール不足と `scripts-linux` および `scripts-macos` の OS 非対応またはツール不足により、76 件（緑の `main` 実行では 77 件）のスキップが残っている。

一方で、プルリクエストの CI の時間予算（`#1518`、300 秒以下）では、`scripts-macos` ジョブの中央値が 441.5 秒に達し、単独で予算を超えている（[2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)）。
そのため、macOS 側に Homebrew の外部ツールや Docker、Claude Code を追加して全テストを動かす案は、最小 `PATH` 方針および実行時間予算の双方と衝突する。

したがって、この ADR では二つの変更を一組で採る。
第一に、`tests-rest-b` の両アーキテクチャに日本語ロケールと `GOLEM_REQUIRE_LOCALES=1` を導入する。
第二に、`scripts-linux` と `scripts-macos` の責務を OS 固有検査と BSD 互換検査へ明確に分離し、スキップ 0 件と `scripts-macos` の短縮を同時に達成する。

## 調査した事項

`ci.yml` の `main` 実行 `50397557693`（76 件スキップ、`build (ubuntu-24.04, tests-rest-b)` が `peg-hs` の SSL timeout で途中失敗）および緑の `50385666897`（77 件スキップ）のログは、スキップの全内訳を次の表のとおりに示している（[2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)）。

| ジョブ | 件数（`50397557693`） | 理由 | 該当箇所 | 分類 |
| --- | ---: | --- | --- | --- |
| `build (ubuntu-24.04-arm, tests-rest-b)` | 1 | `no Japanese locale is installed`（緑の `main` では x86 も含め計 2 件） | `modules/golem-font/test/Main.hs:118,136` | ロケール不足 |
| `scripts-linux` | 3 | `safari-versions: plutil is of macOS` | `scripts/ci/test.sh:5107` | OS 専用（macOS） |
| `scripts-macos`（`ci/test.sh`） | 23 | `suite-timeout (no timeout command)` | `scripts/ci/test.sh:1229` | ツール不足 |
| `scripts-macos`（`ci/test.sh`） | 16 | `apt-install (no timeout command)` | `scripts/ci/test.sh:1602` | ツール不足 |
| `scripts-macos`（`ci/test.sh`） | 4 | `pdf-fonts.sh: qpdf or jq is not installed` | `scripts/ci/test.sh:1929` | ツール不足 |
| `scripts-macos`（`ci/test.sh`） | 5 | `pdf-text.sh: pdftotext is not installed` | `scripts/ci/test.sh:1964` | ツール不足 |
| `scripts-macos`（`ci/test.sh`） | 7 | `legacy-eh: no node with --experimental-wasm-legacy-eh` | `scripts/ci/test.sh:4467` | ツール不足 |
| `scripts-macos`（`ci/test.sh`） | 5 | `run-tests: P2, P3 and P4 (no node)` | `scripts/ci/test.sh:4868` | ツール不足 |
| `scripts-macos`（`ci/test.sh`） | 4 | `fetch-chromium.sh` と `fetch-deno.sh` の SHA-256 検査（各 2 件） | `scripts/ci/test.sh:5033` | OS 専用（Linux x86-64） |
| `scripts-macos`（`ci/test.sh`） | 6 | `fetch-chromium, fetch-deno` のアーカイブ検査（`zip` 必要） | `scripts/ci/test.sh:5077` | OS 専用（Linux x86-64） |
| `scripts-macos`（`release/test.sh`） | 1 | `Claude Code 2.1.322 is not installed` | `scripts/release/test.sh:636` | ツール不足 |
| `scripts-macos`（`release/test.sh`） | 1 | `build-linux: ghcup bootstrap in Alpine (no Docker)` | `scripts/release/test.sh:1846` | ツール不足（Linux と Docker） |

`ci.yml` の既存設定は次の事実を示している。

- `build` の `matrix.env` 脚は、`sudo locale-gen ja_JP.UTF-8 ja_JP.EUC-JP` を実行し、`GOLEM_REQUIRE_LOCALES: "1"` を設定して `golem-font-test` の `root ADR 0585` を検証している（`.github/workflows/ci.yml:790-798`）。
- `modules/golem-font/test/Main.hs:118-121` は、`GOLEM_REQUIRE_LOCALES` が真のとき `C.UTF-8`、`ja_JP.eucJP`、`ja_JP.UTF-8` の存在をアサートし、欠けていれば失敗させる。
- `scripts-linux` は `actions/setup-node`（`lts/*`）と `qpdf`、`poppler-utils` を導入したうえで `scripts/ci/test.sh` を実行している（`.github/workflows/ci.yml:140-152`）。
- `release-scripts` は `jdx/mise-action` で固定版の Claude Code を導入し、`GOLEM_REQUIRE_CLAUDE: "1"` を設定して `scripts/release/test.sh` を実行している（`.github/workflows/ci.yml:1364-1374`）。
- `scripts-macos` は `PATH: /usr/bin:/bin:/usr/sbin:/sbin` を固定して Homebrew ツールを除外し、`scripts/ci/run-all.sh -t 600` で 6 本のスクリプトテストを実行している（`.github/workflows/ci.yml:1381-1396`）。
- `scripts-macos` の実行時間の中央値は 441.5 秒（326 から 503 秒）であり、`50397557693` では `scripts/ci/test.sh` が 385 秒、`scripts/release/test.sh` が 105 秒を要した。

なお、`scripts-macos` でツール依存検査と Linux 専用検査を省いた後の短縮量は未確認であり、実装後に実測する（調査では 200 から 350 秒短縮と推測されている）。

## 実装すること

### 1. `tests-rest-b` への日本語ロケール導入

`.github/workflows/ci.yml` の `build` ジョブで、`matrix.suites == 'rest-b'` を満たす両アーキテクチャ（`ubuntu-24.04` および `ubuntu-24.04-arm`）に、次の変更を加える。

- テスト実行ステップより前に、`sudo locale-gen ja_JP.UTF-8 ja_JP.EUC-JP` を実行する手順を追加する。
- `tests-rest-b` のテスト実行ステップに `GOLEM_REQUIRE_LOCALES: "1"` を設定し、日本語ロケール欠如をスキップではなく失敗として検出する。

`matrix.env` 脚の既存ロケール設定（`.github/workflows/ci.yml:790-798`）は変更しない。

### 2. 環境変数 `GOLEM_SCRIPT_TEST_SCOPE` による検査範囲の分離

`scripts/ci/test.sh` と `scripts/release/test.sh` に、実行対象のスコープを指定する環境変数 `GOLEM_SCRIPT_TEST_SCOPE` を導入する。
受け付ける値は次の 3 種類とする。

| 値 | 用途 | `scripts/ci/test.sh` の扱い | `scripts/release/test.sh` の扱い |
| --- | --- | --- | --- |
| `all`（既定、未設定時） | 手元での全件実行 | 従来どおり全項目を対象にし、未対応 OS や欠落ツールは `skip` または `SKIP` を出す | 従来どおり全項目を対象にする |
| `linux` | CI の `scripts-linux` と `release-scripts` | BSD 互換検査、Linux 専用検査（`fetch-chromium.sh` と `fetch-deno.sh` の 10 件）、ツール依存検査（60 件）を実行する。`safari-versions`（3 件）は別ジョブ担当として実行対象から外し、`SKIP` を出さない | 全項目を実行する |
| `macos` | CI の `scripts-macos` | BSD 互換検査と `safari-versions`（3 件）を実行する。Linux 専用検査（10 件）と `scripts-linux` 担当のツール依存検査（60 件）は別ジョブ担当として実行対象から外し、`skip` を出さない | BSD 互換検査を実行する。`claude --help`（1 件）と Alpine と Docker を使う `build-linux`（1 件）は Linux 側ジョブ担当として実行対象から外し、`skip` や `SKIP` を出さない |

`GOLEM_SCRIPT_TEST_SCOPE` に `all`、`linux`、`macos` 以外の値が渡されたときは、標準エラー出力へ理由を書いて終了コード 2 で終了する。

### 3. CI ワークフローと検査の強化

`.github/workflows/ci.yml` の 3 ジョブにスコープを設定する。

- `scripts-linux` では `GOLEM_SCRIPT_TEST_SCOPE: linux` を設定する。
  あわせて `suite-timeout`、`apt-install`、`pdf-fonts.sh`、`pdf-text.sh`、`legacy-eh`、`run-tests`（P2、P3、P4）、および `fetch-chromium.sh` と `fetch-deno.sh` に必要なツールが欠けていた場合は、`skip` せず失敗する検査（`GOLEM_REQUIRE_SCRIPT_TOOLS=1` の併用または `linux` スコープでの必須化）にする。
- `release-scripts` では `GOLEM_SCRIPT_TEST_SCOPE: linux` を設定し、既存の `GOLEM_REQUIRE_CLAUDE: "1"` を維持する。
- `scripts-macos` では既存の `PATH: /usr/bin:/bin:/usr/sbin:/sbin` を維持したまま `GOLEM_SCRIPT_TEST_SCOPE: macos` を設定する。

本 ADR の採択時には、[root ADR 0079](0079-shell-tests-on-macos.md) のステータス行に、OS 専用項目とツール依存項目を Linux 側へ一元化する `supplement` を追記する。
あわせて `scripts/ci/test.sh` の先頭または `CONTRIBUTING.md` に、テスト総数の解釈（`linux` と `macos` の和で全項目を覆うこと）を明記する。

## 実装しないこと

- `macos-15` ランナーへの Homebrew パッケージ（`coreutils`、`qpdf`、`poppler`、`node`）、Docker、または Claude Code の導入。
- `scripts-macos` の最小 `PATH` 設定の緩和や、BSD 互換検査（[root ADR 0079](0079-shell-tests-on-macos.md)）の撤去。
- `scripts/ci/test-skips.sh` の `--status completed` 判定の変更（[root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) で扱う）。
- `wasm-tests.yml` の wasm32 上の `SKIP` の扱い変更（[root ADR 0293](0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)）。
- `docs/budgets.md` の `テストの skip` や `プルリクエストの CI の時間` の数値変更。

## 不変条件

- `I1`: `ci.yml` の `ubuntu-24.04` と `ubuntu-24.04-arm` の両 `tests-rest-b` 脚は、`ja_JP.UTF-8` と `ja_JP.EUC-JP` を導入したうえで `GOLEM_REQUIRE_LOCALES=1` を設定してテストを実行する。
- `I2`: `GOLEM_SCRIPT_TEST_SCOPE=macos` のとき、`scripts/ci/test.sh` は `safari-versions` と外部ツール不要の BSD 互換検査をし、Linux 専用検査（10 件）とツール依存検査（60 件）を実行せず `skip` 行を出さない。
- `I3`: `GOLEM_SCRIPT_TEST_SCOPE=macos` のとき、`scripts/release/test.sh` は外部ツール不要の BSD 互換検査をし、`claude --help`（1 件）と Alpine と Docker の `build-linux`（1 件）を実行せず `skip` 行と `SKIP` 行を出さない。
- `I4`: `GOLEM_SCRIPT_TEST_SCOPE=linux` のとき、`scripts/ci/test.sh` は Linux 専用検査（10 件）とツール依存検査（60 件）を実行して `safari-versions`（3 件）を実行せず `SKIP` 行を出さず、必須ツール欠如時はスキップせず非ゼロ終了する。
- `I5`: `GOLEM_SCRIPT_TEST_SCOPE` が未設定または `all` のとき、`scripts/ci/test.sh` と `scripts/release/test.sh` は従来どおり全項目を対象とし、未知の値が与えられたときは終了コード 2 で終了する。
- `I6`: `ci.yml` の `scripts-macos` は `PATH: /usr/bin:/bin:/usr/sbin:/sbin` と `GOLEM_SCRIPT_TEST_SCOPE: macos` を設定し、`scripts-linux` と `release-scripts` は `GOLEM_SCRIPT_TEST_SCOPE: linux` を設定する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `ubuntu-24.04` および `ubuntu-24.04-arm` の `tests-rest-b` 定義 | 日本語ロケール生成手順と `GOLEM_REQUIRE_LOCALES: "1"` がある | `I1` |
| `GOLEM_REQUIRE_LOCALES=1` で日本語ロケールが無い環境 | `golem-font-test` がスキップせず失敗する | `I1` |
| `GOLEM_SCRIPT_TEST_SCOPE=macos` で `scripts/ci/test.sh` を実行 | `safari-versions` と BSD 互換検査のみ通り、Linux 担当 70 件の `skip` 出力が 0 行 | `I2` |
| `GOLEM_SCRIPT_TEST_SCOPE=macos` で `scripts/release/test.sh` を実行 | BSD 互換検査が通り、`claude --help` と `build-linux` の `skip` または `SKIP` 出力が 0 行 | `I3` |
| `GOLEM_SCRIPT_TEST_SCOPE=linux` で `scripts/ci/test.sh` を実行（必須ツールあり） | Linux 担当 70 件が実行され、`safari-versions` の `SKIP` 出力が 0 行 | `I4` |
| `GOLEM_SCRIPT_TEST_SCOPE=linux` で `qpdf` または `node` が `PATH` に無い | スキップせず非ゼロ終了する | `I4` |
| `GOLEM_SCRIPT_TEST_SCOPE` が未設定または `all` | 従来どおり全項目を対象にする | `I5` |
| `GOLEM_SCRIPT_TEST_SCOPE=unknown` | 標準エラー出力に案内を出し終了コード 2 で終了する | `I5` |
| 更新後の `.github/workflows/ci.yml` | `scripts-macos` が最小 `PATH` と `macos`、`scripts-linux` と `release-scripts` が `linux` を設定している | `I6` |

## 受けいれ条件

- `A1`: `build` を省かなかった直近の完了済み `ci.yml`（`main`）で、`docs/budgets.md` の `テストの skip` が `0` 以下である（自動で測れる条件のため、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md) に従い結果待ちにせず `accepted` にし、未達なら既存の `#1721` で追う）。
- `A2`: 実装後の直近 20 回の `ci.yml` で、`scripts-macos` の実行時間の中央値が 200 秒以下である（未達の場合は `#1518` および [root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md) の予算見直し判断基準で追う）。
- `A3`: `I1` から `I6` を確かめる自動テストがすべて通り、`scripts-linux` と `scripts-macos` のログに `skip:` および `SKIP ` が出ない。

## テスト設計

- `scripts/ci/test.sh` に、偽の `PATH` と環境変数を用いた次のテストを追加する。
  - `root ADR 0748 I1: tests-rest-b on x86 and arm generates Japanese locales and sets GOLEM_REQUIRE_LOCALES=1`
  - `root ADR 0748 I2: GOLEM_SCRIPT_TEST_SCOPE=macos excludes Linux-only and tool-dependent checks without skip output`
  - `root ADR 0748 I4: GOLEM_SCRIPT_TEST_SCOPE=linux excludes safari-versions without SKIP and fails when required tools are missing`
  - `root ADR 0748 I5: GOLEM_SCRIPT_TEST_SCOPE defaults to all and rejects unknown values with exit code 2`
  - `root ADR 0748 I6: ci.yml configures minimal PATH and test scopes for scripts-macos, scripts-linux, and release-scripts`
- `scripts/release/test.sh` に、`root ADR 0748 I3: GOLEM_SCRIPT_TEST_SCOPE=macos excludes Claude and Alpine Docker checks without skip output` と、`root ADR 0748 I5` の不正値テストを追加する。
- `A1` と `A2` は実装 PR マージ後の `ci.yml` および `budget.yml` の実行結果で確かめる。

## トレードオフ

- `scripts-macos` でツール依存検査を走らせなくなるため、`qpdf`、`pdftotext`、`node`、`timeout` を呼ぶシェルスクリプトの macOS 特有の挙動は CI では検証されない。
  ただし、これらの外部ツール呼び出しテストは `scripts-linux` と `release-scripts` で毎回実行され、BSD の `awk`、`sed`、`find`、`grep` の互換検査は `scripts-macos` に残るため、検査の網羅性と CI 時間の均衡が取れる。
- `GOLEM_SCRIPT_TEST_SCOPE=macos` では `scripts/ci/test.sh` の合計テスト数が減る。
  そのため、`linux` と `macos` の責務分担をスクリプト先頭と `CONTRIBUTING.md` に記し、誤って検査欠落と見なされないようにする。
- `tests-rest-b` の両アーキテクチャで `sudo locale-gen` が数秒増える。
  しかし、日本語ロケール下でのシェーピング検査が両アーキテクチャで強制され、`main` と PR の双方でサイレントなスキップが消える利点が上回る。

## 参考文献

- [2026-12-19 の予算超過調査](../research/2026-12-19-budget-overrun-investigation.md)
- [root ADR 0079](0079-shell-tests-on-macos.md)
- [root ADR 0293](0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)
- [root ADR 0735](0735-budget-zero-test-skips.md)
- [root ADR 0750](0750-stabilize-enum-budget-and-audit-cache-growth.md)
- [dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)
