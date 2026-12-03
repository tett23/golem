# ADR 0520: CI で見張りが止めるときに、すべての Haskell のスレッドの状態を残す

Status: superseded-pending [{"part":"実装すること の CI の cabal.project.local","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"},{"part":"文書","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"},{"part":"受けいれ条件","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"},{"part":"トレードオフ","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"}]

## 文脈

CI で、テストのスレッドが一本だけ戻らず、見張りが 300 秒でスイートを止める止まりが起きている。
2026-12-03 に `gh run list` で集めたところ、2026-11-30 から 12-03 の CI の 432 回の実行のうち、見張りか 600 秒の打ち切りで止まったものが 4 件あった（集計の記録はコミットしていない）。
内訳は、golem-cli-test（aarch64）が 2 件、golem-driver-pdf-test（x86_64）が 1 件、golem-driver-output-test（aarch64、見張りが無かった時期の 600 秒の打ち切り）が 1 件で、main では起きていない。

見張り（[root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md)、[root ADR 0501](0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md)）は、止める前に、子のプロセスと OS のスレッドの状態を書く。
これで、子のプロセスの回収と、遅くなっただけという説明は外せた。
しかし、Haskell のどのスレッドが、どの MVar か BLACKHOLE で止まったかは、OS のスレッドの状態からは決められない。
最も確からしい原因は、GHC のランタイムの不具合（起動の直後に同時に評価した共有の値で、待っているスレッドの起こしが失われる、[GHC #28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001) の系統）だが、確度は中から低である。

メンテナーは、2026-12-03 に、止まった場所の証拠を CI で残すと決めた。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）と CI のログで、次のことを確かめた。

- 止まりの形：
  - PR #1395 の arm の tests-rest-b の golem-cli-test（job 143942400668）では、main のスレッドが `futex_do_wait`、IO マネージャーが `ep_poll`、走っていたのは見張りの一本だけで、子のプロセスは無かった。
  - PR #1401 の x86 の tests-driver-a の golem-driver-pdf-test（job 143963593335）でも、同じ形だった。
    止まったテストは、メモリーの中で組むだけで、子のプロセスを起動しない。
  - どちらも、スイートが始まって 1 秒以内に始まったテストで起きた。
- 見張りは golem-test-support の C のコードで、Haskell の `watchTests` が各テストの前に始める（[Watchdog.hs#L61](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-test-support/src/Golem/TestSupport/Watchdog.hs#L61)、[#L81-L88](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-test-support/src/Golem/TestSupport/Watchdog.hs#L81-L88)）。
  見張りは、`pthread_create` で作った Haskell の外の OS のスレッドで、上限を超えると `abort()` を呼ぶ（[golem_watchdog.c#L287](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-test-support/cbits/golem_watchdog.c#L287)、[#L318](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-test-support/cbits/golem_watchdog.c#L318)）。
- [root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md) は、同じ系統の止まりを、debug の RTS でリンクしても 2,400 回中 8 回再現したと記録した（0207 の 77 行）。
  `+RTS -Ds` のトレースでは再現しなかった（同じ表の 78 行）。
- GHC 9.10.3 で `nm -g` を見ると、`printAllThreads` は debug の RTS（`libHSrts-1.0.2_debug.a`、`_thr_debug.a`）にだけあり、通常の RTS（無印と `_thr.a`）には無い。
  インストールされたヘッダーには宣言が無い。
- GHC 9.10.3 の `RtsAPI.h` は、`rts_pause` を、RTS のワーカーでない OS のスレッドから呼んでよいとする（`RtsAPI.h` の 350-367 行）。

## 実装すること

- golem-test-support に、cabal のフラグ `debug-rts`（既定は無効）を足す。
  フラグを有効にすると、見張りの C のコードは、`extern void printAllThreads(void);` を自分で宣言し、止める前に呼ぶ。
  フラグが無効なら、今と同じに動く。
- 呼ぶ順は、`rts_pause` で RTS を止め、`printAllThreads` を呼び、`abort()` に進む。
  `rts_pause` が 10 秒で戻らなければ、一覧を書かずに `abort()` に進む。
  見張りは、`rts_pause` を呼ぶ前に、10 秒の後に `abort()` するもう一つの時計を掛けておく。
- フラグを有効にしたときは、見張りを使うスイートを `-debug` でリンクしないとリンクが落ちるので、二つを一緒に有効にする。
  CI は、`cabal.project.local` に、`constraints: golem-test-support +debug-rts` と、見張りを使う各スイートの `ghc-options: -debug` を書いてビルドする。
  ローカルの開発と、リリースの成果物は、フラグを有効にしない。
- 見張りが止めたときのログに、Haskell のスレッドの一覧（スレッドの番号、状態、止まっている理由）が出るようにする。
- 次に止まりが起きたら、その一覧を `docs/research/` の止まりの調査に足し、原因と対策を別の ADR で決める。

### 文書

- 仕様書のテストの節と、開発者向けのマニュアルの CI の章に、CI では debug の RTS で見張りのスイートを組むことを書く。

## 実装しないこと

- 止まりの原因を、この ADR で直すこと。
- リリースの成果物を debug の RTS で組むこと。

## 不変条件

- I1: フラグ `debug-rts` を有効にしたスイートで見張りが止めると、標準エラーに、0501 の一覧に続けて、Haskell のスレッドの一覧が出る（`rts_pause` が 10 秒で戻らないときは、一覧なしで止まる）。
- I2: フラグを無効にしたスイートの動きと出力は、この ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| フラグを有効にし、上限を 2 秒にして 3 秒眠るテスト | Haskell のスレッドの一覧が出て、正常でない終了コード | I1 |
| フラグを無効にした同じテスト | 0501 の一覧だけ（今と同じ） | I2 |

## 受けいれ条件

- A1: CI のテストのジョブで、見張りのスイートが debug の RTS でリンクされていることを、ビルドのログで確かめる。

## テスト設計

golem-test-support のテストに、`root ADR 0520 I1` を名前に入れたテストを足し、フラグを有効にした CI のジョブで走らせる。
見張りの子のプロセスとしてテストを走らせ、標準エラーを読む形は、0501 のテストに倣う。
I2 は、フラグを無効にした今のテスト（0501 のもの）が、今のまま通ることで確かめる。
A1 は、実装のプルリクエストの CI のログで確かめる。

## トレードオフ

debug の RTS は遅いので、CI の見張りのスイートの時間が延びる。
延びた分は、スイートの時間の上限（[root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)）を、0292 と [root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md) の手順で決め直して受け入れる。
debug の RTS で止まりの頻度が変わる見込みもあるが、0207 の記録では、debug の RTS でも再現した。

## 参考文献

- [root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md)
- [root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)
- [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)
- [root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)
- [root ADR 0501](0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md)
- [GHC #28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001)
