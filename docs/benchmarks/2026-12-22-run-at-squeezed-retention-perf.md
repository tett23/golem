# runAtSqueezed の保持と CPU の前後計測（2026-12-22）

[root ADR 0762](../adr/0762-reduce-run-at-squeezed-heap-retention.md) の受けいれ条件 A1 から A4 の確かめとして、`runAtSqueezed` の単一クラスタの判定、`trackingAfter` の線形化、`advanceAt` の局所化、および `deTextEntries` の正格化の前後で、`manual` と数学書 3 冊を計測した。
生データは [2026-12-22-run-at-squeezed-retention-perf.tsv](2026-12-22-run-at-squeezed-retention-perf.tsv) に保存した。
結論として、出力は変わらず、`$wrunAtSqueezed` の CPU と割当の比率は下がったが、`$wrunAtSqueezed` の帯の保持は 603.2 MB から 601.7 MB にしか減らず、A2 の 150 MB 未満を満たさなかった。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`）
- 変更前: `origin/main` の `3d5f4ddd1` のコードからビルドした `exe:golem`（実装の直前に計測した）
- 変更後: 同じ worktree で [root ADR 0762](../adr/0762-reduce-run-at-squeezed-heap-retention.md) の変更を入れてビルドした `exe:golem`
- 書籍: `manual` と数学書 3 冊（`stats`、`types`、`category`）をワークツリーの外に複製し、フォントを置いた。`manual` の `build-info.gm` は `GOLEM_MANUAL_COMMIT` に 0 を 40 桁並べた値を与えて書き、両方のバイナリで同じものを使った。
- `-O1` の計測: 空の `XDG_CACHE_HOME` で一度ビルドしてから、`.golem/cache` と `build` を消して `<golem> build --target pdf --timings <out.json> +RTS -T -s -RTS` を動かした。`manual` は 3 回、数学書は 1 回である。変更前の 1 組目は 3 回目が 42 秒かかり、ほかの処理と重なったとみて、3 回を測り直した値を使った。
- プロファイル: `--builddir=dist-prof --enable-profiling --profiling-detail=late --ghc-options="-O1 -rtsopts"` で変更前と変更後のコードをそれぞれビルドし、温めたあとの 1 回を計測した。CPU の比率は `+RTS -N1 -p -s -RTS` で 2 回ずつ、ヒープは `+RTS -hc -s -RTS` と `+RTS -hd -hc$wrunAtSqueezed -s -RTS` で 1 回ずつであり、イベントログ（`-l`）は採らなかった。

## A1: 出力の一致

PDF の SHA-256 は、4 冊とも変更前と変更後で同じだった。

| 書籍 | SHA-256 |
| --- | --- |
| `manual` | `8da7e998f3364049e66a6ae9b9a5cdd89217c1430e7377263ec333e0639cb7cc` |
| `stats` | `d936c7e8b0c5b9abe262dcd13d85603bf11925c1176f7371334a4eca973a3299` |
| `types` | `4fd464f33b3fdd6030d89033a65997419c7e89d51585db5b373e0fc3de9d76bb` |
| `category` | `917dbec3591f78f35d7b3b188c00d7a6499acdbc6bbfad05bfdaefe07df9d8a0` |

## A2: ヒープの保持

`-hc` の `.hp` で、帯ごとに標本の最大値を比べた。
帯の番号はコストセンターの積み重ねの番号で、実行ごとに変わるため、ラベルの先頭の名前で対応をとった。

| `-hc` の帯 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| `$wrunAtSqueezed/$wrun...`（ADR の旧 CC `36318`） | 597.2 MB | 595.8 MB | -0.2% |
| 先頭が `$wrunAtSqueezed/` の帯の和の最大 | 603.2 MB | 601.7 MB | -0.2% |
| `$wdrawLineAt/$wentryA...`（ADR の旧 CC `36285`） | 142.9 MB | 142.9 MB | 0% |
| `occurrences/$wrunAtSq...` | 16.6 MB | 16.6 MB | 0% |
| `-hc` の実行の最大常駐（`+RTS -s`） | 2,493,959,504 | 2,491,805,688 | -0.1% |

A2 の二つの条件は、どちらも満たさなかった。
`$wrunAtSqueezed` の帯は 150 MB を大きく超えて残り、ADR が `actualTextOf` の経路とした `$wdrawLineAt/$wentryA...` の帯も減らなかった。
`-hc` の帯には、ラベルの先頭が `actualTextOf` のものは変更前にも無かった。
ADR の文脈は、研究記録がコストセンターの番号を `.prof` の行に当てて `actualTextOf` と読んだ値を引いている。
本計測で同じように、変更前の `-hc` の帯の番号 35647 を同じバイナリの `-p` の実行の `.prof` に当てると、`Golem.Project.Feature` の `poly_go2` に当たり、帯のラベルの `$wrunAtSqueezed` と合わなかった。
そのため、別の実行の `.prof` に番号を当てた対応は確かでないと判断した。

## A4: 旧 CC `36318` の保持の正体

`-hd -hc$wrunAtSqueezed` で、`$wrunAtSqueezed` が作った閉包をピークの標本で種類ごとに足した。

| 閉包の種類 | 変更前 | 変更後 |
| --- | ---: | ---: |
| `Golem.Typeset.Draw` の関数とサンク | 407.3 MB | 406.4 MB |
| タプル | 68.8 MB | 68.8 MB |
| リストのセル | 43.4 MB | 43.4 MB |
| `GHC.Internal.Data.OldList` の閉包 | 21.0 MB | 21.0 MB |
| `GHC.Internal.Base` の閉包 | 18.6 MB | 18.6 MB |
| `Rect` | 16.3 MB | 16.3 MB |
| `IS` | 15.3 MB | 15.3 MB |
| 合計（ピーク） | 603.2 MB | 601.7 MB |

`Golem.Typeset.Draw` の閉包の上位は、`$wmark`（37.3 MB）、`go204`（30.3 MB）、`segments`（25.6 MB）、`replacement`（11.7 MB）、`$wturnedAt`（11.7 MB）など、`runAtSqueezed` の局所の関数とまだ評価されていないサンクだった。
保持の正体は、ページの印の列のうちまだ評価されていない部分であり、`deTextEntries` を正格にしても、全ページの描画が終わるまで印の列が評価されないので残る。
ADR の「実装すること」の 4 にある関門のとおり、`P.ActualText` の二パス化を後続の ADR で扱う。

## A3: CPU と割当の比率

`.prof` の先頭の表の `$wrunAtSqueezed` の行を比べた。

| 指標 | 変更前（2 回） | 変更後（2 回） |
| --- | --- | --- |
| `%time` | 4.5%、4.6% | 3.6%、3.3% |
| `%alloc` | 5.3%、5.3% | 4.6%、4.6% |
| `.prof` の total time（ティック） | 19,675、21,399 | 16,665、17,405 |
| `.prof` の total alloc | 46,630,894,000 | 46,290,154,608 |

`Golem.Typeset.TextLayer` のうち名前に `actualText` か `occurrences` を含むコストセンターの呼び出しの木の和は、呼び出し回数 814,328 回で 0.4% と 0.3% から、407,164 回で 0.2% と 0.0% に減った。
A3 の、実装の直前の基準以下になる条件を満たした。

## `-O1` の割当と時間

`-O1` の値は `manual` の 3 回の中央値である。

| 指標 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| 総割当 | 47,094,350,088 | 46,751,947,808 | -0.73% |
| 最大常駐 | 1,319,146,032 | 1,321,225,912 | +0.16% |
| 全体の秒 | 13.095 | 12.740 | -2.71% |
