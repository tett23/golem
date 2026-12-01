# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版の実行の間で表を渡すループ

## 対象と範囲

この文書は、[図版の実行を始める表](0352-jobs-runs-start-dependencies.md) で残した前提 `ha` を、図版のループが運ぶ不変条件から導く。
`ha` は、図版の id が、実行の前に置いた本文の数と、図版の前の流れの行の数の和に等しいことである。
基準は `82bcaea4db215b48c752449f2b6543a8fa85841b` と、この文書と同じ変更に含める `JobsRunsOuter.lean` である。
Lean 4.7.0 で、公開定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`EngineRun`、`EngineRun.Ok`、`EngineRun.Inv` は [表の不変条件のもとの脇の段落](0352-jobs-runs-next-dependencies.md) の、`RunAtT`、`runAtT`、`runPlacedT` は [表から番号を振る脇の段落](0352-jobs-runs-aligned-dependencies.md) の、`Jobs`、`jobsFrom`、`JobPiece`、`jobPieces`、`PieceSteps` は [ピースの行と図版](0352-jobs-steps-dependencies.md) の定義に従う。

本体の [jobsFrom と itemJobs](https://github.com/tett23/golem/blob/82bcaea4db215b48c752449f2b6543a8fa85841b/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5357-L5388) は、ある図版の実行が返した表 `built` を次の図版の実行に渡す。
リスト項目の外の図版の後のループは `placedBuilt` を、項目の最初の図版の後の `itemJobs` は `firstBuilt` を、項目の中の二つ目以降の図版は `nextBuilt` を受け取る。
項目の残りは受け取った表をそのまま返し、項目を出た後のループはその表（`placedBuilt`）を受け取る。
保持するリスト項目の試し（`retainPhysicalPart`）は、どのカーソルで試しても、項目を始めたときの表から実行する。
以前の写し `jobsFrom` は表を持たないので、ある実行が表を変えたときに次の実行が読む表を表せなかった。

`ha` はカーソルの本文の数を含むので、一つの実行の中では導けない。
そこでこの文書は、表が次の単位に与える先頭 id がカーソルの本文の数と等しいことを、ループの不変条件として図版の間で運ぶ。
すると `ha` のうちカーソルに依る部分はループが運び、残りは表だけの等式と、実行が返す表についての条件になる。

## 定義

`JobsRunsOuter.lean` は、表を渡すループの写しと、その不変条件を次のとおり定める。

- `JobsT σ` は、`Jobs` の `itemOf` のほかの欄を表 `σ` の関数にしたものである。図版の実行は、表とカーソルの組を返す。
- `itemJobsT` と `jobsFromT` は、`itemJobs` と `jobsFrom` に表を渡す写しである。各実行は前の実行が返した表から始まり、項目の残りは受け取った表を返し、保持の試しは項目を始めたときの表から実行する。
- `JobsT.shape` は、`itemOf` を同じくし、ほかの欄は読まれない値を持つ `Jobs` である。ピースの列 `jobPieces` は `itemOf` だけを読むので、表を渡すループのピースもこの `Jobs` から求める。
- `JobsStepsT j P A H` は、`JobsSteps` に二つの不変条件を加えた前提である。`A t prior done n` は図版のループを始めるところで、`H t prior done job n` は図版の実行を始めるところで成り立つ。`n` はカーソルの本文の数である。
- `engineJobsT` は、表を渡す `engineJobs` である。図版の間の流れは、本体の `remainingKeyed prior done built` と同じく表の関数で、`placeAll` で進める。
- `enginePT` は、`engineJobsT` の各ピースが、ある表のもとで置く行と図版である。

`JobsStepsT` の七つの欄は、各ピースが不変条件を次のピースへ運ぶことを求める。

| 欄 | 前の条件 | 後の条件 |
| --- | --- | --- |
| `start` | リスト項目の外の図版で `A` | 同じカーソルで `H` |
| `inItem` | 項目の中の二つ目以降の図版で、前の図版の後の `A` | 同じカーソルで `H` |
| `outside` | 項目の最初の図版で `A`。項目の前の流れを置く | 置いた後のカーソルで `H` |
| `run` | `H`。図版を実行する | 返した表と、置いた後のカーソルで、その図版の後の `A` |
| `itemRest` | 項目の最後の図版の後の `A`。項目の残りを置く | 項目の後の `A` |
| `finish` | `A`。最後の図版の後の流れを置く | なし |
| `retain` | なし | 保持は試しを一度だけ実行した値を返す（`JobsSteps.retain` と同じ） |

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `JobsRunsOuter.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `itemJobsT_figures` | [94 行](../../experiments/pagination-proof/JobsRunsOuter.lean#L94) | `itemJobsT` が残す図版は、`I5_itemJobs_figures` と同じく、後の図版から項目に属するものを前から除いた残りである。最後の図版は、`prior` に項目に属する後の図版を続けた列の最後である。 |
| `I5_itemJobsT_steps` | [155 行](../../experiments/pagination-proof/JobsRunsOuter.lean#L155) | `JobsStepsT` のもとで、前の図版の後の `A` から始めた `itemJobsT` は、各ピースの行と図版を一度ずつ順に置き、返す表とカーソルで項目の後の `A` を残す。 |
| `I5_jobsFromT_steps` | [203 行](../../experiments/pagination-proof/JobsRunsOuter.lean#L203) | `JobsStepsT` のもとで、`A` から始めた `jobsFromT` は、各ピースの行と図版を一度ずつ順に置く。証明では、各実行が `H` の成り立つカーソルで始まることを示し、実行のピースの性質を `JobsStepsT.run` から得る。 |
| `root_adr0352_i5_engine_jobsFromT_steps` | [316 行](../../experiments/pagination-proof/JobsRunsOuter.lean#L316) | `engineJobsT` について、`A` を「表が次の単位に与える先頭 id（`nextFirst`）がカーソルの本文の数と等しい」とし、`H` を実行の `ha` とした前の定理である。前提は、ループを始める表とカーソルでの `A`（`h0`）、表だけの等式 `hstart`、`hitem`、`houtside`、`hrest`、`ha` が成り立つカーソルでの実行についての条件 `hr` である。 |
| `root_adr0352_i5_engine_jobsFromT_runs` | [371 行](../../experiments/pagination-proof/JobsRunsOuter.lean#L371) | 前の定理の実行を、本体の `runJob` の写し（`EngineRun.runAtT`）にしたものである。`hr` の行と図版の部分は `root_adr0352_i5_engine_runAtT_start` から導き、各実行の前提に `ha` は残らない。実行についての前提は、`ok`、`compose`、`fallback`、`hold`、`stanzaNext`、`controls`、`typed`、`hpos`、`hid` と、返した表が次の単位にカーソルの本文の数を与えること（`hnext`）である。 |

表だけの等式は、どれも図版の id か次の単位の先頭 id を、別の単位の先頭 id と流れの行の数で表す。

- `hstart`: リスト項目の外の図版の id は、次の単位の先頭 id と、図版の前の流れ（実行の `pre`）の行の数の和である。
- `hitem`: 項目の中の二つ目以降の図版の id は、前の図版の後の単位の先頭 id と、実行の `pre` の行の数の和である。
- `houtside`: 項目の最初の図版の id は、次の単位の先頭 id と、項目の前の流れの行の数と、実行の `pre` の行の数の和である。
- `hrest`: 項目の後の単位の先頭 id は、項目の最後の図版の後の単位の先頭 id と、項目の残りの行の数の和である。

`#print axioms` の結果では、五つの定理はどれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
`JobsRunsOuter.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  IF[itemJobsT_figures] --> JS[I5_jobsFromT_steps]
  IS[I5_itemJobsT_steps] --> JS
  PS[JobsSteps.PieceSteps.append] --> JS
  JS --> ES[engine_jobsFromT_steps]
  PA[step_placeAll] --> ES
  RP[CausalBoundary.retainPart_retains] --> ES
  ES --> ER[engine_jobsFromT_runs]
  RS[JobsRunsStart.root_adr0352_i5_engine_runAtT_start] --> ER
```

## 検証と再現

[JobsRunsOuterBoundary.lean](../../experiments/pagination-proof/JobsRunsOuterBoundary.lean) は、`jobsFromT` の閉じた比較 8 件（うち対照 2 件）と、ピースの列の比較 1 件を持ち、手元で 1 秒未満で終わる。
境界の表は数で、次の実行が読む先頭 id である。
各実行は、表の値を図版の id にし、その次の数から二行の脇の段落を置き、三つ先の表を返す。
項目の前の流れ、項目の残り、最後の図版の後の流れは、それぞれ id 100、200、300 の一行を置く。
比べる入力は、図版なし、図版一つ、二つ、三つ、項目の二つの図版の後に項目の外の図版、項目の外の図版の後に項目の二つの図版である。
二つの対照は、実行が返した表を捨てるループで、項目の外と項目の中のどちらでも、二つ目の実行が最初の表の id を繰り返すことを示す。
期待値は、本体の `jobsFrom` と `itemJobs` の分岐から別に書き、`#eval` で比べる。

`JobsRunsOuter.lean` に入れた六つの変異は、すべて定理の証明で失敗した。
項目の外の図版の後に受け取った表を渡す変異、項目の中の二つ目以降の図版に項目の表を渡す変異、項目を出た後のループを項目の表から続ける変異、項目の最初の図版をその図版の後として実行する変異、項目を出た後のループを項目の最初の図版の後として続ける変異、項目の前の流れを置かない変異である。
定理を外し、変異した定義だけをコンパイルして境界を動かすと、四つを境界も拒否した。
境界が通した二つは、項目の最初の図版の実行と項目を出た後のループに渡す `prior` を変える変異である。
境界の実行と流れは `prior` を読まないので、この二つの変異は境界の出力を変えない。

本体との一致は、写した十行が Flow.hs にそのまま一度ずつあることを [check-jobs-runs-outer-shape.sh](../../experiments/pagination-proof/check-jobs-runs-outer-shape.sh) で確かめる。
十行は、保持の試しの始まりと、その中の最初の実行と `itemJobs` の呼び出し、保持の後と項目の外の図版の後の `jobsFrom` の呼び出し、項目の外の図版の実行、`itemJobs` の中の実行と再帰、項目の残りが返す値である。
本体に一時的に入れた六つの変異は、この検査がすべて拒否した。
四つの呼び出しのそれぞれで返された表の代わりに受け取った表を渡す変異、項目の残りが初めの表を返す変異、項目の最初の図版を初めの表から実行する変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsOuter.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsOuterBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-outer-shape.sh
```

## 写しの範囲

写しは、本体と次の四点で異なる。

- `itemOf` は表に依らない。本体は図版の項目を `remainingKeyed prior done built` の中から読むので、表に依る。ピースの列は `itemOf` だけで決まるので、表がリスト項目の所属を変えないことは定理の外にある。
- `enginePT` は、各ピースが置く行と図版を、ある表のもとの値として述べる。どの表かは結論に現れない。
- 最後の図版の後の流れは表を変えず、`jobsFromT` は最後の表をそのまま返す。本体は、その表にページを書き込んで返す。
- `itemJobsT` は、本体の `itemJobs` が返す項目の行の id（`ids`）を返さない。`retainPhysicalPart` がその id を読むところは、`JobsSteps` と同じく、保持が試しを一度だけ実行した値を返すという欄 `retain` に含める。

本体は、項目を保持しないとき（`retaining` が偽のとき）に項目の分岐に入らない。
写しは、以前の `Jobs` と同じく、これを `itemOf` が `none` を返すことで表す。

## 証明の穴と残る接続

「定理と公理」の節のとおり、公理の依存に証明の穴は現れなかった。
各実行の前提 `ha` は、ループの不変条件と、表だけの四つの等式（`hstart`、`hitem`、`houtside`、`hrest`）に置き換わった。
残る前提は次のとおりである。

- 実行が返す表で、その図版の後の単位の先頭 id が、実行の後のカーソルの本文の数と等しいこと（`hnext`）。これは、実行が図版の脇に置いた行の数が、返した表での図版の寄与に入ることである。
- ループを始める表とカーソルで、次の単位の先頭 id がカーソルの本文の数と等しいこと（`h0`）。
- 表だけの四つの等式。これは、本体の `numberComposedFlow` が流れに振る id と、表の先頭 id の算術が合うことである。
- 各実行の `EngineRun.Ok` の四つの前提（`ok`）と、詩の欄 `stanzaNext`、`fallback`、`hold`、および値のあるキーが段落であること（`typed`）。
- 各実行の `compose`、`controls`、`hpos`、`hid`。この四つは、[図版の実行を始める表](0352-jobs-runs-start-dependencies.md) の `root_adr0352_i5_engine_runAtT_start` の前提のまま残る。
