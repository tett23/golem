# ADR 0755: golem repl emet の非対話の標準入力における CR と CRLF の扱いを定める

Status: proposed

## 文脈

[root ADR 0348](0348-revise-emet-expression-repl.md) は、`golem repl emet` が CR を Emet ファイルと同じ規則で読むと定めている。
しかし、PR #1742 のコミット `4e9bf46a5` は Windows のテキストモード標準入力対策として、非対話モードの標準入力から行末の `\r` を 1 バイト除去する `stripCR` を `modules/golem-cli/app/Repl.hs` に導入した。
一方で、PR #1743 のコミット `a7464411f` は `modules/golem-cli/test/CommandsSpec.hs` の `runRepl` をバイナリモードの LF 送信に変更し、REPL テストが CR を送らないようにした。

本 ADR は、`golem repl emet` の非対話の標準入力における CR と CRLF の扱いを決め、`root ADR 0348` および [仕様書](../specifications.md) との乖離を解消する。
なお、本 ADR の対象は CR と CRLF の扱いに限り、文字コードや BOM の扱い（`root ADR 0348` の G01001 規定と `TE.decodeUtf8Lenient` の差分）は扱わない。

## 調査した事項

以下の事実は `main` のコミット `5c232be82` で確認した。

- `modules/golem-cli/app/Repl.hs:294-296` は `interactive = inputTTY && promptTTY` で対話モードと非対話モードを分ける。
  同ファイル内で `stdin` に対する `hSetBinaryMode` または `hSetNewlineMode` の呼び出しはない。
- `modules/golem-cli/app/Repl.hs:306-309` の `lineInput` は、対話モードでは Haskeline（`H.getInputLine prompt`）を使い、非対話モードでは `B8.hGetLine stdin` の結果に `stripCR` を適用する。
  `stripCR bs = fromMaybe bs (BS.stripSuffix "\r" bs)` は PR #1742（`4e9bf46a5`）で追加された。
  この実装は `B8.hGetLine` が LF を取り除いた後のバイト列だけを見るため、CRLF の `\r` と EOF 直前の単独 `\r` を区別しない。
- `modules/golem-cli/app/Repl.hs:160` の `submit` による空行判定は ``BS.all (`elem` [32, 9, 10]) input`` であり、CR（バイト 13）を含まない。
- `modules/golem-cli/app/Repl.hs:163` の `submit` は `exprBody = T.intercalate " " (map T.strip (T.lines (TE.decodeUtf8Lenient input)))` で式を組み立てる。
  `T.strip` は `\r` を空白として除くため、`stripCR` がない場合や `\r\r\n` の場合でも、各行の末尾にある `\r` が式評価の経路では偶然除去される。
  対照的に、文字列リテラルの中など行の途中にある `\r` は `T.strip` では除去されない。
- `modules/golem-cli/app/Repl.hs:319-326` の `Declaration` 状態における空行判定は ``B8.all (`elem` [' ', '\t']) s`` であり、CR を含まない。
  また、`modules/golem-cli/app/Repl.hs:327` の `import` 判定と `339-353` の `declarationStart` は `B8.words`、`B8.dropWhile`、`B8.break` を使い、`declare`（`90-116`）は `input` を `T.strip` せずに `loadEntry` へ渡す。
  したがって、`stripCR` がない状態では CRLF の `import` 行や宣言行の `\r` が残り、空行による宣言確定も外れる。
- `modules/golem-cli/app/Repl.hs:227-231` の `incomplete` は `T.stripEnd` を呼び、末尾エラー時の未完判定に `emet/E01001` と `emet/E01002` を含めている。
- `modules/golem-cli/test/CommandsSpec.hs:721-736` の `runRepl` は、PR #1743（`a7464411f`）により `hSetBinaryMode hIn True` で生の UTF-8 LF バイト列を送るようになった。
  一方、`669-672` と `707-710` の 2 件の REPL テストは引き続き `readCreateProcessWithExitCode` を使う。
