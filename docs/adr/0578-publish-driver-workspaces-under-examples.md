# ADR 0578: golem-driver のワークスペースを examples に置く

Status: accepted-pending

## 文脈

Golem のプロジェクトを Aleph から開いて、組版の見本と回帰テストの入力を同じ場所で見たい。
ジェネラティブアートと、golem-driver のテストに使うプロジェクトを、main の `examples/` の下に置く。

## 調査した事項

- main の `modules/golem-driver/test/fixtures/` には `manifest.toml` を持つプロジェクトが 38 件ある。見本とは別に、`figures-external` など、単体の図版やフォントを置くディレクトリがある。
- golem-driver のテストに加えて、見た目の回帰テスト、決定性の検査、ブラウザーの検査、PDF の規格検査、配布前の検査が、このディレクトリにあるプロジェクトを読む。 [CI](../../.github/workflows/ci.yml) [見た目の検査の入力](../../scripts/visual/build.sh) [PDF の規格検査の入力](../../scripts/ci/conformance-pdfs.sh)
- `scripts/fixtures/` のスクリプトは、一部のプロジェクトにフォントや原稿のデータを用意する。 [フォントの用意](../../scripts/fixtures/copy-fonts.sh) [公開原稿の取得](../../scripts/fixtures/fetch-public-domain.sh)

## 実装すること

driver の fixture のうち、`manifest.toml` をプロジェクトのルートに持つディレクトリを、相対階層を保って `examples/driver/` に移す。
たとえば `modules/golem-driver/test/fixtures/specimens/drop-caps/latin/` は `examples/driver/specimens/drop-caps/latin/` に移す。
プロジェクトに属する原稿、フォント、設定、参照データを一緒に移す。
プロジェクトの外に単体で置く図版やフォントなどの試験入力は、引き続きテストの fixture に置く。

移動に合わせて、テスト、CI、フォントと原稿を用意するスクリプト、現行の案内文書を更新する。
新しいパスの入力についても、既存のジョブが変更を検知して動くようにする。
見た目の回帰テストと決定性の検査では、出力名と既存の参照値を保つ。
`examples/` から、各プロジェクトの場所と、組むために必要な準備をたどれるようにする。
エラーや notice の確認に使うプロジェクトには、期待する出力を案内に書く。
ジェネラティブアートは `examples/emet-generative-art/` に置く。

## 実装しないこと

見本の組版、目的、期待する diagnostic の変更。
既存のテストを始めるために必要な外部のフォントやプラグインの追加配布。

## 不変条件

- I1: 旧パスの 38 個のプロジェクトと新パスのプロジェクトは一対一に対応し、原稿と資源の相対配置を保つ。
- I2: 現行のテストと CI は移動後のプロジェクトを使い、従来の出力と diagnostic を検査する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `tempest` と `specimens/drop-caps/latin` | 相対階層が保たれ、移動先のマニフェストから組める | I1 |
| テストが直接読む `figures-external` の図版 | 元の fixture から読める | I2 |
| `examples/driver/kanikosen` の原稿だけを変更 | 当該入力を検査する既存の CI が動く | I2 |

## 受けいれ条件

- A1: `examples/driver/` の移動済みプロジェクトの数とファイルの対応を確認できる。
- A2: 既存の driver のテストと CI が通り、移動した見本を `manifest.toml` から組める。

## テスト設計

移動の前後で、38 件のマニフェストと所属ファイルの対応を検査する。
実データの変更を検出する CI の条件を確かめ、出力が見た目の参照と決定性の参照に一致することを確認する。
テストを追加するときは `root ADR 0578` と対応する不変条件または受けいれ条件の番号で名前を始める。

## トレードオフ

テストと Aleph の両方が一つのプロジェクトを使うため、見本の移動や名前の変更はテストの入口にも反映する。

## 参考文献

- [driver の fixture の案内](../../modules/golem-driver/test/fixtures/README.md)
