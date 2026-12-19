# ADR 0752: `golem explain` で `emet/E0xxxx` を説明し、プラグイン名 `emet` を予約する

Status: proposed

## 文脈

[root ADR 0659](0659-embed-tett23-emet.md) は、`tett23/emet` が出す diagnostic コードの頭に `emet/` を付けて Golem の `E` のコードと区別し、`golem explain emet/E02102` が `tett23/emet` の説明を引く方針を決めた。
しかし同 ADR は、プラグインのコードの形 `<名前>/<列>` と重ならないための決まり（プラグイン名 `emet` の予約など）や `golem explain` の具体的な分岐を、後続の ADR で決めるとした。

その後、[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) と [root ADR 0733](0733-switch-lsp-repl-and-lint-to-tett23-emet.md) は通常組版、LSP、REPL、および lint を `tett23/emet` へ切り替え、`emet/E0xxxx` が利用者の前に出るようになった。
ところが現在の `golem explain` は `/` を含む引数をすべてプラグインのコードとして判定し、`/` の後が大文字 `E` で始まる `emet/E01001` を終了コード `2` で拒む。

そのため本 ADR は、`golem explain` が `emet/` で始まるコードを `tett23/emet` の C ABI `golem_emet_explain_cbor` へ中継する手順、不正や未知のコードの扱い、重複除去キーの規則、および `manifest.toml` でのプラグイン名 `emet` の予約を定める。

## 調査した事項

根拠はすべて `origin/main` の `4a6816ae6`、および `scripts/fetch-emet.sh:20` で固定した `tett23/emet` の `48482b64f2ff406094aed8393b93be2a6b5be5c6` である。

- `modules/golem-cli/app/Main.hs:729-743` の `explain` は、引数を `nubOrdOn dedupKey` で重複除去した後、`pluginCode` が `Just` を返した引数をすべてプラグインのコードとして処理する。
- `modules/golem-cli/app/Main.hs:259-269` の `pluginCode` は、`/` がちょうど一つで `/` の前が空でなく空白を含まず、かつ `/` の後が `pluginCodeForm`（英小文字で始まり英小文字、数字、`-` のみ、[root ADR 0139](0139-plugin-diagnostic-code-starts-with-letter.md)、[root ADR 0151](0151-explain-uses-plugin-code-rule.md)、[root ADR 0164](0164-explain-dedup-and-plugin-code-messages.md)）を満たすときだけ受け入れ、それ以外を「プラグインの診断のコードの形が不正です」として終了コード `2` で拒む。
- `modules/golem-cli/app/Main.hs:276-279` の `dedupKey` は、`/` を含まない引数だけ大文字化し、`/` を含む引数は綴りをそのまま使う。
- `modules/golem-emet/cbits/golem_emet.c:185-196` と `modules/golem-emet/cbits/golem_emet.h:96-102` は、すでに `golem_emet_explain_cbor` を定義して `emet_explain_cbor` へ中継している。
- 一方、`modules/golem-emet/src/Golem/Emet/Embed.hs` には `golem_emet_explain_cbor` の `foreign import` も公開ラッパも無い。
- 固定版 `tett23/emet` の `src/ffi.rs:753-792` と `src/ffi.rs:1031-1060` によれば、`emet_explain_cbor` は UTF-8 のコード列を受け取り、成功時は戻り値 `0` で `ok`、`code`、`title`、`cause`、`explanation`、`example`、`text` を含む CBOR を返す。
- 同じ関数は、空文字列または構文不正なコードに対して戻り値 `2`、未知のコードに対して戻り値 `1`、パニック捕捉時に戻り値 `-1` を返し、それぞれエラー CBOR を書き込む。
- `modules/golem-project/src/Golem/Project/Manifest.hs` にプラグインの宣言名 `emet` を予約して拒む処理は無い。

## 実装すること

### `Golem.Emet.Embed` への `explainEmetCode` の追加

