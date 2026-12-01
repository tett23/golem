# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 組み直した段落の先頭 id

## 対象と範囲

この文書は、`causalFreeFlow` の `parts` が段落を組み直すたびに振る行の id を対象とし、`I5_parts_lines` の前提 `hb` を解消する。
基準は `eb21e793c47fd781283fdf68a5cccbbc81cf5631` と、この文書と同じ変更に含める `PartsFirstIds.lean` である。
Lean 4.7.0 で、公開一般定理 4 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

`I5_parts_lines` は、`parts` が置く行が段落の `before` 行目からの行で、それぞれ一度ずつ順に並ぶことを導く。
その前提 `hb` は、改行器がどのカーソルで組み直しても、行の id が同じ `base` から始まる連番であることを求める。
本体の `parts` は、組み直した段落を確定済みの行と合わせて表の値に置き換え、[表を作り直し](https://github.com/tett23/golem/blob/eb21e793c47fd781283fdf68a5cccbbc81cf5631/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5576)、作り直した表の先頭 id に確定済みの行数を足して行に id を振る（[5578 行](https://github.com/tett23/golem/blob/eb21e793c47fd781283fdf68a5cccbbc81cf5631/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5578)）。
表の先頭 id は、自由な配置では `numberComposedFlow` の外側の走査と [besideFirsts](https://github.com/tett23/golem/blob/eb21e793c47fd781283fdf68a5cccbbc81cf5631/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5233) の内側の走査で決まる。
`causalFreeFlow` は自由な配置でだけ呼ばれるので、格子の配置の採番は対象外である。
行の id は [numberedLines](https://github.com/tett23/golem/blob/eb21e793c47fd781283fdf68a5cccbbc81cf5631/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4626) が先頭 id からの連番として振る。

## 定理と公理

`PartsFirstIds.lean` は、`numberedLines` の写し `renumber`、二段階の走査の写し `besideFirst`、改行器の写し `engineBreaker` を定める。
`engineBreaker` は、カーソルごとの組版 `compose`、表の値の置き換え `combine`、カーソルごとに変わってよい後続の単位 `afterUnits` を引数に取る。
公開定理は次の四つで、完全名は次の名前に `PartsFirstIds.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `renumber_length` | [16 行](../../experiments/pagination-proof/PartsFirstIds.lean#L16) | 振り直しても行数は変わらない。 |
| `renumber_ids` | [21 行](../../experiments/pagination-proof/PartsFirstIds.lean#L21) | 振り直した行の id は、指定した id からの連番である。 |
| `root_adr0352_i5_engine_breaker_hb` | [61 行](../../experiments/pagination-proof/PartsFirstIds.lean#L61) | 所有する本文のキーの条件のもとで、`engineBreaker` は `hb` を満たし、その `base` は組み直す前の表の先頭 id である。 |
| `root_adr0352_i5_engine_parts_lines` | [84 行](../../experiments/pagination-proof/PartsFirstIds.lean#L84) | 同じ条件と、後続を保持する処理が行を置かないことのもとで、`engineBreaker` を使う `parts` は `hb` を置かずに `I5_parts_lines` の結論を満たす。 |

所有する本文のキーの条件は四つある。
`typed` は値を持つキーが段落であること、`figure` は所有者が図版であること、`earlier` は外側で先行する所有者が現在の所有者より前にあること、`selected` は所有者の選ぶキーの列が現在の段落で前後に分かれることである。
`root_adr0352_i5_engine_breaker_hb` は、これらから [先行する単位の採番量](0352-prior-unit-counts-dependencies.md) の `root_adr0352_i5_two_pass_derived_outer_prefix` を使い、組み直した値を入れた表の先頭 id が元の表と等しいことを導く。
`#print axioms` の結果では、`renumber_ids` は公理に依存せず、二つの主定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  CF[CausalFirstIds] --> BF[BuiltFirstIds.besideFromTwoPass]
  BF --> PU[PriorUnitCounts.two_pass_derived_outer_prefix]
  SC[SelectedCountPrefix] --> PU
  PU --> HB[engine_breaker_hb]
  R[renumber_ids] --> HB
  HB --> PL[engine_parts_lines]
  IP[Physical.I5_parts_lines] --> PL
```

## 検証と再現

[PartsFirstIdsBoundary.lean](../../experiments/pagination-proof/PartsFirstIdsBoundary.lean) は、閉じた境界 26 件と一般定理の適用 1 件を持ち、手元で 1 秒未満で終わる。
境界は、行のない場合を含む三つの長さの振り直しと、二つの図版が四つの段落を持つ表での先頭 id である。
先頭 id の境界は、三つの行数の組と三つの対象の段落について、対象を組み直す前と後で同じ値になることを比べる。
ほかに、対象より前の段落を組み直すと先頭 id が動く対照と、所有者が選ぶキーの列を比べる。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて定理の証明で失敗した。
振り直しで id を進めない変異と、内側の走査に対象の段落の行数を含める変異は、境界だけで比べてもそれぞれ 2 件、17 件が失敗した。
確定済みの行数を先頭 id に足さない変異は、境界が `engineBreaker` を直接評価しないので、定理の証明だけが拒否した。

本体との比較は [PartsFirstIdsFonts.hs](../../experiments/pagination-proof/PartsFirstIdsFonts.hs) で行う。
この比較は、実フォントで二つの図版と五つの所有される段落を持つ原稿を組み、各段落の先頭 id が所有者の先頭 id と先行する段落の行数から決まることを確かめる。
次に、確定済みの行を 0 行から 3 行、組み直した行を 0 行から 9 行に変えた 75 件で、本体の `numberComposedFlow` で表を作り直し、本体の `numberedLines` が振る id を比べる。
75 件すべてで、id は組み直す前の先頭 id に確定済みの行数を足した値からの連番だった。
比較は、Flow.hs の `parts` の三行（表の置き換え、先頭 id、`numberedLines` の呼び出し）がモデルの写しのまま一度ずつあることも確かめる。
本体に一時的に入れた四つの変異は、比較がすべて拒否した。
`besideFirsts` を所有者の先頭 id に 2 を足して始める変異、段落ごとに 1 行多く数える変異、`numberedLines` を次の id から振る変異、`parts` の先頭 id に確定済みの行数を足さない変異である。
最後の変異は、写しの三行の検査が拒否した。
変異は golem-typeset をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/PartsFirstIds.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/PartsFirstIdsFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
`I5_parts_lines` の前提 `hb` は、`engineBreaker` については定理になった。
残る前提は、所有する本文のキーの四つの条件と、後続を保持する処理が行を置かないこと（`hh`）である。
キーの条件の一部は [所有区間](0352-beside-ownership-dependencies.md) と [本文の生成](0352-beside-producer-dependencies.md) の調査で別に導いているが、本体の表からこの定理の前提へつなぐ接続はない。
`engineBreaker` と Flow.hs の改行器の一致は定理ではなく、75 件の比較と写しの三行の検査で確かめる。
`JobsLines` と `I5_stanza_lines` の仮定は、この増分の完了範囲に含めない。
