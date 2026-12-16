# ADR 0725: golem_font_glyph_metrics の CFF 再パース解消と safe FFI 化

Status: accepted

## 文脈

[性能調査](../research/2026-12-16-typesetting-performance-profile.md) の結果、`manual` の PDF ビルド（`cca3d8940`）では経過時間 114.902 秒のうち MUT の経過時間が 98.991 秒であるのに対し、MUT CPU 時間は 36.673 秒（稼働率 37.0%）にとどまっていた。
同ビルドの `sample` プロファイルでは、`golem_font_glyph_metrics` 配下の 592 サンプルのうち 523 サンプル（88%）が `sofel_outline::Outlines::new` と `sofel_font::cff::Cff::new` に費やされており、`__psynch_mutexwait`（2.9%）と `stg_BLACKHOLE_info`（9.7%）が並列実行を阻害していた。

## 調査した事項

[`read_metrics`](../../modules/golem-font/cbits/golem/golem_font.c#L322-L345) はキャッシュ未登録のグリフごとに `sofel_font_ft_glyph_metrics` と `sofel_outline_load` を呼び出している。
この呼び出しのたびに `sofel` 内部で `Outlines::new` と `Cff::new` が走り、CFF テーブル全体の再パースが毎回発生している。

さらに、[`golem_font_glyph_metrics`](../../modules/golem-font/cbits/golem/golem_font.c#L347-L362) はフォント単位の `pthread_mutex_lock(&f->outline_lock)` を取得しているにもかかわらず、Haskell 側の [`c_metrics`](../../modules/golem-font/src/Golem/Font.hs#L99) は `foreign import capi unsafe` で宣言されている。
`unsafe` FFI は C 関数が戻るまで GHC RTS の Capability 全体を専有するため、ロック待ちや重い CFF パースの間は他の Haskell スレッドの実行と並列 GC の合流が停止する。

## 実装すること

`golem_font` の読み込みまたは初期化時にパース済みの CFF アウトライン情報を保持し、グリフごとの `Outlines::new` による再パースを廃止する。
あわせて、`c_metrics` の FFI 境界を見直し、重い処理やロック待ちで GHC RTS の Capability を長時間専有しない構成にする。

1. `golem_font` 構造体（または `sofel` 側の保持ハンドル）に CFF テーブルのパース済み状態を保持させ、`read_metrics` が毎回テーブル全体を再構築しないようにする。
2. `c_metrics` を `foreign import capi safe` へ変更するか、あるいはフォント読み込み時に必要なメトリクス表をロック不要の読み取り専用配列として事前構築して `unsafe` 呼び出しを $O(1)$ の配列参照のみにする。
3. 既存のキャッシュ `f->metrics`（[`golem_font_glyph_metrics`](../../modules/golem-font/cbits/golem/golem_font.c#L351-L359)）と戻り値の整数単位（7 要素の `int32_t`）は変更しない。

## 実装しないこと

HarfBuzz によるシェイピング（`golem_font_shape`）の内部実装や、フォントのサブセット化（`golem-pdf` 側の処理）は本 ADR の対象外とする。
また、`docs/budgets.md` にビルド時間の CI 予算を追加することは行わない（[root ADR 0683](0683-build-profiler.md) と同様）。

## 不変条件

- I1: 任意のフォントと有効なグリフ ID について、`glyphMetrics` の戻り値（前進幅、バウンディングボックス、アウトライン有無）は変更前と全フィールド一致する。
- I2: 複数スレッドから同一フォントの `glyphMetrics` を同時に呼び出してもデータ競合や不正終了が起きず、単一スレッド実行と同じ結果を返す。
- I3: 破損フォントまたは無効なグリフ ID に対しては変更前と同じく `Nothing`（C 側 `-1`）を返し、資源リークを起こさない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 有効な CFF / TrueType フォントと存在するグリフ ID | 7 要素のメトリクスが変更前と一致 | I1 |
| 複数スレッドから同一フォントへの並列 `glyphMetrics` 呼び出し | 競合せず全要素が単一スレッド結果と一致 | I1, I2 |
| 範囲外のグリフ ID または空のアウトライン | `Nothing` または `hasOutline = False` が一致 | I1, I3 |

## 受けいれ条件

- A1: `golem-font` の既存テストスイート（`race` テストを含む）がすべて通過し、`manual` の `--target pdf` 出力バイト列が変更前と一致する。
- A2: `manual` の `golem build --target pdf --timings` において、`sample` プロファイル上の `Outlines::new` による CFF 再パースの繰り返しと `__psynch_mutexwait` の滞留が解消され、`pdf.layout` と `pdf.prepare.self` の合計時間が有意に短縮される。

## テスト設計

`root ADR 0725 I1: metrics parity` で代表的な CFF と TrueType フォントの全グリフについて変更前後の `glyphMetrics` 出力を比較する。
`root ADR 0725 I2: concurrent glyphMetrics` で既存の `modules/golem-font/test/race/Main.hs` に加えて多スレッド負荷時の同値性と無競合を検証する。
`root ADR 0725 I3: invalid glyph id` で範囲外グリフ ID と破損フォントの境界動作を確認する。
`root ADR 0725 A1: manual pdf bytes` と `root ADR 0725 A2: timings comparison` は手動計測またはリリース前の性能確認として `golem build --target pdf --timings` の前後を比較する（一回限りの受けいれ確認であり `docs/budgets.md` には追加しない）。

## トレードオフ

フォント読み込み時にパース済み構造やメトリクス配列を保持すると、フォント 1 書体あたりの常駐メモリがわずかに増加する。
ただし、数千グリフ規模の日本語フォントを何度も再パースする CPU 時間と Capability 停止の損失に比べれば、常駐メモリの増加は小さく抑えられる。

## 参考文献

- [性能調査（2026-12-16）](../research/2026-12-16-typesetting-performance-profile.md)
- [`golem_font.c`](../../modules/golem-font/cbits/golem/golem_font.c#L322-L362)
- [`Golem.Font`](../../modules/golem-font/src/Golem/Font.hs#L99)
- [root ADR 0683](0683-build-profiler.md)
