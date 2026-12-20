# `manual` 匿名クロージャと数学書 3 冊の GHC プロファイル調査（2026-12-20）

## 概要

本調査は、[root ADR 0760](../adr/0760-profile-manual-closures-and-math-target-self.md) に従って `dist-prof` の分離プロファイルビルドを実施し、`manual` の匿名クロージャ（`sample` で 49.1%）および数学書 3 冊（`math-stats`、`math-types`、`math-category`）の内訳と `math-stats` の `target.self` 差を特定した記録である。
通常ビルド `dist-newstyle` を汚さずに 4 書籍の `.prof`、`+RTS -s`、`--timings` JSON を取得し、さらに `manual` では `+RTS -l -hc`（`.eventlog` と `.hp`）も採取した。

計測の結果、推測だけでは見えていなかった二つの重大なボトルネックが判明した。
第一に、`manual` では `Golem.Layout.Japanese.$wunsafeDrop`（`trailingSpaces` の `drop k its`）が CPU 時間の **12.8%**（50,927,126 回呼び出し）を占め、続いて `Golem.Typeset.Memo.trieAt` が **9.8%**、`composeInlinesTree` が **7.3%**、`breakParagraph` が **7.0%**、`runAtSqueezed` が **5.6%**（ピーク保持メモリ 597.2 MB、33.7%）、`$wputLineKeeping` が割当 **7.0%** を占めた。
第二に、数学書 3 冊では `Golem.Typeset.Math` がボックスキーに `show`/`read`（`readMaybe . T.unpack`）の文字列往復を使っているため、`Golem.Doc.IR` の `Read`/`Show` インスタンスが **CPU の 35.2% から 55.5%、総割当の 47.6% から 65.2%** を消費していた。

一方、`math-stats` 固有の `target.self`（プロファイル実行で `1.594s`、`-O1` 実行で `2.047s`）については、`missingGlyphs`、`sidenoteIndentDiagnostics`、`kentenRubyNotices`、`hasErrors`、`codeFontNotice`、`pagesJson` がすべて **0.0%** であり、直接の原因ではないことが確認できた。
したがって、`target.self` に現れる時間は `prepareGalleyPdfWithCache2` 内で確保された遅延サンクの強制時間であるが、`math-stats` だけで `target.self` 側へ計上される厳密な境界は、一時的な `observeSpan` 分割が未実施のため未確認である。

## 測定経路

計測対象と遅延サンク強制の関係を次の図に示す。
実線は `--timings` または `.prof` で直接観測した経路であり、点線は `.prof` の帰属コストと `--timings` の壁時計区間のずれを生む遅延境界を示す。

```mermaid
flowchart TD
  CLI["golem build --target pdf --timings"] --> Target["target (writePdfTarget)"]
  Target --> Prep["prepareGalleyPdfWithCache2 (pdf.prepare)"]
  Prep --> Layout["layoutPrintPdf2 (pdf.layout)"]
  Prep --> Draw["writeDocumentViewWith (pdf.prepare.self)"]
  Prep --> Embed["loadPdfFonts2 / lfEmbed (pdf.embed)"]

  Layout --> JP["manual: trailingSpaces $wunsafeDrop (12.8%)"]
  Layout --> CIT["manual: $wcomposeInlinesTree (7.3%)"]
  Layout --> KP["manual: breakParagraph (7.0%)"]
  Layout --> PLK["manual: $wputLineKeeping (alloc 7.0%)"]
  Layout --> MLD["math-*: mathLayoutDiagnostics (12.1%〜14.6%)"]

  Draw --> MathRS["math-*: Golem.Doc.IR Read/Show (35.2%〜55.5%)"]
  Draw --> Trie["manual: trieAt (9.8%) / $wrunAtSqueezed (5.6%)"]
  Draw --> FontFFI["math-*: $wshapeUnits (9.0%〜10.5%) / $wfontMathTable (5.2%〜6.6%)"]

  Prep -. "遅延サンク (plNotices / view)" .-> Gate["Driver.hs:2208 hasErrors / 2248 missingGlyphs"]
  Gate --> TSelf["math-stats: target.self 1.594s (missingGlyphs 自体は 0.0%)"]
```

## 環境と方法

計測作業は専用 worktree `.worktrees/impl-0760`（ブランチ `impl/root-0760-prof-manual-math`）で実施した。
ベースコミットは `origin/main` の `cef6d5e62` であり、提案 ADR を追加したコミットは `c0f26b44d` である。
対照用の通常 `-O1` バイナリは親リポジトリの `dist-newstyle/build/aarch64-osx/ghc-9.10.3/golem-cli-0.1.0/x/golem/build/golem/golem` を用いた。
`git diff --stat f72ba4cd4..cef6d5e62 -- modules/ app/ src/ cabal.project* '*.cabal' scripts/` の出力は空であり、コードおよびビルド設定に差分はない。

実行環境は次のとおりである。

