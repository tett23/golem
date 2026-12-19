# Paginate 最適化と Emet CST キャッシュの計測（2026-12-19）

[root ADR 0741](../adr/0741-eliminate-quadratic-layout-and-arguments-regression.md) の受けいれ条件 A2 および A3 として、`golem-layout` の最適化（`fitting` 系の早期終了化、`State` の逆順蓄積、`DPKeyGrid` / `DPKeyFree` の `Ord` と `pruneLayer` の $O(K \log K)$ 化）と、`golem-emet` のクロスプロセス CST キャッシュ導入の前後を計測した。
生データは [2026-12-19-paginate-and-arguments-perf.tsv](2026-12-19-paginate-and-arguments-perf.tsv) に保存した。

## 計測環境

- OS: macOS (arm64)
- コンパイラ: GHC 9.10.3（`-O1`）
- ベースライン: コミット `ad1a8d6da` からビルドした `exe:golem`（`libemet.a` は `48482b64`）
- 最適化後: 同じ worktree 上の実装後 `exe:golem`

## 1. `manual` PDF ビルド（単独条件、`+RTS -T -s`）

`manual` では他プロセスと競合しない単独条件で `--timings` と `+RTS -T -s` を取得した。
出力 PDF の SHA-256 は前後ともに `37e0e40b73fe6343b99d109a5983415337107e08903f2fb7e8cc687e960b0b63` でバイト一致した。

| 指標 | 変更前 | 変更後 | 増減 |
| --- | ---: | ---: | ---: |
| 合計（`root`） | 18.190s | 17.158s | -1.032s (-5.7%) |
| `pdf.layout` | 8.187s | 7.390s | -0.797s (-9.7%) |
| `evaluate` | 3.088s | 2.938s | -0.150s (-4.9%) |
| `pdf.embed` | 1.804s | 1.452s | -0.352s (-19.5%) |
| RTS 総割当 | 61,879.1 MB | 56,088.3 MB | -5,790.8 MB (-9.4%) |
| GC 回数（major） | 103 (7) | 94 (7) | -9 回 |

## 2. 長い単一段落（`root ADR 0617` 形式、n=25, 50, 100）

`examples/driver/languages` に 1024 文字 × n 行の単一段落を置いて計測した。
`after` の n=25 と n=100 は `manual` 初回計測と並行して走ったため実時間が膨らんでいるが、`pdf.prepare` の増加比は n=25 → 50 で 0.845s → 3.277s（約 3.9 倍）、RSS も 1.45 GB → 3.86 GB と二乗傾向が残った。
`Paginate` 以外の `pdf.prepare` 内に別の二乗計算が残存しており、詳細は [残存する二乗計算の調査](../research/2026-12-19-remaining-quadratic-long-paragraph.md) に記録した。

| n | 変更前 `pdf.prepare` / RSS | 変更後 `pdf.prepare` / RSS |
| ---: | ---: | ---: |
| 25 | 0.913s / 1,453 MB | 0.845s / 1,453 MB |
| 50 | 3.733s / 3,857 MB | 3.277s / 3,857 MB |
| 100 | 22.107s / 9,790 MB | 26.948s / 12,440 MB |

## 3. `arguments` 回帰と `golem check` 計測

`examples/driver/functions` の `golem check` は、`.emet` なしでは `0.05s` であるのに対し、`fn/book.emet` ありでは `1.37s`（`where` あり）〜`1.33s`（`where` なし）かかっていた。
`loadEntry` 計測では 1 回目が `2,108.8 ms`（最小 1 行 `.emet` でも `2,014.5 ms`）、同一プロセス内 2 回目が `100.8 ms`（最小 1 行 `.emet` で `55.4 ms`）であった。
文法初期化自体は `87.6 ms` にすぎず、差の大半は `emet` 初回ロード時に発生する 741 件の `hsParseCallback`（`PGInterp.interpretRecover`）呼び出しであった。

`XDG_CACHE_HOME/golem/emet-cst-v1/<sha256(grammar)>/<sha256(source)>.cbor` によるクロスプロセス CST キャッシュを導入した結果を次に示す（キャッシュ合計 12 MB / 741 ファイル）。

| 計測対象 | 変更前 | 変更後（cold 開始） | 変更後（warm） |
| --- | ---: | ---: | ---: |
| 単発 `golem check`（`fn/book.emet` あり） | 1.37s | 1.61s | 0.39s |
| `arguments/check.test.mjs`（46 テスト） | 131.5s（旧 CI のスイート全体 60 テスト参考値） | 38.01s | 35.33s |
