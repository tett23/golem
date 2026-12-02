# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 除外の行数と行の判定

## 対象と範囲

この文書は、回り込む図版の境目 `narrowCount` の入力である、除外の行数と、free で各行が除外にかかるかの判定を対象とする。
基準は `f4d01dbfe2262a5068128f5de0e6164e75e5e272` と、この文書と同じ変更に含める `ExclusionGeometry.lean` である。
Lean 4.7.0 で、公開一般定理 8 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [回り込む図版の境目の行数](0352-narrow-count-dependencies.md) は、除外の行数と各行の判定を本体から受け取った。
この増分は、その二つを図版と段落の値から求める式を書き写す。
除外の行数は、[Wrap.hs の areaLines](../../modules/golem-layout/src/Golem/Layout/Wrap.hs#L70) が、図版の長さとアキの和を行送りで切り上げて求める。
輪郭のある図版も、[outlinedExclusion](../../modules/golem-layout/src/Golem/Layout/Wrap.hs#L114) が同じ `exclusion` から行数を引き継ぐ。
free の判定は、[Flow/Build.hs の 1178 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1178) が、行の範囲 `rowExtent` と除外の範囲 `(0, 長さ)` の重なり `intersects` で決める。
行の始まりは、[besideRows](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Frames.hs#L461) が段落ごとにアキと行数と行送りを足して求める。

モデルの入力は、図版の長さとアキの和、行送り、各段落の行数、行送り、文字の大きさ、前のアキである。
図版の長さそのもの（画像の比率とキャプションから決まる `depth`）と、段落の選び方は、この増分の対象外である。

## 定理と公理

公開定理は次の八つで、完全名は次の名前に `ExclusionGeometry.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_area_covers` | [17 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L17) | 行送りが正なら、除外の行数の分の長さは図版の長さとアキを覆う。 |
| `root_adr0352_i5_area_least` | [29 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L29) | 一行少ない長さでは覆わない。除外の行数は覆う最小の行数である。 |
| `root_adr0352_i5_overlap_iff` | [73 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L73) | 行の始まりが 0 以上で行送りと除外の長さが正なら、行が除外にかかるのは、行の範囲の始まりが除外の終わりより前のときだけである。 |
| `root_adr0352_i5_overlap_within` | [84 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L84) | 一つの段落の中では、除外にかからない行の後の行も除外にかからない。 |
| `root_adr0352_i5_flags_lows` | [137 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L137) | 段落の列の判定は、各行の範囲の始まりを除外の終わりと比べた列に等しい。 |
| `root_adr0352_i5_mono_cut` | [174 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L174) | 範囲の始まりが減らない列では、free の境目は除外にかかる行の数に等しく、境目の後に除外にかかる行はない。 |
| `root_adr0352_i5_uniform_mono` | [244 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L244) | 行送りと文字の大きさが同じで、アキが負でない段落の列では、範囲の始まりは減らない。 |
| `root_adr0352_i5_mixed_counterexample` | [264 行](../../experiments/pagination-proof/ExclusionGeometry.lean#L264) | 行送り 10、大きさ 10 の 2 行の段落の後に、行送り 10、大きさ 50 の段落を置くと、判定は真、偽、真になり、free の境目 1 の後に除外にかかる行が残る。 |

`#print axioms` の結果では、反例の定理は公理に依存せず、ほかの七定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  O[overlap_iff] --> W[overlap_within]
  O --> F[flags_lows]
  F --> C[mono_cut]
  U[uniform_mono] --> C
  N[NarrowCount.freeCut] --> C
  X[mixed_counterexample]
```

## 範囲の始まりが逆に進む場合

範囲の始まりは、行の始まりに `min 0 (faceOffset 行送り 大きさ)` を足した値である。
文字の大きさが行送りより大きい段落では、この値が負になり、範囲の始まりが行の始まりより前に出る。
そのため、行送りの小さい段落の後に、大きさが行送りを超える段落が続くと、範囲の始まりが前の行より前に戻ることがある。
このとき、本体の `takeWhile` は前の段落の除外にかからない行で止まり、後の段落の除外にかかる行を `FContinued` に置く。

本体の原稿でも、この状態は起きる。
横組み、free、版面の文字 10pt、行送り 15pt、一行 20 字の版面で、幅 2zw の回り込む図版の後に二つの段落を置いた。
一つ目は大きさ 2pt、行送り 2pt の段落スタイルで 1,740 字、二つ目は大きさ 10pt、行送り 1pt の段落スタイルで 8 字である。
除外の長さは 40pt で、本体の 4858 行の式による判定は、一つ目の段落の 20 行が真、21 行目が偽、二つ目の段落の最初の行が真だった。
本体の境目は 20 行で、`FWrapped` は図版の ID 1 と行の ID 2〜21 を、`FContinued` は ID 22〜24 を持った。
除外にかかると判定された ID 23 の行は、図版の脇ではなく後に続く行に置かれた。
評価と組版の診断は出なかった。
[ExclusionReverseFonts.hs](../../experiments/pagination-proof/ExclusionReverseFonts.hs) はこの原稿を組み、除外にかかると判定された行が境目の後にも残ることを確かめる。
この行が紙面で図版と重なるかどうかは確かめていない。
段落スタイルの文字の大きさが版面の文字の大きさを超えると、本体は G03011 を出して組まないため、大きさ 50pt の段落を使う反例の定理の数値そのものは本体では使えない。
これは本体の振る舞いの不具合の候補であり、この変更では本体を変えない。

## 検証と再現

[ExclusionGeometryBoundary.lean](../../experiments/pagination-proof/ExclusionGeometryBoundary.lean) は、閉じた境界 66 件と一般定理の適用 8 件を持ち、手元で 1 秒未満で終わる。
除外の行数の 24 件は、行送り 1〜3 と長さ 0〜7 の組である。
行の判定の 36 件は、除外の長さ 1 と 10、行送りと大きさの 4 組、除外の両端の前後の行の始まりを組み合わせる。
段落の列の 6 件は、空の列、アキのある列、逆に進む列、除外の長さ 0 の列を含む。
期待値は本体の `areaLines`、`rowExtent`、`intersects` から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
切り上げを切り捨てに変える変異は除外の行数の二定理の証明が、重なりの `<` を `≤` に変える変異と範囲の始まりから `min 0 ...` を外す変異は `root_adr0352_i5_overlap_iff` の証明が失敗した。
いずれも証明の段の失敗であり、命題が偽になることの直接の反例ではない。

本体との比較は [ExclusionGeometryFonts.hs](../../experiments/pagination-proof/ExclusionGeometryFonts.hs) で行う。
この比較は、図版の幅 4 種類と段落の列 5 種類の計 20 原稿を組む。
段落の列には、大きさ 7pt、free では行送り 9pt の段落スタイルを混ぜる。
各原稿で、本体の除外の行数をモデルの切り上げと、本体の式で求めた判定の列をモデルの判定の列と比べる。
free では、本体の境目をモデルの判定の `takeWhile` と全行数の小さいほうと比べ、範囲の始まりが減らないことと、境目が除外にかかる行の数に等しいことも確かめる。
モデルの判定の列は、本体の `besideRows` の行の始まりを使わず、段落の行数、行送り、大きさ、アキから作る。

横組みと縦組み、grid と free の四つの設定で、各 20 原稿、計 80 原稿が一致した。
除外の行数は横組みで 3〜9 行、縦組みで 2〜5 行で、除外にかからない行を持つ原稿も含んだ。
除外の範囲の終わりを 9pt 短くするように本体のソースを一時的に変えた変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較と再現の二つのファイルは、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/ExclusionGeometry.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    EXCLUSION_WRITING="$writing" EXCLUSION_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/ExclusionGeometryFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
八定理は、除外の行数と free の判定を図版と段落の値から導き、範囲の始まりが減らない限り free の境目が除外にかかる行をすべて含むことを示す。
図版の長さを求める計算、脇の段落の選び方と字下げ、範囲の始まりが逆に進む原稿が本体で起きるか、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