- OS: macOS 27.0（Build 26A428）
- CPU とメモリ: Apple M1 Max（10 コア）、64 GiB
- コンパイラとツール: GHC 9.10.3（`cabal.project:3`、44 個の `*_p.a` を確認）、cabal-install 3.18.2.0
- 計測対象書籍: `manual`、`samples/math/stats`、`samples/math/types`、`samples/math/category`
- フォント配置: 親リポジトリの各書籍 `fonts/` を一時コピーし、`sh scripts/manual/build-info.sh manual` を実行した（計測後削除し、コミットしない）
- `XDG_CACHE_HOME`: 書籍ごと、バイナリごとに空の一時ディレクトリを割り当てた

### プロファイルビルド手順と `-eventlog` の調整

最初に [root ADR 0760](../adr/0760-profile-manual-closures-and-math-target-self.md) の指定どおり次のコマンドを実行した。

```sh
cabal build exe:golem \
  --builddir=dist-prof \
  --enable-profiling \
  --profiling-detail=late \
  --ghc-options="-O1 -rtsopts -eventlog"
```

しかし、GHC 9.10.3 では `-eventlog` が非推奨フラグ扱いとなり、`-Werror=deprecated-flags` により `golem-color-0.1.0` と `golem-fixtures-0.1.0` のコンパイルが停止した。

```text
error: [GHC-53692] [-Wdeprecated-flags, Werror=deprecated-flags]
    -eventlog is deprecated: the eventlog is now enabled in all runtime system ways
```

そのため、最小の調整として `-eventlog` だけを外し、次のコマンドでビルドをやり直して成功した（成果物サイズ 551 MB、`dist-newstyle` は無変更）。

```sh
cabal build exe:golem \
  --builddir=dist-prof \
  --enable-profiling \
  --profiling-detail=late \
  --ghc-options="-O1 -rtsopts"
```

リンク時に `Warning: -rtsopts and -with-rtsopts have no effect with -no-hs-main.` が出たが、実行ファイルの `main` が `hs_init_ghc()` を経由して RTS 引数を受け付けるため、`+RTS -p -s` および `+RTS -l -hc -s` の両方が正常に動作した。

### 計測コマンド

各書籍で初回実行（`tcold`）により `XDG_CACHE_HOME` を温めた後、`.golem/cache` と `build` を削除してウォーム計測した。
`-O1` ベースラインは `n=1`（`tcold` と `warm` 各 1 回）、プロファイル計測も `n=1` である。

```sh
# 通常 -O1 ベースライン
XDG_CACHE_HOME="$XDG" "$GOLEM_O1" build --target pdf \
  --timings "$LOGS/o1-${NAME}-warm.json" +RTS -T -s -RTS 2>"$LOGS/o1-${NAME}-warm.rts"

# プロファイル計測（時間と割当）
XDG_CACHE_HOME="$XDG" "$GOLEM_PROF" build --target pdf \
  --timings "$LOGS/prof-${NAME}-warm.json" +RTS -p -s -po"$LOGS/prof-${NAME}" -RTS 2>"$LOGS/prof-${NAME}-warm.rts"

# manual のイベントログとヒープ保持プロファイル
XDG_CACHE_HOME="$XDG" "$GOLEM_PROF" build --target pdf \
  +RTS -l -hc -s -ol"$LOGS/manual.eventlog" -po"$LOGS/manual-hc" -RTS 2>"$LOGS/prof-manual-hc.rts"
```

なお、`math-stats` のプロファイル計測は連続実行の初回に空ログ（0 バイト）で終了したため、同じ条件で単独再実行し、終了コード `0` で `7.5 MB` の `prof-math-stats.prof` を取得した。
また、同じマシン上で別ワークツリーの並列ビルドが動作していた時間帯があるため、壁時計秒数は [2026-12-20 のホットスポット調査](2026-12-20-typesetting-hotspot-analysis.md) より大きく揺れている。
そのため、起案基準の判定には環境負荷の影響を受けにくい割当バイト数および `.prof` の相対比率（`%time`、`%alloc`）を主根拠として採用した。

## 通常 `-O1` ベースラインとプロファイル実行の比較

`+RTS -s` および `--timings` JSON から得た主要指標を次に示す。
参考として [2026-12-20 のホットスポット調査](2026-12-20-typesetting-hotspot-analysis.md) のウォーム中央値（`n=3`）も併記する。
`割当 GB` は `+RTS -s` の `bytes allocated in the heap` を $10^9$ で割った値、`最大常駐 MB` は `maximum residency` を $10^6$ で割った値である。

