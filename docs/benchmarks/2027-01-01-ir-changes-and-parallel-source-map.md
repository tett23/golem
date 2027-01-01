# 対応表の並列化までを入れた版のプレビューの計測（2027-01-01）

ユーザーマニュアル（582 ページ、以下「マニュアル」）のプレビューは、load average が 35 から 47 のとき、中央値で 22.0 秒かかった。
別々に見た中央値は、`golem build` が 20.0 秒、`shem render` が 1.9 秒である。
目標の 15 秒には届いていない。

対応表を作る段（`pdf.sourceMap`）の経過時間は、並列にする変更を外した版の 18% になった。
これは、[root ADR 0880](../adr/0880-write-the-source-map-in-parallel.md) の受けいれ条件 A2（60% 以下）を満たす。

生データは [2027-01-01-ir-changes-and-parallel-source-map.tsv](2027-01-01-ir-changes-and-parallel-source-map.tsv) に保存した。
G は 10 億を表す。

## 計測環境

- OS とマシン: macOS 27.0、Apple M1 Max（10 コア）
- コンパイラ: GHC 9.10.3。`cabal build exe:golem` でビルドした。
- 本: マニュアル。キャッシュは残した。
- 版:
  - 変更後: `main` の `c82ab9426`。[root ADR 0868](../adr/0868-join-glyph-runs-across-boxes.md)、[root ADR 0880](../adr/0880-write-the-source-map-in-parallel.md)、[root ADR 0881](../adr/0881-write-the-pdf-once-with-a-source-map.md)、[root ADR 0882](../adr/0882-accumulate-the-flow-in-a-sequence.md) を含む。
  - 0880 なし: 変更後の版から、`LayoutMap.hs` だけを [root ADR 0880](../adr/0880-write-the-source-map-in-parallel.md) の実装の前に戻したもの。
- shem: 0.1.0-rc13

ほかの作業が同じマシンで動いていた。

## 対応表の段

`golem build --target pdf --no-notices --source-map --timings-detail` を、二つの版で交互に 5 回ずつ動かした。
load average は 73 から 148 だった。

| 値（中央値） | 0880 なし | 変更後 |
| --- | ---: | ---: |
| `pdf.sourceMap` の経過時間（秒） | 6.42 | 1.15 |

5 組のそれぞれで比べても、変更後は 0880 なしの 15% から 25% だった。
PDF、`layout-map.json`、`pages.json` は、10 回ともバイト単位で一致した。

## プレビュー

`golem build --target pdf --no-notices --source-map` の後に、`shem render --dpi 156` で全ページを画像にした。
これを 5 回繰り返した。

| 値（中央値） | `golem build` | `shem render` |
| --- | ---: | ---: |
| 経過時間（秒） | 19.97 | 1.86 |
| 実行命令数（G） | 144.7 | 46.6 |
| 最大 RSS（MB） | 2,669 | 380 |

`golem build` の経過時間は、同じ命令数でも 16.6 秒から 20.6 秒の間で変わった。
この 5 回の数分前に、load average が 50 から 59 のときに動かした 3 回では、12.4 秒、15.1 秒、15.8 秒だった。
この 3 回は、`shem render` を 96 dpi と PPM で動かしたので、上の表に入れていない。

## 限界

- load average が 200 前後のときの経過時間は、この版では測っていない。
- 経過時間はほかの作業の影響を受けるので、別の日の記録とそのまま比べることはできない。
