# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 流れが取る id

## 対象と範囲

この文書は、[流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) の「`OtherOk` を広げる計画」の一段目を扱う。
一段目は、番号付けの写しが数える id を、流れの本文（`flowText`）から切り離すことである。
基準は `c1e9f0e88064c2d34e84620b0d2766b000aa4ae5`（Build.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める Lean の変更である。
定義を変えたのは `JobsRunsFlow.lean` と `JobsRunsEmit.lean` で、`JobsRunsKeys.lean` と `JobsRunsSideLoop.lean` は証明をこの定義に付け替え、`root_adr0352_i5_flow_rest` と `next_none` には前提 `ok : m.Ok` を足した。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した（「定理と公理」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`emitFlows`、`nextFirst`、`OtherOk`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は二つある。
第一に、流れが取る id の列 `flowIds` を定め、`FlowModel.Ok` が単位の流れに求める条件を、取る id の条件（`takes`）と、各流れの id が本文であるという条件（`plain`）に分けた。
`nextFirst` は取る id から求め、流れの全体が最初の id から順に id を取ること（`root_adr0352_i5_flow_ids`）は `plain` なしに成り立つ。
第二に、`OtherOk` の本文の条件を、取る id の条件と `plain` に替え、`FContinued` の条件と合わせて三つにした。
回り込みでない図版と、罫のない二行以上の見出し（`FHeading`）の流れは、取る id の条件を満たし、`plain` だけを満たさない。
したがって、この変更で外れた前提はない。
さらに、新しい条件は前の条件を導くが、逆は導かない。
`plain` は流れごとに求めるので、たとえば単位の id の行の流れに、どの単位の id でもない図版の流れを足した流れの列は、前の条件を満たし、新しい条件を満たさない。
本体の単位が自分の id でない図版を出すことはないと考えるが、未確認である。
最も進んだ定理の前提の名前は変わらないが、中身はこの分だけ強くなった。
残る `plain` は、ループの不変条件が本文の長さで id を数えることから来る前提で、計画の二段目で外す。

## 本文と id が食い違う理由

本体の番号付けは、単位ごとに取る id の数だけ `nuNext` を進める。

- 回り込みでない図版は、`FFigure` か、回した図版なら `FPageFigure` を一つ出し、id を一つ取る（[1210 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1210)、[1211 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1211)、[1214 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1214)）。
- 見出しは、`numberedLines` が自分の id から振った行をすべて一つの `FHeading` に入れ、行の数だけ id を取る（[1278 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1278)、[1281 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1281)、[1307 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1307)、[1342 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1342)）。

一方、写しの本文 `flowText` は、図版の流れに id を持たせず（図版の id は `flowFigs` に入る）、見出しの流れには最初の行の id だけを持たせる。
前の `FlowModel.Ok` は、単位の流れの本文が単位の id の列であること（`sourceText (emit t i n c) = ids n c`）を求めたので、この二種の単位を含む写しでは成り立たなかった。

## 流れが取る id

`JobsRunsFlow.lean` の `flowIds` は、流れが取る id を流れの順に並べた列である。
`flowText` との違いは、次の五つの構成子（三種）だけである。

- 回り込みでない図版（`figure`、`pageFigure`）は、図版の id 一つを取る。
- 見出し（`heading`）は、最初の行の id と、二つ目からの行の id を取る。行がないときは、`flowText` と同じく 0 を一つ取る。
- 箱（`boxed`、`bookPart`）は、中の流れが取る id を取る。

`sourceIds` は流れの列の `flowIds` を連結した列で、`idsOf` はキーの付いた流れの列のそれである。
`sourceIds_plain` は、各流れの `flowIds` が `flowText` と等しい列では、`sourceIds` が `sourceText` と等しいことを示す。

計画は流れが取る id の数 `idWeight` を別に定めるとしていたが、`flowIds` の長さがそれに当たるので、別には定めていない。

## `FlowModel.Ok` と `nextFirst`

`FlowModel.Ok` の欄 `text` を、二つの欄に分けた。

- `takes`: 単位の流れが取る id は、単位の最初の id からの id の列である（`sourceIds (emit t i n c) = ids n c`）。
- `plain`: 単位の各流れの id はその本文である（`flowIds f = flowText f`）。

前の欄 `text` は、二つから導く定理 `Ok.text` になったので、`text` を使う証明はそのまま残る。
`nextFirst` は、流れの全体と残りの流れが取る id の数から、次の単位の最初の id を求める。
`root_adr0352_i5_flow_ids` は、`takes` だけから、流れの全体が番号付けの最初の id から順に id を取ることを示す。
`nextFirst_text` は、`Ok` のもとで `nextFirst` が本文の長さから求めた値と等しいことを示し、ループの定理はこの等式を通して、前の証明のまま成り立つ。
回り込みの図版の id を求める `at_wrapped` は、本文の長さで述べたまま残した。
ループの不変条件が本文の長さで id を数える間は、本文で述べるほうが証明を変えずに済むためである。

`JobsRunsEmit.lean` の `OtherOk` は、回り込みの図版でない単位の流れに、取る id の条件、`FContinued` で始まらないこと、各流れの id が本文であることの三つを求める。
`root_adr0352_i5_units_ok` は、回り込みの図版の流れが三つ目を満たすことを示し、`OtherOk` から `FlowModel.Ok` を導く。

