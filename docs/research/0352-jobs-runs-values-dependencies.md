# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 表の値の型

## 対象と範囲

この文書は、[表から読むループの判断](0352-jobs-runs-decide-dependencies.md) で残した前提のうち、値の行の数を `size` が読むこと（`hset`）を扱う。
基準は `f76a0b0b1ca76f8333265a399fe052678167a772`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsValues.lean` と `JobsRunsBase.lean` の変更である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`CallArgs`、`combined`、前提の名前は、前の文書とそこから辿る文書の定義に従う。
`Composed`、`sizeC`、`numberedRows` は、[JobsRunsInputs.lean](../../experiments/pagination-proof/JobsRunsInputs.lean) の定義で、「本体の値」の節で説明する。

結果は二つある。
第一に、写しの呼び出し `CallArgs.call` は、表に入れる値を引数の関数 `combine` で作り、その行の数についての条件 `CombineSize` だけを求める形になった。
第二に、表の値の型を本体の値の写し `Composed` とし、`combine` を本体の `combined` の写しとして、`root_adr0352_i5_decide_inputs` の前提 `hcomb` を、前提 `hsize`、`hb`、`hrows` から導いた（`root_adr0352_i5_values_inputs`）。
`hcomb` は前の版の `hset` に代わる前提で、`setLines` を持たない本体の値の型の上で述べられる。

## `hset` が成り立たなかった理由

前の写しの呼び出しは、表に入れる値を、値の行の数を置く関数 `setLines v n` で作っていた。
前提 `hset` は、`setLines v n` の行の数を `size` が `n` と読むことである。
しかし、本体の表の値は組んだ段落（`Composed`）で、`paragraph` が入れる値 `combined` は、確定済みの行の列と組み直した行の列の連結である（[5558 行](https://github.com/tett23/golem/blob/f76a0b0b1ca76f8333265a399fe052678167a772/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5558)）。
行の数だけから値を作る関数は本体にないので、本体の値の型の上では `hset` を述べられなかった。

[図版の項目、保持、段落の値の写し](0352-jobs-runs-inputs-dependencies.md) と [流れごとのキーと単位ごとのキー](0352-jobs-runs-owners-dependencies.md) は、`hset` を外す道として、写しの `emit` が表の値の行の数だけを読むことを示して値の型を行の数に置き換える方法を挙げていた。
この方法は取らなかった。
写しの定理は値の型 `α` について一般に成り立ち、`α` と `size` に求めるのは、表に入れる値の行の数の条件だけである。
そのため、値の作り方を引数にして本体の形を入れれば、`emit` が表を任意に読むままで、本体の値の型の上で定理を述べられる。

## 呼び出しの変更

`JobsRunsBase.lean` の `CallArgs.call combine a` は、表に入れる値を `combine a` とする。
`CombineSize size combine` は、どの呼び出し `a` と位置でも、`combine` が作る値の行の数が、確定済みの行の数 `b` と組み直した行の数（`a.compose` の長さ）の和であることである。
`root_adr0352_i5_call_size` は、この条件のもとで、前提 `callSize` を示す。
これまでの `setLines` の形は、`setCombine setLines` として残し、`hset` から `CombineSize` を導く（`root_adr0352_i5_set_combine_size`）。

この変更は、`JobsRunsBase.lean` から `JobsRunsDecide.lean` までの定理の引数 `setLines` と `hset` を、`combine` と `hcomb : CombineSize m.size combine` に替えただけである。
証明は、`root_adr0352_i5_call_size` を通してしか `hset` を使っていなかったので、ほかに変えた箇所はない。

## 本体の値

`JobsRunsInputs.lean` の `Composed` は、本体の値のうち行の列と改行の位置だけを持つ写しで、`sizeC` はその行の列の長さ（本体の `length (cLines c)`）である。
`numberedRows` は、`numberedLines` が部分の各行に番号を振った列（`zip [0 ..] (zip ids ls)`）の写しである。

本体の `paragraph` は、確定済みの行の数を `countBefore = length committed` とし、その位置で部分を組み直し（`tailComposed`）、`combined` を表に入れる（[5556 行から 5559 行](https://github.com/tett23/golem/blob/f76a0b0b1ca76f8333265a399fe052678167a772/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5556-L5559)）。
部分の行は `numberedLines` が番号を振った `rows` で（[5562 行](https://github.com/tett23/golem/blob/f76a0b0b1ca76f8333265a399fe052678167a772/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5562)）、`numberedLines` は組み直した各行に一つの箱を与える（[4610 行から 4621 行](https://github.com/tett23/golem/blob/f76a0b0b1ca76f8333265a399fe052678167a772/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4610-L4621)）。
写しの呼び出しは、`countBefore` を `b` として、`rows` を `compose` として読む。

`JobsRunsValues.lean` の `bodyCombine` は、呼び出しから確定済みの行 `committed`、改行の位置 `breaks`、組み直した部分 `tail` を求める関数を受け取り、`combined` の写しを作る。
定理は、部分の最初の id `firstId`（本体の `bUnitFirsts updated Map.! index + countBefore`、[5561 行](https://github.com/tett23/golem/blob/f76a0b0b1ca76f8333265a399fe052678167a772/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5561)）も同じ形の関数として受け取る。
写しの `paragraph` は確定済みの行の列を持たず、その数 `b` だけを持つ。
そのため、この四つは呼び出しの引数から決まる関数として受け取る。

`root_adr0352_i5_values_combine_size` は、二つの条件のもとで、`bodyCombine` が `CombineSize sizeC` を満たすことを示す。
一つ目の `hb` は、確定済みの行の数が `b` であることで、本体の `countBefore = length committed` に当たる。
二つ目の `hrows` は、`tail` に `numberedRows` が与える行の数が `compose` の長さであることで、本体で `rows` が `tailComposed` の `numberedLines` であることに当たる。
証明は、[JobsRunsInputs.lean](../../experiments/pagination-proof/JobsRunsInputs.lean) の `root_adr0352_i5_inputs_combined_size` に二つの条件を当てる。

`root_adr0352_i5_values_inputs` は、値の型を `Composed`、`m.size` を `sizeC`（`length (cLines c)` の写し）、`combine` を `bodyCombine` として、`root_adr0352_i5_decide_inputs` と同じ `PieceSteps` を導く。
前提から `combine` と `hcomb` は消え、代わりに `hsize`（`m.size = sizeC`）、`hb`、`hrows` が入る。

## 定理と公理

完全名は、表の上の二つが `JobsRunsBase.`、下の二つが `JobsRunsValues.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_call_size` | [JobsRunsBase.lean 159 行](../../experiments/pagination-proof/JobsRunsBase.lean#L159) | `CombineSize size combine` のもとで、呼び出しが表に入れる値の行の数は `b` と組み直した行の数の和である。 |
| `root_adr0352_i5_set_combine_size` | [JobsRunsBase.lean 170 行](../../experiments/pagination-proof/JobsRunsBase.lean#L170) | `hset` のもとで、`setCombine setLines` は `CombineSize` を満たす。 |
| `root_adr0352_i5_values_combine_size` | [JobsRunsValues.lean 36 行](../../experiments/pagination-proof/JobsRunsValues.lean#L36) | `hb` と `hrows` のもとで、`bodyCombine` は `CombineSize sizeC` を満たす。 |
| `root_adr0352_i5_values_inputs` | [JobsRunsValues.lean 52 行](../../experiments/pagination-proof/JobsRunsValues.lean#L52) | 値の型を `Composed`、値を `bodyCombine` とし、`hsize`、`hb`、`hrows` と、`combine` と `hcomb` を除く `root_adr0352_i5_decide_inputs` の前提のもとで、同じ `PieceSteps` が成り立つ。 |

`#print axioms` の結果では、`root_adr0352_i5_set_combine_size` は公理に依存せず、`root_adr0352_i5_values_combine_size` は `propext` に、`root_adr0352_i5_values_inputs` は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`check.sh` は、この三つの出力が標準三公理のほかに依存しないことを確かめる。
`JobsRunsValues.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。

```mermaid
flowchart LR
  CS[JobsRunsInputs.inputs_combined_size] --> VC[values_combine_size]
  VC --> VI[values_inputs]
  CZ[JobsRunsBase.call_size] --> DI[JobsRunsDecide.decide_inputs]
  DI --> VI
  SC[JobsRunsBase.set_combine_size]
