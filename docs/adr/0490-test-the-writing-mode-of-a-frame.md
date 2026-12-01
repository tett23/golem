# ADR 0490: フレームの書字の方向を確かめ、送りの測り方を直し、仕様書に書く

Status: accepted-pending

## 文脈

[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) は、`style.toml` の `[frames.<名前>]` が書字の方向（`writing-mode`）を持ち、書かなければ `[page]` の値を使うと決めた（0438 の 59 行）。
PDF の組版には、この値でフレームの中身を組む実装がある。
しかし、この振る舞いを確かめるテストが無く、仕様書には `[page]` の `writing-mode` を定める段落も無い。
さらに、調べてみると、本と方向の違うフレームでは、行分割で字の送りを測る方向が、描く方向と食い違っている。

メンテナーは、2026-12-01 に、フレームごとに縦書きと横書きを設定できるようにし、既定は本全体の値とすると決めた。
あわせて、次の二つを決めた。

- HTML と EPUB では、フレームごとの書字の方向を扱わない。Kindle などで複雑な組版を支えるつもりは無いからである。
- EPUB で扱わない項目は、後で文書にまとめる。

この ADR は、0438 の決定を変えずに、送りの測り方を直し、確かめるテストと仕様書の記述を足す。

## 調査した事項

origin/main（[82bcaea](https://github.com/tett23/golem/commit/82bcaea4db215b48c752449f2b6543a8fa85841b)）で、次のことを確かめた。
行番号は、どれもこのコミットのものである。

- 本全体の書字の方向は、`style.toml` の `[page]` の `writing-mode`（`vertical` か `horizontal`、書かなければ `horizontal`）で決める（[Style.hs#L2406-L2413](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-project/src/Golem/Project/Style.hs#L2406-L2413)、[golem-project ADR 0002](../golem-project/adr/0002-style-toml.md) の 7 行と 33 行）。
  manifest には、本の書字の方向のキーは無い。
- フレームの定義は `writing-mode` を持ち、書かなければ `Nothing` になる（[Style.hs#L1540-L1555](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-project/src/Golem/Project/Style.hs#L1540-L1555)、[#L2917-L2919](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-project/src/Golem/Project/Style.hs#L2917-L2919)）。
  仕様書は、フレームのキーとして `writing-mode`（既定は `[page]` の値）を挙げる（[specifications.md#L7802](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L7802)）。
  マニュアルも、版面と違う向きで組めると説明している（[05-style.gm#L1134](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/manual/chapters/05-style.gm#L1134)）。
- フレームの中身は段落だけである（[specifications.md#L7828](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L7828)、[Flow.hs#L2072](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2072)）。
- PDF の組版の `placeFrame` は、フレームの値（無ければ `[page]` の値）で、テキストの箱の方向と、文字の組み方の環境の `ceVertical` を決め、フレームの段落を組む（[Flow.hs#L2125-L2135](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2125-L2135)）。
  描くときは、フレームの方向が本と違えば、その方向で行を描き、その方向でシェイピングする（[Draw.hs#L1880](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1880)）。
- しかし、`placeFrame` が上書きするのは `ceVertical` だけである。
  字の送り（`ceAdvance`、`ceWordAdvance`、`ceWordCharAdvance`）とペアカーニング（`ceKern`）は、`composeEnv` が本の方向（`pgVertical geom`）で作ったシェイピングを使う（[Flow.hs#L2457-L2463](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2457-L2464)、[#L3481](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L3481)）。
  そのため、本と方向の違うフレームでは、行分割は本の方向の送りで測り、描くときはフレームの方向の送りで描く。
  仕様書は「縦組みの段落の和文は、縦書きの方向でシェイピングして送りを測る」と書いており（[specifications.md#L3378](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L3378)）、この食い違いは仕様に合わない。
  実際の出力で行の長さがずれるかは、書体の `vpal`、`vkrn`、`vert` などの有無により、まだ動かして確かめていない。
- 数の縦の表記（`ceVerticalNumbers`）は本のスタイルから取り、使うかは `ceVertical` で決まる（[Flow.hs#L2476](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2476)）。
- `git grep -n -E 'frWritingMode|pfrVertical' 82bcaea4d -- 'modules/*/test*'` は 0 件で、テストの `style.toml` の `writing-mode` は `[page]` のものだけである。
  フレームの見本の `[page]` は横組みだけである（[frames/style.toml#L5](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-driver/test/fixtures/specimens/frames/style.toml#L5)）。
- 仕様書で `writing-mode` が出るのは、例（[specifications.md#L2431](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L2431)）、フレームの節、プラグインの文脈の表だけで、`[page]` の `writing-mode` を定める段落は無い。
  プラグインの文脈の `writing-mode` は `[page]` の値である（[specifications.md#L10572](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/docs/specifications.md#L10572)）。
- HTML と EPUB は、本全体の class（`vertical`）だけで書字の方向を出し、フレームの要素（`aside`）には `writing-mode` を出さない（[Html.hs#L557](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-html/src/Golem/Html.hs#L557)、[#L894](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-html/src/Golem/Html.hs#L894)、[#L1653](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-html/src/Golem/Html.hs#L1653)）。
  0438 は、HTML と EPUB でフレームの位置と形を使わないと決めている（0438 の 123 行）。
- `wrap = "around"` のフレームの下の本文の切り取りは、本全体の方向とフレームの外接矩形で計算し、フレームの `writing-mode` を読まない（[Flow.hs#L2158](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2158)）。
  `frWritingMode` を読むのは `placeFrame` の 2127 行だけである。
  切り取られるのは本文の行なので、本文の方向で計算するのが正しい。
- フレームの段落は、行分けを直に呼び（`flowInBox`）、段落スタイルの字下げ、`end-indent`、`align`、`fit-characters` を使わず、行の字下げを 0 にする（[Flow.hs#L2133-L2135](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2133-L2135)）。
- フレームの中身が収まらなければ G07139 になり、そのフレームのレイアウトは返らない（[Flow.hs#L2090-L2091](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2090-L2091)、[#L2134](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2134)）。

## 実装すること

### 送りの測り方

`placeFrame` は、フレームの段落の組み方の環境を、本の方向ではなくフレームの方向で作る。
字の送り、語の送り、ペアカーニングのシェイピングも、フレームの方向で行う。
これで、フレームの段落は、フレームと同じ方向の本の本文と同じ規則で、行分割の幅を測る。

### テスト

PDF の組版で、フレームの書字の方向を確かめるテストを、golem-driver に足す（不変条件の節）。
今の `specimens/frames` の見本は変えずに、縦組みの本の中に横組みのフレームを置く見本と、横組みの本の中に縦組みのフレームを置く見本を、新しく足す。
どちらの見本も、フレームの中身は両方の方向で収まる量にする。

### 仕様書とマニュアル

仕様書に、`[page]` の `writing-mode` を定める段落を足す。
値は `vertical` か `horizontal`、既定は `horizontal` とし、本全体の書字の方向を決めることを書く。

仕様書のフレームの節に、次のことを書く。

- フレームの `writing-mode` は、そのフレームの段落の組み方（行の進む向き、字の送りの測り方、字形の向き、縦中横、数の表記）と描き方を決める。
- 書かなければ `[page]` の値を使う。
- `wrap = "around"` のフレームの下の本文は、本文の方向で切り取る。
- プラグインの文脈の `writing-mode` は、フレームの中でも `[page]` の値である。
- HTML と EPUB では、フレームごとの書字の方向を使わない。

マニュアル（`manual/chapters/05-style.gm` のフレームの説明）に、HTML と EPUB ではフレームの `writing-mode` を使わないことを書き足す。

### ロードマップ

`docs/roadmap.md` に、EPUB で扱わない項目を一つの文書にまとめる項目を足す。

## 実装しないこと

HTML と EPUB で、フレームごとの書字の方向を出すことはしない。
EPUB で扱わない項目の一覧は、この ADR では書かない（ロードマップの項目にする）。
本の書字の方向の既定値を、manifest から取るようにはしない。
プラグインの文脈の `writing-mode` を、フレームの方向に変えることはしない。
フレームを回転させることはしない（0438 のとおり）。
0438 の決定（キー、既定値）は変えない。

## 不変条件

- I1: `writing-mode` を書かないフレームの PDF のレイアウトの `pfrVertical` は、`[page]` が `vertical` なら真、そうでなければ偽である。
- I2: `writing-mode = "vertical"` のフレームでは、本の方向によらず、`pfrVertical` は真で、行は行を追うごとに右から左へ並び、行の中の字は字を追うごとに上から下へ並ぶ。
- I3: `writing-mode = "horizontal"` のフレームでは、本の方向によらず、`pfrVertical` は偽で、行は行を追うごとに上から下へ並び、行の中の字は字を追うごとに左から右へ並ぶ。
- I4: 段落スタイルの字下げと `end-indent` が 0、`align` が既定、`fit-characters` を持たないとき、フレームの段落の行分割（各行の文字）と、描いた字のグリフ ID の並びは、同じ段落を、同じ段落スタイルで、フレームと同じ方向の本の本文として、同じ行長で組んだときと同じである（字形の向き、欧文の回転、縦中横、数の表記を含む。縦中横の扱いは [root ADR 0479](0479-treat-tate-chu-yoko-as-a-japanese-character.md) のとおり）。
- I5: フレームの `writing-mode` だけを変えた二つの本で、本文の行の位置、行の文字、`wrap = "around"` による切り取りの量は同じである（どちらの方向でもフレームの中身が収まるとき）。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 横組みの本、`writing-mode` の無いフレーム | フレームは横組み | I1 |
| 縦組みの本、`writing-mode` の無いフレーム | フレームは縦組み | I1 |
| 横組みの本、`writing-mode = "horizontal"` のフレーム（同じ方向を書く） | 書かない場合と同じ出力 | I1, I3 |
| 縦組みの本、`writing-mode = "vertical"` のフレーム（同じ方向を書く） | 書かない場合と同じ出力 | I1, I2 |
| 横組みの本、`writing-mode = "vertical"` のフレーム | フレームは縦組み | I2 |
| 縦組みの本、`writing-mode = "horizontal"` のフレーム | フレームは横組み | I3 |
| 一行に収まる段落だけのフレーム（両方向） | 行は一つ、字の向きは I2 か I3 のとおり | I2, I3 |
| 横組みの本の中の縦組みのフレームで、欧文、縦中横、数を含む段落 | 縦組みの本の本文と同じ行分割とグリフ（欧文は回転、縦中横は横に組む、数は `[numbers]` の表記） | I4 |
| 縦組みの本の中の横組みのフレームで、欧文、縦中横の指定、数を含む段落 | 横組みの本の本文と同じ行分割とグリフ（欧文は正立、数は算用数字） | I4 |
| `vpal` か `vkrn` を持つ書体の和文の段落を、横組みの本の中の縦組みのフレームで組む | 縦組みの本の本文と同じ行分割 | I4 |
| 横組みの本、縦組みの `wrap = "around"` のフレーム | 本文は、フレームが横組みのときと同じ | I5 |
| 縦組みの本、横組みの `wrap = "around"` のフレーム | 本文は、フレームが縦組みのときと同じ | I5 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0490 I1 から I5 を名前の先頭に置いたテストを、golem-driver に足す。
I1 から I3 と I5 は、PDF のレイアウト（`PdfLayout` の `pfrVertical`、`pfrLines` の矩形、本文の行）で確かめ、字の位置は PDF の内容から読んだ字（`drawnGlyphs`）で確かめる。
上下と左右は、それぞれの座標の向き（PDF の内容の y は上へ増える）に直して比べる。
I4 は、比べる二つの本を組み、行の文字の並びと、PDF の内容から読んだグリフ ID の並びを比べる。
送りの違いが行分割に表れるよう、I4 の段落は、測る方向で送りが変わる字（約物や、`vpal` で縦の送りが変わる字）を含み、行末の近くで分かれる長さにする。
テストは実装の前に書き、I4 が今の実装で落ちるかを確かめる。
落ちなかったときは、そのことをプルリクエストに書き、送りの測り方の直しは同じプルリクエストで行う。

## トレードオフ

HTML と EPUB では、PDF と違ってフレームの書字の方向が出ない。
Kindle などの読書環境で複雑な組版を支えるより、PDF に絞るほうがよいと、メンテナーは判断した。

プラグインの文脈の `writing-mode` は、フレームの中でも本の方向のままにする。
プラグインに渡す文脈を段落の位置ごとに変える仕組みは今は無く、それを足すのはこの ADR の範囲を超えるためである。

## 参考文献

- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0479](0479-treat-tate-chu-yoko-as-a-japanese-character.md)
- [golem-project ADR 0002](../golem-project/adr/0002-style-toml.md)
