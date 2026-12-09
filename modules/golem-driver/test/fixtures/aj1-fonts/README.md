# Adobe-Japan1 の CID キーのフォントのテストデータ

入れ子のかぎ括弧を小かぎで組むテスト（[root ADR 0632](../../../../../docs/adr/0632-set-nested-kagi-brackets-in-short-glyphs.md)）のためのフォントである。
小かぎの字形（CID 12123 から 12126 と 12133 から 12136）は、Adobe-Japan1-4 以降の CID キーの CFF のフォントにしかない。
このリポジトリには、そうしたフォントのフィクスチャが無かったので、原ノ味明朝の Regular を変えずに置く。
原ノ味フォントは、Source Han の字形を Adobe-Japan1-7 の CID に並べ直したフォントである。

| フォント | 入手元 | SHA-256 |
| --- | --- | --- |
| 原ノ味明朝 Regular（`HaranoAjiMincho-Regular.otf`） | [trueroad/HaranoAjiFonts の 20250811（f0f692c1e39593751a4796082fa5232185d91ecd）](https://github.com/trueroad/HaranoAjiFonts/blob/f0f692c1e39593751a4796082fa5232185d91ecd/HaranoAjiMincho-Regular.otf) | `66ef3270e68690612e8bf982acfad0e8b40212ce64661cce2bb6d3a98ac84717` |

ライセンスは SIL Open Font License 1.1 で、本文を `LICENSE-HaranoAjiFonts.txt` に置く。

サブセットにせずに置くのは、サブセットを作る道具（FontTools の `pyftsubset`）を、このフィクスチャを足したときの環境で動かせなかったからである。
リポジトリには、すでに全体のままの CJK のフォント（`examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf`）がある。

Adobe-Japan1-3 のフォントの場合は、テストが、このフォントの Top DICT の ROS の Supplement の数を、読み込んだ後に 7 から 3 に書き換えて作る。
