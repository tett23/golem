# ADR 0536: tests-rest-b の重い処理を切り分けてプルリクエスト CI を短くする

Status: accepted-pending

## 文脈

プルリクエスト CI のクリティカルパスの予算は 300 秒である。
最も長い脚が `tests-rest-b` である場合に、その脚の待ち時間を減らす。

## 調査した事項

[計測記録](../ci-timings/2026-12-01-pull-request-ci-after-adr-0481.md) の 20 回で、`tests-rest-b` の最長の脚の中央値は 364 秒だった。
これは [root ADR 0484](0484-run-the-grammar-proof-only-at-night.md) を適用する前の計測から取り出した脚の時間であり、適用後のクリティカルパスを実測した値ではない。
`scripts/ci/test-suites.sh` は三つのスイートを `tests-rest-a` に置き、残りを `tests-rest-b` に置く。

## 実装すること

まず root [ADR 0472](0472-count-reusable-workflows-in-ci-timing.md) の方法で、root [ADR 0484](0484-run-the-grammar-proof-only-at-night.md) を含む実行に絞って計測する。
アーキテクチャごとに、キャッシュの復元、依存の用意、ビルド、試験、結果の検査にかかった時間を分類する。
試験を分けると短くなる場合は、両アーキテクチャの計測で最も時間を使うスイート群を `tests-rest-c` に移す。
振り分けは計測して確認したスイート名を固定し、一つの脚の中では root [ADR 0481](0481-run-rest-test-suites-one-at-a-time.md) の逐次実行を保つ。
ビルドや準備が最長なら、同じビルド入力の成果物を再利用する案と比較し、脚を分けるだけで予算を達成したとは扱わない。
分割の有無によらず、終了を待つ検査、必要な出力と後続ジョブの入力を保つ。

## 実装しないこと

検査を省くこと、異なる依存やコンパイラの成果物を流用すること、300 秒の予算を変えること。

## 不変条件

- I1: 各アーキテクチャの対象スイートとビルド対象の集合は変更前と等しく、各スイートはそのアーキテクチャで一度実行する。
- I2: 同じワークフロー入力の集合を root [ADR 0472](0472-count-reusable-workflows-in-ci-timing.md) の手順で再計測すると、クリティカルパスと中央値が一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| スイートを別の脚へ移した変更 | 重複も欠落も無く、必要なチェックが失敗を伝える | I1 |
| キャッシュが無い場合 | 必要なものを作り、同じ検査を行う | I1 |
| 再利用ワークフローを含む 20 回 | 同じ入力から同じ中央値 | I2 |

## 受けいれ条件

- A1: root [ADR 0472](0472-count-reusable-workflows-in-ci-timing.md) の計測で、変更後に `build` を省かなかったプルリクエスト CI の直近 20 回の中央値が 300 秒以下になる。

## テスト設計

テスト名は `root ADR 0536` と、確かめる不変条件か受けいれ条件の番号で始める。

`scripts/ci/test.sh` に、脚の和集合と重複、スイートの失敗を確かめる I1 を足す。
保存した実行結果で I2 を確かめる。
A1 は同一の計測定義で変更前後の実行、実行したコミット、キャッシュの状態と各フェーズの時間を記録する。

## トレードオフ

脚を増やすとビルドや依存の取得を重複させ、全ランナー時間が増える。
移すスイートは最長の道が短くなる場合に限って選ぶ。

## 参考文献

- [root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)
- [root ADR 0472](0472-count-reusable-workflows-in-ci-timing.md)
- [root ADR 0481](0481-run-rest-test-suites-one-at-a-time.md)
- [root ADR 0484](0484-run-the-grammar-proof-only-at-night.md)