| 書籍 | 条件 | 合計（秒） | `eval` | `pself` | `layout` | `embed` | `write` | `tself` | 割当 GB | 最大常駐 MB | GC CPU（秒） | G0/G1 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `manual` | 12-20 `warm` 中央値 | 17.596 | 1.558 | 2.900 | 6.723 | 1.834 | 2.117 | 0.682 | 49.97 | 1388.9 | 8.39 | 78/8 |
| `manual` | `-O1` `tcold`（今回） | 56.004 | 6.651 | 9.768 | 24.631 | 6.961 | 4.998 | 2.527 | 53.58 | 1602.0 | 8.677 | 83/8 |
| `manual` | `-O1` `warm`（今回） | 40.959 | 4.339 | 5.886 | 22.833 | 3.155 | 2.637 | 1.387 | 49.96 | 1395.3 | 8.196 | 79/7 |
| `manual` | `dist-prof` `warm` | 25.234 | 3.063 | 4.081 | 12.004 | 2.254 | 2.739 | 0.913 | 76.93 | 1910.2 | 13.399 | 128/10 |
| `math-stats` | 12-20 `warm` 中央値 | 6.354 | 0.185 | 2.055 | 1.513 | 0.983 | 0.297 | **1.304** | 20.32 | 185.5 | 0.98 | 26/6 |
| `math-stats` | `-O1` `warm`（今回） | 11.427 | 0.230 | 3.565 | 2.970 | 1.962 | 0.581 | **2.047** | 20.32 | 186.6 | 0.917 | 26/6 |
| `math-stats` | `dist-prof` `warm` | 8.636 | 0.506 | 2.792 | 2.052 | 1.144 | 0.471 | **1.594** | 33.64 | 340.3 | 1.718 | 47/7 |
| `math-types` | 12-20 `warm` 中央値 | 7.067 | 0.132 | 4.244 | 1.351 | 0.855 | 0.276 | 0.120 | 29.67 | 225.5 | 1.22 | 42/5 |
| `math-types` | `-O1` `warm`（今回） | 12.457 | 0.134 | 8.337 | 2.018 | 1.205 | 0.449 | 0.222 | 29.67 | 225.2 | 1.092 | 42/5 |
| `math-types` | `dist-prof` `warm` | 10.451 | 0.398 | 6.340 | 2.022 | 1.018 | 0.416 | 0.156 | 49.54 | 403.9 | 1.854 | 72/7 |
| `math-category` | 12-20 `warm` 中央値 | 7.618 | 0.118 | 5.323 | 0.889 | 0.796 | 0.264 | 0.114 | 24.10 | 221.4 | 1.08 | 33/5 |
| `math-category` | `-O1` `warm`（今回） | 16.169 | 0.171 | 12.390 | 1.495 | 1.168 | 0.622 | 0.202 | 24.10 | 231.2 | 1.035 | 33/5 |
| `math-category` | `dist-prof` `warm` | 10.667 | 0.384 | 7.628 | 1.140 | 0.862 | 0.427 | 0.163 | 39.98 | 319.1 | 1.517 | 58/6 |

`-O1` の割当量と GC 回数は 4 書籍すべてで [2026-12-20 のホットスポット調査](2026-12-20-typesetting-hotspot-analysis.md) とほぼ一致した（`manual` は `49.96 GB` vs `49.97 GB`、数学 3 冊は同値）。
さらに、`math-stats` の `target.self` 比率は `-O1` で `17.9%`（`2.047s / 11.427s`）、`dist-prof` で `18.5%`（`1.594s / 8.636s`）であり、対照 2 冊の `1.2%` から `1.8%` と比べて約 10 倍大きい構造がそのまま再現した。
`dist-prof` の `.prof` 集計における総時間と総割当（プロファイルオーバーヘッド除外値）は、`manual` が `24.98s`/`47,163,980,712` bytes、`math-stats` が `8.25s`/`19,105,377,776` bytes、`math-types` が `11.13s`/`26,581,676,608` bytes、`math-category` が `13.18s`/`21,182,058,152` bytes であった。

## `manual` のプロファイル結果

### 上位 SCC 一覧（`prof-manual.prof`）

`.prof` 先頭の上位表に出力された全 28 SCC を次に示す（合計 `24.98s`、35,226 ticks、10 プロセッサ、割当 `47.16 GB`）。

