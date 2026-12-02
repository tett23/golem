# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版のループが読む先頭 id と番号を振った流れ

## 対象と範囲

この文書は、[図版の実行が返す表と図版の後の単位](0352-jobs-runs-after-dependencies.md) で残した表だけの前提を、番号を振った流れの写しから導く。
前提は、ループが表から読む先頭 id `nextFirst` についての五つの等式（`hstart`、`hitem`、`houtside`、`hrest`、`hafter`）と、ループを始める表とカーソルでの不変条件 `h0` と、実行の土台の図版の id が図版の先頭 id（`ownerFirst`）に等しいこと `hid` である。
基準は `9e69e59e9d44933d215ba3ef9d1bb8b17dc6b511` と、この文書と同じ変更に含める `JobsRunsGuard.lean` と `JobsRunsFlow.lean` である。
Lean 4.7.0 で、公開定理 68 本（`JobsRunsGuard.lean` の 4 本と `JobsRunsFlow.lean` の 64 本）の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`EngineRun`、`EngineRun.Ok` は [表の不変条件のもとの脇の段落](0352-jobs-runs-next-dependencies.md) の、`EngineRun.after` は [図版の実行が返す表と図版の後の単位](0352-jobs-runs-after-dependencies.md) の、`jobsFromT` と `engineJobsT` は [図版の実行の間で表を渡すループ](0352-jobs-runs-outer-dependencies.md) の、`classifiedParts` と `CountSlot` は [単位の分類と採番 prefix](0352-classified-prefix-dependencies.md) の、`unitContributions` は [図版の前の単位の寄与](0352-prior-unit-counts-dependencies.md) の定義に従う。

以前の定理 `root_adr0352_i5_engine_jobsFromT_after` は、五つの等式を、どの図版とどの `prior` についても求めていた。
本体の流れでは、回り込みの図版は `FWrapped` の流れを置く。
しかし図版 `job` が `prior` より前にあるとき、`remainingKeyed prior done` の中に `job` の `FWrapped` がないので、`hstart` は成り立たない。
`job` が回り込みの図版でないときも、`hafter` は成り立たない。
そこでこの文書は、まずループの不変条件に残る図版の列を見せて、等式をループが実際に読む図版についてだけ求める形に直す。
次に、本体の `numberComposedFlow` と、`causalFreeFlow` の `jobsFrom` と `itemJobs` が流れを読むところの写しを定め、その上で等式を定理にする。

## ループが残る図版を見る形

`JobsRunsGuard.lean` は、[図版の実行の間で表を渡すループ](0352-jobs-runs-outer-dependencies.md) の `JobsStepsT` の不変条件に、残る図版の列を引数として足した `JobsStepsG` を定める。
`A t prior done jobs n` は図版のループを始めるところで、`H t prior done job rest n` は図版 `job` の実行を始めるところで成り立つ。
`n` は、そこでのカーソルの本文の数である。
`jobs` と `rest` は、そこで残る図版の列である。
リスト項目の欄 `inItem` は、前の図版 `prior` と次の図版が同じ項目に属することを前提に受け取る。
欄 `itemRest` は、`prior` が項目に属することと、次の図版が項目の外にあることを受け取る。

この形のもとで、ループの定理は、残る図版の列についての条件 `G prior done jobs` を運ぶ。
`G` は、図版から後の図版へ（`gnext`）、項目の最後の図版から項目の後の図版へ（`gend`）移ることだけを求める。
表だけの等式と実行の前提 `EngineRun.Ok` は、`G prior done (job :: later)` が成り立つところでだけ求める。

## 流れの写し

`JobsRunsFlow.lean` は、番号を振った流れの写しを `FlowModel` として定める。
`FlowModel` は、単位の分類（`slots`、`ClassifiedPrefix` の `CountSlot`）、分類に使う表のキー（`shape`）、流れの最初の id（`next`）、単位のリスト項目（`keyOf`、本体の `itemOwners` の外側の項目）、単位が流れに置く流れ（`emit`）を持つ。