`modules/golem-emet/src/Golem/Emet/Embed.hs` に、`golem_emet_explain_cbor` を呼ぶ `foreign import ccall safe` と公開関数 `explainEmetCode` を追加する。
この関数は `emet/` 接頭辞を外したコード文字列を UTF-8 バイト列として渡し、戻り値と CBOR 応答を型付きの値へ変換する。

戻り値 `0` で `code` と `text` が復号できれば成功値として返す。
戻り値 `1` は未知のコード、戻り値 `2` は形の誤り、それ以外の戻り値（`-1` を含む）や復号失敗は実行時エラーとして区別する。
返却された `EmetBytes` バッファは、戻り値にかかわらず `callOutBytes` を通じて解放する。

### `golem explain` の振り分けと重複除去

`golem explain` の引数の判定を、次の順に変更する。

1. `emet/` で始まる引数は `emet` の diagnostic コードとして扱う。
   先頭 `emet/` の大文字小文字は区別せず、後ろのコードも `tett23/emet` の `DiagnosticCode::parse_normalized` に合わせて大文字小文字を区別せずに扱う。
   ただし `/` を二つ以上含む引数（例 `emet/a/b`）は、従来どおり `pluginCode` の誤り文で終了コード `2` にする。
2. 大小文字を問わず `emet/` で始まらない `/` 付き引数は、従来どおり [root ADR 0164](0164-explain-dedup-and-plugin-code-messages.md) の `pluginCode` で判定する。
   プラグインのコードの `/` の後が英小文字始まりでなければならない規則は緩めない。
3. `/` を含まない引数は、従来どおり `checkCode` で Golem のコードとして判定する。

`dedupKey` もこの規則に合わせ、先頭が大小文字を問わず `emet/` でかつ `/` がちょうど一つの引数では、`T.toUpper` をキーにする。
これにより、`emet/E01001` と `emet/e01001` と `EMET/e01001` は重複除去で一つにまとめられ、順序によらず同じ出力になる。
プラグインの一般コード（`lk/x` と `LK/x` など）は従来どおり綴りのまま区別する。

### `golem explain` の出力と終了コード

`emet/<コード>` の問い合わせが成功したら、標準出力に `## emet/<正規化コード>\n\n` の見出しに続けて `tett23/emet` が返した `text` を出す。
他の引数が並んでいる場合も、従来と同じく成功した節のあいだに空行を一つ置く。

`emet/<コード>` が未知（戻り値 `1`）のときは、次の一行を標準エラー出力に書き、終了コードを `2` とする。

```text
未知の Emet 診断のコードです: <引数>
```

`emet/<コード>` の形が不正（戻り値 `2`、または `emet/` の直後が空）のときは、次の一行を標準エラー出力に書き、終了コードを `2` とする。

```text
Emet の診断のコードの形が不正です: <引数>
```

`explainEmetCode` が実行時エラー（戻り値 `-1` や復号失敗）を返したときは、そのエラー内容を標準エラー出力に書き、終了コードを `2` とする。
複数の引数のうち一部が成功して一部が失敗した場合、成功した節を標準出力に書いた後に失敗行を標準エラー出力へ書き、終了コードを `2` とする。

### プラグイン宣言名 `emet` の予約

[root ADR 0659](0659-embed-tett23-emet.md) が後続の ADR へ先送りした衝突回避として、`manifest.toml` のプラグイン宣言名 `emet`（大文字小文字を区別しない）を予約名として拒む。
既存の `manifest.toml` のプラグイン宣言検査で、`emet` と衝突する宣言名に diagnostic を出して読み込みを拒む。

## 実装しないこと

- 一般のプラグインのコード規約（[root ADR 0139](0139-plugin-diagnostic-code-starts-with-letter.md)、[root ADR 0151](0151-explain-uses-plugin-code-rule.md)、[root ADR 0164](0164-explain-dedup-and-plugin-code-messages.md)）を緩めて大文字始まりを許すこと。
- `tett23/emet` が返す `text` の日本語翻訳（[root ADR 0659](0659-embed-tett23-emet.md) の方針と同じ）。
- `emet/` コードの LSP `codeDescription` および `silence-notices` での扱い（別の ADR で扱う）。
- 引数なしの `golem explain` 一覧に `tett23/emet` の全コードを列挙すること（C ABI の一覧関数が未定義のため）。

