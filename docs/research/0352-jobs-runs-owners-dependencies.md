# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 流れごとのキーと単位ごとのキー

## 対象と範囲

この文書は、[図版の項目、保持、段落の値の写し](0352-jobs-runs-inputs-dependencies.md) で残した前提のうち、写しのキーと本体のキーの食い違いを扱う。
あわせて、前提 `OtherOk` を回り込みでない図版、二行以上の見出し、二つ目からの詩の行に広げるための `FlowModel` の変更の計画を書く。
計画は実装していない。
基準は `f3d0d9dd2de98b0364f047b3fe1576dea70c3104`（Flow.hs と BookParts.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsOwners.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`G`、`inside`、`outside`、`itemOfC`、`keyAt`、`nextIn`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は三つある。
第一に、本体の `itemOwners` が流れごとに与えるキーを、写しの流れの上に写した（`rekey`）。
第二に、ループが読む流れの列（`remainingKeyed`、項目の残り、図版の前の流れ）は、写しのキーでも `rekey` のキーでも同じ行と図版を持ち、図版の前の流れの `inside` と `outside` は同じ行を持つことを示した。
第三に、図版にある最初の流れのキーはどちらのキーでも同じで、`keyAt` と `nextIn` は `rekey` のキーでも `itemOfC` と合うことを示した。

## 食い違い

写しの `FlowModel.flow` は、単位 `i` が出すどの流れにも、単位の一番外の項目 `keyOf i` をキーとして付ける。
一方、本体の `remainingKeyed` は、`itemOwners` が流れごとに求める所有者の一番外の項目をキーとする（[5327 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5327)）。
所有者は、流れの最初のスロットの id 以下で最大の最初の id を持つ単位である（[5615 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5615)）。
スロットの id のない流れは `owner` を持たないが、前後の所有者の一番外の項目が同じときだけ、`fill` が前の所有者を与える（[5619 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5619)）。

そのため、id を持つ単位が出す id のない流れでは、二つのキーが食い違うことがある。
表組みの後の `FSpace`（[4730 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4730)）、段落の前の `FSection`（[4985 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4985)）、段落の後の `FKeepNext`（[4986 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4986)）がこれに当たる。
たとえば、項目 1 の表の後の `FSpace` の次に項目 2 の段落が続くと、写しはその `FSpace` を項目 1 とし、本体は項目なしとする。
項目 2 の段落の前の `FSection` も、前に項目 1 の単位があれば、写しは項目 2、本体は項目なしとする。
その結果、項目の残り（`rest`）や図版の前の `inside` に、id のない流れが写しでだけ入ることがある。

## 本体のキーの写し

`rekey` は、id を持つ流れの所有者がその流れを出した単位で、その一番外の項目が写しのキーであるという前提のもとで、本体のキーを写す。
`JobsRunsOwners.lean` は、`flowSlotIds` が id を返さない流れを `bare`（行も図版も持たない流れ）として写す。
`rawOf` は、`bare` の流れには所有者なし、そうでない流れには写しのキーを所有者の一番外の項目として与える。
`rekey` は、この所有者の列に [JobsRunsEmit.lean](../../experiments/pagination-proof/JobsRunsEmit.lean) の `itemOwners` の写しを当て、流れごとのキーを求める。

`bare` の写しは、二つの検査で確かめる。
本体の `flowSlotIds` が写した形のままであることは、[check-jobs-runs-owners-shape.sh](../../experiments/pagination-proof/check-jobs-runs-owners-shape.sh) が確かめる。
`bare` が `flowSlotIds` と合うことは、[JobsRunsOwnersBoundary.lean](../../experiments/pagination-proof/JobsRunsOwnersBoundary.lean) の比較が確かめる。
以前は、見出しと罫線で囲んだ見出しの行が空のときだけ、写しと本体が食い違った（写しの `flowText` と `ruledText` は行のない見出しにも id を一つ与え、本体は `take 1` で何も返さない）。
今の写しは、見出しの id を本体と同じく最初の行の id の `take 1`（`headText`）とし、行のない見出しの枠も本文に id を足さない（`textSlots`）ので、この食い違いはない。

## 行と図版が変わらないこと

証明の要は、キーの食い違いが `bare` の流れだけにあり、同じ項目の id を持つ二つの流れの間には現れないことである。
`agree_rekey` は、二つの列が同じ流れを持ち、`bare` でない流れでは同じキーを持つこと（`Agree`）を示す。
`emitFlows_CA` は、`hcont` のもとで、写しの流れが項目ごとにまとまること（`CA`: 項目 `k` の二つの流れの間の流れも項目 `k` を持つ）を示す。
`K2_rekey` は、`CA` から、`rekey` の列でも、項目 `k` の id を持つ二つの流れの間の `bare` の流れが項目 `k` を持つこと（`K2`）を示す。
証明では、`itemOwners` が `bare` の流れに与えるキーを最も近い前後の所有者で表す補題 `owners_spec` を使う。

