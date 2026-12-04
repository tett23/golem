# ADR 0552: 原稿の import 名前空間を改名する

Status: accepted-pending

## 文脈

`.gm` の `@import functions.emet * as numbers` で名前空間を変更したい。
宣言と参照を一緒に更新できれば、書き手が修正箇所を手で探さずに済む。

## 調査した事項

- Aleph 側の検証では、列挙 import の `{ total as sum }` の `sum` は改名でき、`* as numbers` の `numbers` は宣言と参照のどちらからも改名を拒まれた。[Aleph ADR 0132](https://github.com/tett23/aleph/blob/a2dc689/docs/adr/0132-expose-lsp-symbol-operations-in-context-menus.md)
- 現行の改名処理は、Emet の名前、組版用の値、列挙 import の別名、`@set` の変数、ラベルを扱う。名前空間用の処理はない。[改名リクエストの処理](../../modules/golem-lsp/src/Golem/Lsp/Server.hs)

## 実装すること

`textDocument/rename` は、`@import … * as numbers` の `numbers` を名前空間の宣言として扱う。
`numbers.total` や `numbers.amount` の `numbers` からも、同じ宣言を対象にできる。
解決先がその宣言である名前空間の参照と宣言の範囲だけを、一つの `WorkspaceEdit` に入れる。
原稿の式やコマンドに加え、同じ宣言に解決される設定内の参照があれば編集に含める。

新しい名前は原稿の名前空間として有効でなければならない。
同じ有効範囲の名前と重なる場合や、改名前後で他の参照の解決先が変わる場合は、理由を返して操作を拒む。
宣言を一意に解決できない場合や、書き換えるべき参照をすべて検証できない場合も、操作を拒む。

## 実装しないこと

名前空間が公開するメンバー名や、取り込み先のファイル名の変更。

## 不変条件

- `I1`: 成功した改名は、選択した宣言とその宣言に解決された名前空間の参照だけを書き換える。
- `I2`: 衝突や解決先の変化を生む改名は、編集を返さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `numbers.total` の `numbers` を改名 | 宣言と同じ名前空間の参照だけを更新 | I1 |
| 別ファイルに同名の名前空間がある | 別ファイルの独立した宣言と参照を保持 | I1 |
| 同じ有効範囲に新しい名前がある | 理由を返し、編集は空 | I2 |

## 受けいれ条件

- `A1`: 宣言と参照のどちらからでも同じ改名結果を得る。

## テスト設計

`root ADR 0552 I1, A1` は、宣言、式の呼び出し、変数の参照、別ファイルの同名の宣言を含むプロジェクトを使う。
`root ADR 0552 I2` は、予約名、衝突、解決不能の応答と編集の有無を確かめる。

## トレードオフ

解決先を検証できない原稿では、一部の参照を更新するよりも操作全体を拒む。

## 参考文献

- [root ADR 0454](0454-rename-set-variables-in-the-language-server.md)
- [root ADR 0458](0458-rename-listed-imports-with-as.md)
