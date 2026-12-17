# ADR 0527: 画像をフレームの中身にし、InDesign と同じくフレームに合わせる

Status: superseded-pending [{"part":"画像を中身にするフレーム","by":["docs/adr/0531-content-variables-declared-by-set.md"],"kind":"supplement"},{"part":"合わせ方","by":["docs/adr/0729-align-fit-none-with-fit-anchor.md"],"kind":"replace"}]

## 文脈

履歴書の写真の欄のように、ページの決まった位置の枠に画像を置きたい。
今のテキストフレームの中身は段落だけであり、`@frame` の本体に図版を書くと G02256 になる。
図版は本文の流れの中に段の幅に合わせて置くので、決まった位置の枠には置けない。

メンテナーは、2026-12-03 に、画像をフレームの中身にできるようにし、その挙動を InDesign に合わせると決めた。
フレームの形と枠の線は、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) のレイアウト IR の形で扱う。

## 調査した事項

origin/main（[302bbe5](https://github.com/tett23/golem/commit/302bbe53ead4e3265a91454e1b5681b293a63d79)）で、次のことを確かめた。

- `@frame` の本体に段落でないブロックがあれば G02256 とする（`docs/specifications.md` の 8187 行）。
- `[frames.<名前>]` のマスターページが置くときの中身は、式を含まない文字列の `text` である（`docs/specifications.md` の「フレームの定義」、8139 行から）。
- 図版の形式は、PDF、SVG、PNG、JPEG であり、拡張子で決める（G02074）。
  PDF の図版には、HTML と EPUB のための `web` が必須である（`docs/specifications.md` の「図版の形式」、5916 行から）。
- 代替テキストは必須であり、欠けていればエラーとする（`docs/specifications.md` の 5906 行）。
- 図番号は章ごとに振り、`@nonumber` の図版は番号を取らない（`docs/specifications.md` の「図番号」、5933 行から）。
- 意味論 IR の `FrameBlock` は、フレームの名前とブロックの列を持つ（`golem-doc.cddl` のタグ 16）。
  `Golem.Doc.Validate` は、中身が段落だけであることを検査する（`docs/specifications.md` の 8356-8361 行）。
- InDesign の挙動を、Adobe の文書（`https://helpx.adobe.com/indesign/using/fitting-objects-frames.html`）で確かめようとしたが、取得は HTTP 403 で拒まれ、組み込みのブラウザでも開けなかった。
  CreativePro と one2edit の「Frame Fitting Options」の記事と、Adobe の「Set content placement options」も、自動の取得は HTTP 403 で拒まれた。
  そのため、InDesign の挙動は、2026-12-03 の Web 検索の結果の要約と、Adobe のコミュニティの書き込みから拾い、次の「InDesign の挙動（未確認）」の節に分けて書く。

## InDesign の挙動（未確認）

次の挙動は、Adobe の文書の本文では確かめていない。
採択の後に、メンテナーが InDesign で確かめる（A1）。
確かめるまで、この ADR は `accepted-pending` のままとする。
出どころは、検索の結果の要約（記事の本文ではない）と、コミュニティの書き込みである。

- 合わせ方を使わずに空のフレームに画像を置くと、画像は 100% の大きさ（固有の大きさ）で、フレームの左上にそろえて置かれ、フレームより大きければはみ出した部分が切り抜かれる。
  Adobe の「Set content placement options」の「Preserve Frame And Image Sizes」の説明の要約が、この挙動を述べている。
- 「フレーム調整オプション」の基準点の既定は、中央である（CreativePro と one2edit の記事の要約）。
  合わせ方の既定が「なし」であることは、検索の結果からは確かめられなかった。
- フレームへの合わせ方には、次の四つがある。
  - 「フレームに均等に流し込む」：縦横の比を保ち、フレームを覆う最小の大きさにする。
  - 「内容を縦横比率に応じて合わせる」：縦横の比を保ち、フレームに収まる最大の大きさにする。
  - 「内容をフレームに合わせる」：縦横の比を変えて、フレームにぴったり合わせる。
  - 「内容を中央に揃える」：大きさを変えず、中心をそろえる。
- 解像度の情報を持たない JPEG は、72 ppi として置かれる（Adobe のコミュニティの書き込み）。
- 線はフレームに属し、画像の上に重なる（Adobe のコミュニティの書き込み）。
  線の位置を内側にすると、画面と JPEG と PNG の書き出しで画像が線の外に見える不具合が報告されているが、PDF では起きない（CreativePro の記事の要約）。

## 実装すること

### 画像を中身にするフレーム

- フレームの中身は、文字か画像のどちらか一方とする（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) の形の中身）。
- 原稿では、`@frame <名前>` の本体に、図版（`@figure`）を一つだけ書くと、画像を中身にする。
  本体に図版と段落を混ぜれば G02329 とし、図版を二つ以上書けば二つ目からの図版ごとに G02330 とし、どちらもそのフレームを置かない。
  本体の、段落でも図版でもないブロックは、今と同じく一つごとに G02256 とし、捨てる。
  G02256 で捨てたブロックは、G02329 と G02330 の数に入れない。
