# ADR 0756: Golem.Svg.Number の三角関数と逆正接の固定スケール Integer 化および cosSinDeg 統合

Status: accepted

## 文脈

[組版ホットスポットの実測プロファイルとコード分析（2026-12-20）](../research/2026-12-20-typesetting-hotspot-analysis.md) において、`samples/emet-generative-art` のウォーム計測（`80eaf715b` 相当バイナリ、n=3 中央値）では合計 `7.699s` のうち `pdf.write` が `5.063s`（`65.8%`）を占めた。
ヒープ割当は `3.73 GB`、最大常駐メモリは `51.2 MB`、GHC GC は CPU 稼働サンプルの `0.5%` と小さい一方、CPU 稼働サンプル（n=3,694）の `49.5%`（1,828 件）が GMP の多倍長の整数演算に費やされていた。
その内訳では `_gmpn_hgcd2` が 1,112 件（`30.1%`）、`_gmpn_matrix22_mul1_inverse_vector` が 245 件（`6.6%`）、`_gmpn_mul_basecase` が 128 件（`3.5%`）、`_gmpn_sbpi1_div_qr` が 86 件（`2.3%`）であり、直上のコールスタックは `GHC.Num.Backend.GMP.bignat_gcd` であった。

一方で、SVG の数値演算は x86-64 と aarch64 で同一の値を返すために浮動小数点を避け、固定項数の有理数演算で統一されている（[root ADR 0002](0002-determinism.md)、[golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)）。
したがって、プラットフォーム間の決定性を損なわず、`Rational` 演算ごとに発生する GMP の GCD 計算だけを排除する必要がある。
本 ADR は、`Golem.Svg.Number` の `cosSinDeg` と `atan2Deg` の内部演算を固定スケールの `Integer` へ置き換え、`cosDeg` と `sinDeg` の重複呼び出しを `cosSinDeg` へ統合する方針を定める。

## 調査した事項

対象コミット `cef6d5e62` のソースコードで次の事実を直接確認した。

- `modules/golem-svg/src/Golem/Svg/Number.hs:12-26` の export 一覧は `parseNumber`、`numberPrefix`、`numberLimit`、`outOfRange`、`tooLarge`、`tooSmall`、`roundTo`、`sqrtR`、`cosDeg`、`sinDeg`、`tanDeg`、`atan2Deg`、`norm` であり、`cosSinDeg` は公開されていない。
- `modules/golem-svg/src/Golem/Svg/Number.hs:35-39` は `precisionBits = 40` および `roundTo x = round (x * 2 ^ precisionBits) % (2 ^ precisionBits)` を定義する。
- `modules/golem-svg/src/Golem/Svg/Number.hs:163-195` は 41 桁の `piR`（`/ 10^40`）を用い、`cosSinDeg` の中で `r = (d - 90 * fromInteger q) * piR / 180` に対して 16 項の Taylor 級数を `roundTo` を挟まずに `Rational` のまま `sum` している。
- `modules/golem-svg/src/Golem/Svg/Number.hs:197-198` の `tanDeg` は内部で `cosSinDeg` を 1 回だけ呼び、結果を `roundTo (s / c)` で丸めている。
- `modules/golem-svg/src/Golem/Svg/Number.hs:203-218` の `atan2Deg` は、`half v = roundTo (v / (1 + sqrtR (1 + v * v)))` を 2 回適用した後、20 項の級数を `Rational` のまま `sum` し、最後に `roundTo (4 * t * 180 / piR)` で度数へ換算している。
- `modules/golem-typeset/src/Golem/Typeset/Svg.hs:39, 250-253` は `cosDeg` と `sinDeg` を import し、`D.Rotate angle x y` の行列生成で同じ `angle` に対して別々に呼び出している。
- `modules/golem-svg/src/Golem/Svg.hs:903-904` は `arc` 内で `cosDeg phi` と `sinDeg phi` を別々に呼び、`930-931` の `pointAt` と `derivAt` はそれぞれ `(cosDeg t, sinDeg t)` を別々に呼び出している。
- `modules/golem-svg/src/Golem/Svg.hs:935-939` の `segment` では、中間セグメント（`0 < i < n - 1`）の始点 `ta` と終点 `tb` の双方に対して `pointAt` と `derivAt` が呼ばれるため、同じ角度に対する三角関数の計算がそれぞれ 2 回（計 4 回）実行されている。
- `modules/golem-svg/src/Golem/Svg.hs:967` の `rotation a` も `(cosDeg a, sinDeg a)` を別々に呼び出している。
- `modules/golem-svg/test/NumberSpec.hs:14-25` は、三角関数の許容誤差を `near`（`2^-36`）、`atan2Deg` の許容誤差を `assertNearDeg`（`2^-29` 度）と定めている。
- `modules/golem-typeset/src/Golem/Typeset/Draw.hs:365, 389` の `output` は遅延評価され、`modules/golem-driver/src/Golem/Driver.hs:2225` の `pdfBytes output` で初めて強制されるため、図版の回転計算は `pdf.write` 区間に計上される。
- `samples/emet-generative-art/functions/shape.emet:60` の `turn` が同サンプル内で 42 箇所から呼ばれて `D.Rotate` を生成している（[ホットスポット調査](../research/2026-12-20-typesetting-hotspot-analysis.md) 参照）。
- `modules/golem-svg/golem-svg.cabal:25-32` より、`golem-svg` は外部の数値ライブラリに依存せず `base` のみで演算する。