- `.github/workflows/windows.yml:286-287` のコメントは REPL テストが `readCreateProcessWithExitCode` のテキストモードで動いている前提を記しており、`297` の `TASTY_PATTERN` は REPL テスト 5 件を除外している。
- `docs/adr/0348-revise-emet-expression-repl.md:120` と `docs/specifications.md:13172` は、ともに「文字コード、BOM、CR は Emet ファイルと同じ規則で読み、不正な UTF-8 は G01001 とする。」（仕様書は「Emet のファイル」）と定めている。
- `scripts/fetch-emet.sh:20` がピンする `tett23/emet`（コミット `db777fda66b65eb119766f52b2ab6ef80008e5c7`）の `src/syntax.rs:694-738` の `validate_source_bytes` は、UTF-8 BOM、不正な UTF-8、または任意の `\r` バイト（CRLF と単独 CR の両方）に対して `E01001` を出して `None` を返す。
  CR および CRLF 時のエラーメッセージは `"CR/CRLF line endings are not allowed; use LF (`\\n`) only"` である。

## 検討した選択肢

案 A（推奨）と案 B を比較した。

| 観点 | 案 A: 非対話の標準入力の CRLF の `\r` を除去する（推奨） | 案 B: `stripCR` を削り厳密な CR 拒否に戻す |
| --- | --- | --- |
| Windows パイプの利便性 | CRLF で渡す標準ツールやテキストモードのパイプがそのまま動く | 通常の CRLF パイプ入力が毎回 `emet/E01001` で失敗する |
| `.emet` ファイル規則との関係 | ファイルは LF のみ（`E01001`）を保ち、行ストリームである REPL の非対話の標準入力だけ行末 CRLF を許す | ファイルと REPL 標準入力の双方で LF のみを強制する |
| 行中の `\r`、`\r\r\n`、EOF 直前の単独 `\r` | 除去せず `emet/E01001` で拒否する | 除去せず `emet/E01001` で拒否する |
| `submit` の `T.strip` の扱い | `\r` を空白として落とさない形に直す必要がある | `\r` を空白として落とさない形に直す必要がある |
| `root ADR 0348` との整合 | CR の扱いのうち非対話の標準入力の CRLF 部分を本 ADR で上書きする | 記述をそのまま維持できる |

案 A は、Windows 利用時の実用性と、Emet ファイル規則（`E01001`）の厳格さを両立できる。
`tett23/emet` のファイル規則は、バイト位置の安定とソースファイルの改行統一のために LF のみを要求する。
対して `golem repl emet` の非対話の標準入力は、バイト範囲を永続化するソースファイルではなく行単位の入力ストリームである。
[root ADR 0685](0685-read-manuscripts-with-crlf.md) が `.gm` 原稿とそれ以外のファイルで改行規則を分けたのと同じく、ファイル規則と非対話の標準入力の境界を明示することが自然である。

案 B は、Windows で `golem repl emet` へパイプ入力したときに毎回エラーとなり、実用性を損なう。
さらに、案 B を選んでも `submit` 内の `T.strip`（`Repl.hs:163`）が各行の末尾 `\r` を偶然除去してしまうため、式、宣言、および `import` 行の挙動をそろえるにはコード改修が避けられない。
したがって、本 ADR では案 A を採る。

## 実装すること

案 A に従い、`golem repl emet` の非対話の標準入力の CR と CRLF の扱いを次のとおり定める。

- 非対話モード（`not interactive`）の行読み取りは、行末が `\r\n` のときに限り、`\n` の直前の `\r` を 1 バイトだけ除去する。
  これにより、CRLF の各行は同じ内容の LF 行と同一のバイト列として処理される。
- 現行の `stripCR`（`Repl.hs:309`）は `B8.hGetLine` が LF を落とした後に呼ばれるため、CRLF の `\r` と EOF 直前の単独 `\r` を区別できない。
  実装では改行バイトの有無を判定し、EOF 直前に LF を伴わない単独の `\r`（たとえば `9\r`）や、`\r\r\n` の先頭の `\r` は除去しない。
