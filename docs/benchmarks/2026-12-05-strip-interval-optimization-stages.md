# 行の帯の区間を調べる処理の段階別計測

[root ADR 0535](../adr/0535-share-work-in-strip-interval-tests.md) の変更について、列挙テストの検査結果を共有した効果と、区間を求める本体を変更した効果を別々に測った。
測ったのは、頂点数ごとに 80 個を使う版の列挙部分である。
CI スイート全体の上限と比べた結果は、[サンプル数の計測記録](2026-12-05-strip-interval-test-samples.md) にある。

## 計測方法

2026-12-05 に、GitHub Actions の [run 47447159377](https://github.com/tett23/golem/actions/runs/47447159377) の [job 145439449845](https://github.com/tett23/golem/actions/runs/47447159377/job/145439449845) で測った。
計測用のコミットは `27aa32c4587649c580ef122b946b019c3e8a826e` である。
[計測ワークフロー](https://github.com/tett23/golem/blob/27aa32c4587649c580ef122b946b019c3e8a826e/.github/workflows/strip-stage-benchmark.yml) は、一つの実行ファイルを次の三つのモードで起動した。

- `old-separate` は、従来の `stripInside` を使い、不変条件ごとに区間と検査点を求める。
- `old-shared` は、従来の `stripInside` を使い、一回求めた区間と検査点を不変条件のあいだで共有する。
- `current-shared` は、交点を辺の組ごとに一度求める現在の `stripInside` を使い、区間と検査点を共有する。

どのモードにも、3 頂点から 6 頂点までの各 80 個と固定の 6 形状を渡した。
二つの塗り規則と 55 通りの帯を掛け合わせた 35,860 組で、[root ADR 0447](../adr/0447-find-the-strip-intervals-by-pieces-between-vertices-and-crossings.md) の不変条件 I1 から I3 を検査した。

同じ x86_64 Azure のジョブで、GHC 9.10.3、Cabal 3.18.2.0 と `rts_v` を使った。
各モードを独立のプロセスで 3 回ずつ起動し、起動順を巡回させた。
GNU time の `%e` を壁時計の秒数、`+RTS -s -RTS` の `bytes allocated in the heap` をヒープ割り当てとした。
実行ファイルの SHA-256 と RTS の設定は [環境記録](2026-12-05-strip-interval-optimization-stages/environment.txt) にある。

## 結果

| モード | 壁時計の 3 回（秒） | 壁時計の中央値（秒） | ヒープ割り当ての中央値（バイト） |
| --- | --- | ---: | ---: |
| `old-separate` | 5.96、5.94、5.89 | 5.94 | 7,240,268,448 |
| `old-shared` | 4.05、4.08、4.13 | 4.08 | 4,794,385,584 |
| `current-shared` | 4.13、4.08、4.11 | 4.11 | 4,805,037,712 |

共有化で壁時計の中央値は 31.3% 減り、ヒープ割り当ては 33.8% 減った。
共有化した二つのモードの壁時計の範囲は重なり、本体の変更によるこの入力での時間短縮は観測されなかった。
本体を変更すると、割り当ては 10,652,128 バイト（0.22%）増えた。

9 回とも不変条件の検査を通過した。
[9 回の集計](2026-12-05-strip-interval-optimization-stages/results.tsv) を、各回の GNU time、RTS、標準出力の生ログと照合した。
元の [GitHub Actions 成果物](https://github.com/tett23/golem/actions/runs/47447159377/artifacts/15900841278) をそのまま保存した [ZIP](2026-12-05-strip-interval-optimization-stages/strip-stages.zip) の SHA-256 は、`a6b2ec1df4042dcc9774e5daa9a8f2b8ddd4ea233b290bb08b7ca6f0b60f2e04` である。
