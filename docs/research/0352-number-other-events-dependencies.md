# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): numberOther の分岐と番号の数

## 対象と範囲

この文書は、`numberOther` の分岐のうち、表と回り込む図版を除くものを対象とする。
基準は `57a88500c95256f28cdebbec67bbce2f80f9fb50` と、この文書と同じ変更に含める `NumberOtherEvents.lean` である。
Lean 4.7.0 で、公開一般定理 4 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体の [Flow/Build.hs の numberOther](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1127) は、単位の種類と、組んだ値の表から分岐を選ぶ。
本文の単位は `numberText` へ渡り、コードブロックは [numberCode](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1217) が行を採番する。
回り込まない図版は [numberFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1214) の `placed` が ID を一つ予約し、`FFigure` か、回した図版の `FPageFigure` を加える。
アキ、改ページ、節の開始、四つの改ページの制御、段組みの切り替え、空き行、keep-with-next は、行も ID も持たない flow を一つ加える。
図版の脇の単位、`UHeldNeedLines`、置いた値のない図版、エラーだけを加える図版は、flow と番号の数を変えない。

前の増分の [numberText の分岐の選択と呼び出しの列](0352-number-text-dispatch-dependencies.md) は、本文の呼び出しの行の順序を示した。
ただし、その証明は行の ID の付け方と番号の数 `nuNext` を扱わなかった。
この増分は、番号の数と flow の組 `State` を状態とし、各分岐を `Event.apply` として書き写す。
本文とコードブロックの行は、`number` で番号の数から順に ID を付けた `Line` の列とし、各行の注とはみ出しの値を本体から受け取る値とする。

この増分は、表の [numberTable](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1018) と、脇の段落を組み直す回り込む図版の分岐を含まない。
任意の `Unit` と組んだ値の表から事象を選ぶ過程の一般的な対応も、この増分では証明しない。
本体のラベル、索引印、`nuLines` や `nuFigures` などの表は、このモデルの対象外である。

## 定理と公理

公開定理は次の四つで、完全名は次の名前に `NumberOtherEvents.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_other_event` | [86 行](../../experiments/pagination-proof/NumberOtherEvents.lean#L86) | 任意の事象と状態で、行の列は旧列の後に、その事象が番号の数から採番した行を加えたものになる。 |
| `root_adr0352_i5_other_run` | [98 行](../../experiments/pagination-proof/NumberOtherEvents.lean#L98) | 任意の事象の列で、行の列は旧列の後に、各事象の行を単位の順に連結したもの `emitted` を加えたものになる。 |
| `root_adr0352_i5_other_ids` | [196 行](../../experiments/pagination-proof/NumberOtherEvents.lean#L196) | 旧列の ID が狭義に増え、すべて番号の数より小さければ、任意の事象の列の後も同じ条件が成り立つ。 |
| `root_adr0352_i5_other_next` | [217 行](../../experiments/pagination-proof/NumberOtherEvents.lean#L217) | 番号の数は、各事象の大きさ（本文とコードブロックの行数、置く図版の 1、ほかの 0）の和だけ進む。 |

`root_adr0352_i5_other_ids` の条件から、どの二つの行も同じ ID を持たず、flow の中の行の順序と ID の順序が一致する。
空の flow はこの条件を満たすので、本体と同じく空の状態から始めた任意の列で、この性質が成り立つ。
本文の事象は前の増分の `root_adr0352_i5_dispatch` を使い、`unsnoc` によるどの分岐でも同じ結論を得る。
狭義に増える列は `Inc` で表し、private の `inc_append` が、境界より小さい列と境界以上から増える列の連結に `Inc` を渡す。

`#print axioms` の結果は次のとおりである。
公開の四定理は、標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
定義 `Event.apply` も同じ三公理に依存した。
`propext` は命題の同値から等式を作り、`Classical.choice` は存在から値を選び、`Quot.sound` は商の関係から等式を作る標準公理である。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  D[NumberTextDispatch.root_adr0352_i5_dispatch] --> E[root_adr0352_i5_other_event]
  E --> R[root_adr0352_i5_other_run]
  R --> I[root_adr0352_i5_other_ids]
  N[number_ids と event_ids と emitted_ids] --> I
  A[inc_append] --> I
  S[Event.size] --> X[root_adr0352_i5_other_next]
```

## 検証と再現

[NumberOtherEventsBoundary.lean](../../experiments/pagination-proof/NumberOtherEventsBoundary.lean) は、閉じた境界 675 件と一般定理の適用 4 件を持つ。
閉じた境界は、15 種類の事象の二つ組を三つの状態から適用し、結果の番号の数と flow 全体を `rfl` で比べる。
事象は、何もしない単位、五種類の本文の呼び出し、行数 0、1、3 のコードブロック、二種類の図版、四種類の行を持たない flow である。
状態は、空、ID 4 の段落と番号の数 5、ID 5 の stanza と番号の数 6 である。
期待値は、本体の `numberOther`、`numberCode`、`numberFigure`、`numberText` から別に書いた。

Lean のモデルに入れた四つの変異は、一般定理が拒否した。
コードブロックの行を番号の数の次から採番する変異、置く図版が番号の数を進めない変異、コードブロックを flow の前に置く変異、本文が番号の数を行数より 1 少なく進める変異である。

本体との比較は [NumberOtherEventsFonts.hs](../../experiments/pagination-proof/NumberOtherEventsFonts.hs) で行う。
この比較は、本体の `numberOther` を単位の列に沿って直接呼び、得た flow の形と ID、番号の数を、`Event.apply` を Haskell へ書き写した `model` の結果と比べる。
flow の行の ID が狭義に増え、番号の数より小さいことも確かめる。
事象は、組んだ原稿の段落（`uStanza` の 3 状態と箱の有無の 6 種類）、3 行のコードブロック、回らない図版、`UHeldNeedLines`、10 種類の行を持たない単位の 19 種類である。
行を持たない単位は、原稿の段落の `uKind` だけを変え、どの表にもない番号で呼ぶ。
長さ 1〜3 の全列 7,239 個を、空の状態と stanza の状態から適用する。
本体の私的な関数を呼ぶため、[check-built-first-ids.sh](../../experiments/pagination-proof/check-built-first-ids.sh) で export list だけを変えた一時コピーを使う。

横組みと縦組み、grid と free の四つの設定で、それぞれ 14,478 列、計 57,912 列が一致した。
原稿の図版は回らないため、`FPageFigure` の分岐は Lean の境界だけで確かめ、本体との比較には含まれない。
段組みを切り替える `UColumns (Just ...)` も、本体との比較には含まれない。
`placed` が番号の数を進めないように本体のソースを一時的に変えた変異は、空の状態から図版を一つ置く列で比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。

新しい比較と、前の増分の `NumberTextDispatchFonts.hs` は、`-Wall` で型検査して警告が 0 件だった。
前の増分の比較には、不要な import と文字列の型の既定化の警告が 2 件あり、この変更で直した。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<Physical、NumberTextOrder、NumberTextDispatch の olean の場所> \
  lean experiments/pagination-proof/NumberOtherEvents.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    NUMBER_OTHER_WRITING="$writing" NUMBER_OTHER_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/NumberOtherEventsFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
四定理は、書き写した分岐の任意の列について、行の順序、ID の一意性と順序、番号の数を前提なしに示す。
表の採番、回り込む図版と脇の段落、任意の `Unit` から事象を選ぶ過程、配置後の全 `Built` との接続、本体のラベルや索引印の対応は、この増分の完了範囲に含めない。
