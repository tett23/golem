# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の実行が返す表と図版の後の単位

## 対象と範囲

この文書は、[図版の実行の間で表を渡すループ](0352-jobs-runs-outer-dependencies.md) で残した前提 `hnext` のうち、図版の実行に依る部分を証明する。
`hnext` は、実行が返した表で、図版の後の単位の先頭 id が、実行の後のカーソルの本文の数と等しいことである。
基準は `4510502652678360bb36389bdb72bea6d3b11624` と、この文書と同じ変更に含める `JobsRunsAfter.lean` である。
Lean 4.7.0 で、公開定理 12 本（主な結果 7 本と補題 5 本）の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`EngineRun`、`EngineRun.Ok`、`EngineRun.Inv`、`RunInvT` は [表の不変条件のもとの脇の段落](0352-jobs-runs-next-dependencies.md) の、`EngineRun.ownerFirst` は [図版の実行を始める表](0352-jobs-runs-start-dependencies.md) の、`jobsFromT` と `engineJobsT` は [図版の実行の間で表を渡すループ](0352-jobs-runs-outer-dependencies.md) の、`partsK_lines` は [脇の段落が渡す表の進み](0352-jobs-runs-advance-dependencies.md) の、`candidateKeys` は [本文の再利用条件](0352-beside-reuse-dependencies.md) の定義に従う。
`I5_paragraphsT_inv` も、`EngineRun` と同じ文書の定理である。

