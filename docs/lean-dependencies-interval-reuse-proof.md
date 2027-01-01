# 前の周の区間を使う証明の Lean の依存関係

この文書は、改ページの探索の区間を前の周から使う条件の証明（[root ADR 0893](adr/0893-take-later-intervals-from-the-round-before.md)）の、公理、定理と依存関係をまとめる。

- 調べたコミット: `cf50fb2ac546582cf233493347052e39fab25ede`
- Lean のバージョン: 4.7.0
- 範囲: `experiments/interval-reuse-proof/` の `modules.txt` の五つのモジュール。定理は 198 個である
- 更新した日付: 2027-01-01

定義と Haskell の関数の対応、仮定を採る理由、保証の範囲は、[`design.md`](../experiments/interval-reuse-proof/design.md) に書く。
この文書は、証明から取り出した依存関係だけを書く。

次の表で、d は、ページごとに選んだ、早く閉じる行の数である。
区間の結果が等しいとは、ページごとの d が同じで、区間の後の状態が [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の条件で等しいことである（`SolvedSame`）。

## 公理の一覧

この範囲は、独自の公理を宣言しない。
198 個の定理が依存する公理は、次の表の Lean の標準の公理だけである。
このうち 49 個は、どの公理にも依存しない。

| 公理 | 概要 | なぜ必要か | 由来 | 依存する定理の数 |
| --- | --- | --- | --- | --- |
| `propext` | 同値な命題は等しい。 | `simp` と `rw` による命題の書き換えと、`omega` から入る。 | Lean の組み込み | 149 |
| `Quot.sound` | 関係にある二つの要素は、商で等しい。 | 関数の外延性 `funext` と、`omega` から入る。 | Lean の組み込み | 114 |
| `Classical.choice` | 空でない型から要素を選ぶ。 | `omega` などの戦術が作る証明から入る。 | Lean の組み込み | 82 |

ページを置く処理についての仮定 `Forward`（H1）、`NoNewIds`（H2）、`NoWaitAtEnd`（H3）は、公理ではなく、定理の引数である。

依存する公理は、`#print axioms` と同じ `Lean.CollectAxioms.collect` で、定理ごとに取った。

## モジュールの依存図

実線は、依存先のモジュールの定理を、使う側のモジュールの定理が直接使うことを表す。
`IntervalReuseModel` は定義だけを持ち、ほかのすべてのモジュールに渡すので、図では省く。

```mermaid
flowchart TB
  IntervalReuse --> IntervalReuseNoWait
  IntervalReuse --> IntervalReuseRounds
  IntervalReuseRounds --> IntervalReuseNoWait
```

主な定理のあいだの依存は、[`design.md`](../experiments/interval-reuse-proof/design.md) の「依存図」の節に図で示す。

## IntervalReuseModel

実装の関数を、計算できる定義に書き写したモジュールである。
定理は無い。
`experiments/interval-reuse-proof/check.sh` が、七つの定義の結果を golem-layout の関数の結果と比べる。

## IntervalReuse

一つの区間の探索が、番号とページのずらしと交わることを示すモジュールである。
定理は 155 個である。

### 結論の定理

| 定理 | 行 | 概要 |
| --- | --- | --- |
| `root_adr0893_i2_moveIds_ids` | 115 | `moveIds k` は、流れの番号のすべてに k を足す。I2 の番号の読み方を示す。 |
| `root_adr0892_i5_movePages_add` | 128 | 状態のページのずらしは、足し算のとおりに重なる。root [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の I5 を支える。 |
| `sameState_symm` | 176 | [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の条件は対称である。 |
| `holdsNoId_of_sameState` | 220 | `samePlacing` で等しい状態は、どちらも番号を持たないか、どちらも持つ。 |
| `movedBy_zero_iff` | 240 | ページの差が 0 の `movedBy` は、`samePlacing` と、始まった節の一覧を除いて同じ条件である。 |
| `moved_of_sameState` | 489 | [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の条件で等しい二つの状態は、ずらしが 0 の対応を満たす。 |
| `expand_moved` | 1501 | 番号とページをずらした節から広げた節は、広げた節をずらしたものと対応する。探索の一段ごとの性質を、単独の命題で示す。 |
| `pruneLayer_moved` | 1517 | 番号とページをずらした候補の列で残る節は、残った節をずらしたものと対応する。 |
| `pickWinner_moved` | 1522 | 番号とページをずらした候補の列で選ぶ節は、選んだ節をずらしたものと対応する。 |
| `root_adr0892_i5_moveSolved` | 1732 | ページをずらした結果は、ずらした状態から解いた結果と等しい。root [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の I5 を示す。 |
| `root_adr0893_i2_solvedBefore_flows` | 1767 | 使った区間では、番号に同じ数を足した前の周の流れが、今の周の流れと等しく、後続の有無も等しい。ADR の I2 を示す。 |
| `root_adr0893_i3_solvedBefore_ids` | 1775 | 使った区間では、番号がずれていないか、本に先頭行の指定が無く、前の周の始めと終わりの状態が番号を持たない。ADR の I3 を示す。 |
| `root_adr0893_i4_solvedBefore_pages` | 1785 | 使った区間では、ページ番号の差が偶数で、差があるときはどちらの始めも 1 ページ目でない。ADR の I4 を示す。 |

次の 7 個は、範囲の中のどの定理も定理としては使わない補助の等式か性質である（行）: `comp_eq`（95）、`movePair_eq`（97）、`afterPageFigure_unsectioned`（156）、`closed_unsectioned`（158）、`move_eq`（643）、`take_append_cons`（1000）、`mono`（1147）。

### 補題

| 補題 | 行 | 使われる先 |
| --- | --- | --- |
| `isEmpty_iff` | 99 | `holdsNoId_noBreak`、`read_noId`、`samePlacing_iff` |
| `map_add_map` | 102 | `root_adr0893_i2_moveIds_add` |
| `map_add_zero` | 105 | `moveIds_zero` |
| `map_id_of` | 110 | `flows_moveIds_zero`、`moveKey_back`、`moved_of_movedBy`、`moved_of_sameState`、`solveWith_read` |
| `root_adr0893_i2_moveIds_add` | 119 | `move_move`、`root_adr0893_i2_moveIds_back`、`view_of_moved` |
| `moveIds_zero` | 122 | `flows_moveIds_zero`、`moved_of_movedBy`、`moved_of_sameState`、`root_adr0893_i2_moveIds_back` |
| `root_adr0893_i2_moveIds_back` | 125 | `moveIds_inj`、`moveKey_back` |
| `root_adr0893_i2_sameFlows_iff` | 131 | `solvedBefore_eq_some` |
| `movePages_zero` | 136 | `movedBy_zero_iff`、`mv_zero_zero`、`read_back` |
| `mv_mv` | 143 | `move_move`、`read_back`、`view_of_moved` |
| `mv_zero` | 146 | `moveSolved_tied`、`moved_of_holdsNoId`、`moved_of_movedBy`、`mv_zero_zero`、`read_back` |
| `samePlacing_iff` | 151 | `sameState_iff` |
| `sameState_iff` | 163 | `closed_of_sameState`、`holdsNoId_of_sameState`、`moveSolved_tied`、`movedBy_zero_iff`、`moved_of_sameState`、`read_of_sameState`、`sameState_of_read`、`sameState_refl`、`sameState_symm`、`sameState_trans` |
| `core_noBreak` | 168 | `readPart_of_take`、`read_of_parts`、`read_of_sameState`、`sameState_symm`、`sameState_trans` |
| `core_page` | 170 | `closed_of_sameState`、`movedBy_zero_iff`、`moved_of_sameState`、`readPart_of_take`、`read_of_parts`、`sameState_trans` |
| `sameState_refl` | 173 | `root_adr0893_i1_rounds_sameState`、`solvedSame_refl` |
| `closed_of_take` | 184 | `closed_of_sameState`、`sameState_trans` |
| `sameState_trans` | 187 | `root_adr0893_i1_solveIntervals` |
| `closed_of_sameState` | 203 | `holdsNoId_of_sameState` |
| `holdsNoId_of_core` | 209 | `holdsNoId_of_sameState` |
| `movedBy_eq_some` | 223 | `movedBy_zero_iff`、`moved_of_movedBy`、`root_adr0893_i4_solvedBefore_pages` |
| `readPart_eq` | 252 | `afterPageFigure_readPart`、`readPart_ext`、`readPart_mv`、`readPart_of_take`、`readPart_runStart`、`read_noId`、`read_of_parts`、`whole_of_read` |
| `readPart_ext` | 255 | `read_of_parts` |
| `core_readPart` | 261 | `core_of_read`、`moveSolved_tied`、`whole_of_read` |
| `core_mv` | 263 | `core_of_read`、`readPart_mv`、`read_stepped`、`whole_of_read` |
| `take_one_map` | 265 | `moveSolved_tied`、`readPart_mv`、`read_of_parts` |
| `mv_done` | 268 | `afterPageFigure_mv`、`heads_stepped`、`moveSolved_tied`、`placePage_forward`、`reachIds_moved`、`readPart_mv`、`read_of_parts`、`whole_mv`、`whole_of_read` |
| `afterPageFigure_mv` | 272 | `figure_of_read`、`readPart_mv`、`read_of_parts` |
| `any_le_shift` | 284 | `whole_mv`、`whole_of_read` |
| `whole_mv` | 293 | `readPart_mv`、`read_of_parts` |
| `readPart_mv` | 305 | `moveSolved_tied`、`moved_of_movedBy`、`read_of_parts` |
| `not_whole` | 326 | `heads_of_read`、`whole_of_not_closed` |
| `whole_of_not_closed` | 341 | `moveSolved_tied` |
| `not_whole_of` | 346 | `read_noId`、`read_of_sameState` |
| `afterPageFigure_readPart` | 356 | `figure_of_read` |
| `whole_of_read` | 370 | `heads_of_read`、`moveSolved_tied`、`whole_eq_of_read` |
| `read_back` | 411 | `whole_eq_of_read` |
| `whole_eq_of_read` | 414 | `heads_of_read` |
| `heads_of_read` | 422 | `initNode_moved`、`read_stepped`、`runWith_moved`、`sameState_of_read` |
| `core_of_read` | 431 | `dpKey_eq_moveKey`、`sameState_of_read` |
| `figure_of_read` | 434 | `dpKey_eq_moveKey`、`read_stepped`、`sameState_of_read` |
| `read_of_parts` | 439 | `read_of_sameState`、`read_stepped` |
| `movePageOut_zero` | 458 | `readPart_of_take`、`read_of_sameState`、`sameState_of_read` |
| `mv_zero_zero` | 461 | `moved_of_sameState`、`read_of_sameState`、`sameState_of_read`、`solveWith_read` |
| `read_of_sameState` | 463 | `moved_of_movedBy`、`moved_of_sameState`、`root_adr0892_i1_solveWith_sameState`、`root_adr0893_i1_solveIntervals`、`root_adr0893_i1_solveIntervals_read`、`tied_of_same` |
| `sameState_of_read` | 473 | `moveSolved_tied`、`root_adr0892_i1_solveWith_sameState` |
| `moved_of_movedBy` | 496 | `moved_of_holdsNoId` |
| `mv_ids_of_empty` | 505 | `move_noId`、`read_noId`、`view_noId`、`view_of_moved` |
| `read_noId` | 524 | `moveSolved_tied`、`moved_of_holdsNoId` |
| `moved_of_holdsNoId` | 534 | `moveSolved_tied` |
| `join_ids_map` | 545 | `reachIds_moved` |
| `reachIds_moved` | 551 | `baseOf_of_moved`、`view_of_moved` |
| `headD_map` | 559 | `baseOf_of_moved` |
| `baseOf_of_moved` | 564 | `placePage_moved`、`view_of_moved` |
| `nil_of_map_nil` | 571 | `move_noId`、`view_noId`、`view_of_moved` |
| `false_ne_true` | 576 | `accountSpreadMismatch_moved`、`moveKey_back` |
| `join_nil` | 578 | `flows_noId`、`move_noId`、`view_noId`、`view_of_moved` |
| `map_eq_self` | 588 | `flows_noId` |
| `moveIds_noId` | 594 | `flows_noId` |
| `flows_noId` | 597 | `move_noId`、`view_noId`、`view_of_moved` |
| `view_of_moved` | 600 | `placePage_moved` |
| `move_move` | 654 | `placePage_moved` |
| `move_noId` | 658 | `placePage_moved` |
| `view_noId` | 665 | `placePage_moved` |
| `placePage_moved` | 679 | `runWith_moved` |
| `accountSpreadMismatch_moved` | 690 | `accountClosedPageCosts_moved` |
| `ltOpt_moved` | 724 | `accountClosedPageCosts_moved` |
| `gtOpt_moved` | 729 | `accountClosedPageCosts_moved`、`runWith_moved` |
| `leOpt_moved` | 734 | `runWith_moved` |
| `maxOpt_moved` | 739 | `accountClosedPageCosts_moved` |
| `takeWhile_moved` | 751 | `accountClosedPageCosts_moved` |
| `dropWhile_moved` | 762 | `accountClosedPageCosts_moved` |
| `filter_moved` | 773 | `accountClosedPageCosts_moved`、`runWith_moved` |
| `sumSquares_moved` | 785 | `accountClosedPageCosts_moved` |
| `accountClosedPageCosts_moved` | 792 | `runWith_moved` |
| `dpRank_moved` | 817 | `rank_rel` |
| `dpKey_eq_moveKey` | 829 | `dpKey_moved` |
| `moveKey_back` | 848 | `dpKey_moved` |
| `dpKey_moved` | 866 | `key_rel` |
| `take_take_one` | 889 | `kept_tracked`、`moveSolved_tied`、`readPart_runStart`、`read_stepped` |
| `readPart_runStart` | 891 | `runWith_moved` |
| `mem_map_of` | 898 | `expand_noWait`、`placePage_forward`、`solveLayers_noWait` |
| `placePage_forward` | 902 | `kept_tracked`、`runWith_moved` |
| `stepped_nil` | 935 | `kept_tracked`、`read_stepped`、`stepped_stays` |
| `stepped_stays` | 939 | `read_stepped` |
| `figure_of_heads` | 979 | `readPart_of_take`、`read_stepped` |
| `heads_stepped` | 1002 | `kept_tracked`、`read_stepped` |
| `read_stepped` | 1015 | `runWith_moved` |
| `head_number` | 1043 | `runWith_moved` |
| `runWith_moved` | 1054 | `expand_rel`、`kept_moved`、`kept_tracked` |
| `append` | 1127 | `join`、`pruneLayer_rel`、`solveLayers_rel` |
| `mono` | 1137 | `root_adr0893_i1_solveIntervals` |
| `map` | 1151 | `expand_rel`、`pruneLayer_rel`、`solveLayers_rel` |
| `join` | 1162 | `solveLayers_rel` |
| `filter` | 1172 | `expand_rel`、`solveLayers_rel` |
| `take` | 1186 | `pruneLayer_rel` |
| `length` | 1198 | `pruneLayer_rel` |
| `any` | 1208 | `pruneLayer_rel` |
| `find` | 1218 | `pruneLayer_rel` |
| `filterMap` | 1232 | `expand_rel` |
| `moveIds_inj` | 1255 | `expand_rel`、`losesRule_moved` |
| `contains_moved` | 1259 | `all_contains_moved`、`losesRule_moved` |
| `all_contains_moved` | 1269 | `expand_rel`、`losesRule_moved` |
| `losesRule_moved` | 1275 | `expand_rel` |
| `expand_rel` | 1285 | `expand_moved`、`solveLayers_rel` |
| `rank_rel` | 1335 | `insertEntry_rel`、`leastRank_rel`、`mergeEntry_rel`、`pickWinner_rel`、`solveLayers_rel` |
| `key_rel` | 1337 | `mergeEntry_rel` |
| `greedy_rel` | 1343 | `mergeEntry_rel`、`pruneLayer_rel` |
| `mergeEntry_rel` | 1345 | `mergeAll_rel` |
| `mergeAll_rel` | 1368 | `pruneLayer_rel` |
| `insertEntry_rel` | 1378 | `sort_rel` |
| `sort_rel` | 1394 | `pruneLayer_rel` |
| `pruneLayer_rel` | 1404 | `pruneLayer_moved`、`solveLayers_rel` |
| `pickWinner_rel` | 1427 | `pickWinner_moved`、`solveLayers_rel` |
| `leastRank_rel` | 1451 | `solveLayers_rel` |
| `solveLayers_rel` | 1463 | `solveGridInterval_tracked`、`solveLayers_moved` |
| `kept_moved` | 1496 | `expand_moved`、`kept_tracked`、`pickWinner_moved`、`pruneLayer_moved`、`solveLayers_moved` |
| `idle_wellBehaved` | 1512 | `pickWinner_moved`、`pruneLayer_moved` |
| `solveLayers_moved` | 1526 | `solveGridInterval_moved` |
| `initNode_moved` | 1533 | `solveGridInterval_moved`、`solveGridInterval_tracked` |
| `solveGridInterval_moved` | 1541 | `solveWith_read` |
| `kept_tracked` | 1559 | `solveGridInterval_tracked` |
| `solveGridInterval_tracked` | 1580 | `moveSolved_tied` |
| `closedIn_moved` | 1592 | `moveSolved_tied` |
| `closedIn_take` | 1601 | `moveSolved_tied` |
| `not_closed_of_closedIn` | 1604 | `moveSolved_tied` |
| `readPart_of_take` | 1614 | `moveSolved_tied` |
| `holdsNoId_noBreak` | 1621 | `moveSolved_tied` |
| `moveSolved_in` | 1625 | `moveSolved_tied` |
| `moveSolved_out` | 1630 | `moveSolved_tied` |
| `moveSolved_tied` | 1637 | `root_adr0892_i5_moveSolved`、`solveStep_validHead`、`solvedBefore_validHead` |
| `solvedSame_refl` | 1725 | `root_adr0892_i5_moveSolved`、`solveFrom_validHead` |
| `tied_refl` | 1727 | `root_adr0892_i5_moveSolved` |
| `flows_moveIds_zero` | 1729 | `root_adr0892_i5_moveSolved`、`solveStep_validHead`、`solveWith_read` |
| `solvedBefore_eq_some` | 1741 | `root_adr0893_i2_solvedBefore_flows`、`root_adr0893_i3_solvedBefore_ids`、`root_adr0893_i4_solvedBefore_pages`、`solvedBefore_validHead` |

## IntervalReuseRounds

前の周から使う結果が解き直した結果と等しいことと、それが周を重ねても続くことを示すモジュールである。
定理は 15 個である。

### 結論の定理

| 定理 | 行 | 概要 |
| --- | --- | --- |
| `root_adr0893_i1_solvedBefore` | 57 | `solvedBefore` が返す結果は、その区間を解き直した結果と等しい。一つの区間の I1 を示す。 |
| `solveFrom_sound` | 64 | 前の周の区間を使うかを決めて得た結果は、解き直した結果と等しい。 |
| `root_adr0893_i1_rounds` | 229 | 周を何度重ねても、前の周を使ったページごとの d と短縮の表は、使わないときと等しい。I1 の中心の結論である。 |

### 補題

| 補題 | 行 | 使われる先 |
| --- | --- | --- |
| `tied_of_same` | 25 | `solveStep_validHead`、`solvedBefore_validHead` |
| `solvedBefore_validHead` | 28 | `root_adr0893_i1_solvedBefore`、`solveFrom_validHead` |
| `solveFrom_validHead` | 39 | `solveFrom_sound`、`solveStep_validHead` |
| `solveIntervals_cons` | 81 | `root_adr0893_i1_solveIntervals`、`root_adr0893_i1_solveIntervals_read`、`root_adr0893_i1_solveIntervals_valid` |
| `solveStep_validHead` | 103 | `root_adr0893_i1_solveIntervals`、`root_adr0893_i1_solveIntervals_read`、`root_adr0893_i1_solveIntervals_valid` |
| `head_mem` | 126 | `root_adr0893_i1_solveIntervals`、`root_adr0893_i1_solveIntervals_read`、`root_adr0893_i1_solveIntervals_valid` |
| `drop_one_mem` | 131 | `root_adr0893_i1_solveIntervals`、`root_adr0893_i1_solveIntervals_read`、`root_adr0893_i1_solveIntervals_valid` |
| `root_adr0893_i1_solveIntervals_valid` | 137 | `rounds_validHead` |
| `solveWith_read` | 152 | `root_adr0892_i1_solveWith_sameState`、`root_adr0893_i1_solveIntervals_read` |
| `shortfallsOf_read` | 174 | `root_adr0893_i1_solveIntervals`、`root_adr0893_i1_solveIntervals_read` |
| `root_adr0893_i1_solveIntervals_read` | 186 | `root_adr0893_i1_rounds` |
| `rounds_validHead` | 221 | `root_adr0893_i1_rounds`、`root_adr0893_i1_rounds_sameState` |

## IntervalReuseNoWait

H3 を足すと、区間の後の状態も [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の条件で等しいことを示すモジュールである。
定理は 12 個である。

### 結論の定理

| 定理 | 行 | 概要 |
| --- | --- | --- |
| `root_adr0893_i1_rounds_sameState` | 160 | H3 のもとで、各区間の後の状態も [ADR 0892](adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の条件で等しい。 |

### 補題

| 補題 | 行 | 使われる先 |
| --- | --- | --- |
| `runWith_noWait` | 17 | `expand_noWait` |
| `mem_filterMap'` | 21 | `expand_noWait` |
| `mem_append'` | 35 | `mem_join'`、`solveLayers_noWait` |
| `expand_noWait` | 42 | `solveLayers_noWait` |
| `mem_join'` | 61 | `solveLayers_noWait` |
| `least_mem` | 69 | `pickWinner_mem` |
| `pickWinner_mem` | 82 | `solveLayers_noWait` |
| `solveLayers_noWait` | 87 | `solveWith_noWait` |
| `solveWith_noWait` | 108 | `root_adr0892_i1_solveWith_sameState` |
| `root_adr0892_i1_solveWith_sameState` | 118 | `root_adr0893_i1_solveIntervals` |
| `root_adr0893_i1_solveIntervals` | 130 | `root_adr0893_i1_rounds_sameState` |

## IntervalReuseExamples

仮定を満たす例と、設計のときの命題のうち偽だったものの反例を置くモジュールである。
定理は 16 個である。

### 結論の定理

| 定理 | 行 | 概要 |
| --- | --- | --- |
| `oneByOne_wellBehaved` | 40 | ページに一つずつ置く例は、H1 と H2 を満たす。仮定が両立することを示す。 |
| `oneByOne_noWait` | 90 | 同じ例は H3 も満たす。 |
| `oneByOne_solves` | 105 | 同じ例の探索は 3 ページを進み、番号とページをずらした区間で使い回せる。結論が空でないことを示す。 |
| `waits_waits` | 163 | 反例に使う置き方 `waits` は、区間の後に禁則を残すので、H3 を満たさない。 |
| `not_solveWith_sameState` | 175 | 設計のときの命題 `solveWith_sameState` は偽である。 |
| `round1_solved` | 191 | 反例に使う前の周は、始めから解いて得た周である。 |
| `not_solveIntervals` | 204 | 設計のときの命題 `solveIntervals` は偽である。 |
| `loose_not_validHead` | 229 | 反例に使う前の周の区間 `loose` は、解いて得た区間ではない。 |
| `not_solvedBefore` | 241 | 設計のときの命題 `solvedBefore` は偽である。 |
| `not_solveFrom_sound` | 248 | 設計のときの命題 `solveFrom_sound` は偽である。 |
| `not_solveIntervals_valid` | 256 | 設計のときの命題 `solveIntervals_valid` は偽である。 |

### 補題

| 補題 | 行 | 使われる先 |
| --- | --- | --- |
| `waits_wellBehaved` | 141 | `not_solveFrom_sound`、`not_solveIntervals`、`not_solveIntervals_valid`、`not_solveWith_sameState`、`not_solvedBefore` |
| `round2_solved` | 193 | `not_solveIntervals` |
| `round1_valid` | 195 | `not_solveIntervals` |
| `loose_valid` | 223 | `not_solveFrom_sound`、`not_solveIntervals_valid`、`not_solvedBefore` |
| `taken_not_same` | 235 | `not_solveFrom_sound`、`not_solveIntervals_valid`、`not_solvedBefore` |

## `sorry` の位置と感染

`sorry` と `admit` は無い。
`sorryAx` に依存する定理も無い。

## 未確認の範囲

- H1、H2、H3 を実装が満たすことは、証明していない。golem-layout のテスト `RoundReuseSpec.hs` が、乱数の本で確かめる。
- 実装が `view` の与える値だけを読むことは、証明していない（`design.md` の K1）。
