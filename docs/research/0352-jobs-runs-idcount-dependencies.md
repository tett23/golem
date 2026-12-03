# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 置いた id の数

## 対象と範囲

この文書は、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) の「`OtherOk` を広げる計画」の二段目を扱う。
二段目は、ループの不変条件が次の単位の先頭 id を数える量を、カーソルの本文の長さから、カーソルに置いた行と図版の id の数に替えることである。
二段目は、三つのプルリクエストに分けて入れる（以下、二段目の一つ目、二つ目、三つ目と呼ぶ。計画の三段目とは別である）。
この文書が記録するのは、二段目の一つ目から三つ目である。
二段目の一つ目は、置いた id の数 `idCount` を定め、`JobsRunsAligned.lean` から `JobsRunsStart.lean` までの定理に `idCount` の版を足す。
二段目の二つ目は、`JobsRunsOuter.lean` から `JobsRunsCommitted.lean` までのループの定理を `idCount` の版に移し、`OtherOk` の三つ目の条件を弱める（「二段目の二つ目」の節）。
二段目の三つ目は、本文の長さで数える版の定理を消し、`idCount` の版に元の名前を付ける（「二段目の三つ目」の節）。
基準は `eda02386f68ae8ecf051285be65f7598c285eaaa`（Build.hs の行番号はこのコミットのもの）と、この文書を書いた三つの変更に含める Lean の変更である。
Lean 4.7.0 で、定理の証明と公理の依存を確認した（一つ目は「一つ目の定理と公理」の節、二つ目は「二段目の二つ目」の「検証」の節、三つ目は「二段目の三つ目」の節）。
この文書の Lean の名前は、それぞれの変更の時点の名前である（「二段目の三つ目」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`Step`、`Counts`、`EngineRun.Inv` と、本文の長さで数える版の `RunCountsT`、`RunInvT`、`runPlacedT` は、[表から番号を振る脇の段落](0352-jobs-runs-aligned-dependencies.md) と [ループが運ぶ表の不変条件](0352-jobs-runs-next-dependencies.md) の定義に従う。
`flowIds`、`sourceIds`、`idsOf` は [流れが取る id](0352-jobs-runs-ids-dependencies.md) の、`retain` と `hret` は [図版の項目、保持、段落の値の写し](0352-jobs-runs-inputs-dependencies.md) の定義に従う。

結果は三つある。
第一に、二行以上の見出しの後を除いて、本体の単位の先頭 id は、その前に置いた行と図版の id の数に等しい。
本文の長さとは、回り込みでない図版の後の単位で食い違う。
第二に、`idCount` で数える版の定理は、本文の長さで数える版と同じ証明の形で成り立つ。
第三に、ループの定理を `idCount` の版に移すと、`OtherOk` の三つ目の条件は、各流れが取る id の数が置く id の数に等しいこと（`Placed`）で足りる。
回り込みでない図版の流れは `Placed` を満たすので、回り込みでない図版を含む原稿で `OtherOk` が成り立たなかった分の前提が外れた。

## 本文の長さと id の数が食い違う理由

