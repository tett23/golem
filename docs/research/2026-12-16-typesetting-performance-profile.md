# 組版と PDF 生成の性能調査（2026-12-16）

## 概要

[root ADR 0683](../adr/0683-build-profiler.md) の `golem build --timings` を用いて、Golem の組版から PDF 生成までの処理時間とメモリ使用量を計測した。
すべてのビルド対象で PDF 生成の区間が全体の 92.8% から 96.0% を占め、`manual` では合計 114.902 秒、ヒープ割り当て 31.75 GB、GC CPU 時間 11.332 秒に達した（P1）。

加えて、macOS の `sample` とソースコードの照合により、次の三つの主要なボトルネックを特定した。

- `golem_font_glyph_metrics` の呼び出しごとに CFF テーブルの再パースと `unsafe` FFI 上のミューテックス待ちが起きている（P2）。
- `writeDocumentViewWith` に $O(G^2)$ の線形探索と遅延評価の偏りがある（P3）。
- PDF ストリーム直列化で毎座標中間 `Text` と `ByteString` を割り当てている（P4）。

## 測定経路

計測対象とした `golem build --timings` の区間階層と、今回観測したボトルネックの位置を次の図に示す。
実線は計測区間と直接のデータ流を示し、点線は遅延評価により後段の区間に計上された処理を示す（P1、P5）。

```mermaid
flowchart TD
  CLI["golem build --target pdf --timings"] --> Eval["evaluate (3〜6%)"]
  Eval --> Plan["plan (0.3〜1.3%)"]
  Plan --> Target["target [pdf] (92.8〜96.0%)"]
  Target --> Prepare["pdf.prepare"]
  Prepare --> Fonts["pdf.fonts / pdf.intent"]
  Prepare --> Layout["pdf.layout (9.8〜32.9%)"]
  Prepare --> Embed["pdf.embed (17.3〜71.3%)"]
  Target --> Write["pdf.write (0.0〜0.1%)"]

  Layout -. "glyphMetrics で CFF 再パース + unsafe FFI ロック" .-> Bottleneck1["golem_font_glyph_metrics"]
  Prepare -. "writeDocumentViewWith の drawn 強制と O(G^2) 集計" .-> Embed
  Target -. "missingGlyphs view 強制で writePdf 直列化" .-> Bottleneck2["Writer.num / pageStream"]
```

## 環境と方法

計測はコミット `cca3d8940`（`origin/main` の [root ADR 0683](../adr/0683-build-profiler.md) マージ直後）を作業用 worktree に取り出して実施した。
実行環境は macOS 27.0（Build 26A428）、Apple M1 Max（10 コア）、メモリ 64 GiB、GHC 9.10.3、cabal-install 3.18.2.0 である。
バイナリは `cabal build exe:golem`（最適化 `-O1`、リンク時 RTS オプション `-N -A64m`、`cabal.project.local` により `wasmtime` と `sofel` を参照）で構築した（P6）。

計測対象には縦組と横組の小規模例、小説、技術書、利用者向けマニュアルを選んだ。
具体的には `examples/driver/complex-vertical`（`--target pdf` と対象指定なしの全ターゲット）、`examples/driver/complex-horizontal`、`samples/kanikosen`、`samples/regex-engine`、`manual` の 5 プロジェクトである。
`samples/emet-book` も試したが、`functions/door.emet:3:8` の `error[E01100]` により 2.829 秒で評価失敗となったため、正常終了した `samples/kanikosen` を代替とした。

計測コマンドは各プロジェクトのディレクトリで `golem build --target pdf --timings <OUT>.json +RTS -T -s -RTS` を各 1 回実行した。
`manual` については、同コマンドの実行中に `sample <PID> 15 1 -mayDie` で 1 ミリ秒間隔のスタック標本を採取し、`nm -n` のシンボル表と照合して関数別の実行割合を集計した（P2）。

## 結果

