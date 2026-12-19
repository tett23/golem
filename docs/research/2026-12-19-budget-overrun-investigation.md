# 予算超過（`budget-violation`）の原因調査と改善案（2026-12-19）

推論の強さ: 既定値（`tier1`、プロンプトからの強さ指定なし）

## 概要

`tett23/golem`（`d0f9971b7`）のオープンな `budget-violation` issue 4 件（`#1518`、`#1576`、`#1651`、`#1721`）を、最新 `budget.yml` run `50423803454`（`0846717c1`）の成果物とログ、`ci.yml`（`main` `50397557693`/`50385666897`）、`enum.yml` 5 実行、および現行 Actions キャッシュから一次資料ベースで調査した（P1〜P4）。

- **PR CI 時間（`#1518`、975s vs ≤ 300s）**: 20 実行のうち 16 回は `changes → build → parser-fmt-manuscripts → ci`、4 回は `changes → wasm → ci` がクリティカルパスだった。主因は ① `emet C API` の毎レッグ Rust ビルド（中央値 69.5〜88.0s）と arm `sofel C API`（36.0s）、② `root ADR 0732` 以降の `golem-driver-pdf-test`（arm 352s/x86 477s）、`golem-driver-cli-test`（arm 240s/x86 351s）、`parser-fmt-manuscripts (arguments)`（8.57s → 131〜191s）の膨張、③ `scripts-macos`（441.5s）と `wasm`（653s）の下限、である。**現行制約のままでは 300s 達成は不可**であり、`scripts-macos` と `wasm` を含む再設計が要る。
- **テストの skip（`#1721`、76 件 vs ≤ 0）**: `50397557693` では `build (ubuntu-24.04-arm, tests-rest-b)` 1 件、`scripts-linux` 3 件、`scripts-macos` 72 件の計 76 件だった。なお x86 `tests-rest-b` が `peg-hs` の SSL timeout で途中失敗したため 76 件で、緑の `50385666897` では両アーキテクチャの日本語ロケール不足で計 77 件だった。
- **列挙の範囲の和の時間（`#1576`、26.73s / 38.81s vs ≤ 30s）**: 同一コミット（`0846717c1`）でも `enum.yml`（Azure `19.48s`）に対し `budget.yml` は `26.73s`（+37%）、前日 `50201387140` は `38.81s`（max 範囲 `9.28s`）と単一ランナー性能差で最大約 2 倍揺れる。加えて `root ADR 0654/0655/0656` により `GOLEM_ENUM_DEPTH` が `0.50s` → `1.50s` へ増加している。
- **Actions キャッシュ合計（`#1651`、4.98 GB vs ≤ 9.99 GB）**: 調査時点（`2026-12-19T06:10Z`）で **7.06 GB**（`main` **5.07 GB** + マージ直後 PR #1722 **1.99 GB**）まで再上昇している。`dist-` が [ADR 0228](../adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) 時点の約 2 倍になり、`9 GB` 上限に対する余裕は PR 約 2 本分しかない。
- **未確認事項**: `budget-check` がコマンド出力を抑止するため、`50201387140`（`38.81s`）と `50423803454`（`26.73s`）の範囲別内訳と VM の CPU 型番は未確認。`fetch-emet.sh` 等の実測削減量と `scripts-macos` 上での Homebrew 導入有無による実行時間も未確認。

## 範囲と方法

対象コミットは `d0f9971b7ac95192cf2c4e46c27a6a3f97421749`、作業ツリー変更なし（読み取りのみ）。
取得経路は `gh issue view`、`gh run download`（`50423803454`/`50201387140`/`49958214515` の `budget-inputs` と `budget-results`）、`scripts/ci/github-api-read.sh`、`scripts/ci/ci-critical-path.sh`、`gh api .../actions/caches`、`git log/diff/grep` である。
`#1518` の履歴は実記録上 `592` → `471.5`（`49332195347`）→ `1019`（`49583282773`）→ `747.5`（`49958214515`）→ **`611`**（`50201387140`）→ **`975`**（`50423803454`）である。