この性質から、項目 `k` の id を持つ流れの後で `(== Just k)` を `takeWhile` と `dropWhile` で取った列は、二つのキーで同じ id を持つ流れを持ち、違いは先頭の `bare` の流れの列だけである（`forward`）。
`takeWhile` の結果の id を持つ流れは、「`bare` か項目 `k`」で取った結果のものと同じである。
`dropWhile` の結果は、`bare` の流れの列の後に、「`bare` か項目 `k`」で落とした結果を続けたものである。
「`bare` か項目 `k`」は `bare` でない流れのキーだけを読むので、`Agree` の二つの列で同じ結果を返す。
`inside` は列を逆にして取るので、`K2` が逆の列でも成り立つこと（`K2_reverse`）を使い、図版の `FWrapped` を前の流れとして同じ議論を当てる。

この議論の上で、次の五つの定理を示した。
どれも `m.Ok` と `hcont` を前提とする。
`done` を引数に取る三つの定理（`remaining`、`before`、`keyAt`）は、`done` が項目を持つとき、それが前の図版 `prior` の項目であることを前提に置く（`hdone`、`remaining` では `hd`）。
ループでは、`done` は `itemJobs` が最後に置いた図版の項目なので、この前提は成り立つ。
これをループの不変条件として運ぶ定理は、[表から読むループの判断](0352-jobs-runs-decide-dependencies.md) で示した。

## 定理と公理

完全名は、どれも `JobsRunsOwners.` を付けたものである。
行番号は、[自由な配置の `FContinued` の所有者](0352-jobs-runs-side-dependencies.md) の変更で証明を補題に分けた後の `JobsRunsOwners.lean` のものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_owners_remaining` | [JobsRunsOwners.lean 974 行](../../experiments/pagination-proof/JobsRunsOwners.lean#L974) | `prior` があればそれが回り込みの図版で、`hdone` が成り立つもとで、`rekey` の `remainingKeyed` は写しの `remaining` と同じ行と図版を持つ。 |
| `root_adr0352_i5_owners_rest` | [JobsRunsOwners.lean 984 行](../../experiments/pagination-proof/JobsRunsOwners.lean#L984) | 回り込みの図版 `prior` の項目が `key` であるもとで、`rekey` の項目の残りは写しの `rest` と同じ行と図版を持つ。 |
| `root_adr0352_i5_owners_before` | [JobsRunsOwners.lean 994 行](../../experiments/pagination-proof/JobsRunsOwners.lean#L994) | `job` が回り込みの図版で、`prior` があればそれが `job` より前の回り込みの図版で、`done` が `job` の項目でなく（`hj`、`hp`、`hd`）、`hdone` が成り立つもとで、図版の前の流れは同じ行と図版を持ち、図版の項目が `key` なら、その `inside` と `outside` も同じ行を持つ。 |
| `root_adr0352_i5_owners_keyAt` | [JobsRunsOwners.lean 943 行](../../experiments/pagination-proof/JobsRunsOwners.lean#L943) | `G` と `hdone` のもとで、`rekey` の列での `keyAt` は `itemOfC` に等しい。 |
| `root_adr0352_i5_owners_nextIn` | [JobsRunsOwners.lean 957 行](../../experiments/pagination-proof/JobsRunsOwners.lean#L957) | 前の図版と次の図版が昇順の回り込みの図版であるもとで、`rekey` の列での `nextIn` は、`itemOfC true` が次の図版に `key` を返すことと同値である。 |

`#print axioms` の結果では、五つの定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存し、`check.sh` がこの出力を確かめる。
`JobsRunsOwners.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。
図は主な依存だけを示し、直接の依存のすべてではない。

```mermaid
flowchart LR
  OS[JobsRunsEmit.owners_spec] --> AR[agree_rekey]
  OS --> KR[K2_rekey]
  EC[emitFlows_CA] --> KR
  EC --> RR[rel_remaining]
  KR --> RR
  AR --> RR
  FW[forward] --> RR
  FW --> CR[core_rest]
  FW --> CI[core_inside]
  KV[K2_reverse] --> CI
  RR --> CI
  RR --> HD[heads]
  RR --> OR[owners_remaining]
  CR --> OT[owners_rest]
  CI --> OB[owners_before]
  RR --> OB
  HD --> OK[owners_keyAt]
  HD --> ON[owners_nextIn]
  AR --> CR
  KR --> CR
  KR --> CI
  HR[JobsRunsInputs.head_remaining] --> CI
  HR --> HD
  IK[JobsRunsInputs.inputs_keyAt] --> OK
  IN[JobsRunsInputs.inputs_nextIn] --> ON
