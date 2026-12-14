# ADR 0705: debug の RTS の毎晩の CI で、スイートの打ち切りを 1200 秒にする

Status: accepted-pending

## 文脈

[root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md) の「毎晩の CI でだけ走らせる」は、`debug-rts-nightly.yml` で見張りの 300 秒とスイートの打ち切りの 600 秒を残すと決めた。
この ADR は、そのうちスイートの打ち切りの秒だけを変える。
ワークフローの形、見張り、スイートの数など、0523 と [root ADR 0529](0529-add-a-ninth-suite-that-checks-the-thread-list.md) のほかの決定は変えない。

debug の RTS では golem-driver のスイートがおよそ 2 倍遅くなる（0523 の「文脈」）。
golem-driver-page-test は、テストが増えるにつれて 600 秒を超えるようになった。
止まりが起きていないのに毎晩のワークフローが打ち切りで落ちると、止まりの証拠を集めるという 0523 の目的に役立たず、本物の止まりと見分けにくい知らせになる。

## 調査した事項

`gh run list --workflow debug-rts-nightly.yml` と各実行のログで、次のことを確かめた。

- 実行 [47595343102](https://github.com/tett23/golem/actions/runs/47595343102)（2026-12-06、main）の x86_64 の脚では、golem-driver-page-test は 01:58:09 に始まり、02:06:35 に通った（約 506 秒）。
- 実行 [49089452569](https://github.com/tett23/golem/actions/runs/49089452569)（2026-12-13、main の `005de763b`）の x86_64 の脚では、golem-driver-page-test は 08:58:05 に始まり、`golem-driver-page-test: did not finish in 600 seconds` で落ちた。
  打ち切りの時点では [root ADR 0422](0422-references-to-notes.md) の I1 の入力（一件 66〜74 秒）を走らせており、見張りは止めていない。
  aarch64 の脚は通った。
- 2026-12-06 から 12-12 の毎晩の実行は、main が変わっていないとしてスイートの脚を省いた。
  そのため、打ち切りを超えたのがどのコミットからかは分からない。
- [`scripts/ci/suite-timeout.sh`](https://github.com/tett23/golem/blob/0859f9ed89cc125dc431d9ba26de1bd62ff1e4ad/scripts/ci/suite-timeout.sh#L25) は、`SUITE_TIMEOUT` で打ち切りの秒を変えられる。
  `debug-rts-nightly.yml` は `SUITE_TIMEOUT` を渡しておらず、スイートのステップの `timeout-minutes` は 60 分である。

## 実装すること

- `debug-rts-nightly.yml` のスイートのステップに `SUITE_TIMEOUT=1200` を渡す。
  1200 秒は、最も長いスイートの直近の時間（約 600 秒）の 2 倍を目安にした値である。
- ステップの `timeout-minutes` は、9 つのスイートを逐次に走らせた合計が収まるように、必要なら見直す。
- `scripts/ci/test.sh` に、このワークフローが `SUITE_TIMEOUT` を 1200 で渡すことと、プルリクエストの CI が `SUITE_TIMEOUT` を渡さないことを確かめる検査を足す。
- 仕様書のテストの節と、開発者向けのマニュアルの CI の章にある、毎晩の CI の打ち切りの秒を改める。

## 実装しないこと

- プルリクエストの CI の打ち切りと、スイートの時間の上限を変えること。
- golem-driver-page-test を速くすること、分けること。
- 見張りの 300 秒を変えること。

## 不変条件

- I1: `debug-rts-nightly.yml` のスイートの打ち切りは 1200 秒である。
- I2: プルリクエストの CI のスイートの打ち切りは、既定の 600 秒のままである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `debug-rts-nightly.yml` が `SUITE_TIMEOUT` を渡さない | 検査が失敗する | I1 |
| `debug-rts-nightly.yml` が `SUITE_TIMEOUT=600` を渡す | 検査が失敗する | I1 |
| `ci.yml` が `SUITE_TIMEOUT` を渡す | 検査が失敗する | I2 |

## 受けいれ条件

- A1: マージの後の `debug-rts-nightly.yml` の実行で、x86_64 と aarch64 の両方の脚が、打ち切りで落ちずに通ることを、実行の記録で確かめる。

## テスト設計

`root_adr0705_i1_nightly_timeout` と `root_adr0705_i2_pr_timeout` を `scripts/ci/test.sh` に足し、ワークフローのファイルを読んで表の行を確かめる。
A1 は実行の記録で確かめる。

## トレードオフ

打ち切りを延ばすと、本物の止まりで見張りが働かなかったときに、ワークフローが落ちるまでの時間が延びる。
見張りの 300 秒は残るので、テスト一件の止まりは今と同じ時間で捕まる。

## 参考文献

- [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)
- [root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md)
- [root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md)
- [root ADR 0529](0529-add-a-ninth-suite-that-checks-the-thread-list.md)
