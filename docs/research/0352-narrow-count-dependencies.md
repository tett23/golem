# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 回り込む図版の境目の行数

## 対象と範囲

この文書は、回り込む図版の脇の行と後に続ける行の境目 `narrowCount` と、見出しが必ず行を持つことの調査を対象とする。
基準は `714031b03fcb111bc7359959edb14cb388d4b7a9` と、この文書と同じ変更に含める `NarrowCount.lean` である。
Lean 4.7.0 で、公開一般定理 8 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [回り込む図版と脇の段落の採番](0352-wrapped-numbering-dependencies.md) は、境目を任意の数として扱った。
本体の [numberFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1195) は、配置の方式で境目の求め方を変える（[1195〜1198 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1195-L1198)）。
grid では、`naturalCount` を除外の行数 `exLines` とし、除外の中で始まる段落のドロップキャップの終わり `at + n` との最大を `initialEnd` とする。
free では、脇の段落の全行を先頭から見て、除外にかかる行が続く数を `naturalCount` とし、それをそのまま境目とする。
ドロップキャップの行数は、組んだ段落の `cDropInset` から得る。

この増分は、除外の行数、各段落の行数とドロップキャップの行数、free の各行が除外にかかるかの真偽の列を、モデルの入力として受け取る。
各行が除外にかかるかを決める `rowExtent` と `intersects` の幾何は、このモデルの対象外である。
`splitAt` は全行より大きい境目でも全行を脇に置くため、本体で見える脇の行数は境目と全行数の小さいほうになる。
前の増分の `WrappedNumbering` は境目を任意としたので、この増分の境目もそのまま渡せる。

## 定理と公理

公開定理は次の八つで、完全名は次の名前に `NarrowCount.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_grid_cut_covers` | [55 行](../../experiments/pagination-proof/NarrowCount.lean#L55) | grid の境目は除外の行数以上である。 |
| `root_adr0352_i5_grid_cut_drops` | [60 行](../../experiments/pagination-proof/NarrowCount.lean#L60) | 除外の中で始まる段落のドロップキャップは、境目より前で終わる。 |
| `root_adr0352_i5_grid_cut_least` | [65 行](../../experiments/pagination-proof/NarrowCount.lean#L65) | 除外とそれらのドロップキャップを覆う数はどれも境目以上であり、境目はその最小である。 |
| `root_adr0352_i5_grid_cut_drop_source` | [86 行](../../experiments/pagination-proof/NarrowCount.lean#L86) | 境目を延ばすドロップキャップの終わりは、除外の終わりより前に始まる段落から来る。 |
| `root_adr0352_i5_grid_cut_plain` | [107 行](../../experiments/pagination-proof/NarrowCount.lean#L107) | ドロップキャップのない段落だけなら、境目は除外の行数に等しい。 |
| `root_adr0352_i5_free_cut_bound` | [120 行](../../experiments/pagination-proof/NarrowCount.lean#L120) | free の境目は全行数を超えない。 |
| `root_adr0352_i5_free_cut_prefix` | [130 行](../../experiments/pagination-proof/NarrowCount.lean#L130) | free の境目より前の行は、すべて除外にかかる。 |
| `root_adr0352_i5_free_cut_maximal` | [146 行](../../experiments/pagination-proof/NarrowCount.lean#L146) | free の境目の行があれば、その行は除外にかからない。 |

`#print axioms` の結果では、grid の五定理は `propext` だけに依存し、free の三定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  M[maxOf の三補題] --> C[grid_cut_covers]
  M --> D[grid_cut_drops]
  M --> L[grid_cut_least]
  E[dropEnds] --> S[grid_cut_drop_source]
  E --> P[grid_cut_plain]
  T[take_true と take_false] --> B[free_cut_bound]
  T --> X[free_cut_prefix]
  T --> Y[free_cut_maximal]
```

## 見出しが行を持つことの調査

前の増分は、本文が空でも見出しが 1 行になる理由を、組版の項目の列の終わりの強制改行から読んだ。
この増分では、その一般の証明を試みる前に、`breakParagraph` を忠実に書き写せる範囲を見積もった。
`breakParagraph` は四つの試行、許容度、緊急の伸び、ハイフンの有無を持ち、`composeUnit` はその後にも行を組み直す経路を持つ。
既存の改行のモデル `captionCompared` と `breakParagraph` の一致も未証明であり、一つの PR で忠実な一般の証明を閉じられないと判断した。
そのため、見出しに行があるという前の増分の前提は外していない。

代わりに、[EmptyHeadingFonts.hs](../../experiments/pagination-proof/EmptyHeadingFonts.hs) に狭い版面の原稿を加えた。
一行の字数を 1 字と 2 字にした版面では、12 字の見出しは 12 行、空白だけの見出しは 1 行、ラテン文字の単語の見出しは 5 行になった。
版面の幅に近い 18 字幅の回り込む図版の後の見出しは、図版の幅の誤り G07022 を出したうえで 1 行になった。
前の増分の八つの原稿と合わせた 13 の原稿で、行のない見出しは flow に届かなかった。
これは観測であり、一般の証明ではない。

## 検証と再現

[NarrowCountBoundary.lean](../../experiments/pagination-proof/NarrowCountBoundary.lean) は、閉じた境界 71 件と一般定理の適用 8 件を持ち、手元で 1 秒未満で終わる。
grid の 40 件は、除外の行数 0〜4 と 8 種類の段落の列を組み合わせ、除外の終わりちょうどで始まるドロップキャップと行のない段落を含む。
free の 31 件は、長さ 0〜4 の真偽の列のすべてである。
期待値は本体の `narrowCount` から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗し、境界が実際に比べていることを確かめた。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
ドロップキャップを無視する変異は、`root_adr0352_i5_grid_cut_drops` の型が合わなくなった。
除外の終わりちょうどで始まる段落も含める変異と、`takeWhile` を `filter` に変える変異は、証明の段で失敗した。
後の二つの失敗は証明の書き方による失敗で、命題が偽になることの直接の反例ではない。

本体との比較は [NarrowCountFonts.hs](../../experiments/pagination-proof/NarrowCountFonts.hs) で行う。
この比較は、図版の幅 2 種類、ドロップキャップの行数 2 種類、段落の列 6 種類の計 24 原稿を本体の `numberUnit` で採番し、脇の行数を、モデルの境目と全行数の小さいほうと比べる。
モデルの入力は、本体の `besideRows` の行数と `cDropInset`、除外の `exLines` から作る。
free の各行が除外にかかるかは、本体の 4858 行の式を比較の中で同じく計算して作る。
比較は、ドロップキャップを持つ脇の段落が少なくとも一つあることを確かめる。

横組みと縦組み、grid と free の四つの設定で、各 24 原稿、計 96 原稿が一致した。
grid の横組みで 4 原稿、縦組みで 6 原稿は、ドロップキャップが境目を除外の行数より後ろへ延ばした。
本体の grid の境目からドロップキャップの延長を外すように本体のソースを一時的に変えた変異は、横組みの grid で比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較と `EmptyHeadingFonts.hs` は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/NarrowCount.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    NARROW_WRITING="$writing" NARROW_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/NarrowCountFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
八定理は、境目の行数が除外とドロップキャップをどう覆うかを示す。
除外の行数と各行の幾何、脇の段落の選び方と字下げ、見出しが行を持つことの一般の証明、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
