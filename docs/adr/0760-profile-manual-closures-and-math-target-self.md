# ADR 0760: `manual` 匿名クロージャと `math-stats` の `target.self` を GHC プロファイルで特定する手順と ADR 化基準を定める

Status: proposed

## 文脈

[2026-12-20 のホットスポット調査](../research/2026-12-20-typesetting-hotspot-analysis.md) では、`manual`（約 606 ページ、ウォーム中央値 `17.596s`）の CPU 稼働サンプルのうち `Haskell anon closure` が 49.1%、`GHC GC` が 23.3% を占め、ヒープ割当が `49.97 GB` に達した。
一方、名前付きシンボルでは `Data.IntMap.Internal.$wlookupLE_info` が 45 サンプル（0.9%）現れただけであり、支配的な関数単位の内訳は葉フレームの `sample` では特定できていない。
さらに、数学書 3 冊のうち `math-stats` だけで `target.self` がウォーム中央値 `1.304s`（全体の 20.5%、`tcold` で `1.473s`）を占めたが、その直接原因は未確認である。

そのため、根拠不足のまま `Golem.Unicode.Ranges.lookupRange` や `Golem.Typeset.Memo.trieAt`、`Golem.Preflight.missingGlyphs` などを推測で最適化すると、労力に見合わない変更や複雑化の恐れがある。
したがって、本 ADR は、GHC `--enable-profiling` と RTS eventlog を使って関数別の包含時間と割当量を確定させる計測手順、再現条件、および最適化 ADR を起案するための定量基準を定める。

## 調査した事項

[2026-12-20 のホットスポット調査](../research/2026-12-20-typesetting-hotspot-analysis.md)（`80eaf715b` 基準）および `main`（`cef6d5e62`）のコードと設定で、次の事実を確認した。

- `manual` のウォーム中央値（`n=3`）は合計 `17.596s`（`pdf.layout` `6.723s`、`pdf.prepare.self` `2.900s`、`pdf.write` `2.117s`、`pdf.embed` `1.834s`、`evaluate` `1.558s`、`target.self` `0.682s`、`build.self` `0.152s`）、ヒープ割当 `49.97 GB`、最大常駐メモリ `1,388.9 MB`、GC CPU `8.39s`（Gen 0 が 78 回、Gen 1 が 8 回）である。
- `manual` の `sample`（CPU 稼働サンプル `n=5,237`）は、`Haskell anon closure` 49.1%、`GHC GC` 23.3%、`OS sync/TLS/VM` 10.1%、`Golem (named Haskell)` 2.2%（`Golem.Unicode.CharClass` 16、`Golem.Layout.Paginate.Decide` 15、`Golem.Layout.KnuthPlass` 13、`Golem.Unicode.FontMatch` 11）、`Data.IntMap.Internal.$wlookupLE_info` 45 件（0.9%）であった。
- `modules/golem-unicode/src/Golem/Unicode/Ranges.hs:22-27` の `lookupRange` が `IntMap.lookupLE n m` を呼んでおり、45 件の `$wlookupLE_info` と整合する（ただし呼び出し元の割合は匿名クロージャのため未確認）。
- `math-stats` の `target.self` はウォーム中央値 `1.304s`（`tcold` `1.473s`）であるのに対し、`math-types` はウォーム `0.120s`（`tcold` `0.125s`）、`math-category` はウォーム `0.114s`（`tcold` `0.102s`）であり、約 10 倍の差がある。
- `modules/golem-driver/src/Golem/Driver.hs:1697` は `TargetPdf` 全体を `PhaseTarget` で計測し、同ファイル `2203-2248` 行の `writePdfTarget` 内では `PhasePdfWrite`（2218-2234 行、2237-2242 行）の**外**で `hasErrors`（2208 行）が `glyphs <> notices <> pdfSidenoteIndents opts e diagFid` を評価する。
  `glyphs`（2248 行）は `modules/golem-preflight/src/Golem/Preflight.hs:197-205` の `missingGlyphs view` を呼んで全ページと全グリフを走査する。
- `cabal.project:3` のコンパイラは `ghc-9.10.3` であり、通常のビルドは `-O1` である。
- `.github/workflows/ci.yml:455-464` および `scripts/ci/test.sh:2515-2526` により、CI の GHC キャッシュは `-slim`（`share/doc`、`*_p.a`、`*.p_hi` を削除）であり、[root ADR 0141](0141-smaller-ghc-and-hackage-index-caches.md) に基づいてプロファイリングライブラリを含まない。
  そのため、CI ランナー上ではそのまま `--enable-profiling` ビルドを実行できない。
- 未確認事項として、`manual` の匿名クロージャ 49.1% の包含時間および割当量の上位関数、`Data.IntMap.Internal.$wlookupLE_info` の呼び出し元内訳、および `math-stats` の `target.self` 1.304s が `missingGlyphs view`、`notices`、`pdfSidenoteIndents`、または遅延サンク強制のいずれに由来するかは未確認である。

