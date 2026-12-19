# ADR 0753: `golem-lsp` で `tett23/emet` の型のインレイヒントを中継する

Status: accepted

## 文脈

[root ADR 0733](0733-switch-lsp-repl-and-lint-to-tett23-emet.md) は `golem-lsp` の `.emet` 向け LSP 機能（補完、ホバー、定義ジャンプ、ハイライト、アウトライン、リネーム、整形、lint）を `tett23/emet` の `emet_ide_query_cbor` 経由へ切り替えた。
しかし同 ADR の対象一覧にインレイヒント（`textDocument/inlayHint`）は含まれておらず、`golem-lsp` は初期化応答で `inlayHintProvider` を返していない。

一方で、`scripts/fetch-emet.sh:20` で固定している `tett23/emet`（`48482b64f2ff406094aed8393b93be2a6b5be5c6`）は、すでに `emet_ide_query_cbor` に `"inlay_hints"` 問い合わせを備えている。
そのため本 ADR は、`Golem.Emet.Embed` に `"inlay_hints"` の薄いラッパを追加し、`golem-lsp` が `.emet` 文書に対して `textDocument/inlayHint` を中継する契約を定める。

## 調査した事項

根拠はすべて `origin/main` の `4a6816ae6`、および `scripts/fetch-emet.sh:20` で固定した `tett23/emet` の `48482b64f2ff406094aed8393b93be2a6b5be5c6` である。

- 既存の `docs/adr/` 全体を `inlay` で検索した結果、一致する ADR は 0 件である。
- 固定版 `tett23/emet` の `src/ffi.rs:958-963` は `emet_ide_query_cbor` の `kind: "inlay_hints"` を受け付け、`line`、`character`、`end_line`、`end_character`（`range_end`、`src/ffi.rs:1672-1682`）で指定された範囲の `inlay_hints_at` 結果を配列で返す。
- 同じ `src/ffi.rs:1684-1700` の `inlay_hint_to_json` は、各ヒントを必須フィールド `line`、`character`、`label` および任意フィールド `tooltip` を持つオブジェクトとして符号化する。
- `modules/golem-emet/src/Golem/Emet/Embed.hs:38-46` および `1772-1855` には `ideSemanticTokens`、`ideDocumentSymbols`、`ideHover`、`ideDefinition`、`ideTypeDefinition`、`ideReferences`、`ideCompletions`、`ideRename`、`ideImports` のラッパがあるが、`ideInlayHints` は無い。
- `modules/golem-lsp/src/Golem/Lsp/Server.hs` には `SMethod_TextDocumentInlayHint` のハンドラが無く、`rewriteInitializeResponseForMove`（`Server.hs:140-151`）も `inlayHintProvider` を付与しない。
- `modules/golem-lsp/golem-lsp.cabal:45-46` の依存範囲は `lsp >=2.7 && <2.9`、`lsp-types >=2.3 && <2.5` である。
- なお、`tett23/emet` の `inlay_hints_at` が返す `line` と `character` の文字単位（UTF-16 か Unicode スカラー値か）は `src/ffi.rs` の該当箇所だけでは未確認であり、実装時に `src/embed.rs` と `inlay_hints_at` の定義で確かめる。

## 実装すること

### `Golem.Emet.Embed` への `ideInlayHints` の追加

`modules/golem-emet/src/Golem/Emet/Embed.hs` に、`runIdeQuery` を用いて `kind: "inlay_hints"` を呼ぶ公開関数 `ideInlayHints` と戻り値型 `EmbedIdeInlayHint` を追加する。
この関数は対象ファイル集合、対象ファイルパス、開始の `(line, character)` と終了の `(endLine, endCharacter)` を受け取り、ヒント配列を返す。

`prepareUserFile` により末尾へ注入した prelude 行に由来する位置がもし含まれる場合は、利用者の元ファイルの最終行および最終列の範囲外にあるヒントを結果から除外する。
これにより、利用者が書いていない注入行にインレイヒントが現れないことを保証する。

### `golem-lsp` の `textDocument/inlayHint` ハンドラと能力通知

`modules/golem-lsp/src/Golem/Lsp/Server.hs` に `textDocument/inlayHint` のリクエストハンドラを登録する。
`lsp` ライブラリが登録済みハンドラから `capabilities.inlayHintProvider` を自動で宣言するかを実装時に確認し、宣言されない場合のみ `rewriteInitializeResponseForMove` で補う。

ハンドラの振る舞いは次のとおりとする。

1. 要求の URI を既存 `route` でプロジェクトへ振り分け、`.emet` 以外のファイル（`.gm`、`style.toml`、`manifest.toml` など）と未登録の文書では空配列 `[]` を返す。
2. `.emet` ファイルでは、開いている仮想ファイル（`getVirtualFile`）の本文を優先してプロジェクトの `.emet` ファイル集合を組み立て、要求範囲をネゴシエーション済みの `positionEncoding` から `tett23/emet` が期待する `(line, character)` へ変換して `ideInlayHints` を呼ぶ。
3. 返却された各ヒントの `(line, character)` を `positionEncoding` へ変換し、`label` を `InlayHint` のラベルに、`kind` を型ヒント（`InlayHintKind_Type`）に、`tooltip` があればそのままツールチップに設定する。
4. `ideInlayHints` がエラーを返した場合や、ファイルに構文エラー等でヒントを得られない場合は、サーバーを落とさず空配列 `[]` を返す。

### `docs/specifications.md` の更新

実装時に `docs/specifications.md` の LSP 節へ、`.emet` 文書での `textDocument/inlayHint` 対応、非 `.emet` 文書での空配列応答、および prelude 注入行を除外する規則を追記する。

## 実装しないこと

