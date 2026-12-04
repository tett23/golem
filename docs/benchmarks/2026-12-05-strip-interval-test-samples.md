# 行の帯の区間の列挙テストのサンプル数

[root ADR 0535](../adr/0535-share-work-in-strip-interval-tests.md) A1 のために、頂点数ごとの候補を 80 個、160 個、320 個の順に GitHub Actions の CI で測った。
各候補は、3 頂点から 6 頂点までについて同じ Weyl 列から選んだ多角形と、固定の 6 形状を含む。
各形状を二つの塗り規則と 55 通りの帯で検査する。

## 計測方法

CI の `tests-rest-b` で実行した `golem-geometry-test` の壁時計の秒数を使う。
各候補の同じコミットを、同じ CI のビルド設定と RTS 設定で測った。
クラウドはジョブログの `Cloud:` 行、秒数は [`suite-timeout.sh`](../../scripts/ci/suite-timeout.sh) が出力した `finished in` 行で確認した。
ログは `gh api --allow-escape-sequences repos/tett23/golem/actions/jobs/JOB/logs` で取得できる。

上限は [`suite-limits.tsv`](../../scripts/ci/suite-limits.tsv) のとおり、x86_64 AWS が 10 秒で、x86_64 Azure と aarch64 Azure が各 12 秒である。
秒数が上限と同じ場合は上限内とする。
採用するには、三つの環境のそれぞれで、独立した計測が 3 回とも上限内でなければならない。
再実行時に前のジョブの開始時刻、終了時刻、ログが再掲された場合は、元の実行を一回と数える。
たとえば、80 個の ARM Azure の第 2 試行には第 1 試行と同じジョブの開始時刻と終了時刻が記録されている。
試行ごとの時刻は `gh api repos/tett23/golem/actions/runs/47284134348/attempts/ATTEMPT/jobs` で確認した。

## 結果

| 頂点数ごとの多角形 | 計測したコミット | プルリクエスト |
| --- | --- | --- |
| 80 個 | `50b3bc245109e8b01ba3dc6701c0e98469936683` | [#1442](https://github.com/tett23/golem/pull/1442) |
| 160 個 | `8c47415cb6edabcfd43e5c0398c5acb3ae7aa0d7` | [#1475](https://github.com/tett23/golem/pull/1475) |
| 320 個 | `19fbe031eb423a577d269b7c00d5e4d3f7bb04fd` | [#1476](https://github.com/tett23/golem/pull/1476) |

| 頂点数ごとの多角形 | 環境 | 上限（秒） | 実測（秒）とジョブログ |
| --- | --- | ---: | --- |
| 80 個 | x86_64 AWS | 10 | [6](https://github.com/tett23/golem/actions/runs/47284134348/job/144877055660)、[7](https://github.com/tett23/golem/actions/runs/47284134348/job/145406758233)、[7](https://github.com/tett23/golem/actions/runs/47284134348/job/145428170615) |
| 80 個 | x86_64 Azure | 12 | [7](https://github.com/tett23/golem/actions/runs/47284134348/job/144897398248)、[6](https://github.com/tett23/golem/actions/runs/47284134348/job/144906866497)、[5](https://github.com/tett23/golem/actions/runs/47284134348/job/145396248106)、[9](https://github.com/tett23/golem/actions/runs/47284134348/job/145413074346)、[10](https://github.com/tett23/golem/actions/runs/47284134348/job/145419950474) |
| 80 個 | aarch64 Azure | 12 | [9](https://github.com/tett23/golem/actions/runs/47284134348/job/144877055776)、[8](https://github.com/tett23/golem/actions/runs/47284134348/job/144906866624)、[9](https://github.com/tett23/golem/actions/runs/47284134348/job/145396247965) |
| 160 個 | x86_64 AWS | 10 | [10](https://github.com/tett23/golem/actions/runs/47437145642/job/145405527262) |
| 160 個 | x86_64 Azure | 12 | [9](https://github.com/tett23/golem/actions/runs/47437145642/job/145414050337) |
| 160 個 | aarch64 Azure | 12 | [10](https://github.com/tett23/golem/actions/runs/47437145642/job/145405527195)、[13（超過）](https://github.com/tett23/golem/actions/runs/47437145642/job/145414050352) |
| 320 個 | x86_64 AWS | 10 | [18（超過）](https://github.com/tett23/golem/actions/runs/47439624802/job/145413944406) |
| 320 個 | aarch64 Azure | 12 | [23（超過）](https://github.com/tett23/golem/actions/runs/47439624802/job/145413944461) |

## 計測版と取り込み候補

80 個の計測コミットに main の `8b5bf340cf4d4ac432bd02620a199edfe30277e2` を取り込んだ。
取り込みの前後を `git diff` で照合し、golem-geometry の実装とテスト、依存する golem-length のライブラリ、CI ワークフロー、スイートの上限と起動設定、Cabal のプロジェクト設定に差分がないことを確かめた。
スイートの秒数は、取り込み前の計測コミットで得た値である。

## 判定

80 個は、三つの環境それぞれで 3 回以上上限内に収まった。
採用条件を満たした最大の候補は、頂点数ごとに 80 個である。
160 個と 320 個は、既存の上限を超えたため採用条件を満たさない。
上限を超えた計測では、スイートは最後まで実行された。
全列挙の CI 計測は未実施である。
