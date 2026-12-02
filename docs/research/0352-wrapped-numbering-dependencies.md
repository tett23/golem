# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 回り込む図版と脇の段落の採番

## 対象と範囲

この文書は、回り込む図版が脇の段落を採番する規則と、前の増分で前提にした行のない見出しの調査を対象とする。
基準は `113390e39da83a7b2032da6dcdc3137775268cd9` と、この文書と同じ変更に含める `WrappedNumbering.lean` である。
Lean 4.7.0 で、公開一般定理 4 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体の [numberFigure](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1158) は、除外があり、エラーのない図版について、脇の段落を一つずつ採番する。
図版は番号の数を ID に取り、`go` は番号の数の次から、各段落の行に前の段落の最後の ID の次の ID を付ける（[Flow/Build.hs の 1183 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1183)）。
採番した全行は `narrowCount` 行で分かれ、前の部分が `FWrapped` の脇の行になり、残りがあれば `FContinued` になる（[Flow/Build.hs の 1199 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1199)、[Flow/Build.hs の 1203 行](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L1203)）。
番号の数は、図版の 1 と脇の段落の行数の和だけ進む。

この増分は、境目の行数を任意の自然数 `cut` として受け取り、境目の計算を証明の対象から外す。
境目の行数は、除外の行数、自由な配置での行の判定、ドロップキャップの行で決まり、その計算は次の増分以降に残す。
脇の段落の選び方 `besideRows`、各行の字下げ、`nuLines`、`nuFigures`、`nuWrappedBefore`、字下げが行を残さないときの G07028 も、このモデルの対象外である。

## 定理と公理

