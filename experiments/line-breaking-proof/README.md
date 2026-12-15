# [root ADR 0670](../../docs/adr/0670-staged-line-breaking-proofs.md) の行分割の Lean 証明

このディレクトリは、golem-layout の行分割（`Golem.Layout.KnuthPlass.breakParagraph`）の性質を Lean 4.7.0 で証明する場所である。
[root ADR 0670](../../docs/adr/0670-staged-line-breaking-proofs.md) は、作業を命題のレビューと証明の二段に分ける。
指示者は、第一段の公理、定義、命題と依存関係を 2026-12-15 に承認した。
第二段で、すべての `by sorry` の仮置きを証明に置き換えた。
CI は穴を許さない `check.sh --complete` で確かめる。
承認した設計は `approved.txt` に記録し、命題、定義または予定の依存関係を変えるときは、再び承認を受けて `approved.txt` を書き換える。
命題、定義、前提の根拠と実際の依存関係は [Lean の依存関係](../../docs/lean-dependencies.md) にまとめる。
公理は足さないので、`check.sh` が読む `axioms.txt` は置かない。

## ファイル

モジュールは三つで、`modules.txt` に取り込みの順に並べる。
`LineBreakingModel.lean` は行分割のモデルの定義で、`sorry` を使わない。
`LineBreakingFacts.lean` は、証明が使う補助の事実（core にないリストの事実と、モデルの関数の一歩ずつの性質）で、承認した命題を使わない。
`LineBreaking.lean` は補助の事実を取り込み、補題と結論を述べて証明する。
補題の名前は `L` と番号で、結論の名前は `C` と番号で始める。
承認した補題を使う補助の定理は、`L` と `C` で始まらない名前にする。

`approved.txt` は、指示者が承認した設計である。
命題と定義は `check.sh --design` が出す指紋で、予定の依存関係は `edge` の行で記録する。

`check.sh` は、改ページの[検査](../pagination-proof/check.sh)と別に、このディレクトリのモジュールを確かめる。
使い方と報告の形は `check.sh` の頭の注釈に書いた。
引数なしでは穴を挙げるだけで、`--complete` を付けると穴があれば失敗する。
どちらでも、`approved.txt` と違う命題と定義、予定にない依存関係があれば失敗する。
`test.sh` は、`fixtures/` の小さなモジュールで `check.sh` を確かめる。
Lean は環境変数 `LEAN` で指定でき、指定がなければ `PATH` の `lean` を使う。
手元では次のように動かす。

```sh
LEAN=~/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean sh experiments/line-breaking-proof/check.sh --complete
```

`model.sh` は、`model-cases.txt` の各段落をモデルで分け、その段落の欄に書いた実装の分割点と成功した段階と比べる（`root_adr0670_a1_model`）。
実装の側は、golem-layout のテスト（`test/LineBreakingSpec.hs` の `root_adr0670_a1_model`）が同じ段落の欄を `breakParagraph` の結果と比べる。
二つが同じ欄と比べるので、どちらかが違う結果を返せば、その側のテストが失敗する。
段落は、空段落、行長ちょうど、禁則、強制の分割と単独の長い箱である。

## Haskell の実装との対応

モデルは、コミット `6afbee312a27d1be9d9cd19b1e3ec0211836e39d` の `KnuthPlass.hs` を書き写した。
次の表で、Lean の主な定義と Haskell の行を対応づける。
表にない小さな定義（`Item.natural` などの項目の量と、`markAt` などの位置の項目を読む関数）は、表の定義の一部を切り出したものである。
`fitsLine`、`boxesIn`、`ascending` と `LineBreaking.lean` の `ChainOK` は、命題を述べるために足した定義で、Haskell に対応する行はない。
対応は書き写しによるもので、Lean で証明していない。

| Lean の定義 | Haskell |
| --- | --- |
| `Hyphen`、`Hyphen.endsWithHyphen` | [`Hyphen`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L165)、[`endsWithHyphen`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L194) |
| `Hyphen.flagged` | [`itemFlagged`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L308) |
| `Item` | [`Item`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L200) |
| `infPenalty` | [`infPenalty`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L315) |
| `Params` | [`Params`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L328) |
| `badness`、`fitnessOf`、`lineDemerits` | [`badness`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L401)、[`fitnessOf`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L415)、[`lineDemerits`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L422) |
| `Eval`、`Node` | [`Eval`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L436)、[`Node`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L442) |
| `Input.breakParagraph`、`Input.passes` | [`breakParagraph`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L454)、[`passes`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L460) |
| `Input.prefixSum`、`Input.sumOver` | [`prefix`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L481)、[`sumsTo`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L487) |
| `Input.isBreak` | [`isBreak`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L488) |
| `Input.after`、`Input.skipAux` | [`after`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L498) |
| `Input.run` | [`run`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L510) |
| `Input.candidates` | `run` の [`candidates`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L511) |
| `Input.best` | [`ends`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L561) から選ぶ規則（同点の選び方は「モデルに含めないもの」） |
| `Input.step`、`Input.insertNode`、`Input.isForced` | [`step`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L513)、[`forced`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L516)、[`newNodes`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L521) |
| `Input.goAux`、`Input.fuel` | [`go`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L534) |
| `Input.pushOut`、`Input.latestFitting` | [`pushOut`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L545) |
| `Input.overfullRescue`、`Input.overflow` | [`overfullRescue`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L555) |
| `Input.evaluate` | [`evaluate`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L574)、[`alive`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L610) |
| `Input.flaggedAt`、`Input.patternAt` | [`flaggedAt`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L612)、[`patternAt`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L613) |
| `Input.toLines`、`Line`、`Breaks` | [`assemble`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L639)、[`mkLine`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L645)、[`Breaks`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L388) |
| `WellFormed.endsForced` | 段落の終わりの [`lineEnd`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/Japanese.hs#L1066) |

## モデルに含めないもの

モデルは、命題が扱う分割点、行の範囲、行を置いた理由を決める部分だけを書き写した。
次の部分は含めないので、結論はこれらを使わない入力についての主張である。

- 突き出し（[`protrusionOf`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L616)）と、行頭と行末の箱の端（[`edgesOf`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L628)）は、行の自然な幅に加えない。
- 字幅の伸縮（[`expansionOf`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L633)）は、伸びと縮みに加えない。
- 同じ罰点の和の終わりの節点から選ぶ規則（[`key`](https://github.com/tett23/golem/blob/6afbee312a27d1be9d9cd19b1e3ec0211836e39d/modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L566)）は、先に見つけた節点を選ぶ規則に置き換えた。節点の並びも、Haskell の `Map` のキーの順ではなく、作った順である。
- 行の比、字幅の伸縮の量、はみ出しの量など、`Line` の置き方の値は出力しない。
- Haskell の出力は行を置いた理由を持たない。理由に近い値は、`Breaks` の欄の成功した段階 `brPass` と、`Line` の欄のはみ出しの量 `lineOverflow` である。モデルの `Reason` は、追い出し（`pushOut`）とはみ出しの救済（`overfullRescue`）で作った節点を区別して記録する。
