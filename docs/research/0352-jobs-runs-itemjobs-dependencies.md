# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): ループの図版と、項目の次の図版の前の流れ

## 対象と範囲

この文書は、[本体のキーで回すループ](0352-jobs-runs-sideloop-dependencies.md) で残した二つのことを扱う。
一つ目は、写しの回り込みの図版がどれもループの図版であるという前提 `hall` である。
二つ目は、同じ項目の次の図版の実行に、本体は前の流れの全体を渡し、写しはその `inside` を渡すという食い違いである。
基準は `6f1115b34689a4bab139ae28f12a32643bb39113`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsItemJobs.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した（「定理と公理」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`FlowModel.pre`、`GW`、`rekey`、`sideFlow`、`sd`、`inside`、`beforeOn`、`preK`、`Classified`、`UnitClass`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は二つある。
第一に、`figures` の項目を写した `Fig` と、`numberFigure` の条件と `jobs` の定義を写した関数から、写しの回り込みの図版がどれも `jobs` にあることと、`jobs` が昇順であることを導いた（`root_adr0352_i5_jobs_hall`）。
第二に、同じ項目の二つの図版の間の流れは、写しのキーでも本体のキーでもすべてその項目の流れであることを示した。
そのため、写しのキーでは `inside` が写しの前の流れの全体と等しく（`root_adr0352_i5_itemjobs_copy`）、本体のキーでは `inside` が本体の渡す流れの全体 `itemPre` と等しい（`root_adr0352_i5_itemjobs_keys`、`root_adr0352_i5_itemjobs_pre`）。
本体のキーで回すループ（`root_adr0352_i5_sideloop_values_inputs`）は次の図版にも `preK` の流れを渡すので、そのループの次の図版の実行は、本体と同じ流れを受け取る。
したがって、二つ目の食い違いは出力を変えず、本体の不具合ではない。
ただし、`preK` を `itemPre` に置き換えたループの定理は置いていない。

## `jobs` と `hall`

本体の `jobs` は、`figures` の項目のうち、診断がなく除外の領域を持つものの単位である（[5121 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5121)）。
`numberUnit` は、図版の単位を `cuFigures` の項目について `numberFigure` で番号付けし（[4799 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4799)）、`cuFigures` は `figures` そのものである（[5159 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5159)）。
`numberFigure` の最初の分岐は、`G07135` の診断がある図版と、診断があって行のない図版を受け、診断だけを出す（[4822 行から 4826 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4822-L4826)）。
次の分岐は、除外の領域を持ち、診断のない図版に `FWrapped` を出す（[4827 行と 4828 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4827-L4828)、[4866 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4866)）。
Flow.hs で `FWrapped` を作るのは 4866 行だけで、ほかの分岐は `FWrapped` を出さない。

`Fig` は、`figures` の項目 `(i, (pf, ferrs, _, _))` から、単位 `i`、除外の領域の有無、各診断が `G07135` かどうか、行のない図版かどうかを読む。
`wrappedBy` は二つの分岐の写しで、`jobsOf` は `jobs` の定義の写しである。
`root_adr0352_i5_jobs_hall` は、次の二つの前提から、写しの回り込みの図版 `Wr x` がどれも `jobsOf figures` にあることと、`jobsOf figures` が昇順であることを導く。

- `hunits`: 写しが `UnitClass.wrapped` とする単位は、`figures` にあって `wrappedBy` が真の項目の単位である。`UnitClass.wrapped` の定義（除外の領域を持ち、診断のない図版）を、`figures` の項目について述べたものである。
- `hsorted`: `figures` の項目の単位は昇順である。`Map.toList` がキーの昇順で項目を返すことである。

これで、`root_adr0352_i5_sideloop_values_inputs` の前提 `hall` と `hinc` は、`jobs` を `jobsOf figures` としたとき、この二つの前提に置き換えられる。
ただし、`jobs` に `jobsOf figures` を与えてループの定理と合わせた定理は置いていないので、ループの定理の前提には `hall` と `hinc` が残る。
`hjobs`（`jobs` の図版がどれも写しの `Wr`）は、写しの `Wr` が `shape` と `skip` も読むので、この変更では導いていない。

## `itemJobs` の流れ

