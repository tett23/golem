# ADR 0526: 表のスタイルで、表の罫を縦の罫まで選べるようにする

Status: superseded [{"part":"表にスタイルを当てる構文と、旧構文の formatter・LSP の扱い","by":["docs/adr/0542-unify-block-styles-by-target-kind.md"],"kind":"replace"}]

## 文脈

PDF の表は、横の罫だけを引き、その位置と太さは固定である。
表の始まりと終わりに 0.6pt、見出しの行の下に 0.3pt の罫を引き、縦の罫と本体の行のあいだの罫は引けない。
そのため、帳票や比較表のように、列を縦の罫で区切る表を組めない。

メンテナーは、2026-12-03 に、表のスタイルを足して、縦の罫を含む表の罫を選べるようにすると決めた。
線のスタイルと、任意の位置に線を引く機能は、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) で決める。

## 調査した事項

origin/main（[302bbe5](https://github.com/tett23/golem/commit/302bbe53ead4e3265a91454e1b5681b293a63d79)）で、次のことを確かめた。

- PDF の表は、横の罫だけを引く。
  始まりと終わりに 0.6pt、見出しの行の下に 0.3pt の罫を、表の字面の外にすき間 `c` を空けて引く（`docs/specifications.md` の 6656 行、[golem-driver ADR 0031](../golem-driver/adr/0031-table-spacing-and-rules.md)）。
- 列の間隔は、セルの段落スタイルの文字の大きさ ts の一字分である。
  列の幅は、使える幅に収まるように、最小の幅と自然な幅から決める（同じ節、[golem-driver ADR 0037](../golem-driver/adr/0037-table-column-widths.md)、[root ADR 0295](0295-column-widths-of-tables-by-exhaustive-small-inputs.md)）。
- 表は、行のあいだでページと段を分け、各段の表の部分に上下の罫を引き、見出しの行を持つ部分にはさらに見出しの下の罫を引く（`docs/specifications.md` の 6670 行）。
- 表の属性は、キャプション、`@nonumber`、`@style`、`@column-widths` である（`docs/specifications.md` の「表の属性」、6564 行から、[docs/adr/0262](0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
- `[tables]` は、表番号の書式（`number`）とキャプションの位置（`caption-position`）を持ち、未知のキーは G03006 とする（`docs/specifications.md` の 2466-2467 行）。
- 罫線の指定の形と 12 種の線の種類は、`docs/specifications.md` の「罫線の指定」（2989 行から）に定められている。
- HTML と EPUB は、表の罫線を読者側のエンジンに任せる（`docs/specifications.md` の 6562 行）。
- 意味論 IR の表の `tableStyle` は、セルの段落スタイルの参照である（`docs/specifications.md` の 3842 行）。
- 図版の `outline` は、意味論 IR の省ける欄として足し、Emet の型には足さず、ABI のバージョンを上げなかった（`docs/specifications.md` の 6553-6556 行、[docs/adr/0052](0052-plugin-abi-version-bump-rule.md)）。
- ADR が使う G023 のコードは G02317 までである（`git grep -h -o "G023[0-9][0-9]" -- docs/adr docs/diagnostics.md`）。
  この ADR は G02318 から G02320 を使い、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) は G02321 から G02328 を使う。
- `style.toml` の G033 のコードは、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) が G03313 までを使う。

## 実装すること

### 表のスタイルの定義

- `style.toml` の `[table-styles.<名前>]` で、表のスタイルを定義する。
  名前は、スタイルの名前と同じ形とする（違えば G03006）。
- 表のスタイルは、次の罫を持つ。
  値は、線のスタイルの名前（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) の `[line-styles]`）か、線のスタイルの形の表（`weight`、`color`、`style`、`dash`、`gap`）か、`false`（引かない）とする。
  表に、線のスタイルのほかのキーを書けば G03006 とし、名前が `[line-styles]` に無ければ 0525 の G03311 とする。
- 組んだ表の罫は、0525 のレイアウト IR の形（一つの線分のパスと線のスタイル）になる。

| キー | 罫の位置 | 組み込みの `default` の値 |
| --- | --- | --- |
| `frame-before` | 表の部分の始まり（横組みの上、縦組みの右） | `weight = "0.6pt"` の実線 |
| `frame-after` | 表の部分の終わり（横組みの下、縦組みの左） | `weight = "0.6pt"` の実線 |
| `frame-start` | 表の行の始まりの側の縁（横組みの左、縦組みの上） | `false` |
| `frame-end` | 表の行の終わりの側の縁（横組みの右、縦組みの下） | `false` |
| `header` | 見出しの行と本体の行のあいだ | `weight = "0.3pt"` の実線 |
| `rows` | 本体の行と行のあいだ | `false` |
| `columns` | 列と列のあいだ | `false` |