- `counts t` は、表 `t` での各単位の寄与で、`classifiedParts` の分類に `unitContributions` を当てたものである。
- `flow t` は `emitFlows` で、単位 `i` が、その最初の id `n` と寄与 `c` で `emit t i n c` を置き、その流れに単位の項目を添えた列である。本体の `numberComposedFlow` の `foldl stepFiles` に当たる。
- `firstOf t j` は単位 `j` の最初の id（`bUnitFirsts`）で、`Wr j` は単位 `j` が脇の段落の行を数える回り込みの図版であることである。
- `remaining`、`beforeJob`、`inside`、`outside`、`rest` は、本体の `remainingKeyed`、`jobsFrom` と `itemJobs` の `break`、項目の中と外の流れ、項目の残りの写しである。
- `nextFirst t prior done` は、流れの最後の行の次の id から、`remaining` が残す流れの行の数を引いた値である。流れの id は単位から単位へ続くので、これは残る流れの最初の id である。
- `run job call` は、図版 `job` の `EngineRun` で、前の単位を `classifiedParts` の先頭 `job` 個とする。

写しが単位に求める条件は、`FlowModel.Ok` の三つである。
`text` は、単位が置く流れの行が、最初の id から寄与の数だけ続く id であることである。
`head` は、単位の流れが `FContinued` で始まらないことである。
`wrapped` は、回り込みの図版が `FWrapped` を一つ置き、脇の行が残るときだけその後に `FContinued` を一つ置くことで、本体の `numberFigure` の形である。

## 定理と公理