- フレームの中の図版は、キャプションを持てない（G02331）。
  図版の配置の引数（`width`、`wrap`、`rotate`、`outline`、`split`、`spread`、`extent`、`caption-position`、`caption-align`、`caption-gap`）を書くと、引数ごとに G02332 とする。
  画像のファイル、`alt`、`web`、`page` は、図版と同じに書けて、検査も同じとする。
- フレームの中の図版は、図番号を取らない。
- マスターページが置くフレームでは、`[frames.<名前>]` の `image`（画像のファイル）と `alt` で画像を中身にする。
  `text` と `image` の両方を書けば G03315 とする。
  `image` のファイルが無いか、形式が図版の形式でなければ、図版と同じ diagnostic（ファイルが無いときの G02033 と、形式の G02074）を、`style.toml` の `image` の値の位置に出す。

### 合わせ方

- `[frames.<名前>]` に `fit` を足し、画像をフレームに合わせる方法を選ぶ。

| `fit` | InDesign | 大きさ |
| --- | --- | --- |
| `"none"`（既定） | 合わせない | 100% |
| `"fill-proportionally"` | フレームに均等に流し込む | 縦横の比を保ち、フレームの外接矩形を覆う最小の倍率 |
| `"fit-proportionally"` | 内容を縦横比率に応じて合わせる | 縦横の比を保ち、フレームの外接矩形に収まる最大の倍率 |
| `"fit-content"` | 内容をフレームに合わせる | 縦と横を別の倍率で、外接矩形と同じ大きさ |
| `"center"` | 内容を中央に揃える | 100% |

- `[frames.<名前>]` に `fit-anchor` を足し、基準点を `"top-left"`、`"top"`、`"top-right"`、`"left"`、`"center"`（既定）、`"right"`、`"bottom-left"`、`"bottom"`、`"bottom-right"` から選ぶ。
  既定は、InDesign の「フレーム調整オプション」の基準点の既定に合わせる。
  画像の基準点を、フレームの外接矩形の同じ基準点に合わせて置く。
  `"none"` の `fit` は、`fit-anchor` によらず、左上をそろえる（InDesign で合わせ方を使わずに置いたときと同じ）。
  `"center"` の `fit` は、`fit-anchor` によらず、中心をそろえる。
- `fit` と `fit-anchor` の誤った値は G03006 とする。
- フレームの外接矩形は、フレームのパスの外接矩形とし、`x-from` で鏡に映した後のものとする。
  `fit-anchor` の左右は、鏡に映さない（左右のページで同じ側にそろえる）。
- 100% の大きさは、次のとおりとする。
  - PNG と JPEG：画素数を、画像の持つ解像度（PNG の `pHYs`、JPEG の JFIF の密度）で割った大きさ。
    解像度を持たない画像は 72 ppi とする。
  - PDF：今の PDF の図版と同じく、`page` のページの切り抜きの枠（CropBox を MediaBox との共通部分にしたもの、`Rotate` を当てたもの）の大きさ（`docs/specifications.md` の 5985 行）。
  - SVG：今の SVG の図版の固有の大きさの求め方と同じ大きさ。