## 実装すること

本 ADR は製品コードを変更せず、ローカル環境での計測手順、記録形式、および最適化 ADR 起案の判断基準を整備する。

### 1. 分離したプロファイルビルド手順

通常ビルドの `dist-newstyle` を汚染しないため、プロファイルビルドは専用の `--builddir=dist-prof` で実行する。
ローカル環境にプロファイリングライブラリ付き GHC 9.10.3 があることを前提とし、次の手順を標準とする。

```sh
cabal build exe:golem \
  --builddir=dist-prof \
  --enable-profiling \
  --profiling-detail=late \
  --ghc-options="-O1 -rtsopts -eventlog"
```

インライン化で隠れた匿名クロージャをさらに分解する必要がある場合だけ、追加で `--profiling-detail=all-functions` または対象パッケージ限定で `--profiling-detail=exported-functions` を指定したビルドを `dist-prof-auto` に分ける。
なお、プロファイルビルドは通常ビルドより実行時間が延び、相対比率もオーバーヘッドで歪み得るため、同じコミットでビルドした通常 `-O1` バイナリ（`--timings` と `+RTS -T -s`）を対照ベースラインとして必ず併記する。

### 2. `manual` 匿名クロージャと `$wlookupLE_info` の計測セット

`manual` について、専用の一時 `XDG_CACHE_HOME` を用意し、ウォーム状態で次の 2 種類を採取する。

1. 時間および割当プロファイル: `+RTS -p -s -RTS` を付け、`manual.prof` の上位 30 SCC（時間% と割当%）および `Data.IntMap.Internal`/`Golem.Unicode.Ranges.lookupRange` を含むコールスタックを抽出する。
2. ヒープとイベントログ: `+RTS -l -hc -RTS`（クロージャの種類と保持期間を調べる場合は `-hd` または `-hy` を併用）を付け、最大常駐メモリ `1,388.9 MB` 付近で保持されているクロージャと GC 集中区間を確認する。

また、通常ビルド（`-O1`）の `sample` で観測した比率と `.prof` の比率が大きく食い違う場合は、プロファイリングによる最適化阻害の可能性を調査記録に明記する。

### 3. `math-stats` の `target.self` 切り分け計測セット

`math-stats` だけを単独で測らず、対照群として `math-types` と `math-category` の 2 冊を同一バイナリおよび同一 RTS 条件で計測する。

1. 通常ビルド（`-O1`）で 3 冊それぞれの `--timings` と `+RTS -T -s` を取得し、`target.self` と総時間の差を再確認する。
2. プロファイルビルド（`--builddir=dist-prof`）で 3 冊それぞれを `+RTS -p -s -RTS` 付きで実行し、`writePdfTarget`、`missingGlyphs`、`notices`、`pdfSidenoteIndents`、および遅延評価された `view`/`output` の強制に計上された SCC 時間と割当量を横並びで比較する。
3. `Golem.Driver.hs:2208, 2248` の遅延強制境界が `.prof` だけでは判別できない場合のみ、一時的な計測専用ブランチ（コミットしない）で `observeSpan` を `missingGlyphs`、`notices`、および `pdfSidenoteIndents` に分けて切り分ける。

### 4. 記録形式と再現条件

採取した結果は、`docs/research/` に新しい調査文書（`YYYY-MM-DD-manual-and-math-stats-profile.md` 相当）として記録する。
必須項目は、計測対象コミット SHA、OS/CPU/メモリ、GHC の版とビルドフラグ、実行コマンド、通常 `-O1` のベースライン表、`.prof` 上位 SCC 表、および `math-stats` と対照群の比較表とする。
生 `.prof` や `.eventlog` のような大きなバイナリや長文ログはリポジトリにコミットせず、抜粋と集計のみを `docs/research/`（必要なら TSV を `docs/benchmarks/`）に残す。

### 5. 最適化 ADR 起案の定量基準（ゲート）

根拠不足のまま推測で最適化しないため、最適化 ADR の起案可否を次の基準で判定する。

- 単一の最適化対象（SCC または `file:line` で特定したデータ構造と関数）が、対象区間（`manual` の全体 CPU/総割当量、または `math-stats` の `target.self`）の **5% 以上**を占めることを `.prof` の数値で確認できた場合、その対象を扱う最適化 ADR を起案する。
- 単体では 5% 未満でも、同一原因の複数箇所の合算が **10% 以上**を占め、単一の設計変更で削減できることを確認できた場合、最適化 ADR を起案する。
- 上記いずれの基準も満たさない候補（現状 `sample` で 0.9% の `IntMap.lookupLE` 単体や、`Golem.Typeset.Memo.trieAt` など）は、最適化 ADR を起案せず見送り、`docs/research/` に数値だけを記録する。

## 実装しないこと

