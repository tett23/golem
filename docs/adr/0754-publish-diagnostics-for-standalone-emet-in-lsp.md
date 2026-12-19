# ADR 0754: `manifest.toml` がない環境でも単独 `.emet` の diagnostics を `publishDiagnostics` で返す

Status: proposed

## 文脈

[root ADR 0733](0733-switch-lsp-repl-and-lint-to-tett23-emet.md) は `golem-lsp` の `.emet` 向け LSP 機能（補完、ホバー、定義ジャンプ、ハイライト、アウトライン、リネーム、整形、lint）を `tett23/emet` の API へ切り替えた。
また [root ADR 0595](0595-serve-multiple-projects-in-one-lsp-process.md) は、`manifest.toml` を持たないディレクトリ内の `.gm` と `.emet` を `Standalone` 所有者として扱う枠組みを導入した。

しかし現在の `golem-lsp` は、プロジェクトに属さない単独の `.emet` ファイルに対して `textDocument/publishDiagnostics` を送らない。
さらに、シングルルート接続で `manifest.toml` が存在しない空ディレクトリに `.emet` を開くと、`manifest.toml` 宛に `G03016`（`manifest.toml がありません`）だけが送られる。
このため、`tett23/aleph ADR 0316` の Emet REPL のように `manifest.toml` を置かない一時ディレクトリで `golem lsp` を使うクライアントは、入力中の `.emet` に対するインライン diagnostics を受け取れない。

そのため本 ADR は、`golem-lsp` がプロジェクト外の単独 `.emet` ファイルを `ideLint` で検査し、`textDocument/publishDiagnostics` で返す仕組みと、単独 `.emet` のみを開くシングルルートセッションで `G03016` を抑止する条件を定める。
あわせて、`tett23/aleph ADR 0316` で報告された `didChange` 後の一時的な束縛名の残存の観測について、現コードで確かめられた事実と未確認の範囲を記録する。

## 調査した事項

根拠はすべて `origin/main` の `4a6816ae6223e3be0a9c4aa41915f8e84e6c03e9`、`scripts/fetch-emet.sh:20` で固定した `tett23/emet` の `48482b64f2ff406094aed8393b93be2a6b5be5c6`、および `tett23/aleph` の提案中 ADR（`aleph/.worktrees/proposal-adr-0316/docs/adr/0316-add-lsp-and-completion-to-emet-repl.md`）である。

- 既存の `docs/adr/` 全体を `publishDiagnostics`、`refreshLoose`、`G03016`、`temporary`、`standalone` で検索したが、単独 `.emet` の `publishDiagnostics` 配信を定めた ADR は存在しなかった。
- `modules/golem-project/src/Golem/Project.hs:124` は、`manifest.toml` が存在しないときに `ProjectFailure [diagnostic "G03016" Error (mkSpan mfid 0 0) "manifest.toml がありません"] Map.empty` を返す。
- `modules/golem-lsp/src/Golem/Lsp/Workspace.hs:151-166` の `fullEvaluate` は、`evaluateProjectWith` が `Left f` を返したときに `wsEvaluated = Nothing`、`wsProjectErrors = pfDiagnostics f`、`wsProjectSources = pfSources f` を設定してから `refreshLoose` を呼ぶ。
- `modules/golem-lsp/src/Golem/Lsp/Workspace.hs:266-268` の `refreshLoose` は、`wsOverlay ws` から `takeExtension p == ".gm"` だけを取り出し、`.emet` ファイルを無視する。
  なお、同ファイルのコメント（262-264 行）は [root ADR 0169](0169-lsp-completion-in-style-and-preflight-toml.md) を引いて `.gm` 以外の拡張子を Golem 原稿として解析しない方針を示している。
