# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の項目、保持、段落の値の写し

## 対象と範囲

この文書は、[回り込みの図版の流れと単位の項目の写し](0352-jobs-runs-emit-dependencies.md) で残した前提のうち、`hkey`、`hret`、`hset` を扱う。
基準は `3bd579254102a704ba951a8e875056b603b5235c`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsInputs.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`FlowModel`、`G`、`remaining`、`firstOf`、前提の名前は、前の文書とそこから辿る文書の定義に従う。

結果は三つある。
第一に、ループが図版から読む項目を `causalFreeFlow` から写し、`hkey` を定理にした。
第二に、保持 `retain`（`markBookParts`）を写し、`hret` を定理にした。
第三に、`paragraph` が表に入れる値 `combined` の行の数が `callSize` の求める数であることを示した。
ただし、この文書の時点では、`hset` そのものは写しの値の型についての前提として残っていた（後に [表の値の型](0352-jobs-runs-values-dependencies.md) で置き換えた）。

## 図版の項目

`jobsFrom` は、`remainingKeyed` が残す流れを図版の `FWrapped` で分け、そこにある最初の流れの項目を、保持するときだけ読む（[5417 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5417)）。
保持するかどうかは、保持の単位が段でないこと（`retaining`）である（[5395 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5395)）。
`itemJobs` は、次の図版の `FWrapped` にある最初の流れが同じ項目にあるとき、その図版を項目に入れる（[5438 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5438)）。
`JobsRunsInputs.lean` は、この三つを `atJob`、`keyAt`、`nextIn` に写す。

写しのループ `jobsFromT` は、図版の項目を図版の番号だけの関数 `itemOf` で読む。
そこで、`itemOf` を、保持するときは単位の項目 `keyOf`、しないときは `none` とする関数 `itemOfC` にした。
`root_adr0352_i5_inputs_hkey` は、`itemOfC` が `hkey` を満たすことを示す。
`root_adr0352_i5_inputs_keyAt` は、ループの不変条件 `G` が成り立つところでは、写しの `keyAt` が `itemOfC` と同じ値を返すことを示す。
`root_adr0352_i5_inputs_nextIn` は、前の図版の後に残る流れで `itemJobs` の条件が成り立つことは、`itemOfC true` が次の図版に項目 `key` を返すことと同値であることを示す。
二つの定理は、補題 `head_remaining` から出る。
この補題は、`FlowModel.Ok` のもとで、図版の `FWrapped` にある最初の流れがその図版自身の流れで、その図版の単位の項目を持つことを示す。

## 保持

保持 `retain` は、保持するときは `markBookParts`、しないときは流れをそのまま返す（[5397 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5397)）。
`markBookParts`（[5704 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5704)）は、一つの項目の流れの並びをブックパートにまとめ、その中の項目を一段深くまとめる（`wrapLists`）。
続けて、定義用語とその説明、表と最初の行をまとめ、枠の中にも同じことをする（`special`）。
写しの `wrapLists` と `special` は、この二つの関数の分岐をそのまま持つ。

写しは、本体と次の点で異なる。

- 流れの id（`flowSlotIds`）、定義の項目（`defKey`）、単位の項目の列（`itemPaths`）、各流れの所有者を、引数の関数として受け取る。
  どれも流れの分け方とブックパートの id だけを決め、行と図版の並びを変えない。
- 写しのブックパートは、本体の `FBookPart` が持つ出典の範囲と種類の名前（「リスト項目」など）を持たない。
  `Physical.lean` の `Flow.bookPart` がこの二つを持たないためである。
- 写しの再帰は、引数の fuel を一つずつ減らし、fuel が尽きたところで流れをそのまま返す。
  本体の再帰の回数以上の fuel を与えれば写しは本体と同じ値を返すと考えるが、これは定理にしていない。

