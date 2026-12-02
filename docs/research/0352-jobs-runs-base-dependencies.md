# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の実行の土台と段落の呼び出し

## 対象と範囲

この文書は、[図版のループが渡す表のキー](0352-jobs-runs-keys-dependencies.md) で残した前提のうち、図版の実行 `runJob` と脇の段落の呼び出し `paragraph` が表のほかに読むものについての前提を定理にする。
基準は `cf808578393a9a8b2834ca6a6193925813eba1a3`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsBase.lean` である。
Lean 4.7.0 で、公開定理 11 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`RunAtT`、`PartsCall`、`EngineRun`、`FlowModel`、`withShape` は、前の文書とそこから辿る文書の定義に従う。

## 実行の土台

`engineBase` は、表 `t` から始まる図版 `job` の実行が読むものを、`runJob` の読み方で定めた `RunAtT` である。
`runJob`（[5442 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5442)）は、図版の id を表の先頭 id から読み（[5446 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5446)）、脇の段落の添字を `besideParagraphs` で選ぶ（[5450 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5450)）。
そこで `engineBase` は、表を `t` とし、図版の id を `(m.withShape t).firstOf t job` とし、図版の前の流れを `(m.withShape t).pre` とし、添字の列を `besideGo`（`besideParagraphs` の `go` の写しで、[実行を始める表の文書](0352-jobs-runs-start-dependencies.md) で定める）の列とする。
この定め方で、前提 `htable`、`hident`、`hpre`、`hpos` は定義から成り立つ。

各段落の前の流れは、二つの段落の間の単位の制御と、段落の始まりの区切りである（[5453 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5453)、[5466 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5466)）。
`UnitKind` は `besideControlFlow`（[4471 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4471)）が見分ける単位の種類で、`besideControlFlow` が `Nothing` を返す種類をまとめて `other` とする。
`controlsBetween` と `controlPrefix` はこの二行の写しであり、`root_adr0352_i5_base_controls` は、前の流れが行も図版も置かないこと（前提 `controls`）を示す。

詩の後の保持 `held` は、段落のスタイルが後続と組にする行を持つときだけ、`keepPhysicalNext` で後続の行を待つ（[5592 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5592)）。
`engineBase` は脇の段落の `Beside` の `holds` と `hold` をこの写しにするので、前提 `hold`（保持が行を置かないこと）は `waitForPrior` の性質から成り立つ。

## 段落の呼び出し

`CallArgs.call` は、`paragraph` の一回の呼び出しが読む `PartsCall` を、保持と、表に入れる値 `combined` の写しで定めたものである。
`paragraph` の保持は、詩と同じ形の `held` である（[5643 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5643)）。
`root_adr0352_i5_call_hold` は、この保持が行も図版も置かないこと（前提 `callHold`）を示す。

`combined` は、元の値の行を、確定済みの行と、試しの位置で組み直した行の連結に置き換えたものである（[5628 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5628)）。
確定済みの行の数は `countBefore` で（[5626 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5626)）、写しでは `b` である。
写しの `FlowModel` では、番号を振る走査は値の行の数を `size` で読む。
写しの呼び出し `CallArgs.call combine` は、表に入れる値を引数の関数 `combine` で作り、その行の数が `b` と組み直した行の数の和であること（`CombineSize`）だけを求める。
`root_adr0352_i5_call_size` は、`combine` がこの条件を満たすこと（`hcomb`）のもとで、前提 `callSize` を示す。
値の行の数を置く関数 `setLines` を持つ型では、`setCombine setLines` が `CombineSize` を満たす（`root_adr0352_i5_set_combine_size`）。
`JobsRunsBaseBoundary.lean` の例は、値を行の数そのものとした場合である。
本体の値の型と `combined` についての条件は、[表の値の型](0352-jobs-runs-values-dependencies.md) で示した。

## 定理と公理

公開定理 11 本のうち、主な結果は次の四つである。
完全名は、どれも `JobsRunsBase.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_base_controls` | [JobsRunsBase.lean 95 行](../../experiments/pagination-proof/JobsRunsBase.lean#L95) | 前提なしで、段落の前の流れは行も図版も置かない。 |
| `root_adr0352_i5_call_hold` | [JobsRunsBase.lean 154 行](../../experiments/pagination-proof/JobsRunsBase.lean#L154) | 前提なしで、段落の後の保持は行も図版も置かない。 |
| `root_adr0352_i5_call_size` | [JobsRunsBase.lean 159 行](../../experiments/pagination-proof/JobsRunsBase.lean#L159) | `hcomb` のもとで、表に入れる値の行の数は確定済みの行の数と組み直した行の数の和である。 |
| `root_adr0352_i5_flow_jobsFromT_base` | [JobsRunsBase.lean 231 行](../../experiments/pagination-proof/JobsRunsBase.lean#L231) | 土台を `engineBase`、呼び出しを `CallArgs.call` とした `root_adr0352_i5_flow_jobsFromT_keys` の結論。前提 `htable`、`hident`、`hpre`、`hpos`、`controls`、`hold`、`callHold`、`callSize` を置かない。 |

`#print axioms` の結果では、11 本のどれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` のほかに依存しない。
4 本は三つすべてに、1 本は `propext` と `Quot.sound` に、4 本は `propext` だけに依存し、`root_adr0352_i5_call_size` と `root_adr0352_i5_set_combine_size` はどの公理にも依存しない。
`root_adr0352_i5_set_combine_size` は後の [表の値の型](0352-jobs-runs-values-dependencies.md) の変更で足した定理で、その公理は `JobsRunsValuesBoundary.lean` の `#print axioms` で確かめた。
`JobsRunsBase.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  BC[besideControlFlow_controls] --> PC[controlPrefix_controls]
  PC --> CT[base_controls]
  SH[step_held] --> CH[call_hold]
  CT --> FB[flow_jobsFromT_base]
  CH --> FB
  CS[call_size] --> FB
  FK[JobsRunsKeys.flow_jobsFromT_keys] --> FB
```

