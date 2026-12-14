# ADR 0523: debug の RTS で見張りのスイートを組むのは、テストのスイートだけにし、毎晩の CI でだけ走らせる

Status: superseded-pending [{"part":"実装すること の 毎晩の CI でだけ走らせる の スイートの数","by":["docs/adr/0529-add-a-ninth-suite-that-checks-the-thread-list.md"],"kind":"supplement"},{"part":"実装すること の 毎晩の CI でだけ走らせる の スイートの打ち切りの秒","by":["docs/adr/0705-lift-the-suite-stop-of-the-debug-rts-nightly.md"],"kind":"replace"}]

## 文脈

[root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) は、CI のテストのジョブで、見張りを使うスイートを debug の RTS でリンクし、見張りが止めるときに Haskell のすべてのスレッドの状態を残すと決めた。
0520 の実装（PR #1408）で、次の二つが分かった。

- `cabal.project.local` の `ghc-options` は、テストのスイートごとには書けず、パッケージの全体に掛かる。
  そのため、テストが使う `golem` の実行ファイルも debug の RTS になり、`golem` が `rts_thr` でリンクされていることを確かめる [root ADR 0249](0249-link-golem-with-a-64-mb-allocation-area.md) の I2 のテストが落ちた。
- debug の RTS では、golem-driver のスイートがおよそ 2 倍遅くなり、テストのジョブはプルリクエストの CI の予算（[root ADR 0395](0395-bring-the-pull-request-ci-under-five-minutes.md) の 5 分）を超えた。
  上限を [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md) の式（中央値の 2 倍）で決め直すと、golem-driver-pdf-test は 389 秒の 2 倍で約 780 秒になり、スイートの打ち切り（600 秒）より長くなる。

同じ実装で、x86_64 の golem-driver-pdf-test の止まりを一件捕まえ、Haskell のスレッドの一覧が残った。
debug の RTS で止まった場所を残す方法は、役に立つ。

メンテナーは、2026-12-03 に、debug の RTS で組むのはテストのスイートだけにし、それを毎晩の CI でだけ走らせると決めた。

## 調査した事項

