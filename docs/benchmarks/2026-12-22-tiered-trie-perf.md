# メモ表の階層付き 8 分木の前後計測（2026-12-22）

[root ADR 0763](../adr/0763-optimize-trie-at-in-typeset-memo.md) の受けいれ条件 A1 から A3 の確かめとして、`Golem.Typeset.Memo` の木を階層付きの 8 分木に変える変更の前後で、`manual` と数学書 3 冊を計測した。
生データは [2026-12-22-tiered-trie-perf.tsv](2026-12-22-tiered-trie-perf.tsv) に保存した。
結論として、出力は変わらず、メモ表の参照の CPU の比率は 58% 減り、メモ表の木のピーク保持は 113.8 MB から 53.2 MB に減った。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`）
- 変更前: `origin/main` の `501087e3f` のコードからビルドした `exe:golem`（実装の直前に計測した）
- 変更後: 同じ worktree で [root ADR 0763](../adr/0763-optimize-trie-at-in-typeset-memo.md) の変更を入れてビルドした `exe:golem`
- 書籍: `manual` と数学書 3 冊（`stats`、`types`、`category`）をワークツリーの外に複製し、フォントを置いた。`manual` の `build-info.gm` は `GOLEM_MANUAL_COMMIT` に 0 を 40 桁並べた値を与えて書き、両方のバイナリで同じものを使った。
- `-O1` の計測: 空の `XDG_CACHE_HOME` で一度ビルドしてから、`.golem/cache` と `build` を消して `<golem> build --target pdf --timings <out.json> +RTS -T -s -RTS` を動かした。`manual` は 3 回、数学書は 1 回である。変更前と変更後は続けて計測した。
- プロファイル: `--builddir=dist-prof --enable-profiling --profiling-detail=late --ghc-options="-O1 -rtsopts"` で変更前と変更後のコードをそれぞれビルドし、温めたあとの 1 回を計測した。CPU の比率は `+RTS -N1 -p -s -RTS` で 2 回ずつ、ヒープは `+RTS -hc -s -RTS` と `+RTS -hd -hc<名前> -s -RTS` で 1 回ずつであり、イベントログ（`-l`）は採らなかった。`-i0.5` を足すと、`golem build` は RTS の引数を拒んだので、標本の間隔は既定のままにした。

## A1: 出力の一致

PDF の SHA-256 は、4 冊とも変更前と変更後で同じだった。

| 書籍 | SHA-256 |
| --- | --- |
| `manual` | `8da7e998f3364049e66a6ae9b9a5cdd89217c1430e7377263ec333e0639cb7cc` |
| `stats` | `d936c7e8b0c5b9abe262dcd13d85603bf11925c1176f7371334a4eca973a3299` |
| `types` | `4fd464f33b3fdd6030d89033a65997419c7e89d51585db5b373e0fc3de9d76bb` |
| `category` | `917dbec3591f78f35d7b3b188c00d7a6499acdbc6bbfad05bfdaefe07df9d8a0` |

## A2: メモ表の参照の CPU の比率

`.prof` の先頭の表の `Golem.Typeset.Memo` の行を比べた。
変更前は `trieAt`、変更後は `trieAtOr` であり、`radixAtDepth` は `INLINE` のため `trieAtOr` に含まれ、独立の行を持たない。

| 指標 | 変更前（2 回） | 変更後（2 回） | 増減 |
| --- | --- | --- | ---: |
| `%time` | 8.2%、8.0% | 3.4%、3.4% | -58% |
| `%alloc` | 1.9%、1.9% | 0.7%、0.7% | -63% |
| 呼び出しの木の個別の `%time` の和 | 7.9%、7.7% | 3.1%、3.1% | -60% |
| `.prof` の total time（ティック） | 17,150、17,212 | 16,046、16,014 | -6.7% |

呼び出しの木の和は、`Golem.Typeset.Memo` のうち名前に `trieAt` か `radixAt` を含むコストセンターの各行の個別の値を足したものである。
呼び出し回数は、変更前も変更後も 8,459,904 回だった。
A2 の 40% 以上の削減を満たした。

## A3: メモ表の木のピーク保持

`-hc` の `.hp` のうち、ラベルが `trie` か名前に `radix` を含むコストセンターで始まる帯を、標本ごとに足した最大値を比べた。
変更前は `(23647)trie/memoWith/golemFo...` の帯がほとんどを占め、変更後は `(23646)$wradixDepth/trie/gol...` と `(23645)trie/golemFontProvide...` に分かれた。

| 指標 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| メモ表の木の帯のピーク | 113.8 MB | 53.2 MB | -53% |
| `-hc` の実行の最大常駐（`+RTS -s`） | 2,571,437,656 | 2,493,781,144 | -3.0% |

保持の正体は、変更前は `-hd -hctrie`、変更後は `-hd -hc$wradixDepth,trie` で、それぞれのピークの標本の閉包の種類を足して確かめた。

| 閉包の種類 | 変更前 | 変更後 |
| --- | ---: | ---: |
| `Golem.Typeset.Memo` のサンク（`sat_*`） | 73.7 MB | 33.3 MB |
| `MUT_ARR_PTRS_FROZEN_CLEAN`（`Vector` の配列） | 20.7 MB | なし |
| `Vector` | 6.9 MB | なし |
| `Oct8` | なし | 7.2 MB |
| `Node` | 3.5 MB | 1.6 MB |
| `TieredRadix` | なし | 1.7 MB |

ADR が CC `23633` と呼んだ `trie/memoWith` の帯（本計測のビルドでは `23647`）が保持していたのは、まだ辿られていない子の木を作るサンクと、子を並べる `Vector` の配列だった。
変更後は、先頭の 0 の段がなくなってサンクが減り、`Vector` の配列とその包みが `Oct8` に置き換わった。

## `-O1` の割当と時間

`-O1` の値は `manual` の 3 回の中央値である。

| 指標 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| 総割当 | 47,723,032,960 | 47,092,827,192 | -1.32% |
| 最大常駐 | 1,445,927,336 | 1,316,547,144 | -8.95% |
| 全体の秒 | 12.944 | 12.691 | -1.96% |
