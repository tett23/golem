# [root ADR 0352](../adr/0352-prove-pagination-in-lean.md) のディスクの控えから読む段落

## 範囲

基準は `d37782cf0` の本体と既存モデルである。
[BesideDisk.lean](../../experiments/pagination-proof/BesideDisk.lean) を Lean 4.7.0（`aarch64-apple-darwin`）で検査した。
この証明のために本体と公開 API は変更していない。
この増分は、[payload cache の帰納](0352-payload-rounds-dependencies.md) の round に、図版の横の段落をディスクの控えから読む経路（[root ADR 0662](../adr/0662-galley-output.md)）を足す。

本体の [`reusedBesideDisk`](../../modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L2018) は、図版の後の単位を、図版、表、行アキや改ページなどの制御（`isGap`）の手前まで集める。
集めた単位の全部に控えがあり、控えが一つ以上あるときだけ、控えの組を返す。
[選ぶ箇所](../../modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L2052) は、前の round の表、ディスクの控え、新しい整形の順に試す。

`diskRun` は集める単位の列、`diskReady` は控えを使う条件、`chooseStored` は三つから選ぶ関数である。
証明では、図版の job の状態に「控えを読む」という真偽値を組にして足す。
この状態で動かした `composePayloads` の出力は、控えを使うときは控えの組の列に、使わないときは元の `composePayloads` の出力に等しい。
そのため、三つから選ぶ round は `PayloadRounds.lean` の round と同じ組の列を作る。
job の所有者と順序も変わらないので、キーの型、キーの重複のなさ、読み戻しの定理は、控えを読む round にもそのまま当てはまる。

## 前提

次の三つは公理ではなく、定理の引数として置いた前提である。

| 名前 | 内容 | 本体との対応 |
| --- | --- | --- |
| `typed` | 控えにあるキーは、現在の単位で段落を指す。 | 控えを保存した round の表の型から `root_adr0352_i5_saved_table_typed` で導く。保存した round と現在の単位の種別が同じことは、控えのキーが単位から作られることに頼る。 |
| `barrier` | 集めるのを止める単位は段落でない。 | [check-side-payload-shape.sh](../../experiments/pagination-proof/check-side-payload-shape.sh) が本体の行と照合する。 |
| `grid` | 自由な配置では、控えに何もない。 | 同じスクリプトが本体の行と照合する。 |

## 定理と公理

手書きの定理は 13 件で、公理宣言と `sorry` は 0 件だった。
全 13 件に `#print axioms` を実行した。
標準の `propext` だけに依存するものが 11 件、どの公理にも依存しないものが 2 件で、`sorryAx`、`Classical.choice`、`Quot.sound` への依存はなかった。
`propext` は命題の同値からの等値（Lean の `Init/Core.lean`）である。
次の名前には、共通の接頭辞 `BesideDisk.` を付ける。

| 名前 | 内容 | 公理 |
| --- | --- | --- |
| `readPairs_length_le` | 表から読めた組の数は、キーの数を超えない。 | なし |
| `readPairs_none` | 空の表からは何も読めない。 | `propext` |
| `full_present` | 読めた組の数がキーの数と等しければ、どのキーも表にある。 | `propext` |
| `ready_full` | `diskReady` が真なら、読めた組の数はキーの数と等しい。 | `propext` |
| `composed_lift` | 控えを読まない状態では、元の `composePayloads` と同じ出力になる。 | `propext` |
| `disk_lift` | 控えを読む状態では、控えの組の列と同じ出力になる。 | `propext` |
| `root_adr0352_i5_stored_choice` | 一つの図版で、三つから選んだ組は、状態を足した `choosePayloads` の組に等しい。 | `propext` |
| `root_adr0352_i5_stored_collection` | 図版の列の全体でも等しい。 | `propext` |
| `lift_member` | 状態を足した job には、所有者の等しい元の job がある。 | `propext` |
| `lift_ordered` | 状態を足しても、job の順序の条件が保たれる。 | `propext` |
| `root_adr0352_i5_stored_round_legal` | 状態を足しても、round の job の合法性が保たれる。 | `propext` |
| `root_adr0352_i5_stored_round_pairs` | 控えを読む round の後の表は、三つから選んだ組の列である。 | `propext` |
| `root_adr0352_i5_saved_table_typed` | 単位の種別が同じなら、保存した表のキーは現在の単位でも段落を指す。 | なし |

次の図の矢印は、証明項の直接の参照を表す。
公理の辺は推移的な依存であり、結論の定理への辺は省いた。

```mermaid
graph TD
  P[propext] -.-> None[readPairs_none]
  P -.-> Full[full_present]
  P -.-> Ready[ready_full]
  P -.-> Composed[composed_lift]
  P -.-> Disk[disk_lift]
  P -.-> Member[lift_member]
  Length[readPairs_length_le] --> Full
  None --> Choice[root_adr0352_i5_stored_choice]
  Full --> Choice
  Ready --> Choice
  Composed --> Choice
  Disk --> Choice
  Choice --> Collection[root_adr0352_i5_stored_collection]
  Collection --> Pairs[root_adr0352_i5_stored_round_pairs]
  Member --> Ordered[lift_ordered]
  Member --> Legal[root_adr0352_i5_stored_round_legal]
  Ordered --> Legal
  Typed[root_adr0352_i5_saved_table_typed]
```

## 境界

[BesideDiskBoundary.lean](../../experiments/pagination-proof/BesideDiskBoundary.lean) は、具体的な単位の列で 9 件の等式を `decide` で検査する。
控えが全部ある図版、一つ欠けた図版、控えのない図版、前の round が先に選ばれる場合、図版の後に単位がない場合を含む。
控えが一つでも欠けた図版は、全部の段落を新しく整形する。

[check.sh](../../experiments/pagination-proof/check.sh) が、この二つのファイルと、本体の行を照合するスクリプトを動かす。

## 残件

控えの値が、いま整形した結果と一致することは証明していない。
この一致は、控えのファイルのキーが整形の入力の全部を表すことに頼る。
控えのファイルの読み書き、Haskell の `Map` の内部、実際の単位の数と `Nat` の範囲との一般的な対応も証明していない。
root [ADR 0352](../adr/0352-prove-pagination-in-lean.md) の全範囲は未完了のままである。