- 製品コード（Haskell、C、Rust）の最適化、リファクタリング、および `observeSpan` の恒久追加は行わない。
- プロファイル結果で基準（5% 以上または合算 10% 以上）を満たす前に、`Golem.Unicode.Ranges.lookupRange`、`Golem.Typeset.Memo.trieAt`、`Golem.Preflight.missingGlyphs` を書き換えない。
- [root ADR 0141](0141-smaller-ghc-and-hackage-index-caches.md) および `scripts/ci/test.sh:2515-2526` で定めた CI の GHC `-slim` キャッシュ方針は変更しない。
- `docs/budgets.md` への予算追加や既存予算値の変更は行わない。
- 改善提案 1〜3（SVG 三角関数、`sofel_shape_plan` キャッシュ、`math_sanitize` キャッシュ）および提案 4（[root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md) 提案）の実装は本 ADR の範囲外である。

## 不変条件

本 ADR は製品コードの振る舞いを変えず、計測手順と最適化 ADR の起案基準だけを定めるため、プログラムの入力に対する不変条件は「なし」とする。
代わりに、計測結果の信頼性と判断手順の再現性を次の受けいれ条件で検証する。

## 受けいれ条件

- A1: 同一コミットの `dist-prof` プロファイルビルドが通常ビルド `dist-newstyle` を変更せず完了し、`manual`、`math-stats`、`math-types`、`math-category` の 4 書籍の `.prof` および `+RTS -T -s` が取得できている。
- A2: 計測結果が `docs/research/` に記録され、コミット SHA、実行環境、GHC フラグ、再現コマンド、通常 `-O1` ベースライン、`manual` の上位 SCC 表（匿名クロージャの帰属と `$wlookupLE_info` の呼び出し元を含む）、および `math-stats` と対照 2 冊の `target.self` 比較表がすべて含まれている。
- A3: `manual` および `math-stats` の各上位候補に対して、5%/合算 10% の起案基準への該当有無と、次の判断（最適化 ADR 起案または見送り）が記録に明記されている。

## テスト設計

本 ADR は製品コードを変更しないため、自動単体テストは追加しない。
代わりに、次の手動手順で A1〜A3 を確認する。

- `root ADR 0760 A1`（手動計測）:「実装すること」の 1〜3 のコマンドを実行し、4 書籍の `.prof` ファイルが生成され、通常ビルドの `dist-newstyle` が影響を受けていないことを確認する。
- `root ADR 0760 A2`（文書確認）: `docs/research/` に作成した調査文書に必須項目（コミット SHA、環境、コマンド、ベースライン表、上位 SCC 表、対照 2 冊との比較表）が欠けずに載っており、`file:line` が実コードと一致することを精読で確認する。
- `root ADR 0760 A3`（文書確認）: 上位候補ごとに「5% 以上（または合算 10% 以上）」「該当／非該当」「起案／見送り」の結論が記載されていることを確認する。

## トレードオフ

CI の GHC キャッシュにプロファイリングライブラリを含めない方針（[root ADR 0141](0141-smaller-ghc-and-hackage-index-caches.md)）を保つため、プロファイル計測はローカル環境に依存する。
しかし、`docs/budgets.md:23, 34` のとおり CI キャッシュ容量には 10 GB（`9999999999` バイト）の上限があり、9 GB を超えると PR キャッシュの削除が走るため、頻繁には使わないプロファイリングライブラリを常設するよりも、ローカルの `--builddir=dist-prof` 分離を標準手順とする方が運用コストが低い。

また、`--profiling-detail=late` は最適化への干渉が少ない反面、インライン化で消えた細かい補助関数が見えにくい場合がある。
`late` の結果で上位 SCC の 10% 以上が匿名クロージャのまま残る場合は `all-functions` を併用し、必ず通常 `-O1` の `sample` と `--timings` で裏付けを取る手順にすることで、計測オーバーヘッドによる誤判断を抑える。

## 参考文献

- [root ADR 0141](0141-smaller-ghc-and-hackage-index-caches.md)（GHC と Hackage index キャッシュの縮小）
- [root ADR 0683](0683-build-profiler.md)（ビルドのプロファイラ）
- [root ADR 0759](0759-linearize-remaining-quadratic-layout-helpers.md)（残存するレイアウト補助関数の二乗計算を線形化し、長い段落の予算追加方針を定める、提案中）
- [2026-12-20 のホットスポット調査](../research/2026-12-20-typesetting-hotspot-analysis.md)
- [docs/budgets.md](../budgets.md)
- `cabal.project:3`、`.github/workflows/ci.yml:455-464`、`scripts/ci/test.sh:2515-2526`、`modules/golem-driver/src/Golem/Driver.hs:1697, 2203-2248`、`modules/golem-preflight/src/Golem/Preflight.hs:197-205`、`modules/golem-unicode/src/Golem/Unicode/Ranges.hs:22-27`（`main` の `cef6d5e62`）