```

## 検証と再現

[JobsRunsOwnersBoundary.lean](../../experiments/pagination-proof/JobsRunsOwnersBoundary.lean) は、`#eval` の比較を四つのまとまりで持つ。
キーの比較 9 件は、流れがないとき、項目の id を持つ流れの後の `FSpace`、項目の中の `FSection`、最初の `FSection`、最後の `FKeepNext`、項目のない段落の後の `FSpace`、別の項目の後の `FSection`、二つの項目の間の二つの `bare` の流れ、図版と回り込みの図版である。
期待値は `itemOwners` の分岐から手で書いた。
`bare` の比較 29 件は、Physical.lean の流れの構成子と、行のない段落、罫線で囲んだ見出し、行のない見出し、罫線で囲んだ行のない見出し、空白だけの枠について、`flowSlotIds` が id を返すかどうかを手で書いたものである。
行のない見出しの 2 件は、名前に `root ADR 0352 I5` を付け、本体の値（id を返さない）を期待値に置く。
列の比較は、`FSection` が写しでだけ `inside` に入り、`FSpace` が写しでだけ `rest` に入る例で、行が同じことを確かめる。
あわせて、`remainingKeyed` の行と、図版にある最初の流れのキーも比べる。
最後に、`hcont` のない列（項目 1 の間に項目 2 の `FSection` がある）では、二つのキーの `rest` の行が違うことを確かめ、前提が要ることを示す。

`JobsRunsOwners.lean` に手で入れた八つの変異は、すべて証明で失敗した。

- `rawOf` が `bare` の流れにも所有者を与える変異、`keysOf` がキーを捨てる変異、`rekey` がキーの列を逆にする変異。
- `bare` が図版を見ない変異、「`bare` か項目 `k`」から `bare` を落とす変異、`(== Just k)` が項目なしも取る変異。
- `afterOn` が前の図版を読まない変異、`remainingOn` が `bare` の流れも落とす変異。