| SCC | モジュール | `SRC` | `%time` | `%alloc` |
| --- | --- | --- | ---: | ---: |
| `$wunsafeDrop` | `Golem.Layout.Japanese` | `<no location info>` | **12.8** | 0.0 |
| `trieAt` | `Golem.Typeset.Memo` | `src/Golem/Typeset/Memo.hs:62:1-6` | **9.8** | 1.7 |
| `$wcomposeInlinesTree` | `Golem.Layout.Japanese` | `src/Golem/Layout/Japanese.hs:534:1-18` | **7.3** | 4.9 |
| `breakParagraph` | `Golem.Layout.KnuthPlass` | `src/Golem/Layout/KnuthPlass.hs:495:1-14` | **7.0** | 3.1 |
| `$wrunAtSqueezed` | `Golem.Typeset.Draw` | `src/Golem/Typeset/Draw.hs:1487:1-13` | **5.6** | 3.7 |
| `run` | `Golem.Font.CidKeyed` | `src/Golem/Font/CidKeyed.hs:290:1-3` | 2.9 | 0.1 |
| `$wzwToSp` | `Golem.Length` | `<no location info>` | 1.8 | 1.7 |
| `numberComposedFlow` | `Golem.Typeset.Flow.Build` | `src/Golem/Typeset/Flow/Build.hs:1931:1-18` | 1.7 | 4.2 |
| `$wshapeUnits` | `Golem.Font` | `src/Golem/Font.hs:374:1-10` | 1.3 | 0.3 |
| `dpKeyGrid` | `Golem.Layout.Paginate` | `src/Golem/Layout/Paginate.hs:1436:1-9` | 1.3 | 0.1 |
| `$wdrawLineAt` | `Golem.Typeset.Draw` | `src/Golem/Typeset/Draw.hs:2361:1-10` | 1.2 | 1.2 |
| `$wcharClass` | `Golem.Unicode.CharClass` | `src/Golem/Unicode/CharClass.hs:75:1-9` | 1.2 | 0.0 |
| `itemsFor` | `Golem.Layout.Japanese` | `src/Golem/Layout/Japanese.hs:2369:1-8` | 1.2 | 0.9 |
| `placeBookPart` | `Golem.Layout.Paginate.BookParts` | `src/Golem/Layout/Paginate/BookParts.hs:14:1-13` | 1.1 | 2.9 |
| `shapingWith` | `Golem.Typeset.Fonts` | `src/Golem/Typeset/Fonts.hs:1035:1-11` | 1.1 | 1.9 |
| `$wputLineKeeping` | `Golem.Layout.Paginate.State` | `src/Golem/Layout/Paginate/State.hs:307:1-14` | 1.1 | **7.0** |
| `$wglueAmounts` | `Golem.Layout.KnuthPlass` | `src/Golem/Layout/KnuthPlass.hs:802:1-11` | 1.1 | 1.2 |
| `solveInterval` | `Golem.Layout.Paginate.Optimize` | `src/Golem/Layout/Paginate/Optimize.hs:91:1-13` | 0.8 | 1.8 |
| `shapingTextKey` | `Golem.Typeset.Memo` | `src/Golem/Typeset/Memo.hs:92:1-14` | 0.8 | 1.8 |
| `$wplaceLine` | `Golem.Layout.KnuthPlass` | `src/Golem/Layout/KnuthPlass.hs:739:1-9` | 0.6 | 1.6 |
| `go5` | `Golem.Layout.KnuthPlass` | `<no location info>` | 0.5 | 1.1 |
| `readImage2` | `Golem.Pdf.Image` | `<no location info>` | 0.4 | 1.1 |
| `$wunfilterPng` | `Golem.Pdf.Image` | `src/Golem/Pdf/Image.hs:341:1-11` | 0.4 | 1.4 |
| `step` | `Golem.Layout.Paginate` | `src/Golem/Layout/Paginate.hs:438:1-4` | 0.4 | 2.0 |
| `$wclosePage` | `Golem.Layout.Paginate.State` | `src/Golem/Layout/Paginate/State.hs:357:1-9` | 0.3 | 1.8 |
| `advance` | `Golem.Layout.Paginate.State` | `src/Golem/Layout/Paginate/State.hs:376:1-7` | 0.2 | 1.1 |
| `applyBreaks` | `Golem.Layout.Paginate` | `src/Golem/Layout/Paginate.hs:731:1-11` | 0.2 | 2.1 |
| `needBefore` | `Golem.Layout.Paginate` | `src/Golem/Layout/Paginate.hs:562:1-10` | 0.1 | 1.7 |

### 主要 SCC の呼び出し元と `$wlookupLE_info` の帰属

上位 SCC の主なコールスタックを次に示す。

- `Golem.Layout.Japanese.$wunsafeDrop`（個別 12.7%、50,927,126 回呼び出し）: `Golem.Typeset.Flow.Units.composeUnit -> Golem.Layout.Japanese.$wcomposeInlinesTree -> Golem.Layout.Japanese.trailingSpaces` から呼ばれている。
  `modules/golem-layout/src/Golem/Layout/Japanese.hs:1217` の `ends = [k | (k, _) <- indexed, isLineEnd (drop k its)] <> [length its]` が、段落要素ごとに `drop k its` を繰り返す二乗コストであり、通常の `manual` でも最大の単一 CPU ホットスポットになっていた。
- `Golem.Typeset.Memo.trieAt`（合計 9.7% 時間、1.5% 割当、95 箇所）: 最大は `$wrunAt -> $wrunAtSqueezed -> loadPdfFonts2 -> golemFontProvider2 -> memoWith` の 5.3% 時間（1,605,393 回）であり、続いて `$wlookEnv -> $wcomposeEnv -> ... -> memoWith` の 3 箇所が 1.2%（1,686,485 回）、1.1%（1,211,888 回）、0.8%（1,532,002 回）を占めた。
- `Golem.Layout.Japanese.$wcomposeInlinesTree`（包括 30.4% 時間、15.2% 割当）: `composeUnit` 経由が個別 6.6% 時間/4.4% 割当（5,278 回）、`composeTable` 経由が 0.6%/0.3%（2,075 回）であった。
- `Golem.Layout.KnuthPlass.breakParagraph`: `breakAligned` 経由が個別 6.7% 時間/2.9% 割当（4,711 回）、`layoutTable` 経由が 0.2%/0.2%（2,073 回）であった。
- `Golem.Typeset.Draw.$wrunAtSqueezed`: `writeDocumentViewWith -> $wentryAt -> $wdrawLineAt -> $wrunAt` 経由が個別 5.5% 時間/3.3% 割当（包括 14.3%/6.4%、291,765 回）であった。
- `Golem.Layout.Paginate.State.$wputLineKeeping`: `solveGridInterval -> solveInterval -> step -> place -> placeLinesFrom` 経由が割当 4.0%（3,713,641 回）、`paginateHardPrefixesOpt -> solveGridInterval -> solveInterval -> placeLinesFrom` 経由が割当 2.0%（1,860,201 回）、`placeTable` 経由が割当 0.9%（797,292 回）であった。
- `Data.IntMap.Internal.$wlookupLE_info`/`Golem.Unicode.Ranges.lookupRange`: `--profiling-detail=late` では外部パッケージ `containers` の関数に独立 SCC が立たないため、呼び出し側の `Golem.Unicode.CharClass.$wcharClass` 等に計上される。
  `CharClass` モジュール全体（1,050 箇所）の合算でも個別 **1.3% 時間/0.3% 割当**にとどまり、`sample` の `0.9%`（45 件）と整合する。
  なお、`Golem.Unicode.FontMatch` 全体（2,855 箇所）は個別 **0.3% 時間/0.4% 割当**であった。

