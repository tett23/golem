# 組版と PDF 生成の性能調査（2026-12-18）

## 概要

[前回の性能調査](2026-12-16-typesetting-performance-profile.md)（`cca3d8940`）から [root ADR 0725](../adr/0725-avoid-cff-reparse-in-glyph-metrics.md)〜[root ADR 0728](../adr/0728-use-vector-in-knuth-plass.md) の高速化と、[root ADR 0655](../adr/0655-page-breaking-optimization.md) の改ページ DP や [root ADR 0656](../adr/0656-spread-line-balance-and-figure-distance.md) の見開きバランスが統合された最新 `origin/main`（`6ba6ce1fd`）を対象に、再計測とコード調査を行った（P1、P2）。

`manual` の PDF ビルドは前回 `cca3d8940` の 114.902 秒から 46.231 秒へ 59.8% 短縮した一方、高速化 4 点直後の `84b13b6f0`（9.877 秒）からは `pdf.layout` が 2.899 秒から 34.878 秒（全体の 75.4%）へ増加し、ヒープ割り当て量も 31.38 GB から 56.71 GB へ増えた。
`sample` とソースコードの照合により、新しい主要なボトルネックを特定した。

- `Paginate/Optimize.hs` の `pruneLayer` が `Ord` ではなく `Eq` による $O(K^2)$ 線形比較を行い、29 フィールドの `DPKeyGrid` を毎回比較している（P3）。
- `Paginate/Decide.hs` と `Paginate/Physical.hs` の `fitting` 系関数が、各行で `acc <> [ok]` と `last acc` を呼ぶ $O(L^2)$ 実装になっている（P4、P5）。
- `Paginate/State.hs` の `putLineKeeping` や `putSlot` が、毎行 `sSlots st <> [...]` 等のリスト末尾連結を行い、ページ内行数に対して $O(S^2)$ の割り当てを生んでいる（P6）。

## 測定経路

`golem build --timings` で観測した各区間の時間割合（`manual`）と、コード調査で特定したボトルネックの位置を次の図に示す。
実線は計測区間と直接のデータ流を示し、点線は `pdf.layout` 内部で支配的なボトルネック経路を示す（P1、P3、P4、P6）。

```mermaid
flowchart TD
  CLI["golem build --target pdf --timings"] --> Eval["evaluate (7.0%)"]
  Eval --> Plan["plan (0.0〜1.7%)"]
  Plan --> Target["target [pdf] (91.5%)"]
  Target --> Prepare["pdf.prepare (86.0%)"]
  Prepare --> Layout["pdf.layout (75.4% / 34.878s)"]
  Prepare --> Embed["pdf.embed (3.7% / 1.718s)"]
  Target --> Write["pdf.write (3.8% / 1.741s)"]

  Layout -. "pruneLayer の O(K^2) Eq 比較" .-> Opt["Optimize.pruneLayer / DPKeyGrid"]
  Layout -. "fitting の O(L^2) 末尾連結" .-> Fit["Decide.fitting / Physical.fitting"]
  Layout -. "putLineKeeping の O(S^2) 末尾連結" .-> State["State.putLineKeeping"]
```

## 環境と方法

計測はコミット `6ba6ce1fd`（`origin/main`）を作業用 worktree に取り出して実施した。
実行環境は macOS 27.0（Build 26A428）、Apple M1 Max（10 コア）、メモリ 64 GiB、GHC 9.10.3、cabal-install 3.18.2.0 である。
バイナリは `cabal build exe:golem`（最適化 `-O1`、`cabal.project.local` により `wasmtime`、`sofel`、`emet` を参照）で構築した（P7）。

計測対象には `examples/driver/complex-vertical`、`examples/driver/complex-horizontal`、`samples/kanikosen`、`samples/regex-engine`、`manual` の 5 プロジェクトを選んだ。
各プロジェクトで `golem build --target pdf --timings <OUT>.json +RTS -T -s -RTS` を 1 回ずつ実行した。
`samples/regex-engine` は `.emet` の誤り（`E02110` と `G02279`）により 2.324 秒で評価失敗となったため、正常終了した残る 4 プロジェクトを比較対象とした。
`manual` については、ビルド実行中に `sample <PID> 15 1 -mayDie` で 1 ミリ秒間隔のスタック標本を採取し、`nm -n` のシンボル表と照合して CPU 稼働サンプルを集計した。

