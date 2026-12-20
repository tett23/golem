# 組版ホットスポットの実測プロファイルとコード分析（2026-12-20）

## 概要

本調査は、最新 `origin/main`（`80eaf715b`）における Golem の組版から PDF 生成までのホットスポットを、代表的な 8 書籍の実測プロファイルとソースコード照合によって特定したものである。
[2026-12-18 の性能調査](2026-12-18-typesetting-performance-profile.md)（`6ba6ce1fd`）および [root ADR 0741](../adr/0741-eliminate-quadratic-layout-and-arguments-regression.md) の適用後、`Paginate` 内の二乗計算は解消された。
一方、書籍の種類ごとに異なる 3 つの新しい特大ボトルネックと、長大文書に残る GC 圧力および `Japanese.hs` の残存二乗候補が浮かび上がった。

- **数学書（`samples/math/category`、`types`、`stats`）**: `pdf.prepare.self` が全体の 32.3% から 69.9%（2.055s から 5.323s）を占め、CPU 稼働サンプルの 17.3% から 20.5% が `sofel_font::math_sanitize`、全体で 34.7% から 38.7% が `sofel` 内部に費やされている（`P1`、`P2`、`P3`）。
- **Emet 生成図版（`samples/emet-generative-art`）**: ヒープ割当が 3.73 GB と小さいにもかかわらず `pdf.write` が 5.063s（65.8%）を消費し、CPU 稼働サンプルの 49.5% が GMP の多倍長の整数演算（`_gmpn_hgcd2` 等）に費やされている（P4）。
- **日本語長編と一般書籍（`samples/kanikosen`、`regex-engine`、`emet-book`）**: `kanikosen` の `pdf.embed` が 2.319s（62.3%）を占め、`golem_font_shape` が毎回 `sofel_shape_plan_create` と `destroy` を繰り返すため、CPU 稼働サンプルの 21.7% が `sofel_read` と `sofel_shape` に集中している（`P2`、`P5`）。
- **大部技術文書（`manual`、約 606 ページ）**: `pdf.layout` は 2026-12-18 の 34.878s から 6.723s（ウォーム中央値、-80.7%）へ短縮した一方、ヒープ割当は 49.97 GB、最大常駐メモリは 1,388.9 MB、GHC GC は CPU 稼働サンプルの 23.3% と依然大きい。
- **Emet CST キャッシュの効果**: `.emet` を使用する 4 書籍では、真コールド（空の `XDG_CACHE_HOME`）からウォームで `evaluate` が 1.317s から 1.970s（-55.6% から -70.5%）、ヒープ割当が 3.57 GB から 6.04 GB 短縮された（`P6`）。

対象外は、実装コードの変更、GHC プロファイルビルド（`--enable-profiling`）による包含時間計測、および Linux ランナー上での計測である。
未確認事項として、`manual` における匿名クロージャ（`Haskell anon closure` 49.1%）の関数単位の内訳、`math-stats` でのみ `target.self` が 1.304s ある直接原因、各改善案を実装した後の実測削減量は未確認である。

## ホットスポット図

実測した計測区間と `sample` で観測した主要経路、およびコード分析で対応づけたボトルネックを次の図に示す。
実線は `golem build --timings` または `sample` で直接観測した経路であり、点線はソースコード照合で特定した呼び出し先や遅延サンク強制の境界を示す。

```mermaid
flowchart TD
  CLI["golem build --target pdf --timings"] --> Eval["evaluate"]
  CLI --> Target["target [pdf]"]
  Eval -. "初回のみ ~741 件パース (+1.3〜2.0s)" .-> CstCache["Embed.hs: emet-cst-v1 キャッシュ"]

  Target --> Prep["pdf.prepare"]
  Target --> Write["pdf.write (pdfBytes 遅延サンク強制)"]
  Target --> TSelf["target.self (missingGlyphs / notices)"]

  Prep --> Layout["pdf.layout"]
  Prep --> Embed["pdf.embed"]
  Prep --> PSelf["pdf.prepare.self (writeDocumentViewWith 等)"]

  Layout --> ManGC["manual: 49.97 GB 割当 / GC 23.3%"]
  Layout -. "残存候補 (長大単一段落)" .-> JpQuad["Japanese.hs:544,552,1217 等"]

  PSelf --> MathSan["math-*: sofel math_sanitize (17.3〜20.5%)"]
  MathSan -. "キャッシュ無し FFI" .-> FontMath["Golem.Font.hs:885-888 / layout_query.rs:98"]

  Embed --> ShapePlan["kanikosen 等: sofel_read + sofel_shape (21.7%)"]
  ShapePlan -. "毎回 plan 生成と破棄" .-> GolemShape["golem_font.c:692-704"]

  Write --> Gmp["emet-generative-art: GMP/Integer/Rational (49.5%)"]
  Gmp -. "41桁 piR の Rational 16項級数" .-> SvgNum["Golem.Svg.Number.hs:163-195"]
```

## 環境と方法

基準コミットは `origin/main` の `80eaf715b`（PR #1753 マージ直後）である。
ビルド済みバイナリは親リポジトリの `dist-newstyle/build/aarch64-osx/ghc-9.10.3/golem-cli-0.1.0/x/golem/build/golem/golem`（`f72ba4cd4` 相当の `-O1` ビルド、1,334,860 個の text シンボルを保持）を使用した。
`git diff --stat f72ba4cd4..80eaf715b -- modules/ app/ src/ cabal.project* '*.cabal' scripts/` の出力は空であり、`f72ba4cd4` と `80eaf715b` の間に Haskell と Rust のコードおよびビルド設定の差分はない。