- 倍率と位置は有理数で求め、置く矩形の端を sp に丸める（偶数への丸め）。
- 画像は、フレームのパスで切り抜いて描く（PDF の `W n`）。

### 描く順と各ターゲット

- 画像のフレームは、[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) の描く順のとおり、画像、枠の線の順に描く。
- HTML と EPUB は、`@frame` の画像を、`<aside class="frame frame-<名前>">` の中の `<img>`（`alt` を持つ）として書く。
  合わせ方は使わない。
  マスターページが置くフレームの画像は、文字と同じく書かない。
- プレーンテキストは、`@frame` の画像の `alt` を、図版と同じく書く。
- golem preflight は、フレームの画像を図版と同じく検査し、解像度の検査（G09006、G09007）には、置いた倍率で求めた実際の解像度を使う。

### 意味論 IR

- `FrameBlock` の中身は、段落の列か、図版一つとする。
  CDDL の形は変えず、`Golem.Doc.Validate` の検査を広げる。
  プラグインと Emet は、図版を一つ持つ `FrameBlock` を返してよく、Validate は、図版がキャプションと配置の引数を持たないことも検査する。
  ABI のバージョンは 9 のままとする（[docs/adr/0052](0052-plugin-abi-version-bump-rule.md)）。

### diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| G02329 | エラー | `@frame` の本体に、図版と段落を混ぜた |
| G02330 | エラー | `@frame` の本体に、図版を二つ以上書いた |
| G02331 | エラー | `@frame` の中の図版にキャプションがある |
| G02332 | エラー | `@frame` の中の図版に、配置の引数がある |
| G03315 | エラー | `[frames.<名前>]` に `text` と `image` の両方がある |

G02256 は、本体の図版のほかの、段落でないブロックに使い続ける。

### 文書

- 仕様書の「テキストフレーム」の節に、画像の中身と合わせ方を書き、節の名前を「フレーム」に改める。
- 使い手のマニュアルと `docs/diagnostics.md` を直す。
- 履歴書の写真の欄の見本（[root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md) の見本）で使う。

### ステータスの記録

採択したら、[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) のステータスに、今の要素を残したまま、次の要素を足す。

```text
{"part":"実装すること","by":["docs/adr/0527-images-as-the-content-of-frames.md"],"kind":"supplement"}
```

## 実装しないこと

- InDesign の「フレームを内容に合わせる」（フレームの大きさを画像に合わせて変える）こと。
  フレームの形は `style.toml` で決めた形のままとする。
- 「内容に応じた調整」（Content-Aware Fit）と、切り抜きの量の指定。
- フレームの中の画像を回すこと、ずらすこと。
- 一つのフレームに画像と文字を一緒に置くこと。

## 不変条件