```mermaid
flowchart LR
  C["changes (32s)"] --> B["build 14 legs (max 622s med)"]
  C --> W["wasm (653s med)"]
  C --> SM["scripts-macos (441.5s med)"]
  C --> V["visual / verapdf (453-454s med)"]
  C --> E["editors-lsp (295s med)"]
  C --> P["parser-fmt-proofs eval (339s med, n=17)"]
  B --> PM["parser-fmt-manuscripts (arguments 126-191s)"]
  B -. "artifact wait" .-> W
  B -. "artifact wait" .-> V
  B -. "artifact wait" .-> E
  PM --> CI["ci (36.5s med; warning scan 27s)"]
  W --> CI
  SM --> CI
  V --> CI
  E --> CI
  P --> CI
```

## 詳細

### 1. PR CI の時間（`#1518`、実測 `975s` vs `≤ 300s`）

`budget-inputs-50423803454/ci-jobs/*.json` に `sh scripts/ci/ci-critical-path.sh` を再実行し `975` を完全再現した（中央値は `50389984801` の `970s` と `50294627499` の `980s` の平均、最小 `836s`、最大 `2641s`）。
前日 `50201387140`（`611s`）は `build → parser-fmt-manuscripts` 7 回、`scripts-macos` 5 回、`wasm` 4 回、`visual` 2 回、`verapdf` 2 回だったのに対し、`50423803454` では `build → parser-fmt-manuscripts` 16 回（`tests-driver-a` 8、`tests-rest-a` 5、`tests-rest-b` 2、`tests-driver-b` 1）、`wasm` 4 回に集中した。

| ジョブ | 中央値 | 最小〜最大 | 主なステップ内訳（中央値）と根拠 |
| --- | ---: | ---: | --- |
| `wasm` | 653.0s | 309〜2575s | `golem.wasm` 139s、`Wait native list` 78s（最大 1744s：`outputs` 待ち、`50270352014` で確認）、PDF/diag 54s、`node:wasi` 47.5s、復元 25.5s |
| `build (arm, tests-rest-b)` | 622.0s | 353〜883s | テスト 253.5s（`50397557693`: `golem-cli-test` 151s、`golem-lsp-test` 37s）、`cabal build` 81s、`emet C API` 72.5s、`sofel C API` 36s、復元 24s |
| `build (x86, tests-driver-a)` | 582.0s | 299〜1000s | テスト 207.5s（`50397557693`: `golem-driver-pdf-test` 477s、`golem-driver-cli-test` 351s、`global` 55s）、`emet C API` 86s、`cabal build` 57.5s、復元 22s |
| `build (arm, tests-driver-a)` | 551.5s | 290〜1003s | テスト 213.5s（`50397557693`: `pdf` 352s、`cli` 240s、`global` 33s）、`emet C API` 69.5s、`cabal build` 68.5s、`sofel C API` 36s、復元 25s |
| `build (x86, tests-rest-a)` | 534.5s | 257〜991s | テスト 167.5s、`emet C API` 86.5s、`cabal build` 69s、復元 23s（`50397557693` のスイート合計は 38s で、PR 平均との差は `cabal build` 並列競合かランナー差と推測） |
| `build (x86, tests-rest-b)` | 504.5s | 347〜821s | `tests-rest-b` 全般（`golem-cli-test` 等）。`50397557693` は `peg-hs` SSL timeout で失敗 |
| `visual` / `verapdf` | 454 / 453s | 276〜2380 / 111〜2238s | 大半が `outputs` 成果物待ち（`visual` 429s、`verapdf` 370s）。実処理は `visual` ~25s、`verapdf` ~68s |
| `scripts-macos` | 441.5s | 326〜503s | `run-all.sh` 424.5s（`50397557693`: `scripts/ci/test.sh` 385s、`scripts/release/test.sh` 105s）、checkout 10s |
| `parser-fmt-proofs / eval` | 339.0s | 287〜428s | `n=17`。Haskell/Lean 比較 210s、`emet` 87s。`d6d0ee657` で既に matrix から除去済み（`.github/workflows/parser-fmt-proofs.yml:28`） |
| `build (x86, outputs)` | 343.0s | 231〜769s | `emet` 88s、`cabal build` 65.5s、visual PDF 62s、wasm list 24s、復元 22s、PDF/A 11s |
| `editors-lsp` | 295.0s | 79〜1790s | `Wait for golem` 277s。実処理は ~14s |
| `parser-fmt-manuscripts (arg)` | 38→151s | 38〜191s | `50297605522` の `8.57s` から `50298650722`（`impl/root-0732-normal-typesetting`）で `131.49s`（60 tests）に急増 |
| `changes` / `ci` | 32.0 / 36.5s | 23〜40 / 24〜61s | `changes` は checkout 14s + 各種検査。`ci` は warning 走査 27s（`ADR 0245`） |

