# ADR 0499: Lean への移行を終えたら Alloy をリポジトリから消す

Status: accepted-pending

## 文脈

改ページの規則は、Alloy のモデル（`docs/golem-layout/models/pagination.als`）で、規則が両立するかを小さな範囲で調べている（[root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md)、[root ADR 0208](0208-widen-lightweight-formal-methods.md)）。
[root ADR 0352](0352-prove-pagination-in-lean.md) は、このモデルの 42 のコマンドを Lean の定理に移すと決めた。
0352 は、移行を終えたときに Alloy の定期実行を止めると決めた（0352 の 67 行）が、モデル、検査のスクリプト、CI のワークフロー、文書の記述は残る。

メンテナーは、2026-12-02 に、Lean への移行を終えたら、Alloy をリポジトリから消し、依存と文書からも消すと決めた。
同じ規則を二つの道具で保つと、規則を変えるたびに両方を直す手間がかかるうえ、片方が古くなっても気づきにくいためである。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、`git grep -il alloy` と `git ls-files` で次のことを確かめた。

### Alloy のもの

- Alloy のモデルは、`docs/golem-layout/models/` の `pagination.als` 一つだけである。
  同じ場所に、`README.md`（0204 が求めた、両立しない規則の組と最も小さい例の記録）、`expected.txt`（コマンドごとの解の有無）、`nightly.txt`（夜間に走らせるコマンド）がある。
- モデルを走らせるのは、`scripts/models/check.sh` と、二つのワークフロー（`.github/workflows/models.yml`、`.github/workflows/models-nightly.yml`）である（[root ADR 0235](0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)、[root ADR 0242](0242-run-the-heavy-commands-of-the-alloy-models-every-night.md)）。
  二つのワークフローは、版と SHA-256 で固定した Alloy 6.2.0 の jar を取り、実行機の Java（`JAVA_HOME_17_X64`）で走らせる。
- `scripts/ci/test.sh` に、`scripts/models/check.sh` のテスト（2880 行あたりから）、キャッシュのキーの一覧の `models.yml` の行（2053 行）、二つのワークフローの形の検査（3070-3074 行）がある。
  `scripts/wasm/compare.sh` の 137 行の注釈も Alloy に触れる。
- `docs/budgets.md` の 52 行は、Alloy のモデルの CI の時間の予算（0242）である。
- `experiments/pagination-proof` では、`check-alloy-diff.sh` と `check-alloy-witnesses.sh` が Alloy（`alloy6`）を走らせて、Lean の定理と照らす。
  `README.md` も、Alloy を走らせる手順を書く。

### Lean の証明が Alloy のファイルに頼っているところ

