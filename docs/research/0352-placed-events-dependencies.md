# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 表を含む事象の列と置く順の ID

## 対象と範囲

この文書は、`numberUnit` が単位ごとに呼ぶ `numberOther` の分岐と `numberTable` を、一つの事象の列として扱う。
基準は `c984b408f50c3ecc091a275982e4e756f64c1fbc` と、この文書と同じ変更に含める `PlacedEvents.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の二つの増分は、別々の射影で ID の順序を示した。
[numberOther の分岐と番号の数](0352-number-other-events-dependencies.md) は行の射影 `bodyLines` を使い、[表の採番](0352-number-table-dependencies.md) は置く順の射影 `sourceText` を使った。
`bodyLines` は上のキャプションを表の最後に並べるため、表を含む列には使えない。
そこで、この増分は全事象を `sourceText` の一つの射影で扱う。

`sourceText` は、見出し、注の表題、罫線の付いた見出しについて、最初の行の ID だけを置く。
この増分の時点では、行のない見出しに `headId []` の ID 0 を置いたので、行のない見出しを先行する行の後に置くと、置く順の ID は増え続けなかった。
この増分は、見出しの呼び出しに行があることを、列の定理の前提 `Event.WellFormed` とした。
後に、写しの見出しの ID を本体の `flowSlotIds` と同じ `take 1`（`headText`）に直したので、今の写しでは行のない見出しは ID を置かない。
前提 `Event.WellFormed` の見出しの条件は、定理の述べ方としてそのまま残る。
`numberOther` が加える行を持たない flow については、`sourceText` にも ID を置かないことを同じ前提に含める。
行のない見出しが本体の原稿で起きるかは未確認である。

本来の候補だった回り込む図版と脇の段落は、この増分に含めない。
本体の [numberFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1158) は、脇の段落を図版の ID の次から採番し直し、除外の行数で `FWrapped` と `FContinued` に分ける。
脇の段落の選び方、除外の行数、自由な配置での行の判定を一つの PR で書き写して証明する見通しが立たなかったため、表を事象の列へ入れる作業を先にした。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `PlacedEvents.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_placed_text` | [104 行](../../experiments/pagination-proof/PlacedEvents.lean#L104) | `numberText` のどの分岐でも、`sourceText` は旧列の後に、行の ID か見出しの最初の行の ID を加えたものになる。 |
| `root_adr0352_i5_placed_event` | [136 行](../../experiments/pagination-proof/PlacedEvents.lean#L136) | 表と `numberOther` の分岐の任意の事象で、`sourceText` は旧列の後に、その事象が置く ID `Event.placed` を加えたものになる。 |
| `root_adr0352_i5_placed_fresh` | [211 行](../../experiments/pagination-proof/PlacedEvents.lean#L211) | 前提を満たす事象が置く ID は、番号の数から狭義に増え、事象の後の番号の数より小さい。 |
| `root_adr0352_i5_placed_run` | [259 行](../../experiments/pagination-proof/PlacedEvents.lean#L259) | 前提を満たす事象の任意の列で、置く順の ID が狭義に増え番号の数より小さいという条件が保たれる。 |
| `root_adr0352_i5_placed_empty_heading` | [280 行](../../experiments/pagination-proof/PlacedEvents.lean#L280) | ID 3 の段落の後に行のない見出しを置いても、置く順の ID は段落の 3 だけである（直す前は、増え続けないことを示す反例だった）。 |

`root_adr0352_i5_placed_event` の表の場合は、前の増分の `root_adr0352_i5_table_text` を使う。
`root_adr0352_i5_placed_run` の条件から、置く ID はどの二つも重ならず、置く順と ID の順が一致する。
最後の定理は、直す前は前提の見出しの条件が外せないことを示す反例だったが、今は行のない見出しが ID を置かないことを示す。

`#print axioms` の結果では、公開の五定理はいずれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`propext` は命題の同値から等式を作り、`Classical.choice` は存在から値を選び、`Quot.sound` は商の関係から等式を作る標準公理である。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  D[NumberTextDispatch.step] --> P[root_adr0352_i5_placed_text]
  P --> E[root_adr0352_i5_placed_event]
  T[NumberTable.root_adr0352_i5_table_text] --> E
  E --> R[root_adr0352_i5_placed_run]
  F[root_adr0352_i5_placed_fresh] --> R
  W[Event.WellFormed] --> F