**ADR と性能調査との照合**:
- `docs/adr/0416` 採択時の `golem-driver-test` 全体は 131.68s だったが、`50397557693` では `pdf+cli+page+output+global+parallel` の単純和が arm 829s/x86 1163s へ膨張している。`docs/research/2026-12-18-typesetting-performance-profile.md`（P2）の `pdf.layout` 悪化（`2.899s → 34.878s`：`pruneLayer` の $O(K^2)$ `Eq` 比較、`fitting` の $O(L^2)$ 連結、`putLineKeeping` の $O(S^2)$ 連結）および `suite-limits.tsv` の `root-0732`/`root-0733` 上限引き上げ（`7d0e4e099`、`1726bf181`、`e6a0f0a96`、`3354f1494`）と整合する。
- `fetch-emet.sh:198-200` は `downloads-build` キャッシュがあっても毎レッグ `cargo rustc --release` を実行するため、14 レッグすべてで 69.5〜88s 消費している。`fetch-sofel.sh:40,112-113` は `aarch64-unknown-linux-gnu` のリリース成果物 SHA が空のため arm 6 レッグで毎回 Rust ビルド（36s）が走る。ただし `docs/adr/0243` I6 が `third_party/` 展開ツリーのキャッシュを禁じている。
- `ADR 0392`、`0395`、`0416` は「検査を減らさず 300s 以内」を掲げるが、`changes` (32s) + `ci` (36.5s) だけで固定費 68.5s があり、`build` 残り枠は 231.5s、`scripts-macos`（441.5s）と `wasm`（653s）は現状単体で予算を超えている。`cache-dist` は `ci` の `needs` 外なので臨界経路外（`ADR 0416` I3）。

### 2. テストの skip（`#1721`、実測 `76` 件 vs `≤ 0`）

`scripts/ci/test-skips.sh:57` は `--status completed` を選ぶため、`50397557693`（`failure`）を対象とし、x86 `tests-rest-b` の `peg-hs` SSL timeout 途中終了で 76 件を計上した（緑 `50385666897` は両 `tests-rest-b` で各 1 件＝計 77 件）。
全内訳を下表に示す。

| ジョブ | 件数 | テスト名と理由 | 該当箇所 | 分類 |
| --- | ---: | --- | --- | --- |
| `build (arm, tests-rest-b)` | 1 | `no Japanese locale is installed`（緑 main は x86 も含め計 2） | `modules/golem-font/test/Main.hs:118,136` | ロケール不足 |
| `scripts-linux` | 3 | `safari-versions: plutil is of macOS` | `scripts/ci/test.sh:5083,5107` | OS 専用（macOS） |
| `scripts-macos` (`ci/test.sh`) | 23 | `suite-timeout (no timeout command)` | `scripts/ci/test.sh:1229` | ツール不足 |
| `scripts-macos` (`ci/test.sh`) | 16 | `apt-install (no timeout command)` | `scripts/ci/test.sh:1602` | ツール不足 |
| `scripts-macos` (`ci/test.sh`) | 4 | `pdf-fonts.sh: qpdf or jq is not installed` | `scripts/ci/test.sh:1929` | ツール不足 |
| `scripts-macos` (`ci/test.sh`) | 5 | `pdf-text.sh: pdftotext is not installed` | `scripts/ci/test.sh:1964` | ツール不足 |
| `scripts-macos` (`ci/test.sh`) | 7 | `legacy-eh: no node with --experimental-wasm-legacy-eh` | `scripts/ci/test.sh:4467` | ツール不足 |
| `scripts-macos` (`ci/test.sh`) | 5 | `run-tests: P2, P3 and P4 (no node)` | `scripts/ci/test.sh:4868` | ツール不足 |
| `scripts-macos` (`ci/test.sh`) | 2 | `fetch-chromium.sh: SHA-256 checked on x86-64 Linux only` | `scripts/ci/test.sh:5033` | OS 専用（Linux x64） |
| `scripts-macos` (`ci/test.sh`) | 2 | `fetch-deno.sh: SHA-256 checked on x86-64 Linux only` | `scripts/ci/test.sh:5033` | OS 専用（Linux x64） |
| `scripts-macos` (`ci/test.sh`) | 6 | `fetch-chromium, fetch-deno: x86-64 Linux archives, zip needed` | `scripts/ci/test.sh:5077` | OS 専用（Linux x64） |
| `scripts-macos` (`release/test.sh`) | 1 | `Claude Code 2.1.322 is not installed`（`GOLEM_REQUIRE_CLAUDE` 未設定） | `scripts/release/test.sh:636` | ツール不足 |
| `scripts-macos` (`release/test.sh`) | 1 | `build-linux: ghcup bootstrap in Alpine (no Docker)` | `scripts/release/test.sh:1846` | ツール不足（Linux/Docker） |

