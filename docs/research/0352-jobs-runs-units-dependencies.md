# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 単位の写しと最初の表

## 対象と範囲

この文書は、[詩の行の番号と詩が返す表](0352-jobs-runs-verses-dependencies.md) で残した前提のうち、`hfig`、`typed`、`hshape` の三つを定理にする。
基準は `a5b9d45f896e6398c8d546f73a8275dd6e9bc884`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsUnits.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`FlowModel.Wr`、`classifiedParts`、`CountSlot`、`Kind`、`gather` は、前の文書とそこから辿る文書の定義に従う。
前提の名前（`mok`、`hkey`、`hcont`、`hret`、`hset`、`hinc`、`hjobs`、`h0`）と、詩の `follows` と `fallback` も、前の文書の定義に従う。

## 三つの前提が独立していた理由

前の写し `FlowModel` は、単位の分類 `slots` と単位の種類 `current` を別々の欄として持っていた。
そのため、番号を振るときに回り込みの図版として数える単位（`Wr`）が種類でも図版であること（`hfig`）は、写しの外から与える前提だった。
同じく、ループを始める表 `t` と、番号を振るときに分類に使う表 `shape` は別の引数で、二つのキーが同じこと（`hshape`）と、`shape` のキーが段落であること（`typed`）も前提だった。
本体では、分類と種類はどちらも同じ単位の `uKind` から決まり（次の節）、ループを始める表は番号を振った表と同じ `cuBesides` である（最初の表の節）。
この差は写しの差で、本体の不具合を示すものではない。

## 単位の一つの写し

`UnitClass` は、番号付けと `composeBeside` が単位から読むものの写しである。
表（`table`）、回り込みの図版（`wrapped`）、そのほかの図版（`figure`）、罫線も囲みもない段落（`para`）、`besideControlFlow` が流れを返す制御（`control`）、そのほかの単位（`other`）の六つを区別する。
`wrapped` のほかの五つは、写しの入力として id の数を持つ。
`table` の数は `numberTable` が与える数、ほかは固定の数である。

`UnitClass.slot` は、番号付けが与える分類である。
`numberUnit` は表を `numberTable` で数え（[4748 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4748)）、`numberOther` は図版を `numberFigure` に渡す（[4870 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4870)）。
`numberFigure` は、除外領域があり誤りのない図版だけを、脇の段落の行とともに数える（[4898 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4898)、[4899 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4899)）。
そこで、`table` を `CountSlot.table` に、`wrapped` を `CountSlot.wrapped` に、ほかを `CountSlot.ordinary` に写す。

`UnitClass.kind` は、`composeBeside` と `besideParagraphs` が読む種類である。
`composeBeside` は罫線も囲みもない段落を取り（[4397 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4397)）、自由な配置では制御を飛ばし（[4410 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4410)）、ほかの単位で止まる。
そこで、`para` を段落に、`control` を制御に、`wrapped` と `figure` を図版に、`table` と `other` をそのほかに写す。

`FlowModel.Classified m units` は、写し `m` の `slots` が `units` の分類の列で、`current` が `units` の種類であることを表す。
定理では、これを前提 `hc : m.Classified units` として置く。
`parts_wrapped` は、`classifiedParts` が所有者つきの組を返す単位の分類は `wrapped` であることを示す。
`root_adr0352_i5_units_hfig` は、これと `Classified` から `hfig` を導く。
分類が `wrapped` になる単位は `UnitClass.wrapped` だけで、その種類は図版だからである。

## 最初の表

`buildFlow` は、除外領域があり誤りのない図版を `jobs` とし（[5192 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5192)）、各図版について `composeBeside` が組んだ段落をまとめて `cuBesides` にする（[5193 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5193)）。
前のラウンドの組版を使い回せるときは、`composeBeside` の代わりに `reusedBeside` の段落を使う。
この経路は写しの外にあり、後の「残る接続」に書く。
その `composed` で番号を振り（[5230 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5230)、[5231 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5231)）、`numberComposedFlow` は同じ `composed` を `bComposed` に置く（[5361 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5361)）。
`causalFreeFlow` は、その `Built` からループを始める（[5387 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5387)）。
番号付けは、この `cuBesides` で脇の段落を読み（[4900 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4900)）、ループは開始時の `Built` の `bComposed` から `cuBesides` を読む（[5623 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5623)）。
したがって、ループを始める表は、番号を振るときに分類に使う表と同じ `cuBesides` である。
写しは、この表を `shape` とし、ループもそこから始める。

`FirstKeys t ... jobs` は、表 `t` のキーが、`composeBeside` の走査の写し `gather` が図版の列 `jobs` に与えるキーと同じことを表す。
`gather` の種類には写しの `current` を渡す。
`root_adr0352_i5_first_typed` は、`gather` が段落の種類のキーだけを出すこと（`root_adr0352_i5_gathered_keys_are_paragraphs`）から `typed` を導く。
`hshape` は、ループを始める表を `shape` としたので、同じ表のキーが同じという自明な等式（`root_adr0352_i5_first_shape`）になる。

`root_adr0352_i5_flow_jobsFromT_units` は、ループを始める表を `m.shape` とし、`Classified` と `FirstKeys` を置いて、`root_adr0352_i5_flow_jobsFromT_verses` の結論を導く。
前提 `hfig`、`typed`、`hshape` と、表の引数 `t` を置かない。

## 定理と公理

