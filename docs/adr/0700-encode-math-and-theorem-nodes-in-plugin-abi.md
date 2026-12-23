# ADR 0700: 数式と定理の意味論 IR をプラグイン ABI に載せる

Status: superseded [{"part":"インライン数式のタグ","by":["docs/adr/0723-assign-free-cbor-tag-to-inline-math.md"]},{"part":"段落の中の数式と続きの段落の CBOR","by":["docs/adr/0783-keep-a-paragraph-through-display-math.md"],"kind":"supplement"}]

## 文脈

[root ADR 0639](0639-math-notation-ir-and-packages.md) と [root ADR 0641](0641-theorems-and-number-formats.md) は、数式と定理の頭書きを意味論 IR に足す。
数式の原文と展開済みの構文木を、ホスト、Emet、WASM プラグインの間で保つには、CBOR のタグと各欄の表現を合わせる必要がある。

## 調査した事項

`main` の `c292eb12d` では、インラインのタグ 31 から 35 までを、手動カーン、異体字セレクター、CID、OpenType 機能、フォントの軸が使っている。
数式の ADR が例に挙げた 31 から 33 はこの範囲に入る。
同じコミットのブロック本体のタグは 18 までである。
CDDL は、直和型を先頭にタグを持つ配列で表し、タグを再利用しないと定めている。

`main` のプラグイン ABI は 9、到達できる直近の公開タグ `v0.1.0-rc4` のプラグイン ABI は 8 である。
[root ADR 0052](0052-plugin-abi-version-bump-rule.md) は、直近の公開タグから ABI が変わった場合に、版を一つ上げると定めている。

## 実装すること

インライン数式にタグ 36、ディスプレイ数式にタグ 37、定理の頭書きを持つ段落にタグ 38 を割り当てる。
タグ 36 はインラインに置き、37 と 38 はブロック本体に置く。
ブロックの位置、ラベル、言語は外側の既存の共通欄を使う。
既存のタグと配列の欄順は維持する。

数式の原文と展開済みの構文木は別の欄に置く。
ディスプレイ数式はブロック全体の原文に加え、各行に原稿の位置、表示用の行の原文と、列順の展開済み構文木を持つ。
行の原文と列の組み立ては [root ADR 0702](0702-preserve-display-math-rows-and-columns.md) に従う。
定理の頭書きにはスタイル名、語、書式適用後の番号と、証明終記を出す設定を置く。
Emet と Rust のプラグイン SDK では、それぞれの値を型付きで表す。
同じ CDDL に従ってホストと SDK のエンコーダーとデコーダーを更新する。

ABI の版は [root ADR 0052](0052-plugin-abi-version-bump-rule.md) に従い、実装を取り込むときの直近の公開タグを基準に決める。
直近の公開タグが ABI 8 の間は、現在の ABI 9 を使う。

## 型とデータ構造

欄名を省いた配列は、左から順に読む。
`span`、`style-ref` と `inlines` は既存の CDDL の型を使う。
数式の構文木の最初の整数は `math-expr` 内のタグである。

```cddl
math-inline = [36, span, source: tstr, math-expr]
math-block-body = [37, source: tstr, environment: tstr, rows: [+ math-row]]
math-row = [span, source: tstr, cells: [+ math-expr], numbered: bool,
            tag: tstr / null, label: tstr / null]
math-expr = [0, atom: tstr]
          / [1, parts: [* math-expr]]
          / [2, operation: tstr, args: [* math-expr]]
          / [3, base: math-expr, sub: math-expr / null, sup: math-expr / null]
          / [4, environment: tstr, rows: [* [* math-expr]]]
theorem-body = [38, style: style-ref, theorem-head, inlines]
theorem-head = [name: tstr, number: tstr / null, qed: bool]
```

## 実装しないこと

数式の記法、表示する番号の計算、定理と証明終記の組み方は、採択済みの ADR に従う。

## 不変条件

- I1: 既存の意味論 IR をエンコードしたときの各節点のバイト列は一致する。
- I2: ホスト、Emet、Rust SDK の往復で、数式の原文、各行の原文と位置、列順の構文木、行の採番情報、定理の頭書きと段落を保つ。
- I3: タグ 36 から 38 は対応する直和型でのみ有効で、配列の長さや型が違う値は受理しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 手動カーンと異体字を含む既存の段落 | タグ 31 と 32 を含む従来の節点と一致する | I1 |
| 上付きだけを持つ式と明示的な番号を持つ式 | 空の下付きと設定された番号を各欄に保つ | I2 |
| マクロ、空の列、明示的な番号を含む複数行の `align` | 行の原文と位置、展開後の列と空の列、採番情報を往復する | I2 |
| 番号を持たない定理の段落 | 番号を `null` として往復する | I2 |
| ブロック本体に現れるタグ 36、演算子名の欄が整数の構文木 | 無効な意味論 IR として拒む | I3 |

## 受けいれ条件

- A1: I1 から I3 のテストと `scripts/ci/abi-version.sh` が通る。
- A2: CDDL と SDK の利用者向け文書に、三つの節点と対応する ABI の版が載る。

## テスト設計

`root ADR 0700 I1: preserve existing document nodes` では、タグ 31 から 35 を持つ既存の fixture のエンコードを照合する。
`root ADR 0700 I2: round trip math and theorem nodes across SDKs` では、同じ CBOR をホストと SDK の両方で読み書きし、Emet の変換を往復した意味論 IR も照合する。
複数行の `align` では、表示用の行の原文、空の列、展開後の列とタグが変わらないことを確かめる。
`root ADR 0700 I3: reject malformed math and theorem nodes` では、タグの配置、欠けた欄、型の違う構文木を検査する。
A2 ではメンテナーが CDDL の欄と SDK の公開型を照合する。

## トレードオフ

数式の構文木を公開 ABI の一部にするため、構文木の互換性はプラグイン ABI の規則で管理する。
原文と構文木を別々に持つことで、プラグインは原文の保存と構文の変換を独立に行える。

## 参考文献

- [root ADR 0639](0639-math-notation-ir-and-packages.md) の「データ構造」と「型とデータ構造」。
- [root ADR 0641](0641-theorems-and-number-formats.md) の「定理の段落」と「型とデータ構造」。
- [root ADR 0702](0702-preserve-display-math-rows-and-columns.md) の行と列の作り方。
- [root ADR 0052](0052-plugin-abi-version-bump-rule.md) の ABI の版を決める規則。
- Golem の `c292eb12d` の [CDDL](https://github.com/tett23/golem/blob/c292eb12d6bb1aeae3eeadc79fba0297ca1bd81f/modules/golem-doc/schema/golem-doc.cddl) と [Rust SDK の IR](https://github.com/tett23/golem/blob/c292eb12d6bb1aeae3eeadc79fba0297ca1bd81f/plugins/golem-plugin-sdk/src/ir.rs)。