`ci.yml:1387` が `scripts-macos` に `PATH: /usr/bin:/bin:/usr/sbin:/sbin` を固定しているため、Homebrew ツール（`node`、`qpdf`、`pdftotext`、`timeout`）があっても検出されない。

### 3. 列挙の範囲の和の時間（`#1576`、`26.73s` / `38.81s` vs `≤ 30s`）

| 実行（種別 / コミット） | クラウド | `DEPTH` | `KEEP` | `LINES` | `JLReq` | `NOBREAK` | `CITE` | `JOINED` | `TABLE` | 和（または max） |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `enum.yml` `49563104445` | AWS | 0.62 | 1.56 | 5.92 | 5.16 | 0.77 | 3.33 | 5.10 | 0.78 | 23.24s |
| `enum.yml` `49757324218` | AWS | 0.61 | 1.50 | 6.35 | 4.87 | 0.77 | 3.33 | 5.14 | 0.80 | 23.37s |
| `enum.yml` `49943105355` | Azure | 0.50 | 1.11 | 4.87 | 3.73 | 0.77 | 2.99 | 4.57 | 0.59 | 19.13s |
| `enum.yml` `50173761375` | Azure | 1.63 | 1.14 | 5.39 | 3.78 | 0.70 | 3.02 | 4.66 | 0.61 | 20.93s |
| `enum.yml` `50401680522`（`0846717c1`） | Azure | 1.50 | 1.06 | 5.03 | 3.50 | 0.64 | 2.84 | 4.35 | 0.56 | 19.48s |
| `budget.yml` `49958214515` | （未取得） | - | - | - | - | - | - | - | - | 25.625s（max 6.3） |
| `budget.yml` `50201387140`（`256f91f9a`） | Azure | - | - | - | - | - | - | - | - | **38.81s**（max 9.28） |
| `budget.yml` `50423803454`（`0846717c1`） | Azure | - | - | - | - | - | - | - | - | **26.73s**（max 6.23） |

揺らぎと増分の要因は次の 3 点である。
1. **単一ランナー計測と CPU ばらつき**: `budget.yml` は 1 台の Azure ランナーで 4 回反復するため、[ADR 0286](../adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) が採った「4 ジョブの中央値」と乖離している（`docs/budgets.md:27-28` も言及）。`budget-check` 全体時間も `50423803454` の `233s` に対し `50201387140` は `334s`（1.43 倍）で、和の比（`38.81 / 26.73 = 1.45` 倍）および最大範囲の比（`9.28 / 6.23 = 1.49` 倍）と一致する。同一コミットの `enum.yml` `50401680522`（`19.48s`）との +37% 差も Azure 仮想マシン SKU 差と推測される。
2. **列挙件数の純増**: `root ADR 0654/0655/0656` の追加で `GOLEM_ENUM_DEPTH` が `0.50s` → `1.50s`（+1.0s、3 倍）に伸び、P2 の `Paginate` 悪化も上乗せされた。
3. **重複計測**: `docs/budgets.md:21-22` は 2 行でそれぞれ `for i in 1 2 3 4; do sh scripts/ci/enum-timings.sh` を呼ぶため、`budget.yml` は計 8 回実行している。

