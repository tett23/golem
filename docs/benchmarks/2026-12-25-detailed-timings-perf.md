# ビルドの段ごとの詳しい計測（2026-12-25）

[root ADR 0801](../adr/0801-record-build-stages-in-detail.md) の受けいれ条件 A1、A2、A3 を、マニュアルで確かめた。
結論として、三つの条件をどれも満たした。
生データは [2026-12-25-detailed-timings-perf.tsv](2026-12-25-detailed-timings-perf.tsv)（各回のビルド）と [2026-12-25-detailed-timings-perf-stages.tsv](2026-12-25-detailed-timings-perf-stages.tsv)（詳しい記録の段ごとの CPU 時間）に保存した。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`、`MACOSX_DEPLOYMENT_TARGET=14.0`）。リリースと同じく `cabal build exe:golem` でビルドした。配布用のアーカイブは作っていない。
- 変更前（`before`）: `main` の `e144dacf7`
- 変更後（`after`）: `9cbb2b2c1`（詳しい計測の実装に、同じ `main` をマージしたコミット）。測ったバイナリは、[ADR 0801](../adr/0801-record-build-stages-in-detail.md) の本文の語を直す前の同じソースからビルドした。
- 書籍: `9654ef2c1` のマニュアルに、フォントを置いたもの
- 手順: `build` と `.golem` を消してから、`golem build --target pdf` を動かした。最初に一回ずつ動かした結果（`warmup`）は、集計に入れない。`before` と `after` の順番は、組ごとに入れ替えた。
- CPU 時間: `wait4` が返す、ユーザー時間とシステム時間の和

計測の間、ほかのビルドが同じマシンで動いていた。
1 分の平均負荷は 41 から 115 で、各回の直前の CPU の空きは 0% から 21% だった。

## 計測を指定しないビルド（A3）

CPU 時間の中央値は、変更前が 38.00 秒、変更後が 37.11 秒だった。
増えかたは −2.3% で、2% 以内という条件を満たす。

| 指標 | 回数 | 変更前 | 変更後 | 増えかた |
| --- | ---: | ---: | ---: | ---: |
| CPU 時間の中央値（秒） | 5 | 38.00 | 37.11 | −2.3% |
| CPU 時間の範囲（秒） | 5 | 33.23〜41.39 | 34.25〜44.95 | |
| 命令数の中央値（10 億） | 3 | 247.12 | 247.10 | −0.0% |

ただし、CPU 時間は同じバイナリでも 8 秒から 11 秒揺れた。
この揺れは 2% より大きいので、CPU 時間だけでは、2% の増えかたの有無を見分けられない。
速くなったとも言えない。

そこで、負荷の影響を受けにくい命令数を `/usr/bin/time -l` で三回ずつ測った（`kind` が `instructions` の行）。
命令数の中央値の差は 0.01% だった。
この六回で書き出した PDF は、すべて同じバイト列だった。

## 段ごとの CPU 時間（A1）

一つの JSON から、行われたすべての段の CPU 時間を読めた。
次の表は、`--timings` と `--timings-detail` を付けた三回の中央値である。
`layout.round` は一回のビルドに三つあり、その段は三周の和で示す。

| 段 | CPU 時間（秒） |
| --- | ---: |
| `evaluate` | 4.54 |
| `evaluate.load` | 1.05 |
| `evaluate.extensions` | 3.26 |
| `evaluate.assets` | 0.01 |
| `evaluate.static` | 0.02 |
| `evaluate.s0` | 0.13 |
| `evaluate.s1` | 0.04 |
| `pdf.layout` | 17.44 |
| `layout.compose` | 8.85 |
| `layout.flow` | 4.01 |
| `layout.paginate` | 3.95 |
| `pdf.draw` | 8.50 |
| `pdf.embed` | 2.21 |
| `pdf.serialize` | 3.71 |
| `build`（全体） | 38.66 |

`--source-map` は付けていないので、`pdf.sourceMap` の区間はない。

## 段に入らない時間（A2）

`evaluate` と `pdf.layout` の `selfCpuNs` は、三回とも `cpuNs` の 10% を下回った。

| 区間 | 1 回め | 2 回め | 3 回め |
| --- | ---: | ---: | ---: |
| `evaluate` | 0.01% | 0.01% | 0.01% |
| `pdf.layout` | 0.36% | 0.39% | 0.44% |
