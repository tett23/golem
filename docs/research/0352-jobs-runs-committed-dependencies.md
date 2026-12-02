# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 段落が確定した行

## 対象と範囲

この文書は、[表の値の型](0352-jobs-runs-values-dependencies.md) で残した三つの前提を扱う。
一つ目は、確定済みの行の数が `b` であること（`hb`）である。
二つ目は、組み直した部分の行の数が呼び出しの行（`compose`）の数であること（`hrows`）である。
三つ目は、番号付けが値から読む行の数が `length (cLines c)` の写し `sizeC` であること（`hsize`）である。
基準は `8b7016f2d257bb37cd1b2243711d76bb02d05bcc`（Build.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める Lean の変更である。
定義を変えたのは `JobsRunsAdvance.lean`、`JobsRunsNext.lean`、`JobsRunsBase.lean`、`JobsRunsValues.lean` で、`JobsRunsCommitted.lean` は新しいファイルである。
`JobsRunsAfter.lean` は試しの補題 `engine_trial` を `JobsRunsNext.lean` に移し、ほかの `JobsRunsVerses.lean` から `JobsRunsBeside.lean` までのファイルは、引数と前提をこの定義に付け替えただけである。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した（「定理と公理」の節）。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`Composed`、`combined`、`numberedRows`、前提の名前は、前の文書とそこから辿る文書の定義に従う。
`EngineRun`、`PartsCall`、`CallArgs` は、この変更で定義を変えた（「確定した行を運ぶ `partsC`」と「呼び出しの行と表の値」の節）。
なお、この文書の `hb` は前の文書の `hb` である。
Physical.lean の `I5_parts_lines` の前提 `hb`（先頭 id が変わらないこと、[PartsFirstIds.lean](../../experiments/pagination-proof/PartsFirstIds.lean) の `root_adr0352_i5_engine_breaker_hb` で定理にした）とは別のものである。

結果は三つある。
第一に、写しの `parts` は確定した行と改行の列を運び（`partsC`）、表に入れる値をその列から作る。
そのため、確定済みの行の数は運ぶ列の長さそのもので、`hb` は前提でなくなった（`root_adr0352_i5_parts_committed_count`）。
第二に、呼び出しの行を、組み直した部分に `numberedLines` が振る行の写し（`CallArgs.compose`）にした。
部分の各行に一つの行が対応することは定理で（`root_adr0352_i5_call_rows`）、`hrows` は前提でなくなった。
第三に、番号付けが `sizeC` を読む写し `composedModel` を定め、それが `numberedLines` の行の数であることを示した（`root_adr0352_i5_committed_size`）。
既存の `root_adr0352_i5_values_inputs` と、それを使う `root_adr0352_i5_beside_values_inputs` までの定理は、同じ名前のまま `hb` と `hrows` を持たなくなり、`hsize` だけを持つ。
`root_adr0352_i5_committed_values_inputs` は、`root_adr0352_i5_beside_values_inputs` を `composedModel` に当てて `hsize` も外したループの定理で、前提に `hb`、`hrows`、`hsize` がない。

## 前の写しで三つが前提だった理由

前の写しの `parts`（`partsK`）は、確定済みの行の数 `before` だけを運んだ。
しかし、本体の `parts` は確定した行の列 `committed` と改行の列 `breaks` を運び、部分を置くたびに、組み直した部分の最初の `count` 行と改行を足す（[1932 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1932)、[1915 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1915)）。
表に入れる値 `combined` は、この列と組み直した部分の連結である（[1888 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1888)）。
そのため、前の写しは確定した行を、呼び出しの引数（カーソル、`b`、項目）から決まる関数として受け取るしかなかった。
確定した行は前の試しのカーソルで決まるので、この形は本体と合わず、行の数が `b` であることも前提に置くしかなかった。

`hrows` と `hsize` も同じ理由で前提だった。
写しの呼び出しは、行 `compose` と組み直した部分 `tail` を別々に受け取ったので、二つの行の数が等しいことは前提だった。
写しの `FlowModel` は値の行の数を読む関数 `size` を欄に持つので、それが `sizeC` であることも前提だった。

## 確定した行を運ぶ `partsC`

