# ADR 0861: 章の構文解析と書体の埋め込みを並列にしない

Status: rejected

## 文脈

Golem は、ほかのビルドで CPU が埋まっている Mac でも、マニュアルのプレビューを 15 秒以内に終えることを目標にしている。
段落の組版はすでに並列に動く。
一方、章の構文解析と書体の埋め込みは、一つずつ順に動く。
そこで、この二つを並列にすればビルドが速くなるかを試した。

## 調査した事項

マシンは Apple M1 Max（10 コア）、GHC は 9.10.3 である。
試作の分岐点は [`4a65cadca`](https://github.com/tett23/golem/tree/4a65cadcac7b0a4ea8a3b498d38f86030d78683a) である。
入力はユーザーマニュアル（576 ページ、以下「マニュアル」）で、`golem build --target pdf --no-notices --source-map` の命令数を `/usr/bin/time -l` で測った。
G は 10 億を表す。
計測の間、ほかのビルドが CPU を使っていた。

### 試した内容

章の構文解析の試作は、`import` をたどる前に全部の章を読み、章ごとの構文解析を `par` で別のコアに渡す（[`Project.hs`](https://github.com/tett23/golem/blob/aeaba8c67b7fb45740ce4a823399528eac7d24f3/modules/golem-project/src/Golem/Project.hs#L234-L235)）。
`import` をたどる順序と diagnostics の順序は変えない。
変更はコミット [`aeaba8c67`](https://github.com/tett23/golem/commit/aeaba8c67b7fb45740ce4a823399528eac7d24f3) にある。

書体の埋め込みの試作は、書体ごとに一つのスレッドを起こし、サブセットを作る処理を同時に動かす（[`Draw.hs`](https://github.com/tett23/golem/blob/18565e84f51d880abb93b7e4c2eca3ae9a7d1e22/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L553-L559)）。
変更はコミット [`18565e84f`](https://github.com/tett23/golem/commit/18565e84f51d880abb93b7e4c2eca3ae9a7d1e22) にあり、[`1c87ba2de`](https://github.com/tett23/golem/commit/1c87ba2de0b5066c3ca5bde8e17c2ea83a681eeb) で取り消した。

### 測った値

章の構文解析を並列にすると、マニュアルの命令数は減らず、増えた。
次の値は、バイナリを交互に動かした [記録](https://github.com/tett23/golem/blob/1dd3d65e118c3c9ac8d84ca02bacf289d84325bd/poc-results/parse-and-cache.txt) による。

| 版 | 命令数（G） | CPU 時間（秒） | 最大 RSS（MB） |
| --- | ---: | ---: | ---: |
| 基準（`golem-p4`） | 244.5、248.3 | 39.76、37.52 | 4,879、5,234 |
| 並列（`golem-p5`） | 252.1、261.2 | 45.48、44.34 | 5,029、5,148 |
| 並列（`golem-p6`） | 254.6、255.1 | 37.71、42.38 | 5,119、5,712 |

出力のハッシュは、6 回とも同じだった。
`golem-p5` と `golem-p6` の違いは、記録に書かれていない。
命令数が増えた理由は未確認である。

書体の埋め込みを並列にしても、効果はなかった（[調査（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)）。
この試作の命令数と経過時間の値は、記録に残っていない。

書体の埋め込みは、もともとビルドの小さい部分である。
[調査（2026-12-26）](../research/2026-12-26-preview-speed-investigation.md) の計測では、CPU 時間は次のとおりだった。

| 本 | 書体の埋め込み（秒） | ビルドの全体（秒） |
| --- | ---: | ---: |
| マニュアル | 0.49 | 54.46 |
| 数理論理学 | 0.18 | 7.86 |
| 蟹工船 | 0.56 | 6.01 |
| スライド | 0.14 | 1.95 |

## 決定

章の構文解析と書体の埋め込みは、今のまま順に動かす。
二つの試作は `main` に入れない。

構文解析の試作は、枝 `poc/manual-preview-20s` では取り消していない。
この枝のほかの試作を `main` へ移すときは、`aeaba8c67` の変更を除く。

## 見直す条件

- 章の構文解析が、ビルド全体の CPU 時間の 1 割を超えたとき。
- 書体の数が多く、埋め込みがビルドの時間の多くを占める本が現れたとき。

## 不変条件

なし。
この ADR は試作を採らないことを決めるだけで、Golem の振る舞いを変えない。

## トレードオフ

CPU が空いているマシンでは、並列にすると経過時間が短くなる可能性が残る。
空いているマシンでの経過時間は未確認である。

## 参考文献

- [プレビューと組版の速さの調査（2026-12-26）](../research/2026-12-26-preview-speed-investigation.md)
- [中間表現を減らしてプレビューを速くする試行（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)