## 実装すること

`Golem.Svg.Number` の `cosSinDeg` と `atan2Deg` を固定スケールの `Integer` 演算に置換し、公開インタフェースと既存呼び出し元を `cosSinDeg` に統合する。

1. `Golem.Svg.Number` に固定スケールの内部定数（`guardBits = 24`、`scaleBits = precisionBits + guardBits = 64`、`scale = 2 ^ scaleBits :: Integer`、`piScaled :: Integer`）を導入し、`cosSinDeg` の Taylor 級数をすべて `Integer` の乗除と加減だけで計算する。
2. `atan2Deg` についても、引数 `y` と `x` の比 `z` を 1 回だけ固定スケール整数 `zScaled` へ変換し、`half`（`isqrt` を用いる整数演算）、20 項の級数、および度数への換算を `Integer` 上で実行する。
3. どちらの関数も、最終結果を `Rational` へ戻す変換を末尾の 1 回だけとし、`2^guardBits` で最近接偶数丸めして分母 `2^precisionBits`（`2^40`）の `Rational` を返す。
4. `Golem.Svg.Number` の export 一覧に `cosSinDeg` を追加し、`cosDeg`、`sinDeg`、`tanDeg`、`atan2Deg`、`roundTo`、`sqrtR` の既存シグネチャは変更しない。
5. `modules/golem-typeset/src/Golem/Typeset/Svg.hs:39, 250-253` および `modules/golem-svg/src/Golem/Svg.hs:903-904, 967` の `cosDeg` と `sinDeg` の個別呼び出しを `cosSinDeg` の 1 回呼び出しへ置換する。
6. `modules/golem-svg/src/Golem/Svg.hs:930-939` では、角度 `t` ごとに `(ct, st) = cosSinDeg t` を 1 回だけ求め、`pointAt` と `derivAt` が同じ `(ct, st)` を共有する形へ変更する（各 `segment` の `ta` と `tb` で三角関数の評価を 4 回から 1 回へ減らす）。

## 実装しないこと

- 浮動小数点（`Double` や `Float`）への置換は行わない。これは x86-64、aarch64、および wasm32 間でビット単位の決定性を保つためである（[root ADR 0002](0002-determinism.md)）。
- `modules/golem-tikz/src/Golem/Tikz/Math.hs` など `golem-tikz` 側の三角関数（既に `Double` ベース）は変更しない。
- `emet` や `mimoid` 側の CBOR デコード最適化（`emet-generative-art` の `14.5%`）は本 ADR の対象外とする。
- `docs/budgets.md` へのビルド時間予算の追加は行わない。性能目標は一回限りの受けいれ条件として検証する。

## アルゴリズムとデータ構造

公開 API に追加する型やデータ構造はなく、既存の `Rational` と `Integer` のみを用いる。
追加する export シグネチャは次のとおりである。

```haskell
cosSinDeg :: Rational -> (Rational, Rational)
```

内部スケールは `precisionBits = 40` にガードビット `guardBits = 24` を加えた `scaleBits = 64`（`scale = 2 ^ 64 :: Integer`）を基準とし、`piScaled` は $\lfloor \pi \cdot 2^{64} + 1/2 \rfloor$ に相当する事前計算済みの整数リテラルとする。
`cosSinDeg` はまず入力角度 `d0` を `d = d0 - 360 * fromInteger (floor (d0 / 360))` により `[0, 360)` へ正規化し、`0`、`90`、`180`、`270` の場合は級数を計算せず厳密値 `(1, 0)`、`(0, 1)`、`(-1, 0)`、`(0, -1)` を返す。
それ以外の角度では `q = round (d / 90) :: Integer` で `[-45, 45]` へ縮小し、残角 `rem = d - 90 * fromInteger q` の分子と分母から `rScaled = roundHalfEven (numerator rem * piScaled, denominator rem * 180)` を 1 回だけ求める。