### ヒープ保持プロファイル（`manual-hc.hp`）と `manual.eventlog`

`manual-hc.hp`（146 サンプル、`manual.eventlog` は 50 MB）のピーク生存メモリは `t=54.95s` 時点の **1,769.8 MB** であった。
保持クロージャの上位は次のとおりである。

| 保持量（MB） | 比率（%） | `manual-hc.hp` のラベル | 対応するコストセンター（`prof-manual.prof`） |
| ---: | ---: | --- | --- |
| 597.2 | 33.7 | `(36318)$wrunAtSqueezed/$wrun...` | `36318`: `Golem.Layout.KnuthPlass.glueKindName11`（`CAF` 下、`$wrunAtSqueezed` 経路） |
| 196.3 | 11.1 | `(23231)readImage2/readImage/...` | `23231`: `Golem.Svg.Xml.lvl79`（`readImage2` 経路） |
| 124.2 | 7.0 | `(36285)$wdrawLineAt/$wentryA...` | `36285`: `Golem.Typeset.TextLayer.actualTextOf`（`$wrunAtSqueezed` 経由、399,411 回） |
| 113.8 | 6.4 | `(23633)trie/memoWith/golemFo...` | `23633`: `Golem.Project.Style.Types.$wpoly_go15`（`trie/memoWith` 経路） |
| 95.5 | 5.4 | `(35918)$wwriteDocumentViewWi...` | `35918`: `Golem.Layout.KnuthPlass.itemStretch`（`$wplaceLine/$wglueAmounts` 経路） |

なお、本環境には `ghc-events` および `eventlog2html` が未導入のため、50 MB の `manual.eventlog` のイベント別時系列解析は未実施である（ピーク保持の特定は `manual-hc.hp` から直接集計した）。

### `sample`（2026-12-20）との差異

[2026-12-20 のホットスポット調査](2026-12-20-typesetting-hotspot-analysis.md) の `sample` では `Haskell anon closure` が 49.1% で関数内訳が不明だったが、`.prof` により主要原因が `trailingSpaces` の `$wunsafeDrop`（12.8%）、`trieAt`（9.8%）、`$wcomposeInlinesTree`（7.3%）、`breakParagraph`（7.0%）、`$wrunAtSqueezed`（5.6%）へ分解された。
一方、C/Rust FFI の葉フレーム比率は `late` プロファイルでは Haskell 側ラッパー（`$wshapeUnits` 等）へ吸収されるため、プロファイルビルドによる最適化阻害とあわせて両方の数値を突き合わせる必要がある。

## 数学書 3 冊の対照比較

### 上位 SCC 比較（`%time` / `%alloc`）

3 冊それぞれの `.prof` 上位 SCC と、`Golem.Doc.IR` モジュール内の `Read`/`Show` 関連 SCC の合算を次に示す。

| SCC / 指標 | モジュール | `math-stats`（8.25s / 19.11 GB） | `math-types`（11.13s / 26.58 GB） | `math-category`（13.18s / 21.18 GB） |
| --- | --- | ---: | ---: | ---: |
| `$w$creadPrec` | `Golem.Doc.IR` | **30.3% / 39.6%** | **51.0% / 57.7%** | **48.1% / 45.5%** |
| `$fReadMathExpr_$creadListPrec` | `Golem.Doc.IR` | **5.1% / 7.0%** | **3.5% / 6.3%** | **7.1% / 13.2%** |
| `$w$cshowsPrec27` | `Golem.Doc.IR` | （上位表外） | （上位表外） | 0.3% / 1.4% |
| `Golem.Doc.IR` Read/Show 合算 | `Golem.Doc.IR` | **35.2% / 47.6%** | **54.6% / 65.2%** | **55.5% / 59.7%** |
| `$wshapeUnits` | `Golem.Font` | **10.5% / 2.4%** | **9.0% / 2.0%** | **10.2% / 3.3%** |
| `$wfontMathTable` | `Golem.Font` | **6.6% / 0.1%** | **5.2% / 0.1%** | **6.6% / 0.2%** |
| `run` | `Golem.Font.CidKeyed` | 4.7% / 0.2% | 3.2% / 0.1% | 2.2% / 0.2% |
| `$wcomposeInlinesTree` | `Golem.Layout.Japanese` | 2.3% / 2.0% | 1.4% / 1.4% | 2.5% / 2.2% |
| `trieAt` | `Golem.Typeset.Memo` | 2.0% / 0.7% | 1.4% / 0.5% | 1.2% / 0.6% |
| `breakParagraph` | `Golem.Layout.KnuthPlass` | 1.9% / 1.9% | （上位表外） | 1.2% / 1.5% |
| `$wunsafeDrop2` | `Golem.Font.CidKeyed` | 1.8% / 0.0% | 1.0% / 0.0% | （上位表外） |
| `$wrunAtSqueezed` | `Golem.Typeset.Draw` | 1.2% / 1.6% | 0.9% / 1.1% | 0.6% / 1.5% |
| `lvl192`（TikZ） | `Golem.Tikz.Expr` | 1.5% / 3.4% | 0.0% / 0.0% | 0.0% / 0.0% |
| `tokens`（TikZ） | `Golem.Tikz.Expr` | 0.8% / 1.6% | 0.0% / 0.0% | 0.0% / 0.0% |
| `$waxisSource`（TikZ） | `Golem.Tikz.Plot` | 0.6% / 1.7% | 0.0% / 0.0% | 0.0% / 0.0% |
| `$wmatching`（TikZ） | `Golem.Tikz.Text` | 0.4% / 1.4% | 0.0% / 0.0% | 0.0% / 0.0% |