各対象の `--timings` 出力と `+RTS -T -s` 統計の一覧を次の表に示す。
`complex-vertical`（全ターゲット）では `web.prepare`、`html`、`epub`、`text` の合計が 0.020 秒（0.7%）にとどまり、`pdf.write` は全対象で 0.001 秒から 0.009 秒であった（P1）。

| 対象（ターゲット） | 合計（秒） | evaluate | pdf.layout | pdf.embed | prepare.self | target.self | RTS 割当 | GC CPU（user 比） | 最大常駐 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `complex-vertical`（pdf） | 4.928 | 0.166s（3.4%） | 0.483s（9.8%） | 3.514s（71.3%） | 0.376s（7.6%） | 0.324s（6.6%） | 665.1 MB | 0.034s（2.0%） | 0.2 MB |
| `complex-vertical`（全対象） | 2.756 | 0.077s（2.8%） | 0.351s（12.7%） | 1.896s（68.8%） | 0.189s（6.9%） | 0.198s（7.2%） | 666.3 MB | 0.034s（2.2%） | 0.2 MB |
| `complex-horizontal`（pdf） | 4.561 | 0.168s（3.7%） | 1.486s（32.6%） | 2.163s（47.4%） | 0.363s（8.0%） | 0.358s（7.9%） | 1,310.4 MB | 0.192s（10.5%） | 87.8 MB |
| `samples/kanikosen`（pdf） | 16.451 | 0.604s（3.7%） | 2.532s（15.4%） | 8.335s（50.7%） | 1.294s（7.9%） | 3.615s（22.0%） | 5,227.3 MB | 0.789s（7.9%） | 130.4 MB |
| `samples/regex-engine`（pdf） | 23.390 | 1.376s（5.9%） | 5.268s（22.5%） | 7.661s（32.8%） | 2.676s（11.4%） | 6.000s（25.7%） | 11,724.5 MB | 2.072s（17.6%） | 436.4 MB |
| `manual`（pdf） | 114.902 | 6.518s（5.7%） | 37.749s（32.9%） | 19.857s（17.3%） | 27.966s（24.3%） | 22.024s（19.2%） | 31,754.5 MB | 11.332s（23.5%） | 1,010.4 MB |

`manual` の `sample` による 15 秒間の標本では、待機系システムコール（`__semwait_signal`、`poll`、`swtch_pri` 等）を除いた CPU 稼働サンプルが 12,441 件得られた。
その内訳では GC とスレッド同期の割合が高く、前回調査（P7）で課題だった `CharClass` 関連の `unpackNBytes#` は上位から消えている（P2）。

| 分類または関数 | CPU 稼働サンプル数 | 割合 | 主な観測経路 |
| --- | ---: | ---: | --- |
| `evacuate` / `scavenge_block` / `alloc_for_copy` | 4,029 | 32.4% | 並列 GC によるヒープ走査とコピー |
| `stg_BLACKHOLE_info` / `stg_upd_frame_info` | 1,441 | 11.6% | サンクの競合待ちと更新 |
| `_tlv_get_addr` / `__psynch_mutexwait` 等 | 1,297 | 10.4% | スレッドローカル記憶とミューテックス待ち |
| `Golem.Font.CidKeyed`（`readParts` 等） | 874 | 7.0% | CID フォント情報の読み取り |
| `sofel_read::cff::*`（`Outlines::new` 経由） | 363 | 2.9% | `golem_font_glyph_metrics` 内の CFF 再パース |
| `Golem.Layout.KnuthPlass.breakParagraph` | 95 | 0.8% | 段落行分割 DP |
| `Golem.Typeset.Memo.trieAt` | 94 | 0.8% | シェイピングのメモ化木探索 |

なお、`sample` の `Call graph` では `golem_font_glyph_metrics` の呼び出し配下（592 サンプル）のうち 523 サンプル（88%）が `sofel_outline::Outlines::new` と `sofel_font::cff::Cff::new` に費やされていた。
さらに、`manual` の `+RTS -s` では MUT の経過時間 98.991 秒に対して MUT CPU 時間が 36.673 秒（稼働率 37.0%）にとどまっていた（P1）。