- 行の途中にある `\r`（文字列リテラル内の `\r`、式中の単独 `\r` など）も除去せず、`tett23/emet` の `validate_source_bytes` に渡して `emet/E01001` を報告させる。
- `submit`（`Repl.hs:163`）は `T.strip` の代わりに `\r` を除去しないトリム（たとえば `' '` と `'\t'` のみを前後から除く関数）を使い、残存する `\r` を偶然落とさないようにする。
- 空行判定（`submit` の `160` 行目と `Declaration` 状態の `320` 行目）、`import` 判定（`327` 行目）、および `declarationStart`（`339-353` 行目）は、CRLF の `\r` を除去した後の行に対して実行されるため、LF と CRLF の双方で一致する。
- `.emet` ファイルの読み込み（REPL 内の `import "path.emet"` を含む）には一切の CR 除去を適用せず、CR または CRLF を含むファイルを従来どおり `emet/E01001` で拒否する。
- 採択時には、[root ADR 0348](0348-revise-emet-expression-repl.md) のステータス行に、非対話の標準入力の行末 CRLF に関する部分が本 ADR で置き換えられた旨を記録し、`docs/specifications.md:13172` を本 ADR の規則へ更新する。
- テストの整理として、`modules/golem-cli/test/CommandsSpec.hs:669-672` と `707-710` の `readCreateProcessWithExitCode` 呼び出しを `runRepl` 相当のバイナリ送信（または作業ディレクトリ指定可能なヘルパー）へそろえ、`.github/workflows/windows.yml:286-287` と `297` のコメントおよび REPL テスト除外の見直し対象を明確にする。

## 実装しないこと

- `.emet` ファイルにおける CR および CRLF の受理（`tett23/emet` の `E01001` 規則は維持する）。
- 対話モード（標準入力と標準エラー出力がともに端末）の入力処理の変更（Haskeline 経由のまま保つ）。
- 非対話の標準入力における BOM および不正な UTF-8 バイト列の扱い（`root ADR 0348` と `TE.decodeUtf8Lenient` の差分）の変更。
- `modules/golem-cli/app/Repl.hs:231` の `incomplete` における `emet/E01001` 判定の見直し（別課題として切り離す）。

## 不変条件

- I1: 非対話モードの標準入力において、行区切りを LF から CRLF に置き換えた入力は、元の LF 入力と同一の標準出力、標準エラー出力、および終了コードを返す。
- I2: 非対話モードの標準入力において、`\r\n` の `\r` 以外の位置にある `\r`（行中の単独 `\r`、文字列リテラル内の `\r`、`\r\r\n` の先頭の `\r`、および LF を伴わない EOF 直前の `\r`）は除去されず、`emet/E01001` を報告して終了コード 1 を返す。
- I3: `submit` は式を組み立てる際に `\r` を空白として除去しないため、I2 に該当する `\r` を含む式は評価に成功しない。
- I4: CRLF で送られた空行は `submit` と `Declaration` 状態の双方で空行として扱われ、LF の空行と同じく、式では評価をスキップし、宣言ブロックでは確定する。
- I5: REPL が `import` する `.emet` ファイルが CR または CRLF を含む場合、CR の除去は適用されず `emet/E01001` を報告して終了コード 1 を返す。
- I6: 対話モードの入力処理は本 ADR の変更を受けない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 非対話 stdin: `1 + 2\r\n` | 標準出力に `3\n`、終了コード 0 | I1 |
| 非対話 stdin: `f :: Nat -> Nat\r\nf x = x + 1\r\n\r\nf 41\r\n` | 空行で宣言が確定し、標準出力に `42\n`、終了コード 0 | I1, I4 |
| 非対話 stdin: `import "lib.emet"\r\n`（`lib.emet` は LF） | 取り込みが成功し、終了コード 0 | I1, I5 |
| 非対話 stdin: `\r\n` のみ | 値なし、エラーなし、終了コード 0 | I1, I4 |
| 非対話 stdin: 末尾改行なしの `9` | 標準出力に `9\n`、終了コード 0 | I1 |
| 非対話 stdin: `1 + 2\r\r\n` | 残った `\r` により `emet/E01001`、終了コード 1 | I2, I3 |
| 非対話 stdin: `"a\rb"\n` | `emet/E01001`、終了コード 1 | I2, I3 |
| 非対話 stdin: `1 +\r2\n` | `emet/E01001`、終了コード 1 | I2, I3 |
| 非対話 stdin: EOF 直前の LF なし `9\r` | `emet/E01001`、終了コード 1 | I2, I3 |
| 非対話 stdin: `import "crlf.emet"\n`（`crlf.emet` は CRLF） | `emet/E01001`、終了コード 1 | I5 |