### 重大発見: `Golem.Typeset.Math` における `MathExpr` の `Show`/`Read` 往復

`math-category` のコールスタックを追うと、`$w$creadPrec` のほぼすべてが次の経路から呼ばれていた。

- `Golem.Typeset.Draw.$wdrawLineAt -> Golem.Typeset.Math.$winlineMathBox -> $wpieceOf -> mathAltText1 -> Golem.Doc.IR.$fReadMathExpr1`: 122,686 回（個別 37.1% 時間/4.5% 割当、包括 41.3%/8.2%）。
- `Golem.Typeset.Draw.$wdrawLineAt -> Golem.Typeset.Math.$wmathSourceText -> $wpieceOf -> mathAltText1 -> ...`: 123,230 回（個別 4.1%/15.6%、包括 5.5%/20.2%）。
- `Golem.Typeset.Flow.Build.mathLayoutDiagnostics -> $winlineMathBox -> $wpieceOf -> mathAltText1 -> ...`: 122,308 回（個別 3.9%/15.5%、包括 5.3%/20.1%）。
- `displayRowOf -> displayRowPosition1 -> $fReadMathExpr_$creadListPrec`: 各 5,163 から 5,168 回。

実コードを確認すると、`modules/golem-typeset/src/Golem/Typeset/Math.hs:75-111` が `displayMathKey`、`numberKey`、`pieceKey` で `"\0d\0" <> T.pack (show ...)`、`"\0n\0" <> T.pack (show ...)`、`"\0i\0" <> T.pack (show (i, expr))` の文字列を作り、`displayRowOf`（82 行）、`numberOf`（100 行）、`pieceOf`（111 行）で毎回 `readMaybe . T.unpack` を実行して `MathExpr`（`modules/golem-doc/src/Golem/Doc/IR.hs:256-262`、`deriving stock (Eq, Read, Show)`）を復元している。
なお、`sample`（2026-12-20）で数学書 3 冊に `Haskell anon closure` が 35.6% から 38.4% 出ていた主因は、この `Read`/`Show` 往復であった。

### `math-stats` の `target.self` 切り分け結果

`$wwritePdfTarget` 直下のコストセンターを 3 冊で横並び比較した結果を次に示す（すべて包括 `%time`/`%alloc`）。

| 項目（`$wwritePdfTarget` 配下） | `math-stats` | `math-types` | `math-category` |
| --- | ---: | ---: | ---: |
| `--timings` `target.self`（`dist-prof`） | **1.594s（18.5%）** | 0.156s（1.5%） | 0.163s（1.5%） |
| `--timings` `pdf.prepare.self`（`dist-prof`） | 2.792s（32.3%） | 6.340s（60.7%） | 7.628s（71.5%） |
| `missingGlyphs1` / `missingGlyphs_go1` / `_go2` | 0.0% / 0.0% | 0.0% / 0.0% | 0.0% / 0.0% |
| `sidenoteIndentDiagnostics` | 0.0% / 0.0% | 0.0% / 0.0% | 0.0% / 0.0% |
| `kentenRubyNotices_go1` / `codeFontNotice` / `hasErrors_go1` | 0.0% / 0.0% | 0.0% / 0.0% | 0.0% / 0.0% |
| `prepareGalleyPdfWithCache2`（全体包括） | 94.9% / 95.0% | 95.2% / 93.5% | 97.3% / 96.6% |
| `writeDocumentViewWith` | 44.0% / 38.9% | 43.1% / 42.1% | 62.3% / 47.6% |
| `layoutPdf2` | 39.7% / 52.9% | 44.4% / 49.2% | 29.3% / 46.4% |
| `mathLayoutDiagnostics`（`plNotices` 内、`Build.hs:1995`） | 12.1% / 15.5% | 14.1% / 21.0% | 14.6% / 26.9% |
| `loadPdfFonts2`（`golemFontProvider1`） | 10.1% / 1.7% | 6.9% / 1.2% | 4.9% / 1.3% |
| `Golem.Tikz.compileTikz`（`tikzBook` 経由） | **5.7% / 12.5%**（69 回） | 0.1% / 0.0%（4 回） | 0.4% / 0.6%（75 回） |
| 出力された診断（`warm.rts`） | `G08008`×1、`G08803`×4 | `G07167`×14 | `G08008`×1、`G08100`×1 |

