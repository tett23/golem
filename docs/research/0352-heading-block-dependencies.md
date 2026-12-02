# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 見出しとキャプションの行の区画

## 対象と範囲

この文書は、見出しとキャプションの行送り、行数、位置を決める `headingBlockAligned` を対象とする。
基準は `6609bc586d203960387de8e448e9463f948eff11` と、この文書と同じ変更に含める `HeadingBlock.lean` である。
Lean 4.7.0 で、公開一般定理 6 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [回り込む図版の長さ](0352-figure-depth-dependencies.md) は、キャプションの行送り `cp` を本体から受け取った。
その値は、[Paginate.hs の headingBlockAligned](../../modules/golem-layout/src/Golem/Layout/Paginate.hs#L98) が求める。
図版のキャプションは、[Flow/Figures.hs の captionSpanOf](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L169) で、中央揃え、最少 1 行のこの関数を使う。
見出しも、[Flow/Build.hs の 1299 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1299) で、見出しのスタイルの揃えと最少行数でこの関数を使う。

この関数は、版面の文字の大きさ `fs`、行送り `p`、区画の文字の大きさ `s`、行数 `m`、最少行数 `least`、揃えを受け取る。
区画の行送り `hp` は `p * s / fs` を Haskell の `round` で丸めた値で、ちょうど半分のときは偶数の側へ丸める。
行の広がりは `max 1 m - 1` 行分の `hp` と `s` の和で、区画の行数 `n` は、`n - 1` 行分の `p` と `fs` の和が広がりを収める最少の行数と、1 と `least` の最大である。
位置は、残りの空きを揃えに従って前、中央、後ろに置く。

モデルは、負でない整数の sp で書く。
本体は Integer の床除算で行数を求めるが、分子が負になるときは最大の相手の 1 以上の値が選ばれるため、自然数の切り捨ての引き算でも結果は同じである。
キャプションと見出しの行数そのものを決める組版、見出しのスタイルの最少行数を決める `headingLines`、見出しに段落スタイルの行送りがあるときの別の計算は、この増分の対象外である。

## 定理と公理

公開定理は次の六つで、完全名は次の名前に `HeadingBlock.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_pitch_nearest` | [42 行](../../experiments/pagination-proof/HeadingBlock.lean#L42) | `fs` が正なら、行送りと正確な値の差は `fs` の半分（奇数なら切り上げ）以内である。 |
| `root_adr0352_i5_pitch_tie_even` | [64 行](../../experiments/pagination-proof/HeadingBlock.lean#L64) | ちょうど半分のとき、丸めた値は偶数である。 |
| `root_adr0352_i5_span_least` | [75 行](../../experiments/pagination-proof/HeadingBlock.lean#L75) | 区画の行数は 1 以上で、最少行数以上である。 |
| `root_adr0352_i5_span_holds` | [81 行](../../experiments/pagination-proof/HeadingBlock.lean#L81) | 行送りが正なら、区画の行数の範囲は行の広がりを収める。 |
| `root_adr0352_i5_span_fewest` | [104 行](../../experiments/pagination-proof/HeadingBlock.lean#L104) | 行数が 1 と最少行数より多いときは、一行少ない範囲では収まらない。 |
| `root_adr0352_i5_offset_inside` | [124 行](../../experiments/pagination-proof/HeadingBlock.lean#L124) | どの揃えでも、位置と広がりの和は区画の範囲を超えない。 |

`#print axioms` の結果では、六定理はいずれも標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  R[roundHalfEven] --> N[pitch_nearest]
  R --> T[pitch_tie_even]
  S[span] --> L[span_least]
  S --> H[span_holds]
  S --> F[span_fewest]
  H --> O[offset_inside]
```

## 検証と再現

[HeadingBlockBoundary.lean](../../experiments/pagination-proof/HeadingBlockBoundary.lean) は、閉じた境界 130 件と一般定理の適用 6 件を持ち、手元で 1 秒未満で終わる。
丸めの 10 件は、半分より下、上、ちょうど半分で商が偶数と奇数の場合を含む。
区画の 108 件は、版面の 3 組、区画の文字の大きさ 4 種類、行数 0、1、3、最少行数 0、1、3 の組である。
位置の 12 件は、三つの揃えと、空きのある区画と空きのない区画である。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
ちょうど半分を常に切り上げる変異と、行数の切り上げの `+ p` を一つ外す変異は、証明が失敗した。
後ろ揃えの位置を一つ増やす変異は、`root_adr0352_i5_offset_inside` の証明が失敗した。
いずれも証明の段の失敗であり、命題が偽になることの直接の反例ではない。

本体との比較は [HeadingBlockFonts.hs](../../experiments/pagination-proof/HeadingBlockFonts.hs) で行う。
この比較は、本体の `headingBlockAligned` を直接呼び、行送り、行数、位置を Haskell へ書き写したモデルと比べる。
入力は、三つの揃え、`fs` 1〜12、`p` 1〜20、`s` 1〜24、`m` 0〜4、`least` 0〜3 の全組 345,600 件と、実寸の pt を sp にした 9,234 件の計 354,834 件である。
さらに、前の増分と同じ 54 原稿の図版を組み、本体のキャプションの行送り `pfCaptionPitch` と行数 `pfCaptionSpan` を、キャプションの行数からモデルで求めた値と比べる。

直接の呼び出しは全件が一致した。
図版は、横組みと縦組み、grid と free の四つの設定で、各 54 原稿、計 216 原稿が一致した。
本体の `captionSpanOf` の最少行数を 1 から 2 に一時的に変えた変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/HeadingBlock.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    HEADING_BLOCK_WRITING="$writing" HEADING_BLOCK_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/HeadingBlockFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
六定理は、見出しとキャプションの区画が行送りを最も近い値に丸め、行を収める最少の行数を取り、その範囲に行を置くことを示す。
キャプションと見出しの行数を決める組版、見出しの最少行数、段落スタイルの行送りを持つ見出し、幅とアキの換算、回り込まない図版の縮小、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
