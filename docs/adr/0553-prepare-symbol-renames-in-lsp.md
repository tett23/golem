# ADR 0553: LSP で名前を変更できる位置を事前に返す

Status: accepted-pending

## 文脈

Aleph は、右クリックした名前を改名できるか、新しい名前を尋ねる前に知りたい。

## 調査した事項

- Golem は `prepareRename` を提供せず、Aleph は名前らしい文字列を見つけて改名項目を出す。[Aleph ADR 0132](https://github.com/tett23/aleph/blob/a2dc689/docs/adr/0132-expose-lsp-symbol-operations-in-context-menus.md)
- Golem は改名操作の対象を、文書、位置、名前の解決先から判定している。[改名リクエストの処理](../../modules/golem-lsp/src/Golem/Lsp/Server.hs)

## 実装すること

Golem LSP は、初期化時に `textDocument.rename.prepareSupport` を通知したクライアントに `renameProvider.prepareProvider` を返し、`textDocument/prepareRename` を受ける。
対象の名前が改名できる場合は、その名前が占める範囲と現在の表記を `range` と `placeholder` で返す。
対象がなければ `null` を返す。
範囲は接続時に決めた位置エンコーディングで表す。

事前確認と `textDocument/rename` は、位置から対象の名前を解決する処理を共有する。
`.gm` と Emet の改名対象に適用し、設定ファイルなどに改名対象が増えたときも同じ規則を使う。
新しい名前の形式、衝突、改名時点の文書の状態は、`rename` で検査する。

## 実装しないこと

新しい名前を受け取る前に、個別の新しい名前への改名が成功することを保証する機能。

## 不変条件

- `I1`: 正常応答の範囲と表記は、同じ文書状態で改名が対象とする一つの名前に一致する。
- `I2`: 現在の位置で改名対象を特定できない場合は、名前や範囲を返さない。
- `I3`: 事前確認の成功後も、改名は新しい名前と最新の文書を検査する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `ns.price` の `price` | `price` の範囲と表記 | I1 |
| 空白、組み込み、解決不能な名前 | `null` | I2 |
| 事前確認後に衝突する名前で改名 | 改名を拒否 | I3 |

## 受けいれ条件

- `A1`: `.gm` と Emet の改名対象の上で、エディタがメニュー表示前に有効範囲を取得できる。

## テスト設計

`root ADR 0553 I1, I2, A1` は、宣言と参照のほか、同じ行に補助平面の文字を含む入力を使う。
`root ADR 0553 I3` は、事前確認の後に編集中の文書を変える場合と、衝突する新しい名前を送る場合を調べる。

## トレードオフ

事前確認と改名を別々の要求にすることで、メニューの時点で対象を判断し、新しい名前が得られてから衝突を検査できる。

## 参考文献

- [LSP 3.17 の Prepare Rename Request](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/rename.md#prepare-rename-request-)
