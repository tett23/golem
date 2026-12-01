# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 幅の小数の読み取り

## 対象と範囲

この文書は、図版の幅に書いた小数を有理数にする読み取りと、前の増分で未確認とした縦組みの見出しの比較を対象とする。
基準は `585063c3e321623708b3af4e310b7721d8519f12` と、この文書と同じ変更に含める `DecimalWidth.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [長さの換算と回した図版の枠](0352-units-frame-dependencies.md) は、書いた量を有理数として受け取った。
図版の幅では、その有理数を [FigureWidth.hs の parseFigureWidth](../../modules/golem-doc/src/Golem/Doc/FigureWidth.hs#L32) の中の `decimal`（[52 行](../../modules/golem-doc/src/Golem/Doc/FigureWidth.hs#L52)）が作る。
`decimal` は、小数点で分けた整数部と小数部がどちらも空でないときだけ数を作り、整数部と小数部を続けた整数を 10 の小数部の桁数乗で割る。
小数点がなければ、整数部をそのまま数にする。
モデルは数字を自然数の列で表し、数字以外の文字を読み飛ばす `T.span` の部分は、比較で確かめるにとどめる。
style.toml の寸法の読み取りは別の関数であり、この増分の対象外である。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `DecimalWidth.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_value_append` | [35 行](../../experiments/pagination-proof/DecimalWidth.lean#L35) | 数字の列を続けた値は、前の値を後の桁数だけ桁上げして後の値を足した値である。 |
| `root_adr0352_i5_value_leading_zero` | [42 行](../../experiments/pagination-proof/DecimalWidth.lean#L42) | 先頭の 0 は値を変えない。 |
| `root_adr0352_i5_trailing_zero` | [59 行](../../experiments/pagination-proof/DecimalWidth.lean#L59) | 整数部と小数部が空でなければ、小数部の末尾に 0 を足しても、どの単位でも sp にした長さは変わらない。 |
| `root_adr0352_i5_zero_fraction` | [90 行](../../experiments/pagination-proof/DecimalWidth.lean#L90) | 整数に `.0` を付けても、どの単位でも sp にした長さは変わらない。 |
| `root_adr0352_i5_decimal_rejects` | [111 行](../../experiments/pagination-proof/DecimalWidth.lean#L111) | 整数部が空の書き方と、小数点の後が空の書き方は数にならない。 |

末尾の 0 の二定理は、分子と分母に同じ正の数を掛けても Haskell の `round` の値が変わらないという補題を使い、前の増分の `UnitsFrame.toSp` に渡す。
`#print axioms` の結果では、`root_adr0352_i5_decimal_rejects` は公理に依存せず、値の二定理は `propext` と `Quot.sound` に依存し、末尾の 0 の二定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  V[value_append] --> L[value_leading_zero]
  V --> T[trailing_zero]
  V --> Z[zero_fraction]
  S[roundHalfEven_scale] --> T
  S --> Z
  U[UnitsFrame.toSp] --> T
  U --> Z
  D[decimal] --> R[decimal_rejects]
```

## 検証と再現

[DecimalWidthBoundary.lean](../../experiments/pagination-proof/DecimalWidthBoundary.lean) は、閉じた境界 35 件と一般定理の適用 5 件を持ち、手元で 1 秒未満で終わる。
境界は、整数部が空、0、1、先頭に 0 のある 007、250 と、小数部なし、空、0、5、50、125、0001 の組である。
期待値は本体の `decimal` から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
桁上げを 9 倍にする変異、分母の桁数を一つ少なく数える変異、小数点の後が空の書き方を整数として受け付ける変異である。
いずれも証明の段の失敗であり、命題が偽になることの直接の反例ではない。

本体との比較は [DecimalWidthFonts.hs](../../experiments/pagination-proof/DecimalWidthFonts.hs) で行う。
この比較は、8 種類の整数部、9 種類の小数部、9 種類の単位（`pt`、`mm`、`in`、`Q`、`H`、`zw`、`%` と、受け付けない `cm` と空）を組み合わせた 648 の書き方で本体の `parseFigureWidth` を呼び、モデルの結果と比べる。
モデルは、`decimal`、前の増分の `toSp` の写し、0 の幅を幅としない判定からなる。
648 件すべてが一致し、そのうち 378 件が幅として受け付けられた。
小数部の末尾に 0 を足した書き方も、すべて同じ幅になった。
本体の小数の分母を一桁多くするように golem-doc のソースを一時的に変え、golem-doc をソースから読んで比べた変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。

前の増分の [見出しの最少行数と段落スタイルの行送り](0352-heading-lines-dependencies.md) の比較 `HeadingLinesFonts.hs` には、書字方向を選ぶ `HEADING_LINES_WRITING` を加えた。
縦組みでも、free の 108 原稿の 324 見出しと、grid の 36 原稿の 108 見出しが、横組みと同じく一致した。
二つの比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/DecimalWidth.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/DecimalWidthFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、幅に書いた小数が正確な有理数になり、末尾の 0 が sp にした幅を変えないことを示す。
数字以外の文字の読み飛ばし、style.toml の寸法の読み取り、版面の寸法の計算、回した図版の縮小と配置、見出しの本文の組版、脇の段落の選び方と字下げ、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
