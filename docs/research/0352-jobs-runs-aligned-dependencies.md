# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 表から番号を振る脇の段落

## 対象と範囲

この文書は、図版の脇の段落についての前提 `RunCounts` のうち、欄 `paragraph` を対象とする。
`RunCounts` は [図版の実行が置く行と図版](0352-jobs-runs-dependencies.md) で置いた前提で、欄 `paragraph` は、どのカーソル `c` から段落を置いても、`c` までの本文に続く番号の行を足すこと（`Counts c s`）を求める。
基準は `5116e43493418675c712c0d94a79a14b34663890` と、この文書と同じ変更に含める `JobsRunsAligned.lean` である。
Lean 4.7.0 で、公開定理 7 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

欄 `paragraph` は、本体の段落については、どのカーソルでも成り立つ形では導けない。
本体の [paragraph](https://github.com/tett23/golem/blob/5116e43493418675c712c0d94a79a14b34663890/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5567) は `parts` を呼び、その改行器は、行の id を表 `built` の段落の先頭 id（`bUnitFirsts`）から振る。
先頭 id はカーソルに依らないので、段落を置くカーソルまでの本文の数が先頭 id と異なれば、番号は本文に続かない。
そのうえ、[paragraphs](https://github.com/tett23/golem/blob/5116e43493418675c712c0d94a79a14b34663890/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5407-L5433) は、各段落や詩が返した表（`nextBuilt`）を次の段落に渡す。
以前の写し `PhysicalPagination.paragraphs` は表を渡さないので、この受け渡しを表せなかった。

この増分は、表を渡す写しを定め、表とカーソルが合う（`Aligned`）限り段落の番号が本文に続くことを証明する。
段落が返す表が、段落の後のカーソルと合うこと（以下、表の進み）は、この増分では前提として残す。

## 定理と公理

`JobsRunsAligned.lean` は、表の型 `σ` を引数に取る三つの写しを定める。
`ParasT` は `paragraphs` が読む値を表の関数として与え、欄 `table` は、段落か詩がそのカーソルから返す表である。
本体の `paragraph` と `stanza` は表、添字、カーソルの関数なので、`table` はどちらの呼び出しも表せる。
`paragraphsT` は、各段落か詩に前の呼び出しが返した表を渡す `paragraphs` の写しで、最後の表とカーソルを返す。
`RunAtT` と `runAtT` は、`RunAt` と `runAt` に、実行を始めるときの表 `table`、表が与える先頭 id `first`、段落か詩が返す表 `next` を加えた写しである。

`Aligned first t c indices` は、`indices` の先頭の段落について、表 `t` の先頭 id がカーソル `c` までの本文の数と等しいことを表す。
本文の数は `text` の長さで、置いた行と、回り込む図版の id の数である。
浮動する図版の id は数えない。

公開定理は次の七つで、完全名は次の名前に `JobsRunsAligned.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `paragraphsT_const` | [73 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L73) | どの呼び出しも表を変えなければ、`paragraphsT` はその表での `paragraphs` である。 |
| `text_of_step` | [134 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L134) | 何も置かない段階は本文の数を変えない。 |
| `I5_paragraphsT_counts` | [143 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L143) | 始めの表がカーソルと合い、表と合うカーソルから段落が番号の続く行を足し、各段落と詩が表を進めるなら、`paragraphsT` はカーソルまでの本文に続く番号の行を足す。`compose`、詩の `fallback`、保持、準備の段には `I5_paragraphs_counts` と同じ前提を置く。 |
| `engine_paragraph_counts` | [252 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L252) | 本体の `paragraph`（`engineBreaker` を使う `parts` を、項目 0、確定済み 0 行から始める）は、所有する本文のキーの条件と空の保持（`Owned`）のもとで、先頭 id がカーソルまでの本文の数と等しければ、番号の続く行を足す。 |
| `runAtT_const` | [319 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L319) | どの段落も表を変えなければ、`runAtT` は始めの表での `runAt` である。 |
| `I5_runAtT_steps` | [382 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L382) | 前提 `RunCountsT` と、図版の id が実行の前の本文の数と前の流れの行の数の和と等しく、最初の脇の段落の先頭 id がその次であることのもとで、実行は前の流れの行と図版、図版の id、本文に続く番号の行を順に置く。 |
| `engine_paragraph_field` | [421 行](../../experiments/pagination-proof/JobsRunsAligned.lean#L421) | 本体の `paragraph` は、所有する本文のキーの条件と空の保持のもとで、改行器の読む先頭 id が表の `first` と等しければ（`hfirst`）、`RunCountsT` の欄 `paragraph` を満たす。 |

`paragraphsT_const` と `runAtT_const` は、後の [詩の行の番号と詩が返す表](0352-jobs-runs-verses-dependencies.md) の変更で詩が表を返すようになったので、消した。
この表の行番号は、この文書の基準のものである。

`RunCountsT` は `RunCounts` の欄 `paragraph` を二つに分ける。
新しい欄 `paragraph` は、表と合うカーソルからだけ番号の続く行を求め、`engine_paragraph_field` が本体の段落についてこれを導く。
欄 `next` と `stanzaNext` は、段落と詩の表の進みで、前提として残る。
欄 `compose`、`fallback`、`hold`、`controls` は `RunCounts` のものと同じである。

`I5_runAtT_steps` は `I5_runAt_steps` と同じ結論を持ち、`I5_runAt_steps` に無い前提として `ha` と `h0` を加える。
`ha` は、図版の id が、実行の前の本文の数と前の流れの行の数（`sourceText`。浮動する図版は含まない）の和と等しいことである。
`ha` は `runPlaced_numbered` の前提 `ha` と同じ形である。
`h0` は、最初の脇の段落の先頭 id が図版の id の次であることである。
本体の `besideFirsts` は所有者の先頭 id に 1 を足して数え始めるので、`h0` はこの数え方に対応するが、本体の表から導く定理はまだない。

`#print axioms` の結果では、`text_of_step` は `propext` だけに、ほかの六つは標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  PL[PartsFirstIds.root_adr0352_i5_engine_parts_lines] --> EP[engine_paragraph_counts]
  EP --> EF[engine_paragraph_field]
  SA[Physical.stanza_accept_counts] --> PC[I5_paragraphsT_counts]
  TS[text_of_step] --> PC
  PC --> RS[I5_runAtT_steps]
  BW[CausalBoundary.step_beginWrap] --> RS
  EW[Physical.step_endWrap] --> RS
  JR[JobsRuns.step_prefixStep] --> RS
  PP[Physical.paragraphs] --> PK[paragraphsT_const]
  PK --> RK[runAtT_const]
```

## 検証と再現

[JobsRunsAlignedBoundary.lean](../../experiments/pagination-proof/JobsRunsAlignedBoundary.lean) は、閉じた境界 8 件と、表を変えない実行が `runAt` であることの適用 1 件を持ち、手元で 1 秒未満で終わる。
境界では、表を一つの数とし、脇の段落はどれも表の数から 2 行の id を振る。
表と合う 5 件は、脇の段落が 0 から 3 個の場合と、前の流れが図版の場合である。
対照の 3 件は、段落が表を進めない場合、1 行進めすぎる場合、始めの表がカーソルと合わない場合で、いずれも id が本文に続かない。
期待値は `runJob` と `paragraphs` の分岐から別に書き、`#eval` で比べる。

Lean のモデルに入れた六つの変異のうち五つは、定理の証明で失敗した。

- 段落の分岐が読んだ表をそのまま渡す変異は、定理と境界の 6 件で失敗した。
- 詩の分岐が読んだ表をそのまま渡す変異は、定理で失敗した。境界は詩を含まないので、境界だけでは見逃す。
- `Aligned` で本文の数に 1 を足す変異と、改行器を確定済み 1 行から始める変異は、定理で失敗した。
- 実行が最初の脇の段落を飛ばす変異は、定理で失敗した。この変異では境界のモデルの定義が型検査を通らなかったので、境界の結果はない。
- 実行が始めの表を返す変異は、定理が返す表を述べないので定理を通り、境界の 6 件が拒否した。

本体との一致は、写した九行が Flow.hs にそのまま一度ずつあることを [check-jobs-runs-aligned-shape.sh](../../experiments/pagination-proof/check-jobs-runs-aligned-shape.sh) で確かめる。
九行は、図版の id、実行が `paragraphs` を呼ぶ行と返す表、`paragraphs` の終わりと二つの再帰と二つの呼び出し、`paragraph` の始め方である。
本体に一時的に入れた五つの変異は、この検査がすべて拒否した。
段落の後と詩の後に `nextBuilt` でなく `built` を渡す二つの変異、`parts` を確定済み 1 行から始める変異、`paragraphs` の終わりで表を返さない変異、図版の id に 1 を足す変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。
本文の行の id を実際の原稿で表から読み、カーソルの本文の数と比べる照合は、この増分ではしていない。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsAligned.lean
sh experiments/pagination-proof/check-jobs-runs-aligned-shape.sh
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
欄 `paragraph` は、表と合うカーソルについて、本体の段落の定理になった。
残る前提は次のとおりである。

- 表の進み（欄 `next`）。段落が最後に表に入れた改行の行数が、段落が実際に置いた行数と等しく、次の段落の先頭 id がその分だけ進むことを示す必要がある。`parts` の写しは最後に表へ入れた改行を返さないので、返すように写しを広げる必要がある。
- 詩の表の進み（欄 `stanzaNext`）と、詩についての欄 `compose` と `fallback`。
- 最初の脇の段落の先頭 id（`h0`）と、図版の id（`ha`）を本体の表から導く接続。
- 所有する本文のキーの条件と空の保持（`Owned`）と、改行器の読む先頭 id が表の `first` と等しいこと（`hfirst`）。
- 図版の実行を並べる `jobsFrom` の段で、実行が返す表を次の実行に渡す写し。今の `engineJobs` は表を渡さない。
