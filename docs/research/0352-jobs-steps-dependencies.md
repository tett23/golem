# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の間の流れのピース

## 対象と範囲

この文書は、`causalFreeFlow` の `jobsFrom` と `itemJobs` が置く行と図版を対象とし、`I5_jobsFrom_lines` の前提 `JobsLines` の一部を解消する。
基準は `9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2` と、この文書と同じ変更に含める `JobsSteps.lean` である。
Lean 4.7.0 で、公開一般定理 9 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

`I5_jobsFrom_lines` は、`jobsFrom` がそのピース（図版の外の流れ、図版の実行、リスト項目の残り、最後の流れ）の行を一度ずつ順に置くことを導く。
その前提 `JobsLines` は、各ピースが置く行の条件と、保持が試しを一度だけ採ることを求め、さらに各ピースが浮動する図版を置かないことも求める。
本体の [jobsFrom](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5354) と [itemJobs](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5378) は、図版の間の流れを `stepPhysicalCursor` で進める。
その流れには浮動する図版や表も入りうるので、図版を置かない条件は一般の原稿では成り立たない。
この増分は、行と図版を合わせて扱う前提に置き換え、図版の実行を除くピースについてその前提を導く。

## 定理と公理

公開定理は次の九つで、完全名は次の名前に `JobsSteps.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `PieceSteps.step` | [27 行](../../experiments/pagination-proof/JobsSteps.lean#L27) | ピースの連鎖の全体で、各ピースの行と図版がその順に加わる。 |
| `PieceSteps.pre` | [36 行](../../experiments/pagination-proof/JobsSteps.lean#L36) | 何も置かずに進めたカーソルから始めても、連鎖は成り立つ。 |
| `PieceSteps.append` | [43 行](../../experiments/pagination-proof/JobsSteps.lean#L43) | 二つの連鎖をつなげる。 |
| `PieceSteps.single` | [51 行](../../experiments/pagination-proof/JobsSteps.lean#L51) | 一つのピースの連鎖を作る。 |
| `I5_itemJobs_steps` | [56 行](../../experiments/pagination-proof/JobsSteps.lean#L56) | `JobsSteps` のもとで、`itemJobs` は各ピースの行と図版を一度ずつ順に置く。 |
| `I5_jobsFrom_steps` | [96 行](../../experiments/pagination-proof/JobsSteps.lean#L96) | `JobsSteps` のもとで、`jobsFrom` は各ピースの行と図版を一度ずつ順に置く。 |
| `jobsSteps_of_jobsLines` | [145 行](../../experiments/pagination-proof/JobsSteps.lean#L145) | `JobsLines` は、図版を置かない `JobsSteps` である。 |
| `root_adr0352_i5_engine_jobs_steps` | [191 行](../../experiments/pagination-proof/JobsSteps.lean#L191) | `engineJobs` では、図版の実行が置く行と図版の条件 `hr` だけから `JobsSteps` が成り立つ。 |
| `root_adr0352_i5_engine_jobsFrom_steps` | [211 行](../../experiments/pagination-proof/JobsSteps.lean#L211) | 同じ条件のもとで、`engineJobs` の `jobsFrom` は各ピースの行と図版を一度ずつ順に置く。 |

`engineJobs` は本体の形を写す。
図版の外の流れ、リスト項目の残り、最後の流れは、引数の流れの列を `stepPhysicalCursor` の写し `placeAll` で進める。
リスト項目は、構成がページか見開きを保つときは `retainPhysicalPart` の写し `retainPart` で保持し、そうでなければ試しを一度だけ実行する。
図版の実行は引数で、その条件を `hr` として置く。
流れの列はカーソルの関数として任意に与えるので、その中身（段落、浮動する図版、表）を問わない。
`#print axioms` の結果では、`jobsSteps_of_jobsLines` は公理に依存せず、二つの主定理と `I5_jobsFrom_steps` は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  JL[JobsLines] --> SL[jobsSteps_of_jobsLines]
  SL --> JS[JobsSteps]
  PA[Physical.step_placeAll] --> EJ[engine_jobs_steps]
  RP[CausalBoundary.retainPart_retains] --> EJ
  EJ --> JS
  JS --> IS[I5_itemJobs_steps]
  IS --> FS[I5_jobsFrom_steps]
  FS --> EF[engine_jobsFrom_steps]
  EJ --> EF
```

## 検証と再現

[JobsStepsBoundary.lean](../../experiments/pagination-proof/JobsStepsBoundary.lean) は、閉じた境界 35 件と一般定理の適用 1 件を持ち、手元で 1 秒未満で終わる。
境界は、0 から 4 個の図版と、リスト項目のない場合、一つの項目、二つの項目、項目に挟まれた図版の並びで、`jobsFrom` のピースの列を比べる。
期待値は本体の `jobsFrom` と `itemJobs` の分岐から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて定理の証明で失敗した。
図版の外の流れの条件から図版を落とす変異、連鎖の行と図版を入れ替える変異、最後の流れを図版の前の流れで進める変異である。
境界はピースの列だけを比べるので、これらの変異は証明だけが拒否した。

本体との照合は [check-jobs-steps-shape.sh](../../experiments/pagination-proof/check-jobs-steps-shape.sh) で行い、`engineJobs` が写す五行が Flow.hs にそのまま一度ずつあることを確かめる。
五行は、最後の流れ、図版の外の流れ、リスト項目の保持、リスト項目の残りの `stepPhysicalCursor` の呼び出しと、項目の外の図版の実行である。
本体に一時的に入れた二つの変異は、この照合がすべて拒否した。
リスト項目の残りの最初の流れを落とす変異と、リスト項目を保持しない変異であり、比較の後に本体のソースを元に戻した。
`stepPhysicalCursor` と `placeAll`、`retainPhysicalPart` と `retainPart` の対応は、以前の増分の照合に依る。
浮動する図版や表を図版の間に挟んだ原稿を本体で配置して比べることはしておらず、未確認である。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsSteps.lean
sh experiments/pagination-proof/check-jobs-steps-shape.sh
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
`JobsLines` のうち、図版の外の流れ、リスト項目の残り、最後の流れ、保持の四つの条件は、本体の形について定理になり、図版を置かない条件は不要になった。
残る前提は、図版の実行（`runJob`）が置く行と図版の条件 `hr` である。
`hr` は、図版の前の流れ、回り込みの開始、脇の段落と詩（`paragraphs`、`parts`、`stanza`）、回り込みの終了からなり、[組み直した段落の先頭 id](0352-parts-first-ids-dependencies.md) の定理と `I5_stanza_lines` の仮定に依る。
流れの列がモデルの状態の関数であることは、本体で表を作り直すたびに流れが変わることを、カーソルの関数として近似したものである。
