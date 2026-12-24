# ADR 0790: 参考文献の式を CSL-JSON の `custom` に書く

Status: accepted-pending

## 文脈

縦組みの参考文献では、題の中の「SM」が横に寝る。
題に `[upright: SM]` と書いても、その字がそのまま紙面に出る。
書誌データは CSL-JSON であり、Golem は欄の値を字として読むためである。

書誌データは、文献管理ソフトやほかの組版の道具と共有する。
題の欄に Golem の記法を書けば、ほかの道具の出力に `[upright: SM]` が漏れる。
そこで、[root ADR 0789](0789-read-inline-markup-in-index-terms.md) の共通の決まりに従い、標準の欄は字のまま残し、式を別の場所に書く。

引用の `prefix` と `suffix` は、書誌データでなく原稿に直に書く文字である。
この ADR は、共通の決まりの 1 をこの二つにも当てる。

## 調査した事項

確かめたのは、main のコミット `14947a091` のソースと、手元の `golem 0.1.0-rc4` の出力である。

### 今の読み方と出力

- 題を `支配：[tcy: SM]の研究`、発行者を `社[注]` とすると、PDF、HTML、プレーンテキストのどれにもその字のまま出た。
- 一件は、字と URL と文字スタイルの列である（[Bibliography.hs の 55 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-bibliography/src/Golem/Bibliography.hs#L55)）。
  書式の片は欄の名前と字の組であり（[Formats.hs の 61 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-bibliography/src/Golem/Bibliography/Formats.hs#L61)）、引用の印の片も字だけを持つ（[Citation.hs の 25 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-doc/src/Golem/Doc/Citation.hs#L25-L32)）。
- 並べ替え、文献の言語の判定、括弧と句点の判定、URL の検出は、欄の字を使う。
- `prefix=[strong: 参]` は G02299 になる（[Inline.hs の 1955 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L1955)）。
  `prefix="[strong: 参]"` は字のまま出た。

### 同じ `id` の項目

`bibliography` に並べたファイルに同じ `id` があれば、後の項目が前の項目を丸ごと置き換える（[Evaluate.hs の 1382 行め](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-evaluate/src/Golem/Evaluate.hs#L1382)）。
後のファイルに `id` と `custom` だけの項目を置くと、`golem check` は何も報告せず、プレーンテキストの一覧は番号だけの `[1] ` になった。

### CSL-JSON の `custom`

CSL-JSON のスキーマは、項目に知らないキーを許さない（`additionalProperties: false`）。
その中で `custom` だけは、自由なキーと値を持つオブジェクトとして定義してある。
スキーマは、専用の欄が無い情報を置く場所だと説明している。
項目に必須のキーは、`type` と `id` である。

文献管理ソフトが、読み込みと書き出しで `custom` を保つかは確かめていない。

### 今あるデータ

リポジトリの約 27 の書誌データのうち、言葉の欄に `[` か `]` を含む項目は 0 件だった。
`prefix` と `suffix` の文字列に `[`、`]`、`\` を含む `.gm` も 0 件だった。
外部の書誌データと原稿は調べていない。

## 実装すること

### 式の書き場所

式は、項目の `custom.golem` に、標準の欄と同じ名前で書く。

```json
{
  "id": "konishi2021",
  "type": "article-journal",
  "title": "支配する技術・欲望される支配：SMをめぐるトラウマ研究に向けての試論",
  "custom": {
    "golem": {
      "title": "支配する技術・欲望される支配：[upright: SM]をめぐるトラウマ研究に向けての試論"
    }
  }
}
```

JSON の文字列なので、`\` は `[math: A \\cap B]` のように重ねる。

式を書ける欄は、次の言葉の欄とする。

- 題：`title`、`title-short`、`original-title`、`part-title`、`reviewed-title`、`volume-title`、`volume-title-short`、`event-title`
- 掲載先と叢書：`container-title`、`container-title-short`、`collection-title`
- 発行者と所蔵：`publisher`、`publisher-place`、`original-publisher`、`original-publisher-place`、`archive`、`archive-place`
- そのほか：`genre`、`medium`、`note`

ほかの欄の名前、文字列でない値、標準の側に字の無い欄の式は、エラー G03432 とする。

### 式の読み方

式は、そのプロジェクトの空の原稿に一段落として書いたときと同じに読む。
そのため、`style.toml` の文字スタイルと、[root ADR 0785](0785-declare-math-delimiters-in-plugins.md) の数式の区切りも適用される。
root [ADR 0789](0789-read-inline-markup-in-index-terms.md) が索引の語に禁じたインラインは、ここでも書けない。

読めない式と書けないインラインは、エラー G03431 とする。
位置は [G03108](../diagnostics/03.md#g03108) と同じく、`manifest.toml` の `bibliography` のそのファイルの値の始まりとする。
文言には、ファイル名、JSON Pointer、元のコードと文言を入れる。

```
manifest.toml:1:17: error[G03431]: 参考文献の式を読めません: refs.json（/3/custom/golem/title）: G02040 …
```

検査は、引用したかどうかによらず、すべての項目に当てる。

### 標準の欄との食い違い

式を `inlineText` で字に落とした結果が標準の欄と違えば、警告 G03433 を出し、標準の欄の字を組む。
書誌データを更新して題が変わると、古い式が残る。
並べ替えは新しい題を使うので、紙面を見ても食い違いに気づきにくい。
書誌の内容は標準の欄が決め、式は見た目だけを決める。

ただし、数式、`tikz`、黒塗り、空欄を含む式は、字に落とすと別の字になる。
これらを含む式は比べずに、式を組む。

### 式だけを書く補足の項目

キーが `id` と `custom` だけで、`custom.golem` を持つ項目は、補足の項目とする。
補足の項目は、それより前にある同じ `id` の項目の `custom.golem` に、欄ごとに足す。
同じ欄があれば、後の式を使う。

```toml
bibliography = ["references.json", "references.golem.json"]
```

```json
[{ "id": "konishi2021", "custom": { "golem": { "title": "支配する技術・欲望される支配：[upright: SM]をめぐるトラウマ研究に向けての試論" } } }]
```

この形なら、文献管理ソフトの書き出しで `references.json` を上書きしても、式は残る。
前に同じ `id` の項目が無ければ、エラー G03434 とする。
ほかの項目は、今と同じく前の項目を置き換える。

### 式を使う所と字を使う所

参考文献の一覧と、題などを差し込む引用の書式は、式を組む。
PDF、HTML、EPUB、Markdown の出力に当てる。

次の処理は、標準の欄の字を使う。

- 並べ替え、文献の区別、文献の言語の判定
- 括弧の重なりと末尾の句点の判定（[root ADR 0487](0487-warn-of-a-doubled-period-in-bibliography-entries.md)）
- 片の中の URL の検出（[root ADR 0626](0626-treat-doi-urls-of-bibliographies-as-urls.md)）
- プレーンテキスト、しおり、メタデータ

式を持つ欄に欄ごとの文字スタイルがあれば、式の外側に当てる。

### 引用の前置きと後置き

`cite` の `prefix` と `suffix` の値は、root [ADR 0789](0789-read-inline-markup-in-index-terms.md) の `sub` と同じに読む。
`prefix=[strong: 参]` と `prefix="[strong: 参照] "` のどちらも書ける。
値の頭と末尾の空白は、今と同じく残す。
書けないインラインと、数などの値は、今のコードの G02299 とする。

## 実装しないこと

- 標準の欄の `[` は、記法として読まない。
- 名前には式を書けない。
  名前は、姓と名の並べ替え、省略、ほかの著者の切り捨てに使い、見本の本に式の要る名前も無かった。
- 番号、日付、頁、URL、DOI には式を書けない。
- 原稿から書誌の欄を上書きするコマンドは足さない。
- 自動で立てる規則は作らない。理由は root [ADR 0789](0789-read-inline-markup-in-index-terms.md) に書いた。

## 型とデータ構造

```haskell
-- a は組む側のインライン。golem-bibliography は中身を見ない
data EntryPart a
  = EntryText !Text
  | EntryMarkup !Text ![a] -- 標準の欄の字と、組むインライン
  | EntryUrl !Text
  | EntryStyled !Text ![EntryPart a]

data BibliographyFragment a
  = BibliographyLiteral !Text
  | BibliographyField !Text !Text !(Maybe [a]) -- 欄の名前、標準の字、式
```

`CitePiece` には、字とインラインを持つ構築子 `CiteInlines !Text ![Inline]` を足す。
括弧などの判定は `EntryMarkup` と `CiteInlines` の字だけを見る。

## 不変条件

- I1: `custom.golem` の無い書誌データの出力と diagnostic は、今と同じである。
- I2: 標準の欄に書いた `[` と `]` は、出力に同じ字で出る。
- I3: 式を足しても、一覧の順、引用の番号、プレーンテキストの出力は変わらない。
- I4: 比べる式の字が標準の欄と違うとき、かつそのときに限り G03433 が出て、出力は式の無いときと等しい。
- I5: 補足の項目を別のファイルに書いた出力は、同じ式を元の項目に書いた出力に等しい。
- I6: G03431 から G03434 は、その項目を引用してもしなくても同じだけ出る。
- I7: `prefix` と `suffix` に式も `\` も無い引用の印は、空白を含めて今と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `custom` が空のオブジェクト | 今と同じ | I1 |
| 題が `社[注]` で式なし | `社[注]` と出る | I1, I2 |
| 題 `SM`、式 `[upright: SM]` | 縦組みで一字ずつ立つ。順は同じ | I3 |
| 題 `SM論`、式 `[upright: SM]` | `SM論` と出て G03433 | I4 |
| 題 `A∩B`、式 `[math: A \\cap B]` | 数式が出る。警告なし | I4 |
| `id` と `custom` だけの項目が後にある | 前の項目に式を足す | I5 |
| `id` と `custom` だけの項目が先頭にある | G03434 | I5, I6 |
| 引用しない項目の式が閉じていない | G03431 | I6 |
| `prefix="see "` | 末尾の空白が残る | I7 |

## 受けいれ条件

- A1: 見本 `samples/law-philosophy` の参考文献で、題の「SM」が一字ずつ立つ。
- A2: 題を差し込む引用の書式でも、同じ式が出る。
- A3: 式を足した見本の書誌データに、CSL-JSON のスキーマの新しい違反が無い。

## テスト設計

| テストの名前 | 確かめること |
| --- | --- |
| `root ADR 0790 I1: keep bibliographies without markup` | 既存の golden |
| `root ADR 0790 I2: keep brackets in standard fields` | すべての言葉の欄に `[` と `]` を置く |
| `root ADR 0790 I3: keep order and plain text` | 式の有無で比べる |
| `root ADR 0790 I4: fall back to the standard field` | 一致、不一致、数式を含む式 |
| `root ADR 0790 I5: add markup from a supplement` | 一つのファイルと二つのファイルを比べる |
| `root ADR 0790 I6: check items that are not cited` | 引用の有無で diagnostic を比べる |
| `root ADR 0790 I7: keep plain prefixes and suffixes` | 空白、空、語、引用符の値 |

## トレードオフ

同じ題を、標準の欄と式の二か所に書くことになる。
食い違いは G03433 で知らせるが、手間は残る。

標準の欄に直に書く案は、一か所で済む。
しかし、ほかの道具に記法が漏れ、既存のデータの `[` を書き直す必要もある。
ファイルごとに `markup = true` を付ける案は、既存のデータを守れるが、記法が漏れる点は変わらない。

citeproc-js は、欄の中の `<i>`、`<b>`、`<sup>`、`<sub>`、小型大文字、大文字と小文字の保護の六つのタグを読む。
この形はほかの道具とも共有できるが、縦中横、正立、ルビ、数式が無い。

題に全角の `ＳＭ` を書けば式は要らないが、書誌データの字が変わり、検索と照合に響く。

補足の項目は `type` を持たないので、そのファイルだけを見れば CSL-JSON のスキーマに合わない。
ほかの道具には、補足のファイルを渡さない。

## 参考文献

- Citation Style Language, CSL-JSON schema. https://github.com/citation-style-language/schema/blob/master/schemas/input/csl-data.json
- citeproc-js, HTML-like formatting tags. https://citeproc-js.readthedocs.io/en/latest/csl-json/markup.html
- RFC 6901, JavaScript Object Notation (JSON) Pointer. https://www.rfc-editor.org/rfc/rfc6901