- `modules/golem-lsp/src/Golem/Lsp/Workspace.hs:384-417` の `diagnosticsFor` は、`wsEvaluated ws` が `Nothing` のとき（394-399 行）、`wsProjectSources` に含まれない `FileId` を指す `wsProjectErrors`（`G03016` を含む）をすべて `"manifest.toml"` へ割り当てる。
- 同じ `diagnosticsFor` の `Just e` の分岐（400-417 行）が呼ぶ `lintEvaluated`（`modules/golem-evaluate/src/Golem/Evaluate/Lint.hs:74-75`）は `lintGm` のみであり、`ideLint` を呼ばない。
  `ideLint` を呼んでいるのは CLI 向けの `lintProject`（`Lint.hs:44`）だけである。
- `modules/golem-lsp/src/Golem/Lsp/Server.hs:1010-1037` の `publishAll` と `answersFor` において、シングルルート接続（`pjOwner proj == Nothing`、1030 行）は `diagnosticsFor ws` の全キーを公開する。
  一方、マルチルート接続の `P.Standalone d`（`modules/golem-lsp/src/Golem/Lsp/Projects.hs:40-41,121`、`Server.hs:1031`）は `p == makeRelative (pjRoot proj) d` のみ公開するため、`manifest.toml` の `G03016` は送られないが、`.emet` 側の diagnostics 自体が `diagnosticsFor` に無い。
- `modules/golem-emet/src/Golem/Emet/Embed.hs:1658-1708` の `runIdeQuery` は、呼び出しごとに `c_engineNew` で新しい `EmetEngine` を確保し、終了時に `c_engineFree` で解放する。
- `modules/golem-emet/src/Golem/Emet/Embed.hs:1749-1770` の `ideLint` は `kind: "lint"` を呼び、`isUserVirtualFile`（1710-1711 行）でユーザー仮想ファイルだけを残し、`emet/` 接頭辞が無いコードへ `"emet/"` を付け、`relocateDiagnostic`（375-383 行）で注入した prelude 行の diagnostics を元ファイル末尾へ写像する。
- `tett23/emet`（`48482b6`）の `src/ffi.rs:895-898` は `"lint"` 問い合わせを `src/embed.rs:1589-1598` の `lint_project` へ中継し、各 diagnostic の重大度は `src/ffi.rs:1328-1331` で `format!("{:?}", d.severity())` として符号化される。
- `modules/golem-emet/src/Golem/Emet/Gm.hs:479-499` の `embedDiagToGolem` は、`Map FilePath (FileId, LineIndex)` を受け取って `EmbedDiagnostic` を `Diagnostic` へ変換し、`Notice`、`Warning`、それ以外の `Error` の 3 段階で重大度を写像する。
- `modules/golem-lsp/test/` 配下に `G03016` を期待する既存テストは 0 件であった。

続いて、`tett23/aleph ADR 0316` の 38 行で報告された「`didOpen` で `_repl_probe = ma` を送った後に `didChange` で裸の式 `doub` へ書き換えても補完に `_repl_probe` が残る」観測について、関連経路を静的読解で確認した。

- `modules/golem-lsp/src/Golem/Lsp/Server.hs:380-389,842-857` では、`didOpen`（シングルルート時）と `didChange` が `changedIn` を通して `debounceMicros = 100000`（`Server.hs:78-79`）待機した後に `flushChanges` を実行し、`getVirtualFile` の本文を `updateFile` へ渡す。
- `modules/golem-lsp/src/Golem/Lsp/Workspace.hs:279-307` の `updateFile` は `Map.insert path text (wsOverlay ws0)` で `wsOverlay` を上書きし（283 行）、`wsEvaluated` が `Nothing` なら `fullEvaluate ws`（307 行）を、`Just _` でプロジェクト外のファイルなら `refreshLoose ws`（306 行）を実行する。
- `modules/golem-lsp/src/Golem/Lsp/Features.hs:467-471` の `emetProjectFiles` は `Map.union overlay base` であり、`wsOverlay` の `.emet` を `wsLastFunctions`（`Workspace.hs:188-189`、`Features.hs:1513-1514`）より優先する。
- `tett23/emet`（`48482b6`）の `src/embed.rs:1600-1606,1711-1720` の `completions_at` は、呼び出しごとに `LspServer::with_memory_provider` を生成する。

