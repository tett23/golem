# ADR 0864: 読まれない GlyphView、PDF の状態の繰り返し、字の収集の回数を単独では減らさない

Status: proposed

## 文脈

Golem は、ページを描いた後に、描いた字の記録（`GlyphUse`）を何度も読む。
マニュアルでは、この記録が 418,263 個ある。
その前後に、減らせそうなむだが三つ見つかった。

- 入稿前の検査のために字ごとに作る `GlyphView` の多くは、読まれない。
- PDF の命令には、直前と同じ書体や色を指定し直すものが多い。
- 書体ごとの字と、字が最初に現れる位置を、別々の走査で集めている（[`collectGlyphMaps`](https://github.com/tett23/golem/blob/4a65cadcac7b0a4ea8a3b498d38f86030d78683a/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L938-L952)）。

それぞれを単独で減らせばプレビューが速くなるかを調べた。

## 調査した事項

マシンは Apple M1 Max（10 コア）、GHC は 9.10.3 である。
計測の命令は `golem build --target pdf --no-notices --source-map` で、計測の間はほかのビルドが CPU を使っていた。
命令数は同じバイナリでも数 % 揺れるので、効果は割り当ての量で比べた。

### 読まれない GlyphView を省く

試作は、字形の番号が 0 の字（書体に無い字）の `GlyphView` だけを残す（[`Draw.hs`](https://github.com/tett23/golem/blob/edf0fe2c7222042e09fb5d2d405bc82b84b1dfc6/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L1168-L1172)）。
割り当ての減りは、大きい本でも約 0.1% だった（[記録](https://github.com/tett23/golem/blob/d8abcc021a76a0ee28edffba14e69c8b8f5891af/poc-results/ir-counts/ab-summary.tsv)）。

| 本 | 計測の回数 | 割り当て 前 → 後（GB） |
| --- | ---: | ---: |
| マニュアル | 1 | 49.42 → 49.36 |
| 数理論理学 | 3 | 9.49 → 9.49 |
| 蟹工船 | 3 | 7.01 → 7.01 |

PDF と対応表のハッシュは、3 冊とも前後で同じだった。

### PDF の同じ状態の繰り返しを省く

試作は、すでに設定してある状態を設定し直す命令を書かない（[`Writer.hs`](https://github.com/tett23/golem/blob/f51e905a1d2ae160d685b1b314a2f9c56faade87/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L730-L733)）。
行の中の字のまとまりを箱をまたいでつなげる試作（A）に重ねて測った。
PDF の命令は減ったが、割り当ての減りは約 0.1% だった（[調査（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)）。

| 値 | 本 | A | A と繰り返しの省略 |
| --- | --- | ---: | ---: |
| PDF の命令の数 | マニュアル | 1,191,956 | 1,113,932 |
| PDF の命令の数 | 蟹工船 | 167,091 | 158,581 |
| ビルドの割り当て（GB） | マニュアル | 47.32 | 47.27 |
| ビルドの割り当て（GB） | 蟹工船 | 6.496 | 6.490 |
| `shem render` の命令数（G、150 dpi） | マニュアル | 44.17 | 44.11 |
| `shem render` の命令数（G、150 dpi） | 蟹工船 | 7.53 | 7.52 |

A を入れずに、この省略だけを入れた計測はない。

### 字の収集を一度にする

収集を一度の走査にまとめる案の効果は、見積もりで 0.1% 未満だった（[調査（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)）。
この案だけを前後で比べた計測はない。

ただし、一度の走査で集めるコードは、コミット [`e3960db47`](https://github.com/tett23/golem/commit/e3960db47023bc0dd25bb60b5fdcce38b94d9a38) にある。
描く字を連続した配列に置く試作（[`234adfcfc`](https://github.com/tett23/golem/commit/234adfcfcd8b57aae8732cf301213c90cf48092d)）は、このコードを土台にしている。

## 決定

三つの案は、どれも単独では `main` に入れない。
割り当ての減りが約 0.1% では、増えるコードと確かめの手間に見合わない。

この決定は、ほかの案の一部として同じ変更を入れることを妨げない。
字の配列の案と、一つの基線の字を一つの `TJ` にまとめる案は、それぞれの ADR で決める。

## 見直す条件

- `GlyphView`: 字の配列の案を採らないと決めたとき。採れば、字ごとの `GlyphView` は無くなる。
- 同じ状態の繰り返し: 一つの基線の字を一つの `TJ` にまとめる案を採るとき。
- 字の収集: 単独では見直さない。

## 不変条件

なし。
この ADR は試作を採らないことを決めるだけで、Golem の振る舞いを変えない。

## トレードオフ

PDF には、同じ状態を指定し直す命令が残る。
そのため、PDF の命令の数は、必要な数より多いままになる。

## 参考文献

- [プレビューと組版の速さの調査（2026-12-26）](../research/2026-12-26-preview-speed-investigation.md)
- [中間表現を減らしてプレビューを速くする試行（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)
