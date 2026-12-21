# 行の配置のバッチ化の前後計測（2026-12-21）

[root ADR 0765](../adr/0765-reduce-put-line-keeping-allocation.md) の受けいれ条件 A2 と A3 の確かめとして、`putLineKeeping` を行の並びごとの配置にまとめる変更の前後で `manual` を計測した。
生データは [2026-12-21-put-lines-batch-perf.tsv](2026-12-21-put-lines-batch-perf.tsv) に保存した。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`）
- 変更前: `origin/main` の `3f4afb4b3` のコードからビルドした `exe:golem`（実装の直前に計測した）
- 変更後: 同じ worktree で [root ADR 0765](../adr/0765-reduce-put-line-keeping-allocation.md) の変更を入れてビルドした `exe:golem`
- 書籍: `manual` をワークツリーの外に複製し、フォントを置いた。`build-info.gm` は `GOLEM_MANUAL_COMMIT` に 0 を 40 桁並べた値を与えて書き、両方のバイナリで同じものを使った。
- `-O1` の計測: 空の `XDG_CACHE_HOME` で一度ビルドしてから、`.golem/cache` と `build` を消して `<golem> build --target pdf --timings <out.json> +RTS -T -s -RTS` を 3 回動かした。
- プロファイル: `--builddir=dist-prof --enable-profiling --profiling-detail=late --ghc-options="-O1 -rtsopts"` で変更前と変更後のコードをそれぞれビルドし、温めたあとの 1 回を `+RTS -p -s -RTS` で計測した。

## A3: 総割当と割当の比率

`-O1` の総割当は 3 回の中央値で、`+RTS -s` の `bytes allocated in the heap` である。

| 指標 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| `manual` の総割当（`-O1`） | 48,646,752,048 | 47,739,655,480 | -1.86% |
| `manual` の最大常駐（`-O1`、中央値） | 1,486,825,016 | 1,446,708,744 | -2.70% |
| 行の配置のコストセンターの割当の比率（プロファイル） | 7.2% | 5.2% | -2.0 ポイント |
| 行の配置のコストセンターの呼び出し回数（プロファイル） | 6,431,605 | 2,743,992 | -57.3% |
| `.prof` の total alloc | 46,136,620,488 | 45,335,255,240 | -1.74% |

行の配置のコストセンターは、`Golem.Layout.Paginate.State` のうち名前に `putLine` か `placeRun` を含むものである。
比率は、呼び出しの木の各行の個別の `%alloc` の和である。
変更前は `$wputLineKeeping` だけで、変更後は `$wplaceRun` がほとんどを占める。

壁時計の中央値は変更前 13.851 秒、変更後 15.598 秒だった。
同じマシンでほかの作業が動いていた時間帯であり、受けいれ条件にもないので、比べる根拠にしない。

## A2: 出力の一致

`manual` の PDF の SHA-256 は、変更前と変更後で同じ `8da7e998f3364049e66a6ae9b9a5cdd89217c1430e7377263ec333e0639cb7cc` だった。
