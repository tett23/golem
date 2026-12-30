# ADR 0838: 加工版を用途に応じて検査する

Status: accepted-pending

## 文脈

`golem preflight` は、箔やニスの版を、プロセスカラーのインキと同じように検査する。
たとえば総インキ量の検査は、刷らない代替色の C、M、Y、K を、紙に載るインキとして数える。

逆に、加工版に固有の誤りを止める検査は無い。
箔のスウォッチのオーバープリントを切ると、箔の下の印刷が白く抜け、箔押しの位置がずれたときに白が見える。

この ADR では、`role` が `spot` でも `white` でもない版を**加工版**と呼ぶ。
[root ADR 0660](0660-print-plate-contract.md) の実装と仕様書、[shem ADR 0145](https://github.com/tett23/shem/blob/main/docs/adr/0145-read-plates-json-version-2.md) の `All` を止める規則は、`white` も加工版に含めるので、この ADR とは範囲が違う。
加工版の代替色をインキの量として数えることをやめ、抜き、描く順と、線の太さや断裁線からの距離を検査する。

## 調査した事項

ソースは、main のコミット `256b29947` で読んだ。

### 今の検査

- G09015（総インキ量）は、使ったスウォッチの代替色の和を `max` と比べる（[Preflight.hs の 557 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight.hs#L557-L567)）。
  `plates` のスウォッチで代替色の和を調べることは、[root ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md) が決めた。
- G09021（C、M、Y の版に出る色）は、`Separation` の `All` を除く特色の色空間を、すべて C、M、Y に出る色と数える（[同 736 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight.hs#L736-L745)）。
- G09004（小さすぎる文字）は、代替色のうち 0 でない成分の数を、文字のインキの数とする（[同 247 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight.hs#L247-L251)）。
- G09018（細すぎる線）の `min` は、どの色の線にも同じ値を当てる（[同 592 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight.hs#L592-L604)）。
- `spot` でない版（`white` を含む）のスウォッチには、`overprint-stroke` と `overprint-fill` を書く必要があるが、値はどちらでもよい（[Types.hs の 4456 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-project/src/Golem/Project/Style/Types.hs#L4456-L4461)）。
- 検査の重大度に選べるのは、`error`、`warning`、`off` だけである（[Rules.hs の 327 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-preflight/src/Golem/Preflight/Rules.hs#L327-L329)）。
- PDF の塗りを読む `paintsOf` は、ページ、演算子、色空間、濃度を返し、範囲とオーバープリントは返さない（[Paint.hs の 61 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-pdf/src/Golem/Pdf/Paint.hs#L61-L74)）。

Shem の総インキ量の検査は、CMYK の 4 版だけを足し、特色、白、ニス、箔と高さは足さない（[shem ADR 0093](https://github.com/tett23/shem/blob/main/docs/adr/0093-offset-print-conditions.md)）。

### 規格の条件

PDF の中で加工の工程を表す ISO 19593-1 は、2018 年版の公開プレビューを箇条 6.5.1 まで読めた。
印刷内容に重ねる工程について、読めた範囲（6.3.3 と 6.4）に次の条件がある。
特色で塗り、線と塗りのオーバープリントを真にし、透明を使わず、印刷内容を工程の上に描かない。
2026 年 10 月に 2018 年版を置き換えた第 2 版の本文は、読めていない。

### 印刷所の案内

| 内容 | 案内 |
| --- | --- |
| 箔の下の印刷を白く抜かない | [大陽出版](https://www.taiyoushuppan.co.jp/doujin/product/kihon/hotstamp-data.php)、[栄光](https://www.eikou.com/making/special-binding/)、[ねこのしっぽ](https://www.shippo.co.jp/neko/price/op/foil_stamp.shtml)、[トム出版](https://www.tomshuppan.co.jp/manual/tokushu_genkou_sakusei.html) |
| 箔の位置のずれ | 1〜2 mm（[グラフィック](https://www.graphic.jp/options/special/foil_stamp)） |
| 箔の最小の線 | 0.1 mm（[浅田屋](https://haku-asadaya.com/contents/data-guide/)）、0.5 mm（栄光）、1 mm（ねこのしっぽ） |
| 断ち切りと折り目からの距離 | 断ち切りから 3 mm、折り目から 5 mm 内側（[緑陽社](https://www.ryokuyou.co.jp/doujin/option/haku.html)） |

最小の線は社によって 10 倍違うので、共通の既定値は選べない。

## 実装すること

### インキの数え方

| 検査 | `plates` のスウォッチの扱い |
| --- | --- |
| G09015 | 数えない。`cmyk` のスウォッチの C、M、Y、K だけを足す |
| G09021 | 加工版の色材を除いて判定する。残る色材が無ければ数えない |
| G09004 | 濃度が 0 でない版の数を、インキの数とする |

G09015 の扱いは、shem [ADR 0093](https://github.com/tett23/shem/blob/main/docs/adr/0093-offset-print-conditions.md) にそろえる。
G09021 は、`spot` と `white` の色材を今と同じく数える。

### 抜きと描く順の検査

`golem preflight` に規則 `finishing-plates` を足す。
`print` と `basic` の重大度は `error`、`screen` と `none` では `off` とする。
次の三つを、新しいコード（番号は実装のときに空いているものを使う）で知らせる。

- **抜き**: 加工版を塗る演算子のオーバープリントが切れている。
  塗りと文字では `op`、線では `OP` を見る。
- **透明**: 加工版を、1 未満の不透明度、soft mask、`Normal` でない描画モードで塗る。
- **上の印刷**: 加工版の塗りの後に、同じページで、範囲の重なる印刷内容を塗る。

印刷内容とは、トンボを除き、プロセスカラー、`spot`、`white` のどれかで塗るものと画像である。
プロセスカラー、`spot`、`white` の成分を 0 でない濃度で持つ `DeviceN` の塗りは、加工版も含んでいても印刷内容に数え、前に塗った加工版と比べる。
加工版を含まない塗りは、濃度が 0 でも下の版を抜くので、印刷内容に数える。
刷った後に箔を押せば隠れるので、オーバープリントする墨の文字も、加工版の上にあれば知らせる。

重なりは、塗る範囲が正の面積を共有するときとし、辺や角が接するだけなら数えない。
パスは線の太さと切り抜きを当てた形、文字は字形の外接矩形、画像は置いた矩形を範囲とする。
Golem の PDF の書き手は Tiling Pattern と Type3 の字形を書かず、未採択の草案 0841 の取り込みはそれらの中の版を拒むので、この検査から漏れる加工版の塗りは無い。

diagnostic は、版と種類ごとに一つにまとめ、ページと直し方を示す。

### 線の太さと距離の検査

規則 `finishing-limits` を足す。
`print` の重大度は `warning`、`basic`、`screen`、`none` では `off` とする。
印刷所の値は、`preflight.toml` に用途ごとに書く。

```toml
[finishing-limits]
severity = "warning"
roles = [
  { role = "foil", min-line = "0.5mm", edge-clearance = "3mm", fold-clearance = "5mm" },
]
```

- `min-line` は、その用途の線の最小の太さである。
  書いた用途の線は、G09018 の代わりにこの値で調べる。
- `edge-clearance` は、塗る範囲と、仕上がりの四辺との最小の距離であり、外へ出る塗りでは 0 とする。
- `fold-clearance` は、塗る範囲と、[root ADR 0797](0797-draw-fold-marks-from-panel-widths.md) の折りの位置との最小の距離である。

ちょうど等しい値は足りているとし、同じ `role` を二度書くこと、`spot` か `white` を書くこと、負の長さは、設定の誤りとする。

三つの値に既定は置かない。
塗った加工版の用途に、当てはまる値が書かれていなければ、新しいコードの notice を用途ごとに一つ出し、足りないキーの名前と、印刷所に確かめることを示す。
`fold-clearance` は、折りのあるページをその用途で塗るときだけ、足りないキーに数える。
notice の重大度は変えられず、規則が `off` なら出さない。

### 変える決定

- root [ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md) の「G09015」のうち、`plates` のスウォッチで代替色の和を調べる部分を変える。
- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) の G09004 の条件のうち、版の数の数え方を、`plates` のスウォッチについて変える。
- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) の G09018 の条件を、`min-line` を書いた用途の線について変える。
- [root ADR 0232](0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md) の G09021 の条件のうち、`Separation` と `DeviceN` を値によらず数える部分を、加工版の色材について変える。

## 実装しないこと

- `min-line` は線として描いたものだけを見て、塗りの細い部分と隙間の幅は調べない。
- 断裁と筋の線の扱いは、root [ADR 0843](0843-cut-pages-to-a-die-shape.md) で決める。
- ISO 19593-1 への適合は宣言せず、工程の種類を示す OCG の `GTS_Metadata` は、第 2 版の値を確かめてから別の ADR で足す。

## 型とデータ構造

```text
FinishingLimit = {role: Role, minLine: Length?, edgeClearance: Length?, foldClearance: Length?}
Rules         += {finishingPlates: Level, finishingLimits: Level, limits: List<FinishingLimit>}
Paint         += {overprint: Bool, transparent: Bool, region: Region, strokeWidth: Length?}
Region         = Outline(Polygons) | Box(Rect)
```

## 不変条件

- I1: G09015、G09021、G09004 の diagnostic は、加工版の代替色を別の値に替えても変わらない。
- I2: 加工版のオーバープリントが切れた塗りがあるとき、かつそのときに限り、抜きの diagnostic が出る。
- I3: 加工版の塗りと、その後に塗る印刷内容の範囲が正の面積で重なるとき、かつそのときに限り、上の印刷の diagnostic が出る。
- I4: 値を書いた用途では、測った値がその値より小さいとき、かつそのときに限り、`finishing-limits` の警告が出る。
- I5: 加工版を塗らない本では、この ADR の規則は何も出さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 加工版の宣言だけがあり、塗らない | diagnostic なし | I5 |
| 代替色の和が 400% の箔 | G09015 なし | I1 |
| 箔だけの 4pt の文字 | G09004 なし | I1 |
| 箔の矩形と、後に描く画像が辺で接する | diagnostic なし | I3 |
| 同じ画像を 1 sp だけ重ねる | エラー | I3 |
| 箔の上に、箔 0% と `spot` 100% の `DeviceN` を重ねる | エラー | I3 |
| 箔の上に、箔 100% と `spot` 0% の `DeviceN` を重ねる | diagnostic なし | I3 |
| 印刷内容の後に箔を描く | diagnostic なし | I2, I3 |
| `min-line` が 0.5 mm で、線が 0.5 mm と、1 sp 細い線 | 後だけ警告 | I4 |
| `foil` の値を書かずに箔を塗る | notice が一つ | I4 |

## 受けいれ条件

- A1: `overprint-fill = false` の箔を写真の上に置いた本で、`golem preflight` がエラーで終わり、`overprint-fill = true` にすると、抜きのエラーが消える。
- A2: 印刷所の三つの値を書いた `preflight.toml` で、断ち切りの 2 mm 内側に置いた箔が警告になる。

## テスト設計

`root ADR 0838 I1: alternates of finishing plates are not ink` は、代替色を 0% と 100% の組で総当たりにし、三つの diagnostic が同じことを確かめる。
`root ADR 0838 I2, I3: finishing plates overprint and stay on top` は、二つの矩形の離れる、接する、重なる配置と、描く順、オーバープリントの有無を総当たりにする。
後の塗りには、DeviceCMYK、`spot`、`white` と、加工版を含む `DeviceN` の成分が 0 のものと 0 でないものを使い、`print`、`basic`、`screen` で確かめる。
`root ADR 0838 I4: finishing limits by role` は、境界の値と、その前後の 1 sp を確かめる。
A1 と A2 は、golem-cli のテストで終了コードと diagnostic を比べる。

## トレードオフ

文字の範囲を外接矩形とするので、字形の隙間に加工版を通したときも、上の印刷と判定することがある。
加工版を自動でページの最後に描くと、見せるつもりの文字が黙って箔の下に隠れる。
そのため、描く順は入れ替えず、エラーで知らせる。

## 参考文献

- [ISO 19593-1:2018 の公開プレビュー](https://www.sis.se/api/document/preview/80005652/) と [ISO 19593-1:2026 の案内](https://www.dinmedia.de/en/standard/iso-19593-1/406994456)（どちらも 2026-12-30 確認）
- 「印刷所の案内」の表のページ（2026-12-30 確認）
- [root ADR 0660](0660-print-plate-contract.md)、[root ADR 0794](0794-check-the-inks-and-lines-of-golem-drawn-figures.md)、[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)
