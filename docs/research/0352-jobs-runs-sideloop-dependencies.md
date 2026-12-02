# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 本体のキーで回すループ

## 対象と範囲

この文書は、[自由な配置の `FContinued` の所有者](0352-jobs-runs-side-dependencies.md) で残した二つのことを扱う。
一つ目は、写しのループの不変条件 `G` が、回り込みの図版がすべてループの図版であることを運ばないという写しの欠陥である。
二つ目は、ループが図版の前の流れと項目の残りを写しのキーで求めていたことである。
基準は `d9e3a623096364dfd4b2244d42f0250b3db408f9`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsSideLoop.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`G`、`rekey`、`sideFlow`、`sd`、`SameW`、`CA`、`inside`、`outside`、`remainingOn`、`beforeOn`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は二つある。
第一に、ループの不変条件に、前の図版より後の回り込みの図版がどれも残りの図版であることを足した `GW` を定め、`GW` と `hsdW`（後で定める）のもとで `sideFlow` と写しの流れが図版の前で同じ流れを持ち、同じ行を残すことを示した。
第二に、図版の前の流れ、項目の外の流れ、項目の残りを本体のキー `rekey (sideFlow m sd t)` で求めるループで、`root_adr0352_i5_side_values_inputs` と同じ結論を示した。

## 写しの欠陥と本体の `jobs`

前の文書の境界の比較は、ループの図版でない回り込みの図版が間にあると、`sideFlow` と写しが残す行が違うことを示した。
写しの `G` は残りの図版が回り込みの図版であることだけを運び、その逆を運ばないので、この状態を除けなかった。

しかし、本体ではこの状態は起きない。
本体の `jobs` は、除外の領域を持ち、診断のない図版のすべてである（[5121 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5121)）。
`numberFigure` が `FWrapped` を出すのも、除外の領域を持ち、診断のない図版である（[4822 行から 4828 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4822-L4828)）。
`causalFreeFlow` は、この `jobs` の全体を受け取る（[5164 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5164)）。
そこで、写しの回り込みの図版がどれも `jobs` にあること（`hall`）を前提とし、`check-jobs-runs-sideloop-shape.sh` で、`jobs` の定義、`causalFreeFlow` に渡す行、`numberFigure` の条件の三行（4822 行、4827 行、4828 行）の五行を固定した。
写しの `Wr`（番号付けが回り込みの図版として数える単位）と本体の `FWrapped` の一致は、前の文書までと同じく `Classified` の前提に置く。

`GW prior done jobs` は、`G` に次の二つを足した不変条件である。

- 前の図版 `prior` より後の回り込みの図版は、どれも残りの図版 `jobs` にある。
- 終えた項目 `done` は、前の図版の項目である（前の文書までの `hdone`）。

ループが次の図版へ進むとき（`gwnext`）と、項目を終えるとき（`gwend`）に、`GW` は保たれる。
最初の表では、`hinc`、`hjobs`、`hall` から `GW none none jobs` が成り立つ。

## `sideFlow` と写しの一致

`sideFlow` と写しの流れは、各流れに単位の番号を付けた列 `tagged` から、キーの読み方だけを変えて作った列である（`flow_tagged`、`side_tagged`）。
写しは単位の項目を読み、`sideFlow` は流れの位置の単位の項目を読む。
二つが違うのは、`sd t i` が `i` でない単位 `i` の `FContinued` だけである。

`root_adr0352_i5_sideloop_left` は、`GW prior done (job :: later)` と、`sd t i` が `i` でない単位は回り込みの図版であること（`hsdW`）のもとで、二つのことを示す。
一つは、図版 `job` の前の流れ（`beforeOn`）が、`sideFlow` と写しで流れとキーまで等しいことである。
もう一つは、`remainingOn` が残す行が等しいことである。

証明は次のとおりである。
前の図版の後の列は、図版 `job` の前の単位の流れ `U`、図版の `FWrapped`、その後の流れに分かれる（`tag_split`）。
`U` の単位は前の図版より後で `job` より前なので、`GW` からどれも回り込みの図版でなく、`hsdW` から二つのキーは `U` で等しい。
図版の `FWrapped` は `FContinued` でないので、そのキーも等しく、`G` から終えた項目のキーとは違う。
そのため、終えた項目の流れを落とす `dropWhile` は二つの列で同じところで止まる（`left_same`）。

## 本体のキーで回すループ

