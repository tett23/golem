# 予算の一覧

この文書は、Golem の ADR が決めた予算を一か所に並べる。
予算とは、変更を重ねても守りつづける数値の上限である（テストの時間、キャッシュの量など）。
予算を決めるのは ADR で、この一覧はその写しである。
一覧と ADR が食い違うときは ADR が正であり、一覧を ADR に合わせる。
予算を変えるときは ADR を書き、同じ変更でこの一覧も直す。

この一覧には、一回きりの受けいれ条件を載せない。
受けいれ条件は、ある変更の前と後を比べる条件で、変更が入った後は確かめなおさないからである。
製品の振る舞いの上限（表のセルの数の上限など）も、CI で測る予算ではないので載せない。

## 計測のコマンドで確かめる予算

次の表の予算は、計測のコマンドで確かめる。
計測のコマンドは、リポジトリのルートで動かすと、標準出力の最後の行に一つの数を出す。
表の形は、グローバルの `conformance-audit` スキルの決まりに従う。

| 名前 | 指標と単位 | 比較 | 値 | 計測のコマンド | ADR |
| --- | --- | --- | --- | --- | --- |
| 列挙の範囲ごとの時間 | 範囲ごとの壁時計の秒の、4 回の中央値のうち最大のもの | `<=` | 10 | `sh scripts/ci/enum-timings.sh --max-area` | [ADR 0281](adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md) 2、[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) 3、[root ADR 0750](adr/0750-stabilize-enum-budget-and-audit-cache-growth.md) |
| 列挙の範囲の和の時間 | すべての範囲の壁時計の秒の和の、4 回の中央値 | `<=` | 30 | `sh scripts/ci/enum-timings.sh --sum` | [ADR 0281](adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md) 2、[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) 3、[root ADR 0750](adr/0750-stabilize-enum-budget-and-audit-cache-growth.md) |
| Actions のキャッシュの合計 | バイト | `<=` | 9999999999 | `sh scripts/ci/cache-usage.sh` | [ADR 0228](adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) I5 |
| プルリクエストの CI の時間 | `build` を省かなかった直近 20 回の `ci.yml` の、依存をたどった最も長い道の秒の中央値 | `<=` | 300 | `sh scripts/ci/ci-critical-path.sh` | [ADR 0392](adr/0392-budget-the-pull-request-ci-at-five-minutes.md)、[ADR 0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md) A1 |
| テストの skip | `build` を省かなかった直近の完了済み `ci.yml`（`main`）における `build` ジョブ群、`scripts-linux`、および `scripts-macos` のテストスキップ件数の合計 | `<=` | 0 | `sh scripts/ci/test-skips.sh` | [root ADR 0735](adr/0735-budget-zero-test-skips.md) A1 |
| 色分けのコードの大きさ | `golem-highlight` のオブジェクトのコードとデータの合計の MB（10^6 バイト） | `<=` | 13 | `sh scripts/ci/highlight-size.sh` | [root ADR 0856](adr/0856-colour-code-with-peg-hs-grammars.md) 4、A7 |
| 長い段落の組版時間（n=100） | 1024 文字 × 100 行の単一段落（`examples/driver/languages` 形式）の `pdf.prepare` 壁時計秒（ウォーム 3 回の中央値） | `<=` | 5.0 | `sh scripts/ci/long-paragraph-timings.sh --prepare-n100` | [root ADR 0766](adr/0766-budget-long-paragraph-typesetting-time.md) A1 |
| 長い段落の組版時間比（n=100 / n=50） | 1024 文字 × `n` 行の単一段落における `n=100` と `n=50` の `pdf.prepare` 壁時計秒の中央値比 | `<=` | 2.5 | `sh scripts/ci/long-paragraph-timings.sh --prepare-ratio` | [root ADR 0766](adr/0766-budget-long-paragraph-typesetting-time.md) A2 |
| 長い段落のヒープ割当比（n=100 / n=50） | 1024 文字 × `n` 行の単一段落における `n=100` と `n=50` の `+RTS -s` ヒープ総割当バイト中央値比 | `<=` | 2.5 | `sh scripts/ci/long-paragraph-timings.sh --alloc-ratio` | [root ADR 0766](adr/0766-budget-long-paragraph-typesetting-time.md) A3 |