したがって、`origin/main` の `4a6816ae6` と固定版 `tett23/emet` の `48482b6` の静的読解だけでは、`golem 0.1.0-rc4` の実機観測で `_repl_probe` が残った原因は未確認である。
実装時には、この手順をそのまま再現するテストを加えて現在のコード上で再発有無を確認する。

## 実装すること

### 1. `Workspace` への単独 `.emet` diagnostics の追加

`modules/golem-lsp/src/Golem/Lsp/Workspace.hs` の `Workspace` 型に、単独 `.emet` ファイルごとの diagnostics を保持するフィールド `wsLooseEmetDiags :: !(Map FilePath [Diagnostic])` を追加する。
`diagnosticsFor :: Workspace -> Map FilePath [Diagnostic]` の純粋なシグネチャを維持することで、既存の単体テストや呼び出し側との互換性を保つ。

単独 `.emet` ファイルの集合は、`wsOverlay ws` のキーのうち `isEmet p` が真であり、かつプロジェクトが読み込んだ `.emet` の集合（`wsEvaluated ws >>= evFunctions` の `epFileIds` のキー集合）に含まれないパスとする。
これらの各パス `p` と本文 `t` について、`refreshLooseEmet :: Workspace -> IO Workspace` が `ideLint (Map.singleton p t)` を実行し、結果を `wsLooseEmetDiags` へ格納する。
`Map.singleton p t` でファイルごとに独立して検査することで、互いに無関係な一時 `.emet` バッファ同士が diagnostics を汚染しないようにする。

`ideLint` の戻り値は次の規則で `Diagnostic` へ変換する。

- `Right eds` の場合は、`ideLint` 側で `isUserVirtualFile` フィルタと `relocateDiagnostic` 適用が済んでいるため、そのまま `embedDiagToGolem (Map.singleton p (FileId 0, mkLineIndex t)) p` で変換し、`sortDiagnostics` で整列する（`embedDiagToGolem` の既存規則により `emet/E02109`、`emet/E04100`、`emet/E04101`、`emet/E04102` は `emet/` 接頭辞が外れ、他のコードは `emet/` 付きで残る）。
- `Left (EmbedCallFailed _ eds)` で `eds` が空でない場合は、`isUserVirtualFile (T.unpack (edFile d))` を満たす diagnostic に `relocateDiagnostic t` を適用してから、同じ `embedDiagToGolem` で変換し、`sortDiagnostics` で整列する。
- その他の `Left _` の場合は、サーバーを落とさず空配列 `[]` を格納する。

`refreshLooseEmet` は `fullEvaluate` の末尾で呼ぶ。
また、`updateFile`（`Workspace.hs:279-307`）において、`wsEvaluated` が `Just _` で編集対象がプロジェクトの `.gm` でも `@table` ファイルでもプロジェクト内 `.emet` でもない単独 `.emet` の場合は、`fullEvaluate` を走らせずに `refreshLooseEmet` だけを実行する。
これにより、プロジェクトが開かれている状態で一時 `.emet` を編集しても不要な全体再評価を避けられる。

`closeFile`（`Workspace.hs:309-310`）は `wsOverlay` から対象パスを削除した後に `fullEvaluate` を呼ぶため、`refreshLooseEmet` が当該パスを `wsLooseEmetDiags` から取り除く。
その結果、`publishAll`（`Server.hs:1020-1025`）の `cleared` 差分計算が、閉じた単独 `.emet` へ空配列 `[]` の `publishDiagnostics` を自動的に送る。

なお、`wsLines` は `rebuildLines`（`Workspace.hs:192-199`）および `updateFile`（`Workspace.hs:284`）で `wsOverlay` の本文から `LineIndex` を構築しているため、`publishAll` の `toDiagnostic enc (lineIndexOf ws p) locate` は単独 `.emet` の位置をネゴシエーション済みのエンコーディング（UTF-8 または UTF-16）でそのまま変換する。

### 2. `diagnosticsFor` の統合と `G03016` 抑止条件

