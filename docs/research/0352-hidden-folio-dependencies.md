# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 隠しノンブルの位置と重なり

## 対象と範囲

この文書は、トンボのある PDF の隠しノンブルの位置と、隠しノンブルが版面か傍注の領域に重なる G07050 の判定を対象とする。
基準は `d374e546fc7abc5d7d7c7f21240b4d824bc42ca5` と、この文書と同じ変更に含める `HiddenFolio.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[LayoutSpec.hs の hiddenFolioGeometry](https://github.com/tett23/golem/blob/d374e546fc7abc5d7d7c7f21240b4d824bc42ca5/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L342) が、見開きの style.toml でトンボを付けるときに隠しノンブルを置く。
隠しノンブルの列は、ノドの仕上がり線から gutter の位置を中心線とし、その両側に文字の大きさの半分（sp の切り捨て）の幅を持つ。
奇数と偶数のページのどちらかで、列が版面か傍注の領域と左右方向に重なれば G07050 になる。
左右固定の style.toml、トンボのない PDF、無効にした隠しノンブルでは、隠しノンブルを置かない。
モデルは、版面と傍注の領域を前の増分の [版面の計算](0352-page-area-dependencies.md) の `Rect` で受け取り、寸法を sp にした後の整数で書く。
罫線の検査と、文字スタイルによる隠しノンブルの大きさの決め方は、この増分の対象外である。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `HiddenFolio.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_centre_gutter` | [27 行](../../experiments/pagination-proof/HiddenFolio.lean#L27) | 中心線はノドの仕上がり線から gutter の位置にあり、奇数と偶数のページの中心線の和はページの幅である。 |
| `root_adr0352_i5_overlap_sides` | [37 行](../../experiments/pagination-proof/HiddenFolio.lean#L37) | 列が長方形に重ならないことは、列が長方形の左か右に収まることと同値である。 |
| `root_adr0352_i5_overlap_mirror` | [44 行](../../experiments/pagination-proof/HiddenFolio.lean#L44) | 奇数と偶数のページの版面が鏡像なら、列は一方の版面に重なるときに限り、もう一方にも重なる。 |
| `root_adr0352_i5_margin_clears` | [52 行](../../experiments/pagination-proof/HiddenFolio.lean#L52) | ノドの余白が gutter と文字の大きさの半分の和以上なら、列は版面に重ならない。 |
| `root_adr0352_i5_clear_all` | [63 行](../../experiments/pagination-proof/HiddenFolio.lean#L63) | G07050 にならないことは、どのページのどの長方形にも列が重ならないことと同値である。 |

`#print axioms` の結果では、`root_adr0352_i5_clear_all` は `propext` と `Quot.sound` に依存し、ほかの四定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  C[centre] --> CG[centre_gutter]
  O[overlaps] --> OS[overlap_sides]
  C --> OM[overlap_mirror]
  O --> OM
  OS --> MC[margin_clears]
  L[clear] --> CA[clear_all]
```

## 検証と再現

[HiddenFolioBoundary.lean](../../experiments/pagination-proof/HiddenFolioBoundary.lean) は、閉じた境界 114 件と一般定理の適用 2 件を持ち、手元で 1 秒未満で終わる。
境界は、二つの綴じ方と三つのページの中心線、文字の大きさが 0、奇数、偶数の列が長方形にちょうど接する位置と一つ重なる位置、版面と傍注の領域の並びでの G07050 の有無である。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて定理の証明で失敗した。
中心線を小口の側に置く変異、列の版面の側の半分の幅を除く変異、接するだけの位置を重なりとする変異であり、境界だけで比べてもそれぞれ 30 件、8 件、2 件が失敗した。

本体との比較は [HiddenFolioFonts.hs](../../experiments/pagination-proof/HiddenFolioFonts.hs) で行う。
この比較は、二つの綴じ方と六つのノドの距離、左右固定の一つの style.toml に、7 種類の傍注の指定と 49 種類の隠しノンブルの指定を組み合わせた 4459 の style.toml を作る。
隠しノンブルを除き、トンボのない style.toml の版面を本体で求めてモデルに渡し、隠しノンブルを加えた style.toml の本体の結果をトンボありとなしで比べる。
比べた 2160 件すべてが一致し、652 件で隠しノンブルが置かれ、1148 件で置かれず、360 件が G07050 になった。
トンボのない PDF では、どの style.toml にも隠しノンブルが置かれなかった。
版面にならない style.toml と、読み取りが拒否した style.toml の 2299 件は比べていない。
本体の golem-layout-spec に一時的に入れた三つの変異は、比較がすべて拒否した。
中心線を小口の側に置く変異、列の版面の側の半分の幅を除く変異、傍注の領域を重なりの検査から外す変異である。
半分の幅の変異は、ノドの距離 16mm を加える前の比較では拒否されなかった。
`root_adr0352_i5_overlap_mirror` のとおり、鏡像の版面ではもう一方のページの検査が同じ結果を出すため、この変異はノドの側に置いた傍注の領域でだけ現れる。
変異は golem-layout-spec をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/HiddenFolio.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/HiddenFolioFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、隠しノンブルがノドから gutter の位置に鏡像で置かれ、G07050 が列と長方形の左右の重なりだけで決まることを示す。
罫線の検査、文字スタイルによる隠しノンブルの大きさ、回した図版を置くページの選び方、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
