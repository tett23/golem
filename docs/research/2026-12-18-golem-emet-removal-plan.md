# 通常組版への tett23/emet 組み込みと Golem 側 Emet インタプリタ削除計画

## 概要

本調査は、`tett23/emet` の静的ライブラリ（`libemet.a`）を Golem の通常組版（`golem build`）と周辺ツールへ組み込み、Golem 側の Haskell 製 Emet インタプリタを段階的に削除するための計画をまとめたものである。
現状の `origin/main`（`6ba6ce1fd`）では、[root ADR 0659](../adr/0659-embed-tett23-emet.md) により `Golem.Emet.Embed` と prelude が導入され、[root ADR 0669](../adr/0669-emet-recipes.md) によりレシピ集と検証基盤が整備されたが、通常組版、LSP、および REPL は依然として Haskell 側の `Golem.Emet` 処理系を呼び出している。
そのため、`modules/golem-emet/` のソース 26 ファイル（17,359 行）のうち 18 ファイル（14,214 行）が削除候補となる一方で、通常組版への切り替えには `pub inline` / `pub block` 構文、診断コードの対応、194 個の `.emet` ファイル移行、および `tett23/emet` 側の Windows 対応と Wasm ABI 出力が前提となる。
なお、本調査はコードと設定の静的棚卸しに基づく設計計画であり、各段階の最終的な仕様決定と性能予算の確認は後続の ADR と実装時の計測に委ねる。

## 範囲と方法

調査の基準リビジョンは、Golem 本体が `origin/main` の `6ba6ce1fd`、同梱された `tett23/emet` が `scripts/fetch-emet.sh:20` でピン留めされた `a5cea48c4512cdc4ce19bc9b9af5bea9197f40e8` である。
対象は `modules/golem-emet/` 配下の全ファイル、`modules/` 配下からの `Golem.Emet` および `golem-emet` への全参照箇所、`cabal.project.wasm`、リポジトリ内の全 `.emet` ファイル、ならびに `tett23/emet` の FFI と構文・診断実装である。
調査には `find` と `wc -l` による行数集計、`rg` による依存と診断コードの検索、および `Golem.Emet.Embed`、`Golem.Evaluate`、`Golem.Cli.Migrate` の精読を用いた。

## 現状の棚卸し

### `modules/golem-emet/` のモジュール分類

`modules/golem-emet/` には、Haskell ソース 26 ファイル（17,359 行）、テスト 20 ファイル（5,020 行）、C ABI 橋渡し 2 ファイル（249 行）、および `golem-emet.cabal`（112 行）の計 22,740 行が存在する [P1]。
以下の表は、これらのファイルを「残す層」「再構成または移行する層」「削除対象の Haskell 処理系」に分類したものである。

| 分類 | 対象ファイルと行数 | 現在の役割 | 移行後の扱い |
| --- | --- | --- | --- |
| 残す層（FFI・C ABI・Prelude・Recipes） | `cbits/golem_emet.h` (90)、`cbits/golem_emet.c` (159)、`Embed.hs` (616)、`Embed/Prelude.hs` (348)、`Recipes.hs` (262) | `libemet.a` の C ABI 呼び出し、prelude 注入、レシピ検証と複製 | 存続する。`Embed.hs` の `Golem.Emet.Eval (Result)` 依存は切り離す |
| 再構成・移行する層（IR・ホスト・設定） | `IR.hs` (1,138)、`Gm.hs` (467)、`Prim.hs` (179)、`Host.hs` (106)、`Path.hs` (29) | Doc IR と CBOR 変換、組版フィルタ解決、同梱ホスト要求、パス正規化 | `IR.hs` と `Path.hs` は存続する。`Gm.hs`・`Prim.hs`・`Host.hs` は `EmbedValue` と `EmbedEntry` 向けに再構成し、旧 AST/評価器依存を外す |
| 削除対象（構文解析・型検査・評価） | `Generated.hs` (7,099)、`Check.hs` (2,053)、`Eval.hs` (904)、`Emet.hs` (667)、`Builtins.hs` (544)、`Syntax.hs` (367)、`Solve.hs` (365)、`Types.hs` (258)、`Parse.hs` (170)、`Core.hs` (101)、`Exhaust.hs` (97)、`Literal.hs` (84) | Haskell 側の peg-hs パーサ、型推論、効果検査、CEK 評価器、統合 API | `tett23/emet` へ完全移行後に削除する（計 12,709 行） |
| 削除対象（整形・Lint・LSP 補助） | `Rename.hs` (429)、`Ide.hs` (368)、`Lint.hs` (231)、`Fmt.hs` (171)、`Highlight.hs` (155)、`Outline.hs` (151) | Haskell 側フォーマッタ、lint、LSP の補完・ホバー・ハイライト・アウトライン | `tett23/emet` の `emet_ide_query_cbor` 等へ移行後に削除する（計 1,505 行） |
| テスト群 | `EmbedSpec.hs` (228)、`RecipesSpec.hs` (209)、`Main.hs` (213)、その他 17 ファイル (4,370) | FFI・レシピ検証と旧 Haskell 処理系の単体テスト | `EmbedSpec.hs` と `RecipesSpec.hs` を残し、旧処理系向け 17 ファイルは `tett23/emet` 検証への置換後に削除する |