続く Taylor 級数は、`r2 = (rScaled * rScaled) `quot` scale` を用いて各項を `term = negate (term * r2) `quot` (scale * (2 * k - 1) * (2 * k))`（`cos` は初期項 `term = scale`、`sin` は初期項 `term = rScaled` と分母 `(2 * k) * (2 * k + 1)`）で更新する。
最大反復回数は既存と同じ 16 項とし、途中で `term == 0` になった時点でループを打ち切る。
16 項の累積切り捨て誤差は最大でも $O(16 \cdot 2^{-64}) = 2^{-60}$ 程度にとどまり、最終段で `roundHalfEven (sumScaled, 2 ^ guardBits) % (2 ^ precisionBits)` へ丸めることで、既存 `roundTo` 出力の `2^-40` 精度に対して十分小さな誤差に収まる。
ただし、`r2` の計算や各項の更新で生じる丸め方向が `0` 側へ偏る場合は、実装時の誤差検証で `guardBits` を `24` より増やして `I3` の誤差上限（`2^-39`）を確実に満たす値を選ぶ。

`atan2Deg` は、軸上と原点の厳密値（`(0, 0) -> 0`、`x == 0` で `±90`、`y == 0` で `0` または `180`）を先に返す。
それ以外では `abs y <= abs x` の比較結果に応じて比 `z = y / x` または `z = x / y`（`|z| <= 1`）を 1 回だけ固定スケール整数 `zScaled` へ変換する。
半角公式 `halfScaled v = (v * scale) `quot` (scale + isqrt (scale * scale + v * v))` を 2 回適用して `w` を得た後、`|w| <= tan(pi / 16) < 0.2` に対する 20 項の級数 $\sum_{k=0}^{19} (-1)^k \frac{w^{2k+1}}{2k+1}$ を `Integer` 上で累積し、最後に `roundHalfEven (4 * t * 180 * 2 ^ precisionBits, piScaled) % (2 ^ precisionBits)` の形で `2^40` 分母の `Rational` へ戻す。
分子と分母を既約化する GMP の `bignat_gcd` は、各関数あたり末尾の `%` 演算の 1 回だけとなり、級数ループ内では発生しない。

なお、`Golem.Svg.Number` の `roundHalfEven` ヘルパーは、負の数に対しても Haskell 標準の `round` と同じ最近接偶数丸めを行う整数専用の関数とする（`quotRem` を用いて商と余りから判定し、`Rational` を生成しない）。

## 不変条件

- I1: 任意の有理数角度 `d` について、`cosSinDeg d` の第 1 要素は `cosDeg d` と、第 2 要素は `sinDeg d` とそれぞれ等しく、`90` の整数倍では厳密に `(1, 0)`、`(0, 1)`、`(-1, 0)`、`(0, -1)` のいずれかを返す。
- I2: 任意の有理数角度 `d` について、`cosSinDeg (d + 360) == cosSinDeg d` が成り立ち、`abs (c * c + s * s - 1) <= 2^-36`、`abs (sinDeg (-d) + sinDeg d) <= 2^-36`、`abs (cosDeg (90 - d) - sinDeg d) <= 2^-36` を満たす。
- I3: 既存の `Rational` 級数による参照実装と比較し、検証する全角度 `d` について `abs (cosDeg d - refCos d) <= 2^-39`、`abs (sinDeg d - refSin d) <= 2^-39`、および `abs (atan2Deg y x - refAtan2 y x) <= 2^-29` を満たし、さらに `atan2Deg` の戻り値は常に `(-180, 180]` の範囲（原点は `0`）に収まる。
- I4: `cosSinDeg`、`cosDeg`、`sinDeg`、`tanDeg`、`atan2Deg` は純粋な `Integer` と `Rational` の演算だけで構成され、実行環境の CPU アーキテクチャ（x86-64、aarch64、wasm32）を問わず同一入力に対して同一の `Rational` を返す。
- I5: ゼロ、負値、非常に小さいまたは大きい有理数（`±10^-9`、`±10^9`）、および大きな分子分母を持つ有理数を入力しても、ゼロ除算や無限ループを起こさず有限時間で終了する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `d = -450, -360, -270, -180, -90, 0, 90, 180, 270, 360, 450, 720` | 厳密に `(0, -1)`、`(1, 0)`、`(0, 1)`、`(-1, 0)` のいずれか | I1, I2, I4 |
| `d = 0, 45, 1/3, 45/2, -89/7, 179 + 999/1000` | 参照値との差が `2^-39` 以下かつ `d + 360` と完全一致 | I1, I2, I3 |
| `atan2Deg` への軸上と原点（`(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)`） | それぞれ厳密に `0, 90, -90, 0, 180` | I3, I4 |
| `atan2Deg (7 * sinDeg d) (7 * cosDeg d)` と `atan2Deg (sinDeg d) (cosDeg d)` | 差が `2^-29` 度以下かつ `(-180, 180]` 内 | I3, I5 |
| `d = 10^-9, -10^-9, 10^9, -10^9` および 60 桁有理数 | 例外や停止を起こさず `abs c <= 1` かつ `abs s <= 1` 付近の値を返す | I2, I5 |

