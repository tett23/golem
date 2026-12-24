# ADR 0484: 文法の証明を夜間だけで動かす

Status: superseded [{"part":"実装すること","by":["docs/adr/0795-check-the-grammar-model-shape-on-pull-requests.md"],"kind":"supplement"}]

## 文脈

[root ADR 0457](0457-split-the-tests-rest-runner-in-two.md) の受けいれ条件 A1 として、[root ADR 0481](0481-run-rest-test-suites-one-at-a-time.md) の後の 20 回のプルリクエストの CI を、[root ADR 0472](0472-count-reusable-workflows-in-ci-timing.md) の方法で測った。
最も長い道の秒の中央値は 1914.5 秒で、[ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md) の予算 300 秒を超えた。
20 回すべてで、最も長い道は文法の証明のジョブ（`parser-fmt-proofs / prove (grammar)`）を通った。

[root ADR 0351](0351-prove-parser-formatter-round-trips.md) は、取り込めない文法で CI を失敗させ、この検査をプルリクエストと毎晩の main の両方で動かすと決めた（0351 の 41 行と 104 行から 106 行）。

メンテナーは、2026-12-01 に、文法の証明は夜間でよいと決めた。
この ADR は、文法の証明をプルリクエストの CI から外し、夜間の実行だけで動かす。

## 調査した事項

origin/main（[6b9f2b9](https://github.com/tett23/golem/commit/6b9f2b956842f19c22ec161a76d0abf2ba47b918)）で、次のことを確かめた。

- 計測の記録は `docs/ci-timings/2026-12-01-pull-request-ci-after-adr-0481.md` にある（PR #1263）。
  文法の証明のジョブは 870〜3280 秒（中央値 1868.5 秒）で、最も長い build の脚（tests-rest-b）は 345〜693 秒（中央値 364 秒）だった。
  この数は、計測を受け持ったエージェントが gh の実行の記録から求めたものである。
- 証明のワークフローは、`workflow_call` と、毎日の `schedule`（`17 18 * * *`）で動き、`eval/Eval`、`arguments/Arguments`、`tables/Table`、`grammar` の四つのモデルを並べて確かめる（[parser-fmt-proofs.yml#L1-L16](https://github.com/tett23/golem/blob/6b9f2b956842f19c22ec161a76d0abf2ba47b918/.github/workflows/parser-fmt-proofs.yml#L1-L16)）。
- `ci.yml` は、このワークフローを `parser-fmt-proofs` のジョブとして呼び、main の保護が求める `ci` のジョブがその結果を待つ（[ci.yml#L1584-L1594](https://github.com/tett23/golem/blob/6b9f2b956842f19c22ec161a76d0abf2ba47b918/.github/workflows/ci.yml#L1584-L1594)）。
- 同じワークフローの `nightly-cli` のジョブは、`github.event_name == 'schedule'` で夜間の実行だけに分けている（[parser-fmt-proofs.yml#L72-L73](https://github.com/tett23/golem/blob/6b9f2b956842f19c22ec161a76d0abf2ba47b918/.github/workflows/parser-fmt-proofs.yml#L72-L73)）。
  証明のワークフローに `workflow_dispatch` は無い。
- `advisories.yml` は、失敗した夜間の実行をメンテナーへの知らせとすると、自分のコメントに書く（[advisories.yml#L3-L12](https://github.com/tett23/golem/blob/6b9f2b956842f19c22ec161a76d0abf2ba47b918/.github/workflows/advisories.yml#L3-L12)）。
  証明のワークフローには、同じ文が無い。
- ほかの三つのモデルのジョブの時間は、記録に無い（未確認）。

## 実装すること

証明のワークフローに、真偽値の入力 `grammar`（既定は偽）と、始まり方の `workflow_dispatch` を足す。
行列の `grammar` のモデルは、`github.event_name` が `schedule` か `workflow_dispatch` のときと、入力 `grammar` が真のときだけ動かす。
`ci.yml` は、入力 `grammar` を渡さずに呼ぶ。
そのため、プルリクエストの CI は `eval/Eval`、`arguments/Arguments`、`tables/Table` の三つだけを確かめ、毎日の `schedule` の実行と `workflow_dispatch` の実行は四つを確かめる。

`scripts/ci/test.sh` に、証明のワークフローの行列と条件が、上のとおりであることを確かめるテストを足す。

証明のワークフローの頭に、`advisories.yml` と同じく、失敗した夜間の実行をメンテナーへの知らせとするコメントを書く。
夜間の実行が失敗したら、その日のマージから原因を探し、直すまで文法の入力を変える新しいプルリクエストを出さない。

文法の証明の入力（`modules/golem-parser/grammar/Golem.hpeg` と `experiments/parser-fmt-proof/grammar/`）を変えるプルリクエストでは、作業者がそのブランチで `workflow_dispatch` を一度動かし、結果を PR の本文に書く。
これは CI で強制しない。

仕様書の CI を書いた節に、証明のワークフローの動き方を足す。
ロードマップの予算超過の項目（docs/roadmap.md の 39 行）は残し、文法の証明を外した後も tests-rest-b の脚が予算を超えることを書く。

採択したら、0351 のステータスに `{"part":"実装すること","by":["docs/adr/0484-run-the-grammar-proof-only-at-night.md"],"kind":"supplement"}` を記録する。

## 実装しないこと

予算の値（300 秒）は変えない。
tests-rest-b の脚が予算を超えること（中央値 364 秒）は、この ADR では扱わず、別の ADR で扱う。
文法の証明を外した後も、予算は満たされない見込みである（推測）。
文法の証明を速くすることは扱わない。

## 不変条件

なし。
CI のワークフローの設定だけを決める ADR だからである。

## 受けいれ条件

- A1: この ADR の後の、`build` を省かなかった直近 20 回の `ci.yml` を 0472 の方法で測り、最も長い道の中央値と、その道を通るジョブを記録する。
- A2: 証明のワークフローの夜間の実行と `workflow_dispatch` の実行が、`grammar` を含む四つのモデルを確かめる。実行の記録で確かめる。

## テスト設計

ワークフローの行列と条件は、`scripts/ci/test.sh` のテストで確かめる。
A1 は、20 回の実行がたまった後に、0472 の方法で測って `docs/ci-timings/` に記録する。
A2 は、実装のプルリクエストをマージした後に `workflow_dispatch` で一度動かし、四つのモデルのジョブがあることを確かめる。

## トレードオフ

文法を変えたプルリクエストが証明を壊しても、マージの前には分からず、夜間の実行で分かる。
その間に入った main の変更は、証明が直るまで、文法の証明を通っていない状態になる。
文法の証明は 15〜55 分かかり、プルリクエストのたびに待つ費用のほうが大きいと、メンテナーは判断した。

## 参考文献

- [root ADR 0351](0351-prove-parser-formatter-round-trips.md)
- [root ADR 0457](0457-split-the-tests-rest-runner-in-two.md)
- [root ADR 0472](0472-count-reusable-workflows-in-ci-timing.md)
- [root ADR 0481](0481-run-rest-test-suites-one-at-a-time.md)
- [ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)
- [ADR 0424](0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)