- I1: `"none"` では、画像は 100% の大きさで、その左上がフレームの外接矩形の左上と 1sp 以内で一致する（`fit-anchor` によらない）。
- I2: `"fill-proportionally"` では、置いた画像の縦横の比は元と等しく、置いた矩形は外接矩形を含み、縦か横の少なくとも一方で外接矩形と 1sp 以内で一致する。
- I3: `"fit-proportionally"` では、置いた画像の縦横の比は元と等しく、置いた矩形は外接矩形に含まれ、縦か横の少なくとも一方で外接矩形と 1sp 以内で一致する。
- I4: `"fit-content"` では、置いた矩形は外接矩形と 1sp 以内で一致する。
- I5: `"center"` では、画像は 100% の大きさで、その中心は外接矩形の中心と 1sp 以内で一致する。
- I6: 画像は、フレームのパスの外に描かれない（描く前に、フレームのパスで切り抜く）。
- I7: 画像を中身にしないフレームの出力は、この ADR の前と等しい。
- I8: 解像度を持たない PNG の 100% の大きさは、画素数を 72 ppi で割った大きさである。
- I9: G02329、G02330、G02331、G02332、G03315 は、それぞれ原因の一つごとにちょうど一つ出る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 文字のフレームだけの本 | 出力はこの ADR の前と等しい | I7 |
| フレームと同じ大きさの画像、`"none"` | 外接矩形とちょうど重なる | I1 |
| フレームより大きい画像、`"none"` | 左上をそろえ、はみ出した部分は切り抜かれる | I1, I6 |
| `"none"` と `fit-anchor = "bottom-right"` | 左上をそろえる | I1 |
| 横長の画像を正方形のフレームに `"fill-proportionally"` | 高さが一致し、左右がはみ出して切り抜かれる | I2, I6 |
| 横長の画像を正方形のフレームに `"fit-proportionally"` | 幅が一致し、上下が空く | I3 |
| 横長の画像を正方形のフレームに `"fit-content"` | 外接矩形と一致する | I4 |
| `"fit-proportionally"` と `fit-anchor = "bottom-right"` | 画像の右下が外接矩形の右下に一致する | I3 |
| `"center"` でフレームより大きい画像 | 中心が一致し、四辺が切り抜かれる | I5, I6 |
| 円のパスのフレームに `"fill-proportionally"` | 円の外は描かれない | I6 |
| 解像度を持たない 720×720 画素の PNG、`"none"` | 10in × 10in で置かれる | I8 |
| `@frame photo` の本体に図版と段落 | G02329 が一つ、置かない | I9 |
| `@frame photo` の本体に図版が三つ | G02330 が二つ、置かない | I9 |
| `@frame photo` の本体に図版と表 | G02256 が一つ、図版を置く | I9 |

## 受けいれ条件

- A1: InDesign で、上の「InDesign の挙動（未確認）」の各項を確かめ、違いがあれば、この ADR を修正する ADR を書く。
- A2: 写真の欄のある履歴書の見本を PDF で開き、写真が欄の中に、選んだ合わせ方で置かれていることを目で確かめる。

## テスト設計

golem-driver に、外接矩形と画像の大きさから置く矩形を求める関数のテストを、`root ADR 0527 I1` から `I5`、`I8` の名前で足す。
golem-driver に、画像のフレームを持つ小さな本を組み、PDF の内容のストリームの切り抜き（`W n`）と画像の行列（`cm`）を読むテストを、`root ADR 0527 I6` の名前で足す。
I7 は、今の決定性のハッシュと見た目の回帰テストが変わらないことで確かめる。
diagnostic は、golem-eval と golem-project のテストで、`root ADR 0527 I9` の名前で確かめる。
A1 と A2 は、手で確かめ、結果を実装のプルリクエストに書く。

## トレードオフ

InDesign と同じ合わせ方の名前と既定にするので、InDesign の利用者は同じ考え方で使える。
その代わりに、既定の `"none"` では、画像の解像度によって大きさが変わり、フレームからはみ出しやすい。
履歴書の写真のように枠に合わせたいときは、`fit` を書く必要がある。

## 参考文献

- [docs/adr/0052](0052-plugin-abi-version-bump-rule.md)
- [golem-pdf ADR 0008](../golem-pdf/adr/0008-pdf-figures.md)
- [golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0525](0525-shapes-paths-and-line-styles-in-the-layout-ir.md)
- Adobe, "Fitting objects into frames", InDesign User Guide, `https://helpx.adobe.com/indesign/using/fitting-objects-frames.html`（取得できなかった）
- Adobe, "Set content placement options in InDesign", `https://helpx.adobe.com/in/indesign/desktop/automation-and-scripting/merge-data/set-content-placement-options.html`（取得できず、検索の結果の要約だけを読んだ）
- CreativePro, "Frame Fitting Options", `https://creativepro.com/frame-fitting-options/`（同じ）
- one2edit, "InDesign Frame Fitting Options", `https://one2edit.zendesk.com/hc/en-gb/articles/115001847106-10-InDesign-Frame-Fitting-Options`（同じ）
- CreativePro, "Help Squash This Bug: Placed Images Showing Outside the Frame", `https://creativepro.com/help-squash-this-bug-placed-images-showing-outside-the-frame/`（同じ）
- Adobe Community, "Image inserted into InDesign with a different effective ppi", `https://community.adobe.com/questions-671/image-inserted-into-indesign-with-a-different-effective-ppi-1639682`