### 他モジュールからの参照箇所

`modules/golem-emet` の外からは、通常組版の評価層（`golem-evaluate`）、統合テストとドライバ（`golem-driver`）、言語サーバー（`golem-lsp`）、CLI の REPL（`golem-cli`）、および Wasm ビルド設定（`cabal.project.wasm`）が `Golem.Emet.*` を参照している [P1]。

| 参照元モジュール・設定 | 参照箇所（`file:line`） | 主な利用シンボルと機能 | 切り替え先 |
| --- | --- | --- | --- |
| `golem-evaluate` | `modules/golem-evaluate/golem-evaluate.cabal:57`、`Evaluate.hs:72-73`、`Functions.hs:33`、`Bundled.hs:16-18`、`Lint.hs:15` | `loadProgram`、`callFunction`、`programExports`、`programRequirements`、`bookFilterOf`、`filterOf`、`functionNamespaces`、`runBundled*`、`lintProgram` | `Golem.Emet.Embed` ベースの新規ファサードと `libemet.a` の lint API |
| `golem-lsp` | `modules/golem-lsp/golem-lsp.cabal:34`、`Server.hs:46-48`、`Features.hs:63-70`、`FileRename.hs:19-21`、`Workspace.hs:41` | `loadProgram`、`parseModule`、`formatEmet`、`emetHighlights`、`emetCompletions`、`emetDefinition`、`emetHover`、`emetOutline`、`unusedPatternVariables`、`Rename` | `tett23/emet` の `emet_ide_query_cbor`、整形 API、診断 API |
| `golem-cli` | `modules/golem-cli/golem-cli.cabal:68`、`app/Repl.hs:16-18` | `evaluateExpression`、`loadProgram`、`parseModule`、`readEmet`、`emetCompletions` | `tett23/emet` のセッション評価と補完 API |
| `golem-driver`（テスト） | `modules/golem-driver/golem-driver.cabal:132`、`FunctionsSpec.hs:15`、`BookFiltersSpec.hs:22-23`、`SugarFiltersSpec.hs:18-20`、`KaomojiAaEmojiSpec.hs:21`、`CallsSpec.hs:20` | `loadProgram`、`callFunction`、`FunInfo`、`ModInfo`、`encodeBlocks`/`decodeBlocks` | `Golem.Emet.Embed` 経由の呼び出しと `IR.hs` |
| `cabal.project.wasm` | `cabal.project.wasm:19,66` | `modules/golem-emet` の Wasm ビルド設定 | `Embed` と `IR` を残す構成へ追従する |

## 通常組版への組み込みと削除のギャップ

通常組版（`golem build`）へ `tett23/emet` を組み込み、Haskell 側処理系を安全に削除するには、言語仕様、移行ツール、診断、および配布環境に関する七つのギャップを埋める必要がある。