- 組み込みの表のスタイル `default` は、上の表の値を持つ。
  `[table-styles.default]` を書けば、書いたキーだけを上書きする。
- ほかの表のスタイルで書かなかったキーは、上書きした後の `default` の値を受け継ぐ。
- 受け継ぐ単位は、罫のキー（`frame-before` など）の一つずつである。
  罫の表を書けば、その罫は書いた表で置き換わり、罫の表の中で書かなかったキーは罫線の指定の既定（`weight` は `"0.3pt"`、`style` は `"solid"`）とする。
  たとえば、`frame-before = { color = "red" }` の罫の太さは 0.3pt である。

罫の帯の「前」は、罫ごとに次のとおりとする。

- `frame-before`、`frame-after`、`frame-start`、`frame-end`：表の外側。
- `header`、`rows`：罫線の指定のとおり（横組みの上、縦組みの右）。
- `columns`：表の行の始まりの側（横組みの左、縦組みの上）。

表の罫の前の側は、0525 のパスの進む向きによらず、この表のとおりとする。

### 表にスタイルを当てる

- `[tables]` に `table-style`（既定は `"default"`）を足し、すべての表の既定の表のスタイルとする。
  キーの名前を `style` にしないのは、表の `@style` がセルの段落スタイルを指すためである。
- 表の属性に `@table-style <名前>` を足し、その表のスタイルを選ぶ。
  `|` の表と `@table` のどちらにも付き、ほかの属性と同じく直後の表の全体に付く。
- `@table-style` の名前が、組み込みの `default` でも `[table-styles]` のキーでもなければ、その表ごとに G02318 とし、その表は `[tables]` の `table-style` の表のスタイルで組む。
- `[tables]` の `table-style` の名前が無ければ、`style.toml` のその値の位置に G03314 を一度だけ出し、既定の表のスタイルを `default` とする。
- 同じ表に `@table-style` を二つ以上書けば、二つ目からの一つごとに G02320 とし、最初のものを使う。
- 表でないブロックへの `@table-style` は G02013 とする。
- `@table-style` の引数が名前一つでなければ、G02319 とし、その `@table-style` を捨てる。
- 意味論 IR の表は、欄 `tableStyleName` に、表のスタイルの名前（無ければ null）を持つ。
  CBOR では、表の配列の最後に省ける欄として足す。
  プラグインが返す表は欄を省いてよく、省いた表は `[tables]` の `table-style` で組む。
  Emet の表の型には欄を足さず、フィルタを通った表は名前を保つ。
  プラグインが返した表の `tableStyleName` の名前が無ければ、その表ごとに G02318 とし、`[tables]` の `table-style` で組む。
  図版の `outline` と同じく、ABI のバージョンは上げない（[docs/adr/0052](0052-plugin-abi-version-bump-rule.md)）。

### PDF の罫の位置

- 横の罫（`frame-before`、`frame-after`、`header`、`rows`）の帯の中心は、今の表の始まりと終わりと見出しの下の罫と同じく、字面の外にすき間 `c` を空けた位置に置く。
  `rows` は、各本体の行の終わりの罫として、見出しの下の罫と同じ位置の規則で置く。
  複数の格子の行を占める本体の行では、その行の最後の格子の行の基準線から測る。
  表の部分の最後の本体の行には、`rows` を引かず、`frame-after` だけを引く。
- 縦の罫（`frame-start`、`frame-end`、`columns`）の帯の中心は、列の間隔の中央に置く。
  `frame-start` と `frame-end` は、最初の列の前と最後の列の後に、列の間隔の半分を空けた位置に置く。
- `frame-start` か `frame-end` を引く表では、列の幅を決める使える幅（行長）から、列の間隔の半分を、引く縁ごとに引く。
  `@column-widths` の列が分け合う幅 W からも、同じだけ引く。
  `frame-start` を引く表の最初の列は、行の始まりから列の間隔の半分だけ後ろから始める。
  `frame-start` の帯の中心は、最初の列の始まりから列の間隔の半分だけ前（表が行の始まりに寄るので、行長の始まりの端）にある。
  `frame-end` の帯の中心は、最後の列の終わりから列の間隔の半分だけ後ろにある。
  表が行長いっぱいのときは、行長の終わりの端になる。
  どちらの帯も、行長の外へ `w/2` はみ出してよい。
  どちらも引かない表の列の幅と位置は、この ADR の前と同じとする。
