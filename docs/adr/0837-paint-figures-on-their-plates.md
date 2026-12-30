# ADR 0837: 図の中のスウォッチを版のまま塗る

Status: accepted-pending

## 文脈

TikZ の図と、`[figures].color` で単色にした図版は、箔や特色のスウォッチを指定しても、その版に出ない。
Golem がスウォッチの代替色だけを取り出し、プロセス 4 色で塗るためである。
箔を押すつもりの図形は、箔の色に似せた 4 色の網点で刷り上がる。

しかも、この誤りを知らせる検査が無い。
`plates.json` には宣言した版がすべて載るので、箔の版があるように見える。
書き手は、分版を開いて箔の版が白紙であることを見るまで気づけない。

一方、文字、罫線、パス、Emet の図版は、同じスウォッチを宣言した版で塗る（[root ADR 0660](0660-print-plate-contract.md)、[root ADR 0792](0792-paint-emet-drawings-on-their-plates.md)）。
そこで、この ADR は、TikZ の図と単色化した図版も同じ版で塗ると決める。
あわせて、宣言した版がどのページにも塗られていない PDF を、入稿の前の検査で止める。

## 調査した事項

調べたのは、main のコミット `256b29947` のソースと、2026-12-25 に組んだ `golem` 0.1.0-rc4 の出力である。

### 今の出力

代替色が `[0, 19660, 52428, 0]` の箔の版 `gold` を宣言し、TikZ で `\fill[gold] (0,0) rectangle (3,3);` と描いた本を組んだ。

- `golem build` は、エラー無しで PDF を書いた。
- 図形は `0 0.3 0.8 0 k`、つまり DeviceCMYK で塗られていた。
- `plates.json` には、箔の版が載っていた。
- `golem preflight` は、`print` の設定でエラー 0、警告 1 となり、終了コード 0 で終わった。
  警告は G09008 で、rgb の図版があるという、この誤りと関係の無い内容だった。

### 今の実装

