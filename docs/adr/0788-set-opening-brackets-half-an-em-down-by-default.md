# ADR 0788: 始め括弧類で始まる段落の既定を、半字下げと天付きにする

Status: accepted-pending

## 文脈

一字下げの段落が始め括弧類で始まると、Golem の既定では括弧の前が 1.5 字空く。
括弧の次の字は天から 2 字下がるので、会話や引用の多い本では、その段落だけが深く下がって見える。
折返しの行頭の括弧は天付きであり、同じ括弧でも段落の先頭だけが離れる。

メンテナーは、既定を「括弧の前が 0.5 字（半字下げ）、折返しの行頭は天付き」に変えると決めた。
理由は、この組みかたに慣れていることである。
括弧の前を 1 字にする組みかたは、既定にしない。

この ADR は、その既定を実現する方法と、当てる範囲と、前の組みに戻す書きかたを決める。

この ADR では、次の語を使う。

- f：段落スタイルの `first-line-indent` の長さ。
- h：段落の文字の大きさの半分。
- a：段落のアキ量のセットが `paragraph-start` と `opening` の組に決める最適の空き。既定のセットでは二分である。長さにするときは、段落の文字の大きさを掛ける。
- 括弧の前の空き：段落の最初の行の、`indent` の位置から括弧の字面の側までの長さ。括弧の字形が全角の枠の中に持つ余白を含める。

## 調査した事項

