# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 見出しの最少行数と段落スタイルの行送り

## 対象と範囲

この文書は、見出しの最少行数 `headingLines` と、段落スタイルの行送りを持つ見出しの区画を対象とする。
基準は `a194626f13ac426330ee84f808f201aebe7ed4d0` と、この文書と同じ変更に含める `HeadingLines.lean` である。
Lean 4.7.0 で、公開一般定理 8 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

前の増分の [見出しとキャプションの行の区画](0352-heading-block-dependencies.md) は、最少行数を入力とし、段落スタイルの行送りを持つ見出しを対象外とした。
[Fonts.hs の headingLines](../../modules/golem-typeset/src/Golem/Typeset/Fonts.hs#L729) は、`[headings.N]` の `lines` があればその値を、なければ [headingDefaults](../../modules/golem-typeset/src/Golem/Typeset/Fonts.hs#L737) の階層ごとの既定値を段の行数で抑えた値を返す。
既定値は、1 階層が 6 行（日本語の本では 5 行）、2 階層が 4 行（3 行）、3 階層が 2 行、それ以外が 1 行である。
スタイルの `lines` は、本体の style の読み込みで 1 以上の整数に限られる。

[numberText の hb](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1289) は、見出しの段落スタイルが寸法の行送り `hp` を持つとき、`headingBlockAligned` の代わりに独自の区画を求める。
区画は、`hp` を丸めずに使い、行数を最少行数（1 との最大を取らない）と行を収める最少の行数の最大にする点が、前の増分の関数と異なる。
行の広がり、余りの空き、揃えによる位置の求め方は同じである。
寸法の行送りは free の配置でだけ使え、grid では style の読み込みが G03006 を出す。
見出しの本文の組版と行数、見出しの文字の大きさの既定値、見出しが版面に入らない誤り G07024 は、この増分の対象外である。

## 定理と公理

公開定理は次の八つで、完全名は次の名前に `HeadingLines.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_default_ja_fewer` | [24 行](../../experiments/pagination-proof/HeadingLines.lean#L24) | 日本語の本の既定値は、ほかの本の既定値以下である。 |
| `root_adr0352_i5_default_range` | [30 行](../../experiments/pagination-proof/HeadingLines.lean#L30) | 1 以上の階層では、既定値は 1 以上 6 以下で、深い階層ほど増えない。 |
| `root_adr0352_i5_lines_default` | [45 行](../../experiments/pagination-proof/HeadingLines.lean#L45) | 段の行数が 1 以上なら、既定の最少行数は 1 以上で段の行数以下である。 |
| `root_adr0352_i5_lines_given` | [56 行](../../experiments/pagination-proof/HeadingLines.lean#L56) | スタイルが与えた行数は、段の行数を超えてもそのまま使う。 |
| `root_adr0352_i5_count_least` | [79 行](../../experiments/pagination-proof/HeadingLines.lean#L79) | 区画の行数は最少行数以上である。 |
| `root_adr0352_i5_count_holds` | [83 行](../../experiments/pagination-proof/HeadingLines.lean#L83) | 最少行数が 1 以上なら、区画の範囲は見出しの行を収める。 |
| `root_adr0352_i5_count_fewest` | [106 行](../../experiments/pagination-proof/HeadingLines.lean#L106) | 最少行数が 1 以上で区画の行数がそれより多いときは、一行少ない範囲では収まらない。 |
| `root_adr0352_i5_heading_offset_inside` | [125 行](../../experiments/pagination-proof/HeadingLines.lean#L125) | 最少行数が 1 以上なら、どの揃えでも見出しの行は区画の範囲に収まる。 |

最少行数が 0 のときは、モデルの自然数の範囲の計算では一行少ない範囲を 0 行の範囲として表せず、`root_adr0352_i5_count_fewest` は成り立たない。
本体では、既定値は 1 以上で、スタイルの `lines` も 1 以上に限られるため、この場合は起きない。
`#print axioms` の結果では、`root_adr0352_i5_lines_given` は公理に依存せず、既定値の二定理は `propext` だけに依存し、ほかの五定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  D[headingDefault] --> J[default_ja_fewer]
  D --> R[default_range]
  L[headingLines] --> LD[lines_default]
  L --> LG[lines_given]
  C[count] --> CL[count_least]
  C --> CH[count_holds]
  C --> CF[count_fewest]
  CH --> O[heading_offset_inside]
```

## 検証と再現

[HeadingLinesBoundary.lean](../../experiments/pagination-proof/HeadingLinesBoundary.lean) は、閉じた境界 141 件と一般定理の適用 8 件を持ち、手元で 1 秒未満で終わる。
最少行数の 60 件は、日本語とそれ以外、階層 0〜4、段の行数 1、3、20、スタイルの行数の有無の組である。
区画の 72 件は、二つの版面、行送り 6、15、21、二つの文字の大きさ、行数 1、2、4、最少行数 1 と 3 の組である。
位置の 9 件は、三つの揃えと三つの区画の組である。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
日本語の 1 階層の既定値を 7 にする変異は、`root_adr0352_i5_default_ja_fewer` の命題が偽になって拒否された。
区画の行数から最少行数を外す変異と、後ろ揃えの位置を一つ増やす変異は、証明が失敗した。
後の二つは証明の段の失敗であり、命題が偽になることの直接の反例ではない。

本体との比較は [HeadingLinesFonts.hs](../../experiments/pagination-proof/HeadingLinesFonts.hs) で行う。
この比較は、本の言語（ja と en）、スタイルの `lines`（なし、1、3）、見出しの段落スタイルの行送り（なし、12pt、21pt）、揃え（start、center、end）、見出しの文字数（4 と 30）を組み合わせた原稿を組む。
各原稿の 1〜3 階層の見出しについて、本体の `headingLines` の値をモデルと比べ、組んだ見出しの区画の行送り、行数、位置を、行送りがあればこの増分のモデル、なければ前の増分の `HeadingBlock` の写しと比べる。
横組みと縦組みのそれぞれで、free では 108 原稿の 324 見出し（うち段落スタイルの行送りを持つもの 216）が、grid では行送りのない 36 原稿の 108 見出しが一致した。
縦組みの比較は、[幅の小数の読み取り](0352-decimal-width-dependencies.md) の変更で加えた。
本体の段落スタイルの行送りを持つ見出しの行数の切り上げを、一時的に切り捨てに変えた変異は、比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/HeadingLines.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    HEADING_LINES_WRITING="$writing" HEADING_LINES_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/HeadingLinesFonts.hs
  done
done
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
八定理は、見出しの最少行数が与えた値か段に収まる既定値になり、段落スタイルの行送りを持つ見出しの区画が見出しの行を収めることを示す。
見出しの本文の組版と行数、文字の大きさの既定値、見出しが版面に入らない誤り、脇の段落の選び方と字下げ、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