[JobsRunsAdvance.lean](../../experiments/pagination-proof/JobsRunsAdvance.lean) の `partsC` は、`partsK` に二つの列を足した写しである。
一つ目の列は確定した行 `committed`、二つ目の列は確定した改行 `breaks` である。
本体と同じく、段落は列が空の状態から始まる（[1880 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1880)）。
試しのやり直し、カーソルの移動、移された試しは、列をそのまま渡す（[1893 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1893)、[1894 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1894)、[1898 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1898)）。
部分を置いて続けるときは、組み直した部分（呼び出しの `part`）の最初の `count` 行と改行を足す（`commitLines`、`commitBreaks`）。
部分の組み直しと残りの組み直しは、列の長さ（`countBefore = length committed`）で行う（[1886 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1886)、[1918 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1918)）。
`partsC` は、段落を終える試しのカーソル、確定した二つの列、項目を状態とともに返す。

`partsC_partsK` は、二つの条件のもとで、`partsC` の返す試しの列を長さに置き換えると `partsK` の値になることを示す。
一つ目の条件 `hnb` は、改行器が確定した行をその数だけで読むことである。
二つ目の条件 `hlen` は、組み直した部分が改行器の各行に一つずつ行を持つことである。
`root_adr0352_i5_parts_committed_count` はこの系で、同じ二つの条件のもとで、`partsC` が確定した行 `cl` で終わるとき、確定した行の数から始めた `partsK` は `cl.length` を確定済みの行の数として返す。
これが前の `hb` の内容で、`b` は運ぶ列の長さとして定まる。

`PartsCall` は、組み直した部分の行と改行を返す欄 `part` を持ち、欄 `combine` は試しのカーソル、確定した行と改行、項目を受け取って値を作る（型は `St → List Line → List Nat → Nat → α → α`）。
`PartsCall.Sized` は、`combine` が作る値の行の数が確定した行の数と呼び出しの行の数の和であることと、部分が呼び出しの各行に一つずつ行を持つことである。
`EngineRun.Ok` の欄 `size` は、各呼び出しの `Sized` を求める。
`EngineRun` は、段落の試しを `partsC` で求める（`EngineRun.trial`）。
改行器 `EngineRun.breaker` は、確定した行から作った値を表に入れて（本体の `updated`、[1889 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1889)）、そこから先頭 id を読む（[1891 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1891)）。
段落が渡す表は、終えた試しのカーソル、確定した行と改行、項目から `combine` が作る値を入れた表である（`EngineRun.table`）。
前の写しの定理は `partsK` と、表をそのまま読む改行器の上で述べてあるので、二つの写しをつなぐ補題を置いた。
`engineBreaker_change` は、改行器がどの値を表に入れても同じ行を返すことを、`root_adr0352_i5_two_pass_derived_outer_prefix`（段落の先頭 id は自分の値を読まない）から示す。
`engine_trial_partsK` は、所有の条件（`Owned`）のもとで、`EngineRun.trial` の列を長さにしたものが `partsK` の値であることを示し、`engine_paragraph_run` は段落の状態が前の写しの `PartsArgs.run` と等しいことを示す。

## 呼び出しの行と表の値

[JobsRunsBase.lean](../../experiments/pagination-proof/JobsRunsBase.lean) の `CallArgs` は、行の列 `compose` の代わりに、組み直した部分の行と改行 `part`、行の番号の始め `firstId`、各行の改行の後の項目 `itemAfter` を持つ。
`CallArgs.compose` は、`numberedLines` が部分の各行に振る行（[1892 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1892) の `rows`、`zip [0 ..] (zip ids ls)`、[947 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L947) からの定義）の写しで、行 `k` に id `firstId + k` と改行の後の項目を与える。
`root_adr0352_i5_call_rows` は、行の数が部分の行の数と等しいことを示す。

`CombineSize` は、`combine` が確定した行 `cl` と改行を受け取り、作る値の行の数が `cl.length` と、`cl.length` 行の後の呼び出しの行（`compose`）の数の和であることを求める。
[JobsRunsValues.lean](../../experiments/pagination-proof/JobsRunsValues.lean) の `bodyCombine` は、`combined` に確定した行と改行、`cl.length` 行の後で組み直した部分を渡す写しである。
`root_adr0352_i5_values_combine_size` は、`root_adr0352_i5_call_rows` から、前提なしに `bodyCombine` が `CombineSize sizeC` を満たすことを示す。
前の版では、この定理が `hb` と `hrows` を前提に置いていた。

