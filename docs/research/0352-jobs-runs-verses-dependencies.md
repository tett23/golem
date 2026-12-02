# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 詩の行の番号と詩が返す表

## 対象と範囲

この文書は、[図版の実行の土台と段落の呼び出し](0352-jobs-runs-base-dependencies.md) で残した詩の三つの前提（`compose`、`fallback`、`stanzaNext`）を定理にする。
基準は `19c79e09ab327d15460fcfc289a487ef01e63f3a`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsVerses.lean` である。
Lean 4.7.0 で、公開定理の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`RunAtT`、`EngineRun`、`InvAfter`、`engineBase`、`CallArgs` は、前の文書とそこから辿る文書の定義に従う。

## 写しの直し

前の写しは、詩について Flow.hs と二点で異なっていた。
第一に、写しの `compose` はどのカーソルでも詩の行の番号をカーソルの本文の数から続けることを求めたが、`tryVerses` は詩の行の番号を表の先頭 id から振る（[5567 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5567)）。
第二に、写しの `paragraphsT` は詩の後の表を段落の試しの表（`RunAtT.next`）としたが、`stanza` は受け入れた試しの表 `chosenBuilt` を返す（[5583 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5583)、[5596 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5596)）。
この差は Lean の写しの差で、本体の不具合を示すものではない。

そこで、詩を表とカーソルの組を返す関数として `RunAtT` に足した。
`RunAtT` と `ParasT` の欄 `stanza`（`StanzaArgs`）を欄 `verses` に替え、`paragraphsT` の詩の分岐は `verses` が返す表を次の段落に渡す（[5486 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5486) で受け取り、[5487 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5487) で渡す）。
これに合わせて、`RunCountsT`、`RunInvT` と、そこから上の定理の欄 `compose`、`fallback`、`hold`、`stanzaNext` を、一つの前提 `verses` にまとめた。
このうち詩の後の保持 `hold` は、前の文書で `engineBase` について定理にしたもので、今は `stanzaT_inv` の前提 `hh` として、`root_adr0352_i5_flow_jobsFromT_verses` が同じく `waitForPrior` の性質から導く。
`verses` は、表がカーソルと合うとき（`InvAfter`）だけ、詩が本文の数から続く番号の行を足し、詩の後の表がカーソルと合うことを求める。
表のキーを運ぶ `JobsRunsKeys.lean` には、詩が返す表がキーを保つという前提 `vkeys` を足した。
図版のループ全体を扱う定理（`JobsRunsAfter.lean`、`JobsRunsOuter.lean`、`JobsRunsGuard.lean`、`JobsRunsFlow.lean`、`JobsRunsKeys.lean`、`JobsRunsBase.lean`）では、`verses` を図版の実行の `EngineRun.Ok` のもとでだけ求める。
表が変わらないとき以前の写しと一致することを示した `paragraphsT_const` と `runAtT_const` は、詩が表を返すので成り立たなくなり、消した。

## 表を運ぶ詩の写し

`tryVersesT`、`stanzaT`、`acceptT` は、`tryVerses`、`stanza`、`accept` に表 `σ` を足した写しである。
各詩の行は、前の詩の行が残した表で組み、その試しは行を入れた表 `updated` を持つ（[5571 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5571)）。
`acceptT` は受け入れた試しの表を返すか、残りの詩の行に渡す（[5601 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5601)）。
カーソルを次の段に送るときは、表を変えない（[5581 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5581)）。
詩の行が空の段にも入らないときは、`paragraph` が返す表を次に渡す（[5619 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5619)）。
止まることは、`PhysicalPagination` の `stanza` と同じ尺度で示した。

`stanzaT_inv` は、表についての任意の不変条件 `A` のもとで、詩が本文の数から続く番号の行を足し、返す表が `A` を保つことを示す。
`A` に求めるのは次の三つである。

- `hP`: 表がカーソルと合うとき、詩の行の番号はカーソルの本文の数から続く。
- `hu`: 詩の行を入れた表は、その行の数だけ先のカーソルと合う。
- `hf`: `fallback` は本文の数から続く番号の行を足し、返す表は残りの添字についてカーソルと合う。

## golem-typeset の詩

`engineVerseArgs` は、golem-typeset の詩を `VerseArgs` にしたものである。
詩の行 `verseLines` は、呼び出しの `compose` を確定済みの行 0、項目 0 で呼び（[5565 行](https://github.com/tett23/golem/blob/19c79e09ab327d15460fcfc289a487ef01e63f3a/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5565)）、行を入れた表での先頭 id から番号を振る。
これは `engineBreaker` を `(at, 0, 0)` で呼んだものである。
表の更新は、その組を `adjustBeside` で入れた表である。
`fallback` は、`keep` を `defaultKeep` に、`lastWanted` を 0 にした呼び出し（`fallbackArgs`）の `paragraph` と、その `paragraph` が返す表である。

`root_adr0352_i5_engine_verses` は、`InvAfter` を `A` として三つの前提を導き、`stanzaT_inv` から前提 `verses` を得る。
`hP` は `root_adr0352_i5_engine_breaker_hb` から、`hu` は `invAfter_adjust` から、`hf` は段落の定理 `root_adr0352_i5_engine_paragraph_inv` と `root_adr0352_i5_engine_next_after` から導く。
`invAfter_adjust` は、最初に残る添字に `k` 行の値を入れた表が、`k` だけ先で `InvAfter` を保つことを示す。
`root_adr0352_i5_engine_verses_keys` は、詩が返す表がキーを保つこと（`vkeys`）を `stanzaT_keeps` から示す。

## 定理と公理

主な結果は次の四つである。
完全名は、どれも `JobsRunsVerses.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `stanzaT_inv` | [JobsRunsVerses.lean 210 行](../../experiments/pagination-proof/JobsRunsVerses.lean#L210) | `hP`、`hu`、`hf` と保持が行を置かないことのもとで、`stanzaT` と `acceptT` は本文の数から続く番号の行を足し、返す表は `A` を保つ。 |
| `root_adr0352_i5_engine_verses` | [JobsRunsVerses.lean 582 行](../../experiments/pagination-proof/JobsRunsVerses.lean#L582) | 実行と `fallback` の実行の `EngineRun.Ok` のもとで、golem-typeset の詩について前提 `verses` の結論が成り立つ。 |
| `root_adr0352_i5_engine_verses_keys` | [JobsRunsVerses.lean 629 行](../../experiments/pagination-proof/JobsRunsVerses.lean#L629) | 前提なしで、詩が返す表は渡された表のキーを持つ。 |
| `root_adr0352_i5_flow_jobsFromT_verses` | [JobsRunsVerses.lean 676 行](../../experiments/pagination-proof/JobsRunsVerses.lean#L676) | 詩を `baseVerses` とした `root_adr0352_i5_flow_jobsFromT_base` の結論。前提 `verses` と `vkeys` を置かない。 |

`#print axioms` の結果では、この四つと補題 `tryVersesT_ok`、`tryVersesT_keeps`、`stanzaT_keeps`、`invAfter_adjust` は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`verseSpan_append` は `propext` だけに依存する。
`JobsRunsVerses.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe`、`implemented_by`、`extern`、`native_decide` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  TV[tryVersesT_ok] --> SI[stanzaT_inv]
  BH[engine_breaker_hb] --> EV[engine_verses]
  IA[invAfter_adjust] --> EV
  PN[engine_paragraph_inv / engine_next_after] --> EV
  SI --> EV
  TK[tryVersesT_keeps] --> SK[stanzaT_keeps]
  SK --> VK[engine_verses_keys]
  EV --> FV[flow_jobsFromT_verses]
  VK --> FV
  FB[JobsRunsBase.flow_jobsFromT_base] --> FV
```

## 検証と再現

[JobsRunsVersesBoundary.lean](../../experiments/pagination-proof/JobsRunsVersesBoundary.lean) は、4 行の段で `stanzaT` を評価する `#eval` の比較 7 件を持つ。
表は次の詩の行に振る先頭 id で、各詩の行は表から番号を振った 1 行である。
比べるのは、詩の行が 0、1、3、4（段にちょうど収まる）、5（一つあふれる）のときと、表がカーソルと合わないとき、表を更新しないときである。
期待値は `stanza` と `accept` の分岐から手で書いた。
表がカーソルと合わない入力は、表を 7 から始めて本文の数 0 のカーソルで組むもので、番号はカーソルでなく表から振るので 7 と 8 になる。
表を更新しない入力では、三つの詩の行がどれも番号 0 になる。
この二つは、前提 `hP` と `hu` を外すと番号が本文の数から続かないことを示す。

`JobsRunsVerses.lean` に手で入れた七つの変異は、すべて証明で失敗した。

- 試しが詩の行を入れる前の表を持つ変異と、次の詩の行を入れる前の表で組む変異。
- 受け入れたときに詩の最初の表を返す変異、残りの詩の行に最初の表を渡す変異、`fallback` の表を捨てる変異。
- 詩の行の番号を確定済みの行 1 から振る変異と、表に 1 行多い組を入れる変異。

本体との一致は、[check-jobs-runs-verses-shape.sh](../../experiments/pagination-proof/check-jobs-runs-verses-shape.sh) で確かめる。
この検査は、写した Flow.hs の十四行が、それぞれソースにそのまま一度あることを確かめる。
本体に一時的に入れた四つの変異は、この検査がすべて拒否した。
受け入れたときに `chosenBuilt` でなく `built` を返す変異、詩の行を確定済みの行 1 で組む変異、次の詩の行に `updated` でなく `built` を渡す変異、`fallback` の後に `nextBuilt` でなく `built` を渡す変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsVerses.olean experiments/pagination-proof/JobsRunsVerses.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsVersesBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-verses-shape.sh
```

## 残る接続

この文書で、詩の三つの前提は Flow.hs の写しについての定理になった。
残る前提は次のとおりである。

- `EngineRun.Ok` の `figure`（`hfig`）。単位の分類 `slots` と種類 `current` を同じ単位の写しから導く必要がある。
- 写しの条件（`FlowModel.Ok`、`hkey`、`hcont`、`retain`）、最初の表のキーが `shape` のキーと同じこと（`hshape`）、`shape` についての `typed`、表に入れる値の行の数 `hcomb`（この文書の時点の `hset` に代わる前提で、[表の値の型](0352-jobs-runs-values-dependencies.md) で定める）。
- 詩の `follows`（`probeNext`）と、`fallback` の呼び出しの `follows` は、写しの引数のままである。
  どちらも行の数と番号の前提には現れない。

`hfig`、`hshape`、`typed` は、後の [単位の写しと最初の表](0352-jobs-runs-units-dependencies.md) で定理にした。
