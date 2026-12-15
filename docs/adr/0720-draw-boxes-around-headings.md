# ADR 0720: 見出しに背景と囲み罫を付ける

Status: accepted-pending

## 文脈

教科書や技術書では、節の見出しを灰色の角丸の帯に載せる体裁がよく使われる。
読み手は帯を目印に節の始まりを見つけ、本文の段落と見出しを見分ける。
見本の本『正規表現エンジンをつくる』（`samples/regex-engine/`）も、節の見出しをこの体裁で組みたい。

Golem は、段落には背景と囲み罫を付けられるが、見出しには付けられない。
段落スタイルの囲みは [root ADR 0271](https://github.com/tett23/golem/blob/a7cd5ed38009efbdd757ac44c0949f66caac3682/docs/adr/0271-paragraph-backgrounds-and-borders.md) が決め、見出しを囲みの範囲から外した。
見出しに段落スタイルを結び付ける [root ADR 0468](https://github.com/tett23/golem/blob/a7cd5ed38009efbdd757ac44c0949f66caac3682/docs/adr/0468-paragraph-styles-for-headings-and-lists.md) も、囲みのキーを見出しに当てないと決めた。
そのため、見本の本は節の見出しを罫線（`rule-before` と `rule-after`）で飾るにとどまり、帯の体裁を組めない。

## 調査した事項

この節の事実は、main のコミット `a7cd5ed38009efbdd757ac44c0949f66caac3682` で確かめた。

- root [ADR 0271](0271-paragraph-backgrounds-and-borders.md) の「実装しないこと」は、「見出し、リストの項目、表、定義リストの囲み」を挙げ、「段落スタイルを持たないか、罫線と同じく囲みを付けない範囲である」とする（同 ADR の 266 行）。
- root [ADR 0468](0468-paragraph-styles-for-headings-and-lists.md) は、見出しの `paragraph-style` が当てるキーを六つ（`line-pitch`、`next-style`、`initial-style`、`align`、`features`、`fit-characters`）に限る。
  そして、「ほかのキー（前後の空き、字下げ、囲み、背景、行の調整など）は、見出しには当てず、diagnostic も出さない」とする（同 ADR の 30〜37 行）。
- 仕様書の「見出しの体裁」の節も、`paragraph-style` が当てるキーを同じ六つとし、書体、大きさ、改ページ、罫線、番号と題の区切り、題の書式を `[headings.<階層>]` で決めるとする（`docs/specifications.md` の 5394〜5399 行）。
- 段落の囲みの寸法と描き方は、仕様書の「段落スタイルの囲み」の節にある（`docs/specifications.md` の 4273 行から）。角の半径は、半径を r、囲みの矩形の幅を w、高さを h として、どの角も min(r, w/2, h/2) とする（同 4359 行）。
- PDF の段落の囲みは、[Golem.Typeset.Flow.Build](https://github.com/tett23/golem/blob/a7cd5ed38009efbdd757ac44c0949f66caac3682/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L941) が段落スタイルの七つのキーから `UnitBox` を作って描く。HTML は [Golem.Driver.Html](https://github.com/tett23/golem/blob/a7cd5ed38009efbdd757ac44c0949f66caac3682/modules/golem-driver/src/Golem/Driver/Html.hs#L153) が CSS に書く。
- 見出しはページをまたいで分けない（`docs/specifications.md` の 5434 行、[golem-driver ADR 0003](../golem-driver/adr/0003-pdf-heading-styles.md)）。したがって、見出しの囲みはいつも一つのページの一つの段に収まり、段落の囲みのような分かれ目を持たない。
- 見本の本で、`[headings.2]` に `background` を書くと、G03006（知らないキー）でビルドが止まることを確かめた（main のコミット `1bb7a0451` で作った golem で `golem build --target pdf` を動かし（`1bb7a0451` は基準のコミットの祖先で、その間に `style.toml` の読み込みの変更はない）、`error[G03006]: 知らないキーです: headings.2.background` を得た）。

## 実装すること

### キー

`[headings.<階層>]` に、段落スタイルの囲みと同じ七つのキー、`background`、`padding`、`border`、`border-width`、`border-style`、`border-sides`、`border-radius` を足す。
値の型、既定、誤りの扱い（G03006、G03013）は、段落スタイルの囲みと同じである。
`padding` と `border-radius` の `zw` は、その階層の見出しの文字の大きさ（`size`）を一字として解く。
`background` か `border` を書いた階層を、囲みを持つ見出しと呼ぶ。
ほかの五つのキーは、段落スタイルと同じく、囲みを持たない見出しでは効果がなく、diagnostic も出さない（`docs/specifications.md` の「段落スタイルの囲み」の節）。
見出しの `paragraph-style` が指す段落スタイルの囲みのキーは、これまでどおり見出しに当てない。
囲みを決めるのは `[headings.<階層>]` だけである。

### 囲みの矩形

囲みの矩形は、行の方向には段の行長の全体（`[headings.<階層>]` に字下げのキーは無いので、行の始まりから終わりまで）とする。
行に直交する方向には、見出しの実寸の字面を `padding` だけ外へ広げた範囲とする。
実寸の字面は、見出しの罫線を自由な配置で測るときと同じく、見出しの内部の行送りと文字の大きさから求める（`docs/specifications.md` の 5442 行）。
最初の行の実寸の字面の始まりを `t`、最後の行の実寸の字面の終わりを `b`、`padding` を `p` とすると、囲みの矩形は `t − p` から `b + p` までである。
格子の行の字面（同 5441 行）を使わないのは、本文より大きい見出しでは、格子の字面が見出しの文字より小さく、文字が囲みからはみ出すからである。
番号と題の両方を囲みの中に入れる。

囲みは見出しの行の下に描き、見出しの文字を隠さない。
角の丸めは、段落の囲みと同じく min(r, w/2, h/2) とする。

### 行取りとの関係

囲みは、見出しの行取りを変えない。
見出しの占める格子の行の数と位置、後に続く本文の位置は、囲みのない見出しと同じである。
行取りの領域は、見出しが占める格子の行の領域であり、最初の格子の行の行ボックスの始まりから最後の格子の行の行ボックスの終わりまでとする。
囲みの矩形が行取りの領域に収まる（端が一致する場合を含む）ときは、何も知らせない。
はみ出すときは、はみ出したまま描き、notice を一つ出す。
重大度は、見出しが段の残りからはみ出すときの G07100 と同じ notice に揃える。
どちらも組版は続けられ、本の作り手が見た目を確かめれば足りるからである。
コードは G07 の空いている番号から採る。
本の作り手は、`lines` を増やすか `padding` を減らして直す。

### 罫線との併用

囲みを持つ見出しに `rule-before` か `rule-after` を書くと、段落スタイルの囲みと罫線の併用と同じく G03006 とする（root [ADR 0271](0271-paragraph-backgrounds-and-borders.md) の「メンテナーが決めること」の 5）。

### HTML と EPUB

`h<階層>` の規則に、段落の囲みと同じ CSS（`background`、`padding`、`border`、`border-radius` など）を書く。

### 文書

仕様書の「見出しの体裁」の節と `[headings.<階層>]` のキーの表に七つのキーと囲みの矩形を、`docs/diagnostics.md` に新しい notice を書く。
`docs/markup.md` は原稿の記法を変えないので変えない。
root [ADR 0271](0271-paragraph-backgrounds-and-borders.md) と 0468 のステータスに、見出しの囲みの部分をこの ADR が変えたことを記録する。

## 実装しないこと

- 見出しの `paragraph-style` から囲みを引き継ぐこと。見出しの体裁は `[headings.<階層>]` で決めるという root [ADR 0468](0468-paragraph-styles-for-headings-and-lists.md) の分け方を保つ。
- 見出しの字下げと、囲みの幅を行長より狭くすること。
- 二つの見出しの囲みを一つにまとめること。見出しは続いても別々に囲む。
- 柱、目次、索引の見出しへの囲み。

## 型とデータ構造

`HeadingStyle`（`golem-project` の `Golem.Project.Style.Types`）に、`ParaStyleDef` の囲みの七つのフィールドと同じ型のフィールドを足す。

```haskell
data HeadingStyle = HeadingStyle
  { -- 今あるフィールド
    hsBackground   :: !(Maybe (Maybe Text)),   -- スウォッチの名前。Just Nothing は false
    hsPadding      :: !(Maybe Dim),
    hsBorder       :: !(Maybe (Maybe Text)),
    hsBorderWidth  :: !(Maybe Dim),
    hsBorderStyle  :: !(Maybe RuleStyle),
    hsBorderSides  :: !(Maybe [BoxSide]),
    hsBorderRadius :: !(Maybe Dim)
  }
```

## 不変条件

- I1: 囲みのキーを一つも書かない見出しの本は、この ADR の前と同じバイト列の PDF になる。
- I2: 囲みを持つ見出しの囲みの矩形の、行に直交する方向の範囲は、`t − p` から `b + p` までに等しい（`t`、`b`、`p` は「囲みの矩形」の項の値）。行の方向の範囲は、段の行長の全体に等しい。
- I3: 囲みを持つ見出しの占める格子の行の数と位置、次のブロックの最初の行の位置は、囲みのキーを除いた同じ見出しと等しい。
- I4: 囲みの各角の半径は min(r, w/2, h/2) に等しい。
- I5: 囲みの矩形が見出しの行取りの領域に収まる（端の一致を含む）ときは何も知らせず、はみ出すときはその見出しにちょうど一つの notice を出す。
- I6: 囲みのキーと `rule-before` か `rule-after` を同じ `[headings.<階層>]` に書くと G03006 になる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 囲みのキーのない `[headings.2]` | 前と同じ PDF | I1 |
| `background` だけ、一行の見出し、`size = "20Q"` | `t − 2.5 mm` から `b + 2.5 mm` の矩形（既定の `padding` 0.5zw を見出しの 20Q で解く） | I2, I3 |
| `background` と `border-radius = "10mm"`、高さ 6 mm の囲み | 角の半径は 3 mm | I4 |
| 行送り 22H の格子、`lines = 3`（行取り 16.5 mm）、一行の 20Q の見出しを中央に置き、`padding = "3.25mm"` | 矩形の高さ 5 + 6.5 = 11.5 mm、端は行取りの内側で、知らせない | I2, I5 |
| 同じ見出しで、矩形の端が行取りの端にちょうど一致する `padding = "5.75mm"` | 高さ 16.5 mm、知らせない | I5 |
| 同じ見出しで `padding` を 1 sp 大きくする | 矩形はそのまま描き、notice を一つ。格子の行は変わらない | I3, I5 |
| `background` と `rule-after` | G03006 | I6 |

## 受けいれ条件

- A1: 見本の本 `samples/regex-engine/` の `[headings.2]` から `rule-before` と `rule-after` を除き、灰色の背景と角丸の囲みを書いて、diagnostic を出さずに組める。
- A2: A1 の PDF で、節の見出しの帯が本文の段落と重ならないことを、ページの画像で確かめる（手で確かめる）。

## テスト設計

- golem-project のテストで、七つのキーを読み、誤りの値に G03006 と G03013 を出すことを確かめる（`root ADR 0720 I6` を含む）。
- golem-typeset のテストで、一行と二行の見出しの囲みの矩形を、字面の範囲と `padding` から求めた値と比べる（I2、I3、I4）。
- golem-driver のテストで、囲みのない本の PDF のバイト列が変わらないこと（I1）と、行取りからはみ出す見出しに警告が一つ出ること（I5）を確かめる。
- A2 は、見本の本の PDF のページを画像にして手で確かめる。

## トレードオフ

- 段落スタイルの囲みを見出しに当てる案（root [ADR 0468](0468-paragraph-styles-for-headings-and-lists.md) の当たるキーに七つを足す案）もある。段落スタイルを使い回せる利点はあるが、見出しの体裁を `[headings.<階層>]` と段落スタイルの二か所で決めることになり、0468 が避けた重なりを生む。
- 囲みの縦の範囲を行取りの領域の全体にする案もある。行取りの空きが大きい章の見出しでは帯が太りすぎるので、字面と `padding` で決める。

## 参考文献

- [root ADR 0271](https://github.com/tett23/golem/blob/a7cd5ed38009efbdd757ac44c0949f66caac3682/docs/adr/0271-paragraph-backgrounds-and-borders.md)
- [root ADR 0468](https://github.com/tett23/golem/blob/a7cd5ed38009efbdd757ac44c0949f66caac3682/docs/adr/0468-paragraph-styles-for-headings-and-lists.md)
