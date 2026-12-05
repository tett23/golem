# ADR 0525: フレーム、罫線、パスをレイアウト IR の形にまとめ、原稿にパスを書けるようにする

Status: superseded-pending [{"part":"実装すること の 描く順","by":["docs/adr/0533-draw-frames-first-and-their-borders-across-the-gutter.md"],"kind":"replace"},{"part":"不変条件 の I2","by":["docs/adr/0533-draw-frames-first-and-their-borders-across-the-gutter.md"],"kind":"replace"},{"part":"実装すること の `style.toml` のパス","by":["docs/adr/0571-name-path-anchor-points.md"],"kind":"supplement"}]

## 文脈

Golem は、本のほかに、履歴書のような様式の文書も組めるようにしたい。
履歴書は、縦と横の罫で区切った欄に文字を書く様式であり、欄の形は単純な表にならない。
そのため、ページの任意の位置にパスを置き、そのパスに太さのある線を引く機能が要る。

今の Golem には、ページに任意の線を引く機能が無い。
罫線は、段落と見出しの罫、脚注と区切りの罫、表の横の罫、段落スタイルの囲みの枠に限られる。
テキストフレームは閉じたパスの内側に文字を置くが、パスそのものは描かない。
さらに、テキストフレームのパスと罫線の帯は、別の型で持たれている。

メンテナーは、2026-12-03 に、次のことを決めた。

- フレーム、罫線、パスを、IR で一つの形にまとめる。
- パスは、`style.toml` のほかに、原稿（`.gm` のファイル）にも直接書ける。
  パスに `@style` を当てると、見た目として線が引かれる。
- テキストフレームには、罫線の指定のどの線の種類も、枠の線として当てられる。
- パスの座標は、「幾何の隔離」を保って、レイアウト IR に入れる。
  意味論 IR には、`@frame` と同じく、置く位置だけを残す。

画像をフレームの中身にすることは [root ADR 0527](0527-images-as-the-content-of-frames.md) で、表の罫は [root ADR 0526](0526-table-styles-with-vertical-rules.md) で、マスターページを原稿から選ぶことは [root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md) で決める。

## 調査した事項

