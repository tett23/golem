# ICC.1:1998-09 の公開型フィールド 1

この台帳は [ICC.1:1998-09 原典](https://archive.color.org/files/ICC-1_1998-09.PDF) の各型節にあるフィールド表を、版ごとに照合して記録した。
各型の 0–3 バイトは型署名、4–7 バイトはゼロの予約領域である。
行の後半は原典の表と本文にある上位フィールドの位置と役割を要約した。
同名の v4.2 型と構造を同一視せず、下位の列挙値、曲線式、許容範囲は残す。

| 出典 | 型 | 位置 | 上位フィールドの役割と判定規則 |
| --- | --- | --- | --- |
| §6.5.2 | curveType | 8–11 | uInt32曲線点数 |
| §6.5.2 | curveType | 12+ | 点数に従うuInt16値。0点の恒等と1点のガンマを各版の本文で区別する。 |
| §6.5.3 | dataType | 8–11 | uInt32フラグ0=ASCII/1=バイナリ |
| §6.5.3 | dataType | 12+ | タグ長から導くペイロード。ASCIIならNUL終端を照合する。 |
| §6.5.4 | dateTimeType | 8–19 | dateTimeNumberの6個のuInt16値。日付と時刻の各値域を照合する。 |
| §6.5.6 | lut16Type | 8–10 | uInt8入力数、出力数、格子点数 |
| §6.5.6 | lut16Type | 11 | 予約 |
| §6.5.6 | lut16Type | 12–47 | 行列 |
| §6.5.6 | lut16Type | 48–51 | uInt16入出力表点数 |
| §6.5.6 | lut16Type | 52+ | 入力表、CLUT、出力表。サイズをチャネル数と格子次元から求める。 |
| §6.5.7 | lut8Type | 8–10 | uInt8入力数、出力数、格子点数 |
| §6.5.7 | lut8Type | 11 | 予約 |
| §6.5.7 | lut8Type | 12–47 | 行列 |
| §6.5.7 | lut8Type | 48+ | 入力表、CLUT、出力表。表の点数とサイズを各版の節で照合する。 |
| §6.5.8 | measurementType | 8–11 | 観測者 |
| §6.5.8 | measurementType | 12–23 | XYZ背景色 |
| §6.5.8 | measurementType | 24–27 | 幾何条件 |
| §6.5.8 | measurementType | 28–31 | フレア |
| §6.5.8 | measurementType | 32–35 | 光源。各列挙値を当該版の表で照合する。 |
| §6.5.10 | namedColor2Type | 8–11 | ベンダーフラグ |
| §6.5.10 | namedColor2Type | 12–15 | 名前数 |
| §6.5.10 | namedColor2Type | 16–19 | デバイス座標数 |
| §6.5.10 | namedColor2Type | 20–83 | 接頭、接尾名 |
| §6.5.10 | namedColor2Type | 84+ | 各名前、PCS値、デバイス値。 |
| §6.5.11 | profileSequenceDescType | 8–11 | uInt32記述数 |
| §6.5.11 | profileSequenceDescType | 12+ | メーカー・モデル、属性、技術、表示名を含む可変長記述。内包型と境界を再帰検査する。 |
| §6.5.12 | responseCurveSet16Type | 8–9 | uInt16チャネル数 |
| §6.5.12 | responseCurveSet16Type | 10–11 | uInt16測定型数 |
| §6.5.12 | responseCurveSet16Type | 12+ | 測定型ごとのuInt32オフセットと可変長の曲線記録。 |
| §6.5.13 | s15Fixed16ArrayType | 8+ | 4バイト単位のs15Fixed16配列。タグ長の剰余を検査する。 |
| §6.5.15 | signatureType | 8–11 | 4バイト署名。短い署名の空白パディングを照合する。 |
| §6.5.17 | textType | 8+ | 7 bit ASCII文字列。タグ長で範囲を定め、NUL終端を照合する。 |

この部分は 12 型、32 上位フィールド行を照合した。
個別の値域と可変長の内部条件は完全検査済みと数えない。