公開定理のうち次の十一が主な結果である。
`JobsRunsGuard.lean` の定理の完全名は `JobsRunsGuard.` を、`JobsRunsFlow.lean` の定理の完全名は `JobsRunsFlow.FlowModel.`（最後の一つは `JobsRunsFlow.`）を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `I5_jobsFromT_stepsG` | [JobsRunsGuard.lean 93 行](../../experiments/pagination-proof/JobsRunsGuard.lean#L93) | `JobsStepsG` のもとで、`jobsFromT` は各ピースの行と図版を一度ずつ順に置く。 |
| `root_adr0352_i5_engine_jobsFromT_afterG` | [JobsRunsGuard.lean 227 行](../../experiments/pagination-proof/JobsRunsGuard.lean#L227) | `root_adr0352_i5_engine_jobsFromT_after` の五つの等式と `ok` を、`G` が成り立つところでだけ求める形にした定理である。 |
| `root_adr0352_i5_flow_h0` | [JobsRunsFlow.lean 546 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L546) | 流れの初めで、ループが読む先頭 id は流れの最初の id である。 |
| `root_adr0352_i5_flow_after` | [JobsRunsFlow.lean 551 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L551) | `hafter`。回り込みの図版の後で、ループが読む先頭 id は、その図版の実行の `after` である。どの表でも成り立つ。 |
| `root_adr0352_i5_flow_start` | [JobsRunsFlow.lean 710 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L710) | `hstart`。項目の外の図版（`itemOf job = none`）の id は、ループが読む先頭 id と、図版の前の流れの行の数の和である。図版が `prior` より後にあり、`done` の項目の外にあることを前提とする。 |
| `root_adr0352_i5_flow_outside` | [JobsRunsFlow.lean 741 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L741) | `houtside`。項目の中の図版（`itemOf job = some key`）について、項目の前の流れと、項目の中で図版の前の流れを分けて足す。 |
| `root_adr0352_i5_flow_item` | [JobsRunsFlow.lean 788 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L788) | `hitem`。項目の二つ目以降の図版について、前の図版との間の流れがすべて項目に属するので、`inside` は間の流れの全体である。単位の項目が連続していること（`hcont`）を前提とする。 |
| `root_adr0352_i5_flow_rest` | [JobsRunsFlow.lean 818 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L818) | `hrest`。項目の後でループが読む先頭 id は、項目の最後の図版の後の先頭 id と、項目の残りの行の数の和である。前提はない。 |
| `gend` | [JobsRunsFlow.lean 857 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L857) | 項目を出た後の図版が、どれも項目の外にある。`itemOf` が `keyOf` に等しいか常に `none` であることと、`hcont` を前提とする。 |
| `run_ok` | [JobsRunsFlow.lean 882 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L882) | `EngineRun.Ok` の `earlier` を、分類の先頭 `job` 個の所有者の範囲から導く。`figure`、`hold`、`size` は前提のまま受け取る。 |
| `root_adr0352_i5_flow_jobsFromT` | [JobsRunsFlow.lean 906 行](../../experiments/pagination-proof/JobsRunsFlow.lean#L906) | 流れの写しの上で、増える順に並んだ回り込みの図版の列を流れの初めから実行するループは、各ピースの行と図版を一度ずつ順に置く。 |

最後の定理には、五つの等式、表とカーソルの不変条件 `h0`、`hid`、`EngineRun.Ok` の `earlier` が前提として残らない。
残る前提は次のとおりである。

- 写しの条件: `mok`（`FlowModel.Ok`）、`hkey`、`hcont`、`hret`（`retain` が行を変えないこと）。
- 実行の土台 `base` が写しの表と id と前の流れを使うこと: `htable`、`hident`、`hpre`。
- `run_ok` が受け取る三つ: 図版の種類 `hfig`（`figure`）と、呼び出しの `callHold`（`hold`）と `callSize`（`size`）。
- 図版の列とカーソル: `hinc`（図版が増える順に並ぶこと）、`hjobs`（どれも回り込みの図版であること）、最初のカーソルの本文の数が流れの最初の id に等しいこと（`h0` という名前の前提だが、表の不変条件ではない）。
- 以前から残る実行の前提: `compose`、`fallback`、`hold`、`stanzaNext`、`controls`、`typed`、`hpos`。

ほかの公開定理は、上の証明で使う補題である。
`locate`、`locate_flow`、`locate_after` は、回り込みの図版で流れを `break` した前後が、その前の単位とその単位からの流れであることを示す。
`afterWrapped_flow` は、図版の後に `remainingKeyed` が残すのが後の単位の流れであることを、`at_wrapped` は、残る流れの中の回り込みの図版の id が、ループの読む先頭 id と前の流れの行の数の和であることを示す。

`#print axioms` の結果では、68 本のどれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` のほかに依存しない。
13 本は `propext` だけに、1 本は `propext` と `Quot.sound` に、4 本はどの公理にも依存しない。
二つのファイルに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  JG[I5_jobsFromT_stepsG] --> ESG[engine_jobsFromT_stepsG]
  ESG --> EAG[engine_jobsFromT_afterG]
  RA[JobsRunsAfter.root_adr0352_i5_engine_runAtT_after] --> EAG
  LF[locate_flow] --> AW[afterWrapped_flow]
  AW --> FA[flow_after]
  AW --> LA[locate_after]
  LA --> FD[found]
  FD --> FS[flow_start]
  FD --> FO[flow_outside]
  FD --> FI[flow_item]
  AT[at_wrapped] --> FS
  AT --> FO
  AT --> FI
  EAG --> FJ[flow_jobsFromT]
  FS --> FJ
  FO --> FJ
  FI --> FJ
  FA --> FJ
  FR[flow_rest] --> FJ
  H0[flow_h0] --> FJ
  GE[gend] --> FJ
  OK[run_ok] --> FJ
```

## 検証と再現

[JobsRunsFlowBoundary.lean](../../experiments/pagination-proof/JobsRunsFlowBoundary.lean) は、十三の単位の流れについての閉じた比較 22 件（うち対照 2 件）と、`decide` で確かめる例 3 件を持ち、手元で約 1 秒で終わる。
流れは id 10 から始まり、図版 1 は 2 行と 0 行の段落 2 と 3 を、単位 4 から 10 のリスト項目（`keyOf` が `some 7` を返す項目）の中の図版 5 は 3 行の段落 6 を、同じ項目の図版 8 は 1 行の段落 9 を持ち、項目の後の図版 11 は脇の段落を持たない。
比べる値は、ループを始める先頭 id、四つの図版の id と前の流れ、各図版の後の先頭 id、項目の残りと項目の後の先頭 id、段落 2 に 5 行を入れた表での値である。
期待値は、`numberComposedFlow` と `remainingKeyed` の振る舞いから別に書き、`#eval` で比べる。
一つ目の対照は、回り込みの図版だけを落として `FContinued` を残すと、図版 1 の後の先頭 id が 13 になることを示す。
二つ目の対照は、項目を出た後に項目の残りを落とさないと、先頭 id が 23 のままであることを示す。

`JobsRunsFlow.lean` に入れた六つの変異は、すべて定理の証明で失敗した。
`remainingKeyed` が図版の後の `FContinued` を残す変異、終えた項目を落とさない変異、単位ごとに id を一つ飛ばす変異、項目の最初の図版が前の流れの全体を項目の中とする変異、単位の最初の id がその単位の寄与を含む変異、`G` が終えた項目の条件を持たない変異である。
変異ごとに定理と補題を消したファイルを作り、定義だけをコンパイルして境界を動かすと、`G` の変異を除く五つを境界も拒否した。
`G` は定理の中だけで使うので、その変異は境界の値を変えない。
`JobsRunsGuard.lean` に入れた三つの変異（`itemRest` が次の図版の条件を受け取らない、実行の後の不変条件が実行した図版を残る列に残す、`inItem` が前の図版の項目を受け取らない）も、すべて証明で失敗した。

本体との一致は、写した十三行が Flow.hs にそのまま一度ずつあることを [check-jobs-runs-flow-shape.sh](../../experiments/pagination-proof/check-jobs-runs-flow-shape.sh) で確かめる。
十三行は、`stepFiles` の畳み込み、`numberFigure` が置く `FWrapped` と `FContinued`、`remainingKeyed` の六行、`isWrapped`、`jobsFrom` の `break`、`inside` と `outside`、`itemJobs` の `rest` である。
本体に一時的に入れた四つの変異は、この検査がすべて拒否した。
`FContinued` の後を空にする変異、終えた項目を `takeWhile` で残す変異、`outside` を項目の前の流れの全体にする変異、`FContinued` を `FParagraph` にする変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsGuard.olean experiments/pagination-proof/JobsRunsGuard.lean
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsFlow.olean experiments/pagination-proof/JobsRunsFlow.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsFlowBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-flow-shape.sh
```

## 写しの範囲

写しは、本体と次の四点で異なる。

- 単位の分類は、表 `t` ではなく固定の表 `shape` のキーを読む。本体は今の表 `built` のキーを読むが、実行は表の値だけを置き換える（`adjustBeside`）ので、ループが渡す表のキーは最初の表のキーと同じである。ただし、このことはまだ定理にしていない。
- 項目の二つ目以降の図版の前の流れは、本体では `break` が返す全体で、写しでは `inside` である。二つの図版の間の単位がすべて項目に属するとき（`hcont`）、二つは等しい。
- `retain`（本体の `markBookParts`）は、行を変えない関数として受け取る。
- 単位が置く流れ（`emit`）と単位の項目（`keyOf`）は入力で、本体の `numberUnit` の全分岐と `itemOwners` を書き写したものではない。`FlowModel.Ok` の三つの条件と `hcont` は、本体からまだ導いていない。

## 証明の穴と残る接続

「定理と公理」の節のとおり、公理の依存に証明の穴は現れなかった。
表だけの五つの等式、`h0`、`hid`、`EngineRun.Ok` の `earlier` は、流れの写しの定理になった。
残る前提は次のとおりである。

- 各実行の `typed`。ループの不変条件 `A` は表を見るので、`EngineRun.InvAfter` が運ぶ `typed` を実行が返す表について取り出し、ループで運べば導ける見込みである（未確認）。分類が読む `shape` を最初の表にするための、キーが変わらないことも同じ形で運ぶ。
- `EngineRun.Ok` の `figure`、`hold`、`size` と、`compose`、`fallback`、`stanzaNext`、`controls`、`hpos`。
- 写しの条件（`FlowModel.Ok`、`hkey`、`hcont`、`retain`）と、`base` が写しを使うこと（`htable`、`hident`、`hpre`）。