origin/main（[bd177d1](https://github.com/tett23/golem/commit/bd177d1b210913180efb866a6df27249a458a529)）と、PR #1408 の CI で、次のことを確かめた。

- `scripts/ci/suite-timeout.sh` は、`SUITE_LIMITS` を空にすると、スイートの時間の上限を置かない（[suite-timeout.sh#L1-L15](https://github.com/tett23/golem/blob/bd177d1b210913180efb866a6df27249a458a529/scripts/ci/suite-timeout.sh#L1-L15)）。
  スイートの打ち切り（`SUITE_TIMEOUT`、既定は 600 秒）は残る。
- 毎晩の CI のワークフローは、`models-nightly.yml` などがある（`.github/workflows/`）。
- PR #1408 の CI での、debug の RTS の所要時間は次のとおりだった（PR #1408 の実装の報告）。
  - golem-driver-pdf-test：354 秒と 389 秒（今の上限は 182 秒と 194 秒）
  - golem-driver-page-test：398 秒（今の上限は 226 秒）
  - golem-driver-output-test：178 秒（今の上限は 112 秒）
- 同じ CI の x86_64 の golem-driver-pdf-test（job 144031400538）で、見張りが止め、Haskell のスレッドの一覧が出た。
  spark の評価器の 4 本と、ほかの 2 本が止まっておらず（`not blocked`）、MVar を待つ 1 本があった。
- 見張り（`watchTests`）を使うスイートは、golem-cli-test、golem-driver-cli-test、golem-driver-output-test、golem-driver-page-test、golem-driver-parallel-test、golem-driver-pdf-test、golem-emet-test、golem-test-support-test の 8 つである（`rg -l watchTests modules`）。
- golem-test-support のライブラリは、ほかの 20 を超えるパッケージの test-suite もリンクする（`rg -l golem-test-support modules --glob "*.cabal"`）。
  0520 の `debug-rts` を有効にすると、見張りの C のコードが debug の RTS にしか無い `printAllThreads` を呼ぶので、それらの test-suite も `-debug` でリンクしなければ、リンクが落ちる見込みである（推測。確かめていない）。

## 実装すること

### テストのスイートだけを debug の RTS で組む

- 見張りを使うスイートを持つパッケージ（golem-cli、golem-driver、golem-emet、golem-test-support）に、cabal のフラグ `debug-rts`（既定は無効）を足す。
  フラグを有効にすると、そのパッケージの見張りを使う test-suite の節だけに `ghc-options: -debug` を足す。
  ライブラリと実行ファイルの節には足さない。
- golem-test-support の `debug-rts` は、0520 のとおり、見張りの C のコードで `rts_pause` と `printAllThreads` を呼ぶ。
- フラグを無効にすると、今と同じに組む。

### 毎晩の CI でだけ走らせる

- 新しいワークフロー `debug-rts-nightly.yml` を足し、毎晩と `workflow_dispatch` で、x86_64 と aarch64 の両方の実行機で、見張りを使う 8 つのスイートを走らせる。
  `cabal.project.local` に、四つのパッケージの `+debug-rts` を書き、その 8 つのスイートだけをビルドする。
  ほかの test-suite は、golem-test-support の `debug-rts` でリンクが落ちうるので、このワークフローではビルドしない。
- このワークフローでは、`SUITE_LIMITS` を空にして、スイートの時間の上限を置かない。
  見張りの 300 秒と、スイートの打ち切りの 600 秒は残す。
- プルリクエストの CI のテストのジョブは、今のとおり、debug の RTS を使わない。
- 見張りが止めたときのログは、ワークフローの成果物として残す。
  止まりが起きたら、そのスレッドの一覧を `docs/research/` の止まりの調査の文書に足し、原因と対策を別の ADR で決める。

### 文書

- 仕様書のテストの節と、開発者向けのマニュアルの CI の章に、debug の RTS の見張りのスイートは毎晩の CI でだけ走らせることを書く。
  0520 の「文書」の節は、CI のテストのジョブで走らせると書いていたので、この節で置き換える。

### 捕まえた止まりの記録

- PR #1408 の CI で捕まえた止まりのスレッドの一覧を、`docs/research/` に、止まりの調査の文書として書く。
  文書には、job の番号、スレッドごとの状態と止まっている理由、0207 と GHC #28001 の記録との比べを書く。

### ステータスの記録

採択したら、[root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) のステータスを、`accepted-pending` から次にする。

```text
superseded-pending [{"part":"実装すること の CI の cabal.project.local","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"},{"part":"文書","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"},{"part":"受けいれ条件","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"},{"part":"トレードオフ","by":["docs/adr/0523-run-the-debug-rts-suites-only-at-night.md"],"kind":"replace"}]
```

## 実装しないこと

- プルリクエストの CI で debug の RTS を使うこと。
- 毎晩の CI の debug の RTS のスイートに、時間の上限を置くこと。
- 止まりの原因をこの ADR で直すこと。

## 不変条件

- I1: フラグ `debug-rts` を有効にしてビルドしても、`golem` の実行ファイルは debug の RTS でリンクされない（0249 の I2 が通る）。
- I2: フラグ `debug-rts` を有効にしてビルドした見張りのスイートは、debug の RTS でリンクされる。
- I3: プルリクエストの CI のテストのジョブは、debug の RTS でリンクしたスイートを走らせない。
- I4: 0520 の I1（見張りが止めると、Haskell のスレッドの一覧が出る）は、毎晩のワークフローで成り立つ。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `+debug-rts` でビルドした `golem` | debug の RTS でない | I1 |
| `+debug-rts` でビルドした golem-driver-pdf-test | debug の RTS でリンクされている | I2 |
| プルリクエストの CI の `cabal.project.local` | `debug-rts` を含まない | I3 |
| 毎晩のワークフローで 2 秒の上限を超えるテスト | スレッドの一覧が出る | I4 |

## 受けいれ条件

- A1: マージの後の毎晩のワークフローの一回目で、見張りのスイートが debug の RTS でリンクされ、すべて通る（止まりが起きたときは、スレッドの一覧が成果物に残る）ことを、実行の記録で確かめる。
  この A1 は、0520 の A1 を置き換える。

## テスト設計

`scripts/ci/test.sh` に、`root ADR 0523 I1` から `I3` を名前に入れた検査を足す。
I1 と I2 は、`+debug-rts` でビルドした実行ファイルを `nm` か `+RTS --info` で調べて確かめる。
I3 は、`ci.yml` が `debug-rts` を含まないことを確かめる。
I4 は、0520 の I1 のテストを、毎晩のワークフローで走らせて確かめる。
A1 は、実行の記録で確かめる。

## トレードオフ

止まりの証拠は、毎晩の CI でしか集まらない。
止まりは、2026-11-30 から 12-03 の CI で 4 件だった（[root ADR 0521](0521-run-the-hanging-suites-one-test-at-a-time.md) の集計）ので、毎晩の 2 回の実行だけでは、捕まえるまでに日数がかかる見込みである。
その代わりに、プルリクエストの CI の時間と予算を守り、`golem` の実行ファイルを本番と同じ RTS で試し続けられる。

## 参考文献

- [root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)
- [root ADR 0249](0249-link-golem-with-a-64-mb-allocation-area.md)
- [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)
- [root ADR 0395](0395-bring-the-pull-request-ci-under-five-minutes.md)
- [root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md)
- [root ADR 0521](0521-run-the-hanging-suites-one-test-at-a-time.md)
- [GHC #28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001)