- 縦の罫は、その表の部分の `frame-before` の帯の中心から `frame-after` の帯の中心まで引く。
  `frame-before` か `frame-after` が `false` なら、その側では、最初か最後の行の字面の外にすき間 `c` を空けた位置まで引く。
- 横の罫は、引く縦の罫の外側の縁まで伸ばす。
  縦の罫が無ければ、今と同じく表の幅に引く。
- 罫線の指定の線の種類の描き方は、罫線の指定のとおりとする。
  罫の交わる位置では、縦の罫を先に、横の罫を後に描く。
- ページと段で分けた表の各部分には、今と同じく `frame-before` と `frame-after` を引き、見出しの行を持つ部分には `header` を引く。

### HTML と EPUB

- `default` でない表のスタイルで組む表は、`<table>` に `table-style-<名前>` の class を付ける。
- `style.css` に、使われた表のスタイルごとに、罫を CSS の論理のプロパティ（`border-block-start`、`border-inline-start` など）で書く。
  縦組みでも、表の書字の方向に合わせて同じ罫になるためである。
- `[table-styles.default]` を書いた本では、`style.css` の `table` の規則に、上書きした `default` の罫を書く。
  線の種類は、`solid` を `solid`、`dashed` を `dashed`、`dotted` と `japanese-dots` を `dotted`、多重線と三重線を `double`、`wavy` を `solid` に写す。
  太さは `pt`、色はスウォッチの RGB で書く。
- `[table-styles]` も `@table-style` も `[tables]` の `table-style` も書かない本の HTML と EPUB は、この ADR の前と同じとする。

### ほかの道具

- golem preflight は、表の罫を、今の罫線と同じく、細すぎる線（G09018）と総インキ量（G09015）の検査の対象にする。
- LSP は、`@table-style` の引数と `[tables]` の `table-style` の値で、`[table-styles]` のキーと `default` を補完する。

### diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| G02318 | エラー | `@table-style` の名前の表のスタイルが無い |
| G02319 | エラー | `@table-style` の引数が名前一つでない |
| G02320 | エラー | 一つの表に `@table-style` を二つ以上書いた |
| G03314 | エラー | `[tables]` の `table-style` の名前の表のスタイルが無い |

`[table-styles]` の罫の値の誤りは、罫線の指定と同じく G03006 と G03013 とする。

### 文書

- 仕様書の「表」の節と「罫線の指定」の節、使い手のマニュアル、`docs/diagnostics.md` に、表のスタイルを書く。
- 縦の罫と本体の行の罫を引いた表の見本を、見た目の回帰テストの入力に足す。

### ステータスの記録

採択したら、次の ADR のステータスに、今の要素を残したまま、次の要素を足す。

- [golem-driver ADR 0031](../golem-driver/adr/0031-table-spacing-and-rules.md)：`{"part":"罫線","by":["docs/adr/0526-table-styles-with-vertical-rules.md"],"kind":"supplement"}`（固定の罫を、組み込みの表のスタイル `default` の値とする）
- [docs/adr/0262](0262-table-numbers-captions-column-widths-and-cell-styles.md)：`{"part":"表の属性","by":["docs/adr/0526-table-styles-with-vertical-rules.md"],"kind":"supplement"}`（表の属性に `@table-style` を足す）

## 実装しないこと

- セルごとに罫を変えること、セルを結合すること。
- 列ごとに縦の罫の種類を変えること。
- 表の背景の色と、行ごとの縞の色。
- `@table-style` を式で書くこと。

## 不変条件