実行環境と主要依存の版は次のとおりである。

- OS: macOS 27.0（Build 26A428）
- CPU とメモリ: Apple M1 Max（10 コア）、64 GiB
- コンパイラとビルドツール: GHC 9.10.3（`cabal.project:3`、最適化 `-O1`）、cabal-install 3.18.2.0
- `emet`: コミット `db777fda66b65eb119766f52b2ab6ef80008e5c7`（`mimoid` `624c92b920c21b3acbce1a47a64f9b80b14337a7`、`scripts/fetch-emet.sh:20-23`）
- `sofel`: `v1.0.0-rc4`（コミット `fd98015e8fb2399c91abb00666a9c2ee04f02b70`、`scripts/fetch-sofel.sh:8-9`）

計測は専用 worktree `.worktrees/research-hotspots` で実施し、親リポジトリの `.golem/` および `.aleph/` には触れなかった。
`manual/fonts` と各サンプル書籍の `fonts/` を一時コピーし、`sh scripts/manual/build-info.sh manual` を実行して対象を整えた。

真コールドとウォームの切り分けでは、書籍ごとに空の一時ディレクトリを `XDG_CACHE_HOME` に割り当て、毎回 `.golem/cache` と `build` を削除した状態で `golem build --target pdf --timings <OUT>.json +RTS -T -s -RTS` を実行した。
初回を真コールド（`tcold`、標本数 1）、同じ `XDG_CACHE_HOME` を再利用する続く 3 回をウォーム（`warm`、標本数 3、中央値を採用）として記録した。
なお、`manual` の初回予備計測（`warm` 1 回のみ、他プロセスと並行する状況の可能性あり）では elapsed が 53.541s へ跳ねたため、本文の比較表には孤立環境で反復採取した `v2` 計測値だけを採用した。

関数レベルプロファイルは、代表 6 書籍（`manual`、`math-category`、`math-types`、`math-stats`、`emet-generative-art`、`kanikosen`）について、ウォーム状態のビルドを `sample <PID> <秒数> 1 -mayDie`（`manual` 15 秒、数学 3 冊と `emet-generative-art` 8 秒、`kanikosen` 5 秒）で 1 ミリ秒間隔サンプリングし、`nm -n` のシンボル表と ASLR スライド補正で葉フレームを解決した。
待機系システムコール（`__psynch_cvwait`、`mach_msg2_trap`、`kevent`、`__workq_kernreturn`、`__semwait_signal`、`semaphore_wait_trap`、`__ulock_wait`、`pthread_cond_wait`、`nanosleep`、`poll`、`swtch_pri`、`cerror_nocancel`）を除外して CPU 稼働サンプルを集計した。

## 結果

### 対象書籍の概要

計測した 8 書籍の規模と、真コールド時に生成された `emet-cst-v1` キャッシュ（`.cbor`）件数を次に示す。

| 書籍 | 種別 | 概算ページ数 | PDF サイズ | `.emet` ファイル数 | `tcold` `.cbor` 件数 |
| --- | --- | ---: | ---: | ---: | ---: |
| `manual` | 大部技術文書（和欧混植） | 約 606p | 8.77 MB | 26 | 754 |
| `samples/kanikosen` | 日本語の長編縦組み | 約 128p | 1.66 MB | 0 | 0 |
| `samples/regex-engine` | 技術書横組み（Emet 図含む） | 約 221p | 3.90 MB | 2 | 742 |
| `samples/emet-book` | 技術書横組み（Emet コードと図） | 約 261p | 4.05 MB | 122 | 741 |
| `samples/math/types` | 数学書（数式中心、tikz 4） | 約 103p | 2.22 MB | 0 | 0 |
| `samples/math/stats` | 数学書（数式と tikz 69） | 約 107p | 2.22 MB | 0 | 0 |
| `samples/math/category` | 数学書（tikzcd 75 と数式） | 約 129p | 2.21 MB | 0 | 0 |
| `samples/emet-generative-art` | Emet 生成図版 100 点 | 約 100p | 0.56 MB | 7 | 747 |

概算ページ数は出力 PDF 内の `/Type /Page`（`/Pages` を除く）の正規表現カウントである。
`.cbor` 件数が 741 から 754 に揃っていることから、真コールド時の大部分は組み込み prelude のパースに由来することが示唆される（`P6`）。

### フェーズ別所要時間と RTS 統計（真コールド vs ウォーム中央値）

単位は秒、ヒープ割当は GB（10^9 バイト）、最大常駐メモリは MB（10^6 バイト）である。
`bself` は `build.self`、`pself` は `pdf.prepare.self`、`tself` は `target.self` を表す。

