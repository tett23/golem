# 段落の行分割の重複走査をなくす変更の前後計測（2026-12-22）

[root ADR 0764](../adr/0764-optimize-break-paragraph-in-knuth-plass.md) の受けいれ条件 A2 と A3 の確かめとして、`breakParagraph` の重複走査をなくす変更の前後で `manual` を計測した。
生データは [2026-12-22-break-paragraph-scans-perf.tsv](2026-12-22-break-paragraph-scans-perf.tsv) に保存した。
結論として、出力は変わらず、総割当、`pdf.layout` の時間、および `breakParagraph` の CPU の比率に、計測の揺れを超える差は出なかった。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`）
- 変更前: `origin/main` の `7474f2153` のコードからビルドした `exe:golem`（実装の直前に計測した）
- 変更後: 同じ worktree で [root ADR 0764](../adr/0764-optimize-break-paragraph-in-knuth-plass.md) の変更を入れてビルドした `exe:golem`
- 書籍: `manual` をワークツリーの外に複製し、フォントを置いた。`build-info.gm` は `GOLEM_MANUAL_COMMIT` に 0 を 40 桁並べた値を与えて書き、両方のバイナリで同じものを使った。
- `-O1` の計測: 空の `XDG_CACHE_HOME` で一度ビルドしてから、`.golem/cache` と `build` を消して `<golem> build --target pdf --timings <out.json> +RTS -T -s -RTS` を 3 回動かした。変更前と変更後は続けて計測した。
- プロファイル: `--builddir=dist-prof --enable-profiling --profiling-detail=late --ghc-options="-O1 -rtsopts"` で変更前と変更後のコードをそれぞれビルドし、温めたあとの 1 回を `+RTS -N1 -p -s -RTS` で計測した。変更前と変更後を交互に 2 回ずつ動かした。

## A3: 割当、時間、および CPU の比率

`-O1` の値は 3 回の中央値である。
総割当は `+RTS -s` の `bytes allocated in the heap` で、`pdf.layout` は `--timings` の `selfNs` である。

| 指標 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| `manual` の総割当（`-O1`） | 47,743,944,760 | 47,724,465,768 | -0.04% |
| `manual` の最大常駐（`-O1`） | 1,444,839,352 | 1,446,843,760 | +0.14% |
| `pdf.layout` の秒（`-O1`） | 5.518 | 5.510 | -0.15% |
| 全体の秒（`-O1`） | 12.792 | 12.847 | +0.43% |
| `breakParagraph` の `%time`（プロファイル、2 回） | 4.5%、4.7% | 4.5%、4.9% | 揺れの範囲 |
| `breakParagraph` の `%alloc`（プロファイル、2 回） | 3.6%、3.6% | 3.7%、3.7% | +0.1 ポイント |
| `.prof` の total alloc（2 回の 1 回目） | 47,292,286,416 | 47,267,344,648 | -0.05% |

`breakParagraph` の比率は、`Golem.Layout.KnuthPlass` のコストセンターのうち名前が `breakParagraph` のものについて、呼び出しの木の各行の個別の値を足したものである。
呼び出し回数は変更前も変更後も 6,940 回だった。

並列の既定（`-N`）のままのプロファイルでは、`%time` が同じバイナリで 8.6% から 10.9% まで揺れ、`.prof` の total alloc も実行ごとに 6 億バイトほど変わったので、比べる根拠にしない。
文脈の 7.0% と 3.1% は `cef6d5e62` の値であり、本記録の基準ではない。

## A3: 長い段落の予算

[root ADR 0766](../adr/0766-budget-long-paragraph-typesetting-time.md) の予算を、`GOLEM_BIN` に変更前と変更後のバイナリを与えた `sh scripts/ci/long-paragraph-timings.sh --collect-file <file>` で測り、3 つの指標を読み出した。

| 指標 | 予算 | 変更前 | 変更後 |
| --- | ---: | ---: | ---: |
| `--prepare-n100`（秒） | `<= 5.0` | 0.658 | 0.661 |
| `--prepare-ratio` | `<= 2.5` | 2.46 | 2.46 |
| `--alloc-ratio` | `<= 2.5` | 2.01 | 2.02 |

変更後も 3 つの予算を満たした。

## A2: 出力の一致

`manual` の PDF の SHA-256 は、変更前と変更後で同じ `8da7e998f3364049e66a6ae9b9a5cdd89217c1430e7377263ec333e0639cb7cc` だった。
