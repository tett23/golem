# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 表の不変条件のもとの脇の段落

## 対象と範囲

この文書は、[脇の段落が渡す表の進み](0352-jobs-runs-advance-dependencies.md) で残した接続のうち、`RunCountsT` の欄 `next` を本体の段落から導く接続を扱う。
`RunCountsT` の欄 `next` は、どの表とどの添字の組についても表の進みを求めるが、本体の段落はその一部でしか表の進みを満たさない。
そこで、ループが運ぶ条件を `Aligned` から表の不変条件に広げ、本体の表の型で図版の実行を組み、欄 `paragraph` と `next` を定理にする。
基準は `61b247c63e3ec3012bbf83e3adbe68fab0656847` と、この文書と同じ変更に含める `JobsRunsNext.lean` である。
Lean 4.7.0 で、公開定理 8 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`Aligned`、`RunAtT`、`RunCountsT`、`Owned` は [表から番号を振る脇の段落](0352-jobs-runs-aligned-dependencies.md) の、`partsK` と `hsize` は [脇の段落が渡す表の進み](0352-jobs-runs-advance-dependencies.md) の定義に従う。

本体の表の進みに条件が要るのは、本体の [parts](https://github.com/tett23/golem/blob/61b247c63e3ec3012bbf83e3adbe68fab0656847/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5576-L5578) は、試しの組版を段落のキーに入れた表（`updated`）を作り、段落の先頭 id をその表（`bUnitFirsts updated`）から読むからである。
表の先頭 id は、所有者が選ぶキーの列のうち、段落より前のキーの行数で決まる。
したがって、次の段落の先頭 id が段落の後のカーソルと合うのは、表のキーの列が実行を始めたときの列と等しく、残る添字の先頭が所有者の選ぶ次のキーであるときである。

## 定理と公理

`JobsRunsNext.lean` は、ループ `paragraphsT` が運ぶ条件を、表 `t`、本文の数 `n`、残る添字の列 `l` についての任意の述語 `A t n l` にする。
`RunInvT` は、`RunCountsT` の欄 `paragraph`、`next`、`stanzaNext` の前提 `first t index = (text c).length` を `A t (text c).length (index :: later)` に、結論の `Aligned` を `A` に置き換えた前提である。
`alignedInv` は `Aligned` を述語にしたもので、`RunCountsT` はこの述語についての `RunInvT` になる（`runCountsT_inv`）。
したがって、`RunCountsT` は `RunInvT` の一例で、`I5_runAtT_inv_steps` は `I5_runAtT_steps` の前提を `A` の選び方の分だけ広げる。

本体の段落は `EngineRun` で表す。
表の型は `Nat → Option α` で、本体の `cuBesides` の段落の値に対応する。
`EngineRun` は所有者と、先頭 id が表のほかに読むもの（種類、単位の数、行数、前の単位、所有者の先頭 id）を固定し、一回の `paragraph` の呼び出しが読むもの（`PartsCall`）は領域、原点、表、添字ごとに変わってよい。
段落の前と後のキーは、所有者が選ぶキーの列を段落のキーで分けたもの（`keysBefore`、`keysAfter`）である。
段落が渡す表（`EngineRun.table`）は、段落を終える試し（`partsK` が返すもの）の組版を段落のキーに入れた表（`adjustBeside`）で、本体の `updated` に対応する。
本体の表の不変条件 `EngineRun.Inv` は、値のあるキーがすべて段落であることと、所有者が選ぶキーの列が残る添字の列で終わることと、残る添字の先頭の先頭 id が本文の数と等しいことである。

公開定理は次の八つで、完全名は次の名前に `JobsRunsNext.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `I5_paragraphsT_inv` | [19 行](../../experiments/pagination-proof/JobsRunsNext.lean#L19) | `I5_paragraphsT_counts` の `Aligned` を任意の `A` に置き換えた前提のもとで、`paragraphsT` は始めのカーソルの本文に続く番号の行を置く。 |
| `runCountsT_inv` | [102 行](../../experiments/pagination-proof/JobsRunsNext.lean#L102) | `RunCountsT` が成り立てば、`alignedInv` について `RunInvT` が成り立つ。 |
| `I5_runAtT_inv_steps` | [115 行](../../experiments/pagination-proof/JobsRunsNext.lean#L115) | `RunInvT` と、図版の id が置いた本文の数と等しいこと（`ha`）と、始めの表、図版の id の次の数、添字の列について `A` が成り立つこと（`h0`）のもとで、`I5_runAtT_steps` と同じ結論が成り立つ。 |
| `keys_split` | [165 行](../../experiments/pagination-proof/JobsRunsNext.lean#L165) | 繰り返しのないキーの列 `before ++ j :: after` を `j` で分けると、前は `before`、後は `after` である。 |
| `engine_inv_owned` | [270 行](../../experiments/pagination-proof/JobsRunsNext.lean#L270) | `EngineRun.Ok` と不変条件のもとで、段落の引数は `Owned` を満たし、段落の後のキーは残る添字で、段落のキーに値があり、段落の先頭 id は本文の数と等しい。 |
| `root_adr0352_i5_engine_paragraph_inv` | [289 行](../../experiments/pagination-proof/JobsRunsNext.lean#L289) | 同じ前提のもとで、本体の段落はカーソルの本文に続く番号の行を置く（`RunInvT` の欄 `paragraph`）。 |
| `root_adr0352_i5_engine_next_inv` | [299 行](../../experiments/pagination-proof/JobsRunsNext.lean#L299) | 同じ前提のもとで、本体の段落が渡す表は、段落の後のカーソルの本文の数と残りの添字について不変条件を保つ（`RunInvT` の欄 `next`）。 |
| `root_adr0352_i5_engine_runAtT_steps` | [366 行](../../experiments/pagination-proof/JobsRunsNext.lean#L366) | 本体の段落で組んだ `RunAtT` について、詩の前提、`compose`、保持、制御の前提と、`ha`、`h0` のもとで、`I5_runAtT_inv_steps` の結論が成り立つ。 |

`EngineRun.Ok` は、所有者が図版であること（`figure`）、前の単位が所有者より前にあること（`earlier`）、後続を保持する処理が行を置かないこと（`hold`）、入れる値の行数が確定済みの行数と組み直した行数の和であること（`size`、前の文書の `hsize`）をまとめた前提である。

`root_adr0352_i5_engine_next_inv` の証明は、段落を終える試しが返す表について三つのことを示す。
一つ目に、`adjustBeside` は値のあるキーを変えないので（`root_adr0352_i5_adjust_preserves_domain`）、値のあるキーはすべて段落のままである。
二つ目に、所有者が選ぶキーの列は変わらず（`root_adr0352_i5_rebreak_preserves_selected_keys`）、`before ++ [index] ++ later` になる。
三つ目に、キーは繰り返さないので（`root_adr0352_i5_beside_keys_unique`）、`keys_split` で次のキーの前後が決まり、`root_adr0352_i5_engine_paragraph_next` から次のキーの先頭 id が段落の後の本文の数と等しくなる。

`#print axioms` の結果では、`keys_split` は `propext` と `Quot.sound` だけに、ほかの七つは標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`JobsRunsNext.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  PC[JobsRunsAligned.I5_paragraphsT_counts の形] --> PI[I5_paragraphsT_inv]
  PI --> RI[I5_runAtT_inv_steps]
  RC[JobsRunsAligned.RunCountsT] --> CI[runCountsT_inv]
  KU[BesideOwnership.root_adr0352_i5_beside_keys_unique] --> EO[engine_inv_owned]
  KS[keys_split] --> EO
  CK[BesideReuse.root_adr0352_i5_candidate_keys_exist] --> EO
  EO --> EP[engine_paragraph_inv]
  PCN[JobsRunsAligned.engine_paragraph_counts] --> EP
  EO --> EN[engine_next_inv]
  KS --> EN
  PK[JobsRunsAdvance.partsK_parts] --> EN
  RB[BesideOwnership.root_adr0352_i5_rebreak_preserves_selected_keys] --> EN
  AD[BesideOwnership.root_adr0352_i5_adjust_preserves_domain] --> EN
  NX[JobsRunsAdvance.root_adr0352_i5_engine_paragraph_next] --> EN
  EP --> ER[engine_runAtT_steps]
  EN --> ER
  RI --> ER
```

## 検証と再現

[JobsRunsNextBoundary.lean](../../experiments/pagination-proof/JobsRunsNextBoundary.lean) は、閉じた比較 11 件（うち対照 2 件）と、`keys_split` の適用 1 件を持ち、手元で 1 秒未満で終わる。
境界の表は [JobsRunsAdvanceBoundary.lean](../../experiments/pagination-proof/JobsRunsAdvanceBoundary.lean) と同じで、図版 1 が 2 行、0 行、5 行の段落 2、3、4 を持ち、その前に 10 個の id がある。
境界は、キーの列の分け方（所有者が選ばないキーを含む）、段落 2 が 7 行を入れる前と後で所有者が選ぶキーが `[2, 3, 4]` のままであること、入れた後に段落 3 と 4 の先頭 id が段落 2 の先頭 id 12 から 7 だけ後の 19 になること、入れた後の表で不変条件が本文の数 19 と残る添字 `[3, 4]` について成り立つことを比べる。
対照の 2 件は、段落 3 の前のキーを空として数えると先頭 id が段落 2 と同じ 12 になることと、入れる前の本文の数 14 では不変条件が成り立たないことを示す。
期待値は、Flow.hs で所有者のキーを選ぶ `besideParagraphs` と、脇の段落の先頭 id を数える `besideFirsts` の数え方から別に書き、`decide` で比べる。
境界は `partsK` と `EngineRun.table` を評価しないので、段落が渡す表の誤りは定理の証明だけが拒否する。

`JobsRunsNext.lean` に入れた八つの変異は、すべて定理の証明で失敗した。
段落が読んだ表をそのまま渡す変異、組版を次のキーに入れる変異、前のキーに段落のキーを含める変異、後のキーに段落のキーを含める変異、先頭 id で前と後のキーを入れ替える変異、不変条件の先頭 id を 1 多くする変異、不変条件から段落の種類を外す変異、ループの欄 `next` の結論で段落の前の本文の数を使う変異である。
このうち、前と後のキーに段落のキーを含める二つ、先頭 id で前と後のキーを入れ替える一つ、不変条件の二つの、合わせて五つの変異は、定理を外して変異した定義に対して動かした境界も拒否した。
表を渡す二つの変異とループの変異は定義の値を境界で比べないので、境界は通った。

本体との一致は、写した二行が Flow.hs にそのまま一度ずつあることを [check-jobs-runs-next-shape.sh](../../experiments/pagination-proof/check-jobs-runs-next-shape.sh) で確かめる。
二行は、組版を段落のキーにだけ入れる `updated` と、段落の先頭 id を `updated` の表から読む `firstId` である。
本体に一時的に入れた四つの変異は、この検査がすべて拒否した。
組版を次のキーに入れる変異、組版でなく元の値を入れる変異、先頭 id を試しの前の表から読む変異、先頭 id に確定済みの行数を足さない変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。
`EngineRun` と Flow.hs の `paragraph` の一致は定理ではなく、`parts` の既存の照合と、この二行と [check-jobs-runs-advance-shape.sh](../../experiments/pagination-proof/check-jobs-runs-advance-shape.sh) の五行の検査で確かめる。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsNext.lean
sh experiments/pagination-proof/check-jobs-runs-next-shape.sh
```

## 証明の穴と残る接続

「定理と公理」の節のとおり、公理の依存に証明の穴は現れなかった。
本体の段落について、`RunInvT` の欄 `paragraph` と `next` は定理になった。
残る前提は次のとおりである。

- 詩の表の進み（欄 `stanzaNext`）と、詩の行の `fallback`、保持 `hold`。
- 実行を始める表で不変条件が成り立つこと（`h0`）と、図版の id（`ha`）を本体の表から導く接続。`h0` は、所有者が選ぶキーの列が実行の添字の列（本体の `besideParagraphs`）と等しいことと、最初の脇の段落の先頭 id が図版の id の次の数であることを含む。
- `EngineRun.Ok` の四つの前提と、表を図版の実行の間で渡す `jobsFrom` の写し。