| 書籍 | 条件 | 合計 | `bself` | `evaluate` | `pself` | `pdf.layout` | `pdf.embed` | `pdf.write` | `tself` | 割当 GB | 最大常駐 MB | GC CPU | G0/G1 回数 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `manual` | `tcold` | 18.817 | 0.134 | 3.506 | 2.663 | 8.299 | 1.965 | 1.637 | 0.602 | 53.58 | 1483.8 | 8.83 | 83/8 |
| `manual` | `warm`（n=3） | 17.596 | 0.152 | 1.558 | 2.900 | 6.723 | 1.834 | 2.117 | 0.682 | 49.97 | 1388.9 | 8.39 | 78/8 |
| `kanikosen` | `tcold` | 3.856 | 0.011 | 0.051 | 0.412 | 0.499 | 2.486 | 0.260 | 0.134 | 5.83 | 247.2 | 0.75 | 5/4 |
| `kanikosen` | `warm`（n=3） | 3.720 | 0.011 | 0.052 | 0.384 | 0.584 | 2.319 | 0.264 | 0.131 | 5.83 | 246.9 | 0.74 | 5/4 |
| `regex-engine` | `tcold` | 6.299 | 0.203 | 1.903 | 0.928 | 1.203 | 1.269 | 0.588 | 0.196 | 16.93 | 601.1 | 2.50 | 21/6 |
| `regex-engine` | `warm`（n=3） | 5.688 | 0.229 | 0.562 | 1.069 | 1.220 | 1.294 | 0.597 | 0.239 | 13.17 | 598.6 | 2.34 | 16/5 |
| `emet-book` | `tcold` | 7.782 | 0.427 | 1.973 | 0.974 | 2.005 | 1.350 | 0.774 | 0.270 | 18.77 | 597.2 | 2.55 | 24/6 |
| `emet-book` | `warm`（n=3） | 6.279 | 0.426 | 0.656 | 0.999 | 1.942 | 1.292 | 0.670 | 0.269 | 15.20 | 651.9 | 2.73 | 18/6 |
| `math-types` | `tcold` | 7.702 | 0.071 | 0.124 | 4.832 | 1.264 | 0.913 | 0.367 | 0.125 | 29.67 | 225.2 | 1.18 | 42/5 |
| `math-types` | `warm`（n=3） | 7.067 | 0.077 | 0.132 | 4.244 | 1.351 | 0.855 | 0.276 | 0.120 | 29.67 | 225.5 | 1.22 | 42/5 |
| `math-stats` | `tcold` | 6.221 | 0.041 | 0.185 | 1.873 | 1.321 | 0.985 | 0.338 | 1.473 | 20.32 | 185.9 | 0.95 | 26/6 |
| `math-stats` | `warm`（n=3） | 6.354 | 0.042 | 0.185 | 2.055 | 1.513 | 0.983 | 0.297 | 1.304 | 20.32 | 185.5 | 0.98 | 26/6 |
| `math-category` | `tcold` | 6.711 | 0.050 | 0.116 | 4.691 | 0.808 | 0.681 | 0.255 | 0.102 | 24.10 | 219.8 | 1.01 | 33/5 |
| `math-category` | `warm`（n=3） | 7.618 | 0.055 | 0.118 | 5.323 | 0.889 | 0.796 | 0.264 | 0.114 | 24.10 | 221.4 | 1.08 | 33/5 |
| `emet-generative-art` | `tcold` | 7.448 | 1.091 | 3.176 | 0.029 | 0.031 | 0.007 | 3.106 | 0.006 | 9.77 | 60.2 | 0.29 | 13/3 |
| `emet-generative-art` | `warm`（n=3） | 7.699 | 1.387 | 1.206 | 0.034 | 0.040 | 0.009 | 5.063 | 0.008 | 3.73 | 51.2 | 0.14 | 5/2 |

ウォーム 3 回の各合計時間（ばらつき）は次のとおりである。

- `manual`: 14.877s、17.625s、17.596s
- `kanikosen`: 3.720s、3.665s、3.724s
- `regex-engine`: 5.057s、5.688s、5.908s
- `emet-book`: 5.885s、6.732s、6.279s
- `math-types`: 7.651s、7.067s、6.691s
- `math-stats`: 6.751s、6.354s、6.163s
- `math-category`: 7.618s、6.903s、7.979s
- `emet-generative-art`: 7.940s、6.492s、7.699s

### 代表 6 書籍の `sample` CPU 稼働カテゴリ比率

待機系システムコールを除外した葉フレームの集計比率（%）を次に示す。

| カテゴリ | `manual`（n=5,237） | `math-category`（n=7,935） | `math-types`（n=5,020） | `math-stats`（n=6,375） | `emet-generative-art`（n=3,694） | `kanikosen`（n=8,475） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `sofel math_sanitize` | 0.0% | **18.4%** | **17.3%** | **20.5%** | 0.0% | 0.0% |
| `sofel_read` | 1.8% | **11.6%** | **10.2%** | **10.1%** | 0.3% | **11.3%** |
| `sofel_shape` | 1.3% | **7.8%** | **6.5%** | **5.4%** | 0.2% | **10.4%** |
| `sofel other` | 0.1% | 0.9% | 0.7% | 1.6% | 0.0% | 0.8% |
| `GMP / Integer / Rational` | 2.0% | 1.3% | 1.0% | 1.6% | **49.5%** | 2.3% |
| `emet / mimoid / Rust` | 0.0% | 0.0% | 0.1% | 0.0% | **14.5%** | 0.1% |
| `libc malloc/free` | 0.6% | 6.0% | 4.5% | 5.6% | **15.6%** | 5.1% |
| `GHC GC` | **23.3%** | 1.0% | 4.9% | 3.4% | 0.5% | 2.9% |
| `OS sync/TLS/VM` | **10.1%** | 2.2% | 4.2% | 3.0% | 2.6% | 4.1% |
| `Haskell anon closure` | 49.1% | 37.6% | 38.4% | 35.6% | 7.4% | 47.7% |
| `Golem (named Haskell)` | 2.2% | 1.3% | 1.0% | 1.0% | 0.4% | 3.3% |

