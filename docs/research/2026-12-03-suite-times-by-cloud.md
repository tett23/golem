# CI のテストのスイートの時間と実行機のクラウド（2026-12-03）

GitHub Actions の `ubuntu-24.04`（x86_64）の実行機には、AWS と Azure の二種類があり、テストのスイートの時間がクラウドで大きく違う。
この文書は、その計測の記録である。

## 計測のしかた

2026-12-03 に、main への push で成功した ci.yml の直近 25 回の実行から、`build (ubuntu-24.04, tests-driver-*)` と `build (ubuntu-24.04-arm, tests-driver-*)` のジョブのログを `gh api repos/tett23/golem/actions/jobs/<ジョブ>/logs` で取った。
各ログの先頭の `Cloud:` と `Region:` の行（ジョブ 143937633727 では `2026-12-03T01:41:39.1750187Z Cloud: Azure` と `2026-12-03T01:41:39.1749631Z Region: eastus`）と、`scripts/ci/suite-timeout.sh` が書く `golem-driver-<名前>-test: finished in <秒> seconds` の行を集めた。
集めた行は 84 行である。
テストのジョブのログが取れたのは 25 回のうち 14 回で、残りの 11 回にテストのジョブが無かった理由は確かめていない。
一つの実行の中でも、スイートによって数が違う（AWS の pdf は 7 回、page は 6 回）。
スイートは二つのテストのジョブ（tests-driver-a と tests-driver-b）に分かれていて、同じ実行の二つのジョブが別のクラウドに当たることがあるためと見込む（未確認）。

## 結果

| アーキテクチャ | クラウド（リージョン） | 回数 | page | output | pdf |
| --- | --- | --- | --- | --- | --- |
| x86_64 | AWS（us-east-1） | 6〜7 | 85、85、86、87、88、90 | 55、53、52、53、51、57 | 78、81、80、79、78、80、68 |
| x86_64 | Azure（eastus） | 7〜8 | 153、131、156、111、124、148、137、144 | 81、74、60、64、67、76、69、71 | 107、114、95、78、103、96、97 |
| aarch64 | Azure | 14 | 105〜141 | 53〜60 | 69〜106 |

数は、golem-driver-page-test、golem-driver-output-test、golem-driver-pdf-test の秒である。

## 読み取れること

- x86_64 では、AWS の実行機のスイートは時間が短く、ばらつきも小さい（page は 85〜90 秒）。
  Azure の実行機では、page が 111〜156 秒で、AWS の約 1.6 倍である。
- aarch64 の実行機は、どれも Azure だった。
- 今の上限（[root ADR 0292](../adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)）は、アーキテクチャごとに、二種類の実行機を混ぜた中央値の 2 倍である。
  x86_64 の page の中央値は、AWS の回が多いと AWS の値に寄るので、Azure の実行機では上限を超えうる。
  2026-12-03 には、page が 181 秒（PR #1413）と 195 秒（PR #1421）で上限 176 秒を超えた。
- 実行機の CPU の型は、ログに書かれていないので、確かめていない。
