# root ADR 0893 の証明（区間を前の周から使う）

- 調べたコミット: golem `dfed55830afe6efa3cbac4747c56e925d5666290`（試作。枝 `poc/paginate-parallel`）
- Lean のバージョン: Lean 4.7.0（`~/.elan/bin/lean`。golem の `experiments/pagination-proof/` と同じ版で、Mathlib も lake も使わない）
- 範囲: `IntervalReuseModel.lean`（計算する定義）、`IntervalReuse.lean`（命題と証明）、`IntervalReuseRounds.lean`（周を重ねたときの定理）、`IntervalReuseExamples.lean`（例と反例）
- 更新した日付: 2027-01-01
- 段階: 設計の命題 35 個のうち、30 個を証明した。残る 5 個は偽で、反例がある。命題をどう直すかの判断を待っている（「設計の命題のうち偽だったもの」の節）。

## 示した結論

前の周の後ろの区間の結果を、番号に k、ページに偶数 m を足して使っても、ページごとの d と短縮の表は、始めから解いたときと等しい。
これは周を何度重ねても成り立つ。
`IntervalReuseRounds.lean` の `rounds_shortfalls` がこの結論で、仮定は H1 と H2 だけである。

状態については、ページを置く処理が読む部分（`readPart`）が等しいことまで示した。
状態が構造として等しいことは示さない。
前の周の状態は、閉じた段と `sUnmet` に古い番号を残したまま返るためである。

設計では、状態が `samePlacing`（[ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md)）で同じとみなされることまで示す予定だった。
この形の結論は、H1 と H2 だけでは偽である。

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

## ビルド

```sh
cd experiments/interval-reuse-proof
out=$(mktemp -d)
for m in IntervalReuseModel IntervalReuse IntervalReuseRounds IntervalReuseExamples; do
  LEAN_PATH=$out ~/.elan/bin/lean -o $out/$m.olean $m.lean
done
LEAN_PATH=$out ~/.elan/bin/lean Smoke.lean
```

`sorry` の警告は、偽だった命題の 5 個だけに出る。
`.olean` はコミットしない。

## 依存図

次の図は、証明から取り出した実際の依存関係である。
実線は定理間の参照、点線は仮定への依存を表す。
仮定の点線は、その仮定を最初に持ち込む定理にだけ引く。
図に無い補助の補題は、たどって図の定理につないだ。
ほかの辺をたどって届く辺は省いた。
名前の頭の `root_adr` は省いた。