## 検証と再現

[JobsRunsBaseBoundary.lean](../../experiments/pagination-proof/JobsRunsBaseBoundary.lean) は、`#eval` の比較 8 件と、保持についての `rfl` の例 2 件を持つ。
前の流れの比較は 6 件で、単位 3 から 8 と、改ページで始まる段落 9 を使う。
単位 3 から 8 は、間隔（3）、改ページ禁止（4）、制御でない単位（5 と 8）、後続との組（6）、流れを出さない保持（7）である。
比べる区間は、単位 3、4、6 の制御と段落 9 の始まりの区切りが並ぶ区間、単位が一つの区間、隣り合う段落、添字が前の段落より後にない二つの区間、流れを出さない単位だけの区間である。
`combined` の行の数の比較は 2 件で、確定済みの行が 0 のときと 2 のときである。
期待値は `besideControlFlow` と行の数から手で書いた。

`JobsRunsBase.lean` に手で入れた八つの変異は、すべて証明で失敗した。

- `other` が段落の流れを返す変異と、前の流れの最後に段落を足す変異。どちらも `controls` が失敗する。
- `combined` が組み直した行を数えない変異。`callSize` が失敗する。
- 保持しない側で図版を送る変異。`callHold` が失敗する。
- 表を空にする変異、添字の列が制御を飛ばさない変異、図版の id を次の単位の先頭 id にする変異、前の流れを空にする変異。それぞれ `htable`、`hpos`、`hident`、`hpre` が失敗する。

本体との一致は、[check-jobs-runs-base-shape.sh](../../experiments/pagination-proof/check-jobs-runs-base-shape.sh) で確かめる。
この検査は、写した Flow.hs の九行と Physical.hs の `keepPhysicalNext` の一行が、それぞれのソースにそのまま一度あることを確かめる。
`besideControlFlow` の全体は、以前からの `check-jobs-runs-shape.sh` が確かめる。
本体に一時的に入れた四つの変異は、この検査がすべて拒否した。
保持の条件を `>= 0` にする変異、`combined` から確定済みの行を落とす変異、`keepPhysicalNext` の `max 1` を `max 0` にする変異、図版の id を `job + 1` の先頭 id にする変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsBase.olean experiments/pagination-proof/JobsRunsBase.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsBaseBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-base-shape.sh
```

## 残る接続

この文書で、実行の土台が表のほかに読むものと、呼び出しの保持と行の数は、Flow.hs の写しについての定理になった。
残る前提は次のとおりである。

- `EngineRun.Ok` の `figure`（`hfig`）。図版として数える単位が図版であることで、単位の分類 `slots` と種類 `current` を同じ単位の写しから導く必要がある。
- 詩の `compose` と `stanzaNext`、詩の `fallback`。
- 写しの条件（`FlowModel.Ok`、`hkey`、`hcont`、`retain`）、最初の表のキーが `shape` のキーと同じこと（`hshape`）、`shape` についての `typed`、`combine` の行の数 `hcomb`（[表の値の型](0352-jobs-runs-values-dependencies.md) で本体の値について示した）。

詩の二つの前提は、今の写しのままでは Flow.hs から導けない。
第一に、`compose` はどのカーソルでも詩の行の番号がカーソルの本文の数から続くことを求めるが、Flow.hs の `tryVerses` は詩の行の番号を表の先頭 id から振る（[5566 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5566)）。
二つが等しいのは表とカーソルが合うときだけなので、段落の `paragraph` と同じく、表の不変条件のもとでだけ番号を求める形に前提を分ける必要がある。
第二に、`paragraphsT` の詩の分岐は次の表を `EngineRun.table`（段落の試しで組み直した表）とするが、Flow.hs の `stanza` は詩の行の試しで組み直した表を返す（[5573 行](https://github.com/tett23/golem/blob/cf808578393a9a8b2834ca6a6193925813eba1a3/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5573) からの `accept`）。
写しの詩の後の表は Flow.hs の表と異なるので、`stanzaNext` を導くには、詩が返す表を `RunAtT` に足して写しを直す必要がある。
この差は Lean の写しの差で、本体の不具合を示すものではない。
