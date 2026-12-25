# ADR 0803: PDF の描画命令の構築子に、ほかと重ならない名前を付ける

Status: accepted-pending

## 文脈

Golem は、`.emet` の関数が使う型と関数を、`golem::types`、`golem::inline`、`golem::layout`、`golem::pdf` などのモジュールで渡す。
`import golem_host` と書いたファイルと、`golem::` の import を書かないファイルには、この全部が修飾なしで見える。

ところが、`golem::pdf` の描画命令の構築子のうち六つは、ほかのモジュールの構築子と同じ名前である。
Emet は後から取り込んだ `golem::pdf` のものを選ぶので、もう一方の構築子は書けない。
とくに、原稿の行の余白を埋める `Fill` には代わりの関数も無く、普通の書き方の `.emet` からは作れない。

本 ADR は、`golem::pdf` の六つの構築子の名前を変えて、重なりをなくす。

## 調査した事項

golem の `3422a7ce4` のコードと、同じコミットの `golem` で調べた。
「通る」は、その `.emet` を呼ぶ小さい本の `golem build --target text` が終了コード 0 で終わったことを指す。

### 重なる名前

[prelude](https://github.com/tett23/golem/blob/3422a7ce4b88891417b2cc5e44cbc0dfe0792352/modules/golem-emet/src/Golem/Emet/Embed/Prelude.hs) の全モジュールの構築子を比べた。
重なるのは次の六つだけで、型の名前に重なりは無い。

| 構築子 | `golem::pdf` の `Operator` のほかの持ち主 |
| --- | --- |
| `Fill` | `golem::types` の `Inline`（行の余白を埋める） |
| `Stroke` | `golem::layout` の `Stroke`（線の色と幅） |
| `MoveTo`、`LineTo`、`CurveTo`、`ClosePath` | `golem::layout` の `Segment`（図版のパス） |

### 起きること

| 書いたもの | 結果 |
| --- | --- |
| `import golem_host` で、`Inlines` に `[Fill]` | `expected Inline, found Operator` |
| `import golem_host` で、`Segment` のリストに `MoveTo 0 0` | `expected Segment, found Operator` |
| `import golem_host` で、図版の線に `Stroke :black 1` | `cannot apply non-function of type Operator` |
| `import golem_host` で、PDF の命令に `Stroke` | 型検査を通り、実行時に `E06104: cannot convert CBOR value to EmbedValue` |
| `import golem_host` で、PDF の命令に `Fill`、`MoveTo`、`LineTo`、`CurveTo`、`ClosePath` | 通る |
| `golem::pdf` のほかのモジュールだけを並べ、`Inlines` に `[Fill]` | 通る |

構築子を `pdf::MoveTo` のように修飾して選ぶことはできず、`unsupported qualified symbol` になる。
一方、小文字の関数は `layout::moveTo`、`pdf::moveTo` のように選べる。

| 名前 | 重なる側の関数 | PDF の側の関数 |
| --- | --- | --- |
| `Fill` | 無い | 無い |
| `Stroke`、`MoveTo`、`LineTo` | ある | ある |
| `CurveTo`、`ClosePath` | ある | 無い |

関数はパターンに書けないので、`case` で行の `Fill` や図版の `MoveTo` を見分けることはできない。

### 使われかた

名前を使うファイルの数を、`.emet` で数えた。

| 場所 | `.emet` の数 | 六つの名前を使うファイル | そのうち PDF の命令として使うもの |
| --- | --- | --- | --- |
| golem の `samples` | 131 | 6 | 0 |
| golem の `extensions`（同梱のプラグイン） | 21 | 0 | 0 |
| golem の `manual`、`examples` などの残り | 43 | 0 | 0 |
| 利用者の原稿のリポジトリ二つ | 31 | 29 | 0 |

- `samples` の 6 件は、すべて `samples/emet-generative-art` にある。図版のパスを書いており、`import golem::layout::*` で `golem::pdf` を避けている。
- 原稿の 29 件は、旧記法のまま `Layout.MoveTo` などを使う。`golem migrate` で今の記法に移すと、この重なりに当たる。
- PDF の命令の列（`Program`）を返す関数は、数えた `.emet` に一つも無い。使うのは golem のテスト（`modules/golem-driver/test/PathDrawingSpec.hs`）だけである。

## 実装すること

1. **六つの構築子の名前を変える。** `golem::pdf` の `Operator` の `MoveTo`、`LineTo`、`CurveTo`、`ClosePath`、`Stroke`、`Fill` を、`PdfMoveTo`、`PdfLineTo`、`PdfCurveTo`、`PdfClosePath`、`PdfStroke`、`PdfFill` にする。型と引数は変えない。
2. **値を読む側を合わせる。** `Golem.Emet.IR` の `decodePdfProgram` が読む構築子の名前を、同じく変える。旧い名前は受けない。
3. **重なりをテストで禁じる。** `golem_host` が修飾なしで見せる構築子どうし、型どうしの名前が重なったら、テストを落とす。
4. **文書を直す。** `docs/specifications.md` には PDF の描画命令の説明が二つある。`MoveTo`、`Stroke`、`Fill` などを並べた段落は、六つの名前を変える。`Pdf.FillPath`、`Pdf.StrokePath` などを使う「Emet が返す PDF の描画命令」の節は、今の prelude に無い名前なので、表ごと書き直す。

`pdf::moveTo`、`pdf::lineTo`、`pdf::stroke` の関数は、名前も型も変えない。

`Pdf` を頭に付ける形は、`golem::setting` の `SettingKanji` と同じ付け方である。

## 実装しないこと

- 重なっていないほかの描画命令（`Rect`、`Clip`、`FillStroke` など）の名前は変えない。
- 旧い名前の別名を残さない。別名を残すと、重なりも残る。
- 利用者が宣言した型や構築子と、`golem_host` の名前の重なりは扱わない。
- Emet に、構築子を修飾して書く記法は足さない。

## 不変条件

- I1: `golem_host` が修飾なしで見せるどの二つのモジュールの間でも、構築子の名前は重ならず、型の名前も重ならない。
- I2: `golem_host` の下で、六つの旧い名前と六つの新しい名前は、それぞれただ一つの型の構築子として `loadEntry` を通る。
- I3: `Operator` のどの構築子でも、それを含む正しい `Program` は、`import golem_host` でも `import golem::pdf::*` でも、同じ描画命令に読まれる。

| 入力（`import golem_host`） | 期待 | 不変条件 |
| --- | --- | --- |
| `Inlines` に `[Fill]` | 行の余白を埋める `Fill` | I2 |
| 図版に `[MoveTo 0 0, LineTo 5 5, ClosePath]` と `Stroke :key 1` | 図版のパスと線 | I2 |
| `Program` に `[Rect 0 0 5 5, PdfStroke]` | PDF の `S` | I3 |
| `Program` に `[Rect 0 0 5 5, Fill]` | 型の誤り | I2 |
| 空の `Program` | 何も描かない | I3 |

## 受けいれ条件

- A1: `samples/emet-generative-art` の PDF は、変更の前と同じである（ファイルの識別子を除く）。
- A2: 上の「起きること」の表の、はじめの三つの入力が、`import golem_host` のままで通る。

## テスト設計

- I1 は `modules/golem-emet/test/EmbedSpec.hs` で、prelude の各モジュールから型と構築子の名前を集めて比べる。
- I2 は同じファイルで、名前ごとに最小の `.emet` を `loadEntry` に通す。
- I3 と A2 は `modules/golem-driver/test/PathDrawingSpec.hs` に足し、今ある PDF の命令のテストの名前も新しい構築子に直す。
- A1 は、実装の PR で一度、前後の PDF を比べて記録する。

## トレードオフ

| 案 | 壊れる既存の `.emet` | 利点 | 欠点 |
| --- | --- | --- | --- |
| a. PDF の六つの名前を変える（採る） | 0 件 | 重なりがなくなり、どの import の書き方でも同じ意味になる。PDF の命令も `golem_host` で書ける | PDF の命令だけ、名前に `Pdf` の付くものと付かないものが混じる |
| b. `golem::pdf` を `golem_host` と自動の取り込みから外す | 0 件 | 構築子の名前が短いまま残る | PDF の命令を書く人は、使うモジュールを全部並べる必要がある。`golem::pdf` と `golem::layout` を両方取り込むと、同じ重なりが残る |
| c. `golem::pdf` を先に取り込み、ほかを勝たせる | 0 件 | 変更が一行で済む | PDF の側の構築子が書けなくなり、関数の無い `Fill`、`CurveTo`、`ClosePath` は代わりも無い。並び順で意味が変わる仕組みが残る |
| d. c に加えて、足りない関数（`pdf::fill` など）を足し、PDF の側は関数で書く | 0 件 | 名前を変えずに、両方を書ける | PDF の構築子はパターンに書けない。`Fill` と書いたときの意味が、並び順で決まるままである |
| e. Emet に `pdf::Fill` の記法を足す | 0 件 | どの重なりも避けられる | Emet の文法と名前の解決を変えるので大きい。修飾なしの `Fill` は、別の決まりが要る |

数えた範囲では、どの案も既存の `.emet` を壊さない。
PDF の命令を書いた `.emet` がまだ無いためで、名前を変えるなら、使う本が出る前の今が最も安い。

そのため、直した後に重なりが残るかどうかで選んだ。
重なりを残さないのは案 a だけである。
案 e は案 a と両立するので、後から必要になれば足せる。

数えていないのは、手元に無い利用者の `.emet` である。
案 a で壊れる場合は型の誤りになり、黙って違う絵にはならない。

## 参考文献

- [root ADR 0580](0580-return-typed-pdf-drawing-operators-from-emet.md)
- [root ADR 0659](0659-embed-tett23-emet.md)
- [root ADR 0802](0802-keep-migrated-emet-loadable.md)