## 定理と公理

| 定理 | ファイル | 前提と結論 |
| --- | --- | --- |
| `sourceIds_plain` | JobsRunsFlow.lean | 各流れの `flowIds` が `flowText` と等しい列では、`sourceIds` は `sourceText` である。 |
| `FlowModel.root_adr0352_i5_flow_ids` | JobsRunsFlow.lean | `Ok` のもとで、番号付けの流れの全体は、最初の id から単位の取る id の和だけの id を順に取る。証明は `takes` だけを使う。 |
| `FlowModel.nextFirst_text` | JobsRunsFlow.lean | `Ok` のもとで、取る id から求めた `nextFirst` は本文の長さから求めた値と等しい。 |
| `root_adr0352_i5_units_ok` | JobsRunsEmit.lean | 回り込みの図版の流れを写し、ほかの単位に `OtherOk` を置くと、`FlowModel.Ok` が成り立つ。 |

`#print axioms` の結果では、四つとも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`check.sh` は、この出力が標準三公理のほかに依存しないことを確かめる。

## 検証と再現

写した行は、[check-jobs-runs-ids-shape.sh](../../experiments/pagination-proof/check-jobs-runs-ids-shape.sh) が固定する。
固定するのは、回り込みでない図版の二つの流れの行と id を一つ取る行、見出しの行の列と行に番号を振る行、`FHeading` に行を入れる行、行の数だけ id を取る行である。

[JobsRunsEmitBoundary.lean](../../experiments/pagination-proof/JobsRunsEmitBoundary.lean) は、`#eval` で取る id を比べる。
期待値は、上の行から手で書いた。

- 回り込みでない図版は、回していてもいなくても、id 5 の一つを取る。
- 見出しは、一行、二行、三行のとき、5 からその数の id を取る。
- 回り込みの図版の流れは、脇の行の数によらず、単位の id を取る。
- 図版と二行の見出しは、本文には単位の id をすべては持たない。`OtherOk` の取る id の条件を満たし、`plain` を満たさないのはこのためである。
- 対照として、行のない見出しは id を取らないが、写しの流れは 0 を一つ取る。行のない見出しは、取る id の条件も満たさない。
- 詩の流れは詩の行の id を取る。二つ目からの詩の行が前の単位の `FStanza` に足されることは写していない（計画の三段目）。

Lean に手で入れた七つの変異は、証明か境界の比較で失敗した。

- `flowIds`: 図版が id を取らない変異、見出しが最初の行の id だけを取る変異、`sourceIds` が後の流れを落とす変異。
- `FlowModel.Ok`: `plain` を落とす変異、`takes` が一つ後から id を取る変異。
- `nextFirst` が一つ少なく数える変異と、`OtherOk` から三つ目の条件を落とす変異。

Build.hs に一時的に入れた六つの変異は、`check-jobs-runs-ids-shape.sh` がすべて拒否した。
変異は、図版が id を二つ取るもの、図版の流れを次の id に置くもの、回した図版の流れを次の id に置くもの、見出しが id を一つだけ取るもの、見出しの行を次の id から振るもの、見出しの流れに最初の行だけを入れるものである。
変異の後に Build.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsGuard.olean` までの olean を `LEAN_PATH` に置き、`JobsRunsFlow.lean` から順に作り直す。

```sh
for f in JobsRunsFlow JobsRunsKeys JobsRunsBase JobsRunsVerses JobsRunsUnits; do
  LEAN_PATH=<olean の場所> lean -o <olean の場所>/$f.olean experiments/pagination-proof/$f.lean
done
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsEmit.olean experiments/pagination-proof/JobsRunsEmit.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsEmitBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-ids-shape.sh
```

## 残る前提と次の段

`OtherOk` の三つ目の条件（各流れの id が本文であること）が残る。
この条件は、ループの不変条件がカーソルの本文の長さで次の id を数えることから来る。
回り込みでない図版の id は本文でなく図版の列に入り、見出しの二つ目からの行の id はどこにも置かれないので、本文の長さは id の数と合わない。
計画の二段目は、ループの不変条件の「カーソルの本文の長さ」を、置いた流れが取る id の数に替えて、この条件を外す。
二段目の二つ目で、この条件は各流れが取る id の数が置く id の数に等しいこと（`Placed`）に弱め、回り込みでない図版の分は外れた（[置いた id の数](0352-jobs-runs-idcount-dependencies.md)）。
計画は補題を `JobsRunsAligned.lean` と `JobsRunsAdvance.lean` に足すとしていたが、不変条件のカーソルの本文の長さは `JobsRunsAligned.lean` から `JobsRunsCommitted.lean` までの定理の主張に現れるので、二段目はそれらの主張と証明も書き直すことになると見ている。

ほかに、行のない見出し、罫のある二行以上の見出し（`FRuled` の流れの `ruledText` は最初の行の id だけを持つ、[1303 行](https://github.com/tett23/golem/blob/c1e9f0e88064c2d34e84620b0d2766b000aa4ae5/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1303)）、二つ目からの詩の行（計画の三段目）が残る。
これらは取る id の条件も満たさない。
前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
