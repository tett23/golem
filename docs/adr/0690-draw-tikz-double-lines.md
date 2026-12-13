# ADR 0690: TikZ の直線を二重線で描く

Status: accepted-pending

## 文脈

圏論の図式では、自然変換を二重矢印、二つの式の等しさを矢じりのない二重線で表す。
[root ADR 0642](0642-tikz-drawings.md) の受理表にこの記法を足し、圏論サンプルから回帰テストを作れるようにする。

## 調査した事項

PGF/TikZ の `double` は線を二度描き、既定では内側を白で描く。
`double distance` は内側の幅を指定し、線を二重にする。
tikz-cd の `Rightarrow` は二重線に終点の矢じりを付け、`equal` は矢じりのない二重線を描く。

Golem の PoC では、同軸の太い線と白の細い線を重ねた二重線が、macOS のプレビューで太い一本に見えた。
ローカルのコミット `556f81e65` は、直線の二重線を二本の塗りパスとすき間の塗りで描く。
修正後の圏論サンプルでは、PDFium で図 9.3 の等号線と図 9.4 の二重矢印を見分けられた。
修正前後の全 111 ページで PDFKit の抽出テキストは一致した。

## 実装すること

`\draw` と線を描く `\path` に、下の表のキーを追加する。
二重線は、始点と終点が異なる、不透明で端が平らな実線の一つの線分に適用する。
ノードのラベルやクリップは今の規則を使う。

| キー | 意味 |
| --- | --- |
| `double` | 二重線にし、内側を既定の白のスウォッチで塗る |
| `double=<スウォッチ名>` | 内側に使うスウォッチを指定する |
| `double distance=<長さ>` | 二本の内側の縁の間隔を指定し、二重線にする。通常の TikZ の既定は `0.6pt` |
| `Rightarrow` | tikz-cd の二重線の終点に一つの矢じりを付ける |
| `equal` | tikz-cd の二重線に矢じりを付けない |

tikz-cd の `Rightarrow` と `equal` の既定の間隔は、図式の基準の数式サイズの 5 分の 1 とする。
`double distance` があればその値を使う。
白を含むスウォッチの解決と出力先ごとの色は、[root ADR 0642](0642-tikz-drawings.md) の規則に従う。

未定義のスウォッチは G08814 とする。
間隔や線幅が 0 以下、または二端点が一致する場合は、原因となるキーまたは線分に G08816 を出す。
曲線、複数の線分、破線、平らでない線端、不透明度が 1 未満の線との組み合わせは、二重線を指定した位置で G08812 とする。

## アルゴリズム

中心線に沿って、線幅とすき間を持つ三つの帯を図の IR の塗りパスに下ろす。
線幅を `w`、二本の内側の縁の間隔を `g` とすると、中心線から法線方向に `g/2` から `g/2+w` までを両側の線の色で塗る。
先に中心線の両側 `g/2` までを内側の色で塗る。

矢じりと線の端の短縮を解決してから、残った軸の端を帯の端とする。
矢じりは軸の中央に一つ置き、軸の中心と方向を使ってラベルを配置する。
図の外接矩形は二本の線の外縁、矢じりとラベルを囲む。
同じ塗りパスを PDF と SVG に渡す。

## 実装しないこと

曲線と破線の二重線、中心間の距離を指定する `double distance between line centers`、矢じりのライブラリを追加することは対象外とする。

## 型とデータ構造

線幅と間隔を分けて持ち、図の IR のパスに下ろすときに消費する。

```text
DoubleLine = {start: Point, end: Point, width: Length,
              gap: Length, stroke: Color, gapColor: Color}
```

## 不変条件

- I1: 二重線の矢じりを除く断面では、線の色の二つの帯の幅がそれぞれ `w`、内側の色の帯の幅が `g` になる。
- I2: `equal` は矢じりを作らず、`Rightarrow` は終点に一つだけ矢じりを置き、いずれもラベルを中心線から配置する。
- I3: 二重線のキーがない矢印は、同じ入力の既存の描画命令と外接矩形を返す。
- I4: 範囲外の形または寸法は、原因の位置を持つ diagnostic を一つ出し、その図の完成物を出力しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 斜めの線に `double distance=1.4pt` を付ける | 軸に垂直な断面の内側が `1.4pt` | I1 |
| 同じ方向に `equal` と `Rightarrow` を描く | 矢じりは後者の終点だけにある | I2 |
| 一重矢印を二重線の隣に描く | 一重矢印の描画命令と外接矩形が一致する | I3 |
| 間隔が `0pt`、または二重線が曲線 | 原因の位置を指し、完成物を書かない | I4 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: 圏論サンプルから抽出した図 9.3 と図 9.4 を PDF と SVG に組み、二重線と一重線を見分けられる。
- A3: 仕様書とマニュアルに、受け付ける記法、既定の間隔と diagnostic を書く。

## テスト設計

`root ADR 0690 I1, I2: double-line geometry and tips` で、水平、垂直、斜めのパスの座標と矢じりの数を比較する。
`root ADR 0690 I3: preserve single arrows` で、導入前の一重矢印の描画命令と外接矩形を照合する。
`root ADR 0690 I4: reject unsupported double lines` で、0 の間隔、同じ二端点、曲線と破線を検査する。

A2 は、メンテナーが指定の二つの図を PDFium と macOS のプレビューで表示し、HTML に入れた SVG と形を見比べる。
PDF と SVG のパスにも二本の線があり、指定のすき間があることを確かめる。

## トレードオフ

別々の塗りパスを持つことで、同軸の線を重ねた場合のビューアーごとの線幅の扱いに頼らずに描ける。
最初の範囲を一つの直線に限るので、曲線や継ぎ目のある二重線を追加するときは、それらの外縁を定める必要がある。

## 参考文献

- [root ADR 0642](0642-tikz-drawings.md)。「範囲」「図の IR」「色」。
- [PGF/TikZ マニュアル](https://tikz.dev/tikz-actions#sec-15.3.4)。「Double Lines and Bordered Lines」。PGF の `f7bdae8`、`doc/generic/pgf/pgfmanual-en-tikz-actions.tex`。
- Augusto Stoffel。[tikz-cd マニュアル](https://mirrors.ibiblio.org/CTAN/graphics/pgf/contrib/tikz-cd/tikz-cd-doc.pdf)、第 1.3 節。tikz-cd の `ca0b856`、`tikzlibrarycd.code.tex`。
- Golem PoC の `556f81e65`、`modules/golem-tikz/src/Golem/Tikz.hs` の `DDoubleLine` と `strokes`。ローカルの `samples/math/category/09-adjunctions.gm`、図 9.3 と図 9.4。