本体に一時的に入れた七つの変異は、検査がすべて拒否した。
Flow.hs のキーを一番内の項目にする変異、所有者を `Map.lookupGE` で求める変異、受け継ぐときに項目を比べない変異は、`check-jobs-runs-emit-shape.sh` が拒否した。
BookParts.hs の `flowSlotIds` で、ほかの流れに id を与える変異、見出しの行をすべて返す変異、コードの行を落とす変異、図版の id を落とす変異は、`check-jobs-runs-owners-shape.sh` が拒否した。
変異の後に本体のソースを元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsInputs.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsOwners.olean experiments/pagination-proof/JobsRunsOwners.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsOwnersBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-owners-shape.sh
```

## 残る前提

`rekey` が本体のキーであるという前提は、二つの場合に成り立たない。
第一に、自由な配置では脇の段落も最初の id を持つ（[5225 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5225)）ので、`FContinued` の所有者は図版でなく脇の段落である。
脇の段落の一番外の項目が図版と同じなら前提は成り立つ。
違うときの扱いは、[自由な配置の `FContinued` の所有者](0352-jobs-runs-side-dependencies.md) に書いた。
そこでは、この文書の五つの定理の証明を任意のキーの列についての補題（`rel_remaining_of`、`core_rest_of`、`core_inside_of`、`heads_of`）に分け、五つの定理はその補題から導き直した。
第二に、id を持つ流れの所有者がそれを出した単位でない場合は、この写しの外にある。
`bUnitFirsts` に最初の id を持たない単位が id のある流れを出すとこれが起きるが、そうした単位があるかは未確認である。

`hdone` をループの不変条件として運ぶことと、本体のように各段の表から `keyAt` と `nextIn` で判断するループが `jobsFromT` と同じ結果を返すことは、[表から読むループの判断](0352-jobs-runs-decide-dependencies.md) で示した。
ほかに、次のことが残る。

- `rekey` のキーでの `inside` と写しの `inside` は、`bare` の流れの分だけ違う。行と図版は同じだが、図版の実行に渡す前置きの流れが違うので、置く位置は違いうる。
- この文書の時点では、`hset` が前の文書のとおり残っていた。写しの `emit t` は表 `t` を任意に読むので、写しが値を行の数だけで読むとは言えない。`hset` は、[表の値の型](0352-jobs-runs-values-dependencies.md) で、値の型を行の数に置き換えずに本体の値の型のまま外した。

## `OtherOk` を広げる計画

この節は、計画である。
一段目は、[流れが取る id](0352-jobs-runs-ids-dependencies.md) で実装した。
実装では `idWeight` を別に定めず、`at_wrapped` を本文の長さで述べたまま残し、本文の条件を前提 `plain` として分けた。
二段目は [置いた id の数](0352-jobs-runs-idcount-dependencies.md) で実装した。
三段目は [二つ目からの詩の行](0352-jobs-runs-stanza-dependencies.md) で実装した。
実装では `FlowModel` にまとまりを持たせず、単位ごとの流れを残したまま、その後で続きの行を前の連に足した（`joinStanzas`）。
目的は、回り込みでない図版、二行以上の見出し、二つ目からの詩の行を含む原稿で、`FlowModel.Ok` の欄 `text`（単位の流れの本文が `ids n c`、一段目の後は欄 `takes` と `plain`）を満たす写しを作ることである。

### 成り立たない理由

次の三種の単位では、id の数と、写しの本文 `flowText` が数える id の数が合わない。

- 回り込みでない図版は id を一つ取る（[4877 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4877)）が、その id は `flowFigs` に入り、`flowText` には入らない。
- 二行以上の見出しは行の数だけ id を取る（[5012 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5012)）が、`flowText` と `flowSlotIds` は最初の行の id だけを返す。
- 二つ目からの詩の行は、前の単位の `FStanza` に行を足す（[4995 行](https://github.com/tett23/golem/blob/f3d0d9dd2de98b0364f047b3fe1576dea70c3104/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4995)）ので、単位ごとに流れを並べる `emitFlows` の形に合わない。

`text` は、`nextFirst`（残る流れの行の数から次の単位の最初の id を求める）と、ループの不変条件「カーソルの本文の長さが次の id」（`h0` と `ha`）を通して、図版の id の計算に使われる。
そのため、回り込みでない図版と二行以上の見出しを扱うには、id の数え方と本文を切り離す必要がある。

### 変更

変更は三段に分け、一段を一つのプルリクエストにする。

1. id の重み。流れが取る id の数 `idWeight`（見出しは行の数、図版は 1、ほかは `flowText` の長さ）と、流れの列が取る id の列 `sourceIds` を定める。`Ok.text` を `sourceIds (emit t i n c) = ids n c` に、`nextFirst` と `at_wrapped` を `sourceIds` の長さに変える。`sourceIds` は `flowText` と `flowFigs` を流れの順に並べ、見出しには残りの行の id を足したものとする。`JobsRunsFlow.lean` で `textOf` の長さを id の計算に使う箇所を、これに置き換える。
2. ループの不変条件。`ha` と `h0` の「カーソルの本文の長さ」を、置いた流れの `sourceIds` の長さに変える。Physical.lean の `PhysicalPagination.St` は変えず、`PieceSteps` の各ピースが置く流れから id の数を足し上げる補題を `JobsRunsAligned.lean` と `JobsRunsAdvance.lean` に足す。結論の `PieceSteps` は行と図版のままにする。
3. 詩の行のまとまり。`FlowModel` に単位のまとまり（`FStanza` を共有する連続した詩の単位）を持たせ、`emitFlows` をまとまりごとに流れを出す形にする。`Ok.text` はまとまりについて `ids n (c₁ + … + cₖ)` を求め、まとまりの二つ目からの単位は流れを出さない。`Classified` と `counts` は単位ごとのまま残し、まとまりの区切りを `UnitClass` から読む。

### 確かめ方

各段で、次を確かめる。

- 変更の前の定理が、`OtherOk` を満たす写しについて、そのまま、または言い換えて残ること。
- `#eval` の境界の比較で、回り込みでない図版を一つ、二行と三行の見出し、詩の行が一つと三つのまとまりを、写しの id の列と本体の `numberComposedFlow` の分岐から手で書いた期待値で比べること。
- 写した行を `check-*-shape.sh` で固定し、本体と写しの変異を拒否すること。

### 危険

一段目と二段目は、`JobsRunsFlow.lean`、`JobsRunsKeys.lean`、`JobsRunsBase.lean`、`JobsRunsVerses.lean`、`JobsRunsUnits.lean`、`JobsRunsEmit.lean`、`JobsRunsInputs.lean` の多くの証明を書き直す。
見出しの残りの行の id は本体でもスロットとして置かれないので、行の過不足の結論（各 id を一度ずつ置く）は、見出しの残りの行を除いた形に言い換える必要がある。
この言い換えが [root ADR 0352](../adr/0352-prove-pagination-in-lean.md) の不変条件の文言と合うかは、未確認である。