列挙の二つの予算は、[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) では CI の x86-64 の 4 つのジョブの中央値で判定する。
`.github/workflows/budget.yml` では `measure-enum` が 4 ランナーで各 1 回ずつ `scripts/ci/enum-timings.sh` を実行し、`measure` が `--median` の結果を `GOLEM_ENUM_MEDIAN_FILE` として渡す（[root ADR 0750](adr/0750-stabilize-enum-budget-and-audit-cache-growth.md)）。
`GOLEM_ENUM_MEDIAN_FILE` が未設定の手元実行では、`enum-timings.sh` を直接実行して同じ形式の数値を出す。
和の中央値は、回ごとの和の中央値であり、範囲ごとの中央値の和ではない（[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) の M2）。
キャッシュの予算は、[ADR 0228](adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) では「10 GB の下にある」と書かれており、ちょうど 10 GB（10^9 バイトの 10 倍）は予算を超える。
一覧の比較は `<=` か `>=` に限るので、表の値は 10 GB より 1 バイト少ない 9999999999 バイトとする。
単位をバイトにしたのは、GB の小数の丸めを避けるためである。
プルリクエストも `dist-newstyle` を保存するので、`pr-caches.yml` が、キャッシュの合計が 9 GB を超えたときに開いているプルリクエストの `dist-` のキャッシュを古いものから消し、予算との間に 1 GB を残す（[ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md) の I3）。
プルリクエストの CI の時間の計測のコマンドは、GitHub の API を `gh` で読むので、ネットワークと `gh` の認証が要る（[ADR 0392](adr/0392-budget-the-pull-request-ci-at-five-minutes.md)）。
キャッシュの合計とプルリクエストの CI の時間の計測のコマンドは、手元では GitHub の API を `gh` で読む。
`.github/workflows/budget.yml` の計測のジョブはトークンを持たないので、前のジョブが API の応答や集計結果をファイルに書き、計測のコマンドは環境変数 `GOLEM_CACHE_USAGE`、`GOLEM_CI_JOBS_DIR`、`GOLEM_CI_SKIPS_FILE`、および `GOLEM_LONG_PARAGRAPH_FILE` の指すファイルから読む（[root ADR 0706](adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)、[root ADR 0735](adr/0735-budget-zero-test-skips.md)、[root ADR 0766](adr/0766-budget-long-paragraph-typesetting-time.md)）。

## 手元のマシンで測る予算

次の予算は、M1 Max の壁時計、命令数、メモリで決めたので、CI では確かめない。
シートか本の全体の組版か、言語サーバーを、速さに関わる形で変えたときに、手元で測る。
時間の予算は、空いたマシンで測る。
計測のコマンドは、最後の行に `median` と中央値の秒を出す。
`book-pdf.sh --measure` は、秒の後に命令数（10 億）の中央値も出し、その前の行に `golem build` の秒と命令数を出す。
`book-pdf.sh` は、変更を測らないとき、最後の行に最大 RSS を出す。

| 名前 | 上限 | 計測のコマンド | ADR | 最後の計測 |
| --- | --- | --- | --- | --- |
| シートだけの組版の時間 | 30 ページまでのシートで一文を直した後の `golem/sheetPdf` が、5 回の中央値で 2.5 秒 | `sh scripts/samples/sheet-pdf.sh --measure 5 <本のフォルダ> <シート>` | [root ADR 0830](adr/0830-build-only-the-open-sheet-in-the-language-server.md) A2、A3 | [2026-12-31](benchmarks/2026-12-31-sheet-pdf-time.md)：0.75 秒から 1.16 秒 |
| 起動した直後の一回目のシートの組版の時間 | `samples/chemistry` の 30 ページまでのシートで、起動した直後の `golem/sheetPdf` が、5 回の中央値で、6 秒に一緒に割り付けるシートの評価の CPU 時間を足した時間（`chapters/05.gm` は 7 秒、`chapters/04.gm` は 14 秒） | `sh scripts/samples/sheet-pdf.sh --first 5 <本のフォルダ> <シート>` | [root ADR 0872](adr/0872-set-the-open-sheet-before-the-whole-book-is-evaluated.md) A2、A3 | [2027-01-01](benchmarks/2027-01-01-first-sheet-pdf-time.md)：`chapters/05.gm` は 1.84 秒、`chapters/04.gm` は 4.80 秒 |
| 本の全体を組み直す命令数 | 『golem ユーザーマニュアル』で文字を足す、段落を足す、見出しを足す、図の幅を変えるとき、`golem/bookPdf` の命令数が、5 回の中央値で、同じ原稿の `golem build --target pdf --no-notices --source-map` の 45% | `sh scripts/samples/book-pdf.sh --measure 5 <変更> manual manual`（`<変更>` は `char`、`para-add`、`heading`、`figure`） | [root ADR 0896](adr/0896-reuse-the-last-build-of-a-book-in-memory.md) A1 | [2027-01-03](benchmarks/2027-01-03-book-pdf.md)：30.8% から 37.7% |
| 本の全体を組み直すメモリ | 『golem ユーザーマニュアル』の 16 の状態を組むあいだの `golem lsp` の最大 RSS が、5,000 MiB | `sh scripts/samples/book-pdf.sh manual manual` | [root ADR 0896](adr/0896-reuse-the-last-build-of-a-book-in-memory.md) A4 | [2027-01-03](benchmarks/2027-01-03-book-pdf.md)：3,820 MiB |
| 本の全体を組み直す時間 | 『golem ユーザーマニュアル』で 1 文字を足した後の `golem/bookPdf` が、5 回の中央値で 8 秒 | `sh scripts/samples/book-pdf.sh --measure 5 char manual manual` | [root ADR 0897](adr/0897-build-the-whole-book-in-the-language-server.md) A3 | 空いたマシンではまだ測っていない。ほかの作業が動いているときの値は [2027-01-03](benchmarks/2027-01-03-book-pdf.md) にある |