`diagnosticsFor`（`Workspace.hs:384-417`）の返り値に `wsLooseEmetDiags ws` を `Map.unionWith (<>)` で統合する。
これにより、単独 `.emet` が `wsEvaluated == Nothing`（`manifest.toml` 不在）の状態でも `wsEvaluated == Just _` の状態でも、同一の経路で diagnostics が公開される。

さらに、`wsEvaluated ws` が `Nothing` の分岐（`Workspace.hs:394-399`）では、次の 3 条件をすべて満たすときに `"manifest.toml"` 宛の `G03016` を `projectDiags` から除外する。

1. `wsProjectErrors ws` が空でなく、すべての diagnostic のコードが `DiagnosticCode "G03016"` である。
2. `wsOverlay ws` が空でない。
3. `wsOverlay ws` のすべてのキーが `isEmet` を満たす（`manifest.toml` や `style.toml` や `.gm` を含まない）。

条件を満たすとき、`projectDiags` は `Map.empty` を返す。
その結果、直前に `"manifest.toml"` へ `G03016` が送られていた場合でも、`publishAll` の `cleared` 計算によって `"manifest.toml"` 宛に空配列 `[]` が送られて diagnostic が取り下げられる。
一方、`manifest.toml` が壊れている場合（`G03016` 以外のコードを含む）、または `.gm` ファイルや `manifest.toml` が開かれている場合は、従来のとおり `"manifest.toml"` 宛の diagnostics を維持する。

### 3. `docs/specifications.md` の更新

実装時に `docs/specifications.md` の LSP 節へ、単独 `.emet` の `publishDiagnostics` 配信、`ideLint` による独立検査、および単独 `.emet` のみを開く `manifest.toml` 不在時の `G03016` 抑止条件を追記する。

## 実装しないこと

- 単独 `.emet` 同士の `import` 関係を追跡する複数ファイル diagnostics グラフの構築（`Map.singleton p t` の単一ファイル検査に限定する）。
- プロジェクトに読み込まれた `.emet` ファイルの `diagnosticsFor` 経路の変更（`wsLooseEmetDiags` の対象から除外する）。
- 非 `.emet` かつ非 `.gm` ファイル（`style.toml`、`manifest.toml` など）を `refreshLoose` の対象にすること（[root ADR 0169](0169-lsp-completion-in-style-and-preflight-toml.md) を維持する）。
- `tett23/emet` 側の `lint_project` や `completions_at` の仕様変更、および `scripts/fetch-emet.sh` のピン更新。
- 初期化直後（最初の `didOpen` 到達前）にシングルルート接続が送る `G03016` の完全抑止（`initialize` 時点ではクライアントが開くファイル種別を判別できないため）。

## 型とデータ構造

`modules/golem-lsp/src/Golem/Lsp/Workspace.hs` の `Workspace` に次のフィールドを追加し、更新用の内部関数 `refreshLooseEmet` を置く。

```haskell
data Workspace = Workspace
  { -- 既存フィールドはそのまま維持する
    wsLooseEmetDiags :: !(Map FilePath [Diagnostic])
  }

refreshLooseEmet :: Workspace -> IO Workspace
```

単独 `.emet` かどうかを判定する述語と、`G03016` 抑止を判定する述語は次の形とする。

```haskell
standaloneEmetPaths :: Workspace -> Map FilePath Text
standaloneEmetPaths ws =
  let inProject = maybe Set.empty (Map.keysSet . epFileIds) (wsEvaluated ws >>= evFunctions)
   in Map.filterWithKey (\p _ -> isEmet p && not (p `Set.member` inProject)) (wsOverlay ws)

suppressMissingManifest :: Workspace -> Bool
suppressMissingManifest ws =
  let codes = [c | d <- wsProjectErrors ws, let DiagnosticCode c = diagCode d]
   in not (null codes)
        && all (== "G03016") codes
        && not (Map.null (wsOverlay ws))
        && all isEmet (Map.keys (wsOverlay ws))
```

## 不変条件

