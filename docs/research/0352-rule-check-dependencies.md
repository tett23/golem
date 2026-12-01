# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 段落の罫線の検査

## 対象と範囲

この文書は、段落と見出しの罫線が仕上がりの線か段間の半分を超えるときに G07001 にする検査のうち、罫線ごとの判定を対象とする。
基準は `716f9835c32a40183a4b233835e2b6f723f99a9d` と、この文書と同じ変更に含める `RuleCheck.lean` である。
Lean 4.7.0 で、公開一般定理 4 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[LayoutSpec.hs の ruleChecks](https://github.com/tett23/golem/blob/716f9835c32a40183a4b233835e2b6f723f99a9d/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L249) が、段落スタイルの rule-before、rule-after、見出しの罫線を順に判定し、最初の問題を G07001 にする（[219 行](https://github.com/tett23/golem/blob/716f9835c32a40183a4b233835e2b6f723f99a9d/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L219)）。
罫線は、段の始めから start-indent の位置で始まり、length がなければ段の終わりから end-indent の位置で終わる。
行の方向では、段の始めより前に出る長さが始めの余白を、段の終わりより後に出る長さが終わりの余白を超えれば、仕上がりの線を超える。
行の並びの方向では、keep-in-column が false の罫線の内側のアキと太さの和が、その側の余白を超えれば、仕上がりの線を超える。
そうでなく段組みの版面なら、段から出る長さの大きいほうの 2 倍が段間を超えれば、段間の半分を超える（[285 行](https://github.com/tett23/golem/blob/716f9835c32a40183a4b233835e2b6f723f99a9d/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L285)）。
余白は奇数と偶数のページの狭いほうで、横組みでは左右と天地、縦組みでは天地と右左を、行の方向と行の並びの方向に当てる。
モデルは罫線一本の判定を、寸法を sp にした後の整数で書き、余白、行長、段間を引数として受け取る。
罫線を判定する順序と、文言の組み立ては、比較で確かめるにとどめる。

## 定理と公理

公開定理は次の四つで、完全名は次の名前に `RuleCheck.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_rule_inside` | [35 行](../../experiments/pagination-proof/RuleCheck.lean#L35) | 余白と段間が 0 以上で、罫線が段の中にあり、段に留まるか行の並びの方向の場所が余白に収まれば、罫線は判定を通る。 |
| `root_adr0352_i5_rule_trim` | [50 行](../../experiments/pagination-proof/RuleCheck.lean#L50) | 余白が 0 以上なら、仕上がりの線を超えることは、始めの余白より前から始まるか、終わりの余白より後で終わるか、段から出られる罫線が行の並びの方向の余白より多く場所を取ることと同値である。 |
| `root_adr0352_i5_rule_half_gap` | [74 行](../../experiments/pagination-proof/RuleCheck.lean#L74) | 段組みで判定を通った罫線は、段の始めと終わりのどちらからも段間の半分を超えて出ない。 |
| `root_adr0352_i5_rule_default_length` | [89 行](../../experiments/pagination-proof/RuleCheck.lean#L89) | length のない罫線は段の終わりから end-indent の位置で終わり、段から出るのは end-indent が負のときだけで、その長さは end-indent の絶対値である。 |

`#print axioms` の結果では、四定理はいずれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  C[check] --> I[rule_inside]
  C --> T[rule_trim]
  C --> H[rule_half_gap]
  L[lengthOf] --> D[rule_default_length]
  O[outStart / outEnd] --> I
  O --> T
  O --> H
  O --> D
```

## 検証と再現

[RuleCheckBoundary.lean](../../experiments/pagination-proof/RuleCheckBoundary.lean) は、閉じた境界 147 件と一般定理の適用 2 件を持ち、手元で 1 秒未満で終わる。
境界の 132 件は、段組みの有無、keep-in-column の有無、段の中、余白にちょうど収まる位置、一つ超える位置、段間の半分にちょうど収まる位置と一つ超える位置、行の並びの方向の場所の三通りを組み合わせる。
残りの 15 件は、length と end-indent の有無と符号で罫線の長さを比べる。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた四つの変異は、すべて定理の証明で失敗した。
始めの余白にちょうど収まる罫線を拒む変異、段間の半分ではなく段間全体と比べる変異、段に留まる罫線にも行の並びの方向の余白を求める変異、length のない罫線の長さから end-indent を引かない変異であり、境界だけで比べてもそれぞれ 10 件、10 件、18 件、6 件が失敗した。

本体との比較は [RuleCheckFonts.hs](../../experiments/pagination-proof/RuleCheckFonts.hs) で行う。
この比較は、横組みと縦組み、三つの綴じ方と位置の決め方、一段と二段の版面に、720 種類の罫線の指定と、二つ目の段落スタイルの罫線の有無を組み合わせた 17280 の style.toml を作る。
罫線の指定は、rule-before と rule-after、五つの start-indent、六つの length と end-indent の組、keep-in-column の有無、三つのアキ、二つの太さの組み合わせである。
罫線を除いた style.toml の版面を本体で求めてモデルに渡し、罫線を加えた style.toml の本体の最初の G07001 の文言、または G07001 がないことと比べる。
17280 件すべてが一致し、6816 件が判定を通り、7920 件が仕上がりの線を超え、2544 件が段間の半分を超えた。
本体の golem-layout-spec に一時的に入れた四つの変異は、比較がすべて拒否した。
縦組みの始めと終わりの余白を入れ替える変異、length のない罫線の長さから end-indent を引かない変異、内側のアキを外側から取る変異、段間の半分ではなく段間全体と比べる変異である。
変異は golem-layout-spec をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/RuleCheck.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/RuleCheckFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
四定理は、罫線一本の判定が、余白と段間の半分に対する出入りだけで決まることを示す。
見出しの罫線は同じ `check` を通るが、比較の style.toml は段落スタイルの罫線だけを書いており、見出しの罫線を本体と比べることは未確認である。
罫線を判定する順序、回した図版を置くページの選び方、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
