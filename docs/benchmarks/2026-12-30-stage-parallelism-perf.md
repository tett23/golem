# 段ごとの並列数と中間表現の数の計測（2026-12-30）

[root ADR 0831](../adr/0831-record-parallelism-and-ir-counts-of-stages.md) の受けいれ条件 A2 と A3 を、マニュアルで確かめた。
結論として、二つの条件をどちらも満たした。
生データは次の三つのファイルに保存した。

- [2026-12-30-stage-parallelism-perf.tsv](2026-12-30-stage-parallelism-perf.tsv)：各回のビルドの時間、命令数、割り当て量、出力の SHA-256
- [2026-12-30-stage-parallelism-perf-stages.tsv](2026-12-30-stage-parallelism-perf-stages.tsv)：詳しい記録の区間ごとの時間と並列数
- [2026-12-30-stage-parallelism-perf-ir.tsv](2026-12-30-stage-parallelism-perf-ir.tsv)：区間ごとの中間表現の数

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3。`cabal build exe:golem` でビルドした。配布用のアーカイブは作っていない。
- 変更前（`before`）: `main` の `a1a98315b`
- 変更後（`after`）: 枝 `poc/timings-parallelism` の `fbea5d6d7`。`a1a98315b` に、この変更の実装を足したコミットである。
- 書籍: マニュアル（576 ページ）
- コマンド: `golem build --target pdf --format json --no-notices --source-map` を `/usr/bin/time -l` の下で動かした。`+RTS -s` も付けて割り当て量を読んだ。

計測の間、ほかのビルドが同じマシンで動いていて、1 分の平均負荷は 200 から 450 ほどだった。
このため、経過時間と CPU 時間は比べる値に使わない。
各回の直前の負荷は記録していない。

## 段ごとの並列数（A2）

`--timings-detail` を付けて、`-N1` と既定（`-N`、10）で一回ずつ組んだ。
`layout.compose` の `runnableParallelism` を、三周の `runnableNs` の和を `elapsedNs` の和で割って求めた。

| Capability の数 | 1 周め | 2 周め | 3 周め | 三周の計 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 1.10 | 1.14 | 1.07 | 1.10 |
| 10 | 4.27 | 2.43 | 2.39 | 3.73 |

`-N1` の値は、どの周でも 1.2 以下だった。
既定の値は、どの周でも `-N1` の 2 倍以上だった。

## 計測を付けないビルド（A3）

`-N1` で、変更の前と後を交互に三回ずつ動かした。

| 指標 | 変更前の最小 | 変更後の最小 | 増えかた |
| --- | ---: | ---: | ---: |
| 割り当て量（GB） | 52.4304 | 52.4300 | -0.001% |
| 命令数（10 億） | 284.0502 | 284.1477 | 0.034% |

割り当て量の差は 1% より十分に小さい。
命令数は同じバイナリでも最大 4.5% ばらついたので、命令数だけでは 1% の差の有無を見分けられない。

## 出力

PDF、`layout-map.json`、`pages.json` の SHA-256 は、上の八回のビルドですべて一致した。