観察として、3 冊すべてで `prepareGalleyPdfWithCache2` 以外の `$wwritePdfTarget` 直下コストセンター（`missingGlyphs`、`sidenoteIndentDiagnostics`、`kentenRubyNotices`、`hasErrors`、`codeFontNotice`、`pagesJson`、`writeUtf8File`）は **0.0% 時間/0.0% 割当**であった。
したがって、`math-stats` の `target.self`（`1.594s`）は、`missingGlyphs` 等の走査自体のコストではなく、`prepareGalleyPdfWithCache2` 内で確保された遅延サンク（`Draw.hs:402` が返す `plNotices layout` 等、`Driver.hs:2208` の `hasErrors` で強制される値）に由来することが `.prof` から裏付けられた。

一方、`math-stats` だけで `target.self` が `1.594s`（`math-types` は `0.156s`、`math-category` は `0.163s`）へ跳ねる厳密な遅延強制境界は、本調査では一時的な `observeSpan` 分割（[root ADR 0760](../adr/0760-profile-manual-closures-and-math-target-self.md) 3 節の 3）を行っていないため未確認である。
なお、差分として目立つのは `math-stats` 固有の `Golem.Tikz.compileTikz`（包括 5.7% 時間/12.5% 割当、`Golem.Tikz.Expr` 等）と、`G08803` を 4 件出力している点（他 2 冊は 0 件）である。

## 起案ゲート判定（単一 5% / 合算 10%）

[root ADR 0760](../adr/0760-profile-manual-closures-and-math-target-self.md) の定量基準（単一 **5% 以上**、または同一原因の合算 **10% 以上**）に対する各候補の判定を次に示す。

| 対象書籍 | 最適化候補（`file:line`） | `.prof` 実測値（`%time` / `%alloc`） | 基準該当 | 判断 | 根拠と備考 |
| --- | --- | --- | --- | --- | --- |
| 数学 3 冊 | `Golem.Doc.IR` `MathExpr` の `Read`/`Show` 往復（`Math.hs:81-111`、`IR.hs:262`） | `math-stats` **35.2% / 47.6%**、`math-types` **54.6% / 65.2%**、`math-category` **55.5% / 59.7%** | 該当（単一 5% 超、合算 10% 超） | **起案** | 数学書最大のボトルネック。文字列往復を廃止し ID テーブルまたは構造化キーへ置換する |
| `manual` | `Golem.Layout.Japanese.trailingSpaces`（`$wunsafeDrop`、`Japanese.hs:1217`） | **12.8% / 0.0%**（50,927,126 回） | 該当（単一 5% 超） | **起案** | `drop k its` の二乗走査が通常文書でも支配的。`tails` 化による線形化（[root ADR 0759](../adr/0759-linearize-remaining-quadratic-layout-helpers.md) 提案と合流） |
| 数学 3 冊 | `Golem.Font.$wshapeUnits`（`Font.hs:374`、`sofel_shape_plan_create` 経路） | `math-stats` **10.5% / 2.4%**、`math-types` **9.0% / 2.0%**、`math-category` **10.2% / 3.3%** | 該当（単一 5% 超） | **起案** | `sofel_shape_plan_t*` とバッファのキャッシュ化 |
| `manual` | `Golem.Typeset.Memo.trieAt`（`Memo.hs:62`） | **9.8% / 1.7%**（`manual-hc.hp` で保持 113.8 MB、6.4%） | 該当（単一 5% 超） | **起案** | `$wrunAtSqueezed`（5.3%）および `$wlookEnv`（計 3.1%）からの参照が集中 |
| `manual` | `Golem.Layout.Japanese.$wcomposeInlinesTree`（`Japanese.hs:534`） | **7.3% / 4.9%**（包括 30.4% / 15.2%） | 該当（単一 5% 超） | **起案** | 段落構成の `acc <> new` 等を線形化し割当を削減 |
| `manual` | `Golem.Layout.KnuthPlass.breakParagraph`（`KnuthPlass.hs:495`） | **7.0% / 3.1%**（`breakAligned` 経由 6.7%） | 該当（単一 5% 超） | **起案** | 段落分割ホット経路の個別最適化 |
| `manual` | `Golem.Layout.Paginate.State.$wputLineKeeping`（`Paginate/State.hs:307`） | 1.1% / **7.0%** | 該当（単一割当 5% 超） | **起案** | 改ページ状態更新の割当削減（`manual` の GC 圧力緩和） |
| 数学 3 冊 | `Golem.Font.$wfontMathTable`（`Font.hs:879`、`sofel` `math_sanitize` 経路） | `math-stats` **6.6% / 0.1%**、`math-types` **5.2% / 0.1%**、`math-category` **6.6% / 0.2%** | 該当（単一 5% 超） | **起案** | MATH テーブル問い合わせのグリフ単位メモ化 |
| `manual` | `Golem.Typeset.Draw.$wrunAtSqueezed`（`Draw.hs:1487`） | **5.6% / 3.7%**（`manual-hc.hp` で保持 **597.2 MB、33.7%**） | 該当（単一 5% 超） | **起案** | CPU 時間だけでなくピーク生存メモリでも最大の保持経路 |
| `math-stats` | `Golem.Tikz.compileTikz`（`Tikz.hs:712`、`Golem.Tikz.Expr` 等） | 包括 **5.7% / 12.5%**（`Expr` 個別 2.6% / 5.6%） | 該当（割当 5% 超、包括 10% 超） | **起案** | `math-stats` の 69 図版でのみ顕著。`Read`/`Show` と `sofel` 対策の次順位 |
| `manual` / 数学 3 冊 | `Golem.Font.CidKeyed.run`（`CidKeyed.hs:290`） | `manual` 2.9%（合算 4.2%）、`math-stats` 4.7%（合算 7.5%）、`math-types` 3.2%（合算 5.1%） | 非該当（単一 5% 未満、合算 10% 未満） | **見送り** | 数値記録のみ |
| `manual` | `Golem.Unicode.Ranges.lookupRange` / `IntMap.lookupLE`（`Ranges.hs:22-27`） | `CharClass` 全体でも **1.3% / 0.3%**（`sample` で 0.9%） | 非該当 | **見送り** | 推測最適化せず見送り |
| `manual` | `Golem.Typeset.Flow.Build.numberComposedFlow`（`Build.hs:1931`） | 1.7% / 4.2% | 非該当 | **見送り** | 数値記録のみ |
| `math-stats` | `Golem.Preflight.missingGlyphs` / `pdfSidenoteIndents`（`Driver.hs:2208, 2248`） | **0.0% / 0.0%** | 非該当 | **見送り** | `target.self` 1.594s の直接原因ではない |

