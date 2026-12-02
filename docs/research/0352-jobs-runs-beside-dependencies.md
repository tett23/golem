# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): ループの図版の列と、脇の段落の範囲

## 対象と範囲

この文書は、[ループの図版と、項目の次の図版の前の流れ](0352-jobs-runs-itemjobs-dependencies.md) で残した二つのことを扱う。
一つ目は、`root_adr0352_i5_jobs_hall` をループの定理に合わせ、ループの定理の前提から `hall` と `hinc` を外すことである。
二つ目は、`sideFlow` の前提 `hsd`、`hgap`、`hsdW` を、`besideParagraphs` の写しと `numberOther` の分岐から導くことである。
基準は `415335fd1e3ed7f0306463827fb44ae5323ae7b2`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsBeside.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した（「定理と公理」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`Wr`、`Classified`、`sideFlow`、`sd`、`besideGo`、`controlAt`、`Fig`、`wrappedBy`、`jobsOf`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は二つある。
第一に、ループの図版の列を本体の `jobs` の写し `jobsOf figures` とし、`hall` と `hinc` を `hunits` と `hsorted` に置き換えたループの定理を置いた（`root_adr0352_i5_jobs_values_inputs`）。
第二に、`sd t i` が `i` か、自由な配置で回り込みの図版 `i` の脇の段落の一つであること（`SideOf`）と、`numberOther` が流れを出さない単位に写しも流れを出さないこと（`Quiet` についての前提 `hquiet`）から、`hsd`、`hgap`、`hsdW` を導いた（`root_adr0352_i5_beside_side`）。
二つを合わせたループの定理が `root_adr0352_i5_beside_values_inputs` である。
前の文書が未確認とした二つの事実は、Flow.hs を読んで確かめ、読んだ行を検査で固定した（「確かめた二つの事実」の節）。

## `hall` と `hinc` を外したループの定理

`root_adr0352_i5_jobs_values_inputs` は、`root_adr0352_i5_sideloop_values_inputs` の図版の列 `jobs` を `jobsOf figures` とした定理である。
前提の `hall` と `hinc` は、`root_adr0352_i5_jobs_hall` の結論で与える。
そのため、前提は `figures` と、`hunits`（写しが回り込みの図版とする単位は、`figures` にあって `wrappedBy` が真の項目の単位であること）と、`hsorted`（`figures` の項目の単位が昇順であること）に替わる。
`hjobs`（`jobsOf figures` の図版がどれも写しの `Wr`）は前提に残る。

## 脇の段落の範囲

`besideParagraphs` は、図版の次の単位から、`beside` のキーを取り、`besideControlFlow` が流れを与える単位を読み飛ばし、ほかの単位で止まる（[4403 行から 4408 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4403-L4408)）。
写しの `besideGo` はこの `go` で、`besidesOf m t i` は、表 `t` のキーと `m.current` の種類について図版 `i` の次の単位から `besideGo` を回した列である。
`besideGo_between` は、`besideGo` が取る単位 `x` と始めの単位の間の単位が、どれも表のキーか制御であることを示す。

`Quiet m free t u` は、`numberOther` が流れを出さない単位のうち、脇の段落の範囲に現れるものである。

- 表のキーである単位。本体では `cuBesides` の単位で、`numberOther` の二つ目の分岐が流れを出さない（[4797 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4797)）。
- 自由な配置で、回り込みの図版 `i` と `besidesOf m t i` の単位 `x` の間にある制御。本体では `cuBesideControls` の単位で、`numberOther` の最初の分岐が流れを出さない（[4796 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4796)）。

`SideOf m free sd` は、`sd t i` が `i` でなければ、自由な配置で、`i` が回り込みの図版で、`sd t i` が `besidesOf m t i` にあることである。
`root_adr0352_i5_beside_side` は、`SideOf` と `hquiet` から三つの前提を導く。

1. `hsd`: `besideGo` が取る単位は始めの単位より前でないので、`sd t i` は `i` より前でない（`besideGo_lower`）。
2. `hsdW`: `SideOf` の結論である。
3. `hgap`: `i` と `sd t i` の間の単位は、`besideGo_between` から表のキーか制御で、どちらも `Quiet` である。

## 確かめた二つの事実

前の文書は、`besideParagraphs` が脇の段落を返し、その間の制御と空きだけを読み飛ばすことと、読み飛ばす制御が `numberOther` で流れを出さないことを未確認とした。
この変更では、次の行を読んで、二つの事実を確かめた。

