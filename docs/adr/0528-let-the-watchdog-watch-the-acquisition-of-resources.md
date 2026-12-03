# ADR 0528: 見張りは、資源を作るあいだを「テストが走っていない時間」に数えない

Status: accepted-pending

## 文脈

[root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md) は、見張りを使うスイートを debug の RTS で組み、毎晩の CI でだけ走らせると決めた。
その実装（PR #1415）で毎晩のワークフローを一度走らせると、golem-driver-pdf-test が、x86_64 と aarch64 の両方で見張りに止められた。
見張りは、「テストが走っておらず、最後のテストが終わってから 300 秒たった」として止めた。

止めたとき、スイートは、tasty の `withResource` で、見た目の回帰テストのすべての入力を組む資源（`inputKinds`）を作っていた。
資源を作るあいだはどのテストも走っていないので、見張りはこの時間を、終わらないプロセスの時間と区別できない。
debug の RTS ではこの資源を作るのに 300 秒より長くかかり、毎晩このスイートが止められる。
そのため、0523 の受けいれ条件 A1 は通らない。

PR #1408 の CI で「捕まえた止まり」（job 144031400538）も、同じスイートの同じ形だった。
その一覧は、本当の止まりでなく、資源を作るのに時間がかかったものである見込みが高い。

メンテナーは、2026-12-03 に、見張りが資源を作るあいだを「テストが走っていない時間」に数えないようにすると決めた。

## 調査した事項

origin/main（[302bbe5](https://github.com/tett23/golem/commit/302bbe53ead4e3265a91454e1b5681b293a63d79)）と、毎晩のワークフローの run 47059508900 で、次のことを確かめた。

- 見張りは、テストが始まると C の表に記し、終わると消す。
  一つのテストが上限より長く走るか、最後のテストが終わってから上限より長くどのテストも走らないと、プロセスを止める（[Watchdog.hs#L3-L12](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-test-support/src/Golem/TestSupport/Watchdog.hs#L3-L12)）。
- `watchTests` は、`SingleTest` だけを見張りで包み、`WithResource` は中の木だけを包み直す（[Watchdog.hs#L82-L90](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-test-support/src/Golem/TestSupport/Watchdog.hs#L82-L90)）。
  資源を作る処理は、見張りの表に記されない。
- golem-driver の `VisualSubsetSpec` は、`withResource inputKinds` で、見た目の回帰テストの入力を組む資源を作る（[VisualSubsetSpec.hs#L55-L59](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-driver/test/VisualSubsetSpec.hs#L55-L59)）。
- run 47059508900 の aarch64 と x86_64 の両方のジョブで、見張りは「no test is running, and the last one ended 300 seconds ago」と書いて golem-driver-pdf-test を止め、そのとき「the Haskell runtime last ran a thread 0.1 seconds ago」と書いた（`gh run view 47059508900 --log-failed`。二つのジョブはどちらも失敗したので、両方のログが出る）。
  ランタイムは動いていたので、止まっていたのはテストでなく、資源を作る処理だった。
- 同じログで、ほかのスイートは `finished in` の行を書いて通った（x86_64 の golem-driver-page-test は 481 秒、golem-driver-output-test は 362 秒）。

## 実装すること

- `watchTests` は、`WithResource` の資源を作る処理と片づける処理を包み、そのあいだを見張りの表に「資源を作っている」と記す。
  記しているあいだは、「最後のテストが終わってからの時間」を数えない。
  終わったら、その時から数え直す。
- 資源を作る処理と片づける処理には、見張りの上限を当てない。
  時間の上限は、スイートの打ち切り（`SUITE_TIMEOUT`、既定は 600 秒）だけとする。
- 見張りが止めるときの出力に、資源を作っている最中なら、そのことと、包んでいる `testGroup` の名前を一行書く。
- 資源を作るあいだも、ランタイムの鼓動（0.1 秒ごと）は今のとおり記す。
  ランタイムが止まったことは、今のとおり、止めるときの行で分かる。
- `docs/research/2026-12-03-watchdog-hang-haskell-threads.md` に、run 47059508900 の結果と、PR #1408 の一覧の読み直しを足す。
- 仕様書の見張りの節（`docs/specifications.md` の「テストと開発だけに使うパッケージ」、838 行の付近）に、資源を作るあいだを数えないことを書く。

### ステータスの記録

採択したら、[root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md) のステータスに、今の要素を残したまま、次の要素を足す。

```text
{"part":"実装すること","by":["docs/adr/0528-let-the-watchdog-watch-the-acquisition-of-resources.md"],"kind":"supplement"}
```

## 実装しないこと

- 資源を作る処理に、見張りの別の上限を設けること。
- `inputKinds` をテストの中に移すこと、毎晩のワークフローで見た目の回帰テストを外すこと。
- プルリクエストの CI の見張りの上限（300 秒）を変えること。

## 不変条件

- I1: 資源を作るあいだの時間は、「最後のテストが終わってからの時間」に数えられない。
- I2: 資源を作り終えてから上限より長くどのテストも走らなければ、見張りは今と同じく止める。
- I3: 一つのテストが上限より長く走れば、見張りは今と同じく止める。
- I4: 資源を使わないスイートの見張りの振る舞いと出力は、この ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 上限 2 秒、3 秒かかる資源の後に、すぐ終わるテスト | 止めない | I1 |
| 上限 2 秒、すぐできる資源の中で、すぐ終わるテストを一つ走らせ、その後、テストのプロセスが 3 秒終わらない | 止める | I2 |
| 上限 2 秒、資源の後に 3 秒かかるテスト | 止める | I3 |
| 資源の無い木 | この ADR の前と同じ | I4 |

## 受けいれ条件

- A1: マージの後の毎晩のワークフローで、golem-driver-pdf-test が見張りに止められずに終わることを、実行の記録で確かめる。
  この A1 と 0523 の A1 は、同じ実行で確かめてよい。

## テスト設計

golem-test-support のテストに、見張りの子のプロセスとして上の境界の表の木を走らせ、終了の仕方と標準エラーを読むテストを、`root ADR 0528 I1` から `I4` の名前で足す。
走らせ方は、[root ADR 0501](0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md) のテストに倣う。
A1 は、毎晩のワークフローの記録で確かめる。

## トレードオフ

資源を作る処理が止まると、見張りでなく、スイートの打ち切り（600 秒）で止まる。
そのため、資源の中の止まりでは、見張りの書くスレッドの一覧が出ない。
資源を作るあいだも上限で見張るには、資源ごとに別の上限を決める必要があり、debug の RTS と通常の RTS で値が違うので、この ADR では見張らない。

## 参考文献

- [root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md)
- [root ADR 0501](0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md)
- [root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md)
- [root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md)