origin/main（[302bbe5](https://github.com/tett23/golem/commit/302bbe53ead4e3265a91454e1b5681b293a63d79)）で、次のことを確かめた。

- 「幾何の隔離」は、意味論 IR が幾何の情報を持たず、幾何をレイアウト IR に隔離し、PDF の経路だけがそれを読むと定める（`docs/specifications.md` の 372-376 行）。
- パスの記法は、`M`、`L`、`C`、`Z` の絶対座標の SVG のパスのデータであり、今は `style.toml` にだけ書く（`docs/specifications.md` の「パスの記法」、8113 行から）。
  読めないパスのデータは、`style.toml` の値の誤り（G03006）になる（[Types.hs#L2641](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-project/src/Golem/Project/Style/Types.hs#L2641)）。
- テキストフレームは `[frames.<名前>]` で定義し、`style.toml` の型 `FrameDef` は、矩形か閉じたパス、`x-from`、段落スタイル、書字の方向、回り込み、マスターページが置くときの文字を持つ（[Types.hs#L1297-L1317](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-project/src/Golem/Project/Style/Types.hs#L1297-L1317)）。
  座標の原点は仕上がりの寸法の上の端で、`y` は下へ増え、`x-from` で左右のページに鏡に映す（`docs/specifications.md` の「テキストフレーム」、8132 行から）。
- `@frame <名前>` は、意味論 IR の `FrameBlock`（CBOR のタグ 16）になる。
  フレームを置くページは、同じソースファイルで前にある最も近い行を持つブロックの最後の行のページである（`docs/specifications.md` の「フレームを置く」と「意味論 IR とプラグインの ABI」、8179 行と 8356 行から）。
- 意味論 IR のブロックのタグは、16 まで使われている（[golem-doc.cddl#L21-L35](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-doc/schema/golem-doc.cddl#L21-L35)）。
- プラグインの ABI のバージョンは 9 である（[IR.hs#L123](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-doc/src/Golem/Doc/IR.hs#L123)）。
  仕様書は、9 はまだどのリリースにも含まれていないと書く（`docs/specifications.md` の 3856 行と 8363 行）。
  ABI を変えるとき、今のバージョンがまだリリースに含まれていなければ、バージョンは上げない（[docs/adr/0052](0052-plugin-abi-version-bump-rule.md)）。
- 罫線の指定は、`length`、`weight`、`space-before`、`space-after`、`color`、`style`、`dash`、`gap` などのキーを持つ共通の値の形である。
  `style` は 12 種の線の種類をとる。
  罫線は、長さ `L`、太さ `w` の直線の帯の中に塗りだけで描き、`S`、`J`、`d` を使わない（`docs/specifications.md` の「罫線の指定」、2989-3061 行）。
- 段落スタイルの囲みの角を丸めた枠は、パスを PDF の線（`S`）で描き、破線は `d` のダッシュの配列で、点線は丸い線端と長さ 0 のダッシュで描く（`docs/specifications.md` の 4077-4081 行）。
- golem-pdf の印 `StrokedPath` は、線の太さ、線端、角、ダッシュの配列を書き、ダッシュの位相はいつも 0 で書く（[Writer.hs#L152-L155](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L152-L155)、[Writer.hs#L507-L515](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L507-L515)）。
  スウォッチの色は、塗りと線の両方の色として書く（`k` と `K`、[Writer.hs#L518-L520](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L518-L520)）。
- golem-geometry は、パスの型と線の型（`Stroke`、`LineCap`、`LineJoin`）を持つ（[Geometry.hs#L12-L28](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-geometry/src/Golem/Geometry.hs#L12-L28)）。
  `Golem.Geometry.Polygon` の `flattenPath` は、曲線を、制御点と弦の距離の二乗の許容の誤差 `1/16`（1/4 sp の二乗）で、有理数の点の折れ線にする（[Polygon.hs#L18](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-geometry/src/Golem/Geometry/Polygon.hs#L18)、[Polygon.hs#L39-L40](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-geometry/src/Golem/Geometry/Polygon.hs#L39-L40)）。
- `docs/diagnostics.md` と ADR が使う最大のコードは、G023 の系統で G02317、G033 の系統で G03308 である（`git grep -h -o "G0[23]3[0-9][0-9]" -- docs/adr docs/diagnostics.md`）。
  G02318 から G02320 と G03314 は [root ADR 0526](0526-table-styles-with-vertical-rules.md) が、G02329 から G02332 と G03315 は [root ADR 0527](0527-images-as-the-content-of-frames.md) が、G02333、G02334、G03316 から G03323 は [root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md) が使う。
- golem-eval は golem-project に依存し、golem-project は `Golem.Project.PathData` でパスのデータを読む（`modules/golem-eval/golem-eval.cabal` の 44 行、[Types.hs#L2641](https://github.com/tett23/golem/blob/302bbe53ead4e3265a91454e1b5681b293a63d79/modules/golem-project/src/Golem/Project/Style/Types.hs#L2641)）。
- 仕様書は、パスとフレームの形を `style.toml` にだけ書くと定める（`docs/specifications.md` の 8115 行と 8137 行）。
- 罫線の指定で `S`、`J`、`d` を使わないことは、[golem-driver ADR 0028](../golem-driver/adr/0028-rule-colour-and-style.md) が決めた。

## 実装すること

### レイアウト IR の形

- レイアウト IR に、形（`Shape`）の型を足す。
  形は、次のものを持つ。
  - パス：sp の座標で、仕上がりの寸法の上の端を原点とし、`y` は下へ増える。
  - 横の基準：`x-from`（`left`、`inside`、`outside`）。
  - 線のスタイル：無いか、一つ。
  - 中身：無い、文字（段落スタイル、書字の方向、回り込み、段落）、画像（[root ADR 0527](0527-images-as-the-content-of-frames.md)）のどれか。
- テキストフレームは、中身が文字の形とする。
- 罫線（脚注の区切り線、区切りの罫線、段落と見出しの `rule-before` と `rule-after`、表の罫）は、組んだ後に、一つの線分のパスと線のスタイルを持ち、中身の無い形とする。
- 原稿と `style.toml` のパスは、中身の無い形とする。
- 描くのは、どの形でも、線のスタイルと中身だけとする。
  線のスタイルの無い形は線を描かない。

### 線のスタイル

- `style.toml` の `[line-styles.<名前>]` で、線のスタイルを定義する。
  名前は、スタイルの名前と同じ形とする（違えば G03006）。
- 線のスタイルは、罫線の指定のうち、`weight`（既定は `"0.3pt"`）、`color`、`style`（既定は `"solid"`）、`dash`、`gap` を持つ。
  値の検査は罫線の指定と同じとし（G03006、G03013）、ほかのキーは未知のキーとして G03006 とする。
- 今の罫線の指定（`[notes.rule]` など）は、そのまま書ける。
  罫線の指定の `weight`、`color`、`style`、`dash`、`gap` は、その罫線の線のスタイルになる。

### `style.toml` のパス

- `style.toml` の `[paths.<名前>]` で、名前の付いたパスを定義する。
  キーは、`path`（必須）、`unit`（既定は `mm`）、`x-from`（既定は `left`）、`line-style`（線のスタイルの名前）とする。
  開いた部分パスも閉じた部分パスも書ける。
- `[paths.<名前>]` に `path` が無ければ、G03309 とする。
- マスターページの `paths` に挙げたパスに `line-style` が無ければ、何も描かないので、名前ごとに G03313（警告）とする。
- `[masters.<名前>]` に `paths = ["<名前>", …]` を足し、挙げたパスを、そのマスターページを使うすべてのページに置く。
  名前が `[paths]` に無いときは、名前ごとに G03310 とする。
- `[frames.<名前>]` に `line-style` を足し、フレームの枠の線のスタイルとする。
- `line-style` の名前が `[line-styles]` に無いときは、その値の位置ごとに G03311 とする。
- 長さが 0 の部分パス（すべての点が同じ位置にあるもの）を持つ `style.toml` のパスは、その部分パスごとに G03312 とする。
- 左右固定モードでの `x-from` の `inside` と `outside` は、フレームと同じく G03288 とする。
  原因がフレームと同じ（左右固定モードでは鏡に映せない）なので、コードを分けず、G03288 の文をフレームとパスに広げる。

### 原稿のパス

- ブロックコマンド `@path` を足す。
  引数は、名前付き引数の `d`（パスのデータ、必須）、`unit`（既定は `mm`）、`x-from`（既定は `left`）とする。

```text
@style resume-rule
@path d="M 20 40 L 190 40" unit=mm
```

- `@path` の前に `@style <名前>` を書くと、その名前の線のスタイルをパスに当てる。
  `@path` への `@style` は、段落スタイルでなく `[line-styles]` の名前を指す。
  `@style` は、直後のブロックに当たる。
  直後のブロックが段落なら段落スタイルを、パスなら線のスタイルを当てる。
  表のスタイルは、当面、別のコマンド（[root ADR 0526](0526-table-styles-with-vertical-rules.md) の `@table-style`）で選ぶ。
  `@table-style` を `@style` にまとめることは、文法を決めてから別の ADR で扱う（`docs/roadmap.md` の v1.0.0）。
- 名前が `[line-styles]` に無ければ G02321 とし、そのパスは線を描かない（G02322 は重ねない）。
- `@path` への `@style` に名前付き引数を書けば、引数ごとに G02328 とし、その引数を捨てる。
- `@style` を当てない `@path` は、何も描かないので、G02322（警告）とする。
  書き手の入力が出力に表れないことを、黙らずに知らせるためである。
- `d` が無ければ G02323 とし、そのパスを置かない。
- `d`、`unit`、`x-from` のほかの引数は、引数ごとに G02324 とし、その引数を捨てる。
- `d` がパスの記法として読めなければ G02325 とし、そのパスを置かない。
- `unit` か `x-from` の値の誤りは、値ごとに G02326 とし、そのパスを置かない。
- 長さが 0 の部分パスは、その部分パスごとに G02327 とし、そのパスを置かない。
- `@path` は、`@frame` を書ける場所に書ける。
  入れ物の本体（`@frame`、注、キャプション）に書けば、その入れ物の今のコード（「続けて書いたブロックコマンドと本体」の表の「入れ物を作る本体」の行）とする。
- パスを置くページは、`@frame` と同じ規則で決める。
  `@path` のブロックは、本文の流れで場所を占めない。
- パスの座標と線のスタイルの名前は、評価の時にレイアウト IR に移す。
  golem-eval は、`d` を golem-project の `Golem.Project.PathData` で読み、ソースファイルごとの「原稿の形の表」（番号から、パス、単位を解いた座標、`x-from`、線のスタイルの名前への表）を、評価の結果に意味論 IR と並べて返す。
  golem-* の build-depends は変えない。
  PDF の経路は、この表を `style.toml` から作るレイアウト IR に足し、HTML と EPUB の経路は読まない。
- 意味論 IR には、ブロック `PathBlock`（CBOR のタグ 17）として、そのソースファイルの中の `@path` の番号だけを残す。
  番号は、評価の順（関数を展開した後の順）に 1 から振る。
- プラグインと Emet は、パスを作れる。
  プラグインの ABI と Emet の `Block` では、パスのブロックは、番号の形か、宣言の形（`d`、`unit`、`x-from`、線のスタイルの名前）のどちらかを持つ。
  CBOR では、番号の形は `[17, n]`、宣言の形は `[17, d, unit, x-from, style / null]` とする。
  Golem は、プラグインと Emet が返した宣言の形のブロックを、受け取ったときに `@path` と同じく検査して（G02321、G02322、G02325 から G02327。位置はプラグインの呼び出しの位置）、原稿の形の表に足し、番号の形に置き換える。
  そのため、評価の後の意味論 IR と、HTML と EPUB の経路には、座標が残らない。
  `Golem.Doc.Validate` は、番号の形のブロックのうち、原稿の形の表に無い番号のものと、同じ番号の二つ目からのものを拒む。
  ABI のバージョンは 9 のままとする（[docs/adr/0052](0052-plugin-abi-version-bump-rule.md)）。

### 描く順

- 一つのページでは、次の順に描く。
  1. マスターページの `paths` のパス（挙げた順）と、原稿の `@path` のパス（本の順）。
  2. ページの本文、段落の背景と囲み、表、図版、柱とノンブル（この ADR はこれらの間の順を変えない）。
  3. フレーム（置く順）。
     フレームごとに、画像の中身、枠の線、文字の順に描く。
- 罫線は、今と同じ位置と順に描く。

### 線のスタイルをパスに沿って描く

パスに沿う線は、罫線の指定の帯の描き方を、パスに沿って曲げたものとする。
帯の中心は、パスの上に置く。
帯の前の縁はパスから前の側に `w/2`、後ろの縁は後ろの側に `w/2` の位置にある。
どの計算も、sp の整数で行う。

- **帯で描く部分パス**：軸に平行な一つの線分だけからなる開いた部分パスは、罫線の指定と同じく、帯の中に塗りで描く。
  今の罫線はこの形なので、出力は変わらない。
- **線で描く部分パス**：それ以外の部分パスは、PDF の線（`S`）で描く。
  曲線に沿う帯を塗りで描くには、太さのあるパスの輪郭を求める必要がある。
  段落スタイルの囲みの丸めた枠も、同じ理由で `S` を使う。
- **折れ線**：曲線を含む部分パスは、`flattenPath` で折れ線にし、各点を sp に丸めて（偶数への丸め）から、長さと向きを求める。
  丸めて同じ位置になった続きの点は、一つにまとめる。
  線分の長さは、二乗の和の整数の平方根の切り捨て（sp）とし、部分パスの長さ `L` はその和とする。
- **前の側**：パスでは、罫線の指定の「前」を、ページを見て、パスの進む向きの左手の側とする（`y` が下へ増える座標で、向き `(dx, dy)` に対して `(dy, −dx)` の側）。
  前の側は、`x-from` で鏡に映す前の、書いたとおりのパスで決め、描いたものを鏡に映す。
- **フレームの枠の前の側**：枠では、前の側をフレームの外側とする。
  外側は、部分パスごとに、各線分の中点から法線の向きに 1sp 離れた点が、フレームの形（nonzero の塗りの規則）の外にある側とする。
  矩形のフレームは、`rectPath` が返す閉じたパスを使う。
- **線端と角**：線の種類ごとに、次のとおりとする。
  角の留めの限度は、PDF の既定の 10 とする。

  | 線の種類 | 線端 | 角 |
  | --- | --- | --- |
  | 実線、多重線、三重線、破線 | 突き合わせ（butt） | 留め（miter） |
  | 点線 | 丸（round） | 丸（round） |
  | 和文の点線 | 突き合わせ（butt） | 留め（miter） |
  | 波線 | 突き合わせ（butt） | 丸（round） |

- **実線**：部分パスを、元の曲線のまま、太さ `w` で描く。
- **多重線と三重線**：帯を表の比で前から順に線と間隔に分け、線の部分ごとに、その中心までの距離だけ折れ線をずらしたパスを、その線の太さで描く。
  ずらしたパスの角は、隣り合う二つのずらした線分の交点とし、交点が角から `5w` より遠いときは、二つの線分の端を結ぶ。
- **破線**：線分の長さ `d'` と間隔 `g'` を一定の値に変え、折れ線を `[d' g']` の配列、位相 0 で描く。
  `d'` と `g'` は有理数で求めてから sp に丸める（偶数への丸め）。
  開いた部分パスでは、線分の数 n を罫線の指定と同じく決め、`T = n × d + (n − 1) × g` として、`d' = d × L ÷ T`、`g' = g × L ÷ T` とする。
  閉じた部分パスでは、n を `L ÷ (d + g)` の四捨五入と 1 の大きいほうとし、`d' = d × L ÷ (n × (d + g))`、`g' = g × L ÷ (n × (d + g))` とする。
- **点線と和文の点線**：点の数 n を罫線の指定と同じく決め、点の中心の間隔 `s` を一定にする。
  点線は、長さ 0 の線分と丸い線端の配列 `[0 s]` で描き、和文の点線は、長さ `w` の線分と突き合わせの線端の配列 `[w (s − w)]` で描く。
  長さ 0 の線分に四角い線端を付けた形の向きは、ビューアーによって違いうるためである。
  開いた部分パスでは、`s = (L − w) ÷ (n − 1)` とし、最初の点の中心を始まりから `w/2` に置く（点線の位相は `s − w/2`、和文の点線の位相は 0）。
  n が 1 なら、点を中央に一つ置くため、`s = L` とし、点線の位相を `L/2`、和文の点線の位相を `L/2 + w/2` とする。
  閉じた部分パスでは、n を `L ÷ (w + g)` の四捨五入と 1 の大きいほうとし、`s = L ÷ n`、位相 0 とする。
  `s` は sp に丸める（偶数への丸め）。
  位相を書くため、`StrokedPath` にダッシュの配列の位相を足す。
- **波線**：半周期の数 m を罫線の指定と同じく決め、折れ線の上に半周期の境目を等しい長さの間隔で置く。
  閉じた部分パスでは、継ぎ目で波がつながるように、m を偶数に丸める（奇数なら 1 を足す）。
  各半周期は、境目を結ぶ 3 次ベジエ曲線とし、制御点を半周期の `1/3` と `2/3` の位置から、その位置の法線の向きに `4a/3` だけ離す。
  線分の中の位置の法線はその線分の法線とし、折れ線の頂点の法線は、前後の線分の単位の法線の和の向きとする。
  曲線は、太さ `t` の線で描く。

### 各ターゲット

- PDF だけがパスとフレームの枠を描く。
- HTML、EPUB、プレーンテキストは、`@path` にも、マスターページのパスにも、フレームの枠にも、何も書かない。
  フレームの位置と形を使わないのと同じ理由である。
- golem preflight は、パスとフレームの枠の線を、罫線と同じく、細すぎる線（G09018）と総インキ量（G09015）の検査の対象にする。
- LSP は、`@path` の前の `@style` で `[line-styles]` のキーを、`paths` と `line-style` の値で `[paths]` と `[line-styles]` のキーを補完する。
- `golem fmt` は、`@path` を、ほかのブロックコマンドと同じく整形する。

### diagnostic

| コード | 重大度 | 原因 |
| --- | --- | --- |
| G03309 | エラー | `[paths.<名前>]` に `path` が無い |
| G03310 | エラー | マスターページの `paths` の名前が `[paths]` に無い |
| G03311 | エラー | `line-style` の名前が `[line-styles]` に無い |
| G03312 | エラー | `style.toml` のパスに、長さが 0 の部分パスがある |
| G03313 | 警告 | マスターページの `paths` のパスに `line-style` が無く、何も描かない |
| G02321 | エラー | `@path` に当てた `@style` の名前が `[line-styles]` に無い |
| G02322 | 警告 | `@path` に `@style` が無く、何も描かない |
| G02323 | エラー | `@path` に `d` が無い |
| G02324 | エラー | `@path` に、`d`、`unit`、`x-from` のほかの引数がある |
| G02325 | エラー | `@path` の `d` がパスの記法として読めない |
| G02326 | エラー | `@path` の `unit` か `x-from` の値が誤っている |
| G02327 | エラー | `@path` のパスに、長さが 0 の部分パスがある |
| G02328 | エラー | `@path` への `@style` に名前付き引数がある |

### 文書

- 仕様書の「幾何の隔離」に、原稿の `@path` の座標は評価の時にレイアウト IR に移り、意味論 IR には残らないと書く。
  レイアウト IR を `style.toml` から作ると書いた箇所（全体の流れの図と、PDF の経路の説明）に、原稿の形の表も足す。
- 仕様書の「パスは `style.toml` にだけ書き」（8115 行）を、原稿の `@path` を含む形に直す。
  「フレームの形と位置は `style.toml` にだけ書き」（8137 行）は、フレームについては変わらないので残す。
- 仕様書に「パスと線のスタイル」の節を足し、「パスの記法」に原稿の `@path` と `[paths]` を、「テキストフレーム」に枠を、マスターページの節に `paths` を足す。
- 仕様書の「罫線の指定」の、`S`、`J`、`d` を使わないという文に、帯で描かない部分パスは除くと足す。
- `golem-doc.cddl`、使い手のマニュアル、`docs/diagnostics.md` を直す。
- 見本として、JIS の様式と厚生労働省の様式の履歴書を、写真の欄のあるものと無いものの 4 つ組む。
  写真の欄は、[root ADR 0527](0527-images-as-the-content-of-frames.md) の画像のフレームで組み、画像は見本と分かる人影の図とする。

### ステータスの記録

採択したら、次の ADR のステータスに、今の要素を残したまま、次の要素を足す。

- [golem-driver ADR 0028](../golem-driver/adr/0028-rule-colour-and-style.md)：`{"part":"PDF の描き方","by":["docs/adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md"],"kind":"supplement"}`（帯で描かない部分パスは `S`、`J`、`d` を使う）
- [golem-driver ADR 0024](../golem-driver/adr/0024-rule-spec-and-footnote-separator.md)：`{"part":"罫線の指定","by":["docs/adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md"],"kind":"supplement"}`（罫線の指定の線の部分が線のスタイルになる）
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)：`{"part":"実装すること","by":["docs/adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md"],"kind":"supplement"}`（フレームが形になり、枠の線を持つ）

## 実装しないこと

- 段落スタイルの囲みの枠と背景を、形にまとめること。
  囲みは段落と一緒に流れて大きさが決まるので、決まった位置の形とは扱いが違う。
- 図版の輪郭（`[outlines]`）を形にまとめること。
  輪郭は画像の座標で書き、線を描かない。
- 原稿にテキストフレームの形を書くこと（`@frame` の名前は `style.toml` のフレームだけを指す）。
- 線端と角の形、枠の線の位置（内側、外側）を、線のスタイルごとに選べるようにすること。
- 枠の太さの分だけ、フレームの中の文字を内側に寄せること。
- 形の塗り。

## 不変条件

- I1: 同じ入力から組んだ PDF のバイト列は等しい。
- I2: パスも線のスタイルも枠も使わない本（`[paths]` や `[line-styles]` を定義していても）の PDF、HTML、EPUB、プレーンテキストは、この ADR の前と等しい。
- I3: 軸に平行でない線分か曲線を含む実線の部分パスは、部分パスごとに一つの `S` で描かれ、その太さは `weight` と等しい。
- I4: 開いた部分パスの破線では `|n × d' + (n − 1) × g' − L| ≤ n` sp、閉じた部分パスの破線では `|n × (d' + g') − L| ≤ n` sp を満たす。
- I5: 開いた部分パスの点線と和文の点線では、n ≥ 2 のとき `|(n − 1) × s − (L − w)| ≤ n` sp を満たし、n = 1 のとき点の中心は始まりから `L/2` にある。閉じた部分パスでは `|n × s − L| ≤ n` sp を満たす。
- I6: 多重線と三重線は、線で描く部分パスごとに、線の種類の線の本数だけの `S` で描かれ、線は罫線の指定の表の比の順に、前の側から置かれる（たとえば `"thick-thin"` では太い線が前、`"thin-thick"` では細い線が前にある）。
- I7: `x-from` が `inside` か `outside` のパスを奇数と偶数のページに描くと、二つの描いたものは、仕上がりの寸法の縦の中心線について鏡像である。
- I8: 評価の後の意味論 IR は、原稿とプラグインと Emet のどのパスについても座標を持たない（`PathBlock` は番号だけを持つ）。
- I9: G03310 から G03313、G02321 から G02328 は、それぞれ原因の一つごとにちょうど一つ出る。
- I10: 閉じた部分パスの波線の半周期の数は偶数である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| パスも枠も無い本 | 出力はこの ADR の前と等しい | I2 |
| `[paths.a]` を定義し、どこからも使わない | 出力はこの ADR の前と等しい | I2 |
| 脚注の区切り線のある本 | 区切り線の出力はこの ADR の前と等しい | I2 |
| 斜めの二点の開いたパスの実線 | `S` が一つ、太さは `weight` | I3 |
| 円の閉じたパスの実線 | `S` が一つ | I3 |
| 開いたパスの破線で、`L` がちょうど `d` | 線分が一つ | I4 |
| 閉じたパスの破線で、`L` が `d + g` より短い | 線分が一つ | I4 |
| 開いたパスの点線で、`L` が `w` と等しい | 点が一つ、中心は `L/2` | I5 |
| 円の閉じたパスの点線 | 間隔の和は `L` から n sp 以内 | I5 |
| 円の閉じたパスの波線で、規則の m が奇数 | 半周期は m + 1 個 | I10 |
| 矩形のフレームの枠の `"thick-thin"` | `S` が二つ、太い線が外側 | I6 |
| 矩形のフレームの枠の `"thin-thick"` | `S` が二つ、細い線が外側 | I6 |
| 時計回りと反時計回りの同じ形のフレームの枠の `"thick-thin"` | どちらも太い線が外側 | I6 |
| `x-from = "outside"` の `"thick-thin"` のパスを左右のページに描く | 二つは鏡像 | I6, I7 |
| `@style` の無い `@path` | G02322 が一つ、何も描かない | I9 |
| `@path d="M 0 0 L 0 0"` に `@style` | G02327 が一つ、置かない | I9 |
| `@path` に `d` も `x` と `y` という引数もある | G02324 が二つ、パスは置く | I9 |
| `@style none-such` の `@path` | G02321 が一つ、G02322 は無い | I9 |
| `paths = ["x", "y"]` で、どちらも未定義 | G03310 が二つ | I9 |
| `@path` を含む章の意味論 IR の CBOR | パスの座標を含まない | I8 |
| 宣言の形の `PathBlock` を返すプラグインのブロックコマンド | パスが描かれ、評価の後の意味論 IR は番号の形だけを持つ | I8 |
| 宣言の形の `PathBlock` の `d` が読めないプラグイン | G02325 が一つ、呼び出しの位置 | I9 |
| 同じ本を二度組む | 同じバイト列 | I1 |

## 受けいれ条件

- A1: 見本の 4 つの履歴書を PDF で開き、線が様式の位置に引かれ、文字と写真が欄の中に収まっていることを目で確かめる。

## テスト設計

golem-geometry に、折れ線の長さ、ずらしたパス、前の側、破線と点線の長さの調整、波線の半周期の数のテストを、`root ADR 0525 I4`、`I5`、`I6`、`I10` の名前で足す。
golem-driver に、パスと枠を持つ小さな本を組み、PDF の内容のストリームの `S`、`w`、`J`、`j`、`d` を読むテストを、`root ADR 0525 I3`、`I6`、`I7` の名前で足す。
golem-eval と golem-project に、diagnostic のテストを `root ADR 0525 I9` の名前で、`@path` の意味論 IR のテストを `root ADR 0525 I8` の名前で足す。
I1 は、見本を決定性のハッシュ（`scripts/determinism/hashes.txt`）に足して確かめる。
I2 は、今の決定性のハッシュと見た目の回帰テストが変わらないことでも確かめる。
A1 は、見本を組んで目で確かめ、結果を実装のプルリクエストに書く。

## トレードオフ

原稿にパスを書けるので、様式の文書を原稿だけで組める。
その代わりに、原稿の中に、リフローの出力には表れない記述が増える。
座標はレイアウト IR に移すので、意味論 IR と HTML と EPUB の経路は座標を扱わない。

曲線に沿う破線、点線、多重線、波線は、折れ線から求めるので、元の曲線から許容の誤差の分だけ離れうる。
実線と、軸に平行な一つの線分の罫線には、この誤差は無い。

## 参考文献

- [golem-driver ADR 0024](../golem-driver/adr/0024-rule-spec-and-footnote-separator.md)
- [golem-driver ADR 0028](../golem-driver/adr/0028-rule-colour-and-style.md)
- [docs/adr/0052](0052-plugin-abi-version-bump-rule.md)
- [docs/adr/0271](0271-paragraph-backgrounds-and-borders.md)
- [root ADR 0437](0437-paths-and-the-box-model.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0496](0496-share-the-paint-types-of-paths.md)
- [root ADR 0508](0508-fixed-command-signatures.md)
- [root ADR 0526](0526-table-styles-with-vertical-rules.md)
- [root ADR 0527](0527-images-as-the-content-of-frames.md)
- [root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md)
- ISO 32000-1:2008, 8.4.3（線の太さ、線端、角、ダッシュ）
