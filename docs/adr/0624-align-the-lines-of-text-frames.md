# ADR 0624: フレームの行を、段落スタイルの `align` でそろえる

Status: accepted-pending

## 文脈

フレーム（`[frames.<名前>]`）の文字は、フレームの段落スタイルで組む（[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)）。
2026-12-08 の目視で、飾りの文のフレームの段落スタイルに `align = "center"` を書いたのに、文字は左にそろっていた。
diagnostic も出なかった。

仕様書は、`align` を使わない箇所にフレームを挙げている（`docs/specifications.md` の `distributed` の段落）。
そのため、今の振る舞いは仕様のとおりである。
しかし、`align` は段落スタイルの正しいキーなので、書き手はフレームで効かないことに気づけない。
飾りの文や扉の題のように、フレームの文字を中央や右にそろえたいことは多い。
書き手が選べる設定を良い既定とともに持つ方針から、この ADR は、フレームでも `align` を効かせる。

## 調査した事項

`[paragraph-styles.ornament]` に `align = "center"` を書き、`[frames.ornament]`（x = 25mm、幅 98mm、`text = "飾りの文"`）でその段落スタイルを使う本を組んだ。
diagnostic は G03120 だけだった。
300dpi で描くと、字の墨の範囲は x = 296〜411px で、フレームの左端は 295px だった。
中央にそろえたなら、墨はおよそ 816〜932px に来る。

フレームの行は `composeInlines` で組み、行の位置はドロップキャップのそろえ（`alignedOffsets`）と字下げだけで決める（[Flow/Frames.hs#L220-L256](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-typeset/src/Golem/Typeset/Flow/Frames.hs#L220-L256) の `placeFrame`）。
段落スタイルの `align`（`psAlign`）は読まない。
段落スタイルの検査は、フレームが指す段落スタイルがあるかだけを見る（[Style/Checks.hs#L757](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-project/src/Golem/Project/Style/Checks.hs#L757) の `styleReferenceChecks`）。

フレームの行は、フレームの形（閉じたパス）の内側の区間に置く。
行の帯ごとに使う区間は一つであり、幅が文字の大きさの 8 倍以上の区間のうち、書く向きで最初のものである（[Layout/BoxModel.hs#L96](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-layout/src/Golem/Layout/BoxModel.hs#L96)）。
行は、区間の幅から字下げと `alignedOffsets` のずれを引いた幅で `breakParagraph` に分けられ、分けたときの伸縮の比のまま置かれる（[Layout/BoxModel.hs#L205-L213](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-layout/src/Golem/Layout/BoxModel.hs#L205-L213)）。
コードを読む限り、最後のほかの行は両端がそろい、最後の行は段落の終わりのグルーで始まりの側に寄る。
これは `left-justified`（段落スタイルの `align` の既定）の置き方に当たる。
複数行のフレームを組んで測ってはいないので、実装の前にテストで確かめる。

## 実装すること

- フレームの段落スタイル（`based-on` をたどった値）の `align` を、フレームの行に当てる。
  値ごとの置き方は、`docs/specifications.md` の「行揃え」の節の表と同じである。
  表の「行の領域」は、フレームでは、その行の区間から字下げとドロップキャップの `inset` を引いた領域と読む。
  - `left-justified`（既定）、`center-justified`、`right-justified`、`fully-justified` は、最後のほかの行を両端揃えで組み、最後の行を表のとおりに置く。
  - `left`、`center`、`right` は、本文と同じく `\raggedright` と同じ方法で行に分け、行と領域の幅の差を表のとおりに置く。
  - `towards-spine` と `away-from-spine` は、フレームを置いたページのノドと小口で、本文と同じく読む。
  - `distributed` は、本文と同じく、最後の行も書記素のあいだに余りを配る。
- 縦組みのフレームでは、本文と同じく、`left` を天付き、`right` を地付きと読む。
- ドロップキャップの段落では、今のとおり `alignedOffsets` でそろえ、`align` は当てない。
- `docs/specifications.md` の `distributed` の段落から、`align` を使わない箇所の「フレーム」を除き、フレームの節に上の規則を書く。

## 実装しないこと

- 脚注、傍注、キャプションで `align` を効かせること。
  それらは今のとおり使わない。
- フレームの行の始まりの位置（行の始まりの辺から行送りで並べること）を変えること。
- 行の帯ごとに使う区間を一つにする規則を変えること。

## 不変条件

ここで、行の領域は、行の区間から字下げと `inset` を引いた領域である。
空きは、行の領域の端から、行の最初か最後の字の仮想ボディまでの長さである。
ぶら下げた約物と突き出した約物は、空きの計算から除く。

- I1: `align` を書かないフレームと、`align = "left-justified"` のフレームの配置は、この ADR の前と同じである。
- I2: `center` の行と、`center-justified` の最後の行は、始まりの側の空きと終わりの側の空きの差が 1 sp 以下である。
- I3: `right` の行と、`right-justified` の最後の行は、終わりの側の空きが 0 である。
- I4: 両端揃えで組む行（均等配置の三つの値の最後のほかの行と、`fully-justified` の伸ばせる最後の行）と、`distributed` の行のうち書記素が二つ以上で余りが 0 以上の行は、両端の空きが 0 である。
- I5: どの `align` でも、行の字は行の領域の外に出ない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `align` の無いフレーム | 今と同じ配置 | I1 |
| `align = "left-justified"` で、三行の段落 | 今と同じ配置 | I1 |
| `align = "center"` で、一行の「飾りの文」 | 行の領域の中央 | I2, I5 |
| `align = "right"` で、行の領域の幅ちょうどの行 | 両端の空きが 0 | I3, I5 |
| `align = "center-justified"` で、三行の段落 | 一、二行めは両端の空き 0、三行めは中央 | I2, I4 |
| `align = "distributed"` で、二字の行 | 両端の空き 0 | I4, I5 |
| `align = "distributed"` で、一字の行 | その字を行の領域の中央に置く | I2, I5 |
| 縦組みで `align = "right"` | 行の領域の下の端にそろう | I3 |
| 円のフレームで `align = "center"` | 行ごとに、その行の領域の中央 | I2, I5 |
| 左右のページに置く `align = "towards-spine"` のフレーム | どちらのページでもノドの側の空きが 0 | I5 |

## 受けいれ条件

- A1: 見本の飾りの文のフレームを組み、文字が中央にそろうことを目で確かめる。

## テスト設計

テスト名は `root ADR 0624` と、確かめる番号で始める。

- I1: 既存のフレームのテストと golden が変わらないことと、三行の段落を `align` の有無で組んで比べるテストで確かめる。
- I2 から I5: golem-typeset のテストで、境界の表の入力の行の位置を、行の領域の端からの空きで確かめる。
  区間の幅、字数、`align` の値、書字の方向を Hedgehog で選ぶ。
- A1: 手で確かめる。

## トレードオフ

フレームの段落スタイルに `align` を書いていた本は、この ADR の後に配置が変わる。
その代わりに、書き手が書いた `align` が黙って無視されることは無くなる。

## 参考文献

- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- `docs/specifications.md` の「行の中の寄せと均等割り付け」の節と、フレームの節