主な結果は次の四つである。
完全名は、どれも `JobsRunsUnits.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_units_hfig` | [JobsRunsUnits.lean 86 行](../../experiments/pagination-proof/JobsRunsUnits.lean#L86) | `Classified` のもとで、`Wr` の単位の種類は図版である。 |
| `root_adr0352_i5_first_typed` | [JobsRunsUnits.lean 112 行](../../experiments/pagination-proof/JobsRunsUnits.lean#L112) | `FirstKeys` のもとで、表のキーの種類は段落である。 |
| `root_adr0352_i5_first_shape` | [JobsRunsUnits.lean 120 行](../../experiments/pagination-proof/JobsRunsUnits.lean#L120) | 前提なしで、表は自分とキーが同じである。 |
| `root_adr0352_i5_flow_jobsFromT_units` | [JobsRunsUnits.lean 127 行](../../experiments/pagination-proof/JobsRunsUnits.lean#L127) | ループを `shape` から始めたときの `root_adr0352_i5_flow_jobsFromT_verses` の結論。前提 `hfig`、`typed`、`hshape` を置かない。 |

`#print axioms` の結果では、`root_adr0352_i5_units_hfig`、`root_adr0352_i5_flow_jobsFromT_units` と補題 `parts_wrapped` は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`root_adr0352_i5_first_typed` は `propext` だけに、`root_adr0352_i5_first_shape` と補題 `get?_map` はどの公理にも依存しない。
`JobsRunsUnits.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  PW[parts_wrapped] --> HF[units_hfig]
  GK[gathered_keys_are_paragraphs] --> FT[first_typed]
  FS[first_shape]
  HF --> FU[flow_jobsFromT_units]
  FT --> FU
  FS --> FU
  FV[JobsRunsVerses.flow_jobsFromT_verses] --> FU
```

## 検証と再現

[JobsRunsUnitsBoundary.lean](../../experiments/pagination-proof/JobsRunsUnitsBoundary.lean) は、`#eval` の比較 13 件を持つ。
所有者の比較 7 件は、単位がないとき、回り込みの図版が一つのとき、回り込みでない図版、表と段落、表の後の回り込みの図版、表にキーのある回り込みの図版、飛ばす回り込みの図版である。
キーの比較 6 件は、図版の後に何もないとき、段落が一つのとき、自由な配置で制御を飛ばすとき、格子の配置で制御で止まるとき、表で止まるとき、図版で止まるときである。
期待値は `numberUnit`、`numberFigure`、`composeBeside` の分岐から手で書いた。
あわせて、出したキーの種類がどれも段落であることを確かめる。

`JobsRunsUnits.lean` に手で入れた六つの変異は、すべて証明で失敗した。

- 段落の分類を `wrapped` にする変異と、回り込みの図版の分類を `ordinary` にする変異。
- 回り込みの図版の種類を `other` にする変異と、`current` を一つずれた単位から読む変異。
- `FirstKeys` のキーを `gather` の外のキーにする変異と、ループを空の表から始める変異。

本体との一致は、[check-jobs-runs-units-shape.sh](../../experiments/pagination-proof/check-jobs-runs-units-shape.sh) で確かめる。
この検査は、写した Flow.hs の十三行がそれぞれソースにそのまま一度あることと、`Built` の欄が `bHeadingNames`、`bUnits`、`bFlowEnv`、`bComposed`、`bWidths` の順に並び、`numberComposedFlow` がその位置に `composed` を置くことを確かめる。
本体に一時的に入れた五つの変異は、この検査がすべて拒否した。
誤りのある図版も `jobs` に入れる変異、罫線のある段落も脇に組む変異、番号を振る `composed` の表を空にする変異、`bComposed` に置く表を空にする変異、`Built` に欄を足す変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsUnits.olean experiments/pagination-proof/JobsRunsUnits.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsUnitsBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-units-shape.sh
```

## 残る接続

詩の `follows`（`probeNext`）と、`fallback` の呼び出しの `follows` は、`root_adr0352_i5_flow_jobsFromT_units` の引数 `args` と `callArgs` の中にだけ現れ、どの前提にも現れない。
残る前提は次のとおりである。

- 写しが単位の流れに求める条件 `FlowModel.Ok`（`mok`）と、単位の項目が連続すること（`hcont`）。
  どちらも `numberUnit` と `itemOwners` の写しから導く必要がある。
  この二つは、[回り込みの図版の流れと単位の項目の写し](0352-jobs-runs-emit-dependencies.md) で扱った。
  その文書で、この文書の時点の `FlowModel.Ok` は回り込みの図版を持つ写しでは成り立たなかったことがわかり、定義を直した。
- 図版の項目の写し `itemOf` についての `hkey`、保持 `retain` が本文を変えないこと（`hret`）、表に入れる値の行の数（`hcomb`、この文書の時点の `hset` に代わる前提で、[表の値の型](0352-jobs-runs-values-dependencies.md) で定める）。
- 本体の各単位が `UnitClass` のどれに当たるかと、各単位の id の数（`hc` が読む `units`）。
  固定の数は写しの入力で、本体の全分岐の計算式を写したものではない。
- 最初の表のキーが `composeBeside` の与えるキーであること（`hfirst`）。
  前のラウンドの組版を使い回す `reusedBeside`（[5180 行](https://github.com/tett23/golem/blob/a5b9d45f896e6398c8d546f73a8275dd6e9bc884/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5180)）の経路は、この前提の外にある。
- 図版の列が昇順で、どれも回り込みの図版であること（`hinc`、`hjobs`）と、最初のカーソルの本文の数が流れの最初の id と等しいこと（`h0`）。
