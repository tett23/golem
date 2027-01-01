# root ADR 0893 の証明の設計（区間を前の周から使う）

- 調べたコミット: golem `dfed55830afe6efa3cbac4747c56e925d5666290`（試作。枝 `poc/paginate-parallel`）
- Lean のバージョン: Lean 4.7.0（`~/.elan/bin/lean`。golem の `experiments/pagination-proof/` と同じ版で、Mathlib も lake も使わない）
- 範囲: `IntervalReuseModel.lean`（計算する定義）と `IntervalReuse.lean`（命題）
- 更新した日付: 2027-01-01
- 段階: 設計。定理と補題の 35 個はすべて `by sorry` で、証明はまだ書いていない。

## 示したい結論

前の周の後ろの区間の結果を、番号に k、ページに偶数 m を足して使ったものは、今の始めの状態から解き直した結果と、探索が区別できない。
区間の列の全体でも、ページごとの d と短縮の表が等しい。
「区別できない」は、d の列が等しく、状態が `samePlacing`（[ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md)）で同じとみなされることを指す。
状態が構造として等しいことは示さない。
前の周の状態は、閉じた段と `sUnmet` に古い番号を残したまま返るためである。

## 設計の方針

探索の全体を「同変な関数」と仮定しない。
ページを置く処理 `Placer` は任意の関数とし、その入力を `view` に限る。
`view` は、番号を基準の番号からの差に、ページを始めのページからの差に直し、始めのページについては奇数かどうかと 1 ページ目かどうかだけを渡す。
したがって、ページを置く処理は番号の絶対値もページの絶対値も読めない。
同変性は、`view` が番号とページのずれで変わらないこと（`view_of_moved`）から導く。
候補の d、費用、状態の統合と上限、選択は、Haskell の関数を一つずつ Lean に書き写し、その上で同変性を補題として示す。

計算する定義は `IntervalReuseModel.lean` に分けた。
このファイルは `noncomputable`、`Classical`、公理を使わず、`#eval` で動く（`Smoke.lean`）。
探索の繰り返しは、深さの上限 `fuel` で止める。

## 依存図（予定）

裸の `by sorry` からは依存を取り出せないので、次の図は設計に基づく予定の依存関係である。
実線は定理間の参照、点線は仮定への依存を表す。
仮定の点線は、その仮定を最初に持ち込む定理にだけ引く。
公理は使わない。
すべての定理が `sorry` である。

