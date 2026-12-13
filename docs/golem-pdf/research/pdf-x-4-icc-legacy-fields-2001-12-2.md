# ICC.1:2001-12 の公開型フィールド 2

この台帳は [ICC.1:2001-12 原典](https://archive.color.org/files/newiccspec.pdf) の各型節にあるフィールド表を、版ごとに照合して記録した。
各型の 0–3 バイトは型署名、4–7 バイトはゼロの予約領域である。
行の後半は原典の表と本文にある上位フィールドの位置と役割を要約した。
同名の v4.2 型と構造を同一視せず、下位の列挙値、曲線式、許容範囲は残す。

| 出典 | 型 | 位置 | 上位フィールドの役割と判定規則 |
| --- | --- | --- | --- |
| §6.5.17 | profileSequenceDescType | 8–11 | uInt32記述数 |
| §6.5.17 | profileSequenceDescType | 12+ | メーカー・モデル、属性、技術、表示名を含む可変長記述。内包型と境界を再帰検査する。 |
| §6.5.18 | responseCurveSet16Type | 8–9 | uInt16チャネル数 |
| §6.5.18 | responseCurveSet16Type | 10–11 | uInt16測定型数 |
| §6.5.18 | responseCurveSet16Type | 12+ | 測定型ごとのuInt32オフセットと可変長の曲線記録。 |
| §6.5.19 | s15Fixed16ArrayType | 8+ | 4バイト単位のs15Fixed16配列。タグ長の剰余を検査する。 |
| §6.5.21 | signatureType | 8–11 | 4バイト署名。短い署名の空白パディングを照合する。 |
| §6.5.22 | textType | 8+ | 7 bit ASCII文字列。タグ長で範囲を定め、NUL終端を照合する。 |
| §6.5.23 | u16Fixed16ArrayType | 8+ | 4バイト単位のu16Fixed16配列。タグ長の剰余を検査する。 |
| §6.5.25 | uInt16ArrayType | 8+ | 2バイト単位のuInt16配列。タグ長の剰余を検査する。 |
| §6.5.26 | uInt32ArrayType | 8+ | 4バイト単位のuInt32配列。タグ長の剰余を検査する。 |
| §6.5.27 | uInt64ArrayType | 8+ | 8バイト単位のuInt64配列。タグ長の剰余を検査する。 |
| §6.5.28 | uInt8ArrayType | 8+ | uInt8配列。タグ長から要素数を求める。 |
| §6.5.29 | viewingConditionsType | 8–19 | 絶対XYZ光源 |
| §6.5.29 | viewingConditionsType | 20–31 | 絶対XYZ周辺 |
| §6.5.29 | viewingConditionsType | 32–35 | 光源型。measurementType の列挙値を照合し、luminanceTag の Y と一致させる。 |
| §6.5.30 | XYZType | 8+ | 12バイト単位のXYZNumber配列。タグ長の剰余を検査する。 |

この部分は 12 型、17 上位フィールド行を照合した。
個別の値域と可変長の内部条件は完全検査済みと数えない。