`sofel_read` と `sofel_shape` の `emet-generative-art` における実測値はそれぞれ 0.3% と 0.2% である（上表の `0.0%` 行は四捨五入で 0.0% 未満またはゼロを示す）。
`manual` における `Golem` 名前付き上位は `Golem.Unicode.CharClass`（16）、`Golem.Layout.Paginate.Decide`（15）、`Golem.Layout.KnuthPlass`（13）、`Golem.Unicode.FontMatch`（11）で、`Data.IntMap.Internal.$wlookupLE_info` も 45 サンプル（0.9%）観測された。

## 関数とコードレベルの分析

### 1. 数学書 3 冊: `sofel_font::math_sanitize` の毎回再実行

観察として、`math-category`、`math-types`、`math-stats` では `pdf.prepare.self` がそれぞれ 5.323s（69.9%）、4.244s（60.1%）、2.055s（32.3%）を占め、ヒープ割当は 20.32 GB から 29.67 GB に達する。
`sample` のコールスタックでは、`sofel_font::math_sanitize::Ctx::math` が `math-category` で 1,462 件（18.4%）、`math-types` で 868 件（17.3%）、`math-stats` で 1,306 件（20.5%）観測された。
その呼び出し元は、`golem_font_math_italics`、`golem_font_math_top_accent`、`golem_font_math_kern`、`golem_font_math_has`、`golem_font_math_constant` 経由の `sofel_font::layout_query` であった。

コード上の根拠として、Golem 側の `modules/golem-font/src/Golem/Font.hs:878-892` の `fontMathTable` は、`constants`（56 個）だけをリスト束縛で保持する一方、`mtItalics`、`mtTopAccent`、`mtExtended`、`mtKern`、`mtVariants`、`mtAssembly` をキャッシュせずに毎回 C FFI へ渡す（`P3`）。
`modules/golem-font/cbits/golem/golem_font.c:892-977` も各関数から直接 `sofel_math_*` を呼ぶ（`P5`）。
そしてピン版 `sofel`（`fd98015e`）の `crates/sofel-font/src/layout_query.rs:98-103` の `fn math(&self)` は、呼び出しのたびに `crate::math_sanitize::sane(data)` を実行して `MATH` テーブル全体をサニタイズしている（`P2`）。

```rust
fn math(&self) -> Option<Math<'data>> {
    self.font()
        .table(Tag::new(b"MATH"))
        .filter(|data| crate::math_sanitize::sane(data))
        .and_then(|data| Math::new(data).ok())
}
```

解釈として、`math-types` は `tikz` ブロックが 4 個しかないにもかかわらず `math_block` が 210 個、インライン数式が 2,026 個あり、`pdf.prepare.self` が 4.244s に達している。
したがって、`pdf.prepare.self` の支配的要因は TikZ ではなく、グリフごとの OpenType MATH 問い合わせのたびに `MATH` テーブル全体が再サニタイズされている構造である。
推測として、`sofel` 側で `Font` 単位にサニタイズ済み判定を保持するか、Golem 側 `fontMathTable` で `IntMap`/`HashMap` によるグリフ単位メモ化を行えば、数学書の `pdf.prepare.self` と総ビルド時間を大きく削減できる見込みである。

なお、`math-stats` だけで `target.self` が 1.304s（20.5%）ある理由は、遅延評価された `notices` または `missingGlyphs view`（`modules/golem-driver/src/Golem/Driver.hs:2208, 2248`）の強制タイミングで `sofel` または数式検証が走った可能性が高いが、`math-stats` 固有の切り分けは未確認である。

### 2. `emet-generative-art`: `Rational` 級数による GMP GCD 爆発

観察として、`emet-generative-art` はヒープ割当が 3.73 GB（`warm`）、最大常駐メモリが 51.2 MB、GHC GC が 0.5% にすぎないにもかかわらず、`pdf.write` が 5.063s（65.8%）を占める。
`sample` の葉フレームでは `_gmpn_hgcd2` が 1,112 件（30.1%）、`_gmpn_matrix22_mul1_inverse_vector` が 245 件（6.6%）、`_gmpn_mul_basecase` が 128 件（3.5%）、`_gmpn_sbpi1_div_qr` が 86 件（2.3%）を占め、`GMP / Integer / Rational` 全体で 1,828 件（49.5%）に達した。
コールスタックの直上は `_gmpn_gcd <- _gmpz_gcd <- integer_gmp_mpn_gcd <- GHC.Num.Backend.GMP.bignat_gcd` であった。

