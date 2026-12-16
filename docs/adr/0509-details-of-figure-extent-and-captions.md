# ADR 0509: 図版の分割、見開き、裁ち落としとキャプションの細部を決める

Status: superseded-pending [{"part":"不変条件の I6 の境界の表の split=2 spread=true wrap=start の行","by":["docs/adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md"],"kind":"replace"},{"part":"実装すること","by":["docs/adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md"],"kind":"supplement"},{"part":"テスト設計","by":["docs/adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md"],"kind":"supplement"},{"part":"diagnostic","by":["docs/adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md"],"kind":"supplement"},{"part":"不変条件 の I2","by":["docs/adr/0623-keep-the-parts-of-a-split-figure-together.md"],"kind":"supplement"},{"part":"引数の表の caption-align の既定値と不変条件の I3","by":["docs/adr/0645-center-figure-captions-by-default.md"],"kind":"replace"},{"part":"図版の align と前後の空き","by":["docs/adr/0641-theorems-and-number-formats.md"],"kind":"supplement"}]

## 文脈

[root ADR 0382](0382-figure-extent-and-captions.md) は、図版とキャプションについて、次のことを大まかに決めた。

- 複数のページに分ける図版（`split`）
- 見開きに置く図版（`spread`）
- 仕上がりか塗り足しまで伸ばす図版（`extent`）
- キャプションの位置（`caption-position`）、揃え（`caption-align`）、画像との空き（`caption-gap`）
- 図番号と題に別々の文字スタイルを当てること

0382 は、分割の境界の決め方、見開きをどのページの組に置くか、キャプションを横に置けないときの扱い、縦組みでの上と下、diagnostic のコード、HTML と EPUB の扱いを決めていない。
不変条件の表の「空き 0 では箱どうしが接する」は、キャプションを行の格子に載せる今の組み方と合わない。
この ADR は、0382 を実装できるように、これらを決める。
輪郭の指定は [root ADR 0464](0464-wrap-text-along-figure-outlines.md) が決め、手で確かめる A1 を除いて実装を終えている。

## 調査した事項

