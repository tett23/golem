# ADR 0542: ブロックの種類でスタイルを解決する `@style` に統合する

Status: superseded [{"part":"実装すること の @table-style を外す時期","by":["docs/adr/0573-switch-style-and-index-syntax-on-main-before-v1.md"],"kind":"replace"},{"part":"golem fmt による @table-style の書き換え","by":["docs/adr/0657-migrate-notation-with-named-rules.md"],"kind":"replace"}]

## 文脈

[root ADR 0526](0526-table-styles-with-vertical-rules.md) は、表のスタイルを `@table-style` で指定する。
原稿の次の対象を見ればスタイルの種類が分かるので、v1.0.0 の文法として `@style` への統合を提案する。

## 調査した事項

現行では `@style` は段落のスタイルを扱うほか、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) の `@path` に線のスタイルを当てる。
`@table-style` は表の属性であり、`@style` の本体には段落をいくつも置ける。
[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md) は、コマンド名を解決するときの上書きも扱う。

## 実装すること

組み込みのブロックコマンド `@style 名前` は、後続の対象が表なら表のスタイル、`@path` なら線のスタイル、段落なら段落スタイルとして名前を引く。
本文のインラインの `[style ...]` は今の文字スタイルを使う。
表とパスは一つの対象につける。
`:::` で囲った本体や字下げで明示した複数の段落は段落スタイルの本体として扱う。
表、パス、段落の混在を型の判定の根拠にはせず、明示本体に異なる種類が入ったらエラーとする。
名前が複数の表に存在しても、対象に応じた表だけを引く。
一つの対象に組み込みの `@style` を複数書いた場合は、既存の `@style` のまとまりと同じく二つ目以降の指定ごとに G02012 を出し、最後の指定を使う。
名前付き引数は対象の種類が認めるものだけを扱う。
名前と対象の検査は、既存の diagnostic が同じ原因を表すときは再利用する。

この判定はコマンド名が組み込みの `@style` に解決された箇所に限る。
v1.0.0 には `@table-style` を組み込みから外し、移行用の `golem fmt` は、組み込みに解決され、表を対象とする旧指定だけを変更する。
同一対象に両方がある箇所は自動変換せず、先に解消を求める。
LSP は対象が分かる箇所で対応する名前を補完する。

## 実装しないこと

設定ファイルの `[table-styles]` や `[line-styles]` を同じ表にすること。
関数やプラグインの同名コマンドを自動で書き換えること。

## 不変条件

- I1: 一つの `@style 名前` は、対象の種類に対応するスタイル表にある名前を引く。
- I2: 変換可能な単独の旧 `@table-style` 付きの表は、変換後にも同じ表のスタイルで組まれる。
- I3: 名前が組み込みに解決されないコマンドは、対象による切り替えも移行の書き換えも受けない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 段落と表の両方に同名のスタイル | それぞれ対応する種類を採る | I1 |
| 単独の `@table-style` 付きの表 | 変換後も同じ罫線とスタイル | I2 |
| 同名のプラグインコマンド | 既存の名前解決を使う | I3 |

## 受けいれ条件

なし。
振る舞いは自動のテストで確かめる。

## テスト設計

テスト名は `root ADR 0542` と、確かめる不変条件か受けいれ条件の番号で始める。

golem-eval に段落、表、パスと明示本体の検査を足す。
golem-fmt に単独の旧指定と衝突する旧指定の I2 と I3、golem-lsp に対象ごとの補完を足す。
代表の原稿は変換前後の表とパスの出力を比較する。

## トレードオフ

対象の種類が分かるまで同名のスタイルを選べない。
名前を種類で修飾する書き方もあるが、この案は対象と一緒に読める箇所で入力の重複を減らす。

## 参考文献

- [root ADR 0459](0459-take-the-next-block-as-the-body-without-indentation.md)
- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
- [root ADR 0526](0526-table-styles-with-vertical-rules.md)
