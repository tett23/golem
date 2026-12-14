# ADR 0694: Emet のフィルタで縦組みの算用数字に縦中横を当てる

Status: accepted-pending

## 文脈

縦組みの本文に書いた二桁の算用数字を、原稿に個別の指定を加えず縦中横にしたい。
数の表記を変えずに、書字方向に応じて処理を選ぶ Emet のフィルタを見本に加える。

## 調査した事項

[root ADR 0128](0128-auto-tcy-filter.md) の WASM フィルタは、短い算用数字と指定された記号を縦中横にする。
横組みでは意味論 IR をそのまま返す。
Golem の Emet には `Blocks -> Blocks` のフィルタと、[root ADR 0614](https://github.com/tett23/golem/blob/633dbcd93dcfcce5887e0fcccc42eaaa8430faa9/docs/adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md) の `Setting.writingMode` がある。
`Inline.tcy` は渡された文字列を縦中横のノードにする。

## 実装すること

Emet の見本に、公開名 `auto-tcy-digits` のフィルタを加える。
書き手は `manifest.toml` の `[[filters]]` に `function`、`filter = "auto-tcy-digits"` と対象の `files` を指定する。
フィルタは `Setting.writingMode` が `Vertical` の場合に処理し、`Horizontal` では受け取ったブロックをそのまま返す。
入力の表の区切り行も保つため、[root ADR 0695](0695-preserve-the-source-rule-row-through-emet.md) を適用する。

対象は、一つのテキストノードだけを本文に持つ最上位の段落とする。
この段落にある独立した ASCII 数字二桁を、同じ文字列を持つ `Inline.tcy` に移す。
段落スタイルとそのキー、段落の原稿位置、ラベル、言語、および残りのテキストを保つ。
ASCII の英数字と `_`、`.`、`,`、`:`、`/`、`+`、`-`、`%`、全角数字が連なる範囲を一つの候補として読む。
候補全体が ASCII 数字二桁の場合に縦中横にする。

既存の WASM フィルタを使うプロジェクトには、今のフィルタを適用する。
Emet の見本の名前を指定したプロジェクトに、この ADR の範囲を適用する。

## 実装しないこと

一桁と三桁以上の数、記号の並び、装飾をまたぐ数字、見出し、表のセル、注、コードの書き換えは対象外とする。
桁数と対象の記号を設定できる WASM フィルタの互換実装は対象外とする。

## 不変条件

- I1: 横組みでは出力のブロックが入力と等しい。
- I2: 縦組みの対象の段落では、条件に合う二桁が同じ字列の縦中横になり、周りの文字と段落の属性が保たれる。
- I3: 条件に合わない数、対象外のブロックと既存の縦中横は変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 横組みの `第12回` | 元のテキストと等しい | I1 |
| 縦組みの `第12回、09巻` | `12` と `09` が縦中横になる | I2 |
| 縦組みの `1、123、3.14、x86、2026/12、12時30分` | `12時30分` の `12` と `30` に当たる | I2, I3 |
| コードや見出しの `12` と、装飾をまたぐ数字 | 入力と等しい | I3 |

## 受けいれ条件

- A1: I1 から I3 のテストが通る。
- A2: 横組みと縦組みの設定で見本を組み、HTML または意味論 IR で縦中横になった箇所を比較する。

## テスト設計

`root ADR 0694 I1: horizontal leaves the document unchanged` で横組みのブロックを比較する。
`root ADR 0694 I2, I3: only isolated two-digit text in vertical prose` で、先頭のゼロ、日付、小数、長い数、既存の縦中横を検査する。

## トレードオフ

境界の情報が確実に読める一つのテキストノードに対象を絞る。
インラインの装飾がある段落にも適用するには、ノードをまたいだ隣接の規則を定める必要がある。

## 参考文献

- [root ADR 0128](0128-auto-tcy-filter.md)。WASM の見本と書字方向。
- [root ADR 0614](https://github.com/tett23/golem/blob/633dbcd93dcfcce5887e0fcccc42eaaa8430faa9/docs/adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)。`Setting.writingMode`。
- [golem-emet の仕様](../golem-emet/specifications.md)。`pub filter`、`Golem.Setting`、`Inline.tcy`。
