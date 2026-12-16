# ADR 0530: 原稿でマスターページを選び、マスターページの親と本文のフレームを決める

Status: superseded-pending [{"part":"実装すること の各段の行数の式と、境界の表の行数（格子への配置に限る）","by":["docs/adr/0712-lines-of-master-frames-in-the-free-alignment.md"],"kind":"replace"},{"part":"実装すること の版面の行長と等しいことの判定（G03321）","by":["docs/adr/0714-compare-master-frame-measures-to-a-hundredth-of-a-millimetre.md"],"kind":"replace"}]

## 文脈

履歴書の一枚目と二枚目のように、一つの原稿のファイルの中で、ページごとに違うマスターページを使いたい。
今のマスターページは、ファイルごとに、マニフェストの章の項目の `master` で一つだけ選べる。
そのため、ページごとに様式の違う文書を、一つのファイルで書けない。

複数のマスターページを使うと、同じ柱、ノンブル、線を、マスターページごとに書き写す必要が生じる。
InDesign は、マスターページに親のマスターページ（「基準マスター」）を持たせ、親の項目を子に引き継ぐ。

さらに、本文を流し込む領域（原稿の統計の「マスターフレーム」、[root ADR 0355](0355-manuscript-statistics.md)）は、今は `[page]` の版面だけである。
様式の文書では、ページの様式ごとに、本文を流し込む位置と大きさを変えたい。

メンテナーは、2026-12-03 に、次のことを決めた。

- 原稿のファイルから、`@master` でマスターページを選べるようにする。
- マスターページは、親のマスターページの項目を引き継げる。
- どのフレームを本文を流し込むフレーム（マスターフレーム）とするかを、マニフェストと `style.toml` で指定できる。

## 調査した事項