コード上の根拠として、`modules/golem-typeset/src/Golem/Typeset/Draw.hs:365, 389` の `finish` が返す `output` は遅延評価され、`modules/golem-driver/src/Golem/Driver.hs:2225` の `let bytes = pdfBytes output`（`PhasePdfWrite` 区間内）で初めて強制される（`P7`、`P8`）。
そのため、`emet-generative-art` で図版の PDF 変換とシリアライズが `pdf.write` に計上される。
また、同サンプルの `functions/` 内では `turn`（`D.Rotate` を生成、`samples/emet-generative-art/functions/shape.emet:60`）が 42 箇所で使われており、`modules/golem-typeset/src/Golem/Typeset/Svg.hs:250-253` および `modules/golem-svg/src/Golem/Svg.hs:967` は `cosSinDeg` ではなく `cosDeg` と `sinDeg` を別々に呼んでいる（`P4`）。
さらに `modules/golem-svg/src/Golem/Svg/Number.hs:163-195` の `cosSinDeg` は、41 桁の `piR`（`/ 10^40`）から作った `r` に対し、`roundTo` を挟まずに 16 項の Taylor 級数を `Rational` のまま計算し、`sum` している（`P4`）。

```haskell
piR :: Rational
piR = 31415926535897932384626433832795028841971 % (10 ^ (40 :: Int))
...
c = roundTo (series 1 (\k -> negate (r * r) / fromInteger ((2 * k - 1) * (2 * k))))
...
series first ratio = sum (take 16 (scanl (\acc k -> acc * ratio k) first [1 ..]))
```

解釈として、`Rational` の 16 項累乗と加算では分子と分母の桁数が幾何級数的に増大し、毎演算で GMP の `bignat_gcd`（`_gmpn_hgcd2`）が走る。
加えて `cosDeg` と `sinDeg` の別呼び出しで、その計算が 2 倍走っている（`Golem.Svg.hs:930-931` の楕円弧変換では同一角度 `t` に対し 4 回）。
推測として、`cosSinDeg` と `atan2Deg`（`Number.hs:203-218`）の内部演算を固定スケール `Integer`（または各ステップで `roundTo` 相当に丸める計算）に置換し、呼び出し側を `cosSinDeg` の 1 回呼び出しへ統一すれば、`emet-generative-art` の `pdf.write` は劇的に短縮される。
なお、同サンプルの `emet / mimoid / Rust`（14.5%）は CBOR デコード（`read_text_body` 1.3%、`read_uint_arg` 0.8%、`parse_unbounded_cbor` 0.7%）を含み、`build.self`（1.387s）と `evaluate`（1.206s）に寄与している。

### 3. `kanikosen` 等: `golem_font_shape` ごとの `sofel_shape_plan_create` 生成

観察として、`kanikosen` では `pdf.embed` が 2.319s（62.3%）を占める。
`sample` では `sofel_read` が 959 件（11.3%）、`sofel_shape` が 878 件（10.4%）で、コールスタックは `sofel_shape::digest::add_ranges` および `sofel_read::layout::sanitize::assess` から `sofel_font::Font::shaping_tables -> sofel_shape::layout::Layout::new -> sofel_shape::plan::ShapePlan::new -> sofel_shape_plan_create -> golem_font_shape` であった。

コード上の根拠として、`modules/golem-font/cbits/golem/golem_font.c:692-704` の `golem_font_shape` は、呼び出しのたびに `sofel_shape_plan_create`、`sofel_buffer_create`、`sofel_shape_plan_destroy`、`sofel_buffer_destroy` を実行している（`P5`）。
ピン版 `sofel`（`fd98015e`）の `crates/sofel-capi/src/shape.rs:518-555` でも、`sofel_shape_plan_create` は毎回 `ShapePlan::new(font.font.instance(location), props, &features)` を構築する（`P2`）。

解釈として、`kanikosen`（約 128p）だけでなく、`regex-engine`（`pdf.embed` 1.294s/22.7%）、`emet-book`（1.292s/20.6%）、および数学 3 冊（`sofel_read` 10.1〜11.6%、`sofel_shape` 5.4〜7.8%）のすべてに同じオーバーヘッドが発生している。
推測として、`golem_font` 構造体内に `(script, lang, vertical, features)` をキーとする `sofel_shape_plan_t*` キャッシュと再利用 `sofel_buffer_t*` を持たせるだけで、Golem 側の小さな C 変更（`sofel` 更新不要）により、全書籍のシェイピングと `pdf.embed` 周辺の CPU 時間を大きく削減できる。

なお、なぜ `kanikosen` で `golem_font_shape` が `pdf.embed` の時間帯に見えるかは、遅延評価された `used`（`Draw.hs:375-377`）の強制タイミングで `lfShape` が実行された可能性と、`sofel` のサブセット化自体でも同じ `sanitize` 経路が走る可能性の両方があるが、厳密な境界切り分けは未確認である。

### 4. `manual`: 高アロケーションと並列 GC 圧力

観察として、`manual`（ウォーム中央値 17.596s）では `pdf.layout` が 6.723s（38.2%）と依然最大であり、総割当は 49.97 GB、最大常駐メモリは 1,388.9 MB、GC CPU は 8.39s（Gen 0 が 78 回、Gen 1 が 8 回）である。
`sample` では `GHC GC` が 23.3%、`OS sync/TLS/VM`（`_tlv_get_addr`、`madvise`、`__psynch_mutexwait` 等）が 10.1%、`Haskell anon closure` が 49.1% を占めた。
名前付き Golem モジュールでは `Golem.Unicode.CharClass`（16）、`Golem.Layout.Paginate.Decide`（15）、`Golem.Layout.KnuthPlass`（13）、`Golem.Unicode.FontMatch`（11）が上位で、`Data.IntMap.Internal.$wlookupLE_info`（`modules/golem-unicode/src/Golem/Unicode/Ranges.hs:23` と整合）が 45 サンプル（0.9%）出た。

