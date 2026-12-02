# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 自由な配置の `FContinued` の所有者

## 対象と範囲

この文書は、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) で残した前提のうち、自由な配置の `FContinued` の所有者が脇の段落である場合を扱う。
基準は `2cfeb164e11144de6e8fd940cfdea651f8b5803f`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsSide.lean` と `JobsRunsOwners.lean` の変更である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`G`、`rekey`、`bare`、`CA`、`inside`、`outside`、`itemOfC`、`keyAt`、`nextIn`、前提の名前は、前の文書とそこから辿る文書の定義に従う。
`remainingOn`、`atOn`、`beforeOn` は、キーの列 `M` の上で `remainingKeyed`、図版にある流れ、図版の前の流れを求める `JobsRunsOwners.lean` の関数である。

結果は三つある。
第一に、`JobsRunsOwners.lean` の行と図版の定理を、項目がまとまる（`CA`）任意のキーの列について述べ直した。
第二に、ループの二つの判断（`keyAt` と `nextIn`）は `FWrapped` の流れのキーだけを読むことを示し、`FWrapped` のキーが写しと同じ任意のキーの列で、ループが `jobsFromT` と同じ値を返すことを示した。
第三に、各 `FContinued` を所有する脇の段落の項目で写しの流れにキーを付け直した列 `sideFlow` を定め、その列で項目がまとまることを `hcont` から導いた。

## 食い違い

自由な配置では、脇の段落も最初の id を持つ。
本体は、図版の最初の id の次から、脇の段落の行の数を足し上げて各段落の最初の id を置き（[5221 行から 5225 行](https://github.com/tett23/golem/blob/2cfeb164e11144de6e8fd940cfdea651f8b5803f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5221-L5225)）、`itemOwners` は流れの最初のスロットの id 以下で最大の最初の id を持つ単位を所有者とする（[5615 行](https://github.com/tett23/golem/blob/2cfeb164e11144de6e8fd940cfdea651f8b5803f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5615)）。
そのため、`FContinued` の所有者は図版でなく、その最初の行を持つ脇の段落である。
一方、写しの `FlowModel.flow` は、図版の単位が出す `FContinued` に図版の単位の一番外の項目をキーとして付ける。
脇の段落の一番外の項目が図版のものと違うとき、二つのキーは `FContinued` で食い違う。

## 任意のキーの列での行と図版

前の文書の証明が流れの列から読むのは、項目がまとまること（`CA`）、終えた項目と図版の項目がスロットの id を持つ流れの項目であること、図版にある最初の流れだけである。
そこで、`JobsRunsOwners.lean` の `rel_remaining_of`、`core_rest_of`、`core_inside_of`、`heads_of` は、これらを前提として、任意のキーの列 `M` とその `rekey` を比べる。
写しの流れについての前の五つの定理は、`M` を `FlowModel.flow` とした場合として導き直し、述べ方は変えていない。
`JobsRunsSide.lean` の `root_adr0352_i5_side_ca_remaining`、`root_adr0352_i5_side_ca_rest`、`root_adr0352_i5_side_ca_before` は、`M` と `rekey M` で、ループが読む列が同じ行と図版を持つことを述べる。

## 判断が読むキー

`SameW l l'` は、二つの列が同じ流れを持ち、`FWrapped` の流れでは同じキーを持つことである。
ループの判断は、図版の `FWrapped` にある最初の流れのキーだけを読む。
`break` は図版の `FWrapped` より前の流れをキーによらず落とし、終えた項目の `dropWhile` は図版の `FWrapped` を越えては落とさない。
図版の項目は終えた項目と違う（`G` の条件）からである。
`at_same` はこの議論で、`SameW (m.flow t) M` のもとで、`atOn M` の最初の流れが図版の `FWrapped` で、そのキーが図版の単位の項目であることを示す。

この上で、`root_adr0352_i5_side_keyAt` と `root_adr0352_i5_side_nextIn` は、`SameW` を満たす任意の列で、`keyAt` と `nextIn` が `itemOfC` と合うことを示す。
前の文書の `root_adr0352_i5_owners_keyAt` と違い、この二つの定理に `hcont` と `hdone` は要らない。
`root_adr0352_i5_side_jobsFrom` は、`m.Ok`、`hcont`、`hinc`、`hjobs` と保持の前提のもとで、各段の表で `SameW` を満たす列から判断を読むループが `jobsFromT` と同じ値を返すことを示す。
`root_adr0352_i5_side_values_inputs` は、これと `root_adr0352_i5_decide_jobsFrom` を通して、そのループで `root_adr0352_i5_values_inputs` の結論が成り立つことを示す。