## 結果

最新 `6ba6ce1fd` での `--timings` と `+RTS -T -s` 計測結果、および前回（`cca3d8940`）と高速化直後（`84b13b6f0`）との比較を次の表に示す。
`0725`〜`0728` の効果により `pdf.embed`（`manual` で 19.857 秒から 1.718 秒）と `target.self`（22.024 秒から 0.784 秒）は劇的に減少した状態を維持している（P1）。

| 対象 | 版 | 合計（秒） | evaluate | pdf.layout | pdf.embed | prepare.self | pdf.write | RTS 割当 | GC CPU |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `complex-vertical` | `cca3d8940` | 4.928 | 0.166s | 0.483s | 3.514s | 0.376s | 0.002s | 665.1 MB | 0.034s |
| `complex-vertical` | `6ba6ce1fd` | 2.982 | 0.183s | 0.364s | 1.862s | 0.205s | 0.119s | 665.3 MB | 0.034s |
| `complex-horizontal` | `cca3d8940` | 4.561 | 0.168s | 1.486s | 2.163s | 0.363s | 0.002s | 1,310.4 MB | 0.192s |
| `complex-horizontal` | `6ba6ce1fd` | 3.318 | 0.057s | 0.960s | 1.718s | 0.204s | 0.162s | 1,309.4 MB | 0.163s |
| `samples/kanikosen` | `cca3d8940` | 16.451 | 0.604s | 2.532s | 8.335s | 1.294s | 0.002s | 5,227.3 MB | 0.789s |
| `samples/kanikosen` | `6ba6ce1fd` | 16.651 | 0.291s | 2.045s | 10.812s | 1.691s | 1.121s | 5,856.1 MB | 0.758s |
| `manual` | `cca3d8940` | 114.902 | 6.518s | 37.749s | 19.857s | 27.966s | 0.009s | 31,754.5 MB | 11.332s |
| `manual` | `84b13b6f0` | 9.877 | 0.529s | 2.899s | 1.499s | 1.631s | 0.004s | 31,384.7 MB | 7.682s |
| `manual` | `6ba6ce1fd` | 46.231 | 3.255s | 34.878s | 1.718s | 3.156s | 1.741s | 56,707.9 MB | 8.589s |

`manual` の `+RTS -s` では、最大常駐メモリが 1,547,016,832 バイト（total memory in use 3,974 MiB）、MUT 経過時間が 40.327 秒（MUT CPU 23.514 秒、稼働率 58.3%）、GC 経過時間が 5.980 秒（Gen 0 が 88 回、Gen 1 が 8 回）であった。
`sample` による 15 秒間の標本では、待機系システムコールを除いた CPU 稼働サンプルが 16,698 件得られ、`Golem.Layout.Paginate` 関連とリスト操作が上位を占めた。

| 分類または関数 | CPU 稼働サンプル数 | 割合 | 主な観測経路 |
| --- | ---: | ---: | --- |
| `evacuate` / `alloc_for_copy` / `scavenge_block` / `stg_gc_noregs` | 6,018 | 36.0% | 並列 GC によるヒープ走査とコピー |
| `stg_BLACKHOLE_info` / `stg_upd_frame_info` / `_tlv_get_addr` 等 | 2,787 | 16.7% | スレッド同期、TLS 参照、サンク更新 |
| `Golem.Layout.Paginate*` 群（`putLineKeeping`、`fitting`、`Eq DPKeyGrid` 等） | 1,818 | 10.9% | 改ページ DP と状態構築 |
| `reverse1` / `(++)` / `Ord [a]` / `ZC_con`（リスト操作） | 741 | 4.4% | リスト末尾連結とリストキー比較 |
| `Golem.Typeset.Memo.trieAt` | 394 | 2.4% | シェイピングのメモ化木探索 |
| `Golem.Layout.Japanese`（`ComposeEnv`） | 215 | 1.3% | 日本語組版環境の構築 |
| `Data.IntSet.Internal.member` | 121 | 0.7% | グリフと文字集合の検索 |

