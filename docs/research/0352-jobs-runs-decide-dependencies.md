# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 表から読むループの判断

## 対象と範囲

この文書は、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) で残した前提のうち、ループの判断の読み方と `hdone` を扱う。
基準は `a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsDecide.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`G`、`itemOfC`、`keyAt`、`nextIn`、`rekey`、`atOn`、`hdone`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は二つある。
第一に、ループの判断を表から読む写し `jobsFromK` と `itemJobsK` は、判断が `itemOf` と合う限り、`jobsFromT` と同じ値を返す。
このとき、`hdone` はループの不変条件として運ばれ、前提に残らない。
第二に、判断を `itemOwners` のキー（`rekey`）で読む本体の形の写しについて、前の文書の `root_adr0352_i5_flow_jobsFromT_inputs` の結論が、そのまま成り立つ。

## 本体の判断

本体の `jobsFrom` は、図版が項目の中にあるかを、渡された表 `built` から読む（[5340 行から 5359 行](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5340-L5359)）。
読む値は、`remainingKeyed prior done built` の中で図版の `FWrapped` にある最初の流れのキーで、保持するときだけ読む（`keyAt`）。
`itemJobs` は、次の図版の `FWrapped` にある最初の流れが項目の下にあるかを、`remainingKeyed (Just prior) Nothing built` から読む（`nextIn`、[5361 行から 5366 行](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5361-L5366)）。
最初の図版を除き、どちらの表も前の実行が返した表である。

一方、これまでの写し `jobsFromT` と `itemJobsT`（[JobsRunsOuter.lean](../../experiments/pagination-proof/JobsRunsOuter.lean)）は、図版の項目を表によらない関数 `itemOf` で読んでいた。
`JobsRunsDecide.lean` の `jobsFromK` と `itemJobsK` は、この二つの判断だけを、表 `t` を受け取る関数 `keyAtT t prior done job` と `nextT t key prior next` に置き換えた写しである。
ほかの部分（流れの配置、実行、保持、項目の残り）は `jobsFromT` と `itemJobsT` と同じである。
`keyAtR` と `nextR` は、この二つの関数を、`rekey` のキーの流れから `keyAt` と `nextIn` で読む形にしたものである。

## 同じ値を返すこと

`jobsFromK_eq` は、判断が `itemOf` と合えば、`jobsFromK` が `jobsFromT` と同じ値を返すことを示す。
この定理は、ループの不変条件を任意の述語 `G` として受け取り、図版を一つ進めても保たれること（`gnext`）と、項目の後でも保たれること（`gend`）を前提に置く。
`root_adr0352_i5_decide_jobsFrom` は、この `G` に前の文書の `m.G` を入れる。
判断が合うことは、ループが辿る位置でだけ求める。
`keyAtT` には、ループの不変条件 `G` と `hdone` のもとで `itemOf job` に等しいことを求める（`hK`）。
`nextT` には、`G` と、前の図版の項目が `key` であることのもとで、`itemOf next = some key` と同値であることを求める（`hN`）。

`hdone` は、ループの不変条件 `Done` として運ぶ。
`Done itemOf prior done` は、完了した項目 `done` があれば、それが前の図版 `prior` の項目であることである。
ループは `done` なしで始まり、項目の外の図版の後も `done` なしで続く。
項目の後では、`done` はその項目で、`prior` は項目の最後の図版である。
`itemJobsT_last` は、`itemJobsT` が項目の図版だけを取るので、最後の図版の項目がその項目であることと、前提 `gend` から、項目の後で `G` が成り立つことを示す。

保持 `retain` には、返す値の第一成分（表、最後の図版、残りの図版）が、ある位置から始めた試しの結果の第一成分と等しいことだけを求める（`hretain`）。
カーソルの一致は求めない。
これは、`engineJobsT` の保持について `retainPart_retains` から導ける（`engine_retain`）。
証明では、試しの関数が `itemJobsK` と `itemJobsT` のどちらでも同じ値を返すこと（`trial_eq`）から、保持の結果が同じことを導き、その結果に `hretain` と `itemJobsT_last` を当てて不変条件を次に運ぶ。

`root_adr0352_i5_decide_jobsFrom` は、`keyAtR` と `nextR` について `hK` と `hN` を導く。
`hK` は、前の文書の `root_adr0352_i5_owners_keyAt` に、`Done` から導いた `hdone` を渡して得る。
`hN` は、`root_adr0352_i5_owners_nextIn` から得る。
保持しないとき（`retaining` が偽）は、`itemOfC` が項目を返さないので、`hN` の前提 `itemOf prior = some key` が偽になり、`hN` は自明に成り立つ。

## 定理と公理

完全名は、どれも `JobsRunsDecide.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `jobsFromK_eq` | [JobsRunsDecide.lean 173 行](../../experiments/pagination-proof/JobsRunsDecide.lean#L173) | `G`、`gnext`、`gend`、`hK`、`hN`、`hretain` と、始まりで `G` と `Done` が成り立つもとで、`jobsFromK` は `jobsFromT` と同じ値を返す。 |
| `root_adr0352_i5_decide_jobsFrom` | [JobsRunsDecide.lean 255 行](../../experiments/pagination-proof/JobsRunsDecide.lean#L255) | `m.Ok`、`hcont`、`j.itemOf = itemOfC retaining m.keyOf`、`hretain`、昇順の回り込みの図版の列のもとで、`keyAtR` と `nextR` で判断する `jobsFromK` は、`jobsFromT` と同じ値を返す。 |
| `root_adr0352_i5_decide_inputs` | [JobsRunsDecide.lean 309 行](../../experiments/pagination-proof/JobsRunsDecide.lean#L309) | `root_adr0352_i5_flow_jobsFromT_inputs` と同じ前提で、ループを `keyAtR` と `nextR` で判断する `jobsFromK` に替えても、同じ `PieceSteps` が成り立つ。 |

`#print axioms` の結果では、`root_adr0352_i5_decide_jobsFrom` と `root_adr0352_i5_decide_inputs` は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存し、`check.sh` がこの出力を確かめる。
`JobsRunsDecide.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。
図は主な依存だけを示し、`inputs_hkey`、`itemOfC_some`、`m.gnext`、`m.gend`、`units_ok`、`items_hcont` への依存は省く。

```mermaid
flowchart LR
  IE[itemJobsK_eq] --> TE[trial_eq]
  TE --> JE[jobsFromK_eq]
  IL[itemJobsT_last] --> JE
  RE[retain_eq] --> JE
  OK[JobsRunsOwners.owners_keyAt] --> DJ[decide_jobsFrom]
  ON[JobsRunsOwners.owners_nextIn] --> DJ
  JE --> DJ
  ER[engine_retain] --> DI[decide_inputs]
  DJ --> DI
  FI[JobsRunsInputs.flow_jobsFromT_inputs] --> DI
```

## 検証と再現

写した行は、[check-jobs-runs-decide-shape.sh](../../experiments/pagination-proof/check-jobs-runs-decide-shape.sh) が固定する。
この検査は、`remainingKeyed` から `itemJobs` の終わりまで（[5325 行から 5371 行](https://github.com/tett23/golem/blob/a78bd7f7498c03a6cb20ed0c372c9be01c0c46d6/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5325-L5371)）を、写した形と丸ごと比べる。

[JobsRunsDecideBoundary.lean](../../experiments/pagination-proof/JobsRunsDecideBoundary.lean) は、`JobsRunsOuterBoundary.lean` と同じ小さなループで、`#eval` の比較を三つのまとまりで持つ。
一つ目は、`jobsFromK` の本文と最後の表を、`jobsFrom` と `itemJobs` の分岐から手で書いた期待値と比べる 5 件である。
図版がないとき、項目の二つの図版の後に項目の外の図版、項目の外の図版の後に項目の二つの図版、二つの項目が続くとき、保持しないときを扱う。
流れには、項目の前の `FSection` と、項目の図版の間の `FSpace` を入れ、`rekey` のキーが写しのキーと違う場合を含める。
二つ目は、三つの流れの列と図版の列を組にした七組と保持の有無の組で、`jobsFromK` と `jobsFromT` が同じ値を返すことを比べる。
三つ目は、`hdone` が要ることを示す。
前の図版なしに項目 1 を完了したとして始めると、項目 1 の流れが落ち、図版 10 の項目が読めず、二つのループは違う本文を返す。
あわせて、`hdone` が成り立つときに図版 30 が項目の外と読まれることと、`nextIn` が真と偽を返す例を確かめる。

`JobsRunsDecide.lean` に手で入れた七つの変異は、すべて証明で失敗した。

- `itemJobsK` の条件で前の図版と次の図版を入れ替える変異、項目の後で `done` を渡さない変異、項目の外の図版の後で `prior` と `done` を進めない変異。
- `keyAtR` が保持の有無を見ない変異、`keyAtR` が `done` を見ない変異、`nextR` が前の図版を見ない変異。
- `Done` を常に真にする変異。

Flow.hs に一時的に入れた六つの変異は、`check-jobs-runs-decide-shape.sh` がすべて拒否した。
この検査は範囲を丸ごと比べるので、範囲の中のどの変更も拒否する。
変異は、判断に関わる行がその範囲に入っていることを確かめるためのものである。
変異は、図版の項目を二つ目の流れからも読むもの、`itemJobs` の条件を否定するもの、項目の後で `done` を渡さないもの、`itemJobs` が流れの始めから読むもの、完了した項目の流れを落とさないもの、判断を最初の表から読むものである。
変異の後に Flow.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsOwners.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsDecide.olean experiments/pagination-proof/JobsRunsDecide.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsDecideBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-decide-shape.sh
```

## 残る前提

`root_adr0352_i5_decide_inputs` は、ループの判断を `rekey` のキー（本体のキーの写し）で読むが、流れの配置は写しのキーで読む。
図版の前の流れ（`before`）と項目の残り（`rest`）は、`root_adr0352_i5_flow_jobsFromT_inputs` と同じく写しのキーで求める。
最後の流れ `after` は、前の定理と同じく引数のまま残り、本体の `jobsFrom` の最後の流れに当たることは前提である。
本体のキーでも行と図版が同じことは前の文書の `root_adr0352_i5_owners_*` で示したが、`inside` に渡す前置きの流れは `bare` の流れの分だけ違うので、置く位置は違いうる。

前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりで、そのうちこの文書に関わるのは次である。

- 自由な配置の `FContinued` の所有者が脇の段落であるとき、脇の段落の一番外の項目が図版と違う場合の扱い。判断については、[自由な配置の `FContinued` の所有者](0352-jobs-runs-side-dependencies.md) で、判断が読む列が `SameW` を満たすという前提に置き換えた。
- 表に入れる値の行の数（`hcomb`、この文書の時点の `hset` に代わる前提）。[表の値の型](0352-jobs-runs-values-dependencies.md) で、本体の `combined` について `hsize`、`hb`、`hrows` から導いた。
- `OtherOk`、`Contiguous`、`hfirst`、`hc`、`hinc`、`hjobs`、`h0` と、保持の写しの fuel。