```mermaid
flowchart TB
  subgraph axioms["仮定（公理は無い）"]
    H1["H1 Forward"]
    H2["H2 NoNewIds"]
  end
  subgraph moves["番号とページのずらし"]
    A1["i2_moveIds_ids (sorry)"]
    A2["i2_moveIds_add (sorry)"]
    A3["i2_moveIds_back (sorry)"]
    A4["0892_i5_movePages_add (sorry)"]
    A5["i2_sameFlows_iff (sorry)"]
  end
  subgraph same["区別できない状態"]
    S1["sameState_refl / symm / trans (sorry)"]
    S2["holdsNoId_of_sameState (sorry)"]
    S3["movedBy_zero_iff (sorry)"]
  end
  subgraph reads["ページを置く処理の読む値"]
    M1["moved_of_sameState (sorry)"]
    M2["moved_of_movedBy (sorry)"]
    M3["moved_of_holdsNoId (sorry)"]
    V1["view_of_moved (sorry)"]
    V2["baseOf_of_moved (sorry)"]
    P1["placePage_moved (sorry)"]
  end
  subgraph costs["費用"]
    C1["accountSpreadMismatch_moved (sorry)"]
    C2["accountClosedPageCosts_moved (sorry)"]
  end
  subgraph search["一つの区間の探索"]
    D1["dpRank_moved (sorry)"]
    D2["dpKey_moved (sorry)"]
    D3["runWith_moved (sorry)"]
    D4["expand_moved (sorry)"]
    D5["pruneLayer_moved (sorry)"]
    D6["pickWinner_moved (sorry)"]
    D7["solveLayers_moved (sorry)"]
    D8["solveGridInterval_moved (sorry)"]
  end
  subgraph results["結果を使う"]
    R1["0892_i1_solveWith_sameState (sorry)"]
    R2["0892_i5_moveSolved (sorry)"]
    R3["0893_i1_solvedBefore (sorry)"]
    R4["0893_i2 / i3 / i4 (sorry)"]
    R5["solveFrom_sound (sorry)"]
    R6["0893_i1_solveIntervals (sorry)"]
    R7["0893_i1_solveIntervals_valid (sorry)"]
  end
  A4 --> M2
  S3 --> M1
  M2 --> M3
  A1 --> V1
  V1 --> P1
  V2 --> P1
  H2 -.-> P1
  C1 --> C2
  P1 --> D3
  C2 --> D3
  H1 -.-> D3
  D3 --> D4
  D1 --> D5
  D2 --> D5
  D1 --> D6
  D4 --> D7
  D5 --> D7
  D6 --> D7
  D7 --> D8
  M1 --> R1
  D8 --> R1
  M2 --> R2
  D8 --> R2
  S1 --> R2
  M3 --> R3
  A5 --> R3
  D8 --> R3
  S2 --> R3
  S1 --> R3
  R3 --> R5
  R1 --> R6
  R2 --> R6
  R5 --> R6
  S1 --> R6
  R6 --> R7
  classDef sorry fill:#fdd,stroke:#c00
  class A1,A2,A3,A4,A5,S1,S2,S3,M1,M2,M3,V1,V2,P1,C1,C2,D1,D2,D3,D4,D5,D6,D7,D8,R1,R2,R3,R4,R5,R6,R7 sorry
```

`A2`、`A3` と `R4` は、ほかの定理から使わない。
`A2` と `A3` は ADR のテスト設計（n を足して −n を足すと戻る）に、`R4` は ADR の I2、I3、I4 に当たる。

## 仮定と採用理由

Lean の中の仮定は、`WellBehaved g` の二つだけである。
どちらも、ページを置く処理 `g` が返す値についての仮定で、同変性そのものではない。

| 名前 | 命題 | 採用理由 |
| --- | --- | --- |
| H1 `Forward` | `g` の返すページ（状態、閉じた段、本文の行数、空き行、最後に埋めたページ）は、始めのページより前にならない。始めより前のページから待つ禁則は、始めから待っていたものである。 | `sPage` は増えるだけで（`State.hs:292`、`440`、`523`）、閉じる段は今のページのものである（`State.hs:418`）。これが無いと、閉じた段の古いページ番号との大小が、二つの周で違いうる。 |
| H2 `NoNewIds` | 流れにも状態にも番号が無いとき、`g` の返す値にも番号が無い。 | 番号が一つも無いと基準の番号を決められず、`g` が番号を作り出すと、ずらした結果と合わなくなる。実装の番号は、流れの番号か、それに定数を足したもの（`State.hs:510` の `i + 1`）だけである。 |

Haskell との対応は Lean の外の仮定で、次の名前で呼ぶ。
証明はこれらを保証しない。