```

## 検証と再現

写した行は、[check-jobs-runs-values-shape.sh](../../experiments/pagination-proof/check-jobs-runs-values-shape.sh) が固定する。
固定するのは、`paragraph` の `countBefore`、部分の組み直し、`combined`、表への書き込み、`rows` の五行と、`numberedLines` の定義の頭、行の列、id の列、箱の列、結果の行の五行である。

[JobsRunsValuesBoundary.lean](../../experiments/pagination-proof/JobsRunsValuesBoundary.lean) は、`#eval` の比較を持つ。
呼び出しは `b + 1` 行を組み直し、組み直した部分は、呼び出しが組み直す行ごとに一行を持つ。
確定済みの行は、50 から番号を振った `b` 行である。
期待値は `combined` の定義から手で書いた。

- 確定済みの行がなく一行を組み直すとき、元の値の 7 行は置き換わり、行の数は 1 である。
- 確定済みの行が二つで三行を組み直すとき、行の数は 5 で、行の id は 50、51、100、101、102 の順である。
- 元の値に行がなく、確定済みの行が三つのとき、行の数は 7 である。
- 確定済みの行が `b` より一つ多いと、行の数は 6 になり、`CombineSize` の求める 5 と違う。これは前提 `hb` が要ることを示す。

あわせて、この例の `bodyCombine` が `CombineSize sizeC` を満たすことを、`root_adr0352_i5_values_combine_size` から `example` で導く。

