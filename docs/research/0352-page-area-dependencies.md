# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 版面の計算

## 対象と範囲

この文書は、style.toml の版面の指定から、版面の大きさと位置、段、行の位置を求める計算を対象とする。
基準は `ff319608efa184a3bf0c4c38154bf4864ff2433e` と、この文書と同じ変更に含める `PageArea.lean` である。
Lean 4.7.0 で、公開一般定理 8 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[LayoutSpec.hs の pageGeometry](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L134) が版面を求める。
行の並びの奥行きは、行数より一つ少ない行送りと一字の大きさの和である（[152 行](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L152)）。
段の長さは、字数より一つ少ない字送りと一字の大きさの和である（[154 行](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L154)）。
版面の位置は、天からの距離と、ノド、左、右のいずれかからの距離で決まる（[161 行](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L161)）。
段は横組みでは左から右へ、縦組みでは上から下へ並び（[172 行](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L172)）、行の位置は横組みではベースライン、縦組みでは中心線である（[177 行](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L177)）。
字数、行数、段数が 0、行送りが文字の大きさより小さい、または版面がページからはみ出す指定は、G07001 になる（[181 行](https://github.com/tett23/golem/blob/ff319608efa184a3bf0c4c38154bf4864ff2433e/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L181)）。
モデルは、寸法を前の増分の [style.toml の寸法の読み取り](0352-style-dimension-dependencies.md) で sp にした後の整数で書く。
傍注の領域、脚注の区切り線、罫線、柱、隠しノンブルの検査は、この増分の対象外である。

## 定理と公理

公開定理は次の八つで、完全名は次の名前に `PageArea.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_area_mirror` | [83 行](../../experiments/pagination-proof/PageArea.lean#L83) | 見開きの奇数と偶数のページの版面は、左端の位置の和に版面の幅を足すとページの幅になり、高さの位置が等しい。 |
| `root_adr0352_i5_area_fixed` | [89 行](../../experiments/pagination-proof/PageArea.lean#L89) | 左または右から位置を決めた版面は、どのページでも同じである。 |
| `root_adr0352_i5_area_top` | [95 行](../../experiments/pagination-proof/PageArea.lean#L95) | 版面の上端は、ページの上端から天の距離だけ下にある。 |
| `root_adr0352_i5_columns_horizontal` | [103 行](../../experiments/pagination-proof/PageArea.lean#L103) | 横組みの段は、前の段から段の長さと段間だけ右にあり、版面の中にあり、最後の段は版面の右端で終わる。 |
| `root_adr0352_i5_columns_vertical` | [127 行](../../experiments/pagination-proof/PageArea.lean#L127) | 縦組みの段は、最初の段が版面の上端から始まり、前の段の段間だけ下にあり、最後の段は版面の下端で終わる。 |
| `root_adr0352_i5_grid_inside` | [170 行](../../experiments/pagination-proof/PageArea.lean#L170) | どの行の字面も、行の並びの奥行きの中に収まる。 |
| `root_adr0352_i5_grid_apart` | [182 行](../../experiments/pagination-proof/PageArea.lean#L182) | 行送りが文字の大きさ以上なら、次の行の字面はこの行の字面の後から始まる。 |
| `root_adr0352_i5_accepted_on_page` | [189 行](../../experiments/pagination-proof/PageArea.lean#L189) | G07001 にならない版面は、奇数と偶数のページのどちらでもページの中にある。 |

横組みの行の位置は、字面の上端から文字の大きさの 88/100 を Haskell の `round` で丸めた位置にあり、補題 `lead_le` がこの値が文字の大きさを超えないことを示す。
`#print axioms` の結果では、`root_adr0352_i5_area_fixed` は公理に依存せず、ほかの七定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  A[areaOn] --> M[area_mirror]
  A --> F[area_fixed]
  A --> T[area_top]
  S[step_le] --> H[columns_horizontal]
  S --> V[columns_vertical]
  S --> G[grid_inside]
  L[lead_le] --> G
  R[HeadingBlock.roundHalfEven] --> L
  P[line] --> D[grid_apart]
  O[overflow] --> AC[accepted_on_page]
```

## 検証と再現

[PageAreaBoundary.lean](../../experiments/pagination-proof/PageAreaBoundary.lean) は、閉じた境界 1172 件と一般定理の適用 4 件を持ち、手元で 6 秒ほどで終わる。
境界の 1152 件は、二つのページ、横組みと縦組み、見開きの左綴じと右綴じ、左右固定の左と右、行送りが文字の大きさ以上と未満、一字一行一段、一段、三段、正と負の天を組み合わせ、大きさ、位置、段、行の位置、G07001 の有無を比べる。
残りの 20 件は、10 種類の文字の大きさで行の位置を比べる。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた四つの変異は、すべて検査で失敗した。
縦組みの段の位置を一段ずらす変異と、行の並びの奥行きに一字の大きさを足さない変異は、定理の証明が失敗し、境界だけで比べてもそれぞれ 192 件が失敗した。
見開きの奇数と偶数のページのノドを入れ替える変異は、定理の証明が通り、境界の 288 件だけが失敗した。
鏡像の定理は二つのページの位置の和を述べるので、どちらのページのノドが右にあるかは境界と比較だけが確かめる。
ベースラインの比を 88/99 にする変異も、定理の証明が通り、境界の 5 件だけが失敗した。
`lead_le` はベースラインが字面の中にあることだけを述べ、その値は境界と比較だけが確かめる。

本体との比較は [PageAreaFonts.hs](../../experiments/pagination-proof/PageAreaFonts.hs) で行う。
この比較は、三つのページの大きさ、横組みと縦組み、四つの綴じ方と位置の決め方、三つの文字の大きさと行送り、字数、行数、段数、字送り、天とノドの距離を組み合わせた 10368 の style.toml を本体の `parseStyle` で読む。
読めた 6480 件で本体の `pageGeometry` を呼び、版面、段、行の位置、または G07001 の有無をモデルと比べた。
6480 件すべてが一致し、944 件が版面になり、5536 件が G07001 になった。
書字方向、綴じ方と位置の決め方、段数の組のそれぞれに、版面になった指定が含まれる。
見開きに負の距離を書いた 3888 件は、style.toml の読み取りが拒否した。
本体の golem-layout-spec に一時的に入れた三つの変異は、比較がすべて拒否した。
見開きのノドの左右を入れ替える変異、縦組みの段を下から上へ並べる変異、縦組みの中心線を字面の三分の一の位置にする変異である。
変異は golem-layout-spec をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/PageArea.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/PageAreaFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
八定理は、版面が天とノドの指定どおりに置かれ、段が版面を隙間なく分け、行の字面が版面の中に並ぶことを示す。
傍注の領域、脚注の区切り線、罫線、柱、隠しノンブルの検査、回した図版を置くページの選び方、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
