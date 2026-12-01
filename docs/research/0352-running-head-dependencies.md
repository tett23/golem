# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 柱とノンブルの位置

## 対象と範囲

この文書は、マスターページの柱とノンブルの位置、柱の行のベースライン、柱の行がページからはみ出す G07052 の判定を対象とする。
基準は `b593c050b85053ecf2247aa3744bb6ce19c206ed` と、この文書と同じ変更に含める `RunningHead.lean` である。
Lean 4.7.0 で、公開一般定理 9 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[LayoutSpec.hs の masterGeometry](https://github.com/tett23/golem/blob/b593c050b85053ecf2247aa3744bb6ce19c206ed/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L359) が、柱とノンブルの位置を奇数と偶数のページの版面から求める。
上下の位置は、top なら天の余白の中央、bottom なら地の余白の中央で、sp の切り捨てで求める。
左右の位置は、left と right が版面の左端と右端、center が版面の中央、outside がノドと反対の端、inside がノドの側の端である。
[runningHeadBaselines](https://github.com/tett23/golem/blob/b593c050b85053ecf2247aa3744bb6ce19c206ed/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L300) は、柱の行のベースラインを行の順に並べる。
位置がページの中央より上なら（[anchorAtHead](https://github.com/tett23/golem/blob/b593c050b85053ecf2247aa3744bb6ce19c206ed/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L293)）最後の行が位置の上にあり、ほかの行は上へ、そうでなければ最初の行が位置の上にあり、ほかの行は下へ並ぶ。
[runningHeadFits](https://github.com/tett23/golem/blob/b593c050b85053ecf2247aa3744bb6ce19c206ed/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L309) は、最も高いベースラインの上に文字の大きさの 88/100 を、最も低いベースラインの下に残りを取った字面がページからはみ出せば G07052 にする。
モデルは、版面を前の増分の [版面の計算](0352-page-area-dependencies.md) の `Rect` で受け取り、寸法を sp にした後の整数で書く。
柱の内容の組版と、文字スタイルによる大きさの指定は、この増分の対象外である。

## 定理と公理

公開定理は次の九つで、完全名は次の名前に `RunningHead.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_anchor_in_margin` | [61 行](../../experiments/pagination-proof/RunningHead.lean#L61) | 版面がページの中にあれば、top の位置は天の余白の中に、bottom の位置は地の余白の中にある。 |
| `root_adr0352_i5_anchor_middle` | [68 行](../../experiments/pagination-proof/RunningHead.lean#L68) | 位置の 2 倍は、余白の両端の和と等しいか 1 だけ小さい。 |
| `root_adr0352_i5_anchor_sides` | [76 行](../../experiments/pagination-proof/RunningHead.lean#L76) | ノドが右のページでは outside は版面の左端に始め揃えで、inside は右端に終わり揃えで置かれ、ノドが左のページではその逆になる。 |
| `root_adr0352_i5_anchor_at_head` | [85 行](../../experiments/pagination-proof/RunningHead.lean#L85) | 版面の上端がページの下端から 2sp 以上上にあれば top の位置はページの中央より上にあり、版面の下端がページの中にあれば bottom の位置はそうでない。 |
| `root_adr0352_i5_baselines_step` | [93 行](../../experiments/pagination-proof/RunningHead.lean#L93) | 柱の行は、行の順に一行送りずつ下がる。 |
| `root_adr0352_i5_baselines_anchor` | [103 行](../../experiments/pagination-proof/RunningHead.lean#L103) | 天の柱の最後の行と、地の柱の最初の行は、位置の上にある。 |
| `root_adr0352_i5_fits_every_line` | [123 行](../../experiments/pagination-proof/RunningHead.lean#L123) | 行が一つ以上あれば、最も高い行と最も低い行の字面がページの中にあることと、すべての行の字面がページの中にあることは同値である。 |
| `root_adr0352_i5_anchor_mirror` | [137 行](../../experiments/pagination-proof/RunningHead.lean#L137) | 見開きの二つの版面が鏡像なら、outside と inside の位置も鏡像で、揃え方は入れ替わる。 |
| `root_adr0352_i5_above_le` | [145 行](../../experiments/pagination-proof/RunningHead.lean#L145) | ベースラインの上に取る長さは、文字の大きさを超えない。 |

`#print axioms` の結果では、`root_adr0352_i5_anchor_sides` と `root_adr0352_i5_baselines_anchor` は `propext` だけに依存し、ほかの七定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  Y[anchorY] --> IM[anchor_in_margin]
  Y --> MD[anchor_middle]
  Y --> AH[anchor_at_head]
  X[anchorX] --> SD[anchor_sides]
  X --> MR[anchor_mirror]
  L[line] --> ST[baselines_step]
  L --> BA[baselines_anchor]
  LB[line_between] --> FE[fits_every_line]
  F[fits] --> FE
  R[HeadingBlock.roundHalfEven] --> AL[above_le]
```

## 検証と再現

[RunningHeadBoundary.lean](../../experiments/pagination-proof/RunningHeadBoundary.lean) は、閉じた境界 146 件と一般定理の適用 2 件を持ち、手元で 1 秒未満で終わる。
境界は、四つの版面での上下と左右のすべての位置、ページの中央の前後の位置、二つの余白での柱の行の並び、余白に収まる行とはみ出す行、7 種類の文字の大きさのベースラインの上の長さである。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた四つの変異は、すべて定理の証明で失敗した。
outside をノドの側に置く変異、地の位置を余白の三分の一にする変異、天の柱の行の順を逆にする変異、最も低い行の字面の下を確かめない変異であり、境界だけで比べてもそれぞれ 16 件、2 件、2 件、5 件が失敗した。

本体との比較は [RunningHeadFonts.hs](../../experiments/pagination-proof/RunningHeadFonts.hs) で行う。
この比較は、横組みと縦組み、四つの綴じ方と位置の決め方、五つの天、二つの行数、柱の十の位置、14 通りの奇数と偶数のページの行数、三通りのノンブルを組み合わせた 33600 の style.toml を作る。
さらに、天または地の余白が数ポイントしかない 720 の style.toml を加え、最も外の行の字面の上端または下端で判定が分かれる場合を含める。
柱を除いた style.toml の版面を本体で求めてモデルに渡し、柱を加えた style.toml の本体の結果と比べる。
比べた 23192 件すべてで、柱とノンブルの位置、`runningHeadBaselines` のベースライン、G07052 の有無が一致し、11094 件が版面になり、12098 件が G07052 になった。
版面にならない style.toml と、読み取りが拒否した style.toml の 11128 件は比べていない。
本体の golem-layout-spec に一時的に入れた四つの変異は、比較がすべて拒否した。
outside の位置をノドの側にする変異、地の位置を余白の三分の一にする変異、最も低い行をベースラインで確かめる変異、天の柱の行の順を逆にする変異である。
最も低い行の変異は、余白が数ポイントの style.toml を加える前の比較では拒否されなかった。
変異は golem-layout-spec をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/RunningHead.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/RunningHeadFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
九定理は、柱とノンブルが余白の中央の、ノドと小口に応じた版面の端に置かれ、柱の行が一行送りずつ外へ並び、最も外と内の行で G07052 が決まることを示す。
柱の内容の組版、文字スタイルによる大きさ、罫線と隠しノンブルの検査、回した図版を置くページの選び方、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
