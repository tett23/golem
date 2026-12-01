# ADR 0485: ページ分割の証明の検査を夜間に動かす

Status: accepted-pending

## 文脈

[root ADR 0352](0352-prove-pagination-in-lean.md) のページ分割の証明は、`experiments/pagination-proof/check.sh` で検査する。
この検査は、Lean の証明のほかに、組版の本体の関数を呼ぶ Haskell の比較も動かす。
しかし、CI はこの検査を動かさない。
そのため、本体の関数の形が変わると、検査が壊れても気づけない。

実際に、[root ADR 0476](0476-reject-drop-caps-that-cannot-fit-an-empty-column.md) の実装（`ab1053b61`）で `PhysicalSettings` の引数が一つ増え、別のコミット（`de2a519fe`）で `composeUnit` の呼び出しも変わった後、main の `check.sh` は exit 1 で止まっていた。
これは、プルリクエスト #1269 が直すまで気づかれなかった。

メンテナーは、2026-12-01 に、この検査を夜間に動かすと決めた。
この ADR は、そのためのワークフローを足す。

## 調査した事項

origin/main（[9b913ef](https://github.com/tett23/golem/commit/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2)）で、次のことを確かめた。

- `check.sh` が使うものは、次のとおりである（[check.sh#L68-L97](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/experiments/pagination-proof/check.sh#L68-L97)）。
  - `lean`（環境変数 `LEAN` で差し替えられる）。
  - `jq` と、`cabal build` が書く `dist-newstyle/cache/plan.json`。
  - plan の compiler-id が指す GHC（`ghc-9.10.3` という名前のコマンド）と、`runghc-<版>`。
    `ghc-<版>` が無いと、`check.sh` は exit 1 で止まり、差し替える環境変数は無い（[check.sh#L72-L77](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/experiments/pagination-proof/check.sh#L72-L77)）。
  - `cabal exec` から見える、golem-assemble から golem-unicode までのパッケージ。
- `check.sh` は、Alloy のモデル（`docs/golem-layout/models/pagination.als`）と、期待値の二つの一覧（`expected.txt`、`nightly.txt`）を、テキストとして読むだけである（[check.sh#L6-L16](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/experiments/pagination-proof/check.sh#L6-L16)）。
  Alloy や Java は動かさない。
- Lean のファイルは互いを import するだけで、Mathlib などのライブラリを使わない。
- リポジトリには `lean-toolchain` が無い。
  CI の Lean の版は、`scripts/ci/install-parser-proof-lean.sh` が 4.7.0 に固定している（[install-parser-proof-lean.sh#L4-L6](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/scripts/ci/install-parser-proof-lean.sh#L4-L6)）。
  同じスクリプトを、文法の証明のワークフローが使う（[parser-fmt-proofs.yml#L33-L34](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/.github/workflows/parser-fmt-proofs.yml#L33-L34)）。
- 文法の証明のワークフローは、`workflow_call`、`schedule`（`17 18 * * *`）、`workflow_dispatch` で動く（[parser-fmt-proofs.yml#L8-L17](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/.github/workflows/parser-fmt-proofs.yml#L8-L17)）。
  GHC 9.10.3 と cabal 3.18.2.0 を用意する前と後に、`CABAL_DIR` を渡す段と、cabal の使う場所を確かめる段を置き、その後に `cabal update` を動かす（[parser-fmt-proofs.yml#L44-L60](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/.github/workflows/parser-fmt-proofs.yml#L44-L60)）。
  この二つの段は [root ADR 0201](0201-pin-cabal-dir-in-ci.md) の決まりで、`scripts/ci/test.sh` が、`haskell-actions/setup` を使うワークフローを名指しで検査する（[test.sh#L2198-L2201](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/scripts/ci/test.sh#L2198-L2201)）。
- `ci.yml` の build のジョブは、組む前に `scripts/fetch-wasmtime.sh` を動かす（[ci.yml#L400](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/.github/workflows/ci.yml#L400)）。
- 証明の README の手順は、`cabal build golem-layout golem-driver:tests` で組む（[README.md#L1808-L1809](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/experiments/pagination-proof/README.md#L1808-L1809)）。
- `.github/` のどのファイルも、`experiments/pagination-proof/check.sh` を呼ばない。
- 手元（macOS、Apple シリコン）での `check.sh` の時間は、プルリクエスト #1269 から #1289 の報告で 780〜865 秒だった。
  これは証明を受け持ったエージェントの報告の数であり、この ADR を書くときには測っていない（未確認）。
- `haskell-actions/setup` が `ghc-9.10.3` と `runghc-9.10.3` という名前のコマンドを置くか、ubuntu-24.04 の実行機に `jq` があるかは、確かめていない（未確認）。

## 実装すること

新しいワークフロー `.github/workflows/pagination-proof.yml` を足す。
始まり方は、毎日の `schedule`（`47 18 * * *`、文法の証明の 30 分後）と `workflow_dispatch` の二つだけとする。
`ci.yml` からは呼ばない。
そのため、プルリクエストの CI の時間は変わらない。

ジョブは ubuntu-24.04 で動き、次の順に進む。

1. リポジトリを取り出す。
2. `scripts/ci/install-parser-proof-lean.sh` で Lean 4.7.0 を入れ、`LEAN` にその場所を渡す。
3. 文法の証明のワークフローと同じく、`CABAL_DIR` を渡す段、GHC 9.10.3 と cabal 3.18.2.0 の用意、cabal の使う場所を確かめる段、`cabal update` を置く。
4. `scripts/fetch-wasmtime.sh` を動かす。
5. `cabal build all` を動かし、`plan.json` を作る。
   README の手順より広く組むのは、`check.sh` が `cabal exec` で golem-assemble から golem-unicode までのパッケージを読むためである。
6. `sh experiments/pagination-proof/check.sh` を動かす。

`ghc-9.10.3`、`runghc-9.10.3`、`jq` が無いときの扱い（PATH に置く、`RUNGHC` を差し替える、入れる）は、A2 の実行の結果で決め、ワークフローに書く。

ジョブの時間の上限（`timeout-minutes`）は 120 分とする。

ワークフローの頭に、失敗した夜間の実行をメンテナーへの知らせとするコメントを書く（[root ADR 0484](0484-run-the-grammar-proof-only-at-night.md) と同じ）。
夜間の実行が失敗したら、その日のマージから原因を探して直す。

`scripts/ci/test.sh` に、次のテストを足す。

- このワークフローの始まり方が `schedule` と `workflow_dispatch` だけであること。
- `check.sh` を動かすこと。
- root [ADR 0201](0201-pin-cabal-dir-in-ci.md) の `CABAL_DIR` の二つの段を持つこと（`cabal_dir_case` の並びに、このワークフローを足す）。

仕様書の CI の節に、このワークフローを書く。
`experiments/pagination-proof/README.md` の、検査の動かし方を書いた節に、夜間に動くことを書く。

## 実装しないこと

プルリクエストの CI では動かさない。
`check.sh` を速くすることは扱わない。
予算の一覧（`docs/budgets.md`）には、このジョブの行を足さない。
時間は A1 で測り、予算を決めるなら別の ADR で決める。
root [ADR 0352](0352-prove-pagination-in-lean.md) の完了の判定（Alloy の定期実行の終了など）は変えない。

## 不変条件

なし。
CI のワークフローの設定だけを決める ADR だからである。

## 受けいれ条件

- A1: マージの後の夜間の実行 5 回の時間を、実行の記録から集めて、ロードマップに書く。
- A2: マージの後に `workflow_dispatch` を一度動かし、`check.sh` が exit 0 で終わることを、実行の記録で確かめる。

実装のプルリクエストをマージした時点ではステータスを `accepted-pending` のままとし、A1 と A2 を確かめた後に `accepted` にする。

## テスト設計

ワークフローの始まり方、`check.sh` を呼ぶこと、`CABAL_DIR` の段は、`scripts/ci/test.sh` のテストで確かめる。
GitHub は既定のブランチにあるワークフローだけを `workflow_dispatch` で始めるので、A2 はマージの後に確かめる（この決まりは GitHub の文書で確かめていない。未確認）。
A2 が通らないときは、直すプルリクエストを出し、マージの後にもう一度動かす。
A1 は、5 回の実行がたまった後に測る。

## トレードオフ

本体の変更が証明の検査を壊しても、マージの前には分からず、次の夜間の実行で分かる。
検査は手元で約 15 分かかるので、プルリクエストのたびに待つより、夜間に一日一回動かすほうがよいと、メンテナーは判断した。
Linux の実行機で検査がそのまま通るかは、まだ確かめていない。
通らないときは、A2 の段で直す。

## 参考文献

- [root ADR 0201](0201-pin-cabal-dir-in-ci.md)
- [root ADR 0352](0352-prove-pagination-in-lean.md)
- [root ADR 0476](0476-reject-drop-caps-that-cannot-fit-an-empty-column.md)
- [root ADR 0484](0484-run-the-grammar-proof-only-at-night.md)
- [root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)