本体の `itemJobs` は、同じ項目の次の図版 `next` を、前の図版 `prior` の後から `break` が残す流れの全体（`map flowOf before`）で実行する（[5363 行から 5365 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5363-L5365)）。
一方、項目の最初の図版は、前の流れのうち項目の流れ（`map flowOf inside`）で実行する（[5354 行](https://github.com/tett23/golem/blob/6f1115b34689a4bab139ae28f12a32643bb39113/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5354)）。
写しのループは、項目の最初の図版にも次の図版にも、`preK`（写しのキーでは `FlowModel.pre`）の流れを渡す。
`preK` は、図版が項目にあれば、前の流れの `inside` を返す。
`itemPre` は、本体が次の図版に渡す流れの写しである。

二つの図版の間の流れは、どれもその項目の流れである。
写しのキーでは、間の単位は `hcont` で同じ項目にあり、`root_adr0352_i5_itemjobs_copy` は `FlowModel.pre` が前の流れの全体と等しいことを示す。
本体のキー `rekey (sideFlow m sd t)` では、`root_adr0352_i5_itemjobs_keys` が、間の流れのキーがどれも項目のキーであることを示す。
前提は「定理と公理」の節の表のとおりである。
証明は三つの段からなる。

1. `sideFlow` では、間の流れの単位 `u` は二つの図版の間にある。`GW` で `u` は回り込みの図版でないので、`hsdW` から `sd t u = u` で、`hcont` から `u` は同じ項目にある（`side_between`）。
2. `rekey` は、行か図版を持つ流れのキーを変えない（`agree_rekey`）。
3. 行も図版もない流れは、前の図版の `FWrapped` と次の図版の `FWrapped` が同じ項目なので、`itemOwners` がその項目を継ぐ（`K2_rekey`、`H_after`）。

`root_adr0352_i5_itemjobs_pre` は、この結果と `inside_all` から、本体のキーの `preK` が `itemPre` と等しいことを示す。
等しいのはリストそのものなので、行だけでなく、空きや制御の流れも同じである。

## 定理と公理

四つの公開定理は、どれも `propext`、`Classical.choice`、`Quot.sound` だけに依存する（`JobsRunsItemJobsBoundary.lean` の `#print axioms`）。
`check.sh` は、この四件を数え、`JobsRunsItemJobs.lean` に `sorry`、`admit`、`axiom` などがないことを確かめる。

| 定理 | 前提 | 結論 |
| --- | --- | --- |
| `root_adr0352_i5_jobs_hall` | `Classified`、`hunits`、`hsorted` | 写しの `Wr x` はどれも `jobsOf figures` にあり、`jobsOf figures` は昇順である |
| `root_adr0352_i5_itemjobs_copy` | `m.Ok`、`hcont`、`itemOf` が項目 `key` を返す単位は写しでも `key` にあること、前後の図版が `Wr` で、この順にあり、ともに `key` にあること | 写しのキーの `FlowModel.pre` は、前の流れの全体である |
| `root_adr0352_i5_itemjobs_keys` | `m.Ok`、`hcont`、`hsd`、`hgap`、`hlast`、`hsdW`、`GW`、前後の図版がともに `key` にあること | 本体のキーで、前の流れのキーはどれも `key` である |
| `root_adr0352_i5_itemjobs_pre` | `root_adr0352_i5_itemjobs_keys` の前提と、`itemOf` が写しの項目と等しいこと | 本体のキーの `preK` は `itemPre` である |

`hlast` は、`root_adr0352_i5_sideloop_values_inputs` と同じく `hsdW` から導ける。
二つの定理で `itemOf` についての前提の形が違うのは、`root_adr0352_i5_itemjobs_copy` が前の版の `root_adr0352_i5_flow_item` の形に、`root_adr0352_i5_itemjobs_pre` が `root_adr0352_i5_sideloop_values_inputs` の形に合わせたからである。

## 確かめ方

`check-jobs-runs-itemjobs-shape.sh` は、Flow.hs の十八行がそれぞれちょうど一度あることと、`FWrapped` を作る行が一行だけであることを確かめる。
十八行は、`numberUnit` が図版を番号付けする行、`numberFigure` の二つの分岐の五行、`FWrapped` を作る行、`keepsOffPages` の定義、`jobs` の定義、`ComposedUnits` を作る行、`itemJobs` の六行、`jobsFrom` が項目の最初の図版を実行する二行である。

[JobsRunsItemJobsBoundary.lean](../../experiments/pagination-proof/JobsRunsItemJobsBoundary.lean) は、手で与えた単位と図版の列を `#eval` で比べる。
期待値は、`numberFigure`、`jobs`、`itemJobs`、`itemOwners` の規則から手で書いた。

- 六つの図版で、`FWrapped` を出すのは一つ目と六つ目で、`jobs` もその二つである。六つは、除外の領域があり診断のない図版、除外の領域のない図版、除外の領域があり `G07135` でない診断のある図版、除外の領域があり `G07135` のある図版、除外の領域があり診断があって行のない図版、除外の領域があり診断がなく行のない図版である。
- 項目 1 の回り込みの図版、項目 1 の空きと段落、項目 1 の回り込みの図版、項目 2 の段落の列で、本体が二つ目の図版に渡すのは空きと段落である。`itemOwners` は空きに項目 1 を継がせ、写しの `inside` も本体のキーの `inside` も空きと段落を渡す。
- 同じ列で空きと段落の単位を項目 2 にすると（`hcont` が成り立たない）、写しのキーの `inside` は空になり、前の流れの全体と違う。`hcont` が要ることを示す。

Lean に手で入れた五つの変異は、すべて検査で失敗した。

- `itemPre` が最初の流れを落とす変異、`itemPre` が前の図版の後でなく流れの最初から取る変異、`side_between` で `hcont` に渡す項目の順を入れ替える変異は、証明で失敗した。
- `wrappedBy` が診断の有無を読まない変異は、補題 `mem_jobsOf` の証明で失敗した。
- `jobsOf` が除外の領域の有無を読まない変異は、`mem_jobsOf` と `ascending_jobs` の証明で失敗した。

Flow.hs に一時的に入れた四つの変異は、`check-jobs-runs-itemjobs-shape.sh` がすべて拒否した。
変異は、次の図版に `inside` を渡すもの、次の図版の前の流れを終えた項目の後から取るもの、`numberFigure` が作る `FWrapped` の id を変えるもの、別の分岐で `FWrapped` を作るものである。
変異の後に Flow.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsSideLoop.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsItemJobs.olean experiments/pagination-proof/JobsRunsItemJobs.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsItemJobsBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-itemjobs-shape.sh
```

## 残る前提

ループの定理の前提には `hall` と `hinc` が残るが、`jobs` の写しを与えれば、`hunits` と `hsorted` に置き換えられる。
`hunits` は、写しの単位の分類（`Classified`）と本体の `figures` の対応で、写した関数からは導いていない。
`hjobs` は前提のまま残る。

`sideFlow` の前提 `hsd`、`hgap`、`hsdW` と、`sd t i` が `FContinued` の最初の行を持つ脇の段落であることは、前の文書のとおり残る。
`besideParagraphs` が脇の段落、その間の制御、その間の空きだけを取ることと、読み飛ばす制御が `numberOther` で流れを出さないことは、どちらも未確認である。

前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