Golem のソースは、`main` の [14947a091](https://github.com/tett23/golem/commit/14947a09163a9814427fe6f2ce3b6164a82f4268) で確かめた。

### 日本語組版処理の要件の三つの方式

[日本語組版処理の要件（JLReq）の 3.1.5](https://www.w3.org/TR/jlreq/#positioning_of_opening_brackets_at_line_head) は、段落の字下げが全角アキのときの、行頭の始め括弧類の置きかたを三つ挙げる（図 71）。

| 方式 | 段落の先頭の括弧の前 | 折返しの行頭 | JLReq が挙げる例 |
| --- | --- | --- | --- |
| ① | 全角 | 天付き | JIS X 4051 が採る。岩波書店など |
| ② | 全角半（1.5 字） | 二分 | JIS X 4051 でも選べる。以前の岩波書店の縦組み。今は少ない |
| ③ | 二分 | 天付き | 講談社、新潮社、文藝春秋、中央公論新社、筑摩書房など |

今の Golem の既定は、段落の先頭が②で、折返しの行頭が①と③なので、三つのどれとも合わない。
新しい既定は③である。
JLReq は、③を、会話の多い小説で括弧が下がりすぎるのを避けるために考えられ、一般書にも採られるようになった方式と説明する。
3.1.5 の説明は、方式を縦組みと横組みで分けていない。
JIS X 4051 の原文は読んでいないので、JIS についての記述は JLReq による。

### 今の空きの出どころ

1.5 字は、`first-line-indent` の 1 字と、アキ量のセットの二分の和である。
既定のセットは、段落の先頭と始め括弧類のあいだに (0, 二分, 二分) を置く（[Aki.hs#L118](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-layout/src/Golem/Layout/Aki.hs#L118)）。
行頭には規則が無いので、折返しの行頭は天付きになる。
`gyomatsu-yakumono-zenkaku` は、既定のセットに行末の規則だけを足したものなので、段落の先頭は同じである（[Aki.hs#L124-L133](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-layout/src/Golem/Layout/Aki.hs#L124-L133)）。

段落スタイルの `opening-indent` は、字下げの側だけを変える（[root ADR 0374](0374-paragraph-style-controls.md)）。
値は `"normal"` と `"half"` で、`"half"` は字下げを `max(min(f, 0), f - h)` にし、アキ量のセットの二分は残す（[Types.hs#L1041-L1057](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L1041-L1057)）。
そのため、f が 1 字なら括弧の前は 1 字である。

### 段落の先頭の二分は詰まる

段落の先頭の二分は伸縮する空きなので、行を詰めるときに 0 まで縮む。
既定の `line-adjustment = "pull-in-first"` は、詰めて収まる行の不良度を 0 とするので（[root ADR 0274](0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)）、縮むことは珍しくない。

`golem 0.1.0-rc4` の `golem build --galley` で、1 行 32 字の横組みを組み、`layout-map.json` の字の枠の位置から括弧の前の空きを求めた。
原稿は、始め括弧（「）の後に「国」を並べた段落である。
縦組みは測っていないが、段落の行の並びを作る処理は縦横で共通である。

| スタイル（f はどれも 1 字） | 国 3 字 | 国 40 字 | 国 30 字と「。」と国 8 字 |
| --- | --- | --- | --- |
| `"normal"` | 1.5 字 | 1.5 字 | 1.0 字 |
| `"half"` | 1.0 字 | 0.5 字 | 1.0 字 |
| `"half"` と、a を 0 にしたセット | 0.5 字 | 0.5 字 | 0.5 字 |

つまり、二分を伸縮する空きのまま使うと、括弧の前の空きが行の中身で変わる。
半字下げをこの二分だけで作れば、詰まった行の括弧は天付きになる。
字下げとして置いた三行目の設定の空きは、どの行でも 0.5 字だった。

### HTML と EPUB

アキ量のセットは PDF だけに当たる。
HTML と EPUB では、括弧の字形が全角の枠の中に持つ二分の余白が、PDF の a に当たる。
`"half"` の段落には属性 `data-opening` を付け、CSS の `text-indent` を PDF の字下げと同じ式で書く（[root ADR 0469](0469-opening-indent-in-html-and-epub.md)、[Html.hs#L937-L950](https://github.com/tett23/golem/blob/14947a09163a9814427fe6f2ce3b6164a82f4268/modules/golem-html/src/Golem/Html.hs#L937-L950)）。

### 定義リストの説明の段落

仕様書は、`opening-indent` は定義リストの説明の段落に当たらないと書く。
しかし、実際には PDF でも HTML でも当たる。
`body` を 1 字下げと `"half"` にして組むと、始め括弧で始まる説明の段落の最初の字の枠は、PDF では 1 字でなく 0.5 字の位置に来て、HTML では `<p data-opening="">` になった。

## 実装すること

### 新しい値 `"tight"` を足し、既定にする

段落スタイルの `opening-indent` に、値 `"tight"` を足す。
`body` の既定を、`"normal"` から `"tight"` に変える。
ほかの段落スタイルは、今と同じく `based-on` で引き継ぐ。
`"normal"` と `"half"` の意味は変えない。

`"tight"` は、f が 0 より大きく、始め括弧類で始まる段落の最初の行を、次のとおり組む。

- 括弧の前の空きを `max(a, f - h)` にする。f が 1 字で a が二分以下なら、0.5 字である。
- この空きは、字下げとして置く。その段落では、`paragraph-start` と `opening` の組の空きを置かない。行を詰めても空けても、括弧の前の空きは変わらない。

下限を a とするのは、f が 0 の段落の今の空きと、f が小さい段落の空きをつなげるためである。
f が 0 以下の段落は、`"normal"` と同じに組む。

二行目からの行は変えない。
折返しの行頭の括弧は、今と同じく天付きである。

### 当てる範囲

`"tight"` は、`"half"` が今当たる段落に、同じ判定で当てる。
始め括弧類かどうかは、段落の先頭の字とその言語で決める。
PDF の `line-breaks = "keep"` の段落では、行ごとに決める。
以下で「変わらない」と書くのは、この ADR の前と組みが等しいことである。

| 対象 | `opening-indent` も `aki-sets` も書いていない本での変化 |
| --- | --- |
| f が正の段落 | 括弧の前が、f が 1 字なら 1.5 字から 0.5 字になる |
| f が 0 の段落、ぶら下げの段落（`verse` など） | 変わらない |
| 全角の空白で字下げした段落 | 変わらない。先頭の字は空白であり、括弧の前は 1 字である |
| `[aki]` で始まる段落 | 変わらない。先頭の字が無いものとして扱う |
| 引用（`quote` など） | そのスタイルの f で決まる。`body` の f を引き継げば変わる |
| 定義リストの説明の段落 | `body` の f に従って変わる |
| `line-breaks = "keep"` の段落 | f が正なら、PDF は字下げを受ける各行が、HTML と EPUB は最初の行だけが変わる |
| ドロップキャップの段落 | 変わらない。字下げを当てない（[root ADR 0465](0465-drop-caps.md)） |
| 見出し、目次、索引、リストの項目、表、脚注の本文、フレームの中の段落 | 変わらない |
| キャプションと傍注の本文 | 変わらない |
| 中点類で始まる段落 | 変わらない。中点類の前の四分も残る |

縦組みと横組みは、今と同じく共通にする。
JLReq の三つの方式が書字の方向で分かれておらず、分けると、同じ原稿を両方で組むときに段落の頭がそろわなくなるためである。

`gyomatsu-yakumono-hankaku` と `gyomatsu-yakumono-zenkaku` の値は変えない。
段落の先頭の扱いは二つのセットで同じなので、どちらのセットでも `"tight"` の結果は同じである。

### 既存の本と、前の組みに戻す書きかた

すでに `opening-indent` を書いた本は、その段落スタイルと、そこから引き継ぐ段落スタイルの組みが変わらない。
`"half"` を書いた本も、1 字のつもりの空きが 0.5 字になることはない。

アキ量のセットだけで a を 0 にし、`opening-indent` を書いていない本は変わる。
f が 1 字なら、括弧の前は 1 字から 0.5 字になる。

前の組みに戻すには、`style.toml` に次のとおり書く。

```toml
[paragraph-styles.body]
first-line-indent = "1zw"
opening-indent = "normal"
```

括弧の前を、どの行でも 1 字にするには（JLReq の①）、次のとおり書く。

```toml
[paragraph-styles.body]
first-line-indent = "1zw"
opening-indent = "normal"
aki-set = "flush-opening"

[aki-sets.flush-opening]
rules = [{ before = "paragraph-start", after = "opening", optimum = "0zw" }]
```

このセットは、見出しのように `body` のセットで組む部品の先頭の括弧も、天にそろえる。

### HTML と EPUB

HTML と EPUB も、PDF の既定のセットと同じ見た目にそろえる。
f が 0 より大きい `"tight"` の段落スタイルに、`data-opening` の規則を書き、`text-indent` を `max(0, f - 1em)` とする。
f が 1 字なら 0 であり、括弧の字形の余白が半字下げになる。

`zw` の f は出力の側で計算した値を書き、絶対の長さの f は CSS の `max(0em, f - 1em)` で書く。
f が 0 以下の `"tight"` の段落スタイルには、規則も `data-opening` も書かない。
セレクターの形と、属性を付ける判定は、[root ADR 0469](0469-opening-indent-in-html-and-epub.md) のとおりとする。

本が自分のアキ量のセットで a を変えても、HTML と EPUB には反映しない。
括弧の字形に余白が無いフォントや、余白を詰める字形の機能を選んだ本では、HTML と EPUB の括弧は天付きになる。

### ほかの出力

プレーンテキストは変えない。
括弧の前に半字を置く字が無いためである。
Golem は InDesign の形式を書き出さないので、そろえる出力はほかに無い。

### コードと文書

- `OpeningIndent` に値を足し、`style.toml`、`@style-def`、スキーマ、LSP の補完、評価のキャッシュの読み書きに通す。評価のキャッシュは版を上げる。
- 字下げを決める関数 `openingIndent` は、字下げと、その段落で空きを消すかを返す。空きを消す段落は、`paragraph-start` と `opening` の組を 0 にしたセットで組む。既定のセットの表は変えない。
- 仕様書の「段落スタイル」のキーの表、「字下げ」の節の `opening-indent` の段落（値、既定、式、HTML と EPUB）、「アキ量のセット」の節の段落の先頭の記述を直す。定義リストの説明の段落に当たることも、ここで直す。
- 利用者のマニュアルの `chapters/05-style.gm` の「本文の字下げ」と、`appendices/c-style.gm` の `opening-indent` の行を直す。

## 実装しないこと

- 会話文だけを別に扱うこと。段落が会話か引用かは、記法にも字にも表れない。かぎ括弧で始まる段落には、語の引用や書名で始まる地の文もある。JLReq の③も、始め括弧類の全体の方式である。
- 既定のアキ量のセットと、見出し、目次、リストの先頭の括弧の位置を変えること。
- `"normal"` と `"half"` の括弧の前の空きが、行を詰めたときに縮むのを直すこと。すでに書いた本の行分割が変わるので、別の ADR で扱う。
- 段落の先頭の中点類の空きを変えること。
- 折返しの行頭に二分を置く方式（JLReq の②）を、値として足すこと。`line-start` の規則で組める。
- HTML と EPUB の `line-breaks = "keep"` の段落で、二行目からの行の字下げを変えること。
- 見本の本に `opening-indent` を書き足すこと。見本は新しい既定で組む。

## 型とデータ構造

```haskell
-- golem-project
data OpeningIndent = OpeningNormal | OpeningHalf | OpeningTight

openingIndentValues :: [Text]
openingIndentValues = ["normal", "half", "tight"]
```

## 不変条件

「対象の段落」は、`opening-indent` が `"tight"` で、f が 0 より大きく、始め括弧類で始まる、当てる範囲の段落である。

- I1: 対象の段落の PDF の括弧の前の空きは、行の中身と行の調整の設定によらず、`max(a, f - h)` に等しい。
- I2: 対象の段落でない段落は、`opening-indent` を `"tight"` にしても `"normal"` にしても、PDF の行分割と字の位置が等しい。
- I3: 対象の段落の二行目からの行の始まりは、`indent` の位置に等しい。
- I4: `"normal"` と `"half"` を書いた段落の PDF、HTML、EPUB の出力は、この ADR の前と等しい。
- I5: 縦組みと横組みで、同じ段落の括弧の前の空きは等しい。
- I6: HTML と EPUB で、`data-opening` を持つ `"tight"` の段落の `text-indent` は `max(0, f - 1em)` に等しい。
- I7: HTML と EPUB で、f が 0 以下の `"tight"` の段落スタイルは、`data-opening` もその規則も書かない。
- I8: `opening-indent` を書かない `body` の実効値は、`"tight"` である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の段落 | `"normal"` と同じ | I2 |
| f が 1 字で、始め括弧（「）一字だけ | 括弧の前は 0.5 字 | I1 |
| f が 1 字で、ちょうど一行に収まる段落 | 括弧の前は 0.5 字 | I1 |
| f が 1 字で、句点が一つあふれて詰める行 | 括弧の前は 0.5 字 | I1 |
| f が 1 字で、折返しの行頭も始め括弧類 | 折返しの行は天付き | I3 |
| f が 0 で、始め括弧で始まる | `"normal"` と同じ | I2, I7 |
| f が 0.25 字で、始め括弧で始まる | 括弧の前は 0.5 字。`text-indent` は 0 | I1, I6 |
| f が 2 字で、始め括弧で始まる | 括弧の前は 1.5 字。`text-indent` は `1em` | I1, I6 |
| f が 10pt で、始め括弧で始まる | `text-indent` は `max(0em, 10pt - 1em)` | I6 |
| f が -1 字で、始め括弧で始まる | `"normal"` と同じ | I2, I7 |
| f が 1 字で、a が 0 のセットの、始め括弧で始まる段落 | 括弧の前は 0.5 字 | I1 |
| f が 1 字で「あ」、「・」、全角の空白、`[aki]` のどれかで始まる | `"normal"` と同じ | I2 |
| f が 1 字で、始め括弧で始まる段落を、縦組みと横組みで組む | どちらも 0.5 字 | I1, I5 |
| f が 1 字の本の、始め括弧で始まる見出しとリストの項目 | `"normal"` と同じ | I2 |
| `"half"` を書いた `body` の、始め括弧で始まる段落 | 今と同じ | I4 |

## 受けいれ条件

- A1: `samples/law-philosophy` の `body` から `opening-indent = "half"` を消し、`aki-set` は残して組んだ PDF が、消す前の PDF と、字の位置で等しい。
- A2: `samples/math/logic` の `body` に `opening-indent = "normal"` を書いて組んだ PDF が、この ADR の前の PDF と、字の位置で等しい。
- A3: `samples/regex-engine` の HTML をブラウザーで開き、括弧で始まる段落の括弧の前が、地の文の段落の字下げの半分に見える。

## テスト設計

不変条件のテストは、root ADR 0788 の番号を名前の先頭に置き、実装の前に書いて落ちることを確かめる。

- golem-typeset の `OpeningIndentSpec` で、境界の表の f、a、先頭の字の組を数え上げ、字下げと空きの和を I1 と I2 の式と比べる。
- golem-driver の `ParagraphStyleControlsSpec` で、「調査した事項」の三つの原稿を縦組みと横組みの PDF に組み、最初の字と二行目の始まりの位置を確かめる（I1、I2、I3、I5）。`"normal"` と `"half"` の今のテストは、そのまま通す（I4）。
- golem-html の `XhtmlSpec` で、I6 と I7 の表を確かめる。
- golem-project で、`"tight"` の読み込みと既定を確かめる（I8）。
- A1 と A2 は、PDF の字の位置を取り出して比べる。`golem build --galley` は縦組みの本も横組みで組むので使わない。A3 は手で確かめる。

既定の変更で期待を直すゴールデンは、`body` が 1 字下げの `modules/golem-driver/test/golden/epub-complex-horizontal.txt` と `epub-complex-vertical.txt` で、CSS に `data-opening` の規則が増える。
`default-aki-set.tsv` は変わらない。
見た目の回帰テストの `specimens-horizontal` と `specimens-vertical` は、括弧で始まる段落の f が 0 なので、基準の画像は変わらない見込みである。

## 見本と例への影響

`samples/law-philosophy` は、[PR 1804](https://github.com/tett23/golem/pull/1804) で、`body` に `opening-indent = "half"` と a が 0 のアキ量のセットを書いた。
括弧の前はすでに 0.5 字なので、この本の組みは変わらない。
`samples/`、`examples/`、`manual/`、`manual-dev/` のほかの `style.toml` に、`opening-indent` と `aki-set` を書いたものは無い。
次の一覧は、始め括弧類の字で始まる段落のうち、f が正の段落スタイルのものを、原稿の行の形から数えた概数である。
原稿の中で字下げして書いた段落と、`[q]` で始まる段落は数えていない。

| 本 | 段落 | 原稿のファイル |
| --- | --- | --- |
| `samples/math/logic` | 10 | 4 |
| `samples/emet-book` | 6 | 6 |
| `manual` | 3 | 2 |
| `manual-dev` | 2 | 2 |
| `samples/regex-engine` | 2 | 2 |
| `samples/papers/muromachi-court` | 1 | 1 |

`body` の f が正の本は、`examples/` にもある。
しかし、上の数えかたでは、組みが変わる段落は見つからなかった。
数式の見本の定理や証明の段落も、f が 0 のスタイルなので変わらない。
字下げを持たない `samples/kanikosen` も変わらない。

段落の行数が変わって、ページの割り付けが変わることもある。

## ほかの ADR との関係

採択のときに、次の要素を、それぞれのステータスの変更の配列に足す。

- [root ADR 0374](0374-paragraph-style-controls.md)：`{"part":"opening-indent の値と既定","by":["docs/adr/0788-set-opening-brackets-half-an-em-down-by-default.md"],"kind":"replace"}`
- [root ADR 0469](0469-opening-indent-in-html-and-epub.md)：`{"part":"data-opening を足す段落スタイルと I1","by":["docs/adr/0788-set-opening-brackets-half-an-em-down-by-default.md"],"kind":"replace"}`

[root ADR 0469](0469-opening-indent-in-html-and-epub.md) の I1 は、`"half"` を持たない段落スタイルの出力を変えないと決めていた。
この ADR の後は、`"normal"` の段落スタイルについてだけ成り立つ。

アキ量のセットを決めた [root ADR 0019](0019-aki-settings.md)、[golem-layout ADR 0002](../golem-layout/adr/0002-japanese-composition.md)、[golem-layout ADR 0041](../golem-layout/adr/0041-take-the-ideographic-space-out-of-japanese-characters-in-the-default-aki-set.md) は、値を変えないので、ステータスも変えない。

## トレードオフ

`opening-indent` を書いていない 1 字下げの本は、組みが変わる。
その代わり、戻すのに要るのは一行であり、`opening-indent` を書いた本は変わらない。

`opening-indent` の値は三つになり、`"half"` と `"tight"` の違いを名前だけから読み取るのは難しい。
仕様書とマニュアルには、f が 1 字のときの括弧の前の空きを、値ごとに並べて書く。

f が 0 の段落と見出しの先頭の括弧には、二分の空きが残る。
この位置を天にそろえたい本は、アキ量のセットで a を 0 にする。

### 採らない案

| 案 | 採らない理由 |
| --- | --- |
| 既定のセットの a を 0 にし、`body` の既定を `"half"` にする | 値を足さずに済み、空きも縮まない。しかし、f が 0 の段落、見出し、目次、リストの先頭の括弧まで動く。アキ量のセットは HTML と EPUB に当たらないので、出力の間で見た目もずれる。`"half"` を書いた本の空きが 1 字から 0.5 字に変わり、前の組みに戻すには自分のセットも要る |
| `"half"` の意味を変え、既定にする | `"half"` を書いた本の組みが、書き手の知らないうちに変わる |
| `"tight"` の字下げを `f - 1` 字にし、セットの二分は残す | 実装は小さい。しかし、行を詰めたときに二分が縮み、括弧が天付きになる段落が混じる |
| 既定の値だけを、`[composition]` の別のキーで持つ | 同じことを決めるキーが二つになり、段落スタイルの引き継ぎとの優先順位を決める必要が増える |
| 横組みだけ今のままにする | JLReq に分ける根拠が無く、縦横の両方で組む本の段落の頭がそろわない |

## 参考文献

- [日本語組版処理の要件（JLReq）3.1.5「行頭の始め括弧類の配置方法」](https://www.w3.org/TR/jlreq/#positioning_of_opening_brackets_at_line_head)。三つの方式（図 71）と、採る出版社の例である。
- [root ADR 0374](0374-paragraph-style-controls.md) と [root ADR 0469](0469-opening-indent-in-html-and-epub.md)。`opening-indent` と、その HTML と EPUB の形である。
- [root ADR 0019](0019-aki-settings.md)。アキ量のセットである。
- [root ADR 0274](0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md) と [root ADR 0278](0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)。行の追い込みと、詰める順である。