詩の行は、本体では確定した行なしに組み、組んだ部分をそのまま表に入れる（`composeAt ... cursor 0 0 source`）。
写しの詩は、`combine` に空の列と項目 0 を渡すので（`combine c [] [] 0`）、表に入れる値の行と改行は組んだ部分のものになる。

## 番号付けが読む値の行の数

本体の番号付けは、脇の段落の値 `c` について、id を `length (cLines c)` だけ進める（`numberComposedFlow` の中の [1551 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1551) の `besideFirsts`、`numberComposedFlow` から呼ばれる `numberFigure` の [1186 行](https://github.com/tett23/golem/blob/8b7016f2d257bb37cd1b2243711d76bb02d05bcc/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1186)）。
[JobsRunsCommitted.lean](../../experiments/pagination-proof/JobsRunsCommitted.lean) の `composedModel m` は、`FlowModel` の欄 `size` を `sizeC` にした写しである。
`root_adr0352_i5_committed_size` は、それがどの id から振っても `numberedLines` が値に振る行の数と等しいことを示す。
`root_adr0352_i5_committed_values_inputs` は、`root_adr0352_i5_beside_values_inputs` を `composedModel m` に当てた定理で、`hsize` は定義から成り立つ。

## 定理と公理

完全名は、それぞれの節の名前空間（`JobsRunsAdvance.`、`JobsRunsNext.`、`JobsRunsBase.`、`JobsRunsValues.`、`JobsRunsCommitted.`）を付けたものである。

| 定理 | ファイル | 前提と結論 |
| --- | --- | --- |
| `partsC_partsK` | JobsRunsAdvance.lean | `hnb` と `hlen` のもとで、`partsC` の試しの列を長さにしたものは `partsK` の値である。 |
| `engineBreaker_change` | JobsRunsAdvance.lean | 所有の条件のもとで、改行器は表に入れる値によらず同じ行を返す。 |
| `engine_trial_partsK` | JobsRunsNext.lean | `Owned` と `EngineRun.Ok` のもとで、段落の試しの列を長さにしたものは前の写しの `partsK` の値である。 |
| `engine_paragraph_run` | JobsRunsNext.lean | `Owned` と `EngineRun.Ok` のもとで、段落の状態は前の写しの `PartsArgs.run` の状態である。 |
| `root_adr0352_i5_call_rows` | JobsRunsBase.lean | 呼び出しの行の数は、組み直した部分の行の数である。 |
| `root_adr0352_i5_values_combine_size` | JobsRunsValues.lean | 前提なしに、`bodyCombine` は `CombineSize sizeC` を満たす。 |
| `root_adr0352_i5_parts_committed_count` | JobsRunsCommitted.lean | `hnb` と `hlen` のもとで、確定した行 `committed` から始めた `partsC` が `cl` で終わるとき、`committed.length` から始めた `partsK` は `cl.length` を返す。 |
| `root_adr0352_i5_committed_size` | JobsRunsCommitted.lean | `composedModel m` が値から読む行の数は、`numberedLines` が振る行の数である。 |
| `root_adr0352_i5_committed_values_inputs` | JobsRunsCommitted.lean | `hb`、`hrows`、`hsize` なしに、`root_adr0352_i5_beside_values_inputs` と同じ `PieceSteps` が成り立つ。 |

`#print axioms` の結果では、`root_adr0352_i5_call_rows`、`root_adr0352_i5_values_combine_size`、`root_adr0352_i5_committed_size` は `propext` に、ほかの定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`check.sh` は、この出力が標準三公理のほかに依存しないことを確かめる。
定義と定理を置くファイル（境界の比較のファイルを除く）に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。

```mermaid
flowchart LR
  TP[two_pass_derived_outer_prefix] --> EC[engineBreaker_change]
  EC --> TK[engine_trial_partsK]
  PK[partsC_partsK] --> TK
  PK --> CC[parts_committed_count]
  TK --> NI[JobsRunsNext.engine_next_inv]
  TK --> NA[JobsRunsAfter.engine_next_after]
  CR[call_rows] --> CS[JobsRunsBase.call_size]
  CR --> VC[values_combine_size]
  VC --> VI[values_inputs]
  VI --> BV[JobsRunsBeside.beside_values_inputs]
  BV --> CV[committed_values_inputs]
  SZ[committed_size]
```

## 検証と再現

写した行は、[check-jobs-runs-committed-shape.sh](../../experiments/pagination-proof/check-jobs-runs-committed-shape.sh) が固定する。
固定するのは、`paragraph` が `parts` を空の列から始める行、`parts` の頭、`countBefore`、部分の組み直し、`combined`、表に値を入れる行（`updated`）、`firstId`、行に番号を振る行（`rows`）、やり直しと移動と移された試しの三行、表を渡す行、`consumedBreaks`、残りの組み直し、続ける行と、番号付けの二行である。

[JobsRunsCommittedBoundary.lean](../../experiments/pagination-proof/JobsRunsCommittedBoundary.lean) は、`#eval` で `partsC` を動かす。
段は 2 行を持ち、段落は一行ずつの三つの項目を持つ。
期待値は `parts` の分岐から手で書いた。

- 段が二つのとき、最初の部分が行 900 と 901 と改行 1 と 2 を確定し、二つ目の段の部分が項目 2 から行 902 を置いて段落を終える。置いた行の id は 10、11、12 である。
- 同じ原稿で `partsK` は確定済みの行の数 2 と項目 2 を返す。
- 終えた試しから作る値は、行 900、901、902 と改行 1、2、3 を持つ。
- 段が一つのときも、残りは次のページに置かれ、確定した行は同じである。
- 対照として、段が 3 行を持つと段落は一つの部分に収まり、確定した行はない。

あわせて、この例で `partsC_partsK` の結論を `example` で導く。
[JobsRunsValuesBoundary.lean](../../experiments/pagination-proof/JobsRunsValuesBoundary.lean) は、`bodyCombine` の行と改行の列、`CallArgs.compose` の id と項目を比べ、対照として、確定した行と違う数の行の後で組み直した部分を入れる値が `CombineSize` を満たさないことを確かめる。

Lean に手で入れた十二の変異は、すべて証明で失敗した。

- `partsC`: 足す行を一つ多くする変異、足す行を落とす変異、残りを確定前の列で組み直す変異、移された試しが列を捨てる変異。
- `EngineRun`: 表に入れる値が確定した行を捨てる変異、改行器が一行多い後から番号を振る変異、`Sized` が部分の行を一つ少なく求める変異。
- 値と行: `bodyCombine` が確定した行を捨てる変異、一行多い後で組み直した部分を入れる変異、`CallArgs.compose` が一行を落とす変異、`CombineSize` が一行多く求める変異、`composedModel` が一行多く読む変異。

Build.hs に一時的に入れた十四の変異は、`check-jobs-runs-committed-shape.sh` がすべて拒否した。
変異は、段落を確定した行のある列から始めるもの、確定する行を一つ多くするもの、改行を確定しないもの、`consumedBreaks` を一つ多くするもの、やり直しと移された試しが行を捨てるもの、移動が改行を捨てるもの、残りを `countBefore` で組み直すもの、`firstId` から `countBefore` を落とすもの、始めの表を渡すもの、`besideFirsts` が一行多く読むもの、`numberFigure` が箱の数を読むもの、`updated` が値を入れずに表を作り直すもの、行を組み直した部分でなく `combined` から振るものである。
変異の後に Build.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsBeside.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsCommitted.olean experiments/pagination-proof/JobsRunsCommitted.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsCommittedBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-committed-shape.sh
```

## 残る前提

`hb`、`hrows`、`hsize` はなくなったが、次のことが残る。

- 組み直した部分（`part`）、行の番号の始め（`firstId`）、改行の後の項目（`itemAfter`）は、呼び出しの引数として受け取る。`composeAt` の改行そのものは写していない（[README](../../experiments/pagination-proof/README.md) の未完の項目 1）。
- 写しの `Composed` は行と改行だけを持ち、本体の `combined` が持つ字下げの列（`cActualIndents`）は写していない。
- 前の写しの `PartsArgs` は、表をそのまま読む改行器を持つ。本体の改行器が読む表とは違うが、`engineBreaker_change` から同じ行を返す。
- ほかの前提は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