本体の [numberComposedFlow](https://github.com/tett23/golem/blob/4510502652678360bb36389bdb72bea6d3b11624/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5186-L5243) は、単位を文書の順に走査して先頭 id を振る。
脇に段落を持つ図版の単位は、図版の id と、その図版が選ぶ段落の行を合わせた数だけ番号を進める。
したがって図版の後の単位の先頭 id は、図版の先頭 id に、1 と脇の段落の行の数の和を足した値である。
図版の実行は、脇の段落を一つ組むごとに表のその段落の値を置き換えるので、この和は実行の間に変わる。

[表の不変条件のもとの脇の段落](0352-jobs-runs-next-dependencies.md) の不変条件 `EngineRun.Inv` は、残る段落の先頭の段落についてだけ、先頭 id が本文の数と等しいことを述べる。
最後の段落を組んだ後は残る段落がないので、`Inv` は本文の数について何も述べない。
そこでこの文書は、残る段落がないときに図版の後の単位の先頭 id が本文の数と等しいことを、不変条件に加える。
以下では、表の値から走査で計算した図版の後の単位の先頭 id を `after` と呼び、ループが表から読む先頭 id `nextFirst` と呼び分ける。

## 定義

`JobsRunsAfter.lean` は、図版の後の単位の先頭 id と、それを加えた不変条件を次のとおり定める。

- `EngineRun.after r t` は、表 `t` の値から走査で計算した、図版の後の単位の先頭 id である。値は、図版の先頭 id（`ownerFirst`）に、1 と、図版が選ぶ段落の行の数の和を足したものである。
- `EngineRun.InvAfter r t n l` は、`Inv r t n l` に、`l` が空なら `after r t` が `n` に等しいことを加えた条件である。

外側の走査（`unitContributions`）は、`numberComposedFlow` の単位の走査の写しで、[図版の前の単位の寄与](0352-prior-unit-counts-dependencies.md) で定めた。
`after` の値は、図版の前の単位に図版の単位 `(1, some owner)` を続けた列を、外側の走査で流れの最初の id（`next`）から足し上げた値に等しい（`after_scan`）。

## 定理と公理

公開定理のうち次の七つが主な結果で、完全名は次の名前に `JobsRunsAfter.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `I5_paragraphsT_last` | [19 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L19) | `I5_paragraphsT_inv` の前提のもとで、脇の段落のループが返す表と本文で、残る段落を空とした不変条件が成り立つ。 |
| `after_scan` | [110 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L110) | `after` は、図版の前の単位と図版の単位の外側の走査の和に等しい。 |
| `after_advance` | [118 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L118) | 図版が選ぶ最後の段落 `i` に値を入れた表で、`after` は `i` の先頭 id と、新しい表での `i` の行の数の和である。前の単位の寄与が変わらないことは `root_adr0352_i5_prior_unit_contributions_unchanged` から、選ぶ段落が変わらないことは `root_adr0352_i5_rebreak_preserves_selected_keys` から得る。 |
| `root_adr0352_i5_engine_next_after` | [189 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L189) | `RunInvT` の欄 `next` を `InvAfter` について示す。最後の段落を組んだ後、段落が返す表で `after` は段落の後の本文の数に等しい。段落が置く行の数は `partsK_lines` から、表に入れる値の行の数は `EngineRun.Ok` の `size` から得る。 |
| `root_adr0352_i5_engine_h0_after` | [241 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L241) | 実行を始める表で `InvAfter` が成り立つ。脇の段落がないときの `after` は、図版の先頭 id の次の id である。 |
| `root_adr0352_i5_engine_runAtT_after` | [253 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L253) | `root_adr0352_i5_engine_runAtT_start` の結論に加えて、実行が返す表で `after` が実行の後の本文の数に等しい。前提は同じで、詩の欄 `stanzaNext` だけが `Inv` の代わりに `InvAfter` を運ぶ。 |
| `root_adr0352_i5_engine_jobsFromT_after` | [318 行](../../experiments/pagination-proof/JobsRunsAfter.lean#L318) | `root_adr0352_i5_engine_jobsFromT_runs` の前提 `hnext` を表だけの等式 `hafter` に置き換え、詩の欄 `stanzaNext` に `InvAfter` を運ばせた定理である。`hafter` は、ループが表から読む図版 `job` の後の単位の先頭 id（`nextFirst t (some job) none`）が `after` に等しいことである。 |

ほかの公開定理は、上の証明で使う補題である。
`foldl_add_ownedRows`、`ownedRows_append`、`unitContributions_append` は和と列の結合の等式で、`engine_trial` は段落の結果を段落を終える試しの結果として読む補題、`engine_runInvAfter` は `RunInvT` の欄をまとめた補題である。

`#print axioms` の結果では、`unitContributions_append` はどの公理にも依存せず、`after_scan` は `propext` と `Quot.sound` に、ほかの十本は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`JobsRunsAfter.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  PL[I5_paragraphsT_last] --> RA[engine_runAtT_after]
  PU[BesideReuse.root_adr0352_i5_prior_unit_contributions_unchanged] --> AA[after_advance]
  SK[BesideOwnership.root_adr0352_i5_rebreak_preserves_selected_keys] --> AA
  PK[JobsRunsAdvance.partsK_lines] --> NA
  AA --> NA[engine_next_after]
  NI[JobsRunsNext.root_adr0352_i5_engine_next_inv] --> NA
  NA --> RA
  H0[JobsRunsStart.root_adr0352_i5_engine_h0] --> HA[engine_h0_after]
  HA --> RA
  RI[JobsRunsNext.I5_runAtT_inv_steps] --> RA
  RA --> JA[engine_jobsFromT_after]
  JS[JobsRunsOuter.root_adr0352_i5_engine_jobsFromT_steps] --> JA
```

## 検証と再現

[JobsRunsAfterBoundary.lean](../../experiments/pagination-proof/JobsRunsAfterBoundary.lean) は、`after` の閉じた比較 8 件（うち対照 2 件）と、`after_advance` の場合分けの比較 2 件を持ち、手元で 1 秒未満で終わる。
加えて、`after_advance` と `root_adr0352_i5_engine_h0_after` をこの表に当てはめる例を 1 件ずつ持つ。
表は [図版の実行を始める表](0352-jobs-runs-start-dependencies.md) の境界と同じで、図版 1 が行の数 2、0、5 の段落 2、3、4 を、図版 5 が 1 行の段落 6 を持つ。
単位 0 は id を一つ持ち、流れは id 10 から始まる。
比べる入力は、脇の段落なし、段落三つ、前の図版と段落の後の図版、最後の段落が 9 行と 0 行を入れた表、外側の走査である。
一つ目の対照は、図版の id を数えない値が一つ小さくなることを示す。
二つ目の対照は、最初の段落に 7 行を入れた表の値 24 を比べる。
この表では後の段落の行も `after` に入るので、`after_advance` の形が成り立たないことを、場合分けの比較の二つ目が示す。
期待値は、`numberComposedFlow` の走査から別に書き、`#eval` と `decide` で比べる。

`JobsRunsAfter.lean` に入れた五つの変異は、すべて定理の証明で失敗した。
図版の id を数えない変異、最初の段落の行を数えない変異、図版の先頭 id を空の表から読む変異、残る段落がないときに何も述べない `InvAfter`、ループが最初の表の不変条件を返す変異である。
定理を外し、変異した定義だけをコンパイルして境界を動かすと、`after` の定義を変える三つを境界も拒否した。
境界が通した二つは、不変条件と証明の中の変異で、`after` の値を変えない。

本体との一致を確かめる検査は、新しく加えていない。
`after` は、外側の走査の写し `unitContributions` と、図版が選ぶ段落の写し `candidateKeys` から定める。
二段階の走査は、[図版と脇の段落の採番](0352-built-first-id-dependencies.md) の検査で、本体の `numberComposedFlow` と有限の入力で照合している。
選ぶ段落は、[図版の実行を始める表](0352-jobs-runs-start-dependencies.md) の検査で、本体の `besideParagraphs` の写しであることを確かめている。
各単位が固定の量と図版の寄与のどちらに分かれるかは、[図版の前の単位の寄与](0352-prior-unit-counts-dependencies.md) のとおり、本体からまだ一般に導いていない。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsAfter.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsAfterBoundary.lean
```

## 証明の穴と残る接続

「定理と公理」の節のとおり、公理の依存に証明の穴は現れなかった。
`hnext` のうち実行に依る部分は定理になり、表だけの等式 `hafter` が残った。
残る前提は次のとおりである。

- 表だけの五つの等式（`hafter`、`hstart`、`hitem`、`houtside`、`hrest`）と、ループを始める表とカーソルでの不変条件（`h0`）。どれも `nextFirst` を `numberComposedFlow` の走査から定めて示す。
- 詩の欄 `stanzaNext`。`InvAfter` を運ぶので、詩が最後の段落のときは、詩の後の本文の数が `after` に等しいことも求める。
- 各実行の `EngineRun.Ok` の四つの前提と、`typed`、`compose`、`fallback`、`hold`、`controls`、`hpos`、`hid`。