本体の `jobsFrom` と `itemJobs` は、図版の前の流れ、その `inside` と `outside`、項目の残りを、`remainingKeyed` の列から求める（[5342 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5342)、[5346 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5346)、[5347 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5347)、[5363 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5363)、[5368 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5368)）。
`preK`、`beforeK`、`restK` は、これらを任意のキーの列 `M` から求める関数である。
`nextK` は、ループが読む最初の id を `M` から数える関数で、ループの計算には現れず、証明の不変条件だけが使う。
ループの写しはこれらに `M = rekey (sideFlow m sd t)` を与え、図版の実行に渡す流れは `engineBaseK` の `pre` に置く。

この列での値は、写しの値と同じ行を持つ。

- `next_none` と `next_side`: 最初の id は写しの `nextFirst` に等しい。`done` がないときは `SameW` だけから、あるときは `GW` のもとで、`root_adr0352_i5_side_remaining` と `root_adr0352_i5_sideloop_left` から導く。
- `pre_text` と `outside_text`: `preK` と `beforeK` は写しの `pre` と `before` と同じ行を持つ。
- `rest_next`: `restK` の行の数は、任意の列で、項目を終える前と後の最初の id の差である。

図版の実行に渡す流れは、本体のキーでは写しと違いうる。
`itemOwners` は、項目のない単位と項目の単位の間にある空き（`FSpace`）に所有者を与えないので、`inside` はこの空きを含まず、空きは `outside` に入る。
写しのキーでは、空きはそれを出した単位の項目を持ち、`inside` に入る。
境界の比較はこの違いを示し、定理はこの違いのもとでも行が同じことを使う。

`root_adr0352_i5_sideloop_keys` は、`JobsRunsKeys.lean` の `root_adr0352_i5_engine_jobsFromT_keysG` に、不変条件 `GW` と最初の id `nextK` を与えて、`root_adr0352_i5_flow_jobsFromT_keys` と同じ結論を本体のキーのループで導く。
`root_adr0352_i5_sideloop_values_inputs` は、これに `root_adr0352_i5_side_jobsFrom` の判断を合わせ、ループの判断と流れのすべてを本体のキーで求めるループで、`root_adr0352_i5_side_values_inputs` と同じ `PieceSteps` を導く。
前の文書の前提 `hlast` は、`hsdW`、`Classified` と `root_adr0352_i5_side_last` から導いたので、前提から外れた。

## 定理と公理

