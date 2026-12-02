# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 回り込みの図版の流れと単位の項目の写し

## 対象と範囲

この文書は、[単位の写しと最初の表](0352-jobs-runs-units-dependencies.md) で残した前提のうち、`mok`（`FlowModel.Ok`）と `hcont` を扱う。
基準は `e80ba3ef618872499df8945117c73fb813781624`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsEmit.lean` と `JobsRunsFlow.lean` の変更である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`UnitClass`、`FlowModel.Classified`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は三つある。
第一に、変更前の `FlowModel.Ok` は、回り込みの図版を一つでも持つ写しでは成り立たなかった。
第二に、回り込みの図版の流れを `numberFigure` から写し、`mok` を、ほかの単位の流れについての前提 `OtherOk` にした。
第三に、`itemOwners` を写し、`hcont` を、id を持つ単位の項目が連続するという入力の前提 `Contiguous` にした。

## 変更前の `FlowModel.Ok` が成り立たなかったこと

変更前の `FlowModel.Ok` は、矛盾する二つの欄を持っていた。
欄 `text` は、どの単位 `i`、最初の id `n`、id の数 `c` でも、`emit t i n c` の本文が `ids n c` であることを求める。
欄 `wrapped` は、`Wr i` の単位について、どの `c` でも `emit t i n c` が `.wrapped n x bs` で始まることを求めていた。
`c = 0` のとき、前者は本文が空であることを、後者は本文が `n` で始まることを求める。
そのため、`Wr` の単位を一つでも持つ写しは `Ok` を満たさず、図版の列 `jobs` が空でないとき、`root_adr0352_i5_flow_jobsFromT_units` とそこへ至る定理の前提は満たせなかった。
変更前の定義で `m.Ok → m.Wr j → False` を証明し、確かめた（この証明はコミットに含めていない）。
`root_adr0352_i5_wrapped_needs_ids` は、その中心にある等式の否定（`.wrapped n x bs` の本文は `ids n 0` でない）を残す。

そこで、`Ok.wrapped` を、`0 < c` のときだけを求める形に変えた。
番号付けは回り込みの図版に自分の id 一つと脇の行の数だけの id を与えるので（`counts_drop`）、ループが読む `c` はいつも正である（`counts_pos`）。
`wrapped` を使う四か所（`locate_flow`、`afterWrapped_flow`、`locate_after`、`wrapped_head`）は、この正であることを渡す形に直した。
補題 `locate` の前提 `hw` も、位置 `k` の数 `c`（`cs.drop k = c :: cs.drop (k + 1)`）についてだけ求める形にした。
`JobsRunsFlow.lean` を読む `JobsRunsKeys.lean`、`JobsRunsBase.lean`、`JobsRunsVerses.lean`、`JobsRunsUnits.lean` は、変えずにそのまま検査を通る。
`root_adr0352_i5_units_ok_wrapped` は、回り込みの図版と二行の段落からなる写し `sample` が、変えた `Ok` を満たし、`Wr 0` を持つことを示す。

## 回り込みの図版の流れ

`numberFigure` は、回り込みの図版に `nextId` を与え、脇の段落の行に `nextId + 1` から順に id を与える（[4928 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4928)、[4683 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4683)）。
その行を `narrowCount` で分け（[4933 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4933)）、前を `FWrapped` に、残りがあればそれを `FContinued` に置く（[4937 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4937)）。
`wrappedFlows` はこれを写したもので、id がないとき（表 `t` にキーがある単位や飛ばす単位）は流れを出さない。
`Wrap` は、範囲、`narrowCount`、最後の段落の保持の三つで、写しの入力である。

`unitEmit` は、`UnitClass.wrapped` の単位に `wrappedFlows` を、ほかの単位に入力 `other` を使う。
`root_adr0352_i5_units_ok` は、`Classified` と、`other` についての前提 `OtherOk` から `m.Ok` を導く。
`OtherOk` は、回り込みの図版でない単位の流れが自分の id をそのまま持つことと、`FContinued` で始まらないことである。

`OtherOk` は、本体の単位を写した流れのどれでも成り立つわけではない。
次の三つの単位は、自分の id と、[Physical.lean](../../experiments/pagination-proof/Physical.lean) の `flowText` が流れに与える本文が合わない。

- 回り込みでない図版は id を一つ取る（[4948 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4948)）が、写しの `flowText` は `.figure` に本文を与えない。
- 二行以上の見出しは行の数だけ id を取る（[5083 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5083)）が、`flowText` は `.heading` に最初の行の id だけを与える。
- 二つ目からの詩の行は、前の単位の `FStanza` に行を足す（[5066 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5066)）ので、単位ごとに流れを並べる `emitFlows` の形に合わない。

したがって、これらの単位を含む原稿は、`FlowModel` の形のままでは前提を満たさない。
満たすには、`FlowModel` が単位ごとの流れと id の対応を、これらの単位について別の形で持つ必要がある。

## 単位の項目

`itemOwners` は、流れごとに、その最初の id 以下で最大の最初の id を持つ単位を所有者とする（[5683 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5683)）。
id のない流れ（制御）は、前後の所有者の一番外の項目が同じとき、前の所有者を受け継ぐ。
`remainingKeyed` は、所有者の一番外の項目をキーとする（[5398 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5398)）。
`JobsRunsEmit.itemOwners` は、この関数の `mapAccumR`、`mapAccumL`、`fill` の行を写し、所有者を求める `owners`、`owner`、`raw` の三行を、単位ごとの入力 `raw` に置き換えたものである。
そのため、最初の id から所有者を求める部分は証明の対象の外にある。
`raw` の各要素は、id を持たない単位では `none`、id を持つ単位では `some` である。
`some` の中身は、一番外の項目があれば `some` とその項目、なければ `none` である。
`itemKey raw i` は、単位 `i` のキーである。

`root_adr0352_i5_items_hcont` は、`Contiguous raw` から、`itemKey` が `hcont` の形を満たすことを導く。
`Contiguous` は、id を持つ単位のうち同じ一番外の項目を持つ二つの間にある、id を持つ単位が同じ項目を持つことである。
`uFrames` は Flow.hs の外で作られるので、この性質は Flow.hs の写しからは導けない。
証明は、`owners_spec` で各単位の所有者を前後の所有者（`PrevOK`、`NextOK`）で表し、端の単位から間の単位へ項目を運ぶ。

`root_adr0352_i5_flow_jobsFromT_emit` は、`root_adr0352_i5_flow_jobsFromT_units` の前提 `mok` を `hemit : m.emit = unitEmit ...` と `hother : OtherOk units other` に、`hcont` を `hkeys : ∀ i, m.keyOf i = itemKey raw i` と `hr : Contiguous raw` に置き換える。

## 定理と公理

主な結果は次の五つである。
完全名は、どれも `JobsRunsEmit.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_units_ok` | [JobsRunsEmit.lean 87 行](../../experiments/pagination-proof/JobsRunsEmit.lean#L87) | `Classified`、`unitEmit`、`OtherOk` のもとで、`m.Ok`。 |
| `root_adr0352_i5_wrapped_needs_ids` | [JobsRunsEmit.lean 119 行](../../experiments/pagination-proof/JobsRunsEmit.lean#L119) | 前提なしで、`.wrapped n x bs` の本文は `ids n 0` でない。 |
| `root_adr0352_i5_units_ok_wrapped` | [JobsRunsEmit.lean 149 行](../../experiments/pagination-proof/JobsRunsEmit.lean#L149) | 前提なしで、`sample.Ok` と `sample.Wr 0`。 |
| `root_adr0352_i5_items_hcont` | [JobsRunsEmit.lean 360 行](../../experiments/pagination-proof/JobsRunsEmit.lean#L360) | `Contiguous raw` のもとで、`itemKey raw` は `hcont` の形を満たす。 |
| `root_adr0352_i5_flow_jobsFromT_emit` | [JobsRunsEmit.lean 416 行](../../experiments/pagination-proof/JobsRunsEmit.lean#L416) | `root_adr0352_i5_flow_jobsFromT_units` の結論。前提 `mok`、`hcont` を置かない。 |

`#print axioms` の結果では、五つの定理と `root_adr0352_i5_flow_jobsFromT_units` は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
補題 `owners_spec` は、どの公理にも依存しない。
`JobsRunsEmit.lean` と `JobsRunsFlow.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  WT[wrappedFlows_text] --> UO[units_ok]
  WW[wr_wrapped] --> UO
  UO --> UW[units_ok_wrapped]
  OS[owners_spec] --> IS[itemKey_spec]
  IS --> IH[items_hcont]
  FK[fill_key] --> IH
  UO --> FE[flow_jobsFromT_emit]
  IH --> FE
  FU[JobsRunsUnits.flow_jobsFromT_units] --> FE
```