## 受けいれ条件

- A1: 上記の境界の入力表の各ケースがバイナリパイプで `golem repl emet` を呼ぶ自動テストで検証され、すべて通過する。
- A2: `docs/specifications.md:13172` および `root ADR 0348` のステータス行が本 ADR の決定と一致する。
- A3: `modules/golem-cli/test/CommandsSpec.hs` の REPL テストで、Windows CI（`.github/workflows/windows.yml`）の除外対象のうち CRLF テキストモードに起因する項目の要否が再検証される。

## テスト設計

`modules/golem-cli/test/CommandsSpec.hs` にバイナリモードで生のバイト列を標準入力へ送るヘルパーを用意し、次のテストを追加する。

- `root ADR 0755 I1, I4: CRLF lines, declarations, and blank lines match LF output`: `1 + 2\r\n`、`\r\n` のみ、CRLF の宣言ブロックと空行確定、および LF 入力の `import "lib.emet"\r\n` を LF 版の結果と照合する。
- `root ADR 0755 I2, I3: non-CRLF CR bytes fail with emet/E01001`: `1 + 2\r\r\n`、`"a\rb"\n`、`1 +\r2\n`、および EOF 直前の `9\r` がいずれも `emet/E01001` と終了コード 1 になることを検査する。
- `root ADR 0755 I5: importing a CRLF emet file fails with emet/E01001`: CRLF 改行の `.emet` ファイルを `import` したときに `emet/E01001` と終了コード 1 になることを検査する。
- `root ADR 0755 A3`: `CommandsSpec.hs:669-672` と `707-710` のテストをバイナリ送信ヘルパーへ統一したうえで、Windows CI の REPL テスト除外を見直す（`.github/workflows/windows.yml:297`）。

I6（対話モード不変）は、既存の端末テスト `modules/golem-cli/test/repl/terminal.rb` が引き続き通過することで確かめる。

## トレードオフ

非対話の標準入力で CRLF を受け入れると、Windows の標準的なパイプ利用で余計な改行変換を要求せずに済む。
一方、非対話の標準入力と `.emet` ファイルの間で CR の扱いに差が生まれるため、その境界を仕様書とテストに明記する手間が生じる。

また、厳密に `\r\n` だけを除去するために EOF 直前の LF の有無まで判定すると、行読み取り処理が `B8.hGetLine` より数行だけ複雑になる。
しかし、この区別によって `\r\n` の除去と単独 `\r` の拒否が明確に分離され、`9\r` のような不正入力を黙って受け入れる欠陥を防げる。

## 参考文献

- [root ADR 0348: golem repl emet で Emet の式を対話的に評価する](0348-revise-emet-expression-repl.md)
- [root ADR 0685: CRLF の原稿を読み、元のバイト位置を保つ](0685-read-manuscripts-with-crlf.md)
- [root ADR 0733: golem-lsp、REPL、および Lint を tett23/emet の API へ切り替える](0733-switch-lsp-repl-and-lint-to-tett23-emet.md)
- [仕様書（関数の言語 Emet）](../specifications.md#関数の言語-emet)