## 型とデータ構造

`modules/golem-emet/src/Golem/Emet/Embed.hs` に次の型と関数を追加する。

```haskell
data EmbedExplain = EmbedExplain
  { eeCode :: !Text,
    eeTitle :: !Text,
    eeCause :: !Text,
    eeExplanation :: !Text,
    eeExample :: !Text,
    eeText :: !Text
  }
  deriving stock (Eq, Show)

data EmbedExplainError
  = ExplainInvalidCode !Text
  | ExplainUnknownCode !Text
  | ExplainFailed !Text
  deriving stock (Eq, Show)

explainEmetCode :: Text -> IO (Either EmbedExplainError EmbedExplain)
```

`explainEmetCode` に渡す引数は `emet/` 接頭辞を除いた文字列とする。
戻り値の `eeCode` は `tett23/emet` が正規化したコード（例 `"E01001"`）を保持する。

## CLI の呼び出しとヘルプ

`golem explain` の呼び出し構文と `--help` の文面は変更しない。
新たに次の呼び出しを受け付ける。

```sh
golem explain emet/E01001
golem explain emet/e01001
golem explain emet/E01001 G01017
```

既存の `golem explain --help` が表示する引数仕様は `CODE...` のままであり、振る舞いの詳細は `docs/specifications.md` に追記する。

## 不変条件

- `I1`: `emet/`（大小文字を問わない）で始まり `/` を一つだけ含み、後ろのコードが `tett23/emet` の組込コードに一致する引数は、`golem explain` が終了コード `0` で `## emet/<正規化コード>` と非空の説明本文を標準出力に出す。
- `I2`: `emet/` で始まり `/` を一つだけ含む引数のうち、未知または不正なコードは標準出力にその引数の節を出さず、標準エラー出力に原因に対応する一行を書いて終了コード `2` で終わる。
- `I3`: 大小文字を問わず `emet/` で始まらない `/` 付き引数と、`/` を二つ以上含む引数は、従来どおり [root ADR 0164](0164-explain-dedup-and-plugin-code-messages.md) の `pluginCode` の判定と誤り文に従う。
- `I4`: `emet/E01001` と `emet/e01001` のように正規化後に一致する `emet/` 引数は、引数の順によらず一度だけ出力され、一般のプラグインコード（`lk/x` と `LK/x`）は引き続き区別される。
- `I5`: `manifest.toml` のプラグイン宣言名が大小文字を問わず `emet` に一致する場合、プロジェクトの読み込みが拒まれる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `golem explain emet/E01001` | 終了 `0`、標準出力に `## emet/E01001` と説明本文 | I1 |
| `golem explain emet/e01001` | 終了 `0`、`emet/E01001` と同一の標準出力 | I1, I4 |
| `golem explain emet/E99999` | 終了 `2`、標準エラーに未知の Emet コードの文 | I2 |
| `golem explain emet/` | 終了 `2`、標準エラーに不正形の文 | I2 |
| `golem explain emet/a/b` | 終了 `2`、標準エラーに `/ は一つだけです` の文 | I3 |
| `golem explain lookup/No-key` | 終了 `2`、標準エラーに既存の `pluginCode` の誤り文 | I3 |
| `golem explain emet/E01001 emet/e01001` | 終了 `0`、節がちょうど一つ | I4 |
| `golem explain emet/E01001 G01017` | 終了 `0`、二節が空行区切りで並ぶ | I1 |
| `golem explain lk/x LK/x` | 終了 `0`、二行とも標準出力に出る | I4 |
| プラグイン名 `emet` または `EMET` の `manifest.toml` | 読み込みが拒まれる | I5 |

## 受けいれ条件