origin/main（[8479903](https://github.com/tett23/golem/commit/84799037385f733d1d94a4cf5567d4baf5871c28)）で、次のことを確かめた。

### 図版の引数と設定

- `@figure` のキーワード引数は、`web`、`alt`、`page`、`wrap`、`rotate`、`width`、`outline` である（[Block.hs#L1736-L1790](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-eval/src/Golem/Eval/File/Block.hs#L1736-L1790)）。
  `caption-position`、`caption-align`、`caption-gap`、`split`、`spread`、`extent` は無い。
- `style.toml` の `[figures]` の欄は、`number`、`wrap-gap`、`color` である（[Schema.hs#L51](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-project/src/Golem/Project/Style/Schema.hs#L51)）。
  `[tables]` は、`caption-position` を `above` か `below` で持つ（同じファイルの 52 行）。
- `[page]` の `bleed` が、塗り足しの幅を決める（同じファイルの 76 行）。
- 図版とキャプションを保つ単位は、`[composition].keep-parts` で `"column"`、`"page"`、`"spread"` から選ぶ（`docs/specifications.md` の 6928-6931 行）。

### PDF での図版の組み方

- 画像が使う行の数は、行の送り方向の大きさを行の送りで割って切り上げた値である（[Figures.hs#L186](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L186)）。
- キャプションの一行目は、画像の後の格子の線から始まる（[Draw.hs#L2052-L2059](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L2052-L2059)）。
  画像とキャプションのあいだの空きは、格子に合わせた残り（0 以上、行の送り未満）で決まり、空きを指定する手段は無い。
  縦組みでも、キャプションは画像の後（左）に置く（同じ箇所）。
- 段に収まらない図版は、縦横の比を保って縮め、G07039 を出す（[Figures.hs#L195-L199](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L195-L199)、[#L656-L662](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L656-L662)）。
- 回転する図版は、送った図版と注が無い空のページを待って一ページに置く（[Paginate.hs#L535-L537](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Paginate.hs#L535-L537)）。

### 見開きと裁ち落とし

- 見開きの相手のページは、`spreadPartner` が返す（[LayoutSpec.hs#L119-L130](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L119-L130)）。
  偶数のページは次のページと、3 以上の奇数のページは前のページと組む。
  1 ページ目、最後の偶数のページ、単ページの本（`layout = "single"`）のページは相手を持たない。
- ブロックを見開きの組に置く仕組みは無い。
  改ページの `recto` と `verso` は、奇数と偶数のページから始めるだけである（[Paginate.hs#L473-L474](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-layout/src/Golem/Layout/Paginate.hs#L473-L474)）。
- golem-pdf は、矩形で切り抜いて描く `Clipped` を持つ（[Writer.hs#L172-L175](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L172-L175)、[#L553](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L553)）。
  [root ADR 0492](0492-draw-text-frames-across-the-gutter-of-a-spread.md) は、これで相手のページの枠を切り抜いている。
  画像の一部の矩形を切り出す関数は無い。

### キャプションの番号

- 図番号は、地の文として最初の段落の頭に付け、文字スタイルは当たらない（[Heads.hs#L161-L184](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L161-L184)）。
  `title-format`（[root ADR 0463](0463-title-formats-for-numbered-headings-and-captions.md)）があれば、書式の `{number}` に番号を、`{title}` にキャプションの段落を置く。
- 生成した字に文字スタイルを当てる前例は、注の本文の印である（[Types.hs#L579](https://github.com/tett23/golem/blob/84799037385f733d1d94a4cf5567d4baf5871c28/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs#L579)）。

### diagnostic のコード

- 使われている最大のコードは、G02303 と G07147 である。
  G02304 は、書き直すルビの記法の ADR の草案に取っておく。

## 実装すること

### 引数と設定

`@figure` に次のキーワード引数を足す。

| 引数 | 値 | 既定値 |
| --- | --- | --- |
| `caption-position` | `above`、`below`、`side` | `below` |
| `caption-align` | `start`、`center`、`end` | `start` |
| `caption-gap` | 0 以上の寸法 | `0` |
| `split` | 2 以上の整数 | なし |
| `spread` | 真偽値 | `false` |
| `extent` | `trim`、`bleed` | なし |

`[figures]` には、次の欄を足す。

- `caption-position`、`caption-align`、`caption-gap`：引数を書かない図版の既定値。
- `number-style`、`title-style`：文字スタイル名。

`split`、`spread`、`extent` は、図版ごとの引数だけで書き、`[figures]` には置かない。

### キャプションの位置

- `above` は、画像の前（横組みで上、縦組みで右）に、`below` は画像の後（横組みで下、縦組みで左）に、キャプションを置く。
  表の `caption-position` と同じく、行の流れの前と後で決める。
- `side` は、画像の行の方向の終わりの側（横組みで右、縦組みで下）に、キャプションを置く。
  キャプションの行の長さは、段の行の長さから、画像の幅と `caption-gap` を引いた長さとする。
  その長さが、キャプションの文字の大きさの 4 字に満たなければ、G07148（警告）を出し、そのキャプションを `below` で置く。
- 既定の `below` で、ほかの引数を書かない図版は、今と同じに組む。

### キャプションの揃えと空き

- `caption-align` は、キャプションの各行を、キャプションの行の長さの中で揃える。
  `start` は今の組み方である。
- `caption-gap` は、画像とキャプションのあいだの空きの下限とする。
  キャプションの一行目は、画像の終わりから `caption-gap` 以上離れた最初の格子の線から始める。
  `caption-gap = 0` は今の組み方である。
  そのため、0382 の不変条件の表の「空き 0 では箱どうしが接する」は、この ADR の I4 に置き換える。

### 分割（`split`）

0382 の「指定した境界で画像を順に切り出す」を、次の等分に置き換える。

- `split=n` の図版は、画像を行の送りの方向に n 等分した部分に分け、部分を順に、段とページの流れに置く。
  横組みでは上から下へ、縦組みでは右から左へ切る。
- 部分は、同じ順序で、前の部分と同じか後の段に置く。
- 画像の縮めは、部分ごとではなく画像の全体に一度だけ当て、どの部分も一つの段に収まる大きさにする。
  縮めたときは、今と同じく G07039 を一つ出す。
- キャプションは、`above` なら最初の部分の前に、`below` と `side` なら最後の部分に付ける。
- `[composition].keep-parts` の単位は、キャプションを付けた部分とキャプションに当てる。
  ほかの部分は、それぞれ一つの段に置く。

### 見開き（`spread`）と裁ち落とし（`extent`）

- `extent` の図版は、本文を置かない一ページに置く。
  画像は、縦横の比を保って、`trim` ならページの仕上がりの寸法を、`bleed` なら塗り足しまで含めた寸法を覆う大きさにし、中心を合わせ、はみ出す部分を切り抜く。
- `spread` の図版は、見開きの組の二ページ（偶数のページと次の奇数のページ）に置く。
  置くのは、図版を書いた位置の後で最初に始まる見開きの組である。
  組の二ページ目が本に無ければ、ページを足す。
  二ページに渡る矩形を覆う大きさにし、のどの線で左右に分け、それぞれのページの矩形で切り抜く。
  `extent` を書かない `spread` は、`extent=trim` とする。
- 図版を待つあいだの本文と送った図版は、今の回転する図版と同じく、先に流す。
  図版を置くページには、注を置かない。
- `extent` と `spread` の図版を置くページには、柱、ノンブル、マスターページのフレームを置かない。
  隠しノンブルは置く。
- `layout = "single"` の本の `spread` は、G07149（警告）を出し、`extent` の一ページの図版として置く。
- `extent` と `spread` の図版のキャプションは、版面の中に、画像に重ねて置く。
  `above` なら最初のページの版面の始まり（横組みで上、縦組みで右）に、`below` なら最後のページの版面の終わりに置き、行の長さは版面の行の長さ、揃えは `caption-align` とする。
- `extent` と `spread` の図版の `caption-position` の引数に `side` を書くと、G02313（エラー）とする。
  `[figures]` の既定値が `side` のときは、`extent` と `spread` の図版には当てず、`below` とする。
- `extent` と `spread` は、`wrap`、`rotate`、`width` と一緒に書けない。

### 図番号と題の文字スタイル

- `[figures]` の `number-style` は、図番号と、番号と題のあいだの区切りの字に当てる。
  `title-format` があれば、`{number}` に置いた番号に当て、書式のほかの字には当てない。
- `title-style` は、キャプションの本文（`title-format` では `{title}` に置いた段落）に当てる。
- 書かなければ、今のとおり、どちらにも段落スタイル `caption` だけが当たる。

### diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| G02305 | エラー | `caption-position` の値が `above`、`below`、`side` のどれでもない |
| G02306 | エラー | `caption-align` の値が `start`、`center`、`end` のどれでもない |
| G02307 | エラー | `caption-gap` が寸法でない |
| G02308 | エラー | `caption-gap` が負である |
| G02309 | エラー | `split` が整数でない |
| G02310 | エラー | `split` が 2 より小さい |
| G02311 | エラー | `extent` の値が `trim`、`bleed` のどちらでもない |
| G02312 | エラー | 両立しない二つの引数を書いた |
| G02313 | エラー | `extent` か `spread` の図版の `caption-position` の引数が `side` である |
| G07148 | 警告 | `side` のキャプションの行の長さが 4 字に満たないので、`below` で置いた |
| G07149 | 警告 | 単ページの本の `spread` を、一ページの図版として置いた |

両立しない二つの引数の組は、`split` と、`wrap`、`rotate`、`spread`、`extent` のどれかの組と、`spread` か `extent` と、`wrap`、`rotate`、`width` のどれかの組である。
G02312 の原因は、どの組でも「両立しない二つの引数を一つの図版に書いた」の一つであり、メッセージに組の二つの名前を書く。
両立しない組が二つ以上あれば、G02312 を組ごとに一つずつ出す。
`[figures]` の欄の値の誤りは、今の `style.toml` の値の誤りと同じ diagnostic で拒む。

### HTML と EPUB

- `caption-position` の `above` は、`figcaption` を `img` の前に置き、`side` は `figure` を行の方向に並べる CSS にする。
- `caption-align` は `figcaption` の `text-align` に、`caption-gap` は画像の側の `margin` に書く。
- `split`、`spread`、`extent` は、HTML と EPUB では画像を分けず、一つの画像として段の幅に置く。
- `number-style` と `title-style` は、図番号の `span.number` と、題の字を包む `span` に、文字スタイルのクラスを付ける。
  題の字を包む `span` は、[root ADR 0506](0506-caption-and-sidenote-paragraphs-in-html-and-epub.md) のキャプションの段落の要素の中に置く。

### 文書

- 仕様書の図版の節に、引数、`[figures]` の欄、組み方、diagnostic を書く。
- `docs/diagnostics.md` に、この ADR の diagnostic の節を足す。
- 利用者向けのマニュアルの図版の章に、引数と見本を書く。
- ロードマップの「図版とキャプションの拡張」の項目を、0382 とこの ADR の実装を終えたときに消す。

### ステータスの記録

採択したら、[root ADR 0382](0382-figure-extent-and-captions.md) のステータスの配列に、今の要素を残したまま、次の要素を足す。
分割の境界と切る向きを変えるので、「実装すること」は置換とする。

```text
{"part":"実装すること","by":["docs/adr/0509-details-of-figure-extent-and-captions.md"],"kind":"replace"},{"part":"不変条件","by":["docs/adr/0509-details-of-figure-extent-and-captions.md"],"kind":"replace"},{"part":"テスト設計","by":["docs/adr/0509-details-of-figure-extent-and-captions.md"],"kind":"replace"}
```

0382 の不変条件の表の「輪郭と交差しない行は全幅」は、[root ADR 0464](0464-wrap-text-along-figure-outlines.md) の境界の表の「輪郭の帯と重ならない行は本文幅のまま」（I3）が確かめる。

## 実装しないこと

- 分割の境界を、等分のほかの位置（比や寸法の列）で書くこと。
  要れば、別の ADR で `split` の値を広げる。
- 表とコードブロックのキャプションに、`caption-align`、`caption-gap`、`side`、`number-style`、`title-style` を当てること。
- 図版を見開きの左右どちらのページから始めるかを、書き手が選ぶこと。
- `extent` と `spread` の図版のキャプションを、画像に重ねずに別のページに置くこと。
- HTML と EPUB で、分割、見開き、裁ち落としを PDF と同じに組むこと。

## 不変条件

- I1: `spread` の図版の左右の切り抜きの矩形を画像の座標に戻すと、その和は画像の全体の矩形と等しく、二つの内部は重ならない。
- I2: `split=n` の図版の n 個の部分の矩形を画像の座標に戻すと、その和は画像の全体と等しく、内部は重ならず、部分 i が置かれる段は、部分 i − 1 が置かれる段と同じか後である。
- I3: この ADR の引数と欄を一つも書かない本の PDF は、今と同じバイト列である。
- I4: キャプションの一行目の上端と画像の終わりとの距離は、`caption-gap` 以上で、`caption-gap` に行の送りを足した値より小さい。
- I5: `side` のキャプションの行の長さは、段の行の長さから画像の幅と `caption-gap` を引いた長さに等しく、それが 4 字に満たなければ G07148 を一つ出して `below` で置く。
- I6: diagnostic の表の原因の一つ一つは、その行のコードを、原因の一つの出現につき一つだけ出す。
- I7: `extent` の図版の画像は、置くページの `extent` の矩形を覆い、縦横の比は元の画像と等しい。
- I8: `extent` と `spread` の図版を置くページには、本文の行、柱、ノンブル、注が無い。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 引数を書かない図版 | 今と同じ PDF | I3 |
| `spread` の正方形の画像 | 左右に重なりなく二分 | I1 |
| 最後の偶数ページの後の `spread` | ページを足して組に置く | I1, I8 |
| `split=2`、段にちょうど収まる部分 | 二つの部分が隣の段に | I2 |
| `split=2`、段に収まらない画像 | 全体を一度縮め、G07039 が一つ | I2 |
| `caption-gap=0`、画像の終わりが格子の線上 | キャプションが画像に接する | I4 |
| `caption-gap=0`、画像の終わりが格子の線の間 | 次の格子の線から | I4 |
| `caption-gap` が行の送りと等しい | 一行分以上空く | I4 |
| 段の幅いっぱいの画像に `side` | G07148 が一つ、`below` で置く | I5 |
| `caption-position=left` | G02305 が一つ | I6 |
| `split=1` | G02310 が一つ | I6 |
| `split=2 spread=true wrap=start` | G02312 が二つ | I6 |
| `extent=trim caption-position=side` | G02313 が一つ | I6 |
| 縦長の画像に `extent=bleed` | 塗り足しを覆い、上下を切り抜く | I7, I8 |
| 単ページの本の `spread` | G07149 が一つ、一ページに置く | I6, I7 |

## 受けいれ条件

- A1: `split`、`spread`、`extent=bleed`、`caption-position` の三つの値の図版を持つ見本を、横組みと縦組みの PDF で組み、メンテナーが目で確かめる。
  見開きの図版は、左右のページを並べて表示し、のどで画像がつながっていることを確かめる。

## テスト設計

golem-typeset のテストに、`root ADR 0509 I1`、`I2`、`I4`、`I5`、`I7`、`I8` を名前に入れたテストを足す。
I1 と I2 は、画像の縦横を 1 から 4 の整数の組、`split` を 2 から 4、段の行の数を 1 から 4 にした入力をすべて列挙し、矩形の和と重なりを整数で確かめる。
I3 は、golem-driver の既存の PDF の出力のテストが今のまま通ることで確かめる。
I6 は、golem-eval と golem-driver の diagnostic のテストに、表の行ごとに入力を足し、`root ADR 0509 I6` を名前に入れる。
テストを先に書き、今の実装で落ちることを確かめてから実装する。

## トレードオフ

`extent` と `spread` のキャプションは、画像に重ねて置く。
写真の本の組み方としてはふつうだが、画像の明るさによっては読みにくい。

`split` は等分だけを扱う。
画像の中の区切りのよい位置で分けたい書き手は、画像を自分で分けて図版を二つ書く。

## 参考文献

- [root ADR 0377](0377-keep-book-parts.md)
- [root ADR 0382](0382-figure-extent-and-captions.md)
- [root ADR 0463](0463-title-formats-for-numbered-headings-and-captions.md)
- [root ADR 0464](0464-wrap-text-along-figure-outlines.md)
- [root ADR 0492](0492-draw-text-frames-across-the-gutter-of-a-spread.md)
- [golem-driver ADR 0010](../golem-driver/adr/0010-caption-style.md)
- [golem-pdf ADR 0004](../golem-pdf/adr/0004-crop-marks-and-bleed.md)
- [golem-layout ADR 0015](../golem-layout/adr/0015-figure-order.md)
