# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 回り込む図版の長さ

## 対象と範囲

この文書は、回り込む図版の除外の長さの元になる、行に交わる方向の図版の長さ `depth` を対象とする。
基準は `22b82dfa7b42141d3d000f6a3e869a61e1d08027` と、この文書と同じ変更に含める `FigureDepth.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [除外の行数と行の判定](0352-exclusion-geometry-dependencies.md) は、除外の長さ（図版の長さとアキの和）を入力とした。
本体の [placeFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L131) は、回り込む図版の長さを次の順に求める。
画像の行に交わる方向の長さ `across` は、行に沿う幅に画像の縦横比を掛けて sp に切り捨てた値である。
縦横比は、横組みでは高さを幅で割った値、縦組みでは幅を高さで割った値である。
画像の行数 `m` は `across` を行送りで切り上げた数である（[Flow/Figures.hs の 186 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L186)）。
`depth` はキャプションがなければ `across`、あれば画像の行数の長さにキャプションの行送りの `n - 1` 行分と大きさを足した値である（[Flow/Figures.hs の 200 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L200)）。
除外の長さは `depth` にアキ `wrap-gap` を足した値である。

モデルの入力は、行に沿う幅、縦横比の分子と分母、行送り、キャプションの行数 `n`、キャプションの行送り `cp` と大きさ `cs`、アキである。
キャプションを改行して行数を数える組版、`cp` を求める `headingBlock`、`wrap-gap` の寸法の換算、幅の指定から幅を求める計算は、この増分の対象外である。
回り込まない図版の `fitFigure` による縮小も、この増分では扱わない。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `FigureDepth.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_across_floor` | [28 行](../../experiments/pagination-proof/FigureDepth.lean#L28) | 分母が正なら、`across` は正確な長さを超えず、その差は 1sp 未満である。 |
| `root_adr0352_i5_image_lines` | [40 行](../../experiments/pagination-proof/FigureDepth.lean#L40) | 画像の行数は画像を覆う最小の行数である。 |
| `root_adr0352_i5_depth_holds` | [46 行](../../experiments/pagination-proof/FigureDepth.lean#L46) | `depth` は画像を含み、キャプションがあれば画像の長さとキャプションの大きさの和以上である。 |
| `root_adr0352_i5_depth_caption_mono` | [58 行](../../experiments/pagination-proof/FigureDepth.lean#L58) | キャプションの行数が増えても、`depth` は短くならない。 |
| `root_adr0352_i5_exclusion_holds_image` | [86 行](../../experiments/pagination-proof/FigureDepth.lean#L86) | 除外の行数は画像の行数以上であり、grid では脇の行が画像の行にかからない。 |

画像の行数の二つの不等式は、前の増分の `ExclusionGeometry.root_adr0352_i5_area_covers` と `root_adr0352_i5_area_least` を使う。
`#print axioms` の結果では、五定理はいずれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  A[ExclusionGeometry.area_covers と area_least] --> I[image_lines]
  I --> H[depth_holds]
  I --> M[depth_caption_mono]
  H --> E[exclusion_holds_image]
  F[across_floor]
```

## 検証と再現

[FigureDepthBoundary.lean](../../experiments/pagination-proof/FigureDepthBoundary.lean) は、閉じた境界 90 件と一般定理の適用 5 件を持ち、手元で 1 秒未満で終わる。
`across` の 16 件は、幅 0、1、7、30 と、割り切れる比と割り切れない比 4 組である。
`depth` の 50 件は、行送り 3 と 5、画像の長さ 0、1、行送りちょうど、行送りの一つ上、行送りの 2 倍、キャプションの行数 0、1、3 を組み合わせる。
除外の行数の 24 件は、アキ 0、1、行送りちょうどを含む。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
`across` を 1 大きくする変異と、画像の行数を切り捨てにする変異は、一般定理の証明が失敗した。
キャプションの前を画像の行数ではなく画像の長さにする変異は、一般定理を通ったが、境界の 24 件が失敗した。
証明の失敗は証明の書き方による失敗で、命題が偽になることの直接の反例ではない。

本体との比較は [FigureDepthFonts.hs](../../experiments/pagination-proof/FigureDepthFonts.hs) で行う。
この比較は、3 種類の画像、図版の幅 3、5、8 字、キャプションの文字数 0、4、30、`wrap-gap` の 1zw と 3mm の計 54 原稿を組む。
本体の `PlacedFigure` の `pfAcross`、`pfImageLines`、`pfExclusionLength` と除外の `exLines` を、モデルの値と比べる。
モデルの入力は、本体の `pfAlong`、`figureProportions`、キャプションの行数 `partRows`、`pfCaptionPitch`、`pfCaptionSize`、style の `wrap-gap` の換算値である。
比較は、キャプションのない原稿と、キャプションが 2 行以上の原稿の両方があることを確かめる。

横組みと縦組み、grid と free の四つの設定で、各 54 原稿、計 216 原稿が一致した。
キャプションの行数は 0〜10 行だった。
本体の `depth` のキャプションの行送りの係数を `n - 1` から `n` に一時的に変えた変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/FigureDepth.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    FIGURE_DEPTH_WRITING="$writing" FIGURE_DEPTH_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/FigureDepthFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、回り込む図版の長さが画像とキャプションを含み、除外が画像の行を覆うことを示す。
キャプションの組版と行数、キャプションの行送りの計算、幅の指定の換算、回り込まない図版の縮小、脇の段落の選び方と字下げ、除外の範囲の始まりが逆に進む場合の扱い、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
