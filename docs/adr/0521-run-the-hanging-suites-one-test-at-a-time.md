# ADR 0521: 止まりの起きた golem-cli-test と golem-driver-pdf-test のテストを一つずつ走らせる

Status: accepted-pending

## 文脈

CI で、golem-cli-test と golem-driver-pdf-test が、テストのスレッドが一本だけ戻らずに止まる（[root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) の文脈）。
原因は決まっていないが、GHC のランタイムの不具合（GHC #28001 の系統）と見ている。
止まりで、関係の無いプルリクエストの CI が落ち、マージが止まる。

[root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md) は、golem-emet-test の同じ系統の止まりに、テストの木の全体を `localOption (NumThreads 1)` で包んで対した。
8,000 回走らせて、落ちも止まりも 0 だった（0207 の 75 行）。

メンテナーは、2026-12-03 に、0520 で証拠が集まり原因が分かるまでのつなぎとして、二つのスイートを同じ形で一つずつ走らせると決めた。

## 調査した事項

origin/main（[8285b88](https://github.com/tett23/golem/commit/8285b88eb4faeee1dbde7ebac8426e11a10ff847)）で、次のことを確かめた。

- golem-cli-test は、木を `watchTests 300` で包んで走らせる（[Main.hs#L42](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-cli/test/Main.hs#L42)）。
- golem-driver-pdf-test も、木を `watchTests 300` で包んで走らせる（[PdfMain.hs#L32](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-driver/test/PdfMain.hs#L32)）。
- golem-emet-test は、0207 のとおり、木を `localOption (NumThreads 1)` で包んでいる（[Main.hs#L40](https://github.com/tett23/golem/blob/8285b88eb4faeee1dbde7ebac8426e11a10ff847/modules/golem-emet/test/Main.hs#L40)）。
- 2026-12-03 の `gh run list` の集計（記録はコミットしていない）で、2026-11-30 から 12-03 の止まり 4 件のうち、golem-cli が 2 件、golem-driver-pdf が 1 件、golem-driver-output が 1 件（見張りが無かった時期の 600 秒の打ち切り）だった。

## 実装すること

- golem-cli-test と golem-driver-pdf-test の木の全体を、`localOption (NumThreads 1)` で包む。
  tasty は、木のいちばん外側に重なったオプションからだけ `NumThreads` を読むので、`watchTests` の内側、テストの木のすぐ外に置く。
  golem-cli-test は `defaultMain (watchTests 300 (localOption (NumThreads 1) tests))`、golem-driver-pdf-test（`PdfMain.hs`）は `defaultMainReportingSkips (const (watchTests 300 (localOption (NumThreads 1) tests)))` の形にする。
  golem-emet-test の今の形と同じである。
  0207 と同じく、注釈に、この ADR と GHC #28001 を書く。
- 二つのスイートの時間の上限を、[root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md) と [root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md) の手順で決め直す。
- 0207 と同じく、GHC #28001 が直った版が出たら、または 0520 の証拠で原因が分かったら、`NumThreads 1` を外す ADR を書く。

### 文書

- 仕様書のテストの節に、二つのスイートを一つずつ走らせることと、その理由を書く。

## 実装しないこと

- golem-driver-output-test など、ほかのスイートを一つずつにすること。
  止まりが起きたら、そのスイートを別の ADR で同じ形にする。
- 本番の `golem` の RTS のオプションを変えること（[root ADR 0050](0050-run-golem-on-every-processor.md)）。

## 不変条件

- I1: golem-cli-test と golem-driver-pdf-test の木の全体は、`NumThreads 1` の中にある。
- I2: 二つのスイートのテストの数と結果は、この ADR の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| golem-cli-test の `--list-tests` | 前と同じテストの一覧 | I2 |
| golem-driver-pdf-test を走らせる | 前と同じ数のテストが通る | I2 |
| golem-cli の `Main.hs` と golem-driver の `PdfMain.hs` | `watchTests 300 (localOption (NumThreads 1) tests)` の形 | I1 |

## 受けいれ条件

- A1: マージの後の main の CI の 20 回で、二つのスイートに見張りの止まりが無いことを、CI の記録で確かめ、ロードマップの手で確かめる項目に書く。

## テスト設計

I1 は、`scripts/ci/test.sh` に、golem-cli の `test/Main.hs` と golem-driver の `test/PdfMain.hs` が、`watchTests 300 (localOption (NumThreads 1) tests)` を含むことを確かめる検査を、`root ADR 0521 I1` の名前で足す。
I2 は、CI の二つのスイートが今と同じ数のテストを通すことで確かめる。

## トレードオフ

二つのスイートは、テストを一つずつ走らせるので、時間が延びる。
golem-driver-pdf-test は、手元で 71 から 100 秒かかるので、延びる幅は数十秒から百秒あまりと見込む（未確認）。
その代わりに、関係の無いプルリクエストの CI が止まりで落ちることを防ぐ。
止まりの原因そのものは直らないので、0520 の証拠で原因を決める。

## 参考文献

- [root ADR 0050](0050-run-golem-on-every-processor.md)
- [root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)
- [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)
- [root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)
- [root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md)
- [GHC #28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001)
