# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の実行が置く行と図版

## 対象と範囲

この文書は、`causalFreeFlow` の図版の実行 `runJob` が置く行と図版を対象とし、[図版の間の流れのピース](0352-jobs-steps-dependencies.md) で残った前提 `hr` を、脇の段落についての前提に置き換える。
基準は `7e18987a05ac12e54995415671059c1585124a6b` と、この文書と同じ変更に含める `JobsRuns.lean` である。
Lean 4.7.0 で、公開定理 11 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

`root_adr0352_i5_engine_jobs_steps` は、図版の実行を引数に置き、その実行が置く行と図版の条件 `hr` を前提とした。
本体の [runJob](https://github.com/tett23/golem/blob/7e18987a05ac12e54995415671059c1585124a6b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5389-L5399) は、図版の前の流れを `beginPhysicalWrapAfter` に渡して図版を置き、[paragraphs](https://github.com/tett23/golem/blob/7e18987a05ac12e54995415671059c1585124a6b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5408-L5433) で脇の段落と詩を置き、回り込みを終える。
以前の写し `CausalBoundary.runJob` は、図版の前の流れを `CausalBoundary` の原稿 `Ms` の段落だけに限っていた。
この増分は、前の流れを任意の流れ（段落、浮動する図版、表）とした写しで `hr` を導く。

## 定理と公理

`JobsRuns.lean` は、`runJob` の写し `runAt` と、それを `engineJobs` の図版の実行にした `engineRun` を定める。
`runAt` が読む値は、実行を始めるときの表 `built` から本体が計算するものを、構造 `RunAt` の欄として与える。
欄は、図版の前の流れ（以下、前の流れ）`pre`、図版の id `ident`（`bUnitFirsts built ! job`）、除外の長さ、脇の段落の起点と添字、`Beside` と `StanzaArgs`、段落の間の制御（`controlsBetween` と開始の改ページ）、行を先読みする流れ、試さなかった詩の行、`paragraph` である。
`checkPhysicalNotes` は失敗するだけなので、写しから外した。
脇の段落の繰り返しが段落ごとに使う `ready` は、段落の間の制御を、行を先読みする流れを後ろに置いて `prefixStep`（`stepPhysicalPrefix` の写し）で置く値である（`engineParas`）。

公開定理は次の十一で、完全名は次の名前に `JobsRuns.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `step_prefixStep` | [19 行](../../experiments/pagination-proof/JobsRuns.lean#L19) | `stepPhysicalPrefix` の写しは、前の流れの行と図版をその順に置く。 |
| `prefixStep_causal` | [32 行](../../experiments/pagination-proof/JobsRuns.lean#L32) | `CausalBoundary.stepPrefix` は、その設定での `prefixStep` である。 |
| `control_text` | [52 行](../../experiments/pagination-proof/JobsRuns.lean#L52) | `besideControlFlow` の流れと開始の改ページ（`isControl`）は、行も図版も置かない。 |
| `engineParas_ready` | [131 行](../../experiments/pagination-proof/JobsRuns.lean#L131) | 制御が行も図版も置かなければ、`ready` は `I5_paragraphs_counts` の前提 `hr` を満たす。 |
| `I5_runAt_steps` | [142 行](../../experiments/pagination-proof/JobsRuns.lean#L142) | `RunCounts` のもとで、実行は前の流れの行と図版、図版の id、置いた本文の数から続く番号の行を順に置く（`runPlaced`）。 |
| `runPlaced_numbered` | [171 行](../../experiments/pagination-proof/JobsRuns.lean#L171) | 前の流れが本文の数から番号を振られ、図版の id がその後の数に等しければ、実行は本文の数から続く番号だけを置く。 |
| `root_adr0352_i5_engine_runs_steps` | [186 行](../../experiments/pagination-proof/JobsRuns.lean#L186) | 図版の実行を `engineRun` にした `engineJobs` では、`RunCounts` だけから `jobsFrom` が各ピースの行と図版を一度ずつ順に置く。 |
| `engineParas_ms` | [223 行](../../experiments/pagination-proof/JobsRuns.lean#L223) | `CausalBoundary.paras` は、`msRun` の `engineParas` である。 |
| `runJob_runAt` | [228 行](../../experiments/pagination-proof/JobsRuns.lean#L228) | `CausalBoundary.runJob` は、`msRun` の `runAt` である。 |
| `msRun_counts` | [233 行](../../experiments/pagination-proof/JobsRuns.lean#L233) | `CausalBoundary` の原稿では `RunCounts` が成り立つ。 |
| `runJob_placed` | [246 行](../../experiments/pagination-proof/JobsRuns.lean#L246) | `CausalBoundary` の原稿の実行は、`runPlaced` を置く。 |

前提 `RunCounts` は五つの欄からなり、`I5_paragraphs_counts` の前提から `ready` の条件を除いた四つに、制御が行も図版も置かないこと（`controls`）を加えたものである。
四つは、`compose` が本文の数から番号を振ること、詩の行の `fallback` と `paragraph` が本文の数から続く番号の行を置くこと、保持 `hold` が何も置かないことである。
`ready` の条件は、本体の形の `engineParas` では `controls` から定理になる（`engineParas_ready`）。
`controls` は、制御が `isControl` の流れだけなら `control_text` から成り立ち、本体の制御がその流れだけであることは照合（後述）で確かめる。
`#print axioms` の結果では、十一の定理はすべて標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存し、ほかの公理に依存しない。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

次の図は、主な定理の依存だけを描く。

```mermaid
flowchart LR
  PS[step_prefixStep] --> RA[I5_runAt_steps]
  BW[CausalBoundary.step_beginWrap] --> RA
  PC[Physical.I5_paragraphs_counts] --> RA
  CT[control_text] -.-> ER[engineParas_ready]
  ER --> RA
  EW[Physical.step_endWrap] --> RA
  RC[RunCounts] --> RA
  RA --> RS[root_adr0352_i5_engine_runs_steps]
  JS[JobsSteps.root_adr0352_i5_engine_jobsFrom_steps] --> RS
  RA --> RP[runJob_placed]
  PCs[prefixStep_causal] --> EM[engineParas_ms]
  EM --> RJ[runJob_runAt]
  PCs --> RJ
  RJ --> RP
  MC[msRun_counts] --> RP
```

## 検証と再現

[JobsRunsBoundary.lean](../../experiments/pagination-proof/JobsRunsBoundary.lean) は、4 行の段で `runAt` を実行した閉じた境界 11 件と、一般定理の適用 1 件を持つ。
境界は、空の前の流れ、一つの段落、段からあふれる段落、段落の間の浮動する図版と表、二つの図版、脇の 0 から 2 個の段落、図版の後の脇の 2 個の段落、本文の数と異なる図版の id、高すぎる図版である。
期待値は本体の `runJob` の分岐から別に書き、置いた本文と図版を比べる。
高すぎる図版の境界だけは、実行が失敗することを期待値とする。
期待値を一つ書き換えた境界は失敗した。
この書き換えと、次の二つの段落の変異は、手元で一度だけ行った確かめで、`check.sh` には含めない。
一般定理の適用は、`CausalBoundary.runJob` の実行に `runJob_placed` を当てる。
`runJob_runAt` により、`check.sh` が 4864 個の原稿で golem-typeset と比べている写し `CausalBoundary.runJob` は、一般の写し `runAt` の一例である。

Lean のモデルに入れた四つの変異は、すべて証明で失敗した。
図版の id を一つずらす変異、脇の段落を図版の前のカーソルから置く変異、先読みの行を `ready` が置く変異、前の流れを逆順に置く変異である。
それぞれ `JobsRuns.lean` の一行を `sed` で書き換えてから `lean` で検査し、元に戻した。
最初の二つと最後の変異は `I5_runAt_steps` が、三つめは `engineParas_ready` が拒否した。

本体との照合は [check-jobs-runs-shape.sh](../../experiments/pagination-proof/check-jobs-runs-shape.sh) で行う。
`runAt` と `engineParas` が写す Flow.hs の九行と、[beginPhysicalWrapAfter](https://github.com/tett23/golem/blob/7e18987a05ac12e54995415671059c1585124a6b/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L302-L311) と [stepPhysicalPrefix](https://github.com/tett23/golem/blob/7e18987a05ac12e54995415671059c1585124a6b/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L273-L281) の五行が、それぞれ一度ずつあることを確かめる。
[besideControlFlow](https://github.com/tett23/golem/blob/7e18987a05ac12e54995415671059c1585124a6b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4418-L4432) は、`isControl` が挙げる流れを返す形のまま全体で比べる。
本体に一時的に入れた四つの変異は、この照合がすべて拒否した。
回り込みを終えない変異、脇の段落を図版の前のカーソルから置く変異、`UHeldNeedLines` を行アキにする変異、前の流れを落とす変異であり、それぞれ Flow.hs の一行を `sed` で書き換えてから `check-jobs-runs-shape.sh` を動かし、比較の後に本体のソースを元に戻した。
浮動する図版や表を図版の間に挟んだ原稿を本体で配置して比べることはしておらず、未確認である。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRuns.lean
sh experiments/pagination-proof/check-jobs-runs-shape.sh
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
`JobsSteps` の前提 `hr` は、`engineRun` について `RunCounts` から定理になった。
`runPlaced` は、脇の段落の行の番号を図版の id ではなく置いた本文の数から数える。
図版の id がその数と等しい（`bUnitFirsts` がカーソルと合う）ことは前提として残り、`runPlaced_numbered` はその前提のもとで実行が番号を続けることを示す。

残る前提は、`RunCounts` のうち `controls` を除く四つである。
`compose` の番号と `paragraph` の条件は、[組み直した段落の先頭 id](0352-parts-first-ids-dependencies.md) の `root_adr0352_i5_engine_parts_lines` から導く予定である。
この定理は行の番号を表の先頭 id と確定済みの行数から数えるので、その和がカーソルまでに置いた本文の数と等しいことを別に示す必要がある。
`fallback` は同じ定理から、`hold` は後続の保持の写しから導く予定である。
流れの列と `RunAt` の値をカーソルの関数とし、設定 `Env` を固定したことは、本体で表と設定を作り直すたびに値が変わることを近似したものである。