## 検証と再現

[JobsRunsEmitBoundary.lean](../../experiments/pagination-proof/JobsRunsEmitBoundary.lean) は、`#eval` の比較 14 件と三つの確かめを持つ。
流れの比較 6 件は、id がないとき、図版だけのとき、行がすべて脇に入るとき、行がちょうど `narrowCount` のとき、一行が続くとき、脇に行がないときである。
キーの比較 8 件は、単位がないとき、同じ項目の間の制御、二つの制御、違う項目の間の制御、項目の後の制御、最初の制御、最後の制御、項目のない単位の間の制御である。
期待値は `numberFigure` と `itemOwners` の分岐から手で書いた。
あわせて、流れが id を持つこと、`sample` の流れが id を持ち図版から始まること、回り込みでない図版と二行の見出しの流れが自分の id を持たないことを確かめる。

`JobsRunsEmit.lean` に手で入れた七つの変異は、すべて証明で失敗した。

- 図版の id を一つずらす変異、`FContinued` を落とす変異、脇の行と続く行を入れ替える変異、行の id を一つずらす変異。
- `itemOwners` の項目の比較を落とす変異、`mapAccumR` が後の所有者を運ばない変異、受け継ぐ所有者を前の所有者にする変異。

本体との一致は、[check-jobs-runs-emit-shape.sh](../../experiments/pagination-proof/check-jobs-runs-emit-shape.sh) で確かめる。
この検査は、写した Flow.hs の九行がそれぞれソースにそのまま一度あることと、`itemOwners` の全体が写した十五行と同じことを確かめる。
本体に一時的に入れた七つの変異は、この検査がすべて拒否した。
`narrowCount` に一を足す変異、`FContinued` の条件を落とす変異、脇の行の id を `nextId + 2` から始める変異、項目の比較を落とす変異、`mapAccumR` が後の所有者を運ばない変異、キーを一番内の項目にする変異、前の所有者を更新しない変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsEmit.olean experiments/pagination-proof/JobsRunsEmit.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsEmitBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-emit-shape.sh
```

## 残る接続

`root_adr0352_i5_flow_jobsFromT_emit` に残る前提は、次のとおりである。

- 回り込みの図版でない単位の流れについての `OtherOk`（`hother`）。
  回り込みでない図版、二行以上の見出し、二つ目からの詩の行を含む原稿では成り立たない（「回り込みの図版の流れ」の節）。
- `raw` が本体の単位の id の有無と一番外の項目を写すこと（`hkeys` が読む `raw`）と、`Contiguous`（`hr`）。
  写しの粒度は単位で、本体の `itemOwners` の粒度は流れである。
  そのため、id を持つ単位が出す id のない流れ（表組み `numberTable` の後の `FSpace`、段落の前の `FSection` と後の `FKeepNext`）のキーは、写しでは単位のキー、本体では前後の所有者から決まるキーで、食い違うことがある（[4801 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4801)、[5056 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5056)、[5057 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5057)）。
  自由な配置では脇の段落も最初の id を持つ（[5296 行](https://github.com/tett23/golem/blob/e80ba3ef618872499df8945117c73fb813781624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5296)）ので、`FContinued` の所有者は図版でなく脇の段落になる。
- `Wrap` の三つの値と、行の注と幅（`notes`、`reach`）が本体のものであること。
- 前の文書から引き継ぐ `hkey`、`hret`、`hset`、`hc` の `units`、`hfirst`、`hinc`、`hjobs`、`h0`。

`hkey` と `hret` は、[図版の項目、保持、段落の値の写し](0352-jobs-runs-inputs-dependencies.md) で、所有者を `itemOwners` の写しで求める形で定理にした。
