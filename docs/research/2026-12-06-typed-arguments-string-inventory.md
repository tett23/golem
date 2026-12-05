# 原稿、設定、Emet が文字列で扱う指定

2026-12-06 に Golem の `6df33a15d` と、当時の [root ADR 0582](../adr/0582-inline-glyph-and-font-controls.md) の提案を照合した。
値をフォントや媒体によって変わりうるかではなく、利用者が候補を宣言できるかと、字面そのものが入力かで区分した。

## 原稿の命令と式

[原稿の AST](../../modules/golem-parser/src/Golem/Parser/AST.hs) は、命令の裸の語と引用符付き文字列を別に読み、式の文字列は `EString` とする。
[インライン評価](../../modules/golem-eval/src/Golem/Eval/File/Inline.hs) の `nameArg` は、裸の語と引用符付き文字列をどちらも `Text` に写す。

| 区分 | 調べた箇所と例 |
| --- | --- |
| 閉じた選択肢 | `[kenten]` の `shape`、`[number-text]` の `style`、`[index]` の `range`、`@page-break` の `recto` と `verso`、`@table` の `format`、`@figure` の `caption-position` と `align`。 [組み込み命令](../../modules/golem-eval/src/Golem/Eval/Builtin.hs) [ブロック評価](../../modules/golem-eval/src/Golem/Eval/File/Block.hs) |
| 利用者が宣言する名前 | `[style]` の文字スタイル、`[color]` のスウォッチ、`@style` の段落や表やパスのスタイル、`@master`、`@frame` のフレーム名、`@separator`、`@style-def` の宣言名。 `@path fill="gradient:名前"` は塗りの種類と名前を一つの文字列で持つ。 [スタイル評価](../../modules/golem-eval/src/Golem/Eval/Settings.hs) [パスの評価](../../modules/golem-eval/src/Golem/Eval/Paths.hs) |
| 本文や外部の名前 | 題、キャプション、代替テキスト、URL、パス、正規表現、フォントの `display-name`、`fvar` のインスタンス名。 `@frame` の変数名とマニフェストの変数は、スタイル参照とは別の名前である。 |

`git ls-files -z -- examples manual manual-dev samples` の対象には `.gm` が 135 ファイル、`.toml` が 94 ファイルあった。
基本名 `manifest.toml` と `style.toml` はそれぞれ 45 ファイルである。
同じ範囲の原稿で、行頭の `@style` は 2,890 出現、`[style …]` は 340 出現、`[color …]` は 5 出現、`@style-def` は 8 出現だった。
これは命令の字面の数で、解説中の記法例を含む。

## TOML の設定

style のスキーマで `enum` と `ref` の呼び出しを字面で数えると、式位置はそれぞれ 62 と 51 あった。
参照が指定できる名前空間は 10 種類あり、名前付きグラデーション、区切り、レイアウト値には `NNamed Nothing` で定義する箇所もあった。
マニフェストの文字列補完は 11 分岐あり、うち 2 分岐は diagnostic コード、残る 9 分岐は値の選択だった。
TOML の値型には Symbol と代数的データ型がない。 [style のスキーマ](../../modules/golem-project/src/Golem/Project/Style/Schema.hs) [TOML スキーマ](../../modules/golem-project/src/Golem/Project/TomlSchema.hs) [マニフェスト](../../modules/golem-project/src/Golem/Project/Manifest.hs) [TOML v1.0.0](https://toml.io/en/v1.0.0#keyvalue-pair)

## Emet の型と IR

Emet は直和と直積、型引数、レコード、構築子パターンと網羅性検査を持つ。
組み込みの `Alignment`、`Wrap`、`BreakKind`、`PageControl`、`NumberStyle`、`RefKind` はデータ型である。
`.gm` と Emet をまたぐ引数は、現在は `Nat`、`Int`、`Rat`、`Bool`、`String` とこれらのリストに限る。 [Emet の文法](../../modules/golem-emet/grammar/Emet.hpeg) [組み込み型](../../modules/golem-emet/src/Golem/Emet/Builtins.hs) [`.gm` との境界](../../modules/golem-emet/src/Golem/Emet/Gm.hs)

| 区分 | 調べた箇所と例 |
| --- | --- |
| 閉じた選択肢 | `Inline.Kenten` の形、`Inline.Locator` のラベル、`Block.PathDeclared` と `PathPainted` の単位と横位置の基準。 |
| スタイルの参照 | `Inline.Color`、`Inline.CharStyle`、`Block.Paragraph`、`Block.KeyedParagraph`、表セルの段落スタイル、フレームや区切り、パスの線スタイルとグラデーション。 `Layout.SolidFill`、`Layout.GradientFill`、`Layout.Stroke` も名前の欄を `String` として受ける。 |
| 利用者入力の文字列 | `Layout.Drawing` の代替テキスト、公開命令の別名、図版と書誌データのパス、パスデータ。 |

`git ls-files '*.emet'` は 47 ファイルを返した。
`git grep -o -E '"ink-[0-9a-f]{6}"' -- 'examples/emet-generative-art/functions/*.emet'` の結果は 143 出現、105 種類である。
この見本ではリテラルと一緒に、色を選ぶ補助関数とリストの型も移行する必要がある。 [作品の関数](../../examples/emet-generative-art/functions/gallery.emet) [図形の補助関数](../../examples/emet-generative-art/functions/shape.emet)

## フォント、文法、公開境界

OpenType のタグは 4 文字で、フォントが拡張できる。
機能の値は有効、無効、候補番号を区別できる。
フォントの `fvar` インスタンス名はフォントが外部から与える文字列である。 [仕様書の OpenType 機能](../specifications.md#opentype-の機能) [root ADR 0358](../adr/0358-font-instance-selection.md)

Emet では `:` はリストの cons と条件式で使う。
原稿では散文スロットと連想配列の区切りに使う。
LSP は文書のスタイル参照の多くを `Word` から取り出し、TOML ではスキーマの型と名前空間を使う。
文書 IR の既存の CBOR は多くの名前をテキストとして運ぶ。
パーサーと実行時の型を追加する際も、既存の wire 表現に写せる値は同じ CBOR を使える。 [原稿の文法](../../modules/golem-parser/grammar/Golem.hpeg) [LSP の機能](../../modules/golem-lsp/src/Golem/Lsp/Features.hs) [文書 IR の CBOR](../../modules/golem-doc/src/Golem/Doc/Cbor.hs)