## `FContinued` を所有者で付け直した列

`sideFlow m sd t` は、単位 `i` の `FContinued` に単位 `sd t i` の一番外の項目を、ほかの流れに単位 `i` の一番外の項目をキーとして付けた列である。
`sd t i` は、自由な配置の図版 `i` では `FContinued` の最初の行を持つ脇の段落の単位を、ほかの単位では `i` を表す。
`root_adr0352_i5_side_sameW` は、`sideFlow` とその `rekey` が写しの列と `SameW` を満たすことを、前提なしに示す。
そのため、判断は脇の段落のキーでも写しと同じで、`root_adr0352_i5_side_values_inputs` の `M` に `fun t => rekey (sideFlow m sd t)` を置ける。

各流れには位置を与える。
位置は、`FContinued` では `sd t i`、ほかの流れでは単位 `i` で、流れのキーはその位置の単位の項目である。
次の三つの前提のもとで、位置は流れの順に減らない。

- `hsd`: `sd t i` は `i` より前でない。
- `hgap`: `i` と `sd t i` の間の単位は流れを出さない。本体の `numberOther` は、脇の段落、その間の制御、その間の空きに流れを与えない（[4792 行から 4797 行](https://github.com/tett23/golem/blob/2cfeb164e11144de6e8fd940cfdea651f8b5803f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4792-L4797)）。
- `hlast`: `sd t i` が `i` でない単位では、`FContinued` の後に `FContinued` でない流れが来ない。写しの `unitEmit` では、回り込みでない単位で `sd t i = i` とすれば成り立つ（`root_adr0352_i5_side_last`）。

位置が減らなければ、二つの流れの間の流れの位置もその間にあるので、単位の項目がまとまること（`hcont`）から項目がまとまる（`ca_of_pos`）。
`root_adr0352_i5_side_ca` はこれを `sideFlow` に当て、`root_adr0352_i5_side_remaining`、`root_adr0352_i5_side_rest`、`root_adr0352_i5_side_before` は、`rekey (sideFlow m sd t)` と `sideFlow m sd t` で、ループが読む列が同じ行と図版を持つことを示す。

## 定理と公理

完全名は、`JobsRunsSide.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_side_ca_remaining` | [JobsRunsSide.lean 27 行](../../experiments/pagination-proof/JobsRunsSide.lean#L27) | `CA M` と、終えた項目が図版 `prior` の `FWrapped` にあるスロットの id を持つ流れの項目であるもとで、`rekey M` の `remainingKeyed` は `M` と同じ行と図版を持つ。 |
| `root_adr0352_i5_side_ca_rest` | [JobsRunsSide.lean 38 行](../../experiments/pagination-proof/JobsRunsSide.lean#L38) | `CA M` と、`x` にある最初の流れがスロットの id を持ち項目 `key` の流れであるもとで、その後の項目の残りは、`rekey M` と `M` で同じ行と図版を持つ。 |
| `root_adr0352_i5_side_ca_before` | [JobsRunsSide.lean 49 行](../../experiments/pagination-proof/JobsRunsSide.lean#L49) | `CA M`、終えた項目についての `ca_remaining` と同じ前提、図版にある最初の流れの項目が `key` であることのもとで、図版の前の流れと、その `inside` と `outside` は、`rekey M` と `M` で同じ行を持つ。 |
| `root_adr0352_i5_side_keyAt` | [JobsRunsSide.lean 232 行](../../experiments/pagination-proof/JobsRunsSide.lean#L232) | `m.Ok`、`SameW (m.flow t) M`、`G` のもとで、`M` での `keyAt` は `itemOfC` に等しい。 |
| `root_adr0352_i5_side_nextIn` | [JobsRunsSide.lean 247 行](../../experiments/pagination-proof/JobsRunsSide.lean#L247) | `m.Ok`、`SameW (m.flow t) M` と、前の図版と次の図版が昇順の回り込みの図版であるもとで、`M` での `nextIn` は、`itemOfC true` が次の図版に `key` を返すことと同値である。 |
| `root_adr0352_i5_side_jobsFrom` | [JobsRunsSide.lean 274 行](../../experiments/pagination-proof/JobsRunsSide.lean#L274) | `m.Ok`、`hcont`、`hinc`、`hjobs` と保持の前提のもとで、各段の表で `SameW` を満たす列から判断を読むループは、`jobsFromT` と同じ値を返す。 |
| `root_adr0352_i5_side_sameW` | [JobsRunsSide.lean 366 行](../../experiments/pagination-proof/JobsRunsSide.lean#L366) | `sideFlow` とその `rekey` は、写しの列と `SameW` を満たす。 |
| `root_adr0352_i5_side_ca` | [JobsRunsSide.lean 514 行](../../experiments/pagination-proof/JobsRunsSide.lean#L514) | `hcont`、`hsd`、`hgap`、`hlast` のもとで、`sideFlow` は `CA` を満たす。 |
| `root_adr0352_i5_side_remaining` | [JobsRunsSide.lean 539 行](../../experiments/pagination-proof/JobsRunsSide.lean#L539) | `side_ca` の前提、`m.Ok`、`prior` が回り込みの図版であること、`hdone` のもとで、`rekey (sideFlow ...)` の `remainingKeyed` は `sideFlow` と同じ行と図版を持つ。 |
| `root_adr0352_i5_side_rest` | [JobsRunsSide.lean 551 行](../../experiments/pagination-proof/JobsRunsSide.lean#L551) | `side_ca` の前提、`m.Ok`、回り込みの図版 `prior` の項目が `key` であることのもとで、図版の後の項目の残りは同じ行と図版を持つ。 |
| `root_adr0352_i5_side_before` | [JobsRunsSide.lean 566 行](../../experiments/pagination-proof/JobsRunsSide.lean#L566) | `side_ca` の前提、`m.Ok`、`owners_before` と同じ `hj`、`hp`、`hd`、`hdone`、図版の項目が `key` であることのもとで、図版の前の流れと、その `inside` と `outside` は同じ行を持つ。 |
| `root_adr0352_i5_side_last` | [JobsRunsSide.lean 589 行](../../experiments/pagination-proof/JobsRunsSide.lean#L589) | 回り込みでない単位で `sd t i = i` なら、`unitEmit` は `hlast` を満たす。 |
| `root_adr0352_i5_side_values_inputs` | [JobsRunsSide.lean 630 行](../../experiments/pagination-proof/JobsRunsSide.lean#L630) | 各段の表で `SameW` を満たす列から判断を読むループで、`root_adr0352_i5_values_inputs` と同じ `PieceSteps` が成り立つ。 |

`#print axioms` の結果では、十三の定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存し、`check.sh` はこの出力がほかの公理に依存しないことを確かめる。
`JobsRunsSide.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。
図は主な依存だけを示す。

```mermaid
flowchart LR
  RO[JobsRunsOwners.rel_remaining_of] --> CR[side_ca_remaining]
  RT[JobsRunsOwners.core_rest_of] --> CT[side_ca_rest]
  CI[JobsRunsOwners.core_inside_of] --> CB[side_ca_before]
  AS[at_same] --> KA[side_keyAt]
  AS --> NI[side_nextIn]
  KA --> JF[side_jobsFrom]
  NI --> JF
  JF --> VI[side_values_inputs]
  DJ[JobsRunsDecide.decide_jobsFrom] --> VI
  VV[JobsRunsValues.values_inputs] --> VI
  SW[side_sameW] --> SR[side_remaining]
  CP[ca_of_pos] --> SC[side_ca]
  SC --> SR
  SC --> ST[side_rest]
  SC --> SB[side_before]
  CR --> SR
  CT --> ST
  CB --> SB
  AS --> SB
```

## 検証と再現

[check-jobs-runs-side-shape.sh](../../experiments/pagination-proof/check-jobs-runs-side-shape.sh) は、Flow.hs の十行が一度ずつあることを確かめる。
十行は、`numberOther` が脇の段落、その間の制御、その間の空きに流れを与えない六行と、脇の段落の最初の id を置く四行である。

[JobsRunsSideBoundary.lean](../../experiments/pagination-proof/JobsRunsSideBoundary.lean) は、手で与えた単位の列を `#eval` で比べる。
期待値は、`besideFirsts` と `itemOwners` の規則から手で書いた。

- 項目のない段落、項目 1 の図版、項目 2 の脇の段落、項目 2 の空きと段落の列で、写しのキーは `FContinued` を項目 1、`sideFlow` は項目 2 とする。`rekey` では、`FContinued` の後の空きは、`sideFlow` で項目 2、写しで項目なしになる。行の列は二つで同じである。
- この列で、`sideFlow`、その `rekey`、写しの列はどれも `CA` を満たす。
- 図版と脇の段落の間に項目 5 の段落を置くと（`hgap` が成り立たない）、`CA` が成り立たない。図版が `FContinued` の後に段落を出すと（`hlast` が成り立たない）、`CA` が成り立たない。
- 図版にある最初の流れのキーは、二つの列の `rekey` で同じ項目 1 である。
- 項目 1 の二つ目の図版がループの図版でないとき、一つ目の図版で項目を終えた後の `remainingKeyed` は、写しで行 5 だけ、`sideFlow` とその `rekey` で行 4 と 5 を持つ。これは、`sideFlow` と写しの行が一般には同じでないことを示す。

Lean に手で入れた十の変異は、すべて証明で失敗した。

- `posOf` が `sd` を読まない変異、`sideP` が単位のキーを付ける変異、`SameW` が `FWrapped` のキーを比べない変異。
- `atJob_drop` の前提を「キーがある」に弱める変異、`hgap` を空にする変異、`hlast` の結論を自明にする変異、`sideP_lower` の `hsd` を弱める変異、`keyAtM` が列を逆にする変異。
- `rel_remaining_of` の終えた項目の流れを任意の項目にする変異、`CA` を `K2` に弱める変異。

Flow.hs に一時的に入れた七つの変異は、`check-jobs-runs-side-shape.sh` がすべて拒否した。
変異は、脇の段落の最初の id を図版の id から置くもの、一行ずつ進めるもの、`Map.union` の順を逆にするもの、図版でない単位の脇の段落にも id を置くもの、脇の段落に流れを与えるもの、制御に流れを与えるもの、空きの条件を変えるものである。
変異の後に Flow.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsValues.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsSide.olean experiments/pagination-proof/JobsRunsSide.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsSideBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-side-shape.sh
```

## 残る前提

判断については、脇の段落の項目との食い違いを、判断が読む列が `SameW` を満たすという前提に置き換えた。
`root_adr0352_i5_side_values_inputs` は、判断が読む列に、写しと同じ流れを持ち、`FWrapped` の流れでは写しと同じキー（図版の単位の項目）を持つことを求める。
`FWrapped` の最初のスロットの id は図版の最初の id で、脇の段落の最初の id はその後に置かれるので、`FWrapped` の所有者は図版の単位である。
ただし、本体の `remainingKeyed` の列が `SameW` を満たす列であることは、写しと本体を突き合わせて確かめていない。

行と図版については、次が残る。

- 図版の前の流れと項目の残りは、前の定理と同じく写しのキーで求める。`root_adr0352_i5_side_*` が示すのは `rekey (sideFlow ...)` と `sideFlow` の一致で、`sideFlow` と写しの一致ではない。境界の比較のとおり、ループの図版でない回り込みの図版が間にあると、二つは違う。本体の `jobs` は除外の領域を持つ図版のすべてだが、写しの `G` は回り込みの図版がすべてループの図版であることを運ばないので、この一致は未証明である。この欠陥と、図版の前の流れと項目の残りを本体のキーで求めるループは、[本体のキーで回すループ](0352-jobs-runs-sideloop-dependencies.md) で扱った。
- `hsd`、`hgap`、`hlast` と、`sd t i` が `FContinued` の最初の行を持つ脇の段落であること。`hgap` は、図版と脇の段落の間の単位が脇の段落、その間の制御、その間の空きだけであることに立つが、`besideParagraphs` がそれだけを取ることは未確認である。
- `inside` に渡す前置きの流れは `bare` の流れの分だけ違いうるので、置く位置が同じことは示していない。

前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