本体の番号付けは、単位ごとに取る id の数だけ `nuNext` を進める。
回り込みでない図版は id を一つ取り（[1214 行](https://github.com/tett23/golem/blob/eda02386f68ae8ecf051285be65f7598c285eaaa/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1214)）、見出しは行の数だけ取る（[1342 行](https://github.com/tett23/golem/blob/eda02386f68ae8ecf051285be65f7598c285eaaa/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1342)）。

一方、写しのカーソルは、行と回り込みの図版の id を本文 `text` に、回り込みでない図版の id を図版の列 `figs` に置く。
回り込みでない図版の id は本文に入らないので、図版の後では、本文の長さは次の単位の先頭 id より小さい。
`idCount` は本文の長さと図版の列の長さの和なので、図版の id も数える。

ただし、見出しの二つ目からの行の id は、本文にも図版の列にも置かれない。
写しの見出しの流れは、本文に最初の行の id だけを持つからである。
したがって、二行以上の見出しの後では、`idCount` も先頭 id より小さく、見出しは二段目の後も前提に残る。

計画は、カーソルの本文の長さを、置いた流れの `sourceIds` の長さに替えるとしていた。
`sourceIds` は見出しの残りの行も数えるが、カーソルにはそれらの行の id がないので、カーソルから求まる量にはならない。
そこで、カーソルの本文と図版の列から求まる `idCount` を選び、見出しは前提に残した。
計画は補題を `JobsRunsAligned.lean` と `JobsRunsAdvance.lean` に足すとしていたが、本文の長さは `JobsRunsNext.lean` と `JobsRunsStart.lean` の定理の主張にも現れるので、その二つにも版を足した。

## 定義と定理

`JobsRunsAligned.lean` に、次の定義を足した。

- `idCount st`: カーソル `st` に置いた id の数（`(text st).length + (figs st).length`）。
- `placedCount l`: 流れの列 `l` が置く id の数（`(sourceText l).length + (sourceFigs l).length`）。
- `idCount_of_step`: 行も図版も足さない `Step` は `idCount` を変えないこと。`text_of_step` の `idCount` の版である。
- `CountsN c s`: `c` から `s` までに、`idCount c` から続く番号の行が足され、図版は足されないこと。`Counts` の `idCount` の版である。
- `AlignedN`、`RunCountsTN`、`runPlacedTN`: `Aligned`、`RunCountsT`、`runPlacedT` の、本文の長さを `idCount` に、前の流れの本文の長さを `placedCount` に替えた版。

`idCount_step` は、任意の `Step c s t g` から `idCount s = idCount c + t.length + g.length` を導く。
前の流れと回り込みの図版の id を置いた後の `idCount`（`idCount c + placedCount pre + 1`）は、この式から求まる（`idCount_anchored`）。

本文の長さで数える定理には、名前の末尾に `N` を付けた `idCount` の版を、元の定理の隣に足した。
証明は元の定理と同じ形で、`text_of_step` を `idCount_of_step` に、本文の長さの算術を `idCount_step` に替えた。

| ファイル | 足した定理と構造 |
| --- | --- |
| JobsRunsAligned.lean | `I5_paragraphsT_countsN`、`engine_paragraph_countsN`、`I5_runAtT_stepsN`、`engine_paragraph_fieldN` |
| JobsRunsAdvance.lean | `root_adr0352_i5_engine_paragraph_nextN` |
| JobsRunsNext.lean | `I5_paragraphsT_invN`、`RunInvTN`、`runCountsTN_inv`、`I5_runAtT_inv_stepsN`、`root_adr0352_i5_engine_paragraph_invN`、`root_adr0352_i5_engine_next_invN`、`root_adr0352_i5_engine_runAtT_stepsN` |
| JobsRunsStart.lean | `root_adr0352_i5_engine_runAtT_startN` |

`I5_runAtT_stepsN` の前提 `ha` は、図版の id が `idCount c + placedCount r.pre` に等しいことである。
結論の `runPlacedTN` は、脇の行の番号が `idCount c + placedCount r.pre + 1` から続くことである。

## 一つ目の定理と公理

`#print axioms` の結果では、上の表の定理（構造 `RunInvTN` を除く）と `idCount_step`、`idCount_of_step`、`CountsN.trans`、`idCount_anchored` は、どれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`check.sh` は、四つのファイルに `sorry`、`admit`、`axiom` がないことを確かめる。

## 一つ目の検証と再現

### 写しの境界

[JobsRunsAlignedBoundary.lean](../../experiments/pagination-proof/JobsRunsAlignedBoundary.lean) は、`#eval` で三つの実行を比べる。
この節の検査は `check.sh` が動かす。
期待値は、本体の番号付けの規則から手で書いた。

- 図版 0 の後に回り込みの図版と二つの脇の段落を置く実行は、図版の id を `idCount` の 1 とすると、本文 1 から 5、図版の列 0、`idCount` 6 を残す。置いた id は 0 から 5 を一度ずつで、`runPlacedTN` の述べるとおりである。
- 前の流れのない実行は、本文 0 から 2 を残す。
- 対照として、図版の id を本文の長さの 0 とする実行は、図版 0 と同じ id を回り込みの図版に振る。

### 本体との比較

[IdCountFonts.hs](../../experiments/pagination-proof/IdCountFonts.hs)（以下、観測器）は、実フォントの原稿を本体の `buildFlow` で組み、各単位の先頭 id（`bUnitFirsts`）を、その前に置いた行と図版の id の数と比べる。
原稿は、段落、回り込みでない図版、段落、回り込みの図版と脇の二つの段落、段落、二行の見出し、段落の順である。
置いた id の数は、本体の流れ（`bFlow`）のうち、その単位の id を持つ流れより前の流れの `flowSlotIds` の長さの和に、その流れの中で前にある id の数を足した値である。
`flowSlotIds` は golem-layout の非公開の関数なので、観測器は写しを持ち、写した十三行が BookParts.hs にそのままあることも確かめる。

結果は次のとおりである。

- 見出しまでの 8 個の単位（見出しの単位を含む）では、先頭 id は置いた id の数に等しい。
- そのうち回り込みでない図版の後の 6 個の単位では、出力の先頭 id は本文だけの数より一つ大きい。観測器が検査するのは、食い違う単位があることだけである。
- 見出しの後の 1 個の単位では、先頭 id は置いた id の数より一つ大きい。二行の見出しの二つ目の行の id が数えられないためである。

観測器は `check.sh` から呼ばない。
再現には、check.sh と同じ cabal の環境で、プロジェクトのパッケージを読む runghc を `RUNGHC` に置く。

```sh
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh experiments/pagination-proof/IdCountFonts.hs
```

Lean の定理と境界の比較は、`check.sh` が前の段で作る `JobsRuns.olean` と `PartsFirstIds.olean` までの olean を `LEAN_PATH` に置き、順に作り直して確かめる。

```sh
for f in JobsRunsAligned JobsRunsAdvance JobsRunsNext JobsRunsStart; do
  LEAN_PATH=<olean の場所> lean -o <olean の場所>/$f.olean experiments/pagination-proof/$f.lean
done
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsAlignedBoundary.lean
```

### 変異

Lean に手で入れた四つの変異は、どれも証明が失敗した。

- `idCount` から図版の列の長さを落とす変異（`idCount_step` の `omega` が失敗する）。
- `placedCount` から図版の数を落とす変異（`idCount_anchored` が失敗する）。
- `CountsN` の番号を本文の長さから振る変異（`CountsN.trans` が失敗する）。
- `runPlacedTN` の脇の行の番号から図版の id の一つを落とす変異（`I5_runAtT_stepsN` が失敗する）。

観測器に一時的に入れた二つの変異は、どちらも比較が失敗した。
一つは `slotIds` が図版の id を数えない変異、もう一つは本文だけの数が図版の id も数える変異である。
変異はコミットに含めていない。

## 二段目の二つ目

### ループの定理

`JobsRunsOuter.lean` から `JobsRunsCommitted.lean` までの定理の主張と証明は、本文の長さを `idCount` に、前の流れの本文の長さを `placedCount` に、`Counts` を `CountsN` に、`runPlacedT` を `runPlacedTN` に替えた。
使う定理も、一つ目で足した `N` の版に替えた。
表だけの等式 `hstart`、`hitem`、`houtside`、`hrest` は、前の流れが置く id の数（`placedCount`）で述べる。
前の流れを置く `Step` から `idCount` を求めるのは `idCount_step` である。

`FlowModel.nextFirst` は一段目から取る id で定めている。
`nextFirst_placed` は、流れの全体を、置いた流れの列 `P` と残りに分けると、`nextFirst` が最初の id と `placedCount` の和であることを示す。
一段目の `nextFirst_text`（本文の長さで求めた値との等式）は、この定理に置き換えて消した。
`at_wrapped` は、本文ではなく取る id（`idsOf`）で述べる。
`root_adr0352_i5_flow_start`、`root_adr0352_i5_flow_outside`、`root_adr0352_i5_flow_item`、`root_adr0352_i5_flow_rest` の四つは、取る id の長さを `idsOf_placed` で `placedCount` に移す。

### `Placed` と `OtherOk`

`JobsRunsFlow.lean` の `Placed f` は、流れ `f` が取る id の数が、本文と図版の列に置く id の数に等しいこと（`(flowIds f).length = (flowText f).length + (flowFigs f).length`）である。
`FlowModel.Ok` の欄 `plain` と `OtherOk` の三つ目の条件は、`flowIds f = flowText f` から `Placed f` に弱めた。
`sourceIds_placed` は、各流れが `Placed` を満たす列では、取る id の数が `placedCount` に等しいことを示す。

`Placed` を満たす流れと満たさない流れは、次のとおりである。

- 回り込みでない図版（`figure`、`pageFigure`）は満たす。id は本文でなく図版の列に置かれる。
- 行と回り込みの図版の流れは、取る id が本文と同じなので満たす。
- 箱（`boxed`、`bookPart`）は、中の流れがすべて満たせば満たす。
- 罫のない二行以上の見出しは満たさない。二つ目からの行の id は、取るが置かない。

### 保持が図版を保つこと

`retain` を通した前の流れの `placedCount` を求めるには、保持が本文だけでなく図版の列も保つ必要がある。
そこで、`hret` の隣に前提 `hretF`（`sourceFigs (retain t fs) = sourceFigs fs`）を足した。
`JobsRunsInputs.lean` の `root_adr0352_i5_inputs_hretF` は、`markBookParts` の写し `retainC` について `hretF` を示す。
証明は `hret` と同じ形で、`special` と `wrapLists` が図版の列を保つこと（`special_figs`、`wrapLists_figs`）から導く。

### 本体のキーで回すループ

`JobsRunsSideLoop.lean` の `nextK` は、キーの付いた任意の流れの列から次の単位の先頭 id を求める写しで、ループはこれを本体のキーの流れに使う。
`nextK` も `placedCount` で求めるように変えた。
本体のキーの流れと写しの流れでは、残りの本文と図版の列が等しいので、置く id の数も等しい（`placedCount_eq`）。
本文と図版の列の等式は、前の段の `root_adr0352_i5_side_remaining` にあった。
`root_adr0352_i5_sideloop_left` と `root_adr0352_i5_side_before` には本文の等式しかなかったので、この変更で図版の列の等式を結論に足した。
`pre_text` と `outside_text` は、置く id の数が等しいことを述べる `pre_count` と `outside_count` に替え、`before_text` は図版の列の等式も述べる `before_content` に替えた。

### 検証

境界の比較は、`check.sh` が動かすすべての `JobsRuns*Boundary.lean` で通る。
`JobsRunsEmitBoundary.lean` は、回り込みでない図版（回した図版を含む）、一行の見出し、段落、図版を含む箱、回り込みの図版の流れが `Placed` を満たし、二行の見出しの流れが満たさないことを、`#eval` で確かめる。

Lean に手で入れた五つの変異は、どれも失敗した。

- `Placed` から図版の列の長さを落とす変異（`sourceIds_placed` が失敗する）。
- `nextK` が本文の長さだけを数える変異（`rest_next` が失敗する）。
- `root_adr0352_i5_flow_start` で `hretF` を使わない変異（証明が閉じない）。
- `nextFirst_placed` で `idsOf_placed` を使わない変異（`omega` が失敗する）。
- 境界の `placedB` から図版の列の長さを落とす変異（`JobsRunsEmitBoundary.lean` の比較が失敗する）。

`#print axioms` の結果では、`JobsRunsEmitBoundary.lean` が出力する `sourceIds_placed`、`root_adr0352_i5_flow_ids`、`nextFirst_placed`、`root_adr0352_i5_units_ok` は、どれも標準三公理だけに依存する。
`#print axioms` を出力する境界は九つあり（最も進んだループの定理 `root_adr0352_i5_committed_values_inputs` を含む）、`check.sh` はその出力が標準三公理のほかに依存しないことを確かめる。

## 二段目の三つ目

三つ目では、`JobsRunsAligned.lean` から `JobsRunsStart.lean` までの、本文の長さで数える旧版（旧版の `Aligned`、`text_of_step`、`RunCountsT`、`runPlacedT`、`RunInvT` と、それらを使う定理）を消した。
そのうえで、`idCount` の版から名前の末尾の `N` を除き、元の名前を付けた。
たとえば、`I5_runAtT_stepsN` は `I5_runAtT_steps` に、`RunInvTN` は `RunInvT` に、`root_adr0352_i5_engine_runAtT_startN` は `root_adr0352_i5_engine_runAtT_start` になった。
`CountsN` は、Physical.lean の `Counts`（本文の長さで数える）がほかの証明で使われるので、名前を変えていない。
この節より前の節は、それぞれの変更の時点の名前で書いている。
消した定理を使う証明は、二つ目の後には残っていなかったので、ほかのファイルは名前の付け替えだけが変わる。
`check.sh` は三つ目の後も通り、`JobsRunsAligned.lean` から `JobsRunsCommitted.lean` までのすべての `JobsRuns*Boundary.lean` の比較と、公理を出力する九つの境界の確かめも通った。

## 残る前提と次の段

二段目で、回り込みでない図版の分の前提が外れた。
罫のない二行以上の見出しは `Placed` を満たさないので、その見出しを含む原稿では `OtherOk` が前提に残る。
行のない見出し、罫のある二行以上の見出し、二つ目からの詩の行は、`Placed` は満たすが取る id の条件を満たさないので、これも前提に残る。
次の段は、計画の三段目（二つ目からの詩の行を前の単位の `FStanza` に足すこと）である。
三段目は [二つ目からの詩の行](0352-jobs-runs-stanza-dependencies.md) で実装し、二つ目からの詩の行の分の前提が外れた。
