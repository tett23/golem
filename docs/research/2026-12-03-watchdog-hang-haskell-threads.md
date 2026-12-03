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

### 推測（未確認）

次のことは、ログから推した仮説で、確かめていない。

- spark の評価器が走り続けたまま、テストのスレッドが戻らなかった。spark を作るテストの中の並列の評価が、終わらないか、極めて遅い計算に入った見込みがある。
どのテストが spark を作ったかは、ログからは分からない。
- 止まりが、テストの最中でなく、テストとテストの間（tasty の進み具合を待つ STM と MVar）で起きた見込みもある。見張りの「no test is running」は、この見込みと合う。

どちらも、次の止まりの一覧と比べてから、原因の ADR で扱う。