### 4. Actions キャッシュ合計（`#1651`、`4.98 GB` → 現在 `7.06 GB`）

`budget.yml` 記録は `10,073,394,221`（`49767878953`）→ `8,470,988,054`（`49958214515`）→ `5,043,363,365`（`50201387140`）→ `4,979,451,664`（`50423803454`）だが、調査時点のライブ API 集計は **`7,056,936,269` bytes（37 件）**である（`refs/heads/main` 33 件 **`5,066,711,361` B**、`refs/pull/1722/merge` 4 件 **`1,990,224,908` B**。PR #1722 は `06:05:40Z` マージ済みで `pr-caches.yml` 削除待ちのタイミングと推測）。

- `main` の `dist-` が [ADR 0228](../adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) 時点比で約 2 倍化（`dist-Linux-ARM64` 546→1078 MB、`dist-Linux-X64` 343→782 MB、`dist-wasm` 117→268 MB）。
- `pr-caches.sh:36` の上限 `9 GB` に対する余裕は `3.93 GB`（PR 1 本 ~`1.99 GB` で**約 2 本分のみ**）。開 PR が 3 本以上同時ビルドされた場合や、ツールチェーン更新で `ghc-wasm`（1.21 GB）が新旧二重化した場合、さらに `pr-caches.yml` 実行ラグで 10 GB を容易に再超過する。

## 改善案比較

### PR CI 時間（`#1518`）

| 案 | 区分 | 期待削減秒数（推測含む） | 難易度 | 副作用 | 必要な ADR 単位 |
| --- | --- | ---: | --- | --- | --- |
| A1. `2026-12-18` 調査の `Paginate` 最適化（`fitting` / `State` / `pruneLayer`） | 短期 | `pdf/cli-test` と `arguments` を大きく削減（推測 100〜250s） | 低〜中 | 順位タイブレーク検証が必須 | 性能修正 ADR（1 本） |
| A2. `parser-fmt-manuscripts (arguments)` の `0732` 後 16× 回帰（`8.57s → 131〜191s`）調査と並列化／最適化 | 短期 | 90〜140s（`build` 後段の直列部分） | 低 | なし（テスト維持） | 調査→A1 と同時または小 ADR |
| A3. `emet` / arm `sofel` をリリース成果物（SHA 検証付き）で配布または CI 用 artifact 化（1 回ビルド→全レッグ配布） | 中期 | `emet` 70〜88s + arm `sofel` 36s（`build` 上限 100s+ 削減） | 中 | `emet`/`sofel` リリース手順増、`ADR 0243` I6 整合（artifact 経路なら I6 抵触なし） | [ADR 0659](../adr/0659-embed-tett23-emet.md)/0581 補足 ADR（1 本） |
| A4. `golem-driver-pdf-test`、`golem-driver-cli-test`、`golem-cli-test` の再分割（`tests-driver` 3〜4 分割、`tests-rest-b` 分割） | 中期 | テスト実行 120〜200s（`build` 脚均衡化） | 中 | ランナー数増、Actions 消費増、`suite-limits.tsv` 更新 | `ADR 0416` 補足 ADR（1 本） |
| A5. `outputs` からの artifact 先出し（`wasm-native-list` 等を別レッグ化し `wasm`/`visual`/`verapdf` 待機を短縮） | 中期 | `wasm`/`visual`/`verapdf` 待機 60〜150s（外れ値軽減） | 低〜中 | ランナー 1 台増（`cabal build golem` 重複） | `ADR 0395` 補足 ADR（1 本） |
| A6. `scripts-macos`（441.5s）を `ci/test.sh` の OS 固有検査のみに絞る or 分割 | 中期 | 200〜350s（`scripts-macos` を 100〜200s へ） | 低 | Linux で重複実行済み項目の削除のみなら検査欠損なし | `#1721` と統合 ADR（1 本） |
| A7. `wasm`（実処理 ~280s）と `changes` (32s) / `ci` (36.5s) の並列化と予算見直し | ADR 変更 | `ci` 300s の現実性確保（例: `ci` 目標維持なら `wasm` 毎晩化 or 予算 420〜480s へ再定義） | 低〜高 | `wasm` 毎晩化は `ADR 0219`/`0199` 変更（PR 検出遅れ）。`budgets.md` のみの改定不可 | メンテナー判断 ADR（1 本） |

