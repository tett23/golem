# ADR 0724: 囲みの角丸をクロソイド曲線で描く

Status: accepted

## 文脈

[ADR 0271](0271-paragraph-backgrounds-and-borders.md) は、段落の囲み（および同じ描画関数を使う [ADR 0720](0720-draw-boxes-around-headings.md) の見出しの囲みと [golem-driver ADR 0017](../golem-driver/adr/0017-pdf-code-blocks.md) のコードブロック）の角丸を、半径 $r'$ の四分円を 1 本の三次ベジェ曲線で近似して描くと決めた。

しかし、直線辺（曲率 $0$）と四分円（曲率 $1/r'$）を直接つなぐと、接続点で曲率が不連続に跳ぶため、視覚的に角の折れ目が目立ちやすい。

本 ADR は、角丸の曲線形状を、直線との接続点で曲率が $0$ となる対称クロソイド曲線対（オイラー螺旋）の三次ベジェ近似に改める。

## 調査した事項

- [ADR 0271](0271-paragraph-backgrounds-and-borders.md) の角丸は `Golem.Typeset.Box`（`sidesAround`）で生成され、各角に単一の `CurveTo` を置いている。
- [root ADR 0437](0437-paths-and-the-box-model.md) が定める `Golem.Geometry.Path` は `LineTo` と三次ベジェ曲線 `CurveTo` のみを持ち、角丸専用の IR 型を持たないため、角丸の曲線変更は IR や `golem-pdf` の型変更を伴わない。
- 見出しの囲み（[ADR 0720](0720-draw-boxes-around-headings.md)）とコードブロック（[golem-driver ADR 0017](../golem-driver/adr/0017-pdf-code-blocks.md)）も同じ `Golem.Typeset.Box.boxMarks` を呼んでいる。
- SVG 図版の `<rect rx ry>`（[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)）は SVG 仕様上の楕円弧であり、`Golem.Svg.roundedRect` で別管理されている。

## 実装すること

1. **クロソイド曲線対による角丸の定義**：
   - 各角の半径 $r' = \min(r, w/2, h/2)$（[ADR 0271](0271-paragraph-backgrounds-and-borders.md) と同じ）を、角の頂点から各辺に沿った曲線の開始と終了の位置までのオフセット距離とする。
   - 90 度（$\pi/2$）の曲がりを、前半 45 度（曲率 $0 \to \kappa_{\max}$）と後半 45 度（曲率 $\kappa_{\max} \to 0$）の対称なクロソイド曲線対で構成する。
   - 前半の単位クロソイド（$t$ は 0 以上 1 以下、接線角 $\theta(t) = \frac{\pi}{4} t^2$）の終点座標をフレネル積分で求め、オフセット $X_1 + Y_1 = 1$ で正規化した定数を用いる：
     - $X = \frac{7896011106}{10000000000}$、$Y = \frac{2103988894}{10000000000}$（$X + Y = 1$）