Lean に手で入れた七つの変異は、すべて証明で失敗した。

- `bodyCombine` が確定済みの行を落とす変異、元の値と組み直した部分を入れ替える変異。
- `hb` を「`b` 以下」に弱める変異、`root_adr0352_i5_values_inputs` で `hsize` を使わない変異。
- `CombineSize` の和に 1 を足す変異、`CallArgs.call` が `combine` を使わず元の値を返す変異、`setCombine` が `b` だけを置く変異。

Flow.hs に一時的に入れた七つの変異は、`check-jobs-runs-values-shape.sh` がすべて拒否した。
変異は、`countBefore` に 1 を足すもの、`combined` が確定済みの行を落とすもの、表に元の値を入れるもの、`rows` を `combined` から振るもの、部分を位置 0 で組み直すもの、id を一つ多く振るもの、箱の列が一行を落とすものである。
変異の後に Flow.hs を元に戻し、コミットに含めていない。

再現には、`check.sh` が前の段で作る `JobsRunsDecide.olean` までの olean を `LEAN_PATH` に置く。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsValues.olean experiments/pagination-proof/JobsRunsValues.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsValuesBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-values-shape.sh
```

## 残る前提

`hset` に代わって、`hsize`、`hb`、`hrows` の三つの前提と、`combined` の材料が呼び出しの引数から決まるという写しの形が残る。

- `m.size` が `sizeC` であること（`hsize`）。写しの番号付けが値の行の数を読む関数が、本体の `length (cLines c)` であることである。
- 確定済みの行の数が `b` であること（`hb`）と、`tail` の行の数が `compose` の長さであること（`hrows`）。写しの `paragraph` が確定済みの行と組み直した部分を持たないので、本体の `countBefore` と `rows` に当たることを前提に置く。
- `committed`、`breaks`、`tail`、`firstId` が呼び出しの引数から決まるという写しの形。本体では、確定済みの行は `parts` の再帰が運ぶので、引数から決まるとは限らない。定理の証明が `combine` について使うのは `CombineSize` だけである。しかし、写しの `emit` や呼び出しの引数は表の値を任意に読むので、結論が本体に当てはまるには、本体が表に入れる値が `bodyCombine` の値と等しいことが要る。

その後、この三つの前提と、確定した行と改行を呼び出しの引数から決める形は、[段落が確定した行](0352-jobs-runs-committed-dependencies.md) で外した。
確定した行を `parts` の写しが運び、呼び出しの行を部分に `numberedLines` が振る行とし、番号付けが `sizeC` を読む写しを定めたためである。
組み直した部分、行の番号の始め、改行の後の項目を呼び出しの引数として受け取る形は残る。
この文書のほかの節の定義、前提、行の位置は、この文書を書いた時点のものである。

前提の全体は [README](../../experiments/pagination-proof/README.md) の未完の項目 2 の列のとおりである。
