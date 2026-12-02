# ADR 0506: HTML と EPUB のキャプションと傍注にも段落の組み方を当てる

Status: accepted-pending

## 文脈

[root ADR 0367](0367-caption-sidenote-paragraphs.md) は、段落スタイル `caption` と `sidenote` の字下げ、`space-between`、`line-breaks` を、キャプションと傍注の本文の組み方に当てると決めた。
この決定は PDF だけで実装され、HTML と EPUB のキャプションと傍注には、書体と大きさだけが当たる。
同じ段落スタイルの同じキーが、PDF には当たり、HTML と EPUB には当たらない。

仕様書の「組版の自由」は、書き手が見た目を決められることを原則とする。
ロードマップの「HTML と EPUB のキャプションと傍注の段落の組み方」は、この食い違いを未決事項として挙げ、CSS にも出すかを決めるとしている。
この ADR は、CSS にも出すと決める。

## 調査した事項

origin/main（[8479903](https://github.com/tett23/golem/commit/84799037385f733d1d94a4cf5567d4baf5871c28)）で、次のことを確かめた。

### 仕様書

- `docs/specifications.md` の 4071 行は、PDF のキャプションと傍注の本文に、字下げ（`indent`、`first-line-indent`、`end-indent`）、`space-between`、`line-breaks` を適用すると書く。
- 同じファイルの 4095-4097 行は、PDF のキャプションの組み方を次のとおり定める。
  - キャプションの段落は段落ごとに行を改め、段落のあいだに `space-between` の数の行を空ける。
  - `line-breaks = "keep"` なら、原稿の改行と強制改行で行を分ける。
  - 傍注の本文は一つの段落で、強制改行を書けないので、`space-between` と `line-breaks` は傍注の組版を変えない。
- 4125 行からは、HTML と EPUB の CSS に、キャプションと傍注の `font` と `size` だけを書くと定める。
- `line-breaks` の値は `"join"` か `"keep"` である（3325 行）。
  `space-between` の値は、0 以上の整数行か、自由な配置では 0 以上の寸法である（3328 行）。

### PDF のキャプションの段落

図番号と区切りは、最初の段落の頭に付ける。
`title-format`（[root ADR 0463](0463-title-formats-for-numbered-headings-and-captions.md)）があれば、書式の `{title}` の位置にキャプションの段落を置いた段落の列を作る（[Heads.hs#L161-L170](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L161-L170)）。
どちらの場合も、段落の列は一つ以上の段落を持つ。

### HTML の出力

EPUB の本文は golem-html が書くので、次のことは HTML と EPUB に共通である。

- 図版のキャプションは、`figcaption` の要素にクラスなしで書く（[Html.hs#L852-L856](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L852-L856)）。
  キャプションの段落は、言語を持つものだけを `span` に包み、段落の区切りを持たずに一続きに並べる（同じ箇所の 853 行）。
  番号と区切り、または `title-format` の書式は、`titledNodes` が付ける（[Html.hs#L942-L951](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L942-L951)）。
- 表のキャプションは `caption` の要素に、コードブロックのキャプションは `figcaption` の要素に書く（[Html.hs#L815](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L815)、同じファイルの 828 行）。
  どちらも、キャプションをインラインの列として持ち、段落を一つだけ持つ。
- 傍注は、`aside.sidenote` に書く（[Html.hs#L1350-L1351](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L1350-L1351)）。
- キャプションの書体と大きさは、`figcaption` の CSS に書き、表の `caption` の要素には書かない（[Html.hs#L1684-L1689](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L1684-L1689)）。
  傍注の書体と大きさは、`.sidenote` の CSS に書く（同じ箇所）。
- ほかの段落スタイルは、`p.ps-名前` の規則として、字下げを `padding-inline-start` と `text-indent` に、終わりの字下げを `padding-inline-end` に、`space-between` を隣り合う段落の `margin-block-start` に書く（[Html.hs#L1936-L1957](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-html/src/Golem/Html.hs#L1936-L1957)）。
  同じ規則は、`align`、`space-before`、`space-after` も書く。
  `line-breaks = "keep"` の段落は、行を `.line` の要素に分ける（同じファイルの 760 行と、966 行の `keepsLines`）。
- `figcaption` には `p.ps-caption` の規則が当たらない。
  `figcaption` は `p` を持たず、`ps-caption` のクラスも持たないためである。

## 実装すること

### 当てるキー

HTML と EPUB の、図版、コードブロック、表のキャプションに、段落スタイル `caption` の次のキーを当てる。

- `indent`、`first-line-indent`、`end-indent`
- `space-between`
- `line-breaks`

傍注の本文には、段落スタイル `sidenote` の `indent`、`first-line-indent`、`end-indent` だけを当てる。
傍注の本文は一つの段落で、`space-between` と `line-breaks` は PDF でも傍注の組版を変えないためである。

表の `caption` の要素には、`figcaption` と同じく、`caption` の `font` と `size` も当てる。
PDF では、表のキャプションも段落スタイル `caption` で組むためである。

### 段落の要素

キャプションの段落を、段落ごとに一つの要素に分ける。

- 分け方は、PDF のキャプションの段落の列（`numberedParagraphs` の結果）と同じにする。
  図番号と区切りと、`title-format` の書式の字は、PDF と同じ段落の要素に入る。
- 要素は `span class="para"` とし、CSS で `display: block` にする。
  `p` を使うと、今ある `p.ps-caption` の規則がキャプションにも当たり、PDF がキャプションに当てない `align`、`space-before`、`space-after` まで当たるためである。
- 言語を持つ段落は、今のとおり `lang` の属性を持つ。
  属性は段落の要素に付ける。

傍注の本文は一つの段落なので、要素を分けない。

### CSS

- 字下げと終わりの字下げは、キャプションの段落の要素（`figcaption .para`、`caption .para`）と、`.sidenote` に、本文の段落スタイルと同じ変換で書く。
- `space-between` は、隣り合うキャプションの段落の要素の `margin-block-start` に書く。
- `line-breaks = "keep"` は、キャプションの段落の要素の行を `.line` の要素に分ける。
- 書き手がキーを書かず、組み込みの値（字下げは 0、`space-between` は 0、`line-breaks` は `"join"`）のままなら、規則を書かない。

### 文書

- `docs/specifications.md` の 4071 行の「PDF のキャプションと傍注の本文には」を、HTML と EPUB にも当たる形に直し、4125 行からの節に、この ADR の CSS を書く。
- ロードマップの「HTML と EPUB のキャプションと傍注の段落の組み方」の項目を消す。
- 利用者向けのマニュアルで、キャプションと傍注のキーが PDF だけに当たると書いた箇所があれば直す。

### ステータスの記録

採択したら、[root ADR 0367](0367-caption-sidenote-paragraphs.md) のステータスの配列に、今の要素を残したまま、次の要素を足す。

```text
{"part":"実装すること","by":["docs/adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md"],"kind":"supplement"}
```

## 実装しないこと

- `space-before`、`space-after`、`align` を、キャプションと傍注に当てること。
  PDF でも当てていない（仕様書の 4068 行）。
- 傍注を本文の横に置く今の CSS（`float` と幅の指定）を変えること。
- ブラウザーと読書環境で、PDF と同じ見た目になることを保証すること。
  CSS の字下げと空きは、PDF の行の格子に載らない。

## 不変条件

- I1: `caption` か `sidenote` に、この ADR が当てるキーのどれかを組み込みの値と違う値で書くと、HTML と EPUB の CSS に、その値を本文と同じ変換で書いた規則が、キャプションの段落の要素か `.sidenote` を選ぶセレクタで一つある。
- I2: `caption` と `sidenote` にこの ADR が当てるキーを書かないとき、CSS にこの ADR の字下げ、空き、行の規則は一つも無い。
- I3: 図版のキャプションの `.para` の要素の数と、各要素の字の列は、同じキャプションの PDF の段落の列の数と、各段落の字の列に等しい。
- I4: `caption` の `line-breaks = "keep"` のとき、キャプションの段落の要素の中の `.line` の要素の数は、その段落の原稿の行の数に等しい。
- I5: 同じ入力から作った HTML と EPUB で、この ADR の規則は同じ文字列である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| キーを書かない `caption` と `sidenote` | この ADR の規則が無い | I2 |
| `caption` の `first-line-indent = "1zw"` | `figcaption .para` と `caption .para` に `text-indent` の規則 | I1 |
| `sidenote` の `indent = "1zw"` | `.sidenote` に `padding-inline-start` の規則 | I1 |
| `sidenote` の `space-between = 1` だけ | この ADR の規則が無い | I2 |
| 段落が二つのキャプションと図番号 | `.para` が二つ、図番号は一つめ | I3 |
| 段落が零のキャプション（図番号だけ） | `.para` が一つ、図番号だけ | I3 |
| `title-format` のあるキャプション | `.para` の字の列が PDF の段落と等しい | I3 |
| `line-breaks = "keep"` と、二行のキャプションの段落 | `.line` が二つ | I4 |
| 同じ入力の HTML と EPUB | 規則が等しい | I5 |

## 受けいれ条件

- A1: 字下げと `space-between` を書いた `caption` と、字下げを書いた `sidenote` の見本を EPUB にし、Apple Books と Kindle Previewer で開き、キャプションと傍注の字下げと、キャプションの段落のあいだの空きを、メンテナーが目で確かめる。

## テスト設計

golem-html のテストに、`root ADR 0506 I1` から `I4` を名前に入れたテストを足す。
入力は、`caption` と `sidenote` の段落スタイルを持つ `HtmlConfig` と、キャプションと傍注を持つ本である。
CSS の規則は、出力の `style` の文字列を行で比べる。
段落の要素は、出力の木で数える。
I3 の PDF の段落の列は、golem-typeset の `numberedParagraphs` の結果と比べる。
I5 は、golem-driver の HTML と EPUB の出力のテストで比べる。
テストを先に書き、今の実装で I1、I3、I4 が落ちることを確かめてから実装する。

## トレードオフ

キャプションの HTML に、段落の要素が一段増える。
今のキャプションに CSS を当てている書き手の規則は、要素が増えても `figcaption` のセレクタで当たり続ける。
段落の要素に `p` を使わないので、要素の意味は `p` より弱い。

## 参考文献

- [root ADR 0177](0177-note-mark-style-and-numerals.md)
- [root ADR 0367](0367-caption-sidenote-paragraphs.md)
- [root ADR 0463](0463-title-formats-for-numbered-headings-and-captions.md)
- [golem-driver ADR 0010](../golem-driver/adr/0010-caption-style.md)
- [golem-driver ADR 0011](../golem-driver/adr/0011-sidenote-font.md)
