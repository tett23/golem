# ADR 0825: 配布するサンプルの PDF を本番プロファイルで組む

Status: accepted-pending

## 文脈

[root ADR 0716](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md) は、サンプルの PDF と README を zip にまとめて配布すると決めた。
[root ADR 0781](0781-restore-the-release-workflow.md) は、公開する本の一覧とリリースでの確認を定める。
配布する PDF は、本番プロファイルの検査を通ったものに揃える。

## 調査した事項

公開対象の 25 冊を既存の Golem バイナリで `golem build --target pdf --profile prod` により確認し、すべて PDF の生成に成功した。
同じ本番プロファイルでターゲットを省くと、4 冊では PDF 固有の IR に対して G08118 が出た。
配布する組版の成果物は PDF である。

## 実装すること

リリースと夜間 CI が共有する `scripts/release/sample-books.sh` で、各冊を `golem build --target pdf --profile prod` により組む。
一覧による対象と除外の選択、zip の構成と PDF の形式は従来の決まりに従う。

ビルドの失敗には現在の終了処理を適用する。
通常の実行では最初に失敗した本で止まり、zip を作らずに終了する。
`--keep-going` では後続の本を組み続け、成功した本を zip に入れ、失敗を終了コードで伝える。
既定ブランチでの夜間 CI の失敗は、[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) の既存の報告により issue に記録される。

## 不変条件

- I1: zip 用に組む各冊について、ターゲットに `pdf`、プロファイルに `prod` を渡す。
- I2: 選ばれる本、除外される本、zip の構成、失敗した場合の終了コードと `--keep-going` の処理は、現在の配布手順の規則に従う。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 公開対象の本 | `build --target pdf --profile prod` で PDF を作り、zip に入れる | I1, I2 |
| 除外された本 | 組まずに zip から除く | I2 |
| 本番プロファイルの検査に失敗した本 | 通常の実行は zip を作らず終了し、`--keep-going` では後続を組む | I2 |

## 受けいれ条件

- A1: 配布スクリプトのテストで、Golem に渡す引数と、失敗時および `--keep-going` の振る舞いを確かめる。
- A2: 公開対象の 25 冊を本番プロファイルで組み、すべての PDF を生成できる。

## テスト設計

`scripts/release/test.sh` で、配布スクリプトの呼び出しを記録する Golem の代役に `--target pdf --profile prod` が渡ることを確かめる（I1、A1）。
同じテストで、既存の除外と zip の構成、失敗を与えたときの通常の実行と `--keep-going` の結果を確かめる（I2、A1）。
公開対象の本を本番プロファイルで組み、終了コードと PDF の有無を本ごとに確かめる（A2）。

## トレードオフ

本番プロファイルの検査対象が増えたとき、その条件を満たさないサンプルは配布の失敗として検出される。
公開対象は PDF なので、PDF に特有の IR を使う原稿も同じ手順で配布できる。

## 参考文献

- [root ADR 0716](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md)
- [root ADR 0781](0781-restore-the-release-workflow.md)
- [root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)