> **到達見込み**: A1〜A6 をすべて実施しても、`changes` (32s) + `build` 最小固定費（復元+compile+test 約 180〜230s）+ `ci` (36.5s) ≒ **250〜300s**、`wasm` 単体（復元 25 + build 139 + 実行 101 = **265s**）+ 68.5s = **333.5s** となる（推測）。したがって **300s 厳守には A7（`wasm` 等のさらなる短縮と分離または予算値の再定義）が不可欠**。

### テストの skip（`#1721`、`76 → 0`）

| 案 | 対象件数 | 内容 | 欠点と留意点 |
| --- | ---: | --- | --- |
| B1. `tests-rest-b`（x86/arm）に日本語ロケール導入＋`GOLEM_REQUIRE_LOCALES=1` | 1（緑時 2） | `ci.yml:790-798` の `env` 脚と同様に `sudo locale-gen ja_JP.UTF-8 ja_JP.EUC-JP` | 追加数秒のみ、`main`、PR とも即時 0 件化可能 |
| B2. OS 専用テストを実行対象 OS 限定（Linux のみ／macOS のみ）へ分離し、反対 OS では「別ジョブ担当」として実行リストから外す | 13（Linux 3 + macOS 10） | `safari-versions`（3）を macOS 専用テスト、`fetch-chromium`/`fetch-deno`（10）を Linux 専用テストに分離 | `scripts/ci/test.sh` のテスト総数解釈の明文化と ADR が必要 |
| B3. `scripts-macos` に必須ツール（`coreutils`/`qpdf`/`poppler`/`node`）と `PATH` を設定し `GOLEM_REQUIRE_CLAUDE=1` を検討 | 62（ツール 60 + release 2） | ただし `ADR 0009` 等の最小 PATH 方針と衝突、`Docker`/`Claude` の macOS 導入コスト大 | 推奨は **B2 拡張**: macOS 固有の挙動だけ検証し、Linux 共通テスト（60 件）は `scripts-linux` に一元化して `scripts-macos` 時間も劇的短縮 |

### 列挙の範囲の和の時間（`#1576`、`26.73s` / `38.81s` → 安定 `< 25s`）

- **C1（短期）**: A1 の `Paginate` 最適化で `GOLEM_ENUM_DEPTH`（`1.50s`）と全体割り当てを削減する。
- **C2（短期、計測整合）**: `budget.yml` の `enum-timings.sh` を 1 度だけ 4 回回して結果を 2 行で共有し、さらに `ADR 0286` に合わせて「4 ジョブ並列の中央値」か、複数日／複数回の中央値（または `runner-cloud` 記録とログへのテーブル出力）へ変更し、単発の遅い Azure VM による誤違反（`38.81s`）を解消する。
- **C3（中期、不足時）**: C1 後も 25s 付近に残る場合は、`GOLEM_ENUM_LINES_DEPTH`（`5.03s`）と `GOLEM_ENUM_JOINED_DEPTH`（`4.35s`）を中心に `ADR 0281` の 4 の順で重複入力排除とキャッシュ共有をする。

### Actions キャッシュ合計（`#1651`）

- `pr-caches.sh:36` の上限 `9 GB` は維持しつつ、`main` 側の定常 5.07 GB を圧迫する `dist-Linux-ARM64`（1078 MB）と `dist-Linux-X64`（782 MB）の膨張理由（`cabal build all` や不要成果物の混入）を点検し、`main` 側で `ghc-wasm` 等の旧版残存を定期検査する。また `budget.yml` で PR マージ直後の削除ラグを区別できるよう `by_ref` 内訳をログ出力すると誤診断を防げる。