公開定理は次の四つで、完全名は次の名前に `WrappedNumbering.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_wrapped_text` | [73 行](../../experiments/pagination-proof/WrappedNumbering.lean#L73) | 境目がどこでも、`sourceText` は旧列の後に、図版の ID から新しい番号の数の手前までの連続した ID を加える。 |
| `root_adr0352_i5_wrapped_lines` | [84 行](../../experiments/pagination-proof/WrappedNumbering.lean#L84) | 境目がどこでも、`bodyLines` は旧列の後に、脇の段落の採番した全行を順に加える。 |
| `root_adr0352_i5_wrapped_payload` | [92 行](../../experiments/pagination-proof/WrappedNumbering.lean#L92) | ID を除けば、採番した行は段落の注とはみ出しの値を段落の順に持つ。 |
| `root_adr0352_i5_wrapped_run` | [172 行](../../experiments/pagination-proof/WrappedNumbering.lean#L172) | 前の増分の事象に回り込む図版を加えた任意の列で、置く順の ID は狭義に増え、番号の数より小さいままである。 |

`root_adr0352_i5_wrapped_run` は、前の増分の `PlacedEvents.root_adr0352_i5_placed_run` を一つの事象に使い、回り込む図版には `root_adr0352_i5_wrapped_text` を使う。
見出しに行があるという前の増分の前提 `PlacedEvents.Event.WellFormed` は、この定理にもそのまま残る。

`#print axioms` の結果では、`root_adr0352_i5_wrapped_payload` は `propext` だけに依存し、ほかの三定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  I[PhysicalPagination.ids_append] --> T[root_adr0352_i5_wrapped_text]
  S[List.take_append_drop] --> T
  S --> L[root_adr0352_i5_wrapped_lines]
  P[PlacedEvents.root_adr0352_i5_placed_run] --> R[root_adr0352_i5_wrapped_run]
  T --> R
```

## 行のない見出しの調査

前の増分の [表を含む事象の列と置く順の ID](0352-placed-events-dependencies.md) は、見出しに行があることを前提にした。
この前提について、本体の原稿で行のない見出しが flow に届くかを、本体を変えずに調べた。

[EmptyHeadingFonts.hs](../../experiments/pagination-proof/EmptyHeadingFonts.hs) は、八つの原稿を評価して組み、見出しの組んだ行数と `FHeading` の行の ID を出す。
行のない見出しが一つでもあれば、終了コード 1 で止まる。
結果は次のとおりで、どの原稿でも行のない見出しは flow に届かなかった。

| 原稿の見出し | 結果 |
| --- | --- |
| `#` だけ | 構文の段階の G01010 で、本が作られない |
| `##` だけ | 同じく G01010 |
| `# `（空白だけ） | 診断なし、見出しは 1 行 |
| `# % コメント` | 診断なし、見出しは 1 行 |
| `# [= ""]` | 診断なし、見出しは 1 行 |
| `#` の後に U+200B | 診断なし、見出しは 1 行 |
| `#` の後に U+200D | 診断なし、見出しは 1 行 |
| `# [ruby : ]` | 評価の段階の G02038 で、本が作られない |

本文が空でも 1 行になる理由は、組版の項目の列の終わりにある。
[Japanese.hs の composeInlinesTree](../../modules/golem-layout/src/Golem/Layout/Japanese.hs#L491) は、どの項目の列の後にも `lineEnd` を付ける。
[lineEnd](../../modules/golem-layout/src/Golem/Layout/Japanese.hs#L855) は、改行しないペナルティ、フィルのグルー、強制改行のペナルティの三つである。
[KnuthPlass.hs の breakParagraph](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L407) は、最後の強制改行で必ず行を終えるため、空の本文も 1 行になる。
見出しの本文は [composeUnit](https://github.com/tett23/golem/blob/7d46769eb5ebc2817bacbb0d0ce4505d2707a286/modules/golem-typeset/src/Golem/Typeset/Flow/Units.hs#L172) でこの `composeInlines` を通る。

ただし、これは八つの原稿の観測とコードの読みであり、全経路の証明ではない。
`breakParagraph` が強制改行のある列から必ず 1 行以上を返すことは、Lean では証明していない。
版面より狭い枠の中の見出しは試しておらず、未確認である。
そのため、前の増分の前提は外さず、前提が実際の原稿で満たされるという観測としてここに記録する。

## 検証と再現

[WrappedNumberingBoundary.lean](../../experiments/pagination-proof/WrappedNumberingBoundary.lean) は、閉じた境界 38 件と一般定理の適用 4 件を持つ。
閉じた境界は、脇の段落の行数の列（空、[1]、[2]、[1, 2]、[2, 0, 1]）について、境目を 0 から全行数の一つ先まで動かし、空の状態と ID 3 の段落の状態から結果の状態全体を `rfl` で比べる。
全行数を超える境目と、`FContinued` を作らない境目を含む。
期待値は本体の `numberFigure` から別に書いた。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
図版の ID を取らずに番号の数から段落を採番する変異は、`root_adr0352_i5_wrapped_text` の型が合わなくなった。
後の行を捨てる変異と、番号の数に図版の 1 を足さない変異は、証明の書き換えが失敗した。
後の二つの失敗は証明の書き方による失敗で、命題が偽になることの直接の反例ではない。

本体との比較は [WrappedNumberingFonts.hs](../../experiments/pagination-proof/WrappedNumberingFonts.hs) で行う。
この比較は、図版の幅 2 種類、図版の前の文の長さ 2 種類、脇の段落の長さの列 5 種類の計 20 原稿を組み、本体の `numberUnit` で原稿の全単位を順に採番する。
回り込む図版の単位では、図版の ID、脇と後の行の ID、番号の数を、本体の `besideRows` の行数と本体の境目の行数を入力にしたモデルの結果と比べる。
全体の `sourceText` が狭義に増え、番号の数より小さいことも確かめる。
比較は、`FContinued` を作る原稿と作らない原稿の両方があることを確かめる。

横組みと縦組み、grid と free の四つの設定で、各 20 原稿、計 80 原稿が一致した。
境目の行数は、横組みで 2〜7 行、縦組みで 2〜4 行だった。
`go` の開始を図版の ID と同じにするように本体のソースを一時的に変えた変異は、幅 3 字の図版と 5 字の段落の原稿で比較が拒否した。
比較の後に本体のソースを元に戻し、この変異はコミットに含めていない。
二つの新しい比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

前の増分の閉じた境界 `PlacedEventsBoundary.lean` は 338 件で 277 秒かかった。
調べると、事象の項を作るだけなら 20 件で 1 秒未満で、時間は `rfl` と `decide` の簡約に使われていた。
`simp` で展開する書き方は等式を閉じられなかったため、件数を減らさずに速くする方法は見つからず、変えていない。
`check.sh` の全検査は、ローカルでビルドしたプロジェクトの plan で終了コード 0 で終わった。

```sh
LEAN_PATH=<Physical から PlacedEvents までの olean の場所> \
  lean experiments/pagination-proof/WrappedNumbering.lean
for writing in horizontal vertical; do
  for alignment in free grid; do
    WRAPPED_WRITING="$writing" WRAPPED_ALIGNMENT="$alignment" \
      RUNGHC=<プロジェクトのパッケージを読む runghc> \
      sh experiments/pagination-proof/check-built-first-ids.sh \
        experiments/pagination-proof/WrappedNumberingFonts.hs
  done
done
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/EmptyHeadingFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
四定理は、境目を任意としたまま、回り込む図版の採番と、ほかの事象と混ぜた列での置く順の ID の順序を示す。
境目の行数の計算、脇の段落の選び方と字下げ、エラーの分岐、行のない見出しが起きないことの一般の証明、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
