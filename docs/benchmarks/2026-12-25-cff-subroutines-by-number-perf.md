# CFF のサブルーチンを番号で直に引く変更の計測（2026-12-25）

[root ADR 0812](../adr/0812-look-up-cff-subroutines-by-number.md) の受けいれ条件 A1、A2、A3 を確かめた。
結論として、三つの条件をどれも満たした。
生データは [2026-12-25-cff-subroutines-by-number-perf.tsv](2026-12-25-cff-subroutines-by-number-perf.tsv) に保存した。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3（`-O1`、`MACOSX_DEPLOYMENT_TARGET=14.0`）。`cabal build exe:golem` でビルドし、固定の版の wasmtime 48.0.12 とリンクした。
- 変更前（`before`）: `main` の `e144dacf7`
- 変更後（`after`）: `04a60c6fc`（同じ `main` に、この変更だけを足したコミット）。版の表示は変更前と同じにした。
- 書籍: `9654ef2c1` の『蟹工船』、数理論理学の見本（`samples/math/logic`）、マニュアルに、フォントを置いたもの
- 命令数: `/usr/bin/time -l` の `instructions retired`

計測の間、ほかのビルドが同じマシンで動いていて、1 分の平均負荷は 117 から 188 だった。
このため、時間でなく命令数で比べる。

## PDF のバイト列（A1）

三冊の印刷用と画面用の PDF を、`build` と `.golem` を消してから変更の前後で組み、`cmp` で比べた。
六つとも、バイト列が一致した。

| 本 | 出力 | 大きさ（バイト） | SHA-256 の先頭 |
| --- | --- | ---: | --- |
| 『蟹工船』 | 印刷用 | 1,659,483 | `f93153109f54984e` |
| 『蟹工船』 | 画面用 | 1,650,907 | `d5efe51c36a0d7e8` |
| 数理論理学の見本 | 印刷用 | 2,209,574 | `95b305ba49376b09` |
| 数理論理学の見本 | 画面用 | 2,208,577 | `d80ec1b31c93db36` |
| マニュアル | 印刷用 | 8,784,216 | `55b0adbbca053b8d` |
| マニュアル | 画面用 | 8,799,798 | `ee5e978ce9c3ee28` |

## 公開の関数の結果（I1）

二つの版の `CidKeyed.hs` をそれぞれリンクした小さいプログラムで、三つの公開の関数の結果を比べた。
フォントは、SourceSansPro-Regular、SourceSerif4-Regular、STIX2Math、HaranoAjiMincho-Regular、NotoSerifJP-Regular の五つである。
`seacComponents` と `cidKeyedCff` は 0 番から 17,000 番まで 17 番おき、`cffGlyphTop` は 170 番おきのグリフで動かした。
どの組も結果が一致した。
`cidKeyedCff` は、書き出した表の長さと、全バイトから作ったハッシュを比べた。
`seacComponents` の結果は、どのフォントでも空だった。

## 命令数（A2、A3）

値は、交互に三回ずつ動かした中央値である。

| 条件 | 対象 | 変更前（10 億） | 変更後（10 億） | 比べた値 | 求める値 |
| --- | --- | ---: | ---: | ---: | ---: |
| A2 | NotoSerifJP-Regular の `seacComponents`、1,001 グリフ | 6.51 | 0.46 | 変更前の 7.0% | 10% 以下 |
| A3 | 『蟹工船』の印刷用の PDF、`-N1` | 44.06 | 34.60 | −21.5% | −15% 以下 |