- TikZ の色の名前は、代替色の四つ組だけに解決する（[Tikz.hs の 63 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/Tikz.hs#L63-L66)）。
  印刷用 PDF には、その四つ組を `SetColor` の CMYK で書く（[同 381 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/Tikz.hs#L381)）。
- TikZ の `色!p` と `色!p!色` は、四つ組の成分を計算する（[Color.hs の 131 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-tikz/src/Golem/Tikz/Color.hs#L131-L143)）。
- TikZ の図の塗りと線は、別々のパスとして書く。
  不透明度が 1 未満のときは、`ca` と `CA` を持つグラフィックス状態を使う（[Tikz.hs の 408 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/Tikz.hs#L408-L417)）。
- TikZ の `\shade` と `\shadedraw` は、範囲外として G08811 で拒む（[Tikz.hs の 1225 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-tikz/src/Golem/Tikz.hs#L1225-L1226)）。
- `[figures].color` も、代替色の四つ組だけに解決する（[Svg.hs の 451 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/Svg.hs#L451-L455)）。
- Golem の PDF の書き手は、Tiling Pattern も Type3 のフォントも書かない。
  一方、PDF の図版の単色化は、Tiling Pattern と Type3 の字形の中の色も置き換える（[PdfColor.hs の 1962 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/PdfColor.hs#L1962-L1975)）。
- 宣言した版の色空間は、塗るかどうかによらず、最初のページのリソースに置く（[Draw.hs の 1234 行め](https://github.com/tett23/golem/blob/256b299475ba1dd848f0217714d71f3bf87b36ad/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1234-L1235)）。
  そのため、PDF にある色材の名前を集めても、塗られない版は見つからない。

### 前の決定

- 仕様書の「図版の単色化では、スウォッチの代替色を使う」は、root [ADR 0792](0792-paint-emet-drawings-on-their-plates.md) の「実装しないこと」が残した扱いである。
- [root ADR 0642](0642-tikz-drawings.md) の I7 は、図の色が PDF/X-4 の出力ではすべて DeviceCMYK であるとし、版を持つスウォッチに触れていない。

## 実装すること

### TikZ の図の塗り

印刷用 PDF では、TikZ の図の塗り、線、ノードの文字を、スウォッチの版と濃度で塗る。
色空間とオーバープリントは root [ADR 0660](0660-print-plate-contract.md) の規則に従い、版が一つなら `Separation`、二つ以上なら `DeviceN` とする。
塗りは塗りのスウォッチの `overprint-fill` に、線は線のスウォッチの `overprint-stroke` に従う。
`cmyk` のスウォッチを名前だけで使う塗りと線も、そのスウォッチのオーバープリントの指定に従う。

混色の式は、版の濃度で計算する。

| 式 | 結果 |
| --- | --- |
| `gold` | 宣言どおりの濃度 |
| `gold!50` | どの版の濃度にも 50% を掛ける |
| `gold!50!white` | `gold!50` と同じ。CMYK がすべて 0 の色は、紙の白とみなす |
| `gold!50!silver` | 両方の版を、それぞれの割合の濃度で持つ |
| `gold!50!black` | エラー。版の色とプロセスカラーは混ぜられない |
| `gold!0!black`、`gold!100!black` | エラー。割合が 0 や 100 でも同じに扱う |

濃度は有理数で計算し、0 から 65535 の整数へ一度だけ丸める。
版を持つ二つの色のオーバープリントの指定が違う混色も、どちらに従うか決まらないのでエラーとする。
`cmyk` のスウォッチだけの混色は、これまでどおり、オーバープリントしない DeviceCMYK で塗る。

### 単色化した図版の塗り

`[figures].color` が版を持つスウォッチなら、印刷用 PDF では図版をその版で塗る。
どの図版を単色化するかの判定は変えず、単色化しなかった図版は、新しいコードの警告で `@figure` ごとに示す。
濃淡は、黒をスウォッチの濃度、白を濃度 0 とし、その間を今の CMYK の換算と同じ割合で写す。

SVG と PDF の図版では、色を設定する演算子を版の色空間の `scn` と `SCN` に替える。
画像では、画素を版の濃度に変え、画像の色空間を `Separation` か `DeviceN` にする。

### 版で表せない塗り

版を持つ色を次の形で使うときは、新しいコード（番号は実装のときに空いているものを使う）のエラーとし、PDF を書かない。

- TikZ の塗り、線、文字の不透明度が 1 未満である。
- TikZ の混色で、版を持つ色とプロセスカラー、またはオーバープリントの違う色を混ぜる。
- 単色化する図版が、透明（soft mask、1 未満の不透明度、`Normal` でない描画モード）を使う。
- 単色化する PDF の図版が、Tiling Pattern か Type3 の字形で塗る。
  パターンや字形の中の塗りは、PDF の塗りを読む検査から漏れるためである。

位置は、TikZ では色や不透明度を書いた文、図版では `@figure` とする。
メッセージには版の名前と、不透明度の代わりに `gold!50` のような濃度で書けることを示す。
このエラーは印刷用 PDF だけに出す。

### 塗られない版の検査

`golem preflight` に規則 `unused-plates` を足す。
`[[plate]]` に宣言した版を、どのページも 0 でない濃度で塗らないとき、新しいコードの diagnostic を版ごとに一つ出す。
`print` と `basic` の重大度は `error`、`screen` と `none` では `off` とする。
`golem build` も、印刷用 PDF を書くときに、加工版を PDF の中に残すか分けるかによらず、同じ版を警告で示す。
塗りは、ページの内容と、そこから呼ぶ Form XObject の中の演算子を読んで調べ、版の色空間を持つ画像とシェーディングも数える。
Golem が書く内容は Tiling Pattern と Type3 の字形を使わず、単色化と取り込み（未採択の草案 0841）はそれらの中の版を拒むので、調べ漏れは無い。

### 変える決定

- root [ADR 0792](0792-paint-emet-drawings-on-their-plates.md) の「実装しないこと」のうち、`[figures].color` を代替色で描く部分を変える。
- root [ADR 0642](0642-tikz-drawings.md) の「PDF」の DeviceCMYK で書く決まりと I7、`色!p` と `色1!p!色2` の計算は、版を持たないスウォッチについてだけ残す。

仕様書は、「特色と加工版」、「単色図版の色」、TikZ の色、`golem preflight` の規則の表を直す。

## 実装しないこと

- 画面用 PDF、HTML、EPUB、`golem svg` は、これまでどおり代替色で描く。
- 多色の図版は、`[figures].color` が版を持つスウォッチでも、これまでどおり元の色を保つ（警告は出す）。
- 二つ以上の版を使う塗りが G09014 になることは変えない（root [ADR 0792](0792-paint-emet-drawings-on-their-plates.md)）。
- 再現した本で G09008 が rgb の図版と警告したことは、別の不具合として扱う。
- 外部の PDF が持つ特色の取り込みは、未採択の草案 0841 で決める。

## 型とデータ構造

TikZ の IR の色に、印刷用の塗りを足す。
`process` は代替色で、画面用 PDF と SVG が使う。

```text
TikzColor = {process: CmykColor, print: PrintInks?}
PrintInks = {plates: List<(name: Text, alternate: UInt16 × 4, tint: UInt16)>,
             overprintStroke: Bool, overprintFill: Bool, overprintMode: 0 | 1}
FigureTint = Process(Percent × 4) | Plates(PrintInks)
```

## 不変条件

- I1: 版を持つスウォッチで塗る TikZ の図の演算子と、単色化した図版の演算子は、印刷用 PDF で、そのスウォッチの版の色空間を使い、DeviceCMYK を使わない。
- I2: `色!p` の版ごとの濃度は、宣言した濃度に p% を掛けて一度だけ丸めた値に等しい。
- I3: 版もオーバープリントも持たないスウォッチだけを使う本では、印刷用 PDF のバイト列がこの変更の前と一致する。
- I4: 画面用 PDF、HTML、EPUB のバイト列は、この変更の前と一致する。
- I5: `unused-plates` の diagnostic が出る版の集合は、宣言した版から、0 でない濃度で塗る版を除いた集合に等しく、`golem build` の警告も同じ集合を示す。
- I6: 版を持つスウォッチを `[figures].color` に書いた本では、警告が出る図版の集合は、単色化しなかった図版の集合に等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 版の宣言の無い本 | バイト列が変わらない。 diagnostic なし | I3, I5 |
| 版一つを TikZ の図だけで塗る | `Separation`。 diagnostic なし | I1, I5 |
| `gold!0` だけで塗る | 濃度 0 の `Separation`。塗られない版としてエラー | I2, I5 |
| `gold!50!silver` | 版名の順の `DeviceN` | I1, I2 |
| `gold!0!black` と `gold!100!black` | どちらもエラー | I1 |
| 不透明度 1 と 0.99 | 前は塗り、後はエラー | I1 |
| 白と黒だけの PNG を版で単色化 | 白は濃度 0、黒はスウォッチの濃度 | I1 |
| 赤と青の PNG を版で単色化 | 元の色のまま。警告が一つ | I6 |
| Tiling Pattern で塗る PDF を版で単色化 | エラー | I1 |

## 受けいれ条件

- A1: TikZ の箔の本（調査した事項）を組み直すと、図形が箔の版の `Separation` で塗られ、`golem preflight` が塗られない版のエラーを出さない。
- A2: 同じ本から図を除くと、`golem preflight` が箔の版の名前を示すエラーで終わる。
- A3: 組んだ PDF を `shem separate` で分版すると、図形が箔の版だけに出て、C、M、Y、K の版には出ない。

## テスト設計

`root ADR 0837 I1, I2: TikZ colours are on their plates` は、混色の表の式を塗り、線、文字で組み、PDF から読んだ色空間と濃度を期待値と比べる。
`root ADR 0837 I1: single-colour figures are on their plates` は、SVG、PDF、PNG、JPEG の白黒の図版で同じことを確かめる。
`root ADR 0837 I3, I4` のテストは、変更の前の出力を固定値として比べる。
`root ADR 0837 I5` のテストは、版の数を 0 から 3 とし、塗る版の部分集合を総当たりにして、 diagnostic が示す版の名前を比べる。
設定は `print`、`basic`、`screen` の三つとし、`golem build` の警告も比べる。
`root ADR 0837 I6` のテストは、単色、多色、パターンを持つ図版を並べて、警告とエラーの出る図版を比べる。
A1 と A2 は golem-driver のテストで、A3 は Shem にかけて手で確かめる。

## トレードオフ

不透明度を持つ版の塗りは、紙の白の上なら濃度に直せる。
しかし、下に同じ版の塗りがあると結果が変わるので、自動では直さず、書き手に濃度で書いてもらう。

`unused-plates` は、塗る演算子の有無だけを見る。
そのため、裁ち落としの外だけに塗った版と、後の塗りで消える版も、塗ったと数える。

## 参考文献

- [root ADR 0660](0660-print-plate-contract.md)、[root ADR 0792](0792-paint-emet-drawings-on-their-plates.md)、[root ADR 0793](0793-shade-gradients-on-their-plates.md)
- [root ADR 0386](0386-page-list-and-page-colors.md)、[root ADR 0403](0403-include-grayscale-tones-in-single-color-figures.md)
- [root ADR 0642](0642-tikz-drawings.md)
