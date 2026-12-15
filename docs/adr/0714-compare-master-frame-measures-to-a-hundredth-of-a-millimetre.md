# ADR 0714: マスターフレームと版面の行長を、0.01 mm の差まで等しいとみなす

Status: accepted-pending

## 文脈

[root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md) は、マスターフレームの行長が版面の行長と等しくなければならず、違えば G03321 とすると決めた（0530 の 81 行目と 104 行目）。
この ADR は、0530 のこの「等しい」の意味を改める。
実装は、二つの行長を sp の整数のまま、等しいかだけで比べる。
ところが、行長を `mm` で書いたときと、字数と `Q` で書いたときでは、sp への丸め方が違うので、同じ長さのつもりでも数 sp ずれる。
`samples/resumes/` を作ったとき、`width = "175mm"` が 25 字×28Q の版面と違うとして拒まれ、diagnostic の文は「175.00mm と違います」と、等しい値どうしを違うと言っていた。

## 調査した事項

- 検査は [`Checks.hs` の 1035〜1037 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-project/src/Golem/Project/Style/Checks.hs#L1035-L1037) で、`measure /= typeMeasure` を sp で比べる。許容の幅は無い。
- `typeMeasure` は、列の数×（字送り×（字数 − 1）＋字の大きさ）に段間を足す（同 1047〜1053 行目）。
- sp への換算は golem-length の `Length.hs` の 36〜49 行目で、1pt = 65536sp、mm = in ÷ 25.4、Q = mm ÷ 4 であり、`toSp` は一度だけ偶数への丸めをする。
- `python3 -c "from fractions import Fraction as F; mm=F(72*65536*10,254); print(round(7*mm), 25*round(7*mm), round(175*mm))"` で計算すると、28Q は 1300399sp（丸めた後）、25 字は 32509975sp、175mm は 32509984sp（丸めた後）で、差は 9sp（約 0.00005mm）である。
- diagnostic の文の長さは、`mmText` が小数 2 桁に丸めて書く（`Length.hs` の 60〜79 行目）。
- テストは `modules/golem-project/test/MasterPagesSpec.hs` の 88 行目（`root ADR 0530 I7`）である。

## 実装すること

G03321 の検査は、マスターフレームの行長と版面の行長の差の絶対値が 0.01 mm（1858sp）未満なら、等しいとみなす。
0.01 mm は、sp への丸めの揺れ（数 sp から数十 sp）を十分に吸収し、印刷では見分けられない長さとして選んだ値である。
組版では、版面の行長で行を組む。
マスターフレームに書いた長さは、等しいかどうかの判定にだけ使う。

## 実装しないこと

- G03321 のほかの検査（段の数、行送り）に許容の幅を入れること。
- diagnostic の文の桁を変えること。

## 不変条件

- I1: マスターフレームの行長と版面の行長の差の絶対値が 1858sp 未満なら、G03321 は出ない。
- I2: 差の絶対値が 1858sp 以上なら、G03321 がちょうど一つ出る。
- I3: G03321 が出ないとき、マスターフレームの行は、版面の行長で組まれる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `175mm` と 25 字×28Q（差 9sp） | G03321 なし | I1, I3 |
| 差 1857sp | G03321 なし | I1 |
| 差 1858sp | G03321 一つ | I2 |
| `174mm` と 25 字×28Q | G03321 一つ | I2 |

## 受けいれ条件

- A1: 仕様書と docs/diagnostics.md の G03321 の記述が、この ADR へのリンクとともに、許容の幅を書いている。

## テスト設計

`MasterPagesSpec.hs` に `root_adr0714_i1_i3_rounding` と `root_adr0714_i2_threshold` を足す。
I1 と I2 は、表の差の値を直接に作る入力で確かめる。
`samples/resumes/style.toml` の `25zw` の回避は、`175mm` に戻してよいかを見本の出力で確かめる。
A1 は、文書の差分で確かめる。

## トレードオフ

許容の幅を入れると、0.01 mm 未満の書き間違いは見逃すが、そのような差は印刷で見分けられない。
この値は固定の長さなので、字送りの単位が細かくなるような仕様の変更では見直す。

## 参考文献

- [root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md)