解釈として、`root ADR 0741` により `Paginate` 内の明確な二乗計算は取り除かれたため、`manual` では単一の極端な関数ではなく、組版全体での大量の中間データ割当（49.97 GB）と並列 GC の同期コストがボトルネック化している。
匿名クロージャが 49.1% を占めるため、関数単位での次の一手を正確に決めるには、`-O1` バイナリの `sample` ではなく GHC プロファイルビルド（`--enable-profiling`）または RTS イベントログによる計測が必要である。

### 5. `2026-12-19` 調査の残存二乗候補（`Japanese.hs`）

[2026-12-19 の残存二乗調査](2026-12-19-remaining-quadratic-long-paragraph.md)（`P9`）が挙げた箇所が `80eaf715b` にもそのまま残っているかを直接確認した。

- `modules/golem-layout/src/Golem/Layout/Japanese.hs:540-552`（`composeInlinesTree`）: `foldl' emit` 内で各 piece ごとに `acc <> new` と `length acc` を呼んでおり、1 段落の piece 数に対して O(P^2) の再構築と走査が残る。
- `Japanese.hs:715-720`（`place`）: `d <> [a]` と `lead <> [a]` の末尾連結が残る。
- `Japanese.hs:1118, 1132, 1138, 1148`（`rubySegments` と `rubyBase`）: ルビ列に対する `ns <> [...]`、`ps <> ...`、`nodes <> ...`、`owners <> ...` の末尾連結が残る。
- `Japanese.hs:1213-1235`（`trailingSpaces`）: `ends = [k | (k, _) <- indexed, isLineEnd (drop k its)] <> [length its]` が各要素で `drop k its` を再走査する O(N^2) 実装であり、`before` も `reverse (take e indexed)` を繰り返す。
- `Japanese.hs:1631`（`locatorItems`）: `acc <> map restore new` の末尾連結が残る。
- `Japanese.hs:2665`（`markLabelBox`）: `before <> [Box ...] <> drop (maximum ixs + 1) items` の再構築が残る。
- `modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs:154`（`Paragraphs` の `Semigroup`）と `modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs:608`（`shExtra <> [feature]`）の末尾連結も残る。

解釈として、通常の大部書籍（`manual` の段落は比較的短い）では `sample` 上の `Golem.Layout.Japanese` の割合は 0.1% 未満（匿名クロージャとしてインライン化されている分を除く）だが、1024 文字 × n 行の極端な単一段落では `n=25` から `n=50` で 3.9 倍（[ベンチマーク記録](../benchmarks/2026-12-19-paginate-and-arguments-perf.md)）へ悪化する確実な線形化漏れである。
特に `composeInlinesTree`（540-552 行）と `trailingSpaces`（1213-1235 行）は全段落で必ず通るホット経路のため、逆順蓄積と `tails` 化は低リスクで有効である。

### 6. Emet クロスプロセス CST キャッシュ（`emet-cst-v1`）

`modules/golem-emet/src/Golem/Emet/Embed.hs:1331-1426` は、文法ハッシュごとの `XDG_CACHE_HOME/golem/emet-cst-v1/<sha256(grammar)>/<sha256(source)>.cbor` に CST を保存する（`P6`）。
実測では、`.emet` を使う 4 書籍の真コールド時 `evaluate` が、ウォーム時と比べて 1.317s から 1.970s 長く、ヒープ割当も 3.57 GB から 6.04 GB 多かった。
これは初回起動時に毎回 ~741 件の prelude がパースされる固定費がディスクキャッシュによって吸収されていることを示す。

## 2026-12-18 および 2026-12-19 計測との比較

`manual` と `kanikosen` の推移を次に示す（`6ba6ce1fd` は `P10`、`ad1a8d6da` と [root ADR 0741](../adr/0741-eliminate-quadratic-layout-and-arguments-regression.md) 後は `P11`、`80eaf715b` は本調査）。

| 対象 | 版 | 条件 | 合計（秒） | `evaluate` | `pdf.layout` | `pdf.embed` | `pdf.write` | 割当 GB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `manual` | `cca3d8940`（12-16） | 参考 | 114.902 | 6.518 | 37.749 | 19.857 | 0.009 | 31.75 |
| `manual` | `84b13b6f0`（12-17） | 参考 | 9.877 | 0.529 | 2.899 | 1.499 | 0.004 | 31.38 |
| `manual` | `6ba6ce1fd`（12-18） | 単発 | 46.231 | 3.255 | 34.878 | 1.718 | 1.741 | 56.71 |
| `manual` | `ad1a8d6da`（12-19 実装前） | 単発 | 18.190 | 3.088 | 8.187 | 1.804 | 未記載 | 61.88 |
| `manual` | [root ADR 0741](../adr/0741-eliminate-quadratic-layout-and-arguments-regression.md) 後（12-19） | 単発 | 17.158 | 2.938 | 7.390 | 1.452 | 未記載 | 56.09 |
| `manual` | `80eaf715b`（12-20） | `warm` 中央値（n=3） | 17.596 | 1.558 | 6.723 | 1.834 | 2.117 | 49.97 |
| `kanikosen` | `cca3d8940`（12-16） | 参考 | 16.451 | 0.604 | 2.532 | 8.335 | 0.002 | 5.23 |
| `kanikosen` | `6ba6ce1fd`（12-18） | 単発 | 16.651 | 0.291 | 2.045 | 10.812 | 1.121 | 5.86 |
| `kanikosen` | `80eaf715b`（12-20） | `warm` 中央値（n=3） | 3.720 | 0.052 | 0.584 | 2.319 | 0.264 | 5.83 |

