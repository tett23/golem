# 数式の箱を型付きで運ぶ変更の前後計測（2026-12-21）

[root ADR 0761](../adr/0761-eliminate-mathexpr-read-show-roundtrip.md) の受けいれ条件 A1、A2、A3 の確かめとして、`MathExpr` の `Read` と `Show` の往復をやめる変更の前後で、数学書 3 冊と `manual` を計測した。
生データは [2026-12-21-mathbox-direct-perf.tsv](2026-12-21-mathbox-direct-perf.tsv) に保存した。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`）
- 変更前: `origin/main` の `7ec0de61a` のコードからビルドした `exe:golem`（実装の直前に計測した）
- 変更後: 同じ worktree で [root ADR 0761](../adr/0761-eliminate-mathexpr-read-show-roundtrip.md) の変更を入れてビルドした `exe:golem`
- 書籍: `samples/math/stats`、`samples/math/types`、`samples/math/category`、`manual` をワークツリーの外に複製し、フォントを置いた。`manual` の `build-info.gm` は `GOLEM_MANUAL_COMMIT` に 0 を 40 桁並べた値を与えて書き、両方のバイナリで同じものを使った。
- 計測コマンド: 書籍ごとに空の `XDG_CACHE_HOME` で一度ビルドしてから、`.golem/cache` と `build` を消して `<golem> build --target pdf --timings <out.json> +RTS -T -s -RTS` を数学書は 3 回、`manual` は 1 回動かした。

## A3: 総割当と `pdf.prepare.self`

数学書は 3 回の中央値である。
総割当は `+RTS -s` の `bytes allocated in the heap`、`pdf.prepare.self` は `--timings` の `pdf.prepare` の `selfNs` である。

| 書籍 | 総割当（変更前） | 総割当（変更後） | 増減 | `pdf.prepare.self`（変更前） | `pdf.prepare.self`（変更後） |
| --- | ---: | ---: | ---: | ---: | ---: |
| `math-stats` | 20,150,009,992 | 9,351,087,232 | -53.59% | 1.999s | 0.587s |
| `math-types` | 29,492,841,432 | 8,191,189,728 | -72.23% | 2.704s | 0.688s |
| `math-category` | 23,805,442,808 | 7,276,347,144 | -69.43% | 2.748s | 0.794s |
| `manual`（1 回） | 48,627,120,824 | 48,647,689,200 | +0.04% | 2.687s | 2.992s |

数学書 3 冊の総割当は、`math-stats` で 30% 以上、`math-types` と `math-category` で 40% 以上減り、`pdf.prepare.self` の中央値も減った。
`manual` には数式が無く、総割当の増加は `BoxContent` に足した `bcMath` の 1 ワードの分と見られる（推測）。
`manual` の壁時計は 1 回だけの計測であり、比べる根拠にしない。

## A1: 出力の一致

4 冊の PDF の SHA-256 は、変更前と変更後で一致した。

| 書籍 | SHA-256 |
| --- | --- |
| `math-stats` | `d936c7e8b0c5b9abe262dcd13d85603bf11925c1176f7371334a4eca973a3299` |
| `math-types` | `4fd464f33b3fdd6030d89033a65997419c7e89d51585db5b373e0fc3de9d76bb` |
| `math-category` | `917dbec3591f78f35d7b3b188c00d7a6499acdbc6bbfad05bfdaefe07df9d8a0` |
| `manual` | `8da7e998f3364049e66a6ae9b9a5cdd89217c1430e7377263ec333e0639cb7cc` |

## A2: プロファイル

[root ADR 0760](../adr/0760-profile-manual-closures-and-math-target-self.md) と同じく `--builddir=dist-prof --enable-profiling --profiling-detail=late --ghc-options="-O1 -rtsopts"` で変更後のコードをビルドし、温めたあとの 1 回を `+RTS -p -s -RTS` で計測した。
3 冊の `.prof` には、モジュールが `Golem.Doc.IR` で名前に `read` か `show` を含むコストセンターが一つも無い。
`Golem.Doc.IR` の `Read` と `Show` 関連 SCC の合計は 0.0% である。
`.prof` の合計は次のとおりである。

| 書籍 | total time | total alloc |
| --- | ---: | ---: |
| `math-stats` | 4.00 secs | 9,157,573,168 bytes |
| `math-types` | 3.86 secs | 8,033,905,552 bytes |
| `math-category` | 3.73 secs | 7,074,741,408 bytes |
