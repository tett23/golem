# ADR 0843: 変形断裁と角丸と窓

Status: accepted-pending

## 文脈

本やカバーには、矩形でない形に仕上げるものがある。
角を丸める角丸、輪郭を好きな形に切る変形断裁、内側をくり抜く窓である。
この三つを切る形を、この ADR では型と呼ぶ。

Golem の仕上がりは矩形だけである。
[root ADR 0697](0697-build-book-covers-and-dust-jackets.md) は、型抜きの曲線には個別の仕様が要るとして実装しなかった。
そのため、書き手は型を別のソフトで描き、文字や絵との距離を目で確かめている。

そこで、root [ADR 0697](0697-build-book-covers-and-dust-jackets.md) の「実装しないこと」のうち型抜きの曲線の部分を変える。
型を設定に書き、印刷所に渡す線と、文字や絵との距離の検査に使う。

## 調査した事項

確かめたのは、main のコミット `256b299475ba1dd848f0217714d71f3bf87b36ad` のソースと、2026-12-30 の印刷所の案内である。

### 今の Golem

パスの記法は、絶対座標の `M`、`L`、`C`、`Z` だけを読む（[Geometry.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-geometry/src/Golem/Geometry.hs#L117)）。
`[paths.<名前>]` は、仕上がりの上の端を原点とし、`x-from` で左右のページの鏡映を選ぶ（[仕様書](../specifications.md) の「`style.toml` のパス」）。
角丸の記法と、切る線や折る線を表す版の用途は無い（[Types.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-project/src/Golem/Project/Style/Types.hs#L2510)）。

検査の写し `PageView` は、図版と罫の矩形を持つが、塗りのあるボックスの矩形を持たない（[View.hs](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight/View.hs#L162-L177)）。
文字は、対応表のための `SourceRun` が、クラスタごとの矩形を持つ。

### 型の線の入稿

線の太さは 0.1 mm、塗り足しは 3 mm とする案内が複数ある。

| 印刷所 | 型の線 | 距離とずれ |
| --- | --- | --- |
| [グラフィック](https://www.graphic.jp/data_guide/options/special/thomson) | 0.1 mm の実線。切りは K100、筋は C100、ミシンは M100 | 文字は 2 mm 以上内側。[誤差は 1〜3 mm](https://www.graphic.jp/options/special/thomson) とする |
| [ミスタートムソン](https://mrthomson.jp/dataguide/) | 同じ色の線を別ファイルにする。オーバープリントは外す | 塗り足し 3 mm。ずれは最大 3 mm |
| [キングプリンターズ](https://kingprinters.com/guide/kakou8) | K100%、0.1 mm | 塗り足し 3 mm |
| [栄光（レーザーカット）](https://www.eikou.com/commodity/option/lasercut/) | 0.3 mm、別ファイル | 記載なし |

形に制限を置く印刷所もあり、緑陽社の表紙の窓は [既製の型から選ぶか、独自の型を別の見積もりで頼み](https://www.ryokuyou.co.jp/doujin/option/tomson.html) 、ねこのしっぽの変形断裁は [曲線と斜めを受けない](https://www.shippo.co.jp/neko/price/op/henkei.shtml) 。

### 角丸の入稿

角丸の半径は、図形で描かず注文で伝える案内が多い。
[栄光](https://www.eikou.com/commodity/option/kadomaru/) は 5 mm、[ねこのしっぽ](https://www.shippo.co.jp/neko/price/op/kadomaru.shtml) は 10 mm、[しまや出版](https://www.shimaya.net/option/kado.html) は 5 か 10 mm で、どれも小口側の 2 か所を丸める。
[グラフィック](https://www.graphic.jp/options/special/round_corners) は、カードの角丸を図形で描くと印刷されると注意する。

## 実装すること

### 型の書き方

`style.toml` に、任意の表 `[page.die]` を足す。

```toml
[page.die]
corner-radius = "5mm"
corners = "fore-edge"

# または
[page.die]
outline = "shape"
windows = ["moon"]
```

| キー | 値 | 既定 |
| --- | --- | --- |
| `corner-radius` | 0 より大きい長さ | 角丸なし |
| `corners` | `"fore-edge"`（小口側の 2 か所）、`"all"`（4 か所） | `"fore-edge"` |
| `outline` | 仕上がりの輪郭にする `[paths]` の名前 | 仕上がりの矩形 |
| `windows` | 窓にする `[paths]` の名前の配列 | 空 |

`corners` の既定は、上の三社が小口側の 2 か所を丸めることによる。
小口の無い左右固定モードの本では、`corners = "all"` を必須とする。
`corner-radius` と `outline` は併記できず、`windows` はどちらとも、また単独でも書ける。

型に使うパスは、閉じた部分パスをちょうど一つ持つ。
見開きモードでは、`x-from` を `inside` か `outside` とする。
一枚の紙の表と裏は同じ位置で切れるので、左右のページで鏡に映らない型は作れないためである。

型は、判型と塗り足しを変えない。
TrimBox は `size` の矩形のままとし、輪郭の外接矩形がそれに一致することを求める。
輪郭の外側は、今の矩形の塗り足しの内側にすべて入る。

`golem cover` の JSON にも、`cornerRadiusMm`、`corners`、`outline`、`windows` をキーとする任意の `die` を足す。
`outline` と `windows` の要素には、パスの記法の文字列を書く。
座標の単位は mm、原点は断裁矩形の左上、`y` は下を正とする。
`kind` が `cover` のときの小口側は、一枚の四隅とする。
`kind` が `jacket` のときは、角が袖の端になるので、`cornerRadiusMm` を拒む。

### 版の用途

`[[plate]]` の `role` に、`cut`（切る線）、`crease`（折り筋）、`perforate`（ミシン目）を足す。
どれも加工版として扱い、[root ADR 0660](0660-print-plate-contract.md) の `overprint` の明示と、[root ADR 0838](0838-check-finishing-plates-by-role.md) の `finishing-plates` の検査を当てる。
線は仕上がりの端に重なるので、同じ ADR の `finishing-limits` では `min-line` だけを調べ、残る二つの距離は知らせにも数えない。
`plates.json` は、[root ADR 0839](0839-name-foils-and-debossing-on-plates.md) の version 2 で書く。
`crease` と `perforate` の線は書き手が図やパスで描き、Golem が自動で描くのは型の `cut` の線だけとする。

### 型の線を書く場所

本文の本では、型を各ページに描かない。
`production.json` の隣に、型の線だけを描いた一ページの `die.pdf` を書く。
ページボックス、トンボ、出力インテントは、本文の 1 ページ目と同じにする。

`[page]` に `panels` を書いた一枚ものでは、`role = "cut"` の版をちょうど一つ宣言すると、型の線を、その版の濃度 100% のオーバープリントで、ページの最後に描く。
このとき `die.pdf` は書かない。
その版を PDF に残すか別の PDF にするかは、[root ADR 0840](0840-write-finishing-plates-as-separate-pdfs.md) の `finishing-plates` に従う。
版の宣言が無ければ、本文の本と同じく `die.pdf` を書き、二つ以上あれば描く先が決まらないのでエラーとする。
`golem cover` は、`finishing.json` の隣に `die.pdf` を書く。

線は太さ 0.1 mm の実線とし、`die.pdf` では K100% で描く。
角丸は線で描かず、半径と角を JSON に書いて注文で伝える。
角丸だけの型では、`die.pdf` も書かない。

`[production]` の無い本に `[page.die]` を書けば、エラーとする。
型の指示を載せる `production.json` が無く、型が印刷所に伝わらないためである。
ただし、`cut` の版をちょうど一つ宣言した一枚ものに `outline` か `windows` を書き、`corner-radius` を書かないときは通す。
型の線がすべてその版に出るからである。

### JSON の `die`

`production.json` と `finishing.json` の `die` は、同じ形とする。
キーは必ずすべて書き、`production.json` では次の順に並べる。

| キー | 型 | 意味 |
| --- | --- | --- |
| `outline` | パスか null | 輪郭 |
| `corners` | オブジェクトか null | `radiusMm` と、丸める角の配列 `at` |
| `windows` | パスの配列 | 窓 |
| `plate` | 文字列か null | 線を描いた `cut` の版の名前。別の PDF に分けたときは `finishing-plates.json` から引く |
| `pdf` | 文字列か null | 線だけの PDF のファイル名 |
| `pdfSha256` | 文字列か null | その SHA-256 |

パスは命令の配列とし、`["M",x,y]`、`["L",x,y]`、`["C",x1,y1,x2,y2,x,y]`、`["Z"]` で書く。
座標は、対の PDF の左下を原点とする pt で、`trimBox` と同じ丸めとする。
`at` は、`topLeft`、`topRight`、`bottomRight`、`bottomLeft` のうち丸める角を、この順で書く。
見開きモードの `production.json` では、1 ページ目の座標と角を書く。
偶数ページは、TrimBox の縦の中心線で左右を入れ替えたものである。

型のあるカバーの `finishing.json` は、[root ADR 0842](0842-write-production-instructions.md) が決めた version 2 で書く。
`production.txt` には、角丸の半径と角、輪郭と窓の数、`die.pdf` の名前を書く。

### 型の検査

型の形の誤りは、ビルドを止めるエラーとする。
新しいコード（番号は実装のときに空いているものを使う）を、原因ごとに分ける。

- `[production]` が無く、上の例外にも当たらない。
- 部分パスが一つでないか閉じていない、または自分と交わるか接する。
- 輪郭の外接矩形の辺が、TrimBox の辺から 0.01 mm を超えて離れる。
- 窓が輪郭の外に出るか輪郭に接する、または窓どうしが重なるか接する。
- 角丸の半径が、丸める角の並ぶ辺に収まらない。

文字と型の距離は、`golem preflight` の新しい検査 `die-clearance` で見る。
文字の矩形が型の線から `min` より近いか、切り落とされる側に掛かれば知らせる。
`min` の既定は、公開されたずれの最大の 3 mm とする。

塗りと型の距離は、新しい検査 `die-bleed` で見る。
図版か塗りのあるボックスの端が、型の線から塗り足しの幅より近くにあれば知らせる。
線を越えて塗り足しの幅まで続く塗りは、端が線から離れるので知らせない。

どちらの検査も、今の検査が見る TrimBox の辺に重なる線を除き、`print` では warning、`basic` では off とする。

### 曲線の扱い

曲線の交差と距離は、有理数の折れ線に直して決める。
三次ベジェ曲線を中点で分け、二つの制御点が、両端を結ぶ線分から 0.001 mm 以内に入るまで繰り返す。
曲線は四つの点の凸包に入るので、折れ線と曲線の差も 0.001 mm 以内になる。
折れ線の交差と内外は、浮動小数点を使わずに正確に決める。
したがって、判定の誤差は 0.001 mm の二倍を超えず、0.1 mm の線の太さより十分に小さい。

角丸の弧は、検査のときだけ、四分円ごとに一つの三次ベジェ曲線で近似する。
この近似の差は半径の 0.03% ほどなので、半径 10 mm でも 0.003 mm に収まる。

## 実装しないこと

- 折りの位置から `crease` の線を自動で描かない。折りは [root ADR 0797](0797-draw-fold-marks-from-panel-widths.md) の折りトンボで示す。
- ページごとに違う型、型の面付け、印刷所ごとの既製の型の一覧と線の色は扱わない。
- 切った後の見え方は shem の [ADR 0146](https://github.com/tett23/shem/blob/main/docs/adr/0146-preview-die-cut-covers.md) が受け持ち、画面用の PDF、HTML、EPUB は型を無視する。

## 型とデータ構造

```haskell
data DieShape = Rounded !Rational !Corners | Outline !Text | PlainRect
data Corners = ForeEdge | AllCorners
data DieDef = DieDef {dieShape :: !DieShape, dieWindows :: ![Text]}
```

`Style` に `stPageDie :: Maybe DieDef` を、`PageView` に塗りのあるボックスの外接矩形 `pvFills :: [Rect]` を足す。
`pvFills` には、ページの地とフレームの塗りを、塗り足しを含む大きさで入れる。

## 不変条件

- I1: 型を書かない本とカバーの出力は、この変更の前と同じバイト列である。
- I2: 型を書いても、TrimBox、BleedBox、改ページは変わらない。
- I3: 本文の本では、型を足しても印刷用 PDF のバイト列は変わらない。
- I4: 輪郭か窓のある型は、`die.pdf` か `cut` の版のちょうど一方に線を持ち、角丸だけの型はどちらにも持たない。
- I5: JSON の `die` の座標は、線を描いた PDF の座標と一致する。
- I6: 折れ線の頂点は曲線の上にあり、折れ線と曲線の差は 0.001 mm 以下である。
- I7: 形の誤りが一つでもあれば、PDF と JSON を書かない。
- I8: 文字の矩形が型の線から `min` 以上離れ、切り落とされる側に無ければ、`die-clearance` は出ない。
- I9: 見開きモードで `corners` が `fore-edge` のとき、`at` は 1 ページ目ののどと反対側の二つの角である。
- I10: 本文のビルドが通れば、型の輪郭、窓、角丸のどれも、`production.json` か `cut` の版の線に載る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[page.die]` が無い | 出力が変わらない | I1 |
| `[production]` の無い本文の本と、`cut` の版の無い一枚もの | エラー | I7, I10 |
| `[production]` の無い、`cut` の版が一つの一枚もので、窓だけ、角丸だけ、窓と角丸 | 通る、エラー、エラー | I7, I10 |
| 半径 5 mm の角丸だけ | 線なし、JSON に半径と二つの角 | I2, I3, I4 |
| 左綴じと右綴じの `fore-edge` | `at` は右の二つと、左の二つ | I9 |
| 外接矩形が 0.01 mm 小さい輪郭 | 通る | I5, I7 |
| 外接矩形が 0.02 mm 小さい輪郭 | エラー | I7 |
| 八の字の輪郭 | エラー | I7 |
| 一点で接する二つの窓 | エラー | I7 |
| 曲線の無い輪郭 | 折れ線がもとの輪郭と等しい | I6 |
| 線からちょうど 3 mm の文字 | 知らせない | I8 |
| 窓の内側の文字 | warning | I8 |

## 受けいれ条件

- A1: 曲線の輪郭と窓を持つ見本の本で、`die.pdf` の線の座標が `production.json` の `die` と一致する。
- A2: 窓のある `golem cover` で、`die.pdf` と version 2 の `finishing.json` ができる。
- A3: `panels` と `cut` の版を持つカバーで、線がその版だけに 0.1 mm で出る。
- A4: A2 の出力を、shem の [ADR 0146](https://github.com/tett23/shem/blob/main/docs/adr/0146-preview-die-cut-covers.md) の実装が読める。

## テスト設計

I1 から I5 は、型の無い本、角丸の本、窓のある本を組み、バイト列と PDF の演算子を比べる。
I6 は、乱数で作った三次ベジェ曲線の点をパラメータで求め、折れ線との距離を有理数で確かめる。
I7 は、誤りの原因ごとに一つの設定を置き、コードと、出力が無いことを確かめる。
I8 は、文字を 1 sp ずつ線に近づけ、境で結果が変わることを確かめる。
I9 は、左右の綴じの本で `at` を読む。
I10 は、`[production]` の有無、`cut` の版の有無、三つの型の書き方のすべての組で確かめる。
A3 は `shem separate` の版の画像で、A4 は shem の `cover-preview` で確かめる。
名前は `root ADR 0843 I6: a flattened curve stays within the tolerance` の形とする。

## トレードオフ

型を各ページに描かないので、本文の PDF だけを見ても型は分からない。
代わりに、型の線が刷られる事故を避けられる。

`die-clearance` の既定の 3 mm は、2 mm を求める印刷所には厳しいので、設定で狭める。
窓や輪郭の形を受けるかは印刷所によって違い、Golem は判定しない。

## 参考文献

- [root ADR 0660](0660-print-plate-contract.md)、[root ADR 0697](0697-build-book-covers-and-dust-jackets.md)、[root ADR 0797](0797-draw-fold-marks-from-panel-widths.md)、[root ADR 0842](0842-write-production-instructions.md)。
- 印刷所の案内は、「調査した事項」の表と本文のリンクに示した。
