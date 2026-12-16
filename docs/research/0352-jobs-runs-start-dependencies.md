# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の実行を始める表

## 対象と範囲

この文書は、[表の不変条件のもとの脇の段落](0352-jobs-runs-next-dependencies.md) で残した前提 `h0` を、本体の表から導く。
`h0` は、図版の実行を始める表、図版の id の次の数、実行の添字の列について、本体の表の不変条件 `EngineRun.Inv` が成り立つことである。
基準は `8ee8e95d80f5cd025850a479ea31b709c12af0b2` と、この文書と同じ変更に含める `JobsRunsStart.lean` である。
Lean 4.7.0 で、公開定理 6 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`EngineRun` とその `keys`、`first`、`Inv`、`Ok`、`keys_split` は [表の不変条件のもとの脇の段落](0352-jobs-runs-next-dependencies.md) の、`Owned` は [表から番号を振る脇の段落](0352-jobs-runs-aligned-dependencies.md) の定義に従う。
`scan`、`classes`、`controlAt`、`scanFirsts`、`unitContributions` は、キーの分類の走査、キーの分類、制御の判定、先頭 id の走査、単位の寄与の列を表す、既存のファイルの定義である。

本体の [runJob](https://github.com/tett23/golem/blob/8ee8e95d80f5cd025850a479ea31b709c12af0b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5397) は、図版の後の添字の列を [besideParagraphs](https://github.com/tett23/golem/blob/8ee8e95d80f5cd025850a479ea31b709c12af0b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4407-L4413) で選ぶ。
`besideParagraphs` は、図版の次のキーから、表に値のあるキーを取り、制御を読み飛ばし、それ以外で止まる。
この分岐は所有者が選ぶキーの列の走査と同じであり、最初の添字の先頭 id は図版の先頭 id の次の数である。
この文書は、この二つと、値のあるキーが段落であることから `h0` を導く。

## 定理と公理

`JobsRunsStart.lean` は、`besideParagraphs` の `go` の写し `besideGo` と、図版の先頭 id `EngineRun.ownerFirst` を定める。
`besideGo` は、残る単位の数を fuel にして `go` と同じ三つの分岐をたどる。
`EngineRun.ownerFirst` は、図版より前の単位の寄与（`unitContributions`）を、流れの最初の id（`EngineRun` の `next`）から足した値で、本体の `numberComposedFlow` の外側の走査が図版に与える先頭 id に対応する。

公開定理は次の六つで、完全名は次の名前に `JobsRunsStart.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `besideGo_scan` | [27 行](../../experiments/pagination-proof/JobsRunsStart.lean#L27) | 値のあるキーについての `besideGo` は、キーの分類の走査（`scan` と `classes`）と等しい。 |
| `besideGo_keys` | [35 行](../../experiments/pagination-proof/JobsRunsStart.lean#L35) | 図版の次のキーから残る単位の数だけたどる `besideGo` は、所有者が選ぶキーの列（`EngineRun.keys`）である。 |
| `ownerFirst_scan` | [52 行](../../experiments/pagination-proof/JobsRunsStart.lean#L52) | 外側の走査（`scanFirsts`）が図版の位置に与える値は、図版自身の寄与と後の単位によらず `EngineRun.ownerFirst` である。 |
| `first_of_first_key` | [61 行](../../experiments/pagination-proof/JobsRunsStart.lean#L61) | 所有者が選ぶキーの列が `j :: after` なら、`j` の先頭 id は図版の先頭 id に 1 を足した値である。 |
| `root_adr0352_i5_engine_h0` | [74 行](../../experiments/pagination-proof/JobsRunsStart.lean#L74) | 値のあるキーが段落であり、添字の列が `besideGo` の列で、図版の id が `EngineRun.ownerFirst` と等しければ、表、図版の id の次の数、添字の列について `EngineRun.Inv` が成り立つ。 |
| `root_adr0352_i5_engine_runAtT_start` | [90 行](../../experiments/pagination-proof/JobsRunsStart.lean#L90) | `root_adr0352_i5_engine_runAtT_steps` の前提 `h0` を、前の定理の三つの前提に置き換えた定理である。 |

`#print axioms` の結果では、`besideGo_scan`、`besideGo_keys`、`ownerFirst_scan` は `propext` だけに、ほかの三つは標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`JobsRunsStart.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  BG[besideGo_scan] --> BK[besideGo_keys]
  SF[CausalFirstIds.root_adr0352_i5_scan_firstId] --> OS[ownerFirst_scan]
  FP[CausalFirstIds.root_adr0352_i5_firstId_after_prefix] --> OS
  KU[BesideOwnership.root_adr0352_i5_beside_keys_unique] --> FK[first_of_first_key]
  KS[JobsRunsNext.keys_split] --> FK
  BV[JobsRunsAdvance.besideFirst_value] --> FK
  BK --> H0[engine_h0]
  FK --> H0
  H0 --> RS[engine_runAtT_start]
  ES[JobsRunsNext.root_adr0352_i5_engine_runAtT_steps] --> RS
```

## 検証と再現

[JobsRunsStartBoundary.lean](../../experiments/pagination-proof/JobsRunsStartBoundary.lean) は、閉じた比較 7 件（うち対照 1 件）と、`root_adr0352_i5_engine_h0` の適用 1 件を持ち、手元で 1 秒未満で終わる。
境界の種類と段落の行数は [JobsRunsAdvanceBoundary.lean](../../experiments/pagination-proof/JobsRunsAdvanceBoundary.lean) と同じで、図版 1 は段落 2、3、4 を持ち、段落の行数はそれぞれ 2、0、5 である。
流れの最初の id は 10 で、図版の前の単位が 1 個の id を持つので、図版の先頭 id は 11 になる。
境界は四つの添字の列を比べる。
図版 5 の前で止まる `[2, 3, 4]`、キー 3 を制御にしたときに読み飛ばす `[2, 4]`、キー 3 が値も制御もないときに止まる `[2]`、図版 5 の後の `[6]` である。
先頭 id は、図版が 11、段落 2 が 12 であることを比べる。
対照の 1 件は、段落 3 の先頭 id が図版の次の数でなく、段落 2 の行の後の 14 であることを示す。
期待値は、`besideParagraphs` の分岐と、`numberComposedFlow` と `besideFirsts` の数え方から別に書き、`decide` で比べる。

`JobsRunsStart.lean` に入れた五つの変異は、すべて定理の証明で失敗した。
制御のキーを取る変異、何でも読み飛ばす変異、図版自身のキーから走査する変異、図版の先頭 id に 1 を足す変異、図版の先頭 id を流れの最初の id から数えない変異である。
定理を外し、変異した定義だけをコンパイルして境界を動かすと、図版自身のキーから走査する変異を除く四つを境界も拒否した。
図版自身のキーから走査する変異は、定義でなく `besideGo_keys` の主張の始まりのキーを変える。
境界は走査の始まりのキーを引数で与えるので、この変異の影響を受けずに通った。

本体との一致は、写した五行が Flow.hs にそのまま一度ずつあることを [check-jobs-runs-start-shape.sh](../../experiments/pagination-proof/check-jobs-runs-start-shape.sh) で確かめる。
五行は、`runJob` の `paras` と、`besideParagraphs` の始まりと `go` の三つの分岐である。
本体に一時的に入れた五つの変異は、この検査がすべて拒否した。
図版自身のキーから始める変異、値の有無を単位の表で見る変異、制御のキーを取る変異、止まらずに続ける変異、最初の添字を落とす変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。
制御の判定（本体の `besideControlFlow` が値を返すこと）と Lean の種類 `control` の対応は定理ではない。
`besideControlFlow` の全体は、`check-jobs-runs-shape.sh` が Flow.hs と比べる。
`besideGo` の fuel は残る単位の数である。
本体の `go` は単位の表の外のキーで値も制御もなく止まるが、fuel の尽きるところと本体の止まるところが一致することは定理ではない。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsStart.lean
sh experiments/pagination-proof/check-jobs-runs-start-shape.sh
```

## 証明の穴と残る接続

「定理と公理」の節のとおり、公理の依存に証明の穴は現れなかった。
`h0` は、値のあるキーが段落であること、添字の列が `besideParagraphs` の列であること、図版の id が図版の先頭 id（`EngineRun.ownerFirst`）であることの三つに置き換わった。
後の二つは本体の `runJob` の写した行に対応し、一つ目は `Owned.typed` と同じ所有の条件である。
残る前提は次のとおりである。

- 図版の id が、実行の前に置いた本文の数と等しいこと（`ha`）。これは図版の実行の間で表とカーソルが合うことで、表を渡す `jobsFrom` の写しで導く。
- `EngineRun.Ok` の四つの前提と、詩の欄 `stanzaNext`、`fallback`、`hold`。