## 受けいれ条件

- A1: `golem-svg` および `golem-typeset` の全テストスイート（`NumberSpec` を含む）が通過する。
- A2: `emet-generative-art` のウォーム計測（`golem build --target pdf --timings`、n=3 中央値）において、`pdf.write` がベースライン（`80eaf715b` の `5.063s`）比で 50% 以上短縮され、`sample` プロファイル上の `GMP / Integer / Rational` 比率（ベースライン `49.5%`）が `10%` 未満に低下する。
- A3: `modules/golem-typeset/src/Golem/Typeset/Svg.hs` と `modules/golem-svg/src/Golem/Svg.hs` に、`cosDeg` と `sinDeg` を同一角度に対して別々に呼び出す箇所が残っていない。
- A4: `emet-generative-art` および代表 SVG フィクスチャの出力 PDF について、変更前後でバイト列が一致するか、丸め差による差分がある場合でも幾何座標の差が許容誤差（`2^-39` スケール相当）以内であることを確認して記録する。

## テスト設計

- `root ADR 0756 I1: cosSinDeg matches cosDeg, sinDeg, and exact right angles`: `modules/golem-svg/test/NumberSpec.hs` で `[-450 .. 720]` の直角および既知の角度について `cosSinDeg d == (cosDeg d, sinDeg d)` と厳密値を検証する。
- `root ADR 0756 I2: trig identities and 360-degree periodicity`: 既存の `degrees` 一覧および分数角度で周期一致、ピタゴラス恒等式、奇偶性、余角関係を検証する。
- `root ADR 0756 I3: fixed-scale error bound against rational reference`: テストモジュール内に旧 `Rational` 級数を参照実装として置き、`cosDeg` と `sinDeg` の差が `2^-39` 以下、`atan2Deg` の差が `2^-29` 度以下、かつ戻り値が `(-180, 180]` 内であることを検証する。
- `root ADR 0756 I4: pure integer evaluation`: `Golem.Svg.Number` の変更後に外部の浮動小数点の関数が使われていないことを精査で確認し、x86-64 と aarch64 の CI テスト通過で決定性を担保する。
- `root ADR 0756 I5: extreme rational inputs terminate without division by zero`: `±10^-9`、`±10^9`、60 桁有理数に対する `cosSinDeg` と `atan2Deg` を `withinTimeLimits hangLimits` 下で実行する。
- `root ADR 0756 A2: emet-generative-art pdf.write and GMP sample`: 実装後にウォーム 3 回の中央値と `sample` を採取し、変更前との比較結果を PR または調査記録へ残す（一回限りの確認であり `docs/budgets.md` には追加しない）。

## トレードオフ

固定スケールの `Integer` 演算へ置換することで、級数の途中計算が `2^-64` 精度で丸められ、旧 `Rational` 級数と最下位ビット（`2^-40` 近傍）が 1 ULP だけ異なる可能性がある。
その結果、既存の golden PDF や `emet-generative-art` の出力バイト列に微小な文字列表現差が生じる可能性はあるが、SVG 座標の丸め誤差としては無視できる大きさであり、GMP の GCD 計算（CPU 時間の `49.5%`）をほぼ除去できる利点が上回る。
`guardBits` を大きくすれば最下位ビット一致率は高まるものの、`Integer` のワード長が増えるため、`guardBits = 24`（計 64 ビット、2 ワード以内）を既定として実測誤差を確認する。

## 参考文献

- [組版ホットスポットの実測プロファイルとコード分析（2026-12-20）](../research/2026-12-20-typesetting-hotspot-analysis.md)
- [root ADR 0002](0002-determinism.md)
- [golem-pdf ADR 0009](../golem-pdf/adr/0009-svg-figures.md)
- [root ADR 0041](0041-svg-marker-and-number-limits.md)
- [root ADR 0083](0083-svg-number-lower-limit.md)
- [`modules/golem-svg/src/Golem/Svg/Number.hs`](../../modules/golem-svg/src/Golem/Svg/Number.hs#L12-L218)
- [`modules/golem-typeset/src/Golem/Typeset/Svg.hs`](../../modules/golem-typeset/src/Golem/Typeset/Svg.hs#L250-L253)
- [`modules/golem-svg/src/Golem/Svg.hs`](../../modules/golem-svg/src/Golem/Svg.hs#L903-L967)
- [`modules/golem-svg/test/NumberSpec.hs`](../../modules/golem-svg/test/NumberSpec.hs#L14-L167)
