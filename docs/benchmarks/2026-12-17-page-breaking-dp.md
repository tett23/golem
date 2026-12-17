# マニュアルの改ページ動的計画法のビルド時間

[root ADR 0655](../adr/0655-choose-page-breaks-by-dynamic-programming.md) の受けいれ条件 A5 として、利用者マニュアル（`manual/`）の PDF を `page-breaking = "greedy"` と `"optimal"`（既定、`page-shortfall = 2`、`figure-distance-weight = 10`）で組み、時間を計測した。
macOS arm64 で GHC 9.10.3（`-O1`）の `golem build --target pdf` を実行し、毎回 `build/` を消してから交互に 3 回ずつ `/usr/bin/time -p` で測った。
[各回の計測値](2026-12-17-page-breaking-dp.tsv) に実時間、ユーザー CPU 時間、システム CPU 時間を記録した。

| モード | 実時間の中央値（秒） | ユーザー CPU 時間の中央値（秒） | システム CPU 時間の中央値（秒） |
| --- | ---: | ---: | ---: |
| `greedy` | 55.91 | 32.64 | 2.20 |
| `optimal` | 86.43 | 40.75 | 2.17 |

ユーザー CPU 時間の中央値は 32.64 秒から 40.75 秒（約 1.25 倍）になり、実時間の中央値は 55.91 秒から 86.43 秒（約 1.55 倍）になった。
