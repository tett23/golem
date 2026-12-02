# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 長さの換算と回した図版の枠

## 対象と範囲

この文書は、書いた長さを sp にする `toSp` と、一ページに回した図版の枠 `figurePageFrame` を対象とする。
基準は `4935904ab6ff28c7cb85384a8fc79427ea13a0bb` と、この文書と同じ変更に含める `UnitsFrame.lean` である。
Lean 4.7.0 で、公開一般定理 7 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [回り込まない図版の大きさ](0352-fit-figure-dependencies.md) は、長さの単位の換算を対象外とした。
[Length.hs の toSp](../../modules/golem-length/src/Golem/Length.hs#L48) は、有理数の量に単位ごとの sp の数 `spPer` を掛け、Haskell の `round` で一度だけ丸める。
`spPer` は、1pt が 65536sp、1in が 72pt、1mm が 1in の 25.4 分の 1、1Q と 1H が 0.25mm である（[39 行](../../modules/golem-length/src/Golem/Length.hs#L39)）。
モデルは量を分子と分母の自然数で、`spPer` を約分しない分数（mm は 47185920/254、Q と H は 47185920/1016）で表す。

[Flow/Figures.hs の figurePageFrame](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L121) は、回した図版のための枠を、版面を回したものとして求める。
行に沿う長さは横組みでは版面の高さ、縦組みでは幅で、行に交わる長さはその逆である。
枠の行数は、行に交わる長さから版面の文字の大きさを引いて、負なら 0 にし、行送りで割って切り捨て、1 を足した数である。
モデルは負の場合を自然数の切り捨ての引き算で表し、結果は同じである。
この増分は、回した図版の縮小と配置、版面の寸法そのものを求める計算を含まない。

## 定理と公理

公開定理は次の七つで、完全名は次の名前に `UnitsFrame.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_round_nearest` | [27 行](../../experiments/pagination-proof/UnitsFrame.lean#L27) | 除数が正なら、Haskell の `round` の値と正確な値の差は除数の半分以内である。 |
| `root_adr0352_i5_to_sp_nearest` | [34 行](../../experiments/pagination-proof/UnitsFrame.lean#L34) | 分母が正なら、書いた長さはどの単位でも正確な値に最も近い sp である。 |
| `root_adr0352_i5_to_sp_exact` | [41 行](../../experiments/pagination-proof/UnitsFrame.lean#L41) | 整数の pt と in は丸めずに正確な sp になる。 |
| `root_adr0352_i5_q_is_h` | [50 行](../../experiments/pagination-proof/UnitsFrame.lean#L50) | 同じ量の Q と H は同じ sp になる。 |
| `root_adr0352_i5_mm_is_four_q` | [65 行](../../experiments/pagination-proof/UnitsFrame.lean#L65) | `n/d` mm と `4n/d` Q は同じ sp になる。 |
| `root_adr0352_i5_frame_one` | [76 行](../../experiments/pagination-proof/UnitsFrame.lean#L76) | 回した枠の行数は 1 以上である。 |
| `root_adr0352_i5_frame_fits` | [82 行](../../experiments/pagination-proof/UnitsFrame.lean#L82) | 行送りが正で、版面が一行の文字の大きさを収めるなら、枠の行数は版面に収まり、一行増やすと収まらない。 |

`root_adr0352_i5_round_nearest` は、前の増分の `HeadingBlock.root_adr0352_i5_pitch_nearest` から導く。
`root_adr0352_i5_mm_is_four_q` は、分子と分母に同じ正の数を掛けても `round` の値が変わらないという補題を使う。

`#print axioms` の結果では、`root_adr0352_i5_q_is_h` と `root_adr0352_i5_frame_one` は公理に依存せず、`root_adr0352_i5_to_sp_exact` は `propext` だけに依存し、ほかの四定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  H[HeadingBlock.pitch_nearest] --> R[round_nearest]
  R --> N[to_sp_nearest]
  S[roundHalfEven_scale] --> M[mm_is_four_q]
  E[to_sp_exact]
  Q[q_is_h]
  F[frameLines] --> O[frame_one]
  F --> T[frame_fits]
```

## 検証と再現

[UnitsFrameBoundary.lean](../../experiments/pagination-proof/UnitsFrameBoundary.lean) は、閉じた境界 58 件と一般定理の適用 7 件を持ち、手元で 1 秒未満で終わる。
長さの 40 件は、五つの単位と、0、整数、半分、小数の 8 種類の量の組である。
枠の 18 件は、三つの版面と、版面が一行より薄い、ちょうど一行、行送りの一つ手前、ちょうど一行送り、その間の長さを含む。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
mm の分母を 25 にする変異と Q の分母を 1000 にする変異は `root_adr0352_i5_mm_is_four_q` などの証明が、枠の `+ 1` を外す変異は `root_adr0352_i5_frame_one` と `root_adr0352_i5_frame_fits` の証明が失敗した。
いずれも証明の段の失敗であり、命題が偽になることの直接の反例ではない。

本体との比較は [UnitsFrameFonts.hs](../../experiments/pagination-proof/UnitsFrameFonts.hs) で行う。
この比較は、本体の `toSp` を、五つの単位、10 種類の分母、0〜400 の分子の全組 20,050 件で直接呼び、モデルと比べる。
さらに、3 種類の用紙、横組みと縦組み、3 種類の文字の大きさ、3 種類の行送り、2 種類の字数と行数の 216 の版面を作り、本体の `figurePageFrame` をモデルと比べる。
版面の寸法の誤りで作れない 6 の版面を除いた 210 の版面を比べ、そのすべてで版面が一行の文字の大きさを収めることも確かめる。

すべて一致した。
本体の `figurePageFrame` の `+ 1` を一時的に外した変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/UnitsFrame.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/UnitsFrameFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
七定理は、書いた長さが最も近い sp になり、単位の間の関係が丸めの後も保たれ、回した枠の行数が版面に収まることを示す。
小数の書き方を有理数にする構文解析、版面の寸法の計算、回した図版の縮小と配置、見出しの最少行数、脇の段落の選び方と字下げ、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