- `I1`: `manifest.toml` が存在しないディレクトリで単独 `.emet` を `didOpen` または `didChange` すると、`diagnosticsFor` と `publishDiagnostics` はその `.emet` URI に対して、最新の `wsOverlay` 本文を `ideLint` で検査して得たユーザーファイル由来の diagnostics（prelude 行の diagnostics は元ファイル末尾へ写像済み、誤りがなければ空配列 `[]`）を返す。
- `I2`: `wsEvaluated` が `Nothing` で `wsProjectErrors` が `G03016` のみから成り、`wsOverlay` が空でなく `.emet` ファイルだけを含むとき、`diagnosticsFor` は `"manifest.toml"` 宛の `G03016` を含まず、`publishAll` は既出の `G03016` を空配列 `[]` で取り下げる。
- `I3`: `wsProjectErrors` が `G03016` 以外の diagnostic のコードを含むとき、または `wsOverlay` に `manifest.toml` や `.gm` ファイルが含まれるとき、`diagnosticsFor` は `projectDiags` の `"manifest.toml"` 宛 diagnostics を抑止しない。
- `I4`: 単独 `.emet` を `didClose` すると、`wsLooseEmetDiags` からそのパスが除去され、`publishDiagnostics` は空配列 `[]` を送って diagnostics を取り下げる。
- `I5`: 単独 `.emet` の `ideLint` が `EmbedError` を返した場合、または空の `.emet` ファイルを開いた場合でも、`golem-lsp` はクラッシュせずに後続要求を処理し、`wsLastFunctions` を変更しない。
- `I6`: すでにプロジェクトの `epFileIds` に含まれる `.emet` ファイル、および `.gm` や `.toml` など非 `.emet` ファイルは `wsLooseEmetDiags` に含まれない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `manifest.toml` なしの空ディレクトリで構文誤りまたは型誤りを含む `session.emet` を `didOpen` | `session.emet` に `emet/` 系の diagnostics が返り、`manifest.toml` の `G03016` は返らない | I1, I2 |
| 同じセッションで `session.emet` を正常なコードへ `didChange` | `session.emet` の diagnostics が空配列 `[]` に更新される | I1 |
| 正常な単独 `.emet` を 2 つ同時に開き、片方だけに誤りを残す | 誤りのあるファイルだけに diagnostics が返り、正常なファイルは空配列 `[]` | I1 |
| 空の `session.emet` を `didOpen` | diagnostics は空配列 `[]`、`G03016` は返らずサーバーは継続稼働する | I1, I2, I5 |
| `manifest.toml` なしで `loose.gm` と `session.emet` を同時に開く | `manifest.toml` の `G03016` は抑止されない | I3 |
| 構文が壊れた `manifest.toml` があるディレクトリで `session.emet` を開く | `manifest.toml` のエラー diagnostics は抑止されない | I3 |
| `session.emet` を `didClose` | `wsLooseEmetDiags` から `session.emet` が消え、`publishDiagnostics` で `[]` が送られる | I4 |
| `manifest.toml` ありのプロジェクト内で `epFileIds` に含まれる `fn/book.emet` を編集 | `wsLooseEmetDiags` に `fn/book.emet` が入らない | I6 |
| `ideLint` が失敗する入力または不正な UTF-8 境界を含む操作 | サーバーはクラッシュせず `[]` を返し、`wsLastFunctions` は不変 | I5 |

## 受けいれ条件

- `A1`: `manifest.toml` のないディレクトリに対する `golem-lsp` テストで、単独 `.emet` の `didOpen`、`didChange`、`didClose` に応じて `publishDiagnostics` が配信および消去され、`G03016` が残らない。
- `A2`: プロジェクト内の既存 `.emet`、`loose.gm`、`manifest.toml` 構文エラーの diagnostics 回帰が発生しない。
- `A3`: `didOpen` で `_repl_probe = ma` を送った後に `didChange` で裸の式 `doub` へ書き換えたときの補完と diagnostics を自動テストで検証し、古い `_repl_probe` が残る場合は原因と修正を別課題として切り出す。
- `A4`: `docs/specifications.md` の LSP 節が更新されている。

## テスト設計