```mermaid
flowchart TB
  subgraph axioms["仮定（公理は Lean の標準のものだけ）"]
    H1["H1 Forward"]
    H2["H2 NoNewIds"]
  end
  subgraph moves["番号とページのずらし"]
    N1["0893_i2_moveIds_ids"]
    N2["0893_i2_moveIds_add"]
    N3["0893_i2_moveIds_back"]
    N4["0892_i5_movePages_add"]
    N5["0893_i2_sameFlows_iff"]
  end
  subgraph same["区別できない状態"]
    N6["sameState_refl"]
    N7["sameState_symm"]
    N8["sameState_trans"]
    N9["holdsNoId_of_sameState"]
    N10["movedBy_zero_iff"]
    N11["read_of_sameState"]
    N12["heads_of_read"]
  end
  subgraph reads["ページを置く処理の読む値"]
    N13["moved_of_sameState"]
    N14["moved_of_movedBy"]
    N15["moved_of_holdsNoId"]
    N16["baseOf_of_moved"]
    N17["view_of_moved"]
    N18["placePage_moved"]
    N19["placePage_forward"]
  end
  subgraph costs["費用"]
    N20["accountSpreadMismatch_moved"]
    N21["accountClosedPageCosts_moved"]
  end
  subgraph search["一つの区間の探索"]
    N22["dpRank_moved"]
    N23["dpKey_moved"]
    N24["read_stepped"]
    N25["runWith_moved"]
    N26["kept_moved"]
    N27["expand_rel"]
    N28["pruneLayer_rel"]
    N29["pickWinner_rel"]
    N30["solveLayers_rel"]
    N31["expand_moved"]
    N32["pruneLayer_moved"]
    N33["pickWinner_moved"]
    N34["solveLayers_moved"]
    N35["solveGridInterval_moved"]
    N36["kept_tracked"]
    N37["solveGridInterval_tracked"]
  end
  subgraph results["結果を使う"]
    N38["moveSolved_tied"]
    N39["0892_i5_moveSolved"]
    N40["0893_i2_solvedBefore_flows"]
    N41["0893_i3_solvedBefore_ids"]
    N42["0893_i4_solvedBefore_pages"]
  end
  subgraph rounds["周を重ねる（IntervalReuseRounds.lean）"]
    N43["solvedBefore_validHead"]
    N44["solveFrom_validHead"]
    N45["solveStep_validHead"]
    N46["solveIntervals_validHead"]
    N47["solveWith_read"]
    N48["solveIntervals_read"]
    N49["rounds_validHead"]
    N50["rounds_shortfalls"]
  end
  subgraph examples["例と反例（IntervalReuseExamples.lean）"]
    N51["oneByOne_wellBehaved"]
    N52["oneByOne_solves"]
    N53["waits_wellBehaved"]
    N54["not_solveWith_sameState"]
    N55["not_solvedBefore"]
    N56["not_solveFrom_sound"]
    N57["not_solveIntervals"]
    N58["not_solveIntervals_valid"]
  end
  subgraph refuted["設計の命題のうち偽のもの"]
    N59["0892_i1_solveWith_sameState (sorry)"]
    N60["0893_i1_solvedBefore (sorry)"]
    N61["solveFrom_sound (sorry)"]
    N62["0893_i1_solveIntervals (sorry)"]
    N63["0893_i1_solveIntervals_valid (sorry)"]
  end
  H1 -.-> N19
  H2 -.-> N18
  N2 --> N3
  N11 --> N13
  N11 --> N14
  N14 --> N15
  N2 --> N17
  N16 --> N17
  N17 --> N18
  N20 --> N21
  N3 --> N23
  N12 --> N24
  N18 --> N25
  N19 --> N25
  N21 --> N25
  N24 --> N25
  N25 --> N26
  N3 --> N27
  N25 --> N27
  N22 --> N28
  N23 --> N28
  N22 --> N29
  N27 --> N30
  N28 --> N30
  N29 --> N30
  N26 --> N31
  N27 --> N31
  N26 --> N32
  N28 --> N32
  N26 --> N33
  N29 --> N33
  N26 --> N34
  N30 --> N34
  N34 --> N35
  N26 --> N36
  N30 --> N37
  N36 --> N37
  N15 --> N38
  N37 --> N38
  N6 --> N39
  N38 --> N39
  N5 --> N40
  N5 --> N41
  N5 --> N42
  N5 --> N43
  N38 --> N43
  N6 --> N44
  N43 --> N44
  N44 --> N45
  N45 --> N46
  N35 --> N47
  N45 --> N48
  N47 --> N48
  N46 --> N49
  N48 --> N50
  N49 --> N50
  N53 --> N54
  N53 --> N55
  N53 --> N56
  N53 --> N57
  N53 --> N58
  classDef sorry fill:#fdd,stroke:#c00
  class N59,N60,N61,N62,N63 sorry
```

偽だった命題を使う証明は無い。
そのため、`sorry` はほかの定理に広がっていない。

## 仮定と採用理由

Lean の中の仮定は、`WellBehaved g` の二つだけである。
どちらも、ページを置く処理 `g` が返す値についての仮定で、同変性そのものではない。

| 名前 | 命題 | 採用理由 |
| --- | --- | --- |
| H1 `Forward` | `g` の返すページ（状態、閉じた段、本文の行数、空き行、最後に埋めたページ）は、始めのページより前にならない。始めより前のページから待つ禁則は、始めから待っていたものである。 | `sPage` は増えるだけで（`State.hs:292`、`440`、`523`）、閉じる段は今のページのものである（`State.hs:418`）。これが無いと、閉じた段の古いページ番号との大小が、二つの周で違いうる。 |
| H2 `NoNewIds` | 流れにも状態にも番号が無いとき、`g` の返す値にも番号が無い。 | 番号が一つも無いと基準の番号を決められず、`g` が番号を作り出すと、ずらした結果と合わなくなる。実装の番号は、流れの番号か、それに定数を足したもの（`State.hs:510` の `i + 1`）だけである。 |