- `A1`: `golem explain emet/E01001`（および `emet/e01001`）が終了コード `0` で `tett23/emet` 由来の説明を表示し、未知、不正、およびプラグイン誤りの各ケースで期待どおりの文と終了コード `2` を返す。
- `A2`: `explainEmetCode` が `golem_emet_explain_cbor` を通じて `tett23/emet` の全組込エラーコードをリークなく復号できる。
- `A3`: `manifest.toml` で宣言名 `emet`（大小文字を問わない）を予約名として拒み、`docs/specifications.md` に規則が反映されている。

## テスト設計

`modules/golem-cli/test/Main.hs` の `explainTests` に次を追加する。

- `root ADR 0752 I1, I4, A1`: `golem explain emet/E01001` と `golem explain emet/e01001` が一致し、`emet/E01001 emet/e01001` が一節だけ出すことを検証する。
- `root ADR 0752 I2, A1`: `emet/E99999`、`emet/`、`emet/bad` がそれぞれ対応する標準エラー出力と終了コード `2` を返すことを検証する。
- `root ADR 0752 I3, A1`: `emet/a/b` と `lookup/No-key` が既存の `pluginCode` 誤り文と終了コード `2` を保つことを検証する。
- `root ADR 0752 I1`: `emet/E01001 G01017` の複合呼び出しと、`emet/E99999 G01017` の部分失敗（標準出力に `G01017`、標準エラーに未知行、終了 `2`）を検証する。

`modules/golem-emet/test/` に `root_adr0752_a2_explain_emet_code_roundtrip` を追加し、有効なコード、未知コード、空文字列に対する `explainEmetCode` の分岐を確かめる。
`modules/golem-project/test/` に `root_adr0752_i5_reserve_plugin_name_emet` を追加し、`emet` と `EMET` の両方が拒まれることを確かめる。

## トレードオフ

`pluginCode` を緩めて `/` 後の大文字を許すと、[root ADR 0139](0139-plugin-diagnostic-code-starts-with-letter.md) が定めたプラグインの diagnostic コードの規約が崩れ、誤ったプラグインコードを検出できなくなる。
その代わりに `emet/` を専用経路で分岐してプラグイン名 `emet` を予約することで、既存規約を保ったまま `tett23/emet` の公式説明を `golem explain` に統合できる。

なお、[root ADR 0164](0164-explain-dedup-and-plugin-code-messages.md) が定めた `dedupKey` のうち `/` を含む引数の扱いについて、`emet/` だけは `tett23/emet` が大文字と小文字を区別しない点に合わせて大文字化する例外が一つ増える。
採択時には [root ADR 0164](0164-explain-dedup-and-plugin-code-messages.md) と [root ADR 0659](0659-embed-tett23-emet.md) のステータス行に補足として本 ADR を記録する。

## 参考文献

- [root ADR 0139: プラグインの diagnostic のコードを英小文字始まりにする](0139-plugin-diagnostic-code-starts-with-letter.md)
- [root ADR 0151: `golem explain` が受けるプラグインのコードの形を、golem-plugin の規則で判定する](0151-explain-uses-plugin-code-rule.md)
- [root ADR 0164: `golem explain` の重複の除き方と、プラグインのコードの形の誤りの文を、誤りの場所ごとに決める](0164-explain-dedup-and-plugin-code-messages.md)
- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す](0659-embed-tett23-emet.md)
- [root ADR 0731: golem migrate への .emet 移行規則追加と旧 Golem.Emet diagnostic コードの対応と廃止計画](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md)
- [tett23/emet `src/ffi.rs` (`48482b6`)](https://github.com/tett23/emet/blob/48482b64f2ff406094aed8393b93be2a6b5be5c6/src/ffi.rs#L753-L792)
- [tett23/emet `src/ffi.rs` `explain_entry_fields` (`48482b6`)](https://github.com/tett23/emet/blob/48482b64f2ff406094aed8393b93be2a6b5be5c6/src/ffi.rs#L1031-L1060)