- `modules/golem-lsp/test/` に `root_adr0754_i1_i2_i4_standalone_emet_diagnostics` を追加し、`manifest.toml` が無い一時ディレクトリで `openWorkspace`、`updateFile`（構文誤りまたは型誤りあり、正常へ修正、空本文）、`closeFile` を順に実行して `diagnosticsFor` の結果（`session.emet` の diagnostics 出現と消去、`"manifest.toml"` の `G03016` 非出現）を確かめる。
- `modules/golem-lsp/test/` に `root_adr0754_i3_i6_manifest_and_project_emet_boundaries` を追加し、`.gm` と `.emet` の混在時や `manifest.toml` 構文エラー時に `G03016` やプロジェクトエラーが抑止されないこと、および `epFileIds` 内の `.emet` が `wsLooseEmetDiags` に入らないことを確かめる。
- `modules/golem-lsp/test/` に `root_adr0754_i5_standalone_emet_does_not_pollute_last_functions` を追加し、空ファイルと壊れた `.emet` を連続で更新しても `wsLastFunctions` が変化せず後続処理が継続することを確かめる。
- `modules/golem-lsp/test/` に `root_adr0754_a1_lsp_publish_diagnostics_standalone_emet`（LSP プロトコル結合テスト）を追加し、`manifest.toml` なしのシングルルート接続で `didOpen`、`didChange`、`didClose` に対応する `textDocument/publishDiagnostics` 通知が正しい URI で届き、`G03016` が消去されることを確かめる。
- `modules/golem-lsp/test/` に `root_adr0754_a3_did_change_no_stale_repl_probe` を追加し、`didOpen` で `_repl_probe = ma` を送った後に `didChange` で裸の式 `doub` へ書き換え、デバウンス待機後の補完候補と diagnostics に `_repl_probe` が残らないかを確かめる。

## トレードオフ

ファイルごとに `ideLint (Map.singleton p t)` を呼ぶ構成は、`runIdeQuery` が毎回 `EmetEngine` を生成および解放するため、単独 `.emet` を多数同時に開くワークロードではオーバーヘッドが増える。
しかし、`tett23/aleph ADR 0316` の REPL セッションのように単独ファイルを 1 つ扱う用途では 1 回の `updateFile` ごとに 1 回の呼び出しで済み、ファイル間の diagnostics 干渉や状態キャッシュ汚染を防げる利点が大きい。

また、シングルルート接続で `initialized` が処理された直後から最初の `.emet` の `didOpen` が届くまでの間、および最後の `.emet` が `didClose` された直後は、`wsOverlay` が空であるため `suppressMissingManifest` が偽となり `G03016` が送られる可能性がある。
ただし、最初の `didOpen` 到達時に `publishAll` が `"manifest.toml"` 宛に `[]` を送って取り下げるため定常状態では残らず、最初から `G03016` を避けたいクライアントはマルチルート（`workspaceFolders`）接続を使うか、対象 URI でフィルタする既存方針（`tett23/aleph ADR 0316`）と併用できる。

## 参考文献

- [root ADR 0169: LSP で style.toml と preflight.toml のキーと値を補完する](0169-lsp-completion-in-style-and-preflight-toml.md)
- [root ADR 0595: 一つの Golem LSP プロセスで複数のプロジェクトを扱う](0595-serve-multiple-projects-in-one-lsp-process.md)
- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す](0659-embed-tett23-emet.md)
- [root ADR 0733: golem-lsp、REPL、および Lint を tett23/emet の API へ切り替える](0733-switch-lsp-repl-and-lint-to-tett23-emet.md)
- [tett23/emet `src/ffi.rs` (`48482b6`)](https://github.com/tett23/emet/blob/48482b64f2ff406094aed8393b93be2a6b5be5c6/src/ffi.rs#L895-L898)
- [tett23/emet `src/embed.rs` `lint_project` (`48482b6`)](https://github.com/tett23/emet/blob/48482b64f2ff406094aed8393b93be2a6b5be5c6/src/embed.rs#L1589-L1598)
- `tett23/aleph ADR 0316`: `aleph/.worktrees/proposal-adr-0316/docs/adr/0316-add-lsp-and-completion-to-emet-repl.md`