## 推奨ロードマップ（優先順と ADR 分割案）

1. **P0（即時、最大波及）**: `Paginate` 高速化＋`parser-fmt-manuscripts (arguments)` 回帰修正（A1 + A2 + C1、1 ADR）。`#1518` と `#1576` の双方を同時に改善する。
2. **P1（小工数、確実）**: `tests-rest-b` への日本語ロケール導入（B1）と、`scripts-linux`/`scripts-macos` の OS 固有検査分離（B2 + B3 の一元化案 = A6、1 ADR）。`#1721` の 0 件化と `#1518` の `scripts-macos` 下限撤廃を同時達成する。
3. **P2（`build` 構造改善）**: `emet` と arm `sofel` の 1 回ビルド化（A3、1 ADR）と、`tests-driver`/`tests-rest-b` 再分割＋`outputs` 分離（A4 + A5、1 ADR）。あわせて `test-skips.sh:57` の `--status completed` 仕様（失敗実行で件数が欠ける点）の是非を確認する。
4. **P3（計測安定化、最終整合）**: `budget.yml` の `enum-timings.sh` 共通化と多ランナー化（C2、1 ADR）と、`dist-*` 容量増加点検（`#1651`）。最後に P0〜P2 後の実測 20 回で `ci-critical-path.sh` を再計測し、300s 超過が残るなら `wasm` 扱いまたは予算値再定義（A7、メンテナー判断 ADR）を起案する。

## 再現と残る問い

```sh
# 1. #1518 の 975s 再現（budget 50423803454 artifact 展開後）
sh scripts/ci/ci-critical-path.sh "$DIR/budget-inputs-50423803454/ci-jobs"/*.json
# 2. #1721 の 76 件再確認（main ci.yml 50397557693）
gh run view 50397557693 --json jobs
# 3. #1651 の最新キャッシュ内訳
gh api --paginate 'repos/tett23/golem/actions/caches?per_page=100'
```

残る問い: ① `budget.yml` `50201387140` の範囲別の実測時間と VM CPU 型番（`budget-check` が出力を保存しないため未取得）、② `50298650722`（`root ADR 0732`）での `arguments` 60 件が 8.57s → 131.49s に増えた個別プロファイル、③ `dist-Linux-ARM64` が 546 MB → 1078 MB に増えた内訳。

## 参考文献

- **P1**: GitHub Actions `budget.yml` run `50423803454`（`0846717c1`, artifact `17283177194` と `17282962560`）、`50201387140`（`256f91f9a`, artifact `17183589474` と `17185986073`）、`49958214515`（`cb2b834e8`）、2026-12-19 取得。
- **P2**: Golem、`docs/research/2026-12-18-typesetting-performance-profile.md`（`6ba6ce1fd`、2026-12-18）。
- **P3**: GitHub Actions `ci.yml` main run `50397557693`（`0846717c1`）、`50385666897`（`853aa9b19`）、`enum.yml` run `49563104445`、`49757324218`、`49943105355`、`50173761375`、`50401680522`、2026-12-19 取得。
- **P4**: Golem、`.github/workflows/ci.yml`、`.github/workflows/budget.yml`、`.github/workflows/parser-fmt-proofs.yml`、`docs/budgets.md`、`scripts/ci/ci-critical-path.sh`、`scripts/ci/test-skips.sh`、`scripts/ci/enum-timings.sh`、`scripts/ci/pr-caches.sh`、`scripts/ci/test.sh`、`scripts/release/test.sh`、`scripts/fetch-emet.sh`、`scripts/fetch-sofel.sh`、`scripts/ci/suite-limits.tsv`、`modules/golem-font/test/Main.hs`（`d0f9971b7`）。
- **P5**: Golem ADR `0228`、`0243`、`0281`、`0286`、`0392`、`0395`、`0416`、`0532`、`0735`（`d0f9971b7`）、Open Issues `#1518`、`#1576`、`#1651`、`#1721`。
- **P6**: GitHub REST API `repos/tett23/golem/actions/caches`、`gh pr list --state open`、`gh pr view 1722`（2026-12-19T06:10Z 取得）。
