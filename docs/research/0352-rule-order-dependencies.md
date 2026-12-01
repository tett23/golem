# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 見出しの罫線と罫線を判定する順序

## 対象と範囲

この文書は、段落と見出しの罫線を判定する順序と、最初の問題だけを G07001 にする報告を対象とする。
見出しの罫線を本体と比べることも含め、前の増分の [段落の罫線の検査](0352-rule-check-dependencies.md) で未確認とした範囲を扱う。
基準は `eb21e793c47fd781283fdf68a5cccbbc81cf5631` と、この文書と同じ変更に含める `RuleOrder.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[LayoutSpec.hs の ruleChecks](https://github.com/tett23/golem/blob/eb21e793c47fd781283fdf68a5cccbbc81cf5631/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L249) が罫線を次の順に並べる。
段落スタイルの rule-before が名前の順に先頭に来て、段落スタイルの rule-after が名前の順にそれに続き、見出しの罫線は階層の順に末尾に並ぶ。
同じ階層の見出しでは、rule-before を rule-after より先にする。
[pageGeometry](https://github.com/tett23/golem/blob/eb21e793c47fd781283fdf68a5cccbbc81cf5631/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L219) は、問題のある罫線のうち最初の一本だけを G07001 にする。
罫線ごとの判定は前の増分の `RuleCheck.check` で、行の方向の字下げと長さは罫線を持つスタイルの文字の大きさで、内側のアキは本文の文字の大きさで sp にする。
モデルは判定の結果を `Option` の列として受け取り、順序と最初の問題の取り出しだけを書く。
文字の大きさの使い分けは、比較で確かめる。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `RuleOrder.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_first_append` | [24 行](../../experiments/pagination-proof/RuleOrder.lean#L24) | 二つの列を続けた列の最初の問題は、前の列に問題があればその最初の問題で、なければ後の列の最初の問題である。 |
| `root_adr0352_i5_first_none` | [36 行](../../experiments/pagination-proof/RuleOrder.lean#L36) | 何も報告されないことは、どの罫線も判定を通ることと同値である。 |
| `root_adr0352_i5_first_mem` | [46 行](../../experiments/pagination-proof/RuleOrder.lean#L46) | 報告される問題は、いずれかの罫線の問題である。 |
| `root_adr0352_i5_order_paragraphs_first` | [60 行](../../experiments/pagination-proof/RuleOrder.lean#L60) | 段落スタイルの rule-before に問題があればその最初の問題が報告され、rule-before がすべて通り rule-after に問題があれば、その最初の問題が報告される。 |
| `root_adr0352_i5_order_heading` | [81 行](../../experiments/pagination-proof/RuleOrder.lean#L81) | 見出しの罫線では、ある階層の rule-before の問題がその rule-after とより後の階層より先に報告され、rule-before が通れば rule-after の問題が報告される。 |

`#print axioms` の結果では、`root_adr0352_i5_first_append`、`root_adr0352_i5_order_paragraphs_first`、`root_adr0352_i5_order_heading` は公理に依存しない。
`root_adr0352_i5_first_none` は `propext` と `Quot.sound` に、`root_adr0352_i5_first_mem` は `propext` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  F[firstProblem] --> A[first_append]
  F --> N[first_none]
  F --> M[first_mem]
  O[ordered] --> P[order_paragraphs_first]
  A --> P
  O --> H[order_heading]
  C[RuleCheck.check] -. 比較 .-> O
```

## 検証と再現

[RuleOrderBoundary.lean](../../experiments/pagination-proof/RuleOrderBoundary.lean) は、閉じた境界 84 件と一般定理の適用 2 件を持ち、手元で 1 秒未満で終わる。
境界は、段落スタイルの rule-before と rule-after、見出しの階層の罫線に問題がない場合とある場合を、空の列を含めて組み合わせる。
期待値は本体の順序から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて定理の証明で失敗した。
段落スタイルの rule-after を rule-before より先に並べる変異、同じ階層の見出しの rule-after を先に並べる変異、見出しの罫線を段落スタイルより先に並べる変異であり、境界だけで比べてもそれぞれ 14 件、4 件、40 件が失敗した。

本体との比較は [RuleOrderFonts.hs](../../experiments/pagination-proof/RuleOrderFonts.hs) で行う。
この比較は、横組みと縦組み、三つの綴じ方と位置の決め方、一段と二段の版面に、文字の大きさ 8pt の段落スタイルの rule-after、14pt の見出し 1 の rule-before と rule-after、見出し 2 の rule-before を組み合わせた 12348 の style.toml を作る。
罫線の指定は、なし、false、段の中、仕上がりの線を超える字下げ、段間の半分を超える字下げ、文字の大きさで判定が分かれる字下げ、段から出る大きなアキである。
罫線を除いた style.toml の版面を本体で求めてモデルに渡し、罫線を加えた style.toml の本体の最初の G07001 の文言、または G07001 がないことと比べる。
12348 件すべてが一致し、2816 件が判定を通り、段落スタイルの罫線が 3528 件、見出し 1 の罫線が 4596 件、見出し 2 の罫線が 1408 件で最初に報告された。
本体の golem-layout-spec に一時的に入れた四つの変異は、比較がすべて拒否した。
罫線を逆の順に判定する変異、見出しの罫線を本文の文字の大きさで判定する変異、同じ階層の見出しの rule-after を先に判定する変異、内側のアキを罫線のスタイルの文字の大きさで求める変異である。
最後の変異は、アキを 1zw にした比較では拒否されず、アキを 7zw にして余白の境目を越える場合を加えて拒否された。
変異は golem-layout-spec をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/RuleOrder.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/RuleOrderFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、G07001 が段落スタイルの rule-before、rule-after、見出しの順で最初の問題だけを報告することを示す。
回した図版を置くページの選び方と、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