| ギャップ項目 | 確認した事実 | 根拠 | 必要な対応 |
| --- | --- | --- | --- |
| `pub inline` と `pub block` | `tett23/emet` (`a5cea48`) は `pub inline` をエラー `E01013` として拒否する。Golem の通常組版では関数を `inline` / `block` 命令やフィルタとして区別して公開する | `tett23/emet/src/explain.rs:306`、`docs/adr/0659-embed-tett23-emet.md` | `Golem.Emet.Embed` で公開関数の接頭辞や戻り値型（`Inline` / `Block` リスト）から種別を判定する規約を設けるか、`tett23/emet` 側で修飾子または属性に対応する |
| 名前付き引数と既定値 | `tett23/emet` の構文定義には `default` キーワードと `FunEq` 側の `defaults` があるが、Golem 側の呼び出し規約（`EmbedArg`）と組版オプション引き渡しの接続が未実装である | `tett23/emet/src/syntax.rs:265,786`、`modules/golem-emet/src/Golem/Emet/Embed.hs` | Golem のコマンド呼び出し引数（位置引数と名前付き引数）を `EmbedArg` / `tett23/emet` の既定値解決へ写像する |
| `golem migrate` 規則 | 現在の `golem migrate`（`Golem.Cli.Migrate`）は `Golem.Fmt.Migrate` を用いて `.gm` 原稿のみを対象としており、`.emet` ファイルの構文移行規則を持たない | `modules/golem-cli/shared/Golem/Cli/Migrate.hs:3-8,31` | `tett23/emet` との非互換構文（古い演算子や prelude 呼び出し等）を書き換える `golem migrate` 規則を新設し、`.emet` を対象に含める |
| 診断コード体系 | Haskell 側 `Golem.Emet` は `E01105`、`E02103`、`E05104`、`E05109`、`E06130`〜`E06134`、および `G03003` を出力する。`tett23/emet` は独自の `E0xxxx` 体系（例: `E01001`）を持つ | `modules/golem-emet/src/Golem/Emet.hs:332-373,522-605`、`tett23/emet/src/diagnostic.rs:73-76` | 旧コードとの対応表と廃止 ADR を作成し、Golem 境界（`G03xxx` / `E0613x`）で `EmbedDiagnostic` を正規化する |
| 194 個の `.emet` 移行 | リポジトリ内には `extensions/`（22 個）、`examples/`（12 個）、`manual/examples/emet/` 等、計 194 個の `.emet` ファイルが存在する | `find . -name '*.emet'` による実測（194 件） | `tett23/emet` の `loadEntry` / 型検査で全 194 件を一括検証し、`golem migrate` で旧記法を更新する |
| `0557` Wasm プラグイン化 | `emet_compile_cbor` は `mimoid::CompileOptions` を使うが、Golem Wasm プラグイン ABI（`golem_abi_version` 等と `golem-doc.cddl` CBOR）を出力せず、型付き AST も返さない | `tett23/emet/src/ffi.rs:603`、`src/embed.rs:871`、`docs/adr/0557-compile-emet-to-wasm-plugins.md` | `tett23/emet` 側で Wasm ABI 生成または型付き AST エクスポートを実装するまで、通常組版への組み込みと並列して保留または段階分離する |
| Windows ネイティブ対応 | `tett23/emet` に `target_os = "windows"` の実装が不足しており、`EmbedSpec` と `RecipesSpec` は `golem-emet.cabal` と `test/Main.hs` で `!os(windows)` により除外されている | `modules/golem-emet/golem-emet.cabal`、`modules/golem-emet/test/Main.hs` | 通常組版の Windows サポートを維持するため、`Golem.Emet` 削除前に `tett23/emet` 側で Windows ビルドを通す必要がある |

## 段階的移行と削除計画

### 依存関係と移行フロー

通常組版から旧 Haskell 処理系を切り離し、最終的に削除するまでの依存関係と段階を以下に示す。

```mermaid
flowchart TD
  P0["Phase 0: tett23/emet 側前提解消\n(Windows 対応・公開種別・IDE/Lint ABI)"] --> P1["Phase 1: 移行支援と互換検証\n(golem migrate .emet 規則・194 ファイル検証・診断対応表)"]
  P1 --> P2["Phase 2: 通常組版への組み込み\n(golem-evaluate の Embed 化・bundled/フィルタ切り替え)"]
  P2 --> P3["Phase 3: 周辺ツール切り替え\n(golem-lsp の IDE/整形移行・golem-cli REPL 移行)"]
  P3 --> P4["Phase 4: Haskell 側処理系の削除\n(18 ソース 14,214 行と旧テスト 17 件削除・adr-guard/CI 更新)"]
  P0 -. "並行して進められる前提" .-> Wasm["ADR 0557: Wasm プラグイン出力"]
```

### Phase 別の作業内容と必要な後続 ADR

各 Phase は、破壊的変更や外部境界の変更ごとに個別の ADR を採択してから実装する。