```

## 検証と再現

[PlacedEventsBoundary.lean](../../experiments/pagination-proof/PlacedEventsBoundary.lean) は、閉じた境界 338 件と一般定理の適用 4 件を持つ。
閉じた境界は、13 種類の事象の二つ組を、空の状態と ID 5 の stanza の状態から適用し、置く順の ID と番号の数を `rfl` で比べる。
事象は、何もしない単位、段落、見出し、罫線の付いた箱入りの見出し、stanza の二つの呼び出し、コードブロック、図版、アキ、四種類の表である。
期待値は本体の `numberUnit` と `tableText` から別に書き、生成の際に期待値の ID が増え、番号の数より小さいことも確かめた。
この境界の検査には、手元で 277 秒かかった。

Lean のモデルに入れた四つの変異は、すべて検査で失敗した。
見出しにも全行の ID を置かせる変異と、注の表題を見出しとして扱わない変異は、`root_adr0352_i5_placed_text` を拒否させた。
表の置く ID を一つずらす変異は、`root_adr0352_i5_placed_event` を拒否させた。
見出しの行の前提を外す変異は、`root_adr0352_i5_placed_fresh` の証明が型の段で失敗した。
この失敗は証明の書き方による失敗である。
直す前は、前提が要ることの意味上の根拠が `root_adr0352_i5_placed_empty_heading` だったが、直した後はこの根拠がない。

本体との比較は [PlacedEventsFonts.hs](../../experiments/pagination-proof/PlacedEventsFonts.hs) で行う。
この比較は、原稿の見出し、段落、コードブロック、回らない図版、キャプション付きの表の 5 単位について、長さ 1〜3 の全列 155 個を本体の `numberUnit` に渡す。
得た flow を Haskell へ書き写した `sourceText` で射影し、`Event.placed` と番号の数を書き写した `model` の結果と比べる。
置く順の ID が狭義に増え、番号の数より小さいことも確かめる。
表の行の高さとキャプションの行数は、本体が加えた表から読む。
空の状態と ID 4 の段落の状態から適用し、設定ごとに 310 列を比べる。
本体の私的な関数を呼ぶため、[check-built-first-ids.sh](../../experiments/pagination-proof/check-built-first-ids.sh) で export list だけを変えた一時コピーを使う。

横組みと縦組み、grid と free、キャプションの上と下の八つの設定で、それぞれ 310 列、計 2,480 列が一致した。
表の後の番号の数を一つ少なくするように本体のソースを一時的に変えた変異は、空の状態から表を一つ置く列で比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<Physical から NumberTable までの olean の場所> \
  lean experiments/pagination-proof/PlacedEvents.lean
for caption in above below; do
  for writing in horizontal vertical; do
    for alignment in free grid; do
      PLACED_EVENTS_CAPTION="$caption" PLACED_EVENTS_WRITING="$writing" \
        PLACED_EVENTS_ALIGNMENT="$alignment" \
        RUNGHC=<プロジェクトのパッケージを読む runghc> \
        sh experiments/pagination-proof/check-built-first-ids.sh \
          experiments/pagination-proof/PlacedEventsFonts.hs
    done
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、表と `numberOther` の分岐を混ぜた任意の列について、見出しに行がある限り、置く順の ID の一意性と順序を示す。
行のない見出しが本体で起きるか、回り込む図版と脇の段落、組めない表の分岐、任意の `Unit` から事象を選ぶ過程、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