## 詳細と再現

### ボトルネックの原因

コード調査により特定した四つのボトルネック原因を以下にまとめる。

1. **CFF テーブルの毎回再パースと `unsafe` FFI による Capability 停止**:
   [`read_metrics`](../../modules/golem-font/cbits/golem/golem_font.c#L322-L345) はキャッシュ未登録のグリフごとに `sofel_font_ft_glyph_metrics` と `sofel_outline_load` を呼び、その内部で `Outlines::new` による CFF テーブル全体の再パースが発生している。
   同時に [`golem_font_glyph_metrics`](../../modules/golem-font/cbits/golem/golem_font.c#L347-L362) がフォント単位の `pthread_mutex_lock` を保持したまま、[`c_metrics`](../../modules/golem-font/src/Golem/Font.hs#L99) が `foreign import capi unsafe` で宣言されているため、他スレッドのロック待ちやパースの間 GHC RTS の Capability 全体が停止する（P2）。
2. **グリフ集計の $O(G^2)$ 計算量と遅延評価による帰属の偏り**:
   [`writeDocumentViewWith`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L895-L899) では `uses` 構築時に全ページと全グリフの巨大な中間タプルリストを `Map.fromListWith (<>)` で結合している。
   続く `used` 構築（[897 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L897)）では `g \`notElem\` map fst entries` による $O(G^2)$ の線形探索を、色集計（[968 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L968)）では `Data.List.nub` による $O(N^2)$ の重複除去を行っている（P3）。
   また、`writeDocumentViewWith` の戻り値が遅延評価されるため、[`renderPdfOutputsTimed`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L319-L343) の `PhasePdfEmbed` にページ描画 `drawn` の評価が含まれ、[`writePdfTarget`](../../modules/golem-driver/src/Golem/Driver.hs#L1723) での `missingGlyphs view` 評価（`target.self`）に `writePdf` の直列化が含まれる。
3. **PDF ストリーム直列化での大量アロケーションと $O(N^2)$ 構築**:
   [`num`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L461-L462)、[`edgeRule`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L469-L474)、[`ratio`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L486-L487) が全座標と全グリフ位置ごとに `Rational` から `Text` を経由し、`TE.encodeUtf8` で `ByteString` を割り当ててから `Builder` に渡している。
   さらに [`pageStream`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L494-L514) は `foldl` でサンクを積み上げつつ、タグ付き区間ごとに `B.intDec (length ls)` を呼んでおり、構造木を持つ PDF で計算量とヒープ割り当てが増大する（P4）。
4. **改行 DP での `Map` 参照**:
   [`breakParagraph`](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L496-L506) は段落要素 `items` と累積和 `prefix` を連続添字の配列ではなく `Map.fromList` に格納し、DP の評価ごとに $O(\log N)$ の探索を繰り返している（P8）。

### 優先度順の改善施策

観測した時間割合と実装コストに基づき、次の順での改善を提案する。

| 優先度 | 対象箇所 | 施策内容 | 期待される効果とリスク |
| --- | --- | --- | --- |
| 1 | `golem_font.c` / `Font.hs` | フォント読込時に `Outlines`（CFF パース結果）を保持してグリフ単位の再パースを廃止し、`c_metrics` を `safe` FFI 化または事前一括取得へ変更する | `pdf.layout` と `pdf.prepare.self` の大幅短縮、並列性の回復（中リスク。FFI 境界の検証が必要） |
| 2 | `Draw.hs`（895–899, 968 行） | `entries` を `Set` 化して `notElem` を $O(\log G)$ 化し、`nub` を `nubOrd` へ置換するとともに、`uses` を `parPages` 内でページ単位に正格畳み込みする | `pdf.embed`（小〜中規模で 33〜71%）の直接削減、低リスク |
| 3 | `Writer.hs`（461–514 行） | `spToPt` / `showRational4` を `Text` 経由せず固定小数点の演算で直接 `Builder` 出力し、`pageStream` の `length ls` をカウンタ引数化して `foldl'` 化する | `manual` の 31.75 GB 割当と GC CPU（23.5%）および `target.self`（19.2%）を削減、中リスク（丸め一致の確認が必要） |
| 4 | `KnuthPlass.hs`（496–506 行） | `arr` と `pre` を `Data.Vector` / `Data.Vector.Unboxed` へ置き換え、添字アクセスを $O(1)$ 化する | `pdf.layout`（37.75 秒）の純粋計算を削減、低リスク |

### 再現コマンド

作業用 worktree を構築し、対象を計測するコマンドは次のとおりである（`manual` の実行前には `scripts/manual/build-info.sh manual` とフォント配置を済ませる）。

```sh
git worktree add --detach /private/tmp/claude-clones/golem-profile-run cca3d8940
cd /private/tmp/claude-clones/golem-profile-run
cabal build exe:golem
GOLEM_BIN=$(cabal list-bin exe:golem)
mkdir -p /private/tmp/claude-clones/golem-profile-results

cd manual
"$GOLEM_BIN" build --target pdf \
  --timings /private/tmp/claude-clones/golem-profile-results/manual-pdf.json \
  +RTS -T -s -RTS
```

## 限界

- 今回の `golem build --timings` 計測は各対象 1 回の実行であり、反復実行による中央値やばらつきの評価は行っていない（P1）。
- GHC のプロファイル付きビルド（`--enable-profiling`）による包含コスト集計は未実施であり、関数別割合は `sample` の葉フレームとコールグラフに基づく近似値である（P2）。
- 2026-11-09 の調査記録（P7）と比べ、`manual` の割り当て量は 50.1 GB から 31.75 GB へ減少した一方、壁時計時間は 11.55 秒から 114.902 秒へ増加している。これは機能追加（PDF/A-2a タグ付けや `sofel` 導入等）と `sample` で観測されたロックと CFF 再パースの影響が考えられるが、過去リビジョンとの同一条件下での厳密な差分切り分けは未確認である。

## 参考文献

- **P1**: Golem、[`docs/adr/0683-build-profiler.md`](../adr/0683-build-profiler.md)、コミット `cca3d8940`、2026-12-16 参照。
- **P2**: Golem、[`modules/golem-font/cbits/golem/golem_font.c`](../../modules/golem-font/cbits/golem/golem_font.c#L322-L362) および [`modules/golem-font/src/Golem/Font.hs`](../../modules/golem-font/src/Golem/Font.hs#L99)、コミット `cca3d8940`、2026-12-16 参照。
- **P3**: Golem、[`modules/golem-typeset/src/Golem/Typeset/Draw.hs`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L319-L349) および [895–968 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L895-L968)、コミット `cca3d8940`、2026-12-16 参照。
- **P4**: Golem、[`modules/golem-pdf/src/Golem/Pdf/Writer.hs`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L461-L514)、コミット `cca3d8940`、2026-12-16 参照。
- **P5**: Golem、[`modules/golem-driver/src/Golem/Driver.hs`](../../modules/golem-driver/src/Golem/Driver.hs#L1723-L1740)、コミット `cca3d8940`、2026-12-16 参照。
- **P6**: Golem、[`docs/specifications.md`](../specifications.md#L8540-L8556)、コミット `cca3d8940`、2026-12-16 参照。
- **P7**: Golem、[`docs/benchmarks/2026-11-09-typesetting-speed-survey.md`](../benchmarks/2026-11-09-typesetting-speed-survey.md)、コミット `cca3d8940`、2026-12-16 参照。
- **P8**: Golem、[`modules/golem-layout/src/Golem/Layout/KnuthPlass.hs`](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L496-L506)、コミット `cca3d8940`、2026-12-16 参照。