## 詳細と再現

### 新しいボトルネックの原因

ソースコード精読により特定した四つのボトルネック原因を以下にまとめる。

1. **改ページ DP の $O(K^2)$ 状態マージと巨大 `DPKeyGrid` 比較**:
   [`solveGridInterval`](../../modules/golem-layout/src/Golem/Layout/Paginate.hs#L1469-L1543) は `maxStates = 64` でページごとに `d <- [0 .. shortfall]` を展開する。
   結果を束ねる [`pruneLayer`](../../modules/golem-layout/src/Golem/Layout/Paginate/Optimize.hs#L62-L81) が `Ord` ではなく `Eq key` の線形探索 `break (\m -> dpKey m == dpKey n) acc` を使っているため、展開数 $K$ に対して $O(K^2)$ 回の全一致比較が発生している（P3）。
   しかも [`DPKeyGrid`](../../modules/golem-layout/src/Golem/Layout/Paginate.hs#L1400-L1467) は 29 フィールドを持ち、`sSlots` や `sNotes` 等を含む同値比較と `dpRank` の `reverse (dpDRev n)` が毎回走る。
2. **`fitting` 系関数の $O(L^2)$ リスト末尾連結**:
   [`Paginate/Decide.hs` の `fitting`](../../modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs#L313-L322) と [`Paginate/Physical.hs` の `fitting`・`fittingWrapped`](../../modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L633-L657) は、1 行ごとに `last acc` を呼び、さらに `acc <> [ok]` でリスト末尾へ連結している（P4、P5）。
   また、`ok` が `False` になっても段落末尾まで走査し続けるため、長い段落や DP 反復で $O(L^2)$ の不要な計算と割り当てが生じる。
3. **`Paginate/State.hs` の毎行 $O(S^2)$ リスト末尾連結**:
   [`putSlot`](../../modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L296-L297)、[`putLineKeeping`](../../modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L303-L318)、[`putBlock`](../../modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L321-L340) は、1 ページ内の各行ごとに `sSlots st <> [...]`、`sNotes st <> shown`、`sMarks st <> lbMarks l` 等を実行している（P6）。
   `stepOnePageGrid` がページごとに最大 `shortfall + 1` 回×状態数分だけ走るため、この $O(S^2)$ リスト再構築が 56.71 GB 割り当ての主要因になっている。
4. **`Golem.Typeset.Memo.trieAt` と `Paginate.hs` の細かな冗長処理**:
   [`trieAt`](../../modules/golem-typeset/src/Golem/Typeset/Memo.hs#L61-L63) は全文字のシェイピング参照で 8 段の 8 分木を降下しており、CPU 稼働サンプルの 2.4% を占める（P8）。
   また、`solveGridInterval` 内の `Map.keys (Map.fromList ...)`（[1499 行](../../modules/golem-layout/src/Golem/Layout/Paginate.hs#L1499)）や `solveInterval` の `finished <> concatMap fst expanded`（[99 行](../../modules/golem-layout/src/Golem/Layout/Paginate/Optimize.hs#L99)）も中間割り当てを増やしている。

### 次の高速化施策案

観測した時間割合と実装コストに基づき、次の順での改善を提案する。

| 優先度 | 対象箇所 | 施策内容 | 期待される効果とリスク |
| --- | --- | --- | --- |
| 1 | `Paginate/Decide.hs:313`、`Physical.hs:633, 645` | `fitting` と `fittingWrapped` を早期終了付きの正格末尾再帰へ置換し、`acc <> [ok]` と `last acc` を廃止する | `pdf.layout` の純粋計算とリスト割り当てを即時削減、低リスク |
| 2 | `Paginate/State.hs:296-340` | `sSlots`、`sNotes`、`sPendingNotes`、`sLabels`、`sMarks`、`sUnmet` を逆順 `cons` 蓄積に変更し、`closePage` 時のみ `reverse` する | ページ内 $O(S^2)$ を $O(S)$ 化し、56.71 GB 割当と GC 時間を大幅に削減、低リスク |
| 3 | `Paginate/Optimize.hs:62`、`Paginate.hs:1400` | `DPKeyGrid` に `Ord` を実装して `pruneLayer` を `Map.fromListWith` の $O(K \log K)$ マージへ置換し、`DPKeyGrid` の軽量化を検討する | 改ページ DP の状態マージ計算量を $O(K^2)$ から $O(K \log K)$ へ削減、中リスク（順位タイブレークの保持確認が必要） |
| 4 | `Golem/Typeset/Memo.hs:61` | 頻出の 1 文字シェイピング（ASCII や JIS 範囲）向けに平坦配列または `IntMap` の高速経路を設ける | `trieAt`（2.4%）のポインタ追跡を削減、低リスク |

### 再現コマンド

作業用 worktree を構築し、対象を計測するコマンドは次のとおりである（`manual` の実行前には `scripts/manual/build-info.sh manual` とフォント配置を済ませる）。

```sh
git worktree add --detach /private/tmp/claude-clones/golem-research-perf-2 6ba6ce1fd
cd /private/tmp/claude-clones/golem-research-perf-2
cabal build exe:golem
GOLEM_BIN=$(cabal list-bin exe:golem)

cd manual
"$GOLEM_BIN" build --target pdf \
  --timings /tmp/manual-after.json \
  +RTS -T -s -RTS
```

## 限界

- 今回の `golem build --timings` 計測は各対象 1 回の実行であり、反復実行による中央値やばらつきの評価は行っていない（P1）。
- `samples/regex-engine` は `.emet` の評価エラーにより正常終了の比較値を得られていない。
- `sample` によるプロファイルは 1 ミリ秒間隔の葉フレームに基づく近似であり、インライン化された関数の正確な包含時間には GHC のプロファイルビルドが必要である。

## 参考文献

- **P1**: Golem、[`docs/research/2026-12-16-typesetting-performance-profile.md`](2026-12-16-typesetting-performance-profile.md)、2026-12-16 作成。
- **P2**: Golem、[`docs/adr/0655-page-breaking-optimization.md`](../adr/0655-page-breaking-optimization.md) および [`docs/adr/0656-spread-line-balance-and-figure-distance.md`](../adr/0656-spread-line-balance-and-figure-distance.md)、コミット `6ba6ce1fd`、2026-12-18 参照。
- **P3**: Golem、[`modules/golem-layout/src/Golem/Layout/Paginate/Optimize.hs`](../../modules/golem-layout/src/Golem/Layout/Paginate/Optimize.hs#L62-L104) および [`modules/golem-layout/src/Golem/Layout/Paginate.hs`](../../modules/golem-layout/src/Golem/Layout/Paginate.hs#L1400-L1543)、コミット `6ba6ce1fd`、2026-12-18 参照。
- **P4**: Golem、[`modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs`](../../modules/golem-layout/src/Golem/Layout/Paginate/Decide.hs#L313-L322)、コミット `6ba6ce1fd`、2026-12-18 参照。
- **P5**: Golem、[`modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs`](../../modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L633-L657)、コミット `6ba6ce1fd`、2026-12-18 参照。
- **P6**: Golem、[`modules/golem-layout/src/Golem/Layout/Paginate/State.hs`](../../modules/golem-layout/src/Golem/Layout/Paginate/State.hs#L296-L340)、コミット `6ba6ce1fd`、2026-12-18 参照。
- **P7**: Golem、[`docs/specifications.md`](../specifications.md#L8540-L8556)、コミット `6ba6ce1fd`、2026-12-18 参照。
- **P8**: Golem、[`modules/golem-typeset/src/Golem/Typeset/Memo.hs`](../../modules/golem-typeset/src/Golem/Typeset/Memo.hs#L61-L63)、コミット `6ba6ce1fd`、2026-12-18 参照。