`root_adr0352_i5_inputs_hret` は、どの fuel でも、写しの `retain` が流れの行を順に保つこと（`hret`）を示す。
前提は、所有者の列が流れと同じ長さであること（`hlen`）だけである。
`root_adr0352_i5_inputs_owners_length` は、所有者を `itemOwners` の写しで求めれば `hlen` が成り立つことを示す。
`root_adr0352_i5_flow_jobsFromT_inputs` は、所有者をこの形（`ownersC`）で求めるので、`hlen` を置かない。
証明は、ブックパートと枠の行がその中の流れの行であることを使い、`special` と `wrapLists` の分岐ごとに、分けた流れを連結し直すと元の流れに戻ることを示す。

## 段落の値

`paragraph` は、確定済みの行 `committed` と、試しの位置で組み直した行を連結した値 `combined` を表に入れる（[5632 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5632)）。
`countBefore` は確定済みの行の数で（[5630 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5630)）、番号付けは値の行の数を `length (cLines c)` で読む（[4686 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4686)、[4923 行](https://github.com/tett23/golem/blob/3bd579254102a704ba951a8e875056b603b5235c/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4923)）。
`root_adr0352_i5_inputs_combined_size` は、写しの `combined` の行の数が、`countBefore` と、組み直した行に `numberedLines` が与える行の数の和であることを示す。
この等式は、`CallArgs.call` が仮定する `callSize` を、`paragraph` の写しの側から裏付ける。

この文書を書いた時点では、`hset` が残っていた。
写しの `FlowModel` は、表の値の行の数を `size` で読み、値の行の数を `n` にする関数 `setLines v n` を受け取っていた。
本体の `combined` は行の数でなく行の列から作られるので、本体の値の型の上には `setLines` がない。
後の [表の値の型](0352-jobs-runs-values-dependencies.md) で、写しが表に入れる値を引数の関数 `combine` に替え、`hset` を本体の `combined` についての条件に置き換えた。

## 定理と公理

主な結果は次の七つである。
完全名は、どれも `JobsRunsInputs.` を付けたものである（`keyAt` と `nextIn` の定理は `JobsRunsInputs.FlowModel.` を付ける）。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_inputs_hkey` | [JobsRunsInputs.lean 44 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L44) | 前提なしで、`itemOfC` は `hkey` を満たす。 |
| `root_adr0352_i5_inputs_keyAt` | [JobsRunsInputs.lean 124 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L124) | `m.Ok` と `G` のもとで、`keyAt` は `itemOfC` に等しい。 |
| `root_adr0352_i5_inputs_nextIn` | [JobsRunsInputs.lean 140 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L140) | `m.Ok` と、前の図版と次の図版が昇順の回り込みの図版であることのもとで、前の図版の後に残る流れ（`done` なし）での `nextIn` は、`itemOfC true` が次の図版に `key` を返すことと同値である。 |
| `root_adr0352_i5_inputs_hret` | [JobsRunsInputs.lean 302 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L302) | 所有者の列が流れと同じ長さであるもとで（`hlen`）、どの fuel でも `retainC` は行を保つ。 |
| `root_adr0352_i5_inputs_owners_length` | [JobsRunsInputs.lean 326 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L326) | 前提なしで、`itemOwners` は流れと同じ数の所有者を返す。 |
| `root_adr0352_i5_inputs_combined_size` | [JobsRunsInputs.lean 379 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L379) | 前提なしで、`combined` の行の数は確定済みの行の数と組み直した行の数の和である。 |
| `root_adr0352_i5_flow_jobsFromT_inputs` | [JobsRunsInputs.lean 394 行](../../experiments/pagination-proof/JobsRunsInputs.lean#L394) | `root_adr0352_i5_flow_jobsFromT_emit` の結論。所有者を `ownersC` で求め、前提 `hkey`、`hret` を置かない。 |

`#print axioms` の結果では、`root_adr0352_i5_inputs_hkey` はどの公理にも依存しない。
`root_adr0352_i5_inputs_combined_size` は `propext` だけに、`root_adr0352_i5_inputs_owners_length` は `propext` と `Quot.sound` に依存する。
ほかの四つは、標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`JobsRunsInputs.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

図のノードは、定理の名前から `root_adr0352_i5_` を省いたものである。
`inputs_combined_size` は、ほかの定理から使われない。

```mermaid
flowchart LR
  HA[head_afterPrior] --> HR[head_remaining]
  HR --> KA[inputs_keyAt]
  HR --> NI[inputs_nextIn]
  ST[special_text] --> WT[wrapLists_text]
  ST --> RT[inputs_hret]
  WT --> RT
  HK[inputs_hkey] --> FI[flow_jobsFromT_inputs]
  RT --> FI
  OL[inputs_owners_length] --> FI
  FE[JobsRunsEmit.flow_jobsFromT_emit] --> FI
  CS[inputs_combined_size]
```

## 検証と再現

[JobsRunsInputsBoundary.lean](../../experiments/pagination-proof/JobsRunsInputsBoundary.lean) は、`#eval` の比較 19 件と四つの確かめを持つ。
項目の比較 5 件は、保持しないとき、図版の `FWrapped` がないとき、図版が項目にないとき、図版が項目にあるとき、図版の後の流れだけが項目にあるときである。
`itemJobs` の条件の比較 4 件は、`FWrapped` がないとき、項目にないとき、同じ項目にあるとき、別の項目にあるときである。
ブックパートの比較 10 件は、流れがないとき、項目のない流れ、項目の後の項目のない流れ、隣り合う二つの項目、項目の中の項目、用語と制御と説明、用語だけ、説明のない用語、表、枠である。
期待値は `causalFreeFlow`、`markBookParts`、`paragraph` の分岐から手で書いた。
あわせて、どの例でも行が保たれること、保持しないときに流れが変わらないこと、保持するときに一つの項目の流れがブックパートになること、`combined` の行の数が三つの例で和になることを確かめる。

`JobsRunsInputs.lean` に手で入れた八つの変異は、すべて検査で失敗した。

- 説明の前の制御を落とす変異、項目のない流れを落とす変異、表をブックパートから落とす変異、枠の中の流れを落とす変異。
- 保持しないときも項目を読む変異、`itemJobs` の比較を逆にする変異、`FWrapped` の前の流れを読む変異。
- `combined` から確定済みの行を落とす変異。

本体との一致は、[check-jobs-runs-inputs-shape.sh](../../experiments/pagination-proof/check-jobs-runs-inputs-shape.sh) で確かめる。
この検査は、写した Flow.hs の九行がそれぞれソースにそのまま一度あることと、`markBookParts` の全体が写した行と同じことを確かめる。
本体に一時的に入れた十の変異は、この検査がすべて拒否した。
`retaining` の比較を逆にする変異、項目の読みから `retaining` を落とす変異、`take 1` を `take 2` にする変異、`itemJobs` の比較を逆にする変異、`countBefore` に一を足す変異、`combined` から確定済みの行を落とす変異、説明の前の制御を落とす変異、項目のない流れを落とす変異、枠の中を保持しない変異、保持の分岐を入れ替える変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsInputs.olean experiments/pagination-proof/JobsRunsInputs.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsInputsBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-inputs-shape.sh
```

## 残る接続

`root_adr0352_i5_flow_jobsFromT_inputs` に残る前提は、次のとおりである。

- 値の型の `hset`（「段落の値」の節）。[表の値の型](0352-jobs-runs-values-dependencies.md) で置き換えた。
- `root_adr0352_i5_inputs_keyAt` と `root_adr0352_i5_inputs_nextIn` は、表 `t` の写し `m` について述べる。
  ループの各表での写しは `m.withShape t` で、最初の表とキーが同じなら `remaining` と `firstOf` は `m` のものと同じである（`JobsRunsKeys.withShape_remaining`、`withShape_firstOf`）。
  ループが `itemOfC` を読むたびにこの二つの定理を当てはめることは、まだ定理にしていない。
- 写しの `retain` が受け取る各流れの所有者 `owner` が、本体の `itemOwners` の `owner f`（最初の id 以下で最大の最初の id を持つ単位）であること。
- fuel が本体の再帰の回数以上であるとき、写しの `markBookParts` が本体と同じ値を返すこと。
- 前の文書から引き継ぐ `OtherOk`、`raw` と `Contiguous`、`Wrap` と行の注と幅、`hc` の `units`、`hfirst`、`hinc`、`hjobs`、`h0`。
