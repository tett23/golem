# ICC.1:2001-12 の公開型フィールド 1

この台帳は [ICC.1:2001-12 原典](https://archive.color.org/files/newiccspec.pdf) の各型節にあるフィールド表を、版ごとに照合して記録した。
各型の 0–3 バイトは型署名、4–7 バイトはゼロの予約領域である。
行の後半は原典の表と本文にある上位フィールドの位置と役割を要約した。
同名の v4.2 型と構造を同一視せず、下位の列挙値、曲線式、許容範囲は残す。

| 出典 | 型 | 位置 | 上位フィールドの役割と判定規則 |
| --- | --- | --- | --- |
| §6.5.1 | chromaticityType | 8–9 | uInt16チャネル数 |
| §6.5.1 | chromaticityType | 10–11 | uInt16色材型 |
| §6.5.1 | chromaticityType | 12+ | チャネル別u16Fixed16 xy値。色材型に対応する数とxy値を各版の表で照合する。 |
| §6.5.2 | colorantOrderType | 8–11 | uInt32色材数 |
| §6.5.2 | colorantOrderType | 12+ | 同数のuInt8印刷順。原典は1始まりの番号と記す。データ色空間の成分数と一致させる。 |
| §6.5.3 | colorantTableType | 8–11 | uInt32色材数 |
| §6.5.3 | colorantTableType | 12+ | 各色材の32バイトASCII名とuInt16×3 PCS値。色材数とデータ色空間を照合する。 |
| §6.5.5 | curveType | 8–11 | uInt32曲線点数 |
| §6.5.5 | curveType | 12+ | 点数に従うuInt16値。0点の恒等と1点のガンマを各版の本文で区別する。 |
| §6.5.6 | dataType | 8–11 | uInt32フラグ0=ASCII/1=バイナリ |
| §6.5.6 | dataType | 12+ | タグ長から導くペイロード。ASCIIならNUL終端を照合する。 |
| §6.5.7 | dateTimeType | 8–19 | dateTimeNumberの6個のuInt16値。日付と時刻の各値域を照合する。 |
| §6.5.9 | lut16Type | 8–10 | uInt8入力数、出力数、格子点数 |
| §6.5.9 | lut16Type | 11 | 予約 |
| §6.5.9 | lut16Type | 12–47 | 行列 |
| §6.5.9 | lut16Type | 48–51 | uInt16入出力表点数 |
| §6.5.9 | lut16Type | 52+ | 入力表、CLUT、出力表。サイズをチャネル数と格子次元から求める。 |
| §6.5.10 | lut8Type | 8–10 | uInt8入力数、出力数、格子点数 |
| §6.5.10 | lut8Type | 11 | 予約 |
| §6.5.10 | lut8Type | 12–47 | 行列 |
| §6.5.10 | lut8Type | 48+ | 入力表、CLUT、出力表。表の点数とサイズを各版の節で照合する。 |
| §6.5.13 | measurementType | 8–11 | 観測者 |
| §6.5.13 | measurementType | 12–23 | XYZ背景色 |
| §6.5.13 | measurementType | 24–27 | 幾何条件 |
| §6.5.13 | measurementType | 28–31 | フレア |
| §6.5.13 | measurementType | 32–35 | 光源。各列挙値を当該版の表で照合する。 |
| §6.5.14 | multiLocalizedUnicodeType | 8–11 | uInt32名前数 |
| §6.5.14 | multiLocalizedUnicodeType | 12–15 | uInt32レコード長 |
| §6.5.14 | multiLocalizedUnicodeType | 16+ | 言語、地域、文字列長、オフセットの記録と文字列本体。 |
| §6.5.15 | namedColor2Type | 8–11 | ベンダーフラグ |
| §6.5.15 | namedColor2Type | 12–15 | 名前数 |
| §6.5.15 | namedColor2Type | 16–19 | デバイス座標数 |
| §6.5.15 | namedColor2Type | 20–83 | 接頭、接尾名 |
| §6.5.15 | namedColor2Type | 84+ | 各名前、PCS値、デバイス値。 |
| §6.5.16 | parametricCurveType | 8–9 | uInt16関数型 |
| §6.5.16 | parametricCurveType | 10–11 | 予約 |
| §6.5.16 | parametricCurveType | 12+ | s15Fixed16引数。関数型ごとの引数数を当該版の表で照合する。 |

この部分は 12 型、37 上位フィールド行を照合した。
個別の値域と可変長の内部条件は完全検査済みと数えない。