origin/main（[302bbe5](https://github.com/tett23/golem/commit/302bbe53ead4e3265a91454e1b5681b293a63d79)）で、次のことを確かめた。

- 各ページのマスターページは、そのページの最初の行を組んだファイルのマスターページである。
  ファイルのマスターページは、マニフェストの章の項目の `master` であり、無ければ `body`、それも無ければ名前の順で最初のマスターページである（`docs/specifications.md` の 5286-5291 行）。
- マニフェストの `master` が `style.toml` に無いマスターページを指すと、G03007 とする（`docs/diagnostics.md` の G03007）。
- マスターページは、`running-head`、`folio`、`frames` を持つ（`docs/specifications.md` の「柱とノンブル」、5132 行から、と 8183 行）。
- マスターページが置くフレームは、本文を流し込むフレーム（原稿の統計の「マスターフレーム」）とは別のものである（`docs/specifications.md` の 8203 行）。
  原稿の統計は、各ページのマスターフレームに流し込む本文を数える（`docs/specifications.md` の 11406 行、[root ADR 0355](0355-manuscript-statistics.md) の 16-19 行）。
- ページの行数は、`@page-lines` などでページごとに変えられる（意味論 IR の `page-control` の「adjust the lines of the column」、[golem-doc.cddl#L44-L46](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-doc/schema/golem-doc.cddl#L44-L46)）。
  行の長さ（行長）をページごとに変える仕組みは無い（`docs/specifications.md` を「行長」で探した範囲で、ページごとに変える記述は無い）。
- `docs/diagnostics.md` と ADR が使う最大のコードは、G023 の系統で G02332（[root ADR 0527](0527-images-as-the-content-of-frames.md)）、G033 の系統で G03315（同じ）である。
- 版面の段の長さは、版面の行数を L、行送りを P、文字の大きさを F として `(L − 1) × P + F` である（`docs/specifications.md` の 3428 行）。

## 実装すること

### 原稿でマスターページを選ぶ

- ブロックコマンド `@master <名前>` を足す。
- ページのマスターページは、そのページの最初の行より前にあって同じファイルにある、最も近い `@master` の名前とする。
  同じファイルに前の `@master` が無ければ、今の規則（マニフェストの `master`、`body`、名前の順で最初）とする。
  行を一つも置かないページは、今の規則のとおり、前のページのマスターページを使う。
- `@master` はページを分けない。
  ページの途中に書いた `@master` は、次のページから適用される。
  そのページから変えたいときは、前に `@page-break` を書く。
- `@master` が適用されるのは、そのファイルの終わりまでとし、次のファイルには及ばない。
- `@master` の引数が名前一つでなければ G02333 とし、その `@master` を捨てる。
- 名前が `[masters]` に無ければ G02334 とし、その `@master` を捨てる。
- 意味論 IR に、ブロック `MasterBlock`（CBOR のタグ 18、マスターページの名前）を足す。
  名前だけで座標を持たないので、「幾何の隔離」は変わらない。
  プラグインと Emet は `MasterBlock` を作ってよく、Emet の `Block` は `MasterBlock String` の構成子を持つ。
  `Golem.Doc.Validate` は、名前がスタイルの名前の形であることを検査する。
  名前が `[masters]` に無い `MasterBlock` は、原稿の `@master` と同じく G02334 とする。
  ABI のバージョンは 9 のままとする（[docs/adr/0052](0052-plugin-abi-version-bump-rule.md)）。
- HTML、EPUB、プレーンテキストは、`@master` に何も書かない。

### マスターページの親

- `[masters.<名前>]` に `based-on = "<親の名前>"` を足す。
- 子は、自分に書かなかった `running-head`、`folio`、`body-frame` を、親から引き継ぐ。
- `frames` と `paths`（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）は、親の項目の後に子の項目を続けたものとする。
  同じ名前が親と子の両方にあれば、親の位置に一つだけ置く。
- 親は、さらに親を持てる。
- `based-on` の名前が `[masters]` に無ければ G03316 とする。
- `based-on` をたどって自分に戻れば、その輪の各マスターページの `based-on` の位置に G03317 とし、その輪の `based-on` を無いものとして扱う。

### 本文を流し込むフレーム

- `[masters.<名前>]` に `body-frame = "<フレームの名前>"` を足し、そのマスターページを使うページの本文を、版面の代わりにそのフレームに流し込む。
  これを、そのページのマスターフレームと呼ぶ。
- マニフェストの章の項目に `body-frame` を足す。
  これは、そのファイルのページのうち、`@master` で切り替えていないページ（マニフェストの規則でマスターページが決まるページ）のマスターフレームを、マスターページの `body-frame` より優先して決める。
  `@master` で切り替えたページは、切り替えた先のマスターページの `body-frame` を使う。
- `body-frame` を書かないページのマスターフレームは、今のとおり版面とする。
- マスターフレームは、そのマスターページの `frames`（引き継いだものを含む）に挙げたフレームでなければならない。
  挙げていなければ、`style.toml` では G03318 とし、マニフェストでは、`@master` で切り替えていないページのマスターページの `frames` と照らして G03319 とする。
- マスターフレームは、矩形のフレームでなければならない（違えば G03320）。
- マスターフレームの行長の向きの長さは、版面の行長の向きの長さ（段組みでは、段の幅と段間の和）と等しくなければならない（違えば G03321）。
  行の分け方はページを決める前に行うので、ページごとに行長を変えられないためである。
  段は、版面と同じ段数と段間で、マスターフレームを分ける。
- マスターフレームの位置と、行の進む向きの長さは、版面と違ってよい。
  行の進む向きの長さを E、版面の行送りを P、文字の大きさを F とすると、そのページの各段の行数は `floor((E − F) ÷ P) + 1` とする。
  これは、版面の段の長さ `(L − 1) × P + F` が E 以下になる最大の L である。
  E が F より短ければ G03323 とする。
- マスターフレームは、マスターページが置く普通のフレームとしては置かず、`text`、`image`、`wrap`、`paragraph-style`、`writing-mode` を使わない。
  マスターフレームには本文だけを流し、枠の線（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）だけを描く。
  マスターフレームのフレームに `text` か `image`（[root ADR 0527](0527-images-as-the-content-of-frames.md)）を書けば、G03322 とする。
- 原稿の統計は、マスターフレームに流し込む本文を数える（今と同じ）。

### diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| G02333 | エラー | `@master` の引数が名前一つでない |
| G02334 | エラー | `@master` の名前のマスターページが無い |
| G03316 | エラー | `based-on` の名前のマスターページが無い |
| G03317 | エラー | `based-on` をたどると自分に戻る |
| G03318 | エラー | マスターページの `body-frame` が、そのマスターページの `frames` に無い |
| G03319 | エラー | マニフェストの `body-frame` が、そのファイルのマスターページの `frames` に無い |
| G03320 | エラー | マスターフレームが矩形でない |
| G03321 | エラー | マスターフレームの行長の向きの長さが、版面の行長と違う |
| G03322 | エラー | マスターフレームのフレームに `text` か `image` がある |
| G03323 | エラー | マスターフレームの行の進む向きの長さが、文字の大きさより短い |

### 文書

- 仕様書の「柱とノンブル」の、ページのマスターページの決め方に `@master` を、マスターページの節に `based-on` と `body-frame` を、「内容の合成」にマニフェストの `body-frame` を書く。
- 仕様書の「マスターページが置くフレームは、本文を流し込むフレームとは別のものである」（8203 行）を、`body-frame` に挙げたフレームはマスターフレームになると直す。
- 使い手のマニュアル、`docs/diagnostics.md`、`golem-doc.cddl` を直す。
- LSP は、`@master` の引数と `based-on` の値で `[masters]` のキーを、`body-frame` の値でフレームの名前を補完する。
- 履歴書の見本（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）は、一枚目と二枚目を `@master` で分けて一つのファイルで組む。

### ステータスの記録

採択したら、次の ADR のステータスに、今の要素を残したまま、次の要素を足す。

- [golem-driver ADR 0014](../golem-driver/adr/0014-running-heads.md)：`{"part":"マスターページ","by":["docs/adr/0530-master-pages-from-manuscripts-and-based-on-masters.md"],"kind":"supplement"}`（ページのマスターページを `@master` でも選ぶ）
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)：`{"part":"実装すること","by":["docs/adr/0530-master-pages-from-manuscripts-and-based-on-masters.md"],"kind":"supplement"}`（`body-frame` のフレームはマスターフレームになる）
- [root ADR 0355](0355-manuscript-statistics.md)：`{"part":"実装すること","by":["docs/adr/0530-master-pages-from-manuscripts-and-based-on-masters.md"],"kind":"supplement"}`（マスターフレームが版面のほかに `body-frame` のフレームでありうる）

## 実装しないこと

- 子のマスターページで、親の項目の一部を上書きすること（InDesign の「マスター項目のオーバーライド」）。
- 本文のページで、マスターページの項目を外すこと。
- マスターフレームの行長をページごとに変えること、パスの形のマスターフレーム。
- 一つのページに二つ以上のマスターフレームを置き、本文をフレームからフレームへ流すこと（InDesign のテキストの連結）。

## 不変条件

- I1: `@master` を書かず、`based-on` も `body-frame` も使わない本の出力は、この ADR の前と等しい。
- I2: ページのマスターページは、そのページの最初の行より前にある同じファイルの最も近い `@master` の名前であり、それが無ければ今の規則のものである。
- I3: どのマスターページの `body-frame` も無いか、版面と同じ行数のマスターフレームなら、`@master` を書いた原稿のページの分け方は、`@master` を除いた原稿と等しい。
- I4: 子のマスターページの `frames` は、親の `frames` を前に、子だけにある名前をその後に、重なりなく並べたものである。
- I5: `based-on` の輪の長さを k とすると、G03317 はちょうど k 個出る。
- I6: マスターフレームを持つページの本文の行は、すべてマスターフレームの矩形の中にある。
- I7: G02333、G02334、G03316 から G03323 は、それぞれ原因の一つごとにちょうど一つ出る（G03317 は輪のマスターページごとに一つ）。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@master` も `based-on` も `body-frame` も無い本 | 出力はこの ADR の前と等しい | I1 |
| ファイルの先頭に `@master a` | すべてのページが `a` | I2 |
| 二ページ目の途中に `@master b` | 三ページ目から `b` | I2, I3 |
| `@page-break` の直後に `@master b` | 改ページの後のページから `b` | I2 |
| 次のファイル | `@master` は適用されず、そのファイルの規則のマスターページ | I2 |
| `a` の `frames = ["x", "y"]`、`b` が `based-on = "a"` で `frames = ["y", "z"]` | `b` の frames は `x`、`y`、`z` | I4 |
| `a` が `based-on = "b"`、`b` が `based-on = "a"` | G03317 が二つ | I5 |
| `a` が `based-on = "a"` | G03317 が一つ | I5 |
| 版面より下に寄せた、行長の等しいマスターフレーム | 本文の行がフレームの中に置かれる | I6 |
| 版面より行長の短いマスターフレーム | G03321 が一つ | I7 |
| 行の進む向きの長さが `(L − 1) × P + F` ちょうどのマスターフレーム | 各段の行数は L | I6 |
| 行の進む向きの長さが `(L − 1) × P + F` より 1sp 短いマスターフレーム | 各段の行数は L − 1 | I6 |

## 受けいれ条件

- A1: 一枚目と二枚目で違うマスターページを使う履歴書の見本を PDF で開き、各ページに正しい線、フレーム、柱が置かれていることを目で確かめる。

## テスト設計

golem-project に、`based-on` の引き継ぎと輪の検査のテストを、`root ADR 0530 I4`、`I5` の名前で足す。
golem-driver に、`@master` とマスターフレームを持つ小さな本を組み、ページごとのマスターページと本文の行の位置を読むテストを、`root ADR 0530 I2`、`I3`、`I6` の名前で足す。
I1 は、今の決定性のハッシュと見た目の回帰テストが変わらないことで確かめる。
diagnostic は、golem-eval と golem-project のテストで、`root ADR 0530 I7` の名前で確かめる。
A1 は、見本を組んで目で確かめ、結果を実装のプルリクエストに書く。

## トレードオフ

`@master` はページを分けないので、書いた位置とマスターページが変わるページがずれうる。
その代わりに、`@master` を書いても本文のページの分け方は変わらず、ページを分けたいときは `@page-break` で明示する。

マスターフレームの行長を版面と同じに限るので、ページごとに行長の違う様式は組めない。
行長を変えるには、行の分け方とページの決め方の順を変える必要があり、この ADR の範囲を超える。

## 参考文献

- [golem-driver ADR 0014](../golem-driver/adr/0014-running-heads.md)
- [docs/adr/0052](0052-plugin-abi-version-bump-rule.md)
- [root ADR 0355](0355-manuscript-statistics.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
- [root ADR 0527](0527-images-as-the-content-of-frames.md)