変化の要点は次の 3 点である。

1. `manual` の `pdf.layout` は `6ba6ce1fd`（34.878s）から `80eaf715b`（6.723s）へ -80.7% 短縮され、`evaluate` も CST キャッシュにより `2.938s` から `1.558s`（-47.0%）へ短縮された。
2. `kanikosen` の合計時間は `6ba6ce1fd`（16.651s）から `80eaf715b`（3.720s）へ -77.7% 短縮された（4.48 倍高速化）が、`pdf.embed`（2.319s）が全体の 62.3% を占める構造に変わった。
3. 一方、`manual` の `pdf.write` は `cca3d8940`（0.009s）に対して `6ba6ce1fd` 以降 1.7s から 2.1s 台へ増えており、`pdfBytes` の強制や `pages.json` 等への計算移動の影響が残っている（原因の厳密な切り分けは未確認）。
また、2026-12-18 調査で評価エラーだった `samples/regex-engine` は、`80eaf715b` で正常終了しウォーム中央値 5.688s で計測できた。

## 改善提案

計測結果と変更範囲の大きさに基づき、優先度順に改善案を整理する。
期待効果は `sample` の占有比率に基づく推測であり、実装後の再計測で確定させる。

| 優先度 | 対象箇所 | 施策内容 | 期待効果（推測） | 難易度 | 変更範囲 | ADR 要否 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `Golem/Svg/Number.hs:163-218`、`Golem/Typeset/Svg.hs:250-253`、`Golem/Svg.hs:967` | `cosSinDeg` と `atan2Deg` を固定スケール `Integer`（または毎項丸め）に置換し、`cosDeg` と `sinDeg` の別呼び出しを `cosSinDeg` に統合する | `emet-generative-art` の `pdf.write`（5.063s、GMP 49.5%）を大幅短縮。全 SVG 回転と弧の図形に波及 | 低 | `golem-svg`、`golem-typeset` | 小 ADR または不要（精度不変性の確認） |
| 2 | `modules/golem-font/cbits/golem/golem_font.c:692-704` | `golem_font` 内に `(script, lang, vertical, features)` キーの `sofel_shape_plan_t*` キャッシュと再利用 `sofel_buffer_t*` を設ける | `kanikosen` の `pdf.embed`（62.3%）、`regex-engine`（22.7%）、`emet-book`（20.6%）、数学書 3 冊の `sofel_read`/`sofel_shape` を大幅削減 | 低〜中 | `golem-font` C 層のみ（`sofel` 更新不要） | 必要（スレッド安全性の明文化） |
| 3 | `modules/golem-font/src/Golem/Font.hs:878-892` および `sofel` `layout_query.rs:98-103` | 短期は Golem 側 `fontMathTable` にグリフ単位メモ化を追加する。中期は `sofel` 側で `MATH` テーブルのサニタイズ済み状態を `Font` にキャッシュする | 数学書 3 冊の `pdf.prepare.self`（2.06〜5.32s、`math_sanitize` 17.3〜20.5%）を大幅削減 | 低（Golem 側）／中（`sofel` 側） | `golem-font` または `sofel` | 必要（上流 `sofel` ADR 含む場合は 2 リポジトリ） |
| 4 | `Golem/Layout/Japanese.hs:540-552, 715-720, 1118-1148, 1213-1235, 1631, 2665`、`Heads.hs:154`、`Types.hs:608` | `composeInlinesTree` の `acc <> new` と `trailingSpaces` の `drop k its` 等を逆順蓄積および `tails` 走査へ線形化する | 長大単一段落の二乗計算を解消。通常書籍の割当削減と `docs/budgets.md` への予算追加の前提条件を満たす | 低 | `golem-layout`、`golem-typeset` | 必要（[2026-12-19 調査](2026-12-19-remaining-quadratic-long-paragraph.md) の後続 ADR） |
| 5 | `manual` 全体（49.97 GB 割当、GC 23.3%）と `math-stats` の `target.self`（1.304s） | GHC プロファイルビルド（`--enable-profiling`）または RTS イベントログで匿名クロージャ（49.1%）と `target.self` の正体を特定する | 次期 `manual` 最適化（17.6s → 数秒）の標的を確定 | 中 | 計測のみ（コード変更なし） | 不要 |
| 6 | `Golem/Typeset/Memo.hs:61-63`、`Golem/Unicode/Ranges.hs:23` | 頻出 1 文字シェイピング向け平坦配列キャッシュと、`IntMap.lookupLE` のホット文字範囲向け高速経路を検討する | `manual` の数%レベルの底上げ（優先度 1〜4 の後で再計測して判断） | 低〜中 | `golem-typeset`、`golem-unicode` | 必要（実測次第） |

## 再現と限界

代表計測の再現コマンドは次のとおりである（`.worktrees/research-hotspots` で `manual/fonts`、`samples/*/fonts`、`scripts/manual/build-info.sh manual` を用意済みとする）。