`experiments/pagination-proof/check.sh` は、`pagination.als` から `run` のコマンドの名前を取り出し、`expected.txt` と `nightly.txt` の名前と比べ、42 個であることを確かめる（[check.sh#L1-L17](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/experiments/pagination-proof/check.sh#L1-L17)）。
`Pagination.lean` は、Alloy の述語を写した定義を名前空間 `Alloy` に持ち、`check.sh` は、コマンドの名前の定理がその名前空間にあることを確かめる（[check.sh#L50-L54](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/experiments/pagination-proof/check.sh#L50-L54)）。
`check.sh` は、`.github/workflows/pagination-proof.yml` が毎晩走らせる（[root ADR 0485](0485-run-the-pagination-proof-at-night.md)）。
そのため、`docs/golem-layout/models/` を消すだけでは、`check.sh` が落ちる。

### 文書

`README.md`（888 行、1143-1146 行）、`CONTRIBUTING.md`（123-132 行の「規則の Alloy のモデル」の節、487-492 行）、`CONTRIBUTING.en.md`（113 行からの同じ節、425-429 行）、`docs/roadmap.md`（46 行、286 行）が Alloy を書く。
`docs/roadmap.md` の 286 行の未決事項は、モデルのコマンド `needSpaceAllButGreedy` の解と、`docs/golem-layout/models/README.md` を引いている。
`docs/specifications.md`、`manual/`、`manual-dev/`、`docs/glossary.md` には、Alloy の記述は無い。

コミット済みの ADR（0204、0206、0208、0209、0235、0242、0295、0351、0352、0485 と golem-layout の ADR など）、監査の記録（`docs/audits/`）、調査の文書（`docs/research/` の 49 ファイル）、CI の時間の記録（`docs/ci-timings/`）も Alloy を書く。
`modules/golem-driver/test/fixtures/pd/nightmare-abbey/nightmare-abbey.gm` には、英語の語としての alloy が出てくる。

### 0352 のステータス

0352 のステータスは `superseded-pending [...]` である。
実装を終えたときの遷移は、`superseded [...]` になる。

## 実装すること

### 消す時期

[root ADR 0352](0352-prove-pagination-in-lean.md) の移行の完了（0352 の 65-66 行：42 のコマンドの対応、一般化できる性質の証明、実装との境界の例の照合がそろい、未証明の項目と説明の無い反例が無いこと）を確かめ、0352 のステータスを `superseded [...]` にするプルリクエストの後に、別のプルリクエストで消す。
完了の前には消さない。

### 先に移すもの

- 42 のコマンドの名前の一覧を、`experiments/pagination-proof/` の下のファイルに移す。
  `check.sh` は、`pagination.als`、`expected.txt`、`nightly.txt` の代わりに、この一覧と Lean の定理を照らす形に直す。
- `docs/golem-layout/models/README.md` の記録（両立しない規則の組と最も小さい例）を、`docs/research/` の新しい文書に移す。
  `docs/roadmap.md` の 286 行の未決事項は、Alloy のコマンドの名前を使わずに、両立しない規則の組と例を書く文に直し、リンクを移した文書に向ける。

### 消すもの

- `docs/golem-layout/models/` の全体（`pagination.als`、`README.md`、`expected.txt`、`nightly.txt`）。
- `scripts/models/check.sh` と、`scripts/ci/test.sh` のその検査のテスト、キャッシュのキーの一覧の `models.yml` の行、二つのワークフローの形の検査。
- `.github/workflows/models.yml` と `.github/workflows/models-nightly.yml`。
- `experiments/pagination-proof` の `check-alloy-diff.sh` と `check-alloy-witnesses.sh`、その二つだけが使うファイル、`README.md` の Alloy を走らせる手順。
- `docs/budgets.md` の 52 行（Alloy のモデルの CI の予算）。
- `README.md`、`CONTRIBUTING.md`、`CONTRIBUTING.en.md`、`docs/roadmap.md` の 46 行の Alloy の記述と、`scripts/wasm/compare.sh` の 137 行の注釈。
  `CONTRIBUTING.md` と `CONTRIBUTING.en.md` の「規則の Alloy のモデル」の節は、規則を足すか変える ADR が、`experiments/pagination-proof` の Lean の証明を直して `check.sh` を手元で走らせ直す手順（0352 の 67 行の手順）に置き換える。

### 変えないもの

- コミット済みの ADR、監査の記録、`docs/research/` の既存の文書、`docs/ci-timings/` は変えない。
- `Pagination.lean` の名前空間 `Alloy` の名前は変えない（名前を変えると、0352 の定理の名前の決まりと、研究の文書の参照が崩れるため）。

### ステータスの記録

採択したら、次のステータスを記録する（`by` はどれもこの ADR）。

| ADR | `part` | `kind` |
| --- | --- | --- |
| [root ADR 0352](0352-prove-pagination-in-lean.md) | `テスト設計 の 完了時に Alloy の定期実行を終了すること` | `supplement` |
| [root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md) | `5. Alloy のモデル と、テスト設計 の Alloy のモデル` | `replace` |
| [root ADR 0206](0206-pagination-points-the-invariants-did-not-decide.md) | `9. 文書 の Alloy のモデルの述語とコマンド` | `replace` |
| [root ADR 0208](0208-widen-lightweight-formal-methods.md) | `Alloy の運用 と ADR の段での Alloy` | `replace` |
| [root ADR 0235](0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md) | `Alloy のモデルの検査` | `replace` |
| [root ADR 0242](0242-run-the-heavy-commands-of-the-alloy-models-every-night.md) | 全体（`null`） | `replace` |

消したプルリクエストで、0242 のステータスを `deprecated` にする。
予算の一覧の行を消すのは、この ADR が 0242 の予算を取りやめるためである。

## 実装しないこと

移行の完了の前に、Alloy のものを消さない。
コミット済みの ADR、監査の記録、調査の文書、CI の時間の記録は変えない。
Lean の証明の範囲を広げることは、この ADR では決めない。

## 不変条件

- I1: 消した後のリポジトリに、`.als` のファイル、`docs/golem-layout/models/`、`scripts/models/`、`.github/workflows/models.yml`、`.github/workflows/models-nightly.yml` は無い。
- I2: 消した後の `README.md`、`CONTRIBUTING.md`、`CONTRIBUTING.en.md`、`docs/roadmap.md`、`docs/budgets.md`、`.github/workflows/`、`scripts/` の地の文とコードに、Alloy の記述は無い（ADR へのリンクのファイル名に含まれる語を除く）。
- I3: 消した後も、`experiments/pagination-proof/check.sh` は終了コード 0 で終わり、毎晩の `pagination-proof.yml` も成功する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 消した後の `git ls-files '*.als' 'docs/golem-layout/models/*' 'scripts/models/*' '.github/workflows/models*.yml'` | 空 | I1 |
| 消した後の、I2 に挙げたパスの `git grep -i alloy` | ADR へのリンクのファイル名のほかに無い | I2 |
| 消した後の `check.sh` | 終了コード 0、42 の定理の対応を確かめる | I3 |
| 移行の完了の前 | 何も消さない | なし |

## 受けいれ条件

なし。
不変条件の確かめで足りるためである。

## テスト設計

I1 と I2 は、`root ADR 0499 I1`、`I2` を名前に入れた検査を `scripts/ci/test.sh` に置き、消した後に Alloy の記述が戻らないことを確かめ続ける。
検査は、検査を書いた `scripts/ci/test.sh` 自身の行を除いて数える。
I3 は、消すプルリクエストで `check.sh` を動かし、結果をプルリクエストに書く。
その後の毎晩の実行の成功で、確かめ続ける。

## トレードオフ

Alloy のモデルは、規則を書く段で、小さな反例を数秒から数分で見つけられる。
Lean の証明は、規則を変えるたびに証明を直す手間が大きく、反例を見つける道具としては重い。
それでも、同じ規則を二つの道具で保つ手間と、片方が古くなる危うさを避けるほうを選んだ。

`Pagination.lean` の名前空間 `Alloy` は、Alloy を消した後も名前だけ残る。

## 参考文献

- [root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md)
- [root ADR 0208](0208-widen-lightweight-formal-methods.md)
- [root ADR 0235](0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)
- [root ADR 0242](0242-run-the-heavy-commands-of-the-alloy-models-every-night.md)
- [root ADR 0352](0352-prove-pagination-in-lean.md)
- [root ADR 0485](0485-run-the-pagination-proof-at-night.md)
