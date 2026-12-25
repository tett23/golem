# ADR 0681: 文書だけの変更で CI のビルドとテストを省く

Status: superseded [{"part":"I2 のうち `scripts-macos` の実行の条件と、I3 で省略を認める条件","by":["docs/adr/0817-run-the-macos-script-tests-only-for-script-changes.md"],"kind":"replace"}]

## 文脈

文書だけの更新でも文書と ADR と記録を検査する。
ビルドとテストの入力に変化がない更新では、ビルドとテストを省く。

## 調査した事項

既定ブランチのコミット `20d53d5841` にある [`.github/workflows/ci.yml`](../../.github/workflows/ci.yml) を確認した。
提案用のコミット `13acde283` でも changes が build を返し、scripts-linux と editors はこの出力を参照せずに開始する。
集約ジョブ ci は [gate.sh](../../scripts/ci/gate.sh) に各ジョブの結果を渡す。

## 実装すること

### アルゴリズム（変更の分類）

既存の changes で、PR は merge-base と head、既存ブランチへの push はイベントの before と after を比較する。
変更パスを NUL で分け、改名は移動元と移動先の両方を調べる。
PR の分類にはベース側の判定器を使い、判定器の欠落、比較不能、空の差分、新規ブランチと分類対象外のイベントではビルドする。

すべてが入力に使わない README、CONTRIBUTING または確認済みの文書なら build を false とする。
コード、設定、ロックファイル、workflow、テストが読む文書と [root ADR 0669](0669-emet-recipes.md) の目録や参照先が含まれれば true とする。
[docs-refs.sh](../../scripts/ci/docs-refs.sh) の検査を続け、未分類のパスでもビルドする。

### 必須チェックの維持

[root ADR 0009](0009-ci-speed.md) と [root ADR 0097](0097-ci-same-path-before-build-and-env-check-runner.md) に関わる scripts-linux の実行条件を変更する。
scripts-linux は文書に関する検査と action の固定の確認を続け、ビルドが必要なときだけテスト環境を準備してスクリプトをテストする。
editors は build が false のときだけ省く。
文書、ADR、監査とベンチマークの記録と必要な予算の検査、既存の必須チェック名と対象イベントを保つ。
gate.sh は changes の成功と明示的な省略条件の両方を満たすジョブに限ってスキップを認め、必要なジョブの失敗、中断と予期しないスキップを拒む。

## 実装しないこと

リリース専用 workflow の実行条件や成果物は変更しない。

## 不変条件

- I1: 文書だけと確かめられた変更では、文書と記録の検査を継続し、対象のビルドとテストを省く。
- I2: コード、ビルド・テスト入力、設定または workflow の変更があれば、既存のビルドとテストを実行する。
- I3: 必要なジョブが一つでも失敗、中断またはスキップになれば集約結果は成功しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 調査文書だけ | 文書検査を続け、ビルドを省く | I1 |
| テストで読む文書一つ | ビルドする | I2 |
| コードから文書へ改名 | 移動元を検出してビルドする | I2 |
| 空の差分または比較不能 | ビルドする | I2 |
| build が true で editors を省略 | 集約に失敗 | I3 |

## 受けいれ条件

- A1: 既に CI が対象にしている PR とブランチの push で、文書だけかを判定する。
- A2: コード混在、ビルド入力の文書、入力を含む改名、差分取得不能でビルドとテストを実行する。

## テスト設計

`root_adr0681_i1_docs` は README、CONTRIBUTING、調査文書と予算一覧で省ける処理と残る検査を照合する。
`root_adr0681_i2_inputs` はコード混在、目録、ビルド入力の文書と改名の両方向を試す。
`root_adr0681_i3_gate` は集約に渡す結果を一件ずつ失敗、中断、スキップに置き換えて判定する。
`root_adr0681_a1_events` は PR と複数コミットの push で先頭の変更も分類されることを調べる。
`root_adr0681_a2_fallback` は比較元の欠落、空の差分と判定器がない導入時の動作を確かめる。

## トレードオフ

パスを判定する前処理が増える。
判定の根拠を確認できない場合はビルドとテストを実行する。

## 参考文献

- [dotfiles ADR 0138](https://github.com/tett23/dotfiles/blob/master/docs/adr/0138-docs-layout-ci-rule-wording.md)
- [GitHub Actions の workflow 構文](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)