完全名は、`JobsRunsSideLoop.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_sideloop_left` | [JobsRunsSideLoop.lean 281 行](../../experiments/pagination-proof/JobsRunsSideLoop.lean#L281) | `m.Ok`、`hsdW`、`GW prior done (job :: later)` のもとで、`sideFlow` と写しの流れは、図版 `job` の前の流れが等しく、`remainingOn` の行が等しい。 |
| `root_adr0352_i5_sideloop_keys` | [JobsRunsSideLoop.lean 495 行](../../experiments/pagination-proof/JobsRunsSideLoop.lean#L495) | `root_adr0352_i5_flow_jobsFromT_keys` の前提に `hsd`、`hgap`、`hlast`、`hsdW`、`hall` を足し、`hpre` を `preK` にしたもとで、`beforeK` と `restK` を使うループは `PieceSteps` を満たす。 |
| `root_adr0352_i5_sideloop_values_inputs` | [JobsRunsSideLoop.lean 621 行](../../experiments/pagination-proof/JobsRunsSideLoop.lean#L621) | `root_adr0352_i5_side_values_inputs` の前提から `M` と `hM` を除き、`hsd`、`hgap`、`hsdW`、`hall` を足したもとで、判断、`engineBaseK`、`beforeK`、`restK` を本体のキーで求めるループは `PieceSteps` を満たす。 |

`#print axioms` の結果では、三つの定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存し、`check.sh` はこの出力がほかの公理に依存しないことを確かめる。
`JobsRunsSideLoop.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。
図は主な依存だけを示す。

```mermaid
flowchart LR
  TS[tag_split] --> SL[sideloop_left]
  LS[left_same] --> SL
  SL --> NS[next_side]
  SR[JobsRunsSide.side_remaining] --> NS
  SL --> PT[pre_text]
  SB[JobsRunsSide.side_before] --> PT
  SL --> OT[outside_text]
  SB --> OT
  NS --> SK[sideloop_keys]
  NN[next_none] --> SK
  PT --> SK
  OT --> SK
  RN[rest_next] --> SK
  KG[JobsRunsKeys.engine_jobsFromT_keysG] --> SK
  SK --> SV[sideloop_values_inputs]
  JF[JobsRunsSide.side_jobsFrom] --> SV
  LA[JobsRunsSide.side_last] --> SV
```

## 検証と再現

[check-jobs-runs-sideloop-shape.sh](../../experiments/pagination-proof/check-jobs-runs-sideloop-shape.sh) は、Flow.hs の十三行が一度ずつあることを確かめる。
十三行は、`jobs` の定義とそれを `causalFreeFlow` に渡す行、`numberFigure` が `FWrapped` を出す条件の三行、`jobsFrom` と `itemJobs` が `remainingKeyed` から図版の前の流れ、`inside`、`outside`、項目の残りを求めて使う八行である。

[JobsRunsSideLoopBoundary.lean](../../experiments/pagination-proof/JobsRunsSideLoopBoundary.lean) は、手で与えた単位の列を `#eval` で比べる。
期待値は、`remainingKeyed`、`itemOwners`、`besideFirsts` の規則から手で書いた。

- 項目 1 の回り込みの図版が二つあり、二つ目の図版の `FContinued` を項目 2 の脇の段落が持つ列で、二つ目の図版がループの図版でないと、一つ目の図版で項目を終えた後に残る行は、写しで行 5 だけ、`sideFlow` で行 4 と 5 である。この状態は `GW` を満たさない。
- 同じ列で二つ目の図版がループの図版なら、一つ目の図版の後から二つ目の図版の前の流れは二つの列で等しく、二つ目の図版で項目を終えた後に残る行は、写し、`sideFlow`、その `rekey` で行 5 だけである。最初の id は写しと本体のキーの列で 5 で、項目の残りはどちらでも空である。
- 項目のない段落、項目 1 の空きと段落、項目 1 の回り込みの図版の列で、写しの `inside` は空きと段落、本体のキーの `inside` は段落だけで、空きは `outside` に入る。どちらも行は同じである。

Lean に手で入れた十の変異は、すべて証明で失敗した。

- `GW` から回り込みの図版がすべて残るという条件を除く変異、終えた項目の条件を除く変異。
- `preK` が `inside` でなく前の流れの全体を渡す変異、`beforeK` が `outside` でなく `inside` を渡す変異、`restK` が項目の流れを落とす変異、`nextK` が終えた項目を読まない変異。
- `sideloop_left` から `hsdW` を除く変異、`tag_side` が流れの位置でなく単位の項目を読む変異、`left_same` から終えた項目の条件を除く変異、`sideloop_keys` から `hall` を除く変異。

Flow.hs に一時的に入れた八つの変異は、`check-jobs-runs-sideloop-shape.sh` がすべて拒否した。
変異は、`jobs` から除外の領域の条件を除くもの、診断のある図版を `jobs` に入れるもの、`causalFreeFlow` に最初の図版だけを渡すもの、診断のある図版にも `FWrapped` を出すもの、`inside` を前から取るもの、項目の残りを終えた項目の後から取るもの、項目の後で終えた項目を渡さないもの、`outside` を保持しないものである。
変異の後に Flow.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsSide.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsSideLoop.olean experiments/pagination-proof/JobsRunsSideLoop.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsSideLoopBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-sideloop-shape.sh
```

## 残る前提

`sideFlow` の前提は、`hsd`、`hgap`、`hsdW` と、`sd t i` が `FContinued` の最初の行を持つ脇の段落であることが残る。
`hgap` は、図版と脇の段落の間の単位が流れを出さないという前提である。
`besideParagraphs` が脇の段落、その間の制御、その間の空きだけを取ることと、読み飛ばす制御が `numberOther` で流れを出さないことは、どちらも未確認である。
`hall` は Flow.hs の五行の検査で固定したが、写しの `Wr` と本体の `jobs` の一致を写した関数から導く定理はない。

`itemJobs` は、同じ項目の次の図版の実行に、前の流れの全体を渡す（[5365 行](https://github.com/tett23/golem/blob/d9e3a623096364dfd4b2244d42f0250b3db408f9/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5365)）。
写しの実行は `preK` を受け取るので、この場合も前の流れの `inside` を渡す。
二つの図版の間の流れはどれも同じ項目の流れなので、二つは等しいと考えるが、未確認である。
`itemJobs` が次の図版の前の流れを求める 5363 行は、形の検査で固定していない。

前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
