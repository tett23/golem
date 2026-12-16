# ADR 0718: 足りないフォントの diagnostic に、要求したフォントと固定した版とハッシュを持たせる

Status: accepted-pending

## 文脈

[Aleph ADR 0239](https://github.com/tett23/aleph/blob/main/docs/adr/0239-open-editor-locations-from-problem-rows.md) は、Golem の G03010 と G08002 の行に「フォントを探す」の操作を置き、要求されたファイル名、フェイス、固定された版とハッシュを使って取得すると決めた（[Aleph ADR 0239](https://github.com/tett23/aleph/blob/main/docs/adr/0239-open-editor-locations-from-problem-rows.md) の 32〜35 行目）。
しかし、Golem の G03010 と G08002 は、フォントのパスを diagnostic の文に書くだけで、構造化した事実（JSON の `facts`）を持たない。
[Aleph ADR 0262](https://github.com/tett23/aleph/blob/main/docs/adr/0262-stage-problem-row-navigation-and-tool-diagnostics.md) は、このため Aleph の操作を後回しにした（0262 の 15 行目）。

また、Golem は、フォントの版もハッシュも持っていない。
`style.toml` の `[fonts.<役割>]` は、和文と欧文のフォントのパスと、可変フォントのインスタンスを持つが、版とハッシュの欄は無い。
Aleph が正しいフォントを取りに行くには、プロジェクトのどこかに固定した版とハッシュが要る。

この ADR は、`style.toml` に固定の欄を足し、G03010 と G08002 にその値を事実として持たせる。

## 調査した事項

- G08002 は PDF（`pdf` と `pdf-screen`）でフォントのファイルが無いときに出る（[`Driver.hs` の 1160 行目と 1165 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-driver/src/Golem/Driver.hs#L1160-L1165)）。G03010 は HTML と EPUB に同梱するフォントのファイルが無いときに出る（同 1179 行目）。
- どちらも同じ `report`（同 1182〜1186 行目）が作り、位置は `style.toml` の先頭、文は `<文>: <パス>` で、`diagFacts` を付けない。
- 事実の型は `Fact = FactInt | FactText | FactInts | FactTexts` で、空の事実は JSON に書かない（[`Diagnostic.hs` の 68〜79 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs#L68-L79)）。事実を持つ例は G07139 である。
- `[fonts.<役割>]` の型 `FontRole` は、`ja` と `latin` のパス、`instance`、`axes`、ライセンスの文書のパスなどを持ち、版とハッシュの欄は無い（[`Types.hs` の 412 行目から](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-project/src/Golem/Project/Style/Types.hs#L412-L438)）。
- Aleph の受け口は `facts?: Record<string, string>` で、文字列の値だけを読む（aleph の `app/diag/parse.ts` の 14 行目と 56〜57 行目）。
- 外から承認したフォントに組版を結び付ける root [ADR 0591](0591-build-with-externally-approved-font-inputs.md) は、PR #1545 にだけあり、main には無い。

## 実装すること

### 固定の欄

`[fonts.<役割>]` に、任意の欄 `ja-sha256`、`latin-sha256`、`ja-version`、`latin-version` を足す。
`*-sha256` は、そのフォントのファイルの SHA-256 を 64 桁の小文字の 16 進で書く。
`*-version` は、取得先での版の名前を書く文字列で、Golem は中身を解釈しない。
`*-sha256` を書いたフォントを読むとき、Golem はファイルの SHA-256 を計算し、違えばエラーにする（コードは実装で決め、docs/diagnostics.md に書く）。
`unicode-fonts` の各規則のフォントにも、同じ名前の `sha256` と `version` を置けるようにする。

### 事実

G03010 と G08002 は、足りないフォントごとに一つ出し、次の事実を持つ。
値はどれも文字列で、Aleph が文字列だけを読むことに合わせる。

| 事実 | 中身 | 無いとき |
| --- | --- | --- |
| `path` | `style.toml` に書いたパス（プロジェクトからの相対） | 書かない場合は無い |
| `role` | `[fonts.<役割>]` の役割の名前 | 常にある |
| `script` | `ja`、`latin`、`unicode` のどれか | 常にある |
| `instance` | 可変フォントのインスタンスの名前 | 欄を書かないときは省く |
| `version` | `*-version` の値 | 欄を書かないときは省く |
| `sha256` | `*-sha256` の値 | 欄を書かないときは省く |

diagnostic の位置は、今の `style.toml` の先頭から、そのパスを書いた値の位置に改める。

### root [ADR 0591](0591-build-with-externally-approved-font-inputs.md) との関係

PR #1545 がマージされて root [ADR 0591](0591-build-with-externally-approved-font-inputs.md) の承認の計画が main に入ったら、計画が固定するバイト列と、この ADR の `*-sha256` が食い違わないことを、別の ADR で決める。
この ADR は、0591 が無くても Aleph が取得先を決められるよう、`style.toml` の欄を先に足す。

## 実装しないこと

- Golem がフォントを取得すること。取得は Aleph が行う。
- `*-version` の書き方を決めること。

## 型とデータ構造

```text
FontRole += {jaSha256: Maybe Sha256, latinSha256: Maybe Sha256,
             jaVersion: Maybe Text, latinVersion: Maybe Text}
UnicodeFontRule += {sha256: Maybe Sha256, version: Maybe Text}
Sha256 = 64 桁の小文字の 16 進の文字列
```

## 不変条件

- I1: 足りないフォントのファイルごとに、G03010（HTML と EPUB）か G08002（PDF）がちょうど一つ出て、その事実の `path`、`role`、`script` は、そのフォントを書いた `style.toml` の欄と一致する。
- I2: `*-version` と `*-sha256` を書いたフォントが足りないとき、その値が事実の `version` と `sha256` にそのまま入り、書かないときは事実に現れない。
- I3: `*-sha256` を書いたフォントのファイルがあり、SHA-256 が違うとき、エラーがちょうど一つ出る。
- I4: 事実の値は、どれも JSON の文字列である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 和文のパスだけを書き、ファイルが無い | G08002 一つ、`path`、`role`、`script = "ja"` | I1, I4 |
| 和文と欧文の両方が無い | G08002 二つ | I1 |
| `ja-sha256` と `ja-version` を書き、ファイルが無い | 事実に `version` と `sha256` | I2, I4 |
| `ja-sha256` を書き、別のファイルがある | エラー一つ | I3 |
| `ja-sha256` を書き、正しいファイルがある | diagnostic なし | I3 |
| HTML の出力で欧文が無い | G03010 一つ、`script = "latin"` | I1 |

## 受けいれ条件

- A1: docs/diagnostics.md の G03010 と G08002 の節と、仕様書の `[fonts.<役割>]` の節が、この ADR へのリンクとともに、事実と欄を書いている。
- A2: Aleph の「フォントを探す」の操作が、この事実を読んで動く（[Aleph ADR 0239](https://github.com/tett23/aleph/blob/main/docs/adr/0239-open-editor-locations-from-problem-rows.md) の実装で確かめる）。

## テスト設計

golem-driver の `BuildSpec.hs` に `root_adr0718_i1_facts`、`root_adr0718_i2_pin`、`root_adr0718_i4_strings` を、golem-project のテストに `root_adr0718_i3_hash_mismatch` を足す。
I1 と I4 は、JSON の diagnostics を読み、事実のキーと値の型を確かめる。
A1 は文書の差分で、A2 は Aleph のテストで確かめる。

## トレードオフ

`style.toml` に固定の欄を足すと、利用者は版とハッシュを手で書く手間が増えるが、書かなければ今と同じに動く。
0591 の承認の計画と二か所に固定の情報が置かれるおそれがあり、#1545 の後に一つにまとめる ADR が要る。

## 参考文献

- [Aleph ADR 0239](https://github.com/tett23/aleph/blob/main/docs/adr/0239-open-editor-locations-from-problem-rows.md)
- [Aleph ADR 0262](https://github.com/tett23/aleph/blob/main/docs/adr/0262-stage-problem-row-navigation-and-tool-diagnostics.md)
- [golem-project ADR 0004](../golem-project/adr/0004-font-file-check-per-target.md)
