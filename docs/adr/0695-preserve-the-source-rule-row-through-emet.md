# ADR 0695: Emet を通した表で原稿の区切り行を保持する

Status: accepted-pending

## 文脈

原稿の表を残す Emet のフィルタを通すと、表のエラーが示す行番号が変わる。
フィルタを通す前と同じ表の行を、原稿から探せるようにする。

## 調査した事項

[root ADR 0637](https://github.com/tett23/golem/blob/633dbcd93dcfcce5887e0fcccc42eaaa8430faa9/docs/adr/0637-number-table-rows-in-diagnostics-as-written.md) は、パイプで書く表の見出しと本体の間にある区切り行を `tableRuleRow` に記録する。
組版の G07042 と G07163 は、この値も使って原稿どおりに表の行を数える。
今の Emet は入力の表のスタイル名をホストに保持するが、`tableRuleRow` は復元せず、出力を常に `False` にする。
縦中横フィルタのテストでは、入力をそのまま返す場合にも、隣の段落だけを書き換える場合にも、表の `tableRuleRow` が `True` から `False` になった。

## 実装すること

Emet の入力から持ち越した表では、Emet の型に公開していない表のスタイル名とともに、`tableRuleRow` をホストの付帯情報に保持する。
出力を意味論 IR に戻すときは、入力の表から持ち越した付帯情報を復元する。
`Block.inherit` で入力の表の付帯情報を引き継いだ場合も復元する。
入力の表の付帯情報を持たない新しい表の値は `False` とする。
この決定は [root ADR 0637](https://github.com/tett23/golem/blob/633dbcd93dcfcce5887e0fcccc42eaaa8430faa9/docs/adr/0637-number-table-rows-in-diagnostics-as-written.md) の Emet から返る表の扱いを更新する。

## 実装しないこと

Emet の表の公開型、WASM プラグインの CBOR、表の行を数える式は従来の仕様に従う。

## 不変条件

- I1: Emet の出力が入力から持ち越した表では、原稿の区切り行の有無と表のスタイル名を保持する。
- I2: Emet で新しく組み立てた表では、原稿の区切り行を数えない。

## 受けいれ条件

- A1: I1 と I2 のテストが通る。

## テスト設計

`root ADR 0695 I1: keep an input table's rule row` で、入力の表をそのまま持ち越し、`tableRuleRow` とスタイル名を照合する。
[root ADR 0694](0694-add-a-vertical-only-emet-digit-tcy-filter.md) の見本でも、横組みと、縦組みで隣の段落だけを書き換えた場合の両方で値を照合する。
`root ADR 0695 I2: a new Emet table has no source rule row` で、新規の表の `tableRuleRow` が `False` になることを確かめる。

## トレードオフ

表の行番号に必要な情報をホストが引き継ぐと、フィルタが既存の表を残すだけで原稿の区切り行も保持される。
フィルタが表を新しく組み立てたときは、原稿にあった行の数を引き継がない。

## 参考文献

- [root ADR 0637](https://github.com/tett23/golem/blob/633dbcd93dcfcce5887e0fcccc42eaaa8430faa9/docs/adr/0637-number-table-rows-in-diagnostics-as-written.md)。
- `modules/golem-emet/src/Golem/Emet/IR.hs` の `encodeBlock`、`blockD` と `tableD`。