| Phase | 主な作業内容 | 切り替え対象モジュール | 必要な後続 ADR（案） |
| --- | --- | --- | --- |
| Phase 0（前提解消） | `tett23/emet` の Windows ターゲット対応、公開関数種別（`inline` / `block` / `filter`）の判定規約確立、`scripts/fetch-emet.sh` のピン更新 | `scripts/fetch-emet.sh`、`Golem.Emet.Embed` | `tett23/emet` ピン更新と公開関数規約の ADR |
| Phase 1（移行支援と検証） | `golem migrate` への `.emet` 規則追加、既存 194 個の `.emet` ファイルの互換性修正、診断コード対応表の策定 | `Golem.Cli.Migrate`、`extensions/*.emet`、`examples/**/*.emet` | `.emet` 移行規則と旧診断コード廃止の ADR |
| Phase 2（通常組版の切り替え） | `golem-evaluate`（`Evaluate.hs`、`Functions.hs`、`Bundled.hs`）の呼び出し経路を `Golem.Emet.Embed` へ切り替え、`Embed.hs` から `Golem.Emet.Eval (Result)` 依存を除去、`golem-driver` の統合テストを全て `Embed` 経由へ移行 | `golem-evaluate`、`Golem.Emet.Embed`、`Golem.Emet.Gm`、`golem-driver/test/*` | 通常組版における `tett23/emet` 評価経路切り替え ADR（`docs/roadmap.md:65` の解消） |
| Phase 3（LSP・REPL・Lint 切り替え） | `golem-lsp`（補完・ホバー・定義ジャンプ・ハイライト・アウトライン・リネーム・整形）と `golem-cli` REPL、`golem-evaluate` の lint を `libemet.a` の API へ切り替え | `golem-lsp`、`golem-cli/app/Repl.hs`、`Golem.Evaluate.Lint` | LSP と REPL の `tett23/emet` 統合 ADR |
| Phase 4（Haskell 処理系の削除） | `Generated.hs`（7,099 行）を含む Haskell 側処理系 18 ファイル（14,214 行）と旧テスト 17 ファイル（4,370 行）を削除し、GHC #28001 回避用 `NumThreads 1` の見直しを行う | `modules/golem-emet/`、`golem-emet.cabal`、`scripts/ci/test-only-code-allow.tsv` | Haskell 製 Emet インタプリタ撤去 ADR |

### 削除時の性能と動作のリスクと緩和策

通常組版の評価経路を切り替える際は、Phase 2 完了時点で既存の `golem-driver` ゴールデンテスト（`BundledGoldenSpec`、`FunctionsSpec`、`BookFiltersSpec`、`SugarFiltersSpec`）および組版性能予算が維持されることを CI で検証する [P1]。
特に、Haskell 側 `Golem.Emet.Eval` に存在したステップ上限（`stepLimit`）と値の展開サイズ上限（[root ADR 0612](../adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)）は、`tett23/emet` 側の予算および燃料機構と `Embed.hs` 側のデコード上限の両方で等価に担保する必要がある。
また、Phase 2 から Phase 3 へ進む間は、`Golem.Emet.Embed` のみが `libemet.a` を呼び、旧処理系との二重実行や出力不一致が起きないよう、`golem-evaluate` の窓口を一本化した上で Phase 4 に進む。

## 再現と残る問い

本調査の行数集計と参照箇所の抽出は、`origin/main`（`6ba6ce1fd`）の作業ツリーで以下のコマンドを実行して再現できる。

```sh
find modules/golem-emet -type f \( -name '*.hs' -o -name '*.c' -o -name '*.h' -o -name '*.cabal' \) | sort | xargs wc -l
rg -n "^import .*Golem\.Emet" modules/ --glob "!modules/golem-emet/**"
find . -name '*.emet' -not -path './.git/*' -not -path './dist-newstyle/*' | sort | wc -l
```

残る問いとして、第一に `tett23/emet` が Windows ネイティブターゲットに対応できる時期と FFI の変更範囲が未確定である。
第二に、`Golem.Emet.Embed` 経由で組版を実行した際のメモリ使用量および `List.map` 等に対する評価速度が、Golem の性能予算を満たすかの実測が未実施である。
第三に、`docs/roadmap.md:65` に記された [root ADR 0611](../adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md) の組み込みコマンド移植を Phase 2 と同時に進めるか、Phase 4 完了後に回すかの優先順位付けが必要である。

## 参考文献

- [P1] Golem リポジトリ `origin/main`（`6ba6ce1fd`）: `modules/golem-emet/`、`modules/golem-evaluate/`、`modules/golem-lsp/`、`modules/golem-cli/app/Repl.hs`、`modules/golem-cli/shared/Golem/Cli/Migrate.hs`、`modules/golem-driver/test/`、`cabal.project.wasm`、`scripts/fetch-emet.sh`、`docs/roadmap.md`。
- [P2] Golem ADR 群: [root ADR 0557](../adr/0557-compile-emet-to-wasm-plugins.md)、[root ADR 0611](../adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)、[root ADR 0612](../adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)、[root ADR 0657](../adr/0657-migrate-notation-with-named-rules.md)、[root ADR 0659](../adr/0659-embed-tett23-emet.md)、[root ADR 0669](../adr/0669-emet-recipes.md)。
- [P3] `tett23/emet` リポジトリ（`scripts/fetch-emet.sh:20` でピン留めされた `a5cea48c4512cdc4ce19bc9b9af5bea9197f40e8`）: `src/explain.rs`、`src/ffi.rs`、`src/embed.rs`、`src/syntax.rs`、`src/diagnostic.rs`。
