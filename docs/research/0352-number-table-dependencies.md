# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 表の採番

## 対象と範囲

この文書は、一つの段に収まる表を `numberTable` が採番する規則を対象とする。
基準は `202e7af3d90e73b88d140315b9a80064e6d73e3e` と、この文書と同じ変更に含める `NumberTable.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体の [Flow/Build.hs の numberTable](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1018) は、キャプションの側で ID の付け方を変える。
キャプションが上なら、キャプションの行が番号の数から ID を取り、見出しの行と本体の行がその後に続く。
キャプションが下なら、見出しの行と本体の行が番号の数から ID を取り、キャプションの行が最後の行の後に続く。
本体の各行は、前の行の最後の ID の次から、その行の高さの分だけ ID を取る。
表の前のアキは、直前が見出し、罫線の付いた見出し、表の後のアキのときに 0 で、ほかは 1 行である。
表の後には、1 行のアキ `FSpace` が続く。

前の増分の [numberOther の分岐と番号の数](0352-number-other-events-dependencies.md) は、行の射影 `bodyLines` で ID の順序を示した。
しかし、`bodyLines` は表の行を見出し、本体、キャプションの順に並べ、上のキャプションの ID が先に来る順序と合わない。
この増分は、置く順の ID の射影として既存の `PhysicalPagination.sourceText` を使う。
`sourceText` は表について `tableText` を使い、キャプションが上ならキャプション、見出し、本体の順に ID を並べる。

この増分のモデル `NumberTable.apply` は、見出しの行、各行、キャプションの各行の注とはみ出しの値を受け取る。
行の高さとキャプションの行数は、本体の `gridLines` と `ccSpan` が組んだ表から求める値であり、モデルは入力の長さとして受け取る。
組めない表のエラーの分岐（G07108、G07041、G07042、G07114、G07115、G07116）は、flow と番号の数を変えないため、この増分の対象外とする。
`nuLines`、`nuTableLines`、`nuTables`、`nuTableCaptions` の表と、表のラベルや索引印も対象外である。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `NumberTable.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_table_text` | [75 行](../../experiments/pagination-proof/NumberTable.lean#L75) | 任意の表と状態で、`sourceText` は旧列の後に、番号の数から新しい番号の数の手前までの連続した ID を加えたものになる。キャプションの側を問わない。 |
| `root_adr0352_i5_table_next` | [92 行](../../experiments/pagination-proof/NumberTable.lean#L92) | 番号の数は、キャプションの行数と、見出しと本体の行数の和だけ進む。 |
| `root_adr0352_i5_table_payload` | [97 行](../../experiments/pagination-proof/NumberTable.lean#L97) | ID を除けば、採番した行は受け取った注とはみ出しの値を順に持つ。 |
| `root_adr0352_i5_table_after_table` | [104 行](../../experiments/pagination-proof/NumberTable.lean#L104) | 表の直後に置く表は、前のアキを取らない。 |
| `root_adr0352_i5_table_ids` | [147 行](../../experiments/pagination-proof/NumberTable.lean#L147) | `sourceText` の ID が狭義に増え、すべて番号の数より小さければ、表の後も同じ条件が成り立つ。 |

`root_adr0352_i5_table_text` の証明は、既存の `PhysicalPagination.ids` と `ids_append` を使い、三つの部分の連続した ID を一つの区間へつなぐ。
狭義に増える列の述語は、前の増分の `NumberOtherEvents.Inc` を使う。

`#print axioms` の結果は次のとおりである。
`root_adr0352_i5_table_text` と `root_adr0352_i5_table_ids` は、標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`root_adr0352_i5_table_payload` と `root_adr0352_i5_table_after_table` は `propext` だけに依存する。
`root_adr0352_i5_table_next` と定義 `apply` は公理に依存しない。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  I[PhysicalPagination.ids_append] --> T[root_adr0352_i5_table_text]
  R[number_ids と rows_ids] --> T
  T --> D[root_adr0352_i5_table_ids]
  N[NumberOtherEvents.Inc] --> D
  S[spaceBefore] --> A[root_adr0352_i5_table_after_table]
```

## 検証と再現

[NumberTableBoundary.lean](../../experiments/pagination-proof/NumberTableBoundary.lean) は、閉じた境界 378 件と一般定理の適用 5 件を持つ。
閉じた境界は、見出しの行数 0〜2、本体の行の高さの列（空、[1]、[2, 1]）、キャプションの行数 0〜2、キャプションの側の 54 通りの表を、7 種類の直前の flow で置く。
直前の flow は、空、見出し、罫線の付いた見出し、罫線の付いた段落、表と後のアキ、アキだけ、段落である。
各件は結果の番号の数と flow 全体を `rfl` で比べ、期待値は本体の `numberTable` から別に書いた。
生成の際に、期待値の置く順の ID が番号の数からの連続した区間であることも確かめた。

Lean のモデルに入れた四つの変異は、すべて検査で失敗した。
下のキャプションの開始を一つずらす変異と、上のキャプションの後に見出しの行を始めない変異は、`root_adr0352_i5_table_text` の証明が書き換えに失敗した。
キャプションの行数を番号の数に足さない変異は、同じ定理の `omega` が反例を示した。
表の後のアキの分岐を消す変異は、`root_adr0352_i5_table_after_table` が拒否した。

本体との比較は [NumberTableFonts.hs](../../experiments/pagination-proof/NumberTableFonts.hs) で行う。
この比較は、原稿の三つの表を長さ 1〜3 の全列 39 個で本体の `numberTable` に渡し、得た表の ID、前のアキの有無、キャプションの側、後のアキ、番号の数を、`apply` を Haskell へ書き写した `model` の結果と比べる。
置く順の ID が狭義に増え、番号の数より小さいことも確かめる。
直前の flow は、空、本体が組んだ見出し、段落、見出しと段落の 4 種類である。
原稿は、2 行以上の高さの行を持つ表、2 行以上のキャプションを持つ表、キャプションのない表を含み、比較の前にこれを確かめる。
モデルへ渡す行の高さとキャプションの行数は、本体が加えた表から読む。
キャプションの上と下の二つの style で、それぞれ 156 列、計 312 列を比べる。
本体の私的な関数を呼ぶため、[check-built-first-ids.sh](../../experiments/pagination-proof/check-built-first-ids.sh) で export list だけを変えた一時コピーを使う。

横組みと縦組み、grid と free の四つの設定で、それぞれ 312 列、計 1,248 列が一致した。
下のキャプションの ID を一つ後ろへずらすように本体のソースを一時的に変えた変異は、空の状態からキャプションが 1 行の表を一つ置く列で比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<Physical から NumberOtherEvents までの olean の場所> \
  lean experiments/pagination-proof/NumberTable.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    NUMBER_TABLE_WRITING="$writing" NUMBER_TABLE_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/NumberTableFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、組める表の採番について、置く順の ID の連続、番号の数、行の値の順序、表の間のアキを前提なしに示す。
行の高さとキャプションの行数の計算、組めない表のエラーの分岐、前の増分の事象の列への表の追加、回り込む図版と脇の段落、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