- I1: 表のスタイルを書かない本の出力（PDF、HTML、EPUB、プレーンテキスト）は、この ADR の前と等しい。
- I2: n 列の表で `columns` を引くと、`columns` の罫は表の部分ごとに n − 1 本である（`frame-start` と `frame-end` は数えない）。
- I3: m 行の本体を持つ表の部分で `rows` を引くと、本体の行のあいだの罫は m − 1 本である。
- I4: `frame-start` も `frame-end` も引かない表の列の幅は、この ADR の前と等しい。
- I5: 縦の罫の中心は、隣り合う二つの列の間隔の中央から 1sp 以内にある。
- I6: 縦の罫の始まりと終わりは、`frame-before` と `frame-after` を引くときはその帯の中心と等しく、引かないときは最初と最後の行の字面の外にすき間 `c` を空けた位置と等しい。
- I7: 未定義の表のスタイルの名前の `@table-style` を書いた表の数を k とすると、G02318 はちょうど k 個出て、それらの表は `[tables]` の `table-style` の表のスタイルで組まれる。
- I8: 罫の表で書かなかったキーは罫線の指定の既定をとり、表のスタイルで書かなかった罫は上書きした後の `default` の罫をとる。
- I9: `frame-start` か `frame-end` を引く表の列の幅は、行長から引く縁ごとに列の間隔の半分を引いた幅を使える幅として、今の求め方で求めた値と等しい。
- I10: 前と後ろで太さの違う線の種類の罫は、この ADR の「前」の表の側から、罫線の指定の比の順に置かれる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 表のスタイルを書かない本 | 出力はこの ADR の前と等しい | I1 |
| 1 列の表に `columns` | 縦の罫は 0 本 | I2 |
| 2 列の表に `columns` | 縦の罫は 1 本で、列の間隔の中央 | I2, I5 |
| 本体が 1 行の表に `rows` | 本体の行のあいだの罫は 0 本 | I3 |
| 本体が 3 行で、二つのページに 2 行と 1 行で分かれる表に `rows` | 罫は最初の部分に 1 本、次の部分に 0 本 | I3 |
| 自然な幅の和が行長を超える表に `frame-start` | 列の幅は、行長から列の間隔の半分を引いた使える幅で求めた値 | I9 |
| 自然な幅の和が行長より短い表に `frame-start` と `frame-end` | 列の幅は自然な幅のまま、`frame-end` は最後の列の終わりから列の間隔の半分の位置 | I9 |
| `columns` だけを引く表 | 列の幅はこの ADR の前と等しい | I4 |
| `frame-before = false` で `columns` を引く表 | 縦の罫は最初の行の字面の外のすき間 `c` から始まる | I6 |
| `@table-style none-such` | G02318 が一つ、表は `[tables]` の `table-style` で組む | I7 |
| `[tables]` の `table-style = "none-such"` で表が三つ | G03314 が一つ、表は `default` で組む | I7 |
| `[table-styles.a]` に `frame-before = { color = "red" }` だけ | `frame-before` は 0.3pt の赤の実線、ほかの罫は `default` のもの | I8 |
| `[table-styles.default]` に `rows = { }` を書き、`[table-styles.a]` は `rows` を書かない | `a` の表も本体の行のあいだに 0.3pt の実線を引く | I8 |
| 縦組みの 2 列の表の `columns` に `"thick-thin"` | 太い線が行の始まりの側（上）にある | I10 |
| `frame-after` に `"thick-thin"` | 太い線が表の外側（下）にある | I10 |
| 縦組みの 3 列の表に `columns` | 縦組みの列の間隔の中央に 2 本 | I2, I5 |

## 受けいれ条件

- A1: 縦の罫と本体の行の罫を引いた横組みと縦組みの表の見本を PDF で開き、罫の交わりと分けた表の部分の罫を目で確かめる。

## テスト設計

golem-driver の PDF の表のテストに、`root ADR 0526 I2` から `I6` の名前で、境界の表の各行を組んで罫の位置と本数を読むテストを足す。
I1 は、今の決定性のハッシュと見た目の回帰テストが変わらないことで確かめる。
I7、G02319、G02320 は golem-eval のテストで、G03314 と I8 は golem-project のテストで、`root ADR 0526 I7` と `I8` の名前で確かめる。
I9 と I10 は、golem-driver の PDF の表のテストで、`root ADR 0526 I9` と `I10` の名前で確かめる。
HTML の `class` と `style.css` は、golem-html のテストで確かめる。
A1 は、見本を組んで目で確かめ、結果を実装のプルリクエストに書く。

## トレードオフ

表の罫を表のスタイルにまとめたので、表ごとに罫を一つずつ変えるには、表のスタイルを一つ定義する必要がある。
その代わりに、同じ形の表をまとめて変えられ、段落スタイルと同じ考え方で使える。

HTML と EPUB の罫は、CSS の線の種類で近い形に写すので、多重線の比と波線は PDF と同じにならない。

## 参考文献

- [golem-driver ADR 0008](../golem-driver/adr/0008-pdf-tables.md)
- [golem-driver ADR 0024](../golem-driver/adr/0024-rule-spec-and-footnote-separator.md)
- [golem-driver ADR 0028](../golem-driver/adr/0028-rule-colour-and-style.md)
- [golem-driver ADR 0031](../golem-driver/adr/0031-table-spacing-and-rules.md)
- [golem-driver ADR 0037](../golem-driver/adr/0037-table-column-widths.md)
- [docs/adr/0262](0262-table-numbers-captions-column-widths-and-cell-styles.md)
- [root ADR 0295](0295-column-widths-of-tables-by-exhaustive-small-inputs.md)
- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
