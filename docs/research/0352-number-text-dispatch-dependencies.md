# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): numberText の分岐の選択と呼び出しの列

## 対象と範囲

この文書は、`numberText` が `unsnoc` で四つの分岐のどれを選ぶかと、その呼び出しを重ねた結果の行の順序を対象とする。
基準は `ab6d22031b1b297c5f80fc7f60efe58b23ff4a95` と、この文書と同じ変更に含める `NumberTextDispatch.lean` である。
Lean 4.7.0 で、公開一般定理 3 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [numberText の行の順序](0352-number-text-order-dependencies.md) は、分岐が選ばれた後の構成だけを証明した。
本体の [Flow/Build.hs の flow'](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1324) は、`uStanza` と、それまでの flow を `unsnoc` で分けた最後の要素から分岐を選ぶ。
`uStanza` が `Just i` で `i > 0` のとき、最後の要素が stanza か、stanza 一つだけを入れた箱であれば、その stanza に verse を加える。
ほかの `Just` は新しい stanza を作り、`Nothing` は通常の七形式の flow を作る。
この増分は、この選択を含めた `flow'` の全体を `NumberTextDispatch.step` として書き写し、選択の条件を仮定せずに行の列を導く。

行の列は、前の増分と同じ既存の射影 `PhysicalPagination.bodyLines` で取り出す。
この射影は行の ID、注、はみ出しの値を持つ `Line` の列を返し、ID だけの比較ではない。
本体のラベル、索引印、見出しの表、箱の情報 `nuBoxes`、次の番号 `nuNext` は、このモデルの対象外である。
任意の `Unit` から `Call` の各値（style の選択、`paraStartAndKeep`、`uBox`）を作る過程の一般的な対応も、この増分では証明しない。

## 定理と公理

公開定理は次の三つで、完全名は次の名前に `NumberTextDispatch.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_dispatch` | [89 行](../../experiments/pagination-proof/NumberTextDispatch.lean#L89) | 任意の呼び出しと任意の先行 flow で、`step` のどの分岐が選ばれても、行の列は旧列の後に新行を加えたものになる。 |
| `root_adr0352_i5_run` | [156 行](../../experiments/pagination-proof/NumberTextDispatch.lean#L156) | 呼び出しと行を持たない制御の任意の列を任意の初期 flow から順に適用すると、行の列は初期の列の後に各呼び出しの新行を呼び出しの順に連結したものになる。 |
| `root_adr0352_i5_stanza_tail` | [172 行](../../experiments/pagination-proof/NumberTextDispatch.lean#L172) | stanza の呼び出しが後ろに keep-with-next を置かなければ、結果の最後の要素は stanza か stanza 一つだけの箱であり、次の `i > 0` の verse はそれに加わる。 |

`root_adr0352_i5_dispatch` は、前の増分の公開定理 `root_adr0352_i5_ordinary`、`root_adr0352_i5_append_stanza`、`root_adr0352_i5_append_boxed_stanza`、`root_adr0352_i5_new_stanza` を各分岐で使う。
既存 stanza に加える二つの分岐では、private の `unsnoc_some` が `unsnoc flow = some (earlier, last)` から `flow = earlier ++ [last]` を導き、前の増分の定理の前提の形に戻す。
`root_adr0352_i5_stanza_tail` は、private の `unsnoc_snoc` で `unsnoc (l ++ [x]) = some (l, x)` を使う。
ほかの private 定理は、flow の連結と行の連結の一致 `body_append`、`before` と `after` が行を持たないことを示す `before_lines` と `after_lines` である。

行を持たない制御 `Control` は、`numberOther` が単位の間に加える `FSpace`、`FBreak`、節の `FSection`、四つの改ページの制御を表す。
`Control.flow` はそれぞれを既存の `Flow` のコンストラクターへ写し、`root_adr0352_i5_run` はその行の列が空であることを定義の展開で確かめる。
表、図版、コードブロック、回り込みなど、`numberOther` のほかの分岐はこの列に含めない。

`#print axioms` の結果は次のとおりである。
公開の三定理は、標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
定義 `step` と `Control.flow` は公理に依存しない。
`propext` は命題の同値から等式を作り、`Classical.choice` は存在から値を選び、`Quot.sound` は商の関係から等式を作る標準公理である。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  O[NumberTextOrder の公開4定理] --> D[root_adr0352_i5_dispatch]
  U[unsnoc_some] --> D
  B[body_append と before_lines と after_lines] --> D
  D --> R[root_adr0352_i5_run]
  B --> R
  S[unsnoc_snoc] --> T[root_adr0352_i5_stanza_tail]
```

## 検証と再現

[NumberTextDispatchBoundary.lean](../../experiments/pagination-proof/NumberTextDispatchBoundary.lean) は、閉じた境界 731 件と一般定理の適用 3 件を持つ。
一つの呼び出しの 224 件は、先行する flow の末尾 7 種類（空、段落、stanza、箱入りの stanza、stanza が二つの箱、段落の箱、stanza の後の keep-with-next）、`uStanza` の 3 状態、形式、箱の有無、制御の有無、行数 0 と 2 を組み合わせる。
二つの事象の 507 件は、13 種類の事象の組を三つの先行 flow から適用する。
各件は `step` または `run` の結果の flow 全体を、本体の `flow'` から別に書いた期待値と `rfl` で比べる。

境界は、行の列を変えない分類の誤りも検出する。
`0 < i` を `0 ≤ i` に変えた変異では、三つの一般定理は通るが、境界の 152 件が失敗した。
ほかの三つの変異は一般定理が拒否した。
既存 stanza の分岐で `earlier` を捨てる変異、箱の中の stanza に新行を加えない変異、`run` を右からの fold に変える変異である。

本体との比較は [NumberTextDispatchFonts.hs](../../experiments/pagination-proof/NumberTextDispatchFonts.hs) で行う。
この比較は、本体の `numberText` を事象の列に沿って直接呼び、得た flow の形と行 ID を、`step` を Haskell へ書き写した `model` の結果と比べる。
次の番号 `nuNext` が呼び出しの行数の和だけ進むことも比べる。
事象は 16 種類の呼び出しと `FSpace` の 17 種類で、長さ 2 と 3 の全列と、stanza の 8 種類の呼び出しの長さ 4 の全列を、四つの先行 flow から適用する。
本体の私的な関数を呼ぶため、[check-built-first-ids.sh](../../experiments/pagination-proof/check-built-first-ids.sh) で export list だけを変えた一時コピーを使う。

横組みと縦組み、grid と free の四つの設定で、それぞれ 37,192 列、計 148,768 列が一致した。
見出しの呼び出しは本体の `paraStartAndKeep` が段落にだけ開始と keep-with-next を返すため、モデルでも `before` と `after` を空にする。
箱の中の stanza に加える分岐の条件 `i > 0` を `i >= 0` に一時的に変えた変異は、空の flow から `Just 0` の箱入りの verse の後に `Just 0` の verse を続ける列で比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。

`check.sh` の全検査は、基準のコミットの上で、そのままでは終了コード 1 で止まった。
一つ目の原因は、[root ADR 0476](../adr/0476-reject-drop-caps-that-cannot-fit-an-empty-column.md) の実装 `ab1053b61` で `PhysicalSettings` に `physicalHardPrefixes` が加わり、三つの比較用の Haskell が古い引数の数のままだったことである。
二つ目の原因は、`de2a519fe` で本文を新しく組む `composeUnit` の呼び出しに行頭の除外の引数が加わり、`check-side-payload-shape.sh` の期待する形と合わなくなっていたことである。
この変更では、三つの Haskell に空の `physicalHardPrefixes` を渡し、期待する形を今の呼び出しに合わせた。
この後、ローカルでビルドしたプロジェクトの plan で動かした `check.sh` の全検査は終了コード 0 で終わった。

```sh
LEAN_PATH=<Physical と NumberTextOrder の olean の場所> \
  lean experiments/pagination-proof/NumberTextDispatch.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    NUMBER_TEXT_DISPATCH_WRITING="$writing" NUMBER_TEXT_DISPATCH_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/NumberTextDispatchFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
三定理は、`flow'` の分岐の選択と呼び出しの列について、行の順序を前提なしに示す。
任意の `Unit` と `Call` の各値の一般的な対応、`numberOther` のほかの分岐と表の採番、配置後の全 `Built` との接続、本体のラベルや索引印の対応は、この増分の完了範囲に含めない。
