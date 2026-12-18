# ADR 0736: `regex-matches-v1` と `anchor-v1` を CLI サブコマンドとして公開する

Status: proposed

## 文脈

[root ADR 0661](0661-regex-style-boxes.md)（および補足の [root ADR 0710](0710-details-of-regex-style-boxes.md)）が定めた `regex-matches-v1` と、[root ADR 0663](0663-layout-source-map.md)（および補足の [root ADR 0708](0708-runs-outside-columns-and-copies-in-the-source-map.md)）が定めた `anchor-v1` は、現在 Haskell のライブラリ関数としてのみ公開されている。
一方、Aleph は Rust 側から `golem` CLI と `golem lsp` を子プロセスとして起動し、標準入出力の JSON で Golem と連携する設計である（[Aleph ADR 0244](https://github.com/tett23/aleph/blob/main/docs/adr/0244-regex-style-inspector.md)、[Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md)）。

そのため、CLI から `regex-matches-v1` と `anchor-v1` を呼び出せない状態では、Aleph の正規表現スタイル検査（[Aleph ADR 0244](https://github.com/tett23/aleph/blob/main/docs/adr/0244-regex-style-inspector.md)）と赤字チケットの CST アンカー機能（[Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md)）を実装できない。
メンテナーの指示を受け、`golem` CLI に `aleph` サブコマンドを設け、その配下に `regex-matches` と `anchor` の 2 つのサブコマンドを追加して両 API を JSON として公開する。

## 調査した事項

- `modules/golem-driver/src/Golem/Driver/RegexMatches.hs` は 34〜66 行目で `RegexMatches`、`MatchCandidate`、`MatchSpan` を定義し、72〜79 行目で `regexMatchesV1 :: [(Text, ByteString)] -> Evaluated -> RegexMatches` を公開している（フィールドは `rmInputSha256`、`rmDiagnostics`、`rmCandidates` で、各候補は `mcRule`、`mcParagraph`、`mcSpans`、`mcStyled`、`mcBoxed`、`mcWidthEm`、`mcReason`、`mcConflict` を持つ）。しかし `golem-cli` からは呼ばれておらず、`scripts/ci/test-only-code-allow.tsv` の 20 行目に [root ADR 0661](0661-regex-style-boxes.md) を根拠として登録されている（[root ADR 0710](0710-details-of-regex-style-boxes.md) の決定による）。
- `modules/golem-parser/src/Golem/Parser/Anchor.hs` は 26〜32 行目で `Anchor`（`anchorSha256`、`anchorPath`、`anchorStart`、`anchorEnd`）を定義し、38〜42 行目で `anchorV1 :: ByteString -> (Int, Int) -> Maybe Anchor`、45〜54 行目で `resolveAnchorV1 :: ByteString -> [AnchorStep] -> Maybe (Int, Int)` を公開している（`AnchorStep {anchorKind, anchorIndex}` は `modules/golem-syntax/src/Golem/Syntax/Span.hs` の 59〜63 行目で定義されている）。両関数とも `golem-cli` からは呼ばれておらず、`scripts/ci/test-only-code-allow.tsv` の 18〜19 行目に [root ADR 0663](0663-layout-source-map.md) を根拠として登録されている。
- `modules/golem-cli/app/Main.hs`（278 行目、353 行目、および 831 行目）および `modules/golem-cli/shared/Golem/Cli/Snapshot.hs` には `--snapshot-stdin` の仕組みがあり、標準入力の JSON（`{"revision": <整数>, "files": {<相対パス>: <全文>}}`）で未保存の原稿と設定を上書きして評価できる。

## 実装すること

### 1. `golem aleph regex-matches` サブコマンドの追加

`golem aleph regex-matches [PROJECT] [--snapshot-stdin]` を追加する（`PROJECT` 省略時の既定値は現在のディレクトリ `.` とする）。
`Dev` プロファイルでプロジェクトを評価し、`Golem.Driver.RegexMatches.regexMatchesV1` に `inputs`（`manuscript:<相対パス>`、`settings:manifest.toml`、および存在すれば `settings:style.toml` 等）と評価結果 `Evaluated` を渡して得た `RegexMatches` を JSON として標準出力に 1 行で出力する。
`--snapshot-stdin` が指定されたときは、`golem build --snapshot-stdin` と同じ形式で標準入力から未保存原稿と設定（`style.toml` を含む）のスナップショットを受け取り、ファイルを書き換えずに `inputs` と評価結果の両方へ反映して照合結果を返す。

出力 JSON のスキーマは次の項目を持つ。

- `version`: `1`（整数）
- `input_sha256`: `rmInputSha256`（64 桁小文字 16 進文字列）
- `diagnostics`: `rmDiagnostics` の各要素（既存の `--format json` と同じ構造で、`line` と `column` は 1 始まり）
- `candidates`: `rmCandidates` の配列（各要素は `rule`、`paragraph`、`spans`（`file`、`start`、`end`）、`styled`、`boxed`、`width_em`（JSON 数値または `null`）、`reason`、`conflict`（整数または `null`）を含む）

入力の読み込み、スナップショットの解析、または評価で回復不能なエラーが生じたときは、終了コード `1` で標準エラー出力に diagnostic またはエラーを書く。
CLI 引数の誤りは終了コード `2` で標準エラー出力にエラーを書く。

あわせて、[root ADR 0710](0710-details-of-regex-style-boxes.md) の「`regex-matches-v1` はライブラリ関数として出し、CLI は足さない」をこの ADR で置き換え（`0710` のステータス行に `superseded` を追記し）、製品から呼ばれるようになる `anchorV1`、`resolveAnchorV1`、`regexMatchesV1` の 3 行（18〜20 行目）を `scripts/ci/test-only-code-allow.tsv` から削除する。

### 2. `golem aleph anchor` サブコマンドの追加

`golem aleph anchor encode --start BYTES --end BYTES [FILE]` と `golem aleph anchor resolve --path JSON [FILE]` を追加する。
`FILE` が省略されたとき（または `-` が指定されたとき）は標準入力から UTF-8 の原稿バイト列を読む。
`AnchorStep` の JSON 表現は `{"kind": <文字列>, "index": <0 始まりの整数>}` とし、`start_pos` と `end_pos` は `Golem.Syntax.Position.offsetToUtf16LineCol` に準拠した 0 始まりの `{"line": <整数>, "utf16_col": <整数>}` とする。

- `encode`: `anchorV1` で原稿バイト列の半開区間 `[start, end)` からアンカーを計算し、`sha256`、`path`（`AnchorStep` の配列）、`start`、`end`（包含ノード先頭からの相対 UTF-8 バイト半開区間）、および入力 `[start, end)` の原稿位置 `start_pos` と `end_pos` を 1 行の JSON で標準出力へ返す。範囲不正、不正な UTF-8、または `checkText` 失敗のときは終了コード `1`（引数形式不正は終了コード `2`）で標準エラー出力へエラーを書く。
- `resolve`: `--path JSON` で指定された `AnchorStep` 配列を `resolveAnchorV1` で解決し、該当ノードが見つかれば `{"found":true,"start":<整数>,"end":<整数>,"start_pos":...,"end_pos":...}`（`start` と `end` は絶対 UTF-8 バイト半開区間）を、原稿が有効で経路が見つからなければ `{"found":false}` を終了コード `0` で標準出力に返す。`--path` の JSON 構文または型が不正な場合は終了コード `2`、ファイル不在、不正な UTF-8、または `checkText` 失敗時は終了コード `1` で標準エラー出力へエラーを書く。

## 実装しないこと

- `golem lsp` に新しい独自 JSON-RPC メソッドを増やすこと（CLI サブコマンドとして提供すれば、`process::Command` でそのまま呼び出せるため LSP 側の状態管理を増やさない）。
- 原稿や `style.toml` を CLI 実行中に自動で書き換えること。

## CLI の呼び出しとヘルプ

実行例は次のとおりである。

```sh
golem aleph regex-matches .
golem aleph regex-matches . --snapshot-stdin < snapshot.json
golem aleph anchor encode --start 0 --end 6 chapters/01.gm
golem aleph anchor resolve --path '[{"kind":"Paragraph","index":0}]' chapters/01.gm
golem aleph --help
golem aleph regex-matches --help
golem aleph anchor --help
golem aleph anchor encode --help
golem aleph anchor resolve --help
```

`--help` を指定したときは標準出力に次の文面を出す（トップレベルの `golem --help` にも `aleph` の行を追加する）。

```text
使い方: golem aleph COMMAND

  Aleph 連携用の検査と補助情報を出力する

オプション:
  -h,--help                このヘルプを表示する

コマンド:
  regex-matches            正規表現スタイルの照合結果を JSON で出力する
  anchor                   原稿の CST アンカーを計算または解決する
```

```text
使い方: golem aleph regex-matches [PROJECT] [--snapshot-stdin]

  正規表現スタイルの照合結果を JSON で出力する

オプション:
  --snapshot-stdin         標準入力の未保存スナップショットを使う
  -h,--help                このヘルプを表示する
```

```text
使い方: golem aleph anchor COMMAND

  原稿の CST アンカーを計算または解決する

オプション:
  -h,--help                このヘルプを表示する

コマンド:
  encode                   バイト範囲からアンカーを計算する
  resolve                  アンカー経路からバイト範囲を解決する
```

```text
使い方: golem aleph anchor encode --start BYTES --end BYTES [FILE]

オプション:
  --start BYTES            開始 UTF-8 バイト位置（0 始まり）
  --end BYTES              終了 UTF-8 バイト位置（半開区間）
  -h,--help                このヘルプを表示する
```

```text
使い方: golem aleph anchor resolve --path JSON [FILE]

オプション:
  --path JSON              AnchorStep 配列の JSON
  -h,--help                このヘルプを表示する
```

## 不変条件

- `I1`: `golem aleph regex-matches` の `input_sha256` と `candidates` は、同一入力に対する `Golem.Driver.RegexMatches.regexMatchesV1` の結果と一致する。
- `I2`: `golem aleph regex-matches --snapshot-stdin` はプロジェクトディレクトリ内の既存ファイルを変更しない。
- `I3`: `golem aleph anchor encode` が返した `path` を同じ原稿に対して `golem aleph anchor resolve` に渡すと、`found: true` で元の `[start, end)` を含むノードの範囲を返し、有効な原稿で経路が存在しない場合は `found: false`（終了コード 0）、範囲不正、不正な UTF-8、または `--path` 不正では非ゼロ終了して標準エラー出力にエラーを出す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のプロジェクトまたは一致なし | `candidates: []` の JSON を返す | `I1` |
| `--snapshot-stdin` で未保存原稿を変更 | 変更後原稿に対する候補を返し、ディスク上の原稿は不変 | `I1, I2` |
| 存在するノードの範囲（`--start < --end`、および `--start == --end`）を `encode` 後、同じ原稿で `resolve` | `found: true` と該当ノードの絶対範囲および 0 始まりの行と UTF-16 列を返す | `I3` |
| 有効な原稿に対して存在しない `AnchorStep` 配列で `resolve` | `{"found":false}` を返し終了コード 0 | `I3` |
| 範囲外の `--start`/`--end`、不正 UTF-8、または不正な `--path` JSON | 非ゼロで終了しエラーを標準エラー出力に出す | `I3` |

## 受けいれ条件

- `A1`: `golem aleph regex-matches` が `--snapshot-stdin` を含むプロジェクト入力に対して `RegexMatches` JSON を返し、テスト `root_adr0736_i1_i2_regex_matches` が通る。
- `A2`: `golem aleph anchor encode` および `golem aleph anchor resolve` が JSON 入出力で動作し、テスト `root_adr0736_i3_anchor_cli` が通る。
- `A3`: `docs/specifications.md` に `golem aleph regex-matches` と `golem aleph anchor` の仕様が追記され、`docs/adr/0710-details-of-regex-style-boxes.md` のステータスが更新され、`scripts/ci/test-only-code-allow.tsv` から `anchorV1`、`resolveAnchorV1`、`regexMatchesV1` が外される。

## テスト設計

- `modules/golem-cli/test/` に、JSON パースおよび `regexMatchesV1` との比較をする単体テスト（`root_adr0736_i1_i2_regex_matches`、`root_adr0736_i3_anchor_cli`）を追加する。
- `modules/golem-cli/test/` で `--help` 表示（`help.stdout.txt` の golden 更新を含む）と不正引数時の終了コード 2 を確かめる（`root_adr0736_a1_a2_help`）。
- 仕様の追記と `scripts/ci/test-only-code-allow.tsv` 更新後に `scripts/ci/test.sh` および `cabal test golem-cli-test` が通ることを確かめる。

## トレードオフ

- サブプロセス起動のオーバーヘッドがあるが、正規表現検査も赤字アンカー計算もユーザー操作に紐づく単発またはデバウンス後の呼び出しであるため許容できる。

## 参考文献

- [root ADR 0661](0661-regex-style-boxes.md)
- [root ADR 0663](0663-layout-source-map.md)
- [root ADR 0708](0708-runs-outside-columns-and-copies-in-the-source-map.md)
- [root ADR 0710](0710-details-of-regex-style-boxes.md)
- [Aleph ADR 0244](https://github.com/tett23/aleph/blob/main/docs/adr/0244-regex-style-inspector.md)
- [Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md)
