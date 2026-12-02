# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 回り込まない図版の大きさ

## 対象と範囲

この文書は、回り込まない図版の大きさを決める `fitFigure` と、図版の幅の指定を sp にする `figureWidthSp` を対象とする。
基準は `648917c1d7e5d3efda97b7c1993e42940515394d` と、この文書と同じ変更に含める `FitFigure.lean` である。
Lean 4.7.0 で、公開一般定理 6 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体の [fitFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L656) は、図版の幅 `along0`、段の行数 `l`、行送り `p`、版面の文字の大きさ `fs`、キャプションの行数を受け取る。
行に交わる方向の余地は、キャプションがあれば `l` からキャプションの行数を除いた行数の長さ、なければ段の深さ `(l - 1) * p + fs` で、負にはならない。
幅に縦横比を掛けた長さが余地に収まれば、図版はそのままの幅で置かれる。
収まらなければ、行に交わる長さを余地にし、幅を余地を縦横比で割って sp に切り捨てた値にする。
[placeFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L184) は、回り込まない図版について、幅と行長の小さいほうでこの関数を呼ぶ。

図版の幅は、[FigureWidth.hs の figureWidthSp](../../modules/golem-doc/src/Golem/Doc/FigureWidth.hs#L61) が指定から求める。
長さの指定はそのまま使い、`zw` は文字の大きさを掛けて半分を偶数の側へ丸め、`%` は行長を掛けて 100 で割り、sp に切り捨てる。
`zw` の丸めは、前の増分の `HeadingBlock.roundHalfEven` を使う。
長さの単位の換算 `toSp`、回した図版の枠、キャプションが段に収まらない場合の誤り（G07131 など）は、この増分の対象外である。

## 定理と公理

公開定理は次の六つで、完全名は次の名前に `FitFigure.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_fit_room` | [25 行](../../experiments/pagination-proof/FitFigure.lean#L25) | 図版の行に交わる長さは余地を超えない。 |
| `root_adr0352_i5_fit_keeps` | [34 行](../../experiments/pagination-proof/FitFigure.lean#L34) | 余地に収まる図版は、指定の幅と縮めていない長さのまま置かれる。 |
| `root_adr0352_i5_fit_narrower` | [48 行](../../experiments/pagination-proof/FitFigure.lean#L48) | 縮めた図版の幅は、指定の幅より狭い。 |
| `root_adr0352_i5_fit_proportion` | [65 行](../../experiments/pagination-proof/FitFigure.lean#L65) | 縮めた図版の幅は、縦横比を掛けて余地に収まる最大の sp である。 |
| `root_adr0352_i5_fit_mono` | [80 行](../../experiments/pagination-proof/FitFigure.lean#L80) | 余地が広がっても、図版の幅は狭くならない。 |
| `root_adr0352_i5_percent_within` | [107 行](../../experiments/pagination-proof/FitFigure.lean#L107) | 100% 以下の幅は行長を超えない。 |

`#print axioms` の結果では、`root_adr0352_i5_fit_keeps` は `propext` だけに依存し、ほかの五定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  F[fit] --> R[fit_room]
  F --> K[fit_keeps]
  F --> N[fit_narrower]
  F --> P[fit_proportion]
  N --> M[fit_mono]
  W[percentWidth] --> X[percent_within]
  H[HeadingBlock.roundHalfEven] --> Z[zwWidth]
```

## 検証と再現

[FitFigureBoundary.lean](../../experiments/pagination-proof/FitFigureBoundary.lean) は、閉じた境界 110 件と一般定理の適用 6 件を持ち、手元で 1 秒未満で終わる。
余地の 30 件は、行数 0、1、3、二つの版面、キャプションなし、0 行、1 行、段と同じ行数、段より多い行数を含む。
大きさの 48 件は、縦横比 3 組、幅 4 種類、余地 4 種類で、余地の下、ちょうど、上の場合を含む。
幅の 32 件は、`%` の 16 件と、半分ちょうどを含む `zw` の 16 件である。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
縮めた幅を 1sp 大きくする変異と、`%` の幅を 1sp 大きくする変異は、証明が失敗した。
キャプションのない余地から版面の文字の大きさを外す変異は、一般定理を通ったが、境界の 4 件が失敗した。
証明の失敗は証明の書き方による失敗で、命題が偽になることの直接の反例ではない。

本体との比較は [FitFigureFonts.hs](../../experiments/pagination-proof/FitFigureFonts.hs) で行う。
この比較は、本体の `fitFigure` を、縦横比 6 種類、幅 0〜30、行数 0〜6、行送り 2 種類、文字の大きさ 2 種類、キャプションなしと 0〜3 行の全組 26,040 件で直接呼ぶ。
本体の `figureWidthSp` も、11 種類の指定、42 種類の文字の大きさ、41 種類の行長の全組 18,942 件で直接呼ぶ。
さらに、3 種類の画像、幅の指定なし、5zw、50%、100%、40mm、キャプションの有無の 30 原稿を組み、本体の `pfAlong` と `pfAcross` をモデルと比べる。
比較は、縮めた図版と縮めない図版の両方があることを確かめる。

直接の呼び出しは全件が一致した。
図版は、横組みと縦組み、grid と free の四つの設定で、各 30 原稿、計 120 原稿が一致した。
縮めた図版は、設定ごとに 18〜25 原稿だった。
本体の `fitFigure` のキャプションのない余地から版面の文字の大きさを一時的に外した変異は、直接の比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/FitFigure.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    FIT_FIGURE_WRITING="$writing" FIT_FIGURE_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/FitFigureFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
六定理は、回り込まない図版が行に交わる方向の余地に収まり、縮めるときは狭まって縦横比を保つことを示す。
長さの単位の換算、回した図版の枠、キャプションと見出しの行数、見出しの最少行数、脇の段落の選び方と字下げ、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