```sh
GOLEM=/path/to/golem
XDG_TMP=$(mktemp -d)
cd manual
rm -rf .golem/cache build
XDG_CACHE_HOME="$XDG_TMP" "$GOLEM" build --target pdf --timings /tmp/manual-tcold.json +RTS -T -s -RTS 2>/tmp/manual-tcold.rts
XDG_CACHE_HOME="$XDG_TMP" "$GOLEM" build --target pdf --timings /tmp/manual-warm1.json +RTS -T -s -RTS 2>/tmp/manual-warm1.rts
```

限界は次のとおりである。

- 真コールド（`tcold`）は各書籍 1 回、ウォーム（`warm`）は 3 回の中央値であり、OS スケジューリングや他プロセスの負荷による揺れ（特に `manual` の `warm` 14.877〜17.625s、`emet-generative-art` の 6.492〜7.940s）が含まれる。
- `sample` は 1 ミリ秒間隔の葉フレームに基づくため、GHC がインライン化した匿名クロージャ（`manual` の 49.1% 等）の包含時間は特定できない。
- バイナリは `80eaf715b` ではなく `f72ba4cd4` からビルドした既存バイナリを用いた（間の差分にコードとビルド設定の変更がないことは `git diff --stat` で確認済み）。
- `math-stats` の `target.self`（1.304s）と `kanikosen` の `pdf.embed` 期間内に `golem_font_shape` が現れた遅延強制境界は未確認である。
- 各改善案の削減秒数は推測であり、実測で検証していない。

## 参考文献

- **P1**: Golem、[`samples/math/category`](../../samples/math/category)、[`samples/math/types`](../../samples/math/types)、[`samples/math/stats`](../../samples/math/stats)、コミット `80eaf715b`、2026-12-20 計測。
- **P2**: `sofel`、`crates/sofel-font/src/layout_query.rs:98-103`、`crates/sofel-font/src/math_sanitize.rs:1-40`、`crates/sofel-capi/src/shape.rs:518-555`、コミット `fd98015e8fb2399c91abb00666a9c2ee04f02b70`、2026-12-20 参照。
- **P3**: Golem、[`modules/golem-font/src/Golem/Font.hs`](../../modules/golem-font/src/Golem/Font.hs#L878-L892)、コミット `80eaf715b`、2026-12-20 参照。
- **P4**: Golem、[`modules/golem-svg/src/Golem/Svg/Number.hs`](../../modules/golem-svg/src/Golem/Svg/Number.hs#L163-L218)、[`modules/golem-svg/src/Golem/Svg.hs`](../../modules/golem-svg/src/Golem/Svg.hs#L967)、[`modules/golem-typeset/src/Golem/Typeset/Svg.hs`](../../modules/golem-typeset/src/Golem/Typeset/Svg.hs#L250-L253)、[`samples/emet-generative-art/functions/shape.emet`](../../samples/emet-generative-art/functions/shape.emet#L60)、コミット `80eaf715b`、2026-12-20 参照。
- **P5**: Golem、[`modules/golem-font/cbits/golem/golem_font.c`](../../modules/golem-font/cbits/golem/golem_font.c#L659-L708) および [892-977 行](../../modules/golem-font/cbits/golem/golem_font.c#L892-L977)、コミット `80eaf715b`、2026-12-20 参照。
- **P6**: Golem、[`modules/golem-emet/src/Golem/Emet/Embed.hs`](../../modules/golem-emet/src/Golem/Emet/Embed.hs#L1331-L1426)、コミット `80eaf715b`、2026-12-20 参照。
- **P7**: Golem、[`modules/golem-typeset/src/Golem/Typeset/Draw.hs`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L330-L404)、コミット `80eaf715b`、2026-12-20 参照。
- **P8**: Golem、[`modules/golem-driver/src/Golem/Driver.hs`](../../modules/golem-driver/src/Golem/Driver.hs#L2203-L2248)、コミット `80eaf715b`、2026-12-20 参照。
- **P9**: Golem、[`docs/research/2026-12-19-remaining-quadratic-long-paragraph.md`](2026-12-19-remaining-quadratic-long-paragraph.md)、[`modules/golem-layout/src/Golem/Layout/Japanese.hs`](../../modules/golem-layout/src/Golem/Layout/Japanese.hs#L540-L552)、[`modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs`](../../modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L154)、[`modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs`](../../modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L608)、2026-12-20 参照。
- **P10**: Golem、[`docs/research/2026-12-18-typesetting-performance-profile.md`](2026-12-18-typesetting-performance-profile.md)（`6ba6ce1fd`、2026-12-18）。
- **P11**: Golem、[`docs/adr/0741-eliminate-quadratic-layout-and-arguments-regression.md`](../adr/0741-eliminate-quadratic-layout-and-arguments-regression.md) および [`docs/benchmarks/2026-12-19-paginate-and-arguments-perf.md`](../benchmarks/2026-12-19-paginate-and-arguments-perf.md)（2026-12-19）。
- **P12**: Golem、[`modules/golem-unicode/src/Golem/Unicode/Ranges.hs`](../../modules/golem-unicode/src/Golem/Unicode/Ranges.hs#L23)、[`modules/golem-typeset/src/Golem/Typeset/Memo.hs`](../../modules/golem-typeset/src/Golem/Typeset/Memo.hs#L61-L63)、コミット `80eaf715b`、2026-12-20 参照。