この二つは満たせる仮定である。
番号、ページの偶奇、送った図のページ、d を読む `oneByOne` が二つとも満たすことを、`oneByOne_wellBehaved` で示した。
`oneByOne_solves` は、その探索が 3 ページを進み、番号とページをずらすと結果もずれることを示す。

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
- `SolvedSame`、`Valid`、`IntervalSame`: 結果が `samePlacing` で同じとみなされること、残した区間の結果が解き直した結果とそうみなされること。
- `ReadSame`、`IntervalRead`: d が等しく、ページを置く処理が状態から読む部分が等しいこと。
- `closedIn`: 最後に閉じた段が、その区間の中で閉じたか。`moveSolved` がこの値で場合を分ける。
- `ValidHead`: `Valid` に、`closedIn` が解き直した結果と等しいことを足したもの。
- `Tracked`: `NodeMoved` に、最後に閉じた段が、両方とも始めの状態のものか、両方とも区間の中で閉じたものかを足したもの。
- `Rounds`: 空の列から始めて、周を何度か重ねて残った区間の列。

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
| `root_adr0892_i5_moveSolved` | `movedBy` が m を返すとき、`moveSolved` の結果は解き直した結果と区別できない | [ADR 0892](../../docs/adr/0892-search-page-breaks-once-per-page-and-in-parallel.md) の I5 |
| `root_adr0893_i2_solvedBefore_flows`、`_i3_…_ids`、`_i4_…_pages` | 使うのは条件を満たすときだけ | I2、I3、I4 |
| `heads_of_read`、`read_of_sameState`、`sameState_of_read` | 読む部分の等しさと、最後に閉じた段、`sameState` の関係 | `samePlacing` と `readPart` をつなぐ |
| `read_stepped` | ページを置いた後も、読む部分は k と m だけずれる | 段を閉じなかったページの扱い（H1 を使う） |
| `expand_rel`、`pruneLayer_rel`、`pickWinner_rel`、`solveLayers_rel` | ページを置いても保たれる関係なら、探索の全体で保たれる | `NodeMoved` と `Tracked` の両方に使う |
| `solveGridInterval_tracked` | 探索の結果は `Tracked` | 最後に閉じた段を追う |
| `moveSolved_tied` | 前の周か仮の状態の結果を `moveSolved` で移すと、解き直した結果と読む部分と `closedIn` が等しい。元が `SolvedSame` なら結果も `SolvedSame` | 一つの区間の結論の中心 |
| `solvedBefore_validHead`、`solveFrom_validHead`、`solveStep_validHead` | 前の周から使った結果は `ValidHead` | I1（一つの区間） |
| `solveIntervals_validHead` | 返した区間はすべて `ValidHead` | 次の周の前提 |
| `solveIntervals_read` | 前の周と仮の状態を渡した列は、渡さない列と `IntervalRead` で、短縮の表が等しい | I1（区間の列） |
| `rounds_shortfalls` | `Rounds` な列を渡しても、ページごとの d と短縮の表は渡さないときと等しい | 結論。前の周についての仮定が残らない |

## 設計の命題のうち偽だったもの

次の 5 個は、H1 と H2 だけでは偽である。
反例は `IntervalReuseExamples.lean` にあり、`#eval` で動く。
反例のページの置き方 `waits` は H1 と H2 を満たす（`waits_wellBehaved`）。
5 個の命題は設計のまま `by sorry` で残した。

| 命題 | 否定の定理 | 原因 |
| --- | --- | --- |
| `root_adr0892_i1_solveWith_sameState` | `not_solveWith_sameState` | A |
| `root_adr0893_i1_solveIntervals` | `not_solveIntervals` | A（B でも偽になる） |
| `root_adr0893_i1_solvedBefore` | `not_solvedBefore` | B |
| `solveFrom_sound` | `not_solveFrom_sound` | B |
| `root_adr0893_i1_solveIntervals_valid` | `not_solveIntervals_valid` | B |