## 限界と未確認事項

本調査の限界と残る未確認事項は次のとおりである。

- 別ワークツリーの並列ビルド負荷により壁時計秒数（特に `-O1` の `manual` 40.959s）が通常より延びているため、絶対秒数ではなく割当量と相対比率を主判断材料とした。
- `--profiling-detail=late` では外部ライブラリ（`containers` 等）および C/Rust FFI 内部（`sofel`）が独立 SCC にならないため、それらは Haskell 側ラッパー（`$wshapeUnits`、`$wfontMathTable`、`$wcharClass`）の比率として読んだ。
- `math-stats` の `target.self`（`1.594s`）について、`missingGlyphs` や `pdfSidenoteIndents` が `0.0%` であることは確定したが、`prepareGalleyPdfWithCache2` 内のどの遅延サンクが `math-stats` だけで `target.self` に強制されるかは、一時 `observeSpan` 分割が未実施のため未確認である。
- `manual.eventlog`（50 MB）は `ghc-events` 未導入のためイベント列を未解析であり、保持メモリ分析には `manual-hc.hp` を用いた。
- 本調査では `-eventlog` を外したビルドを 1 回だけ使用し、`--profiling-detail=all-functions` は未実施である。
  ただし、`manual` の上位 SCC に匿名クロージャ名が残らず実関数名へ分解できたため、追加の `all-functions` ビルドは不要と判断した。
- 生 `.prof`、`.eventlog`、`.hp`、および JSON/RTS 生ログはリポジトリ外の一時領域に置き、リポジトリにはコミットしない。

## 参考文献

- **P1**: Golem、[root ADR 0760](../adr/0760-profile-manual-closures-and-math-target-self.md)（`c0f26b44d`、2026-12-20）。
- **P2**: Golem、[2026-12-20 のホットスポット調査](2026-12-20-typesetting-hotspot-analysis.md)（`80eaf715b` 基準、2026-12-20）。
- **P3**: Golem、[root ADR 0759](../adr/0759-linearize-remaining-quadratic-layout-helpers.md)（提案中、残存するレイアウト補助関数の二乗計算の線形化）。
- **P4**: Golem、`modules/golem-typeset/src/Golem/Typeset/Math.hs:75-145`、`modules/golem-doc/src/Golem/Doc/IR.hs:256-262`（`cef6d5e62`、2026-12-20 参照）。
- **P5**: Golem、`modules/golem-layout/src/Golem/Layout/Japanese.hs:1213-1238`、`modules/golem-typeset/src/Golem/Typeset/Memo.hs:45-95`、`modules/golem-typeset/src/Golem/Typeset/Draw.hs:330-405, 1486-1500`、`modules/golem-layout/src/Golem/Layout/KnuthPlass.hs:494-505`、`modules/golem-layout/src/Golem/Layout/Paginate/State.hs:306-320`（`cef6d5e62`、2026-12-20 参照）。
- **P6**: Golem、`modules/golem-driver/src/Golem/Driver.hs:1697, 2203-2248`、`modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs:237, 1177-1204, 1994-1995`、`modules/golem-typeset/src/Golem/Typeset/Tikz.hs:114-139`、`modules/golem-font/src/Golem/Font.hs:373-385, 878-895`（`cef6d5e62`、2026-12-20 参照）。
