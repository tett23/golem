# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 一ページに回した図版の縮小

## 対象と範囲

この文書は、一ページに回した図版の大きさを、回した版面の枠に合わせて決める計算を対象とする。
基準は `bffc96f4fe957fc13c180bb6f8ecac77d432ba23` と、この文書と同じ変更に含める `TurnedFigure.lean` である。
Lean 4.7.0 で、公開一般定理 3 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、`rotate` を付けた図版を [Flow.hs の placeFigure](https://github.com/tett23/golem/blob/bffc96f4fe957fc13c180bb6f8ecac77d432ba23/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4191) が置く。
回した図版は、段の字詰めの代わりに、[figurePageFrame](https://github.com/tett23/golem/blob/bffc96f4fe957fc13c180bb6f8ecac77d432ba23/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4181) が返す枠の長さを幅の上限にする（[4206 行](https://github.com/tett23/golem/blob/bffc96f4fe957fc13c180bb6f8ecac77d432ba23/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4206)）。
行数も、段の行数の代わりに枠の行数を使い、どちらも [fitFigure](https://github.com/tett23/golem/blob/bffc96f4fe957fc13c180bb6f8ecac77d432ba23/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L6062) に渡す。
モデルの `turned` は、前の増分の [図版の縮小](0352-fit-figure-dependencies.md) の `fit` と `acrossMax`、[長さの換算と回した図版の枠](0352-units-frame-dependencies.md) の `frameLines` をこの順に組み合わせる。
キャプションの行数が枠の行数に達する図版は G07038 になって置かれないので、キャプションの定理はその行数が枠の行数より少ないことを前提にする。
回した図版をどのページに置くか、版面の寸法の計算、style.toml の寸法の読み取りは、この増分の対象外である。

## 定理と公理

公開定理は次の三つで、完全名は次の名前に `TurnedFigure.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_turned_along` | [18 行](../../experiments/pagination-proof/TurnedFigure.lean#L18) | 縦横比の分母が正なら、回した図版の幅は枠の長さを超えない。 |
| `root_adr0352_i5_turned_fits` | [42 行](../../experiments/pagination-proof/TurnedFigure.lean#L42) | 行送りが正で、枠が一行を収めるなら、キャプションのない図版の高さは枠の幅を超えない。 |
| `root_adr0352_i5_turned_caption_fits` | [55 行](../../experiments/pagination-proof/TurnedFigure.lean#L55) | 同じ前提で、キャプションが 1 行以上かつ枠の行数より少なければ、図版の高さとキャプションの行の幅の和は枠の幅を超えない。 |

二つの補助定理は、`acrossMax` の整数での計算が、行数が足りる場合に自然数の式と等しいことを示す。
`#print axioms` の結果では、三定理はいずれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  K[FitFigure.fit_keeps] --> A[turned_along]
  N[FitFigure.fit_narrower] --> A
  R[FitFigure.fit_room] --> F[turned_fits]
  R --> C[turned_caption_fits]
  FF[UnitsFrame.frame_fits] --> F
  FF --> C
  FO[UnitsFrame.frame_one] --> F
  RN[room_none] --> F
  RS[room_some] --> C
```

## 検証と再現

[TurnedFigureBoundary.lean](../../experiments/pagination-proof/TurnedFigureBoundary.lean) は、閉じた境界 54 件と一般定理の適用 3 件を持ち、手元で 1 秒未満で終わる。
境界は、二つの枠、縦横比 1、3/2、1/3、枠より短い幅、枠と同じ幅、枠の二倍の幅、キャプションなし、1 行、3 行の組である。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
幅を枠の長さで抑えない変異、枠の行数を一つ多く数える変異、キャプションの行を差し引かない変異である。
定理の証明は三つとも失敗し、証明を外して境界だけで比べても、54 件のうちそれぞれ 5 件、29 件、21 件が失敗した。

本体との比較は [TurnedFigureFonts.hs](../../experiments/pagination-proof/TurnedFigureFonts.hs) で行う。
この比較は、三つの画像、6 種類の幅（指定なし、`20%`、`50%`、`20mm`、`80mm`、`200mm`）、キャプションの有無を組み合わせた 36 の原稿を組み、置いた図版の大きさを、版面から求めた枠でのモデルの値と比べる。
横組みと縦組み、free と grid の四つの組でそれぞれ 36 件すべてが一致し、回した印が付き、診断は出なかった。
縮めた図版は、横組みで 21 件、縦組みで 17 件であり、縮めた図版と縮めない図版の両方を含む。
本体の 4206 行の幅の上限を、回した図版でも段の字詰めにするよう一時的に変えた変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/TurnedFigure.lean
TURNED_FIGURE_WRITING=vertical TURNED_FIGURE_ALIGNMENT=grid \
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/TurnedFigureFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
三定理は、回した図版が枠の長さを超えず、キャプションと合わせて枠の幅に収まることを示す。
回した図版を置くページの選び方と、そのページの前後の本文の流れ、版面の寸法の計算、style.toml の寸法の読み取り、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
