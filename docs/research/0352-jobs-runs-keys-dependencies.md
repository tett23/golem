# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 図版のループが渡す表のキー

## 対象と範囲

この文書は、[図版のループが読む先頭 id と番号を振った流れ](0352-jobs-runs-flow-dependencies.md) で残した二つのことを定理にする。
一つは、各実行の前提 `typed`（表に値のあるキーが段落であること）を、ループが渡すどの表についても求めていた点である。
もう一つは、流れの写し `FlowModel` が単位の分類を固定の表 `shape` から読み、本体が今の表から読む差である。
基準は `a143560f7accf69d27bf83082321bb6e1d4fe027`（Flow.hs の行番号はこのコミットのもの）と、この文書と同じ変更に含める `JobsRunsKeys.lean` である。
Lean 4.7.0 で、公開定理 18 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。
`EngineRun`、`EngineRun.table`、`EngineRun.InvAfter`、`jobsFromT`、`FlowModel` は、前の文書とそこから辿る文書の定義に従う。

## 表のキーが変わらないこと

本体は、図版の脇の段落の組版を表 `cuBesides` に `Map.adjust` でだけ書き込む。
`Map.adjust` は値のあるキーの値だけを変えるので、表のキーは変わらない。
Flow.hs で `cuBesides` を書き換えるレコードの更新は四か所あり、どれも `Map.adjust` である（[5421 行](https://github.com/tett23/golem/blob/a143560f7accf69d27bf83082321bb6e1d4fe027/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5421)、[5488 行](https://github.com/tett23/golem/blob/a143560f7accf69d27bf83082321bb6e1d4fe027/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5488)、[5514 行](https://github.com/tett23/golem/blob/a143560f7accf69d27bf83082321bb6e1d4fe027/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5514)、[5578 行](https://github.com/tett23/golem/blob/a143560f7accf69d27bf83082321bb6e1d4fe027/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5578)）。
四か所はどれも、書き換えた表を `rebuild`（`numberComposedFlow`）に渡す。
`numberComposedFlow` は受け取った表をそのまま返す `Built` に入れ（[5309 行](https://github.com/tett23/golem/blob/a143560f7accf69d27bf83082321bb6e1d4fe027/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L5309)）、表を書き換えない。
写しの `EngineRun.table` は、5578 行の `Map.adjust` を `BesideAdjustment.lean` の `adjustBeside` で写したものである。

そこで `JobsRunsKeys.lean` は、二つの表のキーが同じであることを `SameKeys a b`（どのキー `k` でも `a k` と `b k` の値の有無が等しいこと）と定める。
`table_keys` は、段落が渡す表 `EngineRun.table` のキーが受け取った表のキーと同じであることを示す。
`paragraphsT_keeps` は、各段落が渡す表が性質 `Q` を保つとき、脇の段落のループが返す表も `Q` を保つことを示す。
この二つから、`root_adr0352_i5_engine_runAtT_keys` は、実行が返す表のキーが実行を始める表のキーと同じであることを導く。

## ループが表の不変条件を運ぶ形

`root_adr0352_i5_engine_jobsFromT_keysG` は、`root_adr0352_i5_engine_jobsFromT_afterG` のループの不変条件に、表についての任意の条件 `K` を足したものである。
`K` は、ループを始める表で成り立つこと（`k0`）と、実行の後に表のキーが実行を始める表のキーと同じなら保たれること（`hK`）だけを前提とする。
実行の後の表のキーの条件は、上の `root_adr0352_i5_engine_runAtT_keys` が与える。
この形では、表を読む前提を `K` が成り立つ表についてだけ求める。
その前提は、`typed`、`hid`、`EngineRun.Ok`（`ok`）、表だけの五つの等式（`hstart`、`hitem`、`houtside`、`hrest`、`hafter`）である。
`hafter` は、実行を始める表と実行が返す表の両方で `K` が成り立つことを受け取る。

## 今の表で分類する写し

本体の `numberOther` は、単位が図版の脇にあるかを、今の表のキーだけで決める（[Flow.hs 4812 行](https://github.com/tett23/golem/blob/a143560f7accf69d27bf83082321bb6e1d4fe027/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4812)）。
写しの分類 `classifiedParts` も表の値の有無だけを読むので、`classifiedParts_keys` は、キーが同じ二つの表で分類が等しいことを示す。

`FlowModel.withShape m t` は、写し `m` の分類を表 `t` で行うようにしたもので、本体が今の表で分類するのに当たる。
`withShape_parts` から `withShape_run` までの十一の定理は、`t` のキーが `shape` のキーと同じとき、次のものが `withShape m t` と `m` で等しいことを示す。

- 単位の分類（`parts`）と、表ごとの寄与（`counts`）。
- 番号を振った流れ（`flow`）と、単位の先頭 id（`firstOf`）。
- 残る流れ（`remaining`）と、ループが読む先頭 id（`nextFirst`）。
- 図版の前の流れ（`beforeJob`、`pre`）と、項目の前の流れ（`before`）と、項目の残り（`rest`）。
- 図版の実行（`run`）。

`root_adr0352_i5_flow_jobsFromT_keys` は、[前の文書](0352-jobs-runs-flow-dependencies.md) の `root_adr0352_i5_flow_jobsFromT` を、ループが各表 `t` で `withShape m t` を読む形に直したものである。
この定理では、`K t` を「`t` のキーが `shape` のキーと同じ」とする。
前提 `typed` は、`shape` に値のあるキーが段落であることだけを求め、ループが渡す表については求めない。
新しい前提 `hshape` は、ループを始める表のキーが `shape` のキーと同じであることである。
ほかの前提は前の定理と同じで、`hident`、`hpre`、`stanzaNext` は `withShape m t` について書く。
`hpos` は、実行の土台の添字の列が、表の値の有無と、`m.current` と、図版の後から数える `besideGo` の列であることとして書く。

## 定理と公理

公開定理 18 本のうち、次の五つが主な結果である。
`withShape_` で始まる定理の完全名は `JobsRunsFlow.FlowModel.` を、ほかの定理の完全名は `JobsRunsKeys.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_engine_runAtT_keys` | [JobsRunsKeys.lean 69 行](../../experiments/pagination-proof/JobsRunsKeys.lean#L69) | 前提なしで、実行が返す表のキーは実行を始める表のキーと同じである。 |
| `root_adr0352_i5_engine_jobsFromT_keysG` | [JobsRunsKeys.lean 101 行](../../experiments/pagination-proof/JobsRunsKeys.lean#L101) | ループが表の条件 `K` を運び、表を読む前提を `K` の成り立つ表についてだけ求める。 |
| `classifiedParts_keys` | [JobsRunsKeys.lean 191 行](../../experiments/pagination-proof/JobsRunsKeys.lean#L191) | キーが同じ二つの表で、単位の分類は等しい。 |
| `withShape_run` | [JobsRunsKeys.lean 271 行](../../experiments/pagination-proof/JobsRunsKeys.lean#L271) | `t` のキーが `shape` のキーと同じとき、`t` で分類する図版の実行は `shape` で分類する実行に等しい。 |
| `root_adr0352_i5_flow_jobsFromT_keys` | [JobsRunsKeys.lean 290 行](../../experiments/pagination-proof/JobsRunsKeys.lean#L290) | 今の表で分類する写しの上で、増える順に並んだ回り込みの図版の列を流れの初めから実行するループは、図版の前の流れ、図版の実行、項目の残り、最後に残る流れの行と図版を、一度ずつ順に置く。`typed` は `shape` についてだけ求める。 |

`#print axioms` の結果では、18 本のどれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` のほかに依存しない。
6 本は三つすべてに、5 本は `propext` と `Quot.sound` に、3 本は `Quot.sound` だけに依存し、4 本はどの公理にも依存しない。
`JobsRunsKeys.lean` に `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` がこれを確かめる。

```mermaid
flowchart LR
  PK[paragraphsT_keeps] --> RK[engine_runAtT_keys]
  TK[table_keys] --> RK
  RA[JobsRunsAfter.engine_runAtT_after] --> KG[engine_jobsFromT_keysG]
  RK --> KG
  CK[classifiedParts_keys] --> WP[withShape_parts]
  CK --> WR[withShape_run]
  WP --> WN[withShape_nextFirst ほか]
  KG --> FK[flow_jobsFromT_keys]
  WN --> FK
  WR --> FK
  FL[JobsRunsFlow の flow_start ほか] --> FK
```

## 検証と再現

[JobsRunsKeysBoundary.lean](../../experiments/pagination-proof/JobsRunsKeysBoundary.lean) は、[前の文書](0352-jobs-runs-flow-dependencies.md) の境界と同じ十三の単位の流れで、`#eval` の比較 9 件（うち対照 1 件）と `decide` の例 3 件を持つ。
表 `store 2 5` は、図版 1 の実行が段落 2 に 5 行を入れて渡す表で、キーは最初の表 `body` と同じである。
この表で分類する写しは、図版 1 の後の先頭 id を 17、図版 5 の id を 19 とし、`body` で分類する写しと一致する。
表 `extra` は、どの実行も作らないキー 4 を持つ表である。
この表で分類すると、図版 1 が段落 4 の 1 行も持ち、単位 4 は自分の 2 行を数えないので、図版 5 の id は 15 になる。
対照は、`body` で分類する写しが単位 4 を二度数えて、図版 5 の id を 17 とすることを示す。
期待値は、単位の行の数から別に数えて書き、`#eval` で比べる。

`JobsRunsKeys.lean` に手で入れた五つの変異は、すべて証明で失敗した。

- `SameKeys` を値まで等しいことにする変異。段落が値を書き換えるので、`table_keys` が失敗する。
- ループの不変条件から `K` を落とす変異。
- `withShape` が表を読まず、空の表で分類する変異。
- `withShape` が表を読まず、`shape` で分類する変異。この変異では対照の値（17）が `extra` の期待値（15）と食い違うので、境界も拒否する。
- 最初の表の前提 `hshape` を、自分自身とキーが同じという自明な条件にする変異。

本体との一致は、[check-jobs-runs-keys-shape.sh](../../experiments/pagination-proof/check-jobs-runs-keys-shape.sh) で確かめる。
この検査は、Flow.hs の `cuBesides` のレコードの更新がすべて `Map.adjust` であることと、`numberOther` の分類の行が Flow.hs にそのまま一度あることを確かめる。
本体に一時的に入れた三つの変異は、この検査がすべて拒否した。
5488 行を `Map.insert` にする変異、5578 行を `Map.union` にする変異、分類の行に `cuFigures` のキーを足す変異である。
変異の後に本体のソースを元に戻し、コミットに含めていない。

```sh
LEAN_PATH=<olean の場所> lean -o <olean の場所>/JobsRunsKeys.olean experiments/pagination-proof/JobsRunsKeys.lean
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/JobsRunsKeysBoundary.lean
sh experiments/pagination-proof/check-jobs-runs-keys-shape.sh
```

公理の依存は、`import JobsRunsKeys` と各定理の `#print axioms` を書いたファイルを、同じ `LEAN_PATH` で `lean` に渡して確かめた。
`check.sh` は公理の依存を数えないが、`sorry` などの語がないことを確かめる。

## 残る接続

この文書で、`typed` は `shape` のキーについての前提になってループが渡す表については求めなくなり、写しの分類が固定の表を読む差は、ループが渡す表で一致する定理になった。
残る前提は次のとおりである。

- `EngineRun.Ok` の `figure`（`hfig`）、`hold`（`callHold`）、`size`（`callSize`）。
- 実行の土台 `base` についての `compose`、`fallback`、`hold`、`stanzaNext`、`controls`、`hpos`、`htable`、`hident`、`hpre`。
- 写しの条件（`FlowModel.Ok`、`hkey`、`hcont`、`retain`）と、最初の表のキーが `shape` のキーと同じこと（`hshape`）と、`shape` についての `typed`。