| 名前 | 内容 | 補う方法 |
| --- | --- | --- |
| K1 読む値 | `stepOnePageGrid`（`Paginate.hs:1912`）と `placePage`（同 `1824`）は、状態と流れを `view` の与える値だけから読む。番号は差と比較で、ページは始めからの差と、始めのページの偶奇と 1 かどうかで読む。 | 監査 A の 1〜4。差分テスト T3、T4（下）。番号とページへの算術を探す形の検査スクリプト。 |
| K2 流れの形 | Haskell の `Flow` は、番号の列と、それ以外の全部（`shape`）に分けられ、`Eq` は両方を比べ、`moveIds` は番号の列だけをずらす。 | すべての構成子で、番号の一覧がちょうど k ずれ、−k で戻ることのテスト（ADR のテスト設計にある）。`moveIds` に全構成子を書く。 |
| K3 状態の欄 | `St` の 40 欄は、下の「St の欄」の表のとおりに分けられる。 | 欄を足したときに表と `holdsNoId` を見直す。`St` の構成子の引数の数を数える形の検査スクリプト。 |
| K4 書き写し | `IntervalReuseModel.lean` の各定義は、対応表の Haskell の関数と同じ値を返す。 | 既存の `*Boundary.lean` と同じく、Lean の `#eval` と `runghc` の出力を比べる（`solvedBefore`、`movedBy`、`moveSolved`、`holdsNoId`、`pruneLayer`、`accountClosedPageCosts`）。 |
| K5 番兵 | Haskell がページの無いことを表す 0（`lastFilledPage`、`dpPendingCost`、`lastClosed`）は、ページが 1 以上なら `none` と同じに働く。 | K4 の比較に、0 を返す入力を入れる。 |
| K6 環境 | `Env` と `PageOptConfig` は `GridRoundKey` の値だけから作られ、`avoid` は空である（`Paginate.hs:240`、`275-277`）。 | 形の検査スクリプト。 |
| K7 仮の状態 | 仮の状態の求め方と spark（`Paginate.hs:294`、`304-306`）は結果を変えない。モデルは、仮の状態を任意の列として受け取る。 | root [ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の I1、I2 のテスト。 |
| K8 深さ | 探索は `fuel` 以内の深さで終わる。 | 定理は `fuel` ごとに成り立つので、証明には要らない。実装との比較で、`none` にならないことを見る。 |

## 定義の意味

- `Flow`: 流れ、区間に残った流れ（`ResumeGrid`）、置いた物（`Unmet`、`PlacedRule`）を、番号の列 `ids` とそれ以外 `shape` で表す。`slot` は、`flowSlotIds` が最初に挙げる番号の位置である。
- `St`: 状態。欄を、持つ値の種類でまとめた（下の表）。
- `moveIds`、`movePages`、`St.moveIds`、`PageRun.move`: 番号に k、ページに m を足す。`St.moveIds` は Haskell に無い。
- `samePlacing`、`sameState`、`movedBy`、`holdsNoId`、`moveSolved`、`solvedBefore`: 試作の同じ名前の関数の書き写し。
- `readPart`: ページを置く処理が状態から読む部分。最後に閉じた段は、状態と同じページにあるか、そのページ以前から禁則が待つときだけ全体を読み、ほかは図版だけのページの直後かどうかだけを読む。
- `baseOf`: 番号の基準。残った流れ、状態の順に、最初に現れる番号である。
- `view`: ページを置く処理に渡す値。番号は基準からの差、ページは始めからの差で、始めのページの偶奇と 1 かどうかを添える。先頭行の指定があるときは、基準そのものも渡す（条件 4）。
- `Placer`、`placePage`: `view` を受け取る任意の関数と、その答えを基準と始めのページで戻したもの。
- `Node`、`dpRank`、`dpKey`、`runWith`、`expand`、`pruneLayer`、`pickWinner`、`solveLayers`、`solveGridInterval`: 一つの区間の探索。
- `solveWith`、`solveFrom`、`solveIntervals`、`shortfallsOf`: 区間の列を前から解く。
- `Moved env k m st left st' left'`: `st'` と `left'` から読む値が、`st` と `left` から読む値を k と m だけずらしたものである。m は偶数で、m が 0 でなければ両方の始めが 1 より大きく、k が 0 でなければ先頭行の指定が無い。
- `NodeMoved`: 探索の二つの状態が、`Moved` と、ずらした費用の欄で対応する。
- `SolvedSame`、`Valid`、`IntervalSame`: 結果が探索から区別できないこと、残した区間の結果が解き直した結果と区別できないこと。

## 補題の役割

| 名前 | 命題 | 役割 |
| --- | --- | --- |
| `root_adr0893_i2_moveIds_ids` | `moveIds` は番号の列だけをずらす | I2 の土台 |
| `root_adr0893_i2_moveIds_add`、`_back` | ずらしは足し合わせられ、−k で戻る | ADR のテスト設計の性質 |
| `root_adr0892_i5_movePages_add` | ページのずらしは足し合わせられる | 周をまたぐずらしの合成 |
| `root_adr0893_i2_sameFlows_iff` | `sameFlows k old new` は `new = old.map (moveIds k)` と同値 | 条件 2 |
| `sameState_refl`、`_symm`、`_trans` | `sameState` は同値関係 | 区間と周をつなぐ |
| `holdsNoId_of_sameState` | 区別できない状態は `holdsNoId` が等しい | 残した状態で条件 5 を調べてよい |
| `movedBy_zero_iff` | `movedBy a b = some 0` と `sameState a b` は同値 | [ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) と 0893 の条件をつなぐ |
| `moved_of_sameState`、`moved_of_movedBy`、`moved_of_holdsNoId` | ADR の条件から `Moved` が出る | 条件 2〜5 が読む値を覆うこと（監査 A の 2、4） |
| `view_of_moved`、`baseOf_of_moved` | `Moved` なら `view` が等しく、基準は k ずれる | 同変性の中心 |
| `placePage_moved` | `Moved` なら、置いたページは k と m だけずれる | 一歩の同変性（H2 を使う） |
| `accountSpreadMismatch_moved`、`accountClosedPageCosts_moved` | 偶数のずれで費用は変わらず、ページの欄はずれる | 見開きの費用が偶奇だけに依ること |
| `dpRank_moved`、`dpKey_moved` | 順位は等しく、キーの等しさは保たれる | 統合とタイブレーク |
| `runWith_moved`、`expand_moved` | d ごとの結果と候補の列が対応する | 候補の選別（H1 を使う） |
| `pruneLayer_moved`、`pickWinner_moved`、`solveLayers_moved` | 統合、上限、選択、繰り返しが対応を保つ | 探索の全体 |
| `solveGridInterval_moved` | `Moved` な入力の探索の結果は `NodeMoved` | 一つの区間の同変性 |
| `root_adr0892_i1_solveWith_sameState` | 区別できない状態から解いた結果は区別できない | 区間をつなぐ |
| `root_adr0892_i5_moveSolved` | `movedBy` が m を返すとき、`moveSolved` の結果は解き直した結果と区別できない | [ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の I5 |
| `root_adr0893_i1_solvedBefore` | `solvedBefore` が返す結果は、解き直した結果と区別できない | I1（一つの区間） |
| `root_adr0893_i2_solvedBefore_flows`、`_i3_…_ids`、`_i4_…_pages` | 使うのは条件を満たすときだけ | I2、I3、I4 |
| `solveFrom_sound` | `solveFrom` の結果は解き直した結果と区別できない | 列の一歩 |
| `root_adr0893_i1_solveIntervals` | 前の周と仮の状態を渡した列は、渡さない列と区別できず、短縮の表が等しい | I1（区間の列） |
| `root_adr0893_i1_solveIntervals_valid` | 返した区間は次の周でも `Valid` | 周を重ねても I1 の前提が続く |

## Lean の定義と Haskell の関数の対応

行は `dfed55830` の `modules/golem-layout/src/Golem/Layout/` からの相対パスである。

| Lean の定義 | Haskell | 省いたもの、違い |
| --- | --- | --- |
| `Flow`、`moveIds` | `Paginate/Types.hs:95`、`Paginate.hs:374` | 構成子の別と番号以外の欄は `shape` にまとめた（K2） |
| `PageOut` | `Paginate/Types.hs:299` | ページ、図版だけのページか、番号の列のほかは `shape` |
| `St` | `Paginate/State.hs:103` | 40 欄を 15 欄にまとめた（K3） |
| `movePages` | `Paginate.hs:412` | なし |
| `St.moveIds` | 無い | Haskell は状態の番号をずらさない |
| `closed`、`bare`、`samePlacing` | `Paginate.hs:1804`、`1803`、`1800` | なし |
| `afterPageFigure` | `Paginate/Decide.hs:372` | なし |
| `unsectioned`、`movedBy` | `Paginate.hs:331`、`324` | なし |
| `holdsNoId` | `Paginate.hs:360` | 欄を `heldKey`、`heldRest` にまとめた |
| `GridSolved`、`moveSolved` | `Paginate.hs:316`、`404` | なし |
| `GridInterval` | `Paginate.hs:246` | そこまでの短縮の表を持たず、`shortfallsOf` で求める |
| `firstId`、`sameFlows`、`solvedBefore` | `Paginate.hs:350`、`352`、`341` | なし |
| `Env` | `Paginate/State.hs:70`、`Paginate/Types.hs:457`、`Paginate.hs:240` | 先頭行の指定は有無だけ。ほかは `rest`（K6） |
| `readPart`、`baseOf`、`view` | 無い | 監査 A で読んだ範囲を定義にしたもの（K1） |
| `PageRun`、`placePage`、`Placer` | `Paginate.hs:1776`、`1824`、`1912` | ページを置く中身は任意の関数。同じ状態のページを一度だけ組むメモ（`Paginate.hs:1816-1823`）は省いた |
| `Node`、`dpRank`、`dpKey` | `Paginate/Optimize.hs:33`、`53`、`Paginate.hs:1737` | `dpOutRev` は省いた。キーの欄はまとめた |
| `accountSpreadMismatch`、`accountClosedPageCosts` | `Paginate/Optimize.hs:239`、`215` | ページの 0 を `none` にした（K5） |
| `shortfallsToTry`、`losesRule` | `Paginate/Optimize.hs:183`、`140` | `losesRule` は残った流れの罫線の番号を `leftRuled` で受ける |
| `runWith`、`expand` | `Paginate.hs:1870`、`1866` | `holdsPlaced`（`1896`）は `PageRun.holds` で受ける |
| `mergeEntry`、`mergeAll`、`insertEntry`、`pruneLayer` | `Paginate/Optimize.hs:94` | `Map` を列に、`sortOn` を挿入ソートにした |
| `pickWinner`、`leastRank`、`mayRankBefore`、`solveLayers` | `Paginate/Optimize.hs:114`、`122`、`132`、`159` | `noRank` を `none` に、繰り返しを `fuel` にした（K8） |
| `initNode`、`solveGridInterval` | `Paginate.hs:1809`、`1806` | 上限の 64 は `Env.maxStates` |
| `solveWith`、`solveFrom`、`solveIntervals` | `Paginate.hs:300`、`298`、`292`（`chained` は `307`） | 仮の状態は引数（K7）。`par` と `pseq` は省いた |
| `shortfallsOf` | `Paginate.hs:312` | `Map` への挿入を、d が 1 以上の組の列にした |

`paginateGridRound`（`Paginate.hs:254`）の、先頭から一致した区間を残す部分と、選んだ短縮で本を置く部分は、モデルに入れていない。
前者は root [ADR 0822](../../docs/adr/0822-reuse-grid-pagination-between-s2-rounds.md) の範囲で、後者はページ列を短縮の表だけから作る。

### St の欄

| Haskell の欄（`State.hs` の行） | 持つ値 | Lean の欄 | 探索が読むか | `holdsNoId` |
| --- | --- | --- | --- | --- |
| `sPage`（104） | ページ | `page` | 読む | — |
| `sColumn`、`sUsed`、`sNoteLines`、`sNotes`、`sPendingNotes`、`sBreaks`、`sSet`、`sOuter`、`sReserved`、`sNeed`、`sSpaces`、`sAdjust`、`sBlank`、`sBeforeSwitch`、`sSeen`、`sLastDeferred`、`sHeadingOnly`、`sSetAdjust`、`sCapacity`、`sNextCapacity` | 番号もページも無い（脚注の `NoteId` は `SrcSpan` と順番、`sBreaks` は節の番号） | `plainKey` | 読む | 要らない |
| `sLabels`（110）、`sMarks`（111） | 番号もページも無い | `plainRest` | 読む（書き足すだけ） | 要らない |
| `sSlots`（108）、`sDeferred`（114）、`sBox`（161）、`sBoxes`（163） | 番号 | `heldKey` | 読む | 空を求める |
| `sTables`（112）、`sRules`（128）、`sJoin`（131） | 番号 | `heldRest` | 読む | 空を求める |
| `sDeferredOrigins`（175） | 番号とページ | `deferredOrigins` | 読む | 空を求める |
| `sNoBreak`（149） | ページ（と、閉じた段の行の数） | `noBreak` | 読む | 空を求める |
| `sNeedAt`（136） | ページ | `needAt` | 読む | 要らない |
| `sBalanceHeight`（171） | ページ | `balance` | 読む（探索の中では常に無い） | 要らない |
| `sDone`（113） | 番号とページ | `done` | 先頭の一つだけ。`readPart` のとおり | 先頭が前のページにあることを求める |
| `sSections`（120） | ページ | `sections` | 読まない | 要らない |
| `sPageShortfall`（173）、`sColumnEmpties`（177）、`sColumnBodyLines`（179） | ページ | `shortfalls`、`empties`、`bodies` | 読まない（`Paginate.hs:1827` で作り直す） | 要らない |
| `sUnmet`（144） | 番号 | `unmet` | 読まない（`Paginate.hs:1827` で空にする） | 入っていない（読まないので要らない） |

## 保証の範囲

証明が終わると、次のことが Lean で保証される。
`view` だけを読み、H1 と H2 を満たすどのページの置き方でも、`solvedBefore` の結果は解き直した結果と区別できず、区間の列の短縮の表は前の周を渡さないときと等しい。
この性質は、周を何度重ねても続く。

次のことは保証されない。

- Haskell の実装が `view` だけを読むこと（K1）。ここに誤りがあると、証明は実装について何も言わない。
- 書き写した定義が実装と同じ値を返すこと（K4）。
- 選んだ短縮から作るページ列が正しいこと、先頭から一致した区間の扱い（root [ADR 0822](../../docs/adr/0822-reuse-grid-pagination-between-s2-rounds.md)）、並列に解いたときの結果（root [ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の I2）。
- 32 ビットの `Int` のあふれ。モデルの番号とページは `Int` で、あふれない。

そのため、前の周を渡した結果と渡さない結果を比べるテスト（ADR の `root ADR 0893 I1, I2`、`I1, I3`、`I4`、`I5`、`I6`）は、証明があっても省かない。
証明は K1 と K4 の上に立ち、この二つを確かめるのはテストだけだからである。

## テストで補うもの

- すべての構成子の `moveIds`: 番号の一覧がちょうど k ずれ、−k で戻る（K2）。
- 差分テスト（`difftest/Diff.hs`。試作の `Paginate.hs` の公開の一覧だけを外した写しを使う）。乱数で作った本で、次の四つを比べる。T1 は `solvedBefore` の結果と解き直した結果、T2 は `paginateGridRound` に前の周を渡したページ列と渡さないページ列、T3 は番号だけをずらした流れの d、T4 はページを偶数だけずらした状態の d である。
- 形の検査スクリプト: `lbId` などの番号と `sPage` への算術、`St` の欄の数、`GridRoundKey` の引数を、今の一覧と比べる（K1、K3、K6）。
- Lean の `#eval` と `runghc` の比較（K4、K5）。