2. **三次ベジェ曲線列への近似（1 角あたり 2 本の `CurveTo`）**：
   - 前半 45 度の区間を 1 本の三次ベジェ曲線 $B_1$、後半 45 度の区間をその鏡像の三次ベジェ曲線 $B_2$ として出力する。
   - 原点を開始点、$+x$ 方向を進行方向、$+y$ 方向を内向きとした局所座標で、$B_1$ の制御点を次のように置く：
     - $P_0 = (0, 0)$
     - $P_1 = (a \cdot r', 0)$、ただし $a = \frac{2279759409}{10000000000}$
     - $P_2 = (c \cdot r', 0)$、ただし $c = X - Y = \frac{5792022212}{10000000000}$
     - $P_3 = (X \cdot r', Y \cdot r') = ((1 - Y) \cdot r', Y \cdot r')$
   - $B_1$ は $P_0, P_1, P_2$ が同一直線上にあるため $P_0$ での曲率が厳密に $0$（直線辺と $G^2$ 連続）、$P_3$ での接線が $45^\circ$、かつ $a$ の選択により $P_3$ での曲率がクロソイドの最大曲率 $\kappa_{\max}$ に一致するため、$B_2$ とも $G^2$ 連続に接続する。
   - すべての制御点は sp への丸め（`spPoint`）によって元の矩形の境界内に収まる。
3. **影響範囲**：
   - `Golem.Typeset.Box` の `sidesAround` を上記の 2 本の `CurveTo` を生成する形に変更し、`kappa` をクロソイド定数（`clothoidA`, `clothoidC`, `clothoidY` 等）に置き換える。
   - `border-radius = 0`（または丸める角がない部分）の描画は従来どおり帯（矩形）のままとし、出力のバイト列を変えない。

## 実装しないこと

- SVG 図版の `<rect rx ry>`（`Golem.Svg.roundedRect`）のクロソイド化（SVG 仕様の楕円弧を維持する）。
- HTML/EPUB 出力の CSS（`border-*-radius` は閲覧環境に任せる）。
- 4 本以上の多分割ベジェ近似や、IR（`Golem.Geometry.Path` と `Golem.Pdf.Mark`）へのクロソイド専用型の追加。

## 不変条件

- **I1（直線の維持）**：$r' = 0$ の角には曲線を生成せず、角の頂点を通る直線のままにする（`border-radius = 0` の PDF 出力は変わらない）。
- **I2（矩形内包）**：$r' > 0$ の角について、生成されるすべての制御点と終点は囲みの部分の矩形の内部（辺上を含む）にある。
- **I3（対称性と $45^\circ$ 中点）**：各丸め角の 2 本の `CurveTo` の接続点は、角の頂点から両辺の内側へ $Y \cdot r'$（sp 丸め後）の位置にあり、前半と後半の制御点は角の二等分線に対して対称である。
- **I4（端点曲率 0 と $C^1$ 連続）**：各丸め角の前半 `CurveTo` の始点、第 1 制御点、第 2 制御点は入側の辺と同一線上にあり、後半 `CurveTo` の第 1 制御点、第 2 制御点、終点は出側の辺と同一線上にある。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `r = 0` の囲み | 矩形の 4 頂点を通る直線のみの `SubPath` | I1 |
| 任意の $r > 0$、横組み、縦組み、分かれ目の組み合わせ | すべての制御点と終点が矩形内に収まる | I2 |
| `r' = 1000 sp` の 4 角丸矩形 | 右下角の 2 本の `CurveTo` が `P1, P2` を下辺上に持ち、中点 `(4000 - round(Y*1000), round(Y*1000))` で接続する | I3, I4 |

## 受けいれ条件

- **A1**：`Golem.Typeset.Box` の単体テスト（`BoxSpec`）および `golem-typeset` と `golem-driver` の既存テストがすべて通る。
- **A2**：`border-radius` を使わない既存のゴールデン PDF テストがバイト単位で変化しない。

## テスト設計

- `modules/golem-typeset/test/BoxSpec.hs` において、従来の `kappa` 1 本のテストを、クロソイド 2 本の `CurveTo`（制御点位置、中点、辺上共線性、対称性）を検証するテストに更新する（`root ADR 0724 I1, I2, I3, I4`）。
- `modules/golem-typeset/test/PathMarksSpec.hs` において、角丸を含む箱の描画ストリームのハッシュ（`boxesBefore`）をクロソイド曲線出力の新ハッシュに更新する。
- `cabal test golem-typeset-test golem-driver-output-test` を実行して確認する。

## トレードオフ

- **1 角あたり 2 本 vs 4 本以上の近似**：4 本以上に分割すれば真のクロソイドとの最大誤差（現状約 $0.0021 \cdot r'$）をさらに減らせるが、PDF のパスデータ量が増える。1 角あたり 2 本の方式は端点曲率 $0$ と中点曲率 $\kappa_{\max}$ による $G^2$ 連続性を厳密に保ちつつ、誤差も実用上十分小さい（半径 10 mm で約 0.02 mm）ため採用した。

## 参考文献

- [ADR 0271: 段落の背景と枠](0271-paragraph-backgrounds-and-borders.md)
- [ADR 0437: パスとボックスモデル](0437-paths-and-the-box-model.md)
- [ADR 0720: 見出しの囲み](0720-draw-boxes-around-headings.md)