- Golem 側または `golem-lsp` 側で独自の型推論やインレイヒントを生成すること。
- `.gm`、`style.toml`、`manifest.toml` に対するインレイヒントの生成。
- `inlayHint/resolve` および `workspace/inlayHint/refresh` の追加（必要になった時点で別 ADR で決める）。
- `tett23/emet` のヒント内容そのものの変更や、`paddingLeft`、`paddingRight`、`textEdits` の独自付与。

## 型とデータ構造

`modules/golem-emet/src/Golem/Emet/Embed.hs` に次の型と関数を追加する。

```haskell
data EmbedIdeInlayHint = EmbedIdeInlayHint
  { eiihLine :: !Int,
    eiihCharacter :: !Int,
    eiihLabel :: !Text,
    eiihTooltip :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

ideInlayHints ::
  Map FilePath Text ->
  FilePath ->
  Int ->
  Int ->
  Int ->
  Int ->
  IO (Either EmbedError [EmbedIdeInlayHint])
```

`eiihLine` と `eiihCharacter` は 0 始まりの行と列である。
`runIdeQuery` が受け取る CBOR リクエストには `kind: "inlay_hints"`、`file`、`line`、`character`、`end_line`、`end_character` を設定する。

## 不変条件

- `I1`: `golem-lsp` の `initialize` 応答は、`capabilities.inlayHintProvider` に `true` または対応オブジェクトを含む。
- `I2`: `.emet` 文書への `textDocument/inlayHint` は、要求範囲内で `tett23/emet` が返したヒントと一対一に対応する `InlayHint` 配列を返し、注入した prelude 行の範囲外のヒントを含めない。
- `I3`: `.gm`、`style.toml`、`manifest.toml`、および未登録 URI への `textDocument/inlayHint` は空配列 `[]` を返す。
- `I4`: `ideInlayHints` の失敗時および構文エラーを含む `.emet` 文書でも、`textDocument/inlayHint` はエラー応答ではなく空配列 `[]` を返し、以降の LSP 要求を正常に処理する。
- `I5`: 非 ASCII 文字（日本語コメントや文字列など）を同じ行に含む `.emet` 文書でも、ネゴシエーションした `positionEncoding`（UTF-8 または UTF-16）に合わせてヒントの列位置がずれない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `initialize` 要求 | `capabilities.inlayHintProvider` が有効値である | I1 |
| 局所束縛を含む `.emet` の全体範囲への `textDocument/inlayHint` | 推論型のヒントが元ファイルの行と列に返り、prelude 行のヒントを含まない | I2 |
| 空の `.emet` ファイルへの `textDocument/inlayHint` | 空配列 `[]` | I2 |
| 要求範囲が 0 行目だけの `.emet` ファイル | 1 行目以降のヒントを含めない | I2 |
| `.gm` / `style.toml` / `manifest.toml` / 未登録 URI | 空配列 `[]` | I3 |
| 構文エラーを含む `.emet` ファイル | 空配列 `[]`（クラッシュしない） | I4 |
| 日本語文字列と同じ行に束縛がある `.emet`（UTF-16 / UTF-8） | 各エンコーディングでの期待列と一致 | I5 |

## 受けいれ条件

- `A1`: `golem-lsp` の `initialize` 応答に `inlayHintProvider` が現れ、`.emet` の開いている未保存内容に対しても `textDocument/inlayHint` が型ヒントを返す。
- `A2`: 非 `.emet` 文書およびエラー入力に対して空配列 `[]` を返し、サーバーが継続稼働する。
- `A3`: `docs/specifications.md` の LSP 節が更新されている。

## テスト設計

- `modules/golem-emet/test/` に `root_adr0753_i2_ide_inlay_hints_filters_prelude` を追加し、局所束縛を持つ `.emet` でヒントが返り、空ファイルでは空配列となり、注入された prelude 行にヒントが出ないことを確かめる。
- `modules/golem-lsp/test/` に `root_adr0753_i1_i2_i3_lsp_inlay_hint_relay` を追加し、`initialize` 応答の `inlayHintProvider`、`.emet` への `textDocument/inlayHint`（範囲絞り込みと未保存編集の反映）、および `.gm`/`style.toml`/構文エラー入力での空配列応答を確かめる。
- `modules/golem-lsp/test/` に `root_adr0753_i5_lsp_inlay_hint_encoding` を追加し、日本語を含む行で UTF-8 と UTF-16 の双方の列位置変換を確かめる。

## トレードオフ

`tett23/emet` 側の `inlay_hints` をそのまま中継するため、ヒントの粒度や表示形式の調整は `tett23/emet` に委ねられる。
その代わりに Golem 側へ型推論ロジックを複製せずに済み、通常組版やホバーと型情報が一致する。

なお、`inlayHint/resolve` や `workspace/inlayHint/refresh` を初期範囲から外したことで、他ファイル編集後の再取得はクライアント側の再要求（`didChange`/`didSave` 後）に依存する。
`tett23/emet` がすでに `inlay_hints` クエリを持つため、本 ADR は `fetch-emet.sh` のピン更新を必要としない。

## 参考文献

- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す](0659-embed-tett23-emet.md)
- [root ADR 0733: golem-lsp、REPL、および Lint を tett23/emet の API へ切り替える](0733-switch-lsp-repl-and-lint-to-tett23-emet.md)
- [tett23/emet `src/ffi.rs` (`48482b6`)](https://github.com/tett23/emet/blob/48482b64f2ff406094aed8393b93be2a6b5be5c6/src/ffi.rs#L958-L963)
- [tett23/emet `src/ffi.rs` `inlay_hint_to_json` (`48482b6`)](https://github.com/tett23/emet/blob/48482b64f2ff406094aed8393b93be2a6b5be5c6/src/ffi.rs#L1684-L1700)