## テストと CI の中で強制する上限

次の上限は、テストや CI のスクリプトが、超えたときに止めるか落とすことで強制する。
数を一つ出す計測のコマンドが無いので、上の表には載せない。

| 名前 | 上限 | 強制するもの | ADR |
| --- | --- | --- | --- |
| 毎晩の列挙の和 | 時間を量る段とすべての範囲の段の和が 60 分。ジョブの上限は 90 分 | 60 分は `.github/workflows/enum.yml` の最後の段の `scripts/ci/enum-budget.sh judge`（実行ごとの和、[root ADR 0415](adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md) 3）、90 分は `timeout-minutes` | [ADR 0208](adr/0208-widen-lightweight-formal-methods.md) 4、[ADR 0281](adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md) 2、[ADR 0304](adr/0304-check-the-keep-options-up-to-4-elements-and-draw-5-every-night.md) |
| テストスイートごとの時間 | `max(10, ceil(2 × m))` 秒。m は main の直近 20 回の中央値。アーキテクチャと実行機のクラウドの組ごと。テストを足して伸びたスイートは、プルリクエストの CI の秒 t から `max(10, ceil(2 × t))` 秒 | `scripts/ci/suite-timeout.sh` と、組とスイートごとの値の表 `scripts/ci/suite-limits.tsv` | [ADR 0292](adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)、[ADR 0301](adr/0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)、[root ADR 0532](adr/0532-limit-suite-times-by-architecture-and-cloud.md) 1 |
| テストスイートの止まりの検出 | 600 秒 | `scripts/ci/suite-timeout.sh`（`SUITE_TIMEOUT` の既定） | [ADR 0292](adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md) |
| golem-pdf と golem-svg のテストの時間（ネイティブ） | CPU 60 秒、実時間 300 秒。時間の上限を付けるテストは、単独の CPU 時間で 10 秒以内 | `hangLimits` | [ADR 0091](adr/0091-cpu-time-limits-in-pdf-and-svg-tests.md) |
| golem-pdf と golem-svg のテストの時間（wasm32） | CPU 600 秒、実時間 1200 秒 | `hangLimits` の wasm32 の値 | [ADR 0388](adr/0388-widen-the-time-limits-of-tests-on-wasm32.md) I2 |
| golem-driver-pdf-test の止まりの検出 | 300 秒 | `hangTimeout` | [ADR 0237](adr/0237-raise-the-hang-time-outs-of-golem-driver-test-to-300-seconds.md)、[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) |
| golem-driver-page-test の止まりの検出 | 300 秒 | `hangTimeout` | [ADR 0237](adr/0237-raise-the-hang-time-outs-of-golem-driver-test-to-300-seconds.md)、[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) |
| golem-driver-output-test の止まりの検出 | 300 秒 | `hangTimeout` | [ADR 0237](adr/0237-raise-the-hang-time-outs-of-golem-driver-test-to-300-seconds.md)、[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) |
| golem-driver-cli-test の止まりの検出 | 300 秒 | `hangTimeout` | [ADR 0237](adr/0237-raise-the-hang-time-outs-of-golem-driver-test-to-300-seconds.md)、[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) |
| threaded のテストの見張り | `300 × GOLEM_RACE_TESTS` 秒 | ランタイムの外の見張りのスレッド | [ADR 0117](adr/0117-watchdog-outside-the-runtime-for-threaded-tests.md) |
| Alloy のモデルの CI | `models.yml` は 30 分。毎晩のジョブは 1 コマンド 5.5 時間、ジョブ 345 分 | 30 分は `.github/workflows/models.yml` の `timeout-minutes`。毎晩の 1 コマンドの 5.5 時間は `scripts/models/check.sh` の `TIMEOUT`（`.github/workflows/models-nightly.yml` が 19800 秒を渡す）。ジョブの 345 分は `models-nightly.yml` の `timeout-minutes` | [ADR 0242](adr/0242-run-the-heavy-commands-of-the-alloy-models-every-night.md) |
| CI の warning | 許可の一覧に無い warning が 0 行 | `scripts/ci/log-warnings.sh` と `scripts/ci/warnings-allowed.tsv` | [ADR 0245](adr/0245-keep-the-warnings-of-ci-at-zero.md) |
| 取得の `curl` の時間 | 1 回 120 秒。3 回まで試す | `FETCH_MAX_TIME` | [ADR 0243](adr/0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) |