- `besideParagraphs` が返すのは `beside` のキーだけで、読み飛ばすのは `besideControlFlow` が `Just` を返す単位だけである（[4403 行から 4408 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4403-L4408)）。空きの単位 `UGap` も `besideControlFlow` が流れを与える単位なので（[4415 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4415)）、空きは制御に含まれる。
- `numberFigure` の脇の段落は `besideRows` の段落で、`besideRows` の段落は `besideParagraphs` の列である（[4360 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4360)、[4366 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4366)、[4841 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4841)）。`FContinued` の行は、この段落の行のうち `narrowCount` より後のものである（[4866 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4866)）。
- `numberUnit` は、表組みでない単位を `numberOther` と `headingAndTocLines` で番号付けする（[4680 行から 4682 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4680-L4682)）。`headingAndTocLines` は流れを変えない（[4781 行から 4791 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4781-L4791)）。
- `numberOther` の最初の二つの分岐は、`cuBesideControls` と `cuBesides` の単位に流れを出さない（[4795 行から 4797 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4795-L4797)）。
- `cuBesideControls` は、自由な配置で、`jobs` の図版の次の単位から最後の脇の段落の前の単位までの制御である（[5157 行から 5163 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5157-L5163)、[4575 行](https://github.com/tett23/golem/blob/415335fd1e3ed7f0306463827fb44ae5323ae7b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4575)）。

`hquiet` が本体と合うかは、前の文書から辿る三つの対応に立つ。
写しの制御（`controlAt`）は `besideControlFlow` が `Just` を返す単位であり（`Classified`）、表 `t` のキーは `cuBesides` のキーであり（`FirstKeys` と、ループが値だけを書き換えること）、`free` は本体の自由な配置の印である。
`hquiet` はどの表 `t` についても求めるが、`Quiet` が読むのは表のキーだけなので、ループが渡す表では `cuBesides` のキーを読むことになる。
`Quiet` の制御は、写しの回り込みの図版と、その脇の段落 `x` の間にある。
`root_adr0352_i5_jobs_hall` から写しの回り込みの図版は `jobs` にあり、`x` は最後の脇の段落より後でないので、`Quiet` の制御は `cuBesideControls` に含まれる。
したがって、三つの対応のもとで、本体は `Quiet` の単位に流れを出さず、前提 `hquiet` は本体の振る舞いと食い違わない。
ただし、`hquiet` は写しの `emit` についての前提で、写しの `other` の写した関数からは導いていない。

## 定理と公理

三つの公開定理は、どれも `propext`、`Classical.choice`、`Quot.sound` だけに依存する（`JobsRunsBesideBoundary.lean` の `#print axioms`）。
`check.sh` は、この三件を数え、`JobsRunsBeside.lean` に `sorry`、`admit`、`axiom` などがないことを確かめる。

| 定理 | 前提 | 結論 |
| --- | --- | --- |
| `root_adr0352_i5_beside_side` | `SideOf`、`hquiet` | `hsd`、`hgap`、`hsdW` |
| `root_adr0352_i5_jobs_values_inputs` | `root_adr0352_i5_sideloop_values_inputs` の前提から `hall` と `hinc` を除き、`hunits` と `hsorted` を足したもの | 図版の列を `jobsOf figures` とした `root_adr0352_i5_sideloop_values_inputs` の結論 |
| `root_adr0352_i5_beside_values_inputs` | `root_adr0352_i5_jobs_values_inputs` の前提から `hsd`、`hgap`、`hsdW` を除き、`SideOf` と `hquiet` を足したもの | `root_adr0352_i5_jobs_values_inputs` の結論 |

`SideOf` と `Quiet` の自由な配置の印 `free` は、`root_adr0352_i5_sideloop_values_inputs` の前提 `hfirst` が読む `free` と同じ変数である。

## 確かめ方

`check-jobs-runs-beside-shape.sh` は、Flow.hs の十九行がそれぞれちょうど一度あることと、次の四つを確かめる。
[root ADR 0497](../adr/0497-split-flow-style-and-file-by-responsibility.md) で Flow.hs を `Golem/Typeset/Flow/` の下のモジュールに分けた後は、検査はそれらのモジュールを合わせた中で行を数える。

- `numberOther` が、`cuBesideControls` と `cuBesides` の分岐から始まること。
- `ownedControls` が、自由な配置でなければ空であること（`if not free` の行は Flow.hs に二つあるので、`ownedControls` の次の二行として確かめる）。
- `headingAndTocLines` が `nuFlow` を変えないこと。
- `ComposedUnits` の七つの欄がこの順にあり、`composed` が `ownedControls` を渡す七つ目の欄が `cuBesideControls` であること。

十九行は、`besideParagraphs` の四行、`besideRows` の二行、`numberFigure` が脇の段落の行を作る三行、`numberUnit` の三行、`numberOther` の頭と二つの分岐の三行、`ownedControls` の三行、`composed` を作る行である。

[JobsRunsBesideBoundary.lean](../../experiments/pagination-proof/JobsRunsBesideBoundary.lean) は、手で与えた単位の種類と表のキーで、`besidesOf` と、単位の数で範囲を限った `Quiet` を `#eval` で比べる。
期待値は、`besideParagraphs` と `ownedControls` の規則から手で書いた。
単位は、回り込みの図版、脇の段落、制御、脇の段落、制御、ほかの単位、表のキーでない段落の順である。

- 図版の `besidesOf` は二つの脇の段落を取り、二つの制御を読み飛ばし、ほかの単位で止まる。始めの単位の次がほかの単位の場合（制御の単位から始める）と、始めの単位が最後の単位の場合は、空である。
- 自由な配置では、二つの脇の段落と、その間の制御が `Quiet` である。最後の脇の段落の後の制御は、本体の `ownedControls` に入らないので `Quiet` でない。自由な配置でなければ、間の制御も `Quiet` でないので、図版から二つ目の脇の段落までの間に `Quiet` でない単位がある。
- 図版から脇の段落までの間の単位は、どれも `Quiet` である。図版から表のキーでない段落までの間には、`Quiet` でない単位がある。`SideOf` が要ることを示す。

Lean に手で入れた七つの変異は、すべて検査で失敗した。

- `Quiet` が表のキーを含まない変異、`Quiet` の制御が図版の前にあるとする変異、`SideOf` が回り込みの図版を求めない変異、`SideOf` が自由な配置を求めない変異、`besideGo_between` の結論が制御を含まない変異、`root_adr0352_i5_jobs_values_inputs` の `hunits` が `wrappedBy` を読まない変異は、証明で失敗した。
- `besidesOf` が図版の次でなく図版から始める変異は、証明を通り、`#eval` の比較で失敗した。

Flow.hs に一時的に入れた八つの変異は、`check-jobs-runs-beside-shape.sh` がすべて拒否した。
変異は、`besideParagraphs` が図版から始めるもの、`besideParagraphs` が制御も取るもの、`numberOther` から `cuBesideControls` の分岐を除くもの、`numberOther` の先頭に流れを出す分岐を足すもの、`ownedControls` が最後の脇の段落まで取るもの、`ownedControls` の自由な配置の条件を逆にするもの、`headingAndTocLines` が流れを変えるもの、`ComposedUnits` の二つの欄を入れ替えるものである。
変異の後に Flow.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsItemJobs.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsBeside.olean experiments/pagination-proof/JobsRunsBeside.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsBesideBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-beside-shape.sh
```

## 残る前提

`hsd`、`hgap`、`hsdW` は、`SideOf` と `hquiet` に置き換わった。
`SideOf` は、前の文書の「`sd t i` が `FContinued` の最初の行を持つ脇の段落であること」のうち、脇の段落であることだけを求める。
`FContinued` の最初の行を持つ段落が `sd t i` であることは、ループの定理が使わないので、前提に置いていない。
`hquiet` は、写しの `emit` が本体の `numberOther` と同じく `Quiet` の単位に流れを出さないことで、写しの `other` の写した関数からは導いていない。

`hunits` と `hsorted` は、ループの定理の前提に残る。
`hsorted` は `Map.toList` がキーの昇順で項目を返すことで、写した行からは導けない。
`hunits` は、写しの単位の分類（`Classified`）と本体の `figures` の対応で、どちらも本体から写した関数を持たないので、導いていない。
`hjobs` も前提に残る。

表に入れる値の行の数の前提 `hsize`、`hb`、`hrows` と、[`OtherOk` を広げる計画](0352-jobs-runs-owners-dependencies.md#otherok-を広げる計画) は、この変更では扱っていない。
前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
