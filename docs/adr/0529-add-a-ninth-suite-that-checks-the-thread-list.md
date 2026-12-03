# ADR 0529: 毎晩の debug の RTS のスイートに、スレッドの一覧を確かめるスイートを足して 9 つにする

Status: accepted-pending

## 文脈

[root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md) は、見張り（`watchTests`）を使う 8 つのスイートを debug の RTS で組み、毎晩の CI で走らせると決めた。
その実装（PR #1415）は、8 つに加えて、golem-test-support に新しいスイート golem-test-support-debug-rts-test を足し、毎晩の CI で 9 つを走らせた。

新しいスイートは、[root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) の I1（見張りが止めると Haskell のスレッドの一覧が出る）を、見張りを使うスイートと同じ `-threaded` と `-N` のランタイムで確かめる。
cabal の注記（「調査した事項」）によれば、フラグ `debug-rts` を無効にして組むと、同じスイートが 0520 の I2（フラグを無効にした動きは前と等しい）を確かめ、プルリクエストの CI でも走る。
0523 の文は 8 つのスイートと書いているので、実装と食い違う。

メンテナーは、2026-12-03 に、この食い違いを ADR に記すと決めた。

## 調査した事項

origin/main（[302bbe5](https://github.com/tett23/golem/commit/302bbe53ead4e3265a91454e1b5681b293a63d79)）で、次のことを確かめた。

- `scripts/ci/debug-rts.sh` の一覧は、見張りを使う 8 つのスイートと golem-test-support-debug-rts-test の 9 つを挙げる（[debug-rts.sh#L30-L43](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/scripts/ci/debug-rts.sh#L30-L43)）。
- golem-test-support-debug-rts-test は、`-threaded` と `-N` で組み、フラグ `debug-rts` を有効にすると `-debug` で組む。
  cabal の注記は、フラグを有効にすると 0520 の I1 を、無効にすると 0520 の I2 を確かめると書く（[golem-test-support.cabal#L98-L118](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-test-support/golem-test-support.cabal#L98-L118)）。
- `scripts/ci/test.sh` の注記は、0523 の実装が golem-test-support-debug-rts-test をプルリクエストの CI に足し、それが 0520 の I2 を確かめると書く（`scripts/ci/test.sh` の 5640-5642 行）。
- 毎晩のワークフローの run 47059508900 で、golem-test-support-debug-rts-test は aarch64 で 12 秒で通った（`gh run view 47059508900 --log-failed` の `finished in` の行）。

## 実装すること

- 毎晩の debug の RTS のスイートを、見張りを使う 8 つと golem-test-support-debug-rts-test の 9 つとする。
- golem-test-support-debug-rts-test は、今のとおり、プルリクエストの CI でも、フラグを無効にして走らせる。
- [root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md) の「8 つのスイート」を、この ADR で 9 つに補う。
  採択したら、0523 のステータスを `accepted-pending` から次にする。

```text
superseded-pending [{"part":"実装すること の 毎晩の CI でだけ走らせる の スイートの数","by":["docs/adr/0529-add-a-ninth-suite-that-checks-the-thread-list.md"],"kind":"supplement"}]
```

- 仕様書の毎晩の CI のスイートの数は、今のとおり 9 つとする。
  開発者向けのマニュアルに 8 つと書いた箇所があれば、9 つに直す。

## 実装しないこと

- 9 つ目のスイートを見張りで包むこと。
  このスイートは、見張りを子のプロセスとして走らせて、その出力を読む。

## 不変条件

- I1: `scripts/ci/debug-rts.sh suites` の出力は、`watchTests` を呼ぶ 8 つのスイートと golem-test-support-debug-rts-test のちょうど 9 行である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `debug-rts.sh suites` | 9 行 | I1 |
| `watchTests` を呼ぶ test-suite を一つ足す | 一覧に足すまで `scripts/ci/test.sh` の検査が落ちる | I1 |

## 受けいれ条件

なし。
I1 は自動のテストで確かめる。

## テスト設計

`scripts/ci/test.sh` には、`debug-rts.sh suites` のパッケージが `watchTests` を呼ぶテストのパッケージと等しいことを確かめる検査が既にある（`scripts/ci/test.sh` の 6895-6896 行）。
この検査を、スイートの単位（`watchTests` を呼ぶ `main-is` のファイルを持つ test-suite と、golem-test-support-debug-rts-test）に広げ、`root ADR 0529 I1` の名前にする。
スクリプトでは、`rg` でなく `grep` を使う。

## トレードオフ

プルリクエストの CI のスイートが一つ増える。
その代わりに、0520 の I2（フラグを無効にした動き）を、プルリクエストのたびに確かめられる。

## 参考文献

- [root ADR 0520](0520-dump-every-thread-when-the-watchdog-fires-in-ci.md)
- [root ADR 0523](0523-run-the-debug-rts-suites-only-at-night.md)