### 原因 A: 区間の終わりに禁則が待つ

`samePlacing` は、禁則が待たず、両方の最後に閉じた段が前のページにあれば、その段が違っても同じとみなす。
そこから、段を閉じず、禁則を待たせたまま区間を終えるページの置き方があると、終わりの状態では段まで比べるので、同じとみなされない。
d と、ページを置く処理が読む部分は等しいままである。

Haskell では起きない。
`stepOnePageGrid` は、区間を終えるときに `sNoBreak` を必ず空にする（`Paginate.hs:1916-1919` と `1920-1928`）。
モデルの `Placer` は任意の関数で、H1 と H2 はこのことを言わない。
仮に起きても、結果は「同じとみなさない」側に倒れ、d は変わらない。

### 原因 B: `Valid` が緩い

`moveSolved` は、最後に閉じた段が区間の中で閉じたかどうかで、段の選び方を変える。
`Valid` は、この点で解き直した結果と食い違う区間も許す。
反例の区間は、最後に閉じた段が状態より後ろのページにある始めの状態と、この食い違いを組み合わせたものである。

Haskell では起きない。
閉じる段のページは、そのときの `sPage` であり（`State.hs:292`、`418`、`437`、`522`）、探索の中で `sPage` は増えるだけである。
また、`solveIntervals` が返す区間には、この食い違いが無い（`solveIntervals_validHead`）。

### 直し方の案

- 案 1: 結論を `SolvedSame` から `ReadSame` に、`Valid` を `ValidHead` に変える。仮定は増えない。`IntervalReuseRounds.lean` に証明がある。
- 案 2: 仮定 H3「区間を終えるとき、禁則は待たない」を足し、`Valid` を `ValidHead` に変える。結論は `SolvedSame` のままにできる。

どちらも、結論を弱めるか仮定を足すことに当たるので、この文書では決めない。

## 設計からの変更

- 設計の 35 個の命題と、`IntervalReuseModel.lean` の定義は変えていない。
- 偽だった 5 個は証明せず、反例を足した。
- 設計に無かった `IntervalReuseRounds.lean` を足した。H1 と H2 のほかに仮定を足さずに示せる形で、I1 を述べ直したものである。
- `expand`、`pruneLayer`、`pickWinner`、`solveLayers` の補題は、`NodeMoved` に限らず、ページを置いても保たれる関係について示した。最後に閉じた段を追うのに、同じ証明を使うためである。
- `NodeMoved` の最後の条件（最後に閉じた段）は、`Moved` から導ける（`heads_of_read`）。定義は設計のまま残した。

## 証明が前提に置いたこと

- Lean の公理: `propext`、`Classical.choice`、`Quot.sound` だけである。自分で足した公理、`native_decide`、`partial` は無い。
- 残る `sorry`: 5 個。偽だった命題だけで、ほかの定理は使わない。
- 仮定: H1 `Forward` と H2 `NoNewIds`。
- 手で写した定義は、「Lean の定義と Haskell の関数の対応」の表のすべてである。関数の `file:line` と、省いたものも表にある。`readPart`、`baseOf`、`view` は写しではなく、監査で読んだ範囲を定義にしたものである。
- Haskell との対応: K1 から K8。内容は「仮定と採用理由」の節の表にある。証明はこれらを確かめない。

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
| `sPage`（104） | ページ | `page` | 読む | 見ない |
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

次のことが Lean で保証される。
`view` だけを読み、H1 と H2 を満たすどのページの置き方でも、ページごとの d と短縮の表は、前の周を渡さないときと等しい。
各区間の終わりの状態は、ページを置く処理が読む部分で等しい。
この性質は、周を何度重ねても続く。
前の周は、同じモデルで解いた周であり、`Env` とページの置き方は周をまたいで同じとする。
`rounds_shortfalls` は、前の周を使った探索が `fuel` 以内に結果を返した場合について述べる。
このとき、前の周を使わない探索も結果を返すことは示した。

次のことは保証されない。

- 終わりの状態が `samePlacing` で同じとみなされること。H1 と H2 だけでは偽である。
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
