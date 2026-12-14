# CI の見張りが止めたスイートの、Haskell のスレッドの一覧

この文書は、CI で見張り（`watchTests`）がスイートを止めたときに、debug の RTS の `printAllThreads` が書いた Haskell のスレッドの一覧を集める。
一覧を残す仕組みは [root ADR 0520](../adr/0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) が決め、それを毎晩のワークフロー `debug-rts-nightly.yml` でだけ走らせることは [root ADR 0523](../adr/0523-run-the-debug-rts-suites-only-at-night.md) が決めた。
止まりの原因と対策は、記録が集まった後に別の ADR で決める。
新しい止まりを捕まえたら、この文書に節を足す。

## 2026-12-03、PR #1408 の x86_64 の golem-driver-pdf-test

### 記録の出どころ

この記録は、0520 の実装の PR #1408 の CI の一つの job から取った。
job は [144031400538](https://github.com/tett23/golem/actions/runs/47041358819/job/144031400538)（`build (ubuntu-24.04, tests-driver-a)`、コミット [03269d3](https://github.com/tett23/golem/commit/03269d31c993bbd7bfadd38bbf930f308ef68798)）である。
この job では、`cabal.project.local` の `ghc-options: -debug` で、golem-driver の全体が debug の RTS でリンクされていた。
ログは `gh api repos/tett23/golem/actions/jobs/144031400538/logs` で取り、次の事実はそのログの行から読んだ。

### 止まりの形

見張りは、スイートが走り始めてから 300 秒後に、テストが走っていないのにプロセスが終わらないとして止めた。
golem-driver-pdf-test は 05:21:18 に走り始め、見張りは 05:26:18 に次の行を書いた。

```text
watchdog: no test is running, and the last one ended 300 seconds ago (more than 300): the process has not exited
watchdog: the Haskell runtime last ran a thread 0.1 seconds ago
watchdog: no child process
```

続く OS のスレッドの一覧（[root ADR 0501](../adr/0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md)）では、24 本のうち 6 本の `ghc_worker` が `state R`（走っている）だった。
ほかの 18 本は `state S`（眠っている）で、wchan は 17 本が `futex_do_wait`、`ep_poll`、`poll_schedule_timeout.constprop.0` のどれか、1 本が `0` だった。
main のスレッド（`golem-driver-pd`）は `futex_do_wait` だった。
同じ job で同時に走った golem-driver-global-test は通った。
golem-driver-cli-test は、311 のテストがすべて通ったが、時間の上限の 50 秒を超えた（62 秒）ので失敗とされた。

### Haskell のスレッドの一覧

`printAllThreads` は、次のスレッドを書いた（スレッドの番号、名前、状態の順）。

| capability | スレッド | 名前 | 状態 |
| --- | --- | --- | --- |
| 0 | 63963 | spark evaluator | not blocked |
| 0 | 35 | なし | not blocked |
| 1 | 63958 | spark evaluator | not blocked |
| 1 | 10 | なし | not blocked |
| 2 | 63964 | spark evaluator | not blocked |
| 3 | 63957 | spark evaluator | not blocked |
| ほか | 2〜5 | IOManager on cap 0〜3 | blocked on an external call |
| ほか | 6 | TimerManager | blocked on an external call |
| ほか | 7 | なし | blocked on an STM operation |
| ほか | 8 | なし | blocked on an MVar |
| ほか | 36 | なし | blocked on an external call |

この一覧から、次のことが分かる。

- capability に載っていて止まっていないスレッドが 6 本あり、そのうち 4 本が spark の評価器だった。
- MVar を待つのは 1 本（8）、STM を待つのは 1 本（7）だけだった。
- 見張りが止めるまでの 300 秒の間、テストは一つも始まらず、終わりもしなかった。

### 前の記録との比べ

この止まりは、0520 が文脈に書いた前の 2 件の止まりと形が違う。
前の 2 件（PR #1395 の job 143942400668、PR #1401 の job 143963593335）では、走っていた OS のスレッドは見張りの一本だけだった。
この件では、6 本の `ghc_worker` が走っており、Haskell の側にも止まっていないスレッドが 6 本あった。

[root ADR 0207](../adr/0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md) の記録は、golem-emet-test の止まりが、テストが同じプロセスの中で同時に走るときだけ起き、debug の RTS でも 2,400 回中 8 回再現したと書いている。
この件も debug の RTS で起きたので、debug の RTS で止まりが消えないことは、0207 の記録と食い違わない。

[GHC #28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001) の報告は、0207 の要約（0207 の「GHC の issue」の節）によれば、ヌルのクロージャーを適用して落ちるか、ワーカーのスレッドが `stg_BLACKHOLE_info` で回り続けて止まる形である。
この件では 6 本の `ghc_worker` が走っていたので、回り続ける形とは食い違わない。
一方、0207 の止まりは CPU を使っておらず、この点で報告と違っていた。
また、報告は debug の RTS では再現しないとしているが、0207 の止まりもこの件も debug の RTS で起きた。
この件の報告との違いは、ほかに、x86_64 の Linux と GHC 9.10.3 で起きたことである（報告は aarch64 の macOS の 9.12.4 と 9.14.1）。
そのため、この件が #28001 の系統かどうかは、この一覧だけでは決められない。

ただし、この件は止まりでなく、次の節の遅いテストのリソースだった見込みが高い。

## 2026-12-03、debug-rts-nightly.yml の一回目の golem-driver-pdf-test

### 記録の出どころ

この記録は、[root ADR 0523](../adr/0523-run-the-debug-rts-suites-only-at-night.md) の実装の PR #1415 のブランチで動かした `debug-rts-nightly.yml` の実行 [47059508900](https://github.com/tett23/golem/actions/runs/47059508900) から取った。
job は、aarch64 の 144091234702 と、x86_64 の 144091234721 である。
どちらの job でも、`debug-rts.sh check` は golem を `rts_thr`、9 つのスイートを debug の RTS（`rts_thr_debug` か `rts_debug`）と読んだ。
9 つのうち 8 つは通り、golem-driver-pdf-test だけが、両方の job で見張りに止められた。

### 止まりの形

両方の job で、見張りは golem-driver-pdf-test が走り始めてからちょうど 300 秒後に、前の節と同じ「no test is running, and the last one ended 300 seconds ago」の行を書いた。
aarch64 では 07:40:44 に走り始め、07:45:44 に止められた。
x86_64 では 07:41:16 に走り始め、07:46:16 に止められた。
前の節の PR #1408 の job でも、05:21:18 に走り始め、05:26:18 に止められていた。

三つの job のどれでも、golem-driver-pdf-test のテストの名前で最後に出たのは、`V1: no input uses a kind outside scripts/visual/pdf-subset.txt` で、その結果の行は出なかった。
このテストは、`modules/golem-driver/test/VisualSubsetSpec.hs` の `withResource inputKinds` の下にある。
`inputKinds` は、見た目の回帰テストのすべての入力（`scripts/visual/build.sh --list`）を組んで、使った PDF の種類を集める。
tasty は、リソースを、それを使うテストの本体より前に作るので、見張りはリソースを作る間を、テストが走っていない時間として数える。

aarch64 の job の Haskell のスレッドの一覧は、次のとおりだった。
capability 0 のスレッド 35 だけが止まっておらず、スレッド 8 と 10 が MVar を、スレッド 7 が STM を待っていた。
OS のスレッドは、28 本のうち 2 本の `ghc_worker` が `state R` だった。
`inputKinds` は、入力ごとにスレッドを作って組み、リソースを作るスレッドがその結果の MVar を順に待つので、この形と食い違わない。

### 推測（未確認）

次のことは、ログとテストのソースから推した仮説で、確かめていない。

- debug の RTS では、`inputKinds` が見張りの 300 秒より長くかかり、見張りは止まりでなく遅さでスイートを止めた。
  三つの job のすべてで、スイートの始まりからちょうど 300 秒で止まったことは、この仮説と合う。
- 前の節の PR #1408 の件も、同じ原因の見込みが高い。
  その件の spark の評価器は、入力の組版の中の並列の評価と見られる。

この仮説が正しければ、毎晩のワークフローでは golem-driver-pdf-test が毎回止められ、止まりの記録が集まらない。
`inputKinds` をテストの中に移すか、毎晩のワークフローで見張りの数え方を変えるかは、別に決める。

### 読み直しと対策

[root ADR 0528](../adr/0528-let-the-watchdog-watch-the-acquisition-of-resources.md) は、この節の観察から、三つの job の止まりを、止まりでなくリソースを作るのに時間がかかったものと読み直した。
根拠は、実行 47059508900 の両方の job で、見張りが止めたときにランタイムの最後の心拍が 0.1 秒前だったこと、つまりランタイムは動いていたことである。
同じ実行のほかのスイートは、`finished in` の行を書いて通った（x86_64 の golem-driver-page-test は 481 秒、golem-driver-output-test は 362 秒）。
そのため、前の節の PR #1408 の一覧も、本当の止まりの記録ではない見込みが高い。
その一覧の spark の評価器と走っている `ghc_worker` は、`inputKinds` が入力を組んでいる最中の姿と読める。
ただし、リソースを作っていたことは、その job のログからは確かめていない（未確認）。

0528 は、見張りがリソースを作る処理と片づける処理を包み、そのあいだを「最後のテストが終わってからの時間」に数えないと決めた。
`inputKinds` をテストの中に移すことと、毎晩のワークフローで見た目の回帰テストを外すことは、採らなかった。
リソースを作るあいだに本当の止まりが起きると、見張りでなくスイートの打ち切り（600 秒）で止まるので、そのときはスレッドの一覧が出ない。

## 2026-12-05、リソースを見張りの対象に加えた後の夜間実行

[root ADR 0528](../adr/0528-let-the-watchdog-watch-the-acquisition-of-resources.md) の A1 は、夜間実行 [47468772370](https://github.com/tett23/golem/actions/runs/47468772370) で確認した。
実行はスケジュールで起動し、対象のコミット `aa10c8422` は実装のマージコミット `cf116946d` を含む。

両方のジョブで golem-driver-pdf-test は見張りに止められずに完了した。
各ジョブのログに完了までの秒数と `Test suite golem-driver-pdf-test: PASS` がある。

| 実行環境 | 完了までの秒数 | ジョブ |
| --- | ---: | --- |
| x86_64 | 489 | [145512037977](https://github.com/tett23/golem/actions/runs/47468772370/job/145512037977) |
| aarch64 | 449 | [145512037957](https://github.com/tett23/golem/actions/runs/47468772370/job/145512037957) |
